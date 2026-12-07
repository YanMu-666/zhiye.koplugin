-- Frozen P1-P6; original synthetic text, no network or private input.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local A=require('zhiye.analysis');local M=require('zhiye.model')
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
local quote='这是用于离线校验的原创观测记录。'
local c={book='原创夹具',quote=quote}
local function group(id,from,to)
    return {id=id,premises={from},conclusion=to,mode='独立支持',method='未说明',form='未说明',
        status='作者认可',explanation='测试用推导说明。',evidence={{source='p1',quote=quote}}}
end
local function graph()
    local g={nodes={},arguments={group('a1','n1','n2'),group('a2','n2','n3')},links={},note='原模型的主线描述。'}
    for i=1,4 do g.nodes[i]={id='n'..i,text='观测状态'..i,detail='原创说明',origin='作者主张',evidence={{source='p1',quote=quote}}} end
    return g
end
local function broken()
    local g=graph();g.arguments[3]=group('a3','n1','n1');return g
end
local function refuse(g,code)
    local before=JSON.encode(g)
    local out,err,issue,meta=A.partialGraph(g,c)
    T.is_nil(out);yes(err);yes(issue);T.is_nil(meta)
    if code then T.eq(issue.code,code) end
    T.eq(JSON.encode(g),before)
end
test('P1 ordinary valid graph remains unmarked copy',function()
    local g=graph();local out,err,issue,meta=A.partialGraph(g,c)
    yes(out);T.is_nil(err);T.is_nil(issue);T.is_nil(meta);no(out==g);same(out,g)
end)
test('P1 strict validator and evidence adapter still reject self loop',function()
    local g=broken();local out,_,issue=A.validate('graph',g,c,true)
    T.is_nil(out);T.eq(issue.code,'argument_self_loop');T.is_nil(A.recoverEvidence('graph',g,c))
end)
test('P3/P6 self loop removes whole group with complete immutable audit',function()
    local g=broken();local before=JSON.encode(g)
    local out,err,issue,meta=A.partialGraph(g,c)
    yes(out);T.is_nil(err);T.is_nil(issue);T.eq(#out.arguments,2);T.eq(#meta.omitted,1)
    T.eq(meta.version,1);T.eq(meta.original_count,3);T.eq(meta.retained_count,2)
    T.eq(meta.omitted[1].index,3);T.eq(meta.omitted[1].id,'a3');T.eq(meta.omitted[1].code,'argument_self_loop')
    T.eq(meta.omitted[1].path,'arguments[3].premises[1]');yes(meta.omitted[1].reason)
    T.eq(JSON.encode(g),before);same(meta.original_result,g);same(out.nodes,g.nodes);same(out.arguments[1],g.arguments[1])
    yes(A.validate('graph',out,c,true));yes(A.validatePartial(out,meta,c))
end)
test('P3 missing deduction premise uses declared count precedence',function()
    local g=broken();g.arguments[4]=group('a4','n3','n4')
    g.arguments[4].method='演绎';g.arguments[4].form='假言推理'
    local out,_,_,meta=A.partialGraph(g,c)
    yes(out);T.eq(#meta.omitted,2);T.eq(meta.omitted[2].code,'deduction_count');T.eq(#out.arguments,2)
end)
test('P3 joint and syllogism count failures remove complete groups',function()
    for _,form in ipairs({'未说明','三段论'}) do
        local g=graph();local a=group('a3','n1','n3');g.arguments[3]=a
        a.mode='共同前提';a.form=form
        if form=='三段论' then a.premises={'n1','n2','n4'};a.method='演绎' end
        local out,_,_,meta=A.partialGraph(g,c);yes(out)
        T.eq(meta.omitted[1].code,form=='未说明' and 'joint_premises' or 'syllogism_count')
    end
end)
test('P2 bad quote in group with self loop cannot be hidden',function()
    local g=broken();g.arguments[3].evidence[1].quote='不在原文中的引文';refuse(g,'quote_mismatch')
end)
test('P2 self loop cannot hide later unknown premise',function()
    local g=broken();g.arguments[3].premises={'n1','missing'};refuse(g,'premise_unknown')
end)
test('P2 self loop cannot hide later duplicate premise',function()
    local g=broken();g.arguments[3].premises={'n1','n1'};refuse(g,'premise_duplicate')
end)
test('P2 early invalid group cannot hide later missing fields or enum',function()
    local g=broken();g.arguments[4]=group('a4','n3','n4');g.arguments[4].explanation=nil;refuse(g,'text_type')
    g=broken();g.arguments[4]=group('a4','n3','n4');g.arguments[4].status='未约定值';refuse(g,'enum_value')
end)
test('P2 duplicate IDs in retained omitted or node namespace refuse',function()
    local g=broken();g.arguments[3].id='a1';refuse(g,'argument_duplicate')
    g=broken();g.arguments[4]=group('a3','n4','n4');refuse(g,'argument_duplicate')
    g=broken();g.arguments[3].id='n4';refuse(g,'argument_duplicate')
end)
test('P2 count failure cannot hide unknown conclusion or premise',function()
    local g=broken();g.arguments[3].mode='共同前提';g.arguments[3].conclusion='missing';refuse(g,'conclusion_unknown')
    g=broken();g.arguments[3].mode='共同前提';g.arguments[3].premises={'missing'};refuse(g,'premise_unknown')
end)
test('P2 count failure cannot hide attribution conflict',function()
    local g=broken();g.nodes[1].origin='作者反驳';g.arguments[3].mode='共同前提';g.arguments[3].status='作者批评'
    refuse(g,'attribution_conflict')
end)
test('P2 malformed global schema and empty required note refuse',function()
    local g=broken();g.links=nil;refuse(g,'array_type')
    g=broken();g.arguments.extra={};refuse(g,'array_shape')
    g=broken();g.note='';refuse(g,'text_empty')
end)
test('P2 invalid node or supplemental link remains fatal',function()
    local g=broken();g.nodes[4].evidence[1].source='p999';refuse(g,'source_unknown')
    g=broken();g.links={{from='n1',to='missing',relation='相关',label='说明'}};refuse(g,'link_to_unknown')
    g=broken();g.links={{from='n1',to='n1',relation='相关',label='说明'}};refuse(g,'link_self_loop')
end)
test('P2 nonwhitelisted method mismatch still refuses when count satisfied',function()
    local g=broken();g.arguments[4]=group('a4','n1','n3')
    g.arguments[4].premises={'n1','n2'};g.arguments[4].form='假言推理';g.arguments[4].method='演绎'
    refuse(g,'deduction_mode')
end)
test('P2 empty premises and invalid references are not eligible',function()
    local g=broken();g.arguments[3].premises={};refuse(g,'premises_empty')
    g=broken();g.arguments[3].premises[1]=7;refuse(g,'premise_unknown')
end)
test('P4 cross-group cycle cannot be broken by deleting bad group',function()
    local g=broken();g.arguments[3].premises={'n1','n3'};refuse(g,'argument_cycle')
end)
test('P4 cycle through count-invalid group still rejects',function()
    local g=graph();g.arguments[3]=group('a3','n3','n1');g.arguments[3].mode='共同前提'
    refuse(g,'argument_cycle')
end)
test('P4 otherwise valid cyclic graph remains rejected',function()
    local g=graph();g.arguments[3]=group('a3','n3','n1');refuse(g,'argument_cycle')
end)
test('P5 all omitted with no surviving relation refuses',function()
    local g=broken();g.arguments={g.arguments[3]};refuse(g,'partial_empty')
end)
test('P5 valid links permit no-argument partial result without new arrows',function()
    local g=broken();g.arguments={g.arguments[3]};g.links={{from='n1',to='n2',relation='相关',label='原有联系'}}
    local out,_,_,meta=A.partialGraph(g,c);yes(out);T.eq(#out.arguments,0);same(out.links,g.links)
    T.eq(meta.retained_count,0);yes(A.validatePartial(out,meta,c))
end)
test('P6 forged partition original count reason and candidate are rejected',function()
    local out,_,_,meta=A.partialGraph(broken(),c);yes(A.validatePartial(out,meta,c))
    for _,change in ipairs({function(m) m.omitted[1].id='a1' end,function(m) m.omitted[1].index=1 end,
        function(m) m.original_count=9 end,function(m) m.retained_count=9 end,
        function(m) m.omitted[1].reason='伪造说明' end,function(m) m.original_result.arguments[3].conclusion='n4' end}) do
        local bad=M.copy(meta);change(bad);no(A.validatePartial(out,bad,c))
    end
    local altered=M.copy(out);altered.arguments[1].premises={'n4'};no(A.validatePartial(altered,meta,c))
    no(A.validatePartial(out,{},c));no(A.validatePartial(out,nil,c))
end)
test('P6 no fabricated partial marker for fully valid input',function()
    local g=graph();no(A.validatePartial(g,{version=1,original_result=g,omitted={},original_count=2,retained_count=2},c))
end)
print('PARTIAL GRAPH CASES '..count)
