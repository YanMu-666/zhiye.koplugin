-- Independent per-card JSON, atomically replaced; never edits Moon's book DB.
local M = require("zhiye.model")
local S = {}
function S.root() return require("datastorage"):getDataDir() .. "/zhiye" end
local function path(id)
    assert(type(id) == "string" and #id == 32 and id:match("^[a-f0-9]+$"), "invalid card id")
    return S.root() .. "/cards/" .. id .. ".json"
end
function S.atomic(file, content)
    local ok, err = require("utils.paths").ensureDir(file:match("(.+)/[^/]+$"))
    if not ok then return nil, err end
    local f; f, err = io.open(file .. ".tmp", "wb")
    if not f then return nil, err end
    local written, write_err = f:write(content)
    local closed, close_err = f:close()
    if not written or not closed then os.remove(file .. ".tmp"); return nil, write_err or close_err end
    ok, err = os.rename(file .. ".tmp", file)
    if not ok then os.remove(file .. ".tmp") end
    return ok, err
end
function S.get(id)
    local f = io.open(path(id), "rb"); if not f then return nil end
    local content = f:read("*a"); f:close()
    local ok, c = pcall(require("json").decode, content)
    if not ok or not M.valid(c) or c.id ~= id then return nil, "卡片损坏，已保留原文件" end
    return c
end
local function same(a,b)
    if type(a)~=type(b) then return false end
    if type(a)~='table' then return a==b end
    for k,v in pairs(a) do if not same(v,b[k]) then return false end end
    for k in pairs(b) do if a[k]==nil then return false end end
    return true
end
function S.save(card)
    if not M.valid(card) then return nil, "卡片格式不完整" end
    local c = M.copy(card)
    local old, err = S.get(c.id)
    if err then return nil, err end
    if old and M.key(old) ~= M.key(c) then return nil, "出处不一致，未覆盖原卡片" end
    c.created_at = old and old.created_at or os.time(); c.updated_at = os.time()
    c.ai_history = old and old.ai_history or {}
    local JSON = require("json")
    local changed = false
    if old and old.ai then
        for _, k in ipairs({ "claim", "reason", "boundary", "transfer", "question" }) do
            if not c.ai or old.ai[k] ~= c.ai[k] then changed = true end
        end
    end
    if old and old.analysis and (not same(old.analysis,c.analysis) or not same(old.analysis_recovery,c.analysis_recovery) or not same(old.analysis_partial,c.analysis_partial)) then
        c.analysis_history = old.analysis_history or {}
        c.analysis_history[#c.analysis_history + 1] = { at = old.updated_at, analysis = old.analysis, analysis_recovery = old.analysis_recovery, analysis_partial = old.analysis_partial }
    else c.analysis_history = old and old.analysis_history or {} end
    if changed then
        c.ai_history[#c.ai_history + 1] = { at = old.updated_at, ai = old.ai }
    end
    local encoded, content = pcall(JSON.encode, c)
    if not encoded or type(content) ~= "string" then
        return nil, "卡片编码失败，原文件未改动；当前内容仍在页面中。"
    end
    local ok; ok, err = S.atomic(path(c.id), content)
    if ok then card.created_at, card.updated_at = c.created_at, c.updated_at end
    return ok, err
end
function S.list(query, summaryOnly)
    local dir = S.root() .. "/cards"
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(dir, "mode") ~= "directory" then return {}, 0 end
    local cards, damaged = {}, 0
    query = M.trim(query):lower()
    for name in lfs.dir(dir) do
        local id = name:match("^([a-f0-9]+)%.json$")
        if id and #id == 32 then
            local c = S.get(id)
            if c then
                if query == "" or (c.book .. "\n" .. c.quote .. "\n" .. c.thought):lower():find(query, 1, true) then
                    if summaryOnly then
                        local brief={}
                        for _,k in ipairs({'id','kind','scope','book','chapter','stance','updated_at','demo'}) do brief[k]=c[k] end
                        brief.quote=require('utils.text').truncateUtf8(c.quote,90)
                        cards[#cards+1]=brief
                    else cards[#cards+1]=c end
                end
            else damaged = damaged + 1 end
        end
    end
    table.sort(cards, function(a, b)
        if (a.updated_at or 0) ~= (b.updated_at or 0) then return (a.updated_at or 0) > (b.updated_at or 0) end
        return a.id < b.id
    end)
    return cards, damaged
end
function S.export(card)
    if not M.valid(card) then return nil, "卡片格式不完整" end
    local file = S.root() .. "/exports/" .. card.id .. ".md"
    local ok, err = S.atomic(file, M.markdown(card))
    return ok and file or nil, err
end
-- One bounded local failure snapshot, separate from cards and exports. Never
-- include provider configuration, keys, personal thoughts, or card histories.
function S.recordFailure(card,value,issue)
    local snapshot={version=1,at=os.time(),kind=card.kind,issue=issue,result=value,card={}}
    for _,k in ipairs({'id','version','kind','scope','book','chapter','quote','sections','source_id','stable_id',
        'path','chapter_idx','range_start','range_end','range_ids','selected_indices','selected_nodes','pos0','pos1','page'}) do
        snapshot.card[k]=M.copy(card[k])
    end
    local ok,content=pcall(require('json').encode,snapshot)
    if not ok or type(content)~='string' then return nil,'diagnostic_encoding' end
    if #content>524288 then return nil,'diagnostic_size' end
    return S.atomic(S.root()..'/diagnostics/last-generation.json',content)
end
return S
