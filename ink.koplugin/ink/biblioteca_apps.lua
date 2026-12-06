-- Última página del inicio, a la derecha: los complementos de KOReader que se
-- pueden abrir, en carpetas, como la biblioteca de apps de iOS.

local logger = require("logger")

local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil

local M = {}

M.CATEGORIES = { "Lectura", "En línea", "Utilidades", "Sistema", "Otros" }

-- nombre del complemento -> { categoría, icono }
M.KNOWN = {
    statistics = { 1, "barras" }, vocabbuilder = { 1, "libro" }, readtimer = { 1, "reloj" },
    bookshortcuts = { 1, "libro" }, exporter = { 1, "texto" }, japanese = { 1, "texto" },
    opds = { 2, "globo" }, newsdownloader = { 2, "noticias" }, wallabag = { 2, "noticias" },
    calibre = { 2, "sincronizar" }, cloudstorage = { 2, "nube" }, kosync = { 2, "sincronizar" },
    terminal = { 3, "terminal" }, SSH = { 3, "terminal" }, texteditor = { 3, "texto" },
    qrclipboard = { 3, "pieza" }, archiveviewer = { 3, "pieza" }, movetoarchive = { 3, "pieza" },
    profiles = { 4, "engranaje" }, gestures = { 4, "engranaje" }, hotkeys = { 4, "engranaje" },
    autosuspend = { 4, "reloj" }, autowarmth = { 4, "engranaje" }, autodim = { 4, "engranaje" },
    autoturn = { 4, "reloj" }, batterystat = { 4, "barras" }, systemstat = { 4, "barras" },
    timesync = { 4, "sincronizar" },
    -- Complementos de terceros y los que faltaban.
    meguru = { 1, "comic" }, rakuyomi = { 1, "comic" }, readingnow = { 1, "libro" },
    perceptionexpander = { 1, "ojo" }, kindlemtp = { 3, "usb" }, httpinspector = { 3, "terminal" },
    hello = { 3, "pieza" }, customisablesleepscreen = { 4, "luna" }, coverimage = { 4, "imagen" },
    keepalive = { 4, "reloj" }, externalkeyboard = { 4, "teclado" }, docsettingtweak = { 4, "engranaje" },
}

local function textOf(item)
    local text = item.text
    if not text and item.text_func then
        local ok, t = pcall(item.text_func)
        text = ok and t or nil
    end
    return type(text) == "string" and (text:gsub("%s*%b()%s*$", "")) or nil
end

-- Se puede abrir si lleva a una pantalla o a un submenú (un interruptor no).
function M.openable(item)
    if type(item) ~= "table" then return false end
    if item.sub_item_table or item.sub_item_table_func then return true end
    return item.callback ~= nil and item.checked_func == nil and item.checked == nil
end

