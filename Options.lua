local _, ES = ...
local L = ES.L

---------------------------------------------------------------------------
-- Opciones del addon, en su propia ventana (ES:OpenOptions): la abren el engranaje de
-- la cabecera (junto al idioma), /cj opciones y "Todas las opciones" del menú del
-- engranaje de las ventanas junto al vendedor, la AH y la profesión. A la izquierda,
-- las categorías (General y una por pestaña o ventana con opciones); a la derecha, las
-- casillas de la elegida. Ya no se registran en las opciones del juego (AddOns).
-- Si salen solas las ventanas junto al vendedor y junto a la Casa de Subastas, y si se
-- propone vender tu equipo (ligado o en un conjunto), entre otras:
--   ES.db.protectGear      = true: tu equipo (ligado o en un conjunto) no se propone
--                            vender (InventoryUI.lua). Por defecto no: se propone todo
--   ES.db.noChatAlerts     = true: sin los avisos del chat tras un escaneo (recetas
--                            de botín en la AH, ruta que cuesta más con precios nuevos)
--   ES.db.minimap.hide     = true: sin botón del minimapa (LibDBIcon)
--   ES.db.noVendorWindow   = true: no sale la ventana junto al vendedor
--   ES.db.noCraftWindow    = true: no sale la ventana de Ganar dinero junto a la
--                            ventana de una profesión (CraftWindowUI.lua)
--   ES.db.noAppPromo       = true: sin el aviso de la app de Windows bajo Escanear
--                            (HeaderUI.lua, CreateAppPromo)
--   ES.db.noCraftStop      = true: no se para la fabricación en serie al llegar al tope
--                            del rango o al final de la ruta (ES:CheckCraftStop)
--   ES.db.noAuctionWindows = true: no sale sola la lista de compra junto a la AH; el
--                            botón de la AH la sigue abriendo a mano
--   ES.db.noAuctionSellWindow = true: no sale la ventana de vender en la AH lo de tus
--                            bolsas (AuctionSellUI.lua). Antes iba con noAuctionWindows:
--                            quien la tenía desactivada sigue sin las dos (ver Migrate)
--   ES.db.noBulkConfirm    = true: Vender todo / Comprar todo junto al vendedor y vender al
--                            vendedor desde el Inventario, sin preguntar antes (VendorUI.lua,
--                            InventoryUI.lua). Se apaga también con "No volver a mostrar"
--   ES.db.noScanButtons    = true: «Esconder el botón Escanear»: sin el botón Escanear de
--                            la cabecera (UI.lua, PlaceScanButtons); el de encima de la AH
--                            sale siempre. CurseForge: ya tenían el de Auctionator. Solo
--                            en el modo Auctionator; con Auctionator en modo resumen se ve
--                            en gris con lo que falta (UI.lua, ScanButtonsLock), y en modo
--                            Crafter's Journal se ve y se puede pulsar (ScanButtonsOn)
--   ES.db.noAuctionator    = true: aunque Auctionator esté cargado, no se usa: escanea el
--                            addon y todo sale de lo suyo (Scanner.UsesAuctionator). En
--                            General, «Modo de escaneo»: dos casillas, Auctionator o
--                            Crafter's Journal; sin Auctionator, la suya en gris
-- Todas salen por defecto (es lo normal del addon), salvo protectGear; la primera vez que sale cada ventana se dice en el chat que se puede quitar aquí (ES:WindowTip)
-- (simplify-addon-options, Bruno 18-12: menos opciones. Quitadas: el aviso de zona de
-- farmeo, el historial de oro (se apunta siempre), confirmar al anunciar y avisar con
-- precios viejos (anunciar ya comprueba el precio en la AH), la duración de las subastas
-- (está en la ventana de vender), el tamaño de las tandas (50), «Precios viejos a partir
-- de» (6 h), usar la demanda de TSM y los precios de Auctionator o TSM (siempre, si los
-- tienes) y el precio al apuntar en Inversiones (la ventana recuerda lo último elegido).
-- Las tres confirmaciones de vender o comprar de golpe son ahora una: noBulkConfirm)
---------------------------------------------------------------------------

function ES:VendorWindowOn() return not (self.db and self.db.noVendorWindow) end
function ES:AuctionWindowsOn() return not (self.db and self.db.noAuctionWindows) end
function ES:AuctionSellWindowOn() return not (self.db and self.db.noAuctionSellWindow) end

-- Una vez: quien había quitado las ventanas de la AH (eran una sola opción) tampoco
-- ve la de vender ahora que va aparte
function ES:MigrateWindowOptions()
  local db = self.db
  if not db then return end
  -- (noAHButton: la opción de quitar el botón de encima de la AH, de versiones antiguas.
  -- Ese botón sale ahora siempre y la opción de esconder es solo la de la cabecera: lo
  -- guardado no se pasa a ella, se borra)
  db.noAHButton = nil
  db.scanButtons = nil -- (de una prueba en la que venían desactivados por defecto)
  -- (los umbrales de la demanda de TSM: sus deslizadores ya no están en las opciones, así
  -- que un valor guardado no se podría deshacer; vuelven los de por defecto)
  db.tsmMinSold, db.tsmMinRate = nil, nil
  -- (simplify-addon-options: opciones quitadas; lo guardado no se podría deshacer)
  db.noFarmZoneNotice, db.noGoldBook, db.noPostConfirm, db.noOldPricesConfirm = nil, nil, nil, nil
  db.batchCrafts, db.scanStaleMinutes, db.noTsmDemand, db.noAddonPrices = nil, nil, nil, nil
  -- (las tres confirmaciones de vender o comprar de golpe, ahora una: sin preguntar solo
  -- si ya no preguntaba ninguna de las tres)
  if db.noSellAllConfirm and db.noBuyAllConfirm and db.noInventorySellConfirm then db.noBulkConfirm = true end
  db.noSellAllConfirm, db.noBuyAllConfirm, db.noInventorySellConfirm = nil, nil, nil
  if db.sellWindowSplit then return end
  db.sellWindowSplit = true
  if db.noAuctionWindows and db.noAuctionSellWindow == nil then db.noAuctionSellWindow = true end
  db.auctionSellWindow = nil -- (de una prueba en la que venía desactivada por defecto)
end

-- La primera vez que sale sola cada ventana (junto al vendedor, la AH o la
-- profesión), un aviso en el chat: se puede quitar en /cj opciones. CurseForge: no
-- sabían que se podía y les parecía que el addon se metía en medio
local TIPS = {
  vendor = "Esta ventana sale sola al abrir un vendedor. Si no la quieres, quítala en /cj opciones.",
  shopping = "La lista de compra sale sola al abrir la Casa de Subastas. Si no la quieres, quítala en /cj opciones.",
  sell = "La ventana de vender en la AH sale sola al abrir la Casa de Subastas. Si no la quieres, quítala en /cj opciones.",
  craft = "Esta ventana sale sola al abrir una profesión. Si no la quieres, quítala en /cj opciones.",
}
-- Nombre de una opción (su etiqueta en el panel), para el menú del engranaje
local function OptionLabel(key)
  for _, o in ipairs(ES.OPTIONS or {}) do
    if o.key == key then return L[o.label] end
  end
