-- Páginas de widgets del inicio (lienzo: Widgets chicos, medianos y grandes,
-- Editar inicio y Añadir widget). La página 0 es el inicio de siempre; las
-- siguientes se alcanzan deslizando hacia los lados.

local Blitbuffer = require("ffi/blitbuffer")
local logger = require("logger")
local UIManager = require("ui/uimanager")
local Datos = require("ink/datos_inicio")
local Lienzo = require("ink/lienzo")

local floor, max, min = math.floor, math.max, math.min
local C = Lienzo.new(Blitbuffer)

local M = {}
M.KEY = "ink_widgets"
M.MAX = 6
M.COUNT_KEY = "ink_widgets_count"
-- Cuántas páginas de widgets hay (entre 1 y 6). De fábrica, 2.
function M.count()
    local n = tonumber(G_reader_settings:readSetting(M.COUNT_KEY)) or 2
    return max(1, min(M.MAX, floor(n)))
end
M.DEFAULT = {
    { "meta", "racha", "seguir", "accesos" },
    { "leyendo", "semana" },
}
-- Ancho y alto en puntos (sin el nombre).
local SIZES = { s = { 173, 173 }, m = { 560, 181 }, l = { 560, 567 } }
M.SIZES = SIZES

local MONTHS = { "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
    "septiembre", "octubre", "noviembre", "diciembre" }
local DAYS = { "DOMINGO", "LUNES", "MARTES", "MIÉRCOLES", "JUEVES", "VIERNES", "SÁBADO" }
local LETTERS = { "D", "L", "M", "X", "J", "V", "S" }

