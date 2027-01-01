-- Options window. Every change is applied to the tracker straight away.
local _, ns = ...
ns.Feature()

local win
local refreshers = {}

local function changed()
    ns.SyncLook()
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
    ns.RefreshSummon()
    ns.RefreshAuditDetails()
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

-- Two columns of settings from y down; those this window does not have are left out. Returns the next free y.
local function flow(p, prefix, y, height, items, make)
    local n = 0
    for _, item in ipairs(items) do
        local key = ns.OptionKey(prefix, item[2])
        if ns.DEFAULTS[key] ~= nil then
            make(p, n % 2 * 225, y - math.floor(n / 2) * height, item, key)
            n = n + 1
        end
    end
    return y - math.ceil(n / 2) * height
end
local function flowSlider(p, x, y, item, key) slider(p, x, y, item[1], key, item[3], item[4], item[5], item[6]) end
local function flowToggle(p, x, y, item, key) toggle(p, x, y, item[1], key) end

-- What ns.LOOK lists: for all windows (prefix "look") or for one with a look of its own.
local function textLook(p, prefix, y)
    y = flow(p, prefix, y, 48, { { "Font", "font", ns.FONTS, "font" }, { "Bar texture", "texture", ns.TEXTURES, "statusbar" } },
        function(_, x, at, item, key) picker(p, x, at, item[1], key, mediaChoices(item[3], item[4])) end)
    y = flow(p, prefix, y, 42, { { "Font size", "fontSize", 8, 20, 1 } }, flowSlider)
    return flow(p, prefix, y, 24, { { "Class-coloured names", "classNames" }, { "Text outline", "outline" } }, flowToggle)
end

local function sharedLookPage(p)
    heading(p, 0, "For Cooldowns, Mana, My buffs and the loot window")
    local y = textLook(p, "look", -22)
    heading(p, y - 16, "Windows with a look of their own")
    for i, w in ipairs({ { "", "Cooldowns" }, { "mana", "Mana" }, { "buff", "My buffs" }, { "loot", "Loot" } }) do
        local key = ns.OptionKey(w[1], "ownLook")
        checkbox(p, (i - 1) * 115, y - 36, w[2], function() return ns.set[key] end, function(v) ns.set[key] = v ns.SyncLook() ns.RefreshOptions() end)
            :SetWidth(110)
    end
    hint(p, y - 64, "A ticked window ignores the settings above; set it on its own Look page. Sizes, backgrounds and bar strength are always set per window there.")
end

local function looksPage(prefix)
    return function(p)
        local y = flow(p, prefix, 0, 42, {
            { "Overall scale", "scale", 0.5, 2, 0.05, true }, { prefix == "buff" and "Most rows" or "Rows per column", "maxRows", 5, 40, 1 },
            { prefix == "loot" and "Width" or "Row width", "width", prefix == "loot" and 220 or 120, prefix == "loot" and 450 or 400, 5 },
            { "Row height", "rowHeight", prefix == "loot" and 20 or 12, prefix == "loot" and 48 or 36, 1 },
            { "Space between rows", "spacing", 0, 10, 1 }, { "Space between spells", "groupGap", 0, 20, 1 },
            { "Window background", "bgAlpha", 0, 1, 0.05, true }, { "Row background", "rowAlpha", 0, 1, 0.05, true },
            { "Bar strength", "barAlpha", 0, 1, 0.05, true },
        }, flowSlider)
        y = flow(p, prefix, y - 2, 24, {
            { "Bars", "showBars" }, { "Spell name above each group", "groupHeaders" }, { "Title bar", "showTitle" }, { "Grow upwards", "growUp" },
            { "Quality colour on the left", "qualityBar" }, { "Reserves and hints under the name", "notes" },
        }, flowToggle) - 8
        local own = ns.OptionKey(prefix, "ownLook")
        checkbox(p, 0, y, "Own font, texture and names", function() return ns.set[own] end, function(v) ns.set[own] = v ns.SyncLook() ns.RefreshOptions() end)
        local note = hint(p, y - 26, "Off: this window follows the Shared look page.")
        local box = CreateFrame("Frame", nil, p)
        box:SetPoint("TOPLEFT", 0, y - 28)
        box:SetSize(480, 120)
        textLook(box, prefix, 0)
        onRefresh(function()
            box:SetShown(ns.set[own] and true or false)
            note:SetShown(not ns.set[own])
        end)
    end
