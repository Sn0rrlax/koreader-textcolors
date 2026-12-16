--[[--
Text & background colors for reflowable books (EPUB, FB2, MOBI, HTML, TXT...).

- Page background: set through crengine's own background color, so it fills
  the whole page including margins.
- Text color: a CSS rule appended to the style tweaks CSS.
- Night mode: KOReader inverts the whole screen, so either the plugin steps
  aside (default), or it applies pre-inverted "night colors" so that they
  show on screen exactly as picked.

PDF/DjVu/CBZ documents and the KOReader menus are not touched.

@module koplugin.textcolors
--]]

local Dispatcher = require("dispatcher")
local Device = require("device")
local Event = require("ui/event")
local InfoMessage = require("ui/widget/infomessage")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Blitbuffer = require("ffi/blitbuffer")
local ColorPicker = require("textcolors_picker")
local util = require("textcolors_util")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

local SETTINGS_KEY = "textcolors"
local DOC_DISABLED_KEY = "textcolors_disabled"

local TextColors = WidgetContainer:extend{
    name = "textcolors",
    is_doc_only = true,
}

local function defaultSettings()
    return {
        enabled = false,
        text = util.DEFAULT_DAY.text,
        bg = util.DEFAULT_DAY.bg,
        night_enabled = false,
        night_text = util.DEFAULT_NIGHT.text,
        night_bg = util.DEFAULT_NIGHT.bg,
        override_all_text = true,  -- also recolor text the book styles itself (headings, links...)
        color_status_bar = true,   -- paint KOReader's bottom status bar with the page colors
        custom_themes = {},
        palette = "calm",          -- swatch set the picker opens with
    }
end

function TextColors:init()
    -- Only for crengine (reflowable) documents
    if not self.ui or not self.ui.document or self.ui.document.provider ~= "crengine"
            or not self.ui.styletweak then
        return
    end
    self.settings = G_reader_settings:readSetting(SETTINGS_KEY) or {}
    for k, v in pairs(defaultSettings()) do
        if self.settings[k] == nil then self.settings[k] = v end
    end
    self.last_css = nil

    self:hookStyleTweaks()
    self:hookStatusBar()
    self:hookNightmodeImages()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
end

function TextColors:saveSettings()
    G_reader_settings:saveSetting(SETTINGS_KEY, self.settings)
end

---------------------------------------------------------------------------
-- What should be applied right now
---------------------------------------------------------------------------

function TextColors:isEnabledForBook()
    return self.settings.enabled
        and not (self.ui.doc_settings and self.ui.doc_settings:isTrue(DOC_DISABLED_KEY))
end

-- Returns the colors to hand to the renderer (text, bg), or nil when we
-- should leave the book alone. In night mode the screen is inverted after
-- rendering, so the night colors are pre-inverted here.
function TextColors:getRenderColors()
    if not self:isEnabledForBook() then return nil end
    if Screen.night_mode then
        if not self.settings.night_enabled then return nil end
        return util.invert(self.settings.night_text), util.invert(self.settings.night_bg)
    end
    return self.settings.text, self.settings.bg
end

