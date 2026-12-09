-- Duet Forever: exploration. Marks unexplored map areas on the world map and tells where to go.
-- Data: ExploreData.lua = every overlay (area) of every vanilla / Forever zone map (see docs/EXPLORE-DATA.md).
-- Explored = C_MapExplorationInfo.GetExploredMapTextures (matched on offset and size) + areas learned while walking
-- (GetExploredAreaIDsAtPosition) + the "Explore <zone>" achievement criteria when the game has them.
-- CDB.explore = { seen = { [mapID] = { [overlayId] = true } }, pct = { [mapID] = { done, total } }, ach = { [zone] = { [name] = bool } } }
-- DB.exploreNames[overlayId] = real area name learned in game (account wide; the data file only has names derived from file names)
-- Nothing is sent to the partner.
local _, ns = ...
if not ns or not ns.handlers then return end

local X = {}
ns.Explore = X
local Print, IsSecret = ns.Print, ns.IsSecret

local CANVAS_W, CANVAS_H = 1002, 668 -- zone map art size, used when the game does not tell
local EXCLUDE = { [1459] = true }    -- Alterac Valley: a battleground is not part of "explore the world"
local LEARN_EVERY = 2                -- seconds between "where am I" learning checks
local DRAW_EVERY = 0.4

local function DB() return ns.DB() end
local function CDB() return ns.CDB() end
local function Data() return ns.ExploreData or {} end
local function Store()
  local c = CDB()
  if not c then return nil end
  c.explore = c.explore or {}
  local e = c.explore
  e.seen, e.pct, e.ach = e.seen or {}, e.pct or {}, e.ach or {}
  return e
end
local function Id(ov) return tostring(ov[6]) end -- overlay id = first texture file data id
local function Key(x, y, w, h) return x .. ":" .. y .. ":" .. w .. ":" .. h end

function X.Enabled() local c = CDB() return c ~= nil and c.exploreOverlay ~= false end

---------------------------------------------------------------------------
-- Map helpers
---------------------------------------------------------------------------
local sizeCache = {}
local function CanvasSize(mapID)
  if sizeCache[mapID] then return sizeCache[mapID][1], sizeCache[mapID][2] end
  local w, h = CANVAS_W, CANVAS_H
  if C_Map and C_Map.GetMapArtLayers then
    local ok, layers = pcall(C_Map.GetMapArtLayers, mapID)
    local l = ok and type(layers) == "table" and layers[1]
    if l and tonumber(l.layerWidth) and l.layerWidth > 0 and tonumber(l.layerHeight) and l.layerHeight > 0 then w, h = l.layerWidth, l.layerHeight end
  end
  sizeCache[mapID] = { w, h }
  return w, h
end

local worldCache = {}
local function WorldSize(map)
  if worldCache[map] then return worldCache[map][1], worldCache[map][2] end
  local w, h = 1000, 1000
  if C_Map and C_Map.GetMapWorldSize then
    local ok, mw, mh = pcall(C_Map.GetMapWorldSize, map)
    if ok and tonumber(mw) and mw > 0 and tonumber(mh) then w, h = mw, mh end
  end
  worldCache[map] = { w, h }
  return w, h
end
local function Yards(map, x1, y1, x2, y2)
  local w, h = WorldSize(map)
  local dx, dy = (x2 - x1) * w, (y2 - y1) * h
  return math.sqrt(dx * dx + dy * dy)
end

local function MapName(mapID)
  local z = Data()[mapID]
  if z and z.name then return z.name end
  if C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if ok and type(info) == "table" and type(info.name) == "string" then return info.name end
  end
  return "map " .. tostring(mapID)
end
local function ParentOf(mapID)
  if not (C_Map and C_Map.GetMapInfo) then return nil end
  local ok, info = pcall(C_Map.GetMapInfo, mapID)
  if ok and type(info) == "table" and tonumber(info.parentMapID) and info.parentMapID > 0 then return info.parentMapID end
end