end
ES.OptionLabel = OptionLabel -- (también el diálogo de confirmar: ES:Confirm, UI.lua)

-- Menú pequeño del engranaje: la opción justa de esa ventana ("No mostrar esta
-- ventana", lo mismo que quitar su casilla en las opciones) y, debajo, todas las
-- opciones. Antes el engranaje abría el panel entero y había que buscar la casilla
local function GearMenu(gear, frame, key)
  local m = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  m:SetSize(316, 124)
  m:SetPoint("TOPRIGHT", gear, "BOTTOMRIGHT", 6, -4)
  if m.SetFrameStrata then m:SetFrameStrata("DIALOG") end
  if m.SetClampedToScreen then m:SetClampedToScreen(true) end
  m:EnableMouse(true)
  m:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  m:SetBackdropColor(0.08, 0.06, 0.04, 0.98)
  m:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  m.title:SetPoint("TOPLEFT", 12, -10)
  m.title:SetPoint("RIGHT", -12, 0)
  m.title:SetJustifyH("LEFT")
  m.title:SetWordWrap(false)
  m.off = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
  m.off:SetSize(292, 24)
  m.off:SetPoint("TOP", 0, -30)
  m.off:SetScript("OnClick", function()
    m.open = false
    m:Hide()
    ES:SetOption(key, false) -- (como quitar su casilla: la ventana se cierra al momento)
    ES:Print(string.format(L["%s: desactivada. Vuelve a activarla en /cj opciones."], OptionLabel(key) or key))
  end)
  m.note = m:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  m.note:SetPoint("TOP", m.off, "BOTTOM", 0, -5)
  m.note:SetWidth(292)
  m.all = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
  m.all:SetSize(292, 22)
  m.all:SetPoint("BOTTOM", 0, 10)
  m.all:SetScript("OnClick", function()
    m.open = false
    m:Hide()
    ES:OpenOptions(ES:OptionCategory(key)) -- (en la categoría de esta ventana)
  end)
  -- Textos al mostrarse (el idioma puede haber cambiado)
  m:SetScript("OnShow", function()
    m.title:SetText(OptionLabel(key) or "Crafter's Journal")
    m.off:SetText(L["No mostrar esta ventana"])
    m.note:SetText(L["Se vuelve a activar en /cj opciones."])
    m.all:SetText(L["Todas las opciones"])
  end)
  m:SetScript("OnHide", function() m.open = false end)
  m:Hide()
  return m
end

-- Dibujo de un botón de engranaje (el de las ventanas de al lado y el de la cabecera)
-- El engranaje de 64 px del mapa (el cuarto de arriba a la izquierda del archivo): se
-- ve nítido al reducirlo. El de antes (UI-OptionsButton) es pequeño y salía borroso.
-- En gris y teñido de dorado
local GEAR = "Interface\\WorldMap\\Gear_64.png"
local function GearTexture(tex, r, g, b)
  if not tex then return end
  tex:SetTexture(GEAR)
  tex:SetTexCoord(0, 0.5, 0, 0.5)
  tex:SetDesaturated(true)
  tex:SetVertexColor(r, g, b)
end
function ES.StyleGear(b)
  -- Apagado como el resto de la cabecera; al pasar el ratón, se ilumina el mismo engranaje
  -- (el recuadro de UI-Common-MouseHilight se veía como un cuadrado)
  b:SetNormalTexture(GEAR)
  GearTexture(b:GetNormalTexture(), 0.88, 0.72, 0.38)
  local hover = b:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  GearTexture(hover, 1, 0.85, 0.45)
  hover:SetAlpha(0.5)
  b:SetHighlightTexture(hover, "ADD")
  b:SetPushedTexture(GEAR)
  local pushed = b:GetPushedTexture()
  if pushed then
    GearTexture(pushed, 0.66, 0.54, 0.3)
    pushed:ClearAllPoints()
    pushed:SetPoint("TOPLEFT", 1, -1)
    pushed:SetPoint("BOTTOMRIGHT", 1, -1)
  end
end

-- Engranaje en la esquina de las ventanas que salen solas (vendedor, AH, profesión).
-- `close`: su ✕, si tiene (va a su izquierda). `key`: la opción que la quita; con
-- ella, el clic abre un menú pequeño con esa opción (GearMenu); sin ella, el panel
function ES:OptionsGear(frame, close, key)
  local b = CreateFrame("Button", nil, frame)
  b:SetSize(18, 18)
  -- La ✕ (UIPanelCloseButton) mide 32 px con ~6 de aire alrededor del dibujo: pegado a
  -- su borde ya queda separado. Antes iba 4 px dentro y se montaba sobre la ✕ (y algo
  -- más alto, el dibujo de la ✕ está 1 px por debajo del centro)
  if close then b:SetPoint("RIGHT", close, "LEFT", 0, -1) else b:SetPoint("TOPRIGHT", -9, -9) end
  ES.StyleGear(b)
  b:SetScript("OnClick", function()
    if not key then ES:OpenOptions() return end
    b.menu = b.menu or GearMenu(b, frame, key)
    GameTooltip:Hide()
    -- (abierto o no: su propia marca, que OnHide pone a false también cuando se
    -- cierra la ventana de debajo)
    b.menu.open = not b.menu.open
    b.menu:SetShown(b.menu.open)
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Opciones"])
    GameTooltip:AddLine(L["Clic: dejar de mostrar esta ventana, o ver todas las opciones."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame.optionsGear = b
  return b
end

function ES:WindowTip(kind)
  local db = self.db
  if not db or not TIPS[kind] then return end
  if type(db.windowTips) ~= "table" then db.windowTips = {} end
  if db.windowTips[kind] then return end
  db.windowTips[kind] = true
  self:Print(L[TIPS[kind]])
end
function ES:CraftWindowOn() return not (self.db and self.db.noCraftWindow) end

-- Duración fija de las subastas que anuncia el addon (ES.db.auctionHours: 2, 8 o 24, se
-- elige en la ventana de vender en la AH: AuctionSellUI.lua), o nil si es automática (la de por defecto: el Inventario y la ventana de vender eligen
-- 24 h o 8 h según las alertas; la ruta, 24 h).
-- CurseForge: querían anunciar siempre a 2 h en vez de 8
local AUCTION_HOURS = { [2] = true, [8] = true, [24] = true }
function ES:AuctionHours()
  local h = self.db and self.db.auctionHours
  return AUCTION_HOURS[h] and h or nil
end

-- Cambia una opción (on: la casilla marcada) y lo aplica al momento: la pestaña
-- Inventario y las ventanas del vendedor y la AH, si están abiertos
function ES:SetOption(key, on)
  self.db[key] = (not on) or nil
  self:ApplyOptions(key, on)
end

function ES:ApplyOptions(key, on)
  if self.RenderInventory then self:RenderInventory() end
  if self.VendorShop and self.VendorShop.Refresh then self.VendorShop:Refresh() end
  if self.AuctionSell and self.AuctionSell.Refresh then self.AuctionSell:Refresh() end
  if self.CraftWindow and self.CraftWindow.Refresh then self.CraftWindow:Refresh() end
  -- (la lista de compra: desactivada se quita; activada sale la próxima vez que
  -- abras la AH, o ya con el botón de encima de la AH)
  local mini = self.ShoppingMini and self.ShoppingMini()
  if key == "noAuctionWindows" and not on and mini then mini:Hide() end
  -- (el botón Escanear de la cabecera: al momento, a la vista o escondido, y en gris si
  -- está escondido con Auctionator en modo resumen, ES:ScanButtonsLock)
  -- (el «Modo de escaneo»: cambian los botones y de dónde salen los precios de
  -- Inversiones y de respaldo, Scanner.UsesAuctionator)
  -- (el escaneo en curso del otro modo no se guarda: Scanner:OnModeChanged)
  if key == "noAuctionator" and self.Scanner and self.Scanner.OnModeChanged then self.Scanner:OnModeChanged() end
  if (key == "noScanButtons" or key == "noAuctionator") and self.PlaceScanButtons then
    self:PlaceScanButtons()
    self:RefreshScanButtons()
  end
  if key == "noAuctionator" then
    if self.PriceHistory then self.PriceHistory.Clear() end
    if self.RefreshAllViews then self:RefreshAllViews() end
    -- (Inversiones: sus precios salen de Auctionator o de tus escaneos; si se ve)
    if self.RenderInvest then self:RenderInvest() self:RenderInvestItem() end
  end
end

local OPTIONS = {
  -- General
  -- (se guarda en ES.db.minimap.hide, el sitio de LibDBIcon: también /cj minimap)
  { key = "minimap", cat = "general", label = "Botón del minimapa", desc = "El botón de Crafter's Journal junto al minimapa. También con /cj minimap.",
    get = function() return not (ES.db.minimap and ES.db.minimap.hide) end,
    set = function(on) ES:SetMinimapShown(on) end },
  -- (stretch-main-window) Las dos ventanas, a su tamaño; la esquina hace lo mismo con clic derecho
  { key = "resetSize", cat = "general", kind = "button", label = "Tamaño de la ventana", button = "Restablecer tamaño",
    desc = "La ventana principal y la de opciones vuelven a su tamaño normal. También con clic derecho en la esquina de cada una.",
    click = function() ES:ResetMainSize() ES:OptionsWindow().resetSize() end },
  { key = "noWhatsNew", cat = "general", label = "Mostrar las novedades al actualizar",
    desc = "Tras actualizar el addon, una ventana con lo nuevo de esa versión (una vez por versión). También se quita con su casilla \"No volver a mostrar\"." },
  -- Botón Exportar a la web de la cabecera (Export.lua). Se guarda en ES.db.noExportButton
  -- (desmarcada = true); también se oculta con la casilla de su ventana
  -- (en desarrollo: solo en la copia del desarrollador, ES.WebEnabled en Core.lua)
  { key = "noExportButton", cat = "general", label = "Botón Exportar a la web",
    available = function() return ES.WebEnabled() end,
    desc = "En la cabecera de la ventana, junto a Informar: un código con tu ruta para verla en la web, fuera del juego. También se oculta desde su ventana.",
    get = function() return not ES.db.noExportButton end,
    set = function(on) ES:SetExportButtonHidden(not on) ES:ApplyOptions("noExportButton", on) end },
  -- Aviso de la app de Windows bajo Escanear (HeaderUI.lua, CreateAppPromo). Se guarda en
  -- ES.db.noAppPromo (desmarcada = true); también se oculta con la casilla de su ventana
  { key = "noAppPromo", cat = "general", label = "Aviso de la app de Crafter's Journal",
    available = function() return ES.WebEnabled() end,
    desc = "Bajo Escanear, en la cabecera: dónde descargar la app. No sale si ya la tienes.",
    get = function() return not ES.db.noAppPromo end,
    set = function(on) ES:SetAppPromoHidden(not on) ES:ApplyOptions("noAppPromo", on) end },
  -- Sin el cobre en lo que vale 1 de oro o más (ES.HideCopper, UI.lua): en todo el addon
  { key = "hideCopper", cat = "general", label = "Ocultar el cobre cuando hay oro",
    desc = "En todo el addon, las cantidades de 1 de oro o más salen sin el cobre (redondeadas a la plata): 12g 35s en vez de 12g 34s 87c.",
    get = function() return ES.db.hideCopper ~= false end, -- (activada por defecto; Bruno: «la dejamos pulsada para todos»)
    set = function(on) if on then ES.db.hideCopper = nil else ES.db.hideCopper = false end ES:ApplyOptions("hideCopper", on) ES:RefreshMoney() end },
  { key = "noChatAlerts", cat = "general", label = "Avisos en el chat",
    desc = "Tras un escaneo: recetas de botín que te faltan y están en la AH, y si tu ruta empezada cuesta bastante más con los precios nuevos. Desactivados, la ruta lo sigue diciendo en su línea de estado." },
  -- Modo de escaneo (Scanner.UsesAuctionator): con Auctionator o solo con Crafter's
  -- Journal, una de las dos casillas (CreateRadio). Se guarda en ES.db.noAuctionator
  -- (Crafter's Journal = true). Sin Auctionator cargado, marcada Crafter's Journal y
  -- Auctionator en gris. También en Novedades, con las mismas casillas (WhatsNew.lua); allí,
  -- bajo cada casilla, su `short` (aquí, su `desc`)
  { key = "noAuctionator", cat = "general", kind = "radio", label = "Modo de escaneo",
    value = function() return ES.Scanner.UsesAuctionator() end,
    enabled = function() return ES.Scanner.HasAuctionator() end,
    choices = {
      { on = true, text = "Auctionator",
        desc = "El botón Escanear lanza el escaneo completo de Auctionator (un escaneo para los dos addons) y la pestaña Inversiones usa su historial de precios.",
        offDesc = "No está instalado: Crafter's Journal escanea solo.",
        short = "Un solo escaneo para los dos addons. Inversiones usa su historial de precios.",
        enabled = function() return ES.Scanner.HasAuctionator() end },
      { on = false, text = "Crafter's Journal",
        desc = "Crafter's Journal escanea solo y usa únicamente lo suyo: sus escaneos y los 21 días de precios que apunta, nada de Auctionator. Si lo tienes, su botón de escaneo completo espera entonces los 15 min del servidor.",
        short = "Escanea por su cuenta y solo usa sus propios datos. No hace falta ningún addon más." },
    } },
  -- Lista de compra
  { key = "noAuctionWindows", cat = "shopping", label = "Lista de compra junto a la Casa de Subastas",
    desc = "Al abrir la AH: lo que te falta para tu ruta o para el lote de Ganar dinero, para comprarlo. Desactivada, se sigue pudiendo abrir con el botón de encima de la AH." },
  -- Cuánto se compra en amarillo y verde (openspec buy-cushion; Planner.BuyCushion). Solo
  -- aquí: Optimista y la fila de la pestaña Ruta se quitaron (openspec remove-lucky-cushion)
  { key = "buyCushion", cat = "shopping", kind = "segmented", label = "Cuánto compras en amarillo y verde",
    desc = "En amarillo y verde no todas las fabricaciones suben punto. Segura: con margen, casi nunca vuelves a comprar. Media: lo de media, menos sobrante a cambio de algún viaje más a la AH. La ruta y su coste no cambian.",
    choices = { { value = "safe", text = "Segura" }, { value = "mean", text = "Media" } },
    default = "safe", apply = function(v) ES:SetBuyCushion(v or ES.db.buyCushion or "safe") end },
  -- Casa de Subastas
  -- Esconder el botón Escanear de la cabecera (marcada = escondido; se guarda en
  -- ES.db.noScanButtons). El de encima de la AH, que abre el addon, sale siempre. Solo en
  -- el modo Auctionator: en modo Crafter's Journal se ve siempre (ES:ScanButtonsOn) y la
  -- casilla sale en gris. `descArg`: el nombre de la opción de Auctionator, en su idioma
  { key = "noScanButtons", cat = "auction", label = "Esconder el botón Escanear",
    desc = "Para escanear con el botón Escanear de Auctionator en vez del de Crafter's Journal. Antes activa en Auctionator el escaneo completo: Opciones > AddOns > Auctionator > Advanced > «%s». Marcada, se esconde el botón Escanear de dentro del addon; el de encima de la AH sigue para abrir el addon. Solo con el modo de escaneo Auctionator.",
    descArg = function() return ES.Scanner.AuctionatorScanOptionName() end,
    get = function() return ES.db.noScanButtons == true end,
    set = function(on) ES.db.noScanButtons = on or nil ES:ApplyOptions("noScanButtons", on) end,
    enabled = function() return ES.Scanner.UsesAuctionator() end },
  -- (open-ah-without-scan) Cuándo escanea el botón de encima de la AH al pulsarlo para
  -- abrir el addon (ES.db.ahButtonScan, ES:AHButtonScans): siempre que se pueda, solo con
  -- precios viejos (por defecto) o nunca (escanear solo con Escanear de la cabecera)
  { key = "ahButtonScan", cat = "auction", kind = "segmented", label = "Escanear al abrir el addon desde la AH",
    desc = "Qué hace el botón de encima de la AH, además de abrir el addon. Siempre: escanea cada vez que se pueda (el servidor deja un escaneo completo cada 15 min). Si hace falta: solo si no hay precios o tienen más de 6 h. Nunca: solo abre el addon; escaneas tú con Escanear en la cabecera.",
    choices = { { value = "always", text = "Siempre" }, { value = "stale", text = "Si hace falta" }, { value = "never", text = "Nunca" } },
    default = "stale", apply = function() if ES.RefreshScanButtons then ES:RefreshScanButtons() end end },
  { key = "noAuctionSellWindow", cat = "auction", label = "Vender en la AH desde tus bolsas",
    desc = "Al abrir la AH: una ventana con lo de tus bolsas que se vende mejor en la AH. Clic en una fila para anunciarlo." },
  -- Modo seguro para mando (ES:GamepadSafe, AuctionUI.lua): por defecto apagado. Se
  -- guarda en ES.db.gamepadSafe (marcada = true)
  { key = "gamepadSafe", cat = "auction", label = "Modo seguro para mando",
    desc = "Solo si juegas con mando y, tras comprar en la AH desde la Lista de compra, el mando deja de funcionar hasta el /reload. Marcada, el addon solo escribe el nombre del material en la búsqueda de la AH: pulsas Buscar, eliges el objeto y pones la cantidad tú. Desmarcada (lo normal), abre la compra con la cantidad puesta.",
    get = function() return ES.db.gamepadSafe == true end,
    set = function(on) ES.db.gamepadSafe = on or nil ES:ApplyOptions("gamepadSafe", on) end },
  -- Vendedor
  { key = "noVendorWindow", cat = "vendor", label = "Ventana junto al vendedor",
    desc = "Al abrir un vendedor: lo que te falta de la lista de compra y lo que puedes venderle, con los botones Comprar todo y Vender todo." },
  -- Confirmar antes de las acciones de golpe (ES:Confirm, UI.lua): Vender todo y Comprar
  -- todo de la ventana junto al vendedor y vender al vendedor desde el Inventario. Eran
  -- tres casillas (simplify-addon-options: una). Su casilla "No volver a mostrar" la apaga
  { key = "noBulkConfirm", cat = "vendor", label = "Confirmar antes de comprar o vender de golpe",
    desc = "Al pulsar Vender todo o Comprar todo en la ventana junto al vendedor, o vender al vendedor desde la pestaña Inventario, pregunta antes qué compra o vende y por cuánto." },
  -- Inventario (qué se propone vender: también la ventana del vendedor)
  -- (por defecto desactivada: se propone todo y lo tuyo lo apartas con clic derecho)
  { key = "protectGear", cat = "inventory", label = "No vender tu equipo",
    desc = "Activado, el equipo ligado a ti (tu otro equipo, lo de las misiones) y el de los conjuntos del gestor de equipo no se propone vender (ni Vender todo lo vende); los verdes sin ligar de botín, lo que fabricas y lo gris, sí. Desactivado, se propone todo: lo que quieras guardar, clic derecho y no se vende nunca.",
    get = function() return ES.db.protectGear == true end,
    set = function(on) ES.db.protectGear = on or nil ES:ApplyOptions("protectGear", on) end },
  -- Inversiones (Invest.lua; la cartera es siempre de la cuenta: todos tus personajes)
  -- Borrar un movimiento (su X en el detalle) pregunta antes (InvestUI.lua, ES:Confirm)
  { key = "noInvestDeleteConfirm", cat = "invest", label = "Confirmar antes de borrar un movimiento",
    desc = "Al pulsar la X de una compra o venta en el detalle de un objeto, pregunta antes de borrarla." },
  -- Ventas de la AH cobradas en el correo de objetos con inversión abierta: una ventana
  -- para apuntarlas (InvestMail.lua). Se guarda en ES.db.noInvestMailSales (desmarcada = true)
  { key = "noInvestMailSales", cat = "invest", label = "Preguntar al cobrar ventas del correo",
    desc = "Al cobrar en el buzón una venta de la AH de un objeto en el que tienes inversión, sale una ventana para apuntarla en Inversiones con la cantidad, el total y la comisión de la factura. Lo que no está en tu cartera no se pregunta." },
  -- Compras de la AH recogidas en el correo de objetos con inversión abierta: se apuntan solas
  -- (Invest.AutoBuy). Se guarda en ES.db.noInvestAutoBuy (desmarcada = true)
  { key = "noInvestAutoBuy", cat = "invest", label = "Apuntar solas las compras de la AH",
    desc = "Al recoger del buzón algo que compraste en la AH y en lo que tienes o has tenido inversión, se apunta solo en Inversiones con su cantidad y precio. Lo que nunca ha estado en tu cartera no se toca." },
  -- Columnas de la vista de lista que no se ven (InvestUI.lua, ES.InvestListColumns)
  { key = "investHiddenColumns", cat = "invest", kind = "hide", label = "Columnas de la lista",
    desc = "Clic en una columna para ocultarla de la vista de lista (o volver a mostrarla). El nombre del objeto gana el sitio.",
    items = function() return ES.InvestListColumns.Items() end,
    isHidden = function(key) return ES.InvestListColumns.IsHidden(key) end,
    setHidden = function(key, on) ES.InvestListColumns.SetHidden(key, on) end },
  -- Profesiones: parar la fabricación en serie al llegar al tope del rango o al final de
  -- la ruta empezada (ES:CheckCraftStop, ProfessionUI.lua). Se guarda en ES.db.noCraftStop
  -- (desmarcada = true: sigue fabricando todas las que pediste)
  { key = "noCraftStop", cat = "professions", label = "Parar de fabricar al llegar al tope o al final de la ruta",
    desc = "Al subir un punto: si llegas al tope de tu rango (75 sin Oficial, 150 sin Experto...) o al final de la ruta empezada, se para la fabricación en serie y se dice en el chat por qué. Desactivada, se fabrican todas las que pediste aunque ya no suban nada." },
  -- Ganar dinero (la ventana junto a la profesión enseña lo que propone esa pestaña)
  { key = "noCraftWindow", cat = "earn", label = "Ventana junto a la profesión",
    desc = "Al abrir una profesión: lo que la pestaña Ganar dinero propone fabricar de esa profesión. Clic en una fila para fabricarlo." },
}

-- Cambió un umbral de mercado: Ganar dinero y lo que dependa de las alertas, de nuevo
local function ApplyMarketSetting()
  if ES.Earn and ES.Earn.Clear then ES.Earn:Clear(true) end
  if ES.RefreshAllViews then ES:RefreshAllViews() end
  ES:ApplyOptions()
end
ES.OPTIONS = OPTIONS -- (el menú del engranaje saca de aquí el nombre de cada ventana)

-- Categorías de la ventana, en el orden de la lista de la izquierda: General y una por
-- pestaña o ventana que tiene opciones (cada opción dice la suya en `cat`). Con
-- `build`, la página es propia (no de casillas): build(ventana, padre, ancho) la crea
-- con su :Refresh() y, si tiene, su `header` (botones en la línea del título)
local CATEGORIES = {
  { key = "general",   label = "General" },
  -- Orden y visibilidad de las pestañas de la ventana principal (TabsOptionsUI.lua)
  { key = "tabs",      label = "Pestañas",
    build = function(f, parent, width) return ES:CreateTabsOptionsPage(f, parent, width) end },
  { key = "shopping",  label = "Lista de compra" },
  { key = "auction",   label = "Casa de Subastas" },
  { key = "vendor",    label = "Vendedor" },
  { key = "inventory", label = "Inventario" },
  { key = "professions", label = "Profesiones" },
  { key = "earn",      label = "Ganar dinero" },
  { key = "invest",    label = "Inversiones" },
}
ES.OPTION_CATEGORIES = CATEGORIES

-- Categoría de una opción (para abrir la ventana justo donde está)
function ES:OptionCategory(key)
  for _, o in ipairs(OPTIONS) do
    if o.key == key then return o.cat end
  end
end

---------------------------------------------------------------------------
-- Ventana de opciones, al estilo de la del diario de mazmorras: cabecera con el
-- título y la ✕, categorías a la izquierda y, a la derecha, el nombre de la elegida
-- y sus casillas (con rueda y guía si no caben)
---------------------------------------------------------------------------
local WIN_W, WIN_H = 660, 440
local PAD, TOP = 14, 52       -- márgenes; TOP: bajo la cabecera
local SIDE_W = 176            -- lista de categorías
local GOLD = { 0.96, 0.79, 0.25 }
local CONTENT_W = WIN_W - PAD * 2 - SIDE_W - 8 - 24 -- ancho de las casillas (sin la guía)
local DESC_W = CONTENT_W - 44

local function Box(parent, r, g, b, a)
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  p:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  p:SetBackdropColor(r, g, b, a)
  p:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  return p
end

-- Una casilla: marca, nombre y, debajo, qué hace
local function CreateCheck(page, o)
  local cb = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
  cb:SetSize(26, 26)
  cb.label = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 6, 1)
  cb.label:SetWidth(DESC_W)
  cb.label:SetJustifyH("LEFT")
  cb.desc = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cb.desc:SetPoint("TOPLEFT", cb.label, "BOTTOMLEFT", 0, -5)
  cb.desc:SetWidth(DESC_W)
  cb.desc:SetJustifyH("LEFT")
  cb.desc:SetTextColor(0.78, 0.74, 0.66)
  cb.option = o
  cb:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    if o.set then o.set(on) else ES:SetOption(o.key, on) end
    if page.Refresh then page:Refresh() end -- (otra fila puede depender de ella: en gris)
  end)
  return cb
end

-- Un selector de segmentos (o.kind == "segmented"): nombre, qué hace y, debajo, un botón
-- por opción (ES.UI.Segmented, InvestUI.lua). Guarda ES.db[o.key] (nada si es la de por
-- defecto). o = { choices = { { value, text } }, default, apply() opcional }
local function SegmentedValue(o)
  local v = ES.db[o.key]
  for _, c in ipairs(o.choices) do if c.value == v then return v end end
  return o.default
end

local function CreateSegmented(page, o)
  local row = CreateFrame("Frame", nil, page)
  row:SetSize(CONTENT_W, 60)
  row.option, row.isRow = o, true
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.label:SetPoint("TOPLEFT", 32, -5)
  row.label:SetWidth(DESC_W)
  row.label:SetJustifyH("LEFT")
  row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -5)
  row.desc:SetWidth(DESC_W)
  row.desc:SetJustifyH("LEFT")
  row.desc:SetTextColor(0.78, 0.74, 0.66)
  -- (los botones caben en el ancho del texto: con cuatro, 110 cada uno se salía de la
  -- ventana y el último no se veía)
  row.textW = DESC_W
  local segW = math.min(110, math.floor((DESC_W - 2) / #o.choices))
  row.select = ES.UI.Segmented(row, o.choices, function(v)
    ES.db[o.key] = v ~= o.default and v or nil
    if o.apply then o.apply(v) end
  end, segW, 22)
  row.select:SetPoint("TOPLEFT", row.desc, "BOTTOMLEFT", 0, -8)
  function row.Refresh()
    row.label:SetText(L[o.label])
    row.desc:SetText(L[o.desc])
    row.select:SetValue(SegmentedValue(o))
    local descH = tonumber(row.desc:GetStringHeight()) or 0
    return 5 + 14 + 5 + descH + 8 + 24 + 4
  end
  return row
end

-- Un botón (o.kind == "button"): nombre, qué hace y, debajo, el botón. o = { button, click }
local function CreateButtonRow(page, o)
  local row = CreateFrame("Frame", nil, page)
  row:SetSize(CONTENT_W, 60)
  row.option, row.isRow = o, true
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.label:SetPoint("TOPLEFT", 32, -5)
  row.label:SetWidth(DESC_W)
  row.label:SetJustifyH("LEFT")
  row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -5)
  row.desc:SetWidth(DESC_W)
  row.desc:SetJustifyH("LEFT")
  row.desc:SetTextColor(0.78, 0.74, 0.66)
  row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.button:SetSize(180, 22)
  row.button:SetPoint("TOPLEFT", row.desc, "BOTTOMLEFT", 0, -8)
  row.button:SetScript("OnClick", function() o.click() end)
  function row.Refresh()
    row.label:SetText(L[o.label])
    row.desc:SetText(L[o.desc])
    row.button:SetText(L[o.button])
    ES.UI.FitButton(row.button, 180, DESC_W)
    local descH = tonumber(row.desc:GetStringHeight()) or 0
    return 5 + 14 + 5 + descH + 8 + 22 + 6
  end
  return row
end

-- Una de varias casillas (o.kind == "radio"): el nombre y, justo debajo, una casilla por
-- opción con qué hace; marcar una desmarca las otras (y marcar la marcada no la quita).
-- o = { value() -> el `on` elegido, choices = { { on, text, desc, offDesc, enabled() } } }:
-- elegir una es ES:SetOption(o.key, on). Una en gris (enabled() falso) dice su offDesc
local RADIO_X = 26 -- (las casillas, bajo el nombre)
local function CreateRadio(page, o)
  local row = CreateFrame("Frame", nil, page)
  row:SetSize(CONTENT_W, 60)
  row.option, row.isRow = o, true
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.label:SetPoint("TOPLEFT", 32, -5)
  row.label:SetWidth(DESC_W)
  row.label:SetJustifyH("LEFT")
  row.choices = {}
  for i, c in ipairs(o.choices) do
    local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 6, 1)
    cb.label:SetWidth(DESC_W - RADIO_X)
    cb.label:SetJustifyH("LEFT")
    cb.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.desc:SetPoint("TOPLEFT", cb.label, "BOTTOMLEFT", 0, -5)
    cb.desc:SetWidth(DESC_W - RADIO_X)
    cb.desc:SetJustifyH("LEFT")
    cb.desc:SetTextColor(0.78, 0.74, 0.66)
    cb.choice = c
    cb:SetScript("OnClick", function()
      if (not c.enabled or c.enabled()) and o.value() ~= c.on then ES:SetOption(o.key, c.on) end
      if page.Refresh then page:Refresh() else row.Refresh() end -- (y vuelve a marcar la suya)
    end)
    row.choices[i] = cb
  end

  -- Textos, la elegida y cuáles se pueden tocar; devuelve lo que mide la fila
  function row.Refresh()
    row.label:SetText(L[o.label])
    local current = o.value()
    local y = -(5 + 14 + 6)
    for _, cb in ipairs(row.choices) do
      local c = cb.choice
      local can = not c.enabled or c.enabled()
      cb:ClearAllPoints()
      cb:SetPoint("TOPLEFT", RADIO_X, y)
      cb:SetChecked(c.on == current)
      cb:SetEnabled(can)
      cb.label:SetText(c.text) -- (nombres de addons: no se traducen)
      if can then cb.label:SetTextColor(1, 1, 1) else cb.label:SetTextColor(0.5, 0.5, 0.5) end
      cb.desc:SetText(L[(not can and c.offDesc) or c.desc])
      local descH = tonumber(cb.desc:GetStringHeight()) or 0
      y = y - math.max(28, 22 + descH) - 8
    end
    return -y - 8
  end
  return row
end

-- Cosas que se ocultan (o.kind == "hide"): nombre, qué hace y, debajo, una ficha por
-- cosa en dos columnas, con la paleta de las filas de la categoría Pestañas. Un clic la
-- oculta (gris, con OCULTA encima) o la vuelve a mostrar, al momento.
-- o = { items() -> { { key, label } }, isHidden(key), setHidden(key, on) }
local HIDE_ROW_H, HIDE_GAP = 28, 4
local function CreateHideList(page, o)
  local row = CreateFrame("Frame", nil, page)
  row:SetSize(CONTENT_W, 60)
  row.option, row.isRow = o, true
  row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.label:SetPoint("TOPLEFT", 32, -5)
  row.label:SetWidth(DESC_W)
  row.label:SetJustifyH("LEFT")
  row.desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -5)
  row.desc:SetWidth(DESC_W)
  row.desc:SetJustifyH("LEFT")
  row.desc:SetTextColor(0.78, 0.74, 0.66)
  row.items = {}
  local itemW = math.floor((DESC_W - HIDE_GAP) / 2)

  local function Item(i)
    local b = row.items[i]
    if b then return b end
    b = CreateFrame("Button", nil, row, "BackdropTemplate")
    b:SetSize(itemW, HIDE_ROW_H)
    ES.UI.RowStyle(b)
    b.name = ES.UI.Label(b, "", "GameFontNormal")
    b.name:SetPoint("LEFT", 10, 0)
    b.name:SetPoint("RIGHT", -10, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.shade = b:CreateTexture(nil, "ARTWORK", nil, 7)
    b.shade:SetPoint("TOPLEFT", 2, -2)
    b.shade:SetPoint("BOTTOMRIGHT", -2, 2)
    b.shade:SetColorTexture(0, 0, 0, 0.5)
    b.hiddenText = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.hiddenText:SetPoint("RIGHT", -10, 0)
    b.hiddenText:SetTextColor(1, 1, 1)
    local function Tip(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.label)
      GameTooltip:AddLine(self.hidden and L["Clic: volver a mostrarla."] or L["Clic: ocultarla."], 0.5, 0.8, 1, true)
      GameTooltip:Show()
    end
    b:SetScript("OnClick", function(self)
      o.setHidden(self.key, not o.isHidden(self.key))
      row.Refresh()
      if self:IsMouseOver() then Tip(self) end -- (el tooltip dice lo que hará el próximo clic)
    end)
    b:SetScript("OnEnter", function(self)
      self:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER_HOVER))
      Tip(self)
    end)
    b:SetScript("OnLeave", function(self)
      self:SetBackdropBorderColor(unpack(ES.UI.ROW_BORDER))
      GameTooltip:Hide()
    end)
    row.items[i] = b
    return b
  end

  function row.Refresh()
    row.label:SetText(L[o.label])
    row.desc:SetText(L[o.desc])
    local top = 5 + 14 + 5 + (tonumber(row.desc:GetStringHeight()) or 0) + 8
    local list = o.items()
    for i, it in ipairs(list) do
      local b = Item(i)
      local hidden = o.isHidden(it.key) and true or false
      b.key, b.label, b.hidden = it.key, it.label, hidden
      b.name:SetText(it.label)
      b.name:SetAlpha(hidden and 0.45 or 1)
      b.shade:SetShown(hidden)
      b.hiddenText:SetText(L["OCULTA"])
      b.hiddenText:SetShown(hidden)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 32 + ((i - 1) % 2) * (itemW + HIDE_GAP), -(top + math.floor((i - 1) / 2) * (HIDE_ROW_H + HIDE_GAP)))
      b:Show()
    end
    for i = #list + 1, #row.items do row.items[i]:Hide() end
    return top + math.ceil(#list / 2) * (HIDE_ROW_H + HIDE_GAP) + 2
  end
  return row
end

-- Textos y marcas de una categoría (el idioma o las opciones pueden haber cambiado) y
-- las filas una debajo de otra: cada una mide lo que ocupe su descripción
local function RefreshPage(page)
  local y = -6
  for _, cb in ipairs(page.checks) do
    local o = cb.option
    cb:ClearAllPoints()
    cb:SetPoint("TOPLEFT", 6, y)
    if cb.isRow then
      local h = cb.Refresh()
      cb:SetHeight(h)
      y = y - h - 14
    else
      cb.label:SetText(L[o.label])
      -- (o.descArg: lo que va en el %s de la descripción)
      cb.desc:SetText(o.descArg and string.format(L[o.desc], o.descArg()) or L[o.desc])
      if o.get then cb:SetChecked(o.get()) else cb:SetChecked(not ES.db[o.key]) end
      -- (en gris si no se puede cambiar: o.enabled)
      local can = not o.enabled or o.enabled()
      cb:SetEnabled(can)
      if can then cb.label:SetTextColor(1, 0.82, 0) else cb.label:SetTextColor(0.5, 0.5, 0.5) end
      local descH = tonumber(cb.desc:GetStringHeight()) or 0
      y = y - math.max(30, 24 + descH) - 14
    end
  end
  page:SetHeight(math.max(1, -y))
end

local function CategoryButton(f, i, cat)
  local b = CreateFrame("Button", nil, f.side)
  b:SetHeight(24)
  b:SetPoint("TOPLEFT", 8, -10 - (i - 1) * 26)
  b:SetPoint("TOPRIGHT", -8, -10 - (i - 1) * 26)
  -- La elegida: fondo dorado suave con una barra a la izquierda
  b.sel = b:CreateTexture(nil, "BACKGROUND")
  b.sel:SetAllPoints()
  b.sel:SetColorTexture(0.68, 0.52, 0.20, 0.28)
  b.bar = b:CreateTexture(nil, "ARTWORK")
  b.bar:SetPoint("TOPLEFT", 0, 0)
  b.bar:SetPoint("BOTTOMLEFT", 0, 0)
  b.bar:SetWidth(3)
  b.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
  b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.text:SetPoint("LEFT", 12, 0)
  b.text:SetPoint("RIGHT", -6, 0)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b.key = cat.key
  b:SetScript("OnClick", function() f:SelectCategory(cat.key) end)
  return b
end

local window
local function CreateWindow()
  local f = CreateFrame("Frame", "CraftersJournalOptionsFrame", UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, WIN_H)
  -- El marco de la ventana principal: roca oscura con borde de diálogo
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
  -- The main window's strata, so other windows can go in front; it opens above (ES:OpenOptions)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:Hide()
  tinsert(UISpecialFrames, "CraftersJournalOptionsFrame") -- cerrar con Escape

  -- Cabecera: banda marrón con líneas doradas, como la de la ventana principal
  local band = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  band:SetPoint("TOPLEFT", 12, -10)
  band:SetPoint("TOPRIGHT", -12, -10)
  band:SetHeight(32)
  band:SetColorTexture(0.14, 0.10, 0.055, 0.96)
  for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT", 0.65 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0.45 } }) do
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetPoint(edge[1], band, edge[1], 0, 0)
    line:SetPoint(edge[2], band, edge[2], 0, 0)
    line:SetHeight(1)
    line:SetColorTexture(0.68, 0.52, 0.20, edge[3])
  end
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.title:SetPoint("TOP", 0, -18)
  f.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  f.closeButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.closeButton:SetPoint("TOPRIGHT", -3, -3)
  -- Esquina para ampliar o reducir, como la ventana principal (escala en ES.db.optionsScale)
  ES.AddScaleGrip(f, "optionsScale", WIN_W, WIN_H)

  -- Izquierda: las categorías
  f.side = Box(f, 0.13, 0.095, 0.06, 0.95)
  f.side:SetPoint("TOPLEFT", PAD, -TOP)
  f.side:SetPoint("BOTTOMLEFT", PAD, PAD)
  f.side:SetWidth(SIDE_W)
  f.categoryButtons = {}
  for i, cat in ipairs(CATEGORIES) do f.categoryButtons[i] = CategoryButton(f, i, cat) end

  -- Abajo de las categorías: la versión del addon, pequeña y en blanco suave, y encima
  -- una invitación al Discord (abre la ventana con el enlace para copiarlo)
  f.version = f.side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.version:SetPoint("BOTTOM", 0, 10)
  f.version:SetTextColor(0.78, 0.76, 0.72)
  f.version:SetAlpha(0.75)
  local discord = CreateFrame("Button", nil, f.side, "BackdropTemplate")
  f.discordButton = discord
  discord:SetPoint("BOTTOMLEFT", 8, 28)
  discord:SetPoint("BOTTOMRIGHT", -8, 28)
  discord:SetHeight(42)
  discord:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  discord:SetBackdropColor(0.20, 0.16, 0.10, 0.95)
  discord:SetBackdropBorderColor(0.68, 0.52, 0.20, 0.9)
  discord:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  discord.icon = discord:CreateTexture(nil, "OVERLAY")
  discord.icon:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-Chat-Up")
  -- (fit-ui-texts: icono y márgenes un poco menores para que quepan los textos en 4 idiomas)
  discord.icon:SetSize(18, 18)
  discord.icon:SetPoint("LEFT", 6, 0)
  discord.title = discord:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  discord.title:SetPoint("TOPLEFT", discord.icon, "TOPRIGHT", 5, 3)
  discord.title:SetPoint("RIGHT", -4, 0)
  discord.title:SetJustifyH("LEFT")
  discord.title:SetWordWrap(false)
  discord.sub = discord:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  discord.sub:SetPoint("TOPLEFT", discord.title, "BOTTOMLEFT", 0, -3)
  discord.sub:SetPoint("RIGHT", -4, 0)
  discord.sub:SetJustifyH("LEFT")
  discord.sub:SetWordWrap(false)
  discord.sub:SetTextColor(0.78, 0.76, 0.72)
  discord:SetScript("OnClick", function() ES:ShowReportDialog("join") end)

  -- (add-coffee-link) Al lado, abajo a la derecha y discreta: una taza para invitar a un
  -- café; abre la misma ventana con el enlace para copiarlo. Nada salta solo
  local coffee = CreateFrame("Button", nil, f.side)
  f.coffeeButton = coffee
  coffee:SetSize(20, 20)
  coffee:SetPoint("BOTTOMRIGHT", -8, 5)
  coffee:SetAlpha(0.8)
  coffee.icon = coffee:CreateTexture(nil, "OVERLAY")
  coffee.icon:SetTexture(ES.COFFEE_ICON)
  coffee.icon:SetAllPoints()
  coffee:SetScript("OnClick", function() GameTooltip:Hide() ES:ShowReportDialog("coffee") end)
  coffee:SetScript("OnEnter", function(self)
    self:SetAlpha(1)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Invítame a un café"])
    GameTooltip:AddLine(L["Clic: el enlace para copiarlo."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  coffee:SetScript("OnLeave", function(self)
    self:SetAlpha(0.8)
    GameTooltip:Hide()
  end)

  -- Derecha: nombre de la categoría, línea dorada y sus casillas
  f.body = Box(f, 0.18, 0.14, 0.10, 0.95)
  f.body:SetPoint("TOPLEFT", f.side, "TOPRIGHT", 8, 0)
  f.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)
  f.heading = f.body:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.heading:SetPoint("TOPLEFT", 18, -14)
  f.heading:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  local rule = f.body:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", 14, -40)
  rule:SetPoint("TOPRIGHT", -14, -40)
  rule:SetHeight(1)
  rule:SetColorTexture(0.68, 0.52, 0.20, 0.55)
  f.scroll = ES.UI.WheelScroll(f.body, 40)
  f.scroll:SetPoint("TOPLEFT", 10, -48)
  f.scroll:SetPoint("BOTTOMRIGHT", -14, 10)
  -- (la guía mide la página que se ve ahora)
  local shown = { GetHeight = function()
    local page = f.pages[f.selected or ""]
    return page and page:GetHeight() or 0
  end }
  f.indicator = ES.UI.ScrollIndicator(f.scroll, shown, 5)

  -- Una página por categoría, con sus casillas. f.checks: todas, en el orden de OPTIONS
  f.pages, f.checks = {}, {}
  for _, cat in ipairs(CATEGORIES) do
    local page
    if cat.build then
      page = cat.build(f, f.scroll, CONTENT_W)
    else
      page = CreateFrame("Frame", nil, f.scroll)
      page:SetSize(CONTENT_W, 1)
      page.Refresh = RefreshPage
    end
    page:Hide()
    page.key, page.label, page.checks = cat.key, cat.label, {}
    f.pages[cat.key] = page
  end
  for _, o in ipairs(OPTIONS) do
    -- (las de algo apagado, con `available`, no salen: las de Farmeo, ES.FarmEnabled)
    if not o.available or o.available() then
      local page = f.pages[o.cat] or f.pages.general
      local cb = o.kind == "segmented" and CreateSegmented(page, o)
        or o.kind == "radio" and CreateRadio(page, o)
        or o.kind == "button" and CreateButtonRow(page, o)
        or o.kind == "hide" and CreateHideList(page, o) or CreateCheck(page, o)
      page.checks[#page.checks + 1] = cb
      f.checks[#f.checks + 1] = cb
    end
  end

  -- Enseña una categoría (la de antes si no existe la pedida)
  function f:SelectCategory(key)
    local page = self.pages[key] or self.pages[self.selected or ""] or self.pages.general
    self.selected = page.key
    for _, b in ipairs(self.categoryButtons) do
      local on = b.key == page.key
      b.sel:SetShown(on)
      b.bar:SetShown(on)
      if on then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
    end
    for _, p in pairs(self.pages) do
      p:SetShown(p == page)
      if p.header then p.header:SetShown(p == page) end
    end
    self.heading:SetText(L[page.label])
    page:Refresh()
    self.scroll:SetScrollChild(page)
    if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
    self.scroll:SetVerticalScroll(0)
    self.indicator:Update()
  end

  -- Textos al mostrarse: el idioma o las opciones pueden haber cambiado
  function f:Refresh()
    self.title:SetText("Crafter's Journal" .. ES.SEP .. L["Opciones"])
    for i, b in ipairs(self.categoryButtons) do b.text:SetText(L[CATEGORIES[i].label]) end
    self.discordButton.title:SetText(L["Únete a nuestro Discord"])
    self.discordButton.sub:SetText(L["Ideas, fallos, novedades"])
    local version = ES.AddonVersion and ES.AddonVersion()
    self.version:SetText(version and string.format(L["Versión %s"], version) or "")
    self:SelectCategory(self.selected or "general")
  end
  f:SetScript("OnShow", function(self) self:Refresh() end)
  return f
end

-- La ventana de opciones (se crea la primera vez)
function ES:OptionsWindow()
  window = window or CreateWindow()
  return window
end

-- Abre las opciones; `category` (opcional): la que se enseña, si no la última vista
function ES:OpenOptions(category)
  local w = self:OptionsWindow()
  if category then w.selected = category end
  if w:IsShown() then w:Refresh() else w:Show() end
  ES.RaiseWindow(w)
end

-- Are the options open but behind `frame`?
function ES:OptionsCovered(frame)
  return window ~= nil and window:IsShown() and ES.StackLevel(window) < ES.StackLevel(frame)
end

-- Engranaje de la cabecera: abre o cierra la ventana
-- `covered`: open but behind the main window, so bring them to the front instead of closing
function ES:ToggleOptions(covered)
  if window and window:IsShown() and not covered then window:Hide() return end
  self:OpenOptions()
end
