--[[
Ink Away's ink, for this list: the annotations it holds on the books' pages -- what
was written, drawn or stuck there, with no highlight of KOReader's needed -- read as
rows the list can show, and drawn for a row or a card.

Ink Away keeps them (ink/annot/source.lua: one book's, from its KOReader folder) and
draws one the way its own browser does (ink/annot/preview.lua). Nothing of Ink Away
is required at load time: it is asked for the first time it is needed, and when it
is not installed and on none of this runs -- `available()` says no, the Ink tab is
not offered, and the list shows what it always has. Requiring this module is cheap
and safe whether Ink Away is there or not.

The ink file's time is followed throughout (Ink Away re-reads a book's ink when the
file changes, by the same time), so an annotation erased in Ink Away stops being
listed here, and stops being offered for a card.
]]

local logger = require("logger")
local Device = require("device")
local Geom = require("ui/geometry")
local _ = require("ano_i18n").gettext
local Core = require("core")
local UIManager = require("ui/uimanager")
local InkTab = {}

local Screen = Device.screen
local floor, min, max, abs = math.floor, math.min, math.max, math.abs

-- The drawer a row of ink carries: not one of KOReader's four ("underscore",
-- "lighten", "invert", "strikeout"), so the style tabs never take it in.
InkTab.DRAWER = "ink"

-- The kinds Ink Away keeps, in the order its own browser offers them, as the words a
-- row shows for them.
local KIND_LABEL = {
    ink = _("Handwriting"),
    highlight = _("Highlighter"),
    note = _("Post-it"),
    sticker = _("Sticker"),
    picture = _("Picture"),
    text = _("Text"),
}

-- The theme's pen strokes and a margin note are drawn over the page, so a note's ink
-- sits near, not on, the passage it was written for: a page either way.
local PAGE_SLACK = 1

-- A number as a few characters, so the same ink gives the same key.
local function r1(v) return v and tostring(floor(tonumber(v) * 10 + 0.5) / 10) or "" end

------------------------------------------------------------------------------
-- Ink Away itself
------------------------------------------------------------------------------

-- Is Ink Away there? Its own modules are on package.path only while it is loaded, so
-- asking for one is the answer -- a plugin turned off has loaded nothing of itself.
-- (What needs a plugin of its own -- opening Ink Away's screens -- goes through an event
-- it registered, which KOReader only delivers to what is on; see InkTab.openDecks.)
local function pluginOn()
    return (pcall(require, "ink/storage"))
end

-- Reading a book's ink and drawing one: ink/annot/source + ink/annot/preview.
-- Asked every time: a "no" kept from an earlier ask would keep saying no after Ink Away
-- was there, and everything here would be offered and then fail without a word. The
-- modules themselves are cached by require, so a repeat costs a lookup.
local function readInk()
    if not pluginOn() then return nil end
    local ok_source, Source = pcall(require, "ink/annot/source")
    if not (ok_source and type(Source) == "table" and type(Source.fromFile) == "function") then return nil end
    local ok_preview, Preview = pcall(require, "ink/annot/preview")
    if not (ok_preview and type(Preview) == "table" and type(Preview.render) == "function") then return nil end
    return { Source = Source, Preview = Preview }
end

-- Is there an Ink Away to read ink from (so the Ink tab can be offered)?
function InkTab.available()
    return readInk() ~= nil
end

-- Ink Away's module that makes the cards, when it is on and has one: `make` and `ask`
-- are what the list calls. Nil otherwise (the list then says Ink Away is not installed).
-- This asks for the card maker alone: showing ink needs other parts of Ink Away, and a
-- version with one and not the other still does what it can.
-- Asked every time, as readInk is, for the same reason: a "no" kept from an earlier ask
-- would keep saying no after Ink Away was there.
function InkTab.cards()
    if not pluginOn() then return nil end
    local ok, FromNotes = pcall(require, "ink/cards/fromnotes")
    if ok and type(FromNotes) == "table" and type(FromNotes.make) == "function"
            and type(FromNotes.ask) == "function" then
        return FromNotes
    end
    return nil
end

-- The time a book's ink file was last written (nil when it has none).
local function inkTime(sidecar)
    local ok, mt = pcall(function()
        return require("ink/storage").mtime(require("ink/reader/bookink").path(sidecar))
    end)
    return ok and mt or nil
end

