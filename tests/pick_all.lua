-- 选择模式：筛选行的「全选」——全选当前页签（筛选后）的全部内容，目录页签即全部章节的标注
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 复现 pickAllTargets / allPickedHere / togglePickAll 的逻辑（notes_list 是所有页签的全部行）
-- toc 给定时表示目录页签：它的全部章节是这些标题
local function newList(notes, filtered, toc)
    local l = { pick_on = true, picked = {}, pick_order = {},
        notes_list = notes, filtered_notes = filtered or notes, toc = toc }
    function l:pickKey(n) return n.datetime .. "|" .. tostring(n.pos0) end
    function l:pickCount()
        local n = 0
        for _k, v in pairs(self.picked) do if v then n = n + 1 end end
        return n
    end
    function l:togglePick(n)
        local k = self:pickKey(n)
        self.picked[k] = (not self.picked[k]) or nil
        if self.picked[k] then self.pick_order[#self.pick_order + 1] = k
        else
            for i, v in ipairs(self.pick_order) do
                if v == k then table.remove(self.pick_order, i); break end
            end
        end
    end
    function l:pickAllTargets()
        local rows = self.filtered_notes or {}
        if not self.toc then return rows end
        local titles = {}
        for _i, item in ipairs(self.toc) do
            if item.title and item.title ~= "" then titles[item.title] = true end
        end
        if not next(titles) then return rows end
        local out = {}
        for _i, n in ipairs(rows) do
            if n.chapter and titles[n.chapter] then out[#out + 1] = n end
        end
        return out
    end
    function l:allPickedHere(targets)
        local rows = targets or self:pickAllTargets()
        if #rows == 0 or not self.picked then return false, false end
        local picked_n = 0
        for _i, n in ipairs(rows) do
            if self.picked[self:pickKey(n)] then picked_n = picked_n + 1 end
        end
        return picked_n == #rows, picked_n > 0
    end
    function l:togglePickAll()
        local rows = self:pickAllTargets()
        local keys, seen = {}, {}
        for _i, n in ipairs(rows) do
            local key = self:pickKey(n)
            if key and not seen[key] then
                seen[key] = true
                keys[#keys + 1] = key
            end
        end
        if #keys == 0 then return end
        local all = true
        for _i, key in ipairs(keys) do
            if not self.picked[key] then all = false; break end
        end
        local on = not all
        for _i, key in ipairs(keys) do
            if on then
                self.picked[key] = true
                local exists = false
                for _, k in ipairs(self.pick_order) do if k == key then exists = true; break end end
                if not exists then self.pick_order[#self.pick_order + 1] = key end
            else
                self.picked[key] = nil
                for idx, k in ipairs(self.pick_order) do
                    if k == key then table.remove(self.pick_order, idx); break end
                end
            end
        end
    end
    return l
end

local notes = {}
for i = 1, 5 do
    notes[i] = { datetime = "2026-01-0" .. i .. " 10:00:00", pos0 = "pos" .. i, chapter = "第" .. i .. "章" }
end

-- 1. 一条都没选：全选当前页签的全部
local l1 = newList(notes)
ok(not l1:allPickedHere(), "空选区不算已全选")
l1:togglePickAll()
ok(l1:pickCount() == 5, "全选得到 5 条，得到 " .. l1:pickCount())
ok(l1:allPickedHere(), "全选后 allPickedHere")
ok(#l1.pick_order == 5 and l1.pick_order[1] == l1:pickKey(notes[1]), "按列表顺序记下勾选顺序")

-- 2. 再点一次：当前页签全取消
l1:togglePickAll()
ok(l1:pickCount() == 0 and #l1.pick_order == 0, "再点全取消")

-- 3. 手选过几条：全选补上其余的，原有顺序保留
local l2 = newList(notes)
l2:togglePick(notes[2])
l2:togglePick(notes[4])
local l2_all, l2_any = l2:allPickedHere()
ok(not l2_all and l2_any, "部分勾选：未全选，但有选中")
l2:togglePickAll()
ok(l2:pickCount() == 5, "补齐全选得到 5 条")
ok(l2.pick_order[1] == l2:pickKey(notes[2]) and l2.pick_order[2] == l2:pickKey(notes[4]), "手选的顺序保留在最前")
ok(#l2.pick_order == 5, "勾选顺序没有重复")

-- 4. 只看筛选后的行：被筛掉的不选
local l3 = newList(notes, { notes[1], notes[3], notes[5] })
l3:togglePickAll()
ok(l3:pickCount() == 3, "只选筛选后的 3 条，得到 " .. l3:pickCount())
ok(not l3.picked[l3:pickKey(notes[2])], "筛掉的第 2 条不选")

-- 5. 别的页签已选的行保留：全选只加当前页签，取消只清当前页签
local other = { datetime = "2026-02-01 10:00:00", pos0 = "other", chapter = "别的" }
local all = { notes[1], notes[2], notes[3], notes[4], notes[5], other }
local l4 = newList(all, notes)
l4:togglePick(other)
l4:togglePickAll()
ok(l4:pickCount() == 6, "当前 5 条 + 别的页签 1 条 = 6")
l4:togglePickAll()
ok(l4:pickCount() == 1 and l4.picked[l4:pickKey(other)], "只取消当前页签，别的页签保留")

-- 6. 目录页签：全选所有章节（包含折叠起来的）的标注，不在任何章节里的行不选
local TOC = { { title = "第1章" }, { title = "第2章" }, { title = "第3章" },
    { title = "第4章" }, { title = "第5章" }, { title = "第6章" } }
notes[6] = { datetime = "2026-01-06 10:00:00", pos0 = "pos6", chapter = "" }
notes[7] = { datetime = "2026-01-07 10:00:00", pos0 = "pos7", chapter = "第6章" }
local l5 = newList(notes, notes, TOC)
ok(#l5:pickAllTargets() == 6, "目录页签只选 TOC 章节里的行，得到 " .. #l5:pickAllTargets())
l5:togglePickAll()
ok(l5:pickCount() == 6 and l5:allPickedHere(), "目录页签全选所有章节，得到 " .. l5:pickCount())
ok(not l5.picked[l5:pickKey(notes[6])], "不属于任何章节的行不选")
l5:togglePickAll()
ok(l5:pickCount() == 0, "目录页签再点全取消")

-- 7. 当前页签没有内容：不动，也不显示全选
local l6 = newList(notes, {})
l6:togglePickAll()
ok(l6:pickCount() == 0, "空页签全选不动")

print(string.format("pick_all: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
