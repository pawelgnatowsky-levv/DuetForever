-- Duet Forever: camp respawn timers, mob profitability (XP/min, gold/min), shared quest route
-- No combat log (limited in Forever): kills are detected from the target, loot and nameplates.
local _, ns = ...
if not ns or not ns.handlers then return end

local Fm = {}
ns.Farm = Fm
local Print, IsSecret, Enqueue = ns.Print, ns.IsSecret, ns.Enqueue
local function Now() return GetTime() end

local DEFAULT_RESPAWN = 300 -- typical open-world respawn (5 min) until we learn a better value
local CAMP_RADIUS = 45      -- yards: kills of the same mob closer than this = one camp

---------------------------------------------------------------------------
-- Helpers: position, distance, npcID
---------------------------------------------------------------------------
local function MyPos()
  local map = ns.MyMap()
  if not map then return nil end
  local x, y = ns.MapPos(map, "player")
  if not x then return nil end
  return map, x, y
end

local sizeCache = {}
local function MapSize(map)
  if sizeCache[map] then return sizeCache[map][1], sizeCache[map][2] end
  local w, h = 1000, 1000
  if C_Map and C_Map.GetMapWorldSize then
    local ok, mw, mh = pcall(C_Map.GetMapWorldSize, map)
    if ok and mw and mw > 0 then w, h = mw, mh end
  end
  sizeCache[map] = { w, h }
  return w, h
end

local function Yards(map, x1, y1, x2, y2)
  local w, h = MapSize(map)
  local dx, dy = (x2 - x1) * w, (y2 - y1) * h
  return math.sqrt(dx * dx + dy * dy), dx, dy
end

local function NpcID(guid)
  if not guid or IsSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end

local function Money(c)
  c = math.floor((c or 0) + 0.5)
  if GetCoinTextureString then return GetCoinTextureString(c) end
  return string.format("%dg %ds %dc", math.floor(c / 10000), math.floor(c / 100) % 100, c % 100)
end

local function Clock(s)
  s = math.max(0, math.floor(s + 0.5))
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

---------------------------------------------------------------------------
-- Data (DB.farm = mob stats, DB.camps = camps with latest kills)
---------------------------------------------------------------------------
local function FarmDB()
  local db = ns.DB()
  if not db then return nil end
  db.farm = db.farm or {}
  db.camps = db.camps or {}
  return db
end

local function NpcStats(npc, name)
  local db = FarmDB()
  local s = db.farm[npc]
  if not s then
    s = { name = name, kills = 0, xp = 0, copper = 0, value = 0, time = 0, samples = {} }
    db.farm[npc] = s
  end
  if name and not IsSecret(name) then s.name = name end
  return s
end

