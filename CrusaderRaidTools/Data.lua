-- Spell, consumable and default-setting tables.
local _, ns = ...

-- talent = true : only shown once talents (or a cast) confirm the player has it.
-- mod           : talent that shortens the cooldown, with seconds removed per rank.
-- create        : spells that prove a Warlock can make the item.
-- cd            : fallback; the client's own base cooldown is preferred when it reports one.
ns.SPELLS = {
    { key = "INN", name = "Innervate", ids = { 29166 }, class = "DRUID", level = 40, cd = 360, on = true, showTarget = true },
    { key = "REB", name = "Rebirth", ids = { 26994, 20748, 20747, 20742, 20739, 20484 }, class = "DRUID", level = 20, cd = 1200, on = true, showTarget = true },
    { key = "SS", name = "Soulstone", ids = { 27239, 20765, 20764, 20763, 20762, 20707 }, class = "WARLOCK", level = 18, cd = 1800, on = true,
      showTarget = true, item = true, create = { 27238, 20757, 20756, 20755, 20752, 693 } },
    { key = "BL", name = "Bloodlust", ids = { 2825 }, class = "SHAMAN", level = 70, cd = 600, on = true, faction = "Horde" },
    { key = "HERO", name = "Heroism", ids = { 32182 }, class = "SHAMAN", level = 70, cd = 600, on = true, faction = "Alliance" },
    { key = "ANKH", name = "Reincarnation", ids = { 20608, 21169 }, class = "SHAMAN", level = 30, cd = 3600, on = true, whenDead = true,
      mod = { name = "Improved Reincarnation", 600, 1200 } },
    { key = "MT", name = "Mana Tide Totem", ids = { 16190 }, class = "SHAMAN", level = 40, cd = 300, on = true, talent = true },
    { key = "PS", name = "Pain Suppression", ids = { 33206 }, class = "PRIEST", level = 50, cd = 120, on = true, showTarget = true, talent = true },
    { key = "PI", name = "Power Infusion", ids = { 10060 }, class = "PRIEST", level = 40, cd = 180, on = true, showTarget = true, talent = true },
    { key = "FW", name = "Fear Ward", ids = { 6346 }, class = "PRIEST", level = 20, cd = 180, on = true, showTarget = true },
    { key = "SW", name = "Shield Wall", ids = { 871 }, class = "WARRIOR", level = 28, cd = 1800, on = true,
      mod = { name = "Improved Disciplines", 240, 420, 600 } },
    { key = "LS", name = "Last Stand", ids = { 12975 }, class = "WARRIOR", level = 20, cd = 480, on = true, talent = true },
    { key = "BOP", name = "Blessing of Protection", ids = { 10278, 5599, 1022 }, class = "PALADIN", level = 10, cd = 300, on = true, showTarget = true,
      mod = { name = "Guardian's Favor", id = 20174, 60, 120 } },
    { key = "LOH", name = "Lay on Hands", ids = { 27154, 10310, 2800, 633 }, class = "PALADIN", level = 10, cd = 3600, on = true, showTarget = true,
      mod = { name = "Improved Lay on Hands", id = 20234, 600, 1200 } },
    { key = "DI", name = "Divine Intervention", ids = { 19752 }, class = "PALADIN", level = 30, cd = 3600, on = true, showTarget = true },
    { key = "MD", name = "Misdirection", ids = { 34477 }, class = "HUNTER", level = 70, cd = 120, on = true, showTarget = true },
    { key = "TRQ", name = "Tranquility", ids = { 26983, 9863, 9862, 8918, 740 }, class = "DRUID", level = 30, cd = 600, on = false },
    { key = "CR", name = "Challenging Roar", ids = { 5209 }, class = "DRUID", level = 28, cd = 600, on = false },
    { key = "CS", name = "Challenging Shout", ids = { 1161 }, class = "WARRIOR", level = 26, cd = 600, on = false },
}

-- Not a cooldown: decides whether Divine Spirit can be expected in the readiness check.
ns.SPIRIT_PROBE = { key = "DS", name = "Divine Spirit", ids = { 14752 }, class = "PRIEST", talent = true }

ns.FLASKS = { 17626, 17627, 17628, 17629, 28518, 28519, 28520, 28521, 28540, 42735,
    40567, 40568, 40572, 40573, 40575, 40576, 41608, 41609, 41610, 41611, 46837, 46839 }
ns.BATTLE = { 11390, 11406, 11474, 17538, 17539, 26276, 28490, 28491, 28493, 28497, 28501, 28503,
    33720, 33721, 33726, 38954, 45373 }
ns.GUARDIAN = { 3593, 11348, 11371, 11396, 24363, 28502, 28509, 28514, 39625, 39626, 39627, 39628 }
ns.FOOD = { 19705 }

-- One slot per blessing: single and greater version share it.
ns.BLESSINGS = { { 20217, 25898 }, { 19740, 25782 }, { 19742, 25894 }, { 1038, 25895 }, { 19977, 25890 }, { 20911, 25899 } }

