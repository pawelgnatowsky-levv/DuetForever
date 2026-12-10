-- Duet Forever: shared UI (panels, buttons, tabs), the Duet Journal window, layout mode and categorised help.
-- Loaded right after DuetForever.lua so every other module can use ns.UI.
-- Rule: the partner panel (DuetForeverFrame) never gets secure children or secure frames anchored to it.
local _, ns = ...
if not ns or not ns.handlers then return end

local UI = {}
ns.UI = UI
local Print = ns.Print
local G = (type(getfenv) == "function" and getfenv(1)) or _G -- global table (frames are looked up by name)

local Theme = ns.Theme
UI.Theme = Theme
UI.GOLD = Theme.GOLD
UI.FONT = { title = "GameFontNormal", body = "GameFontHighlight", small = "GameFontHighlightSmall",
            dim = "GameFontDisableSmall", big = "GameFontHighlightLarge" }
-- text colours on leather: warm cream instead of plain white, soft brown instead of grey (inline colour codes still win)
UI.TEXT_COLOR = { body = Theme.CREAM, small = Theme.CREAM, big = Theme.CREAM, dim = Theme.DIM }
local GOLD, FONT = UI.GOLD, UI.FONT
local BACKDROP = Theme.BACKDROP

local function DB() return ns.DB() end
local function CDB() return ns.CDB() end

---------------------------------------------------------------------------
-- Building blocks (all of them use ns.Theme, defined in DuetForever.lua)
---------------------------------------------------------------------------
function UI.Skin(f, alpha, r, g, b) Theme.Skin(f, alpha, r, g, b) end

function UI.Text(parent, kind, justify)
  kind = FONT[kind] and kind or "body"
  local fs = parent:CreateFontString(nil, "OVERLAY", FONT[kind])
  fs:SetJustifyH(justify or "LEFT")
  local c = UI.TEXT_COLOR[kind]
  if c then fs:SetTextColor(c[1], c[2], c[3]) end
  return fs
end

-- storybook title face (Morpheus) for static English window titles; falls back to the normal title font
function UI.TitleFont(fs, size)
  local ok, res = pcall(fs.SetFont, fs, "Fonts\\MORPHEUS.TTF", size or 15, "")
  if not ok or res == false then fs:SetFontObject(FONT.title) end
  fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
end

function UI.Button(parent, label, w, h, onClick)
  local b = Theme.Button(parent, label, w, h)
  if onClick then b:SetScript("OnClick", ns.Safe(onClick)) end
  return b
end

function UI.Rule(parent, a) return Theme.Rule(parent, nil, nil, nil, a) end

-- the selected tab is disabled (cannot be clicked again) and painted in the "selected" colour
function UI.MarkTab(T, key)
  for k, b in pairs(T.buttons) do
    Theme.SetButtonKind(b, k == key and "selected" or nil)
    if k == key then b:Disable() else b:Enable() end
  end
end

-- defs = { { key=, label= }, ... }; the selected tab is disabled (looks pressed). opts = { x, y, width }
function UI.Tabs(parent, defs, onSelect, opts)
  opts = opts or {}
  local T = { buttons = {}, defs = defs }
  local n, gap = #defs, 3
  local w = math.floor(((opts.width or 280) - gap * (n - 1)) / n)
  function T.Select(key, user)
    T.current = key
    UI.MarkTab(T, key)
    if onSelect then onSelect(key, user) end
  end
  for i, d in ipairs(defs) do
    local b = UI.Button(parent, d.label, w, 20, function() T.Select(d.key, true) end)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", (opts.x or 8) + (i - 1) * (w + gap), opts.y or -28)
    T.buttons[d.key] = b
  end
  return T
end

