-- iNK: interfaz estilo iOS para KOReader, en escala de grises.
--
-- El tema se aplica aquí, al cargar el archivo: antes de que se inicialice
-- cualquier plugin y antes de que se construya la biblioteca.

local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

local Settings = require("ink/settings")
local Tokens   = require("ink/tokens")
local Patches  = require("ink/patches")
local Stagger  = require("ink/stagger")

-- Carpeta de este plugin.
local PLUGIN_DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"

local state = { report = {}, plugin_dir = PLUGIN_DIR }
local showSettings, showHome  -- definidas más abajo; el centro de control las usa

local function dataDir() return require("datastorage"):getSettingsDir() end

-- Opciones de la versión anterior (0.45 o menos), si quedaron en el equipo.
local function oldOptions()
    local path = dataDir() .. "/simpleui/sui_settings.lua"
    local f = io.open(path, "r")
    if not f then return nil end
    f:close()
    local ok, data = pcall(dofile, path)
    return ok and data or nil
end

-- Las frases propias pasan a su archivo nuevo (se copian, no se mueven).
local function oldQuotes()
    local Quotes = require("ink/quotes")
    local new = io.open(Quotes.userFile(), "r")
    if new then new:close() return end
    local old = io.open(dataDir() .. "/simpleui/sui_quotes/mis_frases_manga.lua", "r")
    if not old then return end
    local text = old:read("*a")
    old:close()
    local out = io.open(Quotes.userFile(), "w")
    if out then out:write(text) out:close() end
end

local function openSettings(ui) showSettings(ui) end
local function openHome(ui) showHome(ui) end

local function boot()
    state.settings = Settings.new(require("luasettings"):open(dataDir() .. "/ink.lua"))
    local ok_m, err_m = pcall(function()
        state.settings.migrate(oldOptions())
        oldQuotes()
    end)
    if not ok_m then logger.warn("ink: migración:", err_m) end
    state.applied = state.settings.snapshot()
    -- Los interruptores de prueba ya no existen: todo queda como viene.
    pcall(function()
        for _, key in ipairs({ "ink_lector", "ink_inicio_arranque", "ink_continuar", "ink_aviso_capitulo" }) do
            G_reader_settings:delSetting(key)
        end
    end)

    -- Modo seguro: antes de tocar nada.
    do
        local ok_s, res = pcall(function()
            local Seguro = require("ink/seguro")
            local path = dataDir() .. "/ink_seguro.lua"
            local status = Seguro.start(path, os.time(), state.applied.test_mode)
            Seguro.watch(require("ui/uimanager"), os.time)
            return { status = status, path = path }
        end)
        if ok_s then
            state.seguro_path = res.path
            if res.status.safe then
                state.safe = res.status.why
                state.reason = "Modo seguro: " .. res.status.why .. ". El tema está apagado."
                return
            end
        else
            logger.warn("ink: modo seguro no disponible:", res)
        end
    end

    if not state.applied.enabled then return end

    state.report = Patches.apply{
        theme      = Tokens.build(state.applied),
        status_icon_dir = PLUGIN_DIR .. "iconos/estado/",
        plugin_dir = PLUGIN_DIR,
        Blitbuffer = require("ffi/blitbuffer"),
        Screen     = require("device").screen,
        open_settings = openSettings,
        open_home = openHome,
    }
end

-- La biblioteca de KOReader se reemplaza por iNK (no en modo seguro).
local function replaceLibrary()
    if state.safe or not (state.applied and state.applied.enabled) then return end
    local ok_r, err_r = pcall(function()
        require("ink/sin_biblioteca").install{
            -- Siempre: ya no hay opción para ver la biblioteca de KOReader.
            enabled = function() return true end,
            home = function(fm)
                -- Uno abierto puede haber quedado debajo de la biblioteca.
                local home = package.loaded["ink/inicio"]
                if home and home.current then pcall(home.current.onCloseHome, home.current) end
                showHome(fm)
            end,
            folder = function(path) require("ink/archivos").show(PLUGIN_DIR, { folder = path }) end,
        }
    end)
    if not ok_r then logger.warn("ink: biblioteca:", err_r) end
