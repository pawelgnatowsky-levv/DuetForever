-- Duet Forever: nawigacja w lochach 35-50 dla tanka
-- Gra nie podaje pozycji w instancjach, wiec etap trasy ustalamy z tego, co widac:
-- zabici bossowie (ENCOUNTER_END / BOSS_KILL / smierc celu), nazwa podstrefy (GetSubZoneText),
-- a do tego przyciski "Dalej" / "Wstecz". Lochy bez gotowej trasy (np. nowe w Forever)
-- addon NAGRYWA za pierwszym razem i przy nastepnym wejsciu prowadzi juz po nagranej trasie.
local _, ns = ...
if not ns or not ns.handlers then return end

local Dg = {}
ns.Dungeon = Dg
local Print, IsSecret = ns.Print, ns.IsSecret

---------------------------------------------------------------------------
-- Trasy (instanceID z GetInstanceInfo). Kroki: boss = nazwa bossa, hint = wskazowka.
-- Wskazowki sa ogolne (z pamieci o klasycznych lochach): kazdy krok mozna poprawic
-- komenda /duet loch notatka <tekst>, a notatka trafia tez do partnera.
---------------------------------------------------------------------------
local ROUTES = {
  [189] = { -- Scarlet Monastery (cztery skrzydla: wybierz /duet loch skrzydlo)
    name = "Scarlet Monastery",
    wings = {
      library = { name = "Library (33-40)", steps = {
        { hint = "Od wejscia prosto przez ogrod kaplicy (Chapel Gardens), pulluj po 2-3 moby." },
        { boss = "Houndmaster Loksey", hint = "Kruzganek mysliwych (Huntsman's Cloister): Loksey z psami. Psy najpierw zbierz na siebie." },
        { hint = "Dalej przez galerie (Gallery of Treasures). Duze grupy, pulluj do zakretu." },
        { boss = "Arcanist Doan", hint = "Biblioteka (Athenaeum). Doan robi Detonation: przy 50% HP odbiegnij od niego." },
      } },
      armory = { name = "Armory (35-43)", steps = {
        { hint = "Plac treningowy (Training Grounds): duzo patroli, czekaj na przejscia." },
        { hint = "Zbrojownia (Footman's / Crusader's Armory). Kazda sala to 2-3 pulle." },
        { boss = "Herod", hint = "Hala Czempionow: Herod robi Whirlwind, odsun sie z melee na czas wiru. Po jego smierci fala trainees: stancie w drzwiach." },
      } },
      cathedral = { name = "Cathedral (37-45)", steps = {
        { hint = "Ogrod przed katedra: pulluj patrole po kolei, nie wchodz za szybko na schody." },
        { hint = "Katedra: czysc lawki z obu stron zanim podejdziesz do oltarza." },
        { boss = "Scarlet Commander Mograine", hint = "Mograine na srodku. Po jego smierci przybiega Whitemane." },
        { boss = "High Inquisitor Whitemane", hint = "Whitemane wskrzesza Mograine'a: tankuj oboje, bij Whitemane." },
      } },
      graveyard = { name = "Graveyard (28-38)", steps = {
        { boss = "Interrogator Vishas", hint = "Prosto korytarzem cmentarza." },
        { boss = "Bloodmage Thalnos", hint = "Na koncu krypty." },
      } },
    },
  },
  [129] = { name = "Razorfen Downs (35-44)", steps = {
    { hint = "Od wejscia w dol po kolcach. Pulluj ostroznie, mobki rzucaja choroby." },
    { boss = "Tuten'kash", hint = "Gong: po uderzeniu fale pajakow, potem Tuten'kash. Stancie przy gongu." },
    { boss = "Mordresh Fire Eye", hint = "Spiralna sciezka w dol. Mordresh to caster: przerwij mu czary albo zbij go za rog (LoS)." },
    { boss = "Glutton", hint = "Dalej korytarzem. Glutton leczy sie przy 15%: dobij go szybko." },
    { boss = "Amnennar the Coldbringer", hint = "Na samym koncu, w gore. Frost Nova i dodatki przy 50%: tank zbiera dodatki." },
  } },
  [70] = { name = "Uldaman (37-47)", steps = {
    { boss = "Revelosh", hint = "Jeszcze przed wejsciem (jaskinia w Badlands). Przerywaj Chain Lightning." },
    { boss = "Baelog", hint = "Zaginieni krasnoludowie (The Lost Dwarves): trzech na raz, zbierz ich w jednym miejscu." },
    { hint = "Dalej korytarzem do sali z posagami. Przed Ironaya otworz drzwi platformy (Shaft of Shadows)." },
    { boss = "Ironaya", hint = "Ironaya: Knockaway, stoj plecami do sciany." },
    { boss = "Obsidian Sentinel", hint = "Sentinel tworzy kopie przy kazdych 20% HP: zabijaj kopie od razu." },
    { boss = "Ancient Stone Keeper", hint = "Keeper zostawia burze piasku (Sand Storms): odsun sie z nich." },
    { boss = "Galgann Firehammer", hint = "Galgann robi Fire Nova: melee odsuwa sie, kiedy rzuca." },
    { boss = "Grimlok", hint = "Grimlok + basiliski. Basiliski najpierw." },
    { boss = "Archaedas", hint = "Komnata Khaz'mul: Archaedas budzi straznikow. Zabij najpierw mniejsze posagi albo trzymaj je z dala od healera." },
  } },
  [209] = { name = "Zul'Farrak (40-50)", steps = {
    { boss = "Antu'sul", hint = "Lewo od wejscia, w gore do Sul'lithuz. Antu'sul przyzywa basiliski: zbierz je na siebie." },
    { boss = "Theka the Martyr", hint = "Swiatynia na prawo. Theka zamienia sie w zuka (odpornosc fizyczna): wtedy magia." },
    { boss = "Witch Doctor Zum'rah", hint = "Cmentarz: zombie wychodza z grobow. Pulluj Zum'raha na schody." },
    { boss = "Nekrum Gutchewer", hint = "Schody (Pyramid event): uwolnij wiezniow, potem fale trolli. Trzymaj gore schodow." },
    { boss = "Hydromancer Velratha", hint = "Basen na zachodzie. Gahz'rilla tylko z mlotkiem (Mallet of Zul'Farrak)." },
    { boss = "Chief Ukorz Sandscalp", hint = "Na gorze piramidy, z Ruuzlu. Ukorz robi Cleave: obroc go od grupy." },
  } },
  [349] = { name = "Maraudon (41-50)", steps = {
    { hint = "Wybierz skrzydlo: fioletowe (lewe) albo pomaranczowe (prawe). Wewnetrzne po obu." },
    { boss = "Noxxion", hint = "Fioletowe skrzydlo: Noxxion dzieli sie na male slizgi, zbierz je." },
    { boss = "Razorlash", hint = "Pomaranczowe skrzydlo: Razorlash na sciezce, Cleave." },
    { boss = "Lord Vyletongue", hint = "Koniec fioletowego skrzydla. Ucieka i blinkuje: trzymaj go przy scianie." },
    { boss = "Tinkerer Gizlock", hint = "Wnetrze (Inner Maraudon): Gizlock rzuca bomby, rozstawcie sie." },
    { boss = "Celebras the Cursed", hint = "Sala Celebrasa: Wrath + Entangling Roots." },
    { boss = "Landslide", hint = "Landslide: Knockaway, stoj przy scianie." },
    { boss = "Rotgrip", hint = "Pod woda/w jeziorze: Rotgrip w wodzie, wyciagnij go na brzeg." },
    { boss = "Princess Theradras", hint = "Ostatni boss: Knockback i Dust Field. Tank plecami do sciany." },
  } },
  [109] = { name = "Sunken Temple (46-54)", steps = {
    { hint = "Krag posagow na gornym pietrze otwiera Atal'alarion (opcjonalnie)." },
    { boss = "Jammal'an the Prophet", hint = "Srodkowa platforma po trolach z balkonow." },
    { boss = "Morphaz", hint = "Smoki na dole: Morphaz, potem Hazzas." },
    { boss = "Shade of Eranikus", hint = "Eranikus: Deep Slumber. Ostatni boss tej trasy." },
  } },
}

