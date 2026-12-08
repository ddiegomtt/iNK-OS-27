-- Las hojas del lector: Temas y ajustes, Personalizar, Índice, Marcadores,
-- Notas, Ir a una página, Mapa del libro, Miniaturas, Buscar y los ajustes de
-- manga. Medidas en puntos, tomadas de las pantallas del lienzo.

local UIManager = require("ui/uimanager")

local floor, min, max, ceil = math.floor, math.min, math.max, math.ceil

return function(L, M)

---------------------------------------------------------------- Piezas

-- Hoja desde abajo. o: top, fill, line, dim, title, title_y, right = {icon, off, fn}
function L:sheet(bb, o)
    local top = o.top
    if (o.dim or 0.18) > 0 then bb:darkenRect(0, 0, self.W, self.H, o.dim or 0.18) end
    local px, py = self:x(10), self:px(top)
    local pw, ph = self:px(612), self:px(830) - py
    self:shade(bb, px, py, pw, ph, self:px(38), 16, -4, 0.12)
    self:box(bb, 10, top, 612, 830 - top, 38, o.fill or 0xF4, o.line or 0x99)
    -- Tocar fuera cierra la hoja; dentro, nada.
    self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:back() end } }
    self:zone(10, top, 612, 830 - top, function() end)
    self.swipe = function(dir) if dir == "south" then self:back() end end
    if not o.no_grabber then self:box(bb, 287, top + 6, 58, 4, 2, 0xC4) end
    local y = o.close_y or (top + 28)
    self:button(bb, o.close_x or 29, y, 44, "cerrar", function() self:back() end)
    self:label(bb, o.title, 316, y + 22, 17, { weight = "Bold", align = "center", max = 420 })
    if o.right then self:button(bb, 559, y, 44, o.right.icon, o.right.fn, o.right.off) end
end

-- Control segmentado: items = { {label, on, tap, off} }
function L:segment(bb, x, y, w, h, items, track, size)
    self:box(bb, x, y, w, h, h / 2, track or 0xE4)
    local cw = w / #items
    for i, item in ipairs(items) do
        local ix = x + (i - 1) * cw
        if item.on then self:box(bb, ix + 2, y + 2, cw - 4, h - 4, (h - 4) / 2, 0xFF, 0x99) end
        self:label(bb, item.label, ix + cw / 2, y + h / 2, size or 14,
            { weight = item.on and "SemiBold" or "Medium", align = "center", max = cw - 8,
              gray = item.off and 0x99 or 0x00 })
        if item.tap and not item.off then self:zone(ix, y - 4, cw, h + 8, item.tap) end
    end
end

function L:switch(bb, right, cy, on, tap, off, zx, zw)
    self:toggle(bb, self:x(right), self:px(cy), on, off)
    if tap and not off then self:zone(zx, cy - 26, zw, 52, tap) end
end

-- ‹ texto › centrado en cx.
function L:pager(bb, cy, text, cx, gap, prev, next_)
    cx, gap = cx or 316, gap or 59
    self:button(bb, cx - gap - 22, cy - 22, 44, "atras", prev, not prev)
    self:button(bb, cx + gap - 22, cy - 22, 44, "adelante", next_, not next_)
    self:label(bb, text, cx, cy, 14, { weight = "SemiBold", align = "center", max = 2 * gap - 52 })
end

-- Reparte `total` filas en páginas y pone el deslizamiento para pasarlas.
function L:paging(data, total, per)
    local pages = max(1, ceil(total / per))
    data.at = max(1, min(pages, data.at or 1))
    local function turn(d)
        local to = max(1, min(pages, data.at + d))
        if to ~= data.at then data.at = to self:redraw("ui") end
    end
    self.swipe = function(dir)
        if dir == "west" or dir == "north" then turn(1)
        elseif dir == "east" or (dir == "south" and data.at > 1) then turn(-1)
        elseif dir == "south" then self:back() end
    end
    local prev = data.at > 1 and function() turn(-1) end or nil
    local next_ = data.at < pages and function() turn(1) end or nil
    return (data.at - 1) * per + 1, min(total, data.at * per), pages, prev, next_
