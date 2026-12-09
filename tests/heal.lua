-- lua5.1 heal.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
-- minimal SecureGroupHeaderTemplate: frames remember their template and can read attributes back
PRE = function(env, mk, c)
  local old = env.CreateFrame
  env.CreateFrame = function(t, n, parent, tmpl)
    local fr = old(t, n)
    fr.template = tmpl
    fr.dfSkinned, fr.spellBtns, fr.low, fr.spellId, fr.cd = false, false, false, false, false -- the mock answers unknown fields with functions
    fr.SetAlpha = function(self, a) self.alpha = a end
    fr.GetAttribute = function(self, k) return self.attrs[k] end
    return fr
  end
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
A.partner, B.partner = B, A
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function classic(c, p) c.env.GetTalentTabInfo = function(i) return "Tree" .. i, "icon", p[i], "bg", 0 end end
local env = B.env
env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
env.UnitThreatSituation = function() return 0 end
env.GetNumTalentTabs = function() return 3 end
env.SOUNDKIT = nil
local known = { [774] = true, [5185] = true, [8936] = true, [29166] = true }
env.IsPlayerSpell = function(id) return known[id] == true end
local combat = false
env.InCombatLockdown = function() return combat end
env.IsShiftKeyDown = function() return true end
local H = B.ns.Heal
check(H ~= nil, "Heal module loaded")
check(#B.ns.help > 0 and (function() for _, l in ipairs(B.ns.help) do if (type(l) == "table" and l.text or l):find("/duet heal", 1, true) then return true end end end)(), "help line present")
local DB = B.ns.DB()
check(DB.healFrames == "auto", "default mode auto")
tick(1, { A, B })
check(H.Header() == nil or H.Header().shown == false, "no spec yet: frames hidden")

-- restoration -> shown, header attributes
classic(B, { 0, 5, 46 }) B.ns.Spec.Refresh() tick(1, { A, B })
local hd = H.Header()
check(hd and hd.template == "SecureGroupHeaderTemplate", "secure group header created")
check(hd.shown == true, "restoration: frames shown")
check(hd.attrs.showPlayer and hd.attrs.showParty and hd.attrs.showSolo and hd.attrs.showRaid == false, "player/party/solo, no raid")
check(hd.attrs.template == "SecureUnitButtonTemplate", "child template")
local snip = hd.attrs.initialConfigFunction
check(snip:find("Spell774", 1, true) and snip:find("Spell5185", 1, true), "initial config snippet has known spells")
check(not snip:find("Spell2782", 1, true), "snippet skips unknown Remove Curse")

-- children like the secure header would make them
local n = 0
local function spawn(unit)
  n = n + 1
  local ch = env.CreateFrame("Button", nil, hd, "SecureUnitButtonTemplate")
  ch.attrs.unit = unit
  hd.attrs["child" .. n] = ch
  return ch
end
local me, partner = spawn("player"), spawn("party1")
tick(1, { A, B })
check(me.dfSkinned and partner.dfSkinned, "children skinned")
check(me.attrs.type1 == "spell" and me.attrs.spell1 == "Spell774", "left = Rejuvenation")
check(me.attrs.spell2 == "Spell5185", "right = Healing Touch")
check(me.attrs["shift-spell1"] == "Spell8936", "shift-left = Regrowth")
check(me.attrs["shift-type2"] == nil and me.attrs["shift-spell2"] == nil, "unknown Remove Curse skipped")
check(me.attrs["ctrl-type1"] == nil and me.attrs["ctrl-type2"] == nil, "unknown Abolish/Cure Poison/Swiftmend skipped")
check(me.attrs["alt-spell2"] == "Spell29166" and me.attrs["alt-type1"] == nil, "alt-right = Innervate, Rebirth skipped")
check(#me.spellBtns == 7 and me.spellBtns[1].attrs["useparent-unit"] == true, "spell row uses the parent unit")
check(me.spellBtns[1].attrs.spell1 == "Spell774" and me.spellBtns[4].shown == false and me.spellBtns[7].shown == true, "row hides unknown spells")
-- learn Remove Curse and Cure Poison -> SPELLS_CHANGED re-applies
known[2782] = true known[8946] = true
local ev for _, fr in ipairs(B.frames) do if fr.events and fr.events.UNIT_SPELLCAST_SENT then ev = fr end end
check(ev ~= nil, "heal event frame found")
ev.scripts.OnEvent(ev, "SPELLS_CHANGED")
check(me.attrs["shift-spell2"] == "Spell2782" and me.attrs["ctrl-spell1"] == "Spell8946", "SPELLS_CHANGED re-applies bindings (Cure Poison fallback)")
check(hd.attrs.initialConfigFunction:find("Spell2782", 1, true), "snippet updated")
-- spells changed in combat: nothing touched until combat ends
known[2893] = true combat = true
ev.scripts.OnEvent(ev, "SPELLS_CHANGED")
check(me.attrs["ctrl-spell1"] == "Spell8946", "combat: bindings unchanged")
combat = false ev.scripts.OnEvent(ev, "PLAYER_REGEN_ENABLED")
check(me.attrs["ctrl-spell1"] == "Spell2893", "after combat: Abolish Poison preferred")

-- HoT timer: cast Rejuvenation on the partner, tracked from cast events, also in combat
local auras = {}
env.C_UnitAuras.GetAuraDataByIndex = function(unit, i, filter) if filter == "HELPFUL" then return auras[i] end end
combat = true
ev.scripts.OnEvent(ev, "UNIT_SPELLCAST_SENT", "player", "Levv", "g1", 774)
ev.scripts.OnEvent(ev, "UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 774)
tick(0.5, { A, B })
local pip = partner.pips.rejuv
check(pip.bg.shown == true and pip.txt.text == "12", "HoT pip on partner after Rejuvenation: " .. tostring(pip.txt.text))
check(me.pips.rejuv.bg.shown == false, "no pip on the player")
auras[1] = { name = "Spell774", sourceUnit = "player", expirationTime = env.GetTime() + 11 }
ev.scripts.OnEvent(ev, "UNIT_SPELLCAST_SENT", "player", "Levv", "g2", 8936)
ev.scripts.OnEvent(ev, "UNIT_SPELLCAST_SUCCEEDED", "player", "g2", 8936)
tick(0.5, { A, B })
check(partner.pips.regrowth.bg.shown == true, "Regrowth pip")
tick(6, { A, B })
check(tonumber(pip.txt.text) and tonumber(pip.txt.text) <= 6, "countdown runs: " .. tostring(pip.txt.text))
auras = {}
tick(16, { A, B })
check(pip.bg.shown == false, "Rejuvenation pip expired")
check(partner.pips.regrowth.bg.shown == false, "Regrowth pip expired after 21 s")
combat = false

-- missing HP text, low HP flash, dead/range dimming
env.UnitHealth = function() return 50 end
tick(0.5, { A, B })
check(me.hpText.text == "-150" and me.low == true, "missing HP text and low HP flag")
env.UnitHealth = function() return 190 end tick(0.5, { A, B })
check(me.low == false, "no low flag at high HP")
env.UnitInRange = function() return false end tick(0.5, { A, B })
check(partner.alpha == 0.55 and me.alpha == 1, "out of range dims the frame (not the player)")
env.UnitInRange = function() return true end

-- secret values never cause errors (arithmetic/compare on them would raise)
local boom = function() error("secret value used") end
local sec = setmetatable({ secret = true }, { __lt = boom, __le = boom, __sub = boom, __div = boom, __add = boom, __mul = boom, __concat = boom, __tostring = boom })
env.issecretvalue = function(v) return type(v) == "table" and v.secret == true end
env.UnitHealth, env.UnitHealthMax, env.UnitPower, env.UnitPowerMax = function() return sec end, function() return sec end, function() return sec end, function() return sec end
env.UnitIsDeadOrGhost = function() return sec end
env.UnitInRange = function() return sec end
env.UnitName = function(u) if u == "player" then return sec end return "Levv" end
B.chat = {}
tick(3, { A, B })
check(not chat(B, "Duet error"), "secret health/name/range: no error")
check(me.hpText.text == "", "secret health: no text")
env.issecretvalue = nil
env.UnitName = function(u) if u == "player" then return "Julcia" end if u == "party1" then return "Levv" end end
env.UnitHealth, env.UnitHealthMax, env.UnitPower, env.UnitPowerMax = function() return 100 end, function() return 200 end, function() return 100 end, function() return 200 end
env.UnitIsDeadOrGhost = function() return false end env.UnitInRange = function() return true end

-- combat: mode change and spec change are queued
combat = true
B.slash("heal off")
check(hd.shown == true and H.pending == true, "combat: hide queued, nothing changed")
check(chat(B, "after combat"), "player told it applies after combat")
combat = false ev.scripts.OnEvent(ev, "PLAYER_REGEN_ENABLED")
check(hd.shown == false and H.Handle().shown == false, "after combat: hidden (mode off)")
B.slash("heal auto")
check(hd.shown == true, "auto again: shown for restoration")
combat = true
classic(B, { 0, 31, 20 }) B.ns.Spec.Refresh()
check(hd.shown == true, "feral switch in combat: unchanged")
combat = false ev.scripts.OnEvent(ev, "PLAYER_REGEN_ENABLED")
check(hd.shown == false, "feral: hidden after combat")
B.slash("heal on")
check(hd.shown == true, "forced on shows for feral")
B.slash("heal auto")
check(hd.shown == false, "auto hides again for feral")

-- scale, lock, position
B.slash("heal scale 1.3")
check(DB.healScale == 1.3, "scale saved")
B.slash("heal scale up") B.slash("heal scale up")
check(DB.healScale == 1.5, "scale up in steps")
B.slash("heal scale 9")
check(DB.healScale == 1.6, "scale clamped")
B.slash("heal lock") check(DB.healLock == true, "locked")
B.slash("heal unlock") check(DB.healLock == false, "unlocked")
local hnd = H.Handle()
hnd.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 11, -22 end
hnd.scripts.OnDragStop(hnd)
check(DB.healPos and DB.healPos[3] == 11 and DB.healPos[4] == -22, "position saved")
B.slash("heal")
check(chat(B, "Heal frames: mode auto"), "status line")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Spec.lua", DIR .. "/Heal.lua" } }, { __index = _G })); chunk()
