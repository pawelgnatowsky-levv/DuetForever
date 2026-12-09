# v0.4 English translation – shared rules (all translators)

Repo: /home/user/duetforever (branch v0.4). Addon: DuetForever/*.lua (WoW Forever, Lua 5.1). Tests: tests/*.lua, run all with `scripts/run-tests.sh` (must end with ALL OK).

## What to translate
- ALL comments, local identifiers (functions/variables/tables with Polish names), in-game strings (Print, BigText, tooltips, button labels, help lines, panel texts), slash subcommands. Plain ASCII English, short, friendly. Remove Polish everywhere (except: Polish character tables like FOLD/UPPER used for name matching stay).
- "Julcia" hard-coded in UI text -> use partner name or "partner".

## Do NOT change
- Wire protocol: message type codes (HI, ST, PG, GA, GS, GD, QR, QS, QI, QE, PO, PR, EQ, AG, RA, CD, GO, HB, KL, RS, QP, DS, DN), field order, prefix "DuetFvr".
- SavedVariables keys (DB.*, CDB().*) – already English.
- ns.* API names (already English). Frame global names (Duet*).
- Logic/behaviour. Translation only (fix an obvious bug only if trivial, and report it).

## Slash command glossary (/duet <cmd>) – old Polish name stays as hidden alias
| old | new |
|---|---|
| cel / cele / ok / usun / questy | goal / goals / done (keep ok) / delete / quests |
| buffy / dzwiek / tryb / strzalka / mapa / kotmana | buffs / sound / mode / arrow / map / catmana |
| zloto, sprzedaj | gold, sell |
| ziola | nodes |
| dlajulci, dlapartnera | forpartner |
| material / profesje | mat / profs |
| farma / trasa | farm / route |
| loch (dalej, wstecz, skrzydlo, notatka, lista, nagraj) | dungeon (next, back, wing, note, list, record) |
| unchanged | partner, ping, seal, solo, bless, blessbtn, sealtimer, sealtest, xpreset, reset, tank, rare, cd, loot |
Mode/on-off arguments: accept on/off (and old wl/wyl if present).

## Ping kinds (sent as PG^<kind>)
English kinds: wait, ready, mana, come, pull, innervate, sos. Old Polish kinds (czekaj, gotowe, chodz) accepted on receive and in /duet ping as aliases mapping to English.

## Tests
Update expected strings in the tests you own to the new English text. Do not weaken checks.
