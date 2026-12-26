local _, ES = ...
local L = ES.L

-- Comprar en la Casa de Subastas: buscar un objeto, o abrir la compra de un material
-- con la cantidad puesta (solo las unidades baratas). Lo usan la pestaña Lista de
-- compra (ShoppingUI.lua) y la vista Materiales de cada ruta.
-- No compra ni vende nada solo: el clic de Comprar ahora de Blizzard es tuyo.
-- Y el botón "Lista de compra" sobre la AH, que enseña u oculta el panel pequeño.

local SEARCH_RETRY = 0.3

local state = {} -- searching (último objeto buscado), buying, applyBuy

local function ItemName(itemID)
  local name = ES:GetItemData(itemID)
  return name
end

---------------------------------------------------------------------------
-- Búsqueda en la ventana de la AH
---------------------------------------------------------------------------
local function CanQuery()
  if not CanSendAuctionQuery then return true end
  return (CanSendAuctionQuery())
end

-- «Modo seguro para mando» (ES.db.gamepadSafe, /cj opciones, Casa de Subastas). Por
-- defecto apagado: el addon abre la compra del material con la cantidad puesta, como
-- siempre. Abrir la compra, volver a la lista o lanzar la búsqueda enseñan y esconden
-- paneles de la AH de Blizzard desde el código del addon, y la interfaz de mando, que
-- lleva la cuenta de los paneles a la vista, puede quedar contaminada (taint) a nombre
-- de Crafter's Journal hasta el /reload (Discord: le prohibía
-- SetPreferredGamepadInteractTarget y no se podía interactuar con nada). Encendido,
-- solo se escribe el nombre en la búsqueda. No se mira si hay mando: el juego lo da por
-- activado sin tener uno (Razer Tartarus, o nada) y en 0.74.0 eso dejó a todos sin
-- comprar con la cantidad (Discord, CurseForge). Si el juego bloquea algo del mando a
-- este addon, Core.lua lo dice en el chat y apunta a esta opción
function ES:GamepadSafe()
  return self.db and self.db.gamepadSafe == true or false
end

-- Modo seguro: el nombre en la caja de búsqueda de la AH y nada más (ver ES:GamepadSafe).
-- Buscar lo pulsas tú. Lo dice en el chat una vez por sesión
local function FillSearchBox(name)
  local box = AuctionHouseFrame and AuctionHouseFrame.SearchBar and AuctionHouseFrame.SearchBar.SearchBox
  if not box and AuctionFrame then box = BrowseName end
  if not (box and box.SetText) then return false end
  box:SetText(name)
  if not state.gamepadWarned then
    state.gamepadWarned = true
    ES:Print(L["Modo seguro para mando: el addon solo escribe el nombre en la búsqueda de la Casa de Subastas. Pulsa Buscar y elige el objeto tú. Se quita en /cj opciones."])
  end
  return true
end

-- Rellena la búsqueda de la AH con el nombre del objeto y la lanza
function ES:SearchAuction(itemID, tries)
  local name = ItemName(itemID)
  if not name then
    -- El juego aún no tiene el nombre: lo pide y reintenta
    if (tries or 0) < 10 then C_Timer.After(SEARCH_RETRY, function() ES:SearchAuction(itemID, (tries or 0) + 1) end) end
    return
  end
  state.searching = itemID
  if ES:GamepadSafe() and FillSearchBox(name) then return end
  -- Clásica: pestaña Explorar, caja de nombre y botón Buscar de Blizzard
  if AuctionFrame and BrowseName then
    if AuctionFrameTab1 and AuctionFrameTab_OnClick and AuctionFrame.selectedTab ~= 1 then
      AuctionFrameTab_OnClick(AuctionFrameTab1)
    end
    if not CanQuery() then
      if (tries or 0) < 20 then C_Timer.After(SEARCH_RETRY, function() ES:SearchAuction(itemID, (tries or 0) + 1) end) end
      return
    end
    BrowseName:SetText(name)
    if BrowseMinLevel then BrowseMinLevel:SetText("") end
    if BrowseMaxLevel then BrowseMaxLevel:SetText("") end
    if AuctionFrameBrowse_Search then
      AuctionFrameBrowse_Search()
    elseif QueryAuctionItems then
      QueryAuctionItems(name, nil, nil, 0, nil, nil, false, true, nil)
    end
  -- Moderna: barra de búsqueda de AuctionHouseFrame
  elseif AuctionHouseFrame and AuctionHouseFrame.SearchBar then
    local bar = AuctionHouseFrame.SearchBar
    if bar.SetSearchText then bar:SetSearchText(name) end
    if bar.StartSearch then bar:StartSearch() end
  end
