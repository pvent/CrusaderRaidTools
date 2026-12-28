-- /crt version: which version everybody in the group runs, for bug reports.
local ADDON, ns = ...

local WAIT = 5
local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
local VERSION = meta and meta(ADDON, "Version") or "?"

local versions = {} -- [guid] = version
local asking

ns.OnMessage("V", function(m, rest)
    if rest == "?" then
        C_Timer.After(math.random() * 2, function() ns.Send("V~" .. UnitGUID("player") .. "~" .. VERSION) end)
    elseif rest:find("^[%w%.%-]+$") then
        versions[m.guid] = rest
    end
end)

local function report()
    asking = nil
    local groups, order, old, none = {}, {}, {}, {}
    for _, m in ipairs(ns.roster) do
        local v = m.isPlayer and VERSION or versions[m.guid]
        if v then
            if not groups[v] then groups[v], order[#order + 1] = {}, v end
            table.insert(groups[v], m.name)
        elseif m.online then
            table.insert(ns.spoke[m.guid] and old or none, m.name)
        end
    end
    table.sort(order, function(a, b) return a > b end)
    local function line(label, names)
        if #names == 0 then return end
        table.sort(names)
        ns.Say(string.format("%s (%d): %s", label, #names, table.concat(names, ", ")))
    end
    for _, v in ipairs(order) do line("|cff66d973" .. v .. "|r", groups[v]) end
    line("|cffffd133Older than 2.14|r", old)
    line("|cff999999No answer|r", none)
end

ns.Command("version", function()
    ns.Say("Your version: " .. VERSION)
    if asking or not IsInGroup() and not IsInRaid() then return end
    asking = true
    wipe(versions)
    ns.Send("V~" .. UnitGUID("player") .. "~?")
    ns.Send("Q") -- older versions do not know the question, but they answer this one
    ns.Say("Asking the group, a few seconds ...")
    C_Timer.After(WAIT, report)
end)
