-- El lector de iNK: la capa que va sobre el libro, según las pantallas del
-- lienzo (puntos sobre 632 x 840). El libro lo sigue pintando KOReader; aquí
-- se dibujan los controles, las hojas y la barra de progreso, y cada acción
-- llama a KOReader (lector_ko.lua).
--
-- Tocar arriba o abajo abre los controles. Deslizar desde arriba y desde abajo
-- sigue abriendo los menús de siempre. Se apaga en Herramientas > iNK.

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Base = require("ink/app_base")
local Lienzo = require("ink/lienzo")
local K = require("ink/lector_ko")

local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Screen = Device.screen

local M = {}

local L = Base:extend{
    name = "sios_lector",
    covers_fullscreen = false,   -- el libro se ve debajo
}
M.L = L

local function enabled() return G_reader_settings:nilOrTrue("ink_lector") end
M.enabled = enabled

---------------------------------------------------------------- Piezas

-- Medidas y fuentes, sin ser un widget (lo usa también la barra de progreso).
local function metrics(o)
    o.W, o.H = Screen:getWidth(), Screen:getHeight()
    o.s = min(o.W / 632, o.H / 840)
    o.ox = floor((o.W - 632 * o.s) / 2)
    o.widths = {}
    return o
end

local sizes = {}
local function pngSize(file)
    if sizes[file] == nil then
        local f = io.open(file, "rb")
        local head = f and f:read(24)
        if f then f:close() end
        sizes[file] = head and #head == 24 and (head:byte(19) * 256 + head:byte(20)) or false
    end
    return sizes[file]
end

-- Icono del lienzo centrado en (cx, cy) px; sin medida, la del diseño.
function L:icon(bb, name, cx, cy, w, h, gray)
    local file = self.plugin_dir .. "iconos/lector/" .. name .. ".png"
    w = w or (pngSize(file) or 44) / 2
    local pw, ph = self:px(w), self:px(h or w)
    local x, y = cx - floor(pw / 2), cy - floor(ph / 2)
    local function draw(target, tx, ty)
        self:image(target, { file = file, width = pw, height = ph, alpha = true }, tx, ty)
    end
    if gray and gray > 0 then
        require("ink/glass").stamp(bb, Blitbuffer, x, y, pw, ph, gray, function(tmp) draw(tmp, 0, 0) end)
    else
        draw(bb, x, y)
    end
end

-- Lo último que se dibuja queda encima: sus toques mandan.
function L:addHit(x, y, w, h, fn, hold, drag)
    table.insert(self.hits, 1, { x = x, y = y, w = w, h = h, fn = fn, hold = hold, drag = drag })
end

-- Zona en puntos.
function L:zone(x, y, w, h, fn, hold)
    self:addHit(self:x(x), self:px(y), self:px(w), self:px(h), fn, hold)
end

-- Texto en puntos.
function L:label(bb, str, x, y, size, o)
    return self:text(bb, str, self:x(x), self:px(y), size, o)
end

-- Caja redondeada en puntos.
function L:box(bb, x, y, w, h, r, fill, line)
    self:round(bb, self:x(x), self:px(y), self:px(w), self:px(h), self:px(r), fill,
        line and { line = line, bw = max(1, self:px(1)) } or nil)
end

function L:hline(bb, x, y, w, gray)
    self:rect(bb, self:x(x), self:px(y), self:px(w), max(1, self:px(1)), gray or 0xDD)
end

-- Sombra del lienzo: la misma tramada de las apps (sin anillos), más suave
-- porque aquí va sobre el texto.
function L:shade(bb, x, y, w, h, r, spread, dy, k)
    C.shadow(bb, x, y, w, h, r, self:px(spread), (dy < 0 and -1 or 1) * self:px(math.abs(dy)), k)
end

-- Botón redondo de vidrio.
function L:button(bb, x, y, d, icon, fn, off)
    local px, py, pd = self:x(x), self:px(y), self:px(d)
    self:pane(bb, px, py, pd, pd, pd / 2, { line = 0xB4, spread = 12, dark = 0.09 })
    self:icon(bb, icon, px + floor(pd / 2), py + floor(pd / 2), nil, nil, off and 0xA0 or nil)
    if fn and not off then
        self:addHit(px - self:px(6), py - self:px(6), pd + self:px(12), pd + self:px(12), fn)
    end
