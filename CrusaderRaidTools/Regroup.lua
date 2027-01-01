-- Disband a party or raid and rebuild it: same players, subgroups, assistants and master loot.
local _, ns = ...
ns.Feature("regroup")

local CONFIRM = 10
local DISBAND_WAIT = 6                          -- seconds to wait for the group to empty after kicking
local REBUILD = 600                             -- also how long a saved group is safe from a much smaller one
local MOVE_TRIES, MOVE_WAIT, LOOT_TRIES = 3, 3, 4

-- ns.db.regroup = { t, isRaid, players = { { name, group, assist, + placed, moves, assisted while rebuilding } },
--   loot, threshold, mine, till = end of the running rebuild, lootTries, lootDone }
local confirmUntil = 0
local disbandUntil      -- while waiting for kicks to clear the group
local moving            -- { p, t } until the client shows the move

local function inCombat() return InCombatLockdown() or UnitAffectingCombat("player") end
local function grouped() return IsInRaid() or IsInGroup() end

local function age(sec)
    if sec < 3600 then return math.floor(sec / 60) .. " min" end
    if sec < 48 * 3600 then return math.floor(sec / 3600) .. " h" end
    return math.floor(sec / 86400) .. " days"
end

---------------------------------------------------------------- disband

local function uninvite(name)
    local fn = C_PartyInfo and C_PartyInfo.UninviteUnit or UninviteUnit
    if fn then fn(name) end
end

local function kickName(unit)
    local name, realm = UnitName(unit)
    if not name or name == UNKNOWNOBJECT then return end
    return realm and realm ~= "" and (name .. "-" .. realm) or name
end

