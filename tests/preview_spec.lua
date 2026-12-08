local A = require("support.assert")
local plugin = assert(os.getenv("ZHIYE_PLUGIN"))
package.path = plugin .. "/?.lua;" .. package.path
package.loaded.json = require("support.json_stub")
local M = require("zhiye.model")
local S = require("zhiye.store")
local ffi = require("ffi")
ffi.cdef[[int getpid(void);]]
local sandbox = require("support.config").dir() .. "/zhiye-spec-" .. tostring(os.time()) .. "-" .. tostring(ffi.C.getpid())
S.root = function() return sandbox end
local cases = 0
local orig_true, orig_false = A.is_true, A.is_false
local function truth(v) return not not v end
A.is_true = function(v, msg) return orig_true(truth(v), msg) end
A.is_false = function(v, msg) return orig_false(truth(v), msg) end
local function test(name, fn) fn(); cases = cases + 1; print("PASS " .. name) end
local function card(id)
    return { version = 1, id = id or string.rep("a", 32), source_id = "local", stable_id = "book-1", chapter_idx = 1,
        book = "中文书", chapter = "第一章", path = "/books/中文.epub", quote = "这是原文，不是我的想法。", thought = "", stance = "未表态", reason = "", pos0 = "x1", pos1 = "x2", page = 3 }
