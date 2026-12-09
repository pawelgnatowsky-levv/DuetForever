#!/usr/bin/env python3
"""Generate DuetForever/RecipeDrops.lua: drop chances of the recipe items listed in RecipeData.lua.

Source (facts only: creature entry, creature name, item id, drop chance; no code or text is copied):
  CMaNGOS classic-db (GPL v3), https://github.com/cmangos/classic-db  (Full_DB/ClassicDB_1_12_1_z2815.sql.gz)
  tables creature_template, creature_loot_template, reference_loot_template, creature (map only).
  Zones: the ARL Mob list already downloaded by gen_recipes.py (facts only), or the dungeon name from the creature's map.

Usage:  python3 scripts/gen_drops.py --fetch /tmp/df_drops_src       # downloads the SQL dump (13 MB, raw.githubusercontent.com)
        python3 -I scripts/gen_drops.py /tmp/df_drops_src DuetForever/RecipeData.lua DuetForever/RecipeDrops.lua [/tmp/df_recipes_src]
(the optional last argument is the gen_recipes.py source directory, used for zone names of mobs)

Chance model (mangos loot): a row in a group (groupid > 0) has its own chance, rows with chance 0 share the rest equally;
a row with "mincountOrRef" < 0 rolls the reference loot template (chance of the row x chance of the item inside the reference).
A reference used by many creatures is a world drop ("W"), stored with the typical per-kill chance.
"""
import gzip, os, re, statistics, sys, urllib.request

URL = "https://raw.githubusercontent.com/cmangos/classic-db/master/Full_DB/ClassicDB_1_12_1_z2815.sql.gz"
FNAME = "ClassicDB_1_12_1_z2815.sql.gz"
MAX_MOBS = 5
WORLD_REF_MIN = 12  # a reference loot shared by at least this many loot tables is a world drop
TOK = re.compile(r"'(?:[^'\\]|\\.)*'|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|NULL")
MAPS = {33: "Shadowfang Keep", 34: "The Stockade", 36: "The Deadmines", 43: "Wailing Caverns", 47: "Razorfen Kraul",
        48: "Blackfathom Deeps", 70: "Uldaman", 90: "Gnomeregan", 109: "Sunken Temple", 129: "Razorfen Downs",
        189: "Scarlet Monastery", 209: "Zul'Farrak", 229: "Blackrock Spire", 230: "Blackrock Depths", 249: "Onyxia's Lair",
        289: "Scholomance", 309: "Zul'Gurub", 329: "Stratholme", 349: "Maraudon", 389: "Ragefire Chasm", 409: "Molten Core",
        429: "Dire Maul", 469: "Blackwing Lair", 509: "Ruins of Ahn'Qiraj", 531: "Temple of Ahn'Qiraj", 533: "Naxxramas"}
BAD_NAME = re.compile(r"\b(DND|NOT USED|UNUSED|\[PH\]|PLACEHOLDER|TEST|DEPRECATED|Unknown|Zzz|OLD)\b", re.I)


def fetch(dest):
    os.makedirs(dest, exist_ok=True)
    with urllib.request.urlopen(URL, timeout=300) as r:
        open(os.path.join(dest, FNAME), "wb").write(r.read())
    print("fetched", FNAME)


def ascii_(s):
    return s.encode("ascii", "ignore").decode().replace("|", "/").replace(";", ",").replace('"', "'").replace("\\", "").strip()


def unq(t):
    if t == "NULL":
        return None
    if t[0] == "'":
        return re.sub(r"\\(.)", r"\1", t[1:-1])
    return float(t) if re.search(r"[.eE]", t) else int(t)