---------------------------------------------------------------------------
-- Position registry (every movable Duet frame; used by layout mode and /duet reset)
-- store: "db" (account), "cdb" (character) or "frames" (DB.frames[name]); key: field in that store
---------------------------------------------------------------------------
UI.movables, UI.byName = {}, {}
function UI.Register(name, e)
  e.name = name
  if UI.byName[name] then
    for i, x in ipairs(UI.movables) do if x == UI.byName[name] then UI.movables[i] = e end end
  else
    UI.movables[#UI.movables + 1] = e
  end
  UI.byName[name] = e
end

local function Store(e)
  if e.store == "cdb" then return CDB() end
  if e.store == "frames" then
    local db = DB()
    if not db then return nil end
    db.frames = db.frames or {}
    return db.frames
  end
  return DB()
end
local function GetPos(e) local s = Store(e) return s and s[e.key] end
local function SetPos(e, pos) local s = Store(e) if s then s[e.key] = pos end end
local function Apply(f, pos) f:ClearAllPoints() f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) end
-- where a frame is now, expressed against UIParent (nil when unknown)
local function CurrentPos(f)
  if not f or not f.GetPoint then return nil end
  local p, rt, rel, x, y = f:GetPoint()
  if not p then return nil end
  if rt and rt ~= UIParent then
    local l, b = f:GetLeft(), f:GetBottom()
    if type(l) == "number" and type(b) == "number" then return { "BOTTOMLEFT", "BOTTOMLEFT", l, b } end
    return nil
  end
  return { p, rel or p, x or 0, y or 0 }
end
local function PlaceDefault(e, f)
  if e.defaultPlace then e.defaultPlace(f) elseif e.default then Apply(f, e.default) end
end

-- Panel: one look for every Duet window: backdrop, title bar with close X, drag, clamp, saved position.
-- opt = { w, h, default = { point, relPoint, x, y }, legacy = function() -> old saved pos, onClose, label }
function UI.Panel(name, title, opt)
  opt = opt or {}
  local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  f:SetSize(opt.w or 280, opt.h or 160)
  UI.Skin(f)
  Theme.Header(f)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f.title = UI.Text(f, "title")
  f.title:SetPoint("TOPLEFT", 12, -8)
  UI.TitleFont(f.title, 15)
  f.title:SetText(title or "")
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.close:SetSize(24, 24)
  f.close:SetPoint("TOPRIGHT", 0, -3)
  f.close:SetScript("OnClick", ns.Safe(function() f:Hide() if opt.onClose then opt.onClose(f) end end))
  local e = { label = opt.label or title or name, store = "frames", key = name, default = opt.default or { "CENTER", "CENTER", 0, 0 },
              size = { opt.w or 280, opt.h or 160 } }
  UI.Register(name, e)
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local pos = CurrentPos(self)
    if pos then SetPos(e, pos) end
  end)
  -- saved position, else the pre-0.4 character-level one (read once), else the default
  local pos = GetPos(e)
  if not pos and opt.legacy then
    pos = opt.legacy()
    if pos then SetPos(e, { pos[1], pos[2], pos[3], pos[4] }) end
    if opt.legacyClear then opt.legacyClear() end
  end
  Apply(f, pos or e.default)
  return f
end

---------------------------------------------------------------------------
-- Duet Journal: one window, tabs Camps / Farm / Route (Farm.lua) and Dungeon (Dungeon.lua)
---------------------------------------------------------------------------
local J = { tabs = {}, pages = {} }
UI.Journal = J
local TOP = 74 -- space above the tab content (title band, tabs, subtitle)
local FARM_TABS = { camps = true, farm = true, route = true }

