-- Native text metrics and bounded painting, shared by layout and canvas.
local Text=require('ui/widget/textboxwidget')
local Font=require('ui/font')
local Screen=require('device').screen
local BB=require('ffi/blitbuffer')
local T={}
local function round(v) return math.floor(v+0.5) end
local function fontSize(px)
    return math.max(1,round(px/(Screen:scaleBySize(100)/100)))
end
local function widget(s,w,size,center)
    -- No height: native shaping measures every line, including glyph descenders.
    return Text:new{text=s,face=Font:getFace('cfont',size),width=math.max(1,round(w)),
        alignment=center and 'center' or 'left',line_height=0.15}
end
function T.height(s,w,size)
    local t=widget(s,w,fontSize(size));local h=t:getSize().h;t:free();return h
end
function T.nodeHeights(a)
    local heights={}
    for _,n in ipairs(a.nodes or {}) do heights[n.id]=math.max(176,53+T.height(n.text,296,28)+8) end
    return heights
end
function T.paint(bb,s,x,y,w,h,size,center)
    w,h=round(w),round(h)
    if w<2 or h<2 then return end
    local fs=fontSize(size)
    local t=widget(s,w,fs,center)
    local needed=t:getSize().h
    -- Integer font sizes can wrap one extra line after zooming. Fit the complete
    -- text at this scale instead of silently truncating it with an ellipsis.
    while needed>h and fs>1 do
        t:free();fs=fs-1;t=widget(s,w,fs,center);needed=t:getSize().h
    end
    local buffer=BB.new(w,h,BB.TYPE_BB8);buffer:fill(BB.COLOR_WHITE)
    t:paintTo(buffer,0,0);t:free()
    bb:blitFrom(buffer,round(x),round(y),0,0,w,h);buffer:free()
    return {height=needed,available=h,font_size=fs,fits=needed<=h}
end
return T
