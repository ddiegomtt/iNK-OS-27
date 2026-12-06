-- Inicio estilo iOS 27 (primera versión, de prueba). Es una pantalla propia que
-- se abre desde el menú: no cambia los ajustes de KOReader.
-- Las medidas son las del diseño, en puntos sobre 632 x 840 (1 pt = 2 px en un
-- Paperwhite de 1264 x 1680).

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Font = require("ui/font")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local ImageWidget = require("ui/widget/imagewidget")
local Originales = require("ink/originales")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Datos = require("ink/datos_inicio")
local Glass = require("ink/glass")
do
    local ok, DS = pcall(require, "datastorage")
    if ok and DS and DS.getDataDir then Glass.cache_dir = DS:getDataDir() .. "/cache/ink_iconos" end
end
local Lienzo = require("ink/lienzo")

local Screen = Device.screen
local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8
local Shapes = require("ink/shapes")

local M = {}

M.WALLS = {
    { "pliegues", "Pliegues" }, { "dunas", "Dunas" }, { "cristal", "Cristal" },
    { "noche", "Noche" }, { "ninguno", "Sin fondo" },
}
M.GOAL = 30  -- minutos de lectura al día, si no se ha cambiado
function M.goal() return tonumber(G_reader_settings:readSetting("sios_day_goal")) or M.GOAL end

local function setting(name, default)
    local v = G_reader_settings:readSetting(name)
    if v == nil then return default end
    return v
end

local THEMES = {
    claro = { page = 0xEF, card = 0xFF, card_a = 0.95, ink = 0x00, soft = 0x3D, track = 0xC6,
        glass = 0xF8, glass_a = 0.76, edge = 0x94, hi = 0xFF, gauge = 0x9C, pill = 0xFF, pill_edge = 0x70,
        key = 0x11, key_ink = 0xFF, btn = 0xDD },
    obscuro = { page = 0x00, card = 0x1C, card_a = 0.95, ink = 0xFF, soft = 0xD2, track = 0x66,
        glass = 0x22, glass_a = 0.76, edge = 0x8E, hi = 0x66, gauge = 0x66, pill = 0x22, pill_edge = 0x88,
        key = 0xFF, key_ink = 0x00, btn = 0x55 },
}

---------------------------------------------------------------- Letra

-- KOReader antepone "./fonts/" al nombre: con "../" la ruta sale de esa
-- carpeta. Si Inter no carga, se usa la letra de la interfaz.
local font_names = {}
local function face(dir, weight, px)
    local size = max(6, floor(px / (Screen:scaleBySize(1000) / 1000) + 0.5))
    local name = font_names[weight]
    if name then
        local f = Font:getFace(name, size)
        if f then return f, false end
    else
        local path = dir .. "iosconfig/fonts/" .. (weight == "Serif" and "Literata-SemiBold.ttf" or weight == "SerifRegular" and "Literata-Regular.ttf"
            or ("Inter-" .. weight .. ".otf"))
        for _, candidate in ipairs({ "../" .. (path:gsub("^%./", "")), path }) do
            local ok, f = pcall(Font.getFace, Font, candidate, size)
            if ok and f then
                font_names[weight] = candidate
                return f, false
            end
        end
    end
    return Font:getFace("cfont", size), weight == "Bold" or weight == "SemiBold" or weight == "Serif"
end

---------------------------------------------------------------- Portada

-- La portada se saca una vez y se conserva mientras KOReader siga abierto.
local covers = {}
function M.cachedCover(file)
    if covers.file == file and covers.bb then return covers.bb end
    if covers.bb then covers.bb:free() end
    covers = { file = file, bb = Datos.cover(file) }
    return covers.bb
end

---------------------------------------------------------------- Pantalla

local Home = InputContainer:extend{
    name = "sios_inicio",
    covers_fullscreen = true,
}
M.Home = Home

function Home:init()
    self.W, self.H = Screen:getWidth(), Screen:getHeight()
    self.s = min(self.W / 632, self.H / 840)
    self.ox = floor((self.W - 632 * self.s) / 2)
    self.dimen = Geom:new{ x = 0, y = 0, w = self.W, h = self.H }
    local function range() return self.dimen end
    self.ges_events = {
        TapHome = { GestureRange:new{ ges = "tap", range = range } },
        SwipeHome = { GestureRange:new{ ges = "swipe", range = range } },
        HoldHome = { GestureRange:new{ ges = "hold", range = range } },
    }
    if Device:hasKeys() then self.key_events = { CloseHome = { { "Back" } } } end
    self.wall = setting("sios_home_wall", "pliegues")
    self.dark = setting("sios_home_dark", false)
    self.big = setting("sios_home_big_icons", false)
    self.icons = setting("ink_icon_style", "oscuro")
    self.book = Datos.lastBook()
    if self.book then self.cover = M.cachedCover(self.book.file) end
    self.stats = Datos.stats(os.time())
    self.page, self.editing = 0, false
    self:compose()
    self._tick = function()
        if self.closed then return end
        self:paintClock()
        self:schedule()
    end
    self:schedule()
end

function Home:schedule()
    UIManager:unschedule(self._tick)
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self._tick)
end

function Home:px(v) return floor(v * self.s + 0.5) end
function Home:x(v) return self.ox + self:px(v) end
-- El diseño mide 840 de alto: lo de abajo se ancla al borde inferior.
function Home:fromBottom(v) return self.H - self:px(v) end

function Home:theme() return self.dark and THEMES.obscuro or THEMES.claro end

