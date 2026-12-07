-- Original fixtures for frozen R1-R4. No private books or external requests.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local A=require('zhiye.analysis')
local M=require('zhiye.model')
local JSON=require('support.json_stub')
local count=0
local function test(name,fn) fn();count=count+1;print('PASS '..name) end
local function yes(v) T.is_true(not not v) end
local function no(v) T.is_false(not not v) end
local function same(a,b)
    T.eq(type(a),type(b))
    if type(a)~='table' then T.eq(a,b);return end
    for k,v in pairs(a) do same(v,b[k]) end
    for k in pairs(b) do T.not_nil(a[k]) end
end
local first='清晨的观测记录显示湖面覆盖薄冰。'
local second='午后的观测记录显示湖面已经解冻。'
local third='晚间的观测记录显示湖面尚未结冰。'
local function card(text)
    return {book='原创观测夹具',chapter='测试节',quote=text or table.concat({first,second,third},'\n')}
end
local function concept(source,quote)
    return {items={{word='观测记录',meaning='在特定时间记录湖面的状态。',evidence={{source=source or 'p2',quote=quote or first}}}},note='原创测试材料中的记录。'}
end
local function failed(v,c,kind,code)
    local before=JSON.encode(v)
    local result,err,issue,changes=A.recoverEvidence(kind or 'concepts',v,c or card())
    T.is_nil(result);yes(type(err)=='string');yes(type(issue)=='table');T.is_nil(changes)
    if code then T.eq(issue.code,code) end
    T.eq(JSON.encode(v),before)
    return issue
