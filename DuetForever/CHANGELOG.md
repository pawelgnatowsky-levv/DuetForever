# Duet Forever – changelog

## 0.5.3 (2026-12-09) – recipe book layout
- Back to the 0.5.0 look: the Blizzard spellbook parchment (Spellbook-Page-1) on the left page and the same texture mirrored on the right page (no Spellbook-Page-2, which rendered as a smeared strip), colour fill underneath as a fallback. No custom textures.
- Bigger window (860x580). The page switcher (Prev, page numbers, "Page x of y", Next) sits on its own strip below the list, so the last row never overlaps it; rows per page are computed from the available height.
- Text never runs into each other: each row is icon, name, "Skill N" in its own fixed right column, and one short source line. Long names use a smaller font and wrap to two lines instead of being cut with "..."; the source line is always one line.
- Shorter rows: the source line shows only the single best source for your faction (trainer, vendor, quest, reputation, drop, world; the other faction's NPCs are filtered out), e.g. "Vendor: Kania (Silithus) +2 more". All sources, locations, quest ids and who knows it are in the hover tooltip; the green "Julcia knows it" line only appears when someone knows the recipe. The partner-list hint and the data footer are gone from the window.
- The profession prefix is stripped from names: "Enchant Chest - Minor Intellect" is shown as "Chest - Minor Intellect" (also Pattern:, Plans:, Schematic:, Formula:, Recipe:, Manual:); tooltips and chat links keep the full name.
- New Sort dropdown: Skill low-high (default), Skill high-low, Name A-Z; the choice is remembered.
- Data credit: recipe data from LibCrafts (MIT) and Ackis Recipe List facts (see docs/RECIPE-DATA.md).
- Drop chances: recipe items that drop get real numbers from the CMaNGOS classic database (DuetForever/RecipeDrops.lua, 388 of 758 recipe items). The source line reads e.g. "Drop 4.2%: Frostmaul Giant (Winterspring)" (best mob; "World drop (rare) 0.02%" for items that random mobs drop), the tooltip lists up to 5 mobs with their chances and, for mobs you have looted, "Your kills: 120, dropped 1x" from the kills the addon learned. Chances are vanilla 1.12 values and may differ in Forever.

## 0.5.2 (2026-12-09) – full smoke test fixes
- A "secret" partner name (UnitName in combat) could break /duet quests, /duet spec, /duet loot and the blessing button label; secret names are now ignored and the saved/session partner name is used.
- New tests/smoke.lua: every /duet command and alias, every registered event (also with secret values), 60 s of OnUpdate, fuzzed addon messages of every type and every panel, in and out of combat.

## 0.5.1 (2026-12-09) – recipe book fixes
- Recipe book pages are now a plain parchment fill with soft darker edges and a thin brown border (no more smeared or stretched Blizzard page art).
- Known recipes: a recipe counts as known when the game says you know its spell (IsPlayerSpell), cached and refreshed on SPELLS_CHANGED, LEARNED_SPELL_IN_TAB, NEW_RECIPE_LEARNED and TRADE_SKILL_UPDATE; starter recipes ("Learned automatically") are known when you have the profession. The trade window scan stays.
- Names: spell name first, then item name; uncached items are requested and the page refreshes when the data arrives. The "Recipe <id>" placeholder is never cached.
- Your professions are detected from the profession spell ranks (Apprentice to Artisan), GetProfessions and the skill lines (case-insensitive, headers included), cached until SKILL_LINES_CHANGED. Tailoring and friends get their star.
- The book opens on your first profession; the All tab lists only your professions unless "Show all professions" is ticked; other professions' bookmarks are greyed.
- Locations wrap to two lines instead of being cut with "..."; 6 entries per page (12 per spread).
- Filters are real dropdowns now (modern menu API, else UIDropDownMenu, else a plain popup list) with a label above and the current choice as text: Show (Missing, Known by me, Known by partner, Known by my alts, Everything) and Source (Any, Trainer, Vendor, Drop, Quest, Reputation, World), each option with a one-line description and a tooltip. The "Show known" checkbox is gone (use Show); "Show all professions" stays.
- New summary line on the right page, e.g. "Showing: Tailoring recipes you do not know yet, from any source (37)", updated on every change.
- Smooth scrolling: the mouse wheel moves one entry at a time and the two pages are one continuous list (shift/ctrl+wheel and Prev/Next turn a whole spread); "Page 2 of 7" plus a thin scroll bar; clamped at both ends; back to the top when the filter, tab or search changes, position kept when item data arrives.
- Search filters as you type (throttled to 0.2 s), Escape leaves the box, new "x" button clears it.

## 0.5.0 (2026-12-09) – recipe book
- Fix: the seal timer showed NO SEAL although a seal was up (the aura check wiped the timer when it could not match the aura). Any "Seal of ..." spell now counts, including Forever's Seal of Fury and all ranks. New /duet sealdebug prints casts and auras.
- New recipe book: /duet book [search or profession] (aliases: recipes, ksiega), also the "Open recipe book" button in the options. Every vanilla recipe of Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring, Cooking, First Aid and Mining (smelting): skill, where to get it (trainer, vendor, reputation, quest, drop, world) with NPC and zone, and who knows it (you, your partner, your alts). Names come from the game, so they follow your language.
- Tabs per profession, search box, filters (all / missing / known by me / by partner / by alts) and a source filter; hover for the item tooltip and full source, shift-click links the recipe in chat.
- Recipes are learned from the game: opening a trade skill window records what this character knows; trainer and vendor windows add recipes that are not in the built-in data (new Forever recipes) with the NPC and zone.
- Your known recipes are shared with your partner when the book is opened (new messages RQ and RK, chunked, low priority, validated and size-limited).
- Data: scripts/gen_recipes.py builds DuetForever/RecipeData.lua from open data, see docs/RECIPE-DATA.md.
- Exploration (new Explore.lua, ExploreData.lua): unexplored areas of the zone on the world map are tinted red with their names, continent view colours zones by % explored. /duet explore [on|off|next|list|clear]: "next" points the route arrow (and TomTom) at the nearest unexplored area, "list" names the missing ones. Areas are matched from the game's explored textures and learned while you walk. Data: scripts/gen_explore.py, docs/EXPLORE-DATA.md (45 maps, 572 areas, incl. Mount Hyjal, Riverglades, Shen'dralas, Zephras Isle).
- Legacy Points panel (new Legacy.lua): /duet legacy lists all 65 Legacy point sources across your characters (class levels 25/45/60, tradeskills 150/225/300, PvP ranks and battleground reputation, dungeon and raid bosses, exploration) with a "how to get it" hint and manual ticks for what the game does not reveal. Options: "Open legacy panel" button and "Exploration overlay" checkbox; new help category Adventure.