-- area name: learned in game, else derived from the texture file name
function X.AreaName(ov)
  local db = DB()
  local n = db and db.exploreNames and db.exploreNames[Id(ov)]
  return n or ov[1]
end

---------------------------------------------------------------------------
-- Which overlays are explored
---------------------------------------------------------------------------
-- set of explored overlay ids on a map (any source)
function X.ExploredSet(mapID)
  local z = Data()[mapID]
  local set = {}
  if not z then return set end
  local st = Store()
  local seen = st and st.seen[mapID]
  if seen then for id in pairs(seen) do set[id] = true end end
  if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
    local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, mapID)
    if ok and type(list) == "table" then
      local byKey = {}
      for _, ov in ipairs(z) do byKey[Key(ov[4], ov[5], ov[2], ov[3])] = ov end
      for _, t in ipairs(list) do
        if type(t) == "table" and not IsSecret(t.offsetX) and tonumber(t.offsetX) and tonumber(t.offsetY) and tonumber(t.textureWidth) and tonumber(t.textureHeight) then
          local ov = byKey[Key(t.offsetX, t.offsetY, t.textureWidth, t.textureHeight)]
          if ov then set[Id(ov)] = true end
        end
      end
    end
  end
  -- achievement criteria (names learned in game or file-derived names; case-insensitive)
  local ach = st and st.ach[z.name]
  if ach then
    for _, ov in ipairs(z) do
      local n = X.AreaName(ov):lower()
      if ach[n] then set[Id(ov)] = true end
    end
  end
  return set
end

-- { name, id, x, y (map fractions of the centre), w, h, ov, explored } for every overlay of the map
function X.Areas(mapID)
  local z = Data()[mapID]
  if not z then return nil end
  local set = X.ExploredSet(mapID)
  local cw, ch = CanvasSize(mapID)
  local out = {}
  for _, ov in ipairs(z) do
    out[#out + 1] = { name = X.AreaName(ov), id = Id(ov), x = (ov[4] + ov[2] / 2) / cw, y = (ov[5] + ov[3] / 2) / ch,
                      w = ov[2], h = ov[3], ov = ov, explored = set[Id(ov)] == true }
  end
  return out
end

