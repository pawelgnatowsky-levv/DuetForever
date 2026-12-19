-- Duet Forever: "How Much We Made" - a run you start and stop: gold gained and spent, looted items valued
-- (bind on pickup and quest items at vendor price, everything else at the TSM market price, if TSM is installed),
-- gold per hour, both players.
-- CDB.made = { running, elapsed, gained, spent, loot, items, lastMoney }; Start/Stop/Reset are shared with the partner.
local _, ns = ...
if not ns or not ns.handlers then return end

local M = {}
ns.Made = M
local Print, IsSecret, Enqueue = ns.Print, ns.IsSecret, ns.Enqueue
local UI = ns.UI
M.DEFAULT_SOURCE = "dbmarket"
local SEND_EVERY = 15

local function CDB() return ns.CDB() end
local function S()
  local c = CDB()
  if not c then return nil end
  c.made = c.made or { running = false, elapsed = 0, gained = 0, spent = 0, loot = 0, items = 0 }
  return c.made
end
M.State = S
local partner -- { net, loot, elapsed, running, at }

local function Money(c)
  c = math.floor(c or 0)
  local neg = c < 0
  if neg then c = -c end
  local s
  if GetCoinTextureString then s = GetCoinTextureString(c)
  else s = string.format("%dg %ds %dc", math.floor(c / 10000), math.floor(c / 100) % 100, c % 100) end
  return (neg and "-" or "") .. s
end
M.Money = Money

local function Clock(s)
  s = math.floor(s or 0)
  return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor(s / 60) % 60, s % 60)
end

---------------------------------------------------------------------------
-- Prices: TSM first, vendor price otherwise
---------------------------------------------------------------------------
function M.HasTSM()
  return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" and type(TSM_API.ToItemString) == "function"
end

function M.Source()
  local c = CDB()
  return (c and c.madeSource) or M.DEFAULT_SOURCE
end

local function VendorPrice(link)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not f then return nil end
  local ok, v = pcall(function() return select(11, f(link)) end)
  if ok and type(v) == "number" and not IsSecret(v) and v > 0 then return v end
  return nil
end

-- bind type from item info: 1 = bind on pickup, 4 = quest item
function M.IsBoP(link)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not f then return false end
  local ok, b = pcall(function() return select(14, f(link)) end)
  return ok and (b == 1 or b == 4)
end

-- copper value of one item, and where it came from ("TSM" / "vendor"), or nil
-- bind on pickup -> vendor price; anything else -> TSM market price, vendor price when TSM has none
function M.Price(link)
  if not link or IsSecret(link) then return nil end
  if not M.IsBoP(link) and M.HasTSM() then
    local ok, s = pcall(TSM_API.ToItemString, link)
    if ok and type(s) == "string" then
      local ok2, v = pcall(TSM_API.GetCustomPriceValue, M.Source(), s)
      if ok2 and type(v) == "number" and v > 0 then return v, "TSM" end
    end
  end
  local v = VendorPrice(link)
  if v then return v, "vendor" end
  return nil
end

---------------------------------------------------------------------------
-- Counting
---------------------------------------------------------------------------
local function Net(st) return (st.gained or 0) - (st.spent or 0) end
local function Total(st) return Net(st) + (st.loot or 0) end
M.Net, M.Total = Net, Total

local function OnMoney()
  local st = S()
  if not st or not GetMoney then return end
  local now = GetMoney()
  if type(now) ~= "number" or IsSecret(now) then return end
  local last = st.lastMoney
  st.lastMoney = now
  if not st.running or type(last) ~= "number" then return end
  local d = now - last
  if d > 0 then st.gained = (st.gained or 0) + d elseif d < 0 then st.spent = (st.spent or 0) - d end
  M.Refresh()
end

-- "You receive loot: %s." / "You receive loot: %sx%d." -> Lua patterns (localized client strings when present)
local function ToPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end
local PAT_MULTI = ToPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local PAT_ONE = ToPattern(LOOT_ITEM_SELF or "You receive loot: %s.")

function M.ParseLoot(msg)
  if type(msg) ~= "string" or IsSecret(msg) then return nil end
  local link, n = msg:match(PAT_MULTI)
  if link then return link, tonumber(n) or 1 end
  link = msg:match(PAT_ONE)
  if link then return link, 1 end
  return nil
end

local function OnLoot(msg)
  local st = S()
  if not st or not st.running then return end
  local link, n = M.ParseLoot(msg)
  if not link then return end
  st.items = (st.items or 0) + n
  local v = M.Price(link)
  if v then st.loot = (st.loot or 0) + v * n end
  M.Refresh()
end

---------------------------------------------------------------------------
-- Run control (shared with the partner)
---------------------------------------------------------------------------
local lastSent = 0
local function SendState(force)
  local st = S()
  if not st or not IsInGroup or not IsInGroup() then return end
  if not force and GetTime() - lastSent < SEND_EVERY then return end
  lastSent = GetTime()
  Enqueue(string.format("MM^%d^%d^%d^%d", math.floor(Net(st)), math.floor(st.loot or 0), math.floor(st.elapsed or 0), st.running and 1 or 0))
