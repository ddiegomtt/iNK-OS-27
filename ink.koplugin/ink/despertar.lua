-- Al despertar, el Kindle pinta encima de KOReader su propio cartel
-- («activando»). No se puede cambiar ni evitar desde aquí; lo que sí se puede
-- es volver a dibujar la pantalla enseguida para borrarlo. Se repite unas
-- veces porque no se sabe en qué momento lo pinta el sistema.

local UIManager = require("ui/uimanager")

local M = {}

-- Segundos después de despertar. El último deja la pantalla limpia.
M.TIMES = { { 0.6, "ui" }, { 1.6, "ui" }, { 3, "ui" }, { 5, "ui" } }

local pending = {}

function M.cancel()
    for _, fn in ipairs(pending) do UIManager:unschedule(fn) end
    pending = {}
end

function M.wake()
    M.cancel()
    for _, step in ipairs(M.TIMES) do
        local fn = function() UIManager:setDirty("all", step[2]) end
        pending[#pending + 1] = fn
        UIManager:scheduleIn(step[1], fn)
    end
end

return M
