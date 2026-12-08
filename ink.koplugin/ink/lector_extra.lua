-- Selección y diccionario, fin del libro, y los enganches a KOReader que
-- hacen que salgan las pantallas de iNK en lugar de las originales. Si algo
-- falla, o con el lector iNK apagado, se usa siempre lo de KOReader.

local UIManager = require("ui/uimanager")
local logger = require("logger")


local floor, min, max, ceil = math.floor, math.min, math.max, math.ceil

return function(L, M)

---------------------------------------------------------------- Selección y diccionario

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }

local function plain(text)
    text = tostring(text or "")
    text = text:gsub("<%s*[bB][rR]%s*/?>", "\n"):gsub("</%s*[pPlLdD]%w*%s*>", "\n"):gsub("<[^>]*>", "")
    text = text:gsub("&(%a+);", ENTITIES):gsub("\r", "")
    return (text:gsub("\n%s*\n+", "\n"):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clearSelection(ui)
    pcall(function() ui.highlight:clear() end)
end

local function clean(text)
    local ok, res = pcall(function() return require("util").cleanupSelectedText(text) end)
    return ok and res or text
end

function L:selectionPill(bb, text)
    local ui = self.ui
    local items = {
        { label = "Copiar", tap = function()
            require("device").input.setClipboardText(clean(text))
            self:close()
        end },
        { label = "Subrayar", tap = function()
            ui.highlight:saveHighlight(true)
            self:close()
        end },
        { label = "Nota", tap = function()
            local entry = self:current()
            entry.leave = nil       -- la selección se la queda la nota
            self:leave(function()
                ui.highlight:addNote()
                ui.highlight:onClose()
            end)
        end },
        { label = "Buscar", tap = function() self:swap("buscar", { query = clean(text) }) end },
    }
    local total = 8
    for _, item in ipairs(items) do
        item.w = ceil(self:pt(self:width(item.label, 15, "SemiBold"))) + 32
        total = total + item.w
    end
    -- Arriba, como en el lienzo; si taparía lo elegido, va abajo de eso.
    local y = 98
    pcall(function()
        local sel = ui.highlight.selected_text
        local box = (sel.sboxes or sel.pboxes)[1]
        local top = self:pt(box.y)
        if top < 160 and top > 60 then y = min(400, top + self:pt(box.h) + 30) end
    end)
    local x = (632 - total) / 2
    self:shade(bb, self:x(x), self:px(y), self:px(total), self:px(46), self:px(23), 20, 7, 0.16)
    self:box(bb, x, y, total, 46, 23, 0xF4, 0x99)
    self:zone(x, y, total, 46, function() end)
    local ix = x + 4
    for i, item in ipairs(items) do
        if i > 1 then self:rect(bb, self:x(ix), self:px(y + 1), max(1, self:px(1)), self:px(44), 0xC4) end
        self:label(bb, item.label, ix + item.w / 2, y + 23, 15, { weight = "SemiBold", align = "center" })
        local tap = item.tap
        self:zone(ix, y, item.w, 46, function()
            local ok, err = pcall(tap)
            if not ok then
                logger.warn("iNK lector, selección:", err)
                self:info("No se pudo hacer: " .. tostring(err))
            end
        end)
        ix = ix + item.w
    end
end

function L:dictionarySheet(bb, data)
    local results = data.dict.results
    data.at, data.line = data.at or 1, data.line or 1
    local r = results[data.at]
    self:sheet(bb, { top = 500, dim = 0, title = "Diccionario", close_y = 528, close_x = 33 })
    self:button(bb, 555, 528, 44, "lupa", function()
        self:ask("Buscar en el diccionario", r.word or data.dict.word, "Buscar", function(word)
            self:leave(function() self.ui.dictionary:onLookupWord(word) end)
        end)
    end)
    self:box(bb, 33, 586, 566, 221, 26, 0xFF)
    self:label(bb, r.word or data.dict.word, 53, 622, 28, { weight = "Serif", max = 526 })

    if not data.lines or data.lines_of ~= data.at then
        data.lines, data.lines_of = {}, data.at
        local text = r.no_result and "No se encontró en los diccionarios instalados." or plain(r.definition)
        for paragraph in (text .. "\n"):gmatch("([^\n]*)\n") do
            for _, line in ipairs(self:lines(paragraph, 17, 520)) do data.lines[#data.lines + 1] = line end
            if #data.lines > 300 then break end
        end
    end
    local per = 4
    for i = 0, per - 1 do
        local line = data.lines[data.line + i]
        if line then self:label(bb, line, 53, 662 + i * 26, 17, { max = 526 }) end
    end
    local name = r.dict or ""
    if #results > 1 then name = name .. "  ·  " .. data.at .. " de " .. #results end
    if #data.lines > per then name = name .. "  ·  desliza para seguir" end
    self:label(bb, name, 53, 784, 13, { gray = 0x55, max = 526 })
    self.swipe = function(dir)
        if dir == "north" and data.line + per <= #data.lines then
            data.line = data.line + per
        elseif dir == "south" then
            if data.line == 1 then return self:close() end
            data.line = max(1, data.line - per)
        elseif dir == "west" and data.at < #results then
            data.at, data.line = data.at + 1, 1
        elseif dir == "east" and data.at > 1 then
            data.at, data.line = data.at - 1, 1
        else
            return
        end
        self:redraw("ui")
    end
end

function L:draw_seleccion(bb, data, entry)
    if not entry.leave then
        entry.leave = function()
            clearSelection(self.ui)
            if data.dict and data.dict.on_close then data.dict.on_close() end
        end
    end
    self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:close() end } }
    self.swipe = function() self:close() end
    if data.dict then self:dictionarySheet(bb, data) end
    if data.text and data.text ~= "" then self:selectionPill(bb, data.text) end
