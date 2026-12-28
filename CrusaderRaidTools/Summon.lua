-- Warlock summon queue: party or raid members type 123, you click to target and cast the ritual.
local _, ns = ...

local PREFIX, SPELL_ID = "SHSUM1", 698
local PAGE_SIZE, MAX_QUEUE = 8, 40
local RITUAL -- spell name once loaded

local win, rows, status, pageText, rangeBtn
local page, dirty, openOnShow = 1, false, false
local byKey = {}   -- [queue key] = roster entry
local records = {} -- [warlock guid] = { target, token, phase, expires, name }
local own, seq, session
local nativePending = {}

local function warlock() return select(2, UnitClass("player")) == "WARLOCK" end
local function combat() return InCombatLockdown and InCombatLockdown() end
local function grouped()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

local function realmKey(realm) return (realm or ""):gsub("%s", ""):lower() end

local function nameKey(name, realm)
    return name and (name:lower() .. "-" .. realmKey(realm or GetRealmName())) or nil
end

local function ensureDB()
    local s = ns.db.summon
    if type(s.queue) ~= "table" then s.queue = {} end
    if type(SummonHelperDB) == "table" and not s.migrated then
        local r = SummonHelperDB.removeRange
        if r == 0 or r == 30 or r == 50 then ns.set.summonRange = r end
        for _, ch in ipairs({ "whisper", "yell", "say", "raid" }) do
            local k = "summonAnnounce" .. ch:sub(1, 1):upper() .. ch:sub(2)
            if SummonHelperDB["announce_" .. ch] ~= nil then ns.set[k] = SummonHelperDB["announce_" .. ch] end
        end
        local p = SummonHelperDB.position
        if p and type(p.x) == "number" then ns.db.pos.summon = { p.point or "CENTER", "CENTER", p.x, p.y } end
        s.migrated = true
    end
end

---------------------------------------------------------------- roster

function ns.RefreshSummonRoster()
    wipe(byKey)
    local function add(unit)
        if not UnitExists(unit) then return end
        local name, realm = UnitFullName and UnitFullName(unit) or UnitName(unit)
        if not name then name, realm = UnitName(unit), GetRealmName() end
        if not name then return end
        realm = realm and realm ~= "" and realm or GetRealmName()
        local guid = UnitGUID(unit)
        local key = guid or nameKey(name, realm)
        local sameRealm = realmKey(realm) == realmKey(GetRealmName())
        byKey[key] = {
            key = key, guid = guid, name = ns.ShortName(name) or name, unit = unit,
            target = sameRealm and name or (name .. "-" .. realm:gsub("%s", "")),
            nameKey = nameKey(name, realm),
        }
    end
    if IsInRaid() then
        for i = 1, 40 do add("raid" .. i) end
    else
        add("player")
        for i = 1, 4 do add("party" .. i) end
    end
    local q = ns.db.summon.queue
    for i = #q, 1, -1 do if not byKey[q[i]] then table.remove(q, i) dirty = true end end
end

local function findSender(sender, guid)
    if guid and byKey[guid] then return byKey[guid] end
    if type(sender) ~= "string" then return end
    local name, realm = sender:match("^([^%-]+)%-(.+)$")
    if realm then
        local want = nameKey(name, realm)
        for _, e in pairs(byKey) do if e.nameKey == want then return e end end
    else
        local found
        for _, e in pairs(byKey) do
            if e.name:lower() == sender:lower() then
                if found then return end
                found = e
            end
        end
        return found
    end
end

---------------------------------------------------------------- range and queue

