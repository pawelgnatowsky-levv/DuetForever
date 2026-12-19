-- Duet Forever: options panel (Settings API) + minimap button.
-- Everything goes through the slash commands (SlashCmdList.DUETFOREVER), so a checkbox does exactly what the command does.
local _, ns = ...
if not ns or not ns.handlers then return end

local O = {}
ns.Options = O
local myClass = ns.myClass
O.checks, O.specs = {}, {}

local function DB() return ns.DB() end
local function CDB() return ns.CDB() end
local function Run(cmd) if SlashCmdList and SlashCmdList.DUETFOREVER then SlashCmdList.DUETFOREVER(cmd) end end

-- get = current value as a boolean; cmd = slash command; onoff = command accepts "on"/"off" (else it only toggles)
local function spec(label, class, store, key, default, cmd, onoff)
  local get
  if default then get = function() return store()[key] ~= false end else get = function() return store()[key] and true or false end end
  return { label = label, class = class, get = get, cmd = cmd, onoff = onoff }
end
local SPECS = {
  spec("Seal reminder", nil, DB, "seal", false, "seal", true),
  spec("Buff reminders", nil, DB, "buffs", false, "buffs", true),
  spec("Sounds", nil, DB, "sound", false, "sound", true),
  spec("Character profile hints (solo)", nil, CDB, "solo", false, "solo", true),
  spec("Partner marker on map and minimap", nil, CDB, "mapPin", true, "map", true),
  spec("Rare alerts", nil, DB, "rareAlert", true, "rare", true),
  spec("Elite alerts", nil, DB, "eliteAlert", false, "rare elites", false),
  spec("Alert when a mob hits your partner", nil, DB, "tankAlert", true, "tank alarm", false),
  spec("Tank mode outside dungeons", nil, CDB, "tankMode", false, "tank", true),
  spec("Partner cooldown bar", nil, DB, "cdBar", true, "cd", true),
  spec("Share herbs and ore with partner", nil, DB, "nodePins", true, "nodes", true),
  spec("Alt cooldown notice at login", nil, DB, "profCDNotify", true, "profcd notify", true),
  spec("Tooltip hints (loot, materials, drops)", nil, DB, "lootTips", true, "loot", true),
  spec("Exploration overlay on the world map", nil, CDB, "exploreOverlay", true, "explore", true),
  spec("Camp markers on the map", nil, CDB, "campPins", true, "farm pins", false),
  spec("Seal timer", "PALADIN", CDB, "sealTimer", true, "sealtimer", true),
  spec("Seal sounds (5 s warning, no seal on target)", "PALADIN", CDB, "sealSound", false, "sealtimer sound", false),
  spec("Blessing button", "PALADIN", CDB, "blessBtn", true, "blessbtn", false),
  spec("Game ping buttons (no addon needed)", nil, DB, "gamePings", true, "gamepings", true),
  spec("Cat/bear form mana bar", "DRUID", CDB, "catMana", true, "catmana", true),
  spec("Lock heal frames", "DRUID", DB, "healLock", false, "heal lock", true),
}

-- Set an option to the wanted value through the slash command (no-op when it already matches)
function O.Set(s, want)
  want = not not want
  if s.get() == want then return end
  if s.onoff then Run(s.cmd .. (want and " on" or " off")) else Run(s.cmd) end
end

local modeBtns, arrowBtns, healBtns = {}, {}, {}
function O.Refresh()
  if not ns.DB() or not ns.CDB() then return end
  for _, s in ipairs(O.specs) do if s.cb then s.cb:SetChecked(s.get()) end end
  local mode, arrow = CDB().mode or "auto", CDB().arrow or "auto"
  for v, b in pairs(modeBtns) do if v == mode then b:Disable() else b:Enable() end end
  for v, b in pairs(arrowBtns) do if v == arrow then b:Disable() else b:Enable() end end
  local heal = ns.Heal and ns.Heal.Mode() or "auto"
  for v, b in pairs(healBtns) do if v == heal then b:Disable() else b:Enable() end end
end

local function Label(parent, text, template, x, y)
  local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  fs:SetText(text)
  return fs
end

