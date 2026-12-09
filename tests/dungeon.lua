-- lua5.1 dungeon.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local inst = { "Uldaman", "party", 1, "Normal", 5, 0, false, 70 }
local sub = "Hall of the Keepers"
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
for _, c in ipairs({ A, B }) do
  c.env.GetInstanceInfo = function() return unpack(inst) end
  c.env.GetSubZoneText = function() return sub end
end
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(10, { A, B })
local Dg = A.ns.Dungeon
Dg._enter() B.ns.Dungeon._enter()
check(Dg._cur().id == 70 and Dg._cur().step == 1, "Uldaman route loaded at step 1")
local function txt(c, pat) for _, fr in ipairs(c.frames) do if type(fr.text) == "string" and fr.text:find(pat, 1, true) then return fr.text end end end
check(txt(A, "Boss: Revelosh"), "panel shows first boss")
Dg._bossDown("Revelosh")
check(Dg._cur().step == 2, "Revelosh down -> step 2")
check(txt(A, "Boss: Baelog"), "panel shows Baelog next")
tick(3, { A, B })
check(B.ns.Dungeon._cur().step == 2, "partner step synced")
-- jump: ENCOUNTER_END for Ironaya skips steps
Dg._bossDown("Ironaya")
check(Dg._cur().step == 5, "Ironaya down -> step 5 (after Ironaya)")
A.slash("dungeon back")
check(Dg._cur().step == 4, "manual back")
A.slash("dungeon note turn left past the statue")
tick(3, { A, B })
check(txt(B, "turn left past the statue"), "note synced to partner panel")
B.fire("CHAT_MSG_ADDON", "DuetFvr", "DN^4242:x:3^spam", "PARTY", "Levv")
B.fire("CHAT_MSG_ADDON", "DuetFvr", "DN^70::999^spam", "PARTY", "Levv")
check(B.env.DuetForeverDB.notes["4242:x:3"] == nil and B.env.DuetForeverDB.notes["70::999"] == nil, "DN for other dungeon / bad step ignored")
-- new dungeon without a route: recording
inst = { "Krol'dok Stronghold", "party", 1, "Normal", 5, 0, false, 99901 }
Dg._enter()
check(Dg._cur().recording, "unknown dungeon -> recording")
sub = "Outer Bastion" Dg._sub()
Dg._bossDown("Warlord Krol'dok")
inst = { "Riverglades", "none", 0, "", 0, 0, false, 1 }
Dg._enter()
local r = A.env.DuetForeverDB.routes[99901]
check(r and #r.steps == 2 and r.steps[2].boss == "Warlord Krol'dok", "recorded route saved: " .. tostring(r and #r.steps))
inst = { "Krol'dok Stronghold", "party", 1, "Normal", 5, 0, false, 99901 }
Dg._enter()
check(not Dg._cur().recording and txt(A, "Go to: Outer Bastion"), "second visit uses recorded route")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/Farm.lua", DIR .. "/Dungeon.lua" } }, { __index = _G })); chunk()
