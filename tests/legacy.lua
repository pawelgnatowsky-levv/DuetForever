-- lua5.1 legacy.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- Legacy Points: 65 rows, class levels, tradeskills, PvP rank and reputation, boss kills, manual ticks, panel, /duet legacy
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function clear(c) for i = #c.chat, 1, -1 do c.chat[i] = nil end end
local S = { level = 40, skills = {}, rank = 0, rankNumber = 0, factions = {}, inst = "Deadmines" }
local function pre(env, mk, c)
  env.GetRealmName = function() return "Realm" end
  env.UnitLevel = function() return S.level end
  env.C_Spell.GetSpellName = function(id) if id == 2259 then return "Alchemy" elseif id == 2018 then return "Blacksmithing" end return "Spell" .. id end
  env.GetNumSkillLines = function() return #S.skills + 1 end
  env.GetSkillLineInfo = function(i) if i == 1 then return "Professions", true end local s = S.skills[i - 1] return s[1], false, true, s[2] end
  env.UnitPVPRank = function() return S.rank end
  env.GetPVPRankInfo = function(r) return "Rank", S.rankNumber end
  env.GetNumFactions = function() return #S.factions end
  env.GetFactionInfo = function(i) local f = S.factions[i] return f[1], "", f[2] end
  env.GetInstanceInfo = function() return S.inst end
  env.LOCALIZED_CLASS_NAMES_MALE = { PALADIN = "Paladin" }
  env.ChatEdit_InsertLink = function() end
end
PRE = pre
local A = newClient("Levv", "PALADIN", {})
local L = A.ns.Legacy
local DB = A.env.DuetForeverDB
local function frameWith(ev) for _, f in ipairs(A.frames) do if f.events and f.events[ev] then return f end end end
local EV = frameWith("ENCOUNTER_END")
check(L ~= nil and EV ~= nil, "Legacy module loaded, event frame found")
local function row(key) for _, r in ipairs(L.Rows()) do if r.key == key then return r end end end

