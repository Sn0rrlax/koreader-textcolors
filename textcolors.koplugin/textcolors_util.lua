--[[--
Color helpers, palette and themes for the textcolors plugin.
Colors are stored as "#RRGGBB" strings.
--]]

local Blitbuffer = require("ffi/blitbuffer")

local floor = math.floor
local util = {}

local function clamp(v, lo, hi)
    if v < lo then return lo elseif v > hi then return hi end
    return v
end
util.clamp = clamp

function util.normalize(hex)
    if type(hex) ~= "string" then return nil end
    hex = hex:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^#", ""):upper()
    if #hex == 3 and hex:match("^%x%x%x$") then
        hex = hex:sub(1, 1):rep(2) .. hex:sub(2, 2):rep(2) .. hex:sub(3, 3):rep(2)
    end
    if #hex ~= 6 or not hex:match("^%x+$") then return nil end
    return "#" .. hex
end

function util.toRGB(hex)
    hex = util.normalize(hex) or "#000000"
    return tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16)
end

function util.fromRGB(r, g, b)
    return string.format("#%02X%02X%02X",
        clamp(floor(r + 0.5), 0, 255), clamp(floor(g + 0.5), 0, 255), clamp(floor(b + 0.5), 0, 255))
end

-- 0xRRGGBB integer, as expected by crengine's setBackgroundColor()
function util.toInt(hex)
    local r, g, b = util.toRGB(hex)
    return r * 0x10000 + g * 0x100 + b
end

function util.invert(hex)
    local r, g, b = util.toRGB(hex)
    return util.fromRGB(255 - r, 255 - g, 255 - b)
end

function util.isGray(hex)
    local r, g, b = util.toRGB(hex)
    return r == g and g == b
end

function util.toColor(hex)
    local r, g, b = util.toRGB(hex)
    return Blitbuffer.ColorRGB32(r, g, b, 0xFF)
end

-- Color as it must be painted so that it *displays* as `hex`:
-- in night mode the whole screen gets inverted, so pre-invert it.
function util.toDisplayColor(hex, night_mode)
    if night_mode then hex = util.invert(hex) end
    return util.toColor(hex)
end

-- Grayscale (Color8) approximation, for widgets that only support gray (e.g. the status bar text)
function util.toGray(hex)
    local r, g, b = util.toRGB(hex)
    local luma = 0.299 * r + 0.587 * g + 0.114 * b
    return Blitbuffer.Color8(clamp(floor(luma + 0.5), 0, 255))
end

-- h in [0,360), s,v in [0,100]
function util.toHSV(hex)
    local r, g, b = util.toRGB(hex)
    r, g, b = r / 255, g / 255, b / 255
    local max, min = math.max(r, g, b), math.min(r, g, b)
    local d = max - min
    local h = 0
    if d > 0 then
        if max == r then
            h = 60 * (((g - b) / d) % 6)
        elseif max == g then
            h = 60 * ((b - r) / d + 2)
        else
            h = 60 * ((r - g) / d + 4)
        end
    end
    local s = max == 0 and 0 or d / max
    return h, s * 100, max * 100
end

function util.fromHSV(h, s, v)
    h = h % 360
    s = clamp(s, 0, 100) / 100
    v = clamp(v, 0, 100) / 100
    local c = v * s
    local x = c * (1 - math.abs((h / 60) % 2 - 1))
    local m = v - c
    local r, g, b
    if h < 60 then r, g, b = c, x, 0
    elseif h < 120 then r, g, b = x, c, 0
    elseif h < 180 then r, g, b = 0, c, x
    elseif h < 240 then r, g, b = 0, x, c
    elseif h < 300 then r, g, b = x, 0, c
    else r, g, b = c, 0, x end
    return util.fromRGB((r + m) * 255, (g + m) * 255, (b + m) * 255)
end

local function channel(c)
    c = c / 255
    if c <= 0.03928 then return c / 12.92 end
    return ((c + 0.055) / 1.055) ^ 2.4
end

function util.luminance(hex)
    local r, g, b = util.toRGB(hex)
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
end

-- WCAG contrast ratio, 1..21
function util.contrast(a, b)
    local la, lb = util.luminance(a), util.luminance(b)
    if la < lb then la, lb = lb, la end
    return (la + 0.05) / (lb + 0.05)
end

