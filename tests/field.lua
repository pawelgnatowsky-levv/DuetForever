-- lua5.1 field.lua <katalog DuetForever>  (wymaga /tmp/df_test/sim.lua = kopia sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local function prep(c, me)
  c.env.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function(map, unit) if unit == "player" then return me end end,
    GetMapWorldSize = function() return 1000, 1000 end,
  }
  c.env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
  c.env.GetMoney = function() return c.name == "Levv" and 1234567 or 765432 end
  c.env.UnitThreatSituation = function() return 0 end
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
prep(A, { x = 0.5, y = 0.5 }) prep(B, { x = 0.5, y = 0.4 })
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(10, { A, B })
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end

-- aggro: Julcia ma aggro -> Levv dostaje alarm
B.env.UnitThreatSituation = function(u) if u == "player" then return 3 end return 0 end
local function fieldEv(c, ...) for _, fr in ipairs(c.frames) do if fr.events.NAME_PLATE_UNIT_ADDED and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, ...) end end end
fieldEv(B, "UNIT_THREAT_SITUATION_UPDATE", "player")
tick(3, { A, B })
check(chat(A, "Mob bije: Julcia"), "Levv alerted that mob hits Julcia")

-- rare: Levv targetuje rare -> Julcia dostaje alarm i pinezke
A.env.UnitClassification = function() return "rare" end
local ue = A.env.UnitExists A.env.UnitExists = function(u) return u == "target" or ue(u) end
A.env.UnitIsPlayer = function() return false end
A.env.UnitIsDead = function() return false end
A.env.UnitGUID = function() return "Creature-0-1-2-3-555-000A" end
local un = A.env.UnitName A.env.UnitName = function(u) if u == "target" then return "Mazzranache" end return un(u) end
fieldEv(A, "PLAYER_TARGET_CHANGED")
tick(3, { A, B })
check(chat(B, "Levv widzi RARE: Mazzranache (50.0, 50.0)"), "Julcia got rare with position")

-- cooldown: Julcia rzuca Innervate -> Levv widzi CD
B.env.C_Spell = { GetSpellName = function(id) return "Spell" .. id end }
B.ns.Field = B.ns.Field
fieldEv(B, "SPELLS_CHANGED") fieldEv(B, "UNIT_SPELLCAST_SUCCEEDED", "player", "g", 29166)
tick(3, { A, B })
local cd
for _, fr in ipairs(A.frames) do if type(fr.text) == "string" and fr.text == "6m" then cd = fr.text end end
check(cd == "6m", "Levv sees Julcia's Innervate cooldown")

-- zloto
fieldEv(B, "PLAYER_MONEY")
tick(8, { A, B })
local g
for _, fr in ipairs(A.frames) do if type(fr.text) == "string" and fr.text:find("Zloto:", 1, true) then g = fr.text end end
check(g ~= nil, "gold line shown: " .. tostring(g))

-- ziola: Levv najezdza na Peacebloom
A.env.C_Item = { GetItemInfo = function(id) if id == 2447 then return "Peacebloom" end end }
local onShow
A.env.GameTooltip.HookScript = function(_, name, fn) if name == "OnShow" then onShow = fn end end
for _, fn in ipairs(A.ns.onLoad) do pcall(fn) end
A.env.GameTooltipTextLeft1 = { GetText = function() return "Peacebloom" end }
A.env.GameTooltip.GetUnit = function() return nil end
check(onShow ~= nil, "tooltip OnShow hooked")
if onShow then onShow(A.env.GameTooltip) end
tick(3, { A, B })
check(chat(B, "zaznaczyl(a): Peacebloom"), "Julcia got herb pin")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/Loot.lua", DIR .. "/Field.lua" } }, { __index = _G })); chunk()
