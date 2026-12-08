-- Real Moon AI facade/client, with an in-memory HTTP boundary. No network.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local JSON=require('support.json_stub');package.loaded.json=JSON
local settings={ai_endpoint='https://api.deepseek.com/v1',ai_api_key='offline-fixture-key',ai_model='deepseek-flash'}
package.loaded['utils.settings']={get=function() return settings end,save=function() error('must not modify Moon settings') end}
local requests,last,closed=0,nil,0
package.loaded['http.request']={post=function(url,body,options,callback)
    requests=requests+1;last={url=url,payload=JSON.decode(body),options=options,callback=callback}
    return {cancel=function() end}
end}
package.loaded['ai']=nil;package.loaded['ai.client']=nil
package.loaded['ui/network/manager']={isConnected=function() return true end}
package.loaded['ui.themes.widgets.toast']={new=function(_,o) o.show=function() end;return o end}
package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) o.show=function() end;o.close=function() end;return o end}
package.loaded['ui.themes.widgets.progress_dialog']={new=function(_,o)
    o.showWhile=function(_,fn,...) return fn(...) end;o.close=function() closed=closed+1 end;return o end}
local U=require('zhiye.ui');local M=require('zhiye.model')
local count=0
local function test(name,fn) fn();count=count+1;print('PASS '..name) end
local function yes(v) T.is_true(not not v) end
local function no(v) T.is_false(not not v) end
local function card(kind,scope)
    return {id=string.rep('7',32),version=1,kind=kind,scope=scope,book='原创材料',chapter='范围',quote='这是一段用于离线测试的原文。',thought='保留想法'}
end
local function reply(kind)
    local result=kind=='graph' and {nodes={},arguments={},links={},note='原创材料没有论证。'}
        or kind=='concepts' and {items={},note='原创材料没有关键概念。'}
        or {claim='作者的内容。',reason='1. 观察：原文记录事实。',transfer='可迁移的解释。',question='理解了吗？'}
    last.callback(JSON.encode({choices={{finish_reason='stop',message={content=JSON.encode(result)}}}}),nil,{})
end
local routes={
    {name='official flash',endpoint='https://api.deepseek.com/v1',model='deepseek-flash'},
    {name='official pro',endpoint='https://api.deepseek.com/v1',model='deepseek-v4-pro'},
    {name='official custom model',endpoint='https://api.deepseek.com',model='user-selected-model'},
    {name='other provider',endpoint='https://example.test/v1',model='other-provider-model'},
    {name='gateway flash',endpoint='https://gateway.example.test/v1',model='deepseek-flash'},
}
for _,route in ipairs(routes) do
    for _,kindname in ipairs({'reading','concepts','graph'}) do
        test('ROUTE '..route.name..' '..kindname,function()
            settings.ai_endpoint=route.endpoint;settings.ai_model=route.model
            local before=JSON.encode(settings);requests=0
            local kind=kindname~='reading' and kindname or nil
            local c=card(kind);local applied=0
            U.analyze(c,function() applied=applied+1 end)
            T.eq(requests,1);T.eq(last.payload.model,route.model);T.eq(#last.payload.messages,2)
            reply(kind);T.eq(requests,1);T.eq(applied,1);yes(c.ai or c.analysis)
            T.eq(JSON.encode(settings),before);T.eq(c.thought,'保留想法')
        end)
    end
end
test('OUTPUT reading budgets distinguish selection and chapter range',function()
    for _,scope in ipairs({'selection','chapter','range'}) do
        requests=0;local c=card(nil,scope~='selection' and scope or nil);U.analyze(c)
        T.eq(requests,1);T.eq(last.payload.max_tokens,scope=='selection' and 4000 or 6000);reply(nil)
    end
    for _,kind in ipairs({'concepts','graph'}) do
        U.analyze(card(kind,'range'));T.eq(last.payload.max_tokens,4500);reply(kind)
    end
end)
test('PROMPT one-page author outline and explicit paragraph contract',function()
    for _,scope in ipairs({'selection','chapter','range'}) do
        local c=card(nil,scope~='selection' and scope or nil);local messages=M.messages(c);local p=messages[1].content
        yes(p:find('作者说了什么',1,true));yes(p:find('不超过240个汉字',1,true))
        for _,label in ipairs({'主旨：','观察','解释','比较','并列','场景一：','应用：','前提：','两个换行符'}) do yes(p:find(label,1,true)) end
        for _,old in ipairs({'450 字','700 字','一至三句'}) do no(p:find(old,1,true)) end
        yes(p:find('不把先后顺序当成因果',1,true));yes(p:find('四个字符串字段',1,true))
        yes(messages[2].content:find(c.quote,1,true))
    end
end)
test('PROMPT compact reasoning keeps concrete support and relation types in every scope',function()
    for _,scope in ipairs({'selection','chapter','range'}) do
        local c=card(nil,scope~='selection' and scope or nil);local before=JSON.encode(c)
        local p=M.messages(c)[1].content
        local reason=assert(p:match('(reason只选.-)\ntransfer'))
        for _,expected in ipairs({'3至4个','整体不超过240个汉字','每点不超过65个汉字','完整句','具体论据',
            '支撑、承接或并列','合并同类论据','关键限定','真实逻辑类型','不为凑步骤虚构因果'}) do yes(reason:find(expected,1,true)) end
        no(reason:find('400个汉字',1,true));no(reason:find('3至5个',1,true))
        yes(p:find('claim只保留一条主旨和2至3个关键要点，总计不超过240个汉字',1,true))
        yes(p:find('可迁移机制：',1,true));yes(p:find('场景一：',1,true));yes(p:find('应用：',1,true));yes(p:find('前提：',1,true))
        T.eq(JSON.encode(c),before)
    end
end)
test('FIELDS one-page reasoning target does not reject or truncate longer existing answers',function()
    local reason='1. 观察：'..string.rep('原有说明及限定。',90)..'\n\n2. 并列补充：保留完整旧说明。'
    local value={claim='主旨',reason=reason,transfer='推广',question='自查'}
    local parsed=assert(M.analysis(value,true));T.eq(parsed.reason,reason);T.eq(value.reason,reason)
end)
test('FIELDS expanded author content and reasoning remain compatible',function()
    local old={claim='旧主张',reason='旧说明',boundary='旧边界',question='旧问题'};yes(M.analysis(old))
    local value={claim=string.rep('甲',3000),reason=string.rep('乙',3000),transfer='推广',question='问题'}
    local parsed=assert(M.analysis(value,true));T.eq(parsed.claim,value.claim);T.eq(parsed.reason,value.reason)
    for _,key in ipairs({'claim','reason'}) do
        local v=M.copy(value);v[key]=string.rep('x',12000);yes(M.analysis(v,true))
        v[key]=v[key]..'x';no(M.analysis(v,true))
    end
    for _,key in ipairs({'transfer','question'}) do local v=M.copy(value);v[key]=string.rep('x',6001);no(M.analysis(v,true)) end
    value.reason={};no(M.analysis(value,true));value.reason='';no(M.analysis(value,true))
end)
test('FIELDS reading title remains author content in text and Markdown',function()
    local c=card();c.ai={claim='作者内容',reason='分点说明',transfer='推广',question='问题'}
    yes(M.body(c):find('作者说了什么',1,true));yes(M.markdown(c):find('作者说了什么',1,true))
end)
print('MODEL ROUTE CASES '..count)
