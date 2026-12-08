local T=require('support.assert')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'));package.path=plugin..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local R=require('zhiye.range');local B=require('zhiye.book');local P=require('zhiye.book_model');local S=require('zhiye.book_store')
local hash=require('ffi/sha2').md5
local temp=os.tmpname();os.remove(temp)
local root=require('support.config').dir()..'/zhiye-book-'..temp:match('[^/]+$')
S.root=function() return root end
local queue={};package.loaded['ui/uimanager']={nextTick=function(_,fn) queue[#queue+1]=fn end}
local function drain()
 local n=0;while #queue>0 do local f=table.remove(queue,1);f();n=n+1;assert(n<20000,'async loop') end
end
local cfg={ai_model='deepseek-flash',ai_endpoint='https://api.deepseek.com/v1',ai_api_key='NEVER_SAVE_KEY'}
package.loaded['utils.settings']={get=function() return cfg end}
local connected=true;package.loaded['ui/network/manager']={isConnected=function() return connected end}
local requests,deliveries,cancels={}, {},0
package.loaded.ai={isConfigured=function() return true end,jsonExtract=function(messages,opts,cb)
 requests[#requests+1]={messages=messages,options=opts};deliveries[#deliveries+1]=cb
 return {cancel=function() cancels=cancels+1 end}
end}
local function context(name,source)
 local toc={};for i in ipairs(source) do toc[i]={idx=i,title=i==1 and '引言' or ('第'..i..'章'),uid='chapter-'..i} end
 local document={};return {book=name,stable_id=name,source_id='synthetic',chapter_mode=true,toc=toc,current=1,document=document,ui={document=document},texts=source}
end
local originalLoad=R.load
R.load=function(ctx,first,last,cb)
 T.eq(first,last)
 local s=ctx.texts[first]
 if s==false then cb(nil,'injected missing') else cb({quote='WRAPPER '..s,sections={{text=s}},has_images=ctx.images}) end
 return {cancel=function() end}
end
local function prepared(ctx)
 local job,err;B.prepare(ctx,function(j,e) job,err=j,e end);drain();return job,err
end
local function response(req)
 local user=req.messages[2].content
 local source=user:match('正文开始\n(.-)\n正文结束$')
 if source then
  local q=source:match('[^\n]+') or source
  if #q>100 then local finish=100;while q:byte(finish+1)>=128 and q:byte(finish+1)<192 do finish=finish-1 end;q=q:sub(1,finish) end
  return {summary='完整材料的内容归纳。',role='说明本部分的作用。',concepts='概念：在本处的含义。',claims={{text='作者陈述的观点。',origin='作者主张',evidence={q}}}}
 end
 local start=assert(user:find('{',1,true));local data=require('json').decode(user:sub(start))
 local refs={};for id in pairs(data.evidence) do refs[#refs+1]=id end;table.sort(refs)
 while #refs>5 do table.remove(refs) end
 if req.messages[1].content:find('framework',1,true) then
  return {overview='作者整本书的内容，包含主要区分与论述。',thesis='整书主旨的AI归纳。',overview_refs=refs,thesis_refs=refs,
   framework={{title='解释与应用',summary='本部分讲了什么。',connection='从解释转向应用，不自动构成因果。',refs=refs}},
   conclusions={{origin='作者主张',statement='完整结论。',explanation='主要依据及适用范围。',refs=refs}}}
 end
 return {summary='综合所有子材料的内容。',role='本部分的作用。',concepts='概念总结。',claims={{text='合并的观点。',origin='AI归纳',refs=refs}}}
end
local function finish(job)
 local result,err;B.run(job,nil,function(j,e) result,err=j,e end);drain()
 local n=0
 while #deliveries>0 do
  local cb=table.remove(deliveries,1);local req=requests[#requests];cb(response(req));drain();n=n+1;assert(n<10000)
 end
 return result,err
end
local cases=0
local function test(name,fn) fn();cases=cases+1;print('PASS '..name) end
local base=context('全文完整夹具',{'引言包含作者的讨论主题。','第二章包含论点、限定与反例。'})
local job
test('B01 preflight uses every full TOC material and no AI',function()
 job=assert(prepared(base));T.eq(#job.materials,2);T.eq(#requests,0);T.eq(job.coverage.loaded,2);T.eq(job.coverage.intro,1)
 T.eq(S.source(job.materials[1].source_hash),base.texts[1]);T.eq(job.bytes,#base.texts[1]+#base.texts[2]);T.eq(job.status,'ready')
end)
test('B02 plan counts first extraction and synthesis requests',function()
 local p=B.plan(job);T.is_true(p.ready);T.eq(p.requests_total,3);T.eq(p.requests_remaining,3);T.eq(p.model,'deepseek-flash')
 T.is_true(p.retry_note:find('重试',1,true));T.is_nil(p.price);T.eq(p.output_tokens_per_request,3500)
end)
test('B03 exact quote validation rejects mutated evidence without rewriting',function()
 local m=job.materials[1];local c=m.chunks[1];local raw=response{messages=P.extractionMessages(job,m,c,base.texts[1])}
 raw.claims[1].evidence={'原文没有这句话。'};local v,e=P.validateExtract(raw,m,c,base.texts[1],string.rep('a',32));T.is_nil(v);T.is_true(e:find('逐字',1,true))
end)
test('B04 full run preserves source links and never overrides model',function()
 local result,err=finish(job);T.is_nil(err);T.eq(result.status,'complete');T.eq(#requests,3);T.is_true(result.result.overview:find('作者',1,true))
 for _,req in ipairs(requests) do T.is_nil(req.options.model);T.eq(req.options.stream,false) end
 local e=result.result.evidence[result.result.conclusions[1].refs[1]];T.not_nil(e);T.not_nil(S.source(e.source_hash));T.is_true(S.source(e.source_hash):find(e.quote,1,true))
end)
test('B05 reopening reuses final cache with zero new requests',function()
 local old=#requests;local again=assert(prepared(base));T.eq(again.status,'complete');T.eq(B.plan(again).requests_remaining,0)
 connected=false;local result,err=finish(again);connected=true;T.is_nil(err);T.eq(result.status,'complete');T.eq(#requests,old)
end)
test('B06 personal judgement and export survive preflight',function()
 job.thought='自己的判断不会进入请求。';job.reason='个人理由';job.stance='部分认同';job.user_saved=true;T.is_true(B.save(job))
 local again=assert(prepared(base));T.eq(again.thought,job.thought);T.eq(again.reason,'个人理由');T.eq(again.user_saved,true)
 local path=assert(B.export(again));local f=assert(io.open(path));local s=f:read('*a');f:close();T.is_true(s:find('自己的判断',1,true));T.is_true(s:find('叙述框架',1,true))
 for _,req in ipairs(requests) do T.is_false(req.messages[2].content:find(job.thought,1,true)) end
end)
test('B07 changing one chapter reuses unaffected extraction but invalidates synthesis',function()
 local changed=M.copy(base);changed.texts[2]='第二章正文被更新，需要重新提炼。';local v=assert(prepared(changed));T.is_false(v.id==job.id)
 T.eq(B.plan(v).requests_remaining,2);T.eq(B.get(job.id).thought,job.thought);T.not_nil(B.get(job.id).result)
end)
test('B08 changed provider model creates separate job and old summary remains readable',function()
 cfg.ai_model='custom-small';local v=assert(prepared(base));T.is_false(v.id==job.id);T.eq(B.plan(v).requests_remaining,3)
 T.not_nil(B.get(job.id).result);T.is_false(B.plan(job).ready);cfg.ai_model='deepseek-flash'
end)
test('B09 incomplete materials persist a manifest and prohibit AI',function()
 local c=context('缺章夹具',{'可读取的完整文字。',false});local j,e=prepared(c);T.not_nil(j);T.not_nil(e);T.eq(j.status,'incomplete');T.eq(#j.coverage.missing,1)
 local before=#requests;local result,err;B.run(j,nil,function(v,x)result,err=v,x end);drain();T.not_nil(err);T.eq(#requests,before);T.eq(B.get(j.id).coverage.loaded,1)
end)
test('B10 pause ignores a late response and resumes only unfinished work',function()
 local j=assert(prepared(context('暂停夹具',{'第一部分完整内容。','第二部分完整内容。'})))
 local h=B.run(j,nil,function() end);drain();local cb=table.remove(deliveries,1);cb(response(requests[#requests]));drain()
 local late=table.remove(deliveries,1);h.cancel();local before=#requests;late(response(requests[#requests]));drain()
 T.eq(#requests,before);T.eq(j.status,'paused');T.is_true(cancels>0);T.eq(B.plan(j).requests_remaining,2)
 local r,e=finish(B.get(j.id));T.is_nil(e);T.eq(r.status,'complete');T.eq(#requests,before+2)
end)
test('B11 failed final synthesis retains cached chapters for retry',function()
 local j=assert(prepared(context('综合失败夹具',{'完整正文。'})))
 B.run(j,nil,function() end);drain();table.remove(deliveries,1)(response(requests[#requests]));drain();table.remove(deliveries,1)({});drain()
 T.eq(j.status,'failed');T.eq(B.plan(j).requests_remaining,1);local before=#requests;T.is_nil(select(2,finish(j)));T.eq(#requests,before+1)
end)
test('B12 mid-job model changes stop before another request',function()
 local j=assert(prepared(context('变更模型夹具',{'第一部分。','第二部分。'})))
 B.run(j,nil,function() end);drain();local before=#requests;cfg.ai_model='other';table.remove(deliveries,1)(response(requests[#requests]));drain()
 T.eq(#requests,before);T.eq(j.status,'failed');cfg.ai_model='deepseek-flash'
end)
test('B13 UTF8 chunking covers every source byte without broken character',function()
 local s=string.rep('甲𠮷乙\n',4000);local chunks=assert(P.split(s,37));local out={}
 for _,c in ipairs(chunks) do local p=s:sub(c.first,c.last);out[#out+1]=p;T.is_true(#p<=37);T.is_false(p:byte(1)>=128 and p:byte(1)<192) end
 T.eq(table.concat(out),s)
end)
test('B14 long chapters and many chapters include merge calls in plan',function()
 local c=context('长书夹具',{string.rep('段落很长。\n',3000),'第二章。','第三章。','第四章。','第五章。'})
 local j=assert(prepared(c));local p=B.plan(j);T.is_true(#j.materials[1].chunks>1);T.is_true(p.requests_total>#j.materials+1)
 local result,err=finish(j);T.is_nil(err);T.eq(result.status,'complete')
end)
test('B15 source snapshot corruption blocks requests and preserves results',function()
 local j=assert(prepared(context('损坏材料夹具',{'原本完整的材料。'})));local before=#requests
 T.is_true(S.source(j.materials[1].source_hash,'corrupted'));local err;B.run(j,nil,function(_,e)err=e end);drain()
 T.not_nil(err);T.eq(#requests,before)
end)
test('B16 invented synthesis evidence ID is rejected',function()
 local raw={overview='内容',thesis='主旨',overview_refs={'invented'},thesis_refs={'invented'},framework={{}},conclusions={{}}}
 T.is_nil(P.validateMerge(raw,{},true))
end)
test('B17 persisted jobs do not contain credentials',function()
 local f=assert(io.open(S.root()..'/jobs/'..job.id..'.json'));local s=f:read('*a');f:close();T.is_false(s:find('NEVER_SAVE_KEY',1,true));T.is_false(s:find('ai_api_key',1,true))
end)
test('B18 local unlisted front matter is included only at verified boundaries',function()
 local doc={getPageXPointer=function()return 'start' end,compareXPointers=function()return 1 end,getTextFromXPointers=function(_,a,b)T.eq(a,'start');T.eq(b,'toc1');return '未编目的前言完整文字。' end}
 local c=context('本地前言夹具',{'第一章完整正文。'});c.chapter_mode=false;c.document=doc;c.ui={rolling=true,document=doc};c.toc[1].xpointer='toc1'
 local j=assert(prepared(c));T.eq(j.coverage.total,2);T.eq(#j.materials,2);T.eq(j.materials[1].kind,'front');T.eq(S.source(j.materials[1].source_hash),'未编目的前言完整文字。')
end)
test('B19 unknown local boundaries and PDFs are never treated as full chapters',function()
 local c=context('PDF夹具',{'page text'});c.chapter_mode=false;c.ui.rolling=nil
 local j,e=prepared(c);T.is_nil(j);T.not_nil(e)
end)
test('B20 library and find return complete separate persisted versions',function()
 local list,damaged=B.list('全文完整夹具');T.eq(damaged,0);T.is_true(#list>=2);T.not_nil(B.find(base));T.not_nil(B.get(job.id).result)
end)
test('B21 completed child regeneration invalidates parent result hashes',function()
 local j=assert(prepared(context('子摘要hash夹具',{'第一章完整内容。','第二章完整内容。'})));assert(finish(j))
 local task=B.tasks(j)[1];local value=assert(S.cache(task,j.policy));value.summary='同一原文的重新提炼，内容确实发生变化。'
 T.is_true(S.cache(task,j.policy,value,{}));T.eq(B.plan(j).requests_remaining,1)
 local before=#requests;local r,e=finish(j);T.is_nil(e);T.eq(#requests,before+1);T.eq(r.status,'complete')
end)
test('B22 valid extraction survives failed cache write and is not charged twice',function()
 local j=assert(prepared(context('缓存保存失败夹具',{'已经付费得到的有效原文分析。'})))
 local original=S.cache;local block=true
 S.cache=function(task,policy,value,deps) if value and block then return nil,'disk full' end;return original(task,policy,value,deps) end
 B.run(j,nil,function() end);drain();table.remove(deliveries,1)(response(requests[#requests]));drain()
 T.eq(j.status,'failed');T.not_nil(j.pending);T.not_nil(B.get(j.id).pending)
 block=false;local before=#requests;local r,e=finish(B.get(j.id));S.cache=original
 T.is_nil(e);T.eq(r.status,'complete');T.eq(#requests,before+1);T.is_nil(r.pending)
end)
test('B23 final save failure preserves old result and pending replacement',function()
 local j=assert(prepared(context('最终保存失败夹具',{'完整正文与依据。'})));assert(finish(j))
 local old=j.result;local first=B.tasks(j)[1];local v=assert(S.cache(first,j.policy));v.summary='变更已有摘要用于重建上层';assert(S.cache(first,j.policy,v,{}))
 local original=S.save;local block=true
 S.save=function(value) if block and value.status=='complete' and value.result~=old then return nil,'injected final write' end;return original(value) end
 B.run(j,nil,function() end);drain();table.remove(deliveries,1)(response(requests[#requests]));drain()
 T.eq(j.result,old);T.not_nil(j.pending);T.eq(j.status,'failed');T.not_nil(B.get(j.id).result)
 block=false;local before=#requests;local r,e=finish(j);S.save=original;T.is_nil(e);T.eq(#requests,before);T.eq(r.status,'complete')
end)
test('B24 pure cache restoration does not require credentials or a network',function()
 local j=B.get(job.id);j.result=nil;j.status='paused';T.is_true(B.save(j))
 local old=package.loaded.ai.isConfigured;package.loaded.ai.isConfigured=function() return false end;connected=false
 local before=#requests;local r,e=finish(j);connected=true;package.loaded.ai.isConfigured=old
 T.is_nil(e);T.not_nil(r.result);T.eq(#requests,before)
end)
test('B25 pause write errors are returned to the caller',function()
 local j=assert(prepared(context('暂停保存失败夹具',{'正文完整。'})));local h=B.run(j,nil,function() end);drain()
 local old=S.save;S.save=function()return nil,'no space' end;local ok,err=h.cancel();S.save=old
 T.is_nil(ok);T.eq(err,'no space');T.eq(j.status,'paused');table.remove(deliveries,1)({});drain()
end)
test('B26 coverage includes actual missing titles and unconfirmed front matter',function()
 local j=assert(prepared(context('覆盖说明夹具',{'第一章文字。',false})))
 T.is_true(j.coverage_text:find('第2章',1,true));T.is_true(j.coverage_text:find('未确认',1,true));T.is_true(j.coverage_text:find('injected missing',1,true))
end)
test('B27 sparse model arrays never silently omit claims',function()
 local m=job.materials[1];local c=m.chunks[1];local raw=response{messages=P.extractionMessages(job,m,c,base.texts[1])}
 raw.claims[3]=M.copy(raw.claims[1]);T.is_nil(P.validateExtract(raw,m,c,base.texts[1],string.rep('b',32)))
 raw.claims[2]=M.copy(raw.claims[1]);raw.claims[1].evidence[3]=raw.claims[1].evidence[1]
 T.is_nil(P.validateExtract(raw,m,c,base.texts[1],string.rep('b',32)))
end)
test('B28 corrupted cached quote cannot enter a later synthesis',function()
 local j=assert(prepared(context('伪造引文缓存夹具',{'第一章真实原文。','第二章真实原文。'})));assert(finish(j))
 local task=B.tasks(j)[1];local value=assert(S.cache(task,j.policy));local eid=next(value.evidence)
 value.evidence[eid].quote='FAKE QUOTE NEVER IN SOURCE';assert(S.cache(task,j.policy,value,{}))
 T.eq(B.plan(j).requests_remaining,2);local before=#requests;local r,e=finish(j);T.is_nil(e);T.eq(r.status,'complete')
 for i=before+1,#requests do T.is_false(requests[i].messages[2].content:find('FAKE QUOTE',1,true)) end
 T.is_true(#requests>before)
 for _,ev in pairs(r.result.evidence) do T.is_false(ev.quote:find('FAKE QUOTE',1,true)) end
end)
test('B29 damaged coverage and missing manifest items are rejected safely',function()
 local bad=M.copy(job);bad.coverage={};T.is_false(S.valid(bad));T.is_false(B.plan(bad).ready)
 bad=M.copy(job);table.remove(bad.materials);T.is_false(S.valid(bad));T.is_false(B.plan(bad).ready)
 bad=M.copy(job);bad.pending={task_id=B.tasks(job)[1].id,kind='unknown',deps={},result=S.cache(B.tasks(job)[1],job.policy)}
 T.is_false(S.valid(bad))
end)
test('B30 cancelling from a progress callback sends no new request',function()
 local j=assert(prepared(context('进度回调暂停夹具',{'完整原文用于暂停测试。'})));local before=#requests
 local handle;handle=B.run(j,function() T.is_true(handle.cancel()) end,function()end);drain()
 T.eq(#requests,before);T.eq(j.status,'paused');T.eq(B.get(j.id).status,'paused')
 local loaded=0;local original=R.load;R.load=function(...) loaded=loaded+1;return original(...) end
 local prep;prep=B.prepare(context('准备阶段暂停夹具',{'不应读入。'}),function() error('cancelled preparation completed') end,function() prep.cancel() end);drain();R.load=original
 T.eq(loaded,0)
end)
test('B31 unreadable confirmed front matter blocks whole-book generation',function()
 local doc={getPageXPointer=function()return 'start' end,compareXPointers=function()return 1 end,getTextFromXPointers=function()error('injected read error') end}
 local c=context('读取前言失败夹具',{'第一章完整正文。'});c.chapter_mode=false;c.document=doc;c.ui={rolling=true,document=doc};c.toc[1].xpointer='toc1'
 local j,e=prepared(c);T.not_nil(j);T.not_nil(e);T.eq(j.status,'incomplete');T.eq(j.coverage.total,2);T.eq(#j.coverage.missing,1);T.is_false(B.plan(j).ready)
 local before=#requests;B.run(j,nil,function(_,err)T.not_nil(err)end);drain();T.eq(#requests,before)
end)
test('B32 final synthesis receives an ordered outline with source positions',function()
 local c=context('结构提纲夹具',{'引言提出全书主题。','第一节说明主要内容。','第二节提出应用。'})
 c.path='/private/not-for-model.epub';c.toc[1].depth=1;c.toc[2].depth=2;c.toc[2].volume='第一部分';c.toc[3].depth=2
 local j=assert(prepared(c));local before=#requests;assert(finish(j))
 local req=requests[#requests];T.is_true(#requests>before);local user=req.messages[2].content
 local start=assert(user:find('{',1,true));local data=require('json').decode(user:sub(start));T.eq(#data.outline,3)
 T.eq(data.outline[1].kind,'intro');T.eq(data.outline[2].title,c.toc[2].title);T.eq(data.outline[2].depth,2)
 T.eq(data.outline[2].volume,'第一部分');T.eq(data.outline[3].location,'目录第3项');T.eq(data.outline[3].order,3)
 T.is_false(user:find('/private/',1,true));T.is_true(req.messages[1].content:find('目录顺序本身不是因果关系',1,true))
end)
test('B33 a model change during progress does not dispatch to the new model',function()
 local j=assert(prepared(context('进度回调换模型夹具',{'不可发送到另一个模型。'})));local before=#requests
 B.run(j,function()cfg.ai_model='unexpected-model'end,function()end);drain();cfg.ai_model='deepseek-flash'
 T.eq(#requests,before);T.eq(j.status,'failed')
end)
test('B34 source chapters follow the original TOC despite shuffled model refs',function()
 local doc={getPageXPointer=function()return 'start' end,compareXPointers=function()return 1 end,getTextFromXPointers=function()return '目录前说明。' end}
 local c=context('章节排序夹具',{'引言内容。','第一章内容。','第二章内容。','结束语内容。'})
 c.chapter_mode=false;c.document=doc;c.ui={rolling=true,document=doc};c.toc[1].xpointer='toc1'
 c.toc[2].title='第1章';c.toc[3].title='第2章';c.toc[4].title='结束语'
 local j=assert(prepared(c));assert(finish(j));local ids={}
 for id,e in pairs(j.result.evidence) do ids[e.order]=id end
 local shuffled={ids[3],ids[4],ids[1],ids[2],ids[0]};local raw=M.copy(j.result)
 raw.framework[1].refs=shuffled;raw.conclusions[1].refs=shuffled
 local v=assert(P.validateMerge(raw,j.result.evidence,true));local expected='目录前材料（未编目）、引言、第1章、第2章、结束语'
 T.eq(v.framework[1].chapters,expected);T.eq(v.conclusions[1].chapters,expected)
 local first=B.tasks(j)[1];local cached=assert(S.cache(first,j.policy));local eid=next(cached.evidence)
 T.eq(cached.evidence[eid].order,0);cached.evidence[eid].order=4;assert(S.cache(first,j.policy,cached,{}))
 T.is_true(B.plan(j).requests_remaining>=2)
end)
R.load=originalLoad
print('BOOK CASES '..cases)
