-- Whole-book jobs and immutable source/cache files live outside reading cards.
local S=require('zhiye.store')
local M=require('zhiye.model')
local P=require('zhiye.book_model')
local B={}
function B.root() return S.root()..'/books' end
local function id(v) return type(v)=='string' and #v==32 and v:match('^[a-f0-9]+$') end
local function array(v,max)
    if type(v)~='table' or #v>(max or 4096) then return false end
    local count=0;for k in pairs(v) do if type(k)~='number' or k%1~=0 or k<1 or k>#v then return false end;count=count+1 end
    if count~=#v then return false end
    for i=1,#v do if v[i]==nil then return false end end
    return true
end
local function integer(v,min,max) return type(v)=='number' and v%1==0 and v>=(min or 0) and v<=(max or 64*1024*1024) end
local function file(group,key,ext)
    if not id(key) then return nil end
    return B.root()..'/'..group..'/'..key..(ext or '.json')
end
local function read(path,limit)
    if not path then return nil,'记录标识无效。' end
    local f=io.open(path,'rb');if not f then return nil end
    local s=f:read((limit or 8*1024*1024)+1);f:close()
    if not s or #s>(limit or 8*1024*1024) then return nil,'本地全书记录过大，原文件保留。' end
    return s
end
local function decode(path,limit)
    local s,err=read(path,limit);if not s then return nil,err end
    local ok,v=pcall(require('json').decode,s)
    if not ok or type(v)~='table' then return nil,'本地全书记录损坏，原文件保留。' end
    return v
end
local function write(path,value)
    if not path then return nil,'记录标识无效。' end
    local ok,s=pcall(require('json').encode,value)
    if not ok or type(s)~='string' then return nil,'全书记录编码失败，原文件保留。' end
    if #s>8*1024*1024 then return nil,'全书任务记录超过保存上限。' end
    return S.atomic(path,s)