end

-- Barra de avance con "14 de 1024" debajo. `y` es el borde de arriba.
function L:progress(bb, y, page, pages)
    local x, w = self:x(96), self:px(440)
    local py, h = self:px(y), self:px(5)
    self:round(bb, x, py, w, h, h / 2, 0xD8)
    self:round(bb, x, py, max(h, floor(w * min(1, page / max(1, pages)))), h, h / 2, 0x11)
    self:label(bb, ("%d de %d"):format(page, pages), 316, y + 18, 12, { gray = 0x55, align = "center" })
end

---------------------------------------------------------------- Ciclo de vida

function L:init()
    metrics(self)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.W, h = self.H }
    local function range() return self.dimen end
    self.ges_events = {
        TapAjustes = { GestureRange:new{ ges = "tap", range = range } },
        SwipeAjustes = { GestureRange:new{ ges = "swipe", range = range } },
        HoldAjustes = { GestureRange:new{ ges = "hold", range = range } },
    }
    if Device:hasKeys() then self.key_events = { BackAjustes = { { "Back" } } } end
    self.hits, self.pending = {}, {}
    self.ko = K.new(self.ui)
    self.stack = { { view = self.first_view or "controles", data = self.first_data or {} } }
    self.stale = true     -- falta copiar la página que hay debajo
    self.dirty = true
end

