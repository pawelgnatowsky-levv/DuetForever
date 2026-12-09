#!/usr/bin/env python3
"""Generate DuetForever/RecipeData.lua (vanilla/Classic Era recipe database) from open data.

Sources (facts only: spell/item/NPC/quest ids, skill levels, source types, NPC names and zones):
  1. refaim/LibCrafts-1.0 (MIT, (c) 2024 Roman Kharitonov) - vanilla crafts: craft spell id, result item,
     required skill, recipe item ids, how the spell/recipe is obtained. Turtle WoW blocks are ignored.
     https://github.com/refaim/LibCrafts-1.0
  2. Sweepi/ARL_WotLK = Ackis Recipe List 2.01 database (All Rights Reserved; no code or text copied, only
     facts: which NPC/quest/faction gives which recipe, NPC names and zones).
     https://github.com/Sweepi/ARL_WotLK

Usage:  python3 scripts/gen_recipes.py --fetch /tmp/df_recipes_src      # download the sources (raw.githubusercontent.com)
        python3 scripts/gen_recipes.py /tmp/df_recipes_src DuetForever/RecipeData.lua
Recipe NAMES are not stored; the addon resolves them at runtime in the game's locale.
"""
import os, re, sys, urllib.request

LC = "https://raw.githubusercontent.com/refaim/LibCrafts-1.0/master/Professions/%s.lua"
ARL = "https://raw.githubusercontent.com/Sweepi/ARL_WotLK/master/%s.lua"
# profession name -> (LibCrafts file, ARL file)
PROFS = [("Alchemy", "Alchemy", "Alchemy"), ("Blacksmithing", "Blacksmithing", "Blacksmithing"),
         ("Enchanting", "Enchanting", "Enchanting"), ("Engineering", "Engineering", "Engineering"),
         ("Leatherworking", "Leatherworking", "Leatherworking"), ("Tailoring", "Tailoring", "Tailoring"),
         ("Cooking", "Cooking", "Cooking"), ("First Aid", "FirstAid", "FirstAid"), ("Mining", "Mining", "Smelting")]
ARL_LOOKUPS = ["Vendor", "Mob", "Quest", "Trainer", "Reputation", "Custom"]

# zones that exist in Classic Era; NPCs elsewhere (Outland, Northrend, ...) are not shown as locations
VANILLA_ZONES = set("""Alterac Mountains|Arathi Highlands|Ashenvale|Azshara|Badlands|Blackrock Depths|Blackrock Mountain|Blackrock Spire|Blackwing Lair|Blasted Lands|Burning Steppes|Darkshore|Darnassus|Deadmines|Desolace|Dire Maul|Dun Morogh|Durotar|Duskwood|Dustwallow Marsh|Eastern Plaguelands|Elwynn Forest|Felwood|Feralas|Gnomeregan|Hillsbrad Foothills|Hinterlands|The Hinterlands|Ironforge|Loch Modan|Maraudon|Molten Core|Moonglade|Mulgore|Naxxramas|Onyxia's Lair|Orgrimmar|Razorfen Downs|Razorfen Kraul|Redridge Mountains|Ruins of Ahn'Qiraj|Scarlet Monastery|Scholomance|Searing Gorge|Silithus|Silverpine Forest|Stonetalon Mountains|Stormwind City|Stranglethorn Vale|Stratholme|Swamp of Sorrows|Tanaris|Teldrassil|Temple of Ahn'Qiraj|The Barrens|Barrens|Thousand Needles|Thunder Bluff|Tirisfal Glades|Uldaman|Undercity|Un'Goro Crater|Wailing Caverns|Western Plaguelands|Westfall|Wetlands|Winterspring|Zul'Farrak|Zul'Gurub|Shadowfang Keep|The Stockade|Blackfathom Deeps|Ragefire Chasm|Sunken Temple|The Temple of Atal'Hakkar|Kalimdor|Eastern Kingdoms|Stormwind|Zephras Isle|The Deadmines|Deadwind Pass""".split("|"))

