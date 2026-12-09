-- Duet Forever: tanking, rare/elites, shared cooldowns, duet gold, herb and ore pins
local _, ns = ...
if not ns or not ns.handlers then return end

local Fd = {}
ns.Field = Fd
local Print, IsSecret, Enqueue = ns.Print, ns.IsSecret, ns.Enqueue
local myClass = ns.myClass

local function Now() return GetTime() end
local function MyPos()
  local map = ns.MyMap()
  if not map then return nil end
  local x, y = ns.MapPos(map, "player")
  if not x then return nil end
  return map, x, y
end

---------------------------------------------------------------------------
-- World map pins (rares, herbs) + TomTom if present
---------------------------------------------------------------------------
local pins, pinPool = {}, {}
local function AddPin(map, x, y, label, r, g, b, ttl)
  if #pins >= 40 then table.remove(pins, 1) end -- bounded: a flood of RA/HB must not create endless pins/frames
  pins[#pins + 1] = { map = map, x = x, y = y, label = label, r = r, g = g, b = b, expires = Now() + (ttl or 600) }
  if TomTom and TomTom.AddWaypoint then
    pcall(TomTom.AddWaypoint, TomTom, map, x, y, { title = "Duet: " .. label, persistent = false, minimap = true, world = true })
  end
end

local function PinFrame(i)
  if pinPool[i] then return pinPool[i] end
  if not (WorldMapFrame and WorldMapFrame.GetCanvas) then return nil end
  local f = CreateFrame("Frame", nil, WorldMapFrame:GetCanvas())
  f:SetSize(20, 20)
  f:SetFrameStrata("HIGH")
  f.dot = f:CreateTexture(nil, "ARTWORK")
  f.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  f.dot:SetAllPoints()
  f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.label:SetPoint("BOTTOM", f, "TOP", 0, 1)
  pinPool[i] = f
  return f
end

local function ConvertTo(fromMap, x, y, toMap)
  if fromMap == toMap then return x, y end
  if not (C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, fromMap, CreateVector2D(x, y))
  if not ok or not cont then return nil end
  local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, toMap)
  if not ok2 or not pos or not pos.x or pos.x < 0 or pos.x > 1 or pos.y < 0 or pos.y > 1 then return nil end
  return pos.x, pos.y
end

local function UpdatePins()
  for i = #pins, 1, -1 do if pins[i].expires < Now() then table.remove(pins, i) end end
  local shown = WorldMapFrame and WorldMapFrame:IsShown()
  local mapID = shown and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local used = 0
  if mapID then
    local canvas = WorldMapFrame:GetCanvas()
    local sc = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1
    for _, p in ipairs(pins) do
      local x, y = ConvertTo(p.map, p.x, p.y, mapID)
      local f = x and PinFrame(used + 1)
      if f then
        used = used + 1
        f:SetScale(1 / sc)
        f:ClearAllPoints()
        f:SetPoint("CENTER", canvas, "TOPLEFT", x * canvas:GetWidth() * sc, -y * canvas:GetHeight() * sc)
        f.dot:SetVertexColor(p.r, p.g, p.b)
        f.label:SetText(p.label)
        f:Show()
      end
    end
  end
  for i = used + 1, #pinPool do pinPool[i]:Hide() end
end

