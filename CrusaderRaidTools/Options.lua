-- Options window. Every change is applied to the tracker straight away.
local _, ns = ...

local win, pages, tabs = nil, {}, {}
local refreshers = {}

local function changed()
    ns.PanelsEdited()
    ns.RefreshTracker()
    ns.RefreshMana()
    ns.RefreshBar()
    ns.RefreshHub()
    ns.marks.RefreshBar()
    ns.RefreshBuffs()
    ns.RefreshBars()
    ns.ApplyLootWindow()
    ns.LootChanged()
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

-- Every window has the same pages, so the settings of each one differ only by a prefix: width, manaWidth, buffWidth.
function ns.OptionKey(prefix, name)
    return prefix == "" and name or prefix .. name:sub(1, 1):upper() .. name:sub(2)
end

local function looksPage(prefix)
    return function(p)
        local y = 0
        -- Two columns; settings this window does not have are left out.
        local function flow(height, items, make)
            local n = 0
            for _, item in ipairs(items) do
                local key = ns.OptionKey(prefix, item[2])
                if ns.DEFAULTS[key] ~= nil then
                    make(n % 2 * 225, y - math.floor(n / 2) * height, item, key)
                    n = n + 1
                end
            end
            y = y - math.ceil(n / 2) * height
        end
        flow(48, { { "Font", "font", ns.FONTS, "font" }, { "Bar texture", "texture", ns.TEXTURES, "statusbar" } },
            function(x, at, item, key) picker(p, x, at, item[1], key, mediaChoices(item[3], item[4])) end)
        flow(42, {
            { "Font size", "fontSize", 8, 20, 1 }, { "Overall scale", "scale", 0.5, 2, 0.05, true },
            { "Row width", "width", 120, 400, 5 }, { "Row height", "rowHeight", 12, 36, 1 },
            { "Space between rows", "spacing", 0, 10, 1 }, { "Space between spells", "groupGap", 0, 20, 1 },
            { "Window background", "bgAlpha", 0, 1, 0.05, true }, { "Row background", "rowAlpha", 0, 1, 0.05, true },
            { "Bar strength", "barAlpha", 0, 1, 0.05, true }, { prefix == "buff" and "Most rows" or "Rows per column", "maxRows", 5, 40, 1 },
        }, function(x, at, item, key) slider(p, x, at, item[1], key, item[3], item[4], item[5], item[6]) end)
        y = y - 4
        flow(24, {
            { "Class-coloured names", "classNames" }, { "Bars", "showBars" }, { "Spell name above each group", "groupHeaders" },
            { "Title bar", "showTitle" }, { "Text outline", "outline" }, { "Grow upwards", "growUp" },
        }, function(x, at, item, key) toggle(p, x, at, item[1], key) end)
    end
end

-- The same first rows for every window.
local function windowRows(p, on, where, locked, clickThrough)
    toggle(p, 0, 0, "Show this window", on)
    toggle(p, 0, -24, "Lock position", locked)
    picker(p, 225, 0, "Where it shows", where, function() return ns.WHERE end)
    if clickThrough then toggle(p, 0, -48, "Click through rows", clickThrough) end
end

local function hint(p, y, text)
    local fs = ns.Text(p, 11)
    fs:SetPoint("TOPLEFT", 0, y)
    fs:SetWidth(430)
    fs:SetWordWrap(true)
    fs:SetTextColor(0.6, 0.66, 0.72)
    fs:SetText(text)
    return fs
end

local function heading(p, y, text)
    local fs = ns.Text(p, 12)
    fs:SetPoint("TOPLEFT", 0, y)
    fs:SetTextColor(0.31, 0.76, 0.97)
    fs:SetText(text)
end

local function cooldownBehaviour(p)
    windowRows(p, "shown", "visibility", "locked", "clickThrough")
    toggle(p, 0, -84, "Ready ones first", "readyFirst")
    toggle(p, 225, -84, "Only show used or unavailable", "hideReady")
    toggle(p, 0, -108, "Hide offline players", "hideOffline")
    toggle(p, 225, -108, "Show unconfirmed spells as ?", "showUnknown")
    toggle(p, 0, -132, "Show who a spell was used on", "showTargets")
    local info = hint(p, -172, "")
    onRefresh(function()
        local done, total = ns.TalentProgress()
        info:SetText(string.format("Talents confirmed: %d of %d.\n\nTalent spells such as Pain Suppression, Mana Tide or Last Stand "
            .. "appear once a player has been inspected (close by, out of combat), uses the spell, or runs this addon too.", done, total))
    end)
