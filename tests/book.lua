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
local function pre(env, mk, c)
  -- record geometry and textures of every frame / texture / font string (SetPoint offsets, SetSize, SetTexture, SetTexCoord)
  local function instrument(o)
    if rawget(o, "_inst") then return o end
    rawset(o, "_inst", true)
    rawset(o, "SetPoint", function(self, ...) local t = rawget(self, "pts") if not t then t = {} rawset(self, "pts", t) end t[#t + 1] = { ... } end)
    rawset(o, "ClearAllPoints", function(self) rawset(self, "pts", nil) end)
    rawset(o, "SetSize", function(self, w, h) self.w, self.h = w, h end)
    rawset(o, "SetWidth", function(self, w) self.w = w end)
    rawset(o, "SetHeight", function(self, h) self.h = h end)
    rawset(o, "SetTexture", function(self, t) if BADTEX and tostring(t):find("Parchment", 1, true) then self.tex = nil else self.tex = t end end)
    rawset(o, "GetTexture", function(self) return rawget(self, "tex") end)
    rawset(o, "SetTexCoord", function(self, ...) self.coord = { ... } end)
    rawset(o, "SetFontObject", function(self, n) self.fontObj = n end)
    for _, k in ipairs({ "CreateTexture", "CreateFontString" }) do
      rawset(o, k, function(self) local r = instrument(mk()) r.parent = self return r end)
    end
    return o
  end
  local cf = env.CreateFrame
  env.CreateFrame = function(...) local r = instrument(cf(...)) r.parent = select(3, ...) return r end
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
local starters = 0
for _, rec in ipairs(Bk.Filter(1, "", "all", nil)) do if Bk.IsStarter(rec) and not (rec.spell == 2329 or rec.spell == 2330) then starters = starters + 1 end end
check(starters > 0, "Alchemy has starter recipes (" .. starters .. ")")
check(#mine == 3 + starters, "known by me filter: scanned + starter recipes (" .. #mine .. ")")
check(#miss == #Bk.Filter(1, "", "all", nil) - 3 - starters, "missing filter is the rest")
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
check(not anyKnown and #Bk.state.list == #Bk.Filter(1, "", "all", nil) - 4 - starters, "default view lists only recipes I do not know")
check(bf.rows[1].name.text:find("|cff", 1, true) and bf.rows[1].src.text ~= "" and bf.rows[1].skill.text:find("Skill", 1, true), "rows have a coloured name, skill and a source text")
check(bf.title.text == "Recipe Book - Alchemy", "title names the profession")
-- dropdowns (no MenuUtil / UIDropDownMenu in the test client: the plain popup list)
check(rawget(bf, "known") == nil and rawget(bf, "modeBtn") == nil and rawget(bf, "srcBtn") == nil, "old Show known checkbox and cycling buttons are gone")
local sd, cd = bf.showDD, bf.srcDD
check(sd and cd and sd.kind == "popup" and Bk.DropdownKind() == "popup", "popup fallback is used without the menu APIs")
check(sd.button.text == "Missing" and cd.button.text == "Any" and sd.labelFs.text == "Show" and cd.labelFs.text == "Source", "dropdowns show label and current choice")
check(not sd.popup:IsShown(), "popup starts closed")
sd.button.scripts.OnClick(sd.button)
check(sd.popup:IsShown() and sd.popup.catcher:IsShown() and #sd.popup.items == 5, "clicking the button opens the Show list (5 options)")
check(sd.popup.items[3].t1.text:find("Known by partner", 1, true) and sd.popup.items[3].t2.text == "Julcia can craft it for you", "partner option has a grey description with the name")
check(sd.popup.items[1].t2.text == "Recipes you do not know yet" and sd.popup.items[5].t1.text:find("Everything", 1, true), "Show options and descriptions")
sd.popup.items[5].scripts.OnClick(sd.popup.items[5])
check(Bk.state.mode == "all" and #Bk.state.list == #Bk.Filter(1, "", "all", nil) and sd.button.text == "Everything" and not sd.popup:IsShown(), "choosing Everything lists known recipes, updates the text and closes")
check(Bk.SummaryText():find("Showing: Alchemy recipes, from any source (" .. #Bk.state.list .. ")", 1, true), "full summary for Everything: " .. Bk.SummaryText())
check(bf.summary.text == #Bk.state.list .. " recipes", "page shows only the short count for Everything: " .. bf.summary.text)
sd.button.scripts.OnClick(sd.button)
sd.popup.items[1].scripts.OnClick(sd.popup.items[1])
check(Bk.state.mode == "missing" and #Bk.state.list == #Bk.Filter(1, "", "missing", nil), "choosing Missing hides them again")
check(Bk.SummaryText() == "Showing: Alchemy recipes you do not know yet, from any source (" .. #Bk.state.list .. ")", "summary: " .. Bk.SummaryText())
cd.button.scripts.OnClick(cd.button)
check(cd.popup.items[2].t1.text:find("Trainer", 1, true) and cd.popup.items[7].t1.text:find("World", 1, true) and not cd.popup.items[8], "Source list: Any, Trainer ... World")
cd.popup.items[2].scripts.OnClick(cd.popup.items[2])
check(Bk.state.src == "T" and cd.button.text == "Trainer" and Bk.SummaryText():find("from trainers (", 1, true) and bf.summary.text == Bk.CountText(), "Source dropdown filters and updates the summary")
Bk.SetSource(nil)
check(cd.button.text == "Any" and Bk.state.src == nil, "Source back to Any")
sd.button.scripts.OnClick(sd.button) cd.button.scripts.OnClick(cd.button)
check(not sd.popup:IsShown() and cd.popup:IsShown(), "opening one list closes the other")
cd.popup.catcher.scripts.OnClick(cd.popup.catcher)
check(not cd.popup:IsShown(), "clicking outside closes the list")
bf.search.text = "lion" bf.search.GetText = function(self) return self.text end
Bk.SetSearch("lion")
check(Bk.SummaryText():find(', matching "lion" (', 1, true), "summary mentions the search")
Bk.SetSearch("")
-- who knows it (partner / alt) is shown in green on the entry
local bank = Bk.Index().bySpell[2331]
check(Bk.WhoLine(bank) == "You, Bank know it", "alt known line (" .. tostring(Bk.WhoLine(bank)) .. ")")
-- hint when a profession was never scanned
A.env.GetProfessions = function() return 1, 2 end
A.env.GetProfessionInfo = function(i) return i == 1 and "Alchemy" or "Blacksmithing" end
Bk.InvalidateKnown()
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
check(pg == 1 and pages == math.ceil(cnt / 12) and pages > 1, "paging: pages (" .. pages .. ")")
check(#bf.rows == 12 and bf.rows[12].rec ~= nil and bf.pageL.text == "1" and bf.pageR.text == "2", "a spread shows 12 recipes and page numbers 1-2")
check(bf.progress.text == "Page 1 of " .. pages, "progress text: " .. bf.progress.text)
local first = bf.rows[1].rec
check(Bk.TurnPage(1) and Bk.state.offset == 12 and bf.rows[1].rec ~= first and bf.pageL.text == "3" and bf.pageR.text == "4", "next page turns to pages 3-4")
check(Bk.TurnPage(-1) and Bk.state.offset == 0 and not Bk.TurnPage(-1), "prev page returns; cannot go below the first")
bf.next.scripts.OnClick(bf.next)
check(Bk.state.offset == 12, "Next button turns the page")
bf.prev.scripts.OnClick(bf.prev)
check(Bk.state.offset == 0, "Prev button turns back")
Bk.state.offset = 12 * (pages + 5)
Bk.Refresh()
check(Bk.state.offset == cnt - 12 and bf.rows[12].rec == Bk.state.list[cnt] and bf.progress.text == "Page " .. pages .. " of " .. pages, "offset is clamped so the last entry ends the list")
Bk.state.offset = 0
A.slash("book")
check(not bf.shown, "/duet book again closes it")
A.slash("recipes lion")
check(bf.shown and Bk.state.search == "lion" and Bk.state.prof == 0 and #Bk.state.list == 0, "/duet recipes <text> opens with the search applied (known recipes are hidden by default)")
Bk.SetMode("all")
check(Bk.state.list[1] and Bk.state.list[1].spell == 2329 and bf.rows[1].rec.spell == 2329, "with Show known the searched recipe is listed")
Bk.SetMode("missing")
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
Bk.SetMode("mine")
check(Bk.state.mode == "mine" and sd.button.text == "Known by me", "Show dropdown: Known by me")
Bk.SetMode("partner")
check(Bk.state.mode == "partner" and sd.button.text == "Known by partner", "Show dropdown: Known by partner")
Bk.SetMode("bogus")
check(Bk.state.mode == "partner", "unknown mode is ignored")
Bk.SetMode("missing")
-- search typing is throttled (0.2 s) and filters as you type
local t0 = #Bk.state.list
bf.search.text = "plans"
bf.search.scripts.OnTextChanged(bf.search)
check(Bk.state.search == "" and bf.clearBtn.shown, "typing does not filter instantly; the x button appears")
bf.search.text = "plan"
bf.search.scripts.OnTextChanged(bf.search)
tick(0.3, { A, B })
check(Bk.state.search == "plan" and #Bk.state.list <= t0 and Bk.SummaryText():find('matching "plan"', 1, true), "after 0.2 s the latest text filters")
bf.clearBtn.scripts.OnClick(bf.clearBtn)
check(Bk.state.search == "" and bf.search.text == "" and not bf.clearBtn.shown and #Bk.state.list == t0, "x clears the search")
check(bf.search.scripts.OnEscapePressed ~= nil, "Escape handler present")
local cleared = false
bf.search.ClearFocus = function() cleared = true end
bf.search.scripts.OnEscapePressed(bf.search)
check(cleared, "Escape clears focus")
Bk.state.search, Bk.state.prof, Bk.state.mode, Bk.state.src = "", 0, "all", nil
Bk.Refresh()
-- wheel: one entry at a time, the two pages are one continuous list
local nL = #Bk.state.list
bf.scripts.OnMouseWheel(bf, -1)
check(Bk.state.offset == 1 and bf.rows[1].rec == Bk.state.list[2] and bf.rows[7].rec == Bk.state.list[8] and bf.rows[12].rec == Bk.state.list[13], "wheel down moves by one entry across both pages")
bf.scripts.OnMouseWheel(bf, -1)
check(Bk.state.offset == 2 and bf.progress.text == "Page 1 of " .. math.ceil(nL / 12), "wheel again: offset 2, progress " .. bf.progress.text)
bf.scripts.OnMouseWheel(bf, 1) bf.scripts.OnMouseWheel(bf, 1) bf.scripts.OnMouseWheel(bf, 1)
check(Bk.state.offset == 0, "wheel never goes above the top")
for _ = 1, nL + 5 do bf.scripts.OnMouseWheel(bf, -1) end
check(Bk.state.offset == nL - 12 and bf.rows[12].rec == Bk.state.list[nL] and bf.progress.text == "Page " .. math.ceil(nL / 12) .. " of " .. math.ceil(nL / 12), "wheel clamps at the end (last entry on the last row)")
Bk.TurnPage(-1)
check(Bk.state.offset == nL - 24, "Prev still turns a whole spread")
-- reset to the top on filter / tab / search changes; refresh keeps the position
Bk.state.offset = 5
Bk.Refresh()
check(Bk.state.offset == 5, "refresh from item data keeps the scroll position")
Bk.SetMode("missing")
check(Bk.state.offset == 0, "changing Show resets to the top")
Bk.state.offset = 5 Bk.SetSource("V")
check(Bk.state.offset == 0, "changing Source resets to the top")
Bk.SetSource(nil)
Bk.state.offset = 5 Bk.SetProfession("Blacksmithing")
check(Bk.state.offset == 0, "changing the tab resets to the top")
Bk.SetProfession("all")
Bk.state.offset = 5 Bk.SetSearch("potion")
check(Bk.state.offset == 0, "changing the search resets to the top")
Bk.SetSearch("")
Bk.state.mode = "missing"
Bk.Refresh()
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

-- 8. v0.5.1: IsPlayerSpell, starter recipes, names, own professions, default tab, show all --------------------------
do
  local ix = Bk.Index()
  local plain -- a non-starter Alchemy recipe nobody scanned
  for _, rec in ipairs(ix.list[1]) do
    if not Bk.IsStarter(rec) and not rec.learned and not (A.ns.DB().recipesKnown["Levv-Realm"].Alchemy[rec.spell]) and rec.spell ~= 2331 then plain = rec break end
  end
  A.env.GetProfessions = function() return end
  A.env.GetProfessionInfo = nil
  Bk.InvalidateKnown()
  check(not (Bk.Who(plain)), "unknown recipe is missing before IsPlayerSpell says otherwise")
  A.env.IsPlayerSpell = function(id) return id == plain.spell end
  Bk.InvalidateKnown()
  check((Bk.Who(plain)), "IsPlayerSpell(craft spell) makes a recipe known")
  local still = false
  for _, rec in ipairs(Bk.Filter(1, "", "missing", nil)) do if rec == plain then still = true end end
  check(not still, "IsPlayerSpell-known recipe is not in the missing list")
  A.env.IsPlayerSpell = function() error("boom") end
  Bk.InvalidateKnown()
  check(not (Bk.Who(plain)), "a failing IsPlayerSpell is ignored (pcall)")
  A.env.IsPlayerSpell = function() return false end
  Bk.InvalidateKnown()
  -- starter recipes: known when the character has the profession
  local starter = ix.bySpell[2330]
  check(Bk.IsStarter(starter), "Minor Healing Potion is a starter recipe")
  local bsStarter, taiStarter
  for _, rec in ipairs(ix.list[2]) do if Bk.IsStarter(rec) then bsStarter = rec break end end
  for _, rec in ipairs(ix.list[6]) do if Bk.IsStarter(rec) then taiStarter = rec break end end
  check(bsStarter and taiStarter, "Blacksmithing and Tailoring have starter recipes")
  check(not (Bk.Who(bsStarter)), "starter recipe of a profession the character lacks is not known")
  -- OwnProfs through the profession spell ids (any rank)
  A.env.IsPlayerSpell = function(id) return id == 2019 or id == 3909 or id == 7413 end
  Bk.InvalidateKnown()
  local own = Bk.OwnProfs()
  check(own[6] and own[3] and not own[2], "OwnProfs: Tailoring (rank 2) and Enchanting (rank 3) from profession spell ids")
  check(own[1], "OwnProfs: Alchemy still comes from the scanned list")
  A.env.IsPlayerSpell = function(id) return id == 3100 or id == 3909 or id == 7413 end
  Bk.InvalidateKnown()
  own = Bk.OwnProfs()
  check(own[2] and own[6] and own[3], "OwnProfs: Blacksmithing rank id")
  check((Bk.Who(bsStarter)) and (Bk.Who(taiStarter)), "starter recipes count as known once the profession is owned")
  local oKeys = Bk.TabOrder()
  check(oKeys[2].star and oKeys[3].star and oKeys[4].star and oKeys[5].star and not oKeys[6].star, "tab order: four own professions starred")
  -- skill lines with a differently cased name and a header row
  A.env.IsPlayerSpell = function() return false end
  A.env.GetNumSkillLines = function() return 3 end
  A.env.GetSkillLineInfo = function(i) if i == 1 then return "Professions", true end if i == 2 then return "tailoring", false end return "Cooking", false end
  Bk.InvalidateKnown()
  own = Bk.OwnProfs()
  check(own[6] and own[7], "OwnProfs: skill lines are matched case-insensitively")
  A.env.GetNumSkillLines = nil
  -- the cache is kept until SKILL_LINES_CHANGED
  A.env.IsPlayerSpell = function(id) return id == 2108 end
  check(not Bk.OwnProfs()[5], "OwnProfs is cached")
  Bk._ev.scripts.OnEvent(Bk._ev, "SKILL_LINES_CHANGED")
  check(Bk.OwnProfs()[5], "SKILL_LINES_CHANGED recomputes it")
  A.env.IsPlayerSpell = function(id) return id == 2331 end
  Bk._ev.scripts.OnEvent(Bk._ev, "SPELLS_CHANGED")
  check((Bk.Who(ix.bySpell[2331])), "SPELLS_CHANGED refreshes the known cache")
  -- names
  local idn = 2332
  local nrec = ix.bySpell[idn]
  A.env.C_Spell.GetSpellName = function(id) if id == idn and not A.nameReady then return nil end return NAMES[id] or ("Spell" .. id) end
  A.env.C_Item.GetItemNameByID = function(id) if A.itemReady then return "Item" .. id end end
  local requestedId
  A.env.C_Item.RequestLoadItemDataByID = function(id) requestedId = id end
  Bk.Index(true)
  nrec = Bk.Index().bySpell[idn]
  check(Bk.Name(nrec) == "Recipe " .. idn, "unresolved name falls back to Recipe <id>")
  check(requestedId ~= nil, "an uncached item is requested with RequestLoadItemDataByID")
  A.nameReady = true
  check(Bk.Name(nrec) == "Spell" .. idn, "the fallback is not cached: the spell name wins once available")
  A.env.C_Spell.GetSpellName = function(id) return NAMES[id] or ("Spell" .. id) end
  check(Bk.Name(Bk.Index().bySpell[2330]) == "Minor Healing Potion", "name comes from the spell name first")
  -- GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT refresh the open book
  bf.shown = true
  Bk.Refresh()
  Bk.state.refreshes = nil
  local before = bf.rows[1].name.text
  Bk._ev.scripts.OnEvent(Bk._ev, "ITEM_DATA_LOAD_RESULT")
  tick(2, { A })
  check(bf.rows[1].name.text == before or bf.rows[1].name.text ~= nil, "item data events refresh the page without errors")
  -- default tab and show all professions
  bf.shown = false
  A.env.IsPlayerSpell = function(id) return id == 7413 end
  A.env.DuetForeverDB.recipesKnown["Levv-Realm"] = nil
  Bk.state.touched, Bk.state.prof, Bk.state.search = false, 0, ""
  Bk.state.showAll = false
  Bk.InvalidateKnown()
  A.slash("book")
  check(Bk.state.prof == 3, "default tab is the character's first own profession (Enchanting)")
  Bk.SetProfession("all")
  Bk.Refresh()
  local onlyOwn = true
  for _, rec in ipairs(Bk.state.list) do if rec.prof ~= 3 then onlyOwn = false end end
  check(onlyOwn and #Bk.state.list > 0, "All tab shows only own professions by default")
  check(bf.title.text == "Recipe Book - My Professions", "All tab title says My Professions")
  bf.allProfs.GetChecked = function() return true end
  bf.allProfs.scripts.OnClick(bf.allProfs)
  local profs = {}
  for _, rec in ipairs(Bk.state.list) do profs[rec.prof] = true end
  check(Bk.state.showAll and profs[3] and profs[1] and profs[6], "Show all professions lists every profession")
  bf.allProfs.GetChecked = function() return false end
  bf.allProfs.scripts.OnClick(bf.allProfs)
  check(not Bk.state.showAll and #Bk.state.list == #Bk.Filter(3, "", "missing", nil), "Show all professions off again")
  local order2 = Bk.TabOrder()
  check(order2[2].key == "Enchanting" and order2[2].own and not order2[3].own, "other professions' bookmarks are not own (greyed)")
  check(Bk.PER_PAGE == 6 and #bf.rows == 12, "6 entries per page")
  -- 0.5.3 page art: Spellbook-Page-1 on the left, the same texture mirrored on the right, never Page-2
  local pageTex = {}
  for _, fr in ipairs(A.frames) do
    for _, t in ipairs({ fr }) do
      if t.tex and tostring(t.tex):find("Spellbook", 1, true) then pageTex[#pageTex + 1] = t end
    end
  end
  local anyPage2, left, right = false, nil, nil
  for _, t in ipairs(pageTex) do
    if t.tex:find("Page-2", 1, true) then anyPage2 = true end
    if t.coord and t.coord[1] == 1 and t.coord[2] == 0 then right = t elseif t.coord then left = t end
  end
  check(#pageTex == 0 or not anyPage2, "no Spellbook-Page-2 texture is used")
  check(Bk.PAGE_TEX == "Interface\\AddOns\\DuetForever\\Textures\\Parchment" and Bk.PAGE_TEX_FALLBACK == "Interface\\Spellbook\\Spellbook-Page-1", "page art is our Parchment texture, fallback Spellbook-Page-1")
  check(Bk.PAGE_COORD_MIRROR[1] == 1 and Bk.PAGE_COORD_MIRROR[2] == 0 and Bk.PAGE_COORD_MIRROR[3] == 0 and Bk.PAGE_COORD_MIRROR[4] == 1, "right page is mirrored: SetTexCoord(1, 0, 0, 1)")
  check(Bk.PAGE_COORD[1] == 0 and Bk.PAGE_COORD[2] == 1, "left page is not mirrored")
  local pl, pr = Bk.pages[1], Bk.pages[2]
  check(pl and pr and #Bk.pages == 2 and pl.tex.tex == Bk.PAGE_TEX and pr.tex.tex == Bk.PAGE_TEX, "both pages use Parchment.tga")
  check(pl.tex.coord[1] == 0 and pl.tex.coord[2] == 1 and pr.tex.coord[1] == 1 and pr.tex.coord[2] == 0 and pr.tex.coord[3] == 0 and pr.tex.coord[4] == 1, "left normal, right mirrored")
  BADTEX = true
  local C = newClient("Cara", "MAGE", {})
  BADTEX = nil
  local cp = C.ns.Book.pages
  check(#cp == 2 and cp[1].tex.tex == "Interface\\Spellbook\\Spellbook-Page-1" and cp[2].tex.tex == "Interface\\Spellbook\\Spellbook-Page-1" and cp[2].tex.coord[1] == 1,
    "texture that fails to load (GetTexture nil) falls back to Spellbook-Page-1")
  check(Bk.ART == nil and Bk.ApplyArt == nil, "custom cover/spread/bookmark/divider textures are gone")
  local tf = io.open(arg[1] .. "/Textures/Parchment.tga", "rb")
  check(tf ~= nil, "Parchment.tga is shipped") if tf then local d = tf:read("*a") tf:close() check(#d > 1000000 and #d < 1153433 and d:byte(3) == 2 and d:byte(17) == 32, "Parchment.tga: uncompressed 32-bit, 512x512, under 1.1 MB (" .. #d .. ")") end
  check(rawget(bf, "status") == nil and rawget(bf, "credit") == nil, "no partner-list status line and no data credit footer in the window")
  check(Bk.LAYOUT.LC + Bk.LAYOUT.CW <= Bk.LAYOUT.centre - 24 and Bk.LAYOUT.RC >= Bk.LAYOUT.centre + 24, "entries keep 24 px clear of the gutter")
  check(Bk.LAYOUT.FW == 880 and Bk.LAYOUT.FH == 590, "window 880x590 (equal margin around both pages)")
end

-- 8b. v0.5.4: geometry. Absolute rects computed from the mock's SetPoint / SetSize (x right, y down, frame top-left = 0,0)
GEO = {}
do
  local L = Bk.LAYOUT
  local PTS = { TOPLEFT = { 0, 0 }, TOP = { .5, 0 }, TOPRIGHT = { 1, 0 }, LEFT = { 0, .5 }, CENTER = { .5, .5 }, RIGHT = { 1, .5 },
                BOTTOMLEFT = { 0, 1 }, BOTTOM = { .5, 1 }, BOTTOMRIGHT = { 1, 1 } }
  local rect
  rect = function(o)
    if o == bf then return { x = 0, y = 0, w = L.FW, h = L.FH } end
    local p = rawget(o, "pts") and o.pts[1]
    assert(p, "element without SetPoint")
    local pt, rel, rpt, ox, oy
    if type(p[2]) == "number" then pt, rel, rpt, ox, oy = p[1], rawget(o, "parent"), p[1], p[2], p[3]
    elseif type(p[3]) == "string" then pt, rel, rpt, ox, oy = p[1], p[2], p[3], p[4] or 0, p[5] or 0
    else pt, rel, rpt, ox, oy = p[1], p[2], p[1], p[3] or 0, p[4] or 0 end
    local pr = rect(rel)
    local w, h = rawget(o, "w"), rawget(o, "h")
    assert(w and h, "element without size")
    local ax = pr.x + PTS[rpt][1] * pr.w + ox
    local ay = pr.y + PTS[rpt][2] * pr.h - oy
    return { x = ax - PTS[pt][1] * w, y = ay - PTS[pt][2] * h, w = w, h = h }
  end
  GEO.rect = rect
  local function R(o) local r = rect(o) return r.x, r.y, r.x + r.w, r.y + r.h end
  local function overlap(a, b)
    local ax1, ay1, ax2, ay2 = R(a) local bx1, by1, bx2, by2 = R(b)
    return ax1 < bx2 and bx1 < ax2 and ay1 < by2 and by1 < ay2
  end
  local function inside(o, x1, y1, x2, y2)
    local a, b, c, d = R(o) return a >= x1 - 1e-6 and b >= y1 - 1e-6 and c <= x2 + 1e-6 and d <= y2 + 1e-6
  end
  local function fmt(o) local a, b, c, d = R(o) return string.format("[%g,%g..%g,%g]", a, b, c, d) end
  local PGL = { x = L.LX, y = L.PY, w = L.PW, h = L.PH }
  local PGR = { x = L.RX, y = L.PY, w = L.PW, h = L.PH }
  local pagesTop, pagesBottom = L.PY, L.PY + L.PH
  local function name(o) return GEO.names and GEO.names[o] or "?" end

  -- frame, pages, spine
  check(L.LX == L.MARGIN and L.PY == L.MARGIN and L.FW - (L.RX + L.PW) == L.MARGIN and L.FH - (L.PY + L.PH) == L.MARGIN, "leather margin is equal on all four sides (" .. L.MARGIN .. ")")
  check(L.LX + L.PW + L.GUT / 2 == L.FW / 2 and L.RX - (L.LX + L.PW) == L.GUT, "spine is centred in the frame")
  for i, pg in ipairs(Bk.pages) do
    local want = i == 1 and PGL or PGR
    local br, tr = rect(pg.base), rect(pg.tex)
    check(br.x == want.x and br.y == want.y and br.w == want.w and br.h == want.h, "page " .. i .. " fill is exactly the page rect")
    check(tr.x == br.x and tr.y == br.y and tr.w == br.w and tr.h == br.h, "page " .. i .. " texture exactly fills the page (no overflow, no gap)")
  end
  check(rect(bf.title).x + rect(bf.title).w / 2 == L.FW / 2 and rect(bf.title).y + rect(bf.title).h <= pagesTop and rect(bf.title).y >= 0, "title is centred on the top frame, above the pages")
  -- gutter shadow strips: inside their page, touching the spine
  for i, t in ipairs(Bk.gutterBands) do
    local left = i % 2 == 1
    check(inside(t, left and L.LX or L.RX, pagesTop, left and L.LX + L.PW or L.RX + L.PW, pagesBottom), "gutter band " .. i .. " lies inside its page")
  end

  -- elements, grouped by page
  local N, left, right, all = {}, {}, {}, {}
  local function add(list, o, nm) N[o] = nm list[#list + 1] = o end
  GEO.names = N
  add(left, bf.search, "search box") add(left, bf.clearBtn, "clear x") add(left, bf.showDD.button, "Show dd") add(left, bf.showDD.labelFs, "Show label")
  add(left, bf.srcDD.button, "Source dd") add(left, bf.srcDD.labelFs, "Source label") add(left, bf.allProfs, "all-profs check") add(left, bf.allProfsLabel, "all-profs label")
  add(left, bf.prev, "Prev")
  add(right, bf.summary, "summary") add(right, bf.sortDD.button, "Sort dd") add(right, bf.sortDD.labelFs, "Sort label") add(right, bf.hint, "hint") add(right, bf.next, "Next")
  add(right, bf.track, "scroll track")
  -- search label: the first font string with text "Search" that is a child of the frame
  for _, fr in ipairs(A.frames) do if fr.text == "Search" and fr.parent == bf then add(left, fr, "Search label") end end
  add(left, bf.empty, "empty text")
  local rowEls = {}
  for i, row in ipairs(bf.rows) do
    local isLeft = i <= Bk.PER_PAGE
    local grp = isLeft and left or right
    add(grp, row, "row " .. i)
    for _, k in ipairs({ "icon", "name", "skill", "prof", "srcIcon", "src", "who" }) do rowEls[#rowEls + 1] = { row, row[k], "row " .. i .. " " .. k } end
  end
  add(left, bf.pageL, "page number L") add(right, bf.pageR, "page number R")

  -- containment: >= IN_OUT from the outer edge and >= IN_GUT from the gutter on each page (the track may use the outer margin down to 16 px)
  local function bounds(isLeft, o)
    local lo, hi = isLeft and L.LX + L.IN_OUT or L.RX + L.IN_GUT, isLeft and L.LX + L.PW - L.IN_GUT or L.RX + L.PW - L.IN_OUT
    if o == bf.track then lo, hi = L.RX + L.PW - 16 - 3, L.RX + L.PW - 16 end
    return lo, hi
  end
  local bad = {}
  for _, isLeft in ipairs({ true, false }) do
    for _, o in ipairs(isLeft and left or right) do
      local lo, hi = bounds(isLeft, o)
      if o == bf.pageL or o == bf.pageR then lo, hi = lo, hi end
      if not inside(o, lo, pagesTop + 16, hi, pagesBottom - 16) then bad[#bad + 1] = N[o] .. fmt(o) end
    end
  end
  check(#bad == 0, "header, rows, pager and track stay inside the page margins: " .. table.concat(bad, "; "))
  -- all rows hide-proof: row sub-elements inside their row, no overlaps among them
  local badRow, badOv = {}, {}
  for i = 1, #bf.rows do
    local row = bf.rows[i]
    local els = {}
    for _, e in ipairs(rowEls) do if e[1] == row then els[#els + 1] = e end end
    for _, e in ipairs(els) do
      local rr = rect(row)
      if not inside(e[2], rr.x, rr.y, rr.x + rr.w, rr.y + rr.h) then badRow[#badRow + 1] = e[3] .. fmt(e[2]) end
    end
    for a = 1, #els do for b = a + 1, #els do
      if overlap(els[a][2], els[b][2]) then badOv[#badOv + 1] = els[a][3] .. " x " .. els[b][3] end
    end end
  end
  check(#badRow == 0, "icon, name, skill, source, who stay inside their row: " .. table.concat(badRow, "; "))
  check(#badOv == 0, "no overlap inside a row: " .. table.concat(badOv, "; "))
  -- skill column: fixed right inset (same right edge on every row), name never enters it
  local rr1 = rect(bf.rows[1])
  for i, row in ipairs(bf.rows) do
    local r, sk, nm = rect(row), rect(row.skill), rect(row.name)
    check(sk.x + sk.w == r.x + r.w and nm.x + nm.w <= sk.x and row.skill.w == L.SKILLW, "row " .. i .. ": skill column right-aligned at the row edge, name ends before it")
    check(r.w == L.CW and r.h <= L.RH, "row " .. i .. " is content-wide and fits its pitch")
  end
  -- rows do not overlap each other nor the header or pager
  local badR = {}
  for i = 1, #bf.rows do
    for j = i + 1, #bf.rows do if overlap(bf.rows[i], bf.rows[j]) then badR[#badR + 1] = i .. "x" .. j end end
    for _, o in ipairs({ bf.search, bf.showDD.button, bf.srcDD.button, bf.sortDD.button, bf.allProfs, bf.summary, bf.hint, bf.prev, bf.next, bf.progress }) do
      if overlap(bf.rows[i], o) then badR[#badR + 1] = "row " .. i .. " x " .. N[o] end
    end
  end
  check(#badR == 0, "rows overlap neither each other, the header nor the pager: " .. table.concat(badR, "; "))
  -- header: no overlaps among the header controls (incl. dropdown labels), common left margin per page, common rows
  local hdr = { bf.search, bf.clearBtn, bf.showDD.button, bf.showDD.labelFs, bf.srcDD.button, bf.srcDD.labelFs, bf.allProfs, bf.allProfsLabel,
                bf.summary, bf.sortDD.button, bf.sortDD.labelFs, bf.hint }
  for _, fr in ipairs(A.frames) do if fr.text == "Search" and fr.parent == bf then hdr[#hdr + 1] = fr end end
  local badH = {}
  for a = 1, #hdr do for b = a + 1, #hdr do
    if overlap(hdr[a], hdr[b]) then badH[#badH + 1] = (N[hdr[a] ] or "?") .. " x " .. (N[hdr[b] ] or "?") end
  end end
  check(#badH == 0, "no overlaps among the header controls: " .. table.concat(badH, "; "))
  local searchLabel
  for _, fr in ipairs(A.frames) do if fr.text == "Search" and fr.parent == bf then searchLabel = fr end end
  local lx = { rect(searchLabel).x, rect(bf.showDD.button).x, rect(bf.showDD.labelFs).x, rect(bf.allProfs).x }
  check(lx[1] == L.LC and lx[2] == L.LC and lx[3] == L.LC and lx[4] == L.LC and rect(bf.prev).x == L.LC, "left page: search label, Show dropdown+label, checkbox and Prev share the left margin " .. L.LC)
  check(rect(bf.summary).x == L.RC and rect(bf.sortDD.button).x == L.RC and rect(bf.sortDD.labelFs).x == L.RC and rect(bf.hint).x == L.RC and rect(bf.rows[Bk.PER_PAGE + 1]).x == L.RC, "right page: summary, Sort, hint and rows share the left margin " .. L.RC)
  check(rect(bf.rows[1]).x == L.LC and rect(bf.next).x + rect(bf.next).w == L.RC + L.CW, "left rows start at LC; Next ends at the right content edge")
  local function cy(o) local r = rect(o) return r.y + r.h / 2 end
  check(cy(searchLabel) == cy(bf.search) and cy(bf.search) == cy(bf.clearBtn) and cy(bf.search) == cy(bf.summary), "baseline row 1: search label, box, x and summary are centred on one line")
  check(rect(bf.showDD.button).y == rect(bf.srcDD.button).y and rect(bf.srcDD.button).y == rect(bf.sortDD.button).y, "baseline row 2: Show, Source and Sort dropdowns share one top")
  check(rect(bf.allProfs).y == rect(bf.hint).y and cy(bf.allProfs) == cy(bf.allProfsLabel), "row 3: checkbox, its label and the hint share one top")
  check(rect(bf.showDD.labelFs).y + rect(bf.showDD.labelFs).h <= rect(bf.showDD.button).y and rect(bf.showDD.labelFs).y >= rect(bf.summary).y + rect(bf.summary).h,
    "dropdown labels sit between the search row and their dropdowns")
  -- pager: inside the bottom of the pages, label centred on the spine, Prev left / Next right on the page margins, one baseline
  local pg, pn = rect(bf.pager), rect(bf.progress)
  check(pg.y >= L.PY and pg.y + pg.h == L.PY + L.PH and pg.x == L.LX and pg.w == 2 * L.PW + L.GUT, "pager strip fills the bottom of both pages")
  check(pn.x + pn.w / 2 == L.FW / 2 and cy(bf.progress) == cy(bf.prev) and cy(bf.prev) == cy(bf.next) and cy(bf.pageL) == cy(bf.prev), "page label centred on the spine; Prev, Next, label and numbers on one baseline")
  check(rect(bf.pageL).x + rect(bf.pageL).w / 2 == L.LX + L.PW / 2 and rect(bf.pageR).x + rect(bf.pageR).w / 2 == L.RX + L.PW / 2, "page numbers centred on their pages")
  check(not overlap(bf.prev, bf.progress) and not overlap(bf.next, bf.progress) and not overlap(bf.prev, bf.pageL) and not overlap(bf.next, bf.pageR), "pager widgets do not overlap")
  check(Bk.PER_PAGE == 6 and rect(bf.rows[Bk.PER_PAGE]).y + rect(bf.rows[Bk.PER_PAGE]).h <= pg.y, "last row ends above the pager strip")
  -- bookmarks: flush to the right frame edge, equal x, equal spacing, inside the frame height
  local tx, gaps, okTab = nil, {}, true
  for i, b in ipairs(Bk.tabs.buttons) do
    local p = b.pts[1]
    local r = rect(b)
    tx = tx or p[4]
    if p[2] ~= bf or p[3] ~= "TOPRIGHT" or p[4] ~= tx then okTab = false end
    if i > 1 then gaps[#gaps + 1] = r.y - (rect(Bk.tabs.buttons[i - 1]).y + rect(Bk.tabs.buttons[i - 1]).h) end
    if r.y < L.PY or r.y + r.h > L.PY + L.PH then okTab = false end
  end
  local eqGap = true
  for _, g in ipairs(gaps) do if g ~= gaps[1] then eqGap = false end end
  check(okTab and eqGap and #gaps == #Bk.PROFS, "bookmarks: same x on the frame's right edge, equal spacing (" .. tostring(gaps[1]) .. " px), inside the page height")
  -- the close button and the title stay in the top margin
  check(not overlap(bf.title, bf.close), "title does not touch the close button")
  -- the geometry is reproducible for the preview
  local e = os.getenv("DF_GEO_JSON")
  if e then
    local out = {}
    local function jr(o, nm) local r = rect(o) return string.format("%q:{\"x\":%g,\"y\":%g,\"w\":%g,\"h\":%g}", nm, r.x, r.y, r.w, r.h) end
    local items = {}
    for o, nm in pairs(N) do if o ~= bf.empty then items[#items + 1] = jr(o, nm) end end
    for i, b in ipairs(Bk.tabs.buttons) do items[#items + 1] = jr(b, "tab " .. i) end
    items[#items + 1] = jr(bf.pager, "pager") items[#items + 1] = jr(bf.progress, "progress") items[#items + 1] = jr(bf.title, "title")
    items[#items + 1] = jr(bf.pager.plate, "plate")
    for _, k in ipairs({ "icon", "name", "skill", "prof", "srcIcon", "src", "who" }) do
      for i = 1, #bf.rows do items[#items + 1] = jr(bf.rows[i][k], "row " .. i .. " " .. k) end
    end
    local lay = {}
    for k, v in pairs(L) do if type(v) == "number" then lay[#lay + 1] = string.format("%q:%g", k, v) end end
    local ga = {}
    for i = 1, L.GUTTER_BANDS do ga[#ga + 1] = string.format("%g", L.GutterAlpha(i)) end
    local fh = io.open(e, "w")
    fh:write("{\"layout\":{" .. table.concat(lay, ",") .. "},\"gutterAlpha\":[" .. table.concat(ga, ",") .. "],\"rects\":{" .. table.concat(items, ",") .. "}}")
    fh:close()
  end
end

-- 9. v0.5.3: layout, short names, best source, sorting ----------------------------------------------------------------
do
  local L = Bk.LAYOUT
  -- geometry from the SetPoint offsets: the last row ends above the pager strip
  local pagerTop = -bf.pager.pts[1][5]
  check(pagerTop == L.PAGER_TOP, "pager strip is placed at the layout's pager top (" .. pagerTop .. ")")
  local function rowBottom(row) return -row.pts[1][5] + row.h end
  local worst = 0
  for i = 1, #bf.rows do worst = math.max(worst, rowBottom(bf.rows[i])) end
  check(worst <= pagerTop, "last row bottom (" .. worst .. ") is above the pager top (" .. pagerTop .. ")")
  check(Bk.PER_PAGE == math.floor((L.PAGER_TOP - L.LIST_TOP) / L.RH) and #bf.rows == 2 * Bk.PER_PAGE, "rows per page computed from the available height")
  check(-bf.rows[1].pts[1][5] >= L.LIST_TOP and -bf.rows[1].pts[1][5] > -bf.sortDD.button.pts[1][5], "list starts below the header controls")
  check(bf.prev.pts and bf.progress.pts and bf.next.pts and bf.pageL.pts and bf.pageR.pts, "pager widgets are placed")
  -- columns: the skill number has its own right column that name and source never enter
  local r = bf.rows[1]
  check(r.skill.pts[1][1] == "TOPRIGHT" and r.skill.w >= 60, "skill number is a fixed right column")
  check(r.name.pts[1][2] + r.name.w <= L.CW - r.skill.w, "name box ends before the skill column")
  check(-r.src.pts[1][3] >= -r.name.pts[1][3] + r.name.h, "source line starts below the name box")
  check(r.who.pts[1][3] < r.src.pts[1][3], "who-knows line is below the source line")

  -- name prefixes
  check(Bk.ShortName("Enchant Chest - Minor Intellect") == "Chest - Minor Intellect", "Enchant prefix stripped")
  check(Bk.ShortName("Pattern: Red Linen Vest") == "Red Linen Vest" and Bk.ShortName("Plans: Dense Sharpening Stone") == "Dense Sharpening Stone", "Pattern / Plans stripped")
  check(Bk.ShortName("Schematic: Goblin Rocket Boots") == "Goblin Rocket Boots" and Bk.ShortName("Formula: Enchant Bracer - Mana Regeneration") == "Enchant Bracer - Mana Regeneration", "Schematic / Formula stripped")
  check(Bk.ShortName("Recipe: Elixir of X") == "Elixir of X" and Bk.ShortName("Manual: Heavy Silk Bandage") == "Heavy Silk Bandage", "Recipe / Manual stripped")
  check(Bk.ShortName("Enchanted Thorium Bar") == "Enchanted Thorium Bar" and Bk.ShortName("Minor Wizard Oil") == "Minor Wizard Oil", "other names untouched")
  local enc = Bk.Index().bySpell[7443] -- Enchant Chest - Minor Intellect
  A.env.C_Spell.GetSpellName = (function(old) return function(id) if id == 7443 then return "Enchant Chest - Minor Intellect" end return old(id) end end)(A.env.C_Spell.GetSpellName)
  Bk._resetNames() Bk.Index(true)
  enc = Bk.Index().bySpell[7443]
  check(Bk.PageName(enc):find("Chest - Minor Intellect", 1, true) and not Bk.PageName(enc):find("Enchant", 1, true), "row name has no Enchant prefix")
  check(Bk.Name(enc) == "Enchant Chest - Minor Intellect" and Bk.ColorName(enc):find("Enchant Chest", 1, true), "full name kept for tooltip and chat links")

  -- best source for the player's faction
  local function R(locs) local rec = { spell = 1, item = 0, skill = 1, recipes = {}, locs = locs, prof = 1, types = "" } return rec end
  local trainer = "Trainer: Vance Undergloom (Tirisfal Glades) [Horde], Alanna Raveneye (Teldrassil) [Alliance], Kitta Firewind (Elwynn Forest) [Alliance] +9 more"
  local t1, l1, m1 = Bk.BestSource(R({ { t = "T", text = trainer } }), "Alliance")
  check(t1 == "T" and l1 == "Trainer: Alanna Raveneye (Teldrassil)" and m1 == 1 + 9, "Alliance sees the Alliance trainer, not the Horde one: " .. l1 .. " +" .. m1)
  local t2, l2 = Bk.BestSource(R({ { t = "T", text = trainer } }), "Horde")
  check(t2 == "T" and l2 == "Trainer: Vance Undergloom (Tirisfal Glades)", "Horde sees the Horde trainer: " .. l2)
  local ven = R({ { t = "V", text = "Vendor: Kania (Silithus), Thaddeus Webb (Undercity) [Horde]" }, { t = "W", text = "World drop (random mobs)" }, { t = "D", text = "Drop: Foo (Bar)" } })
  local t3, l3, m3 = Bk.BestSource(ven, "Alliance")
  check(t3 == "V" and l3 == "Vendor: Kania (Silithus)" and m3 == 2, "vendor beats drop and world; +2 more for the other sources: " .. l3 .. " +" .. m3)
  local line = { Bk.SourceLine(ven, "Alliance") }
  check(line[1] == "V" and line[2] == "Vendor: Kania (Silithus)" and line[3] == " +2 more", "source line text and suffix")
  local t4, l4, m4 = Bk.BestSource(R({ { t = "W", text = "World drop (random mobs)" } }), "Alliance")
  check(t4 == "W" and l4 == "World drop (rare)" and m4 == 0, "world drop without data reads World drop (rare): " .. tostring(l4) .. "/" .. tostring(m4))
  local pr = R({ { t = "W", text = "World drop (random mobs)" }, { t = "R", text = "Reputation: Argent Dawn - Honored: Quartermaster (Tirisfal Glades)" },
                 { t = "D", text = "Drop: Boss (Scholomance)" }, { t = "Q", text = "Quest #5 (Silithus)" } })
  check(Bk.BestSource(pr, "Alliance") == "Q", "priority: quest beats reputation, drop, world")
  table.remove(pr.locs, 4)
  check(Bk.BestSource(pr, "Alliance") == "R" and select(2, Bk.BestSource(pr, "Alliance")) == "Reputation: Argent Dawn - Honored", "reputation shows faction and rank")
  local onlyH = R({ { t = "R", text = "Reputation: Timbermaw Hold - Honored: Meilosh (Felwood) [Horde]" }, { t = "D", text = "Drop: Boss (Scholomance)" } })
  local t5, l5, m5 = Bk.BestSource(onlyH, "Alliance")
  check(t5 == "D" and l5 == "Drop: Boss (Scholomance)" and m5 == 0, "opposite-faction-only sources are skipped")
  local onlyH2 = R({ { t = "T", text = "Trainer: Vance Undergloom (Tirisfal Glades) [Horde]" } })
  local _, l6 = Bk.BestSource(onlyH2, "Alliance")
  check(l6:find("Vance", 1, true) ~= nil, "when nothing fits the faction the first source is still shown")
  local long = R({ { t = "T", text = "Trainer: Someone With A Very Long Name Indeed (Dustwallow Marsh), Other (Z) +10 more" } })
  local _, ll, ls = Bk.SourceLine(long, "Alliance")
  check(#ll + #ls <= Bk.MAX_SRC_CHARS and not (ll .. ls):find("...", 1, true), "long source line is shortened to one line without '...' (" .. ll .. ls .. ")")
  -- the real data: no row ever shows the other faction's NPCs, and every line is short
  local tooLong = 0
  for _, rec in ipairs(Bk.Index().all) do
    local _, lb, sf = Bk.SourceLine(rec, "Alliance")
    if #lb + #sf > Bk.MAX_SRC_CHARS then tooLong = tooLong + 1 end
  end
  check(tooLong == 0, "every source line in the data fits one line (" .. tooLong .. " too long)")
  -- rows use it
  Bk.forceFaction = "Alliance"
  Bk.SetProfession("Alchemy") Bk.SetMode("all") Bk.Refresh()
  local rw = bf.rows[1]
  local plain = rw.src.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local _, lb, sf = Bk.SourceLine(rw.rec, "Alliance")
  check(plain == lb .. sf and not rw.who.text:find("partner list", 1, true), "row source text is the one best-source line: " .. plain)
  check(rw.skill.text:find("^Skill [%d?]+$") ~= nil, "row skill column holds only 'Skill N'")
  Bk.forceFaction = nil

  -- drop chances (RecipeDrops.lua)
  check(A.ns.RecipeDrops ~= nil and next(A.ns.RecipeDrops) ~= nil, "RecipeDrops module loaded")
  local nd = 0 for _ in pairs(A.ns.RecipeDrops) do nd = nd + 1 end
  check(nd > 300, "drop data covers many recipe items (" .. nd .. ")")
  A.ns.RecipeDrops[990001] = "7001|Frostmaul Giant|4.2|Winterspring;7002|Ice Thistle Yeti|1.5|Winterspring;7003|Old Boss|0.5|;W|0.02"
  A.ns.RecipeDrops[990002] = "W|0.067"
  local function DR(items, locs) local r = R(locs) r.recipes = items return r end
  local dt, dl, dm = Bk.BestSource(DR({ 990001 }, { { t = "D", text = "Drop: Somebody (Elsewhere)" } }), "Alliance")
  check(dt == "D" and dl == "Drop 4.2%: Frostmaul Giant (Winterspring)" and dm == 2, "drop source line shows best chance, mob and zone: " .. dl .. " +" .. dm)
  local wt, wl = Bk.BestSource(DR({ 990001 }, { { t = "W", text = "World drop (random mobs)" } }), "Alliance")
  check(wt == "D" and wl:find("^Drop 4.2%%: Frostmaul"), "a world-drop recipe with a known mob shows the mob")
  local w2t, w2l = Bk.BestSource(DR({ 990002 }, { { t = "W", text = "World drop (random mobs)" } }), "Alliance")
  check(w2t == "W" and w2l == "World drop (rare) 0.067%", "world drop with a known chance: " .. w2l)
  local _, nl2 = Bk.BestSource(DR({ 990003 }, { { t = "D", text = "Drop: Boss (Scholomance)" } }), "Alliance")
  check(nl2 == "Drop: Boss (Scholomance)", "no drop data keeps the old drop text")
  local _, vl = Bk.BestSource(DR({ 990001 }, { { t = "V", text = "Vendor: Kania (Silithus)" }, { t = "D", text = "Drop: X (Y)" } }), "Alliance")
  check(vl == "Vendor: Kania (Silithus)", "vendor still beats drops")
  local _, sl, ss = Bk.SourceLine(DR({ 990001 }, { { t = "D", text = "Drop: X (Y)" } }), "Alliance")
  check(#sl + #ss <= Bk.MAX_SRC_CHARS and sl:find("^Drop 4.2%%: Frostmaul Giant"), "drop line fits one line: " .. sl .. ss)
  check(Bk.FmtChance(0.067) == "0.067" and Bk.FmtChance(12.4) == "12" and Bk.FmtChance(2) == "2" and Bk.FmtChance(5.92) == "5.9", "chance formatting")
  -- tooltip lines and learned kills
  local drec = DR({ 990001 }, { { t = "D", text = "Drop: X (Y)" } })
  local dls = Bk.DropLines(drec)
  check(dls and #dls == 5 and dls[2] == "  4.2%  Frostmaul Giant (Winterspring)" and dls[4] == "  0.5%  Old Boss" and dls[5]:find("World drop %(rare%): 0.02%%"), "tooltip lists all mobs with chances and the world chance")
  check(not table.concat(dls, "\n"):find("Your kills", 1, true), "no learned kills: no 'Your kills' line")
  A.ns.DB().drops = A.ns.DB().drops or {}
  A.ns.DB().drops[7001] = { kills = 120, items = { [990001] = 1 } }
  A.ns.DB().drops[7002] = { kills = 0, items = {} }
  local dls2 = Bk.DropLines(drec)
  check(dls2[3] == "    Your kills: 120, dropped 1x" and #dls2 == 6, "learned kills appear under the mob: " .. tostring(dls2[3]))
  check(Bk.DropLines(DR({ 990003 }, {})) == nil and Bk.DropLines(DR({}, {})) == nil, "no drop data: no extra tooltip lines")
  A.ns.DB().drops[7001] = nil A.ns.DB().drops[7002] = nil
  local tipRec = DR({ 990001 }, { { t = "D", text = "Drop: X (Y)" } })
  tipRec.prof = 1 tipRec.spell = 0 tipRec.item = 0
  bf.rows[1].rec = tipRec
  A.env.GameTooltip.lines = {}
  bf.rows[1].scripts.OnEnter(bf.rows[1])
  local seen = false
  for _, ln in ipairs(A.env.GameTooltip.lines) do if ln == "  4.2%  Frostmaul Giant (Winterspring)" then seen = true end end
  check(seen, "the row tooltip includes the drop chance lines")
  Bk.Refresh()

  -- who-knows line only when someone knows it
  local alch = Bk.Index().list[1]
  check(Bk.WhoLine(alch[1]) == nil or Bk.WhoLine(alch[1]):find("know", 1, true), "who line only when someone knows the recipe")

  -- sorting
  Bk.SetProfession("Alchemy") Bk.SetMode("all")
  check(Bk.state.sort == "skill", "default sort is Skill low-high")
  local asc = true
  for i = 2, #Bk.state.list do if Bk.state.list[i - 1].skill > Bk.state.list[i].skill then asc = false end end
  check(asc, "Skill low-high")
  Bk.SetSort("skillDesc")
  local desc = true
  for i = 2, #Bk.state.list do if Bk.state.list[i - 1].skill < Bk.state.list[i].skill then desc = false end end
  check(desc and Bk.state.list[1].skill >= Bk.state.list[#Bk.state.list].skill and Bk.state.offset == 0, "Skill high-low")
  Bk.SetSort("name")
  local alpha = true
  for i = 2, #Bk.state.list do
    if Bk.ShortName(Bk.Name(Bk.state.list[i - 1])):lower() > Bk.ShortName(Bk.Name(Bk.state.list[i])):lower() then alpha = false end
  end
  check(alpha, "Name A-Z (by the shown name)")
  check(A.ns.DB().bookSort == "name", "sort choice is remembered in the saved variables")
  Bk.SetSort("bogus")
  check(Bk.state.sort == "name", "unknown sort is ignored")
  local sdd = bf.sortDD
  check(sdd and sdd.labelFs.text == "Sort" and sdd.button.text == "Name A-Z", "Sort dropdown with label and current choice")
  sdd.button.scripts.OnClick(sdd.button)
  check(sdd.popup:IsShown() and #sdd.popup.items == 3 and sdd.popup.items[1].t1.text:find("Skill low-high", 1, true), "Sort list: 3 options")
  sdd.popup.items[2].scripts.OnClick(sdd.popup.items[2])
  check(Bk.state.sort == "skillDesc" and A.ns.DB().bookSort == "skillDesc" and bf.rows[1].rec == Bk.state.list[1], "choosing Skill high-low applies and saves")
  Bk.SetSort("skill")
  Bk.SetMode("missing")
end
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ PRE = nil, SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/UI.lua", DIR .. "/RecipeData.lua", DIR .. "/RecipeDrops.lua", DIR .. "/Book.lua", DIR .. "/Options.lua" } }, { __index = _G })); chunk()
