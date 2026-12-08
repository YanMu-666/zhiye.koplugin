-- Full-book jobs have their own durable storage; ordinary cards are untouched.
local B = require('zhiye.book')
local U = {}
local function viewer(opts) return require('ui.themes.widgets.text_viewer'):new(opts) end
local function toast(text) require('ui.themes.widgets.toast'):new{text=tostring(text),timeout=5}:show() end
local function message(title,text)
    local page=viewer{title=title,text=tostring(text or '操作未完成')};page:show();return page
end
local function save(job)
    local called,ok,err=pcall(B.save,job)
    if not called or not ok then
        message('保存未完成',tostring(called and err or '写入本机文件时发生异常。')..'\n\n当前结果与个人判断仍保留在页面中，请暂勿退出。')
        return false
    end
    return true
end
local function update(dialog,p)
    if not p or not dialog.update then return end
    local text=p.message or p.title or '正在处理…'
    if p.stage=='prepare' then
        dialog:update(text,p.index or p.completed or 0,p.total)
    else
        dialog:update(text,p.completed or 0,p.total)
    end
end

function U.open(ctx)
    if B.find then
        local job=B.find(ctx)
        if job then
            if job.result then return U.result(job,ctx) end
            return U.plan(job,ctx)
        end
    end
    return U.prepare(ctx)
end

function U.prepare(ctx)
    if not ctx then return message('请先打开本书','在本书「知页 → 全书逻辑总结」中重新检查目录与片段。已保存结果和旧任务仍保留。') end
    local handle,stopped,dialog
    dialog=require('ui.themes.widgets.progress_dialog'):new{
        title='检查全书材料',text='自动准备目录、可获取的引言与章节首尾，无需手动输入文字。此阶段不请求 AI。',dismissable=false,cancel_text='停止检查',
        on_cancel=function()
            stopped=true;if handle and handle.cancel then handle.cancel() end
            toast('已停止检查。再次打开本书可重新检查；此前的分析结果保留。')
        end,
    }
    local ok,value=pcall(function()
        return dialog:showWhile(B.prepare,ctx,function(job,err)
            if stopped then return end
            dialog:close()
            if not job then message('材料检查未完成',err);return end
            U.plan(job,ctx,err)
        end,function(p) if not stopped then update(dialog,p) end end)
    end)
    if not ok then dialog:close();message('材料检查未完成','读取材料时发生异常；已有总结和进度仍保留。');return end
    handle=value;return handle
end