function L:current() return self.stack[#self.stack] end

function L:redraw(mode)
    self.dirty = true
    UIManager:setDirty(self, mode or "ui")
end
L.refresh = L.redraw

function L:go(view, data)
    self.popup = nil
    self.stack[#self.stack + 1] = { view = view, data = data or {} }
    self:redraw("ui")
end

function L:swap(view, data)
    local top = self.stack[#self.stack]
    if top and top.leave then pcall(top.leave) end
    self.popup = nil
    self.stack[#self.stack] = { view = view, data = data or {} }
    self:redraw("ui")
end

function L:back()
    if self.popup then
        self.popup = nil
        return self:redraw("ui")
    end
    local top = table.remove(self.stack)
    if top and top.leave then pcall(top.leave) end
    if #self.stack == 0 then return self:close() end
    self:redraw("ui")
end

function L:close()
    if self.closed then return true end
    UIManager:close(self, "ui")
    return true
end

-- Hace algo que cambia el libro: KOReader lo repinta y la capa vuelve encima.
function L:apply(fn)
    local ok, err = pcall(fn)
    if not ok then
        logger.warn("iNK lector:", err)
        self:info("No se pudo hacer: " .. tostring(err))
    end
    if self.closed then return end
    self.stale, self.dirty = true, true
    UIManager:setDirty("all", "ui")
end

-- Cierra la capa y después hace fn.
function L:leave(fn)
    self:close()
    UIManager:nextTick(function()
        local ok, err = pcall(fn)
        if not ok then logger.warn("iNK lector:", err) end
    end)
end

function L:paintTo(bb)
    if not self.cache then
        local kind = bb.getType and bb:getType() or Blitbuffer.TYPE_BB8
        self.cache = Blitbuffer.new(self.W, self.H, kind)
        self.under = Blitbuffer.new(self.W, self.H, kind)
        self.stale = true
    end
    if self.stale then
        self.under:blitFrom(bb, 0, 0, 0, 0, self.W, self.H)
        self.stale, self.dirty = false, true
    end
    if self.dirty or self.volatile then
        self.dirty = false
        self:render(self.cache)
    end
    bb:blitFrom(self.cache, 0, 0, 0, 0, self.W, self.H)
end

function L:render(bb)
    bb:blitFrom(self.under, 0, 0, 0, 0, self.W, self.H)
    self.hits, self.pending, self.swipe = {}, {}, nil
    local entry = self:current()
    local ok, err = pcall(self["draw_" .. entry.view], self, bb, entry.data, entry)
    if not ok then
        -- Nunca se deja al lector atrapado: aviso y un toque cierra.
        logger.warn("iNK lector:", err)
        pcall(self.box, self, bb, 40, 380, 552, 80, 24, 0xFF, 0x00)
        pcall(self.label, self, bb, "No se pudo dibujar. Toca para volver al libro.", 316, 420, 17,
            { align = "center" })
        self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:close() end } }
    elseif self.popup then
        if self.popup.kind == "menu" then self.hits = {} end
        ok, err = pcall(self.paintPopup, self, bb)
        if not ok then
            logger.warn("iNK lector:", err)
            self.popup = nil
        end
    end
    self:loadPending()
end

function L:onTapAjustes(_, ges)
    self.volatile = false
    self:dispatch(ges.pos, "fn")
    return true
end

function L:onSwipeAjustes(_, ges)
    local dir = ges.direction
    if dir == "east" or dir == "west" then
        for _, r in ipairs(self.hits) do
            local p = ges.pos
            if r.drag and p.x >= r.x and p.x < r.x + r.w and p.y >= r.y and p.y < r.y + r.h then
                pcall(r.drag, p.x + (ges.distance or 0) * (dir == "east" and 1 or -1))
                return true
            end
        end
    end
    if self.popup then
        self:back()
    elseif self.swipe then
        local ok, err = pcall(self.swipe, dir)
        if not ok then logger.warn("iNK lector:", err) end
    end
    return true
end

function L:onBackAjustes() self:back() return true end
function L:onResume() self:redraw("full") end
function L:onSuspend() end
function L:onNetworkConnected() end
function L:onNetworkDisconnected() end
function L:onSetDimensions() self:close() end
function L:onSetRotationMode() self:close() end

function L:onCloseWidget()
    self.closed = true
    for _, entry in ipairs(self.stack) do
        if entry.leave then pcall(entry.leave) end
    end
    if self.cache then self.cache:free() self.cache = nil end
    if self.under then self.under:free() self.under = nil end
    if self._load then UIManager:unschedule(self._load) end
    if M.current == self then M.current = nil end
    if self.on_closed then pcall(self.on_closed) end
end

---------------------------------------------------------------- Controles

function L:draw_controles(bb, data)
    local ko = self.ko
    -- Tocar el centro (o fuera de los botones) los esconde.
    self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:close() end } }
    self.swipe = function() self:close() end
    local manga = ko:isManga()

    self:button(bb, 24, 18, 44, "cerrar", function() self:leave(function() ko:closeBook() end) end)
    local marked = ko:isBookmarked()
    self:button(bb, 564, 18, 44, marked and "marcador_lleno" or "marcador",
        function()
            self:apply(function() ko:toggleBookmark() end)
            require("ink/dialogos").toast(marked and "Marcador quitado" or "Marcador añadido")
        end)
    self:button(bb, 24, 758, 48, "atras", function() self:apply(function() ko:goBack() end) end,
        not ko:canGoBack())
    self:button(bb, 560, 758, 48, "puntos", function()
        if manga then self:go("manga") else self:go("menu") end
    end)

    local page, pages = ko:page(), ko:pages()
    if manga then
        self:pane(bb, self:x(96), self:px(758), self:px(440), self:px(48), self:px(24), { line = 0xB4, spread = 12, dark = 0.09 })
        local rtl = ko:rtl()
        local left, right = rtl and pages or page, rtl and page or pages
        local lw = self:label(bb, tostring(left), 114, 782, 12, { weight = "SemiBold" })
        local rw = self:label(bb, tostring(right), 518, 782, 12, { weight = "SemiBold", align = "right" })
        local x0 = self:x(114) + lw + self:px(12)
        local w = self:x(518) - rw - self:px(12) - x0
        local h, y = self:px(5), self:px(782) - self:px(2)
        local done = floor(w * min(1, page / max(1, pages)))
        self:round(bb, x0, y, w, h, h / 2, 0xCC)
        self:round(bb, rtl and (x0 + w - done) or x0, y, max(h, done), h, h / 2, 0x11)
    else
        self:box(bb, 84, 760, 464, 40, 14, 0xFF)  -- que el texto no se cruce con la barra
        self:progress(bb, 770, page, pages)
    end
    self:zone(96, 758, 440, 48, function() self:go("ir") end)
end

---------------------------------------------------------------- Menú "···"

