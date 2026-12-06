-- Pantallas de lectura del lienzo, dentro de Libros: Cuenta, Objetivos de
-- lectura, Objetivo anual (con su rueda), Información de un libro y Resumen.

local Blitbuffer = require("ffi/blitbuffer")
local Datos = require("ink/datos_libros")
local Estad = require("ink/datos_inicio")
local Inicio = require("ink/inicio")
local Lienzo = require("ink/lienzo")

local floor, max, min = math.floor, math.max, math.min
local C = Lienzo.new(Blitbuffer)

local function get(key, default)
    local v = G_reader_settings:readSetting(key)
    if v == nil then return default end
    return v
end
local function save(key, v) G_reader_settings:saveSetting(key, v) end

local MONTHS = { "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
    "septiembre", "octubre", "noviembre", "diciembre" }
local DAYS = { "Domingo", "Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado" }
local LETTERS = { "D", "L", "M", "X", "J", "V", "S" }

return function(App)

local function stats() return Estad.stats(os.time()) end

local function doneBooks(app)
    local year, out = os.date("%Y"), {}
    for _, b in ipairs(app:books()) do
        if b.status == "complete" and b.modified and b.modified:sub(1, 4) == year then out[#out + 1] = b end
    end
    return out
end
App.doneBooks = doneBooks

local function center(app, bb, str, y, size, o)
    o = o or {}
    o.align = "center"
    o.max = o.max or 560
    app:text(bb, str, app:x(316), app:px(y), size, o)
end

-- Fila de tarjeta; devuelve el alto.
local function row(app, bb, y, r, last)
    local mid = app:px(y + 28)
    local left = r.icon and 84 or 44
    if r.icon then app:icon(bb, r.icon, app:x(56), mid, 22, nil, r.off and 0x99 or nil) end
    app:text(bb, r.label, app:x(left), mid, 17, { max = 320, gray = r.off and 0x88 or 0x00 })
    if r.value then
        app:text(bb, r.value, app:x(r.fn and 562 or 588), mid, 17, { gray = 0x77, align = "right", max = 300 })
    end
    if r.fn then
        app:icon(bb, "chevron", app:x(580), mid, 16, nil, 0xA8)
        app:addHit(app:x(24), app:px(y), app:px(584), app:px(56), r.fn)
    end
    if not last then app:rect(bb, app:x(left), app:px(y + 55), app:x(588) - app:x(left), max(1, app:px(1)), 0xE2) end
    return 56
end

local function card(app, bb, y, rows)
    app:round(bb, app:x(24), app:px(y), app:px(584), app:px(#rows * 56), app:px(26), 0xFF)
    for i, r in ipairs(rows) do row(app, bb, y + (i - 1) * 56, r, i == #rows) end
    return #rows * 56 + 18
end

-- Hoja que sube desde abajo, con su título y la X.
local function sheet(title, content)
    return {
        bg = 0xCF, top = 144, head_bg = 0xCF, step = 416,
        paint = function(app, bb, y)
            app:round(bb, app:x(6), app:px(70), app:px(632 - 12), app.H, app:px(38), 0xDD)
            return content(app, bb, y)
        end,
        head = function(app, bb)
            app:round(bb, app:x(6), app:px(70), app:px(620), app:px(74), app:px(37), 0xDD)
            app:rect(bb, app:x(6), app:px(108), app:px(620), app:px(144) - app:px(108), 0xDD)
            center(app, bb, title, 110, 21, { weight = "Serif" })
            app:roundButton(bb, 560, 86, 48, "cerrar", 22, function() app:back() end)
        end,
    }
end

local function koreader(app, name)
    return function() app:leave(function(fm) fm:handleEvent(require("ui/event"):new(name)) end) end
end

---------------------------------------------------------------- Cuenta

function App:profilePage()
    return sheet("Cuenta", function(app, bb, y)
        local name = get("sios_user_name") or "Mi Kindle"
        local initials = ""
        for word in name:gmatch("%S+") do
            if #initials < 2 then initials = initials .. (word:match("^[%z\1-\127\194-\244][\128-\191]*") or ""):upper() end
        end
        local top = y + 4
        app:round(bb, app:x(24), app:px(top), app:px(584), app:px(76), app:px(26), 0xFF)
        C.disc(bb, app:x(70), app:px(top + 38), app:px(24), 0x88)
        app:text(bb, initials, app:x(70), app:px(top + 38), 17, { weight = "Bold", align = "center", gray = 0xFF })
        app:text(bb, name, app:x(108), app:px(top + 28), 17, { weight = "SemiBold", max = 470 })
        app:text(bb, "Kindle", app:x(108), app:px(top + 52), 14, { gray = 0x77 })
        local at = top + 92
        app:text(bb, "MIS LECTURAS", app:x(44), app:px(at + 8), 13, { weight = "SemiBold", gray = 0x77 })
        at = at + 24
        at = at + card(app, bb, at, {
            { label = "Actividad", icon = "tab_recientes", fn = function() app:push(app:activityPage()) end },
            { label = "Subrayados y notas", icon = "m_lista", value = tostring(#app:highlights()),
                fn = function() app:push(app:highlightsPage()) end },
            { label = "Vocabulario", icon = "m_seleccionar", fn = koreader(app, "ShowVocabBuilder") },
            { label = "Terminados", icon = "m_leido", value = tostring(#app:collectionFilesOf("terminados")),
                fn = function() app:push(app:shelfPage("Terminados", "terminados")) end },
        })
        at = at + card(app, bb, at, { { label = "Objetivos de lectura",
            fn = function() app:push(app:goalsPage()) end } })
        at = at + card(app, bb, at, { { label = "Libros ocultos", off = true } })
        at = at + card(app, bb, at, { { label = "Ajustes de lectura",
            fn = function() require("ink/ajustes").show(app.plugin_dir) end } })
        return at - y
    end)
end

---------------------------------------------------------------- Subrayados y notas

function App:highlights()
    self.data = self.data or {}
    if not self.data.highlights then self.data.highlights = Datos.highlights() end
    return self.data.highlights
end

function App:highlightsPage()
    return sheet("Subrayados y notas", function(app, bb, y)
        local list = app:highlights()
        if #list == 0 then
            center(app, bb, "Aún no tienes subrayados.", y + 80, 17, { gray = 0x66 })
            return 120
        end
        local at = y + 4
        for _, h in ipairs(list) do
            local text = app:lines(h.text ~= "" and h.text or h.note, 17, 536, "Regular", 3)
            local note = h.note and h.text ~= "" and app:lines(h.note, 14, 536, "Regular", 2) or {}
            local tall = 18 + #text * 24 + #note * 20 + 34
            if app:visible(app:px(at), app:px(tall)) then
                app:round(bb, app:x(24), app:px(at), app:px(584), app:px(tall), app:px(26), 0xFF)
                for i, line in ipairs(text) do
                    app:text(bb, line, app:x(44), app:px(at + 6 + i * 24), 17, { max = 544 })
                end
                for i, line in ipairs(note) do
                    app:text(bb, line, app:x(44), app:px(at + 10 + #text * 24 + i * 20), 14, { gray = 0x55, max = 544 })
                end
                app:text(bb, h.title .. (h.chapter and h.chapter ~= "" and (" · " .. h.chapter) or ""),
                    app:x(44), app:px(at + tall - 20), 13, { gray = 0x77, max = 540 })
                app:addHit(app:x(24), app:px(at), app:px(584), app:px(tall), function() app:openBook(h.file) end)
            end
            at = at + tall + 12
        end
        return at - y
    end)
end

---------------------------------------------------------------- Objetivos

-- Tres huecos: portadas de lo terminado este año y su número si faltan.
local function slots(app, bb, y, done, x, w, h, step)
    for i = 1, 3 do
        local bx, book = x + (i - 1) * step, done[i]
        if book then
            app:cover(bb, book.file, app:x(bx), app:px(y), app:px(w), app:px(h),
                { title = book.title, band = true, shadow = true, bg = 0xFF })
            app:addHit(app:x(bx), app:px(y), app:px(w), app:px(h), function() app:push(app:infoPage(book.file)) end)
        else
            app:round(bb, app:x(bx), app:px(y), app:px(w), app:px(h), app:px(6), 0xEE)
            app:text(bb, tostring(i), app:x(bx + w / 2), app:px(y + h / 2), 34,
                { weight = "SerifRegular", gray = 0xBB, align = "center" })
        end
    end
end

local function missing(app)
    local goal, n = get("sios_year_goal", 5), #doneBooks(app)
    return max(0, goal - n), n, goal
end

function App:goalsPage()
    return {
        bg = 0xFF, top = 66, step = 400,
        paint = function(app, bb, y)
            local st, goal = stats(), Inicio.goal()
            center(app, bb, "Objetivos de lectura", y + 16, 26, { weight = "Serif" })
            center(app, bb, "Establece un objetivo y haz de la lectura", y + 46, 14, { gray = 0x77 })
            center(app, bb, "un hábito diario.", y + 64, 14, { gray = 0x77 })
            local cx, cy, r = app:x(316), app:px(y + 276), app:px(182)
            C.arc(bb, cx, cy, r, app:px(11), 180, 180, 0xE8)
            local part = st and min(1, st.today / goal) or 0
            if part > 0 then C.arc(bb, cx, cy, r, app:px(11), 180, 180 * part, 0x11) end
            local secs = st and st.secs(0) or 0
            center(app, bb, "Lectura de hoy", y + 156, 19, { weight = "Serif" })
            center(app, bb, ("%d:%02d"):format(floor(secs / 3600), floor(secs / 60) % 60), y + 206, 62,
                { weight = "SerifRegular" })
            center(app, bb, "de tu objetivo de " .. goal .. " min  ›", y + 254, 16)
            app:addHit(app:x(166), app:px(y + 238), app:px(300), app:px(34), function()
                require("ink/dialogos").value{ title = "Objetivo diario", value = goal, min = 5, max = 240,
                    step = 5, unit = "minutos", fn = function(v)
                        save("sios_day_goal", v)
                        app:refresh("full")
                    end }
            end)
            app:pill(bb, 136, y + 292, 360, 50, "Seguir leyendo", { fill = 0x11, ink = 0xFF, size = 17,
                fn = function()
                    local _, recent = Datos.history()
                    if recent[1] then app:openBook(recent[1]) else app:tab("biblioteca") end
                end })
            app:rect(bb, app:x(32), app:px(y + 372), app:px(568), max(1, app:px(1)), 0xE2)
            center(app, bb, "Libros leídos este año", y + 400, 19, { weight = "Serif" })
            local left, n = missing(app)
            slots(app, bb, y + 424, doneBooks(app), 118, 114, 166, 140)
            local text = left == 0 and ("Objetivo cumplido: " .. n .. (n == 1 and " libro" or " libros") .. "  ›")
                or (left .. (left == 1 and " libro más" or " libros más") .. " para alcanzar tu objetivo  ›")
            center(app, bb, text, y + 614, 15, { weight = "SemiBold" })
            app:addHit(app:x(66), app:px(y + 598), app:px(500), app:px(36), function() app:push(app:yearPage()) end)
            return 650
        end,
        head = function(app, bb) app:roundButton(bb, 24, 12, 44, "atras", 20, function() app:back() end) end,
    }
end

---------------------------------------------------------------- Objetivo anual

function App:goalWheel()
    local value = get("sios_year_goal", 5)
    self.popup = { kind = "custom", paint = function(app, bb, p)
        C.dim(bb, 0.85)
        local x, y, w, h = 166, 296, 300, 344
        C.shadow(bb, app:x(x), app:px(y), app:px(w), app:px(h), app:px(34), app:px(24), app:px(10), 0.16)
        C.rrect(bb, app:x(x), app:px(y), app:px(w), app:px(h), app:px(34),
            { fill = 0xFC, line = 0xBD, bw = max(1, app:px(1)) })
        center(app, bb, "Objetivo anual de lectura", y + 34, 18, { weight = "Serif" })
        center(app, bb, "libros al año", y + 58, 13, { gray = 0x77 })
        app:round(bb, app:x(x + 52), app:px(y + 154), app:px(196), app:px(38), app:px(19), 0xE6)
        local function step(d)
            value = max(1, min(365, value + d))
            app:refresh("ui")
        end
        for d = -2, 2 do
            local v, ry = value + d, y + 173 + d * 36
            if v >= 1 and v <= 365 then
                center(app, bb, tostring(v), ry, d == 0 and 24 or 18,
                    { weight = "SerifRegular", gray = d == 0 and 0x00 or (math.abs(d) == 1 and 0x66 or 0xAA) })
            end
            if d ~= 0 then
                app.hits[#app.hits + 1] = { x = app:x(x + 52), y = app:px(ry - 18), w = app:px(196), h = app:px(36),
                    fn = function() step(d) end }
            end
        end
        app:pill(bb, x + 22, y + h - 70, w - 44, 48, "Listo", { fill = 0x11, ink = 0xFF, size = 17, fn = function()
            save("sios_year_goal", value)
            app:closePopup()
        end })
        p.step = step
    end }
    self:refresh("ui")
end

function App:yearPage()
    return {
        bg = 0xFF, top = 66, step = 400,
        paint = function(app, bb, y)
            local left, n = missing(app)
            slots(app, bb, y + 40, doneBooks(app), 95, 130, 190, 156)
            center(app, bb, "Libros leídos este año", y + 304, 22, { weight = "Serif" })
            center(app, bb, n .. (n == 1 and " libro terminado." or " libros terminados."), y + 352, 34,
                { weight = "Serif" })
            center(app, bb, left == 0 and "Alcanzaste tu objetivo del año."
                or ("Lee " .. left .. (left == 1 and " libro más" or " libros más") .. " para alcanzar tu objetivo del año."),
                y + 398, 15, { gray = 0x77 })
            app:pill(bb, 156, y + 436, 320, 50, "VER ACTIVIDAD", { fill = 0x11, ink = 0xFF, size = 14,
                fn = function() app:push(app:activityPage()) end })
            app:pill(bb, 156, y + 502, 320, 44, "MODIFICAR OBJETIVO", { fill = 0xFF, size = 14,
                fn = function() app:goalWheel() end })
            return 560
        end,
        head = function(app, bb) app:roundButton(bb, 24, 12, 48, "cerrar", 22, function() app:back() end) end,
    }
end

---------------------------------------------------------------- Información

function App:infoPage(file)
    return sheet("Información", function(app, bb, y)
        local book = app:info_of(file)
        app:cover(bb, file, app:x(264), app:px(y + 4), app:px(104), app:px(150),
            { title = book.title, band = true, shadow = true, bg = 0xF2 })
        center(app, bb, book.title, y + 184, 22, { weight = "Bold" })
        center(app, bb, book.author or "Autor desconocido", y + 214, 15, { gray = 0x77 })
        local at = y + 240
        local home = Datos.homeDir()
        local dir = Datos.dirname(file)
        local where = dir:sub(1, #home) == home and ("En mi Kindle" .. dir:sub(#home + 1):gsub("/", " › ")) or dir
        at = at + card(app, bb, at, {
            { label = "Tipo", value = Datos.ext(file):upper() },
            { label = "Tamaño", value = Datos.sizeText(book.size) },
            { label = "Modificado", value = Datos.dateText(book.mtime) },
            { label = "Ubicación", value = where },
        })
        local language, pages
        pcall(function()
            local DocSettings = require("docsettings")
            if DocSettings.hasSidecarFile and not DocSettings:hasSidecarFile(file) then return end
            local ds = DocSettings:open(file)
            local props = ds:readSetting("doc_props")
            language, pages = props and props.language, ds:readSetting("doc_pages")
        end)
        at = at + card(app, bb, at, {
            { label = "Idioma", value = language or "—" },
            { label = "Páginas", value = pages and tostring(pages) or "—" },
            { label = "Avance", value = Datos.statusText(book) },
        })
        return at - y
    end)
end

---------------------------------------------------------------- Actividad

local function ring(app, bb, cx, cy, r, thick, part, bg)
    C.arc(bb, cx, cy, r, thick, 0, 360, bg or 0xE2)
    if part > 0 then C.arc(bb, cx, cy, r, thick, -90, part >= 1 and 360 or part * 360, 0x11) end
end

local function bars(app, bb, x, y, value)
    local top = 1
    for back = 0, 6 do top = max(top, value(back)) end
    for i = 1, 7 do
        local v = value(7 - i)
        local h = max(4, floor(40 * v / top))
        app:round(bb, app:x(x + (i - 1) * 36), app:px(y + 40 - h), app:px(30), app:px(h), app:px(3),
            i == 7 and 0x11 or 0xBB)
    end
end

function App:activityPage()
    return {
        bg = 0xEF, top = 66, step = 400,
        paint = function(app, bb, y)
            local st, goal, now = stats(), Inicio.goal(), os.date("*t")
            app:text(bb, "Resumen", app:x(32), app:px(y + 18), 34, { weight = "Bold" })
            app:text(bb, DAYS[now.wday] .. ", " .. now.day .. " de " .. MONTHS[now.month], app:x(32),
                app:px(y + 48), 15, { gray = 0x55 })
            if not st then
                center(app, bb, "Activa «Estadísticas de lectura» para ver tu actividad.", y + 200, 16)
                return 240
            end
            app:round(bb, app:x(24), app:px(y + 68), app:px(584), app:px(92), app:px(26), 0xFF)
            local monday = (now.wday + 5) % 7
            for i = 1, 7 do
                local cx, back = app:x(66 + (i - 1) * 83), monday - (i - 1)
                local wd = i % 7 + 1
                if back == 0 then C.disc(bb, cx, app:px(y + 90), app:px(11), 0x11) end
                app:text(bb, LETTERS[wd], cx, app:px(y + 90), 13,
                    { weight = "SemiBold", align = "center", gray = back == 0 and 0xFF or 0x11 })
                ring(app, bb, cx, app:px(y + 128), app:px(17), app:px(7),
                    back >= 0 and min(1, st.secs(back) / 60 / goal) or 0)
            end
            app:round(bb, app:x(24), app:px(y + 174), app:px(584), app:px(160), app:px(26), 0xFF)
            ring(app, bb, app:x(108), app:px(y + 254), app:px(52), app:px(19), min(1, st.today / goal))
            app:text(bb, "Lectura", app:x(200), app:px(y + 226), 17, { weight = "SemiBold" })
            app:text(bb, st.today .. "/" .. goal .. " MIN", app:x(200), app:px(y + 256), 30, { weight = "Bold" })
            app:text(bb, st.today >= goal and "Objetivo cumplido" or ("Faltan " .. (goal - st.today) .. " minutos"),
                app:x(200), app:px(y + 288), 14, { gray = 0x55 })
            app:addHit(app:x(24), app:px(y + 174), app:px(584), app:px(160), function() app:push(app:goalsPage()) end)
            local function small(x, label, sub, big, value)
                app:round(bb, app:x(x), app:px(y + 348), app:px(286), app:px(170), app:px(26), 0xFF)
                app:text(bb, label, app:x(x + 18), app:px(y + 372), 15, { weight = "SemiBold" })
                app:text(bb, sub, app:x(x + 18), app:px(y + 398), 13, { gray = 0x55 })
                app:text(bb, big, app:x(x + 18), app:px(y + 430), 28, { weight = "Bold" })
                bars(app, bb, x + 18, y + 460, value)
            end
            small(24, "Páginas", "Hoy", tostring(st.pages(0)), st.pages)
            small(322, "Racha", "Actual", st.streak .. (st.streak == 1 and " día" or " días"), st.secs)
            return 540
        end,
        head = function(app, bb)
            app:roundButton(bb, 24, 12, 44, "atras", 20, function() app:back() end)
            -- Calendario completo de KOReader.
            app:roundButton(bb, 396, 12, 44, "reloj", 20, koreader(app, "ShowCalendarView"))
        end,
    }
end

end
