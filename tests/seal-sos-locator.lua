-- lua5.1 seal-sos-locator.lua <DuetForever.lua>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
local SRC = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many")
local chunk = assert(loadstring(harness .. [[
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
-- both on map 1429: A at (0.5,0.5), B at (0.5,0.4), i.e. B is 100 yd to the north
local function setMap(c, me)
  c.env.C_Map = {
    GetBestMapForUnit = function() return 1429 end,
    GetPlayerMapPosition = function(map, unit)
      if unit == "player" then return me end
      return nil -- the game gives no partner position: tests the PO fallback
    end,
    GetMapWorldSize = function() return 1000, 1000 end,
  }
  c.env.GetPlayerFacing = function() return 0 end
  c.env.IsInInstance = function() return false end
end
setMap(A, { x = 0.5, y = 0.5 })
setMap(B, { x = 0.5, y = 0.4 })
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(12, { A, B })
local arrow = A.env.DuetPartnerArrow
check(arrow ~= nil, "arrow frame exists")
check(arrow and arrow.shown, "arrow shown when partner 100 yd away")
local d
for _, fr in ipairs(A.frames) do if type(fr.text) == "string" and fr.text:find(" yd", 1, true) then d = fr.text end end
check(d == "100 yd", "distance from PO fallback: " .. tostring(d))

-- seal
A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 21084)
tick(0.2, { A })
local SL = A.env.DuetSealTimer
check(SL and SL.shown, "seal timer shown after casting seal")
local t
for _, fr in ipairs(A.frames) do if type(fr.text) == "string" and fr.text:match("^%d+$") then t = tonumber(fr.text) end end
check(t and t >= 28 and t <= 30, "seal countdown ~30: " .. tostring(t))
tick(31, { A })
check(SL and not SL.shown, "seal timer hides after 30 s")
A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 21084)
tick(1, { A })
A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 20271)
tick(0.2, { A })
check(SL and SL.shown, "judgement keeps the seal (Forever)")
tick(31, { A })
check(SL and not SL.shown, "seal timer hides when the seal runs out")
do -- a seal with an unknown spell id (e.g. new Forever Seal of Fury) is found by the "Seal of " prefix
  local real = A.env.C_Spell.GetSpellName
  local named = { [20375] = "Seal of Command", [20166] = "Seal of Wisdom", [99999] = "Seal of Fury", [99998] = "Righteous Fury" }
  A.env.C_Spell.GetSpellName = function(id) return named[id] or real(id) end
  A.fire("SPELLS_CHANGED")
  A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 99998)
  tick(0.5, { A, B })
  check(SL and not SL.shown, "Righteous Fury is not a seal")
  A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 99999)
  tick(0.5, { A, B })
  check(SL and SL.shown, "unknown-id Seal of Fury starts the timer")
  A.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 20271)
  tick(0.5, { A, B })
  A.env.C_Spell.GetSpellName = real
end
check(B.env.DuetSealTimer == nil, "druid has no seal timer")

-- SOS
A.slash("ping sos")
tick(3, { A, B })
local got = false
for _, m in ipairs(B.chat) do if m:find("is calling for help", 1, true) then got = true end end
check(got, "partner got SOS")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = SRC }, { __index = _G })); chunk()
