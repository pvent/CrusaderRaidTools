-- One window for everything: a menu on the left, and the audit, check, marks and so on as its pages.
local _, ns = ...

local BAR_H, PAD, ROW_H = 26, 6, 24

-- Shared by the menu and the quick bar. win: the page's frame name.
ns.PAGES = {
    { key = "audit", label = "Audit", short = "A", tip = "Prep audit", win = "Audit", icon = "Interface\\Icons\\INV_Chest_Plate06", fn = function() ns.ShowAudit() end },
    { key = "check", label = "Check", short = "C", tip = "Raid check: food, flasks, buffs", win = "Readiness", icon = "Interface\\Icons\\INV_Misc_Food_15", fn = function() ns.ShowReadiness() end },
    { key = "assign", label = "Assign", short = "S", tip = "Boss assignments", win = "Assign", icon = "Interface\\Icons\\INV_Misc_Note_01", fn = function() ns.ShowAssign() end },
    { key = "bless", label = "Blessings", short = "P", tip = "Paladin blessings, shared with PallyPower", win = "Blessings", icon = "Interface\\Icons\\Spell_Magic_GreaterBlessingofKings", fn = function() ns.ShowBlessings() end },
    { key = "marks", label = "Marks", short = "M", tip = "Raid marks for players and packs", win = "Marks", icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", fn = function() ns.ShowMarks() end },
    { key = "loot", label = "Loot", short = "L", tip = "Loot history and who gains most", win = "Loot", icon = "Interface\\Icons\\INV_Misc_Bag_08", fn = function() ns.ShowLoot() end },
    { key = "rolls", label = "Rolls", short = "R", tip = "Soft reserves and items won this raid", win = "Rolls", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", fn = function() ns.ShowReserves() end },
    { key = "import", label = "Invites", short = "I", tip = "Invite from Raid-Helper or a list", win = "Import", icon = "Interface\\Icons\\INV_Letter_15", fn = function() ns.ShowImport() end },
    { key = "cc", label = "Breaks", short = "K", tip = "Crowd control breaks", win = "Breaks", icon = "Interface\\Icons\\Spell_Nature_Polymorph", fn = function() ns.ShowBreaks() end },
    { key = "options", label = "Options", short = "O", tip = "Options", win = "Options", icon = "Interface\\Icons\\Trade_Engineering", fn = function() ns.ToggleOptions() end },
    -- Only on the quick bar: not a page of the window.
    { key = "bars", label = "Bars", short = "B", tip = "Which bars and lists show, and where", more = "Right-click: all on or off", icon = "Interface\\Icons\\INV_Misc_Spyglass_03", barOnly = true, fn = function(b) ns.ToggleBars(b) end },
}
local byKey, byWin = {}, {}
for _, p in ipairs(ns.PAGES) do
    byKey[p.key] = p
    if p.win then byWin["CrusaderRaidTools" .. p.win] = p end
end

-- Pages in the order the user chose; new ones go to the end.
function ns.PageOrder()
    local saved, out, seen = ns.db.pages, {}, {}
    for _, key in ipairs(saved.order or {}) do
        if byKey[key] and not seen[key] then out[#out + 1], seen[key] = byKey[key], true end
    end
    for _, p in ipairs(ns.PAGES) do if not seen[p.key] then out[#out + 1] = p end end
    return out
end

function ns.MovePage(index, delta)
    local keys = {}
    for i, p in ipairs(ns.PageOrder()) do keys[i] = p.key end
    if not keys[index + delta] then return end
    keys[index], keys[index + delta] = keys[index + delta], keys[index]
    ns.db.pages.order = keys
end

-- what: "label" or "short"; the user's own text comes first.
function ns.PageText(p, what)
    local own = ns.db.pages[what]
    return own and own[p.key] or p[what]
end
function ns.SetPageText(p, what, text)
    ns.db.pages[what] = ns.db.pages[what] or {}
    ns.db.pages[what][p.key] = text ~= "" and text ~= p[what] and text or nil
end

-- Text, letter or icon on a menu or bar button.
function ns.PageButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b.bg = ns.Fill(b, "BACKGROUND", 0.14, 0.16, 0.2, 1)
    b.bg:SetAllPoints()
    b.text = ns.Text(b, 11, "CENTER")
    b.text:SetPoint("LEFT", 3, 0)
    b.text:SetPoint("RIGHT", -3, 0)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("CENTER")
    function b:Draw(p, style, size)
        b.page = p
        b.icon:SetShown(style == "icon")
        b.text:SetShown(style ~= "icon")
        if style == "icon" then
            b.icon:SetTexture(p.icon)
            b.icon:SetSize(size - 6, size - 6)
        else
            b.text:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", math.max(10, math.floor(size * (style == "short" and 0.48 or 0.42))), "")
            b.text:SetText(ns.PageText(p, style == "short" and "short" or "label"))
        end
    end
    b:SetScript("OnEnter", function()
        b.bg:SetVertexColor(0.24, 0.42, 0.55, 1)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:AddLine(b.page.tip, 1, 1, 1)
        if b.page.more then GameTooltip:AddLine(b.page.more, 0.4, 0.75, 0.95) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        if b.on then b.bg:SetVertexColor(0.16, 0.3, 0.4, 1) else b.bg:SetVertexColor(0.14, 0.16, 0.2, 1) end
        GameTooltip:Hide()
    end)
    return b
end

---------------------------------------------------------------- the window

local hub, current
local nav = {}

local function navWidth() return ns.set.menuStyle == "text" and 84 or 36 end

function ns.RefreshHub()
    if not hub or not current then return end
    local w = navWidth()
    local pages = {}
    for _, p in ipairs(ns.PageOrder()) do if not p.barOnly then pages[#pages + 1] = p end end
    for i, p in ipairs(pages) do
        local b = nav[i]
        b:SetSize(w - PAD * 2 + 4, ROW_H)
        b:SetPoint("TOPLEFT", 4, -BAR_H - PAD - (i - 1) * (ROW_H + 3))
        b:Draw(p, ns.set.menuStyle, ROW_H + 2)
        b.on = byWin[current.name] == p
        if b.on then
            b.bg:SetVertexColor(0.16, 0.3, 0.4, 1)
            b.text:SetTextColor(0.31, 0.76, 0.97)
        else
            b.bg:SetVertexColor(0.14, 0.16, 0.2, 1)
            b.text:SetTextColor(0.85, 0.88, 0.92)
        end
    end
    hub.side:SetWidth(w)
    current:ClearAllPoints()
    current:SetPoint("TOPLEFT", hub, "TOPLEFT", w, 0)
    hub:SetSize(w + current:GetWidth(), math.max(current:GetHeight(), BAR_H + PAD * 2 + #nav * (ROW_H + 3)))
    hub.title:SetText(current.title)
end

local function create()
    hub = CreateFrame("Frame", "CrusaderRaidToolsHub", UIParent)
    hub:SetFrameStrata("HIGH")
    hub:EnableMouse(true)
    hub.bg = ns.Fill(hub, "BACKGROUND", 0.06, 0.07, 0.09, 1)
    hub.bg:SetAllPoints()
    hub.side = CreateFrame("Frame", nil, hub)
    hub.side:SetPoint("TOPLEFT")
    hub.side:SetPoint("BOTTOMLEFT")
    ns.Fill(hub.side, "BACKGROUND", 0.09, 0.1, 0.13, 1):SetAllPoints()
    for _, p in ipairs(ns.PAGES) do
        if not p.barOnly then
            local b = ns.PageButton(hub.side)
            nav[#nav + 1] = b
            b:SetScript("OnClick", function(self)
                if byWin[current.name] ~= self.page then self.page.fn() end -- a second click must not close the window
            end)
        end
    end
    local bar = CreateFrame("Frame", nil, hub)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(BAR_H)
    bar:SetFrameLevel(hub:GetFrameLevel() + 10)
    ns.Fill(bar, "BACKGROUND", 0.11, 0.13, 0.17, 1):SetAllPoints()
    local accent = ns.Fill(bar, "ARTWORK", 0.31, 0.76, 0.97, 1)
    accent:SetPoint("BOTTOMLEFT")
    accent:SetPoint("BOTTOMRIGHT")
    accent:SetHeight(1)
    hub.title = ns.Text(bar, 13)
    hub.title:SetPoint("LEFT", 10, 0)
    ns.TextButton(bar, "X", 20, function() hub:Hide() end):SetPoint("RIGHT", -3, 0)
    ns.MakeMovable(hub, bar, "CrusaderRaidToolsHub")
    ns.RestorePosition(hub, "CrusaderRaidToolsHub", "TOPLEFT", 160, -90) -- grows right and down, so the menu stays put
    -- Closed with X or Escape: the page is closed too.
    hub:SetScript("OnHide", function()
        local page = current
        current = nil
        if page then page.close(page) end
    end)
    hub:Hide()
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsHub" end
end

-- A page of the window. It behaves like a window of its own: Show opens it in place of the page before, Hide closes everything.
function ns.Window(name, title, width, height)
    if not hub then create() end
    local f = CreateFrame("Frame", name, hub)
    f.name, f.title = name, title
    f:SetSize(width, height)
    local show = f.Show
    f.close = f.Hide
    f:Hide()
    function f:Show()
        local old = current
        current = f
        if old and old ~= f then old.close(old) end
        show(f)
        if byWin[name] then ns.set.lastPage = byWin[name].key end
        ns.RefreshHub()
        hub:Show()
    end
    function f:Hide()
        if current == f then hub:Hide() else f.close(f) end
    end
    f:SetScript("OnSizeChanged", function() if current == f then ns.RefreshHub() end end)
    return f
end

-- Opens the page used last, or closes the window.
function ns.ToggleHub()
    if current then hub:Hide() else (byKey[ns.set.lastPage] or ns.PAGES[1]).fn() end
end
ns.Command("menu", function() ns.ToggleHub() end)

---------------------------------------------------------------- quick bar

local BAR_PAD, GAP = 4, 3
local bar
local buttons = {}
local MAIN_PAGE = { key = "main", label = "CRT", short = "C", tip = "Open main window", icon = "Interface\Icons\INV_Misc_Spyglass_03" }

function ns.RefreshBar()
    if not bar then return end
    local style, size, vertical = ns.set.barStyle, ns.set.barSize, ns.set.barLayout == "col"
    local expandable, expanded = ns.set.barExpandable, ns.set.barExpanded
    local shown, longest = {}, expandable and #MAIN_PAGE.label or 0
    for _, p in ipairs(ns.PageOrder()) do
        if ns.db.barButtons[p.key] ~= false then
            shown[#shown + 1] = p
            longest = math.max(longest, #ns.PageText(p, "label"))
        end
    end
    local width = style == "text" and math.max(40, math.floor(longest * size * 0.27) + 14) or size
    local slot = 0
    local function place(b, page)
        slot = slot + 1
        b:SetSize(width, size)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", BAR_PAD + (vertical and 0 or (slot - 1) * (width + GAP)), -BAR_PAD - (vertical and (slot - 1) * (size + GAP) or 0))
        b:Draw(page, style, size)
    end
    bar.main:SetShown(expandable and true or false)
    if expandable then
        MAIN_PAGE.more = expanded and "Right-click: collapse quick bar" or "Right-click: expand quick bar"
        place(bar.main, MAIN_PAGE)
    end
    local showAll = not expandable or expanded
    for i, b in ipairs(buttons) do
        local on = showAll and shown[i] ~= nil
        b:SetShown(on)
        if on then place(b, shown[i]) end
    end
    local n = math.max(1, slot)
    local long = function(one) return n * one + (n - 1) * GAP + BAR_PAD * 2 end
    bar:SetSize(vertical and width + BAR_PAD * 2 or long(width), vertical and long(size) or size + BAR_PAD * 2)
    bar.bg:SetVertexColor(0.05, 0.06, 0.08, ns.set.barBgAlpha)
    bar.count = slot
    ns.RefreshBarShown()
end
function ns.RefreshBarShown() if bar then bar:SetShown(ns.PanelOn("bar") and bar.count > 0) end end

function ns.CreateBar()
    bar = CreateFrame("Frame", "CrusaderRaidToolsBar", UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar.bg = ns.Fill(bar, "BACKGROUND", 0.05, 0.06, 0.08, 0.5)
    bar.bg:SetAllPoints()
    ns.MakeMovable(bar, bar, "CrusaderRaidToolsBar", function() return ns.set.barLocked end)
    ns.RestorePosition(bar, "CrusaderRaidToolsBar", "TOP", 0, -18)
    bar.main = ns.PageButton(bar)
    bar.main:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bar.main:SetScript("OnClick", function(_, click)
        if click == "RightButton" then ns.set.barExpanded = not ns.set.barExpanded ns.RefreshBar() else ns.ToggleHub() end
    end)
    bar.main:RegisterForDrag("LeftButton")
    bar.main:SetScript("OnDragStart", bar:GetScript("OnDragStart"))
    bar.main:SetScript("OnDragStop", bar:GetScript("OnDragStop"))
    for i in ipairs(ns.PAGES) do
        local b = ns.PageButton(bar)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(_, click)
            if click ~= "RightButton" then b.page.fn(b) elseif b.page.barOnly then ns.ToggleAllPanels() end
        end)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", bar:GetScript("OnDragStart"))
        b:SetScript("OnDragStop", bar:GetScript("OnDragStop"))
        buttons[i] = b
    end
    ns.RefreshBar()
end

ns.Command("bar", function(arg)
    if arg == "text" or arg == "short" or arg == "icon" then
        ns.set.barStyle, ns.set.barShown = arg, true
    elseif arg == "lock" then
        ns.set.barLocked = not ns.set.barLocked
        ns.Say(ns.set.barLocked and "Quick bar locked." or "Quick bar unlocked.")
    elseif arg == "expand" then
        ns.set.barExpandable, ns.set.barExpanded = true, not ns.set.barExpanded
    else
        ns.TogglePanel("bar")
    end
    ns.RefreshBar()
    ns.RefreshOptions()
end)
