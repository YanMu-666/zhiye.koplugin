local T=require('support.assert')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'));package.path=plugin..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local A=require('zhiye.analysis');local S=require('zhiye.store')
local count=0
local function yes(v) T.is_true(not not v) end
local function no(v) T.is_false(not not v) end
local function test(id,fn) fn();count=count+1;print('PASS '..id) end
local function card()
 return {version=1,id=string.rep('6',32),kind='graph',book='原创校验夹具',quote='所有鲸都是哺乳动物。所有哺乳动物都是动物。\n因此所有鲸都是动物。',thought='个人笔记保持',stance='未表态'}
end
local function graph()
 return {nodes={
 {id='n1',text='所有鲸都是哺乳动物',detail='前提一',origin='作者主张',evidence={{source='p1',quote='所有鲸都是哺乳动物。'}}},
 {id='n2',text='所有哺乳动物都是动物',detail='前提二',origin='作者主张',evidence={{source='p1',quote='所有哺乳动物都是动物。'}}},
 {id='n3',text='所有鲸都是动物',detail='结论',origin='作者主张',evidence={{source='p2',quote='因此所有鲸都是动物。'}}}},
 arguments={{id='a1',premises={'n1','n2'},conclusion='n3',mode='共同前提',method='演绎',form='三段论',status='作者认可',explanation='中项连接两前提。',evidence={{source='p1',quote='所有鲸都是哺乳动物。'}}}},links={},note='有效直言推断'}
end
local function checked(g,c) c=c or card();return A.validate('graph',A.prepare('graph',g,c),c,true) end
local function rejected(g,path)
 local v,e,d=checked(g);T.is_nil(v);yes(e);yes(d and d.code);T.eq(d.path,path);return e,d
