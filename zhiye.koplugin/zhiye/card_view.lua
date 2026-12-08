-- Presentation only: keep saved results intact, avoid repeating summaries and sources.
local V={}
local function esc(s) return tostring(s or ''):gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;'):gsub('"','&quot;') end
local function p(s) return '<p>'..esc(s):gsub('\n','<br/>')..'</p>' end
local function paragraphs(s)
    local out={}
    -- Preserve the supplied wording and numbering; blank lines separate prose,
    -- individual reason lines stay separate without inventing inference arrows.
    for block in (tostring(s or '')..'\n\n'):gmatch('(.-)\n%s*\n') do
        if block~='' then out[#out+1]=p(block) end
    end
    return table.concat(out,'\n')
end
-- Formatting is display-only. Insert paragraph breaks without rewriting saved
-- wording, and count UTF-8 characters rather than cutting multibyte text.
local function chars(s)
    local out={}
    for ch in tostring(s or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do out[#out+1]=ch end
    return out
end
local function flowing(s)
    s=tostring(s or '')
    local labels={'可迁移的机制','可迁移机制','应用场景一','应用场景二','应用场景三','应用场景四',
        '适用前提','必要前提','场景一','场景二','场景三','场景四','应用：','应用:','前提：','前提:'}
    -- One left-to-right pass prefers the longest label at the same position.
    -- It cannot split 场景一 inside an already matched 应用场景一.
    local marked,at={},1
    while at<=#s do
        local first,matched
        for _,label in ipairs(labels) do
            local pos=s:find(label,at,true)
            if pos and (not first or pos<first or (pos==first and #label>#matched)) then first,matched=pos,label end
        end
        if not first then marked[#marked+1]=s:sub(at);break end
        marked[#marked+1]=s:sub(at,first-1);marked[#marked+1]='\n\n';marked[#marked+1]=matched
        at=first+#matched
    end
    s=table.concat(marked)
    -- Numbering only follows a boundary; decimal values such as 3.14 stay whole.
    for _,stop in ipairs({'。','；','！','？','\n'}) do
        s=s:gsub('('..stop..')(%s*)(%d+%.%s+)', '%1\n\n%3')
        s=s:gsub('('..stop..')(%s*)(%d+、)', '%1\n\n%3')
    end
    local out,n={},0
    for _,ch in ipairs(chars(s)) do
        out[#out+1]=ch
        n=ch=='\n' and 0 or n+1
        if n>=110 and (ch=='。' or ch=='！' or ch=='？' or ch==';' or ch=='；') then
            out[#out+1]='\n\n';n=0
        end
    end
    return table.concat(out)
end
local function reasoning(s)
    local out={}
    for line in flowing(s):gmatch('[^\r\n]+') do out[#out+1]=p(line) end
    return table.concat(out,'\n')
end
function V.needsAuthorPreview(c)
    return not c.kind and c.ai and #chars(c.ai.claim)>240 or false
end
local function opening(s)
    local all=chars(s)
    local last=math.min(#all,240)
    for i=last,160,-1 do
        if all[i]=='。' or all[i]=='！' or all[i]=='？' then last=i;break end
    end
    return table.concat(all,'',1,last)..(last<#all and '…' or '')
end
function V.fullAuthorContent(c)
    local value=c.ai and c.ai.claim or ''
    return {html='<html><body><h1>完整作者说明</h1>'..reasoning(value)..'</body></html>',
        text=value,css=V.css}
end
local function reasonOutline(value)
    local raw=tostring(value or '')
    -- Recognize real numbered steps before taking excerpts. Avoid the prose
    -- formatter's sentence wrapping, which must not invent additional steps.
    local separated=raw
    for _,stop in ipairs({'。','；','！','？','\n'}) do
        separated=separated:gsub('('..stop..')%s*(%d+%.%s+)', '%1\n%2')
        separated=separated:gsub('('..stop..')%s*(%d+、)', '%1\n%2')
    end
    local blocks={}
    for line in separated:gmatch('[^\r\n]+') do
        line=line:match('^%s*(.-)%s*$')
        if line~='' then
            local numbered=line:match('^%d+%.%s+') or line:match('^%d+、')
            if numbered or #blocks==0 then blocks[#blocks+1]=line
            else blocks[#blocks]=blocks[#blocks]..' '..line end
        end
    end
    local excerpt,shortened={},#blocks>4
    local limit=#chars(raw)<=240 and 240 or 60
    for i=1,math.min(#blocks,4) do
        local all=chars(blocks[i]);local ending=math.min(#all,limit)
        if #all>limit then
            for j=limit,math.min(24,limit),-1 do
                if all[j]=='。' or all[j]=='！' or all[j]=='？' or all[j]=='；' then ending=j;break end
            end
            shortened=true
        end
        local line=table.concat(all,'',1,ending)
        if ending<#all then line=line..'…' end
        if not line:match('^%d+%.%s+') and not line:match('^%d+、') then line=i..'. '..line end
        excerpt[#excerpt+1]=line
    end
    return excerpt,shortened
end
function V.fullReasonContent(c)
    local value=c.ai and c.ai.reason or ''
    return {html='<html><body><h1>完整论证说明</h1>'..reasoning(value)..'</body></html>',text=value,css=V.css}
end
V.css=[[body{color:#000;background:#fff;line-height:1.6;} h1{font-size:120%;font-weight:normal;margin:0 0 .4em;} h2{font-size:110%;font-weight:normal;margin:1em 0 .4em;page-break-after:avoid;} h3{font-size:95%;font-weight:normal;margin:1em 0 .4em;page-break-after:avoid;} p{margin:.4em 0 .8em;font-weight:normal;} .meta{font-size:85%;border-bottom:1px solid #000;padding-bottom:.6em;} .source{font-size:90%;border-left:2px solid #000;padding-left:.7em;margin:.7em 0 1em;} .item{margin-bottom:1.2em;} .preview-note{font-size:85%;} .reading-page h1{font-size:100%;margin:0 0 .2em;} .reading-page h2{margin:.5em 0 .3em;} .reading-page .meta{padding-bottom:.3em;} .own{border-top:1px solid #000;padding-top:.6em;}]]
function V.content(c,view)
    if not c.kind and view=='author' then
        local claim=V.content(c,'claim')
        if not c.ai then return claim end
        local reason=V.content(c,'reason')
        return {pages={claim,reason},html=claim.html,text=claim.text..'\n\n'..reason.text,css=V.css}
    end
    local M=require('zhiye.model')
    -- The omitted view preserves the original single-document API for callers
    -- other than the new reader tabs, including existing concept/graph cards.
    local split=not c.kind and (view=='claim' or view=='reason' or view=='transfer')
    local title,scope=c.book,c.chapter or '选段'
    if split then
        local name=chars(title)
        if #name>24 then title=table.concat(name,'',1,23)..'…' end
        if #chars(scope)>28 then
            scope=(c.scope=='range' or c.scope=='chapter') and '所选范围 · 更多查看完整范围' or '所选原文 · 更多查看完整原文'
        end
    end
    local plain={'《'..title..'》\n'..scope..' · AI 参考'}
    local out={'<html><body'..(split and ' class="reading-page"' or '')..'><h1>'..esc(title)..'</h1><div class="meta">'..esc(scope)..' · AI 参考</div>'}
    local partial=M.partialNote(c)
    if partial then out[#out+1]='<h2>部分结果 · 需核对</h2>'..p(partial) end
    local note=M.recoveryNote(c)
    if note then out[#out+1]=p(note) end
    local result=c.kind and c.analysis or c.ai
    if not result then
        out[#out+1]='<h2>准备好了</h2>'..p('点击生成，分析所选范围。原文可在「更多 → 查看原文」核对。')
    elseif c.kind=='concepts' then
        if #result.items==0 then out[#out+1]=p(result.note) end
        for i,v in ipairs(result.items) do
            out[#out+1]='<div class="item"><h2>'..i..' / '..#result.items..'　'..esc(v.word)..'</h2>'..p(v.meaning)
            for _,e in ipairs(v.evidence) do out[#out+1]='<div class="source">'..esc(e.quote)..'</div>' end
            out[#out+1]='</div>'
        end
    elseif c.kind=='graph' then
        if not partial then out[#out+1]='<h2>论述主线</h2>'..p(result.note) end
        out[#out+1]=p(#result.nodes..' 个命题 · '..#result.arguments..' 组推断 · '..#result.links..' 条补充关系')
        out[#out+1]=p('点「查看逻辑图」打开整图。点框查看完整命题与出处，点「关系」核对推断方式。')
    else
        local sections=view=='claim' and {{'作者说了什么','claim'}}
            or view=='reason' and {{'作者怎样说明','reason'}}
            or view=='transfer' and {{'逻辑推广 · AI 延伸','transfer'},{'想一想','question'}}
            or {{'作者说了什么','claim'},{'作者怎样说明','reason'},{'逻辑推广 · AI 延伸','transfer'},{'想一想','question'}}
        for _,v in ipairs(sections) do
            local value=result[v[2]] or '尚未生成逻辑推广，可点「再理解」更新。'
            local heading=v[1]
            local preview=view=='claim' and v[2]=='claim' and V.needsAuthorPreview(c)
            if preview then value=opening(value);heading=heading..' · 开头预览' end
            local body=(v[2]=='reason' or v[2]=='transfer' or (view=='claim' and v[2]=='claim')) and reasoning(value) or paragraphs(value)
            local section='<h2>'..heading..'</h2>'..body
            if preview then
                local hint='开头预览；完整内容见「更多 → 完整作者说明」。'
                section=section..'<p class="preview-note">'..hint..'</p>'
                value=value..'\n\n'..hint
            end
            if view=='reason' then
                local lines,shortened=reasonOutline(value)
                value=table.concat(lines,'\n\n')
                section='<h2>'..heading..(shortened and ' · 步骤节选' or '')..'</h2>'
                for _,line in ipairs(lines) do section=section..p(line) end
                if shortened then
                    local hint='按原顺序摘取步骤开头；完整论证见「更多 → 完整论证说明」。'
                    section=section..'<p class="preview-note">'..hint..'</p>'
                    value=value..'\n\n'..hint
                end
            end
            out[#out+1]=section
            plain[#plain+1]=heading..'\n'..((v[2]=='reason' or v[2]=='transfer') and flowing(value) or value)
        end
    end
    if (view~='claim' and view~='reason') or c.kind then
        if M.trim(c.thought)~='' then
            out[#out+1]='<div class="own"><h2>我的理解</h2>'..paragraphs(c.thought)..'</div>'
            plain[#plain+1]='我的理解\n'..c.thought
        end
        if c.kind~='concepts' and c.stance and c.stance~='未表态' then
            out[#out+1]=p('我的立场：'..c.stance)..(M.trim(c.reason)~='' and p(c.reason) or '')
            plain[#plain+1]='我的立场：'..c.stance..'\n'..(c.reason or '')
        end
    end
    if split and not result then plain[#plain+1]='尚未生成。点击生成，分析所选范围。' end
    out[#out+1]='</body></html>'
    return {html=table.concat(out,'\n'),text=split and table.concat(plain,'\n\n') or M.body(c),css=V.css}
end

function V.bookContent(job,view)
    local title=type(job.book)=='string' and job.book or job.title or '全书逻辑总结'
    local cv=job.coverage or {}
    local coverage=job.mode=='overview' and '关键片段概览 · 未阅读全文 · AI 参考' or job.coverage_text
    if not coverage then
        coverage=type(cv.loaded)=='number' and type(cv.total)=='number'
            and ('已载入已识别材料 '..cv.loaded..' / '..cv.total..' 份 · AI 参考')
            or ('已识别材料 '..#(job.materials or {})..' 份 · AI 参考')
        if job.status=='incomplete' or #(cv.missing or {})>0 then coverage='部分材料总结 · '..coverage end
        if #(cv.missing or {})>0 then coverage=coverage..' · 缺失 '..#cv.missing..' 份' end
        if cv.images==true or (type(cv.images)=='number' and cv.images>0) then coverage=coverage..' · 含图片，分析仅覆盖文字' end
        for _,note in ipairs(cv.notes or {}) do if type(note)=='string' then coverage=coverage..'\n'..note end end
    end
    local out={'<html><body><h1>'..esc(title)..'</h1><div class="meta">'..esc(coverage)..'</div>'}
    local plain={'《'..title..'》',coverage}
    local function section(heading,value)
        if type(value)~='string' or value=='' then return end
        out[#out+1]='<h2>'..esc(heading)..'</h2>'..paragraphs(value)
        plain[#plain+1]=heading..'\n'..value
    end
    local function chapters(value)
        if type(value)=='string' and value~='' then
            out[#out+1]='<div class="meta">'..esc(value)..'</div>'
            plain[#plain+1]=value
        end
    end
    local result=job.result
    if not result then section('尚未完成','材料提炼完成后，这里会显示全书总结。')
    elseif view=='framework' then
        for i,item in ipairs(result.framework or {}) do
            section(i..'　'..(item.title or '叙述部分'),item.summary)
            chapters(item.chapters)
            section('承接关系 · AI 归纳',item.connection)
        end
    elseif view=='conclusions' then
        for i,item in ipairs(result.conclusions or {}) do
            section(i..'　'..(item.origin or 'AI 归纳'),item.statement)
            chapters(item.chapters)
            section('说明',item.explanation)
        end
        if type(job.thought)=='string' and job.thought~='' then section('我的判断',job.thought) end
    else
        section('全书内容',result.overview)
        section('整书主旨 · AI 归纳',result.thesis)
    end
    out[#out+1]='</body></html>'
    -- Source identifiers stay in job.result for audit/export. Chapter labels are
    -- plain text; no source links or chapter-expansion controls are rendered.
    return {html=table.concat(out,'\n'),text=table.concat(plain,'\n\n'),css=V.css}
end
return V
