-- Material "Liquid Glass" de iOS 27 en grises: fondo desenfocado detrás,
-- velo translúcido, borde interior oscurecido y brillo especular en el filo.
-- Módulo puro sobre un BlitBuffer (necesita su constructor Color8).

local M = {}

local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs

local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

-- Tramado ordenado a los 16 grises del panel: evita las bandas en degradados.
local BAYER = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }
local function dither(v, x, y)
    local t = (BAYER[(y % 4) * 4 + (x % 4) + 1] + 0.5) / 16
    local q = floor(v / 17 + t)
    return clamp(q, 0, 15) * 17
end

local function get(bb, x, y) return bb:getPixel(x, y):getColor8().a end

-- Copia desenfocada y atenuada de `src` (lo que había en pantalla), en `dst`.
-- Cada píxel queda en v * gain + lift.
function M.backdrop(dst, src, w, h, Color8, gain, lift)
    local f = max(4, floor(min(w, h) / 200))
    local sw, sh = floor((w + f - 1) / f), floor((h + f - 1) / f)
    local small = {}
    local w1, h1 = w - 1, h - 1
    for j = 0, sh - 1 do
        local ya, yb = min(h1, floor((j + 0.25) * f)), min(h1, floor((j + 0.75) * f))
        for i = 0, sw - 1 do
            local xa, xb = min(w1, floor((i + 0.25) * f)), min(w1, floor((i + 0.75) * f))
            small[j * sw + i] = (get(src, xa, ya) + get(src, xb, ya) + get(src, xa, yb) + get(src, xb, yb)) / 4
        end
    end
    local R = 2
    for _ = 1, 2 do
        for _, axis in ipairs({ "x", "y" }) do
            local out = {}
            for j = 0, sh - 1 do
                for i = 0, sw - 1 do
                    local sum = 0
                    for k = -R, R do
                        local a, b = i, j
                        if axis == "x" then a = clamp(i + k, 0, sw - 1) else b = clamp(j + k, 0, sh - 1) end
                        sum = sum + small[b * sw + a]
                    end
                    out[j * sw + i] = sum / (2 * R + 1)
                end
            end
            small = out
        end
    end
    -- Rápido: cada fila de la rejilla ya desenfocada se interpola en horizontal
    -- una sola vez y se copia (en C) a las f filas que cubre.
    local okfast = pcall(function()
        local BB, ffi = require("ffi/blitbuffer"), require("ffi")
        if dst:getType() ~= BB.TYPE_BB8 or dst:getRotation() ~= 0 or dst:getInverse() ~= 0 then error("raw") end
        local base, stride = ffi.cast("uint8_t *", dst.data), tonumber(dst.stride)
        local xs0, xs1, xt = {}, {}, {}
        for x = 0, w - 1 do
            local gx = clamp((x + 0.5) / f - 0.5, 0, sw - 1)
            local x0 = floor(gx)
            xs0[x], xs1[x], xt[x] = x0, min(sw - 1, x0 + 1), gx - x0
        end
        for j = 0, sh - 1 do
            local y = j * f
            if y > h - 1 then break end
            local line = base + y * stride
            local row = j * sw
            for x = 0, w - 1 do
                local v = (small[row + xs0[x]] * (1 - xt[x]) + small[row + xs1[x]] * xt[x]) * gain + lift
                line[x] = v < 0 and 0 or (v > 255 and 255 or floor(v + 0.5))
            end
            for k = 1, f - 1 do
                if y + k > h - 1 then break end
                ffi.copy(base + (y + k) * stride, line, w)
            end
        end
    end)
    if okfast then return end
    -- Escritura directa en memoria cuando el búfer es el de 8 bits del Kindle.
    local ok_raw, raw, stride = pcall(function()
        local BB, ffi = require("ffi/blitbuffer"), require("ffi")
        if dst:getType() ~= BB.TYPE_BB8 or dst:getRotation() ~= 0 or dst:getInverse() ~= 0 then return end
        return ffi.cast("uint8_t *", dst.data), tonumber(dst.stride)
    end)
    for y = 0, h - 1 do
        local line = ok_raw and raw and raw + y * stride
        local gy = clamp((y + 0.5) / f - 0.5, 0, sh - 1)
        local y0 = floor(gy); local y1 = min(sh - 1, y0 + 1); local ty = gy - y0
        for x = 0, w - 1 do
            local gx = clamp((x + 0.5) / f - 0.5, 0, sw - 1)
            local x0 = floor(gx); local x1 = min(sw - 1, x0 + 1); local tx = gx - x0
            local a = small[y0 * sw + x0] * (1 - tx) + small[y0 * sw + x1] * tx
            local b = small[y1 * sw + x0] * (1 - tx) + small[y1 * sw + x1] * tx
            local v = dither((a * (1 - ty) + b * ty) * gain + lift, x, y)
            if line then line[x] = v else dst:setPixel(x, y, Color8(v)) end
        end
    end
