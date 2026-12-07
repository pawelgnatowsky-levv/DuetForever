-- lua5.1 loot.lua <katalog DuetForever>  (wymaga /tmp/df_test/sim.lua = kopia sim.lua)
local DIR = arg[1]
local f = io.open("/tmp/df_test/sim.lua"):read("*a")
local harness = f:match("^(.-)%-%- quests: many"):gsub("local SRC = arg%[1%]", "local SRC = SRC")
harness = harness:gsub('chunk%("DuetForever"%)', [[local NS = {} chunk("DuetForever", NS)
  for _, extra in ipairs(EXTRA) do local c2 = assert(loadfile(extra)) setfenv(c2, env) c2("DuetForever", NS) end
  c.ns = NS]])
local chunk = assert(loadstring(harness .. [[
-- przedmioty testowe
local ITEMS = {
  [100] = { "Plate Helm of Strength", 2, 40, 38, "INVTYPE_HEAD", 5000, 4, 4, 0, { ITEM_MOD_STRENGTH_SHORT = 15, ITEM_MOD_STAMINA_SHORT = 8 } },
  [101] = { "Leather Cap of Agility", 2, 40, 38, "INVTYPE_HEAD", 4000, 4, 2, 0, { ITEM_MOD_AGILITY_SHORT = 15, ITEM_MOD_STAMINA_SHORT = 8 } },
  [102] = { "Old Helm", 2, 30, 28, "INVTYPE_HEAD", 1000, 4, 4, 0, { ITEM_MOD_STRENGTH_SHORT = 3 } },
  [103] = { "Old Cap", 2, 30, 28, "INVTYPE_HEAD", 1000, 4, 2, 0, { ITEM_MOD_AGILITY_SHORT = 3 } },
  [104] = { "Cloth Robe of the Owl", 2, 42, 37, "INVTYPE_CHEST", 3000, 4, 1, 0, { ITEM_MOD_INTELLECT_SHORT = 10, ITEM_MOD_SPIRIT_SHORT = 10 } },
  [4338] = { "Mageweave Cloth", 1, 40, 0, "", 25, 7, 5, 0, {} },
  [11137] = { "Vision Dust", 1, 40, 0, "", 100, 7, 12, 0, {} },
  [105] = { "Broken Fang", 0, 30, 0, "", 77, 15, 0, 0, {} },
}
local function setupItems(c)
  local function id(l) return tonumber(tostring(l):match("item:(%d+)")) end
  c.env.C_Item = {
    GetItemInfo = function(l)
      local t = ITEMS[id(l)] if not t then return nil end
      return t[1], "|Hitem:" .. id(l) .. "|h[" .. t[1] .. "]|h", t[2], t[3], t[4], "", "", 1, t[5], 0, t[6], t[7], t[8], t[9]
    end,
    GetItemStats = function(l) local t = ITEMS[id(l)] return t and t[10] end,
  }
  c.env.GetInventoryItemID = function(_, slot) if slot == 1 then return c.name == "Levv" and 102 or 103 end end
  c.env.GetInventoryItemLink = function(_, slot) local i = c.env.GetInventoryItemID("player", slot) return i and ("item:" .. i) end
  c.env.IsPlayerSpell = function(id) if c.name == "Julcia" then return id == 7411 or id == 3908 end return false end
  c.env.strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)%" .. sep) do t[#t + 1] = p end return unpack(t) end
end
local A = newClient("Levv", "PALADIN", {})
local B = newClient("Julcia", "DRUID", {})
setupItems(A) setupItems(B)
A.ns.Loot.DetectProfs() B.ns.Loot.DetectProfs()
A.partner, B.partner = B, A
A.fire("GROUP_ROSTER_UPDATE"); B.fire("GROUP_ROSTER_UPDATE")
A.ns.Loot.SendProfs(); A.ns.Loot.SendGear(); B.ns.Loot.SendProfs(); B.ns.Loot.SendGear()
tick(15, { A, B })
local LA = A.ns.Loot
check(LA.partnerProfs.ench and LA.partnerProfs.tail, "Levv knows Julcia has Enchanting + Tailoring")
check(LA.partnerGear[1] == 103, "Levv knows Julcia's helm")
local function v(c, id) return table.concat(c.ns.Loot.Verdict("item:" .. id) or {}, " | ") end
local s
s = v(A, 100) check(s:find("Upgrade dla Ciebie", 1, true), "plate STR helm: upgrade for Levv -> " .. s)
s = v(A, 101) check(s:find("Upgrade dla obojga", 1, true) and s:find("Roluje: Julcia", 1, true), "leather AGI cap: Julcia rolls -> " .. s)
s = v(A, 4338) check(s:find("Julcia (Tailoring)", 1, true), "Mageweave for Julcia -> " .. s)
s = v(A, 11137) check(s:find("Julcia (Enchanting)", 1, true), "Vision Dust for Julcia -> " .. s)
s = v(A, 104) check(s:find("Disenchant: daj Julcia", 1, true), "cloth robe: DE by Julcia -> " .. s)
s = v(A, 105) check(s:find("szary", 1, true), "grey: vendor -> " .. s)
-- Auctionator: DE vs AH
A.env.Auctionator = { API = { v1 = {
  GetAuctionPriceByItemLink = function(_, l) if tostring(l):find("item:104") then return 90000 end end,
  GetAuctionPriceByItemID = function(_, id) if id == 11137 then return 3000 end return nil end } } }
s = v(A, 104) check(s:find("Wystaw na AH", 1, true), "robe worth more on AH -> " .. s)
-- mob drops learning
A.env.GetNumLootItems = function() return 1 end
A.env.GetLootSlotLink = function() return "item:4338" end
A.env.GetLootSourceInfo = function() return "Creature-0-1-2-3-4242-0000AAAA", 2 end
A.ns.Loot.OnLootOpened()
A.env.UnitGUID = function() return "Creature-0-1-2-3-4242-0000BBBB" end
A.env.UnitIsPlayer = function() return false end
A.env.UnitExists = function() return true end
A.env.UnitCreatureType = function() return "Humanoid" end
A.env.UnitLevel = function() return 40 end
local lines = LA.MobLines("target") or {}
local all = table.concat(lines, " | ")
check(all:find("Mageweave", 1, true) and all:find("Silk", 1, true), "humanoid lvl 40 drops Silk/Mageweave -> " .. all)
check(all:find("Widziane dropy (1 zabitych)", 1, true), "learned drop shown -> " .. all)
if FAILED then os.exit(1) end
]]))
setfenv(chunk, setmetatable({ SRC = DIR .. "/DuetForever.lua", EXTRA = { DIR .. "/Loot.lua" } }, { __index = _G })); chunk()