# ARL "custom" acquire ids that occur for vanilla recipes (text is ours; id meaning from the ARL data comments)
CUSTOM = {
    8: ("T", "Learned automatically / starter recipe"), 9: ("T", "Crafted by engineers"),
    10: ("Q", "Onyxia head quest chain (Onyxia's Lair)"), 11: ("D", "Edge of Madness (Zul'Gurub)"),
    13: ("Q", "Henry Stern quest (Razorfen Downs)"), 16: ("D", "Gnomeregan (Engineering)"),
    17: ("W", "Floor item in Blackrock Depths"), 22: ("D", "Random drop in Temple of Ahn'Qiraj"),
    23: ("W", "Dire Maul cache"), 25: ("W", "Random room item in Blackrock Depths"),
    26: ("D", "Random drop in Molten Core"), 30: ("W", "Book spawn in Scholomance"),
    31: ("W", "Stratholme blacksmith plans"), 32: ("W", "Dire Maul tribute"),
}
TYPE_NAME = {"T": "trainer", "V": "vendor", "D": "drop", "Q": "quest", "R": "reputation", "W": "world", "U": "unknown"}
ORDER = "TVRQDWU"


def fetch(dest):
    os.makedirs(dest, exist_ok=True)
    jobs = [(LC % lc, "lc_%s.lua" % lc) for _, lc, _ in PROFS]
    jobs += [(ARL % ("Database/" + a), "arl_%s.lua" % a) for _, _, a in PROFS]
    jobs += [(ARL % ("Database/" + n), "arl_%s.lua" % n) for n in ARL_LOOKUPS]
    jobs += [(ARL % "Constants", "arl_Constants.lua")]
    for url, name in jobs:
        with urllib.request.urlopen(url, timeout=60) as r:
            open(os.path.join(dest, name), "wb").write(r.read())
        print("fetched", name)


def rd(d, n):
    return open(os.path.join(d, n), encoding="utf-8", errors="replace").read()


def ascii_(s):
    return s.encode("ascii", "ignore").decode().replace("|", "/").replace(";", ",").replace('"', "'").replace("@", " ").strip()


def parse_lc(text):
    """-> list of dicts for vanilla crafts (the turtle_wow block at the end is dropped)"""
    cut = text.find("if lib.env.is_turtle_wow")
    if cut >= 0:
        text = text[:cut]
    out = []
    for m in re.finditer(r"module:NewCraft\((\d+),\s*\"((?:[^\"\\]|\\.)*)\",\s*(\d+),\s*\{([^}]*)\}\)(.*?):Save\(\)", text, re.S):
        spell, _name, skill, srcs, body = int(m[1]), m[2], int(m[3]), m[4], m[5]
        res = re.search(r":SetResult\((\d+)\)", body)
        recs = []
        for r in re.finditer(r":AddRecipe\((\d+),\s*[\w.]+,\s*\{([^}]*)\}\)", body):
            recs.append((int(r[1]), re.findall(r"RecipeSource\.(\w+)", r[2])))
        out.append(dict(spell=spell, skill=skill, spellsrc=re.findall(r"SpellSource\.(\w+)", srcs),
                        item=int(res[1]) if res else 0, recipes=recs))
    return out


def lookup(text, pat):
    d = {}
    for m in re.finditer(pat, text):
        d[int(m[1])] = m
    return d


def faction_tag(f):
    return {"1": " [Alliance]", "2": " [Horde]"}.get(str(f).strip(), "")


def parse_arl(d):
    vend, mob, trn = {}, {}, {}
    npc = r"\(\s*(?:DB,\s*)?(\d+),\s*(?:L|BB)\[\"([^\"]+)\"\],\s*BZ\[\"([^\"]+)\"\](?:,\s*[\d.]+,\s*[\d.]+(?:,\s*(\w+))?)?"
    for name, store in (("Vendor", vend), ("Mob", mob), ("Trainer", trn)):
        t = rd(d, "arl_%s.lua" % name)
        for m in re.finditer(r"(?:AddVendor|AddMob|addLookupList)" + npc, t):
            f = m[4] or ""
            f = {"ALLIANCE": "1", "HORDE": "2", "NEUTRAL": "0"}.get(f, f)
            store[int(m[1])] = (ascii_(m[2]), ascii_(m[3]), f)
    quest = {}
    for m in re.finditer(r"AddQuest\((\d+),\s*BZ\[\"([^\"]+)\"\],\s*[\d.]+,\s*[\d.]+,\s*(\w+)\)", rd(d, "arl_Quest.lua")):
        quest[int(m[1])] = (ascii_(m[2]), {"ALLIANCE": "1", "HORDE": "2"}.get(m[3], "0"))
    rep = {}
    for m in re.finditer(r"addLookupList\(DB,\s*(\d+),\s*BFAC\[\"([^\"]+)\"\]", rd(d, "arl_Reputation.lua")):
        rep[int(m[1])] = m[2]
    consts = rd(d, "arl_Constants.lua")
    fac_block = consts[consts.find("private.faction_ids"):]
    fac_block = fac_block[:fac_block.find("}")]
    fac = {m[1]: int(m[2]) for m in re.finditer(r"\[\"(\w+)\"\]\s*=\s*(\d+)", fac_block)}
    return vend, mob, trn, quest, rep, fac


