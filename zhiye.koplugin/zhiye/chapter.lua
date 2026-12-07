-- Read the already-open Moon chapter file. Never sample or fetch another chapter.
local M = require("zhiye.model")
local C = { limit = 3 * 1024 * 1024, max_entries = 2048, file_limit = 16 * 1024 * 1024 }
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
    if #body > C.limit then return nil, "正文超过 3 MiB 上限；未截取、未发送。请缩小范围。" end
    return body, nil, has_images
end

-- Scan actual HTML elements, never title-looking text in scripts, comments or
-- attributes. Positions remain byte offsets into the original file.
local function normalized(text)
    return M.trim(require('utils.text').xmlDecode(text):gsub('\194\160', ' '):gsub('%s+', ' '))
end
local function elementId(tag)
    local i = (tag:find('^%s*[%w]+%s*') or 0)
    local _, last = tag:find('^%s*[%w]+%s*')
    i = (last or 0) + 1
    while i <= #tag do
        local a, b, name = tag:find('^%s*([%w_:%-]+)', i)
        if not a then break end
        i = b + 1
        local _, space = tag:find('^%s*', i); i = (space or i - 1) + 1
        if tag:sub(i,i) == '=' then
            i = i + 1
            local _, ws = tag:find('^%s*', i); i = (ws or i - 1) + 1
            local quote, value = tag:sub(i,i)
            if quote == '"' or quote == "'" then
                local finish = tag:find(quote, i + 1, true)
                if not finish then return nil end
                value = tag:sub(i + 1, finish - 1); i = finish + 1
            else
                local finish = tag:find('[%s>]', i) or (#tag + 1)
                value = tag:sub(i, finish - 1); i = finish
            end
            if name:lower() == 'id' then return require('utils.text').xmlDecode(value) end
        end
    end
end
function C.htmlIndex(html)
    if type(html) ~= 'string' or #html > C.file_limit then return nil, '章节 HTML 超过 16 MiB 上限。' end
    local lower, i, inside, heading = html:lower(), 1, false, nil
    local out = { ids = {}, headings = {} }
    local function invalid() return nil, '章节 HTML 边界不完整，无法精确选取子节。' end
    while i <= #html do
        local start = html:find('<', i, true)
        if not start then break end
        if heading then heading.parts[#heading.parts+1] = html:sub(i,start-1) end
        if html:sub(start,start+3) == '<!--' then
            local finish = html:find('-->',start+4,true)
            if not finish then return invalid() end
            i = finish + 3
        else
            local j, quoted = start + 1, nil
            while j <= #html do
                local ch = html:sub(j,j)
                if quoted then if ch == quoted then quoted = nil end
                elseif ch == '"' or ch == "'" then quoted = ch
                elseif ch == '>' then break end
                j = j + 1
            end
            if j > #html then return invalid() end
            local raw = html:sub(start+1,j-1)
            local closing, name = raw:lower():match('^%s*(/?)%s*([%w]+)')
            if name == 'script' or name == 'style' then
                if closing ~= '/' then
                    local _, finish = lower:find('</'..name..'%s*>',j+1)
                    if not finish then return invalid() end
                    j = finish
                end
            elseif name == 'body' then
                if closing == '/' then
                    if not inside or heading then return invalid() end
                    out.body_end = start
                    return out
                end
                if inside then return invalid() end
                inside = true; out.body_start = j + 1
            elseif inside then
                if closing ~= '/' then
                    local id = elementId(raw)
                    if id and id ~= '' then
                        out.ids[id] = out.ids[id] or {}; table.insert(out.ids[id], start)
                    end
                end
                if name and name:match('^h[1-6]$') then
                    if closing == '/' then
                        if not heading or heading.tag ~= name then return invalid() end
                        heading.title = normalized(table.concat(heading.parts)); heading.parts = nil
                        out.headings[#out.headings+1] = heading; heading = nil
                    else
                        if heading then return invalid() end
                        heading = {tag=name, start=start, parts={}}
                    end
                elseif heading and (name=='br' or name=='p' or name=='div') then
                    heading.parts[#heading.parts+1]=' '
                end
            end
            i = j + 1
        end
    end
    return invalid()
end
-- One hierarchy contract for both visible nodes and extraction boundaries.
-- Missing/invalid values inherit the shallowest valid peer (or level 1).
function C.anchorDepths(anchors)
    local depths, shallow = {}, nil
    for i,a in ipairs(anchors or {}) do
        local d=tonumber(a.depth)
        if d and d==d and d>0 and d<math.huge and d%1==0 then
            depths[i]=d;shallow=shallow and math.min(shallow,d) or d
        end
    end
    shallow=shallow or 1
    for i in ipairs(anchors or {}) do depths[i]=depths[i] or shallow end
    return depths, shallow
end
function C.anchorRanges(html, anchors)
    local index, err = C.htmlIndex(html)
    if not index then return nil, err end
    local ranges, previous = {}, index.body_start - 1
    local depths=C.anchorDepths(anchors)
    for i, anchor in ipairs(anchors or {}) do
        local matches = {}
        if type(anchor.id)=='string' and anchor.id~='' then
            matches = index.ids[anchor.id] or {}
        else
            local title = normalized(anchor.title or '')
            if title~='' then
                for _,h in ipairs(index.headings) do if h.title==title then matches[#matches+1]=h.start end end
            end
        end
        if #matches~=1 then return nil, '「'..(anchor.title or '')..'」没有唯一的子节边界；请改选所属章节。' end
        if matches[1]<=previous then return nil, '子节目录与正文顺序不一致；未截取、未发送。' end
        ranges[i]={first=matches[1],depth=depths[i]}; previous=matches[1]
    end
    for i,r in ipairs(ranges) do
        r.last=index.body_end
        for j=i+1,#ranges do if ranges[j].depth<=r.depth then r.last=ranges[j].first;break end end
    end
    return ranges
end
function C.sliceHtml(html, first, last)
    if type(first)~='number' or type(last)~='number' or first<1 or last<=first or last>#html+1 then
        return nil, '子节正文边界无效。'
    end
    return C.fromHtml('<body>'..html:sub(first,last-1)..'</body>')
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
