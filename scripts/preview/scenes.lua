-- lua5.1 scripts/preview/scenes.lua <DuetForever dir> <out dir> [LibCrafts dir]
-- Loads the addon into the simulation harness (tests/sim.lua) with the geometry-keeping widget mock, opens every Duet window
-- with sample data for a druid (Julcia: Tailoring + Enchanting) partnered with a paladin (Levv), and writes one frame dump per window.
-- scripts/preview/render.py paints the dumps. Recipe names come from LibCrafts files when given (the addon asks the game for them).
local DIR, OUT, LC = arg[1], arg[2], arg[3]
local HERE = arg[0]:match("^(.*)/[^/]*$") or "."
METRICS_FILE = OUT .. "/metrics.lua"
local WIDGETS = dofile(HERE .. "/widgets.lua")

-- spell and item names for the preview (LibCrafts: module:NewCraft(spell, "name", skill, ...):SetResult(item))
local NAMES, ITEM_NAMES = {}, {}
for _, prof in ipairs({ "Tailoring", "Enchanting" }) do
  local fh = LC and io.open(LC .. "/" .. prof .. ".lua")
  if fh then
    local text = fh:read("*a")
    fh:close()
    for spell, name, body in text:gmatch('module:NewCraft%((%d+),%s*"(.-)",%s*%d+,%s*%b{}%)(.-):Save%(%)') do
      NAMES[tonumber(spell)] = name
      local item = body:match(":SetResult%((%d+)%)")
      if item then ITEM_NAMES[tonumber(item)] = name end
    end
  end
end
local PROF_SPELL = { [2259] = "Alchemy", [2018] = "Blacksmithing", [7411] = "Enchanting", [4036] = "Engineering", [2108] = "Leatherworking",
                     [3908] = "Tailoring", [2550] = "Cooking", [3273] = "First Aid", [2575] = "Mining" }

local f = io.open(HERE .. "/../../tests/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many")
local function sub(pat, rep)
  local n
  harness, n = harness:gsub(pat, rep)
  assert(n > 0, "harness pattern not found: " .. pat)
end
sub("local SRC = arg%[1%]", "local SRC = SRC")
sub("local mk, frames = newFrameFactory%(env%)", "local mk, frames, create = WIDGETS.Factory(env)")
sub("env%.CreateFrame = function%(_, n%) return mk%(n%) end", "env.CreateFrame = create")
sub("env%.UIParent = mk%(%);", "env.UIParent = mk(); env.UIParent.isScreen = true;")
sub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  PRE(env, mk, c)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])