end

-- Mayús+clic en un objeto del addon, como en las bolsas: con la AH abierta, lo busca
-- en ella (su nombre en la caja de búsqueda); si no, su enlace en el chat (si estás
-- escribiendo). Devuelve true si hizo algo (si no, el clic sigue su curso)
function ES:ItemShiftClick(itemID)
  if not itemID then return false end
  if self:IsAuctionHouseOpen() then
    self:SearchAuction(itemID)
    return true
  end
  local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local link = GetInfo and select(2, GetInfo(itemID))
  if link and ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return true end
  return false
end

-- Franja barata: lo que cuesta como mucho esto más que el más barato. Si pides más
-- de lo que hay ahí, otro jugador se lleva los baratos antes que tú y el resto
-- sale mucho más caro (la AH no guarda el precio entre buscar y confirmar).
local CHEAP_BAND = 1.2

-- Lo que hay ahora a la venta de un material en la AH moderna, según los resultados
-- que ya ha recibido la ventana de Blizzard (ordenados del más barato al más caro):
-- { min, units, cheap (unidades en la franja barata), cap (precio límite de la franja),
--   next (precio de la primera fuera de ella) }, o nil si aún no hay resultados.
-- `okUnit`: precio por unidad que sigue siendo aceptable (el del plan); ensancha la franja.
function ES:CommodityTiers(itemID, okUnit)
  local A = C_AuctionHouse
  if not (A and A.GetNumCommoditySearchResults and A.GetCommoditySearchResultInfo) then return nil end
  local okN, n = pcall(A.GetNumCommoditySearchResults, itemID)
  if not okN or not n or n == 0 then return nil end
  local t = { units = 0, cheap = 0 }
  for i = 1, n do
    local ok, r = pcall(A.GetCommoditySearchResultInfo, itemID, i)
    local price = ok and r and r.unitPrice
    -- Las tuyas no se pueden comprar: no cuentan
    local q = ok and r and (r.quantity or 0) - (r.numOwnerItems or 0) or 0
    if price and q > 0 then
      if not t.min then
        t.min = price
        t.cap = math.max(math.floor(price * CHEAP_BAND), okUnit or 0)
      end
      t.units = t.units + q
      if price <= t.cap then t.cheap = t.cheap + q
      elseif not t.next then t.next = price end
    end
  end
  return t.min and t or nil
end

-- Unidades a la venta (de otros) a `maxUnit` por unidad o menos, según los resultados que
-- ya tiene la ventana de compra; nil sin resultados
function ES:CommodityUnitsUpTo(itemID, maxUnit)
  local A = C_AuctionHouse
  if not (A and A.GetNumCommoditySearchResults and A.GetCommoditySearchResultInfo) then return nil end
  local okN, n = pcall(A.GetNumCommoditySearchResults, itemID)
  if not okN or not n or n == 0 then return nil end
  local units = 0
  for i = 1, n do
    local ok, r = pcall(A.GetCommoditySearchResultInfo, itemID, i)
    local price = ok and r and r.unitPrice
    local q = ok and r and (r.quantity or 0) - (r.numOwnerItems or 0) or 0
    if price and q > 0 and price <= maxUnit then units = units + q end
  end
  return units
end

-- Cantidad a poner en la compra: lo que falta, pero como mucho lo de la franja barata
local function CheapQuantity(itemID, qty, okUnit)
  local t = ES:CommodityTiers(itemID, okUnit)
  if t and t.next and t.cheap > 0 and t.cheap < qty then return t.cheap, t end
  return qty, t
end

