-- Public release contracts, using Moon v0.8.10's real registry and parsers.
local T = require('support.assert')
local plugin = assert(os.getenv('ZHIYE_PLUGIN'))
package.path = plugin .. '/?.lua;' .. package.path
local count = 0
local function test(id, fn) fn(); count = count + 1; print('PASS ' .. id) end
local function read(path) local f=assert(io.open(path));local s=f:read('*a');f:close();return s end
local descriptor

test('R01 descriptor loads without any eager dependency', function()
    local chunk = assert(loadfile(plugin .. '/moon_source.lua'))
    setfenv(chunk, setmetatable({require=function(name) error('eager require: '..name) end}, {__index=_G}))
    descriptor = chunk()
    T.eq(descriptor.api, 1); T.eq(descriptor.id, 'ext.zhiye')
    T.eq(descriptor.moon, '0.8.10'); T.is_false(descriptor.provides.source)
end)
test('R02 marketplace parses literal release metadata', function()
    local meta = assert(require('features.marketplace.meta').parse(read(plugin..'/_meta.lua')))
    T.eq(meta.name, 'zhiye'); T.eq(meta.version, '0.6.0')
    T.eq(meta.fullname, '知页 · 阅读卡')
    T.eq(read(plugin..'/moon_source.lua'):match('moon%s*=%s*"([%d.]+)"'), '0.8.10')
end)
local ext
test('R03 real Moon registry discovers non-source extension', function()
    for _, id in ipairs({'local', 'moon'}) do
        package.loaded['source.'..id] = {meta=function() return {id=id,name=id,type='book'} end}
    end
    package.loaded['utils.settings'] = {get=function() return {} end,save=function() end}
    package.loaded['pluginloader'] = {enabled_plugins={require('support.config').selfPlugin(),{path=plugin}}}
    package.loaded['source.registry'] = nil
    local r = require('source.registry')
    local exts = r.extensions(); T.eq(#exts, 1); ext=exts[1]
    T.eq(ext.id, 'ext.zhiye'); T.is_false(ext.source); T.is_nil(r.resolve('ext.zhiye'))
    T.eq(ext.home_widgets[1].id, 'cards')
end)
test('R04 reader panel can be enabled from settings without reader UI', function()
    local actions=ext.features.panel.actions()
    T.eq(actions[1].id,'cards'); T.eq(actions[2].id,'reader_cards')
    T.eq(actions[2].scope,'reader')
    T.is_true(actions[2].available({})); T.is_true(actions[2].available(nil))
    T.is_true(actions[2].available({ui={document={}}}))
    T.is_false(actions[2].available({ui={}}))
end)
test('R05 panel and reader hook preserve existing entry contracts', function()
    local opened, chapter, captured, closed, shown
    package.loaded['zhiye.ui']={home=function(ui) opened=ui end,chapter=function(ui) chapter=ui end,
        capture=function(ui,text) captured={ui=ui,text=text};return captured end,
        openCard=function(card) shown=card end}
    local ui={document={}}
    local actions=ext.features.panel.actions();actions[1].run({ui=ui});actions[2].run({ui=ui})
    T.eq(opened,ui);T.eq(chapter,ui)
    local key, factory
    ui.highlight={addToHighlightDialog=function(_,k,f) key=k;factory=f end}
    ext.features.hooks.onReaderReady({ui=ui});T.eq(key,'04_zhiye')
    local action=factory({ui=ui,selected_text={text='原创片段'},onClose=function() closed=true end})
    action.callback();T.eq(captured.text,'原创片段');T.eq(shown,captured);T.is_true(closed)
end)
test('R06 lookup action only captures matching actual selection', function()
    local a=ext.features.lookup.actions()[1];T.eq(a.id,'capture')
    local ctx={from_highlight=true,text='原文',ui={highlight={selected_text={text='原文'}}}}
    T.is_true(a.available(ctx));ctx.text='词典词条';T.is_false(a.available(ctx))
    ctx.text='原文';ctx.from_highlight=false;T.is_false(a.available(ctx))
end)
test('R07 native menu guards missing and old Moon before loading UI', function()
    package.loaded['ui/widget/container/widgetcontainer']={extend=function(_,t) return t end}
    local messages, opened=0,0
    package.loaded['ui/uimanager']={show=function() messages=messages+1 end}
    package.loaded['ui/widget/infomessage']={new=function(_,t) return t end}
    package.loaded['ui.themes.widgets.text_viewer']={}
    package.loaded['zhiye.ui']={home=function() opened=opened+1 end}
    local p=dofile(plugin..'/main.lua'); local menu={};p:addToMainMenu(menu)
    package.loaded.bookversion='0.8.9';menu.zhiye.callback();T.eq(messages,1);T.eq(opened,0)
    local original=require
    _G.require=function(name) if name=='bookversion' then error('Moon disabled') end;return original(name) end
    local ok,err=pcall(menu.zhiye.callback);_G.require=original
    T.is_true(ok,err);T.eq(messages,2);T.eq(opened,0)
    package.loaded.bookversion='0.8.10';menu.zhiye.callback();T.eq(opened,1);T.eq(messages,2)
    package.loaded.bookversion='0.9.0';menu.zhiye.callback();T.eq(opened,2)
    for _,v in ipairs({'0.8.10-rc1','0.8.9','garbage'}) do
        package.loaded.bookversion=v;menu.zhiye.callback();T.eq(opened,2)
    end
    for _,v in ipairs({'v0.8.10','0.8.10+build','1.0.0','0.0.0-dev'}) do
        package.loaded.bookversion=v;menu.zhiye.callback()
    end
    T.eq(opened,6)
end)
print('RELEASE CASES: '..count..'/'..count)
