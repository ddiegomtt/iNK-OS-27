-- Medidas y cálculos puros del panel "Centro de control" (sin KOReader).

local M = {}
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local function round(v) return floor(v + 0.5) end

-- Reparto del panel de ajustes rápidos de ancho `inner_w`: una rejilla de
-- columnas iguales. Los deslizadores (0, 1 o 2) ocupan una columna y dos filas;
-- después van 4 columnas de círculos (2 filas). Todo mide `col` de ancho.
-- `size_f` y `gap_f` (1 = como el diseño) escalan los botones y su separación.
function M.layout(inner_w, n_sliders, size_f, gap_f)
    size_f, gap_f = size_f or 1, gap_f or 1
    local gap = max(4, round(inner_w * 0.022 * gap_f))
    local cols = n_sliders + 4
    local col = floor((inner_w - (cols - 1) * gap) / cols)     -- lo máximo que cabe
    col = min(col, round(inner_w * 0.125 * size_f))
    col = max(8, col)
    return {
        gap = gap, cols = cols, col = col, sw = col, d = col, g = gap,
        bh = 2 * col + gap,
        total_w = cols * col + (cols - 1) * gap,
        corner = round(col * 0.42),
        pill_w = floor((inner_w - gap) / 2), pill_h = round(col * 0.7),
    }
end

-- Medio ancho de una píldora de ancho `w` y alto `h` (radio w/2) en la fila `y`
-- (0 = la de arriba), o 0 fuera de ella.
function M.pillHalf(w, h, y)
    local r = w / 2
    local cy = y + 0.5
    if cy < 0 or cy > h then return 0 end
    local dy
    if cy < r then dy = r - cy elseif cy > h - r then dy = cy - (h - r) else return r end
    return sqrt(max(0, r * r - dy * dy))
end

-- Valor bajo la posición `y` de pantalla: sube hacia arriba.
function M.valueAt(y, top, h, vmin, vmax)
    local frac = h > 0 and (top + h - y) / h or 0
    frac = max(0, min(1, frac))
    return vmin + round(frac * (vmax - vmin))
end

-- Alto relleno de la barra para `value`.
function M.fillHeight(value, vmin, vmax, h)
    local range = vmax - vmin
    if range <= 0 then return 0 end
    return round(max(0, min(1, (value - vmin) / range)) * h)
end

-- Busca, entre los upvalues de `fn` y de las funciones que cita (hasta
-- `depth` niveles), los llamados como los de `wanted` (tabla nombre -> true).
-- Devuelve { nombre = { value=, fn=, idx= } }.
function M.findUpvalues(fn, wanted, depth)
    local found, seen = {}, {}
    local function walk(f, level)
        if type(f) ~= "function" or seen[f] or level > depth then return end
        seen[f] = true
        local i = 1
        while true do
            local name, val = debug.getupvalue(f, i)
            if not name then break end
            if wanted[name] and not found[name] then found[name] = { value = val, fn = f, idx = i } end
            i = i + 1
        end
        i = 1
        while true do
            local name, val = debug.getupvalue(f, i)
            if not name then break end
            if type(val) == "function" then walk(val, level + 1) end
            i = i + 1
        end
    end
    walk(fn, 0)
    return found
end

return M
