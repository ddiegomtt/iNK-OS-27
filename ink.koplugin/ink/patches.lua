-- Aplica el tema sobre KOReader en memoria. No modifica archivos de KOReader:
-- al desactivar y reiniciar vuelve el diseño original.
--
-- Debe ejecutarse al cargar el plugin (antes de cualquier init). Cada paso
-- comprueba su contrato antes de tocar nada; si falla, se omite y los demás
-- continúan.

local logger = require("logger")
local Stagger = require("ink/stagger")
local Chrome = require("ink/chrome")

local M = {}

local function expect(tbl, name, kind, owner)
    if type(tbl[name]) ~= kind then
        error(string.format("%s.%s: se esperaba %s", owner, name, kind), 0)
    end
end

local steps = {}
local function step(id, fn) steps[#steps + 1] = { id = id, fn = fn } end

local function menuStep(id, module)
    step(id, function(c)
        if c.theme.menu_style ~= "ios" then return end
        return require(module).install(c, expect)
    end)
end

step("biblioteca_intercalada", function(c)
    if c.theme.library ~= "stagger" then return end
    return Stagger.prepare(c)
end)

-- Antes que los menús: así toman la letra nueva.
step("letra_koreader", function(c)
    if not c.theme.ui_font then return end
    return require("ink/koreader_ui").fonts(c, expect)
end)

step("dialogos_koreader", function(c)
    if not c.theme.dialogs then return end
    return require("ink/koreader_ui").dialogs(c, expect)
end)

step("controles_koreader", function(c)
    if not c.theme.dialogs then return end
    return require("ink/koreader_controles").install(c, expect)
end)

menuStep("menu_filas", "ink/filas")
menuStep("menu_navegacion", "ink/navegacion")
menuStep("menu_pestanas", "ink/pestanas")
menuStep("menu_paginas", "ink/paginas")

step("menu_superior", function(c)
    return Chrome.topMenu(c, expect)
end)

step("centro_de_control", function(c)
    if not c.theme.control then return end
    return require("ink/control").install(c, expect)
end)

menuStep("menu_lamina", "ink/lamina")

step("ajustes_lectura", function(c)
    if not c.theme.reader_sheet then return end
    return require("ink/hoja_lectura").install(c, expect)
end)

step("reposo", function(c)
    return require("ink/reposo").install(c, expect)
end)

step("actualizaciones", function(c)
    return require("ink/actualizaciones").install(c, expect)
end)

step("tonos_originales", function(c)
    return require("ink/originales").install(c, expect)
end)

step("barras_lector", function(c)
    return require("ink/barras").install(c, expect)
end)

-- `env`: { theme, Blitbuffer, Screen, status_icon_dir, plugin_dir, open_settings }.
-- Devuelve la lista de resultados { id, ok, err }.
function M.apply(env)
    local ctx = {}
    for k, v in pairs(env) do ctx[k] = v end
    ctx.require = require

    local report = {}
    for _, s in ipairs(steps) do
        local ok, err = pcall(s.fn, ctx)
        report[#report + 1] = { id = s.id, ok = ok, err = not ok and tostring(err) or nil }
        if not ok then logger.warn("ink: paso omitido:", s.id, err) end
    end
    return report
end

return M
