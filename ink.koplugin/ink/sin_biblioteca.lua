-- La biblioteca de archivos de KOReader no se muestra: cuando quedaría a la
-- vista, iNK pone encima su inicio; si KOReader la había llevado a otra carpeta,
-- esa carpeta se abre en Archivos de iNK.

local logger = require("logger")
local UIManager = require("ui/uimanager")

local M = { allow = false, path = nil }

local opts

local function files()
    local FileManager = package.loaded["apps/filemanager/filemanager"]
    return FileManager and FileManager.instance
end

function M.check()
    if M.allow or not opts or not opts.enabled() then return end
    local reader = package.loaded["apps/reader/readerui"]
    if reader and reader.instance then return end
    local fm = files()
    -- Mientras se seleccionan varios archivos, la biblioteca es necesaria.
    if not fm or fm.selected_files then return end
    if UIManager:getTopmostVisibleWidget() ~= fm then return end
    local path = fm.file_chooser and fm.file_chooser.path
    local moved = M.path and path and path ~= M.path
    M.path = path
    opts.home(fm)
    if moved then opts.folder(path) end
end

local function guarded()
    local ok, err = pcall(M.check)
    if not ok then logger.warn("ink: biblioteca:", err) end
end

local function later()
    UIManager:unschedule(guarded)
    UIManager:scheduleIn(0.05, guarded)
end

-- Al abrir el inicio: vuelve a vigilar y recuerda dónde estaba la biblioteca.
function M.seen()
    M.allow = false
    local fm = files()
    M.path = fm and fm.file_chooser and fm.file_chooser.path or M.path
end

function M.install(o)
    opts = o
    if M.installed or type(UIManager.getTopmostVisibleWidget) ~= "function" then return end
    M.installed = true
    -- Al cerrar algo puede quedar a la vista; y KOReader también la vuelve a
    -- mostrar por su cuenta (al girar, o al recrearla) sin cerrar nada.
    for _, name in ipairs({ "close", "show" }) do
        local original = UIManager[name]
        if original then
            UIManager[name] = function(self, widget, ...)
                local res = original(self, widget, ...)
                -- Al mostrarse la biblioteca, el inicio se pone en el mismo ciclo,
                -- antes de que KOReader alcance a pintarla (al cerrar un libro,
                -- desde el menú del lector, al final del libro, etc.: todos pasan
                -- por aquí).
                if name == "show" and widget ~= nil and widget == files() then guarded() end
                later()
                return res
            end
        end
    end
end

return M
