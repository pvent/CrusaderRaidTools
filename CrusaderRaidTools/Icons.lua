-- Small window to choose the icon of a button on the quick bar or in the menu.
local _, ns = ...

local COLS, ROWS, SIZE = 10, 8, 32
local PATH = "Interface\\Icons\\"
-- Shown first; after these come all icons the game offers for macros.
local FIRST = { "Spell_Shadow_Twilight", "Spell_Holy_Resurrection", "Spell_Holy_CrusaderStrike", "INV_Misc_Horn_01", "INV_Scroll_03", "INV_Letter_15",
    "INV_Misc_Note_01", "INV_Misc_Bag_08", "INV_Chest_Plate06", "INV_Misc_Food_15", "INV_Potion_76", "INV_Misc_PocketWatch_01", "INV_Misc_Spyglass_03",
    "Ability_Rogue_FeignDeath", "Spell_Holy_WordFortitude", "Spell_Nature_Polymorph", "Trade_Engineering", "INV_Misc_Coin_01", "INV_Misc_Key_03",
    "INV_Misc_Book_09", "INV_Misc_Gem_Pearl_05", "INV_Shield_06", "INV_Sword_04", "INV_Hammer_01", "INV_Misc_Head_Dragon_01", "Ability_Warrior_BattleShout",
    "Ability_Hunter_SniperShot", "Ability_Vanish", "Spell_Fire_FlameBolt", "Spell_Frost_FrostBolt02", "Spell_Nature_Lightning", "Spell_Holy_HolyBolt",
    "Spell_Shadow_ShadowBolt", "Spell_Holy_PowerWordShield", "Spell_Nature_Regeneration", "INV_Misc_QuestionMark" }

local win, target
local cells, icons, offset = {}, nil, 0

local function load()
    icons = {}
    local seen = {}
    local function add(icon)
        if type(icon) == "string" and not icon:find("\\") then icon = PATH .. icon end
        local key = type(icon) == "string" and icon:lower() or icon
        if icon and not seen[key] then icons[#icons + 1], seen[key] = icon, true end
    end
    for _, name in ipairs(FIRST) do add(name) end
    for _, fn in ipairs({ GetMacroIcons or false, GetMacroItemIcons or false }) do
        local list = {}
        if fn and pcall(fn, list) then for _, icon in ipairs(list) do add(icon) end end
    end
end

-- A spell name or ID, an item link, or the name of an icon.
local function find(text)
    text = text:match("^%s*(.-)%s*$")
    if text == "" then return end
    local item = tonumber(text:match("item:(%d+)"))
    if item then return GetItemIcon(item) end
    local spell = select(3, GetSpellInfo(tonumber(text) or text))
    if spell then return spell end
    if tonumber(text) then return GetItemIcon(tonumber(text)) end
    local path = PATH .. text:gsub("^.*\\", "")
    if GetFileIDFromPath and not GetFileIDFromPath(path) then return end
    return path
end

local function choose(icon)
    ns.SetPageText(target.page, "icon", icon)
    target.done()
    win:Hide()
end

local function draw()
    local last = math.max(0, math.ceil(#icons / COLS) - ROWS)
    offset = math.max(0, math.min(offset, last))
    local now = ns.PageText(target.page, "icon")
    for i, b in ipairs(cells) do
        b.value = icons[offset * COLS + i]
        b:SetShown(b.value ~= nil)
        if b.value then b.icon:SetTexture(b.value) end
        b.edge:SetShown(b.value ~= nil and b.value == now)
    end
    win.slider:SetMinMaxValues(0, math.max(1, last))
    win.slider:SetValue(offset)
end

local function create(parent)
    win = CreateFrame("Frame", "CrusaderRaidToolsIcons", parent)
    win:SetFrameStrata("DIALOG")
    win:SetSize(COLS * (SIZE + 2) + 36, ROWS * (SIZE + 2) + 92)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    ns.Fill(win, "BACKGROUND", 0.06, 0.07, 0.09, 1):SetAllPoints()
    win.title = ns.Text(win, 12)
    win.title:SetPoint("TOPLEFT", 8, -8)
    win.title:SetTextColor(0.31, 0.76, 0.97)
    ns.TextButton(win, "X", 20, function() win:Hide() end):SetPoint("TOPRIGHT", -4, -4)
    for i = 1, COLS * ROWS do
        local b = CreateFrame("Button", nil, win)
        cells[i] = b
        b:SetSize(SIZE, SIZE)
        b:SetPoint("TOPLEFT", 8 + (i - 1) % COLS * (SIZE + 2), -30 - math.floor((i - 1) / COLS) * (SIZE + 2))
        b.edge = ns.Fill(b, "BACKGROUND", 0.31, 0.76, 0.97, 1)
        b.edge:SetAllPoints()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", 2, -2)
        b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        b:SetScript("OnClick", function() choose(b.value) end)
        b:SetScript("OnEnter", function() b.icon:SetAlpha(0.7) end)
        b:SetScript("OnLeave", function() b.icon:SetAlpha(1) end)
    end
    local s = CreateFrame("Slider", nil, win)
    win.slider = s
    s:SetOrientation("VERTICAL")
    s:SetSize(12, ROWS * (SIZE + 2))
    s:SetPoint("TOPRIGHT", -8, -30)
    s:EnableMouse(true)
    ns.Fill(s, "BACKGROUND", 0.12, 0.14, 0.18, 1):SetAllPoints()
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    s:GetThumbTexture():SetSize(12, 40)
    s:GetThumbTexture():SetVertexColor(0.31, 0.76, 0.97, 1)
    s:SetValueStep(1)
    s:SetObeyStepOnDrag(true)
    s:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value ~= offset then offset = value draw() end
    end)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 2 draw() end)
    local label = ns.Text(win, 11)
    label:SetPoint("BOTTOMLEFT", 8, 36)
    label:SetTextColor(0.6, 0.66, 0.72)
    label:SetText("Or type a spell, a spell or item ID, or an icon name, then Enter")
    win.field = ns.EditBox(win, 230)
    win.field:SetPoint("BOTTOMLEFT", 8, 10)
    win.field:SetScript("OnEnterPressed", function(self)
        local icon = find(self:GetText())
        if icon then choose(icon) else ns.Say("No icon found for: " .. self:GetText()) end
    end)
    ns.TextButton(win, "Standard icon", 100, function() choose("") end):SetPoint("BOTTOMRIGHT", -8, 10)
end

-- page: entry of ns.ACTIONS or ns.PAGES. A second click on the same button closes it.
function ns.PickIcon(page, parent, done)
    if not win then create(parent) elseif win:IsShown() and target.page == page then win:Hide() return end
    if not icons then load() end
    target, offset = { page = page, done = done }, 0
    win:ClearAllPoints()
    win:SetPoint("TOPLEFT", parent, "TOPRIGHT", 6, 0)
    win.title:SetText("Icon for " .. ns.PageText(page, "label"))
    win.field:SetText("")
    win:Show()
    draw()
end
function ns.CloseIcons() if win then win:Hide() end end
