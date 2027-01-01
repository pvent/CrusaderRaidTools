-- Prep audit window: who fits the content, and every slot's gear, enchant and gems.
local _, ns = ...
ns.Feature("audit")

local ROWS, ROW_H = 25, 18
local NAME_W, ROLE_W, FIT_W, CELL_W = 92, 70, 46, 46
local LEFT = 10 + NAME_W + ROLE_W + FIT_W
local WIDTH = LEFT + #ns.AUDIT_SLOTS * CELL_W + 10

local win
local view, offset, rows, results = "overview", 0, {}, {}
local content, why

local A = ns.audit
local RED, YELLOW, GREEN, GREY = A.RED, A.YELLOW, A.GREEN, A.GREY
local percent, shareColour, line = A.Percent, A.ShareColour, A.Line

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
    return A.Summary(r), A.SOFT
end

local function gearCell(r, i)
    local c = r.slots[i]
    if not c then return "", GREY end
    if c.with then return c.it and "<" or "", GREY end
    if c.unseen then return "?", GREY end
    if c.empty then return "none", RED end
    return A.Icon(A.ItemId(r, i), 12) .. percent(c.share), shareColour(c.share)
end

local function enchantCell(r, i)
    local c = r.enchantCells[i]
    if not c then return "", GREY end
    return A.Icon(A.ItemId(r, i), 12) .. A.ENCHANT[c.state][1], A.ENCHANT[c.state][2]
end

