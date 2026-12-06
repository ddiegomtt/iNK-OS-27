-- Esquinas y sombra del menú superior de KOReader (TouchMenu).
-- Solo cambia el pintado: gestos, zonas táctiles y acciones son las de KOReader.

local logger = require("logger")

local M = {}

local function pack(...) return { n = select("#", ...), ... } end

function M.topMenu(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "init", "function", "TouchMenu")
    local r = c.Screen:scaleBySize(c.theme.menu_radius or 0)
    -- Radio del diseño: 253 u, con 1 u = ancho de pantalla / 2676 (101 px en 1072).
    if c.theme.menu_radius_u then
        r = math.floor(c.theme.menu_radius_u * c.Screen:getWidth() / 2676 + 0.5)
    end
    local edge = c.theme.menu_edge or "line"
    if r <= 0 and edge == "line" then return end
    -- Sombra bajo el menú: franjas de gris que se aclaran hacia abajo, algo más
    -- angostas que el menú para seguir sus esquinas. Son opacas (no oscurecen lo
    -- de abajo) para que repintar el menú no la vaya haciendo más oscura.
    local SHADOW = { 0x99, 0xA8, 0xB8, 0xC8, 0xD4, 0xDF, 0xE8, 0xEE, 0xF4, 0xF9 }
    local Color8 = c.Blitbuffer.Color8
    local function band_h() return math.max(1, c.Screen:scaleBySize(2)) end
    local function shadow_h() return #SHADOW * band_h() end
    local function shadow(bb, x, y, w, h)
        local inset = math.floor(r * 0.45)
        local bh = band_h()
        for k = 1, #SHADOW do
            local ink_in = inset + math.floor((k - 1) * bh * 0.6)
            bb:paintRect(x + ink_in, y + h + (k - 1) * bh, w - 2 * ink_in, bh, Color8(SHADOW[k]))
        end
    end
    local orig_init = TouchMenu.init
    TouchMenu.init = function(self, ...)
        local res = pack(orig_init(self, ...))
        local frame = self.menu_frame
        local ok_f, err_f = pcall(function()
        if frame and not frame._sios_round then
            frame._sios_round = true
            if edge ~= "line" then frame.bordersize = 0 end
            if r > 0 then
                frame.radius = r
                frame.padding_top = (frame.padding_top or 0) + r
            end
            local orig_paint = frame.paintTo
            frame.paintTo = function(f, bb, x, y)
                local top = y - r
                local out = orig_paint(f, bb, x, top)
                if edge == "shadow" then
                    local ok, err = pcall(function()
                        local size = f:getSize()
                        shadow(bb, x, top, size.w, size.h)
                    end)
                    if not ok then logger.warn("ink: sombra del menú:", err) end
                end
                return out
            end
        end
        end)
        if not ok_f then logger.warn("ink: marco del menú:", err_f) end
        return unpack(res, 1, res.n)
    end

    -- La sombra queda fuera del recuadro del menú: se refresca aparte.
    if edge == "shadow" and TouchMenu.updateItems then
        local ok_ui, UIManager = pcall(c.require, "ui/uimanager")
        local ok_geom, Geom = pcall(c.require, "ui/geometry")
        local orig_update = TouchMenu.updateItems
        TouchMenu.updateItems = function(self, ...)
            local res = pack(orig_update(self, ...))
            if ok_ui and ok_geom and self.dimen and UIManager.setDirty then
                pcall(function()
                    UIManager:setDirty(self.show_parent or "all", function()
                        return "ui", Geom:new{ x = self.dimen.x, y = self.dimen.y + self.dimen.h,
                                               w = self.dimen.w, h = shadow_h() }
                    end)
                end)
            end
            return unpack(res, 1, res.n)
        end
    end
end

return M
