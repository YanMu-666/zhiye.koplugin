-- Directory boundaries are fixed before any async request. No navigation side effects.
local M = require('zhiye.model')
local Chapter = require('zhiye.chapter')
local R = { limit = Chapter.limit, max_entries = Chapter.max_entries }
local function defer(fn) require('ui/uimanager'):nextTick(fn) end
-- Visible nodes are deliberately separate from the source's chapter array.
-- Never use a node position as a chapter cache/download index.
function R.buildNodes(ctx)
    local nodes, last_volume, volume_shift = {}, nil, 0
    for i,t in ipairs(ctx.toc) do
        local volume=ctx.chapter_mode and M.trim(t.volume) or ''
        if volume~='' and volume~=last_volume then
            nodes[#nodes+1]={kind='volume',title=volume,depth=1,chapter_index=i}
            -- Shift the entire contiguous volume consistently. Clamping each
            -- chapter independently would flatten source levels 1 and 2.
            local shallow
            for j=i,#ctx.toc do
                local entry=ctx.toc[j]
                if M.trim(entry.volume)~=volume then break end
                local d=tonumber(entry.depth)
                if d then
                    d=math.max(1,math.floor(d));shallow=shallow and math.min(shallow,d) or d
                end
            end
            volume_shift=math.max(0,2-(shallow or 2))
        end
        last_volume=volume
        local raw_depth=tonumber(t.depth)
        local depth=raw_depth and (math.max(1,math.floor(raw_depth))+(volume~='' and volume_shift or 0))
            or (volume~='' and 2 or 1)
        nodes[#nodes+1]={kind='chapter',title=t.title,depth=depth,chapter_index=i}
        if ctx.chapter_mode then
            local depths,shallow=Chapter.anchorDepths(t.anchors)
            local shift=math.max(0,depth+1-shallow)
            for j,a in ipairs(t.anchors or {}) do
                nodes[#nodes+1]={kind='anchor',title=a.title or ('#'..j),
                    depth=depths[j]+shift,chapter_index=i,anchor_index=j}
            end
        end
    end
    local stack={}
    for i,n in ipairs(nodes) do
        n.row_id=i
        while #stack>0 and (nodes[stack[#stack]].depth>=n.depth
            or (n.kind~='anchor' and nodes[stack[#stack]].kind=='anchor')) do
            nodes[table.remove(stack)].subtree_end=i-1
        end
        n.parent=stack[#stack];stack[#stack+1]=i
    end
    while #stack>0 do nodes[table.remove(stack)].subtree_end=#nodes end
    ctx.nodes=nodes
    ctx.current_node=1
    for i,n in ipairs(nodes) do if n.kind=='chapter' and n.chapter_index==ctx.current then ctx.current_node=i;break end end
    return nodes
end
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
    for i,t in ipairs(toc) do
        local raw=not id.chapter_idx and ui.toc and ui.toc.toc and ui.toc.toc[t.idx or i]
        entries[i]={idx=t.idx or i,title=t.title or ('#'..i),xpointer=t.xpointer,page=t.page,uid=t.uid,
            depth=t.depth or (raw and raw.depth),volume=t.volume,anchors=M.copy(t.anchors)}
    end
    local current=Session.chapterIndex() or 1
    local ctx={ui=ui,document=ui.document,path=ui.document.file,source=id.source,
        source_id=id.source_id or 'local',stable_id=id.stable_id,book=id.book and id.book.title or '未命名书籍',
        chapter_mode=id.chapter_idx~=nil,toc=entries,raw_toc=toc,current=math.min(#entries,math.max(1,current)),
        identity={source_id=id.source_id,stable_id=id.stable_id,source=id.source},page=session.page}
    R.buildNodes(ctx);return ctx
end
function R.key(ctx) return (ctx.source_id or '')..'\31'..(ctx.stable_id or ctx.path or '') end
function R.title(ctx,first,last)
    local a,b=ctx.toc[first],ctx.toc[last]
    return first==last and a.title or (a.title..' — '..b.title)
end
function R.fileText(path)
    local f=io.open(path,'rb');if not f then return nil,'所选章节尚未缓存。' end
    local html=f:read(Chapter.file_limit+1);f:close()
    if not html or #html>Chapter.file_limit then return nil,'章节文件超过 16 MiB；未截取。' end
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
    if not R.validBounds(ctx.toc,first,last) then return nil,'请选择有效的起止目录项（最多2048项）。' end
    local parts,sections,total,images={}, {},0,false
    if not ctx.chapter_mode then
        local ok,text,err,has_images,start,finish=pcall(R.localText,ctx,first,last)
        if not ok then return nil,'目录文字读取失败，未发送。' end
        if not text then return nil,err end
        if #text>R.limit then return nil,'所选范围超过 3 MiB，请缩小范围；未截取、未发送。' end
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
            if total>R.limit then return nil,'所选范围超过 3 MiB，请缩小范围；未截取、未发送。' end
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
    local delivered=false;local callback=done
    done=function(c,e) if not cancelled and not delivered then delivered=true;callback(c,e) end end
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
    if type(indices)~='table' or #indices==0 or #indices>R.max_entries then return nil,'请选择1至2048个目录项。' end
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
    local delivered=false;local callback=done
    done=function(c,e) if not cancelled and not delivered then delivered=true;callback(c,e) end end
    local handle={cancel=function() cancelled=true;if active then active.cancel() end end}
    if not selected then done(nil,err);return handle end
    local groups={}
    for _,i in ipairs(selected) do
        local g=groups[#groups]
        if g and g[2]+1==i then g[2]=i else groups[#groups+1]={i,i} end
    end
    local result,parts,total,index=nil,{},0,0
    local function nextGroup()
        if cancelled or delivered then return end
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
            if total>R.limit then done(nil,'所选章节超过3 MiB，请减少勾选；未截取、未发送。');return end
            parts[#parts+1]=c.quote
            if not result then result=c else
                for _,s in ipairs(c.sections) do result.sections[#result.sections+1]=s end
                result.has_images=result.has_images or c.has_images
            end
            defer(nextGroup)
        end)
        if index==this then active=h end
    end
    nextGroup();return handle
end
function R.nodeSelection(ctx, indices)
    local nodes=ctx.nodes or R.buildNodes(ctx)
    if type(indices)~='table' or #indices==0 or #indices>R.max_entries then return nil,'请选择1至2048个目录项。' end
    local selected, seen={},{}
    for k,i in pairs(indices) do
        if type(k)~='number' or k%1~=0 or k<1 or k>#indices or type(i)~='number'
            or i%1~=0 or i<1 or i>#nodes or seen[i] then return nil,'目录选择无效。' end
        seen[i]=true; selected[#selected+1]=i
    end
    table.sort(selected)
    local roots,last={},0
    for _,i in ipairs(selected) do
        if i>last then roots[#roots+1]=i;last=nodes[i].subtree_end end
    end
    return selected, nil, roots
end

-- Load exact visible-node ranges. Each chapter is read once, even if several
-- selected anchors live there; parent selections absorb descendant selections.
function R.loadNodes(ctx, indices, done)
    local selected,err,roots=R.nodeSelection(ctx,indices)
    local stopped,active=false,nil
    local handle={cancel=function() stopped=true;if active and active.cancel then active.cancel() end end}
    local function finish(c,e)
        if stopped then return end
        stopped=true;done(c,e)
    end
    if not selected then finish(nil,err);return handle end
    local requests,by_chapter={},{}
    local function request(i,anchor)
        local r=by_chapter[i]
        if not r then r={index=i,anchors={}};by_chapter[i]=r;requests[#requests+1]=r end
        if anchor then r.anchors[anchor]=true else r.full=true end
    end
    for _,i in ipairs(roots) do
        local n=ctx.nodes[i]
        if n.kind=='anchor' then request(n.chapter_index,n.anchor_index)
        else
            for j=i,n.subtree_end do
                local child=ctx.nodes[j]
                if child.kind=='chapter' then request(child.chapter_index) end
            end
        end
    end
    table.sort(requests,function(a,b) return a.index<b.index end)
    if #requests==0 or #requests>R.max_entries then finish(nil,'所选范围必须包含1至2048章。');return handle end
    local chapter_indices={}
    for _,r in ipairs(requests) do chapter_indices[#chapter_indices+1]=r.index end
    local names,continuous={},true
    for j,i in ipairs(roots) do
        names[#names+1]=ctx.nodes[i].title
        if j>1 and i~=ctx.nodes[roots[j-1]].subtree_end+1 then continuous=false end
    end
    local title=#names==1 and names[1] or (names[1]..' — '..names[#names]..'（'..#names..'项'..(continuous and '' or '，非连续')..'）')
    if not ctx.chapter_mode then
        active=R.loadSelection(ctx,chapter_indices,function(c,e)
            if c then c.selected_nodes=selected;c.chapter=title end
            finish(c,e)
        end)
        return handle
    end
    local first,last=chapter_indices[1],chapter_indices[#chapter_indices]
    local result={version=1,scope='range',book=ctx.book,chapter=title,source_id=ctx.source_id,
        stable_id=ctx.stable_id,path=ctx.path,range_start=first,range_end=last,
        range_ids={tostring(ctx.toc[first].uid or ctx.toc[first].idx),tostring(ctx.toc[last].uid or ctx.toc[last].idx)},
        selected_nodes=selected,selected_indices=chapter_indices,sections={},has_images=false,
        thought='',reason='',stance='未表态',page=ctx.page}
    local parts,total,pos={},0,0
    local function add(text,title,path,entry,anchor,img)
        if not text or M.trim(text)=='' then return nil,'所选范围没有正文。' end
        local block='【'..title..'】\n'..text
        total=total+#block+(#parts>0 and 2 or 0)
        if total>R.limit then return nil,'所选范围超过3 MiB；未截取、未发送。' end
        parts[#parts+1]=block
        result.sections[#result.sections+1]={title=title,text=text,path=path,idx=entry.idx,uid=entry.uid,anchor_index=anchor}
        result.has_images=result.has_images or not not img
        return true
    end
    local step
    local function read(r,path)
        if stopped then return end
        local f=io.open(path,'rb')
        if not f then finish(nil,'所选章节缓存缺失，未分析部分内容。');return end
        local html=f:read(Chapter.file_limit+1);f:close()
        if not html or #html>Chapter.file_limit then finish(nil,'章节文件超过16 MiB；未截取、未发送。');return end
        local entry=ctx.toc[r.index]
        local ok,error
        if r.full then
            local text,e,img=Chapter.fromHtml(html)
            if not text then finish(nil,e);return end
            ok,error=add(text,entry.title,path,entry,nil,img)
        else
            local ranges,e=Chapter.anchorRanges(html,entry.anchors)
            if not ranges then finish(nil,e);return end
            local anchors={};for a in pairs(r.anchors) do anchors[#anchors+1]=a end;table.sort(anchors)
            local covered=0
            for _,a in ipairs(anchors) do
                local span=ranges[a]
                if not span then finish(nil,'所选子节不存在，未分析部分内容。');return end
                if span.first>=covered then
                    local text,why,img=Chapter.sliceHtml(html,span.first,span.last)
                    if not text then finish(nil,why);return end
                    ok,error=add(text,entry.anchors[a].title,path,entry,a,img)
                    if not ok then break end
                    covered=span.last
                end
            end
        end
        if not ok then finish(nil,error);return end
        defer(step)
    end
    step=function()
        if stopped then return end
        pos=pos+1;local r=requests[pos]
        if not r then result.quote=table.concat(parts,'\n\n');finish(result);return end
        local path=require('utils.paths').chapterPath(ctx.stable_id,r.index,ctx.source_id)
        local f=io.open(path,'rb')
        if f then f:close();read(r,path);return end
        local source=ctx.source
        if not source or not source.prefetchChaptersAsync then finish(nil,'所选章节未缓存，请先缓存。');return end
        if not require('ui/network/manager'):isConnected() then finish(nil,'所选章节未缓存，请联网后重试。');return end
        local delivered=false
        active=source:prefetchChaptersAsync(ctx.identity,ctx.raw_toc,r.index-1,1,function(_cached,n,failed,e)
            if stopped or delivered then return end
            delivered=true
            if n~=1 or (failed and failed>0) then finish(nil,e or '章节未完整获取，未分析部分内容。');return end
            read(r,path)
        end)
    end
    defer(step);return handle
end
return R
