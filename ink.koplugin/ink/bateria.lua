-- Batería baja (artboard "Bateria"). "Activar ahorro" apaga el Wi-Fi y baja
-- la luz a la mitad.

local M = { INTERVAL = 180 }
local warned = false
local last_check = 0

local function readSysfs()
    for _, base in ipairs({
        "/sys/class/power_supply/bd71827_bat",
        "/sys/class/power_supply/max77796-battery",
        "/sys/class/power_supply/max77696-battery",
        "/sys/class/power_supply/mc13892_bat",
        "/sys/class/power_supply/battery",
    }) do
        local f = io.open(base .. "/capacity", "r")
        if f then
            local cap = tonumber(f:read("*l"))
            f:close()
            if cap then
                local chg = false
                local fs = io.open(base .. "/status", "r")
                if fs then
                    local st = fs:read("*l") or ""
                    fs:close()
                    chg = st == "Charging" or st == "Full"
                end
                return cap, chg
            end
        end
    end
end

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

function M.check(force)
    local now = os.time()
    if not force and (now - last_check) < M.INTERVAL then return end
    last_check = now
    local level, charging = readSysfs()
    if not level then
        local Device = require("device")
        if not Device:hasBattery() then return end
        local power = Device:getPowerDevice()
        level = power:getCapacity()
        if not level then return end
        charging = power:isCharging()
    end
    if charging or level > 15 then warned = false return end
    if level > 10 or warned then return end
    warned = true
    require("ink/dialogos").confirm{
        stacked = true, icon = "bateria", title = "Batería baja",
        text = "Queda un " .. level .. " %. Conecta el Kindle para no perder tu avance.",
        ok = "Aceptar", cancel = "Activar ahorro", cancel_fn = M.save,
    }
end

return M
