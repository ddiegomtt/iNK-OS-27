-- Capítulos seguidos: al terminar un tomo o capítulo se abre el siguiente sin
-- preguntar, y al entrar en un capítulo nuevo baja un aviso como los de iOS.

local logger = require("logger")
local Datos = require("ink/datos_libros")

local floor = math.floor

local M = {}
M.SECONDS = 3

local COMICS = { cbz = true, cbr = true, cb7 = true, cbt = true }

local function uim() return require("ui/uimanager") end
local function event(...) return require("ui/event"):new(...) end
local function try(alt, fn)
    local ok, res = pcall(fn)
    if not ok then logger.warn("iNK capítulos:", res) return alt end
    return res
end

function M.enabled() return G_reader_settings:nilOrTrue("ink_continuar") end
function M.bannerOn() return G_reader_settings:nilOrTrue("ink_aviso_capitulo") end

---------------------------------------------------------------- Número

local WORDS = {
    { "Capítulo", { "capitulo", "chapter", "chap", "cap", "ch", "c" } },
    { "Tomo", { "tomo", "volumen", "volume", "vol", "v", "t" } },
}

local function tidy(n) return (("%.10g"):format(tonumber(n))) end

-- "Faro v02 c015" -> "Capítulo", "15". Sin palabra clave, el último número.
function M.parse(name)
    local s = " " .. name:gsub("Í", "i"):gsub("í", "i"):lower():gsub("%b()", " "):gsub("%b[]", " ")
    for _, group in ipairs(WORDS) do
        for _, word in ipairs(group[2]) do
            local n = s:match("[^%a]" .. word .. "[%s%._%-#]*(%d+%.?%d*)")
            if n then return group[1], tidy((n:gsub("%.$", ""))) end
        end
    end
    local last = s:match("(%d+%.?%d*)[^%d]*$")
    if last then return "Capítulo", tidy((last:gsub("%.$", ""))) end
end

-- Número escrito en el título de una entrada del índice.
function M.parseTitle(title)
    local roman = title:match("^%s*([IVXL]+)[%.%):]") or title:match("^%s*([IVXL]+)%s*$")
        or title:match("^%s*[Cc][Aa][Pp]%S*%s+([IVXL]+)%f[%A]") or title:match("^%s*[Cc]hapter%s+([IVXL]+)%f[%A]")
    if roman then return "Capítulo", roman end
    local n = title:match("^%s*(%d+)[%.%):%s]") or title:match("^%s*(%d+)%s*$")
    if n then return "Capítulo", tidy(n) end
    local s = " " .. title:gsub("Í", "i"):gsub("í", "i"):lower()
    for _, word in ipairs(WORDS[1][2]) do
        local m = s:match("[^%a]" .. word .. "[%s%.#]*(%d+)")
        if m then return "Capítulo", tidy(m) end
    end
end

---------------------------------------------------------------- Siguiente

local function skeleton(path) return (Datos.stem(path):lower():gsub("%d+", "#")) end

