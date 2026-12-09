# Duet Forever UI review (0.4.0)

## Inventory (all separately movable unless noted)
- Partner panel `DuetForeverFrame` (+ `DuetPartnerCDs` under it, follows it), `DuetPartnerArrow`, `DuetRouteArrow` (new: shift-drag)
- Paladin: `DuetSealTimer`, `DuetBlessingButton` (secure). Druid: `DuetCatManaBar`, `DuetHealHandle` (secure, header hangs under it)
- `DuetGamePingBar` (secure), `DuetJournal` (new), `DuetLayoutBar` (layout mode only)
- `DuetOptionsPanel` (Settings canvas, not movable), `DuetMinimapButton` (moves around the minimap, /duet reset restores it)

## Merged
- `DuetFarmPanel` + `DuetDungeonPanel` -> one window "Duet Journal", tabs Camps / Farm / Route / Dungeon.
  Old globals `DuetFarmPanel` / `DuetDungeonPanel` now name the tab content frames. Old `farmPos`/`dungeonPos`, `farmShown`, `farmTab` are read once.
- Inside a dungeon the Dungeon tab opens by itself (not remembered); leaving returns to the last tab or hides the journal if it was closed.
- New `UI.lua`: `UI.Panel` (backdrop, title bar, close X, drag, clamp, `DB.frames[name]`), `UI.Button`, `UI.Tabs`, shared fonts/colours, position registry.
- Layout mode (`/duet unlock`, `/duet lock`, Done, Options > Move frames): green labelled overlay per frame, drag all at once. `/duet reset` resets every position.
- Help: `ns.help` entries carry a `cat` field (plain strings = "Other"); `/duet help` = 9 categories, `/duet help <category>` = commands.

## Kept separate, and why
- Partner panel: always visible, tiny, must never get secure children. Not a tab.
- Seal timer, cat mana bar, arrows, blessing button: HUD pieces placed next to the action bars; a window would not work for them.
- Secure frames (blessing button, ping bar, heal frames): cannot be moved or reset in combat; overlays are refused, resets wait for combat end.
- Options: lives in the game's Settings window.

## Remaining ideas
- Move `DuetPartnerCDs` into the layout (separate position instead of under the panel).
- Scale/alpha sliders per frame in layout mode; snap to grid.
- Journal: a Goals tab (shared goals) and an Alts tab (profession cooldowns).
- Per-spec profiles for positions (Restoration vs Feral layout).
