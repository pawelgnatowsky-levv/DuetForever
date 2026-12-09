-- Duet Forever: dungeon navigation for levels 35-50 (tank)
-- The game gives no position inside instances, so we infer the route stage from what is visible:
-- killed bosses (ENCOUNTER_END / BOSS_KILL / target death), subzone name (GetSubZoneText),
-- plus "Next" / "Back" buttons. Dungeons without a ready route (e.g. new ones in Forever)
-- are RECORDED the first time, and on the next visit the addon guides along the recorded route.
local _, ns = ...
if not ns or not ns.handlers then return end

local Dg = {}
ns.Dungeon = Dg
local Print, IsSecret = ns.Print, ns.IsSecret

---------------------------------------------------------------------------
-- Routes (instanceID from GetInstanceInfo). Steps: boss = boss name, hint = tip.
-- Tips are generic (from memory of the classic dungeons): any step can be amended
-- with /duet dungeon note <text>, and the note is also sent to the partner.
---------------------------------------------------------------------------
local ROUTES = {
  [189] = { -- Scarlet Monastery (four wings: choose with /duet dungeon wing)
    name = "Scarlet Monastery",
    wings = {
      library = { name = "Library (33-40)", steps = {
        { hint = "From the entrance straight through the Chapel Gardens, pull 2-3 mobs at a time." },
        { boss = "Houndmaster Loksey", hint = "Huntsman's Cloister: Loksey with his dogs. Pick up the dogs first." },
        { hint = "On through the Gallery of Treasures. Big groups, pull them back to the corner." },
        { boss = "Arcanist Doan", hint = "Athenaeum. Doan casts Detonation: run away from him at 50% HP." },
      } },
      armory = { name = "Armory (35-43)", steps = {
        { hint = "Training Grounds: lots of patrols, wait for them to pass." },
        { hint = "Footman's / Crusader's Armory. Each hall is 2-3 pulls." },
        { boss = "Herod", hint = "Hall of Champions: Herod uses Whirlwind, step out of melee while it spins. After he dies a wave of trainees comes: hold the doorway." },
      } },
      cathedral = { name = "Cathedral (37-45)", steps = {
        { hint = "Garden outside the cathedral: pull patrols one by one, do not rush up the stairs." },
        { hint = "Cathedral: clear the pews on both sides before approaching the altar." },
        { boss = "Scarlet Commander Mograine", hint = "Mograine stands in the middle. Whitemane arrives after he dies." },
        { boss = "High Inquisitor Whitemane", hint = "Whitemane resurrects Mograine: tank both, kill Whitemane." },
      } },
      graveyard = { name = "Graveyard (28-38)", steps = {
        { boss = "Interrogator Vishas", hint = "Straight down the graveyard corridor." },
        { boss = "Bloodmage Thalnos", hint = "At the end of the crypt." },
      } },
    },
  },
  [129] = { name = "Razorfen Downs (35-44)", steps = {
    { hint = "Down the thorny path from the entrance. Pull carefully, the mobs cast diseases." },
    { boss = "Tuten'kash", hint = "Gong: after striking it, waves of spiders come, then Tuten'kash. Hold position at the gong." },
    { boss = "Mordresh Fire Eye", hint = "Spiral path down. Mordresh is a caster: interrupt his spells or pull him around a corner (LoS)." },
    { boss = "Glutton", hint = "Onward down the corridor. Glutton heals at 15%: finish him quickly." },
    { boss = "Amnennar the Coldbringer", hint = "At the very end, upward. Frost Nova and adds at 50%: the tank picks up the adds." },
  } },
  [70] = { name = "Uldaman (37-47)", steps = {
    { boss = "Revelosh", hint = "Before the entrance (cave in the Badlands). Interrupt Chain Lightning." },
    { boss = "Baelog", hint = "The Lost Dwarves: three at once, gather them in one spot." },
    { hint = "On down the corridor to the hall of statues. Before Ironaya, open the platform door (Shaft of Shadows)." },
    { boss = "Ironaya", hint = "Ironaya: Knockaway, stand with your back to the wall." },
    { boss = "Obsidian Sentinel", hint = "Sentinel splits off copies every 20% HP: kill the copies right away." },
    { boss = "Ancient Stone Keeper", hint = "Keeper leaves Sand Storms: move out of them." },
    { boss = "Galgann Firehammer", hint = "Galgann uses Fire Nova: melee steps away while he casts." },
    { boss = "Grimlok", hint = "Grimlok + basilisks. Basilisks first." },
    { boss = "Archaedas", hint = "Khaz'mul chamber: Archaedas wakes the guardians. Kill the smaller statues first or keep them away from the healer." },
  } },
  [209] = { name = "Zul'Farrak (40-50)", steps = {
    { boss = "Antu'sul", hint = "Left of the entrance, up to Sul'lithuz. Antu'sul summons basilisks: pick them up." },
    { boss = "Theka the Martyr", hint = "Temple to the right. Theka turns into a beetle (physical immunity): use magic then." },
    { boss = "Witch Doctor Zum'rah", hint = "Graveyard: zombies rise from the graves. Pull Zum'rah to the stairs." },
    { boss = "Nekrum Gutchewer", hint = "Stairs (Pyramid event): free the prisoners, then waves of trolls come. Hold the top of the stairs." },
    { boss = "Hydromancer Velratha", hint = "Pool in the west. Gahz'rilla only with the Mallet of Zul'Farrak." },
    { boss = "Chief Ukorz Sandscalp", hint = "On top of the pyramid, with Ruuzlu. Ukorz uses Cleave: face him away from the group." },
  } },
  [349] = { name = "Maraudon (41-50)", steps = {
    { hint = "Pick a wing: purple (left) or orange (right). The inner part is behind both." },
    { boss = "Noxxion", hint = "Purple wing: Noxxion splits into small slimes, pick them up." },
    { boss = "Razorlash", hint = "Orange wing: Razorlash on the path, Cleave." },
    { boss = "Lord Vyletongue", hint = "End of the purple wing. He runs and blinks: keep him against the wall." },
    { boss = "Tinkerer Gizlock", hint = "Inner Maraudon: Gizlock throws bombs, spread out." },
    { boss = "Celebras the Cursed", hint = "Celebras' hall: Wrath + Entangling Roots." },
    { boss = "Landslide", hint = "Landslide: Knockaway, stand by the wall." },
    { boss = "Rotgrip", hint = "In the lake: Rotgrip stays in the water, pull him to the shore." },
    { boss = "Princess Theradras", hint = "Final boss: Knockback and Dust Field. Tank with back to the wall." },
  } },
  [109] = { name = "Sunken Temple (46-54)", steps = {
    { hint = "The statue circle on the upper floor opens Atal'alarion (optional)." },
    { boss = "Jammal'an the Prophet", hint = "Middle platform, after the trolls on the balconies." },
    { boss = "Morphaz", hint = "Dragons below: Morphaz, then Hazzas." },
    { boss = "Shade of Eranikus", hint = "Eranikus: Deep Slumber. Last boss of this route." },
  } },
}

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local cur = { id = nil, route = nil, step = 1, recording = false, rec = nil }

