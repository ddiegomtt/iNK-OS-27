-- Datos reales para el inicio. Cada consulta va protegida: si algo falla, la
-- tarjeta muestra "—" y nada más.

local logger = require("logger")

local M = {}

local function try(what, fn)
    local ok, res = pcall(fn)
    if ok then return res end
    logger.warn("ink inicio:", what, res)
end

local function lfs() return require("libs/libkoreader-lfs") end

local function isFile(path)
    return path and lfs().attributes(path, "mode") == "file"
end

-- Último libro abierto: { file, title, authors, percent } o nil.
function M.lastBook()
    local file = try("historial", function()
        local history = require("readhistory")
        history:reload(false)
        for _, item in ipairs(history.hist) do
            if isFile(item.file) then return item.file end
        end
    end)
    if not file then
        local last = G_reader_settings:readSetting("lastfile")
        if try("lastfile", function() return isFile(last) end) then file = last end
    end
    if not file then return nil end

    local book = { file = file }
    try("metadatos", function()
        local DocSettings = require("docsettings")
        if DocSettings.hasSidecarFile and not DocSettings:hasSidecarFile(file) then return end
        local ds = DocSettings:open(file)
        book.percent = ds:readSetting("percent_finished")
        local props = ds:readSetting("doc_props")
        if props then
            book.title, book.authors = props.title, props.authors
        end
    end)
    if not book.title or book.title == "" then
        book.title = (file:match("([^/]+)$") or file):gsub("%.[%w]+$", "")
    end
    if book.authors then book.authors = book.authors:gsub("\n.*", "") end
    return book
end

-- Portada como BlitBuffer (del llamador, que debe liberarlo) o nil.
-- Con el índice de KOReader (CoverBrowser) no se abre nunca el libro en el
-- hilo de la pantalla: si la miniatura aún no está, se pide al proceso de
-- fondo del propio KOReader y se devuelve nil, "pending" (como hace SimpleUI).
-- Segundo valor: "none" si el libro no tiene portada, "pending" si viene en camino.
local function manager()
    local ok, bim = pcall(require, "bookinfomanager")
    if not (ok and type(bim) == "table" and bim.getBookInfo) then
        ok, bim = pcall(require, "plugins/coverbrowser.koplugin/bookinfomanager")
    end
    if ok and type(bim) == "table" and bim.getBookInfo then return bim end
end

local queue, queued, tries, flushing = {}, {}, {}, false

local function flush()
    flushing = false
    if #queue == 0 then return end
    local files = {}
    for _, fp in ipairs(queue) do files[#files + 1] = { filepath = fp } end
    queue = {}
    local bim = manager()
    local ok, res = false, nil
    if bim and bim.extractInBackground then ok, res = pcall(bim.extractInBackground, bim, files) end
    if not ok or res == false then
        for _, f in ipairs(files) do queued[f.filepath] = nil end
    end
end

-- ¿Sigue trabajando el proceso de fondo?
function M.extracting()
    local bim = manager()
    return bim and bim.isExtractingInBackground and bim:isExtractingInBackground() or false
end

-- Terminó el proceso y faltan portadas: se pueden volver a pedir (hasta 2 veces).
function M.rearm() queued = {} end

function M.cover(file)
    local bim = manager()
    if bim then
        local ok, info = pcall(bim.getBookInfo, bim, file, true)
        if ok and info and info.cover_fetched then
            if info.has_cover and not info.ignore_cover and info.cover_bb then return info.cover_bb end
            return nil, "none"
        end
        if ok and (tries[file] or 0) < 2 then
            if not queued[file] then
                queued[file], tries[file] = true, (tries[file] or 0) + 1
                queue[#queue + 1] = file
                if not flushing then
                    flushing = true
                    require("ui/uimanager"):nextTick(flush)
                end
            end
            return nil, "pending"
        end
    end
    -- Sin el índice de KOReader (o tras reintentos): se abre el libro.
    local bb = try("portada del libro", function()
        return (require("apps/filemanager/filemanagerbookinfo"):getCoverImage(nil, file))
    end)
    if bb then return bb end
    return nil, "none"
end

local function dayKey(t) return os.date("%Y-%m-%d", t) end

-- Racha y días recientes a partir de { ["AAAA-MM-DD"] = segundos }.
function M.summarize(days, now, pages)
    local noon = os.time{ year = tonumber(os.date("%Y", now)), month = tonumber(os.date("%m", now)),
        day = tonumber(os.date("%d", now)), hour = 12 }
    local function read(back) return (days[dayKey(noon - back * 86400)] or 0) > 0 end
    local streak = 0
    local from = read(0) and 0 or 1   -- hoy sin leer todavía no corta la racha
    while read(from + streak) do streak = streak + 1 end
    local week = {}
    for i = 1, 7 do week[i] = read(7 - i) end
    -- Segundos y páginas de hace 0, 1, 2… días.
    local function secs(back) return days[dayKey(noon - back * 86400)] or 0 end
    local function read_pages(back) return pages and pages[dayKey(noon - back * 86400)] or 0 end
    return { today = math.floor((days[dayKey(noon)] or 0) / 60), streak = streak, week = week,
        secs = secs, pages = read_pages, noon = noon }
end

-- Lee (solo lectura) la base de estadísticas de KOReader.
function M.stats(now)
    return try("estadísticas", function()
        local path = require("datastorage"):getSettingsDir() .. "/statistics.sqlite3"
        if not isFile(path) then return nil end
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = SQ3.open(path, "ro")
        local ok, res = pcall(conn.exec, conn, string.format(
            "SELECT date(start_time,'unixepoch','localtime'), sum(duration), "
            .. "count(DISTINCT id_book || '-' || page) FROM page_stat_data "
            .. "WHERE start_time >= %d GROUP BY 1;", now - 400 * 86400))
        conn:close()
        if not ok then error(res) end
        local days, pages = {}, {}
        if res and res[1] then
            for i = 1, #res[1] do
                days[res[1][i]] = tonumber(res[2][i]) or 0
                pages[res[1][i]] = res[3] and tonumber(res[3][i]) or 0
            end
        end
        return M.summarize(days, now, pages)
    end)
end

pcall(function()
    local R = require("ink/registro")
    R.wrap(M, "cover", "portada.leer", 25)
    R.wrap(M, "lastBook", "inicio.ultimo_libro")
    R.wrap(M, "stats", "inicio.estadisticas")
end)

return M
