-- Base de las apps Libros y Archivos. Parte de la de Ajustes (gestos, texto,
-- hora) y añade barra de pestañas, menús emergentes, avisos y portadas.
--
-- Una página es una tabla:
--   bg          gris de fondo
--   top         alto (puntos) de la barra fija de arriba
--   tab         pestaña marcada (con app.tabs se dibuja la barra)
--   step        cuánto avanza un deslizamiento (puntos)
--   clock_dy    baja la hora en las barras altas
--   head_bg     gris de la barra, si no es el del fondo
--   paint(app, bb, y) -> alto del contenido, que empieza en y (puntos)
--   head(app, bb)     barra fija

local Blitbuffer = require("ffi/blitbuffer")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Ajustes = require("ink/ajustes")
local Datos = require("ink/datos_libros")
local Inicio = require("ink/inicio")
local Lienzo = require("ink/lienzo")

local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8

local Base = Ajustes.App:extend{
    name = "sios_app",
}

function Base:init()
    Ajustes.App.init(self)
    -- Aquí hay botones junto a la hora: se repone solo su propio hueco.
    local cw, ch = self:px(106), self.clock_back:getHeight()
    self.clock_back:free()
    self.clock_back = Blitbuffer.new(cw, ch, Blitbuffer.TYPE_BB8)
    self.clock_x = self:x(632 - 24) - cw + self:px(4)
end

---------------------------------------------------------------- Dibujo

-- Icono del lienzo (PNG a 2 px por punto), centrado en (cx, cy) px.
function Base:icon(bb, name, cx, cy, w, h, gray)
    local pw, ph = self:px(w), self:px(h or w)
    local x, y = cx - floor(pw / 2), cy - floor(ph / 2)
    if y + ph <= 0 or y >= self.H then return end
    local file = self.plugin_dir .. "iconos/libros/" .. name .. ".png"
    local function draw(target, tx, ty)
        self:image(target, { file = file, width = pw, height = ph, alpha = true }, tx, ty)
    end
    if gray and gray > 0 then
        -- Los iconos son negros: se estampa usando la silueta cacheada en disco/RAM.
        require("ink/glass").stampCached(bb, Blitbuffer, x, y, pw, ph, gray, "lib:" .. name, function(tmp) draw(tmp, 0, 0) end)
    else
        draw(bb, x, y)
    end
end

-- Vidrio claro: sombra suave, borde y brillo interior.
function Base:pane(bb, x, y, w, h, r, o)
    o = o or {}
    C.shadow(bb, x, y, w, h, r, self:px(o.spread or 18), self:px(6), o.dark or 0.14)
    C.rrect(bb, x, y, w, h, r, { fill = o.fill or 0xF6, line = o.line or 0xA8,
        bw = max(1, self:px(1)), hi = 0xFF, hh = self:px(2) })
end

-- Botón redondo de vidrio, en puntos.
function Base:roundButton(bb, x, y, d, icon, size, fn)
    local px, py, pd = self:x(x), self:px(y), self:px(d)
    self:pane(bb, px, py, pd, pd, pd / 2)
    self:icon(bb, icon, px + floor(pd / 2), py + floor(pd / 2), size or 22)
    if fn then self:addHit(px - self:px(4), py - self:px(4), pd + self:px(8), pd + self:px(8), fn) end
end

-- Cápsula con varios botones: { {icon, fn, gray, size} }
function Base:capsule(bb, x, y, h, cell, items, pad)
    pad = pad or 0
    local w = cell * #items + 2 * pad
    local px, py, ph = self:x(x), self:px(y), self:px(h)
    self:pane(bb, px, py, self:px(w), ph, ph / 2)
    for i, item in ipairs(items) do
        local ix = x + pad + (i - 1) * cell
        self:icon(bb, item.icon, self:x(ix + cell / 2), py + floor(ph / 2), item.size or 22, nil, item.gray)
        if item.fn then self:addHit(self:x(ix), py, self:px(cell), ph, item.fn) end
    end
    return w
end