---------------------------------------------------------------------------
-- 1) Tanking: who has aggro + Righteous Fury
-- Each of you detects aggro on YOURSELF (player's UnitThreatSituation) and sends AG.
-- The tank gets an alert "mob hits <partner>"; the other side usually ignores it.
---------------------------------------------------------------------------
local RIGHTEOUS_FURY = 25780
local lastAggroSent, lastAggroShown = 0, 0
local function CheckMyAggro()
  if not IsInGroup() or not ns.PartnerUnit() then return end
  local ok, st = pcall(UnitThreatSituation, "player")
  if not ok or IsSecret(st) or st == nil then return end
  if st >= 2 and Now() - lastAggroSent > 3 then
    lastAggroSent = Now()
    Enqueue("AG^1")
  end
end

ns.handlers.AG = function(a, name)
  local db = ns.DB()
  if not db or db.tankAlert == false then return end
  if myClass ~= "PALADIN" and not db.tankAlertAll then return end -- alert mainly for the tank
  if Now() - lastAggroShown < 3 then return end
  lastAggroShown = Now()
  ns.BigText("|cffff5050Mob hits: " .. name .. "!|r")
  ns.Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
end

function Fd.FuryReminder()
  local cdb = ns.CDB()
  if myClass ~= "PALADIN" or not cdb or ns.InCombat() then return nil end
  if not ns.Knows(RIGHTEOUS_FURY) then return nil end
  local inDungeon = IsInInstance and select(2, IsInInstance()) == "party"
  if not (inDungeon or cdb.tankMode) then return nil end
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
  local rf = ns.SpellName(RIGHTEOUS_FURY)
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not aura then break end
    if IsSecret(aura.name) then return nil end
    if aura.name == rf or aura.spellId == RIGHTEOUS_FURY then return nil end
  end
  return "Turn on Righteous Fury (you are tanking)"
end

---------------------------------------------------------------------------
-- 2) Rare / elite: alert for both with position
---------------------------------------------------------------------------
local seenRare = {}
local CLASS_LABEL = { rare = "RARE", rareelite = "RARE ELITE", worldboss = "BOSS", elite = "Elite" }
local function CheckRare(unit)
  local db = ns.DB()
  if not db or db.rareAlert == false or not ns.Flag(UnitExists, unit) or ns.Flag(UnitIsPlayer, unit) then return end
  local okC, cls = pcall(UnitClassification, unit)
  if not okC or IsSecret(cls) or not CLASS_LABEL[cls] then return end
  if cls == "elite" and not db.eliteAlert then return end
  if ns.Flag(UnitIsDead, unit) then return end
  local okG, guid = pcall(UnitGUID, unit)
  if not okG or not guid or IsSecret(guid) then return end
  local npc = select(6, strsplit("-", guid))
  if not npc or seenRare[npc] and Now() - seenRare[npc] < 300 then return end
  seenRare[npc] = Now()
  local name = UnitName(unit)
  if IsSecret(name) then return end
  local map, x, y = MyPos()
  local label = CLASS_LABEL[cls] .. ": " .. (name or "?")
  ns.BigText("|cffffd100" .. label .. "|r")
  ns.Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
  if map then AddPin(map, x, y, label, 1, 0.82, 0, 600) end
  if IsInGroup() then
    Enqueue(string.format("RA^%s^%s^%s^%s^%s", ns.Clean(name), cls, map or 0, x and string.format("%.4f", x) or 0, y and string.format("%.4f", y) or 0))
  end
end

ns.handlers.RA = function(a, from)
  local db = ns.DB()
  if not db or db.rareAlert == false then return end
  local name, cls = ns.Utf8Cut(a[2] or "?", 40), a[3]
  if not CLASS_LABEL[cls] then return end
  local map, x, y = ns.NumIn(a[4], 1, 1e6), ns.NumIn(a[5], 0, 1), ns.NumIn(a[6], 0, 1)
  local label = CLASS_LABEL[cls] .. ": " .. name
  ns.BigText("|cffffd100" .. from .. " sees " .. label .. "|r")
  ns.Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
  if map and x and y and x > 0 then
    AddPin(map, x, y, label, 1, 0.82, 0, 600)
    Print(string.format("%s sees %s (%.1f, %.1f) - marked on the map", from, label, x * 100, y * 100))
  end
end

