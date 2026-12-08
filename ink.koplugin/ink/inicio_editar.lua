-- Editar el inicio (lienzo "iNK 27 · Editar inicio"): el pincel con su menú,
-- Agregar widget, Personalizar (modo y estilo de iconos), Fondo de pantalla y
-- Editar páginas. Todo sobre el inicio de iNK; no toca KOReader.

local Blitbuffer = require("ffi/blitbuffer")
local logger = require("logger")
local UIManager = require("ui/uimanager")
local Lienzo = require("ink/lienzo")
local Widgets = require("ink/inicio_widgets")

local floor, max, min, sin, cos, pi = math.floor, math.max, math.min, math.sin, math.cos, math.pi
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8

---------------------------------------------------------------- Iconos de línea

-- Dibujos sencillos (los del lienzo) hechos con trazos. s = lado en px.
local function glyph(self, bb, name, cx, cy, s, gray)
    local th = max(2, s * 0.085)
    local function line(...) C.stroke(bb, { ... }, th, gray) end
    local function pt(x, y) return { cx + x * s, cy + y * s } end
    if name == "brush" then
        line(pt(0.30, -0.30), pt(-0.05, 0.05))
        line(pt(0.30, -0.30), pt(0.38, -0.38))
        C.disc(bb, cx - 0.17 * s, cy + 0.22 * s, s * 0.14, gray)
        line(pt(-0.22, 0.12), pt(0.0, 0.34))
    elseif name == "check" then
        C.stroke(bb, { pt(-0.34, 0.02), pt(-0.10, 0.26), pt(0.36, -0.28) }, max(3, s * 0.11), gray)
    elseif name == "plus" then
        line(pt(0, -0.34), pt(0, 0.34))
        line(pt(-0.34, 0), pt(0.34, 0))
    elseif name == "minus" then
        C.stroke(bb, { pt(-0.3, 0), pt(0.3, 0) }, max(3, s * 0.12), gray)
    elseif name == "widgets" then
        local a, b = s * 0.34, s * 0.04
        local r = s * 0.08
        C.rrect(bb, floor(cx - a - s * 0.14 + 0.5), floor(cy - a - s * 0.14 + 0.5), floor(a + 0.5), floor(a + 0.5), r, { fill = gray })
        C.rrect(bb, floor(cx - a - s * 0.14 + 0.5), floor(cy + b + 0.5), floor(a + 0.5), floor(a + 0.5), r, { fill = gray })
        C.rrect(bb, floor(cx + b + 0.5), floor(cy + b + 0.5), floor(a + 0.5), floor(a + 0.5), r, { fill = gray })
        local px, py = cx + s * 0.22, cy - s * 0.24
        C.stroke(bb, { { px, py - s * 0.18 }, { px, py + s * 0.18 } }, th, gray)
        C.stroke(bb, { { px - s * 0.18, py }, { px + s * 0.18, py } }, th, gray)
    elseif name == "sun" then
        C.arc(bb, cx, cy, s * 0.2, th, 0, 360, gray)
        C.disc(bb, cx, cy, s * 0.1, gray)
        for k = 0, 7 do
            local a = k * pi / 4
            C.stroke(bb, { { cx + cos(a) * s * 0.34, cy + sin(a) * s * 0.34 },
                { cx + cos(a) * s * 0.46, cy + sin(a) * s * 0.46 } }, th, gray)
        end
    elseif name == "photo" then
        C.stroke(bb, { pt(-0.42, -0.34), pt(0.42, -0.34), pt(0.42, 0.34), pt(-0.42, 0.34), pt(-0.42, -0.34) }, th, gray)
        C.disc(bb, cx - 0.16 * s, cy - 0.12 * s, s * 0.07, gray)
        C.stroke(bb, { pt(-0.40, 0.28), pt(-0.10, 0.0), pt(0.08, 0.16), pt(0.2, 0.06), pt(0.40, 0.26) }, th, gray)
    elseif name == "pages" then
        C.stroke(bb, { pt(-0.22, -0.44), pt(0.22, -0.44), pt(0.22, 0.44), pt(-0.22, 0.44), pt(-0.22, -0.44) }, th, gray)
        line(pt(-0.1, -0.26), pt(0.1, -0.26))
        line(pt(-0.1, 0.06), pt(0.1, 0.06))
        line(pt(-0.1, 0.24), pt(0.1, 0.24))
    end
end

local function pill(self, bb, x, y, w, h, name, gray)
    self:glass(bb, x, y, w, h, h / 2, 0.84)
    glyph(self, bb, name, x + w / 2, y + h / 2, h * 0.58, gray)
