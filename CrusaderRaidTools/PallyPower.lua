-- Shares blessing assignments with PallyPower. With PallyPower installed its own tables are used, so both always show the
-- same. Without it this file speaks its messages (prefix PLPWR), only the ones that old (2.4.3) and new (2.5.3) versions both read.
local _, ns = ...
ns.Feature("bless")

local P = {}
ns.pally = P
local PREFIX = "PLPWR"
local REQ_GAP = 16        -- old versions answer one sender only once in 15 seconds
local WAIT = 9            -- seconds until a missing answer counts as none
local SETTLE = 2          -- single players arrive a moment after the classes

-- The order PallyPower uses in its messages. SLOT: its blessing number -> our slot in ns.BLESSINGS.
P.CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
P.NAMES = { "Wisdom", "Might", "Kings", "Salvation", "Light", "Sanctuary" }
P.SLOT = { 3, 2, 1, 4, 5, 6 }
local CLASS_ID, FROM_SLOT = {}, {}
for i, class in ipairs(P.CLASSES) do CLASS_ID[class] = i end
for id, slot in ipairs(P.SLOT) do FROM_SLOT[slot] = id end
P.CLASS_ID = CLASS_ID

local peers = {}          -- [name] = { known = { [blessing] = { rank, talent } }, free, version, reply }
local views = {}          -- [name] = { t, differs }: what other users of this addon see
local test                -- { t, want = { [name] = { assign, single } } }
local lastAsk = -100

local function me() return ns.ShortName(UnitName("player")) end
local function isPaladin() local _, class = UnitClass("player") return class == "PALADIN" end
local function member(name)
    for _, m in ipairs(ns.roster) do if m.name == name then return m end end
end
local function leads(name)
    local m = member(name)
    return m and (UnitIsGroupLeader(m.unit) or UnitIsGroupAssistant(m.unit)) and true or false
end

---------------------------------------------------------------- the tables

function P.Installed()
    return type(PallyPower) == "table" and type(PallyPower_Assignments) == "table" and type(PallyPower_NormalAssignments) == "table"
end
local function assigns() return P.Installed() and PallyPower_Assignments or ns.db.pally.assign end
local function singles() return P.Installed() and PallyPower_NormalAssignments or ns.db.pally.single end

-- Names can carry the trailing "-" of this server.
local function row(t, name, create)
    if t[name] then return t[name] end
    if t[name .. "-"] then return t[name .. "-"] end
    if create then t[name] = {} end
    return t[name]
end

function P.Get(name, class)
    local r = row(assigns(), name)
    return r and tonumber(r[class]) or 0
end
function P.GetSingle(name, class, target)
    local r = row(singles(), name)
    r = r and r[class]
    return r and tonumber(r[target] or r[target .. "-"]) or 0
end

local function copy(name)
    local out = { assign = {}, single = {} }
    for c = 1, #P.CLASSES do
        out.assign[c] = P.Get(name, c)
        for target, id in pairs((row(singles(), name) or {})[c] or {}) do
            target = ns.ShortName(target)
            if tonumber(id) and tonumber(id) > 0 and member(target) then out.single[target] = tonumber(id) end
        end
    end
    return out
end