end
test('R1 adjacent previous paragraph recovers on a copy',function()
    local value=concept();local before=JSON.encode(value)
    local result,err,issue,changes=A.recoverEvidence('concepts',value,card())
    yes(result);T.is_nil(err);T.is_nil(issue);T.eq(#changes,1)
    T.eq(result.items[1].evidence[1].source,'p1');T.eq(result.items[1].evidence[1].quote,first)
    T.eq(changes[1].path,'items[1].evidence[1].source');T.eq(changes[1].from,'p2');T.eq(changes[1].to,'p1')
    T.eq(JSON.encode(value),before);no(result==value)
end)
test('R1 adjacent next paragraph recovery',function()
    local result,err,issue,changes=A.recoverEvidence('concepts',concept('p1',second),card())
    yes(result);T.is_nil(err);T.is_nil(issue);T.eq(result.items[1].evidence[1].source,'p2');T.eq(changes[1].to,'p2')
end)
test('R1 valid evidence stays unchanged without correction metadata',function()
    local value=concept('p1');local result,err,issue,changes=A.recoverEvidence('concepts',value,card())
    yes(result);T.is_nil(err);T.is_nil(issue);T.is_nil(changes);same(result,value)
end)
test('R1 strict prepare and validate never remap on their own',function()
    local value=concept();local prepared=A.prepare('concepts',value,card())
    T.eq(prepared.items[1].evidence[1].source,'p2')
    local result,err,issue=A.validate('concepts',prepared,card(),true)
    T.is_nil(result);yes(err);T.eq(issue.code,'quote_mismatch')
end)
test('R2 duplicate quote in separate paragraphs is ambiguous',function()
    failed(concept(),card(first..'\n'..second..'\n'..first),'concepts','quote_mismatch')
end)
test('R2 duplicate quote inside one paragraph is ambiguous',function()
    failed(concept(),card(first..' '..first..'\n'..second),'concepts','quote_mismatch')
end)
test('R2 overlapping repeated quote also counts as ambiguous',function()
    failed(concept('p2',string.rep('甲',12)),card(string.rep('甲',13)..'\n'..second),'concepts','quote_mismatch')
end)
test('R2 valid but repeated evidence is not unnecessarily rewritten',function()
    local value=concept('p1');local result,err,issue,changes=A.recoverEvidence('concepts',value,card(first..'\n'..first))
    yes(result);T.is_nil(err);T.is_nil(issue);T.is_nil(changes);T.eq(result.items[1].evidence[1].source,'p1')
end)
test('R2 paraphrase negation punctuation and stitched text refuse',function()
    for _,quote in ipairs({first:gsub('覆盖','没有覆盖'),first:gsub('。','！'),first..second,(first:gsub('观测','观察'))}) do
        failed(concept('p2',quote),card(),'concepts','quote_mismatch')
    end
end)
test('R2 recovery does not trim quote to force a neighboring match',function()
    failed(concept('p2',' '..first..' '),card(),'concepts','quote_mismatch')
end)
test('R3 same title across separate sections still cannot cross',function()
    local c=card();c.sections={{title='相同标题',text=first},{title='相同标题',text=second}}
    failed(concept(),c,'concepts','quote_mismatch')
    local sources=A.sources(c);T.eq(sources[1].section_index,1);T.eq(sources[2].section_index,2)
    T.eq(sources[1].id,'p1');T.eq(sources[2].id,'p2')
end)
test('R3 distant and unknown paragraph identifiers refuse',function()
    failed(concept('p3'),card(),'concepts','quote_mismatch')
    failed(concept('p999'),card(),'concepts','source_unknown')
end)
test('R3 Unicode threshold uses characters rather than bytes',function()
    local short=string.rep('𠮷',11);failed(concept('p2',short),card(short..'\n'..second),'concepts','quote_mismatch')
    local exact=string.rep('𠮷',12)
    local result,err,issue,changes=A.recoverEvidence('concepts',concept('p2',exact),card(exact..'\n'..second))
    yes(result);T.is_nil(err);T.is_nil(issue);T.eq(changes[1].to,'p1')
    failed(concept('p2',string.rep(string.char(255),12)),card(string.rep(string.char(255),12)..'\n'..second),'concepts','quote_mismatch')
end)
test('R3 blank lines preserve existing paragraph numbering',function()
    local c=card(first..'\n \n\n'..second)
    local result=assert(A.recoverEvidence('concepts',concept(),c));T.eq(result.items[1].evidence[1].source,'p1')
    T.eq(#A.sources(c),2)
end)
test('R4 mixed recoverable and unrepairable references reject atomically',function()
    local value=concept();value.items[1].evidence[2]={source='p3',quote=first}
    failed(value,card(),'concepts','quote_mismatch')
end)
test('R4 structure error after corrected evidence still rejects atomically',function()
    local value=concept();value.items[2]={word='',meaning='说明',evidence={{source='p1',quote=first}}}
    failed(value,card(),'concepts','text_empty')
end)
test('R4 structure error before evidence is never repaired',function()
    local value=concept();value.note=''
    failed(value,card(),'concepts','text_empty')
end)
test('R4 graph nodes and arguments corrected with precise audit paths',function()
    local value={nodes={
        {id='n1',text='早间有薄冰',detail='观测状态',origin='作者主张',evidence={{source='p2',quote=first}}},
        {id='n2',text='午后已解冻',detail='观测状态',origin='作者主张',evidence={{source='p2',quote=second}}}},
        arguments={{id='a1',premises={'n1'},conclusion='n2',mode='独立支持',method='未说明',form='未说明',
            status='有缺口',explanation='两次观测不足以说明变化机制。',evidence={{source='p1',quote=second}}}},links={},note='用于检验引用定位的原创结构。'}
    local before=JSON.encode(value)
    local result,err,issue,changes=A.recoverEvidence('graph',value,card())
    yes(result);T.is_nil(err);T.is_nil(issue);T.eq(#changes,2);T.eq(JSON.encode(value),before)
    T.eq(changes[1].path,'nodes[1].evidence[1].source');T.eq(changes[2].path,'arguments[1].evidence[1].source')
    T.eq(result.nodes[2].evidence[1].source,'p2');yes(A.validate('graph',result,card(),true))
    local bad=M.copy(value);bad.arguments[1].conclusion='n1';failed(bad,card(),'graph','argument_self_loop')
end)
test('R4 recovered result exposes its marker in text and Markdown',function()
    local c=card();c.kind='concepts'
    local result,_,_,changes=A.recoverEvidence('concepts',concept(),c)
    c.analysis=result;c.analysis_recovery={version=1,corrections=changes}
    local marker=assert(M.recoveryNote(c))
    yes(A.body(c):find(marker,1,true));yes(A.markdown(c):find(marker,1,true))
    c.analysis=nil;no(A.body(c):find(marker,1,true))
end)
print('EVIDENCE RECOVERY CASES '..count)
