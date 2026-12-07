-- Duet Forever: wspolny loot, profesje, werdykt sprzedaz/AH/disenchant, dropy na mobach
-- Wszystko dziala w tooltipach (przedmiot i mob) + komenda /duet dlajulci (lista z toreb).
local _, ns = ...
if not ns or not ns.handlers then return end

local L = {}
ns.Loot = L
local Print, IsSecret = ns.Print, ns.IsSecret
local myClass, myName = ns.myClass, ns.myName

---------------------------------------------------------------------------
-- Dane
---------------------------------------------------------------------------
local CLOTH = { -- itemID = { nazwa robocza, poziom mobow od, do }
  [2589] = { "Linen", 5, 20 }, [2592] = { "Wool", 15, 30 }, [4306] = { "Silk", 25, 40 },
  [4338] = { "Mageweave", 35, 55 }, [14047] = { "Runecloth", 48, 63 }, [14256] = { "Felcloth", 50, 63 },
}
local ENCHANT_MATS = {
  10940, 11083, 11137, 11176, 16204,                    -- pyly (dust)
  10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203, -- esencje
  10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725,        -- odlamki (shards)
}
local IS_ENCHANT = {} for _, id in ipairs(ENCHANT_MATS) do IS_ENCHANT[id] = true end

-- disenchant: zielone (uncommon) wg poziomu przedmiotu: { pyl, ilosc, esencja, odlamek }
local DE_TABLE = {
  { 15, 10940, 1.5, 10938, 10978 }, { 20, 10940, 2.5, 10939, 10978 }, { 25, 10940, 5, 10998, 10978 },
  { 30, 11083, 1.5, 11082, 11084 }, { 35, 11083, 3.5, 11134, 11138 }, { 40, 11137, 1.5, 11135, 11139 },
  { 45, 11137, 3.5, 11174, 11177 }, { 50, 11176, 1.5, 11175, 11178 }, { 55, 11176, 3.5, 16202, 14343 },
  { 65, 16204, 2.5, 16203, 14344 },
}

-- wagi statystyk: Levv (ret paladyn) i Julcia (feral druid)
local WEIGHTS = {
  PALADIN = { ITEM_MOD_STRENGTH_SHORT = 1, ITEM_MOD_AGILITY_SHORT = 0.5, ITEM_MOD_STAMINA_SHORT = 0.35,
              ITEM_MOD_INTELLECT_SHORT = 0.25, ITEM_MOD_SPIRIT_SHORT = 0.05, ITEM_MOD_ATTACK_POWER_SHORT = 0.5,
              ITEM_MOD_CRIT_RATING_SHORT = 10, ITEM_MOD_HIT_RATING_SHORT = 10, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 3,
              RESISTANCE0_NAME = 0.02 },
  DRUID   = { ITEM_MOD_AGILITY_SHORT = 1, ITEM_MOD_STRENGTH_SHORT = 0.9, ITEM_MOD_STAMINA_SHORT = 0.35,
              ITEM_MOD_INTELLECT_SHORT = 0.1, ITEM_MOD_SPIRIT_SHORT = 0.05, ITEM_MOD_ATTACK_POWER_SHORT = 0.45,
              ITEM_MOD_CRIT_RATING_SHORT = 12, ITEM_MOD_HIT_RATING_SHORT = 10, RESISTANCE0_NAME = 0.03 },
}
local ARMOR_MAX = { PALADIN = 4, DRUID = 2 } -- 4 plate, 3 mail, 2 leather, 1 cloth
local WEAPONS = {
  PALADIN = { [0] = true, [1] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true },
  DRUID   = { [4] = true, [5] = true, [10] = true, [13] = true, [15] = true },
}
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_SHIELD = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RELIC = { 18 },
}
local HUMANOID = { Humanoid = true, Humanoide = true, ["Humanoïde"] = true }