-- Paladins in the group, by name.
function P.Paladins()
    local out = {}
    for _, m in ipairs(ns.roster) do if m.class == "PALADIN" then out[#out + 1] = m end end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------- what I can cast

local TALENTS = { [1] = "Improved Blessing of Wisdom", [2] = "Improved Blessing of Might" }
local function ownKnown()
    local known = {}
    for id, slot in ipairs(P.SLOT) do
        local name = GetSpellInfo(ns.BLESSINGS[slot][1])
        if name and GetSpellInfo(name) then -- a name only resolves when it is in the spellbook
            local rank = GetSpellSubtext and tostring(GetSpellSubtext(name) or ""):match("%d+")
            known[id] = { tonumber(rank) or 1, 0 }
        end
    end
    for id, talent in pairs(TALENTS) do
        if known[id] then
            for tab = 1, 3 do
                for i = 1, GetNumTalents(tab) or 0 do
                    local name, _, _, _, points = GetTalentInfo(tab, i)
                    if name == talent then known[id][2] = tonumber(points) or 0 end
                end
            end
        end
    end
    return known
end

-- nil when that paladin has not told us, so runs neither PallyPower nor this addon.
function P.Known(name)
    if name == me() then return isPaladin() and ownKnown() or nil end
    return peers[name] and peers[name].known
end
function P.Version(name)
    if name == me() then return P.Installed() and "PallyPower" or "this addon" end
    local p = peers[name]
    return p and p.known and (p.version or "PallyPower") or nil
end

function P.MayEdit(name)
    return name == me() or leads(me()) or peers[name] and peers[name].free or false
end

---------------------------------------------------------------- sending

local function send(msg) ns.Send(msg, PREFIX) end

local function sendSelf()
    if P.Installed() or not isPaladin() or not IsInGroup() then return end
    local known, name, spells, classes = ownKnown(), me(), "", ""
    for id = 1, 6 do
        local k = known[id]
        spells = spells .. (k and string.format("%x%x", math.min(k[1], 9), k[2]) or "nn")
    end
    for c = 1, #P.CLASSES do
        local id = P.Get(name, c)
        classes = classes .. (id > 0 and id or "n")
    end
    send("SELF " .. spells .. "@" .. classes)
    send("ASELF nnnnnnnnnnnnnnnn@0") -- auras are not handled here, but PallyPower expects the message
    local list = {}
    for c = 1, #P.CLASSES do
        for target, id in pairs((row(singles(), name) or {})[c] or {}) do
            list[#list + 1] = string.format("%s %d %s %d", name, c, target, id)
        end
    end
    for i = 1, #list, 5 do send("NASSIGN " .. table.concat(list, "@", i, math.min(i + 4, #list))) end
    local symbols = GetItemCount and GetItemCount(21177) or 0
    send("SYMCOUNT " .. symbols)
    send("FREEASSIGN NO | SYMCOUNT " .. symbols .. " | COOLDOWNS:n:n:n:n")
end

local function ask()
    lastAsk = GetTime()
    send("REQ")
end

-- PallyPower does not listen to its own messages, so tell the copy on this computer directly.
local function redraw()
    if P.Installed() and type(PallyPower.UpdateLayout) == "function" and not InCombatLockdown() then
        pcall(PallyPower.UpdateLayout, PallyPower)
    end
    ns.RefreshBlessings()
    ns.RefreshBuffs()
end

local function mayChange(name)
    if InCombatLockdown() then ns.Say("Blessings can only be changed out of combat.") return false end
    if P.MayEdit(name) then return true end
    ns.Say("Only the leader, an assistant or " .. name .. " can change these blessings.")
    return false
end

-- id 0: nothing.
function P.Set(name, class, id, quiet)
    if not mayChange(name) then return end
    row(assigns(), name, true)[class] = id
    send(string.format("ASSIGN %s %d %d", name, class, id))
    if not quiet then redraw() end
    return true
end

function P.SetSingle(name, class, target, id, quiet)
    if not mayChange(name) then return end
    local r = row(singles(), name, true)
    r[class] = r[class] or {}
    r[class][target .. "-"] = nil
    r[class][target] = id > 0 and id or nil
    send(string.format("NASSIGN %s %d %s %d", name, class, target, id))
    if not quiet then redraw() end
    return true
end

-- Not PallyPower's CLEAR: old versions would drop the auras too.
function P.ClearAll()
    local n = 0
    for _, m in ipairs(P.Paladins()) do
        if P.MayEdit(m.name) and mayChange(m.name) then
            local r = row(assigns(), m.name, true)
            for c = 1, #P.CLASSES do r[c] = 0 end
            send("MASSIGN " .. m.name .. " 0")
            for c, targets in pairs(row(singles(), m.name) or {}) do
                for target in pairs(targets) do
                    targets[target] = nil
                    send(string.format("NASSIGN %s %d %s 0", m.name, c, target))
                end
            end
            n = n + 1
        end
    end
    redraw()
    ns.Say("Blessings cleared for " .. n .. " paladin(s).")
end

-- For every class the best blessings, one per paladin. A paladin who is one of few with a talent blessing is kept for it.
function P.Suggest()
    local list, silent = {}, {}
    for _, m in ipairs(P.Paladins()) do
        local known = m.online and P.Known(m.name)
        if known and P.MayEdit(m.name) then list[#list + 1] = { name = m.name, known = known, used = {} }
        elseif m.online then silent[#silent + 1] = m.name end
    end
    if #list == 0 then ns.Say("No paladin here whose blessings you can set.") return end
    if InCombatLockdown() then ns.Say("Blessings can only be changed out of combat.") return end
    for c, class in ipairs(P.CLASSES) do
        local wanted, free = {}, {}
        for i, p in ipairs(list) do free[i] = p end
        for _, slot in ipairs(ns.BLESSING_ORDER[class] or ns.BLESSING_ORDER.DEFAULT) do wanted[#wanted + 1] = FROM_SLOT[slot] end
        local got = {}
        for at, id in ipairs(wanted) do
            local best, score
            for i, p in ipairs(free) do
                if p.known[id] then
                    local s = (p.known[id][2] or 0) * 4 + (p.known[id][1] or 0) + (p.used[id] or 0) * 3
                    for later = at + 1, math.min(#wanted, #list) do
                        if p.known[wanted[later]] then
                            local n = 0
                            for _, other in ipairs(free) do if other.known[wanted[later]] then n = n + 1 end end
                            s = s - 60 / n
                        end
                    end
                    if not best or s > score then best, score = i, s end
                end
            end
            if best then
                local p = table.remove(free, best)
                got[p.name], p.used[id] = id, (p.used[id] or 0) + 1
            end
        end
        for _, p in ipairs(list) do
            if P.Get(p.name, c) ~= (got[p.name] or 0) then P.Set(p.name, c, got[p.name] or 0, true) end
        end
    end
    redraw()
    ns.Say("Blessings suggested for " .. #list .. " paladin(s)." .. (#silent > 0 and " Left out: " .. table.concat(silent, ", ") .. "." or ""))
end

---------------------------------------------------------------- receiving

local function digits(text)
    local out = {}
    for c = 1, #P.CLASSES do out[c] = tonumber(text:sub(c, c)) or 0 end
    return out
end

local function parse(sender, msg)
    local peer = peers[sender] or {}
    peers[sender] = peer
    local own = not P.Installed() -- PallyPower fills its tables itself
    local function allowed(name) return own and (name == sender or leads(sender)) end

    if msg == "REQ" then
        if own and isPaladin() and not P.answering then
            P.answering = true
            C_Timer.After(0.3 + math.random(), function() P.answering = nil sendSelf() end)
        end
        return
    end
    local spells, classes = msg:match("^SELF ([%xn]*)@([%dn]*)")
    if spells then
        peer.known = {}
        for id = 1, 6 do
            local rank, talent = spells:sub(id * 2 - 1, id * 2 - 1), spells:sub(id * 2, id * 2)
            if rank ~= "n" and rank ~= "" then peer.known[id] = { tonumber(rank, 16) or 1, tonumber(talent, 16) or 0 } end
        end
        peer.reply = { t = GetTime(), assign = digits(classes), single = {} }
        if own then
            ns.db.pally.assign[sender], ns.db.pally.single[sender] = digits(classes), {}
        end
    end
    local name, class, id = msg:match("^ASSIGN (%S+) (%d+) (%d+)")
    if name then
        name = ns.ShortName(name)
        if allowed(name) then row(assigns(), name, true)[tonumber(class)] = tonumber(id) end
    end
    name, classes = msg:match("^PASSIGN (%S+)@([%dn]*)")
    if name and allowed(ns.ShortName(name)) then ns.db.pally.assign[ns.ShortName(name)] = digits(classes) end
    name, id = msg:match("^MASSIGN (%S+) (%d+)")
    if name and allowed(ns.ShortName(name)) then
        local r = row(assigns(), ns.ShortName(name), true)
        for c = 1, #P.CLASSES do r[c] = tonumber(id) end
    end
    if msg:find("^NASSIGN ") then
        for pally, c, target, bless in msg:sub(9):gmatch("([^@ ]+) (%d+) ([^@ ]+) (%d+)") do
            pally, c, target, bless = ns.ShortName(pally), tonumber(c), ns.ShortName(target), tonumber(bless)
            if pally == sender and peer.reply and GetTime() - peer.reply.t < 10 then
                peer.reply.single[target] = bless > 0 and bless or nil
            end
            if allowed(pally) then
                local r = row(singles(), pally, true)
                r[c] = r[c] or {}
                r[c][target] = bless > 0 and bless or nil
            end
        end
    end
    if msg:find("^CLEAR") and own and leads(sender) then
        wipe(ns.db.pally.assign)
        wipe(ns.db.pally.single)
    end
    if msg:find("FREEASSIGN YES") then peer.free = true elseif msg:find("FREEASSIGN NO") then peer.free = false end
    -- New versions send everything in one line, old ones a line of its own. This addon sends both.
    if msg:find("^SYMCOUNT") then peer.version = "PallyPower, old" end
    if msg:find("^FREEASSIGN.*COOLDOWNS") then
        peer.version = peer.version == "PallyPower, old" and "this addon" or "PallyPower, new"
    end
    ns.RefreshBlessings()
end

ns.On("CHAT_MSG_ADDON", function(prefix, msg, _, sender)
    if prefix ~= PREFIX then return end
    sender = ns.ShortName(sender)
    if sender and sender ~= me() and member(sender) then parse(sender, msg) end
end)

---------------------------------------------------------------- what I have to cast

-- For My buffs: slot in ns.BLESSINGS, and true when it is for this player only. false: nothing from me. nil: no assignments.
function P.For(m)
    if not ns.FeatureOn("bless") or not ns.set.buffPally or not isPaladin() then return nil end
    local name, any = me(), false
    for c = 1, #P.CLASSES do
        if P.Get(name, c) > 0 or next((row(singles(), name) or {})[c] or {}) then any = true break end
    end
    if not any then return nil end
    local c = CLASS_ID[m.class]
    local id = P.GetSingle(name, c, m.name)
    if id > 0 then return P.SLOT[id] or false, true end
    return P.SLOT[P.Get(name, c)] or false
end

-- The next blessing this paladin knows, 0 (nothing) included.
function P.Next(name, id, delta)
    local known = P.Known(name)
    for _ = 1, 7 do
        id = (id + delta) % 7
        if id == 0 or not known or known[id] then return id end
    end
    return 0
end

---------------------------------------------------------------- tester

-- Every PallyPower answers REQ with the assignments it has itself. That is compared with what we had before asking.
function P.Test()
    if not IsInGroup() then ns.Say("The test needs a group with other paladins.") return end
    local wait = lastAsk + REQ_GAP - GetTime()
    if wait > 0 then ns.Say(string.format("Try again in %d seconds: old PallyPower versions answer only once in 15 seconds.", math.ceil(wait))) return end
    test = { t = GetTime(), want = {} }
    wipe(views)
    for _, m in ipairs(P.Paladins()) do
        test.want[m.name] = copy(m.name)
        if peers[m.name] then peers[m.name].reply = nil end
    end
    ask()
    ns.Send("B~" .. UnitGUID("player") .. "~?")
    ns.RefreshBlessings()
end

local function classText(c) return P.CLASSES[c]:sub(1, 1) .. P.CLASSES[c]:sub(2):lower() end
local function blessText(id) return P.NAMES[id] or "nothing" end

-- state: nil (not tested), "wait", "ok", "differs", "none". Then the differences as lines, and as { class, id, target }.
function P.Result(name)
    local want = test and test.want[name]
    if not want then return nil end
    if name == me() then return "ok", {}, {} end
    local reply = peers[name] and peers[name].reply
    if not reply then return GetTime() - test.t < WAIT and "wait" or "none", {}, {} end
    if GetTime() - reply.t < SETTLE then return "wait", {}, {} end
    local lines, fix = {}, {}
    for c = 1, #P.CLASSES do
        if want.assign[c] ~= reply.assign[c] then
            lines[#lines + 1] = string.format("%s: has %s, should be %s", classText(c), blessText(reply.assign[c]), blessText(want.assign[c]))
            fix[#fix + 1] = { c, want.assign[c] }
        end
    end
    local seen = {}
    for _, list in ipairs({ want.single, reply.single }) do
        for target in pairs(list) do
            local m = member(target)
            local a, b = want.single[target], reply.single[target]
            if m and a ~= b and not seen[target] then
                seen[target] = true
                lines[#lines + 1] = string.format("%s: has %s, should be %s", target, b and blessText(b) or "the class blessing", a and blessText(a) or "the class blessing")
                fix[#fix + 1] = { CLASS_ID[m.class], a or 0, target }
            end
        end
    end
    return #lines == 0 and "ok" or "differs", lines, fix
end

-- One line for the window.
function P.TestSummary()
    if not test then return "Test asks every paladin's addon which blessings it has and compares them with this window." end
    local n, count = 0, { wait = 0, ok = 0, differs = 0, none = 0 }
    for name in pairs(test.want) do
        n = n + 1
        local state = P.Result(name)
        count[state] = count[state] + 1
    end
    if count.wait > 0 then return "Testing: waiting for " .. count.wait .. " of " .. n .. " paladins..." end
    local text = string.format("%d of %d paladins have the right blessings.", count.ok, n)
    if count.differs > 0 then text = text .. " " .. count.differs .. " differ." end
    if count.none > 0 then text = text .. " " .. count.none .. " did not answer." end
    local same, other = 0, {}
    for name, v in pairs(views) do if v.differs then other[#other + 1] = name else same = same + 1 end end
    if #other > 0 then text = text .. " Other view: " .. table.concat(other, ", ") .. "."
    elseif same > 0 then text = text .. " Same view for " .. same .. " more with this addon." end
    return text, count.differs == 0 and count.none == 0 and #other == 0
end

function P.CanFix()
    for name in pairs(test and test.want or {}) do
        if P.Result(name) == "differs" and P.MayEdit(name) then return true end
    end
    return false
end

-- Sends the differing blessings again.
function P.Fix()
    if not P.CanFix() then ns.Say("Nothing to repair.") return end
    if InCombatLockdown() then ns.Say("Blessings can only be changed out of combat.") return end
    local n = 0
    for name in pairs(test.want) do
        local state, _, fix = P.Result(name)
        if state == "differs" and P.MayEdit(name) then
            for _, f in ipairs(fix) do
                if f[3] then P.SetSingle(name, f[1], f[3], f[2], true) else P.Set(name, f[1], f[2], true) end
                n = n + 1
            end
        end
    end
    test = nil
    redraw()
    ns.Say(n .. " blessing(s) sent again. Test once more to see whether they arrived.")
end

-- "Name:220000000,..." for the paladins in the group.
local function view()
    local out = {}
    for _, m in ipairs(P.Paladins()) do
        local text = m.name .. ":"
        for c = 1, #P.CLASSES do text = text .. P.Get(m.name, c) end
        out[#out + 1] = text
    end
    return table.concat(out, ",")
end

ns.OnMessage("B", function(m, rest)
    if rest == "?" then -- a little later, when the answers of the paladins have reached everybody
        C_Timer.After(5 + math.random(), function()
            local text = view()
            if text ~= "" and #text < 190 then ns.Send("B~" .. UnitGUID("player") .. "~" .. text) end
        end)
    elseif test then
        views[m.name] = { t = GetTime(), differs = rest ~= view() }
        ns.RefreshBlessings()
    end
end)

---------------------------------------------------------------- keeping up

-- Paladins and those who lead ask by themselves; everybody else when the window opens.
function P.Ask()
    if not P.Installed() and IsInGroup() and GetTime() - lastAsk >= REQ_GAP then ask() end
end

local wasGrouped = false
ns.Every(function()
    local grouped = (IsInGroup() or IsInRaid()) and true or false
    if grouped and not wasGrouped then
        C_Timer.After(3, function()
            if isPaladin() then sendSelf() end
            if isPaladin() or leads(me()) then P.Ask() end
        end)
    elseif not grouped and wasGrouped then
        wipe(peers)
        wipe(views)
        test = nil
        if not P.Installed() then -- keep only my own
            local mine, one = ns.db.pally.assign[me()], ns.db.pally.single[me()]
            ns.db.pally.assign, ns.db.pally.single = { [me()] = mine }, { [me()] = one }
        end
    end
    wasGrouped = grouped
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    if type(ns.db.pally.assign) ~= "table" then ns.db.pally.assign = {} end
    if type(ns.db.pally.single) ~= "table" then ns.db.pally.single = {} end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
end)
