-- Duet Forever 0.3 (prototype)
-- Addon for a two-player team in WoW Forever (client 1.60.x, interface 16001).
-- Rule: anything that reads auras is done OUT of combat (in combat auras are "secret"),
-- and HP/mana bars get their values without any arithmetic on them (secret values may be passed to a StatusBar).

local ADDON, ns = ...
ns = ns or {}
ns.handlers, ns.slash, ns.help, ns.onLoad = {}, {}, {}, {}
-- Safe calls: an error in one function must not break the game or spam the error popup.
-- Each distinct error is printed once in chat so it can be reported.
local reportedErrors, errorCount = {}, 0
function ns.Safe(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      err = tostring(err)
      if not reportedErrors[err] and errorCount < 5 then
        reportedErrors[err] = true
        errorCount = errorCount + 1
        DEFAULT_CHAT_FRAME:AddMessage("|cffff5050Duet error (please report):|r " .. err)
      end
    end
  end
end
-- Result of a game function, or nil when it is "secret" (in combat/instance) or the call failed
function ns.Flag(fn, ...)
  local ok, v = pcall(fn, ...)
  if not ok or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end
local PREFIX = "DuetFvr"
local VERSION = "0.5.4"

local DB                       -- SavedVariables (account)
local CDB                      -- SavedVariablesPerCharacter (character profile)
local P = { quests = {} }      -- partner state from addon messages (this session only)
local myName = UnitName("player")
local _, myClass = UnitClass("player")

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------
local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function Num(v) if IsSecret(v) or v == nil then return nil end return tonumber(v) end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffDuet:|r " .. msg) end
local function InCombat() return InCombatLockdown() or UnitAffectingCombat("player") end
local function Clean(s) return (tostring(s or ""):gsub("[|%^\r\n%z]", "")) end
-- truncates to n bytes without splitting UTF-8 characters (accented letters, quest titles)
local function Utf8Cut(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if b and b >= 0x80 and b < 0xC0 then i = i - 1 else break end
  end
  return s:sub(1, i)
end
-- name comparison: ignores realm and letter case ("julcia" == "Julcia-Realm")
local FOLD = { ["Ą"] = "ą", ["Ć"] = "ć", ["Ę"] = "ę", ["Ł"] = "ł", ["Ń"] = "ń", ["Ó"] = "ó", ["Ś"] = "ś", ["Ź"] = "ź", ["Ż"] = "ż" }
local function NameKey(n)
  if IsSecret(n) or n == nil then return nil end
  n = tostring(n):match("^[^%-]+") or ""
  if n == "" then return nil end
  n = n:gsub("[\195\196\197][\128-\191]", function(ch) return FOLD[ch] or ch end)
  return n:lower()
end
local function SameName(a, b) local ka = NameKey(a) return ka ~= nil and ka == NameKey(b) end
local function Split(s)
  local t = {}
  for part in (s .. "^"):gmatch("(.-)%^") do t[#t + 1] = part end
  return t
end

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function Knows(id)
  local f = IsPlayerSpell or IsSpellKnown
  if not f then return false end
  local ok, res = pcall(f, id)
  return ok and res == true
end

local function Sound(kit)
  if DB and DB.sound and PlaySound then pcall(PlaySound, kit or (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

local function BigText(msg)
  if RaidNotice_AddMessage and RaidWarningFrame then
    RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.5, b = 0 })
  else
    UIErrorsFrame:AddMessage(msg, 1, 0.5, 0)
  end
end

---------------------------------------------------------------------------
-- Spells (names are resolved from IDs, so they work in any client language)
---------------------------------------------------------------------------
local SPELLS = {
  blessing = { 19740, 19742, 20217, 1038, 19977, 20911, 25782, 25894, 25898, 25895, 25890, 25899 },
  wild     = { 1126, 21849 },
  seal     = { 21084, 21082, 20375, 20164, 20165, 20166 },
  prowl    = { 5215 },
  aura     = { 465, 7294, 19746, 19876, 19888, 19891, 20218 },
  thorns   = { 467 },
  omen     = { 16864 },
}
local NAMES, IDS = {}, {}
local function BuildSpellNames()
  for group, list in pairs(SPELLS) do
    NAMES[group], IDS[group] = {}, {}
    for _, id in ipairs(list) do
      IDS[group][id] = true
      local n = SpellName(id)
      if n then NAMES[group][n] = true end
    end
  end
  -- every seal (also new Forever seals like Seal of Fury and any rank) starts with the same words:
  -- take the common prefix of two seal names in the client language, e.g. "Seal of "
  local a, b = SpellName(20375), SpellName(20166)
  NAMES.sealPrefix = nil
  if a and b and not IsSecret(a) and not IsSecret(b) then
    local i = 1
    while i <= #a and a:sub(i, i) == b:sub(i, i) do i = i + 1 end
    local pre = a:sub(1, i - 1):match("^(.*%s)") -- cut back to the last space
    if pre and #pre >= 3 then NAMES.sealPrefix = pre end
  end
end
-- is this aura/spell name a seal? (exact known names or the shared "Seal of " prefix)
local function IsSealName(n)
  if not n or IsSecret(n) or type(n) ~= "string" then return false end
  if NAMES.seal and NAMES.seal[n] then return true end
  local pre = NAMES.sealPrefix
  return pre ~= nil and n:sub(1, #pre) == pre
end

-- true/false when known, nil when it cannot be checked (combat, no unit)
local function HasAura(unit, group)
  if not unit or not UnitExists(unit) or InCombat() then return nil end
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) or not NAMES[group] then return nil end
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok then return nil end
    if not aura then break end
    if IsSecret(aura.name) or IsSecret(aura.spellId) then return nil end
    if NAMES[group][aura.name] or IDS[group][aura.spellId] or (group == "seal" and IsSealName(aura.name)) then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Partner
-- DB.partner = partner set manually (/duet partner), shared by the whole account.
-- P.name     = partner detected automatically this session (not saved).
---------------------------------------------------------------------------
local function GroupUnits()
  local list = {}
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
  else
    for i = 1, GetNumSubgroupMembers() do list[#list + 1] = "party" .. i end
  end
  return list
end

local function UnitByName(name)
  if not name or not IsInGroup() then return nil end
  for _, u in ipairs(GroupUnits()) do
    if UnitExists(u) and not UnitIsUnit(u, "player") and SameName(UnitName(u), name) then return u end
  end
end

local function PartnerUnit()
  if not IsInGroup() then return nil end
  local wanted = DB.partner or P.name
  if wanted then return UnitByName(wanted) end
  -- nobody has answered yet: in a party (not a raid) take the first member
  if not IsInRaid() and UnitExists("party1") then return "party1" end
end

local function PartnerName()
  local u = PartnerUnit()
  local un = u and UnitName(u)
  if IsSecret(un) then un = nil end -- a secret name cannot be concatenated
  return DB.partner or P.name or un or "partner"
end

---------------------------------------------------------------------------
-- Communication (addon messages)
-- Server limit: ~10 messages per prefix, refilling 1/s. We stay below it,
-- check the send result and pause the queue when the client blocks addon chat
-- (encounter / 1.60.x restrictions).
---------------------------------------------------------------------------
local queue = {}
local tokens, TOKENS_MAX, lastRefill = 6, 6, 0
local R = Enum and Enum.SendAddonMessageResult

local function ChatLocked()
  local CR = C_RestrictedActions
  local T = Enum and Enum.AddOnRestrictionType
  if not (CR and CR.IsAddOnRestrictionActive and T) then return false end
  for _, k in ipairs({ "Chat", "Encounter" }) do
    if T[k] then
      local ok, active = pcall(CR.IsAddOnRestrictionActive, T[k])
      if ok and active then return true end
    end
  end
  return false
end

local function GroupChannel()
  if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
     and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
    return "INSTANCE_CHAT"
  end
  return IsInRaid() and "RAID" or "PARTY"
end

-- returns true when the message can be removed from the queue (sent, or not worth retrying)
local function RawSend(msg)
  if not IsInGroup() then return true end
  local ok, res = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, GroupChannel())
  if not ok then return true end
  if R and (res == R.AddonMessageThrottle or res == R.ChannelThrottle or res == R.AddOnMessageLockdown) then
    return false
  end
  return true
end

local pumpFrame = CreateFrame("Frame")
pumpFrame:Hide()
pumpFrame:SetScript("OnUpdate", function(self)
  if #queue == 0 then self:Hide() return end
  local now = GetTime()
  tokens = math.min(TOKENS_MAX, tokens + (now - lastRefill))
  lastRefill = now
  if tokens < 1 or ChatLocked() then return end
  if not IsInGroup() then wipe(queue) self:Hide() return end
  if RawSend(queue[1]) then
    table.remove(queue, 1)
    tokens = tokens - 1
  else
    tokens = 0 -- server/client said "too fast" or locked: wait
  end
end)

-- messages that can be dropped on congestion (they will arrive with the next sync anyway)
local DROPPABLE = { GS = true, GD = true, ST = true, PO = true, MM = true }
-- msg must already be sanitized (fields via Clean, separator "^"); front = push to the head of the queue
local function Enqueue(msg, front)
  if not IsInGroup() then return end
  msg = Utf8Cut(msg, 250)
  local kind = msg:match("^[^%^]*")
  for i, m in ipairs(queue) do
    if m == msg then return end                                 -- same message already waiting
    if kind == "ST" and m:match("^ST%^") then queue[i] = msg return end -- pending status: keep only the newest
    if kind == "PO" and m:match("^PO%^") then queue[i] = msg return end -- position: keep only the newest
    if kind == "MM" and m:match("^MM%^") then queue[i] = msg return end -- earnings: keep only the newest
  end
  if #queue >= 80 then                                          -- safety valve: drop the oldest "droppable"
    for i, m in ipairs(queue) do
      if DROPPABLE[m:match("^[^%^]*")] then table.remove(queue, i) break end
    end
    if #queue >= 80 then return end                             -- still full: do not grow without bound
  end
  if front then table.insert(queue, 1, msg) else queue[#queue + 1] = msg end
  if not pumpFrame:IsShown() then lastRefill = GetTime() pumpFrame:Show() end
end
local function Send(...)
  local parts = { ... }
  for i = 1, select("#", ...) do parts[i] = Clean(parts[i]) end
  Enqueue(table.concat(parts, "^"))
end

---------------------------------------------------------------------------
-- Status (XP, level, mana also in druid form)
---------------------------------------------------------------------------
local lastStatus, lastStatusAt = nil, 0
local function SendStatus(force)
  if not IsInGroup() then return end
  local manaType = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
  local mana, manaMax = Num(UnitPower("player", manaType)), Num(UnitPowerMax("player", manaType))
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  local rested = GetXPExhaustion and GetXPExhaustion()
  -- something is "secret" (combat): do not send zeros, the partner keeps the last status; we send after combat
  if not mana or not manaMax or not xp or not xpMax or IsSecret(rested) then return end
  local fields = { "ST", UnitLevel("player"), xp, xpMax, Num(rested) or 0, mana, manaMax, myClass }
  for i = 1, #fields do fields[i] = Clean(fields[i]) end
  local st = table.concat(fields, "^")
  -- when unchanged, send at most once a minute (saves the message budget)
  if not force and st == lastStatus and GetTime() - lastStatusAt < 60 then return end
  lastStatus, lastStatusAt = st, GetTime()
  Enqueue(st)
end

---------------------------------------------------------------------------
-- Pings
---------------------------------------------------------------------------
local PINGS = {
  wait   = "WAIT!",
  ready  = "READY, let's go!",
  mana   = "I need mana / drinking",
  come   = "Come to me!",
  pull   = "PULLING!",
  innervate = "Innervate please!",
  sos    = "HELP!!!",
}
-- old (v0.3.x, Polish) ping kinds map to the English ones; accepted on receive and in /duet ping
ns.PingAlias = { czekaj = "wait", gotowe = "ready", chodz = "come" }
-- on the wire these three keep their old names, so a v0.3.x partner still shows them (new clients map them back)
ns.PingWire = { wait = "czekaj", ready = "gotowe", come = "chodz" }
local lastPingShown = {}
local function ShowPing(from, kind)
  kind = ns.PingAlias[kind] or kind
  local txt = PINGS[kind]
  if not txt then return end
  if kind == "sos" then
    -- red, louder alarm
    if RaidNotice_AddMessage and RaidWarningFrame then
      RaidNotice_AddMessage(RaidWarningFrame, "|cffff2020" .. from .. ": " .. txt .. "|r", { r = 1, g = 0.1, b = 0.1 })
    else
      BigText(from .. ": " .. txt)
    end
    Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
    Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3)
    Print("|cffff2020" .. from .. " is calling for help!|r")
    return
  end
  BigText(from .. ": " .. txt)
  Sound()
end
local lastPingFeedback, whisperHinted = 0, false
-- fallback for a partner without the addon (or blocked addon chat): whisper, else party chat
local function PingWhisper(kind)
  local who = P.name or DB.partner
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not send then return false end
  local text = "[Duet] " .. PINGS[kind]
  local ok = pcall(send, text, who and "WHISPER" or "PARTY", nil, who)
  if ok and not whisperHinted then
    whisperHinted = true
    Print("Your partner has no Duet Forever (or addon chat is blocked): pings go as a chat whisper instead.")
  end
  return ok
end
local function Ping(kind)
  kind = ns.PingAlias[kind] or kind
  if not PINGS[kind] then Print("Unknown ping. Available: wait, ready, mana, come, pull, innervate, sos") return end
  if not IsInGroup() then
    ShowPing("(test, no party) " .. myName, kind)
    return
  end
  Enqueue("PG^" .. Clean(ns.PingWire[kind] or kind), true)                          -- pings jump the queue
  if not P.version or ChatLocked() then PingWhisper(kind) end                         -- no addon answer: whisper too
  -- feedback for the sender
  local who = (P.name or DB.partner or "partner")
  UIErrorsFrame:AddMessage("Sent to " .. who .. ": " .. PINGS[kind], 0.4, 0.8, 1)
  if not P.version and GetTime() - lastPingFeedback > 20 then
    lastPingFeedback = GetTime()
    Print("|cffff8800" .. who .. " is not answering from Duet Forever. The ping only arrives if they have the addon installed and enabled (and you are in a party).|r")
  end
end

---------------------------------------------------------------------------
-- Shared goals
-- A deleted goal stays as a "tombstone" (deleted = time), so that a sync
-- from a partner who was offline does not bring it back.
---------------------------------------------------------------------------
local TOMBSTONE_DAYS = 30
-- a partner on 0.2.0 knows neither GS nor packed QI: then we speak the old way
local function PeerIsNew()
  local maj, min, pat = tostring(P.version or ""):match("^(%d+)%.(%d+)%.(%d+)")
  if not maj then return false end
  maj, min, pat = tonumber(maj), tonumber(min), tonumber(pat)
  return maj > 0 or min > 2 or (min == 2 and pat >= 1)
end
local function SortedGoals()
  local list = {}
  for id, g in pairs(DB.goals) do
    if not g.deleted then g.id = id list[#list + 1] = g end
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end
local RefreshUI -- forward declaration
local dirty = true
local function MarkDirty() dirty = true end

local function ValidGoalId(id) return type(id) == "string" and id:match("^%d+$") and #id <= 16 end
-- a peer may only add new goal ids (or tombstones) while the store is below this size (SavedVariables bound)
local function GoalRoom() local n = 0 for _ in pairs(DB.goals) do n = n + 1 end return n < 200 end

local function AddGoal(text)
  text = Utf8Cut(Clean(text), 180)
  if text == "" then Print("Enter the goal text, e.g. /duet goal Clear Deadmines") return end
  local id = string.format("%d%03d", time(), math.random(0, 999))
  DB.goals[id] = { text = text, done = false, by = myName }
  Send("GA", id, 0, myName, text)
  Print("Goal added: " .. text)
  MarkDirty()
end
local function ToggleGoal(n)
  local g = SortedGoals()[tonumber(n or 0) or 0]
  if not g then Print("No goal with number " .. tostring(n)) return end
  g.done = not g.done
  Send("GA", g.id, g.done and 1 or 0, g.by or myName, g.text)
  Print((g.done and "Done: " or "To do again: ") .. g.text)
  MarkDirty()
end
local function DeleteGoal(n)
  local g = SortedGoals()[tonumber(n or 0) or 0]
  if not g then Print("No goal with number " .. tostring(n)) return end
  DB.goals[g.id] = { deleted = time() }
  Send("GD", g.id)
  Print("Goal deleted: " .. g.text)
  MarkDirty()
end
local function ListGoals()
  local list = SortedGoals()
  if #list == 0 then Print("No shared goals. Add one: /duet goal <text>") return end
  for i, g in ipairs(list) do
    Print(string.format("%d. %s%s |cff888888(%s)|r", i, g.done and "|cff00ff00[x]|r " or "[ ] ", g.text, g.by or "?"))
  end
end
-- GS = sync (merge: "done" wins), GA = explicit change (overwrites)
local function SyncGoals()
  local cmd = PeerIsNew() and "GS" or "GA"
  for id, g in pairs(DB.goals) do
    if g.deleted then Send("GD", id)
    else Send(cmd, id, g.done and 1 or 0, g.by or myName, g.text) end
  end
end
local function PruneTombstones()
  local limit = time() - TOMBSTONE_DAYS * 86400
  for id, g in pairs(DB.goals) do
    if type(g) ~= "table" or not ValidGoalId(id) then DB.goals[id] = nil
    elseif g.deleted and g.deleted < limit then DB.goals[id] = nil end
  end
end

---------------------------------------------------------------------------
-- Quest comparison (who is missing what) - does not duplicate Questie
---------------------------------------------------------------------------
local questCache
local function MyQuests()
  if questCache then return questCache end
  local t = {}
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
    for i = 1, (C_QuestLog.GetNumQuestLogEntries()) do
      local info = C_QuestLog.GetInfo(i)
      if info and not info.isHeader and info.questID and info.questID > 0 then
        local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID)
        t[info.questID] = { title = info.title or ("#" .. info.questID), done = done and true or false }
      end
    end
  elseif GetNumQuestLogEntries then
    for i = 1, (GetNumQuestLogEntries()) do
      local title, _, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
      if title and not isHeader and questID and questID > 0 then
        t[questID] = { title = title, done = isComplete == 1 or isComplete == true }
      end
    end
  end
  questCache = t
  return t
end

-- QI carries several quests at once: QI^id^done^title^id^done^title...
-- (a single triple is compatible with 0.2.0)
local lastQuestReply, questReplyPending = -100, false
local function SendQuests()
  if questReplyPending then return end
  local wait = 10 - (GetTime() - lastQuestReply)
  if wait > 0 then                       -- too often: reply later, but do reply
    questReplyPending = true
    C_Timer.After(wait, function() questReplyPending = false SendQuests() end)
    return
  end
  lastQuestReply = GetTime()
  Send("QS")
  local packed = PeerIsNew()
  local buf, len = {}, 2
  for id, q in pairs(MyQuests()) do
    local entry = id .. "^" .. (q.done and 1 or 0) .. "^" .. Utf8Cut(Clean(q.title), 80)
    if (not packed or len + #entry + 1 > 245) and #buf > 0 then
      Enqueue("QI^" .. table.concat(buf, "^"))
      buf, len = {}, 2
    end
    buf[#buf + 1] = entry
    len = len + #entry + 1
  end
  if #buf > 0 then Enqueue("QI^" .. table.concat(buf, "^")) end
  Send("QE")
end

local wantDiff = false   -- time of the request (GetTime) or false
local function IsDoneByMe(id)
  local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
  return f and f(id) or false
end
local function ShowDiff()
  local mine, theirs, name = MyQuests(), P.quests, PartnerName()
  local onlyMe, onlyThem, both = {}, {}, 0
  for id, q in pairs(mine) do if theirs[id] then both = both + 1 else onlyMe[#onlyMe + 1] = q.title end end
  for id, q in pairs(theirs) do
    if not mine[id] then
      onlyThem[#onlyThem + 1] = q.title .. (IsDoneByMe(id) and " |cff888888(you already did it)|r" or "")
    end
  end
  Print(string.format("Common quests: %d", both))
  Print("|cffffd100Only you have|r (" .. #onlyMe .. "): " .. (#onlyMe > 0 and table.concat(onlyMe, ", ") or "-"))
  Print("|cffffd100Only " .. name .. " has|r (" .. #onlyThem .. "): " .. (#onlyThem > 0 and table.concat(onlyThem, ", ") or "-"))
  local ready = {}
  for _, q in pairs(theirs) do if q.done then ready[#ready + 1] = q.title end end
  if #ready > 0 then Print(name .. " has ready to turn in: " .. table.concat(ready, ", ")) end
end
local function RequestDiff()
  if not IsInGroup() then Print("You must be in a party with your partner.") return end
  if ChatLocked() then Print("Addon chat is blocked right now (boss fight). Try after combat.") return end
  local my = GetTime()
  wantDiff = my
  Enqueue("QR", true)
  Print("Asking " .. PartnerName() .. " for their quest list...")
  C_Timer.After(45, function()
    if wantDiff == my then
      Print(PartnerName() .. " has not answered yet. I will show the result when it arrives (do they have Duet Forever enabled?).")
    end
  end)
end

---------------------------------------------------------------------------
-- Receiving messages (everything from the partner is treated as untrusted data)
---------------------------------------------------------------------------
local VALID_CHAN = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
local lastHelloReply, helloReplyPending = -100, false

local function NumIn(v, lo, hi)
  v = tonumber(v)
  if not v or v ~= v or v < lo or v > hi then return nil end
  return v
end

local function ResetPartnerState()
  wipe(P) P.quests = {}           -- wipe in place: modules hold ns.P
  wantDiff = false
end

local function OnAddonMessage(prefix, text, channel, sender)
  if prefix ~= PREFIX or IsSecret(text) or IsSecret(sender) or not VALID_CHAN[channel] then return end
  if type(text) ~= "string" or type(sender) ~= "string" then return end
  local name = Ambiguate(sender, "none")
  if SameName(name, myName) then return end
  if not UnitByName(name) then return end                       -- only someone from our group
  if DB.partner and not SameName(name, DB.partner) then return end
  if not DB.partner then
    if P.name and not SameName(P.name, name) and UnitByName(P.name) then return end -- we already have a partner this session
    if not SameName(P.name, name) then
      if P.name then ResetPartnerState() end -- partner changed; the first detection does not cancel a pending /duet quests request
      P.name = name
      Print("Session partner: " .. name .. " (permanent: /duet partner " .. name .. ")")
    end
  end
  local a = Split(text)
  for i = 1, #a do a[i] = Clean(a[i]) end
  local cmd = a[1]
  P.lastSeen = GetTime()

  if cmd == "HI" then
    P.version = Utf8Cut(a[2] or "", 12)
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[a[3] or ""] then P.class = a[3] end
    if a[4] == "1" and not helloReplyPending then
      local function Reply()
        helloReplyPending = false
        lastHelloReply = GetTime()
        Send("HI", VERSION, myClass, "0") SendStatus(true) SyncGoals()
        if ns.Spec then ns.Spec.SendMine() end
      end
      local wait = 10 - (GetTime() - lastHelloReply)
      if wait > 0 then helloReplyPending = true C_Timer.After(wait, Reply) else Reply() end
    end
  elseif cmd == "ST" then
    P.level, P.xp, P.xpMax = NumIn(a[2], 1, 100), NumIn(a[3], 0, 1e9), NumIn(a[4], 1, 1e9)
    P.rested = NumIn(a[5], 0, 1e9)
    P.mana, P.manaMax = NumIn(a[6], 0, 1e7), NumIn(a[7], 1, 1e7)
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[a[8] or ""] then P.class = a[8] end
  elseif cmd == "PO" then
    P.posMap, P.posX, P.posY, P.posAt = NumIn(a[2], 1, 1e6), NumIn(a[3], 0, 1), NumIn(a[4], 0, 1), GetTime()
  elseif cmd == "PG" then
    local kind = a[2] or ""
    kind = ns.PingAlias[kind] or kind
    if PINGS[kind] and GetTime() - (lastPingShown[kind] or 0) >= 1.5 then
      lastPingShown[kind] = GetTime()
      ShowPing(name, kind)
    end
  elseif cmd == "GA" or cmd == "GS" then
    local id = a[2]
    if not ValidGoalId(id) then return end
    local gtext = Utf8Cut(table.concat(a, " ", 5), 180)
    if gtext == "" then return end
    local g = DB.goals[id]
    if g and g.deleted then return end              -- deleted on our side: do not resurrect
    if not g and not GoalRoom() then return end
    local done = a[3] == "1"
    if cmd == "GS" and g then done = g.done or done end
    DB.goals[id] = { done = done, by = Utf8Cut(a[4] or "?", 24), text = gtext }
    MarkDirty()
  elseif cmd == "GD" then
    if ValidGoalId(a[2]) and (DB.goals[a[2]] or GoalRoom()) then DB.goals[a[2]] = { deleted = time() } MarkDirty() end
  elseif cmd == "QR" then
    SendQuests()
  elseif cmd == "QS" then
    P.incoming, P.incomingCount = {}, 0
  elseif cmd == "QI" and P.incoming then
    for i = 2, #a - 2, 3 do
      local qid = NumIn(a[i], 1, 1e7)
      if qid and P.incomingCount < 50 and a[i + 2] ~= "" then
        P.incoming[qid] = { done = a[i + 1] == "1", title = Utf8Cut(a[i + 2], 80) }
        P.incomingCount = P.incomingCount + 1
      end
    end
  elseif cmd == "QE" and P.incoming then
    P.quests, P.incoming = P.incoming, nil
    if wantDiff and GetTime() - wantDiff < 180 then ShowDiff() end
    wantDiff = false
  elseif ns.handlers[cmd] then
    pcall(ns.handlers[cmd], a, name)
  end
  MarkDirty()
end

---------------------------------------------------------------------------
-- Solo: character profile (paladin / druid) + session stats
---------------------------------------------------------------------------
local XPS = { gained = 0 }
local function TrackXP()
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  if not xp or not xpMax or xpMax <= 0 then return end   -- can be 0/0 at login
  if XPS.last then
    local gain = xp - XPS.last
    if gain < 0 then gain = (XPS.lastMax or 0) - XPS.last + xp end -- level up
    if gain > 0 then
      XPS.gained = XPS.gained + gain
      XPS.start = XPS.start or GetTime()
    end
  end
  XPS.last, XPS.lastMax = xp, xpMax
end

local function XpRateText()
  if not XPS.start or XPS.gained <= 0 or UnitLevel("player") >= 60 then return nil end
  local secs = GetTime() - XPS.start
  if secs < 120 then return "XP/h: collecting data..." end
  local perHour = XPS.gained / secs * 3600
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  local eta = ""
  if xp and xpMax and perHour > 0 then
    local mins = math.ceil((xpMax - xp) / perHour * 60)
    eta = mins >= 60 and string.format(", level in ~%dh %02dmin", math.floor(mins / 60), mins % 60)
                     or string.format(", level in ~%d min", mins)
  end
  return string.format("XP/h: %d%s", math.floor(perHour), eta)
end

local function FreeBagSlots()
  local getFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not getFree then return nil end
  local free = 0
  for bag = 0, 4 do
    local n, bagType = getFree(bag)
    if n and (bagType == nil or bagType == 0) then free = free + n end
  end
  return free
end

local function LowestDurability()
  if not GetInventoryItemDurability then return nil end
  local low
  for slot = 1, 19 do
    local cur, max = GetInventoryItemDurability(slot)
    if cur and max and max > 0 then
      local pct = cur / max * 100
      if not low or pct < low then low = pct end
    end
  end
  return low
end

local function Pct(cur, max)
  cur, max = Num(cur), Num(max)
  if not cur or not max or max <= 0 then return nil end
  return cur / max * 100
end


-- Character profile lines: always active, even without a partner
local function ProfileLines()
  local lines = {}
  if not CDB.solo then return lines end
  local fight = InCombat()

  if not fight then
    local hp = Pct(UnitHealth("player"), UnitHealthMax("player"))
    local manaType = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
    local mana = Pct(UnitPower("player", manaType), UnitPowerMax("player", manaType))
    if myClass == "PALADIN" then
      if Knows(19740) and HasAura("player", "blessing") == false then lines[#lines + 1] = "No blessing on yourself" end
      if Knows(465) and HasAura("player", "aura") == false then lines[#lines + 1] = "Turn on an Aura (e.g. Devotion Aura)" end
      if hp and hp < 50 then lines[#lines + 1] = "|cffff8800HP " .. math.floor(hp) .. "%: Holy Light / Flash of Light before the pull|r" end
      if mana and mana < 35 then lines[#lines + 1] = "|cff66aaffMana " .. math.floor(mana) .. "%: drink before the pull|r" end
    elseif myClass == "DRUID" then
      if Knows(1126) and HasAura("player", "wild") == false then lines[#lines + 1] = "No Mark of the Wild on yourself" end
      if Knows(467) and HasAura("player", "thorns") == false then lines[#lines + 1] = "No Thorns on yourself" end
      if Knows(16864) and HasAura("player", "omen") == false then lines[#lines + 1] = "No Omen of Clarity" end
      if hp and hp < 50 then lines[#lines + 1] = "|cffff8800HP " .. math.floor(hp) .. "%: leave form, Regrowth / Rejuvenation|r" end
      if mana and mana < 35 then lines[#lines + 1] = "|cff66aaffMana " .. math.floor(mana) .. "%: drink before you enter Cat Form|r" end
    end
  end

  local free = FreeBagSlots()
  if free and free <= 3 then lines[#lines + 1] = "|cffff8800Bags: " .. free .. " free slots|r" end
  local dur = LowestDurability()
  if dur and dur < 25 then lines[#lines + 1] = "|cffff4040Repair your gear (" .. math.floor(dur) .. "%)|r" end
  local ready = 0
  for _, q in pairs(MyQuests()) do if q.done then ready = ready + 1 end end
  if ready > 0 then lines[#lines + 1] = "|cff00ff00Quests to turn in: " .. ready .. "|r" end
  local rate = XpRateText()
  if rate then lines[#lines + 1] = "|cffaaaaaa" .. rate .. "|r" end
  return lines
end

local lastSealWarnTarget
-- withPartner = false: only the seal reminder (solo mode)
local function Reminders(withPartner)
  local lines = {}
  local unit = withPartner and PartnerUnit() or nil
  local pname = unit and UnitName(unit) or nil
  if IsSecret(pname) then pname = PartnerName() end

  if unit then
    local dead = UnitIsDeadOrGhost(unit)
    if not IsSecret(dead) and dead then
      lines[#lines + 1] = "|cffff4040" .. pname .. " is dead!|r" .. (myClass == "PALADIN" and " Redemption!" or "")
    end
    if DB.buffs and not InCombat() then
      if myClass == "PALADIN" and Knows(19740) and HasAura(unit, "blessing") == false then
        lines[#lines + 1] = "Cast a blessing on: " .. pname
      elseif myClass == "DRUID" and Knows(1126) and HasAura(unit, "wild") == false then
        lines[#lines + 1] = "Cast Mark of the Wild on: " .. pname
      end
      if P.class == "DRUID" and HasAura(unit, "prowl") then
        lines[#lines + 1] = "|cffaaaaff" .. pname .. " is stealthed (Prowl), do not pull|r"
      end
    end
  end

  if myClass == "PALADIN" and DB.seal and not InCombat() and UnitExists("target")
     and ns.Flag(UnitCanAttack, "player", "target") and ns.Flag(UnitIsDead, "target") == false and HasAura("player", "seal") == false then
    lines[#lines + 1] = "|cffffd100No Seal!|r"
    local guid = UnitGUID("target")
    if not IsSecret(guid) and guid ~= lastSealWarnTarget then
      lastSealWarnTarget = guid
      -- the alarm on targeting a mob only plays with seal sounds on (it rang on every click)
      if CDB.sealSound then Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3) end
    end
  end
  return lines
end

---------------------------------------------------------------------------
-- Theme: one look for every Duet frame (dark leather, bronze edge, gold titles, cream text, parchment pages).
-- Defined here because the partner panel below is built before UI.lua loads; UI.lua and the modules use ns.Theme.
---------------------------------------------------------------------------
local Theme = {}
ns.Theme = Theme
Theme.GOLD = { 1, 0.82, 0.2 }
Theme.BRONZE = { 0.64, 0.47, 0.23 }
Theme.BRONZE_DARK = { 0.36, 0.25, 0.12 }
Theme.LEATHER = { 0.10, 0.065, 0.04 }
Theme.LEATHER_LIGHT = { 0.21, 0.13, 0.07 }
Theme.CREAM = { 0.96, 0.90, 0.76 }
Theme.DIM = { 0.68, 0.60, 0.48 }
Theme.INK = { 0.23, 0.14, 0.06 }
Theme.PAPER = { 0.87, 0.76, 0.56 }
Theme.BACKDROP = { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                   tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } }
Theme.HEADER_H = 22

-- leather backdrop with a bronze edge
function Theme.Skin(f, alpha, r, g, b)
  if not f.SetBackdrop then return end
  local L, B = Theme.LEATHER, Theme.BRONZE
  f:SetBackdrop(Theme.BACKDROP)
  f:SetBackdropColor(L[1], L[2], L[3], alpha or 0.92)
  f:SetBackdropBorderColor(r or B[1], g or B[2], b or B[3], 1)
end

-- title band along the top edge (inside the border) with a thin gold rule under it
function Theme.Header(f, h)
  h = h or Theme.HEADER_H
  local L, G = Theme.LEATHER_LIGHT, Theme.GOLD
  local band = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  band:SetColorTexture(L[1], L[2], L[3], 0.95)
  band:SetPoint("TOPLEFT", 4, -4)
  band:SetPoint("TOPRIGHT", -4, -4)
  band:SetHeight(h)
  local rule = f:CreateTexture(nil, "BORDER")
  rule:SetColorTexture(G[1], G[2], G[3], 0.45)
  rule:SetPoint("TOPLEFT", band, "BOTTOMLEFT", 0, 0)
  rule:SetPoint("TOPRIGHT", band, "BOTTOMRIGHT", 0, 0)
  rule:SetHeight(1)
  f.headerBand, f.headerRule = band, rule
  return band
end

-- thin rule (section divider); colour defaults to faint gold
function Theme.Rule(parent, r, g, b, a)
  local G = Theme.GOLD
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetColorTexture(r or G[1], g or G[2], b or G[3], a or 0.25)
  t:SetHeight(1)
  return t
end

-- Buttons: flat leather with a bronze edge. kind: nil (normal), "selected" (active tab), "danger" (SOS).
local BUTTON_FILL = {
  normal = { 0.22, 0.135, 0.07 }, selected = { 0.50, 0.36, 0.14 }, danger = { 0.42, 0.07, 0.05 }, disabled = { 0.14, 0.095, 0.06 },
}
local BUTTON_TEXT = {
  normal = { 0.98, 0.88, 0.60 }, selected = { 1, 0.96, 0.78 }, danger = { 1, 0.82, 0.74 }, disabled = { 0.52, 0.46, 0.38 },
}
local function PaintButton(b)
  local kind = BUTTON_FILL[b.duetKind] and b.duetKind or "normal"
  if b.duetOff == true and kind == "normal" then kind = "disabled" end
  local c, t = BUTTON_FILL[kind], BUTTON_TEXT[kind]
  if b.duetFill then b.duetFill:SetColorTexture(c[1], c[2], c[3], 1) end
  local fs = b.duetText
  if fs and fs.SetTextColor then fs:SetTextColor(t[1], t[2], t[3]) end
end
function Theme.SetButtonKind(b, kind)
  b.duetKind = kind
  PaintButton(b)
end
-- gives an existing (template-less) button the Duet look; safe on secure buttons (only adds textures and a font string)
function Theme.StyleButton(b, label)
  local E = Theme.BRONZE_DARK
  b.duetEdge = b:CreateTexture(nil, "BACKGROUND")
  b.duetEdge:SetColorTexture(E[1], E[2], E[3], 1)
  b.duetEdge:SetAllPoints(b)
  b.duetFill = b:CreateTexture(nil, "BORDER")
  b.duetFill:SetPoint("TOPLEFT", 1, -1)
  b.duetFill:SetPoint("BOTTOMRIGHT", -1, 1)
  b.duetGloss = b:CreateTexture(nil, "ARTWORK")
  b.duetGloss:SetColorTexture(1, 0.9, 0.7, 0.07)
  b.duetGloss:SetPoint("TOPLEFT", 1, -1)
  b.duetGloss:SetPoint("RIGHT", -1, 0)
  b.duetGloss:SetPoint("BOTTOM", b, "CENTER", 0, 0)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetColorTexture(1, 0.85, 0.45, 0.16)
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  b.duetHighlight = hl
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("CENTER", 0, 0)
  if b.SetFontString then b:SetFontString(fs) end
  b.duetText = fs
  if b.SetPushedTextOffset then b:SetPushedTextOffset(1, -1) end
  if label then b:SetText(label) end
  if b.HookScript then
    pcall(b.HookScript, b, "OnDisable", function(self) self.duetOff = true PaintButton(self) end)
    pcall(b.HookScript, b, "OnEnable", function(self) self.duetOff = false PaintButton(self) end)
  end
  PaintButton(b)
  return b
end
-- template: optional (e.g. "SecureActionButtonTemplate"); w nil = fitted to the label
function Theme.Button(parent, label, w, h, template, name)
  local b = CreateFrame("Button", name, parent, template)
  Theme.StyleButton(b, label or "")
  local tw = b.duetText.GetStringWidth and b.duetText:GetStringWidth()
  if type(tw) ~= "number" then tw = 30 end
  b:SetSize(w or math.max(38, math.ceil(tw + 16)), h or 20)
  return b
end

-- Status bar on a dark inset with a thin bronze edge
function Theme.Bar(parent, r, g, b)
  local E = Theme.BRONZE_DARK
  local s = CreateFrame("StatusBar", nil, parent)
  s:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  if r then s:SetStatusBarColor(r, g, b) end
  s:SetMinMaxValues(0, 1)
  s:SetValue(0)
  s.edge = s:CreateTexture(nil, "BACKGROUND")
  s.edge:SetColorTexture(E[1], E[2], E[3], 0.9)
  s.edge:SetPoint("TOPLEFT", -1, 1)
  s.edge:SetPoint("BOTTOMRIGHT", 1, -1)
  s.bg = s:CreateTexture(nil, "BORDER")
  s.bg:SetColorTexture(0.04, 0.025, 0.015, 0.9)
  s.bg:SetAllPoints(s)
  return s
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local F = CreateFrame("Frame", "DuetForeverFrame", UIParent, "BackdropTemplate")
F:SetSize(230, 200)
F:SetPoint("LEFT", UIParent, "LEFT", 30, 80)
Theme.Skin(F, 0.88)
Theme.Header(F)
F:SetMovable(true)
F:SetClampedToScreen(true)
F:EnableMouse(true)
F:RegisterForDrag("LeftButton")
-- F must never get secure children or secure frames anchored to it, or it becomes protected in combat
local function FrameLocked()
  return false -- the panel has no secure children (game pings live on their own bar)
end
F:SetScript("OnDragStart", function(self) if not FrameLocked() then self:StartMoving() end end)
F:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local point, _, rel, x, y = self:GetPoint()
  DB.pos = { point, rel, x, y }
end)

local function Text(parent, size, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", size or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", 10, y)
  fs:SetPoint("RIGHT", -10, 0)
  fs:SetJustifyH("LEFT")
  return fs
end
local function Bar(y, r, g, b)
  local s = Theme.Bar(F, r, g, b)
  s:SetPoint("TOPLEFT", 10, y)
  s:SetPoint("RIGHT", -10, 0)
  s:SetHeight(12)
  s.text = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  s.text:SetPoint("CENTER")
  return s
end

F.title  = Text(F, "GameFontNormal", -9)
F.hp     = Bar(-32, 0.25, 0.72, 0.22)
F.power  = Bar(-48, 0.25, 0.45, 0.95)
F.extra  = Text(F, nil, -66)
F.xp     = Text(F, nil, -66)
F.alerts = Text(F, nil, -66)
F.goals  = Text(F, nil, -66)
for _, fs in ipairs({ F.extra, F.xp, F.alerts, F.goals }) do fs:SetTextColor(Theme.CREAM[1], Theme.CREAM[2], Theme.CREAM[3]) end
-- each line below the previous one, window height computed in RefreshUI
F.xp:SetPoint("TOPLEFT", F.extra, "BOTTOMLEFT", 0, -3)
F.alerts:SetPoint("TOPLEFT", F.xp, "BOTTOMLEFT", 0, -5)
F.goals:SetPoint("TOPLEFT", F.alerts, "BOTTOMLEFT", 0, -5)
local function Layout()
  local h = F.topOffset or 66
  for _, fs in ipairs({ F.extra, F.xp, F.alerts, F.goals }) do
    local t = fs:GetText()
    h = h + ((t and t ~= "") and fs:GetStringHeight() or 0) + 5
  end
  if FrameLocked() then return end
  F:SetHeight(h + (F.bottomPad or 34))
end

local pingButtons = {}
local buttons = { { "Wait", "wait" }, { "Ready", "ready" }, { "Mana", "mana" }, { "Come", "come" }, { "Pull", "pull" } }
-- button width is computed from its label so nothing sticks out of the frame
local prevBtn, rowWidth = nil, 10
for i, b in ipairs(buttons) do
  local btn = Theme.Button(F, b[1], nil, 20)
  local w = btn:GetWidth()
  if type(w) ~= "number" or w < 38 then w = 38 end
  if prevBtn then btn:SetPoint("LEFT", prevBtn, "RIGHT", 3, 0) else btn:SetPoint("BOTTOMLEFT", 10, 9) end
  btn:SetScript("OnClick", function() Ping(b[2]) end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Ping: " .. PINGS[b[2]])
    GameTooltip:AddLine("Your partner sees a big message with a sound (needs Duet Forever).", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pingButtons[#pingButtons + 1] = btn
  prevBtn, rowWidth = btn, rowWidth + w + 3
end
F:SetWidth(math.max(230, rowWidth + 9))
-- SOS: red button in the corner of the panel
do
  local sos = Theme.Button(F, "SOS", 36, 16)
  Theme.SetButtonKind(sos, "danger")
  sos:SetPoint("TOPRIGHT", -8, -7)
  sos:SetScript("OnClick", function() Ping("sos") end)
  sos:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Help!")
    GameTooltip:AddLine("Your partner gets a big red alert with a sound.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  sos:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pingButtons[#pingButtons + 1] = sos
  F.title:SetPoint("RIGHT", -46, 0)
end

local function ClassColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  return c and c.colorStr and ("|c" .. c.colorStr) or "|cffffffff"
end
local function XpText(level, xp, xpMax)
  if not level then return "?" end
  if xp and xpMax and xpMax > 0 then return string.format("%d (%d%%)", level, math.floor(xp / xpMax * 100)) end
  return tostring(level)
end

local function UpdateBars()
  local unit = PartnerUnit()
  if not unit then
    F.hp:SetValue(0) F.hp.text:SetText("")
    F.power:SetValue(0) F.power.text:SetText("")
    return
  end
  -- values may be "secret": pass them on without comparisons or arithmetic
  pcall(function()
    local hp, hpMax = UnitHealth(unit), UnitHealthMax(unit)
    F.hp:SetMinMaxValues(0, hpMax)
    F.hp:SetValue(hp)
    F.hp.text:SetText(string.format("%s / %s", hp, hpMax))
  end)
  pcall(function()
    local pType = UnitPowerType(unit)
    local c = PowerBarColor and not IsSecret(pType) and PowerBarColor[pType]
    if c then F.power:SetStatusBarColor(c.r, c.g, c.b) end
    local pw, pwMax = UnitPower(unit), UnitPowerMax(unit)
    F.power:SetMinMaxValues(0, pwMax)
    F.power:SetValue(pw)
    F.power.text:SetText(string.format("%s / %s", pw, pwMax))
  end)
end

local function IsDuet(unit)
  if CDB.mode == "solo" then return false end
  if CDB.mode == "duet" then return true end
  return unit ~= nil -- auto: duet only when the partner is in the party
end

function RefreshUI()
  dirty = false
  if not DB or not CDB then return end
  if F:IsShown() ~= DB.shown and not FrameLocked() then F:SetShown(DB.shown) end
  if not DB.shown then                            -- hidden window: only evaluate the seal alert
    if myClass == "PALADIN" and DB.seal then Reminders(false) end
    return
  end
  local unit = PartnerUnit()
  local duet = IsDuet(unit)
  F.hp:SetShown(duet)
  F.power:SetShown(duet)
  for _, b in ipairs(pingButtons) do b:SetShown(duet) end
  F.topOffset = duet and 66 or 32
  F.extra:ClearAllPoints()
  F.extra:SetPoint("TOPLEFT", 10, -F.topOffset)
  F.extra:SetPoint("RIGHT", -10, 0)
  F.bottomPad = duet and 38 or 10
  if ns.GamePings then
    ns.GamePings.Update(duet)
  end
  local name = unit and UnitName(unit) or DB.partner or P.name
  if IsSecret(name) then name = PartnerName() end
  if not duet then
    local classLabel = (ns.Spec and ns.Spec.mine and ns.Spec.Title(ns.Spec.mine)) or ({ PALADIN = "Paladin", DRUID = "Feral druid" })[myClass] or ""
    F.title:SetText("Solo: " .. ClassColor(myClass) .. myName .. "|r |cff888888" .. classLabel .. "|r")
  elseif name then
    local class
    if unit then class = select(2, UnitClass(unit)) end
    if IsSecret(class) then class = nil end
    class = class or P.class
    local status = ""
    if unit then
      local inRange = UnitInRange(unit)
      local online = UnitIsConnected(unit)
      if not IsSecret(online) and not online then status = " |cff888888offline|r"
      elseif not IsSecret(inRange) then status = inRange and " |cff00ff00near|r" or " |cffff8800far|r" end
    else
      status = " |cff888888not in party|r"
    end
    local sp = ns.Spec and ns.Spec.partner and ns.Spec.Title(ns.Spec.partner)
    F.title:SetText("Duet: " .. ClassColor(class) .. name .. "|r" .. (sp and (" - " .. sp) or "") .. status)
  else
    F.title:SetText("Duet: invite your partner to the party")
  end

  -- druid mana in cat/bear form (from the addon message)
  if duet and P.class == "DRUID" and P.mana and P.manaMax and P.manaMax > 0 then
    F.extra:SetText(string.format("Mana in form: %d / %d", math.floor(P.mana), math.floor(P.manaMax)))
  else
    F.extra:SetText("")
  end

  local myLvl = UnitLevel("player")
  local xpLine = "You: " .. XpText(myLvl, Num(UnitXP("player")), Num(UnitXPMax("player")))
  if duet and P.level then
    xpLine = xpLine .. "   " .. (name or "Partner") .. ": " .. XpText(P.level, P.xp, P.xpMax)
    if math.abs(P.level - myLvl) >= 2 then xpLine = xpLine .. "\n|cffff8800Level difference: " .. math.abs(P.level - myLvl) .. "|r" end
  end
  F.xp:SetText(xpLine)

  local lines = {}
  if duet or myClass == "PALADIN" then lines = Reminders(duet) end
  for _, l in ipairs(ProfileLines()) do lines[#lines + 1] = l end
  F.alerts:SetText(table.concat(lines, "\n"))

  local open, shown = {}, 0
  for i, g in ipairs(SortedGoals()) do
    if not g.done and shown < 3 then shown = shown + 1 open[#open + 1] = i .. ". " .. g.text end
  end
  F.goals:SetText(#open > 0 and ("|cffffd100Goals:|r\n" .. table.concat(open, "\n")) or "|cff888888Goals: /duet goal <text>|r")
  Layout()
end

local elapsed = 0
F:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  if elapsed < 0.25 then return end
  elapsed = 0
  UpdateBars()
end)

---------------------------------------------------------------------------
-- Where is the partner: on-screen arrow, marker on the world map and minimap
-- Positions come from C_Map for the party member; when the game does not provide one,
-- we use the position sent by the partner's addon (PO every ~3 s while moving).
-- In dungeons the game gives no position: then the arrow only shows "in dungeon".
---------------------------------------------------------------------------
local LOC = {}
local function MapPos(mapID, unit)
  if not (C_Map and C_Map.GetPlayerMapPosition) or not mapID then return nil end
  local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, unit)
  if not ok or not pos then return nil end
  local x, y = pos.x, pos.y
  if x == nil and pos.GetXY then x, y = pos:GetXY() end
  if IsSecret(x) or IsSecret(y) or not x or not y or (x == 0 and y == 0) then return nil end
  return x, y
end

-- convert a position from one map to another (via world coordinates)
local function ConvertPos(fromMap, x, y, toMap)
  if fromMap == toMap then return x, y end
  if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, fromMap, CreateVector2D(x, y))
  if not ok or not cont or not world then return nil end
  local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, toMap)
  if not ok2 or not pos then return nil end
  local nx, ny = pos.x, pos.y
  if not nx or nx < 0 or nx > 1 or ny < 0 or ny > 1 then return nil end
  return nx, ny
end

-- partner position on the given map
local function PartnerPosOn(mapID)
  local unit = PartnerUnit()
  if unit then
    local x, y = MapPos(mapID, unit)
    if x then return x, y end
  end
  if P.posMap and P.posAt and GetTime() - P.posAt < 15 then
    return ConvertPos(P.posMap, P.posX, P.posY, mapID)
  end
end

local function MyMap()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
  if ok and not IsSecret(m) and m then return m end
end

-- distance in yards and angle (like GetPlayerFacing: 0 = north, counter-clockwise)
local function PartnerVector()
  local map = MyMap()
  if not map then return nil end
  local px, py = MapPos(map, "player")
  local tx, ty = PartnerPosOn(map)
  if not px or not tx then return nil end
  local w, h = 1000, 1000
  if C_Map.GetMapWorldSize then
    local ok, mw, mh = pcall(C_Map.GetMapWorldSize, map)
    if ok and mw and mw > 0 then w, h = mw, mh end
  end
  local dx, dy = (tx - px) * w, (ty - py) * h -- dx: east, dy: south
  return math.sqrt(dx * dx + dy * dy), math.atan2(-dx, -dy)
end

-- send our own position (outside dungeons, only while moving)
local lastSentPos, lastPosAt = "", 0
local function SendPosition()
  if not IsInGroup() or (IsInInstance and IsInInstance()) then return end
  local map = MyMap()
  if not map then return end
  local x, y = MapPos(map, "player")
  if not x then return end
  local key = string.format("%d^%.4f^%.4f", map, x, y)
  if key == lastSentPos and GetTime() - lastPosAt < 30 then return end
  lastSentPos, lastPosAt = key, GetTime()
  Enqueue("PO^" .. key)
end

local function PartnerColor()
  local unit = PartnerUnit()
  local class = unit and select(2, UnitClass(unit)) or P.class
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.r, c.g, c.b end
  return 0.3, 1, 0.3
end

-- 1) on-screen arrow
local function CreateArrow()
  local A = CreateFrame("Frame", "DuetPartnerArrow", UIParent)
  A:SetSize(64, 80)
  if CDB.arrowPos then A:SetPoint(CDB.arrowPos[1], UIParent, CDB.arrowPos[2], CDB.arrowPos[3], CDB.arrowPos[4])
  else A:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  A.arrow = A:CreateTexture(nil, "ARTWORK")
  A.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
  A.arrow:SetSize(52, 52)
  A.arrow:SetPoint("TOP")
  A.name = A:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  A.name:SetPoint("TOP", A.arrow, "BOTTOM", 0, 2)
  A.dist = A:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  A.dist:SetPoint("TOP", A.name, "BOTTOM", 0, -1)
  A:SetMovable(true)
  A:EnableMouse(true)
  A:RegisterForDrag("LeftButton")
  A:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  A:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    CDB.arrowPos = { point, rel, x, y }
  end)
  A:Hide()
  LOC.arrow = A
end

local function UpdateArrow(dist, angle)
  local A = LOC.arrow
  if not A then return end
  local mode = CDB.arrow or "auto" -- auto = when farther than 40 yards
  local unit = PartnerUnit()
  if mode == "off" or not unit then if A:IsShown() then A:Hide() end return end
  local r, g, b = PartnerColor()
  A.name:SetText(UnitName(unit) or "")
  A.name:SetTextColor(r, g, b)
  if not dist then
    local inInst = IsInInstance and IsInInstance()
    if mode == "on" or inInst then
      A:Show()
      A.arrow:SetAlpha(0.25)
      A.arrow:SetRotation(0)
      A.dist:SetText(inInst and "in dungeon: no position" or "no position")
    else
      A:Hide()
    end
    return
  end
  if mode == "auto" and dist < 40 then if A:IsShown() then A:Hide() end return end
  local facing = GetPlayerFacing and GetPlayerFacing()
  if not facing or IsSecret(facing) then facing = 0 end
  A:Show()
  A.arrow:SetAlpha(1)
  A.arrow:SetRotation(angle - facing)
  A.arrow:SetVertexColor(r, g, b)
  A.dist:SetText(string.format("%d yd", math.floor(dist + 0.5)))
end

-- 2) world map marker (big class-colored pin with a pulse)
local function CreateWorldPin()
  if not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
  local canvas = WorldMapFrame:GetCanvas()
  local pin = CreateFrame("Frame", nil, canvas)
  pin:SetSize(28, 28)
  pin:SetFrameStrata("HIGH")
  pin.ring = pin:CreateTexture(nil, "BACKGROUND")
  pin.ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  pin.ring:SetBlendMode("ADD")
  pin.ring:SetPoint("CENTER")
  pin.ring:SetSize(64, 64)
  pin.dot = pin:CreateTexture(nil, "ARTWORK")
  pin.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask") -- white circle, tinted with the class color
  pin.dot:SetAllPoints()
  pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  pin.label:SetPoint("BOTTOM", pin, "TOP", 0, 2)
  pin:Hide()
  LOC.worldPin = pin
end

local function UpdateWorldPin()
  local pin = LOC.worldPin
  if not pin then return end
  if CDB.mapPin == false or not WorldMapFrame:IsShown() or not PartnerUnit() then if pin:IsShown() then pin:Hide() end return end
  local mapID = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  local x, y = PartnerPosOn(mapID)
  if not x then pin:Hide() return end
  local canvas = WorldMapFrame:GetCanvas()
  local scale = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetCanvasScale and WorldMapFrame.ScrollContainer:GetCanvasScale()) or 1
  pin:SetScale(1 / scale)
  pin:ClearAllPoints()
  pin:SetPoint("CENTER", canvas, "TOPLEFT", x * canvas:GetWidth() * scale, -y * canvas:GetHeight() * scale)
  local r, g, b = PartnerColor()
  pin.dot:SetVertexColor(r, g, b)
  pin.ring:SetVertexColor(r, g, b)
  pin.ring:SetAlpha(0.5 + 0.4 * math.sin(GetTime() * 4))
  pin.label:SetText(UnitName(PartnerUnit()) or "")
  pin.label:SetTextColor(r, g, b)
  pin:Show()
end

-- 3) minimap: clear icon, on the edge when the partner is out of range
local MINIMAP_RADIUS = { [0] = 233.3, 200, 166.7, 133.3, 100, 66.7 }
local function CreateMinimapPin()
  if not Minimap then return end
  local pin = CreateFrame("Frame", nil, Minimap)
  pin:SetSize(18, 18)
  pin:SetFrameLevel(Minimap:GetFrameLevel() + 10)
  pin.dot = pin:CreateTexture(nil, "OVERLAY")
  pin.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  pin.dot:SetAllPoints()
  pin.edge = pin:CreateTexture(nil, "OVERLAY")
  pin.edge:SetTexture("Interface\\Minimap\\MinimapArrow")
  pin.edge:SetSize(20, 20)
  pin.edge:SetPoint("CENTER")
  pin:Hide()
  LOC.miniPin = pin
end

local function UpdateMinimapPin(dist, angle)
  local pin = LOC.miniPin
  if not pin then return end
  if CDB.mapPin == false or not dist then if pin:IsShown() then pin:Hide() end return end
  local zoom = Minimap:GetZoom() or 0
  local radiusYards = MINIMAP_RADIUS[zoom] or 233.3
  local rotate = GetCVar and GetCVar("rotateMinimap") == "1"
  local a = angle
  if rotate then
    local facing = GetPlayerFacing and GetPlayerFacing()
    if facing and not IsSecret(facing) then a = angle - facing end
  end
  local half = Minimap:GetWidth() / 2
  local frac = dist / radiusYards
  local onEdge = frac > 0.95
  if onEdge then frac = 0.95 end
  local px, py = -math.sin(a) * frac * half, math.cos(a) * frac * half
  pin:ClearAllPoints()
  pin:SetPoint("CENTER", Minimap, "CENTER", px, py)
  local r, g, b = PartnerColor()
  pin.dot:SetVertexColor(r, g, b)
  pin.edge:SetVertexColor(r, g, b)
  pin.dot:SetShown(not onEdge)
  pin.edge:SetShown(onEdge)
  if onEdge then pin.edge:SetRotation(a) end
  pin:Show()
end

local function CreateLocator()
  CreateArrow()
  CreateWorldPin()
  CreateMinimapPin()
  local acc, sendAcc = 0, 0
  local ticker = CreateFrame("Frame")
  ticker:SetScript("OnUpdate", ns.Safe(function(_, dt)
    acc, sendAcc = acc + dt, sendAcc + dt
    if sendAcc > 3 then sendAcc = 0 SendPosition() end
    if acc < 0.05 then return end
    acc = 0
    local dist, angle = PartnerVector()
    UpdateArrow(dist, angle)
    UpdateMinimapPin(dist, angle)
    UpdateWorldPin()
  end))
end

---------------------------------------------------------------------------
-- Paladin: seal timer (icon with countdown + bar)
-- In combat auras are "secret", so we count time from the seal cast
-- (the player's UNIT_SPELLCAST_SUCCEEDED) and correct it from the aura out of combat.
-- In WoW Forever Judgement no longer consumes the seal (Blizzard paladin deep dive), so Judgement does not end the timer.
---------------------------------------------------------------------------
local SEAL_DURATION = 30
local SL -- timer frame
local seal = { expires = nil, duration = SEAL_DURATION, icon = nil, name = nil }

local function SealSpellInfo(spellID)
  if not spellID or IsSecret(spellID) then return nil end
  if IDS.seal and IDS.seal[spellID] then return true end
  return IsSealName(SpellName(spellID))
end

local function SealTexture(spellID)
  return (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)) or (GetSpellTexture and GetSpellTexture(spellID))
end

-- out of combat: read the real time from the aura
local function SyncSealFromAura()
  if InCombat() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not aura then break end
    if IsSecret(aura.name) or IsSecret(aura.spellId) then return end
    if IDS.seal[aura.spellId] or IsSealName(aura.name) then
      local exp, dur = Num(aura.expirationTime), Num(aura.duration)
      if exp and exp > 0 then seal.expires, seal.duration = exp, (dur and dur > 0) and dur or SEAL_DURATION end
      seal.icon, seal.name = aura.icon, aura.name
      return
    end
  end
  -- no seal aura found. Trust a seal cast from the last 30 s anyway: if the aura cannot be matched
  -- (other aura name/id in this client) we must not wipe a seal we saw being cast ("NO SEAL" bug in 0.4.0)
  if seal.castAt and GetTime() - seal.castAt < SEAL_DURATION then
    if seal.debug then Print("[seal debug] seal aura not found after cast, keeping the cast timer") end
    return
  end
  seal.expires = nil -- no seal
end

local function SealColor(left)
  if left > 10 then return 1, 0.82, 0.2 end -- gold
  if left > 5 then return 1, 0.5, 0.1 end   -- orange
  return 1, 0.15, 0.1                       -- red
end

local warned5
local function UpdateSealDisplay()
  if not SL then return end
  if CDB.sealTimer == false then if SL:IsShown() then SL:Hide() end return end
  local left = seal.expires and (seal.expires - GetTime()) or nil
  if left and left <= 0 then seal.expires, left = nil, nil end
  if left then
    if not SL:IsShown() then SL:Show() end
    SL.icon:SetDesaturated(false)
    SL.icon:SetVertexColor(1, 1, 1)
    if seal.icon then SL.icon:SetTexture(seal.icon) end
    local r, g, b = SealColor(left)
    SL.bar:SetMinMaxValues(0, seal.duration or SEAL_DURATION)
    SL.bar:SetValue(left)
    SL.bar:SetStatusBarColor(r, g, b)
    SL.time:SetText(left >= 10 and string.format("%d", left) or string.format("%.1f", left))
    SL.time:SetTextColor(r, g, b)
    SL.name:SetText(seal.name or "Seal")
    -- pulse below 5 s
    SL.glow:SetAlpha(left <= 5 and (0.35 + 0.35 * math.sin(GetTime() * 8)) or 0)
    if left <= 5 and not warned5 then warned5 = true if CDB.sealSound then Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_2) end end
    if left > 5 then warned5 = false end
  elseif InCombat() then
    -- in combat without a seal: greyed-out icon and red text
    if not SL:IsShown() then SL:Show() end
    SL.icon:SetDesaturated(true)
    SL.icon:SetVertexColor(1, 0.4, 0.4)
    SL.bar:SetValue(0)
    SL.time:SetText("")
    SL.name:SetText("|cffff3030NO SEAL|r")
    SL.glow:SetAlpha(0.5 + 0.3 * math.sin(GetTime() * 6))
  else
    if SL:IsShown() then SL:Hide() end
  end
end

local function OnPlayerCast(spellID)
  if seal.debug then
    local sec = IsSecret(spellID)
    Print(string.format("[seal debug] cast id=%s name=%s seal=%s combat=%s", sec and "secret" or tostring(spellID),
      sec and "?" or tostring(SpellName(spellID)), tostring(SealSpellInfo(spellID)), tostring(InCombat())))
  end
  if SealSpellInfo(spellID) then
    seal.expires, seal.duration = GetTime() + SEAL_DURATION, SEAL_DURATION
    seal.castAt = GetTime()
    seal.icon = SealTexture(spellID) or seal.icon
    seal.name = SpellName(spellID) or seal.name
    warned5 = false
    -- out of combat we correct from the aura right away (Forever time, if different from 30 s)
    C_Timer.After(0.3, SyncSealFromAura)
  end
end

local function CreateSealTimer()
  if myClass ~= "PALADIN" or SL then return end
  SL = CreateFrame("Frame", "DuetSealTimer", UIParent)
  SL:SetSize(190, 40)
  if CDB.sealPos then
    SL:SetPoint(CDB.sealPos[1], UIParent, CDB.sealPos[2], CDB.sealPos[3], CDB.sealPos[4])
  else
    SL:SetPoint("CENTER", UIParent, "CENTER", 0, -120)
  end
  -- icon with border
  SL.icon = SL:CreateTexture(nil, "ARTWORK")
  SL.icon:SetSize(36, 36)
  SL.icon:SetPoint("LEFT", 2, 0)
  SL.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  SL.icon:SetTexture(134400)
  local iconBorder = CreateFrame("Frame", nil, SL, "BackdropTemplate")
  iconBorder:SetPoint("TOPLEFT", SL.icon, -2, 2)
  iconBorder:SetPoint("BOTTOMRIGHT", SL.icon, 2, -2)
  iconBorder:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
  iconBorder:SetBackdropBorderColor(Theme.BRONZE[1], Theme.BRONZE[2], Theme.BRONZE[3], 1)
  -- glow near the end
  SL.glow = SL:CreateTexture(nil, "OVERLAY")
  SL.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  SL.glow:SetBlendMode("ADD")
  SL.glow:SetVertexColor(1, 0.3, 0.1)
  SL.glow:SetSize(70, 70)
  SL.glow:SetPoint("CENTER", SL.icon, "CENTER")
  SL.glow:SetAlpha(0)
  -- bar
  SL.bar = CreateFrame("StatusBar", nil, SL)
  SL.bar:SetPoint("BOTTOMLEFT", SL.icon, "BOTTOMRIGHT", 8, 1)
  SL.bar:SetPoint("RIGHT", SL, "RIGHT", -2, 0)
  SL.bar:SetHeight(14)
  SL.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  SL.bar:SetMinMaxValues(0, SEAL_DURATION)
  local bg = SL.bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.65)
  local barBorder = CreateFrame("Frame", nil, SL.bar, "BackdropTemplate")
  barBorder:SetPoint("TOPLEFT", -2, 2)
  barBorder:SetPoint("BOTTOMRIGHT", 2, -2)
  barBorder:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 8 })
  barBorder:SetBackdropBorderColor(Theme.BRONZE[1], Theme.BRONZE[2], Theme.BRONZE[3], 1)
  SL.name = SL:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  SL.name:SetPoint("BOTTOMLEFT", SL.bar, "TOPLEFT", 1, 3)
  SL.time = SL:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  SL.time:SetPoint("BOTTOMRIGHT", SL.bar, "TOPRIGHT", -1, 1)
  -- moving: Shift + drag
  SL:SetMovable(true)
  SL:EnableMouse(true)
  SL:RegisterForDrag("LeftButton")
  SL:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  SL:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    CDB.sealPos = { point, rel, x, y }
  end)
  SL:Hide()
end

-- refresh frame (also works while the timer is hidden)
local sealTicker = CreateFrame("Frame")
local sealAcc = 0
sealTicker:SetScript("OnUpdate", ns.Safe(function(_, dt)
  if not SL then return end
  sealAcc = sealAcc + dt
  if sealAcc < 0.05 then return end
  sealAcc = 0
  UpdateSealDisplay()
end))

---------------------------------------------------------------------------
-- Druid: mana bar in cat/bear form (separate, movable)
-- Player mana can be "secret" in combat: we feed it to the bar without arithmetic.
---------------------------------------------------------------------------
local CM -- bar
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0

local function InManalessForm()
  local ok, pType = pcall(UnitPowerType, "player")
  if not ok or IsSecret(pType) then return nil end
  return pType ~= MANA
end

local function UpdateCatManaValue()
  if not CM then return end
  pcall(function()
    local cur, max = UnitPower("player", MANA), UnitPowerMax("player", MANA)
    CM:SetMinMaxValues(0, max)
    CM:SetValue(cur)
    CM.text:SetText(string.format("Mana %s / %s", cur, max))
  end)
end

local function UpdateCatMana()
  if not CM then return end
  local form = InManalessForm()
  if form == nil then return end -- unknown: leave as is
  local show = CDB.catMana ~= false and form
  if CM:IsShown() ~= show then CM:SetShown(show) end
  if show then UpdateCatManaValue() end
end

local function CreateCatManaBar()
  if myClass ~= "DRUID" or CM then return end
  CM = CreateFrame("StatusBar", "DuetCatManaBar", UIParent)
  CM:SetSize(150, 12)
  if CDB.catManaPos then
    CM:SetPoint(CDB.catManaPos[1], UIParent, CDB.catManaPos[2], CDB.catManaPos[3], CDB.catManaPos[4])
  elseif PlayerFrame then
    CM:SetPoint("TOP", PlayerFrame, "BOTTOM", 25, 4)
  else
    CM:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  end
  CM:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  local c = PowerBarColor and PowerBarColor[MANA]
  CM:SetStatusBarColor(c and c.r or 0, c and c.g or 0.45, c and c.b or 1)
  local bg = CM:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.6)
  local border = CreateFrame("Frame", nil, CM, "BackdropTemplate")
  border:SetPoint("TOPLEFT", -2, 2)
  border:SetPoint("BOTTOMRIGHT", 2, -2)
  border:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 8 })
  border:SetBackdropBorderColor(Theme.BRONZE[1], Theme.BRONZE[2], Theme.BRONZE[3], 1)
  CM.text = CM:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  CM.text:SetPoint("CENTER")
  CM:SetMovable(true)
  CM:EnableMouse(true)
  CM:RegisterForDrag("LeftButton")
  CM:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  CM:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    CDB.catManaPos = { point, rel, x, y }
  end)
  local acc = 0
  CM:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.2 then return end
    acc = 0
    UpdateCatManaValue()
  end)
  CM:Hide()
  UpdateCatMana()
end

---------------------------------------------------------------------------
-- Paladin: "best blessing for the target's class" button
-- A normal macro cannot check the target's class, so we use a secure button.
-- Attributes can only be changed out of combat; in combat the last choice stays,
-- so a group member is bound permanently to their token (party1 etc.), not to "target".
---------------------------------------------------------------------------
local BLESS = { might = 19740, wisdom = 19742, kings = 20217, salvation = 1038, light = 19977, sanctuary = 20911 }
local BLESS_DEFAULT = {
  WARRIOR = "might", ROGUE = "might", DRUID = "might", -- partner plays feral
  HUNTER = "wisdom", MAGE = "wisdom", WARLOCK = "wisdom", PRIEST = "wisdom", SHAMAN = "wisdom", PALADIN = "wisdom",
  SELF = "might",
}
local BB -- button
local blessPending = false

local function BlessingFor(unit)
  local key
  if unit == "player" then key = "SELF" else key = select(2, UnitClass(unit)) end
  local choice = (CDB.bless and CDB.bless[key]) or (unit ~= "player" and ns.Spec and ns.Spec.BlessFor and ns.Spec.BlessFor(unit)) or BLESS_DEFAULT[key] or "might"
  if not Knows(BLESS[choice]) then choice = "might" end
  return choice, BLESS[choice]
end

local function StableUnit(unit)
  if unit ~= "target" then return unit end
  for _, u in ipairs(GroupUnits()) do
    if UnitExists(u) and UnitIsUnit(u, "target") then return u end
  end
  return "target"
end

local function UpdateBlessButton()
  if not BB then return end
  if InCombatLockdown() then
    if BB.lockedUnit == "target" and BB:IsShown() then BB.label:SetText("(combat)") end
    return
  end
  BB:SetShown(CDB.blessBtn ~= false)
  local unit = "player"
  if UnitExists("target") and UnitIsPlayer("target") and UnitIsFriend("player", "target") then unit = "target" end
  local choice, id = BlessingFor(unit)
  local name = SpellName(id)
  local bound = StableUnit(unit)
  BB:SetAttribute("type", "spell")
  BB:SetAttribute("spell", name)
  BB:SetAttribute("unit", bound)
  BB.lockedUnit = bound
  local tex = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)) or (GetSpellTexture and GetSpellTexture(id))
  if tex then BB.icon:SetTexture(tex) end
  local un = unit ~= "player" and UnitName(unit)
  local who = unit == "player" and "you" or ((un and not IsSecret(un) and un) or "?")
  BB.label:SetText(who)
  BB.info = (name or choice) .. " -> " .. who
end

local function CreateBlessButton()
  if myClass ~= "PALADIN" or BB then return end
  if InCombatLockdown() then blessPending = true return end -- /reload in combat: create after combat
  blessPending = false
  BB = CreateFrame("Button", "DuetBlessingButton", UIParent, "SecureActionButtonTemplate")
  BB:SetSize(34, 34)
  BB:SetClampedToScreen(true)
  if CDB.blessPos then BB:SetPoint(CDB.blessPos[1], UIParent, CDB.blessPos[2], CDB.blessPos[3], CDB.blessPos[4])
  else BB:SetPoint("CENTER", UIParent, "CENTER", -200, -150) end
  BB:RegisterForClicks("AnyUp", "AnyDown")
  BB:SetAttribute("useOnKeyDown", false) -- fires on release: mouse and /click
  BB.icon = BB:CreateTexture(nil, "ARTWORK")
  BB.icon:SetAllPoints()
  BB.icon:SetTexture(134400)
  BB.label = BB:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  BB.label:SetPoint("TOP", BB, "BOTTOM", 0, -2)
  BB:SetMovable(true)
  BB:RegisterForDrag("LeftButton")
  BB:SetScript("OnDragStart", function(self) if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end end)
  BB:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    CDB.blessPos = { point, rel, x, y }
  end)
  BB:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Duet: best blessing")
    GameTooltip:AddLine(self.info or "", 1, 1, 1)
    if InCombatLockdown() then GameTooltip:AddLine("In combat the pre-combat choice stays", 1, 0.5, 0) end
    GameTooltip:AddLine("Shift + drag to move", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  BB:SetScript("OnLeave", function() GameTooltip:Hide() end)
  UpdateBlessButton()
end

local function BlessCommand(rest)
  local cls, choice = rest:match("^(%S+)%s+(%S+)$")
  -- English class names; old Polish names kept as silent aliases
  local map = { warrior = "WARRIOR", rogue = "ROGUE", druid = "DRUID", hunter = "HUNTER", mage = "MAGE", warlock = "WARLOCK",
                priest = "PRIEST", shaman = "SHAMAN", paladin = "PALADIN", self = "SELF",
                wojownik = "WARRIOR", lotr = "ROGUE", lowca = "HUNTER", mag = "MAGE", kaplan = "PRIEST", szaman = "SHAMAN",
                paladyn = "PALADIN", ja = "SELF" }
  if cls and map[cls:lower()] and BLESS[choice:lower()] then
    CDB.bless = CDB.bless or {}
    CDB.bless[map[cls:lower()]] = choice:lower()
    Print("Blessing for " .. cls .. ": " .. (SpellName(BLESS[choice:lower()]) or choice))
    if InCombatLockdown() then Print("The button will change after combat.") end
    UpdateBlessButton()
  else
    Print("Usage: /duet bless <class> <might/wisdom/kings/salvation/light/sanctuary>")
    Print("Classes: warrior, rogue, druid, hunter, mage, warlock, priest, shaman, paladin, self")
    Print("Macro for a key: /click DuetBlessingButton LeftButton")
    for k, v in pairs(BLESS_DEFAULT) do
      local c = (CDB.bless and CDB.bless[k]) or v
      Print("  " .. k .. ": " .. c)
    end
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local E = CreateFrame("Frame")
local statusTimer, refreshTimer = 0, 0
E:SetScript("OnUpdate", function(_, dt)
  statusTimer = statusTimer + dt
  if statusTimer > 15 then statusTimer = 0 SendStatus() end
  refreshTimer = refreshTimer + dt
  -- events only mark "needs refresh"; we redraw at most 5x/s, and at least every 1 s (range, status)
  if (dirty and refreshTimer > 0.2) or refreshTimer > 1 then refreshTimer = 0 RefreshUI() end
end)

-- many GROUP_ROSTER_UPDATE in a row = one HI
local helloScheduled = false
local shiftStatusPending = false
local function Hello()
  helloScheduled = false
  -- goals are sent in reply to the partner's HI, once we know their version
  if IsInGroup() then Send("HI", VERSION, myClass, "1") SendStatus(true) if ns.Spec then ns.Spec.SendMine() end end
end
local function ScheduleHello()
  if helloScheduled then return end
  helloScheduled = true
  C_Timer.After(2, Hello)
end

local function OnRoster()
  -- the session partner left the group: clear their data
  if P.name and not UnitByName(P.name) then ResetPartnerState() end
  if not IsInGroup() then wipe(queue) end
end

local function IsWatchedUnit(unit)
  if unit == "player" then return true end
  local pu = PartnerUnit()
  return pu ~= nil and unit ~= nil and UnitIsUnit(unit, pu)
end

E:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    DuetForeverDB = DuetForeverDB or {}
    DB = DuetForeverDB
    DB.goals = DB.goals or {}
    if DB.shown == nil then DB.shown = true end
    if DB.seal == nil then DB.seal = true end
    if DB.buffs == nil then DB.buffs = true end
    if DB.sound == nil then DB.sound = true end
    -- 0.2.0 saved the auto-detected partner permanently; since 0.2.1 only a manual choice is saved
    if (DB.schema or 1) < 2 then
      if DB.partner then Print("The partner is no longer remembered automatically. To keep it: /duet partner " .. DB.partner) end
      DB.partner = nil
      DB.schema = 2
    end
    PruneTombstones()
    DuetForeverCharDB = DuetForeverCharDB or {}
    CDB = DuetForeverCharDB
    CDB.mode = CDB.mode or "auto"
    if CDB.solo == nil then CDB.solo = true end
    CreateBlessButton()
    CreateCatManaBar()
    CreateSealTimer()
    CreateLocator()
    if DB.pos then F:ClearAllPoints() F:SetPoint(DB.pos[1], UIParent, DB.pos[2], DB.pos[3], DB.pos[4]) end
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    BuildSpellNames()
    for _, fn in ipairs(ns.onLoad) do local ok, err = pcall(fn) if not ok then Print("Module error: " .. tostring(err)) end end
    Print("v" .. VERSION .. " loaded. /duet help")
  elseif not DB then
    return -- events before the saved settings are loaded
  elseif event == "CHAT_MSG_ADDON" then
    if ... == PREFIX then OnAddonMessage(...) end
    return
  elseif event == "UNIT_AURA" then
    if SL and ... == "player" then SyncSealFromAura() end
    if IsWatchedUnit(...) then MarkDirty() end
    return
  elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UNIT_DISPLAYPOWER" then
    if event == "UPDATE_SHAPESHIFT_FORM" or ... == "player" then UpdateCatMana() end
    -- the partner sees form mana sooner (max 1 status per 3 s, the queue keeps only the newest)
    if event == "UPDATE_SHAPESHIFT_FORM" and myClass == "DRUID" and not shiftStatusPending then
      shiftStatusPending = true
      C_Timer.After(3, function() shiftStatusPending = false SendStatus() end)
    end
    return
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" and myClass == "PALADIN" then OnPlayerCast(spellID) end
    return
  elseif event == "QUEST_LOG_UPDATE" then
    questCache = nil
  elseif event == "GROUP_ROSTER_UPDATE" then
    OnRoster()
    ScheduleHello()
  elseif event == "PLAYER_ENTERING_WORLD" then
    if SL then SyncSealFromAura() end
    UpdateCatMana()
    TrackXP()
    ScheduleHello()
  elseif event == "PLAYER_LEVEL_UP" then
    SendStatus(true)
  elseif event == "PLAYER_XP_UPDATE" then
    TrackXP()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if blessPending then CreateBlessButton() end
    SendStatus()
  end
  if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_REGEN_ENABLED" or event == "GROUP_ROSTER_UPDATE"
     or event == "PLAYER_ENTERING_WORLD" or event == "SPELLS_CHANGED" or event == "PLAYER_REGEN_DISABLED" then
    UpdateBlessButton()
  end
  if event == "SPELLS_CHANGED" then BuildSpellNames() end
  MarkDirty()
end)
for _, ev in ipairs({ "ADDON_LOADED", "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP",
                      "PLAYER_XP_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_TARGET_CHANGED",
                      "UNIT_AURA", "UNIT_CONNECTION", "QUEST_LOG_UPDATE", "SPELLS_CHANGED",
                      "UPDATE_SHAPESHIFT_FORM" }) do
  pcall(E.RegisterEvent, E, ev)
end
-- UNIT_DISPLAYPOWER for the player only (otherwise it fires for every unit nearby)
if E.RegisterUnitEvent then
  pcall(E.RegisterUnitEvent, E, "UNIT_DISPLAYPOWER", "player")
  pcall(E.RegisterUnitEvent, E, "UNIT_SPELLCAST_SUCCEEDED", "player")
else
  pcall(E.RegisterEvent, E, "UNIT_DISPLAYPOWER")
  pcall(E.RegisterEvent, E, "UNIT_SPELLCAST_SUCCEEDED")
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function Toggle(key, arg, label)
  if arg == "on" then DB[key] = true elseif arg == "off" then DB[key] = false else DB[key] = not DB[key] end
  Print(label .. ": " .. (DB[key] and "on" or "off"))
  RefreshUI()
end

-- "julcia" -> "Julcia" (the realm part stays unchanged)
local function NormalizeName(s)
  s = Clean(s):gsub("^%s+", ""):gsub("%s+$", "")
  if s == "" then return nil end
  local first, tail = s:match("^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
  if not first then return s end
  local UPPER = { ["ą"]="Ą", ["ć"]="Ć", ["ę"]="Ę", ["ł"]="Ł", ["ń"]="Ń", ["ó"]="Ó", ["ś"]="Ś", ["ź"]="Ź", ["ż"]="Ż",
    ["á"]="Á", ["à"]="À", ["â"]="Â", ["ä"]="Ä", ["é"]="É", ["è"]="È", ["ê"]="Ê", ["ë"]="Ë", ["í"]="Í", ["î"]="Î",
    ["ï"]="Ï", ["ö"]="Ö", ["ô"]="Ô", ["ú"]="Ú", ["ü"]="Ü", ["û"]="Û", ["ñ"]="Ñ", ["ç"]="Ç", ["ø"]="Ø", ["å"]="Å", ["æ"]="Æ" }
  return (UPPER[first] or first:upper()) .. tail
end

SLASH_DUETFOREVER1 = "/duet"
-- old (v0.3.x, Polish) subcommand names stay as silent aliases for the English ones
ns.CmdAlias = {
  cel = "goal", cele = "goals", usun = "delete", questy = "quests", buffy = "buffs", dzwiek = "sound",
  tryb = "mode", strzalka = "arrow", mapa = "map", kotmana = "catmana", zloto = "gold", sprzedaj = "sell",
  ziola = "nodes", dlajulci = "forpartner", dlapartnera = "forpartner", material = "mat", profesje = "profs",
  farma = "farm", trasa = "route", loch = "dungeon",
}
SlashCmdList.DUETFOREVER = function(msg)
  if not DB then return end
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if not ns.slash[cmd] then cmd = ns.CmdAlias[cmd] or cmd end
  if cmd == "" then DB.shown = not DB.shown RefreshUI()
  elseif ns.slash[cmd] then
    ns.slash[cmd](rest)
  elseif cmd == "partner" then
    DB.partner = NormalizeName(rest)
    ResetPartnerState()
    Print("Partner: " .. (DB.partner or "automatic (first group member with the addon, for this session)"))
    ScheduleHello()
  elseif cmd == "goal" then AddGoal(rest)
  elseif cmd == "goals" then ListGoals()
  elseif cmd == "ok" or cmd == "done" then ToggleGoal(rest)
  elseif cmd == "delete" then DeleteGoal(rest)
  elseif cmd == "quests" then RequestDiff()
  elseif cmd == "ping" then Ping(rest:lower())
  elseif cmd == "seal" then Toggle("seal", rest, "Seal reminder")
  elseif cmd == "buffs" then Toggle("buffs", rest, "Buff reminders")
  elseif cmd == "sound" then Toggle("sound", rest, "Sounds")
  elseif cmd == "mode" then
    rest = rest:lower()
    if rest == "solo" or rest == "duet" or rest == "auto" then CDB.mode = rest end
    Print("Mode: " .. CDB.mode .. " (auto = partner window only when they are in the party)")
    RefreshUI()
  elseif cmd == "solo" then
    if rest == "on" then CDB.solo = true elseif rest == "off" then CDB.solo = false else CDB.solo = not CDB.solo end
    Print("Character profile hints: " .. (CDB.solo and "on" or "off"))
    RefreshUI()
  elseif cmd == "bless" then BlessCommand(rest)
  elseif cmd == "blessbtn" then
    if InCombatLockdown() then Print("Out of combat, please.") return end
    if not BB then Print("The blessing button is for paladins only.") return end
    CDB.blessBtn = CDB.blessBtn == false
    Print("Blessing button: " .. (CDB.blessBtn and "visible" or "hidden"))
    UpdateBlessButton()
  elseif cmd == "arrow" then
    rest = rest:lower()
    if rest == "on" or rest == "off" or rest == "auto" then CDB.arrow = rest end
    Print("Arrow to partner: " .. (CDB.arrow or "auto") .. " (auto = when farther than 40 yards; Shift + drag to move)")
  elseif cmd == "map" then
    if rest == "on" then CDB.mapPin = true elseif rest == "off" then CDB.mapPin = false else CDB.mapPin = CDB.mapPin == false end
    Print("Partner marker on map and minimap: " .. (CDB.mapPin ~= false and "on" or "off"))
  elseif cmd == "sealtimer" then
    if not SL then Print("The seal timer is for paladins only.") return end
    if rest == "sound" or rest == "dzwiek" then
      CDB.sealSound = not CDB.sealSound
      Print("Seal sounds (5 s warning, no seal on target): " .. (CDB.sealSound and "on" or "off"))
      return
    end
    if rest == "on" then CDB.sealTimer = true elseif rest == "off" then CDB.sealTimer = false else CDB.sealTimer = CDB.sealTimer == false end
    Print("Seal timer: " .. (CDB.sealTimer ~= false and "on" or "off") .. " (Shift + drag to move)")
    UpdateSealDisplay()
  elseif cmd == "sealtest" then
    if not SL then Print("The seal timer is for paladins only.") return end
    seal.expires, seal.duration, seal.name = GetTime() + SEAL_DURATION, SEAL_DURATION, "Seal (test)"
    warned5 = false
    Print("Test seal for 30 s")
  elseif cmd == "sealdebug" then
    seal.debug = not seal.debug
    Print("Seal debug " .. (seal.debug and "on: every cast is printed. Cast a seal, then Judgement, then /duet sealdebug again." or "off"))
    if seal.debug then
      Print("Seal prefix: " .. tostring(NAMES.sealPrefix) .. ", timer ends in: " .. (seal.expires and string.format("%.0f s", seal.expires - GetTime()) or "no seal"))
      if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
          local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
          if not ok or not aura then break end
          if IsSecret(aura.name) then Print("aura " .. i .. ": secret") else
            Print("aura " .. i .. ": " .. tostring(aura.name) .. " id=" .. (IsSecret(aura.spellId) and "secret" or tostring(aura.spellId)) .. (IsSealName(aura.name) and "  <- seal" or ""))
          end
        end
      end
    end
  elseif cmd == "catmana" then
    if not CM then Print("The form mana bar is for druids only.") return end
    if rest == "on" then CDB.catMana = true elseif rest == "off" then CDB.catMana = false else CDB.catMana = CDB.catMana == false end
    Print("Cat/bear form mana bar: " .. (CDB.catMana ~= false and "on" or "off") .. " (Shift + drag to move)")
    UpdateCatMana()
  elseif cmd == "xpreset" then
    XPS.gained, XPS.start = 0, nil
    Print("XP/h counter reset")
  elseif cmd == "reset" then
    if FrameLocked() then Print("Out of combat, please.") return end
    DB.pos = nil F:ClearAllPoints() F:SetPoint("LEFT", UIParent, "LEFT", 30, 80)
    Print("Window position reset")
  else
    if ns.UI and ns.UI.Help then ns.UI.Help("") return end -- UI.lua: categorised help
    Print("Commands:")
    Print("/duet - show/hide the window (drag with the mouse to move)")
    Print("/duet partner <Name> - set the partner permanently (empty = automatic)")
    Print("/duet goal <text>, /duet goals, /duet done <no>, /duet delete <no> - shared goals")
    Print("/duet quests - compare quests with your partner")
    Print("/duet ping wait / ready / mana / come / pull / innervate / sos")
    Print("/duet seal, /duet buffs, /duet sound [on/off] - reminders")
    Print("/duet mode auto / solo / duet - when to show the partner window")
    Print("/duet solo [on/off] - character profile hints, /duet xpreset - reset XP/h")
    if myClass == "DRUID" then Print("/duet catmana [on/off] - mana bar in cat/bear form") end
    Print("/duet arrow auto / on / off, /duet map [on/off] - where your partner is")
    if myClass == "PALADIN" then Print("/duet sealtimer [on/off/sound], /duet sealtest - seal timer") end
    if myClass == "PALADIN" then Print("/duet bless - blessing per class, /duet blessbtn - show/hide the button") end
    for _, line in ipairs(ns.help) do Print(type(line) == "table" and line.text or line) end
    Print("/duet reset - reset the window position")
  end
end

---------------------------------------------------------------------------
-- API for modules (Loot.lua, Field.lua, Farm.lua, Dungeon.lua): shared helpers
---------------------------------------------------------------------------
ns.Print, ns.Send, ns.Enqueue, ns.Sound, ns.BigText = Print, Send, Enqueue, Sound, BigText
ns.IsSecret, ns.Num, ns.NumIn, ns.Clean, ns.Utf8Cut, ns.InCombat = IsSecret, Num, NumIn, Clean, Utf8Cut, InCombat
ns.SpellName, ns.Knows, ns.PartnerUnit, ns.PartnerName = SpellName, Knows, PartnerUnit, PartnerName
ns.P, ns.myClass, ns.myName = P, myClass, myName
ns.DB = function() return DB end
ns.CDB = function() return CDB end
ns.MyMap, ns.MapPos = MyMap, MapPos
ns.Frame = F
ns.MarkDirty = MarkDirty