-- modules call these at file load: tab definitions and a page (shared content frame) per group of tabs
function J.AddTab(key, label, page) J.tabs[#J.tabs + 1] = { key = key, label = label, page = page or key } end
-- build(content) runs once when the journal is created; refresh(tabKey) fills the page and returns its content height
function J.Page(page, build, refresh, global) J.pages[page] = { build = build, refresh = refresh, global = global } end

local function TabDef(key) for _, d in ipairs(J.tabs) do if d.key == key then return d end end end
function J.ActivePage() local d = J.current and TabDef(J.current) return d and d.page end
function J.IsShown() return J.frame ~= nil and J.frame:IsShown() end
function J.IsOn(page) return J.IsShown() and J.ActivePage() == page end

function J.SetSubtitle(text, page)
  if J.sub and (not page or J.ActivePage() == page) then J.sub:SetText(text or "") end
end

-- runs the page refresh (fills its texts) and, when that page is visible, resizes the window
function J.RefreshPage(page)
  local p = J.pages[page]
  if not p or not p.frame or not p.refresh then return end
  local h = p.refresh(J.current)
  if h and J.ActivePage() == page then J.frame:SetHeight(TOP + h + 10) end
end

-- how: nil/"user" = remember the choice; "auto" = temporary (the dungeon tab inside an instance)
function J.Select(key, how)
  local d = TabDef(key)
  if not d or not J.frame then return end
  J.current = key
  local cdb = CDB()
  if how ~= "auto" then
    cdb.journalTab = key
    if FARM_TABS[key] then cdb.farmTab = key end
    if J.autoOpened then J.autoOpened = false cdb.journalShown = J.frame:IsShown() end -- the user took over
  end
  for name, p in pairs(J.pages) do if p.frame then p.frame:SetShown(name == d.page) end end
  if J.tabBar then
    UI.MarkTab(J.tabBar, key)
  end
  J.sub:SetText("")
  J.RefreshPage(d.page)
end

function J.Open(key, how)
  if not J.frame then return end
  local cdb = CDB()
  key = key or J.current or cdb.journalTab or "camps"
  J.frame:Show()
  if how ~= "auto" then cdb.journalShown = true end
  J.Select(key, how)
end
function J.Hide()
  if not J.frame then return end
  J.frame:Hide()
  J.autoOpened = false
  CDB().journalShown = false
end
function J.Toggle(key)
  if J.IsShown() and (not key or J.current == key) then J.Hide() else J.Open(key) end
end
-- inside a dungeon: show the given tab without changing what is remembered
function J.AutoOpen(key)
  if not J.frame then return end
  local wasShown = J.frame:IsShown()
  J.autoOpened = not wasShown or J.autoOpened
  J.frame:Show()
  J.Select(key, "auto")
end
-- leaving the dungeon: back to the remembered tab (or hidden again when we opened it)
function J.AutoClose()
  if not J.frame then return end
  local cdb = CDB()
  if J.autoOpened then
    J.autoOpened = false
    J.frame:Hide()
  end
  if J.current == "dungeon" and cdb.journalTab and cdb.journalTab ~= "dungeon" then J.Select(cdb.journalTab, "auto") end
end

local function BuildJournal()
  local cdb = CDB()
  local f = UI.Panel("DuetJournal", "Duet Journal", {
    w = 300, h = 160, default = { "RIGHT", "RIGHT", -40, 60 },
    legacy = function() return cdb.farmPos or cdb.dungeonPos end,
    legacyClear = function() cdb.farmPos, cdb.dungeonPos = nil, nil end,
    onClose = function() J.autoOpened = false CDB().journalShown = false end,
  })
  J.frame = f
  f.sub = UI.Text(f, "small")
  f.sub:SetPoint("TOPLEFT", 12, -57)
  f.sub:SetPoint("RIGHT", -12, 0)
  J.sub = f.sub
  J.tabBar = UI.Tabs(f, J.tabs, function(key, user) if user then J.Select(key) end end, { x = 10, y = -32, width = 280 })
  for _, p in pairs(J.pages) do
    p.frame = CreateFrame("Frame", p.global, f)
    p.frame:SetPoint("TOPLEFT", 10, -TOP)
    p.frame:SetPoint("BOTTOMRIGHT", -10, 10)
    p.frame:Hide()
    p.build(p.frame)
  end
  -- old saved state: the farm panel's tab and visibility
  if cdb.journalShown == nil then cdb.journalShown = cdb.farmShown == true end
  local tab = cdb.journalTab or cdb.farmTab or "camps"
  if not TabDef(tab) then tab = "camps" end
  f:Hide()
  if #J.tabs > 0 then
    J.current = tab
    J.Select(tab, "auto")
    if cdb.journalShown then f:Show() end
  end
end

---------------------------------------------------------------------------
-- Known movable frames of the other modules (their own code keeps loading these positions at creation)
---------------------------------------------------------------------------
UI.Register("DuetForeverFrame", { label = "Partner panel", store = "db", key = "pos", default = { "LEFT", "LEFT", 30, 80 }, size = { 230, 200 } })
UI.Register("DuetPartnerArrow", { label = "Partner arrow", store = "cdb", key = "arrowPos", default = { "TOP", "TOP", 0, -140 }, size = { 64, 80 } })
UI.Register("DuetRouteArrow", { label = "Route arrow", store = "cdb", key = "routeArrowPos", default = { "TOP", "TOP", 0, -235 }, size = { 40, 50 } })
UI.Register("DuetSealTimer", { label = "Seal timer", class = "PALADIN", store = "cdb", key = "sealPos", default = { "CENTER", "CENTER", 0, -120 }, size = { 190, 40 } })
UI.Register("DuetCatManaBar", { label = "Cat mana bar", class = "DRUID", store = "cdb", key = "catManaPos", default = { "CENTER", "CENTER", 0, -180 }, size = { 150, 12 },
  defaultPlace = function(f)
    f:ClearAllPoints()
    if G.PlayerFrame then f:SetPoint("TOP", G.PlayerFrame, "BOTTOM", 25, 4) else f:SetPoint("CENTER", UIParent, "CENTER", 0, -180) end
  end })
UI.Register("DuetBlessingButton", { label = "Blessing button", class = "PALADIN", secure = true, store = "cdb", key = "blessPos", default = { "CENTER", "CENTER", -200, -150 }, size = { 34, 34 } })
UI.Register("DuetGamePingBar", { label = "Game ping bar", secure = true, store = "db", key = "gamePingPos", default = { "TOP", "CENTER", 0, -160 }, size = { 120, 22 } })
UI.Register("DuetHealHandle", { label = "Heal frames", class = "DRUID", secure = true, store = "db", key = "healPos", default = { "LEFT", "LEFT", 20, 120 }, size = { 110, 14 } })

---------------------------------------------------------------------------
-- Layout mode: a green overlay on every movable frame, drag them all, then Done
---------------------------------------------------------------------------
local L = { active = false, overlays = {}, shownByUs = {}, pending = {} }
UI.layout = L
function UI.IsLayout() return L.active end
function UI.Overlay(name) return L.overlays[name] end

local function Wanted(e) return not e.class or e.class == ns.myClass end
local function Locked(e) return e.secure and InCombatLockdown() end

local function SizeOf(e, f)
  local w, h = f and f.GetWidth and f:GetWidth(), f and f.GetHeight and f:GetHeight()
  if type(w) ~= "number" or w < 1 then w = e.size and e.size[1] or 120 end
  if type(h) ~= "number" or h < 1 then h = e.size and e.size[2] or 30 end
  return math.max(110, math.min(w, 300)), math.max(28, math.min(h, 160))
end

-- saved offsets are in the frame's own scale (Heal frames have /duet heal scale); overlays live in UIParent's
local function FrameScale(f)
  local s = f and f.GetScale and f:GetScale()
  return (type(s) == "number" and s > 0) and s or 1
end
local function Scaled(pos, k)
  if not pos or k == 1 then return pos end
  return { pos[1], pos[2], (pos[3] or 0) * k, (pos[4] or 0) * k }
end

local function Commit(e, o)
  local f = G[e.name]
  local pos = Scaled(CurrentPos(o), 1 / FrameScale(f))
  if not pos then return end
  SetPos(e, pos)
  if f then
    if Locked(e) then L.pending[e.name] = pos else Apply(f, pos) end
  end
end

local function Overlay(e)
  local o = L.overlays[e.name]
  if o then return o end
  o = CreateFrame("Frame", "DuetLayout_" .. e.name, UIParent, "BackdropTemplate")
  o:SetFrameStrata("FULLSCREEN_DIALOG")
  o:SetBackdrop(BACKDROP)
  o:SetBackdropColor(0.1, 0.7, 0.2, 0.55)
  o:SetBackdropBorderColor(0.3, 1, 0.3, 1)
  o:SetMovable(true)
  o:SetClampedToScreen(true)
  o:EnableMouse(true)
  o:RegisterForDrag("LeftButton")
  o.label = UI.Text(o, "small", "CENTER")
  o.label:SetPoint("CENTER")
  o.label:SetText(e.label .. (e.secure and "\n|cffaaaaaa(out of combat only)|r" or ""))
  o:SetScript("OnDragStart", function(self)
    if Locked(e) then Print(e.label .. ": secure frame, cannot be moved in combat.") return end
    self:StartMoving()
  end)
  o:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() Commit(e, self) end)
  o:Hide()
  L.overlays[e.name] = o
  return o
