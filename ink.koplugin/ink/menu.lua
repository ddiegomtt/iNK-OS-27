local Settings = require("ink/settings")

local M = {}

local function notify(text)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{ text = text })
end

-- `state`: { settings, applied (snapshot), report, reason }.
function M.build(state)
    if not state.settings then
        return { { text = "No disponible: " .. state.reason,
                   keep_menu_open = true,
                   callback = function() notify(state.reason) end } }
    end
    local S = state.settings

    local function dirty()
        for k, v in pairs(state.applied) do
            if S.get(k) ~= v then return true end
        end
        return false
    end

    local function toggle(label, name)
        return {
            text = label,
            checked_func = function() return S.get(name) end,
            callback = function() S.set(name, not S.get(name)) end,
        }
    end

    local function choice(label, name)
        local sub = {}
        for _, c in ipairs(Settings.CHOICES[name]) do
            sub[#sub + 1] = {
                text = c[2], radio = true,
                checked_func = function() return S.get(name) == c[1] end,
                callback = function() S.set(name, c[1]) end,
            }
        end
        return { text = label, sub_item_table = sub }
    end

    local presets = {}
    for _, p in ipairs(Settings.PRESETS) do
        presets[#presets + 1] = {
            text = p.label, radio = true,
            checked_func = function() return S.matchesPreset(p) end,
            callback = function() S.applyPreset(p.id) end,
        }
    end

    local items = {}
    if state.safe then
        items[#items + 1] = {
            text = "MODO SEGURO: el tema está apagado",
            keep_menu_open = true,
            callback = function() notify("Motivo: " .. tostring(state.safe)) end,
        }
        items[#items + 1] = {
            text = "Reintentar el tema (reiniciar KOReader)",
            callback = function()
                pcall(require("ink/seguro").release, state.seguro_path)
                require("ui/uimanager"):askForRestart()
            end,
            separator = true,
        }
    end
    items[#items + 1] = toggle("Modo pruebas: apagar el tema tras un cierre inesperado", "test_mode")
    items[#items + 1] = toggle("Modo minimalista iNK", "enabled")
    local items_rest = {
        { text = "Preajustes", sub_item_table = presets, separator = true },
        choice("Esquinas", "corners"),
        choice("Contraste", "contrast"),
        choice("Tamaño de texto", "text"),
        {
            text = "Biblioteca: portadas",
            sub_item_table = {
                choice("Diseño de la biblioteca", "library"),
                choice("Texto bajo la portada", "captions"),
                choice("Forma de las portadas", "cover_shape"),
                choice("Borde de las portadas", "cover_border"),
                choice("Zoom de la portada (recorta el borde negro)", "cover_zoom"),
                choice("Separación horizontal", "gap_h"),
                choice("Separación vertical", "gap_v"),
                choice("Marca de esquina (libro abierto)", "dogear"),
            },
        },
        {
            text = "Medidas finas: tamaño, ancho, alto y espacio",
            sub_item_table_func = function()
                local groups = {}
                for _, group in ipairs(Settings.FINE) do
                    local sub = {}
                    for _, o in ipairs(group) do sub[#sub + 1] = choice(o[2], o[1]) end
                    groups[#groups + 1] = { text = group.group, sub_item_table = sub }
                end
                return groups
            end,
        },
        {
            text = "Menús y centro de control",
            sub_item_table = {
                choice("Tamaño de las medidas estilo iOS", "ios_scale"),
                choice("Filas de los menús de KOReader", "menu_style"),
                choice("Efecto al tocar una fila o pestaña", "menu_tap"),
                choice("Esquinas inferiores del menú superior", "menu_corners"),
                choice("Borde del menú superior", "menu_edge"),
                choice("Espacio de la barra de pestañas superior", "tab_space"),
                toggle("Centro de control (arriba a la derecha)", "control"),
                choice("Ajustes del lector (menú inferior)", "reader_sheet"),
                toggle("Diálogos y avisos de KOReader estilo iOS", "dialogs"),
                toggle("Letra Inter en todo KOReader", "ui_font"),
                toggle("Transiciones deslizantes", "motion"),
                toggle("iNK en lugar de la biblioteca de KOReader", "hide_library"),
            },
        },
    }

    for _, it in ipairs(items_rest) do items[#items + 1] = it end

    items[#items].separator = true
    items[#items + 1] = {
        text = "Restablecer opciones del tema",
        keep_menu_open = true,
        callback = function()
            S.reset()
            notify("Opciones restablecidas. Aplica los cambios para verlas.")
        end,
    }
    items[#items + 1] = {
        text = "Diagnóstico",
        keep_menu_open = true,
        callback = function()
            local lines = {}
            for _, r in ipairs(state.report or {}) do
                lines[#lines + 1] = (r.ok and "OK     " or "FALLO  ") .. r.id
                    .. (r.err and ("\n  " .. r.err) or "")
            end
            if state.stagger_error then
                lines[#lines + 1] = "FALLO  celdas_de_biblioteca\n  " .. state.stagger_error
            end
            local Guard = require("ink/guard")
            if Guard.last then lines[#lines + 1] = "ÚLTIMO ERROR  " .. Guard.last end
            if #lines == 0 then lines[1] = state.reason or "Tema desactivado." end
            notify(table.concat(lines, "\n"))
        end,
    }
    items[#items + 1] = {
        text = "Aplicar cambios (reiniciar KOReader)",
        enabled_func = dirty,
        callback = function() require("ui/uimanager"):askForRestart() end,
    }
    return items
end

return M
