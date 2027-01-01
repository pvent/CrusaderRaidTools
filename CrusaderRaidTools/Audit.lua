-- Prep audit: how well gear, enchants and gems fit the raid content. No windows here, see AuditWindow.lua.
--
-- An item is worth the sum of its stats times what each stat does for the role. Every slot is then compared
-- with the best item that was available BEFORE the chosen content, so 100% means "as good as you can be on
-- the first night". Item level is never used, which is why a crafted belt can beat a newer drop.
local _, ns = ...
ns.Feature()

local KEEP_GEAR = 14 * 24 * 3600 -- forget inspected gear after two weeks
local KEEP_SETS = 45 * 24 * 3600 -- gear per role, to judge off-spec rolls

---------------------------------------------------------------- content

-- ref: newest stage of items to compare with (see tools/build_item_data.py).
-- good: share of the best enchant that still counts as fine. gem: worth of an uncommon (green) gem.
ns.CONTENT = {
    { key = "T4", label = "T4: Kara, Gruul, Mag", ref = 0, good = 0.60, gem = 0.85, maps = { 532, 565, 544 } },
    { key = "T5", label = "T5: SSC, Tempest Keep", ref = 1, good = 0.75, gem = 0.70, maps = { 548, 550 } },
    { key = "ZA", label = "Zul'Aman", ref = 1, good = 0.75, gem = 0.70, maps = { 568 } },
    { key = "T6", label = "T6: Hyjal, Black Temple", ref = 2, good = 0.85, gem = 0.55, maps = { 534, 564 } },
    { key = "SWP", label = "Sunwell Plateau", ref = 4, good = 0.85, gem = 0.50, maps = { 580 } },
}
local byContent, byMap = {}, {}
for _, c in ipairs(ns.CONTENT) do
    byContent[c.key] = c
    for _, map in ipairs(c.maps) do byMap[map] = c end
end

-- The chosen content, or the raid we are in, or the last raid we were in. Second value says which.
function ns.AuditContent()
    local inside, kind = IsInInstance()
    local here = inside and kind == "raid" and byMap[select(8, GetInstanceInfo())]
    if here then ns.db.lastRaid = here.key end
    local chosen = byContent[ns.set.auditContent]
    if chosen then return chosen, "chosen" end
    if here then return here, "this raid" end
    local last = byContent[ns.db.lastRaid]
    if last then return last, "last raid" end
    return ns.CONTENT[1], "no raid yet"
end

---------------------------------------------------------------- roles