function M.pages()
    local saved = G_reader_settings:readSetting(M.KEY)
    local out = {}
    for i = 1, M.count() do
        out[i] = {}
        for _, id in ipairs((saved or M.DEFAULT)[i] or {}) do
            if M.catalog[id] then out[i][#out[i] + 1] = id end
        end
    end
    return out
end

local function store(pages) G_reader_settings:saveSetting(M.KEY, pages) end

-- Agrega una página vacía al final (hasta 6).
function M.addPage()
    local pages = M.pages()
    if #pages >= M.MAX then return false end
    pages[#pages + 1] = {}
    store(pages)
    G_reader_settings:saveSetting(M.COUNT_KEY, #pages)
    return true
end

-- Quita la página k con sus widgets. Siempre queda una.
function M.removePage(k)
    local pages = M.pages()
    if #pages <= 1 or not pages[k] then return false end
    table.remove(pages, k)
    store(pages)
    G_reader_settings:saveSetting(M.COUNT_KEY, #pages)
    return true
end

-- Posición de cada widget (puntos). nil en los que ya no caben.
function M.layout(ids)
    local out, x, y, row = {}, 32, 73, 0
    for i, id in ipairs(ids) do
        local size = M.catalog[id].size
        local w, h = SIZES[size][1], SIZES[size][2]
        if x + w > 600 then x, y, row = 32, y + row + 40, 0 end
        if y + h <= 660 then
            out[i] = { x = x, y = y, w = w, h = h }
            row = max(row, h)
            x = x + w + 20
        end
    end
    return out
end

function M.fits(ids, id)
    local list = {}
    for i, v in ipairs(ids) do list[i] = v end
    list[#list + 1] = id
    return M.layout(list)[#list] ~= nil
end

---------------------------------------------------------------- Dibujo

local function cardBox(p, bb, r, dark)
    p:shade(bb, p:x(r.x), p:px(r.y), p:px(r.w), p:px(r.h), p:px(34), 14, 6, 0.16)
    p:box(bb, r.x, r.y, r.w, r.h, 34, dark and 0x16 or 0xF8, dark and 0x44 or 0xFF)
end

local function ring(p, bb, cx, cy, radius, thick, part)
    C.arc(bb, p:x(cx), p:px(cy), p:px(radius), p:px(thick), 0, 360, 0xDA)
    if part > 0 then
        C.arc(bb, p:x(cx), p:px(cy), p:px(radius), p:px(thick), -90, part >= 1 and 360 or part * 360, 0x11)
    end
end

local function text(p, bb, str, x, y, size, o) p:label(bb, str, x, y, size, o) end

local function cover(home, p, bb, x, y, w, h)
    local drawn = home.cover and home:image(bb, { image = home.cover, image_disposable = false,
        width = p:px(w), height = p:px(h), keep = true }, p:x(x), p:px(y))
    if not drawn then
        p:box(bb, x, y, w, h, 8, 0xD8)
        local title = home.book and home.book.title or "—"
        text(p, bb, title:match("^[%z\1-\127\194-\244][\128-\191]*") or "—", x + w / 2, y + h / 2, 30,
            { weight = "Bold", align = "center" })
    end
end

local function percent(book)
    return book and book.percent and floor(book.percent * 100 + 0.5) or 0
end

local function weekSeconds(st)
    local sum, pages = 0, 0
    for back = 0, 6 do
        sum = sum + (st and st.secs(back) or 0)
        pages = pages + (st and st.pages(back) or 0)
    end
    return sum, pages
end

local function hours(secs) return ("%d h %02d"):format(floor(secs / 3600), floor(secs / 60) % 60) end

local function quote()
    local ok, q = pcall(function() return require("ink/quotes").current(os.date("%j")) end)
    if ok and type(q) == "table" and q.q then return q end
end

M.catalog = {
    meta = { name = "Meta de hoy", size = "s", note = "Sigue cuánto has leído hoy y cuánto te falta.", go = "activity",
        draw = function(home, p, bb, r)
            local goal = require("ink/inicio").goal()
            local today = home.stats and home.stats.today or 0
            cardBox(p, bb, r)
            ring(p, bb, r.x + r.w / 2, r.y + r.h / 2, 62, 18, min(1, today / goal))
            text(p, bb, tostring(today), r.x + r.w / 2, r.y + 78, 32, { weight = "Bold", align = "center" })
            text(p, bb, "de " .. goal .. " min", r.x + r.w / 2, r.y + 108, 13, { align = "center" })
        end },
    racha = { name = "Racha", size = "s", note = "Días seguidos leyendo.", go = "activity",
        draw = function(home, p, bb, r)
            local n = home.stats and home.stats.streak or 0
            cardBox(p, bb, r, true)
            text(p, bb, "RACHA", r.x + r.w - 18, r.y + 28, 12, { weight = "Bold", gray = 0xCC, align = "right" })
            text(p, bb, tostring(n), r.x + 16, r.y + 98, 64, { weight = "Bold", gray = 0xFF })
            text(p, bb, n == 1 and "día seguido" or "días seguidos", r.x + 18, r.y + 144, 15,
                { weight = "SemiBold", gray = 0xFF })
        end },
    seguir = { name = "Seguir leyendo", size = "s", note = "Vuelve a tu libro.", go = "book",
        draw = function(home, p, bb, r)
            cardBox(p, bb, r)
            cover(home, p, bb, r.x + 48, r.y + 14, 77, 108)
            p:box(bb, r.x + 14, r.y + 128, r.w - 28, 34, 17, 0xFF, 0xBB)
            text(p, bb, percent(home.book) .. " %", r.x + r.w / 2, r.y + 145, 15,
                { weight = "Bold", align = "center" })
        end },
    accesos = { name = "Accesos", size = "s", note = "Historial, favoritos, buscar y modo noche.",
        draw = function(home, p, bb, r)
            cardBox(p, bb, r)
            local items = { { "Historial", "history" }, { "Favoritos", "favorites" },
                { "Buscar", "search" }, { "Noche", "night" } }
            for i, item in ipairs(items) do
                local x = r.x + 9 + ((i - 1) % 2) * 79
                local y = r.y + 9 + floor((i - 1) / 2) * 79
                p:box(bb, x, y, 76, 76, 20, 0xE4)
                text(p, bb, item[1], x + 38, y + 52, 13, { weight = "SemiBold", align = "center", max = 72 })
                local file = ({ history = "reloj", favorites = "t_favorito", search = "lupa" })[item[2]]
                if file then
                    home:image(bb, { file = home.plugin_dir .. "iconos/libros/" .. file .. ".png",
                        width = p:px(24), height = p:px(24), alpha = true }, p:x(x + 26), p:px(y + 12))
                else -- luna
                    C.disc(bb, p:x(x + 37), p:px(y + 24), p:px(11), 0x11)
                    C.disc(bb, p:x(x + 43), p:px(y + 20), p:px(9), 0xE4)
                end
                if home.tile then home:tile(p, x, y, item[2]) end
            end
        end },
    leyendo = { name = "Leyendo ahora", size = "m", note = "Tu libro y cuánto llevas.", go = "book",
        draw = function(home, p, bb, r)
            local book = home.book
            cardBox(p, bb, r)
            cover(home, p, bb, r.x + 18, r.y + 18, 104, 145)
            text(p, bb, book and book.title or "Aún no has abierto un libro", r.x + 140, r.y + 36, 22,
                { weight = "Bold", max = r.w - 160 })
            text(p, bb, book and book.authors or "", r.x + 140, r.y + 64, 15, { gray = 0x44, max = r.w - 160 })
            text(p, bb, percent(book) .. " %", r.x + 140, r.y + 132, 40, { weight = "Bold" })
            C.disc(bb, p:x(r.x + r.w - 48), p:px(r.y + r.h - 44), p:px(26), 0x11)
            C.stroke(bb, { { p:x(r.x + r.w - 54), p:px(r.y + r.h - 54) }, { p:x(r.x + r.w - 38), p:px(r.y + r.h - 44) },
                { p:x(r.x + r.w - 54), p:px(r.y + r.h - 34) } }, max(2, p:px(4)), 0xFF)
        end },
    semana = { name = "Estadísticas", size = "m", note = "Tu semana de lectura.", go = "activity",
        draw = function(home, p, bb, r)
            local st = home.stats
            local secs, pages = weekSeconds(st)
            cardBox(p, bb, r, true)
            text(p, bb, "ESTA SEMANA", r.x + 18, r.y + 28, 13, { weight = "Bold", gray = 0xCC })
            text(p, bb, hours(secs), r.x + 18, r.y + 112, 40, { weight = "Bold", gray = 0xFF })
            text(p, bb, pages .. " páginas", r.x + 20, r.y + 150, 15, { weight = "SemiBold", gray = 0xFF })
            local top = 1
            for back = 0, 6 do top = max(top, st and st.secs(back) or 0) end
            for i = 1, 7 do
                local back = 7 - i
                local h = max(6, floor(90 * (st and st.secs(back) or 0) / top))
                local x = r.x + 250 + (i - 1) * 42
                p:box(bb, x, r.y + 130 - h, 18, h, min(9, h / 2), back == 0 and 0xFF or 0x88)
                local wd = tonumber(os.date("%w", (st and st.noon or os.time()) - back * 86400)) + 1
                text(p, bb, LETTERS[wd], x + 9, r.y + 150, 11, { gray = 0xCC, align = "center" })
            end
        end },
}
M.ORDER = { "meta", "racha", "seguir", "accesos", "leyendo", "semana" }

---------------------------------------------------------------- En el inicio

return setmetatable(M, { __call = function(_, Home)

local ACCESS = {
    history = "history", favorites = "favorites", search = "search", night = "night",
}

function Home:painter()
    local p = require("ink/lector").painter(self.plugin_dir)
    return p
end

function Home:paintWidgets(bb)
    local p = self:painter()
    local ids = M.pages()[self.page]
    local places = M.layout(ids)
    local label = self:labelGray(bb)
    for i, id in ipairs(ids) do
        local w, r = M.catalog[id], places[i]
        if r then
            local access = {}
            self.tile = function(_, painter, x, y, what)
                access[#access + 1] = { x = painter:x(x), y = painter:px(y), w = painter:px(76), h = painter:px(76),
                    what = ACCESS[what] }
            end
            local ok, err = pcall(w.draw, self, p, bb, r)
            if not ok then logger.warn("iNK widget " .. id .. ":", err) end
            self.tile = nil
            text(p, bb, w.name, r.x + r.w / 2, r.y + r.h + 18, 13, { weight = "SemiBold", gray = label, align = "center" })
            if self.editing then
                C.disc(bb, p:x(r.x + 4), p:px(r.y + 4), p:px(16), 0xF0)
                C.stroke(bb, { { p:x(r.x - 4), p:px(r.y + 4) }, { p:x(r.x + 12), p:px(r.y + 4) } }, max(2, p:px(3)), 0x11)
                self:hit(self.hits, p:x(r.x - 18), p:px(r.y - 18), p:px(48), p:px(48), function() self:removeWidget(i) end)
            else
                for _, a in ipairs(access) do
                    self:hit(self.hits, a.x, a.y, a.w, a.h, function() self:go(a.what) end)
                end
                if w.go then
                    self:hit(self.hits, p:x(r.x), p:px(r.y), p:px(r.w), p:px(r.h), function() self:go(w.go) end)
                end
            end
        end
    end
    if self.editing then
        self:paintEditPills(bb)
    end
    -- Puntos de página (cápsula flotante con separación limpia sobre el Dock).
    local dots = M.count() + 1  -- el inicio y los widgets
    local width = 17 * dots + 13
    p:box(bb, 316 - width / 2, 682, width, 28, 14, self.dark and 0x2C or 0xF2)
    for i = 1, dots do
        local dist = math.abs((i - 1) - (self.page or 0))
        local rdot = (dots > 5 and dist >= 3) and 2.5 or 4
        C.disc(bb, p:x(316 + (i - (dots + 1) / 2) * 17), p:px(696), p:px(rdot),
            i - 1 == self.page and (self.dark and 0xFF or 0x11) or (self.dark and 0x66 or 0xAA))
    end
end

-- Páginas ya dibujadas. Volver a una página, o ir a la siguiente, no la
-- redibuja: solo se cambia el cuadro guardado (en el Kindle, dibujar una
-- página tarda; mostrar una guardada es casi instantáneo).
local function grab(self)
    return { base = self.base, hits = self.hits, clock_back = self.clock_back,
        clock_x = self.clock_x, clock_y = self.clock_y }
end

local function put(self, e)
    self.base, self.hits, self.clock_back = e.base, e.hits, e.clock_back
    self.clock_x, self.clock_y = e.clock_x, e.clock_y
end

local function discard(e)
    if e.base then e.base:free() end
    if e.clock_back then e.clock_back:free() end
end

function Home:clearPages()
    for _, e in pairs(self.saved or {}) do discard(e) end
    self.saved = {}
    UIManager:unschedule(self._prefetch)
end

-- Se guardan solo la página actual y sus vecinas.
local function trim(self, around)
    for k, e in pairs(self.saved) do
        if math.abs(k - around) > 1 then discard(e) self.saved[k] = nil end
    end
end

function Home:prefetch(n)
    if self.closed or self.overlay or self.editing or self.saved[n] or n < 0 or n > M.count() then return end
    local keep, page = grab(self), self.page
    self.base, self.clock_back, self.page = nil, nil, n
    local ok, err = pcall(self.compose, self)
    if ok then
        self.saved[n] = grab(self)
    else
        discard(grab(self))
        logger.warn("ink inicio: página", n, err)
    end
    put(self, keep)
    self.page = page
end

function Home:setPage(n)
    n = max(0, min(M.count(), n))
    local old = self.page or 0
    if n == old then return end
    local forward = n > old
    self.page = n
    if n == 0 then self.editing = false end
    self.saved = self.saved or {}
    local moving = require("ink/movimiento").slide(forward and "left" or "right")
    -- Cada 6 cambios, un refresco completo limpia los restos de la pantalla.
    self.turns = ((self.turns or 0) + 1) % 6
    local mode = moving and "ui" or (self.turns == 0 and "full" or "partial")
    local cached = not self.editing and self.saved[n]
    if cached then
        -- La página que se deja pasa a la reserva; la guardada pasa a ser la actual.
        self.saved[n] = nil
        if self.base then self.saved[old] = grab(self) end
        self.base, self.clock_back = nil, nil
        put(self, cached)
        self.overlay = nil
        local ok = pcall(function()
            self:drawClock(self.base)
            self:composeOverlay()
        end)
        if not ok then return self:rebuild(mode) end
        UIManager:setDirty(self, mode)
    else
        if not self.editing and self.base then
            self.saved[old] = grab(self)
            self.base, self.clock_back = nil, nil
        end
        local ok, err = pcall(self.compose, self)
        if not ok then
            logger.warn("ink inicio:", err)
            require("ink/sin_biblioteca").allow = true
            return self:onCloseHome()
        end
        UIManager:setDirty(self, mode)
    end
    trim(self, n)
    -- En un momento tranquilo se deja lista la página que sigue.
    if not self.editing then
        UIManager:unschedule(self._prefetch)
        self._prefetch = function() self:prefetch(n + (forward and 1 or -1)) end
        UIManager:scheduleIn(1.2, self._prefetch)
    end
end

function Home:setEditing(on)
    self.editing = on and true or false
    self.overlay = nil
    self:rebuild()
end

function Home:removeWidget(i)
    local pages = M.pages()
    table.remove(pages[self.page], i)
    store(pages)
    self:applyChanges()
end

function Home:addWidget(id)
    local pages = M.pages()
    if not M.fits(pages[self.page], id) then return false end
    table.insert(pages[self.page], id)
    store(pages)
    self.overlay = nil
    self:applyChanges()
    return true
end

end })