end
local good = { claim = "主张", reason = "理由", transfer = "跨领域应用", question = "问题？" }
test("F01 missing directory is an empty library", function() A.eq(#S.list(), 0) end)
test("F02 no AI needed to save and reopen quote", function() A.is_true(S.save(card())); A.eq(S.get(card().id).quote, card().quote) end)
test("F03 same card updates without duplication", function() local c = card(); c.thought = "自己的理解"; A.is_true(S.save(c)); A.eq(#S.list(), 1); A.eq(S.get(c.id).thought, c.thought) end)
test("F04 cross-book identity cannot overwrite", function() local c = card(); c.stable_id = "other"; A.is_false(S.save(c)); A.eq(S.get(c.id).stable_id, "book-1") end)
test("F05 book and source isolation", function() local c = card(); local d = M.copy(c); d.source_id = "weread"; A.is_false(M.key(c) == M.key(d)) end)
test("F06 repagination retains anchor identity", function() local c = card(); local d = M.copy(c); d.page = 999; A.eq(M.key(c), M.key(d)) end)
test("F07 same sentence at another anchor differs", function() local c = card(); local d = M.copy(c); d.pos0 = "x3"; A.is_false(M.key(c) == M.key(d)) end)
test("F08 search own thought and Chinese book", function() A.eq(#S.list("自己的"), 1); A.eq(#S.list("中文"), 1); A.eq(#S.list("missing"), 0) end)
test("F09 AI is separate from personal thought", function() local c = S.get(card().id); c.ai = M.copy(good); A.is_true(S.save(c)); A.eq(S.get(c.id).thought, "自己的理解") end)
test("F10 regeneration retains previous AI", function() local c = S.get(card().id); c.ai.claim = "新版主张"; A.is_true(S.save(c)); local saved = S.get(c.id); A.eq(#saved.ai_history, 1); A.eq(saved.ai_history[1].ai.claim, "主张") end)
test("F11 repeated save does not duplicate history", function() A.is_true(S.save(S.get(card().id))); A.eq(#S.get(card().id).ai_history, 1) end)
test("F12 invalid JSON result is rejected", function() A.is_nil(M.analysis("not json")); A.is_nil(M.analysis({ claim = "x" })) end)
test("F13 missing and excessively long fields rejected", function() local c = M.copy(good); c.reason = " "; A.is_nil(M.analysis(c)); c.reason = string.rep("x", 12001); A.is_nil(M.analysis(c)) end)
test("F14 malformed stored fields rejected", function() local c = card(); c.ai = { claim = "only" }; A.is_false(M.valid(c)); c.ai = nil; c.updated_at = {}; A.is_false(M.valid(c)) end)
test("F15 damaged file retained and not overwritten", function()
    local id = string.rep("b", 32); A.is_true(S.atomic(sandbox .. "/cards/" .. id .. ".json", "{broken")); A.is_nil(S.get(id));
    local list, damaged = S.list(); A.eq(#list, 1); A.eq(damaged, 1); A.is_false(S.save(card(id)))
end)
test("F16 invalid id cannot escape directory", function() local c = card("../escape"); A.is_false(S.save(c)); A.is_false(pcall(S.get, "../escape")) end)
test("F17 export retains author AI reader separation", function()
    local c = S.get(card().id); local file = assert(S.export(c)); local f = assert(io.open(file)); local text = f:read("*a"); f:close()
    for _, s in ipairs({ "## 原文", "## AI 参考", "## 我的理解", "自己的理解", "x1", "x2", c.quote }) do A.is_true(text:find(s, 1, true)) end
end)
test("F18 write failure preserves saved data", function()
    local old = os.rename; os.rename = function() return nil, "disk error" end
    local c = S.get(card().id); c.thought = "should not be persisted"; local ok = S.save(c); os.rename = old
    A.is_false(ok); A.eq(S.get(c.id).thought, "自己的理解")
end)
test("F19 no model call needed for body and stance", function() local c = card(); c.stance = "暂不判断"; A.is_true(M.body(c):find("暂不判断",1,true)); A.is_true(M.body(c):find("尚未生成",1,true)) end)
test("F20 prompt includes only selected scope", function()
    local c = card(); c.thought = "private thought not sent"; local messages = M.messages(c)
    A.is_true(messages[2].content:find(c.quote,1,true)); A.is_false(messages[2].content:find(c.thought,1,true)); A.eq(#messages,2)
end)
test("F21 descriptor is lazy and actions have legal scope", function()
    local d = dofile(plugin .. "/moon_source.lua"); A.eq(d.provides.source, false); A.eq(d.id, "ext.zhiye")
    A.eq(d.api, 1); A.eq(d.moon, "0.8.10"); A.eq(type(d.provides.home_widgets[1].build), "function")
    A.eq(type(d.provides.features.setting.entries), "function"); A.eq(type(d.provides.features.lookup.actions), "function")
    for _, a in ipairs(d.provides.features.panel.actions()) do A.is_true(a.scope == "reader" or a.scope == "desktop") end
    A.eq(type(d.provides.features.hooks.onReaderReady), "function")
end)
local connected, configured, calls, deliver, cancel_count = true, true, 0, nil, 0
package.loaded["ui/network/manager"] = { isConnected = function() return connected end }
package.loaded.ai = { isConfigured = function() return configured end, jsonExtract = function(_messages, _opts, cb)
    calls = calls + 1; deliver = cb; return { cancel = function() cancel_count = cancel_count + 1 end }
end }
package.loaded["ui.themes.widgets.toast"] = { new = function(_, opts) return { show = function() end } end }
package.loaded["ui.themes.widgets.text_viewer"] = { new = function(_, opts) opts.show=function() end;return opts end }
package.loaded["ui.themes.widgets.progress_dialog"] = { new = function(_, opts)
    opts.showWhile = function(_, fn, ...) return fn(...) end; opts.close = function() end; return opts
end }
local U = require("zhiye.ui")
test("F22 offline keeps card and avoids requests", function() connected = false; local c = card(); U.analyze(c); A.eq(calls, 0); A.is_nil(c.ai); connected = true end)
test("F23 missing AI configuration avoids requests", function() configured = false; U.analyze(card()); A.eq(calls,0); configured = true end)
test("F24 cancellation ignores late callback", function()
    local c = card(); local changed = false; local job = U.analyze(c, function() changed = true end); job.cancel(); deliver(good)
    A.eq(cancel_count,1); A.is_nil(c.ai); A.is_false(changed)
end)
test("F25 malformed response preserves existing AI and thought", function()
    local c = card(); c.ai = M.copy(good); c.thought = "保留"; U.analyze(c); deliver({ claim = "坏结果" })
    A.eq(c.ai.claim,"主张"); A.eq(c.thought,"保留")
end)
test("F26 result remains draft until explicit save", function()
    local c = card(string.rep("c",32)); U.analyze(c); deliver(good); A.eq(c.ai.claim,"主张"); A.is_nil(S.get(c.id))
end)
test("F27 PDF repeated sentence at two coordinates stays separate", function()
    local c = card(); c.pos0=nil; c.pos1=nil; c.pdf_position={page=3,x=10,y=20}
    local d = M.copy(c); d.pdf_position.x=300; A.is_false(M.key(c)==M.key(d))
    d.pdf_position.x=10; d.pdf_position.y=400; A.is_false(M.key(c)==M.key(d))
    d.pdf_position.y=20; A.eq(M.key(c),M.key(d)); A.is_true(M.valid(c))
end)
test("F28 export rejects invalid ID directly", function() A.is_nil(S.export(card("../escape"))) end)
test("F29 edited dictionary query cannot be attributed to original", function()
    local d=dofile(plugin .. "/moon_source.lua");local a=d.provides.features.lookup.actions()[1]
    local ctx={text="original",from_highlight=true,ui={highlight={selected_text={text="original"}}}}
    A.is_true(a.available(ctx));ctx.text="edited";A.is_false(a.available(ctx));ctx.text="original";ctx.from_highlight=false;A.is_false(a.available(ctx))
end)
test("F30 original-text search remains available", function() A.eq(#S.list("不是我的想法"),1) end)
test("F31 successful reading keeps dual views and moves stance into more", function()
    package.loaded["zhiye.tab_viewer"] = { new=function(_, opts)
        opts.show=function() end
        opts.refreshContent=function(self) local content=self.content(self.selected);self.text=content.text;self.html=content.html end
        opts:refreshContent()
        return opts
    end }
    local c=card(string.rep("d",32)); local page=U.openCard(c)
    A.eq(page.buttons[1].text,"理解选段");page.buttons[1].callback();deliver(good)
    A.eq(page.buttons[1].text,"写想法");A.eq(#page.buttons,3);A.eq(#page.views,2)
    A.is_true(page.text:find("作者说了什么",1,true));A.is_false(page.text:find("逻辑推广 · AI 延伸",1,true))
    package.loaded['zhiye.tab_viewer']=nil
end)
local C = require("zhiye.chapter")
test("F32 chapter parser covers first middle and final text without sampling", function()
    local t = assert(C.fromHtml('<html><head>NOT BODY</head><body><p>FIRST</p><p>' .. string.rep('中',15000) .. '</p><p>LAST</p></body></html>'))
    A.is_true(t:find('FIRST',1,true));A.is_true(t:find('LAST',1,true));A.is_true(#t>45000);A.is_false(t:find('NOT BODY',1,true))
end)
test("F33 markup and scripts removed but escaped literal preserved", function()
    local t,err,images=C.fromHtml('<body><style>bad-css</style><script>bad-js</script><p>A<em>B</em>&lt;literal&gt;&amp;&#20013;</p><img src="x"/></body>')
    A.eq(t,'AB<literal>&中');A.is_nil(err);A.is_true(images)
end)
test("F34 oversized chapter rejected rather than truncated", function()
    local t,err=C.fromHtml('<body>'..string.rep('x',C.limit+1)..'</body>');A.is_nil(t);A.is_true(err:find('未截取',1,true))
end)
test("F35 incomplete and image-only chapters rejected", function()
    A.is_nil(C.fromHtml('<body>no end'));A.is_nil(C.fromHtml('<body><img src="x"/></body>'))
end)
test("F36 whole-book file is not mislabeled as chapter", function()
    local c,err=C.capture({document={file='/x.epub'}},{identity={source_id='local'}},'title')
    A.is_nil(c);A.is_true(err:find('本地整本',1,true))
end)
test("F37 chapter snapshot stable across pages distinct from excerpt and next chapter", function()
    local c=card();c.scope='chapter';local d=M.copy(c);d.page=100;d.pos0='changed';A.eq(M.key(c),M.key(d))
    d.scope=nil;A.is_false(M.key(c)==M.key(d));d.scope='chapter';d.chapter_idx=2;A.is_false(M.key(c)==M.key(d))
end)
test("F38 chapter display and prompt state complete text with image limits", function()
    local c=card();c.scope='chapter';c.has_images=true
    A.is_true(M.messages(c)[2].content:find('本章完整文字',1,true));A.is_true(M.messages(c)[2].content:find(c.quote,1,true))
    A.is_false(M.body(c):find(c.quote,1,true));A.is_true(M.body(c):find('图片内容未识别',1,true));A.is_true(M.markdown(c):find(c.quote,1,true))
end)
test("F39 reader panel opens current chapter directly", function()
    local d=dofile(plugin..'/moon_source.lua');local old=U.chapter;local seen
    U.chapter=function(ui) seen=ui end;local ui={};d.provides.features.panel.actions()[2].run({ui=ui});U.chapter=old;A.eq(seen,ui)
end)
test("F40 chapter AI cancellation cannot change excerpt card", function()
    local c=card();c.scope='chapter';local excerpt=card();local job=U.analyze(c);job.cancel();deliver(good)
    A.is_nil(c.ai);A.is_nil(excerpt.ai)
end)
test("F41 chapter capture reads complete local file with stable identity", function()
    local path=sandbox..'/chapter.html';assert(S.atomic(path,'<body><p>开始</p><p>结束</p></body>'))
    local c=assert(C.capture({document={file=path}},{page=2,identity={chapter_idx=7,stable_id='b',source_id='weread',book={title='书'}}},'章'))
    A.eq(c.quote,'开始\n结束');A.eq(c.chapter_idx,7);A.eq(c.scope,'chapter');A.eq(c.chapter,'章')
end)
test("F42 script and comment body markers cannot truncate the chapter", function()
    for _,middle in ipairs({'<script>var x="</body>";</script>','<!-- </body> -->','<style>x:after{content:"</body>"}</style>'}) do
        A.eq(C.fromHtml('<body><p>开始</p>'..middle..'<p>结束</p></body>'),'开始\n结束')
    end
end)
test("F43 quoted attributes and compact images are parsed safely", function()
    local t,err,images=C.fromHtml([[<body data-x='</body>'><p title="a > b">开始<img/></p><p>结束</p></body>]])
    A.eq(t,'开始\n结束');A.is_nil(err);A.is_true(images)
end)
test("F44 reading prompts keep scope without short artificial word limits", function()
    local c=card();c.scope='chapter';local t=M.messages(c)[1].content
    A.is_false(t:find('总计不超过 700',1,true));A.is_false(t:find('450',1,true));A.is_false(t:find('选段',1,true));A.is_false(t:find('本段',1,true))
    c.scope=nil;A.is_false(M.messages(c)[1].content:find('总计不超过 450',1,true))
end)
test("F45 changed chapter text is a new snapshot preserving previous notes", function()
    local c=card(string.rep('e',32));c.scope='chapter';c.thought='旧想法';assert(S.save(c))
    local d=M.copy(c);d.quote='修订正文';A.is_false(M.key(c)==M.key(d));A.is_false(S.save(d));A.eq(S.get(c.id).thought,'旧想法')
    d.id=string.rep('2',32);d.thought='新快照';assert(S.save(d));A.eq(S.get(d.id).quote,'修订正文');A.eq(S.get(c.id).quote,c.quote);A.eq(S.get(c.id).thought,'旧想法')
end)
test("F46 exact text boundary accepted and oversized file refused", function()
    A.eq(#assert(C.fromHtml('<body>'..string.rep('x',C.limit)..'</body>')),C.limit)
    local path=sandbox..'/large.html';assert(S.atomic(path,string.rep('x',C.file_limit+1)))
    local c,err=C.capture({document={file=path}},{identity={chapter_idx=1}},'章');A.is_nil(c);A.is_true(err:find('未截取',1,true))
end)
test("F47 two requests keep callbacks bound to their own cards", function()
    local c=card();c.scope='chapter';local d=card();local job=U.analyze(c);local chapter_cb=deliver
    U.analyze(d);local excerpt_cb=deliver;job.cancel();chapter_cb(good);excerpt_cb(good)
    A.is_nil(c.ai);A.eq(d.ai.claim,'主张')
end)
test("F48 chapter save reopen export preserves snapshot scope and AI", function()
    local c=card(string.rep('f',32));c.scope='chapter';c.ai=M.copy(good);assert(S.save(c));local saved=assert(S.get(c.id))
    A.eq(saved.scope,'chapter');A.eq(saved.quote,c.quote);A.eq(saved.ai.claim,'主张')
    local path=assert(S.export(saved));local f=assert(io.open(path));local text=f:read('*a');f:close()
    A.is_true(text:find('本章完整文字',1,true));A.is_true(text:find(c.quote,1,true))
end)
test("F49 unfinished raw script is refused not silently omitted", function()
    A.is_nil(C.fromHtml('<body>start<script>bad</body>'))
    A.is_nil(C.fromHtml('<body>start<!-- bad</body>'))
end)
test("F50 new generation requires transfer and cannot relabel old boundary", function()
    local old={claim='主张',reason='理由',boundary='旧条件',question='问题'}
    A.is_true(M.analysis(old));A.is_nil(M.analysis(old,true));A.is_true(M.analysis(good,true))
    local c=card();c.ai=old;A.is_true(M.valid(c));local body=M.body(c)
    A.is_false(body:find('旧条件',1,true));A.is_false(body:find('条件与未说明处',1,true));A.is_true(body:find('尚未生成逻辑推广',1,true))
end)
test("F51 both prompts request grounded transfer explicitly separate from author", function()
    for _,scope in ipairs({'selection','chapter'}) do
        local c=card();if scope=='chapter' then c.scope=scope end
        local text=M.messages(c)[1].content
        A.is_true(text:find('transfer',1,true));A.is_true(text:find('其他领域',1,true));A.is_true(text:find('不冒充作者观点',1,true));A.is_false(text:find('boundary',1,true));A.is_true(text:find('必须保留原文的条件',1,true));A.is_true(text:find('不得归到作者名下',1,true))
    end
end)
test("F52 new transfer is displayed and exported under its own heading", function()
    local c=card();c.ai=M.copy(good)
    for _,text in ipairs({M.body(c),M.markdown(c)}) do
        A.is_true(text:find('逻辑推广 · AI 延伸',1,true));A.is_true(text:find('跨领域应用',1,true));A.is_false(text:find('条件与未说明处',1,true))
    end
end)
test("F53 migrating a legacy saved AI keeps notes and old analysis history", function()
    local c=card(string.rep('1',32));c.ai={claim='主张',reason='理由',boundary='旧条件',question='问题？'};c.thought='我的想法';assert(S.save(c))
    c.ai=M.copy(good);assert(S.save(c));local saved=assert(S.get(c.id))
    A.eq(saved.thought,'我的想法');A.eq(saved.ai.transfer,'跨领域应用');A.eq(saved.ai_history[1].ai.boundary,'旧条件')
    c.ai.transfer='新应用';assert(S.save(c));saved=assert(S.get(c.id));A.eq(#saved.ai_history,2);A.eq(saved.ai_history[2].ai.transfer,'跨领域应用')
end)
print("FUNCTIONAL CASES: " .. cases .. "/" .. cases)
