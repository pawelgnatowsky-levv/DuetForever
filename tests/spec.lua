-- lua5.1 field.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local function prep(c)
  c.env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
  c.env.UnitThreatSituation = function() return 0 end
  c.env.GetNumTalentTabs = function() return 3 end
  c.env.SOUNDKIT = nil
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
prep(A) prep(B)
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(10, { A, B })
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function count(c, pat) local n = 0 for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then n = n + 1 end end return n end

-- talent mocks: classic order (name, icon, points) and modern order (id, name, desc, icon, points)
local function classic(c, p) c.env.GetTalentTabInfo = function(i) return "Tree" .. i, "icon", p[i], "bg", 0 end end
local function modern(c, p) c.env.GetTalentTabInfo = function(i) return i, "Tree" .. i, "d", "icon", p[i], "bg", 0 end end
local function detect(c, f, p) f(c, p) return c.ns.Spec.Detect() end

check(detect(A, classic, { 3, 41, 7 }) == "protection", "paladin 3/41/7 -> protection")
check(detect(A, modern, { 5, 2, 44 }) == "retribution", "paladin modern order -> retribution")
check(detect(A, classic, { 40, 11, 0 }) == "holy", "paladin 40/11/0 -> holy")
check(detect(B, classic, { 30, 21, 0 }) == "balance", "druid 30/21/0 -> balance")
check(detect(B, modern, { 0, 31, 20 }) == "feral", "druid 0/31/20 -> feral")
check(detect(B, classic, { 0, 5, 46 }) == "restoration", "druid 0/5/46 -> restoration")
check(detect(B, classic, { 0, 0, 0 }) == nil, "no points -> unknown")

-- paladin protection: defaults + SP to partner + panel line
classic(A, { 3, 41, 7 }) A.slash("spec") tick(1, { A, B }) tick(5, { A, B })
local acdb = A.env.DuetForeverCharDB
check(A.ns.Spec.mine == "protection", "A spec is protection")
check(acdb.tankMode == true and A.env.DuetForeverDB.tankAlert == true, "prot: RF reminder + tank alerts on")
check(chat(A, "Spec: Protection - enabled RF reminder, tank alerts"), "prot announce line")
check(B.ns.Spec.partner == "protection", "SP reached partner")
local function titleOf(c) for _, f in ipairs(c.frames) do if type(f.text) == "string" and f.text:find("Duet: ", 1, true) then return f.text end end end
tick(2, { A, B })
local t = titleOf(B)
check(t and t:find("Levv", 1, true) and t:find("Protection", 1, true), "panel title shows partner spec: " .. tostring(t))
check(A.ns.Spec.Weights("PALADIN").ITEM_MOD_STAMINA_SHORT >= 1, "prot weights favour stamina")
check(B.ns.Spec.Weights("PALADIN").ITEM_MOD_DEFENSE_SKILL_RATING_SHORT ~= nil, "partner (prot) weights known on B")

-- switching to retribution: RF off, partner told
B.chat = {}
classic(A, { 5, 2, 44 }) A.ns.Spec.Refresh() tick(6, { A, B })
check(acdb.tankMode == false, "ret: RF reminder off")
check(A.ns.Spec.Weights("PALADIN") == nil, "ret uses default loot weights")
check(chat(B, "Levv switched to Retribution"), "partner switch printed")

-- invalid / mismatching SP ignored
B.fire("CHAT_MSG_ADDON", "DuetFvr", "SP^hacker", "PARTY", "Levv")
B.fire("CHAT_MSG_ADDON", "DuetFvr", "SP^balance", "PARTY", "Levv") -- druid tree from a paladin
B.fire("CHAT_MSG_ADDON", "DuetFvr", "SP", "PARTY", "Levv")
check(B.ns.Spec.partner == "retribution", "invalid SP ignored")

-- druid feral: cat mana bar on; balance: hidden
B.env.UnitPowerType = function() return 3 end -- energy = cat form
classic(B, { 0, 31, 20 }) B.ns.Spec.Refresh() tick(1, { A, B })
check(B.env.DuetCatManaBar and B.env.DuetCatManaBar.shown == true, "feral: cat mana bar shown")
classic(B, { 30, 21, 0 }) B.ns.Spec.Refresh() tick(1, { A, B })
check(B.env.DuetForeverCharDB.catMana == false and B.env.DuetCatManaBar.shown == false, "balance: cat mana bar hidden")
check(chat(B, "Spec: Balance"), "balance announce")
check(B.ns.Spec.Weights("DRUID").ITEM_MOD_SPELL_DAMAGE_DONE_SHORT ~= nil, "balance weights are caster")
-- the same spec on the next login does not re-apply
B.env.DuetForeverCharDB.catMana = true
B.ns.Spec.mine = nil B.ns.Spec.Refresh()
check(B.env.DuetForeverCharDB.catMana == true, "same spec after login: toggles untouched")

-- blessing by partner spec (paladin A, druid partner)
A.ns.P.class = "DRUID"
A.ns.P.spec = "feral" check(A.ns.Spec.BlessFor("party1") == "might", "feral partner -> Might")
A.ns.P.spec = "balance" check(A.ns.Spec.BlessFor("party1") == "wisdom", "balance partner -> Wisdom")
A.ns.P.spec = "restoration" check(A.ns.Spec.BlessFor("party1") == "wisdom", "resto partner -> Wisdom")
A.ns.P.class = "PALADIN" A.ns.P.spec = "protection" check(A.ns.Spec.BlessFor("party1") == "might", "prot paladin partner -> Might when Kings unknown")
A.env.IsPlayerSpell = function(id) return id == 20217 end
check(A.ns.Spec.BlessFor("party1") == "kings", "prot paladin partner -> Kings when known")
A.ns.P.class = "DRUID" A.ns.P.spec = nil

-- druid restoration: heal alert on low partner HP, throttled
classic(B, { 0, 5, 46 }) B.ns.Spec.Refresh() tick(1, { A, B })
check(B.ns.Spec.mine == "restoration", "B is restoration")
B.chat = {}
tick(2, { A, B })
check(count(B, "Heal Levv!") == 0, "no heal alert at 50% HP")
B.env.UnitHealth = function() return 40 end -- 20% of 200
tick(3, { A, B })
check(count(B, "Heal Levv!") == 1, "heal alert at 20% HP")
tick(5, { A, B })
check(count(B, "Heal Levv!") == 1, "heal alert throttled (8 s)")
tick(5, { A, B })
check(count(B, "Heal Levv!") == 2, "heal alert again after throttle")
B.env.issecretvalue = function() return true end
B.chat = {} tick(10, { A, B })
B.env.issecretvalue = nil
check(count(B, "Heal Levv!") == 0, "secret HP: no alert, no error")
-- own low mana: Innervate suggestion once per 60 s
B.env.UnitPower = function() return 10 end B.chat = {}
tick(3, { A, B }) tick(20, { A, B })
check(count(B, "ping innervate") == 1, "innervate suggestion once")

-- /duet spec output
A.chat = {} A.slash("spec")
check(chat(A, "Your spec: Retribution"), "/duet spec own")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/GamePing.lua", DIR .. "/Spec.lua" } }, { __index = _G })); chunk()