function L:draw_menu(bb, data)
    self:draw_controles(bb, data)
    local ko = self.ko
    -- Tocar fuera vuelve a los controles.
    self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:back() end } }
    self.swipe = function() self:back() end

    local x, y, w, h = 322, 460, 286, 290
    self:shade(bb, self:x(x), self:px(y), self:px(w), self:px(h), self:px(30), 22, 8, 0.13)
    self:box(bb, x, y, w, h, 30, 0xFC, 0xB4)
    self:zone(x, y, w, h, function() end)

    local tiles = {
        { label = "Compartir", icon = "compartir", off = true },
        { label = "Bloquear", icon = "candado", off = not ko:canLockRotation(),
          tap = function() self:apply(function() ko:toggleRotationLock() end) end },
        { label = "Buscar", icon = "lupa", tap = function() self:go("buscar") end },
    }
    local tw = (w - 20 - 12) / 3
    for i, tile in ipairs(tiles) do
        local tx = x + 10 + (i - 1) * (tw + 6)
        self:box(bb, tx, y + 10, tw, 70, 18, 0xF0)
        self:icon(bb, tile.icon, self:x(tx + tw / 2), self:px(y + 36), nil, nil, tile.off and 0xA0 or nil)
        self:label(bb, tile.label, tx + tw / 2, y + 63, 12,
            { weight = "SemiBold", align = "center", gray = tile.off and 0x99 or 0x00 })
        if not tile.off then self:zone(tx, y + 10, tw, 70, tile.tap) end
    end

    local count = #ko:annotations()
    local rows = {
        { icon = "indice", label = "Índice", right = ("%d %%"):format(floor(ko:percent() * 100 + 0.5)),
          line = true, view = "indice" },
        { icon = "marcador", label = "Marcadores y notas", right = tostring(count), view = "marcadores" },
        { icon = "brillo", label = "Temas y ajustes", right = "Aa", line = true, view = "temas" },
    }
    local ry = y + 88
    for _, row in ipairs(rows) do
        if row.line then self:hline(bb, x + 10, ry, w - 20, 0xD4) end
        self:icon(bb, row.icon, self:x(x + 31), self:px(ry + 24), 20)
        local rw = self:label(bb, row.right, x + w - 20, ry + 24, 15, { gray = 0x66, align = "right" })
        self:label(bb, row.label, x + 55, ry + 24, 17,
            { weight = "Medium", max = w - 55 - 30 - self:pt(rw) })
        self:zone(x, ry, w, 48, function() self:go(row.view) end)
        ry = ry + 48
    end
    self:hline(bb, x + 10, ry, w - 20, 0xD4)
    self:label(bb, "Barra de progreso", x + 20, ry + 24, 17, { weight = "Medium", max = w - 100 })
    self:switch(bb, x + w - 16, ry + 24, M.barOn(), function()
        self:apply(function()
            G_reader_settings:saveSetting("ink_barra", not M.barOn())
            M.applyBar(self.ui)
        end)
    end, false, x, w)
end

---------------------------------------------------------------- Temas de página

-- invert: página en negativo; light/dark: cuánto se aclara u oscurece después.
M.THEMES = {
    { id = "original", label = "Original", card = 0xFF, ink = 0x00, font = "SerifRegular" },
    { id = "silencio", label = "Silencio", card = 0x55, ink = 0xFF, font = "SerifRegular",
      invert = true, light = 0.333 },
    { id = "papel", label = "Papel", card = 0xE8, ink = 0x00, font = "SerifRegular", dark = 0.09 },
    { id = "negrita", label = "Negrita", card = 0xFF, ink = 0x00, font = "Bold", bold = true },
    { id = "calma", label = "Calma", card = 0xD6, ink = 0x22, font = "SerifRegular", dark = 0.16 },
    { id = "enfoque", label = "Enfoque", card = 0x11, ink = 0xFF, font = "Bold", bold = true,
      invert = true, light = 0.067 },
}

function M.theme()
    local id = G_reader_settings:readSetting("ink_tema")
    for _, t in ipairs(M.THEMES) do
        if t.id == id then return t end
    end
    return M.THEMES[1]
end

-- Cambia de tema. El grosor de letra del usuario se guarda y se devuelve.
function M.setTheme(ko, theme)
    local was = M.theme()
    G_reader_settings:saveSetting("ink_tema", theme.id)
    if not ko:rolling() then return end
    if theme.bold and not was.bold then
        ko.ui.doc_settings:saveSetting("ink_grosor_antes", ko:weight())
        ko:setWeight(1)
    elseif was.bold and not theme.bold then
        ko:setWeight(ko.ui.doc_settings:readSetting("ink_grosor_antes") or 0)
    end
