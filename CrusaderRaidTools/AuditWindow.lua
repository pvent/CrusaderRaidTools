-- Prep audit window: who fits the content, and every slot's gear, enchant and gems.
local _, ns = ...

local ROWS, ROW_H = 25, 18
local NAME_W, ROLE_W, FIT_W, CELL_W = 92, 70, 46, 46
local LEFT = 10 + NAME_W + ROLE_W + FIT_W
local WIDTH = LEFT + #ns.AUDIT_SLOTS * CELL_W + 10

local win
local view, offset, rows, results = "overview", 0, {}, {}
local content, why

local RED, YELLOW, GREEN, BLUE, GREY = { 0.95, 0.4, 0.35 }, { 0.95, 0.8, 0.35 }, { 0.4, 0.85, 0.45 }, { 0.31, 0.76, 0.97 }, { 0.5, 0.54, 0.6 }

local function percent(value) return string.format("%d%%", value * 100 + 0.5) end

local function shareColour(value)
    if value >= 1 then return BLUE elseif value >= 0.9 then return GREEN elseif value >= 0.7 then return YELLOW end
    return RED
end

---------------------------------------------------------------- what a cell says

local OVERVIEW = {
    { label = "Gear", width = 46 }, { label = "Ench", width = 46 }, { label = "Gems", width = 46 }, { label = "Food", width = 40 },
    { label = "Flask", width = 40 }, { label = "Verdict", width = 80 }, { label = "What to fix", width = WIDTH - LEFT - 308 },
}

local function readiness(r, key)
    local state = r.ready and r.ready[key]
    if state == "ok" then return "yes", GREEN elseif state == "partial" then return "half", YELLOW elseif state then return "no", RED end
    return "", GREY
end

local function overviewCell(r, i)
    if i == 1 then return percent(r.gear), shareColour(r.gear) end
    if i == 2 then return r.enchants and percent(r.enchants) or "", shareColour(r.enchants or 1) end
    if i == 3 then return r.gems and percent(r.gems) or "", shareColour(r.gems or 1) end
    if i == 4 then return readiness(r, "food") elseif i == 5 then return readiness(r, "flask") end
    if i == 6 then return r.verdict.label, { r.verdict.r, r.verdict.g, r.verdict.b } end
    return #r.issues > 0 and table.concat(r.issues, "; ") or "nothing", { 0.75, 0.8, 0.86 }
end

local function gearCell(r, i)
    local c = r.slots[i]
    if not c then return "", GREY end
    if c.with then return c.it and "<" or "", GREY end
    if c.unseen then return "?", GREY end
    if c.empty then return "none", RED end
    return percent(c.share), shareColour(c.share)
end

local ENCHANT = { good = { "ok", GREEN }, weak = { "cheap", YELLOW }, missing = { "none", RED }, unknown = { "?", GREY } }
local function enchantCell(r, i)
    local c = r.enchantCells[i]
    if not c then return "", GREY end
    return ENCHANT[c.state][1], ENCHANT[c.state][2]
end

local function gemCell(r, i)
    local c = r.gemCells[i]
    if not c then return "", GREY end
    return c.filled .. "/" .. c.total, c.filled < c.total and RED or c.weak and YELLOW or GREEN
end

local VIEWS = {
    { key = "overview", label = "Overview", cell = overviewCell },
    { key = "gear", label = "Gear", cell = gearCell, total = "gear",
        hint = "100% is the best item from before this content. Blue is above that. Hover for the comparison." },
    { key = "enchants", label = "Enchants", cell = enchantCell, total = "enchants", hint = "Cheap: an enchant, but well below the best one for the role." },
    { key = "gems", label = "Gems", cell = gemCell, total = "gems", hint = "Filled and total sockets. Yellow: low quality, or stats the role does not use." },
}
local function current()
    for _, v in ipairs(VIEWS) do if v.key == view then return v end end
end

---------------------------------------------------------------- tooltips

local function line(text, colour) GameTooltip:AddLine(text, colour and colour[1] or 1, colour and colour[2] or 1, colour and colour[3] or 1, true) end

local function playerTooltip(r)
    line(r.g.name .. " - " .. r.role.label)
    line("Fit " .. percent(r.total) .. " for " .. content.label .. ": gear counts 65%, enchants 20%, gems 15%.", { 0.75, 0.8, 0.86 })
    line("Role from: " .. r.why .. ". Click the role to change it.", GREY)
    line("Inspected " .. date("%d %b %H:%M", r.g.t) .. (r.m and "" or ", not in the group"), GREY)
    for _, issue in ipairs(r.issues) do line("- " .. issue, YELLOW) end
