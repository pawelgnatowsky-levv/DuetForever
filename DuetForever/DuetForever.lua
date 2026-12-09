-- Duet Forever 0.3 (prototyp)
-- Addon dla duetu w WoW Forever (klient 1.60.x, interface 16001).
-- Zasada: wszystko co czyta aury robimy POZA walka (w walce aury sa "secret"),
-- a paski HP/many dostaja wartosci bez liczenia na nich (secret wolno podac do StatusBar).

local ADDON, ns = ...
ns = ns or {}
ns.handlers, ns.slash, ns.help, ns.onLoad = {}, {}, {}, {}
-- Bezpieczne wywolania: blad w jednej funkcji nie moze psuc gry ani spamowac okienkiem bledu.
-- Kazdy inny blad wypisujemy raz w czacie, zeby dalo sie go zglosic.
local reportedErrors, errorCount = {}, 0
function ns.Safe(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      err = tostring(err)
      if not reportedErrors[err] and errorCount < 5 then
        reportedErrors[err] = true
        errorCount = errorCount + 1
        DEFAULT_CHAT_FRAME:AddMessage("|cffff5050Duet blad (prosze zglos):|r " .. err)
      end
    end
  end
end
-- Wynik funkcji gry albo nil, gdy jest "secret" (w walce/instancji) lub sie nie udal
function ns.Flag(fn, ...)
  local ok, v = pcall(fn, ...)
  if not ok or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end
local PREFIX = "DuetFvr"
local VERSION = "0.3.4"

local DB                       -- SavedVariables (konto)
local CDB                      -- SavedVariablesPerCharacter (profil postaci)
local P = { quests = {} }      -- stan partnera z wiadomosci addonu (tylko ta sesja)
local myName = UnitName("player")
local _, myClass = UnitClass("player")

---------------------------------------------------------------------------
-- Narzedzia
---------------------------------------------------------------------------
local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function Num(v) if v == nil or IsSecret(v) then return nil end return tonumber(v) end
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffDuet:|r " .. msg) end
local function InCombat() return InCombatLockdown() or UnitAffectingCombat("player") end
local function Clean(s) return (tostring(s or ""):gsub("[|%^\r\n%z]", "")) end
-- przycina do n bajtow bez rozcinania znakow UTF-8 (polskie litery, tytuly questow)
local function Utf8Cut(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if b and b >= 0x80 and b < 0xC0 then i = i - 1 else break end
  end
  return s:sub(1, i)
end
-- porownanie imion: bez realmu, bez wielkosci liter ("julcia" == "Julcia-Realm")
local FOLD = { ["Ą"] = "ą", ["Ć"] = "ć", ["Ę"] = "ę", ["Ł"] = "ł", ["Ń"] = "ń", ["Ó"] = "ó", ["Ś"] = "ś", ["Ź"] = "ź", ["Ż"] = "ż" }
local function NameKey(n)
  if n == nil or IsSecret(n) then return nil end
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
-- Czary (nazwy liczone z ID, wiec dzialaja w kazdym jezyku klienta)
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
end

-- true/false gdy wiemy, nil gdy nie da sie sprawdzic (walka, brak jednostki)
local function HasAura(unit, group)
  if not unit or not UnitExists(unit) or InCombat() then return nil end
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) or not NAMES[group] then return nil end
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok then return nil end
    if not aura then break end
    if IsSecret(aura.name) or IsSecret(aura.spellId) then return nil end
    if NAMES[group][aura.name] or IDS[group][aura.spellId] then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Partner
-- DB.partner = partner ustawiony recznie (/duet partner), wspolny dla konta.
-- P.name     = partner wykryty automatycznie w tej sesji (nie zapisujemy go).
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
  -- nikt jeszcze nie odpowiedzial: w party (nie w raidzie) bierzemy pierwsza osobe
  if not IsInRaid() and UnitExists("party1") then return "party1" end
end

local function PartnerName()
  local u = PartnerUnit()
  return DB.partner or P.name or (u and UnitName(u)) or "partner"
end

---------------------------------------------------------------------------
-- Komunikacja (addon messages)
-- Limit serwera: ~10 wiadomosci na prefix, odnawia sie 1/s. Trzymamy sie ponizej,
-- sprawdzamy wynik wysylki i wstrzymujemy kolejke, gdy klient blokuje addon chat
-- (encounter / restrykcje 1.60.x).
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

-- zwraca true, gdy wiadomosc mozna zdjac z kolejki (wyslana albo nie ma sensu ponawiac)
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
    tokens = 0 -- serwer/klient powiedzial "za szybko" albo blokada: odczekaj
  end
end)

-- wiadomosci, ktore mozna wyrzucic przy zatorze (i tak przyjda w nastepnej synchronizacji)
local DROPPABLE = { GS = true, GD = true, ST = true, PO = true }
-- msg musi byc juz oczyszczony (pola przez Clean, separator "^"); front = na poczatek kolejki
local function Enqueue(msg, front)
  if not IsInGroup() then return end
  msg = Utf8Cut(msg, 250)
  local kind = msg:match("^[^%^]*")
  for i, m in ipairs(queue) do
    if m == msg then return end                                 -- ta sama wiadomosc juz czeka
    if kind == "ST" and m:match("^ST%^") then queue[i] = msg return end -- czekajacy status: tylko najnowszy
    if kind == "PO" and m:match("^PO%^") then queue[i] = msg return end -- pozycja: tylko najnowsza
  end
  if #queue >= 80 then                                          -- bezpiecznik: wyrzuc najstarsza "zbedna"
    for i, m in ipairs(queue) do
      if DROPPABLE[m:match("^[^%^]*")] then table.remove(queue, i) break end
    end
    if #queue >= 80 then return end                             -- nadal pelno: nie rosnij bez konca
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
-- Status (XP, poziom, mana takze w formie druida)
---------------------------------------------------------------------------
local lastStatus, lastStatusAt = nil, 0
local function SendStatus(force)
  if not IsInGroup() then return end
  local manaType = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
  local mana, manaMax = Num(UnitPower("player", manaType)), Num(UnitPowerMax("player", manaType))
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  local rested = GetXPExhaustion and GetXPExhaustion()
  -- cos jest "secret" (walka): nie wysylamy zer, partner zachowa ostatni status; wyslemy po walce
  if not mana or not manaMax or not xp or not xpMax or IsSecret(rested) then return end
  local fields = { "ST", UnitLevel("player"), xp, xpMax, Num(rested) or 0, mana, manaMax, myClass }
  for i = 1, #fields do fields[i] = Clean(fields[i]) end
  local st = table.concat(fields, "^")
  -- bez zmian wysylamy co najwyzej raz na minute (oszczedza limit wiadomosci)
  if not force and st == lastStatus and GetTime() - lastStatusAt < 60 then return end
  lastStatus, lastStatusAt = st, GetTime()
  Enqueue(st)
