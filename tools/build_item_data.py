"""Builds ItemData.lua: stats, sockets and content stage of TBC items, gems and enchants.

    python tools/build_item_data.py

Only needed to change the item data; the addon ships with the finished file.
Items and gems: https://github.com/wowsims/tbc (MIT). Enchants: the 2.5.3 client tables on https://wago.tools.
Downloads are kept in the temp folder, so a second run is quick.
"""
import csv
import html
import json
import os
import re
import tempfile
import urllib.request

CACHE = os.path.join(tempfile.gettempdir(), "crt-item-data")
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "CrusaderRaidTools", "ItemData.lua")
SIMS = "https://raw.githubusercontent.com/wowsims/tbc/3301fca/"
DB2 = "https://wago.tools/db2/%s/csv?build=2.5.3.42598"

# One letter per stat, so a whole item fits in a short string such as "M30I36P55".
CODE = {
    "Strength": "T", "Agility": "A", "Stamina": "M", "Intellect": "I", "Spirit": "R", "SpellPower": "P", "HealingPower": "H",
    "ArcaneSpellPower": "a", "FireSpellPower": "f", "FrostSpellPower": "r", "HolySpellPower": "h", "NatureSpellPower": "n",
    "ShadowSpellPower": "d", "MP5": "m", "SpellHit": "i", "SpellCrit": "c", "SpellHaste": "s", "AttackPower": "W",
    "RangedAttackPower": "G", "MeleeHit": "e", "MeleeCrit": "C", "MeleeHaste": "E", "ArmorPenetration": "N", "Expertise": "X",
    "Armor": "K", "Defense": "D", "Block": "B", "BlockValue": "V", "Dodge": "O", "Parry": "Y", "Resilience": "Z",
    "FeralAttackPower": "F", "ArcaneResistance": "x", "FireResistance": "x", "FrostResistance": "x", "NatureResistance": "x",
    "ShadowResistance": "x",
}
SLOTS = ["Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger", "Trinket", "Weapon", "Ranged"]
CLASSES = ["Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
ARMOR = ["Cloth", "Leather", "Mail", "Plate"]
WEAPONS = ["Axe", "Dagger", "Fist", "Mace", "OffHand", "Polearm", "Shield", "Staff", "Sword"]
RANGED = ["Bow", "Crossbow", "Gun", "Idol", "Libram", "Thrown", "Totem", "Wand"]
HANDS = ["MainHand", "OneHand", "OffHand", "TwoHand"]
SOCKETS = {"Meta": "M", "Red": "R", "Blue": "B", "Yellow": "Y"}
GEMS = {"Meta": "M", "Red": "R", "Blue": "B", "Yellow": "Y", "Green": "G", "Orange": "O", "Purple": "U", "Prismatic": "S"}

# Player-made epics. They are open to everyone before the first raid and are marked in the addon.
CRAFTED = """
Spellstrike Hood|Spellstrike Pants|Frozen Shadoweave Shoulders|Frozen Shadoweave Robe|Frozen Shadoweave Boots|Spellfire Belt
Spellfire Gloves|Spellfire Robe|Primal Mooncloth Belt|Primal Mooncloth Robe|Primal Mooncloth Shoulders|Battlecast Hood
Battlecast Pants|Whitemend Hood|Whitemend Pants|Girdle of Ruination|Cloak of Darkness|Resolute Cape|Vengeance Wrap|White Remedy Cape
Black Belt of Knowledge|Primalstrike Belt|Primalstrike Bracers|Primalstrike Vest|Windhawk Belt|Windhawk Bracers|Windhawk Hauberk
Ebon Netherscale Belt|Ebon Netherscale Bracers|Ebon Netherscale Breastplate|Netherstrike Belt|Netherstrike Bracers
Netherstrike Breastplate|Thick Netherscale Breastplate|Hood of Primal Life|Belt of the Black Eagle|Monsoon Belt|Boots of the Crimson Hawk
Hurricane Boots|Belt of Natural Power|Belt of Deep Shadow|Boots of Natural Grace|Boots of Utter Darkness|Belt of Blasting
Boots of Blasting|Belt of the Long Road|Boots of the Long Road|Belt of the Guardian|Red Belt of Battle|Boots of the Protector
Red Havoc Boots|Lionheart Blade|Lionheart Champion|Lionheart Executioner|Thunder|Deep Thunder|Stormherald|Dragonmaw|Dragonstrike
Drakefist Hammer|Lunar Crescent|Mooncleaver|Bloodmoon|The Planar Edge|Black Planar Edge|Wicked Edge of the Planes|Blazeguard
Blazefury|Fireguard|Bulwark of Kings|Bulwark of the Ancient Kings|Breastplate of Kings|Twisting Nether Chain Shirt
Embrace of the Twisting Nether|Felfury Gauntlets|Gauntlets of the Iron Tower|Steelgrip Gauntlets|Storm Helm|Helm of the Stalwart Defender
Oathkeeper's Helm|Black Felsteel Bracers|Bracers of the Green Fortress|Blessed Bracers|Felsteel Longblade|Khorium Champion
Fel Edged Battleaxe|Felsteel Reaper|Runic Hammer|Fel Hardened Maul|Eternium Runed Blade|Dirge|Hand of Eternity
Earthpeace Breastplate|Swiftheal Wraps|Swiftheal Mantle|Swiftstrike Bracers|Swiftstrike Shoulders|Living Earth Bindings
Living Earth Shoulders|Bindings of Lightning Reflexes|Shoulders of Lightning Reflexes|Bracers of Nimble Thought|Mantle of Nimble Thought
Dawnsteel Bracers|Dawnsteel Shoulders|Swiftsteel Bracers|Swiftsteel Shoulders|Sunfire Handwraps|Sunfire Robe|Hands of Eternal Light
Robe of Eternal Light|Sun-Drenched Scale Chestguard|Sun-Drenched Scale Gloves|Embrace of the Phoenix|Gloves of Immortal Dusk
Carapace of Sun and Shadow|Leather Chestguard of the Sun|Leather Gauntlets of the Sun|Hard Khorium Battlefists
Hard Khorium Battleplate|Sunblessed Breastplate|Sunblessed Gauntlets|Hammer of Righteous Might|Coronet of Verdant Flame|Tankatronic Goggles
Surestrike Goggles v2.0|Gadgetstorm Goggles|Living Replicator Specs|Deathblow X11 Goggles|Wonderheal XT40 Shades|Magnified Moon Specs
Destruction Holo-gogs|Powerheal 4000 Lens|Justicebringer 2000 Specs|Figurine - Dawnstone Crab|Figurine - Felsteel Boar
Figurine - Living Ruby Serpent|Figurine - Nightseye Panther|Figurine - Talasite Owl
"""

# Average worth of effects the tooltip text cannot be turned into numbers for. These are estimates.
EFFECTS = {
    28579: "W40G40", 28785: "P50", 28789: "P10", 28370: "m8", 28727: "m30", 28823: "m8", 28590: "H30", 30447: "P72H72", 30448: "G30",
    30619: "H35", 30663: "m35", 30664: "W30H25P20", 30720: "P28", 31856: "W120G120P80H80", 31857: "C40c40", 32485: "T35",
    32486: "T60P38H53", 32487: "W100G100", 32488: "s60", 32490: "P90H90", 32491: "W90G90m12", 32492: "C90", 32493: "P130", 32496: "m15",
    32505: "N100", 34427: "W90G90", 34430: "m33", 34470: "P30", 35749: "m10", 35750: "m10", 35748: "M10",
    28429: "T15", 28430: "T18", 28437: "E30", 28438: "E32", 28439: "E35",
}


def fetch(url, name):
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        print("downloading", name)
        request = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 CrusaderRaidTools"})
        with urllib.request.urlopen(request) as answer, open(path + ".part", "wb") as out:
            out.write(answer.read())
        os.replace(path + ".part", path)
    return path


def lines(url, name):
    with open(fetch(url, name), encoding="utf8", newline="") as f:
        return f.read().split("\n")


def number(value):
    return ("%.1f" % value).rstrip("0").rstrip(".")


def encode(stats):
    return "".join(code + number(stats[code]) for code in sorted(stats) if round(stats[code], 1) > 0)


def decode(text):
    return {c: float(n) for c, n in re.findall(r"([A-Za-z])([\d.]+)", text)}


def go_stats(text):
    out = {}
    for key, value in re.findall(r"stats\.(\w+): (-?[\d.]+)", text):
        if key in CODE:
            out[CODE[key]] = out.get(CODE[key], 0) + float(value)
    return out


def pick(line, enum, names):
    m = re.search(r"%s_%s(\w+)" % (enum, enum), line)
    return names.index(m[1]) + 1 if m and m[1] in names else 0


def plain(text):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", text)))


# What a sentence such as "increases your attack power by 278" is about, most specific first.
PHRASES = [
    (r"healing done (?:by spells and effects |by spells )?by up to (\d+) and damage done (?:by spells )?by up to (\d+)", "HP"),
    (r"spell damage by up to (\d+) and healing by up to (\d+)", "PH"),
    (r"(?:damage and healing done by magical spells and effects|spell damage and healing) by (?:up to )?(\d+)", "P=H"),
    (r"spell damage by up to (\d+)", "P"), (r"spell haste rating by (\d+)", "s"), (r"haste rating by (\d+)", "E"),
    (r"attack power by (\d+)", "W=G"), (r"dodge rating by (\d+)", "O"), (r"defense rating by (\d+)", "D"),
    (r"block rating by (\d+)", "B"), (r"block value of your shield by (\d+)", "V"), (r"Spirit by \+?(\d+)", "R"),
    (r"agility by (\d+)", "A"), (r"armor by (\d+)", "K"), (r"ignore (\d+) of your enem", "N"), (r"give you (\d+) armor penetration", "N"),
]


def effects(tooltip):
    """On-use and proc effects as the average bonus over a fight."""
    total = {}
    text = re.sub(r"decreases your .*? by \d+", "", plain(tooltip))
    for part in re.findall(r"(?:Use|Equip|Chance on hit): .*?(?=Use:|Equip:|Chance on hit:|Sell Price|$)", text):
        lasts = re.search(r"(?:for|lasts(?: for)?) (?:the next )?(\d+) sec", part)
        if not lasts or "experience or honor" in part:  # never happens on a raid boss
            continue
        minutes = re.search(r"\((?:(\d+) Min)?(?:, )?(?:(\d+) Sec)? Cooldown\)", part)
        inner = re.search(r"([\d.]+)s cooldown\)", part)
        if part.startswith("Use") and minutes:
            uptime = float(lasts[1]) / (int(minutes[1] or 0) * 60 + int(minutes[2] or 0))
        elif inner:
            uptime = float(lasts[1]) / (float(inner[1]) + 12)  # it takes a while to trigger again
        else:
            continue
        for pattern, codes in PHRASES:
            m = re.search(pattern, part, re.I)
            if m:
                values = [float(v) for v in m.groups()]
                targets = codes.split("=") if "=" in codes else list(codes)
                for i, code in enumerate(targets):
                    total[code] = total.get(code, 0) + values[i if len(values) > 1 else 0] * min(uptime, 1)
                break
    return total


def read_tooltips(wanted):
    out = {}
    for line in lines(SIMS + "assets/item_data/all_item_tooltips.csv", "tooltips.csv"):
        parts = line.split(",", 2)
        if len(parts) == 3 and parts[0].isdigit() and int(parts[0]) in wanted:
            out[int(parts[0])] = json.loads(parts[2])["tooltip"]
    return out


def read_items():
    crafted = {n.strip() for n in CRAFTED.replace("\n", "|").split("|") if n.strip()}
    raw = {}
    for line in lines(SIMS + "sim/core/items/all_items.go", "items.go"):
        m = re.match(r'\s*\{Name: "((?:[^"\\]|\\.)*)", ID: (\d+),', line)
        if m:
            raw[int(m[2])] = (m[1], line)
    tips, out, used = read_tooltips(raw), {}, set()
    for item_id, (name, line) in raw.items():
        def value(key):
            m = re.search(r"\b%s: ([\d.]+)" % key, line)
            return float(m[1]) if m else 0
        quality = {"Uncommon": 2, "Rare": 3, "Epic": 4, "Legendary": 5}.get(re.search(r"ItemQuality_ItemQuality(\w+)", line)[1], 1)
        level, phase = value("Ilvl"), int(value("Phase"))
        if item_id == 29065:  # Justicar Gloves: the source has no phase for this T4 piece
            phase = 1
        if quality < 2 or level < 85:
            continue
        slot = pick(line, "ItemType", SLOTS)
        main = re.search(r" Stats: stats\.Stats\{([^}]*)\}", line)
        stats = go_stats(main[1]) if main else {}
        for code, extra in effects(tips.get(item_id, "")).items():
            stats[code] = stats.get(code, 0) + extra
        for code, extra in decode(EFFECTS.get(item_id, "")).items():
            stats[code] = stats.get(code, 0) + extra
        if value("SwingSpeed"):
            stats["Q"] = (value("WeaponDamageMin") + value("WeaponDamageMax")) / 2 / value("SwingSpeed")
        made = name in crafted
        used |= {name} if made else set()
        # Stage: 9 never a reference, 0 before raiding, 1 Karazhan to Magtheridon, 2 SSC and TK, 3 Hyjal and BT, 4 Zul'Aman, 5 Sunwell.
        stage = phase
        if phase <= 1:
            stage = 0 if made or quality < 4 or level < 115 else 1
        # Scored when somebody wears them, but nobody is measured against them: holiday, quest and test items
        # without a phase, and the weapons that only exist during the Kael'thas fight.
        if (phase == 0 and not made) or 30311 <= item_id <= 30320 or name.startswith("Tom's "):
            stage = 9
        classes = sum(1 << CLASSES.index(c) for c in set(re.findall(r"Class_Class(\w+)", line)) if c in CLASSES)
        sockets = "".join(SOCKETS.get(c, "") for c in re.findall(r"GemColor_GemColor(\w+)", line))
        kind = pick(line, "ArmorType", ARMOR) or pick(line, "WeaponType", WEAPONS) or pick(line, "RangedWeaponType", RANGED)
        head = [slot, kind, pick(line, "HandType", HANDS), classes, stage, 1 if made else 0]
        out[item_id] = "%s;%s;%s;%s" % (",".join(map(str, head)), sockets, encode(stats), name)
    print("crafted names without an item:", sorted(crafted - used))
    return out


def read_gems():
    out = {}
    for line in lines(SIMS + "sim/core/items/all_gems.go", "gems.go"):
        m = re.match(r'\s*\{Name: "((?:[^"\\]|\\.)*)", ID: (\d+),.*?ItemQuality_ItemQuality(\w+), Color: proto\.GemColor_GemColor(\w+),', line)
        if m:
            quality = {"Uncommon": 2, "Rare": 3, "Epic": 4}.get(m[3], 1)
            unique = 1 if "Unique: true" in line else 0
            out[int(m[2])] = "%s,%d,%d;%s;%s" % (GEMS.get(m[4], "S"), quality, unique, encode(go_stats(line)), m[1])
    return out


ENCHANT_WORDS = [
    (r"all stats", "TAMIR"), (r"spell damage and healing|damage and healing", "PH"), (r"healing", "H"),
    (r"(?:damage spells|spell damage|spell power)", "P"), (r"spell crit", "c"), (r"spell hit", "i"), (r"spell haste", "s"),
    (r"attack power", "WG"), (r"crit", "C"), (r"\bhit rating", "e"), (r"haste", "E"), (r"mana (?:regen|restored|per|every)", "m"),
    (r"strength", "T"), (r"agility", "A"), (r"stamina", "M"), (r"intellect", "I"), (r"spirit", "R"), (r"defense", "D"),
    (r"dodge", "O"), (r"parry", "Y"), (r"block value", "V"), (r"block", "B"), (r"resilience", "Z"), (r"expertise", "X"),
    (r"^armor", "K"),
]


def read_enchants():
    # Only what a spell can put on an item for good (effect 53); the table also holds gems and random suffixes.
    permanent = set()
    with open(fetch(DB2 % "SpellEffect", "spelleffect.csv"), encoding="utf8", newline="") as f:
        for row in csv.DictReader(f):
            if row["Effect"] == "53":
                permanent.add(int(row["EffectMiscValue_0"]))
    names = {}
    for line in lines(SIMS + "sim/core/items/all_enchants.go", "enchants.go"):
        m = re.search(r'EffectID: (\d+), Name: "((?:[^"\\]|\\.)*)"', line)
        if m:
            names.setdefault(int(m[1]), (re.sub(r"^Enchant |^\w+ - (?=\w)", "", m[2]), go_stats(line)))
    out = {}
    with open(fetch(DB2 % "SpellItemEnchantment", "enchants.csv"), encoding="utf8", newline="") as f:
        for row in csv.DictReader(f):
            enchant, name = int(row["ID"]), row["Name_lang"].strip()
            if enchant not in permanent or not name:
                continue
            stats = {}
            for amount, words in re.findall(r"(\d+)\s*%?\s*([A-Za-z][A-Za-z ]*)", name):
                for pattern, codes in ENCHANT_WORDS:
                    if re.search(pattern, words.strip(), re.I) and "resist" not in words.lower():
                        for code in codes:
                            stats[code] = stats.get(code, 0) + float(amount)
                        break
            if enchant in names:
                stats = names[enchant][1] or stats
            if "P" in stats and "H" not in stats:
                stats["H"] = stats["P"]  # spell damage from enchants also adds healing
            out[enchant] = "%s;%s" % (encode(stats), name)
    return out


def quote(text):
    return '"%s"' % text.replace("\\'", "'").replace('"', '\\"').replace('\\\\"', '\\"')


def main():
    parts = [
        "-- Made by tools/build_item_data.py, do not edit by hand.",
        "-- Items and gems from https://github.com/wowsims/tbc, Copyright (c) 2022 wowsims team, MIT License.",
        "-- Item: slot, armour or weapon type, hand, classes, stage, crafted; sockets; stats; name.",
        "-- Gem: colour, quality, unique; stats; name. Enchant: stats; name. Stat letters are listed in Audit.lua.",
        "local _, ns = ...", "",
    ]
    for title, data in (("ITEMS", read_items()), ("GEMS", read_gems()), ("ENCHANTS", read_enchants())):
        print(title, len(data))
        parts.append("ns.%s = {" % title)
        parts += ["[%d]=%s," % (key, quote(data[key])) for key in sorted(data)]
        parts += ["}", ""]
    with open(OUT, "w", encoding="utf8", newline="\n") as f:
        f.write("\n".join(parts))
    print("wrote", OUT, os.path.getsize(OUT) // 1024, "KB")


if __name__ == "__main__":
    main()