end

return function(Home)

---------------------------------------------------------------- Pastillas del modo editar

-- Botones circulares 48×48 pt (iOS 27 Toolbar - Top: un solo ícono va en círculo).
function Home:paintEditPills(bb)
    local t = self:theme()
    local d, y = self:px(48), self:px(18)
    local lx, rx = self:x(24), self:x(632 - 24) - d
    pill(self, bb, lx, y, d, d, "brush", t.ink)
    self:hit(self.hits, lx - self:px(10), 0, d + self:px(20), y + d + self:px(14), function() self:setOverlay("editmenu") end)
    pill(self, bb, rx, y, d, d, "check", t.ink)
    self:hit(self.hits, rx - self:px(10), 0, d + self:px(20), y + d + self:px(14), function() self:setEditing(false) end)
end

---------------------------------------------------------------- Menú del pincel

-- Menú contextual estilo iOS 27 (Menus/Light Examples.pdf): sin líneas
-- divisorias entre acciones del mismo grupo.
function Home:paintEditMenu(bb)
    local t = self:theme()
    local rows = {
        { "widgets", "Agregar widget", function() self.gallery_page = 1 self:setOverlay("gallery") end },
        { "sun", "Personalizar", function() self:setOverlay("personalize") end },
        { "photo", "Fondo de pantalla", function() self.wall_pick = self.wall self:setOverlay("wallpaper") end },
        { "pages", "Editar páginas", function() self:setOverlay("pages") end },
    }
    local x, y, w = self:x(24), self:px(76), self:px(304)
    local rh = self:px(54)
    local h = rh * #rows + self:px(20)
    self:glassOverContent(bb, x, y, w, h, self:px(28), 0.9)
    self.menu_box = { x = x, y = y, w = w, h = h }
    for i, r in ipairs(rows) do
        local ry = y + self:px(10) + (i - 1) * rh
        glyph(self, bb, r[1], x + self:px(44), ry + rh / 2, self:px(26), t.ink)
        self:text(bb, r[2], x + self:px(76), ry + floor(rh / 2), 17, { weight = "Medium", max = 212 })
        self:hit(self.over_hits, x, ry, w, rh, r[3])
    end
end

---------------------------------------------------------------- Agregar widget

