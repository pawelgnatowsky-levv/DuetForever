-- Duet Forever: Legacy Points panel (/duet legacy). The 65 WoW Forever Legacy point sources, account wide across your characters,
-- with what the addon can detect (class levels, tradeskills, PvP rank, battleground reputation, boss kills, exploration)
-- and manual ticks for the rest. Source: community guides (Dec 2026); the official tree is on the Y key in game.
-- DB.legacy = { chars = { ["Name-Realm"] = { class, level, skills = { [prof] = best rank }, pvp = best rank number, bg = { [id] = true } } },
--               bosses = { [lower boss name] = true }, raid = { [hyjal|barrow] = { [lower boss name] = true } }, manual = { [row key] = true } }
local _, ns = ...
if not ns or not ns.handlers then return end

local L = {}
ns.Legacy = L
local Print, IsSecret = ns.Print, ns.IsSecret
local UI = ns.UI

L.MAX_CHARS, L.MAX_BOSSES, L.MAX_RAID = 60, 500, 40

local function DB() return ns.DB() end
local function MyKey()
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  return (ns.myName or UnitName("player") or "?") .. "-" .. (realm or ""):gsub("%s", "")
end
L.MyKey = MyKey
local function Store()
  local db = DB()
  if not db then return nil end
  db.legacy = db.legacy or {}
  local s = db.legacy
  s.chars, s.bosses, s.raid, s.manual = s.chars or {}, s.bosses or {}, s.raid or {}, s.manual or {}
  return s
end
local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

---------------------------------------------------------------------------
-- Static data
---------------------------------------------------------------------------
L.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
L.LEVELS = { 25, 45, 60 }
L.PROFS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }
L.SKILLS = { 150, 225, 300 }
L.RANKS = { 3, 7, 10, 13, 14 }
-- battleground factions: { id, label, { faction ids (Alliance, Horde) }, name fragments }
L.BG = {
  { id = "wsg", label = "Warsong Gulch (Silverwing Sentinels / Warsong Outriders)", ids = { 890, 889 }, names = { "silverwing sentinels", "warsong outriders" },
    how = "Play Warsong Gulch, hand in Warsong Gulch marks and turn in the Warsong Gulch quests." },
  { id = "ab", label = "Arathi Basin (League of Arathor / The Defilers)", ids = { 509, 510 }, names = { "league of arathor", "the defilers" },
    how = "Play Arathi Basin and turn in resources and marks at the Arathi Basin quest givers." },
  { id = "av", label = "Alterac Valley (Stormpike Guard / Frostwolf Clan)", ids = { 730, 729 }, names = { "stormpike guard", "frostwolf clan" },
    how = "Play Alterac Valley: kill bosses, capture towers and graveyards, turn in the Alterac Valley quests." },
}
-- final bosses of dungeons, by level band: lower case encounter names
L.BANDS = {
  { label = "15-25", names = { "edwin vancleef", "mutanus the devourer", "archmage arugal", "aku'mai", "bazil thredd", "mekgineer thermaplugg", "charlga razorflank",
                               "lady anacondra", "lord pythas", "lord serpentis", "verdan the everliving" },
    how = "Kill the last boss of a dungeon in the 15-25 range (Deadmines, Wailing Caverns, Shadowfang Keep, Blackfathom Deeps, Stockade, Gnomeregan, Razorfen Kraul)." },
  { label = "26-45", names = { "high inquisitor whitemane", "scarlet commander mograine", "herod", "houndmaster loksey", "arcanist doan", "amnennar the coldbringer",
                               "archaedas", "chief ukorz sandscalp", "princess theradras", "shade of eranikus", "hydromancer velratha", "gahz'rilla" },
    how = "Kill the last boss of a dungeon in the 26-45 range (Scarlet Monastery, Razorfen Downs, Uldaman, Zul'Farrak, Maraudon, Sunken Temple)." },
  { label = "46-60", names = { "emperor dagran thaurissan", "overlord wyrmthalan", "general drakkisath", "baron rivendare", "darkmaster gandling", "king gordok",
                               "prince tortheldrin", "immol'thar" },
    how = "Kill the last boss of a dungeon in the 46-60 range (Blackrock Depths, Blackrock Spire, Stratholme, Scholomance, Dire Maul)." },
}
L.RAIDS = {
  { id = "onyxia", label = "Onyxia", names = { "onyxia" }, how = "Kill Onyxia in Onyxia's Lair." },
  { id = "hyjal", label = "Mount Hyjal: all 13 Hyjal Summit bosses", need = 13, match = "hyjal", how = "Kill all 13 bosses of Hyjal Summit (Mount Hyjal). Tracked by name per boss; tick manually if the count is off." },
  { id = "barrow", label = "All 8 Barrow Deeps bosses", need = 8, match = "barrow", how = "Kill all 8 bosses of Barrow Deeps. Tracked by name per boss; tick manually if the count is off." },
}

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local function Entry()
  local st = Store()
  if not st then return nil end
  local key = MyKey()
  local e = st.chars[key]
  if not e then
    if Count(st.chars) >= L.MAX_CHARS then return nil end
    e = { skills = {}, bg = {} }
    st.chars[key] = e
  end
  e.skills, e.bg = e.skills or {}, e.bg or {}
  return e
