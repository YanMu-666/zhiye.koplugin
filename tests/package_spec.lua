-- Real release ZIP + official Moon installer, with Python replacing native archiver.
local T=require('support.assert')
local Config=require('support.config')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'))
local root=plugin:match('^(.*)/zhiye%.koplugin$')
local meta=dofile(plugin..'/_meta.lua')
local archive=root..'/dist/zhiye.koplugin-v'..meta.version..'.zip'
local function quote(s) return "'"..s:gsub("'", "'\\''").."'" end
-- LuaJIT builds may enable Lua 5.2 os.execute return conventions.
local function execute(cmd)
    local status = os.execute(cmd)
    return status == 0 or status == true
end
local function read(path) local f=assert(io.open(path,'rb'));local s=f:read('*a');f:close();return s end
local helper='python3 '..quote(root..'/tests/zip_adapter.py')
local Reader={}
function Reader:new() return setmetatable({}, {__index=self}) end
function Reader:open(path)
    self.archive=path;self.entries={}
    local p=assert(io.popen(helper..' list '..quote(path)))
    for line in p:lines() do self.entries[#self.entries+1]={path=line} end
    p:close()
    return #self.entries>0
end
function Reader:iterate() local i=0;return function() i=i+1;return self.entries[i] end end
function Reader:extractToPath(path,dest)
    return execute(helper..' extract '..quote(self.archive)..' '..quote(path)..' '..quote(dest))
end
function Reader:close() end
package.loaded['ffi/archiver']={Reader=Reader}
local Install=require('utils.plugin_install')
local tmp=Config.dir()..'/release-install'
assert(require('utils.fs').removeTree(tmp))
assert(execute('mkdir -p '..quote(tmp..'/plugins/book.koplugin')..' '..quote(tmp..'/zhiye/cards')))
local function write(path,s) local f=assert(io.open(path,'w'));assert(f:write(s));f:close() end
write(tmp..'/plugins/book.koplugin/untouched','host')
write(tmp..'/zhiye/cards/fixture.json','synthetic user card')
local expected=read(archive..'.sha256'):match('^(%x+)')
local actual=require('ffi/sha2').sha256(read(archive))
T.eq(expected,actual)
local ok,name=Install.run(archive,tmp..'/plugins',expected,{name='zhiye.koplugin'})
T.is_true(ok,name);T.eq(name,'zhiye.koplugin')
T.eq(dofile(tmp..'/plugins/zhiye.koplugin/_meta.lua').version,meta.version)
T.eq(read(tmp..'/plugins/zhiye.koplugin/main.lua'),read(plugin..'/main.lua'))
for _,name in ipairs({'tab_viewer','book','book_ui','card_view'}) do
    T.eq(read(tmp..'/plugins/zhiye.koplugin/zhiye/'..name..'.lua'),read(plugin..'/zhiye/'..name..'.lua'))
end
T.eq(read(tmp..'/plugins/book.koplugin/untouched'),'host')
T.eq(read(tmp..'/zhiye/cards/fixture.json'),'synthetic user card')
-- Remote upload path also recognizes the same archive and backs up prior plugin.
ok,name=Install.run(archive,tmp..'/plugins')
T.is_true(ok,name);T.eq(name,'zhiye.koplugin')
T.eq(read(tmp..'/plugins/.zhiye.koplugin-backup/main.lua'),read(plugin..'/main.lua'))
T.eq(read(tmp..'/zhiye/cards/fixture.json'),'synthetic user card')
ok,name=Install.run(archive,tmp..'/plugins',string.rep('0',64),{name='zhiye.koplugin'})
T.is_nil(ok);T.eq(name,'update checksum mismatch')
T.eq(read(tmp..'/plugins/zhiye.koplugin/main.lua'),read(plugin..'/main.lua'))
print('PACKAGE CASES: 3/3 (verified install, upload upgrade, checksum rejection)')