-- { total, done, pct, missing = { area... }, name }
function X.Progress(mapID)
  local areas = X.Areas(mapID)
  if not areas then return nil end
  local done, missing = 0, {}
  for _, a in ipairs(areas) do if a.explored then done = done + 1 else missing[#missing + 1] = a end end
  local total = #areas
  local st = Store()
  if st then st.pct[mapID] = { done, total } end
  return { total = total, done = done, pct = total > 0 and math.floor(done * 100 / total + 0.5) or 100, missing = missing, name = MapName(mapID) }
end

-- whole world (every zone in the data except battlegrounds): done, total, pct
function X.Overall()
  local done, total = 0, 0
  for mapID in pairs(Data()) do
    if not EXCLUDE[mapID] then
      local p = X.Progress(mapID)
      if p then done, total = done + p.done, total + p.total end
    end
  end
  return done, total, total > 0 and math.floor(done * 100 / total + 0.5) or 0
end

---------------------------------------------------------------------------
-- Learning while walking
---------------------------------------------------------------------------
local function Contains(ov, fx, fy, cw, ch)
  local px, py = fx * cw, fy * ch
  return px >= ov[4] and px <= ov[4] + ov[2] and py >= ov[5] and py <= ov[5] + ov[3]
end

function X.LearnHere()
  local st = Store()
  if not st or not ns.MyMap then return end
  local map = ns.MyMap()
  local z = map and Data()[map]
  if not z then return end
  local x, y = ns.MapPos(map, "player")
  if not x then return end
  local cw, ch = CanvasSize(map)
  local ids
  if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredAreaIDsAtPosition and CreateVector2D then
    local ok, res = pcall(C_MapExplorationInfo.GetExploredAreaIDsAtPosition, map, CreateVector2D(x, y))
    if ok and type(res) == "table" and not IsSecret(res) then ids = res end
  end
  if not ids or #ids == 0 then return end
  -- the overlay under the player whose centre is nearest wins
  local best, bd
  for _, ov in ipairs(z) do
    if Contains(ov, x, y, cw, ch) then
      local dx, dy = (ov[4] + ov[2] / 2) / cw - x, (ov[5] + ov[3] / 2) / ch - y
      local d = dx * dx + dy * dy
      if not bd or d < bd then best, bd = ov, d end
    end
  end
  if not best then return end
  st.seen[map] = st.seen[map] or {}
  st.seen[map][Id(best)] = true
  -- learn the real name
  local db = DB()
  if db and C_Map and C_Map.GetAreaInfo and #ids == 1 and not IsSecret(ids[1]) then
    local okN, name = pcall(C_Map.GetAreaInfo, ids[1])
    if okN and type(name) == "string" and not IsSecret(name) and name ~= "" then
      db.exploreNames = db.exploreNames or {}
      local n = 0
      for _ in pairs(db.exploreNames) do n = n + 1 end
      if db.exploreNames[Id(best)] or n < 900 then db.exploreNames[Id(best)] = name:sub(1, 60) end
    end
  end
end

-- "Explore <zone>" achievements: guarded; stores completed criteria names per zone
function X.ScanAchievements()
  local st = Store()
  if not st or not (GetCategoryList and GetCategoryNumAchievements and GetAchievementInfo and GetAchievementNumCriteria and GetAchievementCriteriaInfo) then return 0 end
  local okC, cats = pcall(GetCategoryList)
  if not okC or type(cats) ~= "table" then return 0 end
  local zoneByName = {}
  for _, z in pairs(Data()) do zoneByName[z.name:lower()] = z.name end
  local found = 0
  for _, cat in ipairs(cats) do
    local okN, n = pcall(GetCategoryNumAchievements, cat)
    if okN and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 200) do
        local okA, id, name = pcall(GetAchievementInfo, cat, i)
        local zone = okA and type(name) == "string" and not IsSecret(name) and name:match("^Explore%s+(.+)$")
        zone = zone and zoneByName[zone:lower()]
        if zone then
          local okK, nc = pcall(GetAchievementNumCriteria, id)
          if okK and type(nc) == "number" then
            st.ach[zone] = st.ach[zone] or {}
            for c = 1, math.min(nc, 60) do
              local okI, cname, _, completed = pcall(GetAchievementCriteriaInfo, id, c)
              if okI and type(cname) == "string" and not IsSecret(cname) then
                st.ach[zone][cname:lower()] = completed == true or nil
              end
            end
            found = found + 1
          end
        end
      end
    end
  end
  return found
end

---------------------------------------------------------------------------
-- Where to go
---------------------------------------------------------------------------
local contCache = {}
local function Continent(mapID)
  local c = contCache[mapID]
  if c ~= nil then return c or nil end
  local p = mapID
  for _ = 1, 4 do
    local par = ParentOf(p)
    if not par then break end
    p = par
    if C_Map and C_Map.GetMapInfo then
      local ok, info = pcall(C_Map.GetMapInfo, p)
      if ok and type(info) == "table" and Enum and Enum.UIMapType and info.mapType == Enum.UIMapType.Continent then contCache[mapID] = p return p end
    end
  end
  local r = p ~= mapID and p or nil
  contCache[mapID] = r or false
  return r
end

-- zone map ids of the same continent as mapID (from the data, via the parent map)
local function SiblingZones(mapID)
  local cont = Continent(mapID)
  local out = {}
  if not cont then return out, nil end
  for id in pairs(Data()) do
    if id ~= mapID and not EXCLUDE[id] and Continent(id) == cont then out[#out + 1] = id end
  end
  return out, cont
end

-- zone centre on the continent map (fractions), nil when unknown
local function ZoneCentreOnContinent(zone, cont)
  if not (C_Map and C_Map.GetMapRectOnMap) then return nil end
  local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, zone, cont)
  if not ok or not tonumber(l) or not tonumber(r) then return nil end
  return (l + r) / 2, (t + b) / 2, l, r, t, b
