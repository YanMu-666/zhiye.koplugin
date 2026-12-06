local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Plugin = WidgetContainer:extend{ name = "zhiye", is_doc_only = false }

-- Moon 0.8.10 predates utils.version; keep this entry guard self-contained.
local function supportedMoon(version)
    if version == "0.0.0-dev" or version == "@VERSION@" then return true end
    if type(version) ~= "string" then return false end
    local major, minor, patch, suffix = version:match("^[vV]?(%d+)%.(%d+)%.(%d+)(.*)$")
    if not major then return false end
    major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch)
    if major ~= 0 then return major > 0 end
    if minor ~= 8 then return minor > 8 end
    if patch ~= 10 then return patch > 10 end
    return suffix == "" or suffix:sub(1, 1) == "+"
end

function Plugin:init()
    if self.ui and self.ui.menu then self.ui.menu:registerToMainMenu(self) end
end

function Plugin:addToMainMenu(items)
    items.zhiye = { text = "知页 · 阅读卡", callback = function()
        local ok, ui = pcall(function()
            if not supportedMoon(require("bookversion")) then return nil end
            require("ui.themes.widgets.text_viewer")
            return require("zhiye.ui")
        end)
        if ok and ui then ui.home(self.ui); return end
        require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
            text = "知页需要启用月读 0.8.10 或更新版本。",
        })
    end }
end

return Plugin
