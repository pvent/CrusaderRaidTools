-- Shares gear and talents in the group. Everybody with the addon sends what he wears himself, which is always right.
-- Players without it are inspected by whoever is close, and the result goes to the others.
--   A;player;stamp;time            "I have this gear of that player"; only a stamp, so an unchanged set costs one message
--   R;player;source                "source, please send it"; the answer goes to everybody
--   D;player;stamp;part;parts;time;text
--   W;                             "everybody, tell me your stamp"
local _, ns = ...

local FRESH = 1800      -- inspected gear older than this is looked at again
local QUIET = 10        -- seconds before the same thing is asked or sent again
local CHUNK = 165

local offered, asked, sent, parts = {}, {}, {}, {}
local force, seen, changedAt, announced = false, nil, 0, nil

local function send(text) ns.Send("G~" .. UnitGUID("player") .. "~" .. text) end
local function recent(list, key) return list[key] and GetTime() - list[key] < QUIET end

-- This player's own addon keeps us up to date, so there is no need to inspect.
function ns.OwnGear(guid)
    local g = ns.db.gear[guid]
    return g and g.src == "own" and ns.spoke[guid] and ns.byGuid[guid] and true or false
end

---------------------------------------------------------------- gear as text

local function pack(g)
    local out = {}
    for _, slot in ipairs(ns.GEAR_SLOTS) do
        local record = g.items[slot]
        if record then
            local text = slot .. "." .. record:gsub(":", ".")
            while text:find("%.0$") do text = text:sub(1, -3) end
            out[#out + 1] = text
        end
    end
    return table.concat(g.points or {}, "/") .. ";" .. table.concat(out, ",")
end

local stamps = setmetatable({}, { __mode = "k" })
local function stampOf(g)
    if not stamps[g] then
        local sum, text = 5381, pack(g)
        for i = 1, #text do sum = (sum * 33 + text:byte(i)) % 16777213 end
        stamps[g] = string.format("%x", sum)
    end
    return stamps[g]
end

-- Known spells and shorter cooldowns from talents, for the cooldown list.
local function packTalents(guid)
    local k, spells, mods = ns.db.known[guid], {}, {}
    for key, info in pairs(k and k.spells or {}) do spells[#spells + 1] = key .. (info.v and "1" or "0") end
    for key, value in pairs(k and k.mods or {}) do if value ~= 0 then mods[#mods + 1] = key .. "=" .. value end end
    return table.concat(spells, ",") .. ";" .. table.concat(mods, ",")
end

local function unpackGear(text)
    local points, list, spells, mods = text:match("^([%d/]*);([%d%.%-,]*);([%u%d,]*);([%u%d=,]*)$")
    if not points then return end
    local g = { items = {}, points = nil }
    local a, b, c = points:match("^(%d+)/(%d+)/(%d+)$")
    if a then g.points = { tonumber(a), tonumber(b), tonumber(c) } end
    for entry in list:gmatch("[^,]+") do
        local slot, rest = entry:match("^(%d+)%.(%d+[%d%.%-]*)$")
        slot = tonumber(slot)
        if not slot or slot > 18 then return end
        local fields = {}
        for value in rest:gmatch("[^%.]+") do fields[#fields + 1] = value end
        for i = #fields + 1, 7 do fields[i] = "0" end
        g.items[slot] = table.concat(fields, ":", 1, 7)
    end
    return next(g.items) and g, spells, mods
end

---------------------------------------------------------------- sending

local function offer(guid)
    local g = ns.db.gear[guid]
    offered[guid] = GetTime()
    send("A;" .. guid .. ";" .. stampOf(g) .. ";" .. g.t)
end

local function complete(g) return g and g.miss and not g.open end
local function offerable(guid)
    local g = ns.db.gear[guid]
    return complete(g) and ns.Now() - g.t < FRESH and not ns.OwnGear(guid) and not recent(offered, guid)
end

-- Somebody joined or reloaded. The others are offered a little later, by whoever is first.
function ns.AnnounceGear()
    force = true
    C_Timer.After(3 + math.random() * 6, function()
        for _, m in ipairs(ns.roster) do if not m.isPlayer and offerable(m.guid) then offer(m.guid) end end
    end)
end

-- After an inspect that showed everything.
function ns.GearInspected(guid)
    if ns.byGuid[guid] and offerable(guid) then offer(guid) end
end

-- For the Rescan button.
function ns.AskGear() send("W;") end

local function sendData(guid)
    local g = ns.db.gear[guid]
    if not complete(g) or recent(sent, guid .. stampOf(g)) then return end
    sent[guid .. stampOf(g)] = GetTime()
    local text = pack(g) .. ";" .. packTalents(guid)
    local count = math.ceil(#text / CHUNK)
    for i = 1, count do
        send(table.concat({ "D", guid, stampOf(g), i, count, g.t, text:sub((i - 1) * CHUNK + 1, i * CHUNK) }, ";"))
    end
end

-- Own gear: told once it has been the same for a few seconds, never in a fight.
local tick = 0
ns.Every(function()
    tick = tick + 1
    local me = UnitGUID("player")
    local g = ns.db.gear[me]
    if not complete(g) then
        if tick % 5 == 0 then ns.ReadGear("player", me) end
        return
    end
    if not IsInGroup() and not IsInRaid() then announced = nil return end
    if InCombatLockdown() then return end
    local stamp = stampOf(g)
    if stamp ~= seen then seen, changedAt = stamp, GetTime() end
    if (force or stamp ~= announced) and GetTime() - changedAt >= 3 then
        force, announced = false, stamp
        g.t = ns.Now()
        offer(me)
    end
end)

ns.On("UNIT_INVENTORY_CHANGED", function(unit) if unit == "player" then ns.ReadGear("player", UnitGUID("player")) end end)
-- Right after login the client may not know all of it yet.
ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(5, function() ns.ReadGear("player", UnitGUID("player")) end) end)

---------------------------------------------------------------- receiving

-- Do we need what somebody else saw at an inspect?
local function wanted(guid)
    local g = ns.db.gear[guid]
    return not ns.OwnGear(guid) and (not complete(g) or ns.Now() - g.t > FRESH)
end

local function allSeen(g)
    g.miss, g.open = {}, nil
    for _, slot in ipairs(ns.GEAR_SLOTS) do if not g.items[slot] then g.miss[slot] = 3 end end
end

local function request(guid, stamp, source, try)
    C_Timer.After(try == 1 and 0.5 + math.random() * 3 or QUIET + 2 + math.random() * 3, function()
        local g = ns.db.gear[guid]
        local have = g and stampOf(g) == stamp and (g.src == "own" or guid ~= source)
        if have or guid ~= source and not wanted(guid) or not ns.byGuid[guid] or not ns.byGuid[source] then return end
        if not recent(asked, guid) then
            asked[guid] = GetTime()
            send("R;" .. guid .. ";" .. source)
        end
        if try < 3 then request(guid, stamp, source, try + 1) end
    end)
end

local function onOffer(m, body)
    local guid, stamp, t = body:match("^([^;]+);(%x+);(%d+)$")
    local subject = guid and ns.byGuid[guid]
    if not subject or subject.isPlayer then return end
    local own, g = guid == m.guid, ns.db.gear[guid]
    offered[guid] = GetTime()
    if g and stampOf(g) == stamp then
        if own then g.src, g.by, g.t = "own", nil, ns.Now()
        elseif not ns.OwnGear(guid) then g.t = math.max(g.t, math.min(tonumber(t), ns.Now())) end
        allSeen(g)
        ns.RefreshAudit()
    elseif own or wanted(guid) then request(guid, stamp, m.guid, 1) end
end

local function onData(m, body)
    local guid, stamp, i, count, t, chunk = body:match("^([^;]+);(%x+);(%d+);(%d+);(%d+);(.+)$")
    local subject = guid and ns.byGuid[guid]
    i, count, t = tonumber(i), tonumber(count), tonumber(t)
    if not subject or subject.isPlayer or count > 10 or i < 1 or i > count then return end
    local key, own = m.guid .. guid, guid == m.guid
    local p = parts[key]
    if not p or p.stamp ~= stamp or p.count ~= count then p = { stamp = stamp, count = count } parts[key] = p end
    p[i] = chunk
    for n = 1, count do if not p[n] then return end end
    parts[key] = nil
    if not own and not wanted(guid) then return end
    local g, spells, mods = unpackGear(table.concat(p, "", 1, count))
    if not g or stampOf(g) ~= stamp then return end
    g.name, g.class, g.t = subject.name, subject.class, math.min(t, ns.Now())
    g.src, g.by = own and "own" or "inspect", not own and m.name or nil
    allSeen(g)
    ns.db.gear[guid] = g
    for name, flag in spells:gmatch("(%u+)([01])") do
        local sp = ns.byKey[name] or name == ns.SPIRIT_PROBE.key and ns.SPIRIT_PROBE
        if sp and sp.class == subject.class then ns.SetKnown(guid, name, flag == "1", own and "addon" or "inspect") end
    end
    local k = ns.db.known[guid]
    if k and g.points then
        k.mods = {}
        for name, value in mods:gmatch("(%u+)=(%d+)") do if ns.byKey[name] then k.mods[name] = tonumber(value) end end
        k.points, k.talentsAt = g.points, g.t
    end
    ns.RefreshAudit()
end

ns.OnMessage("G", function(m, rest)
    local kind, body = rest:match("^(%u);(.*)$")
    if kind == "A" then onOffer(m, body)
    elseif kind == "D" then onData(m, body)
    elseif kind == "W" then force = true
    elseif kind == "R" then
        local guid, source = body:match("^([^;]+);([^;]+)$")
        if not guid then return end
        asked[guid] = GetTime() -- the answer goes to everybody, so one question is enough
        if source == UnitGUID("player") then sendData(guid) end
    end
end)
