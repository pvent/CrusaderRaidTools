-- Soft reserves: reads the export of softres.it (or a similar site), and the Rolls page of the window.
local _, ns = ...
ns.Feature("rolls")

---------------------------------------------------------------- unpacking

local B64 = { [45] = 62, [95] = 63 } -- "-" and "_" of the web-safe variant
for i = 1, 64 do B64[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(i)] = i - 1 end

local function base64(text)
    local out, hold, have = {}, 0, 0
    for i = 1, #text do
        local v = B64[text:byte(i)]
        if v then
            hold, have = hold * 64 + v, have + 6
            if have >= 8 then
                have = have - 8
                local b = math.floor(hold / 2 ^ have)
                hold, out[#out + 1] = hold - b * 2 ^ have, string.char(b)
            end
        end
    end
    return table.concat(out)
end

-- Deflate (RFC 1951). Base and extra bits of the length and distance codes.
local LEN, LEN_BITS = {}, {}
local DIST, DIST_BITS = {}, {}
do
    local at = 3
    for i = 0, 27 do
        LEN_BITS[i] = i < 8 and 0 or math.floor(i / 4) - 1
        LEN[i], at = at, at + 2 ^ LEN_BITS[i]
    end
    LEN[28], LEN_BITS[28] = 258, 0
    at = 1
    for i = 0, 29 do
        DIST_BITS[i] = i < 4 and 0 or math.floor(i / 2) - 1
        DIST[i], at = at, at + 2 ^ DIST_BITS[i]
    end
end
local CODE_ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function huffman(lengths, from, count)
    local n, start, sorted = {}, { 0 }, {}
    for l = 0, 15 do n[l] = 0 end
    for i = 0, count - 1 do n[lengths[from + i]] = n[lengths[from + i]] + 1 end
    for l = 1, 14 do start[l + 1] = start[l] + n[l] end
    for i = 0, count - 1 do
        local l = lengths[from + i]
        if l > 0 then sorted[start[l]], start[l] = i, start[l] + 1 end
    end
    return { n = n, sorted = sorted }
end

local function inflate(data, pos)
    local hold, have, out = 0, 0, {}
    local function bits(n)
        while have < n do
            hold, have, pos = hold + (data:byte(pos) or error("incomplete", 0)) * 2 ^ have, have + 8, pos + 1
        end
        local v = hold % 2 ^ n
        hold, have = (hold - v) / 2 ^ n, have - n
        return v
    end
    local function symbol(t)
        local code, first, index = 0, 0, 0
        for l = 1, 15 do
            code = code + bits(1)
            local n = t.n[l]
            if code - n < first then return t.sorted[index + code - first] end
            index, first, code = index + n, (first + n) * 2, code * 2
        end
        error("bad data", 0)
    end
    local function trees()
        local lits, dists, codes, lengths = bits(5) + 257, bits(5) + 1, bits(4) + 4, {}
        for i = 0, 18 do lengths[i] = 0 end
        for i = 1, codes do lengths[CODE_ORDER[i]] = bits(3) end
        local t, i = huffman(lengths, 0, 19), 0
        lengths = {}
        while i < lits + dists do
            local s = symbol(t)
            if s < 16 then
                lengths[i], i = s, i + 1
            else
                local value = s == 16 and (lengths[i - 1] or error("bad data", 0)) or 0
                for _ = 1, s == 16 and 3 + bits(2) or s == 17 and 3 + bits(3) or 11 + bits(7) do lengths[i], i = value, i + 1 end
            end
        end
        return huffman(lengths, 0, lits), huffman(lengths, lits, dists)
    end
    local function fixed()
        local lengths = {}
        for i = 0, 287 do lengths[i] = i < 144 and 8 or i < 256 and 9 or i < 280 and 7 or 8 end
        for i = 288, 317 do lengths[i] = 5 end
        return huffman(lengths, 0, 288), huffman(lengths, 288, 30)
    end
    repeat
        local last, kind = bits(1), bits(2)
        if kind == 0 then
            hold, have = 0, 0
            local low, high = data:byte(pos, pos + 1)
            if not high then error("incomplete", 0) end
            local n = low + high * 256
            for i = pos + 4, pos + 3 + n do out[#out + 1] = data:sub(i, i) end
            pos = pos + 4 + n
        elseif kind == 3 then
            error("bad data", 0)
        else
            local lit, dist
            if kind == 1 then lit, dist = fixed() else lit, dist = trees() end
            while true do
                local s = symbol(lit)
                if s < 256 then
                    out[#out + 1] = string.char(s)
                elseif s == 256 then
                    break
                else
                    if not LEN[s - 257] then error("bad data", 0) end
                    local n = LEN[s - 257] + bits(LEN_BITS[s - 257])
                    local d = symbol(dist)
                    local back = #out - (DIST[d] + bits(DIST_BITS[d]))
                    if back < 0 then error("bad data", 0) end
                    for i = back + 1, back + n do out[#out + 1] = out[i] end
                end
            end
        end
    until last == 1
    return table.concat(out)
end

---------------------------------------------------------------- reading an export

local function newResult() return { players = {}, seen = {}, hard = {} } end

local function addReserve(out, raw, class, id, note)
    raw, id = type(raw) == "string" and raw:match("^%s*(.-)%s*$") or "", tonumber(id)
    if raw == "" or not id then return end
    local p = out.seen[raw:lower()]
    if not p then
        class = type(class) == "string" and class:upper():gsub("%s", "") or nil
        p = { raw = raw, class = class and RAID_CLASS_COLORS[class] and class or nil, items = {}, note = type(note) == "string" and note ~= "" and note or nil }
        out.seen[raw:lower()] = p
        out.players[#out.players + 1] = p
    end
    p.items[#p.items + 1] = id
end

local function itemId(it) return type(it) == "table" and tonumber(it.id or it.itemId or it.item_id) or tonumber(it) end

-- softres.it and raidres.top use the same field names; "reserved" is the raw answer of the softres.it address.
local function fromJSON(text)
    local data = ns.DecodeJSON(text)
    local list = type(data) == "table" and (data.softreserves or data.softReserves or data.reserved)
    if type(list) ~= "table" then return end
    local out = newResult()
    for _, p in ipairs(list) do
        if type(p) == "table" then
            for _, it in ipairs(type(p.items) == "table" and p.items or {}) do addReserve(out, p.name, p.class, itemId(it), p.note) end
        end
    end
    local hard = data.hardreserves or data.hardReserves
    for _, it in ipairs(type(hard) == "table" and hard or {}) do
        local id = itemId(it)
        if id then out.hard[id] = type(it) == "table" and (it["for"] ~= "" and it["for"] or it.note) or "" end
        if id and type(out.hard[id]) ~= "string" then out.hard[id] = "" end
    end
    return out
end

local HEAD = { itemid = "id", id = "id", name = "name", player = "name", character = "name", class = "class", note = "note" }
local function fromCSV(text)
    local out, head = newResult(), nil
    for line in text:gmatch("[^\r\n]+") do
        local row, map = ns.Cells(line), {}
        for i, c in ipairs(row) do
            local field = HEAD[c:lower():gsub("[%s_]", "")]
            if field and not map[field] then map[field] = i end
        end
        if not head and map.id and map.name then
            head = map
        elseif head then
            addReserve(out, row[head.name], head.class and row[head.class], row[head.id], head.note and row[head.note])
        else -- without titles: item id, name, class
            local id, name
            for i, c in ipairs(row) do
                if not id and c:find("^%d+$") then id = c elseif id and not name and c:find("[%a\128-\255]") then name = i end
            end
            if name then addReserve(out, row[name], row[name + 1], id) end
        end
    end
    return out
end

local function fromPacked(text)
    if text:find("[^%w%+/%-_=%s]") then return end
    local data = base64(text)
    local a, b = data:byte(1, 2)
    if a and b and a % 16 == 8 and (a * 256 + b) % 31 == 0 then data = inflate(data, 3) end
    return data:find("^%s*{") and fromJSON(data) or nil
end

-- Tried from the top. To support another site, add a function that takes the text and returns
-- { players = { { raw = name, class, items = { ids } } }, hard = { [id] = note } }, or nothing.
ns.RESERVE_READERS = {
    { name = "softres.it", read = fromPacked },
    { name = "JSON", read = function(text) if text:find("^{") then return fromJSON(text) end end },
    { name = "CSV", read = fromCSV },
}

-- Returns the reserves, or nil and what to do.
function ns.ReadReserves(text)
    text = text:match("^%s*(.-)%s*$")
    if text:find("^https?://") then
        return nil, "Addons cannot open links. On softres.it choose Addon Export, then Gargul (or the CSV), copy everything and paste it here."
    end
    for _, reader in ipairs(ns.RESERVE_READERS) do
        local ok, out = pcall(reader.read, text)
        if ok and out and (#out.players > 0 or next(out.hard)) then
            out.seen, out.t, out.from = nil, ns.Now(), reader.name
            return out
        end
    end
    return nil, "No reserves found in that text. Copy the whole export and paste it again."
end

---------------------------------------------------------------- who reserved what

local index -- [item id] = { { name, count } }, made again after every change

-- A group member by name, whatever the capitals.
function ns.FindMember(name)
    name = name and name:lower()
    for _, m in ipairs(ns.roster) do if m.name:lower() == name then return m end end
end

function ns.ReserveName(p)
    local name = ns.db.aliases[p.raw:lower()] or ns.ShortName(p.raw) or p.raw
    local m = ns.FindMember(name)
    return m and m.name or name:sub(1, 1):upper() .. name:sub(2)
end

local function build()
    index = {}
    for _, p in ipairs(ns.db.reserves.players or {}) do
        local name = ns.ReserveName(p)
        for _, id in ipairs(p.items) do
            index[id] = index[id] or {}
            local found
            for _, r in ipairs(index[id]) do if r.name == name then found = r end end
            if found then found.count = found.count + 1 else table.insert(index[id], { name = name, count = 1, class = p.class }) end
        end
    end
end

-- Everyone who reserved the item: { name, count, class, m = group member or nil }.
function ns.Reserves(id)
    if not index then build() end
    local list = index[id] or {}
    for _, r in ipairs(list) do r.m = ns.FindMember(r.name) end
    return list
end
-- The note of a hard reserve ("" without one), nil if it is none.
function ns.HardReserve(id) return ns.db.reserves.hard and ns.db.reserves.hard[id] end
function ns.IsReserved(id) return id ~= nil and (#ns.Reserves(id) > 0 or ns.HardReserve(id) ~= nil) end
function ns.ReservesChanged() index = nil end
ns.OnFeature("rolls", ns.ReservesChanged)
ns.On("GROUP_ROSTER_UPDATE", ns.ReservesChanged) -- the spelling of a name can become known

---------------------------------------------------------------- the Rolls page

local ROWS, ROW_H, WIDTH = 18, 19, 600
local win, rows, offset = nil, {}, 0

local START = "Paste the softres.it export here (Addon Export, Gargul) and press Read. CSV and raidres.top exports work too."

-- Group members without a reserve, or nil while no reserves are loaded.
local function missing()
    local list = ns.db.reserves.players
    if not list or #list == 0 then return end
    local has, out = {}, {}
    for _, p in ipairs(list) do has[ns.ReserveName(p)] = true end
    for _, m in ipairs(ns.roster) do if not has[m.name] then out[#out + 1] = m end end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function postMissing()
    local list = missing()
    if not list then ns.Say("No reserves loaded.") return end
    if #list == 0 then ns.Say("Everybody here has a reserve.") return end
    local names = {}
    for i, m in ipairs(list) do names[i] = m.name end
    ns.Chat(ns.ChatLines("No soft reserve yet", names))
end

local function buildList(list)
    local entries, hereList, awayList = {}, {}, {}
    for _, p in ipairs(list) do
        if ns.FindMember(ns.ReserveName(p)) then hereList[#hereList + 1] = p else awayList[#awayList + 1] = p end
    end
    table.sort(hereList, function(a, b) return ns.ReserveName(a) < ns.ReserveName(b) end)
    table.sort(awayList, function(a, b) return ns.ReserveName(a) < ns.ReserveName(b) end)
    local miss = missing() or {}
    if #miss > 0 then
        entries[#entries + 1] = { head = "In group, no reserve (" .. #miss .. ")", r = 0.95, g = 0.72, b = 0.3 }
        for _, m in ipairs(miss) do entries[#entries + 1] = { miss = m } end
    end
    if #hereList > 0 then
        entries[#entries + 1] = { head = "In group, reserved (" .. #hereList .. ")", r = 0.4, g = 0.85, b = 0.45 }
        for _, p in ipairs(hereList) do entries[#entries + 1] = { p = p, here = true } end
    end
    if #awayList > 0 then
        entries[#entries + 1] = { head = "Not in group (" .. #awayList .. ")", r = 0.95, g = 0.45, b = 0.45 }
        for _, p in ipairs(awayList) do entries[#entries + 1] = { p = p, here = false } end
    end
    return entries, #miss, #hereList, #awayList
end

function ns.RefreshReserves()
    if not win or not win:IsShown() then return end
    local res = ns.db.reserves
    local list = res.players or {}
    local entries, nMiss, nHere, nAway = buildList(list)
    local last = math.max(0, #entries - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
    for i, row in ipairs(rows) do
        local e = entries[i + offset]
        row.p = e and e.p or nil
        row:SetShown(e ~= nil)
        if e and e.head then
            row.bg:SetVertexColor(0.14, 0.17, 0.22, 1)
            row.raw:SetWidth(WIDTH - 46)
            row.raw:SetText(e.head)
            row.raw:SetTextColor(e.r, e.g, e.b)
            row.char:Hide()
            row.items:SetText("")
        elseif e and e.miss then
            local c = RAID_CLASS_COLORS[e.miss.class or ""]
            row.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
            row.raw:SetWidth(118)
            row.raw:SetText(e.miss.name)
            if c then row.raw:SetTextColor(c.r, c.g, c.b) else row.raw:SetTextColor(0.85, 0.88, 0.92) end
            row.char:Hide()
            row.items:SetText("|cffffb34dNo soft reserve|r")
        elseif e and e.p then
            local p = e.p
            local c = RAID_CLASS_COLORS[p.class or ""]
            local names = {}
            for n, id in ipairs(p.items) do names[n] = ns.ItemName(id) end
            row.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
            row.raw:SetWidth(118)
            row.raw:SetText(p.raw)
            if c then row.raw:SetTextColor(c.r, c.g, c.b) else row.raw:SetTextColor(0.85, 0.88, 0.92) end
            row.char:Show()
            if not row.char:HasFocus() then row.char:SetText(ns.ReserveName(p)) end
            row.char:SetTextColor(e.here and 0.4 or 0.95, e.here and 0.85 or 0.45, 0.45)
            row.items:SetText(table.concat(names, ", "))
        end
    end
    win.postMissing:SetShown(nMiss > 0)
    win.raid:SetText(ns.NightText())
    local hard = 0
    for _ in pairs(res.hard or {}) do hard = hard + 1 end
    win.total:SetText(#list == 0 and hard == 0 and "No reserves loaded." or string.format("%d from %s (%s): %d in group, %d not in group, %d missing%s.%s",
        #list, res.from or "?", date("%d %b %H:%M", res.t), nHere, nAway, nMiss, hard > 0 and ", " .. hard .. " hard" or "", #entries > ROWS and " Scroll." or ""))
end

local function read()
    local res, problem = ns.ReadReserves(win.paste:GetText() or "")
    if not res then win.hint:SetText(problem) return end
    ns.db.reserves, offset = res, 0
    ns.ReservesChanged()
    win.paste:SetText("")
    win.paste:ClearFocus()
    win.hint:SetText("Red names are not in the group. If a name is spelled differently, type the right one; it is remembered.")
    ns.RefreshReserves()
    ns.RefreshRolls()
end

local function newRow(i)
    local row = CreateFrame("Button", nil, win)
    row:SetSize(WIDTH - 36, ROW_H - 1)
    row:SetPoint("TOPLEFT", 10, -186 - (i - 1) * ROW_H)
    row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
    row.bg:SetAllPoints()
    row.raw = ns.Text(row, 12)
    row.raw:SetPoint("LEFT", 5, 0)
    row.raw:SetWidth(118)
    row.char = ns.EditBox(row, 120, ROW_H - 3)
    row.char:SetPoint("LEFT", 126, 0)
    row.items = ns.Text(row, 11)
    row.items:SetPoint("LEFT", 254, 0)
    row.items:SetWidth(WIDTH - 296)
    row.char:SetScript("OnEnterPressed", function() row.char:ClearFocus() end)
    row.char:SetScript("OnEditFocusLost", function()
        if not row.p then return end
        local name = row.char:GetText():match("^%s*(.-)%s*$")
        if name ~= ns.ReserveName(row.p) then
            ns.db.aliases[row.p.raw:lower()] = name ~= "" and ns.ShortName(name) or nil
            ns.ReservesChanged()
        end
        row.char:SetText(ns.ReserveName(row.p))
        ns.RefreshReserves()
    end)
    row:SetScript("OnEnter", function()
        if not row.p then return end
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.p.raw, 1, 1, 1)
        for _, id in ipairs(row.p.items) do GameTooltip:AddLine(ns.ItemName(id), 0.8, 0.6, 1) end
        if row.p.note then GameTooltip:AddLine(row.p.note, 0.7, 0.7, 0.7, true) end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
end

local function create()
    win = ns.Window("CrusaderRaidToolsRolls", "Rolls and soft reserves", WIDTH, 186 + ROWS * ROW_H + 30)
    local function title(text, y)
        local fs = ns.Text(win, 12)
        fs:SetPoint("TOPLEFT", 10, y)
        fs:SetTextColor(0.31, 0.76, 0.97)
        fs:SetText(text)
    end
    title("Items won this raid", -36)
    win.raid = ns.Text(win, 11)
    win.raid:SetPoint("TOPLEFT", 10, -54)
    win.raid:SetWidth(300)
    ns.TextButton(win, "Start fresh", 80, function() ns.ResetNight() end):SetPoint("TOPRIGHT", -196, -48)
    ns.TextButton(win, "Resume last", 86, function() ns.ResumeNight() end):SetPoint("TOPRIGHT", -106, -48)
    ns.TextButton(win, "Loot options", 90, function() ns.OpenOptions("loot") end):SetPoint("TOPRIGHT", -10, -48)

    title("Soft reserves", -80)
    ns.TextButton(win, "Roll from bags", 100, function() ns.ShowBagLoot() end):SetPoint("TOPRIGHT", -10, -73)
    win.hint = ns.Text(win, 11)
    win.hint:SetPoint("TOPLEFT", 10, -97)
    win.hint:SetSize(WIDTH - 20, 26)
    win.hint:SetJustifyV("TOP")
    win.hint:SetWordWrap(true)
    win.hint:SetTextColor(0.7, 0.76, 0.82)
    win.hint:SetText(START)
    local scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", 10, -128)
    scroll:SetSize(WIDTH - 230, 34)
    ns.Fill(scroll, "BACKGROUND", 0.02, 0.03, 0.04, 1):SetAllPoints()
    win.paste = ns.EditBox(scroll, WIDTH - 230, 34)
    win.paste:SetMultiLine(true)
    win.paste:SetMaxLetters(0)
    scroll:SetScrollChild(win.paste)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() win.paste:SetFocus() end)
    ns.TextButton(win, "Read", 60, read):SetPoint("TOPRIGHT", -146, -128)
    ns.TextButton(win, "Clear", 60, function()
        ns.db.reserves = {}
        ns.ReservesChanged()
        win.paste:SetText("")
        win.hint:SetText(START)
        ns.RefreshReserves()
        ns.RefreshRolls()
    end):SetPoint("TOPRIGHT", -80, -128)
    win.postMissing = ns.TextButton(win, "Missing", 64, postMissing)
    win.postMissing:SetPoint("TOPRIGHT", -10, -128)
    win.postMissing:Hide()
    for i, text in ipairs({ "Name on the site", "Character", "Reserved" }) do
        local fs = ns.Text(win, 10)
        fs:SetPoint("TOPLEFT", ({ 15, 141, 264 })[i], -172)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(text)
    end
    for i = 1, ROWS do newRow(i) end
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", WIDTH - 22, -186)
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
        for _, row in ipairs(rows) do row.char:ClearFocus() end
        offset = value
        ns.RefreshReserves()
    end)
    win.total = ns.Text(win, 11)
    win.total:SetPoint("BOTTOMLEFT", 10, 10)
    win.total:SetTextColor(0.6, 0.66, 0.72)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta)
        for _, row in ipairs(rows) do row.char:ClearFocus() end
        offset = offset - delta * 3
        ns.RefreshReserves()
    end)
end

function ns.ShowReserves()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    ns.RefreshReserves()
end
ns.Every(ns.RefreshReserves)