-- Cantidad en la página de compra de materiales de la AH moderna (la de Blizzard).
-- Si ya está puesta, no se toca (volver a ponerla la hacía parpadear)
local function SetBuyQuantity(qty)
  local buy = AuctionHouseFrame and AuctionHouseFrame.CommoditiesBuyFrame
  local display = buy and (buy.BuyDisplay or (buy.GetBuyDisplay and buy:GetBuyDisplay()))
  if not (display and buy:IsShown()) then return false end
  if display.GetQuantitySelected then
    local ok, cur = pcall(display.GetQuantitySelected, display)
    if ok and cur == qty then return true end
  end
  if display.SetQuantitySelected then
    return pcall(display.SetQuantitySelected, display, qty)
  end
  local input = display.QuantityInput
  if input and input.SetQuantity then return pcall(input.SetQuantity, input, qty) end
  return false
end

-- Abre la compra de un material en la AH con la cantidad ya puesta (solo falta
-- pulsar "Comprar ahora" de Blizzard). Si no es un material de la AH moderna, o el
-- juego no deja, se busca como siempre (ES:SearchAuction).
-- Si solo una parte está barata, pone solo esa parte (ver CHEAP_BAND) y lo dice en
-- el chat: compras por tandas y nadie te deja pagando el precio caro.
-- `okUnit` (opcional): precio por unidad que sigue siendo aceptable.
-- `maxUnit` (opcional, el lote de Ganar dinero: Earn.PayUpTo): no se pone ninguna por
-- encima; si no hay bastantes a ese precio, el lote baja las fabricaciones que no se
-- pueden comprar (Earn.CapBatchBuy) y se dice en el chat.
local RESULTS_WAIT, RESULTS_RETRIES = 2, 4 -- s esperando resultados antes de volver a pedirlos
local REPEAT_GAP = 1 -- s: un segundo clic en el mismo material no vuelve a buscar
local BACK_GAP = 0.2 -- s entre volver a la lista y abrir otra vez el material
local HOLD_GAP, HOLD_TICKS = 0.1, 20 -- la cantidad se vigila 2 s tras ponerla (ver Hold)

local function Select(f, A, itemID)
  return pcall(function()
    f:SelectBrowseResult({ itemKey = A.MakeItemKey(itemID), minPrice = 0, totalQuantity = 0, containsOwnerItem = false })
  end)
end

-- Como el botón Atrás de Blizzard: vuelve a la lista de resultados. Abrir otra vez el
-- mismo material sin salir de su página no vuelve a pedirlo al servidor (Blizzard ve
-- que ya está puesto), así que una búsqueda perdida se quedaba en "Buscando..." para
-- siempre: lo que lo arreglaba era Atrás y volver a pulsar
local function Back(f)
  if f.SetDisplayMode and AuctionHouseFrameDisplayMode and AuctionHouseFrameDisplayMode.Buy then
    return pcall(f.SetDisplayMode, f, AuctionHouseFrameDisplayMode.Buy)
  end
  local back = f.CommoditiesBuyFrame and f.CommoditiesBuyFrame.BackButton
  if back and back.Click then return pcall(back.Click, back) end
  return false
end