local function gemCell(r, i)
    local c = r.gemCells[i]
    if not c then return "", GREY end
    return A.GemIcons(c, #c.list > 3 and 9 or 12), GREEN
end

local VIEWS = {
    { key = "overview", label = "Overview", cell = overviewCell },
    { key = "gear", label = "Gear", cell = gearCell, total = "gear",
        hint = "100% is the best item from before this content. Blue is above that. Hover for the comparison, click for all details." },
    { key = "enchants", label = "Enchants", cell = enchantCell, total = "enchants", hint = "Weak: well below the best one for the role. Fine: strong, but another one is better. Hover for the best one, click for all details." },
    { key = "gems", label = "Gems", cell = gemCell, total = "gems", hint = "The gems themselves. ! is low quality, or stats the role does not use. Hover for names, click for all details." },
}
local function current()
    for _, v in ipairs(VIEWS) do if v.key == view then return v end end
end

---------------------------------------------------------------- tooltips

-- what: "all", "gear", "enchants", "gems" or "issues".
local function playerTooltip(r, what)
    line(r.g.name .. " - " .. r.role.label)
    if what == "all" then line("Fit " .. percent(r.total) .. " for " .. content.label .. ": gear counts 65%, enchants 20%, gems 15%.", A.SOFT) end
    if what == "issues" then A.IssueList(r) else A.ItemList(r, what) end
    if what == "all" then
        for _, text in ipairs(r.extra) do line(text, RED) end
        line(A.Source(r.g) .. (r.m and "" or ", not in the group"), GREY)
    end
    line("Click for the details window.", GREY)
end

local function roleTooltip(r)
    line(r.g.name .. " - " .. r.role.label)
    line("Role from: " .. r.why .. ". Click to change it.", GREY)
end

local function slotTooltip(r, i)
    local id = A.ItemId(r, i)
    line(r.g.name .. ": " .. ns.AUDIT_SLOTS[i].label)
    if id then line(A.Icon(id, 16) .. " " .. ns.ItemName(id)) end
    if view == "gear" then A.GearLines(r, i) elseif view == "enchants" then A.EnchantLines(r, i) else A.GemLines(r, i) end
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
    if cell == cell.row.role then roleTooltip(r)
    elseif cell.index and view ~= "overview" then slotTooltip(r, cell.index)
    elseif cell.index then playerTooltip(r, ({ "gear", "enchants", "gems", "issues", "issues", "all", "issues" })[cell.index])
    else playerTooltip(r, view == "overview" and "all" or view) end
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
    cell:SetScript("OnClick", function() if row.entry then ns.ShowAuditDetails(row.entry.guid) end end)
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
    local last = math.max(0, #results - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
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
    for _, b in ipairs(win.kinds) do
        local on = ns.set[b.key]
        b.text:SetTextColor(on and 0.31 or 0.5, on and 0.76 or 0.54, on and 0.97 or 0.6)
    end
    win.to:SetText(A.TargetLabel())
    win.post.text:SetText(A.PostLabel(win.post))
    win.postWeak.text:SetText(A.PostLabel(win.postWeak, "Post weak"))
    win.postFull.text:SetText(A.PostLabel(win.postFull, "Post full"))

    local sum, seen, counts, own = 0, 0, {}, 0
    for _, r in ipairs(results) do
        if not r.none then
            sum, seen = sum + r.total, seen + 1
            if r.g.src == "own" then own = own + 1 end
            counts[r.verdict.label] = (counts[r.verdict.label] or 0) + 1
        end
    end
    local parts = {}
    for _, verdict in ipairs(ns.VERDICTS) do parts[#parts + 1] = (counts[verdict.label] or 0) .. " " .. verdict.label:lower() end
    win.total:SetText(seen == 0 and "Nobody inspected yet." or string.format("Average %s of %d known (%d sent by their own addon): %s%s", percent(sum / seen), seen, own, table.concat(parts, ", "),
        #results > ROWS and ". Scroll for more." or "."))
    win.hint:SetText(v.hint or "Fit looks at gear, enchants and gems, not at how well somebody plays. Hover a score for the items behind it, click for the details window.")
end

function ns.RefreshAudit()
    ns.RefreshAuditDetails()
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
    win = ns.Window("CrusaderRaidToolsAudit", "Prep audit", WIDTH, 96 + ROWS * ROW_H + 92)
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
    win.total:SetPoint("BOTTOMLEFT", 12, 64)
    win.total:SetTextColor(0.75, 0.8, 0.86)
    local buttons = {
        { "Rescan", 70, function()
            local near, total, own = ns.Rescan()
            ns.Say(string.format("%d send their gear themselves. Inspecting the others: %d of %d are close enough now, the rest follows when somebody with the addon is near them.", own, near, total))
        end },
        { "Details of target", 110, function() ns.AuditTarget() end },
        { "List in my chat", 100, function() ns.AuditSummary() end },
    }
    local last
    for _, b in ipairs(buttons) do
        local button = ns.TextButton(win, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end

    -- What to tell, and where. Verdicts are never posted.
    local label = ns.Text(win, 11)
    label:SetPoint("BOTTOMLEFT", 12, 41)
    label:SetTextColor(0.6, 0.66, 0.72)
    label:SetText("Tell about")
    win.kinds = {}
    x = 74
    for i, k in ipairs(A.KINDS) do
        local width = i == 1 and 64 or i == 2 and 100 or 80
        local b = ns.TextButton(win, k.label, width, function()
            ns.set[k.key] = not ns.set[k.key]
            A.ForgetPost()
            draw()
        end)
        b.key = k.key
        b:SetPoint("BOTTOMLEFT", x, 36)
        win.kinds[i] = b
        x = x + width + 4
    end
    local function target(delta) A.StepTarget(delta) A.ForgetPost() draw() ns.RefreshAuditDetails() end
    ns.TextButton(win, "<", 20, function() target(-1) end):SetPoint("BOTTOMLEFT", 430, 36)
    ns.TextButton(win, ">", 20, function() target(1) end):SetPoint("BOTTOMLEFT", 604, 36)
    win.to = ns.Text(win, 12, "CENTER")
    win.to:SetPoint("BOTTOMLEFT", 454, 40)
    win.to:SetWidth(146)
    win.post = ns.TextButton(win, "Post", 82, function(b) A.Post(b, "all", function() return A.GroupLines(results) end) end)
    win.post:SetPoint("BOTTOMLEFT", 632, 36)
    win.postWeak = ns.TextButton(win, "Post weak", 78, function(b) A.Post(b, "weak", function() return A.GroupLines(results, "weak") end, "Post weak", true) end)
    win.postWeak:SetPoint("LEFT", win.post, "RIGHT", 6, 0)
    win.postFull = ns.TextButton(win, "Post full", 74, function(b) A.Post(b, "full", function() return A.GroupLines(results, "full") end, "Post full", true) end)
    win.postFull:SetPoint("LEFT", win.postWeak, "RIGHT", 6, 0)
    ns.TextButton(win, "Whisper to each", 106, function() A.WhisperAll(results) end):SetPoint("LEFT", win.postFull, "RIGHT", 6, 0)
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", WIDTH - 14, -96)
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
        draw()
    end)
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
