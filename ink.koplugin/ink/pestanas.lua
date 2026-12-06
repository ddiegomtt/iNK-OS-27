-- Barra de pestañas de arriba del menú como la Tab Bar de iOS: una píldora
-- gris con el icono de cada pestaña y su nombre pequeño debajo; la activa va
-- en una píldora clara y con el nombre en negrita. Mismos iconos de KOReader; las pestañas y su orden son las de KOReader
-- (switchMenuTab). Si alguna pestaña no tiene nombre conocido o los nombres no
-- caben con una letra legible, se deja la barra de iconos original.

local logger = require("logger")
local Glass = require("ink/glass")

local M = {}

local floor, max, min = math.floor, math.max, math.min

local LABELS = {   -- una palabra por pestaña (biblioteca y lector)
    ["appbar.filebrowser"] = "Archivos",
    ["appbar.navigation"] = "Índice",
    ["appbar.typeset"] = "Texto",
    ["appbar.settings"] = "Ajustes",
    ["appbar.tools"] = "Útiles",
    ["appbar.search"] = "Buscar",
    ["appbar.menu"] = "Menú",
}
M.LABELS = LABELS

-- Iconos propios (Icons8) en lugar de los de KOReader; los que faltan usan el de KOReader.
local FILES = {
    ["appbar.filebrowser"] = "ios_archivos.png",
    ["appbar.tools"] = "ios_herramientas.png",
    ["appbar.settings"] = "ios_dispositivo.png",
    ["appbar.search"] = "ios_buscar.svg",
}
M.FILES = FILES

-- Tamaño de letra (px) para que `longest` caracteres quepan en una celda de
-- ancho `cell_w` en una píldora de alto `pill_h`.
function M.fontSize(pill_h, cell_w, longest)
    return min(floor(pill_h * 0.23), floor(cell_w * 0.94 / (max(1, longest) * 0.55)))
end

-- Ancho de cada celda: el de una barra de 6 pestañas, para que con menos la
-- píldora no se ensanche sino que quede centrada.
M.REF_TABS = 6
-- Espacio alrededor de la píldora: alto de la píldora respecto a la barra y
-- margen lateral respecto al ancho.
-- `pad` es aire extra arriba y abajo (fracción del alto de la barra): la
-- píldora conserva su tamaño y es la barra la que crece.
M.SPACE = {
    tight  = { pad = 0 },
    normal = { pad = 0.14 },
    wide   = { pad = 0.28 },
}
function M.space(key) return M.SPACE[key] or M.SPACE.normal end

function M.cellWidth(width, n, key)
    local margin = floor(width * 0.03)
    return floor((width - 2 * margin) / max(n, M.REF_TABS))
end