function ns.SummonNearby(entry)
    ensureDB()
    local radius = ns.set.summonRange
    if radius == 0 or combat() or not entry or not UnitExists(entry.unit) then return false end
    if entry.guid and UnitGUID(entry.unit) ~= entry.guid then return false end
    if UnitIsConnected and not UnitIsConnected(entry.unit) then return false end
    if UnitIsUnit and UnitIsUnit(entry.unit, "player") then return true end
    if UnitPosition then
        local x, y, z, map = UnitPosition("player")
        local a, b, c, omap = UnitPosition(entry.unit)
        local function ok(px, py, pz, m)
            return type(px) == "number" and type(py) == "number" and not (px == 0 and py == 0 and pz == 0)
        end
        if ok(x, y, z, map) and ok(a, b, c, omap) then
            if map ~= omap then return false end
            return (x - a) ^ 2 + (y - b) ^ 2 + (z - c) ^ 2 <= radius * radius
        end
    end
    if CheckInteractDistance and (CheckInteractDistance(entry.unit, 4) == true or CheckInteractDistance(entry.unit, 4) == 1) then return true end
    if radius == 50 and UnitInRange then
        local near, checked = UnitInRange(entry.unit)
        if checked ~= false and (near == true or near == 1) then return true end
    end
    return false
end

local function pruneNearby()
    if combat() then return end
    ensureDB()
    local q = ns.db.summon.queue
    for i = #q, 1, -1 do
        local e = byKey[q[i]]
        if e and ns.SummonNearby(e) then table.remove(q, i) dirty = true end
    end
end

local function queued(key)
    for _, k in ipairs(ns.db.summon.queue) do if k == key then return true end end
end

