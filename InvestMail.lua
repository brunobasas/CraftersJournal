local _, ES = ...

---------------------------------------------------------------------------
-- Ventas de la AH cobradas en el correo -> cartera de Inversiones (change
-- invest-mail-sales). Al cobrar el oro de un correo de venta (a mano, con «Abrir todo»
-- o con otro addon de correo: todos llaman a TakeInboxMoney o AutoLootMailItem) se lee
-- su factura (GetInboxInvoiceInfo): objeto, unidades, total y comisión. Si el objeto
-- tiene una inversión abierta (unidades > 0 en la cartera de la cuenta), la venta se
-- guarda aquí y, al acabar de cobrar, sale UNA ventana con una línea por objeto
-- (InvestUI.lua, ES.OpenInvestMailSales) para apuntarlas tras confirmar. Lo que no
-- está en la cartera no se apunta ni se pregunta.
--
-- Las unidades salen de la factura (count). Si el juego no las da, de lo que anunciaste
-- en la AH (las «pistas»: objeto y precio por unidad de cada anuncio de un objeto de la
-- cartera); si tampoco, la línea sale sin cantidad y la escribes.
-- Si la factura no se lee, el asunto del correo (AUCTION_SOLD_MAIL_SUBJECT) da el
-- objeto y el dinero del correo hace de total, sin comisión.
-- Opción: ES.db.noInvestMailSales (Options.lua) lo apaga.
---------------------------------------------------------------------------
local InvestMail = {}
ES.InvestMail = InvestMail

InvestMail.WAIT = 1.5         -- s sin ventas nuevas antes de abrir la ventana
InvestMail.HINT_TTL = 48 * 3600 -- una pista de anuncio vale 48 h (la subasta más larga)
InvestMail.HINT_MAX = 200

-- Ventas sin resolver, por objeto: { [itemID] = línea }, y el orden en que llegaron.
-- línea = { itemID, name, n (nil si alguna venta no la sabe), bid (total bruto),
--           cut (comisión), sales (cuántas ventas), unknown (alguna sin unidades),
--           qtyText?, totalText?, off? (lo que se cambió en la ventana) }
local pending, order = {}, {}
InvestMail.pending, InvestMail.order = pending, order -- (pruebas)

-- Se guardan en ES.db.investMail[clave de la AH] = { línea, ... } (link-batch-invest): recargando antes de
-- contestar se perdían, y la cartera se quedaba con lo que ya habías vendido
local loaded, leaving -- (la clave ya leída; saliendo del juego: lo guardado no se toca)
local function HouseKey()
  local key = ES.db and ES.RealmKey and ES:RealmKey()
  if type(key) == "string" and not (ES.Keys and ES.Keys.IsPending and ES.Keys.IsPending(key)) then return key end
