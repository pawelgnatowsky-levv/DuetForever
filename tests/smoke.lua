-- lua5.1 smoke.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- Exhaustive smoke test: ALL modules from the .toc, two clients (paladin + druid) in a group.
-- Every /duet subcommand and alias x many arguments x in/out of combat, every event any frame registers (also with
-- "secret" values), OnUpdate for 60 s, fuzzed addon messages of every type, every panel / button / dropdown / map overlay.
-- No Lua error may escape (pcall) or be swallowed silently by ns.Safe / ns.handlers / timers (all are hooked and counted).
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('elseif k == "RegisterEvent" then', 'elseif k == "RegisterEvent" or k == "RegisterUnitEvent" then')
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c, NS) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])

-- every file of the .toc, in order
local EXTRA_FILES, mainFile = {}, nil
for line in io.lines(DIR .. "/DuetForever.toc") do
  local fn = line:match("^([%w_%-]+%.lua)%s*$")
  if fn then
    if not mainFile then mainFile = DIR .. "/" .. fn else EXTRA_FILES[#EXTRA_FILES + 1] = DIR .. "/" .. fn end
  end
end
assert(mainFile and #EXTRA_FILES >= 10, "toc parsed")

local chunk = assert(loadstring(harness .. [[
-----------------------------------------------------------------------------------------------
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
local ERRS, errCount = {}, 0
local counts = { commands = 0, events = 0, messages = 0, clicks = 0, frames = 0, ticks = 0 }
local function ERR(src, e)
  errCount = errCount + 1
  local k = src .. ": " .. tostring(e)
  ERRS[k] = (ERRS[k] or 0) + 1
end
local mockArtifacts, inSweep = 0, false
local function P(fn, src, ...)
  local ok, e = pcall(fn, ...)
  if not ok then
    -- the frame mock answers every unset field (row.rec, btn.def ...) with a function; real frames give nil
    if (inSweep or src:find("^sweep")) and tostring(e):find("%(a function value%)") then mockArtifacts = mockArtifacts + 1 else ERR(src, e) end
  end
  return ok, e
end

local S = { map = 1412, px = 0.5, py = 0.5, explored = {}, areaIDs = {}, mapShown = false, viewMap = 1412, tomtom = {} }
local parent = { [1412] = 1414, [1411] = 1414, [1414] = 0 }
local rects = { [1411] = { 0.1, 0.2, 0.1, 0.2 }, [1412] = { 0.3, 0.5, 0.3, 0.5 } }
local known = { [774] = true, [5185] = true, [8936] = true, [29166] = true, [20484] = true, [2782] = true }
local NAMES = { [2329] = "Elixir of Lion's Strength", [2330] = "Minor Healing Potion" }
local WRAP = { "UnitName", "UnitClass", "UnitLevel", "UnitXP", "UnitXPMax", "UnitPower", "UnitPowerMax", "UnitHealth",
  "UnitHealthMax", "UnitPowerType", "UnitInRange", "UnitIsConnected", "UnitIsDeadOrGhost", "UnitIsDead", "UnitCanAttack",
  "UnitIsPlayer", "UnitIsFriend", "UnitGUID", "IsPlayerSpell", "UnitAffectingCombat", "UnitExists" }

local function pre(env, mk, c, NS)
  -- error capture: ns.Safe (every use, no dedup), ns.handlers (pcall'd by the dispatcher), timers
  NS.Safe = function(fn) return function(...) local ok, e = pcall(fn, ...) if not ok then if inSweep and tostring(e):find("%(a function value%)") then mockArtifacts = mockArtifacts + 1 else ERR("Safe", e) end end end end
  setmetatable(NS.handlers, { __newindex = function(t, k, fn)
    rawset(t, k, function(...) local ok, e = pcall(fn, ...) if not ok then ERR("handler " .. tostring(k), e) end end)
  end })
  c.combat, c.secret = false, false
  env.issecretvalue = function(v) return v == SECRET end
  env.InCombatLockdown = function() return c.combat end
  local oldAfter = env.C_Timer.After
  env.C_Timer.After = function(d, fn) oldAfter(d, function() local ok, e = pcall(fn) if not ok then ERR("timer", e) end end) end
  env.C_Timer.NewTicker = function(d, fn) oldAfter(d, function() local ok, e = pcall(fn) if not ok then ERR("ticker", e) end end) end
  -- unit APIs answer SECRET when the client is in "secret" mode
  for _, n in ipairs(WRAP) do
    local orig = env[n]
    env[n] = function(...)
      if c.secret and select("#", ...) > 0 and ... ~= "player" then return SECRET end
      if c.secret and (n == "UnitHealth" or n == "UnitPower" or n == "UnitGUID" or n == "UnitAffectingCombat") then return SECRET end
      return orig(...)
    end
  end
  local oldAura = env.C_UnitAuras.GetAuraDataByIndex
  env.C_UnitAuras.GetAuraDataByIndex = function(u, i, filter)
    if c.secret then if i <= 2 then return { name = SECRET, spellId = SECRET, duration = SECRET, expirationTime = SECRET } end return nil end
    if i == 1 then return { name = "Seal of Righteousness", spellId = 21084, duration = 30, expirationTime = now + 20, icon = 1 } end
    if i == 2 then return { name = "Rejuvenation", spellId = 774, duration = 12, expirationTime = now + 5, icon = 1, sourceUnit = "player" } end
    return nil
  end
  env.GetRealmName = function() return "Realm" end
  env.GetZoneText = function() return "Elwynn Forest" end
  env.GetRealZoneText = function() return "Elwynn Forest" end
  env.GetSubZoneText = function() return "Goldshire" end
  env.GetInstanceInfo = function() return "Deadmines", "party", 1, "Normal", 5, 0, false, 36 end
  env.IsInInstance = function() return true, "party" end
  env.IsPlayerSpell = function(id) if c.secret then return SECRET end return known[id] == true end
  env.GetSpellInfo = function(id) return "Spell" .. id, nil, 1 end
  env.C_Spell.GetSpellName = function(id)
    if id == 2259 then return "Alchemy" elseif id == 2018 then return "Blacksmithing" end
    return NAMES[id] or ("Spell" .. tostring(id))
  end
  env.C_Spell.GetSpellInfo = function(id) return { name = "Spell" .. id, iconID = 1 } end
  env.C_Item = { GetItemNameByID = function(id) return "Item" .. id end, GetItemQualityByID = function(id) return id % 5 end,
                 RequestLoadItemDataByID = function() end }
  env.GetItemInfo = function(id) return "Item" .. tostring(id), "|cffffffff|Hitem:1|h[x]|h|r", 1, 10, 1, "Misc", "Junk", 1, "", 1, 50 end
  env.GetItemInfoInstant = function() return nil end
  env.IsShiftKeyDown = function() return c.shift == true end
  env.IsControlKeyDown = function() return false end
  env.ChatEdit_InsertLink = function(l) c.linked = l end
  env.GetCursorPosition = function() return 100, 100 end
  env.GetMoney = function() return 123456 end
  env.IsInInstance = function() return true, "party" end
  env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
  env.UnitThreatSituation = function() return 0 end
  env.GetNumTalentTabs = function() return 3 end
  env.GetTalentTabInfo = function(i) return "Tree" .. i, "icon", (i == 1) and 31 or 5, "bg", 0 end
  env.LOCALIZED_CLASS_NAMES_MALE = { PALADIN = "Paladin", DRUID = "Druid" }
  env.GetNumSkillLines = function() return 2 end
  env.GetSkillLineInfo = function(i) if i == 1 then return "Professions", true end return "Alchemy", false, true, 150 end
  env.UnitPVPRank = function() return 0 end
  env.GetPVPRankInfo = function() return "Rank", 0 end
  env.GetNumFactions = function() return 1 end
  env.GetFactionInfo = function() return "Stormwind", "", 6 end
  env.GetTradeSkillLine = function() return "Alchemy", 100, 300 end
  env.GetNumTradeSkills = function() return 2 end
  env.GetTradeSkillInfo = function(i) if i == 1 then return "Header", "header" end return "Recipe", "optimal" end
  env.GetTradeSkillRecipeLink = function() return "|cffffffff|Henchant:2329|h[x]|h|r" end
  env.GetNumTrainerServices = function() return 1 end
  env.GetTrainerServiceInfo = function() return "Service", "", "available" end
  env.GetTrainerServiceSkillReq = function() return "Alchemy", 100 end
  env.GetTrainerServiceItemLink = function() return "|cffffffff|Henchant:2330|h[x]|h|r" end
  env.GetMerchantNumItems = function() return 0 end
  env.UnitPosition = function() return 10, 20, 0, 1 end
  env.GetPlayerMapPosition = function() return 0.5, 0.5 end
  env.GetNumLootItems = function() return 1 end
  env.GetLootSlotInfo = function() return 1, "Linen Cloth", 2, 1, 1 end
  env.GetLootSlotLink = function() return "|cffffffff|Hitem:2589:0|h[Linen Cloth]|h|r" end
  env.GetLootSourceInfo = function() return "Creature-0-1-1-1-1234-0000", 1 end
  env.GetInventoryItemLink = function() return "|cffffffff|Hitem:2589:0|h[Linen Cloth]|h|r" end
  env.GetInventoryItemID = function() return 2589 end
  env.GetAchievementInfo = function() return 1, "Explore X", 0, false end
  env.GetAchievementNumCriteria = function() return 0 end
  env.CreateVector2D = function(x, y) return { x = x, y = y } end
  env.Enum.UIMapType = { Continent = 2, Zone = 3 }
  env.C_Map = {
    GetBestMapForUnit = function() return S.map end,
    GetPlayerMapPosition = function(m) if m == S.map then return { x = S.px, y = S.py } end if m == 1414 then return { x = 0.5, y = 0.5 } end end,
    GetMapInfo = function(id) return { name = "Map" .. id, parentMapID = parent[id] or 0, mapType = (id == 1414) and 2 or 3 } end,
    GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668 } } end,
    GetMapWorldSize = function() return 4000, 3000 end,
    GetMapRectOnMap = function(z) local r = rects[z] if r then return r[1], r[2], r[3], r[4] end end,
    GetAreaInfo = function(id) return "Area " .. id end,
    GetUserWaypoint = function() return nil end, SetUserWaypoint = function() end,
    GetWorldPosFromMapPos = function() return nil end,
  }
  env.C_MapExplorationInfo = {
    GetExploredMapTextures = function(m) return S.explored end,
    GetExploredAreaIDsAtPosition = function() return S.areaIDs end,
  }
  env.TomTom = { AddWaypoint = function(_, m, x, y, o) S.tomtom[#S.tomtom + 1] = { m, x, y } end }
  env.Minimap = mk("Minimap")
  env.Minimap.GetWidth = function() return 140 end
  env.Minimap.GetFrameLevel = function() return 2 end
  env.Minimap.GetZoom = function() return 3 end
  env.Minimap.GetHeight = function() return 140 end
  env.Minimap.GetCenter = function() return 500, 500 end
  env.Minimap.GetEffectiveScale = function() return 1 end
  local canvas = mk()
  canvas.GetWidth = function() return 1002 end
  canvas.GetHeight = function() return 668 end
  local wm = mk("WorldMapFrame")
  wm.IsShown = function() return S.mapShown end
  wm.GetMapID = function() return S.viewMap end
  wm.GetCanvas = function() return canvas end
  wm.ScrollContainer = { GetCanvasScale = function() return 1 end }
  S.wm = wm
  -- secure header template: frames keep their template, attributes can be read back
  local old = env.CreateFrame
  env.CreateFrame = function(t, n, par, tmpl)
    local fr = old(t, n)
    fr.template = tmpl
    fr.dfSkinned, fr.spellBtns, fr.low, fr.spellId, fr.cd = false, false, false, false, false
    fr.SetAlpha = function(self, a) self.alpha = a end
    fr.GetAttribute = function(self, k) return self.attrs[k] end
    fr.GetChecked = function() return true end
    fr.GetFrameLevel = function() return 2 end
    fr.GetWidth = function() return 200 end
    fr.GetHeight = function() return 100 end
    fr.GetText = function(self) return self.text end
    return fr
  end
  -- chat hook: ns.Safe's "please report" line and "Module error" count as errors
  local orig = env.DEFAULT_CHAT_FRAME.AddMessage
  env.DEFAULT_CHAT_FRAME.AddMessage = function(self, m)
    if type(m) == "string" and (m:find("please report", 1, true) or m:find("Module error", 1, true)) then ERR("chat", m) end
    orig(self, m)
    if #c.chat > 400 then for i = #c.chat, 1, -1 do c.chat[i] = nil end end
  end
end
PRE = pre

local function tick2(dt, cs)
  local steps = math.floor(dt / 0.05)
  for _ = 1, steps do
    now = now + 0.05
    counts.ticks = counts.ticks + 1
    for _, c in ipairs(cs) do
      for _, fr in ipairs(c.frames) do
        if fr.shown and fr.scripts.OnUpdate then P(fr.scripts.OnUpdate, "OnUpdate", fr, 0.05) end
      end
      if c.timers then
        local due = {}
        for i = #c.timers, 1, -1 do if c.timers[i].at <= now then table.insert(due, table.remove(c.timers, i)) end end
        for _, t in ipairs(due) do t.f() end
      end
      while #c.inbox > 0 do local m = table.remove(c.inbox, 1) P(c.fire, "inbox", "CHAT_MSG_ADDON", unpack(m)) end
    end
  end
end

local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
A.partner, B.partner = B, A
local CL = { A, B }
for _, c in ipairs(CL) do
  c.fire("GROUP_ROSTER_UPDATE")
  P(c.fire, "login", "PLAYER_LOGIN")
  P(c.fire, "login", "PLAYER_ENTERING_WORLD", true, false)
  for _, fr in ipairs(c.frames) do
    if fr.events and fr.scripts.OnEvent and fr ~= c.E then
      if fr.events.PLAYER_LOGIN then P(fr.scripts.OnEvent, "login", fr, "PLAYER_LOGIN") end
      if fr.events.PLAYER_ENTERING_WORLD then P(fr.scripts.OnEvent, "login", fr, "PLAYER_ENTERING_WORLD", true, false) end
    end
  end
end
tick2(20, CL)
check(A.ns.Book and A.ns.Heal and A.ns.Explore and A.ns.Legacy and A.ns.UI and A.ns.Options and A.ns.Spec and A.ns.GamePing ~= false, "all modules loaded")
check(errCount == 0, "no errors during load/login/20 s (" .. errCount .. ")")
local function setState(combat, secret) for _, c in ipairs(CL) do c.combat, c.secret = combat, secret end end

-- 2. slash commands ---------------------------------------------------------------------------
local core = {}
do
  local src = io.open(DIRFILE):read("*a")
  local body = src:match("SlashCmdList%.DUETFOREVER = function.-\n(.-)API for modules")
  for name in body:gmatch('cmd == "([%w_]+)"') do core[name] = true end
  for name in body:gmatch('cmd == "[%w_]+" or cmd == "([%w_]+)"') do core[name] = true end
end
local cmdset = {}
for k in pairs(core) do cmdset[k] = true end
for k in pairs(A.ns.slash) do cmdset[k] = true end
for k in pairs(A.ns.CmdAlias) do cmdset[k] = true end
for _, k in ipairs({ "help", "partner", "goal", "goals", "ok", "done", "delete", "quests", "ping", "seal", "buffs", "sound", "mode", "solo",
  "bless", "blessbtn", "arrow", "map", "sealtimer", "sealtest", "sealdebug", "catmana", "xpreset", "reset", "options", "minimap",
  "unlock", "lock", "book", "legacy", "profcd", "spec", "gamepings", "heal", "explore", "dungeon", "farm", "journal" }) do cmdset[k] = true end
cmdset[""] = true
local cmds = {}
for k in pairs(cmdset) do cmds[#cmds + 1] = k end
table.sort(cmds)
local ncmds = #cmds
local LONG = string.rep("Zażółć gęślą jaźń ĄĘŚĆŻŹÓŁ 日本語 ", 12)
local subs = { "", "on", "off", "help", "random_word_xyz", LONG, "toggle", "list", "reset", "clear", "next", "back", "wing", "wing 2", "wing 99",
  "note", "note " .. LONG, "note hello", "record", "status", "test", "1", "0", "-1", "99999999999", "auto", "sound", "show", "hide", "profit",
  "camps", "route", "dungeon", "farm", "stats", "lock", "unlock", "scale up", "scale down", "scale", "notify on", "notify off", "notify",
  "heal", "spec heal", "heal on", "heal off", "heal auto", "gamepings", "?", "all", "known", "alts", "partner", "missing", "mine", "set 5",
  "Julcia", "wait", "ready", "mana", "come", "pull", "innervate", "sos", "might", "paladin might", "druid wisdom", "paladin nothing", "%s%d%%",
  "\0\1\2", "|cffff0000|Hitem:1|h[x]|h|r", "  spaced   out  ", "alchemy", "Alchemy zażółć", "tank", "dps", "holo", "feral", "balance", "restoration" }
for _, cat in ipairs(A.ns.UI.CATS or {}) do subs[#subs + 1] = cat.key subs[#subs + 1] = cat.label end
local function runSlash(c, line)
  counts.commands = counts.commands + 1
  P(c.slash, "slash '" .. line:sub(1, 40) .. "'", line)
end
for _, combat in ipairs({ false, true }) do
  setState(combat, combat)
  for _, c in ipairs(CL) do
    for _, cmd in ipairs(cmds) do
      for _, sub in ipairs(subs) do
        local line = (cmd .. " " .. sub)
        runSlash(c, line)
      end
      -- one-shot lines, alias casing, no trailing text
      runSlash(c, cmd:upper())
      runSlash(c, "  " .. cmd .. "  ")
      tick2(0.2, CL)
    end
    runSlash(c, "")
    runSlash(c, nil and "" or " ")
    P(c.env.SlashCmdList.DUETFOREVER, "slash nil", nil)
  end
  setState(false, false)
  A.ns.UI.Lock()
  for _, c in ipairs(CL) do runSlash(c, "lock") end
  tick2(2, CL)
end
-- a few explicit sequences (state machines: dungeon steps, heal scale, layout mode, notify)
for _, c in ipairs(CL) do
  for _, l in ipairs({ "dungeon record", "dungeon next", "dungeon next", "dungeon back", "dungeon wing 1", "dungeon note first note",
    "dungeon list", "farm profit", "farm camps", "farm route", "farm reset", "heal auto", "heal on", "heal lock", "heal unlock", "heal scale up",
    "heal scale up", "heal scale down", "heal reset", "heal off", "explore on", "explore next", "explore list", "explore clear", "explore off",
    "book", "book alchemy", "book Elixir", "book zażółć", "book", "legacy", "legacy list", "legacy", "profcd notify on", "profcd notify off",
    "spec heal on", "spec heal off", "gamepings", "gamepings on", "gamepings off", "unlock", "lock", "unlock", "reset", "lock", "options", "minimap",
    "minimap", "journal", "journal route", "journal", "help farm", "help class", "help other", "goal Test żółć", "goals", "ok 1", "delete 1",
    "partner Julcia", "partner", "ping wait", "quests", "mode solo", "mode duet", "mode auto" }) do
    runSlash(c, l)
    tick2(0.3, CL)
  end
end
check(errCount == 0, "slash: " .. counts.commands .. " commands (" .. ncmds .. " names) without errors (" .. errCount .. ")")

-- 3a. events ------------------------------------------------------------------------------------
local function argSets(ev)
  local s = { {}, { "player" }, { "party1" }, { "target" }, { "nameplate1" }, { "player", "castguid", 774 }, { "party1", "castguid", 5185 },
    { "player", "Julcia", "castguid", 774 }, { "player", { isFullUpdate = true } }, { "party1", { addedAuras = { { name = "Rejuvenation", spellId = 774 } } } },
    { SECRET }, { SECRET, SECRET }, { SECRET, SECRET, SECRET, SECRET }, { "player", SECRET, SECRET }, { SECRET, "castguid", SECRET },
    { 1234, "Boss", 1, 5, 1 }, { 1234, "Boss" }, { "DuetForever" }, { 12345, 67890 }, { nil, nil, nil }, { true }, { false }, { -1 }, { 0 }, { 1e9 },
    { "text", "Julcia", "", "", "Julcia" }, { "You receive loot: |cffffffff|Hitem:2589:0|h[Linen Cloth]|h|r.", "", "", "", "Levv" },
    { 60 }, { 2, 3 }, { "ENCOUNTER", 1 }, { "Creature-0-1-1-1-1234-0000", "Mob" }, { 1412 }, { "Alchemy" }, { 774 }, { 1, 2, 3, 4, 5, 6, 7 } }
  return s
end
local evList, evSeen = {}, {}
for _, c in ipairs(CL) do
  for _, fr in ipairs(c.frames) do
    if fr.events then for e in pairs(fr.events) do if not evSeen[e] then evSeen[e] = true evList[#evList + 1] = e end end end
  end
end
table.sort(evList)
local EVENTS_SEEN = #evList
local function fireAll(c)
  for _, fr in ipairs(c.frames) do
    if fr.events and fr.scripts.OnEvent then
      for e in pairs(fr.events) do
        for _, a in ipairs(argSets(e)) do
          counts.events = counts.events + 1
          P(fr.scripts.OnEvent, "event " .. e, fr, e, unpack(a, 1, 8))
        end
      end
    end
  end
end
for _, combat in ipairs({ false, true }) do
  for _, secret in ipairs({ false, true }) do
    setState(combat, secret)
    for _, c in ipairs(CL) do fireAll(c) tick2(1, CL) end
  end
end
setState(false, false)
check(errCount == 0, "events: " .. counts.events .. " fired (" .. EVENTS_SEEN .. " distinct) without errors (" .. errCount .. ")")

-- 3b. OnUpdate for 60 s, in and out of combat, with the partner window and panels open
A.slash("") A.slash("") -- toggle twice -> shown
for _, c in ipairs(CL) do c.env.DuetForeverDB.shown = true end
setState(false, false)
tick2(20, CL)
setState(true, true)
tick2(20, CL)
setState(true, false)
tick2(10, CL)
setState(false, false)
tick2(10, CL)
check(errCount == 0, "60 s OnUpdate (" .. counts.ticks .. " ticks) without errors (" .. errCount .. ")")

-- 3c. addon messages --------------------------------------------------------------------------
local SAMPLES = {
  "HI^0.5.1^PALADIN^1", "HI^0.5.1^DRUID^0", "ST^40^5000^60000^0^100^200^DRUID", "PG^wait", "PG^come", "PG^sos", "PG^czekaj", "GA^777^0^Julcia^Goal text",
  "GS^777^1^Julcia^Goal text", "GD^777", "QR", "QS", "QI^101^0^Quest one^102^1^Quest two", "QE", "PO^1412^0.5^0.5", "PR^alchemy,mining",
  "EQ^1:2589,2:2589,16:2589", "AG", "RA^Hogger^elite^1412^0.4^0.4", "RA^Hogger^rare^1412^0.4^0.4", "CD^774^120", "GO^123456", "HB^Peacebloom^herb^1412^0.3^0.3",
  "HB^Copper^ore^1412^0.3^0.3", "KL^1234^1412^0.4^0.4", "RS^1234^120", "QP^1412^101:0.4:0.4,102:0.5:0.5", "DS^1^2", "DN^1:normal:2^note text",
  "SP^holy", "SP^restoration", "SP^feral", "RQ", "RK^1^1^1^2329,2330", "RK^1^1^2^2329", "RK^1^2^2^2330", "ZZ^1^2", "XX", "unknown^a^b",
}
local types = { HI = 1, ST = 1, PG = 1, GA = 1, GS = 1, GD = 1, QR = 1, QS = 1, QI = 1, QE = 1, PO = 1, PR = 1, EQ = 1, AG = 1, RA = 1, CD = 1, GO = 1,
  HB = 1, KL = 1, RS = 1, QP = 1, DS = 1, DN = 1, SP = 1, RQ = 1, RK = 1 }
for k in pairs(A.ns.handlers) do types[k] = 1 end
local seenType = {}
for _, s in ipairs(SAMPLES) do seenType[s:match("^[^%^]*")] = true end
for t in pairs(types) do if not seenType[t] then SAMPLES[#SAMPLES + 1] = t .. "^1^2^3^4^5^6" end end
local BAD = { "", string.rep("x", 300), string.rep("ż", 150), "\0\255\254\1", "-1", "nan", "inf", "-inf", "1e999", "0x10", " ", "^^^^", "|cffff0000|Hinvalid|h",
  "0", "999999999999", "0.5", "1.5", "%s%d", "a,b,c", string.rep("1,", 150), "1:1:1,2:2:2", "../../x", "true", "nil" }
local function sendMsg(c, text, chan, sender)
  counts.messages = counts.messages + 1
  P(c.fire, "msg " .. tostring(text):sub(1, 30):gsub("%c", "?"), "CHAT_MSG_ADDON", "DuetFvr", text, chan or "PARTY", sender)
end
local function fuzzClient(c, from)
  for _, s in ipairs(SAMPLES) do
    sendMsg(c, s, "PARTY", from)
    local parts = {}
    for p in (s .. "^"):gmatch("(.-)%^") do parts[#parts + 1] = p end
    -- every field replaced by every bad value
    for i = 1, math.max(#parts, 3) do
      for _, bad in ipairs(BAD) do
        local t = {}
        for j = 1, math.max(#parts, 3) do t[j] = parts[j] or "1" end
        t[i] = bad
        sendMsg(c, table.concat(t, "^"), "PARTY", from)
      end
    end
    -- all fields at once
    for _, bad in ipairs(BAD) do
      local t = { parts[1] }
      for j = 2, 8 do t[j] = bad end
      sendMsg(c, table.concat(t, "^"), "PARTY", from)
    end
    sendMsg(c, s .. string.rep("^" .. string.rep("q", 40), 8), "PARTY", from)       -- overlong (300+)
    sendMsg(c, s:sub(1, 3) .. string.rep("w", 300), "PARTY", from)
    sendMsg(c, s, "WHISPER", from) sendMsg(c, s, "GUILD", from) sendMsg(c, s, "RAID", from) sendMsg(c, s, "INSTANCE_CHAT", from)
    sendMsg(c, s, nil, from) sendMsg(c, s, "PARTY", nil) sendMsg(c, s, "PARTY", "Stranger") sendMsg(c, s, "PARTY", from .. "-Realm")
    sendMsg(c, s, "PARTY", SECRET) sendMsg(c, SECRET, "PARTY", from) sendMsg(c, nil, "PARTY", from) sendMsg(c, 123, "PARTY", from)
  end
end
for _, combat in ipairs({ false, true }) do
  for _, secret in ipairs({ false, true }) do
    setState(combat, secret)
    fuzzClient(A, "Julcia")
    fuzzClient(B, "Levv")
    tick2(2, CL)
  end
end
setState(false, false)
-- wrong prefix, plus a flood
for i = 1, 200 do P(A.fire, "msg", "CHAT_MSG_ADDON", "Other", "PG^wait", "PARTY", "Julcia") end
check(errCount == 0, "messages: " .. counts.messages .. " fuzzed without errors (" .. errCount .. ")")
tick2(10, CL)

-- 4. panels ---------------------------------------------------------------------------------------
local function clickAll(c, label)
  inSweep = true
  for _, fr in ipairs(c.frames) do
    for _, sc in ipairs({ "OnClick", "OnMouseDown", "OnMouseUp", "OnEnter", "OnLeave", "OnDragStart", "OnDragStop", "OnShow", "OnHide",
      "OnTextChanged", "OnEnterPressed", "OnEscapePressed", "OnEditFocusLost", "OnEditFocusGained", "OnValueChanged", "OnMouseWheel", "OnReceiveDrag", "OnDoubleClick" }) do
      local fn = fr.scripts[sc]
      if fn then
        counts.clicks = counts.clicks + 1
        if sc == "OnClick" then
          for _, btn in ipairs({ "LeftButton", "RightButton" }) do P(fn, "sweep " .. label .. " " .. sc, fr, btn) end
        elseif sc == "OnMouseWheel" then
          P(fn, "sweep " .. label .. " wheel", fr, 1) P(fn, "sweep " .. label .. " wheel", fr, -1)
        elseif sc == "OnTextChanged" then
          P(fn, "sweep " .. label .. " " .. sc, fr, true) P(fn, "sweep " .. label .. " " .. sc, fr, false)
        elseif sc == "OnValueChanged" then
          P(fn, "sweep " .. label .. " " .. sc, fr, 3) P(fn, "sweep " .. label .. " " .. sc, fr, SECRET)
        else
          P(fn, "sweep " .. label .. " " .. sc, fr, "LeftButton")
        end
      end
    end
  end
end
for _, combat in ipairs({ false, true }) do
  setState(combat, false)
  for _, c in ipairs(CL) do
    local ns = c.ns
    -- main panel
    c.slash("") c.slash("") c.slash("")
    P(ns.Frame.scripts.OnShow or function() end, "main OnShow", ns.Frame)
    -- journal, every tab, both ways in
    local J = ns.UI.Journal
    for _, t in ipairs(J.tabs) do
      P(J.Open, "journal open " .. t.key, t.key)
      tick2(1, CL)
      P(J.Select, "journal select", t.key)
      c.slash("journal " .. t.key)
    end
    P(J.Hide, "journal hide")
    c.slash("journal")
    -- recipe book: every profession x mode x source, search, scroll, pages, dropdowns
    local Bk = ns.Book
    c.slash("book")
    for pi = 0, #Bk.PROFS do
      if pi == 0 then P(Bk.SetProfession, "book prof 0", nil) else P(Bk.SetProfession, "book prof", Bk.PROFS[pi].key) end
      for _, mode in ipairs(Bk.MODES) do
        P(Bk.SetMode, "book mode", mode)
        for src in pairs(Bk.TYPES) do P(Bk.SetSource, "book src", src) end
        P(Bk.SetSource, "book src", nil)
        for _, q in ipairs({ "", "elixir", "żółć", "zzzzzz", "a", "|cff", "%", "(" }) do
          P(Bk.SetSearch, "book search", q) P(Bk.QueueSearch, "book qsearch", q)
        end
        P(Bk.SetSearch, "book search", "")
        for i = 1, 8 do P(Bk.Scroll, "book scroll", i % 2 == 0 and 5 or -3) P(Bk.TurnPage, "book page", i % 2 == 0 and 1 or -1) end
        P(Bk.Scroll, "book scroll", 100000) P(Bk.Scroll, "book scroll", -100000)
      end
      P(Bk.SetShowAll, "book showall", true) P(Bk.SetShowAll, "book showall", false)
    end
    for _, dd in ipairs(Bk.dropdowns or {}) do P(dd.Open, "dd open") P(dd.Update, "dd update") P(dd.Close, "dd close") end
    P(Bk.SummaryText, "book summary")
    c.slash("book Alchemy") c.slash("book zażółć") c.slash("book")
    -- legacy
    local L = ns.Legacy
    c.slash("legacy") P(L.Refresh, "legacy refresh") c.slash("legacy") P(L.Open, "legacy open")
    for _, r in ipairs(L.Rows()) do P(L.SetManual, "legacy manual", r.key, true) P(L.SetManual, "legacy manual", r.key, false) end
    -- options + minimap
    c.slash("options")
    local O = ns.Options
    if O.panel then P(O.panel.scripts.OnShow or function() end, "options OnShow", O.panel) end
    P(O.Refresh, "options refresh")
    for cmd, cb in pairs(O.checks or {}) do P(cb.scripts.OnClick, "options check " .. cmd, cb, "LeftButton") end
    if O.minimap then
      local mb = O.minimap
      for _, shift in ipairs({ false, true }) do
        c.shift = shift
        P(mb.scripts.OnClick, "minimap left", mb, "LeftButton")
        P(mb.scripts.OnClick, "minimap right", mb, "RightButton")
      end
      c.shift = false
      P(mb.scripts.OnEnter, "minimap enter", mb) P(mb.scripts.OnLeave, "minimap leave", mb)
      P(mb.scripts.OnDragStart, "minimap drag", mb)
      if mb.scripts.OnUpdate then P(mb.scripts.OnUpdate, "minimap drag update", mb, 0.05) end
      P(mb.scripts.OnDragStop, "minimap dragstop", mb)
      c.slash("minimap") c.slash("minimap")
    end
    -- layout mode
    c.slash("unlock")
    tick2(1, CL)
    for _, fr in ipairs(c.frames) do
      if fr.scripts.OnDragStart and fr.shown then P(fr.scripts.OnDragStart, "layout dragstart", fr) P(fr.scripts.OnDragStop, "layout dragstop", fr) end
    end
    c.slash("lock")
    -- every script of every frame, in/out of combat
    clickAll(c, (combat and "combat " or "") .. c.name)
    inSweep = false
    tick2(1, CL)
    -- explore + world map
    c.slash("explore on")
    for _, view in ipairs({ { 1412, 1412 }, { 1414, 1414 }, { 1411, 1411 }, { 9999, 9999 } }) do
      S.map, S.viewMap, S.mapShown = view[1], view[2], true
      S.explored = { { textureWidth = 100, textureHeight = 100, offsetX = 10, offsetY = 10 } }
      P(ns.Explore.Draw, "explore draw " .. view[1])
      tick2(3, CL)
      P(ns.Explore.Next, "explore next")
      c.slash("explore next") c.slash("explore list") c.slash("explore")
    end
    S.mapShown = false
    P(ns.Explore.Draw, "explore draw hidden")
    c.slash("explore off") tick2(1, CL)
  end
end
setState(false, false)
A.slash("lock") B.slash("lock")
check(errCount == 0, "panels: " .. counts.clicks .. " script calls without errors (" .. errCount .. ")")

-- sanity: the test really reached the code it claims to cover
check(A.ns.P.name == "Julcia" and B.ns.P.name == "Levv", "partners detected through addon messages")
check(A.ns.Book.frame ~= nil and A.ns.Legacy.frame ~= nil and A.ns.Options.panel ~= nil and A.ns.Options.minimap ~= nil and A.ns.UI.Journal.frame ~= nil, "book, legacy, options, minimap and journal frames exist")
local _, _, canvas = A.ns.Explore._pools()
check(canvas ~= nil, "explore canvas was created by the world map draw")
local nh = 0 for _ in pairs(A.ns.handlers) do nh = nh + 1 end
check(nh >= 14, "module message handlers registered (" .. nh .. ")")
check(ncmds >= 60 and EVENTS_SEEN >= 40, "command/event collection is broad (" .. ncmds .. "/" .. EVENTS_SEEN .. ")")

-- report ------------------------------------------------------------------------------------------
tick2(5, CL)
local keys = {}
for k in pairs(ERRS) do keys[#keys + 1] = k end
table.sort(keys)
for _, k in ipairs(keys) do print("ERROR x" .. ERRS[k] .. "  " .. k) end
print(string.format("SMOKE: commands=%d (%d names) events=%d (%d distinct) messages=%d script-calls=%d ticks=%d errors=%d (mock-artifact errors ignored in sweep: %d)",
  counts.commands, ncmds, counts.events, EVENTS_SEEN, counts.messages, counts.clicks, counts.ticks, errCount, mockArtifacts))
check(errCount == 0, "zero errors in total")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = mainFile, DIRFILE = mainFile, EXTRA = EXTRA_FILES }, { __index = _G }))
chunk()
