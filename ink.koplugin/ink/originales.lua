-- En modo oscuro KOReader invierte toda la pantalla. Lo gráfico (portadas,
-- manga, iconos de apps) se pinta ya invertido para que se vea con sus tonos.

local Screen = require("device").screen

local M = {}

function M.night() return Screen.night_mode and true or false end

-- Invierte un rectángulo ya pintado (opaco) para conservar sus tonos.
function M.rect(bb, x, y, w, h)
    if not M.night() then return end
    local x2, y2 = math.min(bb:getWidth(), x + w), math.min(bb:getHeight(), y + h)
    x, y = math.max(0, x), math.max(0, y)
    if x2 > x and y2 > y then bb:invertRect(x, y, x2 - x, y2 - y) end
end

-- Para dibujos con partes transparentes (iconos de esquinas redondas):
-- `draw(destino, dx, dy)` pinta, y solo lo que él pinte conserva sus tonos.
function M.keep(Blitbuffer, bb, x, y, w, h, draw)
    if not M.night() then return draw(bb, x, y) end
    local tmp = Blitbuffer.new(w, h, bb:getType())
    tmp:blitFrom(bb, 0, 0, x, y, w, h)
    tmp:invertRect(0, 0, w, h)
    local ok, res = pcall(draw, tmp, 0, 0)
    tmp:invertRect(0, 0, w, h)
    bb:blitFrom(tmp, x, y, 0, 0, w, h)
    tmp:free()
    if not ok then error(res, 0) end
    return res
end

-- Cómics y manga: KOReader los invertiría con el resto de la pantalla.
local COMICS = { cbz = true, cbr = true, cbt = true, cb7 = true, jpg = true, jpeg = true,
    png = true, gif = true, webp = true }

function M.isComic(doc)
    local ext = doc and doc.file and doc.file:match("%.([^%.\\/]+)$")
    return ext ~= nil and COMICS[ext:lower()] == true
end

-- Se engancha en memoria; el ajuste «Invertir documento» guardado no cambia.
function M.install(_, expect)
    local Kopt = require("document/koptinterface")
    local Document = require("document/document")
    expect(Kopt, "drawPage", "function", "KoptInterface")
    expect(Document, "drawPageInverted", "function", "Document")
    local draw = Kopt.drawPage
    Kopt.drawPage = function(self, doc, ...)
        local conf = M.isComic(doc) and M.night() and doc.configurable
        if not conf then return draw(self, doc, ...) end
        local saved = conf.nightmode_document
        conf.nightmode_document = 1
        local ok, err = pcall(draw, self, doc, ...)
        conf.nightmode_document = saved
        if not ok then error(err, 0) end
    end
    -- Imágenes sueltas (no pasan por KoptInterface).
    local ok, Pic = pcall(require, "document/picdocument")
    if ok and type(Pic) == "table" then
        local plain = Pic.drawPage or Document.drawPage
        Pic.drawPage = function(self, ...)
            if M.night() then return Document.drawPageInverted(self, ...) end
            return plain(self, ...)
        end
    end
end

return M
