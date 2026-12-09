-- lua5.1 farm.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local T = 100000
local function prep(c, me)
  c.env.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function(map, unit) if unit == "player" then return me end end,
    GetMapWorldSize = function() return 1000, 1000 end,
  }
  c.env.time = function() return T end
  c.env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
  c.env.C_QuestLog.GetQuestsOnMap = function()
    if c.name == "Levv" then return { { questID = 1, x = 0.52, y = 0.5 }, { questID = 2, x = 0.9, y = 0.9 } } end
    return { { questID = 3, x = 0.6, y = 0.5 }, { questID = 1, x = 0.52, y = 0.5 } }
  end
  c.env.C_QuestLog.GetTitleForQuestID = function(id) return "Q" .. id end
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
prep(A, { x = 0.5, y = 0.5 }) prep(B, { x = 0.5, y = 0.5 })
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(10, { A, B })
local Fm = A.ns.Farm
local function farmEv(c, ...) for _, fr in ipairs(c.frames) do if fr.events.LOOT_CLOSED and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, ...) end end end

-- kill via loot: Levv kills mob 2000, gets 200 XP and 50 copper
local xp, money = 1000, 0
A.env.UnitXP = function() return xp end
A.env.UnitXPMax = function() return 50000 end
A.env.GetMoney = function() return money end
A.env.GetNumLootItems = function() return 1 end
A.env.GetLootSlotLink = function() return nil end
farmEv(A, "PLAYER_XP_UPDATE")
for k = 1, 3 do
  A.env.GetLootSourceInfo = function() return "Creature-0-1-2-3-2000-000" .. k, 1 end
  farmEv(A, "LOOT_OPENED")
  xp = xp + 200 farmEv(A, "PLAYER_XP_UPDATE")
  money = money + 50 farmEv(A, "LOOT_CLOSED")
  tick(30, { A, B })
end
local r = Fm.Rates(2000)
check(r and r.kills == 3, "3 kills counted: " .. tostring(r and r.kills))
check(r and r.xpMin > 300 and r.xpMin < 500, "XP/min ~400 (600 XP in 90 s): " .. tostring(r and r.xpMin))
local db = A.env.DuetForeverDB
check(#db.camps == 1 and db.camps[1].n == 3, "one camp with 3 kills")
-- the partner sees Levv's camp
check(B.env.DuetForeverDB.camps and #B.env.DuetForeverDB.camps == 1, "partner got the camp")
-- respawn: live mob 2000 appears 240 s later in the camp
T = T + 240
A.env.UnitExists = function(u) return u == "nameplate1" or u == "player" or u == "party1" end
A.env.UnitGUID = function(u) if u == "nameplate1" then return "Creature-0-1-2-3-2000-00099" end end
A.env.UnitIsPlayer = function() return false end
farmEv(A, "NAME_PLATE_UNIT_ADDED", "nameplate1")
tick(2, { A, B })
check(db.farm[2000].samples[1] == 240, "respawn learned 240 s")
check(B.env.DuetForeverDB.farm and B.env.DuetForeverDB.farm[2000] and B.env.DuetForeverDB.farm[2000].samples[1] == 240, "partner learned respawn")
-- route: both players' objectives, nearest first, shared one marked
A.ns.Farm.SendPOIs() B.ns.Farm.SendPOIs()
tick(3, { A, B })
local route = Fm.Route()
check(#route == 3, "route has 3 points (shared deduped): " .. #route)
check(route[1].id == 1 and route[1].who == "both", "nearest first, shared by both")
check(route[2].id == 3 and route[3].id == 2, "then partner's Q3, then far Q2")
-- RS for a mob we know nothing about is ignored (peer cannot grow DB.farm), garbage QP is dropped
B.fire("CHAT_MSG_ADDON", "DuetFvr", "RS^777777^300", "PARTY", "Levv")
check(B.env.DuetForeverDB.farm[777777] == nil, "RS for unknown mob ignored")
A.fire("CHAT_MSG_ADDON", "DuetFvr", "QP^1429^5:1.2.3:0.5,6:0.4:..,7:0.55:0.5", "PARTY", "Julcia")
local okR, rt = pcall(Fm.Route)
check(okR and #rt == 3, "malformed QP entries dropped: " .. tostring(okR and #rt or rt))
-- many objectives: QP stays one message of whole entries
local many = {}
for i = 1, 40 do many[i] = { questID = 10000 + i, x = 0.123, y = 0.456 } end
B.env.C_QuestLog.GetQuestsOnMap = function() return many end
B.ns.Farm.SendPOIs()
tick(3, { A, B })
rt = Fm.Route()
local got, whole = 0, true
for _, p in ipairs(rt) do if p.who == "partner" then got = got + 1 if p.y ~= 0.456 then whole = false end end end
check(got >= 10 and whole, "QP with many objectives: only whole entries (" .. got .. ")")
-- panel
A.slash("farm profit")
local found
for _, fr in ipairs(A.frames) do if type(fr.text) == "string" and fr.text:find("XP/min", 1, true) then found = fr.text end end
check(found ~= nil, "farm panel row: " .. tostring(found))
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/Farm.lua" } }, { __index = _G })); chunk()
