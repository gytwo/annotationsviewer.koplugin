-- 「只看已选」：筛选条里的胶囊与筛选逻辑
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 复现 applyFilter 里那把判断
local function matches(note, af, picked, pickKey)
    local match = true
    if af and af.only_picked then
        match = picked and picked[pickKey(note)] and true or false
    end
    return match
end

local function key(n) return tostring(n.id) end

local notes = { { id = 1 }, { id = 2 }, { id = 3 }, { id = 4 }, { id = 5 } }

-- 1. 没开「只看已选」：全部显示
local af = {}
ok(matches(notes[1], af, nil, key) == true, "没开时不过滤")

-- 2. 开了「只看已选」：只显示勾选的
local picked = { ["2"] = true, ["4"] = true }
local af2 = { only_picked = true }
local shown = {}
for _i, n in ipairs(notes) do
    if matches(n, af2, picked, key) then shown[#shown + 1] = n.id end
end
ok(#shown == 2, "只显示 2 条")
ok(shown[1] == 2 and shown[2] == 4, "是第 2、4 条")

-- 3. 开了但一条没选：全空
local shown2 = {}
for _i, n in ipairs(notes) do
    if matches(n, { only_picked = true }, {}, key) then shown2[#shown2 + 1] = n.id end
end
ok(#shown2 == 0, "没勾选时列表为空")

-- 4. 退出选择模式会清掉它
local af3 = { only_picked = true }
-- setPickMode(false) 做的事
af3.only_picked = nil
if not next(af3) then af3 = nil end
ok(af3 == nil, "退出时清掉 only_picked，空表变 nil")

-- 5. 有其他筛选时保留它们，只清 only_picked
local af4 = { only_picked = true, books = { ["书A"] = true } }
af4.only_picked = nil
if not next(af4) then af4 = nil end
ok(af4 ~= nil and af4.books ~= nil, "其他筛选保留")

print(string.format("pick_only: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