end

-- The same first rows for every window.
local function windowRows(p, on, where, locked, clickThrough)
    toggle(p, 0, 0, "Show this window", on)
    toggle(p, 0, -24, "Lock position", locked)
    picker(p, 225, 0, "Where it shows", where, function() return ns.WHERE end)
    if clickThrough then toggle(p, 0, -48, "Click through rows", clickThrough) end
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
    hint(p, -138, "Click a name: auto (as chosen above), always or never. It is remembered.")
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

local function summonRequests(p)
    heading(p, 0, "Who gets on the list")
    toggle(p, 0, -20, "Collect summon requests", "summonOn")
    toggle(p, 225, -20, "Open the page on a request", "summonPopup")
    toggle(p, 0, -44, "Also listen to whispers", "summonWhispers")
    field(p, 0, -74, "Keywords, separated by commas (123, summon)", function() return ns.set.summonWords end, function(v)
        ns.set.summonWords = table.concat(ns.SplitList(v:lower()), ", ")
    end, 425)
    hint(p, -114, "Only players of your group count. A keyword has to stand alone: 123 pls works, 1234 does not. The page never opens in a fight or in place of another page; then you get a line in your chat.")
    heading(p, -170, "Who leaves the list by himself")
    picker(p, 0, -190, "Closer than", "summonRange", function() return { { 30, "30 yards" }, { 50, "50 yards" }, { 0, "Nobody" } } end)
    hint(p, -236, "Players who left the group are dropped as well, and everybody after an hour.")
    ns.TextButton(p, "Open the summon list", 200, function() ns.ShowSummon() end):SetPoint("TOPLEFT", 0, -276)
    hint(p, -308, "Only warlocks collect requests. Summoning still needs a soul shard and two helpers.")
end

local function summonMessages(p)
    heading(p, 0, "When my ritual starts, tell")
    toggle(p, 0, -20, "The player, by whisper", "summonAnnounceWhisper")
    toggle(p, 225, -20, "The raid or party", "summonAnnounceRaid")
    toggle(p, 0, -44, "Everybody near, with say", "summonAnnounceSay")
    toggle(p, 225, -44, "Everybody around, with yell", "summonAnnounceYell")
    local function text(y, label, key)
        field(p, 0, y, label, function() return ns.set[key] end, function(v) ns.set[key] = v ~= "" and v or ns.DEFAULTS[key] end, 425)
    end
    text(-78, "Text for raid, say and yell (%s is the name of the player)", "summonText")
    text(-120, "Text of the whisper", "summonWhisperText")
    hint(p, -164, "Each ritual is announced once. Empty a text to get the standard one back.")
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
end

local function auditPage(p)
    heading(p, 0, "What to post and whisper")
    for i, k in ipairs(ns.audit.KINDS) do toggle(p, (i - 1) % 2 * 225, -20 - math.floor((i - 1) / 2) * 24, k.long, k.key) end
    hint(p, -72, "Every problem is named with its slot, for example: chest: Bold Living Ruby (wrong stats). The verdict on a player is never posted.")
    heading(p, -116, "Where")
    picker(p, 0, -136, "Post to", "auditPostTo", ns.audit.Targets)
    hint(p, -182, "Your own channels are in the list while you are in them. For those the game wants a click per line, so the button then counts the lines that are left.")
    ns.TextButton(p, "Open the audit", 200, function() ns.ShowAudit() end):SetPoint("TOPLEFT", 0, -232)
    hint(p, -264, "The same choices are at the bottom of the Audit page.")