-- Texto centrado en vertical en `cy`. o: weight, gray, align, max.
function Home:text(bb, str, x, cy, size, o)
    o = o or {}
    local f, fake_bold = face(self.plugin_dir, o.weight or "Regular", self:px(size))
    local function widget(gray)
        return TextWidget:new{ text = str, face = f, bold = fake_bold, fgcolor = Color8(gray),
            max_width = o.max and self:px(o.max) or nil }
    end
    local w = widget(o.gray or self:theme().ink)
    local dim = w:getSize()
    if o.align == "center" then x = x - floor(dim.w / 2)
    elseif o.align == "right" then x = x - dim.w end
    local y = cy - floor(dim.h / 2)
    w:paintTo(bb, x, y)
    w:free()
    return dim.w
end

function Home:textWidth(str, size, weight)
    local f, fake_bold = face(self.plugin_dir, weight, self:px(size))
    local w = TextWidget:new{ text = str, face = f, bold = fake_bold }
    local dim = w:getSize()
    w:free()
    return dim.w
end

-- opts.keep: es un gráfico (portada, icono de app), no se invierte en modo oscuro.
function Home:image(bb, opts, x, y)
    local keep = opts.keep
    opts.keep = nil
    opts.original_in_nightmode = false
    local ok, err = pcall(function()
        local w = ImageWidget:new(opts)
        if keep then
            Originales.keep(Blitbuffer, bb, x, y, opts.width, opts.height,
                function(target, tx, ty) w:paintTo(target, tx, ty) end)
        else
            w:paintTo(bb, x, y)
        end
        w:free()
    end)
    if not ok then logger.warn("ink inicio: imagen", err) end
    return ok
end

function Home:icon(bb, id, x, y, size)
    local d = self:px(size or 56)
    if not self:image(bb, { file = self.plugin_dir .. "iconos/inicio/" .. (self.icons == "claro" and "claro/" or "") .. id .. ".png", width = d, height = d,
            alpha = true, keep = true }, x, y) then
        C.rrect(bb, x, y, d, d, self:px(14), { fill = 0x11 })
    end
end

