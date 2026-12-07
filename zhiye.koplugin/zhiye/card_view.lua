-- Presentation only: keep saved results intact, avoid repeating summaries and sources.
local V={}
local function esc(s) return tostring(s or ''):gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;'):gsub('"','&quot;') end
local function p(s) return '<p>'..esc(s):gsub('\n','<br/>')..'</p>' end
V.css=[[body{color:#000;background:#fff;line-height:1.48;} h1{font-size:120%;font-weight:normal;margin:0 0 .4em;} h2{font-size:110%;margin:1em 0 .4em;page-break-after:avoid;} p{margin:.4em 0 .8em;} .meta{font-size:85%;border-bottom:1px solid #000;padding-bottom:.6em;} .source{font-size:90%;border-left:2px solid #000;padding-left:.7em;margin:.7em 0 1em;} .item{margin-bottom:1.2em;} .own{border-top:1px solid #000;padding-top:.6em;}]]
function V.content(c)
    local M=require('zhiye.model')
    local out={'<html><body><h1>'..esc(c.book)..'</h1><div class="meta">'..esc(c.chapter or '选段')..' · AI 参考</div>'}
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
        for _,v in ipairs({{'作者说了什么','claim'},{'如何说明','reason'},{'逻辑推广 · AI 延伸','transfer'},{'想一想','question'}}) do
            out[#out+1]='<h2>'..v[1]..'</h2>'..p(result[v[2]] or '尚未生成逻辑推广，可点「再理解」更新。')
        end
    end
    if M.trim(c.thought)~='' then out[#out+1]='<div class="own"><h2>我的理解</h2>'..p(c.thought)..'</div>' end
    if c.kind~='concepts' and c.stance and c.stance~='未表态' then out[#out+1]=p('我的立场：'..c.stance)..(M.trim(c.reason)~='' and p(c.reason) or '') end
    out[#out+1]='</body></html>'
    return {html=table.concat(out,'\n'),text=M.body(c),css=V.css}
end
return V
