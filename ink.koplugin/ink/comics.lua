-- Cómics y manga con Meguru: con qué se abren y sus opciones dentro de Ajustes.
-- Habla con Meguru solo si está instalado; si no, todo esto no aparece.

local M = {}

local function mod(name)
    local ok, m = pcall(require, "meguru/" .. name)
    return ok and type(m) == "table" and m or nil
end

function M.available()
    return mod("association") ~= nil and mod("settings") ~= nil
end

---------------------------------------------------------------- Abrir con

-- "meguru" o "koreader" para los .cbz.
function M.opensWith()
    local a = mod("association")
    return a and a.holds() and "meguru" or "koreader"
end

function M.setOpensWith(which)
    local a = mod("association")
    if not a then return false end
    if which == "meguru" then return a.claim() end
    a.release()
    return true
end

function M.label(which) return which == "meguru" and "Meguru" or "Lector de KOReader" end

---------------------------------------------------------------- Opciones

local function toggle(key, label)
    local S = mod("settings")
    return { label = label, get = function() return S.get(key) and true or false end,
        flip = function() S.toggle(key) end }
end

-- Interruptores de Meguru que valen para todos los libros. Las de un libro
-- abierto (siguiente en la serie, barra de estado, recordar por serie) siguen
-- en el menú del lector, que es donde se pueden aplicar.
function M.switches()
    local S, Base = mod("settings"), mod("driver/base")
    if not S then return {}, {} end
    local reading = {
        toggle("refresh_each_page", "Refresco completo en cada página"),
        toggle("panel_edge_swipe", "Gestos de borde en vistas de panel"),
        toggle("exclude_statistics", "Excluir de las estadísticas"),
        toggle("comic_info", "Leer ComicInfo.xml de los .cbz"),
    }
    local servers = { toggle("marker_server_dir", "Subcarpeta por servidor") }
    local ok = pcall(function()
        Base.loadDrivers()
        local Progress, Cover = mod("progress"), mod("seriescover")
        for i = 1, #(Progress and Progress.KINDS or {}) do
            local kind = Progress.KINDS[i]
            servers[#servers + 1] = toggle(Progress.settingFor(kind), "Informar el avance a " .. Base.kindLabel(kind))
        end
        for i = 1, #(Cover and Cover.KINDS or {}) do
            local kind = Cover.KINDS[i]
            servers[#servers + 1] = toggle(Cover.settingFor(kind), "Portadas de carpeta de " .. Base.kindLabel(kind))
        end
    end)
    if not ok then servers = { servers[1] } end
    return reading, servers
end

function M.markerDir()
    local Marker = mod("marker")
    return Marker and Marker.baseDir() or "—"
end

function M.chooseMarkerDir(done)
    local Open = mod("ui/open")
    if Open then Open.chooseMarkerDir(done) end
end

---------------------------------------------------------------- Menú de KOReader

-- Las opciones globales ya están en Ajustes: Meguru deja de ponerlas en
-- Herramientas. Dentro de un libro su menú sigue igual.
function M.attach(ui)
    if not ui then return end
    require("ui/uimanager"):nextTick(function()
        local plugin = ui.meguru
        if type(plugin) ~= "table" or plugin._ink_menu then return end
        local original = plugin.addToMainMenu
        if type(original) ~= "function" then return end
        plugin._ink_menu = true
        plugin.addToMainMenu = function(self, items, ...)
            if self.ui and self.ui.document then return original(self, items, ...) end
        end
    end)
end

return M
