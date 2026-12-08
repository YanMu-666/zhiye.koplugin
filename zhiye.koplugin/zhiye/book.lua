-- Sequential, resumable full-book jobs. No request is sent during prepare/plan.
local M=require('zhiye.model')
local R=require('zhiye.range')
local P=require('zhiye.book_model')
local S=require('zhiye.book_store')
local B={max_bytes=64*1024*1024,max_materials=2049}
local active={}
local function hash(s) return require('ffi/sha2').md5(s) end
local function defer(fn) require('ui/uimanager'):nextTick(fn) end
local function signature()
    local c=require('utils.settings').get('ai') or {}
    local model=M.trim(c.ai_model)
    local policy=hash(table.concat({P.version,'boundary-v1',tostring(P.chunk_bytes),tostring(P.fanout),tostring(P.output_tokens),
        M.trim(c.ai_endpoint),model,tostring(c.ai_temperature or 0.2),tostring(c.ai_provider or 'auto'),tostring(c.ai_language or 'auto')},'\31'))
    return policy,model
end
B.signature=signature
local function bookKey(ctx) return hash(R.key(ctx)) end
local function notify(cb,v) if cb then cb(v) end end
local function cover(job)
    local c=job.coverage
    local suffix=job.status=='complete' and ' · 已完成材料提炼与全书综合' or ''
    job.coverage_text='已识别材料 '..c.loaded..'/'..c.total..' 份 · 正文 '..c.body..' 份 · 引言/前言 '..c.intro..' 份 · 结束材料 '..c.ending..' 份'..suffix
    if #c.missing>0 then job.coverage_text=job.coverage_text..'\n缺失 '..#c.missing..' 份，尚不能生成完整总结。' end
    for _,v in ipairs(c.missing) do job.coverage_text=job.coverage_text..'\n未取得「'..v.title..'」：'..v.error end
    for _,v in ipairs(c.notes) do job.coverage_text=job.coverage_text..'\n'..v end
end
local function kind(title)
    local s=title:lower()
    for _,v in ipairs({'引言','前言','序言','导言','绪论','introduction','preface','foreword'}) do if s:find(v,1,true) then return 'intro' end end
    for _,v in ipairs({'结束语','结语','后记','尾声','epilogue','afterword'}) do if s:find(v,1,true) then return 'ending' end end
    for _,v in ipairs({'附录','注释','参考文献','索引','appendix','bibliography','index'}) do if s:find(v,1,true) then return 'supplement' end end
    return 'body'
end
local function location(ctx,i)
    local e=ctx.toc[i]
    return table.concat({ctx.source_id or '',ctx.stable_id or ctx.path or '',e.title or '',tostring(e.uid or e.xpointer or e.idx or i),
        tostring(ctx.toc[i+1] and (ctx.toc[i+1].xpointer or ctx.toc[i+1].uid or ctx.toc[i+1].idx) or 'document-end'),
        tostring(e.depth or ''),tostring(e.volume or '')},'\31')
end
-- A CRE book may have an unlisted preface before its first TOC anchor.
local function frontMatter(ctx)
    if ctx.chapter_mode then return nil,'目录之外的引言或结束材料未确认；仅覆盖书源提供的目录材料。' end
    local d=ctx.document
    if not d or not ctx.ui or not ctx.ui.rolling or not d.getTextFromXPointers or not d.getPageXPointer
        or not d.compareXPointers or not ctx.toc[1].xpointer then return nil,'目录外开头材料无法确认。' end
    local ok,start=pcall(d.getPageXPointer,d,1)
    if not ok or not start then return nil,'目录外开头材料无法确认。' end
    local success,cmp=pcall(d.compareXPointers,d,start,ctx.toc[1].xpointer)
    if not success then return nil,'目录外开头材料无法确认。' end
    if cmp==0 then return nil end
    if cmp~=1 then return nil,'目录起始位置异常，目录外开头材料未确认。' end
    local read,s=pcall(d.getTextFromXPointers,d,start,ctx.toc[1].xpointer,false)
    if not read or type(s)~='string' then return nil,'目录外开头材料读取失败。',true end
    if M.trim(s)=='' then return nil end
    if #s>R.limit then return nil,'目录外开头材料超过单份上限，未纳入。',true end
    return {text=s,title='目录前材料（未编目）',loc='front\31'..start..'\31'..ctx.toc[1].xpointer,kind='front'}
