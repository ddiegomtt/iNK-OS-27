-- Avisos, preguntas y ventanas de KOReader con la forma de iOS 27, vestidos
-- desde las piezas que todos comparten. Sin animaciones: en tinta electrónica
-- cada cuadro intermedio deja rastro.

local M = {}

-- En la distribución iNK (KOReader con archivos propios) estas piezas ya vienen
-- hechas en el propio KOReader: el plugin no las vuelve a cambiar.
function M.native()
    local ok, DS = pcall(require, "datastorage")
    if not (ok and DS and DS.getDataDir) then return false end
    local f = io.open(DS:getDataDir() .. "/INK_VERSION", "r")
    if f then f:close() return true end
    return false
end

-- Radios (dp) a partir del radio del tema; 0 = esquinas rectas.
function M.radii(theme_radius)
    return math.floor(theme_radius * 1.6 + 0.5), math.floor(theme_radius * 1.3 + 0.5)
end

function M.dialogs(c, expect)
    if M.native() then return end  -- tamaños de esquina y avisos: ya en el KOReader de iNK
    local Size = c.require("ui/size")
    expect(Size, "radius", "table", "Size")
    local window, button = M.radii(c.theme.radius)
    Size.radius.window = c.Screen:scaleBySize(window)
    Size.radius.button = c.Screen:scaleBySize(button)
    if Size.border and c.theme.radius > 0 then
        Size.border.window = math.max(1, c.Screen:scaleBySize(1))
    end
    -- El aviso breve de arriba viene con esquinas rectas: pasa a cápsula.
    local Notification = c.require("ui/widget/notification")
    expect(Notification, "init", "function", "Notification")
    local init = Notification.init
    function Notification:init(...)
        init(self, ...)
        if self.frame and self.frame.getSize and c.theme.radius > 0 then
            local ok, size = pcall(self.frame.getSize, self.frame)
            if ok then self.frame.radius = math.floor(size.h / 2) end
        end
    end
end

-- La letra de toda la interfaz de KOReader pasa a Inter. Las de ancho fijo
-- (terminal, código) y las de respaldo para otros alfabetos no se tocan.
function M.fonts(c, expect)
    if M.native() then return end  -- la letra Inter ya viene en el KOReader de iNK
    local Font = c.require("ui/font")
    expect(Font, "fontmap", "table", "Font")
    expect(Font, "getFace", "function", "Font")
    local function usable(file)
        local path = c.plugin_dir .. "iosconfig/fonts/" .. file
        for _, candidate in ipairs({ "../" .. (path:gsub("^%./", "")), path }) do
            local ok, face = pcall(Font.getFace, Font, candidate, 16)
            if ok and face then return candidate end
        end
    end
    local regular, bold = usable("Inter-Regular.otf"), usable("Inter-Bold.otf")
    if not (regular and bold) then error("no se pudo cargar Inter", 0) end
    local swap = { ["NotoSans-Regular.ttf"] = regular, ["NotoSans-Bold.ttf"] = bold }
    local changes = {}
    for key, file in pairs(Font.fontmap) do
        if swap[file] then changes[key] = swap[file] end
    end
    for key, file in pairs(changes) do Font.fontmap[key] = file end
end

return M