local body = [[
local T = 100000
local function pre(env, mk, c)
  env.GetRealmName = function() return "Realm" end
  env.BackdropTemplateMixin = {}
  env.C_Spell.GetSpellName = function(id) return PROF_SPELL[id] or NAMES[id] or ("Spell " .. id) end
  env.C_Spell.GetSpellTexture = function(id) return "Interface\\Icons\\preview_spell_" .. id end
  env.C_Item = {
    GetItemNameByID = function(id) return ITEM_NAMES[id] or ("Item " .. id) end,
    GetItemQualityByID = function(id) local k = id % 10 return (k <= 1 and 1) or (k <= 6 and 2) or (k <= 8 and 3) or 4 end,
    GetItemIconByID = function(id) return "Interface\\Icons\\preview_item_" .. id end,
  }
  env.UnitFactionGroup = function() return "Alliance", "Alliance" end
  env.GetZoneText = function() return "Stranglethorn Vale" end
  env.GetRealZoneText = function() return "Stranglethorn Vale" end
  env.GetSubZoneText = function() return "Nesingwary's Expedition" end
  env.GetInstanceInfo = function() return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0 end
  local skills = c.class == "DRUID" and { { "Tailoring", 205 }, { "Enchanting", 190 } } or { { "Mining", 180 }, { "Blacksmithing", 175 } }
  env.GetNumSkillLines = function() return #skills + 1 end
  env.GetSkillLineInfo = function(i) if i == 1 then return "Professions", true end local s = skills[i - 1] return s[1], false, true, s[2] end
  env.UnitPVPRank = function() return 0 end
  env.GetPVPRankInfo = function() return "Rank", 0 end
  env.GetNumFactions = function() return 0 end
  env.LOCALIZED_CLASS_NAMES_MALE = { PALADIN = "Paladin", DRUID = "Druid" }
  env.C_Map = {
    GetBestMapForUnit = function() return 1434 end,
    GetPlayerMapPosition = function(map, unit) if unit == "player" then return { x = 0.5, y = 0.5 } end end,
    GetMapWorldSize = function() return 1000, 1000 end,
    GetMapInfo = function() return { name = "Stranglethorn Vale" } end,
  }
  env.time = function() return T end
  env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
  env.C_QuestLog.GetQuestsOnMap = function() return { { questID = 1, x = 0.52, y = 0.5 }, { questID = 2, x = 0.9, y = 0.9 }, { questID = 3, x = 0.6, y = 0.5 } } end
  env.C_QuestLog.GetTitleForQuestID = function(id) return ({ "Raptor Mastery", "Panther Mastery", "The Green Hills of Stranglethorn" })[id] or ("Quest " .. id) end
  env.UnitHealth = function() return 1840 end
  env.UnitHealthMax = function() return 2310 end
  env.UnitPower = function() return 1120 end
  env.UnitPowerMax = function() return 1650 end
end
PRE = pre
local quests = {}
for i, t in ipairs({ "Raptor Mastery", "Panther Mastery", "The Green Hills of Stranglethorn", "Hostile Takeover" }) do quests[i] = { questID = i, title = t } end
local J = newClient("Julcia", "DRUID", quests)
local L = newClient("Levv", "PALADIN", quests)
J.partner, L.partner = L, J
J.fire("GROUP_ROSTER_UPDATE") L.fire("GROUP_ROSTER_UPDATE")
tick(10, { J, L })

local function write(name, dump)
  local fh = assert(io.open(OUT .. "/" .. name .. ".json", "w"))
  fh:write(WIDGETS.Json(dump))
  fh:close()
  print("dumped " .. name .. " " .. dump.w .. "x" .. dump.h .. " ops=" .. #dump.ops)
end
local function try(name, fn)
  local ok, err = pcall(fn)
  if not ok then print("SKIPPED " .. name .. ": " .. tostring(err)) end
end
local function farmEv(c, ...) for _, fr in ipairs(c.frames) do if fr.events.LOOT_CLOSED and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, ...) end end end

-- 1. recipe book: Julcia, Tailoring -----------------------------------------------------------
try("book", function()
  local Bk = J.ns.Book
  local known = { Tailoring = {}, Enchanting = {} }
  for _, rec in ipairs(Bk.Filter(Bk.PROF_BY_KEY.Tailoring, "", "all", nil)) do
    if rec.skill <= 185 and rec.types:find("T", 1, true) then known.Tailoring[rec.spell] = true end
  end
  for _, rec in ipairs(Bk.Filter(Bk.PROF_BY_KEY.Enchanting, "", "all", nil)) do
    if rec.skill <= 170 and rec.types:find("T", 1, true) then known.Enchanting[rec.spell] = true end
  end
  J.ns.DB().recipesKnown["Julcia-Realm"] = known
  Bk.InvalidateKnown()
  J.slash("book")
  Bk.SetProfession("Tailoring")
  -- an alt that already knows one of the visible recipes (shows the "knows it" line)
  local third = Bk.state.list[3]
  if third then J.ns.DB().recipesKnown["Bankduck-Realm"] = { Tailoring = { [third.spell] = true } } end
  Bk.InvalidateKnown()
  Bk.Refresh()
  write("book", WIDGETS.Dump(J.env.DuetRecipeBook, { pad = { 0, 0, Bk.LAYOUT.TAB_W + Bk.LAYOUT.TAB_X + 4, 0 }, name = "book" }))
  -- the Show list opened
  local dd = J.env.DuetRecipeBook.showDD
  if dd and dd.Open and dd.popup then
    dd.Open()
    write("book-list", WIDGETS.Dump(J.env.DuetRecipeBook, { pad = { 0, 0, Bk.LAYOUT.TAB_W + Bk.LAYOUT.TAB_X + 4, 0 }, extra = { dd.popup }, name = "book-list" }))
    dd.Close()
  end
  -- the All tab with a search
  Bk.SetProfession("all")
  Bk.SetMode("all")
  Bk.SetSearch("runecloth")
  J.env.DuetRecipeBookSearch:SetText("runecloth")
  Bk.Refresh()
  write("book-search", WIDGETS.Dump(J.env.DuetRecipeBook, { pad = { 0, 0, Bk.LAYOUT.TAB_W + Bk.LAYOUT.TAB_X + 4, 0 }, name = "book-search" }))
  J.env.DuetRecipeBook:Hide()
end)

-- 2. partner panel (Julcia sees Levv) ------------------------------------------------------------
try("partner", function()
  J.slash("goal Finish the Nesingwary quests")
  J.slash("goal Scarlet Monastery at 42")
  tick(5, { J, L })
  J.slash("done 1")
  tick(5, { J, L })
  write("partner", WIDGETS.Dump(J.env.DuetForeverFrame, { name = "partner" }))
end)

-- 3. journal: camps / farm / route / dungeon -----------------------------------------------------
try("journal", function()
  local xp, money = 1000, 0
  J.env.UnitXP = function() return xp end
  J.env.UnitXPMax = function() return 50000 end
  J.env.GetMoney = function() return money end
  J.env.GetNumLootItems = function() return 1 end
  J.env.GetLootSlotLink = function() return nil end
  farmEv(J, "PLAYER_XP_UPDATE")
  local mobs = { { 2000, "Stranglethorn Raptor", 3 }, { 2001, "Young Panther", 2 }, { 2002, "Bloodscalp Scout", 4 } }
  for _, m in ipairs(mobs) do
    J.env.UnitName = (function(old) return function(u) if u == "target" or u == "mouseover" then return m[2] end return old(u) end end)(J.env.UnitName)
    for k = 1, m[3] do
      J.env.GetLootSourceInfo = function() return "Creature-0-1-2-3-" .. m[1] .. "-000" .. k, 1 end
      farmEv(J, "LOOT_OPENED")
      xp = xp + 180 + m[1] % 7 * 15 farmEv(J, "PLAYER_XP_UPDATE")
      money = money + 60 farmEv(J, "LOOT_CLOSED")
      T = T + 35
      tick(30, { J, L })
    end
  end
  for _, tab in ipairs({ "camps", "farm", "route", "dungeon" }) do
    J.ns.UI.Journal.Open(tab)
    tick(2, { J, L })
    write("journal-" .. tab, WIDGETS.Dump(J.env.DuetJournal, { name = "journal-" .. tab }))
  end
  J.ns.UI.Journal.Hide()
end)

-- 4. legacy points -------------------------------------------------------------------------------
try("legacy", function()
  J.slash("legacy")
  write("legacy", WIDGETS.Dump(J.env.DuetLegacyPanel, { name = "legacy" }))
  J.env.DuetLegacyPanel:Hide()
end)

-- 4b. how much we made -----------------------------------------------------------------------------
try("made", function()
  for _, c in ipairs({ J, L }) do c.money = 1234567 c.env.GetMoney = function() return c.money end end
  local function ev(c, e, ...) for _, fr in ipairs(c.frames) do if fr.events and fr.events.CHAT_MSG_LOOT and fr.scripts.OnEvent then fr.scripts.OnEvent(fr, e, ...) end end end
  J.slash("made")
  J.ns.Made.Start()
  tick(1, { J, L })
  local function earn(c, gained, spent, loot, items)
    local st = c.ns.Made.State()
    st.gained, st.spent, st.loot, st.items, st.elapsed = gained, spent, loot, items, 4350
  end
  earn(J, 284500, 41200, 512300, 37)
  earn(L, 196300, 18800, 287600, 29)
  tick(40, { J, L })
  J.ns.Made.State().elapsed = 4350
  J.ns.Made.Refresh()
  write("made", WIDGETS.Dump(J.env.DuetMadePanel, { name = "made" }))
  J.env.DuetMadePanel:Hide()
end)

-- 5. small HUD pieces ------------------------------------------------------------------------------
local function hud(c, list, tag)
  for _, n in ipairs(list) do
    try(n, function()
      local fr = c.env[n]
      if fr and fr.shown and WIDGETS.Rect(fr) then write(tag .. "-" .. n, WIDGETS.Dump(fr, { name = n, pad = { 6, 6, 6, 6 } })) else print("not shown: " .. n) end
    end)
  end
end
try("hud", function()
  L.slash("sealtest")
  tick(2, { J, L })
  hud(L, { "DuetSealTimer", "DuetBlessingButton", "DuetGamePingBar", "DuetForeverFrame" }, "levv")
  J.slash("catmana on")
  tick(2, { J, L })
  hud(J, { "DuetCatManaBar", "DuetGamePingBar", "DuetHealHandle", "DuetPartnerCDs" }, "julcia")
  J.slash("unlock")
  hud(J, { "DuetLayoutBar" }, "julcia")
  J.slash("lock")
end)
]]
local chunk = assert(loadstring(harness .. body))
local EXTRA = {}
for line in io.lines(DIR .. "/DuetForever.toc") do
  local file = line:match("^([%w_]+%.lua)%s*$")
  if file and file ~= "DuetForever.lua" then EXTRA[#EXTRA + 1] = DIR .. "/" .. file end
end
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = EXTRA, WIDGETS = WIDGETS, OUT = OUT, NAMES = NAMES, ITEM_NAMES = ITEM_NAMES,
                              PROF_SPELL = PROF_SPELL }, { __index = _G }))
chunk()
