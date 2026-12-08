-- «En reposo»: el mensaje de la pantalla de reposo como cápsula de Liquid Glass,
-- arriba o abajo, sobre el fondo, la portada o la página del manga. Clara u
-- oscura según lo que tenga detrás. KOReader sigue decidiendo qué se muestra.

local Glass = require("ink/glass")

local M = {}

local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

M.KEY = "ink_reposo_pos"  -- "top" | "bottom"
local IMAGE = { cover = true, random_image = true, document_cover = true, image_file = true }

function M.position()
    return G_reader_settings:readSetting(M.KEY) == "top" and "top" or "bottom"
end

-- ¿El punto (i, j) cae dentro de la cápsula de w x h?
local function inside(i, j, w, h)
    local r = h / 2
    local px, py = i + 0.5, j + 0.5 - r
    local cx = px < r and r or (px > w - r and w - r or px)
    local dx = px - cx
    return sqrt(dx * dx + py * py) <= r
end

local function average(bb, x, y, w, h)
    local sum, n = 0, 0
    for j = y, y + h - 1, max(1, floor(h / 12)) do
        for i = x, x + w - 1, max(1, floor(w / 40)) do
            sum, n = sum + bb:getPixel(i, j):getColor8().a, n + 1
        end
    end
    return sum / max(1, n)
end

local SUB = { { 0.25, 0.25 }, { 0.75, 0.25 }, { 0.25, 0.75 }, { 0.75, 0.75 } }

-- Luna creciente: un disco al que se le resta otro.
local function moon(bb, Color8, x, y, d, gray)
    local r = d / 2
    local r2, cut2 = r * r, (r * 0.82) * (r * 0.82)
    local ox, oy = r * 0.62, r * 0.45
    for j = 0, d - 1 do
        for i = 0, d - 1 do
            local cov = 0
            for k = 1, 4 do
                local p = SUB[k]
                local u, v = i + p[1] - r, j + p[2] - r
                local a, b = u - ox, v + oy
                if u * u + v * v <= r2 and a * a + b * b > cut2 then cov = cov + 0.25 end
            end
            if cov > 0 then
                local base = bb:getPixel(x + i, y + j):getColor8().a
                bb:setPixel(x + i, y + j, Color8(floor(base + (gray - base) * cov + 0.5)))
            end
        end
    end
end

-- c: { Blitbuffer, TextWidget, face, text, W, H, pos }
function M.paint(bb, c)
    local BB = c.Blitbuffer
    local Color8 = BB.Color8
    local s = min(c.W / 632, c.H / 840)
    local function px(v) return floor(v * s + 0.5) end

    local label = c.TextWidget:new{ text = c.text, face = c.face, fgcolor = Color8(0x11),
        max_width = c.W - px(140) }
    local dim = label:getSize()
    label:free()
    local icon, h = px(24), px(60)
    local w = min(c.W - px(24), px(24) + icon + px(12) + dim.w + px(30))
    local x = floor((c.W - w) / 2)
    local y = c.pos == "top" and px(30) or c.H - px(30) - h
    local dark = average(bb, x, y, w, h) < 128
    local ink = dark and 0xFF or 0x11

    -- Fondo desenfocado, recortado a la forma de la cápsula (con limpieza segura).
    local behind, blurred = BB.new(w, h, BB.TYPE_BB8), BB.new(w, h, BB.TYPE_BB8)
    local ok, err = pcall(function()
        behind:blitFrom(bb, 0, 0, x, y, w, h)
        Glass.backdrop(blurred, behind, w, h, Color8, 1, 0)
        for j = 0, h - 1 do
            for i = 0, w - 1 do
                if inside(i, j, w, h) then
                    bb:setPixel(x + i, y + j, Color8(blurred:getPixel(i, j):getColor8().a))
                end
            end
        end
    end)
    if behind.free then behind:free() end
    if blurred.free then blurred:free() end
    if not ok then error(err) end
    -- Velo al 50 % y brillo en el filo.
    Glass.piece(bb, x, y, w, h, h / 2, Color8, { tint = dark and 0x11 or 0xF6, alpha = 0.5,
        u = max(1, px(1)), spec = dark and 0.7 or 0.95, ring = 0.35, dark = dark and 8 or 34 })

    moon(bb, Color8, x + px(24), y + floor((h - icon) / 2), icon, ink)
    label = c.TextWidget:new{ text = c.text, face = c.face, fgcolor = Color8(ink), max_width = c.W - px(140) }
    label:paintTo(bb, x + px(24) + icon + px(12), y + floor((h - dim.h) / 2))
    label:free()
    return dark
end

local function message(saver)
    local text
    local prefix = saver.prefix or ""
    if G_reader_settings:has(prefix .. "screensaver_message") then
        text = G_reader_settings:readSetting(prefix .. "screensaver_message")
    elseif G_reader_settings:has("screensaver_message") then
        text = G_reader_settings:readSetting("screensaver_message")
    end
    if not text or text == "" or text == saver.default_screensaver_message then return "En reposo" end
    local ok, expanded = pcall(function() return saver.ui.bookinfo:expandString(text) end)
    return ((ok and expanded) or text):gsub("%s+", " ")
end

function M.install(c, expect)
    local Screensaver = c.require("ui/screensaver")
    expect(Screensaver, "show", "function", "Screensaver")
    local show = Screensaver.show
    function Screensaver:show(...)
        -- Solo sobre imágenes (fondo, portada o página); en lo demás, como siempre.
        if not (self.show_message and IMAGE[self.screensaver_type]) then return show(self, ...) end
        local text = message(self)
        local before = self.screensaver_widget
        self.show_message = false
        local ok, res = pcall(show, self, ...)
        self.show_message = true
        if not ok then error(res, 0) end
        local widget = self.screensaver_widget
        if widget and widget ~= before then
            local paint = widget.paintTo
            widget.paintTo = function(this, bb, x, y)
                paint(this, bb, x, y)
                local painted, err = pcall(function()
                    local Screen = c.Screen
                    M.paint(bb, { Blitbuffer = c.Blitbuffer, TextWidget = c.require("ui/widget/textwidget"),
                        face = require("ink/reposo").face(c), text = text,
                        W = Screen:getWidth(), H = Screen:getHeight(), pos = M.position() })
                end)
                if not painted then require("logger").warn("ink reposo:", err) end
            end
        end
        return res
    end
end

-- Inter SemiBold de 20 puntos del diseño; si no carga, la letra de KOReader.
function M.face(c)
    local Font = c.require("ui/font")
    local Screen = c.Screen
    local px = floor(20 * min(Screen:getWidth() / 632, Screen:getHeight() / 840) + 0.5)
    local size = max(6, floor(px / (Screen:scaleBySize(1000) / 1000) + 0.5))
    local path = c.plugin_dir .. "iosconfig/fonts/Inter-SemiBold.otf"
    for _, candidate in ipairs({ "../" .. (path:gsub("^%./", "")), path }) do
        local ok, f = pcall(Font.getFace, Font, candidate, size)
        if ok and f then return f end
    end
    return Font:getFace("cfont", size)
end

return M