---------------------------------------------------------------------------
-- 3) Shared cooldowns: casting an important spell -> CD^id^time, partner sees icons
---------------------------------------------------------------------------
local CDS = {
  PALADIN = { { 633, 3600 }, { 642, 300 }, { 1022, 300 }, { 19752, 3600 }, { 853, 60 } },
  DRUID   = { { 29166, 360 }, { 20484, 1800 }, { 1850, 300 }, { 22812, 60 }, { 22842, 180 } },
}
local CD_BY_NAME = {} -- name -> { baseID, duration }
local function BuildCDNames()
  for _, list in pairs(CDS) do
    for _, e in ipairs(list) do local n = ns.SpellName(e[1]) if n then CD_BY_NAME[n] = e end end
  end
end

local partnerCDs = {} -- baseID -> end time (GetTime)
local function OnMyCast(spellID)
  if not spellID or IsSecret(spellID) then return end
  local n = ns.SpellName(spellID)
  local e = n and not IsSecret(n) and CD_BY_NAME[n]
  if e and IsInGroup() then Enqueue("CD^" .. e[1] .. "^" .. e[2]) end
end
ns.handlers.CD = function(a)
  local id, dur = ns.NumIn(a[2], 1, 1e7), ns.NumIn(a[3], 1, 7200)
  if id and dur then partnerCDs[id] = Now() + dur end
end

local cdFrame
local function CreateCDFrame()
  local anchor = ns.Frame
  if not anchor then return end
  cdFrame = CreateFrame("Frame", "DuetPartnerCDs", anchor)
  cdFrame:SetSize(230, 40)
  cdFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  cdFrame.icons = {}
  for i = 1, 5 do
    local b = CreateFrame("Frame", nil, cdFrame)
    b:SetSize(24, 24)
    b:SetPoint("TOPLEFT", 4 + (i - 1) * 28, -2)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.time = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.time:SetPoint("BOTTOM", 0, -1)
    cdFrame.icons[i] = b
  end
  cdFrame.gold = cdFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cdFrame.gold:SetPoint("TOPLEFT", 6, -28)
end

local function FmtTime(s)
  if s >= 3600 then return string.format("%dh", math.ceil(s / 3600)) end
  if s >= 60 then return string.format("%dm", math.ceil(s / 60)) end
  return string.format("%d", s)
end

local gold = { me = nil, partner = nil }
local function Money(c)
  if not c then return "?" end
  if GetCoinTextureString then return GetCoinTextureString(c) end
  return string.format("%dg %ds", math.floor(c / 10000), math.floor(c / 100) % 100)
end

local function UpdateCDFrame()
  if not cdFrame then return end
  local db = ns.DB()
  local pClass = ns.P.class
  local unit = ns.PartnerUnit()
  if unit then pClass = select(2, UnitClass(unit)) or pClass end
  local list = pClass and CDS[pClass]
  if not db or db.cdBar == false or not unit or not list or not ns.Frame:IsShown() then cdFrame:Hide() return end
  cdFrame:Show()
  for i, b in ipairs(cdFrame.icons) do
    local e = list[i]
    if e then
      local tex = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(e[1])) or (GetSpellTexture and GetSpellTexture(e[1]))
      b.tex:SetTexture(tex or 134400)
      local left = (partnerCDs[e[1]] or 0) - Now()
      if left > 0 then
        b.tex:SetDesaturated(true) b.tex:SetAlpha(0.6) b.time:SetText(FmtTime(left))
      else
        b.tex:SetDesaturated(false) b.tex:SetAlpha(1) b.time:SetText("")
      end
      b:Show()
    else
      b:Hide()
    end
  end
  gold.me = GetMoney and GetMoney() or gold.me
  if gold.me and gold.partner then
    cdFrame.gold:SetText("Gold: You " .. Money(gold.me) .. "   " .. ns.PartnerName() .. " " .. Money(gold.partner))
  else
    cdFrame.gold:SetText("")
  end
end

