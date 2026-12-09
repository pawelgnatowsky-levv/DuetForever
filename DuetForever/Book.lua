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
  { key = "Alchemy", abbr = "ALC", tab = "Alchemy", spell = 2259, sub = 6 },
  { key = "Blacksmithing", abbr = "BS", tab = "Smith", spell = 2018, sub = 4 },
  { key = "Enchanting", abbr = "ENC", tab = "Enchant", spell = 7411, sub = 8 },
  { key = "Engineering", abbr = "ENG", tab = "Engin.", spell = 4036, sub = 3 },
  { key = "Leatherworking", abbr = "LW", tab = "Leather", spell = 2108, sub = 1 },
  { key = "Tailoring", abbr = "TAI", tab = "Tailor", spell = 3908, sub = 2 },
  { key = "Cooking", abbr = "COK", tab = "Cooking", spell = 2550, sub = 5 },
  { key = "First Aid", abbr = "FA", tab = "1st Aid", spell = 3273, sub = 7 },
  { key = "Mining", abbr = "MIN", tab = "Mining", spell = 2575 },
}
local PROF_BY_KEY = {}
for i, p in ipairs(M.PROFS) do PROF_BY_KEY[p.key] = i end
M.PROF_BY_KEY = PROF_BY_KEY

-- source types: letter = RecipeData letter
M.TYPES = {
  T = { name = "Trainer", icon = "Interface\\GossipFrame\\TrainerGossipIcon", color = "|cff66ccff" },
  V = { name = "Vendor", icon = "Interface\\GossipFrame\\VendorGossipIcon", color = "|cffffd100" },
  R = { name = "Reputation", icon = "Interface\\Icons\\INV_Misc_Note_01", color = "|cffff9933" },
  Q = { name = "Quest", icon = "Interface\\GossipFrame\\AvailableQuestIcon", color = "|cffffff66" },
  D = { name = "Drop", icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", color = "|cffff6666" },
  W = { name = "World", icon = "Interface\\Icons\\INV_Misc_Map_01", color = "|cff99ff99" },
  U = { name = "Unknown", icon = "Interface\\Icons\\INV_Misc_QuestionMark", color = "|cffaaaaaa" },
}
M.TYPE_ORDER = { "T", "V", "R", "Q", "D", "W", "U" }
M.MAX_KNOWN, M.MAX_CHARS, M.MAX_LEARNED, M.MAX_PARTNERS = 400, 50, 600, 5
local MAX_ID = 2000000
local QUALITY_HEX = { [0] = "|cff9d9d9d", "|cffffffff", "|cff1eff00", "|cff0070dd", "|cffa335ee", "|cffff8000", "|cffe6cc80" }

local function DB() return ns.DB() end
local function MyKey()
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  return (ns.myName or UnitName("player") or "?") .. "-" .. (realm or ""):gsub("%s", "")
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
local function SpellNameOf(id)
  local n
  if C_Spell and C_Spell.GetSpellName then
    local ok, r = pcall(C_Spell.GetSpellName, id)
    if ok then n = r end
  end
  if not n and GetSpellInfo then
    local ok, r = pcall(GetSpellInfo, id)
    if ok then n = type(r) == "table" and r.name or r end
  end
  if type(n) == "string" and n ~= "" and not IsSecret(n) then return n end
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
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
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

-- returns knownByMe, knownByPartner, { alt names }
function M.Who(rec)
  local pk = M.PROFS[rec.prof].key
  local me, partner, alts = false, false, {}
  if rec.spell > 0 then
    local s = M.KnownSet(MyKey(), pk)
    me = s ~= nil and s[rec.spell] == true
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
M.MODES = { "all", "missing", "mine", "partner", "alts" }
M.MODE_LABEL = { all = "All", missing = "Missing", mine = "Known by me", partner = "Known by partner", alts = "Known by alts" }

local function Haystack(rec)
  local p = M.PROFS[rec.prof]
  local t = { M.Name(rec):lower(), p.key:lower() }
  for _, l in ipairs(rec.locs) do t[#t + 1] = (M.TYPES[l.t].name .. " " .. l.text):lower() end
  return table.concat(t, " ")
end

-- profIdx: 0 = all professions; mode: one of M.MODES; src: source type letter or nil; search: free text (all words must match)
function M.Filter(profIdx, search, mode, src)
  local ix = M.Index()
  local base = (profIdx and profIdx > 0) and ix.list[profIdx] or ix.all
  local words = {}
  for w in (search or ""):lower():gmatch("%S+") do words[#words + 1] = w end
  local out = {}
  for _, rec in ipairs(base) do
    local ok = true
    if src and not rec.types:find(src, 1, true) then ok = false end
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
function M.AddLearned(key, e)
  local st = LearnedStore()
  if not st or type(e) ~= "table" or not PROF_BY_KEY[e.prof] then return false end
  local ix = M.Index()
  if e.spell and e.spell > 0 and ix.bySpell[e.spell] then return false end
  if e.item and e.item > 0 and ix.byItem[e.item] then return false end
  if e.recipeItem and e.recipeItem > 0 and ix.byRecipeItem[e.recipeItem] then return false end
  if st[key] then
    if (st[key].src == "U" or not st[key].loc) and e.src ~= "U" then st[key] = e M.Index(true) return true end
    return false
  end
  if Count(st) >= M.MAX_LEARNED then return false end
  e.at = time()
  st[key] = e
  M.Index(true)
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
  local n = Count(set)
  local newLearned = 0
  for id in pairs(spells) do
    if not set[id] and n < M.MAX_KNOWN then set[id] = true n = n + 1 end
    if not ix.bySpell[id] then
      if M.AddLearned(id, { prof = pk, spell = id, item = 0, recipeItem = 0, skill = 0, src = "U", loc = "Seen in a trade skill window (source unknown)" }) then
        newLearned = newLearned + 1
      end
    end
  end
  if newLearned > 0 then Print("Recipe book: " .. newLearned .. " new " .. pk .. " recipe(s) added.") end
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
        ok = M.AddLearned("c" .. id, { prof = e.prof, spell = 0, item = id, recipeItem = 0, skill = e.skill or 0, src = "T", loc = LocText("Trainer", npc, zone) })
      else
        ok = M.AddLearned(id, { prof = e.prof, spell = id, item = 0, recipeItem = 0, skill = e.skill or 0, src = "T", loc = LocText("Trainer", npc, zone) })
      end
      if ok then added = added + 1 end
    end
  end
  if added > 0 then Print("Recipe book: " .. added .. " new trainer recipe(s) added.") end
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
      if M.AddLearned("i" .. id, { prof = M.PROFS[pi].key, spell = 0, item = 0, recipeItem = id, skill = 0, src = "V", loc = LocText("Vendor", npc, zone) }) then
        added = added + 1
        ix = M.Index()
      end
    end
  end
  if added > 0 then Print("Recipe book: " .. added .. " new vendor recipe(s) added.") end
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
local ROWS, ROW_H = 14, 22
local S = { prof = 0, mode = "all", src = nil, search = "", offset = 0, list = {} }
M.state = S

local function Cycle(list, cur, dir)
  for i, v in ipairs(list) do if v == cur then return list[(i - 1 + dir) % #list + 1] end end
  return list[1]
end
local SRC_CYCLE = { "any", "T", "V", "R", "Q", "D", "W", "U" }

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

function M.Refresh()
  local f = M.frame
  if not f or not f.rows then return end
  S.list = M.Filter(S.prof, S.search, S.mode, S.src)
  local n = #S.list
  local maxOff = math.max(0, n - ROWS)
  if S.offset > maxOff then S.offset = maxOff end
  if S.offset < 0 then S.offset = 0 end
  for i, row in ipairs(f.rows) do
    local rec = S.list[S.offset + i]
    row.rec = rec
    if rec then
      local t = M.TYPES[rec.locs[1] and rec.locs[1].t or "U"]
      row.icon:SetTexture(t.icon)
      row.name:SetText(M.ColorName(rec))
      row.skill:SetText((S.prof == 0 and (M.PROFS[rec.prof].abbr .. " ") or "") .. (rec.skill > 0 and rec.skill or "?"))
      row.src:SetText(SrcText(rec))
      row.who:SetText(WhoText(rec))
      row:Show()
    else
      row:Hide()
    end
  end
  if f.slider then
    f.slider.updating = true
    f.slider:SetMinMaxValues(0, maxOff)
    f.slider:SetValue(S.offset)
    f.slider.updating = false
  end
  local mine = 0
  for _, rec in ipairs(S.list) do if (M.Who(rec)) then mine = mine + 1 end end
  f.status:SetText(n .. " recipes, " .. mine .. " known by you" .. (M.PartnerHasData() and "" or "  |cff888888(partner list: open the book while grouped)|r"))
  f.modeBtn:SetText("Show: " .. M.MODE_LABEL[S.mode])
  f.srcBtn:SetText("Source: " .. (S.src and M.TYPES[S.src].name or "Any"))
end

function M.SetProfession(key)
  S.prof = (key == 0 or key == "all") and 0 or (PROF_BY_KEY[key] or S.prof)
  S.offset = 0
  if M.tabs then M.tabs.Select(S.prof == 0 and "all" or M.PROFS[S.prof].key) end
end

function M.SetSearch(text)
  S.search = text or ""
  S.offset = 0
  if M.frame and M.frame.search and M.frame.search:GetText() ~= S.search then M.frame.search:SetText(S.search) end
  M.Refresh()
end

local function BuildUI()
  local f = UI.Panel("DuetRecipeBook", "Duet Recipe Book", { w = 600, h = 440, default = { "CENTER", "CENTER", 0, 0 }, label = "Recipe book" })
  M.frame = f
  f:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "DuetRecipeBook") end
  local defs = { { key = "all", label = "All" } }
  for _, p in ipairs(M.PROFS) do defs[#defs + 1] = { key = p.key, label = p.tab } end
  M.tabs = UI.Tabs(f, defs, function(key, user)
    if user then
      S.prof = key == "all" and 0 or PROF_BY_KEY[key]
      S.offset = 0
      M.Refresh()
    end
  end, { x = 8, y = -28, width = 584 })
  M.tabs.Select("all")

  local lbl = UI.Text(f, "small")
  lbl:SetPoint("TOPLEFT", 12, -56)
  lbl:SetText("Search:")
  f.search = CreateFrame("EditBox", "DuetRecipeBookSearch", f, "InputBoxTemplate")
  f.search:SetSize(160, 18)
  f.search:SetPoint("TOPLEFT", 58, -53)
  f.search:SetAutoFocus(false)
  f.search:SetMaxLetters(40)
  f.search:SetScript("OnTextChanged", ns.Safe(function(self)
    local t = self:GetText() or ""
    if t ~= S.search then S.search = t S.offset = 0 M.Refresh() end
  end))
  f.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  f.modeBtn = UI.Button(f, "Show: All", 150, 20, function() S.mode = Cycle(M.MODES, S.mode, 1) S.offset = 0 M.Refresh() end)
  f.modeBtn:SetPoint("TOPLEFT", 240, -51)
  f.srcBtn = UI.Button(f, "Source: Any", 150, 20, function()
    local cur = S.src or "any"
    local nxt = Cycle(SRC_CYCLE, cur, 1)
    S.src = nxt ~= "any" and nxt or nil
    S.offset = 0
    M.Refresh()
  end)
  f.srcBtn:SetPoint("TOPLEFT", 396, -51)

  local function Head(text, x)
    local h = UI.Text(f, "small")
    h:SetPoint("TOPLEFT", x, -78)
    h:SetText("|cffffd100" .. text .. "|r")
  end
  Head("Recipe", 34) Head("Skill", 236) Head("Source", 286) Head("Known by", 500)

  f.rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(560, ROW_H - 2)
    row:SetPoint("TOPLEFT", 10, -92 - (i - 1) * ROW_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 4, 0)
    row.name = UI.Text(row, "small")
    row.name:SetPoint("LEFT", 26, 0)
    row.name:SetWidth(200)
    row.skill = UI.Text(row, "small")
    row.skill:SetPoint("LEFT", 228, 0)
    row.skill:SetWidth(48)
    row.src = UI.Text(row, "small")
    row.src:SetPoint("LEFT", 278, 0)
    row.src:SetWidth(210)
    row.who = UI.Text(row, "small")
    row.who:SetPoint("LEFT", 490, 0)
    row.who:SetWidth(70)
    if row.name.SetWordWrap then row.name:SetWordWrap(false) row.src:SetWordWrap(false) row.who:SetWordWrap(false) end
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

  f.slider = CreateFrame("Slider", "DuetRecipeBookScroll", f)
  f.slider:SetOrientation("VERTICAL")
  f.slider:SetSize(14, ROWS * ROW_H - 4)
  f.slider:SetPoint("TOPRIGHT", -8, -94)
  f.slider:SetMinMaxValues(0, 0)
  f.slider:SetValueStep(1)
  if f.slider.SetObeyStepOnDrag then f.slider:SetObeyStepOnDrag(true) end
  if f.slider.SetThumbTexture then f.slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob") end
  f.slider:SetScript("OnValueChanged", ns.Safe(function(self, v)
    if self.updating then return end
    v = math.floor((tonumber(v) or 0) + 0.5)
    if v ~= S.offset then S.offset = v M.Refresh() end
  end))
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", ns.Safe(function(_, delta)
    S.offset = S.offset - (delta > 0 and 3 or -3)
    M.Refresh()
  end))

  f.status = UI.Text(f, "small")
  f.status:SetPoint("BOTTOMLEFT", 12, 12)
  f.credit = UI.Text(f, "dim")
  f.credit:SetPoint("BOTTOMRIGHT", -12, 12)
  f.credit:SetText("Data: LibCrafts (MIT) + Ackis Recipe List facts")
  f:SetScript("OnShow", ns.Safe(function() M.RequestPartner() M.Refresh() end))
  return f
end

function M.Open(text)
  if not M.frame then return end
  M.Index()
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text ~= "" then
    local pi = M.ProfIndexByName(text)
    if pi then M.SetProfession(M.PROFS[pi].key) text = "" end
    S.search = text
    S.offset = 0
    if M.frame.search then M.frame.search:SetText(text) end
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
table.insert(ns.help, { cat = "professions", text = "/duet book [search or profession] (recipes) - recipe book: every recipe, where to get it, who knows it" })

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
  if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" then Later("ts", M.ScanTradeSkill)
  elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then Later("cr", M.ScanCraft)
  elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then Later("tr", M.ScanTrainer)
  elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then Later("me", M.ScanMerchant)
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if M.frame and M.frame:IsShown() then Later("gi", function() nameCache = {} M.Refresh() end, 1) end
  end
end))
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE",
                     "MERCHANT_SHOW", "MERCHANT_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do pcall(ev.RegisterEvent, ev, e) end
M._ev = ev

table.insert(ns.onLoad, function()
  local db = DB()
  db.recipesKnown = db.recipesKnown or {}
  db.recipesPartner = db.recipesPartner or {}
  db.recipesLearned = db.recipesLearned or {}
  BuildUI()
end)
