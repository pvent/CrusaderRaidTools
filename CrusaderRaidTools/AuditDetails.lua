-- Prep audit in detail: icons and tooltips, posting what to fix, and the window about one player.
local _, ns = ...

local A = {}
ns.audit = A

local RED, YELLOW, GREEN, BLUE, GREY = { 0.95, 0.4, 0.35 }, { 0.95, 0.8, 0.35 }, { 0.4, 0.85, 0.45 }, { 0.31, 0.76, 0.97 }, { 0.5, 0.54, 0.6 }
local SOFT = { 0.75, 0.8, 0.86 }
A.RED, A.YELLOW, A.GREEN, A.BLUE, A.GREY, A.SOFT = RED, YELLOW, GREEN, BLUE, GREY, SOFT
A.ENCHANT = { good = { "ok", GREEN }, fine = { "fine", GREEN }, weak = { "weak", YELLOW }, missing = { "none", RED }, unknown = { "?", GREY } }

local UNKNOWN, SCROLL = "Interface\\Icons\\INV_Misc_QuestionMark", "Interface\\Icons\\Trade_Engraving"
local SOCKET = {}
for letter, name in pairs({ R = "Red", Y = "Yellow", B = "Blue", M = "Meta" }) do SOCKET[letter] = "Interface\\ItemSocketingFrame\\UI-EmptySocket-" .. name end

function A.Percent(value) return string.format("%d%%", value * 100 + 0.5) end
local percent = A.Percent

function A.ShareColour(value)
    if value >= 1 then return BLUE elseif value >= 0.9 then return GREEN elseif value >= 0.7 then return YELLOW end
    return RED
end

local function paint(text, c) return string.format("|cff%02x%02x%02x%s|r", c[1] * 255, c[2] * 255, c[3] * 255, text) end
A.Paint = paint

---------------------------------------------------------------- icons

-- Item icon as part of a text, without its border.
function A.Icon(id, size)
    return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t", tostring(id and GetItemIcon(id) or UNKNOWN), size or 14, size or 14)
end
local icon = A.Icon

-- Gems of one item: their icons, "!" after a poor one, and the empty socket itself.
function A.GemIcons(c, size)
    local out = ""
    for _, gem in ipairs(c.list) do
        if gem.id then out = out .. icon(gem.id, size) .. (gem.problem and paint("!", YELLOW) or "")
        else out = out .. "|T" .. (SOCKET[gem.socket] or SOCKET.R) .. ":" .. (size or 14) .. "|t" end
    end
    return out
end

function A.ItemId(r, i)
    local record = r.g.items[ns.AUDIT_SLOTS[i].slot]
    return record and tonumber(record:match("^%d+"))
end

local function itemName(id)
    local quality = select(3, GetItemInfo(id))
    local c = quality and ITEM_QUALITY_COLORS[quality]
    return paint(ns.ItemName(id), c and { c.r, c.g, c.b } or { 1, 1, 1 })
end

-- Where the gear comes from and how old it is.
function A.Source(g)
    local when = date("%d %b %H:%M", g.t)
    return g.src == "own" and "Sent by the player's own addon, " .. when or g.by and "Inspected by " .. g.by .. ", " .. when or "Inspected " .. when
end

---------------------------------------------------------------- what is wrong, in words

local KIND_COLOUR = { missing = RED, socket = RED, gear = YELLOW, enchant = YELLOW, gem = YELLOW }

-- "2x Teardrop Blood Garnet (vendor gem)"
function A.Problem(f)
    if f.kind == "missing" then return "not enchanted" end
    if f.kind == "socket" then return f.n .. (f.n == 1 and " empty socket" or " empty sockets") end
    if f.kind == "enchant" then return "weak enchant " .. ns.EnchantName(f.id) .. (f.best and " (best: " .. ns.EnchantName(f.best) .. ")" or "") end
    if f.kind == "gem" then return (f.n > 1 and f.n .. "x " or "") .. ns.ItemName(f.id) .. " (" .. f.problem .. ")" end
    return (f.id and ns.ItemName(f.id) or "nothing worn") .. " (" .. percent(f.share) .. " of the best)"
