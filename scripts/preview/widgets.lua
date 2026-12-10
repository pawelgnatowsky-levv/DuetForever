-- Preview widget mock: a small stand-in for the WoW frame API that keeps real geometry (SetPoint / SetSize are solved to
-- absolute rectangles), textures, colours, fonts and texts, so scripts/preview/render.py can paint the frames the addon builds.
-- Used by scripts/preview/scenes.lua. Not shipped with the addon.
local W = {}
local METRICS = dofile(METRICS_FILE or "/tmp/df_render/metrics.lua")

W.SCREEN_W, W.SCREEN_H = 1600, 900
W.FONTS = {
  GameFontNormal = { face = "friz", size = 12, color = { 1, 0.82, 0 }, shadow = true },
  GameFontNormalSmall = { face = "friz", size = 10, color = { 1, 0.82, 0 }, shadow = true },
  GameFontNormalLarge = { face = "friz", size = 16, color = { 1, 0.82, 0 }, shadow = true },
  GameFontHighlight = { face = "friz", size = 12, color = { 1, 1, 1 }, shadow = true },
  GameFontHighlightSmall = { face = "friz", size = 10, color = { 1, 1, 1 }, shadow = true },
  GameFontHighlightLarge = { face = "friz", size = 16, color = { 1, 1, 1 }, shadow = true },
  GameFontDisable = { face = "friz", size = 12, color = { 0.5, 0.5, 0.5 }, shadow = true },
  GameFontDisableSmall = { face = "friz", size = 10, color = { 0.5, 0.5, 0.5 }, shadow = true },
  QuestFont = { face = "friz", size = 13, color = { 0, 0, 0 }, shadow = false },
  NumberFontNormalSmall = { face = "narrow", size = 12, color = { 1, 1, 1 }, shadow = true },
  ChatFontNormal = { face = "narrow", size = 14, color = { 1, 1, 1 }, shadow = true },
}
local FACE_BY_FILE = { MORPHEUS = "morpheus", FRIZQT__ = "friz", ARIALN = "narrow", SKURRI = "friz" }
local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