local function RespawnFor(npc)
  local db = FarmDB()
  local s = db and db.farm[npc]
  if not s or #s.samples == 0 then return DEFAULT_RESPAWN, false end
  local t = {}
  for i, v in ipairs(s.samples) do t[i] = v end
  table.sort(t)
  return t[math.ceil(#t / 2)], true -- median
end

---------------------------------------------------------------------------
-- Camps: a kill -> nearest camp of that mob, or a new one
---------------------------------------------------------------------------
local function CampFor(npc, map, x, y, create)
  local db = FarmDB()
  local best, bestD
  for _, c in ipairs(db.camps) do
    if c.npc == npc and c.map == map then
      local d = Yards(map, c.x, c.y, x, y)
      if d < CAMP_RADIUS and (not bestD or d < bestD) then best, bestD = c, d end
    end
  end
  if not best and create then
    best = { npc = npc, map = map, x = x, y = y, n = 0, lastKill = 0 }
    table.insert(db.camps, best)
    while #db.camps > 60 do table.remove(db.camps, 1) end
  end
  return best
end

-- session time (GetTime) does not survive /reload, so we store a time() stamp instead
local function RecordCampKill(npc, map, x, y, from)
  local c = CampFor(npc, map, x, y, true)
  c.n = c.n + 1
  c.x, c.y = (c.x * 3 + x) / 4, (c.y * 3 + y) / 4 -- camp center drifts toward the kills
  c.lastKill = time()
  c.by = from
end

local function CampLeft(c)
  local resp = RespawnFor(c.npc)
  return c.lastKill + resp - time()
end

---------------------------------------------------------------------------
-- Kills: the target dies, or loot from the corpse
---------------------------------------------------------------------------
local counted = {}         -- guid -> true (never count twice)
local lastKill             -- { npc, at } to attribute XP and money
local lastKillAt = 0

local function OnKill(guid, name)
  local npc = NpcID(guid)
  if not npc or counted[guid] then return end
  counted[guid] = true
  local s = NpcStats(npc, name)
  s.kills = s.kills + 1
  local dt = lastKillAt > 0 and math.min(Now() - lastKillAt, 120) or 30
  s.time = s.time + dt
  lastKillAt = Now()
  lastKill = { npc = npc, at = Now() }
  local map, x, y = MyPos()
  if map then
    RecordCampKill(npc, map, x, y, ns.myName)
    if IsInGroup() then Enqueue(string.format("KL^%d^%d^%.4f^%.4f", npc, map, x, y)) end
  end
end

ns.handlers.KL = function(a, from)
  local npc, map, x, y = ns.NumIn(a[2], 1, 1e8), ns.NumIn(a[3], 1, 1e6), ns.NumIn(a[4], 0, 1), ns.NumIn(a[5], 0, 1)
  if npc and map and x and y then RecordCampKill(npc, map, x, y, from) end
end

-- respawn learning: a live mob of the same type shows up in the camp after a kill
local function OnLiveMob(unit)
  if not ns.Flag(UnitExists, unit) or ns.Flag(UnitIsDead, unit) or ns.Flag(UnitIsPlayer, unit) then return end
  local okG, guid = pcall(UnitGUID, unit)
  if not okG then return end
  local npc = NpcID(guid)
  if not npc or counted[guid] then return end
  local map, x, y = MyPos()
  if not map then return end
  local c = CampFor(npc, map, x, y, false)
  if not c or c.lastKill == 0 then return end
  local since = time() - c.lastKill
  if since < 45 or since > 1800 then return end
  local s = NpcStats(npc)
  table.insert(s.samples, since)
  while #s.samples > 9 do table.remove(s.samples, 1) end
  c.lastKill = 0 -- camp "is back"
  if IsInGroup() then Enqueue("RS^" .. npc .. "^" .. since) end
end

ns.handlers.RS = function(a)
  local npc, sec = ns.NumIn(a[2], 1, 1e8), ns.NumIn(a[3], 45, 1800)
  if not npc or not sec then return end
  -- only mobs we already know (own kill or a camp from KL): a peer must not grow DB.farm without bound
  local db = FarmDB()
  local known = db.farm[npc] ~= nil
  for _, c in ipairs(db.camps) do if c.npc == npc then known = true break end end
  if not known then return end
  local s = NpcStats(npc)
  table.insert(s.samples, sec)
  while #s.samples > 9 do table.remove(s.samples, 1) end
end

---------------------------------------------------------------------------
-- XP and loot: attributed to the last kill
---------------------------------------------------------------------------
local lastXP, lastXPMax
local function OnXP()
  local xp, mx = ns.Num(UnitXP("player")), ns.Num(UnitXPMax("player"))
  if not xp or not mx then return end
  if lastXP and lastKill and Now() - lastKill.at < 3 then
    local gain = xp - lastXP
    if gain < 0 then gain = (lastXPMax or 0) - lastXP + xp end
    if gain > 0 and gain < 100000 then local s = NpcStats(lastKill.npc) s.xp = s.xp + gain end
  end
  lastXP, lastXPMax = xp, mx
end

local lootMoney, lootNpc
local function OnLootOpened()
  lootMoney = GetMoney and GetMoney() or nil
  lootNpc = nil
  if not GetNumLootItems then return end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for slot = 1, GetNumLootItems() do
    local src = { GetLootSourceInfo and GetLootSourceInfo(slot) }
    local guid = src[1]
    local npc = NpcID(guid)
    if npc then
      lootNpc = lootNpc or npc
      if not counted[guid] then OnKill(guid) end
      local link = GetLootSlotLink and GetLootSlotLink(slot)
      if link and getInfo then
        local sell = select(11, getInfo(link)) or 0
        local ah
        local api = Auctionator and Auctionator.API and Auctionator.API.v1
        if api then local ok, p = pcall(api.GetAuctionPriceByItemLink, "DuetForever", link) if ok and type(p) == "number" then ah = p end end
        local qty = tonumber(src[2]) or 1
        local s = NpcStats(npc)
        s.value = s.value + math.max(sell, ah or 0) * qty
      end
    end
  end
end
local function OnLootClosed()
  if lootMoney and lootNpc and GetMoney then
    local gain = GetMoney() - lootMoney
    if gain > 0 then local s = NpcStats(lootNpc) s.copper = s.copper + gain end
  end
  lootMoney, lootNpc = nil, nil
end

---------------------------------------------------------------------------
-- Profitability
---------------------------------------------------------------------------
function Fm.Rates(npc)
  local db = FarmDB()
  local s = db and db.farm[npc]
  if not s or s.kills < 1 or s.time <= 0 then return nil end
  local mins = s.time / 60
  return { xpMin = s.xp / mins, goldMin = (s.copper + s.value) / mins, kills = s.kills, name = s.name }
end

-- line for the mob tooltip (appended by Loot.lua, if present)
function Fm.MobLine(unit)
  local okG, guid = pcall(UnitGUID, unit)
  local npc = okG and NpcID(guid)
  if not npc then return nil end
  local r = Fm.Rates(npc)
  local lines = {}
  if r then lines[#lines + 1] = string.format("Profit: %d XP/min, %s/min (%d kills)", r.xpMin, Money(r.goldMin), r.kills) end
  local resp, learned = RespawnFor(npc)
  lines[#lines + 1] = "Respawn: " .. Clock(resp) .. (learned and "" or " (estimate)")
  return lines
end

---------------------------------------------------------------------------
-- Quest route: objectives from both maps, order "nearest next"
---------------------------------------------------------------------------
local partnerPOI = {} -- { {id, x, y, map} }
local function MyQuestPOIs(map)
  local list = {}
  if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return list end
  local ok, quests = pcall(C_QuestLog.GetQuestsOnMap, map)
  if not ok or type(quests) ~= "table" then return list end
  for _, q in ipairs(quests) do
    if q.questID and q.x and q.y and not IsSecret(q.x) then
      list[#list + 1] = { id = q.questID, x = q.x, y = q.y, map = map, who = "you" }
    end
  end
  return list
end

function Fm.SendPOIs()
  local map = ns.MyMap()
  if not map or not IsInGroup() then return end
  local parts = {}
  local msg = "QP^" .. map .. "^"
  -- as many whole objectives as fit in one message (Enqueue cuts at 250 bytes, which would break the last entry)
  for _, p in ipairs(MyQuestPOIs(map)) do
    local entry = string.format("%d:%.3f:%.3f", p.id, p.x, p.y)
    if #msg + #entry + 1 > 250 then break end
    parts[#parts + 1] = entry
    msg = "QP^" .. map .. "^" .. table.concat(parts, ",")
  end
  Enqueue(msg)
end
ns.handlers.QP = function(a)
  local map = ns.NumIn(a[2], 1, 1e6)
  partnerPOI = {}
  if not map then return end
  for id, x, y in tostring(a[3] or ""):gmatch("(%d+):([%d%.]+):([%d%.]+)") do
    id, x, y = ns.NumIn(id, 1, 1e7), ns.NumIn(x, 0, 1), ns.NumIn(y, 0, 1)
    if id and x and y and #partnerPOI < 30 then partnerPOI[#partnerPOI + 1] = { id = id, x = x, y = y, map = map, who = "partner" } end
  end
end

local function QuestTitle(id)
  local f = C_QuestLog and C_QuestLog.GetTitleForQuestID
  local t = f and f(id)
  return t or ("Quest " .. id)
end

function Fm.Route()
  local map, px, py = MyPos()
  if not map then return {} end
  local pts, seen = {}, {}
  for _, p in ipairs(MyQuestPOIs(map)) do seen[p.id] = true pts[#pts + 1] = p end
  for _, p in ipairs(partnerPOI) do
    if p.map == map then
      if seen[p.id] then for _, q in ipairs(pts) do if q.id == p.id then q.who = "both" end end
      else pts[#pts + 1] = p end
    end
  end
  -- nearest next from the player's position
  local route, cx, cy = {}, px, py
  while #pts > 0 do
    local bi, bd
    for i, p in ipairs(pts) do
      local d = Yards(map, cx, cy, p.x, p.y)
      if not bd or d < bd then bi, bd = i, d end
    end
    local p = table.remove(pts, bi)
    p.dist = bd
    route[#route + 1] = p
    cx, cy = p.x, p.y
  end
  return route, map, px, py
end

---------------------------------------------------------------------------
-- Look: "Farm" panel (camps + profitability + route), same style as the Duet panel
---------------------------------------------------------------------------
local GOLD = { 1, 0.82, 0.2 }
local BAR = { 0.52, 0.36, 0.13 } -- bronze fill of the list bars (cream text stays readable on it)
local panel -- content frame of the journal page "list" (tabs Camps / Farm / Route)
local J = ns.UI and ns.UI.Journal
local FARM_TABS = { camps = true, farm = true, route = true }
local function Row(parent, i)
  local r = CreateFrame("Frame", nil, parent)
  r:SetHeight(18)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
  r:SetPoint("RIGHT", 0, 0)
  r.bar = CreateFrame("StatusBar", nil, r)
  r.bar:SetAllPoints()
  r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  r.bar:SetMinMaxValues(0, 1)
  local bg = r.bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.04, 0.025, 0.015, 0.75)
  r.left = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.left:SetPoint("LEFT", 4, 0)
  r.right = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.right:SetPoint("RIGHT", -4, 0)
  r.left:SetPoint("RIGHT", r.right, "LEFT", -4, 0)
  r.left:SetJustifyH("LEFT")
  return r
end

-- the journal (UI.lua) creates the window; here we only fill the shared content frame
local function BuildPage(content)
  panel = content
  panel.rows = {}
  for i = 1, 10 do panel.rows[i] = Row(panel, i) end
  panel.foot = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  panel.foot:SetPoint("BOTTOMLEFT", 0, 0)
  panel.foot:SetPoint("BOTTOMRIGHT", 0, 0)
  panel.foot:SetJustifyH("LEFT")
  panel.foot:SetJustifyV("BOTTOM")
  panel.foot:SetHeight(24)
end

local function SetRow(r, left, right, frac, cr, cg, cb)
  r.left:SetText(left)
  r.right:SetText(right or "")
  r.bar:SetValue(frac or 0)
  r.bar:SetStatusBarColor(cr or BAR[1], cg or BAR[2], cb or BAR[3], 0.9)
  r:Show()
end

local function FillCamps()
  local db = FarmDB()
  local map, px, py = MyPos()
  local list = {}
  for _, c in ipairs(db.camps) do
    if c.map == map and c.lastKill > 0 then
      local d = px and Yards(map, px, py, c.x, c.y) or 0
      if d < 400 then list[#list + 1] = { c = c, d = d, left = CampLeft(c) } end
    end
  end
  table.sort(list, function(a, b) return a.left < b.left end)
  local n = 0
  for _, e in ipairs(list) do
    if n >= #panel.rows then break end
    n = n + 1
    local s = db.farm[e.c.npc]
    local resp = RespawnFor(e.c.npc)
    local name = (s and s.name) or ("#" .. e.c.npc)
    if e.left <= 0 then
      SetRow(panel.rows[n], name .. string.format(" |cffc9b996%dyd|r", e.d), "|cff9dff8aready|r", 1, 0.25, 0.62, 0.22)
    else
      local frac = 1 - e.left / resp
      local cr, cg, cb = BAR[1], BAR[2], BAR[3]
      if e.left < 30 then cr, cg, cb = 0.25, 0.62, 0.22 end
      SetRow(panel.rows[n], name .. string.format(" |cffc9b996%dyd x%d|r", e.d, e.c.n), Clock(e.left), frac, cr, cg, cb)
    end
  end
  panel.foot:SetText(n == 0 and "Kill something and its respawn countdown will show up here" or "Green = about to respawn. Timing is learned from your kills.")
  return n
end

local function FillFarm()
  local db = FarmDB()
  local list, maxXP = {}, 1
  for npc, s in pairs(db.farm) do
    local r = Fm.Rates(npc)
    if r and r.kills >= 3 then list[#list + 1] = r if r.xpMin > maxXP then maxXP = r.xpMin end end
  end
  table.sort(list, function(a, b) return a.xpMin > b.xpMin end)
  local n = 0
  for _, r in ipairs(list) do
    if n >= #panel.rows then break end
    n = n + 1
    SetRow(panel.rows[n], (r.name or "?") .. string.format(" |cffc9b996x%d|r", r.kills),
      string.format("%d XP/min  %s", r.xpMin, Money(r.goldMin)), r.xpMin / maxXP)
  end
  panel.foot:SetText(n == 0 and "Needs at least 3 kills of a mob" or "Bar = XP/min relative to the best. Gold from loot + prices.")
  return n
end

local nextTarget
local function FillRoute()
  local route = Fm.Route()
  local n = 0
  nextTarget = route[1]
  for _, p in ipairs(route) do
    if n >= #panel.rows then break end
    n = n + 1
    local who = p.who == "both" and "|cff40ff40both|r" or (p.who == "partner" and ("|cffff7d0a" .. ns.PartnerName() .. "|r") or "you")
    SetRow(panel.rows[n], n .. ". " .. QuestTitle(p.id), string.format("%dyd %s", p.dist or 0, who), n == 1 and 1 or 0, 0.20, 0.42, 0.60)
  end
  panel.foot:SetText(n == 0 and "No quest objectives on this map" or "Order: always the nearest next objective")
  return n
end

local TITLES = { camps = "Camp respawns", farm = "Mob profitability", route = "Quest route" }
local function Render(tab)
  if not panel then return nil end
  for _, r in ipairs(panel.rows) do r:Hide() end
  if not FARM_TABS[tab] then tab = "camps" end
  J.SetSubtitle("|cffffd100" .. TITLES[tab] .. "|r", "list")
  local n
  if tab == "farm" then n = FillFarm() elseif tab == "route" then n = FillRoute() else n = FillCamps() end
  return math.max(n, 1) * 20 + 30
end
if J then
  J.AddTab("camps", "Camps", "list")
  J.AddTab("farm", "Farm", "list")
  J.AddTab("route", "Route", "list")
  J.Page("list", BuildPage, Render, "DuetFarmPanel")
end

function Fm.Refresh()
  if not J or not J.IsOn("list") then return end
  J.RefreshPage("list")
end

---------------------------------------------------------------------------
-- Camp markers with a countdown on the world map and minimap
---------------------------------------------------------------------------
local mapPins, miniPins = {}, {}
local function Pin(pool, i, parent, size)
  if pool[i] then return pool[i] end
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.ring = f:CreateTexture(nil, "BACKGROUND")
  f.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  f.ring:SetAllPoints()
  f.ring:SetVertexColor(0, 0, 0, 0.7)
  f.dot = f:CreateTexture(nil, "ARTWORK")
  f.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  f.dot:SetPoint("TOPLEFT", 2, -2)
  f.dot:SetPoint("BOTTOMRIGHT", -2, 2)
  f.text = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  f.text:SetPoint("TOP", f, "BOTTOM", 0, -1)
  pool[i] = f
  return f
end

local function PinStyle(f, left)
  if left <= 0 then f.dot:SetVertexColor(0.2, 0.9, 0.2) f.text:SetText("")
  elseif left < 30 then f.dot:SetVertexColor(0.3, 1, 0.3) f.text:SetText(Clock(left))
  else f.dot:SetVertexColor(GOLD[1], GOLD[2], GOLD[3]) f.text:SetText(Clock(left)) end
end

local MINIMAP_RADIUS = { [0] = 233.3, 200, 166.7, 133.3, 100, 66.7 }
local function UpdateMapPins()
  local db = FarmDB()
  if not db then return end
  local cdb = ns.CDB()
  local on = cdb.campPins ~= false
  -- world map
  local used = 0
  if on and WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetCanvas then
    local mapID = WorldMapFrame:GetMapID()
    local canvas = WorldMapFrame:GetCanvas()
    local sc = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1
    for _, c in ipairs(db.camps) do
      local left = CampLeft(c)
      if c.map == mapID and c.lastKill > 0 and left > -120 then
        used = used + 1
        local f = Pin(mapPins, used, canvas, 16)
        f:SetScale(1 / sc)
        f:ClearAllPoints()
        f:SetPoint("CENTER", canvas, "TOPLEFT", c.x * canvas:GetWidth() * sc, -c.y * canvas:GetHeight() * sc)
        PinStyle(f, left)
        f:Show()
      end
    end
  end
  for i = used + 1, #mapPins do mapPins[i]:Hide() end
  -- minimap
  used = 0
  local map, px, py = MyPos()
  if on and Minimap and map then
    local radius = MINIMAP_RADIUS[Minimap:GetZoom() or 0] or 233.3
    local half = Minimap:GetWidth() / 2
    local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
    local facing = rotate and GetPlayerFacing and GetPlayerFacing() or 0
    if IsSecret(facing) or not facing then facing = 0 end
    for _, c in ipairs(db.camps) do
      local left = CampLeft(c)
      if c.map == map and c.lastKill > 0 and left > -120 then
        local d, dx, dy = Yards(map, px, py, c.x, c.y)
        if d < radius * 0.95 then
          used = used + 1
          local f = Pin(miniPins, used, Minimap, 12)
          local mx, my = dx, -dy
          if rotate then
            local cs, sn = math.cos(facing), math.sin(facing)
            mx, my = dx * cs + (-dy) * sn, -dx * sn + (-dy) * cs -- rotate by -facing: facing direction points up
          end
          f:ClearAllPoints()
          f:SetPoint("CENTER", Minimap, "CENTER", mx / radius * half, my / radius * half)
          PinStyle(f, left)
          f:Show()
        end
      end
    end
  end
  for i = used + 1, #miniPins do miniPins[i]:Hide() end
end

---------------------------------------------------------------------------
-- Arrow to the next route objective (yellow, under the partner arrow)
---------------------------------------------------------------------------
local routeArrow
-- Fm.SetTarget(map, x, y, label): another module (Explore.lua) points the same arrow at a place; nil clears it. Auto-clears on arrival.
local extraTarget
function Fm.SetTarget(map, x, y, label)
  if map and x and y then extraTarget = { map = map, x = x, y = y, label = label or "Target" } else extraTarget = nil end
end
function Fm.GetTarget() return extraTarget end
local function UpdateRouteArrow()
  local cdb = ns.CDB()
  if not routeArrow then return end
  local tgt = extraTarget or (cdb.routeArrow and nextTarget) or nil
  if not tgt then routeArrow:Hide() return end
  local map, px, py = MyPos()
  if not map or tgt.map ~= map then routeArrow:Hide() return end
  local d, dx, dy = Yards(map, px, py, tgt.x, tgt.y)
  if extraTarget and d < 25 then extraTarget = nil routeArrow:Hide() return end
  local facing = GetPlayerFacing and GetPlayerFacing()
  if not facing or IsSecret(facing) then facing = 0 end
  routeArrow.arrow:SetRotation(math.atan2(-dx, -dy) - facing)
  routeArrow.text:SetText(string.format("%s  %dyd", tgt.label or QuestTitle(tgt.id), d))
  routeArrow:Show()
end

local function CreateRouteArrow()
  routeArrow = CreateFrame("Frame", "DuetRouteArrow", UIParent)
  routeArrow:SetSize(40, 50)
  local pos = ns.CDB().routeArrowPos
  if pos then routeArrow:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else routeArrow:SetPoint("TOP", UIParent, "TOP", 0, -235) end
  routeArrow:SetMovable(true)
  routeArrow:EnableMouse(true)
  routeArrow:RegisterForDrag("LeftButton")
  routeArrow:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  routeArrow:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rel, x, y = self:GetPoint()
    ns.CDB().routeArrowPos = { p, rel, x, y }
  end)
  routeArrow.arrow = routeArrow:CreateTexture(nil, "ARTWORK")
  routeArrow.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
  routeArrow.arrow:SetVertexColor(1, 0.82, 0.2)
  routeArrow.arrow:SetSize(36, 36)
  routeArrow.arrow:SetPoint("TOP")
  routeArrow.text = routeArrow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  routeArrow.text:SetPoint("TOP", routeArrow.arrow, "BOTTOM", 0, 2)
  routeArrow:Hide()
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local wasDead
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "PLAYER_TARGET_CHANGED" then
    wasDead = ns.Flag(UnitExists, "target") and ns.Flag(UnitIsDead, "target")
    OnLiveMob("target")
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    OnLiveMob(...)
  elseif event == "LOOT_OPENED" then
    pcall(OnLootOpened)
  elseif event == "LOOT_CLOSED" then
    pcall(OnLootClosed)
  elseif event == "PLAYER_XP_UPDATE" then
    OnXP()
  elseif event == "QUEST_LOG_UPDATE" or event == "ZONE_CHANGED_NEW_AREA" or event == "GROUP_ROSTER_UPDATE" then
    if not Fm.poiPending then Fm.poiPending = true C_Timer.After(3, function() Fm.poiPending = false Fm.SendPOIs() end) end
  end
end))
for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "LOOT_OPENED", "LOOT_CLOSED", "PLAYER_XP_UPDATE",
                     "QUEST_LOG_UPDATE", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end

local ticker = CreateFrame("Frame")
local acc, slow = 0, 0
ticker:SetScript("OnUpdate", ns.Safe(function(_, dt)
  acc, slow = acc + dt, slow + dt
  if acc < 0.2 then return end
  acc = 0
  -- target death (no combat log)
  if ns.Flag(UnitExists, "target") then
    local dead = ns.Flag(UnitIsDead, "target")
    if dead and not wasDead and not ns.Flag(UnitIsPlayer, "target") and ns.Flag(UnitCanAttack, "player", "target") then
      local okG, guid = pcall(UnitGUID, "target")
      local name = UnitName("target")
      if okG then OnKill(guid, not IsSecret(name) and name or nil) end
    end
    wasDead = dead
  end
  UpdateMapPins()
  UpdateRouteArrow()
  if slow > 1 then slow = 0 Fm.Refresh() end
end))

table.insert(ns.onLoad, function()
  FarmDB()
  OnXP()
  CreateRouteArrow()
  -- add profitability and respawn to the mob tooltip (Loot.lua)
  if ns.Loot and ns.Loot.MobLines then
    local base = ns.Loot.MobLines
    ns.Loot.MobLines = function(unit)
      local lines = base(unit) or {}
      if UnitExists(unit) and not ns.Flag(UnitIsPlayer, unit) then
        for _, l in ipairs(Fm.MobLine(unit) or {}) do lines[#lines + 1] = l end
      end
      return #lines > 0 and lines or nil
    end
  end
end)

ns.slash.farm = function(rest)
  local cdb = ns.CDB()
  rest = rest:lower()
  local tab
  if rest == "camps" or rest == "respawn" or rest == "obozy" then tab = "camps"
  elseif rest == "profit" or rest == "zysk" or rest == "oplacalnosc" then tab = "farm"
  elseif rest == "route" or rest == "trasa" then tab = "route"
  elseif rest == "pins" or rest == "piny" then cdb.campPins = cdb.campPins == false Print("Camp markers on the map: " .. (cdb.campPins ~= false and "on" or "off")) return
  elseif rest == "reset" then local db = FarmDB() db.farm, db.camps = {}, {} Print("Farm data cleared") return
  end
  if not J then Print("The journal window is not available.") return end
  if tab then J.Open(tab)
  elseif J.IsShown() and FARM_TABS[J.current] then J.Hide()
  else J.Open(FARM_TABS[cdb.farmTab] and cdb.farmTab or "camps") end
  Fm.Refresh()
end
ns.slash.farma = ns.slash.farm
ns.slash.route = function(rest)
  local cdb = ns.CDB()
  if rest == "off" then cdb.routeArrow = false else cdb.routeArrow = true if J then J.Open("route") end end
  Print("Arrow to the next quest objective: " .. (cdb.routeArrow and "on" or "off"))
  Fm.SendPOIs()
  Fm.Refresh()
end
ns.slash.trasa = ns.slash.route
table.insert(ns.help, { cat = "farm", text = "/duet farm [camps/profit/route/pins/reset] - camp respawns, mob profitability, quest route" })
table.insert(ns.help, { cat = "farm", text = "/duet route [off] - arrow to the nearest quest objective (yours and your partner's)" })
