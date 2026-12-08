-- Un error de Lua sin atrapar en un gesto o en un dibujado cierra KOReader
-- (y vuelve a arrancar). Aquí se atrapan, se anotan y se sigue.

local logger = require("logger")

local M = {}

M.last = nil          -- el último, para Diagnóstico
M.LIMIT = 64 * 1024   -- el registro no crece sin fin

local function record(where, err)
    local text = os.date("%Y-%m-%d %H:%M:%S ") .. where .. ": " .. tostring(err)
    M.last = text
    logger.err("iNK:", text)
    pcall(function()
        local path = require("datastorage"):getSettingsDir() .. "/ink_errores.log"
        local size = 0
        local f = io.open(path, "r")
        if f then size = f:seek("end") or 0; f:close() end
        f = io.open(path, size > M.LIMIT and "w" or "a")
        if f then f:write(text, "\n"); f:close() end
    end)
end
M.record = record

-- LuaJIT 2.1 admite argumentos en xpcall sin crear tablas ni clausuras en cada llamada.
local has_vararg_xpcall = (select(2, pcall(xpcall, function(x) return x end, tostring, 42))) == 42

local function finish(where, fallback, ok, ...)
    if ok then return ... end
    record(where, (...))
    return fallback
end

local function pack(...) return { n = select("#", ...), ... } end

-- `fn` envuelta: si falla, devuelve `fallback`.
function M.wrap(where, fn, fallback)
    if has_vararg_xpcall then
        return function(...)
            return finish(where, fallback, xpcall(fn, debug.traceback, ...))
        end
    end
    return function(...)
        local args = pack(...)
        local res = pack(xpcall(function() return fn(unpack(args, 1, args.n)) end, debug.traceback))
        if res[1] then return unpack(res, 2, res.n) end
        record(where, res[2])
        return fallback
    end
end

-- Estos no deben frenar el evento aunque fallen: otros también lo esperan.
local PASS = { paintTo = true, onResume = true, onSuspend = true, onCloseWidget = true, onShow = true,
    onSetDimensions = true, onSetRotationMode = true, onNetworkConnected = true, onNetworkDisconnected = true,
    onPageUpdate = true, onReaderReady = true, onCloseDocument = true, onDocumentRerendered = true }

-- Envuelve los gestos, eventos y el dibujado propios de una clase.
function M.widget(class, name)
    if rawget(class, "_ink_guarded") then return class end
    local keys = {}
    for k, v in pairs(class) do
        if type(v) == "function" and (k == "paintTo" or k:match("^on%u")) then keys[#keys + 1] = k end
    end
    for _, k in ipairs(keys) do
        class[k] = M.wrap(name .. "." .. k, class[k], not PASS[k] and true or nil)
    end
    class._ink_guarded = true
    return class
end

return M
