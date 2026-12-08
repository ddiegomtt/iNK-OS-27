-- Diálogos del sistema según el lienzo: Advertencia, Confirmación, Elegir un
-- valor, Apagar y salir, Reiniciando y el aviso corto.

local logger = require("logger")
local Blitbuffer = require("ffi/blitbuffer")
local UIManager = require("ui/uimanager")

local floor, max, min = math.floor, math.max, math.min

local M = {}
local C = require("ink/lienzo").new(Blitbuffer)

function M.setup(plugin_dir) M.plugin_dir = plugin_dir end

local function event(...) return require("ui/event"):new(...) end
local function painter() return require("ink/lector").painter(M.plugin_dir) end

---------------------------------------------------------------- Iconos

local function stroke(p, bb, x, y, pts, w, gray)
    local out = {}
    for i, pt in ipairs(pts) do out[i] = { x + p:px(pt[1]), y + p:px(pt[2]) } end
    C.stroke(bb, out, max(2, p:px(w or 2)), gray or 0x11)
end

-- Todos en una caja de 24 x 24 puntos.
local ICONS = {
    aviso = function(p, bb, x, y)
        stroke(p, bb, x, y, { { 12, 3 }, { 22, 21 }, { 2, 21 }, { 12, 3 } })
        stroke(p, bb, x, y, { { 12, 10 }, { 12, 14 } })
        C.disc(bb, x + p:px(12), y + p:px(17.5), max(1, p:px(1.3)), 0x11)
    end,
    reposo = function(p, bb, x, y)
        C.disc(bb, x + p:px(11), y + p:px(12), p:px(9), 0x11)
        C.disc(bb, x + p:px(11), y + p:px(12), p:px(7), 0xDE)
        C.disc(bb, x + p:px(17), y + p:px(8), p:px(8), 0xDE)
        C.arc(bb, x + p:px(17), y + p:px(8), p:px(8), max(2, p:px(2)), 90, 120, 0x11)
    end,
    reiniciar = function(p, bb, x, y)
        C.arc(bb, x + p:px(12), y + p:px(12), p:px(8), max(2, p:px(2)), 20, 300, 0x11)
        stroke(p, bb, x, y, { { 20, 4 }, { 20, 10 }, { 14, 10 } })
    end,
    salir = function(p, bb, x, y)
        stroke(p, bb, x, y, { { 10, 3 }, { 4, 3 }, { 4, 21 }, { 10, 21 } })
        stroke(p, bb, x, y, { { 9, 12 }, { 21, 12 } })
        stroke(p, bb, x, y, { { 16, 7 }, { 21, 12 }, { 16, 17 } })
    end,
}

---------------------------------------------------------------- La ventana

local Dialog

local function pill(d, bb, x, y, w, h, label, fill, ink, fn, line)
    local p = d.p
    p:box(bb, x, y, w, h, h / 2, fill, line)
    p:label(bb, label, x + w / 2, y + h / 2, 17, { weight = "SemiBold", gray = ink, align = "center" })
    d:zone(x, y, w, h, fn)
end

local function card(d, bb, x, y, w, h)
    local p = d.p
    p:shade(bb, p:x(x), p:px(y), p:px(w), p:px(h), p:px(38), 24, 10, 0.14)
    -- Vidrio opaco iOS 27 (Liquid Glass - Regular - Large): especular blanco arriba/abajo,
    -- bisel lateral suave (sin contorno negro duro).
    C.panel(bb, p:x(x), p:px(y), p:px(w), p:px(h), p:px(38),
        { top = 0xF8, bot = 0xF2, hi = 0xFF, low = 0xF4, side = 0x96, bw = max(1, p:px(1)) })
    d.card = { x = p:x(x), y = p:px(y), w = p:px(w), h = p:px(h) }
end

-- El logo de iNK 27 (cuadrado, ya con su fondo): `side` puntos, esquina x, y.
-- Se pinta tal cual, también de noche.
local function logo(p, bb, x, y, side)
    local d = p:px(side)
    require("ink/originales").keep(Blitbuffer, bb, p:x(x), p:px(y), d, d, function(target, tx, ty)
        local img = require("ui/widget/imagewidget"):new{ file = M.plugin_dir .. "iconos/logo/ink27.png",
            width = d, height = d, alpha = true, original_in_nightmode = false }
        img:paintTo(target, tx, ty)
        img:free()
    end)
