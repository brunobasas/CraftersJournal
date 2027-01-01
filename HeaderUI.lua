local _, ES = ...
local L = ES.L

-- Cabecera del panel: Informar a la izquierda, título en el centro, engranaje de
-- opciones y selector de idioma a la derecha y botón de cerrar.

local GOLD = { 0.96, 0.79, 0.25 }

local function SetBackdrop(frame, edgeSize, inset)
  frame:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = edgeSize,
    insets = { left = inset, right = inset, top = inset, bottom = inset },
  })
end

---------------------------------------------------------------------------
-- Idioma
---------------------------------------------------------------------------
local function CreateLanguage(f)
  -- Idiomas en ES.LANGS (Locale.lua); cada uno con su nombre en su idioma
  local current = ES.lang
  local function Label(code)
    for _, l in ipairs(ES.LANGS) do if l.key == code then return l.name end end
    return ES.LANGS[1].name
  end

  local button = CreateFrame("Button", nil, f, "BackdropTemplate")
  f.languageButton = button
  button:SetSize(110, 24)
  button:SetPoint("TOPRIGHT", -49, -15)
  SetBackdrop(button, 12, 4)
  button:SetBackdropColor(0.12, 0.115, 0.105, 0.98)
  button:SetBackdropBorderColor(0.48, 0.40, 0.27, 1)
  button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

  local caret = button:CreateTexture(nil, "OVERLAY")
  caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  caret:SetSize(12, 12)
  caret:SetPoint("RIGHT", -7, -3)

  local text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", 8, 0)
  text:SetPoint("RIGHT", -20, 0)
  text:SetJustifyH("CENTER")
  text:SetTextColor(1, 0.82, 0.27)
  text:SetText(Label(current))

  local menu = CreateFrame("Frame", nil, f, "BackdropTemplate")
  f.languageMenu = menu
  menu:SetSize(140, #ES.LANGS * 22 + 10)
  menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 4, -4)
  menu:SetFrameStrata("TOOLTIP")
  SetBackdrop(menu, 12, 4)
  menu:SetBackdropColor(0.055, 0.05, 0.043, 0.99)
  menu:SetBackdropBorderColor(0.57, 0.43, 0.20, 1)
  menu:Hide()

  for i, lang in ipairs(ES.LANGS) do
    local option = CreateFrame("Button", nil, menu)
    option:SetPoint("TOPLEFT", 6, -5 - (i - 1) * 22)
    option:SetPoint("TOPRIGHT", -6, -5 - (i - 1) * 22)
    option:SetHeight(21)
    option:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local label = option:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", 10, 0)
    label:SetText(lang.name)
    label:SetTextColor(0.95, 0.83, 0.53)
    option:SetScript("OnClick", function()
      menu:Hide()
      if lang.key ~= ES.lang then
        text:SetText(lang.name)
        ES:SetLanguage(lang.key) -- se aplica al momento: la ventana se vuelve a crear
      end
    end)
  end

  button:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Idioma del addon"])
    GameTooltip:AddLine(L["Textos, recetas y objetos cambian al momento."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Informar de un error: el juego no abre enlaces, así que se muestra el del
-- Discord seleccionado para copiarlo con Ctrl+C
---------------------------------------------------------------------------
ES.DISCORD_URL = "https://discord.gg/jVAK7DvtMu"
-- Donde se descarga la app de Windows (el aviso de la app, CreateAppPromo)
ES.APP_URL = "https://crafterjournalforever.com/download"
-- (farm-more-on-web) Todos los spots de farmeo, en la web: el aviso «Hay muchos más en la web» de la pestaña
ES.FARMS_URL = "https://crafterjournalforever.com/farms"
-- (add-coffee-link) Invitar a un café al autor: la taza junto al Discord en /cj opciones
ES.COFFEE_URL = "https://buymeacoffee.com/brunobasas"
ES.COFFEE_ICON = "Interface\\AddOns\\CraftersJournal\\Media\\Options\\Coffee"
local BUG_ICON = "Interface\\HelpFrame\\HelpIcon-Bug"

local reportDialog
local function ReportDialog()
  if reportDialog then return reportDialog end
  local d = CreateFrame("Frame", "CraftersJournalReportDialog", UIParent, "BackdropTemplate")
  reportDialog = d
  d:SetSize(440, 200)
  d:SetPoint("CENTER", 0, 120)
  d:SetFrameStrata("FULLSCREEN_DIALOG") -- (above the options window, which is in MEDIUM)
  d:EnableMouse(true)
  d:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  tinsert(UISpecialFrames, "CraftersJournalReportDialog") -- Escape lo cierra
  d:Hide()

  d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  d.title:SetPoint("TOP", 0, -22)
  d.text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.text:SetPoint("TOP", d.title, "BOTTOM", 0, -12)
  d.text:SetWidth(390)
  d.label = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  d.label:SetPoint("TOP", d.text, "BOTTOM", 0, -14)

  local box = CreateFrame("EditBox", nil, d, "InputBoxTemplate")
  d.box = box
  box:SetSize(330, 22)
  box:SetPoint("TOP", d.label, "BOTTOM", 0, -6)
  box:SetAutoFocus(false)
  box:SetJustifyH("CENTER")
  -- Solo para copiar: si se escribe algo, vuelve el enlace
  box:SetScript("OnTextChanged", function(self, user)
    if user then self:SetText(d.url or ES.DISCORD_URL) self:HighlightText() end
  end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  box:SetScript("OnEscapePressed", function() d:Hide() end)
  box:SetScript("OnEnterPressed", function() d:Hide() end)

  local ok = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  d.ok = ok
  ok:SetSize(110, 24)
  ok:SetPoint("BOTTOM", 0, 20)
  ok:SetText(OKAY or "Ok")
  ok:SetScript("OnClick", function() d:Hide() end)

  -- (solo en la de la app) No volver a enseñar el aviso de la app bajo Escanear
  d.hide = CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate")
  d.hide:SetSize(24, 24)
  d.hide:SetPoint("TOP", box, "BOTTOM", -100, -8)
  d.hideLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.hideLabel:SetPoint("LEFT", d.hide, "RIGHT", 2, 0)
  d.hide:SetScript("OnClick", function(self) ES:SetAppPromoHidden(self:GetChecked() and true or false) end)

  d:SetScript("OnShow", function()
    -- Textos al mostrarse: el idioma puede haber cambiado. "join": la invitación al
    -- Discord de la ventana de opciones; "app": dónde descargar la app (el aviso bajo
    -- Escanear); si no, informar de un error
    local app, coffee, farms = d.kind == "app", d.kind == "coffee", d.kind == "farms"
    d.url = app and ES.APP_URL or coffee and ES.COFFEE_URL or farms and ES.FARMS_URL or ES.DISCORD_URL
    d:SetHeight(app and 236 or 200)
    d.hide:SetShown(app)
    d.hideLabel:SetShown(app)
    if app then
      d.title:SetText(L["App de Crafter's Journal"])
      d.text:SetText(L["Gratis, para Windows. Trae al addon el último escaneo de tu Casa de Subastas que haya subido cualquier jugador: si es reciente, no tienes que escanear tú. Copia el enlace y ábrelo en tu navegador."])
      d.label:SetText(L["Descarga (Ctrl+C para copiar):"])
      d.hideLabel:SetText(L["No volver a mostrar"])
      d.hide:SetChecked(ES.db.noAppPromo == true)
    elseif farms then
      -- (farm-more-on-web) Sin membresía ni pagos ni cuántos hay: solo que la web tiene más
      d.title:SetText(L["Spots de farmeo"])
      d.text:SetText(L["En la web están todos los spots, con lo que rinden y lo que cae. Copia el enlace y ábrelo en tu navegador."])
      d.label:SetText(L["Enlace (Ctrl+C para copiar):"])
    elseif coffee then
      d.title:SetText(L["Invítame a un café"])
      d.text:SetText(L["¿Te es útil el addon? Copia el enlace y ábrelo en tu navegador."])
      d.label:SetText(L["Enlace (Ctrl+C para copiar):"])
    elseif d.kind == "join" then
      d.title:SetText(L["Únete a nuestro Discord"])
      d.text:SetText(L["Novedades, ideas y ayuda con el addon. Copia el enlace y ábrelo en tu navegador."])
    else
      d.title:SetText(L["Informar de un error"])
      d.text:SetText(L["¿Has visto información incorrecta, un error o algo nuevo que falte? Cuéntalo en el Discord con una captura de pantalla."])
    end
    if not app and not coffee and not farms then d.label:SetText(L["Discord (Ctrl+C para copiar):"]) end
    box:SetText(d.url)
    box:SetFocus()
    box:HighlightText()
  end)
  return d
end

-- `kind`: "join" para la invitación al Discord, "app" para descargar la app, "farms" para los spots de la web, "coffee" para
-- invitar a un café (la taza de /cj opciones); sin nada, informar de un error
function ES:ShowReportDialog(kind)
  local d = ReportDialog()
  d.kind = kind
  if d:IsShown() then d:GetScript("OnShow")() else d:Show() end
end

local function CreateReport(f)
  local b = CreateFrame("Button", nil, f, "BackdropTemplate")
  f.reportButton = b
  b:SetSize(106, 24)
  b:SetPoint("TOPLEFT", 18, -15) -- a la izquierda del todo: a la derecha tapaba "Último escaneo"
  SetBackdrop(b, 12, 4)
  b:SetBackdropColor(0.12, 0.115, 0.105, 0.98)
  b:SetBackdropBorderColor(0.48, 0.40, 0.27, 1)
  b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  b.icon = b:CreateTexture(nil, "OVERLAY")
  b.icon:SetTexture(BUG_ICON)
  b.icon:SetSize(18, 18)
  b.icon:SetPoint("LEFT", 6, 0)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
  b.text:SetPoint("RIGHT", -6, 0)
  b.text:SetTextColor(1, 0.82, 0.27)
  b.text:SetText(L["Informar"])
  b:SetScript("OnClick", function() ES:ShowReportDialog() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Informar de un error"])
    GameTooltip:AddLine(L["Errores, datos incorrectos o sugerencias: en nuestro Discord."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Aviso de la app de Windows (promote-app-in-addon): una línea pequeña bajo Escanear,
-- «Deja de escanear: usa la app de Crafter's Journal»; al pulsarla, la ventana de copiar
-- con la dirección de la descarga (el juego no abre enlaces ni escribe en el
-- portapapeles). Es cierto porque la app escribe en CraftersJournalData el último
-- escaneo de tu AH que subió cualquier jugador y ES:CurrentScan lo usa si es más nuevo
-- que el tuyo (CommunityPrices.lua). Sin membresía ni nada de pago (política de Blizzard).
-- No sale si ya tienes la app (ES.HasApp), si la escondes (ES.db.noAppPromo: casilla de
-- su ventana o /cj opciones, General) ni en la copia sin la web (ES.WebEnabled)
---------------------------------------------------------------------------
-- La app está instalada y enlazada: ha escrito sus datos en CraftersJournalData (precios
-- o farmeos de la comunidad)
function ES.HasApp()
  return type(rawget(_G, "CraftersJournalPrices")) == "table"
    or type(rawget(_G, "CraftersJournalCommunity")) == "table"
end

function ES:AppPromoOn()
  -- (ES.devForceAppPromo: /cj app de DevTools.lua, para verlo teniendo la app)
  return ES.WebEnabled() and not (self.db and self.db.noAppPromo) and (ES.devForceAppPromo or not ES.HasApp())
end

-- La línea azul en sí (sin colocar): la de bajo Escanear y la de encima del botón de la AH
local function NewAppPromo(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(14)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.text:SetPoint("RIGHT", 0, 0)
  b.text:SetTextColor(0.5, 0.8, 1)
  b:SetScript("OnClick", function() GameTooltip:Hide() ES:ShowReportDialog("app") end)
  b:SetScript("OnEnter", function(self)
    self.text:SetTextColor(1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["App de Crafter's Journal"])
    GameTooltip:AddLine(L["Clic: el enlace para descargarla."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self.text:SetTextColor(0.5, 0.8, 1)
    GameTooltip:Hide()
  end)
  return b
end

local function CreateAppPromo(f)
  local b = NewAppPromo(f)
  f.appPromo = b
  b:SetPoint("TOPRIGHT", f.scanButton, "BOTTOMRIGHT", -2, -1)
  ES.appPromo = b -- (la ventana se rehace al cambiar de idioma: el último)
  ES:UpdateAppPromo()
end

-- (app-hint-first-install) La misma línea encima del botón de la AH (UI.lua, al crearlo),
-- sobre el texto de los precios: es donde el jugador va a escanear
function ES:AttachAppPromoAH(ahButton)
  if self.appPromoAH or not ahButton then return self.appPromoAH end
  local b = NewAppPromo(ahButton)
  b:SetPoint("BOTTOMRIGHT", ahButton, "TOPRIGHT", -4, 16)
  self.appPromoAH = b
  self:UpdateAppPromo()
  return b
end

function ES:UpdateAppPromo()
  local on = self:AppPromoOn()
  for _, b in ipairs({ self.appPromo or false, self.appPromoAH or false }) do
    if b then
      b.text:SetText(L["Deja de escanear: usa la app de Crafter's Journal"])
      b:SetWidth(math.max(1, b.text:GetStringWidth() or 0))
      b:SetShown(on)
    end
  end
end

function ES:SetAppPromoHidden(hidden)
  self.db.noAppPromo = hidden or nil
  self:UpdateAppPromo()
  -- (y la línea de la app del panel de farmeo, FarmUI.ShowAppNudge)
  if self.FarmUI and self.FarmUI.RenderPanel then self.FarmUI.RenderPanel() end
  if self.RenderGold then self:RenderGold() end -- (y la del pie de Mi oro)
end

---------------------------------------------------------------------------
-- Opciones: engranaje a la izquierda del idioma; abre o cierra la ventana de
-- opciones del addon (Options.lua)
---------------------------------------------------------------------------
local function CreateOptionsButton(f)
  local b = CreateFrame("Button", nil, f)
  f.optionsButton = b
  b:SetSize(20, 20) -- (el dibujo es de 64 px: reducido se ve nítido)
  b:SetPoint("RIGHT", f.languageButton, "LEFT", -6, 0)
  ES.StyleGear(b)
  b:SetScript("OnClick", function(self)
    GameTooltip:Hide()
    ES:ToggleOptions(self.covered)
    self.covered = nil
  end)
  b:SetScript("OnEnter", function(self)
    -- (read here: the click itself raises the main window over the options)
    self.covered = ES:OptionsCovered(f)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Opciones"])
    GameTooltip:AddLine(L["Ventanas, qué se propone vender, avisos y botón del minimapa."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Cabecera completa
---------------------------------------------------------------------------
function ES:CreateHeader(f)
  -- Banda marrón con líneas doradas arriba y abajo
  local band = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  band:SetPoint("TOPLEFT", 12, -10)
  band:SetPoint("TOPRIGHT", -12, -10)
  band:SetHeight(34)
  band:SetColorTexture(0.14, 0.10, 0.055, 0.96)
  for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT", 0.65 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0.45 } }) do
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint(edge[1], band, edge[1], 0, 0)
    line:SetPoint(edge[2], band, edge[2], 0, 0)
    line:SetHeight(1)
    line:SetColorTexture(0.68, 0.52, 0.20, edge[3])
  end

  -- Título, centrado en la cabecera
  local SCAN_W = 120
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.title:SetText("Crafter's Journal")
  f.title:SetTextColor(unpack(GOLD))
  f.title:SetPoint("TOP", f, "TOP", 0, -19)

  -- Escanear la AH: desde cualquier pestaña; en gris si la AH está cerrada. Debajo
  -- de la cabecera, a la derecha (bajo el idioma), en la franja del título de la
  -- página, que en todas las pantallas tiene libre ese lado.
  -- Mientras escanea, el botón muestra el % de progreso (ver RefreshScanButtons).
  -- Solo sale si se activa en las opciones (UI.lua, PlaceScanButtons)
  local scan = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  scan:SetSize(SCAN_W, 22)
  scan:SetPoint("TOPRIGHT", f, "TOPRIGHT", -49, -59)
  scan:SetText(L["Escanear"])
  scan:SetMotionScriptsWhileDisabled(true) -- el tooltip explica por qué está gris
  scan:SetScript("OnClick", function() ES.Scanner:Start("cabecera") end)
  scan:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Escanear la Casa de Subastas"])
    local wait = ES.Scanner:SecondsUntilNextScan()
    -- En gris porque lo escondiste y falta algo (ES:ScanButtonsLock): lo primero
    local lock = ES:ScanButtonsLock()
    if lock then
      GameTooltip:AddLine(lock, 1, 0.6, 0.2, true)
    elseif ES:AddForeignScanTooltip() then
      -- (show-whose-ah-scan) el de otro addon: de quién es y, si es el automático de
      -- Auctionator, cada cuánto salta
      local minutes = ES.Scanner.AuctionatorAutoscan()
      if minutes and ES.Scanner:ForeignSource() == "auctionator" then
        GameTooltip:AddLine(string.format(L["Auctionator escanea solo al abrir la Casa de Subastas (como mucho cada %d min)."], minutes),
          0.8, 0.8, 0.8, true)
      end
    elseif ES.Scanner:IsBusy() then
      GameTooltip:AddLine(L["Escaneo en curso."], 0.8, 0.8, 0.8, true)
    elseif wait > 0 then
      GameTooltip:AddLine(string.format(L["El servidor solo permite un escaneo completo cada 15 min: podrás volver a escanear en %s."],
        ES.Countdown(wait)), 1, 0.6, 0.2, true)
    elseif not ES:IsAuctionHouseOpen() then
      GameTooltip:AddLine(L["Abre la Casa de Subastas para poder escanearla."], 1, 0.6, 0.2, true)
    elseif ES.Scanner.AuctionatorProblem() then
      -- (con Auctionator, que espere a que esté listo o a su cuenta atrás; sin él no hay)
      GameTooltip:AddLine(ES.Scanner.AuctionatorProblem(), 1, 0.6, 0.2, true)
    else
      GameTooltip:AddLine(L["Descarga todas las subastas y actualiza precios, rutas y alertas."], 0.8, 0.8, 0.8, true)
    end
    -- Quién hace el escaneo, según el «Modo de escaneo»: Auctionator (y el addon lee esos
    -- datos) o el propio addon
    if ES.Scanner.UsesAuctionator() then
      GameTooltip:AddLine(L["Con Auctionator: el escaneo lo hace Auctionator (así guarda su historial de precios) y el addon lee esos mismos datos para todas las pestañas."], 0.5, 0.8, 1, true)
    else
      GameTooltip:AddLine(L["El escaneo lo pide Crafter's Journal."], 0.5, 0.8, 1, true)
    end
    -- Su botón Escanear hace un resumen que el addon no usa (Scanner.AuctionatorSummaryMode)
    -- (en gris ya lo dice arriba, sin el "usa este botón")
    if ES.Scanner.AuctionatorSummaryMode() and not lock then
      GameTooltip:AddLine(string.format(L["Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Usa este botón, o activa en las opciones de Auctionator «%s»."],
        ES.Scanner.AuctionatorScanOptionName()), 1, 0.6, 0.2, true)
    end
    local fail = ES:LastScanFail()
    if fail and fail.reason then
      GameTooltip:AddLine(string.format(L["Último intento (%s): %s"], date("%H:%M", fail.time), fail.reason), 1, 0.6, 0.2, true)
    end
    GameTooltip:Show()
  end)
  scan:SetScript("OnLeave", function() GameTooltip:Hide() end)
  scan:SetEnabled(false)
  f.scanButton = scan

  -- "Precios de hace 3 min · tu escaneo", en pequeño a la izquierda del botón; se actualiza cada 30 s
  f.lastScan = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.lastScan:SetPoint("RIGHT", scan, "LEFT", -10, 0)
  f.lastScan:SetWidth(275) -- cabe "Cancelado · último: hace 2 días" (y en ruso)
  f.lastScan:SetJustifyH("RIGHT")
  f.lastScan:SetWordWrap(false)
  -- De dónde salen los precios (tu escaneo o el de la comunidad) al pasar el ratón por
  -- encima; del ancho del texto (ES:UpdateLastScan), para no tapar nada de la página
  local hover = CreateFrame("Frame", nil, f)
  hover:SetPoint("RIGHT", f.lastScan, "RIGHT", 0, 0)
  hover:SetSize(1, 16)
  hover:EnableMouse(true)
  hover:SetScript("OnEnter", function(self)
    local s = f.lastScanScan
    if not s then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    ES.CommunityPrices.AddSourceTooltip(s)
    GameTooltip:Show()
  end)
  hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.lastScanHover = hover
  local ticker = CreateFrame("Frame", nil, f)
  ticker.elapsed = 0
  ticker:SetScript("OnUpdate", function(self, delta)
    self.elapsed = self.elapsed + (delta or 0)
    if self.elapsed < 30 then return end
    self.elapsed = 0
    ES:UpdateLastScan()
  end)

  CreateLanguage(f)
  CreateOptionsButton(f)
  CreateReport(f)
  CreateAppPromo(f)
  -- Exportar a la web (Export.lua): solo en la copia del desarrollador (ES.WebEnabled, Core.lua)
  if ES.CreateExportButton and ES.WebEnabled() then ES:CreateExportButton(f) end

  local close =CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -3, -3)
  f.closeButton = close
end
