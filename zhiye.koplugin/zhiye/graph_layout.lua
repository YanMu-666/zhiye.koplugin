-- Pure deterministic geometry: visibility toggles never change this layout.
local L={}
local Diagram=require('zhiye.diagram')
local function intersects(p,q,r,pad)
    pad=pad or 0
    local l,rr,t,b=r.x-pad,r.x+r.w+pad,r.y-pad,r.y+r.h+pad
    if p[1]==q[1] then return p[1]>l and p[1]<rr and math.max(p[2],q[2])>t and math.min(p[2],q[2])<b end
    return p[2]>t and p[2]<b and math.max(p[1],q[1])>l and math.min(p[1],q[1])<rr
end
local function overlap(a,b,pad)
    pad=pad or 0
    return a.x<b.x+b.w+pad and b.x<a.x+a.w+pad and a.y<b.y+b.h+pad and b.y<a.y+a.h+pad
end
local function simplify(points)
    local out={}
    for _,p in ipairs(points) do
        local last=out[#out]
        if not last or last[1]~=p[1] or last[2]~=p[2] then
            local before=out[#out-1]
            if before and ((before[1]==last[1] and last[1]==p[1]) or (before[2]==last[2] and last[2]==p[2])) then out[#out]=p
            else out[#out+1]=p end
        end
    end
    return out
end
local function congestion(p,q,a,b)
    local vertical=p[1]==q[1];local other=a[1]==b[1]
    if vertical==other then
        local fixed=vertical and 1 or 2;local axis=3-fixed
        if math.abs(p[fixed]-a[fixed])>2 then return 0 end
        local len=math.min(math.max(p[axis],q[axis]),math.max(a[axis],b[axis]))-math.max(math.min(p[axis],q[axis]),math.min(a[axis],b[axis]))
        return len>3 and 240+len*3 or 0
    end
    if not vertical then p,q,a,b=a,b,p,q end
    return p[1]>math.min(a[1],b[1]) and p[1]<math.max(a[1],b[1])
        and a[2]>math.min(p[2],q[2]) and a[2]<math.max(p[2],q[2]) and 50 or 0
end
function L.build(a,metrics)
    local out={nodes={},edges={},by={},width=0,height=0,steps=1}
    local real,ranked,gates={},{},{}
    for i,n in ipairs(a.nodes or {}) do
        local measured=type(metrics)=='table' and metrics[n.id]
        local height=type(measured)=='number' and measured==measured and measured<math.huge and math.max(176,measured) or 176
        local v={id=n.id,node=n,rank=0,w=320,h=height,order=i,show_at=1}
        out.nodes[#out.nodes+1]=v;real[#real+1]=v;out.by[v.id]=v
    end
    local function edge(from,to,ref,dashed,tag,secondary,joint)
        out.edges[#out.edges+1]={from=from,to=to,ref=ref,dashed=dashed,tag=ref..'·'..tag,
            secondary=not not secondary,joint=joint,index=#out.edges+1}
    end
    for i,g in ipairs(a.arguments or {}) do
        local ref='R'..i;local dashed=g.status~='作者认可'
        local tag=g.status=='作者批评' and '批评' or g.status=='有缺口' and '缺口' or Diagram.supportLabel(g)
        if g.status=='作者批评' and out.by[g.conclusion].node.origin=='作者反驳' then tag='待核对' end
        for _,id in ipairs(g.premises) do ranked[#ranked+1]={from=id,to=g.conclusion} end
        if g.mode=='共同前提' then
            local v={id='@'..i,argument=g,ref=ref,tag=tag,w=dashed and 240 or 160,h=48,
                order=#out.nodes+1,show_at=1,target=g.conclusion}
            out.nodes[#out.nodes+1]=v;out.by[v.id]=v;gates[#gates+1]=v
            for _,id in ipairs(g.premises) do edge(id,v.id,ref,dashed,tag,false,true) end
            edge(v.id,g.conclusion,ref,dashed,tag,false,true)
        else for _,id in ipairs(g.premises) do edge(id,g.conclusion,ref,dashed,tag) end end
    end
    local function reaches(from,target,seen)
        if from==target then return true end
        seen=seen or {};if seen[from] then return false end;seen[from]=true
        for _,e in ipairs(ranked) do if e.from==from and reaches(e.to,target,seen) then return true end end
        return false
    end
    for i,l in ipairs(a.links or {}) do
        edge(l.from,l.to,'L'..i,true,l.relation,l.relation=='解释' or l.relation=='相关')
        if l.relation=='因果' and not reaches(l.to,l.from) then
            local e={from=l.from,to=l.to};ranked[#ranked+1]=e
        end
    end
    -- Semantic rank excludes artificial conjunction controls.
    for _=1,#real do
        local changed=false
        for _,e in ipairs(ranked) do local s,t=out.by[e.from],out.by[e.to]
            if t.rank<=s.rank then t.rank=s.rank+1;changed=true end
        end
        if not changed then break end
    end
    -- Three teaching stages are presentation roles, not graph depth. Never add
    -- intermediate claims merely to fill a stage; all geometry below stays fixed.
    local incoming_role,outgoing_role={},{}
    local function role(from,to) outgoing_role[from]=true;incoming_role[to]=true end
    for _,g in ipairs(a.arguments or {}) do for _,id in ipairs(g.premises) do role(id,g.conclusion) end end
    local causal_count=0
    for _,link in ipairs(a.links or {}) do
        if link.relation=='因果' then role(link.from,link.to);causal_count=causal_count+1 end
    end
    out.inference_count=#(a.arguments or {});out.causal_count=causal_count
    out.premise_count=0;out.conclusion_count=0
    for _,v in ipairs(real) do
        if not incoming_role[v.id] then
            v.show_at=1;v.role=outgoing_role[v.id] and 'premise' or 'independent'
            if outgoing_role[v.id] then out.premise_count=out.premise_count+1 end
        elseif outgoing_role[v.id] then v.show_at=2;v.role='intermediate'
        else v.show_at=3;v.role='conclusion';out.conclusion_count=out.conclusion_count+1 end
    end
    for _,v in ipairs(gates) do v.show_at=2;v.role='joint' end
    out.steps=#real>0 and 3 or 1
    local levels,maxrank={},0
    for _,v in ipairs(real) do levels[v.rank]=levels[v.rank] or {};table.insert(levels[v.rank],v);maxrank=math.max(maxrank,v.rank) end
    -- Stable neighbor ordering; long edges influence ordering without visible dummy nodes.
    local position={}
    local function positions()
        for rank=0,maxrank do for i,v in ipairs(levels[rank] or {}) do position[v.id]=(i-0.5)/#levels[rank] end end
    end
    positions()
    for _=1,2 do for _,direction in ipairs({1,-1}) do
        local first,last,step=0,maxrank,1
        if direction<0 then first,last,step=maxrank,0,-1 end
        for rank=first,last,step do
            local scores={}
            for _,v in ipairs(levels[rank] or {}) do
                local sum,count=0,0
                for _,e in ipairs(ranked) do
                    local id=direction>0 and e.to==v.id and e.from or direction<0 and e.from==v.id and e.to
                    if id then sum=sum+position[id];count=count+1 end
                end
                scores[v.id]=count>0 and sum/count or position[v.id]
            end
            table.sort(levels[rank] or {},function(x,y)
                if scores[x.id]==scores[y.id] then return x.order<y.order end
                return scores[x.id]<scores[y.id]
            end)
            positions()
        end
    end end
    local columns=1
    for _,level in pairs(levels) do columns=math.max(columns,math.min(3,#level)) end
    local content_width=columns*320+(columns-1)*64
    local rows={}
    local function row(nodes)
        local r={nodes=nodes,h=0,index=#rows+1,outgoing={},incoming={}};rows[#rows+1]=r
        for _,v in ipairs(nodes) do v.row=r;r.h=math.max(r.h,v.h) end
    end
    for rank=0,maxrank do
        local level=levels[rank] or {}
        for first=1,#level,3 do
            local count=math.min(3,#level-first+1);local nodes,own={},{ };local gate_rows=0
            local left=(content_width-count*320-(count-1)*64)/2
            for j=0,count-1 do
                local v=level[first+j];v.x=left+j*384;nodes[#nodes+1]=v;own[v.id]={}
                for _,g in ipairs(gates) do if g.target==v.id then own[v.id][#own[v.id]+1]=g end end
                -- Wide status controls stack rather than overlapping the neighboring column.
                local narrow=true;for _,g in ipairs(own[v.id]) do if g.w>160 then narrow=false end end
                own[v.id].columns=narrow and 2 or 1
                gate_rows=math.max(gate_rows,math.ceil(#own[v.id]/own[v.id].columns))
            end
            for gr=1,gate_rows do
                local controls={}
                for _,v in ipairs(nodes) do
                    local list=own[v.id];local per=list.columns;local n=math.min(per,#list-(gr-1)*per)
                    local total=0;for j=1,n do total=total+list[(gr-1)*per+j].w end
                    total=total+math.max(0,n-1)*20;local x=v.x+v.w/2-total/2
                    for j=1,n do local g=list[(gr-1)*per+j];g.x=x;g.rank=rank-0.5;x=x+g.w+20;controls[#controls+1]=g end
                end
                row(controls)
            end
            row(nodes)
        end
    end
    for _,e in ipairs(out.edges) do local s,t=out.by[e.from],out.by[e.to]
        table.insert(s.row.outgoing,e);table.insert(t.row.incoming,e)
    end
    local y=48
    for i,r in ipairs(rows) do
        r.y=y;for _,v in ipairs(r.nodes) do v.y=y end
        local nextrow=rows[i+1];y=y+r.h+48+6*(#r.outgoing+(nextrow and #nextrow.incoming or 0))
    end
    local outgoing,incoming={},{}
    for _,e in ipairs(out.edges) do
        outgoing[e.from]=outgoing[e.from] or {};table.insert(outgoing[e.from],e)
        incoming[e.to]=incoming[e.to] or {};table.insert(incoming[e.to],e)
    end
    for _,v in ipairs(out.nodes) do
        local oe,ie=outgoing[v.id] or {},incoming[v.id] or {}
        local function sort_edges(list,field)
            table.sort(list,function(a,b)
                local x,z=out.by[a[field]],out.by[b[field]];local xx,zz=x.x+x.w/2,z.x+z.w/2
                return xx==zz and a.index<b.index or xx<zz
            end)
        end
        sort_edges(oe,'to');sort_edges(ie,'from')
        for i,e in ipairs(oe) do e.sx=v.x+v.w*i/(#oe+1) end
        for i,e in ipairs(ie) do e.tx=v.x+v.w*i/(#ie+1) end
    end
    for _,r in ipairs(rows) do
        for i,e in ipairs(r.outgoing) do e.depart=r.y+r.h+14+(i-1)*6 end
        for i,e in ipairs(r.incoming) do e.arrive=r.y-14-(i-1)*6 end
    end
    local routed={};local minbox,maxbox=0,content_width
    for _,v in ipairs(out.nodes) do minbox=math.min(minbox,v.x);maxbox=math.max(maxbox,v.x+v.w) end
    local route_order={};for _,e in ipairs(out.edges) do route_order[#route_order+1]=e end
    table.sort(route_order,function(a,b) if a.secondary~=b.secondary then return not a.secondary end;return a.index<b.index end)
    for _,e in ipairs(route_order) do
        local s,t=out.by[e.from],out.by[e.to]
        local first,last={e.sx,s.y+s.h},{e.tx,t.y};local start,finish={e.sx,e.depart},{e.tx,e.arrive}
        local best,best_score
        local function candidate(middle)
            local points={first};for _,p in ipairs(middle) do points[#points+1]=p end;points[#points+1]=last;points=simplify(points)
            local score=(#points-2)*24
            for i=2,#points do
                local p,q=points[i-1],points[i]
                for _,v in ipairs(out.nodes) do
                    local pad=8;if (v==s and i==2) or (v==t and i==#points) then pad=0 end
                    if intersects(p,q,v,pad) then return end
                end
                score=score+math.abs(p[1]-q[1])+math.abs(p[2]-q[2])
                for _,seg in ipairs(routed) do score=score+congestion(p,q,seg[1],seg[2]) end
            end
            if not best_score or score<best_score then best,best_score=points,score end
        end
        candidate({start,{e.tx,e.depart},finish});candidate({start,{e.sx,e.arrive},finish})
        if e.depart<=e.arrive then local mid=(e.depart+e.arrive)/2;candidate({start,{e.sx,mid},{e.tx,mid},finish}) end
        -- Internal free gutters first, then both outer sides. A valid outer
        -- route always exists because departure/arrival channels clear their rows.
        local lanes={}
        for _,v in ipairs(out.nodes) do lanes[#lanes+1]=v.x-16;lanes[#lanes+1]=v.x+v.w+16 end
        for i=1,#out.edges do lanes[#lanes+1]=minbox-20-i*12;lanes[#lanes+1]=maxbox+20+i*12 end
        for _,x in ipairs(lanes) do candidate({start,{x,e.depart},{x,e.arrive},finish}) end
        assert(best,'Cannot route relation '..e.ref..' without crossing a node')
        e.points=best;e.show_at=2 -- stage 2 shows real relations into unrevealed conclusion outlines
        for i=2,#best do routed[#routed+1]={best[i-1],best[i]} end
    end
    -- One label per non-joint edge; a joint argument is labeled on its control.
    -- Labels are placed only where they avoid nodes, all routes and prior labels.
    local labels={}
    for _,e in ipairs(route_order) do if not e.joint then
        local choices={};local width,height=4,22
        for ch in e.tag:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
            width=width+(#ch==1 and 9 or ch=='·' and 8 or 17)
        end
        for i=2,#e.points do local p,q=e.points[i-1],e.points[i]
            if p[2]==q[2] then
                for x=math.min(p[1],q[1]),math.max(p[1],q[1])-width,16 do
                    choices[#choices+1]={x=x,y=p[2]-height-5,w=width,h=height};choices[#choices+1]={x=x,y=p[2]+5,w=width,h=height}
                end
            else
                for yy=math.min(p[2],q[2]),math.max(p[2],q[2])-height,16 do
                    choices[#choices+1]={x=p[1]+6,y=yy,w=width,h=height};choices[#choices+1]={x=p[1]-width-6,y=yy,w=width,h=height}
                end
            end
        end
        for _,r in ipairs(choices) do
            local clear=true
            for _,v in ipairs(out.nodes) do if overlap(r,v,5) then clear=false;break end end
            if clear then for _,v in ipairs(labels) do if overlap(r,v,5) then clear=false;break end end end
            if clear then for _,seg in ipairs(routed) do if intersects(seg[1],seg[2],r,2) then clear=false;break end end end
            if clear then e.label={r.x,r.y,width};e.label_w=width;e.label_h=height;labels[#labels+1]=r;break end
        end
        -- Preserve edge identity even if there is no collision-free text slot.
        if not e.label then e.label_in_details=true end
    end end
    local minx,miny,maxx,maxy=0,0,content_width,176
    for _,v in ipairs(out.nodes) do
        minx=math.min(minx,v.x);miny=math.min(miny,v.y);maxx=math.max(maxx,v.x+v.w);maxy=math.max(maxy,v.y+v.h);out.steps=math.max(out.steps,v.show_at)
    end
    for _,e in ipairs(out.edges) do for _,p in ipairs(e.points) do
        minx=math.min(minx,p[1]);miny=math.min(miny,p[2]);maxx=math.max(maxx,p[1]);maxy=math.max(maxy,p[2])
    end end
    for _,r in ipairs(labels) do minx=math.min(minx,r.x);miny=math.min(miny,r.y);maxx=math.max(maxx,r.x+r.w);maxy=math.max(maxy,r.y+r.h) end
    local dx,dy=32-minx,24-miny
    for _,v in ipairs(out.nodes) do v.x=v.x+dx;v.y=v.y+dy;v.row=nil;v.order=nil end
    for _,e in ipairs(out.edges) do
        for _,p in ipairs(e.points) do p[1]=p[1]+dx;p[2]=p[2]+dy end
        if e.label then e.label[1]=e.label[1]+dx;e.label[2]=e.label[2]+dy end
        e.sx=nil;e.tx=nil;e.depart=nil;e.arrive=nil;e.index=nil
    end
    out.width=maxx-minx+64;out.height=maxy-miny+48
    return out
end
function L.stage(g,step)
    if #g.nodes==0 then return '无可展开内容','原文未识别到可绘制的推导。' end
    local names={'前提与依据','推导关系','结论'}
    local name=names[step] or '全图'
    if g.inference_count==0 and g.causal_count==0 then
        local hint=step==1 and '展示已有命题；未识别推导前提。'
            or step==2 and (#g.edges>0 and '只有补充关系，不把解释或相关当推导。' or '没有推导关系；不补造连线。')
            or '未识别推导结论；保留已有命题。'
        return name,hint
    end
    if step==1 then
        return name,g.premise_count==0 and '未识别独立起点；不把循环关系当作依据。' or '点命题查看完整内容及原文依据。'
    elseif step==2 then return name,'点「关系」核对依据与推导；结论下一步展开。'
    elseif g.conclusion_count==0 then return name,'没有独立的末端结论；不为凑步骤新增命题。'
    elseif g.inference_count==0 then return name,'展开已有结果状态；因果说明不等于必然证明。' end
    return name,'展开原图结论；保留作者批评与推理缺口。'
end
function L.fit(g,w,h) return math.min(w/g.width,h/g.height) end
function L.clamp(view,g,w,h)
    view.x=math.max(0,math.min(view.x,math.max(0,g.width-w/view.scale)))
    view.y=math.max(0,math.min(view.y,math.max(0,g.height-h/view.scale)))
end
function L.zoom(view,g,w,h,scale)
    local cx=view.x+w/view.scale/2;local cy=view.y+h/view.scale/2
    view.scale=math.max(L.fit(g,w,h),math.min(3,scale))
    view.x=cx-w/view.scale/2;view.y=cy-h/view.scale/2;L.clamp(view,g,w,h)
end
function L.hit(g,x,y,step)
    for _,v in ipairs(g.nodes) do if v.show_at<=step and x>=v.x and x<=v.x+v.w and y>=v.y and y<=v.y+v.h then return v end end
end
return L
