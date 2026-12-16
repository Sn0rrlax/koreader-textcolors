--[[--
Color picker dialog for the textcolors plugin.

Shows a live preview of the text color on the background color, a swatch
palette, hue/saturation/brightness fine tuning, hex input and themes.

    ColorPicker:new{
        title = "Day colors",
        text = "#5B4636",
        bg = "#F4ECD8",
        get_custom_themes = function() return {...} end,
        save_custom_themes = function(list) ... end,
        callback = function(text, bg) ... end,
    }
--]]

local Blitbuffer = require("ffi/blitbuffer")
local ButtonDialog = require("ui/widget/buttondialog")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local InputDialog = require("ui/widget/inputdialog")
local LeftContainer = require("ui/widget/container/leftcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local util = require("textcolors_util")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local floor = math.floor

local PREVIEW_TITLE = _("Chapter One")
local PREVIEW_TEXT = _("It was a bright cold day in April, and the reading lamp glowed softly. She turned the page, and the words settled onto the paper like snow on a quiet street, each line easy on the eyes.")

---------------------------------------------------------------------------
-- A single tappable color square
---------------------------------------------------------------------------
local Swatch = InputContainer:extend{
    hex = nil,
    size = nil,
    selected = false,
    callback = nil,
}

function Swatch:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.size, h = self.size }
    self.ges_events = {
        TapSwatch = {
            GestureRange:new{
                ges = "tap",
                range = function() return self.dimen end,
            },
        },
    }
end

function Swatch:getSize()
    return Geom:new{ w = self.size, h = self.size }
end

function Swatch:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    local s = self.size
    bb:paintRectRGB32(x, y, s, s, util.toDisplayColor(self.hex, Screen.night_mode))
    if self.selected then
        -- Black outer ring + white inner ring, so it is visible on any color
        local bw = Size.border.thick * 2
        bb:paintBorder(x, y, s, s, bw, Blitbuffer.COLOR_BLACK)
        bb:paintBorder(x + bw, y + bw, s - 2 * bw, s - 2 * bw, bw, Blitbuffer.COLOR_WHITE)
    else
        bb:paintBorder(x, y, s, s, Size.border.thin, Blitbuffer.COLOR_DARK_GRAY)
    end
end

function Swatch:onTapSwatch()
    if self.callback then self.callback(self.hex) end
    return true
end

---------------------------------------------------------------------------
-- The picker dialog
---------------------------------------------------------------------------
local ColorPicker = InputContainer:extend{
    title = _("Colors"),
    text = "#000000",
    bg = "#FFFFFF",
    callback = nil,          -- function(text, bg) on Apply
    get_custom_themes = nil, -- function() -> list of {name, text, bg}
    save_custom_themes = nil, -- function(list)
    palette = "calm",        -- swatch set shown first: "calm" or "vivid"
    on_palette_change = nil, -- function(name), to remember the choice
}

function ColorPicker:init()
    self.text = util.normalize(self.text) or "#000000"
    self.bg = util.normalize(self.bg) or "#FFFFFF"
    self.orig_text, self.orig_bg = self.text, self.bg
    self.target = "text" -- which color the palette and sliders edit: "text" or "bg"
    if not util.PALETTES[self.palette] then self.palette = "calm" end
    self.hsv = {}
    self:syncHSV("text")
    self:syncHSV("bg")

    self.screen_w = Screen:getWidth()
    self.screen_h = Screen:getHeight()
    self.width = floor(math.min(self.screen_w, self.screen_h) * 0.94)

    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end
    self.ges_events.TapClose = {
        GestureRange:new{
            ges = "tap",
            range = Geom:new{ x = 0, y = 0, w = self.screen_w, h = self.screen_h },
        },
    }
    self:update()
end

-- Recompute the HSV state of a target from its hex value.
-- Keep the previous hue (and saturation) for grays/black, so that
-- nudging brightness or saturation doesn't jump to red.
function ColorPicker:syncHSV(target)
    local h, s, v = util.toHSV(self[target])
    local prev = self.hsv[target]
    if prev then
        if s < 0.5 or v < 0.5 then h = prev.h end
        if v < 0.5 then s = prev.s end
    end
    self.hsv[target] = { h = h, s = s, v = v }
end

function ColorPicker:setColor(target, hex, keep_hsv)
    self[target] = hex
    if not keep_hsv then self:syncHSV(target) end
end