end

-- nearest unexplored area: { map, x, y, name, yards }. Current zone first, then the rest of the continent.
function X.Next()
  local map = ns.MyMap and ns.MyMap()
  if not map then return nil, "I do not know where you are (no map position)." end
  local px, py = ns.MapPos(map, "player")
  local function Pick(mapID)
    local p = X.Progress(mapID)
    if not p or #p.missing == 0 then return nil end
    local best, bd
    for _, a in ipairs(p.missing) do
      local d = px and Yards(mapID, px, py, a.x, a.y) or 0
      if not bd or d < bd then best, bd = a, d end
    end
    return { map = mapID, x = best.x, y = best.y, name = best.name, yards = px and bd or nil, zone = p.name }
  end
  if Data()[map] then
    local r = Pick(map)
    if r then return r end
  end
  -- continent: nearest zone (by the zone rectangle on the continent map) that still has unexplored areas
  local zones, cont = SiblingZones(map)
  if not cont then
    if Data()[map] then return nil, "Everything in " .. MapName(map) .. " is explored." end
    return nil, "No exploration data for this map."
  end
  local cx, cy = ns.MapPos(cont, "player")
  local best, bd
  for _, z in ipairs(zones) do
    local p = X.Progress(z)
    if p and #p.missing > 0 then
      local zx, zy = ZoneCentreOnContinent(z, cont)
      local d = (cx and zx) and ((zx - cx) ^ 2 + (zy - cy) ^ 2) or 1e9
      if not bd or d < bd then best, bd = z, d end
    end
  end
  if not best then return nil, Data()[map] and ("Everything in " .. MapName(map) .. " and this continent is explored.") or "Everything on this continent is explored." end
  -- inside the chosen zone take its first missing area (no player position on that map: use the zone centre)
  local p = X.Progress(best)
  local a = p.missing[1]
  return { map = best, x = a.x, y = a.y, name = a.name, zone = p.name, otherZone = true }
end

function X.SetWaypoint(r)
  if ns.Farm and ns.Farm.SetTarget then ns.Farm.SetTarget(r.map, r.x, r.y, "Explore: " .. r.name) end
  if TomTom and TomTom.AddWaypoint then
    pcall(TomTom.AddWaypoint, TomTom, r.map, r.x, r.y, { title = "Duet explore: " .. r.name, persistent = false, minimap = true, world = true })
  end
end

---------------------------------------------------------------------------
-- World map overlay
---------------------------------------------------------------------------
local canvasFrame, texPool, labelPool, zoneBoxes = nil, {}, {}, {}

local function EnsureCanvas()
  if canvasFrame then return canvasFrame end
  if not (WorldMapFrame and WorldMapFrame.GetCanvas and CreateFrame) then return nil end
  local okC, canvas = pcall(WorldMapFrame.GetCanvas, WorldMapFrame)
  if not okC or not canvas then return nil end
  canvasFrame = CreateFrame("Frame", "DuetExploreOverlay", canvas)
  canvasFrame:SetAllPoints(canvas)
  canvasFrame:SetFrameStrata("HIGH")
  canvasFrame.canvas = canvas
  return canvasFrame
end

local function Tex(i)
  local t = texPool[i]
  if not t then
    t = canvasFrame:CreateTexture(nil, "OVERLAY")
    texPool[i] = t
  end
  return t
end
local function Label(i)
  local f = labelPool[i]
  if not f then
    f = canvasFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f:SetTextColor(1, 0.85, 0.85)
    labelPool[i] = f
  end
  return f
end

local function HideAll(fromTex, fromLabel)
  for i = fromTex or 1, #texPool do texPool[i]:Hide() end
  for i = fromLabel or 1, #labelPool do labelPool[i]:Hide() end
end

-- red / yellow / green by progress
local function PctColour(pct)
  if pct >= 100 then return 0.2, 0.9, 0.2 end
  if pct >= 50 then return 0.95, 0.8, 0.15 end
  return 0.95, 0.2, 0.2
end