end

function L:empty(bb, text, y)
    self:label(bb, text, 316, y or 360, 15, { gray = 0x55, align = "center", max = 540 })
end

---------------------------------------------------------------- Temas y ajustes

function L:draw_temas(bb)
    local ko = self.ko
    local text = ko:rolling()
    self:sheet(bb, { top = 281, fill = 0xF7, line = 0xAA, dim = 0.08, title = "Temas y ajustes",
        close_y = 307, close_x = 33 })

    -- Tamaño de letra, páginas o continuo, modo noche.
    self:box(bb, 33, 369, 271, 44, 22, 0xE9)
    self:rect(bb, self:x(168), self:px(376), max(1, self:px(1)), self:px(30), 0xC4)
    local ink = text and 0x00 or 0x99
    self:label(bb, "A", 101, 391, 14, { weight = "SemiBold", align = "center", gray = ink })
    self:label(bb, "A", 236, 391, 24, { weight = "SemiBold", align = "center", gray = ink })
    if text then
        self:zone(33, 369, 135, 44, function() self:apply(function() ko:fontSize(-1) end) end)
        self:zone(169, 369, 135, 44, function() self:apply(function() ko:fontSize(1) end) end)
    end
    self:box(bb, 316, 369, 136, 44, 22, ko:continuous() and 0xCC or 0xE9)
    self:icon(bb, "libro", self:x(384), self:px(391))
    self:zone(316, 369, 136, 44, function() self:apply(function() ko:toggleContinuous() end) end)
    self:box(bb, 464, 369, 135, 44, 22, ko:night() and 0xCC or 0xE9)
    self:icon(bb, "luna", self:x(531), self:px(391))
    self:zone(464, 369, 135, 44, function() self:apply(function() ko:toggleNight() end) end)

    -- Brillo y calidez.
    self:box(bb, 33, 431, 566, 118, 26, 0xFF)
    local function light(y, icon, value, set)
        self:icon(bb, icon, self:x(62), self:px(y), 20, nil, not value and 0xA0 or nil)
        if value then
            self:slider(bb, self:x(87), self:px(y), self:x(581) - self:x(87), value, set)
        else
            self:label(bb, "No disponible en este equipo", 87, y, 14, { gray = 0x99 })
        end
    end
    light(464, "brillo", ko:light(), function(v) ko:setLight(v) end)
    light(516, "luna", ko:warmth(), function(v) ko:setWarmth(v) end)

    -- Temas.
    local current = M.theme()
    for i, t in ipairs(M.THEMES) do
        local col, row = (i - 1) % 3, floor((i - 1) / 3)
        local x, y = 37 + col * 190.5, 567 + row * 94
        if t.id == current.id then
            self:box(bb, x - 6, y - 6, 189, 92, 26, 0x11)
            self:box(bb, x - 3, y - 3, 183, 86, 23, 0xF7)
        end
        self:box(bb, x, y, 177, 80, 20, t.card, 0xC8)
        self:label(bb, "Aa", x + 88.5, y + 33, 28, { weight = t.font, align = "center", gray = t.ink })
        self:label(bb, t.label, x + 88.5, y + 62, 12, { weight = "Medium", align = "center", gray = t.ink })
        self:zone(x, y, 177, 80, function() self:apply(function() M.setTheme(ko, t) end) end)
    end

    self:box(bb, 33, 759, 566, 48, 24, 0xE9)
    self:label(bb, "Personalizar", 316, 783, 17, { weight = "SemiBold", align = "center" })
    self:zone(33, 759, 566, 48, function() self:go("personalizar") end)
end

---------------------------------------------------------------- Personalizar