-- Stat letters: T strength, A agility, M stamina, I intellect, R spirit, P spell damage, H healing,
-- a f r h n d arcane/fire/frost/holy/nature/shadow damage, m mana per 5, i c s spell hit/crit/haste,
-- W attack power, G ranged attack power, e C E hit/crit/haste, N armour penetration, X expertise, K armour,
-- D defense, B block, V block value, O dodge, Y parry, Z resilience, F feral attack power, Q weapon damage per second.
-- The numbers follow the wowsims defaults; hit and the healer weights are common community values.
local ROLES = {
    ARMS = { label = "Arms", kind = "melee", style = "2h", w = { T = 2.2, A = 1.4, W = 1, X = 3.2, e = 1.8, C = 1.85, E = 1.9, N = 0.5, Q = 7, M = 0.1 } },
    FURY = { label = "Fury", kind = "melee", style = "dw", w = { T = 2.2, A = 1.4, W = 1, X = 3.3, e = 1.8, C = 1.85, E = 2.1, N = 0.5, Q = 5, M = 0.1 } },
    PROTW = { label = "Prot", kind = "tank", style = "shield", w = { K = 0.05, M = 1, T = 0.33, A = 0.6, W = 0.06, X = 0.67, e = 0.67, C = 0.28, E = 0.21,
        N = 0.02, B = 0.35, V = 0.59, O = 0.7, Y = 0.58, D = 0.8, Q = 0.4 } },
    RET = { label = "Ret", kind = "melee", style = "2h", w = { T = 2.42, A = 1.88, W = 1, C = 1.98, X = 4, E = 2.8, e = 2.2, N = 0.24, P = 0.35, h = 0.35, Q = 7, M = 0.1 } },
    PROTP = { label = "Prot", kind = "tank", style = "shield", w = { K = 0.05, M = 1, T = 0.2, A = 0.55, X = 0.4, e = 0.3, P = 0.6, h = 0.6, i = 0.4, I = 0.2,
        B = 0.45, V = 0.45, O = 0.7, Y = 0.58, D = 0.85 } },
    HPAL = { label = "Holy", kind = "heal", style = "caster", w = { H = 1, I = 1.4, c = 1.1, m = 2, s = 0.5, M = 0.1 } },
    DISC = { label = "Disc", kind = "heal", style = "caster", w = { H = 1, I = 0.9, R = 0.7, m = 2.3, c = 0.3, s = 0.5, M = 0.1 } },
    HOLY = { label = "Holy", kind = "heal", style = "caster", w = { H = 1, I = 0.8, R = 0.9, m = 2.2, c = 0.3, s = 0.5, M = 0.1 } },
    SHADOW = { label = "Shadow", kind = "caster", style = "caster", w = { P = 1, d = 1, i = 1.2, I = 0.15, R = 0.11, c = 0.3, s = 1, M = 0.1 } },
    CAT = { label = "Cat", kind = "melee", style = "2h", w = { T = 2.27, A = 3.2, W = 1, F = 1, e = 2.6, C = 2.3, E = 1.36, N = 0.47, X = 3.2, M = 0.1 } },
    BEAR = { label = "Bear", kind = "tank", style = "2h", w = { K = 0.3, M = 3, T = 1.2, A = 4, W = 0.5, F = 0.5, X = 4, e = 2, C = 0.8, E = 0.8, N = 0.2,
        D = 2.2, O = 1.9, Z = 1.5 } },
    BALANCE = { label = "Balance", kind = "caster", style = "caster", w = { P = 1, a = 0.9, n = 0.1, i = 1.2, I = 0.54, R = 0.1, c = 0.84, s = 1.1, M = 0.1 } },
    TREE = { label = "Resto", kind = "heal", style = "caster", w = { H = 1, R = 0.9, I = 0.6, m = 2.1, s = 0.5, c = 0.1, M = 0.1 } },
    ELE = { label = "Elemental", kind = "caster", style = "caster", w = { P = 1, n = 1, i = 1.2, I = 0.33, c = 0.78, s = 1.15, m = 0.1, M = 0.1 } },
    ENH = { label = "Enhance", kind = "melee", style = "dw", w = { T = 2.2, A = 1.32, W = 1, e = 1.67, C = 1.36, E = 1.94, N = 0.28, X = 2.87, I = 0.08, P = 0.3, Q = 5, M = 0.1 } },
    RSHAM = { label = "Resto", kind = "heal", style = "caster", w = { H = 1, I = 0.8, m = 2.5, c = 0.5, s = 0.8, M = 0.1 } },
    ARCANE = { label = "Arcane", kind = "caster", style = "caster", w = { P = 1, a = 0.8, r = 0.2, i = 1.1, I = 1.1, R = 0.7, c = 0.75, s = 0.85, m = 0.6, M = 0.1 } },
    FIRE = { label = "Fire", kind = "caster", style = "caster", w = { P = 1, f = 0.95, i = 1.2, I = 0.3, R = 0.05, c = 0.8, s = 1, M = 0.1 } },
    FROST = { label = "Frost", kind = "caster", style = "caster", w = { P = 1, r = 0.95, i = 1.1, I = 0.35, R = 0.05, c = 0.65, s = 1.1, M = 0.1 } },
    LOCK = { label = "Warlock", kind = "caster", style = "caster", w = { P = 1, d = 0.95, f = 0.1, i = 1.2, I = 0.3, R = 0.1, c = 0.8, s = 1.1, M = 0.15 } },
    HUNT = { label = "Hunter", kind = "ranged", style = "any", w = { A = 2.5, G = 1, T = 0.1, e = 1.6, C = 2, E = 1.6, N = 0.4, I = 0.1, M = 0.1, Q = 6 } },
    ROGUE = { label = "Rogue", kind = "melee", style = "dw", w = { A = 2.2, T = 1.1, W = 1, e = 2.4, C = 1.75, E = 2.2, N = 0.44, X = 3.1, Q = 5, M = 0.1 } },
}
for key, role in pairs(ROLES) do role.key = key end
ns.ROLES = ROLES

-- Roles per class in talent tab order; the ones after the third are other choices.
local CLASS_ROLES = {
    WARRIOR = { "ARMS", "FURY", "PROTW" }, PALADIN = { "HPAL", "PROTP", "RET" }, PRIEST = { "DISC", "HOLY", "SHADOW" },
    DRUID = { "BALANCE", "CAT", "TREE", "BEAR" }, SHAMAN = { "ELE", "ENH", "RSHAM" }, MAGE = { "ARCANE", "FIRE", "FROST" },
    WARLOCK = { "LOCK" }, HUNTER = { "HUNT" }, ROGUE = { "ROGUE" },
}

---------------------------------------------------------------- what a class can wear

local CLASS_BIT = { DRUID = 1, HUNTER = 2, MAGE = 4, PALADIN = 8, PRIEST = 16, ROGUE = 32, SHAMAN = 64, WARLOCK = 128, WARRIOR = 256 }
local ARMOUR = { DRUID = 2, ROGUE = 2, HUNTER = 3, SHAMAN = 3, PALADIN = 4, WARRIOR = 4 } -- heaviest type, others cloth
-- 1 axe, 2 dagger, 3 fist, 4 mace, 5 held in off hand, 6 polearm, 7 shield, 8 staff, 9 sword
local WEAPONS = { DRUID = "23458", HUNTER = "123689", MAGE = "2589", PALADIN = "145679", PRIEST = "2458", ROGUE = "2349",
    SHAMAN = "1234578", WARLOCK = "2589", WARRIOR = "12346789" }
local NO_TWO_HAND = { ROGUE = true }
-- 1 bow, 2 crossbow, 3 gun, 6 thrown, 8 wand. Relics have no stats to compare.
local RANGED = { HUNTER = "123", WARRIOR = "1236", ROGUE = "1236", MAGE = "8", PRIEST = "8", WARLOCK = "8" }

local NECK, BACK, FINGER, TRINKET, WEAPON, WAND_OR_BOW = 2, 4, 11, 12, 13, 14
local OFF_HAND, SHIELD, TWO_HAND = 5, 7, 4