-- Blessing slots to offer per class, best first (1 Kings, 2 Might, 3 Wisdom, 4 Salvation, 5 Light, 6 Sanctuary).
ns.BLESSING_ORDER = {
    WARRIOR = { 1, 2, 5, 6 }, ROGUE = { 4, 2, 1, 5 }, HUNTER = { 4, 2, 1, 3, 5 },
    DEFAULT = { 4, 1, 3, 5 }, PALADIN = { 1, 3, 2, 5 }, DRUID = { 1, 3, 2, 5 },
}

-- Control that ends on damage: Polymorph (and variants), Shackle, Freezing Trap, Hibernate, Sap,
-- Repentance, Wyvern Sting, Seduction, Blind.
ns.CROWD_CONTROL = { 12826, 28271, 28272, 10955, 14309, 18658, 11297, 20066, 27068, 6358, 2094 }

-- Spells cast when a weapon oil is applied; they last an hour.
ns.OIL_SECONDS = 3600
ns.OILS = { [25117] = true, [25118] = true, [25119] = true, [25120] = true, [25121] = true, [25122] = true, [25123] = true,
    [28013] = true, [28017] = true, [28898] = true }

-- provider: the buff is only expected when that class is in the group.
ns.RAID_BUFFS = {
    { key = "fort", label = "Fortitude", provider = "PRIEST", ids = { 1243, 21562 } },
    { key = "motw", label = "Mark of the Wild", provider = "DRUID", ids = { 1126, 21849 } },
    { key = "int", label = "Arcane Intellect", provider = "MAGE", ids = { 1459, 23028 }, mana = true },
    { key = "spirit", label = "Divine Spirit", provider = "PRIEST", ids = { 14752, 27681 }, mana = true, probe = true },
    { key = "bless", label = "Paladin blessing", provider = "PALADIN",
      ids = { 20217, 25898, 19740, 25782, 19742, 25894, 1038, 25895, 20911, 25899, 19977, 25890 } },
}
-- Not everybody wants these, so they are off until chosen in the My buffs list, and never count in the raid check.
-- tanks: only offered for tanks. against: cannot be on the same player. except: potions with the same buff name.
ns.EXTRA_BUFFS = {
    { key = "shadow", label = "Shadow Protection", provider = "PRIEST", ids = { 976, 27683 }, except = { 7242, 17548, 28537 } },
    { key = "thorns", label = "Thorns", provider = "DRUID", ids = { 467 }, tanks = true },
    { key = "amplify", label = "Amplify Magic", provider = "MAGE", ids = { 1008 }, against = "dampen" },
    { key = "dampen", label = "Dampen Magic", provider = "MAGE", ids = { 604 }, against = "amplify" },
    { key = "breath", label = "Unending Breath", provider = "WARLOCK", ids = { 5697 } },
    { key = "wbreath", label = "Water Breathing", provider = "SHAMAN", ids = { 131 } },
    { key = "wwalk", label = "Water Walking", provider = "SHAMAN", ids = { 546 } },
}
-- Talents that make a buff stronger, with their highest rank. might and wisdom are blessings 2 and 3.
ns.BUFF_TALENTS = {
    fort = { class = "PRIEST", name = "Improved Power Word: Fortitude", id = 14749, max = 2 },
    spirit = { class = "PRIEST", name = "Improved Divine Spirit", id = 33174, max = 2 },
    motw = { class = "DRUID", name = "Improved Mark of the Wild", id = 17050, max = 5 },
    thorns = { class = "DRUID", name = "Brambles", id = 16836, max = 3 },
    might = { class = "PALADIN", name = "Improved Blessing of Might", id = 20042, max = 5 },
    wisdom = { class = "PALADIN", name = "Improved Blessing of Wisdom", id = 20244, max = 2 },
}
ns.BLESSING_KEY = { [2] = "might", [3] = "wisdom" }
ns.NO_MANA = { WARRIOR = true, ROGUE = true }

ns.ICON = "Interface\\Icons\\Spell_Holy_CrusaderStrike" -- quick bar and minimap

-- What somebody without any saved settings starts with instead, to keep the screen quiet.
ns.FIRST_START = { barExpandable = true, buffList = false }

