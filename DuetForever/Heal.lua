-- Duet Forever: Healium-style click-heal frames for a Restoration druid.
-- Secure group header (player + party, own party only in a raid), click casting on each frame, a row of spell buttons,
-- own HoT timers from cast events (work in combat without reading auras), dispel highlight, low HP flash.
-- Secure frames cannot be created, shown, hidden or re-attributed in combat: such changes are queued for PLAYER_REGEN_ENABLED.
local _, ns = ...
if not ns or not ns.handlers then return end

local H = { hots = {}, pending = false }
ns.Heal = H
local myClass, myName = ns.myClass, ns.myName
local Print = ns.Print
local IsSecret = ns.IsSecret

local FW, FH = 108, 30          -- unit frame size
local BTN, GAP = 17, 1          -- spell button size
local LOW = 0.35

-- spell ranks (highest known one is used; the cast goes by name so the client picks the best rank)
local SP = {
  rejuv     = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 },
  regrowth  = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 },
  ht        = { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 },
  cure      = { 2782 },     -- Remove Curse
  abolish   = { 2893 },
  curepoison = { 8946 },
  swift     = { 18562 },
  rebirth   = { 20484, 20739, 20742, 20747, 20748, 26994 },
  innervate = { 29166 },
}
local KIND_OF = {}                                -- spell id -> HoT kind
for _, id in ipairs(SP.rejuv) do KIND_OF[id] = "rejuv" end
for _, id in ipairs(SP.regrowth) do KIND_OF[id] = "regrowth" end
local HOT_DUR = { rejuv = 12, regrowth = 21 }
local HOT_COLOR = { rejuv = { 0.2, 0.9, 0.3 }, regrowth = { 0.1, 0.8, 0.8 } }
local HOT_ORDER = { "rejuv", "regrowth" }

local function DB() return ns.DB() end

-- highest known id of a spell group -> id, name (nil when no rank is known)
local function Resolve(key)
  local ids = SP[key]
  for i = #ids, 1, -1 do
    if ns.Knows(ids[i]) then return ids[i], ns.SpellName(ids[i]) end
  end
end
local function ResolveAny(a, b)
  local id, name = Resolve(a)
  if id then return id, name end
  if b then return Resolve(b) end
end

-- click bindings: modifier prefix, mouse button, spell key(s)
local BIND = {
  { "", 1, "rejuv" }, { "", 2, "ht" },
  { "shift-", 1, "regrowth" }, { "shift-", 2, "cure" },
  { "ctrl-", 1, "abolish", "curepoison" }, { "ctrl-", 2, "swift" },
  { "alt-", 1, "rebirth" }, { "alt-", 2, "innervate" },
}
-- spell row: key, has cooldown swirl (right click on Cure = Abolish Poison / Cure Poison)
local ROW = {
  { "rejuv" }, { "regrowth" }, { "ht" }, { "cure" },
  { "swift", true }, { "rebirth", true }, { "innervate", true },
}

