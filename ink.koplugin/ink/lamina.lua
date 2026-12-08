-- El menú superior como una lámina de iOS: separada de los lados, pegada
-- arriba, con título grande en cada pestaña y alto fijo (el pie ya no salta
-- al cambiar de pestaña). Solo cambia medidas y dibujo.

local logger = require("logger")

local M = {}

local floor, max, min = math.floor, math.max, math.min

M.SIDE = 0.035     -- margen a cada lado (igual que la hoja de ajustes del lector)
M.HEIGHT = 0.84    -- alto fijo del menú respecto a la pantalla
M.TITLE = 0.085    -- alto del título grande respecto al lado corto

-- Espacio que falta para llegar al alto fijo.
function M.filler(target, current)
    return max(0, target - current)
end

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    expect(TouchMenu, "init", "function", "TouchMenu")
    expect(TouchMenu, "updateItems", "function", "TouchMenu")
    local Screen = c.Screen
    local Color8 = c.Blitbuffer.Color8
    local Widget = c.require("ui/widget/widget")
    local VerticalSpan = c.require("ui/widget/verticalspan")
    local TextWidget = c.require("ui/widget/textwidget")
    local Font = c.require("ui/font")
    local Pest = require("ink/pestanas")
    local PXSCALE = (Screen:scaleBySize(100) or 100) / 100

    local function short() return min(Screen:getWidth(), Screen:getHeight()) end
    local function title_h() return floor(short() * M.TITLE) end

    local Title = Widget:extend{ name = "sios_large_title", width = 0, height = 0 }
    function Title:getSize() return { w = self.width, h = self.height } end
    function Title:paintTo(bb, x, y)
        local t = TextWidget:new{ text = self.text, bold = true, fgcolor = Color8(0x00),
            face = Font:getFace("cfont", floor(self.height * 0.54 / PXSCALE + 0.5)),
            max_width = floor(self.width * 0.9) }
        local s = t:getSize()
        t:paintTo(bb, x + Screen:scaleBySize(26), y + floor((self.height - s.h) / 2))
        if t.free then t:free() end
    end

    local function target(menu)
        local h = floor(menu.screen_size.h * M.HEIGHT)
        return menu.height and min(menu.height, h) or h
    end

    local orig_init = TouchMenu.init
    TouchMenu.init = function(self, ...)
        if self.width and not self._sios_narrow then
            self._sios_narrow = true
            self.width = self.width - 2 * floor(self.width * M.SIDE)
        end
        local res = { orig_init(self, ...) }
        local ok, err = pcall(function()
            local extra = 0
            if Pest.labelsFor(self.tab_item_table) and c.theme.tab_space then
                extra = 2 * floor(self.bar:getSize().h * Pest.space(c.theme.tab_space).pad)
            end
            local free = target(self) - self.bar:getSize().h - extra - title_h()
                - self.footer_top_margin:getSize().h - self.footer:getSize().h
            local row = self.item_height + Screen:scaleBySize(8)
            local prev_max = self.max_per_page
            self.max_per_page = max(1, min(self.max_per_page or 99, floor(free / row)))
            -- Solo rehace la página 1 si cambió realmente max_per_page.
            if self.item_table and self.max_per_page ~= prev_max then self:updateItems(1) end
        end)
        if not ok then logger.warn("ink: lámina del menú:", err) end
        return unpack(res)
    end

    local orig_update = TouchMenu.updateItems
    TouchMenu.updateItems = function(self, ...)
        local res = { orig_update(self, ...) }
        local ok, err = pcall(function()
            local group = self.item_group
            if not (group and self.footer and self.screen_size) then return end
            -- KOReader centra el menú dos veces: por fuera según `dimen` y por
            -- dentro según la pantalla. Con la lámina más angosta ambos se
            -- sumaban y quedaba corrida a la derecha (y cortada). `dimen` va de
            -- lado a lado; el ancho visible lo sigue dando `self.width`.
            if self._sios_narrow and self.dimen then
                self.dimen.w = self.screen_size.w
            end
            local function reset()
                group._size, group._offsets = nil, nil
                if group.resetLayout then pcall(group.resetLayout, group) end
            end
            local at_root = not (self.item_table_stack and #self.item_table_stack > 0)
            local tab = self.tab_item_table and self.tab_item_table[self.cur_tab]
            local text = tab and Pest.LABELS[tab.icon]
            if at_root and text then
                table.insert(group, 2, Title:new{ text = text, width = self.item_width, height = title_h() })
            end
            reset()
            for i = #group, 1, -1 do
                if group[i] == self.footer_top_margin then
                    local fill = M.filler(target(self), group:getSize().h)
                    if fill > 0 then
                        table.insert(group, i, VerticalSpan:new{ width = fill })
                        reset()
                    end
                    break
                end
            end
            self.dimen.h = group:getSize().h + (self.bordersize or 0) * 2 + (self.padding or 0)
        end)
        if not ok then logger.warn("ink: título y alto del menú:", err) end
        return unpack(res)
    end
end

return M