end

local function slotTooltip(r, i)
    local slot = ns.AUDIT_SLOTS[i]
    line(r.g.name .. ": " .. slot.label)
    if view == "gear" then
        local c = r.slots[i]
        if not c then return end
        if c.with then line("Counted together with the main hand.", GREY) if c.it then line(c.it.name) end return end
        if c.it then
            line((GetItemInfo(c.it.id) or c.it.name) .. (c.it.crafted and " |cff999999(crafted)|r" or ""))
        elseif c.unseen then
            line("Not seen yet, so not counted. Rescan to try again.", GREY)
        end
        if c.share then line(percent(c.share) .. " of the best item from before this content:", shareColour(c.share)) end
        if c.ref then line(ns.ItemName(c.ref.id) .. (c.ref.crafted and " (crafted)" or "") .. (c.ref2 and " + " .. ns.ItemName(c.ref2.id) or ""), BLUE) end
        if c.last then line("As good as new up to " .. c.last.label .. ".", GREEN) end
    elseif view == "enchants" then
        local c = r.enchantCells[i]
        if not c then return end
        line(c.state == "missing" and "Not enchanted" or ns.EnchantName(c.id), ENCHANT[c.state][2])
        if c.state == "unknown" then line("This enchant is not in the list, so it is not judged.", GREY) end
    else
        local c = r.gemCells[i]
        if not c then return end
        for _, gem in ipairs(c.gems) do line(ns.ItemName(gem.id) .. (gem.problem and " - " .. gem.problem or ""), gem.problem and YELLOW or GREEN) end
        if c.filled < c.total then line(c.total - c.filled .. " empty", RED) end
    end
end

---------------------------------------------------------------- telling others

