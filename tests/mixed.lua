-- reuse sim harness by loading it with patched sources: quick and dirty
local NEW, OLD = arg[1], arg[2]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many")
harness = harness:gsub("local SRC = arg%[1%]", "local SRC = nil")
harness = harness:gsub("local function newClient%(name, class, quests%)", "local function newClient(name, class, quests, SRC)")
local chunk = assert(loadstring(harness .. [[
local qa, qb = {}, {}
for i = 1, 6 do qa[#qa + 1] = { questID = 100 + i, title = "A" .. i } end
for i = 4, 9 do qb[#qb + 1] = { questID = 100 + i, title = "B" .. i } end
local A = newClient("Levv", "PALADIN", qa, NEW)
local B = newClient("Łucja", "DRUID", qb, OLD)
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(20, { A, B })
A.slash("goal New goal from A")
B.env.SlashCmdList.DUETFOREVER("cel Goal from B")
tick(15, { A, B })
local function n(c) local k = 0 for _, g in pairs(c.env.DuetForeverDB.goals) do if not g.deleted then k = k + 1 end end return k end
check(n(A) == 2 and n(B) == 2, "mixed versions share goals A=" .. n(A) .. " B=" .. n(B))
-- reconnect sync with old peer
A.partner, B.partner = nil, nil
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(30, { A, B })
check(n(B) == 2, "old peer still has goals after resync")
B.chat = {}
B.env.SlashCmdList.DUETFOREVER("questy")
tick(30, { A, B })
check(has(B, "Wspolne questy: 3"), "old peer gets readable quest diff from new")
local garbled = false for _, q in pairs({}) do end
for _, m in ipairs(B.chat) do if m:find("%^") then garbled = true end end
check(not garbled, "no garbled titles on old peer")
A.chat = {}
A.slash("quests")
tick(30, { A, B })
check(has(A, "Common quests: 3"), "new peer gets diff from old")
A.slash("partner łucja")
check(A.env.DuetForeverDB.partner ~= nil, "polish name set")
tick(5, { A, B })
A.chat = {}
B.env.SlashCmdList.DUETFOREVER("ping pull")
tick(30, { A, B }) -- old peer has no ping priority: may wait behind its quest diff
check(has(A, "BIG:Łucja"), "polish lowercase partner matches Łucja")
-- old Polish ping kind from v0.3.4 still displays (mapped to the English text)
A.chat = {}
B.env.SlashCmdList.DUETFOREVER("ping czekaj")
tick(30, { A, B })
check(has(A, "BIG:Łucja: WAIT!"), "old Polish ping kind displays")
for _, k in ipairs({ { "wait", "CZEKAJ" }, { "ready", "GOTOWE" }, { "come", "Chodz" } }) do
  B.chat = {}
  A.slash("ping " .. k[1])
  tick(5, { A, B })
  check(has(B, "BIG:Levv: " .. k[2]), "old peer shows new ping " .. k[1])
end
-- hidden window seal path
A.env.DuetForeverDB.shown = false
tick(2, { A, B })
check(true, "hidden refresh no error")
if FAILED then os.exit(1) end
]]))
NEW_SRC, OLD_SRC = NEW, OLD
setfenv(chunk, setmetatable({ NEW = NEW, OLD = OLD }, { __index = _G }))
chunk()