end

function M.Start(fromPartner)
  local st = S()
  if not st or st.running then return end
  st.running = true
  st.lastMoney = GetMoney and GetMoney() or st.lastMoney
  if not fromPartner then Enqueue("MC^start") end
  Print("How Much We Made: running.")
  SendState(true)
  M.Refresh()
end

function M.Stop(fromPartner)
  local st = S()
  if not st or not st.running then return end
  st.running = false
  if not fromPartner then Enqueue("MC^stop") end
  Print("How Much We Made: stopped at " .. Clock(st.elapsed) .. ", " .. Money(Total(st)) .. ".")
  SendState(true)
  M.Refresh()
end

function M.Reset(fromPartner)
  local c = CDB()
  if not c then return end
  local wasRunning = c.made and c.made.running
  c.made = nil
  local st = S()
  st.running = wasRunning or false
  st.lastMoney = GetMoney and GetMoney() or nil
  partner = nil
  if not fromPartner then Enqueue("MC^reset") end
  Print("How Much We Made: reset.")
  SendState(true)
  M.Refresh()
end

ns.handlers.MM = function(a)
  partner = { net = ns.NumIn(a[2], -1e12, 1e12), loot = ns.NumIn(a[3], 0, 1e12), elapsed = ns.NumIn(a[4], 0, 1e9),
              running = a[5] == "1", at = GetTime() }
  M.Refresh()
end
ns.handlers.MC = function(a)
  local cmd = a[2]
  if cmd == "start" then M.Start(true) elseif cmd == "stop" then M.Stop(true) elseif cmd == "reset" then M.Reset(true) end
end
M.Partner = function() return partner end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local W
local function PerHour(total, secs)
  if not secs or secs < 60 then return nil end
  return total * 3600 / secs
end

-- short money for the table: "24g 33s" (no copper), coloured units
local function Short(c)
  c = math.floor(c or 0)
  local neg = c < 0
  if neg then c = -c end
  local g, sv = math.floor(c / 10000), math.floor(c / 100) % 100
  local G, SV = "|cffffd100g|r", "|cffc0c0c0s|r"
  local t
  if g > 0 then t = g .. G .. " " .. string.format("%02d", sv) .. SV else t = sv .. SV end
  return (neg and "-" or "") .. t
end
M.Short = Short

local FW, FH, PAD = 320, 232, 14
local COLS = { { "Gold", 150 }, { "Loot", 226 }, { "Total", FW - PAD } } -- right edges

local function Cells(y, kind)
  local row = {}
  row.name = UI.Text(W, kind or "small")
  row.name:SetPoint("TOPLEFT", PAD, y)
  for i, c in ipairs(COLS) do
    local fs = UI.Text(W, kind or "small", "RIGHT")
    fs:SetWidth(80)
    fs:SetPoint("TOPRIGHT", W, "TOPLEFT", c[2], y)
    row[i] = fs
  end
  return row
end

local function Rule(y)
  local r = UI.Rule(W, 0.3)
  r:SetPoint("TOPLEFT", PAD, y)
  r:SetPoint("TOPRIGHT", -PAD, y)
  return r
end

local function Build()
  if W or not UI or not UI.Panel then return W end
  W = UI.Panel("DuetMadePanel", "How Much We Made", { w = FW, h = FH, default = { "CENTER", "CENTER", 260, 120 }, label = "How Much We Made" })
  W:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "DuetMadePanel") end
  local dim = UI.Theme and UI.Theme.DIM or { 0.7, 0.6, 0.5 }
  local gold = UI.Theme and UI.Theme.GOLD or { 1, 0.82, 0.2 }
  -- status left, clock right
  W.status = UI.Text(W, "body")
  W.status:SetPoint("TOPLEFT", PAD, -38)
  W.clock = UI.Text(W, "big", "RIGHT")
  W.clock:SetPoint("TOPRIGHT", -PAD, -36)
  Rule(-58)
  -- table
  W.head = Cells(-66)
  W.head.name:SetText("")
  for i, c in ipairs(COLS) do W.head[i]:SetText(c[1]) W.head[i]:SetTextColor(dim[1], dim[2], dim[3]) end
  W.rowMe = Cells(-84)
  W.rowMate = Cells(-102)
  Rule(-122)
  W.rowAll = Cells(-130, "body")
  W.rowAll.name:SetTextColor(gold[1], gold[2], gold[3])
  W.rowAll[3]:SetTextColor(gold[1], gold[2], gold[3])
  W.hour = UI.Text(W, "small", "RIGHT")
  W.hour:SetPoint("TOPRIGHT", -PAD, -150)
  W.hour:SetTextColor(dim[1], dim[2], dim[3])
  W.items = UI.Text(W, "small")
  W.items:SetPoint("TOPLEFT", PAD, -150)
  W.items:SetTextColor(dim[1], dim[2], dim[3])
  -- footer
  W.src = UI.Text(W, "small")
  W.src:SetPoint("BOTTOMLEFT", PAD, 42)
  W.src:SetWidth(FW - 2 * PAD)
  W.src:SetTextColor(dim[1], dim[2], dim[3])
  W.run = UI.Button(W, "Start", 100, 22, function() local st = S() if st and st.running then M.Stop() else M.Start() end end)
  W.run:SetPoint("BOTTOMLEFT", 12, 12)
  W.reset = UI.Button(W, "Reset", 100, 22, function() M.Reset() end)
  W.reset:SetPoint("BOTTOMRIGHT", -12, 12)
  return W
