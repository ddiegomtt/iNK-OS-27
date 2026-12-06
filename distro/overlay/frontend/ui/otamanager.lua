--[[--
iNK OS 27: la versión de KOReader va fija dentro de iNK.
Se reemplaza el actualizador original (OTA) por un aviso sin acción: iNK se
actualiza solo con sus propias versiones, que ya traen KOReader probado.
]]

local _ = require("gettext")

local OTAManager = {}

function OTAManager:getOTAMenuTable()
    return {
        text = _("Actualizaciones de KOReader (las trae iNK)"),
        enabled_func = function() return false end,
        callback = function() end,
    }
end

return OTAManager
