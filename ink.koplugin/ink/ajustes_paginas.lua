-- Contenido de las páginas de Ajustes. Siguen las pantallas del lienzo; cada
-- fila está conectada a un ajuste real de KOReader, o abre su menú dibujado en
-- el mismo estilo, o se muestra en gris cuando todavía no hace nada.

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local UIManager = require("ui/uimanager")
local logger = require("logger")

local Datos = require("ink/datos_inicio")
local Inicio = require("ink/inicio")
local Lienzo = require("ink/lienzo")

local floor, min, max = math.floor, math.min, math.max
local C = Lienzo.new(Blitbuffer)
local Color8 = Blitbuffer.Color8

local P = {}

---------------------------------------------------------------- Ayudas

local function try(fn, ...)
    local ok, res = pcall(fn, ...)
    if ok then return res end
    logger.warn("ink ajustes:", res)
end

local function get(key) return G_reader_settings:readSetting(key) end
local function save(key, v)
    if v == nil then G_reader_settings:delSetting(key) else G_reader_settings:saveSetting(key, v) end
end

local function lfs() return require("libs/libkoreader-lfs") end
local function isDir(p) return p and lfs().attributes(p, "mode") == "directory" end
local function basename(p) return p and (p:gsub("/+$", ""):match("([^/]+)$")) or "" end

local function event(name, ...)
    return require("ui/event"):new(name, ...)
end

local function fileManager()
    return require("apps/filemanager/filemanager").instance
end

local function confirm(title, ok_text, fn, text)
    require("ink/dialogos").confirm{ title = title, text = text, ok = ok_text, fn = fn }
end

local function volatile()
    local app = package.loaded["ink/ajustes"] and package.loaded["ink/ajustes"].current
    if app then app.volatile = true end
end

local function ask(title, value, fn)
    volatile()
    local InputDialog = require("ui/widget/inputdialog")
    local dialog
    dialog = InputDialog:new{ title = title, input = value or "", buttons = { {
        { text = "Cancelar", id = "close", callback = function() UIManager:close(dialog) end },
        { text = "OK", is_enter_default = true, callback = function()
            local text = dialog:getInputText()
            UIManager:close(dialog)
            fn(text)
        end },
    } } }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- Cierra Ajustes y el inicio, y recién entonces actúa sobre la biblioteca.
local function leave(app, fn)
    app.leaving = true
    app:close()
    local home = Inicio.current
    if home then home:onCloseHome() end
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            fn(fileManager())
        end)
        if not ok then
            logger.warn("ink ajustes:", err)
            UIManager:show(require("ui/widget/infomessage"):new{ text = "No se pudo abrir: " .. tostring(err) })
        end
    end)
end

---------------------------------------------------------------- Menús de KOReader

local function findById(list, id, depth)
    if type(list) ~= "table" or depth > 6 then return end
    for _, item in ipairs(list) do
        if type(item) == "table" then
            if item.id == id then return item end
            local found = findById(item.sub_item_table or item, id, depth + 1)
            if found then return found end
        end
    end
end

local function menuItem(id)
    return try(function()
        local fm = fileManager()
        if not fm.menu.tab_item_table then fm.menu:setUpdateItemTable() end
        return findById(fm.menu.tab_item_table, id, 0)
    end)
end

local function subItems(item)
    if item.sub_item_table then return item.sub_item_table end
    if item.sub_item_table_func then return item.sub_item_table_func() end
end

local function itemText(item)
    local text = item.text
    if item.text_func then text = try(item.text_func) or text end
    return tostring(text or "")
end

local function itemEnabled(item)
    if item.enabled_func then return try(item.enabled_func) ~= false end
    return item.enabled ~= false
end

local function itemChecked(item)
    if item.checked_func then return try(item.checked_func) and true or false end
    if item.checked ~= nil then return item.checked and true or false end
end

local menuPage

-- Ejecuta un elemento de menú de KOReader desde nuestra pantalla.
local function runItem(app, item, page)
    local sub = subItems(item)
    if sub then return app:push(menuPage(itemText(item), sub)) end
    local callback = item.callback
    if item.callback_func then callback = item.callback_func() end
    if not callback then return end
    app.volatile = true
    local original = page and page.items
    local menu
    menu = {
        item_table = original,
        show_parent = app,
        updateItems = function()
            if page and menu.item_table ~= original then page.items = menu.item_table end
            app:refresh()
        end,
        closeMenu = function() end,
        onClose = function() end,
        backToUpperMenu = function() app:back() end,
    }
    callback(menu)
    menu.updateItems()
end