function L:draw_personalizar(bb)
    local ko = self.ko
    local text = ko:rolling()
    self:sheet(bb, { top = 20, title = "Personalizar", close_y = 48 })

    self:label(bb, "Fuente", 45, 114, 13, { gray = 0x55 })
    self:box(bb, 29, 128, 574, 144, 26, 0xFF)
    for i, f in ipairs(ko.FACES) do
        local y = 128 + (i - 1) * 48
        local has = text and ko:hasFace(f.face)
        if i > 1 then self:hline(bb, 45, y, 542) end
        self:label(bb, f.label, 45, y + 24, 18, { weight = f.weight, gray = has and 0x00 or 0x99, max = 480 })
        if has and ko:face() == f.face then self:icon(bb, "check", self:x(576), self:px(y + 24), 22) end
        if has then self:zone(29, y, 574, 48, function() self:apply(function() ko:setFace(f.face) end) end) end
    end

    self:label(bb, "Disposición", 45, 294, 13, { gray = 0x55 })
    self:box(bb, 29, 308, 574, 318, 26, 0xFF)
    local function line(i, label)
        local y = 308 + (i - 1) * 53
        if i > 1 then self:hline(bb, 45, y, 542) end
        self:label(bb, label, 45, y + 26, 17, { gray = text and 0x00 or 0x99 })
        return y + 26
    end
    local function stepper(i, label, value, less, more)
        local cy = line(i, label)
        self:box(bb, 487, cy - 17, 100, 34, 17, 0xE4)
        self:rect(bb, self:x(537), self:px(cy - 13), max(1, self:px(1)), self:px(26), 0xBB)
        local ink = text and 0x00 or 0x99
        self:label(bb, "−", 512, cy, 20, { align = "center", gray = ink })
        self:label(bb, "+", 562, cy, 20, { align = "center", gray = ink })
        if text then
            self:label(bb, value(), 475, cy, 15, { gray = 0x55, align = "right" })
            self:zone(483, cy - 24, 54, 48, function() self:apply(less) end)
            self:zone(537, cy - 24, 54, 48, function() self:apply(more) end)
        end
    end
    stepper(1, "Interlineado", function() return (("%.2f"):format(ko:lineSpace() / 100):gsub("0$", ""):gsub("%.", ",")) end,
        function() ko:setLineSpace(ko:lineSpace() - 5) end,
        function() ko:setLineSpace(ko:lineSpace() + 5) end)
    stepper(2, "Márgenes", function() return ko:marginName() end,
        function() ko:setMarginStep(ko:marginStep() - 1) end,
        function() ko:setMarginStep(ko:marginStep() + 1) end)
    stepper(3, "Grosor de letra", function() return ko:weightName() end,
        function() ko:setWeightStep(ko:weightStep() - 1) end,
        function() ko:setWeightStep(ko:weightStep() + 1) end)
    local function option(i, label, on, tap)
        local cy = line(i, label)
        self:switch(bb, 587, cy, text and on() or false, function() self:apply(tap) end, not text, 29, 574)
    end
    option(4, "Justificar texto", function() return ko:justified() end, function() ko:toggleJustified() end)
    option(5, "Separar con guiones", function() return ko:hyphenation() end, function() ko:toggleHyphenation() end)
    option(6, "Estilo del editor", function() return ko:publisherStyle() end,
        function() ko:togglePublisherStyle() end)
    if not text then self:empty(bb, "En PDF y cómics la letra no se puede cambiar.", 652) end
end

---------------------------------------------------------------- Índice, marcadores y notas

local TABS = { { "indice", "Índice" }, { "marcadores", "Marcadores" }, { "notas", "Notas" } }

function L:tabsRow(bb, current)
    local items = {}
    for _, t in ipairs(TABS) do
        items[#items + 1] = { label = t[2], on = t[1] == current,
            tap = t[1] ~= current and function() self:swap(t[1]) end or nil }
    end
    self:segment(bb, 126, 130, 380, 36, items)
end

