local _, ES = ...
local L = ES.L

-- Se quita con la opción "Vender en la AH desde tus bolsas" (ES.db.noAuctionSellWindow,
-- Options.lua). Al abrir la Casa de Subastas sale al lado una ventana (como la del vendedor,
-- VendorUI.lua) con lo que la pestaña Inventario dice que vendas en la AH: cuántos,
-- a cuánto y lo que te queda tras la comisión. Clic en una fila: anuncia todas las
-- de la fila; Mayús+clic, solo una (un anuncio por clic: la AH pide un clic del
-- jugador para cada uno). Ctrl+clic, si las alertas del mercado dejaron solo unas pocas
-- (Inventory: AH_FEW), todas las que podrías vender, avisando del riesgo (Discord:
-- "¿por qué me ofrece 5 Turtle Meat si tengo muchas?"). Clic derecho: no venderlo nunca. Va pegada a la AH, y la
-- lista de compra pequeña, si sale, a su derecha. Con la ventana grande al lado de la AH no sale (ya tienes el
-- Inventario ahí).

local Sell = {}
ES.AuctionSell = Sell

-- MAX_ROWS: las que se ven a la vez; con más, la lista se desplaza (rueda o tirador).
-- Antes el resto no se veía ("N más en la pestaña Inventario") y lo que volvías a
-- proponer desde "No se venden" podía caer ahí y parecía que no volvía
local ROW_H, MAX_ROWS = 34, 12
local SCROLL_W = 6 -- (la guía del desplazamiento, a la derecha de las filas)
local WIDTH = 300
local COST_W = 74 -- columna del valor a la derecha (como mínimo: con uno más ancho, el nombre acaba antes)
local GREEN = "|cff40ff40"
local ORANGE = "|cffff9933"
local GREY = "|cff9d9d9d"

local panel

