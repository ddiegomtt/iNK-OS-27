-- Geometría del dock. Módulo puro: cada forma se describe por columnas
-- (borde superior e inferior de cada x), lo que basta para píldoras, círculos
-- y la muesca central.

local M = {}

local sqrt, floor, ceil, max, min = math.sqrt, math.floor, math.ceil, math.max, math.min

-- Reparto vertical dentro de la celda de pestaña (alto `bar_h`). Nada sale de
-- la franja táctil. Con botón central (`raised`) el círculo ocupa
-- casi todo el alto y sobresale bien por encima de una píldora algo más baja;
-- sin él la píldora es más alta.
--   d: diámetro; top: borde superior del círculo; pill_top / pill_h: píldora;
--   cy: centro del círculo medido desde el borde superior de la píldora;
--   gap: separación entre el círculo y la muesca.
function M.layout(bar_h, raised, circle, centered)
    local d = floor(bar_h * (circle or 0.92))
    if d % 2 == 1 then d = d - 1 end
    if raised and centered then
        -- Círculo y píldora comparten centro: sobresale igual por arriba y
        -- por abajo, y queda en el medio de la celda.
        local pill_h = floor(bar_h * 0.66)
        if (bar_h - pill_h) % 2 == 1 then pill_h = pill_h - 1 end
        local top = floor((bar_h - d) / 2)
        local pill_top = floor((bar_h - pill_h) / 2)
        return { d = d, top = top, pill_top = pill_top, pill_h = pill_h,
                 cy = top + d / 2 - pill_top, gap = max(2, floor(bar_h * 0.035)), centered = true }
    end
    local top = 0
    local pill_top = floor(bar_h * (raised and 0.34 or 0.28))
    return { d = d, top = top, pill_top = pill_top, pill_h = bar_h - pill_top,
             cy = top + d / 2 - pill_top, gap = max(2, floor(bar_h * 0.035)) }
end

-- Profundidad de la muesca a distancia `dx` del centro: arco de radio `n`,
-- centrado `c` por debajo del borde plano, unido a él con curvas de radio `f`
-- (requiere f > c).
function M.notchDepth(dx, n, f, c)
    c = c or 0
    dx = math.abs(dx)
    local xf = sqrt((n + f) ^ 2 - (f - c) ^ 2)
    if dx >= xf then return 0 end
    if dx >= xf * n / (n + f) then
        return f - sqrt(max(0, f * f - (xf - dx) ^ 2))
    end
    return c + sqrt(max(0, n * n - dx * dx))
end

-- Píldora de w×h (extremos semicirculares). `notch` opcional: { cx, n, f, c }.
function M.pill(w, h, notch)
    local r = min(h, w) / 2
    local top, bottom = {}, {}
    for i = 0, w - 1 do
        local x = i + 0.5
        local edge = min(x, w - x)
        local inset = 0
        if edge < r then inset = r - sqrt(max(0, r * r - (r - edge) ^ 2)) end
        local t = inset
        if notch then t = max(t, M.notchDepth(x - notch.cx, notch.n, notch.f, notch.c)) end
        local b = h - inset
        if notch and notch.cb then b = min(b, h - M.notchDepth(x - notch.cx, notch.n, notch.fb or notch.f, notch.cb)) end
        top[i], bottom[i] = t, b
    end
    return top, bottom
end

-- Contorno interior de grosor uniforme `bw` (erosión de la forma). Devuelve
-- nil en las columnas sin relleno.
function M.erode(w, top, bottom, bw)
    local itop, ibottom = {}, {}
    local reach = ceil(bw)
    for i = 0, w - 1 do
        local t, b = -math.huge, math.huge
        for k = -reach, reach do
            local dx = min(math.abs(k), bw)
            local dy = sqrt(max(0, bw * bw - dx * dx))
            local j = i + k
            if j < 0 or j >= w then
                if math.abs(k) <= bw then t, b = math.huge, -math.huge end
            else
                t = max(t, top[j] + dy)
                b = min(b, bottom[j] - dy)
            end
        end
        if b > t then itop[i], ibottom[i] = t, b end
    end
    return itop, ibottom
end

-- Mezcla de dos grises de 8 bits, ajustada a los 16 niveles del panel.
function M.mix(from, to, alpha)
    return floor((from + (to - from) * alpha) / 17 + 0.5) * 17
end

-- Tramos verticales { y, h, gray } de una columna entre `t` y `b`, con el
-- píxel de cada borde mezclado con `under` (antialias).
local function column(out, t, b, gray, under)
    local y0, y1 = ceil(t), floor(b)
    if y0 > y1 then return end
    if y0 > t then out[#out + 1] = { y0 - 1, 1, M.mix(under, gray, y0 - t) } end
    if y1 > y0 then out[#out + 1] = { y0, y1 - y0, gray } end
    if b > y1 then out[#out + 1] = { y1, 1, M.mix(under, gray, b - y1) } end
end

-- Rectángulos { x, y, w, h, gray } de una forma con relleno `fill` y, si
-- `bw` > 0, contorno `line`. Las columnas iguales se fusionan para pintar con
-- pocas llamadas. `paper` es el gris que hay debajo.
function M.rects(w, top, bottom, fill, line, bw, paper)
    local itop, ibottom
    if bw > 0 then itop, ibottom = M.erode(w, top, bottom, bw) end
    local rects, prev, prev_key = {}, nil, nil
    for i = 0, w - 1 do
        local spans = {}
        if bw > 0 then
            column(spans, top[i], bottom[i], line, paper)
            if itop[i] then column(spans, itop[i], ibottom[i], fill, line) end
        else
            column(spans, top[i], bottom[i], fill, paper)
        end
        local parts = {}
        for n, s in ipairs(spans) do parts[n] = s[1] .. "," .. s[2] .. "," .. s[3] end
        local key = table.concat(parts, ";")
        if key == prev_key then
            for _, r in ipairs(prev) do r.w = r.w + 1 end
        else
            prev, prev_key = {}, key
            for n, s in ipairs(spans) do
                prev[n] = { x = i, y = s[1], w = 1, h = s[2], gray = s[3] }
                rects[#rects + 1] = prev[n]
            end
        end
    end
    return rects
end

return M