-- 1. the list: 65 sources -----------------------------------------------------
local rows = L.Rows()
check(#rows == 65, "65 Legacy point sources (got " .. #rows .. ")")
local groups, keys = {}, {}
for _, r in ipairs(rows) do groups[r.group] = (groups[r.group] or 0) + 1 check(not keys[r.key], "unique key " .. r.key) keys[r.key] = true end
check(groups.Classes == 27 and groups.Tradeskills == 18 and groups.PvP == 12 and groups.Dungeons == 3 and groups.Raids == 3 and groups.Adventure == 2, "group sizes 27/18/12/3/3/2")
local hows = 0
for _, r in ipairs(rows) do if r.how and #r.how > 10 then hows = hows + 1 end end
check(hows == 65, "every row has a how hint")
local n, t = L.Count()
check(n == 0 and t == 65, "nothing done at start: 0 / 65")

-- 2. classes (levels recorded per character, account wide) ---------------------------
L.RecordAll()
local e = DB.legacy.chars["Levv-Realm"]
check(e and e.class == "PALADIN" and e.level == 40, "character recorded with class and level")
check(row("class:PALADIN:25").done and not row("class:PALADIN:45").done, "Paladin 25 done, 45 not")
check(row("class:PALADIN:45").detail == "best 40/45", "progress text best 40/45")
S.level = 60
EV.scripts.OnEvent(EV, "PLAYER_LEVEL_UP", 60)
check(row("class:PALADIN:45").done and row("class:PALADIN:60").done, "level-up event records level 60")
S.level = 10 -- another character, lower level, must not lower the best
L.RecordChar()
check(DB.legacy.chars["Levv-Realm"].level == 60, "level never goes down")
DB.legacy.chars["Alt-Realm"] = { class = "MAGE", level = 47, skills = {}, bg = {} }
check(row("class:MAGE:25").done and row("class:MAGE:45").done and not row("class:MAGE:60").done, "alt Mage 47 counts on the account")
n = L.Count()
check(n == 5, "5 done so far (Paladin x3, Mage x2), got " .. n)

-- 3. tradeskills ---------------------------------------------------------------------
S.skills = { { "Alchemy", 160 }, { "Blacksmithing", 90 }, { "Herbalism", 300 }, { "Cooking", 300 } }
L.RecordSkills()
check(row("skill:Alchemy:150").done and not row("skill:Alchemy:225").done, "Alchemy 160 -> 150 done")
check(row("skill:Alchemy:225").detail == "160/225", "progress 160/225")
check(not row("skill:Blacksmithing:150").done, "Blacksmithing 90 not done")
check(row("skill:Herbalism:300") == nil and row("skill:Cooking:150") == nil, "gathering and secondary professions are not Legacy rows")
S.skills = { { "Alchemy", 100 } } -- lower later (e.g. relearn) never lowers the best
L.RecordSkills()
check(DB.legacy.chars["Levv-Realm"].skills.Alchemy == 160, "best skill is kept")

-- 4. PvP ---------------------------------------------------------------------------------
S.rank, S.rankNumber = 11, 7
L.RecordPvP()
check(row("pvp:rank3").done and row("pvp:rank7").done and not row("pvp:rank10").done, "PvP rank 7 -> ranks 3 and 7")
S.rank, S.rankNumber = 0, 0
L.RecordPvP()
check(row("pvp:rank7").done, "best rank kept after decay")
S.factions = { { "Warsong Outriders", 8 }, { "The Defilers", 7 }, { "Frostwolf Clan", 8 }, { "Orgrimmar", 8 } }
L.RecordFactions()
check(row("bg:wsg").done and not row("bg:ab").done and row("bg:av").done, "BG reputation: WSG and AV exalted, AB only Revered")
check(not row("bg:4th").done and not row("foh:1").done, "4th BG faction and Field of Honor are manual")

-- 5. boss kills --------------------------------------------------------------------------------
check(not row("dungeon:1").done, "no dungeon boss yet")
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 1, "Edwin VanCleef", 1, 5, 1)
check(row("dungeon:1").done and not row("dungeon:2").done, "VanCleef (Deadmines) fills the 15-25 band")
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 2, "Baron Rivendare", 1, 5, 0)
check(not row("dungeon:3").done, "wipe (success 0) does not count")
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 2, "Baron Rivendare", 1, 5, 1)
check(row("dungeon:3").done, "Baron Rivendare fills the 46-60 band")
EV.scripts.OnEvent(EV, "BOSS_KILL", 3, "High Inquisitor Whitemane")
check(row("dungeon:2").done, "BOSS_KILL also counts (Whitemane, 26-45)")
check(not row("raid:onyxia").done, "Onyxia not yet")
S.inst = "Onyxia's Lair"
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 4, "Onyxia", 9, 20, 1)
check(row("raid:onyxia").done, "Onyxia killed")
S.inst = "Hyjal Summit"
for i = 1, 12 do EV.scripts.OnEvent(EV, "ENCOUNTER_END", 100 + i, "Hyjal Boss " .. i, 9, 20, 1) end
check(not row("raid:hyjal").done and row("raid:hyjal").detail == "12/13 bosses", "12 of 13 Hyjal bosses: progress text")
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 113, "Hyjal Boss 13", 9, 20, 1)
check(row("raid:hyjal").done, "13 distinct Hyjal bosses -> done")
EV.scripts.OnEvent(EV, "ENCOUNTER_END", 113, "Hyjal Boss 13", 9, 20, 1)
check(row("raid:hyjal").detail == "13/13 bosses", "the same boss twice counts once")
S.inst = "Barrow Deeps"
for i = 1, 7 do EV.scripts.OnEvent(EV, "ENCOUNTER_END", 200 + i, "Barrow " .. i, 9, 20, 1) end
check(not row("raid:barrow").done, "7 of 8 Barrow Deeps bosses not enough")