end
M.logo = logo

local spinner
local DRAW = {}

-- Alerta iOS 27 (lienzo, «Avisos»): título centrado, una frase y cápsulas.
-- Principal en negro, secundaria en gris; si los dos textos difieren mucho en
-- largo, se apilan (la principal arriba).
local function alertButtons(o)
    local list = {}
    if o.single then
        list[1] = { o.ok or "Entendido", "p", "ok" }
    elseif o.ok == nil then
        list[1] = { o.cancel or "Cancelar", "s", "cancel" }
    else
        list[1] = { o.cancel or "Cancelar", "s", "cancel" }
        list[2] = { o.ok, "p", "ok" }
    end
    local stacked = #list == 2 and (o.stacked or math.abs(#list[1][1] - #list[2][1]) > 3)
    if stacked then list = { list[2], list[1] } end
    return list, stacked
end

-- Alerta iOS 27 (Alerts/Alert.pdf): título y texto alineados a la izquierda
-- (centrados solo cuando hay rueda de espera arriba), tarjeta r=38 concéntrica
-- con botones cápsula h=48 (r=24) y margen 14pt; botón secundario gris suave sin borde.
local function drawAlert(d, bb)
    local p, o = d.p, d.opts
    local W, pad, tpad = 400, 14, 24
    local inner = W - 2 * tpad
    local title = p:lines(o.title, 20, inner, "Bold", 3)
    local body = o.text and p:lines(o.text, 16, inner, "Regular", 9) or {}
    local list, stacked = alertButtons(o)
    local btn_h, gap = 48, 10
    local bh = stacked and (2 * btn_h + gap) or btn_h
    local top = o.spinner and 60 or 0
    local h = 24 + top + #title * 26 + (#body > 0 and 8 + #body * 22 or 0) + 22 + bh + pad
    local x, y = (632 - W) / 2, floor((840 - h) / 2)
    card(d, bb, x, y, W, h)
    local ty = y + 24
    local align = o.spinner and "center" or "left"
    local tx = o.spinner and 316 or (x + tpad)
    if o.spinner then spinner(p, bb, p:x(316), p:px(ty + 22)) ty = ty + top end
    for _, line in ipairs(title) do
        p:label(bb, line, tx, ty + 13, 20, { weight = "Bold", align = align, max = inner })
        ty = ty + 26
    end
    if #body > 0 then ty = ty + 8 end
    for _, line in ipairs(body) do
        p:label(bb, line, tx, ty + 11, 16, { gray = 0x33, align = align, max = inner })
        ty = ty + 22
    end
    local by = y + h - pad - bh
    local function act(kind)
        if kind == "ok" then return function() d:finish(o.fn) end end
        return function() d:finish(o.cancel_fn) end
    end
    local bx, bw = x + pad, W - 2 * pad
    for i, b in ipairs(list) do
        local primary = b[2] == "p"
        if stacked then
            pill(d, bb, bx, by + (i - 1) * (btn_h + gap), bw, btn_h, b[1],
                primary and 0x11 or 0xE2, primary and 0xFF or 0x11, act(b[3]))
        else
            local w = (bw - (#list - 1) * gap) / #list
            pill(d, bb, bx + (i - 1) * (w + gap), by, w, btn_h, b[1],
                primary and 0x11 or 0xE2, primary and 0xFF or 0x11, act(b[3]))
        end
    end
end

-- opts: title, text, ok, cancel, fn, destructive
function DRAW.confirm(d, bb)
    local o = d.opts
    if not (o.destructive or o.icon or o.logo) then return drawAlert(d, bb) end
    local p = d.p
    local title = p:lines(o.title, 17, 264, "Bold", 3)
    local body = o.text and p:lines(o.text, 15, 264, "Regular", 9) or {}
    local icon = o.logo and 84 or ((o.destructive or o.icon) and 40 or 0)
    local buttons = (o.destructive or o.stacked) and 100 or 48
    local h = 22 + icon + #title * 23 + (#body > 0 and 8 + #body * 20 or 0) + 18 + buttons + 14
    local x, y = 166, floor((840 - h) / 2)
    card(d, bb, x, y, 300, h)
    local ty = y + 22
    if o.logo then
        logo(p, bb, x + 118, ty, 64)
        ty = ty + icon
    elseif o.icon == "bateria" then
        p:box(bb, x + 18, ty + 6, 26, 15, 4, 0xF4, 0x11)
        p:box(bb, x + 45, ty + 11, 3, 5, 1, 0x11)
        p:box(bb, x + 21, ty + 9, 5, 9, 1, 0x11)
        ty = ty + icon
    elseif o.destructive then
        ICONS.aviso(p, bb, p:x(x + 18), p:px(ty))
        ty = ty + icon
    end
    for _, line in ipairs(title) do
        p:label(bb, line, x + 18, ty + 11, 17, { weight = "Bold", max = 264 })
        ty = ty + 23
    end
    if #body > 0 then ty = ty + 8 end
    for _, line in ipairs(body) do
        p:label(bb, line, x + 18, ty + 10, 15, { gray = 0x22, max = 264 })
        ty = ty + 20
    end
    local by = y + h - 14 - buttons
    local ok = function() d:finish(o.fn) end
    local cancel = function() d:finish(o.cancel_fn) end
    if o.stacked then
        pill(d, bb, x + 14, by, 272, 46, o.ok, 0x11, 0xFF, ok)
        pill(d, bb, x + 14, by + 54, 272, 46, o.cancel, 0xDE, 0x11, cancel)
    elseif o.destructive then
        pill(d, bb, x + 14, by, 272, 46, o.ok, 0xFF, 0x11, ok, 0x11)
        pill(d, bb, x + 14, by + 54, 272, 46, o.cancel or "Cancelar", 0x11, 0xFF, cancel)
    else
        pill(d, bb, x + 14, by, 130, 48, o.cancel or "Cancelar", 0xDE, 0x11, cancel)
        pill(d, bb, x + 156, by, 130, 48, o.ok, 0x11, 0xFF, ok)
    end
end

-- opts: title (libro), author. «Abriendo libro»: portada, nombre y barra de pasos.
function DRAW.opening(d, bb)
    local p, o = d.p, d.opts
    local W, inner = 400, 352
    local lines = p:lines(o.title or "", 16, inner, "Regular", 2)
    local h = 26 + 120 + 18 + 26 + 8 + #lines * 22 + (o.author and 22 or 0) + 20 + 10 + 22
    local x, y = (632 - W) / 2, floor((840 - h) / 2)
    card(d, bb, x, y, W, h)
    local cx, ty = 316, y + 26
    p:shade(bb, p:x(cx - 42), p:px(ty), p:px(84), p:px(120), p:px(10), 10, 5, 0.2)
    p:box(bb, cx - 42, ty, 84, 120, 10, 0x30, 0x11)
    local letter = (o.title or "L"):match("^[%z\1-\127\194-\244][\128-\191]*") or "L"
    p:label(bb, letter:upper(), cx, ty + 60, 44, { weight = "Bold", gray = 0xFF, align = "center" })
    ty = ty + 138
    p:label(bb, "Abriendo libro", cx, ty + 13, 20, { weight = "Bold", align = "center", max = inner })
    ty = ty + 34
    for _, line in ipairs(lines) do
        p:label(bb, line, cx, ty + 11, 16, { gray = 0x33, align = "center", max = inner })
        ty = ty + 22
    end
    if o.author and o.author ~= "" then
        p:label(bb, o.author, cx, ty + 11, 16, { gray = 0x55, align = "center", max = inner })
        ty = ty + 22
    end
    ty = ty + 20
    for i = 0, 4 do
        p:box(bb, cx - 118 + i * 48, ty, 44, 10, 5, i < 3 and 0x11 or 0xBD)
    end
end

-- opts: title, text, value, min, max, step, unit, ok, fn(value)
function DRAW.value(d, bb)
    local p, o = d.p, d.opts
    local x, y = 166, 296
    card(d, bb, x, y, 300, 248)
    p:label(bb, o.title, x + 18, y + 32, 17, { weight = "Bold", max = 264 })
    if o.text then p:label(bb, o.text, x + 18, y + 60, 15, { gray = 0x22, max = 264 }) end
    p:box(bb, x + 14, y + 84, 272, 88, 24, 0xFF)
    p:label(bb, tostring(d.value), x + 150, y + 118, 44, { weight = "Bold", align = "center" })
    if o.unit then p:label(bb, o.unit, x + 150, y + 154, 13, { gray = 0x55, align = "center" }) end
    for i, side in ipairs({ -1, 1 }) do
        local cx = x + (i == 1 and 52 or 248)
        p:box(bb, cx - 24, y + 104, 48, 48, 24, 0xFA, 0xBD)
        p:label(bb, side < 0 and "−" or "+", cx, y + 127, 26, { align = "center" })
        d:zone(cx - 28, y + 100, 56, 56, function()
            d.value = max(o.min, min(o.max, d.value + side * (o.step or 1)))
            d:redraw()
        end)
    end
    pill(d, bb, x + 14, y + 186, 130, 48, "Cancelar", 0xDE, 0x11, function() d:finish() end)
    pill(d, bb, x + 156, y + 186, 130, 48, o.ok or "Guardar", 0x11, 0xFF, function()
        local v = d.value
        d:finish(o.fn and function() o.fn(v) end)
    end)
end

local POWER = {
    { "reposo", "Reposo", "Bloquea la pantalla", "RequestSuspend" },
    { "reiniciar", "Reiniciar KOReader", "Vuelve a abrirse en unos segundos", "Restart" },
    { "salir", "Salir de KOReader", "Vuelve a la interfaz de Kindle", "Exit" },
}

function DRAW.power(d, bb)
    local p = d.p
    local x, y, w = 147, 472, 338
    card(d, bb, x, y, w, 338)
    p:label(bb, "Energía", x + 22, y + 30, 17, { weight = "Bold" })
    for i, row in ipairs(POWER) do
        local ry = y + 54 + (i - 1) * 72
        p:box(bb, x + 14, ry, w - 28, 64, 30, 0xDE)
        ICONS[row[1]](p, bb, p:x(x + 36), p:px(ry + 20))
        p:label(bb, row[2], x + 74, ry + 24, 17, { weight = "SemiBold" })
        p:label(bb, row[3], x + 74, ry + 45, 12, { gray = 0x33 })
        d:zone(x + 14, ry, w - 28, 64, function()
            d:finish(function()
                if row[4] == "Restart" then return M.restart() end
                UIManager:broadcastEvent(event(row[4]))
            end)
        end)
    end
    pill(d, bb, x + 14, y + 276, w - 28, 48, "Cancelar", 0x11, 0xFF, function() d:finish() end)
end

function spinner(p, bb, cx, cy)
    for i = 0, 7 do
        local a = math.rad(i * 45 - 90)
        local gray = 0x11 + (7 - i) * 0x18
        C.stroke(bb, { { cx + p:px(9) * math.cos(a), cy + p:px(9) * math.sin(a) },
            { cx + p:px(19) * math.cos(a), cy + p:px(19) * math.sin(a) } }, max(2, p:px(4)), gray)
    end
end

local function dialogClass()
    if Dialog then return Dialog end
    local InputContainer = require("ui/widget/container/inputcontainer")
    local GestureRange = require("ui/gesturerange")
    local Device = require("device")
    Dialog = InputContainer:extend{ name = "sios_dialogo" }

    function Dialog:init()
        self.p = painter()
        self.dimen = require("ui/geometry"):new{ x = 0, y = 0, w = self.p.W, h = self.p.H }
        local function range() return self.dimen end
        self.ges_events = {
            TapDialog = { GestureRange:new{ ges = "tap", range = range } },
            SwipeDialog = { GestureRange:new{ ges = "swipe", range = range } },
            HoldDialog = { GestureRange:new{ ges = "hold", range = range } },
        }
        if Device:hasKeys() then self.key_events = { BackDialog = { { "Back" } } } end
        self.value = self.opts and self.opts.value
        self.hits = {}
    end

    function Dialog:zone(x, y, w, h, fn)
        local p = self.p
        self.hits[#self.hits + 1] = { x = p:x(x), y = p:px(y), w = p:px(w), h = p:px(h), fn = fn }
    end

    -- Lo que había debajo se guarda una vez: así el velo no se acumula.
    function Dialog:paintTo(bb)
        local ok, err = pcall(function()
            local W, H = self.p.W, self.p.H
            if not self.under then
                self.under = Blitbuffer.new(W, H, bb.getType and bb:getType() or Blitbuffer.TYPE_BB8)
                self.under:blitFrom(bb, 0, 0, 0, 0, W, H)
                C.dim(self.under, 0.72)
            end
            bb:blitFrom(self.under, 0, 0, 0, 0, W, H)
            self.hits = {}
            DRAW[self.kind](self, bb)
        end)
        if not ok then
            logger.warn("iNK diálogo:", err)
            self.hits = { { x = 0, y = 0, w = self.p.W, h = self.p.H, fn = function() self:finish() end } }
        end
    end

    function Dialog:redraw() UIManager:setDirty(self, "ui") end

    function Dialog:finish(fn)
        UIManager:close(self, "ui")
        if fn then UIManager:nextTick(fn) end
    end

    function Dialog:onTapDialog(_, ges)
        local pos = ges.pos
        for _, r in ipairs(self.hits) do
            if pos.x >= r.x and pos.x < r.x + r.w and pos.y >= r.y and pos.y < r.y + r.h then
                r.fn()
                break
            end
        end
        return true
    end
    function Dialog:onSwipeDialog() return true end
    function Dialog:onHoldDialog() return true end
    function Dialog:onBackDialog() self:finish() return true end
    function Dialog:onCloseWidget()
        if self.under then self.under:free() self.under = nil end
        UIManager:setDirty("all", "ui")
    end

    return Dialog
end

local function make(kind, opts)
    return require("ink/guard").widget(dialogClass(), "dialogo"):new{ kind = kind, opts = opts }
end

local function open(kind, opts)
    local ok, res = pcall(function()
        local w = make(kind, opts)
        UIManager:show(w, "ui")
        return w
    end)
    if ok then return res end
    logger.warn("iNK diálogo:", res)
end

-- La ventana «Abriendo libro» de un archivo (sin mostrarla).
function M.opening(file)
    local book = require("ink/datos_libros").info(file)
    return make("opening", { title = book.title, author = book.author })
end

-- «Abriendo libro»: KOReader lo avisa con un cuadro de texto; aquí se cambia por
-- la alerta de iNK (mismo momento, mismo cierre). Si algo falla, queda el de KOReader.
function M.hookOpening()
    if M._hooked then return end
    local ReaderUI = require("apps/reader/readerui")
    local orig = ReaderUI.showReaderCoroutine
    if type(orig) ~= "function" then return end
    M._hooked = true
    function ReaderUI:showReaderCoroutine(file, provider, seamless, ...)
        local show = UIManager.show
        if not seamless then
            UIManager.show = function(um, widget, ...)
                UIManager.show = show
                if widget and widget.timeout == 0.0 and not widget.invisible then
                    local ok, w = pcall(M.opening, file)
                    if ok and w then
                        show(um, w, ...)
                        UIManager:scheduleIn(0, function() UIManager:close(w, "ui") end)
                        return
                    end
                end
                return show(um, widget, ...)
            end
        end
        local ok, err = pcall(orig, self, file, provider, seamless, ...)
        UIManager.show = show
        if not ok then error(err, 0) end
    end
end

-- Si el diseño falla, se pregunta con la ventana de KOReader: nunca en silencio.
function M.confirm(o)
    return open("confirm", o) or UIManager:show(require("ui/widget/confirmbox"):new{
        text = o.title .. (o.text and ("\n\n" .. o.text) or ""), ok_text = o.ok,
        cancel_text = o.cancel or "Cancelar", ok_callback = o.fn })
end

-- Aviso con un solo botón (reemplaza al cuadro de texto de KOReader).
-- Con salto de línea: la primera línea es el título; sin él, un texto corto
-- es el título y uno largo va como mensaje bajo «Aviso».
function M.aviso(title, text, ok)
    if title and not text then
        local first, rest = tostring(title):match("^(.-)\n+(.+)$")
        if first then title, text = first, rest
        elseif #title > 32 then title, text = "Aviso", title end
    end
    local w = open("confirm", { title = title, text = text, ok = ok or "Entendido", single = true })
    if w then return w end
    return UIManager:show(require("ui/widget/infomessage"):new{ text = tostring(title) .. (text and ("\n\n" .. text) or "") })
end
M.info = M.aviso

-- Algo no abrió: alerta sin el texto técnico (queda en el registro de iNK).
function M.fallo(title, err)
    pcall(function() require("ink/guard").record(title, err) end)
    return M.aviso(title, "Algo falló al iniciar. El detalle quedó en el registro de iNK.")
end

-- Espera con rueda y Cancelar. Devuelve la ventana: se cierra con UIManager:close.
-- Al cancelar llama a dismiss_callback, como el aviso de KOReader (Trapper).
function M.progress(title, text, cancel)
    local w
    w = open("confirm", { title = title, text = text, spinner = true, cancel = cancel or "Cancelar",
        cancel_fn = function() if w and w.dismiss_callback then w.dismiss_callback() end end })
    return w
end

function M.value(o) return open("value", o) end
function M.power() return open("power", {}) end

---------------------------------------------------------------- Reiniciando

function M.restart()
    pcall(function()
        local Widget = require("ui/widget/widget")
        local p = painter()
        local screen = Widget:extend{}
        function screen:paintTo(bb)
            bb:paintRect(0, 0, p.W, p.H, Blitbuffer.Color8(0xFF))
            spinner(p, bb, floor(p.W / 2), p:px(371))
            p:label(bb, "Reiniciando KOReader…", 316, 446, 20, { weight = "SemiBold", align = "center" })
        end
        UIManager:show(screen:new{ dimen = require("ui/geometry"):new{ x = 0, y = 0, w = p.W, h = p.H } }, "full")
        UIManager:forceRePaint()
    end)
    UIManager:broadcastEvent(event("Restart"))
end

---------------------------------------------------------------- Trabajando

-- Tarjeta de cristal con rueda y texto, para esperas cortas («Buscando
-- actualizaciones…»). Devuelve una función que la cierra.
function M.working(text, with_logo, full)
    local widget
    pcall(function()
        local Widget = require("ui/widget/widget")
        local p = painter()
        local Card = Widget:extend{ name = "sios_trabajando", covers_fullscreen = full and true or false }
        function Card:paintTo(bb)
            local ok, err = pcall(function()
                if full then bb:paintRect(0, 0, bb:getWidth(), bb:getHeight(), require("ffi/blitbuffer").Color8(0xFF)) end
                local w, h = 300, with_logo and 236 or 168
                local x, y = (632 - w) / 2, floor((840 - h) / 2)
                card({ p = p }, bb, x, y, w, h)
                local top = 0
                if with_logo then logo(p, bb, 316 - 32, y + 22, 64) top = 76 end
                spinner(p, bb, p:x(316), p:px(y + 58 + top))
                p:label(bb, text, 316, y + 126 + top, 17, { weight = "SemiBold", align = "center", max = w - 40 })
            end)
            if not ok then logger.warn("iNK trabajando:", err) end
        end
        widget = Card:new{ dimen = require("ui/geometry"):new{ x = 0, y = 0, w = p.W, h = p.H } }
        UIManager:show(widget, "ui")
        UIManager:forceRePaint()
    end)
    return function()
        if widget then UIManager:close(widget, "ui") widget = nil end
    end
end

---------------------------------------------------------------- Aviso corto

function M.toast(text)
    pcall(function()
        local Widget = require("ui/widget/widget")
        local p = painter()
        local Toast = Widget:extend{ toast = true }
        function Toast:paintTo(bb)
            local w = min(560, p:pt(p:width(text, 15, "SemiBold")) + 48)
            local x = (632 - w) / 2
            p:shade(bb, p:x(x), p:px(18), p:px(w), p:px(52), p:px(26), 12, 5, 0.16)
            p:box(bb, x, 18, w, 52, 26, 0xF7, 0xB4)
            p:label(bb, text, 316, 44, 15, { weight = "SemiBold", align = "center", max = 520 })
        end
        local area = require("ui/geometry"):new{ x = 0, y = 0, w = p.W, h = p:px(90) }
        local t = Toast:new{ dimen = area }
        local function close() UIManager:close(t, "ui", area) end
        function Toast:handleEvent(ev)
            if ev.handler == "onGesture" then close()
            elseif ev.handler == "onCloseWidget" then UIManager:unschedule(close) end
            return false
        end
        UIManager:show(t, "ui", area)
        UIManager:scheduleIn(2, close)
    end)
end

return M