function ColorPicker:adjust(component, delta)
    local hsv = self.hsv[self.target]
    if component == "h" then
        hsv.h = (hsv.h + delta) % 360
    else
        hsv[component] = util.clamp(hsv[component] + delta, 0, 100)
    end
    self:setColor(self.target, util.fromHSV(hsv.h, hsv.s, hsv.v), true)
    self:update()
end

function ColorPicker:getPreviewFace(size, bold)
    local face = Font:getFace(bold and "NotoSerif-Bold.ttf" or "NotoSerif-Regular.ttf", size)
    return face or Font:getFace(bold and "tfont" or "infofont", size)
end

function ColorPicker:buildPreview(inner_w)
    local night = Screen.night_mode
    local fg = util.toDisplayColor(self.text, night)
    local bg = util.toDisplayColor(self.bg, night)
    local pad = Size.padding.large * 2
    local text_w = inner_w - 2 * pad
    local preview_h = floor(self.screen_h * self.preview_ratio)

    local title = TextBoxWidget:new{
        text = PREVIEW_TITLE,
        face = self:getPreviewFace(26, true),
        bold = true,
        width = text_w,
        fgcolor = fg,
        bgcolor = bg,
        alignment = "center",
    }
    local body_h = preview_h - 2 * pad - title:getSize().h - Size.padding.default
    local body = TextBoxWidget:new{
        text = PREVIEW_TEXT,
        face = self:getPreviewFace(20),
        width = text_w,
        height = body_h,
        height_overflow_show_ellipsis = true,
        alignment = "left",
        justified = true,
        fgcolor = fg,
        bgcolor = bg,
    }
    return FrameContainer:new{
        width = inner_w,
        height = preview_h,
        padding = pad,
        margin = 0,
        bordersize = Size.border.thin,
        background = bg,
        VerticalGroup:new{
            align = "center",
            title,
            VerticalSpan:new{ width = Size.padding.default },
            body,
        },
    }
end

function ColorPicker:buildContrastLine(inner_w)
    local ratio = util.contrast(self.text, self.bg)
    local verdict
    if ratio >= 7 then
        verdict = _("excellent")
    elseif ratio >= 4.5 then
        verdict = _("good")
    elseif ratio >= 3 then
        verdict = _("low, may be tiring to read")
    else
        verdict = _("too low, hard to read")
    end
    return LeftContainer:new{
        dimen = Geom:new{ w = inner_w, h = Screen:scaleBySize(28) },
        TextWidget:new{
            text = T(_("Contrast %1:1 — %2"), string.format("%.1f", ratio), verdict),
            face = Font:getFace("smallinfofont"),
            max_width = inner_w,
        },
    }
end

function ColorPicker:buildPalette(inner_w)
    local cols = util.PALETTE_COLUMNS
    local gap = Screen:scaleBySize(6)
    local size = floor((inner_w - (cols - 1) * gap) / cols)
    size = math.min(size, floor(self.screen_h * self.swatch_ratio))
    local current = self[self.target]
    local group = VerticalGroup:new{ align = "center" }
    local row
    for i, hex in ipairs(util.PALETTES[self.palette]) do
        if (i - 1) % cols == 0 then
            if row then
                table.insert(group, row)
                table.insert(group, VerticalSpan:new{ width = gap })
            end
            row = HorizontalGroup:new{}
        else
            table.insert(row, HorizontalSpan:new{ width = gap })
        end
        table.insert(row, Swatch:new{
            hex = hex,
            size = size,
            selected = hex == current,
            callback = function(picked)
                self:setColor(self.target, picked)
                self:update()
            end,
        })
    end
    if row then table.insert(group, row) end
    return CenterContainer:new{
        dimen = Geom:new{ w = inner_w, h = group:getSize().h },
        group,
    }
end

function ColorPicker:buildAdjustRow(inner_w, label, component, small, big, unit)
    local hsv = self.hsv[self.target]
    local label_w = floor(inner_w * 0.36)
    local value = floor(hsv[component] + 0.5)
    if component == "h" then value = value % 360 end
    local row = HorizontalGroup:new{
        align = "center",
        LeftContainer:new{
            dimen = Geom:new{ w = label_w, h = Screen:scaleBySize(48) },
            TextWidget:new{
                text = T("%1  %2%3", label, value, unit),
                face = Font:getFace("cfont", 20),
                max_width = label_w - Size.padding.default,
            },
        },
    }
    local buttons = ButtonTable:new{
        width = inner_w - label_w,
        zero_sep = true,
        show_parent = self,
        buttons = {{
            { text = "−" .. big,   callback = function() self:adjust(component, -big) end },
            { text = "−" .. small, callback = function() self:adjust(component, -small) end },
            { text = "+" .. small, callback = function() self:adjust(component, small) end },
            { text = "+" .. big,   callback = function() self:adjust(component, big) end },
        }},
    }
    table.insert(row, buttons)
    return row
