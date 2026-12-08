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
    if not ctx then return message('请先打开本书','在本书「知页 → 全书逻辑总结」中重新检查材料。已完成的章节提炼会按正文版本复用。') end
    local handle,stopped,dialog
    dialog=require('ui.themes.widgets.progress_dialog'):new{
        title='检查全书材料',text='逐章检查完整文字与目录边界，此阶段不请求 AI。',dismissable=false,cancel_text='停止检查',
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
    local lines={'《'..tostring(job.book or '未命名书籍')..'》',
        plan.coverage_text or job.coverage_text or '材料覆盖情况待确认。',
        '\n模型：'..tostring(plan.model or '未配置'),
        '已取得材料：'..tostring(plan.materials_loaded or 0)..' / '..tostring(plan.materials_total or 0),
        '分析请求：预计 '..tostring(plan.requests_total or 0)..' 次，已完成 '..tostring(plan.requests_done or 0)..' 次，尚需 '..tostring(plan.requests_remaining or 0)..' 次。',
        string.format('原文输入量：约 %.1f KiB（UTF-8 字节，非 token 数）。',(plan.input_bytes or 0)/1024),
        '每次最大输出：'..tostring(plan.output_tokens_per_request or '由 Moon 配置')..' tokens。',
        '\n开始后，将材料发送给 Moon 中配置的 AI 服务。价格未确定，不显示金额估计。',
        plan.retry_note or 'Moon 的接口兼容与输出截断处理可能额外重试，因此实际请求数可能多于计划。',
        '\n完成的章节与任务进度自动保留。暂停会停止后续请求，已经发送的请求仍可能计费。'}
    if err or plan.error then lines[#lines+1]='\n当前未完成：'..tostring(err or plan.error) end
    if not plan.ready then lines[#lines+1]='\n材料或模型检查未通过，暂不发送 AI 请求。' end
    return table.concat(lines,'\n')
end

function U.plan(job,ctx,err)
    local p=B.plan(job)
    local page
    local buttons={}
    if p.ready and ((p.requests_remaining or 0)>0 or not job.result) then
        local label=(p.requests_remaining or 0)==0 and '恢复总结' or (p.requests_done or 0)>0 and '继续分析' or '开始分析'
        buttons[#buttons+1]={text=label,variant='primary',callback=function() page:close();U.run(job,ctx) end}
    end
    if job.result then buttons[#buttons+1]={text='查看总结',callback=function() page:close();U.result(job,ctx) end} end
    if ctx then buttons[#buttons+1]={text='重新检查材料',callback=function() page:close();U.prepare(ctx) end} end
    buttons[#buttons+1]={text='任务列表',callback=function() page:close();U.library() end}
    page=viewer{title='全书逻辑总结 · 分析计划',text=U.planText(job,p,err),buttons=buttons}
    page:show();return page
end

function U.run(job,ctx)
    local remaining=B.plan(job).requests_remaining or 0
    if remaining>0 and not require('ui/network/manager'):isConnected() then toast('请联网后继续；已完成章节仍保留。');return U.plan(job,ctx) end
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
        title='全书逻辑总结',text='逐章提炼后综合；已完成部分会保存在本机。',dismissable=false,cancel_text='暂停',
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
    if not ok then dialog:close();message('分析未完成','任务发生异常。已完成章节仍保留，请从任务列表继续。');return end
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
