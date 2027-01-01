-- Items in your bags that can still go to somebody else, to roll them again or for the first time.
local _, ns = ...
ns.Feature("rolls")

local RECENT = 12 * 3600
local WIDTH, ROWS, ROW_H = 460, 12, 26

---------------------------------------------------------------- reading the bags

local function slots(bag)
    local fn = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
    return fn(bag) or 0
end
local function linkAt(bag, slot)
    local fn = C_Container and C_Container.GetContainerItemLink or GetContainerItemLink
    return fn(bag, slot)
end
local function amountAt(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info and info.stackCount or 1
    end
    return (select(2, GetContainerItemInfo(bag, slot))) or 1
end

-- "You may trade this item with players ... for the next %s." as a pattern for the time.
local tradePattern
local function tradeTime(text)
    if not BIND_TRADE_TIME_REMAINING then return end
    tradePattern = tradePattern or "^" .. BIND_TRADE_TIME_REMAINING:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
    return text:match(tradePattern)
end

-- Can it be given away, and the time left if that ends. Only the tooltip tells.
local tip
local function tradeable(bag, slot)
    if not tip then tip = CreateFrame("GameTooltip", "CrusaderRaidToolsBagScan", nil, "GameTooltipTemplate") end
    tip:SetOwner(UIParent, "ANCHOR_NONE")
    tip:ClearLines()
    tip:SetBagItem(bag, slot)
    local bound = false
    for i = 2, tip:NumLines() do
        local line = _G["CrusaderRaidToolsBagScanTextLeft" .. i]
        local text = line and line:GetText()
        if text then
            local left = tradeTime(text)
            if left then return true, left end
            if text == ITEM_SOULBOUND or text == ITEM_BIND_QUEST then bound = true end
        end
    end
    return not bound
end

-- What the history says about the item in your bags.
local function note(id)
    local own = ns.ShortName(UnitName("player"))
    for i = #ns.db.loot, 1, -1 do
        local e = ns.db.loot[i]
        if ns.Now() - e.t > RECENT then return end
        if e.id == id and not e.traded then
            if e.who == own then
                return e.win and "|cff808080recorded for you: " .. ns.WINS[e.win] .. "|r" or "|cffffb34dnot given yet|r"
            elseif e.first == own then
                return "|cff66d973won by " .. e.who .. ", trade it|r"
            end
        end
    end
end

local function readBags()
    local list, byId = {}, {}
    for bag = 0, 4 do
        for slot = 1, slots(bag) do
            local link = linkAt(bag, slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            local quality = id and select(3, GetItemInfo(link)) or 0
            if id then
                local can, left = tradeable(bag, slot)
                local it = byId[id]
                if can and it then
                    it.count = it.count + amountAt(bag, slot)
                    it.left = it.left or left
                elseif can then
                    it = { id = id, link = link, count = amountAt(bag, slot), quality = quality, left = left, note = note(id) }
                    byId[id], list[#list + 1] = it, it
                end
            end
        end
    end
    table.sort(list, function(a, b) -- the loot of this raid first
        local x, y = (a.left or a.note) ~= nil, (b.left or b.note) ~= nil
        if x ~= y then return x end
        if a.quality ~= b.quality then return a.quality > b.quality end
        return a.id < b.id
    end)
    return list
end

local function openRoll(link, count)
    if not ns.CanRoll() then ns.Say("Only the master looter can start a roll (Options -> Loot).") return end
    if not ns.OpenItem(link, math.max(1, math.min(count, 10)), true) then return end
    ns.ShowDistribute()
    return true
end

---------------------------------------------------------------- the list

local win
local rows, list, offset = {}, {}, 0

local function draw()
    local last = math.max(0, #list - ROWS)
    offset = math.max(0, math.min(offset, last))
    if win.scroll then
        win.scroll:SetShown(last > 0)
        win.filling = true
        win.scroll:SetMinMaxValues(0, math.max(1, last))
        win.scroll:SetValue(offset)
        win.filling = false
    end
    for i, row in ipairs(rows) do
        local it = list[i + offset]
        row.it = it
        row:SetShown(it ~= nil)
        if it then
            row.icon:SetTexture(GetItemIcon(it.id))
            row.name:SetText((it.count > 1 and it.count .. "x " or "") .. it.link)
            row.note:SetText(it.note or "")
            row.left:SetText(it.left or "")
        end
    end
    win.hint:SetText(#list == 0 and "No tradeable item in your bags."
        or #list > ROWS and string.format("%d-%d of %d, scroll for more", offset + 1, offset + ROWS, #list) or "Click an item or shift-click one into the box above.")
end

local function reload()
    if not win or not win:IsShown() then return end
    list = readBags()
    draw()
end

local function rollInput()
    local text = win.input:GetText() or ""
    local link = text:match("|c%x+|Hitem:.-|h.-|h|r")
    if not link then ns.Say("Shift-click an item from your bags into the box first.") return end
    local id, count = tonumber(link:match("item:(%d+)")), 0
    for _, it in ipairs(list) do if it.id == id then count = it.count break end end
    if openRoll(link, count > 0 and count or 1) then
        win.input:SetText("")
        win.input:ClearFocus()
        win:Hide()
    end
end

local function create()
    win = ns.LootPanel("CrusaderRaidToolsBagLoot", "Roll from bags", WIDTH, 58 + ROWS * ROW_H + 24)
    ns.MakeMovable(win, win.head, "CrusaderRaidToolsBagLoot")
    ns.RestorePosition(win, "CrusaderRaidToolsBagLoot", "CENTER", 0, 60)
    win.input = ns.EditBox(win, WIDTH - 76, 20)
    win.input:SetPoint("TOPLEFT", 4, -29)
    win.input:SetScript("OnEnterPressed", rollInput)
    win.input:SetScript("OnEscapePressed", function() win.input:ClearFocus() end)
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if link and win:IsShown() and win.input:HasFocus() then
            win.input:SetText(link)
        end
    end)
    ns.TextButton(win, "Roll", 64, rollInput):SetPoint("TOPRIGHT", -4, -29)
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, win)
        row:SetSize(WIDTH - 24, ROW_H - 2)
        row:SetPoint("TOPLEFT", 4, -56 - (i - 1) * ROW_H)
        row.bg = ns.Fill(row, "BACKGROUND", 0.1, 0.12, 0.15, 1)
        row.bg:SetAllPoints()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ROW_H - 6, ROW_H - 6)
        row.icon:SetPoint("LEFT", 3, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.name = ns.Text(row, 12)
        row.name:SetPoint("LEFT", 28, 0)
        row.name:SetWidth(200)
        row.note = ns.Text(row, 11)
        row.note:SetPoint("LEFT", 232, 0)
        row.note:SetWidth(140)
        row.left = ns.Text(row, 10, "RIGHT")
        row.left:SetPoint("RIGHT", -4, 0)
        row.left:SetWidth(72)
        row.left:SetTextColor(0.6, 0.66, 0.72)
        row:SetScript("OnEnter", function()
            row.bg:SetVertexColor(0.24, 0.42, 0.55, 1)
            if not row.it then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(row.it.link:match("|H(item:[^|]+)|h"))
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            row.bg:SetVertexColor(0.1, 0.12, 0.15, 1)
            GameTooltip:Hide()
        end)
        row:SetScript("OnClick", function()
            if not row.it then return end
            if IsModifiedClick() and HandleModifiedItemClick(row.it.link) then return end
            if openRoll(row.it.link, row.it.count) then win:Hide() end
        end)
        rows[i] = row
    end
    win.hint = ns.Text(win, 10)
    win.hint:SetPoint("BOTTOMLEFT", 8, 7)
    win.hint:SetTextColor(0.6, 0.66, 0.72)
    local sb = CreateFrame("Slider", nil, win)
    win.scroll = sb
    sb:SetOrientation("VERTICAL")
    sb:SetSize(12, ROWS * ROW_H)
    sb:SetPoint("TOPLEFT", WIDTH - 16, -56)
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
    win:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 draw() end)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "CrusaderRaidToolsBagLoot" end
end

function ns.ShowBagLoot()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    offset = 0
    win:Show()
    reload()
end
ns.Command("bags", function() ns.ShowBagLoot() end)
ns.On("BAG_UPDATE_DELAYED", reload)

---------------------------------------------------------------- Alt-click in the bags

if ContainerFrameItemButton_OnModifiedClick then
    hooksecurefunc("ContainerFrameItemButton_OnModifiedClick", function(button, click)
        if click ~= "LeftButton" or not IsAltKeyDown() or IsShiftKeyDown() or IsControlKeyDown() then return end
        if not ns.set or not ns.FeatureOn("rolls") or not ns.set.rollBagClick or not (IsInGroup() or IsInRaid()) or not ns.CanRoll() then return end
        local bag, slot = button:GetParent():GetID(), button:GetID()
        local link = bag >= 0 and bag <= 4 and linkAt(bag, slot)
        if not link then return end
        if not tradeable(bag, slot) then ns.Say(link .. " is soulbound and cannot be given away.") return end
        local id, count = tonumber(link:match("item:(%d+)")), 0
        for _, it in ipairs(readBags()) do if it.id == id then count = it.count end end
        openRoll(link, count > 0 and count or amountAt(bag, slot))
    end)
end