end

-- Layout sizes, from roomy to compact; update() picks the first that fits.
local LAYOUTS = {
    { preview = 0.17, swatch = 0.055 },
    { preview = 0.14, swatch = 0.045 },
    { preview = 0.11, swatch = 0.038 },
    { preview = 0.09, swatch = 0.032 },
}

function ColorPicker:update()
    local max_h = self.screen_h - 2 * Size.margin.default
    for i, layout in ipairs(LAYOUTS) do
        self.preview_ratio = layout.preview
        self.swatch_ratio = layout.swatch
        self:build()
        if self.frame:getSize().h <= max_h or i == #LAYOUTS then break end
        self.frame:free()
    end
    self[1] = CenterContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = self.screen_w, h = self.screen_h },
        self.frame,
    }
    UIManager:setDirty(self, function()
        return "ui", self.frame.dimen
    end)
end

function ColorPicker:build()
    local inner_w = self.width - 2 * Size.padding.large

    local title_bar = TitleBar:new{
        width = self.width,
        align = "left",
        with_bottom_line = true,
        title = self.title,
        title_shrink_font_to_fit = true,
        close_callback = function() self:onClose() end,
        show_parent = self,
    }

    local target_buttons = ButtonTable:new{
        width = inner_w,
        show_parent = self,
        buttons = {{
            {
                text = T(_("Text %1"), self.text),
                checked_func = function() return self.target == "text" end,
                callback = function()
                    self.target = "text"
                    self:update()
                end,
            },
            {
                text = T(_("Background %1"), self.bg),
                checked_func = function() return self.target == "bg" end,
                callback = function()
                    self.target = "bg"
                    self:update()
                end,
            },
        }},
    }

    local palette_names = { calm = _("Calm colors"), vivid = _("Vivid colors") }
    local palette_row = {}
    for __, name in ipairs(util.PALETTE_ORDER) do
        table.insert(palette_row, {
            text = palette_names[name] or name,
            font_bold = false,
            font_size = 18,
            checked_func = function() return self.palette == name end,
            callback = function()
                if self.palette == name then return end
                self.palette = name
                if self.on_palette_change then self.on_palette_change(name) end
                self:update()
            end,
        })
    end
    local palette_switch = ButtonTable:new{
        width = floor(inner_w * 0.8),
        show_parent = self,
        buttons = { palette_row },
    }
    local palette = self:buildPalette(inner_w)

    local action_buttons = ButtonTable:new{
        width = inner_w,
        show_parent = self,
        buttons = {
            {
                { text = _("Themes…"), callback = function() self:showThemes() end },
                { text = _("Hex…"), callback = function() self:showHexInput() end },
                {
                    text = _("Swap"),
                    callback = function()
                        local text, bg = self.text, self.bg
                        self:setColor("text", bg)
                        self:setColor("bg", text)
                        self:update()
                    end,
                },
                {
                    text = _("Undo all"),
                    enabled = self.text ~= self.orig_text or self.bg ~= self.orig_bg,
                    callback = function()
                        self:setColor("text", self.orig_text)
                        self:setColor("bg", self.orig_bg)
                        self:update()
                    end,
                },
            },
            {
                { text = _("Cancel"), callback = function() self:onClose() end },
                {
                    text = _("Apply"),
                    callback = function()
                        self:onClose()
                        if self.callback then self.callback(self.text, self.bg) end
                    end,
                },
            },
        },
    }

    local vspan = VerticalSpan:new{ width = Size.padding.large }
    local body = VerticalGroup:new{
        align = "center",
        vspan,
        self:buildPreview(inner_w),
        self:buildContrastLine(inner_w),
        vspan,
        target_buttons,
        vspan,
        palette_switch,
        VerticalSpan:new{ width = Size.padding.default },
        palette,
        vspan,
        self:buildAdjustRow(inner_w, _("Hue"), "h", 5, 30, "°"),
        self:buildAdjustRow(inner_w, _("Saturation"), "s", 2, 10, "%"),
        self:buildAdjustRow(inner_w, _("Brightness"), "v", 2, 10, "%"),
        vspan,
        action_buttons,
        vspan,
    }

    self.frame = FrameContainer:new{
        radius = Size.radius.window,
        padding = 0,
        margin = 0,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            align = "center",
            title_bar,
            CenterContainer:new{
                dimen = Geom:new{ w = self.width, h = body:getSize().h },
                body,
            },
        },
    }
