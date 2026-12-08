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
 for _,s in ipairs({v.html,v.text}) do has(s,'作者说了什么');has(s,'作者怎样说明');has(s,'第二段保留限定。');has(s,'3. 建议');lacks(s,c.ai.transfer);lacks(s,c.thought);lacks(s,'本章在回答') end
 has(v.html,'<p>1. 观察：有时出现。</p>');has(v.html,'<p>2. 并列：另一种说明。</p>');lacks(v.html,'→')
 has(v.css,'font-weight:normal');lacks(v.css,'overflow:hidden')
end)
test('RV02 transfer isolates AI extensions and personal thoughts',function()
 local v=V.content(c,'transfer')
 for _,s in ipairs({v.html,v.text}) do has(s,'逻辑推广 · AI 延伸');has(s,c.ai.transfer);has(s,c.thought);has(s,c.reason);lacks(s,c.ai.claim);lacks(s,'1. 观察') end
end)
test('RV03 default API keeps full legacy content and renders unnumbered reasons',function()
 local v=V.content(c);has(v.html,c.ai.transfer);has(v.html,'第二段保留限定');has(v.text,c.thought)
 local old={book='旧书',quote='原文',thought='',ai={claim='主张',reason='没有编号的原有说明',question='旧问题',boundary='旧条件'}}
 has(V.content(old,'author').html,'没有编号的原有说明');has(V.content(old,'transfer').text,'尚未生成逻辑推广')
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
test('RV12 long author prose remains complete and never repeats in transfer',function()
 local long=string.rep('完整论述与限定。',180)..'末尾不可丢失'
 local card={book='长内容',quote='原文',thought='',ai={claim=long,reason='并列说明',transfer='独立推广',question='自查'}}
 local author=V.content(card,'author');has(author.html,long);has(author.text,long)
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
print('READING VIEW CASES '..count)