end

---------------------------------------------------------------------------
-- Pingi
---------------------------------------------------------------------------
local PINGS = {
  czekaj = "CZEKAJ!",
  gotowe = "GOTOWE, lecimy!",
  mana   = "Potrzebuje many / pije",
  chodz  = "Chodz do mnie!",
  pull   = "PULLUJE!",
  innervate = "Innervate prosze!",
  sos    = "RATUNKU!!!",
}
local lastPingShown = {}
local function ShowPing(from, kind)
  local txt = PINGS[kind]
  if not txt then return end
  if kind == "sos" then
    -- czerwony, glosniejszy alarm
    if RaidNotice_AddMessage and RaidWarningFrame then
      RaidNotice_AddMessage(RaidWarningFrame, "|cffff2020" .. from .. ": " .. txt .. "|r", { r = 1, g = 0.1, b = 0.1 })
    else
      BigText(from .. ": " .. txt)
    end
    Sound(SOUNDKIT and SOUNDKIT.RAID_WARNING)
    Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3)
    Print("|cffff2020" .. from .. " wola o pomoc!|r")
    return
  end
  BigText(from .. ": " .. txt)
  Sound()
end
local lastPingFeedback = 0
local function Ping(kind)
  if not PINGS[kind] then Print("Nieznany ping. Dostepne: czekaj, gotowe, mana, chodz, pull, innervate, sos") return end
  if not IsInGroup() then
    ShowPing("(test, brak party) " .. myName, kind)
    return
  end
  Enqueue("PG^" .. Clean(kind), true)                          -- pings jump the queue
  -- informacja zwrotna u nadawcy
  local who = (P.name or DB.partner or "partner")
  UIErrorsFrame:AddMessage("Wyslano do " .. who .. ": " .. PINGS[kind], 0.4, 0.8, 1)
  if not P.version and GetTime() - lastPingFeedback > 20 then
    lastPingFeedback = GetTime()
    Print("|cffff8800" .. who .. " nie odpowiada z Duet Forever. Ping dojdzie tylko, jesli ma zainstalowany i wlaczony addon (i jestescie w party).|r")
  end
end

---------------------------------------------------------------------------
-- Wspolne cele
-- Usuniety cel zostaje jako "nagrobek" (deleted = czas), zeby synchronizacja
-- od partnera, ktory byl offline, nie przywrocila go.
---------------------------------------------------------------------------
local TOMBSTONE_DAYS = 30
-- partner na 0.2.0 nie zna GS ani paczkowanych QI: wtedy mowimy po staremu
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
local RefreshUI -- deklaracja w przod
local dirty = true
local function MarkDirty() dirty = true end

local function ValidGoalId(id) return type(id) == "string" and id:match("^%d+$") and #id <= 16 end

local function AddGoal(text)
  text = Utf8Cut(Clean(text), 180)
  if text == "" then Print("Podaj tresc celu, np. /duet cel Zrobic Deadmines") return end
  local id = string.format("%d%03d", time(), math.random(0, 999))
  DB.goals[id] = { text = text, done = false, by = myName }
  Send("GA", id, 0, myName, text)
  Print("Dodano cel: " .. text)
  MarkDirty()
end
local function ToggleGoal(n)
  local g = SortedGoals()[tonumber(n or 0) or 0]
  if not g then Print("Nie ma celu o numerze " .. tostring(n)) return end
  g.done = not g.done
  Send("GA", g.id, g.done and 1 or 0, g.by or myName, g.text)
  Print((g.done and "Zrobione: " or "Znowu do zrobienia: ") .. g.text)
  MarkDirty()
end
local function DeleteGoal(n)
  local g = SortedGoals()[tonumber(n or 0) or 0]
  if not g then Print("Nie ma celu o numerze " .. tostring(n)) return end
  DB.goals[g.id] = { deleted = time() }
  Send("GD", g.id)
  Print("Usunieto cel: " .. g.text)
  MarkDirty()
end
local function ListGoals()
  local list = SortedGoals()
  if #list == 0 then Print("Brak wspolnych celow. Dodaj: /duet cel <tekst>") return end
  for i, g in ipairs(list) do
    Print(string.format("%d. %s%s |cff888888(%s)|r", i, g.done and "|cff00ff00[x]|r " or "[ ] ", g.text, g.by or "?"))
  end
end
-- GS = synchronizacja (laczenie: "zrobione" wygrywa), GA = jawna zmiana (nadpisuje)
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
-- Porownanie questow (czego brakuje komu) - nie dubluje Questie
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

-- QI niesie kilka questow naraz: QI^id^done^tytul^id^done^tytul...
-- (pojedyncza trojka jest zgodna z 0.2.0)
local lastQuestReply, questReplyPending = -100, false
local function SendQuests()
  if questReplyPending then return end
  local wait = 10 - (GetTime() - lastQuestReply)
  if wait > 0 then                       -- za czesto: odpowiedz pozniej, ale odpowiedz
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

