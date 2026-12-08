-- Centro de control independiente (estilo iOS, escala de grises).
--
-- No es una pestaña del menú de KOReader: es una pantalla propia que se abre
-- deslizando (o tocando) arriba a la derecha, como en iOS. El resto de la
-- franja superior abre el menú de siempre, que ya no muestra el panel.
-- Las acciones son eventos de KOReader. Si algo falla, se abre el menú normal.

local Geo = require("ink/centro_geom")
local Shapes = require("ink/shapes")
local Glass = require("ink/glass")
local logger = require("logger")

local M = {}

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local function round(v) return floor(v + 0.5) end

-- Grises: el vidrio es oscuro, con iconos y texto blancos; encendido = blanco.
local WHITE, BLACK = 0xFF, 0x00
local INK = 0x11        -- iconos y texto sobre el vidrio claro
local DIM = 0x55        -- texto secundario

-- Colores del panel según el tema del sistema (Oscuro / Claro del inicio):
-- oscuro = fondo negro, módulos grises, iconos blancos y lo activo en blanco;
-- claro = módulos blancos, iconos negros y lo activo en negro.
local PALETTES = {
    light = { bg = 0x9C, mod = 0xEE, modhi = 0xFF, modedge = 0x96, btn = 0xFF, btnedge = 0xB8,
        ink = INK, dim = DIM, on = INK, onink = WHITE, track = 0xCC, off = 0xA0 },
    dark = { bg = 0x0A, mod = 0x38, modhi = 0x7A, modedge = 0x55, btn = 0x52, btnedge = 0x6E,
        ink = 0xF4, dim = 0xA8, on = 0xF4, onink = 0x11, track = 0x66, off = 0x78 },
}
local function pal()
    local dark = type(G_reader_settings) == "table" and G_reader_settings.isTrue
        and G_reader_settings:isTrue("sios_home_dark") or false
    return dark and PALETTES.dark or PALETTES.light, dark
end
M.palette = pal
local ZONE = 2 / 3      -- a la derecha de esto se abre el centro de control
M.ZONE = ZONE

-- Reparto de la pantalla. Función pura: devuelve los rectángulos.
-- opts: bright, warm (hay luz / calidez), n (botones del usuario).
-- La disposición es la del Centro de control de iOS 27: rejilla de 4 columnas
-- (conectividad 2x2, reproducción 2x2, dos botones redondos, dos deslizadores
-- altos, tres cápsulas anchas y cuatro botones redondos), "+" y apagado arriba
-- y una columna de estado a la derecha. M.CELL es el lado de una celda
-- respecto al lado corto: unos 12 mm en un Paperwhite de 7".
M.CELL = 0.11

-- Proporciones medidas en una captura del Centro de control de un iPhone
-- (Apple no publica estas medidas). Todas son relativas al lado de una celda.
M.GAP = 0.25        -- entre celdas
M.HEADER = 0.41     -- botones "+" y apagar
M.BELOW = 0.75      -- entre esos botones y la rejilla
M.SIDE = 0.85       -- ancho de la columna de estado
M.ASIDE = 0.47      -- separación entre la rejilla y esa columna

function M.layout(sw, sh, opts)
    local base = min(sw, sh)
    local size, gapf = opts.size or 1, opts.gap or 1
    local margin = round(base * 0.04)
    local cell = round(base * M.CELL * size)
    -- Nunca más grande de lo que cabe.
    local gk = M.GAP * max(1, gapf)
    cell = min(cell, floor((base - 2 * margin) / (4 + 3 * gk + M.ASIDE + M.SIDE)),
        floor((sh - 2 * margin) / (6 + 5 * gk + M.HEADER + M.BELOW)))
    cell = max(16, cell)
    local g = max(2, floor(cell * M.GAP * gapf))
    local header = floor(cell * M.HEADER)
    local gw = 4 * cell + 3 * g
    local side = floor(cell * M.SIDE)
    local aside = floor(cell * M.ASIDE)
    local total = gw + aside + side
    local x0 = opts.mirrored and margin or (sw - margin - total)
    local y = margin
    local L = { cell = cell, gap = g, x = x0, w = gw, total = total, base = base }
    L.add = { x = x0, y = y, w = header, h = header }
    L.power = { x = x0 + gw - header, y = y, w = header, h = header }
    y = y + header + floor(cell * M.BELOW)
    local two = 2 * cell + g
    local function rect(col, row, cols, rows)
        return { x = x0 + col * (cell + g), y = y + row * (cell + g),
                 w = cols * cell + (cols - 1) * g, h = rows * cell + (rows - 1) * g }
    end
    L.platter = rect(0, 0, 2, 2)
    L.book = rect(2, 0, 2, 2)
    L.radius = floor(two * 0.2)
    local pad = round(two * 0.09)
    local d = floor((two - 3 * pad) / 2)
    L.platter_items = {}
    for i = 1, 4 do
        local c, r = (i - 1) % 2, floor((i - 1) / 2)
        L.platter_items[i] = { x = L.platter.x + pad + c * (two - 2 * pad - d), y = L.platter.y + pad + r * (two - 2 * pad - d), w = d, h = d }
    end
    -- Caja de lectura: portada arriba a la izquierda, índice arriba a la
    -- derecha, título y los tres controles abajo.
    local b, bp = L.book, round(two * 0.088)
    local art = floor(two * 0.34)
    local tool = floor(two * 0.26)
    local third = floor((two - 2 * bp) / 3)
    local ctl = floor(two * 0.2)
    L.art = { x = b.x + bp, y = b.y + bp, w = art, h = art }
    L.toc = { x = b.x + two - bp - tool, y = b.y + bp, w = tool, h = tool }
    L.title = { x = b.x + bp, y = b.y + bp + art + floor(bp * 0.4), w = two - 2 * bp,
                h = two - 2 * bp - art - ctl - floor(bp * 0.4) }
    for i, name in ipairs({ "prev", "play", "next" }) do
        L[name] = { x = b.x + bp + (i - 1) * third, y = b.y + two - bp - ctl + floor(bp * 0.3), w = third, h = ctl }
    end
    L.circles = { rect(0, 2, 1, 1), rect(1, 2, 1, 1) }
    if opts.bright then L.bright = rect(2, 2, 1, 2) end
    if opts.warm then L.warm = rect(opts.bright and 3 or 2, 2, 1, 2) end
    L.capsules = { rect(0, 3, 2, 1), rect(0, 4, 2, 1), rect(2, 4, 2, 1) }
    L.bottom_row = { rect(0, 5, 1, 1), rect(1, 5, 1, 1), rect(2, 5, 1, 1), rect(3, 5, 1, 1) }
    L.status = { x = x0 + gw + aside, y = L.platter.y, w = side, h = 4 * cell + 3 * g }
    L.bottom = y + 6 * cell + 5 * g
    return L
