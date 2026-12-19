-- lua5.1 made.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- How Much We Made: start/stop/reset shared with the partner, gold gained/spent, loot valued (BoP vendor, rest TSM market)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
-- items: [id] = { vendor, bindType }
local ITEMS = { [100] = { 50, 1 }, [200] = { 30, 2 }, [300] = { 10, 0 } }
local function link(id) return "|cffffffff|Hitem:" .. id .. "::::::::|h[Item" .. id .. "]|h|r" end
local function pre(env, mk, c)
  c.money = 10000
  env.GetMoney = function() return c.money end
  env.GetCoinTextureString = nil
  env.GetItemInfo = function(l)
    local id = tonumber(tostring(l):match("item:(%d+)"))
    local it = ITEMS[id]
    if not it then return nil end
    return "Item" .. id, l, 2, 10, 1, "Armor", "Cloth", 1, "", 1, it[1], 4, 1, it[2]
  end
  env.C_Item = nil
end
PRE = pre
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
A.partner, B.partner = B, A
local MA, MB = A.ns.Made, B.ns.Made
local function fireMod(c, ev, ...)
  for _, fr in ipairs(c.frames) do if fr.events and fr.events.CHAT_MSG_LOOT and fr.scripts.OnEvent then return fr.scripts.OnEvent(fr, ev, ...) end end
end
check(MA ~= nil, "module loaded")
A.slash("made")
local W = MA.Frame()
check(W and W.shown, "/duet made opens the window")
fireMod(A, "PLAYER_ENTERING_WORLD")
-- not running: nothing counted
A.money = 12000 fireMod(A, "PLAYER_MONEY")
fireMod(A, "CHAT_MSG_LOOT", "You receive loot: " .. link(300) .. ".")
check(MA.Total(MA.State()) == 0, "stopped: nothing counted")
-- start on A starts B too
MA.Start()
tick(1, { A, B })
check(MA.State().running and MB.State().running, "start is shared with the partner")
A.money = 15000 fireMod(A, "PLAYER_MONEY")
A.money = 14000 fireMod(A, "PLAYER_MONEY")
check(MA.State().gained == 3000 and MA.State().spent == 1000, "gold gained and spent")
-- no TSM: vendor prices
fireMod(A, "CHAT_MSG_LOOT", "You receive loot: " .. link(200) .. "x3.")
check(MA.State().loot == 90 and MA.State().items == 3, "vendor value without TSM (3 x 30)")
-- TSM: BoE at market, BoP at vendor
A.env.TSM_API = { ToItemString = function(l) return "i:" .. l:match("item:(%d+)") end,
  GetCustomPriceValue = function(src, s) A.lastSrc = src if s == "i:200" or s == "i:100" then return 5000 end end }
fireMod(A, "CHAT_MSG_LOOT", "You receive loot: " .. link(200) .. ".")
check(MA.State().loot == 90 + 5000, "BoE item at TSM market price")
check(A.lastSrc == "dbmarket", "default source dbmarket")
fireMod(A, "CHAT_MSG_LOOT", "You receive loot: " .. link(100) .. ".")
check(MA.State().loot == 90 + 5000 + 50, "BoP item at vendor price even with TSM")
fireMod(A, "CHAT_MSG_LOOT", "Julcia receives loot: " .. link(200) .. ".")
check(MA.State().loot == 5140, "partner's loot line ignored")
fireMod(A, "CHAT_MSG_LOOT", { secret = true })
-- time and partner data
tick(61, { A, B })
check(MA.State().elapsed >= 60, "timer runs")
check(MB.Partner() and MB.Partner().net == 2000 and MB.Partner().loot == 5140, "partner sees my numbers")
local l = MA.Lines()
check(l.total and l.total:find("Together", 1, true) and l.total:find("/ hour", 1, true), "together and per hour line")
check(l.src:find("TSM", 1, true), "source line mentions TSM")
-- stop is shared, timer stops
MB.Stop()
tick(1, { A, B })
check(not MA.State().running, "stop is shared")
local e = MA.State().elapsed
tick(5, { A, B })
check(MA.State().elapsed == e, "stopped timer does not move")
-- reset is shared
MA.Reset()
tick(1, { A, B })
check(MA.Total(MA.State()) == 0 and MB.Total(MB.State()) == 0, "reset clears both")
A.slash("made price first(dbmarket, vendorsell)")
check(MA.Source() == "first(dbmarket, vendorsell)", "price source can be changed")
A.slash("made price default")
check(MA.Source() == "dbmarket", "price source back to default")
check(chat(A, "running"), "start message printed")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/Made.lua" } }, { __index = _G })); chunk()
