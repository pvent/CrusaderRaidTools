-- Raid marks: the fixed ones on players, and the marks page. Marks on mobs are given in AutoMark.lua.
local _, ns = ...
ns.Feature("marks")

local M = ns.marks
local NAMES, parseMarks, reserved, mayMark = M.NAMES, M.Parse, M.Reserved, M.MayMark
local packList, raidHere, packRule, validMob, raidByKey = M.List, M.RaidHere, M.Rule, M.ValidMob, M.raidByKey
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local KEYS = { ALT = "Alt", CTRL = "Ctrl", SHIFT = "Shift" }
local RETRY = 5         -- seconds between two tries on the same player
local QUICK = 20        -- a mark lost again within this time counts as a reversal
local MAX_TRIES = 3     -- then somebody else wants it differently, so stop
local PACK_ROWS = 14

local win
local page = "PLAYERS"  -- or the key of a raid
local packOffset = 0
local lastRaid = {}     -- [tier label] = raid shown last
local tries = {}        -- [player guid] = { t, n }
local yielded = {}      -- [icon] = true: user moved or cleared this mark by hand
local paused            -- why the fixed marks are not being kept

local function resume()
    wipe(tries)
    wipe(yielded)
    paused = nil
end

local function killOrder() return parseMarks(ns.set.markOrder) end

---------------------------------------------------------------- fixed marks on players

-- [icon] = roster entry. A player on two rows only gets the first one.
local function fixedMarks()
    local ready, out = {}, {}
    for _, m in ipairs(ns.roster) do
        if m.online and not m.dead then ready[m.name:lower()] = m end
    end
    for icon = 8, 1, -1 do
        for _, name in ipairs(ns.SplitList(ns.db.marks[icon] or "")) do
            name = name:lower()
            if ready[name] then
                out[icon], ready[name] = ready[name], nil
                break
            end
        end
    end
    return out
end

function M.OnManualMark(unit, guid, icon)
    if not ns.set.markKeep then return end
    local marks = fixedMarks()
    if icon and icon > 0 and marks[icon] and marks[icon].guid ~= guid then
        yielded[icon] = true
    elseif icon == 0 then
        for i, m in pairs(marks) do
            if m.guid == guid then yielded[i] = true end
        end
    end
end

local function keepMarks()
    if not ns.set.markKeep or not IsInGroup() then resume() return end
    if paused or not mayMark() or not M.AmPrimary() then return end
    local now = GetTime()
    for icon, m in pairs(fixedMarks()) do
        if not yielded[icon] then
            local try = tries[m.guid]
            if GetRaidTargetIndex(m.unit) ~= icon and UnitIsVisible(m.unit) and (not try or now - try.t >= RETRY) then
                local n = try and now - try.t < QUICK and try.n + 1 or 1
                if n > MAX_TRIES then
                    paused = "Paused: the mark on " .. m.name .. " keeps getting changed."
                    ns.Say(string.format("The %s mark on %s keeps getting changed, probably by another addon or player. "
                        .. "Fixed marks are paused until you change them or press 'Mark now'.", NAMES[icon]:lower(), m.name))
                    return
                end
                tries[m.guid] = { t = now, n = n }
                M.AutoSetMark(m.unit, icon)
            end
        end
    end
end

