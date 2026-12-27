-- Raid marks: fixed ones on players, kill-order marks on mouseover, and known packs nearby.
local _, ns = ...

local NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local KEYS = { ALT = "Alt", CTRL = "Ctrl", SHIFT = "Shift" }
local RETRY = 5         -- seconds between two tries on the same player
local QUICK = 20        -- a mark lost again within this time counts as a reversal
local MAX_TRIES = 3     -- then somebody else wants it differently, so stop
local PACK_ROWS = 12    -- in two columns
local UNSEEN = 10       -- seconds until a pack we walked past gives its marks back

local byWord = {}
for i, name in ipairs(NAMES) do byWord[name:lower()] = i end

local raidByKey, raidByMap = {}, {}
for _, t in ipairs(ns.PACK_TIERS) do
    for _, r in ipairs(t.raids) do
        r.tier, raidByKey[r.key] = t, r
        for _, m in ipairs(r.maps) do raidByMap[m] = r end
    end
end

local win
local page = "PLAYERS"  -- or the key of a raid
local packOffset = 0
local lastRaid = {}     -- [tier label] = raid shown last
local tries = {}        -- [player guid] = { t, n }
local paused            -- why the fixed marks are not being kept
local used = {}         -- [icon] = { guid, t, + seen for mobs of a known pack } of the mob that has it
local fighting = false

local function resume()
    wipe(tries)
    paused = nil
end

-- In a party everyone may mark.
local function mayMark()
    if not IsInGroup() and not IsInRaid() then return false, "You are not in a group." end
    if IsInRaid() and not UnitIsGroupLeader("player") and not UnitIsGroupAssistant("player") then
        return false, "You need raid leader or assistant to set marks."
    end
    return true
end