end

---------------------------------------------------------------- Barra de lectura

local BAR_MARGIN = 65   -- margen inferior (de KOReader) que deja libre la barra

function M.barOn() return G_reader_settings:isTrue("ink_barra") end

-- Pone o quita la barra: oculta la barra de estado de KOReader y, en EPUB,
-- reserva sitio abajo. Al quitarla se devuelve lo que había.
function M.applyBar(ui)
    local on = enabled() and M.barOn()
    local footer = ui.view and ui.view.footer
    local ds = ui.doc_settings
    if footer and footer.applyFooterMode then
        local mode = on and (footer.mode_list and footer.mode_list.off or 0)
            or G_reader_settings:readSetting("reader_footer_mode") or 1
        if mode and (on or ui.ink_footer_hidden) then
            footer:applyFooterMode(mode)
            footer:onUpdateFooter(true)
            ui.ink_footer_hidden = on or nil
        end
    end
    if ui.rolling and ui.typeset and ui.document.configurable then
        local conf = ui.document.configurable
        if on then
            if (conf.b_page_margin or 0) < BAR_MARGIN then
                ds:saveSetting("ink_margen_antes", conf.b_page_margin or 0)
                conf.b_page_margin = BAR_MARGIN
                ui.typeset:onSetPageBottomMargin(BAR_MARGIN)
            end
        else
            local before = ds:readSetting("ink_margen_antes")
            if before then
                ds:delSetting("ink_margen_antes")
                conf.b_page_margin = before
                ui.typeset:onSetPageBottomMargin(before)
            end
        end
    end
end

-- Se pinta con la página: barra de lectura y tema.
function M.viewModule(ui, plugin_dir)
    local painter
    local function paint(bb)
        -- En las miniaturas no va ni la barra ni el tema.
        if not enabled() or ui.ink_thumbnail then return end
        local ko = K.new(ui)
        if M.barOn() then
            if not painter or painter.W ~= Screen:getWidth() or painter.H ~= Screen:getHeight() then
                painter = metrics(setmetatable({ plugin_dir = plugin_dir }, { __index = L }))
            end
            if not ko:rolling() then painter:box(bb, 84, 760, 464, 40, 14, 0xFF) end
            painter:progress(bb, 770, ko:page(), ko:pages())
        end
        local t = M.theme()
        local W, H = bb:getWidth(), bb:getHeight()
        -- Los temas en negativo no se aplican a cómics ni manga.
        if t.invert and require("ink/originales").isComic(ui.document) then return end
        if t.invert then
            bb:invertRect(0, 0, W, H)
            bb:lightenRect(0, 0, W, H, t.light)
        elseif t.dark then
            bb:darkenRect(0, 0, W, H, t.dark)
        end
    end
    return {
        paintTo = function(_, bb)
            local ok, err = pcall(paint, bb)
            if not ok then logger.warn("iNK lector, página:", err) end
        end,
    }
end

---------------------------------------------------------------- Abrir

require("ink/lector_hojas")(L, M)
require("ink/lector_extra")(L, M)

function M.show(ui, plugin_dir, view, data, on_closed)
    if M.current then M.current:close() end
    if Screen:getWidth() > Screen:getHeight() then  -- el diseño es vertical
        M.last_error = "La pantalla está en horizontal; el lector de iNK solo funciona en vertical."
        return false
    end
    local ok, res = pcall(function()
        return L:new{ ui = ui, plugin_dir = plugin_dir, first_view = view, first_data = data,
            on_closed = on_closed }
    end)
    if not ok then
        logger.err("iNK lector:", res)
        M.last_error = tostring(res)
        return false
    end
    M.current = res
    UIManager:show(res)
    -- Primero la página limpia y encima la capa.
    UIManager:setDirty("all", "ui")
    return true
end

---------------------------------------------------------------- Enganche al libro

