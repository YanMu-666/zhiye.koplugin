-- Read the already-open Moon chapter file. Never sample or fetch another chapter.
local M = require("zhiye.model")
local C = { limit = 120000, file_limit = 2 * 1024 * 1024 }
function C.fromHtml(html)
    local lower, i, inside, closed, images = html:lower(), 1, false, false, false
    local parts = {}
    local function invalid() return nil, "章节文件结构不完整，请先重新打开本章。" end
    while i <= #html do
        local start = html:find("<", i, true)
        if not start then
            if inside then return invalid() end
            break
        end
        if inside then parts[#parts + 1] = html:sub(i, start - 1) end
        if html:sub(start, start + 3) == "<!--" then
            local finish = html:find("-->", start + 4, true)
            if not finish then return invalid() end
            i = finish + 3
        else
            -- A quoted attribute may contain > or </body>; neither ends this tag.
            local j, quote = start + 1, nil
            while j <= #html do
                local ch = html:sub(j, j)
                if quote then if ch == quote then quote = nil end
                elseif ch == '"' or ch == "'" then quote = ch
                elseif ch == ">" then break end
                j = j + 1
            end
            if j > #html then return invalid() end
            local tag = lower:sub(start + 1, j - 1)
            local closing, name = tag:match("^%s*(/?)%s*([%w]+)")
            if name == "script" or name == "style" then
                if closing ~= "/" then
                    local _, finish = lower:find("</" .. name .. "%s*>", j + 1)
                    if not finish then return invalid() end
                    j = finish
                end
            elseif name == "body" then
                if closing == "/" then
                    if not inside then return invalid() end
                    inside, closed = false, true
                    break
                else
                    if inside then return invalid() end
                    inside = true
                end
            elseif inside then
                if name == "img" then images = true end
                if name == "p" or name == "div" or name == "br" or name == "li" or name == "tr"
                    or name == "blockquote" or (name and name:match("^h[1-6]$")) then
                    parts[#parts + 1] = "\n"
                end
            end
            i = j + 1
        end
    end
    if not closed then return invalid() end
    local body, has_images = table.concat(parts), images
    -- Decode only after removing tags: escaped <text> is still book content.
    body = require("utils.text").xmlDecode(body):gsub("\194\160", " ")
    local lines = {}
    for line in body:gmatch("[^\r\n]+") do
        line = M.trim(line:gsub("[ \t]+", " "))
        if line ~= "" then lines[#lines + 1] = line end
    end
    body = table.concat(lines, "\n")
    if body == "" then return nil, "本章没有可提取的文字，暂不支持图片识别。" end
    if #body > C.limit then return nil, "本章超过首版 120 KB 文字上限；未截取、未发送。请改用选段理解。" end
    return body, nil, has_images
end
function C.capture(ui, session, title)
    local id = session and session.identity
    local doc = ui and ui.document
    if not doc or not id or id.chapter_idx == nil then
        return nil, "整章理解目前支持月读按章打开的书源书籍。本地整本 EPUB / PDF 请先使用选段理解。"
    end
    if type(doc.file) ~= "string" or not doc.file:lower():match("%.html?$") then
        return nil, "当前章节不是可读取的 HTML 正文，请使用选段理解。"
    end
    local f = io.open(doc.file, "rb")
    if not f then return nil, "无法读取已打开的章节文件。" end
    local html = f:read(C.file_limit + 1); f:close()
    if not html or #html > C.file_limit then return nil, "章节文件过大；未截取、未发送。" end
    local text, err, images = C.fromHtml(html)
    if not text then return nil, err end
    return { version = 1, scope = "chapter", book = id.book and id.book.title or "未命名书籍",
        chapter = title or "", chapter_idx = id.chapter_idx, source_id = id.source_id or "local",
        stable_id = id.stable_id, path = doc.file, quote = text, has_images = images,
        thought = "", reason = "", stance = "未表态", page = session.page, page_scope = "章内页" }
end
return C