function ES:OpenAuctionBuy(itemID, qty, okUnit, maxUnit)
  -- (intentaste comprarlo en esta visita: si no había bastante, la ruta lo dirá al
  -- cerrar la AH; ver ES.buyTried en ProfessionUI.lua)
  ES.buyTried = ES.buyTried or { ah = {}, sells = {} }
  if itemID then ES.buyTried.ah[itemID] = true end
  local A, f = C_AuctionHouse, AuctionHouseFrame
  -- Modo seguro para mando: nada de abrir la compra ni poner la cantidad, solo el
  -- nombre en la búsqueda (ver ES:GamepadSafe)
  if ES:GamepadSafe() then
    state.buying = nil
    return self:SearchAuction(itemID)
  end
  if not (A and A.MakeItemKey and f and f.SelectBrowseResult and f.CommoditiesBuyFrame) then
    return self:SearchAuction(itemID)
  end
  -- Doble clic (o "Comprar siguiente" otra vez) con la búsqueda aún en marcha: cada
  -- búsqueda nueva pisaba la anterior y el servidor dejaba la AH en "Buscando..."
  local now = GetTime and GetTime() or 0
  local b0 = state.buying
  if b0 and b0.i == itemID and b0.q == qty and now - (b0.at or -99) < REPEAT_GAP then return end
  -- Ya en la página de este material sin resultados (una búsqueda que se perdió): primero
  -- Atrás, si no Blizzard no la vuelve a pedir
  if f.CommoditiesBuyFrame:IsShown() and not ES:CommodityTiers(itemID, okUnit) then Back(f) end
  local ok = Select(f, A, itemID)
  if not ok or not f.CommoditiesBuyFrame:IsShown() then return self:SearchAuction(itemID) end
  state.searching = itemID
  local buying = { i = itemID, q = qty, ok = okUnit, at = now }
  state.buying = buying
  -- La cantidad se pone cuando llegan los resultados (COMMODITY_SEARCH_RESULTS_UPDATED,
  -- después del manejador de Blizzard, que la reinicia). Antes se ponía también al
  -- momento y a los 0,4 y 1,2 s: sin resultados ponía todo, Blizzard la devolvía a 1
  -- y la cantidad parpadeaba
  local warned
  -- Blizzard puede volver a poner 1 al refrescar la ventana de compra justo después
  -- (Discord: "se queda en 1"): durante HOLD_TICKS × HOLD_GAP s se comprueba y se
  -- vuelve a poner. Pasado ese rato no se toca (si la cambias tú, se queda la tuya)
  local function Hold(n, ticks)
    if ticks <= 0 or state.buying ~= buying or not f.CommoditiesBuyFrame:IsShown() then return end
    SetBuyQuantity(n) -- (no hace nada si ya está puesta)
    C_Timer.After(HOLD_GAP, function() Hold(n, ticks - 1) end)
  end
  local function Apply()
    if state.buying ~= buying then return end
    if not ES:CommodityTiers(itemID, okUnit) then return end -- aún sin resultados
    buying.got = true
    local n, t = CheapQuantity(itemID, qty, okUnit)
    -- Paga hasta: lo de más no se pone; lo que no se puede comprar a ese precio, fuera del
    -- lote (una vez por clic: los resultados se refrescan al comprar)
    local upTo = maxUnit and ES:CommodityUnitsUpTo(itemID, maxUnit)
    if upTo and upTo < n then
      n = upTo
      if not buying.capped then
        buying.capped = true
        local cut = ES.Earn and ES.Earn.CapBatchBuy and ES.Earn.CapBatchBuy(itemID, qty - upTo) or 0
        if cut > 0 then
          ES:Print(string.format(L["%s: solo %d a %s o menos; el lote baja %d fabricaciones."],
            ItemName(itemID) or itemID, upTo, ES.Money(maxUnit), cut))
        end
        warned = true -- (el aviso de la franja barata sobra)
      end
      if n <= 0 then return end
    end
    SetBuyQuantity(n)
    if not buying.holding then
      buying.holding = true
      C_Timer.After(HOLD_GAP, function() Hold(n, HOLD_TICKS) end)
    end
    if n < qty and not warned then
      warned = true
      ES:Print(string.format(L["%s: solo %d a %s o menos; puesto %d de %d (el resto, desde %s). Compra y vuelve a pulsar."],
        ItemName(itemID) or itemID, n, ES.Money(t.cap), n, qty, ES.Money(t.next)))
    end
  end
  state.applyBuy = Apply
  Apply() -- (si ya estaban, de una búsqueda anterior del mismo material)
  -- Sin resultados al rato (el servidor descartó la búsqueda): se vuelve a pedir como a
  -- mano, Atrás y abrir otra vez el material (ver Back)
  local function Watch(tries)
    C_Timer.After(RESULTS_WAIT, function()
      if state.buying ~= buying or buying.got or not f.CommoditiesBuyFrame:IsShown() then return end
      Apply()
      if buying.got or tries >= RESULTS_RETRIES then return end
      Back(f)
      C_Timer.After(BACK_GAP, function()
        if state.buying == buying and not buying.got then Select(f, A, itemID) end
      end)
      Watch(tries + 1)
    end)
  end
  Watch(0)
end

