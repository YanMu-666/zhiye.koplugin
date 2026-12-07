local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local S=require('zhiye.store');local A=require('zhiye.analysis');local V=require('zhiye.card_view')
local sandbox=require('support.config').dir()..'/recovery-flow-'..os.time()..'-'..tostring({}):gsub('[^%w]','');S.root=function() return sandbox end
local n=0;local function test(name,fn) fn();n=n+1;print('PASS '..name) end
local function yes(v,msg) T.is_true(not not v,msg) end
local function no(v) T.is_false(not not v) end
local function same(a,b)
 T.eq(type(a),type(b));if type(a)~='table' then T.eq(a,b);return end
 for k,v in pairs(a) do same(v,b[k]) end
 for k in pairs(b) do T.not_nil(a[k]) end
end
local quote='这是用于校验段号的原创完整引文，保留限定条件。'
local function card() return {version=1,id=string.rep('9',32),kind='concepts',book='原创恢复夹具',chapter='一',quote=quote..'\n邻近段落说明另一个问题。',thought='保留自己的笔记',stance='未表态'} end
local function result() return {items={{word='限定',meaning='原文的限定条件。',evidence={{source='p2',quote=quote}}}},note='条件影响结论。'} end
local callback,calls,shown,preview,closed= nil,0,nil,nil,0
package.loaded['ui/network/manager']={isConnected=function() return true end}
package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(_,_,cb) callback=cb;calls=calls+1;return {cancel=function() end} end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() closed=closed+1 end;return o end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) o.show=function() end;return o end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) preview=o;o.show=function() end;return o end}
package.loaded['ui.themes.widgets.list']={new=function(_,o) shown=o;o.show=function() end;return o end}
local U=require('zhiye.ui');local c=card()
test('RF01 one model callback recovers locally and retains raw audit',function()
 local completed=false;U.analyze(c,function() completed=true end);local raw=result();callback(raw)
 yes(completed);T.eq(calls,1);T.eq(c.analysis.items[1].evidence[1].source,'p1');T.eq(raw.items[1].evidence[1].source,'p2')
 T.eq(c.analysis_recovery.original_result.items[1].evidence[1].source,'p2');T.eq(c.thought,'保留自己的笔记')
end)
test('RF02 recovered result remains draft until explicit save',function() T.is_nil(S.get(c.id));yes(M.valid(c),'card validity');local ok,err=S.save(c);yes(ok,err or 'save failed');local v=assert(S.get(c.id));T.eq(v.analysis_recovery.corrections[1].to,'p1');T.eq(v.thought,c.thought) end)
test('RF03 correction visible in HTML text and markdown',function()
 for _,text in ipairs({V.content(c).html,V.content(c).text,M.markdown(c)}) do yes(text:find('已校正 1 处相邻段号',1,true));yes(text:find('引文文字未改动',1,true)) end
end)
test('RF04 correction detail accessible without model calls',function()
 U.more(c,function() end);local found=false
 for _,item in ipairs(shown.items) do if item.text=='引用校正记录' then found=true;item.callback() end end
 yes(found);yes(preview.text:find('p2 → p1',1,true));T.eq(calls,1)
end)
test('RF05 fresh correct generation clears current audit preserving history',function()
 U.analyze(c);local raw=result();raw.items[1].evidence[1].source='p1';callback(raw)
 T.is_nil(c.analysis_recovery);T.is_nil(M.recoveryNote(c));yes(S.save(c))
 local saved=assert(S.get(c.id));T.eq(#saved.analysis_history,1);T.eq(saved.analysis_history[1].analysis_recovery.corrections[1].from,'p2')
end)
test('RF06 unrecoverable result does not replace prior analysis or notes',function()
 local previous=M.copy(c.analysis);U.analyze(c);local raw=result();raw.items[1].evidence[1].quote='这是编造出来的句子，并不在实际原文中。';callback(raw)
 same(c.analysis,previous);T.eq(c.thought,'保留自己的笔记');yes(preview.title:find('生成未完成',1,true))
end)
test('RF07 cancellation prevents local recovery as well as result adoption',function()
 local fresh=card();local handle=U.analyze(fresh);handle.cancel();callback(result());T.is_nil(fresh.analysis);T.is_nil(fresh.analysis_recovery)
end)
test('RF08 malformed audit metadata is rejected on save',function()
 local v=card();v.analysis=result();v.analysis.items[1].evidence[1].source='p1'
 v.analysis_recovery={version=1,original_result=result(),corrections={{path='items[1].evidence[1].source',from='p2',to='p9'}}};no(M.valid(v))
 v.analysis_recovery.corrections[1].to='p1';yes(M.valid(v))
end)
print('RECOVERY FLOW CASES '..n)