-- Swatch sets shown in the picker, 8 per row.
-- "calm": muted tones, easiest on the eyes for long reading.
-- "vivid": stronger colors that still show clearly on Kaleido color e-ink,
--          whose color filter makes everything look less saturated.
util.PALETTES = {
    calm = {
        -- neutrals
        "#FFFFFF", "#F0F0F0", "#DDDDDD", "#BBBBBB", "#888888", "#555555", "#222222", "#000000",
        -- warm paper tones
        "#FFF8E7", "#F8F4EA", "#F4ECD8", "#EADBC0", "#D9CBB0", "#F7E6E6", "#FBE3CF", "#FFF2B3",
        -- cool paper tones
        "#E6F0E0", "#D5E6CC", "#E3ECF5", "#CFE0F0", "#EAE4F2", "#DDF2F0", "#E8EEDD", "#C9D6C9",
        -- inks
        "#3B2F1E", "#5B4636", "#6B3E26", "#4A1E1E", "#1E3A2B", "#1F2A44", "#2B2B40", "#333F4F",
        -- dark backgrounds / light inks (for dark themes)
        "#101010", "#2B2118", "#14201A", "#101826", "#C8D3E0", "#BFD8C4", "#D9CBB0", "#E0E0E0",
    },
    vivid = {
        -- light, clearly tinted backgrounds
        "#FFE9A8", "#FFD89B", "#FFC9B5", "#FFC2D1", "#E8C8F5", "#C9D4FF", "#BDE3FF", "#B8F0E0",
        -- stronger backgrounds
        "#FFE066", "#FFB870", "#FF9E8A", "#FF9EC4", "#C99CF0", "#8FB3FF", "#7FD4F5", "#8EE6A0",
        -- bright colors (headline-strength text, bold backgrounds)
        "#E53935", "#FB8C00", "#F9A825", "#43A047", "#00897B", "#1E88E5", "#5E35B1", "#D81B60",
        -- deep colored inks, readable as body text on light backgrounds
        "#B71C1C", "#BF360C", "#827717", "#1B5E20", "#006064", "#0D47A1", "#311B92", "#880E4F",
        -- deep colored backgrounds, for dark themes
        "#4A1010", "#4A2A00", "#0F3D20", "#003C40", "#0B2559", "#2E1260", "#5A0F36", "#26323F",
    },
}
util.PALETTE_ORDER = { "calm", "vivid" }
util.PALETTE = util.PALETTES.calm -- kept for compatibility
util.PALETTE_COLUMNS = 8

-- Built-in themes: { name, text, bg }
util.THEMES = {
    { name = "Black on white",  text = "#000000", bg = "#FFFFFF" },
    { name = "Paper",           text = "#222222", bg = "#F8F4EA" },
    { name = "Sepia",           text = "#5B4636", bg = "#F4ECD8" },
    { name = "Dark sepia",      text = "#3B2F1E", bg = "#EADBC0" },
    { name = "Sage",            text = "#1E3A2B", bg = "#DDEBD7" },
    { name = "Sky",             text = "#1F2A44", bg = "#E3ECF5" },
    { name = "Lavender",        text = "#2B2B40", bg = "#EAE4F2" },
    { name = "Soft gray",       text = "#222222", bg = "#DDDDDD" },
    { name = "Dark",            text = "#C8C8C8", bg = "#151515" },
    { name = "Night sepia",     text = "#D9CBB0", bg = "#2B2118" },
    { name = "Midnight blue",   text = "#C8D3E0", bg = "#101826" },
    { name = "Forest night",    text = "#BFD8C4", bg = "#14201A" },
}

-- Vivid themes, listed after the calm ones
util.VIVID_THEMES = {
    { name = "Sunshine",        text = "#4A2A00", bg = "#FFE9A8" },
    { name = "Peach",           text = "#5A0F36", bg = "#FFC9B5" },
    { name = "Rose",            text = "#4A1010", bg = "#FFC2D1" },
    { name = "Lilac",           text = "#2E1260", bg = "#E8C8F5" },
    { name = "Ocean",           text = "#0B2559", bg = "#BDE3FF" },
    { name = "Mint",            text = "#0F3D20", bg = "#B8F0E0" },
    { name = "Lemon",           text = "#0B2559", bg = "#FFE066" },
    { name = "Coral",           text = "#2E1260", bg = "#FF9E8A" },
    { name = "Deep ocean",      text = "#BDE3FF", bg = "#0B2559" },
    { name = "Grape night",     text = "#E8C8F5", bg = "#2E1260" },
    { name = "Wine night",      text = "#FFC2D1", bg = "#5A0F36" },
    { name = "Forest glow",     text = "#B8F0E0", bg = "#0F3D20" },
}

util.DEFAULT_DAY = { text = "#5B4636", bg = "#F4ECD8" }
util.DEFAULT_NIGHT = { text = "#D9CBB0", bg = "#2B2118" }

return util