ns.DEFAULTS = {
    shown = true, locked = false, clickThrough = false, visibility = "always",
    width = 210, rowHeight = 20, spacing = 1, groupGap = 5, maxRows = 20, scale = 1,
    fontSize = 12, font = "Friz Quadrata", outline = false, texture = "Flat",
    bgAlpha = 0.35, rowAlpha = 0.45, barAlpha = 0.55,
    showTitle = true, groupHeaders = false, growUp = false, classNames = true, showBars = true,
    showUnknown = false, hideReady = false, hideOffline = false, readyFirst = true,
    readyText = "Ready", announceCasts = "off", readyCheck = true, autoCombatLog = true, showTargets = true, trackOils = true, onlyMine = false, minimap = true, minimapAngle = 210,
    ccBreaks = "self",
    -- Shared by the cooldowns, Mana and My buffs, except for windows with a look of their own (see ns.SyncLook).
    lookFont = "Friz Quadrata", lookTexture = "Flat", lookFontSize = 12, lookOutline = false, lookClassNames = true,
    ownLook = false, manaOwnLook = false, buffOwnLook = false,
    -- My buffs and Mana have the same settings as the cooldowns above, with their own prefix (see ns.OptionKey).
    buffList = true, buffWhere = "group", buffLocked = false, buffPally = true, buffSoon = 3, buffHideFar = false,
    buffWidth = 170, buffRowHeight = 20, buffSpacing = 1, buffMaxRows = 15, buffScale = 1, buffFontSize = 12, buffFont = "Friz Quadrata",
    buffOutline = false, buffBgAlpha = 0.6, buffRowAlpha = 0.85, buffClassNames = true,
    manaShown = true, manaWhere = "group", manaLocked = false, manaClickThrough = false, manaLowFirst = true, manaHideOffline = true,
    manaHideDead = false, manaStatus = true, manaDisplay = "bars_text", manaText = "percent", manaBarColor = "mana", manaLow = 0.3,
    manaWidth = 170, manaRowHeight = 18, manaSpacing = 1, manaMaxRows = 15, manaScale = 1, manaFontSize = 12, manaFont = "Friz Quadrata",
    manaOutline = false, manaTexture = "Flat", manaBgAlpha = 0.35, manaRowAlpha = 0.45, manaBarAlpha = 0.7, manaShowTitle = true,
    manaGrowUp = false, manaClassNames = true, manaShowIcons = true,
    manaHealers = true, manaMages = false, manaShadow = false, manaBalance = false, manaShamans = false, manaPaladins = false,
    manaHunters = false, manaWarlocks = false,
    autoInvite = false, inviteWords = "inv, invite",
    inviteWhisper = true, inviteGuild = true, inviteOfficer = false, inviteSay = false, inviteChannels = "",
    inviteGuildOnly = true, inviteRank = 3, autoAssist = false, assistRank = 1, assistNames = "",
    summonOn = true, summonPopup = true, summonWhispers = false, summonWords = "123", summonRange = 30,
    summonText = "click to make %s appear", summonWhisperText = "summoning you", summonAnnounceWhisper = true, summonAnnounceYell = true, summonAnnounceSay = true, summonAnnounceRaid = true,
    auditContent = "AUTO", auditEveryone = false, auditPostTo = "GROUP", auditPostMissing = true, auditPostEnchants = true, auditPostGems = true, auditPostGear = false,
    pullAnnounce = "self", lootLog = true, lootTooltip = true, lootTrade = true,
    lootWindow = true, lootQuick = true, lootAnnounce = false, lootScale = 1, lootDE = "", lootBank = "", lootAutoML = false, lootBossML = false, lootML = "", lootThreshold = 0, lootConfirm = "all",
    lootWidth = 290, lootRowHeight = 36, lootSpacing = 2, lootBgAlpha = 1, lootRowAlpha = 1, lootFont = "Friz Quadrata", lootFontSize = 12, lootOutline = false,
    lootOwnLook = false, lootQualityBar = true, lootNotes = true, lootOpenAt = "game",
    rollSeconds = 20, rollMS = 100, rollOS = 99, rollAllowOS = true, rollPlusMS = false, rollPlusOS = false, rollCountSR = false, rollTies = true,
    rollCount = true, rollWarning = true, rollPopup = true, rollBagClick = true, rollWho = "ml", rollCouncil = false, rollReset = true,
    markKeep = false, markHover = false, markPacks = false, markSweep = true, markSlave = false, markBar = true, markWhere = "group", markBarOpen = false,
    markBarIcons = true, markBarClear = true, markBarMore = true, markBarScale = 1, markBarSize = 20, markBarBgAlpha = 0.85, markBarLayout = "row", markBarLocked = false,
    markKey = "ALT", markOrder = "skull, cross, moon, square, triangle, diamond, circle, star",
    barShown = true, barWhere = "always", barLocked = false, barExpandable = false, barExpanded = false, barStyle = "text", barLayout = "row", barSize = 26, barBgAlpha = 0.5,
    menuStyle = "text", lastPage = "audit",
}

ns.FONTS = {
    { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
    { "Arial Narrow", "Fonts\\ARIALN.TTF" },
    { "Morpheus", "Fonts\\MORPHEUS.TTF" },
    { "Skurri", "Fonts\\SKURRI.TTF" },
}
ns.TEXTURES = {
    { "Flat", "Interface\\Buttons\\WHITE8X8" },
    { "Blizzard", "Interface\\TargetingFrame\\UI-StatusBar" },
    { "Raid", "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" },
}