function U.planText(job,plan,err)
    local lines={'《'..tostring(job.book or '未命名书籍')..'》','模型：'..tostring(plan.model or '未配置')}
    if plan.upgrade_available then
        lines[#lines+1]='\n这是此前的全文分析任务。可改用目录与章节首尾生成片段概览；原任务和已有缓存保留。'
        lines[#lines+1]='转换不请求 AI，之后会先显示新的分析计划。'
    else
        local overview=(plan.mode or job.mode)=='overview'
        if overview then
            if plan.outline_entries~=nil then lines[#lines+1]='\n目录 '..tostring(plan.outline_entries)..' 项' end
            if plan.chapters_total~=nil then lines[#lines+1]='章节首尾范围：'..tostring(plan.chapters_total)..' 章' end
            lines[#lines+1]='综合请求：预计 '..tostring(plan.requests_total or 0)..' 次'
        else
            lines[#lines+1]='\n已取得材料：'..tostring(plan.materials_loaded or 0)..' / '..tostring(plan.materials_total or 0)..' 份'
            if plan.extract_requests_remaining~=nil and plan.merge_requests_remaining~=nil then
                lines[#lines+1]='待做：提炼 '..tostring(plan.extract_requests_remaining)..' 次 · 综合 '..tostring(plan.merge_requests_remaining)..' 次'
            else lines[#lines+1]='分析请求：预计 '..tostring(plan.requests_total or 0)..' 次' end
        end
        lines[#lines+1]='已缓存 '..tostring(plan.requests_done or 0)..' 次 · 待做 '..tostring(plan.requests_remaining or 0)..' 次'
        lines[#lines+1]=overview and '\n自动读取目录、可获取的引言与各章开头和结尾，无需手动输入。\n基于关键片段生成概览，未阅读全文，可能遗漏论证。'
            or '\n自动读取已取得的书中材料，无需手动输入。'
        lines[#lines+1]='\n点击开始后才发送给当前 AI。完成部分会保留；暂停停止后续请求，在途请求仍可能计费。'
    end
    if err or plan.error then lines[#lines+1]='\n当前未完成：'..tostring(err or plan.error) end
    if not plan.ready then lines[#lines+1]='\n暂不发送 AI 请求。' end
    return table.concat(lines,'\n')
end

function U.planDetailsText(job,plan,err)
    local lines={'《'..tostring(job.book or '未命名书籍')..'》','模型：'..tostring(plan.model or '未配置'),
        '\n'..(plan.coverage_text or job.coverage_text or '材料覆盖情况待确认。')}
    local function bytes(label,value)
        if type(value)=='number' then lines[#lines+1]=string.format('%s：约 %.1f KiB（UTF-8 字节）。',label,value/1024) end
    end
    if (plan.mode or job.mode)=='overview' then
        bytes('\n本次所选片段累计文字量',plan.selected_bytes or plan.input_bytes)
        bytes('原书已取得的累计正文量',plan.source_bytes)
        bytes('本次请求文字量（含目录与分析指令）',plan.request_bytes)
        lines[#lines+1]='片段取自目录、可获取的引言与章节首尾；没有逐章分析全部正文，可能遗漏论证和反例。'
        if plan.intro_complete==false then lines[#lines+1]='引言未确认完整纳入，请结合材料说明阅读概览。' end
    else
        bytes('\n原书已取得的累计正文量',plan.source_bytes or plan.input_bytes or job.bytes)
        lines[#lines+1]='累计正文量是所有已取得章节文字的合计，不是每次请求的输入量。提炼发送对应材料，综合发送已有摘要。'
    end
    lines[#lines+1]='上述文字由插件自动读取，无需手动输入。字节数不是 token 数或账单；实际请求还可能含指令、摘要和重复传输。'
    if plan.sampling_note then lines[#lines+1]='\n材料选取：'..tostring(plan.sampling_note) end
    lines[#lines+1]='\n逻辑请求：共 '..tostring(plan.requests_total or 0)..' 次 · 已缓存 '..tostring(plan.requests_done or 0)..' 次 · 待做 '..tostring(plan.requests_remaining or 0)..' 次'
    if plan.extract_requests_total~=nil then lines[#lines+1]='提炼请求：'..tostring(plan.extract_requests_total)..' 次' end
    if plan.merge_requests_total~=nil then lines[#lines+1]='综合请求：'..tostring(plan.merge_requests_total)..' 次' end
    if plan.reused_requests~=nil then lines[#lines+1]='已复用旧缓存：'..tostring(plan.reused_requests)..' 次' end
    if job.requests_attempted~=nil then lines[#lines+1]='本任务已发起逻辑请求：'..tostring(job.requests_attempted)..' 次（含失败尝试）' end
    if plan.output_tokens_per_request then lines[#lines+1]='每次最大输出：'..tostring(plan.output_tokens_per_request)..' tokens。' end
    lines[#lines+1]=plan.retry_note or 'Moon 的接口兼容与输出截断处理可能额外重试，因此实际请求数可能多于计划。'
    lines[#lines+1]='模型价格未确定，不估算金额。暂停停止后续请求，已发送的请求仍可能计费。'
    if err or plan.error then lines[#lines+1]='\n当前未完成：'..tostring(err or plan.error) end
    return table.concat(lines,'\n')
end

function U.planDetails(job,plan,ctx,err,parent)
    local page
    local buttons={{text='返回计划',callback=function() page:close() end}}
    if ctx then buttons[#buttons+1]={text='重新检查材料',callback=function()
        page:close();if parent then parent:close() end;U.prepare(ctx)
    end} end
    page=viewer{title='详细用量与材料说明',text=U.planDetailsText(job,plan,err),buttons=buttons}
    page:show();return page
end

function U.plan(job,ctx,err)
    local p=B.plan(job)
    local page
    local buttons={}
    if p.upgrade_available and type(B.upgrade)=='function' then
        buttons[#buttons+1]={text='改用片段概览',variant='primary',callback=function()
            local called,new_job,upgrade_err=pcall(B.upgrade,job,ctx)
            if not called or not new_job then
                message('未能转换任务',called and upgrade_err or '转换时发生异常；原任务和缓存仍保留。');return
            end
            page:close();U.plan(new_job,ctx)
        end}
    elseif p.ready and ((p.requests_remaining or 0)>0 or not job.result) then
        local label=(p.requests_remaining or 0)==0 and '恢复总结' or (p.requests_done or 0)>0 and '继续分析' or '开始分析'
        buttons[#buttons+1]={text=label,variant='primary',callback=function() page:close();U.run(job,ctx) end}
    end
    if job.result then buttons[#buttons+1]={text='查看总结',callback=function() page:close();U.result(job,ctx) end} end
    if ctx and not p.ready and not p.upgrade_available then buttons[#buttons+1]={text='重新检查材料',callback=function() page:close();U.prepare(ctx) end} end
    buttons[#buttons+1]={text='详细用量',callback=function() U.planDetails(job,p,ctx,err,page) end}
    buttons[#buttons+1]={text='任务列表',callback=function() page:close();U.library() end}
    page=viewer{title='全书逻辑总结 · 分析计划',text=U.planText(job,p,err),buttons=buttons}
    page:show();return page
end

function U.run(job,ctx)
    local remaining=B.plan(job).requests_remaining or 0
    if remaining>0 and not require('ui/network/manager'):isConnected() then toast('请联网后继续；已保存结果和旧任务仍保留。');return U.plan(job,ctx) end
    if remaining>0 and not require('ai').isConfigured() then toast('请先在 Moon 中配置 AI。');return U.plan(job,ctx) end
    local handle,stopped,dialog
    local function pauseFailure(detail)
        local page
        local function body(err)
            return tostring(err or '写入本机进度时发生异常。')..'\n\n后续请求已停止。当前结果与判断仍在内存，请在退出前重试保存；这不会调用 AI。'
        end
        page=viewer{title='暂停进度保存失败',text=body(detail),buttons={
            {text='重试保存',variant='primary',callback=function()
                local called,ok,err=pcall(B.save,job)
                if called and ok then page:close();U.plan(job,ctx)
                else page:setContent{text=body(called and err or '本机保存仍未完成。')} end
            end},
            {text='查看当前任务',callback=function() page:close();U.plan(job,ctx) end},
        }}
        page:show()
    end
    dialog=require('ui.themes.widgets.progress_dialog'):new{
        title='全书逻辑总结',text=job.mode=='overview' and '正在根据目录、引言与章节首尾生成片段概览。' or '正在处理书中材料；已完成部分会保存在本机。',dismissable=false,cancel_text='暂停',
        on_cancel=function()
            stopped=true
            if handle and handle.cancel then
                local called,ok,err=pcall(handle.cancel)
                if not called or ok==false or (ok==nil and err) then
                    pauseFailure(called and err or '写入本机进度时发生异常。')
                    return
                end
            end
            toast('已暂停后续请求；在途请求仍可能计费。可从全书任务列表继续。')
        end,
    }
    local ok,value=pcall(function()
        return dialog:showWhile(B.run,job,function(p) if not stopped then update(dialog,p) end end,function(completed,err)
            if stopped then return end
            dialog:close()
            completed=completed or job
            if err then return U.plan(completed,ctx,err) end
            if completed.result then return U.result(completed,ctx) end
            return U.plan(completed,ctx,'尚未获得完整总结；完成部分已保留。')
        end)
    end)
    if not ok then dialog:close();message('分析未完成','任务发生异常。已保存结果和旧任务仍保留，请从任务列表继续。');return end
    handle=value;return handle
end

function U.thought(job,refresh)
    require('ui.themes.widgets.input'):new{title='我的全书判断',fields={{label='自己的理解、质疑或应用',text=job.thought or '',height=160,hint='理解作者之后，留下自己的判断。'}},ok_text='保留草稿',
        callback=function(value) job.thought=value;if refresh then refresh() end end}:show()
end

function U.result(job,ctx)
    local page
    local function refresh() page:refreshContent() end
    page=require('zhiye.tab_viewer'):new{title='知页 · 全书逻辑总结',
        views={{id='overview',text='全书内容'},{id='framework',text='叙述框架'},{id='conclusions',text='重点结论'}},selected='overview',
        content=function(view) return require('zhiye.card_view').bookContent(job,view) end,
        buttons={
            {text='我的判断',callback=function() U.thought(job,refresh) end},
            {text='保存',variant='primary',callback=function()
                local previous=job.user_saved;job.user_saved=true
                if save(job) then toast('总结与个人判断已保存到本机。') else job.user_saved=previous end
            end},
            {text='更多',callback=function() U.more(job,ctx,refresh) end},
        }}
    page:show();return page
end

function U.more(job,ctx,refresh)
    local items={
        {text='材料与分析进度',callback=function() U.plan(job,ctx) end},
        {text='我的判断',callback=function() U.thought(job,refresh) end},
        {text='导出 Markdown',callback=function()
            if not save(job) then return end
            local file,err=B.export(job)
            message(file and '全书总结已导出' or '导出未完成',file and ('文件保存在：\n\n'..file..'\n\n可复制到 Mac 或 Obsidian。') or err)
        end},
        {text='全书总结与任务',callback=function() U.library() end},
    }
    if ctx then table.insert(items,2,{text='重新检查本书材料',callback=function() U.prepare(ctx) end}) end
    local list=require('ui.themes.widgets.list'):new{title='这份全书总结',centered=true,items=items};list:show();return list
end

function U.library(query)
    local jobs,err=B.list(query)
    if not jobs then return message('无法读取全书任务',err) end
    local items={}
    for _,entry in ipairs(jobs) do
        local id=entry.id
        local status=entry.result and (entry.user_saved and '已保存' or '可查看') or entry.status=='incomplete' and '材料待补齐' or entry.status=='paused' and '已暂停' or '可继续'
        items[#items+1]={text=entry.book or '未命名书籍',mandatory=status,chevron=true,callback=function()
            local job,error=B.get(id)
            if not job then return message('无法读取此任务',error or '任务不存在；原文件未删除。') end
            if job.result then U.result(job) else U.plan(job) end
        end}
    end
    if #items==0 then items[1]={text='还没有全书总结',callback=function() toast('请在书中打开「知页 → 全书逻辑总结」。') end} end
    local list=require('ui.themes.widgets.list'):new{title='知页 · 全书总结与任务',subtitle=#jobs..' 本',items=items}
    list:show();return list
end
return U
