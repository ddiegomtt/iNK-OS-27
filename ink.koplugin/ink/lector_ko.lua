-- Lo que el lector de iNK le pide a KOReader. Aquí no se dibuja nada: cada
-- función llama a lo mismo que usan los menús originales.

local logger = require("logger")

local floor, min, max = math.floor, math.min, math.max

local K = {}
K.__index = K

function K.new(ui) return setmetatable({ ui = ui }, K) end

local function event(...) return require("ui/event"):new(...) end

-- Devuelve el resultado de fn, o `alt` si falla.
local function try(alt, fn)
    local ok, res = pcall(fn)
    if not ok then logger.warn("iNK lector:", res) return alt end
    if res == nil then return alt end
    return res
end
K.try = try

function K:send(...) self.ui:handleEvent(event(...)) end
function K:rolling() return self.ui.rolling ~= nil end
function K:conf() return self.ui.document.configurable or {} end

---------------------------------------------------------------- Libro y posición

function K:page() return try(1, function() return self.ui:getCurrentPage() end) end
function K:pages() return try(1, function() return self.ui.document:getPageCount() end) end
function K:percent() return min(1, self:page() / max(1, self:pages())) end

function K:file() return self.ui.document.file end

function K:props()
    local p = self.ui.doc_props or {}
    local name = (self:file() or ""):match("([^/]+)$") or ""
    local title = p.display_title or p.title or name:gsub("%.[%w]+$", "")
    local author = p.authors
    if author then author = author:gsub("\n.*", "") end
    return title, author
end

