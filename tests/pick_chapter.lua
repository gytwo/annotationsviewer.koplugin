-- 选择模式：点章节标题，按章节筛选的同一套判断来勾选（不隐藏其他行）
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 与 NoteItemWidget.chapterMatches 相同
local function chapterMatches(note, only, hide)
    local chapter = note and note.chapter
    if only and next(only) then
        if not (chapter and only[chapter]) then return false end
    end
    if hide and next(hide) then
        if chapter and hide[chapter] then return false end
    end
    return true
end

local TOC = {
    { title = "第一部分", depth = 1 },
    { title = "第一章", depth = 2 },
    { title = "第二章", depth = 2 },
    { title = "第二部分", depth = 1 },
    { title = "第三章", depth = 2 },
}

-- 与 NotesListWidget:chapterTitles 相同
local function chapterTitles(chapter)
    local start_i, mine
    for i, item in ipairs(TOC) do
        if item.title == chapter then start_i, mine = i, item.depth; break end
    end
    if not start_i then return { [chapter] = true } end
    local titles = {}
    for i = start_i, #TOC do
        local item = TOC[i]
        if i > start_i and item.depth <= mine then break end
        titles[item.title] = true
    end
    return titles
end

local function newList(notes)
    local l = { pick_on = true, picked = {}, filtered_notes = notes }
    function l:pickKey(n) return tostring(n.id) end
    function l:togglePick(n)
        local k = self:pickKey(n)
        self.picked[k] = (not self.picked[k]) or nil
    end
    function l:pickedNotes()
        local out = {}
        for _i, n in ipairs(self.filtered_notes or {}) do
            if self.picked[self:pickKey(n)] then out[#out + 1] = n end
        end
        return out
    end
    function l:pickCount() local n = 0; for _k, v in pairs(self.picked) do if v then n = n + 1 end end; return n end
    function l:togglePickChapter(chapter)
        if not chapter or chapter == "" then return end
        local titles = chapterTitles(chapter)
        self.picked = self.picked or {}
        local inside = {}
        for _i, n in ipairs(self.filtered_notes or {}) do
            if chapterMatches(n, titles) then inside[#inside + 1] = n end
        end
        if #inside == 0 then return end
        local all = true
        for _i, n in ipairs(inside) do
            if not self.picked[self:pickKey(n)] then all = false end
        end
        for _i, n in ipairs(inside) do
            local key = self:pickKey(n)
            if key then self.picked[key] = (not all) or nil end
        end
    end
    return l
end

local notes = {
    { id = 1, chapter = "第一章" }, { id = 2, chapter = "第一章" }, { id = 3, chapter = "第一章" },
    { id = 4, chapter = "第二章" }, { id = 5, chapter = "第二章" },
    { id = 6, chapter = "第三章" }, { id = 7, chapter = "第三章" },
}

-- 1. chapterTitles：一级含其下二级
local t1 = chapterTitles("第一部分")
ok(t1["第一部分"] and t1["第一章"] and t1["第二章"], "一级标题含自己和两个二级标题")
ok(not t1["第二部分"] and not t1["第三章"], "不含下一个部分")

-- 2. 二级只含自己
local t2 = chapterTitles("第一章")
ok(t2["第一章"] and not t2["第二章"], "二级标题只含自己")

-- 3. 点一级标题：选中其下所有
local l = newList(notes)
l:togglePickChapter("第一部分")
ok(l:pickCount() == 5, "一级标题选中 5 条，得到 " .. l:pickCount())

-- 4. 点二级标题：只选该章
local l2 = newList(notes)
l2:togglePickChapter("第一章")
ok(l2:pickCount() == 3, "二级标题选中 3 条，得到 " .. l2:pickCount())

-- 5. 每行仍然显示（不隐藏）
ok(#l2.filtered_notes == 7, "列表仍是 7 条（不隐藏）")

-- 6. 逐条取消
l:togglePick(notes[2])
ok(l:pickCount() == 4, "取消一条后剩 4 条，得到 " .. l:pickCount())

-- 7. 其他章节手选的保留
local l3 = newList(notes)
l3:togglePick(notes[6])
l3:togglePickChapter("第一部分")
ok(l3:pickCount() == 6, "5 + 手选 1 = 6，得到 " .. l3:pickCount())

-- 8. 全选后再点：全取消
l3:togglePickChapter("第一部分")
ok(l3:pickCount() == 1, "取消整部分后只剩手选的 1 条，得到 " .. l3:pickCount())

-- 9. 筛选后没有该章：不动
local l4 = newList({ notes[6], notes[7] })
l4:togglePickChapter("第一部分")
ok(l4:pickCount() == 0, "范围内没有条目时不动")

print(string.format("pick_chapter: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