end
test('V01 trim known symbolic fields only on a copy',function()
 local g=graph();g.nodes[1].id=' n1\t';g.nodes[1].origin='作者主张 ';g.nodes[1].evidence[1].source=' p1 '
 g.arguments[1].id=' a1 ';g.arguments[1].mode=' 共同前提 ';g.arguments[1].premises[1]=' n1 ';g.arguments[1].conclusion=' n3 '
 g.links={{from=' n1 ',to=' n3 ',relation='限定 ',label='范围'}}
 local before=require('json').encode(g);local v=assert(checked(g));T.eq(v.nodes[1].id,'n1');T.eq(v.links[1].from,'n1');T.eq(v.arguments[1].mode,'共同前提');T.eq(require('json').encode(g),before)
end)
test('V02 quote trimming requires exact same paragraph match',function()
 local g=graph();g.nodes[1].evidence[1].quote=' \n所有鲸都是哺乳动物。\t';local v=assert(checked(g));T.eq(v.nodes[1].evidence[1].quote,'所有鲸都是哺乳动物。')
 local c=card();c.quote=' 所有鲸都是哺乳动物。 所有哺乳动物都是动物。\n因此所有鲸都是动物。';g.nodes[1].evidence[1].quote=' 所有鲸都是哺乳动物。 '
 T.eq(assert(checked(g,c)).nodes[1].evidence[1].quote,g.nodes[1].evidence[1].quote)
end)
test('V03 internal whitespace is not erased to force a quote match',function() local g=graph();g.nodes[1].evidence[1].quote='所有 鲸都是哺乳动物。';rejected(g,'nodes[1].evidence[1].quote') end)
test('V04 quotation in wrong paragraph is not remapped',function() local g=graph();g.nodes[1].evidence[1].source='p2';rejected(g,'nodes[1].evidence[1].quote') end)
test('V05 nonexistent source remains invalid',function() local g=graph();g.nodes[1].evidence[1].source=' p999 ';rejected(g,'nodes[1].evidence[1].source') end)
test('V06 changed negation or punctuation is not repaired',function()
 for _,q in ipairs({'所有鲸不是哺乳动物。','所有鲸都是哺乳动物！'}) do local g=graph();g.nodes[1].evidence[1].quote=q;rejected(g,'nodes[1].evidence[1].quote') end
end)
test('V07 seventy supplementary Chinese codepoints satisfy label contract',function() local g=graph();g.nodes[1].text=string.rep('𠮷',70);yes(checked(g)) end)
test('V08 old valid 240 byte ASCII labels remain readable',function() local g=graph();g.nodes[1].text=string.rep('x',240);yes(A.validate('graph',g,card())) end)
test('V09 overlong and invalid UTF8 labels are located',function()
 local g=graph();g.nodes[1].text=string.rep('𠮷',81);local _,d=rejected(g,'nodes[1].text');yes(type(d.actual)=='number');yes(type(d.limit)=='number')
 g.nodes[1].text=string.rep(string.char(255),280);rejected(g,'nodes[1].text')
end)
test('V10 missing arrays are never invented',function() local g=graph();g.arguments=nil;rejected(g,'arguments');T.is_nil(A.prepare('graph',g,card()).arguments) end)
test('V11 invalid enum identifies its field',function() local g=graph();g.arguments[1].status='作者肯定';rejected(g,'arguments[1].status') end)
test('V12 bad node reference identifies its field',function() local g=graph();g.arguments[1].conclusion='n999';rejected(g,'arguments[1].conclusion') end)
test('V13 self support and inference cycles remain invalid',function()
 local g=graph();g.arguments[1].conclusion='n1';T.is_nil(checked(g))
 g=graph();local a=M.copy(g.arguments[1]);a.id='a2';a.premises={'n3'};a.conclusion='n1';a.mode='独立支持';a.form='未说明';a.method='未说明';g.arguments[2]=a;T.is_nil(checked(g))
end)
test('V14 conjunction still needs multiple premises',function() local g=graph();g.arguments[1].premises={'n1'};T.is_nil(checked(g)) end)
test('V15 criticized author rebuttal remains rejected',function()
 local g=graph();g.arguments[1].status='作者批评';g.nodes[3].origin='作者反驳';local v,err,issue=checked(g);T.is_nil(v);yes(err:find('作者的反驳',1,true));yes(issue)
end)
test('V16 hidden evidence and premise limits are documented and enforced',function()
 local g=graph();for i=2,5 do g.nodes[1].evidence[i]=M.copy(g.nodes[1].evidence[1]) end;rejected(g,'nodes[1].evidence')
 g=graph();g.arguments[1].premises={'n1','n2','n1','n2','n1'};rejected(g,'arguments[1].premises')
 local msg=A.messages('graph',card())[1].content;yes(msg:find('4',1,true));yes(msg:find('1200',1,true));yes(msg:find('1800',1,true))
end)
local tmp=os.tmpname();os.remove(tmp);local sandbox=require('support.config').dir()..'/zhiye-r10-'..tmp:match('[^/]+$');S.root=function() return sandbox end
local shown,requests,callback,options,messages,logs,closed,cancels=nil,0,nil,nil,nil,{},0,0
package.loaded['ui/network/manager']={isConnected=function() return true end}
package.loaded['utils.settings']={get=function() return {ai_endpoint='https://api.deepseek.com/v1',ai_model='deepseek-flash'} end}
package.loaded['utils.log']={warn=function(...) local args={...};logs[#logs+1]=table.concat(args,' ') end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) o.show=function() shown=o end;return o end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) o.show=function() shown=o end;return o end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() closed=closed+1 end;return o end}
package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(m,o,cb) requests=requests+1;messages=m;options=o;callback=cb;return {cancel=function() cancels=cancels+1 end} end}
local U=require('zhiye.ui')
local function read(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return s end
local failurepath=sandbox..'/diagnostics/last-generation.json'
test('V17 single strong model request has original but no candidate draft',function()
 requests=0;local c=card();U.analyze(c);T.eq(requests,1);T.eq(options.model,'deepseek-v4-pro');T.eq(#messages,2)
 yes(messages[2].content:find(c.quote:match('[^\n]+'),1,true));no(messages[2].content:find('候选草稿',1,true));callback(graph());T.eq(requests,1);yes(c.analysis)
end)
test('V18 validation failure preserves notes and records exact error',function()
 requests=0;local c=card();c.analysis=graph();local old=c.analysis;U.analyze(c);local g=graph();g.nodes[1].evidence[1].source='p999';callback(g)
 T.eq(requests,1);T.eq(c.analysis,old);T.eq(c.thought,'个人笔记保持');T.eq(shown.title,'生成未完成');yes(shown.text:find('nodes[1]',1,true))
 local d=require('json').decode(read(failurepath));T.eq(d.issue.path,'nodes[1].evidence[1].source');T.eq(d.result.nodes[1].evidence[1].source,'p999')
 yes(table.concat(logs):find('nodes[1].evidence[1].source',1,true));no(table.concat(logs):find(c.quote,1,true))
end)
test('V19 safe format repair succeeds without another request',function()
 requests=0;local c=card();U.analyze(c);local g=graph();g.nodes[1].evidence[1].source=' p1 ';g.nodes[1].evidence[1].quote='所有鲸都是哺乳动物。\n';callback(g)
 T.eq(requests,1);yes(c.analysis);T.eq(c.analysis.nodes[1].evidence[1].source,'p1');T.eq(c.analysis.nodes[1].evidence[1].quote,'所有鲸都是哺乳动物。')
end)
test('V20 one latest diagnostic excludes personal thoughts and settings',function()
 local c=card();c.api_key='NEVER_COPY_KEY';c.thought='NEVER_COPY_THOUGHT';c.ai_history={{secret='NEVER_COPY_HISTORY'}}
 yes(S.recordFailure(c,graph(),{code='first',path='result'}));yes(S.recordFailure(c,graph(),{code='latest',path='result'}))
 local raw=read(failurepath);local v=require('json').decode(raw);T.eq(v.issue.code,'latest')
 for _,s in ipairs({'NEVER_COPY_KEY','NEVER_COPY_THOUGHT','NEVER_COPY_HISTORY'}) do no(raw:find(s,1,true)) end
 local n=0;for file in require('libs/libkoreader-lfs').dir(sandbox..'/diagnostics') do if file~='.' and file~='..' then n=n+1 end end;T.eq(n,1)
end)
test('V21 oversized or failed diagnostic never damages cards or hides failure',function()
 local c=card();c.kind=nil;yes(S.save(c));local path=sandbox..'/cards/'..c.id..'.json';local before=read(path);local previous=read(failurepath)
 no(S.recordFailure(c,{huge=string.rep('x',524289)},{code='large',path='result'}));T.eq(read(path),before);T.eq(read(failurepath),previous)
 local atomic=S.atomic;S.atomic=function() return nil,'injected failure' end
 local gc=card();U.analyze(gc);callback({});T.eq(shown.title,'生成未完成');T.eq(read(path),before);S.atomic=atomic
end)
test('V22 canceled request cannot write diagnostic or card',function()
 local before=read(failurepath);requests=0;cancels=0;local c=card();local old=graph();c.analysis=old
 local job=U.analyze(c);job.cancel();callback({});T.eq(requests,1);T.eq(cancels,1);T.eq(c.analysis,old);T.eq(read(failurepath),before)
end)
print('GENERATION CASES '..count)
