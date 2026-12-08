-- Native Moon TextViewer with a real header tab row. No Moon source changes.
local Parent=require('ui.themes.widgets.text_viewer')
local UI=require('ui/uimanager')
local VerticalGroup=require('ui/widget/verticalgroup')
local HorizontalGroup=require('ui/widget/horizontalgroup')
local Button=require('ui.themes.widgets.button')
local Viewer=Parent:extend{}

-- content: function(view_id) -> {html,text,css}, or an initial content table.
-- on_select(view_id) is notification only. Refresh after model/notes edits with
-- refreshContent(); setContent(opts) also works and preserves the current page.
function Viewer:init()
    assert(type(self.views)=='table' and #self.views>0,'tab views required')
    self._view_pages={}
    self.selected=self.selected or self.views[1].id
    local found=false
    for _,v in ipairs(self.views) do if v.id==self.selected then found=true end end
    if not found then self.selected=self.views[1].id end
    self._content_provider=type(self.content)=='function' and self.content or nil
    local content=self._content_provider and self._content_provider(self.selected) or self.content
    if type(content)=='table' then self.text=content.text;self.html=content.html;self.css=content.css end
    self._tabs_ready=false
    Parent.init(self)
end

function Viewer:applyBody()
    if not self._tabs_ready then
        self._title_bar=self.bar
        self._tab_height=Button.heightOf('small')
        self.body_h=math.max(1,self.body_h-self._tab_height)
        self._tabs_ready=true
    end
    local row=HorizontalGroup:new{align='center'}
    local width=math.floor(self.content_w/#self.views)
    self.tab_buttons={}
    for i,v in ipairs(self.views) do
        local id=v.id
        local button=Button:new{text=v.text,variant=id==self.selected and 'primary' or 'ghost',size='small',
            height=self._tab_height,width=i==#self.views and self.content_w-width*(i-1) or width,
            callback=function() self:selectView(id) end}
        self.tab_buttons[i]=button;row[#row+1]=button
    end
    self.bar=VerticalGroup:new{align='center',self._title_bar,row}
    Parent.applyBody(self)
    -- Parent restores HTML's page number, but a newly constructed plain-text
    -- fallback starts at line 1. Restore its scroll position as well.
    if not self._html_mode and self.page>1 then
        if self.page==self.pages then self.body:scrollToBottom()
        else for _=2,self.page do self.body:scrollDown() end end
    end
    self._view_pages[self.selected]=self.page
end

function Viewer:selectView(id)
    if id==self.selected then return false end
    local found=false
    for _,v in ipairs(self.views) do if v.id==id then found=true;break end end
    if not found then return false end
    self._view_pages[self.selected]=self.page
    self.selected=id
    self.page=self._view_pages[id] or 1
    self:refreshContent()
    if self.on_select then self.on_select(id) end
    return true
end

function Viewer:setContent(opts)
    opts=opts or {}
    if opts.text~=nil then self.text=opts.text end
    if opts.html~=nil then self.html=opts.html end
    if opts.css~=nil then self.css=opts.css end
    self:applyBody();self:rebuild();UI:setDirty(self,'ui')
end

function Viewer:refreshContent()
    if self._content_provider then
        local value=self._content_provider(self.selected) or {}
        self.text=value.text;self.html=value.html;self.css=value.css
    end
    self:setContent()
end

return Viewer
