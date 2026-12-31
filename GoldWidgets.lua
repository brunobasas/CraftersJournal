local _, ES = ...
local L = ES.L

---------------------------------------------------------------------------
-- Widgets de Mi oro (openspec gold-widgets): las tarjetas de la portada (ES.GOLD_BLOCKS, GoldUI.lua),
-- que cada uno oculta, muestra y ordena. Al editar no se mueve nada (openspec gold-edit-in-place, Bruno 29-12):
-- cada tarjeta sigue en su hueco, con un tono dorado y qué hacer encima. Un clic la oculta o la muestra sin
-- moverla, y arrastrarla la cambia por la del hueco donde cae. Lo que no se veía, debajo. Los huecos vacíos se
-- cierran con Hecho. La rueda abre los ajustes de la que tiene algo que elegir.
--
--   ES.db.goldWidgets = { "earned", "pace", ... }: los visibles, en su orden (nada con los de inicio).
--
-- Un widget oculto no se crea ni calcula nada (salvo mientras se edita)
---------------------------------------------------------------------------
local W = {}
ES.GoldWidgets = W

-- (28-12: seis; el resto, en Editar. La de la app, solo sin ella)
W.DEFAULT = { "today", "earned", "spent", "cooldowns", "sales", "earn", "top", "app" }
W.GAP, W.H = 14, 172
W.MIN_W, W.MIN_COLS = 290, 3 -- más de tres por fila solo si a cada uno le quedan MIN_W
local HIDDEN_ALPHA = 0.6       -- los ocultos, al editar (bajo la capa oscura)
local BAND_H = 38              -- la banda de «Clic: ocultar» y «Arrastrar: mover», en la parte de abajo de la tarjeta
local EDGE, EDGE_STEP = 36, 10 -- al arrastrar a EDGE del borde, la página se desplaza EDGE_STEP por fotograma
local REST_HEAD = 26         -- la línea «Las demás» encima de ellas
local GOLD = { 0.96, 0.79, 0.25 }
local READY = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"

---------------------------------------------------------------------------
-- Qué se ve y en qué orden
---------------------------------------------------------------------------
function W.Info(key)
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if def.key == key then return (not def.available or def.available()) and def or nil end
  end
end

local function IndexOf(list, key)
  for i, k in ipairs(list) do if k == key then return i end end
end

