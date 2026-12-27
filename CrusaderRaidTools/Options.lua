-- Options window. Every change is applied to the tracker straight away.
local _, ns = ...

local win, pages, tabs = nil, {}, {}
local refreshers = {}

local function changed()
    ns.RefreshTracker()
    ns.RefreshBar()
    ns.RefreshHub()
    ns.marks.RefreshBar()
    ns.RefreshBuffs()
    ns.RefreshBars()
    if ns.minimapButton then ns.minimapButton:SetShown(ns.set.minimap) end
end

local function onRefresh(fn)
    refreshers[#refreshers + 1] = fn
    fn()
end

local function checkbox(parent, x, y, label, get, set)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(210, 20)
    b:SetPoint("TOPLEFT", x, y)
    local box = ns.Fill(b, "ARTWORK", 0.16, 0.18, 0.22, 1)
    box:SetSize(14, 14)
    box:SetPoint("LEFT")
    local tick = ns.Fill(b, "OVERLAY", 0.31, 0.76, 0.97, 1)
    tick:SetSize(8, 8)
    tick:SetPoint("CENTER", box)
    local text = ns.Text(b, 12)
    text:SetPoint("LEFT", box, "RIGHT", 7, 0)
    text:SetText(label)
    b:SetScript("OnClick", function()
        set(not get())
        tick:SetShown(get())
        changed()
    end)
    onRefresh(function() tick:SetShown(get() and true or false) end)
    return b
end

local function toggle(parent, x, y, label, key)
    return checkbox(parent, x, y, label, function() return ns.set[key] end, function(v) ns.set[key] = v end)
end

local function slider(parent, x, y, label, key, low, high, step, percent)
    local text = ns.Text(parent, 11)
    text:SetPoint("TOPLEFT", x, y)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(200, 14)
    s:SetPoint("TOPLEFT", x, y - 15)
    s:EnableMouse(true)
    local track = ns.Fill(s, "BACKGROUND", 0.16, 0.18, 0.22, 1)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(8, 14)
    thumb:SetVertexColor(0.31, 0.76, 0.97, 1)
    s:SetMinMaxValues(low, high)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    local function show(v)
        text:SetText(label .. ": |cffffffff" .. (percent and string.format("%d%%", v * 100 + 0.5) or tostring(v)) .. "|r")
    end
    text:SetTextColor(0.7, 0.76, 0.82)
    s:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value / step + 0.5) * step
        if ns.set[key] ~= value then
            ns.set[key] = value
            changed()
        end
        show(value)
    end)
    onRefresh(function() s:SetValue(ns.set[key]) show(ns.set[key]) end)
end

