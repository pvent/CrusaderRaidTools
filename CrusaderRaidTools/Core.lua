-- Roster, spell availability, cooldown storage, group sync and slash commands.
local ADDON, ns = ...

local PREFIX = "CRT2"
local KNOWN_TTL = 24 * 3600      -- forget confirmed spells after a day (people respec)
local INSPECT_REFRESH = 1800
local INSPECT_TIMEOUT = 4
local INSPECT_QUIET = 1.5        -- leave other addons' inspects alone for this long
local MAX_LOG, MAX_SNAPSHOTS = 300, 100

ns.byKey, ns.byId, ns.byName = {}, {}, {}
ns.roster, ns.byGuid = {}, {}

-- Functions the user can switch off (see Features.lua). A file names its function at the top with ns.Feature("key"), or none
-- with ns.Feature(); whatever it registers below is skipped while that function is off.
local feature
local featureHooks = {}
function ns.Feature(key) feature = key end
function ns.FeatureOn(key) return key == nil or not (ns.db and ns.db.off[key]) end
function ns.OnFeature(key, fn) featureHooks[key] = featureHooks[key] or {} table.insert(featureHooks[key], fn) end
function ns.FeatureChanged(key, on) for _, fn in ipairs(featureHooks[key] or {}) do fn(on) end end
local function gate(fn, answer)
    local key = feature
    if not key then return fn end
    return function(...)
        if ns.FeatureOn(key) then return fn(...) end
        if answer then ns.SayOff(key) end
    end
end

-- Other files add their own event handlers and once-per-second jobs here.
-- PLAYER_ENTERING_WORLD always runs: it prepares saved data that is needed once the function is switched on.
local extra, jobs = {}, {}
function ns.On(event, fn)
    extra[event] = extra[event] or {}
    table.insert(extra[event], event == "PLAYER_ENTERING_WORLD" and fn or gate(fn))