local function Bindings()
  local t = {}
  for _, b in ipairs(BIND) do
    local _, name = ResolveAny(b[3], b[4])
    if name then t[#t + 1] = { b[1] .. "type" .. b[2], "spell" } t[#t + 1] = { b[1] .. "spell" .. b[2], name } end
  end
  return t
end

-- Lua snippet run by the secure header for every new child (also in combat)
local function Snippet()
  local lines = { "self:SetWidth(" .. FW .. ")", "self:SetHeight(" .. FH .. ")" }
  local has1 = false
  for _, a in ipairs(Bindings()) do
    lines[#lines + 1] = ("self:SetAttribute(%q, %q)"):format(a[1], a[2])
    if a[1] == "type1" then has1 = true end
  end
  if not has1 then lines[#lines + 1] = 'self:SetAttribute("type1", "target")' end
  return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
function H.Mode()
  local m = DB() and DB().healFrames
  if m == true then return "on" elseif m == false then return "off" end
  if m == "on" or m == "off" then return m end
  return "auto"
end
function H.Wanted()
  local m = H.Mode()
  if m == "on" then return true end
  if m == "off" then return false end
  return myClass == "DRUID" and ns.Spec ~= nil and ns.Spec.mine == "restoration"
end
local function Scale() local s = DB() and tonumber(DB().healScale) or 1 return math.max(0.6, math.min(1.6, s)) end

local header, handle
local children = {}   -- skinned unit buttons

local function Locked() return DB() and DB().healLock and true or false end

local function NameKey(name)
  if name == nil or IsSecret(name) then return nil end
  name = tostring(name):match("^[^%-]+")
  return name
end

---------------------------------------------------------------------------
-- Bindings on existing buttons (out of combat)
---------------------------------------------------------------------------
local ATTR_KEYS = {}
for _, b in ipairs(BIND) do ATTR_KEYS[#ATTR_KEYS + 1] = b[1] .. "type" .. b[2] ATTR_KEYS[#ATTR_KEYS + 1] = b[1] .. "spell" .. b[2] end

local function SetCooldownOf(btn)
  if not btn.cd or not btn.spellId then return end
  local info = C_Spell and C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(btn.spellId)
  if type(info) ~= "table" then return end
  local s, d = info.startTime, info.duration
  if IsSecret(s) or IsSecret(d) or type(s) ~= "number" or type(d) ~= "number" then return end
  pcall(btn.cd.SetCooldown, btn.cd, s, d)
end

local function ApplyButtonBindings(c)
  for _, k in ipairs(ATTR_KEYS) do c:SetAttribute(k, nil) end
  c:SetAttribute("type1", nil)
  for _, a in ipairs(Bindings()) do c:SetAttribute(a[1], a[2]) end
  if not c:GetAttribute("type1") then c:SetAttribute("type1", "target") end
  for _, b in ipairs(c.spellBtns or {}) do
    local id, name = Resolve(b.key)
    local id2, name2
    if b.key == "cure" then id2, name2 = ResolveAny("abolish", "curepoison") end
    b.spellId = id
    if id then
      b:SetAttribute("type1", "spell") b:SetAttribute("spell1", name)
      if name2 then b:SetAttribute("type2", "spell") b:SetAttribute("spell2", name2) else b:SetAttribute("type2", nil) end
      local tex = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id))
      if tex then b.icon:SetTexture(tex) end
      b:Show()
    else
      b:SetAttribute("type1", nil) b:SetAttribute("type2", nil)
      b:Hide()
    end
    SetCooldownOf(b)
  end
end

local function CreateSpellRow(c)
  if c.spellBtns or InCombatLockdown() then return end
  c.spellBtns = {}
  local prev
  for i, r in ipairs(ROW) do
    local b = CreateFrame("Button", nil, c, "SecureActionButtonTemplate")
    b:SetSize(BTN, BTN)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", GAP, 0) else b:SetPoint("LEFT", c, "RIGHT", 3, 0) end
    b:RegisterForClicks("AnyUp", "AnyDown") -- with useOnKeyDown=false it fires once, on release, whatever ActionButtonUseKeyDown is
    b:SetAttribute("useOnKeyDown", false)
    b:SetAttribute("useparent-unit", true)
    b.key = r[1]
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(134400)
    if r[2] then
      b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
      b.cd:SetAllPoints()
    end
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      if self.spellId and GameTooltip.SetSpellByID then pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellId) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c.spellBtns[#c.spellBtns + 1] = b
    prev = b
  end
  ApplyButtonBindings(c)
end

---------------------------------------------------------------------------
-- Unit button look
---------------------------------------------------------------------------
local function Edge(parent, off, w)
  local e = {}
  for i = 1, 4 do e[i] = parent:CreateTexture(nil, "OVERLAY") end
  e[1]:SetPoint("TOPLEFT", parent, "TOPLEFT", -off, off) e[1]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", off, off) e[1]:SetHeight(w)
  e[2]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -off, -off) e[2]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", off, -off) e[2]:SetHeight(w)
  e[3]:SetPoint("TOPLEFT", parent, "TOPLEFT", -off, off) e[3]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -off, -off) e[3]:SetWidth(w)
  e[4]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", off, off) e[4]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", off, -off) e[4]:SetWidth(w)
  local E = { tex = e, shown = false }
  function E.Set(r, g, b)
    local on = r ~= nil
    E.shown = on
    for i = 1, 4 do
      if on then e[i]:SetColorTexture(r, g, b, 1) end
      e[i]:SetShown(on)
    end
  end
  E.Set(nil)
  return E
