-- lua5.1 book.lua <DuetForever dir>  (needs /tmp/df_test/sim.lua = copy of sim.lua)
-- Recipe book: data file, search and filters, learning from trade skill / trainer / vendor windows, partner RQ/RK, UI, /duet book
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  if PRE then PRE(env, mk, c) end
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
local NAMES = { [2329] = "Elixir of Lion's Strength", [2330] = "Minor Healing Potion", [2331] = "Minor Mana Potion", [3492] = "Hammer of the Titans" }
local function chat(c, pat) for _, m in ipairs(c.chat) do if m:find(pat, 1, true) then return true end end return false end
local function clear(c) for i = #c.chat, 1, -1 do c.chat[i] = nil end end
local function pre(env, _, c)
  env.GetRealmName = function() return "Realm" end
  env.C_Spell.GetSpellName = function(id)
    if id == 2259 then return "Alchemy" elseif id == 2018 then return "Blacksmithing" end
    return NAMES[id] or ("Spell" .. id)
  end
  env.C_Item = { GetItemNameByID = function(id) return "Item" .. id end, GetItemQualityByID = function(id) return id % 5 end }
  env.GetZoneText = function() return "Elwynn Forest" end
  env.GetRealZoneText = function() return "Elwynn Forest" end
  env.IsShiftKeyDown = function() return c.shift == true end
  env.ChatEdit_InsertLink = function(l) c.linked = l end
  -- trade skill window: list of spell ids
  env.GetTradeSkillLine = function() return "Alchemy", 100, 300 end
  env.GetNumTradeSkills = function() return #(c.tradeIds or {}) + 1 end
  env.GetTradeSkillInfo = function(i) if i == 1 then return "Header", "header" end return "Recipe", "optimal" end
  env.GetTradeSkillRecipeLink = function(i) return "|cffffffff|Henchant:" .. c.tradeIds[i - 1] .. "|h[x]|h|r" end
  -- trainer window
  env.UnitName = (function(old) return function(u) if u == "npc" then return "Alchemist Bob" end return old(u) end end)(env.UnitName)
  env.GetNumTrainerServices = function() return #(c.trainer or {}) end
  env.GetTrainerServiceInfo = function(i) return "Service" .. i, "", "available" end
  env.GetTrainerServiceSkillReq = function(i) return "Alchemy", c.trainer[i].skill end
  env.GetTrainerServiceItemLink = function(i) return c.trainer[i].link end
  -- vendor window
  env.GetMerchantNumItems = function() return #(c.merchant or {}) end
  env.GetMerchantItemLink = function(i) return "|cff0070dd|Hitem:" .. c.merchant[i].id .. ":0|h[x]|h|r" end
  env.GetItemInfoInstant = function(id) for _, m in ipairs(c.merchant) do if m.id == id then return id, "Recipe", "x", "", 1, m.class, m.sub end end end
  env.GameTooltip = setmetatable({ lines = {} }, { __index = function(t, k) return function(self, ...)
    if k == "AddLine" then t.lines[#t.lines + 1] = (...) elseif k == "SetHyperlink" then t.link = (...) elseif k == "NumLines" then return #t.lines end end end })
end
PRE = pre
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
local Bk = A.ns.Book
check(Bk ~= nil and A.ns.RecipeData ~= nil, "Book and RecipeData modules loaded")

-- 1. data file ----------------------------------------------------------------
local total, seen = 0, {}
local PROFS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring", "Cooking", "First Aid", "Mining" }
local MIN = { Alchemy = 90, Blacksmithing = 150, Enchanting = 100, Engineering = 100, Leatherworking = 150, Tailoring = 150, Cooking = 60, ["First Aid"] = 8, Mining = 8 }
local bad = 0
for _, p in ipairs(PROFS) do
  local rows = A.ns.RecipeData[p]
  check(rows ~= nil and #rows >= MIN[p], p .. " has recipes (" .. (rows and #rows or 0) .. ")")
  for _, r in ipairs(rows or {}) do
    total = total + 1
    local rec = Bk.ParseRow(r, 1)
    local ok = rec ~= nil and rec.spell > 0 and rec.skill >= 1 and rec.skill <= 375 and #rec.locs > 0 and rec.types ~= ""
    if ok then
      for t in rec.types:gmatch(".") do if not Bk.TYPES[t] then ok = false end end
      for _, l in ipairs(rec.locs) do if #l.text == 0 or not rec.types:find(l.t, 1, true) then ok = false end end
      if seen[rec.spell] then ok = false end
      seen[rec.spell] = true
    end
    if not ok then bad = bad + 1 print("  bad row: " .. r) end
  end
end
check(total > 1000, "more than 1000 recipes (" .. total .. ")")
check(bad == 0, "every row valid and spell ids unique (bad=" .. bad .. ")")
check(Bk.Index().bySpell[2329] ~= nil and Bk.Index().bySpell[2329].prof == 1, "Lion's Strength is Alchemy")

-- 2. search and source filters --------------------------------------------------
local r = Bk.Filter(0, "lion", "all", nil)
check(#r >= 1 and r[1].spell == 2329, "search by (localized) name finds Lion's Strength")
check(#Bk.Filter(1, "lion", "all", nil) == #r and #Bk.Filter(2, "lion", "all", nil) == 0, "profession filter applies")
check(#Bk.Filter(0, "LION strength", "all", nil) == #r, "search is case-insensitive, all words must match")
check(#Bk.Filter(0, "zzzznotarecipe", "all", nil) == 0, "no match gives an empty list")
local rep = Bk.Filter(0, "", "all", "R")
local allR = #rep > 20
for _, rec in ipairs(rep) do if not rec.types:find("R", 1, true) then allR = false end end
check(allR, "source filter Reputation (" .. #rep .. ")")
check(#Bk.Filter(0, "argent dawn", "all", nil) > 0, "search finds a faction in the location text")
check(#Bk.Filter(1, "", "all", nil) + #Bk.Filter(2, "", "all", nil) < #Bk.Filter(0, "", "all", nil), "all tab holds more than one profession")

-- 3. what I know ----------------------------------------------------------------
A.tradeIds = { 2329, 2330, 88001 }
local pi = Bk.ScanTradeSkill()
check(pi == 1, "trade skill window detected as Alchemy")
local ks = A.ns.DB().recipesKnown["Levv-Realm"]
check(ks and ks.Alchemy and ks.Alchemy[2329] and ks.Alchemy[2330] and ks.Alchemy[88001], "known recipes stored per character and profession")
check(A.ns.DB().recipesLearned[88001] and A.ns.DB().recipesLearned[88001].src == "U", "recipe missing from RecipeData is added to recipesLearned")
local mine, miss = Bk.Filter(1, "", "mine", nil), Bk.Filter(1, "", "missing", nil)
check(#mine == 3, "known by me filter (" .. #mine .. ")")
check(#miss == #Bk.Filter(1, "", "all", nil) - 3, "missing filter is the rest")
-- an alt on the same account
A.ns.DB().recipesKnown["Bank-Realm"] = { Alchemy = { [2331] = true } }
check(#Bk.Filter(1, "", "alts", nil) == 1 and Bk.Filter(1, "", "alts", nil)[1].spell == 2331, "known by alts filter")
local me, partner, alts = Bk.Who(Bk.Index().bySpell[2331])
check(not me and not partner and alts[1] == "Bank", "Who lists alt names")
-- event path (throttled by a timer)
A.tradeIds = { 2329, 2330, 88001, 2331 }
Bk._ev.scripts.OnEvent(Bk._ev, "TRADE_SKILL_UPDATE")
tick(1, { A })
check(A.ns.DB().recipesKnown["Levv-Realm"].Alchemy[2331] == true, "TRADE_SKILL_UPDATE event rescans")
-- caps
local big = {}
for i = 1, 600 do big[i] = 500000 + i end
A.tradeIds = big
Bk.ScanTradeSkill()
check((function() local n = 0 for _ in pairs(A.ns.DB().recipesKnown["Levv-Realm"].Alchemy) do n = n + 1 end return n <= Bk.MAX_KNOWN end)(), "known set is capped")
local nl = 0 for _ in pairs(A.ns.DB().recipesLearned) do nl = nl + 1 end
check(nl <= Bk.MAX_LEARNED, "learned recipes are capped (" .. nl .. ")")
for k in pairs(A.ns.DB().recipesLearned) do if type(k) == "number" and k >= 500000 then A.ns.DB().recipesLearned[k] = nil end end
Bk.Index(true)
A.tradeIds = { 2329, 2330, 88001, 2331 }

-- 4. learning from a trainer ---------------------------------------------------------
A.trainer = { { skill = 150, link = "|cff71d5ff|Hspell:99001|h[New Forever Elixir]|h|r" }, { skill = 1, link = "|cff71d5ff|Hspell:2329|h[Lion]|h|r" },
              { skill = 20, link = "garbage" }, { skill = 5, link = "|cffffffff|Hitem:99002:0|h[x]|h|r" } }
local added = Bk.ScanTrainer()
local L = A.ns.DB().recipesLearned
check(added == 2, "trainer: 2 new recipes added (" .. tostring(added) .. ")")
check(L[99001] and L[99001].src == "T" and L[99001].prof == "Alchemy" and L[99001].skill == 150, "trainer recipe stored with profession and skill")
check(L[99001] and L[99001].loc:find("Alchemist Bob", 1, true) and L[99001].loc:find("Elwynn Forest", 1, true), "trainer location has NPC and zone")
check(L[2329] == nil and L.c99002 ~= nil, "recipes already in the data are not duplicated; item links are kept as created items")
local listed = false
for _, rec in ipairs(Bk.Filter(1, "", "all", "T")) do if rec.spell == 99001 then listed = true check(rec.learned and rec.skill == 150, "learned recipe is a book row") end end
check(listed, "learned trainer recipe appears in the book")
check(#Bk.Filter(0, "alchemist bob", "all", nil) >= 1, "learned location is searchable")
check(Bk.ScanTrainer() == 0, "second scan adds nothing")

-- 5. learning from a vendor ------------------------------------------------------------
A.merchant = { { id = 77001, class = 9, sub = 6 }, { id = 77002, class = 9, sub = 4 }, { id = 77003, class = 0, sub = 1 }, { id = 13482, class = 9, sub = 6 } }
check(Bk.ScanMerchant() == 2, "vendor: 2 new recipe items (non-recipes and known recipe items skipped)")
check(L.i77001 and L.i77001.src == "V" and L.i77001.prof == "Alchemy" and L.i77001.loc:find("Elwynn Forest", 1, true), "vendor recipe stored")
check(L.i77002 and L.i77002.prof == "Blacksmithing", "recipe item subclass maps to the profession")
check(L.i77003 == nil and L.i13482 == nil, "only unknown recipe items are added")

-- 6. partner: RQ / RK ---------------------------------------------------------------------
B.partner, A.partner = A, B
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE") B.fire("GROUP_ROSTER_UPDATE")
tick(20, { A, B })
B.slash("book")
tick(30, { A, B })
local ps = B.ns.DB().recipesPartner.levv
check(ps ~= nil and ps.sets.Alchemy and ps.sets.Alchemy[2329] and ps.sets.Alchemy[2331], "opening the book asks the partner (RQ) and merges the reply (RK)")
check(B.ns.Book.PartnerSet("Alchemy")[2330] == true, "partner set readable by profession")
check(#B.ns.Book.Filter(1, "", "partner", nil) >= 3, "known by partner filter")
local b2 = B.ns.Book
local msgs = Bk.BuildRK()
local longest = 0
for _, m in ipairs(msgs) do if #m > longest then longest = #m end end
check(#msgs >= 1 and longest <= 250, "RK messages fit one addon message (" .. longest .. ")")
-- invalid input
local function rk(text) B.fire("CHAT_MSG_ADDON", "DuetFvr", text, "PARTY", "Levv") end
b2.state.search = ""
B.ns.DB().recipesPartner.levv = nil
rk("RK^1^1^1^abc,-5,0,99999999,3.5,2330,0x10,2331")
local s1 = B.ns.Book.PartnerSet("Alchemy")
check(s1 and s1[2330] and s1[2331] and not s1[0] and not s1[-5] and not s1[99999999] and not s1[3.5], "invalid ids are rejected, valid kept")
local n0 = 0 for _ in pairs(s1) do n0 = n0 + 1 end
check(n0 == 2, "exactly the valid ids stored (" .. n0 .. ")")
rk("RK^99^1^1^2329") rk("RK^0^1^1^2329") rk("RK^x^1^1^2329") rk("RK^1^2^1^2329") rk("RK^1^1^99^2329") rk("RK^1^1^1") rk("RK")
check(B.ns.Book.PartnerSet("Alchemy")[2329] == nil and B.ns.Book.PartnerSet("Blacksmithing") == nil, "bad profession / chunk numbers are ignored")
rk("RK^2^1^2^3115,3116") rk("RK^2^2^2^3117,notanumber")
local s2 = B.ns.Book.PartnerSet("Blacksmithing")
check(s2 and s2[3115] and s2[3116] and s2[3117], "chunks of one transfer merge")
rk("RK^3^2^2^7418")
check(B.ns.Book.PartnerSet("Enchanting") == nil, "a chunk without its first part is dropped")
local many = {}
for i = 1, 300 do many[i] = tostring(1000 + i) end
for c = 1, 20 do rk("RK^4^" .. c .. "^20^" .. table.concat(many, ",", 1, 40)) end
local cnt = 0 for _ in pairs(B.ns.Book.PartnerSet("Engineering") or {}) do cnt = cnt + 1 end
check(cnt > 0 and cnt <= b2.MAX_KNOWN, "partner set is capped (" .. cnt .. ")")
-- a stranger (not in the group) is ignored
B.fire("CHAT_MSG_ADDON", "DuetFvr", "RK^5^1^1^2329", "PARTY", "Stranger")
check(B.ns.DB().recipesPartner.stranger == nil, "RK from someone outside the group is ignored")
-- RQ is answered with chunked low-priority messages
local sentBefore = A.sent
A.fire("CHAT_MSG_ADDON", "DuetFvr", "RQ", "PARTY", "Julcia")
tick(5, { A, B })
check(A.sent > sentBefore, "RQ is answered")

-- 7. UI --------------------------------------------------------------------------------------
local bf = A.env.DuetRecipeBook
check(bf ~= nil and Bk.frame == bf and not bf.shown, "book frame exists and starts hidden")
check(A.ns.UI.byName.DuetRecipeBook ~= nil, "book window is in the position registry")
check(Bk.state.mode == "missing", "default filter is missing-only")
A.slash("book")
check(bf.shown and bf.rows[1].rec ~= nil, "/duet book opens a filled list")
check(Bk.state.prof == 1, "first opening starts on the character's own profession (Alchemy)")
local anyKnown = false
for _, rec in ipairs(Bk.state.list) do if (Bk.Who(rec)) then anyKnown = true end end
check(not anyKnown and #Bk.state.list == #Bk.Filter(1, "", "all", nil) - 4, "default view lists only recipes I do not know")
check(bf.rows[1].name.text:find("|cff", 1, true) and bf.rows[1].src.text ~= "" and bf.rows[1].skill.text:find("Skill", 1, true), "rows have a coloured name, skill and a source text")
check(bf.title.text == "Recipe Book - Alchemy", "title names the profession")
-- show known toggle
bf.known.GetChecked = function() return true end
bf.known.scripts.OnClick(bf.known)
check(Bk.state.mode == "all" and #Bk.state.list == #Bk.Filter(1, "", "all", nil), "Show known toggle adds the known recipes")
bf.known.GetChecked = function() return false end
bf.known.scripts.OnClick(bf.known)
check(Bk.state.mode == "missing" and #Bk.state.list == #Bk.Filter(1, "", "missing", nil), "Show known off again hides them")
-- who knows it (partner / alt) is shown in green on the entry
local bank = Bk.Index().bySpell[2331]
check(Bk.WhoLine(bank) == "You, Bank know it", "alt known line (" .. tostring(Bk.WhoLine(bank)) .. ")")
-- hint when a profession was never scanned
A.env.GetProfessions = function() return 1, 2 end
A.env.GetProfessionInfo = function(i) return i == 1 and "Alchemy" or "Blacksmithing" end
-- bookmarks: own professions first
local order = Bk.TabOrder()
check(order[1].key == "all" and order[2].key == "Alchemy" and order[2].star and order[3].key == "Blacksmithing" and order[3].star, "own professions come first with a star")
check(not order[#order].star, "other professions follow unstarred")
check(Bk.HintFor(1) == nil, "no hint for a scanned profession")
check(Bk.HintFor(2) == "Open your Blacksmithing window once so the book knows what you already have.", "hint for a profession without a scan")
check(Bk.HintFor(6) == nil, "no hint for a profession the character does not have")
Bk.SetProfession("Blacksmithing")
Bk.Refresh()
check(bf.hint.text:find("Open your Blacksmithing window once", 1, true), "hint is shown on the page")
Bk.SetProfession("Alchemy")
Bk.Refresh()
check(bf.hint.text == "", "no hint on a scanned page")
-- paging
Bk.SetProfession("all")
Bk.Refresh()
local pg, pages, cnt = Bk.PageInfo()
check(pg == 1 and pages == math.ceil(cnt / 14) and pages > 1, "paging: pages (" .. pages .. ")")
check(#bf.rows == 14 and bf.rows[14].rec ~= nil and bf.pageL.text == "1" and bf.pageR.text == "2", "a spread shows 14 recipes and page numbers 1-2")
local first = bf.rows[1].rec
check(Bk.TurnPage(1) and Bk.state.offset == 14 and bf.rows[1].rec ~= first and bf.pageL.text == "3" and bf.pageR.text == "4", "next page turns to pages 3-4")
check(Bk.TurnPage(-1) and Bk.state.offset == 0 and not Bk.TurnPage(-1), "prev page returns; cannot go below the first")
bf.next.scripts.OnClick(bf.next)
check(Bk.state.offset == 14, "Next button turns the page")
bf.prev.scripts.OnClick(bf.prev)
check(Bk.state.offset == 0, "Prev button turns back")
Bk.state.offset = 14 * (pages + 5)
Bk.Refresh()
check(Bk.state.offset == (pages - 1) * 14, "offset is clamped to the last page")
Bk.state.offset = 0
A.slash("book")
check(not bf.shown, "/duet book again closes it")
A.slash("recipes lion")
check(bf.shown and Bk.state.search == "lion" and Bk.state.prof == 0 and #Bk.state.list == 0, "/duet recipes <text> opens with the search applied (known recipes are hidden by default)")
Bk.SetShowKnown(true)
check(Bk.state.list[1] and Bk.state.list[1].spell == 2329 and bf.rows[1].rec.spell == 2329, "with Show known the searched recipe is listed")
Bk.SetShowKnown(false)
A.slash("ksiega alchemy")
check(Bk.state.prof == 1 and Bk.state.search == "", "/duet ksiega <profession> selects the tab")
A.slash("book blacksmithing")
check(Bk.state.prof == 2, "profession by name")
-- bookmark click
local tb = Bk.tabs.buttons[2]
check(tb.def and tb.def.key == "Alchemy", "first bookmark after All is my profession")
tb.scripts.OnClick(tb)
check(Bk.state.prof == 1, "clicking a bookmark selects the profession")
-- controls
bf.modeBtn.scripts.OnClick(bf.modeBtn)
check(Bk.state.mode == "mine" and bf.modeBtn.text == "Filter: Known by me", "filter button cycles")
bf.modeBtn.scripts.OnClick(bf.modeBtn)
check(Bk.state.mode == "partner", "filter button cycles again")
Bk.state.mode = "missing"
bf.srcBtn.scripts.OnClick(bf.srcBtn)
check(Bk.state.src == "T" and bf.srcBtn.text == "Source: Trainer", "source button cycles")
Bk.state.src = nil
bf.search.text = "plans"
bf.search.GetText = function(self) return self.text end
bf.search.scripts.OnTextChanged(bf.search)
check(Bk.state.search == "plans", "typing in the search box filters")
Bk.state.search, Bk.state.prof = "", 0
Bk.Refresh()
bf.scripts.OnMouseWheel(bf, -1)
check(Bk.state.offset == 14, "mouse wheel turns the page")
bf.scripts.OnMouseWheel(bf, 1) bf.scripts.OnMouseWheel(bf, 1)
check(Bk.state.offset == 0, "page offset never goes below zero")
-- tooltip + shift-click
local row = bf.rows[1]
row.scripts.OnEnter(row)
check(A.env.GameTooltip.link ~= nil and #A.env.GameTooltip.lines > 2, "hover builds a tooltip with source lines")
A.shift = true
row.scripts.OnClick(row)
check(A.linked ~= nil and A.linked:find("|H", 1, true), "shift-click links the recipe in chat")
A.shift = false A.linked = nil
row.scripts.OnClick(row)
check(A.linked == nil, "plain click does nothing")
-- help and options
clear(A)
A.slash("help professions")
check(chat(A, "/duet book"), "help category Professions lists /duet book")
local O = A.ns.Options
check(O and O.bookBtn ~= nil, "options have the Open recipe book button")
bf.shown = false
O.bookBtn.scripts.OnClick(O.bookBtn)
check(bf.shown, "options button opens the book")
check(A.env.DuetForeverDB.recipesLearned ~= nil and A.env.DuetForeverDB.recipesKnown ~= nil, "saved variables tables exist")
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ PRE = nil, SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/RecipeData.lua", DIR .. "/Book.lua", DIR .. "/Options.lua" } }, { __index = _G })); chunk()
