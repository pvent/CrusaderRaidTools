-- Invites from a pasted Raid-Helper event or comp, a CSV or a list of names.
local _, ns = ...
ns.Feature("invites")

local ROWS, ROW_H = 16, 19
local win, rows, offset = nil, {}, 0

---------------------------------------------------------------- JSON

local ESCAPES = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function utf8(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 0x40), 0x80 + n % 0x40) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 0x1000), 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40) end
    return string.char(0xF0 + math.floor(n / 0x40000), 0x80 + math.floor(n / 0x1000) % 0x40, 0x80 + math.floor(n / 0x40) % 0x40, 0x80 + n % 0x40)
end

local function decode(text)
    local pos = 1
    local value
    local function nextChar()
        pos = text:find("%S", pos) or #text + 1
        return text:sub(pos, pos)
    end
    local function str()
        local out = {}
        pos = pos + 1
        while true do
            local at = text:find('["\\]', pos) or error("incomplete", 0)
            out[#out + 1] = text:sub(pos, at - 1)
            if text:sub(at, at) == '"' then pos = at + 1 return table.concat(out) end
            local c = text:sub(at + 1, at + 1)
            pos = at + 2
            if c == "u" then
                local n = tonumber(text:sub(pos, pos + 3), 16) or error("bad escape", 0)
                pos = pos + 4
                local low = n >= 0xD800 and n < 0xDC00 and tonumber(text:match("^\\u(%x%x%x%x)", pos) or "", 16)
                if low then n, pos = 0x10000 + (n - 0xD800) * 0x400 + low - 0xDC00, pos + 6 end
                out[#out + 1] = utf8(n)
            else
                out[#out + 1] = ESCAPES[c] or c
            end
        end
    end
    local function list(close, item)
        pos = pos + 1
        if nextChar() == close then pos = pos + 1 return end
        while true do
            item()
            local c = nextChar()
            pos = pos + 1
            if c == close then return end
            if c ~= "," then error("incomplete", 0) end
        end
    end
    function value()
        local c = nextChar()
        if c == '"' then return str() end
        if c == "{" then
            local t = {}
            list("}", function()
                if nextChar() ~= '"' then error("bad key", 0) end
                local key = str()
                if nextChar() ~= ":" then error("bad key", 0) end
                pos = pos + 1
                t[key] = value()
            end)
            return t
        end
        if c == "[" then
            local t = {}
            list("]", function()
                local v = value()
                if v == nil then v = false end -- an empty place in a composition still counts
                t[#t + 1] = v
            end)
            return t
        end
        local word = text:match("^[%w%.%+%-]+", pos) or error("incomplete", 0)
        pos = pos + #word
        if word == "true" then return true elseif word == "false" then return false elseif word == "null" then return nil end
        return tonumber(word) or error("bad value", 0)
    end
    return value()
end

ns.DecodeJSON = decode

---------------------------------------------------------------- names

-- Raid-Helper puts these in the place of the class.
local OUT = { absence = "absent", absent = "absent", bench = "bench", late = "late", tentative = "tentative", declined = "declined" }

local NOT_NAMES = {}
for word in ([[tank tanks healer healers heal melee ranged dps bench late tentative absence absent druid hunter mage paladin priest rogue shaman
    warlock warrior balance feral restoration resto beastmastery marksmanship survival arcane fire frost holy protection prot retribution ret
    discipline shadow assassination combat subtlety elemental enhancement affliction demonology destruction arms fury guardian
    group party raid name class spec role status]]):gmatch("%a+") do NOT_NAMES[word] = true end

local function capital(name) return name:sub(1, 1):upper() .. name:sub(2):lower() end

-- Discord names look like "Pfent | Holy" or "[GM] Bob/Pfent". Somebody in the group wins, then a guild member, then the first word.
local function guess(raw)
    local first, guildie
    for word in raw:gsub("[\226-\247][\128-\191]*", " "):gmatch("[%a\128-\255]+") do
        local member = ns.FindMember(word)
        if member then return member.name end
        guildie = guildie or ns.GuildMember(word)
        if not first and #word >= 2 then first = capital(word) end
    end
    return guildie and guildie.name or first or ""
end

local function character(raw) return ns.db.aliases[raw:lower()] or guess(raw) end

local function add(out, raw, class, spec, why, group, slot)
    raw = type(raw) == "string" and raw:match("^%s*(.-)%s*$") or ""
    if raw == "" or raw == "undefined" then return end
    local e = out.seen[raw:lower()]
    class = type(class) == "string" and class:upper() or nil
    class = class and RAID_CLASS_COLORS[class] and class or nil
    spec = type(spec) == "string" and spec or nil
    if e then
        if not e.class and class then e.class = class end
        if not e.spec and spec then e.spec = spec end
        if group and not e.group then e.group, e.slot, e.label, e.on = group, slot, nil, true
        elseif e.label and not why and not e.group then e.label, e.on = nil, true end
        return
    end
    e = { raw = raw, class = class, spec = spec, label = why, group = group, slot = slot, on = not why }
    out.seen[raw:lower()] = e
    out[#out + 1] = e
end

local function label(class, status)
    class, status = type(class) == "string" and class:lower() or "", type(status) == "string" and status:lower() or ""
    return OUT[class] or OUT[status] or status ~= "" and status ~= "primary" and status or nil
end

local function groupOf(s) return tonumber(s.groupNumber or s.partyId) end

-- size: players per group, for a raid plan whose places carry no group number, so their order tells it.
local function readComp(comp, out, size)
    local grouped = false
    for _, s in ipairs(comp) do
        local g = type(s) == "table" and groupOf(s)
        if g and g >= 1 and g <= 8 then grouped = true break end
    end
    local byPlace = not grouped and size ~= nil and size >= 1
    for i, s in ipairs(comp) do
        local group, slot = math.floor((i - 1) / (size or 5)) + 1, i
        if byPlace and group > 8 then group = nil end
        if type(s) == "string" then
            add(out, s, nil, nil, nil, byPlace and group or nil, slot)
        elseif type(s) == "table" then
            local class = s.className or s.class
            local name, spec, why = s.name or s.userName or s.username, s.specName or s.spec, label(class, nil)
            if not byPlace then group, slot = groupOf(s), tonumber(s.slotNumber or s.slotId or s.position) or i end
            if group and group >= 1 and group <= 8 and (grouped or byPlace) then
                add(out, name, class, spec, nil, group, slot)
            else
                add(out, name, class, spec, why or (grouped or byPlace) and "bench" or nil)
            end
        end
    end
    return grouped or byPlace
end

local function readJSON(data, out)
    if type(data) ~= "table" then return end
    local plan = type(data.raidDrop) == "table" and data.raidDrop or nil
    local comp = type(data.slots) == "table" and data.slots or plan
    local signups = type(data.signUps) == "table" and data.signUps or type(data.signups) == "table" and data.signups or nil
    local hasComp = comp and readComp(comp, out, comp == plan and (tonumber(data.slotPerParty) or 5) or nil) or false
    for _, s in ipairs(type(data.raidDropBench) == "table" and data.raidDropBench or {}) do
        if type(s) == "table" then add(out, s.name or s.userName or s.username, s.className or s.class, s.specName or s.spec, "bench") end
    end
    local list = signups or (not comp and data) or nil
    if type(list) ~= "table" then return end
    for _, s in ipairs(list) do
        if type(s) == "string" then
            add(out, s)
        elseif type(s) == "table" then
            local class = s.className or s.class
            local why = label(class, s.status)
            if hasComp and not why then why = "unassigned" end
            add(out, s.name, class, s.specName or s.spec, why)
        end
    end
end

local function cells(line)
    local sep = line:find("\t") and "\t" or line:find(";") and ";" or ","
    local out, cell, quoted = {}, "", false
    for c in line:gmatch(".") do
        if c == '"' then quoted = not quoted
        elseif c == sep and not quoted then out[#out + 1], cell = cell, ""
        else cell = cell .. c end
    end
    out[#out + 1] = cell
    for i, c in ipairs(out) do out[i] = c:match("^%s*(.-)%s*$") end
    return out
end

ns.Cells = cells

local HEAD = { name = "name", username = "name", player = "name", character = "name", class = "class", classname = "class",
    spec = "spec", specname = "spec", status = "status" }

local function readText(text, out)
    local head
    for line in text:gmatch("[^\r\n]+") do
        local row = cells(line)
        local map = {}
        for i, c in ipairs(row) do
            local field = HEAD[c:lower()]
            if field and not map[field] then map[field] = i end
        end
        if map.name and #row > 1 and not head then
            head = map
            wipe(out)
            out.seen = {}
        elseif head then
            local class = head.class and row[head.class]
            add(out, row[head.name], class, head.spec and row[head.spec], label(class, head.status and row[head.status]))
        else
            for _, c in ipairs(row) do
                c = c:gsub("^[%s%d%.%)%-%*#@]+", "")
                if c:find("[%a\128-\255]") and not NOT_NAMES[c:lower()] then add(out, c) end
            end
        end
    end
end

-- Returns a list of players, or nil and the address where the data of a pasted link can be found.
function ns.ReadSignups(text)
    text = text:gsub("||", "|"):match("^%s*(.-)%s*$")
    local host, id = text:match("^https?://([^/%s]*raid%-helper[^/%s]*)/"), text:match("(%d%d%d%d%d%d%d%d%d%d+)")
    if (host and id) or text:match("^%d+$") == id and id then
        local plan = text:find("raidplan", 1, true) or text:find("/comp", 1, true)
        return nil, "https://" .. (host or "raid-helper.dev") .. (plan and "/api/raidplan/" or "/api/v4/events/") .. id
    end
    local out = { seen = {} }
    if text:find("^[{%[]%s*[{%[\"%]}]") then
        local ok, data = pcall(decode, text)
        if not ok then return nil, nil, "That text is not complete. Copy the whole page and paste it again." end
        if type(data) == "table" and data.status == "failed" then
            return nil, nil, "Raid-Helper answered: " .. tostring(data.reason) .. "."
        end
        readJSON(data, out)
    elseif not host then
        readText(text, out)
    end
    out.seen = nil
    if #out == 0 then return nil, nil, "No names found in that text." end
    local sorted = {}
    for _, on in ipairs({ true, false }) do
        for _, e in ipairs(out) do if e.on == on then sorted[#sorted + 1] = e end end
    end
    for _, e in ipairs(sorted) do e.char = character(e.raw) end
    return sorted
end

---------------------------------------------------------------- who is here

local function isMe(name) return name == ns.ShortName(UnitName("player")) end
local function here(e) return e.char ~= "" and ns.FindMember(e.char) or nil end
local function grouped() return IsInRaid() or IsInGroup() end

-- [name] = subgroup, in a raid.
local function subgroups()
    local out = {}
    for i = 1, IsInRaid() and GetNumGroupMembers() or 0 do
        local name, _, group = GetRaidRosterInfo(i)
        name = ns.ShortName(name)
        if name then out[name] = group end
    end
    return out
end

-- Should be in the raid now, and is not. Without a group nobody is missing yet.
local function isMissing(e) return e.on and (e.group or not e.label) and grouped() and not here(e) or false end

-- Group members no line stands for.
local function strangers()
    local known, out = {}, {}
    for _, e in ipairs(ns.db.signups) do known[e.char:lower()] = true end
    for _, m in ipairs(#ns.db.signups > 0 and grouped() and ns.roster or {}) do
        if not known[m.name:lower()] then out[#out + 1] = m end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- Somebody who joined can turn out to be one of the words in a Discord name.
local function rematch()
    for _, e in ipairs(ns.db.signups) do
        if not ns.db.aliases[e.raw:lower()] and not here(e) then
            local name = guess(e.raw)
            if ns.FindMember(name) then e.char = name end
        end
    end
end

-- Text, colour and whether an invite makes sense.
local function plainState(e)
    if e.char == "" then return "type a character", 0.95, 0.45, 0.4, false end
    local invite, member = ns.InviteState(e.char), ns.GuildMember(e.char)
    if invite == "waiting" or invite == "invited" then return invite, 0.31, 0.76, 0.97, invite == "invited" end
    if member and not member.online then return "offline", 0.55, 0.58, 0.62, false end
    if invite then return invite, 0.95, 0.45, 0.4, true end
    if e.label then return e.label, 0.95, 0.8, 0.35, true end
    if not member then return "not in guild", 0.7, 0.74, 0.8, true end
    return "online", 0.85, 0.88, 0.92, true
end
local function state(e, groups)
    local m = here(e)
    if m or isMe(e.char) then
        local now = m and groups and groups[m.name]
        if e.group and now and now ~= e.group then return "in group " .. now, 0.95, 0.8, 0.35, false end
        return "in the group", 0.4, 0.85, 0.45, false
    end
    local text, r, g, b, invite = plainState(e)
    if isMissing(e) then return "MISSING: " .. text, 1, 0.55, 0.5, invite end
    return text, r, g, b, invite
end

local function toInvite()
    local names, seen = {}, {}
    for _, e in ipairs(ns.db.signups) do
        if e.on and select(5, state(e)) and not seen[e.char] then
            names[#names + 1], seen[e.char] = e.char, true
        end
    end
    return names
end

---------------------------------------------------------------- arranging the raid like the composition

local MOVE_TRIES, MOVE_WAIT, MOVE_REFUSED = 3, 3, 5
-- { moves, refused, tries = { [name] = n }, name, at } while it runs. name: whose move the client has not shown yet, refused: in a row.
local job

-- [name in lower case] = group, or nil without a composition.
local function wantedGroups()
    local out
    for _, e in ipairs(ns.db.signups) do
        if e.group and e.char ~= "" then
            out = out or {}
            out[e.char:lower()] = out[e.char:lower()] or e.group
        end
    end
    return out
end

local function mayMove() return IsInRaid() and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) end

local function stopArranging(text)
    job = nil
    ns.Say(text)
    ns.RefreshImport()
end

-- One move at a time: the next one only once the game shows the last. Corrected names count straight away.
local function arrangeStep()
    if not job then return end
    if not mayMove() then stopArranging("Arranging stopped: that needs a raid, and leader or assistant.") return end
    if ns.Disbanding() or ns.db.regroup.till then stopArranging("Arranging stopped, the group is being rebuilt.") return end
    if InCombatLockdown() or UnitAffectingCombat("player") then return end -- goes on after the fight
    local want, raid, size = wantedGroups() or {}, {}, {}
    for i = 1, GetNumGroupMembers() do
        local name, _, group = GetRaidRosterInfo(i)
        name = ns.ShortName(name)
        if not name or name == UNKNOWNOBJECT then return end -- still loading
        raid[i] = { name = name, want = want[name:lower()], group = group }
        size[group] = (size[group] or 0) + 1
    end
    if job.name then
        local moved = true
        for _, p in ipairs(raid) do if p.name == job.name and p.want and p.want ~= p.group then moved = false end end
        if not moved and GetTime() - job.at < MOVE_WAIT then return end
        job.name = nil
        if moved then job.moves, job.refused = job.moves + 1, 0 else job.refused = job.refused + 1 end
        if job.refused >= MOVE_REFUSED then stopArranging("Arranging stopped after " .. job.moves .. " moves: the server does not move anybody right now. Try again in a moment.") return end
    end
    for i, p in ipairs(raid) do
        if p.want and p.want ~= p.group and (job.tries[p.name] or 0) < MOVE_TRIES then
            local full, swap = (size[p.want] or 0) >= 5, nil
            for j, o in ipairs(full and raid or {}) do -- best somebody who belongs where this player is now
                if o.group == p.want and o.want ~= o.group and (not swap or o.want == p.group) then swap = j end
            end
            if swap or not full then
                job.tries[p.name], job.name, job.at = (job.tries[p.name] or 0) + 1, p.name, GetTime()
                if swap then SwapRaidSubgroup(i, swap) else SetRaidSubgroup(i, p.want) end
                return
            end
        end
    end
    local wrong, gone = {}, 0
    for _, p in ipairs(raid) do if p.want and p.want ~= p.group then wrong[#wrong + 1] = p.name end end
    for _, e in ipairs(ns.db.signups) do if e.group and not here(e) then gone = gone + 1 end end
    stopArranging((job.moves == 0 and #wrong == 0 and "The groups already match the composition." or "Groups arranged, " .. job.moves .. " moves.")
        .. (#wrong > 0 and " Could not move: " .. table.concat(wrong, ", ") .. "." or "")
        .. (gone > 0 and " Not here yet: " .. gone .. ". Arrange again once they joined." or ""))
end
ns.On("GROUP_ROSTER_UPDATE", arrangeStep)
ns.Every(arrangeStep)
ns.OnFeature("invites", function() job = nil end)

-- A second click stops it.
function ns.ArrangeGroups()
    if job then stopArranging("Arranging stopped.") return end
    if not wantedGroups() then ns.Say("The list has no groups. Import a Raid-Helper composition first.") return end
    if not IsInRaid() then ns.Say("Groups can only be arranged in a raid. Convert the party first.") return end
    if not mayMove() then ns.Say("You need to be leader or assistant to move players.") return end
    if ns.Disbanding() or ns.db.regroup.till then ns.Say("Wait until Reinvite is finished, it restores the groups itself.") return end
    job = { moves = 0, refused = 0, tries = {} }
    if InCombatLockdown() or UnitAffectingCombat("player") then ns.Say("In combat. The groups are arranged after the fight.") end
    arrangeStep()
    ns.RefreshImport()
end
ns.Command("arrange", function() ns.ArrangeGroups() end)

---------------------------------------------------------------- list

local onlyProblems = false

local GROUP_ORDER = {
    { key = "unassigned", title = "Signed up (not in comp)", r = 0.7, g = 0.76, b = 0.82 },
    { key = "bench", title = "Bench", r = 0.95, g = 0.78, b = 0.35 },
    { key = "tentative", title = "Tentative", r = 0.95, g = 0.78, b = 0.35 },
    { key = "late", title = "Late", r = 0.95, g = 0.78, b = 0.35 },
    { key = "absent", title = "Absent", r = 0.95, g = 0.45, b = 0.45 },
    { key = "declined", title = "Declined", r = 0.95, g = 0.45, b = 0.45 },
}

-- groups: who is in which subgroup. others: group members without a line, shown on top.
local function buildDisplay(list, groups, others)
    local byGroup, signed, byLabel, extra = {}, {}, {}, {}
    local known = {}
    for _, g in ipairs(GROUP_ORDER) do known[g.key] = true end
    for _, e in ipairs(list) do
        if e.group then
            byGroup[e.group] = byGroup[e.group] or {}
            byGroup[e.group][#byGroup[e.group] + 1] = e
        elseif not e.label then
            signed[#signed + 1] = e
        else
            local k = e.label:lower()
            if not byLabel[k] then
                byLabel[k] = {}
                if not known[k] then extra[#extra + 1] = k end
            end
            byLabel[k][#byLabel[k] + 1] = e
        end
    end
    local out = {}
    local function push(title, items, r, g, b)
        if not items or #items == 0 then return end
        local gone, moved = 0, 0
        for _, e in ipairs(items) do
            local m = here(e)
            if isMissing(e) then gone = gone + 1 elseif e.group and m and groups[m.name] and groups[m.name] ~= e.group then moved = moved + 1 end
        end
        if onlyProblems and gone + moved == 0 then return end
        out[#out + 1] = { head = title .. " (" .. #items .. ")" .. (gone > 0 and "  |cffff5a4d" .. gone .. " missing|r" or "")
            .. (moved > 0 and "  |cfff2cc59" .. moved .. " in another group|r" or ""), items = items, r = r, g = g, b = b }
        for _, e in ipairs(items) do
            local m = here(e)
            if not onlyProblems or isMissing(e) or e.group and m and groups[m.name] and groups[m.name] ~= e.group then out[#out + 1] = { entry = e } end
        end
    end
    if #others > 0 then
        out[1] = { head = "In the group, but not on the list (" .. #others .. ")", r = 1, g = 0.7, b = 0.3 }
        for _, m in ipairs(others) do out[#out + 1] = { stranger = m } end
    end
    for g = 1, 8 do
        if byGroup[g] then
            table.sort(byGroup[g], function(a, b) return (a.slot or 0) < (b.slot or 0) end)
            push("Group " .. g, byGroup[g], 0.31, 0.76, 0.97)
        end
    end
    push("Signed up", signed, 0.4, 0.85, 0.45)
    for _, g in ipairs(GROUP_ORDER) do push(g.title, byLabel[g.key], g.r, g.g, g.b) end
    table.sort(extra)
    for _, k in ipairs(extra) do push(capital(k), byLabel[k], 0.7, 0.76, 0.82) end
    return out
end

local function paintAlert(list, others)
    local due, gone, moved, groups = 0, 0, 0, subgroups()
    for _, e in ipairs(list) do
        local m = here(e)
        if e.on and (e.group or not e.label) then due = due + 1 end
        if isMissing(e) then gone = gone + 1 end
        if e.group and m and groups[m.name] and groups[m.name] ~= e.group then moved = moved + 1 end
    end
    local a = win.alert
    local trouble = gone + #others + moved > 0
    if #list == 0 or not grouped() then
        a.text:SetText(#list == 0 and "" or "Not in a group yet. Who is missing shows here once you are.")
        a.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
    elseif trouble then
        local parts = {}
        if gone > 0 then parts[#parts + 1] = gone .. " of " .. due .. " MISSING" end
        if #others > 0 then parts[#parts + 1] = #others .. " here, not on the list" end
        if moved > 0 then parts[#parts + 1] = moved .. " in another group" end
        a.text:SetText(table.concat(parts, "   |   "))
        if gone + #others > 0 then a.bg:SetVertexColor(0.55, 0.1, 0.08, 1) else a.bg:SetVertexColor(0.42, 0.32, 0.05, 1) end
    else
        a.text:SetText("Everybody is here" .. (due > 0 and " (" .. due .. ")." or "."))
        a.bg:SetVertexColor(0.08, 0.3, 0.14, 1)
    end
    a.only.text:SetText(onlyProblems and "Show all" or "Only problems")
    a.only:SetShown(#list > 0 and (trouble or onlyProblems))
end

function ns.RefreshImport()
    if not win or not win:IsShown() then return end
    rematch()
    local list, groups, others = ns.db.signups, subgroups(), strangers()
    local display = buildDisplay(list, groups, others)
    local last = math.max(0, #display - ROWS)
    offset = math.max(0, math.min(offset, last))
    win.scroll:SetShown(last > 0)
    win.filling = true
    win.scroll:SetMinMaxValues(0, math.max(1, last))
    win.scroll:SetValue(offset)
    win.filling = false
    local ticked, count = 0, 0
    for _, e in ipairs(list) do
        if e.on then ticked = ticked + 1 end
        if here(e) or isMe(e.char) then count = count + 1 end
    end
    for i, row in ipairs(rows) do
        local d = display[i + offset]
        local e, m = d and d.entry or nil, d and d.stranger or nil
        row.entry, row.stranger = e, m
        row.groupItems = d and d.items or nil
        row:SetShown(d ~= nil)
        row.box:SetShown(e ~= nil)
        row.tick:SetShown(e ~= nil and e.on)
        row.char:SetShown(e ~= nil)
        row.edge:Hide()
        row.pick:SetShown(m ~= nil or e ~= nil and isMissing(e))
        row.pick.text:SetText("Match")
        if d and d.head then
            row.bg:SetVertexColor(0.14, 0.17, 0.22, 1)
            row.state:SetText("")
            row.raw:ClearAllPoints()
            row.raw:SetPoint("LEFT", 8, 0)
            row.raw:SetWidth(480)
            row.raw:SetText(d.head)
            row.raw:SetTextColor(d.r, d.g, d.b)
        elseif d then
            local who = e or m
            local c = who.class and RAID_CLASS_COLORS[who.class]
            row.raw:ClearAllPoints()
            row.raw:SetPoint("LEFT", 24, 0)
            row.raw:SetWidth(170)
            row.raw:SetText(e and e.raw:gsub("|", "||") .. "" or m.name)
            if c then row.raw:SetTextColor(c.r, c.g, c.b) else row.raw:SetTextColor(0.85, 0.88, 0.92) end
            if m then
                row.bg:SetVertexColor(0.36, 0.22, 0.05, 1)
                row.edge:SetVertexColor(1, 0.65, 0.2, 1)
                row.edge:Show()
                row.state:SetText("who is this?" .. (groups[m.name] and " Group " .. groups[m.name] or ""))
                row.state:SetTextColor(1, 0.8, 0.5)
            else
                local text, r, g, b = state(e, groups)
                if isMissing(e) then
                    row.bg:SetVertexColor(0.4, 0.08, 0.07, 1)
                    row.edge:SetVertexColor(1, 0.25, 0.2, 1)
                    row.edge:Show()
                else
                    row.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
                end
                if not row.char:HasFocus() then row.char:SetText(e.char) end
                row.state:SetText(text)
                row.state:SetTextColor(r, g, b)
            end
        end
    end
    local n = #toInvite()
    win.invite.text:SetText(n > 0 and "Invite " .. n or "Invite")
    win.arrange.text:SetText(job and "Stop arranging" or "Arrange groups")
    win.arrange:SetShown(wantedGroups() ~= nil)
    win.total:SetText(#list == 0 and "" or string.format("%d on the list, %d ticked, %d here", #list, ticked, count))
    paintAlert(list, others)
end

-- exact: the name of a group member, chosen from the list.
local function setCharacter(e, text, exact)
    local name = text:match("^%s*(.-)%s*$")
    if name == e.char and not exact then return end
    name = ns.ShortName(name) or ""
    ns.db.aliases[e.raw:lower()] = name ~= "" and (exact and name or capital(name)) or nil
    e.char = character(e.raw)
end

local function dropFocus()
    for _, row in ipairs(rows) do row.char:ClearFocus() end
end

local function hint(text) win.hint:SetText(text) end

---------------------------------------------------------------- matching by hand

-- For a missing line: who of the group it is. For somebody without a line: which line is his.
local chooser
local CHOICES = 40
local function choose(row)
    local entry, member, items = row.entry, row.stranger, {}
    if not entry and not member then return end
    if not chooser then
        chooser = ns.LootPanel("CrusaderRaidToolsMatch", "", 420, 100, { fixed = true })
        ns.MakeMovable(chooser, chooser.head, "CrusaderRaidToolsMatch")
        chooser.note = ns.Text(chooser, 11)
        chooser.note:SetPoint("TOPLEFT", 8, -32)
        chooser.note:SetWidth(404)
        chooser.names = {}
        for i = 1, CHOICES do
            local b = ns.TextButton(chooser, "", 200, function(self)
                chooser:Hide()
                setCharacter(self.entry, self.name, true)
                ns.RefreshImport()
            end)
            b:SetHeight(18)
            b:SetPoint("TOPLEFT", 8 + (i - 1) % 2 * 204, -52 - math.floor((i - 1) / 2) * 20)
            chooser.names[i] = b
        end
        if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsMatch" end
        win:HookScript("OnHide", function() chooser:Hide() end)
    end
    local class = (entry or member).class
    if entry then
        for _, m in ipairs(strangers()) do items[#items + 1] = { entry = entry, name = m.name, text = m.name, class = m.class } end
    else
        for _, e in ipairs(ns.db.signups) do
            if not here(e) then items[#items + 1] = { entry = e, name = member.name, text = e.raw:gsub("|", "||") .. "", class = e.class, due = isMissing(e) } end
        end
    end
    for i, it in ipairs(items) do it.at, it.rank = i, (it.class == class and class and 0 or 2) + (it.due and 0 or 1) end
    table.sort(items, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.at < b.at end)
    chooser.title:SetText(entry and "Who is " .. entry.raw:gsub("|", "||") .. "?" or "Which line is " .. member.name .. "?")
    chooser.note:SetText(#items == 0 and (entry and "Everybody in the group has a line already. Type the name instead." or "Every line on the list is here already.")
        or "The same class comes first. Your choice is remembered for the next raid.")
    for i, b in ipairs(chooser.names) do
        local it = items[i]
        b:SetShown(it ~= nil)
        if it then
            local c = RAID_CLASS_COLORS[it.class or ""] or { r = 0.85, g = 0.88, b = 0.92 }
            b.entry, b.name = it.entry, it.name
            b.text:SetText(it.text)
            b.text:SetTextColor(c.r, c.g, c.b)
        end
    end
    chooser:SetHeight(60 + math.ceil(math.min(#items, CHOICES) / 2) * 20)
    chooser:ClearAllPoints()
    chooser:SetPoint("TOPLEFT", row.pick, "BOTTOMLEFT", 0, -4)
    chooser:Show()
    ns.Front(chooser)
end

local START = "Paste a Raid-Helper link, its event data or a CSV. Or type names separated by commas: Pfent, Baubau, Leafy. "
    .. "Then press Read."

-- "Pfent Baubau Leafy" would otherwise be read as one odd Discord name.
local function commasMissing(text)
    if not text:find("^[%a\128-\255%s]+$") or text:find("[\r\n\t]") then return false end
    local words, members = 0, 0
    for word in text:gmatch("%S+") do
        words = words + 1
        if ns.GuildMember(word) then members = members + 1 end
    end
    return words >= 3 or words == 2 and members == 2
end

local function read()
    local text = win.paste:GetText() or ""
    if not text:find("%S") then hint(START) return end
    dropFocus()
    ns.ReadRoster()
    if commasMissing(text:match("^%s*(.-)%s*$")) then
        hint("Names have to be separated by commas, not spaces: " .. text:match("^%s*(.-)%s*$"):gsub("%s+", ", "))
        return
    end
    local list, address, problem = ns.ReadSignups(text)
    if address then
        win.paste:SetText(address)
        win.paste:SetFocus()
        win.paste:HighlightText()
        hint("Addons cannot open links. Press Ctrl+C, open this address in your browser, copy everything there (Ctrl+A, Ctrl+C), "
            .. "paste it here and press Read again.")
    elseif not list then
        hint(problem)
    else
        ns.db.signups, offset = list, 0
        win.paste:SetText("")
        win.paste:ClearFocus()
        hint("Tick who to invite. Wrong character? Click its name and type, or press Match once he is in the group; it is remembered.")
    end
    ns.RefreshImport()
end

local function inviteAll()
    dropFocus()
    if not ns.CanInvite() then ns.Say("You need to be leader or assistant to invite.") return end
    local names = toInvite()
    if #names == 0 then ns.Say("Nobody ticked can be invited right now.") return end
    ns.QueueInvites(names)
    ns.Say("Inviting " .. #names .. (#names == 1 and " player." or " players.")
        .. (not IsInRaid() and #names > 4 and " The first four go out now, the rest once somebody joined." or ""))
    ns.RefreshImport()
end

local function createRow(i)
    local row = CreateFrame("Button", nil, win)
    row:SetSize(504, ROW_H - 1)
    row:SetPoint("TOPLEFT", 10, -172 - (i - 1) * ROW_H)
    row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
    row.bg:SetAllPoints()
    row.edge = ns.Fill(row, "ARTWORK", 1, 0.25, 0.2, 1)
    row.edge:SetPoint("LEFT")
    row.edge:SetSize(3, ROW_H - 1)
    row.box = ns.Fill(row, "ARTWORK", 0.2, 0.23, 0.28, 1)
    row.box:SetSize(12, 12)
    row.box:SetPoint("LEFT", 6, 0)
    row.tick = ns.Fill(row, "OVERLAY", 0.31, 0.76, 0.97, 1)
    row.tick:SetSize(7, 7)
    row.tick:SetPoint("CENTER", row.box)
    row.raw = ns.Text(row, 12)
    row.raw:SetPoint("LEFT", 24, 0)
    row.raw:SetWidth(170)
    row.char = ns.EditBox(row, 120, ROW_H - 3)
    row.char:SetPoint("LEFT", 200, 0)
    row.state = ns.Text(row, 11)
    row.state:SetPoint("LEFT", 330, 0)
    row.state:SetWidth(122)
    row.pick = ns.TextButton(row, "Match", 46, function() dropFocus() choose(row) end)
    row.pick:SetHeight(ROW_H - 4)
    row.pick:SetPoint("RIGHT", -2, 0)
    row:SetScript("OnClick", function()
        if row.groupItems then
            local anyOff = false
            for _, e in ipairs(row.groupItems) do if not e.on then anyOff = true break end end
            for _, e in ipairs(row.groupItems) do e.on = anyOff end
            ns.RefreshImport()
            return
        end
        if not row.entry then return end
        row.entry.on = not row.entry.on
        ns.RefreshImport()
    end)
    row.char:SetScript("OnEnterPressed", function() row.char:ClearFocus() end)
    row.char:SetScript("OnEscapePressed", function()
        if row.entry then row.char:SetText(row.entry.char) end
        row.char:ClearFocus()
    end)
    row.char:SetScript("OnEditFocusLost", function()
        if not row.entry then return end
        setCharacter(row.entry, row.char:GetText())
        row.char:SetText(row.entry.char)
        ns.RefreshImport()
    end)
    rows[i] = row
end

local function create()
    win = ns.Window("CrusaderRaidToolsImport", "Invite from Raid-Helper or a list", 540, 548)
    win.hint = ns.Text(win, 11)
    win.hint:SetPoint("TOPLEFT", 10, -34)
    win.hint:SetWidth(520)
    win.hint:SetWordWrap(true)
    win.hint:SetTextColor(0.7, 0.76, 0.82)

    local scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", 10, -78)
    scroll:SetSize(450, 46)
    local back = ns.Fill(scroll, "BACKGROUND", 0.02, 0.03, 0.04, 1)
    back:SetAllPoints()
    local paste = ns.EditBox(scroll, 450, 46)
    win.paste = paste
    paste:SetMultiLine(true)
    paste:SetMaxLetters(0)
    scroll:SetScrollChild(paste)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() paste:SetFocus() end)
    paste:SetScript("OnCursorChanged", function(_, _, y, _, height)
        scroll:SetVerticalScroll(math.max(0, -y + height - 46))
    end)
    ns.TextButton(win, "Read", 60, read):SetPoint("TOPLEFT", 470, -78)
    ns.TextButton(win, "Clear", 60, function()
        dropFocus()
        paste:SetText("")
        ns.db.signups = {}
        hint(START)
        ns.RefreshImport()
    end):SetPoint("TOPLEFT", 470, -102)

    win.alert = CreateFrame("Frame", nil, win)
    win.alert:SetPoint("TOPLEFT", 10, -130)
    win.alert:SetSize(520, 22)
    win.alert.bg = ns.Fill(win.alert, "BACKGROUND", 0.1, 0.12, 0.15, 1)
    win.alert.bg:SetAllPoints()
    win.alert.text = ns.Text(win.alert, 13)
    win.alert.text:SetPoint("LEFT", 8, 0)
    win.alert.only = ns.TextButton(win.alert, "", 96, function()
        dropFocus()
        onlyProblems, offset = not onlyProblems, 0
        ns.RefreshImport()
    end)
    win.alert.only:SetHeight(18)
    win.alert.only:SetPoint("RIGHT", -2, 0)

    for i, title in ipairs({ "Signed up as", "Character", "Status" }) do
        local fs = ns.Text(win, 10)
        fs:SetPoint("TOPLEFT", ({ 34, 215, 340 })[i], -157)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(title)
    end
    for i = 1, ROWS do createRow(i) end
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", 518, -172)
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
        dropFocus()
        offset = value
        ns.RefreshImport()
    end)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta)
        dropFocus()
        offset = offset - delta * 3
        ns.RefreshImport()
    end)
    win.total = ns.Text(win, 11)
    win.total:SetPoint("BOTTOMLEFT", 10, 50)
    win.total:SetTextColor(0.6, 0.66, 0.72)
    win.invite = ns.TextButton(win, "Invite", 100, inviteAll)
    win.invite:SetPoint("BOTTOMRIGHT", -10, 46)
    win.arrange = ns.TextButton(win, "Arrange groups", 110, function() dropFocus() ns.ArrangeGroups() end)
    win.arrange:SetPoint("BOTTOMRIGHT", -116, 46)
    win.arrange:HookScript("OnEnter", function()
        GameTooltip:SetOwner(win.arrange, "ANCHOR_TOP")
        GameTooltip:AddLine("Moves everybody into the group of the composition", 1, 1, 1)
        GameTooltip:AddLine("Needs leader or assistant. Players without a place only move to make room.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    win.arrange:HookScript("OnLeave", function() GameTooltip:Hide() end)
    local line = ns.Fill(win, "ARTWORK", 0.2, 0.23, 0.28, 1)
    line:SetPoint("BOTTOMLEFT", 10, 38)
    line:SetSize(520, 1)
    local note = ns.Text(win, 11)
    note:SetPoint("BOTTOMLEFT", 10, 14)
    note:SetTextColor(0.6, 0.66, 0.72)
    note:SetText("Same group again: Disband saves it first.")
    ns.TextButton(win, "Disband", 90, function() ns.Disband() end):SetPoint("BOTTOMRIGHT", -104, 10)
    ns.TextButton(win, "Reinvite", 90, function() ns.Reinvite() end):SetPoint("BOTTOMRIGHT", -10, 10)
    hint(START)
end

function ns.ShowImport()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.RequestRoster()
    ns.RefreshImport()
end

ns.Every(function()
    if not win or not win:IsShown() then return end
    ns.RequestRoster()
    ns.RefreshImport()
end)
