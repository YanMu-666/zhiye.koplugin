local M = require("zhiye.model")
local Store = require("zhiye.store")
local U = {}
local drafts = {}
local scopes = {}
local generations = setmetatable({}, {__mode="k"})
local function toast(text)
    require("ui.themes.widgets.toast"):new{ text = tostring(text), timeout = 4 }:show()
end
local function viewer(opts) return require("ui.themes.widgets.text_viewer"):new(opts) end
local function failure(title,detail,stage,issue)
    -- Keep errors readable; never log source text, model output, or credentials.
    local ok,log=pcall(require,"utils.log")
    if ok then pcall(log.warn,"zhiye operation failed",stage,issue and issue.code or '',issue and issue.path or '') end
    viewer{title=title,text=tostring(detail or "操作未完成")}:show()
end
function U.save(c)
    local called,ok,err=pcall(Store.save,c)
    if not called then
        failure("保存失败","保存时发生异常，当前内容仍在页面中。请保留此页面，暂勿重启。","save_exception")
        return nil
    end
    if not ok then
        failure("保存失败",tostring(err or "保存未完成").."\n\n当前内容仍在页面中，请保留此页面，暂勿重启。","save_returned_error")
        return nil
    end
    return ok
end
local function hash(c) return require("ffi/sha2").md5(M.key(c)) end

function U.capture(ui, text)
    text = M.trim(text)
    if text == "" then toast("先在书中长按选中一段文字，再点「知页」。"); return end
    if #text > 18000 then toast("这一段太长，请缩小到约 6000 个汉字以内。"); return end
    local Session = require("reader.session")
    local session = Session.current()
    local identity = session and session.identity or {}
    local book = identity.book or {}
    local selected = ui and ui.highlight and ui.highlight.selected_text or {}
    if M.trim(selected.text) ~= text then toast("请从书中选中原文后进入知页。"); return end
    -- EPUB anchors are XPointers; PDF coordinates stay in the snapshot, not in a stringified pointer address.
    local c = { version = 1, book = book.title or "未命名书籍", chapter = Session.chapterTitle() or "",
        source_id = identity.source_id or "local", stable_id = identity.stable_id,
        path = ui and ui.document and ui.document.file or "", chapter_idx = identity.chapter_idx,
        page = session and session.page, quote = text, thought = "", reason = "", stance = "未表态",
        page_scope = identity.chapter_idx and "章内页" or "采录页",
        pos0 = type(selected.pos0) == "string" and selected.pos0 or nil,
        pos1 = type(selected.pos1) == "string" and selected.pos1 or nil,
        pdf_position = type(selected.pos0) == "table" and M.copy(selected.pos0) or nil,
    }
    c.id = hash(c)
    if drafts[c.id] then return drafts[c.id] end
    local old, err = Store.get(c.id)
    if err then toast(err); return end
    c = old or c; drafts[c.id] = c
    return c
end

function U.openSnapshot(c, kind)
    c=M.copy(c);if c.kind~=kind then c.thought="";c.reason="";c.stance="未表态" end;c.kind=kind;c.ai=nil;c.analysis=nil;c.analysis_recovery=nil;c.analysis_partial=nil;c.id=hash(c)
    local old,err=Store.get(c.id)
    if err then toast(err);return end
    return U.openCard(drafts[c.id] or old or c)
end

function U.chapter(ui) return U.readerHome(ui) end

function U.readerHome(ui)
    ui=ui or require("apps/reader/readerui").instance
    local R=require("zhiye.range");local ctx,err=R.context(ui)
    if not ctx then toast(err);return U.home() end
    local key=R.key(ctx);local saved=scopes[key]
    local first,last=ctx.current,ctx.current
    if saved and saved.context.document==ctx.document then first,last=saved.first,saved.last else scopes[key]=nil;saved=nil end
    local function feature(kind)
        local active=scopes[key]
        if active and active.context.document==ctx.document then U.openSnapshot(active.card,kind)
        else U.loadRange(ctx,first,last,function(c) scopes[key]={context=ctx,first=c.range_start,last=c.range_end,card=c};U.openSnapshot(c,kind) end) end
    end
    local list=require("ui.themes.widgets.list"):new{title="知页 · 阅读工具",subtitle=ctx.book,items={
        {text="分析范围",mandatory=saved and saved.card.chapter or R.title(ctx,first,last),chevron=true,callback=function() U.selectRange(ctx) end},
        {text="阅读理解",icon="description",mandatory="原意与逻辑推广",callback=function() feature(nil) end},
        {text="概念总结",icon="search",mandatory="关键概念与原文出处",callback=function() feature("concepts") end},
        {text="逻辑图",icon="account_tree",mandatory="前提、推断与结论",callback=function() feature("graph") end},
        {text="全书逻辑总结",icon="menu_book",mandatory="全书内容、叙述框架与重点结论",callback=function() require("zhiye.book_ui").open(ctx) end},
        {text="我的阅读卡",icon="edit_note",callback=function() U.library() end},
    }}
    list:show();return list