-- the tiles of an overlay, row-major, 256 px each (the same split the game uses)
local function Pow2(n) local f = 16 while f < n do f = f * 2 end return f end
local function ForEachTile(ov, fn)
  local files, w, h = ov[7], ov[2], ov[3]
  local cols = math.max(1, math.ceil(w / 256))
  for i, fid in ipairs(files or {}) do
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    fn(fid, c * 256, r * 256, math.min(256, w - c * 256), math.min(256, h - r * 256))
  end
end

function X.DrawZone(mapID)
  local cw, ch = CanvasSize(mapID)
  local k = canvasFrame.canvas:GetWidth() / cw
  if not (k > 0) then k = 1 end
  local areas = X.Areas(mapID)
  local nt, nl = 0, 0
  for _, a in ipairs(areas or {}) do
    if not a.explored then
      local drewTile = false
      if a.ov[7] and #a.ov[7] > 0 then
        ForEachTile(a.ov, function(fid, dx, dy, tw, th)
          nt = nt + 1
          local t = Tex(nt)
          t:ClearAllPoints()
          t:SetTexture(fid)
          t:SetTexCoord(0, tw < 256 and tw / Pow2(tw) or 1, 0, th < 256 and th / Pow2(th) or 1)
          t:SetVertexColor(1, 0.15, 0.15, 0.6)
          t:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", (a.ov[4] + dx) * k, -(a.ov[5] + dy) * k)
          t:SetSize(tw * k, th * k)
          t:Show()
          drewTile = true
        end)
      end
      if not drewTile then
        nt = nt + 1
        local t = Tex(nt)
        t:ClearAllPoints()
        t:SetColorTexture(1, 0.1, 0.1, 0.3)
        t:SetTexCoord(0, 1, 0, 1)
        t:SetVertexColor(1, 1, 1, 1)
        t:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", a.ov[4] * k, -a.ov[5] * k)
        t:SetSize(a.w * k, a.h * k)
        t:Show()
      end
      nl = nl + 1
      local l = Label(nl)
      l:ClearAllPoints()
      l:SetPoint("CENTER", canvasFrame, "TOPLEFT", a.x * cw * k, -a.y * ch * k)
      l:SetText(a.name)
      l:Show()
    end
  end
  HideAll(nt + 1, nl + 1)
end

function X.DrawContinent(mapID)
  local nt, nl = 0, 0
  local k = canvasFrame.canvas:GetWidth()
  local kh = canvasFrame.canvas:GetHeight()
  for zone in pairs(Data()) do
    if not EXCLUDE[zone] and Continent(zone) == mapID then
      local p = X.Progress(zone)
      local _, _, l, r, t, b = ZoneCentreOnContinent(zone, mapID)
      if p and l and p.total > 0 then
        nt = nt + 1
        local tx = Tex(nt)
        tx:ClearAllPoints()
        tx:SetTexture(nil)
        local cr, cg, cb = PctColour(p.pct)
        tx:SetColorTexture(cr, cg, cb, 0.28)
        tx:SetTexCoord(0, 1, 0, 1)
        tx:SetVertexColor(1, 1, 1, 1)
        tx:SetPoint("TOPLEFT", canvasFrame, "TOPLEFT", l * k, -t * kh)
        tx:SetSize((r - l) * k, (b - t) * kh)
        tx:Show()
        nl = nl + 1
        local lb = Label(nl)
        lb:ClearAllPoints()
        lb:SetPoint("CENTER", canvasFrame, "TOPLEFT", (l + r) / 2 * k, -(t + b) / 2 * kh)
        lb:SetText(p.name .. " " .. p.pct .. "%")
        lb:Show()
      end
    end
  end
  HideAll(nt + 1, nl + 1)
end

function X._pools() return texPool, labelPool, canvasFrame end