end

---------------------------------------------------------------- Fin del libro

function L:draw_fin(bb, data, entry)
    local ko = self.ko
    self.hits = {}
    self.swipe = nil
    self:rect(bb, 0, 0, self.W, self.H, 0xEF)
    local title, author = ko:props()
    local function library()
        local dir = self.plugin_dir
        self:leave(function()
            ko:closeBook()
            UIManager:nextTick(function()
                local ok, err = pcall(function() require("ink/libros").show(dir) end)
                if not ok then logger.warn("iNK lector, biblioteca:", err) end
            end)
        end)
    end
    self:button(bb, 564, 18, 44, "cerrar", library)

    -- Portada del libro abierto.
    local px, py, pw, ph = self:x(231), self:px(56), self:px(170), self:px(250)
    if data.cover == nil then
        data.cover = false
        pcall(function()
            local source = self.ui.document:getCoverPageImage()
            if source then
                data.cover = require("ui/renderimage"):scaleBlitBuffer(source, pw, ph, true)
            end
        end)
        entry.leave = function()
            if data.cover then data.cover:free() end
            data.cover = nil
        end
    end
    self:shade(bb, px, py, pw, ph, self:px(12), 12, 5, 0.16)
    if data.cover then
        bb:blitFrom(data.cover, px, py, 0, 0, pw, ph)
        require("ink/originales").rect(bb, px, py, pw, ph)
    else
        self:rect(bb, px, py, pw, ph, 0xD9)
        for i, line in ipairs(self:lines(title, 22, 146, "Serif", 5)) do
            self:label(bb, line, 243, 56 + 12 + (i - 0.5) * 27, 22, { weight = "Serif", max = 146 })
        end
    end
    self:trimCorners(bb, px, py, pw, ph, self:px(12), 0xEF)

    self:label(bb, "Terminaste el libro", 316, 337, 28, { weight = "Bold", align = "center" })
    self:label(bb, author and (title .. " · " .. author) or title, 316, 377, 15,
        { gray = 0x55, align = "center", max = 560 })

    local rating = ko:rating()
    for i = 1, 5 do
        local cx = 216 + (i - 1) * 50
        self:icon(bb, i <= rating and "estrella" or "estrella_vacia", self:x(cx), self:px(421))
        self:zone(cx - 24, 399, 48, 44, function()
            ko:setRating(i == rating and 0 or i)
            self:redraw("ui")
        end)
    end

    local stats = ko:bookStats()
    local cards = { { stats.time, "de lectura" }, { stats.days, "días" }, { stats.highlights, "subrayados" } }
    for i, card in ipairs(cards) do
        local x = 32 + (i - 1) * 193.5
        self:box(bb, x, 459, 181, 72, 26, 0xFF)
        self:label(bb, card[1], x + 90.5, 487, 24, { weight = "Bold", align = "center", max = 165 })
        self:label(bb, card[2], x + 90.5, 510, 12, { gray = 0x55, align = "center" })
    end

    self:box(bb, 166, 555, 300, 48, 24, 0x11)
    self:label(bb, "Volver a la biblioteca", 316, 579, 17, { weight = "SemiBold", gray = 0xFF, align = "center" })
    self:zone(166, 555, 300, 48, library)
    self:box(bb, 166, 617, 300, 48, 24, 0xDE)
    self:label(bb, "Leer de nuevo", 316, 641, 17, { weight = "SemiBold", align = "center" })
    self:zone(166, 617, 300, 48, function() self:leave(function() ko:restart() end) end)