end

local ok, err = pcall(boot)
if not ok then
    state.settings = nil
    state.reason = "Error al cargar el tema: " .. tostring(err)
    logger.err("ink:", err)
end
if state.settings and state.applied and state.applied.enabled and not state.safe then
    require("ink/movimiento").on = state.applied.motion == true
end

-- Apagado o en modo seguro: nada de iNK actúa.
local function off() return state.safe ~= nil or not (state.applied and state.applied.enabled) end

local home_started = false  -- una vez por arranque
local from_book = false     -- se acaba de cerrar un libro
local global_init = false   -- registro único de hooks/acciones globales
local charge_timers = {}    -- temporizadores activos tras conectar/desconectar USB

-- Libera BlitBuffers grandes del inicio, centro de control y portadas cuando se
-- entra a leer o se suspende el dispositivo (recupera 15–35 MB de RAM nativa).
local function releaseHeavyCaches()
    pcall(function()
        local inicio = package.loaded["ink/inicio"]
        if inicio and inicio.releaseCache then inicio.releaseCache() end
    end)
    pcall(function()
        local control = package.loaded["ink/control"]
        if control and control.releaseCache then control.releaseCache() end
    end)
    pcall(function()
        local datos = package.loaded["ink/datos_libros"]
        if datos and datos.forgetCovers then datos.forgetCovers() end
    end)
end

local Ink = WidgetContainer:extend{
    name = "ink",
    is_doc_only = false,
}

-- El inicio se carga solo al abrirlo: no depende del tema, así que funciona
-- también en modo seguro.
function showHome(ui)
    pcall(function() require("ink/sin_biblioteca").seen() end)
    local ok, err = pcall(function() return require("ink/inicio").show(PLUGIN_DIR, ui) end)
    -- Si el inicio falla se deja ver la biblioteca: mejor que quedar atrapado.
    if (not ok or err == false) and not (ui and ui.document) then
        pcall(function() require("ink/sin_biblioteca").allow = true end)
    end
    if not ok then
        logger.err("ink inicio:", err)
        require("ink/dialogos").fallo("No se pudo abrir el inicio", err)
    end
end

local function closeHome()
    local home = package.loaded["ink/inicio"]
    if home and home.current then pcall(home.current.onCloseHome, home.current) end
end

-- iNK como pantalla de partida (en pruebas: se puede apagar en el menú).
local function startsHere() return not off() end

-- El inicio de iNK sobre la biblioteca, también al volver de un libro.
local function bootHome(ui)
    -- En el siguiente ciclo: sin que alcance a verse la biblioteca de KOReader.
    require("ui/uimanager"):nextTick(function()
        local readerui = package.loaded["apps/reader/readerui"]
        if readerui and readerui.instance then return end
        closeHome()  -- uno viejo puede haber quedado debajo de otra pantalla
        showHome(ui)
    end)
end

function showSettings(ui)
    local ok, err = pcall(function()
        if ui and ui.document then
            return require("ink/dialogos").aviso("Cierra el libro primero", "Los Ajustes de iNK se abren desde la biblioteca.")
        end
        require("ink/ajustes").show(PLUGIN_DIR)
    end)
    if not ok then require("logger").err("iNK ajustes:", err) end
end

-- Libros y Archivos, también sin pasar por el inicio.
local function showApp(ui, module, label)
    local ok, err = pcall(function()
        if ui and ui.document then
            return require("ink/dialogos").aviso("Cierra el libro primero", label .. " de iNK se abre desde la biblioteca.")
        end
        require(module).show(PLUGIN_DIR)
    end)
    if not ok then require("logger").err("iNK:", err) end
end

function Ink:onSiosShowBooks()
    showApp(self.ui, "ink/libros", "Libros")
    return true
end

function Ink:onSiosShowFiles()
    showApp(self.ui, "ink/archivos", "Archivos")
    return true
end

function Ink:onSiosShowSettings()
    showSettings(self.ui)
    return true
end

