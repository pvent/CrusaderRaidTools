-- Rolling for an item and giving it to somebody. No windows here, see LootWindow.lua.
--
-- One item at a time. Whoever starts the roll is the host; everybody else with the addon follows along with the same
-- session, so raiders get a roll window and the leaders can vote. Only the game's master looter can hand out loot.
local _, ns = ...
ns.Feature("rolls")

local LATE, CONFIRM_WAIT = 60, 4    -- seconds a late roll is still shown, and to wait for the game to give an item
local TIE_PAUSE = 1.5
local KEEP = 15 * 60                -- seconds a finished roll with copies left can be opened again
local RANK = { SR = 1, MS = 2, OS = 3 }

-- { id, link, count, left, mode = "MS" (open) or "SR", state = "pick", "roll" or "done", ms, os, total, ends, round,
--   list = { { name, class, kind, chain = { roll, reroll ... }, all, bad = why it does not count, got } },
--   by = host, mine, tied, plus = { [name] = { MS, OS } } at the start, votes = { [voter] = name }, council }
local S
local kept = {}     -- [item id] = finished session with copies left
local pending       -- the award the game has not confirmed yet
local failedAwards = {} -- [item id] = { who, win, why, t } to retry on the next loot open

function ns.Session() return S end
function ns.PendingAward() return pending end
function ns.FailedAward(id)
    local f = id and failedAwards[id]
    if f and GetTime() - f.t > 1800 then failedAwards[id] = nil return end
    return f
end
function ns.ClearFailedAward(id) if id then failedAwards[id] = nil end end

local function me() return ns.ShortName(UnitName("player")) end
local function grouped() return IsInGroup() or IsInRaid() end

---------------------------------------------------------------- who may do what

function ns.IsMasterLooter()
    local method, party, raid = GetLootMethod()
    return method == "master" and (party == 0 or raid and UnitIsUnit("raid" .. raid, "player")) and true or false
end

local function leads(name)
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local other, rank, _, _, _, _, _, _, _, _, looter = GetRaidRosterInfo(i)
            if ns.ShortName(other) == name then return rank > 0 or looter and true or false end
        end
        return false
    end
    if not IsInGroup() then return name == me() end
    local method, party = GetLootMethod()
    for _, m in ipairs(ns.roster) do
        if m.name == name then
            return UnitIsGroupLeader(m.unit) or method == "master" and party ~= nil and UnitIsUnit(party == 0 and "player" or "party" .. party, m.unit) or false
        end
    end
    return false
end
ns.LeadsLoot = leads

-- With a master looter only that player hands out, also after a roll of an assistant (S.give).
function ns.CanAward()
    return S and (S.mine or S.give) and (not grouped() or ns.IsMasterLooter() or GetLootMethod() ~= "master") and ns.CanRoll() or false
end

-- Alone everything works, to try it out.
function ns.CanRoll()
    if not grouped() or ns.IsMasterLooter() then return true end
    if GetLootMethod() == "master" and ns.set.rollWho == "ml" then return false end
    return leads(me())
end

---------------------------------------------------------------- telling the others

local function split(text, n)
    local out = {}
    for i = 1, n - 1 do
        local part, rest = text:match("^([^;]*);(.*)$")
        if not part then return end
        out[i], text = part, rest
    end
    out[n] = text
    return out
end

local function tell(kind, ...)
    ns.Send("L~" .. UnitGUID("player") .. "~" .. kind .. ";" .. table.concat({ ... }, ";"), nil, true)
end

local function itemString(link) return link:match("|H(item:[^|]+)|h") or link end
local function linkOf(item)
    local id = tonumber(item:match("item:(%d+)"))
    return id and (select(2, GetItemInfo(item)) or "|cffa335ee|H" .. item .. "|h[" .. ns.ItemName(id) .. "]|h|r")
end

local function announce(text, loud) ns.Chat({ text }, loud and ns.set.rollWarning and "RAID_WARNING" or nil) end

---------------------------------------------------------------- order of the rolls

local function find(name)
    for _, e in ipairs(S.list) do if e.name == name then return e end end
end

