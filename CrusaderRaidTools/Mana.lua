-- The mana window: healers by default, plus whoever you want to keep an eye on for Innervate and Mana Tide.
local _, ns = ...
ns.Feature("mana")

local HEADER = 17
local mana
local rows = {}

-- Who is watched without choosing each player. role: keys of the prep audit. class: for every role of that class.
ns.MANA_KINDS = {
    { key = "manaHealers", label = "Healers" },
    { key = "manaMages", label = "Mages", class = "MAGE" },
    { key = "manaShadow", label = "Shadow priests", role = { SHADOW = true } },
    { key = "manaBalance", label = "Balance druids", role = { BALANCE = true } },
    { key = "manaShamans", label = "Other shamans", role = { ELE = true, ENH = true } },
    { key = "manaPaladins", label = "Other paladins", role = { PROTP = true, RET = true } },
    { key = "manaHunters", label = "Hunters", class = "HUNTER" },
    { key = "manaWarlocks", label = "Warlocks", class = "WARLOCK" },
}

local kinds = {} -- [guid] = { t, key }: the role is worked out from gear, so not on every redraw
local function kindOf(m)
    local k = kinds[m.guid]
    if k and GetTime() - k.t < 10 then return k.key end
    local role, kind = ns.RoleOf(m)
    local key
    if kind == "heal" then key = "manaHealers" end
    for _, def in ipairs(ns.MANA_KINDS) do
        if def.class == m.class or def.role and def.role[role or ""] then key = def.key end
    end
    kinds[m.guid] = { t = GetTime(), key = key }
    return key
end

-- Your own choice for a player comes first: true, false, or nil for "as the groups above say".
function ns.ManaWatched(m)
    if ns.NO_MANA[m.class] then return false end
    local own = ns.db.manaWatch[m.name]
    if own ~= nil then return own end
    local key = kindOf(m)
    return key ~= nil and ns.set[key] or false
end

function ns.NextManaWatch(m)
    local own = ns.db.manaWatch[m.name]
    if own == nil then own = true elseif own then own = false else own = nil end
    ns.db.manaWatch[m.name] = own
    ns.RefreshMana()
end

---------------------------------------------------------------- what to show

local TEST = {
    { "Pfent", "PRIEST", 0.82 }, { "Totemia", "SHAMAN", 0.64 }, { "Leafy", "DRUID", 0.27, "innervate" }, { "Panko", "PALADIN", 0.46 },
    { "Frostine", "MAGE", 0.12, "drink" }, { "Gloom", "PRIEST", 0.55, nil, "dead" },
}

local names
local function status(unit)
    names = names or { [GetSpellInfo(29166) or "Innervate"] = "innervate", [GetSpellInfo(430) or "Drink"] = "drink" }
    for i = 1, 40 do
        local name, icon = UnitBuff(unit, i)
        if not name then return end
        if names[name] then return names[name], icon end
    end
end