end

local function PlaceOverlay(e, o)
  local f = G[e.name]
  local pos = Scaled(GetPos(e) or CurrentPos(f) or e.default, FrameScale(f))
  o:SetSize(SizeOf(e, f))
  Apply(o, pos)
end

local function ShowOverlay(e)
  local f = G[e.name]
  -- hidden plain frames are shown for the duration (secure ones are never forced: the overlay is the placeholder)
  if f and not e.secure and not f:IsShown() then f:Show() L.shownByUs[e.name] = true end
  local o = Overlay(e)
  PlaceOverlay(e, o)
  o:Show()
end

local function ShowBar()
  if not L.bar then
    local b = CreateFrame("Frame", "DuetLayoutBar", UIParent, "BackdropTemplate")
    b:SetSize(330, 54)
    b:SetPoint("TOP", UIParent, "TOP", 0, -60)
    b:SetFrameStrata("FULLSCREEN_DIALOG")
    UI.Skin(b, 0.92, 0.3, 1, 0.3)
    b.text = UI.Text(b, "body", "CENTER")
    b.text:SetPoint("TOP", 0, -8)
    b.text:SetText("Layout mode: drag the green frames")
    b.done = UI.Button(b, "Done", 90, 20, function() UI.Lock() end)
    b.done:SetPoint("BOTTOMLEFT", 40, 8)
    b.reset = UI.Button(b, "Reset all", 90, 20, function() UI.ResetAll() end)
    b.reset:SetPoint("BOTTOMRIGHT", -40, 8)
    L.bar = b
  end
  L.bar:Show()