end

function L.RecordChar()
  local e = Entry()
  if not e then return end
  local _, class = UnitClass("player")
  local lvl = UnitLevel("player")
  if type(class) == "string" and not IsSecret(class) then e.class = class end
  if type(lvl) == "number" and not IsSecret(lvl) and lvl >= 1 and lvl <= 80 then e.level = math.max(e.level or 0, lvl) end
end

local function ProfOf(name)
  if not ns.Book or not ns.Book.ProfIndexByName then return nil end
  local pi = ns.Book.ProfIndexByName(name)
  local p = pi and ns.Book.PROFS[pi]
  if not p then return nil end
  for _, k in ipairs(L.PROFS) do if k == p.key then return k end end
end

function L.RecordSkills()
  local e = Entry()
  if not e then return end
  local function Put(name, rank)
    local k = ProfOf(name)
    if k and type(rank) == "number" and not IsSecret(rank) and rank > 0 and rank <= 450 then e.skills[k] = math.max(e.skills[k] or 0, rank) end
  end
  if GetNumSkillLines and GetSkillLineInfo then
    local ok, n = pcall(GetNumSkillLines)
    if ok and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 80) do
        local ok2, name, header, _, rank = pcall(GetSkillLineInfo, i)
        if ok2 and not header then Put(name, rank) end
      end
    end
  end
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, f = pcall(GetProfessions)
    if ok then
      for _, idx in ipairs({ a, b, c, d, f }) do
        if type(idx) == "number" and not IsSecret(idx) then
          local ok2, name, _, rank = pcall(GetProfessionInfo, idx)
          if ok2 then Put(name, rank) end
        end
      end
    end
  end
  if GetTradeSkillLine then
    local ok, name, rank = pcall(GetTradeSkillLine)
    if ok then Put(name, rank) end
  end
end

function L.RecordPvP()
  local e = Entry()
  if not e or not UnitPVPRank then return end
  local ok, r = pcall(UnitPVPRank, "player")
  if not ok or type(r) ~= "number" or IsSecret(r) then return end
  local rankNumber = 0
  if GetPVPRankInfo then
    local ok2, _, num = pcall(GetPVPRankInfo, r, "player")
    if ok2 and type(num) == "number" and not IsSecret(num) then rankNumber = num end
  end
  if rankNumber == 0 and r >= 5 then rankNumber = r - 4 end
  if rankNumber > 0 and rankNumber <= 14 then e.pvp = math.max(e.pvp or 0, rankNumber) end
end

function L.RecordFactions()
  local e = Entry()
  if not e then return end
  local function Mark(name, standing)
    if type(name) ~= "string" or IsSecret(name) or standing ~= 8 then return end
    local n = name:lower()
    for _, bg in ipairs(L.BG) do
      for _, frag in ipairs(bg.names) do if n:find(frag, 1, true) then e.bg[bg.id] = true end end
    end
  end
  if GetNumFactions and GetFactionInfo then
    local ok, n = pcall(GetNumFactions)
    if ok and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 200) do
        local ok2, name, _, standing = pcall(GetFactionInfo, i)
        if ok2 then Mark(name, standing) end
      end
    end
  end
  -- modern clients: C_Reputation (reaction 8 = Exalted)
  local CR = C_Reputation
  if not GetNumFactions and CR and CR.GetNumFactions and CR.GetFactionDataByIndex then
    local ok, n = pcall(CR.GetNumFactions)
    if ok and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 200) do
        local ok2, d = pcall(CR.GetFactionDataByIndex, i)
        if ok2 and type(d) == "table" then Mark(d.name, d.reaction) end
      end
    end
  end
  if not GetFactionInfoByID and CR and CR.GetFactionDataByID then
    for _, bg in ipairs(L.BG) do
      for _, id in ipairs(bg.ids) do
        local ok, d = pcall(CR.GetFactionDataByID, id)
        if ok and type(d) == "table" then Mark(d.name, d.reaction) end
      end
    end
  end
  if GetFactionInfoByID then
    for _, bg in ipairs(L.BG) do
      for _, id in ipairs(bg.ids) do
        local ok, name, _, standing = pcall(GetFactionInfoByID, id)
        if ok then Mark(name, standing) end
      end
    end
  end
