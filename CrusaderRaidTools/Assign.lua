-- Boss assignments: who tanks, heals, interrupts and misdirects, posted to raid chat.
local _, ns = ...
ns.Feature("assign")

local MAX_BYTES = 180 -- per field, so a job always fits into one chat line
local ROWS, COLS, ROW_H, NAME_W = 20, 2, 16, 96
local FIELD_X, FIELD_W, LIST_X = 136, 350, 500

---------------------------------------------------------------- raids and bosses

-- jobs: boss-specific jobs, at most 3. also: other units of the fight that select this boss when targeted.
local RAIDS = {
    { label = "Karazhan", map = 532, bosses = {
        { name = "Attumen the Huntsman", also = { "Midnight" } },
        { name = "Moroes", jobs = { "Shackle / traps" } },
        { name = "Maiden of Virtue", jobs = { "Dispel Holy Fire" } },
        { name = "Opera Event", also = { "The Big Bad Wolf", "Romulo", "Julianne", "Dorothee", "Roar", "Strawman", "Tinhead", "The Crone" } },
        { name = "The Curator" },
        { name = "Terestian Illhoof", jobs = { "Demon Chains" }, also = { "Kil'rek" } },
        { name = "Shade of Aran" },
        { name = "Netherspite", jobs = { "Red beam", "Green beam", "Blue beam" } },
        { name = "Chess Event" },
        { name = "Prince Malchezaar" },
        { name = "Nightbane", jobs = { "Skeletons" } },
    } },
    { label = "Gruul / Magtheridon", map = 565, bosses = {
        { name = "High King Maulgar", jobs = { "Krosh mage tank", "Kiggler tank", "Enslave felhunter" },
            also = { "Krosh Firehand", "Kiggler the Crazed", "Olm the Summoner", "Blindeye the Seer" } },
        { name = "Gruul the Dragonkiller", jobs = { "Hurtful Strike tank" } },
        { name = "Magtheridon", map = 544, jobs = { "Cube clickers", "Cube backups", "Abyssals" }, also = { "Hellfire Channeler" } },
    } },
    { label = "Serpentshrine Cavern", map = 548, bosses = {
        { name = "Hydross the Unstable", jobs = { "Frost tank", "Nature tank", "Add tanks" } },
        { name = "The Lurker Below", jobs = { "Add control" } },
        { name = "Leotheras the Blind", jobs = { "Warlock tank" } },
        { name = "Fathom-Lord Karathress", jobs = { "Spitfire Totems" }, also = { "Fathom-Guard Sharkkis", "Fathom-Guard Tidalvess", "Fathom-Guard Caribdis" } },
        { name = "Morogrim Tidewalker", jobs = { "Murloc tanks" } },
        { name = "Lady Vashj", jobs = { "Tainted cores", "Strider kiters", "Elite tanks" } },
    } },
    { label = "Tempest Keep", map = 550, bosses = {
        { name = "Al'ar", jobs = { "Ember tanks" } },
        { name = "Void Reaver" },
        { name = "High Astromancer Solarian", jobs = { "Add tanks" } },
        { name = "Kael'thas Sunstrider", jobs = { "Capernian tank", "Thaladred kiter", "Phoenix and eggs" },
            also = { "Thaladred the Darkener", "Lord Sanguinar", "Grand Astromancer Capernian", "Master Engineer Telonicus" } },
    } },
    { label = "Zul'Aman", map = 568, bosses = {
        { name = "Nalorakk" },
        { name = "Akil'zon" },
        { name = "Jan'alai", jobs = { "Hatchers", "Hatchling tank" } },
        { name = "Halazzi", jobs = { "Lynx tank", "Lightning Totems" } },
        { name = "Hex Lord Malacrass", jobs = { "Crowd control" } },
        { name = "Zul'jin", jobs = { "Dispel Paralysis" } },
    } },
    { label = "Hyjal Summit", map = 534, bosses = {
        { name = "Rage Winterchill" },
        { name = "Anetheron", jobs = { "Infernal tank" } },
        { name = "Kaz'rogal" },
        { name = "Azgalor", jobs = { "Doomguard tanks" } },
        { name = "Archimonde", jobs = { "Decurse Grip" } },
    } },
    { label = "Black Temple", map = 564, bosses = {
        { name = "High Warlord Naj'entus", jobs = { "Spine clickers" } },
        { name = "Supremus", jobs = { "Hateful Strike tank" } },
        { name = "Shade of Akama", jobs = { "Add tanks" } },
        { name = "Teron Gorefiend" },
        { name = "Gurtogg Bloodboil", jobs = { "Bloodboil 1", "Bloodboil 2", "Bloodboil 3" } },
        { name = "Reliquary of Souls", jobs = { "Reflect Deaden" }, also = { "Essence of Suffering", "Essence of Desire", "Essence of Anger" } },
        { name = "Mother Shahraz" },
        { name = "The Illidari Council", jobs = { "Zerevor mage tank" },
            also = { "Gathios the Shatterer", "High Nethermancer Zerevor", "Lady Malande", "Veras Darkshadow" } },
        { name = "Illidan Stormrage", jobs = { "Flame tanks", "Demon form tank" } },
    } },
    { label = "Sunwell Plateau", map = 580, bosses = {
        { name = "Kalecgos", jobs = { "Demon realm tanks", "Demon realm healers", "Decurse Agony" }, also = { "Sathrovarr the Corruptor" } },
        { name = "Brutallus", jobs = { "Meteor Slash 1", "Meteor Slash 2" } },
        { name = "Felmyst", jobs = { "Mass Dispel", "Skeletons" } },
        { name = "Eredar Twins", jobs = { "Alythess tank" }, also = { "Lady Sacrolash", "Grand Warlock Alythess" } },
        { name = "M'uru", jobs = { "Void Sentinel tanks", "Humanoid tanks" }, also = { "Entropius" } },
        { name = "Kil'jaeden", jobs = { "Dragon orbs", "Shield Orbs", "Hand tanks" }, also = { "Hand of the Deceiver" } },
    } },
}