-- A signature of what Ink Away holds now: the ink file's time of every book it knows
-- of. Read from the file system alone (one lfs call a book), so the list can ask on
-- every redraw whether the ink changed under it -- erased or written in Ink Away --
-- and read its rows again when it did. nil without Ink Away.
function InkTab.signature(open)
    local away = readInk()
    if not away then return nil end
    local ok, sources = pcall(away.Source.all, open)
    if not (ok and type(sources) == "table") then return nil end
    local parts = {}
    for _i, src in ipairs(sources) do
        local file = src.file
        if not file and src.book and src.book.ui and src.book.ui.document then
            file = src.book.ui.document.file
        end
        if file then parts[#parts + 1] = file .. "=" .. tostring(inkTime(src.sidecar) or "") end
    end
    table.sort(parts)
    return table.concat(parts, "|")
end

-- Every book Ink Away has annotations in, most recently written first (`open`: the
-- Book open now). Empty without Ink Away.
local function sources(open)
    local away = readInk()
    if not away then return {} end
    local ok, list = pcall(away.Source.all, open)
    if ok and type(list) == "table" then return list end
    return {}
end

-- The file a source is about (a book not open has `file`; one open has its document).
local function fileOf(src)
    if src.file then return src.file end
    if src.book and src.book.ui and src.book.ui.document then return src.book.ui.document.file end
end

-- A book's ink annotations, by book path, read again when the ink file's time says it
-- changed (see the top of this file).
local entries_cache = {}
local function entriesFor(book_path)
    local away = readInk()
    if not away then return nil end
    local ok, src = pcall(away.Source.fromFile, book_path)
    if not (ok and src) then entries_cache[book_path] = nil; return nil end
    local mt = inkTime(src.sidecar)
    local hit = entries_cache[book_path]
    if hit and hit.mt == mt then return hit.list end
    local ok_read, entries = pcall(src.entries, src)
    if not (ok_read and type(entries) == "table") then entries_cache[book_path] = nil; return nil end
    local out = {}
    for _i, e in ipairs(entries) do
        if not e.kohl and e.kinds and e.kinds ~= "" then
            -- (Ink Away's own sources set this; an older one may not, and the picture
            -- cannot be drawn without it)
            if not e.src then e.src = src end
            out[#out + 1] = e
        end
    end
    entries_cache[book_path] = { mt = mt, list = out }
    return out
end

------------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------------

-- Whether a note is one of these rows.
function InkTab.isInk(note)
    return type(note) == "table" and note._ink ~= nil
end

-- The book's ink as rows, `book_path` naming whose it is: each with the fields a note
-- has (the list sorts and paginates by them), plus `_ink` holding what Ink Away knows
-- of it. `info`: the book's title and authors, when known.
function InkTab.notesOf(book_path, info)
    info = info or {}
    local entries = entriesFor(book_path)
    if not entries then return {} end
    local out = {}
    for _i, e in ipairs(entries) do
        local kinds, label = {}, nil
        for k in (e.kinds or ""):gmatch("[^,]+") do
            kinds[#kinds + 1] = k
            label = label or KIND_LABEL[k]
        end
        out[#out + 1] = {
            -- (nothing of KOReader's is here: no highlight, no sidecar. `drawer` is set
            -- to its own key anyway: every note has one - `drawer or "lighten"` is how
            -- they are built - so leaving it out would file this row under Lighten.)
            _ink = e,
            _ink_kind = kinds[1],
            drawer = InkTab.DRAWER,
            book_path = book_path,
            book_title = info.title,
            book_authors = info.authors,
            chapter = e.ch,
            page = e.page,
            y = e.y,
            x = e.x,
            highlighted_text = e.words,
            user_note = label,
            datetime = nil,
        }
    end
    return out
end

-- Every Ink Away annotation, book by book, most recently annotated first: what the Ink
-- tab lists when the list covers all books. `open`: the Book open now, read live.
function InkTab.all(open)
    if not InkTab.available() then return {} end
    local ok, list = pcall(sources, open)
    if not (ok and type(list) == "table") then
        logger.warn("annotationsviewer: could not read Ink Away's ink:", tostring(list))
        return {}
    end
    local out, seen = {}, {}
    for _i, src in ipairs(list) do
        local file = fileOf(src)
        if file and not seen[file] then
            seen[file] = true
            local rows = InkTab.notesOf(file, { title = src.title, authors = src.authors })
            for _i2, r in ipairs(rows) do out[#out + 1] = r end
        end
    end
    return out
end

-- Drawing
------------------------------------------------------------------------------

-- The page a note is on, and the page it is nearest to, as numbers (an EPUB's position
-- is not one, so its page_key is used when it is).
local function pageOf(note)
    local p = tonumber(note.page)
    if p then return p end
    local key = note.page_key
    if type(key) == "table" then
        for _i, v in ipairs(key) do if type(v) == "number" then return v end end
    end
    return nil
end

-- How far apart two annotations are, for picking the one a note belongs to: the page
-- first, then how near on it. nil when they are too far to be one thing.
local function distance(note, e)
    local pn = pageOf(note)
    local pe = tonumber(e.page)
    if pn and pe then
        local dp = abs(pn - pe)
        if dp > PAGE_SLACK then return nil end
        return dp * 100000 + abs((e.y or 0) - (tonumber(note.y) or 0))
    end
    -- (a page that is not a number: the y alone says how near)
    return abs((e.y or 0) - (tonumber(note.y) or 0))
end

-- The Ink Away annotation a note is about, or nil: its own ink on the pages near it,
-- the nearest one when the note is KOReader's alone (a highlight with a note written
-- over it, which is that ink).
local function forNote(note)
    if type(note) ~= "table" or note.bookmark then return nil end
    local book_path = note.book_path
    if type(book_path) ~= "string" or book_path == "" then return nil end
    local entries = entriesFor(book_path)
    if not entries then return nil end
    local best, best_d
    for _i, e in ipairs(entries) do
        local d = distance(note, e)
        if d and (not best_d or d < best_d) then best, best_d = e, d end
    end
    return best
end

-- Has the note ink to show? (cheap: the card asks before making room for it)
function InkTab.hasInk(note)
    local ok, e = pcall(forNote, note)
    return ok and e ~= nil
end

-- The ink of `e` drawn into a Blitbuffer of w x h, or nil.
local function render(e, w, h, crop)
    local away = readInk()
    if not (away and e and e.src) then return nil end
    local ok, bb = pcall(away.Preview.render, e.src, e, w, h, crop)
    if ok and bb then return bb end
    return nil
end

-- The size the ink of `note` is drawn at, kept whole within `width` x `max_h`, as
-- the entry, the width then the height; nil when the note has no ink (or no box to
-- scale from). Nothing is drawn here, so a row can be measured without the cost of a
-- picture.
function InkTab.sizeOf(note, width, max_h)
    if not (type(note) == "table" and width and max_h and width > 0 and max_h > 0) then return nil end
    -- (only a row of the Ink tab has ink: another note is shown as it always was)
    if not note._ink then return nil end
    local ok, e = pcall(forNote, note)
    if not (ok and e) then return nil end
    local ew, eh = tonumber(e.w), tonumber(e.h)
    if not (ew and eh and ew > 0 and eh > 0) then return nil end
    local k = min(width / ew, max_h / eh)
    return e, max(1, floor(ew * k + 0.5)), max(1, floor(eh * k + 0.5))
end

-- Pictures already drawn, by what they are and the size they were drawn at: the list
-- rebuilds a row every time it scrolls, and drawing the same ink again each time would
-- make scrolling crawl. Kept small (the last few hundred).
local drawn = {}
local drawn_n, DRAWN_MAX = 0, 300

local function forgetDrawn()
    for _k, old in pairs(drawn) do pcall(function() old:free() end) end
    drawn, drawn_n = {}, 0
end

-- The ink of `note` as a Blitbuffer, with the width then the height it was drawn at;
-- nil when the note has no ink or Ink Away cannot draw it. The picture is drawn once,
-- in the size it is shown, and then kept for the next time.
function InkTab.picture(note, width, max_h)
    local e, w, h = InkTab.sizeOf(note, width, max_h)
    if not e then return nil end
    local key = table.concat({ tostring(e.page), r1(e.x), r1(e.y), r1(e.w), r1(e.h),
        tostring(e.kinds), w, h }, "|")
    local hit = drawn[key]
    if hit then return hit, w, h end
    local bb = render(e, w, h, true)
    if not bb then return nil end
    -- (past the cap the oldest go: a Kindle's memory is not free, and each picture is
    -- as many bytes as its size, so they are given back rather than dropped)
    if drawn_n >= DRAWN_MAX then forgetDrawn() end
    drawn[key] = bb
    drawn_n = drawn_n + 1
    return bb, w, h
end

-- Forget everything read from Ink Away: the annotations (they may have changed) and the
-- pictures drawn from them.
function InkTab.forget()
    entries_cache = {}
    forgetDrawn()
end

------------------------------------------------------------------------------
-- Cards from a row of ink
------------------------------------------------------------------------------

-- The Ink Away Book of the reader open on `note`'s book, or nil when that book is not the
-- one open (Ink Away keeps one Book per reader, on the book it was made for).
function InkTab.bookFor(note)
    local file = type(note) == "table" and note.book_path
    if type(file) ~= "string" or file == "" then return nil end
    local ok_ui, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok_ui and ReaderUI and ReaderUI.instance
    if not (ui and ui.document and ui.document.file == file) then return nil end
    -- Ink Away keeps the Book of each open reader in its own module (ink/reader/book.lua:
    -- Book.by_ui[ui] = self). That module is a plain require, unlike the plugin's main.lua
    -- which KOReader loads by itself, so this is where the Book can be had.
    local ok, Book = pcall(require, "ink/reader/book")
    if ok and type(Book) == "table" and type(Book.by_ui) == "table" then
        return Book.by_ui[ui]
    end
    return nil
end

-- The handwritten note of `note` (a highlight of KOReader's that Ink Away holds a note
-- of): Ink Away's own -- a page of the book's notes, what a tap on the highlight opens
-- in the reader (its hook on ReaderHighlight:showHighlightNoteOrDialog,
-- ink/reader/hlnotes.lua). Nil when `note` has none, or Ink Away is not there, or its
-- ink is read-only (saved by a later Ink Away).
-- `open`: with the book the one open, opens it the reader's own way --
-- ReaderHighlight's showHighlightNoteOrDialog, the handler of a tap on the highlight
-- (Ink Away hooks it: a highlight with a note of its opens the note, any other its own
-- menu note). With the book not open, opens Ink Away's notebook at the highlight's page
-- (a page of the book's notes, Ink Away's own view): the note needs no book to read.
-- `book_open`: whether the book is the one open now.
function InkTab.handNote(note)
    if not (type(note) == "table" and note.datetime and note.book_path) then return nil end
    if not readInk() then return nil end
    -- The reader's own index for `note` in the open book: the same match the list uses
    -- (Core.itemMatchesNote: date, text, ends), so the right annotation is taken from a
    -- list that may hold several of a book's.
    local function liveIndex(ui)
        local list = ui and ui.annotation and ui.annotation.annotations
        for i, item in ipairs(list or {}) do
            if Core.itemMatchesNote(item, note) then return i, item end
        end
    end
    -- The reader's own action for the highlight: ReaderHighlight:showHighlightNoteOrDialog
    -- (its highlight menu's note or dialog; Ink Away's hook opens the handwritten note).
    local function showNote(ui)
        local index = liveIndex(ui)
        local h = ui and ui.highlight
        if not (index and h and type(h.showHighlightNoteOrDialog) == "function") then return end
        h:showHighlightNoteOrDialog(index)
    end
    local ui = Core.getLiveReader(note.book_path)
    if ui then
        local book = InkTab.bookFor(note)
        if not (book and type(book.hasHandNote) == "function" and type(book.data) == "function") then
            return nil
        end
        local ok_data, data = pcall(book.data, book)
        if not (ok_data and type(data) == "table") or data.read_only then return nil end
        local index, anno = liveIndex(ui)
        if not index then return nil end
        local ok_has, has = pcall(book.hasHandNote, book, anno)
        if not (ok_has and has) then return nil end
        return {
            book_open = true,
            open = function() return showNote(ui) end,
        }
    end
    -- The book is not the one open: is there a note at all? Its ink's sidecar says
    -- (Ink Away keeps `hl_notes[dt]`, the highlights that have a handwritten note),
    -- and names the book's notebook (data.notes) -- the note is a page of it, readable
    -- without the book: open the notebook, at that page.
    local away = readInk()
    if not away then return nil end
    local ok_src, src = pcall(away.Source.fromFile, note.book_path)
    if not (ok_src and src) then return nil end
    local ok_data, data = pcall(src.data, src)
    if not (ok_data and type(data) == "table") or data.read_only then return nil end
    local notes = data.hl_notes
    if not (type(notes) == "table" and notes[note.datetime]) then return nil end
    local notebook = data.notes
    if type(notebook) ~= "string" or notebook == "" then return nil end
    -- (a notebook path that came with the cloud sync is found again: Book:notesPath does this)
    pcall(function()
        local Portable = require("ink/sync/portable")
        local root = Portable.root and Portable.root()
        if root and type(Portable.resolve) == "function" then
            notebook = Portable.resolve(notebook, root)
        end
    end)
    -- The page of that highlight's note (its page is tagged with the highlight's date;
    -- BookNotes.isNoteOf's test, the one Ink Away itself reads it by).
    local function pageOf()
        local ok_p, Project = pcall(require, "ink/project")
        if not (ok_p and type(Project) == "table" and type(Project.load) == "function") then return nil end
        local ok_l, nb = pcall(Project.load, notebook)
        if not (ok_l and type(nb) == "table" and type(nb.pages) == "table") then return nil end
        for i, p in ipairs(nb.pages) do
            local tag = type(p) == "table" and p.book
            local hl = type(tag) == "table" and tag.hl
            if type(hl) == "table" and hl.dt and hl.dt == note.datetime then return i end
        end
    end
    return {
        book_open = false,
        -- Open the notebook at the highlight's page, in Ink Away's notes view (the same
        -- window a book's notes open in): with `other_path` it opens that notebook as
        -- it is -- no book (and no page behind it) needed. The page behind the window
        -- is the screen as it is (what a book's notes show is the book's page).
        open = function()
            -- (the screen as it is, before the window is shown over it)
            local behind
            local ok_bb, bb = pcall(function()
                local Blitbuffer = require("ffi/blitbuffer")
                local Screen = require("device").screen
                local b = Blitbuffer.new(Screen:getWidth(), Screen:getHeight(), Screen.bb:getType())
                b:blitFrom(Screen.bb, 0, 0, 0, 0, Screen:getWidth(), Screen:getHeight())
                return b
            end)
            if ok_bb then behind = bb end
            local ok_v, view = pcall(function()
                local ReaderUI = require("apps/reader/readerui")
                local FileManager = require("apps/filemanager/filemanager")
                local kui = (ReaderUI.instance or {}).document and ReaderUI.instance
                    or (FileManager.instance or nil)
                local NotesView = require("ink/reader/notesview")
                return NotesView:new{ other_path = notebook, behind_bb = behind, kui = kui }
            end)
            if not (ok_v and view) then
                if behind then pcall(function() behind:free() end) end
                logger.warn("annotationsviewer: could not open the notebook:", tostring(view))
                return
            end
            UIManager:show(view)
            local page = pageOf()
            if page and view.nbGoTo then pcall(view.nbGoTo, view, page) end
        end,
    }
end

-- A canvas for the Cards screens, made the way Ink Away makes one for a card taken
-- from the screen (ink/reader/capture.lua _cardsHost): its reader view, given a book,
-- with the Cards screens over it. The stand-in ink/launcher.lua gives has no canvas --
-- drawing a card through it is what failed with "attempt to index local 'v'" -- so a
-- card that is to be drawn (one whose screen is opened) needs a real view.
-- `note`: whose book it is (the view is made for that book); nil for the screens that are
-- about the decks and no row in particular (InkTab.openDecks).
-- nil when Ink Away cannot give one.
-- A canvas for the Cards screens, made the way Ink Away makes one: what its own
-- openCanvas builds when it opens them (main.lua openCanvas -> InkAwayView:new{ kui = ui }
-- and UIManager:show). That is the view those screens are drawn on -- it lays out its
-- canvas in initLayout, which is the `view` field cardsPageImage draws a deck's page in.
-- It is not ReaderInkView: that one is the view over the book being read, and needs the
-- Book (inkview.lua loadBookPage), which the Cards screens do not.
-- `kui`: the KOReader screen it is opened over (the reader, or the file browser -- the
-- screens are Ink Away's own and are drawn over either). No book is taken: the decks are
-- notebooks of their own, not the book being read.
-- nil when Ink Away cannot give one.
local function cardHost()
    if not readInk() then
        logger.warn("annotationsviewer: no canvas: Ink Away is not there")
        return nil
    end
    local ok, view = pcall(function()
        local ReaderUI = require("apps/reader/readerui")
        local FileManager = require("apps/filemanager/filemanager")
        local kui = (ReaderUI.instance or {}).document and ReaderUI.instance
            or (FileManager.instance or nil)
        local InkAwayView = require("ink/view")
        return InkAwayView:new{ kui = kui }
    end)
    if not (ok and view) then
        logger.warn("annotationsviewer: no canvas: the view could not be made;", tostring(view))
        return nil
    end
    return view
end

-- A row's ink as one side of a card ({ ops, box }), the shape its own "Cover-up card"
-- takes for a clip: its strokes copied, placed on a box of the ink's own size.
-- `why`: a line saying what went wrong, filled when nothing comes back (the two buttons
-- have nothing to say when they get nil, so the reason is kept for the log).
local function inkPart(note, why)
    local away = readInk()
    if not away then if why then why[#why + 1] = "Ink Away is not there" end; return nil end
    if not (note and note._ink) then if why then why[#why + 1] = "this row has no ink" end; return nil end
    local e = note._ink
    -- The ink is kept in the page's own units for a paging book (a PDF: its page's
    -- pixels, which can be much smaller than the screen's), on the screen's for a
    -- reflowing one (e.pw, annbuild.lua annPageInfo): brought to the screen's here,
    -- the size it was written at on the card -- the card's fit would otherwise cap
    -- the growth at Make.MAX_GROW and leave the ink small, with white around it.
    local k = 1
    if type(e.pw) == "number" and e.pw > 0 then
        k = Screen:getWidth() / e.pw
    end
    local ok_ops, ops = pcall(away.Preview.ops, e.src, e, k, 0, 0)
    if not ok_ops then if why then why[#why + 1] = "ops: " .. tostring(ops) end; return nil end
    if not (type(ops) == "table" and #ops > 0) then
        if why then why[#why + 1] = "its ink is no longer there" end
        return nil
    end
    local ok_copy, copy = pcall(function() return require("ink/cards/make").copyOps(ops) end)
    return { ops = ok_copy and copy or ops,
        box = { x0 = 0, y0 = 0, x1 = (e.w or 1) * k, y1 = (e.h or 1) * k } }
end

-- Where a card made from this row came from: the book, at the ink's place in it.
-- The book's checksum as KOReader keeps it, or nil: what keeps a position in one book
-- from matching a position in another (the same field the card entries sent for the
-- card making this list already had -- noteslist.lua md5Of).
local function bookMd5(file)
    if type(file) ~= "string" or file == "" then return nil end
    local ok, sum = pcall(function()
        local DocSettings = require("docsettings")
        local ds = DocSettings:open(file)
        return ds and ds:readSetting("partial_md5_checksum") or nil
    end)
    return ok and sum or nil
end

-- Where a card made from this row came from: the book, at the ink's place in it. The
-- shape Ink Away compares by (ink/cards/fromnotes.lua sameSource): pos0, and the book's
-- checksum beside it.
local function inkSource(note)
    local e = note._ink or {}
    -- (the place in the book: its xpointer when it has one -- the same for a reflowing
    -- book whatever the screen -- and, for a fixed-page book or ink on no words, the page
    -- and box, which is where it is too)
    local pos0 = e.xp
    if pos0 == nil and e.page then
        pos0 = table.concat({ "p", tostring(floor(e.page or 0)),
            tostring(floor((e.x or 0) + 0.5)), tostring(floor((e.y or 0) + 0.5)) }, ":")
    end
    return { kind = "book", file = note.book_path, title = note.book_title,
        authors = note.book_authors, md5 = bookMd5(note.book_path), pos0 = pos0 }
end

-- The card already made from this row, and the deck it is in: { path, id }. Found the
-- way Ink Away finds a duplicate. nil when there is none, or when there is no canvas to
-- ask with.
-- The card already made from this row, and the deck it is in: { path, id, kind }. Found
-- the way Ink Away finds a duplicate. `kind`: keep only cards of that kind ("basic" for
-- a question card, "cover" for a cover card) -- one row can have both, and each button is
-- about its own. nil when there is none, or when there is no canvas to ask with.
-- Every card made from this row, across every deck: { { path, id, kind }, ... }.
-- Not FromNotes.findExisting: that gives one card per annotation, which is what a run of
-- word cards wants (one card from one passage), but a row of ink can have two -- a
-- question card and a cover card, from the same ink -- and both have to be found, or the
-- second one made is never seen again.
-- nil when the decks cannot be read (Ink Away is not there to ask).
local function cardsOf(host, note)
    if not host then return nil end
    local ok, found = pcall(function()
        local FromNotes = require("ink/cards/fromnotes")
        local want = inkSource(note)
        local out = {}
        for _d, d in ipairs(host:cardsDecks() or {}) do
            local path = type(d) == "table" and d.path or d
            local doc = path and FromNotes.open(path)
            for _i, page in ipairs(doc and doc.nb and doc.nb.pages or {}) do
                local card = page.card
                if type(card) == "table" and type(card.src) == "table" then
                    -- (the same test Ink Away uses on a card's source: the place in the
                    -- book, and the book's checksum beside it)
                    local same = card.src.pos0 ~= nil and want.pos0 ~= nil
                        and tostring(card.src.pos0) == tostring(want.pos0)
                        and not (card.src.md5 and want.md5 and card.src.md5 ~= want.md5)
                    if same then
                        out[#out + 1] = { path = path, id = page.id,
                            kind = card.kind or "basic" } -- (no kind set is a basic card)
                    end
                end
            end
        end
        return out
    end)
    return ok and found or nil
end

-- The card of `kind` made from this row, or nil: { path, id, kind }. The kinds are
-- Ink Away's own: "basic" for a question card, "cover" for a cover card.
local function cardOf(host, note, kind)
    local all = cardsOf(host, note)
    if not all then return nil end
    for _i, c in ipairs(all) do
        if c.kind == kind then return c end
    end
    if #all > 0 then
        local seen = {}
        for _i, c in ipairs(all) do seen[#seen + 1] = c.kind .. "@" .. tostring(c.path) end
        logger.info("annotationsviewer: this ink has", table.concat(seen, ", "),
            "wanted", tostring(kind))
    end
    return nil
end

-- The card entries for what this row becomes, ready for Ink Away's own card making
-- (ink/cards/fromnotes.lua make): the ink as one side, the other side taken or left,
-- and `decided` -- the kind is what the button said, so nothing is asked about it.
-- `side` is where the ink goes ("front" for a cover card, "back" for a question card);
-- `text` goes on the other side when there is one.
local function cardEntry(note, side, text)
    local part = inkPart(note)
    if not part then return nil end
    local entry = { src = inkSource(note), decided = true, side = side }
    entry[side] = part
    if type(text) == "string" and text ~= "" then
        entry[side == "front" and "note" or "question"] = text
    end
    return entry
end

-- "Question card" for a row of ink: the reader types the question, then the card is
-- written -- the question on its front, the ink on its back. A row that already has a
-- card opens that card instead (Ink Away puts an existing card's own question there).
-- `ask(cb)`: show the field, call cb(text). Returns true when something was started.
function InkTab.questionCard(note, ask)
    if not inkPart(note) then
        logger.warn("annotationsviewer: no question card: this row has no ink", tostring(note and note.book_path))
        return false
    end
    -- (a question card was made from this ink already: open that card, where the question
    -- is, rather than asking for a second one. The canvas is only needed to open it, so it
    -- is asked for here and the ask below is not reached when one is found.)
    local view = cardHost()
    local had = view and cardOf(view, note, "basic")
    if had then
        -- (the card is there already: its deck's screen is opened with that card shown
        -- whole -- what a tap on it in the list does, the card with its place in the deck
        -- and the buttons under it (edit, pause, its cover, ask both ways, start again,
        -- delete). Nothing is opened for writing, and the card is shown at once rather
        -- than the list first.)
        local opened = pcall(function()
            local DeckView = require("ink/cards/ui/deckview")
            local screen = DeckView:new{ host = view, path = had.path, flash_open = false }
            for _i, c in ipairs(screen.cards or {}) do
                if c.page and c.page.id == had.id then screen.preview = c; break end
            end
            view:cardsShow(screen)
        end)
        if opened then return true end
    end
    if not ask then return false end
    return ask(function(text)
        if type(text) ~= "string" or text:match("^%s*$") then return true end
        local FromNotes = InkTab.cards()
        local entry = cardEntry(note, "back", text)
        if not (FromNotes and entry) then return false end
        -- Ink Away's own run of card making: it asks the deck (and nothing else about a
        -- decided entry), writes the card, and puts the record where cardOf will find it.
        local ok, why = pcall(FromNotes.make, { entry })
        if not ok then
            logger.warn("annotationsviewer: question card not made:", tostring(why))
            return false
        end
        return true
    end)
end

-- "Cover card" for a row of ink: the ink itself is the card, and Ink Away's cover
-- editor is opened on it to mark the parts to hide -- the one step a cover card needs
-- that its own card making cannot do. A row that already has a card opens that card's
-- cover instead. Returns true when something was started.
function InkTab.coverCard(note)
    local entry = cardEntry(note, "front")
    if not entry then
        logger.warn("annotationsviewer: no cover card: this row has no ink", tostring(note and note.book_path))
        return false
    end
    local FromNotes = InkTab.cards()
    if not FromNotes then return false end
    local view = cardHost()
    if not view then
        logger.warn("annotationsviewer: no cover card: Ink Away gave no canvas")
        return false
    end
    -- (a cover card was made from this ink already: open its cover, rather than making a
    -- second one. Only a cover card -- a question card made from the same ink is another
    -- card, and its front is the question, not the ink to hide parts of.)
    local had = cardOf(view, note, "cover")
    if had then
        pcall(function() view:cardsCoverEdit(had.path, had.id) end)
        return true
    end
    -- (a new one: the card is written, then its cover editor opens on it. The canvas is
    -- needed for that editor -- it draws the card to mark the parts on)
    if InkTab._cover_view and InkTab._cover_view ~= view then
        pcall(function() InkTab._cover_view:cardsEnd() end)
    end
    InkTab._cover_view = view
    local ok = pcall(function()
        view:cardsChooseDeck(nil, function(path)
            local index, doc = view:cardsAddTo(path, { front = entry.front, src = entry.src,
                decided = true })
            if not index then return view:cardsDone() end
            local page = doc and doc.nb and doc.nb.pages[index]
            if page and page.id then view:cardsCoverEdit(path, page.id) end
        end)
    end)
    return ok
end

------------------------------------------------------------------------------
-- The decks: Ink Away's own Cards screens.
------------------------------------------------------------------------------

function InkTab.openDecks()
    if not readInk() then return false end
    -- Ink Away's Cards screens are opened by an event it puts in its menu and in KOReader's
    -- gestures: main.lua registers "InkAwayCards" (the action "inkaway_cards") and its
    -- onInkAwayCards handles it. Sending that event is what a gesture set to it does, and
    -- it needs no plugin instance -- which is what asking ui["ink-away"] was after, and
    -- what came back was not the plugin at all.
    local ok, why = pcall(function()
        local Event = require("ui/event")
        local UIManager = require("ui/uimanager")
        UIManager:broadcastEvent(Event:new("InkAwayCards"))
    end)
    if not ok then
        logger.warn("annotationsviewer: the decks did not open:", tostring(why))
        return false, tostring(why)
    end
    return true
end

------------------------------------------------------------------------------
-- Going to ink and erasing it
------------------------------------------------------------------------------

-- The file the reader open now is showing, or nil when no book is open.
local function openReaderFile()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok and ReaderUI and ReaderUI.instance
    local file = ui and ui.document and ui.document.file
    return type(file) == "string" and file ~= "" and file or nil
end

-- Go to annotation `e` in the book already open: the place, then the ink outlined for a
-- moment -- what Ink Away's Book:annGoto does, done here through KOReader's own events
-- since that Book is not reachable from a list of all books.
local function goInOpenBook(e)
    local ok_ui, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok_ui and ReaderUI and ReaderUI.instance
    if not ui then return false end
    local ok_event, Event = pcall(require, "ui/event")
    if not ok_event then return false end
    local ok = pcall(function()
        if ui.link and ui.link.addCurrentLocationToStack then
            pcall(ui.link.addCurrentLocationToStack, ui.link)
        end
        if ui.rolling and e.xp then
            ui:handleEvent(Event:new("GotoXPointer", e.xp, e.xp))
        elseif e.page then
            ui:handleEvent(Event:new("GotoPage", e.page))
        end
    end)
    return ok
end


-- Ink Away's own way of opening a book at one of its annotations (ink/annot/jump.lua,
-- what its browser's "Go to the annotation" does): the book opens and the reader goes
-- there and outlines the ink for a moment. Returns true when it was asked for.
function InkTab.goTo(note)
    local e = type(note) == "table" and note._ink
    if not (e and note.book_path) then return false end
    -- (the book is the one open now -- its source was read from it, so it has `book`:
    -- the reader goes there and outlines the ink, and the book is not opened again)
    local src = e.src
    if src and src.book and type(src.book.annGoto) == "function" then
        local went = pcall(src.book.annGoto, src.book, e)
        if went then return true end
    end
    -- The book open in KOReader, read from its files (a list of all books opens no Ink
    -- Away view, so there is no Book to ask): go there in that reader. Ink Away's own
    -- jump would open the book again -- ReaderUI:showReader -- even when it is the one
    -- already open, so it is only used for another book.
    local here = openReaderFile()
    if here and here == note.book_path then
        return goInOpenBook(e)
    end
    local ok, Jump = pcall(require, "ink/annot/jump")
    if not (ok and type(Jump) == "table" and type(Jump.open) == "function") then return false end
    return pcall(Jump.open, note.book_path, e)
end

-- Ink Away's own way of erasing an annotation (Source:delete, what its browser's
-- "Delete the annotation" does): the ink goes out of the book's pages, and with it the
-- row. Returns whether it went. The rows read are dropped first, so the next time they
-- are asked for they come from the ink as it now is.
-- A short line at the top of the screen, in Ink Away's own way (its view's showNotice is
-- what its own screens say such things with). A canvas is not needed: it draws nothing.
function InkTab.tell(text, timeout)
    if not readInk() then return false end
    return pcall(function()
        local InkAwayView = require("ink/view")
        local host = setmetatable({ screen_w = Device.screen:getWidth(),
            screen_h = Device.screen:getHeight(), closing = false }, { __index = InkAwayView })
        host:showNotice(text, timeout)
    end)
end

function InkTab.delete(note)
    local e = type(note) == "table" and note._ink
    local src = e and e.src
    if not (e and src and type(src.delete) == "function") then
        logger.warn("annotationsviewer: no ink delete: the row has no source that deletes")
        return false
    end
    -- When this book is the one open, the ink is left to the reader's own Ink Away
    -- (Book:annDelete): the page keeps drawing what that Book holds, so a delete that
    -- only wrote the file would leave the strokes on the page until the book was opened
    -- again. The reader's Book is found the same way the canvas finds it.
    local book = InkTab.bookFor(note)
    if book and type(book.annDelete) == "function" then
        local ok, gone = pcall(function()
            local under = {}
            for _i, k in ipairs(e.keys or {}) do under[k] = true end
            return book:annDelete(under)
        end)
        if ok and gone then
            InkTab.forget()
            InkTab.tell(_("Ink erased."))
            return true
        end
        logger.warn("annotationsviewer: the reader's ink delete did not go through:",
            tostring(ok and gone or "error"))
    end
    local del_ok, del_done = pcall(src.delete, src, e)
    if del_ok and del_done then
        InkTab.forget()
        InkTab.tell(_("Ink erased."))
        return true
    end
    logger.warn("annotationsviewer: the ink was not deleted (the book is not open);",
        "keys", tostring(type(e.keys) == "table" and #e.keys or 0),
        "sidecar", tostring(src.sidecar), "file", tostring(src.file),
        "ok", tostring(del_ok), "why", tostring(del_done))
    return false
end

return InkTab