local function InstanceID()
  if not GetInstanceInfo then return nil end
  local name, itype, _, _, _, _, _, id = GetInstanceInfo()
  if itype ~= "party" then return nil end
  return id, name
end

local function DungeonDB()
  local db = ns.DB()
  if not db then return nil end
  db.routes = db.routes or {}   -- recorded routes: [instanceID] = { name, steps = {...} }
  db.notes = db.notes or {}     -- notes: ["id:step"] = text
  return db
end

local function StepsOf(route, wing)
  if not route then return nil end
  if route.wings then
    local w = route.wings[wing or "library"] or route.wings.library
    return w.steps, w.name
  end
  return route.steps, route.name
end

function Dg.Current()
  if not cur.route then return nil end
  local steps, name = StepsOf(cur.route, cur.wing)
  return steps, name
end

---------------------------------------------------------------------------
-- Progress: bosses and subzones
---------------------------------------------------------------------------
local function NormBoss(s) return s and tostring(s):lower():gsub("[^%a]", "") or "" end

local function Advance(to, why)
  local steps = Dg.Current()
  if not steps then return end
  to = math.max(1, math.min(to, #steps + 1))
  if to == cur.step then return end
  cur.step = to
  if to > #steps then
    ns.BigText("|cff40ff40End of the dungeon route!|r")
  else
    local s = steps[to]
    ns.BigText("|cffffd100Next: " .. (s.boss or s.sub or "next pull") .. "|r")
  end
  if why and IsInGroup() then ns.Enqueue("DS^" .. cur.id .. "^" .. cur.step) end
  Dg.Refresh()
end

local function OnBossDown(bossName)
  if not bossName or IsSecret(bossName) then return end
  -- recording: every boss is a new step
  if cur.recording and cur.rec and #cur.rec.steps < 50 then
    table.insert(cur.rec.steps, { boss = bossName, sub = GetSubZoneText and GetSubZoneText() or nil, hint = "" })
  end
  local steps = Dg.Current()
  if not steps then return end
  local key = NormBoss(bossName)
  for i, s in ipairs(steps) do
    if s.boss and key ~= "" and (NormBoss(s.boss):find(key, 1, true) or key:find(NormBoss(s.boss), 1, true)) then
      if i >= cur.step then Advance(i + 1, true) end
      return
    end
  end
end

local lastSub
local function OnSubZone()
  local sub = GetSubZoneText and GetSubZoneText()
  if IsSecret(sub) or not sub or sub == "" or sub == lastSub then return end
  lastSub = sub
  if cur.recording and cur.rec then
    local last = cur.rec.steps[#cur.rec.steps]
    if (not last or last.sub ~= sub) and #cur.rec.steps < 50 then table.insert(cur.rec.steps, { sub = sub, hint = "Entering: " .. sub }) end
  end
  local steps = Dg.Current()
  if not steps then return end
  for i = cur.step, #steps do
    if steps[i].sub and steps[i].sub == sub then Advance(i, true) return end
  end
end

---------------------------------------------------------------------------
-- Entering / leaving a dungeon
---------------------------------------------------------------------------
local function Enter()
  local id, name = InstanceID()
  local db = DungeonDB()
  if not id then
    if cur.recording and cur.rec and #cur.rec.steps > 0 then
      db.routes[cur.id] = cur.rec
      Print("Saved the dungeon route " .. (cur.rec.name or "?") .. " (" .. #cur.rec.steps .. " steps). I will guide you next time.")
    end
    cur = { step = 1 }
    Dg.Refresh()
    return
  end
  if cur.id == id then return end
  cur = { id = id, step = 1 }
  cur.route = ROUTES[id] or db.routes[id]
  local cdb = ns.CDB()
  cur.wing = cdb.smWing
  if not cur.route then
    cur.recording = true
    cur.rec = { name = name, steps = {} }
    Print("I do not know the route for " .. (name or "this dungeon") .. ". Recording bosses and subzones in order. Notes: /duet dungeon note <text>")
  else
    local _, rname = StepsOf(cur.route, cur.wing)
    Print("Dungeon route: " .. (rname or name) .. ". Panel: /duet dungeon")
  end
  lastSub = nil
  Dg.Refresh()
end

ns.handlers.DS = function(a)
  local id, step = ns.NumIn(a[2], 1, 1e7), ns.NumIn(a[3], 1, 50)
  if id and step and id == cur.id and step ~= cur.step then
    cur.step = step
    Dg.Refresh()
  end
end
ns.handlers.DN = function(a)
  local key, text = a[2], ns.Utf8Cut(a[3] or "", 180)
  local db = DungeonDB()
  if not key or not db then return end
  -- only notes for the dungeon we are in, for a sane step: a peer must not grow DB.notes without bound
  local id, step = key:match("^(%d+):%a*:(%d+)$")
  if not id or tonumber(id) ~= cur.id or tonumber(step) > 50 then return end
  db.notes[key] = text ~= "" and text or nil
  Dg.Refresh()
end

---------------------------------------------------------------------------
-- Dungeon panel (same style as the Duet panel)
---------------------------------------------------------------------------
local P
local function CreatePanel()
  P = CreateFrame("Frame", "DuetDungeonPanel", UIParent, "BackdropTemplate")
  P:SetSize(290, 150)
  local cdb = ns.CDB()
  if cdb.dungeonPos then P:SetPoint(cdb.dungeonPos[1], UIParent, cdb.dungeonPos[2], cdb.dungeonPos[3], cdb.dungeonPos[4])
  else P:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -200) end
  P:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                  tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  P:SetBackdropColor(0.03, 0.03, 0.05, 0.88)
  P:SetBackdropBorderColor(1, 0.82, 0.2, 0.8)
  P:SetMovable(true)
  P:EnableMouse(true)
  P:RegisterForDrag("LeftButton")
  P:SetScript("OnDragStart", P.StartMoving)
  P:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rel, x, y = self:GetPoint()
    ns.CDB().dungeonPos = { p, rel, x, y }
  end)
  P.title = P:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  P.title:SetPoint("TOPLEFT", 10, -8)
  P.progress = CreateFrame("StatusBar", nil, P)
  P.progress:SetPoint("TOPLEFT", 10, -26)
  P.progress:SetPoint("RIGHT", -10, 0)
  P.progress:SetHeight(6)
  P.progress:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  P.progress:SetStatusBarColor(1, 0.82, 0.2)
  local bg = P.progress:CreateTexture(nil, "BACKGROUND") bg:SetAllPoints() bg:SetColorTexture(0, 0, 0, 0.6)
  P.now = P:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  P.now:SetPoint("TOPLEFT", 10, -38)
  P.now:SetPoint("RIGHT", -10, 0)
  P.now:SetJustifyH("LEFT")
  P.hint = P:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  P.hint:SetPoint("TOPLEFT", P.now, "BOTTOMLEFT", 0, -4)
  P.hint:SetPoint("RIGHT", -10, 0)
  P.hint:SetJustifyH("LEFT")
  P.nextLine = P:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  P.nextLine:SetPoint("TOPLEFT", P.hint, "BOTTOMLEFT", 0, -6)
  P.nextLine:SetPoint("RIGHT", -10, 0)
  P.nextLine:SetJustifyH("LEFT")
  local function Btn(label, x, fn)
    local b = CreateFrame("Button", nil, P, "UIPanelButtonTemplate")
    b:SetText(label)
    b:GetFontString():SetFontObject("GameFontHighlightSmall")
    b:SetSize(math.max(50, (b:GetFontString():GetStringWidth() or 40) + 16), 20)
    b:SetPoint("BOTTOMLEFT", x, 8)
    b:SetScript("OnClick", fn)
    return b
  end
  P.back = Btn("Back", 8, function() Advance(cur.step - 1, true) end)
  P.fwd = Btn("Next", 70, function() Advance(cur.step + 1, true) end)
  P.rec = P:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  P.rec:SetPoint("BOTTOMRIGHT", -10, 12)
  P:Hide()
end

function Dg.Refresh()
  if not P then return end
  local cdb = ns.CDB()
  if not cur.id or cdb.dungeonPanel == false then P:Hide() return end
  P:Show()
  local db = DungeonDB()
  local steps, name = Dg.Current()
  if cur.recording then
    local n = cur.rec and #cur.rec.steps or 0
    P.title:SetText("|cffffd100" .. ((cur.rec and cur.rec.name) or "Dungeon") .. "|r")
    P.progress:SetMinMaxValues(0, 1) P.progress:SetValue(0)
    P.now:SetText("Recording route")
    P.hint:SetText("Saving bosses and subzones in order (" .. n .. "). The route is ready once you leave the dungeon.")
    P.nextLine:SetText("Step note: /duet dungeon note <text>")
    P.rec:SetText("|cffff4040REC|r")
    P:SetHeight(150)
    return
  end
  P.rec:SetText("")
  local total = steps and #steps or 0
  P.title:SetText("|cffffd100" .. (name or "Dungeon") .. "|r  |cff888888step " .. math.min(cur.step, total) .. "/" .. total .. "|r")
  P.progress:SetMinMaxValues(0, math.max(total, 1))
  P.progress:SetValue(cur.step - 1)
  local s = steps and steps[cur.step]
  if not s then
    P.now:SetText("|cff40ff40Route finished|r")
    P.hint:SetText("All bosses on the route defeated.")
    P.nextLine:SetText("")
  else
    P.now:SetText(s.boss and ("Boss: " .. s.boss) or (s.sub and ("Go to: " .. s.sub)) or "Next pulls")
    local note = db.notes[cur.id .. ":" .. (cur.wing or "") .. ":" .. cur.step]
    P.hint:SetText((s.hint or "") .. (note and ("\n|cff66ccffNote: " .. note .. "|r") or ""))
    local n = steps[cur.step + 1]
    P.nextLine:SetText(n and ("Then: " .. (n.boss or n.sub or "more pulls")) or "Then: end of route")
  end
  local h = 70 + (P.now:GetStringHeight() or 16) + (P.hint:GetStringHeight() or 30) + (P.nextLine:GetStringHeight() or 12)
  P:SetHeight(math.max(140, h))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local wasDead
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", ns.Safe(function(_, event, ...)
  if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    C_Timer.After(1, Enter)
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    OnSubZone()
  elseif event == "ENCOUNTER_END" then
    local _, name, _, _, success = ...
    if success == 1 or success == true then OnBossDown(name) end
  elseif event == "BOSS_KILL" then
    local _, name = ...
    OnBossDown(name)
  end
end))
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
                     "ENCOUNTER_END", "BOSS_KILL" }) do pcall(ev.RegisterEvent, ev, e) end