## 0.4.0 (2026-12-09) – English, settings panel, minimap button, review fixes
- Whole addon is now in English: code, in-game text, help and slash commands. Old Polish commands still work as aliases.
- New settings panel (Esc > Options > AddOns > Duet Forever, or /duet options) with checkboxes for every option, and a draggable minimap button (left click: window, right click: settings; /duet minimap hides it).
- Profession cooldowns on all your characters (Alchemy transmutes, Mooncloth, any recipe cooldown seen in the trade window): /duet profcd, plus a login notice when something is ready.
- Ping buttons: if your partner has no Duet Forever (or addon chat is blocked), the ping goes as a whisper. New bar of built-in game pings (Attack, Warn, OMW, Assist) on your target that everyone sees without any addon; it sits under the panel and can be dragged.
- Spec detection (also dual spec): Protection, Retribution, Holy paladin and Feral, Balance, Restoration druid each get their own setup (Righteous Fury and tank alerts for Protection, cat mana bar only for Feral, Moonkin reminder for Balance, loot weights per spec). Your partner sees your spec and blessing advice follows it. /duet spec.
- Restoration click-heal frames (Healium style, but better): turn on by themselves in Restoration, solo, duo and 5-man party. Click casting with modifiers, a spell row per player, HoT timers that also work in combat, curse/poison highlight, low HP flash, aggro border. /duet heal.
- One Duet Journal window (/duet journal; tabs Camps, Farm, Route, Dungeon) replaces the separate farm and dungeon panels; the Dungeon tab opens by itself inside a dungeon. New shared UI.lua, layout mode (/duet unlock / lock, Move frames button in the options) to drag every Duet frame at once, /duet reset resets all positions, help grouped in categories (/duet help <category>), minimap button: shift-click opens the journal.
- Pings jump the message queue, so they arrive at once even during a quest sync.
- Partner names starting with a Polish letter (e.g. /duet partner łucja) now match.
- Review fixes: limits on data a partner can send (goals, farm stats, notes, pins, quest route points), safer handling of secret values, quest route message never cut mid-entry, modules no longer see stale partner data after a partner change.

