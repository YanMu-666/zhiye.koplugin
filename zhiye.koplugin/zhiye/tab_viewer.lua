-- Native Moon TextViewer with a real header tab row. No Moon source changes.
local Parent=require('ui.themes.widgets.text_viewer')
local UI=require('ui/uimanager')
local VerticalGroup=require('ui/widget/verticalgroup')
local HorizontalGroup=require('ui/widget/horizontalgroup')
local Button=require('ui.themes.widgets.button')
local Viewer=Parent:extend{}

-- content: function(view_id) -> {html,text,css} or {pages={...}}, or an initial
-- content table. Each pages entry is an independently paginated document.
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
    if type(content)=='table' then self.text=content.text;self.html=content.html;self.css=content.css;self._documents=content.pages end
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
    local global_page=self.page or 1
    local function document(value,number)
        self.html=value.html;self.text=value.text;self.css=value.css
        self.page=number or 1
        Parent.applyBody(self)
    end
    local documents=self._documents
    if type(documents)=='table' and #documents>0 then
        local counts=self._document_counts
        if not counts then
            counts={}
            for i,value in ipairs(documents) do document(value,1);counts[i]=self.pages end
            self._document_counts=counts
        end
        local total=0;for _,count in ipairs(counts) do total=total+count end
        global_page=math.max(1,math.min(global_page,total))
        local index,local_page=1,global_page
        while local_page>counts[index] do local_page=local_page-counts[index];index=index+1 end
        document(documents[index],local_page)
        self._document_index=index
        -- Each document may fit one page, but the unified pager still needs its
        -- reserved row. Parent adds that row as whitespace for a single page.
        if self.pages==1 and total>1 then self.fill=math.max(0,self.fill-self.pager_h) end
        self._document_total=total
    else
        self._document_index=nil;self._document_total=nil
        Parent.applyBody(self)
    end
    -- Restore native fallback scroll using the document-local page number.
    if not self._html_mode and self.page>1 then
        if self.page==self.pages then self.body:scrollToBottom()
        else for _=2,self.page do self.body:scrollDown() end end
    end
    if self._document_total then self.page=global_page;self.pages=self._document_total end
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
    if opts.pages~=nil then self._documents=opts.pages;self._document_counts=nil
    elseif opts.html~=nil or opts.text~=nil then self._documents=nil;self._document_counts=nil end
    if opts.text~=nil then self.text=opts.text end
    if opts.html~=nil then self.html=opts.html end
    if opts.css~=nil then self.css=opts.css end
    self:applyBody();self:rebuild();UI:setDirty(self,'ui')
end

function Viewer:refreshContent()
    if self._content_provider then
        local value=self._content_provider(self.selected) or {}
        self.text=value.text;self.html=value.html;self.css=value.css
        self._documents=value.pages;self._document_counts=nil
    end
    self:setContent()
end

-- Separate HTML documents provide reliable section boundaries even when the
-- native MuPDF renderer ignores CSS page-break-before. Keep natural overflow.
function Viewer:turn(dir)
    if not self._document_total then return Parent.turn(self,dir) end
    local next_page=math.max(1,math.min(self.page+dir,self.pages))
    if next_page==self.page then return end
    self.page=next_page
    self:applyBody();self:rebuild();UI:setDirty(self,'ui')
end

return Viewer