-- 6. manual ticks ---------------------------------------------------------------------------------
check(not row("foh:2").done, "Field of Honor 2 open")
L.SetManual("foh:2", true)
check(row("foh:2").done and row("foh:2").manual and DB.legacy.manual["foh:2"] == true, "manual tick done and saved")
L.SetManual("raid:barrow", true)
check(row("raid:barrow").done, "manual tick also fills an auto-detected row that is unknown")
L.SetManual("foh:2", false)
check(not row("foh:2").done and DB.legacy.manual["foh:2"] == nil, "untick removes it")

-- 7. exploration row (from Explore.lua) ---------------------------------------------------------------
check(row("adv:explore").detail == "no data" and not row("adv:explore").done, "without Explore.lua the row says no data")
A.ns.Explore = { Overall = function() return 572 - 20, 572 - 20, 100 end }
check(row("adv:explore").done and row("adv:explore").detail:find("100%%"), "100% exploration fills the row")
A.ns.Explore = { Overall = function() return 100, 552, 18 end }
check(not row("adv:explore").done and row("adv:explore").detail == "18% (100/552)", "exploration progress text")
check(not row("adv:valthalak").done, "Valthalak is manual")

-- 8. totals and panel -------------------------------------------------------------------------------------
n, t = L.Count()
local expect = 0
for _, r in ipairs(L.Rows()) do if r.done then expect = expect + 1 end end
check(n == expect and t == 65 and n > 10, "count matches rows: " .. n .. " / " .. t)
clear(A)
A.slash("legacy")
local f = L.frame
check(f ~= nil and f.shown and A.env.DuetLegacyPanel == f, "/duet legacy opens the DuetLegacyPanel")
check(f.total.text == string.format("Legacy points: %d / 65", n), "panel total text: " .. tostring(f.total.text))
check(L.shownRows == 65, "all rows listed (" .. tostring(L.shownRows) .. ")")
check(f.note.text:find("Source: community guides (Dec 2026); press Y in game for the official tree.", 1, true), "source note at the bottom")
local reg = A.ns.UI.byName and A.ns.UI.byName.DuetLegacyPanel
check(reg ~= nil, "registered in layout mode")
-- hide done
f.hide.scripts.OnClick(f.hide)
check(A.ns.CDB().legacyHideDone == true and L.shownRows == 65 - n, "Hide done shows only missing rows (" .. tostring(L.shownRows) .. ")")
f.hide.scripts.OnClick(f.hide)
check(L.shownRows == 65, "Show done brings them back")
-- checkbox on a row = manual tick
local target
for _, r in ipairs(L.pool.rows) do if r.shown and r.key == "foh:1" then target = r end end
check(target ~= nil, "foh:1 row exists")
target.cb.GetChecked = function() return true end
target.cb.scripts.OnClick(target.cb)
check(DB.legacy.manual["foh:1"] == true and row("foh:1").done, "ticking the row checkbox saves the manual tick")
-- close and toggle
A.slash("legacy")
check(not f.shown, "/duet legacy again closes the panel")
clear(A)
A.slash("legacy list")
check(chat(A, "Legacy points:") and chat(A, "Missing"), "/duet legacy list prints the missing rows")
-- options and help
local O = A.ns.Options
check(O and O.legacyBtn ~= nil, "options have the Open legacy panel button")
f.shown = false
O.legacyBtn.scripts.OnClick(O.legacyBtn)
check(f.shown, "options button opens the panel")
clear(A)
A.slash("help adventure")
check(chat(A, "/duet legacy"), "help category Adventure lists /duet legacy")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ PRE = nil, SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/RecipeData.lua", DIR .. "/Book.lua", DIR .. "/Legacy.lua", DIR .. "/Options.lua" } }, { __index = _G })); chunk()
