local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local S=require('zhiye.store');local A=require('zhiye.analysis');local V=require('zhiye.card_view')
local sandbox=require('support.config').dir()..'/partial-flow-'..os.time()..'-'..tostring({}):gsub('[^%w]','');S.root=function() return sandbox end
local n=0;local function test(name,fn) fn();n=n+1;print('PASS '..name) end
local function yes(v,msg) T.is_true(not not v,msg) end
local function no(v) T.is_false(not not v) end
local function same(a,b)
 T.eq(type(a),type(b));if type(a)~='table' then T.eq(a,b);return end
 for k,v in pairs(a) do same(v,b[k]) end
 for k in pairs(b) do T.not_nil(a[k]) end
end
local quote='这是用于离线校验的原创观测记录。'
local function card() return {version=1,id=string.rep('8',32),kind='graph',book='原创夹具',chapter='一',quote=quote,thought='保留笔记',stance='未表态'} end
local function group(id,from,to)
    return {id=id,premises={from},conclusion=to,mode='独立支持',method='未说明',form='未说明',
        status='作者认可',explanation='测试用推导说明。',evidence={{source='p1',quote=quote}}}
end
local function graph()
    local g={nodes={},arguments={group('a1','n1','n2'),group('a2','n2','n3')},links={},note='原模型的主线描述。'}
    for i=1,4 do g.nodes[i]={id='n'..i,text='观测状态'..i,detail='原创说明',origin='作者主张',evidence={{source='p1',quote=quote}}} end
    return g
end
local function broken()
    local g=graph();g.arguments[3]=group('a3','n1','n1');return g
end
local callback,calls,shown,preview,closed= nil,0,nil,nil,0
package.loaded['ui/network/manager']={isConnected=function() return true end}
package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(_,_,cb) callback=cb;calls=calls+1;return {cancel=function() end} end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() closed=closed+1 end;return o end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) o.show=function() end;o.close=function() o.closed=true end;return o end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) preview=o;o.show=function() end;o.close=function() o.closed=true end;return o end}
package.loaded['ui.themes.widgets.list']={new=function(_,o) shown=o;o.show=function() end;o.close=function() o.closed=true end;return o end}
local U=require('zhiye.ui');local c=card()
test('PF01 first partial is draft and uses one request',function()
 local done=false;U.analyze(c,function() done=true end);callback(broken())
 yes(done);T.eq(calls,1);T.eq(#c.analysis.arguments,2);T.eq(#c.analysis_partial.omitted,1)
 T.is_nil(c.analysis_recovery);T.is_nil(S.get(c.id));T.eq(c.thought,'保留笔记')
end)
test('PF02 save reopen and audit persist',function()
 yes(M.valid(c));yes(S.save(c));local saved=assert(S.get(c.id));same(saved.analysis_partial,c.analysis_partial)
 T.eq(saved.thought,c.thought)
end)
test('PF03 HTML text markdown say partial and suppress original summary',function()
 for _,text in ipairs({V.content(c).html,V.content(c).text,M.markdown(c)}) do
  yes(text:find('部分结果',1,true));yes(text:find('未显示 1 组',1,true))
  no(text:find('原模型的主线描述。',1,true));no(text:find('a3{',1,true))
 end
end)
test('PF04 audit is accessible and labels original output',function()
 U.more(c,function() end);local found=false
 for _,item in ipairs(shown.items) do if item.text=='未采用的推导' then found=true;item.callback() end end
 yes(found);yes(preview.text:find('n1 → n1',1,true));yes(preview.text:find('未采用的模型摘要',1,true));T.eq(calls,1)
end)
test('PF05 existing result requires choice and keep preserves state',function()
 local old=M.copy(c);local completed=false;U.analyze(c,function() completed=true end);callback(broken())
 no(completed);same(c,old);T.eq(preview.title,'新结果仅部分可用');preview.buttons[1].callback();same(c,old)
end)
test('PF06 viewing partial changes draft only and keeps notes',function()
 local old=assert(S.get(c.id));local raw=broken();raw.nodes[1].detail='更新的说明'
 local done=false;U.analyze(c,function() done=true end);callback(raw);no(done);preview.buttons[2].callback()
 yes(done);T.eq(c.analysis.nodes[1].detail,'更新的说明');same(S.get(c.id),old);T.eq(c.thought,'保留笔记')
end)
test('PF07 saving replacement archives original partial audit',function()
 yes(S.save(c));local saved=assert(S.get(c.id));T.eq(#saved.analysis_history,1)
 T.eq(saved.analysis_history[1].analysis_partial.omitted[1].id,'a3')
end)
test('PF08 complete regeneration clears marker preserving history',function()
 U.analyze(c);callback(graph());T.is_nil(c.analysis_partial);yes(S.save(c))
 local saved=assert(S.get(c.id));T.eq(#saved.analysis_history,2);yes(saved.analysis_history[2].analysis_partial)
 T.is_nil(M.partialNote(c))
end)
test('PF09 invalid citation never replaces previous graph',function()
 local old=M.copy(c);U.analyze(c);local raw=broken();raw.arguments[3].evidence[1].quote='虚构引文';callback(raw)
 same(c,old);yes(preview.title:find('生成未完成',1,true))
end)
test('PF10 cancellation stops partial adoption',function()
 local old=M.copy(c);local h=U.analyze(c);h.cancel();callback(broken());same(c,old)
end)
test('PF11 cancellation while choice pending keeps original',function()
 local old=M.copy(c);local h=U.analyze(c);callback(broken());h.cancel();preview.buttons[2].callback();same(c,old)
end)
test('PF12 request failure retains prior card',function()
 local old=M.copy(c);U.analyze(c);callback(nil,'synthetic network error');same(c,old)
end)
test('PF13 forged audit cannot save or export',function()
 local v=card();v.analysis,_,_,v.analysis_partial=A.partialGraph(broken(),v);yes(M.valid(v))
 v.analysis_partial.omitted[1].index=1;no(M.valid(v));no(S.save(v));no(S.export(v))
end)
test('PF14 links-only partial explicitly says no drawable inference',function()
 local v=card();local raw=broken();raw.arguments={raw.arguments[3]};raw.links={{from='n1',to='n2',relation='相关',label='相关说明'}}
 v.analysis,_,_,v.analysis_partial=A.partialGraph(raw,v);yes(v.analysis)
 yes(M.partialNote(v):find('无可展示推导',1,true));yes(M.markdown(v):find('部分结果',1,true))
end)
test('PF15 stale choice cannot overwrite newer generation',function()
 U.analyze(c);callback(broken());local oldprompt=preview
 U.analyze(c);local raw=graph();raw.nodes[1].detail='最新结果';callback(raw)
 oldprompt.buttons[2].callback();T.eq(c.analysis.nodes[1].detail,'最新结果');T.is_nil(c.analysis_partial)
end)
print('PARTIAL FLOW CASES '..n)