end

-- Short form for the table: what, then the icons of the items it is about.
local GROUPS = { { "missing", "No enchant" }, { "socket", "Empty socket" }, { "gear", "Weak gear" }, { "enchant", "Weak enchant" }, { "gem", "Weak gem" } }
function A.Summary(r)
    local out = {}
    for _, text in ipairs(r.extra) do out[#out + 1] = paint(text, RED) end
    for _, group in ipairs(GROUPS) do
        local icons, last = "", nil
        for _, f in ipairs(r.findings) do
            if f.kind == group[1] and f.i ~= last then icons, last = icons .. icon(A.ItemId(r, f.i)), f.i end
        end
        if last then out[#out + 1] = paint(group[2], KIND_COLOUR[group[1]]) .. " " .. icons end
    end
    if r.unseen > 0 then out[#out + 1] = paint(r.unseen .. " not seen yet", GREY) end
    return #out > 0 and table.concat(out, "  ") or "nothing"
end

---------------------------------------------------------------- tooltips

local function line(text, c) c = c or { 1, 1, 1 } GameTooltip:AddLine(text, c[1], c[2], c[3], true) end
local function double(left, right, c) GameTooltip:AddDoubleLine(left, right, 1, 1, 1, c[1], c[2], c[3]) end
A.Line = line

-- Every item with its icon. what: "all", "gear", "enchants" or "gems".
function A.ItemList(r, what)
    for i, s in ipairs(ns.AUDIT_SLOTS) do
        local id, c, e, g = A.ItemId(r, i), r.slots[i], r.enchantCells[i], r.gemCells[i]
        local left = icon(id, 16) .. " " .. paint(s.label, GREY) .. " " .. (id and itemName(id) or "")
        if what == "enchants" then
            if e then double(left, e.state == "missing" and "not enchanted" or ns.EnchantName(e.id), A.ENCHANT[e.state][2]) end
        elseif what == "gems" then
            if g then double(left, A.GemIcons(g, 16), SOFT) end
        elseif c and (id or c.empty) then
            if c.share then double(left, percent(c.share), A.ShareColour(c.share)) else double(left, c.with and "with weapon" or "?", GREY) end
        end
        if what == "all" or what == "gems" then
            for _, f in ipairs(r.findings) do
                if f.i == i and f.kind ~= "gear" and (what == "all" or f.kind == "gem" or f.kind == "socket") then
                    line("      " .. (f.kind == "gem" and icon(f.id, 12) .. " " or "") .. A.Problem(f), KIND_COLOUR[f.kind])
                end
            end
        end
    end
end

function A.IssueList(r)
    for _, text in ipairs(r.extra) do line(text, RED) end
    for _, f in ipairs(r.findings) do
        line(icon(A.ItemId(r, f.i), 16) .. " " .. ns.AUDIT_SLOTS[f.i].label .. ": " .. (f.kind == "gem" and icon(f.id, 14) .. " " or "") .. A.Problem(f), KIND_COLOUR[f.kind])
    end
    if #r.findings + #r.extra == 0 then line("Nothing to fix.", GREEN) end
    if r.unseen > 0 then line(r.unseen .. " slots gave no answer yet and are not counted.", GREY) end
end

function A.GearLines(r, i)
    local c = r.slots[i]
    if not c then return end
    if c.with then line("Counted together with the main hand.", GREY) return end
    if c.unseen then line("The inspect gave no answer for this slot yet, so it is not counted. It is tried again while the player is close.", GREY) end
    if c.share then line(percent(c.share) .. " of the best item from before this content:", A.ShareColour(c.share)) end
    if c.ref then
        line(icon(c.ref.id) .. " " .. ns.ItemName(c.ref.id) .. (c.ref.crafted and " (crafted)" or "")
            .. (c.ref2 and " + " .. icon(c.ref2.id) .. " " .. ns.ItemName(c.ref2.id) or ""), BLUE)
    end
    if c.last then line("As good as new up to " .. c.last.label .. ".", GREEN) end
end

function A.EnchantLines(r, i)
    local e = r.enchantCells[i]
    if not e then return end
    line(e.state == "missing" and "Not enchanted" or ns.EnchantName(e.id), A.ENCHANT[e.state][2])
    if e.state == "unknown" then line("This enchant is not in the list, so it is not judged.", GREY) end
    if e.best and e.best ~= e.id and e.state ~= "good" then
        line("Best for " .. r.role.label .. ": " .. ns.EnchantName(e.best), BLUE)
        if e.share then line("Worth " .. percent(e.share) .. " of that one" .. (e.state == "fine" and ", still a strong enchant." or ". Below " .. percent(r.content.good) .. " counts as weak for " .. r.content.label .. "."), SOFT) end
    end
end

function A.GemLines(r, i)
    local g = r.gemCells[i]
    if not g then return end
    for _, gem in ipairs(g.gems) do line(icon(gem.id) .. " " .. ns.ItemName(gem.id) .. (gem.problem and " - " .. gem.problem or ""), gem.problem and YELLOW or GREEN) end
    if g.filled < g.total then line(g.total - g.filled .. " empty", RED) end
end

---------------------------------------------------------------- posting

A.KINDS = {
    { key = "auditPostMissing", label = "Missing", long = "Missing enchants and gems" }, { key = "auditPostEnchants", label = "Weak enchants", long = "Weak enchants" },
    { key = "auditPostGems", label = "Weak gems", long = "Weak gems" }, { key = "auditPostGear", label = "Weak gear", long = "Weak gear" },
}
local SETTING = { missing = "auditPostMissing", socket = "auditPostMissing", enchant = "auditPostEnchants", gem = "auditPostGems", gear = "auditPostGear" }

-- Where it can go: fixed places, then the channels you are in. A saved channel stays in the list while you are not in it.
function A.Targets()
    local out = { { "GROUP", "Raid or party" }, { "RAID_WARNING", "Raid warning" }, { "OFFICER", "Officer chat" }, { "GUILD", "Guild chat" }, { "SELF", "Only my chat" } }
    local server, seen = EnumerateServerChannels and { EnumerateServerChannels() } or {}, {}
    local function add(name)
        for _, s in ipairs(server) do if name:sub(1, #s) == s then return end end
        if not seen[name] then seen[name] = true out[#out + 1] = { "CHANNEL:" .. name, "Channel " .. name } end
    end
    local list = GetChannelList and { GetChannelList() } or {}
    for i = 1, #list, 3 do if type(list[i + 1]) == "string" then add(list[i + 1]) end end
    local saved = ns.set.auditPostTo:match("^CHANNEL:(.+)")
    if saved and not seen[saved] then out[#out + 1] = { ns.set.auditPostTo, "Channel " .. saved } end
    return out
end

function A.TargetLabel()
    for _, t in ipairs(A.Targets()) do if t[1] == ns.set.auditPostTo then return t[2] end end
    return "?"
end

function A.StepTarget(delta)
    local list, at = A.Targets(), 1
    for i, t in ipairs(list) do if t[1] == ns.set.auditPostTo then at = i end end
    ns.set.auditPostTo = list[(at - 1 + delta) % #list + 1][1]
end

-- One entry per problem, with its slot. mode: nil (toggles), "full" (everything), "weak" (only weak enchants/gems/gear and warnings).
local function entries(r, skipMissing, mode)
    local out = {}
    local all = mode == "full" or mode == "weak"
    if all or ns.set.auditPostGear then
        for _, text in ipairs(r.extra) do out[#out + 1] = text end
    end
    for _, f in ipairs(r.findings) do
        local isMissing = SETTING[f.kind] == "auditPostMissing"
        if (all or ns.set[SETTING[f.kind]]) and not ((skipMissing or mode == "weak") and isMissing) then
            out[#out + 1] = ns.AUDIT_SLOTS[f.i].label:lower() .. ": " .. A.Problem(f)
        end
    end
    return out
end

-- Missing things fit in a few lines for everybody; the rest gets a line per player.
function A.GroupLines(results, mode)
    local bare, sockets, weak, unknown = {}, {}, {}, 0
    for _, r in ipairs(results) do
        if r.none then unknown = unknown + 1
        elseif r.m then
            local a, b = {}, {}
            for _, f in ipairs(r.findings) do
                local slot = ns.AUDIT_SLOTS[f.i].label:lower()
                if f.kind == "missing" then a[#a + 1] = slot elseif f.kind == "socket" then b[#b + 1] = slot .. " " .. f.n end
            end
            if #a > 0 then bare[#bare + 1] = r.g.name .. " (" .. table.concat(a, ", ") .. ")" end
            if #b > 0 then sockets[#sockets + 1] = r.g.name .. " (" .. table.concat(b, ", ") .. ")" end
            local list = entries(r, true, mode)
            if #list > 0 then for _, l in ipairs(ns.ChatLines(r.g.name, list)) do weak[#weak + 1] = l end end
        end
    end
    local out = {}
    local function add(lines) for _, l in ipairs(lines) do out[#out + 1] = l end end
    if mode ~= "weak" and (mode == "full" or ns.set.auditPostMissing) then
        if #bare > 0 then add(ns.ChatLines("Not enchanted", bare)) end
        if #sockets > 0 then add(ns.ChatLines("Empty sockets", sockets)) end
    end
    if #weak > 0 then
        out[#out + 1] = "Could be better for " .. ns.AuditContent().label .. ":"
        add(weak)
    end
    if #out == 0 then out[1] = "Prep audit: nothing to fix" .. (unknown > 0 and ", but " .. unknown .. " not inspected yet." or ".") end
    return out
end

function A.PlayerLines(r, mode)
    local list = entries(r, false, mode)
    return #list > 0 and ns.ChatLines(r.g.name, list) or { r.g.name .. ": nothing to fix." }
end

local function anyKind()
    for _, k in ipairs(A.KINDS) do if ns.set[k.key] then return true end end
    ns.Say("Choose first what to post: missing, weak enchants, weak gems or weak gear.")
end

-- The game only accepts text for a channel straight from a click, so there each click sends one line.
local pending
function A.PostLabel(button, label) return pending and pending.button == button and pending.to == ns.set.auditPostTo and "Next line (" .. #pending.lines .. ")" or (label or "Post") end

-- make() returns the lines. key: tells two uses of the same button apart, such as another player.
function A.Post(button, key, make, label, force)
    if not force and not anyKind() then return end
    local to = ns.set.auditPostTo
    local channel = to:match("^CHANNEL:(.+)")
    if channel then
        local id = GetChannelName(channel)
        if not id or id == 0 then ns.Say("You are not in the channel " .. channel .. ".") return end
        if not (pending and pending.button == button and pending.to == to and pending.key == key) then pending = { button = button, to = to, key = key, lines = make() } end
        SendChatMessage(table.remove(pending.lines, 1), "CHANNEL", nil, id)
        if #pending.lines == 0 then pending = nil end
    else
        pending = nil
        if (to == "OFFICER" or to == "GUILD") and not IsInGuild() then ns.Say("You are not in a guild.") return end
        local lines = make()
        if to == "SELF" then for _, l in ipairs(lines) do ns.Say(l) end else ns.Chat(lines, to) end
    end
    button.text:SetText(A.PostLabel(button, label))
end
function A.ForgetPost() pending = nil end

-- Returns true if there was something to tell.
function A.Whisper(r)
    local list = entries(r)
    if #list == 0 then return false end
    ns.Chat(ns.ChatLines("To fix for " .. ns.AuditContent().label, list), "WHISPER", r.m.name)
    return true
end

function A.WhisperAll(results)
    if not anyKind() then return end
    local count = 0
    for _, r in ipairs(results) do
        if r.m and not r.none and not r.m.isPlayer and r.m.online and A.Whisper(r) then count = count + 1 end
    end
    ns.Say("Whispered " .. count .. " player(s).")
end

---------------------------------------------------------------- the window about one player

local WIDTH, ROW_H, TOP, BOTTOM = 640, 25, 84, 40
local win, guid, fallback, result
local rows = {}
local onlyIssues = false

local function tip(owner, fn)
    owner:SetScript("OnEnter", function()
        if not result then return end
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        fn(owner)
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function newRow(n)
    local row = CreateFrame("Frame", nil, win)
    rows[n] = row
    row:SetSize(WIDTH - 20, ROW_H - 1)
    row:SetPoint("TOPLEFT", 10, -TOP - (n - 1) * ROW_H)
    row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
    row.bg:SetAllPoints()
    local function part(x, width)
        local b = CreateFrame("Button", nil, row)
        b:SetSize(width, ROW_H - 1)
        b:SetPoint("LEFT", x, 0)
        b.text = ns.Text(b, 11)
        b.text:SetPoint("LEFT", 2, 0)
        b.text:SetPoint("RIGHT", -2, 0)
        return b
    end
    row.item = part(0, 300)
    row.item.icon = row.item:CreateTexture(nil, "ARTWORK")
    row.item.icon:SetSize(ROW_H - 3, ROW_H - 3)
    row.item.icon:SetPoint("LEFT", 1, 0)
    row.item.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.item.text:SetPoint("LEFT", ROW_H + 4, 0)
    row.item:SetScript("OnClick", function()
        local id = result and A.ItemId(result, row.i)
        local link = id and select(2, GetItemInfo(id))
        if link and IsModifiedClick() then HandleModifiedItemClick(link) end
    end)
    tip(row.item, function()
        local record = result.g.items[ns.AUDIT_SLOTS[row.i].slot]
        if record then GameTooltip:SetHyperlink("item:" .. record) else line(ns.AUDIT_SLOTS[row.i].label .. ": nothing worn", RED) end
        A.GearLines(result, row.i)
    end)
    row.share = part(302, 44)
    tip(row.share, function() line(ns.AUDIT_SLOTS[row.i].label) A.GearLines(result, row.i) end)
    row.enchant = part(348, 176)
    tip(row.enchant, function() line(ns.AUDIT_SLOTS[row.i].label) A.EnchantLines(result, row.i) end)
    row.gems = {}
    for g = 1, 4 do
        local b = CreateFrame("Button", nil, row)
        row.gems[g] = b
        b:SetSize(20, 20)
        b:SetPoint("LEFT", 526 + (g - 1) * 23, 0)
        b.edge = ns.Fill(b, "BACKGROUND", 1, 1, 1, 1)
        b.edge:SetAllPoints()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", 2, -2)
        b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        tip(b, function()
            if not b.gem.id then line("Empty socket", RED) return end
            GameTooltip:SetHyperlink("item:" .. b.gem.id)
            if b.gem.problem then line("Weak: " .. b.gem.problem, YELLOW) end
        end)
    end
    return row
end

local function drawRow(row, i)
    row.i = i
    local r, s = result, ns.AUDIT_SLOTS[i]
    local id, c, e, g = A.ItemId(r, i), r.slots[i], r.enchantCells[i], r.gemCells[i]
    row.item.icon:SetTexture(id and GetItemIcon(id) or UNKNOWN)
    row.item.icon:SetAlpha(id and 1 or 0.3)
    row.item.text:SetText(paint(s.label, GREY) .. "  " .. (id and itemName(id) or c and c.empty and paint("nothing", RED) or paint(c and c.unseen and "not seen yet" or "", GREY)))
    local share = c and c.share
    row.share.text:SetText(share and percent(share) or "")
    local colour = A.ShareColour(share or 1)
    row.share.text:SetTextColor(colour[1], colour[2], colour[3])
    local text = ""
    if e then text = "|T" .. SCROLL .. ":14|t " .. paint(e.state == "missing" and "not enchanted" or ns.EnchantName(e.id), A.ENCHANT[e.state][2]) end
    row.enchant.text:SetText(text)
    for n, b in ipairs(row.gems) do
        local gem = g and g.list[n]
        b:SetShown(gem ~= nil)
        b.gem = gem
        if gem then
            b.icon:SetTexture(gem.id and (GetItemIcon(gem.id) or UNKNOWN) or SOCKET[gem.socket] or SOCKET.R)
            local edge = not gem.id and RED or gem.problem and YELLOW or GREEN
            b.edge:SetVertexColor(edge[1], edge[2], edge[3], 1)
        end
    end
    row:Show()
end

local function hasIssue(i)
    for _, f in ipairs(result.findings) do if f.i == i then return true end end
    return false
end

function ns.RefreshAuditDetails()
    if not win or not win:IsShown() then return end
    result = ns.AuditOne(guid)
    local r, n = result, 0
    local who = r and r.g or ns.byGuid[guid] or fallback
    local c = RAID_CLASS_COLORS[who.class or ""] or { r = 1, g = 1, b = 1 }
    win.title:SetText(who.name)
    win.title:SetTextColor(c.r, c.g, c.b)
    win.role:SetShown(r ~= nil)
    if r then
        win.role.text:SetText(r.role.label .. (r.why == "chosen" and "*" or ""))
        win.fit:SetText(paint(r.verdict.label .. " " .. percent(r.total), { r.verdict.r, r.verdict.g, r.verdict.b }) .. "   Gear " .. paint(percent(r.gear), A.ShareColour(r.gear))
            .. (r.enchants and "   Enchants " .. paint(percent(r.enchants), A.ShareColour(r.enchants)) or "") .. (r.gems and "   Gems " .. paint(percent(r.gems), A.ShareColour(r.gems)) or ""))
        win.info:SetText(#r.extra > 0 and paint(table.concat(r.extra, "; "), RED)
            or "For " .. r.content.label .. ". " .. A.Source(r.g) .. "." .. (r.unseen > 0 and " " .. r.unseen .. " not seen yet and not counted." or ""))
        for i in ipairs(ns.AUDIT_SLOTS) do
            if not onlyIssues or hasIssue(i) then n = n + 1 drawRow(rows[n] or newRow(n), i) end
        end
        if n == 0 then win.info:SetText("Nothing to fix.") end
    else
        win.fit:SetText("Not inspected yet.")
        win.info:SetText("Stand close, out of combat. This window fills in by itself.")
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    win:SetHeight(TOP + math.max(1, n) * ROW_H + BOTTOM)
    win.only.text:SetText(onlyIssues and "Show all items" or "Only what to fix")
    win.post.text:SetText(A.PostLabel(win.post))
    win.postWeak.text:SetText(A.PostLabel(win.postWeak, "Post weak"))
    win.postFull.text:SetText(A.PostLabel(win.postFull, "Post full"))
    win.to:SetText("to " .. A.TargetLabel())
    win.whisper:SetShown(r and r.m and not r.m.isPlayer and r.m.online and true or false)
end

-- The next player in the order of the audit window.
local function step(delta)
    local list, at = ns.Audit(ns.set.auditEveryone), 0
    if #list == 0 then return end
    for i, r in ipairs(list) do if r.guid == guid then at = i end end
    ns.ShowAuditDetails(list[(at - 1 + delta) % #list + 1].guid)
end

local function create()
    win = CreateFrame("Frame", "CrusaderRaidToolsAuditDetails", UIParent)
    win:Hide()
    win:SetFrameStrata("DIALOG")
    win:SetSize(WIDTH, 200)
    win:EnableMouse(true)
    ns.Fill(win, "BACKGROUND", 0.06, 0.07, 0.09, 0.98):SetAllPoints()
    local head = CreateFrame("Frame", nil, win)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(26)
    ns.Fill(head, "BACKGROUND", 0.12, 0.14, 0.18, 1):SetAllPoints()
    ns.MakeMovable(win, head, "CrusaderRaidToolsAuditDetails")
    ns.RestorePosition(win, "CrusaderRaidToolsAuditDetails", "TOP", 0, -60)
    win.title = ns.Text(head, 14)
    win.title:SetPoint("LEFT", 10, 0)
    ns.TextButton(head, "X", 20, function() win:Hide() end):SetPoint("RIGHT", -4, 0)
    ns.TextButton(head, ">", 20, function() step(1) end):SetPoint("RIGHT", -30, 0)
    ns.TextButton(head, "<", 20, function() step(-1) end):SetPoint("RIGHT", -54, 0)
    win.role = ns.TextButton(win, "", 80, function()
        if not result then return end
        ns.NextRole(result.g)
        ns.RefreshAudit()
    end)
    win.role:SetPoint("TOPLEFT", 10, -32)
    win.fit = ns.Text(win, 12)
    win.fit:SetPoint("TOPLEFT", 98, -36)
    win.only = ns.TextButton(win, "", 110, function() onlyIssues = not onlyIssues ns.RefreshAuditDetails() end)
    win.only:SetPoint("TOPRIGHT", -10, -32)
    win.info = ns.Text(win, 11)
    win.info:SetPoint("TOPLEFT", 10, -60)
    win.info:SetWidth(WIDTH - 20)
    win.info:SetTextColor(0.6, 0.66, 0.72)
    win.post = ns.TextButton(win, "Post", 74, function(b)
        if result then A.Post(b, guid, function() return A.PlayerLines(result) end) end
    end)
    win.post:SetPoint("BOTTOMLEFT", 10, 10)
    win.postWeak = ns.TextButton(win, "Post weak", 78, function(b)
        if result then A.Post(b, guid .. ":weak", function() return A.PlayerLines(result, "weak") end, "Post weak", true) end
    end)
    win.postWeak:SetPoint("LEFT", win.post, "RIGHT", 6, 0)
    win.postFull = ns.TextButton(win, "Post full", 74, function(b)
        if result then A.Post(b, guid .. ":full", function() return A.PlayerLines(result, "full") end, "Post full", true) end
    end)
    win.postFull:SetPoint("LEFT", win.postWeak, "RIGHT", 6, 0)
    win.to = ns.Text(win, 11)
    win.to:SetPoint("LEFT", win.postFull, "RIGHT", 8, 0)
    win.to:SetTextColor(0.6, 0.66, 0.72)
    win.whisper = ns.TextButton(win, "Whisper", 80, function()
        if result and result.m and anyKind() and not A.Whisper(result) then ns.Say("Nothing to tell " .. result.g.name .. ".") end
    end)
    win.whisper:SetPoint("BOTTOMRIGHT", -10, 10)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsAuditDetails" end
end

-- name, class: only needed for somebody who is not in the group and was never inspected.
function ns.ShowAuditDetails(id, name, class)
    if not id then return end
    if not win then create() end
    guid, fallback = id, { name = name or "Unknown", class = class }
    A.ForgetPost()
    win:Show()
    ns.RefreshAuditDetails()
end

function ns.AuditTarget()
    if not UnitIsPlayer("target") then ns.Say("Target a player first.") return end
    ns.ShowAuditDetails(UnitGUID("target"), ns.ShortName(UnitName("target")), select(2, UnitClass("target")))
    if not UnitIsUnit("target", "player") and not ns.OwnGear(UnitGUID("target")) then ns.InspectTarget() end
end

-- "/crt audit name": members of the group first, then anybody inspected before.
function ns.AuditByName(name)
    local m = ns.FindMember(name)
    if m then ns.ShowAuditDetails(m.guid) return end
    for id, g in pairs(ns.db.gear) do if g.name and g.name:lower() == name then ns.ShowAuditDetails(id) return end end
    ns.Say("Nobody called " .. name .. " in the group or inspected before.")
end