def read_tables(path):
    """-> dict table -> list of rows (only the tables we need); streams the dump line by line"""
    want = ("creature_template", "creature_loot_template", "reference_loot_template", "creature")
    cols, cur, rows = {}, None, {t: [] for t in want}
    with gzip.open(path, "rt", encoding="utf-8", errors="replace") as f:
        for line in f:
            m = re.match(r"CREATE TABLE `(\w+)`", line)
            if m:
                cur = m[1] if m[1] in want else None
                if cur:
                    cols[cur] = []
                continue
            if cur and line.startswith("  `"):
                cols[cur].append(line.split("`")[1])
                continue
            m = re.match(r"INSERT INTO `(\w+)` VALUES ", line)
            if m and m[1] in want:
                t, n = m[1], len(cols[m[1]])
                if t == "creature":  # only: guid,id,map
                    for r in re.finditer(r"\((\d+),(\d+),(\d+),", line):
                        rows[t].append((int(r[2]), int(r[3])))
                    continue
                toks = TOK.findall(line, len(m[0]))
                for i in range(0, len(toks) - n + 1, n):
                    rows[t].append(dict(zip(cols[t], (unq(x) for x in toks[i:i + n]))))
    return rows


def group_chances(rows):
    """rows of one loot template -> list of (row, chance percent) for the items of the template"""
    out, groups = [], {}
    for r in rows:
        if r["groupid"] > 0:
            groups.setdefault(r["groupid"], []).append(r)
        else:
            out.append((r, abs(r["ChanceOrQuestChance"])))
    for g in groups.values():
        explicit = sum(r["ChanceOrQuestChance"] for r in g if r["ChanceOrQuestChance"] > 0)
        zero = [r for r in g if r["ChanceOrQuestChance"] <= 0]
        for r in g:
            if r["ChanceOrQuestChance"] > 0:
                out.append((r, r["ChanceOrQuestChance"]))
            elif zero:
                out.append((r, max(0.0, 100.0 - explicit) / len(zero)))
    return out


def recipe_items(path):
    ids = set()
    for line in open(path, encoding="utf-8"):
        m = re.match(r'\s*"(\d+)\|(\d+)\|(\d+)\|(\w*)\|([\d,]*)\|', line)
        if m and m[5]:
            ids.update(int(x) for x in m[5].split(","))
    return ids


def arl_zones(d):
    zones = {}
    p = os.path.join(d or "", "arl_Mob.lua")
    if d and os.path.exists(p):
        t = open(p, encoding="utf-8", errors="replace").read()
        for m in re.finditer(r"(?:AddMob|addLookupList)\(\s*(?:DB,\s*)?(\d+),\s*(?:L|BB)\[\"[^\"]+\"\],\s*BZ\[\"([^\"]+)\"\]", t):
            zones[int(m[1])] = ascii_(m[2])
    return zones


def fmt(c):
    return ("%.2f" % c).rstrip("0").rstrip(".") if c >= 0.1 else ("%.3f" % c).rstrip("0").rstrip(".")


