-- The loot window, the window to distribute an item next to it, the roll window for raiders and the one to change an owner.
local _, ns = ...

local CONFIRM = 4 -- seconds to press a button a second time

local function colourName(name, class)
    local c = RAID_CLASS_COLORS[class or ""]
    return c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name) or name
end

local function panel(name, title, width, height)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetFrameStrata("HIGH")
    f:SetSize(width, height)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f.bg = ns.Fill(f, "BACKGROUND", 0.06, 0.07, 0.09, 0.97)
    f.bg:SetAllPoints()
    f.head = CreateFrame("Frame", nil, f)
    f.head:SetPoint("TOPLEFT")
    f.head:SetPoint("TOPRIGHT")
    f.head:SetHeight(24)
    ns.Fill(f.head, "BACKGROUND", 0.11, 0.13, 0.17, 1):SetAllPoints()
    local accent = ns.Fill(f.head, "ARTWORK", 0.31, 0.76, 0.97, 1)
    accent:SetPoint("BOTTOMLEFT")
    accent:SetPoint("BOTTOMRIGHT")
    accent:SetHeight(1)
    f.title = ns.Text(f.head, 12)
    f.title:SetPoint("LEFT", 8, 0)
    f.title:SetText(title)
    f.x = ns.TextButton(f.head, "X", 20, function() f:Hide() end)
    f.x:SetPoint("RIGHT", -2, 0)
    f:Hide()
    return f
end

ns.LootPanel = panel

local function itemTooltip(owner, link)
    if not link then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(link:match("|H(item:[^|]+)|h") or link)
    GameTooltip:Show()
end

---------------------------------------------------------------- comparison texts

-- Kept in the session, because the first look at a role is slow.
local function compared(s, m, off)
    if not m then return end
    local key = m.guid .. (off and "off" or "")
    local known = ns.db.gear[m.guid]
    local c = s.compared[key]
    if not c or c.gear ~= known then
        c = { gear = known, r = ns.LootCompare(m, s.id, off) }
        s.compared[key] = c
    end
    return c.r
end

-- Gain, and what is worn now.
local function gainText(r)
    if not r then return "|cff808080?|r" end
    if r.cannot then return "|cfff26659cannot use|r" end
    local role = r.off and r.role.label .. " " or ""
    if r.share then return string.format("|cffd9c766%s%d%% of best|r", role, r.share * 100 + 0.5) end
    if r.gain < 0.0005 then return "|cff808080" .. role .. "no gain|r" end
    return string.format("|cff66d973%s+%.1f%%|r", role, r.gain * 100)
end
local function wornText(r)
    if not r or r.cannot then return "" end
    if r.share then return "|cff808080off-spec gear not seen|r" end
    if not r.id then return "" end
    return r.old and ns.ItemName(tonumber(r.old:match("^%d+"))) or "|cff808080empty or not seen|r"
end

local function wornItemRef(old)
    if not old or old == "" then return nil end
    if type(old) == "string" and old:find("|Hitem:") then
        return old:match("|H(item:[^|]+)|h") or old
    end
    local id = tonumber(tostring(old):match("^(%d+)") or tostring(old):match("item:(%d+)"))
    if not id then return nil end
    local _, link = GetItemInfo(id)
    return link or ("item:" .. id)
end

---------------------------------------------------------------- straight to the banker or disenchanter

local QUICK = { BANK = "lootBank", DE = "lootDE" }
local quick -- { key, till } of the button pressed once

-- The assigned player, if in the group.
local function assigned(kind) return ns.set[QUICK[kind]] ~= "" and ns.FindMember(ns.set[QUICK[kind]]) or nil end
local function quickSure(key) return quick ~= nil and quick.key == key and GetTime() <= quick.till end