end

function L.RecordAll()
  L.RecordChar() L.RecordSkills() L.RecordPvP() L.RecordFactions()
end

-- a boss was killed (encounter name) inside an instance (instance name, may be nil)
function L.OnBossKill(boss, instance)
  local st = Store()
  if not st or type(boss) ~= "string" or IsSecret(boss) or boss == "" then return end
  local b = boss:lower():sub(1, 80)
  if Count(st.bosses) < L.MAX_BOSSES or st.bosses[b] then st.bosses[b] = true end
  if type(instance) == "string" and not IsSecret(instance) then
    local inst = instance:lower()
    for _, r in ipairs(L.RAIDS) do
      if r.match and inst:find(r.match, 1, true) then
        st.raid[r.id] = st.raid[r.id] or {}
        if Count(st.raid[r.id]) < L.MAX_RAID or st.raid[r.id][b] then st.raid[r.id][b] = true end
      end
    end
  end
  if L.frame and L.frame:IsShown() then L.Refresh() end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ClassLabel(c)
  local t = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c]) or c:sub(1, 1) .. c:sub(2):lower()
  return t
end

local function Best(fn)
  local st = Store()
  local best = 0
  for _, e in pairs(st and st.chars or {}) do local v = fn(e) or 0 if v > best then best = v end end
  return best
end