-- "< value >" picker. choices is a function returning { { value, label }, ... }.
local function picker(parent, x, y, label, key, choices)
    local text = ns.Text(parent, 11)
    text:SetPoint("TOPLEFT", x, y)
    text:SetTextColor(0.7, 0.76, 0.82)
    text:SetText(label)
    local value = ns.Text(parent, 12, "CENTER")
    local function step(delta)
        local list, at = choices(), 1
        for i, c in ipairs(list) do if c[1] == ns.set[key] then at = i end end
        local c = list[(at - 1 + delta) % #list + 1]
        ns.set[key] = c[1]
        value:SetText(c[2])
        if delta ~= 0 then changed() end
    end
    local left = ns.TextButton(parent, "<", 20, function() step(-1) end)
    left:SetPoint("TOPLEFT", x, y - 14)
    local right = ns.TextButton(parent, ">", 20, function() step(1) end)
    right:SetPoint("TOPLEFT", x + 180, y - 14)
    value:SetPoint("LEFT", left, "RIGHT", 4, 0)
    value:SetPoint("RIGHT", right, "LEFT", -4, 0)
    onRefresh(function() step(0) end)
end

local function mediaChoices(list, kind)
    return function()
        local out = {}
        for _, name in ipairs(ns.MediaNames(list, kind)) do out[#out + 1] = { name, name } end
        return out
    end
end

---------------------------------------------------------------- pages

local function spellsPage(p)
    local note = ns.Text(p, 11)
    note:SetPoint("TOPLEFT", 0, 0)
    note:SetTextColor(0.6, 0.66, 0.72)
    note:SetText("Choose what to track. The arrows change the order.")
    for i in ipairs(ns.SPELLS) do
        local y = -20 - (i - 1) * 22
        local icon = p:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18)
        icon:SetPoint("TOPLEFT", 0, y - 1)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local function key() return ns.db.order[i] end
        local box = checkbox(p, 26, y, "", function() return ns.db.enabled[key()] end,
            function(v) ns.db.enabled[key()] = v end)
        local name = ns.Text(box, 12)
        name:SetPoint("LEFT", 21, 0)
        local function move(delta)
            local o, j = ns.db.order, i + delta
            if o[j] then
                o[i], o[j] = o[j], o[i]
                ns.RefreshOptions()
                changed()
            end
        end
        local up = ns.TextButton(p, "Up", 36, function() move(-1) end)
        up:SetPoint("TOPLEFT", 250, y)
        local down = ns.TextButton(p, "Down", 42, function() move(1) end)
        down:SetPoint("LEFT", up, "RIGHT", 4, 0)
        onRefresh(function()
            local sp = ns.byKey[key()]
            local c = RAID_CLASS_COLORS[sp.class]
            icon:SetTexture(sp.icon)
            name:SetText(sp.label)
            if c then name:SetTextColor(c.r, c.g, c.b) end
            up:SetShown(i > 1)
            down:SetShown(i < #ns.db.order)
        end)
    end
end

local function looksPage(p)
    picker(p, 0, 0, "Font", "font", mediaChoices(ns.FONTS, "font"))
    picker(p, 225, 0, "Bar texture", "texture", mediaChoices(ns.TEXTURES, "statusbar"))
    slider(p, 0, -48, "Font size", "fontSize", 8, 20, 1)
    slider(p, 225, -48, "Overall scale", "scale", 0.5, 2, 0.05, true)
    slider(p, 0, -90, "Row width", "width", 120, 400, 5)
    slider(p, 225, -90, "Row height", "rowHeight", 12, 36, 1)
    slider(p, 0, -132, "Space between rows", "spacing", 0, 10, 1)
    slider(p, 225, -132, "Space between spells", "groupGap", 0, 20, 1)
    slider(p, 0, -174, "Window background", "bgAlpha", 0, 1, 0.05, true)
    slider(p, 225, -174, "Row background", "rowAlpha", 0, 1, 0.05, true)
    slider(p, 0, -216, "Cooldown bar strength", "barAlpha", 0, 1, 0.05, true)
    slider(p, 225, -216, "Rows per column", "maxRows", 5, 40, 1)
    toggle(p, 0, -262, "Class-coloured names", "classNames")
    toggle(p, 225, -262, "Cooldown bars", "showBars")
    toggle(p, 0, -286, "Spell name above each group", "groupHeaders")
    toggle(p, 225, -286, "Title bar", "showTitle")
    toggle(p, 0, -310, "Text outline", "outline")
    toggle(p, 225, -310, "Grow upwards", "growUp")
end

local function behaviourPage(p)
    picker(p, 0, 0, "Show the tracker", "visibility", function() return ns.WHERE end)
    picker(p, 225, 0, "Announce tracked casts", "announceCasts", function()
        return { { "off", "Off" }, { "self", "Only to me" }, { "group", "To the group" } }
    end)
    toggle(p, 0, -52, "Show tracker", "shown")
    toggle(p, 225, -52, "Lock position", "locked")
    toggle(p, 0, -76, "Click through rows", "clickThrough")
    toggle(p, 225, -76, "Minimap button", "minimap")
    toggle(p, 0, -100, "Ready ones first", "readyFirst")
    toggle(p, 225, -100, "Only show used or unavailable", "hideReady")
    toggle(p, 0, -124, "Hide offline players", "hideOffline")
    toggle(p, 225, -124, "Show unconfirmed spells as ?", "showUnknown")
    toggle(p, 0, -148, "Open raid check on ready check", "readyCheck")
    toggle(p, 225, -148, "Auto-start combat log in instances", "autoCombatLog")
    toggle(p, 0, -172, "Show who a spell was used on", "showTargets")
    toggle(p, 225, -172, "Weapon oils in raid check", "trackOils")

    toggle(p, 0, -196, "List of players needing my buffs", "buffList")
    picker(p, 0, -230, "Crowd control breaks in chat", "ccBreaks", function()
        return { { "off", "Off" }, { "self", "Only to me" }, { "group", "To the group" } }
    end)
    local breaks = ns.TextButton(p, "Show breaks", 100, function() ns.ShowBreaks() end)
    breaks:SetPoint("TOPLEFT", 225, -244)
    ns.TextButton(p, "Bars and where they show", 200, function() ns.ToggleBars() end):SetPoint("TOPLEFT", 225, -196)

    local info = ns.Text(p, 11)
    info:SetPoint("TOPLEFT", 0, -286)
    info:SetWidth(430)
    info:SetWordWrap(true)
    info:SetTextColor(0.6, 0.66, 0.72)
    onRefresh(function()
        local done, total = ns.TalentProgress()
        info:SetText(string.format("Talents confirmed: %d of %d.\n\nTalent spells such as Pain Suppression, Mana Tide or Last Stand "
            .. "appear once a player has been inspected (close by, out of combat), uses the spell, or runs this addon too.", done, total))
    end)
end

-- Text field that saves when you press Enter or click elsewhere. set returns nothing.
local function field(parent, x, y, label, get, set, width)
    local text = ns.Text(parent, 11)
    text:SetPoint("TOPLEFT", x, y)
    text:SetTextColor(0.7, 0.76, 0.82)
    text:SetText(label)
    local e = ns.EditBox(parent, width or 200)
    e:SetPoint("TOPLEFT", x, y - 14)
    e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
    e:SetScript("OnEscapePressed", function() e:SetText(get()) e:ClearFocus() end)
    e:SetScript("OnEditFocusLost", function()
        local value = e:GetText():match("^%s*(.-)%s*$")
        if value ~= get() then set(value) end
        e:SetText(get())
    end)
    onRefresh(function() e:SetText(get()) end)
end

local function groupPage(p)
    local function heading(y, text)
        local fs = ns.Text(p, 12)
        fs:SetPoint("TOPLEFT", 0, y)
        fs:SetTextColor(0.31, 0.76, 0.97)
        fs:SetText(text)
    end
    -- Every list works the same way: separated by commas.
    local function list(y, label, key, lower)
        field(p, 0, y, label, function() return ns.set[key] end, function(v)
            ns.set[key] = table.concat(ns.SplitList(lower and v:lower() or v), ", ")
            ns.RefreshOptions()
        end, 425)
    end

    heading(0, "Invite by keyword")
    toggle(p, 0, -18, "Auto-invite on keyword", "autoInvite")
    toggle(p, 225, -18, "Only guild members", "inviteGuildOnly")
    toggle(p, 0, -40, "Listen to whispers", "inviteWhisper")
    toggle(p, 225, -40, "Listen to guild chat", "inviteGuild")
    toggle(p, 0, -62, "Listen to officer chat", "inviteOfficer")
    toggle(p, 225, -62, "Listen to say and yell", "inviteSay")
    list(-88, "Keywords, separated by commas (inv, invite me)", "inviteWords", true)
    list(-128, "Other channels, separated by commas (trade, lookingforgroup)", "inviteChannels")
    local now = ns.Text(p, 11)
    now:SetPoint("TOPLEFT", 0, -168)
    now:SetWidth(425)
    now:SetWordWrap(true)
    local shown
    local function preview()
        local where = {}
        for _, c in ipairs({ { "inviteWhisper", "whispers" }, { "inviteGuild", "guild" }, { "inviteOfficer", "officer" }, { "inviteSay", "say and yell" } }) do
            if ns.set[c[1]] then where[#where + 1] = c[2] end
        end
        for _, name in ipairs(ns.SplitList(ns.set.inviteChannels)) do where[#where + 1] = name end
        local words = {}
        for i, word in ipairs(ns.SplitList(ns.set.inviteWords)) do words[i] = "|cffffffff[" .. word .. "]|r" end
        local text
        if not ns.set.autoInvite then text = "|cff999999Off: nobody is invited by keyword.|r"
        elseif #words == 0 then text = "|cfff26666No keywords, so nobody is invited.|r"
        elseif #where == 0 then text = "|cfff26666No chat selected, so nobody is invited.|r"
        else text = "|cff66d973On:|r " .. table.concat(words, " ") .. " in " .. table.concat(where, ", ") .. ". The whole message has to match." end
        if text ~= shown then shown = text now:SetText(text) end
    end
    onRefresh(preview)
    p:SetScript("OnUpdate", preview) -- the checkboxes above change it too

    heading(-206, "Invite a list")
    picker(p, 0, -222, "Guild invite for", "inviteRank", ns.GuildRanks)
    ns.TextButton(p, "Invite guild now", 200, function() ns.InviteGuild() end):SetPoint("TOPLEFT", 225, -236)
    ns.TextButton(p, "Raid-Helper or names, separated by commas", 425, function() ns.ShowImport() end):SetPoint("TOPLEFT", 0, -262)

    heading(-296, "Give assist automatically")
    toggle(p, 0, -326, "By guild rank", "autoAssist")
    picker(p, 225, -312, "Assist for", "assistRank", ns.GuildRanks)
    list(-356, "Always these players, separated by commas (guild or not)", "assistNames")

    local info = ns.Text(p, 11)
    info:SetPoint("TOPLEFT", 0, -398)
    info:SetWidth(430)
    info:SetWordWrap(true)
    info:SetTextColor(0.6, 0.66, 0.72)
    info:SetText("Inviting needs leader or assistant, giving assist needs leader. Assist is given once per raid, so you can take it away again.")
end

local function raidPage(p)
    local function heading(y, text)
        local fs = ns.Text(p, 12)
        fs:SetPoint("TOPLEFT", 0, y)
        fs:SetTextColor(0.31, 0.76, 0.97)
        fs:SetText(text)
    end
    local function open(x, y, label, fn) ns.TextButton(p, label, 200, fn):SetPoint("TOPLEFT", x, y) end
    heading(0, "Windows")
    open(0, -20, "Assignments", function() ns.ShowAssign() end)
    open(225, -20, "Raid marks", function() ns.ShowMarks() end)
    open(0, -46, "Loot history", function() ns.ShowLoot() end)
    open(225, -46, "Who pulled last", function() ns.SayPull() end)

    heading(-84, "Marks")
    toggle(p, 0, -104, "Keep the fixed marks on players", "markKeep")
    toggle(p, 225, -104, "Mark mobs I point at", "markHover")
    toggle(p, 225, -126, "Mark packs automatically", "markPacks")
    toggle(p, 225, -148, "Point with key to pick a pack", "markSweep")
    toggle(p, 0, -126, "Show marks bar", "markBar")
    picker(p, 0, -150, "While holding", "markKey", function() return { { "ALT", "Alt" }, { "CTRL", "Ctrl" }, { "SHIFT", "Shift" } } end)
    field(p, 0, -190, "Kill order, separated by commas (skull, cross, moon)", function() return ns.set.markOrder end, function(v)
        ns.set.markOrder = table.concat(ns.SplitList(v:lower()), ", ")
        ns.RefreshOptions()
    end, 425)

    heading(-240, "Pulls and loot")
    picker(p, 0, -258, "Who pulled the boss", "pullAnnounce", function()
        return { { "off", "Off" }, { "self", "Only to me" }, { "group", "To the group" } }
    end)
    toggle(p, 225, -260, "Save epic loot in raids", "lootLog")
    toggle(p, 225, -282, "Best for whom, on item tooltips", "lootTooltip")

    heading(-322, "Rebuild the raid")
    open(0, -342, "Disband", function() ns.Disband() end)
    open(225, -342, "Reinvite", function() ns.Reinvite() end)
    local info = ns.Text(p, 11)
    info:SetPoint("TOPLEFT", 0, -372)
    info:SetWidth(430)
    info:SetWordWrap(true)
    info:SetTextColor(0.6, 0.66, 0.72)
    info:SetText("Disband saves the raid, asks once more and removes everyone. Reinvite brings the same players back into their groups.")
end

local STYLES = { { "text", "Full text" }, { "short", "Single letter" }, { "icon", "Icons" } }
local function menuPage(p)
    local function label(x, y, text, blue)
        local fs = ns.Text(p, blue and 12 or 11)
        fs:SetPoint("TOPLEFT", x, y)
        if blue then fs:SetTextColor(0.31, 0.76, 0.97) else fs:SetTextColor(0.7, 0.76, 0.82) end
        fs:SetText(text)
    end
    picker(p, 0, 0, "Menu in the window", "menuStyle", function() return STYLES end)

    label(0, -48, "Quick bar", true)
    toggle(p, 0, -66, "Show quick bar", "barShown")
    toggle(p, 225, -66, "Lock position", "barLocked")
    picker(p, 0, -94, "Buttons", "barStyle", function() return STYLES end)
    picker(p, 225, -94, "Direction", "barLayout", function() return { { "row", "Horizontal" }, { "col", "Vertical" } } end)
    slider(p, 0, -138, "Button size", "barSize", 18, 44, 2)
    slider(p, 225, -138, "Background", "barBgAlpha", 0, 1, 0.05, true)

    label(0, -184, "Buttons", true)
    label(0, -202, "On quick bar")
    label(110, -202, "Text")
    label(256, -202, "Letter")
    label(312, -202, "Order")
    for i in ipairs(ns.PAGES) do
        local y = -218 - (i - 1) * 24
        local function page() return ns.PageOrder()[i] end
        local box = checkbox(p, 0, y, "", function() return ns.db.barButtons[page().key] ~= false end,
            function(v) ns.db.barButtons[page().key] = v end)
        box:SetWidth(100)
        local name = ns.Text(box, 12)
        name:SetPoint("LEFT", 21, 0)
        onRefresh(function() name:SetText(page().label) end)
        local function text(x, width, what, limit)
            local e = ns.EditBox(p, width)
            e:SetPoint("TOPLEFT", x, y)
            e:SetMaxLetters(limit)
            e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
            e:SetScript("OnEscapePressed", function() e:SetText(ns.PageText(page(), what)) e:ClearFocus() end)
            e:SetScript("OnEditFocusLost", function()
                ns.SetPageText(page(), what, e:GetText():match("^%s*(.-)%s*$"))
                e:SetText(ns.PageText(page(), what))
                changed()
            end)
            onRefresh(function() e:SetText(ns.PageText(page(), what)) end)
        end
        text(110, 136, "label", 12)
        text(256, 44, "short", 2)
        local function move(delta) ns.MovePage(i, delta) ns.RefreshOptions() changed() end
        local up = ns.TextButton(p, "Up", 40, function() move(-1) end)
        up:SetPoint("TOPLEFT", 312, y)
        up:SetShown(i > 1)
        local down = ns.TextButton(p, "Down", 46, function() move(1) end)
        down:SetPoint("TOPLEFT", 356, y)
        down:SetShown(i < #ns.PAGES)
    end
    label(0, -438, "Empty a field to get the standard text back. Drag the bar to move it.")
end

---------------------------------------------------------------- window

local function selectTab(index)
    for i, page in ipairs(pages) do
        page:SetShown(i == index)
        tabs[i].text:SetTextColor(i == index and 0.31 or 0.8, i == index and 0.76 or 0.8, i == index and 0.97 or 0.8)
    end
end

local function create()
    win = ns.Window("CrusaderRaidToolsOptions", "Options", 480, 530)
    for i, def in ipairs({ { "Spells", spellsPage }, { "Look", looksPage }, { "Behaviour", behaviourPage }, { "Group", groupPage }, { "Raid", raidPage }, { "Menu", menuPage } }) do
        local page = CreateFrame("Frame", nil, win)
        page:SetPoint("TOPLEFT", 20, -66)
        page:SetPoint("BOTTOMRIGHT", -20, 10)
        pages[i] = page
        tabs[i] = ns.TextButton(win, def[1], 56, function() selectTab(i) end)
        tabs[i]:SetPoint("TOPLEFT", 20 + (i - 1) * 60, -34)
        def[2](page)
    end
    local test = ns.TextButton(win, "Test mode", 80, function() SlashCmdList["CRUSADERRAIDTOOLS"]("test") end)
    test:SetPoint("TOPRIGHT", -20, -34)
    selectTab(1)
end

function ns.RefreshOptions()
    for _, fn in ipairs(refreshers) do fn() end
end

function ns.ToggleOptions()
    if not win then create() win:Show() return end
    if win:IsShown() then win:Hide() return end
    ns.RefreshOptions()
    win:Show()
end