-- Choosing who that is, from the group. Opens from a button nobody is set for, or with a right-click on it.
local chooser
local function drawChooser()
    local kind = chooser.kind
    local now = ns.set[QUICK[kind]]
    chooser.title:SetText(kind == "BANK" and "Who is the banker?" or "Who disenchants?")
    chooser.now:SetText(now == "" and "Nobody chosen yet." or "Now: " .. now .. (assigned(kind) and "" or ", not in the group"))
    local list = {}
    for i, m in ipairs(ns.roster) do list[i] = m end
    table.sort(list, function(a, b) return a.name < b.name end)
    for i, b in ipairs(chooser.names) do
        local m = list[i]
        b:SetShown(m ~= nil)
        b.who = m and m.name
        if m then b.text:SetText(colourName(m.name, m.class)) end
    end
    chooser:SetHeight(76 + math.ceil(math.min(#list, 40) / 3) * 20)
end
local function setAssigned(name)
    ns.set[QUICK[chooser.kind]] = name
    quick = nil
    chooser:Hide()
    ns.RefreshOptions()
    ns.RefreshRolls()
end
local function chooseAssigned(kind, anchor)
    if not chooser then
        chooser = panel("CrusaderRaidToolsAssigned", "", 380, 100)
        chooser:SetFrameStrata("DIALOG")
        chooser.now = ns.Text(chooser, 11)
        chooser.now:SetPoint("TOPLEFT", 8, -30)
        chooser.names = {}
        for i = 1, 40 do
            local b = ns.TextButton(chooser, "", 119, function(self) setAssigned(self.who) end)
            b:SetHeight(18)
            b:SetPoint("TOPLEFT", 8 + (i - 1) % 3 * 122, -48 - math.floor((i - 1) / 3) * 20)
            chooser.names[i] = b
        end
        ns.TextButton(chooser, "Nobody", 80, function() setAssigned("") end):SetPoint("BOTTOMRIGHT", -8, 5)
        if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsAssigned" end
    end
    GameTooltip:Hide()
    ns.UpdateRoster()
    chooser.kind = kind
    chooser:ClearAllPoints()
    chooser:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    chooser:Show()
    drawChooser()
end

-- key: which button. open: gets the item ready, for the loot window.
local function quickAward(kind, key, open)
    local m = assigned(kind)
    if not m then return end
    if ns.set.lootConfirm ~= "all" or quickSure(key) then
        quick = nil
        if not open or open() then ns.Award(m.name, kind) end
    else
        quick = { key = key, till = GetTime() + CONFIRM }
        C_Timer.After(CONFIRM + 0.1, ns.RefreshRolls)
    end
    ns.RefreshRolls()
end
local function quickTooltip(b, kind)
    local m = assigned(kind)
    GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
    if not m then
        local name = ns.set[QUICK[kind]]
        GameTooltip:AddLine(kind == "BANK" and "Give to the banker" or "Give to the disenchanter")
        GameTooltip:AddLine((name == "" and "Nobody is chosen yet." or name .. " is not in the group.") .. " Click to choose.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddLine((kind == "BANK" and "To the bank: " or "To be disenchanted: ") .. m.name)
    GameTooltip:AddLine((ns.set.lootConfirm == "all" and "Press twice. " or "Press once to give. ") .. "Does not count as a win.", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: choose somebody else.", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end
local function quickClick(b, click, key, open)
    if click == "RightButton" or not assigned(b.kind) then chooseAssigned(b.kind, b) else quickAward(b.kind, key, open) end
end
local function quickLabel(b, key, label)
    if not b or not b.text then return end
    local text = label or b.kind or ""
    b.text:SetText(quickSure(key) and "|cffffb34dSure?|r" or assigned(b.kind) and text or "|cff808080" .. text .. "|r")
end

---------------------------------------------------------------- the loot window

local LMAX = 16
local loot
local lootRows = {}
local announced = {} -- [corpse] = true
local dist
local preview -- made-up items for the options: { name, quality, note, icon }
local PREVIEW = {
    { "Bladefist's Breadth", 4, "|cffffb34dReserved:|r Mage, Rogue", "INV_Jewelry_Necklace_01" }, { "Netherweave Cloth", 1, "", "INV_Misc_Note_01" },
    { "Dragonspine Trophy", 4, "|cff808080click to distribute|r", "INV_Misc_Bone_01" }, { "Super Mana Potion", 1, "", "INV_Potion_76" }, { "12 Gold 5 Silver", 0, "", "INV_Misc_Coin_01" },
}

local function lootInfo(slot)
    local texture, name, quantity, a, b = GetLootSlotInfo(slot)
    return texture, name, quantity or 1, type(b) == "number" and b or type(a) == "number" and a or 1 -- newer clients have the currency first
end

ns.LootInfo = lootInfo

-- Items the master looter hands out, not the ones that go straight to a bag.
local function handedOut(slot)
    local _, _, _, quality = lootInfo(slot)
    local link = GetLootSlotLink(slot)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not link or not ns.IsMasterLooter() then return false end
    -- Reserved items are always kept for a roll, whatever their quality.
    return quality >= GetLootThreshold() or ns.HardReserve(id) ~= nil or #ns.ReserversHere(id) > 0
end

local function copies(id)
    local n = 0
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        if link and tonumber(link:match("item:(%d+)")) == id then n = n + 1 end
    end
    return n
end

local function reserveNote(id)
    if ns.HardReserve(id) then return "|cfff26659Hard reserved|r" end
    local names = {}
    for _, r in ipairs(ns.ReserversHere(id)) do names[#names + 1] = r.name end
    if #names == 0 then return end
    return "|cffffb34dReserved:|r " .. (#names > 2 and #names .. " players" or table.concat(names, ", "))
end

local function announceLoot()
    local items = {}
    for slot = 1, GetNumLootItems() do
        if handedOut(slot) then
            local link = GetLootSlotLink(slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            local names = {}
            if id then
                for _, r in ipairs(ns.ReserversHere(id)) do names[#names + 1] = r.name end
            end
            items[#items + 1] = link .. (#names > 0 and " (reserved: " .. table.concat(names, ", ") .. ")" or "")
        end
    end
    if #items > 0 then ns.Chat(items) end
    return #items
end

local function paintRow(row, hover)
    if hover then row.bg:SetVertexColor(0.24, 0.42, 0.55, 1) return end
    row.bg:SetVertexColor(row.on and 0.16 or 0.1, row.on and 0.3 or 0.12, row.on and 0.4 or 0.15, row.on and 1 or ns.set.lootRowAlpha)
end

-- Size, font and background from the options.
local function styleLoot()
    local s = ns.set
    local h, font, flags = s.lootRowHeight, ns.MediaPath(ns.FONTS, "font", s.lootFont), s.lootOutline and "OUTLINE" or ""
    local notes = s.lootNotes and h >= 28 -- lower rows only have room for the name
    loot:SetScale(s.lootScale)
    loot:SetWidth(s.lootWidth)
    loot.bg:SetVertexColor(0.06, 0.07, 0.09, s.lootBgAlpha)
    for i, row in ipairs(lootRows) do
        row:SetSize(s.lootWidth - 8, h)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 4, -28 - (i - 1) * (h + s.lootSpacing))
        row.bar:SetSize(2, h)
        row.bar:SetShown(s.lootQualityBar)
        row.icon:SetSize(h - 4, h - 4)
        row.name:SetFont(font, s.lootFontSize, flags)
        row.note:SetFont(font, math.max(8, s.lootFontSize - 2), flags)
        row.count:SetFont(font, math.max(8, s.lootFontSize - 1), "OUTLINE")
        row.name:ClearAllPoints()
        if notes then row.name:SetPoint("TOPLEFT", h + 6, -4) else row.name:SetPoint("LEFT", h + 6, 0) end
        row.note:ClearAllPoints()
        row.note:SetPoint("BOTTOMLEFT", h + 6, 4)
        row.note:SetShown(notes)
    end
    return h, notes
end

local function drawPreview(h)
    for i, row in ipairs(lootRows) do
        local item = PREVIEW[i]
        row:SetShown(item ~= nil)
        if item then
            local c = ITEM_QUALITY_COLORS[item[2]] or { r = 1, g = 1, b = 1 }
            row.slot, row.link, row.on = nil, nil, false
            row.icon:SetTexture("Interface\\Icons\\" .. item[4])
            row.count:SetText(i == 2 and 4 or "")
            row.name:SetText(item[1])
            row.name:SetTextColor(c.r, c.g, c.b)
            row.name:SetWidth(ns.set.lootWidth - h - 20)
            row.note:SetText(item[3])
            row.note:SetWidth(ns.set.lootWidth - h - 20)
            row.bar:SetVertexColor(c.r, c.g, c.b, 1)
            for _, b in ipairs(row.quick) do b:Hide() end
            paintRow(row)
        end
    end
    loot.post:Hide()
    loot.bags:Hide()
    loot.page:Hide()
    loot:SetHeight(30 + #PREVIEW * (h + ns.set.lootSpacing))
end

local function drawLoot()
    if not loot or not loot:IsShown() then return end
    local h, notes = styleLoot()
    if preview then drawPreview(h) return end
    local s, shown, manual = ns.Session(), 0, false
    for slot = 1, GetNumLootItems() do
        local texture, name, quantity, quality = lootInfo(slot)
        if texture and name and shown < LMAX then
            shown = shown + 1
            local row = lootRows[shown]
            local link = GetLootSlotLink(slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            local c = ITEM_QUALITY_COLORS[quality] or { r = 1, g = 1, b = 1 }
            row.slot, row.link = slot, link
            row.icon:SetTexture(texture)
            row.count:SetText(link and quantity > 1 and quantity or "")
            row.name:SetText(link and name or name:gsub("\n", " ") .. "")
            row.name:SetTextColor(c.r, c.g, c.b)
            local hand = handedOut(slot)
            manual = manual or hand
            local fail = id and ns.FailedAward and ns.FailedAward(id)
            row.note:SetText(fail and ("|cfff26659Retry: give to " .. fail.who .. "|r") or id and reserveNote(id) or hand and "|cff808080click to distribute|r" or "")
            row.bar:SetVertexColor(c.r, c.g, c.b, 1)
            local right = 0
            for _, b in ipairs(row.quick) do
                local on = hand and not ns.Rolling() and not ns.PendingAward()
                b:SetShown(on and true or false)
                if on then
                    b:SetPoint("BOTTOMRIGHT", -3 - right, 3)
                    quickLabel(b, b.kind .. slot, b.label)
                    right = right + 38
                end
            end
            row.note:SetWidth(math.max(20, ns.set.lootWidth - h - 20 - right))
            row.name:SetWidth(math.max(20, ns.set.lootWidth - h - 20 - (notes and 0 or right)))
            row.on = s and s.mine and id == s.id
            paintRow(row)
            row:Show()
        end
    end
    for i = shown + 1, LMAX do lootRows[i]:Hide() end
    local foot = manual or ns.IsMasterLooter()
    local third = math.floor((ns.set.lootWidth - 16) / 3)
    for i, b in ipairs({ loot.post, loot.bags, loot.page }) do
        b:SetWidth(third)
        b:SetPoint("BOTTOMLEFT", 4 + (i - 1) * (third + 4), 4)
        b:SetShown(foot and true or false)
    end
    loot:SetHeight(28 + math.max(1, shown) * (h + ns.set.lootSpacing) + (foot and 26 or 2))
end

local function lootClick(row)
    if preview then return end
    if not row.link then LootSlot(row.slot) return end
    if IsModifiedClick() and HandleModifiedItemClick(row.link) then return end
    if not handedOut(row.slot) then LootSlot(row.slot) return end
    if ns.OpenItem(row.link, copies(tonumber(row.link:match("item:(%d+)")))) then ns.ShowDistribute() end
    drawLoot()
end

local function createLoot()
    loot = panel("CrusaderRaidToolsLootFrame", "Loot", ns.set.lootWidth, 100)
    ns.MakeMovable(loot, loot.head, "CrusaderRaidToolsLootFrame")
    ns.RestorePosition(loot, "CrusaderRaidToolsLootFrame", "TOPLEFT", 60, -160)
    for i = 1, LMAX do
        local row = CreateFrame("Button", nil, loot)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
        row.bg:SetAllPoints()
        row.bar = ns.Fill(row, "ARTWORK", 1, 1, 1, 1)
        row.bar:SetPoint("LEFT")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.count = ns.Text(row, 11, "RIGHT")
        row.count:SetPoint("BOTTOMRIGHT", row.icon, -1, 1)
        row.name = ns.Text(row, 12)
        row.note = ns.Text(row, 10)
        row.quick = {}
        for n, def in ipairs({ { "DE", "DE" }, { "BANK", "Bank" } }) do
            local b
            b = ns.TextButton(row, def[2], 36, function(_, click)
                local link = row.link
                quickClick(b, click, b.kind .. row.slot, function() return link and ns.OpenItem(link, copies(tonumber(link:match("item:(%d+)")))) end)
            end)
            b.kind, b.label = def[1], def[2]
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            b:SetHeight(15)
            b:HookScript("OnEnter", function() quickTooltip(b, b.kind) end)
            b:HookScript("OnLeave", function() GameTooltip:Hide() end)
            row.quick[n] = b
        end
        row:SetScript("OnClick", lootClick)
        row:SetScript("OnEnter", function()
            paintRow(row, true)
            if row.link then
                GameTooltip:SetOwner(row, "ANCHOR_LEFT")
                GameTooltip:SetLootItem(row.slot)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            paintRow(row)
            GameTooltip:Hide()
        end)
        lootRows[i] = row
    end
    loot.post = ns.TextButton(loot, "Post loot", 90, function() announceLoot() end)
    loot.bags = ns.TextButton(loot, "From bags", 90, function() ns.ShowBagLoot() end)
    loot.page = ns.TextButton(loot, "History", 90, function() ns.ShowLoot() end)
    loot:SetScript("OnHide", function() if preview then preview = nil else CloseLoot() end end)
    loot:SetScript("OnUpdate", function(self, dt)
        if not self.fade then return end
        self.fade = self.fade + dt / 0.14
        if self.fade >= 1 then self:SetAlpha(1) self.fade = nil else self:SetAlpha(self.fade) end
    end)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsLootFrame" end
end

-- The game's own window stays closed while ours is on.
local LOOT_EVENTS = { "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_SLOT_CHANGED", "LOOT_CLOSED", "OPEN_MASTER_LOOT_LIST", "UPDATE_MASTER_LOOT_LIST" }
local replaced
function ns.ApplyLootWindow()
    if not LootFrame or replaced == ns.set.lootWindow then return end
    if ns.set.lootWindow then
        LootFrame:UnregisterAllEvents()
    elseif replaced then
        for _, event in ipairs(LOOT_EVENTS) do pcall(LootFrame.RegisterEvent, LootFrame, event) end
        if loot then loot:Hide() end
    end
    replaced = ns.set.lootWindow
end
local warned
ns.On("PLAYER_ENTERING_WORLD", function()
    ns.ApplyLootWindow()
    if not warned and IsAddOnLoaded and IsAddOnLoaded("RollFor") then ns.Say("RollFor is running too. Use only one of them, or both will react to loot and rolls.") end
    warned = true
end)

local lootOpen, lootToken, lastQuick = false, 0, 0

local function autoLootOn(flag)
    if flag ~= nil then return flag and true or false end
    return (GetCVar("autoLootDefault") == "1") ~= (IsModifiedClick("AUTOLOOTTOGGLE") and true or false)
end

local function hasManualLoot()
    for slot = 1, GetNumLootItems() do
        if handedOut(slot) then return true end
    end
    return false
end

-- Picks up everything that does not need to be handed out; returns true if nothing needs the window.
-- Follows the game's Auto Loot setting and its toggle key.
local function quickLoot(flag)
    if not ns.set.lootQuick or not autoLootOn(flag) then return false end
    local count = GetNumLootItems()
    if count == 0 then return true end
    local manual = hasManualLoot()
    if GetTime() - lastQuick >= 0.15 then
        lastQuick = GetTime()
        for slot = count, 1, -1 do
            if not handedOut(slot) then LootSlot(slot) end
        end
    end
    return not manual
end

local function showLoot()
    if not ns.set.lootWindow or not lootOpen or GetNumLootItems() == 0 then return end
    if not loot then createLoot() end
    preview = nil
    loot:SetScale(ns.set.lootScale)
    local at = ns.set.lootOpenAt
    if at == "mouse" or at == "game" and GetCVar("lootUnderMouse") == "1" then
        local x, y = GetCursorPosition()
        local scale = loot:GetEffectiveScale()
        loot:ClearAllPoints()
        loot:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 30, y / scale + 30)
    else
        ns.RestorePosition(loot, "CrusaderRaidToolsLootFrame", "TOPLEFT", 60, -160)
    end
    loot.title:SetText(UnitExists("target") and UnitIsDead("target") and UnitName("target") or "Loot")
    loot:SetAlpha(0)
    loot.fade = 0
    loot:Show()
    drawLoot()
end

-- For the Look page of the options.
function ns.PreviewLoot()
    if lootOpen then return end
    if not loot then createLoot() end
    if loot:IsShown() then loot:Hide() return end
    preview = true
    ns.RestorePosition(loot, "CrusaderRaidToolsLootFrame", "TOPLEFT", 60, -160)
    loot.title:SetText("Loot, preview")
    loot:SetAlpha(1)
    loot.fade = nil
    loot:Show()
    drawLoot()
end

ns.On("LOOT_READY", function(autoLoot)
    if GetNumLootItems() > 0 then quickLoot(autoLoot) end
end)

ns.On("LOOT_OPENED", function(autoLoot)
    if GetNumLootItems() == 0 then CloseLoot() return end
    lootOpen, lootToken = true, lootToken + 1
    if quickLoot(autoLoot) then
        if not ns.set.lootWindow and LootFrame and LootFrame:IsShown() then LootFrame:Hide() end
        local token = lootToken
        C_Timer.After(0.35, function()
            if lootOpen and lootToken == token and GetNumLootItems() > 0 then showLoot() end
        end)
    else
        showLoot()
    end
    if ns.set.lootAnnounce and ns.IsMasterLooter() then
        local from = GetLootSourceInfo and GetLootSourceInfo(1) or UnitGUID("target")
        if from and not announced[from] and announceLoot() > 0 then announced[from] = true end
    end
end)
ns.On("LOOT_SLOT_CLEARED", drawLoot)
ns.On("LOOT_SLOT_CHANGED", drawLoot)
ns.On("LOOT_CLOSED", function()
    lootOpen, lastQuick, quick = false, 0, nil
    if loot then loot:Hide() end
    local s = ns.Session()
    if dist and dist:IsShown() and s and not s.entry and not s.bag and (s.mine or s.give) and (s.state == "pick" or s.left <= 0) then dist:Hide() end -- nothing started yet, or all given
    ns.RefreshRolls()
end)

---------------------------------------------------------------- the distribution window

local DW, ROWS, ROW_H = 660, 12, 22
local TOP = 108
local rows, offset, everybody = {}, 0, false
local armed             -- { name, till } of the Give button pressed once
local winOf = {}        -- [name] = type chosen by hand, for this item
local winItem
local COLUMNS = { { "name", "Player", 6, 96 }, { "kind", "Type", 106, 62 }, { "roll", "Roll", 172, 74 }, { "today", "Won this raid", 250, 108 },
    { "worn", "Wears now", 362, 142 }, { "gain", "Gain", 508, 76 } }

-- The rolls first, then the rest of the group: reserves, then who gains most.
local function candidates(s)
    local out, seen = {}, {}
    for _, e in ipairs(s.list) do
        out[#out + 1], seen[e.name] = { name = e.name, class = e.class, e = e, m = ns.FindMember(e.name) }, true
    end
    local reserved, rest, rolls = {}, {}, false
    for _, e in ipairs(s.list) do rolls = rolls or not e.bad end
    for _, r in ipairs(ns.ReserversHere(s.id)) do reserved[r.name] = r.count end
    for _, m in ipairs(ns.roster) do
        if not seen[m.name] and (everybody or s.state == "pick" or s.state == "done" and not rolls or s.state == "roll" and s.mode == "SR" and reserved[m.name]) then
            local r = compared(s, m)
            rest[#rest + 1] = { name = m.name, class = m.class, m = m, reserved = reserved[m.name], gain = r and r.gain or -1 }
        end
    end
    table.sort(rest, function(a, b)
        if (a.reserved ~= nil) ~= (b.reserved ~= nil) then return a.reserved ~= nil end
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.name < b.name
    end)
    for _, c in ipairs(rest) do out[#out + 1] = c end
    return out
end

local function winFor(c)
    if winOf[c.name] then return winOf[c.name] end
    if c.e and not c.e.bad then return c.e.kind end
    return c.reserved and "SR" or "GIVE"
end

local function rowTooltip(row)
    local c, s = row.c, ns.Session()
    if not c or not s then return end
    GameTooltip:SetOwner(row, "ANCHOR_BOTTOMRIGHT", 4, ROW_H)
    GameTooltip:AddLine(colourName(c.name, c.class))
    if c.e and c.e.bad then GameTooltip:AddLine("Does not count: " .. c.e.bad, 0.95, 0.45, 0.4) end
    if c.e and c.e.all and #c.e.all > 1 then GameTooltip:AddLine("Rolls: " .. table.concat(c.e.all, ", "), 1, 1, 1) end
    if c.e and c.e.extra then GameTooltip:AddLine("Rolled " .. c.e.extra .. " more, ignored.", 0.95, 0.8, 0.35) end
    local w = ns.RaidWins(c.name)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(w and "Won this raid:" or "Nothing won this raid.", 0.31, 0.76, 0.97)
    for _, e in ipairs(w and w.items or {}) do
        GameTooltip:AddDoubleLine(e.link, (ns.WINS[e.win] or "type not set") .. (e.roll and " " .. e.roll or "") .. (e.free and ", not counted" or ""), 1, 1, 1, 0.8, 0.8, 0.8)
    end
    if c.m then
        GameTooltip:AddLine(" ")
        for _, off in ipairs({ false, true }) do
            local r = compared(s, c.m, off)
            if not off or #(ns.CLASS_ROLES[c.class] or {}) > 1 then
                GameTooltip:AddDoubleLine(off and "As off-spec" or "As " .. (r and r.role and r.role.label or "main spec"), gainText(r), 0.31, 0.76, 0.97, 1, 1, 1)
                local worn = wornText(r)
                if worn ~= "" then GameTooltip:AddLine("  now: " .. worn, 0.8, 0.8, 0.8) end
                if r and r.id and ns.TOKENS[s.id] then GameTooltip:AddLine("  becomes: " .. ns.ItemName(r.id), 0.8, 0.8, 0.8) end
            end
        end
    end
    local votes = ns.Votes(c.name)
    if #votes > 0 then GameTooltip:AddLine("Votes: " .. table.concat(votes, ", "), 0.95, 0.8, 0.35) end
    GameTooltip:Show()
end

local function give(c)
    if ns.set.lootConfirm == "all" and (not armed or armed.name ~= c.name or GetTime() > armed.till) then
        armed = { name = c.name, till = GetTime() + CONFIRM }
        C_Timer.After(CONFIRM + 0.1, ns.RefreshRolls)
    else
        armed = nil
        ns.Award(c.name, winFor(c))
    end
    ns.RefreshRolls()
end

local function statusText(s)
    if s.state == "roll" then return (s.mode == "SR" and "Rolling, reserved only" or "Rolling") .. (s.round > 1 and ", tie" or "") end
    if s.state == "pick" then return "Not rolled yet" end
    if s.left <= 0 then return "All given" end
    local winners, tied = ns.RollResult()
    local names = {}
    for i, e in ipairs(winners) do names[i] = colourName(e.name, e.class) end
    local text = #names > 0 and "Winner: " .. table.concat(names, ", ") or ""
    if tied then
        local same = {}
        for i, e in ipairs(tied) do same[i] = colourName(e.name, e.class) end
        text = text .. (text ~= "" and ". " or "") .. "|cffffb34dTie:|r " .. table.concat(same, ", ")
    end
    return text ~= "" and text or "Nobody rolled"
end

local function drawDist()
    if not dist or not dist:IsShown() then return end
    local s = ns.Session()
    if not s then dist:Hide() return end
    local item = s.entry or s.id
    if winItem ~= item then winItem, armed, quick = item, nil, nil wipe(winOf) offset = 0 end
    local host, hands, record = (s.mine or s.give) and ns.CanRoll() or false, ns.CanAward(), ns.AwardMode() == "record"
    local pending = ns.PendingAward()
    dist.title:SetText(host and (s.entry and "Reroll from the loot history, now with " .. s.entry.who or s.bag and "Distribute from your bags" or "Distribute") or "Loot of " .. s.by .. (s.council and ", your vote counts" or ""))
    dist.icon:SetTexture(GetItemIcon(s.id))
    dist.item:SetText(s.link .. (s.count > 1 and string.format("  |cffffffff%d of %d left|r", s.left, s.count) or ""))
    local hard = ns.HardReserve(s.id)
    local names = {}
    for _, r in ipairs(ns.ReserversHere(s.id)) do names[#names + 1] = colourName(r.name, r.m and r.m.class or r.class) .. (r.count > 1 and " x" .. r.count or "") end
    dist.info:SetText(hard and "|cfff26659Hard reserved|r " .. hard or #names > 0 and "|cffffb34dReserved by|r " .. table.concat(names, ", ") or "|cff808080Nobody here reserved it|r")
    local fail = ns.FailedAward and ns.FailedAward(s.id)
    dist.status:SetText(pending and "Giving it to " .. pending.who .. "..." or fail and ("|cfff26659Failed -> " .. fail.who .. "|r") or statusText(s))

    local rolling = s.state == "roll"
    local _, tied = ns.RollResult()
    for _, b in ipairs(dist.before) do b:SetShown(host and not rolling and s.left > 0) end
    for _, b in ipairs(dist.during) do b:SetShown(host and rolling) end
    dist.tie:SetShown(host and s.mine and tied ~= nil and s.left > 0)
    dist.retry:SetShown(hands and not rolling and not pending and s.left > 0 and fail ~= nil)
    if fail then dist.retry.text:SetText("Retry " .. fail.who) end
    dist.reserved:SetShown(host and not rolling and s.left > 0 and #names > 0)
    dist.open.text:SetText(s.state == "done" and s.mode == "MS" and "Roll again" or #names > 0 and "Open roll" or "Roll")
    dist.seconds:SetText(ns.set.rollSeconds .. " s")
    for _, b in ipairs(dist.quick) do
        b:SetShown(hands and not pending and s.left > 0)
        b:SetPoint("TOPLEFT", (rolling and 374 or 242) + (b.kind == "BANK" and 78 or 0), -68) -- the roll buttons need the place
        quickLabel(b, b.kind, ns.WINS and ns.WINS[b.kind] or b.kind)
    end
    dist.main:SetShown(rolling and s.ms > 0)
    dist.off:SetShown(rolling and s.mode == "MS" and s.os > 0)
    if dist.all and dist.all.text then
        dist.all.text:SetText(everybody and "Everybody" or "Rolled only")
    end

    local list = candidates(s)
    local last = math.max(0, #list - ROWS)
    offset = math.max(0, math.min(offset, last))
    if dist.scroll then
        dist.scroll:SetShown(last > 0)
        dist.filling = true
        dist.scroll:SetMinMaxValues(0, math.max(1, last))
        dist.scroll:SetValue(offset)
        dist.filling = false
    end
    local win = {}
    for _, e in ipairs((ns.RollResult())) do win[e.name] = true end
    for i, row in ipairs(rows) do
        local c = list[i + offset]
        row.c = c
        row:SetShown(c ~= nil)
        if c then
            local e, kind = c.e, winFor(c)
            local r = compared(s, c.m, kind == "OS")
            row.bg:SetVertexColor(win[c.name] and 0.12 or 0.1, win[c.name] and 0.24 or 0.12, win[c.name] and 0.16 or 0.15, 1)
            row.name:SetText(colourName(c.name, c.class))
            row.kind.text:SetText(e and e.bad and not winOf[c.name] and "|cff808080" .. (e.kind == "MS" and "Main" or "-") .. "|r" or (e or c.reserved or winOf[c.name]) and ns.WINS[kind] or "|cff808080" .. ns.WINS[kind] .. "|r")
            row.roll:SetText(not e and "" or e.bad and "|cff808080" .. (e.chain and e.chain[1] or "") .. " " .. e.bad .. "|r" or e.sure and "no roll" or table.concat(e.chain or {}, " > ") .. (e.extra and " |cffffb34d!|r" or ""))
            row.today:SetText(ns.WinsText(ns.RaidWins(c.name)) or "|cff808080-|r")
            row.worn:SetText(wornText(r))
            row.old = r and r.old
            row.wornRef = (r and not r.cannot and not r.share) and wornItemRef(r.old) or nil
            if row.wornHit then
                row.wornHit:ClearAllPoints()
                row.wornHit:SetPoint("LEFT", row.worn, "LEFT", -2, 0)
                row.wornHit:SetSize(row.worn:GetWidth() + 4, ROW_H - 2)
                row.wornHit:SetShown(row.wornRef ~= nil)
            end
            row.gain:SetText(gainText(r))
            local votes = #ns.Votes(c.name)
            row.votes:SetText(s.council and votes > 0 and votes or "")
            local sure = armed and armed.name == c.name and GetTime() <= armed.till
            row.give:SetShown(hands and not rolling and s.left > 0 and not pending)
            row.give.text:SetText(sure and "|cffffb34dSure?|r" or record and "Record" or "Give")
            row.vote:SetShown(not host and ns.CanVote())
            row.vote.text:SetText(s.votes[ns.ShortName(UnitName("player"))] == c.name and "|cff66d973Voted|r" or "Vote")
            row.got:SetText(e and e.got and "|cff66d973got it|r" or "")
            if e and e.got then row.give:Hide() row.vote:Hide() end
        elseif row.wornHit then
            row.wornRef = nil
            row.wornHit:Hide()
        end
    end
    dist.more:SetText(#list > ROWS and string.format("%d-%d of %d, scroll", offset + 1, math.min(offset + ROWS, #list), #list) or "")
    dist.hint:SetText(not host and "" or not hands and "The master looter hands it out, from the same list." or s.entry and "Record moves this history entry to the new owner."
        or ns.AwardMode() == "take" and "Below the loot threshold: Give puts it in your bags and records the winner. Then trade it." or record and "Not in the loot window: Record only writes the new owner into the history." or "Click the type to change it before giving.")
end

local function placeDist()
    dist:ClearAllPoints()
    local x, y = 340, -160
    if loot and loot:IsShown() then
        local right = (loot:GetRight() or 0) * loot:GetEffectiveScale()
        if right + (DW + 6) * dist:GetEffectiveScale() > UIParent:GetRight() * UIParent:GetEffectiveScale() then
            dist:SetPoint("TOPRIGHT", loot, "TOPLEFT", -4, 0)
        else
            dist:SetPoint("TOPLEFT", loot, "TOPRIGHT", 4, 0)
        end
    else
        ns.RestorePosition(dist, "CrusaderRaidToolsDistribute", "TOPLEFT", x, y)
    end
end

local function changeSeconds(delta)
    ns.set.rollSeconds = math.max(5, math.min(120, ns.set.rollSeconds + delta))
    ns.RefreshOptions()
    drawDist()
end

local function createDist()
    dist = panel("CrusaderRaidToolsDistribute", "Distribute", DW, TOP + ROWS * ROW_H + 46)
    ns.MakeMovable(dist, dist.head, "CrusaderRaidToolsDistribute")
    dist.icon = dist:CreateTexture(nil, "ARTWORK")
    dist.icon:SetSize(34, 34)
    dist.icon:SetPoint("TOPLEFT", 6, -29)
    dist.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local over = CreateFrame("Button", nil, dist)
    over:SetPoint("TOPLEFT", 6, -29)
    over:SetSize(260, 34)
    over:SetScript("OnEnter", function() local s = ns.Session() if s and s.link then itemTooltip(over, s.link) end end)
    over:SetScript("OnLeave", function() GameTooltip:Hide() end)
    over:SetScript("OnClick", function() local s = ns.Session() if s and s.link and IsModifiedClick() then HandleModifiedItemClick(s.link) end end)
    dist.item = ns.Text(dist, 13)
    dist.item:SetPoint("TOPLEFT", 46, -30)
    dist.item:SetWidth(380)

    -- Make the item name in the distribution window show the normal item tooltip.
    -- Keep the text display unchanged; this button only handles mouse interaction.
    dist.itemHover = CreateFrame("Button", nil, dist)
    dist.itemHover:SetPoint("TOPLEFT", 46, -29)
    dist.itemHover:SetSize(380, 18)
    dist.itemHover:SetFrameLevel(dist.item:GetParent():GetFrameLevel() + 2)
    dist.itemHover:SetScript("OnEnter", function(self)
        local s = ns.Session()
        if s and s.link then itemTooltip(self, s.link) end
    end)
    dist.itemHover:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    dist.itemHover:SetScript("OnClick", function()
        local s = ns.Session()
        if s and s.link and IsModifiedClick() then
            HandleModifiedItemClick(s.link)
        end
    end)

    dist.info = ns.Text(dist, 11)
    dist.info:SetPoint("TOPLEFT", 46, -48)
    dist.info:SetWidth(DW - 56)

    local function button(text, width, x, fn)
        local b = ns.TextButton(dist, text, width, fn)
        b:SetPoint("TOPLEFT", x, -68)
        return b
    end
    dist.open = button("Roll", 74, 6, function() ns.StartRoll("MS") end)
    dist.reserved = button("Reserved roll", 90, 84, function() ns.StartRoll("SR") end)
    dist.random = button("Random", 60, 178, function()
        local name = ns.RandomWinner()
        if not name then return end
        winOf[name], everybody = "RR", true
        armed = { name = name, till = GetTime() + 10 } -- one more click gives it
        for i, c in ipairs(candidates(ns.Session())) do if c.name == name then offset = i - 1 end end
        drawDist()
    end)
    dist.quick = { button("", 74, 242, function(b, click) quickClick(b, click, b.kind) end), button("", 50, 320, function(b, click) quickClick(b, click, b.kind) end) }
    for i, kind in ipairs({ "DE", "BANK" }) do
        local b = dist.quick[i]
        b.kind = kind
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:HookScript("OnEnter", function() quickTooltip(b, kind) end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    end
    dist.tie = button("Reroll tie", 70, 374, function() ns.RollTie() end)
    dist.retry = button("Retry", 110, 448, function()
        local s = ns.Session()
        local f = s and ns.FailedAward and ns.FailedAward(s.id)
        if f then ns.Award(f.who, f.win) end
    end)
    local less = button("-", 18, DW - 92, function() changeSeconds(-5) end)
    local more = button("+", 18, DW - 24, function() changeSeconds(5) end)
    dist.seconds = ns.Text(dist, 11, "CENTER")
    dist.seconds:SetPoint("TOPLEFT", DW - 72, -72)
    dist.seconds:SetWidth(46)
    dist.before = { dist.open, dist.random, less, more, dist.seconds }
    dist.during = { button("Finish now", 80, 6, function() ns.FinishRoll() end), button("Cancel", 60, 90, function() ns.CancelRoll() end) }
    dist.main = button("I roll main", 80, 178, function() local s = ns.Session() if s then RandomRoll(1, s.ms) end end)
    dist.off = button("I roll off", 80, 262, function() local s = ns.Session() if s then RandomRoll(1, s.os) end end)

    dist.status = ns.Text(dist, 12, "RIGHT")
    dist.status:SetPoint("TOPRIGHT", -8, -31)
    dist.status:SetWidth(220)
    dist.bar = ns.Fill(dist, "ARTWORK", 0.31, 0.76, 0.97, 1)
    dist.bar:SetPoint("TOPLEFT", 0, -91)
    dist.bar:SetSize(DW, 2)
    for _, col in ipairs(COLUMNS) do
        local fs = ns.Text(dist, 10)
        fs:SetPoint("TOPLEFT", 4 + col[3], -95)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(col[2])
    end
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, dist)
        rows[i] = row
        row:SetSize(DW - 24, ROW_H - 1)
        row:SetPoint("TOPLEFT", 4, -TOP - (i - 1) * ROW_H)
        row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
        row.bg:SetAllPoints()
        for _, col in ipairs(COLUMNS) do
            if col[1] ~= "kind" then
                local fs = ns.Text(row, 11)
                fs:SetPoint("LEFT", col[3], 0)
                fs:SetWidth(col[4])
                row[col[1]] = fs
            end
        end
        row.kind = ns.TextButton(row, "", 62, function()
            local s = ns.Session()
            if not row.c or not s or not ns.CanAward() then return end
            local at, now = 0, winFor(row.c)
            for n, key in ipairs(ns.WIN_ORDER) do if key == now then at = n end end
            winOf[row.c.name] = ns.WIN_ORDER[at % #ns.WIN_ORDER + 1]
            drawDist()
        end)
        row.kind:SetHeight(17)
        row.kind:SetPoint("LEFT", 104, 0)
        row.votes = ns.Text(row, 12, "RIGHT")
        row.votes:SetPoint("RIGHT", -58, 0)
        row.votes:SetTextColor(0.95, 0.8, 0.35)
        row.give = ns.TextButton(row, "Give", 52, function() if row.c then give(row.c) end end)
        row.vote = ns.TextButton(row, "Vote", 52, function() if row.c then ns.Vote(row.c.name) end end)
        row.got = ns.Text(row, 11, "RIGHT")
        row.got:SetPoint("RIGHT", -6, 0)
        for _, b in ipairs({ row.give, row.vote }) do
            b:SetHeight(17)
            b:SetPoint("RIGHT", -2, 0)
        end

        local wornHit = CreateFrame("Button", nil, row)
        row.wornHit = wornHit
        wornHit:SetFrameLevel(row:GetFrameLevel() + 1)
        wornHit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        wornHit:SetScript("OnEnter", function(self)
            local parent = self:GetParent()
            local ref = parent and parent.wornRef
            if not ref then return rowTooltip(parent) end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(ref)
            GameTooltip:Show()
        end)
        wornHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
        wornHit:SetScript("OnClick", function(self, button)
            local parent = self:GetParent()
            local ref = parent and parent.wornRef
            if button == "LeftButton" and IsModifiedClick() and ref then
                local _, link = GetItemInfo(ref)
                HandleModifiedItemClick(link or ref)
                return
            end
            rowTooltip(parent)
        end)

        row:SetScript("OnEnter", rowTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function()
            local ref = row.old and wornItemRef(row.old)
            if ref and IsModifiedClick() then
                local _, link = GetItemInfo(ref)
                HandleModifiedItemClick(link or ref)
            end
        end)
    end
    dist.all = ns.TextButton(dist, "Rolled only", 80, function() everybody, offset = not everybody, 0 drawDist() end)
    dist.all:SetPoint("BOTTOMLEFT", 4, 5)
    dist.hint = ns.Text(dist, 10)
    dist.hint:SetPoint("BOTTOMLEFT", 6, 30)
    ns.TextButton(dist, "Roll from bags", 96, function() ns.ShowBagLoot() end):SetPoint("BOTTOMLEFT", 88, 5)
    ns.TextButton(dist, "Loot history", 84, function() ns.ShowLoot() end):SetPoint("BOTTOMLEFT", 188, 5)
    dist.hint:SetTextColor(0.6, 0.66, 0.72)
    dist.more = ns.Text(dist, 10, "RIGHT")
    dist.more:SetPoint("BOTTOMRIGHT", -8, 9)
    dist.more:SetTextColor(0.6, 0.66, 0.72)
    local sb = CreateFrame("Slider", nil, dist)
    dist.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", DW - 16, -TOP)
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
        if dist.filling or value == offset then return end
        offset = value
        drawDist()
    end)
    dist:EnableMouseWheel(true)
    dist:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 drawDist() end)
    dist:SetScript("OnUpdate", function()
        local s = ns.Session()
        local part = s and s.state == "roll" and math.max(0, (s.ends - GetTime()) / s.total) or 0
        dist.bar:SetWidth(math.max(0.1, DW * part))
        dist.bar:SetAlpha(part > 0 and 1 or 0)
    end)
    dist:SetScript("OnHide", function()
        armed, quick = nil, nil
        if chooser then chooser:Hide() end
        ns.CloseSession()
        drawLoot()
    end)
end

function ns.ShowDistribute()
    if not dist then createDist() end
    dist:SetScale(ns.set.lootScale)
    if not dist:IsShown() then placeDist() dist:Show() end
    drawDist()
end

---------------------------------------------------------------- the roll window of a raider

local popup
local function createPopup()
    popup = panel("CrusaderRaidToolsRollPopup", "Roll", 330, 112)
    ns.MakeMovable(popup, popup.head, "CrusaderRaidToolsRollPopup")
    ns.RestorePosition(popup, "CrusaderRaidToolsRollPopup", "CENTER", 0, 180)
    popup.icon = popup:CreateTexture(nil, "ARTWORK")
    popup.icon:SetSize(34, 34)
    popup.icon:SetPoint("TOPLEFT", 6, -30)
    local over = CreateFrame("Button", nil, popup)
    over:SetPoint("TOPLEFT", 6, -30)
    over:SetSize(318, 34)
    over:SetScript("OnEnter", function() if popup.link then itemTooltip(over, popup.link) end end)
    over:SetScript("OnLeave", function() GameTooltip:Hide() end)
    popup.item = ns.Text(popup, 12)
    popup.item:SetPoint("TOPLEFT", 46, -31)
    popup.item:SetWidth(276)
    popup.note = ns.Text(popup, 11)
    popup.note:SetPoint("TOPLEFT", 46, -48)
    popup.note:SetWidth(276)
    popup.main = ns.TextButton(popup, "Main spec", 100, function() RandomRoll(1, ns.Session().ms) popup:Hide() end)
    popup.main:SetPoint("BOTTOMLEFT", 6, 10)
    popup.off = ns.TextButton(popup, "Off-spec", 100, function() RandomRoll(1, ns.Session().os) popup:Hide() end)
    popup.off:SetPoint("BOTTOMLEFT", 110, 10)
    ns.TextButton(popup, "Pass", 100, function() popup:Hide() end):SetPoint("BOTTOMRIGHT", -6, 10)
    popup.bar = ns.Fill(popup, "ARTWORK", 0.31, 0.76, 0.97, 1)
    popup.bar:SetPoint("BOTTOMLEFT")
    popup.bar:SetSize(330, 3)
    popup:SetScript("OnUpdate", function()
        local s = ns.Session()
        if not s or s.state ~= "roll" then popup:Hide() return end
        popup.bar:SetWidth(math.max(0.1, 330 * math.max(0, (s.ends - GetTime()) / s.total)))
    end)
end

-- Somebody else started a roll, or a tie.
function ns.RollStarted()
    local s, name = ns.Session(), ns.ShortName(UnitName("player"))
    if not s then return end
    if ns.CanVote() or ns.IsMasterLooter() then ns.ShowDistribute() return end
    if popup then popup:Hide() end
    if not ns.set.rollPopup then return end
    local _, class = UnitClass("player")
    if s.tied and not s.tied[name] or not s.tied and s.reserved and not s.reserved[name] or not ns.CanWear(s.id, class) then return end
    if not popup then createPopup() end
    local own
    for _, e in ipairs(s.list) do if e.name == name then own = e end end
    popup.link = s.link
    popup.title:SetText(s.tied and "Tie, roll again" or s.mode == "SR" and "You reserved this" or "Roll, started by " .. s.by)
    popup.icon:SetTexture(GetItemIcon(s.id))
    popup.item:SetText((s.left > 1 and s.left .. "x " or "") .. s.link)
    local r = compared(s, ns.FindMember(name))
    popup.note:SetText(gainText(r) .. (wornText(r) ~= "" and "  over " .. wornText(r) or ""))
    popup.main:SetShown(not (s.tied and own and own.kind == "OS"))
    popup.off:SetShown(s.os > 0 and s.mode == "MS" and not (s.tied and own and own.kind ~= "OS"))
    popup:Show()
end

function ns.RefreshRolls()
    drawDist()
    drawLoot()
end

---------------------------------------------------------------- changing the owner

local owner
local names, types = {}, {}

local function drawOwner()
    local e = owner.entry
    owner.title:SetText("Who got it, and how")
    owner.item:SetText(e.link)
    owner.now:SetText("Now: " .. colourName(e.who, e.class) .. ", " .. (ns.WINS[e.win] or "type not set"))
    if not owner.name:HasFocus() then owner.name:SetText(owner.who) end
    -- The group, and whoever else won something lately.
    local list, seen = {}, {}
    for _, m in ipairs(ns.roster) do list[#list + 1], seen[m.name] = { m.name, m.class }, true end
    for i = #ns.db.loot, math.max(1, #ns.db.loot - 60), -1 do
        local o = ns.db.loot[i]
        if #list < #names and not seen[o.who] then list[#list + 1], seen[o.who] = { o.who, o.class }, true end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    for i, b in ipairs(names) do
        local p = list[i]
        b:SetShown(p ~= nil)
        if p then
            b.who = p[1]
            b.text:SetText((p[1] == owner.who and "|cffffffff> |r" or "") .. colourName(p[1], p[2]))
        end
    end
    for i, key in ipairs(ns.WIN_ORDER) do
        types[i].text:SetText((owner.win == key and "|cff4fc3f7" or "|cffcccccc") .. ns.WINS[key] .. "|r")
    end
    owner.counts.text:SetText(owner.free and "Does not count as a win" or "Counts as a win")
end

local function createOwner()
    owner = panel("CrusaderRaidToolsOwner", "", 440, 420)
    owner:SetFrameStrata("DIALOG")
    owner.item = ns.Text(owner, 12)
    owner.item:SetPoint("TOPLEFT", 8, -32)
    owner.now = ns.Text(owner, 11)
    owner.now:SetPoint("TOPLEFT", 8, -50)
    owner.name = ns.EditBox(owner, 140)
    owner.name:SetPoint("TOPRIGHT", -8, -46)
    owner.name:SetScript("OnTextChanged", function(_, typed)
        if typed then owner.who = owner.name:GetText():match("^%s*(.-)%s*$") end
    end)
    owner.name:SetScript("OnEnterPressed", function() owner.name:ClearFocus() drawOwner() end)
    for i, key in ipairs(ns.WIN_ORDER) do
        types[i] = ns.TextButton(owner, "", 58, function() owner.win = key drawOwner() end)
        types[i]:SetPoint("TOPLEFT", 8 + (i - 1) * 61, -74)
    end
    for i = 1, 42 do
        local b = ns.TextButton(owner, "", 139, function(self) owner.name:ClearFocus() owner.who = self.who drawOwner() end)
        b:SetHeight(18)
        b:SetPoint("TOPLEFT", 8 + (i - 1) % 3 * 142, -102 - math.floor((i - 1) / 3) * 20)
        names[i] = b
    end
    owner.counts = ns.TextButton(owner, "", 160, function() owner.free = not owner.free drawOwner() end)
    owner.counts:SetPoint("BOTTOMLEFT", 8, 8)
    ns.TextButton(owner, "Save", 90, function()
        owner.name:ClearFocus()
        local who = ns.ShortName(owner.who)
        if not who or who == "" then ns.Say("Choose who got the item.") return end
        local m = ns.FindMember(who)
        ns.ChangeLoot(owner.entry, m and m.name or who, owner.win, owner.free)
        owner:Hide()
    end):SetPoint("BOTTOMRIGHT", -8, 8)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsOwner" end
end

function ns.EditOwner(entry, anchor)
    if not owner then createOwner() end
    owner.entry, owner.who, owner.win, owner.free = entry, entry.who, entry.win, entry.free
    owner:ClearAllPoints()
    if anchor and anchor:IsVisible() then owner:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0) else owner:SetPoint("CENTER") end
    owner:Show()
    drawOwner()
end