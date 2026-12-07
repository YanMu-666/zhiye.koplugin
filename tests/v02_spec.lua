local A=require('support.assert')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'));package.path=plugin..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local R=require('zhiye.range');local X=require('zhiye.analysis');local D=require('zhiye.diagram');local S=require('zhiye.store')
local ffi=require('ffi');pcall(ffi.cdef,'int getpid(void);')
local sandbox=require('support.config').dir()..'/zhiye-v02-'..os.time()..'-'..ffi.C.getpid();S.root=function() return sandbox end
local count={range=0,concepts=0,graph=0};local function yes(v) A.is_true(not not v) end;local function no(v) A.is_false(not not v) end
local function test(kind,name,fn) fn();count[kind]=count[kind]+1;print('PASS '..kind..' '..name) end
local function copy(c) return M.copy(c) end
local function card()
 return {version=1,id=string.rep('a',32),book='测试',chapter='目录范围',source_id='test',stable_id='book',quote='所有鲸都是哺乳动物。所有哺乳动物都是动物。因此所有鲸都是动物。',thought='',stance='未表态',reason=''}
end
local function evidence() return {{source='p1',quote='所有鲸都是哺乳动物。'}} end
local function concept() return {items={{word='鲸',meaning='原文将鲸置于哺乳动物之中。',evidence=evidence()}},note='本范围的概念。'} end
local function graph()
 return {note='两条共同前提。',nodes={
  {id='n1',text='所有鲸都是哺乳动物',detail='小前提',origin='作者主张',evidence=evidence()},
  {id='n2',text='所有哺乳动物都是动物',detail='大前提',origin='作者主张',evidence={{source='p1',quote='所有哺乳动物都是动物。'}}},
  {id='n3',text='所有鲸都是动物',detail='结论',origin='作者主张',evidence={{source='p1',quote='因此所有鲸都是动物。'}}}},
  arguments={{id='a1',premises={'n1','n2'},conclusion='n3',mode='共同前提',method='演绎',form='三段论',status='作者认可',explanation='两前提共同连接。',evidence=evidence()}},links={}}