local function readGroup()
    local isRaid = IsInRaid() and true or false
    local saved = { t = ns.Now(), isRaid = isRaid, players = {} }
    if isRaid then
        for i = 1, GetNumGroupMembers() do
            local name, rank, group = GetRaidRosterInfo(i)
            name = ns.ShortName(name)
            if not name or name == UNKNOWNOBJECT then return end -- still loading
            saved.players[#saved.players + 1] = { name = name, group = group, assist = rank == 1 }
        end
    else
        local units = { "player" }
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
        for _, unit in ipairs(units) do
            local name = ns.ShortName(UnitName(unit))
            if not name or name == UNKNOWNOBJECT then return end -- still loading
            saved.players[#saved.players + 1] = { name = name, group = 1, assist = false }
        end
    end
    local method, party, index = GetLootMethod()
    saved.loot, saved.threshold = method, GetLootThreshold()
    saved.mine = method == "master" and (party == 0 or (index and UnitIsUnit("raid" .. index, "player"))) and true or false
    return saved
end

-- Must run directly inside the button click or slash command (UninviteUnit requires a hardware event).
local function kickOthers()
    local targets = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local name = GetRaidRosterInfo(i)
            if name and name ~= UNKNOWNOBJECT and not UnitIsUnit("raid" .. i, "player") then
                targets[#targets + 1] = name
            end
        end
    elseif IsInGroup() then
        for i = 1, GetNumSubgroupMembers() do
            local name = kickName("party" .. i)
            if name then targets[#targets + 1] = name end
        end
    end
    for _, name in ipairs(targets) do uninvite(name) end
    return #targets
end

function ns.Disband()
    if not grouped() or not UnitIsGroupLeader("player") then ns.Say("Only the group leader can disband.") return end
    if inCombat() then ns.Say("Not in combat.") return end
    if disbandUntil then
        disbandUntil = GetTime() + DISBAND_WAIT
        kickOthers()
        return
    end
    local saved = readGroup()
    if not saved then ns.Say("The group list is still loading, try again in a moment.") return end
    local others = #saved.players - 1
    if others <= 0 then ns.Say("There is nobody else in the group.") return end
    local kind = saved.isRaid and "raid" or "party"
    if GetTime() > confirmUntil then
        confirmUntil = GetTime() + CONFIRM
        ns.Say(string.format("This saves the %s and removes %d other %s. Do it again within %d seconds to confirm.", kind, others, others == 1 and "player" or "players", CONFIRM))
        return
    end
    confirmUntil = 0
    local old = ns.db.regroup
    local recent = old.players and (old.till or ns.Now() - old.t < REBUILD)
    if recent and #saved.players < #old.players * 0.8 then
        old.till = nil
        ns.Say(string.format("Keeping the group of %d saved %s ago, this one is much smaller.", #old.players, age(ns.Now() - old.t)))
    else
        ns.db.regroup = saved
        ns.Say(string.format("Saved %d players. Disbanding.", #saved.players))
    end
    ns.ClearInvites()
    disbandUntil = GetTime() + DISBAND_WAIT
    kickOthers()
end

function ns.Disbanding() return disbandUntil ~= nil end
ns.OnFeature("regroup", function(on) if not on then disbandUntil, ns.db.regroup.till = nil, nil end end)

local function disbandStep()
    if not grouped() or GetNumGroupMembers() <= 1 then
        disbandUntil = nil
        ns.Say("Everyone is out. Press Reinvite or type /crt reinvite to bring them back.")
        return
    end
    if GetTime() > disbandUntil then
        disbandUntil = nil
        local left = {}
        for _, m in ipairs(ns.roster) do
            if not m.isPlayer then left[#left + 1] = m.name end
        end
        if #left > 0 then
            ns.Say("Could not remove: " .. table.concat(left, ", ") .. ". Press Disband again to retry.")
        end
    end
end

---------------------------------------------------------------- rebuild

function ns.Reinvite()
    local saved = ns.db.regroup
    if disbandUntil then ns.Say("Still disbanding, wait a moment.") return end
    if not saved.players then ns.Say("No saved group. Disband saves one.") return end
    if grouped() and not UnitIsGroupLeader("player") then ns.Say("Only the group leader can rebuild the group.") return end
    if not saved.till then
        for _, p in ipairs(saved.players) do p.placed, p.moves, p.assisted = nil, nil, nil end
        saved.lootTries, saved.lootDone = nil, nil
    end
    saved.till = ns.Now() + REBUILD
    local names = {}
    for _, p in ipairs(saved.players) do
        if not ns.InGroup(p.name) then names[#names + 1] = p.name end
    end
    ns.QueueInvites(names)
    local label = saved.isRaid == false and "Party" or "Group"
    ns.Say(string.format("%s saved %s ago: inviting %d of %d players.", label, age(ns.Now() - saved.t), #names, #saved.players))
end

-- One attempt per second. Setting the method can reset the threshold, so that comes second.
local function restoreLoot(raid)
    if not raid.mine or raid.lootDone or (raid.lootTries or 0) >= LOOT_TRIES then return true end
    if GetLootMethod() ~= "master" then
        SetLootMethod("master", (UnitName("player")))
    elseif GetLootThreshold() ~= raid.threshold then
        SetLootThreshold(raid.threshold)
    else
        raid.lootDone = true
        return true
    end
    raid.lootTries = (raid.lootTries or 0) + 1
end

-- Every player gets a few moves at most and is left alone once he was in the right group. True when nothing is left to do.
local function restoreGroups(raid)
    local saved, here, size = {}, {}, {}
    for _, p in ipairs(raid.players) do saved[p.name] = p end
    for i = 1, GetNumGroupMembers() do
        local name, rank, group = GetRaidRosterInfo(i)
        name = ns.ShortName(name)
        if not name then return end
        local p = saved[name]
        here[i], size[group] = { p = p, group = group }, (size[group] or 0) + 1
        if p and p.group == group then p.placed = true end
        if p and p.assist and not p.assisted then
            p.assisted = true
            if rank == 0 then PromoteToAssistant("raid" .. i) end
        end
    end
    -- Moving again before the last move shows up would undo it.
    if moving and not moving.p.placed and GetTime() - moving.t < MOVE_WAIT then return end
    moving = nil
    for i, h in ipairs(here) do
        local p = h.p
        if p and not p.placed and (p.moves or 0) < MOVE_TRIES then
            local swap
            if (size[p.group] or 0) >= 5 then
                for j, o in ipairs(here) do -- best somebody who belongs where this player is now
                    if o.group == p.group and not (o.p and o.p.group == p.group) and (not swap or o.p and o.p.group == h.group) then swap = j end
                end
            end
            p.moves, moving = (p.moves or 0) + 1, { p = p, t = GetTime() }
            if swap then SwapRaidSubgroup(i, swap) elseif (size[p.group] or 0) < 5 then SetRaidSubgroup(i, p.group) end
            return
        end
    end
    return true
end

local function rebuildStep(raid)
    local missing = {}
    for _, p in ipairs(raid.players) do
        if not ns.InGroup(p.name) then missing[#missing + 1] = p.name end
    end
    if ns.Now() > raid.till then
        local late = ns.Now() - raid.till > 60 -- it ran out while you were offline
        raid.till, moving = nil, nil
        if late then return end
        ns.Say(#missing == 0 and "Rebuilding stopped, time is up." or "Time is up. Missing: " .. table.concat(missing, ", ") .. ". Reinvite asks them again.")
        return
    end
    if inCombat() or not UnitIsGroupLeader("player") or (#missing > 0 and not IsInRaid()) then return end
    local looted = restoreLoot(raid)
    local placed = not IsInRaid() or restoreGroups(raid)
    if #missing > 0 or not looted or not placed then return end
    raid.till, moving = nil, nil
    local wrong = {}
    for _, p in ipairs(raid.players) do
        if IsInRaid() and not p.placed then wrong[#wrong + 1] = p.name end
    end
    ns.Say("Everybody is back." .. (#wrong > 0 and " Could not move: " .. table.concat(wrong, ", ") or ""))
end

ns.Every(function()
    if disbandUntil then disbandStep() elseif ns.db.regroup.till then rebuildStep(ns.db.regroup) end
end)

ns.Command("disband", function() ns.Disband() end)
ns.Command("reinvite", function() ns.Reinvite() end)
