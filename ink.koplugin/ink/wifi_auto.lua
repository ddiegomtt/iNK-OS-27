-- Apaga el Wi-Fi cuando lleva N minutos sin tráfico. N se elige en
-- Ajustes > Wi-Fi (ink_wifi_apagar; 0 = nunca). La actividad se mide con los
-- paquetes enviados por la interfaz, como hace KOReader en su apagado propio:
-- una sincronización o descarga en curso reinicia la cuenta.
local UIManager = require("ui/uimanager")
local logger = require("logger")

local M = {}

M.KEY = "ink_wifi_apagar"
M.TICK = 60
M.NOISE = 12  -- paquetes por minuto que no cuentan como actividad

local idle, last, running = 0, nil, false

local function network() return require("ui/network/manager") end

function M.minutes()
    return tonumber(G_reader_settings:readSetting(M.KEY)) or 0
end

function M.packets()
    local name = network():getNetworkInterfaceName()
    local f = name and io.open("/sys/class/net/" .. name .. "/statistics/tx_packets", "rb")
    if not f then return nil end
    local n = f:read("*number")
    f:close()
    return n
end

local tick

function M.stop()
    UIManager:unschedule(tick)
    idle, last, running = 0, nil, false
end

local function step()
    local nm = network()
    if M.minutes() <= 0 or not nm:isWifiOn() then return M.stop() end
    local now = M.packets()
    -- Sin contador no se puede saber si hay tráfico: no se apaga nada.
    if not now then return M.stop() end
    if nm.pending_connection or not last or now < last or now - last > M.NOISE then
        idle = 0
    else
        idle = idle + M.TICK
    end
    last = now
    if idle >= M.minutes() * 60 then
        logger.info("iNK: Wi-Fi sin actividad, se apaga")
        M.stop()
        nm:disableWifi()
        return
    end
    UIManager:scheduleIn(M.TICK, tick)
end

tick = function()
    local ok, err = pcall(step)
    if not ok then
        logger.warn("iNK wifi:", err)
        M.stop()
    end
end

-- Empieza la cuenta desde cero.
function M.start()
    M.stop()
    local ok, err = pcall(function()
        if M.minutes() <= 0 or not network():isWifiOn() then return end
        last, running = M.packets(), true
        UIManager:scheduleIn(M.TICK, tick)
    end)
    if not ok then logger.warn("iNK wifi:", err) end
end

-- Para init, que corre en cada libro abierto: no reinicia una cuenta en marcha.
function M.ensure()
    if not running then M.start() end
end

return M
