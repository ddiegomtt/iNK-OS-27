-- La app "Libros" de iNK: Inicio, Biblioteca, Mangas y Buscar, con las
-- medidas del lienzo de diseño (puntos sobre 632 x 840).

local Blitbuffer = require("ffi/blitbuffer")
local logger = require("logger")

local Base = require("ink/app_base")
local Datos = require("ink/datos_libros")
local Lienzo = require("ink/lienzo")

local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8

local M = {}

local App = Base:extend{
    name = "sios_libros",
}
M.App = App
App.module = M

App.tabs = {
    { id = "inicio", label = "Inicio", icon = "tab_inicio" },
    { id = "biblioteca", label = "Biblioteca", icon = "tab_biblioteca" },
    { id = "mangas", label = "Mangas", icon = "tab_mangas", w = 34, h = 26 },
    { id = "buscar", label = "Buscar", icon = "tab_buscar", detach = true },
}

local function get(key, default)
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

local function save(key, v) G_reader_settings:saveSetting(key, v) end

---------------------------------------------------------------- Datos

-- Se leen una vez; tras un cambio (o un diálogo de KOReader) se vuelven a leer.
function App:invalidate() self.data = {} end

function App:books()
    if not self.data.books then self.data.books = Datos.library(get("sios_lib_order", "recientes")) end
    return self.data.books
end

function App:series()
    if self.data.series == nil then
        local list = Datos.series()
        if list then
            for _, serie in ipairs(list) do Datos.seriesState(serie) end
            local order = get("sios_manga_order", "titulo")
            if order == "recientes" then
                local times = Datos.history()
                local function last(s)
                    local t = s.mtime
                    for _, f in ipairs(s.files) do t = max(t, times[f] or 0) end
                    return t
                end
                table.sort(list, function(a, b) return last(a) > last(b) end)
            end
        end
        self.data.series = list or false
    end
    return self.data.series or nil
end

function App:info_of(file)
    self.data.info = self.data.info or {}
    local book = self.data.info[file]
    if not book then
        book = Datos.info(file)
        self.data.info[file] = book
    end
    return book
end

function App:booksOf(files)
    local books = {}
    for i, file in ipairs(files) do books[i] = self:info_of(file) end
    return books
end

function App:render(bb)
    if self.volatile or not self.data then self:invalidate() end
    return Base.render(self, bb)
end

---------------------------------------------------------------- Piezas

local function title(app, bb, text)
    app:text(bb, text, app:x(32), app:px(55), 40, { weight = "Serif", max = 330 })
end

local function heading(app, bb, text, x, cy, fn)
    local w = app:text(bb, text, app:x(x), app:px(cy), 24, { weight = "Serif" })
    app:icon(bb, "adelante", app:x(x) + w + app:px(16), app:px(cy + 2), 18)
    if fn then app:addHit(app:x(x), app:px(cy - 20), w + app:px(40), app:px(40), fn) end
end

function App:tapBook(book) self:openBook(book.file) end