---------------------------------------------------------------------------
-- text measuring (same advance widths as the renderer's fonts)
---------------------------------------------------------------------------
local function Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|n", "\n")
  return s
end
local function CharW(face, ch)
  local m = METRICS[face] or METRICS.friz
  return m[ch] or m.avg
end
local function TextW(face, size, s)
  local w = 0
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do w = w + CharW(face, ch) end
  return w * size
end
function W.LineHeight(size) return math.floor(size * 1.22 + 0.5) end
-- returns width of the widest line and the number of lines after wrapping to maxW (nil = no wrapping)
function W.Measure(face, size, text, maxW, wrap, maxLines)
  local widest, lines = 0, 0
  for para in (Plain(text) .. "\n"):gmatch("(.-)\n") do
    if not maxW or not wrap then
      lines = lines + 1
      widest = math.max(widest, TextW(face, size, para))
    else
      local cur = ""
      local any = false
      for word in para:gmatch("%S+") do
        local try = cur == "" and word or (cur .. " " .. word)
        if TextW(face, size, try) <= maxW or cur == "" then cur = try
        else
          lines = lines + 1
          widest = math.max(widest, TextW(face, size, cur))
          cur = word
        end
        any = true
      end
      lines = lines + 1
      if any then widest = math.max(widest, TextW(face, size, cur)) end
    end
  end
  if maxLines and maxLines > 0 and lines > maxLines then lines = maxLines end
  if maxW then widest = math.min(widest, maxW) end
  return widest, lines
end

---------------------------------------------------------------------------
-- objects
---------------------------------------------------------------------------
local M = {} -- methods
local serial = 0
local function noop() end
local MT = { __index = function(_, k)
  local m = M[k]
  if m then return m end
  if type(k) == "string" and k:match("^%u") then return noop end -- any other API call: accepted, ignored
  return nil
end }

function W.Factory(env)
  local frames = {}
  local function mk(name, kind, parent, template)
    serial = serial + 1
    local f = setmetatable({ scripts = {}, shown = true, attrs = {}, events = {}, text = "", kind = kind or "Frame", id = serial,
                             children = {}, regions = {}, template = template, alpha = 1, scale = 1, env = env }, MT)
    if parent and type(parent) == "table" then
      f.parent = parent
      if rawget(parent, "children") then parent.children[#parent.children + 1] = f end
    end
    frames[#frames + 1] = f
    if name then env[name] = f f.name = name end
    if template and tostring(template):find("UICheckButtonTemplate", 1, true) then f.widget = "check" end
    if template and tostring(template):find("UIPanelCloseButton", 1, true) then f.widget = "close" f.w, f.h = 24, 24 end
    if template and tostring(template):find("InputBoxTemplate", 1, true) then f.widget = "input" end
    if template and tostring(template):find("UIPanelScrollFrameTemplate", 1, true) then f.widget = "scroll" end
    if template and tostring(template):find("UIPanelButtonTemplate", 1, true) then f.widget = "redbutton" end
    return f
  end
  local function create(kind, name, parent, template)
    return mk(name, kind, parent, template)
  end
  return mk, frames, create
end

local function Region(parent, kind, layer, sub, fontObj)
  serial = serial + 1
  local r = setmetatable({ kind = kind, parent = parent, id = serial, shown = true, alpha = 1, layer = layer or "ARTWORK", sub = sub or 0,
                           text = "", scripts = {}, env = parent.env }, MT)
  parent.regions[#parent.regions + 1] = r
  if kind == "FontString" then
    r.wrap = true
    if fontObj then r:SetFontObject(fontObj) else r:SetFontObject("GameFontNormal") end
  end
  return r
end

function M:CreateTexture(_, layer, _, sub) return Region(self, "Texture", layer, sub) end
function M:CreateFontString(_, layer, fontObj) return Region(self, "FontString", layer or "ARTWORK", 0, fontObj) end
function M:SetScript(k, fn) self.scripts[k] = fn end
function M:HookScript(k, fn)
  local old = self.scripts[k]
  self.scripts[k] = old and function(...) old(...) fn(...) end or fn
end
function M:GetScript(k) return self.scripts[k] end
function M:Show() self.shown = true end
function M:Hide() self.shown = false end
function M:SetShown(v) self.shown = not not v end
function M:IsShown() return self.shown end
function M:IsVisible()
  local o = self
  while o do
    if not o.shown then return false end
    o = o.parent
  end
  return true
end
function M:RegisterEvent(e) self.events[e] = true end
function M:SetAttribute(a, b) self.attrs[a] = b end
function M:GetAttribute(a) return self.attrs[a] end
function M:GetParent() return self.parent end
function M:SetParent(p) self.parent = p end
function M:GetName() return self.name end
function M:SetAlpha(a) self.alpha = a end
function M:GetAlpha() return self.alpha end
function M:SetScale(s) self.scale = s end
function M:GetScale() return self.scale or 1 end
function M:GetEffectiveScale() return 1 end
function M:Enable() self.disabled = false if self.scripts.OnEnable then self.scripts.OnEnable(self) end end
function M:Disable() self.disabled = true if self.scripts.OnDisable then self.scripts.OnDisable(self) end end
function M:IsEnabled() return not self.disabled end
function M:SetChecked(v) self.checked = not not v end
function M:GetChecked() return self.checked end
function M:SetEnabled(v) if v then self:Enable() else self:Disable() end end

-- text
function M:SetText(t)
  if self.fontString and self.kind ~= "EditBox" then self.fontString:SetText(t) end
  self.text = t == nil and "" or tostring(t)
end
function M:GetText() return self.text end
function M:SetFontObject(name)
  local fo = type(name) == "string" and W.FONTS[name] or W.FONTS.GameFontNormal
  self.face, self.size, self.shadow = fo.face, fo.size, fo.shadow
  if not self.colorSet then self.color = { fo.color[1], fo.color[2], fo.color[3], 1 } end
  self.fontObj = name
end
function M:SetFont(file, size)
  local base = tostring(file):match("([%w_]+)%.[Tt][Tt][Ff]$") or ""
  self.face = FACE_BY_FILE[base:upper()] or "friz"
  self.size = size or self.size
  if self.face == "morpheus" then self.shadow = true end
  return true
end
function M:GetFont() return self.face, self.size, "" end
function M:SetTextColor(r, g, b, a) self.color = { r, g, b, a or 1 } self.colorSet = true end
function M:SetShadowOffset(x, y) if x == 0 and y == 0 then self.shadow = false end end
function M:SetShadowColor(_, _, _, a) if a == 0 then self.shadow = false end end
function M:SetTextInsets(l) self.insetL = l end
function M:SetJustifyH(v) self.jh = v end
function M:SetJustifyV(v) self.jv = v end
function M:SetWordWrap(v) self.wrap = not not v end
function M:SetMaxLines(n) self.maxLines = n end
function M:SetFontString(fs) self.fontString = fs end
function M:GetFontString()
  if not self.fontString then
    self.fontString = self:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.fontString:SetPoint("CENTER", 0, 0)
  end
  return self.fontString
end
function M:SetPushedTextOffset() end
function M:GetStringWidth()
  local w = W.Measure(self.face, self.size, self.text, self.w, self.wrap, self.maxLines)
  return w
end
function M:GetStringHeight()
  local maxW = self.w
  if not maxW then
    local l, _, w = W.Rect(self, true)
    if l then maxW = w end
  end
  local _, lines = W.Measure(self.face, self.size, self.text, maxW, self.wrap, self.maxLines)
  if self.text == "" then return 0 end
  return lines * W.LineHeight(self.size)
end
function M:GetNumLines()
  local _, lines = W.Measure(self.face, self.size, self.text, self.w, self.wrap, self.maxLines)
  return lines
end

-- textures
function M:SetTexture(t) self.tex = t self.colorTex = nil end
function M:GetTexture() return self.tex end
function M:SetColorTexture(r, g, b, a) self.colorTex = { r, g, b, a or 1 } self.tex = nil end
function M:SetVertexColor(r, g, b, a) self.vertex = { r, g, b, a or 1 } end
function M:SetTexCoord(...) self.coord = { ... } end
function M:SetBlendMode(m) self.blend = m end
function M:SetDrawLayer(layer, sub) self.layer = layer self.sub = sub or 0 end
function M:SetHighlightTexture(t) self.highlightTex = t end
function M:SetNormalTexture(t) self.normalTex = t end
function M:SetBackdrop(b) self.backdrop = b end
function M:SetBackdropColor(r, g, b, a) self.bdColor = { r, g, b, a or 1 } end
function M:SetBackdropBorderColor(r, g, b, a) self.bdBorder = { r, g, b, a or 1 } end
function M:SetStatusBarTexture(t) self.barTex = t end
function M:SetStatusBarColor(r, g, b, a) self.barColor = { r, g, b, a or 1 } end
function M:SetMinMaxValues(a, b) self.min, self.max = a, b end
function M:SetValue(v) self.value = v end
function M:GetValue() return self.value end
function M:SetScrollChild(c) self.scrollChild = c c.scrollOf = self end
function M:SetFrameStrata(s) self.strata = s end
function M:SetFrameLevel(n) self.level = n end

-- geometry
function M:SetSize(w, h) self.w, self.h = w, h end
function M:SetWidth(w) self.w = w end
function M:SetHeight(h) self.h = h end
function M:ClearAllPoints() self.points = nil end
function M:SetPoint(point, a, b, c, d)
  local rel, relPoint, x, y
  if type(a) == "number" or a == nil and b == nil then x, y = a or 0, b or 0 relPoint = point
  else rel, relPoint, x, y = a, b or point, c or 0, d or 0 end
  if type(rel) == "string" then rel = self.env[rel] end
  self.points = self.points or {}
  for i, p in ipairs(self.points) do if p[1] == point then table.remove(self.points, i) break end end
  self.points[#self.points + 1] = { point, rel, relPoint or point, x or 0, y or 0 }
end
function M:SetAllPoints(rel)
  self.points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } }
end
function M:GetPoint(i)
  local p = self.points and self.points[i or 1]
  if not p then return nil end
  return p[1], p[2] or self.parent, p[3], p[4], p[5]
end
function M:GetNumPoints() return self.points and #self.points or 0 end

local HX = { TOPLEFT = "L", LEFT = "L", BOTTOMLEFT = "L", TOP = "C", CENTER = "C", BOTTOM = "C", TOPRIGHT = "R", RIGHT = "R", BOTTOMRIGHT = "R" }
local VY = { TOPLEFT = "T", TOP = "T", TOPRIGHT = "T", LEFT = "M", CENTER = "M", RIGHT = "M", BOTTOMLEFT = "B", BOTTOM = "B", BOTTOMRIGHT = "B" }

-- absolute rectangle: left, bottom, width, height (y grows upwards, screen 0..SCREEN_W x 0..SCREEN_H)
function W.Rect(o, widthOnly)
  if o.isScreen then return 0, 0, W.SCREEN_W, W.SCREEN_H end
  if o.solving then return nil end
  o.solving = true
  local hx, vy = {}, {}
  local pts = o.points
  if o.scrollOf then pts = { { "TOPLEFT", o.scrollOf, "TOPLEFT", 0, o.scrollOffset or 0 } } end
  for _, p in ipairs(pts or {}) do
    local rel = p[2] or o.parent or (o.env and o.env.UIParent)
    if rel then
      local l, b, w, h = W.Rect(rel)
      if l then
        local rh, rv = HX[p[3]], VY[p[3]]
        local ax = (rh == "L" and l or rh == "R" and l + w or l + w / 2) + p[4]
        local ay = (rv == "B" and b or rv == "T" and b + h or b + h / 2) + p[5]
        hx[HX[p[1]]] = ax
        vy[VY[p[1]]] = ay
      end
    end
  end
  local w, h = o.w, o.h
  if hx.L and hx.R then w = hx.R - hx.L end
  if o.kind == "FontString" then
    if not w then w = W.Measure(o.face, o.size, o.text, nil, false) end
    if not h and not (vy.T and vy.B) and not widthOnly then
      local _, lines = W.Measure(o.face, o.size, o.text, w, o.wrap, o.maxLines)
      h = (o.text == "" and 0 or lines * W.LineHeight(o.size))
    end
  end
  if vy.T and vy.B then h = vy.T - vy.B end
  w, h = w or 0, h or 0
  local l = hx.L or (hx.R and hx.R - w) or (hx.C and hx.C - w / 2)
  local b = vy.B or (vy.T and vy.T - h) or (vy.M and vy.M - h / 2)
  o.solving = false
  if not l or not b then return nil end
  return l, b, w, h
end
function M:GetLeft() local l = W.Rect(self) return l end
function M:GetBottom() local _, b = W.Rect(self) return b end
function M:GetRight() local l, _, w = W.Rect(self) return l and l + w end
function M:GetTop() local _, b, _, h = W.Rect(self) return b and b + h end
function M:GetWidth() local l, _, w = W.Rect(self) return l and w or self.w or 0 end
function M:GetHeight() local l, _, _, h = W.Rect(self) return l and h or self.h or 0 end
function M:GetSize() return self:GetWidth(), self:GetHeight() end
function M:GetCenter() local l, b, w, h = W.Rect(self) if l then return l + w / 2, b + h / 2 end end

---------------------------------------------------------------------------
-- dump: a flat list of paint operations in draw order, coordinates relative to (ox, oy) top-left, y downwards
---------------------------------------------------------------------------
local function Esc(s)
  return '"' .. tostring(s):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"'
end
local function Json(v)
  local t = type(v)
  if t == "table" then
    if #v > 0 or next(v) == nil then
      local o = {}
      for i, x in ipairs(v) do o[i] = Json(x) end
      return "[" .. table.concat(o, ",") .. "]"
    end
    local o = {}
    for k, x in pairs(v) do o[#o + 1] = Esc(k) .. ":" .. Json(x) end
    table.sort(o)
    return "{" .. table.concat(o, ",") .. "}"
  elseif t == "string" then return Esc(v)
  elseif t == "number" then return string.format("%.4f", v)
  elseif t == "boolean" then return v and "true" or "false" end
  return "null"
end
W.Json = Json

function W.Dump(root, opt)
  opt = opt or {}
  local ops = {}
  local rl, rb, rw, rh = W.Rect(root)
  assert(rl, "root frame has no rectangle")
  local pad = opt.pad or { 0, 0, 0, 0 } -- left, top, right, bottom room around the root (bookmarks etc.)
  local ox, oyTop = rl - pad[1], rb + rh + pad[2]
  local function XY(l, b, w, h) return l - ox, oyTop - (b + h), w, h end
  local function add(op, o, alpha, clip)
    local l, b, w, h = W.Rect(o)
    if not l then return end
    op.x, op.y, op.w, op.h = XY(l, b, w, h)
    op.alpha = alpha
    if clip then op.clip = clip end
    ops[#ops + 1] = op
    return op
  end
  local function walk(f, alpha, clip)
    if not f.shown then return end
    alpha = alpha * (f.alpha or 1)
    if f.backdrop then
      add({ t = "backdrop", bg = f.bdColor or { 1, 1, 1, 1 }, border = f.bdBorder or { 1, 1, 1, 1 }, edge = f.backdrop.edgeSize or 0,
            edgeFile = f.backdrop.edgeFile or "", hasBg = f.backdrop.bgFile ~= nil, inset = (f.backdrop.insets and f.backdrop.insets.left) or 0 }, f, alpha, clip)
    end
    if f.widget == "input" then add({ t = "widget", widget = "input" }, f, alpha, clip) end
    if f.widget == "redbutton" then add({ t = "widget", widget = "redbutton", disabled = f.disabled or false }, f, alpha, clip) end
    local regs = {}
    for _, r in ipairs(f.regions) do regs[#regs + 1] = r end
    table.sort(regs, function(a, b)
      local la, lb = LAYERS[a.layer] or 3, LAYERS[b.layer] or 3
      if la ~= lb then return la < lb end
      if (a.sub or 0) ~= (b.sub or 0) then return (a.sub or 0) < (b.sub or 0) end
      return a.id < b.id
    end)
    local barDone = false
    local function bar()
      if barDone or f.kind ~= "StatusBar" then return end
      barDone = true
      local lo, hi, v = f.min or 0, f.max or 1, f.value or 0
      local frac = (hi > lo) and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0
      add({ t = "bar", color = f.barColor or { 1, 1, 1, 1 }, frac = frac }, f, alpha, clip)
    end
    for _, r in ipairs(regs) do
      if (LAYERS[r.layer] or 3) >= 3 then bar() end
      if r.shown and r.layer ~= "HIGHLIGHT" then
        local a = alpha * (r.alpha or 1)
        if r.kind == "Texture" then
          if r.colorTex then add({ t = "rect", color = r.colorTex }, r, a, clip)
          elseif r.tex then add({ t = "tex", path = tostring(r.tex), coord = r.coord or { 0, 1, 0, 1 }, vertex = r.vertex or { 1, 1, 1, 1 } }, r, a, clip) end
        elseif r.kind == "FontString" and r.text ~= "" then
          add({ t = "text", text = r.text, face = r.face, size = r.size, color = r.color, jh = r.jh or "CENTER", jv = r.jv or "MIDDLE",
                wrap = r.wrap, maxLines = r.maxLines or 0, shadow = r.shadow or false, fixedH = r.h ~= nil }, r, a, clip)
        end
      end
    end
    bar()
    if f.widget == "check" then add({ t = "widget", widget = "check", checked = f.checked or false }, f, alpha, clip) end
    if f.widget == "close" then add({ t = "widget", widget = "close" }, f, alpha, clip) end
    if f.kind == "EditBox" and f.text ~= "" then
      add({ t = "text", text = f.text, face = f.face or "narrow", size = f.size or 13, color = f.color or { 1, 1, 1, 1 }, jh = "LEFT", jv = "MIDDLE",
            wrap = false, maxLines = 1, shadow = false, fixedH = true, padX = f.insetL or 0 }, f, alpha, clip)
    end
    local childClip = clip
    if f.widget == "scroll" or f.kind == "ScrollFrame" then
      local l, b, w, h = W.Rect(f)
      if l then
        local x, y = XY(l, b, w, h)
        childClip = { x, y, w, h }
        add({ t = "widget", widget = "scrollbar" }, f, alpha, clip)
      end
    end
    for _, c in ipairs(f.children) do walk(c, alpha, childClip) end
  end
  walk(root, 1, nil)
  for _, extra in ipairs(opt.extra or {}) do walk(extra, 1, nil) end
  return { w = rw + pad[1] + pad[3], h = rh + pad[2] + pad[4], ops = ops, name = opt.name or root.name or "frame" }
end

return W