end

local BAR_TEX = "Interface\\TargetingFrame\\UI-StatusBar"
local function Skin(c)
  if c.dfSkinned then return end
  c.dfSkinned = true
  children[#children + 1] = c
  -- protected call: only out of combat (children created in combat get it in H.Evaluate after combat)
  if not InCombatLockdown() then c:RegisterForClicks("AnyUp", "AnyDown") c:SetAttribute("useOnKeyDown", false) end
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  c.bg:SetColorTexture(0, 0, 0, 0.55)
  c.hp = CreateFrame("StatusBar", nil, c)
  c.hp:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
  c.hp:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 5)
  c.hp:SetStatusBarTexture(BAR_TEX)
  c.hp:SetStatusBarColor(0.25, 0.75, 0.3)
  c.hp:SetMinMaxValues(0, 1)
  c.hp:SetValue(1)
  c.mana = CreateFrame("StatusBar", nil, c)
  c.mana:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 1, 1)
  c.mana:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
  c.mana:SetHeight(3)
  c.mana:SetStatusBarTexture(BAR_TEX)
  c.mana:SetStatusBarColor(0.2, 0.4, 1)
  c.mana:SetMinMaxValues(0, 1)
  c.mana:SetValue(1)
  c.mana:Hide()
  c.flash = c.hp:CreateTexture(nil, "OVERLAY")
  c.flash:SetAllPoints()
  c.flash:SetColorTexture(1, 0, 0, 0)
  c.name = c.hp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.name:SetPoint("TOPLEFT", c.hp, "TOPLEFT", 2, -2)
  c.name:SetWidth(66)
  c.name:SetJustifyH("LEFT")
  c.hpText = c.hp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  c.hpText:SetPoint("TOPRIGHT", c.hp, "TOPRIGHT", -2, -2)
  c.aggro = Edge(c, 1, 2)
  c.dispel = Edge(c.hp, 0, 2)
  c.pips = {}
  for i, k in ipairs(HOT_ORDER) do
    local p = {}
    p.bg = c.hp:CreateTexture(nil, "ARTWORK")
    p.bg:SetSize(22, 9)
    p.bg:SetPoint("BOTTOMLEFT", c.hp, "BOTTOMLEFT", 2 + (i - 1) * 24, 1)
    p.txt = c.hp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.txt:SetPoint("CENTER", p.bg, "CENTER", 0, 0)
    p.bg:Hide() p.txt:SetText("")
    c.pips[k] = p
  end
  local hook = c.HookScript or c.SetScript
  hook(c, "OnEnter", function(self)
    local unit = self:GetAttribute("unit")
    if unit and GameTooltip and GameTooltip.SetUnit then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      pcall(GameTooltip.SetUnit, GameTooltip, unit)
      GameTooltip:Show()
    end
  end)
  hook(c, "OnLeave", function() GameTooltip:Hide() end)
  CreateSpellRow(c)
end

local function Short(n)
  if n >= 1000 then return ("-%.1fk"):format(n / 1000) end
  return "-" .. math.floor(n)
end

local HEALER = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }

local function UpdateButton(c, now)
  local unit = c:GetAttribute("unit")
  if not unit or not UnitExists(unit) then return end
  c.unit = unit
  local name = UnitName(unit)
  local key = NameKey(name)
  if name ~= nil and not IsSecret(name) then c.name:SetText(name) end
  local _, class = UnitClass(unit)
  if not IsSecret(class) and class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
    local col = RAID_CLASS_COLORS[class]
    c.name:SetTextColor(col.r or 1, col.g or 1, col.b or 1)
  end
  -- health: raw values straight into the bar (accepts secrets); text only from plain numbers
  local hp, mx = UnitHealth(unit), UnitHealthMax(unit)
  pcall(c.hp.SetMinMaxValues, c.hp, 0, mx)
  pcall(c.hp.SetValue, c.hp, hp)
  local dead = ns.Flag(UnitIsDeadOrGhost, unit)
  local online = ns.Flag(UnitIsConnected, unit)
  local text, low = "", false
  if online == false then text = "Offline"
  elseif dead then text = "Dead"
  elseif not IsSecret(hp) and not IsSecret(mx) and type(hp) == "number" and type(mx) == "number" and mx > 0 then
    if hp < mx then text = Short(mx - hp) end
    low = hp / mx < LOW
  end
  c.hpText:SetText(text)
  -- range / state dimming
  local alpha = 1
  if online == false or dead then alpha = 0.45
  elseif unit ~= "player" then
    local inr = ns.Flag(UnitInRange, unit)
    if inr == false then alpha = 0.55 end
  end
  c:SetAlpha(alpha)
  -- mana for healer classes
  if class and not IsSecret(class) and HEALER[class] then
    local pt = ns.Flag(UnitPowerType, unit)
    if pt == nil or pt == 0 then
      pcall(c.mana.SetMinMaxValues, c.mana, 0, UnitPowerMax(unit, 0))
      pcall(c.mana.SetValue, c.mana, UnitPower(unit, 0))
      c.mana:Show()
    else c.mana:Hide() end
  else c.mana:Hide() end
  -- aggro border
  local th = ns.Flag(UnitThreatSituation, unit)
  if type(th) == "number" and th >= 2 then c.aggro.Set(1, 0.1, 0.1) else c.aggro.Set(nil) end
  c.low = low
  if not low then c.flash:SetColorTexture(1, 0, 0, 0) end
  -- HoT pips
  local h = key and H.hots[key]
  for _, k in ipairs(HOT_ORDER) do
    local p = c.pips[k]
    local left = h and h[k] and (h[k] - now) or 0
    if left > 0 then
      local col = HOT_COLOR[k]
      if left < 3 then p.bg:SetColorTexture(0.9, 0.5, 0.1, 0.9) else p.bg:SetColorTexture(col[1], col[2], col[3], 0.85) end
      p.bg:Show()
      p.txt:SetText(tostring(math.ceil(left)))
    else
      p.bg:Hide() p.txt:SetText("")
    end
  end
  -- dispellable debuff highlight (set by the aura scan)
  local dt = key and H.dispelOf and H.dispelOf[key]
  if dt == "Curse" then c.dispel.Set(0.7, 0.2, 0.9) elseif dt == "Poison" then c.dispel.Set(0.2, 0.9, 0.2) else c.dispel.Set(nil) end
end

---------------------------------------------------------------------------
-- Aura scan (HoT refresh + dispellable debuffs); every field is checked for secrets
---------------------------------------------------------------------------
H.dispelOf = {}
local hotNames
local function HotNames()
  hotNames = {}
  for _, k in ipairs(HOT_ORDER) do
    local _, n = Resolve(k)
    if n then hotNames[n] = k end
  end
end

local function Plain(v) return v ~= nil and not IsSecret(v) end