end

local function choices(...)
    local out = {}
    for i, v in ipairs({ ... }) do out[i] = { v, tostring(v) } end
    return function() return out end
end

local function handOutPage(p)
    heading(p, 0, "Set master loot by itself, as raid leader")
    toggle(p, 0, -20, "When I enter a raid", "lootAutoML")
    toggle(p, 225, -20, "When I target a raid boss", "lootBossML")
    field(p, 0, -50, "Master looter (empty: you)", function() return ns.set.lootML end, function(v) ns.set.lootML = v end)
    picker(p, 225, -50, "Hand out items from", "lootThreshold", function() return { { 0, "Leave as it is" }, { 2, "Uncommon" }, { 3, "Rare" }, { 4, "Epic" } } end)
    hint(p, -96, "On entering it happens once per raid, so a change by hand stays. Targeting a boss turns it on every time it is off. "
        .. "Master loot that is already on is never changed.")
    heading(p, -146, "Bank and disenchant buttons")
    field(p, 0, -166, "Disenchanter", function() return ns.set.lootDE end, function(v) ns.set.lootDE = v end)
    field(p, 225, -166, "Banker", function() return ns.set.lootBank end, function(v) ns.set.lootBank = v end)
    hint(p, -212, "You can also choose them from the group: right-click a DE or Bank button.")
    heading(p, -244, "Safety")
    picker(p, 0, -264, "Ask for a second click", "lootConfirm", function() return { { "all", "Everywhere" }, { "delete", "Only deleting" }, { "never", "Never" } } end)
    hint(p, -310, "Everywhere: giving an item and deleting a history entry. Never: every click counts at once, and a given item cannot be taken back.")
end

local function lootWindowPage(p)
    heading(p, 0, "Loot window")
    toggle(p, 0, -20, "Use this addon's loot window", "lootWindow")
    toggle(p, 225, -20, "Post boss loot when I open it", "lootAnnounce")
    toggle(p, 0, -44, "Quick loot (pick up at once)", "lootQuick")
    hint(p, -72, "Quick loot follows the game's Auto Loot setting: when it is on, everything that does not need to be handed out is picked up without showing the window. Hold the auto loot key (Shift) or switch quick loot off to see the window fade in. Switch the window off if another addon shows the loot.")
    heading(p, -172, "History")
    toggle(p, 0, -192, "Save epic loot in raids", "lootLog")
    toggle(p, 225, -192, "Best for whom, on item tooltips", "lootTooltip")
    toggle(p, 0, -216, "Follow items I trade away", "lootTrade")
    toggle(p, 225, -216, "Count from zero after each raid", "rollReset")
    hint(p, -244, "A raid is over when you have left the group for 10 seconds. After Disband and Reinvite it continues by itself. "
        .. "Start fresh and Resume last are on the Rolls page. The history itself is never cleared.")
end

local function lootLookPage(p)
    looksPage("loot")(p)
    picker(p, 0, -330, "Where it opens", "lootOpenAt", function() return { { "game", "As the game option says" }, { "mouse", "At the mouse" }, { "fixed", "Where I left it" } } end)
    ns.TextButton(p, "Preview on or off", 200, function() ns.PreviewLoot() end):SetPoint("TOPLEFT", 225, -344)
    hint(p, -376, "The preview shows made-up items next to this window and follows every change. Drag it by its title to set where it opens. The scale also counts for the window that hands out items.")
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
    toggle(p, 225, -154, "Alt-click a bag item to roll it", "rollBagClick")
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

