#!/usr/bin/env python3
"""Generate DuetForever/ExploreData.lua: every world map overlay (explorable area) of every zone map in WoW Forever.

Sources (facts only: numbers, file data ids, map ids; no code text copied):
  1. fitzforge/polestar addon/Polestar/UI/ZoneArtOverlays.lua (GPL-3.0; itself generated from the Blizzard client tables
     WorldMapOverlay / WorldMapOverlayTile, Forever build 1.60.1.70338, via wago.tools; game data (c) Blizzard, used as facts).
     Per zone: overlay texture width, height, offset x/y (map canvas units, canvas = 1002 x 668) and the texture file data ids.
     https://github.com/fitzforge/polestar
  2. wowdev community listfile (file data id -> client path). Used ONLY to read the texture file name (e.g.
     interface/worldmap/mulgore_c60/redcloudmesa1.blp) and turn it into a fallback area name. The listfile is lower case,
     so words are cut with the small vocabulary below; real names are learned in game (area names of explored places).
     https://github.com/wowdev/wow-listfile
Usage:  python3 scripts/gen_explore.py --fetch /tmp/df_explore_src      # download sources (raw.githubusercontent.com, github releases)
        python3 scripts/gen_explore.py /tmp/df_explore_src DuetForever/ExploreData.lua
"""
import os, re, sys, urllib.request

POLESTAR = "https://raw.githubusercontent.com/fitzforge/polestar/main/addon/Polestar/UI/ZoneArtOverlays.lua"
LISTFILE = "https://github.com/wowdev/wow-listfile/releases/latest/download/community-listfile.csv"
BUILD = "1.60.1.70338"

# vocabulary for cutting lower case texture names into words (longest match wins)
WORDS = """abandoned alliance altar amani ancient arch arena armory ashes bank barrow bay beach bear black blood bloodhoof blue bog bone bones
bone border bounty brazier bridge broken brood burning camp canyon cape castle cathedral cave caverns cavern chamber circle citadel cliff cliffs
cloud coast cold command copper corner coven crag crater crossing crypt crystal dalaran dark darrowmere dawn dead death deep den desolate dire
dragon drag dust east eastern eagle eye elder elven end enclave evergreen eyrie fall falls fang farm farmland feather felwood field fields
fire firewatch flats floating forest forge fort fortress forsaken fountain frost frostfire frostsaber garrison gate gates ghost giants glade
glen gold golden goldshire gorge grave graveyard great green grim grizzly grove gulch gulf hall halls hammer harbor haven heart hearth heights
high hill hills hold hollow holy horde hope hut ice ironband iron isle island jaguero keep kill lair lake land landing lands light lodge long
lord lost low main manor marsh mesa mill mine mines mist mistvale monastery moon moonglade moonbrook moor moss mountain mountains mud nest night
north northern oasis observatory ocean oracle orchard outpost overlook pass path peak peaks pine pit plains plateau point pond pools port post
prison quarry rage rain ravine razor red redridge refuge rest ridge ring river road rock rocks rot ruin ruins run sacred salt sanctum sands sar
savage scar scarlet sea seat secret sentinel shadow shallow shrine silent silver skull slag slope snow soul south southern spear spider spire spring
springs star stead steppe stone stonard storm strand stream summit sunken sunrock swamp sword tavern tear temple terrace thorn thousand throne
tide tomb tower town trail twilight under valley vale vault view village watch water waters wave way wellspring west western whisper whistling
white wild wind windmill winter wolf wood woods wrath yard yards zul the of thunder under horn mane wind fury sky hold digsite water well oasis plains rolling forgotten pools merchant coast
dry echo crag kolkar razor hills gulch bluff raptor grounds stagnant cross roads sludge fen thorn corner tide dust bowl makers flats fang
dread maul dreadmaul port storms tainted defiler rise serpent coil bright mill hearth manor crusader knell haunt nightmare lord ruins web
venom whisper wood sepulcher shining skitter ring decrepit ferry grey wall caer darrow mere dalson lake hammer toes fel
stronghold north south east west bulwark qiraj fields stone stones giant giants boulder lode mine farm stead dig bael modan
alterac dalaran bay lands head land end rock dagger corr new alterac lord fall nethergarde garrison armory""".split()
VOCAB = sorted(set(WORDS), key=len, reverse=True)

