-- Loot history, and which player gains most from an item or tier token.
local _, ns = ...
ns.Feature()

local MAX_LOOT, AFTER_KILL = 1000, 30 * 60
local MIN_GAIN = 0.002      -- share of the gear score; less is noise
local RECHECK = 10          -- seconds between looks for changed gear
local BADGE = 29434
local QUALITY = { a335ee = 4, ff8000 = 5, e6cc80 = 6 }

---------------------------------------------------------------- tier tokens

-- Ids and classes as in the Wowhead TBC tooltips. Stage and slot as in ItemData.lua, then one token per class group.
local T45 = { { "Champion", "PALADIN ROGUE SHAMAN" }, { "Defender", "WARRIOR PRIEST DRUID" }, { "Hero", "HUNTER MAGE WARLOCK" } }
local T6 = { { "Conqueror", "PALADIN PRIEST WARLOCK" }, { "Protector", "WARRIOR HUNTER SHAMAN" }, { "Vanquisher", "ROGUE MAGE DRUID" } }
local PIECES = { [1] = "Helm", [3] = "Pauldrons", [5] = "Chestguard", [6] = "Bracers", [7] = "Gloves", [8] = "Belt", [9] = "Leggings", [10] = "Boots" }
local TOKENS = {}
for _, t in ipairs({
    { 1, 1, 29760, 29761, 29759 }, { 1, 3, 29763, 29764, 29762 }, { 1, 5, 29754, 29753, 29755 },
    { 1, 7, 29757, 29758, 29756 }, { 1, 9, 29766, 29767, 29765 },
    { 2, 1, 30242, 30243, 30244 }, { 2, 3, 30248, 30249, 30250 }, { 2, 5, 30236, 30237, 30238 },
    { 2, 7, 30239, 30240, 30241 }, { 2, 9, 30245, 30246, 30247 },
    { 3, 1, 31097, 31095, 31096 }, { 3, 3, 31101, 31103, 31102 }, { 3, 5, 31089, 31091, 31090 },
    { 3, 7, 31092, 31094, 31093 }, { 3, 9, 31098, 31100, 31099 },
    { 5, 6, 34848, 34851, 34852 }, { 5, 8, 34853, 34854, 34855 }, { 5, 10, 34856, 34857, 34858 },
}) do
    local stage, slot = t[1], t[2]
    for i, group in ipairs(stage <= 2 and T45 or T6) do
        local tier = stage == 1 and "Fallen" or stage == 2 and "Vanquished" or "Forgotten"
        TOKENS[t[i + 2]] = { stage = stage, slot = slot, classes = group[2], name = PIECES[slot] .. " of the " .. tier .. " " .. group[1] }
    end
end
ns.TOKENS = TOKENS

