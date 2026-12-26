local _, ES = ...
local L = ES.L

-- Al abrir un vendedor que tiene algo de tu lista de la compra (de las rutas
-- empezadas o, si no hay, de la profesión que estabas mirando) sale al lado una
-- ventana con esos materiales: lo que te falta, con un botón "Comprar todo", y lo
-- que ya tienes, en gris. Debajo, lo fabricado que la vista Profit dice que vendas
-- al vendedor y llevas encima, con "Vender todo". Solo compra o vende cuando
-- pulsas (fila o botón).
--
-- Comprar en Forever: cada compra pide un número de objetos (como mucho una pila; lo
-- que se vende por lotes, un lote por compra y el resto suelto si el juego lo deja: ver
-- QueueBatches);
-- el servidor ignora las compras que llegan muy seguidas, así que van de una en
-- una con BUY_GAP de separación y al final se comprueba lo que ha llegado. Lo que
-- falte no se vuelve a comprar solo: se avisa y la fila sigue pidiéndolo.

local Vendor = { queue = {} }
ES.VendorShop = Vendor

local BUY_GAP = 0.35
local MAX_WAITS = 8 -- comprobaciones (de 1 s) esperando a que llegue lo comprado (no se vuelve a comprar)
local ROW_H, MAX_ROWS = 38, 12
local WIDTH = 324
local COST_W = 84 -- columna del precio a la derecha de cada fila (como mínimo: con uno más ancho, el nombre acaba antes)

local function Ledger() return ES.Ledger end

-- ¿Se pueden comprar unidades sueltas de lo que se vende por lotes? Un usuario (2026-12-11)
-- compró 4 Leaded Vial (de 5 en 5) con BuyMerchantItem(i, 4); antes, BuyMerchantItem(i, 20)
-- de uno de 5 en 5 compró 100 (contó lotes). No se da por hecho ninguna de las dos: la
-- primera vez en la sesión que sobra un resto se compra 1 de prueba (con la lectura en
-- lotes, un lote: lo de siempre) y se mira cuánto llega. nil: aún no se sabe en esta sesión
Vendor.loose = nil

-- Para pintar las filas: lo de esta sesión o, si aún no se probó, lo que se vio la última
-- vez (ES.db.vendorLoose). Para comprar solo vale lo de esta sesión
function Vendor.LooseHint()
  if Vendor.loose ~= nil then return Vendor.loose end
  return ES.db and ES.db.vendorLoose == true or false
end

-- Lo que se compra para que lleguen `left` unidades de uno que va de `batch` en `batch`
local function Rounded(left, batch)
  if batch <= 1 or Vendor.LooseHint() then return left end
  return math.ceil(left / batch) * batch
end

-- Lo que cuestan `qty` unidades a `price` el lote de `batch`
local function Cost(qty, price, batch)
  return math.ceil(qty * price / batch)
end