function ns.CollectMana()
    local out, sum, n = {}, 0, 0
    local s = ns.set
    if ns.testMode then
        for _, t in ipairs(TEST) do
            out[#out + 1] = { m = { name = t[1], class = t[2], online = true, dead = t[5] == "dead", guid = "test" }, now = t[3] * 9000, max = 9000, part = t[3], state = t[4] }
        end
    else
        for _, m in ipairs(ns.roster) do
            if ns.ManaWatched(m) then
                local now, max = UnitPower(m.unit, 0) or 0, UnitPowerMax(m.unit, 0) or 0
                if max > 0 or not m.online then
                    local e = { m = m, now = now, max = max, part = max > 0 and now / max or 0 }
                    if m.online and not m.dead and s.manaStatus then e.state, e.icon = status(m.unit) end
                    out[#out + 1] = e
                end
            end
        end
    end
    for i = #out, 1, -1 do
        local e = out[i]
        if e.m.online and not e.m.dead then sum, n = sum + e.part, n + 1 end
        if s.manaHideOffline and not e.m.online or s.manaHideDead and e.m.dead then table.remove(out, i) end
    end
    local function rank(e) return not e.m.online and 3 or e.m.dead and 2 or 1 end
    table.sort(out, function(a, b)
        local x, y = rank(a), rank(b)
        if x ~= y then return x < y end
        if s.manaLowFirst and math.floor(a.part * 100) ~= math.floor(b.part * 100) then return a.part < b.part end
        return a.m.name < b.m.name
    end)
    return out, n > 0 and sum / n or nil
end

local function short(v) return v >= 1000 and string.format("%.1fk", v / 1000) or tostring(math.floor(v)) end
local function manaText(e)
    if not e.m.online then return "Offline", 0.55, 0.55, 0.55 end
    if e.m.dead then return "Dead", 0.95, 0.3, 0.3 end
    local style, percent = ns.set.manaText, math.floor(e.part * 100 + 0.5) .. "%"
    local text = style == "amount" and short(e.now) or style == "both" and short(e.now) .. "  " .. percent or percent
    if e.part <= ns.set.manaLow then return text, 1, 0.35, 0.35 end
    if e.part <= ns.set.manaLow + 0.25 then return text, 1, 0.82, 0.2 end
    return text, 0.6, 0.9, 1
end

---------------------------------------------------------------- rows

local function tooltip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.m.name)
    GameTooltip:AddLine(string.format("%d of %d mana", e.now, e.max), 1, 1, 1)
    if e.state then GameTooltip:AddLine(e.state == "drink" and "Drinking" or "Has Innervate", 0.4, 0.85, 0.45) end
    GameTooltip:AddLine("Shift-click: tell the group", 0.4, 0.75, 0.95)
    GameTooltip:AddLine("Shift-right-click: stop watching", 0.4, 0.75, 0.95)
    GameTooltip:Show()
end

local function click(row, button)
    local e = row.entry
    if not e or e.m.guid == "test" or not IsShiftKeyDown() then return end
    if button == "RightButton" then
        ns.db.manaWatch[e.m.name] = false
        ns.Say(e.m.name .. " is not watched any more. Options, Mana, Players brings them back.")
        ns.RefreshMana()
        ns.RefreshOptions()
    else
        ns.Chat({ "Mana of " .. e.m.name .. ": " .. (manaText(e)) })
    end
end

local function newRow()
    local row = CreateFrame("Button", nil, mana)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:RegisterForDrag("LeftButton")
    row:SetScript("OnDragStart", function() if not ns.set.manaLocked then mana:StartMoving() end end)
    row:SetScript("OnDragStop", function() mana.header:GetScript("OnDragStop")() end)
    row.bg = ns.Fill(row, "BACKGROUND", 0, 0, 0, 0.45)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT")
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 1, 0)
    row.bar:SetPoint("BOTTOMRIGHT")
    row.bg:SetAllPoints(row.bar)
    row.value = ns.Text(row.bar, 12, "RIGHT")
    row.value:SetPoint("RIGHT", -4, 0)
    row.name = ns.Text(row.bar, 12)
    row.name:SetPoint("LEFT", 3, 0)
    row.name:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", click)
    return row
end

local STATE_ICON = { innervate = 29166, drink = 430 }
local function drawRow(row, e)
    local s = ns.set
    row.entry = e
    row:SetSize(s.manaWidth, s.manaRowHeight)
    row:EnableMouse(not s.manaClickThrough)
    row.icon:SetSize(s.manaRowHeight, s.manaRowHeight)
    local showIcon = s.manaShowIcons or e.state ~= nil
    row.icon:SetShown(showIcon)
    row.bar:ClearAllPoints()
    if showIcon then
        row.bar:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 1, 0)
        row.icon:SetTexture(e.state and (e.icon or select(3, GetSpellInfo(STATE_ICON[e.state])))
            or "Interface\\Icons\\ClassIcon_" .. e.m.class:sub(1, 1) .. e.m.class:sub(2):lower())
        row.icon:SetDesaturated(e.m.dead or not e.m.online)
    else
        row.bar:SetPoint("TOPLEFT")
    end
    row.bar:SetPoint("BOTTOMRIGHT")
    row.bg:SetVertexColor(0, 0, 0, s.manaRowAlpha)
    row.bar:SetStatusBarTexture(ns.MediaPath(ns.TEXTURES, "statusbar", s.manaTexture))
    local text, r, g, b = manaText(e)
    local br, bg, bb = 0.15, 0.4, 0.85
    if s.manaBarColor == "class" then
        local c = RAID_CLASS_COLORS[e.m.class]
        if c then br, bg, bb = c.r, c.g, c.b end
    elseif s.manaBarColor == "level" then
        if e.part <= s.manaLow then br, bg, bb = 0.9, 0.25, 0.25
        elseif e.part <= s.manaLow + 0.25 then br, bg, bb = 0.9, 0.72, 0.15 end
    end
    row.bar:SetStatusBarColor(br, bg, bb, s.manaBarAlpha)
    row.bar:SetMinMaxValues(0, 1)
    row.bar:SetValue(s.manaDisplay ~= "text" and e.m.online and not e.m.dead and e.part or 0)
    local font = ns.MediaPath(ns.FONTS, "font", s.manaFont)
    for _, fs in ipairs({ row.name, row.value }) do fs:SetFont(font, s.manaFontSize, s.manaOutline and "OUTLINE" or "") end
    row.name:SetText(e.m.name)
    local color = s.manaClassNames and RAID_CLASS_COLORS[e.m.class] or { r = 1, g = 1, b = 1 }
    row.name:SetTextColor(color.r, color.g, color.b)
    row.value:SetText((s.manaDisplay ~= "bars" or not e.m.online or e.m.dead) and text or "")
    row.value:SetTextColor(r, g, b)
    row:SetAlpha(e.m.online and 1 or 0.6)
    row:Show()
