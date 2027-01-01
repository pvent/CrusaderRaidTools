-- Who pulled: the first contact between the group and each mob, taken from the combat log.
local _, ns = ...
ns.Feature("pull")

local WAIT, TRIES = 1.5, 4      -- the pull event can come before the first hit
local FORGET = 5                -- seconds without combat until a fight is over
local MISDIRECTION = 30         -- seconds Misdirection lasts
local GROUP, MOB, HOSTILE, PLAYER_CONTROLLED = 0x7, 0x60, 0x40, 0x100 -- combat log flags; MOB is hostile or neutral

local HARMLESS = {}
for _, id in ipairs({ 1130, 14323, 14324, 14325, 453, 8192, 10953, 25596, 2096, 10909, 1725 }) do HARMLESS[id] = true end -- Hunter's Mark, Mind Soothe, Mind Vision, Distract

local contacts, order = {}, {}  -- by mob guid, and oldest first
local quiet, last = 0, nil      -- seconds without combat, text of the last pull

local function isMob(guid, flags)
    return guid and flags and (guid:find("^Creature") or guid:find("^Vehicle"))
        and bit.band(flags, MOB) ~= 0 and bit.band(flags, GROUP + PLAYER_CONTROLLED) == 0
end

local function isGroup(guid, flags)
    return guid and (ns.byGuid[guid] or flags and bit.band(flags, GROUP) ~= 0)
end

-- Does this line start a fight? Damage over time from a mob can outlive the fight, and thorns only answer a hit.
local function isAttack(event, mobFlags, fromMob)
    if event == "DAMAGE_SHIELD" or event == "DAMAGE_SHIELD_MISSED" or (fromMob and event:find("^SPELL_PERIODIC")) then return false end
    if event:find("_DAMAGE$") or event:find("_MISSED$") then return true end
    if event == "SPELL_CAST_SUCCESS" then return bit.band(mobFlags, HOSTILE) ~= 0 end
    return event == "SPELL_AURA_APPLIED" and select(15, CombatLogGetCurrentEventInfo()) == "DEBUFF"
end

local function describe(c)
    if not c.spell then return string.format("%s attacked %s first, probably walked too close.", c.mob, c.who) end
    return string.format("%s was pulled by %s (%s)%s.", c.mob, c.who, c.spell, c.md and ", Misdirection on " .. c.md or "")
end

ns.OnCombatLog(function(event, srcGuid, srcName, srcFlags, dstGuid, dstName, dstFlags, spellId, spellName)
    if contacts[srcGuid or 0] or contacts[dstGuid or 0] then return end
    local c
    if isMob(dstGuid, dstFlags) and isGroup(srcGuid, srcFlags) then
        local swing = event:find("^SWING")
        if not isAttack(event, dstFlags) or (not swing and HARMLESS[spellId]) then return end
        c = { guid = dstGuid, mob = dstName or "?", who = ns.OwnerName(srcGuid, srcName), spell = swing and "melee" or spellName or "?" }
        local m = ns.byGuid[srcGuid]
        if m and m.class == "HUNTER" then
            local left, duration, target = ns.Remaining(srcGuid, "MD")
            if left > 0 and duration - left <= MISDIRECTION then c.md = target end
        end
    elseif isMob(srcGuid, srcFlags) and isGroup(dstGuid, dstFlags) and isAttack(event, srcFlags, true) then
        c = { guid = srcGuid, mob = srcName or "?", who = ns.OwnerName(dstGuid, dstName) }
    else
        return
    end
    if #order == 0 then last = describe(c) end
    contacts[c.guid], order[#order + 1], quiet = c, c, 0
end)

ns.Every(function()
    if #order == 0 then return end
    for _, m in ipairs(ns.roster) do
        if UnitAffectingCombat(m.unit) and UnitIsVisible(m.unit) then quiet = 0 return end
    end
    quiet = quiet + 1
    if quiet >= FORGET then wipe(contacts) wipe(order) end
end)

-- Council fights are not named after a mob, and Kael'thas joins late: then the first contact of the fight counts.
local function report(snapshot, try)
    local c = order[1]
    for _, o in ipairs(order) do
        if o.mob == snapshot.boss then c = o break end
    end
    if not c then
        if try < TRIES then C_Timer.After(WAIT, function() report(snapshot, try + 1) end) end
        return
    end
    last = (c.mob ~= snapshot.boss and snapshot.boss .. ": " or "") .. describe(c)
    snapshot.puller = last
    if ns.set.pullAnnounce == "group" then ns.Chat({ last }, "GROUP") elseif ns.set.pullAnnounce == "self" then ns.Say(last) end
end

ns.OnPull(function(snapshot)
    C_Timer.After(WAIT, function() report(snapshot, 1) end)
end)

function ns.SayPull(arg)
    local saved = ns.db.snapshots[#ns.db.snapshots]
    local text = last or saved and saved.puller -- after a /reload
    if not text then ns.Say("No pull seen yet.") return end
    if arg == "raid" then ns.Chat({ text }, "GROUP") else ns.Say(text) end
end
ns.Command("pulled", ns.SayPull)
