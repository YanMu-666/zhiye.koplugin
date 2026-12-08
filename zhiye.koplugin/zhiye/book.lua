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
    local policy=hash(table.concat({P.overview_version or 'overview-v1','overview-boundary-v1','65536',
        M.trim(c.ai_endpoint),model,tostring(c.ai_temperature or 0.2),tostring(c.ai_provider or 'auto'),tostring(c.ai_language or 'auto')},'\31'))
    return policy,model
end
B.signature=signature
local function bookKey(ctx) return hash(R.key(ctx)) end
local function notify(cb,v) if cb then cb(v) end end
local function cover(job)
    if job.mode=='overview' then
        job.coverage_text=job.selection and job.selection.sampling_note or '关键片段概览，未阅读全文。'
        return
    end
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
-- Samples keep exact byte offsets into immutable source snapshots. Only their text
-- and the complete visible TOC are sent; old full-book jobs are never rewritten.
B.input_budget=65536
local function prefix(s,n)
    local last=math.min(#s,n)
    while last>0 and last<#s and s:byte(last+1)>=128 and s:byte(last+1)<192 do last=last-1 end
    return s:sub(1,last),1,last
end
local function suffix(s,n)
    local first=math.max(1,#s-n+1)
    while first<=#s and s:byte(first)>=128 and s:byte(first)<192 do first=first+1 end
    return s:sub(first),first,#s
end
local function compactTitle(s) return M.trim(s):gsub('%s+',''):gsub('　',''):gsub('\239\187\191','') end
local function structural(m,s) return #s<=1000 and compactTitle(s)==compactTitle(m.title) end
local function numbered(s) return s:match('^第.-章') or s:lower():match('^chapter%s+[%divxlc]+') end
local function ancillary(s)
    for _,v in ipairs({'版权','赞誉','测试题','目录','参考文献','索引','copyright','contents','bibliography','index'}) do
        if s:lower():find(v,1,true) then return true end
    end
    return false
end
local function readSources(job)
    local sources={}
    for i,m in ipairs(job.materials) do
        local s=S.source(m.source_hash)
        if not s or #s~=m.bytes or hash(s)~=m.source_hash then return nil,'材料快照缺失或改变：'..m.title..'。请重新检查原书。' end
        sources[i]=s
    end
    return sources
end
local function outlineFor(job,ctx)
    local out={}
    if ctx and bookKey(ctx)==job.book_key then
        for _,m in ipairs(job.materials) do
            local e=m.toc_index and ctx.toc[m.toc_index]
            if m.toc_index and (not e or e.title~=m.title or (m.depth and tonumber(e.depth)~=m.depth)) then return nil,false end
        end
        for _,n in ipairs(ctx.nodes or R.buildNodes(ctx)) do
            out[#out+1]={title=n.title,depth=n.depth,kind=n.kind,chapter_index=n.chapter_index,anchor_index=n.anchor_index}
        end
        return out,true
    end
    for i,m in ipairs(job.materials) do
        out[#out+1]={title=m.title,depth=m.depth or 1,kind='chapter',chapter_index=m.toc_index or i}
    end
    return out,false
end
local function groupsFor(job,sources)
    local groups,omitted,structures,used={},{},{},{}
    local level
    for i,m in ipairs(job.materials) do
        if structural(m,sources[i]) then structures[#structures+1]=m.title end
        if numbered(m.title) then level=math.min(level or math.huge,m.depth or 1) end
    end
    if not level then
        for i,m in ipairs(job.materials) do
            if m.kind=='body' and not structural(m,sources[i]) and not ancillary(m.title) then level=math.min(level or math.huge,m.depth or 1) end
        end
    end
    local i=1
    while i<=#job.materials do
        local m=job.materials[i];local depth=m.depth or 1
        local category=m.kind=='intro' and 'intro' or m.kind=='ending' and 'ending' or nil
        if not category and not ancillary(m.title)
            and (numbered(m.title) or (m.kind=='body' and depth==level and not structural(m,sources[i]))) then category='chapter' end
        if category then
            local last=i
            if m.depth then
                while last+1<=#job.materials and job.materials[last+1].depth and job.materials[last+1].depth>depth do last=last+1 end
            end
            local g={title=m.title,kind=category,order=m.toc_index or i,indices={},bytes=0}
            for k=i,last do
                used[k]=true
                if not structural(job.materials[k],sources[k]) then g.indices[#g.indices+1]=k;g.bytes=g.bytes+#sources[k] end
            end
            if #g.indices>0 then groups[#groups+1]=g end
            i=last+1
        else i=i+1 end
    end
    for k,m in ipairs(job.materials) do
        if not used[k] and not structural(m,sources[k]) then omitted[#omitted+1]=m.title end
    end
    return groups,omitted,structures
end
local function sampleParts(job,sources,g,n,label,tail)
    local out,remaining={},n
    local at=tail and #g.indices or 1
    local stop=tail and 1 or #g.indices
    local direction=tail and -1 or 1
    while remaining>0 and (direction==1 and at<=stop or direction==-1 and at>=stop) do
        local mi=g.indices[at];local m=job.materials[mi];local s=sources[mi]
        local piece,first,last
        if tail then piece,first,last=suffix(s,remaining) else piece,first,last=prefix(s,remaining) end
        if #piece>0 then
            local p={label=label,text=piece,material=m.id,source_hash=m.source_hash,first=first,last=last}
            if tail then table.insert(out,1,p) else out[#out+1]=p end
            remaining=remaining-#piece
        end
        at=at+direction
    end
    return out
end
local function makeSamples(job,sources,groups,edge,intro_cap)
    local samples,bytes,chapters,intro_complete={},0,0,true
    for _,g in ipairs(groups) do
        local limit=g.kind=='intro' and (intro_cap or g.bytes) or edge*2
        local parts
        if g.bytes<=limit then
            parts=sampleParts(job,sources,g,g.bytes,g.kind=='intro' and '引言全文' or '短章全文',false)
        else
            local n=math.floor(limit/2)
            parts=sampleParts(job,sources,g,n,g.kind=='intro' and '引言开头（取样）' or '本章开头',false)
            for _,p in ipairs(sampleParts(job,sources,g,n,g.kind=='intro' and '引言结尾（取样）' or '本章结尾',true)) do parts[#parts+1]=p end
            if g.kind=='intro' then intro_complete=false end
        end
        if g.kind=='chapter' then chapters=chapters+1 end
        local sample={id='c'..(#samples+1),title=g.title,kind=g.kind,order=g.order,parts=parts}
        for _,p in ipairs(parts) do bytes=bytes+#p.text end
        samples[#samples+1]=sample
    end
    return samples,bytes,chapters,intro_complete
end
local function selectOverview(job,ctx)
    local sources,err=readSources(job);if not sources then return nil,err end
    local outline,complete=outlineFor(job,ctx)
    if not ctx and job.mode=='overview' and job.outline then outline=M.copy(job.outline);complete=job.outline_complete end
    if not complete then return nil,'请打开这本书并重新检查目录；旧任务不含完整的显示目录，不能据此声称完整目录概览。' end
    job.outline,job.outline_complete=outline,complete
    local groups,omitted,structures=groupsFor(job,sources)
    if #groups==0 then return nil,'未找到可确认的章级正文或引言；不会把纯标题当作全书内容。' end
    local edge,intro_cap=900,nil
    local samples,selected,chapters,intro_complete,request_bytes
    for _=1,40 do
        samples,selected,chapters,intro_complete=makeSamples(job,sources,groups,edge,intro_cap)
        request_bytes=P.overviewBytes(job,samples)
        if not request_bytes then return nil,'无法建立有效的片段来源索引。' end
        if request_bytes<=B.input_budget then break end
        if edge>300 then edge=edge-100
        else
            if not intro_cap then
                intro_cap=0;for _,g in ipairs(groups) do if g.kind=='intro' then intro_cap=math.max(intro_cap,g.bytes) end end
            end
            if intro_cap>1000 then intro_cap=math.max(1000,math.floor(intro_cap*0.75))
            elseif edge>150 then edge=150
            else return nil,'完整目录和最低限度的章节首尾仍超过概览输入预算；未截断目录，也未发送请求。' end
        end
    end
    if request_bytes>B.input_budget then return nil,'片段概览超过输入预算，未发送请求。' end
    local intro_count=0;for _,g in ipairs(groups) do if g.kind=='intro' then intro_count=intro_count+1 end end
    local note='关键片段概览，未阅读全文，可能遗漏章节中间的论证。\n目录 '..#outline..' 项；正文 '..chapters..' 章，按章级边界选取首尾。'
    if intro_count>0 then note=note..(intro_complete and '\n已纳入所识别引言的完整文字。' or '\n引言超过输入预算，仅纳入开头和结尾。')
    else note=note..'\n未识别到独立引言；未推断本书没有引言。' end
    if #structures>0 then note=note..'\n纯结构标题仅用于目录：'..table.concat(structures,'、') end
    if #omitted>0 then note=note..'\n未取正文的材料（保留目录）：'..table.concat(omitted,'、') end
    if not complete then note=note..'\n目录来自旧任务快照，可能不含章节内锚点；重新检查当前书可取得完整显示目录。' end
    if job.coverage.images then note=note..'\n只分析可提取文字，未识别图片内容。' end
    for _,v in ipairs(job.coverage.missing) do note=note..'\n材料未取得：'..v.title end
    job.selection={version=1,samples=samples,selected_bytes=selected,source_bytes=job.bytes,request_bytes=request_bytes,
        chapters_total=chapters,outline_entries=#outline,intro_complete=intro_complete,intro_count=intro_count,
        structure_materials=#structures,omitted=omitted,edge_bytes=edge,sampling_note=note}
    return true
end
local function overviewId(job)
    local identity={}
    for _,m in ipairs(job.materials) do identity[#identity+1]=m.id end
    return hash(job.book_key..'\31'..job.policy..'\31'..P.fingerprint({identity,job.outline,job.selection.samples}))
end
local function finalize(job,ctx)
    local ok,err=selectOverview(job,ctx);if not ok then return nil,err end
    job.id=overviewId(job)
    job.status=#job.coverage.missing>0 and 'incomplete' or 'ready';cover(job)
    local old,read_err=S.get(job.id);if read_err then return nil,read_err end
    if old then
        if job.legacy_job_id then
            local changed=false
            for _,key in ipairs({'thought','reason'}) do
                if M.trim(old[key])=='' and M.trim(job[key])~='' then old[key]=job[key];changed=true end
            end
            if old.stance=='未表态' and job.stance~='未表态' then old.stance=job.stance;changed=true end
            if not old.legacy_job_id then old.legacy_job_id=job.legacy_job_id;changed=true end
            if changed then local saved,e=S.save(old);if not saved then return nil,e end end
        end
        return old
    end
    local saved,save_err=S.save(job);if not saved then return nil,save_err end
    return job
end
function B.upgrade(old,ctx)
    if not S.valid(old) then return nil,'旧任务格式无效；原文件保留。' end
    if old.mode=='overview' and old.policy==signature() then return old end
    if old.mode~='overview' and (not ctx or bookKey(ctx)~=old.book_key) then
        return nil,'请打开这本书并重新检查完整目录；旧任务与缓存仍然保留。'
    end
    local job=M.copy(old);job.mode='overview';job.policy,job.model=signature();job.legacy_job_id=old.id
    job.id=nil;job.result=nil;job.result_deps=nil;job.pending=nil;job.result_at=nil;job.last_error=nil;job.last_task=nil
    job.completed_requests=0;job.requests_attempted=0;job.created_at=nil;job.updated_at=nil
    return finalize(job,ctx)
end
function B.prepare(ctx,done,on_progress)
    local stopped,request=false,nil
    local handle={cancel=function()stopped=true;if request and request.cancel then request.cancel() end end}
    if not ctx or type(ctx.toc)~='table' or #ctx.toc==0 then done(nil,'本书没有可分析的目录。');return handle end
    if #ctx.toc>R.max_entries then done(nil,'目录超过2048项，未开始概览。');return handle end
    if not ctx.chapter_mode and (not ctx.ui or not ctx.ui.rolling or not ctx.document or not ctx.document.getTextFromXPointers) then
        done(nil,'此格式无法精确定位章节首尾；PDF或扫描件请继续使用选段功能。');return handle
    end
    local policy,model=signature()
    local job={version=1,mode='overview',book=ctx.book or '未命名书籍',book_key=bookKey(ctx),policy=policy,model=model,
        source_id=ctx.source_id or 'local',stable_id=ctx.stable_id,path=ctx.path,parser='boundary-v1',materials={},
        coverage={total=#ctx.toc,loaded=0,body=0,intro=0,ending=0,images=false,notes={},missing={}},
        status='ready',thought='',stance='未表态',reason='',requests_attempted=0,bytes=0}
    local function missing(title,err) job.coverage.missing[#job.coverage.missing+1]={title=title,error=tostring(err)} end
    local function material(s,title,loc,category,images,toc_index)
        if type(s)~='string' or M.trim(s)=='' then return nil,'没有可读取的正文。' end
        if #s>R.limit or job.bytes+#s>B.max_bytes then return nil,'材料超过本地读取上限，未截取冒充完整边界。' end
        local source_hash=hash(s)
        local item={id=hash(job.book_key..'\31'..loc..'\31'..source_hash),title=title,kind=category or kind(title),
            source_hash=source_hash,bytes=#s,location=loc,chunks=assert(P.split(s))}
        local entry=toc_index and ctx.toc[toc_index]
        if entry then
            item.toc_index=toc_index
            local depth=tonumber(entry.depth);if depth and depth>=1 and depth<=2048 then item.depth=math.floor(depth) end
            if type(entry.volume)=='string' and entry.volume~='' then item.volume=entry.volume end
        end
        for i,c in ipairs(item.chunks) do c.index=i end
        local ok,err=S.source(source_hash,s);if not ok then return nil,err end
        job.materials[#job.materials+1]=item;job.bytes=job.bytes+#s
        local c=job.coverage;c.loaded=c.loaded+1;c.images=c.images or not not images
        if item.kind=='body' then c.body=c.body+1 elseif item.kind=='intro' then c.intro=c.intro+1 elseif item.kind=='ending' then c.ending=c.ending+1 end
        return true
    end
    local front,note,fatal=frontMatter(ctx)
    if note then job.coverage.notes[#job.coverage.notes+1]=note end
    if fatal then job.coverage.total=job.coverage.total+1;missing('目录前材料',note) end
    if front then
        job.coverage.total=job.coverage.total+1
        local ok,err=material(front.text,front.title,front.loc,front.kind);if not ok then missing(front.title,err) end
    end
    local i=0
    local step
    step=function()
        if stopped then return end
        i=i+1
        if i>#ctx.toc then
            local result,err=finalize(job,ctx)
            done(result,err or (#job.coverage.missing>0 and '部分材料未取得；已保存清单，暂不能生成完整的首尾概览。' or nil));return
        end
        if not ctx.chapter_mode and ctx.ui.document~=ctx.document then done(nil,'阅读文档已改变，准备已停止。');return end
        local index=i;local title=ctx.toc[i].title or ('第'..i..'项')
        notify(on_progress,{stage='prepare',index=i,total=#ctx.toc,title=title,completed=job.coverage.loaded,remaining=#ctx.toc-i+1,message='确认章节边界：'..title})
        if stopped then return end
        local called,ret=pcall(R.load,ctx,index,index,function(c,err)
            if stopped then return end
            if c then
                local s=c.sections and c.sections[1] and c.sections[1].text or c.quote
                local ok,e=material(s,title,location(ctx,index),nil,c.has_images,index);if not ok then missing(title,e) end
            else missing(title,err or '读取失败。') end
            defer(step)
        end)
        if not called then missing(title,'目录读取异常。');defer(step) else request=ret end
    end
    defer(step);return handle
end
local function overviewTask(job)
    return {id=hash(job.policy..'\31overview\31'..job.id),kind='overview',label='目录与章节首尾综合'}
end
function B.tasks(job) return job.mode=='overview' and {overviewTask(job)} or {} end
local function selectionContext(job)
    if overviewId(job)~=job.id then return nil,'片段或目录清单已改变，请重新检查原书建立概览。' end
    local sources,err=readSources(job);if not sources then return nil,err end
    local by_id={};for i,m in ipairs(job.materials) do by_id[m.id]={material=m,source=sources[i]} end
    for _,sample in ipairs(job.selection.samples) do
        for _,part in ipairs(sample.parts) do
            local found=by_id[part.material]
            if not found or part.source_hash~=found.material.source_hash or part.last>#found.source
                or found.source:sub(part.first,part.last)~=part.text then return nil,'所选片段与原始快照不一致，未发送请求。' end
        end
    end
    local ok,messages,evidence=pcall(P.overviewMessages,job,job.selection.samples)
    if not ok or not messages or not evidence then return nil,'概览的原文索引无效，未发送请求。' end
    local bytes=#require('json').encode(messages)
    if bytes>B.input_budget then return nil,'实际概览请求超过输入预算，未发送请求。' end
    return {messages=messages,evidence=evidence,bytes=bytes,deps={policy=job.policy,selection=P.fingerprint({job.outline,job.selection.samples})}}
end
local function boundResult(value,evidence)
    if not P.validCached(value,true) then return false end
    for id,e in pairs(value.evidence) do
        if not evidence[id] or P.fingerprint(e)~=P.fingerprint(evidence[id]) then return false end
    end
    return true
end
local function reusable(job,context)
    local task=overviewTask(job);local pending=job.pending
    if pending and pending.task_id==task.id and pending.kind=='overview' and P.fingerprint(pending.deps)==P.fingerprint(context.deps)
        and boundResult(pending.result,context.evidence) then return pending.result,true end
    local value=S.cache(task,job.policy,nil,context.deps)
    if value and boundResult(value,context.evidence) then return value end
    if job.result and type(job.result_deps)=='table' and P.fingerprint(job.result_deps)==P.fingerprint(context.deps)
        and boundResult(job.result,context.evidence) then return job.result end
end
function B.plan(job)
    if not S.valid(job) then return {ready=false,error='任务格式不完整。'} end
    if job.mode~='overview' then
        return {ready=false,upgrade_available=true,mode='full',model=job.model,error='这是旧版全文任务；原任务及已付费缓存保留，可改用目录、引言与章节首尾概览。',
            materials_total=job.coverage.total,materials_loaded=job.coverage.loaded,source_bytes=job.bytes}
    end
    local s=job.selection;local current,model=signature();local context,err=selectionContext(job)
    local cached=context and reusable(job,context)
    local ready=current==job.policy and model~='' and #job.coverage.missing==0 and context~=nil and job.outline_complete==true
    if current~=job.policy then err='Moon 的模型或生成参数已改变，请重新检查后建立新概览。'
    elseif model=='' then err='请先在 Moon 配置模型。'
    elseif job.outline_complete~=true then err='目录快照不完整，请打开本书重新检查。'
    elseif #job.coverage.missing>0 then err='部分材料未取得，不能确认所需章节首尾；请补齐后重新检查。' end
    return {ready=ready,error=not ready and err or nil,mode='overview',model=job.model,
        materials_total=job.coverage.total,materials_loaded=job.coverage.loaded,structure_materials=s.structure_materials,
        content_materials=#s.samples,chapters_total=s.chapters_total,outline_entries=s.outline_entries,intro_complete=s.intro_complete,
        requests_total=1,requests_done=cached and 1 or 0,requests_remaining=cached and 0 or 1,
        extract_requests_total=0,extract_requests_done=0,extract_requests_remaining=0,
        merge_requests_total=1,merge_requests_done=cached and 1 or 0,merge_requests_remaining=cached and 0 or 1,
        reused_requests=cached and 1 or 0,input_bytes=s.selected_bytes,selected_bytes=s.selected_bytes,source_bytes=job.bytes,
        request_bytes=context and context.bytes or s.request_bytes,output_tokens_per_request=P.overview_output_tokens,
        sampling_note=s.sampling_note,coverage_text=s.sampling_note,
        retry_note='计划为一次概览请求；Moon 的参数兼容或截断处理可能额外重试。未阅读全文；未知模型价格，不估算金额。'}
end
function B.run(job,on_progress,done)
    done=done or function()end
    local plan=B.plan(job)
    if not plan.ready then done(job,plan.error);return {cancel=function()return true end} end
    if active[job.id] then done(job,'这本书已有概览正在运行。');return {cancel=function()return true end} end
    local context,err=selectionContext(job);if not context then done(job,err);return {cancel=function()return true end} end
    local cached=reusable(job,context)
    local AI=require('ai')
    if not cached and not AI.isConfigured() then done(job,'请先在 Moon 配置 AI。');return {cancel=function()return true end} end
    if not cached and not require('ui/network/manager'):isConnected() then done(job,'未联网；已保存的片段和旧任务仍然保留。');return {cancel=function()return true end} end
    local token={};active[job.id]=token
    local cancelled,finished,request=false,false,nil
    local task=overviewTask(job)
    local function current() return not cancelled and not finished and active[job.id]==token end
    local function fail(message)
        if not current() then return end
        finished=true;active[job.id]=nil;job.status='failed';job.last_error=tostring(message or '请求失败。'):sub(1,2000)
        local ok,e=S.save(job);done(job,ok and job.last_error or ('进度保存失败：'..tostring(e)..'；'..job.last_error))
    end
    local handle={cancel=function()
        if not current() then return true end
        cancelled=true;active[job.id]=nil
        if request and request.cancel then pcall(request.cancel) end
        job.status='paused';job.last_error=nil
        local ok,e=S.save(job);done(job,ok and '已暂停；在途请求仍可能计费。' or ('暂停进度保存失败：'..tostring(e)))
        return ok,e
    end}
    local function adopt(result)
        if not current() then return end
        job.pending={task_id=task.id,kind='overview',result=result,deps=context.deps}
        local ok,e=S.cache(task,job.policy,result,context.deps)
        if not ok then fail('结果缓存保存失败：'..tostring(e)..'；本次结果保留，再次继续优先保存，不重复生成。');return end
        local next_job=M.copy(job);next_job.pending=nil;next_job.result=result;next_job.result_deps=M.copy(context.deps);next_job.result_at=os.time()
        next_job.completed_requests=1;next_job.status='complete';next_job.last_error=nil;cover(next_job)
        local saved,save_err=S.save(next_job)
        if not saved then fail('结果保存失败：'..tostring(save_err)..'；本次结果保留，不覆盖旧结果。');return end
        job.pending=nil;job.result=result;job.result_deps=M.copy(context.deps);job.result_at=next_job.result_at;job.completed_requests=1;job.status='complete';job.last_error=nil;cover(job)
        finished=true;active[job.id]=nil;done(job)
    end
    job.status='running';job.last_error=nil;local saved,save_err=S.save(job)
    if not saved then fail(save_err);return handle end
    defer(function()
        if not current() then return end
        if signature()~=job.policy then fail('Moon 的模型或参数已改变，未发送请求。');return end
        if cached then adopt(cached);return end
        notify(on_progress,{stage='synthesize',index=1,total=1,title=task.label,completed=0,remaining=1,message='综合目录、引言与章节首尾…'})
        if not current() then return end
        if signature()~=job.policy then fail('Moon 的模型或参数已改变，未发送请求。');return end
        job.requests_attempted=(job.requests_attempted or 0)+1
        local ok,e=S.save(job);if not ok then fail(e);return end
        local delivered=false
        local started,ret=pcall(AI.jsonExtract,context.messages,{max_tokens=P.overview_output_tokens,timeout=600,stream=false},function(value,request_err)
            if not current() or delivered then return end;delivered=true
            if request_err then fail(request_err);return end
            local valid,result,invalid=pcall(P.validateOverview,value,context.evidence)
            if not valid or not result then fail(valid and invalid or '概览结果校验失败，原进度保留。');return end
            if not boundResult(result,context.evidence) then fail('概览来源超出已发送片段，未采用结果。');return end
            adopt(result)
        end)
        if not started then fail('AI 请求启动失败，原任务保留。') else request=ret end
    end)
    return handle
end
B.get=S.get;B.list=S.list;B.save=S.save;B.export=S.export
function B.find(ctx)
    local key=bookKey(ctx)
    for _,job in ipairs(S.list()) do if job.book_key==key then return job end end
end
return B