def split_words(s):
    # dynamic programming: cover the string with as few chunks as possible, preferring vocabulary words
    n = len(s)
    best = [None] * (n + 1)
    best[0] = (0, [])
    for i in range(n):
        if best[i] is None: continue
        cands = [(w, len(w)) for w in VOCAB if s.startswith(w, i)]
        for w, l in cands:
            c = (best[i][0] + (2 if l <= 2 else 1), best[i][1] + [w])
            if best[i + l] is None or c[0] < best[i + l][0]: best[i + l] = c
        # unknown single char, expensive
        c = (best[i][0] + 6, best[i][1] + ["?" + s[i]])
        if best[i + 1] is None or c[0] < best[i + 1][0]: best[i + 1] = c
    out, buf = [], ""
    for w in best[n][1]:
        if w.startswith("?"): buf += w[1]
        else:
            if buf: out.append(buf); buf = ""
            out.append(w)
    if buf: out.append(buf)
    return out

def fetch(dst):
    os.makedirs(dst, exist_ok=True)
    urllib.request.urlretrieve(POLESTAR, os.path.join(dst, "ZoneArtOverlays.lua"))
    urllib.request.urlretrieve(LISTFILE, os.path.join(dst, "community-listfile.csv"))

def parse(path):
    zones, cur = [], None
    for line in open(path, encoding="utf-8"):
        m = re.match(r"\s*\[(\d+)\] = \{ (\d+), (\d+), -- (.+) \((\d+)\)\s*$", line)
        if m:
            cur = {"art": int(m.group(1)), "name": m.group(4), "map": int(m.group(5)), "ov": []}
            zones.append(cur)
            continue
        m = re.match(r"\s*\{ ([\d, -]+) \},\s*$", line)
        if m and cur is not None:
            v = [int(x) for x in m.group(1).split(",")]
            cur["ov"].append(v)
    return zones

def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--fetch":
        fetch(sys.argv[2]); return
    src, out = sys.argv[1], sys.argv[2]
    zones = parse(os.path.join(src, "ZoneArtOverlays.lua"))
    need = set(o[4] for z in zones for o in z["ov"])
    paths = {}
    with open(os.path.join(src, "community-listfile.csv"), encoding="utf-8", errors="replace") as f:
        for line in f:
            i = line.find(";")
            if i > 0 and line[:i].isdigit() and int(line[:i]) in need:
                paths[int(line[:i])] = line[i + 1:].strip()
    lines = ["-- GENERATED by scripts/gen_explore.py - do not edit. See docs/EXPLORE-DATA.md.",
             "-- Source: fitzforge/polestar ZoneArtOverlays.lua (GPL-3.0; numbers = facts from the Blizzard client tables WorldMapOverlay /",
             "-- WorldMapOverlayTile, build %s via wago.tools) + wowdev community listfile (texture file names). No code art copied." % BUILD,
             "-- ns.ExploreData[uiMapID] = { name = zone, { name, w, h, x, y, firstFileId, {all file ids row-major} }, ... }",
             "-- w, h, x, y are map canvas units (a zone map canvas is 1002 x 668); names are derived from texture file names (fallback).",
             "local _, ns = ...", "if not ns then return end", "ns.ExploreData = {}", "local D = ns.ExploreData", ""]
    total = 0
    for z in sorted(zones, key=lambda z: z["map"]):
        lines.append("D[%d] = { name = %s," % (z["map"], lua_str(z["name"])))
        for o in z["ov"]:
            w, h, x, y = o[:4]
            files = o[4:]
            p = paths.get(files[0], "")
            base = re.sub(r"\d+$", "", os.path.splitext(os.path.basename(p))[0]) if p else "area%d" % files[0]
            words = split_words(base) if p else [base]
            name = " ".join(x.capitalize() for x in words)
            lines.append("  { %s, %d, %d, %d, %d, %d, {%s} }," % (lua_str(name), w, h, x, y, files[0], ",".join(map(str, files))))
            total += 1
        lines.append("}")
    lines.append("")
    open(out, "w", encoding="utf-8").write("\n".join(lines))
    print("zones", len(zones), "overlays", total, "->", out)

def lua_str(s): return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

if __name__ == "__main__": main()
