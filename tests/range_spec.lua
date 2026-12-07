-- Frozen T1-T7 range contracts. Synthetic content only; no model/network calls.
local Assert=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local C=require('zhiye.chapter');local R=require('zhiye.range')
local M=require('zhiye.model')
local queue={}
package.loaded['ui/uimanager']={nextTick=function(_,fn) queue[#queue+1]=fn end}
package.loaded['ui/network/manager']={isConnected=function() return true end}
local function drain()
    local turns=0
    while #queue>0 do local fn=table.remove(queue,1);fn();turns=turns+1;assert(turns<10000,'scheduler loop') end
    return turns
end
local prefix=os.tmpname();os.remove(prefix)
local files={}
local function path(i) return prefix..'-'..i..'.html' end
package.loaded['utils.paths']={chapterPath=function(_,i) return path(i) end}
local function put(i,html)
    local f=assert(io.open(path(i),'wb'));f:write(html);f:close();files[path(i)]=true
end
local function yes(v) Assert.is_true(not not v) end
local function no(v) Assert.is_false(not not v) end
local passed=0
local function test(name,fn) fn();drain();passed=passed+1;print('PASS '..name) end
local function context(toc)
    for i,t in ipairs(toc) do t.idx=t.idx or i;t.uid=t.uid or ('u'..i) end
    local ctx={book='Fixture',source_id='test',stable_id='test-book',path='/fixture',
        chapter_mode=true,toc=toc,raw_toc=toc,current=1,page=1,identity={source_id='test',stable_id='test-book'}}
    R.buildNodes(ctx);return ctx
end
local function load(ctx,indices)
    local out,err,calls
    calls=0
    R.loadNodes(ctx,indices,function(c,e) out=c;err=e;calls=calls+1 end)
    drain();Assert.eq(calls,1);return out,err
end
local toc={
    {title='Part',depth=1,volume='Volume'},
    {title='Chapter',depth=2,volume='Volume'},
    {title='Section',depth=3,volume='Volume',anchors={{title='Alpha',depth=3},{title='Child',depth=4},{title='Beta',depth=3},{title='Gamma',depth=3}}},
    {title='Other chapter',depth=2,volume='Volume'},
    {title='Other part',depth=1,volume='Volume two'},
}
local ctx=context(toc)
local html='<html><body><h1>Section</h1><p>PREAMBLE</p><h2>Alpha</h2><p>FIRST</p>'..
    '<h3>Child</h3><p>CHILD</p><h2>Beta</h2><p>UNSELECTED</p><h2>Gamma</h2><p>LAST</p></body></html>'
for i=1,5 do put(i,i==3 and html or ('<body><h1>Chapter '..i..'</h1><p>TEXT'..i..'</p></body>')) end
test('T1 full volume/chapter/nested-anchor list preserves chapter indices',function()
    Assert.eq(#ctx.nodes,11)
    Assert.eq(ctx.nodes[1].kind,'volume');Assert.eq(ctx.nodes[5].title,'Alpha')
    Assert.eq(ctx.nodes[5].chapter_index,3);Assert.eq(ctx.nodes[6].parent,5)
    Assert.eq(ctx.nodes[7].parent,4)
    Assert.eq(ctx.nodes[4].chapter_index,3);Assert.eq(ctx.nodes[9].chapter_index,4)
    Assert.eq(ctx.toc[4].title,'Other chapter')
end)
test('T2 exact heading, inline markup, entities and quoted attributes',function()
    local h='<body><div data-note="id=\'fake\' >"><h2 id="actual">A <em>&amp;</em> B</h2><p>one</p></div>'..
        '<!-- <h2>A &amp; B</h2> --><script>"<h2>A &amp; B</h2>"</script><h2>Next</h2><p>two</p></body>'
    local spans=assert(C.anchorRanges(h,{{title='A & B',depth=2},{title='Next',depth=2}}))
    local txt=assert(C.sliceHtml(h,spans[1].first,spans[1].last));yes(txt:find('one',1,true));no(txt:find('two',1,true))
    yes(C.anchorRanges(h,{{title='Ignored',id='actual',depth=2}}))
    no(C.anchorRanges(h,{{title='Ignored',id='fake',depth=2}}))
end)
test('T2 missing duplicate and reversed boundaries refuse',function()
    no(C.anchorRanges(html,{{title='Alph',depth=3}}))
    no(C.anchorRanges('<body><h2>A</h2><h2>A</h2></body>',{{title='A'}}))
    no(C.anchorRanges('<body><h2 id="x">A</h2><h2 id="x">B</h2></body>',{{title='A',id='x'}}))
    no(C.anchorRanges(html,{{title='Beta',depth=3},{title='Alpha',depth=3}}))
    no(C.anchorRanges('<body><p>Alpha</p></body>',{{title='Alpha'}}))
end)
test('T3 selected nonconsecutive subheads exclude intervening text',function()
    local out=assert(load(ctx,{5,8}))
    yes(out.quote:find('FIRST',1,true));yes(out.quote:find('CHILD',1,true));yes(out.quote:find('LAST',1,true))
    no(out.quote:find('UNSELECTED',1,true));no(out.quote:find('PREAMBLE',1,true))
    Assert.eq(#out.sections,2);Assert.eq(#out.selected_indices,1);Assert.eq(out.selected_indices[1],3)
    Assert.eq(out.selected_nodes[1],5);Assert.eq(out.selected_nodes[2],8)
end)
test('T3 parent anchor absorbs nested child once',function()
    local out=assert(load(ctx,{5,6}));Assert.eq(#out.sections,1)
    local _,n=out.quote:gsub('CHILD','');Assert.eq(n,1)
end)
test('T3 raw chapter parent includes deeper following chapters and all anchors',function()
    local out=assert(load(ctx,{3,4,5}));Assert.eq(#out.selected_indices,2)
    Assert.eq(out.selected_indices[1],2);Assert.eq(out.selected_indices[2],3)
    Assert.eq(#out.sections,2);yes(out.quote:find('PREAMBLE',1,true));yes(out.quote:find('UNSELECTED',1,true))
    no(out.quote:find('TEXT4',1,true))
end)
test('T3 volume includes chapters and excludes following volume',function()
    local out=assert(load(ctx,{1}));Assert.eq(#out.sections,4);Assert.eq(#out.selected_indices,4)
    yes(out.quote:find('TEXT4',1,true));no(out.quote:find('TEXT5',1,true))
end)
test('T4 local parent uses original XPointer boundaries',function()
    local seen={}
    local localctx={book='Local',source_id='local',stable_id='local',path='/local',chapter_mode=false,current=1,
        toc={{idx=1,title='Parent',depth=1,xpointer='x1'},{idx=2,title='Child',depth=2,xpointer='x2'},
             {idx=3,title='Next',depth=1,xpointer='x3'}},ui={rolling=true}}
    localctx.document={compareXPointers=function() return 1 end,getTextFromXPointers=function(_,a,b)
        seen={a,b};return 'LOCAL-COMPLETE' end};localctx.ui.document=localctx.document
    R.buildNodes(localctx)
    local out=assert(load(localctx,{1,2}));Assert.eq(seen[1],'x1');Assert.eq(seen[2],'x3')
    Assert.eq(out.quote,'LOCAL-COMPLETE');Assert.eq(#out.selected_indices,2)
    localctx.document.compareXPointers=function() return -1 end
    no(load(localctx,{1}))
end)
test('T5 over 24 chapters and 120KB preserve beginning and end',function()
    local chapters,chosen={},{}
    for i=1,30 do chapters[i]={title='C'..i};chosen[i]=i;put(i,'<body><p>BEGIN'..i..string.rep('x',5000)..'END'..i..'</p></body>') end
    local out=assert(load(context(chapters),chosen));Assert.eq(#out.selected_indices,30)
    yes(#out.quote>120000);yes(out.quote:find('BEGIN1',1,true));yes(out.quote:find('END30',1,true))
    local messages=M.messages(out);yes(messages[2].content:find('END30',1,true))
end)
test('T5 3MiB refuses complete oversized text rather than truncating',function()
    no(C.fromHtml('<body>'..string.rep('x',C.limit+1)..'</body>'))
    local c=context{{title='A'},{title='B'}}
    no(R.collect(c,1,2,function() return string.rep('x',math.floor(R.limit/2)) end))
    Assert.eq(C.limit,3*1024*1024);Assert.eq(C.file_limit,16*1024*1024)
end)
test('T6 2048 node limit and invalid indices',function()
    local chapters,chosen={},{}
    for i=1,2049 do chapters[i]={title='C'..i};chosen[i]=i end
    local c=context(chapters)
    no(R.nodeSelection(c,chosen));chosen[2049]=nil;yes(R.nodeSelection(c,chosen))
    for _,bad in ipairs({{0},{1.2},{2050},{1,1},{1,extra=2},{}}) do no(R.nodeSelection(c,bad)) end
    Assert.eq(R.max_entries,2048)
end)
test('T6 source prefetch uses raw position not expanded display row',function()
    local c=context{{title='One',anchors={{title='Sub'}}},{title='Two'}}
    os.remove(path(2));local gotfrom,gotcount
    c.source={prefetchChaptersAsync=function(_,id,raw,from,n,callback)
        gotfrom,gotcount=from,n;Assert.eq(raw,c.raw_toc)
        put(2,'<body><p>REMOTE</p></body>');callback(1,1,0);return {cancel=function() end}
    end}
    yes(load(c,{3}));Assert.eq(gotfrom,1);Assert.eq(gotcount,1)
end)
test('T6 cache failure cannot deliver partial result',function()
    local c=context{{title='One'},{title='Two'}};os.remove(path(2))
    c.source={prefetchChaptersAsync=function(_,id,raw,from,n,callback)
        callback(0,1,1,'fixture failure');return {cancel=function() end} end}
    local out,e=load(c,{1,2});Assert.is_nil(out);Assert.eq(e,'fixture failure')
end)
test('T7 hundreds of synchronous cache groups yield between calls',function()
    local original=R.load;local calls=0
    R.load=function(c,a,b,callback) calls=calls+1;callback({quote='X',sections={{title='T',text='X'}}});return {cancel=function() end} end
    local chapters,chosen={},{}
    for i=1,2048 do chapters[i]={idx=i,title='C'..i} end
    for i=1,2048,2 do chosen[#chosen+1]=i end
    local result
    R.loadSelection(context(chapters),chosen,function(c) result=c end)
    Assert.eq(calls,1);Assert.is_nil(result)
    local ticks=drain();Assert.eq(calls,1024);yes(ticks>=1024);Assert.eq(#result.sections,1024)
    R.load=original
end)
test('T7 cancel before queued work does not complete',function()
    local called=false;local h=R.loadNodes(context{{title='One'}},{1},function() called=true end)
    h.cancel();drain();no(called)
end)
test('T7 cancellation ignores a late network callback',function()
    local c=context{{title='One'}};os.remove(path(1));local late,cancelled,called
    c.source={prefetchChaptersAsync=function(_,id,raw,from,n,callback)
        late=callback;return {cancel=function() cancelled=true end} end}
    local h=R.loadNodes(c,{1},function() called=true end);drain();yes(late)
    h.cancel();yes(cancelled);late(1,1,0);drain();no(called)
end)
for file in pairs(files) do os.remove(file) end
print('RANGE CONTRACT CASES '..passed)
