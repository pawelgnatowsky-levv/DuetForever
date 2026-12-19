-- Duet Forever: profession cooldown tracker across all characters (alts).
-- DB.profCD["Name-Realm"] = { class = "MAGE", cds = { [label] = readyAt (wall clock, time()) } }
local _, ns = ...
if not ns or not ns.handlers then return end

local M = {}
ns.ProfCD = M
local Print, IsSecret = ns.Print, ns.IsSecret

-- Tracked cooldown spells: [spellId] = label. Spells with the same label share one cooldown entry.
-- Extend this table to track more recipes.
M.TRACKED = {
  [17187] = "Transmute", -- Transmute: Arcanite
  [11479] = "Transmute", -- Transmute: Iron to Gold
  [11480] = "Transmute", -- Transmute: Mithril to Truesilver
  [17559] = "Transmute", [17560] = "Transmute", [17561] = "Transmute", [17562] = "Transmute",
  [17563] = "Transmute", [17564] = "Transmute", [17565] = "Transmute", [17566] = "Transmute", -- elemental
  [18560] = "Mooncloth", -- Mooncloth
}
M.MAX_CHARS = 50
local SCAN_DELAY, THROTTLE = 3, 5

local function DB() return ns.DB() end
local function Store()
  local db = DB()
  if not db then return nil end
  db.profCD = db.profCD or {}
  return db.profCD
end
local function MyKey()
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  return (ns.myName or UnitName("player") or "?") .. "-" .. (realm or ""):gsub("%s", "")
end

local function Known(id)
  local f = IsPlayerSpell or IsSpellKnown
  if not f then return false end
  local ok, res = pcall(f, id)
  return ok and res == true
end

-- seconds remaining for a spell cooldown, 0 when ready, nil when unknown/secret
local function SpellRemaining(id)
  local start, dur
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and type(info) == "table" then start, dur = info.startTime, info.duration end
  elseif GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then start, dur = s, d end
  end
  if start == nil or dur == nil or IsSecret(start) or IsSecret(dur) then return nil end
  start, dur = tonumber(start), tonumber(dur)
  if not start or not dur then return nil end
  if start == 0 or dur == 0 then return 0 end
  -- cooldowns shorter than 2 min are the global cooldown, not a profession cooldown
  if dur <= 120 then return 0 end
  return math.max(0, start + dur - GetTime())
end

local function Entry(create)
  local st = Store()
  if not st then return nil end
  local key = MyKey()
  local e = st[key]
  if not e and create then
    local n = 0
    for _ in pairs(st) do n = n + 1 end
    if n >= M.MAX_CHARS then
      -- drop the character whose data is the stalest (smallest max readyAt)
      local worst, wv
      for k, v in pairs(st) do
        local m = 0
        for _, r in pairs(v.cds or {}) do if r > m then m = r end end
        if k ~= key and (not wv or m < wv) then worst, wv = k, m end
      end
      if worst then st[worst] = nil end
    end
    e = { class = ns.myClass, cds = {} }
    st[key] = e
  end
  return e
end

function M.Scan()
  local st = Store()
  if not st or ns.InCombat() then return end
  local known, remaining = {}, {}
  for id, label in pairs(M.TRACKED) do
    if Known(id) then
      known[label] = true
      local r = SpellRemaining(id)
      if r ~= nil and (remaining[label] == nil or r > remaining[label]) then remaining[label] = r end
    end
  end
  local e = Entry(false)
  if e then
    -- drop entries for tracked labels that are no longer known (generic recipes are kept)
    local tracked = {}
    for _, l in pairs(M.TRACKED) do tracked[l] = true end
    for label in pairs(e.cds) do
      if tracked[label] and not known[label] then e.cds[label] = nil end
    end
  end
  for label in pairs(known) do
    local r = remaining[label]
    if r ~= nil then
      e = Entry(true)
      if e then e.class = ns.myClass or e.class e.cds[label] = time() + r end
    end
  end
end

-- Generic: record recipes with a cooldown seen in the open trade skill window
function M.ScanTradeSkill()
  local st = Store()
  if not st or ns.InCombat() then return end
  if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillCooldown) then return end
  local okN, n = pcall(GetNumTradeSkills)
  if not okN or IsSecret(n) or type(n) ~= "number" then return end
  for i = 1, n do
    local okI, name, kind = pcall(GetTradeSkillInfo, i)
    if okI and type(name) == "string" and not IsSecret(name) and kind ~= "header" then
      local okC, cd = pcall(GetTradeSkillCooldown, i)
      if okC and not IsSecret(cd) then
        local label = name:find("Transmute", 1, true) and "Transmute" or name
        if type(cd) == "number" and cd > 0 then
          local e = Entry(true)
          if e then
            local ready = time() + cd
            -- shared cooldown: keep the longest
            if not e.cds[label] or ready > e.cds[label] or e.cds[label] <= time() then e.cds[label] = ready end
          end
        elseif label == "Transmute" then
          local e = Entry(false)
          if e and e.cds[label] and e.cds[label] > time() + 5 then e.cds[label] = time() end
        end
      end
    end
  end
