-- Datos reales para las apps Libros y Archivos: carpetas, libros, avance,
-- colecciones y portadas. Cada consulta va protegida.

local logger = require("logger")

local M = {}

local function try(what, fn)
    local ok, res = pcall(fn)
    if ok then return res end
    logger.warn("ink libros:", what, res)
end
M.try = try

local function lfs() return require("libs/libkoreader-lfs") end
local function attr(p) return p and lfs().attributes(p) end
local function isDir(p) return p and lfs().attributes(p, "mode") == "directory" end
local function isFile(p) return p and lfs().attributes(p, "mode") == "file" end
M.isDir, M.isFile = isDir, isFile

function M.basename(p) return p and (p:gsub("/+$", ""):match("([^/]+)$")) or "" end
function M.dirname(p) return p and (p:gsub("/+$", ""):match("^(.*)/[^/]*$")) or "" end
function M.ext(p) return (p:match("%.([%w]+)$") or ""):lower() end
function M.stem(p) return (M.basename(p):gsub("%.[%w]+$", "")) end

local BOOKS = { epub = true, pdf = true, mobi = true, azw = true, azw3 = true, fb2 = true, cbz = true,
    cbr = true, cb7 = true, cbt = true, djvu = true, txt = true, doc = true, docx = true, rtf = true,
    html = true, htm = true, md = true, chm = true, xps = true }
local COMICS = { cbz = true, cbr = true, cb7 = true, cbt = true }

function M.isBook(p) return BOOKS[M.ext(p)] == true end

---------------------------------------------------------------- Carpetas

function M.homeDir()
    local set = G_reader_settings:readSetting("home_dir")
    if isDir(set) then return set end
    if isDir("/mnt/us/documents") then return "/mnt/us/documents" end
    local dev = try("carpeta del equipo", function() return require("device").home_dir end)
    return dev or "/mnt/us"
end

function M.rootDir()
    if isDir("/mnt/us") then return "/mnt/us" end
    return M.homeDir()
end

function M.mangaDir()
    local set = G_reader_settings:readSetting("sios_manga_dir")
    if isDir(set) then return set end
    for _, root in ipairs({ M.homeDir(), "/mnt/us/documents", "/mnt/us" }) do
        for _, name in ipairs({ "Mangas", "Manga", "mangas", "manga" }) do
            if isDir(root .. "/" .. name) then return root .. "/" .. name end
        end
    end
end

-- Orden "natural": Tomo 2 antes que Tomo 10 (sin %d para evitar desbordamiento
-- de enteros de 32 bits en Kindles ARM con ISBNs o fechas largas).
local function natural(s)
    return (s:lower():gsub("%d+", function(n)
        return #n < 12 and (string.rep("0", 12 - #n) .. n) or n
    end))
end
M.natural = natural

