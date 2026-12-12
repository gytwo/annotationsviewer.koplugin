-- 从目录切回全部后，翻页不应该回目录
package.path = "./?.lua;" .. package.path

local checks, failures = 0, 0
local function ok(c, w)
    checks = checks + 1
    if not c then failures = failures + 1; print("FAIL: " .. w) end
end

-- 复现 setNotesPresence / tabKey
local function newList()
    local l = { active_filter = { notes_presence = "toc" }, current_page = 3, total_pages = 5 }
    function l:tabKey()
        local presence = self.active_filter and self.active_filter.notes_presence
        local totals = self.tab_totals
        if presence == "bookmarks" or presence == "custom" or presence == "toc" then return presence end
        if presence and totals and totals[presence] then return presence end
        return "all"
    end
    function l:setNotesPresence(key)
        if key == "all" then key = nil end
        self.active_filter = self.active_filter or {}
        if self.active_filter.notes_presence == key then return end
        self.active_filter.notes_presence = key
        self.current_page = 1
    end
    function l:setPickMode(on)
        self.pick_on = on and true or false
        if not self.pick_on then
            self.picked = nil
            if self.active_filter then
                self.active_filter.only_picked = nil
                if not next(self.active_filter) then self.active_filter = nil end
            end
        else
            self.picked = self.picked or {}
        end
        self.current_page = 1
    end
    return l
end

-- 1. 在目录页签
local l = newList()
ok(l:tabKey() == "toc", "初始在目录")

-- 2. 切回全部
l:setNotesPresence("all")
ok(l:tabKey() == "all", "切回全部后 tabKey 是 all，得到 " .. l:tabKey())
ok(l.active_filter.notes_presence == nil, "notes_presence 被清为 nil")

-- 3. 再切到选择模式
l:setPickMode(true)
ok(l:tabKey() == "all", "开选择模式后仍在全部，得到 " .. l:tabKey())

-- 4. 退出选择模式
l:setPickMode(false)
ok(l:tabKey() == "all", "退出选择模式后仍在全部，得到 " .. l:tabKey())

print(string.format("toc_back: %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
