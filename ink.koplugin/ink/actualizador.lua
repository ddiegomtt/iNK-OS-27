-- Actualizador de iNK OS 27 desde GitHub (Releases).
--
-- Busca la última versión publicada, la descarga, comprueba que llegó entera,
-- la deja lista junto a la actual y las cambia de lugar. La versión anterior
-- queda en «ink.koplugin.respaldo» por si hay que volver. No toca tus
-- ajustes ni tus libros. No instala nada sin que el usuario lo pida.

local logger = require("logger")
local UIManager = require("ui/uimanager")

local M = {}

-- Repositorio con las versiones. Es lo único que hay que cambiar para usar otro.
M.REPO = "ddiegomtt/iNK-OS-27"
M.ASSET = "^iNK_v[%d%.]+%.zip$"

local function setting(key)
    return G_reader_settings and G_reader_settings:readSetting(key)
end

function M.repo() return setting("ink_repo") or M.REPO end

---------------------------------------------------------------- Versiones

local function parts(v)
    local out = {}
    for n in tostring(v or ""):gsub("^[vV]", ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
    return out
end

-- true si `a` es posterior a `b` (1.3.10 > 1.3.9).
function M.newer(a, b)
    local x, y = parts(a), parts(b)
    if #x == 0 then return false end
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q end
    end
    return false
end

function M.current(plugin_dir)
    local ok, meta = pcall(dofile, plugin_dir .. "_meta.lua")
    return ok and type(meta) == "table" and meta.version or "0"
end

---------------------------------------------------------------- Red

-- GET con https y redirecciones a mano (GitHub entrega los archivos desde otro servidor).
local function get(url, sink, extra)
    local https = require("ssl.https")
    local socketutil = require("socketutil")
    local headers = { ["User-Agent"] = "iNK-OS-27", Accept = "application/vnd.github+json" }
    for k, v in pairs(extra or {}) do headers[k] = v end
    for _ = 1, 6 do
        socketutil:set_timeout(15, 600)
        local ok, code, hdrs = https.request{ url = url, sink = sink(), headers = headers, redirect = false }
        socketutil:reset_timeout()
        if not ok then return nil, tostring(code) end
        if code == 301 or code == 302 or code == 303 or code == 307 or code == 308 then
            url = hdrs and (hdrs.location or hdrs.Location)
            if not url then return nil, "redirección sin destino" end
            if not url:match("^https://") then return nil, "redirección no segura" end
            headers.Accept = nil
        elseif code == 200 then
            return true
        else
            return nil, "HTTP " .. tostring(code)
        end
    end
    return nil, "demasiadas redirecciones"
end

-- Última versión publicada: { version, notes, url, size, sha256 } o nil, motivo.
function M.latest()
    local ltn12 = require("ltn12")
    local body = {}
    local ok, err = get("https://api.github.com/repos/" .. M.repo() .. "/releases/latest",
        function() return ltn12.sink.table(body) end)
    if not ok then return nil, err end
    local good, data = pcall(require("json").decode, table.concat(body))
    if not good or type(data) ~= "table" or not data.tag_name then return nil, "respuesta no válida" end
    for _, asset in ipairs(data.assets or {}) do
        if type(asset.name) == "string" and asset.name:match(M.ASSET) then
            local sha = type(asset.digest) == "string" and asset.digest:match("^sha256:(%x+)$") or nil
            return { version = tostring(data.tag_name):gsub("^[vV]", ""), notes = data.body or "",
                url = asset.browser_download_url, size = tonumber(asset.size), sha256 = sha and sha:lower() }
        end
    end
    return nil, "la versión no trae el archivo de iNK"
end

-- Descarga a `dest`; progress(bytes) se llama a menudo.
function M.download(info, dest, progress)
    local out, err = io.open(dest, "wb")
    if not out then return nil, err end
    local got = 0
    local ok, why = get(info.url, function()
        -- Cada intento empieza de cero: una redirección no deja restos en el archivo.
        if out then out:close() end
        out, err = io.open(dest, "wb")
        if not out then error("no se pudo escribir " .. tostring(dest) .. ": " .. tostring(err)) end
        got = 0
        return function(chunk)
            if chunk then
                out:write(chunk)
                got = got + #chunk
                if progress then progress(got) end
            end
            return 1
        end
    end, { Accept = "application/octet-stream" })
    if out then out:close() end
    if not ok then os.remove(dest) return nil, why end
    return got
end

---------------------------------------------------------------- Comprobar e instalar

-- El archivo llegó completo y es el que se publicó.
function M.verify(path, info)
    local f = io.open(path, "rb")
    if not f then return nil, "no se encuentra el archivo descargado" end
    local data = f:read("*a")
    f:close()
    if info.size and #data ~= info.size then return nil, "la descarga quedó incompleta" end
    if info.sha256 then
        local hash = require("ffi/sha2").sha256(data)
        if hash:lower() ~= info.sha256 then return nil, "la descarga no coincide con la publicada" end
    end
    return true
end

local function exists(path) return require("libs/libkoreader-lfs").attributes(path, "mode") ~= nil end

local function purge(path)
    if exists(path) then require("ffi/util").purgeDir(path) end
end

-- Descomprime solo ink.koplugin/ en `into`. Rechaza rutas raras.
local function extract(zip, into)
    local Archiver = require("ffi/archiver")
    local arc = Archiver.Reader:new()
    if not arc:open(zip) then return nil, "no se pudo abrir el archivo" end
    local count = 0
    for entry in arc:iterate() do
        local path = entry.path
        if type(path) == "string" and path:match("^ink%.koplugin/") then
            if path:find("..", 1, true) or path:find("\\", 1, true) or path:match("^/") then
                arc:close()
                return nil, "el archivo trae rutas no permitidas"
            end
            if entry.mode == "file" then
                local dir = (into .. "/" .. path):match("^(.*)/[^/]+$")
                require("util").makePath(dir)
                if not arc:extractToPath(path, into .. "/" .. path) then
                    arc:close()
                    return nil, "no se pudo descomprimir " .. path
                end
                count = count + 1
            end
        end
    end
    arc:close()
    if count == 0 then return nil, "el archivo no trae iNK" end
    return true
end

-- Deja la versión nueva en lugar de la actual. Devuelve true o nil, motivo.
function M.install(zip, version, plugin_dir)
    local plugins = plugin_dir:gsub("/ink%.koplugin/?$", "")
    if plugins == plugin_dir then return nil, "no se sabe dónde está iNK" end
    local current = plugins .. "/ink.koplugin"
    local backup = plugins .. "/ink.koplugin.respaldo"
    local stage = plugins .. "/.ink_nuevo"
    purge(stage)
    require("util").makePath(stage)
    local ok, err = extract(zip, stage)
    if not ok then purge(stage) return nil, err end
    local fresh = stage .. "/ink.koplugin"
    if not (exists(fresh .. "/main.lua") and exists(fresh .. "/_meta.lua")) then
        purge(stage)
        return nil, "el archivo no es un iNK completo"
    end
    if M.current(fresh .. "/") ~= version then
        purge(stage)
        return nil, "la versión del archivo no es la anunciada"
    end
    purge(backup)
    local moved, why = os.rename(current, backup)
    if not moved then purge(stage) return nil, why end
    local placed, why2 = os.rename(fresh, current)
    if not placed then
        os.rename(backup, current)  -- se vuelve a como estaba
        purge(stage)
        return nil, why2
    end
    purge(stage)
    return true
end

-- Vuelve a la versión guardada antes de la última actualización.
function M.rollback(plugin_dir)
    local plugins = plugin_dir:gsub("/ink%.koplugin/?$", "")
    local backup = plugins .. "/ink.koplugin.respaldo"
    if not exists(backup) then return nil, "no hay una versión anterior guardada" end
    local broken = plugins .. "/ink.koplugin.fallida"
    purge(broken)
    if not os.rename(plugins .. "/ink.koplugin", broken) then return nil, "no se pudo apartar la versión actual" end
    if not os.rename(backup, plugins .. "/ink.koplugin") then
        os.rename(broken, plugins .. "/ink.koplugin")
        return nil, "no se pudo restaurar"
    end
    purge(broken)
    return true
end

---------------------------------------------------------------- Pantallas

local function painter(plugin_dir) return require("ink/lector").painter(plugin_dir) end

-- Pantalla de avance: tarjeta con barra, como en el lienzo.
local function screen(plugin_dir, o)
    local Widget = require("ui/widget/widget")
    local Blitbuffer = require("ffi/blitbuffer")
    local p = painter(plugin_dir)
    local W = Widget:extend{ name = "ink_actualizando", covers_fullscreen = true }
    function W:paintTo(bb)
        local ok, err = pcall(function()
            local s = self.state
            if s.black then
                bb:paintRect(0, 0, p.W, p.H, Blitbuffer.Color8(0x00))
                p:box(bb, 232, 300, 168, 168, 38, 0xF4)
                p:label(bb, "iNK", 316, 384, 48, { weight = "Bold", align = "center", gray = 0x11 })
                p:box(bb, 186, 520, 260, 8, 4, 0x55)
                p:box(bb, 186, 520, math.max(8, 260 * (s.pct or 0) / 100), 8, 4, 0xFF)
                return
            end
            bb:paintRect(0, 0, p.W, p.H, Blitbuffer.Color8(0xDD))
            p:label(bb, "Actualización de software", 316, 45, 17, { weight = "SemiBold", align = "center" })
            p:box(bb, 24, 80, 584, 236, 30, 0xFF)
            p:box(bb, 46, 100, 84, 84, 20, 0x11)
            p:label(bb, "iNK", 88, 142, 24, { weight = "Bold", align = "center", gray = 0xFF })
            p:label(bb, s.name, 146, 118, 22, { weight = "Bold", max = 440 })
            p:box(bb, 146, 146, 440, 8, 4, 0xC4)
            p:box(bb, 146, 146, math.max(8, 440 * (s.pct or 0) / 100), 8, 4, 0x11)
            p:label(bb, s.status, 146, 176, 15, { weight = "SemiBold", max = 440 })
            p:label(bb, s.detail or "", 146, 198, 15, { gray = 0x44, max = 440 })
            p:label(bb, "Esta actualización incluye mejoras y correcciones.", 46, 262, 17, { max = 540 })
            p:label(bb, "No apagues el Kindle ni salgas de KOReader hasta que termine.", 46, 340, 14,
                { gray = 0x44, max = 540 })
        end)
        if not ok then logger.warn("iNK actualizador, pantalla:", err) end
    end
    local w = W:new{ state = o, dimen = require("ui/geometry"):new{ x = 0, y = 0, w = p.W, h = p.H } }
    UIManager:show(w, "ui")
    UIManager:forceRePaint()
    return {
        set = function(fields)
            for k, v in pairs(fields) do o[k] = v end
            UIManager:setDirty(w, "ui")
            UIManager:forceRePaint()
        end,
        close = function() UIManager:close(w, "full") end,
    }
end

local function friendlySize(n)
    if not n then return "" end
    return (string.format("%.1f MB", n / 1048576):gsub("%.", ","))
end

-- Primer párrafo de las notas, sin marcas de formato, corto.
local function summary(notes)
    local text = tostring(notes or ""):gsub("\r", ""):gsub("[#*`>]", ""):gsub("^%s+", "")
    text = text:match("^(.-)\n\n") or text
    text = text:gsub("\n", " ")
    if #text > 200 then text = text:sub(1, 197):gsub("[\128-\191]*$", "") .. "…" end
    return text
end

---------------------------------------------------------------- Flujo

local function tell(text)
    local ok = pcall(function() require("ink/dialogos").toast(text) end)
    if not ok then pcall(require("ink/dialogos").aviso, text) end
end

local function failed(reason)
    logger.warn("iNK actualizador:", reason)
    tell("No se pudo actualizar: " .. tostring(reason))
end

function M.apply(plugin_dir, info)
    local Dialogos = require("ink/dialogos")  -- se carga ahora: después la carpeta ya será la nueva
    require("ink/lector")
    local DataStorage = require("datastorage")
    local zip = DataStorage:getDataDir() .. "/ink_actualizacion.zip"
    local name = "iNK OS 27 · " .. info.version
    local ui = screen(plugin_dir, { name = name, status = "Descargando…", pct = 0,
        detail = friendlySize(info.size) })
    local last = -10
    local got, err = M.download(info, zip, function(bytes)
        local pct = info.size and math.floor(bytes * 100 / info.size) or 0
        if pct >= last + 3 then
            last = pct
            ui.set({ pct = pct, detail = friendlySize(bytes) .. " de " .. friendlySize(info.size) })
        end
    end)
    if not got then ui.close() return failed(err) end
    ui.set({ status = "Verificando actualización…", detail = "Casi listo", pct = 92 })
    local ok, why = M.verify(zip, info)
    if not ok then os.remove(zip) ui.close() return failed(why) end
    ui.set({ status = "Preparando actualización…", detail = "Un momento", pct = 96 })
    ui.close()
    local black = screen(plugin_dir, { black = true, pct = 60 })
    local installed, problem = M.install(zip, info.version, plugin_dir)
    os.remove(zip)
    if not installed then black.close() return failed(problem) end
    black.set({ pct = 100 })
    Dialogos.restart()
end

-- Busca y, si hay algo nuevo, pregunta antes de instalar.
function M.run(plugin_dir)
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function()
        local done = require("ink/dialogos").working("Buscando actualizaciones…", true)
        local info, err = M.latest()
        done()
        if not info then
            return tell(err == "HTTP 404" and "Todavía no hay versiones publicadas."
                or ("No se pudo buscar: " .. tostring(err)))
        end
        local mine = M.current(plugin_dir)
        if not M.newer(info.version, mine) then
            return tell("iNK OS 27 está al día (" .. mine .. ").")
        end
        require("ink/dialogos").confirm{
            title = "Actualización de iNK OS 27", logo = true,
            text = "Versión " .. info.version .. " · " .. friendlySize(info.size)
                .. "\nTus libros y tus ajustes se conservan.",
            ok = "Actualizar ahora", cancel = "Más tarde", stacked = true,
            fn = function() M.apply(plugin_dir, info) end }
    end)
end

return M
