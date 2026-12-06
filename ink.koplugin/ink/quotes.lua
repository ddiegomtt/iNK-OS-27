-- Frases para el globo de Inicio: las del usuario y sus propios subrayados.
-- El plugin no incluye citas de obras.

local logger = require("logger")

local M = {}

local MAX_BOOKS, MAX_QUOTES, MIN_LEN, MAX_LEN = 15, 60, 10, 220

function M.userFile()
    local DataStorage = require("datastorage")
    return DataStorage:getSettingsDir() .. "/ink_frases.lua"
end

local function fromFile(path, out)
    local f = io.open(path, "r")
    if not f then return end
    f:close()
    local ok, list = pcall(dofile, path)
    if not ok or type(list) ~= "table" then
        logger.warn("ink: no se pudo leer", path, list)
        return
    end
    for _, e in ipairs(list) do
        if type(e) == "table" and type(e.q) == "string" and e.q ~= "" then
            local source = {}
            for _, v in ipairs({ e.a or false, e.b or false }) do
                if type(v) == "string" and v ~= "" then source[#source + 1] = v end
            end
            out[#out + 1] = { text = e.q, source = table.concat(source, " · ") }
        end
    end
end

local function fromHighlights(out)
    local ReadHistory = require("readhistory")
    local DocSettings = require("docsettings")
    local books = 0
    for _, entry in ipairs(ReadHistory.hist or {}) do
        if books >= MAX_BOOKS or #out >= MAX_QUOTES then break end
        local fp = entry.file
        if fp and DocSettings:hasSidecarFile(fp) then
            books = books + 1
            local ds = DocSettings:open(fp)
            local props = ds:readSetting("doc_props") or {}
            local title = props.title
            if not title or title == "" then title = fp:match("([^/]+)%.[^%.]+$") or "" end
            for _, a in ipairs(ds:readSetting("annotations") or {}) do
                -- Sin "drawer" es un marcador, no un subrayado.
                if a.drawer and type(a.text) == "string"
                        and #a.text >= MIN_LEN and #a.text <= MAX_LEN and #out < MAX_QUOTES then
                    out[#out + 1] = { text = a.text, source = title,
                                      file = fp, page = a.page, pos0 = a.pos0 }
                end
            end
        end
    end
end

local cache
local offset = 0

function M.invalidate() cache = nil end

function M.next() offset = offset + 1 end

-- Frase del día (`day`, p. ej. el día del año) o nil si no hay ninguna.
function M.current(day)
    if not cache then
        cache = {}
        local ok, err = pcall(function() fromFile(M.userFile(), cache) end)
        if not ok then logger.warn("ink: frases:", err) end
        ok, err = pcall(fromHighlights, cache)
        if not ok then logger.warn("ink: subrayados:", err) end
    end
    if #cache == 0 then return nil end
    return cache[(day + offset) % #cache + 1]
end

return M
