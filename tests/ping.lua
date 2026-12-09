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
  c.whispers = {}
  c.env.SendChatMessage = function(msg, chan, lang, target) c.whispers[#c.whispers + 1] = { msg, chan, target } end
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
prep(A) prep(B)
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function count(c, pat) local n = 0 for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then n = n + 1 end end return n end

-- partner without the addon: A is in a group, B never answers (not ticked)
A.partner = B
A.fire("GROUP_ROSTER_UPDATE")
tick(10, { A })
check(A.ns.P.version == nil, "no addon answer from partner")
A.slash("partner Julcia")
A.slash("ping wait")
check(#A.whispers == 1 and A.whispers[1][1] == "[Duet] WAIT!" and A.whispers[1][2] == "WHISPER" and A.whispers[1][3] == "Julcia",
      "ping whispered to partner without addon")
check(chat(A, "pings go as a chat whisper"), "one-time hint printed")
A.chat = {} A.slash("ping ready")
check(#A.whispers == 2 and not chat(A, "pings go as a chat whisper"), "hint only once")
-- no partner name: party chat
A.slash("partner") A.whispers = {}
A.slash("ping come")
check(#A.whispers == 1 and A.whispers[1][2] == "PARTY", "no name -> party chat")
-- C_ChatInfo.SendChatMessage preferred, errors are caught
local viaC = 0
A.env.C_ChatInfo.SendChatMessage = function() viaC = viaC + 1 error("blocked") end
A.slash("partner Julcia")
check(pcall(A.slash, "ping mana") and viaC == 1, "C_ChatInfo.SendChatMessage used and guarded")
A.env.C_ChatInfo.SendChatMessage = nil

-- partner with the addon: no whisper
local A2 = newClient("Levv", "PALADIN", {})
local B2 = newClient("Julcia", "DRUID", {})
prep(A2) prep(B2)
A2.partner, B2.partner = B2, A2
A2.fire("GROUP_ROSTER_UPDATE") B2.fire("GROUP_ROSTER_UPDATE")
tick(12, { A2, B2 })
check(A2.ns.P.version ~= nil, "partner with addon detected")
A2.slash("ping wait") tick(3, { A2, B2 })
check(#A2.whispers == 0, "no whisper when partner has the addon")
check(chat(B2, "BIG:Levv: WAIT!"), "addon ping delivered")

-- game ping buttons
local C = newClient("Levv", "PALADIN", {})
prep(C)
C.env.C_Ping = {}
C.env.InCombatLockdown = function() return C.combat or false end
for _, fn in ipairs(C.ns.onLoad) do pcall(fn) end
local G = C.ns.GamePings
check(#G.buttons == 4, "4 game ping buttons created")
check(G.buttons[1].attrs.type == "macro" and G.buttons[1].attrs.macrotext == "/ping [@target,exists] attack", "attack macro")
check(G.buttons[4].attrs.macrotext == "/ping [@target,exists] assist", "assist macro")
check(G.buttons[3].attrs.macrotext:find("onmyway", 1, true) and G.buttons[2].attrs.macrotext:find("warning", 1, true), "warning/onmyway macros")
G.Update(true) check(G.buttons[1].shown == true, "buttons visible in duet mode")
C.combat = true
C.slash("gamepings off")
check(G.buttons[1].shown == true, "hide deferred in combat")
C.combat = false
for _, f in ipairs(C.frames) do if f.events.PLAYER_REGEN_ENABLED and f.scripts.OnEvent then f.scripts.OnEvent(f, "PLAYER_REGEN_ENABLED") end end
check(G.buttons[1].shown == false and C.env.DuetForeverDB.gamePings == false, "hidden after combat")
C.slash("gamepings on") check(G.buttons[1].shown == true, "shown again")
-- without ping support: no buttons
local D = newClient("Levv", "PALADIN", {})
for _, fn in ipairs(D.ns.onLoad) do pcall(fn) end
check(#D.ns.GamePings.buttons == 0, "no buttons without ping support")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/Loot.lua", DIR .. "/Field.lua", DIR .. "/GamePing.lua", DIR .. "/Spec.lua" } }, { __index = _G })); chunk()