def parse_arl_prof(text):
    """spell -> dict(kind -> list of arg lists)"""
    acq = {}
    for m in re.finditer(r"self:AddRecipe(Trainer|Vendor|LimitedVendor|RepVendor|MobDrop|Quest|WorldDrop|Acquire)\(([^)]*)\)", text):
        args = [a.strip() for a in m[2].split(",") if a.strip()]
        if not args or not args[0].isdigit():
            continue
        acq.setdefault(int(args[0]), {}).setdefault(m[1], []).append(args[1:])
    return acq


def npc_texts(ids, table, limit=3):
    """-> (texts, extra_count) using vanilla zones only; neutral/own faction first"""
    seen, vals = set(), []
    for i in ids:
        e = table.get(i)
        if not e or e[1] not in VANILLA_ZONES or i in seen:
            continue
        seen.add(i)
        vals.append(e)
    # one entry per (name, zone)
    uniq = []
    for e in vals:
        if e not in uniq:
            uniq.append(e)
    out = ["%s (%s)%s" % (n, z, faction_tag(f)) for n, z, f in uniq[:limit]]
    return out, max(0, len(uniq) - limit)


def build(d, out_path):
    vend, mob, trn, quest, rep, fac = parse_arl(d)
    rep_by_name = {k: rep.get(v, k.title()) for k, v in fac.items()}
    REPLV = {"FRIENDLY": "Friendly", "HONORED": "Honored", "REVERED": "Revered", "EXALTED": "Exalted"}
    rows_by_prof, stats, zones_seen = {}, {}, set()
    for pname, lc, arl in PROFS:
        crafts = parse_lc(rd(d, "lc_%s.lua" % lc))
        acq = parse_arl_prof(rd(d, "arl_%s.lua" % arl))
        rows = []
        for c in crafts:
            a = acq.get(c["spell"], {})
            ents = []  # (type, text)
            if "Trainer" in a:
                ids = [int(x) for args in a["Trainer"] for x in args if x.isdigit()]
                tx, more = npc_texts(ids, trn)
                ents.append(("T", "Trainer: " + ", ".join(tx) + (" +%d more" % more if more else "") if tx else "Trainer"))
            if "Vendor" in a or "LimitedVendor" in a:
                ids = [int(x) for args in a.get("Vendor", []) for x in args if x.isdigit()]
                for args in a.get("LimitedVendor", []):
                    ids += [int(x) for x in args[0::2] if x.isdigit()]
                tx, more = npc_texts(ids, vend)
                ents.append(("V", "Vendor: " + ", ".join(tx) + (" +%d more" % more if more else "") if tx else "Vendor"))
            for args in a.get("RepVendor", []):
                fname = args[0].split(".")[-1]
                lvl = REPLV.get(args[1].split(".")[-1], args[1])
                ids = [int(x) for x in args[2:] if x.isdigit()]
                tx, more = npc_texts(ids, vend, 2)
                ents.append(("R", "%s - %s%s" % (rep_by_name.get(fname, fname.title()), lvl, (": " + ", ".join(tx)) if tx else "")))
            if "MobDrop" in a:
                ids = [int(x) for args in a["MobDrop"] for x in args if x.isdigit()]
                tx, more = npc_texts(ids, mob)
                ents.append(("D", "Drop: " + ", ".join(tx) + (" +%d more" % more if more else "") if tx else "Drop"))
            if "WorldDrop" in a:
                ents.append(("W", "World drop (random mobs)"))
            for args in a.get("Quest", []):
                qs = []
                for x in args:
                    if x.isdigit():
                        zq = quest.get(int(x))
                        qs.append("#%s%s" % (x, " (%s)" % zq[0] if zq and zq[0] in VANILLA_ZONES else ""))
                if qs:
                    ents.append(("Q", "Quest " + ", ".join(qs[:3])))
            for args in a.get("Acquire", []):
                if args and args[0] == "A.CUSTOM" and len(args) > 1 and args[1].isdigit() and int(args[1]) in CUSTOM:
                    t, txt = CUSTOM[int(args[1])]
                    ents.append((t, txt))
            # LibCrafts: fill in what ARL does not tell
            have = {t for t, _ in ents}
            rsrc = set()
            for _, srcs in c["recipes"]:
                rsrc.update(srcs)
            if "LearnedAutomatically" in c["spellsrc"] and "T" not in have:
                ents.append(("T", "Learned automatically")); have.add("T")
            if "Trainer" in c["spellsrc"] and not ents:
                ents.append(("T", "Trainer")); have.add("T")
            if "Quest" in c["spellsrc"] and "Q" not in have:
                ents.append(("Q", "Quest reward")); have.add("Q")
            if "WorldObject" in c["spellsrc"] and "W" not in have:
                ents.append(("W", "World object")); have.add("W")
            if ents:
                rsrc = set()  # ARL (or the spell source) already tells how to get it; skip generic recipe-item hints
            if "Vendor" in rsrc and "V" not in have and "R" not in have:
                ents.append(("V", "Vendor")); have.add("V")
            if "Drop" in rsrc and not have & set("DW"):
                ents.append(("D", "Drop")); have.add("D")
            if "Quest" in rsrc and "Q" not in have:
                ents.append(("Q", "Quest reward")); have.add("Q")
            for key, txt in (("Chest", "Found in chests"), ("Fishing", "Fishing (junk and chests)"), ("Pickpocketing", "Pickpocketing"),
                             ("CraftedByEngineer", "Crafted by an engineer"), ("GiftedToReturningEngineers", "Gift to returning engineers")):
                if key in rsrc:
                    ents.append(("W", txt)); have.add("W")
            if not ents:
                ents.append(("U", "Unknown source"))
            types = "".join(sorted({t for t, _ in ents}, key=ORDER.index))
            loc = ";".join("%s:%s" % (t, ascii_(txt)) for t, txt in ents)
            recs = ",".join(str(r) for r, _ in c["recipes"])
            rows.append("%d|%d|%d|%s|%s|%s" % (c["spell"], c["item"], c["skill"], types, recs, loc))
            for t in types:
                stats.setdefault(pname, {}).setdefault(t, 0)
                stats[pname][t] += 1
        rows.sort(key=lambda r: (int(r.split("|")[2]), int(r.split("|")[0])))
        rows_by_prof[pname] = rows
    hdr = """-- Duet Forever: vanilla (Classic Era) recipe database. GENERATED by scripts/gen_recipes.py - do not edit by hand.
-- Row: "spellID|createdItemID|requiredSkill|sourceTypes|recipeItemIDs|locations"
--   sourceTypes: T trainer, V vendor, R reputation, Q quest, D drop, W world (container/fishing/world drop), U unknown
--   locations: entries "<type>:<text>" separated by ";". Recipe names are NOT stored (resolved in the game's language).
-- Sources (facts only): refaim/LibCrafts-1.0 (MIT, (c) 2024 Roman Kharitonov) for craft spells, items, skill and recipe items;
--   Ackis Recipe List 2.01 database (Sweepi/ARL_WotLK, All Rights Reserved: only ids/NPC names/zones used, no code) for locations.
-- See docs/RECIPE-DATA.md.
local _, ns = ...
if not ns then return end
ns.RecipeData = {
"""
    lines = [hdr]
    for pname, _, _ in PROFS:
        lines.append('  ["%s"] = {\n' % pname)
        for r in rows_by_prof[pname]:
            lines.append('    "%s",\n' % r.replace("\\", "\\\\"))
        lines.append("  },\n")
    lines.append("}\n")
    open(out_path, "w", encoding="utf-8").write("".join(lines))
    tot = 0
    for p, _, _ in PROFS:
        n = len(rows_by_prof[p]); tot += n
        print("%-15s %4d  %s" % (p, n, " ".join("%s=%d" % kv for kv in sorted(stats.get(p, {}).items()))))
    print("total", tot, "bytes", os.path.getsize(out_path))


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--fetch":
        fetch(sys.argv[2])
    elif len(sys.argv) >= 3:
        build(sys.argv[1], sys.argv[2])
    else:
        print(__doc__)
