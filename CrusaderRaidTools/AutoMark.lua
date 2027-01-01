-- Automatic raid marks: which pack is ours, which mob gets which mark, who in the raid does it, and the marks bar.
local _, ns = ...
ns.Feature("marks")

local M = {}
ns.marks = M
M.NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
M.GROUPS = { "kill", "cc", "other" }

local LAG = 3             -- seconds the server may take to show a mark
local MANUAL_HOLD = 60    -- a manual mark out of view stays protected this long out of combat
local HOVER_HOLD = 10     -- the same for marks given with the kill order on mouseover
local UNSEEN = 10         -- a picked pack out of view this long is given up
local SPREAD = 10         -- yards between mobs that count as one pack
local JOIN_TIME = 8       -- mobs that come into view this soon after the pack was picked can still belong to it
local SWEEP_GAP = 3       -- seconds between two mobs of one sweep
local PEER_TIMEOUT = 25   -- a marker not heard for this long is gone
local LISTEN = 3          -- after joining, wait for the others before marking

local byWord, RANK = {}, { kill = 1, cc = 2, other = 3 }
for i, name in ipairs(M.NAMES) do byWord[name:lower()] = i end

local raidByKey, raidByMap = {}, {}
M.raidByKey = raidByKey
for _, t in ipairs(ns.PACK_TIERS) do
    for _, r in ipairs(t.raids) do
        r.tier, raidByKey[r.key], r.can = t, r, {}
        for _, m in ipairs(r.maps) do raidByMap[m] = r end
        for _, m in ipairs(r.mobs) do r.can[m[1]:lower()] = m.can end
    end
end

---------------------------------------------------------------- lists

-- Solo and in a party everyone may mark; in a raid only leader or assistant.
function M.MayMark()
    if IsInRaid() and not UnitIsGroupLeader("player") and not UnitIsGroupAssistant("player") then
        return false, "You need raid leader or assistant to set marks."
    end
    return true
end

function M.Parse(text)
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

function M.Reserved(icon)
    return ns.set.markKeep and ns.db.marks[icon] ~= nil
end

-- { { mob, group, marks }, ... }: the user's list, or the suggested one. Only edited lists are saved.
local suggested = {}
local function newSuggested(raid)
    local list = {}
    for i, r in ipairs(raid.mobs) do list[i] = { mob = r[1], group = r[2], marks = r[3] } end
    return list
end

-- Lists saved up to 2.7 have no groups, and were saved even when nothing was changed.
local function upgrade(raid, old)
    local new, byMob, same = newSuggested(raid), {}, #old == #raid.mobs
    for i, r in ipairs(raid.mobs) do byMob[r[1]:lower()] = r end
    for i, r in ipairs(old) do
        local s = raid.mobs[i]
        if not s or r.mob ~= s[1] or r.marks ~= (s.was or s[3]) then same = false end
        local known = byMob[(r.mob or ""):lower()]
        r.group = known and known[2] or "kill"
        if known and r.marks == (known.was or known[3]) then r.marks = known[3] end
    end
    return same and new or old, same
end

function M.List(raid)
    local saved = ns.db.packs[raid.key]
    if type(saved) == "table" then
        if saved[1] and not saved[1].group then
            local list, same = upgrade(raid, saved)
            ns.db.packs[raid.key] = not same and list or nil
            if same then suggested[raid.key] = list end
            return list
        end
        return saved
    end
    suggested[raid.key] = suggested[raid.key] or newSuggested(raid)
    return suggested[raid.key]
end
function M.Edited(raid) ns.db.packs[raid.key] = M.List(raid) end
function M.Suggest(raid) ns.db.packs[raid.key], suggested[raid.key] = nil, nil end

function M.RaidHere()
    local inside, kind = IsInInstance()
    return inside and kind == "raid" and raidByMap[select(8, GetInstanceInfo())] or nil
end

function M.CleanName(name) return ((name or ""):gsub("%-$", "")) end
function M.Rule(name, raid)
    name = M.CleanName(name):lower()
    for i, r in ipairs(M.List(raid)) do
        if r.mob ~= "" and r.mob:lower() == name then return r, i end
    end
