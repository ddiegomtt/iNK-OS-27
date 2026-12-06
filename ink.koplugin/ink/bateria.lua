-- Batería baja (artboard "Bateria"). "Activar ahorro" apaga el Wi-Fi y baja
-- la luz a la mitad.

local M = {}
local warned = false

function M.save()
    pcall(function()
        local network = require("ui/network/manager")
        if network:isWifiOn() then network:turnOffWifi() end
    end)
    pcall(function()
        local power = require("device"):getPowerDevice()
        local level = power:frontlightIntensity()
        if level and level > 1 then power:setIntensity(math.floor(level / 2)) end
    end)
end

function M.check()
    local Device = require("device")
    if not Device:hasBattery() then return end
    local power = Device:getPowerDevice()
    local level = power:getCapacity()
    if not level then return end
    if power:isCharging() or level > 15 then warned = false return end
    if level > 10 or warned then return end
    warned = true
    require("ink/dialogos").confirm{
        stacked = true, icon = "bateria", title = "Batería baja",
        text = "Queda un " .. level .. " %. Conecta el Kindle para no perder tu avance.",
        ok = "Aceptar", cancel = "Activar ahorro", cancel_fn = M.save,
    }
end

return M
