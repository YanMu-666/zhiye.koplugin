-- Purely offline integration of the real book/reading controllers. Engine and
-- display boundaries are doubles; no book files, network or paid model calls.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local M=require('zhiye.model')
local shown,progress,toasts,events=nil,nil,{},{}
local function view(kind,o)
    o.kind=kind
    function o:show() shown=self;events[#events+1]=self end
    function o:close() self.closed=true end
    function o:setContent(c) for k,v in pairs(c) do self[k]=v end end
    return o
end
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) return view('text',o) end}
package.loaded['ui.themes.widgets.list']={new=function(_,o) return view('list',o) end}
package.loaded['ui.themes.widgets.input']={new=function(_,o) return view('input',o) end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) return {show=function() toasts[#toasts+1]=o.text end} end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o)
    progress=o;o.updates={}
    function o:showWhile(fn,...) return fn(...) end
    function o:close() self.closed=true end
    function o:update(text,done,total) self.updates[#self.updates+1]={text=text,done=done,total=total} end
    return o
end}
package.loaded['zhiye.tab_viewer']={new=function(_,o)
    o=view('tabs',o)
    function o:refreshContent() self.refreshes=(self.refreshes or 0)+1;self:setContent(self.content(self.selected)) end
    function o:selectView(id) self.selected=id;self:refreshContent() end
    o:refreshContent();return o
end}
local connected,configured=true,true
local ai_calls,ai_deliver=0,nil
package.loaded['ui/network/manager']={isConnected=function() return connected end}
package.loaded.ai={isConfigured=function() return configured end,jsonExtract=function(_,_,done)
    ai_calls=ai_calls+1;ai_deliver=done;return {cancel=function() end}
end}
local prepared,ran,cancelled,saved=0,0,0,0
local prepare_done,prepare_progress,run_done,run_progress
local records,found,save_error={}
local plan={ready=true,model='offline-model',materials_loaded=2,materials_total=2,requests_total=3,
    requests_done=0,requests_remaining=3,input_bytes=1024,output_tokens_per_request=6000,coverage_text='已识别材料 2/2'}
local Engine={}
function Engine.prepare(ctx,done,tick)
    prepared=prepared+1;prepare_done=done;prepare_progress=tick
    return {cancel=function() cancelled=cancelled+1 end}
end
function Engine.plan() return M.copy(plan) end
function Engine.run(job,tick,done)
    ran=ran+1;run_done=done;run_progress=tick
    return {cancel=function() cancelled=cancelled+1;job.status='paused';records[job.id]=M.copy(job);return true end}
end
function Engine.find() return found and M.copy(found) end
function Engine.save(job)
    saved=saved+1
    if save_error then return nil,save_error end
    records[job.id]=M.copy(job);return true
end
function Engine.list()
    local list={};for _,j in pairs(records) do list[#list+1]=M.copy(j) end
    table.sort(list,function(a,b) return a.id<b.id end);return list
end
function Engine.get(id) return records[id] and M.copy(records[id]) end
function Engine.export() return '/offline/book.md' end
package.loaded['zhiye.book']=Engine
local card_saved=0
package.loaded['zhiye.store']={list=function() return {},0 end,get=function() end,
    save=function() card_saved=card_saved+1;return true end,recordFailure=function() return true end}
local ctx={book='原创测试书',current=1,document={},toc={{title='第一章'},{title='第二章'}}}
package.loaded['zhiye.range']={context=function() return ctx end,key=function() return 'offline-book' end,
    title=function() return '第一章' end}
package.loaded['utils.text']={truncateUtf8=function(s) return s end}
local U=require('zhiye.book_ui');local Reader=require('zhiye.ui')
local cases=0
local function test(name,fn) fn();cases=cases+1;print('PASS '..name) end
local function has(s,x) T.is_true(s:find(x,1,true)~=nil) end
local function item(items,label)
    for _,v in ipairs(items or {}) do if v.text==label then return v end end
end
local function job(id)
    return {id=id or 'book-one',book='原创测试书',thought='',status='ready',materials={{},{}},coverage_text='已识别材料 2/2'}
end
local function result(j)
    j.result={overview='全书完整内容',thesis='整书主旨',framework={{title='第一部分',summary='完整框架说明',connection='并列补充',chapters='第一章'}},
        conclusions={{origin='作者主张',statement='具体结论',explanation='结论说明',chapters='第二章'}}}
    j.status='complete';return j
end
test('BU01 prepare checks materials without launching analysis',function()
    local before=ai_calls;local run_before=ran;U.prepare(ctx)
    T.eq(prepared,1);T.eq(ran,run_before);T.eq(ai_calls,before);T.eq(progress.title,'检查全书材料')
    prepare_progress{stage='prepare',message='读取第二份',index=2,total=2}
    T.eq(progress.updates[1].done,2);T.eq(progress.updates[1].total,2)
    prepare_done(job());T.is_true(progress.closed);T.eq(shown.title,'全书逻辑总结 · 分析计划')
    T.not_nil(item(shown.buttons,'开始分析'));T.eq(ran,run_before)
end)
test('BU02 unready plan has no start or resume action',function()
    plan.ready=false;plan.error='缺少一章'
    local p=U.plan(job(),ctx)
    T.is_nil(item(p.buttons,'开始分析'));T.is_nil(item(p.buttons,'继续分析'));has(p.text,'暂不发送 AI 请求');has(p.text,'缺少一章')
    T.not_nil(item(p.buttons,'重新检查材料'));plan.ready=true;plan.error=nil
end)
test('BU03 only explicit start invokes run with technical limits in secondary detail',function()
    local j=job();local p=U.plan(j,ctx);local before=ran
    has(p.text,'offline-model');has(p.text,'无需手动输入');has(p.text,'在途请求仍可能计费')
    T.is_nil(p.text:find('KiB',1,true));T.is_nil(p.text:find('tokens',1,true));T.is_nil(p.text:find('额外重试',1,true))
    item(p.buttons,'详细用量').callback();local detail=shown
    has(detail.text,'6000 tokens');has(detail.text,'可能额外重试');has(detail.text,'累计正文量')
    T.eq(ran,before);T.eq(ai_calls,0);item(detail.buttons,'返回计划').callback();T.is_true(detail.closed);T.is_nil(p.closed)
    T.eq(ran,before);item(p.buttons,'开始分析').callback();T.is_true(p.closed);T.eq(ran,before+1)
    run_progress{stage='chapter',message='第二章',completed=1,total=3}
    T.eq(progress.updates[1].text,'第二章');T.eq(progress.updates[1].done,1);T.eq(ai_calls,0)
end)
test('BU04 pause cancels engine and ignores late progress and result callbacks',function()
    local j=job('pause-job');U.run(j,ctx);local dialog=progress;local before=cancelled
    dialog.on_cancel();T.eq(cancelled,before+1);T.eq(j.status,'paused');has(toasts[#toasts],'在途请求仍可能计费')
    local seen=#events;run_progress{completed=3,total=3};run_done(result(M.copy(j)))
    T.eq(#dialog.updates,0);T.eq(#events,seen);T.is_nil(j.result);T.eq(records[j.id].status,'paused')
end)
test('BU05 cancelled preparation ignores its late result',function()
    U.prepare(ctx);local dialog=progress;local before=cancelled;dialog.on_cancel();T.eq(cancelled,before+1)
    local seen=#events;prepare_progress{index=1,total=2};prepare_done(job())
    T.eq(#events,seen);T.eq(#dialog.updates,0)
end)
test('BU06 engine failure preserves job and offers resume',function()
    local j=job('failed-job');j.thought='保留个人判断';j.status='failed';records[j.id]=M.copy(j)
    plan.requests_done=1;plan.requests_remaining=2
    U.run(j,ctx);local dialog=progress;run_done(nil,'离线模拟失败')
    T.is_true(dialog.closed);T.eq(shown.title,'全书逻辑总结 · 分析计划');has(shown.text,'离线模拟失败')
    T.not_nil(item(shown.buttons,'继续分析'));T.eq(j.thought,'保留个人判断');T.eq(records[j.id].thought,j.thought)
    plan.requests_done=0;plan.requests_remaining=3
end)
test('BU07 network or unconfigured provider cannot start engine',function()
    local before=ran;connected=false;U.run(job(),ctx);T.eq(ran,before);connected=true
    configured=false;U.run(job(),ctx);T.eq(ran,before);configured=true
end)
test('BU08 completion opens all three views without chapter or evidence controls',function()
    local j=job('done-job');U.run(j,ctx);run_done(result(j))
    local p=shown;T.eq(p.kind,'tabs');T.eq(p.selected,'overview');T.eq(#p.views,3)
    T.eq(p.views[1].text,'全书内容');T.eq(p.views[2].text,'叙述框架');T.eq(p.views[3].text,'重点结论')
    has(p.text,'全书完整内容');p:selectView('framework');has(p.text,'完整框架说明')
    p:selectView('conclusions');has(p.text,'具体结论')
    for _,id in ipairs({'overview','framework','conclusions'}) do
        local content=p.content(id);T.is_nil(content.html:find('<a ',1,true));T.is_nil(content.html:find('展开',1,true));T.is_nil(content.text:find('核对',1,true))
    end
end)
test('BU09 personal book judgment is draft until explicit save and remains on its tab',function()
    local j=result(job('judgment-job'));local p=U.result(j,ctx);p:selectView('conclusions')
    local before=saved;item(p.buttons,'我的判断').callback();T.eq(shown.title,'我的全书判断')
    shown.callback('只属于这本书的判断');T.eq(j.thought,'只属于这本书的判断');T.eq(saved,before);T.eq(p.selected,'conclusions');has(p.text,j.thought)
    item(p.buttons,'保存').callback();T.eq(saved,before+1);T.eq(records[j.id].thought,j.thought);T.is_true(records[j.id].user_saved);T.eq(card_saved,0)
end)
test('BU10 library retrieves paused tasks and completed summaries by ID',function()
    records={};local paused=job('a');paused.status='paused';records.a=paused
    local done=result(job('b'));done.user_saved=true;records.b=done
    local p=U.library();T.eq(#p.items,2);T.eq(p.items[1].mandatory,'已暂停');T.eq(p.items[2].mandatory,'已保存')
    plan.requests_done=1;plan.requests_remaining=2;p.items[1].callback();T.not_nil(item(shown.buttons,'继续分析'))
    p.items[2].callback();T.eq(shown.kind,'tabs');has(shown.text,'全书完整内容')
    plan.requests_done=0;plan.requests_remaining=3
end)
test('BU11 existing job opens without rechecking or launching AI',function()
    local before=prepared;local run_before=ran
    found=result(job());U.open(ctx);T.eq(shown.kind,'tabs');T.eq(prepared,before);T.eq(ran,run_before)
    found=job();U.open(ctx);T.eq(shown.title,'全书逻辑总结 · 分析计划');T.eq(prepared,before);found=nil
end)
test('BU12 reader tools remove redundant range viewer and expose book entry',function()
    local p=Reader.readerHome{document=ctx.document}
    T.is_nil(item(p.items,'查看分析范围'));T.not_nil(item(p.items,'分析范围'));T.not_nil(item(p.items,'概念总结'));T.not_nil(item(p.items,'逻辑图'))
    local before=prepared;item(p.items,'全书逻辑总结').callback();T.eq(prepared,before+1)
    Reader.library();local entry=item(shown.items,'全书总结与未完成任务');T.not_nil(entry);entry.callback();T.eq(shown.title,'知页 · 全书总结与任务')
end)
test('BU13 reading tabs integrate generation notes and compact actions',function()
    local c={id=string.rep('a',32),version=1,book='阅读卡',chapter='第一章',quote='完整原创材料',thought='',stance='未表态',reason=''}
    local p=Reader.openCard(c);T.eq(p.kind,'tabs');T.eq(#p.views,2);T.eq(p.selected,'author');T.eq(ai_calls,0)
    item(p.buttons,'理解选段').callback();T.eq(ai_calls,1)
    ai_deliver({claim='作者完整内容',reason='1. 观察。\n2. 并列说明。',transfer='AI独有推广',question='自查'})
    T.eq(#p.buttons,3);T.eq(p.buttons[1].text,'写想法');T.is_nil(item(p.buttons,'我的立场'));has(p.text,'作者完整内容')
    p:selectView('transfer');has(p.text,'AI独有推广');T.is_nil(p.text:find('作者完整内容',1,true))
    item(p.buttons,'写想法').callback();shown.callback('只属于章节的想法');T.eq(c.thought,'只属于章节的想法');T.eq(p.selected,'transfer');has(p.text,c.thought)
    T.eq(records.b.thought,'');item(p.buttons,'保存').callback();T.eq(card_saved,1)
    item(p.buttons,'更多').callback();T.not_nil(item(shown.items,'我的立场'));T.eq(ai_calls,1)
end)
test('BU14 failed explicit save keeps draft without claiming it is saved',function()
    local j=result(job('disk-failure'));local p=U.result(j,ctx);save_error='磁盘写入失败'
    item(p.buttons,'保存').callback();T.eq(shown.title,'保存未完成');has(shown.text,'磁盘写入失败');T.is_nil(records[j.id]);T.is_nil(j.user_saved)
    save_error=nil
end)
test('BU15 preparation and run exceptions close progress and leave a recoverable message',function()
    local original=Engine.prepare;Engine.prepare=function() error('private-path-do-not-display') end
    U.prepare(ctx);T.is_true(progress.closed);T.eq(shown.title,'材料检查未完成');T.is_nil(shown.text:find('private-path',1,true));Engine.prepare=original
    original=Engine.run;Engine.run=function() error('private-path-do-not-display') end
    U.run(job(),ctx);T.is_true(progress.closed);T.eq(shown.title,'分析未完成');has(shown.text,'任务列表继续');T.is_nil(shown.text:find('private-path',1,true));Engine.run=original
end)
test('BU16 missing stored task does not delete list data or start another job',function()
    records={a=job('a')};local p=U.library();records.a=nil;local before=prepared
    p.items[1].callback();T.eq(shown.title,'无法读取此任务');has(shown.text,'原文件未删除');T.eq(prepared,before)
end)
test('BU17 failed save preserves a previously saved flag and edited draft',function()
    local j=result(job('saved-before'));j.user_saved=true;j.thought='新编辑仍未落盘'
    local p=U.result(j,ctx);save_error='磁盘失败';item(p.buttons,'保存').callback()
    T.is_true(j.user_saved);T.eq(j.thought,'新编辑仍未落盘');T.is_nil(records[j.id]);save_error=nil
end)
test('BU18 pause persistence failure stays visible while late results remain ignored',function()
    local original=Engine.run;local finish
    Engine.run=function(j,_,done)
        finish=done
        return {cancel=function()
            j.status='paused';done(j,'暂停进度保存失败：只读磁盘')
            return nil,'只读磁盘'
        end}
    end
    local j=job('pause-save-error');j.thought='暂停时仍保留的判断'
    U.run(j,ctx);progress.on_cancel();has(shown.text,'只读磁盘');T.eq(j.thought,'暂停时仍保留的判断')
    local error_page=shown;finish(result(M.copy(j)));T.eq(shown,error_page);T.is_nil(j.result)
    Engine.run=original
end)
test('BU19 completed cache without job result can be restored while offline',function()
    local j=job('cached-final');j.status='failed'
    plan.requests_done=3;plan.requests_remaining=0
    local p=U.plan(j,ctx);local restore=item(p.buttons,'恢复总结');T.not_nil(restore)
    local before=ran;local ai_before=ai_calls;connected=false;configured=false
    restore.callback();T.eq(ran,before+1);T.eq(ai_calls,ai_before)
    run_done(result(j));T.eq(shown.kind,'tabs');has(shown.text,'全书完整内容')
    connected=true;configured=true;plan.requests_done=0;plan.requests_remaining=3
end)
test('BU20 pause error can retry persistence without analysis or losing the error controls',function()
    local original=Engine.run
    Engine.run=function(j) return {cancel=function() j.status='paused';return nil,'首次保存失败' end} end
    local j=job('pause-save-retry');j.thought='内存判断不可丢失'
    U.run(j,ctx);progress.on_cancel();local p=shown
    T.not_nil(item(p.buttons,'重试保存'));T.not_nil(item(p.buttons,'查看当前任务'))
    local before_run,before_ai=ran,ai_calls
    save_error='再次写入失败';item(p.buttons,'重试保存').callback()
    T.eq(shown,p);has(p.text,'再次写入失败');T.is_nil(records[j.id]);T.not_nil(item(p.buttons,'重试保存'))
    save_error=nil;item(p.buttons,'重试保存').callback()
    T.is_true(p.closed);T.eq(shown.title,'全书逻辑总结 · 分析计划')
    T.eq(records[j.id].thought,'内存判断不可丢失');T.eq(records[j.id].status,'paused');T.is_nil(records[j.id].user_saved)
    T.eq(ran,before_run);T.eq(ai_calls,before_ai);Engine.run=original
end)
test('BU21 legacy cumulative bytes are explained accurately only in details',function()
    local previous=plan;plan=M.copy(previous);plan.input_bytes=494387
    local p=U.plan(job(),ctx);T.is_nil(p.text:find('原文输入量',1,true));T.is_nil(p.text:find('482',1,true))
    item(p.buttons,'详细用量').callback();has(shown.text,'482.8 KiB');has(shown.text,'所有已取得章节文字的合计')
    has(shown.text,'不是每次请求的输入量');has(shown.text,'无需手动输入');has(shown.text,'不是 token 数或账单')
    local detail=shown;local before=prepared;item(detail.buttons,'重新检查材料').callback()
    T.is_true(detail.closed);T.is_true(p.closed);T.eq(prepared,before+1);plan=previous
end)
test('BU22 overview plan shows one synthesis and explicit sampling scope without technical clutter',function()
    local previous=plan;plan=M.copy(previous)
    plan.mode='overview';plan.requests_total=1;plan.requests_done=0;plan.requests_remaining=1
    plan.outline_entries=73;plan.chapters_total=30;plan.input_bytes=42000;plan.selected_bytes=42000;plan.source_bytes=494387
    plan.request_bytes=48000;plan.intro_complete=false;plan.sampling_note='引言未确认完整，正文只取各章首尾。'
    local p=U.plan(job(),ctx)
    for _,text in ipairs({'目录 73 项','30 章','综合请求：预计 1 次','已缓存 0 次 · 待做 1 次','无需手动输入','未阅读全文','可能遗漏论证'}) do has(p.text,text) end
    for _,text in ipairs({'KiB','tokens','UTF-8','价格','逐章提炼后综合'}) do T.is_nil(p.text:find(text,1,true)) end
    T.eq(#p.buttons,3);T.not_nil(item(p.buttons,'开始分析'));local before_run,before_ai=ran,ai_calls
    item(p.buttons,'详细用量').callback()
    has(shown.text,'本次所选片段累计文字量：约 41.0 KiB');has(shown.text,'原书已取得的累计正文量：约 482.8 KiB')
    has(shown.text,'含目录与分析指令');has(shown.text,'引言未确认完整纳入');has(shown.text,plan.sampling_note)
    T.eq(ran,before_run);T.eq(ai_calls,before_ai);plan=previous
end)
test('BU23 old full job upgrades to a new overview plan without AI or destructive writes',function()
    local previous=plan;plan=M.copy(previous);plan.ready=false;plan.upgrade_available=true;plan.error='此前全文任务保留。'
    plan.requests_total=65;plan.requests_done=6;plan.requests_remaining=59
    local old=job('legacy-full');old.thought='原有判断';records[old.id]=M.copy(old)
    local upgraded=0;Engine.upgrade=function(value,context)
        T.eq(value,old);T.eq(context,ctx);upgraded=upgraded+1
        local new=job('overview-new');new.mode='overview'
        plan=M.copy(previous);plan.mode='overview';plan.requests_total=1;plan.requests_done=0;plan.requests_remaining=1
        return new
    end
    local p=U.plan(old,ctx);local before_run,before_ai=ran,ai_calls
    T.not_nil(item(p.buttons,'改用片段概览'));T.is_nil(item(p.buttons,'继续分析'));T.is_nil(item(p.buttons,'开始分析'))
    has(p.text,'原任务和已有缓存保留');T.is_nil(p.text:find('65',1,true))
    item(p.buttons,'改用片段概览').callback();T.eq(upgraded,1);T.is_true(p.closed)
    has(shown.text,'综合请求：预计 1 次');T.not_nil(item(shown.buttons,'开始分析'));T.eq(ran,before_run);T.eq(ai_calls,before_ai)
    T.eq(old.id,'legacy-full');T.eq(old.thought,'原有判断');T.is_nil(old.mode);T.eq(records[old.id].thought,'原有判断')
    Engine.upgrade=nil;plan=previous
end)
test('BU24 failed upgrade preserves old plan and an over-budget overview cannot start',function()
    local previous=plan;plan=M.copy(previous);plan.ready=false;plan.upgrade_available=true
    Engine.upgrade=function() return nil,'材料快照缺失' end
    local p=U.plan(job(),ctx);local before_run,before_ai=ran,ai_calls
    item(p.buttons,'改用片段概览').callback();T.eq(shown.title,'未能转换任务');has(shown.text,'材料快照缺失');T.is_nil(p.closed)
    plan=M.copy(previous);plan.mode='overview';plan.ready=false;plan.error='片段与目录超过单次请求预算，请缩小范围。'
    p=U.plan(job(),ctx);T.is_nil(item(p.buttons,'开始分析'));T.is_nil(item(p.buttons,'继续分析'));has(p.text,'超过单次请求预算')
    T.not_nil(item(p.buttons,'详细用量'));T.eq(ran,before_run);T.eq(ai_calls,before_ai)
    Engine.upgrade=nil;plan=previous
end)
test('BU25 complete author preview opens offline and leaves current reading tab intact',function()
    local c={id=string.rep('b',32),book='旧阅读卡',chapter='范围',scope='range',quote='原文',thought='我的理解',stance='未表态',
        ai={claim=string.rep('原有长说明必须保留。',80)..'原有末尾',reason='原有论证',transfer='独立推广',question='问题'}}
    local original=M.copy(c);local before_ai,before_save=ai_calls,card_saved
    local p=Reader.openCard(c);has(p.text,'开头预览');p:selectView('transfer')
    item(p.buttons,'更多').callback();T.not_nil(item(shown.items,'查看范围'));local full=item(shown.items,'完整作者说明');T.not_nil(full)
    full.callback();T.eq(shown.title,'完整作者说明');T.eq(shown.text,c.ai.claim);has(shown.html,'原有末尾')
    shown:close();T.eq(p.selected,'transfer');has(p.text,'独立推广');T.is_nil(p.closed)
    T.eq(c.ai.claim,original.ai.claim);T.eq(c.thought,original.thought);T.eq(ai_calls,before_ai);T.eq(card_saved,before_save)
    c.ai.claim='较短说明';Reader.more(c,function() end);T.is_nil(item(shown.items,'完整作者说明'));T.not_nil(item(shown.items,'查看范围'))
end)
print('BOOK UI CASES '..cases)
