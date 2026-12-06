-- Las piezas que casi todas las ventanas de KOReader comparten (botones, campo
-- de texto y barra de título) con la forma de iOS. Solo cambia el pintado: los
-- textos, las acciones y las zonas táctiles siguen siendo las de KOReader.

local M = {}

function M.install(c, expect)
    local ButtonTable = c.require("ui/widget/buttontable")
    local Button = c.require("ui/widget/button")
    local InputText = c.require("ui/widget/inputtext")
    local TitleBar = c.require("ui/widget/titlebar")
    expect(ButtonTable, "init", "function", "ButtonTable")
    expect(Button, "init", "function", "Button")
    expect(Button, "enable", "function", "Button")
    expect(Button, "disable", "function", "Button")
    expect(InputText, "initTextBox", "function", "InputText")
    expect(InputText, "focus", "function", "InputText")
    expect(InputText, "unfocus", "function", "InputText")
    expect(TitleBar, "init", "function", "TitleBar")
    expect(TitleBar, "paintTo", "function", "TitleBar")

    local BB = c.Blitbuffer
    local function px(v) return c.Screen:scaleBySize(v) end
    -- Puntos de Apple: la pantalla entera mide 632 (como en el resto de iNK).
    local function pt(v) return math.floor(v * math.min(c.Screen:getWidth(), c.Screen:getHeight()) / 632 + 0.5) end
    local FILL, EDGE = BB.Color8(0xE4), BB.Color8(0xBB)

    -- Cápsula: gris, o negra con letra blanca para la acción principal.
    local function dress(b)
        local f = b._ink_capsule and b.frame
        if not f then return end
        local primary = b._ink_capsule == "primary" and b.enabled ~= false and not b.icon
        f.radius = math.floor(f:getSize().h / 2)
        if Button.ink_native and b.inkDress then return b:inkDress() end  -- colores: los pone el botón de iNK
        f.background = primary and BB.COLOR_BLACK or FILL
        if b.label_widget and b.text then
            b.label_widget.fgcolor = primary and BB.COLOR_WHITE
                or (b.enabled == false and BB.COLOR_DARK_GRAY or BB.COLOR_BLACK)
        end
    end
    -- En el KOReader de iNK el botón ya se viste solo (Button.ink_native).
    if not Button.ink_native then
        for _, name in ipairs({ "init", "enable", "disable" }) do
            local orig = Button[name]
            Button[name] = function(self, ...)
                local res = orig(self, ...)
                dress(self)
                return res
            end
        end
    end

    -- Las tablas con filas de lista (alineadas a la izquierda o con fondo
    -- propio) quedan como están.
    local function eligible(rows)
        for _, row in ipairs(rows or {}) do
            for _, e in ipairs(row) do
                if e.menu_style or e.align == "left" or e.background then return false end
            end
        end
        return true
    end

    local table_init = ButtonTable.init
    function ButtonTable:init(...)
        -- KOReader vuelve a llamar a init para angostar la tabla.
        if self._ink_busy or not eligible(self.buttons) then return table_init(self, ...) end
        local gap, inset = px(8), px(8)
        local screen = math.min(c.Screen:getWidth(), c.Screen:getHeight())
        local full = self.width or math.floor(screen * 0.9)
        self.width, self.sep_width, self._ink_busy = full - 2 * inset, gap, true
        -- Botones de 48 pt (Apple), solo en tablas cortas para no desbordar.
        local tall = {}
        if #self.buttons <= 4 then
            for _, row in ipairs(self.buttons) do
                for _, e in ipairs(row) do
                    if not e.height and not e.icon then e.height, tall[#tall + 1] = pt(48), e end
                end
            end
        end
        local ok, err = pcall(table_init, self, ...)
        for _, e in ipairs(tall) do e.height = nil end
        self._ink_busy = nil
        if not ok then error(err, 0) end
        full = self.width + 2 * inset
        self.width = full
        -- Sin líneas: quedan como aire entre las cápsulas.
        for _, item in ipairs(self.container) do
            if item.background and item.dimen then
                item.background, item.dimen.w, item.dimen.h = BB.COLOR_WHITE, full, px(1)
            else
                for _, child in ipairs(item) do
                    if child.background and child.dimen and not child.frame then child.background = BB.COLOR_WHITE end
                end
            end
        end
        for i, row in ipairs(self.buttons_layout or {}) do
            for j, button in ipairs(row) do
                local e = self.buttons[i] and self.buttons[i][j]
                local ok_text = self.show_parent and self.show_parent.ok_text
                button._ink_capsule = (e and (e.is_enter_default or (ok_text and e.text == ok_text))) and "primary" or "gray"
                dress(button)
            end
        end
        -- Aire al final: se agranda el último espacio, sin agregar piezas (KOReader
        -- cuenta cuatro por fila para desplazar las listas largas).
        local last = self.container[#self.container]
        if last and last.width and not last.background then last.width = last.width + inset end
        self.container:resetLayout()
    end

    -- Campo de texto relleno y sin borde; el de búsqueda, en cápsula y con lupa.
    local TextBoxWidget = c.require("ui/widget/textboxwidget")
    local InputDialog = c.require("ui/widget/inputdialog")
    local _ = c.require("gettext")
    expect(TextBoxWidget, "init", "function", "TextBoxWidget")
    expect(InputDialog, "init", "function", "InputDialog")
    local filling = false
    local text_init = TextBoxWidget.init
    function TextBoxWidget:init(...)
        if filling then self.bgcolor = FILL end
        return text_init(self, ...)
    end

    local function isSearch(dialog)
        if dialog.title == _("Calibre metadata search") then return true end
        for i = 1, #(dialog.buttons or {}) do
            for j = 1, #dialog.buttons[i] do
                local e = dialog.buttons[i][j]
                if e.is_enter_default and e.text == _("Search") then return true end
            end
        end
        return false
    end
    local dialog_init = InputDialog.init
    function InputDialog:init(...)
        self._ink_search = isSearch(self)
        if self._ink_search and (self.input_hint == nil or self.input_hint == "") then self.input_hint = "Buscar" end
        return dialog_init(self, ...)
    end

    local function lens(bb, x, y, d)
        local Lienzo = require("ink/lienzo").new(BB)
        local k = d / 24
        Lienzo.arc(bb, x + 11 * k, y + 11 * k, 7 * k, 2.5 * k, 0, 360, 0x66)
        Lienzo.stroke(bb, { { x + 16 * k, y + 16 * k }, { x + 21 * k, y + 21 * k } }, 2.5 * k, 0x66)
    end
    local function searching(self) return self.parent and self.parent._ink_search end
    local function room() return pt(30) end

    local function field(self)
        local f = self._frame_textwidget
        if not f then return end
        f.background, f.color = FILL, FILL
        if c.theme.radius == 0 then return end
        f.radius = pt(14)
        if not searching(self) or f._ink_lens then return end
        f._ink_lens = true
        f.padding_left = (f.padding or 0) + room()
        f._size = nil
        self.dimen = self._frame:getSize()
        f.radius = math.floor(f:getSize().h / 2)
        local paint = f.paintTo
        f.paintTo = function(frame, bb, x, y)
            paint(frame, bb, x, y)
            local d = pt(22)
            lens(bb, x + pt(10), y + math.floor((frame:getSize().h - d) / 2), d)
        end
    end

    local build = InputText.initTextBox
    function InputText:initTextBox(...)
        -- La lupa ocupa parte del ancho: el texto se angosta lo mismo, una vez.
        if searching(self) and self.width and not self._ink_narrowed and c.theme.radius > 0 then
            self.width, self._ink_narrowed = self.width - room(), true
        end
        filling = true
        local ok, res = pcall(build, self, ...)
        filling = false
        if not ok then error(res, 0) end
        field(self)
        return res
    end
    for _, name in ipairs({ "focus", "unfocus" }) do
        local orig = InputText[name]
        InputText[name] = function(self, ...)
            local res = orig(self, ...)
            field(self)
            return res
        end
    end
    -- Al tocar el texto para mover el cursor se descuenta el sitio de la lupa.
    if InputText.onTapTextBox then
        local tap = InputText.onTapTextBox
        function InputText:onTapTextBox(arg, ges, ...)
            if searching(self) and ges and ges.pos then
                local pos = ges.pos
                ges = setmetatable({ pos = setmetatable({ x = pos.x - room() }, { __index = pos }) }, { __index = ges })
            end
            return tap(self, arg, ges, ...)
        end
    end

    -- Pregunta: más aire alrededor, por las esquinas grandes.
    local ConfirmBox = c.require("ui/widget/confirmbox")
    if c.theme.radius > 0 then ConfirmBox.padding = px(16) end

    -- Teclado: teclas redondeadas sobre gris, las de función más oscuras y la
    -- de intro en negro. Las teclas y lo que hacen siguen siendo los de KOReader.
    pcall(function()
    local VirtualKeyboard = c.require("ui/widget/virtualkeyboard")
    expect(VirtualKeyboard, "addKeys", "function", "VirtualKeyboard")
    local function functional(kb, key)
        local l = key.label
        return key.icon ~= nil or l == "\238\157\173" or l == "←" or l == "→" or l == "↑" or l == "↓"
            or (kb.shiftmode_keys or {})[l] ~= nil or (kb.shiftmode_keys or {})[key.key or false] ~= nil
            or (kb.symbolmode_keys or {})[l] ~= nil or (kb.utf8mode_keys or {})[l] ~= nil
            or (kb.umlautmode_keys or {})[l] ~= nil
    end
    -- La letra de una tecla está en el fondo de sus contenedores.
    local function whiten(widget, depth)
        if not widget or depth > 4 then return end
        if widget.text and widget.face then widget.fgcolor = BB.COLOR_WHITE return end
        for _, child in ipairs(widget) do whiten(child, depth + 1) end
    end
    local add_keys = VirtualKeyboard.addKeys
    function VirtualKeyboard:addKeys(...)
        local res = add_keys(self, ...)
        if c.theme.radius == 0 then return res end
        local panel = self[1] and self[1][1]
        if panel then panel.background, panel.color = BB.Color8(0xDD), BB.Color8(0x99) end
        for _, row in ipairs(self.layout or {}) do
            for _, key in ipairs(row) do
                local f = key[1]
                if f then
                    local active = f.background ~= BB.COLOR_WHITE
                    f.radius = pt(9)
                    if key.key == "\n" then
                        f.background = BB.COLOR_BLACK
                        whiten(f, 0)
                    elseif functional(self, key) and not active then
                        f.background = BB.Color8(0xBB)
                    else
                        f.background = BB.COLOR_WHITE
                    end
                end
            end
        end
        return res
    end
    end)

    -- Barra de título: sin la raya de abajo y con los iconos en un círculo.
    local bar_init = TitleBar.init
    function TitleBar:init(...)
        if self.with_bottom_line then self.bottom_line_color = BB.COLOR_WHITE end
        -- En una ventana (más angosta que la pantalla), el título se aparta de la esquina.
        if self.width and self.width < c.Screen:getWidth() and c.theme.radius > 0 then
            self.title_h_padding, self.title_top_padding = px(14), px(10)
        end
        return bar_init(self, ...)
    end
    local bar_paint = TitleBar.paintTo
    function TitleBar:paintTo(bb, x, y)
        bar_paint(self, bb, x, y)
        for _, name in ipairs({ "left_button", "right_button" }) do
            local button = self[name]
            local image = button and button.image
            local d = image and image.dimen
            if d and d.x and d.w and d.w > 0 then
                local size = math.floor(math.max(d.w, d.h) * 1.4)
                bb:paintBorder(d.x - math.floor((size - d.w) / 2), d.y - math.floor((size - d.h) / 2),
                    size, size, math.max(1, px(1)), EDGE, math.floor(size / 2))
            end
        end
    end
end

return M