local function markNow()
    if not next(ns.db.marks) then ns.Say("No fixed marks yet. Type player names next to an icon.") return end
    local ok, why = mayMark()
    if not ok then ns.Say(why) return end
    resume()
    ns.UpdateRoster()
    local n, missing, marks = 0, {}, fixedMarks()
    for icon = 8, 1, -1 do
        local m = marks[icon]
        if m then
            n = n + 1
            if GetRaidTargetIndex(m.unit) ~= icon then
                tries[m.guid] = { t = GetTime(), n = 1 }
                SetRaidTarget(m.unit, icon)
            end
        elseif ns.db.marks[icon] then
            missing[#missing + 1] = NAMES[icon]:lower()
        end
    end
    ns.Say(string.format("Fixed marks set: %d.%s", n, #missing > 0 and " Nobody available for: " .. table.concat(missing, ", ") .. "." or ""))
end

-- A mark can only be on one unit, so take all of them myself and then drop the last one.
local function clearMarks()
    local ok, why = mayMark()
    if not ok then ns.Say(why) return end
    M.Cleared()
    if ns.set.markKeep and next(ns.db.marks) then
        paused = "Paused after clearing. 'Mark now' starts again."
        ns.Say("Marks cleared. Fixed marks are paused until you change them or press 'Mark now'.")
    end
    for icon = 1, 8 do
        if GetRaidTargetIndex("player") ~= icon then SetRaidTarget("player", icon) end
    end
    local function drop() -- the client only knows its own mark once the server has answered
        if GetRaidTargetIndex("player") and (paused or not ns.set.markKeep) then SetRaidTarget("player", 0) end
    end
    C_Timer.After(0.5, drop)
    C_Timer.After(2, drop)
end

M.ClearAll = clearMarks

ns.On("PLAYER_ENTERING_WORLD", function()
    ns.db.marks.packs = nil -- from a test version
    local raid = raidHere()
    if raid then page, packOffset = raid.key, 0 end
end)

---------------------------------------------------------------- chat

local function post()
    ns.UpdateRoster()
    local lines, order = {}, {}
    for _, icon in ipairs((killOrder())) do
        if not reserved(icon) then order[#order + 1] = "{rt" .. icon .. "}" end
    end
    if #order > 0 then lines[1] = "Kill order: " .. table.concat(order, " > ") end
    local marks, text = fixedMarks(), nil
    for icon = 8, 1, -1 do
        if marks[icon] then
            text = (text and text .. ", " or "Fixed marks: ") .. "{rt" .. icon .. "} " .. marks[icon].name
            if #text > 200 then lines[#lines + 1], text = text, nil end
        end
    end
    lines[#lines + 1] = text
    if #lines == 0 then ns.Say("Nothing to post: no kill order and no fixed marks.") return end
    if not IsInGroup() then -- only real chat turns {rt8} into an icon
        for i, line in ipairs(lines) do lines[i] = line:gsub("{rt(%d)}", "|T" .. ICON .. "%1:0|t") end
    end
    ns.Chat(lines, "GROUP")
end

---------------------------------------------------------------- window

local fields, toggles, packRows = {}, {}, {}
local GROUP = {
    kill = { title = "Kill first", button = "Kill", r = 0.95, g = 0.4, b = 0.4 },
    cc = { title = "Must CC", button = "CC", r = 0.4, g = 0.75, b = 1 },
    other = { title = "Others: only when a mark is left", button = "Other", r = 0.65, g = 0.65, b = 0.65 },
}

-- The list as shown: a heading per group, and its mobs below it.
local function packLines(raid)
    local lines, list = {}, packList(raid)
    for _, group in ipairs(M.GROUPS) do
        local n = 0
        lines[#lines + 1] = { group = group }
        local head = lines[#lines]
        for _, r in ipairs(list) do
            if (GROUP[r.group] and r.group or "other") == group then
                n = n + 1
                lines[#lines + 1] = { group = group, rule = r }
            end
        end
        head.count = n
        if n == 0 then lines[#lines] = nil end
    end
    return lines, #list
end

local function refresh()
    if not win or not win:IsShown() then return end
    local raid = raidByKey[page]
    local function light(b, on) b.text:SetTextColor(on and 0.31 or 0.8, on and 0.76 or 0.8, on and 0.97 or 0.8) end
    light(win.playersTab, not raid)
    for i, b in ipairs(win.tierTabs) do light(b, raid and raid.tier == ns.PACK_TIERS[i]) end
    win.playersPage:SetShown(not raid)
    win.packsPage:SetShown(raid ~= nil)

    for _, t in ipairs(toggles) do t.tick:SetShown(ns.set[t.key]) end
    local key = KEYS[ns.set.markKey] or "Alt"
    toggles[2].text:SetText("Mark mobs I point at while holding " .. key)
    toggles[4].text:SetText("Hold " .. key .. " and point to pick another pack")
    local status, active = M.Status()
    win.role:SetText(status)
    win.role:SetTextColor(active and 0.4 or 0.75, active and 0.85 or 0.75, active and 0.45 or 0.75)
    win.roleButton.text:SetText(active and "Slave mode" or "Take over")

    if not raid then
        for _, e in ipairs(fields) do
            if not e:HasFocus() and e:GetText() ~= e.get() then e:SetText(e.get()) end
        end
        local marks = fixedMarks()
        for icon, fs in pairs(win.who) do
            fs:SetText(marks[icon] and marks[icon].name or ns.db.marks[icon] and "nobody here" or "")
            if marks[icon] then fs:SetTextColor(0.4, 0.85, 0.45) else fs:SetTextColor(0.6, 0.6, 0.6) end
        end
        local order, unknown = killOrder()
        if #unknown > 0 then
            win.order:SetText("|cfff26666Not understood: " .. table.concat(unknown, ", ") .. "|r")
        elseif #order == 0 then
            win.order:SetText("|cfff26666No marks in the kill order, so mobs are not marked.|r")
        else
            win.order:SetText("A mark is free again when its mob dies or the fight is over.")
        end
        local ok, why = mayMark()
        win.status:SetText(not ok and why or ns.set.markKeep and paused or "")
    else
        lastRaid[raid.tier.label] = raid
        for i, b in ipairs(win.raidTabs) do
            local r = raid.tier.raids[i]
            b:SetShown(r ~= nil)
            if r then b.text:SetText(r.label) light(b, r == raid) end
        end
        local lines, count = packLines(raid)
        local unknown = {}
        local last = math.max(0, #lines - PACK_ROWS)
        packOffset = math.max(0, math.min(packOffset, last))
        for _, r in ipairs(packList(raid)) do for _, word in ipairs(select(2, parseMarks(r.marks))) do unknown[#unknown + 1] = word end end
        for i, row in ipairs(packRows) do
            local line = lines[i + packOffset]
            local r = line and line.rule
            row:SetShown(line ~= nil)
            row.rule = r
            for _, part in ipairs(row.parts) do part:SetShown(r ~= nil) end
            row.head:SetShown(line ~= nil and not r)
            if line then
                local g = GROUP[line.group]
                row.stripe:SetVertexColor(g.r, g.g, g.b, 1)
                row.back:SetVertexColor(g.r, g.g, g.b, r and (line.group == "other" and 0.03 or 0.1) or 0.22)
                row.head:SetText(g.title .. " (" .. (line.count or 0) .. ")")
                row.head:SetTextColor(g.r, g.g, g.b)
                row.group.text:SetText(g.button)
                row.group.text:SetTextColor(g.r, g.g, g.b)
            end
            if r then
                if not row.mob:HasFocus() then row.mob:SetText(r.mob) end
                if not row.marks:HasFocus() then row.marks:SetText(r.marks) end
                local icons = {}
                for n, icon in ipairs((parseMarks(r.marks))) do if n <= 5 then icons[n] = "|T" .. ICON .. icon .. ":14|t" end end
                row.icons:SetText(table.concat(icons))
                row.can:SetText(raid.can[r.mob:lower()] or "")
            end
        end
        win.scroll:SetShown(last > 0)
        win.filling = true -- a shorter list moves the handle by itself, which is not the user scrolling
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(packOffset)
        win.filling = false
        win.packInfo:SetText(#unknown > 0 and "|cfff26666Not understood: " .. table.concat(unknown, ", ") .. "|r"
            or last > 0 and count .. " mobs, scroll for more. Needs enemy nameplates (V)."
            or count .. " mobs. Needs enemy nameplates (V).")
    end
end
ns.RefreshMarks = refresh

-- Saves the field being typed in before the rows change.
local function leaveRows()
    for _, row in ipairs(packRows) do row.mob:ClearFocus() row.marks:ClearFocus() end
end

-- Clicking a button does not take the cursor out of a field, so save what is typed first.
local function button(parent, label, width, fn)
    return ns.TextButton(parent, label, width, function()
        for _, e in ipairs(fields) do e.save() e:ClearFocus() end
        fn()
        refresh()
    end)
end

local function field(parent, x, y, width, get, set)
    local e = ns.EditBox(parent, width)
    e:SetPoint("TOPLEFT", x, y)
    e.get = get
    function e.save()
        local value = table.concat(ns.SplitList(e:GetText()), ", ")
        if value ~= get() then set(value) end
        e:SetText(get())
    end
    e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
    e:SetScript("OnEscapePressed", function() e:SetText(get()) e:ClearFocus() end)
    e:SetScript("OnEditFocusLost", function() e.save() refresh() end)
    fields[#fields + 1] = e
end

local function toggle(parent, y, label, key, x)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(330, 20)
    b:SetPoint("TOPLEFT", x or 10, y)
    local box = ns.Fill(b, "ARTWORK", 0.16, 0.18, 0.22, 1)
    box:SetSize(14, 14)
    box:SetPoint("LEFT")
    b.tick = ns.Fill(b, "OVERLAY", 0.31, 0.76, 0.97, 1)
    b.tick:SetSize(8, 8)
    b.tick:SetPoint("CENTER", box)
    b.text = ns.Text(b, 12)
    b.text:SetPoint("LEFT", box, "RIGHT", 7, 0)
    b.text:SetText(label)
    b.key = key
    b:SetScript("OnClick", function()
        ns.set[key] = not ns.set[key]
        if key == "markKeep" then resume() end
        M.Changed()
    end)
    toggles[#toggles + 1] = b
end

local function note(parent, y, text)
    local fs = ns.Text(parent, 11)
    fs:SetPoint("TOPLEFT", 10, y)
    fs:SetWidth(420)
    fs:SetTextColor(0.6, 0.66, 0.72)
    fs:SetText(text)
    return fs
end

local function open(key)
    leaveRows()
    page, packOffset = key, 0
    refresh()
end

local resetRaid, resetUntil -- asks once more
local function resetPacks()
    local raid = raidByKey[page]
    if resetRaid ~= raid or GetTime() > resetUntil then
        resetRaid, resetUntil = raid, GetTime() + 10
        ns.Say("Click again to replace your " .. raid.label .. " list with the suggested one.")
        return
    end
    leaveRows()
    resetRaid = nil
    M.Suggest(raid)
    refresh()
end

local function addMob()
    leaveRows()
    local raid = raidByKey[page]
    local target = validMob("target") and M.CleanName(UnitName("target")) or nil
    if target and packRule(target, raid) then ns.Say(target .. " is in the list already.") return end
    table.insert(packList(raid), 1, { mob = target or "", group = "kill", marks = "skull, cross" }) -- on top, where it is seen
    M.Edited(raid)
    packOffset = 0
    refresh()
end

-- One place up among the mobs of its group: the first ones get their marks first.
local function moveUp(rule)
    local list, before = packList(raidByKey[page]), nil
    for at, r in ipairs(list) do
        if r == rule then
            if before then list[at], list[before] = list[before], r end
            break
        end
        if r.group == rule.group then before = at end
    end
    M.Edited(raidByKey[page])
end

local NEXT = { kill = "cc", cc = "other", other = "kill" }
local function newPackRow(p, i)
    local row = CreateFrame("Frame", nil, p)
    row:SetSize(696, 21)
    row:SetPoint("TOPLEFT", 10, -74 - (i - 1) * 22)
    row.back = ns.Fill(row, "BACKGROUND", 1, 1, 1, 0.1)
    row.back:SetAllPoints()
    row.stripe = ns.Fill(row, "ARTWORK", 1, 1, 1, 1)
    row.stripe:SetPoint("TOPLEFT")
    row.stripe:SetPoint("BOTTOMLEFT")
    row.stripe:SetWidth(3)
    row.head = ns.Text(row, 12)
    row.head:SetPoint("LEFT", 10, 0)
    local function box(x, width, key)
        local e = ns.EditBox(row, width)
        e:SetPoint("LEFT", x, 0)
        e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
        e:SetScript("OnEscapePressed", function() e:SetText(row.rule and row.rule[key] or "") e:ClearFocus() end)
        e:SetScript("OnEditFocusLost", function()
            if not row.rule then return end
            local text = e:GetText():match("^%s*(.-)%s*$")
            if key == "marks" then text = table.concat(ns.SplitList(text:lower()), ", ") end
            if row.rule[key] ~= text then
                row.rule[key] = text
                M.Edited(raidByKey[page])
            end
            refresh()
        end)
        return e
    end
    local function rowButton(x, label, width, fn)
        local b = ns.TextButton(row, label, width, function()
            leaveRows()
            if row.rule then fn(row.rule) end
            refresh()
        end)
        b:SetPoint("LEFT", x, 0)
        return b
    end
    row.group = rowButton(8, "", 46, function(r)
        r.group = NEXT[r.group] or "kill"
        M.Edited(raidByKey[page])
    end)
    row.mob = box(58, 190, "mob")
    row.marks = box(252, 180, "marks")
    row.icons = ns.Text(row, 11)
    row.icons:SetPoint("LEFT", 438, 0)
    row.icons:SetWidth(76)
    row.can = ns.Text(row, 11)
    row.can:SetPoint("LEFT", 518, 0)
    row.can:SetWidth(112)
    row.can:SetTextColor(0.6, 0.7, 0.8)
    local up = rowButton(634, "Up", 28, moveUp)
    local remove = rowButton(666, "x", 20, function(rule)
        local list = packList(raidByKey[page])
        for at, r in ipairs(list) do if r == rule then table.remove(list, at) break end end
        M.Edited(raidByKey[page])
    end)
    row.parts = { row.group, row.mob, row.marks, row.icons, row.can, up, remove }
    packRows[i] = row
end

local function create()
    win = ns.Window("CrusaderRaidToolsMarks", "Raid marks", 736, 484)

    win.playersTab = ns.TextButton(win, "Players & order", 110, function() open("PLAYERS") end)
    win.playersTab:SetPoint("TOPLEFT", 10, -34)
    win.tierTabs, win.raidTabs = {}, {}
    for i, t in ipairs(ns.PACK_TIERS) do
        win.tierTabs[i] = ns.TextButton(win, t.label, 80, function() open((lastRaid[t.label] or t.raids[1]).key) end)
        win.tierTabs[i]:SetPoint("TOPLEFT", 126 + (i - 1) * 84, -34)
    end

    win.role = ns.Text(win, 11, "RIGHT")
    win.role:SetPoint("TOPRIGHT", -12, -38)
    win.role:SetWidth(170)
    win.roleButton = button(win, "", 100, function() if select(2, M.Status()) then M.StepDown() else M.TakeOver() end end)
    win.roleButton:SetPoint("TOPRIGHT", -10, -60)

    -- Page 1: Players & Order
    local p1 = CreateFrame("Frame", nil, win)
    p1:SetPoint("TOPLEFT", 0, -56)
    p1:SetPoint("BOTTOMRIGHT", 0, 0)
    win.playersPage = p1

    note(p1, -4, "Names separated by commas. The first one online and alive gets the mark.")
    win.who = {}
    for icon = 8, 1, -1 do
        local y = -24 - (8 - icon) * 24
        local tex = p1:CreateTexture(nil, "ARTWORK")
        tex:SetSize(18, 18)
        tex:SetPoint("TOPLEFT", 10, y - 1)
        tex:SetTexture(ICON .. icon)
        local name = ns.Text(p1, 12)
        name:SetPoint("TOPLEFT", 34, y - 3)
        name:SetText(NAMES[icon])
        field(p1, 92, y, 230, function() return ns.db.marks[icon] or "" end, function(v)
            ns.db.marks[icon] = v ~= "" and v or nil
            resume()
        end)
        win.who[icon] = ns.Text(p1, 11)
        win.who[icon]:SetPoint("TOPLEFT", 330, y - 4)
        win.who[icon]:SetWidth(100)
    end
    toggle(p1, -220, "Keep the fixed marks on these players", "markKeep")
    toggle(p1, -242, "", "markHover")
    note(p1, -268, "Kill order, separated by commas (skull, cross, moon)")
    field(p1, 10, -282, 420, function() return ns.set.markOrder end, function(v)
        ns.set.markOrder = v:lower()
        ns.RefreshOptions()
    end)
    win.order = note(p1, -308, "")
    win.status = note(p1, -328, "")
    win.status:SetTextColor(1, 0.6, 0.1)
    button(p1, "Mark now", 100, markNow):SetPoint("BOTTOMLEFT", 10, 8)
    button(p1, "Clear all marks", 120, clearMarks):SetPoint("BOTTOM", 0, 8)
    button(p1, "Post kill order", 120, post):SetPoint("BOTTOMRIGHT", -10, 8)

    -- Page 2: packs of one raid
    local p2 = CreateFrame("Frame", nil, win)
    p2:SetPoint("TOPLEFT", 0, -56)
    p2:SetPoint("BOTTOMRIGHT", 0, 0)
    win.packsPage = p2
    for i = 1, 3 do
        win.raidTabs[i] = ns.TextButton(p2, "", 140, function() open(raidByKey[page].tier.raids[i].key) end)
        win.raidTabs[i]:SetPoint("TOPLEFT", 10 + (i - 1) * 144, -4)
    end
    toggle(p2, -32, "Mark packs automatically", "markPacks")
    toggle(p2, -32, "", "markSweep", 340)
    for x, text in pairs({ [18] = "Group", [70] = "Mob", [264] = "Marks, separated by commas", [528] = "CC that works", [646] = "First" }) do
        local fs = ns.Text(p2, 10)
        fs:SetPoint("TOPLEFT", x, -58)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(text)
    end
    for i = 1, PACK_ROWS do newPackRow(p2, i) end
    local s = CreateFrame("Slider", nil, p2)
    win.scroll = s
    s:SetOrientation("VERTICAL")
    s:SetSize(12, PACK_ROWS * 22)
    s:SetPoint("TOPLEFT", 712, -74)
    s:EnableMouse(true)
    ns.Fill(s, "BACKGROUND", 0.12, 0.14, 0.18, 1):SetAllPoints()
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    s:GetThumbTexture():SetSize(12, 48)
    s:GetThumbTexture():SetVertexColor(0.31, 0.76, 0.97, 1)
    s:SetMinMaxValues(0, 1)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)
    s:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if win.filling or value == packOffset then return end
        leaveRows()
        packOffset = value
        refresh()
    end)
    win.packInfo = ns.Text(p2, 11)
    win.packInfo:SetPoint("BOTTOMRIGHT", -12, 14)
    win.packInfo:SetWidth(370)
    win.packInfo:SetJustifyH("RIGHT")
    win.packInfo:SetTextColor(0.6, 0.66, 0.72)
    local last
    for _, b in ipairs({ { "Add mob or target", 116, addMob }, { "Suggested list", 90, resetPacks }, { "Re-mark pack", 90, M.Remark }, { "Clear all", 70, clearMarks } }) do
        local button = ns.TextButton(p2, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end
    p2:EnableMouseWheel(true)
    p2:SetScript("OnMouseWheel", function(_, delta)
        leaveRows()
        packOffset = packOffset - delta * 3
        refresh()
    end)
end

function ns.ShowMarks()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    refresh()
end

ns.Every(function()
    keepMarks()
    refresh()
end)

ns.Command("marks", function(arg)
    if arg == "post" then post()
    elseif arg == "remark" then M.Remark()
    elseif arg == "clear" then clearMarks()
    elseif arg == "take" then M.TakeOver()
    elseif arg == "slave" then M.StepDown()
    elseif arg == "bar" then
        ns.TogglePanel("marks")
    elseif arg == "packs" then
        page = (raidHere() or raidByKey[page] or raidByKey.KARA).key
        if win and win:IsShown() then refresh() else ns.ShowMarks() end
    else ns.ShowMarks() end
end)