-- Below zero: a goes first. Zero: a tie.
local function compare(a, b)
    if RANK[a.kind] ~= RANK[b.kind] then return RANK[a.kind] - RANK[b.kind] end
    local key = a.kind == "MS" and S.plusMS and "MS" or a.kind == "OS" and S.plusOS and "OS"
    if key then
        local x, y = S.plus[a.name] and S.plus[a.name][key] or 0, S.plus[b.name] and S.plus[b.name][key] or 0
        if x ~= y then return x - y end
    end
    for i = 1, math.max(#a.chain, #b.chain) do
        local x, y = a.chain[i] or 0, b.chain[i] or 0
        if x ~= y then return y - x end
    end
    return 0
end

local function sort()
    table.sort(S.list, function(a, b)
        if (a.bad ~= nil) ~= (b.bad ~= nil) then return b.bad ~= nil end
        local c = compare(a, b)
        if c ~= 0 then return c < 0 end
        return a.name < b.name
    end)
end

-- Players who can still win a copy, best first.
local function inLine()
    local out = {}
    for _, e in ipairs(S.list) do if not e.bad and not e.got and (e.chain[1] or e.sure) then out[#out + 1] = e end end
    return out
end

-- Winners of the copies that are left, and the players who share the last place.
local function result()
    local line, winners, tied = inLine(), {}, nil
    local last, next_ = line[S.left], line[S.left + 1]
    if S.left > 0 and last and next_ and not last.sure and compare(last, next_) == 0 then
        tied = {}
        for _, e in ipairs(line) do if compare(e, last) == 0 then tied[#tied + 1] = e end end
    end
    for i = 1, math.min(S.left, #line) do
        if not tied or compare(line[i], last) ~= 0 then winners[#winners + 1] = line[i] end
    end
    return winners, tied
end
function ns.RollResult() if S and S.state == "done" then return result() end return {} end

---------------------------------------------------------------- a session

-- Reserves of players who are here (or everybody's when alone), minus copies they already won as SR this raid.
local function srWonCount(name, id)
    local n, w = 0, ns.RaidWins(name)
    for _, e in ipairs(w and w.items or {}) do
        if e.id == id and e.win == "SR" and not (S and S.entry == e) then n = n + 1 end
    end
    return n
end

local function reservers(id)
    local out = {}
    for _, r in ipairs(ns.Reserves(id)) do
        if r.m or not grouped() then
            local left = r.count - srWonCount(r.name, id)
            if left > 0 then
                out[#out + 1] = { name = r.name, count = left, class = r.class, m = r.m }
            end
        end
    end
    return out
end
ns.ReserversHere = reservers

-- entry: rolled again from the loot history. bag: opened from the bags. Neither has anything to do with an open corpse.
local function newSession(link, count)
    return { id = tonumber(link:match("item:(%d+)")), link = link, count = count, left = count, state = "pick", mode = "MS", round = 1,
        list = {}, votes = {}, plus = {}, compared = {}, by = me(), mine = true, ms = ns.set.rollMS, os = ns.set.rollAllowOS and ns.set.rollOS or 0,
        plusMS = ns.set.rollPlusMS, plusOS = ns.set.rollPlusOS, council = ns.set.rollCouncil }
end

local function readWins()
    wipe(S.plus)
    for _, m in ipairs(ns.roster) do
        local w = ns.RaidWins(m.name)
        if w then S.plus[m.name] = { MS = w.plus, OS = w.plusOS } end
    end
    -- The item being rolled again does not count against the one who had it.
    local e = S.entry
    local p = e and not e.free and e.night == ns.NightId() and S.plus[e.who]
    if p and (e.win == "MS" or e.win == "SR" and ns.set.rollCountSR) then p.MS = p.MS - 1 elseif p and e.win == "OS" then p.OS = p.OS - 1 end
end

function ns.Rolling() return S and S.state == "roll" end

local function keep()
    if S and (S.mine or S.give) and S.state == "done" and S.left > 0 and not S.entry then kept[S.id] = S end
end

-- Opens an item without rolling yet. Results of an item with copies left come back.
function ns.OpenItem(link, count, bag)
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    if ns.Rolling() then
        if S.id ~= id then ns.Say("A roll for " .. S.link .. " is still running.") end
        return S.id == id
    end
    keep()
    local old = kept[id]
    if old and GetTime() - (old.endedAt or 0) > KEEP then old = nil end -- the same item from another boss
    if old then
        S, old.count, old.left = old, count, count
    else
        S = newSession(link, count)
    end
    S.bag = bag
    ns.RefreshRolls()
    return true
end

-- Rolls an item of the loot history again. The new winner takes over that entry.
function ns.RerollEntry(e)
    if not ns.CanRoll() then ns.Say("Only the master looter can start a roll (Options -> Loot).") return end
    if ns.Rolling() then ns.Say("A roll for " .. S.link .. " is still running.") return end
    if pending then ns.Say("Still waiting for the last item to be given.") return end
    keep()
    S = newSession(e.link, 1)
    S.entry = e
    ns.ShowDistribute()
    ns.RefreshRolls()
end

function ns.CloseSession()
    if ns.Rolling() then return end
    keep()
    S = nil
end

local finish
local function run()
    local token = {}
    S.token = token
    local function step()
        if not S or S.token ~= token or S.state ~= "roll" then return end
        local left = math.floor(S.ends - GetTime() + 0.5)
        if left <= 0 then finish() return end
        if S.mine and ns.set.rollCount and left <= 3 then announce(tostring(left)) end
        C_Timer.After(1, step)
    end
    C_Timer.After(1, step)
end

local function begin(seconds)
    S.state, S.total, S.ends, S.endedAt = "roll", seconds, GetTime() + seconds, nil
    run()
    ns.RefreshRolls()
end

local function beginTie(names, seconds)
    S.round, S.tied = S.round + 1, {}
    for _, name in ipairs(names) do S.tied[name] = true end
    begin(seconds)
end

local function shortWin(kind) return kind == "SR" and "reserved" or kind == "MS" and "main" or "off" end

local function describe(e)
    return e.name .. (e.chain[1] and " (" .. shortWin(e.kind) .. " " .. table.concat(e.chain, ", ") .. ")" or " (reserved)")
end

function finish()
    if not S or S.state ~= "roll" then return end
    S.state, S.endedAt, S.token = "done", GetTime(), nil
    local again = S.tied == nil
    for name in pairs(S.tied or {}) do
        local e = find(name)
        if e and e.chain[S.round] then again = true end -- nobody rolled again: leave it to the host
        if e and not e.chain[S.round] then e.chain[S.round] = 0 end
    end
    sort()
    local winners, tied = result()
    S.tied = nil
    if S.mine then
        local texts = {}
        for i, e in ipairs(winners) do texts[i] = describe(e) end
        if #texts > 0 then announce("Won " .. S.link .. ": " .. table.concat(texts, ", "), true) end
        if tied then
            local names = {}
            for i, e in ipairs(tied) do names[i] = e.name end
            local reroll = again and ns.set.rollTies
            announce(string.format("Tie for %s: %s.%s", S.link, table.concat(names, ", "), reroll and " Roll again!" or ""), true)
            if reroll then
                local session = S
                C_Timer.After(TIE_PAUSE, function() if S == session and S.state == "done" then ns.RollTie() end end)
            end
        elseif #texts == 0 then
            announce("Nobody rolled for " .. S.link .. ".")
        end
    end
    S.give = ns.IsMasterLooter()
    ns.RefreshRolls()
end

-- Rolls again between the players who share the last place.
function ns.RollTie()
    local _, tied = ns.RollResult()
    if not tied or not S.mine then return end
    local names, dice = {}, tied[1].kind == "OS" and S.os or S.ms
    for i, e in ipairs(tied) do names[i] = e.name end
    local seconds = math.max(8, math.floor(S.total / 2))
    announce(string.format("%s: /roll %d again for %s (%d sec)", table.concat(names, ", "), dice, S.link, seconds), true)
    tell("T", seconds, table.concat(names, ","))
    beginTie(names, seconds)
end

-- mode: "SR" only for those who reserved it, "MS" for everybody. Without one the reserves decide.
function ns.StartRoll(mode, seconds)
    if not S or S.state == "roll" or S.left <= 0 then return end
    if not ns.CanRoll() then ns.Say("Only the master looter can start a roll (Options -> Loot).") return end
    if pending then ns.Say("Still waiting for the last item to be given.") return end
    local reserved = reservers(S.id)
    mode = mode or #reserved > 0 and "SR" or "MS"
    if mode == "SR" and #reserved == 0 then ns.Say("Nobody here has reserved this item.") return end
    seconds = seconds or ns.set.rollSeconds
    local fresh = newSession(S.link, S.count)
    fresh.left, fresh.mode, fresh.compared = S.left, mode, S.compared
    fresh.used, fresh.entry, fresh.bag = S.used, S.entry, S.bag -- used: copies given before this roll
    if not S.entry then kept[S.id] = nil end
    S = fresh
    ns.UpdateRoster()
    readWins()
    local copies = S.left > 1 and S.left .. "x " or ""
    local names, sent = {}, {}
    if mode == "SR" then
        S.reserved = {}
        for i, r in ipairs(reserved) do
            S.reserved[r.name] = r.count
            names[i] = r.name .. (r.count > 1 and " (" .. r.count .. " rolls)" or "")
            sent[i] = r.name .. (r.count > 1 and r.count or "")
        end
        if #reserved <= S.left then -- enough for all of them, no roll needed
            for _, r in ipairs(reserved) do
                S.list[#S.list + 1] = { name = r.name, class = r.m and r.m.class or r.class, kind = "SR", chain = {}, all = {}, sure = true }
            end
            S.state, S.total, S.endedAt = "done", seconds, GetTime()
            announce("Reserved " .. copies .. S.link .. ": " .. table.concat(names, ", "), true)
            ns.RefreshRolls()
            return
        end
    end
    local rule = S.plusMS and " Fewer main wins go first." or ""
    local noSR = #reserved == 0 and " (no SR)" or ""
    announce(mode == "SR" and string.format("%s: /roll %d for %s%s (reserved, %d sec)", table.concat(names, ", "), S.ms, copies, S.link, seconds)
        or string.format("Roll for %s%s%s: /roll %d main%s (%d sec).%s", copies, S.link, noSR, S.ms, S.os > 0 and ", /roll " .. S.os .. " off" or "", seconds, rule), true)
    local list = table.concat(sent, ",")
    tell("S", S.left, seconds, mode, S.ms, S.os, (S.council and 1 or 0) + (S.plusMS and 2 or 0) + (S.plusOS and 4 or 0), #list < 110 and list or "?", itemString(S.link))
    begin(seconds)
end

function ns.FinishRoll()
    if not ns.Rolling() or not S.mine then return end
    tell("E", "done")
    finish()
end

function ns.CancelRoll()
    if not ns.Rolling() or not S.mine then return end
    tell("E", "cancel")
    announce("Roll for " .. S.link .. " cancelled.")
    local old = S
    S = newSession(old.link, old.left)
    S.compared, S.used, S.entry, S.bag = old.compared, old.used, old.entry, old.bag
    ns.RefreshRolls()
end

---------------------------------------------------------------- incoming rolls

-- "%s rolls %d (%d-%d)" as a pattern, and which value is which: some languages number them.
local rollPattern, rollOrder
local function readRoll(msg)
    if not rollPattern then
        rollOrder = {}
        local text = RANDOM_ROLL_RESULT:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
        rollPattern = "^" .. text:gsub("%%%%(%d?)%%?%$?([sd])", function(position, kind)
            rollOrder[#rollOrder + 1] = tonumber(position) or #rollOrder + 1
            return kind == "s" and "(.+)" or "(%d+)"
        end) .. "$"
    end
    local found, out = { msg:match(rollPattern) }, {}
    for i, value in ipairs(found) do out[rollOrder[i]] = value end
    if out[4] then return ns.ShortName(out[1]), tonumber(out[2]), tonumber(out[3]), tonumber(out[4]) end
end

-- Everybody who can still roll has done so.
local function complete()
    if S.tied then
        for name in pairs(S.tied) do if not find(name).chain[S.round] then return false end end
        return true
    end
    if S.mode == "SR" then
        if not S.reserved then return false end
        for name, count in pairs(S.reserved) do
            local e = find(name)
            if not e or #e.all < count then return false end
        end
        return true
    end
    return false
end

function ns.AddRoll(name, roll, low, high)
    if not S or low ~= 1 then return end
    local late = S.state == "done"
    if not (S.state == "roll" or late and S.endedAt and GetTime() - S.endedAt < LATE) then return end
    if S.mode == "SR" and S.reserved and not S.reserved[name] then return end
    local e, m = find(name), ns.FindMember(name)
    local dice = high == S.ms and S.mode or S.os > 0 and high == S.os and "OS" or nil
    if S.tied then
        if not e or not S.tied[name] or e.chain[S.round] or high ~= (e.kind == "OS" and S.os or S.ms) then return end
        e.chain[S.round] = roll
    elseif not e then
        local bad = not dice and "wrong dice: 1-" .. high or late and "too late"
            or S.mode == "SR" and dice == "OS" and "wrong dice: 1-" .. high or nil
        if late and not dice then return end
        e = { name = name, class = m and m.class, kind = dice or "OS", chain = { roll }, all = { roll }, bad = bad }
        S.list[#S.list + 1] = e
    elseif late or not dice then
        return
    elseif e.bad and e.bad:find("^wrong dice") and not (S.mode == "SR" and (dice == "OS" or S.reserved and not S.reserved[name])) then
        e.kind, e.chain, e.all, e.bad = dice, { roll }, { roll }, nil -- got it right the second time
    elseif S.mode == "SR" and not e.bad and dice == "SR" and #e.all < (S.reserved and S.reserved[name] or 1) then
        e.all[#e.all + 1] = roll
        e.chain[1] = math.max(e.chain[1], roll)
    elseif e.kind == "OS" and dice == "MS" and not e.bad then
        e.kind, e.chain, e.all = "MS", { roll }, { roll }
    else
        e.extra = (e.extra or 0) + 1
    end
    sort()
    if S.state == "roll" and complete() then
        if S.mine then ns.FinishRoll() else finish() end
    end
    ns.RefreshRolls()
end

ns.On("CHAT_MSG_SYSTEM", function(msg)
    if not S or S.state == "pick" then return end
    local name, roll, low, high = readRoll(msg)
    if name then ns.AddRoll(name, roll, low, high) end
end)

-- What somebody rolled for an item lately: kind, roll, all rolls as text. For trades.
local rolled = {}
function ns.RollOf(id, name)
    local r = rolled[id] and rolled[id][name] or S and S.id == id and S.state == "done" and find(name)
    if not r or r.bad then return end
    return r.kind, r.chain[1], ns.RollsText(id)
end

-- "Pfent:M87,Baubau:O34", best first, as many as fit in a message.
function ns.RollsText(id)
    local s = S and S.id == id and S or kept[id]
    if not s then return "" end
    local out, length = {}, 0
    for _, e in ipairs(s.list) do
        if e.chain[1] and not e.bad then
            local text = e.name .. ":" .. e.kind:sub(1, 1) .. table.concat(e.chain, "/")
            length = length + #text + 1
            if length > 90 then break end
            out[#out + 1] = text
        end
    end
    return table.concat(out, ",")
end

---------------------------------------------------------------- giving the item

local function lootSlot(id)
    for slot = 1, GetNumLootItems() or 0 do
        local link = GetLootSlotLink(slot)
        if link and tonumber(link:match("item:(%d+)")) == id then return slot end
    end
end

-- "give": the game hands it out. "take": below the loot threshold, which the game does not hand out, so it goes to your bags
-- for a trade. "record": it is in somebody's bags already, so only the history changes.
function ns.AwardMode()
    local slot = S and not S.entry and not S.bag and ns.IsMasterLooter() and lootSlot(S.id)
    if not slot then return "record" end
    return select(4, ns.LootInfo(slot)) < GetLootThreshold() and "take" or "give"
end

local function given(a)
    if pending == a then pending = nil end
    failedAwards[a.id] = nil
    a.sure = true
    local s = a.session
    s.left = s.left - 1
    for _, e in ipairs(s.list) do if e.name == a.who then e.got = true end end
    rolled[a.id] = rolled[a.id] or {}
    for _, e in ipairs(s.list) do rolled[a.id][e.name] = e end
    if s.left <= 0 and not s.entry then kept[a.id] = nil end
    if not s.entry then tell("A", a.mode == "give" and "G" or "R", a.who, a.win, a.roll or "", a.rolls or "", itemString(a.link)) end -- a changed entry was told already
    if a.win == "BANK" then announce(string.format("%s goes to the bank (%s).", a.link, a.who))
    elseif a.win ~= "DE" then announce(string.format("%s gets %s%s.", a.who, a.link, a.roll and " (" .. ns.WINS[a.win]:lower() .. " " .. a.roll .. ")" or "")) end
    ns.RefreshRolls()
end

local function remember(a, why) failedAwards[a.id] = { who = a.who, win = a.win, why = why, t = GetTime() } end

-- An item below the threshold is out of the corpse. The chat line about it makes the history entry, so that goes first.
local function taken(a)
    if a.taken then return end
    a.taken = true
    C_Timer.After(0.6, function()
        if pending ~= a then return end
        ns.RecordAward(a, me())
        given(a)
        if a.who ~= me() then ns.Say(string.format("%s is in your bags. Trade it to %s.", a.link, a.who)) end
    end)
end

local function failed(why)
    local a = pending
    pending = nil
    if not a then return end
    ns.ForgetAward(a)
    remember(a, why)
    ns.Say(string.format("%s was not given to %s: %s Re-open loot to retry.", a.link, a.who, why))
    ns.RefreshRolls()
end

-- win: a key of ns.WINS; without one what the player rolled.
function ns.Award(name, win)
    if not S or S.left <= 0 or pending then return end
    if not ns.CanAward() then ns.Say("Only the master looter can do that.") return end
    if S.state == "roll" then
        if not ns.NO_WIN[win] then ns.Say("Finish the roll first.") return end
        ns.CancelRoll() -- nobody wins it
    end
    local e = find(name)
    win = win or e and not e.bad and e.kind or "GIVE"
    local a = { id = S.id, link = S.link, who = name, win = win, roll = not ns.NO_WIN[win] and e and e.chain[1] or nil, rolls = ns.RollsText(S.id), by = me(), session = S, mode = ns.AwardMode() }
    if a.rolls == "" then a.rolls = nil end
    if S.entry then
        local entry, before = S.entry, S.entry.who
        entry.roll, entry.rolls, entry.by = a.roll, a.rolls, a.by
        ns.ChangeLoot(entry, name, win)
        given(a)
        if before ~= name then ns.Say(string.format("The history had %s with %s. If it was handed out already, it has to be traded to %s.", a.link, before, name)) end
        return
    end
    if a.mode == "record" then
        ns.RecordAward(a, me())
        given(a)
        return
    end
    local slot, index = lootSlot(S.id), nil
    if a.mode == "take" then
        pending, a.slot = a, slot
        LootSlot(slot)
        C_Timer.After(10, function() if pending == a and not a.taken then failed("it was not picked up.") end end) -- time to accept "binds when picked up"
        ns.RefreshRolls()
        return
    end
    for i = 1, 40 do if ns.ShortName(GetMasterLootCandidate(slot, i)) == name then index = i break end end
    if not index then remember(a, "out of reach") ns.RefreshRolls() ns.Say(name .. " cannot get this item: too far away, or not there for the kill.") return end
    pending, a.slot = a, slot
    a.onLooted = function() if pending == a then given(a) end end
    ns.ExpectAward(a)
    GiveMasterLoot(slot, index)
    C_Timer.After(CONFIRM_WAIT, function() if pending == a then failed("no answer from the game.") end end)
    ns.RefreshRolls()
end

ns.On("LOOT_SLOT_CLEARED", function(slot)
    if not pending or pending.slot ~= slot then return end
    if pending.mode == "take" then taken(pending) else given(pending) end
end)
ns.On("UI_ERROR_MESSAGE", function(kind, msg)
    if not pending then return end
    msg = msg or kind
    for _, name in ipairs({ "ERR_LOOT_MASTER_INV_FULL", "ERR_LOOT_MASTER_UNIQUE_ITEM", "ERR_LOOT_MASTER_OTHER", "ERR_LOOT_PLAYER_NOT_FOUND", "ERR_LOOT_TOO_FAR", "ERR_INV_FULL" }) do
        if msg == _G[name] then failed(msg) return end
    end
end)

-- A random member who can get the item.
function ns.RandomWinner()
    if not S or S.state == "roll" or S.left <= 0 then return end
    local names, slot = {}, ns.AwardMode() == "give" and lootSlot(S.id)
    if slot then
        for i = 1, 40 do
            local name = ns.ShortName(GetMasterLootCandidate(slot, i))
            if name then names[#names + 1] = name end
        end
    else
        for _, m in ipairs(ns.roster) do if m.online then names[#names + 1] = m.name end end
    end
    if #names == 0 then return end
    local name = names[math.random(#names)]
    announce(string.format("Random winner of %s out of %d: %s", S.link, #names, name), true)
    return name
end

---------------------------------------------------------------- votes

-- Leader and assistants, when the host asked for it. A vote is advice: the host still gives the item.
function ns.CanVote() return S and S.council and grouped() and leads(me()) or false end
function ns.Vote(name)
    if not ns.CanVote() then return end
    S.votes[me()] = S.votes[me()] ~= name and name or nil
    tell("V", S.id, S.votes[me()] or "-")
    ns.RefreshRolls()
end
function ns.Votes(name)
    local out = {}
    for voter, choice in pairs(S and S.votes or {}) do if choice == name then out[#out + 1] = voter end end
    table.sort(out)
    return out
end

---------------------------------------------------------------- messages of others

local FIELDS = { S = 8, T = 2, E = 1, A = 6, M = 6, V = 2 }
ns.OnMessage("L", function(m, rest)
    local kind, text = rest:match("^(%u);(.*)$")
    local f = FIELDS[kind or ""] and split(text, FIELDS[kind])
    if not f then return end
    local boss = leads(m.name)
    if kind == "M" then
        if boss or m.name == f[2] then ns.LootMoved(tonumber(f[1]), f[2], f[3], ns.WINS[f[4]] and f[4] or nil, f[5] == "1", tonumber(f[6])) end
        return
    end
    if not boss then return end
    if kind == "S" then
        local link, seconds, flags = linkOf(f[8]), tonumber(f[2]), tonumber(f[6]) or 0
        if not link or not seconds or S and S.mine and S.state == "roll" then return end
        keep()
        S = newSession(link, tonumber(f[1]) or 1)
        S.mine, S.by, S.mode, S.ms, S.os = false, m.name, f[3] == "SR" and "SR" or "MS", tonumber(f[4]) or 100, tonumber(f[5]) or 0
        S.council, S.plusMS, S.plusOS = flags % 2 == 1, flags % 4 >= 2, flags >= 4
        if S.mode == "SR" and f[7] ~= "?" then
            S.reserved = {}
            for part in f[7]:gmatch("[^,]+") do
                local name, count = part:match("^(.-)(%d*)$")
                S.reserved[name] = tonumber(count) or 1
            end
        end
        readWins()
        begin(math.max(1, math.min(seconds, 300)))
        ns.RollStarted()
    elseif kind == "A" then
        local link = linkOf(f[6])
        if not link or not ns.WINS[f[3]] then return end
        local a = { id = tonumber(link:match("item:(%d+)")), link = link, who = f[2], win = f[3], roll = tonumber(f[4]), rolls = f[5] ~= "" and f[5] or nil, by = m.name }
        a.session = S and S.id == a.id and S or nil
        if f[1] == "R" then ns.RecordAward(a, m.name) else ns.ExpectAward(a, true) end
        if S and S.id == a.id and S.state == "done" then
            S.left = S.left - 1
            local e = find(a.who)
            if e then e.got = true end
            ns.RefreshRolls()
        end
    elseif kind == "V" then
        if S and S.council and S.id == tonumber(f[1]) then
            S.votes[m.name] = f[2] ~= "-" and f[2] or nil
            ns.RefreshRolls()
        end
    elseif S and not S.mine and S.by == m.name then
        if kind == "T" then
            local names = {}
            for name in f[2]:gmatch("[^,]+") do if find(name) then names[#names + 1] = name end end
            S.state = "done"
            if #names > 0 then beginTie(names, math.max(1, math.min(tonumber(f[1]) or 10, 300))) ns.RollStarted() end
        elseif f[1] == "cancel" then
            S = nil
            ns.RefreshRolls()
        else
            finish()
        end
    end
end)

---------------------------------------------------------------- master loot by itself

-- Two ways, both for the raid leader: once per raid instance and night, so a change by hand stays (ns.db.night.ml, also
-- over a /reload), and whenever a raid boss is targeted without master loot.
local ML_TRIES, ML_WAIT = 4, 3
local job -- { key = instance and night, or boss = true, tries, at, who, told }

local function mayLead()
    -- Reinvite restores the loot itself.
    return IsInRaid() and UnitIsGroupLeader("player") and not ns.Disbanding() and not ns.db.regroup.till
end

-- One step; true when finished.
local function setMaster()
    if GetTime() - job.at < ML_WAIT then return end
    local master, want = GetLootMethod() == "master", ns.set.lootThreshold
    if master and not job.who then return true end -- somebody chose it already
    if master and (want == 0 or GetLootThreshold() == want) then
        ns.Say("Master loot is on, " .. job.who .. " hands out the items.")
        return true
    end
    if job.tries >= ML_TRIES then ns.Say("Could not set master loot, please set it by hand.") return true end
    if not master then
        local named = ns.set.lootML ~= "" and ns.set.lootML
        local m = ns.FindMember(named or me())
        if not m and job.boss then m = ns.FindMember(me()) end -- no time to wait
        if not m then
            if not job.told then ns.Say("Master loot waits for " .. named .. " to join (Options -> Loot -> Handing out).") end
            job.told = true
            return
        end
        job.who = m.name
        SetLootMethod("master", m.name)
    else -- setting the method can reset the quality, so that comes second
        SetLootThreshold(want)
    end
    job.tries, job.at = job.tries + 1, GetTime()
end

ns.Every(function()
    if not mayLead() then job = nil return end
    if job and job.boss then
        if setMaster() then job = nil end
        return
    end
    local inside, kind = IsInInstance()
    if not ns.set.lootAutoML or InCombatLockdown() or not inside or kind ~= "raid" then return end
    local night = ns.db.night
    local key = select(8, GetInstanceInfo()) .. ":" .. (night.id or 0)
    night.ml = night.ml or {}
    if night.ml[key] then return end
    if not job or job.key ~= key then job = { key = key, tries = 0, at = -100 } end
    if setMaster() then night.ml[key], job = true, nil end
end)

ns.On("PLAYER_TARGET_CHANGED", function()
    if not ns.set.lootBossML or job and job.boss or not mayLead() or GetLootMethod() == "master" then return end
    if not UnitExists("target") or UnitIsPlayer("target") or UnitIsDead("target") or not UnitCanAttack("player", "target") then return end
    local inside, kind = IsInInstance()
    if UnitClassification("target") ~= "worldboss" and not (inside and kind == "raid" and UnitLevel("target") == -1) then return end
    job = { boss = true, tries = 0, at = -100 }
    if setMaster() then job = nil end
end)

---------------------------------------------------------------- commands

-- /crt roll [item], also "2x [item]". Without an item the running roll comes back.
ns.Command("roll", function(_, typed)
    local link = typed:match("|c%x+|Hitem:.-|h.-|h|r")
    if not link and S then ns.ShowDistribute() return end
    if not link then ns.Say("Type /crt roll and shift-click an item. For two of them: /crt roll 2x [item].") return end
    if not ns.CanRoll() then ns.Say("Only the master looter can start a roll (Options -> Loot).") return end
    local count = tonumber(typed:match("^(%d+)%s*x")) or 1
    if ns.OpenItem(link, math.max(1, math.min(count, 10))) then ns.ShowDistribute() end
end)
ns.Command("rolls", function(arg)
    if arg == "reset" then ns.ResetNight() elseif arg == "resume" then ns.ResumeNight() else ns.ShowReserves() end
end)
