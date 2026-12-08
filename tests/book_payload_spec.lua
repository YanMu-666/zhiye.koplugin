local T=require('support.assert')
local plugin=assert(os.getenv('ZHIYE_PLUGIN'));package.path=plugin..'/?.lua;'..package.path
package.loaded.json=require('support.json_stub')
local J=require('json');local P=require('zhiye.book_model');local M=require('zhiye.model')
local cases=0
local function test(name,fn)fn();cases=cases+1;print('PASS '..name)end
local function extraction(n,quote)
 local m={id=string.rep(tostring(n),32),source_hash=string.rep('a',32),title='原创测试第'..n..'章',kind='body',toc_index=n}
 local claims={};for i=1,6 do claims[i]={text='原创材料中的观点。',origin='作者主张',evidence={quote,quote,quote}} end
 return assert(P.validateExtract({summary='这是一份完整而简洁的内容摘要。',claims=claims},m,{index=1,first=1,last=#quote},quote,string.rep(tostring(n),32)))
end
local function final(ref)
 return {overview='基于关键片段的内容说明。',thesis='初步归纳。',overview_refs={ref},thesis_refs={ref},
 framework={{title='叙述安排',summary='材料的组织方式。',connection='从介绍转向应用。',refs={ref}}},
 conclusions={{origin='AI归纳',statement='材料支持的初步理解。',explanation='仅依据给出的真实片段。',refs={ref}}}}
end
local children={}
test('P01 optional concepts and role do not discard real narrative',function()
 children[1]=extraction(1,string.rep('原',250));T.eq(children[1].role,'');T.eq(children[1].concepts,'');T.is_true(P.validCached(children[1],false))
end)
test('P02 compact projection drops provenance and deduplicates repeated quotes',function()
 for n=2,4 do children[n]=extraction(n,string.rep('原',250)) end
 local data,ev=P.project(children,false);local wire=J.encode(data)
 T.is_false(wire:find('source_hash',1,true));T.is_false(wire:find(string.rep('a',32),1,true));T.is_false(wire:find('"first"',1,true))
 T.eq(data.evidence.r1.quote,string.rep('原',250));local count=0;for _ in pairs(data.evidence)do count=count+1 end;T.eq(count,4)
 local before={materials={},evidence={}};for i,c in ipairs(children)do before.materials[i]={summary=c.summary,role=c.role,concepts=c.concepts,claims=c.claims};for id,e in pairs(c.evidence)do before.evidence[id]=e end end
 T.is_true(#wire<#J.encode(before)/3);T.eq(P.projectedBytes(children,false),#wire)
 print('PAYLOAD_BYTES old='..#J.encode(before)..' compact='..#wire)
end)
test('P03 short refs restore immutable local IDs and missing refs fail',function()
 local data,ev=P.project(children,false)
 local raw={summary='连贯综合摘要。',claims={{text='核心观点。',origin='AI归纳',refs={'r1','r2'}}}}
 local result=assert(P.validateMerge(raw,ev,false));T.is_false(result.claims[1].refs[1]=='r1');T.not_nil(result.evidence[result.claims[1].refs[1]].source_hash)
 T.is_true(P.validCached(result,false));raw.claims[1].refs={'r999'};T.is_nil(P.validateMerge(raw,ev,false))
end)
test('P04 large inherited evidence is not mistaken for a long model answer',function()
 local evidence={};for _,c in ipairs(children)do for id,e in pairs(c.evidence)do evidence[id]=e end end
 local ids={};for id in pairs(evidence)do ids[#ids+1]=id end;table.sort(ids)
 local claims={};for n=1,6 do local r={};for i=(n-1)*12+1,n*12 do r[#r+1]=ids[i] end;claims[n]={text='合并观点。',origin='AI归纳',refs=r} end
 local raw={summary='简洁合并摘要。',claims=claims};T.is_true(#J.encode(raw)<4000)
 local result=assert(P.validateMerge(raw,evidence,false));T.is_true(#J.encode(result)>24000);T.is_true(P.validCached(result,false))
end)
test('P05 final keeps relevant original evidence and rejects invented references',function()
 local _,ev=P.project(children,true,{materials={{title='原目录',depth=1,kind='body'}}})
 local r=assert(P.validateMerge(final('r1'),ev,true));T.is_true(P.validCached(r,true));local count=0;for _ in pairs(r.evidence)do count=count+1 end;T.eq(count,1)
 T.is_nil(P.validateMerge(final('invented'),ev,true))
end)
test('P06 changed punctuation and sparse model arrays remain rejected',function()
 local raw={summary='叙事概括。',claims={{text='叙事内容。',origin='AI归纳',evidence={'原文。'}}}}
 local m={id='m',source_hash='h',title='材料',kind='body',toc_index=1};local c={index=1,first=1,last=9}
 T.is_nil(P.validateExtract(raw,m,c,'原文！','task'))
 raw.claims={raw.claims[1],nil,raw.claims[1]};T.is_nil(P.validateExtract(raw,m,c,'原文。','task'))
end)
local source=string.rep('甲𠮷乙。\n',3000)
local job={book='原创轻量夹具',outline={{title='全书标题',depth=1,kind='body'},{title='子标题',depth=2,kind='body'}}}
local samples={{id='c1',title='第一章',order=1,kind='intro',parts={{label='引言全文',text=source,material=string.rep('b',32),source_hash=string.rep('c',32),first=17,last=16+#source}}}}
local messages,selection
test('P07 long introduction is preserved exactly across UTF8 source units',function()
 messages,selection=P.overviewMessages(job,samples)
 local s=messages[2].content;local start=assert(s:find('{',1,true));local data=J.decode(s:sub(start));local out={}
 T.eq(#data.outline,2);T.eq(data.outline[2].depth,2)
 for _,part in ipairs(data.samples[1].parts)do
  out[#out+1]=part.text;T.is_true(#part.text<=900);T.is_false(part.text:byte(1)>=128 and part.text:byte(1)<192)
  local e=selection[part.id];T.eq(e.quote,part.text);T.eq(source:sub(e.first-16,e.last-16),e.quote)
 end
 T.eq(table.concat(out),source);T.eq(P.overviewBytes(job,samples),#J.encode(messages));T.is_true(messages[1].content:find('没有阅读全文',1,true))
 T.is_false(s:find('source_hash',1,true));T.is_false(s:find(string.rep('b',32),1,true));T.is_false(s:find('"first"',1,true))
end)
test('P08 lightweight result refers to concrete supplied source units only',function()
 local r=assert(P.validateOverview(final('r1'),selection));T.eq(r.analysis_mode,'key_sections');T.eq(r.evidence.r1.quote,selection.r1.quote)
 T.is_true(r.evidence.r1.sampled);T.is_true(P.validCached(r,true));T.is_nil(P.validateOverview(final('c1'),selection));T.is_nil(P.validateOverview(final('r9999'),selection))
end)
test('P09 malformed source span cannot create apparently valid citations',function()
 local bad=M.copy(samples);bad[1].parts[1].last=1;local ok=pcall(P.overviewMessages,job,bad);T.is_false(ok)
end)
print('BOOK PAYLOAD CASES '..cases)
