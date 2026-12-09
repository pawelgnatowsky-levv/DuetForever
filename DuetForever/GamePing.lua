-- Duet Forever: second row of buttons on the partner panel that use the game's built-in ping system
-- (/ping attack, warning, onmyway, assist on your target). Everyone in the group sees them, no addon needed.
-- The buttons are secure (protected): they are created out of combat and shown/hidden only out of combat.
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
  local show = G.Wanted() and duetNow
  for _, b in ipairs(buttons) do b:SetShown(show) end
end
function G.Update(duet)
  duetNow = duet and true or false
  if #buttons > 0 then G.Apply() end
end

local function Create()
  if #buttons > 0 or not G.Supported() then return end
  if InCombatLockdown() then createPending = true return end
  createPending = false
  local F = ns.Frame
  local prev, rowWidth = nil, 8
  for _, b in ipairs(BTNS) do
    local btn = CreateFrame("Button", "DuetGamePing" .. b[2], F, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    btn:SetText(b[1])
    local fs = btn:GetFontString()
    if fs and fs.SetFontObject then fs:SetFontObject("GameFontHighlightSmall") end
    local w = math.max(38, math.ceil(((fs and fs:GetStringWidth()) or 30) + 14))
    btn:SetSize(w, 18)
    if prev then btn:SetPoint("LEFT", prev, "RIGHT", 2, 0) else btn:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 8, 29) end
    btn:RegisterForClicks("AnyUp", "AnyDown")
    btn:SetAttribute("useOnKeyDown", false)
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "/ping [@target,exists] " .. b[2])
    btn:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Game ping: " .. b[1])
      GameTooltip:AddLine("Game ping on your target - everyone sees it, no addon needed.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[#buttons + 1] = btn
    prev, rowWidth = btn, rowWidth + w + 2
  end
  local cur = F:GetWidth()
  if type(cur) ~= "number" or cur < rowWidth + 6 then F:SetWidth(rowWidth + 6) end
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
table.insert(ns.help, "/duet gamepings [on/off] - row of built-in game ping buttons (Attack, Warn, OMW, Assist)")