end
function B.prepare(ctx,done,on_progress)
    local stopped,request=false,nil
    local handle={cancel=function() stopped=true;if request and request.cancel then request.cancel() end end}
    if not ctx or type(ctx.toc)~='table' or #ctx.toc==0 then done(nil,'本书没有可分析的目录。');return handle end
    if #ctx.toc>R.max_entries then done(nil,'目录超过2048项，未开始全书分析。');return handle end
    if not ctx.chapter_mode and (not ctx.ui or not ctx.ui.rolling or not ctx.document or not ctx.document.getTextFromXPointers) then
        done(nil,'此格式无法精确提取全书目录正文；PDF或扫描件请继续使用选段功能。');return handle
    end
    local policy,model=signature()
    local job={version=1,book=ctx.book or '未命名书籍',book_key=bookKey(ctx),policy=policy,model=model,
        source_id=ctx.source_id or 'local',stable_id=ctx.stable_id,path=ctx.path,parser='boundary-v1',
        materials={},coverage={total=#ctx.toc,loaded=0,body=0,intro=0,ending=0,images=false,notes={},missing={}},
        status='ready',thought='',stance='未表态',reason='',requests_attempted=0,bytes=0}
    local ids={}
    local function missing(title,err,loc)
        job.coverage.missing[#job.coverage.missing+1]={title=title,error=tostring(err)}
        ids[#ids+1]='missing:'..hash(loc or title)
    end
    local function material(s,title,loc,category,images,toc_index)
        if type(s)~='string' or M.trim(s)=='' then return nil,'没有可读取的正文。' end
        if #s>R.limit then return nil,'单份材料超过3 MiB，未截取。' end
        if job.bytes+#s>B.max_bytes then return nil,'全书文字超过64 MiB，未截取或发送。' end
        local source_hash=hash(s)
        local item={id=hash(job.book_key..'\31'..loc..'\31'..source_hash),title=title,kind=category or kind(title),
            source_hash=source_hash,bytes=#s,location=loc,chunks=assert(P.split(s))}
        local entry=toc_index and ctx.toc[toc_index]
        if entry then
            item.toc_index=toc_index
            local depth=tonumber(entry.depth)
            if depth and depth>=1 and depth<=2048 then item.depth=math.floor(depth) end
            if type(entry.volume)=='string' and entry.volume~='' then item.volume=entry.volume end
        end
        for i,c in ipairs(item.chunks) do c.index=i end
        local ok,err=S.source(source_hash,s);if not ok then return nil,err end
        job.materials[#job.materials+1]=item;ids[#ids+1]=item.id;job.bytes=job.bytes+#s
        local c=job.coverage;c.loaded=c.loaded+1;c.images=c.images or not not images
        if item.kind=='body' then c.body=c.body+1 elseif item.kind=='intro' then c.intro=c.intro+1 elseif item.kind=='ending' then c.ending=c.ending+1 end
        return true
    end
    local front,note,fatal=frontMatter(ctx)
    if note then job.coverage.notes[#job.coverage.notes+1]=note end
    if fatal then job.coverage.total=job.coverage.total+1;missing('目录前材料',note,'front') end
    if front then
        job.coverage.total=job.coverage.total+1
        local ok,err=material(front.text,front.title,front.loc,front.kind)
        if not ok then missing(front.title,err,front.loc) end
        job.coverage.notes[#job.coverage.notes+1]='已纳入目录之前的可提取文字；其具体性质由正文判断，不默认全部是引言。'
    end
    local i=0
    local function finish()
        if stopped then return end
        if job.coverage.intro==0 then job.coverage.notes[#job.coverage.notes+1]='未识别到独立的引言/前言目录项，不能据此断言本书没有引言。' end
        if job.coverage.ending==0 then job.coverage.notes[#job.coverage.notes+1]='未识别到独立的结束语目录项，末章正文仍已按目录边界处理。' end
        if job.coverage.images then job.coverage.notes[#job.coverage.notes+1]='材料含图片；分析只覆盖可提取文字。' end
        job.id=hash(job.book_key..'\31'..policy..'\31'..table.concat(ids,'|'))
        job.status=#job.coverage.missing>0 and 'incomplete' or 'ready';cover(job)
        local old,err=S.get(job.id)
        if err then done(nil,err);return end
        if old then
            -- Rechecking immutable matching material never erases results or personal judgement.
            old.coverage=job.coverage;old.bytes=job.bytes;old.materials=job.materials
            job=old;cover(job)
        end
        local ok,save_err=S.save(job)
        if not ok then done(nil,save_err);return end
        done(job,#job.coverage.missing>0 and '有材料未完整取得；已保存清单，请补齐缓存后重新检查。' or nil)
    end
    local step
    step=function()
        if stopped then return end
        i=i+1;if i>#ctx.toc then finish();return end
        if not ctx.chapter_mode and ctx.ui.document~=ctx.document then done(nil,'阅读文档已改变，准备已停止。');return end
        local title=ctx.toc[i].title or ('第'..i..'项');local index=i
        notify(on_progress,{stage='prepare',index=i,total=#ctx.toc,title=title,completed=job.coverage.loaded,remaining=#ctx.toc-i+1,message='读取 '..title})
        if stopped then return end
        local called,ret=pcall(R.load,ctx,index,index,function(c,err)
            if stopped then return end
            if c then
                local s=c.sections and c.sections[1] and c.sections[1].text or c.quote
                local ok,write_err=material(s,title,location(ctx,index),nil,c.has_images,index)
                if not ok then missing(title,write_err,location(ctx,index)) end
            else missing(title,err or '读取失败。',location(ctx,index)) end
            defer(step)
        end)
        if not called then missing(title,'目录读取异常。',location(ctx,index));defer(step) else request=ret end
    end
    defer(step);return handle
end
local function taskList(job)
    local tasks,roots={},{}
    local function add(stage,children,label,extra)
        local task=extra or {};task.kind=stage;task.children=children;task.label=label
        task.id=hash(job.policy..'\31'..stage..'\31'..table.concat(children or {},'|')..'\31'..(task.source or '')..'\31'..(stage=='final' and job.id or ''))
        tasks[#tasks+1]=task;return task.id
    end
    local function reduce(nodes,label)
        while #nodes>1 do
            local next_nodes={}
            for start=1,#nodes,P.fanout do
                local group={};for i=start,math.min(#nodes,start+P.fanout-1) do group[#group+1]=nodes[i] end
                next_nodes[#next_nodes+1]=#group==1 and group[1] or add('merge',group,label)
            end
            nodes=next_nodes
        end
        return nodes[1]
    end
    for mi,m in ipairs(job.materials) do
        local chunks={}
        for ci,c in ipairs(m.chunks) do
            chunks[#chunks+1]=add('extract',nil,m.title..' · '..ci..'/'..#m.chunks,
                {material=mi,chunk=ci,source=m.id..':'..c.first..':'..c.last})
        end
        roots[#roots+1]=reduce(chunks,'合并材料 · '..m.title)
    end
    while #roots>P.fanout do
        local next_roots={}
        for start=1,#roots,P.fanout do
            local group={};for i=start,math.min(#roots,start+P.fanout-1) do group[#group+1]=roots[i] end
            next_roots[#next_roots+1]=#group==1 and group[1] or add('merge',group,'分部综合')
        end
        roots=next_roots
    end
    if #roots>0 then add('final',roots,'全书综合') end
    return tasks
end
B.tasks=taskList
local function dependencies(task,results)
    local out={}
    for _,id in ipairs(task.children or {}) do
        if not results[id] then return nil end
        out[id]=P.fingerprint(results[id])
    end
    return out
end
local function sourceReader()
    local last_hash,last_source
    return function(material)
        if last_hash~=material.source_hash then
            last_hash=material.source_hash;last_source=S.source(last_hash)
            if last_source and (#last_source~=material.bytes or hash(last_source)~=last_hash) then last_source=nil end
        end
        return last_source
    end
end
local function boundEvidence(job,task,value,results,source)
    if task.kind=='extract' then
        local material=job.materials[task.material];local chunk=material.chunks[task.chunk]
        local raw=source(material);if not raw then return false end
        raw=raw:sub(chunk.first,chunk.last)
        for id,e in pairs(value.evidence) do
            if not id:match('^e'..task.id..'_%d+_%d+$') or e.material~=material.id or e.title~=material.title or e.source_hash~=material.source_hash
                or e.order~=(material.kind=='front' and 0 or material.toc_index)
                or e.chunk~=chunk.index or e.first~=chunk.first or e.last~=chunk.last or not raw:find(e.quote,1,true) then return false end
        end
    else
        local allowed={}
        for _,id in ipairs(task.children) do for eid,e in pairs(results[id].evidence) do allowed[eid]=e end end
        for id,e in pairs(value.evidence) do
            if not allowed[id] or P.fingerprint(e)~=P.fingerprint(allowed[id]) then return false end
        end
    end
    return true
end
local function reusable(job,task,deps,results,source)
    if not deps then return nil end
    local pending=job.pending
    if pending and pending.task_id==task.id and pending.kind==task.kind
        and P.fingerprint(pending.deps)==P.fingerprint(deps) and P.validCached(pending.result,task.kind=='final')
        and boundEvidence(job,task,pending.result,results,source) then return pending.result,true end
    local value=S.cache(task,job.policy,nil,deps)
    if value and boundEvidence(job,task,value,results,source) then return value end
end
function B.plan(job)
    if not S.valid(job) then return {ready=false,error='任务格式不完整。'} end
    local tasks=taskList(job);local completed,results,source=0,{},sourceReader()
    for _,task in ipairs(tasks) do
        local value=reusable(job,task,dependencies(task,results),results,source)
        if value then results[task.id]=value;completed=completed+1 end
    end
    local policy,model=signature()
    local ready=#job.coverage.missing==0 and #job.materials>0 and policy==job.policy and model~=''
    return {ready=ready,error=not ready and (policy~=job.policy and 'Moon 的模型或生成参数已改变，请重新检查材料以建立新任务。'
        or model=='' and '请先在 Moon 配置模型。' or '有材料缺失，不能生成完整全书总结。') or nil,
        model=job.model,materials_total=job.coverage.total,materials_loaded=job.coverage.loaded,
        requests_total=#tasks,requests_done=completed,requests_remaining=#tasks-completed,input_bytes=job.bytes,
        output_tokens_per_request=P.output_tokens,chunk_bytes=P.chunk_bytes,
        retry_note='以上为逻辑请求数；Moon 的参数兼容或截断处理可能额外重试。未知模型价格，不估算金额。',
        coverage_text=job.coverage_text}
end
local function verifySources(job)
    for _,m in ipairs(job.materials) do
        local s=S.source(m.source_hash)
        if not s or #s~=m.bytes or hash(s)~=m.source_hash then return nil,'材料快照缺失或改变：'..m.title..'。请重新检查原书。' end
    end
    return true
end
function B.run(job,on_progress,done)
    done=done or function() end
    local plan=B.plan(job)
    if not plan.ready then done(job,plan.error);return {cancel=function() end} end
    if active[job.id] then done(job,'这本书已有任务正在运行。');return {cancel=function() end} end
    local AI=require('ai')
    if plan.requests_remaining>0 and not AI.isConfigured() then done(job,'请先在 Moon 配置 AI。');return {cancel=function() return true end} end
    if not require('ui/network/manager'):isConnected() and plan.requests_remaining>0 then done(job,'未联网；已完成的材料仍然保留。');return {cancel=function() end} end
    local sources,source_err=verifySources(job);if not sources then done(job,source_err);return {cancel=function() end} end
    local token={};active[job.id]=token
    local cancelled,request,finished=false,nil,false
    local tasks=taskList(job);local index,completed,results=0,0,{};local readSource=sourceReader()
    local function current() return not cancelled and not finished and active[job.id]==token end
    local function fail(err)
        if not current() then return true end
        finished=true;active[job.id]=nil;job.status='failed';job.last_error=tostring(err or '请求失败。'):sub(1,2000);cover(job)
        local ok,save_err=S.save(job)
        done(job,ok and job.last_error or ('保存任务失败：'..tostring(save_err)..'；本次错误：'..job.last_error))
    end
    local handle={cancel=function()
        if not current() then return true end
        cancelled=true;active[job.id]=nil
        if request and request.cancel then pcall(request.cancel) end
        job.status='paused';job.last_error=nil;cover(job)
        local ok,err=S.save(job)
        done(job,ok and '已暂停；已完成材料保留，在途请求仍可能计费。' or ('暂停进度保存失败：'..tostring(err)))
        return ok,err
    end}
    job.status='running';job.last_error=nil;cover(job)
    local saved,save_err=S.save(job);if not saved then fail(save_err);return handle end
    local step
    local function adopt(task,result)
        if not current() then return end
        local deps=assert(dependencies(task,results))
        job.pending={task_id=task.id,kind=task.kind,result=result,deps=deps}
        local ok,err=S.cache(task,job.policy,result,deps)
        if not ok then fail('保存章节缓存失败：'..tostring(err)..'；本次结果保留，再次继续会优先保存，不重复生成。');return end
        local next_job=M.copy(job);next_job.pending=nil;next_job.completed_requests=completed+1;next_job.last_task=task.label
        if task.kind=='final' then next_job.result=result;next_job.result_at=os.time();next_job.status='complete';next_job.last_error=nil;cover(next_job) end
        local written,write_err=S.save(next_job)
        if not written then fail('保存任务进度失败：'..tostring(write_err)..'；本次结果仍保留，不覆盖旧总结。');return end
        job.pending=nil;job.completed_requests=completed+1;job.last_task=task.label;job.updated_at=next_job.updated_at
        if task.kind=='final' then job.result=result;job.result_at=next_job.result_at;job.status='complete';job.last_error=nil;cover(job) end
        completed=completed+1;results[task.id]=result
        defer(step)
    end
    step=function()
        if not current() then return end
        if signature()~=job.policy then fail('Moon 的模型或生成参数已改变，任务已停止；请重新检查后继续。');return end
        index=index+1
        if index>#tasks then
            finished=true;active[job.id]=nil;job.status='complete';cover(job)
            local ok,err=S.save(job);done(job,not ok and err or nil);return
        end
        local task=tasks[index];local deps=dependencies(task,results);local cached,pending=reusable(job,task,deps,results,readSource)
        if cached then
            if pending then adopt(task,cached);return end
            completed=completed+1
            results[task.id]=cached
            if task.kind=='final' then job.result=cached;job.result_at=job.result_at or os.time() end
            defer(step);return
        end
        notify(on_progress,{stage=task.kind=='final' and 'synthesize' or task.kind,index=index,total=#tasks,title=task.label,
            completed=completed,remaining=#tasks-index+1,message=task.label})
        if not current() then return end
        if signature()~=job.policy then fail('Moon 的模型或生成参数已改变，未发送下一请求。');return end
        local messages,evidence,source,material,chunk
        if task.kind=='extract' then
            material=job.materials[task.material];chunk=material.chunks[task.chunk]
            local all=S.source(material.source_hash)
            if not all then fail('材料快照读取失败：'..material.title);return end
            source=all:sub(chunk.first,chunk.last);messages=P.extractionMessages(job,material,chunk,source)
        else
            local children={}
            for _,id in ipairs(task.children) do
                local found=results[id]
                if not found then fail('前置章节缓存无效，停止综合。');return end
                children[#children+1]=found
            end
            messages,evidence=P.mergeMessages(job,children,task.kind=='final')
        end
        job.requests_attempted=(job.requests_attempted or 0)+1
        local ok,err=S.save(job);if not ok then fail(err);return end
        local delivered=false
        local called,ret=pcall(AI.jsonExtract,messages,{max_tokens=P.output_tokens,timeout=600,stream=false},function(value,request_err)
            if not current() or delivered then return end;delivered=true
            if request_err then fail(request_err);return end
            local valid,result,invalid
            if task.kind=='extract' then valid,result,invalid=pcall(P.validateExtract,value,material,chunk,source,task.id)
            else valid,result,invalid=pcall(P.validateMerge,value,evidence,task.kind=='final') end
            if not valid or not result then fail(valid and invalid or '结果校验异常，原进度保留。');return end
            adopt(task,result)
        end)
        if not called then fail('AI 请求启动失败，已完成材料保留。') else request=ret end
    end
    defer(step);return handle
end
B.get=S.get;B.list=S.list;B.save=S.save;B.export=S.export
function B.find(ctx)
    local key=bookKey(ctx)
    for _,job in ipairs(S.list()) do if job.book_key==key then return job end end
end
return B