-- `plugins`: lista de complementos activos; `host`: la biblioteca de KOReader.
function M.collect(plugins, host)
    local apps = {}
    for _, plugin in ipairs(plugins or {}) do
        local name = plugin.name
        local instance = name and name ~= "ink" and host[name]
        if instance and type(instance.addToMainMenu) == "function" then
            local items = {}
            local ok, err = pcall(instance.addToMainMenu, instance, items)
            if not ok then logger.warn("iNK apps:", name, err) end
            local keys = {}
            for key in pairs(items) do keys[#keys + 1] = tostring(key) end
            table.sort(keys)
            for _, key in ipairs(keys) do
                local item = items[key]
                local title = M.openable(item) and textOf(item)
                if title and title ~= "" then
                    local known = M.KNOWN[name] or { 5, "pieza" }
                    apps[#apps + 1] = { title = title, item = item, plugin = name,
                        category = known[1], icon = known[2] }
                end
            end
        end
    end
    table.sort(apps, function(a, b) return a.title:lower() < b.title:lower() end)
    return apps
end

-- Meguru no trae pantalla propia: sus opciones viven en Ajustes > Cómics y manga.
function M.addOwn(apps, plugin_dir)
    local ok, comics = pcall(require, "ink/comics")
    if not (ok and comics.available()) then return end
    for _, app in ipairs(apps) do
        if app.plugin == "meguru" then return end
    end
    apps[#apps + 1] = { title = "Meguru", plugin = "meguru", category = 1, icon = "comic",
        item = { callback = function() require("ink/ajustes").show(plugin_dir, "comics") end } }
    table.sort(apps, function(a, b) return a.title:lower() < b.title:lower() end)
end

function M.folders(apps)
    local out = {}
    for i, name in ipairs(M.CATEGORIES) do
        local list = {}
        for _, app in ipairs(apps) do
            if app.category == i then list[#list + 1] = app end
        end
        if #list > 0 then out[#out + 1] = { name = name, apps = list } end
    end
    return out
end

-- Lo que algunas funciones de menú esperan recibir.
local function noop() end
local function menuStub()
    return { updateItems = noop, closeMenu = noop, onClose = noop, handleEvent = noop,
        item_table_stack = {}, item_table = {}, page = 1 }
end

-- Abre como lo haría el menú de KOReader: la función, o sus entradas.
function M.open(app)
    local UIManager = require("ui/uimanager")
    local item = app.item
    if item.enabled == false or (item.enabled_func and not item.enabled_func()) then
        UIManager:show(require("ui/widget/infomessage"):new{ text = app.title .. " no está disponible ahora." })
        return
    end
    local sub = item.sub_item_table or (item.sub_item_table_func and item.sub_item_table_func())
    if not sub then return item.callback(menuStub()) end
    local Screen = require("device").screen
    local tab = { icon = "appbar.tools" }
    for i, entry in ipairs(sub) do tab[i] = entry end
    local box = require("ui/widget/container/centercontainer"):new{ ignore = "height", dimen = Screen:getSize() }
    local menu = require("ui/widget/touchmenu"):new{ width = Screen:getWidth(), tab_item_table = { tab }, show_parent = box }
    menu.close_callback = function() UIManager:close(box) end
    box[1] = menu
    UIManager:show(box)
end

return setmetatable(M, { __call = function(_, Home)

local Blitbuffer = require("ffi/blitbuffer")
local UIManager = require("ui/uimanager")

-- La lista de apps se arma una vez por sesión: recorrer todos los plugins y sus
-- menús en cada pantalla era lo más lento de la biblioteca de apps.
function Home:loadApps()
    if M.cache then return M.cache end
    local apps = {}
    local ok, err = pcall(function()
        local host = require("apps/filemanager/filemanager").instance
        if not host then return end
        apps = M.collect((require("pluginloader"):loadPlugins()), host)
        M.addOwn(apps, self.plugin_dir)
        if #apps > 0 then M.cache = apps end
    end)
    if not ok then logger.warn("iNK apps:", err) end
    return apps
end

function Home:appIcon(bb, app, x, y, side)
    local d = self:px(side)
    local light = self.icons == "claro"
    local shade = light and ({ 0xE6, 0xDC, 0xF2, 0xD0, 0xDC })[app.category]
        or ({ 0x33, 0x55, 0x11, 0x66, 0x44 })[app.category]
    local g = floor(d * 0.6)
    require("ink/originales").keep(Blitbuffer, bb, x, y, d, d, function(target, tx, ty)
        if app.plugin == "meguru" then
            -- Icono de Meguru: su nombre sobre un fondo liso (negro u blanco).
            self:fill(target, tx, ty, d, d, floor(d * 0.23), light and 0xF2 or 0x00)
            local w = floor(d * 0.78)
            local h = floor(w * 0.375 + 0.5)
            self:image(target, { file = self.plugin_dir .. "iconos/appsbib/" .. (light and "meguru_claro" or "meguru") .. ".png",
                width = w, height = h, alpha = true }, tx + floor((d - w) / 2), ty + floor((d - h) / 2))
            return
        end
        self:fill(target, tx, ty, d, d, floor(d * 0.23), shade or (light and 0xDC or 0x44))
        require("ink/glass").stampCached(target, Blitbuffer, tx + floor((d - g) / 2), ty + floor((d - g) / 2), g, g,
            light and 0x11 or 0xFF, app.icon, function(tmp)
                self:image(tmp, { file = self.plugin_dir .. "iconos/appsbib/" .. app.icon .. ".svg",
                    width = g, height = g, alpha = true }, 0, 0)
            end)
    end)
end

function Home:openApp(app)
    self.overlay = nil
    self:composeOverlay()
    UIManager:setDirty(self, "ui")
    UIManager:nextTick(function()
        local ok, err = pcall(function()
            local host = require("apps/filemanager/filemanager").instance
            local path = host and host.file_chooser and host.file_chooser.path
            M.open(app)
            -- Si la app cambió la carpeta de la biblioteca, hay que verla.
            if path and host.file_chooser.path ~= path then self:onCloseHome() end
        end)
        if not ok then
            require("ink/guard").record("app " .. app.plugin, err)
            UIManager:show(require("ui/widget/infomessage"):new{ text = "No se pudo abrir " .. app.title .. "." })
        end
    end)
end

function Home:openFolder(title, apps)
    self.folder = { title = title, apps = apps, page = 1 }
    self:setOverlay("folder")
end

function Home:turnFolder(d)
    local pages = max(1, ceil(#self.folder.apps / 9))
    local n = max(1, min(pages, self.folder.page + d))
    if n == self.folder.page then return end
    self.folder.page = n
    self:setOverlay("folder")
end

function Home:scrollLibrary(d)
    local pages = max(1, ceil(#(self.library or {}) / 4))
    local n = max(1, min(pages, (self.library_page or 1) + d))
    if n == (self.library_page or 1) then return end
    self.library_page = n
    self:rebuild()
end

function Home:paintLibrary(bb)
    local t = self:theme()
    local apps = self:loadApps()
    self.library = M.folders(apps)
    -- Buscar: lleva a la lista alfabética.
    local sx, sy, sw, sh = self:x(40), self:px(76), self:px(552), self:px(52)
    self:glass(bb, sx, sy, sw, sh, sh / 2, 0.8)
    local label = "Biblioteca de apps"
    local tw = self:textWidth(label, 17, "Medium")
    local start = sx + floor((sw - tw - self:px(30)) / 2)
    local g = self:px(20)
    require("ink/glass").stampCached(bb, Blitbuffer, start, sy + floor((sh - g) / 2), g, g, t.ink, "lupa", function(tmp)
        self:image(tmp, { file = self.plugin_dir .. "iconos/appsbib/lupa.svg", width = g, height = g, alpha = true }, 0, 0)
    end)
    self:text(bb, label, start + self:px(30), sy + floor(sh / 2), 17, { weight = "Medium" })
    self:hit(self.hits, sx, sy, sw, sh, function() self:openFolder("Todas las apps", apps) end)

    local pages = max(1, ceil(#self.library / 4))
    self.library_page = max(1, min(pages, self.library_page or 1))
    local gray = self:labelGray(bb)
    for slot = 1, 4 do
        local folder = self.library[(self.library_page - 1) * 4 + slot]
        if folder then
            local x = 40 + ((slot - 1) % 2) * 290
            local y = 148 + floor((slot - 1) / 2) * 298
            self:glass(bb, self:x(x), self:px(y), self:px(262), self:px(262), self:px(48), 0.72)
            local many = #folder.apps > 4
            for i = 1, min(#folder.apps, many and 3 or 4) do
                local app = folder.apps[i]
                local ix, iy = self:x(x + 16 + ((i - 1) % 2) * 122), self:px(y + 16 + floor((i - 1) / 2) * 122)
                self:appIcon(bb, app, ix, iy, 108)
                self:hit(self.hits, ix, iy, self:px(108), self:px(108), function() self:openApp(app) end)
            end
            if many then
                for i = 4, min(#folder.apps, 7) do
                    local k = i - 4
                    self:appIcon(bb, folder.apps[i], self:x(x + 138 + (k % 2) * 58), self:px(y + 138 + floor(k / 2) * 58), 50)
                end
                self:hit(self.hits, self:x(x + 138), self:px(y + 138), self:px(108), self:px(108),
                    function() self:openFolder(folder.name, folder.apps) end)
            end
            self:text(bb, folder.name, self:x(x + 131), self:px(y + 280), 15, { weight = "Medium", align = "center", gray = gray })
            self:hit(self.hits, self:x(x), self:px(y + 264), self:px(262), self:px(32),
                function() self:openFolder(folder.name, folder.apps) end)
        end
    end
    if #self.library == 0 then
        self:text(bb, "No hay complementos que abrir", floor(self.W / 2), self:px(400), 17, { align = "center", gray = gray })
    end
    if pages > 1 then
        self:text(bb, self.library_page .. " de " .. pages, floor(self.W / 2), self:px(766), 13, { align = "center", gray = gray })
    end
end

-- Carpeta abierta (o la lista completa): nueve por vez.
function Home:paintFolder(bb)
    local folder = self.folder
    local x, y, w, h = self:x(40), self:px(110), self:px(552), self:px(640)
    self:glassOverContent(bb, x, y, w, h, self:px(48), 0.90)
    self.menu_box = { x = x, y = y, w = w, h = h }
    self:text(bb, folder.title, floor(self.W / 2), y + self:px(36), 20, { weight = "SemiBold", align = "center" })
    local from = (folder.page - 1) * 9
    for i = 1, 9 do
        local app = folder.apps[from + i]
        if app then
            local cx = self:x(40 + 92 + ((i - 1) % 3) * 184)
            local cy = y + self:px(76 + floor((i - 1) / 3) * 174)
            self:appIcon(bb, app, cx - self:px(48), cy, 96)
            self:text(bb, app.title, cx, cy + self:px(120), 13, { weight = "Medium", align = "center", max = 168 })
            self:hit(self.over_hits, cx - self:px(88), cy, self:px(176), self:px(142), function() self:openApp(app) end)
        end
    end
    local pages = max(1, ceil(#folder.apps / 9))
    if pages > 1 then
        self:text(bb, folder.page .. " de " .. pages, floor(self.W / 2), y + h - self:px(26), 13, { align = "center" })
    end
end

end })
