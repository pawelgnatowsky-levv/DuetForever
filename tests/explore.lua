-- lua5.1 explore.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- Exploration: data file, unexplored = data minus explored textures, learning, next waypoint, world map overlay, slash
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function clear(c) for i = #c.chat, 1, -1 do c.chat[i] = nil end end
local S = { map = 1412, px = 0.5, py = 0.5, explored = {}, areaIDs = {}, ach = nil, tomtom = {}, mapShown = true, viewMap = 1412 }
local parent = { [1412] = 1414, [1411] = 1414, [1414] = 0 }
local rects = { [1411] = { 0.1, 0.2, 0.1, 0.2 } } -- zone rect on the continent (l, r, t, b)
local function pre(env, mk, c)
  env.GetRealmName = function() return "Realm" end
  env.Enum.UIMapType = { Continent = 2, Zone = 3 }
  env.CreateVector2D = function(x, y) return { x = x, y = y } end
  env.C_Map = {
    GetBestMapForUnit = function() return S.map end,
    GetPlayerMapPosition = function(m) if m == S.map then return { x = S.px, y = S.py } end if m == 1414 then return { x = 0.5, y = 0.5 } end end,
    GetMapInfo = function(id) return { name = "Map" .. id, parentMapID = parent[id] or 0, mapType = (id == 1414) and 2 or 3 } end,
    GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668 } } end,
    GetMapWorldSize = function() return 4000, 3000 end,
    GetMapRectOnMap = function(z) local r = rects[z] if r then return r[1], r[2], r[3], r[4] end end,
    GetAreaInfo = function(id) return "Area " .. id end,
  }
  env.C_MapExplorationInfo = {
    GetExploredMapTextures = function(m) if m == S.map or m == 1412 then return S.explored end return {} end,
    GetExploredAreaIDsAtPosition = function() return S.areaIDs end,
  }
  env.TomTom = { AddWaypoint = function(_, m, x, y, o) S.tomtom[#S.tomtom + 1] = { m, x, y, o.title } end }
  local canvas = mk()
  canvas.GetWidth = function() return 1002 end
  canvas.GetHeight = function() return 668 end
  local wm = mk("WorldMapFrame")
  wm.IsShown = function() return S.mapShown end
  wm.GetMapID = function() return S.viewMap end
  wm.GetCanvas = function() return canvas end
  S.wm = wm
end
PRE = pre
local A = newClient("Levv", "PALADIN", {})
local X, D = A.ns.Explore, A.ns.ExploreData
check(X ~= nil and D ~= nil, "Explore and ExploreData modules loaded")

-- 1. data ---------------------------------------------------------------------
local zones, total = 0, 0
for id, z in pairs(D) do
  zones = zones + 1
  total = total + #z
  check(type(z.name) == "string" and #z > 0, "zone " .. id .. " has name and overlays")
end
check(zones == 45 and total == 572, "45 maps, 572 areas (got " .. zones .. "/" .. total .. ")")
for _, id in ipairs({ 1412, 1411, 2482, 2521, 2548, 2652, 1429 }) do check(D[id] ~= nil, "map " .. id .. " in the data") end
local bad = 0
for _, z in pairs(D) do for _, ov in ipairs(z) do
  if not (ov[2] > 0 and ov[3] > 0 and ov[4] >= 0 and ov[5] >= 0 and ov[4] + ov[2] <= 1100 and ov[5] + ov[3] <= 760 and #ov[7] >= 1 and ov[7][1] == ov[6]) then bad = bad + 1 end
end end
check(bad == 0, "every overlay has sane geometry and files (" .. bad .. " bad)")

-- 2. unexplored = data - explored textures --------------------------------------
local mul = D[1412]
check(#mul == 15, "Mulgore has 15 areas")
local p = X.Progress(1412)
check(p.total == 15 and p.done == 0 and #p.missing == 15 and p.pct == 0, "nothing explored at start")
S.explored = {}
for i = 1, 3 do
  local ov = mul[i]
  S.explored[#S.explored + 1] = { textureWidth = ov[2], textureHeight = ov[3], offsetX = ov[4], offsetY = ov[5] }
end
S.explored[#S.explored + 1] = { textureWidth = 9, textureHeight = 9, offsetX = 1, offsetY = 1 } -- unknown texture ignored
p = X.Progress(1412)
check(p.done == 3 and #p.missing == 12 and p.pct == 20, "3 explored textures -> 12 missing, 20%")
local miss = {}
for _, a in ipairs(p.missing) do miss[a.id] = true end
check(not miss[tostring(mul[1][6])] and miss[tostring(mul[4][6])], "explored ones are not in the missing list, others are")
check(A.ns.CDB().explore.pct[1412][1] == 3, "progress saved per character")

-- 3. next picks the nearest ---------------------------------------------------------
S.px, S.py = 0.5, 0.5
local r = X.Next()
local bestD, bestName
for _, a in ipairs(p.missing) do
  local dx, dy = (a.x - S.px) * 4000, (a.y - S.py) * 3000
  local d = math.sqrt(dx * dx + dy * dy)
  if not bestD or d < bestD then bestD, bestName = d, a.name end
end
check(r and r.map == 1412 and r.name == bestName, "next = nearest missing area (" .. tostring(bestName) .. ")")
S.px, S.py = 0.05, 0.05
local r2 = X.Next()
local brute
for _, a in ipairs(p.missing) do
  local d = math.sqrt(((a.x - 0.05) * 4000) ^ 2 + ((a.y - 0.05) * 3000) ^ 2)
  if not brute or d < brute[1] then brute = { d, a.name } end
end
check(r2.name == brute[2], "nearest changes with the player position")
clear(A)
A.slash("explore next")
local tgt = A.ns.Farm and A.ns.Farm.GetTarget()
check(tgt ~= nil and tgt.map == 1412 and tgt.label:find(brute[2], 1, true), "/duet explore next sets the route arrow target")
check(#S.tomtom == 1 and S.tomtom[1][1] == 1412 and S.tomtom[1][4]:find(brute[2], 1, true), "TomTom waypoint added")
check(chat(A, "Next: " .. brute[2]), "chat tells the area")
A.slash("explore clear")
check(A.ns.Farm.GetTarget() == nil, "/duet explore clear removes the arrow target")

-- 4. list and status ----------------------------------------------------------------
clear(A)
A.slash("explore list")
check(chat(A, "Mulgore: 3 / 15") and chat(A, "Missing: "), "/duet explore list prints progress and missing names")
clear(A)
A.slash("explore")
check(chat(A, "Mulgore: 3 / 15 areas explored (20%)") and chat(A, "Whole world: 3 /"), "/duet explore prints zone and world progress")
local d, t, pct = X.Overall()
check(d == 3 and t == 572 - #D[1459], "overall excludes the battleground (total " .. t .. ")")

-- 5. learning while walking ----------------------------------------------------------
S.explored = {}
S.areaIDs = {}
X.LearnHere()
check(A.ns.CDB().explore.seen[1412] == nil, "no explored area under the player -> nothing learned")
local target = mul[5]
S.px, S.py = (target[4] + target[2] / 2) / 1002, (target[5] + target[3] / 2) / 668
S.areaIDs = { 1638 }
X.LearnHere()
check(A.ns.CDB().explore.seen[1412][tostring(target[6])] == true, "walking into an explored area marks it (learned)")
check(A.env.DuetForeverDB.exploreNames[tostring(target[6])] == "Area 1638", "real area name learned from the game")
check(X.Progress(1412).done == 1, "learned area counts as explored")
local seenName = X.AreaName(target)
check(seenName == "Area 1638", "learned name replaces the file-derived one")

-- 6. achievements (guarded) ---------------------------------------------------------------
check(X.ScanAchievements() == 0, "no achievement API -> 0, no error")
A.env.GetCategoryList = function() return { 7 } end
A.env.GetCategoryNumAchievements = function() return 2 end
A.env.GetAchievementInfo = function(cat, i) if i == 1 then return 100, "Explore Mulgore" end return 101, "Something else" end
A.env.GetAchievementNumCriteria = function() return 2 end
A.env.GetAchievementCriteriaInfo = function(id, c) if c == 1 then return mul[7][1] and X.AreaName(mul[7]) or "x", nil, true end return "Nowhere", nil, false end
check(X.ScanAchievements() == 1, "Explore <zone> achievement found")
check(X.Progress(1412).done == 2, "completed criterion (name match) counts as explored")

-- 7. world map overlay ------------------------------------------------------------------------
S.explored = {}
for i = 1, 3 do
  local ov = mul[i]
  S.explored[#S.explored + 1] = { textureWidth = ov[2], textureHeight = ov[3], offsetX = ov[4], offsetY = ov[5] }
end
X.Draw()
local tex, labels, cf = X._pools()
check(cf ~= nil and cf.shown, "overlay canvas created on the world map canvas and shown")
local shownLabels, shownTex = 0, 0
for _, l in ipairs(labels) do if l.shown then shownLabels = shownLabels + 1 end end
for _, tx in ipairs(tex) do if tx.shown then shownTex = shownTex + 1 end end
local missing = X.Progress(1412)
check(shownLabels == #missing.missing, "one label per unexplored area (" .. shownLabels .. ")")
local expectTiles = 0
for _, a in ipairs(missing.missing) do expectTiles = expectTiles + #a.ov[7] end
check(shownTex == expectTiles, "one tinted tile per overlay texture (" .. shownTex .. ")")
S.mapShown = false
X.Draw()
check(not cf.shown, "world map closed -> overlay hidden")
S.mapShown = true
A.slash("explore off")
check(A.ns.CDB().exploreOverlay == false and not cf.shown, "/duet explore off hides the overlay")
A.slash("explore on")
check(A.ns.CDB().exploreOverlay == true and cf.shown, "/duet explore on shows it again")
-- continent view
S.viewMap = 1414
X.Draw()
shownLabels = 0
for _, l in ipairs(labels) do if l.shown then shownLabels = shownLabels + 1 end end
check(cf.shown and shownLabels >= 1, "continent view labels zones with %")
local lbl
for _, l in ipairs(labels) do if l.shown and l.text:find("%%") then lbl = l.text end end
check(lbl ~= nil and lbl:find("Mulgore") == nil and lbl:find("Durotar", 1, true) ~= nil, "continent label has zone name and percent: " .. tostring(lbl))
S.viewMap = 1412

-- 8. next on a fully explored zone goes to the nearest zone of the continent -------------------
S.explored = {}
for _, ov in ipairs(mul) do S.explored[#S.explored + 1] = { textureWidth = ov[2], textureHeight = ov[3], offsetX = ov[4], offsetY = ov[5] } end
S.px, S.py = 0.5, 0.5
check(X.Progress(1412).missing[1] == nil, "Mulgore complete")
local rc = X.Next()
check(rc and rc.map == 1411 and rc.otherZone == true, "next: zone done -> nearest zone on the continent (Durotar)")

-- 9. no data / no position ----------------------------------------------------------------------
S.map = 12345
clear(A)
A.slash("explore list")
check(chat(A, "No exploration data"), "unknown map -> friendly message")
S.map = 1412
-- 10. help and options ----------------------------------------------------------------------------
clear(A)
A.slash("help adventure")
check(chat(A, "/duet explore"), "help category Adventure lists /duet explore")
local O = A.ns.Options
local has = false
for _, sp in ipairs(O and O.specs or {}) do if sp.cmd == "explore" then has = true end end
check(has, "options have the exploration checkbox")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ PRE = nil, SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Farm.lua", DIR .. "/ExploreData.lua", DIR .. "/Explore.lua", DIR .. "/Options.lua" } }, { __index = _G })); chunk()
