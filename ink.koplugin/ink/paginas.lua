-- Paginación de los menús como el "Page control" de iOS: una píldora gris con
-- un punto por página; el de la página actual va en negro y los demás en gris.
-- Tocar a la izquierda / derecha del punto actual pasa a la página anterior /
-- siguiente (mantener pulsado: primera / última). Se reemplaza solo el
-- dibujo del pie: las páginas siguen siendo las de KOReader (onGotoPage).

local logger = require("logger")

local M = {}

local floor, max, min = math.floor, math.max, math.min

local MAX_DOTS = 9

-- Primera página de una ventana de `MAX_DOTS` puntos que contiene `page`.
function M.windowStart(page, total)
    if total <= MAX_DOTS then return 1 end
    return max(1, min(page - floor(MAX_DOTS / 2), total - MAX_DOTS + 1))
end

-- Sentido de un toque en `dx` (relativo al borde izquierdo de la píldora)
-- respecto al centro `center` del punto actual: -1 anterior, 1 siguiente.
function M.direction(dx, center)
    return dx < center and -1 or 1
end

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "updateItems", "function", "TouchMenu")
    expect(TouchMenu, "onGotoPage", "function", "TouchMenu")

    local Color8 = c.Blitbuffer.Color8
    local gray = c.theme.gray
    local Shapes = c.require("ink/shapes")

    local function try(name)
        local ok, m = pcall(c.require, name)
        if ok and m then return m end
    end
    local InputContainer = try("ui/widget/container/inputcontainer")
    local GestureRange = try("ui/gesturerange")
    local Geom = try("ui/geometry")
    if not (InputContainer and GestureRange and Geom) then
        error("faltan widgets para la paginación", 0)
    end

    local TRACK = 0xDD
    local CURRENT, OTHER = 0x00, 0x99

    local cache = {}
    local function rects(w, h, fill, paper)
        local key = w .. "x" .. h .. ":" .. fill .. ":" .. paper
        if not cache[key] then
            cache[key] = Shapes.roundRect(w, h, floor(h / 2), fill, fill, 0, paper)
        end
        return cache[key]
    end

    local PageDots = InputContainer:extend{ name = "sios_page_dots" }

    function PageDots:init()
        local n = min(self.total, MAX_DOTS)
        self.n = n
        self.first = M.windowStart(self.page, self.total)
        self.current = self.page - self.first + 1
        local d = self.dot
        self.gap, self.pad_x, self.pad_y = d, floor(d * 1.5), d
        self.dimen = Geom:new{
            w = 2 * self.pad_x + n * d + (n - 1) * self.gap,
            h = d + 2 * self.pad_y,
        }
        -- Zona de toque más generosa que la píldora.
        local function area()
            local m = self.dot * 3
            return Geom:new{ x = (self.dimen.x or 0) - m, y = (self.dimen.y or 0) - m,
                             w = self.dimen.w + 2 * m, h = self.dimen.h + 2 * m }
        end
        self.ges_events = {
            TapPage = { GestureRange:new{ ges = "tap", range = area } },
            HoldPage = { GestureRange:new{ ges = "hold", range = area } },
        }
    end

    function PageDots:getSize() return self.dimen end

    function PageDots:centerOfCurrent()
        return self.pad_x + (self.current - 1) * (self.dot + self.gap) + self.dot / 2
    end

    function PageDots:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local w, h, d = self.dimen.w, self.dimen.h, self.dot
        for _, r in ipairs(rects(w, h, TRACK, self.paper)) do
            bb:paintRect(x + r.x, y + r.y, r.w, r.h, Color8(r.gray))
        end
        for i = 1, self.n do
            local fill = i == self.current and CURRENT or OTHER
            local dx = x + self.pad_x + (i - 1) * (d + self.gap)
            for _, r in ipairs(rects(d, d, fill, TRACK)) do
                bb:paintRect(dx + r.x, y + self.pad_y + r.y, r.w, r.h, Color8(r.gray))
            end
        end
    end

    local function side(self, ges)
        local dx = (ges and ges.pos and ges.pos.x or 0) - (self.dimen.x or 0)
        return M.direction(dx, self:centerOfCurrent())
    end

    function PageDots:onTapPage(_, ges)
        local menu = self.menu
        if not menu then return true end
        if side(self, ges) < 0 then menu:onPrevPage() else menu:onNextPage() end
        return true
    end

    function PageDots:onHoldPage(_, ges)
        local menu = self.menu
        if not menu then return true end
        if side(self, ges) < 0 then menu:onFirstPage() else menu:onLastPage() end
        return true
    end

    function PageDots:free() end

    local function clear(group)
        for i = #group, 1, -1 do table.remove(group, i) end
        if group.resetLayout then group:resetLayout() end
    end

    local orig_update = TouchMenu.updateItems
    TouchMenu.updateItems = function(self, ...)
        local res = { orig_update(self, ...) }
        local ok, err = pcall(function()
            local group = self.page_info
            if not (group and self.footer) then return end
            clear(group)
            self._sios_page_dots = nil
            if (self.page_num or 1) <= 1 then return end
            local fh = self.footer:getSize().h
            local dot = max(8, floor(fh * 0.15))
            require("ink/guard").widget(PageDots, "puntos")
            local bar = PageDots:new{
                menu = self, page = self.page, total = self.page_num,
                dot = dot, paper = gray.fill,
            }
            table.insert(group, bar)
            self._sios_page_dots = bar
        end)
        if not ok then logger.warn("ink: paginación:", err) end
        return unpack(res)
    end
end

return M
