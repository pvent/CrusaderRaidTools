-- The Blessings page: which paladin gives which class what, shared with PallyPower, and the test of all addons.
local _, ns = ...
ns.Feature("bless")

local P = ns.pally
local LABEL_W, COL_W, ROW, COLS, MEMBERS = 128, 82, 21, 8, 10
local TOP = 74
local win
local cols, rows = {}, {}
local open               -- class number whose players are listed
local clearUntil = 0

local STATE = {
    ok = { "OK", 0.4, 0.85, 0.45 }, differs = { "Differs", 0.95, 0.4, 0.4 },
    none = { "No answer", 1, 0.6, 0.1 }, wait = { "...", 0.7, 0.7, 0.7 },
}

local function classMembers(c)
    local out = {}
    for _, m in ipairs(ns.roster) do if m.class == P.CLASSES[c] then out[#out + 1] = m end end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

local function lines()
    local out = {}
    for c = 1, #P.CLASSES do
        out[#out + 1] = { class = c }
        if c == open then
            for i, m in ipairs(classMembers(c)) do if i <= MEMBERS then out[#out + 1] = { class = c, m = m } end end
        end
    end
    return out
end

local function cellClick(cell, click)
    local line, m = cell.line, cell.paladin
    if not line or not m then return end
    local delta = click == "RightButton" and -1 or 1
    if line.m then
        P.SetSingle(m.name, line.class, line.m.name, P.Next(m.name, P.GetSingle(m.name, line.class, line.m.name), delta))
    else
        P.Set(m.name, line.class, P.Next(m.name, P.Get(m.name, line.class), delta))
    end
end

local function headTooltip(b)
    local m = b.paladin
    if not m then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine(m.name)
    local version = P.Version(m.name)
    GameTooltip:AddLine(version and "Runs " .. version or "No PallyPower and not this addon, so assignments do not reach this player", 0.8, 0.8, 0.8)
    local known = P.Known(m.name)
    if known then
        local text = {}
        for id, name in ipairs(P.NAMES) do
            if known[id] then text[#text + 1] = name .. " " .. known[id][1] .. ((known[id][2] or 0) > 0 and "+" .. known[id][2] or "") end
        end
        GameTooltip:AddLine("Knows: " .. table.concat(text, ", "), 1, 1, 1)
    end
    local state, diff = P.Result(m.name)
    if state == "ok" then GameTooltip:AddLine("Test: the same blessings as here", 0.4, 0.85, 0.45) end
    if state == "none" then GameTooltip:AddLine("Test: no answer", 1, 0.6, 0.1) end
    for _, text in ipairs(diff or {}) do GameTooltip:AddLine(text, 0.95, 0.4, 0.4) end
    GameTooltip:Show()
end

local function newRow(i)
    local r = { cells = {} }
    r.label = ns.TextButton(win, "", LABEL_W - 6, function()
        if r.line and not r.line.m then open = open ~= r.line.class and r.line.class or nil ns.RefreshBlessings() end
    end)
    r.label:SetPoint("TOPLEFT", 10, -TOP - (i - 1) * ROW)
    r.label:SetHeight(ROW - 2)
    r.icon = r.label:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW - 5, ROW - 5)
    r.icon:SetPoint("LEFT", 3, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.label.text:ClearAllPoints()
    r.label.text:SetPoint("LEFT", ROW, 0)
    r.label.text:SetPoint("RIGHT", -3, 0)
    r.label.text:SetJustifyH("LEFT")
    for c = 1, COLS do
        local cell = ns.TextButton(win, "", COL_W - 3, cellClick)
        cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        cell:SetPoint("TOPLEFT", 10 + LABEL_W + (c - 1) * COL_W, -TOP - (i - 1) * ROW)
        cell:SetHeight(ROW - 2)
        cell.icon = cell:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(ROW - 4, ROW - 4)
        cell.icon:SetPoint("LEFT", 1, 0)
        cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        cell.text:ClearAllPoints()
        cell.text:SetPoint("LEFT", ROW, 0)
        cell.text:SetPoint("RIGHT", -1, 0)
        cell.text:SetJustifyH("LEFT")
        r.cells[c] = cell
    end
    rows[i] = r
    return r
end

local function drawCell(cell, line, m)
    cell.line, cell.paladin = line, m
    cell:SetShown(m ~= nil)
    if not m then return end
    local id = line.m and P.GetSingle(m.name, line.class, line.m.name) or P.Get(m.name, line.class)
    cell.icon:SetShown(id > 0)
    if id > 0 and P.SLOT[id] then cell.icon:SetTexture(select(3, GetSpellInfo(ns.BLESSINGS[P.SLOT[id]][1]))) end
    cell.text:SetText(P.NAMES[id] or line.m and "as class" or "-")
    local light = id > 0 and 1 or 0.45
    cell.text:SetTextColor(light, light, light)
    cell:SetAlpha(P.MayEdit(m.name) and 1 or 0.65)
end

function ns.RefreshBlessings()
    if not win or not win:IsShown() then return end
    local paladins = P.Paladins()
    for c, col in ipairs(cols) do
        local m = paladins[c]
        col.paladin = m
        col:SetShown(m ~= nil)
        if m then
            col.text:SetText(m.name)
            local known = P.Known(m.name)
            if known then col.text:SetTextColor(0.96, 0.55, 0.73) else col.text:SetTextColor(0.55, 0.55, 0.55) end
            local state = STATE[P.Result(m.name) or ""]
            col.state:SetText(state and state[1] or not m.online and "Offline" or known and "" or "No addon")
            if state then col.state:SetTextColor(state[2], state[3], state[4]) else col.state:SetTextColor(0.6, 0.6, 0.6) end
        end
    end
    local list = lines()
    for i, line in ipairs(list) do
        local r = rows[i] or newRow(i)
        r.line = line
        r.label:Show()
        local class = P.CLASSES[line.class]
        local color = RAID_CLASS_COLORS[class] or { r = 1, g = 1, b = 1 }
        r.label.text:SetTextColor(color.r, color.g, color.b)
        if line.m then
            r.icon:Hide()
            r.label.text:SetText("  " .. line.m.name)
        else
            local n = #classMembers(line.class)
            r.icon:SetTexture("Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower())
            r.icon:Show()
            r.label.text:SetText((line.class == open and "- " or "+ ") .. class:sub(1, 1) .. class:sub(2):lower() .. " (" .. n .. ")")
            r.label:SetAlpha(n > 0 and 1 or 0.5)
        end
        if line.m then r.label:SetAlpha(1) end
        for c, cell in ipairs(r.cells) do drawCell(cell, line, paladins[c]) end
    end
    for i = #list + 1, #rows do
        rows[i].label:Hide()
        for _, cell in ipairs(rows[i].cells) do cell:Hide() end
    end
    win:SetSize(20 + LABEL_W + math.max(6, math.min(COLS, #paladins)) * COL_W, TOP + #list * ROW + 74)
    win.link:SetText(P.Installed() and "|cff66d973Linked with PallyPower on this computer.|r" or "PallyPower is not installed here; this addon talks to the others itself.")
    local text, good = P.TestSummary()
    win.result:SetText(#paladins == 0 and "No paladin in the group." or text)
    if good then win.result:SetTextColor(0.4, 0.85, 0.45) else win.result:SetTextColor(0.75, 0.8, 0.86) end
    win.fix:SetShown(P.CanFix())
end

local function post()
    local out = {}
    for _, m in ipairs(P.Paladins()) do
        local by, order = {}, {}
        for c, class in ipairs(P.CLASSES) do
            local id = P.Get(m.name, c)
            if id > 0 and #classMembers(c) > 0 then
                if not by[id] then by[id], order[#order + 1] = {}, id end
                table.insert(by[id], class:sub(1, 1) .. class:sub(2):lower())
            end
        end
        for i, id in ipairs(order) do order[i] = P.NAMES[id] .. " (" .. table.concat(by[id], ", ") .. ")" end
        if #order > 0 then out[#out + 1] = m.name .. ": " .. table.concat(order, "; ") end
    end
    if #out == 0 then ns.Say("No blessings assigned yet.") return end
    ns.Chat(ns.ChatLines("Blessings", out))
end

local function create()
    win = ns.Window("CrusaderRaidToolsBlessings", "Blessings", 640, 340)
    win.link = ns.Text(win, 11)
    win.link:SetPoint("TOPLEFT", 12, -34)
    win.link:SetTextColor(0.6, 0.66, 0.72)
    for c = 1, COLS do
        local b = ns.TextButton(win, "", COL_W - 3)
        b:SetPoint("TOPLEFT", 10 + LABEL_W + (c - 1) * COL_W, -50)
        b:SetHeight(22)
        b.text:ClearAllPoints()
        b.text:SetPoint("TOPLEFT", 3, -1)
        b.text:SetWidth(COL_W - 8)
        b.text:SetJustifyH("LEFT")
        b.state = ns.Text(b, 9)
        b.state:SetPoint("TOPLEFT", 3, -12)
        b.state:SetWidth(COL_W - 8)
        b:SetScript("OnEnter", headTooltip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        cols[c] = b
    end
    local hint = ns.Text(win, 11)
    hint:SetPoint("BOTTOMLEFT", 12, 54)
    hint:SetTextColor(0.6, 0.66, 0.72)
    hint:SetText("Click or right-click a cell to change it. Click a class to give one player something else.")
    win.result = ns.Text(win, 11)
    win.result:SetPoint("BOTTOMLEFT", 12, 38)
    win.result:SetPoint("BOTTOMRIGHT", -12, 38)
    local last
    for _, b in ipairs({
        { "Test all addons", 110, P.Test }, { "Suggest", 70, P.Suggest },
        { "Clear", 56, function()
            if GetTime() > clearUntil then
                clearUntil = GetTime() + 10
                ns.Say("Click Clear again to remove all blessing assignments you may change.")
                return
            end
            clearUntil = 0
            P.ClearAll()
        end },
        { "Post to group", 96, post }, { "Send differences again", 150, P.Fix },
    }) do
        local button = ns.TextButton(win, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end
    win.fix = last
end

function ns.ShowBlessings()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    P.Ask()
    ns.RefreshBlessings()
end

ns.Command("bless", function(arg)
    if arg == "test" then
        if not win or not win:IsShown() then ns.ShowBlessings() end
        P.Test()
    elseif arg == "post" then post() else ns.ShowBlessings() end
end)
ns.Every(function() ns.RefreshBlessings() end)
