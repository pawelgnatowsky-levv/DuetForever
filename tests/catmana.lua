local SRC = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many")
local chunk = assert(loadstring(harness .. [[
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
local form = 0
B.env.UnitPowerType = function(u) if u == "player" then return form end return 0 end
B.env.UnitPower = function(u, t) if t == 0 then return 1234 end return 80 end
B.env.UnitPowerMax = function(u, t) if t == 0 then return 2000 end return 100 end
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(10, { A, B })
local function findText(c, pat) for _, fr in ipairs(c.frames) do if type(fr.text) == "string" and fr.text:find(pat, 1, true) then return fr end end end
check(findText(B, "Mana 1234") == nil, "no own mana bar in caster form")
form = 3; B.fire("UPDATE_SHAPESHIFT_FORM")
tick(3, { A, B })
check(findText(B, "Mana 1234 / 2000") ~= nil, "own mana bar visible in cat form")
check(findText(A, "Mana w formie: 1234 / 2000") ~= nil, "partner sees cat-form mana")
-- solo druid in cat form
B.partner, A.partner = nil, nil
B.fire("GROUP_ROSTER_UPDATE")
tick(3, { B })
check(findText(B, "Mana 1234 / 2000") ~= nil, "own mana bar solo too")
-- combat: secret values -> no ST with zeros
B.partner, A.partner = A, B
B.fire("GROUP_ROSTER_UPDATE"); A.fire("GROUP_ROSTER_UPDATE")
tick(15, { A, B })
B.env.issecretvalue = function(v) return v == 1234 or v == 5000 end
B.env.UnitPower = function(u, t) if t == 0 then return 1234 end return 80 end
B.env.InCombatLockdown = function() return true end
local before = B.sent
B.fire("PLAYER_LEVEL_UP")
tick(20, { A, B })
check(findText(A, "Mana w formie: 1234 / 2000") ~= nil, "partner keeps last mana when values are secret")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = SRC }, { __index = _G })); chunk()