-- Texts and order of the window's menu ("pages") or the quick bar ("quick"), which also has a checkbox per button.
local function itemList(p, store, top, height)
    local count = #ns.PageOrder(store)
    for i, col in ipairs({ store == "quick" and "Shown" or "Page", "Text", "Letter", "Order", "Icon" }) do
        local fs = ns.Text(p, 11)
        fs:SetPoint("TOPLEFT", ({ 0, 110, 256, 312, 416 })[i], top)
        fs:SetTextColor(0.7, 0.76, 0.82)
        fs:SetText(col)
    end
    for i = 1, count do
        local y = top - 15 - (i - 1) * height
        local function item() return ns.PageOrder(store)[i] end
        local name
        if store == "quick" then
            local box = checkbox(p, 0, y, "", function() return ns.ActionOn(item()) end, function(v) ns.SetActionOn(item(), v) end)
            box:SetSize(100, height - 1)
            name = ns.Text(box, 12)
            name:SetPoint("LEFT", 21, 0)
        else
            name = ns.Text(p, 12)
            name:SetPoint("TOPLEFT", 0, y - 4)
        end
        onRefresh(function() name:SetText(item().label) end)
        local function text(x, width, what, limit)
            local e = ns.EditBox(p, width, height - 2)
            e:SetPoint("TOPLEFT", x, y)
            e:SetMaxLetters(limit)
            e:SetScript("OnEnterPressed", function() e:ClearFocus() end)
            e:SetScript("OnEscapePressed", function() e:SetText(ns.PageText(item(), what)) e:ClearFocus() end)
            e:SetScript("OnEditFocusLost", function()
                ns.SetPageText(item(), what, e:GetText():match("^%s*(.-)%s*$"))
                e:SetText(ns.PageText(item(), what))
                changed()
            end)
            onRefresh(function() e:SetText(ns.PageText(item(), what)) end)
        end
        text(110, 136, "label", 12)
        text(256, 44, "short", 2)
        local function move(delta) ns.MovePage(store, i, delta) ns.RefreshOptions() changed() end
        local pick = CreateFrame("Button", nil, p)
        pick:SetSize(height - 2, height - 2)
        pick:SetPoint("TOPLEFT", 418, y)
        local tex = pick:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        local function redraw() ns.RefreshOptions() changed() end
        pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        pick:SetScript("OnClick", function(_, click)
            if click == "RightButton" then ns.SetPageText(item(), "icon", "") redraw() else ns.PickIcon(item(), win, redraw) end
        end)
        pick:SetScript("OnEnter", function()
            GameTooltip:SetOwner(pick, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Click: choose an icon", 1, 1, 1)
            GameTooltip:AddLine("Right-click: standard icon", 1, 1, 1)
            GameTooltip:Show()
        end)
        pick:SetScript("OnLeave", function() GameTooltip:Hide() end)
        onRefresh(function() tex:SetTexture(ns.PageText(item(), "icon")) end)
        for _, b in ipairs({ { "Up", 40, 312, -1, i > 1 }, { "Down", 46, 356, 1, i < count } }) do
            local button = ns.TextButton(p, b[1], b[2], function() move(b[4]) end)
            button:SetPoint("TOPLEFT", b[3], y)
            button:SetHeight(height - 2)
            button:SetShown(b[5])
        end
    end
    hint(p, top - 18 - count * height, "Empty a field to get the standard text back.")
end

local STYLES = function() return { { "text", "Full text" }, { "short", "Single letter" }, { "icon", "Icons" } } end
local function quickPage(p)
    windowRows(p, "barShown", "barWhere", "barLocked")
    toggle(p, 0, -48, "One button, right-click for the rest", "barExpandable")
    ns.TextButton(p, "All bars: on, off and where", 200, function() ns.ToggleBars() end):SetPoint("TOPLEFT", 225, -48)
    picker(p, 0, -76, "Buttons", "barStyle", STYLES)
    picker(p, 225, -76, "Direction", "barLayout", function() return { { "row", "Horizontal" }, { "col", "Vertical" } } end)
    slider(p, 0, -118, "Button size", "barSize", 18, 44, 2)
    slider(p, 225, -118, "Background", "barBgAlpha", 0, 1, 0.05, true)
    itemList(p, "quick", -158, 19)
end

local function marksBarPage(p)
    windowRows(p, "markBar", "markWhere", "markBarLocked")
    toggle(p, 0, -48, "Mark icons (8 marks)", "markBarIcons")
    ns.TextButton(p, "All bars: on, off and where", 200, function() ns.ToggleBars() end):SetPoint("TOPLEFT", 225, -48)
    toggle(p, 0, -72, "Clear all button", "markBarClear")
    toggle(p, 225, -72, "Options (...) button", "markBarMore")
    picker(p, 0, -104, "Direction", "markBarLayout", function() return { { "row", "Horizontal" }, { "col", "Vertical" } } end)
    slider(p, 225, -104, "Background", "markBarBgAlpha", 0, 1, 0.05, true)
    slider(p, 0, -152, "Scale", "markBarScale", 0.6, 1.8, 0.05, true)
    slider(p, 225, -152, "Button size", "markBarSize", 16, 40, 2)
end

local function menuPage(p)
    picker(p, 0, 0, "Menu in the window", "menuStyle", STYLES)
    toggle(p, 225, -14, "Minimap button", "minimap")
    itemList(p, "pages", -52, 24)
    heading(p, -372, "Size of the windows")
    hint(p, -392, "Drag the corner at the bottom right of a window to make it bigger or smaller; right-click the corner for the standard size. Cooldowns, Mana, My buffs and the bars show it while the mouse is on them and they are not locked.")
    ns.TextButton(p, "All windows: standard size", 200, function() ns.ResetWindowSizes() end):SetPoint("TOPLEFT", 0, -440)
end

local function featuresPage(p)
    hint(p, 0, "Untick what you do not use. It stops at once: no window, no button, no messages and no work in the background. Your settings and saved data stay, so you can tick it again at any time.")
    for i, f in ipairs(ns.FEATURES) do
        local y = -46 - (i - 1) * 30
        checkbox(p, 0, y, f.label, function() return ns.FeatureOn(f.key) end, function(on) ns.SetFeature(f.key, on) end):SetWidth(480)
        local tip = ns.Text(p, 10)
        tip:SetPoint("TOPLEFT", 21, y - 16)
        tip:SetTextColor(0.6, 0.66, 0.72)
        tip:SetText(f.tip)
    end
    ns.TextButton(p, "Everything on", 120, function()
        for _, f in ipairs(ns.FEATURES) do ns.SetFeature(f.key, true) end
        ns.RefreshOptions()
        changed()
    end):SetPoint("TOPLEFT", 0, -46 - #ns.FEATURES * 30 - 6)
end

---------------------------------------------------------------- window

-- feature: the function a tab, group or page is about, to say so while that is off.
-- Tab > group > page. A row of buttons only shows when there is something to choose. The keys are for ns.OpenOptions.
local TABS = {
    { key = "features", label = "Features", width = 70, { { "Features", featuresPage } } },
    { key = "windows", label = "Windows", width = 70,
        { key = "cooldowns", feature = "cooldowns", label = "Cooldowns", { "Spells", spellsPage }, { "Look", looksPage("") }, { "Behaviour", cooldownBehaviour } },
        { key = "mana", feature = "mana", label = "Mana", { "Players", manaPlayers }, { "Look", looksPage("mana") }, { "Behaviour", manaBehaviour } },
        { key = "buffs", feature = "buffs", label = "My buffs", { "Buffs shown", buffChoice }, { "Look", looksPage("buff") }, { "Behaviour", buffBehaviour } },
        { key = "look", label = "Shared look", { "Shared look", sharedLookPage } } },
    { key = "group", label = "Group", width = 60, { { "Invites", groupPage, feature = "invites" }, { "Raid", raidPage }, { "Audit", auditPage, feature = "audit" } } },
    { key = "loot", label = "Loot", width = 60, { { "Handing out", handOutPage, feature = "rolls" }, { "Rolls", rollPage, feature = "rolls" }, { "Window & history", lootWindowPage }, { "Look", lootLookPage, feature = "rolls" } } },
    { key = "summon", feature = "summon", label = "Summon", width = 70, { { "Requests", summonRequests }, { "Announcements", summonMessages } } },
    { key = "menu", label = "Menu & bars", width = 90, { { "Quick bar", quickPage }, { "Marks bar", marksBarPage, feature = "marks" }, { "Window menu", menuPage } } },
}
local current = 1
local testButton

local function light(b, on) b.text:SetTextColor(on and 0.31 or 0.8, on and 0.76 or 0.8, on and 0.97 or 0.8) end

-- Without a group or page the last one of that tab opens.
local function selectTab(index, group, sub)
    current = index
    local tab = TABS[index]
    testButton:SetShown(tab.key == "windows")
    ns.CloseIcons()
    tab.at = group or tab.at or 1
    tab[tab.at].at = sub or tab[tab.at].at or 1
    for i, t in ipairs(TABS) do
        light(t.button, i == index)
        for j, g in ipairs(t) do
            local open = i == index and j == t.at
            if g.button then
                g.button:SetShown(i == index)
                light(g.button, open)
            end
            for k, page in ipairs(g) do
                page.frame:SetShown(open and k == g.at)
                if page.button then
                    page.button:SetShown(open)
                    light(page.button, k == g.at)
                end
            end
        end
    end
    local open = tab[tab.at]
    local key = open[open.at].feature or open.feature or tab.feature
    win.off:SetShown(not ns.FeatureOn(key))
end

local function create()
    win = ns.Window("CrusaderRaidToolsOptions", "Options", 530, 630)
    win.off = ns.TextButton(win, "|cffffb34dThis function is switched off. Click here for the Features page.|r", 490, function() selectTab(1) end)
    win.off:SetPoint("BOTTOM", 0, 8)
    local x = 20
    for i, tab in ipairs(TABS) do
        tab.button = ns.TextButton(win, tab.label, tab.width, function() selectTab(i) end)
        tab.button:SetPoint("TOPLEFT", x, -34)
        x = x + tab.width + 4
        for j, group in ipairs(tab) do
            local y = -60
            if #tab > 1 then
                group.button = ns.TextButton(win, group.label, 90, function() selectTab(i, j) end)
                group.button:SetPoint("TOPLEFT", 20 + (j - 1) * 94, y)
                group.button:SetHeight(18)
                y = y - 22
            end
            for k, page in ipairs(group) do
                if #group > 1 then
                    page.button = ns.TextButton(win, page[1], 100, function() selectTab(i, j, k) end)
                    page.button:SetPoint("TOPLEFT", 20 + (k - 1) * 104, y)
                    page.button:SetHeight(18)
                end
                page.frame = CreateFrame("Frame", nil, win)
                page.frame:SetPoint("TOPLEFT", 20, y - (#group > 1 and 30 or 8))
                page.frame:SetPoint("BOTTOMRIGHT", -20, 10)
                page[2](page.frame)
            end
        end
    end
    testButton = ns.TextButton(win, "Test mode", 66, function() SlashCmdList["CRUSADERRAIDTOOLS"]("test") end)
    testButton:SetPoint("TOPRIGHT", -20, -60)
    testButton:SetHeight(18)
    selectTab(1)
end

-- Opens the options on a tab, or on the first page of a group; a second time closes them.
function ns.OpenOptions(key)
    if not win then create() end
    local at, group = 1, nil
    for i, tab in ipairs(TABS) do
        if tab.key == key then at, group = i, nil end
        for j, g in ipairs(tab) do if g.key == key then at, group = i, j end end
    end
    if win:IsShown() and current == at and (not group or TABS[at].at == group) then win:Hide() return end
    selectTab(at, group, group and 1)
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