local function ScanUnit(unit, key, now)
  local api = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  if not api then return end
  local seen, complete = {}, true
  for i = 1, 40 do
    local ok, a = pcall(api, unit, i, "HELPFUL")
    if not ok then complete = false break end
    if not a then break end
    if Plain(a.name) and hotNames[a.name] then
      local mine = Plain(a.sourceUnit) and a.sourceUnit == "player"
      if not Plain(a.sourceUnit) then complete = false end
      if mine and Plain(a.expirationTime) and type(a.expirationTime) == "number" and a.expirationTime > 0 then
        local k = hotNames[a.name]
        H.hots[key] = H.hots[key] or {}
        H.hots[key][k] = a.expirationTime
        seen[k] = true
      end
    elseif not Plain(a.name) then complete = false end
  end
  -- all auras readable and the HoT is gone (dispelled, faded early, Swiftmend) -> drop the timer
  if complete and H.hots[key] then
    for _, k in ipairs(HOT_ORDER) do
      local t = H.hots[key][k]
      if t and not seen[k] and (H.hots[key][k .. "At"] or 0) < now - 2 then H.hots[key][k] = nil end
    end
  end
  local canCurse = Resolve("cure") ~= nil
  local canPoison = Resolve("abolish") ~= nil or Resolve("curepoison") ~= nil
  local found
  for i = 1, 40 do
    local ok, a = pcall(api, unit, i, "HARMFUL")
    if not ok or not a then break end
    local dn = a.dispelName
    if Plain(dn) then
      if dn == "Curse" and canCurse then found = "Curse" break end
      if dn == "Poison" and canPoison then found = found or "Poison" end
    end
  end
  H.dispelOf[key] = found
end

function H.Scan(now)
  if not hotNames then HotNames() end
  for _, c in ipairs(children) do
    local unit = c:GetAttribute("unit")
    if unit and UnitExists(unit) then
      local key = NameKey(UnitName(unit))
      if key then ScanUnit(unit, key, now) end
    end
  end
end

---------------------------------------------------------------------------
-- HoT timers from our own casts
---------------------------------------------------------------------------
local sentTarget, lastSent = {}, {}
function H.OnSent(unit, target, guid, spellId)
  if unit ~= "player" or IsSecret(spellId) or not KIND_OF[spellId] then return end
  local t = NameKey(target)
  if t == "" then t = nil end
  if guid and not IsSecret(guid) then sentTarget[guid] = t end
  lastSent[spellId] = t
end
local function TargetKeyFallback()
  if UnitExists("target") and ns.Flag(UnitIsFriend, "player", "target") then return NameKey(UnitName("target")) end
  return NameKey(UnitName("player"))
end
function H.OnSucceeded(unit, guid, spellId)
  if unit ~= "player" or IsSecret(spellId) or not KIND_OF[spellId] then return end
  local kind = KIND_OF[spellId]
  local key
  if guid and not IsSecret(guid) then key = sentTarget[guid] sentTarget[guid] = nil end
  key = key or lastSent[spellId] or TargetKeyFallback()
  if not key then return end
  local now = GetTime()
  H.hots[key] = H.hots[key] or {}
  H.hots[key][kind] = now + HOT_DUR[kind]
  H.hots[key][kind .. "At"] = now
  H.dirty = true
end

