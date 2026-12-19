-- lua5.1 profcd.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local shared = {}
local time = function() return math.floor(now) + 1700000000 end
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function fireMod(c, ev, ...)
  for _, fr in ipairs(c.frames) do if fr.events and fr.events.SPELL_UPDATE_COOLDOWN and fr.scripts.OnEvent then return pcall(fr.scripts.OnEvent, fr, ev, ...) end end
end
local function mk(name, class, spells, cdinfo)
  local c = newClient(name, class, {})
  return c
end
-- shared account DB: PRE hook gives both clients the same table
local function pre(env, _, c)
  env.DuetForeverDB = shared
  env.GetRealmName = function() return "Realm" end
  env.IsPlayerSpell = function(id) return c.known and c.known[id] or false end
  env.GetSpellCooldown = nil
  env.C_Spell.GetSpellCooldown = function(id) return c.cd and c.cd[id] or { startTime = 0, duration = 0 } end
end
PRE = pre
local A = newClient("Levv", "MAGE", {})
A.known = { [18560] = true, [17187] = true }
-- Mooncloth on cooldown 4d 4h 30m
A.cd = { [18560] = { startTime = now - 100, duration = 4 * 86400 + 4 * 3600 + 1800 + 100 }, [17187] = { startTime = 0, duration = 0 } }
tick(5, { A })
local e = shared.profCD["Levv-Realm"]
check(e and e.class == "MAGE", "scan stores character")
check(e and e.cds.Mooncloth and e.cds.Mooncloth - time() > 4 * 86400, "mooncloth readyAt stored")
check(e and e.cds.Transmute and e.cds.Transmute <= time(), "transmute stored once as Transmute, ready")
check(shared.profCDNotify == true, "notify default on")

-- second character, same DB
local B = newClient("Bank", "PRIEST", {})
B.known = { [11479] = true }
B.cd = { [11479] = { startTime = now - 10, duration = 20 * 3600 + 10 } }
tick(5, { A, B })
check(shared.profCD["Bank-Realm"] ~= nil, "second char stored")
check(chat(B, "Ready on alts: Transmute (Levv)"), "login notice lists ready alt cooldown")
B.chat = {}
B.slash("profcd")
check(chat(B, "Levv - Transmute: |cff40ff40Ready|r"), "profcd shows Levv ready")
check(chat(B, "Levv - Mooncloth: 4d 4h"), "profcd shows Levv remaining")
check(chat(B, "Bank - Transmute: 19h"), "profcd shows Bank remaining")
local iL, iM = nil, nil
for i, m in ipairs(B.chat) do if m:find("Bank - Transmute", 1, true) then iL = i end if m:find("Levv - Mooncloth", 1, true) then iM = i end end
check(iL and iM and iL < iM, "sorted by soonest")
B.chat = {}
B.slash("cds") check(chat(B, "Profession cooldowns"), "alias cds")
B.slash("profcd notify off") check(shared.profCDNotify == false, "notify toggled off")
check(B.ns.ProfCD.ReadyText() == "Transmute (Levv)", "ready text for minimap")

-- unknown spell dropped
A.known = { [17187] = true }
tick(6, { A, B }) fireMod(A, "SPELL_UPDATE_COOLDOWN")
check(shared.profCD["Levv-Realm"].cds.Mooncloth == nil, "forgotten spell dropped")

-- secret values ignored without error
local before = shared.profCD["Bank-Realm"].cds.Transmute
B.env.issecretvalue = function(v) return type(v) == "table" and v.secret == true or v == "SECRET" end
B.env.C_Spell.GetSpellCooldown = function() return { startTime = { secret = true }, duration = 5 } end
tick(6, { A, B })
local ok = fireMod(B, "SPELL_UPDATE_COOLDOWN")
check(ok and shared.profCD["Bank-Realm"].cds.Transmute == before, "secret cooldown ignored")
local okT = fireMod(B, "UNIT_SPELLCAST_SUCCEEDED", "player", "g", 11479)
tick(2, { B })
check(okT, "cast event ok")

-- live notice: a cooldown that turns ready while playing is announced once
do
  local M = A.ns.ProfCD
  shared.profCDNotify = true
  M.CheckLive() -- session start
  shared.profCD["Levv-Realm"].cds.Mooncloth = time() + 30
  M.CheckLive()
  check(not chat(A, "Cooldown ready: Mooncloth"), "not announced before ready")
  tick(40, { A })
  M.CheckLive()
  check(chat(A, "Cooldown ready: Mooncloth"), "announced when ready")
  local n = 0 for _, m in ipairs(A.chat) do if m:find("Cooldown ready: Mooncloth", 1, true) then n = n + 1 end end
  M.CheckLive()
  local n2 = 0 for _, m in ipairs(A.chat) do if m:find("Cooldown ready: Mooncloth", 1, true) then n2 = n2 + 1 end end
  check(n == 1 and n2 == 1, "announced once")
end
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/ProfCD.lua" } }, { __index = _G })); chunk()