end

-- Which kinds of players, then your own choice per player.
local function manaPlayers(p)
    heading(p, 0, "Watch these")
    for i, def in ipairs(ns.MANA_KINDS) do
        toggle(p, (i - 1) % 2 * 225, -20 - math.floor((i - 1) / 2) * 22, def.label, def.key)
    end
    heading(p, -120, "Or choose per player")
    hint(p, -138, "Click a name: auto (as chosen above), always, never. It is remembered for the next raid.")
    local buttons = {}
    local empty = hint(p, -170, "")
    local function draw()
        local list = {}
        for _, m in ipairs(ns.roster) do if not ns.NO_MANA[m.class] then list[#list + 1] = m end end
        table.sort(list, function(a, b)
            if a.class ~= b.class then return a.class < b.class end
            return a.name < b.name
        end)
        empty:SetText(#list == 0 and "Nobody with mana in your group." or "")
        for i = 1, math.max(#list, #buttons) do
            local m, b = list[i], buttons[i]
            if m and not b then
                b = ns.TextButton(p, "", 142, function(self)
                    ns.NextManaWatch(self.m)
                    draw()
                end)
                buttons[i] = b
                b:SetHeight(18)
                b:SetPoint("TOPLEFT", (i - 1) % 3 * 146, -160 - math.floor((i - 1) / 3) * 20)
                b.text:ClearAllPoints()
                b.text:SetPoint("LEFT", 5, 0)
                b.text:SetWidth(84)
                b.text:SetJustifyH("LEFT")
                b.state = ns.Text(b, 10, "RIGHT")
                b.state:SetPoint("RIGHT", -5, 0)
            end
            b:SetShown(m ~= nil)
            b.m = m
            if m then
                local own, on = ns.db.manaWatch[m.name], ns.ManaWatched(m)
                local c = RAID_CLASS_COLORS[m.class] or { r = 1, g = 1, b = 1 }
                b.text:SetText(m.name)
                b.text:SetTextColor(c.r, c.g, c.b)
                b.text:SetAlpha(on and 1 or 0.45)
                b.state:SetText(own == nil and (on and "auto: on" or "auto: off") or own and "always" or "never")
                if own == nil then b.state:SetTextColor(0.6, 0.66, 0.72) elseif own then b.state:SetTextColor(0.4, 0.85, 0.45) else b.state:SetTextColor(0.95, 0.4, 0.4) end
            end
        end
    end
    ns.TextButton(p, "All back to auto", 110, function() wipe(ns.db.manaWatch) ns.RefreshMana() draw() end):SetPoint("BOTTOMLEFT", 0, 4)
    onRefresh(draw)
    ns.Every(function() if p:IsVisible() then draw() end end)
end

local function manaBehaviour(p)
    windowRows(p, "manaShown", "manaWhere", "manaLocked", "manaClickThrough")
    toggle(p, 0, -84, "Lowest mana first", "manaLowFirst")
    toggle(p, 225, -84, "Hide offline players", "manaHideOffline")
    toggle(p, 0, -108, "Hide dead players", "manaHideDead")
    toggle(p, 225, -108, "Show Innervate and drinking", "manaStatus")
    picker(p, 0, -144, "Display", "manaDisplay", function() return { { "bars_text", "Bars with numbers" }, { "bars", "Bars only" }, { "text", "Numbers only" } } end)
    picker(p, 225, -144, "Numbers as", "manaText", function() return { { "percent", "Percent" }, { "amount", "Amount" }, { "both", "Both" } } end)
    picker(p, 0, -192, "Bar colour", "manaBarColor", function() return { { "mana", "Blue" }, { "class", "Class colour" }, { "level", "By mana level" } } end)
    slider(p, 225, -192, "Red at or below", "manaLow", 0.05, 0.75, 0.05, true)
    toggle(p, 0, -242, "Show class icons", "manaShowIcons")
    hint(p, -270, "The title shows the average of everybody watched who is alive. Shift-click a row to tell the group, shift-right-click to stop watching that player.")
end

local function buffChoice(p)
    heading(p, 0, "Show these buffs")
    local list = ns.ClassBuffs()
    if #list == 0 then hint(p, -22, "Your class has no buffs to give to others.") end
    for i, c in ipairs(list) do
        checkbox(p, (i - 1) % 2 * 225, -22 - math.floor((i - 1) / 2) * 24, c.buff.label .. (c.extra and " (optional)" or ""),
            function() return ns.BuffWanted(c) end,
            function(on) ns.WantBuff(c, on) ns.RefreshOptions() end)
    end
    local _, class = UnitClass("player")
    if class ~= "PALADIN" then return end
    heading(p, -84, "Blessings")
    toggle(p, 0, -104, "Follow the assignments", "buffPally")
    ns.TextButton(p, "Open blessing assignments", 200, function() ns.ShowBlessings() end):SetPoint("TOPLEFT", 225, -104)
    hint(p, -132, "Only the blessings assigned to you are listed, from the Blessings page or PallyPower. Without assignments the list suggests one per player.")
end

local function buffBehaviour(p)
    windowRows(p, "buffList", "buffWhere", "buffLocked")
    toggle(p, 0, -84, "Hide players out of range", "buffHideFar")
    slider(p, 225, -84, "Minutes left before it is listed", "buffSoon", 1, 10, 1)
    hint(p, -132, "The game does not allow click-casting changes in combat, so the list hides during fights and changes here apply afterwards.")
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
        ns.RefreshRolls()
    end)
    onRefresh(function() e:SetText(get()) end)
end

local function groupPage(p)
    local function heading_(y, text) heading(p, y, text) end
    -- Every list works the same way: separated by commas.
    local function list(y, label, key, lower)
        field(p, 0, y, label, function() return ns.set[key] end, function(v)
            ns.set[key] = table.concat(ns.SplitList(lower and v:lower() or v), ", ")
            ns.RefreshOptions()
        end, 425)
    end

    heading_(0, "Invite by keyword")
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

    heading_(-206, "Invite a list")
    picker(p, 0, -222, "Guild invite for", "inviteRank", ns.GuildRanks)
    ns.TextButton(p, "Invite guild now", 200, function() ns.InviteGuild() end):SetPoint("TOPLEFT", 225, -236)
    ns.TextButton(p, "Raid-Helper or names, separated by commas", 425, function() ns.ShowImport() end):SetPoint("TOPLEFT", 0, -262)

    heading_(-296, "Give assist automatically")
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
    local TO = function() return { { "off", "Off" }, { "self", "Only to me" }, { "group", "To the group" } } end
    heading(p, 0, "Chat messages")
    picker(p, 0, -20, "Tracked spells used", "announceCasts", TO)
    picker(p, 225, -20, "Crowd control broken", "ccBreaks", TO)
    picker(p, 0, -62, "Who pulled the boss", "pullAnnounce", TO)

    heading(p, -112, "Raid check")
    toggle(p, 0, -132, "Open on a ready check", "readyCheck")
    toggle(p, 225, -132, "Include weapon oils", "trackOils")

    heading(p, -166, "Combat log")
    toggle(p, 0, -186, "Start the combat log in instances", "autoCombatLog")

    heading(p, -242, "Marks")
    picker(p, 0, -262, "Key for pointing at mobs", "markKey", function() return { { "ALT", "Alt" }, { "CTRL", "Ctrl" }, { "SHIFT", "Shift" } } end)
    local more = hint(p, -270, "Players, kill order, packs and automatic marking are set on the Marks page.")
    more:SetPoint("TOPLEFT", 225, -264)
    more:SetWidth(205)

    heading(p, -312, "Rebuild the raid")
    ns.TextButton(p, "Disband", 200, function() ns.Disband() end):SetPoint("TOPLEFT", 0, -332)
    ns.TextButton(p, "Reinvite", 200, function() ns.Reinvite() end):SetPoint("TOPLEFT", 225, -332)
    hint(p, -362, "Disband saves the raid, asks once more and removes everyone. Reinvite brings the same players back into their groups.")
end

local function choices(...)
    local out = {}
    for i, v in ipairs({ ... }) do out[i] = { v, tostring(v) } end
    return function() return out end
end

local function lootWindowPage(p)
    heading(p, 0, "Loot window")
    toggle(p, 0, -20, "Use this addon's loot window", "lootWindow")
    toggle(p, 225, -20, "Post boss loot when I open it", "lootAnnounce")
    slider(p, 0, -50, "Scale", "lootScale", 0.6, 1.6, 0.05, true)
    field(p, 0, -92, "Disenchanter, for the DE button", function() return ns.set.lootDE end, function(v) ns.set.lootDE = v end)
    field(p, 225, -92, "Banker, for the Bank button", function() return ns.set.lootBank end, function(v) ns.set.lootBank = v end)
    hint(p, -138, "The window opens at the mouse if the game option for that is on; otherwise drag it by its title. Switch it off if another addon shows the loot.")
    heading(p, -186, "History")
    toggle(p, 0, -206, "Save epic loot in raids", "lootLog")
    toggle(p, 225, -206, "Best for whom, on item tooltips", "lootTooltip")
    toggle(p, 0, -230, "Follow items I trade away", "lootTrade")
    toggle(p, 225, -230, "Count from zero after each raid", "rollReset")
    ns.TextButton(p, "Start fresh now", 200, function() ns.ResetNight() end):SetPoint("TOPLEFT", 0, -260)
    ns.TextButton(p, "Resume the last raid", 200, function() ns.ResumeNight() end):SetPoint("TOPLEFT", 225, -260)
    hint(p, -290, "A raid is over when you have left the group for 10 seconds. After Disband and Reinvite it continues by itself; "
        .. "after any other break press Resume. The history itself is never cleared.")
    heading(p, -342, "Confirm with a second click")
    checkbox(p, 0, -362, "All windows",
        function() return ns.set.lootConfirmLoot and ns.set.lootConfirmDist and ns.set.lootConfirmDelete end,
        function(v)
            ns.set.lootConfirmLoot, ns.set.lootConfirmDist, ns.set.lootConfirmDelete = v, v, v
            ns.RefreshOptions()
        end)
    toggle(p, 225, -362, "Loot window (DE / Bank)", "lootConfirmLoot")
    toggle(p, 0, -386, "Distribution (Give / DE / Bank)", "lootConfirmDist")
    toggle(p, 225, -386, "Loot history (delete entry)", "lootConfirmDelete")
end

local function masterPage(p)
    heading(p, 0, "Inside raid instances")
    toggle(p, 0, -20, "Set master loot by itself", "lootAutoML")
    field(p, 0, -50, "Master looter (empty: you)", function() return ns.set.lootML end, function(v) ns.set.lootML = v end)
    picker(p, 225, -50, "Hand out items from", "lootThreshold", function() return { { 0, "Leave as it is" }, { 2, "Uncommon" }, { 3, "Rare" }, { 4, "Epic" } } end)
    hint(p, -96, "Works for the raid leader, once when you enter each raid. If master loot is already on, or you change it later, it is left alone.")
end

local function rollPage(p)
    heading(p, 0, "Rolling")
    slider(p, 0, -20, "Seconds to roll", "rollSeconds", 5, 120, 5)
    picker(p, 225, -20, "Who can start a roll", "rollWho", function() return { { "ml", "Master looter" }, { "assist", "Leader and assistants" } } end)
    picker(p, 0, -64, "Main spec dice", "rollMS", choices(100, 1000))
    picker(p, 225, -64, "Off-spec dice", "rollOS", choices(99, 98, 50))
    toggle(p, 0, -110, "Allow off-spec rolls", "rollAllowOS")
    toggle(p, 225, -110, "Roll ties again by itself", "rollTies")
    toggle(p, 0, -132, "Announce as raid warning", "rollWarning")
    toggle(p, 225, -132, "Count down 3, 2, 1", "rollCount")
    toggle(p, 0, -154, "Roll window when others start one", "rollPopup")
    heading(p, -188, "Items won earlier this raid")
    toggle(p, 0, -208, "Fewer main wins go first", "rollPlusMS")
    toggle(p, 225, -208, "Fewer off-spec wins go first", "rollPlusOS")
    toggle(p, 0, -230, "Reserved items count as main wins", "rollCountSR")
    hint(p, -254, "What everybody won is always shown next to the rolls. These options decide whether it also changes who wins: "
        .. "+1 for main spec, and the same separately among off-spec rolls. Reserved rolls are never affected.")
    heading(p, -306, "Loot council")
    toggle(p, 0, -326, "Leader and assistants can vote", "rollCouncil")
    hint(p, -350, "They see the same window with a Vote button if they have this addon. Votes are advice: the game only lets the master looter give the item.")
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
    toggle(p, 225, -14, "Minimap button", "minimap")
    ns.TextButton(p, "All bars: on, off and where", 200, function() ns.ToggleBars() end):SetPoint("TOPLEFT", 225, -42)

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
    label(0, -222 - #ns.PAGES * 24, "Empty a field to get the standard text back. Drag the bar to move it.")
end

---------------------------------------------------------------- window

-- Cooldowns, Mana and Buffs each have the same kind of pages: what is listed, how it looks, how it behaves.
local TABS = {
    { key = "cooldowns", label = "Cooldowns", width = 70, { "Spells", spellsPage }, { "Look", looksPage("") }, { "Behaviour", cooldownBehaviour } },
    { key = "mana", label = "Mana", width = 46, { "Players", manaPlayers }, { "Look", looksPage("mana") }, { "Behaviour", manaBehaviour } },
    { key = "buffs", label = "Buffs", width = 46, { "Buffs shown", buffChoice }, { "Look", looksPage("buff") }, { "Behaviour", buffBehaviour } },
    { key = "invites", label = "Invites", width = 50, { "Invites", groupPage } },
    { key = "raid", label = "Raid", width = 42, { "Raid", raidPage } },
    { key = "loot", label = "Loot", width = 42, { "Rolls", rollPage }, { "Loot window", lootWindowPage }, { "Master loot", masterPage } },
    { key = "menu", label = "Menu & bars", width = 78, { "Menu", menuPage } },
}
local current = 1

local function selectTab(index, sub)
    current = index
    local function light(b, on) b.text:SetTextColor(on and 0.31 or 0.8, on and 0.76 or 0.8, on and 0.97 or 0.8) end
    for i, tab in ipairs(TABS) do
        light(tabs[i], i == index)
        if i == index then tab.sub = sub or tab.sub or 1 end
        for j, page in ipairs(pages[i]) do
            page:SetShown(i == index and j == tab.sub)
            if page.button then
                page.button:SetShown(i == index)
                light(page.button, j == tab.sub)
            end
        end
    end
end

local function create()
    win = ns.Window("CrusaderRaidToolsOptions", "Options", 530, 600)
    local x = 20
    for i, tab in ipairs(TABS) do
        tabs[i] = ns.TextButton(win, tab.label, tab.width, function() selectTab(i) end)
        tabs[i]:SetPoint("TOPLEFT", x, -34)
        x = x + tab.width + 4
        pages[i] = {}
        for j, def in ipairs(tab) do
            local page = CreateFrame("Frame", nil, win)
            page:SetPoint("TOPLEFT", 20, #tab > 1 and -92 or -68)
            page:SetPoint("BOTTOMRIGHT", -20, 10)
            pages[i][j] = page
            if #tab > 1 then
                page.button = ns.TextButton(win, def[1], 80, function() selectTab(i, j) end)
                page.button:SetPoint("TOPLEFT", 20 + (j - 1) * 84, -60)
                page.button:SetHeight(18)
            end
            def[2](page)
        end
    end
    local test = ns.TextButton(win, "Test mode", 62, function() SlashCmdList["CRUSADERRAIDTOOLS"]("test") end)
    test:SetPoint("TOPRIGHT", -20, -34)
    selectTab(1)
end

-- Opens the options on one tab; a second time closes them.
function ns.OpenOptions(key)
    if not win then create() end
    local at = 1
    for i, tab in ipairs(TABS) do if tab.key == key then at = i end end
    if win:IsShown() and current == at then win:Hide() return end
    selectTab(at)
    ns.RefreshOptions()
    win:Show()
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
