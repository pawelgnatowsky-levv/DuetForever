-- lua5.1 ui.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- Duet Journal tabs, auto Dungeon tab, layout mode (unlock/lock, combat refusal for secure frames), help categories, reset
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local inst = { "Riverglades", "none", 0, "", 0, 0, false, 1 }
local combat = false
local A = newClient("Levv", "PALADIN", {})
local C = newClient("Cat", "DRUID", {})
for _, c in ipairs({ A, C }) do
  c.env.GetInstanceInfo = function() return unpack(inst) end
  c.env.GetSubZoneText = function() return "Hall of the Keepers" end
  c.env.InCombatLockdown = function() return combat end
end
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function clear(c) for i = #c.chat, 1, -1 do c.chat[i] = nil end end
local UI, J = A.ns.UI, A.ns.UI.Journal
local DB, CDB = A.ns.DB(), A.ns.CDB()
local jf = A.env.DuetJournal

-- journal: one window, four tabs, old global names kept
check(jf ~= nil and J.frame == jf, "journal frame DuetJournal exists")
check(#J.tabs == 4 and J.tabs[1].key == "camps" and J.tabs[2].key == "farm" and J.tabs[3].key == "route" and J.tabs[4].key == "dungeon", "tabs Camps/Farm/Route/Dungeon")
check(A.env.DuetFarmPanel ~= nil and A.env.DuetDungeonPanel ~= nil, "DuetFarmPanel / DuetDungeonPanel globals kept")
check(A.env.DuetFarmPanel ~= A.env.DuetDungeonPanel, "farm and dungeon tab content are separate frames")
check(not jf.shown, "journal hidden at start")
A.slash("farm profit")
check(jf.shown and J.current == "farm" and A.env.DuetFarmPanel.shown and not A.env.DuetDungeonPanel.shown, "/duet farm profit opens the Farm tab")
A.slash("route")
check(J.current == "route" and CDB.routeArrow == true, "/duet route opens the Route tab")
A.slash("trasa off")
check(CDB.routeArrow == false, "old alias trasa + off still work")
A.slash("farma camps")
check(J.current == "camps", "alias farma camps -> Camps")
A.slash("loch")
check(J.current == "dungeon" and A.env.DuetDungeonPanel.shown, "alias loch opens the Dungeon tab (outside: idle text)")
check(CDB.dungeonPanel == true and CDB.journalTab == "dungeon", "dungeon tab remembered")
A.slash("farm camps")
A.slash("farm")
check(not jf.shown and CDB.journalShown == false, "/duet farm toggles the journal off")
A.slash("journal")
check(jf.shown and J.current == "camps", "/duet journal reopens the last tab")
jf.close.scripts.OnClick(jf.close)
check(not jf.shown and CDB.journalShown == false, "close X hides and remembers")
-- tab click
J.tabBar.buttons.route.scripts.OnClick(J.tabBar.buttons.route)
check(J.current == "route" and CDB.journalTab == "route" and CDB.farmTab == "route", "tab click selects and remembers")
-- position saved under DB.frames
jf.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 100, -50 end
jf.scripts.OnDragStop(jf)
check(DB.frames.DuetJournal and DB.frames.DuetJournal[3] == 100 and DB.frames.DuetJournal[4] == -50, "journal position saved in DB.frames")

-- legacy positions (0.3/0.4 farmPos) are read once
local Lg = newClient("Legacy", "PALADIN", {})
local lf = Lg.ns.DB().frames
check(lf and lf.DuetJournal and lf.DuetJournal[3] == 10 and lf.DuetJournal[4] == 20, "old farmPos copied to DB.frames once")
check(Lg.ns.CDB().farmPos == nil and Lg.env.DuetJournal.shown and Lg.ns.UI.Journal.current == "route", "old farmShown/farmTab kept, legacy key cleared")

-- dungeon: the tab opens by itself
combat = false
A.slash("farm camps") -- journal on Camps, shown
inst = { "Uldaman", "party", 1, "Normal", 5, 0, false, 70 }
A.ns.Dungeon._enter()
check(J.current == "dungeon" and jf.shown, "inside a dungeon the Dungeon tab opens")
check(CDB.journalTab == "camps", "auto switch does not overwrite the remembered tab")
inst = { "Riverglades", "none", 0, "", 0, 0, false, 1 }
A.ns.Dungeon._enter()
check(J.current == "camps" and jf.shown, "leaving: back to the remembered tab")
A.slash("journal") -- hide
check(not jf.shown, "journal hidden before entering")
inst = { "Uldaman", "party", 1, "Normal", 5, 0, false, 70 }
A.ns.Dungeon._enter()
check(jf.shown and J.current == "dungeon", "hidden journal opens in a dungeon")
inst = { "Riverglades", "none", 0, "", 0, 0, false, 1 }
A.ns.Dungeon._enter()
check(not jf.shown, "and hides again after leaving")
CDB.dungeonPanel = false
inst = { "Uldaman", "party", 1, "Normal", 5, 0, false, 70 }
A.ns.Dungeon._enter()
check(not jf.shown, "dungeonPanel off: no auto open")
inst = { "Riverglades", "none", 0, "", 0, 0, false, 1 }
A.ns.Dungeon._enter()
CDB.dungeonPanel = true

-- layout mode
CDB.arrowPos = nil
A.slash("unlock")
check(UI.IsLayout(), "/duet unlock starts layout mode")
for _, n in ipairs({ "DuetForeverFrame", "DuetPartnerArrow", "DuetRouteArrow", "DuetSealTimer", "DuetBlessingButton", "DuetGamePingBar", "DuetJournal" }) do
  local o = UI.Overlay(n)
  check(o ~= nil and o.shown, "overlay for " .. n)
end
check(UI.Overlay("DuetCatManaBar") == nil and UI.Overlay("DuetHealHandle") == nil, "no overlays for druid-only frames on a paladin")
-- drag the arrow overlay
local o = UI.Overlay("DuetPartnerArrow")
o.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 300, -400 end
local moved = false
o.StartMoving = function() moved = true end
o.scripts.OnDragStart(o)
o.scripts.OnDragStop(o)
check(moved and CDB.arrowPos and CDB.arrowPos[3] == 300 and CDB.arrowPos[4] == -400, "dragging the overlay saves the arrow position")
local bo = UI.Overlay("DuetBlessingButton")
bo.GetPoint = function() return "CENTER", nil, "CENTER", 5, 6 end
bo.scripts.OnDragStop(bo)
check(CDB.blessPos and CDB.blessPos[3] == 5, "blessing button position saved (out of combat)")
-- combat starts during layout: secure overlays go away
combat = true
UI._ev.scripts.OnEvent(UI._ev, "PLAYER_REGEN_DISABLED")
check(not bo.shown and UI.Overlay("DuetPartnerArrow").shown, "combat hides secure overlays only")
local started = false
bo.StartMoving = function() started = true end
clear(A)
bo.scripts.OnDragStart(bo)
check(not started and chat(A, "combat"), "secure overlay cannot be dragged in combat (message)")
combat = false
UI._ev.scripts.OnEvent(UI._ev, "PLAYER_REGEN_ENABLED")
check(bo.shown, "secure overlay back after combat")
A.slash("lock")
check(not UI.IsLayout() and not UI.Overlay("DuetPartnerArrow").shown and not UI.layout.bar.shown, "/duet lock ends layout mode")
A.slash("unlock")
UI.layout.bar.done.scripts.OnClick(UI.layout.bar.done)
check(not UI.IsLayout(), "Done button ends layout mode")
-- unlock in combat: plain frames yes, secure refused with a message
combat = true
clear(A)
A.slash("unlock")
check(UI.IsLayout() and UI.Overlay("DuetPartnerArrow").shown, "unlock in combat: plain frames work")
check(not UI.Overlay("DuetBlessingButton").shown and not UI.Overlay("DuetGamePingBar").shown, "unlock in combat: secure overlays not shown")
check(chat(A, "In combat secure frames cannot be moved") and chat(A, "Blessing button"), "refusal message names the secure frames")
A.slash("lock")
combat = false

-- druid sees its own frames
C.slash("unlock")
check(C.ns.UI.Overlay("DuetCatManaBar") ~= nil and C.ns.UI.Overlay("DuetHealHandle") ~= nil, "druid: class-only overlays")
check(C.ns.UI.Overlay("DuetSealTimer") == nil and C.ns.UI.Overlay("DuetBlessingButton") == nil, "druid: no paladin overlays")
C.slash("lock")

-- reset resets ALL positions
DB.pos, DB.gamePingPos, DB.healPos, DB.minimapAngle = { "A", "A", 1, 1 }, { "A", "A", 1, 1 }, { "A", "A", 1, 1 }, 99
CDB.sealPos, CDB.routeArrowPos, CDB.farmPos = { "A", "A", 1, 1 }, { "A", "A", 1, 1 }, { "A", "A", 1, 1 }
local bb = A.env.DuetBlessingButton
local cleared = 0
bb.ClearAllPoints = function() cleared = cleared + 1 end
combat = true
A.slash("reset")
check(DB.pos == nil and DB.gamePingPos == nil and DB.healPos == nil and DB.minimapAngle == nil, "reset clears account positions")
check(CDB.arrowPos == nil and CDB.sealPos == nil and CDB.blessPos == nil and CDB.routeArrowPos == nil and CDB.farmPos == nil, "reset clears character positions")
check(DB.frames.DuetJournal == nil, "reset clears DB.frames entries")
check(cleared == 0, "secure frame untouched during combat")
combat = false
UI._ev.scripts.OnEvent(UI._ev, "PLAYER_REGEN_ENABLED")
check(cleared == 1, "secure frame reset after combat")

-- help categories
clear(A)
A.slash("help")
for _, cat in ipairs({ "Partner", "Pings", "Class", "Healing", "Loot", "Farm & Route", "Dungeon", "Alts", "Settings" }) do
  check(chat(A, cat .. "|r - ") , "help overview lists " .. cat)
end
check(chat(A, "e.g. /duet ping wait"), "overview has an example")
local n = #A.chat
check(n <= 12, "overview is short (" .. n .. " lines)")
clear(A)
A.slash("help healing")
check(chat(A, "/duet heal [auto"), "help healing lists the heal command")
clear(A)
A.slash("help farm")
check(chat(A, "/duet farm") and chat(A, "/duet route") and chat(A, "/duet journal") and not chat(A, "/duet dungeon ["), "help farm lists only farm commands")
clear(A)
A.slash("help settings")
check(chat(A, "/duet unlock") and chat(A, "/duet reset") and chat(A, "/duet help"), "help settings")
clear(A)
A.slash("help class")
check(chat(A, "/duet sealtimer") and not chat(A, "/duet catmana"), "help class is filtered by class")
table.insert(A.ns.help, "/duet legacy - old plain string entry")
clear(A)
A.slash("help other")
check(chat(A, "old plain string entry"), "plain string entries land in Other")
clear(A)
A.slash("help nonsense")
check(chat(A, "No help category") and chat(A, "Partner|r - "), "unknown category shows the overview")
clear(A)
A.slash("whatisthis")
check(chat(A, "Farm & Route|r - "), "unknown command shows the overview")

-- theme (0.6.0): one look for every frame
local Th = A.ns.Theme
check(Th ~= nil and UI.Theme == Th and UI.GOLD == Th.GOLD, "ns.Theme exists and UI.lua builds on it")
local tb = UI.Button(A.env.UIParent, "Test", 60, 20)
check(rawget(tb, "duetFill") ~= nil and rawget(tb, "duetEdge") ~= nil and rawget(tb, "duetText") ~= nil, "UI.Button is a themed button (no Blizzard template)")
J.Open("farm")
check(rawget(J.tabBar.buttons.farm, "duetKind") == "selected" and rawget(J.tabBar.buttons.camps, "duetKind") == nil, "the open journal tab is painted as selected")
J.Hide()
check(rawget(jf, "headerBand") ~= nil and rawget(jf, "headerRule") ~= nil, "panels have the title band")
check(rawget(A.env.DuetForeverFrame, "headerBand") ~= nil, "partner panel has the same title band")
-- texture paths: backslashes must be doubled in Lua strings (a single one silently breaks the path)
do
  local bad = {}
  for _, file in ipairs(FILES) do
    local n = 0
    for line in io.lines(file) do
      n = n + 1
      local code = line:gsub("\\\\", "")
      if code:find("Interface\\%a") or code:find("Fonts\\%a") then bad[#bad + 1] = file .. ":" .. n end
    end
  end
  check(#bad == 0, "no texture or font path with a single backslash " .. table.concat(bad, " "))
end
if FAILED then os.exit(1) end
]]))
local function pre(env, mk, c)
  if c.name == "Legacy" then env.DuetForeverCharDB = { farmPos = { "TOPLEFT", "BOTTOMLEFT", 10, 20 }, farmShown = true, farmTab = "route" } end
end
local FILES = {}
for _, n in ipairs({ "DuetForever", "UI", "Loot", "Field", "Farm", "Dungeon", "ProfCD", "Book", "Explore", "Legacy", "GamePing", "Spec", "Heal", "Options" }) do FILES[#FILES + 1] = DIR .. "/" .. n .. ".lua" end
setfenv(chunk, setmetatable({ FILES = FILES, PRE = pre, SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/Farm.lua", DIR .. "/Dungeon.lua", DIR .. "/GamePing.lua", DIR .. "/Spec.lua", DIR .. "/Heal.lua" } }, { __index = _G })); chunk()