-- Un submenú de KOReader como página: interruptores, marcas y flechas.
menuPage = function(title, items)
    local page = { title = title, items = items }
    function page.build(app)
        local blocks, rows = {}, {}
        local function flush()
            if #rows > 0 then blocks[#blocks + 1] = { t = "card", rows = rows } end
            rows = {}
        end
        for _, item in ipairs(page.items) do
            local checked = itemChecked(item)
            local sub = item.sub_item_table or item.sub_item_table_func
            local row = {
                label = itemText(item),
                off = not itemEnabled(item),
                nav = sub and true or nil,
                tap = function() runItem(app, item, page) end,
                hold = function()
                    if item.hold_callback then
                        item.hold_callback({ item_table = page.items, show_parent = app,
                            updateItems = function() app:refresh() end, closeMenu = function() end })
                    else
                        local help = item.help_text or (item.help_text_func and item.help_text_func())
                        if help then app:info(help) end
                    end
                end,
            }
            if checked ~= nil and not sub then
                if item.radio then row.check = checked else row.switch = checked end
            elseif checked then
                row.value = "Activado"
            end
            rows[#rows + 1] = row
            if item.separator then flush() end
        end
        flush()
        if #blocks == 0 then blocks[1] = { t = "note", text = "No hay nada que ajustar aquí." } end
        return blocks
    end
    return page
end

local function openMenu(app, id, title)
    app.volatile = false
    local item = menuItem(id)
    if not item then return app:info("No está disponible en este Kindle.") end
    local sub = subItems(item)
    if sub then return app:push(menuPage(title or itemText(item), sub)) end
    runItem(app, item)
end

local function menuRow(app, label, id, extra)
    local row = extra or {}
    row.label = label
    row.nav = true
    row.off = menuItem(id) == nil
    row.tap = function() openMenu(app, id, label) end
    return row
end

-- Fila en gris: está en el diseño, pero todavía no hace nada.
local function pending(label, extra)
    local row = extra or {}
    row.label, row.off = label, true
    return row
end

-- Lista de opciones con una marca, como en iOS.
local function choices(title, options, current, set, note)
    return { title = title, build = function(app)
        local rows, now = {}, current()
        for _, o in ipairs(options) do
            rows[#rows + 1] = { label = o[2], check = now == o[1], tap = function()
                set(o[1], app)
                app:refresh()
            end }
        end
        local blocks = { { t = "card", rows = rows } }
        if note then blocks[2] = { t = "note", text = note } end
        return blocks
    end }
end

---------------------------------------------------------------- Datos del aparato

local function network() return require("ui/network/manager") end

local function wifiOn() return try(function() return network():isWifiOn() and true or false end) or false end

local function ssid()
    if not wifiOn() then return nil end
    return try(function()
        local nw = network():getCurrentNetwork()
        return nw and nw.ssid
    end)
end

local function setWifi(app, on)
    local nm = network()
    local done = function() app:refresh() end
    if on then nm:toggleWifiOn(done, false, true) else nm:toggleWifiOff(done, true) end
    app:refresh()
end

local function bytes(n)
    if not n then return "—" end
    if n >= 1e9 then return (("%.1f GB"):format(n / 1e9):gsub("%.", ",")) end
    return ("%d MB"):format(floor(n / 1e6 + 0.5))
end

local function storagePath()
    return isDir("/mnt/us") and "/mnt/us" or get("home_dir") or "."
end

local function disk()
    return try(function() return require("util").diskUsage(storagePath()) end) or {}
end

local function battery()
    return try(function()
        local power = Device:getPowerDevice()
        return power:getCapacity(), power:isCharging()
    end)
end

local function koreaderVersion()
    return try(function()
        local v = require("version")
        return (v:getShortVersion():gsub("^v", ""))
    end) or "—"
end

local function inkVersion(app)
    return try(function() return dofile(app.plugin_dir .. "_meta.lua").version end) or "—"
end

local function serial()
    local f = io.open("/proc/usid", "r")
    if not f then return nil end
    local s = f:read("*l")
    f:close()
    return s and (s:gsub("%z", ""))
end

local BOOKS = { epub = true, pdf = true, mobi = true, azw = true, azw3 = true, fb2 = true,
    cbz = true, cbr = true, djvu = true, txt = true }

local function countBooks(dir)
    local n, seen = 0, 0
    local function walk(path, depth)
        if depth > 6 or seen > 6000 then return end
        for name in lfs().dir(path) do
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                seen = seen + 1
                local full = path .. "/" .. name
                local mode = lfs().attributes(full, "mode")
                if mode == "directory" then
                    walk(full, depth + 1)
                else
                    local ext = name:match("%.([%w]+)$")
                    if ext and BOOKS[ext:lower()] then n = n + 1 end
                end
            end
        end
    end
    if not isDir(dir) then return nil end
    try(walk, dir, 0)
    return n
end

local function mangaDir()
    local set = get("sios_manga_dir")
    if isDir(set) then return set end
    for _, root in ipairs({ get("home_dir") or "/mnt/us/documents", "/mnt/us/documents", "/mnt/us" }) do
        for _, name in ipairs({ "Mangas", "Manga", "mangas", "manga" }) do
            if isDir(root .. "/" .. name) then return root .. "/" .. name end
        end
    end
end

local function countFolders(dir)
    if not isDir(dir) then return nil end
    local n = 0
    for name in lfs().dir(dir) do
        if name:sub(1, 1) ~= "." and not name:match("%.sdr$") and isDir(dir .. "/" .. name) then n = n + 1 end
    end
    return n
end

local function dictionaries()
    local list = {}
    local function walk(path, depth)
        if depth > 4 or not isDir(path) then return end
        for name in lfs().dir(path) do
            local full = path .. "/" .. name
            if name ~= "." and name ~= ".." and name ~= "res" then
                if isDir(full) then
                    walk(full, depth + 1)
                elseif name:match("%.ifo$") then
                    local f = io.open(full, "r")
                    if f then
                        local content = f:read("*all")
                        f:close()
                        local book = content:match("\nbookname=(.-)\r?\n")
                        if book then
                            list[#list + 1] = { file = full, name = book,
                                about = content:match("\ndescription=(.-)\r?\n") }
                        end
                    end
                end
            end
        end
    end
    try(function()
        local data = G_defaults and G_defaults:readSetting("STARDICT_DATA_DIR")
        data = data or os.getenv("STARDICT_DATA_DIR") or
            (require("datastorage"):getDataDir() .. "/data/dict")
        walk(data, 0)
        walk(data .. "_ext", 0)
    end)
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function pluginItems()
    local list = {}
    try(function()
        for _, group in ipairs(require("pluginloader"):genPluginManagerSubItem()) do
            for _, item in ipairs(group.sub_item_table or {}) do list[#list + 1] = item end
        end
    end)
    table.sort(list, function(a, b) return a.text:lower() < b.text:lower() end)
    return list
end

---------------------------------------------------------------- Dibujos

-- Miniatura con forma de Kindle: marco obscuro y pantalla.
local function device(app, bb, x, y, w, h, bezel, r, screen)
    local px, py, pw, ph = app:x(x), app:px(y), app:px(w), app:px(h)
    app:round(bb, px, py, pw, ph, app:px(r), 0x2C)
    local m = app:px(bezel)
    local sx, sy, sw, sh = px + m, py + m, pw - 2 * m, ph - 2 * m
    app:rect(bb, sx, sy, sw, sh, 0xD9)
    screen(sx, sy, sw, sh)
end

local function wallImage(app, bb, wall, dark, x, y, w, h)
    if wall == "ninguno" then
        return app:rect(bb, x, y, w, h, dark and 0x00 or 0xEF)
    end
    app:image(bb, { file = app.plugin_dir .. "fondos/" .. wall .. (dark and "_obscuro" or "_claro") .. ".png",
        width = w, height = h }, x, y)
end

-- La portada del último libro, guardada mientras Ajustes esté abierto.
local function cover(app, file)
    app.covers = app.covers or {}
    if app.covers[file] == nil then app.covers[file] = Datos.cover(file) or false end
    return app.covers[file] or nil
end

local function recentFiles(n)
    return try(function()
        local history = require("readhistory")
        local list = {}
        for _, item in ipairs(history.hist) do
            if lfs().attributes(item.file, "mode") == "file" then list[#list + 1] = item.file end
            if #list >= n then break end
        end
        return list
    end) or {}
end

local function roundCover(app, bb, bbc, cx, cy, r)
    C.disc(bb, cx, cy, r + app:px(2), 0xFF)
    local d = 2 * r
    local tmp = Blitbuffer.new(d, d, Blitbuffer.TYPE_BB8)
    tmp:fill(Color8(0xCC))
    if bbc then app:image(tmp, { image = bbc, image_disposable = false, width = d, height = d }, 0, 0) end
    for j = 0, d - 1 do
        for i = 0, d - 1 do
            local x, y = cx - r + i, cy - r + j
            if (i + 0.5 - r) ^ 2 + (j + 0.5 - r) ^ 2 <= r * r and x >= 0 and y >= 0 and
                    x < bb:getWidth() and y < bb:getHeight() then
                bb:setPixel(x, y, tmp:getPixel(i, j))
            end
        end
    end
    tmp:free()
end

---------------------------------------------------------------- Fondos

local WALL_NAMES = { pliegues = "Pliegues", dunas = "Dunas", cristal = "Cristal", noche = "Noche" }

-- "Agregar": el fondo queda en el inicio y en la pantalla de reposo.
local function useWall(app, wall, dark)
    save("sios_home_wall", wall)
    save("sios_home_dark", dark)
    local file = app.plugin_dir .. "fondos/" .. wall .. (dark and "_obscuro" or "_claro") .. ".png"
    local full = try(function() return require("ffi/util").realpath(file) end) or file
    save("screensaver_type", "document_cover")
    save("screensaver_document_cover", full)
end

local function wallPreview(wall)
    local page = { title = "Vista previa del fondo", dark = get("sios_home_dark") and true or false }
    function page.build(app)
        return {
            { t = "custom", h = 560, draw = function(_, bb, y)
                local mid = floor(app.W / 2)
                app:text(bb, WALL_NAMES[wall], mid, app:px(y + 16), 20, { weight = "Bold", align = "center" })
                app:text(bb, "Ajustado a tu Kindle: 1264 × 1680, 16 grises", mid, app:px(y + 44), 13,
                    { gray = 0x5C, align = "center" })
                for i, label in ipairs({ "Reposo", "Inicio" }) do
                    local x = 71 + (i - 1) * 260
                    device(app, bb, x, y + 76, 230, 313, 13, 16, function(sx, sy, sw, sh)
                        wallImage(app, bb, wall, page.dark, sx, sy, sw, sh)
                        app:text(bb, os.date("%H:%M"), sx + floor(sw / 2), sy + app:px(40), 36,
                            { weight = "Bold", align = "center", gray = page.dark and 0xFF or 0x11 })
                    end)
                    app:text(bb, label, app:x(x + 115), app:px(y + 412), 15, { align = "center" })
                end
                for i, label in ipairs({ "Claro", "Obscuro" }) do
                    local bx, by = app:x(196 + (i - 1) * 124), app:px(y + 444)
                    local on = page.dark == (i == 2)
                    app:round(bb, bx, by, app:px(116), app:px(36), app:px(18), on and 0x11 or 0xFF)
                    app:text(bb, label, bx + app:px(58), by + app:px(18), 15,
                        { weight = "SemiBold", align = "center", gray = on and 0xFF or 0x11 })
                    app:addHit(bx, by, app:px(116), app:px(36), function()
                        page.dark = i == 2
                        app:refresh()
                    end)
                end
                app:text(bb, "Se usa la versión que elijas, en el inicio y en el reposo.",
                    mid, app:px(y + 510), 13, { gray = 0x5C, align = "center" })
            end },
            { t = "custom", h = 48, draw = function(_, bb, y)
                for i, label in ipairs({ "Cancelar", "Agregar" }) do
                    local bx, by = app:x(124 + (i - 1) * 198), app:px(y)
                    app:round(bb, bx, by, app:px(186), app:px(48), app:px(24), i == 1 and 0xDD or 0x11)
                    app:text(bb, label, bx + app:px(93), by + app:px(24), 17,
                        { weight = "SemiBold", align = "center", gray = i == 1 and 0x11 or 0xFF })
                    app:addHit(bx, by, app:px(186), app:px(48), function()
                        if i == 2 then
                            useWall(app, wall, page.dark)
                            app.stack[#app.stack] = nil
                        end
                        app:back()
                    end)
                end
            end },
        }
    end
    return page
end

local function sleepTypeName()
    local names = { cover = "Portada del libro", document_cover = "Imagen propia",
        random_image = "Imagen aleatoria", readingprogress = "Progreso de lectura",
        bookstatus = "Estado del libro", disable = "Dejar como está" }
    return names[get("screensaver_type") or "disable"] or ""
end

local function pickImage(app, then_fn)
    app.volatile = true
    local PathChooser = require("ui/widget/pathchooser")
    UIManager:show(PathChooser:new{
        select_directory = false, select_file = true, path = storagePath(),
        onConfirm = function(path)
            save("screensaver_document_cover", path)
            then_fn()
        end,
    })
end

local function pickFolder(path, then_fn)
    local PathChooser = require("ui/widget/pathchooser")
    UIManager:show(PathChooser:new{
        select_directory = true, select_file = false, path = isDir(path) and path or storagePath(),
        onConfirm = function(chosen)
            then_fn(chosen)
            local current = require("ink/ajustes").current
            if current then current:refresh() end
        end,
    })
end

local function setSleep(app, kind)
    if kind == "document_cover" then
        return pickImage(app, function()
            save("screensaver_type", kind)
            app:refresh()
        end)
    end
    if kind == "random_image" and not isDir(get("screensaver_dir")) then
        return pickFolder(storagePath(), function(path)
            save("screensaver_dir", path)
            save("screensaver_type", kind)
            app:refresh()
        end)
    end
    save("screensaver_type", kind)
end

local function sleepOptions()
    local page = { title = "Pantalla de reposo" }
    function page.build(app)
        local rows = {}
        for _, o in ipairs({ { "cover", "Portada del libro" }, { "document_cover", "Imagen propia" },
                { "random_image", "Imagen aleatoria de una carpeta" }, { "readingprogress", "Progreso de lectura" },
                { "bookstatus", "Estado del libro" }, { "disable", "Dejar la pantalla como está" } }) do
            rows[#rows + 1] = { label = o[2], check = get("screensaver_type") == o[1], tap = function()
                setSleep(app, o[1])
                app:refresh()
            end }
        end
        local function flag(label, key)
            return { label = label, switch = G_reader_settings:isTrue(key), tap = function()
                G_reader_settings:flipNilOrFalse(key)
                app:refresh()
            end }
        end
        local fills = { black = "Negro", white = "Blanco", none = "Sin relleno" }
        local nexts = { black = "white", white = "none", none = "black" }
        local fill = get("screensaver_img_background") or "black"
        local where = require("ink/reposo")
        local spots = {}
        for _, o in ipairs({ { "top", "Arriba" }, { "bottom", "Abajo" } }) do
            spots[#spots + 1] = { label = o[2], check = where.position() == o[1], tap = function()
                save(where.KEY, o[1])
                app:refresh()
            end }
        end
        return {
            { t = "header", text = "Mostrar" },
            { t = "card", rows = rows },
            { t = "header", text = "Posición del aviso «En reposo»" },
            { t = "card", rows = spots },
            { t = "card", rows = {
                flag("Mostrar mensaje", "screensaver_show_message"),
                flag("Rotar portada para que encaje", "screensaver_rotate_auto_for_best_fit"),
                { label = "Relleno de los bordes", value = fills[fill] or fill, nav = true, tap = function()
                    save("screensaver_img_background", nexts[fill] or "black")
                    app:refresh()
                end },
            } },
        }
    end
    return page
end

local function addWall()
    local page = { title = "Agregar fondo de pantalla" }
    function page.build(app)
        return {
            { t = "custom", h = 36, draw = function(_, bb, y)
                local x = 103
                for i, tab in ipairs({ { "Fondos", 96 }, { "Portada del libro", 166 }, { "Mis imágenes", 144 } }) do
                    local bx, by, bw = app:x(x), app:px(y), app:px(tab[2])
                    app:round(bb, bx, by, bw, app:px(36), app:px(18), i == 1 and 0x11 or 0xFF)
                    app:text(bb, tab[1], bx + floor(bw / 2), by + app:px(18), 15,
                        { weight = "SemiBold", align = "center", gray = i == 1 and 0xFF or 0x11 })
                    if i > 1 then
                        app:addHit(bx, by, bw, app:px(36), function()
                            setSleep(app, i == 2 and "cover" or "random_image")
                            app:info(i == 2 and "La pantalla de reposo mostrará la portada del libro." or
                                "La pantalla de reposo mostrará imágenes de tu carpeta.")
                        end)
                    end
                    x = x + tab[2] + 10
                end
            end },
            { t = "custom", h = 480, draw = function(_, bb, y)
                for i, wall in ipairs({ "pliegues", "dunas", "cristal", "noche" }) do
                    local col, line = (i - 1) % 2, floor((i - 1) / 2)
                    local x, wy = 71 + col * 270, y + line * 244
                    -- Dos Kindle superpuestos: la versión obscura detrás y la clara delante.
                    device(app, bb, x + 28, wy, 130, 177, 7, 10, function(sx, sy, sw, sh)
                        wallImage(app, bb, wall, true, sx, sy, sw, sh)
                    end)
                    device(app, bb, x, wy + 18, 134, 182, 7, 10, function(sx, sy, sw, sh)
                        wallImage(app, bb, wall, false, sx, sy, sw, sh)
                    end)
                    app:text(bb, WALL_NAMES[wall], app:x(x + 79), app:px(wy + 220), 17, { align = "center" })
                    app:addHit(app:x(x), app:px(wy), app:px(158), app:px(232), function()
                        app:push(wallPreview(wall))
                    end)
                end
            end },
        }
    end
    return page
end

local function wallpaper()
    local page = { title = "Fondo de pantalla" }
    function page.build(app)
        local wall = get("sios_home_wall") or "pliegues"
        local dark = get("sios_home_dark") and true or false
        local last = recentFiles(1)[1]
        local function button(bb, bx, by, bw, label, fn)
            app:round(bb, bx, by, bw, app:px(28), app:px(14), 0x44)
            app:text(bb, label, bx + floor(bw / 2), by + app:px(14), 14, { align = "center", gray = 0xFF })
            app:addHit(bx, by - app:px(8), bw, app:px(44), fn)
        end
        return {
            { t = "custom", h = 414, draw = function(_, bb, y)
                app:round(bb, app:x(24), app:px(y), app:px(584), app:px(414), app:px(28), 0xFF)
                -- Los bordes de los fondos vecinos, como en iOS.
                app:round(bb, app:x(24), app:px(y + 80), app:px(18), app:px(224), app:px(8), 0x8E)
                app:round(bb, app:x(590), app:px(y + 80), app:px(18), app:px(224), app:px(8), 0x8E)
                local mid = floor(app.W / 2)
                app:round(bb, mid - app:px(90), app:px(y + 16), app:px(180), app:px(28), app:px(14), 0xEC)
                app:text(bb, "Establecer como actual", mid, app:px(y + 30), 15, { align = "center" })
                device(app, bb, 119, y + 60, 190, 259, 11, 13, function(sx, sy, sw, sh)
                    local kind = get("screensaver_type")
                    local image = get("screensaver_document_cover")
                    local c = kind == "cover" and last and cover(app, last)
                    if c then
                        app:image(bb, { image = c, image_disposable = false, width = sw, height = sh, keep = true }, sx, sy)
                    elseif kind == "document_cover" and image and image:lower():match("%.png$") then
                        app:image(bb, { file = image, width = sw, height = sh, keep = true }, sx, sy)
                    else
                        app:rect(bb, sx, sy, sw, sh, 0x22)
                    end
                    app:text(bb, os.date("%H:%M"), sx + floor(sw / 2), sy + app:px(40), 36,
                        { weight = "Bold", align = "center", gray = 0xFF })
                    button(bb, sx + app:px(12), sy + sh - app:px(38), sw - app:px(24), "Personalizar",
                        function() app:push(sleepOptions()) end)
                end)
                device(app, bb, 323, y + 60, 190, 259, 11, 13, function(sx, sy, sw, sh)
                    wallImage(app, bb, wall, dark, sx, sy, sw, sh)
                    app:text(bb, os.date("%H:%M"), sx + sw - app:px(10), sy + app:px(14), 11,
                        { weight = "Bold", align = "right", gray = (dark or wall == "noche") and 0xFF or 0x11 })
                    button(bb, sx + app:px(12), sy + sh - app:px(38), sw - app:px(24), "Personalizar",
                        function() app:push(addWall()) end)
                end)
                for i, size in ipairs({ 4, 6, 8, 8, 8, 8 }) do
                    C.disc(bb, mid + app:px((i - 3.5) * 17), app:px(y + 345), app:px(size / 2),
                        i == 4 and 0x00 or 0xAA)
                end
                local bx, by, bw = mid - app:px(150), app:px(y + 366), app:px(300)
                app:round(bb, bx, by, bw, app:px(34), app:px(17), 0x11)
                app:text(bb, "+ Agregar fondo de pantalla nuevo", mid, by + app:px(17), 15,
                    { align = "center", gray = 0xFF })
                app:addHit(bx, by - app:px(6), bw, app:px(46), function() app:push(addWall()) end)
            end },
            { t = "custom", h = 86, draw = function(_, bb, y)
                app:round(bb, app:x(24), app:px(y), app:px(584), app:px(86), app:px(28), 0xC4)
                app:text(bb, "Cambia tu fondo desde la pantalla de reposo", app:x(44), app:px(y + 27), 17,
                    { weight = "Bold" })
                app:text(bb, "Elige qué se ve cuando tu Kindle descansa.", app:x(44), app:px(y + 57), 15,
                    { gray = 0x4A })
                app:addHit(app:x(24), app:px(y), app:px(584), app:px(86), function() app:push(sleepOptions()) end)
            end },
        }
    end
    return page
end

---------------------------------------------------------------- Pantalla y brillo

local REFRESH = { [0] = "Nunca", [1] = "En cada página", [6] = "Cada 6 páginas", [-1] = "En cada capítulo" }

local function refreshRate() return try(function() return (UIManager:getRefreshRate()) end) or 6 end
local function refreshName(r) return REFRESH[r] or ("Cada " .. r .. " páginas") end

local function setRefresh(rate)
    UIManager:setRefreshRate(rate, rate)
end

local function refreshPage()
    local page = { title = "Refresco de pantalla" }
    function page.build(app)
        local now, rows = refreshRate(), {}
        for _, rate in ipairs({ 0, 1, 6, -1 }) do
            rows[#rows + 1] = { label = REFRESH[rate], check = now == rate, tap = function()
                setRefresh(rate)
                app:refresh()
            end }
        end
        rows[#rows + 1] = { label = "Personalizado", nav = true, check = REFRESH[now] == nil or nil,
            value = REFRESH[now] == nil and refreshName(now) or nil, tap = function()
                require("ink/dialogos").value{ title = "Refresco de pantalla",
                    text = "Cada cuántas páginas.", value = max(1, now), min = 1, max = 200,
                    unit = "páginas", fn = function(v)
                        setRefresh(v)
                        app:refresh()
                    end }
            end }
        local function flag(label, key, default)
            local on = get(key)
            if on == nil then on = default end
            return { label = label, switch = on and true or false, tap = function()
                save(key, not on)
                app:refresh()
            end }
        end
        return {
            { t = "card", rows = rows },
            { t = "card", rows = {
                flag("Al cambiar de capítulo", "refresh_on_chapter_boundaries", false),
                flag("En páginas con imágenes", "refresh_on_pages_with_images", true),
                flag("Evitar destellos negros", "avoid_flashing_ui", false),
            } },
            { t = "note", text = "Evitar los destellos negros reduce el parpadeo al abrir menús." },
        }
    end
    return page
end

local function powerd() return Device:getPowerDevice() end

local function brightness()
    return try(function()
        local p = powerd()
        return (p:frontlightIntensity() - p.fl_min) / (p.fl_max - p.fl_min)
    end) or 0
end

local function setBrightness(v)
    try(function()
        local p = powerd()
        local level = floor(p.fl_min + v * (p.fl_max - p.fl_min) + 0.5)
        if level <= p.fl_min then
            p:turnOffFrontlight()
        else
            p:setIntensity(level)
        end
    end)
end

local function hasWarmth() return try(function() return Device:hasNaturalLight() end) or false end

local function warmth() return try(function() return powerd():frontlightWarmth() / 100 end) or 0 end

local function setWarmth(v)
    try(function() powerd():setWarmth(floor(v * 100 + 0.5)) end)
end

local function nightShift()
    local page = { title = "Night Shift", gap = 22 }
    function page.build(app)
        local blocks = {
            { t = "note", text = "Night Shift cambia la luz de tu pantalla volviéndola más cálida después del atardecer, lo cual podría ayudarte a dormir mejor." },
            { t = "card", rows = { menuRow(app, "Por horario", "autowarmth") } },
            { t = "card", rows = { pending("Activar hasta mañana", { switch = false }) } },
        }
        if hasWarmth() then
            blocks[#blocks + 1] = { t = "header", text = "Temperatura de los colores" }
            blocks[#blocks + 1] = { t = "card", rows = { { label = "", h = 90, draw = function(_, bb, y)
                app:text(bb, "Menos cálidos", app:x(44), app:px(y + 27), 17)
                app:text(bb, "Más cálidos", app:x(588), app:px(y + 27), 17, { align = "right" })
                app:slider(bb, app:x(44), app:px(y + 62), app:px(544), warmth(), setWarmth)
            end } } }
        end
        return blocks
    end
    return page
end

local function suspendName()
    local s = get("auto_suspend_timeout_seconds") or 15 * 60
    if s <= 0 then return "Nunca" end
    if s >= 3600 then return ("%d h"):format(floor(s / 3600 + 0.5)) end
    return ("%d minutos"):format(floor(s / 60 + 0.5))
end

local ROTATIONS = { { 0, "Vertical" }, { 1, "Horizontal (derecha)" }, { 2, "Vertical invertida" },
    { 3, "Horizontal (izquierda)" } }

local function rotationName()
    local mode = try(function() return Device.screen:getRotationMode() end) or 0
    for _, r in ipairs(ROTATIONS) do
        if r[1] == mode then return r[2] end
    end
    return ""
end

local function rotationPage()
    return choices("Rotación", ROTATIONS,
        function() return try(function() return Device.screen:getRotationMode() end) or 0 end,
        function(mode, app)
            if mode == (try(function() return Device.screen:getRotationMode() end) or 0) then return end
            leave(app, function() UIManager:broadcastEvent(event("SetRotationMode", mode)) end)
        end,
        "Al girar la pantalla, Ajustes se cierra y vuelves a la biblioteca.")
end

local function display()
    local page = { title = "Pantalla y brillo" }
    function page.build(app)
        return {
            { t = "header", text = "Brillo" },
            { t = "card", rows = {
                { label = "", h = 62, draw = function(_, bb, y)
                    local mid = app:px(y + 31)
                    app:sun(bb, app:x(54), mid, app:px(9))
                    app:sun(bb, app:x(578), mid, app:px(12))
                    app:slider(bb, app:x(79), mid, app:px(474), brightness(), setBrightness)
                end },
                pending("Brillo automático", { switch = false }),
            } },
            { t = "note", text = "El brillo automático todavía no está disponible en este Kindle." },
            { t = "card", rows = {
                { label = "Night Shift", value = "", nav = true, tap = function() app:push(nightShift()) end },
            } },
            { t = "card", rows = {
                menuRow(app, "Bloqueo automático", "autosuspend", { value = suspendName() }),
                pending("Despertar con la funda", { switch = true }),
            } },
            { t = "card", rows = {
                { label = "Refresco de pantalla", value = refreshName(refreshRate()), nav = true,
                    tap = function() app:push(refreshPage()) end },
                { label = "Rotación", value = rotationName(), nav = true,
                    tap = function() app:push(rotationPage()) end },
            } },
        }
    end
    return page
end

---------------------------------------------------------------- Tamaño de iconos

local function iconSize()
    local page = { title = "Tamaño de iconos", gap = 16 }
    function page.build(app)
        local big = get("sios_home_big_icons") and true or false
        local function set(v)
            save("sios_home_big_icons", v)
            app:refresh()
        end
        return {
            { t = "custom", h = 210, draw = function(_, bb, y)
                app:round(bb, app:x(24), app:px(y), app:px(584), app:px(210), app:px(28), 0xFF)
                for i, cols in ipairs({ 5, 3 }) do
                    local x = 120 + (i - 1) * 270
                    app:round(bb, app:x(x), app:px(y + 18), app:px(122), app:px(148), app:px(14), 0x22)
                    app:round(bb, app:x(x + 4), app:px(y + 22), app:px(114), app:px(140), app:px(11), 0xFF)
                    local side, gap = cols == 5 and 18 or 28, cols == 5 and 3 or 7
                    local left = x + (122 - cols * side - (cols - 1) * gap) / 2
                    for n = 0, (cols == 5 and 15 or 8) do
                        app:round(bb, app:x(left + (n % cols) * (side + gap)), app:px(y + 36 + floor(n / cols) * (side + gap)),
                            app:px(side), app:px(side), app:px(side * 0.28), 0x88)
                    end
                    app:text(bb, i == 1 and "Pequeños" or "Grandes", app:x(x + 61), app:px(y + 188), 15,
                        { align = "center" })
                    app:addHit(app:x(x - 20), app:px(y), app:px(162), app:px(210), function() set(i == 2) end)
                end
            end },
            { t = "header", text = "Tamaño de los iconos" },
            { t = "custom", h = 44, draw = function(_, bb, y)
                app:round(bb, app:x(24), app:px(y), app:px(584), app:px(44), app:px(22), 0xC4)
                for i, label in ipairs({ "Pequeños", "Grandes" }) do
                    local x = 27 + (i - 1) * 289
                    local on = (i == 2) == big
                    if on then app:round(bb, app:x(x), app:px(y + 3), app:px(289), app:px(38), app:px(19), 0xFF) end
                    app:text(bb, label, app:x(x + 144), app:px(y + 22), 15,
                        { align = "center", weight = on and "SemiBold" or "Medium" })
                    app:addHit(app:x(x), app:px(y), app:px(289), app:px(44), function() set(i == 2) end)
                end
            end },
        }
    end
    return page
end

---------------------------------------------------------------- Aspecto

local function appearance()
    local page = { title = "Aspecto", gap = 16 }
    function page.build(app)
        local dark = get("sios_home_dark") and true or false
        local wall = get("sios_home_wall") or "pliegues"
        return {
            { t = "header", text = "Aspecto" },
            { t = "custom", h = 281, draw = function(_, bb, y)
                app:round(bb, app:x(24), app:px(y), app:px(584), app:px(281), app:px(28), 0xFF)
                for i, label in ipairs({ "Claro", "Obscuro" }) do
                    local x = 191 + (i - 1) * 150
                    local night = i == 2
                    device(app, bb, x, y + 15, 100, 137, 6, 7, function(sx, sy, sw, sh)
                        wallImage(app, bb, wall, night, sx, sy, sw, sh)
                        app:text(bb, os.date("%H:%M"), sx + floor(sw / 2), sy + app:px(16), 13,
                            { weight = "Bold", align = "center", gray = night and 0xFF or 0x11 })
                    end)
                    local mid = app:x(x + 50)
                    app:text(bb, label, mid, app:px(y + 173), 17, { align = "center" })
                    local cy = app:px(y + 202)
                    if dark == night then
                        C.disc(bb, mid, cy, app:px(9.5), 0x11)
                        app:glyph(bb, { { 5, 12.5 }, { 9.5, 17 }, { 19, 7 } }, mid - app:px(6.5), cy - app:px(6.5),
                            13, 3.2, 0xFF)
                    else
                        C.arc(bb, mid, cy, app:px(8.5), app:px(2), 0, 360, 0x8E)
                    end
                    app:addHit(app:x(x - 10), app:px(y + 10), app:px(120), app:px(206), function()
                        save("sios_home_dark", night)
                        app:refresh()
                    end)
                end
                app:rect(bb, app:x(44), app:px(y + 228), app:px(544), max(1, app:px(1)), 0xCC)
                app:paintRows(bb, { pending("Automático", { switch = false }) }, y + 229)
            end },
            { t = "note", text = "Por ahora Claro y Obscuro cambian el inicio de iNK y sus fondos." },
            { t = "card", rows = { { label = "Liquid Glass", switch = get("ink_liquid_glass") and true or false,
                tap = function()
                    save("ink_liquid_glass", not get("ink_liquid_glass"))
                    app:refresh()
                end } } },
            { t = "note", text = "Activado: las hojas y menús del inicio desenfocan lo que tienen detrás, con transparencia moderada. Desactivado: Transparencia reducida, un fondo liso sin desenfoque. Liquid Glass usa más memoria y puede hacer más lento el sistema." },
            { t = "card", rows = {
                pending("Tamaño del texto", { nav = true }),
                pending("Negritas", { switch = false }),
            } },
            { t = "card", rows = { { label = "Tamaño de iconos", nav = true,
                value = get("sios_home_big_icons") and "Grandes" or "Pequeños",
                tap = function() app:push(iconSize()) end } } },
            { t = "card", rows = { menuRow(app, "Tamaño de pantalla", "screen_dpi") } },
            { t = "note", text = "Aumentado muestra controles más grandes y Predeterminado permite ver más elementos en pantalla." },
        }
    end
    return page
end

---------------------------------------------------------------- Tocar

local function itemSwitch(app, label, id, invert)
    local item = menuItem(id)
    if not item then return pending(label, { switch = false }) end
    local on = itemChecked(item) and true or false
    if invert then on = not on end
    return { label = label, switch = on, tap = function()
        runItem(app, item)
        app:refresh()
    end }
end

local function touch()
    local page = { title = "Tocar" }
    function page.build(app)
        return {
            { t = "card", rows = { menuRow(app, "Gestos en las esquinas", "gesture_manager") } },
            { t = "note", text = "Elige qué ocurre al tocar cada una de las cuatro esquinas de la pantalla." },
            { t = "card", rows = { menuRow(app, "Ver mapa de gestos…", "gesture_overview") } },
            { t = "card", rows = { pending("Deslizar por los bordes", { switch = true }) } },
            { t = "note", text = "Desliza por el borde izquierdo para ajustar el brillo y por el derecho para ajustar la calidez." },
            { t = "card", rows = { menuRow(app, "Duración de la pulsación", "gesture_intervals") } },
            { t = "card", rows = { menuRow(app, "Adaptaciones táctiles", "taps_and_gestures") } },
            { t = "card", rows = { itemSwitch(app, "Doble toque", "screen_disable_double_tap", true) } },
            { t = "note", text = "Toca dos veces para saltar varias páginas. Al desactivarlo, cada toque responde antes." },
            { t = "card", rows = { pending("Gestos con dos dedos", { switch = true }) } },
            { t = "card", rows = { itemSwitch(app, "Ignorar pulsación larga en las esquinas", "ignore_hold_corners") } },
            { t = "note", text = "Evita que se active una acción mientras sostienes el Kindle." },
            { t = "card", rows = { pending("Zonas para pasar página", { value = "Predeterminadas", nav = true }) } },
            { t = "note", text = "Se ajustan desde un libro abierto." },
            { t = "card", rows = { pending("Botones del lector", { value = "Arriba o abajo", nav = true }) } },
            { t = "card", rows = { pending("Preferir acciones de un solo toque", { switch = false }) } },
        }
    end
    return page
end

---------------------------------------------------------------- Apps

local function apps(filter)
    local page = { title = "Apps" }
    local list = pluginItems()
    page.buscar = { label = "Buscar", fn = function()
        ask("Buscar apps", filter, function(text)
            filter = text ~= "" and text or nil
            page.app:current().scroll = 0
            page.app:refresh("full")
        end)
    end }
    function page.build(app)
        page.app = app
        local rows = {}
        for _, item in ipairs(list) do
            if not filter or item.text:lower():find(filter:lower(), 1, true) then
                local on = try(item.checked_func) and true or false
                rows[#rows + 1] = { label = item.text, value = on and "Sí" or "No", nav = true,
                    off = item.enabled_func and try(item.enabled_func) == false, tap = function()
                        confirm((on and "¿Desactivar «" or "¿Activar «") .. item.text .. "»?",
                            on and "Desactivar" or "Activar", function()
                                item.callback()
                                app:refresh()
                            end, "El cambio se aplica al reiniciar KOReader.")
                    end }
            end
        end
        if #rows == 0 then rows[1] = pending("Sin resultados") end
        local blocks = { { t = "card", rows = rows } }
        if not filter then
            blocks[2] = { t = "card", rows = { menuRow(app, "Parches", "patch_management") } }
        end
        return blocks
    end
    return page
end

---------------------------------------------------------------- Wi-Fi

local WIFI_OFF = { { 0, "Nunca" }, { 5, "5 minutos" }, { 10, "10 minutos" }, { 15, "15 minutos" },
    { 30, "30 minutos" } }

local function wifiOffName()
    local now = require("ink/wifi_auto").minutes()
    for _, o in ipairs(WIFI_OFF) do
        if o[1] == now then return o[2] end
    end
    return ("%d minutos"):format(now)
end

local function wifiOffPage()
    local auto = require("ink/wifi_auto")
    return choices("Apagar sin uso", WIFI_OFF, auto.minutes,
        function(minutes)
            save(auto.KEY, minutes)
            auto.start()
        end,
        "El Wi-Fi se apaga tras ese tiempo sin tráfico. Mientras sincroniza o descarga, la cuenta vuelve a empezar.")
end

local function wifi()
    local page = { title = "Wi-Fi", gap = 18 }
    function page.build(app)
        local on, name = wifiOn(), ssid()
        local rows = { { label = "Wi-Fi", switch = on, tap = function() setWifi(app, not on) end } }
        if name then
            rows[#rows + 1] = { label = name, sub = "Conectado", check_left = true, check = true,
                tap = function() openMenu(app, "network_info", "Red") end }
        end
        return {
            { t = "intro", icon = "g_wi_fi", title = "Wi-Fi", rows = rows,
                text = "Conéctate a Wi-Fi, encuentra redes disponibles y administra la configuración para conectarte a redes cercanas." },
            { t = "header", text = "Otras redes" },
            { t = "card", rows = { { label = "Otra…", nav = true, tap = function()
                local nm = network()
                if not wifiOn() then return setWifi(app, true) end
                nm:reconnectOrShowNetworkMenu(function() app:refresh() end, true)
            end } } },
            { t = "card", rows = { menuRow(app, "Preguntar al conectar", "network_before_wifi_action") } },
            { t = "note", text = "Elige qué hace el Kindle cuando algo necesita conexión." },
            { t = "card", rows = { { label = "Apagar sin uso", value = wifiOffName(), nav = true,
                tap = function() app:push(wifiOffPage()) end } } },
            { t = "note", text = "Ahorra batería apagando el Wi-Fi cuando ya no se está usando." },
        }
    end
    return page
end

---------------------------------------------------------------- Cómics y manga

local comics
local function comicsChoice()
    local C = require("ink/comics")
    return choices("Abrir con", { { "meguru", "Meguru" }, { "koreader", "Lector de KOReader" } },
        C.opensWith, function(v) C.setOpensWith(v) end,
        "Vale para los archivos .cbz. Lo que viene de un servidor (Kavita, Suwayomi, Komga) siempre se abre con Meguru.")
end

function comics()
    local page = { title = "Cómics y manga" }
    function page.build(app)
        local C = require("ink/comics")
        local function switches(list)
            local rows = {}
            for _, s in ipairs(list) do
                rows[#rows + 1] = { label = s.label, switch = s.get(), tap = function() s.flip() app:refresh() end }
            end
            return rows
        end
        local reading, servers = C.switches()
        local blocks = {
            { t = "intro", icon = "lectura", title = "Cómics y manga",
                text = "Elige con qué lector abrir tus cómics y manga, y ajusta Meguru." },
            { t = "card", rows = { { label = "Abrir con", value = C.label(C.opensWith()), nav = true,
                tap = function() app:push(comicsChoice()) end } } },
            { t = "note", text = "El lector elegido se usa al abrir un .cbz desde Libros, Archivos o Manga." },
            { t = "header", text = "Lectura" },
            { t = "card", rows = switches(reading) },
            { t = "header", text = "Servidores" },
            { t = "card", rows = {
                { label = "Carpeta principal", value = C.markerDir():match("([^/]+)/*$") or C.markerDir(), nav = true,
                    tap = function() C.chooseMarkerDir(function() app:refresh() end) end } } },
            { t = "card", rows = switches(servers) },
            { t = "note", text = "Siguiente en la serie, barra de estado y recordar ajustes por serie están en el menú del lector, con un libro abierto." },
        }
        return blocks
    end
    return page
end


---------------------------------------------------------------- General

local function versionPage(from)
    return { title = "Versión de KOReader", build = function()
        return {
            { t = "header", text = "Versión de KOReader" },
            { t = "card", rows = { { label = "KOReader " .. tostring(koreaderVersion()):gsub("^v", ""),
                sub = "Esta es la versión instalada en tu Kindle.", h = 76 } } },
            { t = "card", rows = { { label = "iNK", value = inkVersion(from) } } },
        }
    end }
end

local function about()
    local page = { title = "Información" }
    local books, series
    local dicts = #dictionaries()
    function page.build(app)
        if books == nil then
            books = countBooks(get("home_dir") or "/mnt/us/documents") or false
            series = countFolders(mangaDir()) or false
        end
        local d = disk()
        local name = get("sios_user_name") or "Mi Kindle"
        local plugins = 0
        for _, item in ipairs(pluginItems()) do
            if try(item.checked_func) then plugins = plugins + 1 end
        end
        local function row(label, value) return { label = label, value = tostring(value) } end
        return {
            { t = "card", rows = {
                { label = "Nombre", value = name, nav = true, tap = function()
                    ask("Nombre", get("sios_user_name"), function(text)
                        save("sios_user_name", text ~= "" and text or nil)
                        app:refresh()
                    end)
                end },
                { label = "Versión de KOReader", value = koreaderVersion(), nav = true,
                    tap = function() app:push(versionPage(app)) end },
                row("Nombre del modelo", Device:isKindle() and "Kindle" or "—"),
                row("Número de modelo", Device.model or "—"),
                row("Número de serie", serial() or "—"),
            } },
            { t = "card", rows = { row("iNK", "Versión " .. inkVersion(app)) } },
            { t = "card", rows = {
                row("Libros", books or "—"),
                row("Mangas", series and (series .. (series == 1 and " serie" or " series")) or "—"),
                row("Diccionarios", dicts),
                row("Apps", plugins),
                row("Capacidad", bytes(d.total)),
                row("Disponible", bytes(d.available)),
            } },
        }
    end
    return page
end

local function storage()
    return { title = "Almacenamiento", build = function()
        local d = disk()
        return { { t = "card", rows = {
            { label = "Capacidad", value = bytes(d.total) },
            { label = "En uso", value = bytes(d.used) },
            { label = "Disponible", value = bytes(d.available) },
        } } }
    end }
end

local function dictionaryPage()
    local page = { title = "Diccionario" }
    local list = dictionaries()
    function page.build(app)
        local disabled = get("dicts_disabled") or {}
        local rows = {}
        for _, d in ipairs(list) do
            local about_text = d.about and (d.about:gsub("<[^>]->", " "))
            rows[#rows + 1] = { label = d.name, sub = about_text, h = 62, check_left = true,
                check = not disabled[d.file], tap = function()
                    disabled[d.file] = (not disabled[d.file]) or nil
                    save("dicts_disabled", disabled)
                    try(function()
                        local dictionary = fileManager().dictionary
                        dictionary.dicts_disabled = disabled
                        dictionary:updateSdcvDictNamesOptions()
                    end)
                    app:refresh()
                end }
        end
        if #rows == 0 then rows[1] = pending("No hay diccionarios instalados") end
        return { { t = "card", rows = rows },
            { t = "card", rows = { menuRow(app, "Más ajustes de diccionario", "dictionary_settings") } } }
    end
    return page
end

local function dateTime()
    local page = { title = "Fecha y hora" }
    function page.build(app)
        local twelve = G_reader_settings:isTrue("twelve_hour_clock")
        return {
            { t = "card", rows = { { label = "Reloj de 24 horas", switch = not twelve, tap = function()
                G_reader_settings:flipNilOrFalse("twelve_hour_clock")
                UIManager:broadcastEvent(event("TimeFormatChanged"))
                app:refresh()
            end } } },
            { t = "card", rows = {
                pending("Establecer zona horaria automáticamente", { switch = true }),
                pending("Zona horaria", { value = os.date("%Z") }),
            } },
            { t = "note", text = "La zona horaria se elige en los ajustes del propio Kindle." },
            { t = "card", rows = {
                menuRow(app, "Sincronizar hora por Internet", "synchronize_time"),
                menuRow(app, "Establecer hora manualmente", "time"),
            } },
        }
    end
    return page
end

local function region()
    local page = { title = "Idioma y región" }
    function page.build(app)
        local language = try(function()
            local Language = require("ui/language")
            return Language:getLanguageName(get("language") or "en")
        end) or get("language")
        local units = { mm = "Métrico", ["in"] = "Imperial", px = "Píxeles" }
        return {
            { t = "header", text = "Idiomas preferidos" },
            { t = "card", rows = { menuRow(app, language or "Idioma", "language") } },
            { t = "note", text = "Al cambiar el idioma, KOReader se reinicia." },
            { t = "card", rows = {
                pending("Región", { nav = true }),
                pending("Calendario", { value = "Gregoriano", nav = true }),
                pending("Temperatura", { value = "°C", nav = true }),
                menuRow(app, "Sistema de medición", "units", { value = units[get("dimension_units") or "mm"] }),
                pending("Primer día de la semana", { value = "Lunes", nav = true }),
                pending("Formato de fecha", { nav = true }),
            } },
        }
    end
    return page
end

local function fonts()
    local page = { title = "Tipos de letra" }
    local names = {}
    try(function()
        local seen = {}
        for _, file in ipairs(require("fontlist"):getFontList()) do
            local name = basename(file):gsub("%.[%w]+$", "")
            if not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end
        table.sort(names)
    end)
    function page.build()
        local rows = {}
        for _, name in ipairs(names) do rows[#rows + 1] = { label = name } end
        if #rows == 0 then rows[1] = pending("No se pudo leer la lista") end
        return { { t = "note", text = "Letras instaladas. La de un libro se elige al leerlo." }, { t = "card", rows = rows } }
    end
    return page
end

local function folders()
    local page = { title = "Carpetas de la biblioteca" }
    function page.build(app)
        local home, manga = get("home_dir"), mangaDir()
        return {
            { t = "card", rows = {
                { label = "Libros", value = home and basename(home) or "Sin elegir", nav = true, tap = function()
                    pickFolder(home, function(path)
                        save("home_dir", path)
                        app:refresh()
                    end)
                end },
                { label = "Mangas", value = manga and basename(manga) or "Sin elegir", nav = true, tap = function()
                    pickFolder(manga or home, function(path)
                        save("sios_manga_dir", path)
                        app:refresh()
                    end)
                end },
            } },
        }
    end
    return page
end

local function usb(app)
    if try(function() return Device:canToggleMassStorage() end) then
        leave(app, function() UIManager:broadcastEvent(event("RequestUSBMS")) end)
    else
        app:info("Conecta el cable USB al computador y acepta el aviso del Kindle.")
    end
end

local function sshState()
    local fm = fileManager()
    if not (fm and fm.SSH) then return nil end
    local running = try(function() return fm.SSH:isRunning() end)
    if running == nil then return nil end
    return running and "Activado" or "Desactivado"
end

local function sshRow(app, icon)
    local row = menuRow(app, "SSH", "ssh", { icon = icon })
    row.value = sshState()
    return row
end

local LEGAL = "KOReader es software libre (licencia AGPL 3.0).\n\niNK usa la letra Inter (licencia SIL OFL 1.1).\n\niNK no está afiliado a Apple ni a Amazon."

local function general()
    local page = { title = "General" }
    function page.build(app)
        local function nav(label, icon, fn) return { label = label, icon = icon, nav = true, tap = fn } end
        local function to(make) return function() app:push(make()) end end
        local ota = menuItem("ota_update")
        return {
            { t = "intro", icon = "g_general", title = "General",
                text = "Administra tu configuración y tus preferencias generales para el Kindle, como las actualizaciones de software, el idioma del dispositivo, el diccionario y más." },
            { t = "card", rows = {
                nav("Información", "informacion", to(about)),
                { label = "Actualización de software", icon = "actualizacion_de_software", nav = true,
                    off = ota == nil, tap = function() openMenu(app, "ota_update", "Actualización de software") end },
                { label = "Buscar actualización de iNK OS 27", icon = "actualizacion_de_software", nav = true,
                    value = inkVersion(app), tap = function()
                        local ok, err = pcall(function() require("ink/actualizador").run(app.plugin_dir) end)
                        if not ok then app:info("No se pudo buscar: " .. tostring(err)) end
                    end },
                nav("Almacenamiento del Kindle", "almacenamiento_del_kindle", to(storage)),
            } },
            { t = "card", rows = {
                nav("Diccionario", "diccionario", to(dictionaryPage)),
                nav("Fecha y hora", "fecha_y_hora", to(dateTime)),
                nav("Idioma y región", "idioma_y_region", to(region)),
                menuRow(app, "Teclado", "keyboard_layout", { icon = "teclado" }),
                nav("Tipos de letra", "tipos_de_letra", to(fonts)),
            } },
            { t = "card", rows = {
                menuRow(app, "Captura de pantalla", "screenshot", { icon = "captura_de_pantalla" }),
                nav("Carpetas de la biblioteca", "carpetas_de_la_biblioteca", to(folders)),
                nav("Transferir por USB", "transferir_por_usb", function() usb(app) end),
                sshRow(app, "ssh"),
            } },
            { t = "card", rows = { { label = "Precargar pantallas", nav = true, tap = function()
                local home = require("ink/inicio").current
                if home and home.preheat then
                    app:close()
                    require("ui/uimanager"):nextTick(function() home:preheat() end)
                else
                    app:info("Abre el inicio de iNK y vuelve a intentarlo.")
                end
            end } } },
            { t = "note", text = "Arma por adelantado todas las pantallas con una pantalla de carga, para que después se abran más rápido. Se hace sola tras instalar o actualizar iNK." },
            { t = "card", rows = {
                { label = "Registro de diagnóstico", icon = "informacion",
                    switch = require("ink/registro").enabled(), tap = function()
                        local R = require("ink/registro")
                        R.set(not R.enabled())
                        app:refresh()
                    end },
            } },
            { t = "note", text = "Anota en koreader/ink_registro.log qué tarda y qué falla, para encontrar lo lento. No guarda textos de tus libros. Se ve conectando el Kindle por USB." },
            { t = "card", rows = {
                nav("Disposiciones legales y licencias", "disposiciones_legales_y_licencias",
                    function() app:info(LEGAL) end),
            } },
            { t = "card", rows = {
                pending("Transferir o restablecer Kindle", { icon = "transferir_o_restablecer_kindle", nav = true }),
            } },
            { t = "card", rows = { { label = "Apagar", tap = function()
                confirm("¿Apagar el Kindle?", "Apagar", function() UIManager:askForPowerOff() end)
            end } } },
        }
    end
    return page
end

---------------------------------------------------------------- Portada de Ajustes

local function root()
    local page = { title = "Configuración" }
    local recent

    -- Lo que se puede buscar: nombre y página a la que lleva.
    local INDEX = {
        { "Wi-Fi", wifi }, { "Información", about }, { "Almacenamiento", storage }, { "Diccionario", dictionaryPage },
        { "Fecha y hora", dateTime }, { "Reloj de 24 horas", dateTime }, { "Idioma y región", region },
        { "Tipos de letra", fonts }, { "Carpetas de la biblioteca", folders }, { "General", general },
        { "Aspecto", appearance }, { "Modo obscuro", appearance }, { "Tamaño de iconos", iconSize }, { "Pantalla y brillo", display },
        { "Brillo", display }, { "Night Shift", nightShift }, { "Bloqueo automático", display },
        { "Refresco de pantalla", refreshPage }, { "Rotación", rotationPage }, { "Tocar", touch },
        { "Gestos", touch }, { "Doble toque", touch }, { "Fondo de pantalla", wallpaper },
        { "Pantalla de reposo", sleepOptions }, { "Apps", apps },
    }

    local function search(app)
        ask("Buscar en Configuración", "", function(text)
            if text == "" then return end
            local needle = text:lower()
            app:push({ title = "Resultados", build = function()
                local rows = {}
                for _, e in ipairs(INDEX) do
                    if e[1]:lower():find(needle, 1, true) then
                        rows[#rows + 1] = { label = e[1], nav = true, tap = function() app:push(e[2]()) end }
                    end
                end
                if #rows == 0 then rows[1] = pending("Sin resultados para “" .. text .. "”") end
                return { { t = "card", rows = rows } }
            end })
        end)
    end

    page.buscar = { label = "Buscar", fn = function() search(page.app) end }

    function page.build(app)
        page.app = app
        recent = recent or recentFiles(2)
        local level, charging = battery()
        local function nav(label, icon, fn, value)
            return { label = label, icon = icon, nav = true, tap = fn, value = value }
        end
        local function to(make) return function() app:push(make()) end end

        local profile = { label = "", h = 90, draw = function(_, bb, y)
            local d = app:px(60)
            app:image(bb, { file = app.plugin_dir .. "iconos/ajustes/g_perfil.png", width = d, height = d,
                alpha = true, keep = true }, app:x(44), app:px(y + 15))
            app:text(bb, get("sios_user_name") or "Mi Kindle", app:x(116), app:px(y + 34), 20,
                { weight = "Bold", max = 430 })
            app:text(bb, "Mi Kindle, almacenamiento y más", app:x(116), app:px(y + 60), 13, { gray = 0x4A })
            app:chevron(bb, app:x(588), app:px(y + 45), 17)
            app:rect(bb, app:x(116), app:px(y + 90) - 1, app:x(588) - app:x(116), max(1, app:px(1)), 0xCC)
            app:addHit(app:x(24), app:px(y), app:px(584), app:px(90), to(about))
        end }
        local readings = { label = "", h = 64, draw = function(_, bb, y)
            local cy = app:px(y + 32)
            for i = 1, 2 do
                local file = recent[i]
                roundCover(app, bb, file and cover(app, file), app:x(i == 1 and 62 or 86), cy, app:px(16))
            end
            app:text(bb, "Mis lecturas", app:x(116), cy, 17)
            app:chevron(bb, app:x(588), cy, 17)
            app:addHit(app:x(24), app:px(y), app:px(584), app:px(64), function()
                leave(app, function(fm) fm:handleEvent(event("ShowHist")) end)
            end)
        end }

        -- Modo de vuelo: apaga el Wi-Fi y recuerda si hay que volver a encenderlo.
        local flight = get("sios_flight") and not wifiOn() or false
        local blocks = {
            { t = "card", rows = { profile, readings } },
            { t = "card", rows = {
                { label = "Modo de vuelo", icon = "modo_de_vuelo", switch = flight, tap = function()
                    if flight then
                        save("sios_flight", nil)
                        if get("sios_flight_wifi") then setWifi(app, true) end
                    else
                        save("sios_flight", true)
                        save("sios_flight_wifi", wifiOn())
                        if wifiOn() then setWifi(app, false) end
                    end
                    app:refresh()
                end },
                nav("Wi-Fi", "wi_fi", to(wifi), ssid() or (wifiOn() and "Sin conexión" or "Desactivado")),
                sshRow(app, "ssh"),
                nav("Transferir por USB", "transferir_por_usb", function() usb(app) end),
                nav("Batería", "bateria", function()
                    app:info("Batería: " .. (level and (level .. " %") or "—") ..
                        (charging and "\nCargando." or ""))
                end, level and (level .. " %") or "—"),
            } },
            { t = "card", rows = {
                nav("General", "general", to(general)),
                nav("Aspecto", "aspecto", to(appearance)),
                nav("Pantalla y brillo", "pantalla_y_brillo", to(display)),
                menuRow(app, "Lectura", "document", { icon = "lectura" }),
                nav("Cómics y manga", "lectura", to(comics)),
                nav("Tocar", "tocar", to(touch)),
                nav("Fondo de pantalla", "fondo_de_pantalla", to(wallpaper)),
                nav("Apps", "apps", function() app:push(apps()) end),
            } },
        }
        if not require("ink/comics").available() then
            local rows = blocks[#blocks].rows
            for i = #rows, 1, -1 do
                if rows[i].label == "Cómics y manga" then table.remove(rows, i) end
            end
        end
        return blocks
    end
    return page
end

P.root = root
P.comics = function() return comics() end
P.menuPage = menuPage

return P
