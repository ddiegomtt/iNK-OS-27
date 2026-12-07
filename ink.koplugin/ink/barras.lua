-- Al abrir el menú superior del lector, el inferior no se abre con él.
--
-- KOReader abre los dos a la vez (su ajuste "show_bottom_menu", activado de
-- fábrica). Aquí no se cambia ese ajuste guardado: mientras se atiende el
-- gesto del menú superior se ignora la orden de abrir el inferior, y si ya
-- estaba abierto se cierra. El inferior se sigue abriendo desde abajo.

local M = {}

function M.install(c, expect)
    local ReaderMenu = c.require("apps/reader/modules/readermenu")
    local ReaderConfig = c.require("apps/reader/modules/readerconfig")
    local Event = c.require("ui/event")
    expect(ReaderMenu, "onShowMenu", "function", "ReaderMenu")
    expect(ReaderMenu, "onSwipeShowMenu", "function", "ReaderMenu")
    expect(ReaderMenu, "onTapShowMenu", "function", "ReaderMenu")
    expect(ReaderConfig, "onShowConfigMenu", "function", "ReaderConfig")
    if ReaderMenu._sios_barras then return end
    ReaderMenu._sios_barras = true

    local from_top = 0          -- > 0 mientras se atiende el menú superior

    local open_bottom = ReaderConfig.onShowConfigMenu
    function ReaderConfig:onShowConfigMenu(...)
        if from_top > 0 then return true end
        return open_bottom(self, ...)
    end

    for _, name in ipairs({ "onSwipeShowMenu", "onTapShowMenu", "onPressMenu" }) do
        local original = ReaderMenu[name]
        if original then
            ReaderMenu[name] = function(self, ...)
                from_top = from_top + 1
                local ok, res = pcall(original, self, ...)
                from_top = from_top - 1
                if not ok then
                    -- Un complemento de terceros (p. ej. el lector de manga) falló en el
                    -- gesto: se anota y se sigue, en vez de cerrar KOReader.
                    require("ink/guard").record("barras." .. name, res)
                    return true
                end
                return res
            end
        end
    end

    local show_top = ReaderMenu.onShowMenu
    function ReaderMenu:onShowMenu(tab_index, do_not_show, ...)
        if not do_not_show and self.ui then
            self.ui:handleEvent(Event:new("CloseConfigMenu"))
        end
        return show_top(self, tab_index, do_not_show, ...)
    end
end

return M