-- Rutas de las que sale la lista de la compra: solo las que empezaste. Antes, sin
-- ninguna empezada, salía la de la última profesión que miraste: al abrir un vendedor
-- proponía "200 Weak Flux" que no habías pedido, con la Lista de compra vacía
local function Plans()
  local plans = {}
  for _, prof in ipairs(ES.PROFESSIONS) do
    local plan = ES:RouteLock(prof.key) and ES:LockedPlan(prof.key)
    -- (la quitaste de la Lista de compra con su ✕: tampoco sale aquí)
    if plan and not ES.Shopping.RouteListHidden(prof.key) then plans[#plans + 1] = { key = prof.key, plan = plan } end
  end
  return plans
end

-- Lo que pide la lista de la compra desde tu nivel, y lo que tienes (bolsas, más lo
-- que acabas de comprar aquí y aún no ha llegado): { [itemID] = { need, have } }
local function Needs()
  local need = {}
  for _, p in ipairs(Plans()) do
    local rank = ES:GetProfessionSkill(ES.Data[p.key].skillLine)
    -- (la misma regla que Materiales y la Lista de compra: Planner.RouteNeed)
    for itemID, n in pairs(ES.Planner.RouteNeed(p.key, p.plan, rank)) do
      -- (sin el pergamino que la ruta compra en la AH, aunque este PNJ lo venda:
      -- Planner.AddRouteScrolls)
      if n.source ~= "ah" then need[itemID] = (need[itemID] or 0) + n.need end
    end
  end
  -- Y lo de las demás listas de la compra (Calculadora, Ganar dinero...) que venda este
  -- vendedor, como lo de las rutas: también lo marcado «AH». Antes solo lo de «vendedor»
  -- y con una Calculadora de Iron Oven (Simple Flour y Refreshing Spring Water en «AH»:
  -- la AH estaba igual o 1c más barata) la ventana no salía junto a su vendedor (Discord,
  -- 0.78.0). El precio de aquí sale en la fila. Las de rutas no: ya están arriba
  for _, list in ipairs(ES.Shopping and ES.Shopping.Lists() or {}) do
    if list.kind ~= "route" and list.kind ~= "phase" then
      for _, it in ipairs(list.items or {}) do
        if (it.need or 0) > 0 then
          need[it.itemID] = (need[it.itemID] or 0) + it.need
        end
      end
    end
  end
  -- Y lo del lote empezado de Ganar dinero (lo que le queda: Shopping.BatchList)
  local batchList = ES.Shopping and ES.Shopping.BatchList and ES.Shopping.BatchList()
  for _, it in ipairs(batchList and batchList.items or {}) do
    if (it.need or 0) > 0 then
      need[it.itemID] = (need[it.itemID] or 0) + it.need
    end
  end
  -- Lo intermedio que ya has fabricado (Bolt of Silk Cloth, Cured Light Hide...) y
  -- llevas encima ya no necesita sus materiales: si no, se volvían a comprar (la sal
  -- del cuero curado, por ejemplo)
  for _, p in ipairs(Plans()) do
    -- (lo que ya llevabas al calcular la ruta no cuenta: la ruta lo usa sin pedir sus materiales)
    local ownedAtPlan = p.plan.ctx and p.plan.ctx.opts and p.plan.ctx.opts.owned or {}
    for _, c in ipairs(p.plan.crafted or {}) do
      local r = c.recipe
      local made = r and r.r and math.max(0, ES:ItemCount(c.itemID) - (ownedAtPlan[c.itemID] or 0)) or 0
      if made > 0 then
        made = math.min(made, c.quantity or made)
        local per = (r.out and r.out[2]) or 1
        for _, rq in ipairs(r.r) do
          if need[rq[1]] then need[rq[1]] = math.max(0, need[rq[1]] - made * rq[2] / per) end
        end
      end
    end
  end
  local out = {}
  for itemID, q in pairs(need) do
    local n = math.ceil(q - 0.001)
    if n > 0 then
      -- (bolsas, lo comprado en la AH aún en el correo y lo que acabas de pedir aquí)
      out[itemID] = { need = n, have = ES:HaveForShopping(itemID) + Vendor:Pending(itemID) }
    end
  end
  return out
end

-- Lo de la lista de la compra que vende este vendedor:
-- { { index, itemID, need, have, want (lo que falta), qty (lo que se compra para eso: en lotes
-- si el juego no vende sueltas; 0 si tienes bastante), price, batch, cost } }
function Vendor:List()
  local list = {}
  if not (GetMerchantNumItems and Ledger()) then return list end
  local needs = Needs()
  for i = 1, GetMerchantNumItems() or 0 do
    local itemID = Ledger().MerchantItemID(i)
    local n = itemID and needs[itemID]
    if n then
      local price, batch, avail, gold = Ledger().MerchantInfo(i)
      if price and price > 0 and gold and avail ~= 0 then
        batch = math.max(batch or 1, 1)
        local left = math.max(0, n.need - n.have)
        local qty = Rounded(left, batch) -- (en sus lotes si no se puede suelto)
        list[#list + 1] = { index = i, itemID = itemID, need = n.need, have = n.have, want = left, qty = qty,
          price = price, batch = batch, cost = Cost(qty, price, batch) }
        needs[itemID] = nil -- un objeto que el vendedor tiene dos veces, una sola fila
      end
    end
  end
  -- Lo que falta primero (lo más caro arriba); lo que ya tienes, al final
  table.sort(list, function(a, b)
    if (a.qty > 0) ~= (b.qty > 0) then return a.qty > 0 end
    return a.cost > b.cost
  end)
  return list
end

-- Lo que vender al vendedor: EXACTAMENTE la sección "Vender al vendedor" de la pestaña
-- Inventario (Inventory:Sections), ni más ni menos. Antes esta ventana hacía su propia
-- lista (lo de la vista Profit de las rutas y el resto "vendedor: N" de objetos que
-- la pestaña pone en la AH) y proponía cosas que la pestaña no: Discord, 2 Bolt of
-- Woolen Cloth al vendedor que la pestaña tenía en "Vender en la AH".
-- { { itemID, n, unit, value } }, lo que más da arriba
function Vendor:SellList()
  local list = {}
  if not (Ledger() and ES.Inventory) then return list end
  local ok, sec = pcall(ES.Inventory.Sections, ES.Inventory)
  for _, e in ipairs(ok and sec.vendor or {}) do
    list[#list + 1] = { itemID = e.itemID, n = e.vendorN, unit = e.vendorUnit, value = e.vendorN * e.vendorUnit }
  end
  table.sort(list, function(a, b) return a.value > b.value or (a.value == b.value and a.itemID < b.itemID) end)
  return list
end

-- Vende `entry` (de Vendor:SellList), o todo, de uno en uno con BUY_GAP (como las compras)
function Vendor:Sell(entries)
  local i = 0
  local function Next()
    i = i + 1
    local e = entries[i]
    if not e or not Ledger():MerchantOpen() then
      self.selling = nil
      self:Refresh()
      return
    end
    Ledger():SellToVendor(e.itemID, e.n)
    C_Timer.After(BUY_GAP, Next)
  end
  if self.selling then return end
  self.selling = true
  Next()
end

---------------------------------------------------------------------------
-- Cola de compras
---------------------------------------------------------------------------
function Vendor:Pending(itemID)
  local n = 0
  for _, q in ipairs(self.queue) do if q.itemID == itemID then n = n + (q.n or q.pending or 0) end end
  return n
end

local function StackSize(itemID)
  local get = (C_Item and C_Item.GetItemMaxStackCount) or nil
  local n = get and get(itemID)
  if not n and GetItemInfo then n = select(8, GetItemInfo(itemID)) end
  return math.max(n or 1, 1)
end

local function FindIndex(itemID)
  for i = 1, (GetMerchantNumItems and GetMerchantNumItems()) or 0 do
    if Ledger().MerchantItemID(i) == itemID then return i end
  end
end

-- Lo más que se puede pedir en una compra de lo que se vende de uno en uno: lo que deja el
-- vendedor (o una pila)
local function PerCall(itemID)
  local i = FindIndex(itemID)
  return math.max((i and GetMerchantItemMaxStack and GetMerchantItemMaxStack(i)) or 1, StackSize(itemID))
end

-- Pone en la cola `qty` unidades de lo que se vende de uno en uno, en compras de como
-- mucho PerCall
local function Enqueue(queue, itemID, qty)
  local perCall = PerCall(itemID)
  while qty > 0 do
    local n = math.min(qty, perCall)
    queue[#queue + 1] = { itemID = itemID, n = n, batch = 1 }
    qty = qty - n
  end
end

-- Pone en la cola lo que falta para tener `want` unidades más que `have` de lo que se vende
-- de `batch` en `batch`, cuando ya llegaron `got` (la compra de prueba). Los lotes enteros,
-- de uno en uno: BuyMerchantItem(i) sin cantidad (vale con las dos lecturas). El resto (menos
-- de un lote), suelto con BuyMerchantItem(i, resto) solo si en esta sesión se vio que el
-- juego da sueltas (Vendor.loose); si no, un lote más, como siempre. Nunca se pide con
-- cantidad un lote o más: con la lectura en lotes eso compraba de más (20 -> 100)
local function QueueBatches(queue, itemID, want, batch, have, got)
  local left = math.max(0, want - got)
  local full, rest = math.floor(left / batch), left % batch
  if rest > 0 and Vendor.loose ~= true then full, rest = full + 1, 0 end
  for _ = 1, full do queue[#queue + 1] = { itemID = itemID, n = batch, batch = batch } end
  if rest > 0 then queue[#queue + 1] = { itemID = itemID, n = rest, batch = batch, loose = true } end
  queue[#queue + 1] = { itemID = itemID, check = have + got + full * batch + rest, batch = batch }
end

function Vendor:Pump()
  local q = table.remove(self.queue, 1)
  if not q or not Ledger():MerchantOpen() then
    self.pumping = nil
    if not Ledger():MerchantOpen() then self.queue = {} end
    self:Refresh()
    return
  end
  self.pumping = true
  if q.probe then
    -- La compra de prueba (ver Vendor.loose): ¿llegó 1 o un lote? Mientras no llega, al
    -- final de la cola (lo demás de "Comprar todo" sigue)
    local got = ES:ItemCount(q.itemID) - q.probe
    if got <= 0 and (q.waits or 0) < MAX_WAITS then
      q.waits = (q.waits or 0) + 1
      self.queue[#self.queue + 1] = q
    elseif got <= 0 then
      ES:Print(string.format(L["Faltan %d de %s: el vendedor no los vendió o aún no han llegado. Si no llegan, pulsa su fila para comprar el resto."],
        q.want, ES:DataItemName(q.itemID) or q.itemID))
    else
      -- (llegó otra cosa, ni 1 ni un lote: no se sabe; el resto, en lotes)
      if got == 1 then Vendor.loose = true elseif got >= q.batch then Vendor.loose = false end
      if Vendor.loose ~= nil and ES.db then ES.db.vendorLoose = Vendor.loose end
      QueueBatches(self.queue, q.itemID, q.want, q.batch, q.probe, got)
    end
  elseif q.check then
    -- Comprobación final: NUNCA vuelve a comprar sola. Si algo no ha llegado, se
    -- espera (1 s cada vez, hasta MAX_WAITS) y, si sigue faltando, se avisa: la fila
    -- sigue diciendo lo que falta y un clic lo pide. Volver a comprar a ciegas compraba
    -- de más cuando el servidor tardaba en entregar (Discord: 14 Fine Thread -> 28);
    -- comprar de menos se ve y se arregla con un clic, comprar de más no
    local count = ES:ItemCount(q.itemID)
    local short = q.check - count
    if short > 0 and (q.waits or 0) < MAX_WAITS then
      -- (al final de la cola: mientras llega, se compra lo demás de "Comprar todo";
      -- delante, un objeto agotado retrasaba todos los siguientes)
      self.queue[#self.queue + 1] = { itemID = q.itemID, check = q.check, batch = q.batch, waits = (q.waits or 0) + 1 }
    elseif short > 0 then
      ES:Print(string.format(L["Faltan %d de %s: el vendedor no los vendió o aún no han llegado. Si no llegan, pulsa su fila para comprar el resto."],
        short, ES:DataItemName(q.itemID) or q.itemID))
    end
  else
    local i = FindIndex(q.itemID)
    -- (por lotes: sin cantidad, un lote; con cantidad, solo lo suelto: ver QueueBatches)
    if i then
      if q.batch > 1 and not q.loose then BuyMerchantItem(i) else BuyMerchantItem(i, q.n) end
    end
  end
  C_Timer.After((q.check or q.waits) and 1.0 or BUY_GAP, function() Vendor:Pump() end)
end

-- Lo que falta de verdad AHORA (`need` unidades en total): con lo que llevas en este
-- momento, no con lo de cuando se pintó la fila. Un clic sobre una fila aún sin
-- repintar (justo tras otra compra) compraba otra vez lo mismo. Con `batch`, lo que se
-- compra para eso (ver Rounded); sin él, las unidades que faltan
function Vendor.Missing(itemID, need, batch)
  local have = (ES.HaveForShopping and ES:HaveForShopping(itemID) or ES:ItemCount(itemID)) + Vendor:Pending(itemID)
  local left = math.max(0, (need or 0) - have)
  return Rounded(left, math.max(batch or 1, 1))
end

-- Compra `entry` (de Vendor:List o BuyExact): lo que falta (entry.want; si no, entry.qty),
-- en tandas de como mucho una pila o, si va por lotes, ver QueueBatches
function Vendor:Buy(entry)
  -- Ya se está comprando (p. ej. "Comprar todo" y luego un clic en su fila): no dos veces
  for _, q in ipairs(self.queue) do if q.itemID == entry.itemID then return end end
  local batch = math.max(entry.batch or 1, 1)
  local want = entry.want or entry.qty
  if entry.need then want = math.min(want, Vendor.Missing(entry.itemID, entry.need)) end
  if want <= 0 then self:Refresh() return end
  local have = ES:ItemCount(entry.itemID)
  if batch == 1 then
    Enqueue(self.queue, entry.itemID, want)
    self.queue[#self.queue + 1] = { itemID = entry.itemID, check = have + want, batch = 1 }
  elseif want % batch > 0 and Vendor.loose == nil then
    -- Sobra un resto y aún no se sabe si se vende suelto: 1 de prueba (ver Vendor.loose)
    -- y, cuando llegue, lo demás (Pump, q.probe)
    self.queue[#self.queue + 1] = { itemID = entry.itemID, n = 1, batch = batch, loose = true }
    self.queue[#self.queue + 1] = { itemID = entry.itemID, probe = have, want = want, batch = batch, pending = want - 1 }
  else
    QueueBatches(self.queue, entry.itemID, want, batch, have, 0)
  end
  if not self.pumping then self:Pump() end
end

-- Compra justo `items` ({ itemID, quantity }: lo que falta) al vendedor abierto, en sus
-- lotes. Devuelve los que compra y los que este vendedor no tiene
function Vendor:BuyExact(items)
  local bought, missing, total = {}, {}, 0
  for _, it in ipairs(items) do
    local i = FindIndex(it.itemID)
    local price, batch, avail, gold
    if i then price, batch, avail, gold = Ledger().MerchantInfo(i) end
    if i and price and price > 0 and gold and avail ~= 0 and (it.quantity or 0) > 0 then
      batch = math.max(batch or 1, 1)
      local want = it.quantity
      -- (con lo que llevas ahora: la fila del asistente puede ser de antes de otra compra)
      if it.need then want = math.min(want, Vendor.Missing(it.itemID, it.need)) end
      local qty = Rounded(want, batch)
      local cost = Cost(qty, price, batch)
      bought[#bought + 1] = want > 0 and { itemID = it.itemID, want = want, qty = qty, batch = batch, cost = cost, need = it.need } or nil
      if want > 0 then total = total + cost end
    elseif (it.quantity or 0) > 0 then
      missing[#missing + 1] = it
    end
  end
  if total > ((GetMoney and GetMoney()) or 0) then
    ES:Print(string.format(L["Comprarlo todo cuesta %s: más de lo que llevas."], ES.Money(total)))
    return {}, missing
  end
  for _, e in ipairs(bought) do self:Buy(e) end
  return bought, missing
end

function Vendor:BuyAll()
  local list = {}
  for _, e in ipairs(self:List()) do if e.qty > 0 then list[#list + 1] = e end end
  local total = 0
  for _, e in ipairs(list) do total = total + e.cost end
  if total > ((GetMoney and GetMoney()) or 0) then
    ES:Print(string.format(L["Comprarlo todo cuesta %s: más de lo que llevas."], ES.Money(total)))
    return
  end
  for _, e in ipairs(list) do self:Buy(e) end
  ES:Print(string.format(L["Comprando %d materiales de la lista de la compra por %s..."], #list, ES.Money(total)))
end

---------------------------------------------------------------------------
-- Ventana
---------------------------------------------------------------------------
local panel
local SECTION_H = 20
local SELL_ROWS = 4 -- filas reservadas para vender (ver Refresh)

-- Tooltip y clic de una fila: comprar lo que falta o vender lo que sobra
local function RowClick(self, button)
  if button == "RightButton" then
    -- Clic derecho en una fila de vender: no venderlo nunca (se deshace en Inventario)
    if self.kind == "sell" and ES.Inventory then ES.Inventory.SetNeverSell(self.entry.itemID, true) end
    return
  end
  if self.kind == "buy" and self.entry.qty > 0 then Vendor:Buy(self.entry)
  elseif self.kind == "sell" then Vendor:Sell({ self.entry }) end
end

local function RowEnter(self)
  if not self.entry then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.entry.itemID) end
  GameTooltip:AddLine(" ")
  if self.kind == "sell" then
    GameTooltip:AddLine(string.format(L["Clic: vender %d por %s."], self.entry.n, ES.Money(self.entry.value)), 0.5, 0.8, 1)
    GameTooltip:AddLine(L["Clic derecho: no venderlo nunca (se deshace en la pestaña Inventario)."], 0.6, 0.6, 0.6, true)
  elseif self.entry.qty > 0 then
    GameTooltip:AddLine(string.format(L["Clic: comprar %d por %s."], self.entry.qty, ES.Money(self.entry.cost)), 0.5, 0.8, 1)
  else
    GameTooltip:AddLine(L["Ya tienes lo que te hace falta para la ruta."], 0.4, 1, 0.4)
  end
  GameTooltip:Show()
end

local function CreatePanel()
  local f = CreateFrame("Frame", "CraftersJournalVendorPanel", MerchantFrame or UIParent, "BackdropTemplate")
  f:SetWidth(WIDTH)
  -- Paleta común: el fondo de Subir profesiones (antes, el fondo oscuro de diálogo)
  f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  local G = ES.UI.BROWN.group
  f:SetBackdropColor(G[1], G[2], G[3], 0.99)
  f:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10)
  ES:OptionsGear(f, nil, "noVendorWindow") -- (menú para quitar esta ventana)
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.sub:SetWidth(WIDTH - 24)
  f.sub:SetJustifyH("LEFT")
  -- Encabezado de la sección de vender (se coloca al pintar, tras las filas de comprar)
  f.sellHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.rows = {}
  for i = 1, MAX_ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(WIDTH - 16, ROW_H)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.25, 0.1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 2, 0)
    -- Precio arriba a la derecha, en la línea del nombre: el nombre acaba antes de
    -- él y "Tienes 0/163 · compras 165 × 4c · en lotes de 5" tiene todo el ancho
    -- (antes el precio iba centrado y ese texto se metía debajo)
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
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = row
  end
  f.buyAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.buyAll:SetSize(WIDTH - 24, 24)
  -- Comprar todo y Vender todo preguntan antes (ES:Confirm, UI.lua; se quita con su
  -- casilla o en /cj opciones, categoría Vendedor)
  f.buyAll:SetScript("OnClick", function()
    local n, total = 0, 0
    for _, e in ipairs(Vendor:List()) do if e.qty > 0 then n, total = n + 1, total + e.cost end end
    if n == 0 then return end
    ES:Confirm({ key = "noBulkConfirm", title = L["Comprar todo"],
      text = string.format(L["¿Comprar %d materiales de la lista de compra por %s?"], n, ES.Money(total)),
      closeOn = "MERCHANT_CLOSED", onYes = function() Vendor:BuyAll() end })
  end)
  f.sellAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.sellAll:SetSize(WIDTH - 24, 24)
  f.sellAll:SetScript("OnClick", function()
    local list = Vendor:SellList()
    if #list == 0 then return end
    local total = 0
    for _, e in ipairs(list) do total = total + e.value end
    ES:Confirm({ key = "noBulkConfirm", title = L["Vender todo"],
      text = string.format(L["¿Vender %d objetos al vendedor por %s?"], #list, ES.Money(total)),
      closeOn = "MERCHANT_CLOSED",
      onYes = function()
        ES:Print(string.format(L["Vendiendo %d objetos por %s..."], #list, ES.Money(total)))
        Vendor:Sell(list)
      end })
  end)
  -- Qué vende y cómo quitar la ventana (a quien le parece arriesgado tener el botón)
  f.sellAll:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Vender todo"])
    GameTooltip:AddLine(L["Vende todo lo de esta lista: lo de tus bolsas que el vendedor compra, salvo lo que necesitan tus rutas empezadas, las herramientas, tu equipo (si lo activas en las opciones) y lo que marques con clic derecho (no venderlo nunca). Mira la lista antes de pulsar."], 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(L["Para que esta ventana no salga: su engranaje, o las opciones del addon (engranaje de la ventana principal o /cj opciones)."], 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  f.sellAll:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f:Hide()
  return f
end

local function Icon(row, itemID, grey)
  local _, _, texture = ES:GetItemData(itemID)
  row.icon:SetTexture(texture or (GetItemIcon and GetItemIcon(itemID)) or 134400)
  row.icon:SetDesaturated(grey)
end

-- Nombre con el color de su calidad (verde, azul...), como en la bolsa
local function Label(itemID)
  return (ES.UI.ItemLabel(itemID, "#" .. itemID))
end
Vendor.Label = Label -- (también la ventana junto a la AH, AuctionSellUI)

-- Precio nuevo en el vendedor abierto: el sitio de compra de la ruta puede cambiar
-- (Planner.BuySource) y se repinta donde se ve
local function NotePrices()
  if not Ledger().NoteVendorPrices() then return end
  if ES.Assistant then ES.Assistant.Refresh() end
  if ES.RenderShopping then ES:RenderShopping() end
  for _, page in ipairs(ES.professionPages or {}) do
    if page:IsVisible() and page.plan and ES:RouteLock(page.profKey) then ES:RenderPlan(page) end
  end
end

function Vendor:Refresh()
  NotePrices()
  -- (desactivada en las opciones: Options.lua)
  if not (MerchantFrame and MerchantFrame:IsShown()) or not ES:VendorWindowOn() then
    if panel then panel:Hide() end
    return
  end
  local list, sell = self:List(), self:SellList()
  if #list == 0 and #sell == 0 and not self.pumping and not self.selling then
    if panel then panel:Hide() end
    return
  end
  panel = panel or CreatePanel()
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 4, 0)
  panel.title:SetText("Crafter's Journal")
  local total, missing = 0, 0
  for _, e in ipairs(list) do
    total = total + e.cost
    if e.qty > 0 then missing = missing + 1 end
  end
  panel.sub:SetText(self.pumping and L["Comprando…"] or self.selling and L["Vendiendo…"]
    or #list == 0 and L["Para vender al vendedor, de tus bolsas:"]
    or missing > 0 and L["De tu lista de la compra, este vendedor tiene:"]
    or L["Ya tienes todo lo que te hace falta de este vendedor."])
  -- Filas: lo que comprar y, debajo, lo que vender (entre las dos, como mucho MAX_ROWS).
  -- Empiezan bajo el título y el subtítulo según lo que midan (en dos líneas, el
  -- subtítulo se montaba encima de la primera fila)
  local function H(fs) return math.min(tonumber(fs:GetStringHeight()) or 12, 40) end
  local y = -(10 + H(panel.title) + 3 + H(panel.sub) + 8)
  -- (con algo que vender, al menos SELL_ROWS filas para ello: una lista de compra
  -- larga no tapa la sección de vender ni su botón)
  local shownBuy = math.min(#list, MAX_ROWS - math.min(#sell, SELL_ROWS))
  local shownSell = math.min(#sell, MAX_ROWS - shownBuy)
  local r = 0
  for i = 1, shownBuy do
    r = r + 1
    local row, e = panel.rows[r], list[i]
    row.kind, row.entry = "buy", e
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 8, y)
    y = y - ROW_H
    Icon(row, e.itemID, e.qty == 0)
    local label = Label(e.itemID)
    if e.qty > 0 then
      row.name:SetText(label)
      row.qty:SetText(string.format(L["Tienes %d/%d · compras %d × %s"], math.min(e.have, e.need), e.need, e.qty,
        ES.Money(e.price / e.batch))
        -- Vende de N en N: puede comprar algo más de lo que falta (que se sepa por qué)
        .. (e.batch > 1 and e.qty > e.need - e.have and (ES.SEP .. string.format(L["en lotes de %d"], e.batch)) or ""))
      row.cost:SetText(ES.Money(e.cost))
    else
      -- Ya lo tienes: se ve, en gris, para que sepas que este vendedor también lo vende
      row.name:SetText("|cff9d9d9d" .. label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r")
      row.qty:SetText("|cff40ff40" .. string.format(L["Tienes %d/%d"], e.have, e.need) .. "|r")
      row.cost:SetText("")
    end
    ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
    row:Show()
  end
  panel.buyAll:ClearAllPoints()
  panel.buyAll:SetShown(shownBuy > 0)
  if shownBuy > 0 then
    panel.buyAll:SetPoint("TOP", panel, "TOP", 0, y - 6)
    y = y - 34
    panel.buyAll:SetText(missing > 0 and string.format(L["Comprar todo (%s)"], ES.Money(total)) or L["Nada que comprar"])
    panel.buyAll:SetEnabled(missing > 0 and not self.pumping)
  end
  local sellTotal = 0
  for _, e in ipairs(sell) do sellTotal = sellTotal + e.value end
  panel.sellHeader:SetShown(shownSell > 0 and shownBuy > 0)
  if shownSell > 0 and shownBuy > 0 then
    panel.sellHeader:ClearAllPoints()
    panel.sellHeader:SetPoint("TOPLEFT", 12, y - 4)
    panel.sellHeader:SetText(L["Vender al vendedor"])
    y = y - SECTION_H - 4
  end
  -- Debajo de lo que vender, a la vista (no solo en el tooltip): el clic derecho existe
  panel.sellHint = panel.sellHint or panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  panel.sellHint:SetShown(shownSell > 0)
  for i = 1, shownSell do
    r = r + 1
    local row, e = panel.rows[r], sell[i]
    row.kind, row.entry = "sell", e
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 8, y)
    y = y - ROW_H
    Icon(row, e.itemID, false)
    row.name:SetText(Label(e.itemID))
    row.qty:SetText(string.format(L["Vendes %d × %s"], e.n, ES.Money(e.unit)))
    row.cost:SetText("|cff40ff40+" .. ES.Money(e.value) .. "|r")
    ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
    row:Show()
  end
  for k = r + 1, MAX_ROWS do
    panel.rows[k].entry, panel.rows[k].kind = nil, nil
    panel.rows[k]:Hide()
  end
  panel.sellAll:ClearAllPoints()
  panel.sellAll:SetShown(shownSell > 0)
  if shownSell > 0 then
    panel.sellHint:ClearAllPoints()
    panel.sellHint:SetPoint("TOPLEFT", 12, y - 2)
    panel.sellHint:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
    panel.sellHint:SetJustifyH("LEFT")
    panel.sellHint:SetText(L["Clic derecho en una fila: no venderlo nunca."])
    y = y - 16
    panel.sellAll:SetPoint("TOP", panel, "TOP", 0, y - 6)
    y = y - 34
    -- (con más de las que caben, el botón dice cuántas vende: también las que no se ven)
    panel.sellAll:SetText(#sell > shownSell and string.format(L["Vender las %d (%s)"], #sell, ES.Money(sellTotal))
      or string.format(L["Vender todo (%s)"], ES.Money(sellTotal)))
    panel.sellAll:SetEnabled(not self.selling)
  end
  panel:SetHeight(-y + 10)
  panel:Show()
  ES:WindowTip("vendor") -- (la primera vez: se puede quitar en /cj opciones)
end

do
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do
    ES.SafeRegister(f, e)
  end
  local queued, refreshQueued = false, false
  local function Later(delay)
    C_Timer.After(delay, function()
      if MerchantFrame and MerchantFrame:IsShown() then Vendor:Refresh() end
    end)
  end
  f:SetScript("OnEvent", function(_, event)
    if not ES.db then return end
    if event == "MERCHANT_CLOSED" then
      Vendor.queue, Vendor.pumping, Vendor.selling = {}, nil, nil
      if panel then panel:Hide() end
    elseif event == "MERCHANT_SHOW" then
      -- Puede llegar antes de que el juego enseñe la ventana del vendedor (depende del
      -- orden de los addons): entonces no se miraba nada y la ventana no salía hasta
      -- que un cambio en el vendedor (vender algo a mano) la refrescaba. Se mira justo
      -- después y otra vez más tarde (el juego aún puede no saber qué vende)
      Later(0) Later(0.4) Later(1.5)
    elseif MerchantFrame and MerchantFrame:IsShown() then
      if event == "GET_ITEM_INFO_RECEIVED" then
        -- Llegan los objetos del vendedor que el juego aún no tenía: una vez, agrupado
        if not queued then
          queued = true
          C_Timer.After(0.3, function() queued = false if MerchantFrame:IsShown() then Vendor:Refresh() end end)
        end
        return
      end
      -- Cada venta o compra trae MERCHANT_UPDATE y BAG_UPDATE_DELAYED, y cada repintado
      -- repasa todas tus bolsas (Inventory:List, con precios y rutas): uno para los dos
      if not refreshQueued then
        refreshQueued = true
        C_Timer.After(0.1, function()
          refreshQueued = false
          if MerchantFrame:IsShown() then Vendor:Refresh() end
        end)
      end
    end
  end)
end