function X.Draw()
  if not X.Enabled() then if canvasFrame then canvasFrame:Hide() end return end
  if not (WorldMapFrame and WorldMapFrame:IsShown()) then if canvasFrame then canvasFrame:Hide() end return end
  if not EnsureCanvas() then return end
  local okM, mapID = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
  if not okM or not mapID or IsSecret(mapID) then canvasFrame:Hide() return end
  X.drawn = mapID
  if Data()[mapID] and not EXCLUDE[mapID] then
    canvasFrame:Show()
    X.DrawZone(mapID)
  elseif C_Map and C_Map.GetMapInfo and Enum and Enum.UIMapType then
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if ok and type(info) == "table" and info.mapType == Enum.UIMapType.Continent then
      canvasFrame:Show()
      X.DrawContinent(mapID)
    else
      canvasFrame:Hide()
    end
  else
    canvasFrame:Hide()
  end
end

---------------------------------------------------------------------------
-- Events and ticker
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event)
  if event == "PLAYER_ENTERING_WORLD" then
    C_Timer.After(5, function() X.ScanAchievements() X.LearnHere() end)
  elseif event == "ACHIEVEMENT_EARNED" then
    X.ScanAchievements()
  else
    X.LearnHere()
  end
end))
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ACHIEVEMENT_EARNED" }) do pcall(ev.RegisterEvent, ev, e) end

local ticker = CreateFrame("Frame")
local accL, accD, accF = 0, 0, 0
ticker:SetScript("OnUpdate", ns.Safe(function(_, dt)
  accL, accD, accF = accL + dt, accD + dt, accF + dt
  if accL >= LEARN_EVERY then accL = 0 if not ns.InCombat() then X.LearnHere() end end
  if accD >= DRAW_EVERY then
    accD = 0
    local shown = WorldMapFrame and WorldMapFrame:IsShown()
    local okM, m = false, nil
    if shown then okM, m = pcall(WorldMapFrame.GetMapID, WorldMapFrame) end
    if not shown or not okM or m ~= X.drawn or accF >= 2 or not (canvasFrame and canvasFrame:IsShown()) then accF = 0 X.Draw() end
  end
end))

---------------------------------------------------------------------------
-- Slash
---------------------------------------------------------------------------
local function Status()
  local map = ns.MyMap and ns.MyMap()
  if map and Data()[map] then
    local p = X.Progress(map)
    Print(string.format("%s: %d / %d areas explored (%d%%).", p.name, p.done, p.total, p.pct))
  else
    Print("No exploration data for the map you are on.")
  end
  local d, t, pct = X.Overall()
  Print(string.format("Whole world: %d / %d areas (%d%%). /duet explore next, /duet explore list.", d, t, pct))
end

ns.slash.explore = function(rest)
  local cdb = CDB()
  rest = (rest or ""):lower()
  if (rest == "on" or rest == "off") and cdb then
    cdb.exploreOverlay = rest == "on"
    Print("Exploration overlay on the world map: " .. rest)
    X.Draw()
  elseif rest == "next" or rest == "go" then
    local r, why = X.Next()
    if not r then Print(why or "Nothing left to explore here.") return end
    X.SetWaypoint(r)
    Print(string.format("Next: %s (%s)%s. Arrow set.", r.name, r.zone or MapName(r.map), r.yards and string.format(", about %d yards", r.yards) or ""))
  elseif rest == "list" then
    local map = ns.MyMap and ns.MyMap()
    local p = map and X.Progress(map)
    if not p then Print("No exploration data for the map you are on.") return end
    Print(string.format("%s: %d / %d (%d%%).", p.name, p.done, p.total, p.pct))
    if #p.missing == 0 then Print("Everything here is explored.") return end
    local names = {}
    for _, a in ipairs(p.missing) do names[#names + 1] = a.name end
    Print("Missing: " .. table.concat(names, ", "))
  elseif rest == "clear" or rest == "stop" then
    if ns.Farm and ns.Farm.SetTarget then ns.Farm.SetTarget(nil) end
    Print("Exploration arrow cleared.")
  else
    Status()
  end
end
table.insert(ns.help, { cat = "adventure", text = "/duet explore [on|off|next|list|clear] - red overlay on unexplored map areas, arrow to the nearest one, list of missing areas" })
