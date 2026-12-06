-- Sistema de diseño: traduce las opciones a valores concretos.
-- Módulo puro (sin dependencias de KOReader). Medidas en dp.

local M = {}

local CORNERS = { square = 0, soft = 8, ios = 14, round = 20 }

-- Grises de 8 bits (0x00 negro, 0xFF blanco), todos múltiplos de 0x11: son
-- los 16 niveles de un panel E-Ink, así no requieren tramado.
-- ink: negro de las piezas de alto contraste.
local PALETTE = {
    standard = { text_dim = 0x66, fill = 0xEE, pill = 0xDD, ink = 0x22 },
    high     = { text_dim = 0x44, fill = 0xEE, pill = 0xCC, ink = 0x11 },
    max      = { text_dim = 0x22, fill = 0xEE, pill = 0xCC, ink = 0x00 },
}

-- Portadas y menú superior (dp).
local COVER_RADIUS = { square = 0, soft = 8, ios = 14, round = 20 }
local MENU_RADIUS = { square = 0, soft = 8, round = 24, design = 0 }
local GAP = { tighter = -12, tight = -6, none = 0, small = 4, medium = 8, large = 14 }
local COVER_ZOOM = { none = 0, light = 0.02, medium = 0.04, strong = 0.07 }

local TEXT_SCALE = { s = 0.9, m = 1.0, l = 1.12, xl = 1.25 }
local TYPE = { FS_BODY = 18, FS_DETAIL = 15, FS_CAPTION = 13 }

-- Porcentaje de los ajustes finos ("110" -> 1.1); sin valor, 1.
local function f(v) return (tonumber(v) or 100) / 100 end

function M.build(o)
    local fonts = {}
    for name, base in pairs(TYPE) do
        fonts[name] = math.floor(base * TEXT_SCALE[o.text] + 0.5)
    end
    local radius = CORNERS[o.corners]
    return {
        cover = {
            radius = o.cover_shape == "theme" and radius or COVER_RADIUS[o.cover_shape],
            border = o.cover_border, gap_h = GAP[o.gap_h], gap_v = GAP[o.gap_v],
            hide_dogear = o.dogear == "hide", zoom = COVER_ZOOM[o.cover_zoom],
        },
        reader_sheet = o.reader_sheet ~= "off",
        qs = { size = f(o.qs_size), gap = f(o.qs_gap) },
        control = o.control,
        menu_radius = o.menu_corners == "theme" and radius or MENU_RADIUS[o.menu_corners],
        menu_radius_u = o.menu_corners == "design" and 253 * f(o.qs_radius) or nil,   -- 253 u = 101 px en 1072 de ancho
        radius     = radius,
        gray       = PALETTE[o.contrast],
        fonts      = fonts,
        menu_edge  = o.menu_edge,
        tab_space  = o.tab_space,
        menu_style = o.menu_style,
        ios_scale  = o.ios_scale,
        menu_tap   = o.menu_tap,
        library    = o.library,
        captions   = tonumber(o.captions) or 2,
        dialogs    = o.dialogs,
        ui_font    = o.ui_font,
        motion     = o.motion,
    }
end

return M
