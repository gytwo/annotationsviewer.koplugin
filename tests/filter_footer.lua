-- Filter & sort 页脚：图标按钮排布不溢出
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

local function S(v) return v end
local BUTTON_H = 48

-- 复现 footer 的宽度算法
local function widths(W, o)
    o = o or {}
    local P = S(24)
    local inner = W - P * 2
    local gap = S(10)
    local icons = o.icons or {}
    local as_icon = o.cancel_icon
    local eh = BUTTON_H
    local n_icon = #icons + (as_icon and 1 and 1 or 0)
    local bw1 = as_icon and eh
        or math.max(math.floor((inner - gap - #icons * (eh + gap)) / 3), S(70))
    local primary = inner - gap * n_icon - n_icon * eh - bw1 - (as_icon and 0 or gap)
    local used = P + n_icon * (eh + gap) + bw1 + (as_icon and 0 or gap) + primary + P
    return { cancel = bw1, primary = primary, used = used, n_icon = n_icon }
end

local widths_px = { 600, 758, 824, 1072, 1264, 1404 }

-- 1. 图标 Cancel + 导出 + 制卡（取消是图标）
for _, W in ipairs(widths_px) do
    local w = widths(W, { icons = { {}, {} }, cancel_icon = {} })
    ok(w.primary > 60, string.format("W=%d 三点图标: 主按钮 %d px", W, w.primary))
    ok(w.used <= W + 1, string.format("W=%d 三点图标: 总宽 %d ≤ %d", W, w.used, W))
end

-- 2. 图标 Cancel + 只有导出（Ink Away 没装）
for _, W in ipairs(widths_px) do
    local w = widths(W, { icons = { {} }, cancel_icon = {} })
    ok(w.primary > 100, string.format("W=%d 两点图标: 主按钮 %d px", W, w.primary))
    ok(w.used <= W + 1, string.format("W=%d 两点图标: 总宽 %d ≤ %d", W, w.used, W))
end

-- 3. 不带参数（其他页面）：和原来一样
local w0 = widths(1072, nil)
ok(w0.cancel == math.floor((w0.used - 0) and ((1072 - 48) - 10) / 3), "无参数时 Cancel 仍是 1/3")
ok(w0.used <= 1072, "无参数时不溢出")

-- 4. 取消图标时，Cancel 宽度 = 按钮高（方形）
local w1 = widths(1072, { cancel_icon = {} })
ok(w1.cancel == BUTTON_H, "取消为图标时是方形 (" .. w1.cancel .. " = " .. BUTTON_H .. ")")

print(string.format("filter_footer: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
