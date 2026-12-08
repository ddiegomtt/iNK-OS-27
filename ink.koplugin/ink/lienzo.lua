-- Dibujo suavizado sobre un BlitBuffer en grises, mezclando con lo que haya
-- debajo (fondo de pantalla, vidrio). Módulo puro: recibe BlitBuffer.

local M = {}

local floor, ceil, max, min, sqrt, abs = math.floor, math.ceil, math.max, math.min, math.sqrt, math.abs
local atan2, pi, cos, sin = math.atan2, math.pi, math.cos, math.sin

local function clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end

local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }
local function dither(v, x, y)
    local q = floor(v / 17 + (BAYER[(y % 4) * 4 + (x % 4) + 1] + 0.5) / 16)
    return (q < 0 and 0 or (q > 15 and 15 or q)) * 17
end

local instances = setmetatable({}, { __mode = "k" })

function M.new(BB)
    if BB and instances[BB] then return instances[BB] end
    local C = {}
    local Color8 = BB.Color8
    local function get(bb, x, y) return bb:getPixel(x, y):getColor8().a end

    -- Memoria del búfer, solo para 8 bits sin girar ni invertir.
    local ok_ffi, ffi = pcall(require, "ffi")
    local function direct(bb)
        if not ok_ffi then return end
        local ok, raw, stride = pcall(function()
            if bb:getType() ~= BB.TYPE_BB8 or bb:getRotation() ~= 0 or bb:getInverse() ~= 0 then return end
            return ffi.cast("uint8_t *", bb.data), tonumber(bb.stride)
        end)
        if ok then return raw, stride end
    end

    -- Mezcla `gray` sobre el píxel con cobertura `a` (0..1).
    local function blend(bb, x, y, gray, a)
        if a <= 0 or x < 0 or y < 0 or x >= bb:getWidth() or y >= bb:getHeight() then return end
        if a < 1 then local g = get(bb, x, y); gray = floor(g + (gray - g) * a + 0.5) end
        bb:setPixel(x, y, Color8(gray))
    end

    -- Distancia con signo al borde de un rectángulo redondeado (negativa dentro).
    local function sdf(px, py, w, h, r)
        local qx = abs(px - w / 2) - (w / 2 - r)
        local qy = abs(py - h / 2) - (h / 2 - r)
        if qx > 0 and qy > 0 then return sqrt(qx * qx + qy * qy) - r end
        return max(qx, qy) - r
    end

    -- Rectángulo redondeado.
    -- o: fill (gris), alpha (opacidad del relleno), src (buffer desenfocado que se
    -- ve a través), line (gris del contorno), bw (grosor), hi (gris del brillo
    -- interior arriba y abajo), hh (alto del brillo).
    function C.rrect(bb, x0, y0, w, h, r, o)
        r = max(0, min(r, w / 2, h / 2))
        local bw = o.bw or 0
        local alpha = o.alpha or 1
        local band = ceil(max(r, bw, o.hh or 0)) + 1
        local solid = alpha >= 1 and not o.src
        local W, H = bb:getWidth(), bb:getHeight()
        -- Vidrio (relleno translúcido): el interior se mezcla leyendo y escribiendo
        -- la memoria directamente; solo los bordes pasan por la ruta lenta.
        local rawd, strd = direct(bb)
        local raws, strs
        if o.src then raws, strs = direct(o.src) end
        local quick = not solid and rawd and (not o.src or raws) and o.src ~= bb
        local fillv = o.fill
        for j = max(0, -y0), min(h, H - y0) - 1 do
            local y = y0 + j
            local i, last = max(0, -x0), min(w, W - x0) - 1
            -- A media altura solo cambian los píxeles del contorno.
            local side = ceil(bw) + 1
            local margin = band + ceil((o.hh or 0) + bw) + 1
            local deep = solid and j >= margin and j < h - margin and w > 2 * side
            local fastrow = quick and j >= margin and j < h - margin and w > 2 * side
            while i <= last do
                if fastrow and i == side then
                    local from, to = x0 + side, min(x0 + w - side - 1, W - 1)
                    local drow = rawd + y * strd
                    local srow = raws and (raws + y * strs) or drow
                    local ph = (y % 4) * 4
                    if o.src then
                        for x = max(0, from), to do
                            local under = srow[x]
                            local v = under + (fillv - under) * alpha
                            local q = floor(v / 17 + (BAYER[ph + (x % 4) + 1] + 0.5) / 16)
                            drow[x] = (q < 0 and 0 or (q > 15 and 15 or q)) * 17
                        end
                    else
                        for x = max(0, from), to do
                            local under = drow[x]
                            local v = floor(under + (fillv - under) * alpha + 0.5)
                            drow[x] = v < 0 and 0 or (v > 255 and 255 or v)
                        end
                    end
                    i = w - side
                    if i > last then break end
                end
                if deep and i == side then
                    bb:paintRect(x0 + side, y, w - 2 * side, 1, Color8(o.fill))
                    i = w - side
                    if i > last then break end
                end
                local x = x0 + i
                local d = sdf(i + 0.5, j + 0.5, w, h, r)
                local cov = clamp01(0.5 - d)
                if cov > 0 then
                    -- Lejos de las esquinas, un relleno opaco es igual en toda la
                    -- fila: se pinta de una vez (mucho más rápido en el Kindle).
                    local span = solid and i == band and w > 2 * band and cov >= 1
                    local base = span and 0 or get(bb, x, y)
                    local v = o.fill
                    if alpha < 1 or o.src then
                        local under = o.src and get(o.src, x, y) or base
                        v = under + (o.fill - under) * alpha
                    end
                    if bw > 0 then
                        local inner = clamp01(0.5 - (d + bw))
                        v = v + (o.line - v) * (1 - inner)
                        if o.hi and inner > 0 then
                            local lit = inner * (1 - clamp01(0.5 - (sdf(i + 0.5, j + 0.5 - o.hh, w, h, r) + bw)) *
                                clamp01(0.5 - (sdf(i + 0.5, j + 0.5 + o.hh, w, h, r) + bw)))
                            v = v + (o.hi - v) * lit
                        end
                    end
                    if span then
                        -- A media altura va el relleno liso.
                        if j >= band and j < h - band then v = o.fill end
                        bb:paintRect(x0 + band, y, w - 2 * band, 1, Color8(max(0, min(255, floor(v + 0.5)))))
                        i = w - band - 1
                    else
                        v = base + (v - base) * cov
                        if o.src then v = dither(v, x, y) else v = floor(v + 0.5) end
                        bb:setPixel(x, y, Color8(max(0, min(255, v))))
                    end
                end
                i = i + 1
            end
        end
    end

    -- Sombra suave alrededor (por fuera) de un rectángulo redondeado. Va
    -- tramada: con 16 grises, un degradado liso se ve como anillos.
    -- La forma de cada sombra se calcula una vez y se guarda: los botones y
    -- ventanas se repiten en cada pantalla y así se pintan mucho más rápido.
    local SOFT = 0.75  -- sombras un 25 % más transparentes
    local shadows, shadow_count, shadow_pixels = {}, 0, 0

    -- Filas de la sombra, relativas a (x0, y0): { y, x, n, factores }.
    local function shadowRows(w, h, r, spread, dy, k)
        local rows, total = {}, 0
        local function row(y, from, to)
            local buf, start, n = {}, nil, 0
            local function flush()
                if start then
                    local run = { y = y, x = start, n = n }
                    for i = 1, n do run[i] = buf[i] end
                    rows[#rows + 1] = run
                    total, start, n = total + n, nil, 0
                end
            end
            for x = from, to - 1 do
                local d = sdf(x + 0.5, y - dy + 0.5, w, h, r)
                if d < spread and sdf(x + 0.5, y + 0.5, w, h, r) > -1 then
                    -- Máxima en el borde de la sombra y a cero, sin escalón, afuera.
                    local t = min(1, 1 - d / spread)
                    start, n = start or x, n + 1
                    buf[n] = 1 - k * t * t * (3 - 2 * t)
                else
                    flush()
                end
            end
            flush()
        end
        local edge = ceil(r) + 1
        for y = -spread + dy, h + spread + dy - 1 do
            if y >= edge and y < h - edge then
                -- A media altura solo hay sombra a los lados: no se recorre el centro.
                row(y, -spread, 1)
                row(y, w - 1, w + spread)
            else
                row(y, -spread, w + spread)
            end
        end
        return rows, total
    end

    function C.shadow(bb, x0, y0, w, h, r, spread, dy, k)
        local W, H = bb:getWidth(), bb:getHeight()
        r = max(0, min(r, w / 2, h / 2))
        k = k * SOFT
        local key = table.concat({ w, h, r, spread, dy, k }, ":")
        local rows = shadows[key]
        if not rows then
            local total
            rows, total = shadowRows(w, h, r, spread, dy, k)
            -- Memoria acotada: el Kindle tiene poca.
            if shadow_count >= 48 or shadow_pixels + total > 400000 then
                shadows, shadow_count, shadow_pixels = {}, 0, 0
            end
            if total <= 200000 then
                shadows[key] = rows
                shadow_count, shadow_pixels = shadow_count + 1, shadow_pixels + total
            end
        end
        local raw, stride = direct(bb)
        for i = 1, #rows do
            local run = rows[i]
            local y = y0 + run.y
            if y >= 0 and y < H then
                local left = x0 + run.x
                local first, last = max(1, 1 - left), min(run.n, W - left)
                local line = raw and raw + y * stride
                for j = first, last do
                    local x = left + j - 1
                    if line then
                        line[x] = dither(line[x] * run[j], x, y)
                    else
                        bb:setPixel(x, y, Color8(dither(get(bb, x, y) * run[j], x, y)))
                    end
                end
            end
        end
    end

    -- Pinta en el cuadro dado lo que devuelva fn(px, py) -> gris, cobertura.
    function C.shape(bb, x0, y0, w, h, fn)
        for j = 0, ceil(h) - 1 do
            for i = 0, ceil(w) - 1 do
                local g, a = fn(i + 0.5, j + 0.5)
                if g and a > 0 then blend(bb, x0 + i, y0 + j, g, min(1, a)) end
            end
        end
    end

    function C.disc(bb, cx, cy, r, gray)
        local x0, y0 = floor(cx - r - 1), floor(cy - r - 1)
        C.shape(bb, x0, y0, 2 * r + 3, 2 * r + 3, function(x, y)
            return gray, clamp01(r - sqrt((x0 + x - cx) ^ 2 + (y0 + y - cy) ^ 2) + 0.5)
        end)
    end

    -- Arco con puntas redondas. Ángulos en grados, 0 = derecha, horario.
    function C.arc(bb, cx, cy, radius, thick, start, span, gray)
        if span <= 0 then return end
        local R, cr = radius + thick / 2, thick / 2
        local x0, y0 = floor(cx - R - 1), floor(cy - R - 1)
        local function pt(a) return cx + radius * cos(a * pi / 180), cy + radius * sin(a * pi / 180) end
        local ax, ay = pt(start)
        local bx, by = pt(start + span)
        C.shape(bb, x0, y0, 2 * R + 3, 2 * R + 3, function(x, y)
            x, y = x0 + x, y0 + y
            local dx, dy = x - cx, y - cy
            local d = sqrt(dx * dx + dy * dy)
            local cov = clamp01(R - d + 0.5) * clamp01(d - (radius - cr) + 0.5)
            if span < 360 then
                if (atan2(dy, dx) * 180 / pi - start) % 360 > span then cov = 0 end
                cov = max(cov, clamp01(cr - sqrt((x - ax) ^ 2 + (y - ay) ^ 2) + 0.5),
                    clamp01(cr - sqrt((x - bx) ^ 2 + (y - by) ^ 2) + 0.5))
            end
            return gray, cov
        end)
    end

    -- Línea quebrada de grosor `thick` con puntas redondas.
    function C.stroke(bb, points, thick, gray)
        local minx, miny, maxx, maxy = 1e9, 1e9, -1e9, -1e9
        for _, p in ipairs(points) do
            minx, miny = min(minx, p[1]), min(miny, p[2])
            maxx, maxy = max(maxx, p[1]), max(maxy, p[2])
        end
        local x0, y0 = floor(minx - thick), floor(miny - thick)
        C.shape(bb, x0, y0, maxx - minx + 2 * thick + 2, maxy - miny + 2 * thick + 2, function(x, y)
            x, y = x0 + x, y0 + y
            local best = 1e9
            for i = 1, #points - 1 do
                local a, b = points[i], points[i + 1]
                local dx, dy = b[1] - a[1], b[2] - a[2]
                local len2 = dx * dx + dy * dy
                local t = len2 > 0 and clamp01(((x - a[1]) * dx + (y - a[2]) * dy) / len2) or 0
                best = min(best, sqrt((x - a[1] - t * dx) ^ 2 + (y - a[2] - t * dy) ^ 2))
            end
            return gray, clamp01(thick / 2 - best + 0.5)
        end)
    end

    -- Oscurece toda la pantalla (detrás de un aviso).
    function C.dim(bb, k)
        local W, H = bb:getWidth(), bb:getHeight()
        local raw, stride = direct(bb)
        if not raw then
            if bb.darkenRect then
                bb:darkenRect(0, 0, W, H, clamp01(1 - k))
                return
            end
            for y = 0, H - 1 do
                for x = 0, W - 1 do bb:setPixel(x, y, Color8(dither(get(bb, x, y) * k, x, y))) end
            end
            return
        end
        -- Tabla de los 256 grises en las 16 posiciones del tramado.
        local lut = {}
        for cell = 0, 15 do
            for v = 0, 255 do lut[cell * 256 + v] = dither(v * k, cell % 4, floor(cell / 4)) end
        end
        for y = 0, H - 1 do
            local line, row = raw + y * stride, (y % 4) * 4
            for x = 0, W - 1 do line[x] = lut[(row + x % 4) * 256 + line[x]] end
        end
    end


    -- Vidrio sin transparencia (iOS 27 Liquid Glass en 16 grises): relleno con
    -- degradado vertical sutil y borde direccional suave (especular blanco arriba,
    -- bisel gris medio-suave a los lados como en los SVG de Apple, sin contornos
    -- negros duros).
    --   o.top / o.bot: gris del relleno arriba y abajo
    --   o.hi / o.side / o.low: gris del borde arriba, a los lados y abajo
    --   o.bw: grosor del borde en píxeles (2 por defecto)
    function C.panel(bb, x, y, w, h, r, o)
        o = o or {}
        r = max(0, min(floor(r), floor(min(w, h) / 2)))
        local bw = o.bw or 2
        local top, bot = o.top or 0xFA, o.bot or 0xEE
        local hi, side, low = o.hi or 0xFF, o.side or 0x9A, o.low or 0xC4
        local W, H = bb:getWidth(), bb:getHeight()
        local function inset(j)
            local dy
            if j < r then dy = r - j - 0.5
            elseif j >= h - r then dy = j - (h - r) + 0.5
            else return 0 end
            return ceil(r - sqrt(max(0, r * r - dy * dy)))
        end
        -- Relleno (el borde se pinta encima). Si es plano, el centro va en un solo rect.
        if top == bot then
            local c = Color8(top)
            for j = 0, r - 1 do
                local i0 = inset(j)
                bb:paintRect(x + i0, y + j, w - 2 * i0, 1, c)
            end
            if h > 2 * r then
                bb:paintRect(x, y + r, w, h - 2 * r, c)
            end
            for j = max(r, h - r), h - 1 do
                local i0 = inset(j)
                bb:paintRect(x + i0, y + j, w - 2 * i0, 1, c)
            end
        else
            for j = 0, h - 1 do
                local i0 = inset(j)
                local v = floor(top + (bot - top) * j / max(1, h - 1) + 0.5)
                bb:paintRect(x + i0, y + j, w - 2 * i0, 1, Color8(v))
            end
        end
        -- Borde: tramos rectos.
        local straight = w - 2 * r
        if straight > 0 then
            bb:paintRect(x + r, y, straight, bw, Color8(hi))
            bb:paintRect(x + r, y + h - bw, straight, bw, Color8(low))
        end
        if h - 2 * r > 0 then
            bb:paintRect(x, y + r, bw, h - 2 * r, Color8(side))
            bb:paintRect(x + w - bw, y + r, bw, h - 2 * r, Color8(side))
        end
        -- Borde: esquinas con transición suave según la normal vertical.
        local corners = { { 0, 0, -1 }, { w - r, 0, -1 }, { 0, h - r, 1 }, { w - r, h - r, 1 } }
        for ci = 1, 4 do
            local c = corners[ci]
            local cx = c[1] + (c[1] == 0 and r or 0)
            local cy = c[2] + (c[3] < 0 and r or 0)
            local target = c[3] < 0 and hi or low
            for j = 0, r - 1 do
                local py = y + c[2] + j
                if py >= 0 and py < H then
                    local dy = c[2] + j + 0.5 - cy
                    local dy2 = dy * dy
                    for i = 0, r - 1 do
                        local px = x + c[1] + i
                        if px >= 0 and px < W then
                            local dx = c[1] + i + 0.5 - cx
                            local d = sqrt(dx * dx + dy2)
                            if d > r - bw - 0.5 and d < r + 0.5 then
                                local ny = abs(dy / d)
                                local edge = side + (target - side) * ny
                                local outer = clamp01(r - d + 0.5)
                                local inner = clamp01(d - (r - bw) + 0.5)
                                local cov = min(outer, inner)
                                if cov > 0 then
                                    local under = get(bb, px, py)
                                    bb:setPixel(px, py, Color8(floor(under + (edge - under) * cov + 0.5)))
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if BB then instances[BB] = C end
    return C
end

return M
