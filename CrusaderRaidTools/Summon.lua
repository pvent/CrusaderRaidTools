-- Warlock summon queue: group members type 123, a click on the name targets them and casts the ritual.
-- Status is shared with other warlocks in the format of the SummonHelper addon.
local _, ns = ...
ns.Feature("summon")

local PREFIX, SPELL = "SHSUM1", 698
local MAX_QUEUE, KEEP = 40, 3600 -- requests are forgotten after an hour
local WIDTH, ROWS, ROW_H, TOP = 380, 10, 34, 58

local win, layer
local rows, clicks = {}, {}
local offset = 0
local records = {}   -- [guid of a warlock] = { target, token, phase, till }; phase S = casting, R = done a moment ago
local own            -- my ritual: { target, token, sent, phase, till, last, check, success, announced }
local count = 0
local waiting        -- open the page once the fight is over

local function warlock() return select(2, UnitClass("player")) == "WARLOCK" end
local function ritualName() return GetSpellInfo(SPELL) or "Ritual of Summoning" end
local function queue() return ns.db.summon.queue end
local function grouped() return IsInGroup() or IsInRaid() end

---------------------------------------------------------------- queue

-- A keyword counts when it stands alone: "123 pls" and "(123)" do, "1234" does not.
local function asks(text)
    text = text:lower()
    for _, word in ipairs(ns.SplitList(ns.set.summonWords:lower())) do
        local kind = word:find("^%d+$") and "%d" or "%w"
        local from = 1
        while true do
            local a, b = text:find(word, from, true)
            if not a then break end
            if not text:sub(a - 1, a - 1):find(kind) and not text:sub(b + 1, b + 1):find(kind) then return true end
            from = a + 1
        end
    end
    return false
end

-- Only true when it is certain; unknown distances stay in the list.
local function nearby(m)
    local range = ns.set.summonRange
    if range == 0 or not m.online then return false end
    if m.isPlayer then return true end
    if UnitPosition then
        local x, y, _, map = UnitPosition("player")
        local a, b, _, other = UnitPosition(m.unit)
        if x and a and map and other and not (x == 0 and y == 0) and not (a == 0 and b == 0) then
            return map == other and (x - a) ^ 2 + (y - b) ^ 2 <= range * range
        end
    end
    if CheckInteractDistance(m.unit, 4) then return true end -- about 28 yards
    if range == 50 and UnitInRange then
        local near, checked = UnitInRange(m.unit)
        return near and checked and true or false
    end
    return false
end

local function remove(guid)
    local q = queue()
    for i = #q, 1, -1 do if q[i].guid == guid then table.remove(q, i) end end
    ns.RefreshSummon()
end

-- Right after login the group is not known yet, so nobody is dropped before it is.
local function prune()
    if not grouped() then return end
    local q, now = queue(), ns.Now()
    for i = #q, 1, -1 do
        local m = ns.byGuid[q[i].guid]
        if not m or now - q[i].t > KEEP or not InCombatLockdown() and nearby(m) then table.remove(q, i) end
    end
end