end

function M.inside(r, x, y)
    return r and x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

local GROUPS = { { "platter", "platter_items" }, { "circles", "circles" }, { "capsules", "capsules" }, { "bottom", "bottom_row" } }

-- ¿Qué hay en (x, y)? "item" devuelve además el grupo y el número.
function M.hit(L, x, y)
    for _, grp in ipairs(GROUPS) do
        for i, r in ipairs(L[grp[2]]) do
            if M.inside(r, x, y) then return "item", grp[1], i end
        end
    end
    for _, name in ipairs({ "add", "power", "toc", "prev", "play", "next", "book", "bright", "warm", "platter", "status" }) do
        if M.inside(L[name], x, y) then return name end
    end
    return nil
end

-- Qué va en cada hueco. Todo son funciones de KOReader.
function M.plan()
    return {
        platter = { "wifi_toggle", "cc_usb", "cc_home", "cc_history" },
        circles = { "cc_marks", "cc_night" },
        capsules = { "cc_refresh", "cc_search", "cc_restart" },
        bottom = { "cc_rotate", "cc_ssh", "cc_stats", "cc_dict" },
    }
end

-- ¿El gesto que abre el menú empezó en la zona del centro de control?
function M.inZone(ges, screen_w, mirrored)
    local x = ges and ges.pos and ges.pos.x
    if not x then return false end
    if mirrored then return x < screen_w * (1 - ZONE) end
    return x > screen_w * ZONE
end

-- Funciones propias del panel: nombre, icono y evento de KOReader.
-- stay: el panel sigue abierto. broadcast: va a todos los widgets.
M.ACTIONS = {
    wifi_toggle = { label = "Wi-Fi", file = "ios_wifi_off.png", on_file = "ios_wifi_on.png", event = "ToggleWifi", stay = true },
    cc_usb     = { label = "USB", file = "cc_usb.svg", usb = true },
    cc_marks   = { label = "Favoritos", file = "cc_marks.svg", event = "ShowColl", reader = "ShowBookmark" },
    cc_night   = { label = "Modo noche", file = "ios_luna.png", event = "ToggleNightMode", stay = true },
    cc_refresh = { label = "Actualizar", file = "cc_refresh.svg", event = "FullRefresh" },
    cc_search  = { label = "Buscar", file = "ios_buscar.svg", event = "ShowFileSearch", reader = "ShowFulltextSearchInput" },
    cc_ssh     = { label = "SSH", file = "cc_ssh.svg", ssh = true },
    cc_restart = { label = "Reiniciar", file = "cc_restart.svg", restart = true },
    cc_home    = { label = "Inicio", file = "cc_home.svg", event = "Home" },
    cc_history = { label = "Historial", file = "cc_history.svg", event = "ShowHist" },
    cc_rotate  = { label = "Girar", file = "cc_rotate.svg", event = "SwapRotation" },
    cc_stats   = { label = "Estadísticas", file = "cc_stats.svg", event = "ShowReaderProgress" },
    cc_dict    = { label = "Diccionario", file = "cc_dict.svg", event = "ShowDictionaryLookup" },
}