end
local ctx={book='书',source_id='test',stable_id='book',path='/book',chapter_mode=true,page=8,toc={{idx=1,title='一',uid='u1'},{idx=2,title='二',uid='u2'},{idx=3,title='三',uid='u3'}}}
local function read(e) return '正文'..e.title,nil,false,'/'..e.idx end
for _,v in ipairs({{0,1},{2,1},{1,4},{1.5,2},{1,0}}) do test('range','reject invalid '..v[1]..':'..v[2],function() no(R.validBounds(ctx.toc,v[1],v[2])) end) end
test('range','inclusive boundaries',function() local c=assert(R.collect(ctx,1,2,read));yes(c.quote:find('正文一',1,true));yes(c.quote:find('正文二',1,true));no(c.quote:find('正文三',1,true));A.eq(#c.sections,2) end)
test('range','one directory item',function() A.eq(#assert(R.collect(ctx,2,2,read)).sections,1) end)
test('range','missing chapter refuses partial',function() A.is_nil(R.collect(ctx,1,2,function(e) if e.idx==2 then return nil,'missing' end;return 'first' end)) end)
test('range','empty chapter refuses partial',function() A.is_nil(R.collect(ctx,1,2,function(e) return e.idx==1 and 'first' or '' end)) end)
test('range','total limit refuses not samples',function() A.is_nil(R.collect(ctx,1,2,function() return string.rep('a',math.floor(R.limit/2)+1) end)) end)
test('range','image marker retained',function() yes(assert(R.collect(ctx,1,1,function() return 'text',nil,true end)).has_images) end)
test('range','scope key distinguishes directory range',function() local a=assert(R.collect(ctx,1,1,read));local b=assert(R.collect(ctx,1,2,read));no(M.key(a)==M.key(b)) end)
test('range','scope key independent of reading page',function() local a=assert(R.collect(ctx,1,1,read));local b=copy(a);b.page=99;A.eq(M.key(a),M.key(b)) end)
test('range','kind isolates same source text',function() local a=card();local b=copy(a);b.kind='concepts';local c=copy(a);c.kind='graph';no(M.key(a)==M.key(b));no(M.key(b)==M.key(c)) end)
test('range','pdf kinds retain distinct anchor',function() local a=card();a.kind='graph';a.pdf_position={x=1,y=2};local b=copy(a);b.pdf_position.x=3;no(M.key(a)==M.key(b)) end)
test('range','sources retain section title',function() local a=assert(R.collect(ctx,1,2,read));local p=X.sources(a);A.eq(p[1].title,'一');A.eq(p[2].title,'二') end)
test('range','range validates after assigning id',function() local a=assert(R.collect(ctx,1,2,read));a.id=string.rep('b',32);yes(M.valid(a));a.range_ids[1]={};no(M.valid(a)) end)
test('range','directory identity changes key',function() local a=assert(R.collect(ctx,1,1,read));local b=copy(a);b.range_ids[1]='new';no(M.key(a)==M.key(b)) end)
test('range','local EPUB uses exact next boundary',function() local c=copy(ctx);c.chapter_mode=false;c.ui={rolling=true};c.toc={{title='A',xpointer='x1'},{title='B',xpointer='x2'}};local seen
 c.document={getTextFromXPointers=function(_,a,b) seen={a,b};return '完整' end,compareXPointers=function() return 1 end};local out=assert(R.collect(c,1,1));A.eq(out.quote,'完整');A.eq(seen[1],'x1');A.eq(seen[2],'x2') end)
test('range','local reversed boundary rejected',function() local c=copy(ctx);c.chapter_mode=false;c.ui={rolling=true};c.toc={{title='A',xpointer='x1'},{title='B',xpointer='x2'}};c.document={getTextFromXPointers=function() error('must not read') end,compareXPointers=function() return -1 end};A.is_nil(R.collect(c,1,1)) end)
test('range','PDF no precise boundary does not include neighbor',function() local c=copy(ctx);c.chapter_mode=false;c.ui={};c.document={};A.is_nil(R.collect(c,1,1)) end)
test('range','final page endpoint includes final character',function() local d={getPageCount=function() return 3 end,getPageXPointer=function() return '/text().1' end,getNextVisibleChar=function(_,xp) if xp=='/text().1' then return '/text().2' end end,isXPointerInDocument=function() return true end};A.eq(R.documentEnd(d),'/text().3') end)
test('range','endpoint loop refuses rather than freezes',function() local d={getPageCount=function() return 3 end,getPageXPointer=function() return 'same' end,getNextVisibleChar=function() return 'same' end};A.is_nil(R.documentEnd(d)) end)
test('range','range prompt labels selected scope',function() local c=assert(R.collect(ctx,1,2,read));local msgs=M.messages(c);yes(msgs[2].content:find('目录范围',1,true));yes(msgs[1].content:find('所选范围',1,true)) end)
-- Concepts: each is a separate observable contract, not per-assertion counting.
test('concepts','valid grounded concepts accepted',function() yes(X.validate('concepts',concept(),card())) end)
test('concepts','empty concepts with reason accepted',function() yes(X.validate('concepts',{items={},note='纯叙事无关键概念'},card())) end)
test('concepts','empty result without explanation rejected',function() A.is_nil(X.validate('concepts',{items={},note=''},card())) end)
test('concepts','unknown source rejected',function() local v=concept();v.items[1].evidence[1].source='p999';A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','invented quotation rejected',function() local v=concept();v.items[1].evidence[1].quote='鲸都会飞';A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','no source rejected',function() local v=concept();v.items[1].evidence={};A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','meaning required',function() local v=concept();v.items[1].meaning='';A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','word required',function() local v=concept();v.items[1].word='';A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','word bounded',function() local v=concept();v.items[1].word=string.rep('a',151);A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','meaning bounded',function() local v=concept();v.items[1].meaning=string.rep('a',1801);A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','overlarge concept list rejected',function() local v=concept();for i=2,7 do v.items[i]=copy(v.items[1]) end;A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','dictionary mistaken for array rejected',function() local v=concept();v.items.other={};A.is_nil(X.validate('concepts',v,card())) end)
test('concepts','same word different source meanings allowed',function() local v=concept();v.items[2]=copy(v.items[1]);v.items[2].meaning='另一用法';yes(X.validate('concepts',v,card())) end)
test('concepts','card save and reopen retains kind',function() local c=card();c.kind='concepts';c.analysis=concept();yes(S.save(c));A.eq(S.get(c.id).analysis.items[1].word,'鲸') end)
test('concepts','regeneration preserves analysis history',function() local c=S.get(card().id);c.analysis.items[1].meaning='修订用法';yes(S.save(c));A.eq(#S.get(c.id).analysis_history,1) end)
test('concepts','save same result avoids duplicate history',function() local c=S.get(card().id);yes(S.save(c));A.eq(#S.get(c.id).analysis_history,1) end)
test('concepts','own thought untouched by concept generation data',function() local c=S.get(card().id);c.thought='自己的想法';yes(S.save(c));A.eq(S.get(c.id).thought,'自己的想法') end)
test('concepts','markdown contains concept and exact source',function() local c=S.get(card().id);local md=M.markdown(c);yes(md:find('概念总结',1,true));yes(md:find('所有鲸都是哺乳动物。',1,true)) end)
test('concepts','concept prompt avoids encyclopedia',function() local text=X.messages('concepts',card())[1].content;yes(text:find('不做通用百科',1,true));yes(text:find('同名词不同用法',1,true)) end)
test('concepts','no unselected paragraph in request',function() local c=card();c.thought='private-not-sent';local msg=X.messages('concepts',c)[2].content;no(msg:find(c.thought,1,true));yes(msg:find('[p1]',1,true)) end)
test('graph','valid syllogism accepted',function() yes(X.validate('graph',graph(),card())) end)
test('graph','narrative empty graph accepted',function() yes(X.validate('graph',{nodes={},arguments={},links={},note='无推导'},card())) end)
test('graph','unknown conclusion rejected',function() local g=graph();g.arguments[1].conclusion='missing';A.is_nil(X.validate('graph',g,card())) end)
test('graph','unknown premise rejected',function() local g=graph();g.arguments[1].premises[1]='missing';A.is_nil(X.validate('graph',g,card())) end)
test('graph','duplicate node rejected',function() local g=graph();g.nodes[2].id='n1';A.is_nil(X.validate('graph',g,card())) end)
test('graph','duplicate premise rejected',function() local g=graph();g.arguments[1].premises={'n1','n1'};A.is_nil(X.validate('graph',g,card())) end)
test('graph','self supporting inference rejected',function() local g=graph();g.arguments[1].premises[1]='n3';A.is_nil(X.validate('graph',g,card())) end)
test('graph','circular proof rejected',function() local g=graph();local a=copy(g.arguments[1]);a.id='a2';a.premises={'n3','n2'};a.conclusion='n1';g.arguments[2]=a;A.is_nil(X.validate('graph',g,card())) end)
test('graph','joint support needs two premises',function() local g=graph();g.arguments[1].premises={'n1'};g.arguments[1].form='未说明';A.is_nil(X.validate('graph',g,card())) end)
test('graph','syllogism cannot be independent',function() local g=graph();g.arguments[1].mode='独立支持';A.is_nil(X.validate('graph',g,card())) end)
test('graph','deduction form cannot be induction',function() local g=graph();g.arguments[1].method='归纳';A.is_nil(X.validate('graph',g,card())) end)
test('graph','bad source quote rejected',function() local g=graph();g.nodes[1].evidence[1].quote='不存在';A.is_nil(X.validate('graph',g,card())) end)
test('graph','invalid relation rejected',function() local g=graph();g.links={{from='n1',to='n3',relation='支持',label='duplicate'}};A.is_nil(X.validate('graph',g,card())) end)
test('graph','rebuttal retained',function() local g=graph();g.links={{from='n1',to='n3',relation='反驳',label='批评'}};yes(X.validate('graph',g,card()));A.eq(#D.units(g),2) end)
test('graph','independent reasons get independent inference gates',function() local g=graph();g.arguments[1].mode='独立支持';g.arguments[1].form='未说明';local u=D.units(g);A.eq(#u,2);A.eq(#u[1].premises,1);A.eq(#u[2].premises,1) end)
test('graph','joint reasons remain in one gate',function() local u=D.units(graph());A.eq(#u,1);A.eq(#u[1].premises,2) end)
test('graph','criticized argument never shown merely pending',function() local g=graph().arguments[1];g.status='作者批评';yes(D.label(g):find('不作为有效推导',1,true));no(D.label(g):find('需核对',1,true)) end)
test('graph','deduction label not guaranteed truth',function() no(D.label(graph().arguments[1]):find('必然',1,true));yes(D.label(graph().arguments[1]):find('需核对',1,true)) end)
test('graph','induction label is probabilistic',function() local g=graph().arguments[1];g.method='归纳';yes(D.label(g):find('或然',1,true)) end)
local L=require('zhiye.graph_layout')
test('graph','step one hides inference and conclusion',function() local g=L.build(graph());A.eq(g.by.n1.show_at,1);yes(g.by.n3.show_at>1);yes(g.by['@1'].show_at>1) end)
test('graph','step two displays gate but not conclusion',function() local g=L.build(graph());A.eq(g.by['@1'].show_at,2);yes(g.by.n3.show_at>2) end)
test('graph','step three completes conclusion',function() local g=L.build(graph());A.eq(g.by.n3.show_at,3);A.eq(g.steps,3) end)
test('graph','literal markup remains text in native graph',function() local a=graph();a.nodes[1].text='<script>x</script>';A.eq(L.build(a).by.n1.node.text,'<script>x</script>') end)
test('graph','markdown has real diagram and sources',function() local c=card();c.kind='graph';c.analysis=graph();local md=M.markdown(c);yes(md:find('```mermaid',1,true));yes(md:find('n1 --> a1',1,true));yes(md:find('[p1]',1,true)) end)
test('graph','graph cannot overwrite concepts under same id',function() local c=card();c.kind='graph';c.analysis=graph();no(S.save(c));A.eq(S.get(c.id).kind,'concepts') end)
local oldpaths=package.loaded['utils.paths'];local oldnet=package.loaded['ui/network/manager']
local connected=true;local request_count,late,network_cancel=0,nil,false
package.loaded['utils.paths']={chapterPath=function(_,i) return sandbox..'/missing-'..i..'.html' end}
package.loaded['ui/network/manager']={isConnected=function() return connected end}
local remote=copy(ctx);remote.raw_toc=remote.toc;remote.identity={source_id='test',stable_id='book'}
remote.source={prefetchChaptersAsync=function(_,identity,toc,from,n,cb) request_count=request_count+1;late=cb;A.eq(from,0);A.eq(n,2);return {cancel=function() network_cancel=true end} end}
test('range','offline missing chapters do not call source',function()
 connected=false;local error;R.load(remote,1,2,function(c,e) A.is_nil(c);error=e end);A.eq(request_count,0);yes(error);connected=true
end)
test('range','cancel ignores late source completion',function()
 local called=false;local job=R.load(remote,1,2,function() called=true end);job.cancel();late(2,2,0);yes(network_cancel);no(called)
end)
test('range','partial prefetch cannot analyze partial text',function()
 local got,err;R.load(remote,1,2,function(c,e) got=c;err=e end);late(1,2,1,'failed chapter');A.is_nil(got);A.eq(err,'failed chapter')
end)
test('range','unexpected source count rejected',function()
 local got,err;R.load(remote,1,2,function(c,e) got=c;err=e end);late(1,1,0);A.is_nil(got);yes(err)
end)
package.loaded['utils.paths']=oldpaths;package.loaded['ui/network/manager']=oldnet
local shown
package.loaded['ui.themes.widgets.list']={new=function(_,opts) shown=opts;opts.show=function() end;return opts end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,opts) opts.show=function() end;opts.close=function() end;opts.setContent=function(self,data) self.html=data.html;self.text=data.text end;return opts end}
test('range','regenerate is first more action after stance swap',function()
 local U=require('zhiye.ui');local c=card();c.ai={claim='a',reason='b',transfer='c',question='d'};U.more(c,function() end);A.eq(shown.items[1].text,'再理解')
end)
test('graph','manual step entry selects native canvas',function()
 local c=card();c.kind='graph';c.analysis=graph()
 package.loaded['zhiye.graph_canvas']={new=function(_,opts) opts.show=function() end;return opts end}
 local page=D.show(c,true);yes(page.stepping);A.eq(page.card,c)
 package.loaded['zhiye.graph_canvas']=nil
end)

print('V02 MODULE CASES '..require('json').encode(count))