## 0.3.4 (2026-12-07) – fix for an error when clicking a mob
- Game functions that may return "secret" values in Forever (UnitIsDead, UnitIsPlayer, UnitCanAttack, UnitExists on a target, nameplates and the mob tooltip) are checked safely (ns.Flag).
- All events and refreshes in the modules, and the arrow/seal counter, run through ns.Safe: an error no longer pops up a window; it is shown once in chat as "Duet error (please report)".

## 0.3.3 (2026-12-07) – navigation in dungeons 35-50 for the tank (new file Dungeon.lua)
- The game does not give positions in dungeons, so the route stage is determined from killed bosses (ENCOUNTER_END, BOSS_KILL, death of the target), the subzone name, and the Next/Back buttons.
- Ready-made routes with hints: Scarlet Monastery (Library, Armory, Cathedral, Graveyard: /duet loch skrzydlo), Razorfen Downs, Uldaman, Zul'Farrak, Maraudon, Sunken Temple.
- New Forever dungeons (Drowned City, Krol'dok Stronghold, Alcaz Island Prison) and any other dungeon without a route: the addon records the route on the first run (bosses + subzones) and follows it next time.
- Step and notes (/duet loch notatka) sync with the partner (DS, DN).
- Test: tests/dungeon.lua.

## 0.3.2 (2026-12-07) – respawn, profitability, quest route, button fix (new file Farm.lua)
- Camp respawn: kills (target, loot) saved as camps; countdown on the world map, minimap and in the /duet farma panel. Respawn time is learned from observations (median), synced with the partner (KL, RS). Default 5 min.
- Mob profitability: XP/min and gold/min (money + loot value: vendor or AH) per mob type; in the mob tooltip and in the "Farm" tab.
- Quest route: quest objectives from the map (yours and the partner's, QP), "nearest next" order, "Route" tab and yellow arrow (/duet trasa).
- Fix: ping buttons have a width calculated from the label (nothing sticks out of the frame), tooltip with a description and a "Sent to ..." confirmation; warning when the partner has no addon.
- Test: tests/farm.lua.

## 0.3.1 (2026-12-07) – tank, rares, cooldowns, gold, herbs (new file Field.lua)
- Tank: each of you detects aggro on yourself and sends AG; the paladin gets an alert "Mob attacking: Julcia!". Reminder about Righteous Fury in dungeons (and everywhere with /duet tank on).
- Rare/elite: alarm with sound for both of you and a pin on the world map (plus a TomTom waypoint, if present). Elites optionally: /duet rare elity.
- Shared cooldowns: icons of the partner's important CDs under the panel (Levv: Lay on Hands, Divine Shield, BoP, Divine Intervention, Hammer of Justice; Julcia: Innervate, Rebirth, Dash, Barkskin, Frenzied Regeneration).
- Duo gold under the panel, /duet zloto: what to list on the AH, how much the grey items are worth, combined in the duo.
- Herbs and ores: hovering the mouse over a node sends a pin to the partner (for 15 min).
- Test: tests/field.lua.

## 0.3.0 (2026-12-07) – loot, professions, mob drops (new file Loot.lua)
- Item tooltip: whether it is an upgrade for you or for the partner, and who rolls (weights: ret paladin / feral druid, comparison with equipped gear; the partner sends their gear via EQ).
- Materials: cloth (Linen–Runecloth, Felcloth) for Tailoring and enchanting materials marked "Needed: Julcia (...)". Professions are detected automatically and sent to the partner (PR). Own list: /duet material [link].
- Verdict: sell to vendor / list on AH (prices from Auctionator) / disenchant (estimated value of the materials from DE).
- Mob tooltip: what cloth a humanoid at this level may drop + drops remembered from loot (percent per kill).
- /duet dlajulci: list from bags (materials, items to disenchant, upgrades for the partner). /duet profesje, /duet loot [on/off].
- Core: API for modules (ns.handlers, ns.slash, ns.help, ns.onLoad). Test: tests/loot.lua.

## 0.2.4 (2026-12-07) – seal, SOS, where the partner is
- Paladin: seal counter (icon + bar with countdown, gold -> orange -> red, pulse in the last 5 s). In combat the time is counted from casting the seal; outside combat it is corrected from the aura; Judgement ends the counter. In combat without a seal: a greyed-out "NO SEAL" icon. /duet sealtimer [on/off/dzwiek], /duet sealtest. Shift + drag.
- SOS button in the corner of the panel and /duet ping sos: a red alarm with sound on the partner's side.
- Where the partner is: an on-screen arrow with the distance (auto from 40 yards), a pulsing pin in the class colour on the world map and a clear dot on the minimap (at the edge, when the partner is farther). Position comes from the game, and when it is not available, from PO messages from the partner (every ~3 s while moving, outside dungeons). In dungeons the game gives no position. /duet strzalka auto/on/off, /duet mapa [on/off].
- Test: tests/seal-sos-locator.lua.

## 0.2.3 (2026-12-07) – fixes after a quick review of 0.2.2

- Status to the partner (ST) is not sent when XP or mana are "secret" (combat), also when sending is forced (level-up, HI). Previously the partner got 0% XP and lost the "Mana in form" line.
- Status also goes out in combat every 15 s when the values are readable, and 3 s after a druid form change: the partner sees cat-form mana sooner.
- At most one status waits in the queue (a newer one replaces an older one), so form changes do not delay pings.
- The queue has a hard limit of 80 messages.
- UNIT_DISPLAYPOWER is registered only for the player (RegisterUnitEvent), not for every unit.

## 0.2.1 (2026-12-07) – only fixes, no new features

Sending messages (addon chat)
- The queue keeps to the server limit (10 messages per prefix, +1/s): buffer of 6, then ~1/s. 0.2.0 sent 5/s and silently lost messages.
- The SendAddonMessage result is checked. On "too fast" or a lockdown (AddOnMessageLockdown) the message waits and is sent again.
- The queue stops when the client blocks addon chat (C_RestrictedActions: Chat / Encounter, boss fight).
- The INSTANCE_CHAT channel is used only when the constant LE_PARTY_CATEGORY_INSTANCE exists and the player is not in a regular party.
- The same messages in the queue do not duplicate. When congested, only sync and status are dropped, never HI/QR/QS/QE.
- Several GROUP_ROSTER_UPDATE events in a row give one HI. Replies to HI and QR are limited to 1/10 s, but delayed, not lost.
- Status (ST) is sent only on change, or once a minute instead of every 15 s.
- The quest list is sent in batches (several quests in one QI): ~3 messages instead of 20+.
- Compatibility with the partner on 0.2.0: GA and one quest per QI are sent to the old version.

Receiving and validation
- Messages only from PARTY/RAID/INSTANCE_CHAT channels, and only from a person in our group.
- All fields from the partner are cleaned (no |c, |T etc. codes), numbers are checked by range, class only from RAID_CLASS_COLORS.
- Fixed the Lua error "table index is nil" on a bad QI/GA/GD.
- Pings from the partner: the same ping at most once per 1.5 s.

Partner
- An automatically detected partner is no longer saved permanently (0.2.0 saved the first person with the addon for the whole account). Permanent only via /duet partner <Name>. Once on update, a saved partner is cleared (with a hint in chat).
- Name comparison ignores case and realm (including Polish letters). "/duet partner julcia" works.
- Partner data (mana, level, quests) is cleared when leaving the group or when the partner changes.
- In a raid we do not guess the partner from "party1".

Shared goals
- A removed goal does not come back after a sync from a partner who was offline (deletion marker kept for 30 days).
- Sync (new GS) merges state: "done" wins. Explicit changes still go through GA. 0.2.0 could swap states around.
- Goals are synced after the partner's version is known (in reply to HI).
- Texts are trimmed without splitting multi-byte UTF-8 characters.

/duet questy
- QR goes to the front of the queue. After 45 s a message says the partner has not replied yet; a late reply (up to 3 min) still shows.

Performance
- UNIT_AURA only for the player and the partner; events mean "needs refresh", and the window draws at most 5x/s (and every 1 s).
- The quest list is computed once and kept until QUEST_LOG_UPDATE (0.2.0 scanned it every second and on every aura).
- A hidden window computes nothing except the seal alarm.

Window and blessing button
- The blessing button binds a group member to their token (party1...), so in combat it does not cast blessing on the wrong player after a target change. For a foreign target in combat, a "(combat)" label and a tooltip hint.
- The button is created after combat if /reload happened in combat (without ADDON_ACTION_BLOCKED).
- Druid mana is shown only in duo mode; the window and button do not go off screen.
- XP/h: first reading when entering the world; 0/0 readings are ignored (inflated XP/h after login).
- "secret" values (name, GUID, online) are checked before comparison.
- Spell names are refreshed after SPELLS_CHANGED.

Package
- Removed an accidental luac.out file. Version 0.2.1 in the TOC and in the code.

## 0.2.2
- Druid: a separate mana bar, visible in cat and bear form (under the character frame, Shift + drag to move). Enable/disable: /duet kotmana [on/off].
