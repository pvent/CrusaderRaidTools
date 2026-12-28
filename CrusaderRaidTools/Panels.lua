-- The bars and lists on the screen: which are on, where each one shows, and the small panel to set that.
local _, ns = ...

-- may: only shows while this is true. on, where: names of the settings. frame: global name, to know what can be seen right now.
ns.PANELS = {
    { key = "tracker", label = "Cooldowns", on = "shown", where = "visibility", frame = "CrusaderRaidToolsTracker", refresh = function() ns.RefreshTracker() end },
    { key = "mana", label = "Mana", on = "manaShown", where = "manaWhere", frame = "CrusaderRaidToolsMana", refresh = function() ns.RefreshMana() end },
    { key = "buffs", label = "My buffs", on = "buffList", where = "buffWhere", frame = "CrusaderRaidToolsBuffs", refresh = function() ns.RefreshBuffs() end },
    { key = "marks", label = "Marks bar", on = "markBar", where = "markWhere", frame = "CrusaderRaidToolsMarkBar", refresh = function() ns.marks.RefreshBar() end,
        may = function() return not IsInRaid() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") end },
    { key = "bar", label = "Quick bar", on = "barShown", where = "barWhere", frame = "CrusaderRaidToolsBar", refresh = function() ns.RefreshBar() end },
}
ns.WHERE = {
    { "always", "Always" }, { "group", "In any group" }, { "raid", "In a raid group" },
    { "inraid", "Inside raids" }, { "indungeon", "Inside dungeons" }, { "instance", "Raids and dungeons" },
    { "world", "Open world" }, { "never", "Never" },
}

local byKey = {}
for _, p in ipairs(ns.PANELS) do byKey[p.key] = p end

local function zone()
    local inside, kind = IsInInstance()
    return inside and kind or "none"
end

local RULES = {
    always = function() return true end,
    group = function() return IsInGroup() or IsInRaid() end,
    raid = function() return IsInRaid() end,
    inraid = function() return zone() == "raid" end,
    indungeon = function() return zone() == "party" end,
    instance = function() return zone() == "raid" or zone() == "party" end,
    world = function() return zone() == "none" end,
    never = function() return false end,
}

-- Opened with a button where it would not show by itself: stays until you go to another kind of zone.
local opened = {} -- [key] = zone
function ns.PanelOpened(key) return ns.set[byKey[key].on] and opened[key] == zone() end

function ns.PanelOn(key)
    local p = byKey[key]
    if not ns.set[p.on] or p.may and not p.may() then return false end
    return opened[key] == zone() or (RULES[ns.set[p.where]] or RULES.always)() and true or false
end

local was = {} -- [key] = its two settings, to notice a change in the options
local function remember()
    for _, p in ipairs(ns.PANELS) do was[p.key] = tostring(ns.set[p.on]) .. ns.set[p.where] end
end
-- After a change in the options the setting counts again, not the button used before.
function ns.PanelsEdited()
    for _, p in ipairs(ns.PANELS) do
        if was[p.key] ~= tostring(ns.set[p.on]) .. ns.set[p.where] then opened[p.key] = nil end
    end
    remember()
end

local function changed()
    remember()
    for _, p in ipairs(ns.PANELS) do p.refresh() end
    ns.RefreshBars()
    ns.RefreshOptions()
end

-- Hides it when it can be seen, else shows it now, wherever you are.
function ns.TogglePanel(key)
    local p = byKey[key]
    local frame = _G[p.frame]
    local seen = frame and frame:IsShown()
    if p.may and not p.may() then
        seen = ns.set[p.on]
        ns.Say(p.label .. (seen and " off." or " on. It shows once you are leader or assistant."))
    end
    if key == "buffs" and not seen then
        if not ns.HasOwnBuffs() then ns.Say("Your class has no buffs to give to others.") return end
        if InCombatLockdown() then ns.Say("My buffs opens after the fight; the game does not allow it in combat.") end
    end
    ns.set[p.on] = not seen
    opened[key] = not seen and zone() or nil
    changed()
end

-- All but the quick bar itself, which holds the button.
function ns.ToggleAllPanels()
    local any = false
    for _, p in ipairs(ns.PANELS) do if p.key ~= "bar" and ns.set[p.on] then any = true end end
    for _, p in ipairs(ns.PANELS) do
        if p.key ~= "bar" then ns.set[p.on], opened[p.key] = not any, nil end
    end
    changed()
    ns.Say(any and "All bars are off." or "All bars are on, each where you set it to show.")
end

---------------------------------------------------------------- the panel

local WIDTH, ROW = 336, 24
local win
local rows = {}

function ns.RefreshBars()
    if not win or not win:IsShown() then return end
    for i, p in ipairs(ns.PANELS) do
        local row = rows[i]
        row.tick:SetShown(ns.set[p.on])
        local text = "?"
        for _, w in ipairs(ns.WHERE) do if w[1] == ns.set[p.where] then text = w[2] end end
        row.where:SetText(text)
        local on = ns.PanelOn(p.key)
        row.where:SetTextColor(on and 0.4 or 0.65, on and 0.85 or 0.65, on and 0.45 or 0.65)
    end
    if win.minimap then win.minimap.tick:SetShown(ns.set.minimap and true or false) end
end

local function create()
    win = CreateFrame("Frame", "CrusaderRaidToolsBars", UIParent)
    win:SetFrameStrata("DIALOG")
    win:SetSize(WIDTH, 86 + #ns.PANELS * ROW)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    ns.Fill(win, "BACKGROUND", 0.06, 0.07, 0.09, 1):SetAllPoints()
    local title = ns.Text(win, 12)
    title:SetPoint("TOPLEFT", 8, -7)
    title:SetTextColor(0.31, 0.76, 0.97)
    title:SetText("Bars, and where they show")
    ns.TextButton(win, "X", 20, function() win:Hide() end):SetPoint("TOPRIGHT", -4, -4)
    for i, p in ipairs(ns.PANELS) do
        local y = -30 - (i - 1) * ROW
        local b = CreateFrame("Button", nil, win)
        b:SetSize(140, 20)
        b:SetPoint("TOPLEFT", 8, y)
        local box = ns.Fill(b, "ARTWORK", 0.16, 0.18, 0.22, 1)
        box:SetSize(14, 14)
        box:SetPoint("LEFT")
        b.tick = ns.Fill(b, "OVERLAY", 0.31, 0.76, 0.97, 1)
        b.tick:SetSize(8, 8)
        b.tick:SetPoint("CENTER", box)
        local name = ns.Text(b, 12)
        name:SetPoint("LEFT", box, "RIGHT", 7, 0)
        name:SetText(p.label)
        b:SetScript("OnClick", function()
            ns.set[p.on], opened[p.key] = not ns.set[p.on], nil
            changed()
            if p.key == "bar" and not ns.set.barShown then ns.Say("Quick bar hidden. |cffffff00/crt bar|r shows it again.") end
        end)
        local function step(delta)
            local at = 1
            for n, w in ipairs(ns.WHERE) do if w[1] == ns.set[p.where] then at = n end end
            ns.set[p.where] = ns.WHERE[(at - 1 + delta) % #ns.WHERE + 1][1]
            opened[p.key] = nil
            changed()
        end
        ns.TextButton(win, "<", 20, function() step(-1) end):SetPoint("TOPLEFT", 156, y)
        ns.TextButton(win, ">", 20, function() step(1) end):SetPoint("TOPLEFT", 308, y)
        b.where = ns.Text(win, 12, "CENTER")
        b.where:SetPoint("TOPLEFT", 180, y - 3)
        b.where:SetWidth(124)
        rows[i] = b
    end
    local mmY = -30 - #ns.PANELS * ROW
    local mm = CreateFrame("Button", nil, win)
    mm:SetSize(160, 20)
    mm:SetPoint("TOPLEFT", 8, mmY)
    local mmBox = ns.Fill(mm, "ARTWORK", 0.16, 0.18, 0.22, 1)
    mmBox:SetSize(14, 14)
    mmBox:SetPoint("LEFT")
    mm.tick = ns.Fill(mm, "OVERLAY", 0.31, 0.76, 0.97, 1)
    mm.tick:SetSize(8, 8)
    mm.tick:SetPoint("CENTER", mmBox)
    local mmName = ns.Text(mm, 12)
    mmName:SetPoint("LEFT", mmBox, "RIGHT", 7, 0)
    mmName:SetText("Minimap button")
    mm:SetScript("OnClick", function()
        ns.set.minimap = not ns.set.minimap
        if ns.minimapButton then ns.minimapButton:SetShown(ns.set.minimap) end
        changed()
    end)
    win.minimap = mm
    ns.TextButton(win, "All on or off", 100, ns.ToggleAllPanels):SetPoint("BOTTOMLEFT", 8, 7)
    local hint = ns.Text(win, 10)
    hint:SetPoint("BOTTOMLEFT", 116, 11)
    hint:SetTextColor(0.6, 0.66, 0.72)
    hint:SetText("Green: shows where you are now.")
    win:Hide()
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsBars" end
end

-- anchor: the button it opens from; it opens upwards in the lower half of the screen.
function ns.ToggleBars(anchor)
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:ClearAllPoints()
    if anchor and anchor:IsVisible() then
        local bottom = anchor:GetBottom()
        if bottom and bottom < win:GetHeight() + 20 then
            win:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 6)
        else
            win:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
        end
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
    win:Show()
    ns.RefreshBars()
end
ns.Command("bars", function(arg) if arg == "all" then ns.ToggleAllPanels() else ns.ToggleBars() end end)

ns.Every(function()
    ns.RefreshBarShown()
    ns.RefreshBars()
end)
