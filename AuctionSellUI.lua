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
local ROW_H, MAX_ROWS, MIN_ROWS = 34, 12, 3
local SCROLL_W = 6 -- (la guía del desplazamiento, a la derecha de las filas)
local WIDTH = 330
local COST_W = 74 -- columna del valor a la derecha (como mínimo: con uno más ancho, el nombre acaba antes)
local GREEN = "|cff40ff40"
local ORANGE = "|cffff9933"
local GOLD = "|cffffd100"

local panel
local hoverRow -- la fila bajo el ratón (nil: ninguna)
local current = {} -- la lista que enseñan las filas (Sell:Refresh)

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
-- Publicar (openspec one-post-flow): UN solo camino para los cuatro sitios que publican (esta
-- ventana, el Inventario, las ventas de la ruta y el lote de Ganar dinero). Bruno 26-12: «si ya es
-- el más barato, que se venda con un clic; en todos los otros casos, este mensaje superpuesto».
--   · Un clic publica si el precio está comprobado hace segundos, es el que enseña la fila y es
--     normal (Sell.Why). Se manda ese precio, ni un cobre más ni menos.
--   · Si no, el aviso ocupa la fila: «comprobando…» y «Ahora está a X · pulsa para vender», con el
--     motivo. El clic siguiente publica a X. Sin él, el aviso se va solo y no se publica nada.
-- El juego exige un clic de verdad para publicar (GitHub #6): no se puede al acabar la búsqueda.
---------------------------------------------------------------------------
local function Now() return GetTime and GetTime() or 0 end

-- Precio con la más barata de ahora (`live`, de ES:LiveMinPrice; false: ninguna de otros):
-- igualarla, o 1 cobre menos si lo pide el selector (Earn.LiveDecision)
function Sell.LivePrice(unit, live)
  local p, dip, alt = ES.Earn.LiveDecision(unit, live)
  return dip and alt or p
end

-- Límites. Por abajo (confirm-cheap-post; Discord 25-12: un Elementals Deck a ~70g valiendo 360g):
-- menos de CHEAP veces lo que vale. Por arriba: más de HIGH veces lo habitual. Los dos, solo si la
-- diferencia en total llega a LOSS (sin ese mínimo saltaban por unos cobres de cualquier material).
-- DIP_LOSS: ha bajado más de un 5 % (Earn.LIVE_DIP) desde el escaneo y son más de esto.
-- UNCHECKED: sin nadie con quien comparar, solo si se anuncia por más de esto
Sell.CHEAP, Sell.HIGH, Sell.LOSS, Sell.DIP_LOSS, Sell.UNCHECKED = 2 / 3, 1.5, 10000, 1000, 100000

-- Lo que se sabe que vale, para mirar si es barato y si es caro. Barato: lo habitual o lo de
-- Auctionator, lo que sea más. Caro: lo habitual (el de tus días de escaneo o el de TSM, lo que sea
-- más); Auctionator no, que puede ser de hace un momento y traer la misma subida. Sin nada de eso, el
-- último escaneo (no se mezcla con lo habitual: podría ser un pico)
function Sell.KnownPrice(itemID)
  local M = ES.Market
  local ref, usual = M:ReferencePrice(itemID), (M:UsualPrice(itemID))
  local atr = M:AuctionatorPrice(itemID)
  local low = ref or usual
  if atr and (not low or atr > low) then low = atr end
  local high = ref and usual and math.max(ref, usual) or ref or usual or atr
  if not low then
    local scan = ES:CurrentScan()
    local entry = scan and type(scan.items) == "table" and scan.items[itemID]
    low = entry and entry.minUnit or nil
    high = low
  end
  return low, high
end

-- Por qué no basta un clic para anunciar `n` a `price` con la más barata a `live` (false: nadie más;
-- nil: no se sabe): "cheap", "high", "unchecked", "dropped" (ha bajado desde el escaneo) o nil
function Sell.Why(itemID, n, price, live)
  local low, high = Sell.KnownPrice(itemID)
  if low and price < low * Sell.CHEAP and (low - price) * n >= Sell.LOSS then return "cheap" end
  if high and price > high * Sell.HIGH and (price - high) * n >= Sell.LOSS then return "high" end
  if (not live or not low) and price * n > Sell.UNCHECKED then return "unchecked" end
  if live then
    local scan = ES:CurrentScan()
    local entry = scan and type(scan.items) == "table" and scan.items[itemID]
    local planned = entry and entry.minUnit and ES.Earn.ListPriceFor(itemID, entry.minUnit)
    if planned and live < planned * ES.Earn.LIVE_DIP and (planned - price) * n > Sell.DIP_LOSS then return "dropped" end
  end
  return nil
end

-- El aviso en marcha: uno solo en todo el addon. { place, itemID, n, unit, hours, done, warn,
-- shown (lo que enseñaba la fila), phase = "checking" | "offer", offer (precio), why, at, ready }
local flow
local sent -- { place, itemID } de lo último publicado, para decir «anunciando…» en su fila
local accepted = {} -- itemID -> precio rebajado que ya aceptaste en esta visita
local shown = {} -- "sitio:objeto" -> { price, prev, at }: lo que enseñan las filas y desde cuándo
Sell.OFFER_KEEP = 10 -- s que se queda el aviso sin pulsarlo
Sell.CLICK_GUARD, Sell.WARN_GUARD = 0.4, 1 -- s sin atender clics al salir el aviso (con motivo, más)
Sell.CHECK_MAX = 8 -- s esperando a que la AH atienda; después, «sin comparar»
Sell.PRICE_GUARD = 1 -- s: si el precio de la fila acaba de cambiar, puede que no lo hayas leído

local function Key(place, itemID) return tostring(place or "?") .. ":" .. tostring(itemID) end
local function Price(v)
  v = tonumber(v)
  return v and v >= 1 and v < 1e13 and ES.Ledger.PostPrice(v) or nil
end
function Sell.Flow() return flow end -- (para pruebas)

-- Se acaba el aviso sin publicar: la fila pasa a enseñar el precio que se ha comprobado
local function EndFlow(f)
  if flow ~= f then return end
  flow = nil
  ES.Earn.ApplyLive({ f.itemID })
  if f.done then f.done() end
  Sell:PaintStates()
  Sell.ResumeSoon()
end

local function Decide(f, live)
  if live == nil and not f.unchecked then return nil end
  local price
  if live then price = live >= 1 and Price(Sell.LivePrice(live, live)) else price = Price(f.unit) end
  if not price then return nil end
  local why = Sell.Why(f.itemID, f.n, price, live)
  if why == "dropped" and accepted[f.itemID] == price then why = nil end
  if live == nil then why = why or "unchecked" end
  local was = f.moved or f.shown
  if not why and price ~= was then why = price < was and "dropped" or "risen" end
  return price, why
end

-- Publica. Lo primero del clic, y a `price` tal cual
local function Send(f, price)
  flow = nil
  if f.why == "dropped" then accepted[f.itemID] = price end
  if f.warn then ES:Print(f.warn) end
  sent = { place = f.place, itemID = f.itemID }
  ES.Ledger:PostOnAH(f.itemID, f.n, price, f.hours)
  ES.Earn.ApplyLive({ f.itemID })
  if f.done then f.done() end
  Sell:PaintStates()
  Sell.ResumeSoon()
  return "post"
end

local function Offer(f)
  local price, why = Decide(f, ES.Earn.LiveFresh(f.itemID))
  if not price then EndFlow(f) return nil end
  f.phase, f.offer, f.why, f.at, f.waiting = "offer", price, why, Now(), nil
  f.ready = f.at + (why and Sell.WARN_GUARD or Sell.CLICK_GUARD)
  local at = f.at
  C_Timer.After(Sell.OFFER_KEEP, function() if flow == f and f.phase == "offer" and f.at == at then EndFlow(f) end end)
  Sell:PaintStates()
  return "ask"
end

local function Step(f)
  if flow ~= f or f.phase ~= "checking" or f.searching then return end
  local id = f.itemID
  if Now() - f.at > Sell.CHECK_MAX then
    f.unchecked = ES.Earn.LiveFresh(id) == nil
    return Offer(f)
  end
  local ready = Sell.AHReady()
  if ES.Earn.LiveFresh(id) ~= nil then
    if ready then return Offer(f) end
  elseif ready or (ES.LiveSearching and ES:LiveSearching(id)) then
    -- (con la AH ocupada la búsqueda se tiraría en silencio, Bruno 18-12: se espera)
    f.searching = true
    ES:LiveMinPrice(id, function(min)
      ES.Earn.SetLive(id, min, true)
      if min == nil then Sell.MarkFailed(id) end
      if flow ~= f or not f.searching then return end
      f.searching, f.unchecked = nil, min == nil
      Offer(f)
    end)
    return
  end
  C_Timer.After(0.2, function() Step(f) end)
end

local function Check(f)
  f.phase, f.at, f.searching = "checking", Now(), nil
  Step(f)
  if flow == f and f.phase == "checking" then
    Sell:PaintStates()
    return "search"
  end
  return flow == f and "ask" or nil
end

-- Clic en el aviso: publica a lo que dice, si todo sigue igual
local function Accept(f)
  if Now() < f.ready then return "guard" end
  -- (vendido, movido al banco o gastado entre medias)
  local have = ES.Ledger.BagCount(f.itemID)
  if have < math.min(f.n, f.have) or have <= 0 then EndFlow(f) return "changed" end
  if not Sell.AHReady() then
    f.waiting = true
    Sell:PaintStates()
    return "busy"
  end
  local live = ES.Earn.LiveFresh(f.itemID)
  if live == nil and not f.unchecked then return Check(f) end
  if live ~= nil then
    f.unchecked = nil
    if Decide(f, live) ~= f.offer then return Offer(f) end
  end
  return Send(f, f.offer)
end

-- Clic de publicar `n` de `itemID` a `unit` cada uno (lo que enseña la fila de `place`), `hours` h.
-- `done`: repintar ese sitio. `warn`: lo que se dice en el chat al publicar. Devuelve "post"
-- (publicado), "search" (comprobando), "ask" (el aviso pide otro clic), "guard" (clic demasiado
-- seguido), "busy", "changed" (ya no lo llevas) o nil
function Sell.Post(itemID, n, unit, hours, done, warn, place)
  if not n or n <= 0 or not ES:IsAuctionHouseOpen() then return nil end
  local busy, pct = ES.Ledger:PostPriceState()
  if busy == "scanning" then
    ES:Print(string.format(L["Escaneando la AH (%d%%): espera a que acabe para anunciar al precio de ahora."], pct or 0))
    return nil
  end
  if flow and flow.itemID == itemID and flow.place == place then
    if flow.phase == "checking" then return "search" end
    return Accept(flow)
  end
  local p = ES.Ledger.pendingPost
  if p and p.itemID == itemID then return "busy" end -- (se está anunciando: el segundo de un doble clic)
  Sell.PauseAutoCheck()
  if flow then ES.Earn.ApplyLive({ flow.itemID }) end
  local rec = shown[Key(place, itemID)]
  local f = { place = place, itemID = itemID, n = n, unit = unit, done = done, warn = warn, at = Now(),
    -- (sin duración, la ruta: la elegida en la ventana de vender o 24 h)
    hours = hours or ES:AuctionHours() or 24, have = ES.Ledger.BagCount(itemID),
    shown = rec and rec.price or Price(unit) or 0, moved = rec and rec.prev and Now() - rec.at < Sell.PRICE_GUARD and rec.prev or nil }
  flow = f
  local live = ES.Earn.LiveFresh(itemID)
  if live == nil and not (ES.CanLiveSearch and ES:CanLiveSearch()) then
    f.unchecked = true
    return Offer(f)
  end
  if live ~= nil and Sell.AHReady() then
    local price, why = Decide(f, live)
    if price and not why then return Send(f, price) end
    return Offer(f)
  end
  return Check(f)
end

---------------------------------------------------------------------------
-- El aviso sobre la fila. Una fila que publica se apunta con Sell.Bind(row, { place, itemID, price });
-- el dibujo es de la propia fila y no recoge el ratón: el clic le sigue llegando
---------------------------------------------------------------------------
local WHY_TEXT = { cheap = "muy barato", high = "muy caro", unchecked = "sin comparar", dropped = "ha bajado", risen = "ha subido" }
local COVER = { wait = { 0.12, 0.12, 0.16 }, ok = { 0.10, 0.27, 0.10 }, warn = { 0.36, 0.26, 0 }, danger = { 0.42, 0.10, 0.06 } }

-- Lo que hay que decir sobre la fila de `itemID` en `place`: clase ("checking", "offer",
-- "posting"), texto, motivo (corto), color y si gira el spinner. nil: nada
function Sell.Notice(place, itemID)
  local f = flow
  if f and f.place == place and f.itemID == itemID then
    if f.phase == "checking" then return "checking", L["comprobando…"], nil, COVER.wait, true end
    if f.waiting and not Sell.AHReady() then return "checking", L["espera…"], nil, COVER.wait, true end
    local color = (f.why == "cheap" or f.why == "high") and COVER.danger or f.why and COVER.warn or COVER.ok
    return "offer", string.format(L["Ahora está a %s · pulsa para vender"], ES.MoneyExact(f.offer)), f.why and L[WHY_TEXT[f.why]], color, false
  end
  local p = ES.Ledger and ES.Ledger.pendingPost
  if p and p.itemID == itemID and not p.asking and sent and sent.itemID == itemID and sent.place == place then
    return "posting", L["anunciando…"], nil, COVER.wait, true
  end
end

local RING = "Interface\\COMMON\\StreamCircle" -- (el anillo de carga del juego)
local RING_SPEED = 2 * math.pi / 1.4 -- una vuelta cada 1,4 s
-- Spinner sobre `icon` (gira solo mientras se ve)
function Sell.Spinner(parent, icon, size)
  local s = CreateFrame("Frame", nil, parent)
  s:SetPoint("CENTER", icon, "CENTER")
  s:SetSize(size, size)
  s.ring = s:CreateTexture(nil, "OVERLAY")
  s.ring:SetAllPoints()
  s.ring:SetTexture(RING)
  s.ring:SetVertexColor(1, 0.82, 0.25)
  local angle = 0
  s:SetScript("OnUpdate", function(_, elapsed)
    angle = (angle - (elapsed or 0) * RING_SPEED) % (2 * math.pi)
    if s.ring.SetRotation then s.ring:SetRotation(angle) end
  end)
  s:Hide()
  return s
end

-- Lo que ocupa un texto entero, sin cortar
local function FullWidth(fs)
  return tonumber(fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
end

local bound = setmetatable({}, { __mode = "k" })
local function PaintNotice(row)
  local sale = row.sale
  local kind, text, why, color, spin
  if sale then kind, text, why, color, spin = Sell.Notice(sale.place, sale.itemID) end
  local sig = kind and table.concat({ sale.itemID, kind, text, why or "" }, "\1") or nil
  if row.noticeSig == sig then return end
  row.noticeSig, row.kind = sig, kind
  row.repaints = (row.repaints or 0) + 1 -- (pruebas)
  local n = row.notice
  if not n then
    -- (entre el fondo de la fila y su icono y sus textos)
    n = { cover = row:CreateTexture(nil, "BORDER"), text = row:CreateFontString(nil, "OVERLAY", "GameFontNormal"),
      why = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), spin = Sell.Spinner(row, row.icon, 30) }
    n.cover:SetPoint("TOPLEFT", 2, -2)
    n.cover:SetPoint("BOTTOMRIGHT", -2, 2)
    n.text:SetPoint("BOTTOMLEFT", row.iconSlot or row.icon, "BOTTOMRIGHT", row.iconSlot and 10 or 6, -2)
    n.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    n.text:SetJustifyH("LEFT")
    n.text:SetWordWrap(false)
    n.why:SetPoint("TOPRIGHT", row, "TOPRIGHT", row.iconSlot and -12 or -4, row.iconSlot and -8 or -3)
    n.why:SetTextColor(1, 0.82, 0.25)
    row.notice = n
  end
  local on = kind ~= nil
  if on then n.cover:SetColorTexture(color[1], color[2], color[3], 0.96) end
  n.text:SetFontObject("GameFontNormal")
  n.text:SetText(text or "")
  -- (en la ventana de vender, estrecha: con un precio largo, la letra pequeña antes que cortarlo)
  if on and sale.place == "panel" and FullWidth(n.text) > Sell.TEXT_W then n.text:SetFontObject("GameFontNormalSmall") end
  n.why:SetText(why or "")
  -- (el nombre acaba antes del motivo, o del valor)
  if sale and sale.place == "panel" then ES.UI.NameBeforeValue(row.name, row, on and n.why or row.cost, 4, COST_W) end
  n.cover:SetShown(on)
  n.text:SetShown(on)
  n.why:SetShown(on)
  n.spin:SetShown(spin and true or false)
  row.icon:SetAlpha(spin and 0.35 or 1)
  -- (debajo del aviso solo quedan el icono y el nombre: se reconoce el objeto)
  for _, fs in ipairs({ row.sub or row.qty, row.value or row.cost }) do fs:SetAlpha(on and 0 or 1) end
end

-- `sale` = { place, itemID, price } (nil: esta fila ya no publica nada)
function Sell.Bind(row, sale)
  if not sale and not bound[row] then return end
  row.sale = sale
  bound[row] = sale and true or nil
  if sale then Sell.Shown(sale.place, sale.itemID, sale.price) end
  PaintNotice(row)
end
-- Lo que enseña ahora la fila (cambiado hace un momento, el clic avisa: PRICE_GUARD)
function Sell.Shown(place, itemID, price)
  local key, p = Key(place, itemID), Price(price)
  local rec = shown[key]
  if not rec then shown[key] = { price = p, at = 0 }
  elseif rec.price ~= p then shown[key] = { price = p, prev = rec.price, at = Now() } end
end
function Sell:PaintStates()
  for row in pairs(bound) do PaintNotice(row) end
  if ES.Assistant and ES.Assistant.PaintNotice then ES.Assistant.PaintNotice() end
end

-- Al abrir la ventana con la AH, todas las filas que van a la AH comprueban solas su
-- precio en la AH, de una en una (Bruno, 14-12: un clic, un anuncio). Sin que se vea (Bruno
-- 26-12: «no queremos que todo el rato esté parpadeando la UI»): lo que se va sabiendo se guarda
-- (Earn.SetLive con `held`) y las filas cambian todas a la vez al acabar. Cada fila, UNA vez por visita a la
-- AH: después, solo al pasar el ratón por ella (Sell.CheckNow, si su precio caducó) o al
-- hacer clic (Sell.Post). Antes se volvían a comprobar todas cada LIVE_REFRESH s mientras la
-- AH siguiera abierta: una búsqueda cada 2 s sin fin, y cada una ocupa la AH (el botón de
-- anunciar del juego y de Auctionator se apaga y se enciende) y refresca los precios de la
-- vista de vender (un jugador, 19-12: «está todo el rato actualizando precios»). Nada
-- escaneando, con un anuncio en marcha ni justo después de un clic (la AH atiende una cosa cada vez)
Sell.CLICK_PAUSE = 2 -- s sin comprobar tras un clic en una fila
local autoBusy, autoTried, autoTimer, failed, pauseUntil = false, {}, false, {}, 0
local priority -- itemID de la fila bajo el ratón, la siguiente en comprobarse
local passes = {} -- sitio -> { list, refresh, visible }: las listas que se comprueban solas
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

-- `held`: la fila bajo el ratón no espera la pausa entre búsquedas (AUTO_GAP): el clic que va a
-- llegar tendría que buscar igual, y cuanto antes esté su precio, antes basta con uno
function Sell.AHQuiet(held)
  if not Sell.AHReady() or Sell.OthersScanning() then return false end
  local f, modes = AuctionHouseFrame, AuctionHouseFrameDisplayMode
  if f and f.GetDisplayMode and modes and modes.Buy then
    local ok, m = pcall(f.GetDisplayMode, f)
    -- (Discord 20-12: las pestañas de Auctionator, LibAHTab, dejan la vista a nil. Antes nil
    -- contaba como libre y se buscaba de fondo en su pestaña de vender: su botón de publicar
    -- se apagaba y encendía. Una vista nil o de otro addon no es del juego: no se busca)
    if ok and m ~= modes.Buy and m ~= modes.ItemSell and m ~= modes.CommoditiesSell then return false end
  end
  return held or (GetTime and GetTime() or 0) - lastAuto >= Sell.AUTO_GAP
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
function Sell.HoverEnd()
  if not hover then return end
  hover = nil
  Sell.ResumeSoon() -- (sigue la pasada, y se enseña lo que se ha comprobado con el ratón encima)
end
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
-- La pasada sigue dentro de `delay` s, en todos los sitios que la tengan a medias
local RunPass
local PLACES = { "panel", "batch", "inventory", "route", "other" }
local function Schedule(delay)
  if autoTimer or not next(passes) then return end
  autoTimer = true
  C_Timer.After(delay, function()
    autoTimer = false
    for _, place in ipairs(PLACES) do
      local p = passes[place]
      if p and (p.visible and not p.visible() or not (ES.CanLiveSearch and ES:CanLiveSearch())) then passes[place] = nil
      elseif p then RunPass(p) end
    end
  end)
end
function Sell.ResumeSoon() Schedule(0.5) end

-- `list`: { { itemID, ahN } }. `refresh`: repintar ese sitio cuando cambian los precios (por
-- defecto, esta ventana); `visible`: si se sigue viendo; `place`: el sitio
function Sell:AutoCheck(list, refresh, visible, place)
  local p = { list = list, refresh = refresh, visible = visible }
  if not refresh then
    p.refresh = function() if panel and panel:IsShown() and ES:IsAuctionHouseOpen() then Sell:Refresh() end end
    p.visible = function() return panel ~= nil and panel:IsShown() end
  end
  passes[place or (refresh and "other" or "panel")] = p
  RunPass(p)
end

function RunPass(p)
  local Earn, list = ES.Earn, p.list
  if autoBusy or not (Earn and Earn.LiveFresh) or not (ES.CanLiveSearch and ES:CanLiveSearch()) then return end
  -- (un clic en marcha, un anuncio por confirmar o un escaneo: la AH, para eso)
  if flow or (ES.Scanner and ES.Scanner:IsBusy()) or (ES.Ledger and ES.Ledger.pendingPost) then
    Schedule(Sell.AUTO_GAP)
    return
  end
  -- (la fila bajo el ratón no espera: tras anunciar una, la siguiente sube bajo el ratón y su
  -- clic llega enseguida)
  local held = Sell.Hovering()
  if Now() < pauseUntil and not (held and Earn.LiveFresh(held) == nil and not Sell.CheckFailed(held)) then
    Schedule(Sell.CLICK_PAUSE)
    return
  end
  local now = time()
  -- Con el ratón encima (va a llegar un clic): solo la fila bajo el ratón, y solo si su
  -- precio ya no vale (el clic tendría que buscar igual); el resto espera a que se vaya
  local onPanel = held ~= nil or MouseOnPanel()
  local left = false
  for i = 1, #list do
    local id = list[i].itemID
    local tried = autoTried[id]
    local age = Earn.LiveAge(id)
    -- (una vez por visita a la AH: lo ya comprobado no se repasa solo)
    local due = age == nil and tried == nil and (list[i].ahN or 0) > 0
    left = left or due
    -- (si la AH no contestó, no se insiste con el ratón quieto encima)
    if onPanel then due = id == held and age == nil and not Sell.CheckFailed(id) and not (tried and now - tried < Sell.AUTO_GAP) end
    if (list[i].ahN or 0) > 0 and due then
      -- (la AH ocupada o en otra vista: se vuelve a mirar al rato, sin buscar)
      if not Sell.AHQuiet(id == held) then Schedule(Sell.AUTO_GAP) return end
      autoBusy, autoTried[id], lastAuto = true, now, Now()
      ES:LiveMinPrice(id, function(min)
        Earn.SetLive(id, min, true)
        if min == nil then Sell.MarkFailed(id) end
        autoBusy = false
        local nextOne = priority
        priority = nil
        if nextOne and nextOne ~= id then Sell.CheckNow(nextOne) end
        Schedule(Sell.AUTO_GAP)
      end)
      return
    end
  end
  -- Quedan, o ha llegado algo con el ratón encima: cuando se vaya
  if left or (onPanel and Earn.HasHeld(list)) then Schedule(Sell.AUTO_GAP) return end
  -- Todas comprobadas: los precios, de una vez. No se programa nada más (ni repaso ni repintado).
  -- Los demás sitios a la vista que enseñen lo mismo, también
  if Earn.ApplyLive(list) then
    for _, place in ipairs(PLACES) do
      local o = passes[place]
      if o and (o == p or not o.visible or o.visible()) then o.refresh() end
    end
  end
end
function Sell.ResetAutoCheck()
  autoBusy, autoTried, failed, pauseUntil, priority, lastAuto, hover, othersAt = false, {}, {}, 0, nil, 0, nil, nil
  flow, sent, accepted, shown, passes = nil, nil, {}, {}, {}
  Sell:PaintStates()
end

-- Al pasar el ratón por una fila: el ratón queda «encima» (Sell.HoverStart: sin búsquedas
-- de fondo) y, solo si su precio ya no vale (más de LIVE_FRESH s), se mira la más barata
-- ya: el clic tendría que buscar igual (Bruno 16-12: «tiene que detectar igualmente si hay
-- un undercut»). Con el precio aún bueno no se busca: esa búsqueda ocupaba la AH justo
-- cuando llegaba el clic y salía «ocupada» (Bruno 18-12)
-- Lo que llegue no cambia la fila bajo el ratón: si no es lo que enseña, lo dice el clic
function Sell.CheckNow(itemID)
  local Earn = ES.Earn
  if not (Earn and Earn.LiveAge) or not itemID then return end
  Sell.HoverStart(itemID)
  if flow or Earn.LiveAge(itemID) ~= nil then return end
  if not (ES.CanLiveSearch and ES:CanLiveSearch()) or (ES.Scanner and ES.Scanner:IsBusy())
    or (ES.Ledger and ES.Ledger.pendingPost) then return end
  if autoBusy then priority = itemID return end
  if not Sell.AHQuiet(true) then return end
  autoBusy, autoTried[itemID], lastAuto = true, time(), Now()
  ES:LiveMinPrice(itemID, function(min)
    Earn.SetLive(itemID, min, true)
    if min == nil then Sell.MarkFailed(itemID) end
    autoBusy = false
    local nextOne = priority
    priority = nil
    if nextOne and nextOne ~= itemID then Sell.CheckNow(nextOne) end
    Schedule(Sell.AUTO_GAP)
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

-- La segunda línea de la fila: si no cabe todo se quita lo menos importante (row.lines, de más a
-- menos texto) en vez de cortarlo con «…» (Bruno 26-12: «se cortan textos»). Lo quitado sigue en
-- el tooltip
Sell.TEXT_W = WIDTH - 16 - SCROLL_W - 36 - 4 -- (de la fila, sin el icono ni el margen derecho)
local function FitLine(row)
  if row.fitted == row.lines[1] then return end
  row.fitted = row.lines[1]
  row.repaints = (row.repaints or 0) + 1 -- (pruebas)
  for _, text in ipairs(row.lines) do
    row.qty:SetText(text)
    if FullWidth(row.qty) <= Sell.TEXT_W then return end
  end
end

Sell.SHIFT_GUARD = 0.5 -- s sin atender clics en una fila que acaba de cambiar de objeto bajo el ratón
local function RowClick(self, button)
  local e = self.entry
  if not e then return end
  -- Acaba de subir otro objeto a esta fila (se anunció el de antes): un doble clic no anuncia
  -- el siguiente sin querer
  if self.shiftedAt and (GetTime and GetTime() or 0) - self.shiftedAt < Sell.SHIFT_GUARD then return end
  if button == "RightButton" then
    if ES.Inventory then ES.Inventory.SetNeverSell(e.itemID, true) end
    return
  end
  -- Ctrl+clic: todas las que podrías vender, sin el tope de las alertas (avisando)
  local all = IsControlKeyDown and IsControlKeyDown() and Capped(e)
  -- Clic: todas las que la fila dice que vendas en la AH (lo normal; esa cantidad ya
  -- es prudente: lo dudoso, pocas y a 8 h), como en la pestaña Inventario.
  -- Mayús+clic: una sola, para probar el precio (como Mayús en las bolsas: una parte)
  local n = all and e.sellN or (IsShiftKeyDown and IsShiftKeyDown()) and 1 or e.ahN
  local warn = all and AllWarning(e) or nil
  -- (se repinta ya, y otra vez cuando las bolsas y la AH se han puesto al día)
  Sell.Post(e.itemID, n, e.listPrice, e.hours, function()
    Sell:Refresh()
    C_Timer.After(0.6, function() Sell:Refresh() end)
  end, warn, "panel")
end

-- Con el ratón quieto sobre una fila, su precio se vuelve a mirar al caducar, HOVER_RENEW veces
-- (una: con más, la fila giraba sola cada medio minuto, Bruno 26-12)
Sell.HOVER_RENEW = 1
local hoverTurn = 0
local function KeepFresh(row, itemID, left)
  hoverTurn = hoverTurn + 1
  local turn = hoverTurn
  local function Next()
    C_Timer.After(ES.Earn.LIVE_FRESH + 1, function()
      if turn ~= hoverTurn or hoverRow ~= row or not (row.entry and row.entry.itemID == itemID) or left <= 0 then return end
      left = left - 1
      if panel and panel:IsShown() and ES:IsAuctionHouseOpen() then
        Sell.CheckNow(itemID)
        Next()
      end
    end)
  end
  Next()
end

local function RowEnter(self)
  if not self.entry then return end
  if hoverRow ~= self or self.hoverItem ~= self.entry.itemID then
    hoverRow, self.hoverItem = self, self.entry.itemID
    KeepFresh(self, self.entry.itemID, Sell.HOVER_RENEW)
  end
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
local ROUND_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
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

local LINE2_Y = -21 -- (la segunda línea de la fila, desde arriba)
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
    -- (la segunda línea, por arriba, como el nombre y el valor: con las monedas el texto es más
    -- alto, y alineado por abajo el estado quedaba más bajo que la cantidad)
    row.qty:SetPoint("TOPLEFT", row, "TOPLEFT", 36, LINE2_Y)
    row.qty:SetJustifyH("LEFT")
    row.qty:SetWordWrap(false)
    row.qty:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", function()
      if hoverRow == row then hoverRow, row.hoverItem = nil, nil end
      row.shiftedAt = nil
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
  panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, -12) -- (-TOP_GAP)
end

-- Hasta dónde pueden bajar esta ventana (con su aviso de debajo) y la lista de compra pequeña: el borde de
-- abajo de la AH. Más abajo está la fila de sus pestañas, donde otros addons ponen las suyas (CurseForge,
-- 27-12). Las dos son hijas de la AH, a su misma escala
local TOP_GAP = 12
function Sell.MaxHeight(ah)
  local h = ah and ah.GetHeight and tonumber(ah:GetHeight()) or 0
  return h > 0 and h - TOP_GAP or math.huge
end

-- La lista de compra se coloca según si esta ventana se ve
local function PlaceShopping()
  if ES.PlaceShoppingMini then ES:PlaceShoppingMini() end
end

-- Las filas no cambian de sitio mientras la AH siga abierta: la lista va por valor, y al llegar
-- un precio nuevo la fila saltaba y el clic siguiente caía en otro objeto. Lo nuevo, al final. Se
-- vuelve a ordenar con un escaneo nuevo, si no tienes el ratón encima
local lastOrder, orderScan = {}, nil
local function KeepOrder(list)
  local scan = ES:CurrentScan()
  local at = scan and scan.time
  local onIt = hoverRow or MouseOnPanel()
  local keep = onIt or at == orderScan
  if keep then
    if orderScan == nil then orderScan = at end
    local at = {}
    for i, e in ipairs(list) do at[e] = lastOrder[e.itemID] or (1000 + i) end
    table.sort(list, function(a, b) return at[a] < at[b] end)
  end
  if not keep then orderScan = at end
  lastOrder = {}
  for i, e in ipairs(list) do lastOrder[e.itemID] = i end
  return list
end

-- (solo si cambia)
local function SetOnce(fs, text)
  if fs.shownText ~= text then fs.shownText = text fs:SetText(text) end
end

function Sell:Refresh()
  self:HookPanels()
  local ah = AHFrame()
  local main = CraftersJournalMainFrame
  if not (ah and ES:IsAuctionHouseOpen()) or self.closed or (main and main:IsShown()) or not ES:AuctionSellWindowOn() then
    if panel then panel:Hide() end
    PlaceShopping()
    -- (la respuesta a un anuncio llega aquí, Ledger:ConfirmPost: el aviso está en la ventana grande o en el banner)
    self:PaintStates()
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
  local list = KeepOrder(self:List())
  current = list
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
  local anyCapped = false
  for _, e in ipairs(list) do anyCapped = anyCapped or Capped(e) end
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
  local hintH = math.max(14, math.min(tonumber(panel.hint:GetStringHeight()) or 0, 90)) -- (hasta 4 líneas: con Ctrl+clic)
  self:UpdateNeverTip()
  -- Las filas que caben sin bajar de la AH (Sell.MaxHeight), contando el texto y el aviso de debajo
  local tip = panel.neverTip:IsShown() and (tonumber(panel.neverTip:GetHeight()) or 0) or 0
  local room = Sell.MaxHeight(ah) + y - 4 - hintH - 10 - tip
  local fit = math.max(MIN_ROWS, math.min(MAX_ROWS, room / ROW_H))
  local visible = math.min(#list, math.floor(fit))
  -- La lista: se ven MAX_ROWS como mucho y el resto se desplaza (sin perder dónde estabas al repintar)
  panel.scroll:ClearAllPoints()
  panel.scroll:SetPoint("TOPLEFT", 8, y)
  panel.scroll:SetSize(WIDTH - 16, visible * ROW_H)
  panel.content:SetSize(WIDTH - 16, #list * ROW_H)
  if panel.scroll.UpdateScrollChildRect then panel.scroll:UpdateScrollChildRect() end
  local range = math.max(0, (#list - visible) * ROW_H)
  panel.scroll:SetVerticalScroll(math.min(range, tonumber(panel.scroll:GetVerticalScroll()) or 0))
  y = y - visible * ROW_H
  for i = 1, #list do
    local row, e = GetRow(panel, i), list[i]
    -- (otro objeto en la fila bajo el ratón: ver RowClick)
    if row == hoverRow and row.entry and row.entry.itemID ~= e.itemID then row.shiftedAt = GetTime and GetTime() or 0 end
    row.entry = e
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    local _, _, texture = ES:GetItemData(e.itemID)
    texture = texture or (GetItemIcon and GetItemIcon(e.itemID)) or 134400
    if row.texture ~= texture then row.texture = texture row.icon:SetTexture(texture) end
    SetOnce(row.name, RowName(e))
    -- Cuántos y a cuánto se anuncian, la duración y lo que dicen las alertas
    -- (si las alertas dejan solo unas pocas, de cuántas: "5 de 77")
    local verdict = ES.Market.LABELS and ES.Market.LABELS[e.verdict]
    local capped = Capped(e)
    local price = e.listPrice
    local qty = capped and string.format(L["%d de %d × %s · %d h"], e.ahN, e.sellN, ES.MoneyExact(price), e.hours or 24)
      or string.format(L["%d × %s · %d h"], e.ahN, ES.MoneyExact(price), e.hours or 24)
    -- En la AH, solo de otro nivel de objeto (mismo nombre, otro objeto): se dice
    local other = ES.LiveOtherLevel and ES:LiveOtherLevel(e.itemID)
    local otherText = other and (ORANGE .. string.format(L[" · en la AH, de nivel %d"], other) .. "|r") or ""
    -- (de más a menos: sin las alertas, sin las horas, sin el otro nivel y sin el cobre)
    local count = capped and string.format(L["%d de %d"], e.ahN, e.sellN) or tostring(e.ahN)
    local short = count .. " × " .. ES.MoneyExact(price)
    row.lines = { qty .. (verdict and (ES.SEP .. verdict) or "") .. otherText, qty .. otherText, short .. otherText, short,
      count .. " × " .. ES.Money(price) }
    SetOnce(row.cost, GREEN .. "+" .. ES.Money(e.ahN * (e.ahUnit or 0)) .. "|r")
    ES.UI.NameBeforeValue(row.name, row, row.kind and row.notice.why or row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
    FitLine(row)
    Sell.Bind(row, { place = "panel", itemID = e.itemID, price = price })
    row:Show()
  end
  for k = #list + 1, #panel.rows do
    panel.rows[k].entry = nil
    Sell.Bind(panel.rows[k], nil)
    panel.rows[k]:Hide()
  end
  panel.scrollBar:Update()
  -- A la vista: qué hace el clic y el clic derecho (y cuántas no caben)
  panel.hint:ClearAllPoints()
  panel.hint:SetPoint("TOPLEFT", 12, y - 4)
  panel.hint:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
  y = y - 4 - hintH
  panel:SetHeight(-y + 10)
  self:UpdateWait()
  panel:Show()
  -- La fila bajo el ratón es ahora otro objeto (se anunció el de antes): su tooltip y su
  -- precio, sin tener que mover el ratón
  if hoverRow and hoverRow.entry then
    if hoverRow.hoverItem ~= hoverRow.entry.itemID then RowEnter(hoverRow) else Sell.HoverStart(hoverRow.entry.itemID) end
  end
  self:AutoCheck(list)
  ES:WindowTip("sell") -- (la primera vez: se puede quitar en /cj opciones)
  PlaceShopping() -- (la lista de compra, a la derecha de esta)
end

do
  local f = CreateFrame("Frame")
  -- (la AH ocupada o libre otra vez: sigue la pasada, y el aviso si esperaba)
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
  local statesQueued = false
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
      hoverRow, lastOrder, orderScan, current = nil, {}, nil, {}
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
      -- (la AH ocupada o libre: solo el aviso. Antes se rehacía toda la lista dos veces por
      -- cada mensaje a la AH, nuestro o de cualquiera)
      if not statesQueued then
        statesQueued = true
        C_Timer.After(0.05, function()
          statesQueued = false
          if not ES:IsAuctionHouseOpen() then return end
          Sell:PaintStates()
          Sell.ResumeSoon()
        end)
      end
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
