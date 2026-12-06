-- Biblioteca intercalada (vista de mosaico). En las columnas 1, 3, … la
-- portada va arriba y el título y autor debajo; en las columnas 2, 4, … el
-- texto va arriba y la portada baja. La celda y su zona táctil no cambian:
-- solo se mueve lo que se pinta dentro.

local logger = require("logger")
local Shapes = require("ink/shapes")

local M = {}

-- Columnas (desde 0) que se pintan bajadas.
function M.isLowered(index, nb_cols)
    return ((index - 1) % nb_cols) % 2 == 1
end

-- Posiciones verticales dentro de una celda de alto `h`, con una franja de
-- texto `cap_h` y una portada de alto `cover_h` centrada en el resto.
-- Devuelve: desplazamiento del dibujo original e inicio del texto.
function M.place(lowered, h, cap_h, cover_h)
    local area = h - cap_h
    local off = math.max(0, math.floor((area - math.min(cover_h, area)) / 2))
    if lowered then return cap_h, off end
    return 0, off + math.min(cover_h, area)
end

local enabled = false
local cover_opts = { radius = 0, border = "thin", gap_h = 0, gap_v = 0, hide_dogear = false }

local captions, fonts = 2, {}

-- Separación añadida entre portadas, en píxeles (par, para repartirla).
function M.gaps(Screen)
    local function even(dp) local v = Screen:scaleBySize(dp); return v - v % 2 end
    return even(cover_opts.gap_h or 0), even(cover_opts.gap_v or 0)
end

-- Líneas bajo la portada: 0 (nada), 1 (título) o 2 (título y autor).
function M.captionLines() return captions end

-- Se llama al cargar el plugin con el tema ya armado.
function M.prepare(c)
    captions = c.theme.captions
    fonts = c.theme.fonts
    cover_opts = c.theme.cover or cover_opts
    enabled = true
end