-- Etiquetas de las pestañas visibles y sus índices reales, o nil si alguna no
-- tiene nombre. El panel de ajustes rápidos no aparece: se vuelve a él
-- bajando la barra de nuevo.
function M.labelsFor(tabs)
    local out, idx = {}, {}
    for i, t in ipairs(tabs or {}) do
        do
            local l = t.icon and LABELS[t.icon]
            if not l then return nil end
            out[#out + 1] = l
            idx[#idx + 1] = i
        end
    end
    if #out == 0 then return nil end
    return out, idx
end

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "updateItems", "function", "TouchMenu")
    expect(TouchMenu, "switchMenuTab", "function", "TouchMenu")

    local Color8 = c.Blitbuffer.Color8
    local Screen = c.Screen
    local Shapes = c.require("ink/shapes")
    local function try(name)
        local ok, m = pcall(c.require, name)
        if ok and m then return m end
    end
    local InputContainer = try("ui/widget/container/inputcontainer")
    local GestureRange = try("ui/gesturerange")
    local Geom = try("ui/geometry")
    local TextWidget = try("ui/widget/textwidget")
    local Font = try("ui/font")
    local IconWidget = try("ui/widget/iconwidget")
    if not (InputContainer and GestureRange and Geom and TextWidget) then
        error("faltan widgets para la barra de pestañas", 0)
    end
    local PXSCALE = (Screen and Screen.scaleBySize and Screen:scaleBySize(100) or 100) / 100

    local TRACK, SELECTED = 0xEE, 0xBB   -- vidrio claro; activa: más oscura
    local INK, DIM = 0x00, 0x22
    local MIN_FONT = 9

    local function face(px)
        if Font and Font.getFace then
            local ok, f = pcall(Font.getFace, Font, "cfont", max(6, floor(px / PXSCALE + 0.5)))
            if ok and f then return f end
        end
    end

    local cache = {}
    local function pill(w, h, fill, paper)
        local key = w .. "x" .. h .. ":" .. fill .. ":" .. paper
        if not cache[key] then
            cache[key] = Shapes.roundRect(w, h, floor(h / 2), fill, fill, 0, paper)
        end
        return cache[key]
    end

    local TabPill = InputContainer:extend{ name = "sios_tab_pill" }

    function TabPill:init()
        local n = #self.labels
        self.dimen = Geom:new{ w = self.width, h = self.height }
        self.pill_h = floor(self.bar_h * 0.92)
        self.cell_w = M.cellWidth(self.width, n, self.space)
        self.pill_w = self.cell_w * n
        self.pill_x = floor((self.width - self.pill_w) / 2)   -- centrada
        self.ges_events = {
            TapTab = { GestureRange:new{ ges = "tap", range = function() return self.dimen end } },
        }
        local f = face(self.font_px)
        self.icon_px = floor(self.pill_h * 0.46)
        self.texts, self.icons = {}, {}
        for i, label in ipairs(self.labels) do
            local cur = i == self.current
            self.texts[i] = TextWidget:new{ text = label, face = f, bold = cur,
                fgcolor = Color8(cur and INK or DIM), max_width = self.cell_w - 4 }
            local name = self.icon_names and self.icon_names[i]
            if name and IconWidget and IconWidget.new then
                local file = FILES[name] and ((c.status_icon_dir or "") .. FILES[name])
                local ok, w = pcall(IconWidget.new, IconWidget, { icon = (not file) and name or nil,
                    file = file, width = self.icon_px, height = self.icon_px, alpha = true })
                if ok then self.icons[i] = w end
            end
        end
    end

    function TabPill:getSize() return self.dimen end

    function TabPill:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local ph, cw = self.pill_h, self.cell_w
        local px, py = x + self.pill_x, y + floor((self.height - ph) / 2)
        local u = max(1, floor(ph / 55))
        local lit = Color8
        -- Cápsula de vidrio: filo definido, borde interior oscurecido y brillo.
        for _, r in ipairs(pill(self.pill_w + 2 * u, ph + 2 * u, 0xAA, self.paper)) do
            bb:paintRect(px - u + r.x, py - u + r.y, r.w, r.h, Color8(r.gray))
        end
        for _, r in ipairs(pill(self.pill_w, ph, TRACK, 0xAA)) do
            bb:paintRect(px + r.x, py + r.y, r.w, r.h, Color8(r.gray))
        end
        Glass.piece(bb, px, py, self.pill_w, ph, ph / 2, lit, { tint = 0xFF, alpha = 0.35, u = 2 * u, spec = 1, dark = 22 })
        if self.current then
            local inset = max(2, floor(ph * 0.08))
            local sw, sh = cw - 2 * inset, ph - 2 * inset
            local sx = px + (self.current - 1) * cw + inset
            Glass.piece(bb, sx, py + inset, sw, sh, sh / 2, lit, { tint = SELECTED, alpha = 0.92, u = u, spec = 0.8, dark = 16 })
        end
        for i, t in ipairs(self.texts) do
            local s = t:getSize()
            local icon = self.icons[i]
            -- la línea de texto trae aire arriba: se acerca la etiqueta al icono
            local gap = -floor(s.h * 0.22)
            local total = s.h + (icon and (self.icon_px + gap) or 0)
            local top = py + floor((ph - total) / 2)
            if icon then
                local ix = px + (i - 1) * cw + floor((cw - self.icon_px) / 2)
                icon:paintTo(bb, ix, top)
                top = top + self.icon_px + gap
            end
            t:paintTo(bb, px + (i - 1) * cw + floor((cw - s.w) / 2), top)
        end
    end

    function TabPill:onTapTab(_, ges)
        local menu = self.menu
        if not (menu and ges and ges.pos) then return true end
        local dx = ges.pos.x - (self.dimen.x or 0) - self.pill_x
        local i = max(1, min(#self.labels, floor(dx / self.cell_w) + 1))
        if i ~= self.current then menu:switchMenuTab(self.tab_idx[i]) end
        return true
    end

    function TabPill:free()
        for _, t in ipairs(self.texts or {}) do if t.free then t:free() end end
        for _, w in pairs(self.icons or {}) do if w.free then w:free() end end
    end

    local orig_update = TouchMenu.updateItems
    TouchMenu.updateItems = function(self, ...)
        local res = { orig_update(self, ...) }
        local ok, err = pcall(function()
            local group = self.item_group
            if not (group and self.bar and group[1] == self.bar) then return end
            local labels, tab_idx = M.labelsFor(self.tab_item_table)
            if not labels then return end
            local bar_h = self.bar:getSize().h
            local width = self.bar.width or self.item_width
            local space = c.theme.tab_space
            local pill_h = floor(bar_h * 0.92)
            local extra = floor(bar_h * M.space(space).pad)
            local cell_w = M.cellWidth(width, #labels, space)
            local longest = 0
            for _, l in ipairs(labels) do longest = max(longest, #l) end
            local font_px = M.fontSize(pill_h, cell_w, longest)
            if font_px < MIN_FONT then return end
            require("ink/guard").widget(TabPill, "pestañas")
            group[1] = TabPill:new{
                menu = self, labels = labels, tab_idx = tab_idx,
                current = (function() for k, v in ipairs(tab_idx) do if v == self.cur_tab then return k end end end)(),
                icon_names = (function() local t = {}
                    for k, v in ipairs(tab_idx) do t[k] = self.tab_item_table[v].icon end
                    return t end)(),
                width = width, height = bar_h + 2 * extra, bar_h = bar_h, font_px = font_px, space = space,
                paper = c.theme.gray.fill,
            }
            -- El grupo vertical guarda en caché su alto y la posición de cada
            -- hijo: sin borrarlos, las cajas de abajo no bajan con la barra más alta.
            group._size, group._offsets = nil, nil
            if group.resetLayout then pcall(group.resetLayout, group) end
            if self.layout then self.layout[1] = {} end
        end)
        if not ok then logger.warn("ink: pestañas con nombre:", err) end
        return unpack(res)
    end
end

return M