-- Al llegar los resultados del material abierto: recortar la cantidad (después del
-- manejador de Blizzard, que la reinicia)
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "COMMODITY_SEARCH_RESULTS_UPDATED")
  f:SetScript("OnEvent", function(_, _, itemID)
    local b = state.buying
    if b and b.i == itemID and state.applyBuy then C_Timer.After(0, state.applyBuy) end
  end)
end

---------------------------------------------------------------------------
-- Botón "Lista de compra" sobre la AH: enseña u oculta el panel pequeño
---------------------------------------------------------------------------
local listButton

local function ButtonText()
  local n = ES.Shopping and ES.Shopping.PendingAH() or 0
  return n > 0 and string.format(L["Lista de compra (%d)"], n) or L["Lista de compra"]
end

-- Abre Crafter's Journal en la Lista de compra, a la derecha de la AH
function ES:OpenShoppingAtAuction(ahFrame)
  if self.ShowFullShopping then self:ShowFullShopping() end -- (en lugar del panel pequeño)
  self:ShowMainFrame("shopping")
  local main = self:GetMainFrame()
  ahFrame = ahFrame or AuctionHouseFrame or AuctionFrame
  if ahFrame and main then
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", ahFrame, "TOPRIGHT", 4, 0) -- (se queda dentro de la pantalla: SetClampedToScreen)
  end
end

function ES:SetupAuctionPanel(ahFrame)
  if not listButton then
    listButton = CreateFrame("Button", nil, ahFrame, "UIPanelButtonTemplate")
    ES.ahListButton = listButton -- (se esconde en la AH neutral: UI.lua, HideAuctionHouseUI)
    listButton:SetSize(176, 24)
    ES:PlaceScanButtons() -- (a la izquierda del de Crafter's Journal, si se activó: UI.lua)
    listButton:SetScript("OnClick", function() ES:ToggleShoppingMini(ahFrame) end)
    listButton:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Lista de compra"])
      GameTooltip:AddLine(L["Enseña u oculta tu lista de compra al lado de la AH, para comprar sus materiales."], 1, 1, 1, true)
      GameTooltip:Show()
    end)
    listButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  state.searching, state.buying = nil, nil
  listButton:SetText(ButtonText())
  -- La ventana grande se esconde y sale el panel pequeño con la misma lista (ShoppingUI.lua)
  self:SetupShoppingMini(ahFrame)
end

ES.AuctionState = state -- para pruebas

---------------------------------------------------------------------------
-- Precio en vivo de un objeto que vas a anunciar (openspec realistic-earn-sale-price,
-- D4): una búsqueda de solo ese objeto en la AH abierta, para anunciar con el precio de
-- ahora y no con el del último escaneo (Discord: «a los 40 min de escanear, al anunciar
-- el lote, los precios ya no son los del escaneo»). Lo tuyo no cuenta (no compites
-- contigo). `cb(min)`: min = la más barata de los demás por unidad, false si no hay
-- ninguna de otros, nil si no se pudo saber (sin AH, sin respuesta en LIVE_WAIT s).
-- Anunciar pide un clic tuyo (el juego): por eso la búsqueda va en un clic y el anuncio,
-- con el precio ya sabido, en el siguiente (Earn.PostBatchLine)
---------------------------------------------------------------------------
local LIVE_WAIT = 3
local live = {} -- itemID -> { cb = { ... } } mientras se espera

function ES:CanLiveSearch()
  local A = C_AuctionHouse
  return self:IsAuctionHouseOpen() and A ~= nil and A.SendSearchQuery ~= nil and A.MakeItemKey ~= nil
end

-- Nivel de objeto del que llevas en las bolsas (el primero que se encuentre), o nil
local function BagItemLevel(itemID)
  local C = C_Container
  local info = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
  if not (C and C.GetContainerNumSlots and C.GetContainerItemID and C.GetContainerItemLink and info) then return nil end
  for bag = 0, 5 do
    local okN, n = pcall(C.GetContainerNumSlots, bag)
    for slot = 1, (okN and tonumber(n) or 0) do
      if C.GetContainerItemID(bag, slot) == itemID then
        local ok, lvl = pcall(info, C.GetContainerItemLink(bag, slot))
        return ok and type(lvl) == "number" and lvl > 0 and lvl or nil
      end
    end
  end
  return nil