---------------------------------------------------------------------------
-- Stan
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
  db.routes = db.routes or {}   -- nagrane trasy: [instanceID] = { name, steps = {...} }
  db.notes = db.notes or {}     -- notatki: ["id:step"] = tekst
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
-- Postep: bossowie i podstrefy
---------------------------------------------------------------------------
local function NormBoss(s) return s and tostring(s):lower():gsub("[^%a]", "") or "" end

local function Advance(to, why)
  local steps = Dg.Current()
  if not steps then return end
  to = math.max(1, math.min(to, #steps + 1))
  if to == cur.step then return end
  cur.step = to
  if to > #steps then
    ns.BigText("|cff40ff40Koniec trasy lochu!|r")
  else
    local s = steps[to]
    ns.BigText("|cffffd100Dalej: " .. (s.boss or s.sub or "nastepny pull") .. "|r")
  end
  if why and IsInGroup() then ns.Enqueue("DS^" .. cur.id .. "^" .. cur.step) end
  Dg.Refresh()
end

local function OnBossDown(bossName)
  if not bossName or IsSecret(bossName) then return end
  -- nagrywanie: kazdy boss to nowy krok
  if cur.recording and cur.rec then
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
  if not sub or IsSecret(sub) or sub == "" or sub == lastSub then return end
  lastSub = sub
  if cur.recording and cur.rec then
    local last = cur.rec.steps[#cur.rec.steps]
    if not last or last.sub ~= sub then table.insert(cur.rec.steps, { sub = sub, hint = "Wejscie do: " .. sub }) end
  end
  local steps = Dg.Current()
  if not steps then return end
  for i = cur.step, #steps do
    if steps[i].sub and steps[i].sub == sub then Advance(i, true) return end
  end
end

---------------------------------------------------------------------------
-- Wejscie / wyjscie z lochu
---------------------------------------------------------------------------
local function Enter()
  local id, name = InstanceID()
  local db = DungeonDB()
  if not id then
    if cur.recording and cur.rec and #cur.rec.steps > 0 then
      db.routes[cur.id] = cur.rec
      Print("Zapisano trase lochu " .. (cur.rec.name or "?") .. " (" .. #cur.rec.steps .. " krokow). Nastepnym razem poprowadze.")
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
    Print("Nie znam trasy " .. (name or "tego lochu") .. ". Nagrywam: bossowie i podstrefy po kolei. Notatki: /duet loch notatka <tekst>")
  else
    local _, rname = StepsOf(cur.route, cur.wing)
    Print("Trasa lochu: " .. (rname or name) .. ". Panel: /duet loch")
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
  if key and key:match("^%d+:%a*:%d+$") and db then db.notes[key] = text Dg.Refresh() end
end

---------------------------------------------------------------------------
-- Panel lochu (styl jak panel Duet)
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
  P.back = Btn("Wstecz", 8, function() Advance(cur.step - 1, true) end)
  P.fwd = Btn("Dalej", 70, function() Advance(cur.step + 1, true) end)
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
    P.title:SetText("|cffffd100" .. ((cur.rec and cur.rec.name) or "Loch") .. "|r")
    P.progress:SetMinMaxValues(0, 1) P.progress:SetValue(0)
    P.now:SetText("Nagrywam trase")
    P.hint:SetText("Zapisuje bossow i podstrefy po kolei (" .. n .. "). Po wyjsciu z lochu trasa bedzie gotowa.")
    P.nextLine:SetText("Notatka do kroku: /duet loch notatka <tekst>")
    P.rec:SetText("|cffff4040REC|r")
    P:SetHeight(150)
    return
  end
  P.rec:SetText("")
  local total = steps and #steps or 0
  P.title:SetText("|cffffd100" .. (name or "Loch") .. "|r  |cff888888krok " .. math.min(cur.step, total) .. "/" .. total .. "|r")
  P.progress:SetMinMaxValues(0, math.max(total, 1))
  P.progress:SetValue(cur.step - 1)
  local s = steps and steps[cur.step]
  if not s then
    P.now:SetText("|cff40ff40Trasa skonczona|r")
    P.hint:SetText("Wszyscy bossowie z trasy pokonani.")
    P.nextLine:SetText("")
  else
    P.now:SetText(s.boss and ("Boss: " .. s.boss) or (s.sub and ("Idz do: " .. s.sub)) or "Nastepne pulle")
    local note = db.notes[cur.id .. ":" .. (cur.wing or "") .. ":" .. cur.step]
    P.hint:SetText((s.hint or "") .. (note and ("\n|cff66ccffNotatka: " .. note .. "|r") or ""))
    local n = steps[cur.step + 1]
    P.nextLine:SetText(n and ("Potem: " .. (n.boss or n.sub or "dalsze pulle")) or "Potem: koniec trasy")
  end
  local h = 70 + (P.now:GetStringHeight() or 16) + (P.hint:GetStringHeight() or 30) + (P.nextLine:GetStringHeight() or 12)
  P:SetHeight(math.max(140, h))
end

---------------------------------------------------------------------------
-- Zdarzenia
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

-- smierc celu: zapasowe wykrycie bossa (gdy ENCOUNTER_END nie przyjdzie)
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

ns.slash.loch = function(rest)
  local cdb = ns.CDB()
  local cmd, arg = (rest or ""):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "dalej" then Advance(cur.step + 1, true)
  elseif cmd == "wstecz" then Advance(cur.step - 1, true)
  elseif cmd == "skrzydlo" then
    local w = arg:lower()
    local map = { library = "library", biblioteka = "library", armory = "armory", zbrojownia = "armory",
                  cathedral = "cathedral", katedra = "cathedral", graveyard = "graveyard", cmentarz = "graveyard" }
    if map[w] then cdb.smWing = map[w] cur.wing = map[w] cur.step = 1 Print("Skrzydlo Scarlet Monastery: " .. map[w]) Dg.Refresh()
    else Print("Skrzydla: library, armory, cathedral, graveyard") end
  elseif cmd == "notatka" then
    if not cur.id then Print("Notatki dzialaja w lochu.") return end
    local key = cur.id .. ":" .. (cur.wing or "") .. ":" .. cur.step
    local db = DungeonDB()
    db.notes[key] = ns.Utf8Cut(ns.Clean(arg), 180)
    if cur.recording and cur.rec then
      local last = cur.rec.steps[#cur.rec.steps]
      if last then last.hint = db.notes[key] end
    end
    if IsInGroup() then ns.Enqueue("DN^" .. key .. "^" .. db.notes[key]) end
    Print("Notatka zapisana dla kroku " .. cur.step)
    Dg.Refresh()
  elseif cmd == "lista" then
    for id, r in pairs(ROUTES) do Print(id .. ": " .. (r.name or "?")) end
    for id, r in pairs(DungeonDB().routes) do Print(id .. ": " .. (r.name or "?") .. " (nagrana)") end
  elseif cmd == "nagraj" then
    if not cur.id then Print("Wejdz do lochu.") return end
    cur.recording = true cur.rec = { name = select(2, InstanceID()), steps = {} } cur.route = nil
    Print("Nagrywam od nowa trase tego lochu.") Dg.Refresh()
  else
    cdb.dungeonPanel = cdb.dungeonPanel == false
    Print("Panel lochu: " .. (cdb.dungeonPanel ~= false and "wlaczony" or "wylaczony"))
    Dg.Refresh()
  end
end
table.insert(ns.help, "/duet loch [dalej/wstecz/skrzydlo/notatka/nagraj/lista] - trasa przez loch (tank)")

-- dla testow
Dg._cur = function() return cur end
Dg._enter = Enter
Dg._bossDown = OnBossDown
Dg._sub = OnSubZone
