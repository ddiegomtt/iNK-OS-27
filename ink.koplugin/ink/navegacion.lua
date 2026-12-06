-- Navegación de los menús de KOReader como en Ajustes de iOS: dentro de un
-- submenú desaparece la barra de iconos de pestañas y en su lugar se muestra
-- "‹ Atrás" + el título; un gesto hacia la derecha vuelve al menú anterior.
-- Solo se toca la vista: la pila de submenús es la de KOReader
-- (item_table_stack / backToUpperMenu).

local logger = require("logger")

local M = {}

local floor, max, min = math.floor, math.max, math.min

local function clean(text)
    text = tostring(text or "")
    -- "Ordenar por: nombre" -> "Ordenar por"
    return (text:gsub(":%s.*$", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "updateItems", "function", "TouchMenu")
    expect(TouchMenu, "backToUpperMenu", "function", "TouchMenu")
    expect(TouchMenu, "onSwipe", "function", "TouchMenu")

    local Color8 = c.Blitbuffer.Color8
    local Screen = c.Screen
    local function px(dp) return Screen:scaleBySize(dp) end
    local PXSCALE = (Screen.scaleBySize and Screen:scaleBySize(100) or 100) / 100

    local function try(name)
        local ok, m = pcall(c.require, name)
        if ok and m then return m end
    end
    local InputContainer = try("ui/widget/container/inputcontainer")
    local GestureRange = try("ui/gesturerange")
    local Geom = try("ui/geometry")
    local TextWidget = try("ui/widget/textwidget")
    local Font = try("ui/font")
    local gettext = try("gettext")

    local FACE
    local function face(size)
        if FACE == nil then
            FACE = false
            if Font and Font.getFace then
                local ok, f = pcall(Font.getFace, Font, "cfont", size / PXSCALE)
                if ok and f then FACE = f end
            end
        end
        return FACE or nil
    end

    local Header
    if InputContainer and GestureRange and Geom and TextWidget then
        Header = InputContainer:extend{ name = "sios_menu_header" }
        function Header:init()
            self.dimen = Geom:new{ w = self.width, h = self.height }
            self.ges_events = {
                TapBack = { GestureRange:new{ ges = "tap", range = function()
                    return Geom:new{ x = self.dimen.x or 0, y = self.dimen.y or 0,
                                     w = floor(self.width * 0.45), h = self.height }
                end } },
            }
            local size = max(14, floor(self.height * 0.38))
            self.back = TextWidget:new{ text = "‹  " .. self.back_text, face = face(size),
                fgcolor = Color8(0x44), max_width = floor(self.width * 0.4) }
            self.title = TextWidget:new{ text = self.title_text, face = face(size),
                bold = true, fgcolor = Color8(0x00), max_width = floor(self.width * 0.5) }
        end
        function Header:paintTo(bb, x, y)
            self.dimen.x, self.dimen.y = x, y
            local pad = px(20)
            local bs, ts = self.back:getSize(), self.title:getSize()
            self.back:paintTo(bb, x + pad, y + floor((self.height - bs.h) / 2))
            -- El título va centrado salvo que choque con el texto de "Atrás".
            local tx = x + floor((self.width - ts.w) / 2)
            tx = max(tx, x + pad + bs.w + px(12))
            self.title:paintTo(bb, tx, y + floor((self.height - ts.h) / 2))
        end
        function Header:getSize() return self.dimen end
        function Header:onTapBack()
            if self.menu then self.menu:backToUpperMenu(true) end
            return true
        end
        function Header:free()
            if self.back and self.back.free then self.back:free() end
            if self.title and self.title.free then self.title:free() end
        end
    end

    local orig_update = TouchMenu.updateItems
    TouchMenu.updateItems = function(self, ...)
        local res = { orig_update(self, ...) }
        local ok, err = pcall(function()
            local stack = self.item_table_stack
            if not (Header and stack and #stack > 0 and self.item_group and self.bar) then return end
            local path = self.path_stack or {}
            local here = path[#path]
            local up = path[#path - 1]
            local _ = gettext or function(s) return s end
            local back = up and clean(up.text) or ""
            if back == "" then back = _("Back") end
            local old = self.item_group[1]
            if old ~= self.bar then return end
            require("ink/guard").widget(Header, "encabezado")
            self.item_group[1] = Header:new{
                menu = self, width = self.bar.width or self.item_width,
                height = self.bar:getSize().h,
                back_text = back, title_text = clean(here and here.text),
            }
            -- Las pestañas no se muestran: que el foco no las busque.
            if self.layout then self.layout[1] = {} end
        end)
        if not ok then logger.warn("ink: encabezado de submenú:", err) end
        return unpack(res)
    end

    -- Gesto hacia la derecha: volver al menú anterior (solo dentro de submenús).
    local orig_swipe = TouchMenu.onSwipe
    TouchMenu.onSwipe = function(self, arg, ges_ev)
        local stack = self.item_table_stack
        if ges_ev and ges_ev.direction == "east" and stack and #stack > 0 then
            self:backToUpperMenu(true)
            return true
        end
        return orig_swipe(self, arg, ges_ev)
    end
end

return M