-- EXACTAMENTE las secciones de AH de la pestaña Inventario ("Ha subido" y "Vender en
-- la Casa de Subastas", Inventory:Sections), lo que más deja arriba: { e de Inventory:List }
function Sell:List()
  local list = {}
  if not ES.Inventory then return list end
  local ok, sec = pcall(ES.Inventory.Sections, ES.Inventory)
  if not ok then return list end
  for _, e in ipairs(sec.rising) do list[#list + 1] = e end
  for _, e in ipairs(sec.ah) do list[#list + 1] = e end
  table.sort(list, function(a, b)
    local va, vb = a.ahN * (a.ahUnit or 0), b.ahN * (b.ahUnit or 0)
    return va > vb or (va == vb and a.itemID < b.itemID)
  end)
  return list
end

local function AHFrame()
  return AuctionHouseFrame or AuctionFrame
end

---------------------------------------------------------------------------
-- Anunciar (todos los sitios que anuncian: esta ventana, el Inventario, la ruta y el
-- lote de Ganar dinero). El primer clic comprueba en la AH la más barata de ahora y el
-- segundo anuncia con ella: ese doble clic ya hace de confirmación. (simplify-addon-options,
-- Bruno 18-12: fuera el diálogo «¿Anunciar N × X?» y el aviso de precios viejos, con sus
-- opciones noPostConfirm y noOldPricesConfirm: con el precio comprobado ya no salían)
---------------------------------------------------------------------------
-- Anuncia `n` de `itemID` a `unit` cada uno (`hours` h). `done`: lo que se hace después
-- (repintar). `warn`: aviso que se dice en el chat (anunciar todas pese a las alertas).
-- `fresh`: el precio se acaba de comprobar en la AH (Earn.PostBatchLine)
-- Precio con la más barata de ahora (`live`, de ES:LiveMinPrice; false: ninguna de
-- otros): igualarla, nunca 1 cobre por debajo; si es un poco más barata, igualarla; nunca por encima si hay hueco
-- de más (Earn.LiveDecision, sin la pregunta del lote: lo de tus bolsas se iguala)
function Sell.LivePrice(unit, live)
  local p, dip, alt = ES.Earn.LiveDecision(unit, live)
  return dip and alt or p
end

function Sell.Post(itemID, n, unit, hours, done, warn, fresh)
  if not n or n <= 0 then return end
  -- Precio comprobado en la AH al anunciar (Discord 13-12: Elixir of Holy Power a 5g 79s
  -- con la más barata a 1g 69s: era el precio del escaneo, de horas antes). Como el lote de
  -- Ganar dinero (Earn.PostBatchLine): el primer clic busca la más barata de ahora y el
  -- segundo anuncia con ella (el juego pide un clic tuyo para anunciar). `fresh`: ya está
  -- comprobado. Devuelve "search" si este clic solo ha buscado
  local Earn = ES.Earn
  local failedCheck = false
  if not fresh and Earn and Earn.LiveFresh then
    local live = Earn.LiveFresh(itemID)
    failedCheck = live == nil and Sell.CheckFailed(itemID)
    -- (si la AH no contestó hace poco, no se vuelve a buscar: se anuncia al de la fila.
    -- Antes cada clic volvía a buscar y no anunciaba nunca: Bruno 14-12, «N clics»)
    if live == nil and not failedCheck and ES.CanLiveSearch and ES:CanLiveSearch() and not (ES.Scanner and ES.Scanner:IsBusy()) then
      -- (con la AH ocupada la búsqueda se tiraba en silencio: a los 3 s contaba como «la AH
      -- no contestó» y el clic siguiente anunciaba al precio del escaneo, Bruno 18-12)
      if not Sell.AHReady() then
        ES:Print(L["La Casa de Subastas está ocupada: vuelve a pulsar en un momento."])
        return "busy"
      end
      ES:LiveMinPrice(itemID, function(min)
        Earn.SetLive(itemID, min)
        if min == nil then Sell.MarkFailed(itemID) end
        if min ~= nil then
          ES:Print(string.format(L["%s: la más barata ahora, %s. Pulsa otra vez para anunciar a %s."],
            ES:DataItemName(itemID) or ("#" .. itemID), min and ES.MoneyExact(min) or L["ninguna de otros"],
            ES.MoneyExact(ES.Ledger.PostPrice(Sell.LivePrice(unit, min)))))
        end
        if done then done() end
      end)
      return "search"
    end
    if live ~= nil then unit = Sell.LivePrice(unit, live) end
  end
  -- (sin duración, la ruta: la elegida en la ventana de vender o 24 h)
  hours = hours or ES:AuctionHours() or 24
  -- (escaneando no se anuncia: PostOnAH ya lo dice, y el aviso sobra)
  if warn and not (ES.Scanner and ES.Scanner:IsBusy()) then ES:Print(warn) end
  ES.Ledger:PostOnAH(itemID, n, unit, hours)
  if done then done() end
end

-- Al abrir la ventana con la AH, todas las filas que van a la AH comprueban solas su
-- precio en la AH, de una en una (Bruno, 14-12: un clic, un anuncio). Cada búsqueda repinta
-- la fila con el precio de ahora y «comprobado» en verde. Cada fila, UNA vez por visita a la
-- AH: después, solo al pasar el ratón por ella (Sell.CheckNow, si su precio caducó) o al
-- hacer clic (Sell.Post). Antes se volvían a comprobar todas cada LIVE_REFRESH s mientras la
-- AH siguiera abierta: una búsqueda cada 2 s sin fin, y cada una ocupa la AH (el botón de
-- anunciar del juego y de Auctionator se apaga y se enciende) y refresca los precios de la
-- vista de vender (un jugador, 19-12: «está todo el rato actualizando precios»). Nada
-- escaneando, con un anuncio en marcha ni justo después de un clic (la AH atiende una cosa cada vez)
Sell.CLICK_PAUSE = 2 -- s sin comprobar tras un clic en una fila
local autoBusy, autoTried, autoTimer, failed, pauseUntil = false, {}, false, {}, 0
local priority -- { itemID, refresh }: la fila bajo el ratón, la siguiente en comprobarse
local lastAuto = 0 -- GetTime() de la última búsqueda que lanzamos solos
Sell.AUTO_GAP = 2 -- s como mínimo entre dos búsquedas nuestras (que la AH quede libre para tu clic)

-- ¿Mejor no buscar ahora por nuestra cuenta? (Bruno 16-12: «La Casa de Subastas está
-- ocupada: vuelve a pulsar» al vender, sobre todo fuera de la vista de comprar). La AH
-- atiende un mensaje cada vez: si está ocupada, o estás en vender, en el detalle de un
-- objeto o en tus subastas (esas vistas buscan por su cuenta), nuestras búsquedas se
-- cruzan con las suyas y con tu clic de anunciar
-- Bruno 18-12 (más clics y «ocupada» todavía): también en las vistas de vender de la AH, que
-- es donde se está al vender (antes solo en comprar, y las filas caducaban). No en el
-- detalle de un objeto ni en tus subastas: enseñan resultados de búsqueda
-- Otro escaneando la AH (CurseForge 19-12: «broke the scan with Auctionator, it takes a very
-- long time»): su escaneo completo («en curso» en su marco) o uno por páginas (su modo
-- resumen, o el de otro addon), que pide una página tras otra esperando a que la AH quede
-- libre: cada búsqueda nuestra lo retrasaba. Mientras lleguen páginas (y OTHERS_QUIET s
-- después), nada de búsquedas por nuestra cuenta
Sell.OTHERS_QUIET = 5
local othersAt -- GetTime() de la última página de la AH que pidió otro
function Sell.MarkOthersScanning() othersAt = GetTime and GetTime() or 0 end
function Sell.OthersScanning()
  if ES.Scanner and ES.Scanner.AuctionatorScanning and ES.Scanner.AuctionatorScanning() then return true end
  return othersAt ~= nil and (GetTime and GetTime() or 0) - othersAt < Sell.OTHERS_QUIET
end

function Sell.AHQuiet()
  if not Sell.AHReady() or Sell.OthersScanning() then return false end
  local f, modes = AuctionHouseFrame, AuctionHouseFrameDisplayMode
  if f and f.GetDisplayMode and modes and modes.Buy then
    local ok, m = pcall(f.GetDisplayMode, f)
    -- (Discord 20-12: las pestañas de Auctionator, LibAHTab, dejan la vista a nil. Antes nil
    -- contaba como libre y se buscaba de fondo en su pestaña de vender: su botón de publicar
    -- se apagaba y encendía. Una vista nil o de otro addon no es del juego: no se busca)
    if ok and m ~= modes.Buy and m ~= modes.ItemSell and m ~= modes.CommoditiesSell then return false end
  end
  return (GetTime and GetTime() or 0) - lastAuto >= Sell.AUTO_GAP
end

-- ¿Acepta la AH un mensaje ahora? (libre y sin un anuncio nuestro por confirmar)
function Sell.AHReady()
  local A = C_AuctionHouse
  if A and A.IsThrottledMessageSystemReady and not A.IsThrottledMessageSystemReady() then return false end
  return not (ES.Ledger and ES.Ledger.pendingPost)
end

-- El ratón sobre una fila que anuncia (esta ventana o el paso «Anunciar» del lote): ahí va
-- a llegar un clic, así que no se lanza ninguna búsqueda de fondo que ocupe la AH (Bruno
-- 18-12: la búsqueda al pasar el ratón era la que hacía salir «ocupada»). Se suelta al
-- irse el ratón (o al ocultarse el tooltip); por si acaso, como mucho HOVER_HOLD s
Sell.HOVER_HOLD = 10
local hover -- { itemID, at }
function Sell.HoverStart(itemID) hover = { itemID = itemID, at = GetTime and GetTime() or 0 } end
function Sell.HoverEnd() hover = nil end
-- itemID de la fila bajo el ratón, o nil
function Sell.Hovering()
  if hover and (GetTime and GetTime() or 0) - hover.at <= Sell.HOVER_HOLD then return hover.itemID end
  hover = nil
  return nil
end
-- ¿El ratón está sobre la ventana (entre filas, en los selectores...)?
local function MouseOnPanel()
  return panel and panel:IsShown() and panel.IsMouseOver and panel:IsMouseOver() or false
end
-- La AH no contestó a la búsqueda de este objeto hace menos de FAILED_KEEP s
Sell.FAILED_KEEP = 90
function Sell.MarkFailed(itemID) failed[itemID] = time() end
function Sell.CheckFailed(itemID)
  local t = failed[itemID]
  return t ~= nil and time() - t <= Sell.FAILED_KEEP
end
function Sell.PauseAutoCheck() pauseUntil = (GetTime and GetTime() or 0) + Sell.CLICK_PAUSE end
-- `refresh`: qué repintar tras cada búsqueda (por defecto, esta ventana; el asistente del
-- lote pasa el suyo)
function Sell:AutoCheck(list, refresh)
  local function Repaint()
    if refresh then refresh()
    elseif panel and panel:IsShown() and ES:IsAuctionHouseOpen() then Sell:Refresh() end
  end
  local Earn = ES.Earn
  if autoBusy or not (Earn and Earn.LiveFresh) or not (ES.CanLiveSearch and ES:CanLiveSearch())
    or (ES.Scanner and ES.Scanner:IsBusy()) or (ES.Ledger and ES.Ledger.pendingPost) then return end
  if (GetTime and GetTime() or 0) < pauseUntil then
    if not autoTimer then
      autoTimer = true
      C_Timer.After(Sell.CLICK_PAUSE, function()
        autoTimer = false
        Repaint()
      end)
    end
    return
  end
  local now = time()
  -- Con el ratón encima (va a llegar un clic): solo la fila bajo el ratón, y solo si su
  -- precio ya no vale (el clic tendría que buscar igual); el resto espera a que se vaya
  local held = Sell.Hovering()
  local onPanel = held ~= nil or MouseOnPanel()
  for i = 1, #list do
    local id = list[i].itemID
    local tried = autoTried[id]
    local age = Earn.LiveAge and Earn.LiveAge(id)
    -- (una vez por visita a la AH: lo ya comprobado no se repasa solo)
    local due = age == nil and tried == nil
    if onPanel then due = id == held and age == nil and not (tried and now - tried < Sell.AUTO_GAP) end
    if (list[i].ahN or 0) > 0 and due then
      -- (la AH ocupada o en otra vista: se vuelve a mirar al rato, sin buscar)
      if not Sell.AHQuiet() then
        if not autoTimer and C_Timer and C_Timer.After then
          autoTimer = true
          C_Timer.After(Sell.AUTO_GAP, function()
            autoTimer = false
            Repaint()
          end)
        end
        return
      end
      autoBusy, autoTried[id], lastAuto = true, now, GetTime and GetTime() or 0
      ES:LiveMinPrice(id, function(min)
        Earn.SetLive(id, min)
        if min == nil then Sell.MarkFailed(id) end
        autoBusy = false
        local p = priority
        priority = nil
        if p then Sell.CheckNow(p.itemID, p.refresh) end
        Repaint()
      end)
      return
    end
  end
  -- Todas comprobadas: no se programa nada más (ni repaso ni repintado). Antes, otro repaso
  -- cada RECHECK s que repintaba la ventana y volvía a buscar las que caducaban
end
function Sell.ResetAutoCheck()
  autoBusy, autoTried, failed, pauseUntil, priority, lastAuto, hover, othersAt = false, {}, {}, 0, nil, 0, nil, nil
end

-- Al pasar el ratón por una fila: el ratón queda «encima» (Sell.HoverStart: sin búsquedas
-- de fondo) y, solo si su precio ya no vale (más de LIVE_FRESH s), se mira la más barata
-- ya: el clic tendría que buscar igual (Bruno 16-12: «tiene que detectar igualmente si hay
-- un undercut»). Con el precio aún bueno no se busca: esa búsqueda ocupaba la AH justo
-- cuando llegaba el clic y salía «ocupada» (Bruno 18-12)
function Sell.CheckNow(itemID, refresh)
  local Earn = ES.Earn
  if not (Earn and Earn.LiveAge) or not itemID then return end
  Sell.HoverStart(itemID)
  if Earn.LiveAge(itemID) ~= nil then return end
  if not (ES.CanLiveSearch and ES:CanLiveSearch()) or (ES.Scanner and ES.Scanner:IsBusy())
    or (ES.Ledger and ES.Ledger.pendingPost) then return end
  if autoBusy then priority = { itemID = itemID, refresh = refresh } return end
  if not Sell.AHQuiet() then return end
  autoBusy, autoTried[itemID], lastAuto = true, time(), GetTime and GetTime() or 0
  ES:LiveMinPrice(itemID, function(min)
    Earn.SetLive(itemID, min)
    if min == nil then Sell.MarkFailed(itemID) end
    autoBusy = false
    local p = priority
    priority = nil
    if p and p.itemID ~= itemID then Sell.CheckNow(p.itemID, p.refresh) end
    if refresh then refresh()
    elseif panel and panel:IsShown() and ES:IsAuctionHouseOpen() then Sell:Refresh() end
  end)
end

-- A cuánto anunciar frente a la más barata de ahora: igualarla (por defecto) o 1 cobre
-- menos (ES.db.postPrice, el selector de arriba de esta ventana; Bruno 16-12)
Sell.PRICE_MODES = { { value = "match", text = "Igualar" }, { value = "undercut", text = "1 cobre menos" } }
function Sell.PriceMode() return ES.db and ES.db.postPrice == "undercut" and "undercut" or "match" end
function Sell.SetPriceMode(v) ES.db.postPrice = v == "undercut" and "undercut" or nil end

-- Duración de todas las subastas de la ventana (Bruno 18-12: la fila entera anuncia, así
-- que la duración no se podía tocar desde aquí). Solo aquí (simplify-addon-options: su copia
-- en /cj opciones se quitó). ES.db.auctionHours, ES:AuctionHours: se guarda entre sesiones
-- y vale también para el Inventario y la ruta. Automática (por defecto): 24 h lo que se
-- vende bien y 8 h lo dudoso. Las de la AH de Forever: 2, 8 y 24 h
Sell.HOUR_MODES = { { value = "auto", text = "Auto" }, { value = 2, text = "2 h" }, { value = 8, text = "8 h" }, { value = 24, text = "24 h" } }
function Sell.HoursMode() return ES:AuctionHours() or "auto" end
function Sell.SetHoursMode(v)
  ES.db.auctionHours = (v == 2 or v == 8 or v == 24) and v or nil
end

-- Lo que hará un clic en la fila de `itemID`, para decirlo en ella (Bruno 18-12: varios
-- clics y «ocupada» sin saber por qué): "ready" (precio de hace segundos y la AH libre: el
-- clic anuncia), "checking" (buscando su precio), "busy" (precio bueno, pero la AH ocupada o
-- el anuncio anterior sin confirmar: espera) o nil (sin precio de ahora: el clic lo busca)
function Sell.RowState(itemID)
  if not (ES.CanLiveSearch and ES:CanLiveSearch()) then return nil end
  if ES.LiveSearching and ES:LiveSearching(itemID) then return "checking" end
  if not (ES.Earn and ES.Earn.LiveFresh and ES.Earn.LiveFresh(itemID) ~= nil) then return nil end
  return Sell.AHReady() and "ready" or "busy"
end

-- ¿Las alertas dejaron en la AH solo una parte de lo que podrías vender?
local function Capped(e)
  return (e.sellN or 0) > (e.ahN or 0) and e.verdict ~= "good"
end
Sell.Capped = Capped

-- Aviso de anunciar todas pese a las alertas: qué dicen y cuánto depósito se arriesga
local function AllWarning(e)
  local deposit = e.depositUnit and ES.Calc.Deposit(e.depositUnit, e.sellN, ES.Calc.StackSize(e.itemID))
  local label = ES.Market.LABELS and ES.Market.LABELS[e.verdict] or ""
  if deposit and deposit > 0 then
    return string.format(L["Las alertas del mercado dicen %s: puede que no se vendan todas. Si caducan, pierdes hasta %s de depósito."],
      label, ES.Money(deposit))
  end
  return string.format(L["Las alertas del mercado dicen %s: puede que no se vendan todas."], label)
end
Sell.AllWarning = AllWarning

local function RowClick(self, button)
  local e = self.entry
  if not e then return end
  if button == "RightButton" then
    if ES.Inventory then ES.Inventory.SetNeverSell(e.itemID, true) end
    return
  end
  -- La AH ocupada o buscando el precio de esta fila: el clic no haría nada bueno (el
  -- anuncio no llega, la búsqueda se tira) y antes solo llenaba el chat de «ocupada». La
  -- fila ya lo dice («espera a la AH», «comprobando…») y se enciende al quedar libre
  if (ES.CanLiveSearch and ES:CanLiveSearch()) and (not Sell.AHReady() or (ES.LiveSearching and ES:LiveSearching(e.itemID))) then
    Sell:Refresh()
    return
  end
  Sell.PauseAutoCheck()
  local refresh = function() C_Timer.After(0.6, function() Sell:Refresh() end) end
  -- Ctrl+clic: todas las que podrías vender, sin el tope de las alertas (avisando)
  if IsControlKeyDown and IsControlKeyDown() and Capped(e) then
    Sell.Post(e.itemID, e.sellN, e.listPrice, e.hours, refresh, AllWarning(e))
    return
  end
  -- Clic: todas las que la fila dice que vendas en la AH (lo normal; esa cantidad ya
  -- es prudente: lo dudoso, pocas y a 8 h), como en la pestaña Inventario.
  -- Mayús+clic: una sola, para probar el precio (como Mayús en las bolsas: una parte)
  local n = (IsShiftKeyDown and IsShiftKeyDown()) and 1 or e.ahN
  Sell.Post(e.itemID, n, e.listPrice, e.hours, refresh)
end

local function RowEnter(self)
  if not self.entry then return end
  Sell.CheckNow(self.entry.itemID)
  if ES.Inventory and ES.Inventory.Tooltip then
    ES.Inventory.Tooltip(self.entry, true)(self) -- (sin sus líneas de clic: aquí van las de esta ventana)
  end
  GameTooltip:AddLine(" ")
  if ES.Ledger:PostPriceState() == "scanning" then
    GameTooltip:AddLine(L["Escaneando la AH: espera a que acabe para anunciarlo."], 1, 0.6, 0.2, true)
    GameTooltip:Show()
    return
  end
  local e = self.entry
  -- Por qué solo unas pocas: el consejo de probar (como en la vista Ruta)
  if Capped(e) then
    GameTooltip:AddLine(string.format(L["Consejo: pon solo %d en la AH a %s para probar y vende el resto al vendedor; si se venden, anuncia más."],
      e.ahN, ES.Money(e.listPrice)), 1, 0.82, 0, true)
    GameTooltip:AddLine(" ")
  end
  GameTooltip:AddLine(string.format(L["Clic: anunciar %d."], e.ahN), 0.5, 0.8, 1)
  if e.ahN > 1 then
    GameTooltip:AddLine(L["Mayús+clic: anunciar solo 1."], 0.5, 0.8, 1)
  end
  if Capped(e) then
    GameTooltip:AddLine(string.format(L["Ctrl+clic: anunciar las %d, sin hacer caso a las alertas."], e.sellN), 0.5, 0.8, 1)
  end
  GameTooltip:AddLine(L["Clic derecho: no venderlo nunca."], 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

-- Escaneando: una capa oscura sobre las filas con un reloj de arena que se da la
-- vuelta y el %, que se ve de un vistazo que hay que esperar (el subtítulo en naranja
-- pasaba desapercibido). Tapa las filas: ni clic ni tooltip hasta que acabe
-- El reloj, quieto y redondo (máscara circular: sin el borde cuadrado del icono, que
-- girando quedaba mal); alrededor, el anillo de carga del juego dando vueltas
local HOURGLASS = "Interface\\Icons\\Spell_Holy_BorrowedTime"
local RING = "Interface\\COMMON\\StreamCircle"
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local RING_SPEED = 2 * math.pi / 1.4 -- una vuelta cada 1,4 s
local function CreateWait(f)
  local w = CreateFrame("Frame", nil, f)
  w:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", -8, -4)
  w:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
  if w.SetFrameLevel and f.GetFrameLevel then w:SetFrameLevel((f:GetFrameLevel() or 1) + 20) end
  w:EnableMouse(true) -- (se traga los clics y el ratón sobre las filas)
  local bg = w:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.8)
  w.icon = w:CreateTexture(nil, "ARTWORK")
  w.icon:SetSize(34, 34)
  w.icon:SetPoint("CENTER", 0, 24)
  w.icon:SetTexture(HOURGLASS)
  w.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if w.CreateMaskTexture and w.icon.AddMaskTexture then
    local mask = w:CreateMaskTexture()
    mask:SetAllPoints(w.icon)
    mask:SetTexture(ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    w.icon:AddMaskTexture(mask)
  end
  w.ring = w:CreateTexture(nil, "OVERLAY")
  w.ring:SetSize(62, 62)
  w.ring:SetPoint("CENTER", w.icon, "CENTER")
  w.ring:SetTexture(RING)
  w.ring:SetVertexColor(1, 0.82, 0.25) -- (dorado, como los textos del addon)
  w.text = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  w.text:SetPoint("TOP", w.icon, "BOTTOM", 0, -18) -- (debajo del anillo)
  w.text:SetWidth(WIDTH - 40)
  w.text:SetJustifyH("CENTER")
  w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  w.note:SetPoint("TOP", w.text, "BOTTOM", 0, -6)
  w.note:SetWidth(WIDTH - 40)
  w.note:SetJustifyH("CENTER")
  w.note:SetText(L["Espera para anunciar: al acabar, los precios se actualizan solos."])
  -- El anillo da vueltas (solo mientras se ve: OnUpdate no corre con la capa oculta)
  local angle = 0
  w:SetScript("OnUpdate", function(_, elapsed)
    angle = (angle - (elapsed or 0) * RING_SPEED) % (2 * math.pi)
    if w.ring.SetRotation then w.ring:SetRotation(angle) end
  end)
  w:Hide()
  return w
end

-- La capa de espera según el escaneo (también al avanzar el %: ES:UpdatePostStatus)
-- Acabado el escaneo, las alertas del mercado (Market:Index) se recalculan en segundo
-- plano unos instantes: con las filas pintadas entre medias (índice viejo o vacío) los
-- veredictos cambiaban y los objetos bailaban, salían y entraban. Hasta tenerlo, la
-- capa de espera; al acabar, ES:OnScanComplete repinta (RefreshAllViews)
local function IndexBuilding()
  return ES.Market and ES.Market.Building and ES.Market.Building() or false
end

function Sell:UpdateWait()
  if not (panel and panel.wait) then return end
  local state, pct = ES.Ledger:PostPriceState()
  if state == "scanning" then
    panel.wait.text:SetText(string.format(L["Escaneando la AH... %d%%"], pct))
    panel.wait:Show()
  elseif IndexBuilding() then
    panel.wait.text:SetText(L["Actualizando los precios..."])
    panel.wait:Show()
  else
    panel.wait:Hide()
  end
end

-- Debajo de la ventana, un aviso pequeño: lo que quitas con clic derecho («no venderlo
-- nunca») se recupera en la pestaña Inventario, sección «No se venden» (Bruno 18-12). Con
-- su cruz se cierra para siempre (ES.db.noNeverSellTip)
function Sell.NeverTipOn() return not (ES.db and ES.db.noNeverSellTip) end
function Sell.CloseNeverTip()
  ES.db.noNeverSellTip = true
  if panel and panel.neverTip then panel.neverTip:Hide() end
end

local function CreateNeverTip(f)
  local t = CreateFrame("Frame", nil, f, "BackdropTemplate")
  t:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, 2)
  t:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", 0, 2)
  t:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  local G = ES.UI.BROWN.group
  t:SetBackdropColor(G[1], G[2], G[3], 0.99)
  t:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  t:EnableMouse(true)
  t.icon = t:CreateTexture(nil, "ARTWORK")
  t.icon:SetSize(16, 16)
  t.icon:SetPoint("TOPLEFT", 10, -8)
  t.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08") -- (el de la pestaña Inventario)
  t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  t.close = CreateFrame("Button", nil, t, "UIPanelCloseButton")
  t.close:SetSize(22, 22)
  t.close:SetPoint("TOPRIGHT", 0, 0)
  t.close:SetScript("OnClick", function() Sell.CloseNeverTip() end)
  t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  t.text:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 6, 0)
  t.text:SetWidth(WIDTH - 10 - 16 - 6 - 24)
  t.text:SetJustifyH("LEFT")
  if t.text.SetSpacing then t.text:SetSpacing(2) end
  t:Hide()
  return t
end

function Sell:UpdateNeverTip()
  local t = panel and panel.neverTip
  if not t then return end
  if not Sell.NeverTipOn() then t:Hide() return end
  t.text:SetText(string.format(L["Lo que quitas con clic derecho vuelve desde la pestaña %s del addon, en «%s»."],
    L["Inventario"], L["No se venden"]))
  t:SetHeight(math.max(32, math.min(tonumber(t.text:GetStringHeight()) or 12, 60) + 18))
  t:Show()
end

local function CreatePanel(parent)
  local f = CreateFrame("Frame", "CraftersJournalAuctionSellPanel", parent or UIParent, "BackdropTemplate")
  f:SetWidth(WIDTH)
  -- (el mismo aspecto que la ventana del vendedor)
  f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  local G = ES.UI.BROWN.group
  f:SetBackdropColor(G[1], G[2], G[3], 0.99)
  f:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:EnableMouse(true)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.title:SetText("Crafter's Journal")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function()
    -- (cerrada, no vuelve a salir hasta /reload o hasta abrir otra vez la AH)
    Sell.closed = true
    f:Hide()
    -- La lista de compra pasa a pegarse a la AH (sin hueco). Era PlaceShopping(), una
    -- local declarada más abajo: aquí era un global nil, daba error y no se movía
    if ES.PlaceShoppingMini then ES:PlaceShoppingMini() end
  end)
  f.closeButton = close
  ES:OptionsGear(f, close, "noAuctionSellWindow") -- (menú para quitar esta ventana)
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.sub:SetWidth(WIDTH - 24)
  f.sub:SetJustifyH("LEFT")
  -- Igualar / 1 cobre menos: a cuánto se anuncia frente a la más barata de ahora
  f.priceMode = ES.UI.Segmented(f, Sell.PRICE_MODES, function(v)
    Sell.SetPriceMode(v)
    Sell:Refresh()
  end, 110, 20)
  for _, b in ipairs(f.priceMode.buttons) do
    b:SetScript("OnEnter", function(btn)
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Al anunciar, frente a la más barata de ahora (se comprueba sola antes de tu clic)."], 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- Auto / 2 h / 8 h / 24 h: la duración de todas (las filas, el depósito y lo que se
  -- arriesga se recalculan con ella; también el Inventario: ES:ApplyOptions)
  f.hoursMode = ES.UI.Segmented(f, Sell.HOUR_MODES, function(v)
    Sell.SetHoursMode(v)
    ES:ApplyOptions("auctionHours")
  end, 70, 20)
  for _, b in ipairs(f.hoursMode.buttons) do
    b:SetScript("OnEnter", function(btn)
      GameTooltip:SetOwner(btn, "ANCHOR_TOP")
      GameTooltip:AddLine(L["Duración de todas estas subastas. Auto: 24 h lo que se vende bien y 8 h lo dudoso (si caduca, pierdes menos depósito)."], 1, 1, 1, true)
      GameTooltip:AddLine(L["Es la misma que en /cj opciones."], 0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- Las filas, en una lista que se desplaza (ES.UI.WheelScroll, con su guía a la derecha)
  f.scroll = ES.UI.WheelScroll(f, ROW_H)
  f.content = CreateFrame("Frame", nil, f.scroll)
  f.content:SetSize(WIDTH - 16, 1)
  f.scroll:SetScrollChild(f.content)
  f.scrollBar = ES.UI.ScrollIndicator(f.scroll, f.content, SCROLL_W - 2)
  f.rows = {}
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.hint:SetJustifyH("LEFT")
  if f.hint.SetSpacing then f.hint:SetSpacing(2) end
  f.wait = CreateWait(f)
  f.neverTip = CreateNeverTip(f)
  f:Hide()
  return f
end

-- Fila `i` de la lista (se crean al hacer falta: puede haber más de las que se ven)
local function GetRow(f, i)
  if f.rows[i] then return f.rows[i] end
  do
    local row = CreateFrame("Button", nil, f.content)
    row:SetSize(WIDTH - 16 - SCROLL_W, ROW_H)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.25, 0.1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -COST_W, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.cost:SetPoint("TOP", row.name, "TOP", 0, 0)
    row.cost:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.cost:SetJustifyH("RIGHT")
    row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.qty:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -2)
    row.qty:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.qty:SetJustifyH("LEFT")
    row.qty:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", function()
      Sell.HoverEnd() -- (el repaso de fondo vuelve a buscar)
      GameTooltip:Hide()
    end)
    f.rows[i] = row
  end
  return f.rows[i]
end

-- Nombre de la fila: el del juego; si aún no lo tiene en caché, el del enlace de tus
-- bolsas (ya trae el nombre y el color), y si no, el de los datos o "#id"
local function RowName(e)
  local name, _, pending = ES.UI.ItemLabel(e.itemID, "#" .. e.itemID)
  if pending and e.link then
    local text = e.link:match("%[(.-)%]")
    if text and text ~= "" then
      local color = e.link:match("^(|c%x%x%x%x%x%x%x%x)")
      return color and (color .. text .. "|r") or text
    end
  end
  return name
end

-- Dónde va: pegada a la AH; la lista de compra pequeña, si sale, a su derecha
-- (ES:PlaceShoppingMini, ShoppingUI.lua)
local function Place(ah)
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, -12)
end

