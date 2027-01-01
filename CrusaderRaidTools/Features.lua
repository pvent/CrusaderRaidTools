-- Functions that can be switched off. Their files name them with ns.Feature, and Core then skips their events and commands.
local _, ns = ...

-- opens: functions that open or post something, which answer with a hint while it is off. frames: windows to close.
ns.FEATURES = {
    { key = "cooldowns", label = "Cooldown tracker", tip = "Raid cooldowns on the screen, and the message when one is used" },
    { key = "mana", label = "Mana window", tip = "Mana of your healers" },
    { key = "buffs", label = "My buffs", tip = "The click-to-cast list of missing buffs" },
    { key = "check", label = "Raid check", tip = "Food, flasks and buffs, also on a ready check", opens = { "ShowReadiness", "PostReadiness" } },
    { key = "audit", label = "Prep audit", tip = "Gear, enchants and gems of the group", opens = { "ShowAudit", "ShowAuditDetails", "AuditSummary", "AuditByName", "AuditTarget" },
        frames = { "AuditDetails" } },
    { key = "assign", label = "Boss assignments", tip = "Who does what on each boss", opens = { "ShowAssign" } },
    { key = "bless", label = "Blessings", tip = "Paladin blessings, shared with PallyPower", opens = { "ShowBlessings" } },
    { key = "marks", label = "Raid marks", tip = "Marks page, marks bar and automatic marks", opens = { "ShowMarks" }, frames = { "MarkPopup" } },
    { key = "rolls", label = "Loot window and rolls", tip = "Loot window, rolls, soft reserves, bag rolls, master loot", opens = { "ShowReserves", "ShowBagLoot" },
        frames = { "RollPopup", "Distribute", "BagLoot", "Assigned" } },
    { key = "loot", label = "Loot history", tip = "Who got what, and best for whom. Items you hand out still count for rolls", opens = { "ShowLoot" }, frames = { "Owner" } },
    { key = "invites", label = "Invites and Raid-Helper", tip = "Keyword and guild invites, automatic assist, lists and groups", opens = { "ShowImport", "InviteGuild", "SetInviteWords", "ArrangeGroups" } },
    { key = "regroup", label = "Disband and reinvite", tip = "Empty the group and bring it back", opens = { "Disband", "Reinvite" } },
    { key = "summon", label = "Summon queue", tip = "Warlocks: who asks for a summon", opens = { "ShowSummon" } },
    { key = "cc", label = "Crowd control breaks", tip = "Who broke a sheep, trap or shackle", opens = { "ShowBreaks" } },
    { key = "pull", label = "Who pulled", tip = "First contact with a boss", opens = { "SayPull" } },
}

for _, f in ipairs(ns.FEATURES) do
    for _, name in ipairs(f.opens or {}) do
        local fn = ns[name]
        ns[name] = function(...)
            if ns.FeatureOn(f.key) then return fn(...) end
            ns.SayOff(f.key)
        end
    end
end

function ns.SayOff(key)
    for _, f in ipairs(ns.FEATURES) do
        if f.key == key then ns.Say(f.label .. " is switched off. Options -> Features turns it on again.") end
    end
end

function ns.SetFeature(key, on)
    if ns.FeatureOn(key) == on then return end
    if not on then -- while it still works
        if key == "rolls" and ns.Rolling() and ns.Session().mine then ns.CancelRoll() end
        ns.CloseFeaturePage(key)
        for _, f in ipairs(ns.FEATURES) do
            for _, name in ipairs(f.key == key and f.frames or {}) do
                local frame = _G["CrusaderRaidTools" .. name]
                if frame then frame:Hide() end
            end
        end
    end
    ns.db.off[key] = not on or nil
    ns.FeatureChanged(key, on)
end
