-- Opciones persistentes, en un archivo propio: settings/ink.lua.

local M = {}

-- Prefijo que usaban las versiones anteriores (0.45 o menos) para guardar sus
-- opciones; solo sirve para traerlas una vez.
local OLD_PREFIX = "simpleui_ios_"

-- Escalas en porcentaje del diseño: { "100", "100 %" }, ...
local function pct(from, to, step)
    local list = {}
    for v = from, to, step do list[#list + 1] = { tostring(v), v .. " %" } end
    return list
end

-- Ajustes finos de medidas (todos 100 % = el diseño tal cual):
-- { opción, etiqueta, desde, hasta, paso }.
M.FINE = {
    { group = "Centro de control",
      { "qs_size",    "Tamaño de botones y sliders",          70, 130, 10 },
      { "qs_gap",     "Espacio entre botones",                50, 200, 25 } },
    { group = "Menú superior",
      { "qs_radius",  "Redondeo de las esquinas inferiores",  0, 150, 25 } },
}

local GAPS = { { "tighter", "Muy pegadas" }, { "tight", "Pegadas" }, { "none", "Sin separación" },
               { "small", "Pequeña" }, { "medium", "Media" }, { "large", "Grande" } }

-- Opciones de lista, en orden de menú: { valor, etiqueta }.
M.CHOICES = {
    corners  = { { "square", "Rectas" }, { "soft", "Suaves" }, { "ios", "iOS" }, { "round", "Muy redondas" } },
    contrast = { { "standard", "Estándar" }, { "high", "Alto" }, { "max", "Máximo (B/N)" } },
    text     = { { "s", "Pequeño" }, { "m", "Normal" }, { "l", "Grande" }, { "xl", "Muy grande" } },
    library  = { { "stagger", "Portadas intercaladas" }, { "original", "Como KOReader" } },
    captions = { { "2", "Título y autor" }, { "1", "Solo título" }, { "0", "Sin texto" } },
    cover_shape  = { { "theme", "Como las esquinas del tema" }, { "square", "Rectas" }, { "soft", "Suaves" },
                     { "ios", "iOS" }, { "round", "Muy redondas" } },
    cover_border = { { "thin", "Borde negro fino" }, { "bold", "Borde negro grueso" }, { "none", "Sin borde (solo recorte)" } },
    cover_zoom   = { { "none", "Sin zoom" }, { "light", "Ligero" }, { "medium", "Medio" }, { "strong", "Fuerte" } },
    gap_h        = GAPS,
    gap_v        = GAPS,
    dogear       = { { "show", "Mostrar" }, { "hide", "Quitar" } },
    ios_scale    = { { "compact", "Compacto (medidas de iOS)" }, { "normal", "Normal" }, { "large", "Grande" }, { "proportional", "Proporcional a la pantalla" } },
    menu_tap     = { { "none", "Sin destello (rápido)" }, { "original", "Fila en negro, como KOReader" } },
    menu_style   = { { "ios", "Tarjetas estilo iOS" }, { "original", "Como KOReader" } },
    reader_sheet = { { "on", "Hoja estilo iPad" }, { "off", "Menú original de KOReader" } },
    tab_space    = { { "tight", "Justo" }, { "normal", "Normal" }, { "wide", "Amplio" } },
    menu_edge    = { { "shadow", "Sombra abajo, sin borde" }, { "line", "Borde negro (como KOReader)" }, { "none", "Sin borde ni sombra" } },
    menu_corners = { { "design", "Del diseño (253 u)" }, { "theme", "Como el tema" }, { "square", "Rectas" }, { "soft", "Suaves" }, { "round", "Muy redondas" } },
}

M.DEFAULTS = {
    enabled = true,
    test_mode = true,
    dialogs = true,
    ui_font = true,
    motion = true,
    hide_library = true,
    control = true,
    corners = "ios", contrast = "high", text = "m",
    library = "stagger", captions = "2",
    cover_shape = "theme", cover_border = "thin", gap_h = "none", cover_zoom = "none", gap_v = "none", dogear = "show",
    reader_sheet = "on", menu_style = "ios", menu_tap = "none", ios_scale = "normal",
    menu_corners = "design", menu_edge = "shadow", tab_space = "normal",
}

for _, group in ipairs(M.FINE) do
    for _, o in ipairs(group) do
        M.CHOICES[o[1]] = pct(o[3], o[4], o[5])
        M.DEFAULTS[o[1]] = "100"
    end
end

M.PRESETS = {
    { id = "ios", label = "iOS E-Ink", values = { corners = "ios", contrast = "high", text = "m" } },
    { id = "compact", label = "Compacto (6 pulgadas)", values = { corners = "soft", contrast = "high", text = "s" } },
    { id = "contrast", label = "Contraste máximo", values = { corners = "ios", contrast = "max", text = "l" } },
}

local function isValid(name, value)
    local list = M.CHOICES[name]
    if not list then return type(value) == "boolean" end
    for _, c in ipairs(list) do
        if c[1] == value then return true end
    end
    return false
end

-- `store`: un LuaSettings (readSetting, saveSetting, delSetting, flush).
function M.new(store)
    local S = {}

    function S.get(name)
        local v = store:readSetting(name)
        if v ~= nil and isValid(name, v) then return v end
        return M.DEFAULTS[name]
    end

    local function put(name, value)
        if M.DEFAULTS[name] ~= nil and isValid(name, value) then
            store:saveSetting(name, value)
        end
    end

    function S.set(name, value)
        put(name, value)
        store:flush()
    end

    function S.snapshot()
        local t = {}
        for name in pairs(M.DEFAULTS) do t[name] = S.get(name) end
        return t
    end

    function S.applyPreset(id)
        for _, preset in ipairs(M.PRESETS) do
            if preset.id == id then
                for k, v in pairs(preset.values) do put(k, v) end
                store:flush()
                return true
            end
        end
        return false
    end

    function S.matchesPreset(preset)
        for k, v in pairs(preset.values) do
            if S.get(k) ~= v then return false end
        end
        return true
    end

    function S.reset()
        for name in pairs(M.DEFAULTS) do store:delSetting(name) end
        store:flush()
    end

    -- Una sola vez: trae las opciones guardadas por la versión anterior.
    -- `old`: la tabla de claves de aquel archivo, o nil si no existe.
    function S.migrate(old)
        if store:readSetting("migrated") then return 0 end
        local n = 0
        if type(old) == "table" then
            for name in pairs(M.DEFAULTS) do
                local v = old[OLD_PREFIX .. name]
                if v ~= nil and isValid(name, v) then put(name, v); n = n + 1 end
            end
            if old[OLD_PREFIX .. "qs_layout"] == "classic" then put("control", false) end
        end
        store:saveSetting("migrated", true)
        store:flush()
        return n
    end

    return S
end

return M