-- The set pieces a token can be traded for. Crafted goggles are for one class too, but not part of a set.
local function setPieces(token)
    if not token.pieces then
        token.pieces = {}
        for _, it in ipairs(ns.EveryItem()) do
            if it.stage == token.stage and it.slot == token.slot and it.classes > 0 and not it.crafted then
                token.pieces[#token.pieces + 1] = it
            end
        end
    end
    return token.pieces
end

local function itemName(id)
    return GetItemInfo(id) or TOKENS[id] and TOKENS[id].name or ns.ItemName(id)
end

---------------------------------------------------------------- who gains most

local WEAPON, SHIELD, HELD, TWO_HAND, OFF_ONLY, MAIN_ONLY = 13, 7, 5, 4, 3, 1
local slotsFor = {} -- [slot in ItemData.lua] = the game's slot numbers
for _, s in ipairs(ns.AUDIT_SLOTS) do
    if s.best then
        slotsFor[s.best] = slotsFor[s.best] or {}
        table.insert(slotsFor[s.best], s.slot)
    end
end

-- Gear score as worn. Reading gear makes a new table, so an old entry can never be used for new gear.
local worn = setmetatable({}, { __mode = "k" })
local function current(g, content)
    local w = worn[g]
    return w and w.content == content and w.own == ns.db.roles[g.name] and w or nil
end
local function wornScore(g, content)
    local w = current(g, content)
    if not w then
        local role = ns.AuditRole(g, content)
        w = { role = role, content = content, own = ns.db.roles[g.name], share = (ns.GearCheck(g, role, content)) }
        worn[g] = w
    end
    return w
end

-- Weapon slots worth trying. Two-handers only count for roles that use them, a second weapon only for dual wielders.
local function weaponSlots(it, role, main)
    local style = role.style
    if it.hand == TWO_HAND then return (style == "shield" or style == "dw" and not (main and main.hand == TWO_HAND)) and {} or { 16 } end
    if role.key == "ARMS" or role.key == "RET" then return {} end
    local held = it.kind == SHIELD or it.kind == HELD
    local out = {}
    if not held and it.hand ~= OFF_ONLY then out[1] = 16 end
    if it.hand ~= MAIN_ONLY and not (main and main.hand == TWO_HAND) and (held or style == "dw" or style == "any") then out[#out + 1] = 17 end
    return out
end

-- Best place for one item: gain, slot. items is a copy and is put back after every try.
local function tryItem(it, g, items, w)
    if not ns.CanUse(it, g.class) then return 0 end
    local main = items[16] and ns.Item(items[16])
    local slots = it.slot == WEAPON and weaponSlots(it, w.role, main) or slotsFor[it.slot] or {}
    if #slots == 2 and it.slot ~= WEAPON then -- rings and trinkets are unique
        for _, slot in ipairs(slots) do if items[slot] and ns.Item(items[slot]) and ns.Item(items[slot]).id == it.id then return 0 end end
    end
    local copy, gain, where = { name = g.name, class = g.class, points = g.points, items = items }, 0, nil
    for _, slot in ipairs(slots) do
        local old, off = items[slot], items[17]
        -- Unknown is not empty: without the old item there is nothing to compare with.
        if old and ns.Item(old) or not old and slot ~= 16 then
            items[slot] = tostring(it.id)
            if it.hand == TWO_HAND then items[17] = nil end
            local more = ns.GearCheck(copy, w.role, w.content) - w.share
            items[slot] = old
            if it.hand == TWO_HAND then items[17] = off end
            if more > gain then gain, where = more, slot end
        end
    end
    return gain, where
end

-- Group members with known gear who gain from an item or token, most first:
-- { m, role, gain, id = what they would wear, old = id of the item it replaces }
function ns.LootUpgrades(id)
    local out, content, token = {}, ns.AuditContent(), TOKENS[id]
    local own = not token and ns.ITEMS[id] and ns.Item(tostring(id))
    local choices = token and setPieces(token) or own and { own } or {}
    for _, m in ipairs(ns.roster) do
        local g = ns.db.gear[m.guid]
        if g and #choices > 0 and (not token or token.classes:find(m.class, 1, true)) then
            local w, items, best = wornScore(g, content), {}, nil
            for slot, record in pairs(g.items) do items[slot] = record end
            for _, it in ipairs(choices) do
                local gain, slot = tryItem(it, g, items, w)
                if gain > MIN_GAIN and (not best or gain > best.gain) then
                    local old = items[slot] and ns.Item(items[slot])
                    best = { m = m, role = w.role, gain = gain, id = it.id, old = old and old.id }
                end
            end
            out[#out + 1] = best
        end
    end
    table.sort(out, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.m.name < b.m.name
    end)
    return out
end

-- Results are kept until somebody's gear, role or the content changes.
local cache, cacheKey, checkedAt = {}, nil, -100
local function cached(id)
    if not InCombatLockdown() and GetTime() - checkedAt >= RECHECK then
        checkedAt = GetTime()
        local parts = { ns.AuditContent().key }
        for _, m in ipairs(ns.roster) do
            local g = ns.db.gear[m.guid]
            parts[#parts + 1] = m.guid .. tostring(g) .. (g and ns.db.roles[g.name] or "")
        end
        local key = table.concat(parts, " ")
        if key ~= cacheKey then wipe(cache) cacheKey = key end
    end
    return cache[id]
end
local function upgrades(id)
    local list = cached(id)
    if not list then
        list = ns.LootUpgrades(id)
        cache[id] = list
    end
    return list
end

local function gainTexts(list, count)
    local out = {}
    for i = 1, math.min(count, #list) do out[i] = string.format("%s +%.1f%%", list[i].m.name, list[i].gain * 100) end
    return out
end

---------------------------------------------------------------- one player and one item

local function choicesFor(id)
    if TOKENS[id] then return setPieces(TOKENS[id]) end
    local own = ns.ITEMS[id] and ns.Item(tostring(id))
    return own and { own } or {}
end

function ns.CanWear(id, class)
    if TOKENS[id] then return TOKENS[id].classes:find(class, 1, true) ~= nil end
    local it = ns.ITEMS[id] and ns.Item(tostring(id))
    return not it or ns.CanUse(it, class)
end

-- Best other role of the class for these items, by how close they come to the best of their kind.
local function offRole(choices, class, main, content)
    local share, pick, piece = 0, nil, nil
    for _, key in ipairs(ns.CLASS_ROLES[class]) do
        local role = ns.ROLES[key]
        for _, it in ipairs(choices) do
            local s = role ~= main and ns.CanUse(it, class) and ns.ItemShare(it, role, class, content) or 0
            if s > share then share, pick, piece = s, role, it end
        end
    end
    return pick, share, piece
end

-- What the item would be for a player: { role, gain, id = piece, old = record of the item it replaces }.
-- For an off-spec without known gear only { role, share } of the best item of its kind. nil: gear or item unknown.
function ns.LootCompare(m, id, offspec)
    local g, choices, content = ns.db.gear[m.guid], choicesFor(id), ns.AuditContent()
    if not g or #choices == 0 then return end
    if not ns.CanWear(id, g.class) then return { cannot = true } end
    local w = wornScore(g, content)
    if offspec and #ns.CLASS_ROLES[g.class] > 1 then
        local role, share, piece = offRole(choices, g.class, w.role, content)
        if not role then return { role = w.role, gain = 0, off = true } end
        local sets = ns.db.gearSets[m.guid]
        g = sets and sets[role.key]
        if not g then return { role = role, share = share, id = piece.id, off = true } end
        w = { role = role, content = content, share = (ns.GearCheck(g, role, content)) }
    end
    local items = {}
    for slot, record in pairs(g.items) do items[slot] = record end
    local best = { role = w.role, gain = 0, off = offspec }
    for _, it in ipairs(choices) do
        if ns.CanUse(it, g.class) then
            local gain, slot = tryItem(it, g, items, w)
            if gain > best.gain or not best.id then
                slot = slot or it.slot == WEAPON and (it.kind == SHIELD or it.kind == HELD or it.hand == OFF_ONLY) and 17 or it.slot == WEAPON and 16
                    or slotsFor[it.slot] and slotsFor[it.slot][1]
                best.gain, best.id, best.old = gain, it.id, slot and items[slot]
            end
        end
    end
    return best
end

-- Remembers what somebody wore in each role, so an off-spec roll can be judged later. One player a second.
local filed = setmetatable({}, { __mode = "k" })
ns.Every(function()
    if not IsInRaid() or InCombatLockdown() then return end
    for _, m in ipairs(ns.roster) do
        local g = ns.db.gear[m.guid]
        if g and not filed[g] and g.points and #ns.CLASS_ROLES[g.class] > 1 then
            filed[g] = true
            local role = ns.AuditRole({ name = "", class = g.class, points = g.points, items = g.items }, (ns.AuditContent()))
            ns.db.gearSets[m.guid] = ns.db.gearSets[m.guid] or {}
            ns.db.gearSets[m.guid][role.key] = { name = g.name, class = g.class, t = g.t, items = g.items }
            return
        end
    end
end)

---------------------------------------------------------------- item tooltips

-- The first gear score of each role is slow, so those are worked out ahead, one player a second.
local function nextUnscored()
    local content = ns.AuditContent()
    for _, m in ipairs(ns.roster) do
        local g = ns.db.gear[m.guid]
        if g and not current(g, content) then return g, content end
    end
end
ns.Every(function()
    if not ns.FeatureOn("loot") or not ns.set.lootTooltip or not IsInRaid() or InCombatLockdown() then return end
    local g, content = nextUnscored()
    if g then wornScore(g, content) end
end)

local function addLine(tip)
    if not ns.set or not ns.FeatureOn("loot") or not ns.set.lootTooltip or not IsInRaid() then return end
    local _, link = tip:GetItem()
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id or not (TOKENS[id] or ns.ITEMS[id] and QUALITY[(link:match("|cff(%x+)") or ""):lower()]) then return end
    local list = cached(id)
    if not list then
        if InCombatLockdown() or nextUnscored() then return end
        list = upgrades(id)
    end
    if #list > 0 then tip:AddLine("Best for: " .. table.concat(gainTexts(list, 3), ", "), 0.31, 0.76, 0.97) end
end
for _, tip in pairs({ GameTooltip, ItemRefTooltip }) do tip:HookScript("OnTooltipSetItem", addLine) end

---------------------------------------------------------------- saving loot

-- "%s receives loot: %s." becomes a pattern. Some languages number the values: "%2$s ... %1$s".
local function toPattern(text, own)
    local count, who = 0, nil
    text = text:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
    text = text:gsub("%%%%(%d?)%%?%$?([sd])", function(position, kind)
        count = count + 1
        if (tonumber(position) or count) == 1 then who = count end
        return kind == "s" and "(.+)" or "(%d+)"
    end)
    return { text = "^" .. text .. "$", who = not own and who or nil }
end

local patterns
local function looter(msg)
    if not patterns then
        patterns = {}
        for _, name in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF",
            "LOOT_ITEM_MULTIPLE", "LOOT_ITEM", "LOOT_ITEM_PUSHED_MULTIPLE", "LOOT_ITEM_PUSHED" }) do
            if type(_G[name]) == "string" then patterns[#patterns + 1] = toPattern(_G[name], name:find("SELF")) end
        end
    end
    for _, p in ipairs(patterns) do
        local found = { msg:match(p.text) }
        if found[1] then return ns.ShortName(p.who and found[p.who] or UnitName("player")) end
    end
end

local function isGear(id)
    if id == BADGE then return false end
    if TOKENS[id] or ns.ITEMS[id] then return true end
    local where = select(4, GetItemInfoInstant(id))
    return where ~= nil and where ~= "" and where ~= "INVTYPE_BAG" and where ~= "INVTYPE_NON_EQUIP"
end

-- The saved pulls know the last kill, also after a /reload.
local function lastKill()
    local snaps = ns.db.snapshots
    for i = #snaps, 1, -1 do
        local s = snaps[i]
        if s.result == "kill" then
            local ended = s.t + (s.length or 0)
            if ns.Now() - ended <= AFTER_KILL then return s.boss, ended end
            return
        end
    end
end

---------------------------------------------------------------- this raid: whose wins count

-- ns.db.night = { id = when it began, open, prev = the one before, closed, keep = disbanded on purpose }
local RESUME, LEFT_FOR = 2 * 3600, 10
local leftAt

function ns.NightId() return ns.db.night.open and ns.db.night.id or nil end

function ns.NightText()
    local n, count = ns.db.night, 0
    if not n.id then return "Starts when you join a raid." end
    for _, e in ipairs(ns.db.loot) do if e.night == n.id then count = count + 1 end end
    return string.format("%s since %s, %d %s.", n.open and "Counting" or "|cff999999Ended.|r Counted", date("%d %b %H:%M", n.id), count, count == 1 and "item" or "items")
end

local dirty = true
function ns.LootChanged()
    dirty = true
    ns.RefreshLoot()
    ns.RefreshReserves()
    ns.RefreshRolls()
end

local function startNight()
    local n = ns.db.night
    n.prev, n.id = n.id, math.max(ns.Now(), (n.id or 0) + 1)
    n.open, n.keep, n.closed = true, nil, nil
end

function ns.ResetNight()
    startNight()
    ns.db.night.open = IsInRaid() and true or false
    ns.Say("Items won count from zero again. The history is kept; |cffffff00/crt rolls resume|r undoes this.")
    ns.LootChanged()
end

function ns.ResumeNight()
    local n = ns.db.night
    if n.closed and not n.open and not IsInRaid() then
        n.keep, n.closed = true, ns.Now()
        ns.Say("The next raid you join within two hours continues the last one.")
        return
    end
    if not n.prev then ns.Say("There is no earlier raid to resume.") return end
    for _, e in ipairs(ns.db.loot) do if e.night == n.id then e.night = n.prev end end
    n.id, n.prev = n.prev, nil
    if not n.open then n.keep, n.closed = true, ns.Now() end
    ns.Say("Continuing the raid of " .. date("%d %b %H:%M", n.id) .. ".")
    ns.LootChanged()
end

ns.Every(function()
    local n = ns.db.night
    if IsInRaid() then
        leftAt = nil
        if ns.Disbanding() then n.keep = true end
        if n.open then return end
        local recent = n.closed and ns.Now() - n.closed < RESUME
        if n.id and recent and (n.keep or ns.db.regroup.till) then
            n.open, n.keep, n.closed = true, nil, nil
            ns.Say("Same raid again: items won before the break still count.")
        else
            startNight()
            if recent then ns.Say("New raid: items won count from zero. |cffffff00/crt rolls resume|r continues the raid before.") end
        end
        ns.LootChanged()
    elseif n.open and ns.set.rollReset then
        leftAt = leftAt or GetTime()
        if GetTime() - leftAt < LEFT_FOR then return end
        n.open, n.closed, leftAt = false, ns.Now(), nil
        ns.LootChanged()
    end
end)

-- win: how it was won. free: does not count as a win.
ns.WINS = { MS = "Main", OS = "Off", SR = "Reserved", RR = "Random", GIVE = "Given", DE = "Disenchant", BANK = "Bank" }
ns.WIN_ORDER = { "MS", "OS", "SR", "RR", "GIVE", "DE", "BANK" }
ns.NO_WIN = { DE = true, BANK = true } -- not for the player who gets it

-- [name] = { MS, OS, SR, other, plus = main-spec wins that count, plusOS, items = { entries } } for this raid.
local wins = {}
function ns.RaidWins(name)
    if dirty then
        wipe(wins)
        local night = ns.NightId()
        for _, e in ipairs(night and ns.db.loot or {}) do
            if e.night == night and not ns.NO_WIN[e.win] then
                local w = wins[e.who] or { MS = 0, OS = 0, SR = 0, other = 0, plus = 0, plusOS = 0, items = {} }
                wins[e.who] = w
                local key = w[e.win or ""] and e.win or "other"
                w[key], w.items[#w.items + 1] = w[key] + 1, e
                if not e.free and (e.win == "MS" or e.win == "SR" and ns.set.rollCountSR) then w.plus = w.plus + 1 end
                if not e.free and e.win == "OS" then w.plusOS = w.plusOS + 1 end
            end
        end
        dirty = false
    end
    return wins[name]
end

---------------------------------------------------------------- saving and changing entries

-- award = { id, link, who, win, free, roll, rolls, by }
local function fill(e, a)
    e.win, e.free, e.roll, e.rolls, e.by = a.win, a.free or nil, a.roll, a.rolls, a.by
end

local function save(link, who, award)
    local m = ns.FindMember(who)
    local boss, killed = lastKill()
    local list = ns.db.loot
    local e = { t = ns.Now(), id = tonumber(link:match("item:(%d+)")), link = link, who = who, class = m and m.class,
        zone = (GetInstanceInfo()), boss = boss, killed = killed, night = ns.NightId() }
    if award then fill(e, award) end
    list[#list + 1] = e
    while #list > MAX_LOOT do table.remove(list, 1) end
    ns.LootChanged()
    return e
end

-- Newest entry of an item, of one owner, not older than some seconds.
local function newest(id, who, seconds, open)
    for i = #ns.db.loot, 1, -1 do
        local e = ns.db.loot[i]
        if ns.Now() - e.t > seconds then return end
        if e.id == id and e.who == who and not (open and e.win) then return e end
    end
end

-- An award and the chat line about it come in any order, and the chat line can be missing for players far away.
local expected = {}
local function drop(a) for i, other in ipairs(expected) do if other == a then table.remove(expected, i) return true end end end
ns.ForgetAward = drop
function ns.ExpectAward(a, theirs)
    local e = theirs and newest(a.id, a.who, 60, true)
    if e then fill(e, a) ns.LootChanged() return end
    expected[#expected + 1] = a
    C_Timer.After(theirs and 6 or 12, function()
        if drop(a) and ns.set.lootLog and (theirs or a.sure) then save(a.link, a.who, a).unseen = true end
    end)
end

-- An item given by mistake and rolled again: its entry already has a type, but the holder still has it. used: entries
-- of this session, so a second copy gets an entry of its own.
local function again(id, holder, used)
    for i = #ns.db.loot, 1, -1 do
        local e = ns.db.loot[i]
        if ns.Now() - e.t > 12 * 3600 then return end
        if e.id == id and not e.traded and not used[e] and (e.who == holder or e.first == holder) then return e end
    end
end

-- For items that were looted before the roll: the entry of whoever holds it gets the new owner.
function ns.RecordAward(a, holder)
    if not ns.set.lootLog then return end
    local used = {}
    if a.session then
        a.session.used = a.session.used or used
        used = a.session.used
    end
    local e = newest(a.id, holder, 12 * 3600, true) or newest(a.id, a.who, 12 * 3600, true) or again(a.id, holder, used)
    if not e then
        e = save(a.link, a.who, a)
        if a.mode == "take" and a.who ~= holder then e.first = holder end
        used[e] = true
        return
    end
    used[e] = true
    if e.who ~= a.who then
        local m = ns.FindMember(a.who)
        e.first, e.who, e.class = e.first or e.who, a.who, m and m.class
    end
    fill(e, a)
    ns.LootChanged()
end

function ns.ChangeLoot(e, who, win, free, quiet)
    local before = e.who
    if who ~= before then
        local m = ns.FindMember(who)
        e.first, e.who, e.class = e.first or before, who, m and m.class or nil
    end
    e.win, e.free = win, free or nil
    if not quiet then ns.Send(string.format("L~%s~M;%d;%s;%s;%s;%d;%d", UnitGUID("player"), e.id, before, who, win or "-", free and 1 or 0, e.t), nil, true) end
    ns.LootChanged()
end
-- Somebody else changed an entry: they may if they lead the loot or owned the item. Of two copies the one saved closest to t.
function ns.LootMoved(id, before, who, win, free, t)
    local e, off
    for _, o in ipairs(ns.db.loot) do
        local far = math.abs(o.t - (t or 0))
        if o.id == id and o.who == before and far < 300 and (not off or far < off) then e, off = o, far end
    end
    if e then ns.ChangeLoot(e, who, win, free, true) end
end

ns.On("CHAT_MSG_LOOT", function(msg)
    if not ns.set.lootLog then return end
    local link = msg:match("|c%x+|Hitem:.-|h.-|h|r")
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return end
    local who, award = looter(msg), nil
    if not who then return end
    for _, a in ipairs(expected) do if not award and a.id == id and a.who == who then award = a end end
    if award then
        drop(award)
        if award.onLooted then award.onLooted() end
    else
        if not ns.FeatureOn("loot") then return end -- only what was handed out, so wins still count
        local inside, kind = IsInInstance()
        local reserved = ns.IsReserved and ns.IsReserved(id)
        if not inside or kind ~= "raid" or (not reserved and (not QUALITY[link:match("|c%x%x(%x+)"):lower()] or not isGear(id))) then return end
        local e = newest(id, who, 60)
        if e and e.unseen then e.unseen = nil return end -- already saved from the award
    end
    save(link, who, award)
    if award or who == ns.ShortName(UnitName("player")) or not ns.IsMasterLooter() then return end
    local here = ns.ReserversHere(id)
    for _, r in ipairs(here) do if r.name == who then return end end
    if #here > 0 then ns.Say(string.format("%s picked up %s, which others reserved. Loot history -> Reroll decides who gets it.", who, link)) end
end)

-- Items you trade away: the entry follows, with the roll if the other player rolled for it.
local trade
local function tradeItems()
    if not trade then return end
    trade.items = {}
    for slot = 1, 6 do
        local link = GetTradePlayerItemLink(slot)
        if link then trade.items[#trade.items + 1] = tonumber(link:match("item:(%d+)")) end
    end
end
ns.On("TRADE_SHOW", function() trade = { who = ns.ShortName(UnitName("NPC")), items = {} } tradeItems() end)
ns.On("TRADE_PLAYER_ITEM_CHANGED", tradeItems)
ns.On("UI_INFO_MESSAGE", function(kind, msg)
    if not trade or (msg or kind) ~= ERR_TRADE_COMPLETE then return end
    local done = trade
    trade = nil
    if not ns.set.lootTrade or not done.who then return end
    local own = ns.ShortName(UnitName("player"))
    for _, id in ipairs(done.items) do
        -- Recorded before the trade: the entry is right already, and another copy may still be in the bags.
        local recorded
        for _, o in ipairs(ns.db.loot) do
            if o.id == id and o.who == done.who and o.first == own and not o.traded and ns.Now() - o.t < 12 * 3600 then recorded = o end
        end
        local e = not recorded and newest(id, own, 12 * 3600)
        if recorded then recorded.traded = true end
        if e then
            e.traded = true
            local win, roll, rolls = ns.RollOf(id, done.who)
            if win then e.roll, e.rolls = roll, rolls end
            ns.ChangeLoot(e, done.who, win or e.win, not win and e.free)
            ns.Say(string.format("Loot history: %s now belongs to %s (%s).", e.link, done.who, win and ns.WINS[win] or "type not set"))
        end
    end
end)

-- Without boss events a kill is noticed a few seconds late, when the first items may already be looted.
ns.OnPullEnd(function(pull)
    if pull.result ~= "kill" then return end
    local ended = pull.t + pull.length
    for i = #ns.db.loot, 1, -1 do
        local e = ns.db.loot[i]
        if e.t < ended then break end
        e.boss, e.killed = pull.boss, ended
    end
    ns.LootChanged()
end)

---------------------------------------------------------------- window

local WIDTH, ROWS, ROW_H, BEST_ROWS, BEST_H = 740, 14, 18, 8, 16
local BEST_TOP = 112 + ROWS * ROW_H + 10
local win
local rows, offset, shown = {}, 0, {}
local chosen, chosenLink -- item in the lower half
local armed              -- entry waiting for the second right-click
local onlyNight = false  -- list only this raid

local function colourName(name, class)
    local c = RAID_CLASS_COLORS[class or ""]
    return c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name) or name
end

local function entryName(e) return e.link:match("|h%[(.-)%]|h") or itemName(e.id) end

local function filtered()
    local text, out = win.filter:GetText():lower(), {}
    for i = #ns.db.loot, 1, -1 do
        local e = ns.db.loot[i]
        local all = (e.who .. "\n" .. entryName(e) .. "\n" .. (e.boss or "") .. "\n" .. (ns.WINS[e.win] or "no type")):lower()
        if (not onlyNight or e.night and e.night == ns.db.night.id) and (text == "" or all:find(text, 1, true)) then out[#out + 1] = e end
    end
    return out
end

-- "2 main, 1 off", or nil without items.
function ns.WinsText(w)
    if not w then return end
    local out = {}
    for _, k in ipairs({ { "MS", "main" }, { "SR", "reserved" }, { "OS", "off" }, { "other", "other" } }) do
        if w[k[1]] > 0 then out[#out + 1] = w[k[1]] .. " " .. k[2] end
    end
    return table.concat(out, ", ")
end

-- Items per player of this raid, most first. After the raid the last one stays readable.
local function tonight()
    local count, class, order, main = {}, {}, {}, {}
    local night = ns.db.night
    for _, e in ipairs(ns.db.loot) do
        if night.id and e.night == night.id and not ns.NO_WIN[e.win] then
            if not count[e.who] then order[#order + 1] = e.who end
            count[e.who], class[e.who] = (count[e.who] or 0) + 1, e.class
            if e.win == "MS" or e.win == "SR" then main[e.who] = (main[e.who] or 0) + 1 end
        end
    end
    table.sort(order, function(a, b)
        if count[a] ~= count[b] then return count[a] > count[b] end
        return a < b
    end)
    for i, who in ipairs(order) do order[i] = colourName(who, class[who]) .. " " .. count[who] .. (main[who] and " (" .. main[who] .. " main)" or "") end
    local label = night.open and "This raid: " or "Last raid: "
    return #order > 0 and label .. table.concat(order, ", ") or "No items saved this raid."
end

local function postBoss()
    local last
    for i = #ns.db.loot, 1, -1 do
        if ns.db.loot[i].killed then last = ns.db.loot[i] break end
    end
    if not last then ns.Say("No boss loot saved yet.") return end
    local names = {}
    for _, e in ipairs(ns.db.loot) do
        if e.killed == last.killed and e.boss == last.boss then names[#names + 1] = e.who .. " " .. e.link end
    end
    ns.Chat(ns.ChatLines("Loot since " .. last.boss, names))
end

local function postBest()
    if not chosen then ns.Say("Click an item in the list first.") return end
    local list = upgrades(chosen)
    if #list == 0 then ns.Say("Nobody with known gear gains from this item.") return end
    ns.Chat(ns.ChatLines("Best for " .. (chosenLink or select(2, GetItemInfo(chosen)) or itemName(chosen)), gainTexts(list, 5)))
end

local function choose(id, link)
    chosen, chosenLink = id, link
    win.item:SetText(itemName(id))
    ns.RefreshLoot()
end

-- A link, an item id, or (part of) a name.
local function chooseText(text)
    text = text:match("^%s*(.-)%s*$")
    if text == "" or chosen and text == itemName(chosen) then return end
    local id = tonumber(text:match("item:(%d+)") or text:match("^%d+$"))
    if not id then
        local want = text:lower()
        for _, list in ipairs({ TOKENS, ns.ITEMS }) do
            for other in pairs(list) do
                local name = itemName(other):lower()
                if name == want then id = other break end
                if name:find(want, 1, true) and (not id or other < id) then id = other end
            end
            if id then break end
        end
    end
    if id then choose(id, text:match("|c%x+|Hitem:.-|h.-|h|r")) else ns.Say("No item found for \"" .. text .. "\".") end
end

local function drawBest()
    local known = 0
    for _, m in ipairs(ns.roster) do if ns.db.gear[m.guid] then known = known + 1 end end
    local list = chosen and upgrades(chosen) or {}
    for i, fs in ipairs(win.best) do
        local u = list[i]
        fs:SetText(u and string.format("%d. %s  |cff66d973+%.1f%%|r  |cff99a3ad%s: %s%s|r", i, colourName(u.m.name, u.m.class), u.gain * 100, u.role.label,
            TOKENS[chosen] and itemName(u.id) .. ", " or "", u.old and "replaces " .. itemName(u.old) or "empty slot") or "")
    end
    if not chosen then
        win.best[1]:SetText("Click an item above, or type a name or shift-click an item into the field.")
    elseif not TOKENS[chosen] and not ns.ITEMS[chosen] then
        win.best[1]:SetText("This item is not in the item list, so it cannot be compared.")
    elseif #list == 0 then
        win.best[1]:SetText("Nobody with known gear gains from this item.")
    end
    win.note:SetText(string.format("Gear known for %d of %d players. Gain in gear score for %s, without set bonuses and hit caps.", known, #ns.roster, ns.AuditContent().label))
end

function ns.RefreshLoot()
    if not win or not win:IsShown() then return end
    shown = filtered()
    local last = math.max(0, #shown - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
    for i, row in ipairs(rows) do
        local e = shown[i + offset]
        row.entry = e
        row:SetShown(e ~= nil)
        if e then
            row.date:SetText(date("%d %b %H:%M", e.t))
            row.item:SetText((e.link:match("^|c%x+") or "") .. entryName(e) .. "|r")
            row.who:SetText(colourName(e.who, e.class))
            row.how:SetText(e.win and (e.free and "|cff999999" or "") .. ns.WINS[e.win] .. (e.roll and " " .. e.roll or "") or "|cff808080not set|r")
            row.boss:SetText(armed == e and "|cfff26659right-click again to delete|r" or e.boss or "|cff808080" .. (e.zone or "") .. "|r")
        end
    end
    win.empty:SetText(#ns.db.loot == 0 and "Nothing saved yet. Epic items looted inside a raid appear here."
        or #shown == 0 and "Nothing matches the filter." or "")
    win.count:SetText(#shown > ROWS and string.format("%d-%d of %d, scroll for more", offset + 1, offset + ROWS, #shown) or "")
    win.tonight:SetText(tonight())
    drawBest()
end

local function rowClick(row, button)
    local e = row.entry
    if not e then return end
    if button == "RightButton" then
        if ns.set.lootConfirm == "never" or armed == e then
            for i, other in ipairs(ns.db.loot) do if other == e then table.remove(ns.db.loot, i) break end end
            armed = nil
            ns.LootChanged()
        else
            armed = e
            C_Timer.After(3, function() if armed == e then armed = nil ns.RefreshLoot() end end)
        end
        ns.RefreshLoot()
    elseif IsShiftKeyDown() then
        if not ChatEdit_InsertLink(e.link) and not win.item:HasFocus() then ChatFrame_OpenChat(e.link) end
    else
        choose(e.id, e.link)
    end
end

local function rowTooltip(row)
    if not row.entry then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(row.entry.link:match("|H(item:.-)|h"))
    local e = row.entry
    if e.rolls then GameTooltip:AddLine("Rolls: " .. e.rolls:gsub(",", ", "), 0.4, 0.75, 0.95, true) end
    if e.first then GameTooltip:AddLine("First looted by " .. e.first, 0.4, 0.75, 0.95) end
    if e.by then GameTooltip:AddLine("Given by " .. e.by, 0.4, 0.75, 0.95) end
    if e.free then GameTooltip:AddLine("Does not count as a win", 0.4, 0.75, 0.95) end
    GameTooltip:AddLine("Click: who gains most. Shift-click: link in chat.", 0.6, 0.6, 0.6)
    GameTooltip:AddLine(ns.set.lootConfirm ~= "never" and "Right-click twice: delete this entry." or "Right-click: delete this entry.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local COLUMNS = { { "date", "Date", 2, 86 }, { "item", "Item", 92, 200 }, { "who", "Player", 296, 82 }, { "how", "Won with", 382, 90 }, { "boss", "Last boss", 476, 118 } }

local function newRow(i)
    local row = CreateFrame("Button", nil, win)
    row:SetSize(WIDTH - 36, ROW_H)
    row:SetPoint("TOPLEFT", 10, -112 - (i - 1) * ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local bg = ns.Fill(row, "BACKGROUND", 1, 1, 1, i % 2 == 0 and 0.04 or 0)
    bg:SetAllPoints()
    for _, col in ipairs(COLUMNS) do
        local fs = ns.Text(row, 11)
        fs:SetPoint("LEFT", col[3], 0)
        fs:SetWidth(col[4])
        row[col[1]] = fs
    end
    row.date:SetTextColor(0.6, 0.66, 0.72)
    local change = ns.TextButton(row, "Change", 52, function(b) if row.entry then ns.EditOwner(row.entry, b) end end)
    change:SetHeight(ROW_H - 2)
    change:SetPoint("RIGHT", -1, 0)
    local again = ns.TextButton(row, "Reroll", 50, function() if row.entry then ns.RerollEntry(row.entry) end end)
    again:SetHeight(ROW_H - 2)
    again:SetPoint("RIGHT", -56, 0)
    row:SetScript("OnClick", rowClick)
    row:SetScript("OnEnter", rowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function label(text, x, y, size)
    local fs = ns.Text(win, size or 11)
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetTextColor(0.6, 0.7, 0.8)
    fs:SetText(text)
    return fs
end

local function create()
    win = ns.Window("CrusaderRaidToolsLoot", "Loot history", WIDTH, BEST_TOP + 34 + BEST_ROWS * BEST_H + 26)
    label("Filter", 12, -39)
    win.filter = ns.EditBox(win, 150)
    win.filter:SetPoint("TOPLEFT", 50, -35)
    win.filter:SetScript("OnTextChanged", function() offset = 0 ns.RefreshLoot() end)
    win.filter:SetScript("OnEnterPressed", function() win.filter:ClearFocus() end)
    win.count = label("", 206, -39)
    ns.TextButton(win, "Post last boss", 110, postBoss):SetPoint("TOPRIGHT", -10, -35)
    local nightOnly
    nightOnly = ns.TextButton(win, "All raids", 80, function()
        onlyNight, offset = not onlyNight, 0
        nightOnly.text:SetText(onlyNight and "This raid" or "All raids")
        ns.RefreshLoot()
    end)
    nightOnly:SetPoint("TOPRIGHT", -124, -35)
    ns.TextButton(win, "Rolls page", 80, function() ns.ShowReserves() end):SetPoint("TOPRIGHT", -208, -35)
    ns.TextButton(win, "Roll from bags", 96, function() ns.ShowBagLoot() end):SetPoint("TOPRIGHT", -292, -35)
    win.tonight = ns.Text(win, 11)
    win.tonight:SetPoint("TOPLEFT", 12, -62)
    win.tonight:SetSize(WIDTH - 24, 28)
    win.tonight:SetJustifyV("TOP")
    win.tonight:SetWordWrap(true)
    for _, col in ipairs(COLUMNS) do label(col[2], 10 + col[3], -96, 10) end
    for i = 1, ROWS do rows[i] = newRow(i) end
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", WIDTH - 22, -112)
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
        ns.RefreshLoot()
    end)
    win.empty = label("", 12, -116)

    local line = ns.Fill(win, "ARTWORK", 0.2, 0.23, 0.28, 1)
    line:SetPoint("TOPLEFT", 10, -BEST_TOP + 4)
    line:SetSize(WIDTH - 20, 1)
    label("Who gains most from", 12, -BEST_TOP - 8)
    local field = ns.EditBox(win, 300)
    win.item = field
    field:SetPoint("TOPLEFT", 130, -BEST_TOP - 4)
    field:SetScript("OnEnterPressed", function() chooseText(field:GetText()) field:ClearFocus() end)
    field:SetScript("OnEditFocusGained", function() field:HighlightText() end)
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if link and win:IsShown() and field:HasFocus() then chooseText(link) field:ClearFocus() end
    end)
    ns.TextButton(win, "Post top 5", 110, postBest):SetPoint("TOPRIGHT", -10, -BEST_TOP - 4)
    win.best = {}
    for i = 1, BEST_ROWS do
        win.best[i] = ns.Text(win, 11)
        win.best[i]:SetPoint("TOPLEFT", 12, -BEST_TOP - 32 - (i - 1) * BEST_H)
        win.best[i]:SetWidth(WIDTH - 24)
    end
    win.note = label("", 12, 0, 10)
    win.note:ClearAllPoints()
    win.note:SetPoint("BOTTOMLEFT", 12, 8)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        ns.RefreshLoot()
    end)
end

function ns.ShowLoot()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    ns.RefreshLoot()
end
ns.Feature("loot")
ns.Command("loot", function() ns.ShowLoot() end)

-- Gear of more players becomes known while the window is open.
local tick = 0
ns.Every(function()
    tick = tick + 1
    if tick % 5 == 0 and win and win:IsShown() and not InCombatLockdown() then drawBest() end
end)
