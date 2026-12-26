-- Raid marks: fixed ones on players, and the next free one on mobs you point at with a key held.
local _, ns = ...

local NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local KEYS = { ALT = "Alt", CTRL = "Ctrl", SHIFT = "Shift" }
local RETRY = 5         -- seconds between two tries on the same player
local QUICK = 20        -- a mark lost again within this time counts as a reversal
local MAX_TRIES = 3     -- then somebody else wants it differently, so stop

local byWord = {}
for i, name in ipairs(NAMES) do byWord[name:lower()] = i end

local win
local tries = {}        -- [player guid] = { t, n }
local paused            -- why the fixed marks are not being kept
local used = {}         -- [icon] = { guid, t } of the mob that has it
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

-- Kill order as icon numbers, and the words that are not marks.
local function killOrder()
    local order, unknown, seen = {}, {}, {}
    for _, word in ipairs(ns.SplitList(ns.set.markOrder)) do
        local icon = byWord[word:lower()]
        if not icon then
            unknown[#unknown + 1] = word
        elseif not seen[icon] then
            order[#order + 1], seen[icon] = icon, true
        end
    end
    return order, unknown
end

local function reserved(icon)
    return ns.set.markKeep and ns.db.marks[icon] ~= nil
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

---------------------------------------------------------------- marks on mobs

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

-- Marks others have set: on group members and on what they are targeting.
local function lookAround()
    for _, m in ipairs(ns.roster) do
        for _, unit in ipairs({ m.unit, m.unit == "player" and "target" or m.unit .. "target" }) do
            local icon = UnitExists(unit) and not UnitIsDead(unit) and GetRaidTargetIndex(unit)
            if icon and not used[icon] then used[icon] = { guid = UnitGUID(unit), t = GetTime() } end
        end
    end
end

local function nextFree(order)
    for _, icon in ipairs(order) do
        if not used[icon] and not reserved(icon) then return icon end
    end
end

local function markMouseover()
    if not ns.set.markHover or not keyDown() or not IsInGroup() then return end
    local unit = "mouseover"
    if not UnitExists(unit) or UnitIsDead(unit) or UnitIsPlayer(unit) or UnitPlayerControlled(unit)
        or not UnitCanAttack("player", unit) or not UnitIsEnemy("player", unit) then return end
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
    lookAround()
    local order = killOrder()
    local icon = nextFree(order)
    if not icon and not fighting then
        wipe(used)
        icon = nextFree(order)
    end
    if not icon then sayOnce("No free mark left in your kill order.") return end
    used[icon] = { guid = guid, t = now }
    SetRaidTarget(unit, icon)
end

ns.On("UPDATE_MOUSEOVER_UNIT", markMouseover)
ns.On("MODIFIER_STATE_CHANGED", function(_, down) if down == 1 then markMouseover() end end)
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

local fields, toggles = {}, {}

local function refresh()
    if not win or not win:IsShown() then return end
    for _, t in ipairs(toggles) do t.tick:SetShown(ns.set[t.key]) end
    toggles[2].text:SetText("Mark mobs I point at while holding " .. (KEYS[ns.set.markKey] or "Alt"))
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
end

-- Clicking a button does not take the cursor out of a field, so save what is typed first.
local function button(label, width, fn)
    return ns.TextButton(win, label, width, function()
        for _, e in ipairs(fields) do e.save() e:ClearFocus() end
        fn()
        refresh()
    end)
end

local function field(x, y, width, get, set)
    local e = ns.EditBox(win, width)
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

local function toggle(y, label, key)
    local b = CreateFrame("Button", nil, win)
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

local function note(y, text)
    local fs = ns.Text(win, 11)
    fs:SetPoint("TOPLEFT", 10, y)
    fs:SetWidth(400)
    fs:SetTextColor(0.6, 0.66, 0.72)
    fs:SetText(text)
    return fs
end

local function create()
    win = ns.Window("CrusaderRaidToolsMarks", "Raid marks", 420, 418)
    ns.RestorePosition(win, "CrusaderRaidToolsMarks", "CENTER", 0, 40)
    note(-34, "Names separated by commas. The first one online and alive gets the mark.")
    win.who = {}
    for icon = 8, 1, -1 do
        local y = -54 - (8 - icon) * 24
        local tex = win:CreateTexture(nil, "ARTWORK")
        tex:SetSize(18, 18)
        tex:SetPoint("TOPLEFT", 10, y - 1)
        tex:SetTexture(ICON .. icon)
        local name = ns.Text(win, 12)
        name:SetPoint("TOPLEFT", 34, y - 3)
        name:SetText(NAMES[icon])
        field(92, y, 220, function() return ns.db.marks[icon] or "" end, function(v)
            ns.db.marks[icon] = v ~= "" and v or nil
            resume()
        end)
        win.who[icon] = ns.Text(win, 11)
        win.who[icon]:SetPoint("TOPLEFT", 320, y - 4)
        win.who[icon]:SetWidth(92)
    end
    toggle(-250, "Keep the fixed marks on these players", "markKeep")
    toggle(-272, "", "markHover")
    note(-300, "Kill order, separated by commas (skull, cross, moon)")
    field(10, -314, 400, function() return ns.set.markOrder end, function(v)
        ns.set.markOrder = v:lower()
        ns.RefreshOptions()
    end)
    win.order = note(-340, "")
    win.status = note(-360, "")
    win.status:SetTextColor(1, 0.6, 0.1)
    button("Mark now", 100, markNow):SetPoint("BOTTOMLEFT", 10, 8)
    button("Clear all marks", 120, clearMarks):SetPoint("BOTTOM", 0, 8)
    button("Post kill order", 120, post):SetPoint("BOTTOMRIGHT", -10, 8)
end

function ns.ShowMarks()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    refresh()
end

ns.Every(function()
    watchFight()
    keepMarks()
    refresh()
end)

ns.Command("marks", function(arg)
    if arg == "post" then post() else ns.ShowMarks() end
end)