-- In night mode with color rendering, crengine itself pre-inverts every
-- non-gray CSS color (so colored text keeps its hue once the screen is
-- inverted), but leaves pure grays alone. Account for that, so the text
-- ends up on screen exactly as picked. (The page background color is not
-- affected by this, nor is KOReader's status bar.)
function TextColors:crengineInvertsColors()
    local doc = self.ui.document
    return Screen.night_mode and doc.render_color and doc._nightmode_images ~= false
end

function TextColors:getCssTextColor()
    local text = self:getRenderColors()
    if not text then return nil end
    if self:crengineInvertsColors() and not util.isGray(text) then
        -- undo our pre-inversion: crengine will do it
        return util.invert(text)
    end
    return text
end

function TextColors:buildCss()
    local text = self:getCssTextColor()
    if not text then return nil end
    local selector = self.settings.override_all_text and "body, body *" or "body"
    -- Also neutralize backgrounds the book sets on html/body, which would
    -- otherwise cover our page color in the text area.
    return string.format(
        "/* textcolors plugin */\n%s { color: %s !important; }\nhtml, body { background-color: transparent !important; }",
        selector, text)
end

---------------------------------------------------------------------------
-- Hooks into KOReader
---------------------------------------------------------------------------

-- Append our CSS to whatever the style tweaks module produces. ReaderTypeset
-- calls getCssText() whenever it (re)applies the stylesheet.
function TextColors:hookStyleTweaks()
    local plugin = self
    local styletweak = self.ui.styletweak
    local orig_getCssText = styletweak.getCssText
    styletweak.getCssText = function(this)
        local css = orig_getCssText(this)
        local ok, extra = pcall(plugin.buildCss, plugin)
        if not ok then
            logger.warn("textcolors: failed building CSS:", extra)
            extra = nil
        end
        plugin.last_css = extra
        if extra then
            css = (css and css ~= "") and (css .. "\n" .. extra) or extra
        end
        return css
    end
end

-- The bottom status bar is drawn by KOReader (white by default); give it the
-- page background so it doesn't show as a white strip.
function TextColors:hookStatusBar()
    local footer = self.ui.view and self.ui.view.footer
    if not footer then return end
    local plugin = self
    local orig_paintTo = footer.paintTo
    footer.paintTo = function(this, bb, x, y)
        local text, bg
        if plugin.settings.color_status_bar then
            text, bg = plugin:getRenderColors()
        end
        if this.footer_content then
            this.footer_content.background = bg and util.toColor(bg) or Blitbuffer.COLOR_WHITE
        end
        if this.footer_text then
            -- The status bar text only supports gray levels
            this.footer_text.fgcolor = text and util.toGray(text) or Blitbuffer.COLOR_BLACK
        end
        return orig_paintTo(this, bb, x, y)
    end
end

-- The "invert images in night mode" option also decides whether crengine
-- inverts colored text (see crengineInvertsColors), so follow its changes.
function TextColors:hookNightmodeImages()
    local plugin = self
    local doc = self.ui.document
    local orig = doc.setNightmodeImages
    if not orig then return end
    doc.setNightmodeImages = function(this, toggle)
        orig(this, toggle)
        if plugin.ui and plugin.ui.document == this and Screen.night_mode then
            plugin:scheduleApply()
        end
    end
end

-- Push the current colors to the document and repaint.
function TextColors:apply()
    local doc = self.ui.document
    if not doc then return end
    local _text, bg = self:getRenderColors()
    if bg then
        doc:setBackgroundColor(util.toInt(bg))
    else
        -- back to KOReader's own (normally white) background
        doc:setBackgroundColor(G_reader_settings:readSetting("cre_background_color"))
    end
    if doc.resetCallCache then doc:resetCallCache() end

    local new_css = self:buildCss()
    if new_css ~= self.last_css then
        -- Re-applies the stylesheet (our hook appends new_css) and re-renders
        self.ui:handleEvent(Event:new("ApplyStyleSheet"))
    end
    UIManager:setDirty(self.ui.dialog, "full")
end

function TextColors:scheduleApply()
    -- Let other handlers (e.g. night mode toggling) finish first
    UIManager:nextTick(function()
        if self.ui and self.ui.document then self:apply() end
    end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

function TextColors:onReaderReady()
    if not self.settings then return end
    -- The CSS was already included when the book was opened; set the page color.
    self:apply()
end

function TextColors:onToggleNightMode()
    if self.settings then self:scheduleApply() end
end

function TextColors:onSetNightMode()
    if self.settings then self:scheduleApply() end
end

function TextColors:onColorRenderingUpdate()
    if self.settings then self:scheduleApply() end
end

function TextColors:onDispatcherRegisterActions()
    Dispatcher:registerAction("textcolors_toggle", {
        category = "none",
        event = "ToggleTextColors",
        title = _("Toggle custom text & background colors"),
        reader = true,
    })
    Dispatcher:registerAction("textcolors_picker", {
        category = "none",
        event = "ShowTextColorsPicker",
        title = _("Choose text & background colors"),
        reader = true,
    })
end

function TextColors:onToggleTextColors()
    if not self.settings then return end
    self:setEnabled(not self.settings.enabled)
    Notification:notify(self.settings.enabled and _("Custom colors on") or _("Custom colors off"))
    return true
end

function TextColors:onShowTextColorsPicker()
    if not self.settings then return end
    self:showPicker(Screen.night_mode and self.settings.night_enabled)
    return true
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------

function TextColors:setEnabled(enabled)
    self.settings.enabled = enabled
    self:saveSettings()
    self:apply()
end

function TextColors:warnIfNoColor()
    if Screen:isColorEnabled() then return end
    local text
    if Screen:isColorScreen() then
        text = _("Color rendering is turned off, so your colors will show as shades of gray.\n\nTurn it on in Settings → Screen → Color rendering.")
    else
        text = _("This device has no color screen, so your colors will show as shades of gray.")
    end
    UIManager:show(InfoMessage:new{ text = text })
end

function TextColors:showPicker(night)
    local s = self.settings
    UIManager:show(ColorPicker:new{
        title = night and _("Night mode colors") or _("Text & background colors"),
        text = night and s.night_text or s.text,
        bg = night and s.night_bg or s.bg,
        get_custom_themes = function()
            return s.custom_themes
        end,
        save_custom_themes = function(list)
            s.custom_themes = list
            self:saveSettings()
        end,
        palette = s.palette,
        on_palette_change = function(name)
            s.palette = name
            self:saveSettings()
        end,
        callback = function(text, bg)
            if night then
                s.night_text, s.night_bg = text, bg
                s.night_enabled = true
            else
                s.text, s.bg = text, bg
            end
            s.enabled = true
            if self.ui.doc_settings then
                self.ui.doc_settings:delSetting(DOC_DISABLED_KEY)
            end
            self:saveSettings()
            self:apply()
        end,
    })
    self:warnIfNoColor()
end

function TextColors:addToMainMenu(menu_items)
    local s = self.settings
    menu_items.textcolors = {
        text = _("Text & background colors"),
        sorting_hint = "typeset",
        sub_item_table = {
            {
                text = _("Use custom colors"),
                checked_func = function() return s.enabled end,
                callback = function()
                    self:setEnabled(not s.enabled)
                    if s.enabled then self:warnIfNoColor() end
                end,
            },
            {
                text = _("Use them in this book"),
                enabled_func = function() return s.enabled end,
                checked_func = function()
                    return not self.ui.doc_settings:isTrue(DOC_DISABLED_KEY)
                end,
                callback = function()
                    if self.ui.doc_settings:isTrue(DOC_DISABLED_KEY) then
                        self.ui.doc_settings:delSetting(DOC_DISABLED_KEY)
                    else
                        self.ui.doc_settings:makeTrue(DOC_DISABLED_KEY)
                    end
                    self:apply()
                end,
                separator = true,
            },
            {
                text_func = function()
                    return T(_("Choose colors… (%1 on %2)"), s.text, s.bg)
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    self:showPicker(false)
                    if touchmenu_instance then touchmenu_instance:closeMenu() end
                end,
            },
            {
                text = _("Night mode"),
                sub_item_table = {
                    {
                        text = _("Use custom colors in night mode"),
                        help_text = _([[When off, night mode simply inverts the page as usual (and your day colors are not used).
When on, these colors are shown in night mode instead, exactly as picked.]]),
                        checked_func = function() return s.night_enabled end,
                        callback = function()
                            s.night_enabled = not s.night_enabled
                            self:saveSettings()
                            if Screen.night_mode then self:apply() end
                        end,
                    },
                    {
                        text_func = function()
                            return T(_("Choose night colors… (%1 on %2)"), s.night_text, s.night_bg)
                        end,
                        keep_menu_open = true,
                        callback = function(touchmenu_instance)
                            self:showPicker(true)
                            if touchmenu_instance then touchmenu_instance:closeMenu() end
                        end,
                    },
                },
                separator = true,
            },
            {
                text = _("Recolor all text"),
                help_text = _([[When on, every piece of text uses your text color, including headings, links and text the book colors itself.
When off, only the book's default text color is replaced.]]),
                checked_func = function() return s.override_all_text end,
                callback = function()
                    s.override_all_text = not s.override_all_text
                    self:saveSettings()
                    self:apply()
                end,
            },
            {
                text = _("Color the status bar too"),
                checked_func = function() return s.color_status_bar end,
                callback = function()
                    s.color_status_bar = not s.color_status_bar
                    self:saveSettings()
                    self:apply()
                end,
            },
        },
    }
end

return TextColors
