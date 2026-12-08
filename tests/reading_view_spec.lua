-- Offline rendering contracts: real Moon TextViewer with native-widget doubles.
local T=require('support.assert')
package.path=assert(os.getenv('ZHIYE_PLUGIN'))..'/?.lua;'..package.path
local V=require('zhiye.card_view')
local count=0
local function test(name,fn) fn();count=count+1;print('PASS '..name) end
local function has(s,needle) T.is_true(s:find(needle,1,true)~=nil) end
local function lacks(s,needle) T.is_nil(s:find(needle,1,true)) end
local c={book='原创书',chapter='第三章',quote='原文',thought='我的独有想法',stance='部分认同',reason='我的评价',
 ai={claim='第一段完整内容。\n\n第二段保留限定。',reason='1. 观察：有时出现。\n2. 并列：另一种说明。\n3. 建议：作者据此建议。',transfer='迁移到学习的独有应用。',question='我的自查问题。'}}
test('RV01 author contains all author text without transfer or own thought',function()
 local v=V.content(c,'author')
 T.eq(#v.pages,2);lacks(v.pages[1].html,'作者怎样说明');lacks(v.pages[2].html,'作者说了什么')
 for _,s in ipairs({v.pages[1].html..v.pages[2].html,v.text}) do has(s,'作者说了什么');has(s,'作者怎样说明');has(s,'第二段保留限定。');has(s,'3. 建议');lacks(s,c.ai.transfer);lacks(s,c.thought);lacks(s,'本章在回答') end
 has(v.pages[2].html,'<p>1. 观察：有时出现。</p>');has(v.pages[2].html,'<p>2. 并列：另一种说明。</p>');lacks(v.pages[2].html,'→')
 has(v.css,'font-weight:normal');lacks(v.css,'overflow:hidden')
end)
test('RV02 transfer isolates AI extensions and personal thoughts',function()
 local v=V.content(c,'transfer')
 for _,s in ipairs({v.html,v.text}) do has(s,'逻辑推广 · AI 延伸');has(s,c.ai.transfer);has(s,c.thought);has(s,c.reason);lacks(s,c.ai.claim);lacks(s,'1. 观察') end
end)
test('RV03 default API keeps full legacy content and renders unnumbered reasons',function()
 local v=V.content(c);has(v.html,c.ai.transfer);has(v.html,'第二段保留限定');has(v.text,c.thought)
 local old={book='旧书',quote='原文',thought='',ai={claim='主张',reason='没有编号的原有说明',question='旧问题',boundary='旧条件'}}
 has(V.content(old,'author').pages[2].html,'没有编号的原有说明');has(V.content(old,'transfer').text,'尚未生成逻辑推广')
end)
test('RV04 book-supplied markup stays escaped in all views',function()
 local bad={book='<script>书名</script>',chapter='&范围',thought='',ai={claim='<b>主张</b>',reason='1. <a href="x">说明</a>',transfer='<img src=x>',question='问题'}}
 for _,view in ipairs({'author','transfer'}) do local h=V.content(bad,view).html;lacks(h,'<script>');lacks(h,'<a ');lacks(h,'<img ');has(h,'&lt;script&gt;') end
end)
local job={book='全书示例',thought='全书个人判断',status='incomplete',materials={{},{}},
 coverage={loaded=2,total=3,missing={{title='缺章'}},images=true,notes={'只覆盖已识别材料'}},
 result={overview='整体完整内容甲。\n\n整体完整内容乙。',thesis='整书主旨',
 framework={{title='机制部分',chapters='第 1—2 章',summary='本部分完整摘要',connection='以并列说明补充，不是因果',refs={'private-internal-ref'}}},
 conclusions={{origin='作者建议',statement='保留具体条件的结论',explanation='结论的完整说明',chapters='第 2 章',refs={'private-internal-ref'}}}}}
test('RV05 whole-book views provide distinct full content and no evidence controls',function()
 local o=V.bookContent(job,'overview');local f=V.bookContent(job,'framework');local e=V.bookContent(job,'conclusions')
 for _,s in ipairs({o.html,o.text}) do has(s,'整体完整内容乙');lacks(s,'本部分完整摘要') end
 for _,s in ipairs({f.html,f.text}) do has(s,'本部分完整摘要');has(s,'第 1—2 章');has(s,'不是因果');lacks(s,'整体完整内容甲') end
 for _,s in ipairs({e.html,e.text}) do has(s,'作者建议');has(s,'结论的完整说明');has(s,job.thought);lacks(s,'本部分完整摘要') end
 for _,v in ipairs({o,f,e}) do
  has(v.text,'部分材料总结');has(v.text,'2 / 3');has(v.text,'分析仅覆盖文字');has(v.text,'只覆盖已识别材料')
  lacks(v.html,'<a ');lacks(v.html,'<button');lacks(v.html,'private-internal-ref');lacks(v.text,'核对');lacks(v.text,'展开')
 end
end)
test('RV06 missing book result never claims finished analysis',function()
 local v=V.bookContent{book='待分析',materials={{},{}}};has(v.text,'尚未完成');has(v.text,'已识别材料 2');lacks(v.text,'全部已完成')
end)

-- Use the actual Moon TextViewer implementation; only native display pieces are
-- replaced. This covers header allocation, parent paging, release and fallback.
local theme={space={lg=10},control={height=40},dialog={border=1},color={page=255}}
local Class={}
function Class:extend(o) return setmetatable(o or {},{__index=self}) end
function Class:new(o) o=self:extend(o);if o.init then o:init() end;return o end
local function size(o)
 local h=0;for _,v in ipairs(o) do h=h+v:getSize().h end
 return {w=o.width or 600,h=o.height or h+(o.padding or 0)*2}
end
local Widget=Class:extend{}
function Widget:getSize() return size(self) end
local Modal=Class:extend{}
function Modal:init() self.theme=theme;self.dimen={w=600,h=800} end
function Modal:setPanel(panel) self[1]=panel end
function Modal:buttonRow(specs,width) return Widget:new{height=40,width=width,specs=specs} end
function Modal.dialogWidth() return 560 end
function Modal:onCloseWidget() self.closed=true end
local redraws,freed,invalidated=0,0,0
package.loaded['ui.themes.widgets.modal']=Modal
package.loaded['ui/uimanager']={setDirty=function() redraws=redraws+1 end}
package.loaded['ui.themes']={px=function(v) return v end}
package.loaded['ui/widget/verticalgroup']=Widget
package.loaded['ui/widget/horizontalgroup']=Widget
package.loaded['ui/widget/verticalspan']={new=function(_,o) return Widget:new{height=o.width} end}
package.loaded['ui.themes.widgets.box']=Widget
package.loaded['ui.themes.widgets.titlebar']={widget=function(o) return Widget:new{height=40,width=o.width} end}
package.loaded['ui.themes.widgets.pager']={widget=function(o) return Widget:new{height=40,width=o.width,page=o.page,pages=o.pages} end}
package.loaded['ui.input']={page=function(page,pages) return math.max(1,math.min(page,pages)) end}
local Button=Widget:extend{}
function Button.heightOf() return 30 end
package.loaded['ui.themes.widgets.button']=Button
package.loaded['ui.themes.widgets.html']={
 widget=function(o)
  if o.html=='FAIL_HTML' then error('native unavailable') end
  return {page_count=tonumber(o.html:match('pages=(%d+)')) or 1,page=1,
   getSize=function() return {w=o.width,h=o.height} end,
   setPageNumber=function(self,page) self.page=page end,free=function() freed=freed+1 end}
 end,
 invalidatePage=function() invalidated=invalidated+1 end}
package.loaded['ui.themes.widgets.text']={box=function(_,s,width,opts)
 local lines=tonumber(s:match('lines=(%d+)')) or 10;local visible=10
 return {position=1,getSize=function() return {w=width,h=opts.height} end,
 getAllLineCount=function() return lines end,getVisLineCount=function() return visible end,
 scrollToTop=function(self) self.position=1 end,scrollToBottom=function(self) self.position=math.ceil(lines/visible) end,
 scrollDown=function(self) self.position=self.position+1 end,scrollUp=function(self) self.position=self.position-1 end,
 free=function() freed=freed+1 end}
end}
package.loaded['ui.themes.widgets.text_viewer']=nil
package.loaded['zhiye.tab_viewer']=nil
local Parent=require('ui.themes.widgets.text_viewer')
local Tabs=require('zhiye.tab_viewer')
local views={{id='author',text='读懂作者'},{id='transfer',text='逻辑推广'}}
test('RV07 actual header allocates tab space and renders both native controls',function()
 local base=Parent:new{html='pages=5'}
 local v=Tabs:new{views=views,content=function(id) return {html=id=='author' and 'pages=5' or 'pages=3'} end}
 T.eq(v.body_h,base.body_h-30);T.eq(v.bar[1],v._title_bar);T.eq(#v.bar[2],2)
 T.eq(v.tab_buttons[1].text,'读懂作者');T.eq(v.tab_buttons[1].variant,'primary');T.eq(v.tab_buttons[2].variant,'ghost')
 T.eq(v[1][1][1],v.bar) -- Parent's panel contains combined header before body.
end)
test('RV08 switching restores independent HTML pages and invalidates actual turns',function()
 local selected={};local v=Tabs:new{views=views,on_select=function(id) selected[#selected+1]=id end,
  content=function(id) return {html=id=='author' and 'pages=5' or 'pages=3'} end}
 v:turn(2);T.eq(v.page,3);T.eq(v.body.page,3)
 v.tab_buttons[2].callback();T.eq(v.selected,'transfer');T.eq(v.page,1)
 v:turn(1);T.eq(v.page,2);v:selectView('author');T.eq(v.page,3);T.eq(v.body.page,3)
 v:selectView('transfer');T.eq(v.page,2);T.eq(v.body.page,2);T.eq(#selected,3)
 T.is_true(invalidated>0);T.is_true(freed>0);T.is_false(v:selectView('missing'));T.is_false(v:selectView('transfer'))
end)
test('RV09 refresh preserves position and clamps shorter regenerated content',function()
 local pages=5;local v=Tabs:new{views=views,content=function() return {html='pages='..pages} end}
 v:turn(3);v:refreshContent();T.eq(v.page,4)
 pages=2;v:refreshContent();T.eq(v.page,2);T.eq(v.body.page,2)
 v:setContent{html='pages=6'};T.eq(v.page,2)
end)
test('RV10 failed HTML restores actual fallback scroll independently',function()
 local v=Tabs:new{views=views,content=function(id) return {html='FAIL_HTML',text=id=='author' and 'lines=50' or 'lines=30'} end}
 T.is_false(v._html_mode);v:turn(1);v:turn(1);T.eq(v.page,3);T.eq(v.body.position,3)
 v:selectView('transfer');v:turn(2);T.eq(v.page,3)
 v:selectView('author');T.eq(v.page,3);T.eq(v.body.position,3)
 v:selectView('transfer');T.eq(v.page,3);T.eq(v.body.position,3)
 v:refreshContent();T.eq(v.body.position,3)
end)
test('RV11 three whole-book tabs have exact labels and no request dependencies',function()
 local v=Tabs:new{views={{id='overview',text='全书内容'},{id='framework',text='叙述框架'},{id='conclusions',text='重点结论'}},
  selected='unknown',content=function(id) return V.bookContent(job,id) end}
 T.eq(v.selected,'overview');T.eq(#v.tab_buttons,3);v:selectView('framework');has(v.text,'本部分完整摘要')
 v:selectView('conclusions');has(v.text,job.thought);T.eq(v.tab_buttons[3].variant,'primary')
 local before=freed;v:onCloseWidget();T.eq(freed,before+1);T.is_true(v.closed)
end)
test('RV12 long author prose is complete in its own document without preview controls',function()
 local long=string.rep('完整论述与限定。',180)..'末尾不可丢失'
 local card={book='长内容',quote='原文',thought='',ai={claim=long,reason='并列说明',transfer='独立推广',question='自查'}}
 local author=V.content(card,'author');has(author.pages[1].html,long);has(author.pages[1].text,long)
 lacks(author.text,'开头预览');lacks(author.text,'更多 →');T.eq(card.ai.claim,long)
 T.eq(#author.pages,2);has(author.pages[2].html,'作者怎样说明');lacks(author.pages[1].html,'作者怎样说明')
 has(V.content(card).text,long)
 local transfer=V.content(card,'transfer');lacks(transfer.html,'末尾不可丢失');has(transfer.html,'独立推广')
end)
test('RV13 provider can change from HTML to plain text without stale markup',function()
 local v=Tabs:new{views=views,content=function(id)
  if id=='author' then return {html='pages=4',text='old fallback'} end
  return {text='lines=30'}
 end}
 T.is_true(v._html_mode);v:selectView('transfer');T.is_false(v._html_mode);T.is_nil(v.html);T.eq(v.pages,3)
 v:turn(1);v:selectView('author');T.is_true(v._html_mode);v:selectView('transfer');T.eq(v.body.position,2)
end)
test('RV14 legacy one-paragraph transfer gets semantic paragraphs without changing saved text',function()
 local original='可迁移机制是：降低无意忽略。应用场景一：学习。采用记录法。适用前提是资源有限。应用场景二：组织。记录率为3.14%。必要前提：有完整记录。'
 local card={book='测试',thought='我自己的想法',ai={claim='作者主旨',reason='1. 首项。2. 第二项。3、第三项。',transfer=original,question='自查'}}
 local v=V.content(card,'transfer')
 has(v.html,'<p>应用场景一：学习。采用记录法。</p>')
 has(v.html,'<p>适用前提是资源有限。</p>');has(v.html,'<p>应用场景二：组织。记录率为3.14%。</p>')
 has(v.text,'\n\n应用场景一');has(v.text,'3.14%');has(v.html,card.thought)
 T.eq(card.ai.transfer,original);lacks(v.html,'作者主旨')
 local author=V.content(card,'author');has(author.pages[2].html,'<p>3、第三项。</p>')
end)
test('RV15 claim keeps original paragraphs and all Unicode characters at any length',function()
 local first=string.rep('完整原意。',80);local second=string.rep('保留限制。',80)
 local card={book='测试',ai={claim=first..'\n\n'..second,reason='说明',transfer='推广',question='自查'}}
 local v=V.content(card,'author').pages[1]
 has(v.html,'<p>'..first..'</p>');has(v.html,'<p>'..second..'</p>');has(v.text,card.ai.claim)
 local _,count=v.html:gsub('<p>','');T.eq(count,2);lacks(v.html,'…')
end)
test('RV16 long legacy prose splits only at sentence boundaries and keeps all characters',function()
 local original=string.rep('完整保留汉字与限定。',40)..'结束。'
 local card={book='测试',ai={claim='作者',reason='说明',transfer=original,question='自查'}}
 local v=V.content(card,'transfer');has(v.html,'。</p>');has(v.html,'<p>完整保留')
 local rendered=v.text:match('逻辑推广 · AI 延伸\n(.-)\n\n想一想')
 T.eq(rendered:gsub('\n',''),original);T.eq(card.ai.transfer,original)
end)
test('RV17 lightweight overview always discloses limited reading without technical clutter',function()
 local v=V.bookContent{book='概览书',mode='overview',coverage_text='详细覆盖信息 482 KiB',result={overview='概览',thesis='主旨'}}
 has(v.html,'关键片段概览 · 未阅读全文');has(v.text,'关键片段概览 · 未阅读全文');lacks(v.html,'482 KiB')
end)
test('RV18 new compact labels split without breaking old longer labels',function()
 local original='机制说明。场景一：个人学习。应用：记下错误。前提：有反馈。应用场景二：团队。适用前提：可核对。场景三：课堂。应用:归纳。前提:可复核。'
 local card={book='测试',ai={claim='主旨',reason='说明',transfer=original,question='自查'}}
 local v=V.content(card,'transfer')
 for _,label in ipairs({'场景一：个人学习。','应用：记下错误。','前提：有反馈。','应用场景二：团队。','适用前提：可核对。','场景三：课堂。','应用:归纳。','前提:可复核。'}) do has(v.html,'<p>'..label..'</p>') end
 lacks(v.html,'<p>应用</p>');lacks(v.html,'<p>适用</p>');T.eq(card.ai.transfer,original)
end)
test('RV19 compact metadata never truncates the full reading body',function()
 local card={book=string.rep('长书名',20),chapter=string.rep('长范围名称',20),quote='原文',thought='',scope='range',ai={claim=string.rep('甲',241),reason='说明',transfer='推广',question='自查'}}
 local v=V.content(card,'author');lacks(v.pages[1].html,card.book);lacks(v.pages[1].html,card.chapter)
 has(v.pages[1].html,'更多查看完整范围');has(v.pages[1].html,'<p>'..card.ai.claim..'</p>');lacks(v.text,'开头预览');T.eq(#card.ai.claim,241*3)
end)
test('RV20 author documents have independent native pages with one unified pager',function()
 local v=Tabs:new{views=views,content=function(id)
  if id=='author' then return {pages={{html='pages=1',text='claim'},{html='pages=1',text='reason'}}} end
  return {html='pages=3',text='transfer'}
 end}
 T.eq(v.pages,2);T.eq(v.page,1);T.eq(v._document_index,1);T.eq(v.text,'claim');T.eq(v.fill,0)
 v:turn(1);T.eq(v.page,2);T.eq(v.pages,2);T.eq(v.body.page,1);T.eq(v._document_index,2);T.eq(v.text,'reason')
 v:selectView('transfer');v:turn(1);v:selectView('author');T.eq(v.page,2);T.eq(v.text,'reason')
 v:turn(-1);T.eq(v.page,1);T.eq(v.text,'claim');v:selectView('transfer');T.eq(v.page,2)
end)
test('RV21 natural overflow is counted without clipping and refreshed document counts clamp',function()
 local reason_pages=3
 local v=Tabs:new{views=views,content=function() return {pages={{html='pages=2',text='claim'},{html='pages='..reason_pages,text='reason'}}} end}
 T.eq(v.pages,5);v:turn(1);T.eq(v._document_index,1);T.eq(v.body.page,2)
 v:turn(1);T.eq(v._document_index,2);T.eq(v.body.page,1);T.eq(v.page,3)
 v:turn(2);T.eq(v.body.page,3);reason_pages=1;v:refreshContent();T.eq(v.pages,3);T.eq(v.page,3);T.eq(v.body.page,1)
 v:turn(-1);T.eq(v._document_index,1);T.eq(v.body.page,2)
end)
test('RV22 segmented plaintext fallback restores document-local scrolling',function()
 local v=Tabs:new{views=views,content=function() return {pages={{html='FAIL_HTML',text='lines=20'},{html='FAIL_HTML',text='lines=30'}}} end}
 T.eq(v.pages,5);v:turn(3);T.eq(v.page,4);T.eq(v._document_index,2);T.eq(v.body.position,2)
 v:selectView('transfer');v:turn(4);v:selectView('author');T.eq(v.page,4);T.eq(v.body.position,2)
 v:turn(1);T.eq(v.page,5);T.eq(v.body.position,3);v:turn(-3);T.eq(v.page,2);T.eq(v.body.position,2)
end)
test('RV23 long legacy reason retains every numbered step and complete sentence',function()
 local lines={};for i=1,6 do lines[i]=i..'. '..string.rep('该步骤完整限定不能丢失。',15)..'第'..i..'条末尾。' end
 local original=table.concat(lines,'\n\n')
 local card={book='测试',ai={claim='主旨',reason=original,transfer='推广',question='自查'}}
 local v=V.content(card,'author');local reason=v.pages[2]
 for _,line in ipairs(lines) do has(reason.html,'<p>'..line..'</p>');has(reason.text,line) end
 lacks(reason.html,'步骤节选');lacks(reason.text,'…');lacks(reason.text,'更多 →')
 T.eq(card.ai.reason,original);has(reason.text,'第6条末尾');lacks(v.pages[1].html,'作者怎样说明')
end)
test('RV24 original two-paragraph claim and complete reasoning links stay intact',function()
 local card={book='原创示例',ai={claim='作者认为，频繁打断会带来恢复思路的成本，而不只是占用时间。\n\n较复杂的任务需要维持多条线索，因此更需要连续注意。作者据此建议保护完整时段，但仍需结合工作场景判断。',
 reason='1. 作者先描述被打断后恢复思路的过程，由此把讨论对象从干扰持续时间扩展到恢复成本。\n\n2. 作者比较简单任务与复杂任务：后者依赖更多同时保持的线索，因此更容易受到连续打断的影响。\n\n3. 基于这种差异，作者提出保护完整工作时段的建议；这是需要结合具体工作验证的安排，并非所有任务通用的规则。',transfer='推广',question='自查'}}
 local v=V.content(card,'author');has(v.pages[1].text,card.ai.claim);has(v.pages[2].text,card.ai.reason)
 lacks(v.text,'节选');lacks(v.text,'预览');lacks(v.text,'…');local _,count=v.pages[1].html:gsub('<p>','');T.eq(count,2)
end)
test('RV25 more menu has no hidden full-text routes and does not call AI or mutate content',function()
 local shown,calls
 calls=0
 package.loaded['ui.themes.widgets.list']={new=function(_,o) o.show=function() shown=o end;return o end}
 package.loaded['ui.themes.widgets.text_viewer']={new=function(_,o) o.show=function() shown=o end;return o end}
 package.loaded['zhiye.store']={save=function() error('display must not save') end}
 package.loaded.ai={jsonExtract=function() calls=calls+1;error('display must not call AI') end}
 package.loaded['zhiye.ui']=nil
 local U=require('zhiye.ui')
 local original=string.rep('原有论证与条件。',120)..'完整结束'
 local card={book='测试',chapter='范围',scope='range',quote='原文',thought='我的想法',ai={claim=original,reason=original,transfer='推广',question='自查'}}
 U.more(card,function() error('display must not regenerate') end)
 local source
 for _,item in ipairs(shown.items) do
  T.is_false(item.text=='完整论证说明' or item.text=='完整作者说明')
  if item.text=='查看范围' then source=item end
 end
 T.not_nil(source);T.eq(card.ai.reason,original);T.eq(card.ai.claim,original);T.eq(card.thought,'我的想法');T.eq(calls,0)
 T.is_nil(V.needsAuthorPreview);T.is_nil(V.fullAuthorContent);T.is_nil(V.fullReasonContent)
end)
print('READING VIEW CASES '..count)
