--[[
Panel inferior estilo iOS 27 (Liquid Glass), separado de los lados y pegado abajo.
Solo cambia la apariencia: las opciones salen de KOReader y cada toque llama a
los mismos métodos de ConfigDialog que usa el menú original.
--]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Event = require("ui/event")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local IconWidget = require("ui/widget/iconwidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local Notification = require("ui/widget/notification")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local _ = require("gettext")
local Screen = Device.screen

local floor, ceil, sqrt, abs = math.floor, math.ceil, math.sqrt, math.abs
local min, max = math.min, math.max

local DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
if not DIR:match("^/") and not DIR:match("^%./") then DIR = "./" .. DIR end
local FONT_REG = DIR .. "fonts/Inter-Regular.otf"
local FONT_BOLD = DIR .. "fonts/Inter-SemiBold.otf"
-- KOReader hasta v2026.07 antepone siempre "./fonts/" al nombre: una ruta
-- "./plugins/..." no existe ahí y Font:getFace devuelve nil. Con "../" la ruta
-- sale de fonts/ y sirve en las versiones antiguas y en las nuevas.
local function candidates(file)
    local list = { file, "cfont" }
    if not DIR:match("^/") then
        table.insert(list, 1, "../" .. (file:gsub("^%./", "")))
    end
    return list
end
local FONT_CANDIDATES = { [false] = candidates(FONT_REG), [true] = candidates(FONT_BOLD) }
local font_name = {}

-- Carga Inter-SemiBold real en lugar de negrita sintética (más nítido en E-Ink).
-- Devuelve face, synthetic_bold.
local function sheetFace(size, bold)
    local key = bold and true or false
    if font_name[key] then
        local f = Font:getFace(font_name[key], size)
        if f then return f, (key and font_name[key] == "cfont") end
    end
    for _, name in ipairs(FONT_CANDIDATES[key]) do
        local ok, f = pcall(Font.getFace, Font, name, size)
        if ok and f then
            font_name[key] = name
            return f, (key and name == "cfont")
        end
    end
    return Font:getFace("cfont", size), key
end
local SIDE_MARGIN = 0.035       -- separación lateral (fracción del ancho de pantalla)

---------------------------------------------------------------- COLORES
local function rgb(hex)
    return Blitbuffer.ColorRGB32(floor(hex / 65536) % 256, floor(hex / 256) % 256, hex % 256, 0xFF)
end

local cached_palette
local function palette()
    if cached_palette then return cached_palette end
    local color = Device:hasColorScreen()
    cached_palette = {
        glass_top = 0xF6, glass_bottom = 0xEE,      -- degradado del panel (grises)
        edge = rgb(0x969696), card = rgb(0xFFFFFF), rim = rgb(0xE2E2E2),
        line    = rgb(0xDADADA), track = rgb(0xE0E0E0), pill = rgb(0xFFFFFF),
        pilledge = rgb(0xC0C0C0), shadow = rgb(0xCCCCCC), chip = rgb(0xE2E2E2),
        white = rgb(0xFFFFFF), dark = rgb(0x1C1C1E), off = rgb(0xCCCCCC),
        offedge = rgb(0xC0C0C0), close = rgb(0x3A3A3C),
        on      = rgb(color and 0x34C759 or 0x1C1C1E),
        accent  = rgb(color and 0x0A84FF or 0x1C1C1E),
    }
    return cached_palette
end

-- Nombre de cada pestaña según su icono
local TITLES = {
    ["appbar.rotation"] = _("Rotation"), ["appbar.crop"] = _("Crop"),
    ["appbar.pagefit"] = _("Page fit"), ["appbar.pageview"] = _("Layout"),
    ["appbar.textsize"] = _("Text"), ["appbar.contrast"] = _("Contrast"),
    ["appbar.settings"] = _("Settings"),
}

-- Opciones de dos estados (apagado, encendido) que se muestran como interruptor
local SWITCHES = {
    visible_pages = true, sync_t_b_page_margins = true, status_line = true,
    embedded_css = true, embedded_fonts = true, nightmode_images = true,
    page_opt = true, forced_ocr = true, hw_dithering = true, sw_dithering = true,
    text_wrap = true, nightmode_document = true, background_cleanup = true,
    detect_indent = true,
}

---------------------------------------------------------------- DIBUJO
local function blend(bb, x, y, c, a)
    if a <= 0.004 or x < 0 or y < 0 or x >= bb:getWidth() or y >= bb:getHeight() then return end
    if a >= 0.996 then
        bb:paintRectRGB32(x, y, 1, 1, c)
        return
    end
    local old = bb:getPixel(x, y):getColorRGB32()
    local k = 1 - a
    bb:paintRectRGB32(x, y, 1, 1, Blitbuffer.ColorRGB32(
        floor(old.r * k + c.r * a + 0.5), floor(old.g * k + c.g * a + 0.5),
        floor(old.b * k + c.b * a + 0.5), 0xFF))
end

-- Rectángulo redondeado con bordes suavizados (solo las esquinas van por píxel)
local function round(bb, x, y, w, h, r, c)
    r = floor(min(r, w / 2, h / 2))
    bb:paintRectRGB32(x, y + r, w, h - 2 * r, c)
    bb:paintRectRGB32(x + r, y, w - 2 * r, r, c)
    bb:paintRectRGB32(x + r, y + h - r, w - 2 * r, r, c)
    for j = 0, r - 1 do
        for i = 0, r - 1 do
            local a = max(0, min(1, r - sqrt((r - i - 0.5) ^ 2 + (r - j - 0.5) ^ 2) + 0.5))
            blend(bb, x + i, y + j, c, a)
            blend(bb, x + w - 1 - i, y + j, c, a)
            blend(bb, x + i, y + h - 1 - j, c, a)
            blend(bb, x + w - 1 - i, y + h - 1 - j, c, a)
        end
    end
end

local function outlined(bb, x, y, w, h, r, fill, edge, t)
    round(bb, x, y, w, h, r, edge)
    round(bb, x + t, y + t, w - 2 * t, h - 2 * t, r - t, fill)
end

local function U(v) return Screen:scaleBySize(v) end

-- Pieza "de vidrio" elevada: sombra corta debajo y borde fino
local function lens(bb, c, x, y, w, h, fill, edge)
    round(bb, x, y + U(2), w, h, h, c.shadow)
    outlined(bb, x, y, w, h, h, fill, edge or c.pilledge, max(1, U(1)))
end

-- Fondo del panel: esquinas redondas solo arriba y degradado vertical (grises).
-- Llega hasta el borde inferior.
local function sheetShape(bb, x, y, w, h, r, top, bottom)
    for j = 0, h - 1 do
        local g = floor(top + (bottom - top) * j / max(1, h - 1) + 0.5)
        local c = Blitbuffer.ColorRGB32(g, g, g, 0xFF)
        if j >= r then
            bb:paintRectRGB32(x, y + j, w, 1, c)
        else
            bb:paintRectRGB32(x + r, y + j, w - 2 * r, 1, c)
            for i = 0, r - 1 do
                local a = max(0, min(1, r - sqrt((r - i - 0.5) ^ 2 + (r - j - 0.5) ^ 2) + 0.5))
                blend(bb, x + i, y + j, c, a)
                blend(bb, x + w - 1 - i, y + j, c, a)
            end
        end
    end
end

-- Texto centrado verticalmente en cy; align: "left" (desde x) o "center" (en x)
local function text(bb, str, x, cy, size, o)
    o = o or {}
    local face, synth_bold = sheetFace(size, o.bold)
    local label = TextWidget:new{
        text = str, face = face, bold = synth_bold or nil,
        fgcolor = Blitbuffer.Color8(o.gray or 0x1C), max_width = o.max_width,
    }
    local s = label:getSize()
    local tx = o.align == "center" and x - floor(s.w / 2) or x
    label:paintTo(bb, tx, cy - floor(s.h / 2))
    label:free()
end

-- Iconos propios del plugin (carpeta icons/); si falta alguno, el de KOReader
local own_icons = {}
local function ownIcon(name)
    if own_icons[name] == nil then
        local path = DIR .. "icons/" .. name .. ".svg"
        local file = io.open(path, "r")
        if file then file:close() end
        own_icons[name] = file and path or false
    end
    return own_icons[name] or nil
end

local function icon(bb, name, cx, cy, size, dim)
    local widget = IconWidget:new{ icon = name, file = ownIcon(name),
        width = size, height = size, alpha = true, dim = dim }
    widget:paintTo(bb, cx - floor(size / 2), cy - floor(size / 2))
    widget:free()
end

local function dots(bb, cx, cy, c)
    local d = U(4)
    for i = -1, 1 do round(bb, cx + i * U(7) - floor(d / 2), cy - floor(d / 2), d, d, d, c) end
end

---------------------------------------------------------------- OPCIONES
local function visible(config, option)
    local show = option.show
    if option.show_func then show = option.show_func(config.configurable, config.document) end
    return show ~= false
end

local function nearest(values, value)
    local best, best_diff
    for i, v in ipairs(values) do
        local a, b = value, v
        if type(a) == "table" then a, b = a[1], type(b) == "table" and b[1] or b end
        local diff
        if type(a) == "number" and type(b) == "number" then
            diff = abs(a - b)
        elseif a == b then
            diff = 0
        end
        if v == value then return i end
        if diff and (not best_diff or diff <= best_diff) then best, best_diff = i, diff end
    end
    return best
end

-- Posición seleccionada, con las mismas reglas que el menú original
local function currentIndex(config, option)
    if not option.name then return end
    local value
    if option.current_func then value = option.current_func() end
    value = value or config.configurable[option.name]
    if value == nil then return end
    if option.values then return nearest(option.values, value) end
    for i, arg in ipairs(option.args or {}) do
        if arg == value then return i end
    end
end

local function defaultsOf(config, option)
    local p = option.more_options_param
    if p and p.names then
        return { config:findOptionByName(p.names[1]).default_value,
                 config:findOptionByName(p.names[2]).default_value }
    end
    return option.default_value
end

local function withSource(source, fn)
    Notification:setNotifySource(source)
    fn()
    UIManager:tickAfterNext(function() Notification:resetNotifySource() end)
end

local function more(config, option, arg, name_text)
    if option.show_true_value_func and option.more_options_param
            and not option.more_options_param.show_true_value_func then
        option.more_options_param.show_true_value_func = option.show_true_value_func
    end
    withSource(Notification.SOURCE_BOTTOM_MENU_MORE, function()
        config:onConfigMoreChoose(option.values, defaultsOf(config, option), option.name,
            option.event, arg, name_text, option.more_options_param)
    end)
end

local function choose(config, option, position, source)
    withSource(source, function()
        config:onConfigChoose(option.values, option.name, option.event, option.args,
            position, option.hide_on_apply)
    end)
end

---------------------------------------------------------------- PANEL
local Sheet = InputContainer:extend{
    config = nil,       -- el ConfigDialog de KOReader
}

function Sheet:init()
    local config = self.config
    local panel = config.config_options[config.panel_index] or config.config_options[1]
    self.tab_icon = panel.icon
    self.rows = {}
    for _, option in ipairs(panel.options) do
        if visible(config, option) then
            local top = option.name == "font_fine_tune" and option.toggle
            table.insert(self.rows, top and 1 or #self.rows + 1, option)
        end
    end

    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.header, self.bar, self.gap = U(50), U(58), U(6)
    local fixed = self.header + self.bar + 2 * self.gap
    local n = max(1, #self.rows)
    self.row_h = min(U(52), floor((floor(sh * 0.92) - fixed) / n))
    local h = fixed + n * self.row_h
    -- espacio leve a los lados; abajo queda pegado al borde
    local side = floor(sw * SIDE_MARGIN)
    self.dimen = Geom:new{ x = side, y = sh - h, w = sw - 2 * side, h = h }
    local full = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    self.ges_events = {
        TapSheet = { GestureRange:new{ ges = "tap", range = full } },
        HoldSheet = { GestureRange:new{ ges = "hold", range = full } },
    }
    self.zones = {}
end

function Sheet:getSize() return self.dimen end

function Sheet:zone(x, y, w, h, tap, hold)
    table.insert(self.zones, { x = x, y = y, w = w, h = h, tap = tap, hold = hold })
end

---------------------------------------------------------------- CONTROLES
function Sheet:drawSwitch(bb, option, x, cy, w, current, enabled)
    local c, config = self.colors, self.config
    local tw, th = U(60), U(29)
    local tx, ty = x + w - tw, cy - floor(th / 2)
    local on = current == 2
    local track = on and (enabled and c.on or c.offedge) or c.off
    round(bb, tx, ty, tw, th, th, track)
    local kw, kh = U(36), th - 2 * U(2)
    local kx = on and tx + tw - kw - U(2) or tx + U(2)
    outlined(bb, kx, ty + U(2), kw, kh, kh, c.white, on and c.white or c.offedge, max(1, U(1)))
    if enabled then
        local position = on and 1 or 2
        self:zone(tx - U(10), ty - U(8), tw + U(20), th + U(16),
            function() choose(config, option, position, Notification.SOURCE_BOTTOM_MENU_TOGGLE) end,
            function() config:onMakeDefault(option.name, option.name_text,
                option.values or option.args, option.toggle, current or 1) end)
    end
end

function Sheet:drawSegments(bb, option, name_text, x, cy, w, current, enabled)
    local c, config = self.colors, self.config
    local labels = {}
    for i, label in ipairs(option.toggle) do labels[i] = label end
    if option.more_options then table.insert(labels, "⋮") end
    local n = #labels
    local rows = option.row_count or 1
    local per_row = ceil(n / rows)
    local h = min(U(36) * rows, self.row_h - U(8))
    local y = cy - floor(h / 2)
    local fine = option.name == "font_fine_tune"
    round(bb, x, y, w, h, U(18), c.track)

    local more_w = option.more_options and rows == 1 and min(U(44), floor(w / n)) or nil
    local seg_w = more_w and floor((w - more_w) / (n - 1)) or floor(w / per_row)
    local seg_h = floor(h / rows)
    for i, label in ipairs(labels) do
        local col, row = (i - 1) % per_row, floor((i - 1) / per_row)
        local sx, sy = x + col * seg_w, y + row * seg_h
        local this_w = (label == "⋮" and more_w) or seg_w
        local mid_x, mid_y = sx + floor(this_w / 2), sy + floor(seg_h / 2)
        local selected = i == current and not fine and label ~= "⋮"
        if selected then
            lens(bb, c, sx + U(2), sy + U(2), this_w - U(4), seg_h - U(5), c.pill)
        elseif col > 0 and i - 1 ~= current then
            bb:paintRectRGB32(sx, sy + U(9), 1, seg_h - U(18), c.offedge)
        end
        local gray = enabled and 0x1C or 0x8A
        if label == "⋮" then
            dots(bb, mid_x, mid_y, enabled and c.dark or c.offedge)
        elseif fine then
            text(bb, "A", mid_x, mid_y, i == 1 and 14 or 24, { align = "center", gray = gray })
        else
            text(bb, label, mid_x, mid_y, 14, { align = "center", gray = gray,
                bold = selected, max_width = this_w - U(6) })
        end
        if enabled then
            self:zone(sx, sy, this_w, seg_h, function()
                if label == "⋮" then
                    more(config, option, i, name_text)
                    return
                end
                local position = i
                if n == 2 and option.alternate ~= false then
                    position = (current or 0) % 2 + 1
                end
                choose(config, option, position, fine and Notification.SOURCE_BOTTOM_MENU_FINE
                    or Notification.SOURCE_BOTTOM_MENU_TOGGLE)
            end, label ~= "⋮" and function()
                if fine then
                    config:onMakeFineTuneDefault("font_size", _("Font Size"),
                        option.values or option.args, labels, i == 1 and "-" or "+")
                else
                    config:onMakeDefault(option.name, name_text,
                        option.values or option.args, labels, i)
                end
            end or nil)
        end
    end
end

-- Botón redondo: "-", "+" o "⋮"
function Sheet:roundButton(bb, kind, x, cy, d, enabled, tap, hold)
    local c = self.colors
    round(bb, x, cy - floor(d / 2), d, d, d, c.track)
    local ink = enabled and c.dark or c.offedge
    local mx = x + floor(d / 2)
    if kind == "⋮" then
        dots(bb, mx, cy, ink)
    else
        local len, t = U(12), max(2, U(2))
        bb:paintRectRGB32(mx - floor(len / 2), cy - floor(t / 2), len, t, ink)
        if kind == "+" then
            bb:paintRectRGB32(mx - floor(t / 2), cy - floor(len / 2), t, len, ink)
        end
    end
    if enabled then self:zone(x, cy - floor(d / 2), d, d, tap, hold) end
end

-- Deslizador por pasos
function Sheet:drawSlider(bb, option, name_text, x, cy, w, current, enabled)
    local c, config = self.colors, self.config
    local d, pad = U(32), U(8)
    local function fine(direction)
        return function()
            withSource(Notification.SOURCE_BOTTOM_MENU_FINE, function()
                config:onConfigFineTuneChoose(option.values, option.name, option.event,
                    option.args, direction, option.hide_on_apply, option.fine_tune_param)
            end)
        end, function()
            config:onMakeFineTuneDefault(option.name, name_text, option.values,
                option.labels or option.args, direction)
        end
    end
    if option.fine_tune then
        self:roundButton(bb, "-", x, cy, d, enabled, fine("-"))
        self:roundButton(bb, "+", x + w - d, cy, d, enabled, fine("+"))
        x, w = x + d + pad, w - 2 * (d + pad)
    end
    if option.more_options then
        self:roundButton(bb, "⋮", x + w - d, cy, d, enabled,
            function() more(config, option, "⋮", name_text) end)
        w = w - d - pad
    end

    local n = #option.values
    local knob, knob_h = U(36), U(24)
    local x0, span = x + floor(knob / 2), w - knob
    local function at(i) return x0 + floor(span * (i - 1) / max(1, n - 1) + 0.5) end
    local t = U(6)
    round(bb, x, cy - floor(t / 2), w, t, t, c.off)
    if current then
        round(bb, x, cy - floor(t / 2), at(current) - x, t, t, enabled and c.accent or c.offedge)
    end
    local dot = U(3)
    for i = 1, n do
        round(bb, at(i) - floor(dot / 2), cy + U(16), dot, dot, dot, c.offedge)
    end
    if current then
        lens(bb, c, at(current) - floor(knob / 2), cy - floor(knob_h / 2), knob, knob_h, c.white)
    end
    if not enabled then return end
    local half = max(1, floor(span / max(1, n - 1) / 2))
    for i = 1, n do
        local left = i == 1 and x or at(i) - half
        local right = i == n and x + w or at(i) + half
        self:zone(left, cy - floor(self.row_h / 2), right - left, self.row_h,
            function() choose(config, option, i, Notification.SOURCE_BOTTOM_MENU_PROGRESS) end,
            function() config:onMakeDefault(option.name, name_text, option.values,
                option.labels or option.args, i) end)
    end
end

-- Fila de tamaños de letra u otros textos, y fila de iconos
function Sheet:drawChoices(bb, option, name_text, icons, x, cy, w, current, enabled)
    local c, config = self.colors, self.config
    local items = icons or option.item_text
    local n = #items
    local cell = icons and min(floor(w / n), U(66)) or floor(w / n)
    local start = x + (icons and w - cell * n or 0)
    local h = min(U(40), self.row_h - U(6))
    for i, item in ipairs(items) do
        local sx = start + (i - 1) * cell
        local mid = sx + floor(cell / 2)
        local selected = i == current
        if icons then
            local tw = min(cell - U(6), U(52))
            outlined(bb, mid - floor(tw / 2), cy - floor(h / 2), tw, h, U(14),
                c.card, selected and c.dark or c.card,
                selected and max(2, U(2)) or max(1, U(1)))
            icon(bb, item, mid, cy, h - U(8), not enabled)
        else
            local size = type(option.item_font_size) == "table" and option.item_font_size[i] or 16
            if selected then
                local d = min(cell, h)
                round(bb, mid - floor(d / 2), cy - floor(d / 2), d, d, d, c.dark)
            end
            text(bb, item, mid, cy, max(11, min(26, size * 0.75)), { align = "center",
                gray = selected and 0xFF or (enabled and 0x1C or 0x8A), max_width = cell })
        end
        if enabled then
            self:zone(sx, cy - floor(self.row_h / 2), cell, self.row_h,
                function() choose(config, option, i, Notification.SOURCE_BOTTOM_MENU_ICON) end,
                function()
                    if icons then
                        config:onMakeDefault(option.name, name_text, option.values,
                            option.labels or option.values, i)
                    else
                        config:onMakeDefault(option.name, name_text, option.values or option.args,
                            option.values or option.item_text, i)
                    end
                end)
        end
    end
end

function Sheet:drawRow(bb, option, x, y, w)
    local config = self.config
    local cy = y + floor(self.row_h / 2)
    local pad = U(14)
    local enabled = true
    if option.enabled_func then
        enabled = option.enabled_func(config.configurable, config.document)
    end
    local label = option.name_text_func
        and option.name_text_func(config.configurable, config.document) or option.name_text
    local name_text = label or option.alt_name_text
    local cx, cw = x + pad, w - 2 * pad
    if option.name == "font_fine_tune" and option.toggle then
        self:drawFontBar(bb, option, cx, cy, cw, enabled)
        return
    end
    if label then
        local lw = floor(w * 0.34)
        -- junto a un interruptor el nombre puede usar casi toda la fila
        local room = SWITCHES[option.name] and w - U(100) or lw - pad
        text(bb, label, x + pad, cy, 15, { gray = enabled and 0x1C or 0x8A, max_width = room })
        if option.name_text_hold_callback then
            self:zone(x, y, lw, self.row_h, nil, function()
                option.name_text_hold_callback(config.configurable, option,
                    config.config_options.prefix, config.document)
            end)
        end
        cx, cw = x + lw + U(6), w - lw - U(6) - U(10)
    end

    local current = currentIndex(config, option)
    local icons = option.item_icons_func
        and option.item_icons_func(config.configurable, config.document) or option.item_icons
    if icons or option.item_text then
        self:drawChoices(bb, option, name_text, icons, cx, cy, cw, current, enabled)
    elseif option.toggle then
        if SWITCHES[option.name] and #option.toggle == 2 and not option.more_options then
            self:drawSwitch(bb, option, cx, cy, cw, current, enabled)
        else
            self:drawSegments(bb, option, name_text, cx, cy, cw, current, enabled)
        end
    elseif option.buttonprogress then
        self:drawSlider(bb, option, name_text, cx, cy, cw, current, enabled)
    end
end

-- Barra "A | A" de Libros, con cápsula de botones al lado:
-- modo de vista, modo noche y tamaño exacto
function Sheet:drawFontBar(bb, option, x, cy, w, enabled)
    local c, config = self.colors, self.config
    local h = min(U(40), self.row_h - U(8))
    local y = cy - floor(h / 2)
    local button = U(42)
    local side = 3 * button + U(8)
    local aw = w - side - U(10)
    local half = floor(aw / 2)
    local ink = enabled and 0x1C or 0x8A
    local label = option.name_text

    round(bb, x, y, aw, h, h, c.track)
    bb:paintRectRGB32(x + half, y + U(8), max(1, U(1)), h - U(16), c.offedge)
    for i = 1, 2 do
        local sx = x + (i - 1) * half
        text(bb, "A", sx + floor(half / 2), cy, i == 1 and 14 or 23,
            { align = "center", bold = true, gray = ink })
        if enabled then
            self:zone(sx, y, half, h, function()
                choose(config, option, i, Notification.SOURCE_BOTTOM_MENU_FINE)
            end, function()
                config:onMakeFineTuneDefault("font_size", _("Font Size"),
                    option.values or option.args, option.toggle, i == 1 and "-" or "+")
            end)
        end
    end

    local sx = x + w - side
    round(bb, sx, y, side, h, h, c.track)
    local size = h - U(14)
    local function slot(i) return sx + U(4) + (i - 1) * button end

    -- modo de vista: página o desplazamiento continuo
    local mode = config:findOptionByName("view_mode") or config:findOptionByName("page_scroll")
    if mode then
        local current = currentIndex(config, mode)
        icon(bb, current == 2 and "view.scroll" or "view.page",
            slot(1) + floor(button / 2), cy, size)
        self:zone(slot(1), y, button, h, function()
            choose(config, mode, current == 2 and 1 or 2, Notification.SOURCE_BOTTOM_MENU_TOGGLE)
        end)
    end
    icon(bb, "appbar.contrast", slot(2) + floor(button / 2), cy, size)
    self:zone(slot(2), y, button, h, function()
        UIManager:broadcastEvent(Event:new("ToggleNightMode"))
    end)
    dots(bb, slot(3) + floor(button / 2), cy, enabled and c.dark or c.offedge)
    if enabled and option.more_options then
        self:zone(slot(3), y, button, h, function() more(config, option, 3, label) end)
    end
end

---------------------------------------------------------------- PINTADO
function Sheet:paintTo(bb, ox, oy)
    local c = palette()
    self.colors = c
    self.zones = {}
    local config = self.config
    local x, y, w, h = ox + self.dimen.x, oy + self.dimen.y, self.dimen.w, self.dimen.h
    local t1 = max(1, U(1))
    local r = U(36)
    local edge = c.edge:getColorRGB32().r
    sheetShape(bb, x, y, w, h, r, edge, edge)                           -- contorno
    sheetShape(bb, x + t1, y + t1, w - 2 * t1, h - t1, r - t1, 0xFF, 0xFF)  -- brillo
    sheetShape(bb, x + t1, y + 3 * t1, w - 2 * t1, h - 3 * t1, r - t1,
        c.glass_top, c.glass_bottom)

    -- asa (iOS 27 Sheet: 58×4 pt a 6 pt del borde superior), título grande y botón de cerrar
    round(bb, x + floor((w - U(58)) / 2), y + U(6), U(58), U(4), U(4), c.offedge)
    text(bb, TITLES[self.tab_icon] or _("Settings"), x + U(20), y + U(30), 17,
        { bold = true, max_width = w - U(90) })
    local d = U(34)
    local qx, qy = x + w - d - U(12), y + U(13)
    round(bb, qx, qy, d, d, d, c.close)
    local mx, my, arm, t = qx + floor(d / 2), qy + floor(d / 2), U(6), max(2, U(2))
    for k = -arm, arm do
        bb:paintRectRGB32(mx + k - floor(t / 2), my + k - floor(t / 2), t, t, c.white)
        bb:paintRectRGB32(mx + k - floor(t / 2), my - k - floor(t / 2), t, t, c.white)
    end
    self:zone(qx - U(8), qy - U(8), d + U(16), d + U(16), function() config:closeDialog() end)

    -- opciones sueltas sobre el vidrio, sin caja ni líneas
    local card_x, card_y, card_w = x + U(4), y + self.header, w - U(8)
    local card_h = max(1, #self.rows) * self.row_h
    for i, option in ipairs(self.rows) do
        self:drawRow(bb, option, card_x, card_y + (i - 1) * self.row_h, card_w)
    end

    -- barra de pestañas: icono y nombre, solo la activa lleva fondo
    local by = card_y + card_h + self.gap
    local bh = self.bar
    local tabs = config.config_options
    local tw = (card_w - U(10)) / #tabs
    for i, tab in ipairs(tabs) do
        local tx = card_x + U(5) + floor((i - 1) * tw)
        local selected = i == config.panel_index
        if selected then
            round(bb, tx, by + U(3), floor(tw), bh - U(6), bh, c.track)
        end
        local mid = tx + floor(tw / 2)
        icon(bb, tab.icon, mid, by + U(22), min(U(28), floor(tw) - U(4)))
        text(bb, TITLES[tab.icon] or "", mid, by + U(46), 10,
            { align = "center", bold = selected, max_width = floor(tw) - U(4) })
        self:zone(tx, by, floor(tw), bh, function()
            config:handleEvent(Event:new("ShowConfigPanel", i))
        end)
    end
end

---------------------------------------------------------------- GESTOS
function Sheet:dispatch(ges, kind)
    local px, py = ges.pos.x, ges.pos.y
    local d = self.dimen
    if px < d.x or px >= d.x + d.w or py < d.y or py >= d.y + d.h then
        return false        -- fuera del panel: KOReader decide (cerrar)
    end
    for i = #self.zones, 1, -1 do
        local z = self.zones[i]
        if z[kind] and px >= z.x and px < z.x + z.w and py >= z.y and py < z.y + z.h then
            z[kind]()
            break
        end
    end
    return true
end

function Sheet:onTapSheet(_, ges) return self:dispatch(ges, "tap") end
function Sheet:onHoldSheet(_, ges) return self:dispatch(ges, "hold") end

return Sheet