function Base:pill(bb, x, y, w, h, label, o)
    o = o or {}
    local px, py, pw, ph = self:x(x), self:px(y), self:px(w), self:px(h)
    C.rrect(bb, px, py, pw, ph, ph / 2, { fill = o.fill or 0xEF })
    self:text(bb, label, px + floor(pw / 2), py + floor(ph / 2), o.size or 16,
        { weight = "SemiBold", gray = o.ink or 0x00, align = "center" })
    if o.fn then self:addHit(px, py - self:px(4), pw, ph + self:px(8), o.fn) end
end

-- Parte `str` en líneas de `w` puntos (como mucho `lines`).
function Base:lines(str, size, w, weight, lines)
    weight = weight or "Regular"
    local limit, out, line = self:px(w), {}, ""
    for word in tostring(str):gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if line ~= "" and self:width(try, size, weight) > limit then
            out[#out + 1] = line
            line = word
        else
            line = try
        end
    end
    if line ~= "" then out[#out + 1] = line end
    if lines and #out > lines then
        out[lines] = out[lines] .. " " .. out[lines + 1] -- se recorta con "…"
        for i = #out, lines + 1, -1 do out[i] = nil end
    end
    return out
end

-- ¿Se ve algo entre las filas y y y+h (puntos)?
function Base:visible(y, h)
    return self:px(y + h) > 0 and self:px(y) < self.H
end

-- Esquinas redondeadas de algo ya pintado: se repone el fondo fuera del arco
-- sin crear tablas en el bucle interior.
function Base:trimCorners(bb, x, y, w, h, r, bg)
    local W, H = bb:getWidth(), bb:getHeight()
    local c = Color8(bg)
    local r2 = r * r
    for j = 0, r - 1 do
        local dy = r - j - 0.5
        local dy2 = dy * dy
        local yt, yb = y + j, y + h - 1 - j
        for i = 0, r - 1 do
            local dx = r - i - 0.5
            if dx * dx + dy2 > r2 then
                local xl, xr = x + i, x + w - 1 - i
                if yt >= 0 and yt < H then
                    if xl >= 0 and xl < W then bb:setPixel(xl, yt, c) end
                    if xr >= 0 and xr < W then bb:setPixel(xr, yt, c) end
                end
                if yb >= 0 and yb < H then
                    if xl >= 0 and xl < W then bb:setPixel(xl, yb, c) end
                    if xr >= 0 and xr < W then bb:setPixel(xr, yb, c) end
                end
            end
        end
    end
end

function Base:frame(bb, x, y, w, h, r, gray)
    local t = max(1, self:px(1))
    self:rect(bb, x + r, y, w - 2 * r, t, gray)
    self:rect(bb, x + r, y + h - t, w - 2 * r, t, gray)
    self:rect(bb, x, y + r, t, h - 2 * r, gray)
    self:rect(bb, x + w - t, y + r, t, h - 2 * r, gray)
    for _, c in ipairs({ { x + r, y + r, 180 }, { x + w - r, y + r, 270 }, { x + w - r, y + h - r, 0 },
            { x + r, y + h - r, 90 } }) do
        if r > 1 and c[2] > -r and c[2] < self.H + r then C.arc(bb, c[1], c[2], r - t / 2, t, c[3], 90, gray) end
    end
end

---------------------------------------------------------------- Portadas

-- Portada de un archivo en px. Si aún no está leída se dibuja una de papel y
-- se pide para después; si el libro no trae portada, queda la de papel.
-- o: r, bg, band (título al pie), dark, title, author, shadow
function Base:cover(bb, file, x, y, w, h, o)
    if y + h <= 0 or y >= self.H then return end
    local r, bg = self:px(o.r or 5), o.bg or 0xFF
    if o.shadow then C.shadow(bb, x, y, w, h, r, self:px(14), self:px(6), 0.22) end
    local cover = file and Datos.cachedCover(file, w, h)
    if file and cover == nil then self.pending[#self.pending + 1] = { file = file, w = w, h = h } end
    local pt = self:pt(w)
    if cover then
        local sy = max(0, -y)
        bb:blitFrom(cover, x, y + sy, 0, sy, w, min(h - sy, self.H - y - sy))
        if o.band and o.title then
            -- 15 pt en una portada de 173 de ancho; en las demás, en proporción.
            local size = max(7, floor(pt * 0.087 + 0.5))
            local side, lead = floor(size * 0.8 + 0.5), size * 1.15
            local lines = self:lines(o.title, size, pt - 2 * side, "Serif", 2)
            local bh = self:px(floor(size * 1.35) + #lines * lead)
            self:rect(bb, x, y + h - bh, w, bh, 0xFF)
            for i, line in ipairs(lines) do
                self:text(bb, line, x + self:px(side), y + h - bh + self:px(size * 0.68 + (i - 0.5) * lead), size,
                    { weight = "Serif", gray = 0x00, max = pt - 2 * side })
            end
        end
        -- La portada entera (con su título al pie) conserva sus tonos.
        require("ink/originales").rect(bb, x, y + sy, w, min(h - sy, self.H - y - sy))
    else
        local paper = o.dark and 0x22 or 0xD9
        local ink = o.dark and 0xFF or 0x00
        self:rect(bb, x, y, w, h, paper)
        local title = o.title or Datos.stem(file or "")
        local size = max(9, floor(pt * 0.15 + 0.5))
        local pad = floor(pt * 0.12 + 0.5)
        -- Una palabra larga achica la letra antes que cortarse.
        for word in title:gmatch("%S+") do
            while size > 9 and self:width(word, size, "Serif") > self:px(pt - 2 * pad) do size = size - 1 end
        end
        local lines = self:lines(title, size, pt - 2 * pad, "Serif", 4)
        for i, line in ipairs(lines) do
            self:text(bb, line, x + self:px(pad), y + self:px(pad + (i - 0.5) * size * 1.18), size,
                { weight = "Serif", gray = ink, max = pt - 2 * pad })
        end
        if o.author and pt >= 100 then
            self:text(bb, o.author, x + self:px(pad), y + h - self:px(pad + 7), max(9, floor(pt * 0.082)),
                { gray = ink, max = pt - 2 * pad })
        end
    end
    self:trimCorners(bb, x, y, w, h, r, bg)
    self:frame(bb, x, y, w, h, r, o.line or 0x99)
end

-- Lee las portadas que faltan, de a una, y repinta al terminar. Las que KOReader
-- aún está extrayendo en segundo plano se reintentan cada segundo (hasta 10 veces).
function Base:loadPending()
    if self.loading or not self.pending or #self.pending == 0 then return end
    self.loading = true
    local loaded, retry, rounds = false, {}, 0
    local function step()
        if self.closed then return end
        local job = table.remove(self.pending, 1)
        while job and Datos.cachedCover(job.file, job.w, job.h) ~= nil do job = table.remove(self.pending, 1) end
        if job then
            local got = Datos.loadCover(Blitbuffer, job.file, job.w, job.h)
            if got then loaded = true elseif got == nil then retry[#retry + 1] = job end
            UIManager:scheduleIn(0.05, step)
        elseif #retry > 0 and rounds < 10 then
            rounds = rounds + 1
            self.pending, retry = retry, {}
            if not require("ink/datos_inicio").extracting() then require("ink/datos_inicio").rearm() end
            if loaded then loaded = false self:refresh("ui") end
            UIManager:scheduleIn(1, step)
        else
            self.loading = false
            if loaded then self:refresh("ui") end
        end
    end
    self._load = step
    UIManager:scheduleIn(0.1, step)
end

---------------------------------------------------------------- Barra de pestañas

-- Barra de pestañas flotante iOS 27 (Tab Bar - iPhone.pdf): cápsula principal
-- con píldora activa concéntrica + botón circular separado a la derecha para Buscar.
function Base:tabbar(bb, current)
    local main, detached = {}, nil
    for _, tab in ipairs(self.tabs) do
        if tab.detach then detached = tab else main[#main + 1] = tab end
    end
    local n = #main
    local pill_w = n * 104 + (n - 1) * 2 + 8
    local gap, det_d = 12, 62
    local total_w = detached and (pill_w + gap + det_d) or pill_w
    local x, y = (632 - total_w) / 2, self:pt(self.H) - 22 - 62
    local px, py, ph = self:x(x), self:px(y), self:px(62)
    self:pane(bb, px, py, self:px(pill_w), ph, ph / 2, { spread = 22 })
    for i, tab in ipairs(main) do
        local ix = x + 4 + (i - 1) * 106
        if tab.id == current then
            C.rrect(bb, self:x(ix), py + self:px(4), self:px(104), self:px(54), self:px(27), { fill = 0xDC })
        end
        local cx = self:x(ix + 52)
        self:icon(bb, tab.icon, cx, py + self:px(23), tab.w or 25, tab.h or 25)
        self:text(bb, tab.label, cx, py + self:px(46), 11,
            { weight = tab.id == current and "Bold" or "SemiBold", align = "center" })
        self:addHit(self:x(ix), py, self:px(106), ph, function() self:tab(tab.id) end)
    end
    if detached then
        local dx = x + pill_w + gap
        local dpx, dpd = self:x(dx), self:px(det_d)
        self:pane(bb, dpx, py, dpd, dpd, dpd / 2, { spread = 22 })
        if detached.id == current then
            C.rrect(bb, dpx + self:px(4), py + self:px(4), self:px(54), self:px(54), self:px(27), { fill = 0xDC })
        end
        self:icon(bb, detached.icon, dpx + floor(dpd / 2), py + floor(dpd / 2), detached.w or 25, detached.h or 25)
        self:addHit(dpx - self:px(4), py - self:px(4), dpd + self:px(8), dpd + self:px(8),
            function() self:tab(detached.id) end)
    end
end

function Base:tab(id)
    self.popup = nil
    self.stack = { { page = self:tabPage(id), scroll = 0 } }
    self:refresh("full")
end

---------------------------------------------------------------- Pantalla

-- Solo valen las zonas del contenido que quedan a la vista.
function Base:addHit(x, y, w, h, fn, hold)
    if not self.fixed then
        local y0, y1 = max(y, self.clip_top), min(y + h, self.clip_bottom)
        if y1 <= y0 then return end
        y, h = y0, y1 - y0
    end
    table.insert(self.hits, self.fixed and 1 or #self.hits + 1, { x = x, y = y, w = w, h = h, fn = fn, hold = hold })
end

function Base:homeIndicator(bb)
    self:round(bb, floor(self.W / 2) - self:px(100), self.H - self:px(13), self:px(200), self:px(6), self:px(3), 0x00)
    self:addHit(self:x(166), self.H - self:px(20), self:px(300), self:px(20), function() self:close() end)
end

function Base:paintContent(bb, page, entry)
    local bg = page.bg or 0xFF
    self:rect(bb, 0, 0, self.W, self.H, bg)
    local top = page.top or 90
    local bottom = self:pt(self.H) - (page.tab and 90 or 24)
    self.clip_top, self.clip_bottom = self:px(top), self:px(bottom)
    self.fixed = false
    self.hits, self.pending = {}, {}
    local content = page.paint(self, bb, top - entry.scroll) or 0
    entry.view = bottom - top
    entry.max_scroll = max(0, content - entry.view)
    return top
end

function Base:paintPage(bb)
    local entry = self:current()
    local page = entry.page
    local bg = page.bg or 0xFF
    local top = self:paintContent(bb, page, entry)
    if entry.scroll > entry.max_scroll then
        entry.scroll = entry.max_scroll
        self:paintContent(bb, page, entry)
    end
    self.fixed = true
    -- Lo que sube al desplazar queda tapado por la barra.
    self:rect(bb, 0, 0, self.W, self:px(top), page.head_bg or bg)
    self.clock_dy = page.clock_dy or 0
    if page.head then page.head(self, bb) end
    -- La hora se repone sobre lo ya pintado, sin cortar las sombras vecinas.
    self.clock_back:blitFrom(bb, 0, 0, self.clock_x, self.clock_y + self:px(self.clock_dy),
        self.clock_back:getWidth(), self.clock_back:getHeight())
    self:drawClock(bb)
    if entry.max_scroll > 0 then
        local view = entry.view
        local len = max(60, floor(view * view / (view + entry.max_scroll)))
        local len_max = min(len, 420)
        local at = (page.top or 90) + 14 + (view - 28 - len_max) * (entry.scroll / entry.max_scroll)
        self:round(bb, self:x(632 - 9), self:px(at), self:px(4), self:px(len_max), self:px(2), 0x9A)
    end
    if page.tab and self.tabs then self:tabbar(bb, page.tab) end
    self:homeIndicator(bb)
    if self.popup then self:paintPopup(bb) end
    self.fixed = false
end

function Base:render(bb)
    local ok, err = pcall(self.paintPage, self, bb)
    self.fixed = false
    if not ok then
        logger.warn("ink app:", err)
        self:rect(bb, 0, 0, self.W, self.H, 0xFF)
        pcall(self.text, self, bb, "No se pudo dibujar esta pantalla. Toca para volver.",
            floor(self.W / 2), floor(self.H / 2), 17, { align = "center" })
        self.popup = nil
        self.hits = { { x = 0, y = 0, w = self.W, h = self.H, fn = function() self:back() end } }
    end
    self:loadPending()
end

---------------------------------------------------------------- Menús y avisos

-- popup = { kind = "menu", x, y, w, rows, dim, behind(app, bb), tiles }
-- Fila: label, icon, check (bool), tap, off, right, arrow, sep (línea antes)
function Base:menu(popup)
    popup.kind = "menu"
    self.popup = popup
    self:refresh("ui")
end

function Base:alert(title, message, ok_label, ok_fn)
    self.popup = { kind = "alert", title = title, text = message, ok = ok_label, fn = ok_fn }
    self:refresh("ui")
end

function Base:closePopup()
    self.popup = nil
    self:refresh("ui")
end

-- Ejecuta la acción de un menú o aviso después de cerrarlo.
function Base:act(fn)
    self.popup = nil
    if fn then
        local ok, err = pcall(fn)
        if not ok then
            logger.warn("ink app:", err)
            self:info("No se pudo hacer: " .. tostring(err))
        end
    end
    if not self.closed then self:refresh("ui") end
end

function Base:menuHeight(p)
    local h = p.tiles and (10 + 66) or 20
    for _, row in ipairs(p.rows) do
        h = h + (p.row_h or 44) + (row.sep and 15 or 0)
    end
    if p.tiles then h = h + 10 end
    return h
end

function Base:paintMenu(bb, p)
    local w, h = p.w or 268, self:menuHeight(p)
    local x = p.x or (632 - w - 24)
    local y = min(p.y or 70, self:pt(self.H) - h - 16)
    local px, py, pw = self:x(x), self:px(y), self:px(w)
    C.shadow(bb, px, py, pw, self:px(h), self:px(32), self:px(40), self:px(14), 0.28)
    C.rrect(bb, px, py, pw, self:px(h), self:px(32), { fill = 0xFC, line = 0xBD, bw = max(1, self:px(1)) })
    local ry = y + 10
    if p.tiles then
        local tw = (w - 20 - 16) / 3
        for i, tile in ipairs(p.tiles) do
            local tx = x + 10 + (i - 1) * (tw + 8)
            C.rrect(bb, self:x(tx), self:px(ry), self:px(tw), self:px(66), self:px(18), { fill = 0xF0 })
            self:icon(bb, tile.icon, self:x(tx + tw / 2), self:px(ry + 24), 24, nil, tile.off and 0xA0 or nil)
            self:text(bb, tile.label, self:x(tx + tw / 2), self:px(ry + 50), 12,
                { weight = "SemiBold", align = "center", gray = tile.off and 0x99 or 0x00 })
            if not tile.off and tile.tap then
                self:addHit(self:x(tx), self:px(ry), self:px(tw), self:px(66), function() self:act(tile.tap) end)
            end
        end
        ry = ry + 76
    end
    local rh = p.row_h or 44
    local checks = false
    for _, row in ipairs(p.rows) do if row.check ~= nil then checks = true end end
    for _, row in ipairs(p.rows) do
        if row.sep then
            self:rect(bb, self:x(x + 22), self:px(ry + 7), self:px(w - 44), max(1, self:px(1)), 0xD4)
            ry = ry + 15
        end
        local mid = self:px(ry + rh / 2)
        local ink = row.off and 0x99 or 0x00
        local tx = x + 18
        if checks then
            if row.check then self:icon(bb, "m_check", self:x(x + 23), mid, 18) end
            tx = x + 36
        end
        if row.icon then
            if not checks then tx = x + 14 end
            self:icon(bb, row.icon, self:x(tx + 13), mid, 22, nil, row.off and 0xA0 or nil)
            tx = tx + 36
        elseif not checks then
            tx = x + 24
        end
        local room = w - (tx - x) - 12
        if row.right then
            local rw = self:text(bb, row.right, self:x(x + w - 18), mid, 15, { gray = 0x66, align = "right" })
            room = room - self:pt(rw) - 8
        end
        if row.arrow then
            self:icon(bb, "m_flecha", self:x(x + w - 26), mid, 16)
            room = room - 24
        end
        self:text(bb, row.label, self:x(tx), mid, 17, { weight = "Medium", gray = ink, max = room })
        if not row.off and row.tap then
            self:addHit(px, self:px(ry), pw, self:px(rh), function() self:act(row.tap) end)
        end
        ry = ry + rh
    end
    return { x = px, y = py, w = pw, h = self:px(h) }
end

function Base:paintAlert(bb, p)
    C.dim(bb, 0.72)
    -- Concentricidad exacta iOS 27 (Alert.pdf): botón h=48 (r=24) + margen 14 = tarjeta r=38.
    local w, pad, tpad = 368, 14, 24
    local title = self:lines(p.title, 19, w - 2 * tpad, "Bold", 3)
    local body = self:lines(p.text or "", 16, w - 2 * tpad, "Regular", 8)
    local h = 24 + #title * 24 + 8 + #body * 21 + 22 + 48 + pad
    local x, y = (632 - w) / 2, (self:pt(self.H) - h) / 2
    local px, py = self:x(x), self:px(y)
    C.shadow(bb, px, py, self:px(w), self:px(h), self:px(38), self:px(28), self:px(10), 0.20)
    C.panel(bb, px, py, self:px(w), self:px(h), self:px(38),
        { top = 0xF8, bot = 0xF2, hi = 0xFF, low = 0xF4, side = 0x96, bw = max(1, self:px(1)) })
    local ty = y + 24
    for _, line in ipairs(title) do
        self:text(bb, line, self:x(x + tpad), self:px(ty + 12), 19, { weight = "Bold", max = w - 2 * tpad })
        ty = ty + 24
    end
    ty = ty + 8
    for _, line in ipairs(body) do
        self:text(bb, line, self:x(x + tpad), self:px(ty + 10), 16, { gray = 0x33, max = w - 2 * tpad })
        ty = ty + 21
    end
    local by, bw = y + h - pad - 48, (w - 2 * pad - 10) / 2
    if p.ok then
        self:pill(bb, x + pad, by, bw, 48, "Cancelar", { fill = 0xE2, size = 17, fn = function() self:closePopup() end })
        self:pill(bb, x + pad + bw + 10, by, bw, 48, p.ok,
            { fill = 0x11, ink = 0xFF, size = 17, fn = function() self:act(p.fn) end })
    else
        self:pill(bb, x + pad, by, w - 2 * pad, 48, "OK", { fill = 0x11, ink = 0xFF, size = 17,
            fn = function() self:closePopup() end })
    end
end

function Base:paintPopup(bb)
    local p = self.popup
    self.hits = {}
    if p.kind == "custom" then
        p.paint(self, bb, p)
        return
    end
    if p.kind == "alert" then
        self:paintAlert(bb, p)
        return
    end
    if p.dim then self:rect(bb, 0, 0, self.W, self.H, p.dim) end
    if p.behind then p.behind(self, bb) end
    self.popup_box = self:paintMenu(bb, p)
    -- Tocar fuera cierra.
    self.hits[#self.hits + 1] = { x = 0, y = 0, w = self.W, h = self.H, fn = function(pos)
        local b = self.popup_box
        if b and pos.x >= b.x and pos.x < b.x + b.w and pos.y >= b.y and pos.y < b.y + b.h then return end
        self:closePopup()
    end }
end

---------------------------------------------------------------- Gestos y cierre

function Base:onSwipeAjustes(_, ges)
    if self.popup then
        self:closePopup()
        return true
    end
    local entry = self:current()
    local dir = ges.direction
    if dir == "east" then
        if ges.pos.x < self.W * 0.08 then
            -- Como en iOS: desde el borde izquierdo se retrocede un nivel; en la
            -- primera pantalla (sin «‹») se sale de la app.
            if #self.stack > 1 then self:back() else self:close() end
        elseif #self.stack > 1 then
            self:back()
        end
    elseif dir == "north" then
        -- Desde el borde de abajo hacia arriba: de vuelta al inicio.
        if ges.pos.y > self.H - floor(self.H * 0.06) then return self:close() end
        self:scrollBy(entry.page.step or (entry.view or 600) - 100)
    elseif dir == "south" then
        self:scrollBy(-(entry.page.step or (entry.view or 600) - 100))
    end
    return true
end

function Base:onBackAjustes()
    if self.popup then self:closePopup() else self:back() end
    return true
end

-- Pide un texto con el teclado de KOReader. `o` (opcional) lo muestra como la
-- ventana de iNK: { window = true, description, scopes = {...}, scope = n };
-- `fn(texto, ámbito)`.
function Base:ask(title, value, ok_label, fn, o)
    self.volatile = true
    o = o or {}
    local InputDialog = require("ui/widget/inputdialog")
    local dialog
    local width
    if o.window then
        local Screen = require("device").screen
        width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.7)
    end
    dialog = InputDialog:new{ title = title, input = value or "", width = width,
        description = o.description, scopes = o.scopes, scope = o.scope, _ink_window = o.window,
        buttons = { {
        { text = "Cancelar", id = "close", callback = function() UIManager:close(dialog) end },
        { text = ok_label or "OK", is_enter_default = true, callback = function()
            local value_in = dialog:getInputText()
            local scope = dialog.scope
            UIManager:close(dialog)
            if value_in ~= "" then self:act(function() fn(value_in, scope) end) end
        end },
    } } }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function Base:fileManager()
    local fm = require("apps/filemanager/filemanager").instance
    if not fm then error("la biblioteca no está abierta") end
    return fm
end

-- Cierra la app y el inicio y recién entonces hace `fn(fm)`.
function Base:leave(fn)
    self.leaving = true
    self:close()
    local home = Inicio.current
    if home then home:onCloseHome() end
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            fn(self:fileManager())
        end)
        if not ok then
            logger.warn("ink app:", err)
            require("ink/dialogos").fallo("No se pudo abrir", err)
        end
    end)
end

function Base:openBook(file)
    if not Datos.isFile(file) then return self:info("Ese archivo ya no está.") end
    local ok, can = pcall(function() return require("document/documentregistry"):hasProvider(file) end)
    if ok and not can then return self:info("KOReader no puede abrir este tipo de archivo.") end
    self:leave(function() require("apps/reader/readerui"):showReader(file) end, true)
end

function Base:onCloseWidget()
    self.closed = true
    UIManager:unschedule(self._tick)
    if self._load then UIManager:unschedule(self._load) end
    if self.clock_back then self.clock_back:free() self.clock_back = nil end
    if self.cache then self.cache:free() self.cache = nil end
    -- Las portadas leídas se conservan: al volver a abrir Archivos o la biblioteca
    -- ya están listas (ver LIMIT en datos_libros.lua).
    local module = self.module
    if module and module.current == self then module.current = nil end
    local home = Inicio.current
    if not self.leaving and home and home.reload then home:reload() end
end

pcall(function()
    local R = require("ink/registro")
    for _, name in ipairs({ "paintPage", "paintContent", "tab", "loadPending", "openBook", "push", "back" }) do
        R.wrap(Base, name, "app." .. name)
    end
end)
require("ink/guard").widget(Base, "app")
return Base