local wantDiff = false   -- czas zadania (GetTime) albo false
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
      onlyThem[#onlyThem + 1] = q.title .. (IsDoneByMe(id) and " |cff888888(ty juz zrobiles)|r" or "")
    end
  end
  Print(string.format("Wspolne questy: %d", both))
  Print("|cffffd100Masz tylko Ty|r (" .. #onlyMe .. "): " .. (#onlyMe > 0 and table.concat(onlyMe, ", ") or "-"))
  Print("|cffffd100Ma tylko " .. name .. "|r (" .. #onlyThem .. "): " .. (#onlyThem > 0 and table.concat(onlyThem, ", ") or "-"))
  local ready = {}
  for _, q in pairs(theirs) do if q.done then ready[#ready + 1] = q.title end end
  if #ready > 0 then Print(name .. " ma gotowe do oddania: " .. table.concat(ready, ", ")) end
end
local function RequestDiff()
  if not IsInGroup() then Print("Musisz byc w party z partnerem.") return end
  if ChatLocked() then Print("Addon chat jest teraz zablokowany (walka z bossem). Sprobuj po walce.") return end
  local my = GetTime()
  wantDiff = my
  Enqueue("QR", true)
  Print("Pytam " .. PartnerName() .. " o liste questow...")
  C_Timer.After(45, function()
    if wantDiff == my then
      Print(PartnerName() .. " jeszcze nie odpowiedzial. Pokaze wynik, gdy przyjdzie (czy ma wlaczony Duet Forever?).")
    end
  end)
end

---------------------------------------------------------------------------
-- Odbior wiadomosci (wszystko od partnera traktujemy jak niezaufane dane)
---------------------------------------------------------------------------
local VALID_CHAN = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
local lastHelloReply, helloReplyPending = -100, false

local function NumIn(v, lo, hi)
  v = tonumber(v)
  if not v or v ~= v or v < lo or v > hi then return nil end
  return v
end

local function ResetPartnerState()
  P = { quests = {} }
  wantDiff = false
end

local function OnAddonMessage(prefix, text, channel, sender)
  if prefix ~= PREFIX or IsSecret(text) or IsSecret(sender) or not VALID_CHAN[channel] then return end
  if type(text) ~= "string" or type(sender) ~= "string" then return end
  local name = Ambiguate(sender, "none")
  if SameName(name, myName) then return end
  if not UnitByName(name) then return end                       -- tylko ktos z naszej grupy
  if DB.partner and not SameName(name, DB.partner) then return end
  if not DB.partner then
    if P.name and not SameName(P.name, name) and UnitByName(P.name) then return end -- mamy juz partnera w tej sesji
    if not SameName(P.name, name) then
      if P.name then ResetPartnerState() end -- zmiana partnera; pierwsze wykrycie nie kasuje zadania /duet questy
      P.name = name
      Print("Partner w tej sesji: " .. name .. " (na stale: /duet partner " .. name .. ")")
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
    if g and g.deleted then return end              -- usuniety u nas: nie wskrzeszamy
    local done = a[3] == "1"
    if cmd == "GS" and g then done = g.done or done end
    DB.goals[id] = { done = done, by = Utf8Cut(a[4] or "?", 24), text = gtext }
    MarkDirty()
  elseif cmd == "GD" then
    if ValidGoalId(a[2]) then DB.goals[a[2]] = { deleted = time() } MarkDirty() end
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
-- Solo: profil postaci (paladyn / druid) + statystyki sesji
---------------------------------------------------------------------------
local XPS = { gained = 0 }
local function TrackXP()
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  if not xp or not xpMax or xpMax <= 0 then return end   -- przy logowaniu bywa 0/0
  if XPS.last then
    local gain = xp - XPS.last
    if gain < 0 then gain = (XPS.lastMax or 0) - XPS.last + xp end -- awans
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
  if secs < 120 then return "XP/h: zbieram dane..." end
  local perHour = XPS.gained / secs * 3600
  local xp, xpMax = Num(UnitXP("player")), Num(UnitXPMax("player"))
  local eta = ""
  if xp and xpMax and perHour > 0 then
    local mins = math.ceil((xpMax - xp) / perHour * 60)
    eta = mins >= 60 and string.format(", poziom za ~%dh %02dmin", math.floor(mins / 60), mins % 60)
                     or string.format(", poziom za ~%d min", mins)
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


-- Linie profilu postaci: dzialaja zawsze, takze bez partnera
local function ProfileLines()
  local lines = {}
  if not CDB.solo then return lines end
  local fight = InCombat()

  if not fight then
    local hp = Pct(UnitHealth("player"), UnitHealthMax("player"))
    local manaType = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
    local mana = Pct(UnitPower("player", manaType), UnitPowerMax("player", manaType))
    if myClass == "PALADIN" then
      if Knows(19740) and HasAura("player", "blessing") == false then lines[#lines + 1] = "Brak blogoslawienstwa na sobie" end
      if Knows(465) and HasAura("player", "aura") == false then lines[#lines + 1] = "Wlacz Aure (np. Devotion Aura)" end
      if hp and hp < 50 then lines[#lines + 1] = "|cffff8800HP " .. math.floor(hp) .. "%: Holy Light / Flash of Light przed pullem|r" end
      if mana and mana < 35 then lines[#lines + 1] = "|cff66aaffMana " .. math.floor(mana) .. "%: napij sie przed pullem|r" end
    elseif myClass == "DRUID" then
      if Knows(1126) and HasAura("player", "wild") == false then lines[#lines + 1] = "Brak Mark of the Wild na sobie" end
      if Knows(467) and HasAura("player", "thorns") == false then lines[#lines + 1] = "Brak Thorns na sobie" end
      if Knows(16864) and HasAura("player", "omen") == false then lines[#lines + 1] = "Brak Omen of Clarity" end
      if hp and hp < 50 then lines[#lines + 1] = "|cffff8800HP " .. math.floor(hp) .. "%: wyjdz z formy, Regrowth / Rejuvenation|r" end
      if mana and mana < 35 then lines[#lines + 1] = "|cff66aaffMana " .. math.floor(mana) .. "%: napij sie, zanim wejdziesz w Cat Form|r" end
    end
  end

  local free = FreeBagSlots()
  if free and free <= 3 then lines[#lines + 1] = "|cffff8800Torby: " .. free .. " wolne miejsca|r" end
  local dur = LowestDurability()
  if dur and dur < 25 then lines[#lines + 1] = "|cffff4040Napraw ekwipunek (" .. math.floor(dur) .. "%)|r" end
  local ready = 0
  for _, q in pairs(MyQuests()) do if q.done then ready = ready + 1 end end
  if ready > 0 then lines[#lines + 1] = "|cff00ff00Questy do oddania: " .. ready .. "|r" end
  local rate = XpRateText()
  if rate then lines[#lines + 1] = "|cffaaaaaa" .. rate .. "|r" end
  return lines
end

local lastSealWarnTarget
-- withPartner = false: tylko przypomnienie o sealu (tryb solo)
local function Reminders(withPartner)
  local lines = {}
  local unit = withPartner and PartnerUnit() or nil
  local pname = unit and UnitName(unit) or nil
  if IsSecret(pname) then pname = PartnerName() end

  if unit then
    local dead = UnitIsDeadOrGhost(unit)
    if not IsSecret(dead) and dead then
      lines[#lines + 1] = "|cffff4040" .. pname .. " nie zyje!|r" .. (myClass == "PALADIN" and " Redemption!" or "")
    end
    if DB.buffs and not InCombat() then
      if myClass == "PALADIN" and Knows(19740) and HasAura(unit, "blessing") == false then
        lines[#lines + 1] = "Daj blogoslawienstwo: " .. pname
      elseif myClass == "DRUID" and Knows(1126) and HasAura(unit, "wild") == false then
        lines[#lines + 1] = "Daj Mark of the Wild: " .. pname
      end
      if P.class == "DRUID" and HasAura(unit, "prowl") then
        lines[#lines + 1] = "|cffaaaaff" .. pname .. " skrada sie (Prowl), nie pulluj|r"
      end
    end
  end

  if myClass == "PALADIN" and DB.seal and not InCombat() and UnitExists("target")
     and ns.Flag(UnitCanAttack, "player", "target") and ns.Flag(UnitIsDead, "target") == false and HasAura("player", "seal") == false then
    lines[#lines + 1] = "|cffffd100Brak Seala!|r"
    local guid = UnitGUID("target")
    if not IsSecret(guid) and guid ~= lastSealWarnTarget then
      lastSealWarnTarget = guid
      Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3)
    end
  end
  return lines
end

---------------------------------------------------------------------------
-- Okno
---------------------------------------------------------------------------
local F = CreateFrame("Frame", "DuetForeverFrame", UIParent, "BackdropTemplate")
F:SetSize(230, 200)
F:SetPoint("LEFT", UIParent, "LEFT", 30, 80)
F:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
F:SetBackdropColor(0, 0, 0, 0.75)
F:SetMovable(true)
F:SetClampedToScreen(true)
F:EnableMouse(true)
F:RegisterForDrag("LeftButton")
F:SetScript("OnDragStart", F.StartMoving)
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
  local s = CreateFrame("StatusBar", nil, F)
  s:SetPoint("TOPLEFT", 10, y)
  s:SetPoint("RIGHT", -10, 0)
  s:SetHeight(12)
  s:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  s:SetStatusBarColor(r, g, b)
  s:SetMinMaxValues(0, 1)
  s:SetValue(0)
  local bg = s:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.15, 0.15, 0.15, 0.8)
  s.text = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  s.text:SetPoint("CENTER")
  return s
end

F.title  = Text(F, "GameFontNormal", -8)
F.hp     = Bar(-26, 0.1, 0.8, 0.1)
F.power  = Bar(-40, 0.2, 0.4, 1)
F.extra  = Text(F, nil, -56)
F.xp     = Text(F, nil, -56)
F.alerts = Text(F, nil, -56)
F.goals  = Text(F, nil, -56)
-- kazda linia pod poprzednia, wysokosc okna liczona w RefreshUI
F.xp:SetPoint("TOPLEFT", F.extra, "BOTTOMLEFT", 0, -3)
F.alerts:SetPoint("TOPLEFT", F.xp, "BOTTOMLEFT", 0, -5)
F.goals:SetPoint("TOPLEFT", F.alerts, "BOTTOMLEFT", 0, -5)
local function Layout()
  local h = F.topOffset or 56
  for _, fs in ipairs({ F.extra, F.xp, F.alerts, F.goals }) do
    local t = fs:GetText()
    h = h + ((t and t ~= "") and fs:GetStringHeight() or 0) + 5
  end
  F:SetHeight(h + (F.bottomPad or 34))
end

local pingButtons = {}
local buttons = { { "Czekaj", "czekaj" }, { "Gotowe", "gotowe" }, { "Mana", "mana" }, { "Chodz", "chodz" }, { "Pull", "pull" } }
-- szerokosc przycisku liczona z napisu, zeby nic nie wychodzilo poza ramke
local prevBtn, rowWidth = nil, 8
for i, b in ipairs(buttons) do
  local btn = CreateFrame("Button", nil, F, "UIPanelButtonTemplate")
  btn:SetText(b[1])
  local fs = btn:GetFontString()
  fs:SetFontObject("GameFontHighlightSmall")
  local w = math.max(38, math.ceil((fs:GetStringWidth() or 30) + 14))
  btn:SetSize(w, 20)
  if prevBtn then btn:SetPoint("LEFT", prevBtn, "RIGHT", 2, 0) else btn:SetPoint("BOTTOMLEFT", 8, 7) end
  btn:SetScript("OnClick", function() Ping(b[2]) end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Ping: " .. PINGS[b[2]])
    GameTooltip:AddLine("Partner widzi duzy napis z dzwiekiem (musi miec Duet Forever).", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  pingButtons[#pingButtons + 1] = btn
  prevBtn, rowWidth = btn, rowWidth + w + 2
end
F:SetWidth(math.max(230, rowWidth + 6))
-- SOS: czerwony przycisk w rogu panelu
do
  local sos = CreateFrame("Button", nil, F, "UIPanelButtonTemplate")
  sos:SetSize(36, 18)
  sos:SetPoint("TOPRIGHT", -6, -5)
  sos:SetText("|cffff3030SOS|r")
  sos:GetFontString():SetFontObject("GameFontNormalSmall")
  sos:SetScript("OnClick", function() Ping("sos") end)
  sos:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Ratunku!")
    GameTooltip:AddLine("Partner dostaje duzy czerwony alarm z dzwiekiem.", 1, 1, 1, true)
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
  -- wartosci moga byc "secret": podajemy je dalej bez porownan i arytmetyki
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
  return unit ~= nil -- auto: duet tylko gdy partner jest w party
end

function RefreshUI()
  dirty = false
  if not DB or not CDB then return end
  if F:IsShown() ~= DB.shown then F:SetShown(DB.shown) end
  if not DB.shown then                            -- ukryte okno: liczymy tylko alarm seala
    if myClass == "PALADIN" and DB.seal then Reminders(false) end
    return
  end
  local unit = PartnerUnit()
  local duet = IsDuet(unit)
  F.hp:SetShown(duet)
  F.power:SetShown(duet)
  for _, b in ipairs(pingButtons) do b:SetShown(duet) end
  F.topOffset = duet and 56 or 26
  F.extra:ClearAllPoints()
  F.extra:SetPoint("TOPLEFT", 10, -F.topOffset)
  F.extra:SetPoint("RIGHT", -10, 0)
  F.bottomPad = duet and 34 or 10
  local name = unit and UnitName(unit) or DB.partner or P.name
  if IsSecret(name) then name = PartnerName() end
  if not duet then
    local classLabel = ({ PALADIN = "Paladyn", DRUID = "Druid feral" })[myClass] or ""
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
      elseif not IsSecret(inRange) then status = inRange and " |cff00ff00blisko|r" or " |cffff8800daleko|r" end
    else
      status = " |cff888888poza party|r"
    end
    F.title:SetText("Duet: " .. ClassColor(class) .. name .. "|r" .. status)
  else
    F.title:SetText("Duet: zapros partnera do party")
  end

  -- mana druida w formie kota/niedzwiedzia (z wiadomosci addonu)
  if duet and P.class == "DRUID" and P.mana and P.manaMax and P.manaMax > 0 then
    F.extra:SetText(string.format("Mana w formie: %d / %d", math.floor(P.mana), math.floor(P.manaMax)))
  else
    F.extra:SetText("")
  end

  local myLvl = UnitLevel("player")
  local xpLine = "Ty: " .. XpText(myLvl, Num(UnitXP("player")), Num(UnitXPMax("player")))
  if duet and P.level then
    xpLine = xpLine .. "   " .. (name or "Partner") .. ": " .. XpText(P.level, P.xp, P.xpMax)
    if math.abs(P.level - myLvl) >= 2 then xpLine = xpLine .. "\n|cffff8800Roznica poziomow: " .. math.abs(P.level - myLvl) .. "|r" end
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
  F.goals:SetText(#open > 0 and ("|cffffd100Cele:|r\n" .. table.concat(open, "\n")) or "|cff888888Cele: /duet cel <tekst>|r")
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
-- Gdzie jest partner: strzalka na ekranie, znacznik na mapie swiata i minimapie
-- Pozycje bierzemy z C_Map dla czlonka party; gdy gra jej nie poda,
-- uzywamy pozycji wyslanej przez addon partnera (PO co ~3 s w ruchu).
-- W lochach gra nie podaje pozycji: wtedy strzalka pokazuje tylko "w lochu".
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

-- przelicz pozycje z jednej mapy na inna (przez wspolrzedne swiata)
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

-- pozycja partnera na podanej mapie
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
  if ok and m and not IsSecret(m) then return m end
end

-- odleglosc w jardach i kat (jak GetPlayerFacing: 0 = polnoc, przeciwnie do wskazowek zegara)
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
  local dx, dy = (tx - px) * w, (ty - py) * h -- dx: wschod, dy: poludnie
  return math.sqrt(dx * dx + dy * dy), math.atan2(-dx, -dy)
end

-- wysylka wlasnej pozycji (poza lochami, tylko gdy sie ruszamy)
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

-- 1) strzalka na ekranie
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
  local mode = CDB.arrow or "auto" -- auto = gdy dalej niz 40 jardow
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
      A.dist:SetText(inInst and "w lochu: brak pozycji" or "brak pozycji")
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

-- 2) znacznik na mapie swiata (duza pinezka w kolorze klasy z pulsem)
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
  pin.dot:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask") -- biale kolko, barwione na kolor klasy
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

-- 3) minimapa: wyrazna ikona, na krawedzi gdy partner jest poza zasiegiem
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
-- Paladyn: licznik seala (ikona z odliczaniem + pasek)
-- W walce aury sa "secret", wiec czas liczymy od rzucenia seala
-- (UNIT_SPELLCAST_SUCCEEDED gracza), a poza walka korygujemy z aury.
-- Judgement zuzywa seal.
---------------------------------------------------------------------------
local SEAL_DURATION = 30
local JUDGEMENT = 20271
local SL -- ramka licznika
local seal = { expires = nil, duration = SEAL_DURATION, icon = nil, name = nil }

local function SealSpellInfo(spellID)
  if not spellID or IsSecret(spellID) then return nil end
  if IDS.seal and IDS.seal[spellID] then return true end
  local n = SpellName(spellID)
  if n and not IsSecret(n) and NAMES.seal and NAMES.seal[n] then return true end
  return false
end

local function SealTexture(spellID)
  return (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)) or (GetSpellTexture and GetSpellTexture(spellID))
end

-- poza walka: odczyt prawdziwego czasu z aury
local function SyncSealFromAura()
  if InCombat() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  for i = 1, 40 do
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not aura then break end
    if IsSecret(aura.name) or IsSecret(aura.spellId) then return end
    if NAMES.seal[aura.name] or IDS.seal[aura.spellId] then
      local exp, dur = Num(aura.expirationTime), Num(aura.duration)
      if exp and exp > 0 then seal.expires, seal.duration = exp, (dur and dur > 0) and dur or SEAL_DURATION end
      seal.icon, seal.name = aura.icon, aura.name
      return
    end
  end
  seal.expires = nil -- brak seala
end

local function SealColor(left)
  if left > 10 then return 1, 0.82, 0.2 end -- zloty
  if left > 5 then return 1, 0.5, 0.1 end   -- pomaranczowy
  return 1, 0.15, 0.1                       -- czerwony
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
    -- puls ponizej 5 s
    SL.glow:SetAlpha(left <= 5 and (0.35 + 0.35 * math.sin(GetTime() * 8)) or 0)
    if left <= 5 and not warned5 then warned5 = true if CDB.sealSound then Sound(SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_2) end end
    if left > 5 then warned5 = false end
  elseif InCombat() then
    -- w walce bez seala: wyszarzona ikona i czerwony napis
    if not SL:IsShown() then SL:Show() end
    SL.icon:SetDesaturated(true)
    SL.icon:SetVertexColor(1, 0.4, 0.4)
    SL.bar:SetValue(0)
    SL.time:SetText("")
    SL.name:SetText("|cffff3030BRAK SEALA|r")
    SL.glow:SetAlpha(0.5 + 0.3 * math.sin(GetTime() * 6))
  else
    if SL:IsShown() then SL:Hide() end
  end
end

local function OnPlayerCast(spellID)
  if SealSpellInfo(spellID) then
    seal.expires, seal.duration = GetTime() + SEAL_DURATION, SEAL_DURATION
    seal.icon = SealTexture(spellID) or seal.icon
    seal.name = SpellName(spellID) or seal.name
    warned5 = false
    -- poza walka zaraz poprawimy z aury (czas z Forever, jesli inny niz 30 s)
    C_Timer.After(0.3, SyncSealFromAura)
  elseif spellID == JUDGEMENT and not IsSecret(spellID) then
    seal.expires = nil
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
  -- ikona z ramka
  SL.icon = SL:CreateTexture(nil, "ARTWORK")
  SL.icon:SetSize(36, 36)
  SL.icon:SetPoint("LEFT", 2, 0)
  SL.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  SL.icon:SetTexture(134400)
  local iconBorder = CreateFrame("Frame", nil, SL, "BackdropTemplate")
  iconBorder:SetPoint("TOPLEFT", SL.icon, -2, 2)
  iconBorder:SetPoint("BOTTOMRIGHT", SL.icon, 2, -2)
  iconBorder:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10 })
  iconBorder:SetBackdropBorderColor(1, 0.82, 0.2, 0.9)
  -- swiecenie przy koncu
  SL.glow = SL:CreateTexture(nil, "OVERLAY")
  SL.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  SL.glow:SetBlendMode("ADD")
  SL.glow:SetVertexColor(1, 0.3, 0.1)
  SL.glow:SetSize(70, 70)
  SL.glow:SetPoint("CENTER", SL.icon, "CENTER")
  SL.glow:SetAlpha(0)
  -- pasek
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
  barBorder:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.9)
  SL.name = SL:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  SL.name:SetPoint("BOTTOMLEFT", SL.bar, "TOPLEFT", 1, 3)
  SL.time = SL:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  SL.time:SetPoint("BOTTOMRIGHT", SL.bar, "TOPRIGHT", -1, 1)
  -- przesuwanie: Shift + przeciagnij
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

-- ramka do odswiezania (dziala tez, gdy licznik jest ukryty)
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
-- Druid: pasek many w formie kota/niedzwiedzia (osobny, przesuwany)
-- Mana gracza moze byc "secret" w walce: podajemy ja do paska bez liczenia.
---------------------------------------------------------------------------
local CM -- pasek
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
  if form == nil then return end -- nie wiemy: zostaw jak jest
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
  border:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.9)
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
-- Paladyn: przycisk "najlepszy blessing dla klasy celu"
-- Zwykle makro nie umie sprawdzic klasy celu, wiec robimy secure button.
-- Atrybuty mozna zmieniac tylko poza walka; w walce zostaje ostatni wybor,
-- dlatego czlonka grupy wiazemy na stale z jego tokenem (party1 itd.), a nie "target".
---------------------------------------------------------------------------
local BLESS = { might = 19740, wisdom = 19742, kings = 20217, salvation = 1038, light = 19977, sanctuary = 20911 }
local BLESS_DEFAULT = {
  WARRIOR = "might", ROGUE = "might", DRUID = "might", -- Julcia gra feralem
  HUNTER = "wisdom", MAGE = "wisdom", WARLOCK = "wisdom", PRIEST = "wisdom", SHAMAN = "wisdom", PALADIN = "wisdom",
  SELF = "might",
}
local BB -- przycisk
local blessPending = false

local function BlessingFor(unit)
  local key
  if unit == "player" then key = "SELF" else key = select(2, UnitClass(unit)) end
  local choice = (CDB.bless and CDB.bless[key]) or BLESS_DEFAULT[key] or "might"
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
    if BB.lockedUnit == "target" and BB:IsShown() then BB.label:SetText("(walka)") end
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
  local who = unit == "player" and "ty" or (UnitName(unit) or "?")
  BB.label:SetText(who)
  BB.info = (name or choice) .. " -> " .. who
end

local function CreateBlessButton()
  if myClass ~= "PALADIN" or BB then return end
  if InCombatLockdown() then blessPending = true return end -- /reload w walce: tworzymy po walce
  blessPending = false
  BB = CreateFrame("Button", "DuetBlessingButton", UIParent, "SecureActionButtonTemplate")
  BB:SetSize(34, 34)
  BB:SetClampedToScreen(true)
  if CDB.blessPos then BB:SetPoint(CDB.blessPos[1], UIParent, CDB.blessPos[2], CDB.blessPos[3], CDB.blessPos[4])
  else BB:SetPoint("CENTER", UIParent, "CENTER", -200, -150) end
  BB:RegisterForClicks("AnyUp", "AnyDown")
  BB:SetAttribute("useOnKeyDown", false) -- dziala na puszczenie: myszka i /click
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
    GameTooltip:AddLine("Duet: najlepszy blessing")
    GameTooltip:AddLine(self.info or "", 1, 1, 1)
    if InCombatLockdown() then GameTooltip:AddLine("W walce zostaje wybor sprzed walki", 1, 0.5, 0) end
    GameTooltip:AddLine("Shift + przeciagnij, aby przesunac", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  BB:SetScript("OnLeave", function() GameTooltip:Hide() end)
  UpdateBlessButton()
end

local function BlessCommand(rest)
  local cls, choice = rest:match("^(%S+)%s+(%S+)$")
  local map = { wojownik = "WARRIOR", lotr = "ROGUE", druid = "DRUID", lowca = "HUNTER", mag = "MAGE", warlock = "WARLOCK",
                kaplan = "PRIEST", szaman = "SHAMAN", paladyn = "PALADIN", ja = "SELF" }
  if cls and map[cls:lower()] and BLESS[choice:lower()] then
    CDB.bless = CDB.bless or {}
    CDB.bless[map[cls:lower()]] = choice:lower()
    Print("Blessing dla " .. cls .. ": " .. (SpellName(BLESS[choice:lower()]) or choice))
    if InCombatLockdown() then Print("Przycisk zmieni sie po walce.") end
    UpdateBlessButton()
  else
    Print("Uzycie: /duet bless <klasa> <might/wisdom/kings/salvation/light/sanctuary>")
    Print("Klasy: wojownik, lotr, druid, lowca, mag, warlock, kaplan, szaman, paladyn, ja")
    Print("Makro na klawisz: /click DuetBlessingButton LeftButton")
    for k, v in pairs(BLESS_DEFAULT) do
      local c = (CDB.bless and CDB.bless[k]) or v
      Print("  " .. k .. ": " .. c)
    end
  end
end

---------------------------------------------------------------------------
-- Zdarzenia
---------------------------------------------------------------------------
local E = CreateFrame("Frame")
local statusTimer, refreshTimer = 0, 0
E:SetScript("OnUpdate", function(_, dt)
  statusTimer = statusTimer + dt
  if statusTimer > 15 then statusTimer = 0 SendStatus() end
  refreshTimer = refreshTimer + dt
  -- zdarzenia tylko oznaczaja "do odswiezenia"; rysujemy max 5x/s, a i tak co 1 s (zasieg, status)
  if (dirty and refreshTimer > 0.2) or refreshTimer > 1 then refreshTimer = 0 RefreshUI() end
end)

-- wiele GROUP_ROSTER_UPDATE pod rzad = jedno HI
local helloScheduled = false
local shiftStatusPending = false
local function Hello()
  helloScheduled = false
  -- cele wysylamy w odpowiedzi na HI partnera, gdy znamy juz jego wersje
  if IsInGroup() then Send("HI", VERSION, myClass, "1") SendStatus(true) end
end
local function ScheduleHello()
  if helloScheduled then return end
  helloScheduled = true
  C_Timer.After(2, Hello)
end

local function OnRoster()
  -- partner z tej sesji wyszedl z grupy: czyscimy jego dane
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
    -- 0.2.0 zapisywal automatycznie wykrytego partnera na stale; od 0.2.1 tylko reczny wybor
    if (DB.schema or 1) < 2 then
      if DB.partner then Print("Partner nie jest juz zapamietywany automatycznie. Na stale: /duet partner " .. DB.partner) end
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
    for _, fn in ipairs(ns.onLoad) do local ok, err = pcall(fn) if not ok then Print("Blad modulu: " .. tostring(err)) end end
    Print("v" .. VERSION .. " zaladowany. /duet pomoc")
  elseif not DB then
    return -- zdarzenia przed zaladowaniem zapisanych ustawien
  elseif event == "CHAT_MSG_ADDON" then
    if ... == PREFIX then OnAddonMessage(...) end
    return
  elseif event == "UNIT_AURA" then
    if SL and ... == "player" then SyncSealFromAura() end
    if IsWatchedUnit(...) then MarkDirty() end
    return
  elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UNIT_DISPLAYPOWER" then
    if event == "UPDATE_SHAPESHIFT_FORM" or ... == "player" then UpdateCatMana() end
    -- partner widzi mane w formie szybciej (max 1 status na 3 s, kolejka trzyma tylko najnowszy)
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
-- UNIT_DISPLAYPOWER tylko dla gracza (inaczej leci dla kazdej jednostki w okolicy)
if E.RegisterUnitEvent then
  pcall(E.RegisterUnitEvent, E, "UNIT_DISPLAYPOWER", "player")
  pcall(E.RegisterUnitEvent, E, "UNIT_SPELLCAST_SUCCEEDED", "player")
else
  pcall(E.RegisterEvent, E, "UNIT_DISPLAYPOWER")
  pcall(E.RegisterEvent, E, "UNIT_SPELLCAST_SUCCEEDED")
end

---------------------------------------------------------------------------
-- Komendy
---------------------------------------------------------------------------
local function Toggle(key, arg, label)
  if arg == "on" then DB[key] = true elseif arg == "off" then DB[key] = false else DB[key] = not DB[key] end
  Print(label .. ": " .. (DB[key] and "wlaczone" or "wylaczone"))
  RefreshUI()
end

-- "julcia" -> "Julcia" (realm zostaje bez zmian)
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
SlashCmdList.DUETFOREVER = function(msg)
  if not DB then return end
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "" then DB.shown = not DB.shown RefreshUI()
  elseif ns.slash[cmd] then
    ns.slash[cmd](rest)
  elseif cmd == "partner" then
    DB.partner = NormalizeName(rest)
    ResetPartnerState()
    Print("Partner: " .. (DB.partner or "automatycznie (pierwsza osoba z addonem w grupie, na te sesje)"))
    ScheduleHello()
  elseif cmd == "cel" then AddGoal(rest)
  elseif cmd == "cele" then ListGoals()
  elseif cmd == "ok" then ToggleGoal(rest)
  elseif cmd == "usun" then DeleteGoal(rest)
  elseif cmd == "questy" then RequestDiff()
  elseif cmd == "ping" then Ping(rest:lower())
  elseif cmd == "seal" then Toggle("seal", rest, "Przypomnienie o sealu")
  elseif cmd == "buffy" then Toggle("buffs", rest, "Przypomnienia o buffach")
  elseif cmd == "dzwiek" then Toggle("sound", rest, "Dzwieki")
  elseif cmd == "tryb" then
    rest = rest:lower()
    if rest == "solo" or rest == "duet" or rest == "auto" then CDB.mode = rest end
    Print("Tryb: " .. CDB.mode .. " (auto = okno partnera tylko gdy jest w party)")
    RefreshUI()
  elseif cmd == "solo" then
    if rest == "on" then CDB.solo = true elseif rest == "off" then CDB.solo = false else CDB.solo = not CDB.solo end
    Print("Podpowiedzi profilu postaci: " .. (CDB.solo and "wlaczone" or "wylaczone"))
    RefreshUI()
  elseif cmd == "bless" then BlessCommand(rest)
  elseif cmd == "blessbtn" then
    if InCombatLockdown() then Print("Poza walka, prosze.") return end
    if not BB then Print("Przycisk blessingu jest tylko dla paladyna.") return end
    CDB.blessBtn = CDB.blessBtn == false
    Print("Przycisk blessingu: " .. (CDB.blessBtn and "widoczny" or "ukryty"))
    UpdateBlessButton()
  elseif cmd == "strzalka" then
    rest = rest:lower()
    if rest == "on" or rest == "off" or rest == "auto" then CDB.arrow = rest end
    Print("Strzalka do partnera: " .. (CDB.arrow or "auto") .. " (auto = gdy dalej niz 40 jardow; Shift + przeciagnij, aby przesunac)")
  elseif cmd == "mapa" then
    if rest == "on" then CDB.mapPin = true elseif rest == "off" then CDB.mapPin = false else CDB.mapPin = CDB.mapPin == false end
    Print("Znacznik partnera na mapie i minimapie: " .. (CDB.mapPin ~= false and "wlaczony" or "wylaczony"))
  elseif cmd == "sealtimer" then
    if not SL then Print("Licznik seala jest tylko dla paladyna.") return end
    if rest == "dzwiek" then
      CDB.sealSound = not CDB.sealSound
      Print("Dzwiek 5 s przed koncem seala: " .. (CDB.sealSound and "wlaczony" or "wylaczony"))
      return
    end
    if rest == "on" then CDB.sealTimer = true elseif rest == "off" then CDB.sealTimer = false else CDB.sealTimer = CDB.sealTimer == false end
    Print("Licznik seala: " .. (CDB.sealTimer ~= false and "wlaczony" or "wylaczony") .. " (Shift + przeciagnij, aby przesunac)")
    UpdateSealDisplay()
  elseif cmd == "sealtest" then
    if not SL then Print("Licznik seala jest tylko dla paladyna.") return end
    seal.expires, seal.duration, seal.name = GetTime() + SEAL_DURATION, SEAL_DURATION, "Seal (test)"
    warned5 = false
    Print("Testowy seal na 30 s")
  elseif cmd == "kotmana" then
    if not CM then Print("Pasek many w formie jest tylko dla druida.") return end
    if rest == "on" then CDB.catMana = true elseif rest == "off" then CDB.catMana = false else CDB.catMana = CDB.catMana == false end
    Print("Pasek many w formie kota/niedzwiedzia: " .. (CDB.catMana ~= false and "wlaczony" or "wylaczony") .. " (Shift + przeciagnij, aby przesunac)")
    UpdateCatMana()
  elseif cmd == "xpreset" then
    XPS.gained, XPS.start = 0, nil
    Print("Licznik XP/h wyzerowany")
  elseif cmd == "reset" then
    DB.pos = nil F:ClearAllPoints() F:SetPoint("LEFT", UIParent, "LEFT", 30, 80)
    Print("Pozycja okna przywrocona")
  else
    Print("Komendy:")
    Print("/duet - pokaz/ukryj okno (przeciagnij myszka, aby przesunac)")
    Print("/duet partner <Imie> - ustaw partnera na stale (puste = automatycznie)")
    Print("/duet cel <tekst>, /duet cele, /duet ok <nr>, /duet usun <nr> - wspolne cele")
    Print("/duet questy - porownaj questy z partnerem")
    Print("/duet ping czekaj / gotowe / mana / chodz / pull / innervate / sos")
    Print("/duet seal, /duet buffy, /duet dzwiek [on/off] - przypomnienia")
    Print("/duet tryb auto / solo / duet - kiedy pokazywac okno partnera")
    Print("/duet solo [on/off] - podpowiedzi profilu postaci, /duet xpreset - zeruj XP/h")
    if myClass == "DRUID" then Print("/duet kotmana [on/off] - pasek many w formie kota/niedzwiedzia") end
    Print("/duet strzalka auto / on / off, /duet mapa [on/off] - gdzie jest partner")
    if myClass == "PALADIN" then Print("/duet sealtimer [on/off/dzwiek], /duet sealtest - licznik seala") end
    if myClass == "PALADIN" then Print("/duet bless - blessing per klasa, /duet blessbtn - pokaz/ukryj przycisk") end
    for _, line in ipairs(ns.help) do Print(line) end
    Print("/duet reset - przywroc pozycje okna")
  end
end

---------------------------------------------------------------------------
-- API dla modulow (Loot.lua, Field.lua, Dungeon.lua): wspolne narzedzia
---------------------------------------------------------------------------
ns.Print, ns.Send, ns.Enqueue, ns.Sound, ns.BigText = Print, Send, Enqueue, Sound, BigText
ns.IsSecret, ns.Num, ns.NumIn, ns.Clean, ns.Utf8Cut, ns.InCombat = IsSecret, Num, NumIn, Clean, Utf8Cut, InCombat
ns.SpellName, ns.Knows, ns.PartnerUnit, ns.PartnerName = SpellName, Knows, PartnerUnit, PartnerName
ns.P, ns.myClass, ns.myName = P, myClass, myName
ns.DB = function() return DB end
ns.CDB = function() return CDB end
ns.MyMap, ns.MapPos = MyMap, MapPos
ns.Frame = F
