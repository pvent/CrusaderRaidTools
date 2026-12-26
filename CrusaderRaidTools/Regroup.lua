-- Disband the raid and rebuild it: same players, subgroups, assistants and master loot.
local _, ns = ...

local CONFIRM = 10
local KICKS, KICK_TRIES, KICK_WAIT = 3, 3, 3    -- removals per second, tries per player, seconds between them
local REBUILD = 600                             -- also how long a saved raid is safe from a much smaller one
local MOVE_TRIES, MOVE_WAIT, LOOT_TRIES = 3, 3, 4

-- ns.db.regroup = { t, players = { { name, group, assist, + placed, moves, assisted while rebuilding } },
--   loot, threshold, mine, till = end of the running rebuild, lootTries, lootDone }
local confirmUntil = 0
local kicks             -- while disbanding: [name] = { n, t }
local moving            -- { p, t } until the client shows the move

local function inCombat() return InCombatLockdown() or UnitAffectingCombat("player") end

local function age(sec)
    if sec < 3600 then return math.floor(sec / 60) .. " min" end
    if sec < 48 * 3600 then return math.floor(sec / 3600) .. " h" end
    return math.floor(sec / 86400) .. " days"
end

---------------------------------------------------------------- disband

local function readRaid()
    local raid = { t = ns.Now(), players = {} }
    for i = 1, GetNumGroupMembers() do
        local name, rank, group = GetRaidRosterInfo(i)
        name = ns.ShortName(name)
        if not name or name == UNKNOWNOBJECT then return end -- still loading
        raid.players[i] = { name = name, group = group, assist = rank == 1 }
    end
    local method, party, index = GetLootMethod()
    raid.loot, raid.threshold = method, GetLootThreshold()
    raid.mine = method == "master" and (party == 0 or (index and UnitIsUnit("raid" .. index, "player"))) and true or false
    return raid
end

function ns.Disband()
    if kicks then ns.Say("Already disbanding.") return end
    if not IsInRaid() or not UnitIsGroupLeader("player") then ns.Say("Only the raid leader can disband.") return end
    if inCombat() then ns.Say("Not in combat.") return end
    local raid = readRaid()
    if not raid then ns.Say("The raid list is still loading, try again in a moment.") return end
    if GetTime() > confirmUntil then
        confirmUntil = GetTime() + CONFIRM
        ns.Say(string.format("This saves the raid and removes all %d other players. Do it again within %d seconds to confirm.", #raid.players - 1, CONFIRM))
        return
    end
    confirmUntil = 0
    local old = ns.db.regroup
    local recent = old.players and (old.till or ns.Now() - old.t < REBUILD)
    if recent and #raid.players < #old.players * 0.8 then
        old.till = nil
        ns.Say(string.format("Keeping the raid of %d saved %s ago, this one is much smaller.", #old.players, age(ns.Now() - old.t)))
    else
        ns.db.regroup = raid
        ns.Say(string.format("Saved %d players. Disbanding.", #raid.players))
    end
    ns.ClearInvites()
    kicks = {}
end

function ns.Disbanding() return kicks ~= nil end

local function disbandStep()
    local left, sent, waiting = {}, 0, false
    if inCombat() then kicks = nil ns.Say("Combat started, disbanding stopped. The raid is saved.") return end
    for _, m in ipairs(ns.roster) do
        if not m.isPlayer then left[#left + 1] = m.name end
    end
    if #left == 0 then
        kicks = nil
        ns.Say("Everyone is out. Press Reinvite or type /crt reinvite to bring them back.")
        return
    end
    if not UnitIsGroupLeader("player") then kicks = nil ns.Say("You are no longer the leader, disbanding stopped.") return end
    local fn = C_PartyInfo and C_PartyInfo.UninviteUnit or UninviteUnit
    for _, name in ipairs(left) do
        local k = kicks[name] or { n = 0, t = -100 }
        kicks[name] = k
        if GetTime() - k.t < KICK_WAIT then
            waiting = true
        elseif k.n < KICK_TRIES then
            waiting = true
            if sent < KICKS then
                k.n, k.t, sent = k.n + 1, GetTime(), sent + 1
                fn(name)
            end
        end
    end
    if not waiting then
        kicks = nil
        ns.Say("Could not remove: " .. table.concat(left, ", "))
    end
end

---------------------------------------------------------------- rebuild

function ns.Reinvite()
    local raid = ns.db.regroup
    if kicks then ns.Say("Still disbanding, wait a moment.") return end
    if not raid.players then ns.Say("No saved raid. Disband saves one.") return end
    if (IsInRaid() or IsInGroup()) and not UnitIsGroupLeader("player") then ns.Say("Only the leader can rebuild the raid.") return end
    if not raid.till then
        for _, p in ipairs(raid.players) do p.placed, p.moves, p.assisted = nil, nil, nil end
        raid.lootTries, raid.lootDone = nil, nil
    end
    raid.till = ns.Now() + REBUILD
    local names = {}
    for _, p in ipairs(raid.players) do
        if not ns.InGroup(p.name) then names[#names + 1] = p.name end
    end
    ns.QueueInvites(names)
    ns.Say(string.format("Raid saved %s ago: inviting %d of %d players.", age(ns.Now() - raid.t), #names, #raid.players))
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
    if kicks then disbandStep() elseif ns.db.regroup.till then rebuildStep(ns.db.regroup) end
end)

ns.Command("disband", function() ns.Disband() end)
ns.Command("reinvite", function() ns.Reinvite() end)
