-- T5/T8/T9: long snapshots stay complete while UI and exports remain bounded.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local S=require('zhiye.store');local X=require('zhiye.analysis')
local n=0
local function test(name,fn) fn();n=n+1;print('PASS '..name) end
local function yes(v) T.is_true(not not v) end
local function no(v) T.is_false(not not v) end
local c={version=1,id=string.rep('8',32),scope='range',book='原创长范围夹具',chapter='第一章 — 第三十章',thought='',stance='未表态',
 range_start=1,range_end=30,range_ids={'1','30'},selected_indices={},selected_nodes={1,3},sections={}}
for i=1,30 do
 c.selected_indices[i]=i;c.sections[i]={title='第'..i..'章',text='首'..i..string.rep('正文',900)..'尾'..i}
end
local parts={};for _,s in ipairs(c.sections) do parts[#parts+1]=s.text end;c.quote=table.concat(parts,'\n')
local sandbox=require('support.config').dir()..'/long-range-'..os.time()..'-'..tostring({}):gsub('[^%w]','')
S.root=function() return sandbox end

test('L01 more than 24 entries and 120KB validates and reopens intact',function()
 yes(#c.quote>120000);yes(M.valid(c));assert(S.save(c));local saved=assert(S.get(c.id))
 T.eq(saved.quote,c.quote);T.eq(#saved.selected_indices,30);T.eq(saved.sections[30].text,c.sections[30].text);T.eq(saved.selected_nodes[2],3)
end)
test('L02 all analysis modes receive first and last source',function()
 for _,kind in ipairs({'understanding','concepts','graph'}) do
  local v=M.copy(c);if kind~='understanding' then v.kind=kind end
  local msg=M.messages(v)[2].content
  yes(msg:find(c.sections[1].text,1,true));yes(msg:find(c.sections[30].text,1,true))
 end
end)
test('L03 long preview is bounded and declares complete retained snapshot',function()
 local s=M.sourcePreview(c);yes(#s<1500);yes(s:find(c.book,1,true));yes(s:find(c.chapter,1,true));no(s:find(c.sections[1].text,1,true))
end)
test('L04 long markdown in each mode avoids full source copy',function()
 for _,kind in ipairs({'understanding','concepts','graph'}) do
  local v=M.copy(c);if kind~='understanding' then v.kind=kind end
  local md=M.markdown(v);yes(#md<10000);yes(md:find(c.chapter,1,true));no(md:find(c.sections[30].text,1,true))
 end
end)
test('L05 brief library retains identifiers but not large snapshots',function()
 local cards= S.list('',true);T.eq(#cards,1);T.eq(cards[1].id,c.id);T.eq(cards[1].chapter,c.chapter);T.is_nil(cards[1].sections);yes(#cards[1].quote<400)
 T.eq(S.get(cards[1].id).quote,c.quote);T.eq(#S.list('尾30',true),1)
end)
test('L06 old short source preview and identity remain stable',function()
 local v=M.copy(c);v.quote='短原文';v.selected_nodes=nil;T.eq(M.sourcePreview(v),v.quote);no(M.key(v):find('nodes:',1,true));yes(M.markdown(v):find('短原文',1,true))
end)
test('L07 malformed node selections refuse save',function()
 for _,nodes in ipairs({{2,1},{1,1},{0},{1.5},{'1'}}) do local v=M.copy(c);v.selected_nodes=nodes;no(M.valid(v)) end
end)
local shown,preview,options
package.loaded['ui.themes.widgets.list']={new=function(_,o) shown=o;o.show=function() end;o.close=function() end;o.refresh=function() end;return o end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) o.show=function() end;return o end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) preview=o;o.show=function() end;return o end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o) o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() end;return o end}
package.loaded['ui/network/manager']={isConnected=function() return true end}
package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(_,opts) options=opts;return {cancel=function() end} end}
local U=require('zhiye.ui')
test('L08 UI uses long timeout without a real model call',function() local job=U.analyze(c);T.eq(options.timeout,600);job.cancel() end)
test('L09 more source viewer stays bounded',function()
 U.more(c,function() end)
 for _,item in ipairs(shown.items) do if item.text=='查看范围' then item.callback() end end
 yes(preview);T.eq(preview.text,M.sourcePreview(c))
end)
test('L10 full nodes shown, toggles do not navigate or request AI',function()
 local ctx={source_id='test',stable_id='ui',current=1,document={},toc={{title='章'}},nodes={
 {kind='chapter',chapter_index=1,title='章',depth=1},{kind='anchor',chapter_index=1,title='子节',depth=2}}}
 U.selectRange(ctx);T.eq(#shown.items,2);yes(shown.items[2].text:find('子节',1,true));yes(shown.items[1].checked)
 shown.on_toggle(2,true,shown.items[2]);T.eq(options.timeout,600)
end)
print('LONG RANGE CASES '..n..'/'..n)
