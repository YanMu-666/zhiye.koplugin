local A=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local L=require('zhiye.graph_layout');local X=require('zhiye.analysis')
local V=require('zhiye.card_view');local D=require('zhiye.diagram')
local cases=0
local function yes(v) A.is_true(not not v) end
local function no(v) A.is_false(not not v) end
local function test(id,fn) fn();cases=cases+1;print('PASS '..id) end
local function graph()
 return {nodes={{id='n1',text='鲸是哺乳动物',origin='作者主张'},{id='n2',text='哺乳动物属于动物',origin='作者主张'},{id='n3',text='鲸属于动物',origin='作者主张'}},arguments={{id='a1',premises={'n1','n2'},conclusion='n3',mode='共同前提',method='演绎',status='作者认可',form='三段论',explanation='两条前提共同支持结论',evidence={{source='p1',quote='原文'}}}},links={},note='两前提共同支持结论。'}
end
test('C01 unique propositions',function() local g=L.build(graph());local n=0;for _,v in ipairs(g.nodes) do if v.node then n=n+1 end end;A.eq(n,3) end)
test('C02 joint reasons merge explicitly',function() local g=L.build(graph());A.eq(#g.nodes,4);A.eq(g.edges[1].to,'@1');A.eq(g.edges[2].to,'@1');A.eq(g.edges[3].from,'@1') end)
test('C03 independent reasons never enter joint gate',function() local a=graph();a.arguments[1].mode='独立支持';local g=L.build(a);A.eq(#g.nodes,3);A.eq(#g.edges,2);A.eq(g.edges[1].to,'n3');A.eq(g.edges[2].to,'n3') end)
test('C04 shared intermediate reused',function() local a=graph();a.nodes[4]={id='n4'};a.arguments[2]={id='a2',premises={'n3'},conclusion='n4',mode='独立支持',status='作者认可'};local g=L.build(a);yes(g.by.n4.rank>g.by.n3.rank);A.eq(#g.nodes,5) end)
test('C05 unrelated nodes remain unconnected',function() local a=graph();a.arguments={};A.eq(#L.build(a).edges,0) end)
test('C06 empty graph has finite fit',function() local g=L.build{nodes={},arguments={},links={}};yes(L.fit(g,1264,1400)>0);A.eq(g.steps,1) end)
test('C07 supplemental edge keeps type and direction',function() local a=graph();a.links={{from='n3',to='n1',relation='反驳'}};local e=L.build(a).edges[4];A.eq(e.from,'n3');A.eq(e.to,'n1');yes(e.dashed);yes(e.tag:find('反驳',1,true)) end)
test('C08 criticized proof clearly labeled',function() local a=graph();a.arguments[1].status='作者批评';local g=L.build(a);yes(g.edges[1].dashed);yes(g.edges[1].tag:find('批评',1,true)) end)
test('C09 gap not strengthened to proof',function() local a=graph();a.arguments[1].status='有缺口';yes(L.build(a).edges[1].tag:find('缺口',1,true)) end)
test('C10 layout deterministic',function() local a=graph();local x,y=L.build(a),L.build(a);for i,v in ipairs(x.nodes) do A.eq(v.x,y.nodes[i].x);A.eq(v.y,y.nodes[i].y) end end)
test('C11 dense graph boxes never overlap',function() local a=graph();a.arguments={};for i=4,8 do a.nodes[i]={id='n'..i} end;local g=L.build(a);for i,v in ipairs(g.nodes) do for j=i+1,#g.nodes do local b=g.nodes[j];no(v.x<b.x+b.w and b.x<v.x+v.w and v.y<b.y+b.h and b.y<v.y+v.h) end end end)
test('C12 all boxes within fit bounds',function() local g=L.build(graph());for _,v in ipairs(g.nodes) do yes(v.x>=0 and v.y>=0 and v.x+v.w<=g.width and v.y+v.h<=g.height) end end)
test('C13 arrows terminate on target top',function() local g=L.build(graph());for _,e in ipairs(g.edges) do local p=e.points[#e.points];local t=g.by[e.to];A.eq(p[2],t.y);yes(p[1]>=t.x and p[1]<=t.x+t.w) end end)
test('C14 reveal does not relayout',function() local g=L.build(graph());local x,y=g.by.n3.x,g.by.n3.y;L.hit(g,x,y,1);L.hit(g,x,y,3);A.eq(g.by.n3.x,x);A.eq(g.by.n3.y,y) end)
test('C15 last stage includes every node and relation',function() local g=L.build(graph());for _,v in ipairs(g.nodes) do yes(v.show_at<=g.steps) end;for _,e in ipairs(g.edges) do yes(e.show_at<=g.steps) end end)
test('C16 hidden nodes not clickable',function() local g=L.build(graph());local n=g.by.n3;A.is_nil(L.hit(g,n.x+10,n.y+10,1));A.eq(L.hit(g,n.x+10,n.y+10,g.steps),n) end)
test('C17 zoom preserves interior center',function() local g={width=2000,height=2000};local v={scale=1,x=500,y=500};L.zoom(v,g,400,600,2);A.eq(v.x+400/v.scale/2,700);A.eq(v.y+600/v.scale/2,800) end)
test('C18 pan bounded',function() local g=L.build(graph());local v={x=1e9,y=-1e9,scale=2};L.clamp(v,g,400,600);A.eq(v.y,0);A.eq(v.x,g.width-200) end)
test('C19 fit includes full canvas',function() local g=L.build(graph());local s=L.fit(g,600,900);yes(g.width*s<=600.001 and g.height*s<=900.001) end)
test('C20 layout retains complete proposition and source object',function() local a=graph();a.nodes[1].text=string.rep('有时可能',30);a.nodes[1].evidence={{source='p1',quote='原文'}};local v=L.build(a).by.n1;A.eq(v.node,a.nodes[1]) end)
-- Real native controller with device/rendering stubs. Device pixels checked separately.
local shown,refreshes= nil,0
local Base={};function Base:extend(o) o=o or {};setmetatable(o,{__index=self});return o end
function Base:new(o) o=self:extend(o);o.key_events={};o.ges_events={};if o.init then o:init() end;return o end
function Base:init() self.dimen={x=0,y=0,w=1264,h=1680} end
function Base:show() shown=self end
function Base:close() self.closed=true end
package.loaded['ui.themes.widgets.modal']=Base
package.loaded['device']={screen={scaleBySize=function(_,x) return x*2 end}}
package.loaded['ui/geometry']={};package.loaded['ui/gesturerange']={new=function(_,o) return o end}
package.loaded['ui/uimanager']={setDirty=function() refreshes=refreshes+1 end}
package.loaded['ffi/blitbuffer']={}
package.loaded['ui/font']={getFace=function(_,_,size) return {size=size*2} end}
local function fakeText(_,o)
 local count=0;for _ in o.text:gmatch('[%z\1-\127\194-\244][\128-\191]*') do count=count+1 end
 local lines=math.max(1,math.ceil(count/math.max(1,math.floor(o.width/o.face.size))))
 return {getSize=function() return {h=lines*math.floor(o.face.size*1.15+0.5)} end,paintTo=function() end,free=function() end}
end
package.loaded['ui/widget/textboxwidget']={new=fakeText}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) o.show=function() shown=o end;o.close=function() o.closed=true end;o.setContent=function(self,v) for k,x in pairs(v) do self[k]=x end end;return o end}
package.loaded['ui.themes.widgets.list']={new=function(_,o) o.show=function() shown=o end;o.close=function() o.closed=true end;o.refresh=function() end;return o end}
package.loaded['ui.themes.widgets.button']={new=function(_,o) return o end}
package.loaded['zhiye.graph_canvas']=nil
local Canvas=require('zhiye.graph_canvas')
local c={version=1,id=string.rep('a',32),book='书名只出现一次',chapter='范围',kind='graph',quote='原文',thought='',stance='未表态',reason='',analysis=graph()}
for _,n in ipairs(c.analysis.nodes) do n.detail='完整说明';n.evidence={{source='p1',quote='原文'}} end
local canvas=Canvas:new{card=c}
test('C21 pan does not refresh until release',function() local before=refreshes;canvas:onPan(nil,{relative={x=10,y=20}});A.eq(refreshes,before);canvas:onPanRelease();A.eq(refreshes,before+1) end)
test('C22 detail shows full proposition and citation',function() canvas:details(canvas.graph.by.n1);yes(shown.text:find(c.analysis.nodes[1].text,1,true));yes(shown.text:find('原文',1,true)) end)
test('C23 step actions retain viewport',function() L.zoom(canvas.view,canvas.graph,canvas.vp.w,canvas.vp.h,2);local x,y,s=canvas.view.x,canvas.view.y,canvas.view.scale;canvas:advance(1);A.eq(canvas.step,1);canvas:advance(1);A.eq(canvas.step,2);A.eq(canvas.view.x,x);A.eq(canvas.view.y,y);A.eq(canvas.view.scale,s) end)
test('C24 physical paging is consumed',function() yes(canvas:onBookWindowPage(1));A.eq(canvas.step,3);yes(canvas:onGraphPage(-1));A.eq(canvas.step,2) end)
test('C25 reset restores fit',function() canvas:fit();A.eq(canvas.view.x,0);A.eq(canvas.view.y,0);A.eq(canvas.view.scale,L.fit(canvas.graph,canvas.vp.w,canvas.vp.h)) end)
local U=require('zhiye.ui');local R=require('zhiye.range');local loads,chosen=0,nil;local original_load=R.loadSelection
R.loadSelection=function(_,sel) loads=loads+1;chosen=sel;return {cancel=function() end} end
package.loaded['ui/widget/horizontalgroup']={new=function(_,o) return o end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() end;return o end}
package.loaded['ui.themes.widgets.toast']={new=function() return {show=function() end} end}
local ctx={book='书',current=1,source_id='test',stable_id='range-test',toc={{title='一'},{title='二'},{title='三'}}}
local range=U.selectRange(ctx)
local function toggle(i) local item=range.items[i];item.checked=not item.checked;range.on_toggle(i,item.checked,item) end
test('C26 second item only toggles in same directory',function() yes(range.multi);toggle(2);yes(range.items[2].checked);A.eq(shown,range);no(range.closed);A.eq(loads,0) end)
test('C27 deselect does not submit',function() toggle(1);no(range.items[1].checked);A.eq(loads,0) end)
test('C28 empty selection refuses to load',function() range.header(500)[1].callback();range.header(500)[3].callback();A.eq(loads,0) end)
test('C29 noncontiguous selection stays on one page',function() toggle(1);toggle(3);A.eq(loads,0);yes(range.items[1].checked);no(range.items[2].checked);yes(range.items[3].checked) end)
test('C30 single final confirmation submits exact checked items',function() range.header(500)[3].callback();A.eq(loads,1);A.eq(#chosen,2);A.eq(chosen[1],1);A.eq(chosen[2],3) end)
R.loadSelection=original_load
local cc=M.copy(c);cc.kind='concepts';cc.analysis={items={{word='概念甲',meaning='独有解释甲',evidence={{source='p1',quote='原文'}}},{word='概念乙',meaning='独有解释乙',evidence={{source='p1',quote='原文'}}}},note='重复总览不要展示'}
test('C31 concept UI has no stance',function() local page=U.openCard(cc);A.eq(page.buttons[1].text,'重新生成');no(page.text:find('我的立场',1,true));no(page.html:find('我的立场',1,true)) end)
test('C32 concept export has no stance while data preserved',function() cc.stance='认同';no(M.markdown(cc):find('立场',1,true));A.eq(cc.stance,'认同') end)
test('C33 concepts do not repeat overview or book headings',function() local h=V.content(cc).html;no(h:find(cc.analysis.note,1,true));local _,n=h:gsub('书名只出现一次','');A.eq(n,1);local _,n2=h:gsub('独有解释甲','');A.eq(n2,1) end)
test('C34 card HTML escapes book supplied markup',function() local copy=M.copy(cc);copy.analysis.items[1].meaning='<script>bad</script>';local h=V.content(copy).html;no(h:find('<script>',1,true));yes(h:find('&lt;script&gt;',1,true)) end)
test('C35 graph landing does not duplicate all node details',function() local h=V.content(c).html;yes(h:find(c.analysis.note,1,true));no(h:find('完整说明',1,true)) end)
test('C36 conflicting old inference warns instead of invalidating author rebuttal',function() local a=graph();a.arguments[1].status='作者批评';a.nodes[3].origin='作者反驳';yes(D.label(a.arguments[1],a):find('待核对',1,true));no(D.label(a.arguments[1],a):find('不作为有效',1,true));yes(L.build(a).edges[1].tag:find('待核对',1,true)) end)
local function readjson(path) local f=assert(io.open(path));local v=require('json').decode(f:read('*a'));f:close();return v end
local root=assert(os.getenv('ZHIYE_PLUGIN'))..'/../tests/fixtures/'
local fixture=readjson(root..'attribution-conflict.json')
local conflict=fixture.output
local original=fixture.card
test('C37 new contradictory attribution rejected',function() local value,err=X.validate('graph',conflict,original,true);A.is_nil(value);yes(err:find('作者的反驳',1,true)) end)
test('C38 old card remains readable with conflict',function() local old=M.copy(original);old.analysis=conflict;yes(M.valid(old)) end)
test('C39 rejected generation preserves old analysis and thought',function()
 local old=M.copy(original);old.analysis=conflict;old.thought='自己的笔记';local callback
 package.loaded['ui/network/manager']={isConnected=function() return true end}
 package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(_,_,cb) callback=cb;return {cancel=function() end} end}
 package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() end;return o end}
 local previous=old.analysis;U.analyze(old);callback(M.copy(conflict));callback(M.copy(conflict));A.eq(old.analysis,previous);A.eq(old.thought,'自己的笔记')
end)
local old_load=R.load
local loaded={};local async_callback
local function fakeCard(i,j)
 local parts,sections={},{};for k=i,j do parts[#parts+1]='正文'..k;sections[#sections+1]={title='章'..k,text='正文'..k} end
 return {range_start=i,range_end=j,range_ids={tostring(i),tostring(j)},sections=sections,quote=table.concat(parts,'\n'),has_images=false}
end
R.load=function(_,i,j,cb) loaded[#loaded+1]={i,j};cb(fakeCard(i,j));return {cancel=function() end} end
for i,v in ipairs(ctx.toc) do v.idx=i end
local result,err
-- Range loading now yields between groups; the test driver explicitly drains ticks.
local ticks={}
package.loaded['ui/uimanager'].nextTick=function(_,fn) ticks[#ticks+1]=fn end
local function drain() while #ticks>0 do local fn=table.remove(ticks,1);fn() end end
local function collect(sel) result=nil;err=nil;loaded={};R.loadSelection(ctx,sel,function(c,e) result=c;err=e end);drain() end
test('C40 skipped chapter never fetched or analyzed',function() collect{1,3};A.eq(#loaded,2);A.eq(loaded[1][1],1);A.eq(loaded[1][2],1);A.eq(loaded[2][1],3);no(result.quote:find('正文2',1,true));A.eq(#result.sections,2) end)
test('C41 input selection sorted into reading order',function() collect{3,1};A.eq(result.selected_indices[1],1);A.eq(result.selected_indices[2],3) end)
test('C42 contiguous selection uses one request',function() collect{1,2,3};A.eq(#loaded,1);A.eq(loaded[1][2],3) end)
test('C43 invalid or duplicate selection rejected',function() for _,s in ipairs({{}, {0}, {4}, {1,1}, {1.5}}) do collect(s);A.is_nil(result);yes(err);A.eq(#loaded,0) end end)
test('C44 selected source failure refuses partial result',function() R.load=function(_,i,j,cb) if i==3 then cb(nil,'failure') else cb(fakeCard(i,j)) end;return {cancel=function() end} end;collect{1,3};A.is_nil(result);A.eq(err,'failure') end)
test('C45 combined selected text respects total cap',function() R.load=function(_,i,j,cb) local c=fakeCard(i,j);c.quote=string.rep('x',math.floor(R.limit/2)+1);cb(c);return {cancel=function() end} end;collect{1,3};A.is_nil(result);yes(err:find('3 MiB',1,true)) end)
test('C46 cancel ignores outstanding selected read',function() local canceled=false;R.load=function(_,_,_,cb) async_callback=cb;return {cancel=function() canceled=true end} end;local called=false;local handle=R.loadSelection(ctx,{1,3},function() called=true end);handle.cancel();async_callback(fakeCard(1,1));yes(canceled);no(called) end)
R.load=old_load
test('C47 successful native paint is not closed as an error',function()
 local maxfont=0;package.loaded['ui/font'].getFace=function(_,_,size) maxfont=math.max(maxfont,size);return {size=size*2} end
 package.loaded['ui/widget/textboxwidget'].new=fakeText
 local buffer={fill=function() end,paintRect=function() end,paintBorder=function() end,blitFrom=function() end,free=function() end}
 local b=package.loaded['ffi/blitbuffer'];b.new=function() return buffer end;b.COLOR_WHITE=255;b.COLOR_BLACK=0
 package.loaded['ui.guard']={call=function(_,fn,...) return fn(...) end}
 local deferred=false;package.loaded['ui/uimanager'].nextTick=function() deferred=true end
 canvas:fit();canvas:paintTo(buffer,0,0);no(canvas._broken);no(deferred);yes(maxfont<=30)
end)
test('C48 cancel during single graph request leaves result unchanged',function()
 local callbacks={};local cancels=0
 package.loaded.ai.jsonExtract=function(_,_,cb) callbacks[#callbacks+1]=cb;return {cancel=function() cancels=cancels+1 end} end
 local copy=M.copy(original);copy.analysis=nil
 local job=U.analyze(copy);A.eq(#callbacks,1);job.cancel();callbacks[1](M.copy(conflict));A.is_nil(copy.analysis);A.eq(cancels,1)
end)
test('C49 reviewer sees selected original and draft separately',function()
 local msgs=X.reviewMessages(original,conflict);A.eq(#msgs,3);yes(msgs[2].content:find(original.quote,1,true));yes(msgs[3].content:find('肯定后件',1,true));yes(msgs[3].content:find('不是正确答案',1,true))
end)
test('C50 graph follows Moon model for official and custom endpoints',function()
 local prior=package.loaded['utils.settings'];local cfg={ai_endpoint='https://api.deepseek.com/v1',ai_model='deepseek-flash'}
 package.loaded['utils.settings']={get=function() return cfg end}
 local opts,cb;package.loaded.ai.jsonExtract=function(_,o,f) opts=o;cb=f;return {cancel=function() end} end
 U.analyze(M.copy(original));cb(M.copy(conflict));A.is_nil(opts.model)
 cfg.ai_endpoint='https://example.org/v1';U.analyze(M.copy(original));cb(M.copy(conflict));A.is_nil(opts.model)
 package.loaded['utils.settings']=prior
end)
test('C51 causal chain reuses intermediate node across layers',function()
 local a=graph();a.arguments={};a.links={{from='n1',to='n2',relation='因果'},{from='n2',to='n3',relation='因果'}}
 local g=L.build(a);A.eq(#g.nodes,3);A.eq(g.by.n1.rank,0);A.eq(g.by.n2.rank,1);A.eq(g.by.n3.rank,2);A.eq(g.steps,3)
end)
test('C52 causal feedback does not cause infinite layout ranks',function()
 local a=graph();a.arguments={};a.links={{from='n1',to='n2',relation='因果'},{from='n2',to='n1',relation='因果'}}
 local g=L.build(a);A.eq(#g.edges,2);yes(g.steps<=#g.nodes);yes(g.by.n2.rank>g.by.n1.rank)
end)
test('C53 reopened document label and actual selection agree',function()
 local oldContext,oldSelection,oldLoad=R.context,R.loadSelection,U.loadRange
 local context={book='重新打开',source_id='test',stable_id='reopen-label',document={},current=1,ui={},toc={{idx=1,title='一'},{idx=2,title='二'},{idx=3,title='三'}}}
 R.context=function() return context end
 R.loadSelection=function(_,indices,done) done{chapter='一 — 二',selected_indices=indices};return {cancel=function() end} end
 local picker=U.selectRange(context);picker.items[2].checked=true;picker.on_toggle(2,true,picker.items[2]);picker.header(500)[3].callback()
 context=M.copy(context);context.document={};context.current=3
 local home=U.readerHome(context.ui);A.eq(home.items[1].mandatory,'三')
 local first,last;U.loadRange=function(_,a,b) first,last=a,b end;home.items[2].callback();A.eq(first,3);A.eq(last,3)
 R.context,R.loadSelection,U.loadRange=oldContext,oldSelection,oldLoad
end)
local dense=readjson(root..'dense-graph.json')
local denseCard=M.copy(c);denseCard.analysis=dense
local denseCanvas=Canvas:new{card=denseCard}
test('C54 supplemental toggle keeps all geometry and view state',function()
 A.eq(denseCanvas.secondary_count,3);no(denseCanvas.show_secondary)
 local g,v,step=denseCanvas.graph,denseCanvas.view,denseCanvas.step
 local before=require('json').encode(g)
 denseCanvas:toggleSecondary();yes(denseCanvas.show_secondary)
 A.eq(denseCanvas.graph,g);A.eq(denseCanvas.view,v);A.eq(denseCanvas.step,step);A.eq(require('json').encode(g),before)
 denseCanvas:toggleSecondary();no(denseCanvas.show_secondary)
end)
test('C55 definition links visible and critical relations stay primary',function()
 local cc=M.copy(c);cc.analysis.arguments={};cc.analysis.links={{from='n1',to='n2',relation='解释'}}
 local v=Canvas:new{card=cc};yes(v.show_secondary)
 for _,rel in ipairs({'因果','反驳','限定'}) do cc.analysis.links[1].relation=rel;no(L.build(cc.analysis).edges[1].secondary) end
end)
local function crossingRect(p,q,v,pad)
 pad=pad or 0
 local left,right,top,bottom=v.x-pad,v.x+v.w+pad,v.y-pad,v.y+v.h+pad
 if p[1]==q[1] then return p[1]>left and p[1]<right and math.max(p[2],q[2])>top and math.min(p[2],q[2])<bottom end
 return p[2]>top and p[2]<bottom and math.max(p[1],q[1])>left and math.min(p[1],q[1])<right
end
test('C56 dense routes never cross nonendpoint boxes',function()
 local g=denseCanvas.graph
 for _,e in ipairs(g.edges) do
  for i=2,#e.points do local p,q=e.points[i-1],e.points[i];yes(p[1]==q[1] or p[2]==q[2])
   for _,n in ipairs(g.nodes) do if n.id~=e.from and n.id~=e.to then no(crossingRect(p,q,n,4)) end end
  end
  local p=e.points[#e.points];local n=g.by[e.to];A.eq(p[2],n.y);yes(p[1]>=n.x and p[1]<=n.x+n.w)
 end
end)
test('C57 dense topology and input are preserved',function()
 local before=require('json').encode(dense);local g=L.build(dense);A.eq(require('json').encode(dense),before)
 local ids={};for _,v in ipairs(g.nodes) do no(ids[v.id]);ids[v.id]=true end
 for _,n in ipairs(dense.nodes) do A.eq(g.by[n.id].node,n) end
 local expected=0;for _,a in ipairs(dense.arguments) do expected=expected+#a.premises+(a.mode=='共同前提' and 1 or 0) end
 A.eq(#g.edges,expected+#dense.links)
 for i,l in ipairs(dense.links) do local found=false;for _,e in ipairs(g.edges) do if e.ref=='L'..i then A.eq(e.from,l.from);A.eq(e.to,l.to);found=true end end;yes(found) end
end)
test('C58 dense compact gates reduce vertical extent',function()
 local g=denseCanvas.graph;yes(g.height<1636)
 for _,v in ipairs(g.nodes) do if v.argument then yes(v.h<100) end end
 local s=L.fit(g,1264,1272);yes(g.width*s<=1264.01 and g.height*s<=1272.01)
end)
test('C59 dense labels avoid boxes and other labels',function()
 local labels={};local g=denseCanvas.graph
 local function overlaps(a,b) return a.x<b.x+b.w and b.x<a.x+a.w and a.y<b.y+b.h and b.y<a.y+a.h end
 for _,e in ipairs(g.edges) do if e.label then
  local b={x=e.label[1],y=e.label[2],w=e.label[3] or 110,h=22}
  for _,v in ipairs(g.nodes) do no(overlaps(b,v)) end
  for _,v in ipairs(labels) do no(overlaps(b,v)) end
  labels[#labels+1]=b
 end end
end)
test('C60 compact gate status renders and details remain reachable',function()
 local texts={};local prior=package.loaded['ui/widget/textboxwidget'].new
 package.loaded['ui/widget/textboxwidget'].new=function(_,o) texts[#texts+1]=o.text;return fakeText(nil,o) end
 local cc=M.copy(c);cc.analysis.arguments[1].status='有缺口';local v=Canvas:new{card=cc}
 local buffer={paintRect=function() end,paintBorder=function() end,blitFrom=function() end}
 v:draw(buffer,0,0);yes(table.concat(texts,'\n'):find('共同支持 · 缺口',1,true))
 v:details(v.graph.by['@1']);yes(shown.text:find('两条前提共同支持结论',1,true))
 package.loaded['ui/widget/textboxwidget'].new=prior
end)
local S=require('zhiye.store');local previousRoot=S.root
local tempname=os.tmpname();os.remove(tempname)
local sandbox=require('support.config').dir()..'/zhiye-r9-'..tempname:match('[^/]+$');S.root=function() return sandbox end
local sc={version=1,id=string.rep('7',32),book='固定保存用例',quote='固定原文',thought='保留个人笔记',stance='未表态'}
local function bytes(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return s end
test('C61 encode exception leaves original bytes and draft untouched',function()
 yes(S.save(sc));local path=sandbox..'/cards/'..sc.id..'.json';local before=bytes(path)
 local json=require('json');local encode=json.encode;json.encode=function() error('injected private error') end
 sc.thought='修改后的个人笔记';local ok,err=S.save(sc);json.encode=encode
 A.is_nil(ok);yes(err:find('编码失败',1,true));A.eq(bytes(path),before);A.eq(sc.thought,'修改后的个人笔记')
end)
local savedSave=S.save;local logs={};local priorLog=package.loaded['utils.log']
package.loaded['utils.log']={warn=function(...) local t={...};logs[#logs+1]=table.concat(t,' ') end}
test('C62 returned save error remains visible and private',function()
 S.save=function() return nil,'磁盘写入失败' end;shown=nil
 A.is_nil(U.save(sc));A.eq(shown.title,'保存失败');yes(shown.text:find('磁盘写入失败',1,true));A.is_nil(shown.timeout)
 no(table.concat(logs):find(sc.thought,1,true));A.eq(sc.thought,'修改后的个人笔记')
end)
test('C63 unexpected save exception remains visible without leaking exception',function()
 S.save=function() error('private-secret-exception') end;shown=nil
 A.is_nil(U.save(sc));A.eq(shown.title,'保存失败');no(shown.text:find('private-secret',1,true));no(table.concat(logs):find('private-secret',1,true))
end)
test('C64 successful save returns success and reopens',function()
 S.save=savedSave;shown=nil;yes(U.save(sc));A.is_nil(shown);A.eq(S.get(sc.id).thought,sc.thought)
end)
test('C65 rejected generation stays visible without retry or losing notes',function()
 local calls,deliver=0,nil
 package.loaded.ai.jsonExtract=function(_,_,cb) calls=calls+1;deliver=cb;return {cancel=function() end} end
 local cc=M.copy(sc);cc.ai={claim='旧主张',reason='旧理由',transfer='旧推广',question='旧问题'}
 U.analyze(cc);deliver({claim='缺字段'})
 A.eq(calls,1);A.eq(shown.title,'生成未完成');A.is_nil(shown.timeout);A.eq(cc.ai.claim,'旧主张');A.eq(cc.thought,sc.thought)
end)
S.root=previousRoot;S.save=savedSave;package.loaded['utils.log']=priorLog

test('C66 crowded critical labels explicitly point to relation details',function()
 local a={nodes={},arguments={},links={},note='拥挤拓扑'}
 for i=1,8 do a.nodes[i]={id='n'..i,text='命题'..i,origin='作者主张'} end
 for i,p in ipairs({{5,7},{2,8},{5,7},{6,8},{3,7},{6,7}}) do
  a.arguments[i]={id='a'..i,premises={'n'..p[1]},conclusion='n'..p[2],mode='独立支持',status=i%2==1 and '有缺口' or '作者批评'}
 end
 for _,p in ipairs({{1,5,'限定'},{6,7,'反驳'},{3,7,'相关'},{2,1,'解释'},{2,3,'限定'},{3,8,'反驳'},{7,3,'相关'},{7,1,'解释'}}) do
  a.links[#a.links+1]={from='n'..p[1],to='n'..p[2],relation=p[3]}
 end
 local cc=M.copy(c);cc.analysis=a;local v=Canvas:new{card=cc}
 local notice,n=v:labelNotice();yes(n>0);yes(notice:find('批评/缺口',1,true))
 v:relations();yes(shown.items[1].text:find('有缺口',1,true));yes(shown.items[1].text:find('图中标签见此',1,true))
 v.stepping=true;v.step=1;A.is_nil(v:labelNotice())
end)


test('C67 full node text determines card height without changing input',function()
 local cc=M.copy(c);cc.analysis.nodes[1].text=string.rep('完整正文',20)
 local before=require('json').encode(cc);local v=Canvas:new{card=cc}
 yes(v.graph.by.n1.h>176);yes(v.graph.by.n1.h>=require('zhiye.graph_text').height(cc.analysis.nodes[1].text,296,28)+53)
 A.eq(require('json').encode(cc),before)
 local geometry=require('json').encode(v.graph);v:advance(1);v:advance(1);v:toggleSecondary();A.eq(require('json').encode(v.graph),geometry)
end)
test('C68 support wording explains roles without strengthening certainty',function()
 local g={mode='独立支持',premises={'n1'}};A.eq(D.supportLabel(g),'支持');g.premises[2]='n2';A.eq(D.supportLabel(g),'分别支持')
 yes(D.supportExplanation(g):find('充分证明',1,true));g.mode='共同前提';A.eq(D.supportLabel(g),'共同支持')
 local cc=M.copy(c);cc.analysis.arguments[1].mode='独立支持';local v=Canvas:new{card=cc}
 for _,e in ipairs(v.graph.edges) do if e.ref=='R1' then yes(e.tag:find('分别支持',1,true));no(e.tag:find('独立',1,true)) end end
 v:details(v.graph.by.n1);yes(shown.text:find('分别支持',1,true));yes(shown.text:find('充分证明',1,true))
end)
test('C69 native text fitting keeps every character and bounds the paint buffer',function()
 local T=require('zhiye.graph_text');local source=string.rep('中文边界',20);local old=package.loaded['ui/widget/textboxwidget'].new
 local exact=true;package.loaded['ui/widget/textboxwidget'].new=function(_,o) exact=exact and o.text==source and o.height==nil and not o.height_overflow_show_ellipsis;return fakeText(nil,o) end
 local buffer={blitFrom=function(_,_,x,y,sx,sy,w,h) yes(w>0 and h>0) end}
 for _,scale in ipairs({0.4,0.73,1,1.4,2.5}) do
  local result=T.paint(buffer,source,-10,-20,296*scale,(T.height(source,296,28)+8)*scale,28*scale)
  yes(result.fits);yes(result.height<=result.available)
 end
 yes(exact);package.loaded['ui/widget/textboxwidget'].new=old
end)

local pc=M.copy(c);local raw=M.copy(c.analysis)
raw.arguments[2]=M.copy(raw.arguments[1]);raw.arguments[2].id='bad';raw.arguments[2].premises={'n3','n1'}
pc.analysis,_,_,pc.analysis_partial=X.partialGraph(raw,pc);assert(pc.analysis)
local pv=Canvas:new{card=pc}
test('C70 partial canvas never receives omitted arrows',function()
 A.eq(#pv.graph.edges,3);for _,e in ipairs(pv.graph.edges) do no(e.argument and e.argument.id=='bad') end
 pv:relations();A.eq(shown.title,'部分结果 · 关系说明');A.eq(shown.items[1].text,'部分结果 · 未采用的推导')
 shown.items[1].callback();yes(shown.text:find('不能用结论支持自身',1,true))
end)
test('C71 partial status persists throughout progressive reveal',function()
 local old=package.loaded['ui/widget/textboxwidget'].new;local texts={}
 package.loaded['ui/widget/textboxwidget'].new=function(_,o) texts[#texts+1]=o.text;return fakeText(nil,o) end
 local buffer={paintRect=function() end,paintBorder=function() end,blitFrom=function() end}
 for step=0,pv.graph.steps do
  texts={};pv.stepping=step>0;pv.step=step>0 and step or pv.graph.steps;pv:draw(buffer,0,0)
  local text=table.concat(texts,'\n');yes(text:find('知页 · 部分逻辑图',1,true));yes(text:find('1 组未绘制',1,true));no(text:find('完整逻辑图',1,true))
 end
 package.loaded['ui/widget/textboxwidget'].new=old
end)

test('C72 partial crowded graph retains critical fallback warning',function()
 local a={nodes={},arguments={},links={},note='Synthetic review note'}
 for i=1,8 do a.nodes[i]={id='n'..i,text='命题'..i,detail='测试命题',origin='作者主张',evidence={{source='p1',quote='原文'}}} end
 for i,p in ipairs({{5,7},{2,8},{5,7},{6,8},{3,7},{6,6}}) do
  a.arguments[i]={id='a'..i,premises={'n'..p[1]},conclusion='n'..p[2],mode='独立支持',status=i%2==1 and '有缺口' or '作者批评',method='未说明',form='未说明',explanation='测试推导',evidence={{source='p1',quote='原文'}}}
 end
 for _,p in ipairs({{1,5,'限定'},{6,7,'反驳'},{3,7,'相关'},{2,1,'解释'},{2,3,'限定'},{3,8,'反驳'},{7,3,'相关'},{7,1,'解释'}}) do
  a.links[#a.links+1]={from='n'..p[1],to='n'..p[2],relation=p[3],label='补充说明'}
 end
 local cc=M.copy(c);cc.analysis,_,_,cc.analysis_partial=X.partialGraph(a,cc)
 yes(cc.analysis);yes(M.valid(cc));A.eq(#cc.analysis.arguments,5)
 local v=Canvas:new{card=cc};local notice,n=v:labelNotice();yes(n>0);yes(notice:find('批评/缺口',1,true))
 local old=package.loaded['ui/widget/textboxwidget'].new;local texts={}
 package.loaded['ui/widget/textboxwidget'].new=function(_,o) texts[#texts+1]=o.text;return fakeText(nil,o) end
 v:draw({paintRect=function() end,paintBorder=function() end,blitFrom=function() end},0,0)
 package.loaded['ui/widget/textboxwidget'].new=old
 local rendered=table.concat(texts,'\n')
 yes(rendered:find('条连线标签见',1,true));yes(rendered:find('批评/缺口',1,true));yes(rendered:find('1 组未绘制',1,true))
end)
test('C73 simple independent inference still reveals in exactly three stages',function()
 local a=graph();a.nodes={a.nodes[1],a.nodes[3]};a.arguments[1].premises={'n1'};a.arguments[1].mode='独立支持'
 local before=require('json').encode(a);local g=L.build(a)
 A.eq(g.steps,3);A.eq(g.by.n1.show_at,1);A.eq(g.by.n3.show_at,3);A.eq(g.edges[1].show_at,2)
 A.eq(#g.nodes,2);A.eq(#g.edges,1);A.eq(require('json').encode(a),before)
 A.eq(L.stage(g,1),'前提与依据');A.eq(L.stage(g,2),'推导关系');A.eq(L.stage(g,3),'结论')
end)
test('C74 every existing intermediate appears in stage two without adding levels',function()
 local a={nodes={},arguments={},links={}};for i=1,7 do a.nodes[i]={id='n'..i} end
 for i=1,6 do a.arguments[i]={premises={'n'..i},conclusion='n'..(i+1),mode='独立支持',status='作者认可'} end
 local g=L.build(a);A.eq(g.steps,3);A.eq(#g.nodes,7);A.eq(g.by.n1.show_at,1);A.eq(g.by.n7.show_at,3)
 for i=2,6 do A.eq(g.by['n'..i].show_at,2);A.eq(g.by['n'..i].role,'intermediate') end
 for _,e in ipairs(g.edges)do A.eq(e.show_at,2) end
end)
test('C75 joint controls and supplements are real second-stage relations',function()
 local a=graph();a.links={{from='n3',to='n1',relation='反驳'},{from='n2',to='n1',relation='解释'}}
 local g=L.build(a);A.eq(g.by['@1'].show_at,2);A.eq(g.by.n1.show_at,1);A.eq(g.by.n2.show_at,1);A.eq(g.by.n3.show_at,3)
 for _,e in ipairs(g.edges)do A.eq(e.show_at,2) end
 A.eq(#g.nodes,4);A.eq(#g.edges,5);yes(g.edges[5].secondary)
end)
test('C76 noninferential graphs and feedback never manufacture conclusions',function()
 local a=graph();a.arguments={};a.links={{from='n1',to='n2',relation='解释'}}
 local g=L.build(a);A.eq(g.steps,3);A.eq(g.conclusion_count,0)
 for _,v in ipairs(g.nodes)do A.eq(v.show_at,1) end
 local _,note=L.stage(g,3);yes(note:find('未识别推导结论',1,true));local _,middle=L.stage(g,2);yes(middle:find('不把解释或相关当推导',1,true))
 a.nodes={a.nodes[1],a.nodes[2]};a.links={{from='n1',to='n2',relation='因果'},{from='n2',to='n1',relation='因果'}}
 g=L.build(a);A.eq(g.steps,3);A.eq(g.conclusion_count,0);A.eq(g.premise_count,0)
 A.eq(g.by.n1.show_at,2);A.eq(g.by.n2.show_at,2);local _,cycle=L.stage(g,1);yes(cycle:find('不把循环关系当作依据',1,true))
end)
test('C77 second stage renders only conclusion placeholders and preserves actual nodes',function()
 local cc=M.copy(c);cc.analysis.arguments[1].mode='独立支持';cc.analysis.arguments[1].premises={'n1'}
 local v=Canvas:new{card=cc};local before=require('json').encode(cc);local geometry=require('json').encode(v.graph)
 local old=package.loaded['ui/widget/textboxwidget'].new;local texts={}
 package.loaded['ui/widget/textboxwidget'].new=function(_,o) texts[#texts+1]=o.text;return fakeText(nil,o) end
 local buffer={paintRect=function()end,paintBorder=function()end,blitFrom=function()end}
 for step=1,3 do
  texts={};v.stepping=true;v.step=step;v:draw(buffer,0,0);local rendered=table.concat(texts,'\n')
  yes(rendered:find(step..'/3 '..L.stage(v.graph,step),1,true));yes(rendered:find(cc.analysis.nodes[1].text,1,true))
  if step==2 then yes(rendered:find('结论待展开',1,true));no(rendered:find(cc.analysis.nodes[3].text,1,true))
  elseif step==1 then no(rendered:find('结论待展开',1,true));no(rendered:find(cc.analysis.nodes[3].text,1,true))
  else yes(rendered:find(cc.analysis.nodes[3].text,1,true));no(rendered:find('结论待展开',1,true)) end
 end
 package.loaded['ui/widget/textboxwidget'].new=old
 A.eq(require('json').encode(cc),before);A.eq(require('json').encode(v.graph),geometry)
 local n=v.graph.by.n3;A.is_nil(L.hit(v.graph,n.x+2,n.y+2,2));A.eq(L.hit(v.graph,n.x+2,n.y+2,3),n)
end)
test('C78 relationship details explain actual premises method evidence and conclusion',function()
 local v=Canvas:new{card=M.copy(c)};v:relations();shown.items[1].callback()
 for _,term in ipairs({'前提与依据','推导关系','结论','原文依据','演绎','三段论','两条前提共同支持结论','原文'})do yes(shown.text:find(term,1,true))end
 for _,n in ipairs(c.analysis.nodes)do yes(shown.text:find(n.text,1,true))end
 v:details(v.graph.by['@1']);yes(shown.text:find(c.analysis.nodes[3].text,1,true));yes(shown.text:find('原文依据',1,true))
end)
test('C79 empty graph stays empty when step controls or physical keys are used',function()
 local cc=M.copy(c);cc.analysis={nodes={},arguments={},links={},note='原文只有叙述。'}
 local v=Canvas:new{card=cc};A.eq(v.graph.steps,1);no(v.stepping);yes(v:advance(1));yes(v:onGraphPage(-1));no(v.stepping);A.eq(#v.graph.nodes,0)
 local _,note=L.stage(v.graph,1);yes(note:find('未识别',1,true))
end)
test('C80 graph prompt requests concrete explanation without inventing three inference layers',function()
 local messages=X.messages('graph',c);local prompt=messages[1].content
 yes(prompt:find('具体采用了哪些依据',1,true));yes(prompt:find('不要求三层推断',1,true));yes(prompt:find('不得为凑展示阶段新增',1,true))
end)
print('CANVAS CASES '..cases)

