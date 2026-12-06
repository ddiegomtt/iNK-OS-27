-- «Buscar actualizaciones» de KOReader: en lugar del reloj de arena suelto,
-- una tarjeta de cristal con «Buscando actualizaciones…». Solo cambia cómo se
-- ve la espera; la búsqueda y sus mensajes son los de KOReader.

local M = {}

function M.install(_, expect)
    local OTAManager = require("ui/otamanager")
    expect(OTAManager, "getOTAMenuTable", "function", "OTAManager")
    expect(OTAManager, "fetchAndProcessUpdate", "function", "OTAManager")
    local original = OTAManager.getOTAMenuTable
    OTAManager.getOTAMenuTable = function(self, ...)
        local menu = original(self, ...)
        local item = menu and menu.sub_item_table and menu.sub_item_table[1]
        if not (item and item.callback) then return menu end
        local plain = item.callback
        item.callback = function(...)
            local ok, done = pcall(require("ink/dialogos").working, "Buscando actualizaciones…", true)
            if not ok or not done then return plain(...) end
            local NetworkMgr = require("ui/network/manager")
            NetworkMgr:runWhenOnline(function()
                -- La búsqueda detiene la pantalla un momento: la tarjeta ya está pintada.
                local good, err = pcall(OTAManager.fetchAndProcessUpdate, OTAManager)
                done()
                if not good then require("logger").warn("iNK actualizaciones:", err) end
            end)
            -- Si no hay red, el aviso de KOReader pide conectarse: la tarjeta sobra.
            require("ui/uimanager"):nextTick(done)
        end
        return menu
    end
end

return M
