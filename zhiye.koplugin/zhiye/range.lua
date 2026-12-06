-- Directory boundaries are fixed before any async request. No navigation side effects.
local M = require('zhiye.model')
local Chapter = require('zhiye.chapter')
local R = { limit = 120000, max_entries = 24 }
function R.validBounds(toc, first, last)
    return type(toc)=='table' and type(first)=='number' and type(last)=='number'
        and first%1==0 and last%1==0 and first>=1 and last>=first and last<=#toc
        and last-first+1<=R.max_entries
end
function R.context(ui)
    local Session=require('reader.session');local session=Session.current()
    if not ui or not ui.document or not session or not session.identity then return nil,'请先打开一本书。' end
    local id=session.identity;local toc=Session.toc()
    if type(toc)~='table' or #toc==0 then return nil,'本书没有可用目录；仍可长按原文使用选段。' end
    local entries={}
    for i,t in ipairs(toc) do entries[i]={idx=t.idx or i,title=t.title or ('#'..i),xpointer=t.xpointer,page=t.page,uid=t.uid} end
    local current=Session.chapterIndex() or 1
    return {ui=ui,document=ui.document,path=ui.document.file,source=id.source,
        source_id=id.source_id or 'local',stable_id=id.stable_id,book=id.book and id.book.title or '未命名书籍',
        chapter_mode=id.chapter_idx~=nil,toc=entries,raw_toc=toc,current=math.min(#entries,math.max(1,current)),
        identity={source_id=id.source_id,stable_id=id.stable_id,source=id.source},page=session.page}
end
function R.key(ctx) return (ctx.source_id or '')..'\31'..(ctx.stable_id or ctx.path or '') end
function R.title(ctx,first,last)
    local a,b=ctx.toc[first],ctx.toc[last]
    return first==last and a.title or (a.title..' — '..b.title)
end
function R.fileText(path)
    local f=io.open(path,'rb');if not f then return nil,'所选章节尚未缓存。' end
    local html=f:read(Chapter.file_limit+1);f:close()
    if not html or #html>Chapter.file_limit then return nil,'章节文件超过 2 MiB；未截取。' end
    return Chapter.fromHtml(html)
end
-- End of a CRE document: walk only its final page to the final visible character.
function R.documentEnd(doc)
    if not doc.getNextVisibleChar or not doc.getPageXPointer then return nil end
    local xp=doc:getPageXPointer(doc:getPageCount());if not xp then return nil end
    for _=1,12000 do
        local next_xp=doc:getNextVisibleChar(xp)
        if not next_xp then
            local base,offset=xp:match('^(.-)%.(%d+)$')
            if not base then return nil end
            local endpoint=base..'.'..(tonumber(offset)+1)
            if doc.isXPointerInDocument and not doc:isXPointerInDocument(endpoint) then return nil end
            return endpoint
        end
        if next_xp==xp then return nil end
        xp=next_xp
    end
    return nil
end
function R.localText(ctx,first,last)
    local doc=ctx.document;local a=ctx.toc[first];local next_item=ctx.toc[last+1]
    if not ctx.ui.rolling or not doc.getTextFromXPointers then
        return nil,'此格式暂不支持精确目录边界提取，请用选段；不会把整页冒充章节。'
    end
    local start=a.xpointer;local finish=next_item and next_item.xpointer or R.documentEnd(doc)
    if not start or not finish then return nil,'无法确认所选范围的精确边界，请使用选段。' end
    if doc.compareXPointers and doc:compareXPointers(start,finish)~=1 then return nil,'目录边界重叠或次序异常，请调整范围。' end
    local text=doc:getTextFromXPointers(start,finish,false)
    if type(text)~='string' or M.trim(text)=='' then return nil,'所选范围没有可读取的文字。' end
    return text,nil,false,start,finish
end
function R.collect(ctx,first,last,reader)
    if not R.validBounds(ctx.toc,first,last) then return nil,'请选择有效的起止目录项（最多24项）。' end
    local parts,sections,total,images={}, {},0,false
    if not ctx.chapter_mode then
        local ok,text,err,has_images,start,finish=pcall(R.localText,ctx,first,last)
        if not ok then return nil,'目录文字读取失败，未发送。' end
        if not text then return nil,err end
        if #text>R.limit then return nil,'所选范围超过 120 KB，请缩小范围；未截取、未发送。' end
        parts={text};sections={{title=R.title(ctx,first,last),text=text,pos0=start,pos1=finish}}
    else
        reader=reader or function(entry,i)
            local path=require('utils.paths').chapterPath(ctx.stable_id,i,ctx.source_id)
            local text,err,img=R.fileText(path);return text,err,img,path
        end
        for i=first,last do
            local entry=ctx.toc[i];local text,err,img,path=reader(entry,i)
            if not text then return nil,'「'..entry.title..'」：'..tostring(err or '读取失败') end
            if M.trim(text)=='' then return nil,'「'..entry.title..'」没有正文，未使用部分范围。' end
            local block='【'..entry.title..'】\n'..text
            total=total+#block+(#parts>0 and 2 or 0)
            if total>R.limit then return nil,'所选范围超过 120 KB，请缩小范围；未截取、未发送。' end
            parts[#parts+1]=block;sections[#sections+1]={title=entry.title,idx=entry.idx,uid=entry.uid,text=text,path=path}
            images=images or not not img
        end
    end
    return {version=1,scope='range',book=ctx.book,chapter=R.title(ctx,first,last),source_id=ctx.source_id,
        stable_id=ctx.stable_id,path=ctx.path,range_start=first,range_end=last,
        range_ids={tostring(ctx.toc[first].uid or ctx.toc[first].xpointer or ctx.toc[first].idx),tostring(ctx.toc[last].uid or ctx.toc[last].xpointer or ctx.toc[last].idx)},
        sections=sections,quote=table.concat(parts,'\n\n'),has_images=images,thought='',reason='',stance='未表态',page=ctx.page}
end
function R.load(ctx,first,last,done)
    local cancelled=false;local active
    local handle={cancel=function() cancelled=true;if active and active.cancel then active.cancel() end end}
    local function finish()
        if cancelled then return end
        -- Closed/switched documents cannot be used for deferred DOM reads.
        if not ctx.chapter_mode and ctx.ui.document~=ctx.document then done(nil,'阅读文档已改变，请重新选择范围。');return end
        local c,err=R.collect(ctx,first,last);if not cancelled then done(c,err) end
    end
    if not R.validBounds(ctx.toc,first,last) then done(nil,'目录范围无效。');return handle end
    if not ctx.chapter_mode then finish();return handle end
    local missing=false
    for i=first,last do
        local path=require('utils.paths').chapterPath(ctx.stable_id,i,ctx.source_id)
        local f=io.open(path,'rb');if f then f:close() else missing=true end
    end
    if not missing then finish();return handle end
    local source=ctx.source
    if not source or not source.prefetchChaptersAsync then done(nil,'有章节未缓存，请先在月读缓存所选章节。');return handle end
    if not require('ui/network/manager'):isConnected() then done(nil,'所选章节未全部缓存，请联网后重试。');return handle end
    active=source:prefetchChaptersAsync(ctx.identity,ctx.raw_toc,first-1,last-first+1,function(_cached,total,failed,err)
        if cancelled then return end
        if failed and failed>0 or total~=last-first+1 then done(nil,err or '所选章节未完整获取，未分析部分内容。');return end
        finish()
    end)
    return handle
end
function R.selection(ctx,indices)
    if type(indices)~='table' or #indices==0 or #indices>R.max_entries then return nil,'请选择1至24个目录项。' end
    local sorted,seen={},{}
    for _,i in ipairs(indices) do
        if type(i)~='number' or i%1~=0 or i<1 or i>#ctx.toc or seen[i] then return nil,'目录选择无效。' end
        seen[i]=true;sorted[#sorted+1]=i
    end
    table.sort(sorted);return sorted
end
function R.selectionTitle(ctx,indices)
    local first,last=indices[1],indices[#indices]
    if last-first+1==#indices then return R.title(ctx,first,last) end
    return ctx.toc[first].title..' 等 '..#indices..' 项（非连续）'
end
function R.loadSelection(ctx,indices,done)
    local selected,err=R.selection(ctx,indices)
    local cancelled,active=false,nil
    local handle={cancel=function() cancelled=true;if active then active.cancel() end end}
    if not selected then done(nil,err);return handle end
    local groups={}
    for _,i in ipairs(selected) do
        local g=groups[#groups]
        if g and g[2]+1==i then g[2]=i else groups[#groups+1]={i,i} end
    end
    local result,parts,total,index=nil,{},0,0
    local function nextGroup()
        if cancelled then return end
        index=index+1;local g=groups[index]
        if not g then
            result.range_start=selected[1];result.range_end=selected[#selected]
            result.range_ids={tostring(ctx.toc[selected[1]].uid or ctx.toc[selected[1]].xpointer or ctx.toc[selected[1]].idx),
                tostring(ctx.toc[selected[#selected]].uid or ctx.toc[selected[#selected]].xpointer or ctx.toc[selected[#selected]].idx)}
            result.selected_indices=selected;result.chapter=R.selectionTitle(ctx,selected)
            result.quote=table.concat(parts,'\n\n');done(result);return
        end
        local this=index
        local h=R.load(ctx,g[1],g[2],function(c,error)
            if cancelled then return end
            if not c then done(nil,error);return end
            total=total+#c.quote+(#parts>0 and 2 or 0)
            if total>R.limit then done(nil,'所选章节超过120 KB，请减少勾选；未截取、未发送。');return end
            parts[#parts+1]=c.quote
            if not result then result=c else
                for _,s in ipairs(c.sections) do result.sections[#result.sections+1]=s end
                result.has_images=result.has_images or c.has_images
            end
            nextGroup()
        end)
        if index==this then active=h end
    end
    nextGroup();return handle
end
return R