-- the list of all 65 sources: { key, group, label, done (detected), detail, how }
function L.Rows()
  local st = Store() or { chars = {}, bosses = {}, raid = {}, manual = {} }
  local rows = {}
  local function Add(key, group, label, done, detail, how)
    rows[#rows + 1] = { key = key, group = group, label = label, detected = done and true or false, detail = detail, how = how,
                        manual = st.manual[key] == true }
    rows[#rows].done = rows[#rows].detected or rows[#rows].manual
  end
  -- classes
  for _, c in ipairs(L.CLASSES) do
    local best = Best(function(e) return e.class == c and e.level or 0 end)
    for _, lv in ipairs(L.LEVELS) do
      Add("class:" .. c .. ":" .. lv, "Classes", ClassLabel(c) .. " level " .. lv, best >= lv,
          best > 0 and ("best " .. best .. "/" .. lv) or "no character", "Level a " .. ClassLabel(c) .. " to " .. lv .. " (any character on this account counts).")
    end
  end
  -- tradeskills
  for _, p in ipairs(L.PROFS) do
    local best = Best(function(e) return e.skills and e.skills[p] end)
    for _, sk in ipairs(L.SKILLS) do
      Add("skill:" .. p .. ":" .. sk, "Tradeskills", p .. " " .. sk, best >= sk, best > 0 and (best .. "/" .. sk) or "not learned",
          "Raise " .. p .. " to " .. sk .. ". Open the profession window once on each character so the addon sees it.")
    end
  end
  -- PvP
  local pvp = Best(function(e) return e.pvp end)
  for _, r in ipairs(L.RANKS) do
    Add("pvp:rank" .. r, "PvP", "PvP rank " .. r, pvp >= r, pvp > 0 and ("best rank " .. pvp) or "unranked",
        "Earn honor in battlegrounds and world PvP and keep your weekly standing to reach rank " .. r .. ".")
  end
  for _, bg in ipairs(L.BG) do
    local got = false
    for _, e in pairs(st.chars) do if e.bg and e.bg[bg.id] then got = true end end
    Add("bg:" .. bg.id, "PvP", "Exalted: " .. bg.label, got, got and "exalted" or "check reputation", bg.how)
  end
  Add("bg:4th", "PvP", "Exalted: 4th battleground faction", false, "manual", "Unknown faction in the community guides; check the Reputation tab and tick it when you reach Exalted.")
  for i = 1, 3 do
    Add("foh:" .. i, "PvP", "Field of Honor season quest " .. i, false, "manual", "Complete the Field of Honor season quest " .. i .. " and tick it here.")
  end
  -- dungeons
  for i, band in ipairs(L.BANDS) do
    local got = false
    for _, n in ipairs(band.names) do if st.bosses[n] then got = true break end end
    Add("dungeon:" .. i, "Dungeons", "Final boss of a dungeon, levels " .. band.label, got, got and "killed" or "none yet", band.how)
  end
  -- raids
  for _, r in ipairs(L.RAIDS) do
    local got, detail = false, "none yet"
    if r.names then
      for _, n in ipairs(r.names) do if st.bosses[n] then got = true end end
      detail = got and "killed" or detail
    else
      local n = Count(st.raid[r.id] or {})
      got = n >= r.need
      detail = n .. "/" .. r.need .. " bosses"
    end
    Add("raid:" .. r.id, "Raids", r.label, got, detail, r.how)
  end
  -- adventure
  local d, t, pct = 0, 0, 0
  if ns.Explore then d, t, pct = ns.Explore.Overall() end
  Add("adv:explore", "Adventure", "Explore the whole map", t > 0 and d >= t, t > 0 and (pct .. "% (" .. d .. "/" .. t .. ")") or "no data",
      "Uncover every area. /duet explore next sends you to the nearest missing one.")
  Add("adv:valthalak", "Adventure", "Lord Valthalak questline", false, "manual", "Finish the Lord Valthalak questline (Upper Blackrock Spire) and tick it here.")
  return rows
end

function L.Count()
  local rows = L.Rows()
  local n = 0
  for _, r in ipairs(rows) do if r.done then n = n + 1 end end
  return n, #rows
end

function L.SetManual(key, on)
  local st = Store()
  if not st then return end
  if on then st.manual[key] = true else st.manual[key] = nil end
  if L.frame and L.frame:IsShown() then L.Refresh() end
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local ROW_H, HINT_H = 22, 14
local GROUPS = { "Classes", "Tradeskills", "PvP", "Dungeons", "Raids", "Adventure" }

local function BuildUI()
  local f = UI.Panel("DuetLegacyPanel", "Legacy Points", { w = 560, h = 520, default = { "CENTER", "CENTER", 0, 0 }, label = "Legacy panel" })
  L.frame = f
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "DuetLegacyPanel") end
  f.total = UI.Text(f, "body")
  f.total:SetPoint("TOPLEFT", 14, -35)
  f.hide = UI.Button(f, "Hide done", 80, 20, function()
    local c = ns.CDB()
    if not c then return end
    c.legacyHideDone = not c.legacyHideDone
    L.Refresh()
  end)
  f.hide:SetPoint("TOPRIGHT", -32, -32)
  f.scroll = CreateFrame("ScrollFrame", "DuetLegacyScroll", f, "UIPanelScrollFrameTemplate")
  f.scroll:SetPoint("TOPLEFT", 12, -60)
  f.scroll:SetPoint("BOTTOMRIGHT", -32, 32)
  f.content = CreateFrame("Frame", nil, f.scroll)
  f.content:SetSize(500, 1400)
  f.scroll:SetScrollChild(f.content)
  f.note = UI.Text(f, "small")
  f.note:SetPoint("BOTTOMLEFT", 14, 11)
  f.note:SetTextColor(UI.Theme.DIM[1], UI.Theme.DIM[2], UI.Theme.DIM[3])
  f.note:SetWidth(530)
  f.note:SetText("Source: community guides (Dec 2026); press Y in game for the official tree.")
  L.pool = { rows = {}, heads = {} }
end

local function Row(i)
  local p = L.pool.rows
  if p[i] then return p[i] end
  local r = CreateFrame("Frame", nil, L.frame.content)
  r:SetSize(500, ROW_H)
  r.cb = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
  r.cb:SetSize(20, 20)
  r.cb:SetPoint("TOPLEFT", 0, -1)
  r.tick = r:CreateTexture(nil, "ARTWORK")
  r.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
  r.tick:SetSize(18, 18)
  r.tick:SetPoint("TOPLEFT", 24, -2)
  r.label = UI.Text(r, "body")
  r.label:SetPoint("TOPLEFT", 46, -4)
  r.label:SetWidth(330)
  r.detail = UI.Text(r, "small", "RIGHT")
  r.detail:SetPoint("TOPRIGHT", -4, -5)
  r.detail:SetWidth(120)
  r.hint = UI.Text(r, "small")
  r.hint:SetPoint("TOPLEFT", 46, -20)
  r.hint:SetWidth(440)
  r.hint:SetTextColor(UI.Theme.DIM[1], UI.Theme.DIM[2], UI.Theme.DIM[3])
  r.cb:SetScript("OnClick", ns.Safe(function(self) L.SetManual(r.key, self:GetChecked()) end))
  p[i] = r
  return r
end