function Ink:onSiosShowHome()
    showHome(self.ui)
    return true
end

-- El lector de iNK: se prepara antes de que se abra el libro y se engancha
-- cuando ya está listo. En modo seguro no se carga.
local function reader(step, ui)
    if off() then return end
    local ok, err = pcall(function() require("ink/lector")[step](ui, PLUGIN_DIR) end)
    if not ok then
        logger.err("iNK lector:", err)
        state.reader_error = step .. ": " .. tostring(err)
    elseif step == "prepare" then
        state.reader_error = nil
    end
end

-- Capítulos seguidos y aviso de capítulo. En modo seguro no se cargan.
local function chapters(step, ...)
    if off() then return end
    local ok, err = pcall(function(...) require("ink/capitulos")[step](...) end, ...)
    if not ok then logger.err("iNK capítulos:", err) end
end

function Ink:onReaderReady()
    releaseHeavyCaches()
    reader("attach", self.ui)
    chapters("ready", self.ui, PLUGIN_DIR)
end

-- Aviso de batería baja: una vez, y otra solo después de haber cargado.
local function battery(force)
    if off() then return end
    local ok, err = pcall(function() require("ink/bateria").check(force) end)
    if not ok then logger.err("iNK batería:", err) end
end

function Ink:onPageUpdate(page)
    battery()
    chapters("page", self.ui, page)
end

function Ink:onDocumentRerendered()
    chapters("rerendered")
end

function Ink:onCloseDocument()
    from_book = true
    chapters("close", self.ui)
    if package.loaded["ink/lector"] then pcall(require("ink/lector").detach, self.ui) end
end

-- Apagado del Wi-Fi sin uso. En modo seguro no se carga.
local function wifiAuto(step)
    if off() then return end
    local ok, err = pcall(function() require("ink/wifi_auto")[step]() end)
    if not ok then logger.err("iNK wifi:", err) end
end

function Ink:onNetworkConnected() wifiAuto("start") end
function Ink:onNetworkDisconnected() wifiAuto("stop") end

-- Borra el cartel del sistema al despertar (solo en Kindle).
local function wake(step)
    if off() then return end
    local ok, err = pcall(function()
        if require("device"):isKindle() then require("ink/despertar")[step]() end
    end)
    if not ok then logger.err("iNK despertar:", err) end
end

