-- Modo seguro: si KOReader se cierra solo (no por el usuario) poco después de
-- arrancar con el tema, el siguiente arranque lo deja apagado para poder
-- entrar y cambiar opciones. Funciona con un archivo propio de estado:
--   started / alive: hora de arranque y último latido (cada ~30 s)
--   clean: true solo si KOReader salió por sus vías normales
--   last_input: última pulsación; si el último dato guardado es de una
--     pulsación o de pocos segundos después, el cierre vino tras una acción
--   crashes: arranques seguidos que terminaron mal y rápido
--   safe: el tema queda apagado hasta que el usuario lo reintente
-- Un apagado forzado del Kindle también parece un cierre inesperado; por eso,
-- en modo normal hacen falta dos seguidos. En modo pruebas, uno.

local M = {}

M.GRACE = 600       -- segundos: más que esto en marcha, no cuenta como fallo
M.BEAT = 60
M.ACTION = 35       -- segundos tras una pulsación en que un cierre cuenta como "tras una acción"
M.THROTTLE = 30

local state = { path = nil, rec = nil, ui = nil, tick = nil, now_fn = nil }

local function load(path)
    local f = loadfile(path)
    if not f then return {} end
    local ok, t = pcall(f)
    return (ok and type(t) == "table") and t or {}
end

local function save(path, rec)
    local f = io.open(path, "w")
    if not f then return false end
    f:write(string.format("return { started = %d, alive = %d, last_input = %d, clean = %s, crashes = %d, safe = %s }\n",
        rec.started or 0, rec.alive or 0, rec.last_input or rec.started or 0, rec.clean and "true" or "false",
        rec.crashes or 0, rec.safe and "true" or "false"))
    f:close()
    return true
end

-- Registra este arranque. Devuelve { safe, crashes, why }.
function M.start(path, now, strict)
    local rec = load(path)
    local crashes = rec.crashes or 0
    local safe, why = rec.safe == true, nil
    if safe then
        why = "sigue en modo seguro desde un cierre anterior"
    elseif rec.started and rec.clean ~= true then
        local alive = rec.alive or rec.started
        local after_action = rec.last_input and rec.last_input > rec.started
            and alive - rec.last_input <= M.ACTION
        if alive - rec.started < M.GRACE or after_action then
            crashes = crashes + 1
        else
            crashes = 0
        end
    else
        crashes = 0
    end
    local limit = strict and 1 or 2
    if not safe and crashes >= limit then
        safe = true
        why = ("KOReader se cerró %d vez/veces seguidas al poco de arrancar"):format(crashes)
    end
    state.path = path
    state.rec = { started = now, alive = now, last_input = now, clean = false, crashes = crashes, safe = safe }
    save(path, state.rec)
    return { safe = safe, crashes = crashes, why = why }
end

function M.beat(now)
    if not state.rec then return end
    state.rec.alive, state.rec.clean = now, false
    save(state.path, state.rec)
end

-- Una pulsación: se guarda solo durante la ventana de gracia (y limitado)
-- para evitar escrituras constantes a la memoria flash del lector.
function M.input(now)
    local rec = state.rec
    if not rec then return end
    if rec.started and (now - rec.started) >= M.GRACE and not rec.clean then return end
    if rec.last_input and now - rec.last_input < M.THROTTLE and not rec.clean then return end
    rec.alive, rec.last_input, rec.clean = now, now, false
    save(state.path, rec)
end

function M.clean()
    if not state.rec then return end
    state.rec.clean = true
    save(state.path, state.rec)
end

function M.pause()
    if state.ui and state.tick then pcall(state.ui.unschedule, state.ui, state.tick) end
    M.clean()
end

function M.resume(now)
    M.beat(now)
    if state.ui and state.tick then
        pcall(state.ui.unschedule, state.ui, state.tick)
        pcall(state.ui.scheduleIn, state.ui, M.BEAT, state.tick)
    end
end

-- El usuario pide volver a probar el tema.
function M.release(path)
    save(path or state.path, { started = 0, alive = 0, clean = true, crashes = 0, safe = false })
    state.rec = nil
end

-- Marca salida limpia cuando KOReader termina normalmente y mantiene el latido.
function M.watch(UIManager, now_fn)
    if state.watching then return end
    state.watching = true
    state.ui = UIManager
    state.now_fn = now_fn
    local quit = UIManager.quit
    UIManager.quit = function(self, ...)
        pcall(M.pause)
        return quit(self, ...)
    end
    local send = UIManager.sendEvent
    UIManager.sendEvent = function(self, event, ...)
        if type(event) == "table" and (event.handler == "onGesture" or event.handler == "onKeyPress") then
            local rec = state.rec
            if rec then
                local now = now_fn()
                if not rec.started or (now - rec.started) < M.GRACE or rec.clean then
                    pcall(M.input, now)
                end
            end
        end
        return send(self, event, ...)
    end
    local function tick()
        local now = now_fn()
        local rec = state.rec
        if rec and rec.started and (now - rec.started) >= M.GRACE and not rec.clean then
            -- Pasada la ventana de gracia, basta una última marca y detener el latido.
            pcall(M.beat, now)
            return
        end
        pcall(M.beat, now)
        UIManager:scheduleIn(M.BEAT, tick)
    end
    state.tick = tick
    UIManager:scheduleIn(M.BEAT, tick)
end

return M