def build(src, recipes_lua, out_path, arl_dir=None):
    items = recipe_items(recipes_lua)
    tb = read_tables(os.path.join(src, FNAME))
    zone = arl_zones(arl_dir)
    spawn_map = {}
    for npc, mp in tb["creature"]:
        spawn_map.setdefault(npc, mp)
    by_loot = {}  # lootId -> creatures
    for c in tb["creature_template"]:
        if c["LootId"] and c["Name"] and not BAD_NAME.search(c["Name"]):
            by_loot.setdefault(c["LootId"], []).append(c)
    loot = {}
    for r in tb["creature_loot_template"]:
        loot.setdefault(r["entry"], []).append(r)
    ref = {}
    for r in tb["reference_loot_template"]:
        ref.setdefault(r["entry"], []).append(r)
    # reference loot: how many loot tables use it, and chance of each recipe item inside it
    ref_users = {}
    for lid, rows in loot.items():
        for r in rows:
            if r["mincountOrRef"] < 0:
                ref_users.setdefault(-r["mincountOrRef"], set()).add(lid)
    ref_item = {}  # ref -> {item: chance in percent per roll}
    for rid, rows in ref.items():
        for r, ch in group_chances(rows):
            if r["item"] in items and r["mincountOrRef"] >= 0 and ch > 0:
                ref_item.setdefault(rid, {})[r["item"]] = ch
    direct, via_ref, world = {}, {}, {}  # item -> {lootId: chance} ; item -> {lootId: chance}; item -> [chances]
    for lid, rows in loot.items():
        for r, ch in group_chances(rows):
            if r["mincountOrRef"] < 0:
                rid = -r["mincountOrRef"]
                for it, q in ref_item.get(rid, {}).items():
                    p = ch * q / 100.0 * max(1, r["maxcount"])
                    if len(ref_users.get(rid, ())) >= WORLD_REF_MIN:
                        world.setdefault(it, []).append(min(p, 100.0))
                    else:
                        via_ref.setdefault(it, {})[lid] = via_ref.get(it, {}).get(lid, 0.0) + min(p, 100.0)
            elif r["item"] in items and ch > 0:
                direct.setdefault(r["item"], {})[lid] = ch
    out, nmob, nworld, nboth = {}, 0, 0, 0
    for it in sorted(items):
        per = {}
        for src_d in (direct.get(it, {}), via_ref.get(it, {})):
            for lid, ch in src_d.items():
                for c in by_loot.get(lid, []):
                    nm = ascii_(c["Name"])
                    if nm and (nm not in per or per[nm][0] < ch):
                        z = zone.get(c["Entry"]) or MAPS.get(spawn_map.get(c["Entry"], -1), "")
                        per[nm] = (ch, c["Entry"], z)
        w = list(world.get(it, []))
        srcs = list(direct.get(it, {}).values()) + list(via_ref.get(it, {}).values())
        if len(srcs) >= WORLD_REF_MIN:  # dropped by a dozen+ different mobs: a world drop, not a "boss drop"
            w += srcs
            per = {}
        elif w:  # also a world drop: keep only mobs clearly better than the random chance
            per = {k: v for k, v in per.items() if v[0] > 2 * statistics.median(w)}
        mobs = sorted(per.items(), key=lambda kv: (-kv[1][0], kv[1][1]))[:MAX_MOBS]
        segs = ["%d|%s|%s|%s" % (e, nm, fmt(ch), z) for nm, (ch, e, z) in mobs]
        if w:
            segs.append("W|%s" % fmt(statistics.median(w)))
        if segs:
            out[it] = ";".join(segs)
            nmob += bool(mobs); nworld += bool(w); nboth += bool(mobs and w)
    hdr = """-- Duet Forever: drop chances of recipe items. GENERATED by scripts/gen_drops.py - do not edit by hand.
-- [recipeItemID] = "npcID|name|chance%|zone;npcID|name|chance%|zone;..." up to 5 mobs, best chance first; zone may be empty.
--   A trailing "W|chance%" segment means the item is also a world drop (random mobs); chance is the typical per-kill value.
-- Source (facts only: creature entry, name, item, chance; numbers computed from loot groups and references):
--   CMaNGOS classic-db (https://github.com/cmangos/classic-db, GPL v3), Full_DB/ClassicDB_1_12_1_z2815.
--   Zones: Ackis Recipe List mob list (facts only) and dungeon names. See docs/RECIPE-DATA.md.
-- The chances are those of the 1.12 database; Forever may differ.
local _, ns = ...
if not ns then return end
ns.RecipeDrops = {
"""
    lines = [hdr] + ['  [%d] = "%s",\n' % (it, out[it]) for it in sorted(out)] + ["}\n"]
    open(out_path, "w", encoding="utf-8").write("".join(lines))
    print("recipe items", len(items), "with drop data", len(out), "(mobs %d, world %d, both %d)" % (nmob, nworld, nboth),
          "bytes", os.path.getsize(out_path))


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--fetch":
        fetch(sys.argv[2])
    elif len(sys.argv) >= 4:
        build(sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
    else:
        print(__doc__)