end

local function Fmt(sec)
  local d = math.floor(sec / 86400)
  local h = math.floor((sec % 86400) / 3600)
  local m = math.floor((sec % 3600) / 60)
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. m .. "m" end
  return math.max(1, m) .. "m"
end
M.Fmt = Fmt

-- list of { char, class, label, readyAt, left } sorted by soonest ready
function M.List()
  local out, st, now = {}, Store(), time()
  if not st then return out end
  for key, e in pairs(st) do
    for label, at in pairs(e.cds or {}) do
      if type(at) == "number" then
        out[#out + 1] = { char = key, class = e.class, label = label, readyAt = at, left = at - now }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    if a.char ~= b.char then return a.char < b.char end
    return a.label < b.label
  end)
  return out
end

local function ShortName(key) return (key:gsub("%-.*$", "")) end

-- "Mooncloth (Levv), Transmute (Bank)" or nil
function M.ReadyText()
  local parts = {}
  for _, r in ipairs(M.List()) do
    if r.left <= 0 then parts[#parts + 1] = r.label .. " (" .. ShortName(r.char) .. ")" end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

function M.Report()
  local list = M.List()
  if #list == 0 then Print("No profession cooldowns recorded yet (cast a transmute or open the trade skill window).") return end
  Print("Profession cooldowns:")
  for _, r in ipairs(list) do
    local when = r.left <= 0 and "|cff40ff40Ready|r" or Fmt(r.left)
    Print("  " .. ShortName(r.char) .. " - " .. r.label .. ": " .. when)
  end
end

function M.Login()
  local db = DB()
  if not db or db.profCDNotify == false then return end
  local t = M.ReadyText()
  if t then Print("Ready on alts: " .. t) end
end

-- while playing: one notice when a recorded cooldown turns ready (those already ready at login are in M.Login)
local announced, sessionStart = {}, nil
function M.CheckLive()
  local db = DB()
  if not db or db.profCDNotify == false then return end
  local now = time()
  sessionStart = sessionStart or now
  for _, r in ipairs(M.List()) do
    local id = r.char .. "|" .. r.label .. "|" .. r.readyAt
    if r.left <= 0 and r.readyAt > sessionStart and not announced[id] then
      announced[id] = true
      local msg = "Cooldown ready: " .. r.label .. " (" .. ShortName(r.char) .. ")"
      Print("|cff40ff40" .. msg .. "|r")
      if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(msg, 0.25, 1, 0.25) end
      if ns.Sound then ns.Sound(SOUNDKIT and SOUNDKIT.UI_PROFESSIONS_WINDOW_OPEN) end
    end
  end
end

ns.slash.profcd = function(rest)
  local db = DB()
  local arg, val = (rest or ""):match("^(%S*)%s*(%S*)")
  if arg == "notify" then
    if val == "on" then db.profCDNotify = true elseif val == "off" then db.profCDNotify = false
    else db.profCDNotify = db.profCDNotify == false end
    Print("Notices about ready cooldowns (login and while playing): " .. (db.profCDNotify ~= false and "on" or "off"))
    return
  end
  M.Report()
end
ns.slash.cds, ns.slash.profcds = ns.slash.profcd, ns.slash.profcd
table.insert(ns.help, { cat = "alts", text = "/duet profcd (cds) - profession cooldowns of all your characters, /duet profcd notify on|off - notice at login and when a cooldown turns ready" })

local last = 0
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" and not IsSecret(spellID) and M.TRACKED[spellID] then
      C_Timer.After(1, ns.Safe(M.Scan))
    end
  elseif event == "SPELL_UPDATE_COOLDOWN" then
    if ns.InCombat() or GetTime() - last < THROTTLE then return end
    last = GetTime()
    M.Scan()
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" then
    M.ScanTradeSkill()
  end
end))
for _, e in ipairs({ "SPELL_UPDATE_COOLDOWN", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE" }) do pcall(ev.RegisterEvent, ev, e) end
if ev.RegisterUnitEvent then pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_SUCCEEDED", "player")
else pcall(ev.RegisterEvent, ev, "UNIT_SPELLCAST_SUCCEEDED") end

table.insert(ns.onLoad, function()
  local db = DB()
  if db.profCDNotify == nil then db.profCDNotify = true end
  db.profCD = db.profCD or {}
  C_Timer.After(SCAN_DELAY, ns.Safe(function() M.Scan() M.Login() end))
  if C_Timer.NewTicker then C_Timer.NewTicker(60, ns.Safe(M.CheckLive)) end
end)
