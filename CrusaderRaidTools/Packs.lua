-- Suggested marks for raid trash and boss adds, per raid. Names as in the English client.
-- They are only the starting point: what is changed in the marks window is saved in ns.db.packs.
-- "skull, cross": the first of these mobs gets skull, the second cross. Usual meaning: skull and cross die first,
-- moon and square are controlled, triangle and diamond are tanked.
local _, ns = ...

ns.PACK_TIERS = {
    { label = "T4", raids = {
        { key = "KARA", label = "Karazhan", maps = { 532 }, mobs = {
            { "Spectral Stable Hand", "skull, cross" }, { "Spectral Charger", "square, triangle" }, { "Spectral Stallion", "moon, diamond" },
            { "Ghostly Steward", "skull, cross" }, { "Phantom Valet", "skull" }, { "Spectral Retainer", "moon" },
            { "Spectral Sentry", "skull, cross" }, { "Phantom Guardsman", "moon, square" },
            { "Night Mistress", "skull, cross" }, { "Concubine", "moon, square" }, { "Wanton Hostess", "triangle, diamond" },
            { "Skeletal Usher", "skull, cross" }, { "Ghostly Philanthropist", "skull, cross" }, { "Spectral Performer", "moon, square" },
            { "Ghastly Haunt", "skull, cross" }, { "Trapped Soul", "moon, square" },
            { "Arcane Protector", "skull" }, { "Magical Horror", "skull" }, { "Arcane Anomaly", "skull, cross" },
            { "Sorcerous Shade", "skull" }, { "Spell Shade", "cross, moon, square" }, { "Mana Warp", "skull, cross" },
            { "Ethereal Spellfilcher", "skull" }, { "Ethereal Thief", "cross, moon" }, { "Shadow Pillager", "skull" }, { "Homunculus", "cross, moon, square" },
            { "Greater Fleshbeast", "skull" }, { "Fleshbeast", "cross, square" },
            { "Lady Keira Berrybuck", "skull" }, { "Lady Catriona Von'Indi", "skull" }, { "Baroness Dorothea Millstipe", "cross" },
            { "Lord Crispin Ference", "moon" }, { "Baron Rafe Dreuger", "moon" }, { "Lord Robin Daris", "square" },
        } },
        { key = "LAIR", label = "Gruul's Lair", maps = { 565 }, mobs = {
            { "Gronn-Priest", "skull, cross" }, { "Lair Brute", "square, triangle" },
            { "Blindeye the Seer", "skull" }, { "Olm the Summoner", "cross" }, { "Kiggler the Crazed", "square" }, { "Krosh Firehand", "moon" },
            { "High King Maulgar", "triangle" },
        } },
        { key = "MAG", label = "Magtheridon", maps = { 544 }, mobs = {
            { "Hellfire Warder", "skull, cross, square" }, { "Hellfire Channeler", "skull, cross, square, moon, triangle" }, { "Burning Abyssal", "diamond, circle, star" },
        } },
    } },
    { label = "T5", raids = {
        { key = "SSC", label = "Serpentshrine Cavern", maps = { 548 }, mobs = {
            { "Coilfang Hate-Screamer", "skull, cross" }, { "Coilfang Beast-Tamer", "skull" }, { "Serpentshrine Sporebat", "square, triangle" },
            { "Vashj'ir Honor Guard", "skull, cross" }, { "Greyheart Tidecaller", "skull, cross" }, { "Greyheart Nether-Mage", "moon, square" },
            { "Greyheart Shield-Bearer", "triangle, diamond" }, { "Greyheart Skulker", "circle, star" }, { "Greyheart Technician", "square" },
            { "Coilfang Priestess", "skull, cross" }, { "Coilfang Fathom-Witch", "moon, square" }, { "Coilfang Serpentguard", "triangle, diamond" }, { "Coilfang Shatterer", "circle, star" },
            { "Tidewalker Shaman", "skull, cross" }, { "Tidewalker Hydromancer", "moon, square" }, { "Tidewalker Depth-Seer", "triangle" },
            { "Tidewalker Harpooner", "diamond" }, { "Tidewalker Warrior", "circle, star" },
            { "Greyheart Spellbinder", "skull, cross, moon" }, { "Underbog Colossus", "skull" },
            { "Fathom-Guard Caribdis", "skull" }, { "Fathom-Guard Tidalvess", "cross" }, { "Fathom-Guard Sharkkis", "square" },
            { "Coilfang Elite", "triangle, diamond" }, { "Coilfang Strider", "star" }, { "Tainted Elemental", "skull" },
        } },
        { key = "TK", label = "Tempest Keep", maps = { 550 }, mobs = {
            { "Star Scryer", "skull" }, { "Astromancer", "moon" }, { "Bloodwarder Vindicator", "cross" }, { "Bloodwarder Legionnaire", "triangle, diamond" },
            { "Bloodwarder Marshal", "square" }, { "Bloodwarder Squire", "circle, star" },
            { "Tempest Falconer", "skull" }, { "Phoenix-Hawk", "cross" }, { "Phoenix-Hawk Hatchling", "square, triangle" },
            { "Tempest-Smith", "skull" }, { "Crystalcore Devastator", "square" }, { "Crystalcore Sentinel", "triangle, diamond" }, { "Crystalcore Mechanic", "cross, moon" },
            { "Nether Scryer", "skull" }, { "Astromancer Lord", "cross" },
            { "Crimson Hand Inquisitor", "skull" }, { "Crimson Hand Battle Mage", "cross, moon" }, { "Crimson Hand Blood Knight", "square, triangle" }, { "Crimson Hand Centurion", "diamond, circle" },
            { "Solarium Priest", "skull, cross" },
            { "Thaladred the Darkener", "skull" }, { "Lord Sanguinar", "cross" }, { "Grand Astromancer Capernian", "moon" }, { "Master Engineer Telonicus", "square" },
        } },
    } },
    { label = "Zul'Aman", raids = {
        { key = "ZA", label = "Zul'Aman", maps = { 568 }, mobs = {
            { "Amani'shi Medicine Man", "skull, cross" }, { "Amani'shi Axe Thrower", "moon" }, { "Amani'shi Tribesman", "square, triangle" }, { "Amani'shi Warbringer", "diamond" },
            { "Amani'shi Wind Walker", "skull, cross" }, { "Amani'shi Protector", "triangle, diamond" }, { "Amani'shi Tempest", "skull" }, { "Amani'shi Lookout", "skull" },
            { "Amani'shi Flame Caster", "skull, cross" }, { "Amani'shi Guardian", "square, triangle" }, { "Amani'shi Trainer", "moon" }, { "Amani Dragonhawk", "diamond, circle" },
            { "Amani'shi Handler", "skull, cross" }, { "Amani'shi Beast Tamer", "moon, square" }, { "Amani Elder Lynx", "triangle" }, { "Amani Lynx", "diamond, circle" },
            { "Amani'shi Berserker", "skull, cross" },
            { "Alyson Antille", "skull" }, { "Lord Raadan", "moon" }, { "Darkheart", "cross" }, { "Fenstalker", "moon" }, { "Gazakroth", "skull" },
            { "Koragg", "square" }, { "Slither", "moon" }, { "Thurg", "square" },
        } },
    } },
    { label = "T6", raids = {
        { key = "HYJAL", label = "Hyjal Summit", maps = { 534 }, mobs = {
            { "Shadowy Necromancer", "skull, cross, moon, square" }, { "Banshee", "triangle, diamond" }, { "Crypt Fiend", "circle, star" },
            { "Frost Wyrm", "skull" }, { "Giant Infernal", "square, triangle" }, { "Fel Stalker", "circle, star" },
        } },
        { key = "BT", label = "Black Temple", maps = { 564 }, mobs = {
            { "Coilskar Sea-Caller", "skull" }, { "Coilskar Soothsayer", "cross" }, { "Coilskar Harpooner", "moon" }, { "Coilskar General", "triangle" }, { "Coilskar Wrangler", "square" },
            { "Aqueous Lord", "skull" }, { "Leviathan", "triangle" }, { "Dragon Turtle", "diamond" },
            { "Dragonmaw Wyrmcaller", "skull, cross" }, { "Dragonmaw Sky Stalker", "moon, square" }, { "Dragonmaw Wind Reaver", "skull, cross" }, { "Illidari Fearbringer", "triangle" },
            { "Bonechewer Taskmaster", "skull" },
            { "Ashtongue Mystic", "skull, cross" }, { "Ashtongue Stormcaller", "moon" }, { "Ashtongue Primalist", "square" }, { "Ashtongue Stalker", "circle, star" }, { "Ashtongue Battlelord", "triangle, diamond" },
            { "Illidari Nightlord", "skull" }, { "Illidari Heartseeker", "cross" }, { "Illidari Defiler", "moon, square" }, { "Illidari Boneslicer", "circle, star" }, { "Illidari Centurion", "triangle, diamond" },
            { "Shadowmoon Blood Mage", "skull, cross" }, { "Shadowmoon Deathshaper", "moon" }, { "Shadowmoon Reaver", "square" }, { "Shadowmoon Champion", "triangle" },
            { "Shadowmoon Houndmaster", "skull" }, { "Shadowmoon Weapon Master", "skull" }, { "Shadowmoon Soldier", "square, triangle" }, { "Hand of Gorefiend", "diamond" }, { "Wrathbone Flayer", "cross" },
            { "Bonechewer Blood Prophet", "skull, cross" }, { "Bonechewer Blade Fury", "moon, square" }, { "Bonechewer Shield Disciple", "triangle, diamond" }, { "Bonechewer Behemoth", "skull" }, { "Mutant War Hound", "circle, star" },
            { "Priestess of Dementia", "skull" }, { "Priestess of Delight", "skull" }, { "Sister of Pleasure", "cross" }, { "Sister of Pain", "square" }, { "Spellbound Attendant", "moon" },
            { "Illidari Archon", "skull" }, { "Illidari Battle-mage", "moon, square" }, { "Illidari Blood Lord", "triangle, diamond" }, { "Illidari Assassin", "circle, star" }, { "Promenade Sentinel", "skull" },
            { "Lady Malande", "skull" }, { "Gathios the Shatterer", "triangle" }, { "High Nethermancer Zerevor", "moon" }, { "Veras Darkshadow", "square" },
        } },
    } },
    { label = "Sunwell", raids = {
        { key = "SWP", label = "Sunwell Plateau", maps = { 580 }, mobs = {
            { "Sunblade Dawn Priest", "skull, cross" }, { "Sunblade Dusk Priest", "cross, moon" }, { "Sunblade Arch Mage", "moon, square" }, { "Sunblade Cabalist", "skull, cross" },
            { "Sunblade Slayer", "diamond" }, { "Sunblade Vindicator", "triangle, diamond" }, { "Sunblade Protector", "circle, star" },
            { "Priestess of Torment", "skull" }, { "Painbringer", "square" }, { "Doomfire Destroyer", "cross" }, { "Apocalypse Guard", "triangle, diamond" },
            { "Chaos Gazer", "skull" }, { "Oblivion Mage", "moon, cross" }, { "Cataclysm Hound", "square" },
            { "Shadowsword Soulbinder", "skull" }, { "Shadowsword Lifeshaper", "cross" }, { "Shadowsword Manafiend", "moon" }, { "Shadowsword Assassin", "circle" },
            { "Shadowsword Vanquisher", "triangle, diamond" }, { "Shadowsword Commander", "skull" }, { "Shadowsword Guardian", "triangle" },
            { "Shadowsword Berserker", "square, triangle" }, { "Shadowsword Fury Mage", "skull, moon" }, { "Void Sentinel", "cross" },
            { "Hand of the Deceiver", "skull, cross, square" },
        } },
    } },
}