function ns.SummonRequest(message, sender, guid)
    if not warlock() or type(message) ~= "string" or not message:match("%f[%d]123%f[%D]") then return false end
    ns.RefreshSummonRoster()
    local entry = findSender(sender, guid)
    if not entry or ns.SummonNearby(entry) or queued(entry.key) then return false end
    if #ns.db.summon.queue >= MAX_QUEUE then return false end
    ns.db.summon.queue[#ns.db.summon.queue + 1] = entry.key
    openOnShow, dirty = true, true
    if combat() and status then status:SetText("New summon request; list updates after combat.") end
    return true
end

function ns.SummonRemove(key)
    local q = ns.db.summon.queue
    for i = #q, 1, -1 do if q[i] == key then table.remove(q, i) end end
    dirty = true
end

---------------------------------------------------------------- status sync

local function summonSend(body)
    local ch = grouped()
    if ch and C_ChatInfo then C_ChatInfo.SendAddonMessage(PREFIX, body, ch) end
end

local function isSummonWarlock(m) return m and m.class == "WARLOCK" and UnitGUID(m.unit) == m.guid end

local function setRecord(casterGuid, targetEntry, token, phase, ttl)
    if not casterGuid or not targetEntry or not targetEntry.guid then return end
    records[casterGuid] = { target = targetEntry.guid, token = token, phase = phase, expires = GetTime() + ttl, name = casterGuid == UnitGUID("player") and "you" or (ns.byGuid[casterGuid] and ns.byGuid[casterGuid].name or "?") }
    dirty = true
end

local function clearRecord(casterGuid, token)
    local r = records[casterGuid]
    if r and (not token or r.token == token) then records[casterGuid] = nil dirty = true end
end

local function announceStart(target)
    if not own or own.announced or not SendChatMessage then return end
    own.announced = true
    local msg = "click to make " .. target.name .. " appear"
    if ns.set.summonAnnounceWhisper then SendChatMessage("summoning you", "WHISPER", nil, target.name) end
    if ns.set.summonAnnounceYell then SendChatMessage(msg, "YELL") end
    if ns.set.summonAnnounceSay then SendChatMessage(msg, "SAY") end
    if ns.set.summonAnnounceRaid and grouped() == "RAID" then SendChatMessage(msg, "RAID") end
end

local function publish(phase, ttl)
    if not own then return end
    ns.UpdateRoster()
    local me, target = ns.byGuid[UnitGUID("player")], byKey[own.targetKey]
    if not me or not target then return end
    own.phase, own.expires, own.lastSend = phase, GetTime() + ttl, GetTime()
    setRecord(me.guid, target, own.token, phase, ttl)
    summonSend(phase .. "\t" .. own.token .. "\t" .. own.targetKey .. "\t" .. math.floor(ttl))
    if phase == "S" then announceStart(target) end
end

local function stopOwn()
    if not own then return end
    summonSend("X\t" .. own.token .. "\t" .. own.targetKey .. "\t0")
    clearRecord(UnitGUID("player"), own.token)
    own = nil
end

function ns.SummonStatusLine(entry)
    if not entry or not entry.guid then return end
    local recent
    for guid, r in pairs(records) do
        if r.target == entry.guid and r.expires > GetTime() then
            if r.phase == "S" then return "SUMMONING: " .. r.name end
            recent = recent or ("RECENT: " .. r.name)
        end
    end
    if nativePending[entry.guid] then return "SUMMON PENDING" end
    return recent
end

local function ritual(unit, channel)
    local fn = channel and UnitChannelInfo or UnitCastingInfo
    if not fn then return false end
    local name, _, _, _, _, _, _, _, id = fn(unit)
    return name and (id == SPELL_ID or name == RITUAL), _
end

local function onSummonAddon(prefix, msg, _, sender)
    if prefix ~= PREFIX or type(msg) ~= "string" or #msg > 200 then return end
    local ch = grouped()
    if ch ~= "PARTY" and ch ~= "RAID" then return end
    ns.UpdateRoster()
    ns.RefreshSummonRoster()
    local caster = findSender(sender)
    local wm = caster and ns.byGuid[caster.guid]
    if not isSummonWarlock(wm) or wm.isPlayer then return end
    if msg == "Q" then
        if own and own.phase and own.expires > GetTime() and GetTime() - (own.lastSend or 0) >= 1 then
            publish(own.phase, own.expires - GetTime())
        end
        return
    end
    local phase, token, targetKey, ttl = msg:match("^([SRX])\t([%w:]+)\t([^%s]+)\t(%d+)$")
    if not phase or #token > 40 then return end
    if phase == "X" then
        local r = records[wm.guid]
        if r and r.target == (byKey[targetKey] and byKey[targetKey].guid) then clearRecord(wm.guid, token) end
        return
    end
    local target = byKey[targetKey]
    ttl = tonumber(ttl)
    if not target or not ttl or ttl <= 0 then return end
    setRecord(wm.guid, target, token, phase, math.min(ttl, phase == "R" and 20 or 120))
end

local function onSummonSpell(event, unit, a, b, c)
    if unit ~= "player" or not warlock() then return end
    if event == "UNIT_SPELLCAST_SENT" then
        local targetName, castGUID, spellID = a, b, c
        local target = findSender(targetName)
        if not target and UnitGUID("target") then target = byKey[UnitGUID("target")] end
        if not target then return end
        stopOwn()
        seq = (seq or 0) + 1
        session = session or tostring(ns.Now())
        own = { targetKey = target.key, castGUID = castGUID, token = session .. ":" .. seq, sentAt = GetTime() }
        return
    end
    local castGUID = event == "UNIT_SPELLCAST_SENT" and b or a
    if not own or (castGUID and own.castGUID and castGUID ~= own.castGUID) then return end
    if event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        stopOwn()
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
        own.started, own.checkAt = true, nil
        publish("S", 120)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        own.success, own.checkAt = true, GetTime() + 0.3
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        own.checkAt = GetTime() + 0.3
    end
end

local function onSummonCombat(event, srcGuid, _, _, dstGuid, _, _, spellId)
    if spellId ~= SPELL_ID or srcGuid == UnitGUID("player") then return end
    local caster, target = ns.byGuid[srcGuid], ns.byGuid[dstGuid]
    if not isSummonWarlock(caster) or not target then return end
    local entry = byKey[target.guid]
    if not entry then return end
    if event == "SPELL_CAST_FAILED" then
        local r = records[srcGuid]
        if r and r.token == "observed" then clearRecord(srcGuid) end
        return
    end
    if event == "SPELL_CAST_START" then setRecord(srcGuid, entry, "observed", "S", 30)
    elseif event == "SPELL_CAST_SUCCESS" then
        local cur = records[srcGuid]
        if not cur or cur.token == "observed" then setRecord(srcGuid, entry, "observed", "R", 20) end
    end
end

local function summonTick()
    if not warlock() then return end
    ensureDB()
    local now = GetTime()
    for guid, r in pairs(records) do
        if r.expires <= now or not ns.byGuid[guid] or not ns.byGuid[r.target] then clearRecord(guid) end
    end
    if own then
        if not grouped() or not byKey[own.targetKey] then stopOwn()
        elseif own.checkAt and now >= own.checkAt then
            own.checkAt = nil
            if ritual("player", true) or ritual("player", false) then publish("S", 120)
            elseif own.success then publish("R", 20) else stopOwn() end
        elseif own.phase == "S" and now - (own.lastSend or 0) >= 10 and ritual("player", true) then publish("S", 120)
        elseif own.expires and now >= own.expires then stopOwn()
        elseif not own.phase and now - own.sentAt > 10 then own = nil end
    end
    local nextNative = {}
    for _, key in ipairs(ns.db.summon.queue) do
        local e = byKey[key]
        if e and UnitExists(e.unit) and (UnitGUID(e.unit) == e.guid) then
            local fn = C_IncomingSummon and C_IncomingSummon.HasIncomingSummon or UnitHasIncomingSummon
            if fn then
                local ok, res = pcall(fn, e.unit)
                if ok and (res == true or res == 1) then nextNative[e.guid] = true end
            end
        end
    end
    for g in pairs(nativePending) do if not nextNative[g] then dirty = true end end
    for g in pairs(nextNative) do if not nativePending[g] then dirty = true end end
    nativePending = nextNative
end

---------------------------------------------------------------- window

local function visible(show)
    if combat() then ns.Say("Change the summon list outside combat.") return end
    if win then win:SetShown(show and true or false) end
end

function ns.ShowSummon()
    if not warlock() then ns.Say("Summon queue is for warlocks.") return end
    ensureDB()
    ns.RefreshSummonRoster()
    if not win then ns.CreateSummonWindow() end
    dirty = true
    ns.RenderSummon()
    visible(true)
end

function ns.ToggleSummon()
    if win and win:IsShown() then visible(false) else ns.ShowSummon() end
end

function ns.CreateSummonWindow()
    if win or combat() then return end
    RITUAL = GetSpellInfo(SPELL_ID) or "Ritual of Summoning"
    win = CreateFrame("Frame", "CrusaderRaidToolsSummon", UIParent)
    win:SetSize(360, 500)
    win:SetFrameStrata("MEDIUM")
    win.bg = ns.Fill(win, "BACKGROUND", 0.06, 0.07, 0.09, 0.97)
    win.bg:SetAllPoints()
    ns.MakeMovable(win, win, "summon")
    ns.RestorePosition(win, "summon", "CENTER", 250, 0)
    local title = ns.Text(win, 13)
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetTextColor(0.31, 0.76, 0.97)
    title:SetText("Summon queue")
    ns.TextButton(win, "X", 20, function() visible(false) end):SetPoint("TOPRIGHT", -4, -6)
    status = ns.Text(win, 11)
    status:SetPoint("TOPLEFT", 12, -32)
    status:SetWidth(336)
    status:SetTextColor(0.7, 0.76, 0.82)
    rows = {}
    for i = 1, PAGE_SIZE do
        local row = CreateFrame("Button", "CrusaderRaidToolsSummonRow" .. i, win, "SecureActionButtonTemplate")
        row:SetSize(336, 38)
        row:SetPoint("TOPLEFT", 12, -56 - (i - 1) * 40)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
        row.bg:SetAllPoints()
        row.label = ns.Text(row, 12)
        row.label:SetPoint("LEFT", 6, 0)
        row.label:SetWidth(322)
        row:HookScript("OnClick", function(self, button)
            if button == "RightButton" and self.queueKey then ns.SummonRemove(self.queueKey) end
        end)
        rows[i] = row
    end
    local hint = ns.Text(win, 10)
    hint:SetPoint("TOPLEFT", 12, -386)
    hint:SetTextColor(0.6, 0.66, 0.72)
    hint:SetText("Left: target + ritual | Right: remove")
    local function nav(label, x, w, fn)
        local b = ns.TextButton(win, label, w, fn)
        b:SetPoint("BOTTOMLEFT", x, 14)
        b:SetHeight(22)
        return b
    end
    nav("<", 12, 28, function() if not combat() then page = math.max(1, page - 1) dirty = true ns.RenderSummon() end end)
    pageText = ns.Text(win, 11, "CENTER")
    pageText:SetPoint("BOTTOMLEFT", 48, 18)
    pageText:SetWidth(60)
    nav(">", 110, 28, function()
        if not combat() then
            page = math.min(math.max(1, math.ceil(#ns.db.summon.queue / PAGE_SIZE)), page + 1)
            dirty = true ns.RenderSummon()
        end
    end)
    nav("Clear", 148, 70, function() wipe(ns.db.summon.queue) dirty = true ns.RenderSummon() end)
    rangeBtn = ns.TextButton(win, "", 190, function()
        local nextR = ({ [30] = 50, [50] = 0, [0] = 30 })[ns.set.summonRange]
        if not combat() and nextR ~= nil then
            ns.set.summonRange = nextR
            pruneNearby()
            dirty = true
            ns.RenderSummon()
        end
    end)
    rangeBtn:SetPoint("BOTTOMLEFT", 12, 42)
    rangeBtn:SetHeight(22)
    win:Hide()
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsSummon" end
end

function ns.RenderSummon()
    if combat() or not warlock() then return end
    ensureDB()
    if not win then ns.CreateSummonWindow() end
    if not win then return end
    ns.RefreshSummonRoster()
    pruneNearby()
    local q = ns.db.summon.queue
    local pages = math.max(1, math.ceil(#q / PAGE_SIZE))
    page = math.min(pages, math.max(1, page))
    local spell = RITUAL or GetSpellInfo(SPELL_ID) or "Ritual of Summoning"
    for i, row in ipairs(rows) do
        local key = q[(page - 1) * PAGE_SIZE + i]
        local entry = key and byKey[key]
        row:SetAttribute("type1", nil)
        row:SetAttribute("macrotext1", nil)
        row.queueKey = key
        if entry and entry.target and not entry.target:find("[%s%[%],;]") then
            row:SetAttribute("type1", "macro")
            row:SetAttribute("macrotext1", "/cleartarget [nocombat]\n/targetexact [nocombat] " .. entry.target .. "\n/cast [nocombat] " .. spell)
            local suffix = ""
            if UnitIsConnected and not UnitIsConnected(entry.unit) then suffix = " |cff999999(offline)|r"
            elseif UnitIsDeadOrGhost and UnitIsDeadOrGhost(entry.unit) then suffix = " |cffff7777(dead)|r" end
            local st = ns.SummonStatusLine(entry)
            if st then suffix = suffix .. "\n|cffffcc55" .. st .. "|r" end
            row.label:SetText(((page - 1) * PAGE_SIZE + i) .. ". " .. entry.target .. suffix)
            row:Show()
        else
            row.queueKey = nil
            row:Hide()
        end
    end
    local r = ns.set.summonRange
    rangeBtn.text:SetText(r == 0 and "Auto-remove nearby: OFF" or ("Auto-remove nearby: " .. r .. " yd"))
    pageText:SetText(page .. " / " .. pages)
    status:SetText(#q == 0 and "Nobody waiting. Group members type 123 in party or raid chat."
        or (#q .. " waiting — click a name to summon."))
    if openOnShow then win:Show() openOnShow = false end
    dirty = false
end

function ns.SummonCommand(arg)
    if not warlock() then ns.Say("Summon queue is for warlocks.") return end
    ensureDB()
    arg = (arg or ""):lower():match("^%s*(.-)%s*$")
    local ann, on = arg:match("^announce%s+(%a+)%s+(on)$")
    if not ann then ann, on = arg:match("^announce%s+(%a+)%s+(off)$") end
    if arg == "announce on" or arg == "announce off" then ann, on = "all", arg:match("(%a+)$") end
    if ann then
        if ann ~= "all" and ann ~= "whisper" and ann ~= "yell" and ann ~= "say" and ann ~= "raid" then
            ns.Say("Use /crt summon announce [whisper, yell, say, raid] on or off.") return
        end
        for _, ch in ipairs({ "whisper", "yell", "say", "raid" }) do
            if ann == "all" or ann == ch then
                ns.set["summonAnnounce" .. ch:sub(1, 1):upper() .. ch:sub(2)] = on == "on"
            end
        end
        ns.Say("Summon announcements: " .. ann .. " " .. on .. ".")
        return
    end
    local range = arg:match("^range%s+(%S+)$")
    if range then
        local radius = range == "off" and 0 or tonumber(range)
        if radius == 0 or radius == 30 or radius == 50 then
            ns.set.summonRange = radius
            pruneNearby()
            dirty = true
            ns.RenderSummon()
            ns.Say(radius == 0 and "Nearby auto-removal off." or ("Nearby auto-removal: " .. radius .. " yards."))
        else ns.Say("Use /crt summon range 30, 50, or off.") end
    elseif arg == "clear" then wipe(ns.db.summon.queue) dirty = true ns.RenderSummon()
    elseif arg == "hide" then visible(false)
    elseif arg == "help" then
        ns.Say("/crt summon — show or hide the queue. show, hide, clear, range 30|50|off.")
        ns.Say("announce [whisper|yell|say|raid|all] on|off. /shelper runs the same commands.")
    elseif arg == "show" then ns.ShowSummon()
    else ns.ToggleSummon()
    end
end

---------------------------------------------------------------- hooks

ns.Command("summon", function(arg) ns.SummonCommand(arg) end)
SLASH_CRTSHELPER1 = "/shelper"
SlashCmdList.CRTSHELPER = function(msg) ns.SummonCommand((msg or ""):lower()) end

ns.On("PLAYER_ENTERING_WORLD", function()
    ensureDB()
    RITUAL = GetSpellInfo(SPELL_ID) or RITUAL
    if C_ChatInfo then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    session = session or tostring(ns.Now())
    if warlock() then ns.RefreshSummonRoster() end
end)

ns.On("GROUP_ROSTER_UPDATE", function()
    if warlock() then ns.RefreshSummonRoster() dirty = true end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if warlock() then dirty = true ns.RenderSummon() end
end)

ns.On("PLAYER_REGEN_DISABLED", function()
    if warlock() and status then status:SetText("In combat — requests stay queued; summoning waits.") end
end)

for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
    ns.On(ev, function(msg, sender, _, _, _, _, _, _, _, _, _, guid)
        ns.SummonRequest(msg, sender, guid)
    end)
end

ns.On("CHAT_MSG_ADDON", onSummonAddon)

ns.OnCombatLog(onSummonCombat)

for _, ev in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }) do
    ns.On(ev, onSummonSpell)
end

local acc, tickAcc = 0, 0
ns.Every(function()
    if not warlock() then return end
    summonTick()
    tickAcc = tickAcc + 1
    if tickAcc >= 2 then tickAcc = 0 pruneNearby() end
    if dirty then ns.RenderSummon() end
end)