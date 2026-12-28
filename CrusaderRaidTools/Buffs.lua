-- Small click-to-cast list of players who miss a buff you can give.
-- Casting needs secure buttons, which the game locks in combat, so the list hides during fights.
local _, ns = ...

local NEXT_ROW = 26

local list, nextButton
local rows = {}

-- A spell name only resolves when it is in your own spellbook.
local function mine(id)
    local name = GetSpellInfo(id)
    return name and GetSpellInfo(name) and name or nil
end

---------------------------------------------------------------- which buffs I want to see

-- Buffs of my class: the usual ones first, then the optional ones.
local function classBuffs()
    local _, class = UnitClass("player")
    local out = {}
    for _, group in ipairs({ ns.RAID_BUFFS, ns.EXTRA_BUFFS }) do
        for _, buff in ipairs(group) do
            if buff.provider == class then out[#out + 1] = { buff = buff, extra = group == ns.EXTRA_BUFFS } end
        end
    end
    return out
end
ns.ClassBuffs = classBuffs
function ns.HasOwnBuffs() return #classBuffs() > 0 end

local function canCast(buff)
    if buff.key ~= "bless" then return mine(buff.ids[1]) ~= nil end
    for _, ids in ipairs(ns.BLESSINGS) do if mine(ids[1]) then return true end end
    return false
end

local function wanted(c)
    local own = ns.db.buffOn[c.buff.key]
    if own == nil then return not c.extra end
    return own
end

ns.BuffWanted = wanted
function ns.WantBuff(c, on)
    ns.db.buffOn[c.buff.key] = on
    if on and c.buff.against then ns.db.buffOn[c.buff.against] = false end
end

---------------------------------------------------------------- which blessing

-- Your choice for the class first, then sensible ones; never one the player already has.
local function pickBlessing(r)
    local order = { ns.db.blessFor[r.m.class] or 0 }
    for _, slot in ipairs(ns.BLESSING_ORDER[r.m.class] or ns.BLESSING_ORDER.DEFAULT) do order[#order + 1] = slot end
    for _, slot in ipairs(order) do
        local ids = ns.BLESSINGS[slot]
        if ids and not r.blessings[slot] and mine(ids[1]) then return slot end
    end
end

local function changeBlessing(class, delta)
    local P = ns.pally
    if P.For({ class = class, name = "" }) ~= nil then -- assigned, so change the assignment everybody sees
        local me, c = ns.ShortName(UnitName("player")), P.CLASS_ID[class]
        P.Set(me, c, P.Next(me, P.Get(me, c), delta))
        return
    end
    local slot = ns.db.blessFor[class] or (ns.BLESSING_ORDER[class] or ns.BLESSING_ORDER.DEFAULT)[1]
    for _ = 1, #ns.BLESSINGS do
        slot = (slot - 1 + delta) % #ns.BLESSINGS + 1
        if mine(ns.BLESSINGS[slot][1]) then break end
    end
    ns.db.blessFor[class] = slot
end

---------------------------------------------------------------- who needs what

-- { m, single, group, icon, left, near } for every buff of ours that is missing or about to run out.
function ns.MyMissingBuffs()
    local out, soon = {}, ns.set.buffSoon * 60
    local function add(r, ids, left, key)
        local single, group = mine(ids[1]), ids[2] and mine(ids[2])
        if not single then return end
        local near = IsSpellInRange(single, r.m.unit) == 1
        if ns.set.buffHideFar and not near then return end
        out[#out + 1] = { m = r.m, single = single, group = group or single, left = left, key = key,
            icon = select(3, GetSpellInfo(ids[1])), near = near }
    end
    local buffs = {}
    for _, c in ipairs(classBuffs()) do if wanted(c) then buffs[#buffs + 1] = c.buff end end
    if #buffs == 0 then return out end
    for _, r in ipairs(ns.CheckReadiness()) do
        if not r.skip then
            for _, buff in ipairs(buffs) do
                local state = r[buff.key]
                if state and (not buff.tanks or ns.IsTank(r.m)) then
                    if buff.key ~= "bless" then
                        local left = r.left[buff.key]
                        if state == "missing" or left and left < soon then add(r, buff.ids, state ~= "missing" and left or nil, buff.key) end
                    elseif ns.pally.For(r.m) ~= nil then -- assigned here or in PallyPower
                        local slot, only = ns.pally.For(r.m)
                        local ids = slot and ns.BLESSINGS[slot]
                        if ids and only then ids = { ids[1] } end -- the group version would change the whole class
                        if ids and r.myBless == slot then
                            if r.myBlessLeft and r.myBlessLeft < soon then add(r, ids, r.myBlessLeft) end
                        elseif ids and not r.blessings[slot] then
                            add(r, ids)
                        end
                    elseif r.myBless then
                        if r.myBlessLeft and r.myBlessLeft < soon then add(r, ns.BLESSINGS[r.myBless], r.myBlessLeft) end
                    elseif r.blessCount < r.blessMax then
                        local slot = pickBlessing(r)
                        if slot then add(r, ns.BLESSINGS[slot]) end
                    end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------- list

local function setCast(b, e)
    b.entry = e
    b:SetAttribute("unit", e and e.m.unit or nil)
    b:SetAttribute("type1", e and "spell" or nil)
    b:SetAttribute("spell1", e and e.single or nil)
    b:SetAttribute("type2", e and "spell" or nil)
    b:SetAttribute("spell2", e and e.group or nil)
end

-- Suggests who in the group has the best talent-improved version of a buff (from inspected/shared talents).
local BUFF_TREE = {
    fort = { class = "PRIEST", tree = 1, name = "Discipline" },
    spirit = { class = "PRIEST", tree = 1, name = "Discipline" },
    motw = { class = "DRUID", tree = 3, name = "Restoration" },
}
local function bestBuffer(buffKey)
    local spec = BUFF_TREE[buffKey]
    if not spec then return end
    local best, bestPts = nil, -1
    for _, m in ipairs(ns.roster) do
        if m.class == spec.class then
            local g = ns.db.gear[m.guid]
            local pts = g and g.points and g.points[spec.tree] or 0
            if pts > bestPts then best, bestPts = m.name, pts end
        end
    end
    if best then
        return best .. (bestPts > 0 and (" (" .. bestPts .. " " .. spec.name .. ")") or "")
    end
end

local function tooltip(b)
    local e = b.entry
    if not e then return end
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.m.name)
    GameTooltip:AddLine("Click: " .. e.single, 1, 1, 1)
    if e.group ~= e.single then GameTooltip:AddLine("Right-click: " .. e.group, 1, 1, 1) end
    local _, class = UnitClass("player")
    if class == "PALADIN" then GameTooltip:AddLine("Mouse wheel: other blessing for this class", 0.4, 0.75, 0.95) end
    local suggested = e.key and bestBuffer(e.key)
    if suggested then GameTooltip:AddLine("Suggested buffer: " .. suggested, 0.4, 0.85, 0.45) end
    if not e.near then GameTooltip:AddLine("Out of range", 1, 0.4, 0.4) end
    GameTooltip:Show()
end

local function secureButton(name, height)
    local b = CreateFrame("Button", name, list, "SecureActionButtonTemplate")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetHeight(height)
    b.bg = ns.Fill(b, "BACKGROUND", 0.09, 0.11, 0.15, 0.85)
    b.bg:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("LEFT")
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.note = ns.Text(b, 10, "RIGHT")
    b.note:SetPoint("RIGHT", -4, 0)
    b.name = ns.Text(b, 12)
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 5, 0)
    b.name:SetPoint("RIGHT", b.note, "LEFT", -4, 0)
    b:SetScript("OnEnter", tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(self, delta)
        local _, class = UnitClass("player")
        if class ~= "PALADIN" or not self.entry or InCombatLockdown() then return end
        changeBlessing(self.entry.m.class, -delta)
        ns.RefreshBuffs()
        tooltip(self)
    end)
    return b
end

-- One icon per buff of my class; a click turns it on or off for this list.
-- They float above the title while the mouse is there, so the rows below never move.
local TOP = 20
local icons = {}
local strip, titleBar
local function hideStrip(self, elapsed)
    self.away = (titleBar:IsMouseOver() or self:IsMouseOver()) and 0 or (self.away or 0) + elapsed
    if self.away > 0.3 then self:Hide() end
end
local function showStrip()
    if not strip.count or strip.count == 0 then return end
    strip:ClearAllPoints()
    local scale = strip:GetEffectiveScale()
    if ((list:GetTop() or 0) + strip:GetHeight()) * scale > UIParent:GetTop() * UIParent:GetEffectiveScale() then
        strip:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT") -- no room above
    else
        strip:SetPoint("BOTTOMLEFT", titleBar, "TOPLEFT")
    end
    strip.away = 0
    strip:Show()
end
local function drawIcons()
    local n = 0
    for i, c in ipairs(classBuffs()) do
        local b = icons[i]
        if not b then
            b = CreateFrame("Button", nil, strip)
            icons[i] = b
            b:SetSize(20, 20)
            b.edge = ns.Fill(b, "BACKGROUND", 0.31, 0.76, 0.97, 1)
            b.edge:SetAllPoints()
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetPoint("TOPLEFT", 1, -1)
            b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
            b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            b:SetScript("OnEnter", function()
                local c = b.choice
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                GameTooltip:AddLine(c.buff.label .. (wanted(c) and ": shown" or ": not shown"))
                if c.extra then GameTooltip:AddLine("Optional" .. (c.buff.tanks and ", only for tanks" or ""), 0.8, 0.8, 0.8) end
                GameTooltip:AddLine("Click: turn on or off", 0.4, 0.75, 0.95)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            b:SetScript("OnClick", function()
                local c = b.choice
                ns.WantBuff(c, not wanted(c))
                ns.KeepBuffsOpen()
                ns.RefreshOptions()
                b:GetScript("OnEnter")(b)
            end)
        end
        b.choice = c
        local usable = canCast(c.buff)
        b:SetShown(usable)
        if usable then
            local on = wanted(c)
            b:SetPoint("TOPLEFT", 2 + n * 23, -2)
            b.icon:SetTexture(select(3, GetSpellInfo(c.buff.ids[1])))
            b.icon:SetDesaturated(not on)
            b.edge:SetShown(on)
            b:SetAlpha(on and 1 or 0.5)
            n = n + 1
        end
    end
    for i = #classBuffs() + 1, #icons do icons[i]:Hide() end
    strip.count = n
    strip:SetSize(math.max(1, n) * 23 + 1, 24)
end

local function create()
    list = CreateFrame("Frame", "CrusaderRaidToolsBuffs", UIParent)
    list.bg = ns.Fill(list, "BACKGROUND", 0.04, 0.05, 0.07, 0.6)
    list.bg:SetAllPoints()
    local bar = CreateFrame("Frame", nil, list)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(18)
    list.title = ns.Text(bar, 11)
    list.title:SetPoint("LEFT", 6, 0)
    local close = ns.TextButton(bar, "X", 16, function()
        ns.TogglePanel("buffs")
        ns.Say("Buff list off. |cffffff00/crt buffs|r turns it on again.")
    end)
    close:SetHeight(14)
    close:SetPoint("RIGHT", -2, 0)
    titleBar = bar
    strip = CreateFrame("Frame", "CrusaderRaidToolsBuffIcons", list)
    strip:SetFrameStrata("HIGH")
    strip:EnableMouse(true)
    ns.Fill(strip, "BACKGROUND", 0.06, 0.07, 0.09, 1):SetAllPoints()
    strip:SetScript("OnUpdate", hideStrip)
    strip:Hide()
    bar:SetScript("OnEnter", showStrip)
    ns.MakeMovable(list, bar, "buffs", function() return ns.set.buffLocked end)
    ns.RestorePosition(list, "buffs", "TOPLEFT", 200, -180)
    nextButton = secureButton("CrusaderRaidToolsBuffNext", NEXT_ROW)
    nextButton:SetPoint("TOPLEFT", 2, -TOP)
    nextButton.bg:SetVertexColor(0.14, 0.3, 0.42, 0.95)
    list:Hide()
end

local function draw(b, e, label)
    setCast(b, e)
    local c = RAID_CLASS_COLORS[e.m.class] or { r = 1, g = 1, b = 1 }
    b.icon:SetTexture(e.icon)
    b.name:SetText(label .. e.m.name)
    if ns.set.buffClassNames then b.name:SetTextColor(c.r, c.g, c.b) else b.name:SetTextColor(1, 1, 1) end
    b.note:SetText(not e.near and "|cffff6666range|r" or e.left and string.format("|cffffd133%s|r", ns.FormatTime(e.left)) or "")
    b:SetAlpha(e.near and 1 or 0.45)
    b:Show()
end

local function style(b, height)
    local s = ns.set
    b:SetSize(s.buffWidth, height)
    b.icon:SetSize(height, height)
    local font, flags = ns.MediaPath(ns.FONTS, "font", s.buffFont), s.buffOutline and "OUTLINE" or ""
    b.name:SetFont(font, s.buffFontSize, flags)
    b.note:SetFont(font, math.max(8, s.buffFontSize - 2), flags)
end

local keepUntil = 0
function ns.KeepBuffsOpen()
    keepUntil = GetTime() + 20
    ns.RefreshBuffs()
end

function ns.RefreshBuffs()
    if InCombatLockdown() then return end
    if not ns.PanelOn("buffs") or not ns.HasOwnBuffs() then
        if list then list:Hide() end
        return
    end
    local need = ns.MyMissingBuffs()
    -- With nothing to do it hides, unless you opened it with a button or are changing the icons.
    if #need == 0 and not ns.PanelOpened("buffs") and GetTime() > keepUntil then
        if list then list:Hide() end
        return
    end
    if not list then create() end
    drawIcons()
    local s = ns.set
    list:SetScale(s.buffScale)
    list:SetWidth(s.buffWidth + 4)
    list.bg:SetVertexColor(0.04, 0.05, 0.07, s.buffBgAlpha)
    style(nextButton, NEXT_ROW)
    local first
    for _, e in ipairs(need) do
        if e.near then first = e break end
    end
    if first then
        draw(nextButton, first, "Next: ")
    else
        setCast(nextButton, nil)
        nextButton.name:SetText(#need == 0 and "Nobody needs a buff" or "Nobody in range")
        nextButton.name:SetTextColor(0.6, 0.6, 0.6)
        nextButton.note:SetText("")
        nextButton.icon:SetTexture(nil)
        nextButton:SetAlpha(1)
    end
    local shown = math.min(#need, s.buffMaxRows)
    for i = 1, shown do
        if not rows[i] then
            rows[i] = secureButton(nil, s.buffRowHeight)
        end
        style(rows[i], s.buffRowHeight)
        rows[i].bg:SetVertexColor(0.09, 0.11, 0.15, s.buffRowAlpha)
        rows[i]:SetPoint("TOPLEFT", 2, -TOP - 28 - (i - 1) * (s.buffRowHeight + s.buffSpacing))
        draw(rows[i], need[i], "")
    end
    for i = shown + 1, #rows do setCast(rows[i], nil) rows[i]:Hide() end
    list.title:SetText("|cff4fc3f7My buffs|r  " .. #need .. " missing")
    list:SetHeight(TOP + 30 + shown * (s.buffRowHeight + s.buffSpacing))
    list:Show()
    -- Positions saved by older versions let the header move. This needs the height set above.
    local pos = ns.db.pos.buffs
    if pos and not pos[1]:find("^TOP") then ns.PinCorner(list, "buffs") end
end

-- This event still runs before the game locks secure frames.
ns.On("PLAYER_REGEN_DISABLED", function() if list and not InCombatLockdown() then list:Hide() end end)
ns.On("PLAYER_REGEN_ENABLED", ns.RefreshBuffs)
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit)
    if unit == "player" and list and list:IsShown() then C_Timer.After(0.3, ns.RefreshBuffs) end
end)
ns.Every(ns.RefreshBuffs)