function Home:hit(list, x, y, w, h, fn)
    list[#list + 1] = { x = x, y = y, w = w, h = h, fn = fn }
end

function Home:card(bb, x, y, w, h)
    local t = self:theme()
    C.rrect(bb, x, y, w, h, self:px(28), { fill = t.card, alpha = t.card_a, src = self.blurred })
end

-- Rectángulo redondeado liso.
function Home:fill(bb, x, y, w, h, r, gray)
    C.rrect(bb, x, y, w, h, r, { fill = gray })
end

function Home:glass(bb, x, y, w, h, r, alpha, noshadow)
    local t = self:theme()
    if not noshadow then C.shadow(bb, x, y, w, h, r, self:px(22), self:px(7), 0.13) end
    C.rrect(bb, x, y, w, h, r, { fill = t.glass, alpha = alpha or t.glass_a, src = self.blurred,
        line = t.edge, bw = max(1, self:px(1)), hi = t.hi, hh = self:px(2) })
end

---------------------------------------------------------------- Fondo y base

-- El fondo y su versión desenfocada (ya calculada) se guardan en memoria: al
-- reabrir o cambiar el tamaño de los iconos no se vuelven a leer.
local walls = {}

function Home:loadWall()
    local t = self:theme()
    local key = self.wall .. (self.dark and "_obscuro" or "_claro") .. self.W .. "x" .. self.H
    if walls.key == key then return walls.wall, walls.blurred end
    if walls.wall then walls.wall:free() walls.blurred:free() end
    local function load(suffix)
        local bb = Blitbuffer.new(self.W, self.H, Blitbuffer.TYPE_BB8)
        bb:fill(Color8(t.page))
        local ok = true
        if self.wall ~= "ninguno" then
            local file = self.plugin_dir .. "fondos/" .. self.wall .. (self.dark and "_obscuro" or "_claro") .. suffix .. ".png"
            ok = self:image(bb, { file = file, width = self.W, height = self.H, file_do_cache = false }, 0, 0)
        end
        return bb, ok
    end
    local wall, ok1 = load("")
    local blurred, ok2 = load("_desenfocado")
    walls = { key = (ok1 and ok2) and key or nil, wall = wall, blurred = blurred }
    return wall, blurred
end

function Home:paintBook(bb)
    local t, book = self:theme(), self.book
    local x, y = self:x(24), self:px(90)
    self:card(bb, x, y, self:px(584), self:px(196))
    local cx, cy, cw, ch = self:x(44), y + self:px(21), self:px(108), self:px(154)
    local covered = self.cover and self:image(bb, { image = self.cover, image_disposable = false,
        width = cw, height = ch, keep = true }, cx, cy)
    if not covered then
        C.rrect(bb, cx, cy, cw, ch, self:px(8), { fill = t.track })
        local letter = book and book.title:match("^[%z\1-\127\194-\244][\128-\191]*") or "—"
        self:text(bb, letter, cx + floor(cw / 2), cy + floor(ch / 2), 40, { weight = "Bold", align = "center" })
    end
    local tx = self:x(172)
    self:text(bb, "SEGUIR LEYENDO", tx, y + self:px(30), 13, { weight = "SemiBold", gray = t.soft })
    if not book then
        self:text(bb, "Aún no has abierto un libro", tx, y + self:px(62), 22, { weight = "Bold", max = 416 })
        self:text(bb, "Toca aquí para ver tus libros", tx, y + self:px(92), 15, { gray = t.soft })
        return
    end
    self:text(bb, book.title, tx, y + self:px(57), 22, { weight = "Bold", max = 416 })
    if book.authors then
        self:text(bb, book.authors, tx, y + self:px(84), 15, { gray = t.soft, max = 416 })
    end
    local pct = max(0, min(1, book.percent or 0))
    local bar_y, bar_w, bar_h = y + self:px(144), self:px(416), self:px(6)
    C.rrect(bb, tx, bar_y, bar_w, bar_h, bar_h / 2, { fill = t.track })
    if pct > 0 then
        C.rrect(bb, tx, bar_y, max(bar_h, floor(bar_w * pct)), bar_h, bar_h / 2, { fill = t.ink })
    end
    self:text(bb, book.percent and (floor(pct * 100 + 0.5) .. " % leído") or "Sin empezar",
        tx, y + self:px(167), 13, { gray = t.soft })
end

function Home:paintStats(bb)
    local t, st = self:theme(), self.stats
    local y, w, h = self:px(304), self:px(283), self:px(150)
    local x1, x2 = self:x(24), self:x(325)
    self:card(bb, x1, y, w, h)
    self:card(bb, x2, y, w, h)

    local cx, cy = x1 + self:px(64), y + self:px(75)
    C.arc(bb, cx, cy, self:px(38), self:px(12), -90, 360, t.track)
    local done = st and min(1, st.today / M.goal()) or 0
    if done > 0 then C.arc(bb, cx, cy, self:px(38), self:px(12), -90, done >= 1 and 360 or done * 360, t.ink) end
    local tx = x1 + self:px(128)
    self:text(bb, "HOY", tx, y + self:px(44), 13, { weight = "SemiBold", gray = t.soft })
    self:text(bb, st and tostring(st.today) or "—", tx, y + self:px(75), 34, { weight = "Bold" })
    self:text(bb, "de " .. M.goal() .. " min", tx, y + self:px(106), 13, { gray = t.soft })

    local rx = x2 + self:px(18)
    self:text(bb, "RACHA", rx, y + self:px(27), 13, { weight = "SemiBold", gray = t.soft })
    local days = st and (st.streak .. (st.streak == 1 and " día" or " días")) or "—"
    self:text(bb, days, rx, y + self:px(70), 34, { weight = "Bold" })
    for i = 1, 7 do
        local dx, dy = rx + self:px((i - 1) * 30 + 11), y + self:px(121)
        C.disc(bb, dx, dy, self:px(11), t.ink)
        if not (st and st.week[i]) then C.disc(bb, dx, dy, self:px(11) - max(2, self:px(1.5)), t.card) end
    end
end

-- Texto sin contorno ni sombra, como en iOS: un solo color para toda la fila,
-- blanco salvo que el fondo de detrás sea muy claro.
function Home:labelGray(bb)
    if self.wall == "ninguno" then return self:theme().ink end
    local sum, n = 0, 0
    for y = self:px(542), self:px(562), 4 do
        for x = self:x(32), self:x(600), 8 do
            sum, n = sum + bb:getPixel(x, y):getColor8().a, n + 1
        end
    end
    return sum / n < 170 and 0xFF or 0x00
end

function Home:label(bb, str, cx, cy, gray)
    self:text(bb, str, cx, cy, 13, { weight = "Medium", align = "center", gray = gray, max = 108 })
end

function Home:paintApps(bb)
    local apps = {
        { "colecciones", "Colecciones", "collections" }, { "actividad", "Actividad", "activity" },
        { "vocabulario", "Vocabulario", "vocabulary" }, { "noticias", "Noticias", "news" },
        { "diccionario", "Diccionario", "dictionary" },
    }
    local col = 568 / 5
    local y = self:px(480)
    local gray = self:labelGray(bb)
    for i, app in ipairs(apps) do
        local cx = self:x(32 + col * (i - 0.5))
        if self.big then
            -- Como en iOS: sin nombre, el icono crece y ocupa ese espacio.
            self:icon(bb, app[1], cx - self:px(33), y + self:px(7), 66)
        else
            self:icon(bb, app[1], cx - self:px(28), y)
            self:label(bb, app[2], cx, y + self:px(72), gray)
        end
        self:hit(self.hits, cx - self:px(col / 2), y, self:px(col), self:px(84), function() self:go(app[3]) end)
    end
end

function Home:paintDock(bb, no_search)
    local t = self:theme()
    -- Buscar
    local label = "Buscar"
    local tw = self:textWidth(label, 13, "SemiBold")
    local pw, ph = tw + self:px(16 + 14 + 6 + 16), self:px(32)
    local px, py = floor((self.W - pw) / 2), self:fromBottom(146)
    if not no_search then
    C.rrect(bb, px, py, pw, ph, ph / 2, { fill = t.pill, line = t.pill_edge, bw = max(2, self:px(1.5)) })
    local lx, ly, d = px + self:px(16), py + self:px(9), self:px(14)
    local k = d / 24
    C.arc(bb, lx + 11 * k, ly + 11 * k, 7 * k, 3 * k, 0, 360, t.ink)
    C.stroke(bb, { { lx + 16 * k, ly + 16 * k }, { lx + 20 * k, ly + 20 * k } }, 3 * k, t.ink)
    self:text(bb, label, px + self:px(36), py + floor(ph / 2), 13, { weight = "SemiBold" })
    self:hit(self.hits, px - self:px(20), py - self:px(6), pw + self:px(40), ph + self:px(10),
        function() self:go("search") end)
    end

    -- Dock de vidrio
    local dw, dh = self:px(296), self:px(80)
    local dx, dy = floor((self.W - dw) / 2), self:fromBottom(100)
    self:glass(bb, dx, dy, dw, dh, self:px(28))
    for i, app in ipairs({ { "libros", "library" }, { "archivos", "files" }, { "manga", "manga" },
            { "ajustes", "settings" } }) do
        local ix = dx + self:px(12 + (i - 1) * 72)
        self:icon(bb, app[1], ix, dy + self:px(12))
        self:hit(self.hits, ix - self:px(8), dy, self:px(72), dh, function() self:go(app[2]) end)
    end
end

function Home:paintMoreButton(bb)
    local t = self:theme()
    local x, y, d = self:x(24), self:px(18), self:px(44)
    self:glass(bb, x, y, d, d, d / 2, 0.8)
    for i = -1, 1 do C.disc(bb, x + d / 2 + i * self:px(8), y + d / 2, max(2, self:px(2.5)), t.ink) end
    self:hit(self.hits, 0, 0, self:px(100), self:px(66), function() self:setOverlay("menu") end)
end

-- El recolector de Lua deja crecer el montón al doble antes de limpiar, y los
-- búferes de imagen viven fuera de él: tras armar una pantalla se limpia a mano
-- para que la memoria no se acumule mientras el Kindle está quieto en el inicio.
function Home:reclaim()
    pcall(collectgarbage, "setpause", 110)
    collectgarbage()
    collectgarbage()
end

function Home:compose()
    if self.base then self.base:free() end
    for _, b in pairs(self.blur_cache or {}) do b:free() end
    self.blur_cache = nil
    local wall, blurred = self:loadWall()
    self.blurred = blurred
    self.base = Blitbuffer.new(self.W, self.H, Blitbuffer.TYPE_BB8)
    self.base:blitFrom(wall, 0, 0, 0, 0, self.W, self.H)
    self.hits = {}
    if (self.page or 0) > require("ink/inicio_widgets").count() then
        self:paintLibrary(self.base)
    elseif (self.page or 0) > 0 then
        self:paintWidgets(self.base)
        self:paintDock(self.base, true)
    else
    self:paintBook(self.base)
    self:hit(self.hits, self:x(24), self:px(90), self:px(584), self:px(196), function() self:go("book") end)
    self:paintStats(self.base)
    self:hit(self.hits, self:x(24), self:px(304), self:px(584), self:px(150), function() self:go("activity") end)
    self:paintApps(self.base)
    self:paintDock(self.base)
    self:paintMoreButton(self.base)
    end
    -- Lo que hay bajo la hora, para volver a pintarla sin rehacer la pantalla.
    local cw, ch = self:px(170), self:px(54)
    self.clock_x, self.clock_y = self:x(632 - 24) - cw + self:px(4), self:px(14)
    if self.clock_back then self.clock_back:free() end
    self.clock_back = Blitbuffer.new(cw, ch, Blitbuffer.TYPE_BB8)
    self.clock_back:blitFrom(self.base, 0, 0, self.clock_x, self.clock_y, cw, ch)
    self:drawClock(self.base)
    self:composeOverlay()
end

---------------------------------------------------------------- Hora, Wi-Fi y batería

-- Batería leída directo del sistema (sysfs): preguntarle al servicio de energía
-- del Kindle puede quedarse esperando varios segundos, sobre todo cargando.
local power_dir
local function sysfs(name)
    if power_dir == nil then
        power_dir = false
        pcall(function()
            local lfs = require("libs/libkoreader-lfs")
            for entry in lfs.dir("/sys/class/power_supply") do
                if entry ~= "." and entry ~= ".." then
                    local f = io.open("/sys/class/power_supply/" .. entry .. "/capacity", "r")
                    if f then
                        f:close()
                        power_dir = "/sys/class/power_supply/" .. entry .. "/"
                        break
                    end
                end
            end
        end)
    end
    if not power_dir then return nil end
    local f = io.open(power_dir .. name, "r")
    if not f then return nil end
    local v = f:read("*l")
    f:close()
    return v
end
M.sysfs = sysfs

local function status()
    local pct, wifi = nil, false
    pcall(function()
        pct = tonumber(sysfs("capacity"))
        if not pct and Device:hasBattery() then pct = Device:getPowerDevice():getCapacity() end
    end)
    pcall(function() wifi = require("ui/network/manager"):isWifiOn() and true or false end)
    return pct, wifi
end

function Home:drawClock(bb)
    if self.editing then return end
    self.beats = (self.beats or 0) + 1
    if self.beats % 5 == 0 then collectgarbage() end
    local t = self:theme()
    bb:blitFrom(self.clock_back, self.clock_x, self.clock_y + self:px(self.clock_dy or 0), 0, 0, self.clock_back:getWidth(), self.clock_back:getHeight())
    local pct, wifi = status()
    -- Anillo de 46 x 36: lienzo de 41 x 32 unidades.
    local d = self:px(46)
    local k = d / 41
    local ok, txt = pcall(function()
        return require("datetime").secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    end)
    txt = ok and txt or os.date("%H:%M")
    local dy = self.clock_dy or 0  -- algunas barras son más altas
    local x, y = self:x(632 - 24) - d, self:px(24 + dy)
    local cx, cy = x + 20.333 * k, y + 20.335 * k
    -- Como en iOS, sin fondo propio: negro o blanco según lo que haya detrás.
    local ink, track = t.ink, t.gauge
    if self.wall ~= "ninguno" then
        local sum, n = 0, 0
        for j = 0, self.clock_back:getHeight() - 1, 4 do
            for i = 0, self.clock_back:getWidth() - 1, 4 do
                sum, n = sum + self.clock_back:getPixel(i, j):getColor8().a, n + 1
            end
        end
        if sum / n < 128 then ink, track = 0xFF, 0x77 else ink, track = 0x00, 0x77 end
        if sum / n > 190 then track = 0x99 end
    end
    local charging = false
    pcall(function()
        local st = sysfs("status")
        if st then
            charging = (st == "Charging" or st == "Full") and true or false
        else
            charging = Device:hasBattery() and Device:getPowerDevice():isCharging() and true or false
        end
    end)
    if charging then
        -- Cargando: el anillo se abre arriba y ahí va el rayo.
        local gap = 19
        local cut = 240 * max(0, min(100, pct or 0)) / 100
        local function seg(a, b, color)
            if b > a then C.arc(bb, cx, cy, 18.833 * k, 3 * k, 150 + a, b - a, color) end
        end
        seg(0, 120 - gap, track); seg(120 + gap, 240, track)
        if pct then
            seg(0, math.min(cut, 120 - gap), ink)
            seg(120 + gap, math.max(cut, 120 + gap), ink)
        end
        local bw, bh = floor(8 * k + 0.5), floor(13 * k + 0.5)
        local bx, by = floor(cx - bw / 2 + 0.5), floor(cy - 18.833 * k - bh / 2 + 0.5)
        for _, q in ipairs(Shapes.bolt(bw, bh)) do
            local cov = (255 - q.gray) / 255
            for py = by + q.y, by + q.y + q.h - 1 do
                for px = bx + q.x, bx + q.x + q.w - 1 do
                    if px >= 0 and py >= 0 and px < bb:getWidth() and py < bb:getHeight() then
                        local v = bb:getPixel(px, py):getColor8().a
                        bb:setPixel(px, py, Color8(floor(v + (ink - v) * cov + 0.5)))
                    end
                end
            end
        end
    else
        C.arc(bb, cx, cy, 18.833 * k, 3 * k, 150, 240, track)
        if pct then C.arc(bb, cx, cy, 18.833 * k, 3 * k, 150, 240 * max(0, min(100, pct)) / 100, ink) end
    end
    local gw, gh = floor(18 * k + 0.5), floor((wifi and 13.333 or 14) * k + 0.5)
    pcall(Glass.stamp, bb, Blitbuffer, floor(cx - gw / 2), floor(y + 13.667 * k), gw, gh, ink, function(tmp)
        local icon = ImageWidget:new{ file = self.plugin_dir .. "iconos/estado/" .. (wifi and "ios_wifi.svg" or "ios_wifi_off.svg"),
            width = gw, height = gh, alpha = true, original_in_nightmode = false }
        icon:paintTo(tmp, 0, 0)
        icon:free()
    end)
    self:text(bb, txt, x - self:px(8), self:px(42 + dy), 17, { weight = "Bold", align = "right", gray = ink })
end

function Home:paintClock()
    local ok, err = pcall(function()
        self:drawClock(self.base)
        if self.overlay then return end  -- se verá al cerrar la ventana
        local region = Geom:new{ x = self.clock_x, y = self.clock_y,
            w = self.clock_back:getWidth(), h = self.clock_back:getHeight() }
        UIManager:setDirty(self, function() return "ui", region end)
    end)
    if not ok then logger.warn("ink inicio: reloj", err) end
end

---------------------------------------------------------------- Menú y aviso

-- Vidrio de una ventana: desenfoca solo la zona que tapa, no toda la pantalla.
-- Hojas y menús sobre el inicio. Con "Transparencia reducida" (lo normal) es un
-- relleno liso con borde: no desenfoca nada y casi no gasta memoria. Con Liquid
-- Glass se desenfoca lo que hay detrás, que en el Kindle tarda y usa más memoria.
function Home:glassOverContent(bb, x, y, w, h, r, alpha)
    if not G_reader_settings:isTrue("ink_liquid_glass") then
        C.rrect(bb, x, y, w, h, r, { fill = self.dark and 0x2E or 0xEF,
            line = self.dark and 0x66 or 0xB8, bw = max(2, floor(self:px(1.5))) })
        return
    end
    -- Se calcula una sola vez por pantalla armada (compose lo descarta al cambiar
    -- fondo, widgets o página): el desenfoque ya mezclado con el tinte del cristal.
    -- Después se copia entero (en C); solo el borde redondeado se dibuja a mano.
    local t = self:theme()
    -- Más transparente que el relleno liso, para que de verdad se vea el fondo
    -- desenfocado a través de la hoja.
    local a = math.min(0.6, (alpha or t.glass_a or 0.85) * 0.65)
    self.blur_cache = self.blur_cache or {}
    local key = x .. "," .. y .. "," .. w .. "," .. h .. "," .. a .. (self.dark and "o" or "c")
    local soft = self.blur_cache[key]
    if not soft then
        local part = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
        part:blitFrom(self.base, 0, 0, x, y, w, h)
        soft = Blitbuffer.new(w, h, Blitbuffer.TYPE_BB8)
        Glass.backdrop(soft, part, w, h, Color8, 1 - a, t.glass * a)
        part:free()
        self.blur_cache[key] = soft
    end
    local bw = max(2, floor(self:px(1.5)))
    C.rrect(bb, x, y, w, h, r, { fill = t.glass, line = t.edge, bw = bw })
    local b = bw + 1
    bb:blitFrom(soft, x + r, y + b, r, b, w - 2 * r, h - 2 * b)
    bb:blitFrom(soft, x + b, y + r, b, r, w - 2 * b, h - 2 * r)
end

function Home:menuRows()
    local rows = { { header = "Fondo de pantalla" } }
    for _, w in ipairs(M.WALLS) do
        rows[#rows + 1] = { text = w[2], check = self.wall == w[1], fn = function()
            self.wall = w[1]
            G_reader_settings:saveSetting("sios_home_wall", w[1])
            self.overlay = nil
            self:applyChanges()
        end }
    end
    rows[#rows + 1] = { separator = true }
    rows[#rows + 1] = { text = "Modo obscuro", check = self.dark, fn = function()
        self.dark = not self.dark
        G_reader_settings:saveSetting("sios_home_dark", self.dark)
        self.overlay = nil
        self:applyChanges()
    end }
    rows[#rows + 1] = { separator = true }
    rows[#rows + 1] = { text = "Personalizar", fn = function() self:setOverlay("personalize") end }
    return rows
end

function Home:paintMenu(bb)
    local t = self:theme()
    local rows = self:menuRows()
    local total = 16
    for _, r in ipairs(rows) do total = total + (r.separator and 13 or r.header and 30 or 44) end
    local x, y, w, h = self:x(24), self:px(70), self:px(290), self:px(total)
    self:glassOverContent(bb, x, y, w, h, self:px(32), 0.80)
    self.menu_box = { x = x, y = y, w = w, h = h }
    local ry = y + self:px(8)
    for _, r in ipairs(rows) do
        if r.separator then
            bb:paintRect(x + self:px(24), ry + self:px(6), w - self:px(48), max(1, self:px(1)), Color8(t.edge))
            ry = ry + self:px(13)
        elseif r.header then
            self:text(bb, r.header, x + self:px(48), ry + self:px(16), 13, { weight = "SemiBold", gray = t.soft })
            ry = ry + self:px(30)
        else
            local mid = ry + self:px(22)
            if r.check then
                C.stroke(bb, { { x + self:px(22), mid }, { x + self:px(27), mid + self:px(5) },
                    { x + self:px(36), mid - self:px(6) } }, self:px(2.6), t.ink)
            end
            self:text(bb, r.text, x + self:px(48), mid, 17, { weight = "Medium", max = 226 })
            self:hit(self.over_hits, x, ry, w, self:px(44), r.fn)
            ry = ry + self:px(44)
        end
    end
end

-- Hoja "Personalizar" de iOS: a la derecha, los cuadrados chico y grande; el
-- relleno es el elegido. Se queda abierta para ver el cambio detrás.
function Home:paintPersonalize(bb)
    local t = self:theme()
    local x, w, h = self:x(12), self:px(608), self:px(80)
    local y = self.H - h - self:px(12)
    self:glassOverContent(bb, x, y, w, h, self:px(38), 0.84)
    self.menu_box = { x = x, y = y, w = w, h = h }
    C.rrect(bb, x + floor(w / 2) - self:px(20), y + self:px(8), self:px(40), self:px(5), self:px(2.5), { fill = t.soft })
    local mid = y + self:px(46)
    self:text(bb, "Personalizar", x + floor(w / 2), mid, 20, { weight = "SemiBold", align = "center" })
    local function square(sx, side, filled, big)
        local d, r = self:px(side), self:px(side * 0.3)
        C.rrect(bb, sx, mid + self:px(13) - d, d, d, r,
            filled and { fill = t.ink } or { fill = t.glass, line = t.ink, bw = max(2, self:px(2)) })
        self:hit(self.over_hits, sx - self:px(5), y, d + self:px(10), h, function() self:setBigIcons(big) end)
    end
    square(x + w - self:px(80), 16, not self.big, false)
    square(x + w - self:px(54), 26, self.big, true)
end

function Home:setBigIcons(big)
    if self.big == big then return end
    self.big = big
    G_reader_settings:saveSetting("sios_home_big_icons", big)
    self:applyChanges()
end

function Home:composeOverlay()
    if self.over then self.over:free() self.over = nil end
    self.over_hits, self.menu_box = {}, nil
    if not self.overlay then return end
    local over = Blitbuffer.new(self.W, self.H, Blitbuffer.TYPE_BB8)
    over:blitFrom(self.base, 0, 0, 0, 0, self.W, self.H)
    local painters = { menu = self.paintMenu, personalize = self.paintPersonalize, gallery = self.paintGallery,
        folder = self.paintFolder, editmenu = self.paintEditMenu, pages = self.paintPages,
        confirmpage = self.paintConfirmPage, wallpaper = self.paintWallpaper }
    local ok, err = pcall(painters[self.overlay], self, over)
    if ok then
        self.over = over
    else
        logger.warn("ink inicio: ventana", err)
        over:free()
        self.overlay, self.over_hits = nil, {}
    end
end

function Home:setOverlay(name)
    self.overlay = name
    self:composeOverlay()
    self:reclaim()
    UIManager:setDirty(self, "ui")
end

-- Pantalla de carga con el logo mientras se arman por adelantado todas las
-- páginas, la biblioteca de apps, las portadas y el centro de control. Se hace
-- sola tras instalar o actualizar iNK y se puede repetir desde Ajustes.
function Home:preheat()
    local done
    pcall(function() done = require("ink/dialogos").working("Preparando iNK…", true, true) end)
    pcall(function() require("ink/registro").event("precarga: inicio") end)
    local keep = require("ink/movimiento").on
    pcall(function() require("ink/movimiento").on = false end)
    local start = self.page or 0
    for n = 0, require("ink/inicio_widgets").count() + 1 do pcall(self.setPage, self, n) end
    pcall(self.setPage, self, start)
    pcall(function() require("ink/movimiento").on = keep end)
    pcall(function() require("ink/control").prewarm(self.ui) end)
    self:reclaim()
    pcall(function() require("ink/registro").event("precarga: lista") end)
    if done then pcall(done) end
    UIManager:setDirty(self, "full")
end

-- Cambios que tardan (fondo, tamaño o estilo de iconos, widgets, páginas):
-- pantalla con el logo mientras se rehace el inicio.
function Home:applyChanges(refresh)
    local done
    pcall(function() done = require("ink/dialogos").working("Aplicando tus cambios…", true, true) end)
    local ok, err = pcall(self.rebuild, self, refresh)
    if done then pcall(done) end
    if not ok then error(err) end
end

function Home:rebuild(refresh)
    self:clearPages()
    local ok, err = pcall(self.compose, self)
    self:reclaim()
    if not ok then
        logger.warn("ink inicio:", err)
        require("ink/sin_biblioteca").allow = true  -- sin inicio, la biblioteca
        return self:onCloseHome()
    end
    UIManager:setDirty(self, refresh or "full")
end

-- Al cambiar el modo oscuro hay que rehacer la pantalla: portadas e iconos se
-- pintan distinto. Se espera a que KOReader haga el cambio.
function Home:onToggleNightMode()
    UIManager:nextTick(function() if not self.closed then self:rebuild() end end)
end
Home.onSetNightMode = Home.onToggleNightMode

function Home:paintTo(bb, x, y)
    local src = self.over or self.base
    if src then bb:blitFrom(src, x, y, 0, 0, self.W, self.H) end
end

---------------------------------------------------------------- Gestos

local function inside(r, pos)
    return pos.x >= r.x and pos.x < r.x + r.w and pos.y >= r.y and pos.y < r.y + r.h
end

function Home:onTapHome(_, ges)
    local ok, err = pcall(function()
        local list = self.overlay and self.over_hits or self.hits
        for _, r in ipairs(list) do
            if inside(r, ges.pos) then return r.fn() end
        end
        if self.overlay and not (self.menu_box and inside(self.menu_box, ges.pos)) then
            self:setOverlay(nil)
        elseif not self.overlay and ges.pos.y < self:px(66) then
            self:openTop(ges.pos.x)
        end
    end)
    if not ok then logger.warn("ink inicio: toque", err) end
    return true
end

function Home:onHoldHome()
    if self.overlay or (self.page or 0) > require("ink/inicio_widgets").count() then return true end
    -- Como en iOS: mantener presionado edita las páginas de widgets.
    if (self.page or 0) == 0 then self.page = 1 end
    self:setEditing(true)
    return true
end

-- El inicio tapa las zonas táctiles de KOReader: las de arriba se atienden aquí.
-- A la derecha, el centro de control; en el resto, el menú de KOReader.
function Home:openTop(x)
    local Files = require("apps/filemanager/filemanager")
    local fm = Files.instance
    if not (fm and fm.menu) then return end
    local control = package.loaded["ink/control"]
    if control and control.active and x > self.W * 2 / 3 and control.show(fm.menu) then return end
    fm.menu:onShowMenu()
end

-- Al girar la pantalla se vuelve a armar con las medidas nuevas.
function Home:onSetDimensions()
    UIManager:nextTick(function()
        if self.closed or (Screen:getWidth() == self.W and Screen:getHeight() == self.H) then return end
        local dir = self.plugin_dir
        self:onCloseHome()
        M.show(dir)
    end)
end
Home.onSetRotationMode = Home.onSetDimensions

function Home:onSwipeHome(_, ges)
    local dir = ges.direction
    if not self.overlay and dir == "south" and ges.pos.y < floor(self.H / 8) then
        self:openTop(ges.pos.x)
        return true
    end
    if self.overlay == "gallery" and (dir == "west" or dir == "east") then
        self:turnGallery(dir == "west" and 1 or -1)
    elseif self.overlay == "folder" and (dir == "west" or dir == "east") then
        self:turnFolder(dir == "west" and 1 or -1)
    elseif self.overlay == "pages" or self.overlay == "wallpaper" or self.overlay == "confirmpage" then
        return true
    elseif self.overlay then self:setOverlay(nil)
    elseif dir == "west" then self:setPage((self.page or 0) + 1)
    elseif dir == "east" then self:setPage((self.page or 0) - 1)
    elseif dir == "north" then
        -- Como en iOS: desde el borde de abajo se vuelve a la primera página.
        -- Nunca cierra el inicio (dejaba a la vista la biblioteca de KOReader).
        if ges.pos.y > self.H - floor(self.H / 8) then self:setPage(0)
        elseif (self.page or 0) > require("ink/inicio_widgets").count() then self:scrollLibrary(1) end
    elseif dir == "south" and (self.page or 0) > require("ink/inicio_widgets").count() then
        self:scrollLibrary(-1)
    end
    return true
end

function Home:onCloseHome()
    UIManager:close(self, "full")
    return true
end

function Home:onResume()
    self:paintClock()
    self:schedule()
end

function Home:onSuspend()
    UIManager:unschedule(self._tick)
end

function Home:onCloseWidget()
    self.closed = true
    UIManager:unschedule(self._tick)
    -- El fondo desenfocado y la portada quedan en memoria para la próxima vez.
    self:clearPages()
    for _, name in ipairs({ "base", "over", "clock_back" }) do
        if self[name] then self[name]:free() self[name] = nil end
    end
    self.blurred, self.cover = nil, nil
    if M.current == self then M.current = nil end
end

---------------------------------------------------------------- Accesos

local function info(text)
    UIManager:show(require("ui/widget/infomessage"):new{ text = text })
end

local function send(fm, name)
    fm:handleEvent(require("ui/event"):new(name))
end

require("ink/inicio_widgets")(Home)
require("ink/inicio_editar")(Home)
require("ink/biblioteca_apps")(Home)

M.ACTIONS = {
    history = function(fm) send(fm, "ShowHist") end,
    favorites = function(fm) send(fm, "ShowColl") end,
    book = function(fm, self_book)
        if not self_book then return fm:onHome() end
        require("apps/reader/readerui"):showReader(self_book.file)
    end,
    vocabulary = function(fm)
        if not fm.vocabulary_builder then return info("Activa el complemento \"Constructor de vocabulario\".") end
        send(fm, "ShowVocabBuilder")
    end,
    news = function(fm)
        if not fm.news_downloader then return info("Activa el complemento \"Descargador de noticias\".") end
        -- Sin esto el complemento aún no sabe cuál es su carpeta.
        if fm.news_downloader.lazyInitialization then fm.news_downloader:lazyInitialization() end
        fm.news_downloader:openDownloadsFolder()
    end,
    dictionary = function(fm) send(fm, "ShowDictionaryLookup") end,
}

-- Ajustes cambia fondo, modo o iconos: se vuelven a leer al cerrarlo.
function Home:reload()
    if self.closed then return end
    self.wall = setting("sios_home_wall", "pliegues")
    self.dark = setting("sios_home_dark", false)
    self.big = setting("sios_home_big_icons", false)
    self.icons = setting("ink_icon_style", "oscuro")
    self.book = Datos.lastBook()
    self.cover = self.book and M.cachedCover(self.book.file) or nil
    self.overlay = nil
    self:rebuild()
    self:schedule()
end

-- Las apps de iNK se abren encima del inicio y al cerrarlas vuelves a él.
M.APPS = {
    settings = function(dir) return require("ink/ajustes").show(dir) end,
    library = function(dir) return require("ink/libros").show(dir, "biblioteca") end,
    manga = function(dir) return require("ink/libros").show(dir, "mangas") end,
    search = function(dir) return require("ink/libros").show(dir, "buscar") end,
    collections = function(dir) return require("ink/libros").show(dir, "colecciones") end,
    files = function(dir) return require("ink/archivos").show(dir) end,
    activity = function(dir) return require("ink/libros").show(dir, "actividad") end,
    night = function() UIManager:broadcastEvent(require("ui/event"):new("ToggleNightMode")) end,
}

M.WINDOWS = { history = true, favorites = true, vocabulary = true, dictionary = true }

function Home:go(id)
    if M.APPS[id] then
        local ok, res = pcall(M.APPS[id], self.plugin_dir)
        if not ok then
            logger.warn("ink inicio:", id, res)
            info("No se pudo abrir: " .. tostring(res))
        end
        return
    end
    -- Un libro, o una pantalla de KOReader.
    if id == "book" and not self.book then return M.APPS.library(self.plugin_dir) end
    local book = self.book
    -- Las que son una ventana se abren encima: al cerrarlas vuelves a iNK.
    if not M.WINDOWS[id] then self:onCloseHome() end
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            local FileManager = require("apps/filemanager/filemanager")
            local fm = FileManager.instance
            if not fm then error("la biblioteca no está abierta") end
            M.ACTIONS[id](fm, book)
        end)
        if not ok then
            logger.warn("ink inicio:", id, err)
            info("No se pudo abrir: " .. tostring(err))
        end
    end)
end

---------------------------------------------------------------- Entrada

-- Abre el inicio de prueba sobre la biblioteca.
function M.show(plugin_dir, ui)
    if ui and ui.document then
        info("El inicio de prueba se abre desde la biblioteca: cierra el libro primero.")
        return false
    end
    if M.current then return true end
    local ok, res = pcall(function() return Home:new{ plugin_dir = plugin_dir } end)
    if not ok then
        logger.err("ink inicio:", res)
        info("No se pudo abrir el inicio nuevo:\n" .. tostring(res))
        return false
    end
    M.current = res
    UIManager:show(res, "full")
    pcall(function()
        local version = dofile(plugin_dir .. "_meta.lua").version
        if G_reader_settings:readSetting("ink_precarga") ~= version then
            G_reader_settings:saveSetting("ink_precarga", version)
            UIManager:scheduleIn(1, function()
                if M.current == res and not res.closed then res:preheat() end
            end)
        end
    end)
    return true
end

-- Registro de diagnóstico: mide las partes que más pueden tardar.
pcall(function()
    local R = require("ink/registro")
    for _, name in ipairs({ "compose", "rebuild", "setPage", "paintLibrary", "paintFolder", "loadApps", "openApp",
            "setOverlay", "drawClock", "composeOverlay", "glassOverContent", "applyChanges", "preheat" }) do
        R.wrap(Home, name, "inicio." .. name)
    end
    R.wrap(M, "show", "inicio.show", 0)
end)
require("ink/guard").widget(Home, "inicio")
return M