end

function UI.Unlock()
  if not DB() then return end
  local skipped = {}
  L.active = true
  for _, e in ipairs(UI.movables) do
    if Wanted(e) then
      if Locked(e) then skipped[#skipped + 1] = e.label else ShowOverlay(e) end
    end
  end
  ShowBar()
  Print("Layout mode: drag the green frames, then press Done (or /duet lock).")
  if #skipped > 0 then Print("In combat secure frames cannot be moved, skipped: " .. table.concat(skipped, ", ") .. ". Try again out of combat.") end
end

function UI.Lock()
  if not L.active then Print("Layout mode is not on. /duet unlock starts it.") return end
  L.active = false
  for _, o in pairs(L.overlays) do o:Hide() end
  if L.bar then L.bar:Hide() end
  for name in pairs(L.shownByUs) do
    local f = G[name]
    if f then f:Hide() end
  end
  L.shownByUs = {}
  if ns.MarkDirty then ns.MarkDirty() end
  Print("Layout saved.")
end

function UI.ResetAll()
  local cdb, db = CDB(), DB()
  if not db then return end
  for _, e in ipairs(UI.movables) do
    SetPos(e, nil)
    local f = G[e.name]
    if f then
      if Locked(e) then L.pending[e.name] = "reset" else PlaceDefault(e, f) end
    end
    local o = L.overlays[e.name]
    if o and L.active then PlaceOverlay(e, o) end
  end
  cdb.farmPos, cdb.dungeonPos = nil, nil
  db.minimapAngle = nil
  if ns.Options and ns.Options.UpdateMinimap then ns.Options.UpdateMinimap() end
  Print("All window positions reset." .. (next(L.pending) and " Frames locked by combat move after it ends." or ""))
end

-- secure frames moved or reset during combat are placed when it ends; overlays of secure frames return
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event)
  if event == "PLAYER_REGEN_DISABLED" then
    if L.active then
      for _, e in ipairs(UI.movables) do
        local o = L.overlays[e.name]
        if o and e.secure then o:Hide() end
      end
      Print("Combat: secure frames are locked until it ends.")
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    for name, pos in pairs(L.pending) do
      local e, f = UI.byName[name], G[name]
      if e and f then
        if pos == "reset" then PlaceDefault(e, f) else Apply(f, pos) end
      end
    end
    L.pending = {}
    if L.active then
      for _, e in ipairs(UI.movables) do
        if Wanted(e) and e.secure then ShowOverlay(e) end
      end
    end
  end
end))
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(ev.RegisterEvent, ev, e) end
UI._ev = ev -- for tests

---------------------------------------------------------------------------
-- Help: categories; ns.help entries are { cat = key or label, text = line, class = optional } or plain strings ("Other")
---------------------------------------------------------------------------
UI.CATS = {
  { key = "partner", label = "Partner", desc = "partner window, goals, quests, arrow and map", example = "/duet partner Julcia" },
  { key = "pings", label = "Pings", desc = "calls to your partner", example = "/duet ping wait" },
  { key = "class", label = "Class", desc = "paladin and druid helpers, spec", example = "/duet spec" },
  { key = "healing", label = "Healing", desc = "click-heal frames for Restoration", example = "/duet heal on" },
  { key = "loot", label = "Loot", desc = "what to give your partner, materials, gold", example = "/duet forpartner" },
  { key = "farm", label = "Farm & Route", desc = "camp respawns, profitability, quest route", example = "/duet farm profit" },
  { key = "dungeon", label = "Dungeon", desc = "route and notes inside a dungeon", example = "/duet dungeon" },
  { key = "alts", label = "Alts", desc = "profession cooldowns on your characters", example = "/duet profcd" },
  { key = "professions", label = "Professions", desc = "recipe book: every recipe and where to get it", example = "/duet book" },
  { key = "adventure", label = "Adventure", desc = "map exploration and the Legacy Points panel", example = "/duet legacy" },
  { key = "settings", label = "Settings", desc = "options, move frames, minimap, reset", example = "/duet unlock" },
}
local OTHER = { key = "other", label = "Other", desc = "everything else", example = "/duet help" }