-- Al enchufar o desenchufar, el anillo de batería cambia al momento (rayo).
local function chargeChanged()
    if off() then return end
    pcall(function() require("ink/registro").event("cargador cambió") end)
    local function repaint()
        pcall(function()
            local home = require("ink/inicio").current
            if home and home.paintClock then home:paintClock() end
        end)
    end
    repaint()
    -- El Kindle tarda unos segundos en informar el estado real de la carga, así
    -- que se vuelve a pintar un par de veces sin acumular temporizadores previos.
    pcall(function()
        local UIManager = require("ui/uimanager")
        for _, fn in ipairs(charge_timers) do UIManager:unschedule(fn) end
        charge_timers = {}
        for _, secs in ipairs({ 2, 5, 12 }) do
            charge_timers[#charge_timers + 1] = repaint
            UIManager:scheduleIn(secs, repaint)
        end
    end)
end
function Ink:onCharging() chargeChanged() end
function Ink:onNotCharging() chargeChanged() end

function Ink:onSiosShowPower()
    require("ink/dialogos").power()
    return true
end

function Ink:init()
    self.ui.menu:registerToMainMenu(self)
    if not global_init then
        global_init = true
        require("ink/dialogos").setup(PLUGIN_DIR)
        pcall(require("ink/dialogos").hookOpening)
        wifiAuto("ensure")
        replaceLibrary()
        wake("start")
        if not off() then pcall(function() require("ink/registro").start(PLUGIN_DIR) end) end
        -- Para asignarlo a un gesto: Gestos > General.
        pcall(function()
            require("dispatcher"):registerAction("sios_show_home",
                { category = "none", event = "SiosShowHome", title = "iNK: inicio nuevo", general = true })
            require("dispatcher"):registerAction("sios_show_settings",
                { category = "none", event = "SiosShowSettings", title = "iNK: Ajustes", general = true })
            require("dispatcher"):registerAction("sios_show_books",
                { category = "none", event = "SiosShowBooks", title = "iNK: Libros", general = true })
            require("dispatcher"):registerAction("sios_show_power",
                { category = "none", event = "SiosShowPower", title = "iNK: Apagar y salir", general = true })
            require("dispatcher"):registerAction("sios_show_files",
                { category = "none", event = "SiosShowFiles", title = "iNK: Archivos", general = true })
        end)
    end
    if not off() then pcall(function() require("ink/comics").attach(self.ui) end) end
    if self.ui.document then
        reader("prepare", self.ui)
        chapters("install", PLUGIN_DIR)
    end

    if self.ui.document then
        home_started, from_book = true, false
        closeHome()
    elseif startsHere() and (not home_started or from_book) then
        -- Después de la biblioteca.
        home_started, from_book = true, false
        bootHome(self.ui)
    end

    if state.safe and not state.safe_shown then
        state.safe_shown = true
        require("ui/uimanager"):nextTick(function()
            require("ink/dialogos").aviso("iNK está en modo seguro",
                tostring(state.safe) .. ".\nEl tema está apagado. Para volver a probarlo: Menú › Herramientas › iNK OS 27 activado.")
        end)
    end

    -- La celda de mosaico se envuelve ahora, con CoverBrowser ya cargado.
    local ok_attach, installed = pcall(Stagger.attach)
    if not ok_attach then
        state.stagger_error = tostring(installed)
        logger.warn("ink: biblioteca intercalada:", installed)
    elseif installed then
        -- La biblioteca ya estaba dibujada: se rehace una vez.
        local ui = self.ui
        require("ui/uimanager"):nextTick(function()
            if ui.file_chooser then ui.file_chooser:updateItems() end
        end)
    end
end

-- Botón de emergencia: 5 pulsaciones del botón de encendido en unos segundos
-- reinician KOReader sin preguntar. En el Kindle cada pulsación llega como
-- reposo o despertar, así que se cuentan ambos.
local presses = {}
local function emergency()
    if off() then return end
    local now = os.time()
    presses[#presses + 1] = now
    while #presses > 0 and now - presses[1] > 12 do table.remove(presses, 1) end
    if #presses >= 5 then
        presses = {}
        pcall(function() require("ink/registro").event("reinicio de emergencia") end)
        pcall(require("ink/seguro").clean)
        pcall(function() require("ink/dialogos").restart() end)
    end
end

-- Suspender no es un cierre: se marca limpio, y al despertar vuelve el latido.
function Ink:onSuspend()
    emergency()
    pcall(function() local r = require("ink/registro") r.event("reposo") r.stop() end)
    pcall(require("ink/seguro").pause)
    wake("cancel")
    wifiAuto("stop")
    releaseHeavyCaches()
end
function Ink:onResume()
    emergency()
    pcall(require("ink/seguro").resume, os.time())
    wake("wake")
    pcall(function() require("ink/registro").resume() end)
    wifiAuto("start")
    battery(true)
end

-- Un solo interruptor enciende o apaga todo iNK OS 27.
function Ink:addToMainMenu(menu_items)
    menu_items.ink_ui = {
        sorting_hint = "tools",
        text = "iNK OS 27 activado",
        checked_func = function()
            return state.settings ~= nil and state.safe == nil and state.settings.get("enabled")
        end,
        callback = function()
            if not state.settings then
                require("ink/dialogos").aviso("iNK no está disponible", tostring(state.reason))
                return
            end
            if state.safe then
                -- Estaba en modo seguro: tocarlo vuelve a probar.
                pcall(require("ink/seguro").release, state.seguro_path)
                state.settings.set("enabled", true)
            else
                state.settings.set("enabled", not state.settings.get("enabled"))
            end
            require("ui/uimanager"):askForRestart()
        end,
    }
end

require("ink/guard").widget(Ink, "main")

return Ink
