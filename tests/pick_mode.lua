-- 选择模式：勾选任意几条，只对这几条导出/制卡
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 复现 pickKey / togglePick / pickedNotes / pickCount 的逻辑
local function newList(notes)
    local l = { pick_on = false, picked = nil, filtered_notes = notes }
    function l:pickKey(n) return n.datetime and (n.datetime .. "|" .. tostring(n.pos0)) end
    function l:setPickMode(on)
        self.pick_on = on and true or false
        if not self.pick_on then self.picked = nil else self.picked = self.picked or {} end
        return self.pick_on
    end
    function l:togglePick(n)
        local k = self:pickKey(n)
        if not k then return end
        self.picked = self.picked or {}
        self.picked[k] = (not self.picked[k]) or nil
    end
    function l:pickedNotes()
        local out = {}
        if not self.picked then return out end
        for _i, n in ipairs(self.filtered_notes or {}) do
            if self.picked[self:pickKey(n)] then out[#out + 1] = n end
        end
        return out
    end
    function l:pickCount()
        local n = 0
        for _k, v in pairs(self.picked or {}) do if v then n = n + 1 end end
        return n
    end
    function l:currentNotes()
        if self.pick_on then return self:pickedNotes() end
        return self.filtered_notes or {}
    end
    return l
end

local notes = {}
for i = 1, 5 do
    notes[i] = { datetime = "2026-01-0" .. i .. " 10:00:00", pos0 = "pos" .. i, text = "第" .. i .. "条" }
end

-- 1. 关着的时候：用整个列表
local l1 = newList(notes)
l1:setPickMode(false)
ok(#l1:currentNotes() == 5, "没在选择模式时用全部 5 条")

-- 2. 打开选择模式：初始一条都没选
local l2 = newList(notes)
l2:setPickMode(true)
ok(l2.pick_on == true, "选择模式打开")
ok(l2:pickCount() == 0, "初始 0 条")
ok(#l2:currentNotes() == 0, "初始 currentNotes 为空")

-- 3. 勾选第 2、4 条
l2:togglePick(notes[2])
l2:togglePick(notes[4])
ok(l2:pickCount() == 2, "勾了 2 条")
local picked = l2:pickedNotes()
ok(#picked == 2, "pickedNotes 返回 2 条")
ok(picked[1] == notes[2] and picked[2] == notes[4], "顺序和原列表一致")

-- 4. 再点一次取消
l2:togglePick(notes[2])
ok(l2:pickCount() == 1, "取消后剩 1 条")
ok(l2:pickedNotes()[1] == notes[4], "剩下的是第 4 条")

-- 5. 退出选择模式：清空
l2:setPickMode(false)
ok(l2.picked == nil, "退出后清空")
ok(#l2:currentNotes() == 5, "退出后回到全部")

-- 6. 只有筛选后的那几条可选
local l3 = newList({ notes[1], notes[3] })   -- 筛选后只剩两条
l3:setPickMode(true)
l3:togglePick(notes[1])
ok(l3:pickCount() == 1, "筛选后列表里勾 1 条")
ok(#l3:pickedNotes() == 1 and l3:pickedNotes()[1] == notes[1], "只返回筛选范围内且被勾的")

-- 7. 勾了但被筛选掉的，不算
local l4 = newList({ notes[2], notes[3] })
l4:setPickMode(true)
l4:togglePick(notes[1])   -- 不在当前筛选范围
ok(l4:pickCount() == 1, "勾选计数包含它")
ok(#l4:pickedNotes() == 0, "但 pickedNotes 不返回范围外的")

print(string.format("pick_mode: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