---------------------------------------------------------------------------
-- Pomocnicze
---------------------------------------------------------------------------
local function ItemInfo(link)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not f or not link then return nil end
  local ok, name, l2, quality, ilvl, req, _, _, _, equipLoc, _, sellPrice, classID, subclassID, bindType = pcall(f, link)
  if not ok or not name then return nil end
  return { name = name, link = l2, quality = quality, ilvl = ilvl or 0, req = req or 0, equipLoc = equipLoc,
           sell = sellPrice or 0, classID = classID, subclassID = subclassID, bind = bindType }
end

local function ItemID(link)
  if type(link) == "number" then return link end
  return link and tonumber(tostring(link):match("item:(%d+)"))
end

local function ItemStats(link)
  local f = (C_Item and C_Item.GetItemStats) or GetItemStats
  if not f or not link then return nil end
  local ok, t = pcall(f, link)
  return ok and t or nil
end

local function Score(class, link)
  local w, st = WEIGHTS[class], ItemStats(link)
  if not w or not st then return 0 end
  local sc = 0
  for k, v in pairs(st) do if w[k] and type(v) == "number" then sc = sc + w[k] * v end end
  return sc
end

local function CanUse(class, info)
  if not info then return false end
  if info.classID == 4 then -- pancerz
    local sub = info.subclassID or 0
    if sub == 6 then return class == "PALADIN" end           -- tarcza
    if sub >= 1 and sub <= 4 then return sub <= (ARMOR_MAX[class] or 1) end
    return true                                              -- pierscienie, naszyjniki, trinkety, relikwie
  elseif info.classID == 2 then
    return WEAPONS[class] and WEAPONS[class][info.subclassID] or false
  end
  return false
end

local function Money(c)
  c = math.floor((c or 0) + 0.5)
  if GetCoinTextureString then return GetCoinTextureString(c) end
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  return (g > 0 and (g .. "g ") or "") .. ((g > 0 or s > 0) and (s .. "s ") or "") .. cp .. "c"
end

-- ceny z Auctionatora (jesli jest)
local function AHPrice(linkOrID)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not api then return nil end
  local ok, p
  if type(linkOrID) == "number" then ok, p = pcall(api.GetAuctionPriceByItemID, "DuetForever", linkOrID)
  else ok, p = pcall(api.GetAuctionPriceByItemLink, "DuetForever", linkOrID) end
  return ok and type(p) == "number" and p or nil
end

---------------------------------------------------------------------------
-- Profesje (wlasne wykrywane, partnera z wiadomosci "PR")
---------------------------------------------------------------------------
local PROF_SPELLS = { ench = 7411, tail = 3908, herb = 2366, mine = 2575, skin = 8613 }
local PROF_LABEL = { ench = "Enchanting", tail = "Tailoring", herb = "Herbalism", mine = "Mining", skin = "Skinning" }
L.myProfs, L.partnerProfs = {}, {}

function L.DetectProfs()
  local t, names = {}, {}
  for key, id in pairs(PROF_SPELLS) do local n = ns.SpellName(id) if n then names[n] = key end end
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader = GetSkillLineInfo(i)
      if name and not isHeader and names[name] then t[names[name]] = true end
    end
  end
  if GetProfessions and GetProfessionInfo then
    for _, idx in ipairs({ GetProfessions() }) do
      local name = idx and GetProfessionInfo(idx)
      if name and names[name] then t[names[name]] = true end
    end
  end
  for key, id in pairs(PROF_SPELLS) do if ns.Knows(id) then t[key] = true end end
  L.myProfs = t
  return t
end