-- { "No enchant", { "Pfent (back, feet)", ... } } split into lines that fit into chat.
function ns.ChatLines(label, names)
    local out, text = {}, label .. ": "
    for i, name in ipairs(names) do
        if #text + #name > 230 then out[#out + 1], text = text, label .. " cont.: " end
        text = text .. name .. (i < #names and ", " or "")
    end
    out[#out + 1] = text
    return out
end

-- Only what can be fixed before the raid. Who has to be carried stays on your own screen.
local function post()
    local enchants, sockets = {}, {}
    for _, r in ipairs(results) do
        if r.m and not r.none then
            if #r.missing > 0 then enchants[#enchants + 1] = r.g.name .. " (" .. table.concat(r.missing, ", ") .. ")" end
            if r.empty > 0 then sockets[#sockets + 1] = r.g.name .. " (" .. r.empty .. ")" end
        end
    end
    local out = {}
    if #enchants > 0 then for _, l in ipairs(ns.ChatLines("Not enchanted", enchants)) do out[#out + 1] = l end end
    if #sockets > 0 then for _, l in ipairs(ns.ChatLines("Empty sockets", sockets)) do out[#out + 1] = l end end
    if #out == 0 then out[1] = "Everything is enchanted and gemmed." end
    ns.Chat(out)
end

local function whisper()
    local count = 0
    for _, r in ipairs(results) do
        if r.m and not r.none and not r.m.isPlayer and r.m.online then
            local need = {}
            if #r.missing > 0 then need[#need + 1] = "an enchant on " .. table.concat(r.missing, ", ") end
            if r.empty > 0 then need[#need + 1] = r.empty .. (r.empty == 1 and " gem" or " gems") end
            if #need > 0 then
                ns.Chat({ "Before the raid you still need " .. table.concat(need, " and ") .. "." }, "WHISPER", r.m.name)
                count = count + 1
            end
        end
    end
    ns.Say("Whispered " .. count .. " player(s).")
end

function ns.AuditSummary()
    ns.UpdateRoster()
    local list, c, reason = ns.Audit(ns.set.auditEveryone), ns.AuditContent()
    ns.Say("Prep audit for " .. c.label .. " (" .. reason .. "):")
    local unknown = {}
    for _, v in ipairs(ns.VERDICTS) do
        local names = {}
        for _, r in ipairs(list) do
            if r.verdict == v then names[#names + 1] = r.g.name .. " " .. percent(r.total) end
        end
        if #names > 0 then for _, l in ipairs(ns.ChatLines(v.label .. " (" .. #names .. ")", names)) do ns.Say(l) end end
    end
    for _, r in ipairs(list) do if r.none then unknown[#unknown + 1] = r.m.name end end
    if #unknown > 0 then for _, l in ipairs(ns.ChatLines("Not inspected yet", unknown)) do ns.Say(l) end end
end

---------------------------------------------------------------- rows

local function hover(cell)
    local r = cell.row.entry
    if not r or r.none then return end
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    if cell.index and view ~= "overview" then slotTooltip(r, cell.index) else playerTooltip(r) end
    GameTooltip:Show()
end

local function newCell(row, x, width, index)
    local cell = CreateFrame("Button", nil, row)
    cell:SetSize(width, ROW_H)
    cell:SetPoint("LEFT", x, 0)
    cell.row, cell.index = row, index
    cell.text = ns.Text(cell, 11)
    cell.text:SetPoint("LEFT", 2, 0)
    cell.text:SetPoint("RIGHT", -2, 0)
    cell:SetScript("OnEnter", hover)
    cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return cell
end

local function newRow(i)
    local row = CreateFrame("Frame", nil, win)
    row:SetSize(WIDTH - 20, ROW_H)
    row:SetPoint("TOPLEFT", 10, -96 - (i - 1) * ROW_H)
    local bg = ns.Fill(row, "BACKGROUND", 1, 1, 1, i % 2 == 0 and 0.04 or 0)
    bg:SetAllPoints()
    row.name = newCell(row, 0, NAME_W)
    row.role = newCell(row, NAME_W, ROLE_W)
    row.fit = newCell(row, NAME_W + ROLE_W, FIT_W)
    row.role:SetScript("OnClick", function()
        if not row.entry or row.entry.none then return end
        ns.NextRole(row.entry.g)
        ns.RefreshAudit()
    end)
    row.cells, row.over = {}, {}
    for c in ipairs(ns.AUDIT_SLOTS) do row.cells[c] = newCell(row, LEFT - 10 + (c - 1) * CELL_W, CELL_W, c) end
    local x = LEFT - 10
    for c, col in ipairs(OVERVIEW) do
        row.over[c] = newCell(row, x, col.width, c)
        x = x + col.width
    end
    return row
end

local function set(cell, text, colour)
    cell.text:SetText(text)
    cell.text:SetTextColor(colour[1], colour[2], colour[3])
end

local function drawRow(row, r)
    row.entry = r
    local v = current()
    local who = r.g or r.m
    local c = RAID_CLASS_COLORS[who.class]
    set(row.name, who.name, c and { c.r, c.g, c.b } or GREY)
    row.name:SetAlpha(r.m and 1 or 0.6)
    if r.none then
        set(row.role, "", GREY)
        set(row.fit, "?", GREY)
    else
        local value = v.total and r[v.total] or not v.total and r.total
        set(row.role, r.role.label .. (r.why == "chosen" and "*" or ""), { 0.75, 0.8, 0.86 })
        set(row.fit, value and percent(value) or "", shareColour(value or 1))
    end
    local overview = view == "overview"
    for i, cell in ipairs(row.cells) do
        cell:SetShown(not overview)
        if not overview then if r.none then set(cell, "", GREY) else set(cell, v.cell(r, i)) end end
    end
    for i, cell in ipairs(row.over) do
        cell:SetShown(overview)
        if overview then
            if r.none then set(cell, i == #OVERVIEW and "not inspected yet: stand close, out of combat" or "", GREY) else set(cell, v.cell(r, i)) end
        end
    end
    row:Show()
end

---------------------------------------------------------------- window

local function draw()
    offset = math.max(0, math.min(offset, #results - ROWS))
    for i = 1, ROWS do
        rows[i] = rows[i] or newRow(i)
        local r = results[i + offset]
        if r then drawRow(rows[i], r) else rows[i].entry = nil rows[i]:Hide() end
    end
    local v = current()
    for i, tab in ipairs(win.tabs) do
        local on = VIEWS[i].key == view
        tab.text:SetTextColor(on and 0.31 or 0.8, on and 0.76 or 0.8, on and 0.97 or 0.8)
    end
    for i, fs in ipairs(win.slotHeads) do fs:SetShown(view ~= "overview") end
    for i, fs in ipairs(win.overHeads) do fs:SetShown(view == "overview") end
    win.fitHead:SetText(v.total and "Total" or "Fit")
    win.content:SetText((ns.set.auditContent == "AUTO" and "Auto: " or "") .. content.label .. (why ~= "chosen" and " |cff999999(" .. why .. ")|r" or ""))
    win.everyone.text:SetText(ns.set.auditEveryone and "Group and saved" or "Group only")

    local sum, seen, counts = 0, 0, {}
    for _, r in ipairs(results) do
        if not r.none then
            sum, seen = sum + r.total, seen + 1
            counts[r.verdict.label] = (counts[r.verdict.label] or 0) + 1
        end
    end
    local parts = {}
    for _, verdict in ipairs(ns.VERDICTS) do parts[#parts + 1] = (counts[verdict.label] or 0) .. " " .. verdict.label:lower() end
    win.total:SetText(seen == 0 and "Nobody inspected yet." or string.format("Average %s of %d inspected: %s%s", percent(sum / seen), seen, table.concat(parts, ", "),
        #results > ROWS and ". Scroll for more." or "."))
    win.hint:SetText(v.hint or "Fit looks at gear, enchants and gems, not at how well somebody plays. Hover a name for details.")
end

function ns.RefreshAudit()
    if not win or not win:IsShown() then return end
    results = ns.Audit(ns.set.auditEveryone)
    content, why = ns.AuditContent()
    local ready = {}
    for _, r in ipairs(ns.CheckReadiness()) do if not r.skip then ready[r.m.guid] = r end end
    for _, r in ipairs(results) do r.ready = r.m and ready[r.m.guid] end
    draw()
end

local function stepContent(delta)
    local keys, at = { "AUTO" }, 1
    for _, c in ipairs(ns.CONTENT) do keys[#keys + 1] = c.key end
    for i, key in ipairs(keys) do if key == ns.set.auditContent then at = i end end
    ns.set.auditContent = keys[(at - 1 + delta) % #keys + 1]
    ns.RefreshAudit()
end

local function create()
    win = ns.Window("CrusaderRaidToolsAudit", "Prep audit", WIDTH, 96 + ROWS * ROW_H + 66)
    ns.RestorePosition(win, "CrusaderRaidToolsAudit", "CENTER", 0, 20)
    win.tabs = {}
    for i, v in ipairs(VIEWS) do
        win.tabs[i] = ns.TextButton(win, v.label, 78, function() view = v.key draw() end)
        win.tabs[i]:SetPoint("TOPLEFT", 10 + (i - 1) * 82, -34)
    end
    local left = ns.TextButton(win, "<", 20, function() stepContent(-1) end)
    left:SetPoint("TOPLEFT", 360, -34)
    local right = ns.TextButton(win, ">", 20, function() stepContent(1) end)
    right:SetPoint("LEFT", left, "RIGHT", 270, 0)
    win.content = ns.Text(win, 12, "CENTER")
    win.content:SetPoint("LEFT", left, "RIGHT", 4, 0)
    win.content:SetPoint("RIGHT", right, "LEFT", -4, 0)
    win.everyone = ns.TextButton(win, "", 120, function()
        ns.set.auditEveryone = not ns.set.auditEveryone
        ns.RefreshAudit()
    end)
    win.everyone:SetPoint("TOPRIGHT", -10, -34)

    local function head(x, text)
        local fs = ns.Text(win, 10)
        fs:SetPoint("TOPLEFT", x + 2, -78)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(text)
        return fs
    end
    head(10, "Player")
    head(10 + NAME_W, "Role")
    win.fitHead = head(10 + NAME_W + ROLE_W, "Fit")
    win.slotHeads, win.overHeads = {}, {}
    for i, s in ipairs(ns.AUDIT_SLOTS) do win.slotHeads[i] = head(LEFT + (i - 1) * CELL_W, s.short or s.label) end
    local x = LEFT
    for i, col in ipairs(OVERVIEW) do
        win.overHeads[i] = head(x, col.label)
        x = x + col.width
    end
    win.hint = ns.Text(win, 11)
    win.hint:SetPoint("TOPLEFT", 12, -60)
    win.hint:SetTextColor(0.6, 0.66, 0.72)

    win.total = ns.Text(win, 11)
    win.total:SetPoint("BOTTOMLEFT", 12, 38)
    win.total:SetTextColor(0.75, 0.8, 0.86)
    local buttons = {
        { "Rescan", 70, function()
            local near, total = ns.Rescan()
            ns.Say(string.format("Inspecting again: %d of %d are close enough now, the others follow when you are near them.", near, total))
        end },
        { "Inspect target", 100, function() ns.InspectTarget() end },
        { "List in my chat", 100, function() ns.AuditSummary() end },
        { "Post missing to group", 140, post },
        { "Whisper missing", 110, whisper },
    }
    local last
    for _, b in ipairs(buttons) do
        local button = ns.TextButton(win, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        draw()
    end)
end

function ns.ShowAudit()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    ns.RefreshAudit()
end

-- People join and leave, food runs out: look again every few seconds, never in combat.
local tick = 0
ns.Every(function()
    tick = tick + 1
    if tick % 5 == 0 and win and win:IsShown() and not InCombatLockdown() then ns.RefreshAudit() end
end)
