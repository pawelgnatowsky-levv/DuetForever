#!/bin/sh
# Paints every Duet window from the addon's own code. Usage (repo root): scripts/preview/run.sh <font dir> <out dir> [LibCrafts dir]
# <font dir> needs Marcellus-Regular.ttf, Metamorphous-Regular.ttf and ArchivoNarrow.ttf (open look-alikes of the game fonts, Google Fonts).
# [LibCrafts dir] may hold Tailoring.lua / Enchanting.lua from LibCrafts-1.0 so the book shows real recipe names.
set -e
FONTS=$1 OUT=$2 LC=$3
mkdir -p "$OUT"
python3 scripts/preview/render.py metrics "$FONTS" "$OUT/metrics.lua"
lua5.1 scripts/preview/scenes.lua DuetForever "$OUT" "$LC"
for j in "$OUT"/*.json; do python3 scripts/preview/render.py paint "$FONTS" DuetForever "$j" "${j%.json}.png" 2; done