-- Contenido de una carpeta: { {path, name, dir, size, mtime} }, sin ocultos ni .sdr.
function M.list(dir)
    local items, keys = {}, {}
    try("leer carpeta", function()
        for name in lfs().dir(dir) do
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local path = dir:gsub("/+$", "") .. "/" .. name
                local a = attr(path)
                if a and (a.mode == "file" or a.mode == "directory") then
                    local it = { path = path, name = name, dir = a.mode == "directory",
                        size = a.size or 0, mtime = a.modification or 0 }
                    items[#items + 1] = it
                    keys[it] = natural(name)
                end
            end
        end
    end)
    table.sort(items, function(a, b)
        if a.dir ~= b.dir then return a.dir end
        return keys[a] < keys[b]
    end)
    return items
end

-- Todos los libros bajo `dir` (con subcarpetas), sin entrar en `skip`.
function M.scan(dir, skip, limit)
    local found = {}
    local function walk(d, depth)
        if depth > 6 or #found >= (limit or 1500) then return end
        for _, item in ipairs(M.list(d)) do
            if item.dir then
                if item.path ~= skip then walk(item.path, depth + 1) end
            elseif M.isBook(item.name) then
                found[#found + 1] = item
            end
        end
    end
    if isDir(dir) then walk(dir, 0) end
    return found
end

---------------------------------------------------------------- Un libro

-- { file, name, title, author, percent, status ("new"|"reading"|"abandoned"|"complete"),
--   mtime, size, pdf, comic, modified (fecha de la marca) }
function M.info(file)
    local a = attr(file) or {}
    local book = { file = file, name = M.basename(file), mtime = a.modification or 0, size = a.size or 0,
        pdf = M.ext(file) == "pdf", comic = COMICS[M.ext(file)] == true, status = "new" }
    try("datos de lectura", function()
        local DocSettings = require("docsettings")
        if DocSettings.hasSidecarFile and not DocSettings:hasSidecarFile(file) then return end
        local ds = DocSettings:open(file)
        book.percent = ds:readSetting("percent_finished")
        local summary = ds:readSetting("summary")
        if summary then book.modified = summary.modified end
        local status = summary and summary.status
        if status == "complete" or status == "abandoned" then
            book.status = status
        elseif book.percent or status == "reading" then
            book.status = "reading"
        end
        local props = ds:readSetting("doc_props")
        if props then book.title, book.author = props.title, props.authors end
    end)
    if not book.title or book.title == "" then
        try("caché de portadas", function()
            local manager = package.loaded["bookinfomanager"]
            local info = manager and manager:getBookInfo(file, false)
            if info then book.title, book.author = info.title, book.author or info.authors end
        end)
    end
    if not book.title or book.title == "" then
        -- "Título - Autor.epub", la forma más común.
        local stem = M.stem(file)
        local title, author = stem:match("^(.-) %- (.+)$")
        book.title = title or stem
        book.author = book.author or author
    end
    if book.author then book.author = book.author:gsub("\n.*", "") end
    return book
end

function M.statusText(book)
    if book.status == "complete" then return "Terminado" end
    if book.status == "abandoned" then return "En pausa" end
    if book.status == "reading" then
        return book.percent and (math.floor(book.percent * 100 + 0.5) .. " %") or "Empezado"
    end
    return "Nuevo"
end

-- Historial: { [archivo] = hora de la última lectura } y la lista en orden.
function M.history()
    local times, list = {}, {}
    try("historial", function()
        local history = require("readhistory")
        history:reload(false)
        for _, item in ipairs(history.hist) do
            if isFile(item.file) then
                times[item.file] = item.time or 0
                list[#list + 1] = item.file
            end
        end
    end)
    return times, list
end

-- Subrayados y notas de los libros del historial (los marcadores no cuentan).
function M.highlights()
    local out = {}
    local _, list = M.history()
    for _, file in ipairs(list) do
        try("subrayados", function()
            local DocSettings = require("docsettings")
            if DocSettings.hasSidecarFile and not DocSettings:hasSidecarFile(file) then return end
            local ds = DocSettings:open(file)
            local props = ds:readSetting("doc_props") or {}
            local title = props.title or M.basename(file):gsub("%.[^.]*$", "")
            for _, a in ipairs(ds:readSetting("annotations") or {}) do
                if a.drawer and (a.text or a.note) then
                    out[#out + 1] = { file = file, title = title, text = a.text or "", note = a.note,
                        chapter = a.chapter }
                end
            end
        end)
    end
    return out
end

local function lastTime(times, book)
    return math.max(times[book.file] or 0, book.mtime or 0)
end

-- orden: "recientes" | "titulo" | "autor"
function M.sort(books, order)
    local times = order == "recientes" and M.history() or {}
    table.sort(books, function(a, b)
        if order == "autor" then
            local x, y = natural(a.author or "￿"), natural(b.author or "￿")
            if x ~= y then return x < y end
        elseif order == "recientes" then
            local x, y = lastTime(times, a), lastTime(times, b)
            if x ~= y then return x > y end
        end
        return natural(a.title) < natural(b.title)
    end)
    return books
end

function M.library(order)
    local books = {}
    for _, item in ipairs(M.scan(M.homeDir(), M.mangaDir())) do books[#books + 1] = M.info(item.path) end
    return M.sort(books, order or "recientes")
end

---------------------------------------------------------------- Mangas

-- Series: cada carpeta dentro de Mangas; los archivos sueltos van solos.
function M.series()
    local dir = M.mangaDir()
    if not dir then return nil end
    local list = {}
    for _, item in ipairs(M.list(dir)) do
        local files = {}
        if item.dir then
            for _, f in ipairs(M.scan(item.path)) do files[#files + 1] = f.path end
        elseif M.isBook(item.name) then
            files[1] = item.path
        end
        if #files > 0 then
            table.sort(files, function(a, b) return natural(a) < natural(b) end)
            list[#list + 1] = { path = item.path, dir = item.dir, mtime = item.mtime,
                name = item.dir and item.name or M.stem(item.name), files = files }
        end
    end
    return list, dir
end

-- Completa una serie: tomos con su estado, y por cuál seguir.
function M.seriesState(serie)
    serie.tomes = {}
    local last_done, started, done = 0, nil, 0
    for i, file in ipairs(serie.files) do
        local book = M.info(file)
        serie.tomes[i] = book
        if book.status == "complete" then
            done = done + 1
            last_done = i
        elseif (book.status == "reading" or book.status == "abandoned") and not started then
            started = i
        end
    end
    serie.done = done
    serie.current = started or math.min(#serie.files, last_done + 1)
    if done == #serie.files then
        serie.status = "Leído"
    elseif not started and done == 0 then
        serie.status = "Nuevo"
    else
        serie.status = "Tomo " .. serie.current
    end
    return serie
end

---------------------------------------------------------------- Colecciones

local function collections()
    local rc = require("readcollection")
    return rc, rc.default_collection_name or "favorites"
end

function M.isFavorite(file)
    return try("favorito", function()
        local rc, favorites = collections()
        return rc:isFileInCollection(file, favorites) and true or false
    end) or false
end

function M.toggleFavorite(file)
    local rc, favorites = collections()
    if rc:isFileInCollection(file, favorites) then
        rc:removeItem(file, favorites)
        rc:write({ [favorites] = true })
        return false
    end
    rc:addItem(file, favorites)
    rc:write({ [favorites] = true })
    return true
end

function M.addToCollection(file, name)
    local rc = collections()
    if not rc.coll[name] then rc:addCollection(name) end
    rc:addItem(file, name)
    rc:write({ [name] = true })
end

-- Nombres de las colecciones propias (sin Favoritos), en su orden.
function M.userCollections()
    return try("colecciones", function()
        local rc, favorites = collections()
        local names = {}
        for name in pairs(rc.coll) do
            if name ~= favorites then names[#names + 1] = name end
        end
        table.sort(names, function(a, b)
            local x, y = rc.coll_settings[a], rc.coll_settings[b]
            return (x and x.order or 0) < (y and y.order or 0)
        end)
        return names
    end) or {}
end

function M.newCollection(name)
    local rc = collections()
    if rc.coll[name] then return false end
    rc:addCollection(name)
    rc:write({ [name] = true })
    return true
end

function M.collectionFiles(name)
    return try("colección", function()
        local rc, favorites = collections()
        local entries = {}
        for file, item in pairs(rc.coll[name or favorites] or {}) do
            if isFile(item.file or file) then entries[#entries + 1] = { file = item.file or file, order = item.order or 0 } end
        end
        table.sort(entries, function(a, b) return a.order < b.order end)
        local files = {}
        for i, e in ipairs(entries) do files[i] = e.file end
        return files
    end) or {}
end

---------------------------------------------------------------- Carpetas favoritas

function M.favoriteFolders()
    local set = G_reader_settings:readSetting("sios_fav_folders")
    local list = {}
    if not set then set = { M.homeDir(), M.mangaDir() } end
    for _, p in ipairs(set) do
        if isDir(p) then list[#list + 1] = p end
    end
    return list
end

function M.toggleFavoriteFolder(path)
    local list, found = M.favoriteFolders(), false
    for i = #list, 1, -1 do
        if list[i] == path then table.remove(list, i) found = true end
    end
    if not found then list[#list + 1] = path end
    G_reader_settings:saveSetting("sios_fav_folders", list)
    return not found
end

---------------------------------------------------------------- Tamaños y fechas

function M.sizeText(bytes)
    local units = { { 1e9, "GB" }, { 1e6, "MB" }, { 1e3, "KB" } }
    for _, u in ipairs(units) do
        if bytes >= u[1] then
            local v = bytes / u[1]
            return (v >= 100 and string.format("%.0f ", v) or (string.format("%.1f ", v):gsub("%.", ","))) .. u[2]
        end
    end
    return bytes .. " B"
end

function M.dateText(t) return os.date("%d-%m-%y", t) end

---------------------------------------------------------------- Portadas

-- Portadas ya recortadas al tamaño en que se dibujan. false = no tiene.
local cache, order = {}, {}
local LIMIT = 48

function M.coverKey(file, w, h) return file .. "|" .. w .. "x" .. h end

function M.cachedCover(file, w, h) return cache[M.coverKey(file, w, h)] end

function M.forgetCovers()
    for _, c in pairs(cache) do if c then c:free() end end
    cache, order = {}, {}
end

-- Escala para llenar w x h y recorta el centro (object-fit: cover).
-- Las portadas ya recortadas se guardan en disco (koreader/cache/ink_portadas):
-- decodificar y escalar cada una en el Kindle tardaba de 0.4 a 1 s por libro.
local function coverPath(key)
    local ok, DS = pcall(require, "datastorage")
    if not ok or not DS or not DS.getDataDir then return nil end
    local dir = DS:getDataDir() .. "/cache/ink_portadas"
    local h1, h2 = 5381, 0
    for i = 1, #key do
        local b = key:byte(i)
        h1 = (h1 * 33 + b) % 4294967291
        h2 = (h2 * 131 + b) % 4294967279
    end
    return dir, dir .. "/" .. string.format("%08x%08x", h1, h2) .. ".raw"
end

local function readDiskCover(BB, key, w, h)
    local bb
    local ok, out = pcall(function()
        local _, path = coverPath(key)
        local f = path and io.open(path, "rb")
        if not f then return nil end
        local data = f:read("*a")
        f:close()
        if #data ~= w * h then return nil end
        bb = BB.new(w, h, BB.TYPE_BB8)
        if tonumber(bb.stride) ~= w then
            bb:free()
            bb = nil
            return nil
        end
        require("ffi").copy(bb.data, data, w * h)
        local res = bb
        bb = nil
        return res
    end)
    if bb then pcall(bb.free, bb) end
    return ok and out or nil
end

local function writeDiskCover(key, bb, w, h)
    pcall(function()
        local dir, path = coverPath(key)
        if not dir then return end
        pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end)
        if bb:getRotation() ~= 0 or bb:getInverse() ~= 0 or tonumber(bb.stride) ~= w then return end
        local f = io.open(path, "wb")
        if not f then return end
        f:write(require("ffi").string(bb.data, w * h))
        f:close()
    end)
end

function M.loadCover(BB, file, w, h)
    local key = M.coverKey(file, w, h)
    if cache[key] ~= nil then return cache[key] end
    local result = false
    local pending = false
    local dkey = key
    pcall(function()
        local a = require("libs/libkoreader-lfs").attributes(file)
        if a then dkey = key .. "|" .. tostring(a.modification) .. "|" .. tostring(a.size) end
    end)
    local disk = readDiskCover(BB, dkey, w, h)
    if disk then
        cache[key] = disk
        order[#order + 1] = key
        if #order > LIMIT then
            local old = table.remove(order, 1)
            if cache[old] then cache[old]:free() end
            cache[old] = nil
        end
        return disk
    end
    try("portada", function()
        local source, why = require("ink/datos_inicio").cover(file)
        if not source then pending = why == "pending" return end
        local scaled, out
        local ok_s, err_s = pcall(function()
            local k = math.max(w / source:getWidth(), h / source:getHeight())
            local sw, sh = math.max(w, math.floor(source:getWidth() * k + 0.5)),
                math.max(h, math.floor(source:getHeight() * k + 0.5))
            scaled = source:scale(sw, sh)
            out = BB.new(w, h, BB.TYPE_BB8)
            out:blitFrom(scaled, 0, 0, math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
        end)
        if scaled then pcall(scaled.free, scaled) end
        pcall(source.free, source)
        if not ok_s then
            if out then pcall(out.free, out) end
            error(err_s)
        end
        result = out
        writeDiskCover(dkey, out, w, h)
    end)
    if pending then return nil end  -- viene en camino: no se recuerda como "sin portada"
    cache[key] = result
    order[#order + 1] = key
    if #order > LIMIT then
        local old = table.remove(order, 1)
        if cache[old] then cache[old]:free() end
        cache[old] = nil
    end
    return result
end

pcall(function()
    local R = require("ink/registro")
    R.wrap(M, "loadCover", "portada.recortar", 25)
    R.wrap(M, "scan", "carpeta.leer")
    R.wrap(M, "list", "carpeta.listar")
end)

return M