---------------------------------------------------------------------------
-- Header / handle
---------------------------------------------------------------------------
local function RosterList()
  -- partner first after the player; INDEX order already does that for party1, so only use a name list otherwise
  local pu = ns.PartnerUnit and ns.PartnerUnit()
  if not pu or pu == "party1" or pu == "player" then return nil end
  local pn = NameKey(UnitName(pu))
  if not pn then return nil end
  local list = { myName, pn }
  for i = 1, 4 do
    local u = "party" .. i
    if UnitExists(u) then
      local n = NameKey(UnitName(u))
      if not n then return nil end
      if n ~= pn and n ~= myName then list[#list + 1] = n end
    end
  end
  return table.concat(list, ",")
end

local function ApplyRoster()
  if not header or InCombatLockdown() then return end
  local list = RosterList()
  if list then
    header:SetAttribute("nameList", list)
    header:SetAttribute("sortMethod", "NAMELIST")
  else
    header:SetAttribute("sortMethod", "INDEX")
    header:SetAttribute("nameList", nil)
  end
end

local function PlaceHandle()
  if not handle then return end
  local p = DB() and DB().healPos
  handle:ClearAllPoints()
  if p then handle:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else handle:SetPoint("LEFT", UIParent, "LEFT", 20, 120) end
end

local function CreateAll()
  if header then return true end
  if InCombatLockdown() then return false end
  handle = CreateFrame("Frame", "DuetHealHandle", UIParent)
  handle:SetSize(FW, 12)
  handle:SetClampedToScreen(true)
  handle:SetMovable(true)
  handle:EnableMouse(true)
  handle:RegisterForDrag("LeftButton")
  local t = handle:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints() t:SetColorTexture(0.1, 0.3, 0.1, 0.7)
  local fs = handle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("CENTER") fs:SetText("Duet Heal")
  handle:SetScript("OnDragStart", function(self)
    if IsShiftKeyDown() and not Locked() and not InCombatLockdown() then self:StartMoving() end
  end)
  handle:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if DB() then DB().healPos = { point, rel, x, y } end
  end)
  handle:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Duet Heal frames")
    GameTooltip:AddLine(Locked() and "Locked (/duet heal unlock)" or "Shift + drag to move", 1, 1, 1)
    GameTooltip:AddLine("Left Rejuv, right Healing Touch; shift Regrowth/Remove Curse;", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("ctrl Poison/Swiftmend; alt Rebirth/Innervate", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  handle:SetScript("OnLeave", function() GameTooltip:Hide() end)
  PlaceHandle()
  header = CreateFrame("Frame", "DuetHealHeader", UIParent, "SecureGroupHeaderTemplate")
  header:SetAttribute("template", "SecureUnitButtonTemplate")
  header:SetAttribute("templateType", "Button")
  header:SetAttribute("showPlayer", true)
  header:SetAttribute("showParty", true)
  header:SetAttribute("showSolo", true)
  header:SetAttribute("showRaid", false)
  header:SetAttribute("point", "TOP")
  header:SetAttribute("xOffset", 0)
  header:SetAttribute("yOffset", -3)
  header:SetAttribute("sortMethod", "INDEX")
  header:SetAttribute("initialConfigFunction", Snippet())
  header:SetPoint("TOPLEFT", handle, "BOTTOMLEFT", 0, -2)
  header:Hide() handle:Hide()
  return true
end

function H.Header() return header end
function H.Handle() return handle end

-- Everything that touches secure state; runs out of combat only
function H.Evaluate()
  if not DB() then return end
  if InCombatLockdown() then H.pending = true return end
  H.pending = false
  local want = H.Wanted()
  if want and not header and not CreateAll() then H.pending = true return end
  if not header then return end
  hotNames = nil
  header:SetAttribute("initialConfigFunction", Snippet())
  ApplyRoster()
  local s = Scale()
  header:SetScale(s) handle:SetScale(s)
  handle:SetShown(want and not Locked())
  header:SetShown(want)
  H.Discover()
  for _, c in ipairs(children) do
    c:RegisterForClicks("AnyUp", "AnyDown") c:SetAttribute("useOnKeyDown", false)
    if not c.spellBtns then CreateSpellRow(c) end
    ApplyButtonBindings(c)
  end
end

function H.Discover()
  if not header then return end
  for i = 1, 40 do
    local c = header:GetAttribute("child" .. i)
    if not c then break end
    if not c.dfSkinned then Skin(c) end
  end
end
function H.Children() return children end

---------------------------------------------------------------------------
-- Driver
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED",
                     "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_AURA", "SPELL_UPDATE_COOLDOWN" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", ns.Safe(function(_, event, a1, a2, a3, a4)
  if not DB() then return end
  if event == "UNIT_SPELLCAST_SENT" then H.OnSent(a1, a2, a3, a4)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then H.OnSucceeded(a1, a2, a3)
  elseif event == "UNIT_AURA" then H.dirtyAura = true
  elseif event == "SPELL_UPDATE_COOLDOWN" then H.dirtyCd = true
  elseif event == "PLAYER_REGEN_ENABLED" then
    if H.pending or header then H.Evaluate() end
  else H.Evaluate() end -- login, zoning, roster, spells: queues itself in combat
end))

