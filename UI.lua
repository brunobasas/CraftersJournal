local _, ES = ...
local L = ES.L

local GOLD_ICON   = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

local function OwnCoinString(copper)
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. GOLD_ICON end
  if s > 0 then parts[#parts + 1] = s .. SILVER_ICON end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. COPPER_ICON end
  return table.concat(parts, " ")
end

-- Cada número pegado a su moneda: el cliente ruso pone un espacio entre el número y el
-- icono, y al partir la línea la moneda se quedaba sola en la siguiente. El espacio
-- entre monedas se queda (ahí sí se puede partir). La función del juego se busca en
-- cada llamada (las pruebas ponen una con espacios)
local function CoinString(copper)
  local game = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString or OwnCoinString
  return (game(copper):gsub("%s+|T", "|T"))
end

-- Opción «Ocultar el cobre cuando hay oro» (ES.db.hideCopper; Bruno, 2026-12-12; activada por defecto: false = desactivada): desde 1
-- de oro, redondeado a la plata. En todo el addon: lo usan Money y MoneyInline
function ES.HideCopper(copper)
  if ES.db and ES.db.hideCopper ~= false and math.abs(copper) >= 10000 then
    local sign = copper < 0 and -1 or 1
    return sign * math.floor(math.abs(copper) / 100 + 0.5) * 100
  end
  return copper
end

local function Money(copper)
  copper = tonumber(copper)
  -- Sin cantidad, NaN (no es igual a sí mismo) o infinito: una raya, no un error
  if not copper or copper ~= copper or copper == math.huge or copper == -math.huge then
    return "|cff888888—|r"
  end
  copper = math.floor(copper + 0.5)
  copper = ES.HideCopper(copper)
  -- GetCoinTextureString solo acepta positivos (con negativos daba error: registro de
  -- errores de la 0.44, aviso de ruta que cuesta más): el signo va delante
  if copper < 0 then return "-" .. CoinString(-copper) end
  return CoinString(copper)
end
ES.Money = Money

-- Precio exacto, siempre con cobres, aunque esté «Ocultar el cobre cuando hay oro»: para
-- los precios de anunciar y la más barata de la AH. Con el cobre oculto, 31g 0s 93c salía
-- «31g 1s» y parecía que se anunciaba por encima de la más barata (Bruno, 14-12)
function ES.MoneyExact(copper)
  copper = tonumber(copper)
  if not copper or copper ~= copper or copper == math.huge or copper == -math.huge then return Money(copper) end
  copper = math.floor(copper + 0.5)
  if copper < 0 then return "-" .. CoinString(-copper) end
  return CoinString(copper)
end

-- Dinero dentro de un texto de letra más pequeña (las citas de la ruta): los
-- iconos del juego quedan altos, así que se bajan `offsetY` píxeles
function ES.MoneyInline(copper, offsetY)
  copper = math.floor((copper or 0) + 0.5)
  copper = ES.HideCopper(copper)
  local function Icon(name) return string.format("|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:%d|t", name, offsetY or 0) end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. Icon("Gold") end
  if s > 0 then parts[#parts + 1] = s .. Icon("Silver") end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. Icon("Copper") end
  return table.concat(parts, " ")
end

-- «hace unos segundos», «hace 25 min», «hace 30 h» (hasta 48 h), «hace 3 días»; siempre hacia abajo. El mismo
-- formato que la web y la app (fresh-community-scan): con el corte en 48 h nunca sale «hace 1 días»
local function TimeAgo(t)
  local d = time() - t
  if d < 60 then return L["hace unos segundos"] end
  if d < 3600 then return string.format(L["hace %d min"], math.floor(d / 60)) end
  if d < 48 * 3600 then return string.format(L["hace %d h"], math.floor(d / 3600)) end
  return string.format(L["hace %d días"], math.floor(d / 86400))
end
ES.TimeAgo = TimeAgo -- (también el estado de los precios al anunciar, Ledger.lua)

---------------------------------------------------------------------------
-- Panel principal
---------------------------------------------------------------------------
local main
local TABS_W = 55 -- las pestañas de la derecha, por fuera de la ventana
local PAGE_MARGIN = 14 -- margen negro de las páginas a los lados y abajo

-- Escalar arrastrando la esquina inferior derecha: toda la ventana se amplía o
-- reduce a la vez (mismo factor en ancho y alto). La esquina superior izquierda
-- se queda donde está. La escala se recuerda en ES.db[dbKey]. Lo usan la ventana
-- principal (frameScale) y la de opciones (optionsScale, Options.lua). En la principal la
-- esquina estira (ES.AddStretch) y escala con Mayús (Bruno 25-12: tiraba de la esquina)
-- normalW, normalH: lo que ocupa a tamaño normal; ampliada, no pasa de la pantalla
function ES.AddScaleGrip(f, dbKey, normalW, normalH)
  local BASE_W, BASE_H = f:GetWidth(), f:GetHeight() -- (las de ahora: ES.AddStretch las cambia)
  local MIN_SCALE, MAX_SCALE = 0.8, 1.8 -- (0.8: más pequeña no se leía, Bruno 25-12)
  -- Los límites, solo al escalar con el ratón. `from`: la escala al empezar, que si ya estaba
  -- fuera de ellos se respeta (sin saltos; de ahí solo se puede ir hacia dentro)
  local function Clamp(scale, from)
    local fits = math.min((tonumber(UIParent:GetWidth()) or 0) / normalW, (tonumber(UIParent:GetHeight()) or 0) / normalH)
    return math.max(math.min(MIN_SCALE, from), math.min(math.max(math.min(MAX_SCALE, math.max(1, fits)), from), scale))
  end
  -- La guardada se deja como está (Bruno 25-12: al actualizar «no le cambiamos el tamaño»): solo
  -- los topes de siempre, 0.6 y 1.8
  local savedScale = tonumber(ES.db[dbKey])
  if savedScale then f:SetScale(math.min(MAX_SCALE, math.max(0.6, savedScale))) end

  f.resize = CreateFrame("Button", nil, f)
  f.resize:SetSize(16, 16)
  f.resize:SetPoint("BOTTOMRIGHT", -8, 8)
  f.resize:SetFrameLevel(f:GetFrameLevel() + 20)
  f.resize:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  f.resize:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  f.resize:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

  -- Escala para que la esquina inferior derecha quede bajo el ratón
  local function ScaleToCursor(left, top, from)
    local ui = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    x, y = x / ui, y / ui
    local scale = math.max((x - left) / BASE_W, (top - y) / BASE_H)
    scale = Clamp(scale, from)
    f:SetScale(scale)
    -- Los desplazamientos van en la escala del propio marco
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
  end

  f.resize:SetScript("OnMouseDown", function(self, button)
    if button ~= "LeftButton" then return end
    if f.startStretch then ES:StretchTipSeen() end -- (ya sabe usarla)
    if f.startStretch and not (IsShiftKeyDown and IsShiftKeyDown()) then return f.startStretch(self) end
    -- Esquina superior izquierda en coordenadas de la pantalla (UIParent)
    local scale = f:GetScale()
    BASE_W, BASE_H = f:GetWidth(), f:GetHeight()
    local left, top = f:GetLeft() * scale, f:GetTop() * scale
    self:SetScript("OnUpdate", function() ScaleToCursor(left, top, scale) end)
  end)
  f.resize:SetScript("OnHide", function(self) -- (cerrada con Escape a mitad)
    if self.dragging then f.stopStretch(self) end
    self:SetScript("OnUpdate", nil)
  end)
  -- Tamaño normal: doble clic o clic derecho en la esquina, y el botón de las opciones
  local function Reset(self)
    self:SetScript("OnUpdate", nil)
    if f.resetStretch then f.resetStretch(self) end -- (en la principal, también el tamaño)
    local s = f:GetScale()
    local left, top = f:GetLeft(), f:GetTop()
    f:SetScale(1)
    if left and top then -- (sin colocar aún: se queda donde esté)
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * s, top * s)
    end
    ES.db[dbKey] = 1
    if f.fitSize then f.fitSize() end
  end
  function f.resetSize() Reset(f.resize) end
  f.resize:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then return Reset(self) end
    if self.dragging then return f.stopStretch(self) end
    self:SetScript("OnUpdate", nil)
    ES.db[dbKey] = math.floor(f:GetScale() * 100 + 0.5) / 100
    if f.fitSize then f.fitSize() end
  end)
  f.resize:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if f.startStretch then
      GameTooltip:AddLine(L["Arrastra para agrandar la ventana con la misma letra"])
      GameTooltip:AddLine(L["Mayús + arrastrar: ampliar o reducir todo"], 0.8, 0.8, 0.8)
    else
      GameTooltip:AddLine(L["Arrastra para ampliar o reducir la ventana"])
    end
    GameTooltip:AddLine(L["Clic derecho o doble clic: tamaño normal"], 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  f.resize:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.resize:SetScript("OnDoubleClick", Reset)
end

-- Estirar (stretch-main-window): la esquina hace la ventana más ancha y más alta, y el borde de
-- abajo, solo más alta, con la misma letra: caben más filas y más fichas. La esquina superior
-- izquierda se queda donde está. Lo elegido va en ES.db.frameWidth y frameHeight (nada con el
-- tamaño normal, que es el mínimo); si no cabe en la pantalla, se ve al que quepa sin perderlo
local STRETCH_EVERY = 0.05 -- s entre dos cambios al arrastrar (la Calculadora se repinta con cada uno)
local FIT_AFTER = 0.15     -- s con el ancho quieto para recolocar la página (Farmeo repinta entera)
function ES.AddStretch(f, minW, minH)
  -- (el tamaño de verdad, sin copia: el juego guarda el de las ventanas movidas y se lo devuelve)
  local function Width() return math.floor((tonumber(f:GetWidth()) or minW) + 0.5) end
  local function Height() return math.floor((tonumber(f:GetHeight()) or minH) + 0.5) end
  local function SetTo(w, h)
    local scale = f:GetScale()
    local roomW = (tonumber(UIParent:GetWidth()) or 0) / scale - TABS_W
    local roomH = (tonumber(UIParent:GetHeight()) or 0) / scale
    w = math.floor(math.max(minW, math.min(roomW, w)) + 0.5)
    h = math.floor(math.max(minH, math.min(roomH, h)) + 0.5)
    if w ~= Width() then f:SetWidth(w) end
    if h ~= Height() then f:SetHeight(h) end
  end
  -- Cuánto más ancha que la normal, y la página a la vista recolocada si ha cambiado
  -- (page.fit; las que no se ven se pintan al abrirse)
  function f.extraWidth() return math.max(0, Width() - minW) end
  local fitted = 0
  local function FitPage()
    local extra = f.extraWidth()
    if extra == fitted then return end
    fitted = extra
    for _, page in pairs(f.pages or {}) do
      if page.fit and page:IsVisible() then page.fit(page) end
    end
  end
  function f.fitSize()
    SetTo(tonumber(ES.db.frameWidth) or minW, tonumber(ES.db.frameHeight) or minH)
    FitPage()
  end

  -- Anclada por arriba a la izquierda, para que crezca hacia abajo y hacia la derecha (los
  -- desplazamientos, en su propia escala)
  local function PinTop()
    local left, top = f:GetLeft(), f:GetTop()
    if not (left and top) then return end -- (sin colocar aún)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end

  local b = CreateFrame("Button", nil, f)
  f.stretch = b
  b:SetPoint("BOTTOMLEFT", 14, 2)
  b:SetPoint("BOTTOMRIGHT", -28, 2) -- (sin tapar la esquina)
  b:SetHeight(11)
  b:SetFrameLevel(f:GetFrameLevel() + 20)
  local mark = b:CreateTexture(nil, "ARTWORK")
  mark:SetSize(90, 4)
  mark:SetPoint("CENTER", 7, 0) -- (el centro de la ventana)
  local function Tint(hover) mark:SetColorTexture(0.80, 0.62, 0.26, hover and 1 or 0.85) end
  Tint(false)

  local function Cursor()
    local x, y = GetCursorPosition()
    local scale = f:GetEffectiveScale()
    return x / scale, y / scale
  end
  local function Stop(self)
    if not self.dragging then return end
    self.dragging = nil
    self:SetScript("OnUpdate", nil)
    -- (el borde de abajo no toca el ancho elegido, aunque ahora no quepa)
    if self ~= b then ES.db.frameWidth = Width() > minW and Width() or nil end
    ES.db.frameHeight = Height() > minH and Height() or nil
    FitPage()
  end
  -- (self: el tirador, el borde de abajo o la esquina)
  local function Start(self)
    PinTop()
    self.dragging = true
    local startX, startY = Cursor()
    local startW, startH, since, still = Width(), Height(), 0, 0
    self:SetScript("OnUpdate", function(_, elapsed)
      since = since + (elapsed or 0)
      if since < STRETCH_EVERY then return end
      local x, y = Cursor()
      local before = Width()
      SetTo(self == b and startW or startW + x - startX, startH + startY - y)
      still = Width() == before and still + since or 0
      since = 0
      if still >= FIT_AFTER then FitPage() end
    end)
  end
  local function Reset(self)
    Stop(self) -- (el segundo clic ya había empezado a arrastrar)
    PinTop()
    ES.db.frameWidth, ES.db.frameHeight = nil, nil
    f.fitSize()
  end
  f.startStretch, f.stopStretch, f.resetStretch = Start, Stop, Reset
  b:SetScript("OnMouseDown", function(self, button)
    if button ~= "LeftButton" then return end
    ES:StretchTipSeen()
    Start(self)
  end)
  b:SetScript("OnMouseUp", Stop)
  b:SetScript("OnHide", Stop) -- (cerrada con Escape a mitad)
  b:SetScript("OnDoubleClick", Reset)
  b:SetScript("OnEnter", function(self)
    Tint(true)
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    GameTooltip:AddLine(L["Arrastra para ver más filas"])
    GameTooltip:AddLine(L["Doble clic: tamaño normal"], 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() Tint(false) GameTooltip:Hide() end)
  f.fitSize()
end

-- La ventana principal, a su tamaño normal (el botón de las opciones); sin crear aún, lo guardado
function ES:ResetMainSize()
  if main then return main.resetSize() end
  self.db.frameScale, self.db.frameWidth, self.db.frameHeight = nil, nil, nil
end

-- Cuánto se ha ensanchado la ventana principal (ES.UI.WideWidth, ProfessionUI.lua)
function ES.ExtraWidth() return main and main.extraWidth() or 0 end

-- Window stacking: a toplevel window comes to the front of its strata when it (or a child of
-- it) is clicked, and goes behind when another one is, like the game's windows and other
-- addons'. This also brings it to the front when it is opened. A protected frame cannot be
-- raised in combat (none of ours is one, GitHub #11: the check is in case that changes)
function ES.RaiseWindow(f)
  if InCombatLockdown and InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
  f:Raise()
end

-- Where a window is in its strata: raising it does not change GetFrameLevel
function ES.StackLevel(f)
  return f.GetRaisedFrameLevel and f:GetRaisedFrameLevel() or f:GetFrameLevel()
end

-- A frame's left, right, bottom and top on screen, or nil
local function ScreenRect(f)
  local s = tonumber(f:GetEffectiveScale())
  local l, r = tonumber(f:GetLeft()), tonumber(f:GetRight())
  local b, t = tonumber(f:GetBottom()), tonumber(f:GetTop())
  if s and l and r and b and t then return l * s, r * s, b * s, t * s end
end

local function TakesMouse(f)
  return not (f.IsForbidden and f:IsForbidden()) and f:IsShown() and (f:IsMouseEnabled() or f:IsToplevel())
end

-- Is `f` drawn in front of `window`, up to HIGH (where the secure button over a row is)?
-- What is in a higher strata is above that button too
local function InFrontOf(f, window)
  if f == window or not TakesMouse(f) then return false end
  local strata = f:GetFrameStrata()
  if strata == "HIGH" then return true end
  return strata == window:GetFrameStrata() and ES.StackLevel(f) > ES.StackLevel(window)
end

-- The secure button over a row is not part of its window, so it must not reach where another
-- window covers the row. Returns how much is covered at each end of the stretch around the
-- cursor (in the row's units), or nil if the cursor is on a covered part. `skip`: the button
function ES.CoveredEnds(row, window, skip)
  local left, right, bottom, top = ScreenRect(row)
  if not left then return 0, 0 end
  local x = GetCursorPosition()
  local from, to, under = left, right, false
  local function Block(f)
    local l, r, b, t = ScreenRect(f)
    if not l or t <= bottom or b >= top or r <= from or l >= to then return end
    if r <= x then from = r elseif l > x then to = l else under = true end
  end
  local function Check(f)
    if f == skip or not InFrontOf(f, window) then return end
    Block(f)
    -- (and what it has docked outside itself, like a panel beside the Auction House)
    for _, child in ipairs({ f:GetChildren() }) do
      if TakesMouse(child) then Block(child) end
    end
  end
  -- (pcall: other addons' and the game's frames, some of which refuse to be measured)
  for _, f in ipairs({ UIParent:GetChildren() }) do pcall(Check, f) end
  -- (the window's own first-time tips lie over the rows too)
  if window.stretchTip and window.stretchTip:IsShown() then Block(window.stretchTip) end
  if window.farmTip and window.farmTip:IsShown() then Block(window.farmTip) end
  if under then return nil end
  local s = tonumber(row:GetEffectiveScale())
  return (from - left) / s, (right - to) / s
end

local MAIN_W, MAIN_H = 840, 612 -- el tamaño normal
local function CreateMainFrame()
  local f = CreateFrame("Frame", "CraftersJournalMainFrame", UIParent, "BackdropTemplate")
  f:SetSize(MAIN_W, MAIN_H)
  -- Marco de roca oscura con borde de diálogo del juego
  f:SetBackdrop({
    bgFile = "Interface\\FrameGeneral\\UI-Background-Rock",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 16, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
  })
  f:SetBackdropColor(0.045, 0.042, 0.037, 0.99)
  f:SetPoint("CENTER")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  -- MEDIUM, like the game's windows: in HIGH it stayed above them and above TradeSkillMaster
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true) -- (other windows can go in front of it: ES.RaiseWindow)
  f:Hide()
  tinsert(UISpecialFrames, "CraftersJournalMainFrame") -- cerrar con Escape

  -- Cabecera: Informar, título e idioma (HeaderUI.lua)
  ES:CreateHeader(f)

  -- Escalar con Mayús y arrastrando la esquina (ES.AddScaleGrip): la escala va en ES.db.frameScale
  ES.AddScaleGrip(f, "frameScale", MAIN_W + TABS_W, MAIN_H)
  -- Y más grande, con la misma letra, arrastrando la esquina o el borde de abajo
  ES.AddStretch(f, MAIN_W, MAIN_H)

  -- Navegación: la portada (tarjetas) y una página por tarjeta. Encima de la
  -- página, el título y "Volver" a la portada
  -- Flechas a los lados, como "Mazmorras" en el diario: la profesión anterior y la
  -- siguiente (en Subir profesiones y en la colección de recetas)
  local function Arrow(dir)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(26, 26)
    local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. (dir < 0 and "Prev" or "Next") .. "Page-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", function() ES:SelectSiblingPage(dir) end)
    b:SetScript("OnEnter", function(self)
      local key = ES:SiblingPage(dir)
      if not key then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(dir < 0 and L["Profesión anterior"] or L["Profesión siguiente"])
      GameTooltip:AddLine(f.pageTitles[key] or key, 1, 1, 1)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  f.prevPage = Arrow(-1)
  f.prevPage:SetPoint("TOPLEFT", 14, -57) -- con aire encima (cabecera) y debajo (la página)
  f.back = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.back:SetSize(130, 24)
  f.back:SetPoint("LEFT", f.prevPage, "RIGHT", 2, 0)
  f.back:SetText(L["Profesiones"])
  f.back:SetScript("OnClick", function() ES:SelectPage(f.backTarget or "home") end)
  f.nextPage = Arrow(1)
  f.nextPage:SetPoint("LEFT", f.back, "RIGHT", 2, 0)

  f.navTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  f.navTitle:SetJustifyH("LEFT")

  -- Working Overtime activo (talento de legado, ES:UpdateSkillUpBonus): su icono y una
  -- etiqueta junto al título, en las páginas de rutas. Su tooltip dice si las rutas lo
  -- cuentan (ES.COUNT_OVERTIME) o, si no, que comprar por tramos lo compensa
  local ot = CreateFrame("Frame", nil, f)
  ot:SetSize(200, 22)
  ot:EnableMouse(true)
  ot.icon = ot:CreateTexture(nil, "ARTWORK")
  ot.icon:SetSize(20, 20)
  ot.icon:SetPoint("LEFT", 0, 0)
  ot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  ot.label = ot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ot.label:SetPoint("LEFT", ot.icon, "RIGHT", 6, 0)
  ot:SetScript("OnEnter", function(self)
    local rank = ES.overtimeRank or 0
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Working Overtime", 1, 0.82, 0)
    local bonus = rank * ES.OVERTIME_PER_RANK
    GameTooltip:AddLine(string.format(L["Talento de legado, rango %d/5: +%d%% de probabilidad de subir punto en las recetas amarillas y verdes."],
      rank, math.floor(bonus * 100 + 0.5)), 1, 1, 1, true)
    if ES.COUNT_OVERTIME then
      GameTooltip:AddLine(L["Las rutas lo cuentan: piden menos fabricaciones en los pasos amarillos y verdes."], 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(L["Las rutas aún no lo cuentan: no se sabe con certeza cómo lo aplica el juego. Con él necesitarás algo menos de fabricaciones de las que dice la ruta en los pasos amarillos y verdes."], 1, 0.82, 0, true)
      GameTooltip:AddLine(L["Por eso compensa comprar por tramos (lo que hace la Lista de compra por defecto): cada tramo compra solo lo suyo y el siguiente cuenta lo que te sobró, así que como mucho te sobra algo de un tramo."], 0.5, 0.8, 1, true)
    end
    GameTooltip:Show()
  end)
  ot:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ot:Hide()
  f.overtime = ot

  f.pages, f.pageTitles = {}, {}
  local function AddPage(key, title)
    -- Márgenes negros a los lados y abajo, como el diario de mazmorras
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", PAGE_MARGIN, -94)
    page:SetPoint("BOTTOMRIGHT", -PAGE_MARGIN, PAGE_MARGIN)
    page:Hide()
    f.pages[key], f.pageTitles[key] = page, title
    return page
  end
  f.AddPage = AddPage

  ES:CreateHomePage(AddPage("home", L["Subir profesiones"]))
  ES:CreateEarnPage(AddPage("money", ""))
  -- (Farmeo, solo si su módulo ya está cargado; si no, la página se hace al abrir la pestaña:
  -- ES:SelectPage y ES.LoadFarm, split-farming-module)
  if ES.FarmEnabled() then ES:CreateFarmPage(AddPage("farm", "")) end
  ES:CreateInventoryPage(AddPage("inventory", ""))
  ES:CreateInvestPage(AddPage("invest", ""))
  ES:CreateInvestItemPage(AddPage("investItem", ""))
  ES:CreateGoldPage(AddPage("gold", ""))
  ES:CreateFavorPage(AddPage("favor", ""))
  ES:CreateCalculatorPage(AddPage("calc", ""))
  ES:CreateShoppingPage(AddPage("shopping", ""))
  ES:CreatePatternsPage(AddPage("patterns", L["Colección de recetas"]))
  for _, prof in ipairs(ES.PROFESSIONS) do
    if ES.Data[prof.key] then ES:CreatePatternPage(AddPage("pattern:" .. prof.key, ES:ProfLabel(prof.key)), prof.key) end
  end

  -- Al abrir el panel se vuelve a donde estabas en esta sesión (la última página; en
  -- una profesión, también su vista), salvo que se pida otra. Solo en la sesión: con
  -- otro personaje (o al volver a entrar) se empieza en la portada
  -- El botón de la estrella sobre una fila (Waypoints.lua) no se queda flotando
  f:HookScript("OnHide", function() ES.Waypoints.ReleaseHover() end)
  -- Cerrada un rato, fuera las cachés que se rehacen al momento (ES:ScheduleIdleRelease)
  f:HookScript("OnHide", function() ES:ScheduleIdleRelease() end)
  f:SetScript("OnShow", function(self)
    self.fitSize() -- (la pantalla pudo cambiar)
    ES.Jobs.Resume() -- rutas pendientes de cuando estaba cerrada (Jobs.lua)
    -- (el de la cabecera, también según el modo de Auctionator, que pudo cambiar)
    ES:PlaceScanButtons()
    ES:RefreshScanButtons()
    -- (la primera vez en la sesión, la pestaña de arriba: ES.Tabs, se elige en opciones)
    ES:SelectPage(self.openPage or ES.sessionPage or ES.Tabs.StartKey())
    self.openPage = nil
    ES:KeepTabsOnScreen() -- (sin pestañas a la vista no se puede cambiar de página)
    ES:RefreshStretchTip()
    ES.RaiseWindow(self)
  end)
  -- (el globo de la esquina, solo la primera vez que se abre)
  f:HookScript("OnHide", function(self)
    if self.stretchTip and self.stretchTip:IsShown() then ES:StretchTipSeen() end
  end)

  main = f
  ES:PlaceScanButtons() -- (el de la cabecera, salvo que se quitara en las opciones)
  -- Profesiones con datos: su página lleva el nombre en su propia cabecera
  for _, prof in ipairs(ES.PROFESSIONS) do
    if ES.Data[prof.key] then
      ES:CreateProfessionPage(AddPage(prof.key, ""), prof.key)
    end
  end
  ES:CreateSideTabs(f)
  return f
end

---------------------------------------------------------------------------
-- Pestañas laterales (a la derecha, como las del libro de hechizos)
---------------------------------------------------------------------------
-- Icono de "Subir profesiones": el del libro de profesiones de Forever (pico y
-- martillo). Es un icono propio de Forever, sin nombre de archivo: su número
ES.SKILLS_ICON = 8197101
local TABS = ES.Localize({
  -- La portada (Bruno 24-12), para todos: con la app de Windows y sin ella (27-12)
  { key = "gold",     label = "Mi oro",               icon = "Interface\\Icons\\INV_Box_02", -- (sin monedas: se confundía con Ganar dinero, Bruno 29-12)
    desc = "El oro de todos tus personajes: cuánto tienes, en qué lo ganas y en qué lo gastas." },
  { key = "home",     label = "Subir profesiones",    icon = "skills",
    desc = "Cómo subir cada profesión: la ruta más barata paso a paso." },
  -- (justo debajo de Subir profesiones: es lo que se usa al seguir una ruta)
  { key = "shopping", label = "Lista de compra",      icon = "Interface\\Icons\\INV_Misc_Note_01",
    desc = "Lo que pide tu ruta empezada (sale sola) y lo que añades desde Ganar dinero o la calculadora; con la AH abierta, se compra desde aquí." },
  { key = "money",    label = "Ganar dinero",         icon = "Interface\\Icons\\INV_Misc_Coin_02",
    desc = "Qué fabricar hoy con tus recetas porque da beneficio." },
  -- (solo con el módulo de Farmeo activado en la lista de addons, aunque aún no esté cargado:
  -- ES.FarmAvailable en Core.lua)
  { key = "farm",     label = "Farmeo",               icon = ES.FARM_ICON, available = function() return ES.FarmAvailable() end,
    desc = "Graba tus sesiones de farmeo: qué sacas en cada zona y cuánto vale por hora." },
  { key = "inventory", label = "Inventario",          icon = "Interface\\Icons\\INV_Misc_Bag_08",
    desc = "Qué vender de tus bolsas, dónde y cuánto sacas; y lo que ha subido de precio." },
  { key = "invest",   label = "Inversiones",          icon = ES.Invest.ICON,
    desc = "Tu cartera de inversiones en la AH: lo que compraste, a qué precio medio y cuánto ganas o pierdes con cada objeto." },
  { key = "favor",    label = "Merchant's Favor",     icon = "Interface\\Icons\\INV_Misc_Coin_17",
    desc = "Las Waylaid Crates: con qué llenar las tuyas y qué cajas de la AH dan el Favor más barato." },
  { key = "calc",     label = "Calculadora",          icon = "Interface\\Icons\\INV_Misc_Note_02",
    desc = "Cuánto ganas con una receta, como en una hoja de cálculo: guarda varios cálculos y escribe tus precios." },
  { key = "patterns", label = "Colección de recetas", icon = "Interface\\Icons\\INV_Scroll_03",
    desc = "Todas las recetas de cada profesión: cuántas tienes y dónde conseguir las demás." },
}, "label")
ES.Localize(TABS, "desc")
ES.TABS = TABS -- (la categoría Pestañas de las opciones: TabsOptionsUI.lua)

---------------------------------------------------------------------------
-- Orden y visibilidad de las pestañas: se eligen en las opciones, categoría Pestañas
-- (TabsOptionsUI.lua). Se guardan para la cuenta:
--   ES.db.tabOrder   = { "shopping", "home", ... }: el orden elegido (nada si es el de
--                      siempre, el de TABS)
--   ES.db.hiddenTabs = { [clave] = true }: las ocultas (nada si no hay ninguna)
-- Ocultar quita solo el icono: la página sigue abriéndose desde la AH, el asistente de
-- ruta... Siempre queda al menos una visible, y la primera visible es la de inicio
---------------------------------------------------------------------------
local Tabs = {}
ES.Tabs = Tabs

-- Las pestañas que existen ahora: las de TABS sin las apagadas (`available`, Farmeo).
-- Una apagada no existe para nada: ni en la ventana, ni en las opciones, ni en el orden
function Tabs.List()
  local out = {}
  for _, t in ipairs(TABS) do
    if not t.available or t.available() then out[#out + 1] = t end
  end
  return out
end

function Tabs.Info(key)
  for _, t in ipairs(Tabs.List()) do if t.key == key then return t end end
end

local function DefaultOrder()
  local out = {}
  for i, t in ipairs(Tabs.List()) do out[i] = t.key end
  return out
end

local function IndexOf(list, key)
  for i, k in ipairs(list) do if k == key then return i end end
end

-- Claves en el orden efectivo: el guardado, sin las que ya no existen y con las que
-- falten (pestañas nuevas de una versión posterior) tras la que las precede en el de
-- siempre (o la primera, si no las precede ninguna: Mi oro, Bruno 31-12)
function Tabs.Order()
  local saved = ES.db and ES.db.tabOrder
  if type(saved) ~= "table" then return DefaultOrder() end
  local out, seen = {}, {}
  for _, key in ipairs(saved) do
    if type(key) == "string" and not seen[key] and Tabs.Info(key) then
      out[#out + 1] = key
      seen[key] = true
    end
  end
  local tabs = Tabs.List()
  for i, t in ipairs(tabs) do
    if not seen[t.key] then
      local prev = i > 1 and IndexOf(out, tabs[i - 1].key)
      table.insert(out, prev and prev + 1 or 1, t.key)
      seen[t.key] = true
    end
  end
  return out
end

-- Las visibles, en orden. Nunca ninguna: si lo guardado las oculta todas (a mano o
-- roto), se ve la primera
function Tabs.Visible()
  local hidden = ES.db and type(ES.db.hiddenTabs) == "table" and ES.db.hiddenTabs or {}
  local order, out = Tabs.Order(), {}
  for _, key in ipairs(order) do
    if not hidden[key] then out[#out + 1] = key end
  end
  if #out == 0 then out[1] = order[1] end
  return out
end

function Tabs.IsHidden(key)
  return Tabs.Info(key) ~= nil and not IndexOf(Tabs.Visible(), key)
end

-- La pestaña en la que se abre el addon (la primera visible)
-- (sin la app, si Mi oro es la primera se abre en la siguiente, la de siempre: quien viene a subir
-- profesiones no nota el cambio. Tampoco quien ordenó sus pestañas antes de que existiera Mi oro: en la que eligió)
function Tabs.StartKey()
  local list = Tabs.Visible()
  local saved = ES.db and ES.db.tabOrder
  local unplaced = type(saved) == "table" and not IndexOf(saved, "gold")
  if list[1] == "gold" and list[2] and (unplaced or not ES.HasApp()) then return list[2] end
  return list[1]
end

-- Aplica lo elegido: las pestañas de la ventana principal, si ya existe
local function Apply()
  if ES.LayoutTabs then ES:LayoutTabs() end
end

-- Guarda un orden (nada si es el de siempre)
local function SaveOrder(order)
  local default = DefaultOrder()
  local same = #order == #default
  for i = 1, #default do if order[i] ~= default[i] then same = false end end
  ES.db.tabOrder = (not same) and order or nil
end

-- Mueve la pestaña del puesto `from` al `to` (en el orden efectivo). Sin cambio real
-- (mismo puesto o fuera de la lista) no hace nada y devuelve false
function Tabs.Move(from, to)
  local order = Tabs.Order()
  local n = #order
  if type(from) ~= "number" or type(to) ~= "number" or from < 1 or from > n or to < 1 or to > n or from == to then
    return false
  end
  table.insert(order, to, table.remove(order, from))
  SaveOrder(order)
  Apply()
  return true
end

-- Oculta (on) o vuelve a mostrar una pestaña. No deja ocultar la última visible:
-- devuelve false, "last"
function Tabs.SetHidden(key, on)
  if not Tabs.Info(key) then return false end
  local db = ES.db
  if on then
    if Tabs.IsHidden(key) then return true end
    if #Tabs.Visible() <= 1 then return false, "last" end
    if type(db.hiddenTabs) ~= "table" then db.hiddenTabs = {} end
    db.hiddenTabs[key] = true
    ES:LeaveTab(key)
  elseif type(db.hiddenTabs) == "table" then
    db.hiddenTabs[key] = nil
    if next(db.hiddenTabs) == nil then db.hiddenTabs = nil end
  end
  Apply()
  return true
end

-- El orden de siempre, con todas visibles
function Tabs.Reset()
  ES.db.tabOrder, ES.db.hiddenTabs = nil, nil
  Apply()
end

-- Arrastrar una fila (TabsOptionsUI.lua): `mids` son las alturas del centro de cada
-- fila de arriba abajo (decrecen: la pantalla cuenta hacia arriba) y `y` la del ratón.
-- Devuelve el hueco donde cae: 1 = encima de la primera, #mids + 1 = debajo de la última
function Tabs.DropIndex(y, mids)
  local gap = 1
  for _, mid in ipairs(mids) do
    if y < mid then gap = gap + 1 end
  end
  return gap
end

-- Puesto final de la fila `from` soltada en el hueco `gap` (para Tabs.Move): al
-- quitarla de su sitio, los huecos de debajo suben uno
function Tabs.GapToIndex(from, gap)
  if gap > from then return gap - 1 end
  return gap
end

-- Pestaña a la que pertenece cada página, y adónde vuelve "Volver"
local function TabOf(key)
  if key:match("^pattern:") then return "patterns", "patterns" end
  if key == "investItem" then return "invest", "invest" end -- detalle de una inversión
  if ES.Data[key] then return "home", "home" end -- página de una profesión
  return key, nil
end

-- Pestaña idéntica a las del libro de profesiones de Forever (medidas leídas del
-- juego sobre ProfessionsFrame): botón de 55x55; marco
-- "common-sidetab" de 55x60 centrado; icono de 50x50 desplazado -4 px y recortado
-- 1/32 por borde; seleccionada = "common-sidetab-selected" dos veces (normal y
-- sumado); ratón encima = "common-sidetab-hover". La primera, 60 px bajo la esquina
-- superior derecha; las demás, 2 px por debajo de la anterior.
local TAB_SIZE, TAB_GAP, TAB_TOP = 55, 2, -60

local function Atlas(tex, name, w, h)
  local ok = tex.SetAtlas and tex:SetAtlas(name)
  tex:SetSize(w, h)
  return ok
end

local function CreateTab(parent, icon)
  local tab = CreateFrame("Button", nil, parent)
  tab:SetSize(TAB_SIZE, TAB_SIZE)
  local bg = tab:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("CENTER")
  local hasAtlas = Atlas(bg, "common-sidetab", 55, 60)
  tab.icon = tab:CreateTexture(nil, "ARTWORK")
  tab.icon:SetSize(50, 50)
  tab.icon:SetPoint("CENTER", -4, 0)
  tab.icon:SetTexture(icon)
  tab.icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
  tab.selected = {}
  for _, blend in ipairs({ "BLEND", "ADD" }) do
    local sel = tab:CreateTexture(nil, "OVERLAY")
    sel:SetPoint("CENTER")
    Atlas(sel, "common-sidetab-selected", 55, 60)
    sel:SetBlendMode(blend)
    sel:Hide()
    tab.selected[#tab.selected + 1] = sel
  end
  local hover = tab:CreateTexture(nil, "HIGHLIGHT")
  hover:SetPoint("CENTER")
  Atlas(hover, "common-sidetab-hover", 55, 60)
  -- Cliente sin esos atlas: marco y brillos clásicos del libro de hechizos
  if not hasAtlas then
    bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    bg:SetSize(64, 64)
    bg:ClearAllPoints()
    bg:SetPoint("TOPLEFT", -3, 11)
    for _, sel in ipairs(tab.selected) do sel:SetTexture("Interface\\Buttons\\CheckButtonHilight") sel:SetBlendMode("ADD") end
    hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hover:SetBlendMode("ADD")
  end
  function tab:SetChecked(on)
    for _, sel in ipairs(self.selected) do sel:SetShown(on and true or false) end
  end
  return tab
end

-- Avisa de que algo nuevo ha llegado a una pestaña (la Lista de compra al añadir un
-- tramo): la pestaña brilla unos segundos y, si sound, suena el de las monedas
function ES:FlashTab(key, sound)
  if sound and PlaySound then
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_BACKPACK_COIN_OK or 891)
  end
  if not main or not main.tabs then return end
  for _, tab in ipairs(main.tabs) do
    if tab.key == key then
      if not tab.flash then
        tab.flash = tab:CreateTexture(nil, "OVERLAY")
        tab.flash:SetAllPoints(tab.icon)
        tab.flash:SetColorTexture(1, 0.82, 0.25, 1)
        tab.flash:SetBlendMode("ADD")
        tab.flash:SetAlpha(0)
        local ag = tab.flash:CreateAnimationGroup()
        local up = ag:CreateAnimation("Alpha")
        up:SetFromAlpha(0) up:SetToAlpha(0.55) up:SetDuration(0.35) up:SetOrder(1)
        local down = ag:CreateAnimation("Alpha")
        down:SetFromAlpha(0.55) down:SetToAlpha(0) down:SetDuration(0.35) down:SetOrder(2)
        -- (SetLooping: SetLoopType no existe y daba error cada vez, sin brillo)
        ag:SetLooping("REPEAT")
        tab.flashAnim = ag
      end
      tab.flashAnim:Stop()
      tab.flashAnim:Play()
      tab.flashing = true -- (para pruebas)
      C_Timer.After(2.8, function() if tab.flashAnim then tab.flashAnim:Stop() tab.flash:SetAlpha(0) end tab.flashing = nil end)
    end
  end
end

---------------------------------------------------------------------------
-- Pestañas nuevas: Mi oro (gold-tab-first) y Farmeo (farm-tab-new-badge). Hasta abrirla una
-- vez, la pestaña lleva la etiqueta «NUEVO» y, con la ventana abierta, un globo a su lado la
-- señala (uno a la vez, en el orden de NEW_TABS). Abrirla (pestaña, globo, /cj farm...) quita
-- las dos cosas para siempre (ES.db.goldTabSeen y farmTabSeen, de la cuenta); la X del globo,
-- solo el globo (goldTipClosed, farmTipClosed). Nada con Farmeo apagado (ES.FarmEnabled) ni con
-- la pestaña oculta en Opciones > Pestañas
---------------------------------------------------------------------------
local TIP_W, TIP_PAD = 230, 10

local NEW_TABS = {
  { key = "gold", title = "Mi oro", text = "De dónde viene tu oro y en qué se va, con todos tus personajes. Haz clic para verlo." },
  { key = "farm", title = "Farmeo", text = "Dónde farmear oro y cuánto da cada sitio por hora. Haz clic para verlo." },
}

local function SideTab(f, key)
  for _, tab in ipairs(f and f.tabs or {}) do if tab.key == key then return tab end end
end

-- La cinta roja con borde dorado: en la esquina de arriba a la derecha del icono de la
-- pestaña y junto al título del globo
local function CreateNewBadge(parent)
  local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  b:SetFrameLevel(parent:GetFrameLevel() + 5)
  b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  b:SetBackdropColor(0.78, 0.10, 0.06, 1)
  b:SetBackdropBorderColor(1, 0.82, 0.25, 1)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER", 0, 0)
  b.text:SetText(L["NUEVO"])
  local w = b.text:GetStringWidth()
  b:SetSize(math.max(34, (tonumber(w) or 0) + 8), 15)
  -- Late despacio, para que se vea entre los iconos sin molestar
  local ag = b:CreateAnimationGroup()
  local down = ag:CreateAnimation("Alpha")
  down:SetFromAlpha(1) down:SetToAlpha(0.55) down:SetDuration(0.9) down:SetOrder(1)
  local up = ag:CreateAnimation("Alpha")
  up:SetFromAlpha(0.55) up:SetToAlpha(1) up:SetDuration(0.9) up:SetOrder(2)
  ag:SetLooping("REPEAT")
  b.pulse = ag
  return b
end

-- Un globo: borde dorado como el banner del asistente y una flecha hacia lo que señala (la
-- coloca quien lo usa). o = { title, text, width, badge (con «NUEVO»), onClick, onClose (la X) }
local function CreateTip(f, o)
  local width = o.width or TIP_W
  local tip = CreateFrame("Button", nil, f, "BackdropTemplate")
  tip:SetFrameLevel(f:GetFrameLevel() + 40)
  tip:SetWidth(width)
  tip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  tip:SetBackdropColor(0.10, 0.08, 0.04, 0.97)
  tip:SetBackdropBorderColor(1, 0.82, 0.25, 1)
  local hl = tip:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 3, -3)
  hl:SetPoint("BOTTOMRIGHT", -3, 3)
  hl:SetColorTexture(1, 0.82, 0.25, 0.08)
  tip.title = tip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  tip.title:SetPoint("TOPLEFT", TIP_PAD, -TIP_PAD)
  tip.title:SetJustifyH("LEFT")
  tip.title:SetText(o.title)
  local titleH = 14
  if o.badge then
    tip.badge = CreateNewBadge(tip)
    tip.badge:SetPoint("LEFT", tip.title, "RIGHT", 6, 0)
  else
    -- (un título largo: hasta la X, y en dos líneas si no cabe)
    tip.title:SetWidth(width - 2 * TIP_PAD - 14)
    tip.title:SetWordWrap(true)
    titleH = math.max(titleH, tonumber(tip.title:GetStringHeight()) or 0)
  end
  tip.text = tip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tip.text:SetPoint("TOPLEFT", tip.title, "BOTTOMLEFT", 0, -5)
  tip.text:SetWidth(width - 2 * TIP_PAD)
  tip.text:SetJustifyH("LEFT")
  tip.text:SetWordWrap(true)
  tip.text:SetText(o.text)
  local h = tonumber(tip.text:GetStringHeight()) or 0
  tip:SetHeight(TIP_PAD + titleH + 5 + math.max(h, 26) + TIP_PAD)
  tip.close = CreateFrame("Button", nil, tip, "UIPanelCloseButton")
  tip.close:SetSize(22, 22)
  tip.close:SetPoint("TOPRIGHT", 1, 1)
  tip.close:SetScript("OnClick", function() o.onClose(tip) end)
  tip:SetScript("OnClick", function() o.onClick(tip) end)
  -- La flecha: un rombo dorado medio tapado por el globo (con otro oscuro dentro)
  tip.arrow = CreateFrame("Frame", nil, f)
  tip.arrow:SetFrameLevel(f:GetFrameLevel() + 39)
  tip.arrow:SetSize(16, 16)
  local outer = tip.arrow:CreateTexture(nil, "ARTWORK")
  outer:SetAllPoints()
  outer:SetColorTexture(1, 0.82, 0.25, 1)
  local inner = tip.arrow:CreateTexture(nil, "OVERLAY")
  inner:SetPoint("CENTER")
  inner:SetSize(13, 13)
  inner:SetColorTexture(0.10, 0.08, 0.04, 1)
  if outer.SetRotation then
    outer:SetRotation(math.pi / 4)
    inner:SetRotation(math.pi / 4)
  else
    tip.arrow:SetAlpha(0) -- (sin girar sería un cuadrado: mejor sin flecha)
  end
  tip:SetScript("OnHide", function() tip.arrow:Hide() end)
  tip:SetScript("OnShow", function() tip.arrow:Show() end)
  tip:Hide()
  tip.arrow:Hide()
  return tip
end

-- El de una pestaña nueva: clic = la abre; X = no volver a enseñarlo
local function CreateNewTabTip(f, n)
  return CreateTip(f, { title = L[n.title], badge = true, text = L[n.text],
    onClick = function() ES:SelectPage(n.key) end,
    onClose = function(tip) ES.db[n.key .. "TipClosed"] = true tip:Hide() end })
end

---------------------------------------------------------------------------
-- El globo de la esquina (stretch-main-window, Bruno 25-12): una sola vez, al abrir la ventana,
-- dice que se puede agrandar y las dos formas. Se quita para siempre (ES.db.stretchTipSeen, de la
-- cuenta) al pulsarlo, con su X, al tirar de la esquina o del borde de abajo, o al cerrar la
-- ventana. Con Novedades delante, espera a que se cierre
---------------------------------------------------------------------------
function ES:StretchTipSeen()
  self.db.stretchTipSeen = true
  if main and main.stretchTip then main.stretchTip:Hide() end
end

-- Por fuera de la ventana (Bruno 25-12: «dentro no se ve bien»), a la derecha de la esquina y con
-- la punta hacia ella. Si no cabe en la pantalla, debajo de la esquina; y si tampoco, por dentro
local STRETCH_TIP_W, STRETCH_TIP_TOP = 300, 34 -- (34: justo bajo la última pestaña, con las 9)
local function PlaceStretchTip(tip)
  local right, bottom = tonumber(main:GetRight()), tonumber(main:GetBottom())
  local ratio = main:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local screenW = GetScreenWidth and tonumber(GetScreenWidth())
  local h = tonumber(tip:GetHeight()) or 0
  local side = "right"
  if right and screenW and (right + 12 + STRETCH_TIP_W) * ratio > screenW then
    side = (bottom or 0) >= h + 12 and "below" or "inside"
  end
  -- (a la derecha cuelga por debajo de la ventana: pegada abajo, sube lo que falte)
  local up = bottom and math.max(0, h - STRETCH_TIP_TOP - bottom) or 0
  if tip.side == side and tip.up == up then return end
  tip.side, tip.up = side, up
  tip:ClearAllPoints()
  tip.arrow:ClearAllPoints()
  if side == "right" then
    tip:SetPoint("TOPLEFT", main, "BOTTOMRIGHT", 12, STRETCH_TIP_TOP + up)
    tip.arrow:SetPoint("CENTER", main, "BOTTOMRIGHT", 12, 16)
  elseif side == "below" then
    tip:SetPoint("TOPRIGHT", main, "BOTTOMRIGHT", 0, -10)
    tip.arrow:SetPoint("CENTER", tip, "TOPRIGHT", -16, 0)
  else
    tip:SetPoint("BOTTOMRIGHT", main.resize, "TOPRIGHT", 8, 12)
    tip.arrow:SetPoint("CENTER", tip, "BOTTOMRIGHT", -16, 0)
  end
end

function ES:RefreshStretchTip()
  if not main or self.db.stretchTipSeen then return end
  local news = ES.WhatsNewFrame and ES.WhatsNewFrame()
  local on = main:IsShown() and not (news and news:IsShown())
  local tip = main.stretchTip
  if on and not tip then
    local function Seen() ES:StretchTipSeen() end
    tip = CreateTip(main, { width = STRETCH_TIP_W, title = L["Ahora puedes agrandar la ventana"],
      text = L["Arrastra esta esquina: caben más cosas, con la misma letra."] .. "\n"
        .. L["Mayús + arrastrar: se amplía todo, también la letra."],
      onClick = Seen, onClose = Seen })
    -- (la ventana se puede mover, o ponerla la AH a su lado, con el globo puesto)
    local wait = 0
    tip:SetScript("OnUpdate", function(_, dt)
      wait = wait + (dt or 0)
      if wait >= 0.2 then wait = 0 PlaceStretchTip(tip) end
    end)
    main.stretchTip = tip
  end
  if on then PlaceStretchTip(tip) end
  if tip then tip:SetShown(on) end
end

-- Coloca el globo a la derecha de la pestaña (a la izquierda si ahí no cabe en pantalla)
local function PlaceNewTabTip(tip, tab)
  tip:ClearAllPoints()
  tip.arrow:ClearAllPoints()
  local right = tab:GetRight()
  local width = GetScreenWidth and GetScreenWidth()
  local ratio = (tab.GetEffectiveScale and UIParent and UIParent.GetEffectiveScale)
    and tab:GetEffectiveScale() / UIParent:GetEffectiveScale() or 1
  local left = type(right) == "number" and type(width) == "number" and (right + 12 + TIP_W) * ratio > width
  if left then
    tip:SetPoint("RIGHT", tab, "LEFT", -12, 0)
    tip.arrow:SetPoint("CENTER", tip, "RIGHT", 0, 0)
  else
    tip:SetPoint("LEFT", tab, "RIGHT", 10, 0)
    tip.arrow:SetPoint("CENTER", tip, "LEFT", 0, 0)
  end
end

-- (Tabs.Info: sin el módulo de Farmeo, su pestaña no existe)
function ES:TabIsNew(key)
  return Tabs.Info(key) ~= nil and not (self.db and self.db[key .. "TabSeen"]) and not Tabs.IsHidden(key)
end

-- Pone o quita la etiqueta y el globo (al crear y colocar las pestañas y al cambiar de página)
function ES:RefreshNewTabs(f)
  f = f or main
  local busy = false -- (ya hay un globo)
  for _, n in ipairs(NEW_TABS) do
    local tab = SideTab(f, n.key)
    if tab then
      local on = self:TabIsNew(n.key)
      if on and not tab.newBadge then
        tab.newBadge = CreateNewBadge(tab)
        tab.newBadge:SetPoint("TOPRIGHT", tab.icon, "TOPRIGHT", 5, 5)
      end
      if tab.newBadge then
        tab.newBadge:SetShown(on)
        if on then tab.newBadge.pulse:Play() else tab.newBadge.pulse:Stop() end
      end
      local field = n.key .. "Tip" -- (f.goldTip, f.farmTip)
      local tipOn = on and not busy and not self.db[n.key .. "TipClosed"]
      if tipOn and not f[field] then f[field] = CreateNewTabTip(f, n) end
      if f[field] then
        if tipOn then PlaceNewTabTip(f[field], tab) end
        f[field]:SetShown(tipOn)
      end
      busy = busy or tipOn
    end
  end
end

function ES:CreateSideTabs(f)
  f.tabs = {}
  -- (todas, también las ocultas: dónde va cada una lo decide ES:LayoutTabs)
  for _, t in ipairs(Tabs.List()) do
    local tab = CreateTab(f, t.icon == "skills" and ES.SKILLS_ICON or t.icon)
    tab.key = t.key
    -- Vuelve a donde estabas en esa pestaña (la profesión que mirabas), no a su portada;
    -- a la portada se va con el botón "Profesiones" / "Colección"
    tab:SetScript("OnClick", function()
      local key = ES.tabLastPage[t.key] or t.key
      -- (la página que ya se ve: que vuelva a su principio si sabe, p. ej. Farmeo)
      local page = f.pages and f.pages[key]
      if page and page:IsShown() and page.onReselect then page.onReselect() end
      ES:SelectPage(key)
    end)
    tab:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(t.label)
      GameTooltip:AddLine(t.desc, 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.tabs[#f.tabs + 1] = tab
  end
  -- Las pestañas cuelgan fuera del marco, a la derecha, y SetClampedToScreen solo
  -- mira el marco: pegada al borde derecho (junto a la AH, o arrastrada) se quedaban
  -- fuera de la pantalla y no había forma de salir de la página (informe de la 0.60,
  -- atascado en la Lista de compra). Que cuenten para mantenerla dentro
  if f.SetClampRectInsets then f:SetClampRectInsets(0, TAB_SIZE, 0, 0) end
  ES:LayoutTabs(f)
end

-- Coloca las pestañas en el orden elegido: cada visible bajo la visible anterior (la
-- primera, TAB_TOP bajo la esquina) y las ocultas escondidas. main.visibleTabs: las
-- visibles, de arriba abajo. Se llama al crearlas y al cambiar el orden o las ocultas
function ES:LayoutTabs(f)
  f = f or main
  if not (f and f.tabs) then return end
  local byKey = {}
  for _, tab in ipairs(f.tabs) do byKey[tab.key] = tab end
  local shown = {}
  f.visibleTabs = {}
  for _, key in ipairs(Tabs.Visible()) do
    local tab = byKey[key]
    if tab then
      local prev = f.visibleTabs[#f.visibleTabs]
      tab:ClearAllPoints()
      if prev then
        tab:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -TAB_GAP)
      else
        tab:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, TAB_TOP)
      end
      f.visibleTabs[#f.visibleTabs + 1] = tab
      shown[tab] = true
    end
  end
  for _, tab in ipairs(f.tabs) do tab:SetShown(shown[tab] or false) end
  ES:RefreshNewTabs(f) -- (una nueva oculta: nada que señalar)
end

-- Al ocultar una pestaña, la ventana no vuelve a abrirse en ella (la página que estás viendo sigue hasta que la cierras). Con la app el addon
-- se abre en Mi oro, y quien la ocultaba la seguía viendo hasta el próximo /reload (openspec hide-tab-leaves-page)
function ES:LeaveTab(key)
  self.tabLastPage[key] = nil
  if not self.sessionPage or TabOf(self.sessionPage) ~= key then return end
  self.sessionPage = nil
end

-- Por si acaso (escala, resolución que cambia, marco colocado antes de ajustarse):
-- si la primera pestaña sale por la derecha de la pantalla, la ventana vuelve al centro
function ES:KeepTabsOnScreen()
  local tab = main and main.visibleTabs and main.visibleTabs[1]
  local right = tab and tab:GetRight()
  local width = GetScreenWidth and GetScreenWidth()
  if type(right) ~= "number" or type(width) ~= "number" then return end
  local ratio = tab:GetEffectiveScale() / UIParent:GetEffectiveScale()
  if right * ratio > width + 1 then
    main:ClearAllPoints()
    main:SetPoint("CENTER")
  end
end

ES.tabLastPage = {} -- [pestaña] = última página vista en ella (solo esta sesión)
function ES:SelectPage(key)
  if key == "lw" or key == "profit" then key = "Leatherworking" end -- nombres de versiones anteriores
  -- Farmeo sin cargar: se carga ahora y se hace su página (split-farming-module)
  if key == "farm" and main and not main.pages.farm and ES.LoadFarm() then
    ES:CreateFarmPage(main.AddPage("farm", ""))
  end
  -- (también pestañas que ya no existen: a la de inicio, la primera visible)
  if not main or not main.pages[key] then key = Tabs.StartKey() end
  self.db.lastPage = key
  self.sessionPage = key -- lo que recuerda la ventana al volver a abrirla (solo esta sesión)
  -- Otra página: empieza arriba, sin el desplazamiento de la última vez (Bruno 24-12)
  if main.shownKey ~= key and ES.UI.ResetScrolls then ES.UI.ResetScrolls(main.pages[key]) end
  main.shownKey = key
  for k, page in pairs(main.pages) do page:SetShown(k == key) end
  local tab, back = TabOf(key)
  self.tabLastPage[tab] = key -- (la pestaña vuelve aquí al pulsarla otra vez)
  for _, n in ipairs(NEW_TABS) do -- (ya no es nueva)
    if tab == n.key and not self.db[n.key .. "TabSeen"] then self.db[n.key .. "TabSeen"] = true end
  end
  self:RefreshNewTabs()
  for _, t in ipairs(main.tabs or {}) do t:SetChecked(t.key == tab) end
  -- "Volver" solo dentro de una pestaña (una profesión, la colección de una profesión)
  local inner = key ~= tab
  main.back:SetShown(inner)
  main.backTarget = back
  main.back:SetText(back == "patterns" and L["Colección"] or back == "invest" and L["Inversiones"] or L["Profesiones"])
  -- Flechas: solo dentro de una profesión, y si hay otra a la que pasar
  local siblings = inner and #self:SiblingPages(key) > 1
  main.prevPage:SetShown(siblings)
  main.nextPage:SetShown(siblings)
  main.navTitle:ClearAllPoints()
  if inner then
    main.navTitle:SetPoint("LEFT", siblings and main.nextPage or main.back, "RIGHT", 12, 0)
  else
    main.navTitle:SetPoint("TOPLEFT", 22, -62)
  end
  main.navTitle:SetText(main.pageTitles[key] or "")
  self:RefreshOvertimeBadge(key)
  if key == "home" then self:RenderHome() end
  if self.UpdateExportButton then self:UpdateExportButton() end -- (solo con una ruta en la página)
end

-- El indicador de Working Overtime: en la portada de profesiones y en cada profesión
-- (las páginas con rutas), si tienes al menos un rango
function ES:RefreshOvertimeBadge(key)
  if not (main and main.overtime) then return end
  key = key or self.db.lastPage
  local ot = main.overtime
  local rank = self.overtimeRank or 0
  local routes = key == "home" or (self.Data[key] ~= nil and self.Data[key].recipes ~= nil)
  if rank <= 0 or not routes then
    ot:Hide()
    return
  end
  ot.icon:SetTexture(self:OvertimeIcon())
  ot.label:SetText("|cff40ff40" .. string.format(L["Working Overtime +%d%%"], math.floor(rank * self.OVERTIME_PER_RANK * 100 + 0.5)) .. "|r")
  ot:ClearAllPoints()
  -- (a la derecha del título; sin título, de las flechas o del botón Profesiones)
  local title = main.navTitle:GetText()
  local anchor = (title and title ~= "") and main.navTitle
    or (main.nextPage:IsShown() and main.nextPage) or (main.back:IsShown() and main.back) or main.navTitle
  ot:SetPoint("LEFT", anchor, "RIGHT", 14, 0)
  ot:Show()
end

-- Páginas hermanas de una página interior, en el orden de la portada: primero las
-- profesiones que tienes y luego el resto (las profesiones, o sus colecciones)
function ES:SiblingPages(key)
  if key == "investItem" then return {} end -- (el detalle de una inversión no tiene hermanas)
  local prefix = key:match("^pattern:") and "pattern:" or ""
  local mine, others = {}, {}
  for _, p in ipairs(self.PROFESSIONS or {}) do
    local k = prefix .. p.key
    if main and main.pages[k] then
      local data = self.Data[p.key]
      local has = data and data.skillLine and self:GetProfessionSkill(data.skillLine)
      table.insert(has and mine or others, k)
    end
  end
  for _, k in ipairs(others) do mine[#mine + 1] = k end
  return mine
end

-- La anterior (dir = -1) o la siguiente (1) de la página actual, dando la vuelta
function ES:SiblingPage(dir)
  local key = self.db and self.db.lastPage
  if not key then return nil end
  local list = self:SiblingPages(key)
  for i, k in ipairs(list) do
    if k == key then return list[(i - 1 + dir) % #list + 1] end
  end
end

function ES:SelectSiblingPage(dir)
  local key = self:SiblingPage(dir)
  if key then self:SelectPage(key) end
end

function ES:GetMainFrame()
  return main or CreateMainFrame()
end

-- Vuelve a crear la ventana (al cambiar de idioma: todos sus textos se ponen al
-- crearla). La vieja se esconde y se suelta; si estaba abierta, se abre la nueva
-- en la misma página.
-- La vieja no se puede borrar (el juego nunca libera ventanas): se deja sin eventos
-- (cada cambio de idioma dejaba otra ventana entera atendiendo las bolsas, los objetos
-- que llegan...) y se sueltan sus rutas calculadas y lo que sus filas guardan de ellas
-- (tooltips y clics, que guardan la ruta entera), para que esa memoria se recoja. Lo
-- de las filas solo lo leen sus propios clics y tooltips, que escondidas no saltan.
-- Los botones seguros (usar un objeto) no se tocan: en combate el juego lo bloquea
local ROW_FIELDS = { "tooltip", "onClick", "onRightClick", "go", "ahItem", "skipTitle" }
local function Retire(f, seen)
  if seen[f] then return end
  seen[f] = true
  if f.UnregisterAllEvents and not (f.IsProtected and f:IsProtected()) then f:UnregisterAllEvents() end
  for _, k in ipairs(ROW_FIELDS) do
    if rawget(f, k) ~= nil then f[k] = nil end
  end
  if f.GetChildren then
    for _, child in ipairs({ f:GetChildren() }) do Retire(child, seen) end
  end
end

function ES:RebuildMainFrame()
  if not main then return end
  local wasShown, page = main:IsShown(), self.db.lastPage
  main:Hide()
  main:SetScript("OnShow", nil)
  for _, p in ipairs(self.professionPages or {}) do p.plan, p.lines = nil, nil end
  pcall(Retire, main, {})
  main = nil
  self.professionPages, self.patternPages = nil, nil
  self.homePage, self.earnPage, self.patternsPage = nil, nil, nil
  self.shoppingPage = nil
  self.investPage, self.investItemPage = nil, nil
  if wasShown then self:ShowMainFrame(page) end
end

-- Abre el panel; `page` elige la página (por defecto, la última que viste en esta sesión)
function ES:ShowMainFrame(page)
  local f = self:GetMainFrame()
  if f:IsShown() then
    if page then self:SelectPage(page) end
    ES.RaiseWindow(f) -- (it may be behind another window)
  else
    f.openPage = page
    f:Show()
  end
end

-- Con la ventana cerrada IDLE_RELEASE segundos se sueltan las cachés que se rehacen
-- enseguida al volver a pedirlas (lighter-memory): Ganar dinero (~13 MB tras abrirlo),
-- Merchant's Favor y los precios de Inversiones. Cada página las rehace al mostrarse
-- (su OnShow), y la ventana de fabricar pide las ideas de Ganar dinero al abrirse. Las
-- rutas no: rehacerlas tarda segundos, y la fijada la usa el asistente
ES.IDLE_RELEASE = 60
local idleStamp = 0
function ES:ScheduleIdleRelease()
  idleStamp = idleStamp + 1
  local mine = idleStamp
  C_Timer.After(ES.IDLE_RELEASE, function()
    -- (otro cierre después de este, o la ventana abierta otra vez)
    if mine ~= idleStamp or (main and main:IsShown()) then return end
    ES:ReleaseIdleCaches()
  end)
end

function ES:ReleaseIdleCaches()
  if self.Earn then self.Earn:Clear() end
  if self.Favor then self.Favor.Clear() end
  if self.PriceHistory then self.PriceHistory.Clear() end
  -- (y lo que sus listas pintaron: cada fila guarda sus datos, ver ES.UI.ClearLines)
  if self.UI and self.UI.ClearLines then
    self.UI.ClearLines(self.earnPage)
    self.UI.ClearLines(self.favorPage)
  end
end

-- Esconde la ventana si está abierta (sin crearla si aún no existe)
function ES:HideMainFrame()
  if main and main:IsShown() then main:Hide() end
end

function ES:ToggleMainFrame()
  local f = self:GetMainFrame()
  f:SetShown(not f:IsShown())
end

-- `followed`: el escaneo lo pidió otro addon (ForeverForge al abrir la AH) y solo se
-- leyeron sus datos: no se abre la ventana, que si no se abría sola cada vez que
-- abrías la AH. Con el escaneo que pides tú (botón Escanear), sí, para ver el resultado
-- Cada parte en su fotograma (todo junto era un tirón al acabar el escaneo), y lo que
-- tarda cada una al registro de escaneos (/cj, Informar de un error)
-- (los precios del día de Inversiones ya se apuntaron al guardar: Scanner:WriteScan)
function ES:OnScanComplete(scan, followed)
  -- (already open, it stays where it is: the scan ending is not a reason to cover another window)
  if not followed and not (main and main:IsShown()) then self:ShowMainFrame() end
  local function Timed(label, f)
    local t = debugprofilestop and debugprofilestop()
    f()
    if t then ES:ScanLog(string.format("%s: %.0f ms", label, debugprofilestop() - t)) end
  end
  -- El historial con este escaneo (las alertas de mercado) se prepara en segundo plano
  -- (Market:Index, ~350 ms de golpe con una semana de escaneos): lo que depende de los
  -- precios nuevos, al tenerlo. Así se calcula una vez y sin congelar el juego
  local t0 = debugprofilestop and debugprofilestop()
  self.Market:Index()
  self.Market.WhenReady(function()
    if t0 then ES:ScanLog(string.format("historial (en segundo plano): %.0f ms", debugprofilestop() - t0)) end
    Timed("vistas", function() self:RefreshAllViews() end) -- precios nuevos: todos los apartados
    C_Timer.After(0, function()
      -- pergaminos de botín que te faltan, en la AH
      Timed("recetas en la AH", function() self.Collection:AlertScan(scan) end)
      C_Timer.After(0, function()
        -- ruta empezada que ahora cuesta bastante más
        Timed("ruta empezada", function() self:AnnounceRouteDrift() end)
        -- y la basura que ha dejado todo esto, en unos segundos (Jobs.lua)
        self.Jobs.CollectGarbage()
      end)
    end)
  end)
end

---------------------------------------------------------------------------
-- Botones de escaneo (panel + ventana de la AH)
---------------------------------------------------------------------------
local ahButton

-- Estado de los botones de escanear (cabecera y ventana de la AH). Escanear lanza el
-- escaneo de Auctionator o, sin él, pide el del addon (ver Scanner:Start):
--   escaneando -> el % de progreso, en gris
--   si no      -> "Escanear", pulsable solo con la AH abierta (y Auctionator listo, si está)
-- Junto al botón de la cabecera, en pequeño: "Último escaneo: hace 3 min".
-- "14:21": lo que falta para poder pedir otro escaneo completo al servidor
local function Countdown(seconds)
  return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end
ES.Countdown = Countdown

function ES:RefreshScanButtons()
  local busy = self.Scanner:IsBusy()
  -- Límite de 15 min del servidor (ver Scanner): cuenta atrás en gris
  local wait = busy and 0 or self.Scanner:SecondsUntilNextScan()
  -- (con Auctionator, el escaneo lo pide él: también cuenta su propia cuenta atrás)
  local ahOpen = self:IsAuctionHouseOpen()
  local problem = self.Scanner.AuctionatorProblem()
  -- (escondidos en las opciones, pero a la vista porque faltaba algo: en gris)
  local locked = self:ScanButtonsLock() ~= nil
  local enabled = ahOpen and not busy and wait == 0 and not problem and not locked
  -- Auctionator crea su marco de escaneo al abrirse la AH, quizá después que nosotros:
  -- se mira otra vez en un momento (unas pocas veces)
  -- (y el aviso de su escaneo en modo resumen: su marco aparece a la vez)
  local usesAtr = self.Scanner.UsesAuctionator()
  if ahOpen and usesAtr then pcall(self.Scanner.HookAuctionatorSummary, self.Scanner) end
  if ahOpen and usesAtr and not self.Scanner.AuctionatorFrame() then
    self.auctionatorRetries = (self.auctionatorRetries or 0) + 1
    if self.auctionatorRetries <= 5 then
      C_Timer.After(1, function() if ES:IsAuctionHouseOpen() then ES:RefreshScanButtons() end end)
    end
  else
    self.auctionatorRetries = nil
  end
  local progress, ahProgress
  -- (show-whose-ah-scan) El escaneo de otro addon (el automático de Auctionator al abrir
  -- la AH...) dice de quién es: con solo el % parecía que lo había lanzado el addon
  local foreign = self.Scanner:ForeignSource()
  if busy and foreign then
    local pct = string.format("%d%%", math.floor((self.Scanner.progress or 0) * 100))
    local who = self.Scanner.ForeignName(foreign)
    -- (el botón de la cabecera mide 120 px: «ForeverForge_Auction · 5%» se salía; el
    -- nombre entero va en el tooltip y en el botón de la AH, que es más ancho)
    local short = #who > 12 and (who:sub(1, 11) .. "…") or who
    progress = short .. ES.SEP .. pct
    ahProgress = string.format(L["Leyendo el escaneo de %s: %s"], who, pct)
  elseif busy then
    progress = string.format("%d%%", math.floor((self.Scanner.progress or 0) * 100))
    if self.Scanner.state == "waiting" and (self.Scanner.waited or 0) > 0 then
      progress = progress .. string.format(ES.SEP .. "%ds", self.Scanner.waited) -- esperando al servidor
    end
  elseif wait > 0 then
    progress = Countdown(wait)
  end

  -- Al diario solo los cambios de estado (no cada segundo de la cuenta atrás)
  local state = string.format("%s ah=%s busy=%s espera=%s", tostring(enabled), tostring(self.ahOpen), tostring(busy), tostring(wait > 0))
  if state ~= self.lastButtonState and not busy then
    self.lastButtonState = state
    self:ScanLog("botón " .. state)
  end
  if main then
    main.scanButton:SetEnabled(enabled)
    main.scanButton:SetText(progress or L["Escanear"])
    self:UpdateLastScan()
  end
  if ahButton then
    -- Siempre pulsable con la AH abierta: abre el addon aunque no se pueda escanear
    -- (CurseForge: con la cuenta atrás en gris no había forma de abrirlo desde la AH).
    -- La opción de esconder el botón Escanear no le afecta (solo la cabecera)
    ahButton:SetEnabled(self:IsAuctionHouseOpen())
    local _, _, stale = self:ScanFreshness()
    ahButton:SetText(ahProgress or progress and ("Crafter's Journal: " .. progress)
      or (self:AHButtonScanMode() ~= "never" and (stale or self:AHButtonScanMode() == "always")
        and L["Crafter's Journal: Escanear"] or "Crafter's Journal"))
    self:RefreshScanNeed(enabled)
  end
  self:UpdatePostStatus()
  -- Mientras dure el límite, la cuenta atrás avanza cada segundo
  if wait > 0 and not self.countdownTicking then
    self.countdownTicking = true
    local function Tick()
      if ES.Scanner:IsBusy() or ES.Scanner:SecondsUntilNextScan() == 0 then
        ES.countdownTicking = false
        ES:RefreshScanButtons()
        return
      end
      ES:RefreshScanButtons()
      C_Timer.After(1, Tick)
    end
    C_Timer.After(1, Tick)
  end
end

-- El % del escaneo cambia en cada fotograma mientras se lee: repintar los botones cada
-- vez (SetText, AuctionatorProblem, UpdatePostStatus...) gastaba en cada fotograma más
-- que la propia lectura. Como mucho cada PROGRESS_EVERY s, y siempre que cambia la fase
-- (Scanner.state). Al acabar o cancelarse, el Scanner los repinta enseguida
local PROGRESS_EVERY = 0.25
function ES:OnScanProgress()
  local now, state = GetTime(), self.Scanner.state
  if state == self.progressState and self.progressAt and now - self.progressAt < PROGRESS_EVERY
    and now >= self.progressAt then
    return
  end
  self.progressState, self.progressAt = state, now
  self:RefreshScanButtons()
end

-- Al empezar o acabar un escaneo (también si falla o se cancela), las ventanas desde
-- las que se anuncia cambian: mientras escanea no se anuncia y al acabar llegan los
-- precios nuevos. Entre medias, solo el % del aviso (sin recalcular las filas)
function ES:UpdatePostStatus()
  local busy = self.Scanner:IsBusy()
  if busy ~= self.postBusy then
    self.postBusy = busy
    if self.AuctionSell and self.AuctionSell.Refresh then self.AuctionSell:Refresh() end
    if self.RenderInventory then self:RenderInventory() end
    return
  end
  if not busy then return end
  local warn = self.Ledger:PostPriceWarning()
  if self.AuctionSell and self.AuctionSell.UpdateWait then self.AuctionSell:UpdateWait() end -- (el % de la capa de espera)
  local page = self.inventoryPage
  if page and page:IsVisible() and page.status and page.hintText then
    page.status:SetText(warn .. page.hintText)
  end
end

-- "Precios de hace 3 min · tu escaneo" junto al botón (de la AH activa)
function ES:UpdateLastScan()
  if not main or not main.lastScan then return end
  local key = self:RealmKey()
  -- (el de la comunidad si es más nuevo que el tuyo: CommunityPrices.lua)
  local scan = self:CurrentScan(key)
  local fail = self:LastScanFail()
  local tipScan
  -- Sin el botón Escanear (oculto en las opciones, escanea Auctionator), el progreso
  -- sale aquí, como en el botón de encima de la AH: si no, no se veía que escaneaba
  if self.Scanner:IsBusy() and not self:ScanButtonsOn() then
    local text = string.format(L["Escaneando la AH... %d%%"], math.floor((self.Scanner.progress or 0) * 100))
    if self.Scanner.state == "waiting" and (self.Scanner.waited or 0) > 0 then
      text = text .. string.format(ES.SEP .. "%ds", self.Scanner.waited) -- esperando al servidor
    end
    main.lastScan:SetText("|cffffd100" .. text .. "|r")
  elseif fail and scan then
    -- El último intento no acabó: que "hace 2 días" no parezca un escaneo perdido. Y, al
    -- lado, de dónde salen los precios: «Cancelado · Precios de hace 38 min · escaneo de otro jugador»
    -- (Bruno 18-12: antes «Cancelado · último: hace 38 min» tapaba que eran de la app)
    main.lastScan:SetText("|cffff9933" .. L["Cancelado"] .. ES.SEP .. "|r" .. self.CommunityPrices.SourceText(scan))
    tipScan = scan
  elseif fail then
    main.lastScan:SetText("|cffff9933" .. L["Cancelado · último: "] .. (scan and TimeAgo(scan.time) or L["nunca"]) .. "|r")
  else
    -- «Precios de hace 25 min · escaneo de otro jugador» / «Precios de hace 3 h · tu escaneo», con color
    -- por edad; el ratón dice de dónde salen (change community-prices-source)
    main.lastScan:SetText(self.CommunityPrices.SourceText(scan) or L["Sin escanear"])
    tipScan = scan
  end
  main.lastScanScan = tipScan -- (el tooltip de la cabecera, HeaderUI.lua)
  self:UpdateAppPromo() -- (la app pudo escribir sus datos: el aviso de la app se va)
  if main.lastScanHover then
    main.lastScanHover:SetWidth(math.max(1, main.lastScan:GetStringWidth() or 0))
  end
end

-- El último intento de escaneo, si falló después del último escaneo guardado
function ES:LastScanFail()
  local key = self:RealmKey()
  local fail = type(self.db.lastScanFail) == "table" and self.db.lastScanFail[key]
  local scan = self.db.scans and self.db.scans[key]
  if fail and (not scan or fail.time > scan.time) then return fail end
end

function ES:OnAuctionHouseShow()
  -- La ventana de la AH se carga bajo demanda: creamos el botón al abrirla
  local ahFrame = AuctionHouseFrame or AuctionFrame
  if not ahFrame then
    C_Timer.After(0.1, function() if ES.ahOpen then ES:OnAuctionHouseShow() end end)
    return
  end
  if not ahButton then
    ahButton = CreateFrame("Button", "CraftersJournalAHButton", ahFrame, "UIPanelButtonTemplate")
    ahButton:SetSize(280, 24)
    ahButton:SetPoint("BOTTOMRIGHT", ahFrame, "TOPRIGHT", 0, 2)
    -- Abre el addon siempre; escanea solo si hace falta y se puede (ES:AHButtonScans:
    -- precios de 6 h o más o ninguno, sin escaneo en curso ni el límite de 15 min).
    -- Con precios recientes solo abre el addon (open-ah-without-scan: Bruno lo pulsaba
    -- para abrir el addon y lanzaba un escaneo con precios de 20 min de la app)
    ahButton:SetScript("OnClick", function()
      ES:ShowMainFrame()
      if ES:AHButtonScans() then
        ES.Scanner:Start("botón de la AH")
      end
    end)
    ahButton:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine("Crafter's Journal")
      local scan, _, stale = ES:ScanFreshness()
      local mode = ES:AHButtonScanMode()
      if mode == "never" then
        GameTooltip:AddLine(L["Abre Crafter's Journal. Para escanear, usa Escanear en la cabecera del addon (lo has elegido en las opciones)."], 1, 1, 1, true)
      elseif stale or mode == "always" then
        GameTooltip:AddLine(L["Descarga todas las subastas y muestra el análisis."], 1, 1, 1, true)
      elseif scan and scan.community then
        -- (fresh-community-scan) Con el escaneo fresco de otro jugador no se habla de escanear:
        -- lo dice ES:AddScanNeedTooltip, debajo
      else
        GameTooltip:AddLine(L["Abre Crafter's Journal. Con precios recientes no escanea: si quieres escanear igual, usa Escanear en la cabecera del addon."], 1, 1, 1, true)
      end
      local wait = not ES.Scanner:IsBusy() and ES.Scanner:SecondsUntilNextScan() or 0
      local problem = ES.Scanner.AuctionatorProblem()
      if wait > 0 then
        GameTooltip:AddLine(string.format(L["El servidor solo permite un escaneo completo cada 15 min: podrás volver a escanear en %s."], ES.Countdown(wait)), 1, 0.6, 0.2, true)
      elseif problem then
        GameTooltip:AddLine(problem, 1, 0.6, 0.2, true)
      end
      ES:AddScanNeedTooltip()
      -- (con Auctionator en modo resumen, su botón no actualiza el addon: este sí)
      if ES.Scanner.AuctionatorSummaryMode() then
        GameTooltip:AddLine(string.format(L["Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Usa este botón, o activa en las opciones de Auctionator «%s»."],
          ES.Scanner.AuctionatorScanOptionName()), 1, 0.6, 0.2, true)
      end
      GameTooltip:Show()
    end)
    ahButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- (voluntary-ah-scan) Encima del botón, de dónde salen los precios y cuánto tienen
    -- (debajo está el botón de cerrar de la AH); y un brillo cuando hace falta escanear
    ahButton.ageText = ahButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ahButton.ageText:SetPoint("BOTTOMRIGHT", ahButton, "TOPRIGHT", -4, 2)
    ahButton.ageText:SetJustifyH("RIGHT")
    ahButton.ageText:Show()
    local glow = ahButton:CreateTexture(nil, "OVERLAY")
    glow:SetPoint("TOPLEFT", ahButton, "TOPLEFT", 2, -2)
    glow:SetPoint("BOTTOMRIGHT", ahButton, "BOTTOMRIGHT", -2, 2)
    glow:SetColorTexture(1, 0.82, 0.25, 1)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0)
    glow:Hide()
    local ag = glow:CreateAnimationGroup()
    local up = ag:CreateAnimation("Alpha")
    up:SetFromAlpha(0) up:SetToAlpha(0.35) up:SetDuration(0.8) up:SetOrder(1)
    local down = ag:CreateAnimation("Alpha")
    down:SetFromAlpha(0.35) down:SetToAlpha(0) down:SetDuration(0.8) down:SetOrder(2)
    ag:SetLooping("REPEAT")
    ahButton.glow, ahButton.glowAnim = glow, ag
  end
  -- (app-hint-first-install) «Deja de escanear: usa la app», encima del texto de los precios
  if self.AttachAppPromoAH then self:AttachAppPromoAH(ahButton) end
  -- (escondidos si la última AH fue la neutral: vuelven a salir)
  if self.ahListButton then self.ahListButton:Show() end
  self:PlaceScanButtons()
  self.Scanner.statusText = nil
  self:RefreshScanButtons()
  if self.SetupAuctionPanel then self:SetupAuctionPanel(ahFrame) end
end

-- (notify-auctionator-autoscan) Aviso encima del botón de la AH cuando salta el escaneo
-- automático de Auctionator con precios recientes (Scanner:NoteAuctionatorAutoscan, una
-- vez por sesión): cómo quitarlo, un botón a sus opciones y «No volver a mostrar»
-- (ES.db.noAutoscanNotice). No cambia nada de Auctionator
function ES:ShowAutoscanNotice(minutes)
  if not self.db or self.db.noAutoscanNotice or not ahButton then return end
  local n = self.autoscanNotice
  if not n then
    n = CreateFrame("Frame", "CraftersJournalAutoscanNotice", ahButton:GetParent())
    n:SetSize(300, 96)
    n:SetPoint("BOTTOMRIGHT", ahButton, "TOPRIGHT", 0, 18) -- (encima del texto de los precios)
    n:SetFrameStrata("DIALOG")
    local bg = n:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(n)
    bg:SetColorTexture(0.05, 0.04, 0.02, 0.92)
    n.text = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.text:SetPoint("TOPLEFT", n, "TOPLEFT", 8, -8)
    n.text:SetPoint("TOPRIGHT", n, "TOPRIGHT", -24, -8)
    n.text:SetJustifyH("LEFT")
    local close = CreateFrame("Button", nil, n, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", n, "TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() n:Hide() end)
    n.close = close
    n.options = CreateFrame("Button", nil, n, "UIPanelButtonTemplate")
    n.options:SetSize(170, 22)
    n.options:SetPoint("BOTTOMLEFT", n, "BOTTOMLEFT", 6, 6)
    n.options:SetText(L["Abrir opciones de Auctionator"])
    n.options:SetScript("OnClick", function()
      ES.Scanner.OpenAuctionatorOptions()
      n:Hide()
    end)
    n.never = CreateFrame("Button", nil, n, "UIPanelButtonTemplate")
    n.never:SetSize(116, 22)
    n.never:SetPoint("BOTTOMRIGHT", n, "BOTTOMRIGHT", -6, 6)
    n.never:SetText(L["No volver a mostrar"])
    n.never:SetScript("OnClick", function()
      ES.db.noAutoscanNotice = true
      n:Hide()
    end)
    self.autoscanNotice = n
  end
  n.text:SetText(string.format(L["Auctionator escanea solo al abrir la Casa de Subastas (cada %d min). Con Crafter's Journal no hace falta: escanea cuando quieras con su botón. Para quitarlo: /atr config y desmarca su escaneo automático."], minutes or 15))
  local withOptions = self.Scanner.AuctionatorSlash() and true or false
  if withOptions then n.options:Show() else n.options:Hide() end
  -- (fit-ui-texts) Los dos botones crecen con su texto y el aviso, con ellos
  local optW = ES.UI.FitButton(n.options, 170, 240) or 170
  local neverW = ES.UI.FitButton(n.never, 116, 200) or 116
  n:SetWidth(math.max(300, (withOptions and optW + 8 or 0) + neverW + 12))
  n:Show()
end

-- Escanear es voluntario (voluntary-ah-scan): encima del botón de la AH, de dónde salen
-- los precios y cuánto tienen; el botón brilla solo si no hay precios o tienen más de
-- lo elegido en las opciones (ES:ScanFreshness) y se puede escanear ya (canScan: sin escaneo en curso ni cuenta atrás)
function ES:RefreshScanNeed(canScan)
  if not ahButton or not ahButton.ageText then return end
  local scan, _, stale = self:ScanFreshness()
  ahButton.ageText:SetText(scan and self.CommunityPrices.SourceText(scan) or L["Sin precios de esta Casa de Subastas"])
  local glow = (stale and canScan and self:AHButtonScanMode() ~= "never") and true or false
  if glow ~= ahButton.stale then
    ahButton.stale = glow
    if glow then
      ahButton.glow:Show()
      ahButton.glowAnim:Play()
    else
      ahButton.glowAnim:Stop()
      ahButton.glow:SetAlpha(0)
      ahButton.glow:Hide()
    end
  end
end

-- En el tooltip de los botones de escanear: si hace falta escanear y, si Auctionator
-- escanea solo al abrir la AH, que lo hace (sin cambiar nada suyo)
-- (open-ah-without-scan) ¿El botón de encima de la AH escanea al pulsarlo? Solo si hace
-- falta (sin precios o de más de 6 h, CommunityPrices.StaleSeconds) y se puede (sin escaneo en curso ni cuenta atrás)
-- La opción «Escanear al abrir el addon desde la AH»: "always", "stale" (por defecto) o "never"
function ES:AHButtonScanMode()
  local v = self.db and self.db.ahButtonScan
  return (v == "always" or v == "never") and v or "stale"
end

function ES:AHButtonScans()
  if self.Scanner:IsBusy() or self.Scanner:SecondsUntilNextScan() > 0 then return false end
  local mode = self:AHButtonScanMode()
  if mode == "always" then return true elseif mode == "never" then return false end
  local _, _, stale = self:ScanFreshness()
  return stale and true or false
end

-- (show-whose-ah-scan) Mientras se lee el escaneo de otro addon: que no es nuestro
function ES:AddForeignScanTooltip()
  local foreign = self.Scanner:ForeignSource()
  if not foreign then return false end
  GameTooltip:AddLine(string.format(L["Este escaneo lo ha pedido %s, no Crafter's Journal: el addon solo lee sus datos."],
    self.Scanner.ForeignName(foreign)), 1, 0.82, 0, true)
  return true
end

function ES:AddScanNeedTooltip()
  self:AddForeignScanTooltip()
  local scan, _, stale = self:ScanFreshness()
  if not scan then
    GameTooltip:AddLine(L["No hay precios de esta Casa de Subastas: escanea para tenerlos."], 1, 0.82, 0, true)
  elseif stale then
    GameTooltip:AddLine(string.format(L["Precios de %s: escanea para actualizarlos."], ES.TimeAgo(scan.time)), 1, 0.82, 0, true)
  elseif scan.community then
    -- (fresh-community-scan) Otro jugador escaneó hace poco: que se note que no hace falta
    GameTooltip:AddLine((self.CommunityPrices.CommunityTip(scan)), 0.5, 1, 0.5, true)
  else
    GameTooltip:AddLine(string.format(L["Los precios tienen menos de %s: no hace falta escanear."], ES.ScanStaleText()),
      0.5, 1, 0.5, true)
  end
  local minutes = self.Scanner.AuctionatorAutoscan()
  if minutes then
    GameTooltip:AddLine(string.format(L["Auctionator escanea solo al abrir la Casa de Subastas (como mucho cada %d min)."], minutes),
      0.8, 0.8, 0.8, true)
  end
end

-- El botón Escanear de la cabecera sale por defecto; la opción «Esconder el botón
-- Escanear» (ES.db.noScanButtons) lo quita (CurseForge: con el botón Escanear de
-- Auctionator les sobraba). Solo ese: el de encima de la AH, que abre el addon, sale
-- siempre. Escondido, el addon lee los escaneos completos de Auctionator y /cj scan sigue
-- pidiéndolo. Pero solo se esconde si con Auctionator se puede: si Auctionator está en
-- modo resumen (AH moderna, su configuración por defecto: su botón no actualiza el addon,
-- Scanner.AuctionatorSummaryMode), se ve en gris con lo que falta (ScanButtonsLock), sin
-- tocar la opción guardada. En modo Crafter's Journal se ve siempre y se puede pulsar:
-- es la forma de escanear (ScanButtonsOn)
function ES:ScanButtonsLock()
  if not (self.db and self.db.noScanButtons) then return nil end
  if not self.Scanner.UsesAuctionator() then return nil end
  if self.Scanner.AuctionatorSummaryMode() then
    return string.format(L["Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Activa en las opciones de Auctionator «%s», o desmarca «Esconder el botón Escanear» en las opciones de Crafter's Journal."],
      self.Scanner.AuctionatorScanOptionName())
  end
end

function ES:ScanButtonsOn()
  return not (self.db and self.db.noScanButtons) or not self.Scanner.UsesAuctionator()
    or self:ScanButtonsLock() ~= nil
end

-- Muestra u oculta el botón Escanear de la cabecera según la opción: sin él, "Último
-- escaneo: hace 3 min" pasa a su sitio. Encima de la AH, el de Crafter's Journal sale
-- siempre (abre el addon), y a su izquierda el de la lista de compra
function ES:PlaceScanButtons()
  local on = self:ScanButtonsOn()
  if main and main.scanButton then
    main.scanButton:SetShown(on)
    main.lastScan:ClearAllPoints()
    if on then
      main.lastScan:SetPoint("RIGHT", main.scanButton, "LEFT", -10, 0)
    else
      main.lastScan:SetPoint("RIGHT", main.scanButton, "RIGHT", 0, 0)
    end
  end
  if ahButton then ahButton:SetShown(not self.neutralAH) end -- (en la neutral, no: HideAuctionHouseUI)
  local list = self.ahListButton
  if not list then return end
  list:ClearAllPoints()
  if ahButton then
    list:SetPoint("RIGHT", ahButton, "LEFT", -4, 0)
  else
    list:SetPoint("BOTTOMRIGHT", list:GetParent(), "TOPRIGHT", 0, 2)
  end
end

-- AH neutral (sin soporte, ver Core.lua): fuera los botones y ventanas del addon que
-- van con la AH. Si ya estaban creados de otra visita, se verían junto a ella
function ES:HideAuctionHouseUI()
  if ahButton then ahButton:Hide() end
  if self.ahListButton then self.ahListButton:Hide() end
  local mini = self.ShoppingMini and self.ShoppingMini()
  if mini then mini:Hide() end
  if CraftersJournalAuctionSellPanel then CraftersJournalAuctionSellPanel:Hide() end
end

---------------------------------------------------------------------------
-- Confirmar antes de una acción de golpe (vender todo, comprar todo, anunciar en la AH):
-- "¿Seguro?" con Sí y No, y la casilla "No volver a mostrar este aviso", que apaga la
-- opción de ese aviso (ES.db[opts.key] = true); se vuelve a encender en /cj opciones,
-- en la categoría de esa acción. CurseForge: un clic sin querer anunció o vendió de golpe.
--   opts = { key, title, text, warn (aviso en naranja, opcional), yes (texto del botón,
--            opcional), onYes = función, no y onNo (texto y acción del otro botón,
--            opcionales), extra (alto de más para un texto largo, opcional),
--            closeOn = "MERCHANT_CLOSED" o
--            "AUCTION_HOUSE_CLOSED" (opcional: se cierra con esa ventana),
--            onCancel (opcional: se cierra sin Sí, con No, Escape o closeOn),
--            noCheck (sin la casilla ni `key`: una pregunta que no se puede apagar,
--            como la confirmación que pide la AH, GitHub #10),
--            single (un solo botón, centrado: un aviso, como el de la AH neutral) }
-- La acción sale del clic en Sí: vender, comprar y anunciar piden un clic del jugador
---------------------------------------------------------------------------
local confirm
local WARN_H = 40 -- alto extra con aviso (dos líneas)
local function ConfirmDialog()
  if confirm then return confirm end
  local d = CreateFrame("Frame", "CraftersJournalPostConfirm", UIParent, "BackdropTemplate")
  confirm = d
  d:SetSize(380, 170)
  d:SetPoint("CENTER", 0, 120)
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:EnableMouse(true)
  d:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  tinsert(UISpecialFrames, "CraftersJournalPostConfirm") -- Escape: no
  d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  d.title:SetPoint("TOP", 0, -20)
  d.text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.text:SetPoint("TOP", d.title, "BOTTOM", 0, -10)
  d.text:SetWidth(330)
  d.check = CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate")
  d.check:SetSize(24, 24)
  d.check:SetPoint("TOPLEFT", 24, -78)
  d.checkLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.checkLabel:SetPoint("LEFT", d.check, "RIGHT", 2, 1)
  -- Aviso en naranja (p. ej. anunciar todas pese a las alertas); oculto si no hay
  d.warn = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.warn:SetPoint("TOP", d.text, "BOTTOM", 0, -6)
  d.warn:SetWidth(330)
  d.warn:SetTextColor(1, 0.6, 0.2)
  d.note = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  d.note:SetPoint("TOPLEFT", d.check, "BOTTOMLEFT", 4, -1)
  d.note:SetWidth(320)
  d.note:SetJustifyH("LEFT")
  d.ok = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  d.ok:SetSize(120, 24)
  d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOM", -4, 18)
  d.cancel = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  d.cancel:SetSize(120, 24)
  d.cancel:SetPoint("BOTTOMLEFT", d, "BOTTOM", 4, 18)
  -- (opts.onNo: el segundo botón también hace algo; entonces la casilla vale con los
  -- dos, porque es un aviso y no una pregunta)
  d.cancel:SetScript("OnClick", function()
    local p = d.pending
    d.pending = nil
    d:Hide()
    if p and p.onCancel then p.onCancel() end
    if p and p.onNo then
      p.onNo()
      if d.check:GetChecked() then
        ES.db[p.key] = true
        ES:Print(string.format(L["Ya no se mostrará este aviso. Se vuelve a activar en /cj opciones (%s)."],
          ES.OptionLabel and ES.OptionLabel(p.key) or p.key))
      end
    end
  end)
  -- La acción va lo PRIMERO del clic, antes de esconder el diálogo (con el botón que se
  -- acaba de pulsar) o de guardar la casilla: el anuncio en la AH pide el clic del
  -- jugador y, hecho después del Hide, el juego lo bloqueaba (GitHub #6: "ADDON BLOCKED"
  -- al pulsar Sí; sin el diálogo, anunciaba)
  d.ok:SetScript("OnClick", function()
    local p = d.pending
    d.pending = nil
    if p then p.onYes() end
    d:Hide()
    if p and d.check:GetChecked() then
      ES.db[p.key] = true
      ES:Print(string.format(L["Ya no se mostrará este aviso. Se vuelve a activar en /cj opciones (%s)."],
        ES.OptionLabel and ES.OptionLabel(p.key) or p.key))
    end
  end)
  -- Se cierra solo si se cierra el vendedor o la AH de la que es (opts.closeOn): pulsar
  -- Sí después no hacía nada y el Inventario decía "Vendidos" igualmente
  d:RegisterEvent("MERCHANT_CLOSED")
  d:RegisterEvent("AUCTION_HOUSE_CLOSED")
  d:SetScript("OnEvent", function(_, event)
    if d.pending and d.pending.closeOn == event then d:Hide() end
  end)
  -- Cerrado sin Sí ni No (Escape o closeOn): opts.onCancel. (onNo no: puede ser una
  -- acción, como "Por tramos" en WholeRouteNotice)
  d:SetScript("OnHide", function()
    local p = d.pending
    d.pending = nil
    if p and p.onCancel then p.onCancel() end
  end)
  d:Hide()
  return d
end
ES.ConfirmFrame = function() return confirm end -- (para pruebas)

function ES:Confirm(opts)
  -- Aviso apagado (casilla "No volver a mostrar" u opción): se hace sin preguntar.
  -- (opts.noCheck: siempre se pregunta)
  if not opts.noCheck and self.db and opts.key and self.db[opts.key] then
    opts.onYes()
    return
  end
  local d = ConfirmDialog()
  d.pending = opts
  d.title:SetText(opts.title)
  d.text:SetText(opts.text)
  d.warn:SetText(opts.warn or "")
  if opts.warn then d.warn:Show() else d.warn:Hide() end
  local extra = (opts.warn and WARN_H or 0) + (opts.extra or 0) -- (opts.extra: texto más largo)
  local withCheck = not opts.noCheck
  d:SetHeight((withCheck and 170 or 130) + extra)
  d.check:SetShown(withCheck)
  d.checkLabel:SetShown(withCheck)
  d.note:SetShown(withCheck)
  d.check:ClearAllPoints()
  d.check:SetPoint("TOPLEFT", 24, -78 - extra)
  d.check:SetChecked(false)
  d.checkLabel:SetText(L["No volver a mostrar este aviso"])
  d.note:SetText(withCheck and string.format(L["Se vuelve a activar en /cj opciones (%s)."],
    ES.OptionLabel and ES.OptionLabel(opts.key) or opts.key) or "")
  d.ok:SetText(opts.yes or YES or L["Sí"])
  d.cancel:SetText(opts.no or NO or L["No"])
  -- (fit-ui-texts) Los botones crecen con su texto («Сначала сканировать» no cabía en 120)
  -- y el diálogo, con ellos
  local okW = ES.UI.FitButton(d.ok, 120, 200) or 120
  local noW = opts.single and 0 or (ES.UI.FitButton(d.cancel, 120, 200) or 120)
  d:SetWidth(math.max(380, 2 * math.max(okW, noW) + 8 + 48))
  d.cancel:SetShown(not opts.single)
  d.ok:ClearAllPoints()
  if opts.single then
    d.ok:SetPoint("BOTTOM", d, "BOTTOM", 0, 18)
  else
    d.ok:SetPoint("BOTTOMRIGHT", d, "BOTTOM", -4, 18)
  end
  d:Show()
end
