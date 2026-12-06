-- Formas circulares para los widgets. Módulo puro: cada forma devuelve tramos
-- { x, y, w, h, gray } con antialias en los 16 grises del panel.

local Geo = require("ink/geometry")

local M = {}

local sqrt, floor, max, min = math.sqrt, math.floor, math.max, math.min
local atan2, pi, cos, sin = math.atan2, math.pi, math.cos, math.sin

local function clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end

-- Recorre w×h y fusiona en cada fila los píxeles de igual gris. `pixel`
-- devuelve el gris, o nil para no pintar.
function M.raster(w, h, pixel)
    local out = {}
    for y = 0, h - 1 do
        local run
        for x = 0, w - 1 do
            local g = pixel(x + 0.5, y + 0.5)
            if run and run.gray == g then
                run.w = run.w + 1
            else
                run = nil
                if g then
                    run = { x = x, y = y, w = 1, h = 1, gray = g }
                    out[#out + 1] = run
                end
            end
        end
    end
    return out
end

-- Anillos concéntricos en un cuadrado de lado `size`. `rings`: lista
-- { r (radio exterior), t (grosor), pct (0..1), color, track }. El avance
-- empieza arriba, gira en horario y termina en puntas redondas. Solo se pinta
-- lo que toca un anillo, sobre el gris `paper`.
function M.rings(size, rings, paper)
    local c = size / 2
    return M.raster(size, size, function(x, y)
        local dx, dy = x - c, y - c
        local d = sqrt(dx * dx + dy * dy)
        local gray
        for _, ring in ipairs(rings) do
            local ro, ri = ring.r, ring.r - ring.t
            local cov = clamp01(ro - d + 0.5) * clamp01(d - ri + 0.5)
            local pct = clamp01(ring.pct or 0)
            local fill = 0
            if pct >= 1 then
                fill = cov
            elseif pct > 0 then
                local angle = atan2(dx, -dy) % (2 * pi)
                if angle <= pct * 2 * pi then fill = cov end
                local mid, cap = (ro + ri) / 2, ring.t / 2
                for _, a in ipairs({ 0, pct * 2 * pi }) do
                    local px, py = mid * sin(a), -mid * cos(a)
                    fill = max(fill, clamp01(cap - sqrt((dx - px) ^ 2 + (dy - py) ^ 2) + 0.5))
                end
            end
            if cov > 0 or fill > 0 then
                gray = Geo.mix(paper, ring.track, cov)
                if fill > 0 then gray = Geo.mix(gray, ring.color, min(1, fill)) end
                break
            end
        end
        return gray
    end)
end

-- Disco relleno de diámetro `d`.
function M.disc(d, color, paper)
    local r = d / 2
    return M.raster(d, d, function(x, y)
        local cov = clamp01(r - sqrt((x - r) ^ 2 + (y - r) ^ 2) + 0.5)
        if cov > 0 then return Geo.mix(paper, color, cov) end
    end)
end

-- Anillo de batería del iPhone (Battery.svg): arco de 240° abierto por abajo,
-- línea de 3 unidades con puntas redondas, en un lienzo de 41 x 32 unidades que
-- aquí mide `d` de ancho. Lleno hasta `pct` (0..1) en `color`, el resto en
-- `track`, empezando abajo a la izquierda. Sobre el gris `paper`.
-- Devuelve las filas y el alto del lienzo.
M.GAUGE_ASPECT = 32 / 41
function M.gauge(d, pct, color, track, paper, gap)
    local k = d / 41
    local cx, cy = 20.333 * k, 20.335 * k
    local rc, t = 18.833 * k, 3 * k
    local R, cr = rc + t / 2, t / 2
    local span, start = 240, 150
    local cut = span * clamp01(pct)
    local function pt(deg) return cx + rc * cos(deg * pi / 180), cy + rc * sin(deg * pi / 180) end
    local sx, sy = pt(start)
    local fx, fy = pt(start + cut)
    local ex, ey = pt(start + span)
    local function cap(x, y, px, py)
        return clamp01(cr - sqrt((x - px) ^ 2 + (y - py) ^ 2) + 0.5)
    end
    local h = floor(32 * k + 0.5)
    -- `gap`: grados que se abren arriba (para el rayo de carga), con puntas redondas.
    local top = 270 - start
    local g1x, g1y, g2x, g2y
    if gap then
        g1x, g1y = pt(start + top - gap)
        g2x, g2y = pt(start + top + gap)
    end
    return M.raster(floor(d + 0.5), h, function(x, y)
        local dx, dy = x - cx, y - cy
        local dist = sqrt(dx * dx + dy * dy)
        local ring = clamp01(R - dist + 0.5) * clamp01(dist - (R - t) + 0.5)
        local rel = (atan2(dy, dx) * 180 / pi - start) % 360
        if rel > span then ring = 0 end
        if gap and math.abs(rel - top) < gap then ring = 0 end
        local cov_f, cov_t = 0, 0
        if rel <= cut then cov_f = ring else cov_t = ring end
        if cut > 0 then
            cov_f = max(cov_f, cap(x, y, sx, sy), cap(x, y, fx, fy))
        end
        local ce = cap(x, y, ex, ey)
        if cut >= span then cov_f = max(cov_f, ce) else cov_t = max(cov_t, ce) end
        if gap then
            local c1, c2 = cap(x, y, g1x, g1y), cap(x, y, g2x, g2y)
            if cut >= top - gap then cov_f = max(cov_f, c1) else cov_t = max(cov_t, c1) end
            if cut >= top + gap then cov_f = max(cov_f, c2) else cov_t = max(cov_t, c2) end
        end
        if cov_f <= 0 and cov_t <= 0 then return nil end
        if cov_f >= cov_t then return Geo.mix(paper, color, cov_f) end
        return Geo.mix(paper, track, cov_t)
    end), h
end

-- Rayo de carga de `w` x `h`: máscara negra sobre blanco (como el anillo).
function M.bolt(w, h)
    local P = { { 0.64, 0 }, { 0.02, 0.56 }, { 0.40, 0.56 }, { 0.30, 1 }, { 0.98, 0.40 }, { 0.58, 0.40 } }
    local function inside(u, v)
        local c = false
        local j = #P
        for i = 1, #P do
            local xi, yi, xj, yj = P[i][1], P[i][2], P[j][1], P[j][2]
            if (yi > v) ~= (yj > v) and u < (xj - xi) * (v - yi) / (yj - yi) + xi then c = not c end
            j = i
        end
        return c
    end
    return M.raster(w, h, function(x, y)
        local n = 0
        for a = 0, 2 do for b = 0, 2 do
            if inside((x - 0.5 + (a + 0.5) / 3) / w, (y - 0.5 + (b + 0.5) / 3) / h) then n = n + 1 end
        end end
        if n > 0 then return floor(255 - 255 * n / 9 + 0.5) end
    end)
end

-- Sol de diámetro `d`: disco con ocho rayos.
function M.sun(d, color, paper)
    local c = d / 2
    local rd, r1, r2, t = d * 0.17, d * 0.29, d * 0.49, d * 0.055
    return M.raster(d, d, function(x, y)
        local dx, dy = x - c, y - c
        local dist = sqrt(dx * dx + dy * dy)
        local cov = clamp01(rd - dist + 0.5)
        if dist > r1 - 1 and dist < r2 + 1 then
            local ang = atan2(dy, dx)
            local k = floor(ang / (pi / 4) + 0.5) * (pi / 4)
            local along = dx * cos(k) + dy * sin(k)
            local across = math.abs(-dx * sin(k) + dy * cos(k))
            local ray = clamp01(t - across + 0.5) * clamp01(along - r1 + 0.5) * clamp01(r2 - along + 0.5)
            cov = max(cov, ray)
        end
        if cov > 0 then return Geo.mix(paper, color, cov) end
    end)
end

-- Termómetro de diámetro `d` (alto d): tallo y bulbo.
function M.thermo(d, color, paper)
    local c = d / 2
    local sw, br, by = d * 0.16, d * 0.2, d * 0.74
    local top, bottom = d * 0.08, by
    return M.raster(d, d, function(x, y)
        local dx = math.abs(x - c)
        local cov = clamp01(br - sqrt(dx * dx + (y - by) ^ 2) + 0.5)
        if y >= top + sw / 2 and y <= bottom then
            cov = max(cov, clamp01(sw / 2 - dx + 0.5))
        elseif y < top + sw / 2 then
            cov = max(cov, clamp01(sw / 2 - sqrt(dx * dx + (y - top - sw / 2) ^ 2) + 0.5))
        end
        if cov > 0 then return Geo.mix(paper, color, cov) end
    end)
end

-- Máscara que recorta en círculo lo pintado en un cuadrado de lado `d`:
-- cubre con `paper` todo lo que queda fuera.
function M.circleMask(d, paper)
    local r = d / 2
    return M.raster(d, d, function(x, y)
        local dist = sqrt((x - r) ^ 2 + (y - r) ^ 2)
        -- Solo la franja del borde: fuera de ella no se pinta nada, para no
        -- tapar lo que haya detrás del cuadrado (la cápsula, el fondo...).
        if dist > r - 0.5 and dist < r + 2 then return paper end
    end)
end

-- Rectángulo redondeado w×h, radio `r`, relleno `fill` y contorno `line` de
-- grosor `bw` (0 = sin contorno), sobre `paper`. Solo las filas de las
-- esquinas se calculan píxel a píxel.
-- `hi` = {alpha, dy}: sombra interior clara (inset 0 dy 0 rgba(255,255,255,alpha)).
function M.roundRect(w, h, r, fill, line, bw, paper, hi)
    r = floor(max(0, min(r, w / 2, h / 2)))
    local function cover(x, y, inset)
        local rr = max(0, r - inset)
        local qx = max(inset + rr - x, x - (w - inset - rr))
        local qy = max(inset + rr - y, y - (h - inset - rr))
        local d
        if qx > 0 and qy > 0 then d = sqrt(qx * qx + qy * qy) - rr
        else d = max(qx, qy) - rr end
        return clamp01(0.5 - d)
    end
    local function pixel(x, y)
        local outer = cover(x, y, 0)
        if outer <= 0 then return nil end
        if bw <= 0 then return Geo.mix(paper, fill, outer) end
        local g = Geo.mix(paper, line, outer)
        local inner = cover(x, y, bw)
        if inner > 0 then g = Geo.mix(g, fill, inner) end
        if hi and inner > 0 then
            local lit = inner * (1 - cover(x, y - hi[2], bw))
            if lit > 0 then g = Geo.mix(g, 255, hi[1] * lit) end
        end
        return g
    end
    local out = {}
    local band = max(r, math.ceil(bw))
    local function rows(from, to)
        for _, run in ipairs(M.raster(w, to - from, function(x, y) return pixel(x, y + from) end)) do
            run.y = run.y + from
            out[#out + 1] = run
        end
    end
    if h <= 2 * band then
        rows(0, h)
    else
        rows(0, band)
        local mid_h = h - 2 * band
        if bw > 0 then
            local b = max(1, floor(bw + 0.5))
            out[#out + 1] = { x = 0, y = band, w = b, h = mid_h, gray = line }
            out[#out + 1] = { x = b, y = band, w = w - 2 * b, h = mid_h, gray = fill }
            out[#out + 1] = { x = w - b, y = band, w = b, h = mid_h, gray = line }
        else
            out[#out + 1] = { x = 0, y = band, w = w, h = mid_h, gray = fill }
        end
        rows(h - band, h)
    end
    return out
end

-- Esquina superior izquierda de radio `r` para redondear algo ya pintado:
-- fuera del arco pone `paper` y sobre él un contorno `line` de grosor `bw`.
-- Las otras tres esquinas son su reflejo.
function M.corner(r, bw, paper, line)
    return M.raster(r, r, function(x, y)
        local d = sqrt((r - x) ^ 2 + (r - y) ^ 2)
        local inside = clamp01(r - d + 0.5)
        local ring = inside * clamp01(d - (r - bw) + 0.5)
        if inside >= 1 and ring <= 0 then return nil end
        if ring > 0 then return Geo.mix(inside < 1 and paper or line, line, ring) end
        return paper
    end)
end

-- Triángulo de "reproducir" centrado en un cuadrado de lado `d`.
function M.play(d, color)
    local x0, x1, half = d * 0.38, d * 0.70, d * 0.20
    return M.raster(d, d, function(x, y)
        if x >= x0 and x <= x1 and math.abs(y - d / 2) <= half * (x1 - x) / (x1 - x0) then
            return color
        end
    end)
end

-- Cola de globo de diálogo: triángulo w×h con la base arriba, que se estrecha
-- hacia la punta inferior izquierda; bordes de grosor `bw`.
function M.tail(w, h, fill, line, bw)
    return M.raster(w, h, function(x, y)
        local left = w * 0.18 * (1 - y / h)
        local right = w * (1 - y / h)
        if x < left or x > right + 0.5 then return nil end
        if x - left < bw or right - x < bw * 1.4 then return line end
        return fill
    end)
end

-- Distancia de (px, py) al segmento (x1, y1)-(x2, y2).
local function segDist(px, py, x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and clamp01(((px - x1) * dx + (py - y1) * dy) / len2) or 0
    local cx, cy = x1 + t * dx, y1 + t * dy
    return sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

-- Icono de "aleatorio": dos flechas que se cruzan.
function M.shuffle(d, color, paper)
    local rects = M.raster(d, d, function(x, y)
        local best = 1e9
        local L = {
            { { 0.20, 0.34 }, { 0.40, 0.34 }, { 0.58, 0.66 }, { 0.76, 0.66 } },
            { { 0.20, 0.66 }, { 0.40, 0.66 }, { 0.58, 0.34 }, { 0.76, 0.34 } },
            { { 0.67, 0.25 }, { 0.78, 0.34 }, { 0.67, 0.43 } },
            { { 0.67, 0.57 }, { 0.78, 0.66 }, { 0.67, 0.75 } },
        }
        for _, l in ipairs(L) do
            for i = 1, #l - 1 do
                local a, b = l[i], l[i + 1]
                best = min(best, segDist(x, y, a[1] * d, a[2] * d, b[1] * d, b[2] * d))
            end
        end
        local cov = clamp01(d * 0.035 - best + 0.5)
        if cov > 0 then return Geo.mix(paper, color, cov) end
    end)
    return rects
end

-- Lupa del campo "Buscar" (diseño Dock Liquid Glass): círculo (10, 10) de
-- radio 7 y mango de (15.5, 15.5) a (21, 21) sobre 24, trazo 2.6, extremos
-- redondos.
function M.lupa(d, color, paper)
    local k = d / 24
    local half = 2.6 * k / 2
    return M.raster(d, d, function(x, y)
        local ring = math.abs(sqrt((x - 10 * k) ^ 2 + (y - 10 * k) ^ 2) - 7 * k)
        local handle = segDist(x, y, 15.5 * k, 15.5 * k, 21 * k, 21 * k)
        local cov = clamp01(half - min(ring, handle) + 0.5)
        if cov > 0 then return Geo.mix(paper, color, cov) end
    end)
end

-- Distancia con signo (px) a un rectángulo de esquinas "continuas": con
-- n = 2.5 la esquina es una superelipse (n = 2 sería circular).
local function rrDist(x0, y0, w, h, r, n)
    r = min(r, w / 2, h / 2)
    local cx, cy, hw, hh = x0 + w / 2, y0 + h / 2, w / 2, h / 2
    return function(px, py)
        local qx, qy = math.abs(px - cx) - (hw - r), math.abs(py - cy) - (hh - r)
        if qx > 0 and qy > 0 then return (qx ^ n + qy ^ n) ^ (1 / n) - r end
        return max(qx, qy) - r
    end
end

-- Interpolación lineal en una lista de paradas { {pos, gris}, ... }.
local function ramp(stops, v)
    if v <= stops[1][1] then return stops[1][2] end
    for i = 2, #stops do
        local a, b = stops[i - 1], stops[i]
        if v <= b[1] then return a[2] + (b[2] - a[2]) * (v - a[1]) / (b[1] - a[1]) end
    end
    return stops[#stops][2]
end

-- Icono de app: cuadrado de esquinas continuas (radio 76 sobre 240).
function M.squircle(size, gray, paper, rf)
    local d = rrDist(0, 0, size, size, size * 76 / 240 * (rf or 1), 2.5)
    return M.raster(size, size, function(x, y)
        local cov = clamp01(0.5 - d(x, y))
        if cov > 0 then return Geo.mix(paper, gray, cov) end
    end)
end

-- Vidrio del Dock al estilo iOS 27, de w × h px; `s` = px por u. Un solo cuerpo
-- translúcido (sin doble contorno): canto oscuro muy fino, brillo fuerte en el
-- filo de arriba y suave en el de abajo, y una sombra difusa que lo separa del
-- papel. El margen para la sombra queda dentro del mismo rectángulo.
local function glassBody(w, h, s, paper, radius, inset, power)
    local mx, mt, mb = floor(inset * s + 0.5), floor(inset * 0.5 * s + 0.5), floor(inset * 1.5 * s + 0.5)
    local bw, bh = w - 2 * mx, h - mt - mb
    local r = min(radius * s, bh / 2)
    local body = rrDist(mx, mt, bw, bh, r, power)
    local drop = rrDist(mx, mt + inset * 0.6 * s, bw, bh, r, power)
    local line = max(1, 2.5 * s)
    local blur = max(1, inset * 0.75 * s)
    return M.raster(w, h, function(x, y)
        local d = body(x, y)
        local cov = clamp01(0.5 - d)
        local g = paper
        if cov < 1 then
            local out = max(0, drop(x, y))
            local shade = 30 * math.exp(-(out / blur) ^ 2)
            if cov <= 0 and shade < 3 then return nil end
            g = paper - shade
        end
        if cov > 0 then
            local t = clamp01((y - mt) / bh)
            local v = 221          -- un solo gris de la tinta: un degradado se vería en franjas
            local deep = max(0, -d)
            local rim = clamp01(1 - (deep - line) / (7 * s))     -- franja junto al borde
            if deep <= line then
                v = 178 + 40 * (1 - t)                           -- canto
            else
                local light = max(0, 1 - t * 2.4) + 0.55 * max(0, t * 3 - 2)
                v = v + (255 - v) * rim * min(1, light)          -- filo especular
            end
            g = Geo.mix(g, v, cov)
        end
        return g
    end)
end

-- `rf`: factor del redondeo. El radio es concéntrico con el de los iconos.
function M.glassDock(w, h, s, paper, rf)
    return glassBody(w, h, s, paper, 136 * (rf or 1), 12, 2.5)
end

-- Píldora "Buscar" de w × h px, del mismo vidrio.
function M.searchPill(w, h, s, paper)
    return glassBody(w, h, s, paper, 1000, 7, 2)
end

-- Icono de "biblioteca": tres libros de pie sobre una repisa.
function M.library(d, color, paper)
    local books = { { 0.25, 0.37, 0.28 }, { 0.40, 0.52, 0.22 }, { 0.55, 0.67, 0.28 } }
    return M.raster(d, d, function(x, y)
        local u, v = x / d, y / d
        if v >= 0.70 and v <= 0.75 and u >= 0.20 and u <= 0.80 then return color end
        for _, b in ipairs(books) do
            if u >= b[1] and u <= b[2] and v >= b[3] and v <= 0.68 then return color end
        end
    end)
end

-- Libro abierto de w×h: tapas, dos hojas, sombra del lomo y cantos de las
-- hojas. Devuelve los tramos y la geometría de las hojas para pintar encima
-- la portada y las líneas de texto: { rects, pages = { left = {x,y,w,h},
-- right = {x,y,w,h} }, gutter = ancho de la sombra del lomo }.
function M.book(w, h, board, page, paper)
    local side, top = floor(w * 0.03), floor(h * 0.045)
    local edge = floor(h * 0.085)
    local pw = floor((w - 2 * side) / 2)
    local ph = h - top - edge - floor(h * 0.02)
    local gutter = floor(w * 0.09)
    local rects = M.roundRect(w, h, floor(h * 0.07), board, board, 0, paper)
    local function add(x, y, rw, rh, g) rects[#rects + 1] = { x = x, y = y, w = rw, h = rh, gray = g } end
    local lx, rx = side, w - side - pw
    for col = 0, pw - 1 do
        local d = (pw - col) / gutter                -- 1 junto al lomo, 0 fuera
        local g = page
        if d < 1 then g = Geo.mix(page, 0xAA, (1 - d) ^ 2.2) end
        add(lx + col, top, 1, ph, g)                   -- hoja izquierda: lomo a la derecha
        local d2 = (col + 1) / gutter
        local g2 = page
        if d2 < 1 then g2 = Geo.mix(page, 0xAA, (1 - d2) ^ 2.2) end
        add(rx + col, top, 1, ph, g2)
    end
    -- Cantos: las hojas inferiores asoman en capas de dos grises.
    local ey = top + ph
    local layers = max(2, floor(edge / max(2, floor(h * 0.025))))
    for i = 0, layers - 1 do
        local y0 = ey + floor(i * edge / layers)
        local y1 = ey + floor((i + 1) * edge / layers)
        local inset = i * max(1, floor(w * 0.004))
        add(lx - 0 + inset, y0, pw - inset, max(1, y1 - y0 - 1), i % 2 == 0 and 0xEE or 0xBB)
        add(rx, y0, pw - inset, max(1, y1 - y0 - 1), i % 2 == 0 and 0xEE or 0xBB)
    end
    return { rects = rects, gutter = gutter,
             pages = { left = { x = lx, y = top, w = pw, h = ph },
                       right = { x = rx, y = top, w = pw, h = ph } } }
end

-- Hoja de texto simulada w×h (líneas grises) distinta para cada `seed`.
function M.textPage(w, h, lh, pitch, seed_str)
    local m = floor(w * 0.1)
    local tw, th = w - 2 * m, h - 2 * m
    local out = {}
    local seed = 0
    for i = 1, #seed_str do seed = (seed * 31 + seed_str:byte(i)) % 100003 end
    local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
    lh = max(1, lh); pitch = max(lh + 2, pitch)
    local y = 0
    out[#out + 1] = { x = m, y = m, w = floor(tw * 0.5), h = lh * 2, gray = 0x55 }
    y = pitch * 2
    local run = 0
    while y + lh <= th do
        run = run + 1
        if run >= 5 + floor(rnd() * 3) then
            out[#out + 1] = { x = m, y = m + y, w = floor(tw * (0.35 + rnd() * 0.4)), h = lh, gray = 0x99 }
            run = 0
            y = y + pitch * 2
        else
            local ind = run == 1 and floor(tw * 0.06) or 0
            out[#out + 1] = { x = m + ind, y = m + y, w = tw - ind, h = lh, gray = 0x99 }
            y = y + pitch
        end
    end
    return out
end

return M
