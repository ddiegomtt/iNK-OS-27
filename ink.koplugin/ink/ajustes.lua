-- La app "Ajustes" de iNK: pantalla propia, con las páginas del lienzo de
-- diseño (puntos sobre 632 x 840). Aquí está el dibujo y los gestos; lo que
-- contiene cada página está en ajustes_paginas.lua.
--
-- Una página es { title, build(app) -> bloques, buscar = {label, fn} }.
-- Bloques:
--   { t = "card", rows = {...} }          tarjeta blanca con filas
--   { t = "header", text }                título de sección
--   { t = "note", text }                  texto pequeño bajo una tarjeta
--   { t = "intro", icon, title, text, rows }  tarjeta de presentación
--   { t = "custom", h, draw(app, bb, y) } y en puntos de pantalla
-- Fila: label, sub, icon, value, nav, switch (bool), check (bool), check_left,
--   off (en gris: todavía no hace nada), tap, hold, h, draw(app, bb, y).

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Inicio = require("ink/inicio")
local Lienzo = require("ink/lienzo")

local Screen = Device.screen
local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8

local M = {}

-- Colores del lienzo.
local T = { page = 0xDD, card = 0xFF, ink = 0x00, soft = 0x44, line = 0xCC, chev = 0x77,
    on = 0x1A, off = 0xAA, track = 0xC0, knob = 0xFF, disabled = 0x99,
    glass = 0xF6, glass_a = 1, edge = 0x8C, hi = 0xFF, gauge = 0x9C }
M.T = T

local HEADER = 66   -- alto de la barra superior
local BOTTOM = 28   -- franja del indicador de inicio
local CARD_X, CARD_W = 24, 584

local App = InputContainer:extend{
    name = "sios_ajustes",
    covers_fullscreen = true,
}
M.App = App

-- Lo mismo que usa el inicio para medir, escribir y dibujar la hora.
local Home = Inicio.Home
for _, name in ipairs({ "px", "x", "text", "textWidth", "image", "glass", "drawClock" }) do
    App[name] = Home[name]
end
function App:theme() return T end
function App:pt(v) return v / self.s end

function App:init()
    self.W, self.H = Screen:getWidth(), Screen:getHeight()
    self.s = min(self.W / 632, self.H / 840)
    self.ox = floor((self.W - 632 * self.s) / 2)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.W, h = self.H }
    local function range() return self.dimen end
    self.ges_events = {
        TapAjustes = { GestureRange:new{ ges = "tap", range = range } },
        SwipeAjustes = { GestureRange:new{ ges = "swipe", range = range } },
        HoldAjustes = { GestureRange:new{ ges = "hold", range = range } },
    }
    if Device:hasKeys() then self.key_events = { BackAjustes = { { "Back" } } } end
    self.wall = "ninguno"  -- la hora se pinta sin fondo detrás
    self.widths = {}
    local cw, ch = self:px(170), self:px(54)
    self.clock_x, self.clock_y = self:x(632 - 24) - cw + self:px(4), self:px(14)
    self.clock_back = Blitbuffer.new(cw, ch, Blitbuffer.TYPE_BB8)
    self.clock_back:fill(Color8(T.page))
    self.stack = {}
    self.hits = {}
    self._tick = function()
        if self.closed then return end
        self:paintClock()
        self:schedule()
    end
    self:schedule()
    self:push(self.first_page, true)
end

function App:schedule()
    UIManager:unschedule(self._tick)
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self._tick)
end

---------------------------------------------------------------- Navegación

