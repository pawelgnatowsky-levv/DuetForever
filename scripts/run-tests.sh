#!/bin/sh
# Runs all simulation tests (mixed.lua checks compatibility with v0.3.4). Usage: scripts/run-tests.sh from repo root
set -e
D=DuetForever
mkdir -p /tmp/df_test && cp tests/sim.lua /tmp/df_test/sim.lua
git show 99b2271:$D/DuetForever.lua > /tmp/df_test/old.lua 2>/dev/null || cp $D/DuetForever.lua /tmp/df_test/old.lua
fail=0
run() { echo "== $*"; if ! lua5.1 "$@" > /tmp/df_test/out.txt 2>&1; then fail=1; tail -20 /tmp/df_test/out.txt; else tail -3 /tmp/df_test/out.txt; fi; }
run tests/sim.lua $D/DuetForever.lua
run tests/mixed.lua $D/DuetForever.lua /tmp/df_test/old.lua
run tests/catmana.lua $D/DuetForever.lua
run tests/catmana-sim.lua $D/DuetForever.lua
run tests/seal-sos-locator.lua $D/DuetForever.lua
for t in loot field farm dungeon options profcd spec ping heal ui book explore legacy made smoke; do run tests/$t.lua $D; done
[ $fail = 0 ] && echo "ALL OK" || { echo "FAILURES"; exit 1; }