local function ChoiceRow(parent, y, title, values, store, cmd)
  Label(parent, title, "GameFontNormal", 16, y)
  for i, v in ipairs(values) do
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(70, 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", 120 + (i - 1) * 76, y + 4)
    b:SetText(v)
    b:SetScript("OnClick", ns.Safe(function() Run(cmd .. " " .. v) O.Refresh() end))
    store[v] = b
  end
end

local function BuildPanel()
  local panel = CreateFrame("Frame", "DuetOptionsPanel", UIParent)
  panel.name = "Duet Forever"
  O.panel = panel
  Label(panel, "Duet Forever", "GameFontNormalLarge", 16, -16)
  Label(panel, "Reminders, alerts and displays. Each checkbox does the same as its slash command.", "GameFontHighlightSmall", 16, -40)
  local col, row = 0, 0
  for _, s in ipairs(SPECS) do
    if not s.class or s.class == myClass then
      local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
      cb:SetPoint("TOPLEFT", panel, "TOPLEFT", 16 + col * 300, -64 - row * 28)
      local fs = cb.text or (cb.GetName and cb:GetName() and _G[cb:GetName() .. "Text"]) or cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
      if fs and fs.SetText then
        if not cb.text then fs:SetPoint("LEFT", cb, "RIGHT", 2, 1) end
        fs:SetText(s.label)
      end
      cb:SetScript("OnClick", ns.Safe(function(self)
        local want = self:GetChecked()
        O.Set(s, want)
        O.Refresh()
      end))
      s.cb = cb
      O.checks[s.cmd] = cb
      O.specs[#O.specs + 1] = s
      col = col + 1
      if col == 2 then col, row = 0, row + 1 end
    end
  end
  if col == 1 then row = row + 1 end
  local y = -64 - row * 28 - 12
  ChoiceRow(panel, y, "Window mode", { "auto", "solo", "duet" }, modeBtns, "mode")
  ChoiceRow(panel, y - 32, "Arrow to partner", { "auto", "on", "off" }, arrowBtns, "arrow")
  local ly = y - 72
  if myClass == "DRUID" then
    ChoiceRow(panel, y - 64, "Heal frames", { "auto", "on", "off" }, healBtns, "heal")
    Label(panel, "Heal frame size", "GameFontNormal", 16, y - 96)
    for i, v in ipairs({ "down", "up" }) do
      local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
      b:SetSize(70, 22)
      b:SetPoint("TOPLEFT", panel, "TOPLEFT", 120 + (i - 1) * 76, y - 92)
      b:SetText(v == "up" and "+" or "-")
      b:SetScript("OnClick", ns.Safe(function() Run("heal scale " .. v) end))
    end
    ly = y - 128
  end
  Label(panel, "Minimap button: /duet minimap.   Commands: /duet help", "GameFontHighlightSmall", 16, ly)
  -- layout mode: green overlay on every Duet frame (UI.lua)
  Label(panel, "Window positions", "GameFontNormal", 16, ly - 30)
  local mv = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  mv:SetSize(110, 22)
  mv:SetPoint("TOPLEFT", panel, "TOPLEFT", 120, ly - 26)
  mv:SetText("Move frames")
  mv:SetScript("OnClick", ns.Safe(function()
    if ns.UI and ns.UI.IsLayout() then Run("lock") return end
    Run("unlock")
    if ns.UI and ns.UI.IsLayout() and SettingsPanel and not InCombatLockdown() then
      if HideUIPanel then pcall(HideUIPanel, SettingsPanel) elseif SettingsPanel.Hide then pcall(SettingsPanel.Hide, SettingsPanel) end
    end
  end))
  O.moveBtn = mv
  local bk = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  bk:SetSize(130, 22)
  bk:SetPoint("TOPLEFT", panel, "TOPLEFT", 240, ly - 26)
  bk:SetText("Open recipe book")
  bk:SetScript("OnClick", ns.Safe(function()
    Run("book")
    if ns.Book and ns.Book.frame and ns.Book.frame:IsShown() and SettingsPanel and not InCombatLockdown() then
      if HideUIPanel then pcall(HideUIPanel, SettingsPanel) elseif SettingsPanel.Hide then pcall(SettingsPanel.Hide, SettingsPanel) end
    end
  end))
  O.bookBtn = bk
  local lg = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  lg:SetSize(130, 22)
  lg:SetPoint("TOPLEFT", panel, "TOPLEFT", 380, ly - 26)
  lg:SetText("Open legacy panel")
  lg:SetScript("OnClick", ns.Safe(function()
    Run("legacy")
    if ns.Legacy and ns.Legacy.frame and ns.Legacy.frame:IsShown() and SettingsPanel and not InCombatLockdown() then
      if HideUIPanel then pcall(HideUIPanel, SettingsPanel) elseif SettingsPanel.Hide then pcall(SettingsPanel.Hide, SettingsPanel) end
    end
  end))
  O.legacyBtn = lg
  panel:SetScript("OnShow", ns.Safe(O.Refresh))
  panel.refresh = O.Refresh
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local cat = Settings.RegisterCanvasLayoutCategory(panel, "Duet Forever")
    Settings.RegisterAddOnCategory(cat)
    O.category = cat
    O.categoryID = (cat.GetID and cat:GetID()) or cat.ID
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
  O.Refresh()
end

function O.Open()
  if Settings and Settings.OpenToCategory and O.categoryID then
    Settings.OpenToCategory(O.categoryID)
  elseif InterfaceOptionsFrame_OpenToCategory and O.panel then
    InterfaceOptionsFrame_OpenToCategory(O.panel)
    InterfaceOptionsFrame_OpenToCategory(O.panel) -- known quirk: the first call may only open the window
  else
    ns.Print("The options panel is not available.")
  end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------
local mb
local function PlaceButton()
  if not mb or not Minimap then return end
  local a = math.rad((DB() and DB().minimapAngle) or 215)
  local r = (Minimap:GetWidth() or 140) / 2 + 5
  mb:ClearAllPoints()
  mb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
function O.UpdateMinimap()
  if not mb then return end
  mb:SetShown(not (DB() and DB().minimapHide))
  PlaceButton()
end

local function BuildMinimapButton()
  if not Minimap then return end
  mb = CreateFrame("Button", "DuetMinimapButton", Minimap)
  O.minimap = mb
  mb:SetSize(31, 31)
  mb:SetFrameStrata("MEDIUM")
  mb:SetFrameLevel(8)
  mb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mb:RegisterForDrag("LeftButton")
  local icon = mb:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", mb, "CENTER", 0, 0)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
  local border = mb:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT", mb, "TOPLEFT", 0, 0)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  mb:SetScript("OnClick", ns.Safe(function(_, btn)
    if btn == "RightButton" then O.Open()
    elseif IsShiftKeyDown() then Run("journal")
    else Run("") end
  end))
  mb:SetScript("OnEnter", ns.Safe(function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Duet Forever")
    GameTooltip:AddLine("Left click: show/hide the partner panel", 1, 1, 1)
    GameTooltip:AddLine("Right click: options", 1, 1, 1)
    GameTooltip:AddLine("Shift + click: Duet Journal (camps, farm, route, dungeon)", 1, 1, 1)
    GameTooltip:AddLine("Drag: move around the minimap", 0.7, 0.7, 0.7)
    local rdy = ns.ProfCD and ns.ProfCD.ReadyText and ns.ProfCD.ReadyText()
    if rdy then GameTooltip:AddLine("Ready on alts: " .. rdy, 0.25, 1, 0.25, true) end
    GameTooltip:Show()
  end))
  mb:SetScript("OnLeave", ns.Safe(function() GameTooltip:Hide() end))
  mb:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", ns.Safe(function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local s = Minimap:GetEffectiveScale()
      if not mx or not cx or not s or s == 0 then return end
      DB().minimapAngle = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
      PlaceButton()
    end))
  end)
  mb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  O.UpdateMinimap()
end

ns.slash.options = function() O.Open() end
ns.slash.minimap = function()
  DB().minimapHide = not DB().minimapHide
  O.UpdateMinimap()
  ns.Print("Minimap button: " .. (DB().minimapHide and "hidden" or "shown"))
end
table.insert(ns.help, { cat = "settings", text = "/duet options - settings panel, /duet minimap - show/hide the minimap button" })

table.insert(ns.onLoad, function()
  BuildPanel()
  BuildMinimapButton()
end)
