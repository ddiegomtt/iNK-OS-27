-- La app "Archivos" de iNK: Explorar, Recientes, Favoritos y carpetas, con las
-- medidas del lienzo de diseño (puntos sobre 632 x 840).

local Blitbuffer = require("ffi/blitbuffer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Base = require("ink/app_base")
local Datos = require("ink/datos_libros")
local Lienzo = require("ink/lienzo")

local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)

local M = {}

local App = Base:extend{
    name = "sios_archivos",
}
M.App = App
App.module = M

App.tabs = {
    { id = "recientes", label = "Recientes", icon = "tab_recientes" },
    { id = "favoritos", label = "Favoritos", icon = "tab_favoritos" },
    { id = "explorar", label = "Explorar", icon = "tab_explorar" },
}

local function get(key, default)
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end

local function save(key, v) G_reader_settings:saveSetting(key, v) end

local function event(name) return require("ui/event"):new(name) end

local function join(dir, name) return dir:gsub("/+$", "") .. "/" .. name end

local function folderName(path)
    if path == Datos.rootDir() then return "En mi Kindle" end
    return Datos.basename(path)
end

---------------------------------------------------------------- Datos

function App:invalidate() self.data = {} end

function App:listing(path)
    self.data.lists = self.data.lists or {}
    local list = self.data.lists[path]
    if not list then
        list = Datos.list(path)
        local order = get("sios_files_order", "nombre")
        if order ~= "nombre" then
            table.sort(list, function(a, b)
                if a.dir ~= b.dir then return a.dir end
                if order == "fecha" and a.mtime ~= b.mtime then return a.mtime > b.mtime end
                if order == "tamano" and a.size ~= b.size then return a.size > b.size end
                if order == "tipo" and Datos.ext(a.name) ~= Datos.ext(b.name) then
                    return Datos.ext(a.name) < Datos.ext(b.name)
                end
                return Datos.natural(a.name) < Datos.natural(b.name)
            end)
        end
        self.data.lists[path] = list
    end
    return list
end

function App:render(bb)
    if self.volatile or not self.data then self:invalidate() end
    return Base.render(self, bb)
end

local function item(path)
    local lfs = require("libs/libkoreader-lfs")
    local a = lfs.attributes(path) or {}
    return { path = path, name = Datos.basename(path), dir = a.mode == "directory",
        size = a.size or 0, mtime = a.modification or 0 }
end

---------------------------------------------------------------- Navegación

function App:push(page, quiet)
    self.forward = {}
    Base.push(self, page, quiet)
end