---------------------------------------------------------------------------
-- 4) Duet gold
---------------------------------------------------------------------------
local lastGoldSent = 0
local function SendGold(force)
  gold.me = GetMoney and GetMoney() or nil
  if not gold.me or not IsInGroup() then return end
  if not force and Now() - lastGoldSent < 30 then return end
  lastGoldSent = Now()
  Enqueue("GO^" .. gold.me)
end
ns.handlers.GO = function(a) gold.partner = ns.NumIn(a[2], 0, 1e12) end

function Fd.SellReport()
  if not (ns.Loot and ns.Loot.Verdict) then return end
  local C = C_Container or {}
  local numSlots = C.GetContainerNumSlots or GetContainerNumSlots
  local itemLink = C.GetContainerItemLink or GetContainerItemLink
  if not numSlots or not itemLink then return end
  local ah, vendor = {}, 0
  for bag = 0, 4 do
    for slot = 1, (numSlots(bag) or 0) do
      local link = itemLink(bag, slot)
      if link then
        local text = table.concat(ns.Loot.Verdict(link) or {}, " ")
        if text:find("List on AH", 1, true) then ah[#ah + 1] = link end
        if text:find("grey", 1, true) then
          local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
          local sell = f and select(11, f(link)) or 0
          local info = C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
          vendor = vendor + (sell or 0) * ((type(info) == "table" and info.stackCount) or 1)
        end
      end
    end
  end
  Print("|cffffd100For AH|r (" .. #ah .. "): " .. (#ah > 0 and table.concat(ah, " ") or "-"))
  Print("Grey items for vendor: " .. Money(vendor))
  SendGold(true)
  if gold.partner then Print("Duet total: " .. Money((gold.me or 0) + gold.partner)) end
end

---------------------------------------------------------------------------
-- 5) Herbs and ore: hovering a node -> pin for the partner
---------------------------------------------------------------------------
local HERB_ITEMS = { 2447, 765, 2449, 785, 2450, 2452, 3820, 2453, 3355, 3369, 3356, 3357, 3358, 3818, 3819, 3821,
                     4625, 8831, 8836, 8838, 8839, 8845, 8846, 13463, 13464, 13465, 13466, 13467, 13468 }
local NODE_NAMES = {}
local function BuildNodeNames()
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  for _, id in ipairs(HERB_ITEMS) do
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    local n = f and f(id)
    if n then NODE_NAMES[n] = "herb" end
  end
end
local function NodeKind(text)
  if IsSecret(text) or not text then return nil end
  if NODE_NAMES[text] then return NODE_NAMES[text] end
  if text:find(" Vein$") or text:find(" Deposit$") then return "ore" end
  return nil
end

local sentNodes = {}
local function OnWorldTooltip()
  local db = ns.DB()
  if not db or db.nodePins == false or not GameTooltip then return end
  local unitName = GameTooltip:GetUnit()
  if IsSecret(unitName) or unitName then return end
  local line = GameTooltipTextLeft1
  local text = line and line:GetText()
  local kind = NodeKind(text)
  if not kind then return end
  local map, x, y = MyPos()
  if not map then return end
  local key = string.format("%s@%d:%.2f:%.2f", text, map, x, y)
  if sentNodes[key] and Now() - sentNodes[key] < 300 then return end
  sentNodes[key] = Now()
  if IsInGroup() then Enqueue(string.format("HB^%s^%s^%d^%.4f^%.4f", ns.Clean(text), kind, map, x, y)) end
end
ns.handlers.HB = function(a, from)
  local name, kind = ns.Utf8Cut(a[2] or "?", 40), a[3]
  local map, x, y = ns.NumIn(a[4], 1, 1e6), ns.NumIn(a[5], 0, 1), ns.NumIn(a[6], 0, 1)
  if not map or not x or not y then return end
  local r, g, b = 0.2, 1, 0.2
  if kind == "ore" or kind == "ruda" then r, g, b = 0.8, 0.6, 0.3 end
  AddPin(map, x, y, name, r, g, b, 900)
  Print(string.format("%s marked: %s (%.1f, %.1f)", from, name, x * 100, y * 100))
end

---------------------------------------------------------------------------
-- Events, refresh, commands
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "UNIT_THREAT_SITUATION_UPDATE" then
    if ... == "player" then CheckMyAggro() end
  elseif event == "PLAYER_TARGET_CHANGED" then
    CheckRare("target")
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    CheckRare(...)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" then OnMyCast(spellID) end
  elseif event == "PLAYER_MONEY" then
    SendGold()
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
    C_Timer.After(5, function() SendGold(true) end)
  elseif event == "SPELLS_CHANGED" then
    BuildCDNames()
  end
end))
for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "PLAYER_MONEY", "GROUP_ROSTER_UPDATE",
                     "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