local function Norm(entry)
  if type(entry) == "string" then return { cat = "other", text = entry } end
  return entry
end
local function CatOf(entry)
  local c = tostring(entry.cat or "other"):lower()
  for _, cat in ipairs(UI.CATS) do if c == cat.key or c == cat.label:lower() then return cat end end
  return OTHER
end
local function Lines(cat)
  local out = {}
  for _, raw in ipairs(ns.help) do
    local e = Norm(raw)
    if CatOf(e) == cat and (not e.class or e.class == ns.myClass) then out[#out + 1] = e.text end
  end
  return out
end
local function FindCat(q)
  q = (q or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return nil end
  local all = {}
  for _, c in ipairs(UI.CATS) do all[#all + 1] = c end
  all[#all + 1] = OTHER
  for _, c in ipairs(all) do if q == c.key or q == c.label:lower() then return c end end
  for _, c in ipairs(all) do if c.key:find(q, 1, true) == 1 or c.label:lower():find(q, 1, true) == 1 then return c end end
  if q == "farm" or q == "route" then return all[6] end
end

function UI.Help(rest)
  local cat = FindCat(rest)
  if cat then
    Print("|cffffd100" .. cat.label .. "|r - " .. cat.desc)
    for _, l in ipairs(Lines(cat)) do Print(l) end
    return
  end
  if rest and rest:match("%S") then Print("No help category \"" .. rest .. "\". Categories:") else Print("Duet Forever. /duet help <category>:") end
  for _, c in ipairs(UI.CATS) do
    Print("|cffffd100" .. c.label .. "|r - " .. c.desc .. " (e.g. " .. c.example .. ")")
  end
  if #Lines(OTHER) > 0 then Print("|cffffd100Other|r - /duet help other") end
end

local function H(cat, text, class) table.insert(ns.help, { cat = cat, text = text, class = class }) end
H("partner", "/duet - show/hide the window (drag with the mouse to move)")
H("partner", "/duet partner <Name> - set the partner permanently (empty = automatic)")
H("partner", "/duet goal <text>, /duet goals, /duet done <no>, /duet delete <no> - shared goals")
H("partner", "/duet quests - compare quests with your partner")
H("partner", "/duet mode auto / solo / duet - when to show the partner window")
H("partner", "/duet arrow auto / on / off, /duet map [on/off] - where your partner is")
H("pings", "/duet ping wait / ready / mana / come / pull / innervate / sos")
H("class", "/duet catmana [on/off] - mana bar in cat/bear form", "DRUID")
H("class", "/duet sealtimer [on/off/sound], /duet sealtest - seal timer", "PALADIN")
H("class", "/duet bless - blessing per class, /duet blessbtn - show/hide the button", "PALADIN")
H("settings", "/duet seal, /duet buffs, /duet sound [on/off] - reminders")
H("settings", "/duet solo [on/off] - character profile hints, /duet xpreset - reset XP/h")
H("settings", "/duet unlock - green overlay on every frame, drag them all at once; /duet lock (or Done) ends it")
H("settings", "/duet reset - reset ALL window positions")
H("settings", "/duet help [category] - this help")

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
ns.slash.help = function(rest) UI.Help(rest) end
ns.slash.unlock = function() if L.active then UI.Lock() else UI.Unlock() end end
ns.slash.layout = function() if L.active then UI.Lock() else UI.Unlock() end end
ns.slash.lock = function() UI.Lock() end
ns.slash.reset = function() UI.ResetAll() end
ns.slash.journal = function(rest)
  rest = (rest or ""):lower()
  local map = { camps = "camps", farm = "farm", profit = "farm", route = "route", dungeon = "dungeon" }
  J.Toggle(map[rest])
end
H("farm", "/duet journal [camps/farm/route/dungeon] - the Duet Journal window with all four tabs")

table.insert(ns.onLoad, BuildJournal)