function M.install(c, expect)
    local TouchMenu = c.require("ui/widget/touchmenu")
    local FMMenu = c.require("apps/filemanager/filemanagermenu")
    local RDMenu = c.require("apps/reader/modules/readermenu")
    expect(TouchMenu, "init", "function", "TouchMenu")
    for _, cls in ipairs({ FMMenu, RDMenu }) do
        expect(cls, "onSwipeShowMenu", "function", "menú")
        expect(cls, "onTapShowMenu", "function", "menú")
    end

    local Device = c.require("device")
    local Screen = c.Screen
    local Color8 = c.Blitbuffer.Color8
    local UIManager = c.require("ui/uimanager")
    local InputContainer = c.require("ui/widget/container/inputcontainer")
    local GestureRange = c.require("ui/gesturerange")
    local Geom = c.require("ui/geometry")
    local Font = c.require("ui/font")
    local TextWidget = c.require("ui/widget/textwidget")
    local IconWidget = c.require("ui/widget/iconwidget")

    local function try(name)
        local ok, m = pcall(c.require, name)
        if ok then return m end
    end

    local PXSCALE = (Screen:scaleBySize(100) or 100) / 100
    local function face(px)
        return Font:getFace("cfont", max(7, floor(px / PXSCALE + 0.5)))
    end

    local cache = {}
    local BlitBuffer = c.Blitbuffer
    local function unit() return max(1, round(min(Screen:getWidth(), Screen:getHeight()) / 600)) end
    -- Vidrio de los módulos y de los botones que van sobre ellos.
    -- Módulos: vidrio ahumado, legible sobre una página blanca o sobre algo
    -- oscuro, con un destello suave en dos esquinas. Botones (`plain`): un
    -- relleno más claro, sin borde.
    local Lienzo = require("ink/lienzo").new(BlitBuffer)
    local function glass(bb, r, radius, alpha, plain)
        local bw = max(2, unit() * 2 - 1)
        local P = pal()
        if plain then
            -- botones sobre un módulo: más claros, con el mismo borde finísimo
            Lienzo.panel(bb, r.x, r.y, r.w, r.h, radius, { top = P.btn, bot = P.btn, hi = P.btn, side = P.btnedge, low = P.btnedge, bw = bw })
        else
            Lienzo.panel(bb, r.x, r.y, r.w, r.h, radius, { top = P.mod, bot = P.mod, hi = P.modhi, side = P.modedge, low = P.modedge, bw = bw })
        end
    end

    -- Icono centrado, en el gris que se pida (los originales son negros).
    local function icon(bb, spec, cx, cy, size, gray, height)
        height = height or size
        local x, y = cx - floor(size / 2), cy - floor(height / 2)
        local key = "cc:" .. tostring(spec.file or spec.name or ("g" .. tostring(spec.glyph)))
        Glass.stampCached(bb, BlitBuffer, x, y, size, height, gray or pal().ink, key, function(tmp)
            local drawn = false
            if spec.file or spec.name then
                drawn = pcall(function()
                    local w = IconWidget:new{ file = spec.file, icon = spec.name, width = size, height = height, alpha = true }
                    w:paintTo(tmp, 0, 0)
                    if w.free then w:free() end
                end)
            end
            if not drawn then
                local font
                local t = TextWidget:new{ text = spec.glyph or "•", face = font or face(size * 0.8), fgcolor = Color8(BLACK) }
                local s = t:getSize()
                t:paintTo(tmp, floor((size - s.w) / 2), floor((size - s.h) / 2))
                if t.free then t:free() end
            end
        end)
    end

    local function label(bb, str, x, y, size, opts)
        opts = opts or {}
        local t = TextWidget:new{ text = str, face = face(size), bold = opts.bold,
            fgcolor = Color8(opts.gray or pal().ink), max_width = opts.max_width }
        local s = t:getSize()
        local tx = x
        if opts.center then tx = x - floor(s.w / 2) elseif opts.right then tx = x - s.w end
        t:paintTo(bb, tx, y)
        if t.free then t:free() end
        return s
    end

    -- Parte el texto en un máximo de `n` líneas de ancho `width`.
    local function lines(str, size, width, n)
        local out, line = {}, ""
        for word in str:gmatch("%S+") do
            local try_line = line == "" and word or (line .. " " .. word)
            local t = TextWidget:new{ text = try_line, face = face(size), bold = true }
            local wide = t:getSize().w > width
            if t.free then t:free() end
            if wide and line ~= "" then
                out[#out + 1], line = line, word
                if #out == n then out[n] = out[n] .. "…" return out end
            else
                line = try_line
            end
        end
        out[#out + 1] = line
        return out
    end

    local function wifiOn()
        local N = try("ui/network/manager")
        if not N then return false end
        local ok, on = pcall(N.isWifiOn, N)
        return ok and on and true or false
    end

    local function isOn(id)
        if id == "wifi_toggle" then return wifiOn() end
        if id == "cc_ssh" then
            -- El mismo archivo que mira el plugin SSH de KOReader.
            local pid = io.open("/tmp/dropbear_koreader.pid", "r")
            if pid then pid:close() return true end
            return false
        end
        if id == "cc_night" then
            return type(G_reader_settings) == "table" and G_reader_settings:isTrue("night_mode") or false
        end
        return false
    end

    local function own(file) return { file = (c.status_icon_dir or "") .. file } end
    local function label_of(id) return M.ACTIONS[id].label end
    local function spec_of(id)
        local act = M.ACTIONS[id]
        return own(act.on_file and isOn(id) and act.on_file or act.file)
    end

    -- Datos del libro abierto, o del último leído.
    local function bookInfo(ui)
        local info = {}
        local doc = ui and ui.document
        if doc then
            local props = ui.doc_props or {}
            info.title = props.display_title or props.title
            info.author = props.authors
            info.file = doc.file
            local okp, page = pcall(function() return ui:getCurrentPage() end)
            local okn, total = pcall(function() return doc:getPageCount() end)
            if okp and okn and type(page) == "number" and type(total) == "number" and total > 0 then
                info.pct = page / total
            end
            info.open = true
        else
            local file = type(G_reader_settings) == "table" and G_reader_settings.readSetting
                and G_reader_settings:readSetting("lastfile")
            if not file then return nil end
            info.file = file
            local DocSettings = try("docsettings")
            if DocSettings then
                pcall(function()
                    local ds = DocSettings:open(file)
                    local props = ds:readSetting("doc_props") or {}
                    info.title, info.author = props.title, props.authors
                    info.pct = ds:readSetting("percent_finished")
                end)
            end
        end
        info.title = info.title or (info.file or ""):match("([^/]+)%.[^%.]+$") or "Libro"
        return info
    end

    -- Portada del libro, si KOReader la tiene a mano.
    local function coverOf(ui, file, size)
        local ok, bb = pcall(function()
            local src
            if ui and ui.document and ui.bookinfo then
                src = ui.bookinfo:getCoverImage(ui.document)
            else
                local info = require("bookinfomanager"):getBookInfo(file, true)
                src = info and info.has_cover and info.cover_bb
            end
            if not src then return nil end
            local w, h = src:getWidth(), src:getHeight()
            local k = size / math.max(w, h)
            return require("ui/renderimage"):scaleBlitBuffer(src, math.floor(w * k), math.floor(h * k), true)
        end)
        return ok and bb or nil
    end

    local Center = InputContainer:extend{ name = "sios_control_center", covers_fullscreen = true }

    function Center:init()
        local sw, sh = Screen:getWidth(), Screen:getHeight()
        self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
        self.plan = M.plan()
        local powerd = Device:getPowerDevice()
        self.channels = {}
        if Device:hasFrontlight() then
            self.channels.bright = { min = powerd.fl_min, max = powerd.fl_max, png = "ios_brillo.png",
                read = function() return powerd:frontlightIntensity() end,
                write = function(v) powerd:setIntensity(v) end }
        end
        if Device:hasNaturalLight() then
            self.channels.warm = { min = powerd.fl_warmth_min, max = powerd.fl_warmth_max, png = "ios_color.png",
                read = function() return powerd:toNativeWarmth(powerd:frontlightWarmth()) end,
                write = function(v) powerd:setWarmth(powerd:fromNativeWarmth(v)) end }
        end
        for _, ch in pairs(self.channels) do ch.value = ch.read() end
        self.book = bookInfo(self.ui)
        self.base = nil
        local qs = c.theme.qs or {}     -- "Tamaño de botones" y "Espacio" de Medidas finas
        local BD = try("ui/bidi")
        self.L = M.layout(sw, sh, { bright = self.channels.bright, warm = self.channels.warm,
            size = qs.size, gap = qs.gap, mirrored = BD and BD.mirroredUILayout and BD.mirroredUILayout() })
        self.cover = self.book and coverOf(self.ui, self.book.file, self.L.art.w) or nil
        local range = function() return self.dimen end
        self.ges_events = {}
        for name, ges in pairs({ Tap = "tap", Pan = "pan", PanRelease = "pan_release", Swipe = "swipe", Hold = "hold" }) do
            self.ges_events[name .. "Center"] = { GestureRange:new{ ges = ges, range = range } }
        end
        if Device:hasKeys() then self.key_events = { Close = { { Device.input and Device.input.group.Back or "Back" } } } end
    end

    -- Símbolo de apagado dibujado (la fuente de la interfaz puede no traerlo).
    local function powerSymbol(bb, x, y, d)
        local key = "power:" .. d
        if not cache[key] then
            local mid, R, t = d / 2, d * 0.40, max(2, d * 0.10)
            cache[key] = Shapes.raster(d, d, function(px, py)
                local dx, dy = px - mid, py - mid
                local ring = max(0, min(1, t / 2 - math.abs(sqrt(dx * dx + dy * dy) - R) + 0.5))
                if dy < 0 and math.abs(dx) < -dy * 0.75 then ring = 0 end   -- abertura arriba
                local bar = 0
                if py > d * 0.04 and py < mid then bar = max(0, min(1, t / 2 - math.abs(dx) + 0.5)) end
                if max(ring, bar) >= 0.5 then return BLACK end
            end)
        end
        Glass.stampCached(bb, BlitBuffer, x, y, d, d, pal().ink, "ccpower", function(tmp)
            for _, q in ipairs(cache[key]) do tmp:paintRect(q.x, q.y, q.w, q.h, Color8(BLACK)) end
        end)
    end

    -- Capa fija: fondo y todo el vidrio que no cambia. Se calcula
    -- una vez, así arrastrar un deslizador no la rehace.
    -- Sin Liquid Glass (lo normal) la capa de vidrio es siempre la misma para un
    -- mismo diseño: se arma una vez y cada apertura solo la copia.
    local flat = {}
    function M.releaseCache()
        if flat.bb and flat.bb.free then flat.bb:free() end
        flat = {}
    end
    function Center:buildBase()
        local w, h, L = self.dimen.w, self.dimen.h, self.L
        local liquid = false
        local key
        if not liquid then
            local parts = { w, h }
            for _, g in ipairs({ "platter", "circles", "capsules", "bottom" }) do
                parts[#parts + 1] = table.concat(self.plan[g] or {}, ",")
            end
            parts[#parts + 1] = (L.bright and "b" or "") .. (L.warm and "w" or "") .. (select(2, pal()) and "d" or "l")
            key = table.concat(parts, "|")
            if flat.key == key and flat.bb then return flat.bb:copy() end
        end
        local base = BlitBuffer.new(w, h, BlitBuffer.TYPE_BB8)
        base:fill(Color8(pal().bg))
        for _, name in ipairs({ "add", "power" }) do glass(base, L[name], L[name].w / 2) end
        glass(base, L.platter, L.radius)
        glass(base, L.book, L.radius)
        for _, name in ipairs({ "bright", "warm" }) do
            if L[name] then glass(base, L[name], L[name].w / 2) end
        end
        for _, list in ipairs({ L.circles, L.capsules, L.bottom_row }) do
            for _, r in ipairs(list) do glass(base, r, r.h / 2) end
        end
        if key then
            if flat.bb and flat.bb.free then flat.bb:free() end
            flat.key, flat.bb = key, base:copy()
        end
        return base
    end

    function Center:paintSlider(bb, r, ch)
        local fill = Geo.fillHeight(ch.value, ch.min, ch.max, r.h)
        local d = round(r.w * 0.42)
        local cx, cy = r.x + floor(r.w / 2), r.y + r.h - round(r.w * 0.5)
        if fill > 0 then
            local key = "slider:" .. r.w .. "x" .. r.h
            if not cache[key] then cache[key] = Shapes.roundRect(r.w, r.h, r.w / 2, WHITE, WHITE, 0, 0x80) end
            local top, inset = r.h - fill, unit()
            for _, q in ipairs(cache[key]) do
                local y0, y1 = max(q.y, top, inset), min(q.y + q.h, r.h - inset)
                local x0, x1 = max(q.x, inset), min(q.x + q.w, r.w - inset)
                -- Los píxeles de suavizado del borde se dejan al vidrio.
                if y1 > y0 and x1 > x0 and q.gray == WHITE then
                    bb:paintRect(r.x + x0, r.y + y0, x1 - x0, y1 - y0, Color8(pal().on))
                end
            end
        end
        -- El icono pasa a negro cuando el relleno lo cubre.
        local covered = r.y + r.h - fill <= cy
        icon(bb, { file = (c.status_icon_dir or "") .. ch.png }, cx, cy, d, covered and pal().onink or pal().ink)
    end

    local function disc(bb, x, y, d)
        local key = "disc:" .. d
        if not cache[key] then
            local mid = d / 2
            cache[key] = Shapes.raster(d, d, function(px, py)
                if sqrt((px - mid) ^ 2 + (py - mid) ^ 2) <= mid - 0.2 then return WHITE end
            end)
        end
        for _, q in ipairs(cache[key]) do bb:paintRect(x + q.x, y + q.y, q.w, q.h, Color8(pal().on)) end
    end

    -- Botón redondo. `inner`: está dentro del módulo de conectividad.
    function Center:paintCircle(bb, id, r, inner)
        local on = isOn(id)
        if on then disc(bb, r.x, r.y, r.w)
        elseif inner then glass(bb, r, r.w / 2, 0.2, true) end
        icon(bb, spec_of(id), r.x + floor(r.w / 2), r.y + floor(r.h / 2), round(r.w * 0.46), on and pal().onink or pal().ink)
    end

    -- Cápsula 2x1: círculo con el icono y el nombre (hasta dos líneas).
    function Center:paintCapsule(bb, id, r)
        local on = isOn(id)
        local pad = round(r.h * 0.2)
        local d = r.h - 2 * pad
        local circle = { x = r.x + pad, y = r.y + pad, w = d, h = d }
        if on then disc(bb, circle.x, circle.y, d) else glass(bb, circle, d / 2, 0.2, true) end
        icon(bb, spec_of(id), circle.x + floor(d / 2), circle.y + floor(d / 2), round(d * 0.5), on and pal().onink or pal().ink)
        local size = r.h * 0.165
        local tx = r.x + pad + d + round(r.h * 0.1)
        local width = r.x + r.w - tx - round(r.h * 0.08)
        local text = lines(label_of(id), size, width, 2)
        local y = r.y + round((r.h - #text * size * 1.3) / 2)
        for _, line in ipairs(text) do
            label(bb, line, tx, y, size, { bold = true, max_width = width })
            y = y + round(size * 1.3)
        end
    end

    -- Caja de lectura, con la forma del módulo de reproducción de iOS.
    function Center:paintBook(bb)
        local L = self.L
        local a, t = L.art, L.title
        local function mid(r) return r.x + floor(r.w / 2), r.y + floor(r.h / 2) end
        local radius = floor(a.w * 0.18)
        if self.cover then
            local cw, ch = self.cover:getWidth(), self.cover:getHeight()
            local px, py = a.x + floor((a.w - cw) / 2), a.y + floor((a.h - ch) / 2)
            bb:blitFrom(self.cover, px, py, 0, 0, cw, ch)
            require("ink/originales").rect(bb, px, py, cw, ch)
        else
            glass(bb, a, radius, 0.22, true)
            local ax, ay = mid(a)
            icon(bb, own("cc_book.svg"), ax, ay, round(a.w * 0.55), pal().dim)
        end
        local reading = self.book and self.book.open
        local tx, ty = mid(L.toc)
        glass(bb, L.toc, L.toc.w / 2, 0.2, true)
        icon(bb, own(reading and "cc_toc.svg" or "cc_history.svg"), tx, ty, round(L.toc.w * 0.55))
        local size = L.book.w * 0.082
        local title = self.book and self.book.title or "Sin lectura"
        local sub
        if self.book then
            local parts = {}
            if self.book.pct then parts[#parts + 1] = floor(self.book.pct * 100 + 0.5) .. " %" end
            if self.book.author then parts[#parts + 1] = (self.book.author:gsub("\n.*", "")) end
            sub = table.concat(parts, " · ")
        end
        local y = t.y
        label(bb, lines(title, size, t.w, 1)[1], t.x, y, size, { bold = true, max_width = t.w })
        if sub and sub ~= "" then
            label(bb, sub, t.x, y + round(size * 1.3), size * 0.9, { gray = pal().dim, max_width = t.w })
        end
        for _, ctl in ipairs({ { "prev", "cc_prev.svg" }, { "play", "cc_play.svg" }, { "next", "cc_next.svg" } }) do
            local r = L[ctl[1]]
            local cx, cy = mid(r)
            local enabled = reading or (ctl[1] == "play" and self.book ~= nil)
            icon(bb, own(ctl[2]), cx, cy, round(r.h * (ctl[1] == "play" and 0.85 or 0.8)), enabled and pal().ink or pal().off)
        end
    end

    -- Mezcla en `bb` el gris `gray` según la cobertura de `rects`, dibujados
    -- en negro sobre blanco (así el borde queda suave sobre cualquier fondo).
    local function blend(bb, x, y, rects, gray)
        for _, q in ipairs(rects) do
            local cov = (255 - q.gray) / 255
            if cov > 0 then
                for py = y + q.y, y + q.y + q.h - 1 do
                    for px = x + q.x, x + q.x + q.w - 1 do
                        if px >= 0 and py >= 0 and px < bb:getWidth() and py < bb:getHeight() then
                            local v = bb:getPixel(px, py):getColor8().a
                            bb:setPixel(px, py, Color8(floor(v + (gray - v) * cov + 0.5)))
                        end
                    end
                end
            end
        end
    end

    -- Columna de estado: el Wi-Fi dentro del anillo de batería (el mismo dibujo
    -- del panel anterior, en blanco), el porcentaje y el nombre de la red.
    function Center:paintStatus(bb, r)
        local size = r.w * 0.2
        local d = round(r.w * 0.8)
        local k = d / 41
        local cx = r.x + floor(r.w / 2)
        local gx, y = cx - round(20.333 * k), r.y
        local on = wifiOn()
        local ok, cap = pcall(function() return Device:getPowerDevice():getCapacity() end)
        cap = ok and type(cap) == "number" and Device:hasBattery() and cap or nil
        if cap then
            local pct = max(0, min(1, cap / 100))
            local charging = false
            pcall(function() charging = Device:getPowerDevice():isCharging() and true or false end)
            local gap = charging and 19 or nil
            blend(bb, gx, y, (Shapes.gauge(d, pct, 0, 0, WHITE, gap)), pal().track)
            if pct > 0 then blend(bb, gx, y, (Shapes.gauge(d, pct, 0, WHITE, WHITE, gap)), pal().ink) end
            if charging then
                local bw, bh = round(8 * k), round(13 * k)
                blend(bb, gx + round(20.333 * k - bw / 2), y + round((20.335 - 18.833) * k - bh / 2), (Shapes.bolt(bw, bh)), pal().ink)
            end
        end
        -- Glifo del diseño: 18 x 13,333 (apagado: 14) sobre el anillo de 41.
        local iw, ih = round(18 * k), round((on and 13.3333 or 14) * k)
        icon(bb, own(on and "ios_wifi.svg" or "ios_wifi_off.svg"), cx, y + round(20.335 * k - 6.668 * k) + floor(ih / 2),
            iw, pal().ink, ih)
        y = y + round(32 * k) + round(r.w * 0.08)
        if cap then
            label(bb, cap .. " %", cx, y, size, { center = true, bold = true })
            y = y + round(size * 1.35)
        end
        local net = on and "Wi-Fi" or "Apagado"
        local N = try("ui/network/manager")
        if on and N and N.getCurrentNetwork then
            local got, cur = pcall(N.getCurrentNetwork, N)
            if got and type(cur) == "table" and cur.ssid then net = cur.ssid end
        end
        label(bb, net, cx, y, size * 0.9, { center = true, max_width = r.w, gray = pal().dim })
    end

    -- Lo que no cambia al arrastrar un deslizador (vidrio, iconos, botones, libro)
    -- se dibuja una vez en `frame` y cada repintado solo lo copia; así mover el
    -- brillo no vuelve a pintar todos los iconos.
    function Center:paintStatic(bb, x, y)
        local L, P = self.L, self.plan
        local a = L.add
        icon(bb, own("cc_plus.svg"), a.x + floor(a.w / 2), a.y + floor(a.h / 2), round(a.w * 0.55))
        local p = L.power
        local pd = round(p.w * 0.5)
        powerSymbol(bb, p.x + floor((p.w - pd) / 2), p.y + floor((p.h - pd) / 2), pd)
        for i, id in ipairs(P.platter) do self:paintCircle(bb, id, L.platter_items[i], true) end
        self:paintBook(bb)
        for i, id in ipairs(P.circles) do self:paintCircle(bb, id, L.circles[i]) end
        for i, id in ipairs(P.capsules) do self:paintCapsule(bb, id, L.capsules[i]) end
        for i, id in ipairs(P.bottom) do self:paintCircle(bb, id, L.bottom_row[i]) end
        self:paintStatus(bb, L.status)
    end

    function Center:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local L = self.L
        if not self.base then self.base = self:buildBase() end
        if not self.frame then
            self.frame = self.base:copy()
            local ok, err = pcall(self.paintStatic, self, self.frame, 0, 0)
            if not ok then
                logger.warn("ink: centro de control:", err)
                self.frame:free() self.frame = nil
                bb:blitFrom(self.base, x, y, 0, 0, self.dimen.w, self.dimen.h)
                return
            end
        end
        bb:blitFrom(self.frame, x, y, 0, 0, self.dimen.w, self.dimen.h)
        if L.bright then self:paintSlider(bb, L.bright, self.channels.bright) end
        if L.warm then self:paintSlider(bb, L.warm, self.channels.warm) end
    end

    function Center:refresh(region)
        if not region and self.frame then self.frame:free() self.frame = nil end
        local d = region and Geom:new{ x = region.x, y = region.y, w = region.w, h = region.h } or self.dimen
        UIManager:setDirty(self, function() return "ui", d end)
    end

    function Center:close()
        UIManager:close(self)
    end

    function Center:onCloseWidget()
        if self.base and self.base.free then self.base:free() end
        self.base = nil
        if self.frame and self.frame.free then self.frame:free() end
        self.frame = nil
        if self.cover and self.cover.free then self.cover:free() end
        self.cover = nil
        UIManager:setDirty(nil, require("ink/movimiento").slide("up") and "ui" or "flashui")
    end

    function Center:setLevel(name, y)
        local ch, r = self.channels[name], self.L[name]
        local v = max(ch.min, min(ch.max, Geo.valueAt(y, r.y, r.h, ch.min, ch.max)))
        if v == ch.value then return end
        ch.value = v
        ch.write(v)
        self:refresh(r)
    end

    local function send(name, arg, broadcast)
        local Event = try("ui/event")
        if not Event then return end
        local ev = arg ~= nil and Event:new(name, arg) or Event:new(name)
        if broadcast then return UIManager:broadcastEvent(ev) end
        -- Directo al lector o a la biblioteca: sendEvent solo llega a la ventana
        -- de más arriba, y esa puede ser el inicio de iNK.
        local Reader = package.loaded["apps/reader/readerui"]
        local Files = package.loaded["apps/filemanager/filemanager"]
        local target = (Reader and Reader.instance) or (Files and Files.instance)
        if target and target.handleEvent then
            require("ink/guard").wrap("centro." .. name, function() target:handleEvent(ev) end)()
        else
            UIManager:sendEvent(ev)
        end
    end

    local function say(text)
        require("ink/dialogos").aviso(text)
    end

    -- Plugin kindlemtp (aparte, de danihrndzld): transferencia por MTP sin salir
    -- de KOReader. Solo ofrece una entrada de menú; se llama a su "Start".
    local function startMtp()
        local FileManager = try("apps/filemanager/filemanager")
        local fm = FileManager and FileManager.instance
        local plugin = fm and fm.kindlemtp
        if not plugin then return false end
        local ok, err = pcall(function()
            local items = {}
            plugin:addToMainMenu(items)
            items.kindlemtp.sub_item_table[1].callback()
        end)
        if not ok then
            logger.warn("ink: USB:", err)
            say("No se pudo iniciar el USB. Ábrelo desde el menú de KOReader: USB file transfer (MTP).")
        end
        return true
    end

    local NO_USB = "Falta el plugin «kindlemtp».\n\nCopia la carpeta kindlemtp.koplugin en koreader/plugins "
        .. "y reinicia KOReader.\ngithub.com/danihrndzld/kindlemtp.koplugin"

    function Center:usb()
        local ui = self.ui
        self:close()
        -- Equipos que KOReader ya sabe poner como unidad USB.
        if Device.canToggleMassStorage and Device:canToggleMassStorage() then
            return UIManager:nextTick(function() send("RequestUSBMS") end)
        end
        UIManager:nextTick(function()
            if not (ui and ui.document) then
                if not startMtp() then say(NO_USB) end
                return
            end
            -- El plugin pide el libro cerrado.
            require("ink/dialogos").confirm{ title = "¿Cerrar el libro?",
                text = "Para conectar por USB hay que cerrarlo.", ok = "Cerrar y conectar",
                fn = function()
                    ui:handleEvent(require("ui/event"):new("Home"))
                    UIManager:nextTick(function()
                        if not startMtp() then say(NO_USB) end
                    end)
                end }
        end)
    end

    -- Enciende o apaga el servidor SSH del propio KOReader, con sus ajustes.
    function Center:ssh()
        local plugin = self.ui and self.ui.SSH
        if not (plugin and plugin.onToggleSSHServer) then
            return say("El plugin SSH de KOReader no está disponible. Actívalo en el gestor de plugins.")
        end
        local function toggle()
            local ok, err = pcall(plugin.onToggleSSHServer, plugin)
            if not ok then logger.warn("ink: SSH:", err) end
            self:refresh()
        end
        -- Sin contraseña cualquiera en la misma red puede entrar: se pregunta.
        if not plugin:isRunning() and plugin.allow_no_password and not plugin.key_only_auth then
            return require("ink/dialogos").confirm{ title = "¿Encender SSH sin contraseña?",
                text = "Cualquiera en tu red Wi-Fi podría entrar al Kindle.", ok = "Encender",
                destructive = true, fn = toggle }
        end
        toggle()
    end

    -- Reiniciar KOReader (no el Kindle). Se pregunta, para que no pase con un
    -- toque sin querer.
    function Center:restart()
        local Dialogos = require("ink/dialogos")
        self:close()
        UIManager:nextTick(function()
            Dialogos.confirm{ title = "¿Reiniciar KOReader?", ok = "Reiniciar", fn = Dialogos.restart }
        end)
    end

    function Center:run(id)
        local act = M.ACTIONS[id]
        if not act then return end
        if act.usb then return self:usb() end
        if act.ssh then return self:ssh() end
        if act.restart then return self:restart() end
        local name = (self.ui and self.ui.document and act.reader) or act.event
        -- En la biblioteca, "Inicio" es el de iNK (desde un libro ya vuelve a él).
        if name == "Home" and c.open_home and not (self.ui and self.ui.document) then
            local ui = self.ui
            self:close()
            return UIManager:nextTick(function() c.open_home(ui) end)
        end
        if act.stay then
            send(name, nil, true)
            self:refresh()
        else
            self:close()
            UIManager:nextTick(function() send(name) end)
        end
    end

    function Center:onTapCenter(_, ges)
        local zone, group, i = M.hit(self.L, ges.pos.x, ges.pos.y)
        local reading = self.book and self.book.open
        if zone == "item" then
            local id = self.plan[group][i]
            if id then self:run(id) end
        elseif zone == "bright" or zone == "warm" then
            self:setLevel(zone, ges.pos.y)
        elseif zone == "power" then
            self:close()
            UIManager:nextTick(function() require("ink/dialogos").power() end)
        elseif zone == "add" then
            local ui = self.ui
            self:close()
            UIManager:nextTick(function() if c.open_settings then c.open_settings(ui) end end)
        elseif zone == "toc" then
            self:close()
            UIManager:nextTick(function() send(reading and "ShowToc" or "ShowHist") end)
        elseif (zone == "prev" or zone == "next") and reading then
            self.ui:handleEvent(require("ui/event"):new("GotoViewRel", zone == "next" and 1 or -1))
            self.book = bookInfo(self.ui)
            self:refresh()
        elseif (zone == "play" or zone == "book") and self.book then
            self:close()
            if not self.book.open then
                local file = self.book.file
                UIManager:nextTick(function()
                    local ReaderUI = try("apps/reader/readerui")
                    if ReaderUI then pcall(ReaderUI.showReader, ReaderUI, file) end
                end)
            end
        elseif zone == nil then
            self:close()
        end
        return true
    end

    function Center:onPanCenter(_, ges)
        if not self.dragging then
            local start = ges.start_pos or ges.pos
            local zone = M.hit(self.L, start.x, start.y)
            if zone == "bright" or zone == "warm" then self.dragging = zone end
        end
        if self.dragging then self:setLevel(self.dragging, ges.pos.y) end
        return true
    end

    function Center:onPanReleaseCenter(_, ges)
        if self.dragging then
            self:setLevel(self.dragging, ges.pos.y)
            self.dragging = nil
        end
        return true
    end

    function Center:onSwipeCenter(_, ges)
        if self.dragging then self.dragging = nil return true end
        local zone = M.hit(self.L, ges.pos.x, ges.pos.y)
        if (zone == "bright" or zone == "warm") and (ges.direction == "north" or ges.direction == "south") then
            local sign = ges.direction == "north" and -1 or 1
            self:setLevel(zone, ges.pos.y + sign * (ges.distance or 0))
        elseif ges.direction == "north" then
            self:close()
        end
        return true
    end

    function Center:onHoldCenter() return true end
    function Center:onNetworkConnected() self:refresh() end
    function Center:onNetworkDisconnected() self:refresh() end
    function Center:onClose() self:close() return true end
    -- Girar la pantalla o abrir otro documento: se cierra y se vuelve a abrir.
    function Center:onSetDimensions() self:close() end
    function Center:onSetRotationMode() self:close() end

    require("ink/guard").widget(Center, "centro")
    M.Center = Center

    local function show(menu_module)
        local ok, w = pcall(Center.new, Center, { ui = menu_module.ui })
        if not ok then
            logger.warn("ink: centro de control:", w)
            return false
        end
        -- La capa de vidrio se arma ahora, mientras la pantalla aún muestra lo
        -- que quedará detrás.
        local built, base = pcall(w.buildBase, w)
        if not built then
            logger.warn("ink: centro de control:", base)
            return false
        end
        w.base = base
        UIManager:show(w, require("ink/movimiento").slide("down") and "ui" or "flashui")
        return true
    end
    M.show = show

    -- Arma por adelantado lo más pesado del centro de control (vidrio, siluetas
    -- de los iconos) para que la primera apertura no se quede esperando.
    function M.prewarm(ui)
        local ok, err = pcall(function()
            local w = Center:new{ ui = ui }
            local base = w:buildBase()
            local scratch = BlitBuffer.new(w.dimen.w, w.dimen.h, BlitBuffer.TYPE_BB8)
            scratch:blitFrom(base, 0, 0, 0, 0, w.dimen.w, w.dimen.h)
            w:paintStatic(scratch, 0, 0)
            scratch:free()
            base:free()
            if w.cover and w.cover.free then w.cover:free() end
        end)
        if not ok then logger.warn("ink: precarga del centro de control:", err) end
    end

    pcall(function()
        local R = require("ink/registro")
        for _, name in ipairs({ "buildBase", "paintStatic", "paintTo", "setLevel", "run", "init" }) do
            R.wrap(Center, name, "control." .. name, 40)
        end
        R.wrap(M, "show", "control.abrir", 0)
        R.wrap(M, "prewarm", "control.precarga", 0)
    end)

    local BD = try("ui/bidi")
    local function mirrored() return BD and BD.mirroredUILayout and BD.mirroredUILayout() or false end

    local function hook(cls)
        local swipe, tap = cls.onSwipeShowMenu, cls.onTapShowMenu
        function cls:onSwipeShowMenu(ges)
            if self.activation_menu ~= "tap" and ges and ges.direction == "south"
                    and M.inZone(ges, Screen:getWidth(), mirrored()) and show(self) then
                if self.ui and self.ui.handleEvent then
                    local Event = try("ui/event")
                    if Event and self.ui.document then self.ui:handleEvent(Event:new("HandledAsSwipe")) end
                end
                return true
            end
            return swipe(self, ges)
        end
        function cls:onTapShowMenu(ges)
            if self.activation_menu ~= "swipe" and M.inZone(ges, Screen:getWidth(), mirrored()) and show(self) then
                return true
            end
            return tap(self, ges)
        end
    end
    hook(FMMenu)
    hook(RDMenu)
    M.active = true  -- el lector le deja la esquina de arriba a la derecha
end

return M
