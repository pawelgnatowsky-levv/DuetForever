-- lua5.1 options.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local A = newClient("Levv", "PALADIN", {})
local C = newClient("Cat", "DRUID", {})
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local O = A.ns.Options
check(O and O.panel ~= nil, "options panel built")
check(A.settingsRegistered == "Duet Forever", "canvas category registered")
check(O.categoryID == 77, "category id kept")
check(O.minimap ~= nil, "minimap button exists")
check(#O.specs > 10, "checkboxes created: " .. #O.specs)
-- a checkbox mock: checked state controlled by the test
local function click(cb, want) cb.GetChecked = function() return want end cb.scripts.OnClick(cb, "LeftButton") end
local DB, CDB = A.ns.DB(), A.ns.CDB()

-- plain DB toggle matches the slash command
check(DB.seal == true, "seal on by default")
click(O.checks.seal, false)
check(DB.seal == false, "checkbox turns seal off")
A.slash("seal on")
check(DB.seal == true, "slash turns seal on")
click(O.checks.seal, true)
check(DB.seal == true, "checkbox on again keeps seal on")
click(O.checks.loot, false)
check(DB.lootTips == false, "loot tips off via checkbox")
click(O.checks.loot, true)
check(DB.lootTips == true, "loot tips on via checkbox")
-- toggle-only commands
click(O.checks["tank alarm"], false)
check(DB.tankAlert == false, "tank alert off (toggle-only command)")
click(O.checks["rare elites"], true)
check(DB.eliteAlert == true, "elite alert on (toggle-only command)")
-- character profile + paladin items
click(O.checks.map, false)
check(CDB.mapPin == false, "map pin off")
click(O.checks.sealtimer, false)
check(CDB.sealTimer == false, "seal timer off (paladin)")
check(O.checks.catmana == nil, "no cat mana checkbox for paladin")
-- druid gets the cat mana option
click(C.ns.Options.checks.catmana, false)
check(C.ns.CDB().catMana == false, "druid cat mana off")
check(C.ns.Options.checks.sealtimer == nil, "no seal timer checkbox for druid")
-- mode buttons go through /duet mode
A.slash("mode solo")
check(CDB.mode == "solo", "mode via slash")

-- minimap
local mb = O.minimap
check(mb.shown ~= false, "minimap button shown")
A.slash("minimap")
check(DB.minimapHide == true and mb.shown == false, "/duet minimap hides button")
A.slash("minimap")
check(DB.minimapHide == false and mb.shown == true, "/duet minimap shows button again")
-- left click toggles the window like /duet
local before = DB.shown
mb.scripts.OnClick(mb, "LeftButton")
check(DB.shown == (not before), "left click toggles main window")
-- right click opens settings
A.opened = nil
mb.scripts.OnClick(mb, "RightButton")
check(A.opened == 77, "right click opens settings category")
A.opened = nil
A.slash("options")
check(A.opened == 77, "/duet options opens settings")
-- drag saves angle
A.env.GetCursorPosition = function() return 100, 100 end
mb.scripts.OnDragStart(mb)
check(mb.scripts.OnUpdate ~= nil, "drag sets OnUpdate")
mb.scripts.OnUpdate(mb, 0.1)
check(type(DB.minimapAngle) == "number", "angle saved: " .. tostring(DB.minimapAngle))
mb.scripts.OnDragStop(mb)
check(mb.scripts.OnUpdate == nil, "drag stop clears OnUpdate")
check(O.moveBtn ~= nil, "Move frames button exists")
O.moveBtn.scripts.OnClick(O.moveBtn)
check(A.ns.UI.IsLayout(), "Move frames button starts layout mode")
O.moveBtn.scripts.OnClick(O.moveBtn)
check(not A.ns.UI.IsLayout(), "Move frames button again ends it")
if FAILED then os.exit(1) end
]]))
local function pre(env, mk, c)
  env.GetCursorPosition = function() return 0, 0 end
  env.Minimap = mk("Minimap")
  env.Minimap.GetWidth = function() return 140 end
  env.Minimap.GetFrameLevel = function() return 2 end
  env.Minimap.GetZoom = function() return 0 end
  env.Minimap.GetCenter = function() return 50, 50 end
  env.Minimap.GetEffectiveScale = function() return 1 end
  env.Settings = {
    RegisterCanvasLayoutCategory = function(panel, name) c.settingsRegistered = name return { GetID = function() return 77 end } end,
    RegisterAddOnCategory = function() end,
    OpenToCategory = function(id) c.opened = id end,
  }
  -- CheckButton / Button helpers the sim frames do not know
  env.UICheckButtonTemplate = nil
end
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/Farm.lua", DIR .. "/Options.lua" }, PRE = pre }, { __index = _G })); chunk()