-- Envuelve la celda de mosaico de CoverBrowser. Se llama desde init(), cuando
-- CoverBrowser ya está cargado. Devuelve true si la instaló ahora.
function M.attach()
    if not enabled then return false end
    local MosaicMenu = require("mosaicmenu")
    local userpatch = require("userpatch")
    local build = MosaicMenu._updateItemsBuildUI
    local Item = userpatch.getUpValue(build, "MosaicMenuItem")
    assert(Item, "no se encontró MosaicMenuItem")
    if rawget(Item, "_sios_stagger") then return false end
    for _, n in ipairs({ "init", "update", "paintTo" }) do
        assert(type(Item[n]) == "function", "MosaicMenuItem." .. n)
    end

    local Screen = require("device").screen
    local Geom = require("ui/geometry")
    local Font = require("ui/font")
    local TextWidget = require("ui/widget/textwidget")
    local BD = require("ui/bidi")
    local Blitbuffer = require("ffi/blitbuffer")
    local BookInfoManager = require("bookinfomanager")

    local pad, gap = Screen:scaleBySize(3), Screen:scaleBySize(1)

    local function newText(str, size, bold, color, max_w)
        return TextWidget:new{
            text = BD.auto(str), face = Font:getFace("cfont", size), bold = bold,
            fgcolor = color, padding = 0, max_width = max_w,
            truncate_with_ellipsis = true,
        }
    end

    -- Forma y borde de la portada. Con fondo de pantalla se dejan como estén:
    -- no se sabe qué hay detrás de las esquinas.
    --   radius: esquinas (0 = rectas). border: "thin", "bold" o "none" (solo
    --   recorte: se borra el marco de 1 px que dibuja KOReader).
    local radius = Screen:scaleBySize(cover_opts.radius)
    local frame_px = Screen:scaleBySize(1)
    local native = math.max(1, require("ui/size").border.thin or 1)
    local line = cover_opts.border == "none" and 0
        or (cover_opts.border == "bold" and math.max(2, 2 * native) or native)
    local corner
    local function paintCover(bb, box)
        if not (box and box.x and box.w and box.h) then return end
        local zoom = cover_opts.zoom or 0
        if radius <= 0 and line == native and zoom <= 0 then return end   -- como KOReader
        if zoom > 0 then
            -- Agranda la imagen ya pintada dentro del mismo recorte: se
            -- descartan unos píxeles de cada borde (donde está el marco
            -- negro) y el resto se estira de vuelta al tamaño de la caja.
            pcall(function()
                local kx = math.max(native + 1, math.floor(box.w * zoom))
                local ky = math.max(native + 1, math.floor(box.h * zoom))
                local iw, ih = box.w - 2 * kx, box.h - 2 * ky
                if iw < 8 or ih < 8 then return end
                local tmp = Blitbuffer.new(iw, ih, bb:getType())
                tmp:blitFrom(bb, 0, 0, box.x + kx, box.y + ky, iw, ih)
                local scaled = require("ui/renderimage"):scaleBlitBuffer(tmp, box.w, box.h, true)
                if scaled then
                    bb:blitFrom(scaled, box.x, box.y, 0, 0, box.w, box.h)
                    scaled:free()
                end
            end)
        end
        local r = math.min(radius, math.floor(math.min(box.w, box.h) / 2))
        local black, white = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
        -- Borde recto entre esquinas: primero se borra el marco original.
        local function edges(thick, color)
            if thick <= 0 then return end
            bb:paintRect(box.x + r, box.y, box.w - 2 * r, thick, color)
            bb:paintRect(box.x + r, box.y + box.h - thick, box.w - 2 * r, thick, color)
            bb:paintRect(box.x, box.y + r, thick, box.h - 2 * r, color)
            bb:paintRect(box.x + box.w - thick, box.y + r, thick, box.h - 2 * r, color)
        end
        edges(native, white)
        edges(line, black)
        if r <= 0 then return end
        local key = r .. ":" .. line
        if not corner or corner.key ~= key then
            corner = { key = key, rects = Shapes.corner(r, line, 0xFF, line > 0 and 0x00 or 0xFF) }
        end
        for _, q in ipairs(corner.rects) do
            local color = Blitbuffer.Color8(q.gray)
            local left, right = box.x + q.x, box.x + box.w - q.x - q.w
            local top, bottom = box.y + q.y, box.y + box.h - q.y - q.h
            bb:paintRect(left, top, q.w, q.h, color)
            bb:paintRect(right, top, q.w, q.h, color)
            bb:paintRect(left, bottom, q.w, q.h, color)
            bb:paintRect(right, bottom, q.w, q.h, color)
        end
    end

    local function sizes()
        return fonts.FS_DETAIL or 15, fonts.FS_CAPTION or 12
    end

    -- Alto de la franja según las líneas pedidas. Sin texto se conserva el de
    -- una línea, para que las portadas sigan intercaladas.
    local heights = {}
    local function captionHeight(lines)
        local title_fs, author_fs = sizes()
        local count = lines == 2 and 2 or 1
        local key = table.concat({ count, title_fs, author_fs }, ",")
        if not heights[key] then
            local t = newText("Ág", title_fs, true, Blitbuffer.COLOR_BLACK)
            local h = 2 * pad + t:getSize().h
            t:free()
            if count == 2 then
                local au = newText("Ág", author_fs, false, Blitbuffer.COLOR_BLACK)
                h = h + gap + au:getSize().h
                au:free()
            end
            heights[key] = h
        end
        return heights[key]
    end

    -- Alto reservado, o 0 si la celda es demasiado pequeña.
    local function reserve(item)
        local h = captionHeight(M.captionLines())
        if item.height and item.height > 4 * h then return h end
        return 0
    end

    local function freeCaption(item)
        for _, w in ipairs(item._sios_caption or {}) do w:free() end
        item._sios_caption = nil
    end

    local function caption(item, max_w)
        local lines = M.captionLines()
        local key = max_w .. ":" .. lines
        if item._sios_caption and item._sios_caption_key == key then return item._sios_caption end
        freeCaption(item)
        local list = {}
        if lines > 0 and not item.is_directory then
            local title_fs, author_fs = sizes()
            local title, authors
            if item.bookinfo_found then
                local info = BookInfoManager:getBookInfo(item.filepath, false)
                if info and not info.ignore_meta then
                    title, authors = info.title, info.authors
                end
            end
            if not title or title == "" then
                local name = item.filepath:match("([^/]+)$") or item.filepath
                title = name:match("^(.*)%.[^%.]+$") or name
            end
            list[1] = newText(title, title_fs, true, Blitbuffer.COLOR_BLACK, max_w)
            local first = authors and authors:match("^[^\n]+")
            if lines == 2 and first then
                list[2] = newText(first, author_fs, false, Blitbuffer.COLOR_BLACK, max_w)
            end
        end
        item._sios_caption, item._sios_caption_key = list, key
        return list
    end

    -- init() llama a update(): el alto solo se descuenta una vez.
    local function shrunk(item, fn, ...)
        if item._sios_reserved then return fn(item, ...) end
        local r = reserve(item)
        local gx, gy = M.gaps(Screen)
        item._sios_reserved = r
        item.height = item.height - r - gy
        item.width = item.width - gx
        local ok, err = pcall(fn, item, ...)
        item.height = item.height + r + gy
        item.width = item.width + gx
        item._sios_reserved = nil
        if not ok then error(err, 0) end
    end

    local orig_init, orig_update, orig_paint, orig_free = Item.init, Item.update, Item.paintTo, Item.free

    function Item:init(...) return shrunk(self, orig_init, ...) end

    function Item:update(...)
        freeCaption(self)
        return shrunk(self, orig_update, ...)
    end

    function Item:paintTo(bb, x, y)
        local index = self.entry and self.entry.idx
        local nb_cols = self.menu and self.menu.nb_cols
        if not index or not nb_cols then return orig_paint(self, bb, x, y) end
        local r = reserve(self)
        local gx, gy = M.gaps(Screen)

        local lowered = r > 0 and M.isLowered(index, nb_cols)
        local dy = lowered and r or 0
        local full, full_w = self.height, self.width
        self.height, self.width = full - r - gy, full_w - gx
        -- Marca de esquina de KOReader (libro abierto): se quita si se pidió.
        local hint = self.do_hint_opened
        if cover_opts.hide_dogear then self.do_hint_opened = false end
        local ok, err = pcall(orig_paint, self, bb, x + math.floor(gx / 2), y + dy + math.floor(gy / 2))
        self.do_hint_opened = hint
        self.height, self.width = full, full_w
        -- La zona táctil es self.dimen: vuelve a cubrir la celda completa.
        if self.dimen then self.dimen.x, self.dimen.y = x, y end
        -- Al llegar la portada, CoverBrowser repinta esta región.
        self.refresh_dimen = Geom:new{ x = x, y = y, w = self.width, h = full }
        if not ok then
            logger.warn("ink: celda de mosaico:", err)
            return
        end

        self:_ink_decorate(bb, x, y, r, gy, full, lowered)
    end
    Item._ink_decorate = require("ink/guard").wrap("portadas", function(self, bb, x, y, r, gy, full, lowered)
        local cover = not self.is_directory and self[1] and self[1][1] and self[1][1][1]
        if cover then paintCover(bb, cover.dimen) end
        if r == 0 then return end
        local size = cover and cover:getSize()
        local cover_w = size and math.min(size.w, self.width) or self.width
        local cover_h = size and size.h or (full - r - gy)
        local _, text_y = M.place(lowered, full - gy, r, cover_h)
        local cy = y + math.floor(gy / 2) + text_y + pad
        for _, line in ipairs(caption(self, math.max(cover_w, math.floor(self.width * 0.9)))) do
            local s = line:getSize()
            line:paintTo(bb, x + math.floor((self.width - s.w) / 2), cy)
            cy = cy + s.h + gap
        end
    end)

    function Item:free(...)
        freeCaption(self)
        if orig_free then return orig_free(self, ...) end
    end

    Item._sios_stagger = true
    return true
end

return M