local function ProfString(t) local k = {} for key in pairs(t) do k[#k + 1] = key end table.sort(k) return table.concat(k, ",") end

function L.SendProfs()
  if not IsInGroup() then return end
  ns.Enqueue("PR^" .. ProfString(L.DetectProfs()))
end

ns.handlers.PR = function(a)
  local t = {}
  for key in tostring(a[2] or ""):gmatch("[a-z]+") do if PROF_LABEL[key] then t[key] = true end end
  L.partnerProfs = t
  local db = ns.DB()
  if db then db.partnerProfs = t end
end

local function PartnerHas(key)
  if next(L.partnerProfs) then return L.partnerProfs[key] end
  local db = ns.DB()
  return db and db.partnerProfs and db.partnerProfs[key] or false
end

-- kto z duetu potrzebuje danego materialu
local function MatFor(id)
  local key = CLOTH[id] and "tail" or (IS_ENCHANT[id] and "ench") or nil
  local db = ns.DB()
  if not key and db and db.wanted and db.wanted[id] then key = "list" end
  if not key then return nil end
  if key == "list" then return "lista materialow" end
  local pn = ns.PartnerName()
  if PartnerHas(key) then return pn .. " (" .. PROF_LABEL[key] .. ")" end
  if L.myProfs[key] then return "Ty (" .. PROF_LABEL[key] .. ")" end
  return nil
end

---------------------------------------------------------------------------
-- Ekwipunek partnera (EQ): do liczenia, czy przedmiot to dla niego upgrade
---------------------------------------------------------------------------
L.partnerGear = {}
function L.SendGear()
  if not IsInGroup() then return end
  local parts = {}
  for slot = 1, 18 do
    local id = GetInventoryItemID and GetInventoryItemID("player", slot)
    if id then parts[#parts + 1] = slot .. ":" .. id end
  end
  ns.Enqueue("EQ^" .. table.concat(parts, ","))
end
ns.handlers.EQ = function(a)
  local t = {}
  for slot, id in tostring(a[2] or ""):gmatch("(%d+):(%d+)") do
    slot, id = tonumber(slot), tonumber(id)
    if slot and slot >= 1 and slot <= 19 and id then
      t[slot] = id
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
  end
  L.partnerGear = t
end

local function PartnerClass()
  local u = ns.PartnerUnit()
  return (u and select(2, UnitClass(u))) or ns.P.class
end

-- przyrost punktow wzgledem najslabszego zalozonego przedmiotu w tym slocie
local function Delta(class, link, info, equippedFn)
  if not CanUse(class, info) then return nil end
  if info.req and info.req > 0 then
    local lvl = (class == myClass) and UnitLevel("player") or ns.P.level
    if lvl and info.req > lvl + 1 then return nil end
  end
  local slots = SLOTS[info.equipLoc]
  if not slots then return nil end
  local new, worst = Score(class, link), nil
  for _, slot in ipairs(slots) do
    local eq = equippedFn(slot)
    local sc = eq and Score(class, eq) or 0
    if not worst or sc < worst then worst = sc end
  end
  return new - (worst or 0)
end

local function MyEquipped(slot) return GetInventoryItemLink and GetInventoryItemLink("player", slot) end
local function PartnerEquipped(slot) local id = L.partnerGear[slot] return id and ("item:" .. id) or nil end

---------------------------------------------------------------------------
-- Disenchant: szacowana wartosc materialow
---------------------------------------------------------------------------
local function DEValue(info)
  if not info or (info.classID ~= 2 and info.classID ~= 4) or not info.quality or info.quality < 2 or info.quality > 4 then return nil end
  local row
  for _, r in ipairs(DE_TABLE) do if info.ilvl <= r[1] then row = r break end end
  row = row or DE_TABLE[#DE_TABLE]
  local dust, qty, ess, shard = row[2], row[3], row[4], row[5]
  local pd, pe, ps = AHPrice(dust), AHPrice(ess), AHPrice(shard)
  if info.quality >= 3 then return ps, { shard } end
  if not pd and not pe and not ps then return nil, { dust, ess, shard } end
  return 0.75 * qty * (pd or 0) + 0.2 * 1.5 * (pe or 0) + 0.05 * (ps or 0), { dust, ess, shard }
end

---------------------------------------------------------------------------
-- Werdykt dla przedmiotu
---------------------------------------------------------------------------
function L.Verdict(link)
  local info = ItemInfo(link)
  if not info then return nil end
  local id = ItemID(link)
  local lines = {}
  local pName = ns.PartnerName()
  local pClass = PartnerClass()

  -- 1) upgrade / kto roluje
  local dMe = Delta(myClass, link, info, MyEquipped)
  local dP = pClass and next(L.partnerGear) and Delta(pClass, link, info, PartnerEquipped) or nil
  local upMe, upP = dMe and dMe >= 4, dP and dP >= 4
  if upMe and upP then
    local who = dMe >= dP and "Ty" or pName
    lines[#lines + 1] = string.format("|cff00ff00Upgrade dla obojga (Ty +%d, %s +%d). Roluje: %s|r", dMe, pName, dP, who)
  elseif upMe then
    lines[#lines + 1] = string.format("|cff00ff00Upgrade dla Ciebie (+%d)|r", dMe)
  elseif upP then
    lines[#lines + 1] = string.format("|cff00ff00Upgrade dla: %s (+%d). Oddaj albo przepusc roll|r", pName, dP)
  end

  -- 2) materialy do profesji
  local mat = id and MatFor(id)
  if mat then lines[#lines + 1] = "|cff66ccffPotrzebne: " .. mat .. "|r" end

  -- 3) co zrobic: vendor / AH / disenchant
  if not upMe and not upP and not mat then
    local vendor = info.sell or 0
    local ah = AHPrice(link)
    local deVal, deMats = DEValue(info)
    local enchanter = PartnerHas("ench") and pName or (L.myProfs.ench and "Ty") or nil
    local best, label = vendor, "Sprzedaj u vendora"
    if info.quality == 0 then
      label = "Sprzedaj u vendora (szary)"
    else
      if ah and ah > best * 1.3 and info.bind ~= 1 then best, label = ah, "Wystaw na AH" end
      if enchanter and deMats then
        if deVal and deVal > best then best, label = deVal, "Disenchant: daj " .. enchanter
        elseif not deVal and not ah and info.quality >= 2 then label = "Disenchant: daj " .. enchanter .. " (brak cen AH)" best = nil end
      end
    end
    local price = best and best > 0 and (" (" .. Money(best) .. ")") or ""
    lines[#lines + 1] = "|cffffd100" .. label .. price .. "|r"
  end
  return lines
end

---------------------------------------------------------------------------
-- Dropy z mobow: uczymy sie z lootu (npcID -> przedmioty)
---------------------------------------------------------------------------
local function NpcID(guid)
  if not guid or IsSecret(guid) then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

local seenCorpse = {}
function L.OnLootOpened()
  local db = ns.DB()
  if not db or not GetNumLootItems then return end
  db.drops = db.drops or {}
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local itemID = ItemID(link)
    local src = { GetLootSourceInfo and GetLootSourceInfo(slot) }
    for i = 1, #src, 2 do
      local guid, qty = src[i], src[i + 1]
      local npc = NpcID(guid)
      if npc then
        local d = db.drops[npc] or { kills = 0, items = {} }
        db.drops[npc] = d
        if not seenCorpse[guid] then seenCorpse[guid] = true d.kills = d.kills + 1 end
        if itemID then d.items[itemID] = (d.items[itemID] or 0) + (tonumber(qty) or 1) end
      end
    end
  end
end

-- linie do tooltipa moba
function L.MobLines(unit)
  if not unit or not ns.Flag(UnitExists, unit) or ns.Flag(UnitIsPlayer, unit) then return nil end
  local okG, guid = pcall(UnitGUID, unit)
  if not okG then return nil end
  local npc = NpcID(guid)
  local lines = {}
  local lvl = UnitLevel(unit)
  local okT, ctype = pcall(UnitCreatureType, unit)
  local tailor = PartnerHas("tail") and ns.PartnerName() or (L.myProfs.tail and "Ty") or nil
  if tailor and okT and ctype and not IsSecret(ctype) and HUMANOID[ctype] and lvl and not IsSecret(lvl) and lvl > 0 then
    local names = {}
    for _, c in pairs(CLOTH) do if lvl >= c[2] and lvl <= c[3] and c[1] ~= "Felcloth" then names[#names + 1] = c[1] end end
    table.sort(names)
    if #names > 0 then lines[#lines + 1] = "|cff66ccffMoze dropic: " .. table.concat(names, ", ") .. " (dla: " .. tailor .. ")|r" end
  end
  local db = ns.DB()
  local d = npc and db and db.drops and db.drops[npc]
  if d and d.kills > 0 then
    local list = {}
    for itemID, cnt in pairs(d.items) do
      local need = MatFor(itemID)
      list[#list + 1] = { id = itemID, cnt = cnt, need = need }
    end
    table.sort(list, function(a, b) if (a.need ~= nil) ~= (b.need ~= nil) then return a.need ~= nil end return a.cnt > b.cnt end)
    local shown = {}
    for i = 1, math.min(4, #list) do
      local it = list[i]
      local info = ItemInfo("item:" .. it.id)
      local nm = info and info.name or ("#" .. it.id)
      shown[#shown + 1] = (it.need and "|cff66ccff" or "") .. nm .. string.format(" %d%%", math.floor(it.cnt / d.kills * 100 + 0.5)) .. (it.need and "|r" or "")
    end
    if #shown > 0 then lines[#lines + 1] = "Widziane dropy (" .. d.kills .. " zabitych): " .. table.concat(shown, ", ") end
  end
  return #lines > 0 and lines or nil
end

---------------------------------------------------------------------------
-- Tooltipy
---------------------------------------------------------------------------
local function AddLines(tt, lines)
  if not lines or #lines == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("|cffff7d0aDuet|r")
  for _, l in ipairs(lines) do tt:AddLine(l, 1, 1, 1, true) end
  tt:Show()
end

local function OnItemTooltip(tt, data)
  local db = ns.DB()
  if not db or db.lootTips == false then return end
  local link
  if tt.GetItem then local ok, _, l = pcall(tt.GetItem, tt) if ok then link = l end end
  if not link and data and data.id then link = "item:" .. data.id end
  if not link or IsSecret(link) then return end
  local ok, lines = pcall(L.Verdict, link)
  if ok then AddLines(tt, lines) end
end

local function OnUnitTooltip(tt)
  local db = ns.DB()
  if not db or db.lootTips == false then return end
  local unit
  if tt.GetUnit then local ok, _, u = pcall(tt.GetUnit, tt) if ok then unit = u end end
  if not unit or IsSecret(unit) then return end
  local ok, lines = pcall(L.MobLines, unit)
  if ok then AddLines(tt, lines) end
end

local function HookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnItemTooltip)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", OnItemTooltip)
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", OnUnitTooltip)
  end
end

---------------------------------------------------------------------------
-- Torby: co dac partnerowi
---------------------------------------------------------------------------
function L.BagReport()
  local C = C_Container or {}
  local numSlots = C.GetContainerNumSlots or GetContainerNumSlots
  local itemLink = C.GetContainerItemLink or GetContainerItemLink
  if not numSlots or not itemLink then Print("Nie moge odczytac toreb.") return end
  local mats, de, up = {}, {}, {}
  local pName = ns.PartnerName()
  for bag = 0, 4 do
    for slot = 1, (numSlots(bag) or 0) do
      local link = itemLink(bag, slot)
      if link then
        local id = ItemID(link)
        local lines = L.Verdict(link) or {}
        local text = table.concat(lines, " ")
        if id and MatFor(id) and MatFor(id):find(pName, 1, true) then mats[#mats + 1] = link
        elseif text:find("Disenchant: daj " .. pName, 1, true) then de[#de + 1] = link
        elseif text:find("Upgrade dla: " .. pName, 1, true) then up[#up + 1] = link end
      end
    end
  end
  Print("|cff66ccffMaterialy dla " .. pName .. "|r (" .. #mats .. "): " .. (#mats > 0 and table.concat(mats, " ") or "-"))
  Print("|cffffd100Do disenchantu|r (" .. #de .. "): " .. (#de > 0 and table.concat(de, " ") or "-"))
  Print("|cff00ff00Upgrade dla " .. pName .. "|r (" .. #up .. "): " .. (#up > 0 and table.concat(up, " ") or "-"))
end

---------------------------------------------------------------------------
-- Zdarzenia i komendy
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local gearPending
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "LOOT_OPENED" then
    pcall(L.OnLootOpened)
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    if not gearPending then gearPending = true C_Timer.After(5, function() gearPending = false L.SendGear() end) end
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
    C_Timer.After(4, function() L.SendProfs() L.SendGear() end)
  elseif event == "SKILL_LINES_CHANGED" then
    L.DetectProfs()
  end
end))
for _, e in ipairs({ "LOOT_OPENED", "PLAYER_EQUIPMENT_CHANGED", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED" }) do
  pcall(ev.RegisterEvent, ev, e)
end

table.insert(ns.onLoad, function()
  local db = ns.DB()
  db.wanted = db.wanted or {}
  if db.partnerProfs == nil then db.partnerProfs = {} end
  L.DetectProfs()
  HookTooltips()
end)

ns.slash.dlajulci = function() L.BagReport() end
ns.slash.dlapartnera = ns.slash.dlajulci
ns.slash.material = function(rest)
  local db = ns.DB()
  local id = ItemID(rest) or tonumber(rest:match("(%d+)") or "")
  if not id then
    local names = {}
    for wid in pairs(db.wanted) do local info = ItemInfo("item:" .. wid) names[#names + 1] = info and info.name or ("#" .. wid) end
    Print("Lista materialow: " .. (#names > 0 and table.concat(names, ", ") or "pusta") .. ". Dodaj: /duet material [link przedmiotu]")
    return
  end
  if db.wanted[id] then db.wanted[id] = nil Print("Usunieto z listy materialow.")
  else db.wanted[id] = true Print("Dodano do listy materialow.") end
end
ns.slash.profesje = function(rest)
  local db = ns.DB()
  local t = {}
  for key in rest:lower():gmatch("[a-z]+") do
    local map = { enchanting = "ench", ench = "ench", tailoring = "tail", tail = "tail", herbalism = "herb", herb = "herb",
                  mining = "mine", mine = "mine", skinning = "skin", skin = "skin" }
    if map[key] then t[map[key]] = true end
  end
  if next(t) then db.partnerProfs = t L.partnerProfs = t end
  local mine, theirs = {}, {}
  for k in pairs(L.DetectProfs()) do mine[#mine + 1] = PROF_LABEL[k] end
  for k in pairs(next(L.partnerProfs) and L.partnerProfs or db.partnerProfs) do theirs[#theirs + 1] = PROF_LABEL[k] end
  Print("Twoje profesje: " .. (#mine > 0 and table.concat(mine, ", ") or "-"))
  Print(ns.PartnerName() .. ": " .. (#theirs > 0 and table.concat(theirs, ", ") or "nieznane (wykryje sie, gdy oboje macie addon w party)"))
end
ns.slash.loot = function(rest)
  local db = ns.DB()
  if rest == "on" then db.lootTips = true elseif rest == "off" then db.lootTips = false else db.lootTips = db.lootTips == false end
  Print("Podpowiedzi w tooltipach (loot, materialy, dropy): " .. (db.lootTips ~= false and "wlaczone" or "wylaczone"))
end
table.insert(ns.help, "/duet dlajulci - co z toreb dac partnerowi (materialy, disenchant, upgrade)")
table.insert(ns.help, "/duet material [link], /duet profesje [enchanting tailoring], /duet loot [on/off]")