function L:draw_indice(bb, data)
    local ko = self.ko
    self:sheet(bb, { top = 44, title = "Índice", close_y = 72 })
    self:tabsRow(bb, "indice")
    data.toc = data.toc or ko:toc()
    local toc = data.toc
    if #toc == 0 then return self:empty(bb, "Este libro no tiene índice.") end
    local here = ko:tocIndex(toc, ko:page())
    if not data.at then data.at = ceil((here or 1) / 10) end
    local from, to, pages, prev, next_ = self:paging(data, #toc, 10)
    self:box(bb, 29, 180, 574, 8 + (to - from + 1) * 50, 26, 0xFF)
    for i = from, to do
        local e, y = toc[i], 184 + (i - from) * 50
        if i > from then self:hline(bb, 45, y, 542) end
        local indent = min(3, e.depth - 1) * 18
        local pw = self:label(bb, tostring(e.page), 587, y + 25, 15, { gray = 0x55, align = "right" })
        self:label(bb, e.title, 45 + indent, y + 25, 17,
            { weight = i == here and "Bold" or "Regular", max = 542 - indent - self:pt(pw) - 12 })
        self:zone(29, y, 574, 50, function() self:leave(function() ko:goToc(e) end) end)
    end
    if pages > 1 then self:pager(bb, 789, ("%d de %d"):format(data.at, pages), 316, 59, prev, next_) end
end

local function describe(mark)
    if mark.note then return "Nota: " .. mark.note:gsub("%s+", " ") end
    if mark.highlight then return "Subrayado: «" .. (mark.text or ""):gsub("%s+", " ") .. "»" end
    return "Marcador"
end

function L:markMenu(mark, y)
    local ko = self.ko
    local rows = {}
    if mark.highlight or mark.note then
        rows[#rows + 1] = { label = "Editar nota", tap = function()
            self:ask("Nota", mark.note or "", "Guardar", function(text)
                self:apply(function() ko:editNote(mark, text) end)
            end)
        end }
    end
    rows[#rows + 1] = { label = "Borrar", tap = function()
        self:alert(mark.highlight and "¿Borrar este subrayado?" or "¿Borrar este marcador?",
            "Pág. " .. mark.page .. ". No se puede deshacer.", "Borrar", function()
                self:apply(function() ko:removeMark(mark) end)
            end)
    end }
    self:menu{ x = 335, y = min(y, 640), w = 240, rows = rows }
end

local function marks(self, bb, data, kind)
    local ko = self.ko
    local notes = kind == "notas"
    self:sheet(bb, { top = 44, title = notes and "Notas" or "Marcadores", close_y = 72,
        right = { icon = "compartir", off = true } })
    self:tabsRow(bb, kind)
    local list = {}
    for _, m in ipairs(ko:marks()) do
        if not notes or m.note then list[#list + 1] = m end
    end
    if #list == 0 then
        return self:empty(bb, notes and "Todavía no hay notas en este libro."
            or "Todavía no hay marcadores en este libro.")
    end
    local from, to, pages, prev, next_ = self:paging(data, #list, 8)
    local h = 8 + (to - from + 1) * 64
    self:box(bb, 29, 180, 574, h, 26, 0xFF)
    for i = from, to do
        local m, y = list[i], 184 + (i - from) * 64
        if i > from then self:hline(bb, 45, y, 542) end
        local pw = self:pt(self:label(bb, "Pág. " .. m.page, 587, y + 32, 15, { gray = 0x55, align = "right" }))
        local room = 542 - pw - 12
        self:label(bb, m.chapter ~= "" and m.chapter or "Sin capítulo", 45, y + 22, 17, { max = room })
        self:label(bb, describe(m), 45, y + 44, 13, { gray = 0x55, max = room })
        self:addHit(self:x(29), self:px(y), self:px(574), self:px(64),
            function() self:leave(function() ko:goMark(m) end) end,
            function() self:markMenu(m, y + 40) end)
    end
    self:label(bb, notes and "Mantén pulsada una nota para editarla o borrarla."
        or "Mantén pulsado un marcador para editarlo o borrarlo.", 316, 180 + h + 22, 13,
        { gray = 0x55, align = "center" })
    if pages > 1 then self:pager(bb, 789, ("%d de %d"):format(data.at, pages), 316, 59, prev, next_) end
end

function L:draw_marcadores(bb, data) marks(self, bb, data, "marcadores") end
function L:draw_notas(bb, data) marks(self, bb, data, "notas") end

---------------------------------------------------------------- Ir a una página

function L:draw_ir(bb)
    local ko = self.ko
    local page, pages = ko:page(), ko:pages()
    self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:back() end } }
    self.swipe = function(dir)
        if dir == "south" then self:back() end
    end
    self:button(bb, 24, 18, 44, "cerrar", function() self:back() end)
    self:shade(bb, self:x(10), self:px(558), self:px(612), self:px(272), self:px(38), 16, -4, 0.12)
    self:box(bb, 10, 558, 612, 272, 38, 0xF4, 0x99)
    self:zone(10, 558, 612, 272, function() end)

    self:label(bb, "Página " .. page, 316, 602, 34, { weight = "Bold", align = "center" })
    local chapter = ko:chapterTitle(page)
    self:label(bb, "de " .. pages .. (chapter ~= "" and (" · " .. chapter) or ""), 316, 632, 13,
        { gray = 0x55, align = "center", max = 540 })
    local function go(n) self:apply(function() ko:goPage(n) end) end
    self:slider(bb, self:x(45), self:px(663), self:x(587) - self:x(45), (page - 1) / max(1, pages - 1),
        function(v)
            local to = floor(1 + v * (pages - 1) + 0.5)
            if to ~= ko:page() then go(to) end
        end)

    local function pill(x, y, w, label, fn, off)
        self:box(bb, x, y, w, 48, 24, 0xE4)
        self:label(bb, label, x + w / 2, y + 24, 15,
            { weight = "SemiBold", align = "center", gray = off and 0x99 or 0x00, max = w - 12 })
        if not off then self:zone(x, y, w, 48, fn) end
    end
    local before, after = ko:prevChapter(), ko:nextChapter()
    pill(33, 689, 136, "Cap. ant.", function() go(before) end, not before)
    pill(177, 689, 135, "−1", function() go(page - 1) end, page <= 1)
    pill(320, 689, 136, "+1", function() go(page + 1) end, page >= pages)
    pill(464, 689, 135, "Cap. sig.", function() go(after) end, not after)
    pill(33, 759, 183, "Escribir número", function()
        self:ask("Ir a la página (1 a " .. pages .. ")", "", "Ir", function(value)
            local n = tonumber(value)
            if n then go(n) end
        end)
    end)
    pill(224, 759, 184, "Miniaturas", function() self:go("miniaturas") end, not self.ui.thumbnail)
    pill(416, 759, 183, "Mapa del libro", function() self:go("mapa") end, #ko:toc() == 0)
end

---------------------------------------------------------------- Mapa del libro

function L:draw_mapa(bb, data)
    local ko = self.ko
    self:sheet(bb, { top = 44, title = "Mapa del libro", close_y = 72 })
    if not data.rows then
        local total, rows = ko:pages(), {}
        for _, e in ipairs(ko:toc()) do
            if e.depth == 1 then rows[#rows + 1] = { entry = e, from = e.page, marks = 0 } end
        end
        for i, r in ipairs(rows) do
            r.to = rows[i + 1] and rows[i + 1].from or total + 1
        end
        for _, m in ipairs(ko:marks()) do
            for _, r in ipairs(rows) do
                if m.page >= r.from and m.page < r.to then r.marks = r.marks + 1 end
            end
        end
        data.rows, data.total = rows, total
    end
    local rows, total, page = data.rows, max(1, data.total), ko:page()
    if #rows == 0 then return self:empty(bb, "Este libro no tiene capítulos.") end
    local from, to, pages, prev, next_ = self:paging(data, #rows, 12)
    local h = 12 + (to - from + 1) * 46
    self:box(bb, 29, 130, 574, h, 26, 0xFF)
    for i = from, to do
        local r, y = rows[i], 136 + (i - from) * 46
        if i > from then self:hline(bb, 45, y, 542) end
        self:label(bb, r.entry.title, 45, y + 23, 14, { max = 148 })
        local bx = 205 + 332 * (r.from - 1) / total
        local bw = max(4, 332 * (r.to - r.from) / total)
        self:box(bb, min(bx, 533), y + 14, bw, 18, min(5, bw / 2), r.to <= page and 0x11 or 0xCC)
        for n = 1, min(3, r.marks) do
            self:box(bb, 587 - n * 8 - (n - 1) * 3, y + 19, 8, 8, 4, 0x11)
        end
        self:zone(29, y, 574, 46, function() self:leave(function() ko:goToc(r.entry) end) end)
    end
    self:label(bb, "Negro: leído      Gris: pendiente      Puntos: marcadores", 316, 130 + h + 22, 13,
        { gray = 0x55, align = "center" })
    if pages > 1 then self:pager(bb, 789, ("%d de %d"):format(data.at, pages), 316, 59, prev, next_) end
end

---------------------------------------------------------------- Miniaturas

function L:draw_miniaturas(bb, data, entry)
    local ko = self.ko
    local total, page = ko:pages(), ko:page()
    self:sheet(bb, { top = 44, title = "Páginas", close_y = 72 })
    data.tiles, data.asked = data.tiles or {}, data.asked or {}
    if not entry.leave then
        entry.leave = function()
            data.gone = true
            pcall(function() self.ui.thumbnail:cancelPageThumbnailRequests("ink") end)
            for _, t in pairs(data.tiles) do t:free() end
            data.tiles, data.asked = {}, {}
        end
    end
    if not data.at then data.at = ceil(page / 9) end
    local from, to, _, prev, next_ = self:paging(data, total, 9)
    -- Libera miniaturas fuera de la página visible para no acumular BlitBuffers.
    for k, tile_bb in pairs(data.tiles) do
        if k < from or k > to then
            if tile_bb and tile_bb.free then tile_bb:free() end
            data.tiles[k] = nil
            data.asked[k] = nil
        end
    end
    local function scheduleThumbRedraw()
        if data._redraw_scheduled or data.gone or self.closed then return end
        data._redraw_scheduled = true
        UIManager:scheduleIn(0.15, function()
            data._redraw_scheduled = false
            if not data.gone and not self.closed then self:redraw("ui") end
        end)
    end
    for n = from, to do
        local col, row = (n - from) % 3, floor((n - from) / 3)
        local x, y = 47 + col * 191, 130 + row * 204
        if n == page then
            self:box(bb, x - 1, y - 1, 158, 174, 13, 0x11)
            self:box(bb, x + 2, y + 2, 152, 168, 10, 0xFF)
        else
            self:box(bb, x, y, 156, 172, 12, 0xFF, 0xBB)
        end
        if not data.asked[n] then
            data.asked[n] = true
            local sync = true
            pcall(function()
                self.ui.thumbnail:getPageThumbnail(n, self:px(140), self:px(156), "ink", function(tile)
                    if data.gone or self.closed or not tile or not tile.bb then return end
                    if n < from or n > to then return end
                    if data.tiles[n] then data.tiles[n]:free() end
                    data.tiles[n] = tile.bb:copy()
                    if not sync then scheduleThumbRedraw() end
                end)
            end)
            sync = false
        end
        local t = data.tiles[n]
        if t then
            local w, h = min(t:getWidth(), self:px(148)), min(t:getHeight(), self:px(164))
            bb:blitFrom(t, self:x(x + 78) - floor(w / 2), self:px(y + 86) - floor(h / 2), 0, 0, w, h)
        end
        self:label(bb, tostring(n), x + 78, y + 187, 13,
            { weight = n == page and "Bold" or "Medium", align = "center" })
        self:zone(x, y, 156, 196, function() self:leave(function() ko:goPage(n) end) end)
    end
    self:pager(bb, 789, ("Páginas %d–%d"):format(from, to), 316, 94, prev, next_)
end

---------------------------------------------------------------- Buscar en el libro

local function lastWords(text, n)
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    return table.concat(words, " ", max(1, #words - n + 1))
end

function L:runSearch(query)
    local state = { query = query }
    self.search_state = state
    self:redraw("ui")
    self.ko:search(query, function(results)
        if self.closed or self.search_state ~= state then return end
        state.results = results or {}
        state.cancelled = results == nil
        self:redraw("ui")
    end)
end

function L:askSearch()
    local s = self.search_state
    self:ask("Buscar en el libro", s and s.query or "", "Buscar", function(q) self:runSearch(q) end)
end

function L:draw_buscar(bb, data)
    local ko = self.ko
    self:sheet(bb, { top = 44, title = "Buscar", close_y = 72 })
    if data.query and not data.started then
        data.started = true
        local q = data.query
        UIManager:nextTick(function() if not self.closed then self:runSearch(q) end end)
    end
    local s = self.search_state

    self:box(bb, 29, 759, 574, 50, 25, 0xFF, 0xBB)
    self:icon(bb, "lupa", self:x(57), self:px(784), 20)
    self:label(bb, s and s.query or "Buscar en el libro", 85, 784, 17,
        { gray = s and 0x00 or 0x77, max = 500 })
    self:zone(29, 759, 574, 50, function() self:askSearch() end)

    local results = s and s.results
    if not results then return end
    if #results == 0 then
        return self:empty(bb, s.cancelled and "Búsqueda cancelada." or "Sin resultados.", 200)
    end
    local from, to, pages, prev, next_ = self:paging(data, #results, 7)
    local h = 8 + (to - from + 1) * 76
    self:box(bb, 29, 130, 574, h, 26, 0xFF)
    for i = from, to do
        local r, y = results[i], 134 + (i - from) * 76
        if i > from then self:hline(bb, 45, y, 542) end
        self:label(bb, "Pág. " .. r.page, 45, y + 25, 13, { gray = 0x55 })
        local x = 45
        local function part(str, weight)
            local room = 587 - x
            if room < 12 or str == "" then return end
            x = x + self:pt(self:label(bb, str, x, y + 50, 16, { weight = weight, max = room }))
        end
        part("…" .. lastWords(r.before, 3) .. " ", "SerifRegular")
        part(r.match, "Serif")
        part(" " .. r.after .. "…", "SerifRegular")
        self:zone(29, y, 574, 76, function() self:leave(function() ko:goPos(r.pos) end) end)
    end
    self:label(bb, #results == 1 and "1 resultado" or (#results .. " resultados"), 316, 130 + h + 20, 13,
        { gray = 0x55, align = "center" })
    if pages > 1 then self:pager(bb, 722, ("%d de %d"):format(data.at, pages), 316, 59, prev, next_) end
end

---------------------------------------------------------------- Ajustes de manga

function L:draw_manga(bb)
    local ko = self.ko
    local paged = not ko:rolling()
    self:sheet(bb, { top = 355, fill = 0xF7, line = 0xAA, title = "Ajustes de manga",
        close_y = 380, close_x = 33 })
    local function set(fn) return function() self:apply(fn) end end

    self:label(bb, "Ajuste de página", 41, 448, 13, { gray = 0x55 })
    local width = paged and ko:fitWidth()
    self:segment(bb, 33, 464, 566, 44, {
        { label = "Página completa", on = paged and not width, off = not paged,
          tap = set(function() ko:setFit(false) end) },
        { label = "Ancho", on = width, off = not paged, tap = set(function() ko:setFit(true) end) },
    }, 0xE9, 15)

    self:box(bb, 33, 524, 566, 212, 26, 0xFF)
    local function row(i, label, on, tap, off)
        local y = 524 + (i - 1) * 53
        if i > 1 then self:hline(bb, 51, y, 530) end
        self:label(bb, label, 51, y + 26, 17, { gray = off and 0x99 or 0x00 })
        self:switch(bb, 581, y + 26, on, tap, off, 33, 566)
    end
    row(1, "Recortar márgenes", paged and ko:cropped(), set(function() ko:toggleCrop() end), not paged)
    row(2, "Doble página en horizontal", false, nil, true)
    row(3, "Barra de progreso", M.barOn(), set(function()
        G_reader_settings:saveSetting("ink_barra", not M.barOn())
        M.applyBar(self.ui)
    end))
    row(4, "Refrescar en cada página", ko:refreshEveryPage(), set(function() ko:toggleRefreshEveryPage() end))

    self:box(bb, 33, 751, 566, 56, 26, 0xFF)
    self:label(bb, "Contraste", 51, 779, 17, { gray = paged and 0x00 or 0x99 })
    if paged then
        self:slider(bb, self:x(143), self:px(779), self:x(581) - self:x(143), ko:contrast(),
            function(v) self:apply(function() ko:setContrast(v) end) end)
    end
end

end