end

function ColorPicker:applyTheme(theme)
    self:setColor("text", util.normalize(theme.text) or self.text)
    self:setColor("bg", util.normalize(theme.bg) or self.bg)
    self:update()
end

function ColorPicker:showThemes()
    local dialog
    local buttons = {}
    local row = {}
    local function add(btn)
        table.insert(row, btn)
        if #row == 2 then
            table.insert(buttons, row)
            row = {}
        end
    end
    local function flush()
        if #row > 0 then
            table.insert(buttons, row)
            row = {}
        end
    end
    local function addThemes(list)
        for __, theme in ipairs(list) do
            add({
                text = _(theme.name),
                callback = function()
                    UIManager:close(dialog)
                    self:applyTheme(theme)
                end,
            })
        end
        flush()
    end
    addThemes(util.THEMES)
    -- section heading (a disabled button reads as a label)
    table.insert(buttons, {{ text = _("Vivid"), enabled = false }})
    addThemes(util.VIVID_THEMES)

    local custom = self.get_custom_themes and self.get_custom_themes() or {}
    for idx, theme in ipairs(custom) do
        add({
            text = "★ " .. theme.name,
            callback = function()
                UIManager:close(dialog)
                self:applyTheme(theme)
            end,
            hold_callback = function()
                UIManager:show(ConfirmBox:new{
                    text = T(_("Delete your theme \"%1\"?"), theme.name),
                    ok_text = _("Delete"),
                    ok_callback = function()
                        table.remove(custom, idx)
                        if self.save_custom_themes then self.save_custom_themes(custom) end
                        UIManager:close(dialog)
                        self:showThemes()
                    end,
                })
            end,
        })
    end
    flush()

    if self.save_custom_themes then
        table.insert(buttons, {{
            text = _("Save current colors as a theme…"),
            callback = function()
                UIManager:close(dialog)
                self:showSaveTheme(custom)
            end,
        }})
    end

    dialog = ButtonDialog:new{
        title = #custom > 0 and _("Themes\n(long-press ★ themes to delete them)") or _("Themes"),
        title_align = "center",
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function ColorPicker:showSaveTheme(custom)
    local input
    input = InputDialog:new{
        title = _("Theme name"),
        input = "",
        input_hint = _("My theme"),
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(input) end,
            },
            {
                text = _("Save"),
                is_enter_default = true,
                callback = function()
                    local name = input:getInputText():gsub("^%s+", ""):gsub("%s+$", "")
                    if name == "" then name = _("My theme") end
                    UIManager:close(input)
                    table.insert(custom, { name = name, text = self.text, bg = self.bg })
                    self.save_custom_themes(custom)
                    UIManager:show(InfoMessage:new{
                        text = T(_("Saved theme \"%1\"."), name),
                        timeout = 2,
                    })
                end,
            },
        }},
    }
    UIManager:show(input)
    input:onShowKeyboard()
end

function ColorPicker:showHexInput()
    local input
    local target_name = self.target == "text" and _("Text color") or _("Background color")
    input = InputDialog:new{
        title = T(_("%1 (hex, e.g. #F4ECD8)"), target_name),
        input = self[self.target],
        buttons = {{
            {
                text = _("Cancel"),
                id = "close",
                callback = function() UIManager:close(input) end,
            },
            {
                text = _("Set"),
                is_enter_default = true,
                callback = function()
                    local hex = util.normalize(input:getInputText())
                    if not hex then
                        UIManager:show(InfoMessage:new{
                            text = _("Please enter a color as #RRGGBB, e.g. #3B2F1E."),
                            timeout = 3,
                        })
                        return
                    end
                    UIManager:close(input)
                    self:setColor(self.target, hex)
                    self:update()
                end,
            },
        }},
    }
    UIManager:show(input)
    input:onShowKeyboard()
end

function ColorPicker:onTapClose(arg, ges)
    if self.frame and self.frame.dimen and ges.pos:notIntersectWith(self.frame.dimen) then
        self:onClose()
    end
    return true
end

function ColorPicker:onClose()
    UIManager:close(self)
    return true
end

function ColorPicker:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "ui", self.frame.dimen
    end)
end

function ColorPicker:onShow()
    UIManager:setDirty(self, function()
        return "ui", self.frame.dimen
    end)
    return true
end

return ColorPicker