end
function ns.Every(fn) jobs[#jobs + 1] = gate(fn) end

-- fn(event, srcGuid, srcName, srcFlags, dstGuid, dstName, dstFlags, spellId, spellName) for every combat log line,
-- so return early. Pull hooks get the saved boss pull: { t, boss, lines, result, length }.
local combatHooks, pullHooks, pullEndHooks = {}, {}, {}
function ns.OnCombatLog(fn) combatHooks[#combatHooks + 1] = gate(fn) end
function ns.OnPull(fn) pullHooks[#pullHooks + 1] = gate(fn) end
function ns.OnPullEnd(fn) pullEndHooks[#pullEndHooks + 1] = gate(fn) end

-- Extra slash commands: fn(argument in lower case, argument as typed).
local commands = {}
function ns.Command(name, fn) commands[name] = gate(fn, true) end

-- Addon messages "KIND~own guid~rest" of other files: fn(roster entry of the sender, rest).
-- ns.spoke: everybody whose addon was heard since the last reload.
local messages = {}
ns.spoke = {}
function ns.OnMessage(kind, fn) messages[kind] = gate(fn) end

function ns.Say(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff4fc3f7CrusaderRaidTools|r " .. text)
end

-- Several chat lines, a little apart so the server does not mute us. where: "GROUP", "RAID_WARNING", "GUILD", "OFFICER", "WHISPER" with a name.
-- Group messages without a group only show in your own chat.
local nextLine = 0
function ns.Chat(lines, where, to)
    where = where or "GROUP"
    if (where == "GROUP" or where == "RAID_WARNING") and not IsInGroup() and not IsInRaid() then
        for _, text in ipairs(lines) do ns.Say(text) end
        return
    end
    if where == "RAID_WARNING" and not (IsInRaid() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player"))) then where = "GROUP" end
    if where == "GROUP" then where = IsInRaid() and "RAID" or "PARTY" end
    for _, text in ipairs(lines) do
        nextLine = math.max(nextLine + 0.35, GetTime())
        C_Timer.After(nextLine - GetTime(), function() SendChatMessage(text, where, nil, to) end)
    end
end

-- Server time is the same for everyone and keeps counting across /reload.
function ns.Now()
    return GetServerTime and GetServerTime() or time()
end

-- This server can add a trailing "-" to names in combat log and addon messages.
function ns.ShortName(name)
    return name and name:match("^[^%-]+") or nil
end

-- "inv,  invite" becomes { "inv", "invite" }. Every list in the options is separated by commas.
function ns.SplitList(text)
    local out = {}
    for part in text:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" then out[#out + 1] = part end
    end
    return out
end

function ns.FormatTime(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    if sec >= 3600 then return string.format("%d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60) end
    return string.format("%d:%02d", sec / 60, sec % 60)
end

---------------------------------------------------------------- saved data

-- Every window has the same settings, so they differ only by a prefix: width, manaWidth, buffWidth.
function ns.OptionKey(prefix, name)
    return prefix == "" and name or prefix .. name:sub(1, 1):upper() .. name:sub(2)
end

-- Copies the shared look to every window without a look of its own, so the windows only read their own settings.
ns.LOOK = { "font", "texture", "fontSize", "outline", "classNames" }
function ns.SyncLook()
    for _, prefix in ipairs({ "", "mana", "buff", "loot" }) do
        for _, name in ipairs(ns.LOOK) do
            local key = ns.OptionKey(prefix, name)
            if ns.DEFAULTS[key] ~= nil and not ns.set[ns.OptionKey(prefix, "ownLook")] then ns.set[key] = ns.set[ns.OptionKey("look", name)] end
        end
    end
end

local function initSpells()
    for _, sp in ipairs(ns.SPELLS) do
        ns.byKey[sp.key] = sp
        sp.localName, _, sp.icon = GetSpellInfo(sp.ids[1])
        sp.label = sp.item and sp.name or sp.localName or sp.name
        sp.icon = sp.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
        for _, id in ipairs(sp.ids) do ns.byId[id] = sp end
        if sp.localName then ns.byName[sp.localName] = sp end
        if not sp.item and GetSpellBaseCooldown then
            local ok, ms = pcall(GetSpellBaseCooldown, sp.ids[1])
            if ok and type(ms) == "number" and ms >= 30000 then sp.cd = ms / 1000 end
        end
    end
    ns.SPIRIT_PROBE.localName = GetSpellInfo(ns.SPIRIT_PROBE.ids[1])
end

local function initDB()
    if type(CrusaderRaidToolsDB) ~= "table" then CrusaderRaidToolsDB = {} end
    local db = CrusaderRaidToolsDB
    for _, field in ipairs({ "cds", "known", "log", "snapshots", "oils", "breaks", "blessFor", "buffOn", "pally", "manaWatch", "unknownBuffs", "signups", "aliases", "gear", "roles", "assign", "marks", "loot", "night", "reserves", "gearSets", "regroup", "summon", "pages", "quick", "packs", "settings", "enabled", "order", "pos", "scales", "off" }) do
        if type(db[field]) ~= "table" then db[field] = {} end
    end
    if type(db.summon.queue) ~= "table" then db.summon.queue = {} end
    -- Up to 2.4 the invite keywords were separated by spaces.
    if not db.commaWords then
        local words = db.settings.inviteWords
        if type(words) == "string" and not words:find(",") then db.settings.inviteWords = words:gsub("%s+", ", ") end
        db.commaWords = true
    end
    -- Up to 2.12 there was one confirmation setting per loot window.
    local set = db.settings
    if set.lootConfirmLoot ~= nil then
        set.lootConfirm = (set.lootConfirmLoot or set.lootConfirmDist) and "all" or set.lootConfirmDelete and "delete" or "never"
        set.lootConfirmLoot, set.lootConfirmDist, set.lootConfirmDelete = nil, nil, nil
    end
    -- Up to 2.17 the marks bar was locked together with the quick bar, and the loot window let a little shine through.
    if set.markBarLocked == nil then set.markBarLocked = set.barLocked end
    if set.lootBgAlpha == 0.97 then set.lootBgAlpha = 1 end
    if not next(set) then
        for k, v in pairs(ns.FIRST_START) do set[k] = v end
    end
    for k, v in pairs(ns.DEFAULTS) do
        if type(db.settings[k]) ~= type(v) then db.settings[k] = v end
    end
    for _, sp in ipairs(ns.SPELLS) do
        if db.enabled[sp.key] == nil then db.enabled[sp.key] = sp.on end
    end
    -- Keep the saved order, drop unknown keys, append new spells.
    local order, seen = {}, {}
    for _, key in ipairs(db.order) do
        if ns.byKey[key] and not seen[key] then order[#order + 1], seen[key] = key, true end
    end
    for _, sp in ipairs(ns.SPELLS) do
        if not seen[sp.key] then order[#order + 1] = sp.key end
    end
    db.order = order
    db.barButtons = nil -- up to 2.13 the quick bar had the pages of the window
    ns.db, ns.set = db, db.settings
    -- Up to 2.12 every window had its own look. The cooldowns become the shared one; windows that differ keep theirs.
    if not db.sharedLook then
        for _, name in ipairs(ns.LOOK) do set[ns.OptionKey("look", name)] = set[name] end
        for _, prefix in ipairs({ "mana", "buff" }) do
            for _, name in ipairs(ns.LOOK) do
                local key = ns.OptionKey(prefix, name)
                if ns.DEFAULTS[key] ~= nil and set[key] ~= set[name] then set[prefix .. "OwnLook"] = true end
            end
        end
        db.sharedLook = true
    end
    ns.SyncLook()
    ns.CleanGear()

    -- Version 1 stored { [guid] = { [spellId] = { at = epoch } } }.
    if type(db.casts) == "table" then
        for guid, spells in pairs(db.casts) do
            for id, entry in pairs(spells) do
                local sp = ns.byId[id]
                if sp and type(entry) == "table" and entry.at then
                    db.cds[guid] = db.cds[guid] or {}
                    db.cds[guid][sp.key] = { s = entry.at, d = sp.cd }
                end
            end
        end
        db.casts, db.pullSnapshots, db.shown = nil, nil, nil
    end

    local now = ns.Now()
    for guid, spells in pairs(db.cds) do
        for key, cd in pairs(spells) do
            if not ns.byKey[key] or cd.s + cd.d <= now or cd.s > now + 60 then spells[key] = nil end
        end
        if not next(spells) then db.cds[guid] = nil end
    end
    for guid, oil in pairs(db.oils) do
        if now - oil.t > ns.OIL_SECONDS then db.oils[guid] = nil end
    end
    for guid, k in pairs(db.known) do
        for key, info in pairs(k.spells or {}) do
            if now - info.t > KNOWN_TTL then k.spells[key] = nil end
        end
        if not k.spells or not next(k.spells) then db.known[guid] = nil end
    end
end

---------------------------------------------------------------- roster

local function addMember(unit)
    if not UnitExists(unit) then return end
    local guid = UnitGUID(unit)
    local _, class = UnitClass(unit)
    if not guid or not class or ns.byGuid[guid] then return end
    local m = {
        unit = unit, guid = guid, class = class,
        name = ns.ShortName(UnitName(unit)) or unit,
        level = UnitLevel(unit), faction = UnitFactionGroup(unit),
        online = UnitIsConnected(unit) and true or false,
        dead = UnitIsDeadOrGhost(unit) and true or false,
        isPlayer = UnitIsUnit(unit, "player") and true or false,
    }
    ns.roster[#ns.roster + 1], ns.byGuid[guid] = m, m
end

function ns.UpdateRoster()
    wipe(ns.roster)
    wipe(ns.byGuid)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do addMember("raid" .. i) end
    else
        addMember("player")
        if IsInGroup() then
            for i = 1, GetNumSubgroupMembers() do addMember("party" .. i) end
        end
    end
end

---------------------------------------------------------------- who has which spell

local function known(guid)
    local k = ns.db.known[guid]
    if not k then
        k = { spells = {}, mods = {} }
        ns.db.known[guid] = k
    end
    k.mods = k.mods or {}
    return k
end

function ns.SetKnown(guid, key, value, source)
    known(guid).spells[key] = { v = value and true or false, t = ns.Now(), src = source }
end

-- true = has it, false = does not, nil = not confirmed yet. Second value says how we know.
function ns.Has(m, sp)
    if m.class ~= sp.class then return false end
    if sp.faction and m.faction and m.faction ~= sp.faction then return false, "faction" end
    local k = ns.db.known[m.guid]
    local info = k and k.spells[sp.key]
    if info and ns.Now() - info.t <= KNOWN_TTL then return info.v, info.src end
    if sp.talent or not m.level or m.level <= 0 then return nil end
    return m.level >= sp.level, "level"
end

function ns.Duration(guid, sp)
    local k = ns.db.known[guid]
    return sp.cd - (k and k.mods and k.mods[sp.key] or 0)
end

-- Ranks of the talents that improve a buff, told to the group: "I~sender~player;fort=2,spirit=0".
local function improveText(k)
    local out = {}
    for key, rank in pairs(k and k.improve or {}) do out[#out + 1] = key .. "=" .. rank end
    table.sort(out)
    return table.concat(out, ",")
end
local function sendImprove(guid)
    local text = improveText(ns.db.known[guid])
    if text ~= "" then ns.Send("I~" .. UnitGUID("player") .. "~" .. guid .. ";" .. text) end
end
ns.OnMessage("I", function(m, rest)
    local guid, text = rest:match("^([^;]+);([%l%d=,]+)$")
    local subject = guid and ns.byGuid[guid]
    if not subject or subject.isPlayer then return end
    local k = known(guid)
    if guid ~= m.guid and k.improveOwn then return end -- the player himself knows better
    k.improve, k.improveOwn = {}, guid == m.guid or nil
    for key, rank in text:gmatch("(%l+)=(%d)") do
        local t = ns.BUFF_TALENTS[key]
        if t and t.class == subject.class then k.improve[key] = math.min(tonumber(rank), t.max) end
    end
end)

local improves = {} -- [class] = has such a talent
for _, t in pairs(ns.BUFF_TALENTS) do improves[t.class] = true end
local function improveUnknown(m)
    local k = ns.db.known[m.guid]
    return improves[m.class] and not (k and k.improve) or false
end

-- Rank of the improving talent, nil if not known. Always nil for buffs without such a talent.
function ns.BuffRank(guid, key)
    local k = ns.BUFF_TALENTS[key] and ns.db.known[guid]
    return k and k.improve and k.improve[key] or nil
end

-- Who in the group casts the strongest version: roster entry, rank. Nil when nobody's talents are known.
function ns.BestBuffer(key)
    local t, best, high = ns.BUFF_TALENTS[key], nil, nil
    for _, m in ipairs(t and ns.roster or {}) do
        local rank = m.class == t.class and m.online and ns.BuffRank(m.guid, key)
        if rank and key == "spirit" and not ns.Has(m, ns.SPIRIT_PROBE) then rank = nil end
        if rank and (not high or rank > high or rank == high and m.isPlayer) then best, high = m, rank end
    end
    return best, high
end

-- Reads the player's own talents, or those of the last inspected unit.
local function readTalents(guid, class, inspect)
    local ranks, seen, total, points = {}, {}, 0, {}
    for tab = 1, 3 do
        local before = total
        for i = 1, (GetNumTalents(tab, inspect) or 0) do
            local name, _, _, _, rank = GetTalentInfo(tab, i, inspect)
            if name then
                rank = tonumber(rank) or 0
                seen[name], ranks[name], total = true, rank, total + rank
            end
        end
        points[tab] = total - before
    end
    if total == 0 then return false end -- data not here (yet), or cleared by another addon

    local function rankOf(entry)
        local localName = entry.localName or (entry.id and GetSpellInfo(entry.id))
        if localName and seen[localName] then return ranks[localName], true end
        return ranks[entry.name] or 0, seen[entry.name]
    end
    local results = {}
    local function check(sp)
        if sp.class ~= class or not sp.talent then return true end
        local rank, present = rankOf(sp)
        results[sp.key] = rank > 0
        return present -- a missing talent name means this is another class's tree
    end
    for _, sp in ipairs(ns.SPELLS) do
        if not check(sp) then return false end
    end
    -- Divine Spirit is a Discipline talent in TBC. If this client does not list it, leave it
    -- unconfirmed instead of throwing away the other talents.
    local spirit = ns.SPIRIT_PROBE
    if spirit.class == class then
        local rank, present = rankOf(spirit)
        if present then results[spirit.key] = rank > 0 end
    end

    local k = known(guid)
    for key, value in pairs(results) do ns.SetKnown(guid, key, value, inspect and "inspect" or "self") end
    for _, sp in ipairs(ns.SPELLS) do
        if sp.mod and sp.class == class then
            local rank = rankOf(sp.mod)
            k.mods[sp.key] = sp.mod[rank] or 0
        end
    end
    k.talentsAt, k.points = ns.Now(), points
    local before = improveText(k)
    k.improve = {}
    for key, t in pairs(ns.BUFF_TALENTS) do
        local rank, present = rankOf(t)
        if t.class == class and present then k.improve[key] = rank end
    end
    if improveText(k) ~= before and ns.byGuid[guid] then sendImprove(guid) end
    return true
end

local function readSelf()
    local guid = UnitGUID("player")
    local _, class = UnitClass("player")
    if not guid or not class then return end
    readTalents(guid, class, false)
    ns.ReadGear("player", guid, known(guid).points)
    for _, sp in ipairs(ns.SPELLS) do
        if sp.class == class and not sp.talent then
            local has = false
            for _, id in ipairs(sp.create or sp.ids) do
                if IsSpellKnown(id) then has = true break end
            end
            ns.SetKnown(guid, sp.key, has, "self")
        end
    end
end

---------------------------------------------------------------- inspecting

local pendingGuid, pendingAt, lastInspectGuid
local lastInspectAt, attemptedAt = -100, {}

function ns.TalentProgress()
    local done, total = 0, 0
    for _, m in ipairs(ns.roster) do
        total = total + 1
        local k = ns.db.known[m.guid]
        if k and k.talentsAt and ns.Now() - k.talentsAt <= KNOWN_TTL then done = done + 1 end
    end
    return done, total
end

-- The client shows red errors ("too far away", "unknown unit") when an inspect is refused.
-- Hide them for the moment our own request is running; nothing else is touched.
local function muteErrors()
    local f = UIErrorsFrame
    if not f or not f:IsEventRegistered("UI_ERROR_MESSAGE") then return end
    f:UnregisterEvent("UI_ERROR_MESSAGE")
    C_Timer.After(1, function() f:RegisterEvent("UI_ERROR_MESSAGE") end)
end

-- After a refused or unanswered inspect wait 1, 2, 4 ... 16 minutes before trying that player again.
local failures, retryAt = {}, {}
local looks = {} -- [guid] = inspects in a row that did not show everything
local function inspectFailed(guid)
    failures[guid] = math.min((failures[guid] or 0) + 1, 5)
    retryAt[guid] = GetTime() + 60 * 2 ^ (failures[guid] - 1)
end

-- CrusaderLogTracker inspects everyone too, and we read its results. Only ask for players it already did.
local function leaveToLogTracker(guid)
    local db = CrusaderLogTrackerDB
    if type(db) ~= "table" or type(db.lastInspect) ~= "table" then return false end
    return time() - (db.lastInspect[guid] or 0) > INSPECT_REFRESH
end

-- Players the prep audit wants again now, whatever we already know.
local wanted = {}
function ns.Rescan()
    readSelf()
    local near, total, own = 0, 0, 0
    ns.AskGear()
    for _, m in ipairs(ns.roster) do
        if ns.OwnGear(m.guid) then own = own + 1
        elseif not m.isPlayer then
            wanted[m.guid], failures[m.guid], retryAt[m.guid] = true, nil, nil
            total = total + 1
            if m.online and UnitIsVisible(m.unit) and CheckInteractDistance(m.unit, 1) then near = near + 1 end
        end
    end
    return near, total, own
end

-- For somebody outside the group, such as a new applicant.
function ns.InspectTarget()
    if not UnitIsPlayer("target") then ns.Say("Target a player first.") return end
    if InCombatLockdown() or not CanInspect("target") or not CheckInteractDistance("target", 1) then ns.Say("Too far away to inspect, or in combat.") return end
    NotifyInspect("target")
end

-- Everybody starts with somebody else, so a group with the addon shares the work.
local function lastTry(guid)
    if not attemptedAt[guid] then attemptedAt[guid] = -math.random() end
    return attemptedAt[guid]
end

local busyTill = 0 -- the last inspect is still being read
local function inspectNext()
    local now = GetTime()
    if pendingGuid then
        if now - pendingAt < INSPECT_TIMEOUT then return end
        inspectFailed(pendingGuid)
        pendingGuid = nil
    end
    if InCombatLockdown() or now - lastInspectAt < INSPECT_QUIET or now < busyTill then return end
    if InspectFrame and InspectFrame:IsShown() then return end
    local best
    for _, m in ipairs(ns.roster) do
        local k = ns.db.known[m.guid]
        local gear = ns.db.gear[m.guid]
        local fresh = k and k.talentsAt and ns.Now() - k.talentsAt < INSPECT_REFRESH and gear and ns.Now() - gear.t < INSPECT_REFRESH
            and gear.miss and not gear.open -- some slots gave no answer yet
        local talents = improveUnknown(m) -- also with an older version of this addon, which does not tell them
        if wanted[m.guid] or talents then fresh = false end
        if not m.isPlayer and not fresh and (talents or not ns.OwnGear(m.guid)) and m.online and now >= (retryAt[m.guid] or 0)
            and (wanted[m.guid] or not leaveToLogTracker(m.guid)) and UnitIsVisible(m.unit) and CheckInteractDistance(m.unit, 1) and CanInspect(m.unit)
            and (not best or lastTry(m.guid) < lastTry(best.guid)) then
            best = m
        end
    end
    if best then
        attemptedAt[best.guid] = now
        pendingGuid, pendingAt = best.guid, now
        muteErrors()
        NotifyInspect(best.unit)
    end
end

-- Gear and talents arrive separately, and items this client has never seen come later still. So neither waits for
-- the other, and what is missing is read again twice without a new inspect.
local function readInspected(guid, try, asked)
    if guid ~= lastInspectGuid then return end
    local m = ns.byGuid[guid]
    local unit = m and m.unit or UnitGUID("target") == guid and "target"
    local _, class = UnitClass(unit or "none")
    if not class then return end
    local good = readTalents(guid, class, true)
    local dressed = ns.ReadGear(unit, guid, known(guid).points)
    if not m then ns.db.known[guid] = nil end
    ns.RefreshAudit()
    if good and dressed then
        failures[guid], retryAt[guid], wanted[guid], looks[guid] = nil, nil, nil, nil
        ns.GearInspected(guid)
    elseif try < 3 then
        busyTill = GetTime() + 1
        C_Timer.After(try == 1 and 0.4 or 0.8, function() readInspected(guid, try + 1, asked) end)
    elseif good or ns.db.gear[guid] then
        -- slots without an answer: after 10, 20, 40 ... seconds, at most 5 minutes
        looks[guid] = math.min((looks[guid] or 0) + 1, 6)
        retryAt[guid] = GetTime() + math.min(300, looks[guid] <= 3 and 10 or 10 * 2 ^ (looks[guid] - 1))
    elseif asked then inspectFailed(guid) end
end

local function onInspectReady(guid)
    guid = guid or lastInspectGuid
    if not guid or guid ~= lastInspectGuid then return end
    local asked = guid == pendingGuid
    if asked then pendingGuid = nil end
    readInspected(guid, 1, asked)
end

---------------------------------------------------------------- sync

local queue, urgent, heard = {}, {}, {}

local function channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

-- prefix: for messages of another addon, such as PallyPower. first: goes out before everything that waits, for rolls.
local function send(msg, prefix, first)
    local list = first and urgent or queue
    if channel() and #list < 200 then list[#list + 1] = { prefix or PREFIX, msg } end
end

ns.Send = send

local function flushQueue()
    local ch = channel()
    if not ch then wipe(queue) wipe(urgent) return end
    local list = urgent[1] and urgent or queue
    if list[1] and C_ChatInfo then
        local m = table.remove(list, 1)
        C_ChatInfo.SendAddonMessage(m[1], m[2], ch)
    end
end

-- Cooldown left on one of our own spells; nil if the client cannot tell.
local function ownCooldown(sp)
    if sp.item then return nil end
    for _, id in ipairs(sp.ids) do
        if IsSpellKnown(id) then
            local start, duration = GetSpellCooldown(id)
            if not start then return nil end
            if start == 0 or duration <= 2 then return 0, 0 end
            local now = GetTime()
            if start > now then start = start - 2 ^ 32 / 1000 end -- wraps after long uptimes
            return math.max(0, start + duration - now), duration
        end
    end
end

local function sendCD(guid, key, left, duration)
    send(string.format("C~%s~%s~%d~%d", guid, key, left + 0.5, duration + 0.5))
    local cd = left > 0 and ns.db.cds[guid] and ns.db.cds[guid][key]
    if cd and cd.target then send(string.format("T~%s~%s~%s", guid, key, cd.target)) end
end

local function sendOwnState()
    local me = UnitGUID("player")
    local m = ns.byGuid[me]
    if not m or not channel() then return end
    local parts = {}
    for _, sp in ipairs(ns.SPELLS) do
        if sp.class == m.class then
            local has = ns.Has(m, sp)
            if has ~= nil then parts[#parts + 1] = sp.key .. (has and "1" or "0") end
        end
    end
    sendImprove(me)
    if #parts > 0 then send("K~" .. me .. "~" .. table.concat(parts, ",")) end
    for _, sp in ipairs(ns.SPELLS) do
        if sp.class == m.class and ns.Has(m, sp) then
            local left, duration = ownCooldown(sp)
            if left then
                if left > 0 then ns.SetCD(me, sp.key, left, duration) else ns.ClearCD(me, sp.key) end
                sendCD(me, sp.key, left, duration)
            else
                left, duration = ns.Remaining(me, sp.key)
                if left > 0 then sendCD(me, sp.key, left, duration) end
            end
        end
    end
end

-- Someone joined or reloaded: send what we know, skipping what others already sent.
local function answerRequest()
    if ns.answering then return end
    ns.answering = true
    wipe(heard)
    ns.AnnounceGear()
    C_Timer.After(0.5 + math.random() * 2, sendOwnState)
    C_Timer.After(4 + math.random() * 4, function()
        ns.answering = nil
        local me = UnitGUID("player")
        for guid, spells in pairs(ns.db.cds) do
            if guid ~= me and ns.byGuid[guid] then
                for key in pairs(spells) do
                    local left, duration = ns.Remaining(guid, key)
                    if left > 0 and not heard[guid .. key] then sendCD(guid, key, left, duration) end
                end
            end
        end
    end)
end

local function requestSync()
    if not channel() then return end
    send("Q")
    sendOwnState()
    ns.AnnounceGear()
end

local function onAddonMessage(msg, sender)
    sender = ns.ShortName(sender)
    if not sender or sender == ns.ShortName(UnitName("player")) then return end
    if msg == "Q" then answerRequest() return end
    local kind, guid, rest = msg:match("^(%u)~([^~]+)~(.+)$")
    local m = guid and ns.byGuid[guid]
    if not m then return end
    local fromOwner = m.name == sender
    if fromOwner then ns.spoke[guid] = true end
    if messages[kind] then
        if fromOwner then messages[kind](m, rest) end
        return
    end
    if kind == "K" and fromOwner then
        for key, flag in rest:gmatch("(%u+)([01])") do
            local sp = ns.byKey[key]
            if sp and sp.class == m.class then ns.SetKnown(guid, key, flag == "1", "addon") end
        end
    elseif kind == "C" then
        local key, left, duration = rest:match("^(%u+)~(%d+)~(%d+)$")
        local sp = key and ns.byKey[key]
        left, duration = tonumber(left), tonumber(duration)
        if not sp or sp.class ~= m.class or left > duration or duration > sp.cd + 60 then return end
        heard[guid .. key] = true
        if left == 0 then
            if fromOwner then ns.ClearCD(guid, key) end
        elseif fromOwner or ns.Remaining(guid, key) == 0 then
            ns.SetCD(guid, key, left, duration)
        end
    elseif kind == "T" then
        local key, target = rest:match("^(%u+)~([^~|]+)$")
        local cd = key and ns.Remaining(guid, key) > 0 and ns.db.cds[guid][key]
        if cd and (fromOwner or not cd.target) then cd.target = target end
    end
end

---------------------------------------------------------------- cooldowns

function ns.SetCD(guid, key, left, duration, target)
    ns.db.cds[guid] = ns.db.cds[guid] or {}
    local old = ns.Remaining(guid, key) > 0 and ns.db.cds[guid][key] -- an old target belongs to the old cast
    ns.db.cds[guid][key] = { s = ns.Now() - (duration - left), d = duration, target = target or (old and old.target) or nil }
end

function ns.ClearCD(guid, key)
    if ns.db.cds[guid] then ns.db.cds[guid][key] = nil end
end

function ns.Remaining(guid, key)
    local cd = ns.db.cds[guid] and ns.db.cds[guid][key]
    if not cd then return 0, 0 end
    return math.max(0, cd.s + cd.d - ns.Now()), cd.d, cd.target
end

local function onCast(guid, sp, target)
    local m = ns.byGuid[guid]
    if not m or m.class ~= sp.class then return end
    local on = ns.FeatureOn("cooldowns")
    if not on and sp.key ~= "MD" then return end -- who pulled needs Misdirection
    local left, duration = ns.Remaining(guid, sp.key)
    if left > 0 and duration - left < 10 then -- same cast seen through a second event
        local cd = ns.db.cds[guid][sp.key]
        cd.target = cd.target or target
        return
    end
    ns.SetKnown(guid, sp.key, true, "cast")
    duration = ns.Duration(guid, sp)
    ns.db.cds[guid] = ns.db.cds[guid] or {}
    ns.db.cds[guid][sp.key] = nil
    ns.SetCD(guid, sp.key, duration, duration, target)

    if not on then return end
    local log = ns.db.log
    log[#log + 1] = { t = ns.Now(), who = m.name, class = m.class, key = sp.key, target = target }
    while #log > MAX_LOG do table.remove(log, 1) end

    local text = string.format("%s used %s%s", m.name, sp.label, target and target ~= m.name and (" on " .. target) or "")
    if ns.set.announceCasts == "self" then
        ns.Say(text)
    elseif ns.set.announceCasts == "group" and channel() then
        SendChatMessage(text, channel())
    end
    if m.isPlayer then
        sendCD(guid, sp.key, duration, duration)
        C_Timer.After(1.5, function() -- then the exact value from the client
            local exact, total = ownCooldown(sp)
            if exact and exact > 0 then
                ns.SetCD(guid, sp.key, exact, total)
                sendCD(guid, sp.key, exact, total)
            end
        end)
    end
end

-- Other players' weapons cannot be read, so remember who was seen applying an oil or stone.
local function trackOil(event, srcGuid, dstGuid, spellId, enchant)
    if event == "SPELL_CAST_SUCCESS" and srcGuid and ns.OILS[spellId] then
        ns.db.oils[srcGuid] = { t = ns.Now(), id = spellId }
    elseif event == "ENCHANT_APPLIED" and dstGuid and ns.byGuid[dstGuid] and type(enchant) == "string"
        and (enchant:find("Oil") or enchant:find("Sharp") or enchant:find("Weight")) then
        ns.db.oils[dstGuid] = { t = ns.Now(), id = ns.db.oils[dstGuid] and ns.db.oils[dstGuid].id }
    elseif event == "ENCHANT_REMOVED" and dstGuid then
        ns.db.oils[dstGuid] = nil
    end
end

local function onCombatLog()
    local _, event, _, srcGuid, srcName, srcFlags, _, dstGuid, dstName, dstFlags, _, spellId, spellName = CombatLogGetCurrentEventInfo()
    trackOil(event, srcGuid, dstGuid, spellId, spellId)
    if event == "UNIT_DIED" then ns.BossDied(dstName) end
    if ns.FeatureOn("cc") then ns.TrackBreaks(event, srcGuid, srcName, dstGuid, dstName, spellId, spellName) end
    for _, fn in ipairs(combatHooks) do fn(event, srcGuid, srcName, srcFlags, dstGuid, dstName, dstFlags, spellId, spellName) end
    if event ~= "SPELL_CAST_SUCCESS" and event ~= "SPELL_RESURRECT" then return end
    local sp = ns.byId[spellId] or ns.byName[spellName]
    if not sp or (event == "SPELL_RESURRECT" and sp.key ~= "REB") then return end
    if not ns.byGuid[srcGuid] then ns.UpdateRoster() end
    onCast(srcGuid, sp, ns.ShortName(dstName))
end

---------------------------------------------------------------- boss pull snapshots

local function bossEngaged()
    for _, m in ipairs(ns.roster) do
        local t = m.unit == "player" and "target" or m.unit .. "target"
        if UnitExists(t) and UnitCanAttack("player", t) and UnitAffectingCombat(t)
            and (UnitLevel(t) == -1 or UnitClassification(t) == "worldboss") then
            return UnitName(t)
        end
    end
end

-- Some bosses only join later (Kael'thas after his advisors), so keep looking until one is found.
local lookForBoss = false
local active, lastBoss, quiet -- running fight, boss engaged most recently, seconds without combat
local died = {}
local function snapshotPull(name)
    if not IsInRaid() then return end
    ns.UpdateRoster()
    local boss = name or bossEngaged()
    if not boss then return end
    lookForBoss = false
    if active then -- the game's own name is better than whichever boss was targeted first
        active.boss = name or active.boss
        return
    end
    local snaps = ns.db.snapshots
    local last = snaps[#snaps]
    if last and last.boss == boss and ns.Now() - last.t < 60 then return end
    active, lastBoss, quiet = { t = ns.Now(), boss = boss, lines = ns.ReadinessReport() }, boss, 0
    wipe(died)
    snaps[#snaps + 1] = active
    while #snaps > MAX_SNAPSHOTS do table.remove(snaps, 1) end
    ns.RememberUnknownBuffs()
    for _, fn in ipairs(pullHooks) do fn(active) end
end

local function finishPull(result)
    if not active then return end
    active.result, active.length = result, ns.Now() - active.t - (quiet or 0)
    local done = active
    active = nil
    for _, fn in ipairs(pullEndHooks) do fn(done) end
end

-- Without boss events from the server: the fight is over once nobody has been in combat for 5 seconds.
-- It was a kill if the boss engaged last has died, so a dead advisor or guard is not enough.
local function watchPull()
    if not active then return end
    local engaged = bossEngaged()
    if engaged then lastBoss, died[engaged] = engaged, nil end
    local dead = 0
    for _, m in ipairs(ns.roster) do
        if UnitAffectingCombat(m.unit) then quiet = 0 return end
        if m.dead then dead = dead + 1 end
    end
    quiet = quiet + 1
    if quiet >= 5 then finishPull(died[lastBoss] and dead < #ns.roster and "kill" or "wipe") end
end
ns.Every(watchPull)

---------------------------------------------------------------- events

local frame = CreateFrame("Frame")
local wasGrouped, acc, slow = false, 0, 0

local function checkAutoCombatLog()
    if not ns.set.autoCombatLog or not LoggingCombat then return end
    local inInstance, instanceType = IsInInstance()
    if inInstance and (instanceType == "raid" or instanceType == "party") then
        if not LoggingCombat() then
            LoggingCombat(true)
            ns.Say("Combat logging started automatically.")
        end
    end
end

function ns.BossDied(name)
    if active and name then died[name] = true end
end

local handlers = {
    PLAYER_ENTERING_WORLD = function()
        ns.UpdateRoster()
        readSelf()
        checkAutoCombatLog()
        ns.AuditContent() -- remembers the raid
        wasGrouped = channel() ~= nil
        C_Timer.After(3, requestSync)
    end,
    ZONE_CHANGED_NEW_AREA = checkAutoCombatLog,
    GROUP_ROSTER_UPDATE = function()
        ns.UpdateRoster()
        local grouped = channel() ~= nil
        if grouped and not wasGrouped then C_Timer.After(2, requestSync) end
        wasGrouped = grouped
    end,
    SPELLS_CHANGED = readSelf,
    CHARACTER_POINTS_CHANGED = readSelf,
    COMBAT_LOG_EVENT_UNFILTERED = onCombatLog,
    INSPECT_READY = onInspectReady,
    CHAT_MSG_ADDON = function(prefix, msg, _, sender)
        if prefix == PREFIX then onAddonMessage(msg, sender) end
    end,
    PLAYER_REGEN_DISABLED = function() lookForBoss = true end,
    PLAYER_REGEN_ENABLED = function() lookForBoss = false end,
    ENCOUNTER_START = function(_, name) snapshotPull(name) end,
    ENCOUNTER_END = function(_, _, _, _, success) quiet = 0 finishPull(success == 1 and "kill" or "wipe") end,
    UI_ERROR_MESSAGE = function()
        if pendingGuid and GetTime() - pendingAt < 1 then
            inspectFailed(pendingGuid)
            pendingGuid = nil
        end
    end,
    READY_CHECK = function()
        if ns.set.readyCheck and ns.FeatureOn("check") then ns.ShowReadiness(true) end
    end,
}

local function onUpdate(_, elapsed)
    acc = acc + elapsed
    if acc < 0.25 then return end
    slow, acc = slow + acc, 0
    flushQueue()
    ns.UpdateRoster()
    ns.RefreshTracker()
    ns.RefreshMana()
    if slow >= 1 then
        slow = 0
        inspectNext()
        ns.RefreshReadiness()
        if lookForBoss then snapshotPull() end
        for _, job in ipairs(jobs) do job() end
    end
end

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
    if event ~= "ADDON_LOADED" then
        if handlers[event] then handlers[event](...) end
        for _, fn in ipairs(extra[event] or {}) do fn(...) end
        return
    end
    if ... ~= ADDON then return end
    frame:UnregisterEvent("ADDON_LOADED")
    initSpells()
    initDB()
    if C_ChatInfo then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    -- Any addon's inspect is useful to us; remember whose data arrives next.
    hooksecurefunc("NotifyInspect", function(unit)
        lastInspectGuid, lastInspectAt = UnitGUID(unit), GetTime()
    end)
    ns.CreateTracker()
    ns.CreateMana()
    ns.CreateMinimapButton()
    ns.CreateBar()
    ns.CreateMarkBar()
    for name in pairs(handlers) do pcall(frame.RegisterEvent, frame, name) end
    for name in pairs(extra) do pcall(frame.RegisterEvent, frame, name) end
    frame:SetScript("OnUpdate", onUpdate)
    ns.Say("loaded. |cffffff00/crt|r options, |cffffff00/crt help|r for all commands.")
end)

---------------------------------------------------------------- commands

for name, fn in pairs({
    show = function() ns.TogglePanel("tracker") end,
    lock = function()
        ns.set.locked = not ns.set.locked
        ns.Say(ns.set.locked and "Cooldowns locked." or "Cooldowns unlocked.")
    end,
    test = function()
        ns.testMode = not ns.testMode
        ns.Say(ns.testMode and "Test mode on: showing made-up players." or "Test mode off.")
    end,
    check = function(arg)
        if arg == "raid" then ns.PostReadiness() else ns.ShowReadiness() end
    end,
    buffs = function()
        ns.TogglePanel("buffs")
    end,
    cc = function() ns.ShowBreaks() end,
    unknown = function()
        local n = 0
        for id, b in pairs(ns.db.unknownBuffs) do
            n = n + 1
            ns.Say(string.format("%d %s: %d min, seen %d times, last on %s", id, b.name, b.minutes, b.count, b.who))
        end
        if n == 0 then ns.Say("No unrecognised food, flask or elixir buffs so far.") end
    end,
    audit = function(arg)
        if arg == "target" then ns.AuditTarget() elseif arg == "read" then ns.AuditProbe() elseif arg == "list" then ns.AuditSummary() elseif arg and arg ~= "" then ns.AuditByName(arg) else ns.ShowAudit() end
    end,
    invite = function() ns.InviteGuild() end,
    import = function() ns.ShowImport() end,
    words = function(arg) ns.SetInviteWords(arg) end,
    sync = function()
        requestSync()
        ns.Say("Asked the group for cooldowns.")
    end,
    log = function()
        local log = ns.db.log
        if #log == 0 then ns.Say("No tracked casts yet.") end
        for i = math.max(1, #log - 14), #log do
            local e = log[i]
            ns.Say(string.format("%s %s: %s%s", date("%H:%M:%S", e.t), e.who, ns.byKey[e.key] and ns.byKey[e.key].label or e.key,
                e.target and (" > " .. e.target) or ""))
        end
    end,
    history = function()
        local snaps = ns.db.snapshots
        if #snaps == 0 then ns.Say("No boss pulls saved yet.") end
        for i = math.max(1, #snaps - 4), #snaps do
            local s = snaps[i]
            ns.Say(date("%m/%d %H:%M ", s.t) .. s.boss .. (s.result and string.format(" - %s after %s", s.result, ns.FormatTime(s.length)) or ""))
            if s.puller then ns.Say("  " .. s.puller) end
            for _, line in ipairs(snaps[i].lines) do ns.Say("  " .. line) end
        end
    end,
    clear = function()
        wipe(ns.db.cds) wipe(ns.db.log) wipe(ns.db.snapshots) wipe(ns.db.known)
        readSelf()
        ns.Say("Cleared cooldowns, confirmed spells and history. Settings kept.")
    end,
    reset = function()
        ns.db.settings, ns.db.enabled, ns.db.order, ns.db.pos, ns.db.scales, ns.db.off = nil, nil, nil, nil, nil, nil
        ReloadUI()
    end,
    help = function()
        ns.Say("/crt - options | show | lock | test | check [raid] | audit [target, list, read, name] | buffs | mana [post, edit] | cc | unknown | invite | import | words | log | history | sync | version | clear | reset")
        ns.Say("Raid leading: /crt assign | bless [test, post] | marks [packs, post, remark, clear, take, slave, bar] | loot | pulled [raid] | disband | reinvite | arrange | summon")
        ns.Say("Loot: /crt roll [item] | rolls [reset, resume]. As master looter, click an item in the loot window.")
        ns.Say("Window: /crt menu | bar [text, short, icon, lock] | bars [all]")
    end,
}) do commands[name] = fn end

SLASH_CRUSADERRAIDTOOLS1 = "/crt"
SlashCmdList["CRUSADERRAIDTOOLS"] = function(msg)
    local cmd, typed = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" or cmd == "config" or cmd == "options" then
        ns.ToggleOptions()
    else
        (commands[cmd] or commands.help)(typed:lower(), typed)
    end
    ns.RefreshTracker()
end
