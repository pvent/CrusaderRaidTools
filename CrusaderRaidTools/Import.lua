-- Invites from a pasted Raid-Helper event or comp, a CSV or a list of names.
local _, ns = ...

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
            list("]", function() t[#t + 1] = value() end)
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

-- Discord names look like "Pfent | Holy" or "[GM] Bob/Pfent". A guild member in there wins, otherwise the first word.
local function guess(raw)
    local first
    for word in raw:gsub("[\226-\247][\128-\191]*", " "):gmatch("[%a\128-\255]+") do
        local member = ns.GuildMember(word)
        if member then return member.name end
        if not first and #word >= 2 then first = capital(word) end
    end
    return first or ""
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

local function readComp(comp, out)
    local grouped = false
    for _, s in ipairs(comp) do
        if type(s) == "table" then
            local g = tonumber(s.groupNumber or s.partyId)
            if g and g >= 1 and g <= 8 then grouped = true break end
        end
    end
    for i, s in ipairs(comp) do
        if type(s) == "string" then
            add(out, s)
        elseif type(s) == "table" then
            local class = s.className or s.class
            local group = tonumber(s.groupNumber or s.partyId)
            local slot = tonumber(s.slotNumber or s.slotId or s.position) or i
            local why = label(class, nil)
            if grouped then
                if group and group >= 1 and group <= 8 then
                    add(out, s.name, class, s.specName or s.spec, nil, group, slot)
                else
                    add(out, s.name, class, s.specName or s.spec, why or "bench")
                end
            else
                add(out, s.name, class, s.specName or s.spec, why)
            end
        end
    end
    return grouped
end

local function readJSON(data, out)
    if type(data) ~= "table" then return end
    local comp = type(data.slots) == "table" and data.slots or type(data.raidDrop) == "table" and data.raidDrop or nil
    local signups = type(data.signUps) == "table" and data.signUps or type(data.signups) == "table" and data.signups or nil
    local hasComp = comp and readComp(comp, out) or false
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

---------------------------------------------------------------- list

local function isMe(name) return name == ns.ShortName(UnitName("player")) end

-- Text, colour and whether an invite makes sense.
local function state(e)
    if e.char == "" then return "type a character", 0.95, 0.45, 0.4, false end
    if isMe(e.char) or ns.InGroup(e.char) then return "in the group", 0.4, 0.85, 0.45, false end
    local invite, member = ns.InviteState(e.char), ns.GuildMember(e.char)
    if invite == "waiting" or invite == "invited" then return invite, 0.31, 0.76, 0.97, invite == "invited" end
    if member and not member.online then return "offline", 0.55, 0.58, 0.62, false end
    if invite then return invite, 0.95, 0.45, 0.4, true end
    if e.label then return e.label, 0.95, 0.8, 0.35, true end
    if not member then return "not in guild", 0.7, 0.74, 0.8, true end
    return "online", 0.85, 0.88, 0.92, true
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

local GROUP_ORDER = {
    { key = "unassigned", title = "Signed up (not in comp)", r = 0.7, g = 0.76, b = 0.82 },
    { key = "bench", title = "Bench", r = 0.95, g = 0.78, b = 0.35 },
    { key = "tentative", title = "Tentative", r = 0.95, g = 0.78, b = 0.35 },
    { key = "late", title = "Late", r = 0.95, g = 0.78, b = 0.35 },
    { key = "absent", title = "Absent", r = 0.95, g = 0.45, b = 0.45 },
    { key = "declined", title = "Declined", r = 0.95, g = 0.45, b = 0.45 },
}

local function buildDisplay(list)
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
        out[#out + 1] = { head = title .. " (" .. #items .. ")", items = items, r = r, g = g, b = b }
        for _, e in ipairs(items) do out[#out + 1] = { entry = e } end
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

function ns.RefreshImport()
    if not win or not win:IsShown() then return end
    local list = ns.db.signups
    local display = buildDisplay(list)
    local last = math.max(0, #display - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
    local ticked, here = 0, 0
    for _, e in ipairs(list) do
        if e.on then ticked = ticked + 1 end
        if e.char ~= "" and (isMe(e.char) or ns.InGroup(e.char)) then here = here + 1 end
    end
    for i, row in ipairs(rows) do
        local d = display[i + offset]
        row.entry = d and d.entry or nil
        row.groupItems = d and d.items or nil
        row:SetShown(d ~= nil)
        if d and d.head then
            row.bg:SetVertexColor(0.14, 0.17, 0.22, 1)
            row.box:Hide()
            row.tick:Hide()
            row.char:Hide()
            row.state:SetText("")
            row.raw:ClearAllPoints()
            row.raw:SetPoint("LEFT", 8, 0)
            row.raw:SetWidth(404)
            row.raw:SetText(d.head)
            row.raw:SetTextColor(d.r, d.g, d.b)
        elseif d and d.entry then
            local e = d.entry
            local text, r, g, b = state(e)
            local c = e.class and RAID_CLASS_COLORS[e.class]
            row.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
            row.box:Show()
            row.tick:SetShown(e.on)
            row.char:Show()
            row.raw:ClearAllPoints()
            row.raw:SetPoint("LEFT", 24, 0)
            row.raw:SetWidth(170)
            row.raw:SetText(e.raw:gsub("|", "||") .. "")
            if c then row.raw:SetTextColor(c.r, c.g, c.b) else row.raw:SetTextColor(0.85, 0.88, 0.92) end
            if not row.char:HasFocus() then row.char:SetText(e.char) end
            row.state:SetText(text)
            row.state:SetTextColor(r, g, b)
        end
    end
    local n = #toInvite()
    win.invite.text:SetText(n > 0 and "Invite " .. n or "Invite")
    win.total:SetText(#list == 0 and "" or string.format("%d on the list, %d ticked, %d in the group%s", #list, ticked, here,
        #display > ROWS and ". Scroll for more." or "."))
end

local function setCharacter(e, text)
    local name = text:match("^%s*(.-)%s*$")
    if name == e.char then return end
    name = ns.ShortName(name) or ""
    ns.db.aliases[e.raw:lower()] = name ~= "" and capital(name) or nil
    e.char = character(e.raw)
end

local function dropFocus()
    for _, row in ipairs(rows) do row.char:ClearFocus() end
end

local function hint(text) win.hint:SetText(text) end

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
        hint("Tick who to invite. Click a character name to correct it; it is remembered.")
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
    row:SetSize(424, ROW_H - 1)
    row:SetPoint("TOPLEFT", 10, -150 - (i - 1) * ROW_H)
    row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
    row.bg:SetAllPoints()
    row.box = ns.Fill(row, "ARTWORK", 0.2, 0.23, 0.28, 1)
    row.box:SetSize(12, 12)
    row.box:SetPoint("LEFT", 4, 0)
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
    row.state:SetWidth(90)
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
    win = ns.Window("CrusaderRaidToolsImport", "Invite from Raid-Helper or a list", 460, 526)
    win.hint = ns.Text(win, 11)
    win.hint:SetPoint("TOPLEFT", 10, -34)
    win.hint:SetWidth(440)
    win.hint:SetWordWrap(true)
    win.hint:SetTextColor(0.7, 0.76, 0.82)

    local scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", 10, -78)
    scroll:SetSize(370, 46)
    local back = ns.Fill(scroll, "BACKGROUND", 0.02, 0.03, 0.04, 1)
    back:SetAllPoints()
    local paste = ns.EditBox(scroll, 370, 46)
    win.paste = paste
    paste:SetMultiLine(true)
    paste:SetMaxLetters(0)
    scroll:SetScrollChild(paste)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() paste:SetFocus() end)
    paste:SetScript("OnCursorChanged", function(_, _, y, _, height)
        scroll:SetVerticalScroll(math.max(0, -y + height - 46))
    end)
    ns.TextButton(win, "Read", 60, read):SetPoint("TOPLEFT", 390, -78)
    ns.TextButton(win, "Clear", 60, function()
        dropFocus()
        paste:SetText("")
        ns.db.signups = {}
        hint(START)
        ns.RefreshImport()
    end):SetPoint("TOPLEFT", 390, -102)

    for i, title in ipairs({ "Signed up as", "Character", "Status" }) do
        local fs = ns.Text(win, 10)
        fs:SetPoint("TOPLEFT", ({ 34, 215, 340 })[i], -134)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(title)
    end
    for i = 1, ROWS do createRow(i) end
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", 438, -150)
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
    local line = ns.Fill(win, "ARTWORK", 0.2, 0.23, 0.28, 1)
    line:SetPoint("BOTTOMLEFT", 10, 38)
    line:SetSize(440, 1)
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