end

---------------------------------------------------------------- Enganches

function M.installPatches(plugin_dir)
    M.plugin_dir = plugin_dir
    local function hook(module, install)
        local ok, err = pcall(function()
            local class = require(module)
            if class._ink_lector then return end
            install(class)
            class._ink_lector = true
        end)
        if not ok then logger.warn("iNK lector, enganche " .. module .. ":", err) end
    end
    local function ready(ui)
        return M.enabled() and ui and ui.document and M.plugin_dir
    end

    -- Menú de texto seleccionado.
    hook("apps/reader/modules/readerhighlight", function(RH)
        local original = RH.onShowHighlightMenu
        function RH:onShowHighlightMenu(index, ...)
            if ready(self.ui) and index == nil and self.selected_text and self.selected_text.text
                    and M.show(self.ui, M.plugin_dir, "seleccion", { text = self.selected_text.text }) then
                return true
            end
            return original(self, index, ...)
        end
    end)

    -- Diccionario (Wikipedia y los enlaces siguen con la ventana de KOReader).
    hook("apps/reader/modules/readerdictionary", function(RD)
        local original = RD.showDict
        function RD:showDict(word, results, boxes, link, on_close, ...)
            if ready(self.ui) and not self.is_wiki and not link and results and results[1]
                    and not results.lookup_cancelled then
                local selected = self.highlight and self.highlight.selected_text
                if M.show(self.ui, M.plugin_dir, "seleccion", { text = selected and selected.text,
                        dict = { word = word, results = results, on_close = on_close } }) then
                    self:dismissLookupInfo()
                    return
                end
            end
            return original(self, word, results, boxes, link, on_close, ...)
        end
    end)

    -- Fin del libro, solo si KOReader iba a mostrar su ventana de opciones.
    hook("apps/reader/modules/readerstatus", function(RS)
        local original = RS.onEndOfBook
        function RS:onEndOfBook(...)
            local action = G_reader_settings:readSetting("end_document_action") or "pop-up"
            local quick = false
            pcall(function()
                quick = G_reader_settings:readSetting("lastfile") == require("ui/quickstart").quickstart_filename
            end)
            if ready(self.ui) and action == "pop-up" and not quick then
                if M.current and M.current:current().view == "fin" then return true end
                if M.show(self.ui, M.plugin_dir, "fin") then
                    if G_reader_settings:isTrue("end_document_auto_mark") then pcall(self.markBook, self, true) end
                    return true
                end
            end
            return original(self, ...)
        end
    end)

    -- Las miniaturas se dibujan en un proceso aparte: ahí se marca.
    hook("apps/reader/modules/readerthumbnail", function(RT)
        local original = RT._getPageImage
        if not original then return end
        function RT:_getPageImage(...)
            local prev = self.ui.ink_thumbnail
            self.ui.ink_thumbnail = true
            local ok, res = pcall(original, self, ...)
            self.ui.ink_thumbnail = prev
            if not ok then error(res) end
            return res
        end
    end)

    -- "Justificar texto" de Personalizar, como un ajuste de estilo más.
    hook("apps/reader/modules/readerstyletweak", function(RT)
        local original = RT.getCssText
        function RT:getCssText(...)
            local css = original(self, ...)
            local ds = self.ui and self.ui.doc_settings
            local v = ds and ds:readSetting("ink_justificar")
            if v == nil or not M.enabled() then return css end
            return (css or "") .. "\np, li, dd { text-align: " .. (v and "justify" or "left") .. " !important; }\n"
        end
    end)
end

end