-- target death: fallback boss detection (when ENCOUNTER_END never arrives)
local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", ns.Safe(function(_, dt)
  acc = acc + dt
  if acc < 0.3 or not cur.id then return end
  acc = 0
  if ns.Flag(UnitExists, "target") then
    local dead = ns.Flag(UnitIsDead, "target")
    if dead and not wasDead then
      local okC, cls = pcall(UnitClassification, "target")
      local name = UnitName("target")
      if okC and not IsSecret(cls) and (cls == "elite" or cls == "worldboss" or cls == "rareelite") and not IsSecret(name) then
        local steps = Dg.Current()
        if steps then
          for i, s in ipairs(steps) do if s.boss and NormBoss(s.boss) == NormBoss(name) and i >= cur.step then OnBossDown(name) break end end
        end
      end
    end
    wasDead = dead
  end
end))

table.insert(ns.onLoad, function()
  DungeonDB()
  CreatePanel()
end)

ns.slash.dungeon = function(rest)
  local cdb = ns.CDB()
  local cmd, arg = (rest or ""):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "dalej" then cmd = "next" elseif cmd == "wstecz" then cmd = "back" elseif cmd == "skrzydlo" then cmd = "wing"
  elseif cmd == "notatka" then cmd = "note" elseif cmd == "lista" then cmd = "list" elseif cmd == "nagraj" then cmd = "record" end
  if cmd == "next" then Advance(cur.step + 1, true)
  elseif cmd == "back" then Advance(cur.step - 1, true)
  elseif cmd == "wing" then
    local w = arg:lower()
    local map = { library = "library", armory = "armory", cathedral = "cathedral", graveyard = "graveyard" }
    if map[w] then cdb.smWing = map[w] cur.wing = map[w] cur.step = 1 Print("Scarlet Monastery wing: " .. map[w]) Dg.Refresh()
    else Print("Wings: library, armory, cathedral, graveyard") end
  elseif cmd == "note" then
    if not cur.id then Print("Notes only work inside a dungeon.") return end
    local key = cur.id .. ":" .. (cur.wing or "") .. ":" .. cur.step
    local db = DungeonDB()
    db.notes[key] = ns.Utf8Cut(ns.Clean(arg), 180)
    if cur.recording and cur.rec then
      local last = cur.rec.steps[#cur.rec.steps]
      if last then last.hint = db.notes[key] end
    end
    if IsInGroup() then ns.Enqueue("DN^" .. key .. "^" .. db.notes[key]) end
    Print("Note saved for step " .. cur.step)
    Dg.Refresh()
  elseif cmd == "list" then
    for id, r in pairs(ROUTES) do Print(id .. ": " .. (r.name or "?")) end
    for id, r in pairs(DungeonDB().routes) do Print(id .. ": " .. (r.name or "?") .. " (recorded)") end
  elseif cmd == "record" then
    if not cur.id then Print("Enter a dungeon first.") return end
    cur.recording = true cur.rec = { name = select(2, InstanceID()), steps = {} } cur.route = nil
    Print("Re-recording the route of this dungeon.") Dg.Refresh()
  else
    cdb.dungeonPanel = cdb.dungeonPanel == false
    Print("Dungeon panel: " .. (cdb.dungeonPanel ~= false and "on" or "off"))
    Dg.Refresh()
  end
end
ns.slash.loch = ns.slash.dungeon
table.insert(ns.help, "/duet dungeon [next/back/wing/note/record/list] - route through a dungeon (tank)")

-- for tests
Dg._cur = function() return cur end
Dg._enter = Enter
Dg._bossDown = OnBossDown
Dg._sub = OnSubZone