end

function U.selectRange(ctx)
    local R=require("zhiye.range")
    local saved=scopes[R.key(ctx)];local selected={}
    local nodes=ctx.nodes or ctx.toc
    if saved and saved.context.document==ctx.document then
        if saved.card.selected_nodes then
            for _,i in ipairs(saved.card.selected_nodes) do if nodes[i] then selected[i]=true end end
        else
            local raw={}
            if saved.card.selected_indices then for _,i in ipairs(saved.card.selected_indices) do raw[i]=true end
            else for i=saved.first,saved.last do raw[i]=true end end
            for i,node in ipairs(nodes) do
                if (not node.kind or node.kind=="chapter") and raw[node.chapter_index or i] then selected[i]=true end
            end
        end
    else
        for i,node in ipairs(nodes) do
            if (not node.kind or node.kind=="chapter") and (node.chapter_index or i)==ctx.current then selected[i]=true;break end
        end
    end
    local list;local items={}
    local function indices()
        local out={};for i=1,#nodes do if selected[i] then out[#out+1]=i end end;return out
    end
    local function load(use)
        local chosen=indices();if #chosen==0 then toast("请至少勾选一个章节。");return end
        local job,cancelled;local loading
        loading=require("ui.themes.widgets.progress_dialog"):new{title="准备所选章节",text="读取所选章或子节；勾选分卷包含其全部章节，章包含其子节。",dismissable=false,
            on_cancel=function() cancelled=true;if job then job.cancel() end end}
        job=loading:showWhile(ctx.nodes and R.loadNodes or R.loadSelection,ctx,chosen,function(c,err)
            if cancelled then return end;loading:close()
            if not c then toast(err);return end
            if use then
                scopes[R.key(ctx)]={context=ctx,first=c.range_start,last=c.range_end,card=c};list:close();U.readerHome(ctx.ui)
            else viewer{title="所选分析范围 · "..#chosen.." 项",text=M.sourcePreview(c)}:show() end
        end)
    end
    for i,entry in ipairs(nodes) do
        local index=i
        items[#items+1]={text=string.rep("　",math.min(4,math.max(0,(entry.depth or 1)-1)))..entry.title,value=i,checked=not not selected[i]}
    end
    list=require("ui.themes.widgets.list"):new{title="勾选要分析的章节",subtitle="可跨页多选；分卷/章包含子项，重复选择只读取一次",items=items,multi=true,
        on_toggle=function(i,checked,item)
            if checked and #indices()>=R.max_entries then item.checked=false;toast("一次最多选择"..R.max_entries.."项。");return end
            selected[i]=checked or nil
        end,
        header=function(width)
            local Button=require("ui.themes.widgets.button");local Group=require("ui/widget/horizontalgroup")
            return Group:new{
                Button:new{text="清空",width=width*.2,callback=function() selected={};for _,item in ipairs(items) do item.checked=false end;list:refresh() end},
                Button:new{text="预览",width=width*.2,callback=function() load(false) end},
                Button:new{text="使用所选 "..#indices().." 项",width=width*.6,callback=function() load(true) end},
            }
        end}
    list:show();return list
end

function U.loadRange(ctx,first,last,done)
    local job,cancelled,loading=nil,false,nil
    loading=require("ui.themes.widgets.progress_dialog"):new{title="准备所选原文",text="读取所选目录范围；缺失章节将通过现有书源缓存。",dismissable=false,
        on_cancel=function() cancelled=true;if job then job.cancel() end end}
    local R=require("zhiye.range")
    local loader=function(context,a,b,callback)
        if not context.nodes then return R.load(context,a,b,callback) end
        local chosen={}
        for i,node in ipairs(context.nodes) do
            if node.kind=="chapter" and node.chapter_index>=a and node.chapter_index<=b then chosen[#chosen+1]=i end
        end
        return R.loadNodes(context,chosen,callback)
    end
    job=loading:showWhile(loader,ctx,first,last,function(c,err)
        if cancelled then return end
        loading:close()
        if not c then toast(err);return end
        done(c)
    end)
end

function U.demo()
    local c = { version = 1, demo = true, book = "知页体验", chapter = "注意力与安排", source_id = "demo",
        stable_id = "zhiye-original-preview-1", page = 1, path = "", thought = "", reason = "", stance = "未表态",
        quote = "当时间紧张时，人会把注意力集中在眼前最急迫的任务上。这有时能提高短期效率，却也可能使人忽略不紧急但重要的事情。因此，留出缓冲时间并不一定是浪费；它给重新检查轻重缓急留下了余地。" }
    c.id = hash(c)
    local old = Store.get(c.id)
    c = drafts[c.id] or old or c; drafts[c.id] = c
    U.openCard(c)
    return c
end

function U.home(ui)
    local cards, damaged = Store.list()
    local page
    page = viewer{
        title = "知页 · 读懂，再留下",
        text = "阅读，不止是划线\n\n把一句话读清楚，再留下自己的理解。\n\n01  理解选段\n在书里长按选中文字，点「知页」。先看原文，再按需请 AI 梳理主张、理由与跨领域应用。\n\n02  写下自己的话\n原文、AI 参考和个人想法分别保存。理解不等于认同，可以暂不判断。\n\n03  回顾与带走\n已保存 " .. #cards .. " 张阅读卡。随时回顾，也可逐张导出 Markdown。\n\n本机保存 · 手动生成 · 黑白分页"
            .. (damaged > 0 and ("\n\n有 " .. damaged .. " 个损坏文件未载入，原文件已保留。") or ""),
        buttons = {
            { text = "体验一张卡", callback = function() page:close(); U.demo() end },
            { text = "我的阅读卡", variant = "primary", callback = function() page:close(); U.library() end },
            { text = "全书总结", callback = function() require("zhiye.book_ui").library() end },
        },
    }
    page:show()
    return page
end

function U.library(query)
    local cards, damaged = Store.list(query, true)
    local items = {
        { text = "全书总结与未完成任务", icon = "menu_book", chevron = true, callback = function() require("zhiye.book_ui").library(query) end },
        { text = "搜索原文、书名或想法", icon = "search", callback = function()
            require("ui.themes.widgets.input"):new{ title = "搜索阅读卡", fields = {{ text = query or "", hint = "关键词" }},
                callback = function(q) U.library(q) end }:show()
        end },
    }
    for _, card in ipairs(cards) do
        local c = card
        items[#items + 1] = { text = (c.kind=="concepts" and "[概念] " or c.kind=="graph" and "[逻辑图] " or c.scope=="range" and "[范围] " or c.scope == "chapter" and "[本章] " or c.demo and "[演示] " or "") .. c.book .. " · " .. require("utils.text").truncateUtf8((c.scope=="range" or c.scope=="chapter") and c.chapter or c.quote, 90),
            mandatory = c.kind~="concepts" and c.stance or nil, chevron = true, callback = function() local full,err=Store.get(c.id);if not full then toast(err or "卡片不存在");return end;U.openCard(drafts[c.id] or full) end }
    end
    if #cards == 0 then items[#items + 1] = { text = query and "没有匹配的阅读卡" or "还没有卡片，先体验一张", callback = U.demo } end
    local list
    list = require("ui.themes.widgets.list"):new{ title = "知页 · 我的阅读卡", subtitle = #cards .. " 张" .. (damaged > 0 and (" · " .. damaged .. " 个文件损坏") or ""),
        items = items, left_icon = "home", left_callback = function() list:close(); U.home() end }
    list:show()
end

function U.analyze(c, done)
    if not require("ui/network/manager"):isConnected() then toast("未联网；仍可写想法和保存卡片。"); return end
    local AI = require("ai")
    if not AI.isConfigured() then toast("请先在月读设置中配置 AI；知页复用该配置。"); return end
    local generation={}
    generations[c]=generation
    local handle, cancelled = nil, false
    local loading = require("ui.themes.widgets.progress_dialog"):new{
        title = "知页 · " .. (c.kind=="concepts" and "概念总结" or c.kind=="graph" and "逻辑图" or "阅读理解"), text = c.kind=="graph" and "正在根据原文生成逻辑图…" or "正在梳理原意与逻辑推广…", dismissable = false,
        on_cancel = function() cancelled = true; if handle then handle.cancel() end end,
    }
    local reading_budget=(c.scope=="chapter" or c.scope=="range") and 6000 or 4000
    local options={max_tokens=c.kind and 4500 or reading_budget,timeout=#c.quote>120000 and 600 or 120,stream=false}
    local function finish(value,err)
        if cancelled or generations[c]~=generation then return end
        loading:close()
        local result, invalid,issue,recovery,partial
        if c.kind then
            local Analysis=require("zhiye.analysis")
            result,invalid,issue=Analysis.validate(c.kind,Analysis.prepare(c.kind,value,c),c,true)
            if not err and not result and issue and issue.code=="quote_mismatch" then
                local corrections
                result,invalid,issue,corrections=Analysis.recoverEvidence(c.kind,value,c)
                if result and corrections and #corrections>0 then
                    recovery={version=1,at=os.time(),corrections=corrections,original_result=M.copy(value)}
                end
            end
            if not err and not result and c.kind=="graph" then
                result,invalid,issue,partial=Analysis.partialGraph(value,c)
                if result then recovery=nil end
            end
        else result,invalid=M.analysis(value,true) end
        if not result then
            local note="\n\n本次结果未采用，原卡片与个人笔记保留。"
            if not err and type(value)=="table" then
                local called,saved=pcall(Store.recordFailure,c,value,issue or {code='understanding_fields',path='result'})
                if called and saved then note=note.."\n本次失败结果已留在本机，可离线排查，无需反复生成。" end
            end
            failure("生成未完成",tostring(err or invalid)..note,err and "generation_request_or_decode" or "generation_validation",issue)
            return
        end
        local function adopt()
            if cancelled or generations[c]~=generation then return end
            if c.kind then c.analysis=result;c.analysis_recovery=recovery;c.analysis_partial=partial else c.ai=result end
            c.ai_generated_at = os.time()
            if done then done() end
        end
        if partial and c.analysis then
            local prompt
            prompt=viewer{title="新结果仅部分可用",text=M.partialNote{analysis=result,analysis_partial=partial}
                .."\n\n原图和个人笔记仍保留。选择查看后，点保存才会写入卡片并保留旧图历史。",buttons={
                {text="保留原图",callback=function() prompt:close() end},
                {text="查看部分结果",callback=function() prompt:close();adopt() end},
            }}
            prompt:show();return
        end
        adopt()
    end
    local messages
    if c.kind=="graph" then
        messages=require("zhiye.analysis").reviewMessages(c,nil)
    else messages=M.messages(c) end
    handle=loading:showWhile(AI.jsonExtract,messages,options,finish)
    return { cancel = function() cancelled = true; if handle then handle.cancel() end; loading:close() end }
end

function U.stance(c, refresh)
    local items={}
    for _,name in ipairs({"未表态","认同","部分认同","不认同","暂不判断"}) do
        local value=name
        items[#items+1]={text=value,checked=c.stance==value,callback=function()
            c.stance=value;refresh()
            require("ui.themes.widgets.input"):new{title=value=="部分认同" and "采用哪一部分？" or "评价理由（可选）",
                fields={{text=c.reason,height=100,hint="写明范围、理由或待核对的事实"}},callback=function(reason) c.reason=reason;refresh() end}:show()
        end}
    end
    require("ui.themes.widgets.list"):new{title="理解不等于认同",centered=true,items=items}:show()
end
function U.thought(c, refresh)
    require("ui.themes.widgets.input"):new{title="用自己的话说",fields={{label="我的理解（可选）",text=c.thought,height=150,hint="我怎样理解？还有什么疑问？"}},ok_text="保留草稿",
        callback=function(value) c.thought=value;refresh() end}:show()
end
local function generationLabel(c)
    return c.kind=="concepts" and "生成概念" or c.kind=="graph" and "生成逻辑图" or c.scope=="range" and "理解范围" or c.scope=="chapter" and "理解本章" or "理解选段"
end
function U.openCard(c)
    drafts[c.id]=c
    if not c.kind then
        local page
        local function refresh()
            page.buttons=page.readingButtons()
            page:refreshContent()
        end
        local function buttons()
            local items={}
            if not c.ai then items[#items+1]={text=generationLabel(c),variant="primary",callback=function() U.analyze(c,refresh) end} end
            items[#items+1]={text="写想法",callback=function() U.thought(c,refresh) end}
            items[#items+1]={text="保存",variant=c.ai and "primary" or nil,callback=function() if U.save(c) then toast("已保存到「知页 → 我的阅读卡」") end end}
            items[#items+1]={text="更多",callback=function() U.more(c,refresh) end}
            return items
        end
        page=require("zhiye.tab_viewer"):new{title="知页 · 阅读理解",views={{id="author",text="读懂作者"},{id="transfer",text="逻辑推广"}},selected="author",
            content=function(view) return require("zhiye.card_view").content(c,view) end,buttons=buttons()}
        page.readingButtons=buttons
        page:show();return page
    end
    local page
    local function exists() return c.ai or c.analysis end
    local function primary() return exists() and (c.kind=="concepts" and "重新生成" or "我的立场") or generationLabel(c) end
    local function refresh()
        page.buttons[1].text=primary()
        page:setContent(require("zhiye.card_view").content(c))
    end
    local content=require("zhiye.card_view").content(c)
    page=viewer{title="知页 · "..(c.kind=="concepts" and "概念总结" or c.kind=="graph" and "逻辑图" or "阅读理解"),text=content.text,html=content.html,css=content.css,buttons={
        {text=primary(),callback=function() if exists() and c.kind~="concepts" then U.stance(c,refresh) else U.analyze(c,refresh) end end},
        {text=c.kind=="graph" and "查看逻辑图" or "写想法",callback=function()
            if c.kind=="graph" then if c.analysis then require("zhiye.diagram").show(c) else toast("请先生成逻辑图。") end else U.thought(c,refresh) end
        end},
        {text="保存",variant="primary",callback=function() if U.save(c) then toast("已保存到「知页 → 我的阅读卡」") end end},
        {text="更多",callback=function() U.more(c,refresh) end},
    }};page:show();return page
end
function U.more(c,refresh)
    local items={
        {text=(c.ai or c.analysis) and (c.kind and "重新生成" or "再理解") or generationLabel(c),callback=function() U.analyze(c,refresh) end},
        {text="写想法",callback=function() U.thought(c,refresh) end},
        {text="导出 Markdown",callback=function()
            if not U.save(c) then return end
            local err
            local file;file,err=Store.export(c)
            viewer{title=file and "已导出阅读卡" or "导出失败",text=file and ("文件保存在：\n\n"..file.."\n\n可复制到Mac或Obsidian。") or tostring(err)}:show()
        end},
        {text=(c.scope=="range" or c.scope=="chapter") and "查看范围" or "查看原文",callback=function() viewer{title="原文 · "..(c.chapter or c.book),text=M.sourcePreview(c)}:show() end},
        {text="我的阅读卡",callback=function() U.library() end},
    }
    if require("zhiye.card_view").needsAuthorPreview(c) then
        table.insert(items,1,{text="完整作者说明",callback=function()
            local content=require("zhiye.card_view").fullAuthorContent(c)
            viewer{title="完整作者说明",html=content.html,text=content.text,css=content.css}:show()
        end})
    end
    if not c.kind and c.ai and M.trim(c.ai.reason)~="" then
        items[#items+1]={text="完整论证说明",callback=function()
            local content=require("zhiye.card_view").fullReasonContent(c)
            viewer{title="完整论证说明",html=content.html,text=content.text,css=content.css}:show()
        end}
    end
    if c.kind~="concepts" then
        table.insert(items,2,{text="我的立场",callback=function() U.stance(c,refresh) end})
    end
    if c.analysis and c.analysis_partial then
        items[#items+1]={text="未采用的推导",callback=function()
            viewer{title="部分结果 · 未采用的推导",text=M.partialDetails(c)}:show()
        end}
    end
    if c.analysis and c.analysis_recovery then
        items[#items+1]={text="引用校正记录",callback=function()
            local lines={M.recoveryNote(c),"仅修正同一原文分节内相邻段落的唯一逐字引文；没有重新调用AI。"}
            for _,v in ipairs(c.analysis_recovery.corrections) do
                lines[#lines+1]=v.path.."："..v.from.." → "..v.to
            end
            viewer{title="引用校正记录",text=table.concat(lines,"\n\n")}:show()
        end}
    end
    if not c.kind then
        items[#items+1]={text="用此范围总结概念",callback=function() U.openSnapshot(c,"concepts") end}
        items[#items+1]={text="用此范围绘制逻辑图",callback=function() U.openSnapshot(c,"graph") end}
    end
    require("ui.themes.widgets.list"):new{title="这张阅读卡",centered=true,items=items}:show()
end
return U
