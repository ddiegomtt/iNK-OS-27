-- Menús de KOReader (TouchMenu) con aspecto de Ajustes de iOS: filas blancas
-- agrupadas en tarjetas redondeadas sobre fondo gris claro; ">" en los
-- submenús, interruptor a la derecha en las casillas y marca en las
-- opciones elegidas. Los grupos son los que KOReader ya marca con
-- `separator`. Solo cambia el pintado: acciones, gestos y paginación son los
-- de KOReader. Si una fila no se puede vestir, queda con su aspecto original.

local Shapes = require("ink/shapes")
local Escala = require("ink/escala")
local logger = require("logger")

local M = {}

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local function clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end

-- Trazo de grosor `t` por una línea quebrada, con puntas redondas. Los puntos
-- van de 0 a 1 dentro de w×h.
local function stroke(w, h, points, t, gray)
    local function dist(px, py, ax, ay, bx, by)
        local dx, dy = bx - ax, by - ay
        local len2 = dx * dx + dy * dy
        local u = len2 > 0 and clamp01(((px - ax) * dx + (py - ay) * dy) / len2) or 0
        local qx, qy = ax + u * dx, ay + u * dy
        return sqrt((px - qx) ^ 2 + (py - qy) ^ 2)
    end
    return Shapes.raster(w, h, function(x, y)
        local best = 1e9
        for i = 1, #points - 1 do
            local a, b = points[i], points[i + 1]
            best = min(best, dist(x, y, a[1] * w, a[2] * h, b[1] * w, b[2] * h))
        end
        local cov = clamp01(t / 2 - best + 0.5)
        if cov > 0 then
            -- 0xFF es el papel: mezcla del gris del trazo con el blanco.
            local g = floor(0xFF - (0xFF - gray) * cov + 0.5)
            return g - g % 17
        end
    end)
