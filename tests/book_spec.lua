local T=require('support.assert')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'));package.path=plugin..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local M=require('zhiye.model');local R=require('zhiye.range');local B=require('zhiye.book');local P=require('zhiye.book_model');local S=require('zhiye.book_store')
local hash=require('ffi/sha2').md5
local temp=os.tmpname();os.remove(temp)
S.root=function()return require('support.config').dir()..'/zhiye-overview-'..temp:match('[^/]+$')end
local queue={};package.loaded['ui/uimanager']={nextTick=function(_,fn)queue[#queue+1]=fn end}
local function drain()local n=0;while #queue>0 do local f=table.remove(queue,1);f();n=n+1;assert(n<20000)end end
local cfg={ai_model='deepseek-flash',ai_endpoint='https://api.deepseek.com/v1',ai_api_key='NEVER_SAVE_KEY'}
package.loaded['utils.settings']={get=function()return cfg end}
local connected,configured=true,true
package.loaded['ui/network/manager']={isConnected=function()return connected end}
local requests,deliveries,cancels={}, {},0
package.loaded.ai={isConfigured=function()return configured end,jsonExtract=function(messages,opts,cb)
 requests[#requests+1]={messages=messages,options=opts};deliveries[#deliveries+1]=cb;return {cancel=function()cancels=cancels+1 end}
end}
local function context(name,source,titles,depths)
 local toc={};for i in ipairs(source)do toc[i]={idx=i,uid='chapter-'..i,title=titles and titles[i] or (i==1 and '引言' or '第'..(i-1)..'章'),depth=depths and depths[i] or 1}end
 local doc={};local c={book=name,stable_id=name,source_id='synthetic',chapter_mode=true,toc=toc,current=1,document=doc,ui={document=doc},texts=source};R.buildNodes(c);return c
end
local originalLoad=R.load
R.load=function(c,first,last,cb) T.eq(first,last);if c.texts[first]==false then cb(nil,'injected missing')else cb({sections={{text=c.texts[first]}},has_images=c.images})end;return {cancel=function()end}end
local function prepared(c)local j,e;B.prepare(c,function(a,b)j,e=a,b end);drain();return j,e end
local function response(req)
 local s=req.messages[2].content;local start=assert(s:find('{',1,true));local d=require('json').decode(s:sub(start));local refs={}
 for _,v in ipairs(d.samples)do for _,p in ipairs(v.parts)do refs[#refs+1]=p.id end end
 while #refs>18 do table.remove(refs)end
 return {overview='根据引言和首尾片段组织全书内容。',thesis='片段支持的主旨归纳。',overview_refs=refs,thesis_refs=refs,
  framework={{title='解释与应用',summary='已读片段如何展开。',connection='先解释，再讨论应用。',refs=refs}},
  conclusions={{origin='AI归纳',statement='仅依据所给片段的结论。',explanation='未确认章节中间是否有其他限定。',refs=refs}}}
end
local function finish(j)local result,err;B.run(j,nil,function(a,b)result,err=a,b end);drain();while #deliveries>0 do table.remove(deliveries,1)(response(requests[#requests]));drain()end;return result,err end
local function read(path)local f=assert(io.open(path));local s=f:read('*a');f:close();return s end
local cases=0;local function test(name,fn)fn();cases=cases+1;print('PASS '..name)end
local base=context('片段概览基础夹具',{'引言讨论全书主题。',string.rep('开头讨论。',100)..'MIDDLE_MUST_NOT_SEND'..string.rep('结尾限定。',100)})
local job
test('O01 preparation reads boundary snapshots but sends no AI request',function()
 job=assert(prepared(base));T.eq(job.mode,'overview');T.eq(#requests,0);T.eq(#job.materials,2);T.eq(job.selection.chapters_total,1)
 T.eq(S.source(job.materials[2].source_hash),base.texts[2]);T.is_true(job.selection.intro_complete);T.is_true(S.valid(job))
end)
test('O02 plan is exactly one request and distinguishes sent versus source bytes',function()
 local p=B.plan(job);T.is_true(p.ready);T.eq(p.requests_total,1);T.eq(p.requests_remaining,1);T.eq(p.extract_requests_total,0)
 T.eq(p.source_bytes,job.bytes);T.is_true(p.selected_bytes<p.source_bytes);T.is_true(p.request_bytes<=65536);T.eq(p.mode,'overview')
end)
test('O03 single request includes complete outline and excludes middle text and secrets',function()
 local r,e=finish(job);T.is_nil(e);T.eq(r.status,'complete');T.eq(#requests,1);T.is_nil(requests[1].options.model)
 T.eq(requests[1].options.max_tokens,P.overview_output_tokens);T.is_false(requests[1].messages[2].content:find('MIDDLE_MUST_NOT_SEND',1,true))
 T.is_false(requests[1].messages[2].content:find('source_hash',1,true));T.is_false(requests[1].messages[2].content:find('NEVER_SAVE_KEY',1,true))
 T.is_true(job.result.coverage_note:find('未阅读',1,true) or job.result.coverage_note:find('未阅读全文',1,true))
 for _,ev in pairs(r.result.evidence)do T.is_true(ev.sampled);T.is_true(S.source(ev.source_hash):find(ev.quote,1,true))end
end)
test('O04 stored result recovery requires neither network nor credentials',function()
 local j=assert(prepared(base));configured=false;connected=false;local before=#requests
 local r,e=finish(j);configured=true;connected=true;T.is_nil(e);T.eq(#requests,before);T.eq(r.status,'complete')
end)
test('O05 notes and original result survive reopening and export states sampling',function()
 job.thought='我的想法';job.stance='部分认同';job.reason='个人理由';job.user_saved=true;assert(B.save(job))
 local j=assert(prepared(base));T.eq(j.thought,'我的想法');T.eq(j.reason,'个人理由');T.is_true(j.user_saved)
 local path=assert(B.export(j));local s=read(path);T.is_true(s:find('关键片段概览，未阅读全文',1,true));T.is_true(s:find('我的想法',1,true))
end)
test('O06 source changes and model changes create separate immutable jobs',function()
 local c=M.copy(base);c.texts[2]=c.texts[2]..'追加结尾';local j=assert(prepared(c));T.is_false(j.id==job.id)
 cfg.ai_model='custom-model';local k=assert(prepared(base));T.is_false(k.id==job.id);T.is_false(B.plan(job).ready);cfg.ai_model='deepseek-flash'
 T.not_nil(B.get(job.id).result);T.eq(B.get(job.id).thought,'我的想法')
end)
test('O07 true chapters own their short lead and nested section body',function()
 local c=context('层级章节夹具',{'第一部分 原理','第1章 起点',string.rep('首段正文甲。',200)..'MIDDLE_HIDDEN'..string.rep('末段正文乙。',200),'第2章 下一章','第二章正文。'},
  {'第一部分 原理','第1章 起点','第一节 深入','第2章 下一章','第二节 内容'},{1,2,3,2,3})
 local j=assert(prepared(c));T.eq(j.selection.chapters_total,2);T.eq(#j.selection.samples,2)
 local a=j.selection.samples[1];T.eq(a.title,'第1章 起点');T.eq(a.parts[1].material,j.materials[3].id);T.eq(a.parts[#a.parts].material,j.materials[3].id)
 local wire=P.overviewMessages(j,j.selection.samples);T.is_false(wire[2].content:find('MIDDLE_HIDDEN',1,true));T.eq(#j.outline,5)
end)
test('O08 structural-only headings never become evidence and exclusions are listed',function()
 local c=context('结构与附属材料夹具',{'版权文字。','赞誉内容。','第一部分','真正正文。'}, {'版权信息','本书赞誉','第一部分','第1章'},{1,1,1,2})
 local j=assert(prepared(c));T.eq(#j.selection.samples,1);T.is_true(j.selection.sampling_note:find('版权信息',1,true));T.is_true(j.selection.sampling_note:find('本书赞誉',1,true))
 local msg,ev=P.overviewMessages(j,j.selection.samples);T.is_false(msg[2].content:find('版权文字',1,true))
 for _,e in pairs(ev)do T.is_false(e.material==j.materials[3].id)end
end)
test('O09 all visible anchors remain in ordered outline',function()
 local c=context('锚点目录夹具',{'引言。','正文。'});c.toc[2].anchors={{title='章内甲',depth=2},{title='章内乙',depth=3}};R.buildNodes(c)
 local j=assert(prepared(c));T.eq(#j.outline,4);T.eq(j.outline[3].title,'章内甲');T.eq(j.outline[4].title,'章内乙');T.is_true(j.outline_complete)
end)
test('O10 oversized introduction is explicitly sampled within the exact wire budget',function()
 local c=context('长引言夹具',{string.rep('引言首中尾。',20000),string.rep('正文。',1000)})
 local j=assert(prepared(c));T.is_false(j.selection.intro_complete);T.is_true(j.selection.request_bytes<=65536)
 T.is_true(j.selection.sampling_note:find('引言超过输入预算',1,true));T.eq(B.plan(j).request_bytes,P.overviewBytes(j,j.selection.samples))
end)
test('O11 UTF8 edge sampling preserves exact source spans without overlap',function()
 local c=context('多字节夹具',{'引言。',string.rep('甲𠮷乙。',400)})
 local j=assert(prepared(c));for _,sample in ipairs(j.selection.samples)do for _,p in ipairs(sample.parts)do
  T.eq(#p.text,p.last-p.first+1);T.eq(S.source(p.source_hash):sub(p.first,p.last),p.text);T.is_false(p.text:byte(1)>=128 and p.text:byte(1)<192)
 end end
end)
test('O12 missing required material blocks any generation',function()
 local j,e=prepared(context('缺尾夹具',{'引言。',false}));T.not_nil(j);T.not_nil(e);T.eq(j.status,'incomplete');T.is_false(B.plan(j).ready)
 local before=#requests;B.run(j,nil,function(_,err)T.not_nil(err)end);drain();T.eq(#requests,before)
end)
test('O13 changed source snapshot or selected middle substitution blocks a request',function()
 local j=assert(prepared(context('来源损坏夹具',{'引言。','正文。'})));local before=#requests
 assert(S.source(j.materials[2].source_hash,'corrupted'));T.is_false(B.plan(j).ready)
 B.run(j,nil,function(_,e)T.not_nil(e)end);drain();T.eq(#requests,before)
 local k=assert(prepared(context('片段篡改夹具',{'引言。','真实正文。'})));k.selection.samples[2].parts[1].text='伪造正文。'
 T.is_false(B.plan(k).ready)
end)
test('O14 cancelling in progress dispatches nothing and persists pause',function()
 local j=assert(prepared(context('回调暂停夹具',{'引言。','正文。'})));local before=#requests;local h
 h=B.run(j,function()T.is_true(h.cancel())end,function()end);drain();T.eq(#requests,before);T.eq(B.get(j.id).status,'paused')
end)
test('O15 cancellation ignores a late response and allows a fresh attempt',function()
 local j=assert(prepared(context('迟到结果夹具',{'引言。','正文。'})));local h=B.run(j,nil,function()end);drain();local late=table.remove(deliveries,1)
 T.is_true(h.cancel());late(response(requests[#requests]));drain();T.eq(j.status,'paused');T.is_nil(j.result)
 local r,e=finish(j);T.is_nil(e);T.eq(r.status,'complete');T.is_true(cancels>0)
end)
test('O16 a model change inside progress cannot send to another model',function()
 local j=assert(prepared(context('回调换模型夹具',{'引言。','正文。'})));local before=#requests
 B.run(j,function()cfg.ai_model='other'end,function()end);drain();cfg.ai_model='deepseek-flash';T.eq(#requests,before);T.eq(j.status,'failed')
end)
test('O17 malformed or chapter-only references fail without adopting content',function()
 local j=assert(prepared(context('无效引用夹具',{'引言。','正文。'})));B.run(j,nil,function()end);drain();local r=response(requests[#requests]);r.overview_refs={'c1'}
 table.remove(deliveries,1)(r);drain();T.eq(j.status,'failed');T.is_nil(j.result)
end)
test('O18 cache write failure retains the paid result for zero-request retry',function()
 local j=assert(prepared(context('缓存写失败夹具',{'引言。','正文。'})));local original=S.cache;local block=true
 S.cache=function(task,policy,value,deps)if value and block then return nil,'disk full'end;return original(task,policy,value,deps)end
 B.run(j,nil,function()end);drain();table.remove(deliveries,1)(response(requests[#requests]));drain();T.not_nil(j.pending);T.not_nil(B.get(j.id).pending)
 block=false;local before=#requests;local r,e=finish(B.get(j.id));S.cache=original;T.is_nil(e);T.eq(#requests,before);T.eq(r.status,'complete')
end)
test('O19 final job write failure does not overwrite an old displayed result',function()
 local j=assert(prepared(context('最终写失败夹具',{'引言。','正文。'})));local original=S.save;local block=true
 S.save=function(v)if block and v.status=='complete'then return nil,'final save failure'end;return original(v)end
 B.run(j,nil,function()end);drain();table.remove(deliveries,1)(response(requests[#requests]));drain();T.is_nil(j.result);T.not_nil(j.pending)
 block=false;local before=#requests;local r,e=finish(j);S.save=original;T.is_nil(e);T.eq(#requests,before);T.not_nil(r.result)
end)
test('O20 legacy full tasks remain byte-identical and upgrade never starts AI',function()
 local c=context('旧任务升级夹具',{'引言。','正文。'});local old=assert(prepared(c));old=M.copy(old);old.mode=nil;old.selection=nil;old.outline=nil
 old.policy=hash('legacy-full-policy');old.id=hash('legacy-full-job');old.status='failed';old.result=nil;old.thought='旧想法';assert(S.save(old))
 local path=S.root()..'/jobs/'..old.id..'.json';local before_file=read(path);local before=#requests
 T.is_true(B.plan(old).upgrade_available);T.is_false(B.plan(old).ready)
 local new=assert(B.upgrade(old,c));T.eq(new.mode,'overview');T.is_false(new.id==old.id);T.eq(new.thought,'旧想法');T.eq(#requests,before);T.eq(read(path),before_file)
 T.eq(B.plan(new).requests_remaining,1);T.is_true(new.outline_complete)
end)
test('O21 legacy jobs without a current complete directory cannot be upgraded',function()
 local old=M.copy(job);old.mode=nil;old.selection=nil;old.policy=hash('old2');old.id=hash('old2job');old.result=nil;old.status='failed';assert(S.save(old))
 local j,e=B.upgrade(old);T.is_nil(j);T.is_true(e:find('完整',1,true));T.not_nil(B.get(old.id))
end)
test('O22 corrupt overview manifests reject safely before planning',function()
 local bad=M.copy(job);bad.selection={};T.is_false(S.valid(bad));T.is_false(B.plan(bad).ready)
 bad=M.copy(job);bad.selection.samples[1].parts[1].last=0;T.is_false(S.valid(bad))
 bad=M.copy(job);bad.selection.samples[3]=M.copy(bad.selection.samples[1]);bad.selection.samples[2]=nil;T.is_false(S.valid(bad))
end)
test('O23 overview cannot send hidden personal notes or stored credentials',function()
 local s=read(S.root()..'/jobs/'..job.id..'.json');T.is_false(s:find('NEVER_SAVE_KEY',1,true));T.is_false(s:find('ai_api_key',1,true))
 local m=P.overviewMessages(job,job.selection.samples);T.is_false(m[2].content:find('我的想法',1,true));T.is_false(m[2].content:find('个人理由',1,true))
end)
test('O24 incomplete local front matter is reported rather than claimed read',function()
 local doc={getPageXPointer=function()return 'start'end,compareXPointers=function()return 1 end,getTextFromXPointers=function()error('read error')end}
 local c=context('前言边界错误夹具',{'引言。','正文。'});c.chapter_mode=false;c.document=doc;c.ui={rolling=true,document=doc};c.toc[1].xpointer='toc1'
 local j,e=prepared(c);T.not_nil(e);T.eq(j.status,'incomplete');T.is_false(B.plan(j).ready)
end)
test('O25 pause save failures are returned to the caller',function()
 local j=assert(prepared(context('暂停写失败夹具',{'引言。','正文。'})));local h=B.run(j,nil,function()end);drain()
 local original=S.save;S.save=function()return nil,'no space'end;local ok,e=h.cancel();S.save=original
 T.is_nil(ok);T.eq(e,'no space');table.remove(deliveries,1)({});drain()
end)
test('O26 preparation cancellation does not continue reading',function()
 local count=0;local old=R.load;R.load=function(...)count=count+1;return old(...)end
 local h;h=B.prepare(context('准备暂停夹具',{'引言。','正文。'}),function()error('cancel completed')end,function()h.cancel()end);drain();R.load=old;T.eq(count,0)
end)
test('O27 library and find retain old and new jobs independently',function()
 local items,damaged=B.list('旧任务升级夹具');T.eq(damaged,0);T.is_true(#items>=2);T.not_nil(B.find(base));T.not_nil(B.get(job.id).result)
end)
test('O28 a result from different chapter selections cannot bypass dependency checks',function()
 local a=assert(prepared(context('跨任务结果夹具',{'相同引言。','第一种章尾。'})));assert(finish(a))
 local b=assert(prepared(context('跨任务结果夹具',{'相同引言。','改变后的章尾。'})));b.result=M.copy(a.result);b.result_deps=M.copy(a.result_deps)
 T.eq(B.plan(b).requests_remaining,1)
end)
test('O29 replacing a valid edge by real middle text invalidates the frozen manifest',function()
 local j=assert(prepared(context('中段替换夹具',{'引言。',string.rep('首段。',300)..string.rep('中段。',300)..string.rep('尾段。',300)})))
 local p=j.selection.samples[2].parts[1];local source=S.source(p.source_hash);p.first=3001;p.last=p.first+#p.text-1;p.text=source:sub(p.first,p.last)
 T.is_true(S.valid(j));T.is_false(B.plan(j).ready)
end)
test('O30 changed current chapter boundaries cannot be mixed with an old snapshot',function()
 local c=context('目录更新夹具',{'引言。','正文。'});local old=assert(prepared(c));old.mode=nil;old.policy=hash('old-chapter-layout');old.id=hash('old-chapter-job');old.result=nil;assert(S.save(old))
 c.toc[2].title='新目录标题';R.buildNodes(c);local j,e=B.upgrade(old,c);T.is_nil(j);T.not_nil(e)
end)
R.load=originalLoad
print('BOOK OVERVIEW CASES '..cases)
