-- Black/white graph groups with explicit inference gates. No animation timer.
local D={}
local function esc(s) return tostring(s or ''):gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;'):gsub('"','&quot;') end
function D.supportLabel(g)
    if g.mode=='共同前提' then return '共同支持' end
    return #(g.premises or {})>1 and '分别支持' or '支持'
end
function D.supportExplanation(g)
    if g.mode=='共同前提' then
        return '这组前提需要合在一起使用，不能把其中任意一条单独当成完整理由。这样的组合方式本身不代表结论已经得到充分证明。'
    end
    if #(g.premises or {})>1 then
        return '这些理由分别支持同一个结论，不要求全部理由同时成立。分别提供理由，不等于任意一条都足以充分证明结论。'
    end
    return '这条理由为结论提供支持。支持不等于充分证明，仍需核对理由是否成立以及推断方式。'
end
function D.units(a)
    local units={}
    for _,g in ipairs(a.arguments or {}) do
        if g.mode=='独立支持' then
            for _,id in ipairs(g.premises) do units[#units+1]={argument=g,premises={id},conclusion=g.conclusion} end
        else units[#units+1]={argument=g,premises=g.premises,conclusion=g.conclusion} end
    end
    for _,l in ipairs(a.links or {}) do units[#units+1]={link=l,premises={l.from},conclusion=l.to} end
    return units
end
function D.label(g,a)
    if a then
        local nodes={};for _,n in ipairs(a.nodes) do nodes[n.id]=n end
        if require('zhiye.analysis').attributionConflict(g,nodes) then return '归属待核对 · 请对照原文' end
    end
    if g.status=='作者批评' then return '作者批评 · 不作为有效推导' end
    if g.status=='有缺口' then return '有缺口 · 不补造前提' end
    if g.method=='归纳' or g.method=='类比' then return g.method..' · 或然支持' end
    if g.method=='因果解释' then return '机制解释 · 不等于证明' end
    return g.method..' · 需核对形式与前提'
end
function D.show(c,stepping)
    local page=require('zhiye.graph_canvas'):new{card=c,stepping=stepping}
    page:show();return page
end
return D