end
function B.valid(job)
    if type(job)~='table' or job.version~=1 or not id(job.id) or not id(job.book_key) or not id(job.policy)
        or type(job.book)~='string' or not array(job.materials,2049)
        or type(job.coverage)~='table' or type(job.thought)~='string' or type(job.reason)~='string'
        or type(job.stance)~='string' or type(job.model)~='string' then return false end
    local statuses={ready=true,running=true,paused=true,failed=true,complete=true,incomplete=true}
    if not statuses[job.status] then return false end
    local bytes,counts=0,{body=0,intro=0,ending=0,front=0,supplement=0}
    for _,v in ipairs(job.materials) do
        if type(v)~='table' or not id(v.id) or type(v.title)~='string' or not id(v.source_hash)
            or not integer(v.bytes,1,3*1024*1024) or not array(v.chunks) or #v.chunks<1 or not counts[v.kind] then return false end
        if (v.toc_index~=nil and not integer(v.toc_index,1,2048))
            or (v.depth~=nil and not integer(v.depth,1,2048)) or (v.volume~=nil and type(v.volume)~='string') then return false end
        bytes=bytes+v.bytes;counts[v.kind]=counts[v.kind]+1
        local first=1
        for i,c in ipairs(v.chunks) do
            if type(c)~='table' or c.index~=i or c.first~=first or not integer(c.last,c.first,v.bytes) then return false end
            first=c.last+1
        end
        if first~=v.bytes+1 then return false end
    end
    local c=job.coverage
    if not array(c.missing,2049) or not array(c.notes,64) or not integer(c.total,1,2049) or c.loaded~=#job.materials
        or c.total~=c.loaded+#c.missing or c.body~=counts.body or c.intro~=counts.intro or c.ending~=counts.ending
        or type(c.images)~='boolean' or not integer(job.bytes,0,64*1024*1024) or job.bytes~=bytes then return false end
    for _,v in ipairs(c.missing) do if type(v)~='table' or type(v.title)~='string' or type(v.error)~='string' then return false end end
    for _,v in ipairs(c.notes) do if type(v)~='string' then return false end end
    if job.mode~=nil and job.mode~='overview' then return false end
    if job.mode=='overview' then
        local s=job.selection
        if type(s)~='table' or s.version~=1 or not array(s.samples,2049) or #s.samples==0
            or not array(job.outline,16384) or #job.outline==0 or not integer(s.selected_bytes,1,65536)
            or s.source_bytes~=job.bytes or not integer(s.request_bytes,1,65536)
            or not integer(s.chapters_total,0,2049) or s.outline_entries~=#job.outline
            or type(s.intro_complete)~='boolean' or type(s.sampling_note)~='string' then return false end
        local total,ids=0,{}
        for _,sample in ipairs(s.samples) do
            if type(sample)~='table' or type(sample.id)~='string' or ids[sample.id] or type(sample.title)~='string'
                or type(sample.kind)~='string' or not integer(sample.order,0,2049) or not array(sample.parts,4096) or #sample.parts==0 then return false end
            ids[sample.id]=true
            for _,p in ipairs(sample.parts) do
                if type(p)~='table' or type(p.text)~='string' or #p.text==0 or type(p.label)~='string'
                    or not id(p.material) or not id(p.source_hash) or not integer(p.first,1,3*1024*1024)
                    or not integer(p.last,p.first,3*1024*1024) or p.last-p.first+1~=#p.text then return false end
                total=total+#p.text
            end
        end
        if total~=s.selected_bytes then return false end
        for _,n in ipairs(job.outline) do
            if type(n)~='table' or type(n.title)~='string' or not integer(n.depth,1,2048) or type(n.kind)~='string' then return false end
        end
    end
    if job.status=='complete' and (#c.missing>0 or job.result==nil) then return false end
    if job.result~=nil and not P.validCached(job.result,true) then return false end
    if job.pending~=nil and (type(job.pending)~='table' or not id(job.pending.task_id)
        or not ({extract=true,merge=true,final=true,overview=true})[job.pending.kind]
        or type(job.pending.deps)~='table' or not P.validCached(job.pending.result,job.pending.kind=='final' or job.pending.kind=='overview')) then return false end
    return true
end
function B.get(key)
    local v,err=decode(file('jobs',key));if not v then return nil,err end
    if not B.valid(v) or v.id~=key then return nil,'全书任务格式损坏，原文件保留。' end
    if v.status=='running' then v.status='paused';v.last_error='上次任务未完成；可从已保存材料继续。' end
    return v
end
function B.save(job)
    if not B.valid(job) then return nil,'全书任务格式不完整。' end
    local old,err=B.get(job.id);if err then return nil,err end
    if old and (old.book_key~=job.book_key or old.policy~=job.policy) then return nil,'全书任务身份不一致，未覆盖。' end
    job.created_at=old and old.created_at or job.created_at or os.time();job.updated_at=os.time()
    return write(file('jobs',job.id),job)
end
function B.source(hash,content)
    local path=file('sources',hash,'.txt');if not path then return nil,'来源标识无效。' end
    if content~=nil then return S.atomic(path,content) end
    return read(path,3*1024*1024)
end
function B.cache(task,policy,value,deps)
    local path=file('cache',task.id)
    deps=deps or {}
    if value then return write(path,{version=1,id=task.id,policy=policy,kind=task.kind,result=value,deps=deps}) end
    local v=decode(path,512*1024)
    if not v or v.version~=1 or v.id~=task.id or v.policy~=policy or v.kind~=task.kind
        or type(v.deps)~='table' or P.fingerprint(v.deps)~=P.fingerprint(deps)
        or not P.validCached(v.result,task.kind=='final' or task.kind=='overview') then return nil end
    return v.result
end
function B.list(query)
    local lfs=require('libs/libkoreader-lfs');local dir=B.root()..'/jobs'
    if lfs.attributes(dir,'mode')~='directory' then return {},0 end
    local out,damaged={},0;query=M.trim(query):lower()
    for name in lfs.dir(dir) do
        local key=name:match('^([a-f0-9]+)%.json$')
        if key and #key==32 then
            local job=B.get(key)
            if job then
                if query=='' or (job.book..'\n'..job.thought):lower():find(query,1,true) then out[#out+1]=job end
            else damaged=damaged+1 end
        end
    end
    table.sort(out,function(a,b)
        if (a.updated_at or 0)==(b.updated_at or 0) then return a.id<b.id end
        return (a.updated_at or 0)>(b.updated_at or 0)
    end)
    return out,damaged
end
function B.export(job)
    if not B.valid(job) or not job.result then return nil,'还没有可导出的全书结果。' end
    local function clean(s) return tostring(s or ''):gsub('\r',''):gsub('<','&lt;'):gsub('>','&gt;') end
    local r=job.result
    local out={'# 知页 · 全书逻辑总结','',clean(job.book),'',clean(job.coverage_text),
        '', '## 全书内容','',clean(r.overview),'','### 整书主旨 · AI 归纳','',clean(r.thesis),'','## 叙述框架'}
    if job.mode=='overview' then table.insert(out,4,'关键片段概览，未阅读全文；结论只基于目录、引言与章节首尾。\n') end
    for _,v in ipairs(r.framework) do
        out[#out+1]='\n### '..clean(v.title)..'\n\n'..clean(v.chapters)..'\n\n'..clean(v.summary)..'\n\n'..clean(v.connection)
    end
    out[#out+1]='\n## 重点结论'
    for _,v in ipairs(r.conclusions) do
        out[#out+1]='\n### '..clean(v.origin)..' · '..clean(v.statement)..'\n\n'..clean(v.explanation)..'\n\n来源章节：'..clean(v.chapters)
    end
    out[#out+1]='\n## 我的判断\n\n'..clean(job.thought)..'\n\n立场：'..clean(job.stance)..'\n\n'..clean(job.reason)
    out[#out+1]='\n模型：'..clean(job.model)..'\n\nAI 归纳不是作者原话，也不代表论证已经验证。'
    local path=file('exports',job.id,'.md');local ok,err=S.atomic(path,table.concat(out,'\n')..'\n')
    return ok and path or nil,err
end
return B
