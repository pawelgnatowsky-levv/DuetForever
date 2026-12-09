-- Duet Forever: talent spec detection (own + partner), per-spec defaults, loot weights, healer alert.
-- Own spec comes from the talent points (majority tree); the partner's spec arrives as "SP^<spec>".
-- Older peers ignore the unknown message type. Spec-specific toggles are applied only when the spec CHANGES.
local _, ns = ...
if not ns or not ns.handlers then return end

local S = { mine = nil, callbacks = {}, summary = nil }
ns.Spec = S
local myClass = ns.myClass
local Print = ns.Print

-- talent tree order in the classic trees (locale independent)
local TREES = {
  WARRIOR = { "arms", "fury", "protection" }, PALADIN = { "holy", "protection", "retribution" },
  HUNTER = { "beastmastery", "marksmanship", "survival" }, ROGUE = { "assassination", "combat", "subtlety" },
  PRIEST = { "discipline", "holy", "shadow" }, SHAMAN = { "elemental", "enhancement", "restoration" },
  MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "affliction", "demonology", "destruction" },
  DRUID = { "balance", "feral", "restoration" },
}
local VALID = {}
for _, t in pairs(TREES) do for _, k in ipairs(t) do VALID[k] = true end end
local LABEL = { beastmastery = "Beast Mastery" }
function S.Title(key)
  if not key then return nil end
  return LABEL[key] or (key:sub(1, 1):upper() .. key:sub(2))
end
local function DB() return ns.DB() end
local function CDB() return ns.CDB() end

---------------------------------------------------------------------------
-- Detection
---------------------------------------------------------------------------
-- points spent in tree i; classic order: name, icon, points, ...; modern: id, name, desc, icon, points, ...
local function TreePoints(i)
  if not GetTalentTabInfo then return nil end
  local ok, a1, a2, a3, a4, a5 = pcall(GetTalentTabInfo, i)
  if not ok then return nil end
  local pts
  if type(a1) == "number" and type(a2) == "string" then pts = a5 else pts = a3 end
  if type(pts) ~= "number" or ns.IsSecret(pts) then return nil end
  return pts
end

local function FromTalents()
  local trees = TREES[myClass]
  local n = 3
  if GetNumTalentTabs then
    local ok, v = pcall(GetNumTalentTabs)
    if ok and type(v) == "number" and v > 0 then n = v end
  end
  local best, bestPts, total = nil, 0, 0
  for i = 1, math.min(n, 3) do
    local pts = TreePoints(i)
    if pts then
      total = total + pts
      if pts > bestPts then best, bestPts = i, pts end
    end
  end
  if not best then return nil end
  if trees then return trees[best] end
  return nil
end

local function FromSpecialization()
  local getIdx = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
  local getInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
  if not getIdx or not getInfo then return nil end
  local ok, idx = pcall(getIdx)
  if not ok or type(idx) ~= "number" or idx < 1 then return nil end
  local ok2, _, name = pcall(getInfo, idx)
  if not ok2 or type(name) ~= "string" then return nil end
  name = name:lower():gsub("%s+.*$", "")
  local trees = TREES[myClass]
  if trees then for _, k in ipairs(trees) do if k == name then return k end end end
  return nil
end

function S.Detect()
  return FromTalents() or FromSpecialization()
end