local acc, scanAcc, cdAcc = 0, 0, 0
ev:SetScript("OnUpdate", ns.Safe(function(_, dt)
  if not header or not header:IsShown() then return end
  local now = GetTime()
  -- flash of low-HP frames, every frame
  for _, c in ipairs(children) do
    if c.low then c.flash:SetColorTexture(1, 0, 0, 0.1 + 0.25 * (0.5 + 0.5 * math.sin(now * 7))) end
  end
  acc, scanAcc, cdAcc = acc + dt, scanAcc + dt, cdAcc + dt
  if acc < 0.1 then return end
  acc = 0
  H.Discover()
  if scanAcc >= 1 then scanAcc = 0 H.dirtyAura = false H.Scan(now) end
  if cdAcc >= 0.5 then
    cdAcc = 0
    for _, c in ipairs(children) do for _, b in ipairs(c.spellBtns or {}) do SetCooldownOf(b) end end
  end
  for _, c in ipairs(children) do
    if c:IsShown() then UpdateButton(c, now) end
  end
end))

if ns.Spec and ns.Spec.OnChange then
  ns.Spec.OnChange(function(who) if who == "mine" then H.Evaluate() end end)
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function Status()
  Print(("Heal frames: mode %s, %s, scale %.1f, %s"):format(H.Mode(), H.Wanted() and "shown" or "hidden", Scale(),
    Locked() and "locked" or "movable (shift + drag the title bar)"))
end
ns.slash.heal = function(rest)
  local db = DB()
  local a, b = (rest or ""):lower():match("^(%S*)%s*(%S*)$")
  if a == "auto" or a == "on" or a == "off" then
    db.healFrames = a
    Print("Heal frames: " .. a .. (a == "auto" and " (shown for Restoration)" or ""))
    H.Evaluate()
    if H.pending then Print("It will change after combat.") end
  elseif a == "lock" or a == "unlock" then
    local v = a == "lock"
    if a == "lock" and b == "off" then v = false elseif a == "lock" and b == "on" then v = true end
    db.healLock = v
    Print("Heal frames: " .. (v and "locked" or "movable (shift + drag the title bar)"))
    H.Evaluate()
  elseif a == "scale" then
    local s = Scale()
    if b == "up" then s = s + 0.1 elseif b == "down" then s = s - 0.1 elseif tonumber(b) then s = tonumber(b) else Print("Usage: /duet heal scale <0.6-1.6|up|down>") return end
    db.healScale = math.max(0.6, math.min(1.6, math.floor(s * 10 + 0.5) / 10))
    H.Evaluate()
    Print(("Heal frame scale: %.1f"):format(db.healScale))
  elseif a == "reset" then
    if InCombatLockdown() then Print("Out of combat, please.") return end
    db.healPos = nil
    PlaceHandle()
    Print("Heal frames: position reset")
  else
    Status()
    Print("/duet heal auto|on|off, lock|unlock, scale <0.6-1.6|up|down>, reset")
  end
end
table.insert(ns.help, { cat = "healing", text = "/duet heal [auto/on/off] - click-heal frames (auto = Restoration), lock/unlock, scale, reset" })

table.insert(ns.onLoad, function()
  local db = DB()
  if db.healFrames == nil then db.healFrames = "auto" end
  H.Evaluate()
end)
