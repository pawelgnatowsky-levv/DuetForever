-- Duet Forever: recipe book. Every vanilla recipe of the crafting professions (RecipeData.lua), where to get it,
-- and who knows it (you, your partner, your alts). New Forever recipes are learned from trainer / vendor / trade skill windows.
-- DB.recipesKnown["Name-Realm"][profession] = { [spellID] = true }   (this account's characters)
-- DB.recipesPartner[lowercase partner name][profession] = { [spellID] = true }   (sent by the partner: RQ request, RK reply)
-- DB.recipesLearned[spellID or "i<recipeItemID>" / "c<createdItemID>"] = { prof, spell, item, recipeItem, skill, src, loc, at }
local _, ns = ...
if not ns or not ns.handlers then return end

local M = {}
ns.Book = M
local Print, IsSecret = ns.Print, ns.IsSecret
local UI = ns.UI

-- profession key (also the key in RecipeData and DB.recipesKnown), short label, tab label, base spell (localized name), recipe item subclass
M.PROFS = {
  { key = "Alchemy", icon = "Interface\\Icons\\Trade_Alchemy", abbr = "ALC", tab = "Alchemy", spell = 2259, sub = 6, ranks = { 2259, 3101, 3464, 11611 } },
  { key = "Blacksmithing", icon = "Interface\\Icons\\Trade_BlackSmithing", abbr = "BS", tab = "Smith", spell = 2018, sub = 4, ranks = { 2018, 3100, 3538, 9785 } },
  { key = "Enchanting", icon = "Interface\\Icons\\Trade_Engraving", abbr = "ENC", tab = "Enchant", spell = 7411, sub = 8, ranks = { 7411, 7412, 7413, 13920 } },
  { key = "Engineering", icon = "Interface\\Icons\\Trade_Engineering", abbr = "ENG", tab = "Engin.", spell = 4036, sub = 3, ranks = { 4036, 4037, 4038, 12656 } },
  { key = "Leatherworking", icon = "Interface\\Icons\\Trade_LeatherWorking", abbr = "LW", tab = "Leather", spell = 2108, sub = 1, ranks = { 2108, 3104, 3811, 10662 } },
  { key = "Tailoring", icon = "Interface\\Icons\\Trade_Tailoring", abbr = "TAI", tab = "Tailor", spell = 3908, sub = 2, ranks = { 3908, 3909, 3910, 12180 } },
  { key = "Cooking", icon = "Interface\\Icons\\INV_Misc_Food_15", abbr = "COK", tab = "Cooking", spell = 2550, sub = 5, ranks = { 2550, 3102, 3413, 18260 } },
  { key = "First Aid", icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", abbr = "FA", tab = "1st Aid", spell = 3273, sub = 7, ranks = { 3273, 3274, 7924, 10846 } },
  { key = "Mining", icon = "Interface\\Icons\\Trade_Mining", abbr = "MIN", tab = "Mining", spell = 2575, ranks = { 2575, 2576, 3564, 10248 } },
}
local PROF_BY_KEY = {}
for i, p in ipairs(M.PROFS) do PROF_BY_KEY[p.key] = i end
M.PROF_BY_KEY = PROF_BY_KEY

-- source types: letter = RecipeData letter
M.TYPES = {
  T = { ink = "|cff1f5f99", name = "Trainer", icon = "Interface\\GossipFrame\\TrainerGossipIcon", color = "|cff66ccff" },
  V = { ink = "|cff7a5200", name = "Vendor", icon = "Interface\\GossipFrame\\VendorGossipIcon", color = "|cffffd100" },
  R = { ink = "|cffb35a00", name = "Reputation", icon = "Interface\\Icons\\INV_Misc_Note_01", color = "|cffff9933" },
  Q = { ink = "|cff6b6200", name = "Quest", icon = "Interface\\GossipFrame\\AvailableQuestIcon", color = "|cffffff66" },
  D = { ink = "|cff9b1c1c", name = "Drop", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", color = "|cffff6666" },
  W = { ink = "|cff2d6a2d", name = "World", icon = "Interface\\Icons\\INV_Misc_Map_01", color = "|cff99ff99" },
  U = { ink = "|cff555555", name = "Unknown", icon = "Interface\\Icons\\INV_Misc_QuestionMark", color = "|cffaaaaaa" },
}
M.TYPE_ORDER = { "T", "V", "R", "Q", "D", "W", "U" }
M.MAX_KNOWN, M.MAX_CHARS, M.MAX_LEARNED, M.MAX_PARTNERS = 400, 50, 600, 5
local MAX_ID = 2000000
local QUALITY_HEX = { [0] = "|cff9d9d9d", "|cffffffff", "|cff1eff00", "|cff0070dd", "|cffa335ee", "|cffff8000", "|cffe6cc80" }

local function DB() return ns.DB() end
local myKeyCache -- M.Who runs for every recipe on each refresh: build the key once (realm and name do not change)
local function MyKey()
  if myKeyCache then return myKeyCache end
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  local name = ns.myName or UnitName("player")
  local key = (name or "?") .. "-" .. (realm or ""):gsub("%s", "")
  if name and realm ~= "" and not IsSecret(name) then myKeyCache = key end
  return key
end
M.MyKey = MyKey
local function Short(key) return (tostring(key):gsub("%-.*$", "")) end
local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function ValidId(v)
  v = tonumber(v)
  if not v or v ~= v or v < 1 or v > MAX_ID or v ~= math.floor(v) then return nil end
  return v
end

---------------------------------------------------------------------------
-- Database index (RecipeData rows + recipes learned in game)
---------------------------------------------------------------------------
local idx -- { list = { [profIdx] = {rec} }, all = {rec}, bySpell, byRecipeItem, byItem }
local nameCache = {}

local function ParseRow(s, profIdx)
  local sp, it, sk, ty, rc, loc = s:match("^(%d+)|(%d+)|(%d+)|(%a*)|([%d,]*)|(.*)$")
  if not sp then return nil end
  local rec = { spell = tonumber(sp), item = tonumber(it), skill = tonumber(sk), types = ty, prof = profIdx, recipes = {}, locs = {} }
  for id in rc:gmatch("%d+") do rec.recipes[#rec.recipes + 1] = tonumber(id) end
  for e in loc:gmatch("[^;]+") do
    local t, txt = e:match("^(%a):(.*)$")
    if t and M.TYPES[t] then rec.locs[#rec.locs + 1] = { t = t, text = txt } end
  end
  return rec
end
M.ParseRow = ParseRow

local function SortList(l)
  table.sort(l, function(a, b)
    if a.skill ~= b.skill then return a.skill < b.skill end
    if a.spell ~= b.spell then return a.spell < b.spell end
    return tostring(a.key) < tostring(b.key)
  end)
end

local function LearnedRec(key, e)
  local p = PROF_BY_KEY[e.prof]
  if not p then return nil end
  local src = M.TYPES[e.src] and e.src or "U"
  return { spell = tonumber(e.spell) or 0, item = tonumber(e.item) or 0, skill = tonumber(e.skill) or 0, types = src, prof = p,
           recipes = (tonumber(e.recipeItem) or 0) > 0 and { tonumber(e.recipeItem) } or {}, learned = true, key = key,
           locs = { { t = src, text = tostring(e.loc or "Seen in game") } } }
end

function M.Index(force)
  if idx and not force then return idx end
  idx = { list = {}, all = {}, bySpell = {}, byRecipeItem = {}, byItem = {} }
  nameCache = {}
  local data = ns.RecipeData or {}
  for pi, p in ipairs(M.PROFS) do
    local l = {}
    for _, row in ipairs(data[p.key] or {}) do
      local rec = ParseRow(row, pi)
      if rec then
        rec.key = rec.spell
        l[#l + 1] = rec
        idx.bySpell[rec.spell] = rec
        if rec.item > 0 then idx.byItem[rec.item] = rec end
        for _, r in ipairs(rec.recipes) do idx.byRecipeItem[r] = rec end
      end
    end
    idx.list[pi] = l
  end
  local db = DB()
  for key, e in pairs(db and db.recipesLearned or {}) do
    if type(e) == "table" then
      local rec = LearnedRec(key, e)
      if rec and not (rec.spell > 0 and idx.bySpell[rec.spell]) then
        local l = idx.list[rec.prof]
        l[#l + 1] = rec
        if rec.spell > 0 then idx.bySpell[rec.spell] = rec end
        if rec.item > 0 then idx.byItem[rec.item] = idx.byItem[rec.item] or rec end
        for _, r in ipairs(rec.recipes) do idx.byRecipeItem[r] = idx.byRecipeItem[r] or rec end
      end
    end
  end
  for pi = 1, #M.PROFS do
    SortList(idx.list[pi])
    for _, rec in ipairs(idx.list[pi]) do idx.all[#idx.all + 1] = rec end
  end
  return idx
end

---------------------------------------------------------------------------
-- Names (resolved in the game's language, cached), quality, links
---------------------------------------------------------------------------
local requested = {} -- ids whose data was already requested this session (no request loops)
local function SpellNameOf(id)
  local n
  if C_Spell and C_Spell.GetSpellName then
    local ok, r = pcall(C_Spell.GetSpellName, id)
    if ok then n = r end
  end
  if not n and C_Spell and C_Spell.GetSpellInfo then
    local ok, r = pcall(C_Spell.GetSpellInfo, id)
    if ok then n = type(r) == "table" and r.name or r end
  end
  if not n and GetSpellInfo then
    local ok, r = pcall(GetSpellInfo, id)
    if ok then n = type(r) == "table" and r.name or r end
  end
  if type(n) == "string" and n ~= "" and not IsSecret(n) then return n end
  if C_Spell and C_Spell.RequestLoadSpellData and not requested["s" .. id] then
    requested["s" .. id] = true
    pcall(C_Spell.RequestLoadSpellData, id)
  end
end
local function ItemNameOf(id)
  local n
  if C_Item and C_Item.GetItemNameByID then
    local ok, r = pcall(C_Item.GetItemNameByID, id)
    if ok then n = r end
  end
  if not n and GetItemInfo then
    local ok, r = pcall(GetItemInfo, id)
    if ok then n = r end
  end
  if type(n) == "string" and n ~= "" and not IsSecret(n) then return n end
  if C_Item and C_Item.RequestLoadItemDataByID and not requested["i" .. id] then
    requested["i" .. id] = true
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
end
local function ItemQualityOf(id)
  local q
  if C_Item and C_Item.GetItemQualityByID then
    local ok, r = pcall(C_Item.GetItemQualityByID, id)
    if ok then q = r end
  end
  if q == nil and GetItemInfo then
    local ok, _, _, r = pcall(GetItemInfo, id)
    if ok then q = r end
  end
  if type(q) == "number" and not IsSecret(q) then return q end
end

function M.Name(rec)
  local n = nameCache[rec]
  if n then return n end
  if rec.spell > 0 then n = SpellNameOf(rec.spell) end
  if not n and rec.item > 0 then n = ItemNameOf(rec.item) end
  if not n and rec.recipes[1] then n = ItemNameOf(rec.recipes[1]) end
  if n then nameCache[rec] = n return n end
  return "Recipe " .. tostring(rec.spell > 0 and rec.spell or rec.item > 0 and rec.item or rec.recipes[1] or "?")
end

-- quality of what the recipe makes (white for enchants), else of the recipe item
function M.Quality(rec)
  local q = (rec.item > 0 and ItemQualityOf(rec.item)) or (rec.recipes[1] and ItemQualityOf(rec.recipes[1]))
  return q or 1
end
function M.ColorName(rec)
  local q = M.Quality(rec)
  local hex = QUALITY_HEX[q] or QUALITY_HEX[1]
  if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex then hex = ITEM_QUALITY_COLORS[q].hex end
  return hex .. M.Name(rec) .. "|r"
end

-- a chat hyperlink for the recipe (created item, else recipe item, else the spell), or nil
function M.Link(rec)
  local function ItemLink(id)
    if C_Item and C_Item.GetItemInfo then
      local ok, _, l = pcall(C_Item.GetItemInfo, id)
      if ok and type(l) == "string" then return l end
    end
    if GetItemInfo then
      local ok, _, l = pcall(GetItemInfo, id)
      if ok and type(l) == "string" then return l end
    end
    local n = ItemNameOf(id)
    if n then return "|cffffffff|Hitem:" .. id .. "::::::::::::::|h[" .. n .. "]|h|r" end
  end
  local l = (rec.item > 0 and ItemLink(rec.item)) or (rec.recipes[1] and ItemLink(rec.recipes[1]))
  if l then return l end
  if rec.spell > 0 then
    if C_Spell and C_Spell.GetSpellLink then
      local ok, sl = pcall(C_Spell.GetSpellLink, rec.spell)
      if ok and type(sl) == "string" then return sl end
    end
    return "|cff71d5ff|Hspell:" .. rec.spell .. "|h[" .. M.Name(rec) .. "]|h|r"
  end
end

---------------------------------------------------------------------------
-- Who knows what
---------------------------------------------------------------------------
local function Store(name)
  local db = DB()
  if not db then return nil end
  db[name] = db[name] or {}
  return db[name]
end
function M.KnownSet(charKey, profKey, create)
  local st = Store("recipesKnown")
  if not st then return nil end
  local c = st[charKey]
  if not c then
    if not create then return nil end
    if Count(st) >= M.MAX_CHARS then -- drop a random other character
      for k in pairs(st) do if k ~= charKey then st[k] = nil break end end
    end
    c = {}
    st[charKey] = c
  end
  if not c[profKey] and create then c[profKey] = {} end
  return c[profKey]
end
local function PartnerKey()
  local db = DB()
  local n = ns.P and ns.P.name or db and db.partner
  if type(n) ~= "string" or n == "" then return nil end
  return Short(n):lower()
end
function M.PartnerSet(profKey, key)
  local st = Store("recipesPartner")
  key = key or PartnerKey()
  local e = st and key and st[key]
  return e and e.sets and e.sets[profKey]
end
function M.PartnerHasData()
  local st = Store("recipesPartner")
  local key = PartnerKey()
  return st ~= nil and key ~= nil and st[key] ~= nil
end

-- the character itself: IsPlayerSpell(craft spell), cached per session; starter recipes count when the character has the profession
local spellKnown = {}
local ownCache -- API part of OwnProfs
local ownMerged
function M.InvalidateKnown() spellKnown = {} ownCache = nil ownMerged = nil end
local function PlayerKnows(id)
  local v = spellKnown[id]
  if v ~= nil then return v end
  v = false
  local f = IsPlayerSpell or IsSpellKnown
  if f then
    local ok, r = pcall(f, id)
    if ok and r == true and not IsSecret(r) then v = true end
  end
  spellKnown[id] = v
  return v
end
M.PlayerKnows = PlayerKnows
local function IsStarter(rec)
  if rec.starter == nil then
    rec.starter = false
    for _, l in ipairs(rec.locs) do
      if l.text:lower():find("learned automatically", 1, true) then rec.starter = true end
    end
  end
  return rec.starter
end
M.IsStarter = IsStarter

-- returns knownByMe, knownByPartner, { alt names }
function M.Who(rec)
  local pk = M.PROFS[rec.prof].key
  local me, partner, alts = false, false, {}
  if rec.spell > 0 then
    local s = M.KnownSet(MyKey(), pk)
    me = s ~= nil and s[rec.spell] == true
    if not me then me = PlayerKnows(rec.spell) end
    if not me and IsStarter(rec) and M.OwnProfsRef()[rec.prof] then me = true end
    local ps = M.PartnerSet(pk)
    partner = ps ~= nil and ps[rec.spell] == true
    local st = Store("recipesKnown")
    local mine = MyKey()
    local names = {}
    for ck, c in pairs(st or {}) do
      if ck ~= mine and type(c) == "table" and c[pk] and c[pk][rec.spell] then names[#names + 1] = Short(ck) end
    end
    table.sort(names)
    alts = names
  end
  return me, partner, alts
end

local function WhoText(rec)
  local me, partner, alts = M.Who(rec)
  local parts = {}
  if me then parts[#parts + 1] = "|cff40ff40You|r" end
  if partner then parts[#parts + 1] = "|cff66ccff" .. Short(ns.PartnerName and ns.PartnerName() or "Partner") .. "|r" end
  for i, a in ipairs(alts) do
    if i > 2 then parts[#parts + 1] = "+" .. (#alts - 2) break end
    parts[#parts + 1] = "|cffffd100" .. a .. "|r"
  end
  if #parts == 0 then return "|cff777777-|r" end
  return table.concat(parts, ", ")
end
M.WhoText = WhoText

---------------------------------------------------------------------------
-- Filtering
---------------------------------------------------------------------------
M.MODES = { "missing", "mine", "partner", "alts", "all" }
M.MODE_LABEL = { all = "Everything", missing = "Missing", mine = "Known by me", partner = "Known by partner", alts = "Known by my alts" }

local function Haystack(rec)
  local p = M.PROFS[rec.prof]
  local t = { M.Name(rec):lower(), p.key:lower() }
  for _, l in ipairs(rec.locs) do t[#t + 1] = (M.TYPES[l.t].name .. " " .. l.text):lower() end
  return table.concat(t, " ")
end

-- profIdx: 0 = all professions; mode: one of M.MODES; src: source type letter or nil; search: free text (all words must match)
-- ownOnly: on the All tab keep only the character's own professions (when it has any)
function M.Filter(profIdx, search, mode, src, ownOnly)
  local ix = M.Index()
  local base = (profIdx and profIdx > 0) and ix.list[profIdx] or ix.all
  local own = ownOnly and not (profIdx and profIdx > 0) and M.OwnProfsRef() or nil
  if own and not next(own) then own = nil end
  local words = {}
  for w in (search or ""):lower():gmatch("%S+") do words[#words + 1] = w end
  local out = {}
  for _, rec in ipairs(base) do
    local ok = true
    if own and not own[rec.prof] then ok = false end
    if ok and src and not rec.types:find(src, 1, true) then ok = false end
    if ok and mode and mode ~= "all" then
      local me, partner, alts = M.Who(rec)
      if mode == "missing" then ok = not me
      elseif mode == "mine" then ok = me
      elseif mode == "partner" then ok = partner
      elseif mode == "alts" then ok = #alts > 0 end
    end
    if ok and #words > 0 then
      local h = Haystack(rec)
      for _, w in ipairs(words) do if not h:find(w, 1, true) then ok = false break end end
    end
    if ok then out[#out + 1] = rec end
  end
  return out
end

---------------------------------------------------------------------------
-- Profession detection (locale-proof: spell names of the base professions)
---------------------------------------------------------------------------
local localProf
function M.ProfIndexByName(name)
  if type(name) ~= "string" or IsSecret(name) then return nil end
  if not localProf then
    localProf = {}
    for i, p in ipairs(M.PROFS) do
      localProf[p.key:lower()] = i
      local n = SpellNameOf(p.spell)
      if n then localProf[n:lower()] = i end
    end
    localProf["smelting"] = PROF_BY_KEY["Mining"]
    local sm = SpellNameOf(2656)
    if sm then localProf[sm:lower()] = PROF_BY_KEY["Mining"] end
  end
  return localProf[name:lower()]
end
function M._resetNames() localProf = nil end

local function IdFromLink(link)
  if type(link) ~= "string" or IsSecret(link) then return nil, nil end
  local kind, id = link:match("|H(%a+):(%d+)")
  return kind, ValidId(id)
end

---------------------------------------------------------------------------
-- Recording what you know (trade skill / craft windows)
---------------------------------------------------------------------------
local function LearnedStore() return Store("recipesLearned") end

-- adds a recipe that is not in RecipeData to DB.recipesLearned (returns true when added)
-- defer = true: do not rebuild the index (the caller rebuilds once after a batch)
function M.AddLearned(key, e, defer)
  local st = LearnedStore()
  if not st or type(e) ~= "table" or not PROF_BY_KEY[e.prof] then return false end
  local ix = M.Index()
  if e.spell and e.spell > 0 and ix.bySpell[e.spell] then return false end
  if e.item and e.item > 0 and ix.byItem[e.item] then return false end
  if e.recipeItem and e.recipeItem > 0 and ix.byRecipeItem[e.recipeItem] then return false end
  if st[key] then
    if (st[key].src == "U" or not st[key].loc) and e.src ~= "U" then st[key] = e if not defer then M.Index(true) end return true end
    return false
  end
  if Count(st) >= M.MAX_LEARNED then return false end
  e.at = time()
  st[key] = e
  if not defer then M.Index(true) end
  return true
end

local function Where()
  local npc = (UnitName and UnitName("npc")) or (UnitName and UnitName("target")) or nil
  if IsSecret(npc) then npc = nil end
  local zone = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or nil
  if IsSecret(zone) then zone = nil end
  return npc, zone
end
local function LocText(kind, npc, zone)
  local t = kind
  if npc and npc ~= "" then t = t .. ": " .. npc end
  if zone and zone ~= "" then t = t .. " (" .. zone .. ")" end
  return (t:gsub("[;|^]", ""))
end

-- spells [id] = true seen in a window of profession profIdx (nil = decide by vote)
local function RecordWindow(spells, lineName)
  local ix = M.Index()
  local votes = {}
  for id in pairs(spells) do
    local r = ix.bySpell[id]
    if r and not r.learned then votes[r.prof] = (votes[r.prof] or 0) + 1 end
  end
  local best, bv = nil, 0
  for pi, v in pairs(votes) do if v > bv then best, bv = pi, v end end
  best = best or M.ProfIndexByName(lineName)
  if not best then return nil end
  local pk = M.PROFS[best].key
  local set = M.KnownSet(MyKey(), pk, true)
  if not set then return nil end
  M.InvalidateKnown()
  local n = Count(set)
  local newLearned = 0
  for id in pairs(spells) do
    if not set[id] and n < M.MAX_KNOWN then set[id] = true n = n + 1 end
    if not ix.bySpell[id] then
      if M.AddLearned(id, { prof = pk, spell = id, item = 0, recipeItem = 0, skill = 0, src = "U", loc = "Seen in a trade skill window (source unknown)" }, true) then
        newLearned = newLearned + 1
      end
    end
  end
  if newLearned > 0 then M.Index(true) Print("Recipe book: " .. newLearned .. " new " .. pk .. " recipe(s) added.") end
  if M.frame and M.frame:IsShown() then M.Refresh() end
  return best
end

function M.ScanTradeSkill()
  if ns.InCombat() or not DB() then return end
  local spells, lineName = {}, nil
  if GetTradeSkillLine then
    local ok, name = pcall(GetTradeSkillLine)
    if ok then lineName = name end
  end
  if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillRecipeLink then
    local okN, n = pcall(GetNumTradeSkills)
    if okN and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 600) do
        local okI, _, kind = pcall(GetTradeSkillInfo, i)
        if okI and kind ~= "header" and kind ~= "subheader" then
          local okL, link = pcall(GetTradeSkillRecipeLink, i)
          local k, id = IdFromLink(okL and link)
          if id and (k == "enchant" or k == "spell") then spells[id] = true end
        end
      end
    end
  elseif C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if ok and type(ids) == "table" then
      for i = 1, math.min(#ids, 600) do
        local okI, info = pcall(C_TradeSkillUI.GetRecipeInfo, ids[i])
        if okI and type(info) == "table" and info.learned and ValidId(ids[i]) then spells[ids[i]] = true end
      end
    end
    if C_TradeSkillUI.GetBaseProfessionInfo then
      local okP, pi = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
      if okP and type(pi) == "table" then lineName = pi.professionName or lineName end
    end
  end
  if next(spells) then return RecordWindow(spells, lineName) end
end

-- Enchanting (and old clients) use the Craft window
function M.ScanCraft()
  if ns.InCombat() or not DB() then return end
  if not (GetNumCrafts and GetCraftInfo and GetCraftRecipeLink) then return end
  local okN, n = pcall(GetNumCrafts)
  if not okN or type(n) ~= "number" or IsSecret(n) then return end
  local spells, lineName = {}, nil
  if GetCraftDisplaySkillLine then
    local ok, name = pcall(GetCraftDisplaySkillLine)
    if ok then lineName = name end
  end
  for i = 1, math.min(n, 600) do
    local okI, _, _, kind = pcall(GetCraftInfo, i)
    if okI and kind ~= "header" then
      local okL, link = pcall(GetCraftRecipeLink, i)
      local k, id = IdFromLink(okL and link)
      if id and (k == "enchant" or k == "spell") then spells[id] = true end
    end
  end
  if next(spells) then return RecordWindow(spells, lineName or "Enchanting") end
end

---------------------------------------------------------------------------
-- Learning sources from trainer and vendor windows (recipes missing from RecipeData)
---------------------------------------------------------------------------
-- entries = { { prof = key, link = "...", skill = n } }
function M.LearnFromTrainer(entries)
  local npc, zone = Where()
  local added = 0
  for _, e in ipairs(entries) do
    local k, id = IdFromLink(e.link)
    if id and PROF_BY_KEY[e.prof] then
      local ok
      if k == "item" then
        ok = M.AddLearned("c" .. id, { prof = e.prof, spell = 0, item = id, recipeItem = 0, skill = e.skill or 0, src = "T", loc = LocText("Trainer", npc, zone) }, true)
      else
        ok = M.AddLearned(id, { prof = e.prof, spell = id, item = 0, recipeItem = 0, skill = e.skill or 0, src = "T", loc = LocText("Trainer", npc, zone) }, true)
      end
      if ok then added = added + 1 end
    end
  end
  if added > 0 then M.Index(true) Print("Recipe book: " .. added .. " new trainer recipe(s) added.") end
  return added
end

function M.ScanTrainer()
  if ns.InCombat() or not DB() then return end
  local entries = {}
  if GetNumTrainerServices and GetTrainerServiceInfo then
    local okN, n = pcall(GetNumTrainerServices)
    if okN and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 300) do
        local okI, _, _, cat = pcall(GetTrainerServiceInfo, i)
        if okI and cat ~= "header" and GetTrainerServiceSkillReq and GetTrainerServiceItemLink then
          local okR, skillName, skillLevel = pcall(GetTrainerServiceSkillReq, i)
          local pi = okR and M.ProfIndexByName(skillName)
          if pi then
            local okL, link = pcall(GetTrainerServiceItemLink, i)
            if okL and link then entries[#entries + 1] = { prof = M.PROFS[pi].key, link = link, skill = ValidId(skillLevel) or 0 } end
          end
        end
      end
    end
  end
  if #entries > 0 then return M.LearnFromTrainer(entries) end
end

-- recipe items on sale: items = { { id = itemID, sub = recipe subclass } }
function M.LearnFromMerchant(items)
  local npc, zone = Where()
  local ix = M.Index()
  local added = 0
  for _, it in ipairs(items) do
    local id = ValidId(it.id)
    local pi
    for i, p in ipairs(M.PROFS) do if p.sub and p.sub == it.sub then pi = i end end
    if id and pi and not ix.byRecipeItem[id] then
      if M.AddLearned("i" .. id, { prof = M.PROFS[pi].key, spell = 0, item = 0, recipeItem = id, skill = 0, src = "V", loc = LocText("Vendor", npc, zone) }, true) then
        added = added + 1
      end
    end
  end
  if added > 0 then M.Index(true) Print("Recipe book: " .. added .. " new vendor recipe(s) added.") end
  return added
end

function M.ScanMerchant()
  if ns.InCombat() or not DB() then return end
  if not (GetMerchantNumItems and GetMerchantItemLink and GetItemInfoInstant) then return end
  local okN, n = pcall(GetMerchantNumItems)
  if not okN or type(n) ~= "number" or IsSecret(n) then return end
  local items = {}
  local recipeClass = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
  for i = 1, math.min(n, 150) do
    local okL, link = pcall(GetMerchantItemLink, i)
    local _, id = IdFromLink(okL and link)
    if id then
      local okI, _, _, _, _, _, class, sub = pcall(GetItemInfoInstant, id)
      if okI and class == recipeClass and type(sub) == "number" then items[#items + 1] = { id = id, sub = sub } end
    end
  end
  if #items > 0 then return M.LearnFromMerchant(items) end
end

---------------------------------------------------------------------------
-- Sharing the known list with the partner: RQ (request) -> RK (reply, chunked)
-- RK^<profession no>^<chunk>^<chunks>^<id,id,...>
---------------------------------------------------------------------------
local IDS_PER_CHUNK = 28
local lastRequest, lastSend = -100, -100
local incoming = {} -- [profIdx] = { chunk = n, set = {} }

function M.RequestPartner()
  if not IsInGroup() or GetTime() - lastRequest < 30 then return end
  lastRequest = GetTime()
  ns.Send("RQ")
end

-- builds the RK messages for my known recipes (testable)
function M.BuildRK()
  local msgs = {}
  for pi, p in ipairs(M.PROFS) do
    local set = M.KnownSet(MyKey(), p.key)
    if set then
      local ids = {}
      for id in pairs(set) do ids[#ids + 1] = id end
      table.sort(ids)
      local total = math.ceil(#ids / IDS_PER_CHUNK)
      for c = 1, total do
        local part = {}
        for i = (c - 1) * IDS_PER_CHUNK + 1, math.min(c * IDS_PER_CHUNK, #ids) do part[#part + 1] = ids[i] end
        msgs[#msgs + 1] = "RK^" .. pi .. "^" .. c .. "^" .. total .. "^" .. table.concat(part, ",")
      end
    end
  end
  return msgs
end

function M.SendKnown()
  if not IsInGroup() or GetTime() - lastSend < 20 then return 0 end
  lastSend = GetTime()
  local msgs = M.BuildRK()
  for _, m in ipairs(msgs) do ns.Enqueue(m) end
  return #msgs
end

ns.handlers.RQ = function() M.SendKnown() end

-- a = split message (a[1] = "RK"); name = sender. Everything is validated; sizes are capped.
ns.handlers.RK = function(a, name)
  local pi = tonumber(a[2])
  local chunk, total = tonumber(a[3]), tonumber(a[4])
  if not pi or not M.PROFS[pi] or pi ~= math.floor(pi) then return end
  if not chunk or not total or chunk ~= math.floor(chunk) or total ~= math.floor(total) or total < 1 or total > 20 or chunk < 1 or chunk > total then return end
  if type(a[5]) ~= "string" or #a[5] > 250 then return end
  local ids, n = {}, 0
  for tok in a[5]:gmatch("[^,]+") do
    n = n + 1
    if n > 40 then break end
    local id = tok:match("^%d+$") and ValidId(tok)
    if id then ids[#ids + 1] = id end
  end
  local inc = incoming[pi]
  if chunk == 1 or not inc or inc.chunk ~= chunk - 1 then
    if chunk ~= 1 then incoming[pi] = nil return end -- a chunk went missing: wait for the next full transfer
    inc = { set = {}, n = 0 }
    incoming[pi] = inc
  end
  inc.chunk = chunk
  for _, id in ipairs(ids) do
    if inc.n < M.MAX_KNOWN and not inc.set[id] then inc.set[id] = true inc.n = inc.n + 1 end
  end
  if chunk == total then
    incoming[pi] = nil
    local st = Store("recipesPartner")
    local key = Short(tostring(name or "")):lower()
    if not st or key == "" then return end
    if not st[key] then
      if Count(st) >= M.MAX_PARTNERS then
        local oldest, ot
        for k, v in pairs(st) do if not ot or (v.at or 0) < ot then oldest, ot = k, v.at or 0 end end
        if oldest then st[oldest] = nil end
      end
      st[key] = { sets = {} }
    end
    st[key].at = time()
    st[key].sets[M.PROFS[pi].key] = inc.set
    if M.frame and M.frame:IsShown() then M.Refresh() end
  end
end
M._incoming = incoming

---------------------------------------------------------------------------
-- UI: /duet book
---------------------------------------------------------------------------
local PER_PAGE = 6                 -- recipes per page; one spread (two pages) shows 2 * PER_PAGE
local SPREAD = PER_PAGE * 2
M.PER_PAGE, M.SPREAD = PER_PAGE, SPREAD
-- mode "missing" (default) = only recipes this character does not know yet; offset = index before the first recipe of the spread
local S = { prof = 0, mode = "missing", src = nil, search = "", offset = 0, list = {}, touched = false, showAll = false }
M.state = S

local SRC_ORDER = { "any", "T", "V", "D", "Q", "R", "W" }
local SRC_DESC = {
  any = "Every source", T = "Learned from a profession trainer", V = "Sold by a vendor", D = "Dropped by a creature or boss",
  Q = "Quest reward", R = "Sold by a faction vendor for reputation", W = "Found in the world or a special event",
}
local SRC_PHRASE = { T = "trainers", V = "vendors", D = "drops", Q = "quests", R = "reputation rewards", W = "world sources" }
local function PartnerLabel()
  local n = Short(ns.PartnerName and ns.PartnerName() or "")
  return n ~= "" and n or "Your partner"
end
local function ModeOptions()
  return {
    { value = "missing", text = "Missing", desc = "Recipes you do not know yet" },
    { value = "mine", text = "Known by me", desc = "Recipes you already know" },
    { value = "partner", text = "Known by partner", desc = PartnerLabel() .. " can craft it for you" },
    { value = "alts", text = "Known by my alts", desc = "Recipes your other characters know" },
    { value = "all", text = "Everything", desc = "Every recipe, known or not" },
  }
end
local function SourceOptions()
  local o = {}
  for _, k in ipairs(SRC_ORDER) do
    o[#o + 1] = { value = k, text = k == "any" and "Any" or M.TYPES[k].name, desc = SRC_DESC[k] }
  end
  return o
end

-- the plain-language line at the top of the right page
function M.SummaryText()
  local subject = S.prof > 0 and (M.PROFS[S.prof].key .. " recipes") or (S.showAll and "recipes of all professions" or "recipes of your professions")
  local mode = ({ missing = " you do not know yet", mine = " you already know", partner = " that " .. PartnerLabel() .. " knows",
                  alts = " that your alts know", all = "" })[S.mode] or ""
  local src = S.src and SRC_PHRASE[S.src] and ("from " .. SRC_PHRASE[S.src]) or "from any source"
  local t = "Showing: " .. subject .. mode .. ", " .. src
  if S.search ~= "" then t = t .. ", matching \"" .. S.search .. "\"" end
  return t .. " (" .. #S.list .. ")"
end

-- location text without the repeated type name ("Trainer: X" -> "X")
local function Body(l)
  local t, s = M.TYPES[l.t].name, l.text
  if s:sub(1, #t + 2) == t .. ": " then return s:sub(#t + 3) end
  if s:sub(1, #t + 1) == t .. " " then return s:sub(#t + 2) end
  return s
end
M.Body = Body

local function SrcText(rec)
  local first = rec.locs[1]
  if not first then return "" end
  local extra = #rec.locs > 1 and (" |cff888888(+" .. (#rec.locs - 1) .. ")|r") or ""
  return M.TYPES[first.t].color .. M.TYPES[first.t].name .. "|r " .. Body(first) .. extra
end

local function Tooltip(row)
  local rec = row.rec
  if not rec or not GameTooltip then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  local shown = false
  if rec.item > 0 then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. rec.item) and true
  elseif rec.spell > 0 then shown = pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. rec.spell) and true end
  if not shown or (GameTooltip.NumLines and GameTooltip:NumLines() == 0) then
    GameTooltip:ClearLines()
    GameTooltip:AddLine(M.ColorName(rec))
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("|cffffd100Duet Recipe Book|r - " .. M.PROFS[rec.prof].key .. (rec.skill > 0 and (", skill " .. rec.skill) or ""))
  for _, l in ipairs(rec.locs) do
    GameTooltip:AddLine(M.TYPES[l.t].color .. M.TYPES[l.t].name .. "|r  " .. Body(l), 1, 1, 1, true)
  end
  if rec.recipes[1] then
    local rn = ItemNameOf(rec.recipes[1])
    GameTooltip:AddLine("Recipe item: " .. (rn or ("#" .. rec.recipes[1])), 0.7, 0.7, 0.7)
  end
  GameTooltip:AddLine("Known by: " .. WhoText(rec), 1, 1, 1, true)
  GameTooltip:AddLine("Shift-click: link in chat", 0.5, 0.5, 0.5)
  GameTooltip:Show()
end

local function ModifiedClick()
  if IsModifiedClick then
    local ok, r = pcall(IsModifiedClick, "CHATLINK")
    if ok and r then return true end
  end
  return IsShiftKeyDown and IsShiftKeyDown() or false
end

-- professions this character has: [profIdx] = true (known list exists, profession spells, or the profession APIs list it)
local function ApiProfs()
  local own = {}
  for pi, p in ipairs(M.PROFS) do
    for _, id in ipairs(p.ranks or { p.spell }) do
      if PlayerKnows(id) then own[pi] = true break end
    end
  end
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c1, d, e = pcall(GetProfessions)
    if ok then
      for _, idx in ipairs({ a, b, c1, d, e }) do
        if type(idx) == "number" and not IsSecret(idx) then
          local ok2, name = pcall(GetProfessionInfo, idx)
          local pi = ok2 and M.ProfIndexByName(name)
          if pi then own[pi] = true end
        end
      end
    end
  end
  if GetNumSkillLines and GetSkillLineInfo then
    local ok, n = pcall(GetNumSkillLines)
    if ok and type(n) == "number" and not IsSecret(n) then
      for i = 1, math.min(n, 80) do -- headers too: a collapsed header hides nothing we need, names are compared case-insensitively
        local ok2, name = pcall(GetSkillLineInfo, i)
        local pi = ok2 and M.ProfIndexByName(name)
        if pi then own[pi] = true end
      end
    end
  end
  return own
end
local function OwnSet()
  if ownMerged then return ownMerged end
  ownCache = ownCache or ApiProfs()
  local own = {}
  for pi in pairs(ownCache) do own[pi] = true end
  for pi in pairs(M.OwnFromDB()) do own[pi] = true end
  ownMerged = own
  return own
end
function M.OwnProfsRef() return OwnSet() end
function M.OwnProfs()
  local own = {}
  for pi in pairs(OwnSet()) do own[pi] = true end
  return own
end
function M.OwnFromDB()
  local own = {}
  local c = (DB() and DB().recipesKnown or {})[MyKey()]
  if type(c) == "table" then
    for pi, p in ipairs(M.PROFS) do if c[p.key] then own[pi] = true end end
  end
  return own
end

-- the profession bookmarks in order: All, my professions (starred), then the others
function M.TabOrder()
  local own = M.OwnProfs()
  local order = { { key = "all", idx = 0, label = "All Recipes", own = true } }
  for pi, p in ipairs(M.PROFS) do if own[pi] then order[#order + 1] = { key = p.key, idx = pi, label = p.key, star = true, own = true } end end
  for pi, p in ipairs(M.PROFS) do if not own[pi] then order[#order + 1] = { key = p.key, idx = pi, label = p.key } end end
  return order, own
end

-- friendly hint when the character has the profession but its trade window was never opened
function M.HintFor(profIdx)
  if not profIdx or profIdx < 1 then return nil end
  local own = M.OwnProfs()
  if not own[profIdx] then return nil end
  local set = M.KnownSet(MyKey(), M.PROFS[profIdx].key)
  if set and next(set) then return nil end
  return "Open your " .. M.PROFS[profIdx].key .. " window once so the book knows what you already have."
end

function M.ProfIcon(profIdx)
  local p = M.PROFS[profIdx]
  if not p then return "Interface\\Icons\\INV_Misc_Book_09" end
  local tex
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, r = pcall(C_Spell.GetSpellTexture, p.spell)
    if ok then tex = r end
  elseif GetSpellTexture then
    local ok, r = pcall(GetSpellTexture, p.spell)
    if ok then tex = r end
  end
  if tex and not IsSecret(tex) then return tex end
  return p.icon
end

function M.RecipeIcon(rec)
  local tex
  for _, id in ipairs({ rec.item, rec.recipes[1] or 0 }) do
    if not tex and id > 0 then
      if C_Item and C_Item.GetItemIconByID then
        local ok, r = pcall(C_Item.GetItemIconByID, id)
        if ok then tex = r end
      end
      if not tex and GetItemIcon then
        local ok, r = pcall(GetItemIcon, id)
        if ok then tex = r end
      end
    end
  end
  if not tex and rec.spell > 0 then
    if C_Spell and C_Spell.GetSpellTexture then
      local ok, r = pcall(C_Spell.GetSpellTexture, rec.spell)
      if ok then tex = r end
    end
  end
  if tex and not IsSecret(tex) then return tex end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- quality colour that stays readable on parchment (white items become dark ink)
function M.PageName(rec)
  local q = M.Quality(rec)
  local hex = (q <= 1) and "|cff3b2a14" or (q == 2 and "|cff1a7f1a") or (q == 3 and "|cff0050b0") or QUALITY_HEX[q] or "|cff3b2a14"
  return hex .. M.Name(rec) .. "|r"
end

-- "Julcia knows it" / "Bank, Alt know it" for the partner and alts (the character itself only counts when known recipes are shown)
function M.WhoLine(rec)
  local me, partner, alts = M.Who(rec)
  local names = {}
  if me then names[#names + 1] = "You" end
  if partner then names[#names + 1] = Short(ns.PartnerName and ns.PartnerName() or "Partner") end
  for _, a in ipairs(alts) do names[#names + 1] = a end
  if #names == 0 then return nil end
  local shown = {}
  for i = 1, math.min(#names, 3) do shown[i] = names[i] end
  local t = table.concat(shown, ", ") .. (#names > 3 and (" +" .. (#names - 3)) or "")
  return t .. ((#names == 1 and names[1] ~= "You") and " knows it" or " know it")
end

local function ParseSrc(rec)
  local first = rec.locs[1]
  if not first then return "U", "" end
  local extra = #rec.locs > 1 and (" (+" .. (#rec.locs - 1) .. ")") or ""
  return first.t, Body(first) .. extra
end

local function TurnSound()
  if PlaySound and SOUNDKIT and SOUNDKIT.IG_ABILITY_PAGE_TURN then pcall(PlaySound, SOUNDKIT.IG_ABILITY_PAGE_TURN) end
end

local function MaxOffset() return math.max(0, #S.list - SPREAD) end
function M.PageInfo()
  local n = #S.list
  local pages = math.max(1, math.ceil(n / SPREAD))
  local page = (S.offset >= MaxOffset()) and pages or (math.floor(S.offset / SPREAD) + 1)
  return math.min(page, pages), pages, n
end

function M.Refresh()
  local f = M.frame
  if not f or not f.rows then return end
  S.list = M.Filter(S.prof, S.search, S.mode, S.src, not S.showAll)
  local n = #S.list
  S.offset = math.max(0, math.min(math.floor(S.offset), MaxOffset())) -- keep the position, only clamp it
  for i, row in ipairs(f.rows) do
    local rec = S.list[S.offset + i]
    row.rec = rec
    if rec then
      local st, loc = ParseSrc(rec)
      local t = M.TYPES[st]
      row.icon:SetTexture(M.RecipeIcon(rec))
      row.name:SetText(M.PageName(rec))
      row.skill:SetText((S.prof == 0 and (M.PROFS[rec.prof].abbr .. "  ") or "") .. (rec.skill > 0 and ("Skill " .. rec.skill) or "Skill ?"))
      row.srcIcon:SetTexture(t.icon)
      row.src:SetText(t.ink .. t.name .. "|r  " .. loc)
      local who = M.WhoLine(rec)
      row.who:SetText(who and ("|cff1a7f1a" .. who .. "|r") or "")
      row:Show()
    else
      row:Hide()
    end
  end
  local page, pages = M.PageInfo()
  f.pageL:SetText(tostring(page * 2 - 1))
  f.pageR:SetText(tostring(page * 2))
  f.progress:SetText("Page " .. page .. " of " .. pages)
  if f.thumb then
    local th = f.trackH or 294
    local frac = MaxOffset() > 0 and (S.offset / MaxOffset()) or 0
    local len = math.max(16, math.floor(th * math.min(1, SPREAD / math.max(n, 1))))
    f.thumb:SetHeight(len)
    f.thumb:ClearAllPoints()
    f.thumb:SetPoint("TOPLEFT", f.track, "TOPLEFT", 0, -math.floor((th - len) * frac))
    f.track:SetShown(n > SPREAD)
    f.thumb:SetShown(n > SPREAD)
  end
  if f.prev then if page > 1 then f.prev:Enable() else f.prev:Disable() end end
  if f.next then if page < pages then f.next:Enable() else f.next:Disable() end end
  local pn = S.prof > 0 and M.PROFS[S.prof].key or (S.showAll and "All Professions" or "My Professions")
  f.title:SetText("Recipe Book - " .. pn)
  local hint = M.HintFor(S.prof)
  f.hint:SetText(hint and ("|cff7a3b00" .. hint .. "|r") or "")
  if n == 0 then
    f.empty:SetText(S.mode == "missing" and S.search == "" and not S.src
      and "|cff5a4020There is nothing left to find here.\nYou know every recipe in this list.|r"
      or "|cff5a4020No recipes match your search.|r")
  else
    f.empty:SetText("")
  end
  f.summary:SetText("|cff3b2a14" .. M.SummaryText() .. "|r")
  f.status:SetText(M.PartnerHasData() and "" or "|cff5a4020(partner list: open the book while grouped)|r")
  for _, dd in ipairs(M.dropdowns) do dd.Update() end
  if f.clearBtn then f.clearBtn:SetShown(S.search ~= "") end
  if f.allProfs then f.allProfs:SetChecked(S.showAll) end
  if M.tabs then M.tabs.Layout() end
end

function M.SetMode(mode)
  if not M.MODE_LABEL[mode] then return end
  S.mode = mode
  S.offset = 0
  M.Refresh()
end

function M.SetSource(src)
  if src == "any" or src == "" then src = nil end
  if src and not M.TYPES[src] then return end
  S.src = src
  S.offset = 0
  M.Refresh()
end

-- old "Show known" checkbox state mapped onto the Show dropdown
function M.SetShowKnown(on) M.SetMode(on and "all" or "missing") end

-- moves the continuous list by n entries (negative = up); the left page shows entries i..i+5, the right page i+6..i+11
function M.Scroll(n)
  local old = S.offset
  S.offset = math.max(0, math.min(S.offset + n, MaxOffset()))
  if S.offset ~= old then M.Refresh() return true end
  return false
end

function M.SetShowAll(on)
  S.showAll = on and true or false
  S.offset = 0
  M.Refresh()
end

function M.SetProfession(key)
  S.prof = (key == 0 or key == "all") and 0 or (PROF_BY_KEY[key] or S.prof)
  S.offset = 0
  S.touched = true
  if M.tabs then M.tabs.Select(S.prof == 0 and "all" or M.PROFS[S.prof].key) end
end

function M.SetSearch(text)
  S.search = text or ""
  S.offset = 0
  if M.frame and M.frame.search and M.frame.search:GetText() ~= S.search then M.frame.search:SetText(S.search) end
  M.Refresh()
end

-- typing: filter as you go, at most every 0.2 s (the latest text wins)
local searchQueued = false
function M.QueueSearch(text)
  text = text or ""
  if text == S.search then return end
  local function Apply()
    searchQueued = false
    local f = M.frame
    local t = f and f.search and f.search:GetText() or text
    if t ~= S.search then S.search = t S.offset = 0 M.Refresh() end
  end
  if not (C_Timer and C_Timer.After) then Apply() return end
  if searchQueued then return end
  searchQueued = true
  C_Timer.After(0.2, ns.Safe(Apply))
end

function M.TurnPage(dir)
  if not M.Scroll(dir * SPREAD) then return false end
  TurnSound()
  return true
end

-- parchment page: plain colour fill, darker edges (gradient when the client has it) and a thin brown border; no Blizzard page art
local function Fade(tex, orient, r, g, b, a1, a2)
  tex:SetColorTexture(1, 1, 1, 1)
  local ok = false
  if CreateColor and tex.SetGradient then
    ok = pcall(tex.SetGradient, tex, orient, CreateColor(r, g, b, a1), CreateColor(r, g, b, a2))
  end
  if not ok then tex:SetColorTexture(r, g, b, (a1 + a2) / 4) end
end
local function Parchment(f, x, y, w, h)
  local function Tex(layer, px, py, tw, th)
    local t = f:CreateTexture(nil, layer)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", px, py)
    t:SetSize(tw, th)
    return t
  end
  local base = Tex("BACKGROUND", x, y, w, h)
  base:SetColorTexture(0.93, 0.86, 0.70, 1)
  local E = 26
  Fade(Tex("BORDER", x, y, E, h), "HORIZONTAL", 0.45, 0.30, 0.12, 0.30, 0)
  Fade(Tex("BORDER", x + w - E, y, E, h), "HORIZONTAL", 0.45, 0.30, 0.12, 0, 0.30)
  Fade(Tex("BORDER", x, y, w, E), "VERTICAL", 0.45, 0.30, 0.12, 0, 0.30)
  Fade(Tex("BORDER", x, y - h + E, w, E), "VERTICAL", 0.45, 0.30, 0.12, 0.30, 0)
  local function Line(px, py, tw, th)
    Tex("ARTWORK", px, py, tw, th):SetColorTexture(0.42, 0.27, 0.10, 1)
  end
  Line(x, y, w, 1) Line(x, y - h + 1, w, 1) Line(x, y, 1, h) Line(x + w - 1, y, 1, h)
  return base
end

local function Serif(fs, size, fallback)
  local ok, res = pcall(fs.SetFont, fs, "Fonts\\MORPHEUS.TTF", size, "")
  if not ok or res == false then fs:SetFontObject(fallback or "GameFontNormal") end
end

M.dropdowns = {}
function M.CloseDropdowns() for _, dd in ipairs(M.dropdowns) do dd.Close() end end

function M.DropdownKind()
  if M.forceKind then return M.forceKind end
  if MenuUtil and MenuUtil.CreateRadioMenu then return "modern" end
  if UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo and UIDropDownMenu_AddButton then return "classic" end
  return "popup"
end

local function ShowTip(owner, title, text)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 0.82, 0)
  if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
  GameTooltip:Show()
end
local function HideTip() if GameTooltip then GameTooltip:Hide() end end

-- def = { label, w, tip, options = function() -> { {value,text,desc} }, get = function() -> value, set = function(value) }
-- Modern menu API when present, else UIDropDownMenu, else a plain popup list of buttons (always works).
-- Returns dd with .button, .Update(), .Open(), .Close(), .kind; popup kind also has .popup and .popup.items.
local function MakeDropdown(f, def, x, y)
  local dd = { def = def }
  local function CurrentText()
    local v = def.get()
    for _, o in ipairs(def.options()) do if o.value == v then return o.text end end
    return ""
  end
  local function Pick(o) def.set(o.value) end
  local kind = M.DropdownKind()
  local b
  if kind == "modern" then
    local ok, frame = pcall(CreateFrame, "DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    if ok and frame and frame.SetupMenu then
      b = frame
      b:SetWidth(def.w)
      b:SetupMenu(function(_, root)
        for _, o in ipairs(def.options()) do
          local el = root:CreateRadio(o.text, function() return def.get() == o.value end, function() Pick(o) end)
          if el and el.SetTooltip then
            el:SetTooltip(function(tt)
              pcall(function()
                if GameTooltip_SetTitle then GameTooltip_SetTitle(tt, o.text) else tt:SetText(o.text) end
                tt:AddLine(o.desc, 1, 1, 1, true)
              end)
            end)
          end
        end
      end)
      dd.Update = function() if b.GenerateMenu then pcall(b.GenerateMenu, b) end end
      dd.Close = function() if b.CloseMenu then pcall(b.CloseMenu, b) end end
      dd.Open = function() if b.OpenMenu then pcall(b.OpenMenu, b) end end
    else kind = UIDropDownMenu_Initialize and "classic" or "popup" end
  end
  if kind == "classic" and not b then
    local ok, frame = pcall(CreateFrame, "Frame", "DuetRecipeBookDD" .. #M.dropdowns + 1, f, "UIDropDownMenuTemplate")
    if ok and frame then
      b = frame
      UIDropDownMenu_SetWidth(b, def.w - 28)
      UIDropDownMenu_Initialize(b, function()
        local cur = def.get()
        for _, o in ipairs(def.options()) do
          local info = UIDropDownMenu_CreateInfo()
          info.text, info.value, info.checked = o.text, o.value, (cur == o.value)
          info.tooltipTitle, info.tooltipText, info.tooltipOnButton = o.text, o.desc, true
          info.func = ns.Safe(function() Pick(o) end)
          UIDropDownMenu_AddButton(info)
        end
      end)
      dd.Update = function() UIDropDownMenu_SetText(b, CurrentText()) end
      dd.Close = function() if CloseDropDownMenus then CloseDropDownMenus() end end
      dd.Open = function() if ToggleDropDownMenu then ToggleDropDownMenu(1, nil, b, b, 14, 0) end end
      y = y - 2 x = x - 17 -- the template has a left margin
    else kind = "popup" end
  end
  if not b then
    kind = "popup"
    b = UI.Button(f, "", def.w, 22, function() if dd.popup and dd.popup:IsShown() then dd.Close() else dd.Open() end end)
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetTexture("Interface\Buttons\UI-ScrollBar-ScrollDownButton-Up")
    b.arrow:SetSize(18, 18)
    b.arrow:SetPoint("RIGHT", -2, -1)
    local pop = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    pop:SetFrameStrata("FULLSCREEN_DIALOG")
    pop:SetFrameLevel(100)
    pop:SetClampedToScreen(true)
    pop:EnableMouse(true)
    pop:SetBackdrop({ bgFile = "Interface\Buttons\WHITE8X8", edgeFile = "Interface\Tooltips\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
                      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    pop:SetBackdropColor(0.08, 0.05, 0.03, 0.97)
    pop:SetBackdropBorderColor(0.7, 0.55, 0.25, 1)
    pop:Hide()
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(99)
    catcher:SetScript("OnClick", function() dd.Close() end)
    catcher:Hide()
    pop.catcher = catcher
    pop.items = {}
    dd.popup = pop
    local IH, PWD = 34, math.max(def.w, 250)
    pop:SetSize(PWD, 8 + IH * #def.options())
    for i = 1, #def.options() do
      local it = CreateFrame("Button", nil, pop)
      it:SetSize(PWD - 8, IH - 2)
      it:SetPoint("TOPLEFT", pop, "TOPLEFT", 4, -4 - (i - 1) * IH)
      it.t1 = it:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      it.t1:SetPoint("TOPLEFT", 8, -3)
      it.t1:SetJustifyH("LEFT")
      it.t2 = it:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      it.t2:SetPoint("TOPLEFT", 8, -17)
      it.t2:SetWidth(PWD - 24)
      it.t2:SetJustifyH("LEFT")
      if it.SetHighlightTexture then it:SetHighlightTexture("Interface\QuestFrame\UI-QuestTitleHighlight") end
      it:SetScript("OnClick", ns.Safe(function(self) dd.Close() if self.opt then Pick(self.opt) end end))
      pop.items[i] = it
    end
    dd.Update = function()
      b:SetText(CurrentText())
    end
    dd.Close = function()
      pop:Hide() catcher:Hide()
    end
    dd.Open = function()
      M.CloseDropdowns()
      local cur = def.get()
      for i, o in ipairs(def.options()) do
        local it = pop.items[i]
        it.opt = o
        it.t1:SetText((cur == o.value and "|cffffd100" or "|cffffffff") .. o.text .. "|r")
        it.t2:SetText(o.desc)
      end
      pop:ClearAllPoints()
      pop:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
      catcher:Show() pop:Show()
    end
  end
  dd.kind, dd.button = kind, b
  b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
  local lbl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  lbl:SetPoint("BOTTOMLEFT", b, "TOPLEFT", kind == "classic" and 17 or 2, 1)
  lbl:SetText(def.label)
  lbl:SetTextColor(0.25, 0.15, 0.06)
  dd.labelFs = lbl
  local function OnEnter(self) ShowTip(self, def.label, def.tip) end
  if kind == "popup" then
    b:SetScript("OnEnter", ns.Safe(OnEnter))
    b:SetScript("OnLeave", HideTip)
  elseif b.HookScript then
    b:HookScript("OnEnter", ns.Safe(OnEnter))
    b:HookScript("OnLeave", HideTip)
  end
  M.dropdowns[#M.dropdowns + 1] = dd
  dd.Update()
  return dd
end

local PW, PH = 350, 428         -- one page
local LX, RX, PY = 24, 386, -40 -- left page x, right page x, top y

local function BuildUI()
  local f = UI.Panel("DuetRecipeBook", "Recipe Book", { w = 760, h = 500, default = { "CENTER", "CENTER", 0, 0 }, label = "Recipe book" })
  M.frame = f
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "DuetRecipeBook") end
  -- dark leather cover
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                  tile = true, tileSize = 16, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
  f:SetBackdropColor(0.20, 0.11, 0.06, 1)
  f:SetBackdropBorderColor(0.45, 0.30, 0.15, 1)
  f.title:ClearAllPoints()
  f.title:SetPoint("TOP", f, "TOP", 0, -14)
  f.title:SetJustifyH("CENTER")
  Serif(f.title, 18)
  f.title:SetTextColor(1, 0.82, 0.2)

  Parchment(f, LX, PY, PW, PH)
  Parchment(f, RX, PY, PW, PH)
  local spine = f:CreateTexture(nil, "ARTWORK")
  spine:SetColorTexture(0.25, 0.14, 0.07, 0.9)
  spine:SetPoint("TOPLEFT", f, "TOPLEFT", LX + PW, PY)
  spine:SetSize(RX - LX - PW, PH)
  local function Shadow(x, a)
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(0.25, 0.14, 0.07, a)
    t:SetPoint("TOPLEFT", f, "TOPLEFT", x, PY)
    t:SetSize(8, PH)
  end
  Shadow(LX + PW - 8, 0.18) Shadow(RX, 0.18)

  -- bookmarks on the right edge
  M.tabs = { buttons = {} }
  local tabs = M.tabs
  for i = 1, #M.PROFS + 1 do
    local b = CreateFrame("Button", nil, f)
    b:SetSize(118, 38)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(26, 26)
    b.icon:SetPoint("LEFT", 8, 0)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetPoint("LEFT", 38, 0)
    b.label:SetWidth(72)
    b.label:SetJustifyH("LEFT")
    b.star = b:CreateTexture(nil, "OVERLAY")
    b.star:SetTexture("Interface\\COMMON\\ReputationStar")
    b.star:SetTexCoord(0, 0.5, 0, 0.5)
    b.star:SetSize(12, 12)
    b.star:SetPoint("TOPRIGHT", -3, -3)
    b:SetScript("OnClick", ns.Safe(function(self)
      if not self.def then return end
      S.touched = true
      TurnSound()
      tabs.Select(self.def.key, true)
    end))
    if b.SetHighlightTexture then b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square") end
    tabs.buttons[i] = b
  end
  function tabs.Layout()
    local order = M.TabOrder()
    tabs.order = order
    for i, b in ipairs(tabs.buttons) do
      local d = order[i]
      b.def = d
      if d then
        local sel = d.idx == S.prof
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPRIGHT", sel and -4 or -10, -46 - (i - 1) * 41)
        b.icon:SetTexture(d.idx > 0 and M.ProfIcon(d.idx) or "Interface\\Icons\\INV_Misc_Book_09")
        b.label:SetText((sel and "|cffffd100" or "|cffe8d8b0") .. d.label .. "|r")
        if sel then b.bg:SetColorTexture(0.60, 0.45, 0.22, 1) else b.bg:SetColorTexture(0.30, 0.17, 0.09, 1) end
        b.star:SetShown(d.star and true or false)
        b.icon:SetAlpha(d.own and 1 or 0.4)
        if not d.own and not sel then b.label:SetText("|cff8a8070" .. d.label .. "|r") end
        b:SetAlpha(d.own and 1 or 0.7)
        b:Show()
      else
        b:Hide()
      end
    end
  end
  function tabs.Select(key, user)
    tabs.current = key
    S.prof = key == "all" and 0 or PROF_BY_KEY[key] or 0
    if user then S.offset = 0 end
    M.Refresh()
  end

  -- left page header: search + filters
  local ink = function(fs) fs:SetTextColor(0.25, 0.15, 0.06) end
  local lbl = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  lbl:SetPoint("TOPLEFT", LX + 14, PY - 14)
  lbl:SetText("Search")
  ink(lbl)
  f.search = CreateFrame("EditBox", "DuetRecipeBookSearch", f, "InputBoxTemplate")
  f.search:SetSize(224, 18)
  f.search:SetPoint("TOPLEFT", LX + 70, PY - 10)
  f.search:SetAutoFocus(false)
  f.search:SetMaxLetters(40)
  f.search:SetScript("OnTextChanged", ns.Safe(function(self)
    local t = self:GetText() or ""
    if f.clearBtn then f.clearBtn:SetShown(t ~= "") end
    M.QueueSearch(t)
  end))
  f.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  f.clearBtn = CreateFrame("Button", nil, f)
  f.clearBtn:SetSize(18, 18)
  f.clearBtn:SetPoint("LEFT", f.search, "RIGHT", 4, 0)
  f.clearBtn.text = f.clearBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.clearBtn.text:SetPoint("CENTER", 0, 0)
  f.clearBtn.text:SetText("x")
  f.clearBtn.text:SetTextColor(0.5, 0.1, 0.1)
  if f.clearBtn.SetHighlightTexture then f.clearBtn:SetHighlightTexture("Interface\Buttons\UI-Common-MouseHilight") end
  f.clearBtn:SetScript("OnClick", ns.Safe(function() f.search:ClearFocus() M.SetSearch("") end))
  f.clearBtn:SetScript("OnEnter", function(self) ShowTip(self, "Clear search") end)
  f.clearBtn:SetScript("OnLeave", HideTip)
  f.clearBtn:Hide()

  f.showDD = MakeDropdown(f, { label = "Show", w = 150, tip = "Choose which recipes the book lists: the ones you are missing, or the ones you, your partner or your alts know.",
    options = ModeOptions, get = function() return S.mode end, set = function(v) M.SetMode(v) end }, LX + 14, PY - 46)
  f.srcDD = MakeDropdown(f, { label = "Source", w = 150, tip = "Only list recipes that come from one kind of source, such as a trainer or a vendor.",
    options = SourceOptions, get = function() return S.src or "any" end, set = function(v) M.SetSource(v) end }, LX + 172, PY - 46)
  f.allProfs = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  f.allProfs:SetSize(22, 22)
  f.allProfs:SetPoint("TOPLEFT", LX + 10, PY - 70)
  f.allProfs:SetScript("OnClick", ns.Safe(function(self) M.SetShowAll(self:GetChecked() and true or false) end))
  local al = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  al:SetPoint("LEFT", f.allProfs, "RIGHT", 0, 0)
  al:SetText("Show all professions")
  ink(al)

  f.hint = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  f.hint:SetPoint("TOPLEFT", LX + 14, PY - 94)
  f.hint:SetWidth(PW - 28)
  f.hint:SetHeight(28)
  if f.hint.SetMaxLines then f.hint:SetMaxLines(2) end
  f.hint:SetJustifyH("LEFT")
  f.summary = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  f.summary:SetPoint("TOPLEFT", RX + 14, PY - 12)
  f.summary:SetWidth(PW - 28)
  f.summary:SetHeight(44)
  if f.summary.SetMaxLines then f.summary:SetMaxLines(3) end
  if f.summary.SetJustifyV then f.summary:SetJustifyV("TOP") end
  f.summary:SetJustifyH("LEFT")
  f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.status:SetPoint("TOPLEFT", RX + 14, PY - 80)
  f.status:SetWidth(PW - 28)
  f.status:SetJustifyH("LEFT")
  f.empty = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  f.empty:SetPoint("TOPLEFT", LX + 14, PY - 190)
  f.empty:SetWidth(PW - 28)
  f.empty:SetJustifyH("CENTER")

  f.rows = {}
  local RH = 49
  for i = 1, SPREAD do
    local left = i <= PER_PAGE
    local k = left and i or i - PER_PAGE
    local row = CreateFrame("Button", nil, f)
    row:SetSize(PW - 28, RH - 1)
    row:SetPoint("TOPLEFT", f, "TOPLEFT", (left and LX or RX) + 14, PY - 124 - (k - 1) * RH)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(34, 34)
    row.icon:SetPoint("TOPLEFT", 0, -3)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = row:CreateFontString(nil, "OVERLAY", "QuestFont")
    row.name:SetPoint("TOPLEFT", 42, -2)
    row.name:SetWidth(210)
    row.name:SetJustifyH("LEFT")
    row.skill = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.skill:SetPoint("TOPRIGHT", 0, -3)
    row.skill:SetTextColor(0.35, 0.22, 0.08)
    row.skill:SetJustifyH("RIGHT")
    row.srcIcon = row:CreateTexture(nil, "ARTWORK")
    row.srcIcon:SetSize(12, 12)
    row.srcIcon:SetPoint("TOPLEFT", 42, -16)
    row.src = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.src:SetPoint("TOPLEFT", 58, -15)
    row.src:SetWidth(PW - 28 - 60)
    row.src:SetHeight(23)
    if row.src.SetMaxLines then row.src:SetMaxLines(2) end
    if row.src.SetJustifyV then row.src:SetJustifyV("TOP") end
    row.src:SetJustifyH("LEFT")
    row.src:SetTextColor(0.22, 0.14, 0.06)
    row.who = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.who:SetPoint("TOPLEFT", 42, -37)
    row.who:SetWidth(PW - 28 - 44)
    row.who:SetJustifyH("LEFT")
    if row.name.SetWordWrap then row.name:SetWordWrap(false) row.src:SetWordWrap(true) row.who:SetWordWrap(false) end
    if row.SetHighlightTexture then row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight") end
    row:SetScript("OnEnter", ns.Safe(function(self) Tooltip(self) end))
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:SetScript("OnClick", ns.Safe(function(self)
      if not self.rec or not ModifiedClick() then return end
      local link = M.Link(self.rec)
      if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
    end))
    f.rows[i] = row
  end

  -- page numbers and turning
  f.pageL = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  f.pageL:SetPoint("BOTTOM", f, "BOTTOMLEFT", LX + PW / 2, 40)
  f.pageR = f:CreateFontString(nil, "OVERLAY", "QuestFont")
  f.pageR:SetPoint("BOTTOM", f, "BOTTOMLEFT", RX + PW / 2, 40)
  f.pageL:SetTextColor(0.25, 0.15, 0.06)
  f.pageR:SetTextColor(0.25, 0.15, 0.06)
  f.prev = UI.Button(f, "< Prev page", 90, 20, function() M.TurnPage(-1) end)
  f.prev:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", LX + 12, 36)
  f.next = UI.Button(f, "Next page >", 90, 20, function() M.TurnPage(1) end)
  f.next:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", RX + PW - 12, 36)
  f.progress = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.progress:SetPoint("BOTTOM", f, "BOTTOMLEFT", LX + PW + (RX - LX - PW) / 2, 42)
  f.progress:SetTextColor(1, 0.82, 0.2)
  f.trackH = 6 * RH
  f.track = f:CreateTexture(nil, "ARTWORK")
  f.track:SetColorTexture(0.25, 0.14, 0.07, 0.25)
  f.track:SetSize(3, f.trackH)
  f.track:SetPoint("TOPLEFT", f, "TOPLEFT", RX + PW - 8, PY - 124)
  f.thumb = f:CreateTexture(nil, "OVERLAY")
  f.thumb:SetColorTexture(0.45, 0.28, 0.10, 0.9)
  f.thumb:SetSize(3, 30)
  f:EnableMouseWheel(true)
  -- wheel: one entry per notch (shift or ctrl: a whole spread); the two pages scroll as one list
  f:SetScript("OnMouseWheel", ns.Safe(function(_, delta)
    local dir = delta > 0 and -1 or 1
    if (IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) then M.TurnPage(dir) else M.Scroll(dir) end
  end))
  f:SetScript("OnHide", function() M.CloseDropdowns() end)

  f.credit = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.credit:SetPoint("BOTTOM", f, "BOTTOM", 0, 12)
  f.credit:SetText("Data: LibCrafts (MIT) + Ackis Recipe List facts")
  f:SetScript("OnShow", ns.Safe(function() M.RequestPartner() M.Refresh() end))
  return f
end

function M.Open(text)
  if not M.frame then return end
  M.Index()
  M.InvalidateKnown()
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text ~= "" then
    local pi = M.ProfIndexByName(text)
    if pi then M.SetProfession(M.PROFS[pi].key) text = "" else S.prof = 0 S.touched = true end
    S.search = text
    S.offset = 0
    if M.frame.search then M.frame.search:SetText(text) end
  end
  if not S.touched and text == "" then -- first opening: start on the character's own first profession
    local own = M.OwnProfs()
    for pi = 1, #M.PROFS do if own[pi] then S.prof = pi break end end
  end
  M.frame:Show()
  M.RequestPartner()
  M.Refresh()
end

local function Slash(rest)
  rest = rest or ""
  if rest:match("%S") then M.Open(rest)
  elseif M.frame and M.frame:IsShown() then M.frame:Hide()
  else M.Open("") end
end
ns.slash.book = Slash
ns.slash.recipes = Slash
ns.slash.ksiega = Slash
table.insert(ns.help, { cat = "professions", text = "/duet book [search or profession] (recipes) - recipe book: recipes you do not know yet, where to get them, who knows them" })

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local pending = {}
local function Later(key, fn, delay)
  if pending[key] then return end
  pending[key] = true
  C_Timer.After(delay or 0.5, ns.Safe(function() pending[key] = nil fn() end))
end
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event)
  if event == "TRADE_SKILL_UPDATE" then M.InvalidateKnown() end
  if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" then Later("ts", M.ScanTradeSkill)
  elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then Later("cr", M.ScanCraft)
  elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then Later("tr", M.ScanTrainer)
  elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then Later("me", M.ScanMerchant)
  elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" or event == "SPELL_DATA_LOAD_RESULT" then
    if M.frame and M.frame:IsShown() then Later("gi", function() nameCache = {} M.Refresh() end, 1) end
  elseif event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" or event == "NEW_RECIPE_LEARNED" or event == "SKILL_LINES_CHANGED" then
    M.InvalidateKnown()
    if M.frame and M.frame:IsShown() then Later("kn", function() M.Refresh() end, 0.5) end
  end
end))
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE",
                     "MERCHANT_SHOW", "MERCHANT_UPDATE", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "SPELL_DATA_LOAD_RESULT",
                     "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
M._ev = ev

table.insert(ns.onLoad, function()
  local db = DB()
  db.recipesKnown = db.recipesKnown or {}
  db.recipesPartner = db.recipesPartner or {}
  db.recipesLearned = db.recipesLearned or {}
  BuildUI()
end)