function K:isManga()
    local file = (self:file() or ""):lower()
    local ext = file:match("%.([%w]+)$")
    if ext == "cbz" or ext == "cbr" or ext == "cb7" or ext == "cbt" then return true end
    return try(false, function()
        local dir = require("ink/datos_libros").mangaDir()
        return dir ~= nil and self:file():sub(1, #dir + 1) == dir .. "/"
    end)
end

function K:pageOf(pos)
    if type(pos) == "number" then return pos end
    return try(1, function() return self.ui.document:getPageFromXPointer(pos) end)
end

local function remember(self)
    pcall(function() self.ui.link:addCurrentLocationToStack() end)
end

function K:goPage(n)
    n = max(1, min(self:pages(), floor(n)))
    if n ~= self:page() then
        remember(self)
        self:send("GotoPage", n)
    end
end

function K:goPos(pos, pos0)
    remember(self)
    if self:rolling() then self:send("GotoXPointer", pos, pos0 or pos)
    else self:send("GotoPage", pos) end
end

function K:canGoBack()
    return try(false, function() return #self.ui.link.location_stack > 0 end)
end
function K:goBack() self.ui.link:onGoBackLink() end

function K:closeBook() self.ui:onHome() end

---------------------------------------------------------------- Índice

function K:toc()
    return try({}, function()
        self.ui.toc:fillToc()
        local out = {}
        for _, e in ipairs(self.ui.toc.toc) do
            out[#out + 1] = { title = (e.title or ""):gsub("%s+", " "), page = e.page, depth = e.depth or 1,
                pos = e.xpointer }
        end
        return out
    end)
end

-- Índice de la entrada donde está la página.
function K:tocIndex(entries, page)
    local at
    for i, e in ipairs(entries) do
        if e.page <= page then at = i end
    end
    return at
end

function K:goToc(entry)
    if self:rolling() and entry.pos then self:goPos(entry.pos) else self:goPage(entry.page) end
end

function K:chapterTitle(page)
    return try("", function() return self.ui.toc:getTocTitleByPage(page) end)
end

function K:nextChapter() return try(nil, function() return self.ui.toc:getNextChapter(self:page()) end) end
function K:prevChapter() return try(nil, function() return self.ui.toc:getPreviousChapter(self:page()) end) end

---------------------------------------------------------------- Marcadores y notas

function K:annotations()
    return try({}, function() return self.ui.annotation.annotations end)
end

function K:marks()
    local out = {}
    for _, item in ipairs(self:annotations()) do
        local page = self:pageOf(item.page)
        local note = item.note and item.note ~= "" and item.note or nil
        out[#out + 1] = { item = item, page = page, note = note, highlight = item.drawer ~= nil,
            chapter = item.chapter or self:chapterTitle(page), text = item.drawer and item.text or nil }
    end
    return out
end

function K:goMark(mark)
    remember(self)
    self.ui.bookmark:gotoBookmark(mark.item.page, mark.item.pos0)
end

function K:removeMark(mark)
    self.ui.bookmark:removeItem(mark.item)
end

function K:editNote(mark, text)
    local item = mark.item
    item.note = text ~= "" and text or nil
    self:send("AnnotationsModified", { item })
end

function K:isBookmarked()
    return try(false, function()
        local here = self:rolling() and self.ui.document:getXPointer() or self:page()
        return self.ui.bookmark:isPageBookmarked(here)
    end)
end
function K:toggleBookmark() self.ui.bookmark:onToggleBookmark() end

---------------------------------------------------------------- Texto (EPUB y similares)

function K:fontSize(delta) self.ui.font:onChangeSize(delta) end

function K:continuous()
    if self:rolling() then return self.ui.view.view_mode == "scroll" end
    return self.ui.view.page_scroll == true
end

function K:toggleContinuous()
    local on = not self:continuous()
    if self:rolling() then
        self:conf().view_mode = on and 1 or 0
        self:send("SetViewMode", on and "scroll" or "page")
    else
        self:conf().page_scroll = on and 1 or 0
        self:send("SetScrollMode", on)
    end
end

K.FACES = {
    { face = "Literata", label = "Literata", weight = "SerifRegular" },
    { face = "Noto Serif", label = "Serif del sistema", weight = "SerifRegular" },
    { face = "Noto Sans", label = "Sans del sistema", weight = "Regular" },
}

function K:hasFace(face)
    return try(false, function()
        local cre = require("libs/libkoreader-cre")
        for _, name in ipairs(cre.getFontFaces()) do
            if name == face then return true end
        end
        return false
    end)
end

function K:face() return self.ui.font and self.ui.font.font_face end

function K:setFace(face)
    self.ui.font.font_face = face
    self.ui.document:setFontFace(face)
    self:send("UpdatePos")
end

function K:lineSpace() return self:conf().line_spacing or 100 end
function K:setLineSpace(v) self.ui.font:onSetLineSpace(max(70, min(150, v))) end

K.MARGINS = { 5, 10, 15, 20, 30, 50, 70, 100, 140 }
local MARGIN_NAMES = { "Mínimos", "Medios", "Amplios", "Muy amplios" }

function K:marginStep()
    local m = self:conf().h_page_margins
    local v = type(m) == "table" and m[1] or 10
    local best = 1
    for i, size in ipairs(K.MARGINS) do
        if math.abs(size - v) < math.abs(K.MARGINS[best] - v) then best = i end
    end
    return best
end
function K:marginName()
    local i = self:marginStep()
    return MARGIN_NAMES[i] or tostring(K.MARGINS[i])
end
function K:setMarginStep(i)
    local v = K.MARGINS[max(1, min(#K.MARGINS, i))]
    self:conf().h_page_margins = { v, v }
    self:send("SetPageHorizMargins", { v, v })
end

K.WEIGHTS = { -1, -0.5, 0, 0.5, 1, 1.5, 3 }
local WEIGHT_NAMES = { "Muy fino", "Fino", "Normal", "Medio", "Grueso", "Muy grueso", "Máximo" }

function K:weight() return self:conf().font_base_weight or 0 end
function K:weightStep()
    local v, best = self:weight(), 3
    for i, w in ipairs(K.WEIGHTS) do
        if math.abs(w - v) < math.abs(K.WEIGHTS[best] - v) then best = i end
    end
    return best
end
function K:weightName() return WEIGHT_NAMES[self:weightStep()] end
function K:setWeight(v) self.ui.font:onSetFontBaseWeight(v) end
function K:setWeightStep(i) self:setWeight(K.WEIGHTS[max(1, min(#K.WEIGHTS, i))]) end

-- Justificado: nil = lo que traiga el libro.
function K:justified()
    local v = self.ui.doc_settings:readSetting("ink_justificar")
    if v == nil then return true end
    return v == true
end
function K:toggleJustified()
    self.ui.doc_settings:saveSetting("ink_justificar", not self:justified())
    self.ui.typeset:onApplyStyleSheet()
end

function K:hyphenation() return self.ui.typography ~= nil and self.ui.typography.hyphenation == true end
function K:toggleHyphenation()
    local t = self.ui.typography
    t.hyphenation = not t.hyphenation
    self.ui.document:setTextHyphenation(t.hyphenation)
    self:send("UpdatePos")
end

function K:publisherStyle() return self:conf().embedded_css ~= 0 end
function K:togglePublisherStyle() self:send("ToggleEmbeddedStyleSheet", not self:publisherStyle()) end

---------------------------------------------------------------- Manga y PDF

function K:rtl() return self.ui.view.inverse_reading_order == true end
function K:setRtl(on) self:send("ToggleReadingOrder", on) end

function K:fitWidth()
    local mode = self.ui.view.zoom_mode or (self.ui.zooming and self.ui.zooming.zoom_mode) or ""
    return mode:match("width") ~= nil
end
function K:setFit(width) self:send("SetZoomMode", width and "pagewidth" or "page") end

function K:cropped() return self:conf().trim_page ~= 3 end
function K:toggleCrop()
    local on = not self:cropped()
    self:conf().trim_page = on and 1 or 3
    self:send("PageCrop", on and "auto" or "none")
end

K.CONTRAST = { 0.8, 1.0, 1.5, 2.0, 4.0, 6.0, 10.0, 50.0 }
function K:contrast() -- 0..1
    local v = self:conf().contrast or 1.0
    local best = 1
    for i, c in ipairs(K.CONTRAST) do
        if math.abs(c - v) < math.abs(K.CONTRAST[best] - v) then best = i end
    end
    return (best - 1) / (#K.CONTRAST - 1)
end
function K:setContrast(t)
    local v = K.CONTRAST[floor(t * (#K.CONTRAST - 1) + 0.5) + 1]
    self:conf().contrast = v
    self:send("GammaUpdate", v, true)
end

function K:refreshEveryPage()
    return try(false, function() return require("ui/uimanager"):getRefreshRate() == 1 end)
end
function K:toggleRefreshEveryPage()
    local UIManager = require("ui/uimanager")
    if self:refreshEveryPage() then
        UIManager:setRefreshRate(G_reader_settings:readSetting("ink_refresco_antes") or 6)
    else
        G_reader_settings:saveSetting("ink_refresco_antes", (UIManager:getRefreshRate()))
        UIManager:setRefreshRate(1)
    end
end

---------------------------------------------------------------- Luz y pantalla

local function device() return require("device") end

function K:light() -- 0..1, o nil si no hay luz
    return try(nil, function()
        local p = device():getPowerDevice()
        local lo, hi = p.fl_min or 0, p.fl_max or 24
        return (p:frontlightIntensity() - lo) / (hi - lo)
    end)
end
function K:setLight(v)
    pcall(function()
        local p = device():getPowerDevice()
        local lo, hi = p.fl_min or 0, p.fl_max or 24
        p:setIntensity(floor(lo + v * (hi - lo) + 0.5))
    end)
end
function K:warmth()
    return try(nil, function()
        if not device():hasNaturalLight() then return nil end
        return device():getPowerDevice():frontlightWarmth() / 100
    end)
end
function K:setWarmth(v)
    pcall(function() device():getPowerDevice():setWarmth(floor(v * 100 + 0.5)) end)
end

function K:night() return G_reader_settings:isTrue("night_mode") end
function K:toggleNight() require("ui/uimanager"):broadcastEvent(event("ToggleNightMode")) end

function K:canLockRotation()
    return try(false, function() return device():hasGSensor() and true or false end)
end
function K:rotationLocked() return G_reader_settings:isTrue("input_lock_gsensor") end
function K:toggleRotationLock() require("ui/uimanager"):broadcastEvent(event("LockGSensor")) end

---------------------------------------------------------------- Búsqueda

-- Llama a done(resultados) con { page, pos, before, match, after }.
function K:search(query, done)
    local ui = self.ui
    local UIManager = require("ui/uimanager")
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local info = require("ink/dialogos").progress("Buscando…", "Toca Cancelar para detener la búsqueda.")
        if not info then
            info = require("ui/widget/infomessage"):new{ text = "Buscando… (toca para cancelar)" }
            UIManager:show(info)
        end
        UIManager:forceRePaint()
        local s = ui.search or {}
        local flags = s.current_search_type and s.current_search_type.flags
        local completed, res = Trapper:dismissableRunInSubprocess(function()
            return ui.document:findAllText(query, true, s.findall_nb_context_words or 5,
                s.findall_max_hits or 500, false, flags)
        end, info)
        UIManager:close(info)
        if not completed then return done(nil) end
        local out = {}
        for _, r in ipairs(res or {}) do
            out[#out + 1] = { page = self:pageOf(r.start), pos = r.start,
                before = r.prev_text or "", match = r.matched_text or query, after = r.next_text or "" }
        end
        done(out)
    end)
end

---------------------------------------------------------------- Fin del libro

function K:rating()
    return try(0, function() return (self.ui.doc_settings:readSetting("summary") or {}).rating or 0 end)
end
function K:setRating(n)
    pcall(function()
        local summary = self.ui.doc_settings:readSetting("summary") or {}
        summary.rating = n
        summary.modified = os.date("%Y-%m-%d")
        self.ui.doc_settings:saveSetting("summary", summary)
        self.ui.doc_settings:flush()
    end)
end

-- { time = "3 h 40", days = "6", highlights = "12" }; "—" si no se sabe.
function K:bookStats()
    local out = { time = "—", days = "—", highlights = "0" }
    local n = 0
    for _, a in ipairs(self:annotations()) do if a.drawer then n = n + 1 end end
    out.highlights = tostring(n)
    local stats = try(nil, function() return self.ui.statistics:getStatsBookStatus() end)
    if stats then
        local t = stats.time or 0
        local h, m = floor(t / 3600), floor(t % 3600 / 60)
        out.time = h > 0 and ("%d h %02d"):format(h, m) or ("%d min"):format(m)
        out.days = tostring(stats.days or 0)
    end
    return out
end

function K:restart() self.ui.gotopage:onGoToBeginning() end

return K