local function parseMarks(text)
    local order, unknown, seen = {}, {}, {}
    for _, word in ipairs(ns.SplitList(text or "")) do
        local icon = byWord[word:lower()]
        if not icon then
            unknown[#unknown + 1] = word
        elseif not seen[icon] then
            order[#order + 1], seen[icon] = icon, true
        end
    end
    return order, unknown
end

local function killOrder() return parseMarks(ns.set.markOrder) end

local function reserved(icon)
    return ns.set.markKeep and ns.db.marks[icon] ~= nil
end

-- { { mob, marks }, ... }: the user's list, or a copy of the suggested one.
local function packList(raid)
    if type(ns.db.packs[raid.key]) ~= "table" then
        local list = {}
        for i, r in ipairs(raid.mobs) do list[i] = { mob = r[1], marks = r[2] } end
        ns.db.packs[raid.key] = list
    end
    return ns.db.packs[raid.key]
end

local function raidHere()
    local inside, kind = IsInInstance()
    return inside and kind == "raid" and raidByMap[select(8, GetInstanceInfo())] or nil
end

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

local function keepMarks()
    if not ns.set.markKeep or not IsInGroup() then resume() return end
    if paused or not mayMark() then return end
    local now = GetTime()
    for icon, m in pairs(fixedMarks()) do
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
            SetRaidTarget(m.unit, icon)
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
    wipe(used)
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

---------------------------------------------------------------- marks on mobs (mouseover & T4/T5 packs)

local lastSaid = {}
local function sayOnce(text) -- not on every mob
    if GetTime() - (lastSaid[text] or -100) < 30 then return end
    lastSaid[text] = GetTime()
    ns.Say(text)
end

local function keyDown()
    local key = ns.set.markKey
    if key == "CTRL" then return IsControlKeyDown() elseif key == "SHIFT" then return IsShiftKeyDown() end
    return IsAltKeyDown()
end

local function release(guid)
    for icon, u in pairs(used) do
        if u.guid == guid then used[icon] = nil end
    end
end

-- Marks in view right now, [icon] = true: on nameplates, the mouse, the target, group members and their targets.
-- Marks set by others are recorded too.
local function lookAround()
    local now, screen = GetTime(), {}
    local function see(unit)
        local icon = UnitExists(unit) and not UnitIsDead(unit) and GetRaidTargetIndex(unit)
        if not icon then return end
        local guid = UnitGUID(unit)
        if not used[icon] or used[icon].guid ~= guid then used[icon] = { guid = guid, t = now } end
        used[icon].seen = now
        screen[icon] = true
    end
    for i = 1, 40 do see("nameplate" .. i) end
    see("mouseover")
    see("target")
    for _, m in ipairs(ns.roster) do
        see(m.unit)
        see(m.unit == "player" and "target" or m.unit .. "target")
    end
    return screen
end

-- A mark is taken when it is on a unit in view, or was seen there in the last UNSEEN seconds
-- (also during a fight, where nothing is released). Marks in view are never moved.
local function nextFree(order, screen)
    local now = GetTime()
    for _, icon in ipairs(order) do
        local u = used[icon]
        local held = u and (fighting or now - (u.seen or u.t) < UNSEEN)
        if not screen[icon] and not held and not reserved(icon) then return icon end
    end
end

local function validMob(unit)
    return UnitExists(unit) and not UnitIsDead(unit) and not UnitIsPlayer(unit) and not UnitPlayerControlled(unit)
        and UnitCanAttack("player", unit) and UnitIsEnemy("player", unit)
end

local function markMouseover()
    if not ns.set.markHover or not keyDown() or not IsInGroup() then return end
    local unit = "mouseover"
    if not validMob(unit) then return end
    local guid, now, has = UnitGUID(unit), GetTime(), GetRaidTargetIndex(unit)
    if has then
        release(guid)
        used[has] = { guid = guid, t = now }
        return
    end
    for _, u in pairs(used) do
        if u.guid == guid and now - u.t < 2 then return end -- just marked, the server has not answered yet
    end
    local ok, why = mayMark()
    if not ok then sayOnce(why) return end
    release(guid)
    local screen = lookAround()
    local icon = nextFree(killOrder(), screen)
    if not icon then sayOnce("No free mark left in your kill order.") return end
    used[icon] = { guid = guid, t = now }
    SetRaidTarget(unit, icon)
end

local function packRule(name, raid)
    name = (name or ""):gsub("%-$", ""):lower()
    for _, r in ipairs(packList(raid)) do
        if r.mob ~= "" and r.mob:lower() == name then return r end
    end
end

-- True when it gave the unit a mark. now_: asked for with the button.
local function markPackUnit(unit, now_)
    local raid = (now_ or ns.set.markPacks) and raidHere()
    if not raid or not validMob(unit) then return false end
    local guid, now, has = UnitGUID(unit), GetTime(), GetRaidTargetIndex(unit)
    for icon, u in pairs(used) do
        if u.guid == guid then
            if u.seen then u.seen = now end
            if not has and now - u.t < 3 then return false end -- the server has not answered yet
        end
    end
    if has then
        if not used[has] or used[has].guid ~= guid then
            release(guid)
            used[has] = { guid = guid, t = now, seen = now }
        end
        return false
    end
    local rule = packRule(UnitName(unit), raid)
    if not rule or not mayMark() then return false end
    local icon = nextFree((parseMarks(rule.marks)), lookAround())
    if not icon then return false end
    release(guid)
    used[icon] = { guid = guid, t = now, seen = now }
    SetRaidTarget(unit, icon)
    return true
end

local function scanPacks(now_)
    local n = 0
    local function try(unit) if UnitExists(unit) and markPackUnit(unit, now_) then n = n + 1 end end
    for i = 1, 40 do try("nameplate" .. i) end
    try("mouseover")
    for _, m in ipairs(ns.roster) do try(m.unit == "player" and "target" or m.unit .. "target") end
    if fighting then return n end
    for icon, u in pairs(used) do
        if u.seen and GetTime() - u.seen > UNSEEN then used[icon] = nil end
    end
    return n
end

local function markNearby()
    local ok, why = mayMark()
    if not ok then ns.Say(why) return end
    local raid = raidHere()
    if not raid then ns.Say("Packs are only marked inside a raid.") return end
    local n = scanPacks(true)
    ns.Say(n > 0 and "Marked " .. n .. " mobs nearby." or "No mob from the " .. raid.label .. " list to mark nearby. Enemy nameplates (V) have to be on.")
end

ns.On("UPDATE_MOUSEOVER_UNIT", function()
    markMouseover()
    markPackUnit("mouseover")
end)
ns.On("PLAYER_TARGET_CHANGED", function() markPackUnit("target") end)
ns.On("NAME_PLATE_UNIT_ADDED", function(unit) markPackUnit(unit) end)
ns.On("MODIFIER_STATE_CHANGED", function(_, down) if down == 1 then markMouseover() end end)
ns.On("PLAYER_ENTERING_WORLD", function()
    ns.db.marks.packs = nil -- from a test version
    local raid = raidHere()
    if raid then page, packOffset = raid.key, 0 end
end)
ns.OnCombatLog(function(event, _, _, _, dstGuid)
    if event == "UNIT_DIED" then release(dstGuid) end
end)

-- The whole group has to be out of combat; you alone can leave it by dying.
local function watchFight()
    local now = false
    for _, m in ipairs(ns.roster) do
        if UnitAffectingCombat(m.unit) then now = true break end
    end
    if fighting and not now then wipe(used) end
    fighting = now
end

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

local function refresh()
    if not win or not win:IsShown() then return end
    local raid = raidByKey[page]
    local function light(b, on) b.text:SetTextColor(on and 0.31 or 0.8, on and 0.76 or 0.8, on and 0.97 or 0.8) end
    light(win.playersTab, not raid)
    for i, b in ipairs(win.tierTabs) do light(b, raid and raid.tier == ns.PACK_TIERS[i]) end
    win.playersPage:SetShown(not raid)
    win.packsPage:SetShown(raid ~= nil)

    for _, t in ipairs(toggles) do t.tick:SetShown(ns.set[t.key]) end
    toggles[2].text:SetText("Mark mobs I point at while holding " .. (KEYS[ns.set.markKey] or "Alt"))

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
        local list = packList(raid)
        local unknown = {}
        packOffset = math.max(0, math.min(packOffset, math.ceil(#list / 2) * 2 - PACK_ROWS * 2))
        for _, r in ipairs(list) do for _, word in ipairs(select(2, parseMarks(r.marks))) do unknown[#unknown + 1] = word end end
        for i, row in ipairs(packRows) do
            local r = list[i + packOffset]
            row.rule = r
            row:SetShown(r ~= nil)
            if r then
                if not row.mob:HasFocus() then row.mob:SetText(r.mob) end
                if not row.marks:HasFocus() then row.marks:SetText(r.marks) end
                local icons = {}
                for n, icon in ipairs((parseMarks(r.marks))) do if n <= 5 then icons[n] = "|T" .. ICON .. icon .. ":12|t" end end
                row.icons:SetText(table.concat(icons))
            end
        end
        win.packInfo:SetText(#unknown > 0 and "|cfff26666Not understood: " .. table.concat(unknown, ", ") .. "|r"
            or #list > #packRows and string.format("%d-%d of %d, scroll for more.", packOffset + 1, math.min(#list, packOffset + #packRows), #list)
            or "Needs enemy nameplates on (V).")
    end
end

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

local function toggle(parent, y, label, key)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(400, 20)
    b:SetPoint("TOPLEFT", 10, y)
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
        ns.RefreshOptions()
        refresh()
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
    resetRaid, ns.db.packs[raid.key] = nil, nil
    refresh()
end

local function addMob()
    leaveRows()
    local list = packList(raidByKey[page])
    local target = validMob("target") and UnitName("target"):gsub("%-$", "") or nil
    if target and raidByKey[page] and packRule(target, raidByKey[page]) then ns.Say(target .. " is in the list already.") return end
    table.insert(list, 1, { mob = target or "", marks = "skull" }) -- on top, where it is seen
    packOffset = 0
    refresh()
end

local function newPackRow(p, i)
    local row = CreateFrame("Frame", nil, p)
    row:SetSize(352, 22)
    row:SetPoint("TOPLEFT", 10 + (i - 1) % 2 * 364, -76 - math.floor((i - 1) / 2) * 23)
    local function box(x, width, key)
        local e = ns.EditBox(row, width)
        e:SetPoint("LEFT", x, 0)
        e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
        e:SetScript("OnEscapePressed", function() e:SetText(row.rule and row.rule[key] or "") e:ClearFocus() end)
        e:SetScript("OnEditFocusLost", function()
            if not row.rule then return end
            local text = e:GetText():match("^%s*(.-)%s*$")
            row.rule[key] = key == "marks" and table.concat(ns.SplitList(text:lower()), ", ") or text
            refresh()
        end)
        return e
    end
    row.mob = box(0, 156, "mob")
    row.marks = box(160, 106, "marks")
    row.icons = ns.Text(row, 11)
    row.icons:SetPoint("LEFT", 270, 0)
    row.icons:SetWidth(60)
    ns.TextButton(row, "x", 18, function()
        leaveRows()
        local list = packList(raidByKey[page])
        for at, r in ipairs(list) do if r == row.rule then table.remove(list, at) break end end
        refresh()
    end):SetPoint("RIGHT", 0, 0)
    packRows[i] = row
end

local function create()
    win = ns.Window("CrusaderRaidToolsMarks", "Raid marks", 736, 452)

    win.playersTab = ns.TextButton(win, "Players & order", 110, function() open("PLAYERS") end)
    win.playersTab:SetPoint("TOPLEFT", 10, -34)
    win.tierTabs, win.raidTabs = {}, {}
    for i, t in ipairs(ns.PACK_TIERS) do
        win.tierTabs[i] = ns.TextButton(win, t.label, 80, function() open((lastRaid[t.label] or t.raids[1]).key) end)
        win.tierTabs[i]:SetPoint("TOPLEFT", 126 + (i - 1) * 84, -34)
    end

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
    toggle(p2, -32, "Mark these mobs when they are nearby (needs leader or assistant)", "markPacks")
    for col = 0, 1 do
        for x, text in pairs({ [12] = "Mob", [172] = "Marks, separated by commas" }) do
            local fs = ns.Text(p2, 10)
            fs:SetPoint("TOPLEFT", x + col * 364, -60)
            fs:SetTextColor(0.6, 0.7, 0.8)
            fs:SetText(text)
        end
    end
    for i = 1, PACK_ROWS * 2 do newPackRow(p2, i) end
    win.packInfo = ns.Text(p2, 11)
    win.packInfo:SetPoint("BOTTOMRIGHT", -12, 14)
    win.packInfo:SetWidth(370)
    win.packInfo:SetJustifyH("RIGHT")
    win.packInfo:SetTextColor(0.6, 0.66, 0.72)
    local last
    for _, b in ipairs({ { "Add mob or target", 116, addMob }, { "Suggested list", 90, resetPacks }, { "Mark nearby now", 104, markNearby } }) do
        local button = ns.TextButton(p2, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end
    p2:EnableMouseWheel(true)
    p2:SetScript("OnMouseWheel", function(_, delta)
        leaveRows()
        packOffset = packOffset - delta * 4
        refresh()
    end)
end

function ns.ShowMarks()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    refresh()
end

ns.Every(function()
    watchFight()
    keepMarks()
    if ns.set.markPacks and IsInGroup() then scanPacks() end
    refresh()
end)

ns.Command("marks", function(arg)
    if arg == "post" then post() elseif arg == "packs" then
        page = (raidHere() or raidByKey[page] or raidByKey.KARA).key
        if win and win:IsShown() then refresh() else ns.ShowMarks() end
    else ns.ShowMarks() end
end)