if ev.RegisterUnitEvent then
  pcall(ev.RegisterUnitEvent, ev, "UNIT_THREAT_SITUATION_UPDATE", "player")
  pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
else
  pcall(ev.RegisterEvent, ev, "UNIT_THREAT_SITUATION_UPDATE")
  pcall(ev.RegisterEvent, ev, "UNIT_SPELLCAST_SUCCEEDED")
end

local ticker = CreateFrame("Frame")
local acc, furyAcc = 0, 0
local lastFury
ticker:SetScript("OnUpdate", ns.Safe(function(_, dt)
  acc, furyAcc = acc + dt, furyAcc + dt
  if acc >= 0.5 then acc = 0 UpdateCDFrame() UpdatePins() end
  if furyAcc >= 5 then
    furyAcc = 0
    local msg = Fd.FuryReminder()
    if msg and msg ~= lastFury then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) end
    lastFury = msg
  end
end))

table.insert(ns.onLoad, function()
  BuildCDNames()
  BuildNodeNames()
  CreateCDFrame()
  if GameTooltip and GameTooltip.HookScript then pcall(GameTooltip.HookScript, GameTooltip, "OnShow", ns.Safe(OnWorldTooltip)) end
end)

local function Toggle(key, rest, label, store)
  local t = store or ns.DB()
  if rest == "on" then t[key] = true elseif rest == "off" then t[key] = false else t[key] = t[key] == false end
  Print(label .. ": " .. (t[key] ~= false and "on" or "off"))
end
ns.slash.tank = function(rest)
  local cdb = ns.CDB()
  if rest == "alarm" then Toggle("tankAlert", "", "Alert 'mob hits partner'") return end
  if rest == "on" then cdb.tankMode = true elseif rest == "off" then cdb.tankMode = false else cdb.tankMode = not cdb.tankMode end
  Print("Tank mode outside dungeons (Righteous Fury reminder): " .. (cdb.tankMode and "on" or "off"))
end
ns.slash.rare = function(rest)
  local db = ns.DB()
  if rest == "elites" or rest == "elity" then db.eliteAlert = not db.eliteAlert Print("Elite alert: " .. (db.eliteAlert and "on" or "off")) return end
  Toggle("rareAlert", rest, "Rare alert")
end
ns.slash.cd = function(rest) Toggle("cdBar", rest, "Partner cooldowns under the panel") end
ns.slash.gold = function() Fd.SellReport() end
ns.slash.sell = ns.slash.gold
ns.slash.zloto = ns.slash.gold
ns.slash.sprzedaj = ns.slash.gold
ns.slash.nodes = function(rest) Toggle("nodePins", rest, "Sending herbs and ore to partner") end
ns.slash.ziola = ns.slash.nodes
table.insert(ns.help, { cat = "partner", text = "/duet tank [on/off/alarm], /duet rare [on/off/elites], /duet cd [on/off] - tank, rares, partner cooldowns" })
table.insert(ns.help, { cat = "loot", text = "/duet gold (or sell) - duet gold and what to list on AH, /duet nodes [on/off] - herb and ore pins for partner" })