end
local function Persist()
  local key = HouseKey()
  if not key or loaded ~= key or leaving then return end
  local list = {}
  for _, id in ipairs(order) do list[#list + 1] = pending[id] end
  if type(ES.db.investMail) ~= "table" then
    if not list[1] then return end
    ES.db.investMail = {}
  end
  ES.db.investMail[key] = list[1] and list or nil
  if not next(ES.db.investMail) then ES.db.investMail = nil end
end

local function Amount(x) return type(x) == "number" and x >= 0 and x < 1e12 end
-- Lee lo guardado (una vez por sesión) y lo suma a lo que haya. true si trajo algo
function InvestMail.Restore()
  local key = HouseKey()
  if not key or loaded == key then return false end
  loaded = key
  local saved = type(ES.db.investMail) == "table" and ES.db.investMail[key]
  local any = false
  for _, s in ipairs(type(saved) == "table" and saved or {}) do
    if type(s) == "table" and type(s.itemID) == "number" and Amount(s.n) and Amount(s.bid) and Amount(s.cut) and Amount(s.sales) then
      local line = pending[s.itemID]
      if line then
        line.n, line.bid, line.cut, line.sales = line.n + s.n, line.bid + s.bid, line.cut + s.cut, line.sales + s.sales
        line.unknown, line.noInvoice = line.unknown or s.unknown, line.noInvoice or s.noInvoice
      else
        pending[s.itemID] = s
        order[#order + 1] = s.itemID
      end
      any = true
    end
  end
  Persist()
  return any
end
-- Olvida lo de la sesión sin tocar lo guardado, como al recargar (pruebas)
function InvestMail.Forget()
  for k in pairs(pending) do pending[k] = nil end
  for i = #order, 1, -1 do order[i] = nil end
  loaded, leaving = nil, nil
end

-- Cada correo de la subasta, una vez (gold-details, 27-12: una venta de 28g y una compra de 45 telas
-- salieron dobles). Un addon puede cobrar dos veces el mismo antes de que el servidor lo borre, y una
-- compra puede llegar en varios correos, cada uno con la factura entera. Tope: las unidades que se han
-- visto a la vez en el buzón con la misma clave y la misma hora. read(i) devuelve la clave del correo i,
-- sus unidades, los días que le quedan y cuándo llegó (o nil). Devuelve una función(índice, unidades):
-- cuántas quedan por apuntar
local SAME_MAIL = 3 -- s entre correos de la misma venta o compra
function InvestMail.Once(read)
  local seen, last = {}, 0
  return function(index, units)
    local count = GetInboxNumItems and tonumber((GetInboxNumItems())) or 0
    if count > last then seen = {} end -- (llegaron más: los cobrados ya no están)
    last = count
    local key, _, left, t = read(index)
    if not key then return 0 end
    local function Same(l, at) return l == left or math.abs(at - t) <= SAME_MAIL end
    local present = 0
    for i = 1, math.max(count, index) do
      local k, n, l, at = read(i)
      if k == key and Same(l, at) then present = present + n end
    end
    local e
    for _, x in ipairs(seen[key] or {}) do if Same(x.left, x.t) then e = x end end
    if not e then
      e = { left = left, t = t, total = units, got = 0 }
      seen[key] = seen[key] or {}
      table.insert(seen[key], e)
    end
    e.total = math.max(e.total, present)
    local n = math.max(0, math.min(units, e.total - e.got))
    e.got = e.got + n
    return n
  end
end
local once -- (de OnTake: por correo de venta)

function InvestMail.Enabled()
  return ES.db ~= nil and not ES.db.noInvestMailSales
end

-- Unidades de una inversión abierta de itemID (> 0 y sin ventas de más), o nil
function InvestMail.OpenUnits(itemID)
  if type(itemID) ~= "number" then return nil end
  local e = ES.Invest.Book()[itemID]
  if type(e) ~= "table" or type(e.moves) ~= "table" then return nil end
  local r = ES.Invest.Compute(e.moves)
  if r.broken or r.units <= 0 then return nil end
  return r.units
end

-- El objeto del asunto «Subasta completada: Gromsblood (20)» (en el idioma del cliente):
-- nombre y unidades (si las lleva), o nil
local function Escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
function InvestMail.ParseSoldSubject(subject)
  local fmt = type(AUCTION_SOLD_MAIL_SUBJECT) == "string" and AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s"
  if type(subject) ~= "string" or not fmt:find("%s", 1, true) then return nil end
  local a, b = fmt:find("%s", 1, true)
  local pattern = "^" .. Escape(fmt:sub(1, a - 1)) .. "(.+)" .. Escape(fmt:sub(b + 1)) .. "$"
  local what = subject:match(pattern)
  if not what then return nil end
  local name, count = what:match("^(.-)%s*%((%d+)%)$")
  if name and name ~= "" then return name, tonumber(count) end
  return what
end

-- La venta cobrable del correo `index`: { name, n?, bid, cut, money, key }, o nil si no
-- es una venta con dinero (venta pendiente, compra, otro correo)
function InvestMail.ReadSale(index)
  if not GetInboxHeaderInfo then return nil end
  local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
  money = tonumber(money) or 0
  if money <= 0 then return nil end
  local sale
  if GetInboxInvoiceInfo then
    local invoiceType, itemName, _, bid, _, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
    bid = tonumber(bid) or 0
    if invoiceType == "seller" and type(itemName) == "string" and itemName ~= "" and bid > 0 then
      count = tonumber(count)
      sale = { name = itemName, n = count and count > 0 and count or nil, bid = bid,
        cut = math.max(0, tonumber(consignment) or 0), deposit = tonumber(deposit) or 0 }
    elseif invoiceType then
      return nil -- (una factura que no es de venta cobrable: compra, venta pendiente)
    end
  end
  if not sale then
    -- Sin factura: el asunto dice qué se vendió y el dinero del correo hace de total
    local name, count = InvestMail.ParseSoldSubject(subject)
    if not name then return nil end
    sale = { name = name, n = count, bid = money, cut = 0, noInvoice = true }
  end
  sale.money = money
  sale.t = ES.Sales and ES.Sales.MailTime and ES.Sales.MailTime(daysLeft) or time()
  sale.left = daysLeft
  sale.key = table.concat({ tostring(subject), money, sale.bid, sale.cut }, "|")
  return sale
end

---------------------------------------------------------------------------
-- Pistas de anuncio: lo que se anuncia en la AH de un objeto de la cartera (precio por
-- unidad y cuántas). Por si la factura no trae las unidades: bid / precio
---------------------------------------------------------------------------
local function Hints()
  ES.db.investPostHints = type(ES.db.investPostHints) == "table" and ES.db.investPostHints or {}
  return ES.db.investPostHints
end

function InvestMail.AddHint(itemID, n, unit)
  n, unit = tonumber(n), tonumber(unit)
  if not ES.db or not n or not unit or n <= 0 or unit <= 0 or not InvestMail.OpenUnits(itemID) then return end
  local list, now = Hints(), time()
  for i = #list, 1, -1 do
    if now - (list[i].t or 0) > InvestMail.HINT_TTL then table.remove(list, i) end
  end
  list[#list + 1] = { item = itemID, n = n, unit = math.floor(unit + 0.5), t = now }
  while #list > InvestMail.HINT_MAX do table.remove(list, 1) end
end

-- Unidades de una venta de `bid` cobre de itemID según los anuncios: la pista más
-- reciente cuyo precio por unidad divide el total y llega a esas unidades, o nil
function InvestMail.FromHints(itemID, bid)
  if not ES.db or not bid or bid <= 0 then return nil end
  local list, now = Hints(), time()
  for i = #list, 1, -1 do
    local h = list[i]
    if h.item == itemID and now - (h.t or 0) <= InvestMail.HINT_TTL and h.unit > 0 then
      local n = bid / h.unit
      if n == math.floor(n) and n >= 1 and n <= h.n then return n end
    end
  end
end

-- Los anuncios (del addon o de otro: todos pasan por C_AuctionHouse)
local function HintFromPost(location, quantity, unit)
  if not (InvestMail.Enabled() and location and C_Item and C_Item.GetItemID) then return end
  local ok, itemID = pcall(C_Item.GetItemID, location)
  if ok and itemID then InvestMail.AddHint(itemID, quantity, unit) end
end

---------------------------------------------------------------------------
-- Al cobrar
---------------------------------------------------------------------------
local timerGen = 0

local function Schedule()
  timerGen = timerGen + 1
  local gen = timerGen
  if C_Timer and C_Timer.After then
    C_Timer.After(InvestMail.WAIT, function()
      if gen == timerGen then InvestMail.Flush() end
    end)
  else
    InvestMail.Flush()
  end
end

-- Suma una venta a la línea de su objeto
function InvestMail.Queue(itemID, sale)
  InvestMail.Restore()
  local line = pending[itemID]
  if not line then
    line = { itemID = itemID, name = sale.name, n = 0, bid = 0, cut = 0, sales = 0 }
    pending[itemID] = line
    order[#order + 1] = itemID
  end
  line.sales = line.sales + 1
  line.bid = line.bid + sale.bid
  line.cut = line.cut + (sale.cut or 0)
  if sale.n then line.n = line.n + sale.n else line.unknown = true end
  if sale.noInvoice then line.noInvoice = true end
  -- (lo escrito en la ventana se rehace con los números nuevos)
  line.qtyText, line.totalText = nil, nil
  Persist()
  Schedule()
  return line
end

-- Se cobró el correo `index`: si es la venta de algo con inversión abierta, a la cola
function InvestMail.OnTake(index)
  if not InvestMail.Enabled() or type(index) ~= "number" then return end
  local ok, sale = pcall(InvestMail.ReadSale, index)
  if not ok or not sale then return end
  once = once or InvestMail.Once(function(i)
    local read, s = pcall(InvestMail.ReadSale, i)
    if read and s then return s.key, 1, s.left, s.t end
  end)
  if once(index, 1) == 0 then return end
  local itemID = ES.Ledger.ItemIDByName(sale.name)
  if not itemID then
    ES.Ledger.Log("Inversiones: venta del correo sin reconocer el objeto: " .. tostring(sale.name))
    return
  end
  if not InvestMail.OpenUnits(itemID) then return end
  if not sale.n then sale.n = InvestMail.FromHints(itemID, sale.bid) end
  -- (link-earn-gold) Las de un lote de Ganar dinero cuentan allí: aquí, solo las demás
  local n = sale.n
  if n and ES.Earn and ES.Earn.TallyPeek then
    local rest = math.floor(n - ES.Earn.TallyPeek(itemID, n, sale.t) + 1e-6)
    if rest <= 0 then return end
    if rest < n then sale.n, sale.bid, sale.cut = rest, math.floor(sale.bid * rest / n + 0.5), math.floor(sale.cut * rest / n + 0.5) end
  end
  InvestMail.Queue(itemID, sale)
end

-- Lo que se propone apuntar de una línea: n (nil si no se sabe), total y comisión, y
-- `over` (las vendidas, si son más de las que hay en la cartera)
function InvestMail.Proposal(line)
  local have = InvestMail.OpenUnits(line.itemID) or 0
  local n = not line.unknown and line.n > 0 and line.n or nil
  if n and n > have and have > 0 then
    local share = have / n
    return have, math.floor(line.bid * share + 0.5), math.floor(line.cut * share + 0.5), n, have
  end
  return n, line.bid, line.cut, nil, have
end

-- Las líneas que siguen teniendo inversión abierta, en orden
function InvestMail.Lines()
  local out, gone = {}, false
  for i = #order, 1, -1 do
    local id = order[i]
    if not pending[id] or not InvestMail.OpenUnits(id) then
      pending[id], gone = nil, true
      table.remove(order, i)
    end
  end
  if gone then Persist() end
  for _, id in ipairs(order) do out[#out + 1] = pending[id] end
  return out
end

-- Quita una línea (apuntada o descartada)
function InvestMail.Resolve(itemID)
  pending[itemID] = nil
  for i = #order, 1, -1 do
    if order[i] == itemID then table.remove(order, i) end
  end
  Persist()
end

function InvestMail.Clear()
  for k in pairs(pending) do pending[k] = nil end
  for i = #order, 1, -1 do order[i] = nil end
  Persist()
end

-- Apunta una línea con lo escrito: n y total en cobre. La comisión, la de la factura en
-- proporción al total. Devuelve lo de Invest:Add
function InvestMail.Save(line, n, total)
  local cut = line.bid > 0 and line.cut * total / line.bid or 0
  local ok, why, have = ES.Invest:Add(line.itemID, "sell", n, total, true, { cut = cut, mail = true })
  if ok then InvestMail.Resolve(line.itemID) end
  return ok, why, have
end

-- Abre la ventana (no en combate: al acabar)
local waitCombat
function InvestMail.Flush()
  if #InvestMail.Lines() == 0 then return end
  if InCombatLockdown and InCombatLockdown() then
    if not waitCombat then
      waitCombat = CreateFrame("Frame")
      waitCombat:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        InvestMail.Flush()
      end)
    end
    waitCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
    return
  end
  if ES.OpenInvestMailSales then ES.OpenInvestMailSales() end
end

-- Los ganchos (una vez: hooksecurefunc no se quita; con la opción apagada no hacen nada)
function InvestMail.Install()
  if InvestMail.hooked or not hooksecurefunc then return end
  InvestMail.hooked = true
  if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(index) InvestMail.OnTake(index) end) end
  if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(index) InvestMail.OnTake(index) end) end
  local AH = C_AuctionHouse
  if AH and AH.PostItem then
    hooksecurefunc(AH, "PostItem", function(location, _, quantity, bid, buyout)
      HintFromPost(location, quantity, buyout or bid)
    end)
  end
  if AH and AH.PostCommodity then
    hooksecurefunc(AH, "PostCommodity", function(location, _, quantity, unitPrice)
      HintFromPost(location, quantity, unitPrice)
    end)
  end
end
InvestMail.Install()

-- Al entrar, la ventana con las que se quedaron sin contestar (con un poco de margen tras la carga)
InvestMail.LOGIN_WAIT = 5
function InvestMail.OnLogin()
  if not InvestMail.Enabled() or not InvestMail.Restore() then return end
  if C_Timer and C_Timer.After then C_Timer.After(InvestMail.LOGIN_WAIT, InvestMail.Flush) else InvestMail.Flush() end
end
do
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_ENTERING_WORLD")
  f:RegisterEvent("PLAYER_LOGOUT")
  f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGOUT" then leaving = true else InvestMail.OnLogin() end
  end)
end