end

-- Pieza de vidrio sobre lo ya pintado en `bb`.
-- o: tint (gris del velo), alpha (opacidad del velo), spec (brillo del filo),
--    dark (oscurecido interior), u (grosor base en px).
function M.piece(bb, x0, y0, w, h, r, Color8, o)
    local u = o.u or 2
    local tint, alpha = o.tint or 255, o.alpha or 0.16
    local spec, dark = o.spec or 0.85, o.dark or 38
    local ring = o.ring or 0.25     -- brillo que rodea todo el filo
    local rim, shade = u, u * 5
    r = max(0, min(r, w / 2, h / 2))
    local hw, hh = w / 2, h / 2
    local bw, bh = bb:getWidth(), bb:getHeight()
    for j = max(0, -y0), min(h, bh - y0) - 1 do
        local py = j + 0.5 - hh
        local qy = abs(py) - (hh - r)
        for i = max(0, -x0), min(w, bw - x0) - 1 do
            local px = i + 0.5 - hw
            local qx = abs(px) - (hw - r)
            local d, nx, ny
            if qx > 0 and qy > 0 then
                local len = sqrt(qx * qx + qy * qy)
                d = len - r
                nx, ny = qx / len, qy / len
            elseif qx > qy then d, nx, ny = qx - r, 1, 0
            else d, nx, ny = qy - r, 0, 1 end
            local cov = 0.5 - d
            if cov > 0 then
                local x, y = x0 + i, y0 + j
                local base = get(bb, x, y)
                local v = base + (tint - base) * alpha
                local depth = -d
                if depth < rim + shade then
                    if px < 0 then nx = -nx end
                    if py < 0 then ny = -ny end
                    if depth < rim then
                        -- Filo: brilla arriba a la izquierda y abajo a la derecha.
                        local k = abs(nx * 0.55 + ny * 0.835)
                        v = v + (255 - v) * spec * (ring + (1 - ring) * k * k * k)
                    else
                        v = v - dark * (1 - (depth - rim) / shade)
                    end
                end
                if cov < 1 then v = base + (v - base) * cov end
                bb:setPixel(x, y, Color8(dither(clamp(v, 0, 255), x, y)))
            end
        end
    end
end

-- Pinta con el gris `gray` la silueta de lo que dibuje `draw(tmp)` en un lienzo
-- de w×h, sea del color que sea: se dibuja sobre blanco y sobre negro, y la
-- diferencia da la opacidad. Sirve para iconos blancos sobre vidrio.
function M.stamp(bb, BlitBuffer, x0, y0, w, h, gray, draw)
    local tmp = BlitBuffer.new(w, h, BlitBuffer.TYPE_BB8)
    local dark = BlitBuffer.new(w, h, BlitBuffer.TYPE_BB8)
    local ok, err = pcall(function()
        tmp:fill(BlitBuffer.Color8(0xFF))
        draw(tmp)
        dark:fill(BlitBuffer.Color8(0x00))
        draw(dark)
        local bw, bh = bb:getWidth(), bb:getHeight()
        for j = 0, h - 1 do
            for i = 0, w - 1 do
                local x, y = x0 + i, y0 + j
                local cov = clamp(1 - (get(tmp, i, j) - get(dark, i, j)) / 255, 0, 1)
                if cov > 0 and x >= 0 and y >= 0 and x < bw and y < bh then
                    local base = get(bb, x, y)
                    bb:setPixel(x, y, BlitBuffer.Color8(floor(base + (gray - base) * cov + 0.5)))
                end
            end
        end
    end)
    if tmp.free then tmp:free() end
    if dark.free then dark:free() end
    if not ok then error(err) end
end

-- Igual que stamp, pero la cobertura del dibujo se calcula una sola vez por
-- `key` y tamaño: pintar un icono SVG dos veces y recorrerlo píxel a píxel en
-- cada pantalla era lo que hacía lenta la biblioteca de apps.
-- La cobertura se guarda compacta (5 bytes por píxel, fuera del montón de Lua) y,
-- si M.cache_dir está puesto, también en disco: así el Kindle solo la calcula la
-- primera vez que se abre la biblioteca, no cada vez que se enciende.
local ffi = require("ffi")
local covers, count = {}, 0
M.cache_dir = nil

