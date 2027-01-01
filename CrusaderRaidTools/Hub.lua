-- One window for everything: a menu on the left, and the audit, check, marks and so on as its pages.
local _, ns = ...

local BAR_H, PAD, ROW_H = 26, 6, 24

-- The menu of the window. win: the page's frame name.
ns.PAGES = {
    { key = "audit", label = "Audit", short = "A", tip = "Prep audit", win = "Audit", icon = "Interface\\Icons\\INV_Chest_Plate06", fn = function() ns.ShowAudit() end },
    { key = "check", label = "Check", short = "C", tip = "Raid check: food, flasks, buffs", win = "Readiness", icon = "Interface\\Icons\\INV_Misc_Food_15", fn = function() ns.ShowReadiness() end },
    { key = "assign", label = "Assign", short = "S", tip = "Boss assignments", win = "Assign", icon = "Interface\\Icons\\INV_Misc_Note_01", fn = function() ns.ShowAssign() end },
    { key = "bless", label = "Blessings", short = "P", tip = "Paladin blessings, shared with PallyPower", win = "Blessings", icon = "Interface\\Icons\\Spell_Magic_GreaterBlessingofKings", fn = function() ns.ShowBlessings() end },
    { key = "marks", label = "Marks", short = "M", tip = "Raid marks for players and packs", win = "Marks", icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", fn = function() ns.ShowMarks() end },
    { key = "loot", label = "Loot", short = "L", tip = "Loot history and who gains most", win = "Loot", icon = "Interface\\Icons\\INV_Misc_Bag_08", fn = function() ns.ShowLoot() end },
    { key = "rolls", label = "Rolls", short = "R", tip = "Soft reserves and items won this raid", win = "Rolls", icon = "Interface\\Buttons\\UI-GroupLoot-Dice-Up", fn = function() ns.ShowReserves() end },
    { key = "import", label = "Invites", short = "I", tip = "Invite from Raid-Helper or a list", win = "Import", icon = "Interface\\Icons\\INV_Letter_15", fn = function() ns.ShowImport() end },
    { key = "summon", label = "Summon", short = "U", tip = "Warlocks: who asks for a summon", win = "Summon", icon = "Interface\\Icons\\Spell_Shadow_Twilight", fn = function() ns.ShowSummon() end },
    { key = "cc", label = "Breaks", short = "K", tip = "Crowd control breaks", win = "Breaks", icon = "Interface\\Icons\\Spell_Nature_Polymorph", fn = function() ns.ShowBreaks() end },
    { key = "options", label = "Options", short = "O", tip = "Options", win = "Options", icon = "Interface\\Icons\\Trade_Engineering", fn = function() ns.ToggleOptions() end },
}

-- The quick bar: things to do, not pages. on: shown unless the user chose otherwise.
ns.ACTIONS = {
    { key = "reserves", on = true, label = "Soft res", short = "SR", tip = "Import soft reserves", icon = "Interface\\Icons\\INV_Scroll_03", fn = function() ns.ShowReserves() end },
    { key = "import", on = true, label = "Roster", short = "RI", tip = "Import a roster and invite it", icon = "Interface\\Icons\\INV_Letter_15", fn = function() ns.ShowImport() end },
    { key = "invite", on = true, label = "Invite", short = "I", tip = "Invite the guild", more = "Asks once more. The rank is set in Options, Group.", icon = "Interface\\Icons\\INV_Misc_Horn_01", fn = function() ns.InviteGuild() end },
    { key = "disband", on = true, label = "Disband", short = "D", tip = "Disband group (kick everyone)", more = "Saves the party or raid for Reinvite. Click twice to confirm.", icon = "Interface\\Icons\\Ability_Rogue_FeignDeath", fn = function() ns.Disband() end },
    { key = "reinvite", on = true, label = "Reinvite", short = "RE", tip = "Bring the saved group back", icon = "Interface\\Icons\\Spell_Holy_Resurrection", fn = function() ns.Reinvite() end },
    { key = "summon", label = "Summon", short = "SU", tip = "Warlock summon queue", more = "Group members type 123 in party or raid chat.", icon = "Interface\\Icons\\Spell_Shadow_Twilight", fn = function() ns.ShowSummon() end },
    { key = "loot", on = true, label = "Loot", short = "L", tip = "Loot history", icon = "Interface\\Icons\\INV_Misc_Bag_08", fn = function() ns.ShowLoot() end },
    { key = "bags", label = "Bag rolls", short = "BR", tip = "Roll items from your bags", more = "For items that were looted already or given by mistake.", icon = "Interface\\Icons\\INV_Misc_Dice_01", fn = function() ns.ShowBagLoot() end },
    { key = "audit", on = true, label = "Audit", short = "A", tip = "Prep audit", icon = "Interface\\Icons\\INV_Chest_Plate06", fn = function() ns.ShowAudit() end },
    { key = "buffs", on = true, label = "My buffs", short = "B", tip = "Show or hide My buffs", icon = "Interface\\Icons\\Spell_Holy_WordFortitude", fn = function() ns.TogglePanel("buffs") end },
    { key = "check", label = "Raid check", short = "C", tip = "Food, flasks and buffs", icon = "Interface\\Icons\\INV_Misc_Food_15", fn = function() ns.ShowReadiness() end },
    { key = "ready", label = "Ready?", short = "R", tip = "Start a ready check", icon = "Interface\\RaidFrame\\ReadyCheck-Ready", fn = function()
        if UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") then DoReadyCheck() else ns.Say("Only the leader or an assistant can start a ready check.") end
    end },
    { key = "tracker", label = "Cooldowns", short = "CD", tip = "Show or hide the cooldowns", icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", fn = function() ns.TogglePanel("tracker") end },
    { key = "mana", label = "Mana", short = "MA", tip = "Show or hide the mana window", icon = "Interface\\Icons\\INV_Potion_76", fn = function() ns.TogglePanel("mana") end },
    { key = "assign", label = "Assign", short = "S", tip = "Boss assignments", icon = "Interface\\Icons\\INV_Misc_Note_01", fn = function() ns.ShowAssign() end },
    { key = "bless", label = "Blessings", short = "P", tip = "Paladin blessings", icon = "Interface\\Icons\\Spell_Magic_GreaterBlessingofKings", fn = function() ns.ShowBlessings() end },
    { key = "marks", label = "Marks", short = "M", tip = "Raid marks", icon = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", fn = function() ns.ShowMarks() end },
    { key = "bars", label = "Bars", short = "BA", tip = "Which bars and lists show, and where", more = "Right-click: all on or off", icon = "Interface\\Icons\\INV_Misc_Spyglass_03",
        fn = function(b) ns.ToggleBars(b) end, right = function() ns.ToggleAllPanels() end },
}

-- Both lists can be edited: order and texts are kept in ns.db.pages and ns.db.quick.
local LISTS = { pages = ns.PAGES, quick = ns.ACTIONS }
-- The function (see Features.lua) a page or button belongs to, where its key is not the same.
local FEATURE = { import = "invites", invite = "invites", reserves = "rolls", bags = "rolls", disband = "regroup", reinvite = "regroup", tracker = "cooldowns" }
local ALWAYS = { options = true, ready = true, bars = true }
local byKey, byWin = { pages = {}, quick = {} }, {}
for store, list in pairs(LISTS) do
    for _, p in ipairs(list) do
        p.store, byKey[store][p.key] = store, p
        p.feature = not ALWAYS[p.key] and (FEATURE[p.key] or p.key) or nil
        if p.win then byWin["CrusaderRaidTools" .. p.win] = p end
    end
end

-- A list in the order the user chose; new ones go to the end.
function ns.PageOrder(store)
    local out, seen = {}, {}
    for _, key in ipairs(ns.db[store].order or {}) do
        if byKey[store][key] and not seen[key] then out[#out + 1], seen[key] = byKey[store][key], true end
    end
    for _, p in ipairs(LISTS[store]) do if not seen[p.key] then out[#out + 1] = p end end
    return out
end

function ns.MovePage(store, index, delta)
    local keys = {}
    for i, p in ipairs(ns.PageOrder(store)) do keys[i] = p.key end
    if not keys[index + delta] then return end
    keys[index], keys[index + delta] = keys[index + delta], keys[index]
    ns.db[store].order = keys
end

-- what: "label", "short" or "icon"; the user's own choice comes first.
function ns.PageText(p, what)
    local own = p.store and ns.db[p.store][what]
    return own and own[p.key] or p[what]
end
function ns.SetPageText(p, what, text)
    local db = ns.db[p.store]
    db[what] = db[what] or {}
    db[what][p.key] = text ~= "" and text ~= p[what] and text or nil
end

function ns.ActionOn(p)
    local own = ns.db.quick.on and ns.db.quick.on[p.key]
    if own == nil then return p.on or false end
    return own
end
function ns.SetActionOn(p, on)
    ns.db.quick.on = ns.db.quick.on or {}
    ns.db.quick.on[p.key] = on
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
            b.icon:SetTexture(ns.PageText(p, "icon"))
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
    local shown = 0
    for _, p in ipairs(ns.PageOrder("pages")) do if ns.FeatureOn(p.feature) then
        shown = shown + 1
        local i, b = shown, nav[shown]
        b:Show()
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
    end end
    for i = shown + 1, #nav do nav[i]:Hide() end
    hub.side:SetWidth(w)
    current:ClearAllPoints()
    current:SetPoint("TOPLEFT", hub, "TOPLEFT", w, 0)
    hub:SetSize(w + current:GetWidth(), math.max(current:GetHeight(), BAR_H + PAD * 2 + shown * (ROW_H + 3)))
    hub.title:SetText(current.title)
end

local function create()
    hub = CreateFrame("Frame", "CrusaderRaidToolsHub", UIParent)
    ns.Manage(hub, "CrusaderRaidToolsHub")
    hub:EnableMouse(true)
    hub.bg = ns.Fill(hub, "BACKGROUND", 0.06, 0.07, 0.09, 1)
    hub.bg:SetAllPoints()
    hub.side = CreateFrame("Frame", nil, hub)
    hub.side:SetPoint("TOPLEFT")
    hub.side:SetPoint("BOTTOMLEFT")
    ns.Fill(hub.side, "BACKGROUND", 0.09, 0.1, 0.13, 1):SetAllPoints()
    for i in ipairs(ns.PAGES) do
        local b = ns.PageButton(hub.side)
        nav[i] = b
        b:SetScript("OnClick", function(self)
            if byWin[current.name] ~= self.page then self.page.fn() end -- a second click must not close the window
        end)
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
        ns.Front(hub) -- it may have been open behind another window
    end
    function f:Hide()
        if current == f then hub:Hide() else f.close(f) end
    end
    f:SetScript("OnSizeChanged", function() if current == f then ns.RefreshHub() end end)
    return f
end

function ns.HubOpen() return current ~= nil end
function ns.CloseFeaturePage(key)
    local p = current and byWin[current.name]
    if p and p.feature == key then hub:Hide() end
end

-- Opens the page used last, or closes the window.
function ns.ToggleHub()
    if current then hub:Hide() return end
    local last = byKey.pages[ns.set.lastPage]
    if last and ns.FeatureOn(last.feature) then last.fn() return end
    for _, p in ipairs(ns.PageOrder("pages")) do if ns.FeatureOn(p.feature) then p.fn() return end end
end
ns.Command("menu", function() ns.ToggleHub() end)

---------------------------------------------------------------- quick bar

local BAR_PAD, GAP = 4, 3
local bar
local buttons = {}
-- Always first. With barExpandable the others only show after a right-click on it.
local MAIN = { key = "main", label = "CRT", short = "C", tip = "Open or close the window", icon = ns.ICON }

function ns.RefreshBar()
    if not bar then return end
    local style, size, vertical = ns.set.barStyle, ns.set.barSize, ns.set.barLayout == "col"
    local expandable, expanded = ns.set.barExpandable, ns.set.barExpanded
    local shown, longest = {}, #MAIN.label
    for _, p in ipairs(ns.PageOrder("quick")) do
        if ns.ActionOn(p) and ns.FeatureOn(p.feature) then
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
    MAIN.more = not expandable and "Right-click: options" or expanded and "Right-click: fewer buttons" or "Right-click: all buttons"
    place(bar.main, MAIN)
    local showAll = not expandable or expanded
    for i, b in ipairs(buttons) do
        local on = showAll and shown[i] ~= nil
        b:SetShown(on)
        if on then place(b, shown[i]) end
    end
    local n = math.max(1, slot)
    local long = function(one) return n * one + (n - 1) * GAP + BAR_PAD * 2 end
    -- Keep the main button anchored at TOPLEFT so rolling out/in extends away from it.
    if bar:GetLeft() and bar:GetTop() then ns.PinCorner(bar, "CrusaderRaidToolsBar") end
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
        if click ~= "RightButton" then ns.ToggleHub()
        elseif ns.set.barExpandable then ns.set.barExpanded = not ns.set.barExpanded ns.RefreshBar()
        else ns.OpenOptions("menu") end
    end)
    bar.main:RegisterForDrag("LeftButton")
    bar.main:SetScript("OnDragStart", bar:GetScript("OnDragStart"))
    bar.main:SetScript("OnDragStop", bar:GetScript("OnDragStop"))
    for i in ipairs(ns.ACTIONS) do
        local b = ns.PageButton(bar)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(_, click)
            if click ~= "RightButton" then b.page.fn(b) elseif b.page.right then b.page.right() end
        end)
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", bar:GetScript("OnDragStart"))
        b:SetScript("OnDragStop", bar:GetScript("OnDragStop"))
        buttons[i] = b
    end
    ns.ListGrip(bar, { setting = "barSize", low = 18, high = 44, step = 2, refresh = function() ns.RefreshBar() end, locked = function() return ns.set.barLocked end })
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