local byName, byUnit = {}, {}
for _, raid in ipairs(RAIDS) do
    for i, b in ipairs(raid.bosses) do
        b.raid, b.index, b.map = raid, i, b.map or raid.map
        b.fields = { "Tanks", "Tank healers", "Raid healers", "Interrupts", "Misdirection" }
        for _, job in ipairs(b.jobs or {}) do b.fields[#b.fields + 1] = job end
        b.fields[#b.fields + 1] = "Note"
        byName[b.name], byUnit[b.name] = b, b
        for _, unit in ipairs(b.also or {}) do byUnit[unit] = b end
    end
end

---------------------------------------------------------------- saved assignments

local win
local focused = 1 -- field that a click on a name goes to
local clearBoss, clearUntil -- Clear asks once more

-- ns.db.assign = { boss = name, last = { [raid label] = boss name }, jobs = { [boss name] = { [job] = text } } }
local function boss() return byName[ns.db.assign.boss] or RAIDS[1].bosses[1] end

local function jobs(b)
    local db = ns.db.assign
    db.jobs = db.jobs or {}
    db.jobs[b.name] = db.jobs[b.name] or {}
    return db.jobs[b.name]
end

local function get(b, job) return jobs(b)[job] or "" end

local function put(b, job, text)
    if #text > MAX_BYTES then ns.Say(job .. " is full.") return end
    jobs(b)[job] = text:find("%S") and text or nil
end

local function select_(b)
    local db = ns.db.assign
    if b == boss() and db.boss then return end
    db.last = db.last or {}
    db.boss, db.last[b.raid.label] = b.name, b.name
    focused = 1
    if win then for _, row in ipairs(win.fields) do row.box:ClearFocus() end end
    ns.RefreshAssign()
end

local function lastBoss(raid)
    local last = byName[(ns.db.assign.last or {})[raid.label] or ""]
    return last and last.raid == raid and last or raid.bosses[1]
end

---------------------------------------------------------------- names inside a field

-- Words that stand for several people, so they are not reported as missing.
local GENERAL = { group = true, groups = true, all = true, everyone = true, melee = true, ranged = true, healers = true, tanks = true, rest = true, nobody = true }

-- "Hunter > Tank (skull)" gives { "Hunter", "Tank" }
local function names(entry)
    local out = {}
    for part in entry:gmatch("[^>]+") do
        local name = part:match("^%s*([^%s%(%[:=/]+)")
        if name and not name:find("%d") and not GENERAL[name:lower()] then out[#out + 1] = name end
    end
    return out
end

local function member(name)
    name = name:lower()
    for _, m in ipairs(ns.roster) do if m.name:lower() == name then return m end end
end

-- fn(name, entry, job) for every name on this boss, in order.
local function eachName(b, fn)
    for _, job in ipairs(b.fields) do
        if job ~= "Note" then
            for _, entry in ipairs(ns.SplitList(get(b, job))) do
                for _, name in ipairs(names(entry)) do fn(name, entry, job) end
            end
        end
    end
end

local function usedNames(b)
    local used = {}
    eachName(b, function(name) used[name:lower()] = true end)
    return used
end

local function missingNames(b)
    local out, seen = {}, {}
    eachName(b, function(name)
        if not member(name) and not seen[name:lower()] then out[#out + 1], seen[name:lower()] = name, true end
    end)
    return out
end

-- Adds a clicked name to the field, or takes it out again. In Misdirection a hunter followed by
-- somebody else becomes "Hunter > Tank".
local function clickName(m)
    local b = boss()
    local job = b.fields[focused]
    local text = get(b, job)
    if job == "Note" then
        put(b, job, text == "" and m.name or text .. " " .. m.name)
        ns.RefreshAssign()
        return
    end
    local list = ns.SplitList(text)
    local last, found = list[#list], nil
    if job == "Misdirection" and last and not last:find(">") and m.class ~= "HUNTER" and last:lower() ~= m.name:lower() then
        list[#list] = last .. " > " .. m.name
    else
        for i = #list, 1, -1 do
            for at, name in ipairs(names(list[i])) do
                if name:lower() == m.name:lower() then
                    found = true
                    if at == 1 then table.remove(list, i) else list[i] = list[i]:match("^(.-)%s*>") end
                    break
                end
            end
        end
        if not found then
            if job == "Misdirection" and m.class ~= "HUNTER" then
                ns.Say("Misdirection: click a hunter first, then their target (Hunter > Target).")
                return
            end
            list[#list + 1] = m.name
        end
    end
    put(b, job, table.concat(list, ", "))
    ns.RefreshAssign()
end

---------------------------------------------------------------- suggestions

local HEALER = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true }
local TANK_ORDER = { WARRIOR = 1, DRUID = 2, PALADIN = 3 }
local TANK_HEALS = { PALADIN = 1, PRIEST = 2, DRUID = 3, SHAMAN = 4 } -- the rest heals the raid
local KICKS = { ROGUE = 1, WARRIOR = 2, SHAMAN = 3, MAGE = 5 }        -- Counterspell has the longest cooldown
local MAX_KICKS = 5

-- tank, heal, melee, ranged or caster. Not inspected yet: healing classes count as healers, nobody as a tank.
local function roleOf(m, content)
    local g = ns.db.gear[m.guid]
    if not g and ns.db.roles[m.name] then g = { name = m.name, class = m.class, items = {} } end
    local role = g and ns.AuditRole(g, content)
    if role then return role.key, role.kind end
    return nil, HEALER[m.class] and "heal" or nil
end
local function roleKind(m, content) return (select(2, roleOf(m, content))) end
function ns.RoleOf(m) return roleOf(m, (ns.AuditContent())) end

function ns.IsTank(m) return roleKind(m, (ns.AuditContent())) == "tank" end

local function sorted(list, order)
    table.sort(list, function(a, b)
        local x, y = order(a), order(b)
        if x ~= y then return x < y end
        return a.name < b.name
    end)
    local out = {}
    for i, m in ipairs(list) do out[i] = m.name end
    return out
end

-- As many names as fit into the field.
local function join(list, from, to)
    local text = ""
    for i = from or 1, math.min(to or #list, #list) do
        local longer = text == "" and list[i] or text .. ", " .. list[i]
        if #longer > MAX_BYTES then break end
        text = longer
    end
    return text
end

local function suggest()
    local b, content = boss(), (ns.AuditContent())
    ns.UpdateRoster()
    local kinds, tanks, healers, hunters = {}, {}, {}, {}
    for _, m in ipairs(ns.roster) do
        if m.online then
            kinds[m] = roleKind(m, content)
            if kinds[m] == "tank" then tanks[#tanks + 1] = m elseif kinds[m] == "heal" then healers[#healers + 1] = m end
            if m.class == "HUNTER" then hunters[#hunters + 1] = m end
        end
    end
    local function empty(job) return get(b, job) == "" end

    if empty("Tanks") then put(b, "Tanks", join(sorted(tanks, function(m) return TANK_ORDER[m.class] or 9 end))) end

    -- Half of the healers on the tanks. If one of the two fields is filled already, the other gets whoever is left.
    local noTank, noRaid = empty("Tank healers"), empty("Raid healers")
    local taken, free = {}, {}
    eachName(b, function(name, _, job) if job:find("healers") then taken[name:lower()] = true end end)
    for _, m in ipairs(healers) do if not taken[m.name:lower()] then free[#free + 1] = m end end
    free = sorted(free, function(m) return TANK_HEALS[m.class] or 9 end)
    local half = not noTank and 0 or noRaid and math.ceil(#free / 2) or #free
    if noTank then put(b, "Tank healers", join(free, 1, half)) end
    if noRaid then put(b, "Raid healers", join(free, half + 1)) end

    if empty("Interrupts") then
        local used, kicks = usedNames(b), {}
        for _, m in ipairs(ns.roster) do
            local kind = kinds[m]
            if m.online and KICKS[m.class] and kind ~= "tank" and kind ~= "heal" and not used[m.name:lower()] then kicks[#kicks + 1] = m end
        end
        put(b, "Interrupts", join(sorted(kicks, function(m) return KICKS[m.class] + (m.class == "SHAMAN" and kinds[m] == "caster" and 1 or 0) end), 1, MAX_KICKS))
    end

    if empty("Misdirection") then
        local targets, pairs_ = {}, {}
        for _, entry in ipairs(ns.SplitList(get(b, "Tanks"))) do targets[#targets + 1] = names(entry)[1] end
        for i, name in ipairs(sorted(hunters, function() return 1 end)) do
            if #targets > 0 then pairs_[i] = name .. " > " .. targets[(i - 1) % #targets + 1] end
        end
        put(b, "Misdirection", join(pairs_))
    end
    if empty("Tanks") then ns.Say("No tank known yet. Stand close to the raid to inspect it, or set roles in /crt audit.") end
    ns.RefreshAssign()
end

---------------------------------------------------------------- telling others

local function post()
    local b, out = boss(), {}
    for _, job in ipairs(b.fields) do
        local text = get(b, job)
        if text ~= "" then out[#out + 1] = job .. ": " .. text end
    end
    if #out == 0 then ns.Say("Nothing assigned for " .. b.name .. " yet.") return end
    table.insert(out, 1, "Assignments for " .. b.name)
    ns.Chat(out)
end

local function whisper()
    local b, mine, order = boss(), {}, {}
    ns.UpdateRoster()
    eachName(b, function(name, entry, job)
        local m = member(name)
        if not m then return end
        if not mine[m] then mine[m], order[#order + 1] = {}, m end
        table.insert(mine[m], entry == name and job or job .. ": " .. entry)
    end)
    local count = 0
    for _, m in ipairs(order) do
        local lines = ns.ChatLines("Your jobs on " .. b.name, mine[m])
        if m.isPlayer then
            for _, text in ipairs(lines) do ns.Say(text) end
        elseif m.online then
            ns.Chat(lines, "WHISPER", m.name)
            count = count + 1
        end
    end
    ns.Say("Whispered " .. count .. " player(s).")
end

---------------------------------------------------------------- window

local function newField(i)
    local row = { label = ns.Text(win, 12), box = ns.EditBox(win, FIELD_W, 20) }
    row.label:SetPoint("TOPLEFT", 12, -94 - (i - 1) * 26)
    row.label:SetWidth(FIELD_X - 16)
    row.box:SetPoint("TOPLEFT", FIELD_X, -90 - (i - 1) * 26)
    row.box:SetMaxBytes(MAX_BYTES + 1) -- the client counts the end of the text too
    row.box:SetScript("OnTextChanged", function(self, typed)
        if not typed then return end
        local b = boss()
        put(b, b.fields[i], self:GetText())
        ns.RefreshAssign(true)
    end)
    row.box:SetScript("OnEditFocusGained", function()
        focused = i
        ns.RefreshAssign(true)
    end)
    row.box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.box:SetScript("OnTabPressed", function() win.fields[i % #boss().fields + 1].box:SetFocus() end)
    return row
end

local function newName(i)
    local b = ns.TextButton(win, "", NAME_W - 2, function(self) if self.m then clickName(self.m) end end)
    b:SetHeight(ROW_H - 1)
    b:SetPoint("TOPLEFT", LIST_X + math.floor((i - 1) / ROWS) * NAME_W, -54 - (i - 1) % ROWS * ROW_H)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -2, 0)
    b.text:SetJustifyH("LEFT")
    return b
end

-- typing: leave the text boxes alone.
function ns.RefreshAssign(typing)
    if not win or not win:IsShown() then return end
    local b = boss()
    win.raid:SetText(b.raid.label)
    win.boss:SetText(b.name)
    for i, row in ipairs(win.fields) do
        local job = b.fields[i]
        row.label:SetShown(job ~= nil)
        row.box:SetShown(job ~= nil)
        if job then
            row.label:SetText(job)
            if i == focused then row.label:SetTextColor(0.31, 0.76, 0.97) else row.label:SetTextColor(0.75, 0.8, 0.86) end
            if not typing then row.box:SetText(get(b, job)) end
        end
    end
    win.hint:SetText("Click adds to: |cff4fc3f7" .. b.fields[focused] .. "|r")

    local list, used = {}, usedNames(b)
    for i, m in ipairs(ns.roster) do list[i] = m end
    table.sort(list, function(x, y)
        if x.class ~= y.class then return x.class < y.class end
        return x.name < y.name
    end)
    for i, button in ipairs(win.names) do
        local m = list[i]
        button.m = m
        button:SetShown(m ~= nil)
        if m then
            local c = RAID_CLASS_COLORS[m.class] or { r = 1, g = 1, b = 1 }
            button.text:SetText(m.name)
            button.text:SetTextColor(c.r, c.g, c.b)
            button.text:SetAlpha(used[m.name:lower()] and 0.35 or 1)
        end
    end

    local missing = missingNames(b)
    if #missing == 0 then
        win.missing:SetText("")
    elseif not IsInRaid() and not IsInGroup() then
        win.missing:SetText("|cff999999You are not in a group, so names are not checked.|r")
    else
        win.missing:SetText("Not in the raid: " .. table.concat(missing, ", "))
    end
end

local function picker(y, step)
    local left = ns.TextButton(win, "<", 20, function() step(-1) end)
    left:SetPoint("TOPLEFT", 10, y)
    local right = ns.TextButton(win, ">", 20, function() step(1) end)
    right:SetPoint("TOPLEFT", FIELD_X + FIELD_W - 20, y)
    local text = ns.Text(win, 13, "CENTER")
    text:SetPoint("LEFT", left, "RIGHT", 4, 0)
    text:SetPoint("RIGHT", right, "LEFT", -4, 0)
    return text
end

local function create()
    win = ns.Window("CrusaderRaidToolsAssign", "Boss assignments", LIST_X + COLS * NAME_W + 8, 54 + ROWS * ROW_H + 10)
    win.raid = picker(-34, function(delta)
        for i, raid in ipairs(RAIDS) do
            if raid == boss().raid then select_(lastBoss(RAIDS[(i - 1 + delta) % #RAIDS + 1])) return end
        end
    end)
    win.boss = picker(-58, function(delta)
        local b = boss()
        select_(b.raid.bosses[(b.index - 1 + delta) % #b.raid.bosses + 1])
    end)
    win.fields, win.names = {}, {}
    for i = 1, 9 do win.fields[i] = newField(i) end
    for i = 1, ROWS * COLS do win.names[i] = newName(i) end
    win.hint = ns.Text(win, 11)
    win.hint:SetPoint("TOPLEFT", LIST_X, -36)
    win.hint:SetWidth(COLS * NAME_W)
    win.missing = ns.Text(win, 11)
    win.missing:SetPoint("BOTTOMLEFT", 12, 38)
    win.missing:SetWidth(FIELD_X + FIELD_W - 12)
    win.missing:SetTextColor(0.95, 0.5, 0.4)

    local last
    for _, b in ipairs({
        { "Suggest", 80, suggest },
        { "Clear", 60, function()
            local b = boss()
            if clearBoss ~= b or GetTime() > clearUntil then
                clearBoss, clearUntil = b, GetTime() + 10
                ns.Say("Click Clear again to empty all jobs for " .. b.name .. ".")
                return
            end
            clearBoss = nil
            wipe(jobs(b))
            ns.RefreshAssign()
        end },
        { "Post to raid", 100, post },
        { "Whisper each player", 140, whisper },
    }) do
        local button = ns.TextButton(win, b[1], b[2], b[3])
        if last then button:SetPoint("LEFT", last, "RIGHT", 6, 0) else button:SetPoint("BOTTOMLEFT", 10, 10) end
        last = button
    end
end

function ns.ShowAssign()
    if not win then create() elseif win:IsShown() then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    ns.RefreshAssign()
end

ns.Command("assign", function(arg)
    if arg == "post" then post() else ns.ShowAssign() end
end)

-- Entering another raid switches to it, targeting a boss switches to that boss.
ns.On("PLAYER_ENTERING_WORLD", function()
    local inside, kind = IsInInstance()
    local map = inside and kind == "raid" and select(8, GetInstanceInfo())
    if not map or (ns.db.assign.boss and boss().map == map) then return end
    for _, raid in ipairs(RAIDS) do
        local last = lastBoss(raid)
        if last.map == map then select_(last) return end
        for _, b in ipairs(raid.bosses) do if b.map == map then select_(b) return end end
    end
end)

ns.On("PLAYER_TARGET_CHANGED", function()
    if InCombatLockdown() or not UnitExists("target") or UnitIsPlayer("target") or UnitIsDeadOrGhost("target") then return end
    local b = byUnit[(UnitName("target") or ""):gsub("%-$", "")]
    if b then select_(b) end
end)

-- People join, leave and go offline.
ns.Every(function() ns.RefreshAssign(true) end)