function App:current() return self.stack[#self.stack] end

function App:push(page, quiet)
    self.stack[#self.stack + 1] = { page = page, scroll = 0 }
    if not quiet then self:slide("left") end
end

function App:back()
    if #self.stack <= 1 then return self:close() end
    table.remove(self.stack)
    self:slide("right")
end

-- Cambio de página: deslizando si la pantalla puede; si no, como antes.
function App:slide(dir)
    self:refresh(require("ink/movimiento").slide(dir) and "ui" or "full")
end

-- Actualiza únicamente el rectángulo del reloj sin reconstruir toda la pantalla.
function App:paintClock()
    if self.closed or self.popup or not self.cache or not self.clock_back then return end
    local ok, err = pcall(function()
        self:drawClock(self.cache)
        local cy = self.clock_y + self:px(self.clock_dy or 0)
        local region = Geom:new{ x = self.clock_x, y = cy,
            w = self.clock_back:getWidth(), h = self.clock_back:getHeight() }
        UIManager:setDirty(self, function() return "ui", region end)
    end)
    if not ok then logger.warn("ink app: reloj", err) end
end

-- La pantalla se guarda ya dibujada; refresh() la vuelve a hacer.
function App:refresh(mode)
    self.dirty = true
    UIManager:setDirty(self, mode or "ui")
end

function App:onToggleNightMode()
    UIManager:nextTick(function() if not self.closed then self:refresh("full") end end)
end
App.onSetNightMode = App.onToggleNightMode

function App:close()
    UIManager:close(self, "full")
    return true
end

---------------------------------------------------------------- Texto

function App:width(str, size, weight)
    local key = size .. weight .. str
    local w = self.widths[key]
    if not w then
        w = self:textWidth(str, size, weight)
        self.widths[key] = w
    end
    return w
end

-- Parte un texto en líneas que quepan en `w` puntos.
function App:wrap(str, size, w)
    local limit, lines, line = self:px(w), {}, ""
    for word in str:gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if line ~= "" and self:width(try, size, "Regular") > limit then
            lines[#lines + 1] = line
            line = word
        else
            line = try
        end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end

---------------------------------------------------------------- Piezas

function App:rect(bb, x, y, w, h, gray)
    local x0, y0 = max(0, x), max(0, y)
    local x1, y1 = min(self.W, x + w), min(self.H, y + h)
    if x1 > x0 and y1 > y0 then bb:paintRect(x0, y0, x1 - x0, y1 - y0, Color8(gray)) end
end

function App:round(bb, x, y, w, h, r, fill, o)
    o = o or {}
    o.fill = fill
    C.rrect(bb, x, y, w, h, r, o)
end

-- Trazo de un icono de lienzo 24 x 24 dibujado en `size` puntos.
function App:glyph(bb, points, x, y, size, thick, gray)
    local k = self:px(size) / 24
    local list = {}
    for i, p in ipairs(points) do list[i] = { x + p[1] * k, y + p[2] * k } end
    C.stroke(bb, list, thick * k, gray)
end

local CHEVRON = { { 9, 5 }, { 16, 12 }, { 9, 19 } }
local CHECK = { { 5, 12.5 }, { 9.5, 17 }, { 19, 7 } }

function App:chevron(bb, right, cy, size)
    local d = self:px(size or 16)
    self:glyph(bb, CHEVRON, right - d, cy - floor(d / 2), size or 16, 2.8, T.chev)
end

function App:checkmark(bb, x, cy, gray)
    local d = self:px(21)
    self:glyph(bb, CHECK, x, cy - floor(d / 2), 21, 2.8, gray or T.ink)
end

-- Interruptor: 63 x 28, perilla 39 x 24.
function App:toggle(bb, right, cy, on, disabled)
    local w, h = self:px(63), self:px(28)
    local x, y = right - w, cy - floor(h / 2)
    self:round(bb, x, y, w, h, h / 2, disabled and 0xD6 or (on and T.on or T.off))
    local kw, kh, m = self:px(39), self:px(24), self:px(2)
    self:round(bb, on and (x + w - m - kw) or (x + m), y + m, kw, kh, kh / 2, T.knob)
end

function App:sun(bb, cx, cy, r)
    C.arc(bb, cx, cy, r * 0.42, self:px(2), 0, 360, 0x66)
    for i = 0, 7 do
        local a = i * math.pi / 4
        local dx, dy = math.cos(a), math.sin(a)
        C.stroke(bb, { { cx + dx * r * 0.72, cy + dy * r * 0.72 }, { cx + dx * r, cy + dy * r } }, self:px(2), 0x66)
    end
end

-- Deslizador: x y ancho en píxeles, valor de 0 a 1. Se toca o se desliza.
function App:slider(bb, x, cy, w, value, set)
    value = max(0, min(1, value))
    local h = self:px(6)
    self:round(bb, x, cy - floor(h / 2), w, h, h / 2, T.track)
    local kw, kh = self:px(37), self:px(24)
    local kx = x + floor((w - kw) * value + 0.5)
    self:round(bb, x, cy - floor(h / 2), max(h, kx - x + floor(kw / 2)), h, h / 2, T.on)
    C.shadow(bb, kx, cy - floor(kh / 2), kw, kh, kh / 2, self:px(7), self:px(2), 0.18)
    self:round(bb, kx, cy - floor(kh / 2), kw, kh, kh / 2, T.knob, { line = 0xA8, bw = max(1, self:px(1)) })
    local function apply(pos_x)
        set(max(0, min(1, (pos_x - x - kw / 2) / (w - kw))))
        self:refresh("ui")
    end
    self:addHit(x - self:px(8), cy - self:px(24), w + self:px(16), self:px(48),
        function(pos) apply(pos.x) end, nil, apply)
end

---------------------------------------------------------------- Zonas de toque

-- Solo valen las zonas del contenido que quedan a la vista.
function App:addHit(x, y, w, h, fn, hold, drag)
    local top, bottom = self:px(HEADER), self.H - self:px(BOTTOM)
    if not self.fixed then
        local y0, y1 = max(y, top), min(y + h, bottom)
        if y1 <= y0 then return end
        y, h = y0, y1 - y0
    end
    local hit = { x = x, y = y, w = w, h = h, fn = fn, hold = hold, drag = drag }
    -- Lo fijo (barra, buscador) manda sobre lo que pasa por debajo.
    table.insert(self.hits, self.fixed and 1 or #self.hits + 1, hit)
end

---------------------------------------------------------------- Filas

local function rowHeight(row)
    return row.h or (row.sub and 62 or 52)
end

function App:paintRow(bb, row, y, last)
    local h = rowHeight(row)
    local py, ph = self:px(y), self:px(h)
    if row.draw then return row.draw(self, bb, y) end
    local mid = py + floor(ph / 2)
    local ink = row.off and T.disabled or T.ink
    local left = row.icon and 60 or (row.check_left and 56 or 20)
    local tx = self:x(CARD_X + left)
    if row.icon then
        local d = self:px(28)
        local ix, iy = self:x(CARD_X + 18), mid - floor(d / 2)
        if not self:image(bb, { file = self.plugin_dir .. "iconos/ajustes/" .. row.icon .. ".png",
                width = d, height = d, alpha = true, keep = true }, ix, iy) then
            self:round(bb, ix, iy, d, d, self:px(7), 0x8E)
        end
    end
    if row.check_left and row.check then self:checkmark(bb, self:x(CARD_X + 18), mid) end

    local right = self:x(CARD_X + CARD_W - 20)
    if row.switch ~= nil then
        self:toggle(bb, right, mid, row.switch, row.off)
        right = right - self:px(63 + 10)
    elseif row.nav then
        self:chevron(bb, right, mid)
        right = right - self:px(16 + 10)
    end
    if row.check and not row.check_left then
        self:checkmark(bb, right - self:px(21), mid)
        right = right - self:px(31)
    end
    local room = self:pt(right - tx)
    if row.value and row.value ~= "" then
        local taken = min(self:pt(self:width(row.label, 17, "Regular")) + 12, room * 0.6)
        local w = self:text(bb, row.value, right, mid, 17,
            { gray = row.off and T.disabled or T.soft, align = "right", max = max(40, room - taken) })
        room = room - self:pt(w) - 10
    end
    if row.sub then
        self:text(bb, row.label, tx, py + self:px(21), 17, { gray = ink, max = room })
        self:text(bb, row.sub, tx, py + self:px(43), 14, { gray = T.soft, max = room })
    else
        self:text(bb, row.label, tx, mid, 17, { gray = ink, max = room, weight = row.weight })
    end
    if not last then
        -- Separador iOS (Lists/_Separator.pdf): desde el texto hasta el borde derecho de la tarjeta.
        self:rect(bb, tx, py + ph - max(1, self:px(1)), self:x(CARD_X + CARD_W) - tx, max(1, self:px(1)), T.line)
    end
    if not row.off and (row.tap or row.hold) then
        self:addHit(self:x(CARD_X), py, self:px(CARD_W), ph, row.tap, row.hold)
    end
end

---------------------------------------------------------------- Bloques

function App:blockHeight(b)
    if b.t == "card" then
        local h = 0
        for _, row in ipairs(b.rows) do h = h + rowHeight(row) end
        return h
    elseif b.t == "header" then
        return 22
    elseif b.t == "note" then
        b.lines = b.lines or self:wrap(b.text, 13, CARD_W - 40)
        return #b.lines * 16
    elseif b.t == "intro" then
        b.lines = b.lines or self:wrap(b.text, 17, CARD_W - 40)
        local h = 16 + 60 + 12 + 28 + 6 + #b.lines * 22 + 18
        for _, row in ipairs(b.rows or {}) do h = h + rowHeight(row) end
        return h
    end
    return b.h
end

function App:paintRows(bb, rows, y)
    for i, row in ipairs(rows) do
        local h = rowHeight(row)
        if self:px(y + h) > self:px(HEADER) and self:px(y) < self.H then
            self:paintRow(bb, row, y, i == #rows)
        end
        y = y + h
    end
end

function App:paintBlock(bb, b, y, h)
    local px, py = self:x(CARD_X), self:px(y)
    if b.t == "card" then
        self:round(bb, px, py, self:px(CARD_W), self:px(y + h) - py, self:px(28), T.card)
        self:paintRows(bb, b.rows, y)
    elseif b.t == "header" then
        self:text(bb, b.text, self:x(CARD_X + 20), py + self:px(11), 17, { weight = "SemiBold", gray = T.soft })
    elseif b.t == "note" then
        for i, line in ipairs(b.lines) do
            self:text(bb, line, self:x(CARD_X + 20), self:px(y + (i - 1) * 16 + 8), 13, { gray = T.soft })
        end
    elseif b.t == "intro" then
        self:round(bb, px, py, self:px(CARD_W), self:px(y + h) - py, self:px(28), T.card)
        local d = self:px(60)
        self:image(bb, { file = self.plugin_dir .. "iconos/ajustes/" .. b.icon .. ".png", width = d, height = d,
            alpha = true, keep = true }, self:x(CARD_X + 20), self:px(y + 16))
        self:text(bb, b.title, self:x(CARD_X + 20), self:px(y + 16 + 60 + 12 + 14), 22, { weight = "Bold" })
        local ty = y + 16 + 60 + 12 + 28 + 6
        for i, line in ipairs(b.lines) do
            self:text(bb, line, self:x(CARD_X + 20), self:px(ty + (i - 1) * 22 + 11), 17, { gray = 0x55 })
        end
        if b.rows then
            local ry = ty + #b.lines * 22 + 18
            self:rect(bb, self:x(CARD_X + 20), self:px(ry), self:px(CARD_W - 40), max(1, self:px(1)), T.line)
            self:paintRows(bb, b.rows, ry)
        end
    else
        b.draw(self, bb, y)
    end
end

-- Alto de todo el contenido, y posición de cada bloque desde arriba.
function App:layout(blocks, page)
    local y, places = 8, {}
    for i, b in ipairs(blocks) do
        local h = self:blockHeight(b)
        local gap = page.gap or 20
        if i > 1 then
            local prev = blocks[i - 1]
            if prev.t == "header" then gap = gap - 8 end
            if b.t == "note" then gap = gap - 10 end
            y = y + gap
        end
        places[i] = { y = y, h = h }
        y = y + h
    end
    return places, y + (page.buscar and 96 or 20)
end

---------------------------------------------------------------- Barra y pie

function App:paintHeader(bb, page)
    self:rect(bb, 0, 0, self.W, self:px(HEADER), T.page)
    local entry = self:current()
    if #self.stack > 1 then
        local x, y, d = self:x(24), self:px(18), self:px(44)
        self:glass(bb, x, y, d, d, d / 2, 1)
        self:glyph(bb, { { 14.5, 5 }, { 7.5, 12 }, { 14.5, 19 } }, x + self:px(10), y + self:px(11), 22, 2.2, T.ink)
        self:addHit(0, 0, self:px(100), self:px(HEADER), function() self:back() end)
        self:text(bb, page.title, floor(self.W / 2), self:px(42), 17, { weight = "SemiBold", align = "center", max = 300 })
    elseif (entry and entry.scroll or 0) < 20 then
        -- Large Title en la raíz de Ajustes (iOS 27), se compacta al desplazar.
        self:text(bb, page.title, self:x(CARD_X), self:px(42), 30, { weight = "Bold", max = 380 })
    else
        self:text(bb, page.title, floor(self.W / 2), self:px(42), 17, { weight = "SemiBold", align = "center", max = 300 })
    end
    self:drawClock(bb)
end

function App:paintSearch(bb, search)
    local x, w, h = self:x(76), self:px(480), self:px(50)
    local y = self.H - self:px(34 + 50)
    self:glass(bb, x, y, w, h, h / 2, 1)
    local d = self:px(22)
    local lx, ly = x + self:px(20), y + floor((h - d) / 2)
    local k = d / 24
    C.arc(bb, lx + 11 * k, ly + 11 * k, 7 * k, 2.6 * k, 0, 360, T.ink)
    self:glyph(bb, { { 16, 16 }, { 20, 20 } }, lx, ly, 22, 2.6, T.ink)
    self:text(bb, search.label or "Buscar", x + self:px(20 + 22 + 12), y + floor(h / 2), 18, { gray = 0x55 })
    -- Micrófono del diseño (en el Kindle solo acompaña).
    local mx, my = x + w - self:px(36), y + floor(h / 2)
    self:round(bb, mx - self:px(4), my - self:px(11), self:px(8), self:px(15), self:px(4), T.ink)
    C.arc(bb, mx, my - self:px(1), self:px(8), self:px(2), 0, 180, T.ink)
    C.stroke(bb, { { mx, my + self:px(7) }, { mx, my + self:px(11) } }, self:px(2), T.ink)
    self:addHit(x, y, w, h, search.fn)
end

function App:paintPage(bb)
    local entry = self:current()
    local page = entry.page
    local blocks = page.build(self)
    local places, total = self:layout(blocks, page)
    local view = self:pt(self.H) - HEADER - BOTTOM
    entry.max_scroll = max(0, total - view)
    entry.scroll = max(0, min(entry.scroll, entry.max_scroll))
    self:rect(bb, 0, 0, self.W, self.H, T.page)
    self.fixed = false
    for i, b in ipairs(blocks) do
        local y = HEADER + places[i].y - entry.scroll
        if self:px(y + places[i].h) > self:px(HEADER) and self:px(y) < self.H then
            self:paintBlock(bb, b, y, places[i].h)
        end
    end
    self.fixed = true
    self:paintHeader(bb, page)
    self:rect(bb, 0, self.H - self:px(BOTTOM), self.W, self:px(BOTTOM), T.page)
    if page.buscar then self:paintSearch(bb, page.buscar) end
    -- Indicador de inicio: cierra Ajustes.
    self:round(bb, floor(self.W / 2) - self:px(100), self.H - self:px(15), self:px(200), self:px(6), self:px(3), T.ink)
    self:addHit(self:x(166), self.H - self:px(BOTTOM), self:px(300), self:px(BOTTOM), function() self:close() end)
    self.fixed = false
end

function App:paintTo(bb, x, y)
    if not self.cache then
        self.cache = Blitbuffer.new(self.W, self.H, Blitbuffer.TYPE_BB8)
        self.dirty = true
    end
    -- volatile: hay un diálogo de KOReader que puede cambiar valores solo.
    if self.dirty or self.volatile then
        self.dirty = false
        self:render(self.cache)
    end
    bb:blitFrom(self.cache, x or 0, y or 0, 0, 0, self.W, self.H)
end

function App:render(bb)
    self.hits = {}
    local ok, err = pcall(self.paintPage, self, bb)
    self.fixed = false
    if not ok then
        logger.warn("ink ajustes:", err)
        self:rect(bb, 0, 0, self.W, self.H, T.page)
        pcall(self.text, self, bb, "No se pudo dibujar esta página. Toca para volver.",
            floor(self.W / 2), floor(self.H / 2), 17, { align = "center" })
        self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:back() end } }
    end
end

---------------------------------------------------------------- Gestos

local function inside(r, pos)
    return pos.x >= r.x and pos.x < r.x + r.w and pos.y >= r.y and pos.y < r.y + r.h
end

function App:dispatch(pos, kind)
    for _, r in ipairs(self.hits) do
        if inside(r, pos) then
            if r[kind] then
                local ok, err = pcall(r[kind], pos)
                if not ok then
                    logger.warn("ink ajustes: toque", err)
                    self:info("No se pudo hacer: " .. tostring(err))
                end
            end
            return true
        end
    end
end

function App:info(text)
    require("ink/dialogos").aviso(text)
end

function App:onTapAjustes(_, ges)
    self.volatile = false
    self:dispatch(ges.pos, "fn")
    return true
end

function App:onHoldAjustes(_, ges)
    self:dispatch(ges.pos, "hold")
    return true
end

function App:scrollBy(delta)
    local entry = self:current()
    local to = max(0, min(entry.scroll + delta, entry.max_scroll or 0))
    if to ~= entry.scroll then
        entry.scroll = to
        self:refresh("ui")
        return true
    end
end

function App:onSwipeAjustes(_, ges)
    local dir = ges.direction
    -- Un deslizamiento que empieza en un deslizador lo mueve.
    if dir == "east" or dir == "west" then
        for _, r in ipairs(self.hits) do
            if r.drag and inside(r, ges.pos) then
                local dx = (ges.distance or 0) * (dir == "east" and 1 or -1)
                pcall(r.drag, ges.pos.x + dx)
                return true
            end
        end
        if dir == "east" and #self.stack > 1 then self:back() end
        return true
    end
    local step = self:pt(self.H) - HEADER - BOTTOM - 120
    if dir == "north" then
        -- Deslizar desde el borde inferior cierra, como en iOS.
        if ges.pos.y > self.H - self:px(40) then return self:close() end
        self:scrollBy(step)
    elseif dir == "south" then
        self:scrollBy(-step)
    end
    return true
end

function App:onBackAjustes()
    self:back()
    return true
end

function App:onResume()
    self:refresh("ui")
    self:schedule()
end

function App:onSuspend() UIManager:unschedule(self._tick) end

function App:onNetworkConnected() self:refresh("ui") end
function App:onNetworkDisconnected() self:refresh("ui") end

function App:onCloseWidget()
    self.closed = true
    UIManager:unschedule(self._tick)
    if self.clock_back then self.clock_back:free() self.clock_back = nil end
    if self.cache then self.cache:free() self.cache = nil end
    if self.covers then
        for _, c in pairs(self.covers) do if c and c.free then c:free() end end
        self.covers = nil
    end
    if M.current == self then M.current = nil end
    -- El inicio vuelve a leer fondo, modo y tamaño de iconos.
    local home = Inicio.current
    if not self.leaving and home and home.reload then home:reload() end
end

---------------------------------------------------------------- Entrada

function M.show(plugin_dir, which)
    if M.current then return true end
    local ok, res = pcall(function()
        local Paginas = require("ink/ajustes_paginas")
        local first = which == "comics" and Paginas.comics and Paginas.comics() or Paginas.root()
        return App:new{ plugin_dir = plugin_dir, first_page = first }
    end)
    if not ok then
        logger.err("ink ajustes:", res)
        require("ink/dialogos").fallo("No se pudo abrir Ajustes", res)
        return false
    end
    M.current = res
    UIManager:show(res, "full")
    return true
end

pcall(function() require("ink/registro").wrap(M, "show", "ajustes.abrir", 0) end)
require("ink/guard").widget(M.App, "ajustes")
return M