-- Memoria de un búfer de 8 bits sin girar ni invertir (nil si es de otro tipo).
function M.raw(bb)
    local ok, p, stride = pcall(function()
        local BB = require("ffi/blitbuffer")
        if bb:getType() ~= BB.TYPE_BB8 or bb:getRotation() ~= 0 or bb:getInverse() ~= 0 then return end
        return ffi.cast("uint8_t *", bb.data), tonumber(bb.stride)
    end)
    if ok then return p, stride end
end

local function disk_path(id)
    if not M.cache_dir then return nil end
    return M.cache_dir .. "/" .. id:gsub("[^%w_%-]", "_") .. ".bin"
end

local function load_disk(id)
    local path = disk_path(id)
    local f = path and io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    if #data < 4 then return nil end
    local n = ffi.cast("const uint32_t*", data)[0]
    if #data ~= 4 + n * 5 then return nil end
    local list = { n = n, xs = ffi.new("uint16_t[?]", n), ys = ffi.new("uint16_t[?]", n), cv = ffi.new("uint8_t[?]", n) }
    ffi.copy(list.xs, ffi.cast("const char*", data) + 4, n * 2)
    ffi.copy(list.ys, ffi.cast("const char*", data) + 4 + n * 2, n * 2)
    ffi.copy(list.cv, ffi.cast("const char*", data) + 4 + n * 4, n)
    return list
end

local function save_disk(id, list)
    local path = disk_path(id)
    if not path then return end
    pcall(function()
        pcall(function() require("libs/libkoreader-lfs").mkdir(M.cache_dir) end)
        local f = io.open(path, "wb")
        if not f then return end
        f:write(ffi.string(ffi.new("uint32_t[1]", list.n), 4))
        f:write(ffi.string(list.xs, list.n * 2))
        f:write(ffi.string(list.ys, list.n * 2))
        f:write(ffi.string(list.cv, list.n))
        f:close()
    end)
end

function M.stampCached(bb, BlitBuffer, x0, y0, w, h, gray, key, draw)
    local id = key .. "|" .. w .. "x" .. h
    local list = covers[id]
    if not list then
        list = load_disk(id)
        if not list then
            local tmp = BlitBuffer.new(w, h, BlitBuffer.TYPE_BB8)
            local dark = BlitBuffer.new(w, h, BlitBuffer.TYPE_BB8)
            local xs, ys, cv, n = {}, {}, {}, 0
            local ok, err = pcall(function()
                tmp:fill(BlitBuffer.Color8(0xFF))
                draw(tmp)
                dark:fill(BlitBuffer.Color8(0x00))
                draw(dark)
                local rt, st = M.raw(tmp)
                local rd, sd = M.raw(dark)
                for j = 0, h - 1 do
                    for i = 0, w - 1 do
                        local a, b
                        if rt and rd then a, b = rt[j * st + i], rd[j * sd + i] else a, b = get(tmp, i, j), get(dark, i, j) end
                        local cov = 1 - (a - b) / 255
                        cov = cov < 0 and 0 or (cov > 1 and 1 or cov)
                        if cov > 0 then
                            n = n + 1
                            xs[n], ys[n], cv[n] = i, j, floor(cov * 255 + 0.5)
                        end
                    end
                end
            end)
            if tmp.free then tmp:free() end
            if dark.free then dark:free() end
            if not ok then error(err) end
            list = { n = n, xs = ffi.new("uint16_t[?]", n), ys = ffi.new("uint16_t[?]", n), cv = ffi.new("uint8_t[?]", n) }
            for k = 1, n do list.xs[k - 1], list.ys[k - 1], list.cv[k - 1] = xs[k], ys[k], cv[k] end
            save_disk(id, list)
        end
        if count > 150 then covers, count = {}, 0 end
        covers[id], count = list, count + 1
    end
    local bw, bh = bb:getWidth(), bb:getHeight()
    local xs, ys, cv = list.xs, list.ys, list.cv
    local rb, sb = M.raw(bb)
    for k = 0, list.n - 1 do
        local x, y = x0 + xs[k], y0 + ys[k]
        if x >= 0 and y >= 0 and x < bw and y < bh then
            if rb then
                local base = rb[y * sb + x]
                rb[y * sb + x] = floor(base + (gray - base) * cv[k] / 255 + 0.5)
            else
                local base = get(bb, x, y)
                bb:setPixel(x, y, BlitBuffer.Color8(floor(base + (gray - base) * cv[k] / 255 + 0.5)))
            end
        end
    end
end

return M
