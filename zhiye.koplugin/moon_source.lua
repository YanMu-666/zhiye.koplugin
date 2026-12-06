local function open(ui) require("zhiye.ui").home(ui) end
return {
    api = 1, moon = "0.8.10", id = "ext.zhiye",
    provides = {
        source = false,
        home_widgets = {{
            id = "cards", title = "知页 · 阅读卡", icon = "edit_note",
            heightRange = function()
                return { height = require("ui.themes.widgets.button").heightOf() }
            end,
            build = function(_ctx, w, h)
                return require("ui/widget/container/centercontainer"):new{
                    dimen = require("ui/geometry"):new{ w = w, h = h },
                    require("ui.themes.widgets.button"):new{
                        text = "知页 · 读懂，再留下", width = w, icon = "edit_note",
                        callback = function() open() end,
                    },
                }
            end,
        }},
        features = {
            lookup = { actions = function()
                return {{ id = "capture", text = "知页", available = function(ctx)
                    local s = ctx.ui and ctx.ui.highlight and ctx.ui.highlight.selected_text
                    local trim = require("zhiye.model").trim
                    return ctx.from_highlight and s and trim(s.text) ~= "" and trim(s.text) == trim(ctx.text)
                end,
                    run = function(ctx)
                        local card = require("zhiye.ui").capture(ctx.ui, ctx.text)
                        if card then if ctx.close then ctx.close() end; require("zhiye.ui").openCard(card) end
                    end }}
            end },
            hooks = { onReaderReady = function(plugin)
                local highlight = plugin.ui and plugin.ui.highlight
                if not highlight then return end
                highlight:addToHighlightDialog("04_zhiye", function(this)
                    return { text = "知页", callback = function()
                        local card = require("zhiye.ui").capture(this.ui, this.selected_text and this.selected_text.text)
                        this:onClose()
                        if card then require("zhiye.ui").openCard(card) end
                    end }
                end)
            end },
            panel = { actions = function()
                return {
                    { id = "cards", title = "知页", icon = "edit_note", scope = "desktop", run = function(ctx) open(ctx and ctx.ui) end },
                    { id = "reader_cards", title = "知页", icon = "edit_note", scope = "reader", available = function(ctx) local ui = ctx and ctx.ui; return ui == nil or ui.document ~= nil end, run = function(ctx) require("zhiye.ui").chapter(ctx and ctx.ui) end },
                }
            end },
            setting = { entries = function(desktop)
                return {{ group = "desktop", order = 310, row = function(w)
                    return require("ui.themes.widgets.row").widget{
                        width = w, title = "知页 · 阅读卡", subtitle = "原文、AI 参考、自己的理解", icon = "edit_note",
                        callback = function() open(desktop and desktop.ui) end,
                    }
                end }}
            end },
        },
    },
}