end

function M.ValidMob(unit)
    return UnitExists(unit) and not UnitIsDead(unit) and not UnitIsPlayer(unit) and not UnitPlayerControlled(unit)
        and UnitCanAttack("player", unit) and UnitIsEnemy("player", unit)
end

---------------------------------------------------------------- one primary marker

-- Every client with automatic marks on tells the group. The newest "take over" wins, then the leader, then the lowest guid,
-- so all clients come to the same answer without asking each other.
local peers = {}          -- [guid] = { on, claim, seen }
local sentAt, sentState, listenUntil, wasGrouped = -100, nil, 0, false
local lastPrimary

local function wants() return ns.FeatureOn("marks") and (ns.set.markPacks or ns.set.markKeep) and not ns.set.markSlave end
local function able(m) return not IsInRaid() or UnitIsGroupLeader(m.unit) or UnitIsGroupAssistant(m.unit) end

function M.Primary()
    local best, claim, leader
    for _, m in ipairs(ns.roster) do
        local p = peers[m.guid]
        local on = m.isPlayer and wants() or p and p.on and GetTime() - p.seen < PEER_TIMEOUT
        if on and m.online and able(m) then
            local c, l = m.isPlayer and (ns.db.markClaim or 0) or p and p.claim or 0, UnitIsGroupLeader(m.unit) and true or false
            local better = not best or c > claim
            if best and c == claim then
                if l ~= leader then better = l else better = m.guid < best.guid end
            end
            if better then best, claim, leader = m, c, l end
        end
    end
    return best
end

function M.AmPrimary()
    local p = M.Primary()
    return p ~= nil and p.isPlayer and GetTime() >= listenUntil
end

-- Somebody else does it, so nothing may be marked automatically here.
function M.Blocked()
    local p = M.Primary()
    if p and not p.isPlayer then return p.name .. " is the primary marker. Take over first, or ask them." end
end

local function tell(ask)
    local on = wants() and 1 or 0
    sentAt, sentState = GetTime(), on .. "~" .. (ns.db.markClaim or 0)
    ns.Send("P~" .. UnitGUID("player") .. "~" .. sentState .. "~" .. (ask and 1 or 0))
end

-- Switched off or on again: the others must know whether this client still marks.
ns.OnFeature("marks", function() if IsInGroup() then tell() end end)

local function watchPeers()
    local grouped = IsInGroup() or IsInRaid()
    if not grouped then
        if wasGrouped then wipe(peers) ns.db.markClaim = 0 end
        wasGrouped, lastPrimary, sentState = false, nil, nil
        return
    end
    if not wasGrouped then
        wasGrouped, listenUntil = true, GetTime() + LISTEN
        tell(true)
    elseif sentState ~= (wants() and 1 or 0) .. "~" .. (ns.db.markClaim or 0) or wants() and GetTime() - sentAt >= 10 then
        tell()
    end
end

---------------------------------------------------------------- who has which mark

local mine = {}           -- [mob guid] = { icon, t, seen, ok }: marks we gave automatically
local moved = {}          -- [guid] = when we took its mark away
local skip = {}           -- [guid] = true: somebody removed our mark, so leave this mob alone
local fails = {}          -- [guid] = marks the server did not accept
local held = {}           -- [icon] = { guid, seen, ttl }: marks set by hand, by others, or on players
local hover = {}          -- [guid] = icon given with the kill order on mouseover
local pack = {}           -- [guid] = true
local pickedAt, seenAt, picked = -100, -100, false
local sweptAt, closerSince = -100, nil
local newTarget = false
local fighting = false

local function forget(guid)
    mine[guid], moved[guid], skip[guid], fails[guid], hover[guid], pack[guid] = nil, nil, nil, nil, nil, nil
    for icon, h in pairs(held) do if h.guid == guid then held[icon] = nil end end
end