-- Los visibles, en orden (lo guardado sin lo repetido ni lo que ya no existe)
function W.Visible()
  local saved = ES.db and ES.db.goldWidgets
  if type(saved) ~= "table" then saved = W.DEFAULT end
  local out = {}
  for _, key in ipairs(saved) do
    if W.Info(key) and not IndexOf(out, key) then out[#out + 1] = key end
  end
  -- (todas las que eligió ya no existen: las de inicio, no una portada vacía)
  if #out == 0 and #saved > 0 then
    for _, key in ipairs(W.DEFAULT) do if W.Info(key) then out[#out + 1] = key end end
    return out
  end
  -- (def.auto: la que llega nueva se pone sola en ese puesto, hasta que guardes un orden con ella delante)
  local known = ES.db and type(ES.db.goldAuto) == "table" and ES.db.goldAuto or {}
  for _, key in ipairs(W.DEFAULT) do
    local def = W.Info(key)
    if def and def.auto and not known[key] and not IndexOf(out, key) then
      table.insert(out, math.min(def.auto, #out + 1), key)
    end
  end
  return out
end

-- Los demás, en el orden de ES.GOLD_BLOCKS
function W.Hidden()
  local visible, out = W.Visible(), {}
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if W.Info(def.key) and not IndexOf(visible, def.key) then out[#out + 1] = def.key end
  end
  return out
end

function W.IsDefault()
  local default = {}
  for _, key in ipairs(W.DEFAULT) do if W.Info(key) then default[#default + 1] = key end end
  return table.concat(W.Visible(), ",") == table.concat(default, ",")
end

local function Save(list)
  local old = type(ES.db.goldWidgets) == "table" and ES.db.goldWidgets or W.DEFAULT
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if def.auto then
      local known = type(ES.db.goldAuto) == "table" and ES.db.goldAuto or {}
      -- (si estaba puesta y ahora no hay datos, vuelve a salir sola cuando los haya)
      if W.Info(def.key) then known[def.key] = true elseif IndexOf(old, def.key) then known[def.key] = nil end
      ES.db.goldAuto = next(known) and known or nil
    end
  end
  ES.db.goldWidgets = list
  if W.IsDefault() then ES.db.goldWidgets = nil end
end

-- (los de inicio y los ajustes de cada uno)
function W.Reset()
  ES.db.goldWidgets, ES.db.goldAuto = nil, nil
  for _, def in ipairs(ES.GOLD_BLOCKS) do if def.settings then def.settings.reset() end end
end
function W.IsUntouched()
  for _, def in ipairs(ES.GOLD_BLOCKS) do if def.settings and not def.settings.isDefault() then return false end end
  return W.IsDefault()
end

function W.Hide(key)
  local list = W.Visible()
  local i = IndexOf(list, key)
  if not i then return false end
  table.remove(list, i)
  Save(list)
  return true, i
end

---------------------------------------------------------------------------
-- Dónde va cada uno
---------------------------------------------------------------------------
-- Reparte n widgets de alto h en `width`, desde la altura y: las filas llevan casi los mismos y
-- llenan todo el ancho (con 7, 3 + 2 + 2: ningún hueco). Devuelve { { x, y, w, h } } y dónde acaban
function W.Cells(n, width, h, y)
  local cells = {}
  if n == 0 then return cells, y end
  local cols = math.max(W.MIN_COLS, math.floor((width + W.GAP) / (W.MIN_W + W.GAP)))
  local rows = math.ceil(n / cols)
  local base = math.floor(n / rows)
  local extra = n - base * rows -- (las primeras filas llevan uno más)
  for row = 1, rows do
    local count = base + (row <= extra and 1 or 0)
    local w = (width - W.GAP * (count - 1)) / count
    for i = 1, count do
      cells[#cells + 1] = { x = (i - 1) * (w + W.GAP), y = y + (row - 1) * (h + W.GAP), w = w, h = h }
    end
  end
  return cells, y + rows * (h + W.GAP) - W.GAP
end

---------------------------------------------------------------------------
-- Editar
---------------------------------------------------------------------------
-- La capa de un widget al editar, encima de su tarjeta: recibe el ratón (los clics de la tarjeta no llegan) y
-- dice en su franja qué hacer. Oculto: oscuro y con OCULTA encima
local function TileLook(b)
  local hidden = b.isHidden
  b:SetBackdropColor(1, 0.72, 0.15, hidden and 0 or 0.14)
  if hidden then b:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER)) else b:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 0.8) end
end
local function EditTile(page, key)
  local d = page.dash
  local b = d.edits[key]
  if b then return b end
  b = CreateFrame("Button", nil, d, "BackdropTemplate")
  b.key = key
  ES.UI.RowStyle(b)
  ES.UI.HiddenLook(b, BAND_H)
  b.hiddenText:SetText(L["OCULTA"])
  b.band = b:CreateTexture(nil, "BORDER")
  b.band:SetPoint("BOTTOMLEFT", 3, 3)
  b.band:SetPoint("BOTTOMRIGHT", -3, 3)
  b.band:SetHeight(BAND_H)
  b.band:SetColorTexture(0.1, 0.07, 0.02, 0.92)
  b.click = ES.UI.Label(b, "", "GameFontNormalSmall")
  b.click:SetPoint("BOTTOM", 0, 23)
  b.drag = ES.UI.Label(b, L["Arrastrar: mover"], "GameFontHighlightSmall")
  b.drag:SetPoint("BOTTOM", 0, 8)
  if W.Info(key).settings then
    b.gear = CreateFrame("Button", nil, b)
    b.gear:SetSize(24, 24)
    b.gear:SetPoint("BOTTOMRIGHT", -10, 10)
    ES.StyleGear(b.gear)
    b.gear:SetScript("OnClick", function() W.OpenSettings(page, key) end)
    b.gear:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(L["Ajustes"], 1, 0.82, 0)
      GameTooltip:AddLine(L[W.Info(key).settings.text], 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    b.gear:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnClick", function() W.Toggle(page, key) end)
  b:SetScript("OnDragStart", function(self) W.StartDrag(page, self) end)
  b:SetScript("OnDragStop", function() W.StopDrag(page, true) end)
  b:SetScript("OnEnter", function(self)
    if page.goldDrag then return end
    self:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER_HOVER))
    self.shade:SetAlpha(0.5)
    page.dash[key]:SetAlpha(1)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L[W.Info(key).name], 1, 0.82, 0)
    GameTooltip:AddLine(L[W.Info(key).desc], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    TileLook(self)
    self.shade:SetAlpha(1)
    if page.goldDrag ~= self then page.dash[key]:SetAlpha(self.isHidden and HIDDEN_ALPHA or 1) end
    GameTooltip:Hide()
  end)
  d.edits[key] = b
  return b
end

local function PutAt(frame, cell)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", cell.x, -cell.y)
  frame:SetSize(cell.w, cell.h)
end

-- Toda la tarjeta se pulsa y abre su detalle (gold-details, Bruno 27-12); se nota al pasar el ratón. Al
-- editar, su capa va encima y el clic la oculta
local function Clickable(page, c, def)
  c.onClick = function()
    if page.goldEdit or not c.opens then return end
    def.detail(page)
  end
  c:EnableMouse(true)
  c.hl = c:CreateTexture(nil, "HIGHLIGHT")
  c.hl:SetPoint("TOPLEFT", 3, -3)
  c.hl:SetPoint("BOTTOMRIGHT", -3, 3)
  c.hl:SetColorTexture(1, 0.82, 0.3, 0.05)
  if not def.noArrow then
    c.arrow = ES.UI.Label(c, "»", "GameFontNormal")
    c.arrow:SetPoint("TOPRIGHT", -14, -12)
    c.arrow:SetTextColor(0.5, 0.5, 0.5)
  end
  c:SetScript("OnMouseUp", c.onClick)
  local function Look(on)
    c:SetBackdropBorderColor(unpack(c.edge or on and ES.UI.ROW_BORDER_HOVER or ES.UI.ROW_BORDER))
    if c.arrow then c.arrow:SetTextColor(on and 1 or 0.5, on and 0.82 or 0.5, on and 0 or 0.5) end
  end
  c:HookScript("OnEnter", function() if c.opens then Look(true) end end)
  c:HookScript("OnLeave", function() Look(false) end)
end

-- Lo que llega con la app (Bruno 29-12: «algún reborde dorado»): borde de oro, un brillo arriba que se apaga
-- antes de las filas (con el corte recto partía la cifra, Bruno 29-12: «roto») y la estrella junto al título
local function Gild(c)
  c.edge = { 1, 0.82, 0.3, 1 }
  c:SetBackdropBorderColor(unpack(c.edge))
  if c.stripe then c.stripe:SetColorTexture(1, 0.82, 0.3, 1) end
  if CreateColor then
    local t = c:CreateTexture(nil, "BACKGROUND", nil, 2)
    t:SetPoint("TOPLEFT", 4, -4)
    t:SetPoint("TOPRIGHT", -4, -4)
    t:SetHeight(58)
    t:SetColorTexture(1, 1, 1, 1)
    -- (sin degradado, sin brillo)
    if not (t.SetGradient and pcall(t.SetGradient, t, "VERTICAL", CreateColor(1, 0.78, 0.25, 0), CreateColor(1, 0.78, 0.25, 0.16))) then t:Hide() end
    c.shine = t
  end
  c.title:SetText(ES.UI.EARN_STAR .. c.title:GetText())
end

-- La tarjeta del widget: se crea la primera vez que se ve
local function Card(page, key)
  local d = page.dash
  if not d[key] then
    local def = W.Info(key)
    d[key] = def.create(d, page, L[def.name])
    d[key].def = def
    if def.gilded then Gild(d[key]) end
    if def.detail then Clickable(page, d[key], def) end
  end
  return d[key]
end

-- Esconde los widgets (menos los de `keep`, { [clave] = true }) y lo de editar
function W.HideAll(page, keep)
  local d = page.dash
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if d[def.key] and not (keep and keep[def.key]) then d[def.key]:Hide() end
    if d.edits[def.key] and not page.goldEdit then d.edits[def.key]:Hide() end
  end
  d.restHead:Hide()
  d.noneText:Hide()
  d.lock:Hide()
end

-- Coloca los widgets desde la altura y; devuelve dónde acaban. Uno puesto pero sin datos
-- (def.visible) solo sale al editar
function W.Layout(page, width, y, ctx)
  local d, edit = page.dash, page.goldEdit
  if edit then return W.LayoutEdit(page, width, y, ctx) end
  local shown, keep = {}, {}
  for _, key in ipairs(W.Visible()) do
    local def = W.Info(key)
    if not def.visible or def.visible(ctx) then
      shown[#shown + 1], keep[key] = key, true
    end
  end
  W.HideAll(page, keep)
  local cells, bottom = W.Cells(#shown, width, W.H, y)
  d.shown = shown
  for i, key in ipairs(shown) do
    local c = Card(page, key)
    PutAt(c, cells[i])
    c:SetAlpha(1)
    c:Show()
  end
  return bottom
end

-- Los huecos al entrar en Editar: keys[i] es la tarjeta del hueco i; top[i], si está entre las que se veían (las
-- mismas celdas que sin editar) o debajo, con las ocultas y las que no tienen datos. Solo cambian al arrastrar
local function NewOrder(ctx)
  local o = { keys = {}, top = {}, hidden = {} }
  for _, key in ipairs(W.Visible()) do
    local def = W.Info(key)
    o.keys[#o.keys + 1] = key
    o.top[#o.keys] = (not def.visible or def.visible(ctx)) and true or false
  end
  for _, key in ipairs(W.Hidden()) do
    o.keys[#o.keys + 1], o.hidden[key] = key, true
    o.top[#o.keys] = false
  end
  return o
end

local function SaveOrder(o)
  local list = {}
  for _, key in ipairs(o.keys) do if not o.hidden[key] then list[#list + 1] = key end end
  Save(list)
end

function W.LayoutEdit(page, width, y, ctx)
  local d = page.dash
  local o = page.goldOrder or NewOrder(ctx)
  page.goldOrder = o
  local all, top, rest = {}, {}, {}
  for i, key in ipairs(o.keys) do
    if W.Info(key) then
      all[key] = true
      local list = o.top[i] and top or rest
      list[#list + 1] = i
    end
  end
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if not all[def.key] and d.edits[def.key] then d.edits[def.key]:Hide() end
  end
  W.HideAll(page, all)
  -- (lo de arriba, en su sitio, apagado y sin clics)
  d.lock:SetSize(width, math.max(1, y - W.GAP))
  d.lock:SetFrameLevel((tonumber(d.hero:GetFrameLevel()) or 1) + 30)
  d.lock:Show()
  d.shown, d.slots = {}, {}
  local function Tiles(list, cells)
    for n, i in ipairs(list) do
      local key, cell = o.keys[i], cells[n]
      local c, b = Card(page, key), EditTile(page, key)
      local isHidden = o.hidden[key] or false
      cell.i, cell.key = i, key
      d.shown[#d.shown + 1], d.slots[#d.slots + 1] = key, cell
      PutAt(c, cell)
      c:SetAlpha(isHidden and HIDDEN_ALPHA or 1)
      c:Show()
      b.isHidden = isHidden
      TileLook(b)
      b.shade:SetShown(isHidden)
      b.hiddenText:SetShown(isHidden)
      if b.gear then b.gear:SetShown(#W.Info(key).settings.list() > 0) end
      PutAt(b, cell)
      b:SetFrameLevel((tonumber(c:GetFrameLevel()) or 1) + 20) -- (por encima de las filas de la tarjeta)
      b.click:SetText(isHidden and L["Clic: mostrar"] or L["Clic: ocultar"])
      b:Show()
    end
  end
  local cells, bottom = W.Cells(#top, width, W.H, y)
  Tiles(top, cells)
  if #top == 0 then
    d.noneText:ClearAllPoints()
    d.noneText:SetPoint("TOP", 0, -(y + 22))
    d.noneText:Show()
    bottom = y + 60
  end
  if #rest > 0 then
    d.restHead:ClearAllPoints()
    d.restHead:SetPoint("TOPLEFT", 4, -(bottom + W.GAP))
    d.restHead:Show()
    cells, bottom = W.Cells(#rest, width, W.H, bottom + W.GAP + REST_HEAD)
    Tiles(rest, cells)
  end
  return bottom
end

function W.Render(page, ctx)
  for _, key in ipairs(page.dash.shown) do
    local def, c = W.Info(key), page.dash[key]
    def.render(c, ctx)
    c.opens = def.detail ~= nil and (not def.opens or def.opens(ctx) and true or false)
    if c.hl then c.hl:SetAlpha(c.opens and 1 or 0) end
    if c.arrow then c.arrow:SetShown(c.opens) end
  end
  W.RefreshSettings(page)
end

-- Un clic al editar: la oculta o la muestra, sin moverla
function W.Toggle(page, key)
  local o = page.goldOrder
  if not page.goldEdit or page.goldDrag or not o then return end
  o.hidden[key] = not o.hidden[key] or nil
  SaveOrder(o)
  GameTooltip:Hide()
  ES:RenderGold()
end

---------------------------------------------------------------------------
-- Los ajustes de un widget: un panel encima de la página con una fila por cosa, como las pestañas en las
-- opciones. Un clic en una fila la oculta o la muestra; Hecho, o un clic fuera, lo cierra
---------------------------------------------------------------------------
local SET_ROW_H, SET_GAP, SET_W, SET_HEAD, SET_FOOT = 34, 3, 400, 70, 46

local function SettingsRow(panel, i)
  local row = CreateFrame("Button", nil, panel.content, "BackdropTemplate")
  row:SetHeight(SET_ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * (SET_ROW_H + SET_GAP))
  row:SetPoint("TOPRIGHT", -9, -(i - 1) * (SET_ROW_H + SET_GAP)) -- (sitio para la guía de la lista)
  ES.UI.RowStyle(row)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 6, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.name = ES.UI.Label(row, "", "GameFontNormal")
  row.name:SetPoint("LEFT", 40, 0)
  row.name:SetPoint("RIGHT", -8, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  ES.UI.HiddenLook(row)
  row.hiddenText:SetText(L["OCULTO"])
  row:SetScript("OnClick", function(self)
    GameTooltip:Hide()
    W.Info(panel.key).settings.set(self.key, not self.hidden)
    ES:RenderGold() -- (la tarjeta, detrás, y estas filas)
  end)
  row:SetScript("OnEnter", function(self)
    self:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER_HOVER))
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.name:GetText(), 1, 0.82, 0)
    GameTooltip:AddLine(self.hidden and L["Clic: mostrar"] or L["Clic: ocultar"], 0.5, 0.8, 1)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function(self)
    self:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER))
    GameTooltip:Hide()
  end)
  return row
end

local function CreateSettings(page)
  -- (la capa de detrás: apaga la página y se queda con sus clics y su rueda)
  local back = CreateFrame("Button", nil, page)
  back:SetAllPoints(page)
  back:SetFrameStrata("DIALOG")
  back:EnableMouseWheel(true)
  back:SetScript("OnMouseWheel", function() end)
  back.shade = back:CreateTexture(nil, "BACKGROUND")
  back.shade:SetAllPoints()
  back.shade:SetColorTexture(0, 0, 0, 0.55)
  back:SetScript("OnClick", function() W.CloseSettings(page) end)
  local p = CreateFrame("Frame", nil, back, "BackdropTemplate")
  ES.UI.RowStyle(p)
  p:SetBackdropColor(0.09, 0.065, 0.04, 1)
  p:SetPoint("CENTER")
  p:SetWidth(SET_W)
  p:EnableMouse(true)
  p.back, p.rows = back, {}
  p.title = ES.UI.Label(p, "", "GameFontNormalLarge")
  p.title:SetPoint("TOPLEFT", 16, -12)
  p.text = ES.UI.Label(p, "", "GameFontDisableSmall")
  p.text:SetPoint("TOPLEFT", 16, -36)
  p.text:SetPoint("RIGHT", -16, 0)
  p.text:SetJustifyH("LEFT")
  p.scroll = ES.UI.WheelScroll(p, SET_ROW_H + SET_GAP)
  p.scroll:SetPoint("TOPLEFT", 14, -SET_HEAD)
  p.scroll:SetPoint("BOTTOMRIGHT", -14, SET_FOOT)
  p.content = CreateFrame("Frame", nil, p.scroll)
  p.content:SetSize(SET_W - 28, 1)
  p.scroll:SetScrollChild(p.content)
  p.done = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  p.done:SetSize(100, 22)
  p.done:SetPoint("BOTTOM", 0, 14)
  p.done:SetText(L["Hecho"] .. " " .. READY)
  p.done:SetScript("OnClick", function() W.CloseSettings(page) end)
  page.goldSettings = p
  return p
end

function W.RefreshSettings(page)
  local p = page.goldSettings
  if not (p and p.key) then return end
  local def = W.Info(p.key)
  local list = def.settings.list()
  if #list == 0 then return W.CloseSettings(page) end
  p.title:SetText(L[def.name])
  p.text:SetText(L[def.settings.text])
  for i, x in ipairs(list) do
    local row = p.rows[i] or SettingsRow(p, i)
    p.rows[i] = row
    row.key, row.hidden = x.key, x.hidden
    row.icon:SetTexture(x.icon)
    row.icon:SetDesaturated(x.hidden)
    row.name:SetText(x.name)
    row.name:SetAlpha(x.hidden and 0.45 or 1)
    row.shade:SetShown(x.hidden)
    row.hiddenText:SetShown(x.hidden)
    row:Show()
  end
  for i = #list + 1, #p.rows do p.rows[i]:Hide() end
  -- (hasta donde llegue la página; con más, se desplaza)
  local h = #list * (SET_ROW_H + SET_GAP) - SET_GAP
  p.content:SetHeight(h)
  p:SetHeight(math.min(h + SET_HEAD + SET_FOOT, math.max(220, (tonumber(page:GetHeight()) or 500) - 40)))
  if type(p.scroll.cjIndicator) == "table" then p.scroll.cjIndicator:Update() end
end

function W.OpenSettings(page, key)
  if not page.goldEdit or page.goldDrag or not W.Info(key).settings then return end
  local p = page.goldSettings or CreateSettings(page)
  p.key = key
  GameTooltip:Hide()
  p.back:Show()
  p.scroll:SetVerticalScroll(0)
  W.RefreshSettings(page)
end

function W.CloseSettings(page)
  local p = page.goldSettings
  if not p then return end
  p.key = nil
  p.back:Hide()
end

function W.SetEdit(page, on)
  W.StopDrag(page, false)
  W.CloseSettings(page)
  page.goldEdit = on and true or nil
  page.goldOrder = nil
  ES:RenderGold()
  -- (la lista, a la misma altura; al salir es más corta)
  local sc = page.listScroll
  local now, most = tonumber(sc:GetVerticalScroll()) or 0, math.max(0, (tonumber(page.dash:GetHeight()) or 0) + W.GAP - (tonumber(sc:GetHeight()) or 0))
  if not on and now > most then
    sc:SetVerticalScroll(most)
    if type(sc.cjIndicator) == "table" then sc.cjIndicator:Update() end
  end
end

---------------------------------------------------------------------------
-- Arrastrar
---------------------------------------------------------------------------
-- El ratón, desde la esquina de arriba a la izquierda del panel (hacia abajo crece), y en pantalla
local function Cursor(page)
  local d = page.dash
  local x, y = GetCursorPosition()
  local s = d:GetEffectiveScale() or 1
  x, y = x / s, y / s
  local left, top = d:GetLeft(), d:GetTop()
  if not (left and top) then return nil end
  return x - left, top - y, x, y
end

-- El hueco que hay bajo el ratón (con medio margen alrededor), si no es el suyo
function W.DropAt(page)
  local x, y = Cursor(page)
  if not x then return nil end
  local m = W.GAP / 2
  for _, s in ipairs(page.dash.slots or {}) do
    if x >= s.x - m and x < s.x + s.w + m and y >= s.y - m and y < s.y + s.h + m then
      return s.key ~= page.goldDrag.key and s or nil
    end
  end
end

-- Cerca del borde de arriba o de abajo de la lista, la página se desplaza sola: con las tarjetas a su
-- tamaño no caben todas a la vez
local function EdgeScroll(page)
  local sc = page.listScroll
  local _, y = GetCursorPosition()
  y = y / (sc:GetEffectiveScale() or 1)
  local top, bottom = sc:GetTop(), sc:GetBottom()
  if not (top and bottom) or top - bottom < EDGE * 3 then return end
  local step = (y > top - EDGE and y < top + EDGE) and -EDGE_STEP or (y < bottom + EDGE and y > bottom - EDGE) and EDGE_STEP
  if not step then return end
  local now, range = tonumber(sc:GetVerticalScroll()) or 0, tonumber(sc:GetVerticalScrollRange()) or 0
  local to = math.max(0, math.min(range, now + step))
  if to ~= now then
    sc:SetVerticalScroll(to)
    if type(sc.cjIndicator) == "table" then sc.cjIndicator:Update() end
  end
end

function W.UpdateDrag(page)
  local d = page.dash
  EdgeScroll(page)
  local _, _, x, y = Cursor(page)
  if x then
    page.goldGhost:ClearAllPoints()
    page.goldGhost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x - 18, y)
  end
  local slot = W.DropAt(page)
  d.dropBox:SetShown(slot ~= nil)
  if slot then
    PutAt(d.dropBox, slot)
    d.dropBox:SetFrameLevel((tonumber(d.edits[slot.key]:GetFrameLevel()) or 1) + 10)
  end
end

function W.StartDrag(page, b)
  if not page.goldEdit or page.goldDrag then return end
  page.goldDrag = b
  b:SetAlpha(0.4)
  page.dash[b.key]:SetAlpha(0.4)
  GameTooltip:Hide()
  local g = page.goldGhost
  g.name:SetText(L[W.Info(b.key).name])
  g:Show()
  g:SetScript("OnUpdate", function() W.UpdateDrag(page) end)
  W.UpdateDrag(page)
end

-- Lo suelta: commit = de verdad (cambia de sitio con la del hueco); si no, como estaba
function W.StopDrag(page, commit)
  local b = page.goldDrag
  if not b then return end
  local slot = W.DropAt(page)
  page.goldDrag = nil
  b:SetAlpha(1)
  b.shade:SetAlpha(1)
  page.dash[b.key]:SetAlpha(b.isHidden and HIDDEN_ALPHA or 1)
  page.goldGhost:SetScript("OnUpdate", nil)
  page.goldGhost:Hide()
  page.dash.dropBox:Hide()
  if not commit then return end
  local o = page.goldOrder
  local from = o and IndexOf(o.keys, b.key)
  if slot and from then
    o.keys[from], o.keys[slot.i] = o.keys[slot.i], b.key
    if o.top[slot.i] and not o.top[from] then o.hidden[b.key] = nil end -- (de abajo a arriba: puesta)
    SaveOrder(o)
  end
  ES:RenderGold() -- (también sin cambio: lo que llegara a mitad del arrastre no se pintó)
end

---------------------------------------------------------------------------
-- Los botones de la fila de arriba y las piezas del modo editar
---------------------------------------------------------------------------
function W.Create(page)
  local d = page.dash
  d.edits, d.shown = {}, {}
  d.restHead = ES.UI.Label(d, L["Las demás"], "GameFontDisableSmall")
  d.noneText = ES.UI.Label(d, L["Pulsa un widget de abajo para ponerlo aquí."], "GameFontDisable")
  d.lock = CreateFrame("Frame", nil, d)
  d.lock:SetPoint("TOPLEFT", 0, 0)
  d.lock:EnableMouse(true)
  d.lock.shade = d.lock:CreateTexture(nil, "OVERLAY")
  d.lock.shade:SetAllPoints()
  d.lock.shade:SetColorTexture(0.04, 0.03, 0.02, 0.5)
  d.lock:Hide()
  d.dropBox = CreateFrame("Frame", nil, d, "BackdropTemplate")
  ES.UI.RowStyle(d.dropBox)
  d.dropBox:SetBackdropColor(GOLD[1], GOLD[2], GOLD[3], 0.35)
  d.dropBox:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
  d.dropBox:Hide()
  local g = CreateFrame("Frame", nil, page, "BackdropTemplate")
  g:SetSize(220, 34)
  ES.UI.RowStyle(g)
  g:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER_HOVER))
  g:SetFrameStrata("TOOLTIP")
  g:SetAlpha(0.9)
  g.name = ES.UI.Label(g, "", "GameFontNormal")
  g.name:SetPoint("LEFT", 10, 0)
  g.name:SetPoint("RIGHT", -10, 0)
  g.name:SetJustifyH("LEFT")
  g.name:SetWordWrap(false)
  g:Hide()
  page.goldGhost = g

  page.edit = CreateFrame("Button", nil, page.bar, "UIPanelButtonTemplate")
  page.edit:SetSize(100, 22)
  page.edit:SetPoint("LEFT", 0, 0)
  page.edit:SetScript("OnClick", function() W.SetEdit(page, not page.goldEdit) end)
  page.editReset = CreateFrame("Button", nil, page.bar, "UIPanelButtonTemplate")
  page.editReset:SetSize(190, 22)
  page.editReset:SetPoint("LEFT", page.edit, "RIGHT", 8, 0)
  page.editReset:SetText(L["Volver a los de inicio"])
  page.editReset:SetScript("OnClick", function()
    W.Reset()
    page.goldOrder = nil
    ES:RenderGold()
  end)
  -- Al cambiar de pestaña o cerrar la ventana: sin arrastre a medias y fuera del modo editar
  page:HookScript("OnHide", function()
    W.StopDrag(page, false)
    W.CloseSettings(page)
    page.goldEdit, page.goldOrder = nil, nil
  end)
end

-- Los botones según la vista: on = la portada con datos
function W.UpdateBar(page, on)
  local edit = on and page.goldEdit or false
  page.edit:SetShown(on)
  page.edit:SetText(edit and (L["Hecho"] .. " " .. READY) or L["Editar"])
  page.editReset:SetShown(edit and not W.IsUntouched())
  -- (el periodo y Movimientos de oro, en su sitio, apagados y sin clics)
  if edit and not page.barLock then
    local lock = CreateFrame("Frame", nil, page.bar)
    lock:SetPoint("TOPLEFT", page.range, "TOPLEFT", -2, 2)
    lock:SetPoint("BOTTOMRIGHT", page.action, "BOTTOMRIGHT", 2, -2)
    lock:EnableMouse(true)
    lock.shade = lock:CreateTexture(nil, "OVERLAY")
    lock.shade:SetAllPoints()
    lock.shade:SetColorTexture(0.04, 0.03, 0.02, 0.5)
    lock:SetFrameLevel((tonumber(page.bar:GetFrameLevel()) or 1) + 20)
    page.barLock = lock
  end
  if page.barLock then page.barLock:SetShown(edit and true or false) end
end