function App:back()
    if #self.stack <= 1 then return self:close() end
    self.forward = self.forward or {}
    self.forward[#self.forward + 1] = table.remove(self.stack)
    self:slide("right")
end

function App:goForward()
    local entry = self.forward and table.remove(self.forward)
    if entry then
        self.stack[#self.stack + 1] = entry
        self:slide("left")
    end
end

function App:tab(id)
    self.forward = {}
    Base.tab(self, id)
end

function App:openItem(it)
    if it.dir then
        self:push(self:folderPage(it.path))
    elseif Datos.isBook(it.name) then
        self:openBook(it.path)
    else
        self:info("KOReader no puede abrir este tipo de archivo.")
    end
end

---------------------------------------------------------------- Piezas

local function searchField(app, bb, y, fill, query, fn)
    if not app:visible(y, 44) then return end
    app:round(bb, app:x(24), app:px(y), app:px(584), app:px(44), app:px(22), fill)
    local mid = app:px(y + 22)
    app:icon(bb, "lupa", app:x(51), mid, 21, nil, 0x77)
    app:text(bb, query or "Buscar", app:x(72), mid, 17, { gray = query and 0x00 or 0x77, max = 480 })
    app:icon(bb, "micro", app:x(581), mid, 21, nil, 0x77)
    app:addHit(app:x(24), app:px(y), app:px(584), app:px(44), fn)
end

-- Nombre en una o dos líneas centradas (los nombres de archivo no traen espacios
-- donde conviene, así que también se parte por letras).
local function nameLines(app, name, w)
    local function fits(s) return app:width(s, 15, "Regular") <= app:px(w) end
    if fits(name) then return { name } end
    local chars = {}
    for c in name:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = c end
    local cut, space = 1, nil
    for i = 1, #chars do
        if not fits(table.concat(chars, "", 1, i)) then break end
        cut = i
        if chars[i] == " " then space = i end
    end
    if space and space > cut / 2 then cut = space end
    return { (table.concat(chars, "", 1, cut):gsub("%s+$", "")), (table.concat(chars, "", cut + 1):gsub("^%s+", "")) }
end

local function folderIcon(name)
    local n = name:lower()
    local map = { libros = "libros", books = "libros", mangas = "mangas", manga = "mangas", documents = "documentos",
        documentos = "documentos", downloads = "descargas", descargas = "descargas", screenshots = "capturas",
        capturas = "capturas", dictionaries = "diccionarios", diccionarios = "diccionarios", dict = "diccionarios" }
    return map[n] and ("carpeta_" .. map[n]) or "carpeta"
end

function App:thumb(bb, it, cx, y)
    if it.dir then
        self:icon(bb, folderIcon(it.name), self:x(cx), self:px(y + 120 - 41), 104, 82)
    elseif Datos.isBook(it.name) then
        self:cover(bb, it.path, self:x(cx - 40), self:px(y + 4), self:px(80), self:px(116),
            { title = Datos.stem(it.name) })
    else
        local x, py, w, h = self:x(cx - 42), self:px(y + 4), self:px(84), self:px(116)
        self:round(bb, x, py, w, h, self:px(6), 0xF7, { line = 0xC8, bw = max(1, self:px(1)) })
        self:text(bb, Datos.ext(it.name):upper(), self:x(cx), py + floor(h / 2), 15,
            { weight = "Bold", gray = 0x77, align = "center", max = 70 })
    end
end

function App:detail(it)
    if it.dir then
        local n = #self:listing(it.path)
        return n .. (n == 1 and " elemento" or " elementos")
    end
    return Datos.sizeText(it.size)
end

-- Cuadrícula o lista de archivos. Devuelve dónde termina (puntos).
function App:files(bb, items, y, o)
    o = o or {}
    local list_view = get("sios_files_view", "grid") == "list"
    local pitch = list_view and 76 or 204
    for i, it in ipairs(items) do
        local col, row = (i - 1) % 3, floor((i - 1) / 3)
        local ry = y + (list_view and (i - 1) or row) * pitch
        if self:visible(ry, pitch) then
            local open = function() self:openItem(it) end
            local hold = function() self:itemMenu(it) end
            if list_view then
                local mid = self:px(ry + 38)
                if it.dir then
                    self:icon(bb, folderIcon(it.name), self:x(58), mid, 56, 44)
                elseif Datos.isBook(it.name) then
                    self:cover(bb, it.path, self:x(36), self:px(ry + 6), self:px(44), self:px(64),
                        { title = Datos.stem(it.name), r = 4 })
                else
                    self:round(bb, self:x(36), self:px(ry + 6), self:px(44), self:px(64), self:px(4), 0xE6)
                end
                self:text(bb, it.name, self:x(100), self:px(ry + 28), 17, { max = 440 })
                self:text(bb, Datos.dateText(it.mtime) .. " · " .. self:detail(it), self:x(100), self:px(ry + 52), 13,
                    { gray = 0x77, max = 440 })
                self:rect(bb, self:x(100), self:px(ry + 75), self:x(608) - self:x(100), max(1, self:px(1)), 0xE2)
                self:icon(bb, "puntos", self:x(586), mid, 20, nil, 0x77)
                self:addHit(self:x(24), self:px(ry), self:px(540), self:px(pitch), open, hold)
                self:addHit(self:x(564), self:px(ry), self:px(44), self:px(pitch), hold)
            else
                local cx = 24 + col * (584 / 3) + 584 / 6
                self:thumb(bb, it, cx, ry)
                local lines = it.dir and { it.name } or nameLines(self, it.name, 170)
                local ty = ry + 128
                for n, line in ipairs(lines) do
                    self:text(bb, line, self:x(cx), self:px(ty + 9 + (n - 1) * 19), 15, { align = "center", max = 170 })
                end
                ty = ty + #lines * 19
                local second = it.dir and self:detail(it) or Datos.dateText(it.mtime)
                self:text(bb, second, self:x(cx), self:px(ty + 9), 13, { gray = 0x77, align = "center", max = 170 })
                if not it.dir then
                    self:text(bb, o.where and "En mi Kindle" or self:detail(it), self:x(cx), self:px(ty + 26), 13,
                        { gray = 0x77, align = "center", max = 170 })
                end
                self:addHit(self:x(cx - 90), self:px(ry), self:px(180), self:px(pitch - 8), open, hold)
                if o.dots then
                    local right = 24 + (col + 1) * (584 / 3) - 4
                    self:icon(bb, "puntos", self:x(right - 17), self:px(ry + 17), 20, nil, 0x77)
                    self:addHit(self:x(right - 38), self:px(ry), self:px(42), self:px(42), hold)
                end
            end
        end
    end
    local rows = list_view and #items or math.ceil(#items / 3)
    return y + rows * pitch
end

local function empty(app, bb, y, text)
    app:text(bb, text, floor(app.W / 2), app:px(y), 20, { weight = "Bold", align = "center", max = 560 })
end

local function elements(app, bb, n, y)
    app:text(bb, n .. (n == 1 and " elemento" or " elementos"), floor(app.W / 2), app:px(y), 15,
        { weight = "Bold", align = "center" })
end

---------------------------------------------------------------- Acciones

function App:rename(it)
    self:ask(it.dir and "Renombrar carpeta" or "Renombrar archivo", it.name, "Renombrar", function(name)
        if name == it.name then return end
        if name:find("/", 1, true) or name:sub(1, 1) == "." then
            return self:alert("Nombre no válido", "No uses \"/\" ni empieces con un punto.")
        end
        local dest = join(Datos.dirname(it.path), name)
        if Datos.isFile(dest) or Datos.isDir(dest) then return self:alert("Ya existe", "Elige otro nombre.") end
        self:fileManager():renameFile(it.path, name, not it.dir)
        self:invalidate()
    end)
end

function App:duplicate(it)
    local stem, ext = it.name:match("^(.*)(%.[%w]+)$")
    if not stem or it.dir then stem, ext = it.name, "" end
    local dir, dest = Datos.dirname(it.path), nil
    for i = 1, 20 do
        dest = join(dir, stem .. (i == 1 and " copia" or (" copia " .. i)) .. ext)
        if not (Datos.isFile(dest) or Datos.isDir(dest)) then break end
        dest = nil
    end
    if not dest then return self:alert("No se pudo duplicar", "Ya hay demasiadas copias.") end
    if not self:fileManager():copyRecursive(it.path, dest) then return self:alert("No se pudo duplicar", it.name) end
    if not it.dir then require("docsettings").updateLocation(it.path, dest, true) end
    self:invalidate()
end

function App:wrapInFolder(it)
    self:ask("Nombre de la carpeta nueva", Datos.stem(it.name), "Crear", function(name)
        if name:find("/", 1, true) or name:sub(1, 1) == "." then
            return self:alert("Nombre no válido", "No uses \"/\" ni empieces con un punto.")
        end
        local folder = join(Datos.dirname(it.path), name)
        if Datos.isFile(folder) or Datos.isDir(folder) then return self:alert("Ya existe", "Elige otro nombre.") end
        if not require("util").makePath(folder) then return self:alert("No se pudo crear la carpeta", name) end
        local fm = self:fileManager()
        fm:cutFile(it.path)
        fm:pasteFileFromClipboard(folder)
        self:invalidate()
    end)
end

function App:newFolder(dir)
    self:ask("Nueva carpeta", "", "Crear", function(name)
        if name:find("/", 1, true) or name:sub(1, 1) == "." then
            return self:alert("Nombre no válido", "No uses \"/\" ni empieces con un punto.")
        end
        if not require("util").makePath(join(dir, name)) then return self:alert("No se pudo crear la carpeta", name) end
        self:invalidate()
    end)
end

function App:paste(dir)
    local fm = self:fileManager()
    self.volatile = true  -- KOReader puede preguntar si reemplaza.
    fm:pasteFileFromClipboard(dir)
    self:invalidate()
end

function App:copy(it, move)
    local fm = self:fileManager()
    if move then fm:cutFile(it.path) else fm:copyFile(it.path) end
    self:alert(move and "Listo para transferir" or "Copiado",
        "Abre la carpeta de destino, toca ··· y elige \"Pegar\".")
end

function App:delete(it)
    self:alert(it.dir and "¿Eliminar la carpeta?" or "¿Eliminar el archivo?",
        "«" .. it.name .. "» " .. (it.dir and "y todo lo que contiene se borrarán" or "se borrará")
        .. " de este Kindle. No se puede deshacer.", "Eliminar", function()
        self:fileManager():deleteFile(it.path, not it.dir)
        self:invalidate()
    end)
end

function App:properties(it)
    if not it.dir and Datos.isBook(it.name) then
        return require("ink/libros").show(self.plugin_dir, { info = it.path })
    end
    self:alert(it.name, (it.dir and ("Carpeta · " .. self:detail(it)) or Datos.sizeText(it.size))
        .. " · Modificado el " .. Datos.dateText(it.mtime) .. " · " .. Datos.dirname(it.path))
end

function App:addToCollection(file)
    local rc = require("readcollection")
    local favorites = rc.default_collection_name or "favorites"
    local rows = {}
    local function add(label, name)
        local inside = rc:isFileInCollection(file, name) and true or false
        rows[#rows + 1] = { label = label, check = inside, tap = function()
            if inside then rc:removeItem(file, name) else Datos.addToCollection(file, name) end
            self:invalidate()
        end }
    end
    add("Favoritos", favorites)
    for i, name in ipairs(Datos.userCollections()) do
        if i > 8 then break end
        add(name, name)
    end
    rows[#rows + 1] = { label = "Nueva colección…", sep = true, check = false, tap = function()
        self:ask("Nueva colección", "", "Crear", function(name) Datos.addToCollection(file, name) end)
    end }
    self:menu{ x = 173, y = 180, w = 286, rows = rows, dim = 0xCC }
end

function App:itemMenu(it)
    local book = not it.dir and Datos.isBook(it.name)
    local favorite
    if it.dir then
        for _, p in ipairs(Datos.favoriteFolders()) do favorite = favorite or p == it.path end
    else
        favorite = Datos.isFavorite(it.path)
    end
    local rows = { { label = "Abrir", icon = "a_abrir", tap = function() self:openItem(it) end } }
    if book then
        rows[#rows + 1] = { label = "Abrir con", icon = "a_abrircon", arrow = true, tap = function()
            self:leave(function(fm) fm:showOpenWithDialog(it.path) end)
        end }
    end
    rows[#rows + 1] = { label = "Obtener información", icon = "a_info", sep = true,
        tap = function() self:properties(it) end }
    rows[#rows + 1] = { label = "Renombrar", icon = "a_renombrar", tap = function() self:rename(it) end }
    rows[#rows + 1] = { label = "Duplicar", icon = "a_duplicar", tap = function() self:duplicate(it) end }
    if not it.dir then
        rows[#rows + 1] = { label = "Nueva carpeta con elemento", icon = "a_nuevacarpeta",
            tap = function() self:wrapInFolder(it) end }
        rows[#rows + 1] = { label = "Añadir a colección", icon = "a_coleccion", sep = true,
            tap = function() self:addToCollection(it.path) end }
        if book then
            rows[#rows + 1] = { label = "Marcar como terminado", icon = "a_terminado", tap = function()
                local DocSettings = require("docsettings")
                local ds = DocSettings:open(it.path)
                local summary = ds:readSetting("summary") or {}
                summary.status = "complete"
                require("apps/filemanager/filemanagerutil").saveSummary(ds, summary)
                pcall(function() require("ui/widget/booklist").setBookInfoCacheProperty(it.path, "status", "complete") end)
            end }
        end
    end
    rows[#rows + 1] = { label = "Eliminar", icon = "a_eliminar", sep = true, tap = function() self:delete(it) end }
    local tall = self:menuHeight({ rows = rows, tiles = {} })
    local y = min(304, self:pt(self.H) - tall - 16)
    self:menu{
        x = 66, y = y, w = 292, rows = rows, dim = 0xCC,
        behind = y >= 280 and function(app, bb)
            app:thumb(bb, it, 128, y - 140)
        end or nil,
        tiles = {
            { icon = "t_copiar", label = "Copiar", tap = function() self:copy(it) end },
            { icon = "t_transferir", label = "Transferir", tap = function() self:copy(it, true) end },
            { icon = "t_favorito2", label = favorite and "Quitar fav." or "Favorito", tap = function()
                if it.dir then Datos.toggleFavoriteFolder(it.path) else Datos.toggleFavorite(it.path) end
                self:invalidate()
            end },
        },
    }
end

-- Menú del nombre de la carpeta.
function App:titleMenu(path)
    local it = item(path)
    local root = path == Datos.rootDir()
    local rows = {
        { label = "Renombrar", icon = "a_renombrar", off = root, tap = function()
            -- La carpeta abierta cambia de nombre: se vuelve a la anterior.
            self:back()
            self:rename(it)
        end },
        { label = "Copiar", icon = "f_copiar", off = root, tap = function() self:copy(it) end },
        { label = "Transferir", icon = "f_transferir", off = root, tap = function() self:copy(it, true) end },
        { label = "Obtener información", icon = "a_info", tap = function() self:properties(it) end },
        { label = "Usar como carpeta de inicio", icon = "f_inicio", sep = true,
            check = nil, tap = function()
                save("home_dir", path)
                self:alert("Carpeta de inicio", "Ahora tus libros se leen desde «" .. folderName(path) .. "».")
            end },
    }
    self:menu{ x = 166, y = 62, w = 300, rows = rows }
end

function App:viewMenu(path)
    local view, order = get("sios_files_view", "grid"), get("sios_files_order", "nombre")
    local rows = {
        { label = "Seleccionar", icon = "m_seleccionar", off = true, check = false },
        { label = "Nueva carpeta", icon = "v_nuevacarpeta", check = false, off = not path,
            tap = function() self:newFolder(path) end },
        { label = "Conectar al servidor", icon = "v_servidor", check = false, tap = function() self:cloud() end },
    }
    local fm = require("apps/filemanager/filemanager").instance
    if path and fm and fm.clipboard then
        local name = Datos.basename(fm.clipboard)
        rows[#rows + 1] = { label = "Pegar «" .. name .. "»", icon = "f_copiar", check = false,
            tap = function() self:paste(path) end }
    end
    local function option(label, key, value, current, icon, sep)
        rows[#rows + 1] = { label = label, icon = icon, check = current == value, sep = sep, tap = function()
            save(key, value)
            self:invalidate()
        end }
    end
    option("Íconos", "sios_files_view", "grid", view, "v_iconos", true)
    option("Lista", "sios_files_view", "list", view, "v_lista")
    option("Nombre", "sios_files_order", "nombre", order, nil, true)
    option("Tipo", "sios_files_order", "tipo", order)
    option("Fecha", "sios_files_order", "fecha", order)
    rows[#rows].right = "Nuevos primero"
    option("Tamaño", "sios_files_order", "tamano", order)
    rows[#rows + 1] = { label = "Opciones de visualización", check = false, off = true, sep = true }
    self:menu{ x = 632 - 96 - 268, y = 20, rows = rows, row_h = 42 }
end

function App:cloud()
    self:leave(function(fm)
        if fm.cloudstorage and fm.cloudstorage.onShowCloudStorageList then
            fm:handleEvent(event("ShowCloudStorageList"))
        else
            fm:handleEvent(event("ShowCloudStorage"))
        end
    end)
end

function App:calibre(start)
    local fm = self:fileManager()
    if not fm.calibre then return self:alert("Calibre", "Activa el complemento \"Calibre\" en Ajustes > Apps.") end
    self.volatile = true
    fm:handleEvent(event(start and "StartWirelessConnection" or "CloseWirelessConnection"))
end

---------------------------------------------------------------- Explorar

local function section(app, bb, y, label, key)
    local closed = app.collapsed[key]
    app:text(bb, label, app:x(44), app:px(y + 13), 20, { weight = "Bold" })
    local cx, cy = app:x(579), app:px(y + 13)
    C.disc(bb, cx, cy, app:px(9), 0x77)
    local points = closed and { { 10, 7 }, { 15, 12 }, { 10, 17 } } or { { 7, 10 }, { 12, 15 }, { 17, 10 } }
    local d = app:px(14)
    app:glyph(bb, points, cx - floor(d / 2), cy - floor(d / 2), 14, 3.4, 0xFF)
    app:addHit(app:x(24), app:px(y - 6), app:px(584), app:px(38), function()
        app.collapsed[key] = not closed
        app:refresh("ui")
    end)
    return y + 34
end

local function card(app, bb, y, rows)
    local h = 0
    for _, r in ipairs(rows) do h = h + (r.sub and 62 or 52) end
    app:round(bb, app:x(24), app:px(y), app:px(584), app:px(h), app:px(28), 0xFF)
    for i, r in ipairs(rows) do
        local rh = r.sub and 62 or 52
        if app:visible(y, rh) then
            local mid = app:px(y + rh / 2)
            app:icon(bb, r.icon, app:x(56), mid, 26)
            if r.sub then
                app:text(bb, r.label, app:x(84), app:px(y + 22), 17, { max = 440 })
                app:text(bb, r.sub, app:x(84), app:px(y + 43), 13, { gray = 0x77, max = 440 })
            else
                app:text(bb, r.label, app:x(84), mid, 17, { max = 440 })
            end
            if r.eject then
                app:icon(bb, "u_desconectar", app:x(578), mid, 16, nil, 0x77)
                app:addHit(app:x(552), app:px(y), app:px(56), app:px(rh), r.eject)
            else
                app:icon(bb, "chevron", app:x(580), mid, 16, nil, 0xA8)
            end
            if i < #rows then
                app:rect(bb, app:x(84), app:px(y + rh - 1), app:x(588) - app:x(84), max(1, app:px(1)), 0xE2)
            end
            app:addHit(app:x(24), app:px(y), app:px(r.eject and 528 or 584), app:px(rh), r.tap, r.hold)
        end
        y = y + rh
    end
    return y
end

local function bigTitle(app, bb, text, y)
    app:text(bb, text, app:x(24), app:px(y + 27), 34, { weight = "Bold" })
end

local function topRight(app, bb, path)
    app:roundButton(bb, 454, 18, 48, "opciones", 24, function() app:viewMenu(path) end)
end

local function arrows(app, bb, can_back)
    local can_forward = app.forward and #app.forward > 0
    app:capsule(bb, 24, 18, 48, 54, {
        { icon = "nav_atras", size = 24, gray = not can_back and 0xA8 or nil,
            fn = can_back and function() app:back() end or nil },
        { icon = "nav_adelante", size = 24, gray = not can_forward and 0xA8 or nil,
            fn = can_forward and function() app:goForward() end or nil },
    })
end

function App:explorePage()
    return {
        bg = 0xDD, top = 76, tab = "explorar", clock_dy = 0,
        paint = function(app, bb, y)
            bigTitle(app, bb, "Explorar", y)
            searchField(app, bb, y + 56, 0xC4, nil, function() app:searchIn(Datos.rootDir()) end)
            local cy = section(app, bb, y + 116, "Ubicaciones", "places")
            if not app.collapsed.places then
                local function cloud() app:cloud() end
                cy = card(app, bb, cy, {
                    { icon = "u_kindle", label = "En mi Kindle",
                        tap = function() app:push(app:folderPage(Datos.rootDir())) end },
                    { icon = "u_nube", label = "Dropbox", sub = "Nube", tap = cloud },
                    { icon = "u_webdav", label = "WebDAV", sub = "Servidor", tap = cloud },
                    { icon = "u_ftp", label = "FTP", sub = "Servidor", tap = cloud },
                })
            end
            cy = section(app, bb, cy + 16, "Compartido", "shared")
            if not app.collapsed.shared then
                cy = card(app, bb, cy, { { icon = "u_calibre", label = "Calibre", sub = "Conexión inalámbrica",
                    tap = function() app:calibre(true) end, eject = function() app:calibre(false) end } })
            end
            local folders = Datos.favoriteFolders()
            if #folders > 0 then
                cy = section(app, bb, cy + 16, "Favoritos", "favorites")
                if not app.collapsed.favorites then
                    local rows = {}
                    for _, path in ipairs(folders) do
                        rows[#rows + 1] = { icon = "u_carpeta", label = folderName(path),
                            tap = function() app:push(app:folderPage(path)) end,
                            hold = function() app:itemMenu(item(path)) end }
                    end
                    cy = card(app, bb, cy, rows)
                end
            end
            return cy + 12 - y
        end,
        head = function(app, bb)
            arrows(app, bb, false)
            topRight(app, bb, nil)
        end,
    }
end

---------------------------------------------------------------- Carpeta

function App:searchIn(path)
    self:ask("Buscar archivos", "", "Buscar", function(query)
        self:push(self:resultsPage(path, query))
    end)
end

function App:folderPage(path)
    return {
        bg = 0xFF, top = 76, tab = "explorar",
        paint = function(app, bb, y)
            if not Datos.isDir(path) then
                empty(app, bb, y + 200, "Esta carpeta ya no está")
                return 0
            end
            searchField(app, bb, y, 0xEF, nil, function() app:searchIn(path) end)
            local items = app:listing(path)
            if #items == 0 then
                empty(app, bb, y + 220, "Carpeta vacía")
                return 0
            end
            local bottom = app:files(bb, items, y + 64, { dots = true })
            elements(app, bb, #items, bottom + 14)
            return bottom + 34 - y
        end,
        head = function(app, bb)
            arrows(app, bb, true)
            local name = folderName(path)
            local w = min(app:pt(app:width(name, 17, "Bold")), 190)
            local cx = 316 - 13
            app:text(bb, name, app:x(cx), app:px(42), 17, { weight = "Bold", align = "center", max = 190 })
            local dx = app:x(cx + w / 2 + 17)
            C.disc(bb, dx, app:px(42), app:px(9), 0xE6)
            local d = app:px(13)
            app:glyph(bb, { { 7, 10 }, { 12, 15 }, { 17, 10 } }, dx - floor(d / 2), app:px(42) - floor(d / 2),
                13, 3.4, 0x00)
            app:addHit(app:x(cx - w / 2 - 8), app:px(18), app:px(w + 44), app:px(48), function() app:titleMenu(path) end)
            topRight(app, bb, path)
        end,
    }
end

function App:resultsPage(path, query)
    return {
        bg = 0xFF, top = 76, tab = "explorar",
        paint = function(app, bb, y)
            searchField(app, bb, y, 0xEF, query, function() app:searchIn(path) end)
            if not app.data.found or app.data.found_query ~= path .. "\0" .. query then
                local found, q = {}, query:lower()
                local function walk(dir, depth)
                    if depth > 6 or #found >= 300 then return end
                    for _, it in ipairs(Datos.list(dir)) do
                        if it.name:lower():find(q, 1, true) then found[#found + 1] = it end
                        if it.dir then walk(it.path, depth + 1) end
                    end
                end
                walk(path, 0)
                app.data.found, app.data.found_query = found, path .. "\0" .. query
            end
            local found = app.data.found
            if #found == 0 then
                empty(app, bb, y + 220, "Sin resultados")
                return 0
            end
            local bottom = app:files(bb, found, y + 64, { dots = true })
            elements(app, bb, #found, bottom + 14)
            return bottom + 34 - y
        end,
        head = function(app, bb)
            arrows(app, bb, true)
            app:text(bb, "Resultados", app:x(303), app:px(42), 17, { weight = "Bold", align = "center" })
        end,
    }
end

---------------------------------------------------------------- Recientes y favoritos

local function listPage(id, label, getItems, nothing)
    return {
        bg = 0xFF, top = 76, tab = id,
        paint = function(app, bb, y)
            bigTitle(app, bb, label, y)
            searchField(app, bb, y + 56, 0xEF, nil, function() app:searchIn(Datos.rootDir()) end)
            local items = getItems()
            if #items == 0 then
                empty(app, bb, y + 280, nothing)
                return 0
            end
            local bottom = app:files(bb, items, y + 120, { where = true })
            return bottom + 12 - y
        end,
        head = function(app, bb)
            arrows(app, bb, false)
            topRight(app, bb, nil)
        end,
    }
end

function App:tabPage(id)
    if id == "recientes" then
        return listPage(id, "Recientes", function()
            local _, recent = Datos.history()
            local items = {}
            for i = 1, min(30, #recent) do items[i] = item(recent[i]) end
            return items
        end, "Nada abierto todavía")
    end
    if id == "favoritos" then
        return listPage(id, "Favoritos", function()
            local items = {}
            for _, path in ipairs(Datos.favoriteFolders()) do items[#items + 1] = item(path) end
            for _, file in ipairs(Datos.collectionFiles()) do items[#items + 1] = item(file) end
            return items
        end, "Marca algo como favorito y aparecerá aquí")
    end
    return self:explorePage()
end

---------------------------------------------------------------- Entrada

-- o: { folder = ruta } abre esa carpeta; { tab = id } esa pestaña.
function M.show(plugin_dir, o)
    -- Una ventana vieja que quedó anotada pero ya se cerró no debe impedir abrir otra.
    if M.current and not M.current.closed then return true end
    M.current = nil
    o = o or {}
    local ok, res = pcall(function()
        local first = App.tabPage(App, o.tab or "explorar")
        local app = App:new{ plugin_dir = plugin_dir, first_page = first, data = {}, collapsed = {}, forward = {} }
        if o.folder and Datos.isDir(o.folder) then app:push(app:folderPage(o.folder), true) end
        return app
    end)
    if not ok then
        logger.warn("ink archivos:", res)
        UIManager:show(require("ui/widget/infomessage"):new{ text = "No se pudo abrir Archivos:\n" .. tostring(res) })
        return false
    end
    M.current = res
    UIManager:show(res, "full")
    return true
end

pcall(function() require("ink/registro").wrap(M, "show", "archivos.abrir", 0) end)
require("ink/guard").widget(M.App, "archivos")
return M