local function taken(icon)
    local h = held[icon]
    return M.Reserved(icon) or h and (fighting or GetTime() - h.seen < h.ttl) or false
end

-- Everything in view once: { unit, guid, icon, manual, near }. near: may be picked for a pack.
-- Marks that are not ours count as set by hand and are never moved.
local function look()
    local now, units, done, where = GetTime(), {}, {}, {}
    local function add(unit, near)
        if not UnitExists(unit) then return end
        local guid = UnitGUID(unit)
        if not guid or done[guid] then return end
        local u = { unit = unit, guid = guid, near = near, dead = UnitIsDead(unit), icon = GetRaidTargetIndex(unit) or nil }
        done[guid], units[#units + 1] = true, u
        if u.icon == 0 then u.icon = nil end
        if u.icon and not u.dead then where[u.icon] = UnitIsPlayer(unit) and "player" or "mob" end
    end
    add("target", true)
    for i = 1, 40 do add("nameplate" .. i, true) end
    add("mouseover", false)
    for _, m in ipairs(ns.roster) do
        add(m.unit, false)
        if m.unit ~= "player" then add(m.unit .. "target", fighting) end
    end
    for _, u in ipairs(units) do
        local guid, has, a = u.guid, u.icon, mine[u.guid]
        if u.dead then
            u.icon = nil
        elseif a and now - a.t < LAG then
            if has == a.icon then a.ok = true end
            u.icon, a.seen = a.icon, now
        elseif moved[guid] and now - moved[guid] < LAG then
            u.icon = nil
        elseif a and has == a.icon then
            a.ok, a.seen, fails[guid] = true, now, nil
        elseif a and not has then
            mine[guid] = nil
            if not a.ok then
                fails[guid] = (fails[guid] or 0) + 1
                if fails[guid] >= 3 then skip[guid] = true end
            elseif where[a.icon] ~= "mob" then
                skip[guid] = true -- removed by hand; when it only went to another mob, this one gets a new mark
            end
        elseif has then
            mine[guid], u.manual = nil, true
            held[has] = { guid = guid, seen = now, ttl = hover[guid] == has and HOVER_HOLD or MANUAL_HOLD }
        end
        if not u.manual then
            for icon, h in pairs(held) do
                if h.guid == guid and now - (h.t or -100) >= LAG then held[icon] = nil end -- t: the server has not answered yet
            end
        end
    end
    return units
end

local autoCalling = false
local function autoSetMark(unit, icon)
    autoCalling = true
    SetRaidTarget(unit, icon)
    autoCalling = false
end
M.AutoSetMark = autoSetMark

local function onManualMark(unit, icon)
    if autoCalling or not unit or not UnitExists(unit) then return end
    local guid = UnitGUID(unit)
    if not guid then return end
    local now = GetTime()
    mine[guid], moved[guid], hover[guid] = nil, nil, nil
    for i, h in pairs(held) do
        if h.guid == guid then held[i] = nil end
    end
    if not icon or icon == 0 then
        if not UnitIsPlayer(unit) then skip[guid] = true end
    else
        skip[guid] = nil
        for g, a in pairs(mine) do
            if a.icon == icon then mine[g] = nil end
        end
        held[icon] = { guid = guid, seen = now, t = now, ttl = MANUAL_HOLD }
    end
    if M.OnManualMark then M.OnManualMark(unit, guid, icon or 0) end
end
if hooksecurefunc then hooksecurefunc("SetRaidTarget", onManualMark) end

local function setMark(unit, guid, icon)
    local now = GetTime()
    for g, a in pairs(mine) do
        if a.icon == icon and g ~= guid then mine[g], moved[g] = nil, now end
    end
    moved[guid] = nil
    mine[guid] = { icon = icon, t = now, seen = now, at = ns.Now() }
    autoSetMark(unit, icon)
end

---------------------------------------------------------------- which pack

-- The client has no distance to mobs, only "is it in range of this item" (the largest range that fits comes first).
local RANGES = { { 10, 32321 }, { 15, 33069 }, { 20, 10645 }, { 25, 24268 }, { 30, 835 }, { 35, 24269 }, { 40, 28767 }, { 45, 23836 }, { 60, 32825 }, { 80, 35278 } }
local function range(unit)
    local known
    if IsItemInRange then
        for _, r in ipairs(RANGES) do
            local inside = IsItemInRange(r[2], unit)
            if inside == true or inside == 1 then return r[1] end
            known = known or inside ~= nil
        end
    end
    if known then return 100 end
    return CheckInteractDistance(unit, 3) and 10 or CheckInteractDistance(unit, 4) and 28 or 60
end

local function pick(anchor, mobs, byHand)
    wipe(pack)
    for _, u in ipairs(mobs) do
        if u == anchor or math.abs(u.range - anchor.range) <= SPREAD then pack[u.guid] = true end
    end
    pack[anchor.guid] = true
    pickedAt, seenAt, picked, closerSince = GetTime(), GetTime(), byHand, nil
end

-- mobs: units from the raid's list. The target decides, else the closest ones; a pack picked by hand stays until it is gone.
local function choosePack(mobs)
    local now = GetTime()
    if fighting then
        local any = false
        for _, u in ipairs(mobs) do u.fights = UnitAffectingCombat(u.unit) any = any or u.fights end
        if any then
            for _, u in ipairs(mobs) do pack[u.guid] = u.fights and true or nil end
        end
        return
    end
    local member, other
    for _, u in ipairs(mobs) do u.range = range(u.unit) end
    for _, u in ipairs(mobs) do
        if u.unit == "target" and (newTarget or not next(pack)) then -- an old target must not undo a sweep
            newTarget = false
            if not pack[u.guid] then return pick(u, mobs, true) end
            picked = true
        end
        if pack[u.guid] then
            seenAt = now
            if not member or u.range < member.range then member = u end
        elseif u.near and (not other or u.range < other.range) then
            other = u
        end
    end
    if not other then return end
    if not member then
        if not next(pack) or now - seenAt > (picked and UNSEEN or LAG) then pick(other, mobs, false) end
        return
    end
    if now - pickedAt < JOIN_TIME then -- not after a sweep, which names the mobs
        for _, u in ipairs(mobs) do
            if u.near and not pack[u.guid] and math.abs(u.range - member.range) <= SPREAD / 2 then pack[u.guid] = true end
        end
    end
    -- Clearly closer for more than a moment, so walking between two packs does not swap the marks to and fro.
    if picked or member.range - other.range < SPREAD then closerSince = nil return end
    closerSince = closerSince or now
    if now - closerSince >= 1.5 then pick(other, mobs, false) end
end

---------------------------------------------------------------- which mark

-- Kill targets choose first, then mobs to control, then the rest. In a fight nobody loses a mark. fresh: start over.
local function assign(mobs, fresh)
    local list, claimed, want, visible = {}, {}, {}, {}
    for _, u in ipairs(mobs) do
        visible[u.guid] = true
        if pack[u.guid] and not u.manual and not skip[u.guid] then list[#list + 1] = u end
    end
    for guid, a in pairs(mine) do
        if pack[guid] and not visible[guid] and GetTime() - a.seen < UNSEEN then claimed[a.icon] = true end
    end
    table.sort(list, function(a, b)
        local ga, gb = RANK[a.rule.group] or 3, RANK[b.rule.group] or 3
        if ga ~= gb then return ga < gb end
        if a.index ~= b.index then return a.index < b.index end
        if not fresh and (a.icon ~= nil) ~= (b.icon ~= nil) then return a.icon ~= nil end
        return a.guid < b.guid
    end)
    if fighting then
        for _, u in ipairs(list) do
            if u.icon and (not fresh or u.rule.group == "cc") then want[u], claimed[u.icon] = u.icon, true end
        end
    end
    local n = 0
    for _, u in ipairs(list) do
        if not want[u] then
            local best
            for _, icon in ipairs((M.Parse(u.rule.marks))) do
                if not claimed[icon] and not taken(icon) then
                    if u.icon == icon and not fresh then best = icon break end
                    best = best or icon
                end
            end
            if best then want[u], claimed[best] = best, true end
        end
    end
    for _, u in ipairs(list) do
        if want[u] then
            n = n + 1
            if want[u] ~= u.icon then setMark(u.unit, u.guid, want[u]) end
        end
    end
    return n
end

-- Marks of ours on mobs in view that are not in the pack any more.
local function tidy(units)
    if fighting then return end
    for _, u in ipairs(units) do
        if mine[u.guid] and not pack[u.guid] then
            mine[u.guid], moved[u.guid] = nil, GetTime()
            autoSetMark(u.unit, 0)
        end
    end
end

local function listed(units, raid)
    local mobs = {}
    for _, u in ipairs(units) do
        if (u.near or pack[u.guid]) and M.ValidMob(u.unit) then
            u.rule, u.index = M.Rule(UnitName(u.unit), raid)
            if u.rule then mobs[#mobs + 1] = u end
        end
    end
    return mobs
end

local function scan()
    if not ns.set.markPacks or not IsInGroup() then return end
    local raid = M.RaidHere()
    if not raid then return end
    local units = look()
    if not M.AmPrimary() or not M.MayMark() then return end
    local mobs = listed(units, raid)
    choosePack(mobs)
    assign(mobs)
    tidy(units)
end

local waiting = false
local function soon() -- several nameplates appear at once
    if waiting then return end
    waiting = true
    C_Timer.After(0.1, function() waiting = false scan() end)
end

-- Start this pack over: the target's, or the closest one. Marks set by hand stay.
function M.Remark()
    local ok, why = M.MayMark()
    if not ok then ns.Say(why) return end
    local raid = M.RaidHere()
    if not raid then ns.Say("Packs are only marked inside a raid.") return end
    local units = look()
    if not fighting then wipe(pack) end
    local mobs = listed(units, raid)
    choosePack(mobs)
    for guid in pairs(pack) do skip[guid], fails[guid] = nil, nil end
    local n = assign(mobs, true)
    tidy(units)
    ns.Say(n > 0 and "Pack marked again: " .. n .. " mobs."
        or #mobs > 0 and "No free mark for this pack. Marks set by hand are kept; 'Clear all' removes them."
        or "No mob from the " .. raid.label .. " list in view. Enemy nameplates (V) have to be on.")
end

-- Everything in view stays without marks until Re-mark; the next pack is marked as usual.
local function leaveAlone()
    for _, u in ipairs(look()) do if not UnitIsPlayer(u.unit) then skip[u.guid] = true end end
    wipe(mine) wipe(held) wipe(hover) wipe(moved)
end
function M.Cleared()
    leaveAlone()
    if IsInGroup() then ns.Send("X~" .. UnitGUID("player") .. "~all") end
end

local function keyDown()
    local key = ns.set.markKey
    if key == "CTRL" then return IsControlKeyDown() elseif key == "SHIFT" then return IsShiftKeyDown() end
    return IsAltKeyDown()
end

-- Holding the key and moving over mobs makes them the pack. True when the mob is in the raid's list.
local function sweep()
    local raid = ns.set.markPacks and ns.set.markSweep and M.RaidHere()
    if not raid or not M.ValidMob("mouseover") or not M.Rule(UnitName("mouseover"), raid) then return false end
    local ok, why = M.MayMark()
    if not ok then M.SayOnce(why) return true end
    local guid, now = UnitGUID("mouseover"), GetTime()
    skip[guid] = nil
    local units = look()
    -- Exactly the mobs touched, for packs too close together to tell apart by range.
    if not fighting and now - sweptAt >= SWEEP_GAP then wipe(pack) end
    pack[guid] = true
    pickedAt, newTarget = -100, false
    sweptAt, seenAt, picked = now, now, true
    assign(listed(units, raid))
    tidy(units)
    return true
end

---------------------------------------------------------------- kill order on mouseover

local lastSaid = {}
function M.SayOnce(text) -- not on every mob
    if GetTime() - (lastSaid[text] or -100) < 30 then return end
    lastSaid[text] = GetTime()
    ns.Say(text)
end

local function pointAt()
    if not keyDown() or sweep() then return end
    if not ns.set.markHover or not M.ValidMob("mouseover") then return end
    look()
    local guid = UnitGUID("mouseover")
    if GetRaidTargetIndex("mouseover") or mine[guid] then return end
    for _, h in pairs(held) do if h.guid == guid and GetTime() - (h.t or -100) < LAG then return end end
    local ok, why = M.MayMark()
    if not ok then M.SayOnce(why) return end
    local ours, order = {}, M.Parse(ns.set.markOrder)
    for g, a in pairs(mine) do if pack[g] then ours[a.icon] = true end end
    local pick
    for _, icon in ipairs(order) do
        if not ours[icon] and not taken(icon) then pick = icon break end
    end
    if not pick then
        for _, icon in ipairs(order) do
            if not taken(icon) then pick = icon break end
        end
    end
    if pick then
        for g, a in pairs(mine) do if a.icon == pick then mine[g], moved[g] = nil, GetTime() end end
        hover[guid], held[pick] = pick, { guid = guid, seen = GetTime(), t = GetTime(), ttl = HOVER_HOLD }
        autoSetMark("mouseover", pick)
        return
    end
    M.SayOnce("No free mark left in your kill order.")
end

---------------------------------------------------------------- roles

function M.TakeOver()
    local ok, why = M.MayMark()
    if not ok then ns.Say(why) return end
    ns.set.markSlave = false
    if not ns.set.markPacks and not ns.set.markKeep then ns.set.markPacks = true end
    local top = ns.Now()
    for _, p in pairs(peers) do top = math.max(top, p.claim + 1) end
    ns.db.markClaim = top
    tell()
    M.Changed()
end

function M.StepDown()
    ns.set.markSlave = true
    ns.db.markClaim = 0
    if IsInGroup() then tell() end
    M.Changed()
end

-- For the bar and the marks page: text, and whether this client is the one marking.
function M.Status()
    if not IsInGroup() then return "Not in a group", false end
    local p = M.Primary()
    if not p then return ns.set.markSlave and "Slave mode, no primary" or "Automatic marks are off", false end
    if p.isPlayer then
        local ok = M.MayMark()
        return ok and "Primary: you" or "You need assistant", ok
    end
    return "Primary: " .. p.name, false
end

local function watchRole()
    local p = M.Primary()
    local guid = p and p.guid
    if guid == lastPrimary then return end
    local me = UnitGUID("player")
    if lastPrimary == me and p then -- so the next one does not take our marks for ones set by hand
        for g, a in pairs(mine) do ns.Send("U~" .. me .. "~" .. a.icon .. "~" .. g) end
        wipe(mine)
    end
    if guid == me then wipe(held) end -- marks of the one before, on mobs out of view
    if lastPrimary and p and (guid == me or lastPrimary == me) then
        ns.Say(guid == me and "You are the primary marker now." or p.name .. " is the primary marker now. Your automatic marks are paused.")
    end
    lastPrimary = guid
end

function M.Changed()
    watchRole()
    M.RefreshBar()
    ns.RefreshMarks()
    ns.RefreshOptions()
end

ns.OnMessage("P", function(m, rest)
    local on, claim, ask = rest:match("^([01])~(%d+)~([01])$")
    if not on then return end
    -- A claim far in the future would lock everybody else out.
    peers[m.guid] = { on = on == "1", claim = math.min(tonumber(claim), ns.Now() + 60), seen = GetTime() }
    if ask == "1" and wants() then tell() end
    watchRole()
    M.RefreshBar()
end)
ns.OnMessage("U", function(m, rest)
    local icon, guid = rest:match("^([1-8])~(.+)$")
    if not icon then return end
    icon = tonumber(icon)
    if held[icon] and held[icon].guid == guid then held[icon] = nil end
    mine[guid] = { icon = icon, t = -100, seen = GetTime(), ok = true, at = ns.Now() }
end)
ns.OnMessage("X", function(m) if able(m) then leaveAlone() end end)

---------------------------------------------------------------- events

ns.On("UPDATE_MOUSEOVER_UNIT", pointAt)
ns.On("MODIFIER_STATE_CHANGED", function(_, down) if down == 1 then pointAt() end end)
ns.On("PLAYER_TARGET_CHANGED", function() newTarget = true soon() end)
ns.On("NAME_PLATE_UNIT_ADDED", soon)
ns.On("PLAYER_ENTERING_WORLD", function()
    -- Kept across /reload, or our own marks would look like ones set by hand.
    if type(ns.db.autoMarks) ~= "table" then ns.db.autoMarks = {} end
    if mine ~= ns.db.autoMarks then
        mine = ns.db.autoMarks
        for guid, a in pairs(mine) do
            if ns.Now() - (a.at or 0) > 3600 then mine[guid] = nil else a.t, a.seen, a.ok = -100, GetTime(), true end
        end
    end
    wipe(pack) wipe(skip) wipe(held)
    for _, r in ipairs(RANGES) do GetItemInfo(r[2]) end -- the range of an item is only known once it is loaded
end)
ns.OnCombatLog(function(event, _, _, _, dstGuid)
    if event == "UNIT_DIED" and dstGuid then
        local ours = pack[dstGuid]
        forget(dstGuid)
        if ours then soon() end
    end
end)

-- The whole group has to be out of combat; you alone can leave it by dying.
local function watchFight()
    local now = false
    for _, m in ipairs(ns.roster) do
        if UnitAffectingCombat(m.unit) then now = true break end
    end
    if fighting and not now then wipe(held) wipe(hover) wipe(pack) end
    fighting = now
end

ns.Every(function()
    watchPeers()
    watchRole()
    watchFight()
    scan()
    M.RefreshBar()
end)

---------------------------------------------------------------- marks bar

local bar, popup
local ICON_ORDER = { 8, 7, 6, 5, 4, 3, 2, 1 }

function M.RefreshBar()
    if not bar then return end
    local showIcons, showClear, showMore = ns.set.markBarIcons, ns.set.markBarClear, ns.set.markBarMore
    local on = ns.PanelOn("marks") and (showIcons or showClear or showMore)
    bar:SetShown(on)
    if not on then
        if popup then popup:Hide() end
        return
    end
    local size = ns.set.markBarSize or 20
    local gap, pad = 2, 4
    local vertical = ns.set.markBarLayout == "col"
    ns.SetFrameScale(bar, ns.set.markBarScale or 1, "CrusaderRaidToolsMarkBar")
    bar.bg:SetVertexColor(0.06, 0.07, 0.09, ns.set.markBarBgAlpha or 0.85)
    local pos, maxW, maxH = pad, size, size
    local function place(b, w, h)
        b:SetSize(w, h)
        b:ClearAllPoints()
        if vertical then
            b:SetPoint("TOPLEFT", pad, -pos)
            pos = pos + h + gap
            maxW = math.max(maxW, w)
        else
            b:SetPoint("TOPLEFT", pos, -pad)
            pos = pos + w + gap
            maxH = math.max(maxH, h)
        end
    end
    for _, b in ipairs(bar.icons) do
        b:SetShown(showIcons)
        if showIcons then
            b.tex:SetSize(math.max(8, size - 4), math.max(8, size - 4))
            place(b, size, size)
        end
    end
    bar.clear:SetShown(showClear)
    if showClear then place(bar.clear, vertical and math.max(26, size) or math.max(26, size + 6), size) end
    bar.more:SetShown(showMore)
    if showMore then place(bar.more, vertical and math.max(26, size) or math.max(22, size), size) end
    if bar:GetLeft() and bar:GetTop() then ns.PinCorner(bar, "CrusaderRaidToolsMarkBar") end
    if vertical then
        bar:SetSize(maxW + pad * 2, pos - gap + pad)
    else
        bar:SetSize(pos - gap + pad, maxH + pad * 2)
    end
    if popup and popup:IsShown() then
        local text, active = M.Status()
        popup.status:SetText(text)
        popup.status:SetTextColor(active and 0.4 or 0.75, active and 0.85 or 0.75, active and 0.45 or 0.75)
        popup.auto.text:SetText(ns.set.markPacks and "Auto: on" or "Auto: off")
        popup.role.text:SetText(active and "Slave mode" or "Take over")
    end
end

local function togglePopup()
    if not popup then
        popup = ns.LootPanel("CrusaderRaidToolsMarkPopup", "Raid marks", 196, 102, { fixed = true })
        popup.status = ns.Text(popup, 11)
        popup.status:SetPoint("TOPLEFT", 6, -32)
        popup.status:SetWidth(184)
        local function pbtn(x, y, w, label, fn)
            local b = ns.TextButton(popup, label, w, function() fn() M.RefreshBar() end)
            b:SetPoint("TOPLEFT", x, y)
            return b
        end
        pbtn(4, -50, 92, "Re-mark pack", M.Remark)
        pbtn(100, -50, 92, "Clear all", function() M.ClearAll() end)
        popup.auto = pbtn(4, -76, 92, "", function()
            ns.set.markPacks = not ns.set.markPacks
            M.Changed()
        end)
        popup.role = pbtn(100, -76, 92, "", function()
            if select(2, M.Status()) then M.StepDown() else M.TakeOver() end
        end)
        popup:Hide()
        if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsMarkPopup" end
    end
    if popup:IsShown() then popup:Hide() return end
    popup:ClearAllPoints()
    local bottom = bar:GetBottom()
    if bottom and bottom < 110 then
        popup:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
    else
        popup:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4)
    end
    popup:Show()
    M.RefreshBar()
end

function ns.CreateMarkBar()
    bar = CreateFrame("Frame", "CrusaderRaidToolsMarkBar", UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar:SetSize(8 * 22 + 52 + 8, 28)
    bar.bg = ns.Fill(bar, "BACKGROUND", 0.06, 0.07, 0.09, 0.85)
    bar.bg:SetAllPoints()
    ns.MakeMovable(bar, bar, "CrusaderRaidToolsMarkBar", function() return ns.set.markBarLocked end)
    bar:SetScale(ns.set.markBarScale)
    ns.RestorePosition(bar, "CrusaderRaidToolsMarkBar", "TOP", 0, -60)
    local function drag(b)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", bar:GetScript("OnDragStart"))
        b:SetScript("OnDragStop", bar:GetScript("OnDragStop"))
    end
    bar.icons = {}
    for i, id in ipairs(ICON_ORDER) do
        local b = CreateFrame("Button", nil, bar)
        b:SetSize(20, 20)
        b.bg = ns.Fill(b, "BACKGROUND", 0.14, 0.16, 0.2, 1)
        b.bg:SetAllPoints()
        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetPoint("CENTER")
        tex:SetSize(16, 16)
        tex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. id)
        b.tex = tex
        b:SetScript("OnClick", function()
            if not UnitExists("target") then return end
            SetRaidTarget("target", GetRaidTargetIndex("target") == id and 0 or id)
        end)
        b:SetScript("OnEnter", function() b.bg:SetVertexColor(0.24, 0.42, 0.55, 1) end)
        b:SetScript("OnLeave", function() b.bg:SetVertexColor(0.14, 0.16, 0.2, 1) end)
        drag(b)
        bar.icons[i] = b
    end
    bar.clear = ns.TextButton(bar, "Clr", 26, function() M.ClearAll() end)
    drag(bar.clear)
    bar.more = ns.TextButton(bar, "...", 22, togglePopup)
    drag(bar.more)
    ns.ListGrip(bar, { setting = "markBarScale", low = 0.6, high = 1.8, step = 0.05, refresh = M.RefreshBar, locked = function() return ns.set.markBarLocked end })
    M.RefreshBar()
end
