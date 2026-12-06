-- Al despertar, el Kindle pinta encima de KOReader su propio cartel
-- («activando»). No se puede cambiar ni evitar desde aquí; lo que sí se puede
-- es volver a dibujar la pantalla enseguida para borrarlo. Se repite unas
-- veces porque no se sabe en qué momento lo pinta el sistema.

local UIManager = require("ui/uimanager")

local M = {}

-- Segundos después de despertar. El último deja la pantalla limpia.
M.TIMES = { { 0.6, "ui" }, { 1.6, "ui" }, { 3, "ui" }, { 5, "ui" } }

local pending = {}

-- La barra del Kindle (hora arriba a la izquierda y batería) a veces vuelve a
-- pintarse sola encima de KOReader, sobre todo al cambiar el minuto. Se vuelve a
-- pedir que se oculte (como hace koreader.sh al abrir) y se redibuja la franja.
local lipc, ticking

local function hideBar()
    if lipc == nil then
        lipc = false
        local ok, mod = pcall(require, "liblipclua")
        if ok and mod then
            local good, handle = pcall(mod.init, "com.github.koreader.ink")
            if good and handle then lipc = handle end
        end
    end
    if lipc then
        pcall(lipc.set_string_property, lipc, "com.lab126.pillow", "interrogatePillow",
            '{"pillowId": "default_status_bar", "function": "nativeBridge.hideMe();"}')
    end
end

local function repaintStrip()
    pcall(function()
        local Screen = require("device").screen
        local Geom = require("ui/geometry")
        UIManager:setDirty("all", function()
            return "ui", Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = math.floor(Screen:getHeight() * 0.09) }
        end)
    end)
end

local function tick()
    ticking = nil
    pcall(hideBar)
    UIManager:scheduleIn(0.5, repaintStrip)
    M.start()
end

-- Cada minuto, 2 segundos después de que cambie la hora.
function M.start()
    if ticking then return end
    ticking = tick
    UIManager:scheduleIn(62 - os.time() % 60, tick)
end

function M.cancel()
    for _, fn in ipairs(pending) do UIManager:unschedule(fn) end
    pending = {}
    if ticking then UIManager:unschedule(ticking) ticking = nil end
    UIManager:unschedule(repaintStrip)
end

function M.wake()
    M.cancel()
    pcall(hideBar)
    M.start()
    for _, step in ipairs(M.TIMES) do
        local fn = function() UIManager:setDirty("all", step[2]) end
        pending[#pending + 1] = fn
        UIManager:scheduleIn(step[1], fn)
    end
end

return M