local function Head(i)
  local p = L.pool.heads
  if p[i] then return p[i] end
  local h = UI.Text(L.frame.content, "title")
  h.rule = UI.Rule(L.frame.content)
  h.rule:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -3)
  h.rule:SetWidth(490)
  p[i] = h
  return h
end

function L.Refresh()
  if not L.frame then return end
  local rows = L.Rows()
  local done, total = 0, #rows
  local by = {}
  for _, r in ipairs(rows) do
    if r.done then done = done + 1 end
    by[r.group] = by[r.group] or { list = {}, done = 0 }
    by[r.group].list[#by[r.group].list + 1] = r
    if r.done then by[r.group].done = by[r.group].done + 1 end
  end
  L.frame.total:SetText(string.format("Legacy points: %d / %d", done, total))
  local hideDone = ns.CDB() and ns.CDB().legacyHideDone
  L.frame.hide:SetText(hideDone and "Show done" or "Hide done")
  local y, ri, hi = 0, 0, 0
  for _, g in ipairs(GROUPS) do
    local grp = by[g]
    if grp then
      hi = hi + 1
      local h = Head(hi)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", L.frame.content, "TOPLEFT", 4, -y)
      h:SetText(string.format("%s  %d / %d", g, grp.done, #grp.list))
      h:Show()
      h.rule:Show()
      y = y + 22
      for _, r in ipairs(grp.list) do
        if not (hideDone and r.done) then
          ri = ri + 1
          local row = Row(ri)
          row.key = r.key
          row:ClearAllPoints()
          row:SetPoint("TOPLEFT", L.frame.content, "TOPLEFT", 0, -y)
          row.cb:SetChecked(r.manual)
          row.tick:SetShown(r.done)
          row.label:SetText(r.label)
          if r.done then row.label:SetTextColor(0.55, 0.85, 0.45) else row.label:SetTextColor(UI.Theme.CREAM[1], UI.Theme.CREAM[2], UI.Theme.CREAM[3]) end
          row.detail:SetText(r.detail or "")
          local showHint = not r.done and r.how
          if showHint then row.hint:SetText(r.how) row.hint:Show() else row.hint:Hide() end
          local hgt = ROW_H + (showHint and HINT_H or 0)
          row:SetHeight(hgt)
          row:Show()
          y = y + hgt + 2
        end
      end
      y = y + 6
    end
  end
  for i = hi + 1, #L.pool.heads do L.pool.heads[i]:Hide() L.pool.heads[i].rule:Hide() end
  for i = ri + 1, #L.pool.rows do L.pool.rows[i]:Hide() end
  L.frame.content:SetHeight(math.max(y, 10))
  L.shownRows = ri
end

function L.Open()
  if not L.frame then BuildUI() end
  L.RecordAll()
  L.Refresh()
  L.frame:Show()
end

---------------------------------------------------------------------------
-- Events and slash
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local pending
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "ENCOUNTER_END" then
    local _, name, _, _, success = ...
    if success == 1 or success == true then
      local okI, inst = pcall(GetInstanceInfo)
      L.OnBossKill(name, okI and inst or nil)
    end
  elseif event == "BOSS_KILL" then
    local _, name = ...
    local okI, inst = pcall(GetInstanceInfo)
    L.OnBossKill(name, okI and inst or nil)
  elseif event == "PLAYER_LEVEL_UP" then
    local lvl = ...
    L.RecordChar()
    local e = Entry()
    if e and type(lvl) == "number" and not IsSecret(lvl) then e.level = math.max(e.level or 0, lvl) end
  else
    if pending then return end
    pending = true
    C_Timer.After(event == "PLAYER_ENTERING_WORLD" and 6 or 2, function() pending = false L.RecordAll() end)
  end
end))
for _, e in ipairs({ "ENCOUNTER_END", "BOSS_KILL", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "TRADE_SKILL_SHOW",
                     "UPDATE_FACTION", "HONOR_LEVEL_UPDATE", "PLAYER_PVP_RANK_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end

ns.slash.legacy = function(rest)
  rest = (rest or ""):lower()
  if rest == "list" or rest == "missing" then
    L.RecordAll()
    local n, t = L.Count()
    Print(string.format("Legacy points: %d / %d. Missing:", n, t))
    for _, r in ipairs(L.Rows()) do if not r.done then Print("  " .. r.label .. " - " .. (r.detail or "")) end end
    return
  end
  if L.frame and L.frame:IsShown() and rest == "" then L.frame:Hide() return end
  L.Open()
end
table.insert(ns.help, { cat = "adventure", text = "/duet legacy [list] - Legacy Points panel: all 65 sources, what is done, how to get the rest" })
