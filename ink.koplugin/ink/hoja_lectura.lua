-- Ajustes del lector (menú inferior de KOReader) como hoja estilo iPad: panel
-- Liquid Glass separado de los lados y pegado abajo. Es el plugin
-- "iosconfig" incorporado: solo cambia la apariencia; las opciones salen de
-- KOReader y cada toque llama a los mismos métodos de ConfigDialog.
-- El dibujo está en iosconfig/sheet.lua (con su tipografía e iconos).
--
-- Se activa con la opción "Ajustes del lector estilo iPad". Sin pantalla
-- táctil se usa siempre el menú original. Si el plugin independiente
-- "iosconfig" ya está instalado, se deja a ese.

local M = {}

-- Un error al dibujar o al tocar la hoja cerraba KOReader entero. Se atrapa,
-- se avisa con `fail(error, config)` y KOReader sigue abierto.
function M.protect(class, fail)
    local paint, dispatch = class.paintTo, class.dispatch
    class.paintTo = function(self, ...)
        local ok, err = pcall(paint, self, ...)
        if not ok then fail(err, self.config) end
    end
    class.dispatch = function(self, ...)
        local ok, res = pcall(dispatch, self, ...)
        if ok then return res end
        fail(res, self.config)
        return true
    end
end

function M.install(c, expect)
    local ConfigDialog = c.require("ui/widget/configdialog")
    expect(ConfigDialog, "update", "function", "ConfigDialog")
    expect(ConfigDialog, "onShowConfigPanel", "function", "ConfigDialog")
    if ConfigDialog.iosconfig_installed then return end     -- ya lo hace iosconfig.koplugin
    ConfigDialog.iosconfig_installed = true

    local Device = c.require("device")
    local UIManager = c.require("ui/uimanager")
    local logger = c.require("logger")
    local dir = (c.plugin_dir or "./") .. "iosconfig/"

    -- La hoja se carga al primer uso: así no pesa en el arranque ni falla
    -- si falta algún módulo del lector (por ejemplo, en el gestor de archivos).
    local Sheet
    local function sheet()
        if Sheet == nil then
            local ok, res = pcall(dofile, dir .. "sheet.lua")
            if ok and type(res) == "table" then
                Sheet = res
                M.protect(res, function(err, config)
                    logger.warn("ink: hoja de ajustes del lector:", err)
                    Sheet = false           -- desde ahora, el menú original
                    UIManager:nextTick(function()
                        if config and config.dialog_frame then
                            config:update()
                            UIManager:setDirty("all", "ui")
                        end
                    end)
                end)
            else
                logger.warn("ink: hoja de ajustes del lector:", res)
                Sheet = false
            end
        end
        return Sheet or nil
    end
    local function styled() return Device:isTouchDevice() and sheet() ~= nil end

    local original_update = ConfigDialog.update
    local original_show = ConfigDialog.onShowConfigPanel

    function ConfigDialog:update()
        if not styled() then return original_update(self) end
        local old = self.dialog_frame and self.dialog_frame.dimen
        local ok, frame = pcall(function() return sheet():new{ config = self } end)
        if not ok then
            logger.warn("ink: hoja de ajustes del lector:", frame)
            Sheet = false
            return original_update(self)
        end
        self.layout = nil                       -- sin navegación por teclas
        self.dialog_frame = frame
        self[1] = self.dialog_frame
        if old and old.h > self.dialog_frame.dimen.h then
            UIManager:setDirty("all", "ui", old:copy())   -- repinta lo destapado
        end
    end

    function ConfigDialog:onShowConfigPanel(index)
        if not styled() then return original_show(self, index) end
        local old = self.dialog_frame and self.dialog_frame.dimen:copy()
        self.panel_index = index
        self:update()
        UIManager:setDirty("all", function()
            local new = self.dialog_frame.dimen
            return "ui", old and old:combine(new) or new
        end)
        return true
    end
end

return M
