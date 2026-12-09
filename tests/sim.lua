local SRC = arg[1]
local now = 1000
local clients = {}
local function newFrameFactory(env)
  local frames = {}
  local function mk(name)
    local f = { scripts = {}, shown = true, attrs = {}, events = {}, text = "" }
    local mt = { __index = function(t, k)
      return function(self, ...)
        if k == "SetScript" then local a, b = ... ; self.scripts[a] = b
        elseif k == "GetScript" then return self.scripts[(...)]
        elseif k == "Show" then self.shown = true
        elseif k == "Hide" then self.shown = false
        elseif k == "IsShown" then return self.shown
        elseif k == "SetShown" then self.shown = not not (...)
        elseif k == "RegisterEvent" then self.events[(...)] = true
        elseif k == "SetText" then self.text = (...)
        elseif k == "GetText" then return self.text
        elseif k == "SetAttribute" then local a, b = ... ; self.attrs[a] = b
        elseif k == "CreateFontString" or k == "CreateTexture" then return mk()
        elseif k == "GetFontString" then return mk()
        elseif k == "GetStringHeight" then return 12
        elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 0, 0
        elseif k == "GetTop" then return nil
        end
      end
    end }
    setmetatable(f, mt)
    frames[#frames + 1] = f
    if name then env[name] = f end
    return f
  end
  return mk, frames
end

local function newClient(name, class, quests)
  local env = setmetatable({}, { __index = _G })
  local c = { env = env, name = name, chat = {}, sent = 0, partyOf = nil, quests = quests or {} }
  local mk, frames = newFrameFactory(env)
  c.frames = frames
  env.CreateFrame = function(_, n) return mk(n) end
  env.UIParent = mk(); env.GameTooltip = mk(); env.UIErrorsFrame = mk(); env.RaidWarningFrame = mk()
  env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) c.chat[#c.chat + 1] = m end }
  env.RaidNotice_AddMessage = function(_, m) c.chat[#c.chat + 1] = "BIG:" .. m end
  env.UnitName = function(u)
    if u == "player" then return name end
    if u == "party1" and c.partner then return c.partner.name end
  end
  env.UnitClass = function(u)
    if u == "player" then return class, class end
    if u == "party1" and c.partner then return c.partner.class, c.partner.class end
  end
  c.class = class
  env.UnitExists = function(u) return u == "player" or (u == "party1" and c.partner ~= nil) end
  env.UnitIsUnit = function(a, b) return a == b end
  env.IsInGroup = function() return c.partner ~= nil end
  env.IsInRaid = function() return false end
  env.GetNumSubgroupMembers = function() return c.partner and 1 or 0 end
  env.GetNumGroupMembers = function() return c.partner and 2 or 0 end
  env.InCombatLockdown = function() return false end
  env.UnitAffectingCombat = function() return false end
  env.GetTime = function() return now end
  env.time = function() return math.floor(now) + 1700000000 end
  env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  env.Ambiguate = function(s) return s end
  env.C_Timer = { After = function(d, f) c.timers = c.timers or {}; table.insert(c.timers, { at = now + d, f = f }) end }
  env.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() end,
    SendAddonMessage = function(prefix, msg, chan)
      assert(#msg <= 255, "too long")
      c.sent = c.sent + 1
      if c.partner then table.insert(c.partner.inbox, { prefix, msg, chan, name }) end
      return 0
    end }
  c.inbox = {}
  env.Enum = { PowerType = { Mana = 0 }, SendAddonMessageResult = { AddonMessageThrottle = 3, ChannelThrottle = 8, AddOnMessageLockdown = 11 } }
  env.RAID_CLASS_COLORS = { PALADIN = { colorStr = "fff58cba" }, DRUID = { colorStr = "ffff7d0a" } }
  env.UnitLevel = function() return 40 end
  env.UnitXP = function() return 5000 end
  env.UnitXPMax = function() return 60000 end
  env.UnitPower = function() return 100 end
  env.UnitPowerMax = function() return 200 end
  env.UnitHealth = function() return 100 end
  env.UnitHealthMax = function() return 200 end
  env.UnitPowerType = function() return 0 end
  env.UnitInRange = function() return true end
  env.UnitIsConnected = function() return true end
  env.UnitIsDeadOrGhost = function() return false end
  env.UnitIsDead = function() return false end
  env.UnitCanAttack = function() return false end
  env.UnitIsPlayer = function() return true end
  env.UnitIsFriend = function() return true end
  env.UnitGUID = function() return "g" end
  env.IsPlayerSpell = function() return false end
  env.C_Spell = { GetSpellName = function(id) return "Spell" .. id end, GetSpellTexture = function() return 1 end }
  env.C_UnitAuras = { GetAuraDataByIndex = function() return nil end }
  env.C_QuestLog = {
    GetNumQuestLogEntries = function() return #c.quests end,
    GetInfo = function(i) return c.quests[i] end,
    IsComplete = function(id) return id % 2 == 0 end,
    IsQuestFlaggedCompleted = function() return false end }
  env.SlashCmdList = {}
  env.IsShiftKeyDown = function() return false end
  local chunk = assert(loadfile(SRC))
  setfenv(chunk, env)
  chunk("DuetForever")
  c.E = nil
  for _, f in ipairs(frames) do if f.events and f.events.CHAT_MSG_ADDON then c.E = f end end
  c.fire = function(ev, ...) c.E.scripts.OnEvent(c.E, ev, ...) end
  c.slash = function(s) env.SlashCmdList.DUETFOREVER(s) end
  c.fire("ADDON_LOADED", "DuetForever")
  return c
end

local function tick(dt, cs)
  local steps = math.floor(dt / 0.05)
  for _ = 1, steps do
    now = now + 0.05
    for _, c in ipairs(cs) do
      for _, f in ipairs(c.frames) do if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.05) end end
      if c.timers then
        local due = {}
        for i = #c.timers, 1, -1 do if c.timers[i].at <= now then table.insert(due, table.remove(c.timers, i)) end end
        for _, t in ipairs(due) do t.f() end
      end
      while #c.inbox > 0 do local m = table.remove(c.inbox, 1); c.fire("CHAT_MSG_ADDON", unpack(m)) end
    end
  end
end

local function has(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function check(cond, msg) print((cond and "PASS " or "FAIL ") .. msg) if not cond then FAILED = true end end

-- quests: many with long titles
local qa, qb = {}, {}
for i = 1, 20 do qa[#qa + 1] = { questID = 100 + i, title = "Zadanie żółwia numer " .. i .. string.rep("ą", 10) } end
for i = 10, 25 do qb[#qb + 1] = { questID = 100 + i, title = "Quest " .. i } end
local A = newClient("Levv", "PALADIN", qa)
local B = newClient("Julcia", "DRUID", qb)
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(20, { A, B })
check(A.env.DuetForeverDB.partner == nil, "auto partner not saved to SavedVariables")
check(has(A, "Session partner: Julcia"), "A detected Julcia for session")

A.slash("goal Zrobić Deadmines żółć")
A.slash("cel Second goal")
tick(10, { A, B })
local cnt = 0 for _, g in pairs(B.env.DuetForeverDB.goals) do if not g.deleted then cnt = cnt + 1 end end
check(cnt == 2, "B received 2 goals (" .. cnt .. ")")

-- partner offline: B leaves, A deletes goal 1 and marks goal 2 done
A.partner, B.partner = nil, nil
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
A.slash("delete 1")
A.slash("ok 1")
tick(5, { A, B })
-- regroup: B still has old goal + undone state, syncs
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
tick(30, { A, B })
local live, done = 0, nil
for _, g in pairs(A.env.DuetForeverDB.goals) do if not g.deleted then live = live + 1 done = g.done end end
check(live == 1, "deleted goal not resurrected on A (live=" .. live .. ")")
check(done == true, "done state on A kept after sync")
live, done = 0, nil
for _, g in pairs(B.env.DuetForeverDB.goals) do if not g.deleted then live = live + 1 done = g.done end end
check(live == 1, "B got tombstone (live=" .. live .. ")")
check(done == true, "B merged done=true")

-- quest diff
A.chat = {}
local sentBefore = B.sent
A.slash("quests")
tick(30, { A, B })
check(has(A, "Common quests: 11"), "quest diff shows 11 common")
check(B.sent - sentBefore <= 8, "quest reply packed (" .. (B.sent - sentBefore) .. " msgs)")

-- throttle: count sends per 10s window never above ~10
-- spam pings
local s0 = A.sent
for i = 1, 30 do A.slash("ping czekaj") end -- old Polish kind still accepted
tick(3, { A, B })
check(A.sent - s0 <= 9, "burst limited (" .. (A.sent - s0) .. " in 3s)")
tick(40, { A, B })
B.chat = {}
A.slash("ping wait") tick(3, { A, B })
check(has(B, "BIG:Levv: WAIT!"), "English ping kind shown")
B.chat = {}
A.slash("ping gotowe") tick(3, { A, B })
check(has(B, "BIG:Levv: READY"), "old Polish ping alias maps to ready")
B.chat = {}
B.fire("CHAT_MSG_ADDON", "DuetFvr", "PG^chodz", "PARTY", "Levv")
check(has(B, "BIG:Levv: Come to me!"), "old Polish PG kind received")
tick(40, { A, B })
-- malformed messages must not error
local ok, err = pcall(function()
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "QI", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "QS", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "QI^abc^1^x^5", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GA", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GA^../x^1^a^b", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GD", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "ST^x^y", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GA^123^1^x^hi", "WHISPER", "Obcy")
end)
check(ok, "malformed messages handled " .. tostring(err))
check(B.env.DuetForeverDB.goals["123"] == nil, "whisper from stranger ignored")
-- a flood of new goal ids / tombstones from the peer must not grow SavedVariables without bound
for i = 1, 300 do
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GA^" .. (9000 + i) .. "^0^Levv^spam", "PARTY", "Levv")
  B.fire("CHAT_MSG_ADDON", "DuetFvr", "GD^" .. (19000 + i), "PARTY", "Levv")
end
local total = 0 for _ in pairs(B.env.DuetForeverDB.goals) do total = total + 1 end
check(total <= 200, "goal store bounded under flood (" .. total .. ")")

-- partner case-insensitive
A.slash("partner julcia")
check(A.env.DuetForeverDB.partner == "Julcia", "partner name normalized")
-- render
A.env.DuetForeverDB.shown = true
for _, f in ipairs(A.frames) do end
-- UTF-8 cut
for _, g in pairs(B.env.DuetForeverDB.goals) do if g.text then check(g.text:find("[\192-\255]$") == nil, "no dangling utf8 lead in goal") end end
if FAILED then os.exit(1) end