local function canUse(it, class)
    if it.classes > 0 and bit.band(it.classes, CLASS_BIT[class]) == 0 then return false end
    if it.slot == WEAPON then
        return WEAPONS[class]:find(it.kind, 1, true) ~= nil and not (it.hand == TWO_HAND and NO_TWO_HAND[class])
    elseif it.slot == WAND_OR_BOW then
        return RANGED[class] ~= nil and RANGED[class]:find(it.kind, 1, true) ~= nil
    elseif it.slot == NECK or it.slot == BACK or it.slot == FINGER or it.slot == TRINKET then
        return true
    end
    return it.kind <= (ARMOUR[class] or 1)
end

---------------------------------------------------------------- items

local function parse(id, text)
    local slot, kind, hand, classes, stage, crafted, sockets, stats, name =
        text:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+);(%a*);([^;]*);(.*)$")
    return { id = id, slot = tonumber(slot), kind = tonumber(kind), hand = tonumber(hand), classes = tonumber(classes),
        stage = tonumber(stage), crafted = crafted == "1", sockets = sockets, stats = stats, name = name }
end

-- For items that are not in ItemData.lua, such as "of the Eagle" ones, ask the client.
local CLIENT_STATS = {
    STRENGTH = "T", AGILITY = "A", STAMINA = "M", INTELLECT = "I", SPIRIT = "R", SPELL_POWER = "PH", SPELL_DAMAGE_DONE = "P",
    SPELL_HEALING_DONE = "H", POWER_REGEN0 = "m", MANA_REGENERATION = "m", HIT_SPELL_RATING = "i", CRIT_SPELL_RATING = "c",
    HASTE_SPELL_RATING = "s", ATTACK_POWER = "WG", RANGED_ATTACK_POWER = "G", HIT_RATING = "e", HIT_MELEE_RATING = "e",
    CRIT_RATING = "C", CRIT_MELEE_RATING = "C", HASTE_RATING = "E", EXPERTISE_RATING = "X", DEFENSE_SKILL_RATING = "D",
    BLOCK_RATING = "B", BLOCK_VALUE = "V", DODGE_RATING = "O", PARRY_RATING = "Y", RESILIENCE_RATING = "Z",
    FERAL_ATTACK_POWER = "F", DAMAGE_PER_SECOND = "Q",
}
local function fromClient(id, record)
    local link = "item:" .. record
    local name = GetItemInfo(link)
    local raw = name and GetItemStats and GetItemStats(link)
    if not raw then return end
    local out, sockets = {}, ""
    for key, value in pairs(raw) do
        local socket = key:match("^EMPTY_SOCKET_(%u)")
        if socket then sockets = sockets .. socket:rep(value) end
        local letters = CLIENT_STATS[key:match("^ITEM_MOD_(.-)_SHORT$") or ""] or key == "RESISTANCE0_NAME" and "K"
        for letter in (letters or ""):gmatch(".") do out[#out + 1] = letter .. string.format("%.1f", value) end
    end
    local where = select(4, GetItemInfoInstant(id))
    local kind = where == "INVTYPE_SHIELD" and SHIELD or where == "INVTYPE_HOLDABLE" and OFF_HAND or 0
    return { id = id, slot = 0, kind = kind, hand = where == "INVTYPE_2HWEAPON" and TWO_HAND or 0, classes = 0, stage = 0,
        sockets = sockets, stats = table.concat(out), name = name, foreign = true }
end

local parsed, all = {}, nil
local function everyItem()
    if not all then
        all = {}
        for id, text in pairs(ns.ITEMS) do
            local it = parse(id, text)
            -- PvP gear is not what a raid should be measured against.
            if it.stage <= 5 and not it.stats:find("Z") then all[#all + 1] = it end
        end
    end
    return all
end

local function item(record)
    local id = tonumber(record:match("^%d+"))
    local key = ns.ITEMS[id] and id or record
    if parsed[key] == nil then parsed[key] = ns.ITEMS[id] and parse(id, ns.ITEMS[id]) or fromClient(id, record) end
    return parsed[key], id
end

local function worth(stats, role, noDps)
    local sum = 0
    for letter, value in stats:gmatch("(%a)([%d%.]+)") do
        local weight = role.w[letter]
        if weight and not (noDps and letter == "Q") then sum = sum + weight * value end
    end
    return sum
end

-- Best cut of an ordinary rare gem for the role; the yardstick for sockets and gems.
local function gemUnit(role)
    if role.gem then return role.gem end
    role.gem = 1
    for _, text in pairs(ns.GEMS) do
        local colour, quality, unique, stats = text:match("^(%a),(%d),(%d);([^;]*)")
        if colour ~= "M" and quality == "3" and unique == "0" then role.gem = math.max(role.gem, worth(stats, role)) end
    end
    return role.gem
end

-- An empty socket is a problem for the gem check, so here it always counts as filled.
local function itemWorth(it, role, offHand)
    -- Hunters hit with the bow, everyone else with the weapon in hand.
    local noDps = it.slot == WAND_OR_BOW and role.kind ~= "ranged" or it.slot == WEAPON and role.kind == "ranged"
    local sum = worth(it.stats, role, noDps)
    if offHand and not noDps then -- off-hand weapons do half damage
        local dps = tonumber(it.stats:match("Q([%d%.]+)") or 0)
        sum = sum - dps * (role.w.Q or 0) / 2
    end
    for socket in it.sockets:gmatch("%a") do sum = sum + gemUnit(role) * (socket == "M" and 2 or 0.9) end
    return sum
end

---------------------------------------------------------------- the best items up to a stage

local function keepBest(list, it, score)
    if not list[1] or score > list[1].score then
        list[1], list[2] = { it = it, score = score }, list[1]
    elseif not list[2] or score > list[2].score then
        list[2] = { it = it, score = score }
    end
end

-- best[stage][group] = the two best items; weapons are grouped by hand.
local bestOf = {}
local function best(role, class)
    local key = role.key .. class
    if bestOf[key] then return bestOf[key] end
    local out = {}
    for stage = 0, 5 do out[stage] = {} end
    for _, it in ipairs(everyItem()) do
        if canUse(it, class) then
            local groups = { it.slot }
            if it.slot == WEAPON then
                if it.hand == TWO_HAND then groups = { "two" }
                elseif it.kind == SHIELD then groups = { "shield" }
                elseif it.kind == OFF_HAND then groups = { "held" }
                elseif it.hand == 3 then groups = { "off" }
                elseif it.hand == 1 then groups = { "main" }
                else groups = { "main", "off" } end
            end
            for _, group in ipairs(groups) do
                local score = itemWorth(it, role, group == "off")
                for stage = it.stage, 5 do
                    out[stage][group] = out[stage][group] or {}
                    keepBest(out[stage][group], it, score)
                end
            end
        end
    end
    bestOf[key] = out
    return out
end

local EMPTY = {}
local function top(list, n) return list and list[n or 1] or EMPTY end

-- Best weapons for the way the player fights. A staff is compared with staves and one-handers alike.
local function bestWeapons(tops, role, dual)
    local main, off, two = top(tops.main), top(tops.off), top(tops.two)
    local shield, held = top(tops.shield), top(tops.held)
    local function pair(a, b) return { score = (a.score or 0) + (b.score or 0), a.it, b.it } end
    local options = {}
    if role.style == "shield" then options = { pair(main, shield) }
    elseif role.style == "caster" then
        options = { pair(main, (held.score or 0) > (shield.score or 0) and held or shield), pair(two, EMPTY) }
    elseif role.style == "2h" then options = { pair(two, EMPTY) }
    elseif role.style == "dw" then options = { dual and pair(main, off) or pair(two, EMPTY) }
    else options = { pair(two, EMPTY), pair(main, off) } end
    table.sort(options, function(a, b) return a.score > b.score end)
    return options[1]
end

---------------------------------------------------------------- slots

-- slot: the game's slot number; best: group in the tables above; ench: list of enchants for that slot.
ns.AUDIT_SLOTS = {
    { slot = 1, best = 1, label = "Head", ench = { 3001, 3002, 3003, 2999, 3004, 3096 } },
    { slot = 2, best = 2, label = "Neck" },
    { slot = 3, best = 3, label = "Shoulder", short = "Should", ench = { 2982, 2995, 2986, 2997, 2978, 2991, 2980, 2993, 2604, 2605, 2606, 2715, 2721, 2717, 2716 } },
    { slot = 15, best = 4, label = "Back", ench = { 368, 2622, 2648, 2662, 2621 } },
    { slot = 5, best = 5, label = "Chest", ench = { 2661, 2659, 3150, 1144, 1950 } },
    { slot = 9, best = 6, label = "Wrist", ench = { 2647, 1593, 2650, 2617, 2649, 2648, 369, 2679, 1891 } },
    { slot = 10, best = 7, label = "Hands", ench = { 2937, 2322, 684, 1594, 2564, 2613, 2935, 2934 } },
    { slot = 6, best = 8, label = "Waist" },
    { slot = 7, best = 9, label = "Legs", ench = { 2748, 2746, 3012, 3013 } },
    { slot = 8, best = 10, label = "Feet", ench = { 2939, 2657, 2658, 2940, 2656, 2649 } },
    { slot = 11, pair = 12, best = 11, label = "Ring 1" },
    { slot = 12, pair = 11, best = 11, label = "Ring 2" },
    { slot = 13, pair = 14, best = 12, label = "Trinket 1", short = "Trink 1" },
    { slot = 14, pair = 13, best = 12, label = "Trinket 2", short = "Trink 2" },
    { slot = 16, label = "Weapon", ench = { 2669, 2671, 2672, 2343, 2673, 3225, 3222, 2668, 2666, 963 } },
    { slot = 17, label = "Off hand", short = "Off", ench = { 2673, 3225, 3222, 2668, 963 } },
    { slot = 18, best = 14, label = "Ranged", ench = { 2724, 2723 } },
}
local TWO_HAND_ENCHANTS = { 2669, 2671, 2672, 2343, 2673, 3225, 2670, 2667 }
local SHIELD_ENCHANTS = { 2654, 1071, 2655, 2653 }

-- Average worth of enchants that work by chance, and of those whose use is not a stat.
local PROCS = { [2673] = "A45E12", [3225] = "N330", [1900] = "T30", [963] = "W15", [2674] = "m9H20", [2613] = "M15", [2723] = "Q4", [2724] = "C28" }
local MELEE_PROCS = { [2673] = true, [3225] = true, [1900] = true } -- never trigger on a hunter's shots
-- The big weapon enchants: not weak just because another one is better for the role.
local STRONG = { [2669] = true, [2670] = true, [2667] = true, [2671] = true, [2672] = true, [2343] = true, [2673] = true, [3225] = true }
local USEFUL = { [2939] = true, [2940] = true, [2621] = true } -- run speed, less threat

-- Is the enchant fine for this content? Returns its share of the best one, 1 when there is nothing to compare, and the best one.
local function enchantShare(id, options, role)
    if USEFUL[id] and not (id == 2621 and role.kind == "tank") then return 1 end
    local function value(e)
        if role.kind == "ranged" and MELEE_PROCS[e] then return 0 end
        local text = PROCS[e] or ns.ENCHANTS[e] and ns.ENCHANTS[e]:match("^([^;]*)")
        return text and worth(text, role)
    end
    local high, top = 0, nil
    for _, e in ipairs(options) do
        local v = value(e) or 0
        if v > high then high, top = v, e end
    end
    local mine = value(id)
    if not mine then return nil, top end -- not in the list, so not judged
    -- Casters gain nothing from a cloak enchant beyond a little stamina; do not call that weak.
    if high < gemUnit(role) / 4 then return 1 end
    return math.min(1, mine / high), top
end

local METAS = { -- useful for: c caster, h healer, m melee and ranged, t tank
    [25897] = "h", [25899] = "m", [34220] = "ch", [25890] = "ch", [35503] = "c", [25895] = "m", [35501] = "t", [32641] = "c",
    [25901] = "ch", [25893] = "ch", [32640] = "m", [25896] = "t", [32409] = "m", [25894] = "m", [28557] = "c", [28556] = "m",
    [25898] = "t", [32410] = "m",
}
local KIND_LETTER = { caster = "c", heal = "h", melee = "m", ranged = "m", tank = "t" }

-- Score from 0 to 1 and what is wrong, if anything.
local function gemScore(id, role, content)
    local text = ns.GEMS[id]
    if not text then return 0.5, "unknown gem" end
    local colour, quality, _, stats = text:match("^(%a),(%d),(%d);([^;]*)")
    if colour == "M" then
        if METAS[id] and METAS[id]:find(KIND_LETTER[role.kind], 1, true) then return 1 end
        return 0.5, "meta for another role"
    end
    quality = tonumber(quality)
    if worth(stats, role) < gemUnit(role) * 0.2 then return 0.3, "wrong stats" end
    if quality >= 3 then return 1 end
    if quality == 2 then return content.gem, content.gem < 0.75 and "uncommon gem" or nil end
    return 0.4, "vendor gem"
end

function ns.ItemName(id)
    local text = ns.ITEMS[id] or ns.GEMS[id]
    return GetItemInfo(id) or text and text:match("([^;]*)$") or ns.TOKENS[id] and ns.TOKENS[id].name or ("item " .. id)
end

function ns.EnchantName(id)
    return ns.ENCHANTS[id] and ns.ENCHANTS[id]:match("^[^;]*;(.*)$") or "enchant " .. id
end

---------------------------------------------------------------- one player

local function fields(record)
    local out = {}
    for value in (record .. ":"):gmatch("([^:]*):") do out[#out + 1] = tonumber(value) or 0 end
    return out[1], out[2] or 0, { out[3] or 0, out[4] or 0, out[5] or 0, out[6] or 0 }
end

-- Last content for which this slot still reaches 95% of the best item.
local function lastsUntil(score, reference)
    local last
    for _, c in ipairs(ns.CONTENT) do
        local need = reference(c.ref)
        if need > 0 and score >= need * 0.95 then last = c end
    end
    return last
end

-- An inspect can leave slots out. A slot counts as empty only after several looks (see ns.ReadGear).
local LOOKS = 3
local function knownEmpty(g, slot) return g.miss ~= nil and (g.miss[slot] or 0) >= LOOKS end

-- strict: slots that were never seen are left out of the score instead of counting as empty.
local function gearCheck(g, role, content, strict)
    local tables = best(role, g.class)
    local tops = tables[content.ref]
    local cells, sum, need = {}, 0, 0
    local function score(slot, offHand)
        local it = g.items[slot] and item(g.items[slot])
        return it and itemWorth(it, role, offHand) or 0, it
    end
    local function cell(i, mine, reference, it, refItem, refItem2)
        -- Item data not loaded, or caught without a weapon (disarmed, swapping): not seen is not the same as bad.
        local slot = ns.AUDIT_SLOTS[i].slot
        local half = slot == 16 and it and it.hand ~= TWO_HAND and not g.items[17] -- an off hand may be missing
        if not it and (g.items[slot] or slot == 16) or strict and (not it and not knownEmpty(g, slot) or half and not knownEmpty(g, 17)) then
            cells[i] = { unseen = true, ref = refItem, ref2 = refItem2 }
            return
        end
        cells[i] = { share = reference > 0 and mine / reference or 1, it = it, ref = refItem, ref2 = refItem2, empty = not it }
        -- One lucky slot should not hide weak ones.
        sum, need = sum + math.min(mine, reference * 1.35), need + reference
    end
    for i, s in ipairs(ns.AUDIT_SLOTS) do
        if s.slot == 16 then
            local main, a = score(16)
            local off, b = score(17, not (g.items[17] and (item(g.items[17]) or EMPTY).kind == SHIELD))
            local dual = not (a and a.hand == TWO_HAND)
            local reference = bestWeapons(tops, role, dual)
            cell(i, main + off, reference.score, a, reference[1], reference[2])
            cells[i].last = lastsUntil(main + off, function(ref) return bestWeapons(tables[ref], role, dual).score end)
        elseif s.slot == 17 then
            cells[i] = { with = i - 1, it = select(2, score(17)) }
        elseif s.best and tops[s.best] then
            local mine, it = score(s.slot)
            -- The better ring is compared with the best ring, the other one with the second best.
            local n = 1
            if s.pair then
                local other = score(s.pair)
                if other > mine or other == mine and s.pair < s.slot then n = 2 end
            end
            local reference = top(tops[s.best], n)
            if (reference.score or 0) > 0 then
                cell(i, mine, reference.score, it, reference.it)
                cells[i].last = lastsUntil(mine, function(ref) return top(tables[ref][s.best], n).score or 0 end)
            end
        end
    end
    return need > 0 and sum / need or 0, cells
end

-- For the loot window. ns.GearCheck(g, role, content) returns the gear share; g = { class, items = { [slot] = "id:enchant:gem..." } }.
ns.Item, ns.CanUse, ns.GearCheck, ns.EveryItem, ns.CLASS_ROLES = item, canUse, gearCheck, everyItem, CLASS_ROLES

-- One item against the best of its kind before this content, for when the rest of the gear is not known.
function ns.ItemShare(it, role, class, content)
    local group = it.slot
    if group == WEAPON then
        group = it.hand == TWO_HAND and "two" or it.kind == SHIELD and "shield" or it.kind == OFF_HAND and "held" or it.hand == 3 and "off" or "main"
    end
    local high = top(best(role, class)[content.ref][group]).score or 0
    return high > 0 and itemWorth(it, role, group == "off") / high or 0
end

local function enchantCheck(g, role, content)
    local cells, sum, count = {}, 0, 0
    for i, s in ipairs(ns.AUDIT_SLOTS) do
        local record = g.items[s.slot]
        local it = record and item(record)
        local options = s.ench
        if s.slot == 16 and it and it.hand == TWO_HAND then options = TWO_HAND_ENCHANTS end
        if s.slot == 17 then
            options = it and (it.kind == SHIELD and SHIELD_ENCHANTS or it.kind ~= OFF_HAND and options) or nil
        elseif s.slot == 18 and role.kind ~= "ranged" then
            options = nil
        end
        if options and record then
            local _, id = fields(record)
            local share, top = enchantShare(id, options, role)
            local c = { id = id, best = top, share = share }
            if id == 0 then
                c.state, c.score = "missing", 0
            else
                if share == nil then c.state, c.score = "unknown", 0.7
                elseif share >= content.good then c.state, c.score = "good", 1
                elseif STRONG[id] and share >= 0.6 then c.state, c.score = "fine", share
                else c.state, c.score = "weak", math.max(0.3, share) end
            end
            cells[i], sum, count = c, sum + c.score, count + 1
        end
    end
    return count > 0 and sum / count or nil, cells
end

local function gemCheck(g, role, content)
    local cells, sum, count = {}, 0, 0
    for i, s in ipairs(ns.AUDIT_SLOTS) do
        local record = g.items[s.slot]
        local it = record and item(record)
        if it then
            local _, _, gems = fields(record)
            local c = { filled = 0, total = #it.sockets, gems = {}, list = {}, score = 0 } -- list: every socket in order, also empty ones
            for n, id in ipairs(gems) do
                if id > 0 then
                    local score, problem = gemScore(id, role, content)
                    c.filled, c.score = c.filled + 1, c.score + score
                    c.gems[#c.gems + 1] = { id = id, problem = problem }
                    c.list[#c.list + 1] = c.gems[#c.gems]
                    c.weak = c.weak or problem ~= nil
                elseif n <= #it.sockets then
                    c.list[#c.list + 1] = { socket = it.sockets:sub(n, n) }
                end
            end
            c.total = math.max(c.total, c.filled)
            if c.total > 0 then cells[i], sum, count = c, sum + c.score, count + c.total end
        end
    end
    return count > 0 and sum / count or nil, cells, count
end

-- Raid bosses must not land critical hits on a tank: 5.6% has to come from defense and resilience.
-- Full defensive talents are assumed (20 defense skill, or 3% for bears).
local function critGap(g, role)
    if role.kind ~= "tank" then return end
    local defense, resilience = 0, 0
    local function add(stats)
        defense = defense + (tonumber(stats:match("D([%d%.]+)")) or 0)
        resilience = resilience + (tonumber(stats:match("Z([%d%.]+)")) or 0)
    end
    for slot, record in pairs(g.items) do
        local it = slot ~= 13 and slot ~= 14 and item(record)
        if it then add(it.stats) end
        -- On-use bonuses are averaged into trinkets, but defense there is always a fixed bonus.
        local trinket = (slot == 13 or slot == 14) and item(record)
        if trinket then add(trinket.stats) end
        local _, enchant, gems = fields(record)
        if ns.ENCHANTS[enchant] then add(ns.ENCHANTS[enchant]:match("^[^;]*")) end
        for _, gem in ipairs(gems) do
            if ns.GEMS[gem] then add(ns.GEMS[gem]:match("^[^;]*;([^;]*)")) end
        end
    end
    local need = role.key == "BEAR" and 2.6 or 4.8
    local have = math.floor(defense / 2.3654) * 0.04 + resilience / 39.42
    if have < need then return math.ceil((need - have) / 0.04 * 2.3654) end
end

local function weigh(gear, enchants, gems)
    local sum, weight = gear * 0.65, 0.65
    if enchants then sum, weight = sum + enchants * 0.2, weight + 0.2 end
    if gems then sum, weight = sum + gems * 0.15, weight + 0.15 end
    return sum / weight
end

-- From "can carry" to "has to be carried".
ns.VERDICTS = {
    { from = 1, label = "Carries", r = 0.31, g = 0.76, b = 0.97 },
    { from = 0.90, label = "Solid", r = 0.4, g = 0.85, b = 0.45 },
    { from = 0.78, label = "Needs work", r = 0.95, g = 0.8, b = 0.35 },
    { from = 0, label = "Carried", r = 0.95, g = 0.4, b = 0.35 },
}
function ns.Verdict(score)
    score = math.floor(score * 100 + 0.5) / 100 -- judge the number that is shown
    for _, v in ipairs(ns.VERDICTS) do if score >= v.from then return v end end
end

-- Everything about one player for one content.
function ns.AuditGear(g, role, content)
    local r = { g = g, role = role, content = content, issues = {} }
    r.gear, r.slots = gearCheck(g, role, content, true)
    r.unseen = 0
    for _, c in pairs(r.slots) do if c.unseen then r.unseen = r.unseen + 1 end end
    r.enchants, r.enchantCells = enchantCheck(g, role, content)
    r.gems, r.gemCells, r.sockets = gemCheck(g, role, content)
    r.total = weigh(r.gear, r.enchants, r.gems)
    r.verdict = ns.Verdict(r.total)
    r.critGap = critGap(g, role)

    r.resist = 0
    for _, record in pairs(g.items) do
        local it = item(record)
        if it and (tonumber(it.stats:match("x([%d%.]+)")) or 0) >= 20 then r.resist = r.resist + 1 end
    end

    -- findings: every problem with its place, { kind, i = index in ns.AUDIT_SLOTS, id, n, problem, share }.
    -- extra: what is not about one item. issues: all of it as short texts.
    r.findings, r.extra = {}, {}
    local places = {}
    local function found(kind, i, f)
        f.kind, f.i = kind, i
        r.findings[#r.findings + 1] = f
        places[kind] = places[kind] or {}
        local list, label = places[kind], ns.AUDIT_SLOTS[i].label:lower()
        if list[#list] ~= label then list[#list + 1] = label end
    end
    for i, s in ipairs(ns.AUDIT_SLOTS) do
        local e, c, slot = r.enchantCells[i], r.gemCells[i], r.slots[i]
        if slot and slot.share and slot.share < 0.7 then found("gear", i, { id = slot.it and slot.it.id, share = slot.share }) end
        if e and e.state == "missing" then found("missing", i, { best = e.best }) end
        if e and e.state == "weak" then found("enchant", i, { id = e.id, best = e.best }) end
        if c and c.filled < c.total then found("socket", i, { n = c.total - c.filled }) end
        local same = {}
        for _, gem in ipairs(c and c.gems or EMPTY) do
            if gem.problem then
                if same[gem.id] then same[gem.id].n = same[gem.id].n + 1
                else
                    same[gem.id] = { id = gem.id, n = 1, problem = gem.problem }
                    found("gem", i, same[gem.id])
                end
            end
        end
    end
    if r.critGap then r.extra[#r.extra + 1] = "can be crit, " .. r.critGap .. " defense short" end
    if r.resist >= 2 then r.extra[#r.extra + 1] = r.resist .. " pieces of resistance gear on" end
    for _, text in ipairs(r.extra) do r.issues[#r.issues + 1] = text end
    for _, k in ipairs({ { "missing", "no enchant" }, { "socket", "empty socket" }, { "gear", "weak gear" }, { "enchant", "weak enchant" }, { "gem", "weak gem" } }) do
        if places[k[1]] then r.issues[#r.issues + 1] = k[2] .. ": " .. table.concat(places[k[1]], ", ") end
    end
    return r
end

-- Your own choice, then talents. Cats and bears share a tree, so the gear decides.
function ns.AuditRole(g, content)
    local list = CLASS_ROLES[g.class]
    local own = ROLES[ns.db.roles[g.name] or ""]
    if own then
        for _, key in ipairs(list) do if key == own.key then return own, "chosen" end end
    end
    if #list == 1 then return ROLES[list[1]], "class" end
    local tree, points = 0, 0
    for i = 1, 3 do
        local p = g.points and g.points[i] or 0
        if p > points then tree, points = i, p end
    end
    if tree > 0 and not (g.class == "DRUID" and tree == 2) then return ROLES[list[tree]], "talents" end
    local choices, high, pick = tree == 2 and { "CAT", "BEAR" } or list, -1, nil
    for _, key in ipairs(choices) do
        local share = gearCheck(g, ROLES[key], content)
        if share > high then high, pick = share, ROLES[key] end
    end
    return pick, "gear"
end

function ns.NextRole(g)
    local list = CLASS_ROLES[g.class]
    if #list < 2 then return end
    local now = ns.AuditRole(g, (ns.AuditContent()))
    for i, key in ipairs(list) do
        if key == now.key then ns.db.roles[g.name] = list[i % #list + 1] return end
    end
end

---------------------------------------------------------------- reading gear

ns.GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

-- Whether the forms of a druid hide items from an inspect is not certain, so nothing is called empty while in one.
local FORMS = { [768] = true, [783] = true, [5487] = true, [9634] = true, [24858] = true, [33891] = true, [33943] = true, [40120] = true, [1066] = true }
local function inForm(unit)
    for i = 1, 40 do
        local name, _, _, _, _, _, _, _, _, id = UnitBuff(unit, i)
        if not name then return false end
        if FORMS[id] then return true end
    end
    return false
end

-- Reads what a unit wears. Returns false while some of it is not certain: then look again.
-- A slot without an answer keeps the item seen before, and is only taken as empty after LOOKS looks.
function ns.ReadGear(unit, guid, points)
    local _, class = UnitClass(unit)
    if not CLASS_ROLES[class or ""] or UnitGUID(unit) ~= guid then return false end
    if ns.OwnGear(guid) then return true end -- his own addon knows better than an inspect
    local items, count, complete, absent = {}, 0, true, {}
    for _, slot in ipairs(ns.GEAR_SLOTS) do
        local link = GetInventoryItemLink(unit, slot)
        local record = link and link:match("item:(%d+:[%-%d:]*)")
        if record then
            local parts = {}
            for value in (record .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = value ~= "" and value or "0" end
            items[slot] = table.concat(parts, ":", 1, math.min(7, #parts))
            count = count + 1
        else
            local id = GetInventoryItemID and GetInventoryItemID(unit, slot)
            if id then GetItemInfo(id) end -- worn but not loaded: this asks for it
            absent[slot] = id and "loading" or "nothing"
        end
    end
    if count == 0 then return false end
    local old = ns.db.gear[guid]
    local before, miss, now = old and old.miss or {}, {}, ns.Now()
    local own, form = UnitIsUnit(unit, "player"), class == "DRUID" and inForm(unit)
    local counts = not old or not old.missAt or now - old.missAt >= 8 -- several answers to one inspect are one look
    local main = items[16] and item(items[16])
    for slot, why in pairs(absent) do
        if slot == 17 and main and main.hand == TWO_HAND then miss[slot] = LOOKS
        else
            miss[slot] = before[slot] or 0
            if why == "nothing" then
                if own then miss[slot] = LOOKS elseif counts and not form then miss[slot] = math.min(LOOKS, miss[slot] + 1) end
            end
            if miss[slot] < LOOKS or slot == 16 then items[slot] = old and old.items[slot] end -- 16: disarmed or in a swap
            if miss[slot] < LOOKS then complete = false end
        end
    end
    ns.db.gear[guid] = { name = ns.ShortName(UnitName(unit)), class = class, t = now, items = items,
        miss = miss, missAt = counts and now or old.missAt, open = not complete or nil,
        points = points or old and old.points or nil }
    return complete
end

-- "/crt audit read": what the game itself tells about the target, to find out why something is missing.
function ns.AuditProbe()
    local guid, name = UnitGUID("target"), UnitName("target")
    if not UnitIsPlayer("target") then ns.Say("Target a player first.") return end
    if not UnitIsUnit("target", "player") then ns.InspectTarget() end
    C_Timer.After(3, function()
        if UnitGUID("target") ~= guid then ns.Say("Keep the target for three seconds.") return end
        local seen, loading, nothing = 0, {}, {}
        for _, slot in ipairs(ns.GEAR_SLOTS) do
            if GetInventoryItemLink("target", slot) then seen = seen + 1
            elseif GetInventoryItemID and GetInventoryItemID("target", slot) then loading[#loading + 1] = slot
            else nothing[#nothing + 1] = slot end
        end
        local g = ns.db.gear[guid]
        local stored = 0
        for _ in pairs(g and g.items or EMPTY) do stored = stored + 1 end
        ns.Say(string.format("%s: %d items shown by the game, loading: %s, no answer: %s, in a form: %s, saved here: %d (%s)", name, seen,
            #loading > 0 and table.concat(loading, " ") or "none", #nothing > 0 and table.concat(nothing, " ") or "none", inForm("target") and "yes" or "no",
            stored, not g and "nothing yet" or g.src == "own" and "from his own addon" or g.by and "inspected by " .. g.by or "inspected by you"))
    end)
end

function ns.CleanGear()
    for guid, g in pairs(ns.db.gear) do
        if type(g) ~= "table" or type(g.items) ~= "table" or not CLASS_ROLES[g.class or ""] or ns.Now() - (g.t or 0) > KEEP_GEAR then
            ns.db.gear[guid] = nil
        end
    end
    for guid, sets in pairs(ns.db.gearSets) do
        for key, g in pairs(sets) do if ns.Now() - (g.t or 0) > KEEP_SETS then sets[key] = nil end end
        if not next(sets) then ns.db.gearSets[guid] = nil end
    end
end

---------------------------------------------------------------- the whole group

-- One player, or nil if never inspected.
function ns.AuditOne(guid)
    local g, content = ns.db.gear[guid], ns.AuditContent()
    if not g then return end
    local role, why = ns.AuditRole(g, content)
    local r = ns.AuditGear(g, role, content)
    r.guid, r.m, r.why = guid, ns.byGuid[guid], why
    return r
end

-- Results, best first, then players without gear data. everyone: also players inspected earlier.
function ns.Audit(everyone)
    local content, out, seen = ns.AuditContent(), {}, {}
    for _, m in ipairs(ns.roster) do
        seen[m.guid] = true
        out[#out + 1] = ns.AuditOne(m.guid) or { m = m, guid = m.guid, none = true, total = -1 }
    end
    if everyone then
        for guid in pairs(ns.db.gear) do if not seen[guid] then out[#out + 1] = ns.AuditOne(guid) end end
    end
    table.sort(out, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return (a.g or a.m).name < (b.g or b.m).name
    end)
    return out, content
end

ns.On("PLAYER_EQUIPMENT_CHANGED", function() ns.ReadGear("player", UnitGUID("player")) end)