end

-- numbers for the window (also used by tests): rows { name, gold, loot, total }
function M.Lines()
  local st = S()
  if not st then return {} end
  local out = { rows = {} }
  out.status = st.running and "|cff40ff40Running|r" or "|cffaaaaaaStopped|r"
  out.clock = Clock(st.elapsed)
  out.rows[1] = { "You", Net(st), st.loot or 0, Total(st) }
  local total, items = Total(st), st.items or 0
  if partner then
    out.rows[2] = { ns.PartnerName and ns.PartnerName() or "Partner", partner.net or 0, partner.loot or 0, (partner.net or 0) + (partner.loot or 0) }
    total = total + out.rows[2][4]
  end
  out.all = { "Together", out.rows[1][2] + (out.rows[2] and out.rows[2][2] or 0), out.rows[1][3] + (out.rows[2] and out.rows[2][3] or 0), total }
  local ph = PerHour(total, st.elapsed)
  out.hour = ph and (Money(ph) .. " / hour") or ""
  out.total = "Together: " .. Money(total) .. (ph and ("  (" .. out.hour .. ")") or "")
  out.items = "You looted " .. items .. " items"
  out.src = M.HasTSM() and ("Prices: BoP at vendor, the rest at TSM " .. M.Source()) or "Prices: vendor value (TSM not found)"
  return out
end

local function Fill(row, r, dimName)
  if not r then
    row.name:SetText(dimName or "")
    for i = 1, 3 do row[i]:SetText("") end
    return
  end
  row.name:SetText(r[1])
  row[1]:SetText(Short(r[2])) row[2]:SetText(Short(r[3])) row[3]:SetText(Short(r[4]))
end

function M.Refresh()
  if not W or not W:IsShown() then return end
  local st = S()
  local l = M.Lines()
  W.status:SetText(l.status or "")
  W.clock:SetText(l.clock or "")
  Fill(W.rowMe, l.rows and l.rows[1])
  Fill(W.rowMate, l.rows and l.rows[2], "|cff8a7a60Partner: waiting for data|r")
  Fill(W.rowAll, l.all)
  W.hour:SetText(l.hour and l.hour ~= "" and (Short(PerHour(l.all[4], st.elapsed)) .. " / hour") or "")
  W.items:SetText(l.items or "")
  W.src:SetText(l.src or "")
  if W.run.SetText then W.run:SetText(st and st.running and "Stop" or "Start") end
end

function M.Toggle()
  Build()
  if not W then return end
  if W:IsShown() then W:Hide() else W:Show() M.Refresh() end
end
function M.Frame() return W end

---------------------------------------------------------------------------
-- Events, timer, commands
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local acc = 0
ev:SetScript("OnUpdate", function(_, dt)
  local st = S()
  if not st or not st.running or type(dt) ~= "number" then return end
  st.elapsed = (st.elapsed or 0) + dt
  acc = acc + dt
  if acc >= 1 then acc = 0 pcall(M.Refresh) pcall(SendState) end
end)
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "PLAYER_MONEY" then OnMoney()
  elseif event == "CHAT_MSG_LOOT" then OnLoot((...))
  elseif event == "PLAYER_ENTERING_WORLD" then
    local st = S()
    if st and GetMoney then st.lastMoney = GetMoney() end
  end
end))
for _, e in ipairs({ "PLAYER_MONEY", "CHAT_MSG_LOOT", "PLAYER_ENTERING_WORLD" }) do pcall(ev.RegisterEvent, ev, e) end

ns.slash.made = function(rest)
  local arg, val = (rest or ""):match("^(%S*)%s*(.-)%s*$")
  if arg == "start" then M.Start()
  elseif arg == "stop" then M.Stop()
  elseif arg == "reset" then M.Reset()
  elseif arg == "price" then
    local c = CDB()
    if c then c.madeSource = (val ~= "" and val ~= "default") and val or nil end
    Print("Loot price source (TSM): " .. M.Source())
    M.Refresh()
  else
    M.Toggle()
  end
end
ns.slash.earned, ns.slash.zarobek = ns.slash.made, ns.slash.made
table.insert(ns.help, { cat = "loot", text = "/duet made (earned) - How Much We Made window, /duet made start|stop|reset, /duet made price <TSM price source>" })