end

---------------------------------------------------------------- window

function ns.RefreshMana()
    if not mana then return end
    if not ns.FeatureOn("mana") or not ns.testMode and not ns.PanelOn("mana") then mana:Hide() return end
    mana:Show()
    local s, list, average = ns.set, ns.CollectMana()
    ns.SetFrameScale(mana, s.manaScale, "mana", s.manaGrowUp)
    mana.bg:SetVertexColor(0.04, 0.05, 0.07, s.manaBgAlpha)
    mana.header:SetShown(s.manaShowTitle)
    mana.info:SetText("Mana" .. (ns.testMode and "  TEST" or average and string.format("  |cffffffff%d%%|r", average * 100 + 0.5) or #list == 0 and "  nobody watched" or ""))
    local top, step = s.manaShowTitle and HEADER or 0, s.manaRowHeight + s.manaSpacing
    local cols, tallest = 0, 0
    for i, e in ipairs(list) do
        local col, at = math.floor((i - 1) / s.manaMaxRows), (i - 1) % s.manaMaxRows
        local row = rows[i] or newRow()
        rows[i] = row
        drawRow(row, e)
        row:ClearAllPoints()
        local x, y = 2 + col * (s.manaWidth + 6), top + 2 + at * step
        if s.manaGrowUp then row:SetPoint("BOTTOMLEFT", x, y) else row:SetPoint("TOPLEFT", x, -y) end
        cols, tallest = col, math.max(tallest, (at + 1) * step)
    end
    for i = #list + 1, #rows do rows[i].entry = nil rows[i]:Hide() end
    mana:SetSize(4 + (cols + 1) * s.manaWidth + cols * 6, math.max(HEADER, top + 4 + tallest))
    local edge = s.manaGrowUp and "BOTTOM" or "TOP"
    mana.header:ClearAllPoints()
    mana.header:SetPoint(edge .. "LEFT")
    mana.header:SetPoint(edge .. "RIGHT")
    local pos = ns.db.pos.mana
    if IsLoggedIn() and (not pos or pos[1] ~= edge .. "LEFT") then ns.PinCorner(mana, "mana", s.manaGrowUp) end
end

function ns.CreateMana()
    mana = CreateFrame("Frame", "CrusaderRaidToolsMana", UIParent)
    mana.bg = ns.Fill(mana, "BACKGROUND", 0.04, 0.05, 0.07, 0.35)
    mana.bg:SetAllPoints()
    local h = CreateFrame("Frame", nil, mana)
    h:SetHeight(HEADER)
    mana.header = h
    ns.Fill(h, "BACKGROUND", 0.06, 0.07, 0.09, 1):SetAllPoints()
    mana.info = ns.Text(h, 11)
    mana.info:SetPoint("LEFT", 6, 0)
    mana.info:SetPoint("RIGHT", -4, 0)
    mana.info:SetTextColor(0.7, 0.76, 0.82)
    ns.OptionsHeader(h, "Mana", "mana")
    ns.MakeMovable(mana, h, "mana", function() return ns.set.manaLocked end, function() return ns.set.manaGrowUp end)
    mana:SetScale(ns.set.manaScale)
    ns.RestorePosition(mana, "mana", "CENTER", 320, 180)
    ns.ListGrip(mana, { setting = "manaScale", low = 0.5, high = 2, step = 0.05, refresh = function() ns.RefreshMana() end,
        locked = function() return ns.set.manaLocked end, up = function() return ns.set.manaGrowUp end })
end

local function post()
    local out = {}
    for _, e in ipairs((ns.CollectMana())) do
        if e.m.guid ~= "test" then out[#out + 1] = e.m.name .. " " .. (manaText(e)) end
    end
    if #out == 0 then ns.Say("Nobody is watched for mana.") return end
    ns.Chat(ns.ChatLines("Mana", out))
end
ns.Command("mana", function(arg)
    if arg == "post" then post() elseif arg == "edit" then ns.OpenOptions("mana") else ns.TogglePanel("mana") end
end)