local function request(text, sender, guid)
    if not ns.set.summonOn or not warlock() or type(text) ~= "string" or not asks(text) then return end
    local m = guid and ns.byGuid[guid] or ns.FindMember(ns.ShortName(sender))
    if not m or m.isPlayer or nearby(m) then return end
    local q = queue()
    for _, e in ipairs(q) do if e.guid == m.guid then return end end
    if #q >= MAX_QUEUE then return end
    q[#q + 1] = { guid = m.guid, t = ns.Now() }
    -- Never in place of a page that is being used.
    if ns.set.summonPopup and not ns.HubOpen() then
        if InCombatLockdown() then waiting = true else ns.ShowSummon() end
    elseif not (win and win:IsVisible()) then
        ns.Say(m.name .. " asks for a summon. |cffffff00/crt summon|r")
    end
    ns.RefreshSummon()
end

---------------------------------------------------------------- who is summoning whom

local function inRitual()
    for _, fn in ipairs({ UnitChannelInfo, UnitCastingInfo }) do
        if fn("player") == ritualName() then return true end
    end
    return false
end

local function fill(text, name) return (text:gsub("%%s", function() return name end)):sub(1, 250) end

local function announce(m)
    if own.announced then return end
    own.announced = true
    local s = ns.set
    local text = fill(s.summonText, m.name)
    if s.summonAnnounceWhisper then SendChatMessage(fill(s.summonWhisperText, m.name), "WHISPER", nil, m.name) end
    if s.summonAnnounceRaid then SendChatMessage(text, IsInRaid() and "RAID" or "PARTY") end
    if s.summonAnnounceSay then SendChatMessage(text, "SAY") end
    if s.summonAnnounceYell then SendChatMessage(text, "YELL") end
end

local function publish(phase, seconds)
    local m = ns.byGuid[own.target]
    if not m then return end
    own.phase, own.till, own.last = phase, GetTime() + seconds, GetTime()
    records[UnitGUID("player")] = { target = own.target, token = own.token, phase = phase, till = own.till }
    ns.Send(table.concat({ phase, own.token, own.target, seconds }, "\t"), PREFIX)
    if phase == "S" then announce(m) end
    ns.RefreshSummon()
end

local function stop()
    if not own then return end
    if own.phase then ns.Send(table.concat({ "X", own.token, own.target, 0 }, "\t"), PREFIX) end
    records[UnitGUID("player")], own = nil, nil
    ns.RefreshSummon()
end

local sequence = 0
ns.On("UNIT_SPELLCAST_SENT", function(unit, target, _, id)
    if unit ~= "player" or id ~= SPELL then return end
    local m = ns.FindMember(ns.ShortName(target)) or ns.byGuid[UnitGUID("target") or ""]
    stop()
    if not m or m.isPlayer then return end
    sequence = sequence + 1
    own = { target = m.guid, token = ns.Now() .. ":" .. sequence, sent = GetTime() }
end)
local function onSpell(events, fn)
    for _, event in ipairs(events) do
        ns.On(event, function(unit, _, id) if own and unit == "player" and id == SPELL then fn() end end)
    end
end
onSpell({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START" }, function() own.check = nil publish("S", 120) end)
onSpell({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }, stop)
onSpell({ "UNIT_SPELLCAST_SUCCEEDED" }, function() own.success, own.check = true, GetTime() + 0.3 end)
onSpell({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP" }, function() own.check = GetTime() + 0.3 end)

-- After a cast the ritual may go on as a channel, so look again a moment later.
local function watchOwn()
    if not own then return end
    local now = GetTime()
    if not ns.byGuid[own.target] then stop()
    elseif own.check and now >= own.check or own.phase == "S" and now - own.last >= 10 then
        own.check = nil
        if inRitual() then publish("S", 120) elseif own.success then publish("R", 20) own.success = nil else stop() end
    elseif own.phase == "R" and now >= own.till or not own.phase and now - own.sent > 10 then stop() end
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
    if prefix ~= PREFIX or not warlock() or type(text) ~= "string" then return end
    local m = ns.FindMember(ns.ShortName(sender))
    if not m or m.isPlayer or m.class ~= "WARLOCK" then return end
    if text == "Q" then
        if own and own.phase == "S" and GetTime() - own.last >= 1 then publish("S", 120) end
        return
    end
    local phase, token, target, seconds = text:match("^([SRX])\t([%w:]+)\t(%S+)\t(%d+)$")
    if not phase then return end
    local r = records[m.guid]
    if phase == "X" then
        if r and r.token == token then records[m.guid] = nil end
    elseif ns.byGuid[target] then
        records[m.guid] = { target = target, token = token, phase = phase, till = GetTime() + math.min(tonumber(seconds), phase == "R" and 20 or 120) }
    end
    ns.RefreshSummon()
end)

-- Warlocks without an addon, if the combat log names the target.
ns.OnCombatLog(function(event, src, _, _, dst, _, _, id)
    if id ~= SPELL or src == UnitGUID("player") or not ns.byGuid[src] or not ns.byGuid[dst] then return end
    local r = records[src]
    if r and r.token ~= "seen" then return end
    if event == "SPELL_CAST_START" then records[src] = { target = dst, token = "seen", phase = "S", till = GetTime() + 30 }
    elseif event == "SPELL_CAST_SUCCESS" then records[src] = { target = dst, token = "seen", phase = "R", till = GetTime() + 20 }
    elseif event == "SPELL_CAST_FAILED" then records[src] = nil end
end)

local function statusText(m)
    local done
    for guid, r in pairs(records) do
        local by = ns.byGuid[guid]
        if by and r.target == m.guid and r.till > GetTime() then
            local name = by.isPlayer and "you" or by.name
            if r.phase == "S" then return "|cffffd133being summoned by " .. name .. "|r" end
            done = "|cff66d973summoned by " .. name .. " a moment ago|r"
        end
    end
    return done or not m.online and "|cff999999offline|r" or m.dead and "|cfff26659dead|r" or "|cff808080waiting|r"
end

---------------------------------------------------------------- page

-- The game locks every window that holds casting buttons during a fight. So the page only draws, and the
-- buttons lie on top of it in a frame of their own, which is gone in combat.
local function placeClicks()
    if InCombatLockdown() then return end
    if not win or not win:IsVisible() or not warlock() then
        if layer then layer:Hide() end
        return
    end
    if not layer then
        layer = CreateFrame("Frame", "CrusaderRaidToolsSummonClicks", UIParent)
        layer:SetFrameStrata("HIGH")
        ns.PartOf(layer, win:GetParent())
        layer:SetSize(WIDTH - 20, ROWS * ROW_H)
        for i = 1, ROWS do
            local b = CreateFrame("Button", "CrusaderRaidToolsSummonRow" .. i, layer, "SecureActionButtonTemplate")
            clicks[i] = b
            b:SetSize(WIDTH - 20, ROW_H - 2)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            b:HookScript("OnClick", function(_, button) if button == "RightButton" and b.guid then remove(b.guid) end end)
            b:SetScript("OnEnter", function() rows[i].bg:SetVertexColor(0.24, 0.42, 0.55, 1) end)
            b:SetScript("OnLeave", function() rows[i].bg:SetVertexColor(0.1, 0.12, 0.15, 1) end)
        end
    end
    local x, y = rows[1]:GetLeft(), rows[1]:GetTop()
    if not x or not y then return end
    local scale, level = win:GetEffectiveScale() / UIParent:GetEffectiveScale(), win:GetFrameLevel() + 20
    if layer:GetFrameLevel() ~= level then layer:SetFrameLevel(level) end -- the window went to the front or back
    if layer.x ~= x or layer.y ~= y or layer.scale ~= scale then
        layer.x, layer.y, layer.scale = x, y, scale
        layer:SetScale(scale)
        layer:ClearAllPoints()
        layer:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    end
    for i, b in ipairs(clicks) do
        local m = rows[i].m
        local name = m and not m.name:find("[%s%[%],;/]") and m.name or nil
        b.guid = m and m.guid
        if b.name ~= name then
            b.name = name
            b:SetAttribute("type1", name and "macro" or nil)
            b:SetAttribute("macrotext1", name and "/cleartarget [nocombat]\n/targetexact [nocombat] " .. name .. "\n/cast [nocombat] " .. ritualName() or nil)
        end
        b:SetShown(m ~= nil)
    end
    layer:Show()
end

local function create()
    win = ns.Window("CrusaderRaidToolsSummon", "Summon queue", WIDTH, TOP + ROWS * ROW_H + 40)
    win.status = ns.Text(win, 11)
    win.status:SetPoint("TOPLEFT", 10, -36)
    win.status:SetWidth(WIDTH - 20)
    win.status:SetTextColor(0.7, 0.76, 0.82)
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, win)
        rows[i] = row
        row:SetSize(WIDTH - 36, ROW_H - 2)
        row:SetPoint("TOPLEFT", 10, -TOP - (i - 1) * ROW_H)
        row:RegisterForClicks("RightButtonUp")
        row:SetScript("OnClick", function() if row.m then remove(row.m.guid) end end) -- in combat, without the button on top
        row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
        row.bg:SetAllPoints()
        row.name = ns.Text(row, 12)
        row.name:SetPoint("TOPLEFT", 8, -4)
        row.note = ns.Text(row, 10)
        row.note:SetPoint("BOTTOMLEFT", 8, 4)
        row.time = ns.Text(row, 11, "RIGHT")
        row.time:SetPoint("RIGHT", -8, 0)
        row.time:SetTextColor(0.6, 0.66, 0.72)
    end
    ns.TextButton(win, "Clear list", 80, function() wipe(queue()) ns.RefreshSummon() end):SetPoint("BOTTOMLEFT", 10, 10)
    ns.TextButton(win, "Options", 80, function() ns.OpenOptions("summon") end):SetPoint("BOTTOMLEFT", 94, 10)
    win.more = ns.Text(win, 11, "RIGHT")
    win.more:SetPoint("BOTTOMRIGHT", -10, 14)
    win.more:SetTextColor(0.6, 0.66, 0.72)
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", WIDTH - 22, -TOP)
    sb:EnableMouse(true)
    ns.Fill(sb, "BACKGROUND", 0.12, 0.14, 0.18, 1):SetAllPoints()
    sb:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    sb:GetThumbTexture():SetSize(12, 48)
    sb:GetThumbTexture():SetVertexColor(0.31, 0.76, 0.97, 1)
    sb:SetMinMaxValues(0, 1)
    sb:SetValueStep(1)
    sb:SetObeyStepOnDrag(true)
    sb:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if win.filling or value == offset then return end
        offset = value
        ns.RefreshSummon()
    end)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta ns.RefreshSummon() end)
    win:SetScript("OnUpdate", placeClicks) -- follows the window when it is moved
    win:SetScript("OnHide", placeClicks)
end

function ns.RefreshSummon()
    if not win or not win:IsVisible() then return end
    local list = {}
    for _, e in ipairs(queue()) do
        local m = ns.byGuid[e.guid]
        if m then list[#list + 1] = { m = m, t = e.t } end
    end
    count = #list
    local last = math.max(0, count - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
    for i, row in ipairs(rows) do
        local e = list[i + offset]
        row.m = e and e.m
        row:SetShown(e ~= nil)
        if e then
            local c = RAID_CLASS_COLORS[e.m.class] or { r = 1, g = 1, b = 1 }
            row.name:SetText(e.m.name)
            row.name:SetTextColor(c.r, c.g, c.b)
            row.note:SetText(statusText(e.m))
            row.time:SetText(ns.FormatTime(ns.Now() - e.t))
        end
    end
    local text
    if not warlock() then text = "Only for warlocks: the names of those who ask for a summon show here."
    elseif not ns.set.summonOn then text = "Switched off in the options."
    elseif InCombatLockdown() then text = "In combat. New requests are kept, summoning works after the fight."
    elseif count == 0 then text = "Nobody is waiting. Group members type " .. ns.set.summonWords .. " in the group chat."
    else text = "Click a name to summon, right-click to remove it." end
    win.status:SetText(text)
    win.more:SetText(count > ROWS and string.format("%d-%d of %d, scroll", offset + 1, math.min(offset + ROWS, count), count) or "")
    placeClicks()
end

function ns.ShowSummon()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.RefreshSummon()
end

---------------------------------------------------------------- events

for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER" }) do
    ns.On(event, function(text, sender, ...)
        if event ~= "CHAT_MSG_WHISPER" or ns.set.summonWhispers then request(text, sender, (select(10, ...))) end
    end)
end

-- This event still runs before the game locks the buttons.
ns.On("PLAYER_REGEN_DISABLED", function() if layer and not InCombatLockdown() then layer:Hide() end end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if waiting and #queue() > 0 and not ns.HubOpen() then ns.ShowSummon() end
    waiting = nil
    ns.RefreshSummon()
end)

local ready
ns.On("PLAYER_ENTERING_WORLD", function()
    if ready then return end
    ready = true
    local q = queue()
    for i = #q, 1, -1 do if type(q[i]) ~= "table" or not q[i].guid or not q[i].t then table.remove(q, i) end end
    if C_ChatInfo then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    if not warlock() then return end
    C_Timer.After(4, function() ns.Send("Q", PREFIX) end)
    local old = SummonHelperDB
    if type(old) ~= "table" then return end
    ns.Say("SummonHelper is running too. Its queue is part of this addon now, so please switch it off.")
    if ns.db.summon.migrated then return end
    ns.db.summon.migrated = true
    if old.removeRange == 0 or old.removeRange == 30 or old.removeRange == 50 then ns.set.summonRange = old.removeRange end
    for _, where in ipairs({ "Whisper", "Yell", "Say", "Raid" }) do
        local on = old["announce_" .. where:lower()]
        if type(on) == "boolean" then ns.set["summonAnnounce" .. where] = on end
    end
end)

ns.Every(function()
    if not warlock() then return end
    for guid, r in pairs(records) do if r.till <= GetTime() or not ns.byGuid[guid] then records[guid] = nil end end
    watchOwn()
    prune()
    ns.RefreshSummon()
end)

local function command(arg)
    if arg == "clear" then wipe(queue()) ns.RefreshSummon() ns.Say("Summon list cleared.")
    elseif arg == "options" then ns.OpenOptions("summon")
    else ns.ShowSummon() end
end
ns.Command("summon", command)
SLASH_CRTSUMMON1 = "/shelper"
SlashCmdList.CRTSUMMON = function(text) command((text or ""):lower():match("^%s*(.-)%s*$")) end
