-- Food, flask/elixir and raid buff check for the whole group.
local _, ns = ...

local ROW, ICON = 20, 16
local COLUMNS = { { key = "food" }, { key = "flask" }, { key = "oil" } }
for _, buff in ipairs(ns.RAID_BUFFS) do COLUMNS[#COLUMNS + 1] = buff end
local BLESS_ICON, BLESS_W = 13, #ns.BLESSINGS * 14 + 28

local sets, blessingOf, blessingIcon
local function buildSets()
    local function make(ids)
        local t = {}
        for _, id in ipairs(ids) do
            t[id] = true
            local name = GetSpellInfo(id)
            if name then t[name] = true end -- covers other ranks and versions
        end
        return t
    end
    sets = { food = make(ns.FOOD), flask = make(ns.FLASKS), battle = make(ns.BATTLE), guardian = make(ns.GUARDIAN) }
    sets.food["Well Fed"] = true
    for _, buff in ipairs(ns.RAID_BUFFS) do sets[buff.key] = make(buff.ids) end
    for _, buff in ipairs(ns.EXTRA_BUFFS) do
        sets[buff.key] = make(buff.ids)
        for _, id in ipairs(buff.except or {}) do sets[buff.key][id] = false end
    end
    blessingOf, blessingIcon = {}, {}
    for slot, ids in ipairs(ns.BLESSINGS) do
        for key in pairs(make(ids)) do blessingOf[key] = slot end
        blessingIcon[slot] = select(3, GetSpellInfo(ids[1]))
    end
end

-- Own weapon is read directly. For others: "ok" when we saw it applied, otherwise unknown.
-- What other clients told. own: from the player himself, else seen by somebody near him.
local KEEP = 120
local remote = {} -- [guid] = { at = GetTime(), own, food, flask, oil, buffs = {}, blessings = {}, left = {} }

local function checkOil(m, r)
    if not ns.set.trackOils then return end
    if m.isPlayer then
        local has, ms = GetWeaponEnchantInfo()
        r.oil, r.left.oil = has and "ok" or "missing", has and ms and ms / 1000 or nil
        return
    end
    local oil = ns.db.oils[m.guid]
    local left = oil and oil.t + ns.OIL_SECONDS - ns.Now() or 0
    if left > 0 then
        r.oil, r.left.oil, r.icon.oil = "ok", left, oil.id and select(3, GetSpellInfo(oil.id)) or nil
    else
        local rep = remote[m.guid]
        if rep and GetTime() - rep.at < KEEP and rep.oil then
            r.oil = rep.oil
            if rep.left.oil then r.left.oil = math.max(0, rep.left.oil - (GetTime() - rep.at)) end
        else
            r.oil = "unknown"
        end
    end
end

local function fromRemote(m, expected, rep)
    local r = { m = m, icon = {}, left = {}, blessings = {}, blessCount = 0 }
    local age = GetTime() - rep.at
    r.food, r.flask = rep.food or "missing", rep.flask or "missing"
    for k, secs in pairs(rep.left) do r.left[k] = math.max(0, secs - age) end
    for slot in pairs(rep.blessings) do r.blessings[slot], r.blessCount = true, r.blessCount + 1 end
    for _, buff in ipairs(ns.RAID_BUFFS) do
        if buff.key == "bless" then
            if r.blessCount > 0 then r.bless = "ok"
            elseif expected.bless then r.bless = "missing" end
        elseif rep.buffs[buff.key] then
            r[buff.key] = "ok"
        elseif expected[buff.key] and not (buff.mana and ns.NO_MANA[m.class]) then
            r[buff.key] = "missing"
        end
    end
    for _, buff in ipairs(ns.EXTRA_BUFFS) do r[buff.key] = rep.buffs[buff.key] and "ok" or "missing" end
    r.blessMax = math.min(expected.paladins, #ns.BLESSINGS)
    if r.bless == "ok" and r.blessCount < r.blessMax then r.bless = "partial" end
    checkOil(m, r)
    return r
end

-- result[column] = "ok" | "partial" | "missing" | nil (not expected), plus icons and minutes left.
local function checkMember(m, expected)
    local r = { m = m, icon = {}, left = {}, blessings = {}, blessCount = 0 }
    if not m.online then r.skip = "Offline" return r end
    if m.dead then r.skip = "Dead" return r end
    if not m.isPlayer and not UnitIsVisible(m.unit) then
        local rep = remote[m.guid]
        if rep and GetTime() - rep.at < KEEP then return fromRemote(m, expected, rep) end
        r.skip = "Too far away"
        return r
    end
    local found = {}
    for i = 1, 40 do
        local name, icon, _, _, _, expires, source, _, _, id = UnitBuff(m.unit, i)
        if not name then break end
        local slot = blessingOf[id] or blessingOf[name]
        if slot and not r.blessings[slot] then r.blessings[slot], r.blessCount = true, r.blessCount + 1 end
        if slot and source and UnitIsUnit(source, "player") then
            r.myBless, r.myBlessLeft = slot, expires and expires > 0 and expires - GetTime() or nil
        end
        for key, set in pairs(sets) do
            if set[id] or set[id] == nil and set[name] then
                found[key] = true
                local col = (key == "battle" or key == "guardian") and "flask" or key
                r.icon[col] = r.icon[col] or icon
                if expires and expires > 0 then
                    local left = expires - GetTime()
                    r.left[col] = math.min(r.left[col] or left, left)
                end
            end
        end
    end
    r.food = found.food and "ok" or "missing"
    if found.flask or (found.battle and found.guardian) then
        r.flask = "ok"
    else
        r.flask = (found.battle or found.guardian) and "partial" or "missing"
    end
    for _, buff in ipairs(ns.RAID_BUFFS) do
        if found[buff.key] then
            r[buff.key] = "ok"
        elseif expected[buff.key] and not (buff.mana and ns.NO_MANA[m.class]) then
            r[buff.key] = "missing"
        end
    end
    for _, buff in ipairs(ns.EXTRA_BUFFS) do r[buff.key] = found[buff.key] and "ok" or "missing" end
    -- One blessing per paladin is the most a player can have.
    r.blessMax = math.min(expected.paladins, #ns.BLESSINGS)
    if r.bless == "ok" and r.blessCount < r.blessMax then r.bless = "partial" end
    checkOil(m, r)
    return r
end

function ns.CheckReadiness()
    if not sets then buildSets() end
    local expected, results = { paladins = 0 }, {}
    for _, m in ipairs(ns.roster) do
        if m.class == "PALADIN" and m.online then expected.paladins = expected.paladins + 1 end
        for _, buff in ipairs(ns.RAID_BUFFS) do
            if m.class == buff.provider and m.online and (not buff.probe or ns.Has(m, ns.SPIRIT_PROBE)) then
                expected[buff.key] = true
            end
        end
    end
    for _, m in ipairs(ns.roster) do results[#results + 1] = checkMember(m, expected) end
    table.sort(results, function(a, b)
        if a.m.class ~= b.m.class then return a.m.class < b.m.class end
        return a.m.name < b.m.name
    end)
    return results
end

-- At a boss pull: long buffs on players who seem to lack food or a flask. These may be food, flasks or
-- elixirs whose IDs are missing from Data.lua. Saved silently, listed with /crt unknown.
function ns.RememberUnknownBuffs()
    for _, r in ipairs(ns.CheckReadiness()) do
        if not r.skip and (r.food == "missing" or r.flask ~= "ok") then
            for i = 1, 40 do
                local name, _, _, _, duration, _, source, _, _, id = UnitBuff(r.m.unit, i)
                if not name then break end
                local known = blessingOf[id] or blessingOf[name]
                for _, set in pairs(sets) do known = known or set[id] or set[name] end
                if id and not known and (duration or 0) >= 900 and (not source or UnitIsUnit(source, r.m.unit)) then
                    local b = ns.db.unknownBuffs[id] or { count = 0 }
                    b.name, b.minutes, b.who, b.count = name, math.floor(duration / 60 + 0.5), r.m.name, b.count + 1
                    ns.db.unknownBuffs[id] = b
                end
            end
        end
    end
end

-- Is this player missing something our own class can give?
local function missingMine(r)
    local _, class = UnitClass("player")
    for _, buff in ipairs(ns.RAID_BUFFS) do
        if buff.provider == class and (r[buff.key] == "missing" or r[buff.key] == "partial") then return true end
    end
    return false
end

-- One or more lines per problem, each short enough for chat.
function ns.ReadinessReport()
    local results, lines = ns.CheckReadiness(), {}
    local function add(label, names)
        local line = label .. " (" .. #names .. "): "
        for i, name in ipairs(names) do
            if #line + #name > 230 then
                lines[#lines + 1] = line
                line = label .. " cont.: "
            end
            line = line .. name .. (i < #names and ", " or "")
        end
        lines[#lines + 1] = line
    end
    local function collect(label, test)
        local names = {}
        for _, r in ipairs(results) do
            if test(r) then names[#names + 1] = r.m.name end
        end
        if #names > 0 then add(label, names) end
    end
    collect("No food", function(r) return r.food == "missing" end)
    collect("No flask or elixir", function(r) return r.flask == "missing" end)
    collect("Only one elixir", function(r) return r.flask == "partial" end)
    for _, buff in ipairs(ns.RAID_BUFFS) do
        collect("No " .. buff.label, function(r) return r[buff.key] == "missing" end)
    end
    collect("Not checked", function(r) return r.skip end)
    if #lines == 0 then lines[1] = "Everyone is ready." end
    return lines
end

function ns.PostReadiness()
    ns.UpdateRoster()
    local ch = IsInRaid() and "RAID" or IsInGroup() and "PARTY"
    for _, line in ipairs(ns.ReadinessReport()) do
        if ch then SendChatMessage(line, ch) else ns.Say(line) end
    end
end

local function whisperMissing()
    local count = 0
    for _, r in ipairs(ns.CheckReadiness()) do
        local need = {}
        if r.food == "missing" then need[#need + 1] = "food" end
        if r.flask == "missing" then need[#need + 1] = "a flask or elixirs" end
        if r.flask == "partial" then need[#need + 1] = "a second elixir" end
        if #need > 0 and not r.m.isPlayer then
            SendChatMessage("You are missing " .. table.concat(need, " and ") .. ".", "WHISPER", nil, r.m.name)
            count = count + 1
        end
    end
    ns.Say("Whispered " .. count .. " player(s).")
end

---------------------------------------------------------------- window

local win
local rows = {}
local NAME_W, COL_W = 110, 42
local function columnX(c) return NAME_W + (c - 1) * COL_W end -- blessings are last and wider
local TOTAL_W = columnX(#COLUMNS) + BLESS_W

local function newRow(i)
    local row = CreateFrame("Frame", nil, win)
    row:SetSize(TOTAL_W, ROW)
    row:SetPoint("TOPLEFT", 10, -52 - (i - 1) * ROW)
    row.bg = ns.Fill(row, "BACKGROUND", 1, 1, 1, i % 2 == 0 and 0.04 or 0)
    row.bg:SetAllPoints()
    row.name = ns.Text(row, 12)
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(NAME_W - 8)
    row.note = ns.Text(row, 11)
    row.note:SetPoint("LEFT", NAME_W, 0)
    row.note:SetTextColor(0.6, 0.6, 0.6)
    row.cells = {}
    for c in ipairs(COLUMNS) do
        local cell = {}
        cell.icon = row:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(ICON, ICON)
        cell.icon:SetPoint("LEFT", columnX(c), 0)
        cell.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        cell.text = ns.Text(row, 10)
        cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 2, 0)
        row.cells[c] = cell
    end
    row.bless = {}
    for slot in ipairs(ns.BLESSINGS) do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(BLESS_ICON, BLESS_ICON)
        icon:SetPoint("LEFT", columnX(#COLUMNS) + (slot - 1) * (BLESS_ICON + 1), 0)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.bless[slot] = icon
    end
    row.blessText = ns.Text(row, 10)
    row.blessText:SetPoint("LEFT", columnX(#COLUMNS) + #ns.BLESSINGS * (BLESS_ICON + 1) + 3, 0)
    return row
end

-- All blessings side by side: bright = has it, faded = does not, then "has/possible".
local function drawBlessings(row, r)
    local show = r.bless ~= nil
    for slot, icon in ipairs(row.bless) do
        icon:SetShown(show)
        icon:SetTexture(blessingIcon[slot])
        icon:SetDesaturated(not r.blessings[slot])
        icon:SetAlpha(r.blessings[slot] and 1 or 0.25)
    end
    local color = r.bless == "missing" and "fff24d4d" or r.bless == "partial" and "ffffd133" or "ff19ff19"
    row.blessText:SetText(show and string.format("|c%s%d/%d|r", color, r.blessCount, math.max(r.blessMax, r.blessCount)) or "")
end

local function drawCell(cell, state, icon, left)
    if state == "unknown" then
        cell.icon:Hide()
        cell.text:SetText("|cff808080?|r")
        return
    end
    if state == "missing" then
        cell.icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-NotReady")
    elseif state then
        cell.icon:SetTexture(icon or "Interface\\RaidFrame\\ReadyCheck-Ready")
    end
    cell.icon:SetShown(state ~= nil)
    local text = ""
    if state == "partial" then
        text = "|cffffd1331/2|r"
    elseif state == "ok" and left and left < 600 then
        text = string.format("|cffffd133%dm|r", math.max(0, left) / 60)
    end
    cell.text:SetText(text)
end

local function createWindow()
    win = ns.Window("CrusaderRaidToolsReadiness", "Raid check", TOTAL_W + 20, 200)
    for c, col in ipairs(COLUMNS) do
        local fs = ns.Text(win, 10)
        fs:SetPoint("TOPLEFT", 10 + columnX(c), -34)
        fs:SetTextColor(0.6, 0.7, 0.8)
        fs:SetText(({ food = "Food", flask = "Flask", oil = "Oil", fort = "Fort", motw = "MotW", int = "Int", spirit = "Spirit", bless = "Blessings" })[col.key])
    end
    win.extras = ns.Text(win, 10)
    win.extras:SetPoint("BOTTOMLEFT", 10, 32)
    win.extras:SetWidth(TOTAL_W)
    win.post = ns.TextButton(win, "Post to group", 100, ns.PostReadiness)
    win.post:SetPoint("BOTTOMLEFT", 10, 8)
    win.whisper = ns.TextButton(win, "Whisper missing", 110, whisperMissing)
    win.whisper:SetPoint("LEFT", win.post, "RIGHT", 6, 0)
    win.mine = ns.TextButton(win, "", 100, function()
        ns.set.onlyMine = not ns.set.onlyMine
        ns.RefreshReadiness()
    end)
    win.mine:SetPoint("LEFT", win.whisper, "RIGHT", 6, 0)
    win.summary = ns.Text(win, 11, "RIGHT")
    win.summary:SetPoint("BOTTOMRIGHT", -10, 12)
end

function ns.RefreshReadiness()
    if not win or not win:IsShown() then return end
    local all, ready, checked, results = ns.CheckReadiness(), 0, 0, {}
    for _, r in ipairs(all) do
        if not ns.set.onlyMine or missingMine(r) then results[#results + 1] = r end
    end
    win.mine.text:SetText(ns.set.onlyMine and "Show everyone" or "Only my buffs")
    for i, r in ipairs(results) do
        rows[i] = rows[i] or newRow(i)
        local row, ok = rows[i], not r.skip
        local color = RAID_CLASS_COLORS[r.m.class] or { r = 1, g = 1, b = 1 }
        row.name:SetText(r.m.name)
        row.name:SetTextColor(color.r, color.g, color.b)
        row.note:SetText(r.skip or "")
        for c, col in ipairs(COLUMNS) do
            local state = r[col.key]
            if state == "missing" or state == "partial" then ok = false end
            if col.key == "bless" then
                drawCell(row.cells[c], nil)
                drawBlessings(row, r)
            else
                drawCell(row.cells[c], state, r.icon[col.key], r.left[col.key])
            end
        end
        if not r.skip then checked = checked + 1 end
        if ok then ready = ready + 1 end
        row:Show()
    end
    for i = #results + 1, #rows do rows[i]:Hide() end
    local providers = {}
    for _, m in ipairs(ns.roster) do providers[m.class] = true end
    local extraParts = {}
    for _, buff in ipairs(ns.EXTRA_BUFFS) do
        local has, total = 0, 0
        for _, r in ipairs(all) do
            if not r.skip then
                total = total + 1
                if r[buff.key] == "ok" then has = has + 1 end
            end
        end
        local avail = providers[buff.provider]
        local short = ({ shadow = "Shadow Res", thorns = "Thorns", amplify = "Amp", dampen = "Dampen", breath = "Breath", wbreath = "W.Breath", wwalk = "W.Walk" })[buff.key] or buff.label
        if avail then
            extraParts[#extraParts + 1] = string.format("|cff%s%s %d/%d|r", has > 0 and "66d973" or "4fc3f7", short, has, total)
        else
            extraParts[#extraParts + 1] = "|cff666666" .. short .. "|r"
        end
    end
    win.extras:SetText("Extra: " .. table.concat(extraParts, "  "))
    win:SetHeight(52 + #results * ROW + 56)
    win.summary:SetText(ns.set.onlyMine and (#results .. " need your buff") or string.format("%d of %d ready", ready, checked))
end

function ns.ShowReadiness(keepOpen)
    if not win then createWindow() end
    if win:IsShown() and not keepOpen then win:Hide() return end
    win:Show()
    ns.UpdateRoster()
    ns.AskReadiness(keepOpen)
    ns.RefreshReadiness()
end

---------------------------------------------------------------- sharing readiness across the group

-- R~sender~?                      "everybody, tell how you are"
-- R~sender~main;buffs;blessings   the sender himself
-- R~sender~N;guid,guid            "who can see these players?"
-- R~sender~@guid;main;buffs;blessings   seen by the sender, for players without the addon
-- Everything goes to the whole group, so one question and one answer serve everybody.
local ROUND = 30            -- seconds between questions while the window is open
local lastSent, lastState, lastAsk, lastRound = -100, nil, -100, -100
local dirty, answering = false, false
local askedFor = {}         -- [guid] = when anybody asked for him
local CODE = { missing = "0", partial = "1", ok = "2", unknown = "3" }
local STATE = { ["0"] = "missing", ["1"] = "partial", ["2"] = "ok", ["3"] = "unknown" }

local function grouped() return IsInGroup() or IsInRaid() end
local function send(text) ns.Send("R~" .. UnitGUID("player") .. "~" .. text) end
local function minutes(secs) return secs and secs > 0 and ":" .. math.floor(secs / 60 + 0.5) or "" end
local function fresh(guid, seconds) return remote[guid] and GetTime() - remote[guid].at < seconds end

-- Only what this client sees with its own eyes, never what it was told.
local function pack(m)
    if not sets then buildSets() end
    if not m or not m.online or m.dead or not m.isPlayer and not UnitIsVisible(m.unit) then return end
    local r = checkMember(m, { paladins = #ns.BLESSINGS })
    local oil, oilLeft = "unknown", nil -- also when this player does not track oils himself
    if m.isPlayer then
        local has, ms = GetWeaponEnchantInfo()
        oil, oilLeft = has and "ok" or "missing", has and ms and ms / 1000
    else
        local seen = ns.db.oils[m.guid]
        local left = seen and seen.t + ns.OIL_SECONDS - ns.Now() or 0
        if left > 0 then oil, oilLeft = "ok", left end
    end
    local function code(state, left) return CODE[state] .. (state == "ok" and minutes(left) or "") end
    local buffs, bless = {}, {}
    for _, list in ipairs({ ns.RAID_BUFFS, ns.EXTRA_BUFFS }) do
        for _, buff in ipairs(list) do
            if buff.key ~= "bless" and r[buff.key] == "ok" then buffs[#buffs + 1] = buff.key .. minutes(r.left[buff.key]) end
        end
    end
    for slot in pairs(r.blessings) do bless[#bless + 1] = slot end
    table.sort(bless)
    return table.concat({ code(r.food, r.left.food), code(r.flask, r.left.flask), code(oil, oilLeft) }, ",") .. ";" .. table.concat(buffs, ",") .. ";" .. table.concat(bless, ",")
end

-- changedOnly: not when just the minutes went on.
local function sendOwn(changedOnly)
    local text = grouped() and pack(ns.byGuid[UnitGUID("player")])
    if not text then return end
    local state = text:gsub(":%d+", "")
    if changedOnly and state == lastState then return end
    lastState, lastSent = state, GetTime()
    send(text)
end

-- To a question: not again what was said a moment ago.
local function answer()
    sendOwn(GetTime() - lastSent < 6)
end

-- Players we cannot see and know nothing recent about: somebody else may be near them.
local function askMissing()
    if not grouped() or InCombatLockdown() then return end
    local list = {}
    local function flush()
        if #list > 0 then send("N;" .. table.concat(list, ",")) end
        list = {}
    end
    for _, m in ipairs(ns.roster) do
        if not m.isPlayer and m.online and not m.dead and not UnitIsVisible(m.unit) and not fresh(m.guid, ROUND - 5)
            and not (askedFor[m.guid] and GetTime() - askedFor[m.guid] < 8) then
            askedFor[m.guid] = GetTime()
            list[#list + 1] = m.guid
            if #list == 7 then flush() end
        end
    end
    flush()
end

-- On a ready check all windows open at once, so wait a moment and stay silent if somebody else already asked.
function ns.AskReadiness(everybody)
    if not grouped() then return end
    lastRound = GetTime()
    local wait = everybody and math.random() * 3 or 0
    C_Timer.After(wait, function()
        if GetTime() - lastAsk < 5 then return end
        lastAsk = GetTime()
        ns.Send("R~" .. UnitGUID("player") .. "~?", nil, true)
        answer()
    end)
    C_Timer.After(wait + 3.5 + math.random() * 1.5, askMissing)
end

local function read(text)
    local main, buffs, bless = text:match("^([^;]*);([^;]*);([^;]*)$")
    local food, flask, oil = (main or ""):match("^([^,]+),([^,]+),([^,]+)$")
    if not food then return end
    local rep = { at = GetTime(), buffs = {}, blessings = {}, left = {} }
    for key, value in pairs({ food = food, flask = flask, oil = oil }) do
        local code, mins = value:match("^([0-3]):?(%d*)$")
        if not code then return end
        rep[key], rep.left[key] = STATE[code], tonumber(mins) and tonumber(mins) * 60 or nil
    end
    for key, mins in buffs:gmatch("([%w_]+):?(%d*)") do
        rep.buffs[key], rep.left[key] = true, tonumber(mins) and tonumber(mins) * 60 or nil
    end
    for slot in bless:gmatch("%d+") do if ns.BLESSINGS[tonumber(slot)] then rep.blessings[tonumber(slot)] = true end end
    return rep
end

local function answerFor(guid)
    local m = ns.byGuid[guid]
    if not m then return end
    if m.isPlayer then answer() return end
    if not UnitIsVisible(m.unit) then return end
    C_Timer.After(0.3 + math.random() * 2.7, function()
        if fresh(guid, 6) then return end -- somebody else was faster
        local text = pack(ns.byGuid[guid])
        if not text then return end
        local rep = read(text) -- counts as told, so a second question does not get a second answer
        if rep and not (remote[guid] and remote[guid].own and fresh(guid, KEEP)) then remote[guid] = rep end
        send("@" .. guid .. ";" .. text)
    end)
end

ns.OnMessage("R", function(m, rest)
    if rest == "?" then
        lastAsk = GetTime()
        if answering then return end
        answering = true
        C_Timer.After(0.2 + math.random() * 1.5, function() answering = false answer() end)
        return
    end
    local list = rest:match("^N;(.+)$")
    if list then
        for guid in list:gmatch("[^,]+") do
            askedFor[guid] = GetTime()
            answerFor(guid)
        end
        return
    end
    local guid, text = rest:match("^@([^;]+);(.+)$")
    local own = not guid
    guid = guid or m.guid
    if not ns.byGuid[guid] or ns.byGuid[guid].isPlayer then return end
    local rep = read(text or rest)
    if not rep or not own and remote[guid] and remote[guid].own and fresh(guid, KEEP) then return end
    rep.own = own
    remote[guid] = rep
    ns.RefreshReadiness()
end)

ns.On("UNIT_AURA", function(unit) if unit == "player" then dirty = true end end)
ns.Every(function()
    if InCombatLockdown() then return end
    if dirty and GetTime() - lastSent >= 3 then
        dirty = false
        sendOwn(true)
    end
    if win and win:IsVisible() and GetTime() - lastRound >= ROUND then
        lastRound = GetTime()
        askMissing()
    end
end)