-- El archivo que sigue, solo si de verdad es la continuación: dentro de una
-- carpeta de serie en Mangas, o con el mismo nombre salvo el número.
function M.nextFile(file)
    if not file then return end
    local dir = Datos.dirname(file)
    local books = {}
    for _, item in ipairs(Datos.list(dir)) do
        if not item.dir and Datos.isBook(item.name) then books[#books + 1] = item.path end
    end
    local at
    for i, path in ipairs(books) do
        if Datos.basename(path) == Datos.basename(file) then at = i end
    end
    local following = at and books[at + 1]
    if not following then return end
    local manga = try(nil, function() return Datos.mangaDir() end)
    if manga and dir:sub(1, #manga + 1) == manga .. "/" then return following end
    local a, b = skeleton(file), skeleton(following)
    if a == b and a:find("#", 1, true) then return following end
end

---------------------------------------------------------------- Aviso

local Banner

local function bannerClass()
    if Banner then return Banner end
    Banner = require("ui/widget/widget"):extend{ toast = true }

    function Banner:init()
        self.p = require("ink/lector").painter(self.plugin_dir)
        local p = self.p
        self.dimen = require("ui/geometry"):new{ x = 0, y = 0, w = p.W, h = p:px(130) }
        self.timeout = function() self:dismiss() end
    end

    function Banner:paintTo(bb)
        local ok, err = pcall(function()
            local p = self.p
            p:shade(bb, p:x(16), p:px(14), p:px(600), p:px(84), p:px(28), 14, 6, 0.16)
            p:box(bb, 16, 14, 600, 84, 28, 0xF7, 0xB4)
            p:image(bb, { file = self.plugin_dir .. "iconos/inicio/" .. self.icon .. ".png",
                width = p:px(48), height = p:px(48), alpha = true, keep = true }, p:x(32), p:px(32))
            p:label(bb, self.title, 94, 44, 17, { weight = "Bold", max = 420 })
            p:label(bb, self.subtitle, 94, 70, 15, { gray = 0x33, max = 500 })
            p:label(bb, "ahora", 598, 44, 13, { gray = 0x66, align = "right" })
        end)
        if not ok then logger.warn("iNK capítulos, aviso:", err) end
    end

    -- Es un "toast": cualquier toque lo quita y llega igual al libro.
    function Banner:handleEvent(ev)
        if ev.handler == "onGesture" or ev.handler == "onKeyPress" then
            self:dismiss()
        elseif ev.handler == "onCloseWidget" then
            self:onCloseWidget()
        end
        return false
    end

    function Banner:dismiss()
        if not self.closed then uim():close(self) end
    end

    function Banner:onCloseWidget()
        self.closed = true
        uim():unschedule(self.timeout)
        if M.banner == self then M.banner = nil end
        uim():setDirty("all", "ui", self.dimen)
    end

    return Banner
end

function M.dismiss()
    if M.banner then M.banner:dismiss() end
end

function M.notify(title, subtitle, comic)
    if not (M.bannerOn() and M.plugin_dir) then return end
    try(nil, function()
        M.dismiss()
        local w = bannerClass():new{ plugin_dir = M.plugin_dir, title = title, subtitle = subtitle or "",
            icon = comic and "manga" or "libros" }
        M.banner = w
        uim():show(w, "ui", w.dimen)
        uim():scheduleIn(M.SECONDS, w.timeout)
    end)
end

---------------------------------------------------------------- Libro

local function isComic(file) return COMICS[Datos.ext(file)] == true end

local function bookTitle(ui)
    local p = ui.doc_props or {}
    return p.display_title or p.title or Datos.stem(ui.document.file)
end

local function fileBanner(ui)
    local file = ui.document.file
    local kind, number = M.parse(Datos.stem(file))
    local series = Datos.basename(Datos.dirname(file))
    local title = kind and (kind .. " " .. number) or Datos.stem(file)
    M.notify(title, series, isComic(file))
end

-- Caché del índice principal por documento: evita recorrer todo el TOC con
-- expresiones regulares en cada cambio de página.
local toc_cache = { ui = nil, list = nil, total = 0 }

local function clearTocCache()
    toc_cache.ui, toc_cache.list, toc_cache.total = nil, nil, 0
end

local function mainChapters(ui)
    if toc_cache.ui == ui and toc_cache.list then return toc_cache.list, toc_cache.total end
    ui.toc:fillToc()
    local toc = ui.toc.toc or {}
    local list, total = {}, 0
    for _, e in ipairs(toc) do
        local main = (e.depth or 1) == 1 or M.parseTitle(e.title or "") ~= nil
        if main then
            total = total + 1
            list[total] = { page = e.page, title = e.title, index = total }
        end
    end
    toc_cache.ui, toc_cache.list, toc_cache.total = ui, list, total
    return list, total
end

-- La entrada del índice en la que se acaba de entrar al pasar de `from` a `to`.
local function entered(ui, from, to)
    local list, total = mainChapters(ui)
    local at = nil
    for i = 1, total do
        local e = list[i]
        if e.page > from and e.page <= to then at = e end
        if e.page > to then break end
    end
    if not at then return nil, 0, total end
    return at, at.index, total
end

function M.page(ui, page)
    if ui ~= M.ui or type(page) ~= "number" then return end
    local from = M.prev
    M.prev = page
    -- Solo al avanzar leyendo; los saltos (índice, ir a página) no avisan.
    if not from or page <= from or page - from > 2 or not M.bannerOn() then return end
    uim():nextTick(function()
        try(nil, function()
            if M.ui ~= ui or M.prev ~= page then return end
            local e, index, total = entered(ui, from, page)
            if not e then return end
            local name = (e.title or ""):gsub("%s+", " ")
            local kind, number = M.parseTitle(name)
            if kind then
                local plain = name == number or name:lower() == (kind .. " " .. number):lower()
                M.notify(kind .. " " .. number, plain and bookTitle(ui) or name, isComic(ui.document.file))
            else
                M.notify(name, floor(index) .. " de " .. total .. " en el índice", isComic(ui.document.file))
            end
        end)
    end)
end

-- Cambió la paginación (letra, márgenes): los números de antes no valen.
function M.rerendered()
    M.prev = nil
    clearTocCache()
end

function M.ready(ui, plugin_dir)
    clearTocCache()
    M.ui, M.plugin_dir = ui, plugin_dir
    M.prev = try(nil, function() return ui:getCurrentPage() end)
    local pending = M.pending
    M.pending = nil
    if not (pending and ui.document and ui.document.file == pending.file) then return end
    M.prev = nil
    uim():nextTick(function()
        try(nil, function()
            if M.ui ~= ui or not ui.document then return end
            -- El capítulo siguiente empieza por su primera página.
            if ui:getCurrentPage() ~= 1 then ui:handleEvent(event("GotoPage", 1)) end
            -- Un tomo sin abrir hereda el sentido de lectura del anterior.
            if pending.rtl ~= nil and not ui.doc_settings:readSetting("percent_finished")
                    and (ui.view.inverse_reading_order == true) ~= pending.rtl then
                ui:handleEvent(event("ToggleReadingOrder", pending.rtl))
            end
            M.prev = ui:getCurrentPage()
            fileBanner(ui)
        end)
    end)
end

function M.close(ui)
    M.dismiss()
    if M.ui == ui then M.ui, M.prev = nil, nil end
end

-- true si se pasa al siguiente (y entonces nadie pregunta nada).
function M.advance(status)
    local ui = status.ui
    if not (M.enabled() and ui and ui.document) then return false end
    if M.pending then return true end
    local following = M.nextFile(ui.document.file)
    if not following then return false end
    pcall(status.markBook, status, true)
    M.pending = { file = following }
    if ui.view then M.pending.rtl = ui.view.inverse_reading_order == true end
    uim():nextTick(function()
        local ok, err = pcall(ui.switchDocument, ui, following, true)
        if not ok then
            M.pending = nil
            logger.warn("iNK capítulos:", err)
        end
    end)
    return true
end

-- Se pone por fuera del "Fin del libro" del lector de iNK.
function M.install(plugin_dir)
    M.plugin_dir = plugin_dir
    try(nil, function()
        local RS = require("apps/reader/modules/readerstatus")
        if RS._ink_capitulos then return end
        local original = RS.onEndOfBook
        function RS:onEndOfBook(...)
            local ok, done = pcall(M.advance, self)
            if ok and done then return true end
            if not ok then logger.warn("iNK capítulos:", done) end
            return original(self, ...)
        end
        RS._ink_capitulos = true
    end)
end

return M