-- Cuadrícula de 3 columnas. Devuelve dónde termina (puntos).
function App:grid(bb, books, y)
    for i, book in ipairs(books) do
        local col, row = (i - 1) % 3, floor((i - 1) / 3)
        local x, cy = 32.5 + col * 197, y + 12 + row * 302
        if self:visible(cy, 282) then
            self:cover(bb, book.file, self:x(x), self:px(cy), self:px(173), self:px(250),
                { title = book.title, author = book.author, band = true, shadow = true })
            self:addHit(self:x(x), self:px(cy), self:px(173), self:px(250),
                function() self:tapBook(book) end, function() self:bookMenu(book) end)
            local mid = self:px(cy + 250 + 4 + 14)
            local w = self:text(bb, Datos.statusText(book), self:x(x), mid, 14, { gray = 0x77 })
            if book.status == "complete" then
                self:icon(bb, "terminado", self:x(x) + w + self:px(15), mid, 18, nil, 0x77)
            end
            self:icon(bb, "puntos", self:x(x + 173 - 14), mid, 22, nil, 0x77)
            self:addHit(self:x(x + 173 - 44), self:px(cy + 252), self:px(48), self:px(36),
                function() self:bookMenu(book) end)
        end
    end
    return y + 12 + math.ceil(#books / 3) * 302
end

-- Filas como las de Buscar: portada chica, datos y botón.
function App:rows(bb, books, y)
    for i, book in ipairs(books) do
        local ry = y + (i - 1) * 100
        if self:visible(ry, 100) then
            self:cover(bb, book.file, self:x(32), self:px(ry + 8), self:px(56), self:px(84),
                { title = book.title, band = true })
            self:text(bb, book.title, self:x(106), self:px(ry + 29), 17, { weight = "SemiBold", max = 370 })
            self:text(bb, book.author or "", self:x(106), self:px(ry + 52), 16, { max = 370 })
            local status = Datos.statusText(book)
            self:text(bb, (book.pdf and "PDF" or "Libro") .. " • " .. status, self:x(106), self:px(ry + 75), 15,
                { gray = 0x77, max = 370 })
            local label = book.status == "complete" and "Releer" or book.status == "new" and "Abrir" or "Seguir"
            self:rect(bb, self:x(106), self:px(ry + 99), self:x(600) - self:x(106), max(1, self:px(1)), 0xE0)
            self:pill(bb, 496, ry + 32, 104, 36, label, { fn = function() self:tapBook(book) end })
            self:addHit(self:x(32), self:px(ry), self:px(460), self:px(100),
                function() self:tapBook(book) end, function() self:bookMenu(book) end)
        end
    end
    return y + #books * 100
end

local function empty(app, bb, y, line1, line2)
    app:text(bb, line1, floor(app.W / 2), app:px(y), 22, { weight = "Bold", align = "center", max = 560 })
    if line2 then
        app:text(bb, line2, floor(app.W / 2), app:px(y + 34), 15, { gray = 0x66, align = "center", max = 560 })
    end
end

local function count(books)
    local pdf = 0
    for _, b in ipairs(books) do if b.pdf then pdf = pdf + 1 end end
    local n = #books - pdf
    local parts = {}
    if n > 0 or pdf == 0 then parts[#parts + 1] = n .. (n == 1 and " libro" or " libros") end
    if pdf > 0 then parts[#parts + 1] = pdf .. " PDF" end
    return table.concat(parts, ", ")
end

function App:shelf(bb, books, y, list_view)
    local bottom
    if list_view then
        bottom = self:rows(bb, books, y + 4)
    else
        bottom = self:grid(bb, books, y)
    end
    self:text(bb, count(books), floor(self.W / 2), self:px(bottom + 16), 14, { gray = 0x77, align = "center" })
    return bottom + 36 - y
end

---------------------------------------------------------------- Biblioteca

function App:libraryPage()
    local list = get("sios_lib_view", "grid") == "list"
    return {
        bg = 0xFF, top = 90, tab = "biblioteca", clock_dy = 13, step = list and 500 or 604,
        paint = function(app, bb, y)
            local books = app:books()
            if #books == 0 then
                empty(app, bb, y + 200, "No hay libros todavía", "Carpeta: " .. Datos.homeDir())
                return 0
            end
            return app:shelf(bb, books, y, list)
        end,
        head = function(app, bb)
            title(app, bb, "Biblioteca")
            app:roundButton(bb, 394, 31, 48, "colecciones", 22, function() app:push(app:collectionsPage()) end)
            app:roundButton(bb, 454, 31, 48, "opciones", 22, function() app:libraryMenu() end)
        end,
    }
end

local ORDERS = { { "recientes", "Recientes" }, { "titulo", "Título" }, { "autor", "Autor" } }

function App:libraryMenu()
    local view, order = get("sios_lib_view", "grid"), get("sios_lib_order", "recientes")
    local function setView(v)
        return function()
            save("sios_lib_view", v)
            self:tab("biblioteca")
        end
    end
    local order_name = "Recientes"
    local rows = {
        { label = "Seleccionar", icon = "m_seleccionar", off = true, check = false },
        { label = "Cuadrícula", icon = "m_cuadricula", check = view == "grid", tap = setView("grid"), sep = true },
        { label = "Lista", icon = "m_lista", check = view == "list", tap = setView("list") },
    }
    for i, o in ipairs(ORDERS) do
        if order == o[1] then order_name = o[2] end
        rows[#rows + 1] = { label = o[2], check = order == o[1], sep = i == 1, tap = function()
            save("sios_lib_order", o[1])
            self.data.books = nil
            self:current().scroll = 0
        end }
    end
    table.insert(rows, 4, { label = "Ordenar por…", right = order_name, off = true, sep = true, check = false })
    rows[5].sep = nil
    rows[#rows + 1] = { label = "Manual", check = false, off = true }
    rows[#rows + 1] = { label = "Quitar terminados", icon = "m_quitar", arrow = true, check = false, sep = true,
        tap = function() self:removeFinished() end }
    self:menu{ x = 632 - 96 - 268, y = 82, rows = rows }
end

function App:removeFinished()
    local done = {}
    for _, book in ipairs(self:books()) do
        if book.status == "complete" then done[#done + 1] = book.file end
    end
    if #done == 0 then
        return self:alert("No hay libros terminados", "Cuando termines uno podrás quitarlo desde aquí.")
    end
    self:alert("¿Quitar los terminados?",
        "Se borrará " .. #done .. (#done == 1 and " archivo" or " archivos")
        .. " de este Kindle. Tu avance y tus subrayados se conservan.", "Quitar", function()
        local failed = 0
        for _, file in ipairs(done) do
            -- Solo el archivo: la carpeta .sdr con el avance se queda.
            if os.remove(file) then
                pcall(function()
                    require("readcollection"):removeItem(file)
                    require("ui/widget/booklist").resetBookInfoCache(file)
                    require("readhistory"):fileDeleted(file)
                end)
            else
                failed = failed + 1
            end
        end
        self:invalidate()
        if failed > 0 then self:alert("No se pudo borrar", failed .. " archivo(s) siguen en el Kindle.") end
    end)
end

---------------------------------------------------------------- Menú de un libro

function App:setStatus(book, status)
    local util = require("apps/filemanager/filemanagerutil")
    local DocSettings = require("docsettings")
    local ds = DocSettings:open(book.file)
    local summary = ds:readSetting("summary") or {}
    summary.status = status
    util.saveSummary(ds, summary)
    pcall(function() require("ui/widget/booklist").setBookInfoCacheProperty(book.file, "status", status) end)
    self:invalidate()
end

-- Mueve un archivo conservando avance, historial y colecciones.
function App:moveBook(file, folder)
    local fm = self:fileManager()
    local dest = folder:gsub("/+$", "") .. "/" .. Datos.basename(file)
    if Datos.isFile(dest) then return self:alert("Ya existe", "Hay un archivo con ese nombre en la carpeta.") end
    if not fm:moveFile(file, dest) then return self:alert("No se pudo mover", Datos.basename(file)) end
    require("docsettings").updateLocation(file, dest)
    require("readhistory"):updateItem(file, dest)
    require("readcollection"):updateItem(file, dest)
    self:invalidate()
end

function App:collectionMenu(file)
    local rc = require("readcollection")
    local favorites = rc.default_collection_name or "favorites"
    local rows = {}
    local function add(label, name)
        local inside = rc:isFileInCollection(file, name) and true or false
        rows[#rows + 1] = { label = label, check = inside, tap = function()
            if inside then
                rc:removeItem(file, name)
            else
                Datos.addToCollection(file, name)
            end
            self:invalidate()
        end }
    end
    add("Favoritos", favorites)
    for i, name in ipairs(Datos.userCollections()) do
        if i > 8 then break end
        add(name, name)
    end
    rows[#rows + 1] = { label = "Nueva colección…", sep = true, check = false, tap = function()
        self:ask("Nueva colección", "", "Crear", function(name)
            Datos.addToCollection(file, name)
            self:invalidate()
        end)
    end }
    self:menu{ x = 173, y = 180, w = 286, rows = rows, dim = 0xC9 }
end

function App:bookMenu(book)
    local manga = Datos.mangaDir()
    local in_manga = manga and book.file:sub(1, #manga + 1) == manga .. "/"
    local favorite = Datos.isFavorite(book.file)
    local done = book.status == "complete"
    self:menu{
        x = 248, y = 150, w = 286, row_h = 48, dim = 0xC9,
        behind = function(app, bb)
            app:cover(bb, book.file, app:x(60), app:px(150), app:px(170), app:px(250),
                { r = 12, bg = 0xC9, title = book.title, author = book.author, shadow = true })
        end,
        tiles = {
            { icon = "t_compartir", label = "Compartir", off = true },
            { icon = "t_favorito", label = favorite and "Quitar fav." or "Favorito", tap = function()
                Datos.toggleFavorite(book.file)
                self:invalidate()
            end },
            { icon = "t_info", label = "Info", tap = function() self:push(self:infoPage(book.file)) end },
        },
        rows = {
            { label = done and "Marcar como no leído" or "Marcar como leído", icon = "m_leido",
                tap = function() self:setStatus(book, done and "reading" or "complete") end },
            { label = "Añadir a colección", icon = "m_coleccion", tap = function() self:collectionMenu(book.file) end },
            { label = "Mover a Mangas", icon = "m_mover", off = not manga or in_manga or false,
                tap = function() self:moveBook(book.file, manga) end },
            { label = "Eliminar", icon = "m_eliminar", sep = true, tap = function()
                self:alert("¿Eliminar este libro?", "«" .. book.title
                    .. "» se borrará de este Kindle junto con tu avance y tus subrayados.", "Eliminar", function()
                    self:fileManager():deleteFile(book.file, true)
                    self:invalidate()
                end)
            end },
        },
    }
end

---------------------------------------------------------------- Inicio

local function doneThisYear(books)
    local year, n = os.date("%Y"), 0
    for _, b in ipairs(books) do
        if b.status == "complete" and b.modified and b.modified:sub(1, 4) == year then n = n + 1 end
    end
    return n
end

local function band(app, bb, y, h)
    app:rect(bb, 0, app:px(y), app.W, app:px(h), 0xFF)
    local from = y + h * 0.55
    local steps = 8
    for i = 0, steps - 1 do
        app:rect(bb, 0, app:px(from + i * (y + h - from) / steps), app.W,
            app:px((y + h - from) / steps) + 1, floor(0xFF - (0xFF - 0xEF) * (i + 1) / steps))
    end
end

function App:homePage()
    return {
        bg = 0xFF, top = 90, tab = "inicio", clock_dy = 13,
        paint = function(app, bb, y)
            band(app, bb, y, 375)
            band(app, bb, y + 375, 290)
            -- Seguir leyendo: los dos últimos libros abiertos.
            local _, recent = Datos.history()
            local reading = {}
            for _, file in ipairs(recent) do
                local book = app:info_of(file)
                if book.status ~= "complete" then reading[#reading + 1] = book end
                if #reading == 2 then break end
            end
            heading(app, bb, "Seguir leyendo", 32, y + 24, function() app:tab("biblioteca") end)
            if #reading == 0 then
                empty(app, bb, y + 180, "Aún no has abierto un libro", "Elige uno en Biblioteca.")
            else
                local function slab(x, gray)
                    C.shadow(bb, app:x(x), app:px(y + 65), app:px(52), app:px(272), app:px(5), app:px(14), app:px(6), 0.2)
                    app:round(bb, app:x(x), app:px(y + 65), app:px(52), app:px(272), app:px(5), gray)
                end
                slab(-12, 0xBD)
                slab(592, 0x77)
                local x = #reading == 2 and 93 or 213
                for i, book in ipairs(reading) do
                    local bx = x + (i - 1) * 240
                    app:cover(bb, book.file, app:x(bx), app:px(y + 53), app:px(206), app:px(302),
                        { title = book.title, author = book.author, band = true, shadow = true, dark = i == 2 })
                    app:addHit(app:x(bx), app:px(y + 53), app:px(206), app:px(302),
                        function() app:tapBook(book) end, function() app:bookMenu(book) end)
                end
            end
            -- Añadidos hace poco.
            local newest = {}
            for _, b in ipairs(app:books()) do newest[#newest + 1] = b end
            table.sort(newest, function(a, b) return a.mtime > b.mtime end)
            heading(app, bb, "Añadidos hace poco", 32, y + 405, function() app:tab("biblioteca") end)
            app:text(bb, "Lo último que copiaste a tu Kindle.", app:x(32), app:px(y + 431), 15, { gray = 0x77 })
            for i = 1, min(4, #newest) do
                local book, bx = newest[i], 32 + (i - 1) * 138
                app:cover(bb, book.file, app:x(bx), app:px(y + 452), app:px(108), app:px(156),
                    { title = book.title, shadow = true, bg = 0xF7, band = true })
                app:addHit(app:x(bx), app:px(y + 452), app:px(108), app:px(156),
                    function() app:tapBook(book) end, function() app:bookMenu(book) end)
            end
            return 0
        end,
        head = function(app, bb)
            title(app, bb, "Inicio")
            -- Objetivo anual: cuántos terminaste de los que te propusiste.
            local done = doneThisYear(app:books())
            local goal = get("sios_year_goal", 5)
            local x, py, d = app:x(394), app:px(31), app:px(48)
            app:pane(bb, x, py, d, d, d / 2)
            local cx, cy = x + floor(d / 2), py + floor(d / 2)
            C.arc(bb, cx, cy, app:px(20), app:px(3), 0, 360, 0xC6)
            local part = min(1, done / goal)
            if part > 0 then C.arc(bb, cx, cy, app:px(20), app:px(3), -90, part >= 1 and 360 or part * 360, 0x00) end
            app:text(bb, tostring(done), cx, cy - app:px(4), 14, { weight = "Bold", align = "center" })
            app:text(bb, tostring(goal), cx, cy + app:px(11), 10, { weight = "Bold", align = "center" })
            app:addHit(x, py, d, d, function() app:push(app:goalsPage()) end)
            -- Perfil: la hoja Cuenta.
            local px2 = app:x(454)
            app:pane(bb, px2, py, d, d, d / 2)
            local mx = px2 + floor(d / 2)
            C.disc(bb, mx, cy, app:px(19), 0x8E)
            C.disc(bb, mx, cy - app:px(6), app:px(7), 0xFF)
            app:round(bb, mx - app:px(11), cy + app:px(3), app:px(22), app:px(11), app:px(7), 0xFF)
            app:addHit(px2, py, d, d, function() app:push(app:profilePage()) end)
        end,
    }
end

---------------------------------------------------------------- Mangas

local function stack(app, bb, serie, x, y, w, bg)
    local function slab(inset, top, gray, line)
        app:round(bb, app:x(x + inset), app:px(y + top), app:px(w - 2 * inset), app:px(30), app:px(8), gray,
            line and { line = line, bw = max(1, app:px(1)) } or nil)
    end
    slab(14, 0, 0xD0)
    slab(7, 5, 0xAA, 0xFF)
    local file = serie.files[serie.current] or serie.files[1]
    app:cover(bb, file, app:x(x), app:px(y + 11), app:px(w), app:px(185),
        { r = 10, bg = bg, title = serie.name, line = 0x88 })
end

function App:mangaMenu(kind)
    local view, order = get("sios_manga_view", "grid"), get("sios_manga_order", "titulo")
    local rows = {}
    local function option(label, key, value, current, icon)
        rows[#rows + 1] = { label = label, icon = icon, check = current == value, tap = function()
            save(key, value)
            self.data.series = nil
            self:tab("mangas")
        end }
    end
    if kind == "view" then
        option("Cuadrícula", "sios_manga_view", "grid", view, "m_cuadricula")
        option("Lista", "sios_manga_view", "list", view, "m_lista")
    else
        option("Título", "sios_manga_order", "titulo", order)
        option("Recientes", "sios_manga_order", "recientes", order)
    end
    self:menu{ x = 632 - 130 - 268, y = 68, rows = rows }
end

function App:mangaPage()
    local list_view = get("sios_manga_view", "grid") == "list"
    return {
        bg = 0xFF, top = 66, tab = "mangas", step = list_view and 500 or 504,
        paint = function(app, bb, y)
            app:text(bb, "Biblioteca", app:x(32), app:px(y + 21), 34, { weight = "Bold" })
            local series = app:series()
            if not series then
                empty(app, bb, y + 220, "No hay carpeta de mangas",
                    "Crea una llamada \"Mangas\" dentro de tu carpeta de libros.")
                return 0
            end
            if #series == 0 then
                empty(app, bb, y + 220, "La carpeta de mangas está vacía")
                return 0
            end
            local top = y + 55
            local w = (632 - 64 - 48) / 3
            for i, serie in ipairs(series) do
                local sub = #serie.files .. (#serie.files == 1 and " tomo" or " tomos") .. " · " .. serie.status
                if serie.status == "Nuevo" or serie.status == "Leído" then sub = serie.status end
                local function open() app:push(app:seriesPage(serie.path)) end
                if list_view then
                    local ry = top + (i - 1) * 100
                    if app:visible(ry, 100) then
                        app:cover(bb, serie.files[serie.current], app:x(32), app:px(ry + 8), app:px(56), app:px(84),
                            { title = serie.name })
                        app:text(bb, serie.name, app:x(106), app:px(ry + 38), 17, { weight = "SemiBold", max = 470 })
                        app:text(bb, sub, app:x(106), app:px(ry + 64), 13, { gray = 0x66, max = 470 })
                        app:rect(bb, app:x(106), app:px(ry + 99), app:x(600) - app:x(106), max(1, app:px(1)), 0xE0)
                        app:addHit(app:x(32), app:px(ry), app:px(568), app:px(100), open)
                    end
                else
                    local col, row = (i - 1) % 3, floor((i - 1) / 3)
                    local x, cy = 32 + col * (w + 24), top + row * 252
                    if app:visible(cy, 240) then
                        stack(app, bb, serie, x, cy, w, 0xFF)
                        app:text(bb, serie.name, app:x(x), app:px(cy + 211), 15, { weight = "SemiBold", max = w })
                        app:text(bb, sub, app:x(x), app:px(cy + 231), 13, { gray = 0x66, max = w })
                        app:addHit(app:x(x), app:px(cy), app:px(w), app:px(240), open)
                    end
                end
            end
            local rows = list_view and #series * 100 or math.ceil(#series / 3) * 252
            return 55 + rows + 8
        end,
        head = function(app, bb)
            app:capsule(bb, 394, 18, 44, 48, {
                { icon = "vista", fn = function() app:mangaMenu("view") end },
                { icon = "filtro", fn = function() app:mangaMenu("order") end },
            }, 4)
        end,
    }
end

function App:findSerie(path)
    for _, serie in ipairs(self:series() or {}) do
        if serie.path == path then return serie end
    end
end

function App:seriesPage(path)
    return {
        bg = 0xEF, top = 66, step = 408,
        paint = function(app, bb, y)
            local serie = app:findSerie(path)
            if not serie then
                empty(app, bb, y + 220, "Esta serie ya no está")
                return 0
            end
            local top = y + 4
            local current = serie.tomes[serie.current]
            if app:visible(top, 186) then
                app:cover(bb, serie.files[serie.current], app:x(32), app:px(top), app:px(132), app:px(186),
                    { r = 10, bg = 0xEF, title = serie.name, line = 0x88 })
                app:text(bb, serie.name, app:x(184), app:px(top + 86), 28, { weight = "Bold", max = 420 })
                local sub = #serie.files .. (#serie.files == 1 and " tomo" or " tomos")
                if get("inverse_reading_order", false) then sub = sub .. " · Se lee de derecha a izquierda" end
                app:text(bb, sub, app:x(184), app:px(top + 118), 15, { gray = 0x55, max = 420 })
                local label = serie.status == "Nuevo" and "Leer · Tomo 1"
                    or serie.status == "Leído" and "Releer · Tomo 1" or ("Seguir · Tomo " .. serie.current)
                local target = serie.status == "Leído" and serie.tomes[1] or current
                local bw = app:pt(app:width(label, 17, "SemiBold")) + 56
                app:pill(bb, 184, top + 138, bw, 48, label,
                    { fill = 0x11, ink = 0xFF, size = 17, fn = function() app:tapBook(target) end })
            end
            local card = top + 186 + 20
            local rows = math.ceil(#serie.tomes / 4)
            local card_h = 18 + rows * 204 - 14 + 16
            app:round(bb, app:x(16), app:px(card), app:px(600), app:px(card_h), app:px(26), 0xFF)
            local w = (600 - 36 - 54) / 4
            for i, tome in ipairs(serie.tomes) do
                local col, row = (i - 1) % 4, floor((i - 1) / 4)
                local x, ty = 34 + col * (w + 18), card + 18 + row * 204
                if app:visible(ty, 190) then
                    app:cover(bb, tome.file, app:x(x), app:px(ty), app:px(w), app:px(150),
                        { r = 8, title = tome.title, line = 0x88 })
                    local bx, by = app:x(x + 18), app:px(ty + 18)
                    C.disc(bb, bx, by, app:px(12), 0xFF)
                    app:text(bb, tostring(i), bx, by, 12, { weight = "Bold", align = "center" })
                    app:text(bb, "Tomo " .. i, app:x(x), app:px(ty + 163), 13, { weight = "SemiBold", max = w })
                    local status = tome.status == "complete" and "Leído" or Datos.statusText(tome)
                    app:text(bb, status, app:x(x), app:px(ty + 181), 12, { gray = 0x66, max = w })
                    app:addHit(app:x(x), app:px(ty), app:px(w), app:px(190),
                        function() app:tapBook(tome) end, function() app:bookMenu(tome) end)
                end
            end
            return card + card_h + 12 - y
        end,
        head = function(app, bb)
            app:roundButton(bb, 24, 18, 44, "atras", 22, function() app:back() end)
            local serie = app:findSerie(path)
            if not serie then return end
            local favorite = false
            for _, p in ipairs(Datos.favoriteFolders()) do favorite = favorite or p == path end
            local items = {
                { icon = "estrella", fn = serie.dir and function()
                    local added = Datos.toggleFavoriteFolder(path)
                    app:alert(added and "Añadida a Favoritos" or "Quitada de Favoritos",
                        added and "La carpeta aparece en Archivos, en Favoritos." or "")
                end or nil },
                { icon = "puntos", fn = function() app:seriesMenu(serie) end },
            }
            app:capsule(bb, 394, 18, 44, 48, items, 4)
            -- La estrella marcada se rellena.
            if favorite then
                app:rect(bb, app:x(417.4), app:px(32.8), app:px(9.2), app:px(11), 0x00)
            end
        end,
    }
end

function App:seriesMenu(serie)
    local function mark(status)
        return function()
            for _, tome in ipairs(serie.tomes) do self:setStatus(tome, status) end
        end
    end
    local rows = {
        { label = "Marcar todo como leído", icon = "m_leido", tap = mark("complete") },
        { label = "Marcar todo como no leído", icon = "m_seleccionar", tap = mark("reading") },
    }
    if serie.dir then
        rows[#rows + 1] = { label = "Ver en Archivos", icon = "v_iconos", sep = true, tap = function()
            self:leaveToFiles(serie.path)
        end }
    end
    self:menu{ x = 632 - 130 - 268, y = 68, w = 288, rows = rows }
end

function App:leaveToFiles(path)
    local dir = self.plugin_dir
    self.leaving = true  -- se abre otra app: el inicio no necesita rehacerse
    self:close()
    require("ink/archivos").show(dir, { folder = path })
end

---------------------------------------------------------------- Buscar

local function matches(book, query, scope)
    local hay
    if scope == 2 then hay = book.title or ""
    elseif scope == 3 then hay = book.author or ""
    else hay = (book.title .. " " .. (book.author or "") .. " " .. book.name) end
    hay = hay:lower()
    for word in query:lower():gmatch("%S+") do
        if not hay:find(word, 1, true) then return false end
    end
    return true
end

function App:search(query, scope)
    local recent = get("sios_recent_searches", {})
    for i = #recent, 1, -1 do if recent[i] == query then table.remove(recent, i) end end
    table.insert(recent, 1, query)
    while #recent > 4 do table.remove(recent) end
    save("sios_recent_searches", recent)
    self.query, self.scope = query, scope or 1
    self:current().scroll = 0
end

function App:searchPage()
    return {
        bg = 0xFF, top = 90, tab = "buscar", clock_dy = 13, step = 500,
        paint = function(app, bb, y)
            local fy = y + 4
            if app:visible(fy, 48) then
                app:round(bb, app:x(32), app:px(fy), app:px(568), app:px(48), app:px(24), 0xEF)
                local mid = app:px(fy + 24)
                app:icon(bb, "lupa", app:x(61), mid, 22, nil, 0x77)
                app:text(bb, app.query or "Tu biblioteca", app:x(84), mid, 17,
                    { gray = app.query and 0x00 or 0x77, max = 440 })
                if app.query then
                    app:icon(bb, "cerrar", app:x(571), mid, 18, nil, 0x77)
                else
                    app:icon(bb, "micro", app:x(571), mid, 22, nil, 0x77)
                end
                app:addHit(app:x(32), app:px(fy), app:px(520), app:px(48), function()
                    app:ask("Buscar en la biblioteca", app.query or "", "Buscar", function(q, scope) app:search(q, scope) end,
                        { window = true, description = "Escribe el título o el autor del libro.",
                          scopes = { "Todo", "Título", "Autor" }, scope = app.scope })
                end)
                if app.query then
                    app:addHit(app:x(550), app:px(fy), app:px(50), app:px(48), function()
                        app.query = nil
                        app:refresh("ui")
                    end)
                end
            end
            -- Libros y tomos de manga.
            local all = {}
            for _, b in ipairs(app:books()) do all[#all + 1] = b end
            local found, label = {}, "Descubrir"
            if app.query then
                label = "Resultados"
                local manga = Datos.mangaDir()
                for _, b in ipairs(all) do
                    if matches(b, app.query, app.scope) then found[#found + 1] = b end
                end
                if manga then
                    if not app.data.manga_scan then app.data.manga_scan = Datos.scan(manga) end
                    for _, item in ipairs(app.data.manga_scan) do
                        local b = app:info_of(item.path)
                        if matches(b, app.query, app.scope) then found[#found + 1] = b end
                    end
                end
            else
                -- Descubrir: lo que todavía no has empezado.
                for _, b in ipairs(all) do
                    if b.status == "new" then found[#found + 1] = b end
                    if #found == 3 then break end
                end
            end
            local hy = y + 4 + 48 + 20
            app:text(bb, label, app:x(32), app:px(hy + 16), 26, { weight = "Serif" })
            app:rect(bb, app:x(32), app:px(hy + 42), app:px(568), max(1, app:px(1)), 0xE8)
            local bottom = app:rows(bb, found, hy + 43)
            if #found == 0 then
                app:text(bb, app.query and "Sin resultados" or "No hay libros sin empezar",
                    app:x(32), app:px(hy + 76), 16, { gray = 0x66 })
                bottom = hy + 110
            end
            local recent = get("sios_recent_searches", {})
            if not app.query and #recent > 0 then
                app:text(bb, "Búsquedas recientes", app:x(32), app:px(bottom + 36), 22, { weight = "Serif" })
                for i, q in ipairs(recent) do
                    local ry = bottom + 60 + (i - 1) * 44
                    app:icon(bb, "reloj", app:x(42), app:px(ry + 22), 20, nil, 0x77)
                    app:text(bb, q, app:x(66), app:px(ry + 22), 17, { max = 520 })
                    app:rect(bb, app:x(66), app:px(ry + 43), app:x(600) - app:x(66), max(1, app:px(1)), 0xE8)
                    app:addHit(app:x(32), app:px(ry), app:px(568), app:px(44), function()
                        app:search(q)
                        app:refresh("ui")
                    end)
                end
                bottom = bottom + 60 + #recent * 44
            end
            return bottom + 12 - y
        end,
        head = function(app, bb) title(app, bb, "Buscar") end,
    }
end

---------------------------------------------------------------- Colecciones

function App:collectionFilesOf(id)
    local books = {}
    if id == "porleer" or id == "terminados" or id == "libros" or id == "pdf" then
        for _, b in ipairs(self:books()) do
            if (id == "porleer" and b.status == "new") or (id == "terminados" and b.status == "complete")
                    or (id == "libros" and not b.pdf) or (id == "pdf" and b.pdf) then
                books[#books + 1] = b
            end
        end
    elseif id == "favoritos" then
        books = self:booksOf(Datos.collectionFiles())
    elseif id == "recientes" then
        local _, recent = Datos.history()
        for i = 1, min(30, #recent) do books[i] = self:info_of(recent[i]) end
    else
        books = self:booksOf(Datos.collectionFiles((id:gsub("^c:", ""))))
    end
    return books
end

function App:shelfPage(label, id)
    return {
        bg = 0xFF, top = 90, step = 604, clock_dy = 13,
        paint = function(app, bb, y)
            local books = app:collectionFilesOf(id)
            if #books == 0 then
                empty(app, bb, y + 220, "No hay nada aquí todavía")
                return 0
            end
            return app:shelf(bb, books, y, get("sios_lib_view", "grid") == "list")
        end,
        head = function(app, bb)
            app:roundButton(bb, 24, 31, 48, "atras", 22, function() app:back() end)
            app:text(bb, label, app:x(88), app:px(55), 30, { weight = "Serif", max = 400 })
        end,
    }
end

local SHELVES = {
    { "porleer", "Por leer", "c_porleer" }, { "terminados", "Terminados", "c_terminados" },
    { "libros", "Libros", "c_libros" }, { "mangas", "Mangas", "c_mangas", 28, 21 },
    { "pdf", "Archivos PDF", "c_pdf" }, { "favoritos", "Favoritos", "c_favoritos" },
    { "recientes", "Recientes", "c_recientes" },
}

function App:collectionsPage()
    return {
        bg = 0xCF, top = 144, head_bg = 0xCF, step = 416,
        paint = function(app, bb, y)
            app:round(bb, app:x(6), app:px(70), app:px(620), app.H, app:px(38), 0xDD)
            local rows = {}
            for _, s in ipairs(SHELVES) do
                rows[#rows + 1] = { id = s[1], label = s[2], icon = s[3], w = s[4], h = s[5] }
            end
            for _, name in ipairs(Datos.userCollections()) do
                rows[#rows + 1] = { id = "c:" .. name, label = name, icon = "c_libros" }
            end
            local top = y + 2
            app:round(bb, app:x(24), app:px(top), app:px(584), app:px(#rows * 52), app:px(28), 0xFF)
            for i, row in ipairs(rows) do
                local ry = top + (i - 1) * 52
                if app:visible(ry, 52) then
                    local mid = app:px(ry + 26)
                    app:icon(bb, row.icon, app:x(56), mid, row.w or 26, row.h or 26)
                    app:text(bb, row.label, app:x(84), mid, 17, { max = 420 })
                    local n
                    if row.id == "mangas" then
                        n = #(app:series() or {})
                    else
                        n = #app:collectionFilesOf(row.id)
                    end
                    app:text(bb, (app.editing and row.id:match("^c:")) and "Cambiar" or tostring(n), app:x(562), mid, 17,
                        { gray = 0x77, align = "right" })
                    app:icon(bb, "chevron", app:x(580), mid, 16, nil, 0xA8)
                    if i < #rows then
                        app:rect(bb, app:x(84), app:px(ry + 51), app:x(588) - app:x(84), max(1, app:px(1)), 0xE2)
                    end
                    app:addHit(app:x(24), app:px(ry), app:px(584), app:px(52), function()
                        local own = row.id:match("^c:(.*)")
                        if app.editing and own then return app:editCollection(own) end
                        if app.editing then return end
                        if row.id == "mangas" then app:tab("mangas") else app:push(app:shelfPage(row.label, row.id)) end
                    end)
                end
            end
            local ny = top + #rows * 52 + 20
            app:round(bb, app:x(24), app:px(ny), app:px(584), app:px(52), app:px(26), 0xFF)
            app:icon(bb, "c_nueva", app:x(56), app:px(ny + 26), 26)
            app:text(bb, "Nueva colección…", app:x(84), app:px(ny + 26), 17)
            app:addHit(app:x(24), app:px(ny), app:px(584), app:px(52), function()
                app:ask("Nueva colección", "", "Crear", function(name)
                    if not Datos.newCollection(name) then app:alert("Ya existe", "Elige otro nombre.") end
                end)
            end)
            return ny + 52 + 20 - y
        end,
        head = function(app, bb)
            -- La hoja empieza en 70: la barra no puede tapar su borde.
            app:round(bb, app:x(6), app:px(70), app:px(620), app:px(74), app:px(37), 0xDD)
            app:rect(bb, app:x(6), app:px(108), app:px(620), app:px(144) - app:px(108), 0xDD)
            app:text(bb, "Colecciones", app:x(38), app:px(110), 21, { weight = "Serif" })
            app:pane(bb, app:x(460), app:px(86), app:px(86), app:px(48), app:px(24))
            app:text(bb, app.editing and "Listo" or "Editar", app:x(503), app:px(110), 17,
                { weight = "SemiBold", align = "center" })
            app:addHit(app:x(460), app:px(86), app:px(86), app:px(48), function()
                app.editing = not app.editing
                app:refresh("ui")
            end)
            app:roundButton(bb, 560, 86, 48, "cerrar", 22, function()
                app.editing = nil
                app:back()
            end)
        end,
    }
end

-- Solo las colecciones propias se renombran o borran.
function App:editCollection(name)
    local function apply(fn)
        local rc = require("readcollection")
        fn(rc)
        rc:write()
        self:invalidate()
        self:refresh("full")
    end
    self:menu{ x = 182, y = 300, rows = {
        { label = "Renombrar", check = false, tap = function()
            self:ask("Renombrar colección", name, "Guardar", function(new)
                apply(function(rc)
                    if not rc.coll[new] then rc:renameCollection(name, new) end
                end)
            end)
        end },
        { label = "Eliminar colección", icon = "m_eliminar", check = false, sep = true, tap = function()
            require("ink/dialogos").confirm{ title = "¿Eliminar «" .. name .. "»?",
                text = "Los libros no se borran.", ok = "Eliminar", destructive = true,
                fn = function() apply(function(rc) rc:removeCollection(name) end) end }
        end },
    } }
end

---------------------------------------------------------------- Entrada

function App:tabPage(id)
    if id == "inicio" then return self:homePage() end
    if id == "mangas" then return self:mangaPage() end
    if id == "buscar" then return self:searchPage() end
    return self:libraryPage()
end

require("ink/lectura")(App)

-- where: "inicio" | "biblioteca" | "mangas" | "buscar" | "colecciones" | "actividad"
function M.show(plugin_dir, where)
    -- Una ventana vieja que quedó anotada pero ya se cerró no debe impedir abrir otra.
    if M.current and not M.current.closed then return true end
    M.current = nil
    local ok, res = pcall(function()
        -- Solo la hoja de información de un libro: al cerrarla se vuelve a lo anterior.
        if type(where) == "table" then
            return App:new{ plugin_dir = plugin_dir, first_page = App.infoPage(App, where.info), data = {} }
        end
        local collections, activity = where == "colecciones", where == "actividad"
        local id = (collections or activity or not where) and "biblioteca" or where
        local first = App.tabPage(App, id)
        local app = App:new{ plugin_dir = plugin_dir, first_page = first, data = {} }
        if collections then app:push(app:collectionsPage(), true) end
        if activity then app:push(app:activityPage(), true) end
        return app
    end)
    if not ok then
        logger.warn("ink libros:", res)
        require("ink/dialogos").fallo("No se pudo abrir Libros", res)
        return false
    end
    M.current = res
    require("ui/uimanager"):show(res, "full")
    return true
end

pcall(function() require("ink/registro").wrap(M, "show", "libros.abrir", 0) end)
require("ink/guard").widget(M.App, "libros")
return M
