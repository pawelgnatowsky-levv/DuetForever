-- Duet Forever: a small bar of buttons that use the game's built-in ping system
-- (/ping attack, warning, onmyway, assist on your target). Everyone in the group sees them, no addon needed.
-- The buttons are secure (protected), so they live on their own bar (not on the partner panel):
-- that keeps the panel free to resize and move in combat. Created, shown and moved only out of combat.
local _, ns = ...
if not ns or not ns.handlers then return end

local G = {}
ns.GamePings = G
local BTNS = {
  { "Attack", "attack" }, { "Warn", "warning" }, { "OMW", "onmyway" }, { "Assist", "assist" },
}
local buttons = {}
local duetNow, pending, createPending = false, false, false

local function DB() return ns.DB() end

function G.Supported()
  return (C_Ping ~= nil) or (SlashCmdList ~= nil and SlashCmdList.PING ~= nil) or (SLASH_PING1 ~= nil)
end
function G.Wanted()
  local db = DB()
  return #buttons > 0 and db ~= nil and db.gamePings ~= false
end

-- show/hide now, or after combat (secure frames cannot change in combat)
function G.Apply()
  if InCombatLockdown() then pending = true return end
  pending = false
  if G.bar then G.bar:SetShown(G.Wanted() and duetNow and DB().shown ~= false) end
end
function G.Update(duet)
  duetNow = duet and true or false
  if #buttons > 0 then G.Apply() end
end

local function Create()
  if #buttons > 0 or not G.Supported() then return end
  if InCombatLockdown() then createPending = true return end
  createPending = false
  local bar = CreateFrame("Frame", "DuetGamePingBar", UIParent)
  G.bar = bar
  bar:SetSize(10, 22)
  bar:SetMovable(true)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    DB().gamePingPos = { p, rp, x, y }
  end)
  local pos = DB().gamePingPos
  if pos then bar:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    -- default: just under the partner panel, but anchored to UIParent (anchoring a secure bar to the
    -- panel would make the panel protected in combat)
    local F = ns.Frame
    local l, b = F.GetLeft and F:GetLeft(), F.GetBottom and F:GetBottom()
    if type(l) == "number" and type(b) == "number" then bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, b - 2)
    else bar:SetPoint("TOP", UIParent, "CENTER", 0, -160) end
  end
  local prev, rowWidth = nil, 14
  for _, b in ipairs(BTNS) do
    local btn = CreateFrame("Button", "DuetGamePing" .. b[2], bar, "UIPanelButtonTemplate,SecureActionButtonTemplate")
    btn:SetText(b[1])
    local fs = btn:GetFontString()
    if fs and fs.SetFontObject then fs:SetFontObject("GameFontHighlightSmall") end
    local w = math.max(38, math.ceil(((fs and fs:GetStringWidth()) or 30) + 14))
    btn:SetSize(w, 18)
    if prev then btn:SetPoint("LEFT", prev, "RIGHT", 2, 0) else btn:SetPoint("LEFT", bar, "LEFT", 12, 0) end
    btn:RegisterForClicks("AnyUp", "AnyDown")
    btn:SetAttribute("useOnKeyDown", false)
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "/ping [@target,exists] " .. b[2])
    btn:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Game ping: " .. b[1])
      GameTooltip:AddLine("Game ping on your target - everyone sees it, no addon needed. Drag the bar's left edge to move it.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[#buttons + 1] = btn
    prev, rowWidth = btn, rowWidth + w + 2
  end
  bar:SetWidth(rowWidth + 4)
  G.Apply()
  if ns.MarkDirty then ns.MarkDirty() end
end
G.buttons = buttons

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", ns.Safe(function()
  if createPending then Create() end
  if pending then G.Apply() end
end))

table.insert(ns.onLoad, function()
  if DB() and DB().gamePings == nil then DB().gamePings = true end
  Create()
end)

ns.slash.gamepings = function(rest)
  local db = DB()
  if rest == "on" then db.gamePings = true elseif rest == "off" then db.gamePings = false else db.gamePings = db.gamePings == false end
  if not G.Supported() then ns.Print("This client has no built-in ping command; the game ping row is unavailable.") return end
  ns.Print("Game ping buttons: " .. (db.gamePings ~= false and "on" or "off") .. (InCombatLockdown() and " (applies after combat)" or ""))
  G.Apply()
  if ns.MarkDirty then ns.MarkDirty() end
end
table.insert(ns.help, { cat = "pings", text = "/duet gamepings [on/off] - row of built-in game ping buttons (Attack, Warn, OMW, Assist)" })