-- Reparte el catálogo en hojas: chicos de tres en tres, medianos y grandes solos.
local function galleryPages()
    local sizes = Widgets.SIZES
    local pages, current, x, y, row = {}, {}, 32, 0, 0
    local avail = 650
    for _, id in ipairs(Widgets.ORDER) do
        local w = Widgets.catalog[id]
        local size = sizes[w.size]
        local box = size[2] + (w.size == "s" and 36 or 58)
        if x + size[1] > 600 then x, y, row = 32, y + row + 14, 0 end
        if y + box > avail then
            pages[#pages + 1] = current
            current, x, y, row = {}, 32, 0, 0
        end
        current[#current + 1] = { id = id, x = x, y = y, w = size[1], h = size[2], small = w.size == "s" }
        row = max(row, box)
        x = x + size[1] + 20
    end
    if #current > 0 then pages[#pages + 1] = current end
    return pages
end

function Home:turnGallery(d)
    local n = #galleryPages()
    local to = max(1, min(n, (self.gallery_page or 1) + d))
    if to == (self.gallery_page or 1) then return end
    self.gallery_page = to
    self:setOverlay("gallery")
end

function Home:paintGallery(bb)
    local t = self:theme()
    local p = self:painter()
    local pages = galleryPages()
    self.gallery_page = max(1, min(#pages, self.gallery_page or 1))
    local x, y = self:x(8), self:px(52)
    local w, h = self:px(616), self.H - y - self:px(8)
    self:glassOverContent(bb, x, y, w, h, self:px(38), 0.92)
    self.menu_box = { x = x, y = y, w = w, h = h }
    C.rrect(bb, x + floor(w / 2) - self:px(29), y + self:px(6), self:px(58), self:px(4), self:px(2), { fill = self.dark and 0x66 or 0xC4 })
    self:text(bb, "Agregar widget", x + floor(w / 2), y + self:px(44), 20, { weight = "SemiBold", align = "center" })
    for _, it in ipairs(pages[self.gallery_page] or {}) do
        local def = Widgets.catalog[it.id]
        local r = { x = it.x, y = 128 + it.y, w = it.w, h = it.h }
        local ok, err = pcall(def.draw, self, p, bb, r)
        if not ok then logger.warn("iNK widget " .. it.id .. ":", err) end
        local fits = Widgets.fits(Widgets.pages()[self.page] or {}, it.id)
        p:label(bb, def.name, r.x + r.w / 2, r.y + r.h + 16, 16,
            { weight = "SemiBold", gray = fits and t.ink or t.soft, align = "center" })
        if not it.small then
            p:label(bb, fits and def.note or "No cabe en esta página", r.x + r.w / 2, r.y + r.h + 40, 13,
                { gray = t.soft, align = "center", max = r.w - 20 })
        end
        self:hit(self.over_hits, p:x(r.x), p:px(r.y), p:px(r.w), p:px(r.h + (it.small and 32 or 54)),
            function() if fits then self:addWidget(it.id) end end)
    end
    if #pages > 1 then
        for i = 1, #pages do
            C.disc(bb, self:x(316 + (i - (#pages + 1) / 2) * 16), self.H - self:px(28), self:px(3.5),
                i == self.gallery_page and t.ink or t.track)
        end
    end
end

---------------------------------------------------------------- Personalizar

function Home:setIconStyle(style)
    if self.icons == style then return end
    self.icons = style
    G_reader_settings:saveSetting("ink_icon_style", style)
    self:applyChanges()
end

function Home:paintPersonalize(bb)
    local t = self:theme()
    local x, w, h = self:x(8), self:px(616), self:px(336)
    local y = self.H - h - self:px(8)
    self:glassOverContent(bb, x, y, w, h, self:px(38), 0.95)
    self.menu_box = { x = x, y = y, w = w, h = h }
    C.rrect(bb, x + floor(w / 2) - self:px(29), y + self:px(6), self:px(58), self:px(4), self:px(2), { fill = self.dark and 0x66 or 0xC4 })
    local mid = y + self:px(52)
    -- El sol cambia entre claro y obscuro.
    glyph(self, bb, "sun", x + self:px(48), mid, self:px(40), t.ink)
    self:text(bb, "Personalizar", x + floor(w / 2), mid, 20, { weight = "SemiBold", align = "center" })
    local function square(sx, side, filled, big)
        local d, r = self:px(side), self:px(side * 0.3)
        C.rrect(bb, sx, mid + self:px(13) - d, d, d, r,
            filled and { fill = t.ink } or { fill = t.glass, line = t.ink, bw = max(2, self:px(2)) })
        self:hit(self.over_hits, sx - self:px(5), y, d + self:px(10), self:px(92), function() self:setBigIcons(big) end)
    end
    square(x + w - self:px(80), 16, not self.big, false)
    square(x + w - self:px(54), 26, self.big, true)
    self:hit(self.over_hits, x, y, self:px(100), self:px(92), function()
        self.dark = not self.dark
        G_reader_settings:saveSetting("sios_home_dark", self.dark)
        self:applyChanges()
    end)
    -- Estilo de los iconos: Oscuro (fondo negro) y Claro (fondo blanco).
    local d = self:px(104)
    for i, opt in ipairs({ { "oscuro", "Oscuro" }, { "claro", "Claro" } }) do
        local cx = x + floor(w * (i == 1 and 0.28 or 0.72))
        local ty = y + self:px(114)
        local file = self.plugin_dir .. "iconos/inicio/" .. (opt[1] == "claro" and "claro/" or "") .. "libros.png"
        self:image(bb, { file = file, width = d, height = d, alpha = true, keep = true }, cx - floor(d / 2), ty)
        local selected = self.icons == opt[1]
        local tw = self:textWidth(opt[2], 19, selected and "SemiBold" or "Medium")
        local pw, ph = tw + self:px(40), self:px(40)
        local py = ty + d + self:px(18)
        if selected then
            C.rrect(bb, cx - floor(pw / 2), py, pw, ph, ph / 2, { fill = 0xFF, line = self.dark and 0x77 or 0xC8, bw = max(1, self:px(1)) })
        end
        self:text(bb, opt[2], cx, py + floor(ph / 2), 19, { weight = selected and "SemiBold" or "Medium", align = "center",
            gray = selected and 0x00 or t.ink })
        self:hit(self.over_hits, cx - self:px(100), ty - self:px(6), self:px(200), d + self:px(76),
            function() self:setIconStyle(opt[1]) end)
    end
end

---------------------------------------------------------------- Fondo de pantalla

local WALL_SHADE = { pliegues = 0x9A, dunas = 0xB4, cristal = 0xD0, noche = 0x33, ninguno = 0x11 }

function Home:paintWallpaper(bb)
    local WALLS = require("ink/inicio").WALLS
    local pick = self.wall_pick or self.wall
    bb:fill(Color8(0x00))
    self.menu_box = { x = 0, y = 0, w = self.W, h = self.H }
    local keep = self.wall
    self.wall = pick
    local wall = self:loadWall()
    self.wall = keep
    -- Vista previa del inicio con ese fondo (por bloques: es solo una muestra).
    local pw, ph = self:px(264), self:px(352)
    local px, py = self:x(316) - floor(pw / 2), self:px(92)
    local step = 4
    local sx, sy = self.W / pw, self.H / ph
    for j = 0, ph - 1, step do
        for i = 0, pw - 1, step do
            local c = wall:getPixel(min(self.W - 1, floor(i * sx)), min(self.H - 1, floor(j * sy))):getColor8().a
            bb:paintRect(px + i, py + j, min(step, pw - i), min(step, ph - j), Color8(c))
        end
    end
    local light = self.icons == "claro"
    local tile = light and 0xF2 or 0x1B
    local cell = floor(pw / 4)
    for row = 0, 1 do
        for col = 0, 3 do
            C.rrect(bb, px + col * cell + floor(cell * 0.14), py + self:px(30) + row * floor(cell * 1.05), floor(cell * 0.72),
                floor(cell * 0.72), floor(cell * 0.18), { fill = tile })
        end
    end
    C.rrect(bb, px + floor(pw * 0.06), py + floor(ph * 0.46), floor(pw * 0.88), floor(ph * 0.2), self:px(10),
        { fill = self.dark and 0x22 or 0xF8, alpha = 0.78 })
    C.rrect(bb, px + floor(pw * 0.06), py + ph - self:px(50), floor(pw * 0.88), self:px(40), self:px(14),
        { fill = self.dark and 0x22 or 0xF8, alpha = 0.7 })
    C.stroke(bb, { { px, py }, { px + pw, py }, { px + pw, py + ph }, { px, py + ph }, { px, py } }, max(2, self:px(1.5)), 0x77)
    -- Cancelar y Listo.
    local function button(x, label, fn)
        local w, h, y = self:px(130), self:px(46), self:px(18)
        C.rrect(bb, x, y, w, h, h / 2, { fill = 0x2A, line = 0x77, bw = max(1, self:px(1.5)) })
        self:text(bb, label, x + floor(w / 2), y + floor(h / 2), 18, { weight = "SemiBold", gray = 0xFF, align = "center" })
        self:hit(self.over_hits, x - self:px(6), 0, w + self:px(12), y + h + self:px(14), fn)
    end
    button(self:x(24), "Cancelar", function() self.wall_pick = nil self:setOverlay(nil) end)
    button(self:x(632 - 24) - self:px(130), "Listo", function()
        self.wall = pick
        G_reader_settings:saveSetting("sios_home_wall", pick)
        self.wall_pick, self.overlay = nil, nil
        self:applyChanges()
    end)
    -- Fondos disponibles.
    local n = #WALLS
    for i, w in ipairs(WALLS) do
        local cx = self:x(632 / n * (i - 0.5))
        local cy = self.H - self:px(112)
        if pick == w[1] then
            C.disc(bb, cx, cy, self:px(41), 0xFF)
            C.disc(bb, cx, cy, self:px(38), 0x00)
        end
        C.disc(bb, cx, cy, self:px(35), WALL_SHADE[w[1]] or 0x88)
        self:text(bb, w[2], cx, cy + self:px(58), 14, { weight = "SemiBold", gray = 0xFF, align = "center", max = 112 })
        self:hit(self.over_hits, cx - self:px(56), cy - self:px(48), self:px(112), self:px(120), function()
            self.wall_pick = w[1]
            self:setOverlay("wallpaper")
        end)
    end
end

---------------------------------------------------------------- Editar páginas

function Home:addPage()
    if Widgets.addPage() then
        self.overlay = "pages"
        self:rebuild("ui")
    end
end

function Home:removePageConfirmed()
    local k = self.pending_page
    self.pending_page = nil
    if k and Widgets.removePage(k) then
        local n = Widgets.count()
        if (self.page or 1) > k then self.page = self.page - 1 end
        self.page = max(1, min(self.page or 1, n))
    end
    self.overlay = "pages"
    self:rebuild("ui")
end

function Home:paintPages(bb)
    local t = self:theme()
    local wall = self:loadWall()
    bb:blitFrom(wall, 0, 0, 0, 0, self.W, self.H)
    self.menu_box = { x = 0, y = 0, w = self.W, h = self.H }
    local label = self:labelGray(bb)
    local n, pages = Widgets.count(), Widgets.pages()
    local tw, th = self:px(125), self:px(160)
    local function cell(i)
        return self:x(36 + (i % 4) * 145), self:px(112 + floor(i / 4) * 224)
    end
    local wd, wy = self:px(48), self:px(18)
    pill(self, bb, self:x(632 - 24) - wd, wy, wd, wd, "check", t.ink)
    self:hit(self.over_hits, self:x(632 - 24) - wd - self:px(10), 0, wd + self:px(20), wy + wd + self:px(14),
        function() self:setOverlay(nil) end)
    local scale = 125 / 632
    for i = 1, n do
        local x, y = cell(i - 1)
        if n > 1 then
            self:hit(self.over_hits, x - self:px(14), y - self:px(14), self:px(40), self:px(40),
                function() self.pending_page = i self:setOverlay("confirmpage") end)
        end
        self:hit(self.over_hits, x, y, tw, th + self:px(30), function()
            self.overlay = nil
            if self.page == i then
                self:composeOverlay()
                UIManager:setDirty(self, "ui")
            else
                self:setPage(i)
            end
        end)
        self:glass(bb, x, y, tw, th, self:px(22), 0.82)
        for _, r in pairs(Widgets.layout(pages[i] or {})) do
            C.rrect(bb, x + self:px(r.x * scale), y + self:px(r.y * scale), max(2, self:px(r.w * scale)),
                max(2, self:px(r.h * scale)), self:px(4), { fill = self.dark and 0xB0 or 0x55 })
        end
        self:text(bb, "Página " .. i, x + floor(tw / 2), y + th + self:px(18), 15, { weight = "SemiBold", gray = label, align = "center" })
        if n > 1 then
            C.disc(bb, x + self:px(2), y + self:px(2), self:px(16), 0xF0)
            C.disc(bb, x + self:px(2), y + self:px(2), self:px(14), 0xFF)
            C.stroke(bb, { { x - self:px(5), y + self:px(2) }, { x + self:px(9), y + self:px(2) } }, max(2, self:px(2.6)), 0x11)
        end
    end
    if n < Widgets.MAX then
        local x, y = cell(n)
        self:glass(bb, x, y, tw, th, self:px(22), 0.6)
        glyph(self, bb, "plus", x + floor(tw / 2), y + floor(th / 2), self:px(52), t.ink)
        self:text(bb, "Agregar página", x + floor(tw / 2), y + th + self:px(18), 15, { weight = "SemiBold", gray = label, align = "center", max = 130 })
        self:hit(self.over_hits, x, y, tw, th + self:px(30), function() self:addPage() end)
    end
end

function Home:paintConfirmPage(bb)
    self:paintPages(bb)
    self.over_hits = {}
    C.dim(bb, 0.62)
    local t = self:theme()
    local x, y, w, h = self:x(36), self:px(302), self:px(560), self:px(222)
    self:glassOverContent(bb, x, y, w, h, self:px(38), 0.95)
    self.menu_box = { x = 0, y = 0, w = self.W, h = self.H }
    local count = #((Widgets.pages()[self.pending_page or 0]) or {})
    self:text(bb, "¿Quitar esta página?", x + self:px(28), y + self:px(44), 22, { weight = "Bold" })
    self:text(bb, count == 1 and "Se borrará su widget." or ("Se borrarán sus " .. count .. " widgets."),
        x + self:px(28), y + self:px(84), 17, { gray = t.soft })
    self:text(bb, "Tus apps y datos no se tocan.", x + self:px(28), y + self:px(108), 17, { gray = t.soft })
    -- Concentricidad exacta iOS 27: botón h=48 (r=24) + margen 14 = tarjeta r=38.
    local pad, gap, bh = self:px(14), self:px(12), self:px(48)
    local bw = floor((w - pad * 2 - gap) / 2)
    local by = y + h - pad - bh
    local bx1, bx2 = x + pad, x + pad + bw + gap
    C.rrect(bb, bx1, by, bw, bh, bh / 2, { fill = self.dark and 0x3A or 0xE2 })
    self:text(bb, "Cancelar", bx1 + floor(bw / 2), by + floor(bh / 2), 18, { weight = "Medium", gray = t.ink, align = "center" })
    C.rrect(bb, bx2, by, bw, bh, bh / 2, { fill = self.dark and 0xFF or 0x11 })
    self:text(bb, "Quitar", bx2 + floor(bw / 2), by + floor(bh / 2), 18, { weight = "Bold", gray = self.dark and 0x00 or 0xFF, align = "center" })
    self:hit(self.over_hits, bx1, by, bw, bh, function() self.pending_page = nil self:setOverlay("pages") end)
    self:hit(self.over_hits, bx2, by, bw, bh, function() self:removePageConfirmed() end)
end

end