end

-- En la AH, solo de otro nivel de objeto que el tuyo (mismo nombre, otro objeto: Shadowcraft
-- Bracers de nivel 50 hechos por ti frente a los de mazmorra de nivel 57, Bruno 14-12):
-- ese nivel, de la última búsqueda en vivo; nil si no
local otherLevel = {}
function ES:LiveOtherLevel(itemID) return otherLevel[itemID] end

-- La más barata de los demás en los resultados que ya hay: commodity o, si no, objetos
-- (los de otro nivel de objeto que el tuyo no cuentan: son otro objeto)
-- `key`: la del evento de resultados (con su nivel de objeto); sin ella, la del objeto
local function LiveMin(itemID, key)
  local A = C_AuctionHouse
  local t = ES:CommodityTiers(itemID)
  if t then return t.min end
  if not (A.GetNumItemSearchResults and A.GetItemSearchResultInfo) then return nil end
  if type(key) ~= "table" then
    local okKey
    okKey, key = pcall(A.MakeItemKey, itemID)
    if not okKey or not key then return nil end
  end
  local okN, n = pcall(A.GetNumItemSearchResults, key)
  if not okN or not n or n == 0 then return nil end
  local min, other
  local mine = BagItemLevel(itemID)
  for i = 1, n do
    local ok, r = pcall(A.GetItemSearchResultInfo, key, i)
    local price = ok and r and r.buyoutAmount
    local lvl = ok and r and type(r.itemKey) == "table" and tonumber(r.itemKey.itemLevel)
    if mine and lvl and lvl > 0 and lvl ~= mine then
      if price and price > 0 and not r.containsOwnerItem then other = other and math.min(other, lvl) or lvl end
    elseif price and price > 0 and not r.containsOwnerItem then
      -- (r.quantity son las subastas iguales agrupadas en esa línea; buyoutAmount ya es el precio
      -- de cada una, como lo leen Auctionator y TSM. GitHub #27: dividirlo daba 1g 63s por 13g 11s)
      if not min or price < min then min = price end
    end
  end
  otherLevel[itemID] = other
  return min and math.floor(min) or nil
end
ES.LiveMinFromResults = LiveMin -- (para las pruebas)

local function LiveDone(itemID, value)
  local w = live[itemID]
  if not w then return end
  live[itemID] = nil
  for _, cb in ipairs(w.cb) do pcall(cb, value) end
end

-- ¿Hay una búsqueda en vivo de este objeto esperando respuesta? (la ventana de vender lo
-- dice en la fila: «comprobando…», y el clic espera)
function ES:LiveSearching(itemID) return live[itemID] ~= nil end

function ES:LiveMinPrice(itemID, cb)
  if not self:CanLiveSearch() then cb(nil) return end
  local w = live[itemID]
  if w then w.cb[#w.cb + 1] = cb return end
  w = { cb = { cb }, sent = GetTime and GetTime() or 0 }
  live[itemID] = w
  local A = C_AuctionHouse
  local ok = pcall(function()
    local sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
    A.SendSearchQuery(A.MakeItemKey(itemID), sorts, true)
  end)
  if not ok then LiveDone(itemID, nil) return end
  C_Timer.After(LIVE_WAIT, function()
    if live[itemID] ~= w then return end
    -- (sin evento: lo que haya; nada si nunca llegó)
    local min = LiveMin(itemID)
    LiveDone(itemID, min)
  end)
end

do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "COMMODITY_SEARCH_RESULTS_UPDATED")
  ES.SafeRegister(f, "ITEM_SEARCH_RESULTS_UPDATED")
  f:SetScript("OnEvent", function(_, event, arg)
    local itemID = event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg or (type(arg) == "table" and arg.itemID)
    if not (itemID and live[itemID]) then return end
    -- (llegan los resultados: sin ninguno de otros, false; nadie más lo vende)
    LiveDone(itemID, LiveMin(itemID, event == "ITEM_SEARCH_RESULTS_UPDATED" and arg or nil) or false)
  end)
end
