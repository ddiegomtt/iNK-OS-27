-- Registro de diagnóstico: anota en un archivo qué hace iNK, cuánto tarda y qué
-- falla, para poder ver dónde se pone lento. Se enciende y apaga en
-- Ajustes > General. Archivo: koreader/ink_registro.log (se ve por USB).
--
-- Qué anota:
--   LENTO     una función de iNK que tardó más del mínimo (por defecto 60 ms)
--   BLOQUEO   la pantalla estuvo sin responder (mide la demora de un reloj de 2 s)
--   AVISO/ERROR  lo que iNK reporta al log de KOReader
--   EVENTO    arranque, despertar, carga, cambios de página, apertura de apps
--   MEMORIA   cada minuto: memoria de Lua y memoria libre del equipo
-- No anota textos de libros, nombres de archivos ni datos personales.

local M = { on = false, MIN_MS = 60, MAX_BYTES = 300 * 1024 }

local KEY = "ink_registro"
local buffer, flushing, ticking = {}, false, nil
local recent, last_beat = {}, nil
local plugin_dir

local function UI() return require("ui/uimanager") end

local function clock()
    local ok, time = pcall(require, "ui/time")
    if ok and time and time.now then
        return function() return time.now() end,
            function(t0) return time.to_ms(time.since(t0)) end
    end
    return os.clock, function(t0) return (os.clock() - t0) * 1000 end
end
local now, since = clock()

local function path()
    local ok, DataStorage = pcall(require, "datastorage")
    local dir = ok and DataStorage:getDataDir() or "."
    return dir .. "/ink_registro.log"
end
M.path = path

function M.enabled()
    return G_reader_settings ~= nil and G_reader_settings:readSetting(KEY) == true
end

local function stamp()
    local ok, time = pcall(require, "ui/time")
    local frac = 0
    if ok and time and time.to_ms and time.now then frac = time.to_ms(time.now()) % 1000 end
    return os.date("%H:%M:%S") .. string.format(".%03d", frac)
end

local function rotate(file)
    local f = io.open(file, "rb")
    if not f then return end
    local size = f:seek("end")
    f:close()
    if size and size > M.MAX_BYTES then
        os.remove(file .. ".1")
        os.rename(file, file .. ".1")
    end
end

function M.flush()
    flushing = false
    if #buffer == 0 then return end
    local text = table.concat(buffer, "\n") .. "\n"
    buffer = {}
    pcall(function()
        local file = path()
        rotate(file)
        local f = io.open(file, "ab")
        if f then f:write(text) f:close() end
    end)
end

local function schedule()
    if flushing then return end
    flushing = true
    pcall(function() UI():scheduleIn(4, M.flush) end)
end

function M.log(kind, text)
    if not M.on then return end
    buffer[#buffer + 1] = stamp() .. " " .. kind .. " " .. tostring(text)
    if #buffer >= 60 then M.flush() else schedule() end
end

local function remember(label, ms)
    recent[#recent + 1] = string.format("%s %dms", label, ms)
    if #recent > 6 then table.remove(recent, 1) end
end

local function finish(label, t0, min_ms, ...)
    local ms = since(t0)
    remember(label, ms)
    if ms >= (min_ms or M.MIN_MS) then M.log("LENTO", label .. " " .. math.floor(ms) .. " ms") end
    return ...
end

-- Envuelve tbl[name] midiendo lo que tarda. No cambia lo que hace ni devuelve.
function M.wrap(tbl, name, label, min_ms)
    local orig = tbl and tbl[name]
    if type(orig) ~= "function" then return end
    tbl[name] = function(...)
        if not M.on then return orig(...) end
        local t0 = now()
        return finish(label or name, t0, min_ms, orig(...))
    end
end

function M.event(text) M.log("EVENTO", text) end

local function memory()
    local lua = math.floor(collectgarbage("count"))
    local free
    pcall(function()
        local util = require("util")
        if util.calcFreeMem then free = math.floor((util.calcFreeMem() or 0) / 1048576) end
    end)
    M.log("MEMORIA", "lua " .. lua .. " KB" .. (free and (", libre " .. free .. " MB") or ""))
end

-- Un reloj de 5 s (solo cuando el diagnóstico está activado): detecta bloqueos.
local BEAT_SECS = 5
local function tick()
    ticking = nil
    if not M.on then return end
    local t = os.time()
    if last_beat then
        local late = (t - last_beat - BEAT_SECS) * 1000
        -- Una pausa muy larga es reposo, no un bloqueo.
        if late >= 2000 and late < 20000 then
            M.log("BLOQUEO", "~" .. late .. " ms. Antes: " .. table.concat(recent, " | "))
        end
    end
    last_beat = t
    M.minute = (M.minute or 0) + 1
    if M.minute % 24 == 0 then memory() end
    ticking = tick
    UI():scheduleIn(BEAT_SECS, tick)
end

local hooked
local function hookLogger()
    if hooked then return end
    hooked = true
    local logger = require("logger")
    for _, level in ipairs({ "warn", "err" }) do
        local orig = logger[level]
        if type(orig) == "function" then
            logger[level] = function(...)
                if M.on then
                    local first = ...
                    if type(first) == "string" and first:find("^[iI][nN][kK]") then
                        local parts = {}
                        for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
                        M.log(level == "err" and "ERROR" or "AVISO", table.concat(parts, " "))
                    end
                end
                return orig(...)
            end
        end
    end
end

function M.start(dir)
    plugin_dir = dir or plugin_dir
    M.on = M.enabled()
    if not M.on then return end
    if ticking then return end
    pcall(hookLogger)
    local info = {}
    pcall(function() info[#info + 1] = "iNK " .. tostring((dofile(plugin_dir .. "_meta.lua") or {}).version) end)
    pcall(function()
        local device = require("device")
        info[#info + 1] = tostring(device.model)
        info[#info + 1] = device.screen:getWidth() .. "x" .. device.screen:getHeight()
    end)
    M.log("EVENTO", "arranque " .. table.concat(info, " · "))
    memory()
    last_beat = os.time()
    ticking = tick
    UI():scheduleIn(BEAT_SECS, tick)
end

function M.stop()
    M.flush()
    if ticking then pcall(function() UI():unschedule(ticking) end) ticking = nil end
    last_beat = nil
end

function M.resume()
    if not M.enabled() then return end
    M.on = true
    last_beat = os.time()
    M.event("despertar")
    if not ticking then
        ticking = tick
        UI():scheduleIn(BEAT_SECS, tick)
    end
end

-- Desde Ajustes.
function M.set(on)
    G_reader_settings:saveSetting(KEY, on and true or false)
    if on then M.start(plugin_dir) else M.log("EVENTO", "registro apagado") M.flush() M.on = false M.stop() end
end

return M