-- ¿El toque es de otro? (enlace, subrayado, gesto propio en una esquina)
local function takenByOthers(ui, ges, corner)
    if corner and ui.gestures and ui.gestures.gestures and ui.gestures.gestures[corner] then return true end
    if K.try(false, function() return ui.link:getLinkFromGes(ges) ~= nil end) then return true end
    return K.try(false, function()
        local pos = ui.view:screenToPageTransform(ges.pos)
        for _, box in ipairs(ui.view.highlight.visible_boxes) do
            local r = box.rect
            if pos.x >= r.x and pos.x <= r.x + r.w and pos.y >= r.y and pos.y <= r.y + r.h then return true end
        end
        return false
    end)
end
M.takenByOthers = takenByOthers

local function corner(ges)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local x, y = ges.pos.x / W, ges.pos.y / H
    local v = y < 1 / 8 and "top" or (y > 7 / 8 and "bottom" or nil)
    local h = x < 1 / 8 and "left" or (x > 7 / 8 and "right" or nil)
    if v and h then
        return ("tap_%s_%s_corner"):format(v, h)
    end
end

function M.zones(ui, plugin_dir)
    local over = { "readermenu_tap", "readermenu_ext_tap", "readerconfigmenu_tap", "readerconfigmenu_ext_tap",
        "readerfooter_tap", "tap_forward", "tap_backward" }
    local function handler(ges)
        if not enabled() or takenByOthers(ui, ges, corner(ges)) then return false end
        -- Arriba a la derecha es del centro de control, si está.
        local control = package.loaded["ink/control"]
        if control and control.active and ges.pos.y < Screen:getHeight() / 8
                and control.inZone(ges, Screen:getWidth()) then return false end
        return M.show(ui, plugin_dir)
    end
    handler = require("ink/guard").wrap("lector.zona", handler, false)
    local band = 150 / 840
    -- Como en iOS: deslizar desde el borde de abajo hacia arriba cierra el libro
    -- y vuelve al inicio.
    local function exit(ges)
        if not enabled() or ges.direction ~= "north" then return false end
        UIManager:nextTick(function() pcall(function() ui:onHome() end) end)
        return true
    end
    exit = require("ink/guard").wrap("lector.inicio", exit, false)
    local swipes = { "paging_swipe", "rolling_swipe", "readermenu_swipe", "readermenu_ext_swipe",
        "readerconfigmenu_swipe", "readerconfigmenu_ext_swipe", "swipe_link" }
    return {
        { id = "ink_lector_arriba", ges = "tap", overrides = over, handler = handler,
          screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = band } },
        { id = "ink_lector_abajo", ges = "tap", overrides = over, handler = handler,
          screen_zone = { ratio_x = 0, ratio_y = 1 - band, ratio_w = 1, ratio_h = band } },
        { id = "ink_lector_inicio", ges = "swipe", overrides = swipes, handler = exit,
          screen_zone = { ratio_x = 0, ratio_y = 0.94, ratio_w = 1, ratio_h = 0.06 } },
    }
end

-- Las mismas medidas y piezas, para otros dibujos sobre el libro.
function M.painter(plugin_dir)
    return metrics(setmetatable({ plugin_dir = plugin_dir }, { __index = L }))
end

-- Antes de abrir el libro (init del plugin).
function M.prepare(ui, plugin_dir)
    M.installPatches(plugin_dir)
    if M.fonts_ready then return end
    pcall(function()
        require("document/credocument"):engineInit()
        local cre = require("libs/libkoreader-cre")
        for _, style in ipairs({ "Regular", "Italic", "Bold", "BoldItalic" }) do
            pcall(cre.registerFont, plugin_dir .. "iosconfig/fonts/Literata-" .. style .. ".ttf")
        end
        M.fonts_ready = true
    end)
end

-- Con el libro ya abierto.
function M.attach(ui, plugin_dir)
    M.ui, M.plugin_dir = ui, plugin_dir
    if not ui.ink_zones then
        ui.ink_zones = true
        ui.view:registerViewModule("ink_lector", M.viewModule(ui, plugin_dir))
        ui:registerTouchZones(M.zones(ui, plugin_dir))
    end
    -- También apagado: así se devuelve el margen que la barra haya cambiado.
    local ok, err = pcall(M.applyBar, ui)
    if not ok then logger.warn("iNK lector, barra:", err) end
    if enabled() then UIManager:setDirty(ui.dialog or "all", "ui") end
end

function M.detach(ui)
    if M.current then M.current:close() end
    if M.ui == ui then M.ui = nil end
end

require("ink/guard").widget(M.L, "lector")
return M