-- La lista de compra se coloca según si esta ventana se ve
local function PlaceShopping()
  if ES.PlaceShoppingMini then ES:PlaceShoppingMini() end
end

function Sell:Refresh()
  self:HookPanels()
  local ah = AHFrame()
  local main = CraftersJournalMainFrame
  if not (ah and ES:IsAuctionHouseOpen()) or self.closed or (main and main:IsShown()) or not ES:AuctionSellWindowOn() then
    if panel then panel:Hide() end
    PlaceShopping()
    return
  end
  -- Recalculándose las alertas del mercado (tras un escaneo): las filas se quedan como
  -- estaban bajo la capa de espera hasta que esté (Index() lo pone en marcha si el
  -- escaneo es nuevo, y al acabar se repinta: ES:OnScanComplete o Market Ready)
  if ES.Market and ES.Market.Index then ES.Market:Index() end
  if IndexBuilding() and panel and panel:IsShown() then
    self:UpdateWait()
    return
  end
  local list = self:List()
  if #list == 0 then
    if panel then panel:Hide() end
    PlaceShopping()
    return
  end
  panel = panel or CreatePanel(ah)
  Place(ah)
  if panel.SetFrameStrata and ah.GetFrameStrata then panel:SetFrameStrata(ah:GetFrameStrata()) end
  -- Precios viejos: en naranja en lugar del subtítulo. Escaneando lo dice la capa de
  -- espera sobre las filas (Sell:UpdateWait; el clic no anuncia, Ledger:PostOnAH)
  local scanning = ES.Ledger:PostPriceState() == "scanning"
  panel.sub:SetText(not scanning and ES.Ledger:PostPriceWarning() or L["Para vender en la AH, de tus bolsas:"])
  local function H(fs) return math.min(tonumber(fs:GetStringHeight()) or 12, 40) end
  local y = -(10 + H(panel.title) + 3 + H(panel.sub) + 8)
  panel.priceMode:ClearAllPoints()
  panel.priceMode:SetPoint("TOPLEFT", 10, y)
  panel.priceMode:SetValue(Sell.PriceMode())
  y = y - 26
  panel.hoursMode:ClearAllPoints()
  panel.hoursMode:SetPoint("TOPLEFT", 10, y)
  panel.hoursMode:SetValue(Sell.HoursMode())
  y = y - 28
  local visible = math.min(#list, MAX_ROWS)
  -- La lista: se ven MAX_ROWS y el resto se desplaza (sin perder dónde estabas al repintar)
  panel.scroll:ClearAllPoints()
  panel.scroll:SetPoint("TOPLEFT", 8, y)
  panel.scroll:SetSize(WIDTH - 16, visible * ROW_H)
  panel.content:SetSize(WIDTH - 16, #list * ROW_H)
  if panel.scroll.UpdateScrollChildRect then panel.scroll:UpdateScrollChildRect() end
  local range = math.max(0, (#list - visible) * ROW_H)
  panel.scroll:SetVerticalScroll(math.min(range, tonumber(panel.scroll:GetVerticalScroll()) or 0))
  y = y - visible * ROW_H
  local anyCapped = false
  for i = 1, #list do
    local row, e = GetRow(panel, i), list[i]
    row.entry = e
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    local _, _, texture = ES:GetItemData(e.itemID)
    row.icon:SetTexture(texture or (GetItemIcon and GetItemIcon(e.itemID)) or 134400)
    row.name:SetText(RowName(e))
    -- Cuántos y a cuánto se anuncian, la duración y lo que dicen las alertas
    -- (si las alertas dejan solo unas pocas, de cuántas: "5 de 77")
    local verdict = ES.Market.LABELS and ES.Market.LABELS[e.verdict]
    local capped = Capped(e)
    anyCapped = anyCapped or capped
    local qty = capped and string.format(L["Anuncias %d de %d × %s · %d h"], e.ahN, e.sellN, ES.MoneyExact(e.listPrice), e.hours or 24)
      or string.format(L["Anuncias %d × %s · %d h"], e.ahN, ES.MoneyExact(e.listPrice), e.hours or 24)
    -- Comprobado en la AH (Sell:AutoCheck o el primer clic): en verde. En la AH, solo de
    -- otro nivel de objeto (mismo nombre, otro objeto): se dice
    -- Lo que hará el clic: verde, anuncia ya; gris, espera (Sell.RowState)
    local state = Sell.RowState(e.itemID)
    local stateText = state == "ready" and (GREEN .. L[" · comprobado"] .. "|r")
      or state == "checking" and (GREY .. L[" · comprobando…"] .. "|r")
      or state == "busy" and (GREY .. L[" · espera a la AH"] .. "|r") or ""
    local other = ES.LiveOtherLevel and ES:LiveOtherLevel(e.itemID)
    row.qty:SetText(qty .. (verdict and (ES.SEP .. verdict) or "")
      .. stateText
      .. (other and (ORANGE .. string.format(L[" · en la AH, de nivel %d"], other) .. "|r") or ""))
    row.cost:SetText(GREEN .. "+" .. ES.Money(e.ahN * (e.ahUnit or 0)) .. "|r")
    ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
    row:Show()
  end
  for k = #list + 1, #panel.rows do
    panel.rows[k].entry = nil
    panel.rows[k]:Hide()
  end
  panel.scrollBar:Update()
  -- A la vista: qué hace el clic y el clic derecho (y cuántas no caben)
  panel.hint:ClearAllPoints()
  panel.hint:SetPoint("TOPLEFT", 12, y - 4)
  panel.hint:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
  -- Una línea por acción, la tecla en el azul de las acciones del addon (antes era una
  -- sola línea gris que se partía y no se leía)
  local KEY = "|cff80ccff"
  local hint = KEY .. L["Clic"] .. "|r  " .. L["anunciar todas"] .. "\n"
    .. KEY .. L["Mayús+clic"] .. "|r  " .. L["anunciar solo 1"] .. "\n"
    .. (anyCapped and (KEY .. L["Ctrl+clic"] .. "|r  " .. L["todas, sin las alertas"] .. "\n") or "")
    .. KEY .. L["Clic derecho"] .. "|r  " .. L["no venderlo nunca"]
  panel.hint:SetText(hint)
  -- (hasta 4 líneas: con Ctrl+clic)
  y = y - 4 - math.max(14, math.min(tonumber(panel.hint:GetStringHeight()) or 0, 90))
  panel:SetHeight(-y + 10)
  self:UpdateNeverTip()
  self:UpdateWait()
  panel:Show()
  self:AutoCheck(list)
  ES:WindowTip("sell") -- (la primera vez: se puede quitar en /cj opciones)
  PlaceShopping() -- (la lista de compra, a la derecha de esta)
end

do
  local f = CreateFrame("Frame")
  -- (la AH ocupada o libre otra vez: la fila dice si el clic anuncia ya, Sell.RowState)
  for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT",
    -- (páginas de la AH: alguien escanea o mira la lista, Sell.OthersScanning)
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "REPLICATE_ITEM_LIST_UPDATE" }) do
    ES.SafeRegister(f, e)
  end
  -- Agrupado: se repinta una vez cuando dejan de llegar eventos (cada uno aplaza el
  -- repintado). Al acabar un escaneo llegan ráfagas de GET_ITEM_INFO_RECEIVED y cada
  -- una repintaba la lista a medias (nombres "#id" que iban y venían). Al abrir la AH,
  -- además, la lista de compra pequeña se coloca primero
  -- (como mucho ~2 s de espera: si los eventos no paran, se repinta igual)
  local gen, since = 0, nil
  local function Queue(delay)
    gen = gen + 1
    local mine, now = gen, GetTime and GetTime() or 0
    since = since or now
    if now - since > 2 then delay = 0 end
    C_Timer.After(delay, function()
      if mine == gen then
        since = nil
        Sell:Refresh()
      end
    end)
  end
  f:SetScript("OnEvent", function(_, event)
    if not ES.db then return end
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED"
      or event == "REPLICATE_ITEM_LIST_UPDATE" then
      Sell.MarkOthersScanning() -- (sin repintar: llegan muchas)
      return
    end
    if event == "AUCTION_HOUSE_CLOSED" then
      Sell.closed = nil
      Sell.ResetAutoCheck()
      gen = gen + 1 -- (lo pendiente ya no hace falta)
      if panel then panel:Hide() end
      return
    end
    if event == "AUCTION_HOUSE_SHOW" then
      Sell.closed = nil
      Sell:HookPanels() -- (la ventana grande, al abrirse o cerrarse, la quita o la vuelve a poner)
    end
    -- Con la AH cerrada no hay nada que hacer: GET_ITEM_INFO_RECEIVED y los cambios de
    -- bolsas llegan sin parar yendo por el mundo (otros addons piden objetos) y cada uno
    -- programaba un repintado
    if event ~= "AUCTION_HOUSE_SHOW" and not ES:IsAuctionHouseOpen() then return end
    if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT" then
      if panel and panel:IsShown() then Queue(0.05) end
      return
    end
    Queue(event == "GET_ITEM_INFO_RECEIVED" and 0.6 or 0.3)
  end)
end

-- La ventana grande aparece o se va (con ella al lado de la AH, esta no sale)
function Sell:HookPanels()
  local main = CraftersJournalMainFrame
  if main and not main.cjSellHook then
    main.cjSellHook = true
    main:HookScript("OnShow", function() Sell:Refresh() end)
    main:HookScript("OnHide", function() Sell:Refresh() end)
  end
end
