-- A single native, non-paginated e-ink canvas. Repaint only after user actions.
local Modal=require('ui.themes.widgets.modal')
local UI=require('ui/uimanager')
local Screen=require('device').screen
local Geom=require('ui/geometry')
local GestureRange=require('ui/gesturerange')
local BB=require('ffi/blitbuffer')
local T=require('zhiye.graph_text')
local D=require('zhiye.diagram')
local L=require('zhiye.graph_layout')
local A=require('zhiye.analysis')
local Canvas=Modal:extend{covers_fullscreen=true,swipe_dismiss='off'}
local function round(v) return math.floor(v+0.5) end
local text=T.paint
local function line(bb,x1,y1,x2,y2,width,dashed)
    x1,y1,x2,y2=round(x1),round(y1),round(x2),round(y2)
    local dx,dy=x2-x1,y2-y1;local len=math.max(math.abs(dx),math.abs(dy))
    if len==0 then return end
    if not dashed and (dx==0 or dy==0) then
        bb:paintRect(math.min(x1,x2),math.min(y1,y2),math.max(width,math.abs(dx)),math.max(width,math.abs(dy)),BB.COLOR_BLACK)
    else
        for d=0,len do
            if not dashed or math.floor(d/9)%2==0 then bb:paintRect(round(x1+dx*d/len),round(y1+dy*d/len),width,width,BB.COLOR_BLACK) end
        end
    end
end
function Canvas:init()
    Modal.init(self)
    self.graph=L.build(self.card.analysis,T.nodeHeights(self.card.analysis))
    self.secondary_count=0
    for _,e in ipairs(self.graph.edges) do if e.secondary then self.secondary_count=self.secondary_count+1 end end
    -- A definition-only graph must not open with all its relationships hidden.
    self.show_secondary=self.secondary_count>0 and self.secondary_count==#self.graph.edges
    self.step=self.stepping and 1 or self.graph.steps
    self:updateView()
    self.ges_events.TapModal=nil
    for _,event in ipairs({'Tap','Pan','PanRelease','Swipe'}) do
        local ges=({Tap='tap',Pan='pan',PanRelease='pan_release',Swipe='swipe'})[event]
        self.ges_events[event]={GestureRange:new{ges=ges,range=self.dimen}}
    end
    self.key_events.GraphForward={{{'RPgFwd','LPgFwd'}},event='GraphPage',args=1}
    self.key_events.GraphBack={{{'RPgBack','LPgBack'}},event='GraphPage',args=-1}
end
function Canvas:updateView()
    self.bar=Screen:scaleBySize(48);self.font=Screen:scaleBySize(18)
    self.vp={w=self.dimen.w,h=self.dimen.h-self.bar*4,y=self.bar*2}
    self:fit()
end
function Canvas:fit()
    self.view={scale=L.fit(self.graph,self.vp.w,self.vp.h),x=0,y=0}
end
function Canvas:refresh() UI:setDirty(self,'ui') end
function Canvas:toggleSecondary()
    self.show_secondary=not self.show_secondary
    self:refresh()
end
function Canvas:labelNotice()
    local count,critical=0,false
    for _,e in ipairs(self.graph.edges) do
        if e.label_in_details and e.show_at<=self.step and (not e.secondary or self.show_secondary) then
            count=count+1
            critical=critical or e.tag:find('批评',1,true)~=nil or e.tag:find('缺口',1,true)~=nil or e.tag:find('待核对',1,true)~=nil
        end
    end
    if count>0 then return count..' 条连线标签见「关系」'..(critical and ' · 含批评/缺口' or ''),count end
end
function Canvas:offset()
    return math.max(0,(self.vp.w-self.graph.width*self.view.scale)/2),
        math.max(0,(self.vp.h-self.graph.height*self.view.scale)/2)