end

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "init", "function", "TouchMenu")
    expect(TouchMenu, "updateItems", "function", "TouchMenu")
    local userpatch = require("userpatch")
    local Item = userpatch.getUpValue(TouchMenu.updateItems, "TouchMenuItem")
    assert(Item and type(Item.init) == "function" and type(Item.onTapSelect) == "function",
        "no se encontró TouchMenuItem")

    local Widget = c.require("ui/widget/widget")
    local Geom = c.require("ui/geometry")
    local VerticalSpan = c.require("ui/widget/verticalspan")
    local TextWidget = c.require("ui/widget/textwidget")
    local okiw, IconWidget = pcall(c.require, "ui/widget/iconwidget")
    if not okiw then IconWidget = nil end
    local Color8 = c.Blitbuffer.Color8
    local Screen = c.Screen
    local function px(dp) return Screen:scaleBySize(dp) end
    -- Medidas de iOS (puntos) -> dp del Kindle, con el factor de escala.
    local S = Escala.factor(c.theme.ios_scale, Screen:getWidth() / (Screen:scaleBySize(100) / 100))
    local function ip(pt) return px(pt * S) end
    local ROW_H = ip(52)

    -- Fuente de las filas: 17 pt de iOS (Body) con el factor de escala.
    local okf, Font = pcall(c.require, "ui/font")
    local body_pt = floor(17 * S * (((c.theme.fonts or {}).FS_BODY or 18) / 18) + 0.5)
    local ROW_FACE
    local function row_face(fallback)
        if ROW_FACE == nil then
            ROW_FACE = false
            if okf and Font and Font.getFace then
                local ok2, f = pcall(Font.getFace, Font, "cfont", body_pt)
                if ok2 and f then ROW_FACE = f end
            end
        end
        return ROW_FACE or fallback
    end

    local BG = c.theme.gray.fill        -- fondo del menú
    local ON, OFF = c.theme.gray.ink, c.theme.gray.pill
    local DIM = c.theme.gray.text_dim
    local LINE = 0xDD                   -- línea fina entre filas

    local radius = min(ip(26), floor(ROW_H / 2))
    local margin = ip(20)
    local pad = ip(16)
    local gap = ip(16)
    local gap_d = ip(8)                 -- entre el valor y la flecha

    -- Dibujo de un conjunto de tramos { x, y, w, h, gray }.
    local Shape = Widget:extend{ width = 0, height = 0 }
    function Shape:getSize() return Geom:new{ w = self.width, h = self.height } end
    function Shape:paintTo(bb, x, y)
        for _, r in ipairs(self.rects) do
            bb:paintRect(x + r.x, y + r.y, r.w, r.h, Color8(r.gray))
        end
    end

    local cache = {}
    local function shape(key, w, h, build)
        local s = cache[key]
        if not s then s = { rects = build(), w = w, h = h }; cache[key] = s end
        return Shape:new{ width = s.w, height = s.h, rects = s.rects }
    end

    local function switch(on, enabled)
        local w, h = ip(51), ip(31)
        local fill = on and (enabled and ON or DIM) or (enabled and OFF or 0xEE)
        return shape("sw" .. tostring(on) .. tostring(enabled), w, h, function()
            local out = Shapes.roundRect(w, h, h / 2, fill, fill, 0, 0xFF)
            local inset = ip(2)
            local d = h - 2 * inset
            local ox = on and (w - d - inset) or inset
            for _, r in ipairs(Shapes.roundRect(d, d, d / 2, 0xFF, 0xFF, 0, fill)) do
                out[#out + 1] = { x = r.x + ox, y = r.y + inset, w = r.w, h = r.h, gray = r.gray }
            end
            return out
        end)
    end

    local function tick(enabled)
        local s = ip(20)
        local gray = enabled and ON or DIM
        return shape("tk" .. tostring(enabled), s, s, function()
            return stroke(s, s, { { 0.14, 0.54 }, { 0.40, 0.80 }, { 0.88, 0.22 } }, ip(2.6), gray)
        end)
    end

    local function chevron()
        local w, h = ip(11), ip(19)
        return shape("cv", w, h, function()
            return stroke(w, h, { { 0.2, 0.1 }, { 0.85, 0.5 }, { 0.2, 0.9 } }, ip(2.4), 0x33)
        end)
    end

    -- Esquinas de la tarjeta: fuera del arco se vuelve a pintar el fondo.
    local corner
    local function corners(bb, x, y, w, h, top, bottom)
        if not corner then corner = Shapes.corner(radius, 0, BG, BG) end
        for _, q in ipairs(corner) do
            local color = Color8(q.gray)
            local left, right = x + q.x, x + w - q.x - q.w
            if top then
                bb:paintRect(left, y + q.y, q.w, q.h, color)
                bb:paintRect(right, y + q.y, q.w, q.h, color)
            end
            if bottom then
                bb:paintRect(left, y + h - q.y - q.h, q.w, q.h, color)
                bb:paintRect(right, y + h - q.y - q.h, q.w, q.h, color)
            end
        end
    end

    -- Primera y última fila de su grupo: los separadores de KOReader y los
    -- bordes de la página delimitan las tarjetas.
    local function position(owner)
        local menu, item = owner.menu, owner.item
        local list, i, per = menu and menu.item_table, item and item.idx, menu and menu.perpage
        if not (list and i and per and per > 0) then return true, true end
        local first = (i - 1) % per == 0 or (list[i - 1] and list[i - 1].separator) and true or false
        local last = i % per == 0 or i == #list or item.separator and true or false
        return first, last
    end

    local Row = Widget:extend{ width = 0, height = 0 }
    function Row:getSize() return Geom:new{ w = self.width, h = self.height } end
    function Row:paintTo(bb, x, y)
        local w, h = self.width, self.height
        bb:paintRect(x + margin, y, w - 2 * margin, h, Color8(0xFF))
        local top, bottom = position(self.owner)
        if top or bottom then corners(bb, x + margin, y, w - 2 * margin, h, top, bottom) end
        local ts = self.text:getSize()
        self.text:paintTo(bb, x + margin + pad, y + floor((h - ts.h) / 2))
        if self.detail then
            -- Valor elegido, en gris, pegado a la flecha (como "Automático >").
            local ds = self.detail:getSize()
            local as = self.acc and self.acc:getSize().w or 0
            self.detail:paintTo(bb, x + w - margin - pad - as - gap_d - ds.w, y + floor((h - ds.h) / 2))
        end
        -- Línea fina entre filas del mismo grupo: empieza donde el texto y
        -- termina con el mismo margen en el otro lado (no llega a los bordes
        -- de la tarjeta); la última fila del grupo no la lleva.
        if not bottom then
            bb:paintRect(x + margin + pad, y + h - px(1), w - 2 * margin - 2 * pad, max(1, px(1)), Color8(LINE))
        end
        if self.acc then
            local as = self.acc:getSize()
            self.acc:paintTo(bb, x + w - margin - pad - as.w, y + floor((h - as.h) / 2))
        end
    end
    function Row:free()
        if self.detail and self.detail.free then self.detail:free() end
        if self.text and self.text.free then self.text:free() end
    end

    local function hide_underline(self)
        local u = self._underline_container
        if u then u.color = Color8(BG) end
    end

    local function dress(self)
        local item = self.item
        if item.font_func then return end    -- cada fuente en su propio tipo: no se toca
        local enabled = item.enabled
        if item.enabled_func then enabled = item.enabled_func() end
        enabled = enabled ~= false
        local acc
        if item.checked_func then
            local checked = item.checked_func()
            if item.radio then
                if checked then acc = tick(enabled) end
            else
                acc = switch(checked and true or false, enabled)
            end
        elseif item.sub_item_table ~= nil or item.sub_item_table_func then
            acc = chevron()
        end
        local w, h = self.dimen.w, self.dimen.h
        local acc_w = acc and (acc:getSize().w + px(10)) or 0
        local str = item.text_func and item.text_func() or item.text or ""
        -- "Filtrar por estado: todo" -> título + valor a la derecha, sin ":".
        local detail_str
        if acc and (item.sub_item_table ~= nil or item.sub_item_table_func) and not item.checked_func then
            local t, d = str:match("^(.-):%s+(.+)$")
            if t and t ~= "" and d and d ~= "" then
                str = t
                detail_str = d:gsub("^%l", string.upper)
            end
        end
        local avail = max(1, w - 2 * margin - 2 * pad - acc_w)
        local detail
        if detail_str then
            detail = TextWidget:new{
                text = detail_str, face = row_face(self.face),
                max_width = floor(avail * 0.5),
                fgcolor = Color8(enabled and 0x33 or 0x99),
            }
            avail = max(1, avail - detail:getSize().w - gap_d)
        end
        local text = TextWidget:new{
            text = str, face = row_face(self.face),
            max_width = avail,
            fgcolor = Color8(enabled and 0x00 or 0x88),
        }
        self.text_truncated = text:isTruncated()
        local old = self.item_frame[1]
        self.item_frame[1] = Row:new{ width = w, height = h, owner = self, text = text, acc = acc, detail = detail }
        self._sios_dressed = true
        hide_underline(self)
        if old and old.free then pcall(old.free, old) end
        if acc then
            -- Zona de la casilla: tocarla equivale a tocar la marca de KOReader.
            self._sios_acc = w - margin - pad - acc:getSize().w - px(16)
        end
    end

    -- Alto de la fila: Regular de iOS (52 pt) escalado. Se fija en la clase
    -- (KOReader lo lee de ahí) y de nuevo en cada menú por si lo reasigna.
    TouchMenu.item_height = ROW_H

    local orig_init = Item.init
    function Item:init(...)
        local res = orig_init(self, ...)
        local ok, err = pcall(dress, self)
        if not ok then logger.warn("ink: fila del menú:", err) end
        return res
    end

    -- KOReader subraya cada fila con una línea blanca de ancho completo (negra
    -- al enfocar): sobre el fondo gris asomaba en los márgenes entre tarjetas.
    -- Se mantiene siempre del color del fondo.
    local orig_focus, orig_unfocus = Item.onFocus, Item.onUnfocus
    function Item:onFocus(...)
        local r = orig_focus and orig_focus(self, ...)
        if self._sios_dressed then hide_underline(self) end
        return r
    end
    function Item:onUnfocus(...)
        local r = orig_unfocus and orig_unfocus(self, ...)
        if self._sios_dressed then hide_underline(self) end
        return r
    end

    local orig_tap = Item.onTapSelect
    local orig_hold = Item.onHoldSelect
    local quiet = c.theme.menu_tap ~= "original"   -- sin el destello negro de KOReader

    local function is_enabled(item)
        local e = item.enabled
        if item.enabled_func then e = item.enabled_func() end
        return e ~= false
    end

    function Item:onTapSelect(arg, ges)
        local on_check = false
        if self._sios_acc and ges and ges.pos and ges.pos.x then
            local lx = ges.pos.x - (self.dimen and self.dimen.x or 0)
            -- Dentro de la casilla: x = 0 (KOReader lo toma como marca);
            -- fuera: nunca cuenta como marca.
            on_check = lx >= self._sios_acc
            ges = { pos = { x = on_check and 0 or (self.dimen.w + 1), y = ges.pos.y }, ges = ges.ges }
        elseif ges and ges.pos and ges.pos.x then
            ges = { pos = { x = self.dimen.w + 1, y = ges.pos.y }, ges = ges.ges }
        end
        if quiet and self._sios_dressed then
            -- KOReader invierte la fila en negro antes de actuar; aquí se
            -- ejecuta la acción directamente.
            if not is_enabled(self.item) then return true end
            if not (self.item_frame and self.item_frame.dimen) then return true end
            self.menu:onMenuSelect(self.item, on_check)
            return true
        end
        return orig_tap(self, arg, ges)
    end

    function Item:onHoldSelect(arg, ges)
        if quiet and self._sios_dressed and orig_hold then
            local item = self.item
            if not is_enabled(item) then
                local help = item.help_text_func and item.help_text_func(self) or item.help_text
                if help then return orig_hold(self, arg, ges) end
                return true
            end
            if not (self.item_frame and self.item_frame.dimen) then return true end
            self.menu:onMenuHold(item, self.text_truncated)
            return true
        end
        return orig_hold(self, arg, ges)
    end

    -- Fondo gris, huecos entre tarjetas y filas por página recalculadas.
    local orig_menu_init = TouchMenu.init
    TouchMenu.init = function(self, ...)
        self.item_height = ROW_H            -- fila Regular de iOS (52 pt) escalada
        -- Los iconos de KOReader se aplanan contra blanco al crearlos: sobre el
        -- fondo gris quedaban con un recuadro blanco. Mientras se crea el menú
        -- se conserva su transparencia y se mezclan con el fondo al pintar.
        local had_alpha
        if IconWidget then had_alpha = rawget(IconWidget, "alpha"); IconWidget.alpha = true end
        local res = { pcall(orig_menu_init, self, ...) }
        if IconWidget then IconWidget.alpha = had_alpha end
        if not res[1] then error(res[2], 0) end
        table.remove(res, 1)
        -- Sin hora ni batería en el pie del menú: iNK ya las muestra a su manera.
        pcall(function()
            local tb = self.time_info
            if tb then
                tb.setText = function() end
                tb.callback = function() end
                tb.hold_callback = function() end
                if tb.text ~= "" then tb.text = "" end
            end
        end)
        local ok, err = pcall(function()
            if self.menu_frame then self.menu_frame.background = Color8(BG) end
            -- ImageWidget lee `alpha` al PINTAR: si el bitmap conserva su
            -- transparencia y alpha vuelve a ser false, salen cuadros negros y
            -- luego blancos. Se fija en cada instancia, de forma permanente.
            local function keep_alpha(w)
                if type(w) == "table" then w.alpha = true end
            end
            for _, ib in ipairs(self.bar and self.bar.icon_widgets or {}) do keep_alpha(ib.image) end
            local up0 = self.footer and self.footer[1] and self.footer[1][1]
            if up0 then keep_alpha(up0.image) end
            for _, b in ipairs({ self.time_info, self.page_info_left_chev, self.page_info_right_chev }) do
                if b and b.icon then keep_alpha(b.label_widget) end
            end
            -- Botones de la hora/batería y de página: su marco también era blanco.
            if quiet then
                -- Sin el destello negro al tocar pestañas, flecha de subir y páginas.
                local btns = {}
                for _, ib in ipairs(self.bar and self.bar.icon_widgets or {}) do btns[#btns + 1] = ib end
                local up = self.footer and self.footer[1] and self.footer[1][1]
                if up then btns[#btns + 1] = up end
                for _, ib in ipairs(btns) do ib.allow_flash = false end
                for _, b in ipairs({ self.time_info, self.page_info_left_chev, self.page_info_right_chev }) do
                    function b:onTapSelectButton()
                        if self.enabled ~= false and self.callback then self.callback() end
                        return true
                    end
                end
            end
            for _, b in ipairs({ self.time_info, self.page_info_left_chev, self.page_info_right_chev }) do
                -- KOReader rehace el botón de la hora cada vez que cambia el
                -- texto: el color va en el botón, no solo en el marco actual.
                if b then b.background = Color8(BG); b.radius = 0 end
                local fr = b and b.frame
                if fr then
                    fr.background = Color8(BG)
                    if fr.orig_background then fr.orig_background = Color8(BG) end
                end
            end
            self.split_line = VerticalSpan:new{ width = gap }
            -- Dentro de un grupo las filas se tocan: la línea la pone cada fila.
            self.split_span = VerticalSpan:new{ width = 0 }
            local screen_h = self.screen_size.h
            local menu_h = self.height and min(self.height, screen_h) or screen_h
            -- La barra de pestañas con nombre es más alta cuando se amplía su aire:
            -- las filas que caben bajan lo mismo, todo en bloque.
            local extra = 0
            local okp, Pest = pcall(require, "ink/pestanas")
            if okp and Pest and Pest.labelsFor and c.theme and c.theme.tab_space
                and Pest.labelsFor(self.tab_item_table) then
                extra = 2 * math.floor(self.bar:getSize().h * Pest.space(c.theme.tab_space).pad)
            end
            local items_h = menu_h - self.bar:getSize().h - extra
                - self.footer_top_margin:getSize().h - self.footer:getSize().h
            self.max_per_page = max(1, floor(items_h / (self.item_height + gap)))
        end)
        if not ok then logger.warn("ink: menú superior:", err) end
        return unpack(res)
    end
end

return M