---------------------------------------------------------------------------
-- Callbacks
---------------------------------------------------------------------------
function S.OnChange(fn) S.callbacks[#S.callbacks + 1] = fn end
local function Fire(who, new, old)
  for _, fn in ipairs(S.callbacks) do pcall(fn, who, new, old) end
end

---------------------------------------------------------------------------
-- Per-spec behaviour
---------------------------------------------------------------------------
local W = {
  protection = { ITEM_MOD_STAMINA_SHORT = 1, RESISTANCE0_NAME = 0.05, ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 8,
                 ITEM_MOD_BLOCK_RATING_SHORT = 6, ITEM_MOD_BLOCK_VALUE_SHORT = 1, ITEM_MOD_STRENGTH_SHORT = 0.7,
                 ITEM_MOD_AGILITY_SHORT = 0.2, ITEM_MOD_DODGE_RATING_SHORT = 5, ITEM_MOD_PARRY_RATING_SHORT = 5,
                 ITEM_MOD_HIT_RATING_SHORT = 2, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 0.5, ITEM_MOD_SPIRIT_SHORT = 0.02 },
  holy = { ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPIRIT_SHORT = 0.8, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 1,
           ITEM_MOD_SPELL_POWER_SHORT = 1, ITEM_MOD_MANA_REGENERATION_SHORT = 2, ITEM_MOD_STAMINA_SHORT = 0.3,
           ITEM_MOD_CRIT_SPELL_RATING_SHORT = 4, RESISTANCE0_NAME = 0.01 },
  balance = { ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 1, ITEM_MOD_SPELL_POWER_SHORT = 1,
              ITEM_MOD_SPIRIT_SHORT = 0.6, ITEM_MOD_STAMINA_SHORT = 0.3, ITEM_MOD_CRIT_SPELL_RATING_SHORT = 6,
              ITEM_MOD_HIT_SPELL_RATING_SHORT = 6, RESISTANCE0_NAME = 0.01 },
  restoration = { ITEM_MOD_INTELLECT_SHORT = 1, ITEM_MOD_SPIRIT_SHORT = 0.9, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 1,
                  ITEM_MOD_SPELL_POWER_SHORT = 1, ITEM_MOD_MANA_REGENERATION_SHORT = 2, ITEM_MOD_STAMINA_SHORT = 0.3,
                  ITEM_MOD_CRIT_SPELL_RATING_SHORT = 4, RESISTANCE0_NAME = 0.01 },
}
-- retribution and feral: Loot.lua defaults (Str/Crit/Hit, Agi/Str)
local WEIGHT_CLASSES = { protection = "PALADIN", holy = "PALADIN", balance = "DRUID", restoration = "DRUID" }
-- weights for a class: our own spec for our class, the partner's spec for the partner's class
function S.Weights(class)
  local key
  if class == myClass then key = S.mine
  elseif class == ns.P.class then key = S.partner end
  if key and WEIGHT_CLASSES[key] == class then return W[key] end
  return nil
end

-- blessing for the partner by their spec (used by BlessingFor when there is no manual choice)
function S.BlessFor(unit)
  local sp = S.partner
  if not sp or myClass ~= "PALADIN" then return nil end
  local pu = ns.PartnerUnit()
  if not pu or not UnitIsUnit(unit, pu) then return nil end
  if ns.P.class == "DRUID" then
    if sp == "feral" then return "might" end
    if sp == "balance" or sp == "restoration" then return "wisdom" end
  elseif ns.P.class == "PALADIN" and sp == "protection" then
    return ns.Knows(20217) and "kings" or "might"
  end
  return nil
end

local function Slash(cmd) if SlashCmdList and SlashCmdList.DUETFOREVER then SlashCmdList.DUETFOREVER(cmd) end end

-- applies the defaults of a spec; returns a short description
local function Apply(spec)
  local db, cdb = DB(), CDB()
  local what
  if myClass == "PALADIN" then
    if spec == "protection" then
      cdb.tankMode = true db.tankAlert = true
      what = "enabled RF reminder, tank alerts"
    else
      cdb.tankMode = false
      what = "RF reminder off"
    end
  elseif myClass == "DRUID" then
    if spec == "feral" then
      Slash("catmana on") what = "cat mana bar on"
    elseif spec == "balance" then
      Slash("catmana off") what = "cat mana bar off, Moonkin reminder on"
    else
      Slash("catmana off") db.healAlert = true what = "cat mana bar off, heal alert on"
    end
  end
  return what
end

local function Announce(spec, what)
  S.summary = "Spec: " .. S.Title(spec) .. (what and (" - " .. what) or "")
  Print(S.summary)
end

function S.Set(spec)
  local old = S.mine
  if spec == old then return end
  S.mine = spec
  local cdb = CDB()
  if spec and cdb and cdb.lastSpec ~= spec then
    cdb.lastSpec = spec
    Announce(spec, Apply(spec))
  end
  S.SendMine()
  Fire("mine", spec, old)
  if ns.MarkDirty then ns.MarkDirty() end
end

function S.Refresh()
  if not CDB() then return end
  S.Set(S.Detect())
end

function S.SendMine()
  if S.mine and ns.Enqueue then ns.Enqueue("SP^" .. S.mine) end
end

---------------------------------------------------------------------------
-- Partner spec (SP message)
---------------------------------------------------------------------------
-- partner data lives in ns.P (wiped when the partner changes); S.partner reads it
ns.handlers.SP = function(a, name)
  local sp = a[2]
  if type(sp) ~= "string" or not VALID[sp] then return end
  local pc = ns.P.class
  if pc and TREES[pc] then
    local ok = false
    for _, k in ipairs(TREES[pc]) do if k == sp then ok = true end end
    if not ok then return end
  end
  local old = ns.P.spec
  ns.P.spec = sp
  if old ~= sp then
    if old then Print((name or "Partner") .. " switched to " .. S.Title(sp)) end
    Fire("partner", sp, old)
  end
end
setmetatable(S, { __index = function(_, k) if k == "partner" then return ns.P.spec end end })

---------------------------------------------------------------------------
-- Detection events
---------------------------------------------------------------------------
local pendingDetect = false
local function Schedule(delay)
  if pendingDetect then return end
  pendingDetect = true
  C_Timer.After(delay or 1, function() pendingDetect = false S.Refresh() end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
                     "TRAITS_CONFIG_UPDATED", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED", "PLAYER_SPECIALIZATION_CHANGED" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", ns.Safe(function(_, event)
  Schedule(event == "PLAYER_LOGIN" and 3 or 1)
end))

---------------------------------------------------------------------------
-- Moonkin reminder (balance) and healer alerts (restoration)
---------------------------------------------------------------------------
local MOONKIN = 24858
local lastMoonkin
function S.MoonkinReminder()
  if S.mine ~= "balance" or myClass ~= "DRUID" or ns.InCombat() then return nil end
  if not ns.Knows(MOONKIN) then return nil end
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
  local nm = ns.SpellName(MOONKIN)
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not aura then break end
    if ns.IsSecret(aura.name) or ns.IsSecret(aura.spellId) then return nil end
    if aura.spellId == MOONKIN or (nm and aura.name == nm) then return nil end
  end
  return "Moonkin Form is not active"
end

local lastHeal, lastInnervate = -100, -100
function S.HealCheck()
  local db = DB()
  if S.mine ~= "restoration" or myClass ~= "DRUID" or not db then return end
  local now = GetTime()
  local u = ns.PartnerUnit()
  if db.healAlert ~= false and u and now - lastHeal >= 8 then
    local hp, mx = ns.Flag(UnitHealth, u), ns.Flag(UnitHealthMax, u)
    local dead = ns.Flag(UnitIsDeadOrGhost, u)
    if type(hp) == "number" and type(mx) == "number" and mx > 0 and not dead and hp / mx < 0.35 then
      lastHeal = now
      ns.BigText("|cff40ff40Heal " .. ns.PartnerName() .. "!|r")
      ns.Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
    end
  end
  if now - lastInnervate >= 60 then
    local mana, mm = ns.Flag(UnitPower, "player", 0), ns.Flag(UnitPowerMax, "player", 0)
    if type(mana) == "number" and type(mm) == "number" and mm > 0 and mana / mm < 0.2 then
      lastInnervate = now
      Print("Mana is low: ask your partner for help with /duet ping innervate")
    end
  end
end

local tick = CreateFrame("Frame")
local acc, slow = 0, 0
tick:SetScript("OnUpdate", ns.Safe(function(_, dt)
  acc, slow = acc + dt, slow + dt
  if acc >= 0.5 then acc = 0 S.HealCheck() end
  if slow >= 5 then
    slow = 0
    local msg = S.MoonkinReminder()
    if msg and msg ~= lastMoonkin then UIErrorsFrame:AddMessage(msg, 1, 0.82, 0) end
    lastMoonkin = msg
  end
end))

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
table.insert(ns.onLoad, function()
  if DB().healAlert == nil then DB().healAlert = true end
  Schedule(3)
end)

ns.slash.spec = function(rest)
  rest = (rest or ""):lower()
  local db = DB()
  local arg = rest:match("^heal%s*(%S*)")
  if arg then
    if arg == "on" then db.healAlert = true elseif arg == "off" then db.healAlert = false else db.healAlert = db.healAlert == false end
    Print("Healer alert (partner HP < 35%): " .. (db.healAlert ~= false and "on" or "off"))
    return
  end
  S.Refresh()
  Print("Your spec: " .. (S.mine and S.Title(S.mine) or "unknown (no talent points detected)"))
  local pn = ns.PartnerName()
  Print(pn .. ": " .. (S.partner and S.Title(S.partner) or "unknown (needs Duet Forever with this version)"))
  Print(S.summary or "No spec defaults applied yet.")
end
table.insert(ns.help, { cat = "class", text = "/duet spec - your and your partner's spec and what was adjusted, /duet spec heal [on/off]" })