end
function Canvas:argumentText(g)
    local premises={}
    for _,id in ipairs(g.premises) do
        local v=self.graph.by[id]
        premises[#premises+1]=id..'：'..(v and v.node and v.node.text or id)
    end
    local conclusion=self.graph.by[g.conclusion]
    return '前提与依据\n'..table.concat(premises,'\n\n')
        ..'\n\n推导关系\n'..D.supportLabel(g)..' · '..(g.method or '未说明')..' · '..(g.form or '未说明')..' · '..D.label(g,self.card.analysis)
        ..'\n'..D.supportExplanation(g)..'\n'..(g.explanation or '')
        ..'\n\n结论\n'..g.conclusion..'：'..(conclusion and conclusion.node and conclusion.node.text or g.conclusion)
        ..'\n\n原文依据\n'..A.evidenceText(g.evidence,self.card)
end
function Canvas:details(v)
    local content,title
    if v.node then
        local n=v.node;title=n.id..' · '..n.origin
        content=n.text..'\n\n'..n.detail..'\n\n'..A.evidenceText(n.evidence,self.card)
        for _,g in ipairs(self.card.analysis.arguments) do
            local involved=g.conclusion==n.id
            for _,id in ipairs(g.premises) do involved=involved or id==n.id end
            if involved then content=content..'\n\n'..self:argumentText(g) end
        end
    else
        local g=v.argument;title=v.ref..' · '..D.supportLabel(g)
        content=self:argumentText(g)
    end
    require('ui.themes.widgets.text_viewer'):new{title=title,text=content}:show()
end
function Canvas:relations()
    local items={};local a=self.card.analysis
    if self.card.analysis_partial then
        items[#items+1]={text="部分结果 · 未采用的推导",callback=function()
            require('ui.themes.widgets.text_viewer'):new{title='未采用的推导',text=require('zhiye.model').partialDetails(self.card)}:show()
        end}
    end
    local omitted={}
    for _,e in ipairs(self.graph.edges) do if e.label_in_details then omitted[e.ref]=true end end
    for i,g in ipairs(a.arguments) do
        local index,group=i,g
        items[#items+1]={text='R'..i..' · '..D.supportLabel(g)..' · '..g.status..(omitted['R'..i] and '（图中标签见此）' or ''),callback=function()
            require('ui.themes.widgets.text_viewer'):new{title='R'..index..' · '..group.form,text=self:argumentText(group)}:show()
        end}
    end
    for i,l in ipairs(a.links) do
        local link=l
        items[#items+1]={text='L'..i..' · '..l.relation..(omitted['L'..i] and '（图中标签见此）' or ''),callback=function()
            require('ui.themes.widgets.text_viewer'):new{title=link.relation,text=link.from..' → '..link.to..'\n\n'..link.label}:show()
        end}
    end
    if #items==0 then
        require('ui.themes.widgets.text_viewer'):new{title='没有推导关系',text=a.note}:show()
    else require('ui.themes.widgets.list'):new{title=self.card.analysis_partial and '部分结果 · 关系说明' or '关系说明 · 编号对应图中连线',items=items}:show() end
end
function Canvas:draw(bb,x,y)
    self.dimen.x,self.dimen.y=x,y
    bb:paintRect(x,y,self.dimen.w,self.dimen.h,BB.COLOR_WHITE)
    self.buttons={}
    local function button(label,bx,by,bw,cb)
        bb:paintBorder(x+round(bx),y+round(by),round(bw),self.bar,1,BB.COLOR_BLACK)
        text(bb,label,x+bx+5,y+by+10,bw-10,self.bar-12,self.font,true)
        self.buttons[#self.buttons+1]={x=bx,y=by,w=bw,h=self.bar,callback=cb}
    end
    local w=self.dimen.w;local side=self.bar*1.6
    local filtered=self.secondary_count>0 and not self.show_secondary
    text(bb,self.card.analysis_partial and '知页 · 部分逻辑图' or (filtered and '知页 · 主推导' or '知页 · 完整逻辑图'),x+14,y+12,w-side*3,self.bar-14,self.font)
    if self.secondary_count>0 then
        button(self.show_secondary and '收起补充' or ('补充 '..self.secondary_count),w-side*3,0,side,function() self:toggleSecondary() end)
    end
    local label_notice=self:labelNotice()
    button(label_notice and '关系 !' or '关系',w-side*2,0,side,function() self:relations() end)
    button('关闭',w-side,0,side,function() self:close() end)
    local stage,hint=L.stage(self.graph,self.step)
    local status=self.stepping and (self.step..'/'..self.graph.steps..' '..stage..'\n'..hint)
        or (filtered and ('已收起 '..self.secondary_count..' 条解释/相关线 · 点框看全文与原文') or '全关系 · 点框看全文与原文，放大后拖动')
    if self.card.analysis_partial then
        local partial='部分结果 · '..#self.card.analysis_partial.omitted..' 组未绘制，见「关系」'
        status=self.stepping and (self.step..'/'..self.graph.steps..' '..stage..' · '..partial..'\n'..(label_notice or hint))
            or partial..(label_notice and ('\n'..label_notice) or '')
    elseif self.stepping and label_notice then
        status=self.step..'/'..self.graph.steps..' '..stage..'\n'..label_notice
    elseif label_notice then status=label_notice end
    text(bb,status,x+14,y+self.bar+8,w-28,self.bar-10,self.font*0.85)
    local surface=BB.new(self.vp.w,self.vp.h,BB.TYPE_BB8);surface:fill(BB.COLOR_WHITE)
    local s=self.view.scale;local ox,oy=self:offset()
    local function px(v) return (v-self.view.x)*s+ox end
    local function py(v) return (v-self.view.y)*s+oy end
    for _,e in ipairs(self.graph.edges) do
        if e.show_at<=self.step and (not e.secondary or self.show_secondary) then
            local points=e.points;local lw=math.max(1,round(2*s))
            for i=2,#points do local p,q=points[i-1],points[i];line(surface,px(p[1]),py(p[2]),px(q[1]),py(q[2]),lw,e.dashed) end
            local p=points[#points];local ax,ay=px(p[1]),py(p[2])
            local prev=points[#points-1]
            local dx,dy=p[1]-prev[1],p[2]-prev[2];local len=math.sqrt(dx*dx+dy*dy)
            if len>0 then
                dx,dy=dx/len,dy/len
                line(surface,ax-9*s*dx+5*s*dy,ay-9*s*dy-5*s*dx,ax,ay,lw)
                line(surface,ax-9*s*dx-5*s*dy,ay-9*s*dy+5*s*dx,ax,ay,lw)
            end
            if e.label then text(surface,e.tag or e.ref,px(e.label[1]),py(e.label[2]),(e.label[3] or 110)*s,22*s,17*s) end
        end
    end
    for _,v in ipairs(self.graph.nodes) do
        local nx,ny=px(v.x),py(v.y);local nw,nh=v.w*s,v.h*s
        local placeholder=self.stepping and self.step==2 and v.show_at==3
        if (v.show_at<=self.step or placeholder) and nx+nw>0 and ny+nh>0 and nx<self.vp.w and ny<self.vp.h then
            surface:paintRect(round(nx),round(ny),round(nw),round(nh),BB.COLOR_WHITE)
            if placeholder then
                text(surface,v.id..' · 结论待展开',nx+12*s,ny+9*s,nw-24*s,30*s,22*s)
                text(surface,'第3步显示原有结论',nx+12*s,ny+43*s,nw-24*s,nh-53*s,24*s)
            elseif v.node then
                text(surface,v.id..' · '..v.node.origin,nx+12*s,ny+9*s,nw-24*s,30*s,22*s)
                text(surface,v.node.text,nx+12*s,ny+43*s,nw-24*s,nh-53*s,28*s)
            else
                local status=v.argument.status=='作者批评' and ' · 批评' or v.argument.status=='有缺口' and ' · 缺口' or ''
                local conclusion=self.graph.by[v.argument.conclusion]
                if v.argument.status=='作者批评' and conclusion and conclusion.node.origin=='作者反驳' then status=' · 待核对' end
                text(surface,v.ref..' · '..D.supportLabel(v.argument)..status,nx+6*s,ny+10*s,nw-12*s,nh-12*s,22*s,true)
            end
            -- Text widgets may paint their line-height background beyond the
            -- requested height; draw the compact control border last.
            surface:paintBorder(round(nx),round(ny),round(nw),round(nh),math.max(1,round(2*s)),BB.COLOR_BLACK)
        end
    end
    if #self.graph.nodes==0 then text(surface,'本范围没有可绘制的推导关系。\n\n'..self.card.analysis.note,24,24,self.vp.w-48,self.vp.h-48,self.font) end
    bb:blitFrom(surface,x,y+self.vp.y,0,0,self.vp.w,self.vp.h);surface:free()
    local bottom=self.dimen.h-self.bar*2
    button('缩小',0,bottom,w/3,function() L.zoom(self.view,self.graph,self.vp.w,self.vp.h,self.view.scale/1.4);self:refresh() end)
    button('放大',w/3,bottom,w/3,function() L.zoom(self.view,self.graph,self.vp.w,self.vp.h,self.view.scale*1.4);self:refresh() end)
    button('全图复位',w*2/3,bottom,w/3,function() self:fit();self:refresh() end)
    button('上一步',0,bottom+self.bar,w/3,function() self:advance(-1) end)
    button(#self.graph.nodes==0 and '无可展开内容' or (self.stepping and '显示全部' or '分三步展开'),w/3,bottom+self.bar,w/3,function()
        if #self.graph.nodes==0 then return end
        self.stepping=not self.stepping;self.step=self.stepping and 1 or self.graph.steps;self:refresh()
    end)
    button('下一步',w*2/3,bottom+self.bar,w/3,function() self:advance(1) end)
end
function Canvas:paintTo(bb,x,y)
    if self._broken then return end
    local ok=require('ui.guard').call('zhiye graph canvas',function() self:draw(bb,x,y);return true end)
    if not ok then self._broken=true;UI:nextTick(function() self:close() end) end
end
function Canvas:advance(delta)
    if #self.graph.nodes==0 then return true end
    if not self.stepping then self.stepping=true;self.step=delta>0 and 1 or self.graph.steps
    else self.step=math.max(1,math.min(self.graph.steps,self.step+delta)) end
    self:refresh();return true
end
function Canvas:onGraphPage(delta) return self:advance(delta) end
function Canvas:onBookWindowPage(delta) return self:advance(delta) end
function Canvas:onTap(_,ges)
    local x,y=ges.pos.x-self.dimen.x,ges.pos.y-self.dimen.y
    for _,b in ipairs(self.buttons or {}) do
        if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then b.callback();return true end
    end
    if y>=self.vp.y and y<self.vp.y+self.vp.h then
        local ox,oy=self:offset()
        local v=L.hit(self.graph,(x-ox)/self.view.scale+self.view.x,(y-self.vp.y-oy)/self.view.scale+self.view.y,self.step)
        if v then self:details(v) end
    end
    return true
end
function Canvas:pan(dx,dy)
    self.view.x=self.view.x-dx/self.view.scale;self.view.y=self.view.y-dy/self.view.scale
    L.clamp(self.view,self.graph,self.vp.w,self.vp.h);self:refresh()
end
function Canvas:onPan(_,ges) self.pending_pan=ges.relative;return true end
function Canvas:onPanRelease()
    local p=self.pending_pan;self.pending_pan=nil;if p then self:pan(p.x,p.y) end;return true
end
function Canvas:onSwipe(_,ges)
    self.pending_pan=nil
    local d=ges.distance or self.vp.h/3
    local dirs={north={0,-d},south={0,d},east={d,0},west={-d,0}}
    local p=dirs[ges.direction];if p then self:pan(p[1],p[2]);return true end
    return false -- retain KOReader's diagonal screenshot gesture
end
return Canvas
