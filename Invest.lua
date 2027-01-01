local _, ES = ...

---------------------------------------------------------------------------
-- Cartera de inversiones (pestaña Inversiones, InvestUI.lua): las compras y ventas
-- que apuntas a mano, y lo que salen con el precio de Auctionator (PriceHistory.lua).
--
-- Solo se guardan los movimientos; todo lo demás se calcula al leerlos (borrar uno
-- equivocado deja los números bien sin más). Método del precio medio: vender no
-- cambia la media de lo que queda; lo vendido cuenta como beneficio realizado, neto
-- de la comisión de la AH.
--
-- La cartera es de la CUENTA: la comparten todos tus personajes (a diferencia de las
-- rutas de las profesiones, que son de cada uno). Va por ruleset y bando, como la AH
-- (ES:RealmKey, Keys.lua).
-- ES.db.invest = { account = { [RealmKey] = cartera } }
-- (una versión de desarrollo tuvo también carteras por personaje, invest.chars: no se
-- leen)
-- cartera = { [itemID] = { moves = { { t, kind = "buy"|"sell", n, unit, total?, cut?, mail? }, ... } } }
--   unit: cobre por unidad; total: el total escrito (si se escribió así), que manda
--   cut (solo ventas): la comisión que cobró la AH, en cobre, si se sabe (las ventas
--     apuntadas desde el correo la traen de la factura: InvestMail.lua); sin ella, el 5 %
--     (Invest.AH_CUT). Una versión anterior del addon no la lee y aplica el 5 %
--   mail (solo ventas): apuntada desde el correo (para decirlo en su tooltip)
-- Fabricar con materiales de la cartera (Invest:Craft) apunta dos tipos más, enlazados
-- por el mismo id `craft` (se borran juntos y no se editan):
--   en cada material que se gasta: { t, kind = "use", n, unit, craft, into }: sale a la
--     media del momento, como una venta pero sin cobrar nada ni comisión (unit: esa
--     media, para enseñarla; into: el producto)
--   en el producto: { t, kind = "craft", n, unit, total, craft, from = { { item, n, unit,
--     src } } }: una compra con lo que costaron los materiales, fijado al fabricar.
--     src: "book" (de la cartera, a su media), "vendor", "paid" (lo que pagaste en la AH), "ah", "zero" o "manual"
--   A camp station, when it was ticked, is saved like any other material (1 unit, in
--   `from` and, if taken from the portfolio, with its "use"): readers don't tell it apart
-- (Una versión anterior del addon lee "use" como una compra: sin errores, con unidades
-- de más en el material hasta que se actualice)
---------------------------------------------------------------------------
local Invest = {}
ES.Invest = Invest

Invest.AH_CUT = 0.05 -- comisión de la AH de tu facción al vender

-- Icono de la pestaña: la bolsa de oro con gráfica si el cliente la trae (es de
-- Cataclysm: puede no estar en Forever); si no, la caja con cerradura
local CASHFLOW = "Interface\\Icons\\Achievement_GuildPerk_CashFlow"
local function HasFile(path)
  if not GetFileIDFromPath then return false end
  local ok, id = pcall(GetFileIDFromPath, path)
  return ok and id ~= nil
end
Invest.ICON = HasFile(CASHFLOW) and CASHFLOW or "Interface\\Icons\\INV_Ingot_03"

local function Table(t, k)
  if type(t[k]) ~= "table" then t[k] = {} end
  return t[k]
end

-- La cartera de la cuenta para este reino y facción
function Invest.Book()
  return Table(Table(Table(ES.db, "invest"), "account"), ES:RealmKey())
end

-- Cantidad escrita: entero mayor que 0, o nil
function Invest.ParseQty(text)
  local n = tonumber(strtrim(tostring(text or "")))
  if n and n > 0 and n == math.floor(n) and n < 1e7 then return n end
end

-- Cobre por unidad de una línea (unit, o total / n si se escribió el total)
local function Amount(m) return m.total or m.n * m.unit end

-- La comisión de la AH de una venta: la de la factura si se guardó (cut), si no, el 5 %
function Invest.SellCut(m)
  local cut = tonumber(m.cut)
  if cut and cut >= 0 then return cut end
  return Amount(m) * Invest.AH_CUT
end
-- Lo que cobraste de una venta (neto de la comisión)
function Invest.SellNet(m) return Amount(m) - Invest.SellCut(m) end

-- Lo que sale de unos movimientos con un precio de ahora (o sin él):
--   units, cost (de lo que tienes), avg, realized (neto de la comisión), sold, bought,
--   closed (vendido todo), broken (una venta de más unidades de las que había),
--   farmed (lo que tienes costó 0: apuntado a precio 0),
--   used (lo gastado al fabricar), into (el último producto en que se convirtió) y
--   intoMany (en más de uno),
--   y con precio: price, value, cut, net, latent, latentPct, changePct
function Invest.Compute(moves, price)
  local units, cost, realized, sold, bought, used = 0, 0, 0, 0, 0, 0
  local broken = false
  local into, intoMany
  for _, m in ipairs(moves or {}) do
    local amount = Amount(m)
    if m.kind == "sell" or m.kind == "use" then
      if m.n > units then
        broken = true
      else
        local avg = cost / units
        if m.kind == "sell" then
          realized = realized + amount - Invest.SellCut(m) - m.n * avg
          sold = sold + m.n
        else
          -- (gastado al fabricar: su coste pasa al producto, no se gana ni se pierde)
          used = used + m.n
          if into and m.into ~= into then intoMany = true end
          into = m.into
        end
        cost = cost - m.n * avg
        units = units - m.n
        if units == 0 then cost = 0 end -- (sin restos de redondeo)
      end
    else
      cost = cost + amount
      units = units + m.n
      bought = bought + m.n
    end
  end
  local r = { units = units, cost = cost, realized = realized, sold = sold, bought = bought,
    avg = units > 0 and cost / units or nil, broken = broken,
    closed = not broken and units == 0 and bought > 0,
    used = used, into = into, intoMany = intoMany or nil }
  -- Lo que tienes no te costó nada (apuntado a precio 0: farmeado): sin % desde tu media
  r.farmed = not broken and units > 0 and cost < 0.5 or nil
  if price and units > 0 and not broken then
    r.price = price
    r.value = units * price
    r.cut = r.value * Invest.AH_CUT
    r.net = r.value - r.cut
    r.latent = r.net - cost
    r.latentPct = cost > 0 and r.latent / cost or nil
    r.changePct = r.avg and r.avg > 0 and (price / r.avg - 1) or nil
  end
  return r
end

-- Un movimiento nuevo con lo escrito, o nil y por qué ("qty", "price")
local function MakeMove(kind, n, price, isTotal, t)
  n = Invest.ParseQty(n)
  if not n then return nil, "qty" end
  price = tonumber(price)
  if not price or price < 0 or price ~= price or price == math.huge then return nil, "price" end
  local move = { t = t or time(), kind = kind == "sell" and "sell" or "buy", n = n }
  if isTotal then
    move.total = math.floor(price + 0.5)
    move.unit = math.floor(price / n + 0.5)
  else
    move.unit = math.floor(price + 0.5)
  end
  return move
end

-- Apunta una compra o venta. price: cobre (por unidad, o el total si isTotal).
-- extra (solo ventas): { cut = comisión real en cobre, mail = true } (InvestMail.lua)
-- Devuelve true, o false y por qué: "qty", "price", "units" (venta de más; y cuántas hay)
function Invest:Add(itemID, kind, n, price, isTotal, extra)
  if type(itemID) ~= "number" then return false, "item" end
  local move, why = MakeMove(kind, n, price, isTotal)
  if not move then return false, why end
  if move.kind == "sell" and type(extra) == "table" then
    local cut = tonumber(extra.cut)
    if cut and cut >= 0 and cut == cut and cut ~= math.huge then move.cut = math.floor(cut + 0.5) end
    if extra.mail then move.mail = true end
  end
  local book = Invest.Book()
  local entry = book[itemID]
  if move.kind == "sell" then
    local have = entry and Invest.Compute(entry.moves).units or 0
    if move.n > have then return false, "units", have end
  end
  entry = entry or { moves = {} }
  book[itemID] = entry
  if type(entry.moves) ~= "table" then entry.moves = {} end
  entry.moves[#entry.moves + 1] = move
  Invest.Dirty()
  return true
end

-- En el chat, lo que se ha apuntado solo: una línea por objeto al acabar de recoger («Abrir todo» trae muchos)
Invest.SAY_WAIT = 1.5
local bought, boughtOrder, sayGen = {}, {}, 0
local function SayBought()
  local list, order = bought, boughtOrder
  bought, boughtOrder = {}, {}
  for _, id in ipairs(order) do
    local name = ES.UI and ES.UI.ItemLabel and ES.UI.ItemLabel(id) or ("item:" .. id)
    ES:Print(string.format(ES.L["En Inversiones: %d x %s por %s."], list[id].n, name, ES.Money(list[id].total)))
  end
end
local function NoteBought(itemID, n, total)
  local b = bought[itemID]
  if not b then
    b = { n = 0, total = 0 }
    bought[itemID] = b
    boughtOrder[#boughtOrder + 1] = itemID
  end
  b.n, b.total = b.n + n, b.total + total
  sayGen = sayGen + 1
  local gen = sayGen
  if not (C_Timer and C_Timer.After) then return SayBought() end
  C_Timer.After(Invest.SAY_WAIT, function() if gen == sayGen then SayBought() end end)
end

-- Compra de la AH recogida en el correo (Sales.OnTake, libro de ventas, smart-earn-sales): si
-- inviertes o has invertido en ese objeto, se apunta sola, sin escribir nada (Bruno 24-12: «en las
-- inversiones teníamos que imputar las cosas manualmente»). Una inversión cerrada se reabre: quien
-- compra, vende todo y vuelve a comprar lo perdía siempre (Discord 30-12, invest-auto-buys). Lo que
-- nunca ha estado en tu cartera no se toca. Se borra con su X como cualquier otra. Opción:
-- ES.db.noInvestAutoBuy
function Invest.AutoBuy(itemID, n, unit, t)
  if not ES.db or type(itemID) ~= "number" then return false end
  -- (link-batch-invest) Lo que pide el lote en marcha de Ganar dinero es para fabricar, no una inversión
  if ES.Earn and ES.Earn.BatchReserve then n = ES.Earn.BatchReserve(itemID, n, t) end
  if ES.db.noInvestAutoBuy or not n or n <= 0 then return false end
  local entry = Invest.Book()[itemID]
  if type(entry) ~= "table" or type(entry.moves) ~= "table" then return false end
  local r = Invest.Compute(entry.moves)
  if r.broken or (r.units <= 0 and not r.closed) then return false end
  local move = MakeMove("buy", n, unit, false, t)
  if not move then return false end
  move.auto = true
  -- (en orden de fecha: el correo puede ser de antes que tu último movimiento; lo demás no se mueve)
  local at = #entry.moves + 1
  while at > 1 and (entry.moves[at - 1].t or 0) > move.t do at = at - 1 end
  table.insert(entry.moves, at, move)
  if Invest.Compute(entry.moves).broken then
    table.remove(entry.moves, at)
    entry.moves[#entry.moves + 1] = move
  end
  NoteBought(itemID, move.n, Amount(move))
  Invest.Dirty()
  return true
end

-- Cambia la cantidad y el precio del movimiento i de un objeto (sigue siendo compra o
-- venta, con su fecha). Mismos motivos que Add; además, si el cambio deja una venta de
-- más unidades de las que había (y antes cuadraba): "units" y cuántas había para esa
-- venta (si es esta venta la que no cuadra) o "breaks" (una venta de después no cuadra)
function Invest:Update(itemID, i, n, price, isTotal)
  local entry = Invest.Book()[itemID]
  local old = entry and type(entry.moves) == "table" and entry.moves[i]
  if not old then return false, "item" end
  -- (lo de una fabricación no se edita: se borra entera y se apunta otra)
  if old.craft then return false, "craft" end
  local move, why = MakeMove(old.kind, n, price, isTotal, old.t)
  if not move then return false, why end
  -- Una venta del correo sigue con su comisión, en la misma proporción del total
  if old.cut then
    local before = Amount(old)
    move.cut = before > 0 and math.floor(old.cut * Amount(move) / before + 0.5) or 0
  end
  move.mail = old.mail
  local moves = {}
  for k, m in ipairs(entry.moves) do moves[k] = k == i and move or m end
  if Invest.Compute(moves).broken and not Invest.Compute(entry.moves).broken then
    if move.kind == "sell" then
      local before = {}
      for k = 1, i - 1 do before[k] = entry.moves[k] end
      local have = Invest.Compute(before).units
      if move.n > have then return false, "units", have end
    end
    return false, "breaks"
  end
  entry.moves[i] = move
  Invest.Dirty()
  return true
end

-- Borra el movimiento i de un objeto (sin movimientos, el objeto sale de la cartera).
-- Si es de una fabricación, la borra entera: su entrada en el producto y sus salidas en
-- los materiales
function Invest:Remove(itemID, i)
  local book = Invest.Book()
  local entry = book[itemID]
  if not entry or type(entry.moves) ~= "table" or not entry.moves[i] then return false end
  local craft = entry.moves[i].craft
  if craft then
    for id, e in pairs(book) do
      if type(e) == "table" and type(e.moves) == "table" then
        for k = #e.moves, 1, -1 do
          if e.moves[k].craft == craft then table.remove(e.moves, k) end
        end
        if #e.moves == 0 then book[id] = nil end
      end
    end
  else
    table.remove(entry.moves, i)
    if #entry.moves == 0 then book[itemID] = nil end
  end
  Invest.Dirty()
  return true
end

-- Los objetos que cambian al borrar una fabricación (los demás que no son itemID), o {}
function Invest.CraftItems(craft, itemID)
  local out = {}
  if not craft then return out end
  for id, e in pairs(Invest.Book()) do
    if id ~= itemID and type(e) == "table" and type(e.moves) == "table" then
      for _, m in ipairs(e.moves) do
        if m.craft == craft then out[#out + 1] = id break end
      end
    end
  end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- Fabricar con materiales de la cartera
---------------------------------------------------------------------------
-- Recetas que producen un objeto: { { spell, recipe, key } } (por id de receta), o {}.
-- El índice se arma la primera vez que se pide
local producers
function Invest.Recipes(itemID)
  if not producers then
    producers = {}
    for _, key in ipairs(ES:RecipeDataKeys()) do
      local data = ES.Data[key]
      for spell, r in pairs(data and data.recipes or {}) do
        local out = type(r) == "table" and r.out
        if type(out) == "table" and out[1] and type(r.r) == "table" and #r.r > 0 then
          local list = producers[out[1]] or {}
          producers[out[1]] = list
          list[#list + 1] = { spell = spell, recipe = r, key = key }
        end
      end
    end
    for _, list in pairs(producers) do table.sort(list, function(a, b) return a.spell < b.spell end) end
  end
  return producers[itemID] or {}
end
function Invest.CanCraft(itemID) return #Invest.Recipes(itemID) > 0 end

-- El precio propuesto por unidad de un material de fuera: el del vendedor; si no, lo que
-- pagaste de verdad en tus compras de la AH de los últimos días (libro de ventas, Sales.Paid:
-- earn-real-sell-price, mejora 1, «beneficio real»); si no, el de ahora en la AH; si no, 0.
-- Devuelve precio, src ("vendor", "paid", "ah", "zero")
function Invest.ProposedPrice(itemID)
  local vendor = ES.Data.VendorPrices and ES.Data.VendorPrices[itemID]
  if vendor and vendor > 0 then return vendor, "vendor" end
  local paid = ES.Sales and ES.Sales.Paid and ES.Sales.Paid(itemID)
  if paid and paid > 0 then return paid, "paid" end
  local h = ES.PriceHistory and ES.PriceHistory:Get(itemID)
  local p = h and h.now and h.now.price
  if p and p > 0 then return p, "ah" end
  return 0, "zero"
end

-- The item of the camp station the recipe needs (Master Forge...), or nil: no station, a
-- fixed place (Black Anvil) or no known item (Earn.STATION_ITEMS)
function Invest.Station(spell, recipe)
  return ES.Earn and ES.Earn.StationItem(recipe, spell) or nil
end

-- Lo que sale de fabricar `times` veces la receta `spell` de itemID, sin guardar nada:
--   { spell, recipe, times, obtained, cost, unit, parts = { { item, need, book, bookUnit,
--     out, outUnit, src } } }
-- De cada material se gasta lo que haya en la cartera (a su media) y el resto es de
-- fuera, al precio de `prices[item]` (cobre por unidad) o al propuesto. obtained: el que
-- se escriba, o lo que da la receta por las veces. nil y por qué: "recipe", "times",
-- "obtained", "price"
-- With `withStation`, one unit (not one per craft) of the station the recipe needs
-- (Invest.Station) is added and priced like a material
function Invest.CraftPlan(itemID, spell, times, obtained, prices, withStation)
  local pick
  for _, p in ipairs(Invest.Recipes(itemID)) do
    if spell == nil or p.spell == spell then pick = p break end
  end
  if not pick then return nil, "recipe" end
  times = Invest.ParseQty(times)
  if not times then return nil, "times" end
  local r = pick.recipe
  if obtained ~= nil and obtained ~= "" then
    obtained = Invest.ParseQty(obtained)
    if not obtained then return nil, "obtained" end
  else
    obtained = (r.out[2] or 1) * times
  end
  local book = Invest.Book()
  local plan = { spell = pick.spell, recipe = r, times = times, obtained = obtained, parts = {}, cost = 0 }
  local needs = {} -- { { item, units } }
  for _, rq in ipairs(r.r) do needs[#needs + 1] = { rq[1], rq[2] * times } end
  local station = withStation and Invest.Station(pick.spell, r)
  if station then needs[#needs + 1] = { station, 1 } end
  for _, nd in ipairs(needs) do
    local item, need = nd[1], nd[2]
    local have = book[item] and Invest.Compute(book[item].moves)
    local fromBook = (have and not have.broken and have.units > 0) and math.min(need, have.units) or 0
    local part = { item = item, need = need, book = fromBook, bookUnit = fromBook > 0 and have.avg or nil,
      out = need - fromBook }
    if part.out > 0 then
      local given = prices and prices[item]
      if given ~= nil then
        given = tonumber(given)
        if not given or given < 0 or given ~= given or given == math.huge then return nil, "price" end
        part.outUnit, part.src = given, "manual"
      else
        part.outUnit, part.src = Invest.ProposedPrice(item)
      end
    end
    plan.cost = plan.cost + fromBook * (part.bookUnit or 0) + part.out * (part.outUnit or 0)
    plan.parts[#plan.parts + 1] = part
  end
  plan.cost = math.floor(plan.cost + 0.5)
  plan.unit = plan.cost / obtained
  return plan
end

-- Un id de fabricación que no esté ya en la cartera
local function NewCraftId(t)
  local seen = {}
  for _, e in pairs(Invest.Book()) do
    if type(e) == "table" and type(e.moves) == "table" then
      for _, m in ipairs(e.moves) do if m.craft then seen[m.craft] = true end end
    end
  end
  local n = 1
  while seen[t .. "." .. n] do n = n + 1 end
  return t .. "." .. n
end

-- Apunta una fabricación (Invest.CraftPlan con los mismos datos): la entrada en el
-- producto y una salida en cada material de la cartera que se gasta. true y el plan, o
-- false y por qué (los de CraftPlan, o "item")
function Invest:Craft(itemID, spell, times, obtained, prices, withStation)
  if type(itemID) ~= "number" then return false, "item" end
  local plan, why = Invest.CraftPlan(itemID, spell, times, obtained, prices, withStation)
  if not plan then return false, why end
  local book = Invest.Book()
  local t = time()
  local id = NewCraftId(t)
  local from = {}
  for _, p in ipairs(plan.parts) do
    if p.book > 0 then
      local e = book[p.item]
      if type(e.moves) ~= "table" then e.moves = {} end
      local unit = math.floor(p.bookUnit + 0.5)
      e.moves[#e.moves + 1] = { t = t, kind = "use", n = p.book, unit = unit, craft = id, into = itemID }
      from[#from + 1] = { item = p.item, n = p.book, unit = unit, src = "book" }
    end
    if p.out > 0 then
      from[#from + 1] = { item = p.item, n = p.out, unit = p.outUnit, src = p.src }
    end
  end
  local entry = book[itemID] or { moves = {} }
  book[itemID] = entry
  if type(entry.moves) ~= "table" then entry.moves = {} end
  entry.moves[#entry.moves + 1] = { t = t, kind = "craft", n = plan.obtained, total = plan.cost,
    unit = math.floor(plan.unit + 0.5), craft = id, from = from }
  if ES.Earn and ES.Earn.TallyRelease then ES.Earn.TallyRelease(itemID, plan.obtained) end -- (si era de un lote, se sigue aquí)
  Invest.Dirty()
  return true, plan
end

-- Lo que darían hoy en la AH (neto de la comisión) los materiales de la cartera que
-- gastaron las fabricaciones de lo que tienes de un objeto, para compararlo con su valor
-- neto. Si ya vendiste parte, la parte que te queda. nil si no tiene fabricaciones con
-- materiales de la cartera o falta el precio de alguno
function Invest.MaterialsValue(itemID, moves, units)
  local value, made, any = 0, 0, false
  for _, m in ipairs(moves or {}) do
    if m.kind == "craft" and type(m.from) == "table" then
      made = made + m.n
      for _, f in ipairs(m.from) do
        if f.src == "book" then
          local h = ES.PriceHistory:Get(f.item)
          local p = h and h.now and h.now.price
          if not p then return nil end
          value = value + f.n * p
          any = true
        end
      end
    end
  end
  if not any or not units or units <= 0 or made <= 0 then return nil end
  return value * (1 - Invest.AH_CUT) * math.min(1, units / made)
end

---------------------------------------------------------------------------
-- Precios por día de tus escaneos (solo se usan en modo Crafter's Journal: PriceHistory.lua)
--
-- Al acabar cada escaneo del addon se apunta, por cada objeto que sigue el escaneo (los
-- de profesiones y los de alguna cartera de este reino, History:IsTracked), el precio de
-- ese día: el de la escalera donde hay "suficientes" unidades (así una subasta suelta muy
-- barata no cuenta), y si ese día se escanea más de una vez, el del último escaneo. Así,
-- un objeto que entra en la cartera ya trae sus días.
-- ES.db.investPrices[RealmKey][itemID] = "día:precio;día:precio..." (los últimos
-- PRICE_DAYS días, como el historial de Auctionator por defecto; los días, desde 1970:
-- siempre positivos). Se apuntan también en el modo Auctionator (del escaneo que lee el
-- addon, con su forma de medir el precio), por si un día pasas al de Crafter's Journal.
-- Son ~2.150 objetos por escaneo: una cadena por objeto, no una tabla por día
---------------------------------------------------------------------------
Invest.PRICE_DAYS = 21
Invest.DAY0 = 0
local DAY = 86400
function Invest.Day(t) return math.floor(((t or time()) - Invest.DAY0) / DAY) end
function Invest.DayTime(day) return Invest.DAY0 + day * DAY + DAY / 2 end

-- Objetos de todas las carteras de este reino (de la cuenta y de cada personaje): los
-- que el escaneo sigue (su escalera de precios) y de los que guarda el precio del día
-- (se llama por cada subasta del escaneo: la caché solo se rehace si cambia la cartera
-- o lo guardado; si cambia la clave de la AH, Keys.lua llama a Invest.Dirty)
local trackedSet, trackedDb
function Invest.Dirty() trackedSet = nil end
function Invest.Tracked()
  if trackedSet and trackedDb == ES.db then return trackedSet end
  local realm = ES.db and ES:RealmKey()
  trackedSet, trackedDb = {}, ES.db
  local inv = ES.db and type(ES.db.invest) == "table" and ES.db.invest
  if not inv then return trackedSet end
  local function From(book)
    if type(book) ~= "table" then return end
    for id, e in pairs(book) do
      if type(id) == "number" and type(e) == "table" then trackedSet[id] = true end
    end
  end
  if type(inv.account) == "table" then From(inv.account[realm]) end
  if type(inv.chars) == "table" then
    for _, c in pairs(inv.chars) do if type(c) == "table" then From(c[realm]) end end
  end
  return trackedSet
end
function Invest.IsTracked(itemID) return Invest.Tracked()[itemID] == true end

-- Precio del día de un objeto en un escaneo: donde la escalera reúne el 5 % de las
-- unidades a la venta (al menos 1, como mucho 5: con más, un mercado con pocas
-- unidades baratas daba un precio demasiado alto); sin escalera, el mínimo
Invest.SCAN_DEPTH = 5
function Invest.ScanPrice(entry)
  if type(entry) ~= "table" then return nil end
  local l = entry.ladder
  if type(l) == "table" and #l >= 2 then
    local total = 0
    for i = 2, #l, 2 do total = total + (tonumber(l[i]) or 0) end
    local need = math.max(1, math.min(Invest.SCAN_DEPTH, math.ceil(total * 0.05)))
    local acc = 0
    for i = 1, #l - 1, 2 do
      acc = acc + (tonumber(l[i + 1]) or 0)
      if acc >= need then return tonumber(l[i]) end
    end
  end
  local min = tonumber(entry.minUnit)
  return min and math.floor(min + 0.5) or nil
end

local function ParseDays(s)
  local map = {}
  if type(s) ~= "string" then return map end
  for day, price in s:gmatch("(%d+):(%d+)") do map[tonumber(day)] = tonumber(price) end
  return map
end

local function PackDays(map, today)
  local days = {}
  for day in pairs(map) do if day > today - Invest.PRICE_DAYS then days[#days + 1] = day end end
  table.sort(days)
  local parts = {}
  for _, day in ipairs(days) do parts[#parts + 1] = day .. ":" .. map[day] end
  return table.concat(parts, ";")
end

-- El precio `p` del día `today` en los días guardados `s`, sin tablas: lo de siempre (un
-- día nuevo, o otro escaneo el mismo día que el último) es añadir o cambiar el final y
-- quitar del principio lo de hace PRICE_DAYS días o más. nil si `s` tiene un día
-- posterior a `today` (un escaneo de otro día apuntado tarde): entonces, PackDays
local function AppendDay(s, today, p)
  if type(s) ~= "string" or s == "" then return today .. ":" .. p end
  -- (el último día: con ".*" delante el patrón va directo al último ";"; sin él, se
  -- probaba en cada posición de la cadena: ~60 ms por escaneo con 2.150 objetos)
  local head, lastDay = s:match("^(.*);(%d+):%d+$")
  if not lastDay then lastDay = s:match("^(%d+):%d+$") end
  local last = tonumber(lastDay)
  if not last or last > today then return nil end
  if last == today then
    s = head and (head .. ";" .. today .. ":" .. p) or (today .. ":" .. p)
  else
    s = s .. ";" .. today .. ":" .. p
  end
  local limit = today - Invest.PRICE_DAYS
  while true do
    local day, rest = s:match("^(%d+):%d+;(.*)$")
    if not day or tonumber(day) > limit then break end
    s = rest
  end
  return s
end

-- Apunta los precios de un escaneo
function Invest.RecordScan(scan)
  Invest.CommitScan(Invest.PrepareScan(scan))
end

-- Los precios de un escaneo, sin apuntarlos todavía: { [itemID] = días empaquetados },
-- o nil. Al guardar un escaneo (Scanner:WriteScan) se calcula repartido entre
-- fotogramas y se apunta con el resto de una vez (Invest.CommitScan): si el guardado se
-- corta a medias, no queda nada a medio escribir
function Invest.PrepareScan(scan)
  if type(scan) ~= "table" or type(scan.items) ~= "table" then return nil end
  local prices = ES.db.investPrices
  local root = prices and prices[ES:RealmKey()] or {}
  local today = Invest.Day(scan.time)
  local History = ES.History
  -- (al guardar un escaneo, cede el fotograma si se ha acabado: Scanner:Save)
  local Yield = ES.ScanYield or function() end
  local out = {}
  for id, entry in pairs(scan.items) do
    Yield()
    if History:IsTracked(id) then
      local p = Invest.ScanPrice(entry)
      if p and p > 0 then
        -- (el último escaneo del día: es el precio de ahora, y un escaneo raro se corrige
        -- con el siguiente. Con "el más alto del día", un escaneo con pocas unidades baratas
        -- dejaba todo el día un precio disparado: Small Flame Sac a 1g en vez de 12s)
        local s = AppendDay(root[id], today, p)
        if not s then
          local map = ParseDays(root[id])
          map[today] = p
          s = PackDays(map, today)
        end
        out[id] = s
      end
    end
  end
  return out
end

-- Apunta lo que calculó Invest.PrepareScan
function Invest.CommitScan(days)
  if not days then return end
  local root = Table(Table(ES.db, "investPrices"), ES:RealmKey())
  for id, s in pairs(days) do root[id] = s end
  if ES.PriceHistory then ES.PriceHistory.Clear() end
  if ES.RenderInvest then ES:RenderInvest() ES:RenderInvestItem() end -- (si se ven)
end

-- Días con precio de tus escaneos de un objeto: { { day, price, time } } (del más
-- antiguo al más reciente). Solo lo apuntado al escanear: rellenar con el historial
-- interno del addon (el mínimo bruto de cada escaneo) daba precios que no cuadraban
function Invest.OwnDays(itemID)
  local prices = ES.db and type(ES.db.investPrices) == "table" and ES.db.investPrices[ES:RealmKey()]
  local map = ParseDays(type(prices) == "table" and prices[itemID])
  local today = Invest.Day()
  local out = {}
  for day, price in pairs(map) do
    if day > today - Invest.PRICE_DAYS then out[#out + 1] = { day = day, price = price, time = Invest.DayTime(day) } end
  end
  table.sort(out, function(a, b) return a.day < b.day end)
  return out
end

-- Un objeto de la cartera con su precio (PriceHistory): Compute + itemID, moves, history
-- Depósitos perdidos en la AH (earn-real-sell-price, mejora 1: «lo ganado de verdad»). Al anunciar
-- pagas un depósito; si se vende te lo devuelven con el cobro (la factura no lo cuenta: ni se suma ni
-- se resta), si caduca o lo retiras, se pierde. Por objeto: las unidades caducadas o retiradas desde
-- `since` (libro de ventas) por lo que pagaste de depósito por unidad (los anuncios del registro de
-- oro). Tus personajes de este servidor. 0 sin datos
local depIndex, depKey
local function SameServer(key, mine)
  local a, b = type(key) == "string" and key:match("%-Player%-(%d+)%-"), mine
  return not (a and b) or a == b
end
local function DepositIndex()
  local GB, S = ES.GoldBook, ES.Sales
  local gRoot = GB and ES.db and GB.Root()
  local sRoot = S and S.Enabled and S.Enabled() and S.Root()
  local mine = ES.CharKey and ES:CharKey()
  mine = mine and mine:match("%-Player%-(%d+)%-")
  -- (se guarda hasta que cambian los datos: cuántos movimientos y el último de cada personaje, y cuántas
  -- líneas por día del libro; rendimiento: Inversiones lo pide por cada objeto en cada repintado)
  -- (solo números: la clave se mira por cada objeto)
  local moves, lastT, chars, days, lines = 0, 0, 0, 0, 0
  for _, c in pairs(gRoot and gRoot.chars or {}) do
    local mv = type(c) == "table" and type(c.moves) == "table" and c.moves
    if mv then
      local last = mv[#mv]
      moves, chars = moves + #mv, chars + 1
      lastT = lastT + (type(last) == "table" and tonumber(last.t) or 0)
    end
  end
  for _, c in pairs(sRoot and sRoot.chars or {}) do
    for _, l in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      days, lines = days + 1, lines + (type(l) == "table" and #l or 0)
    end
  end
  -- (solo los días desde la inversión más antigua: el libro guarda 130)
  local oldest
  for _, e in pairs(Invest.Book()) do
    local m = type(e) == "table" and type(e.moves) == "table" and e.moves[1]
    if type(m) == "table" and type(m.t) == "number" and (not oldest or m.t < oldest) then oldest = m.t end
  end
  local fromDay = oldest and S and S.Day and S.Day(oldest - 86400) or ""
  -- (%.0f: la suma de dos fechas ya no cabe en %d y el juego da error; Inversiones salía en blanco)
  local key = string.format("%s|%s|%d|%.0f|%d|%d|%d|%s|%d", tostring(mine), tostring(ES.RealmKey and ES:RealmKey()), moves, lastT, chars, days, lines, fromDay, ES.Archive.rev)
  if depKey == key then return depIndex end
  local idx = {}
  local function At(id) idx[id] = idx[id] or { dep = 0, units = 0, lost = {} } return idx[id] end
  for k, c in pairs(gRoot and gRoot.chars or {}) do
    if SameServer(k, mine) then
      for _, m in ipairs(type(c) == "table" and type(c.moves) == "table" and c.moves or {}) do
        if type(m) == "table" and m.k == "post" and type(m.i) == "number" and type(m.d) == "number" and m.d < 0
          and type(m.n) == "number" and m.n > 0 then
          local x = At(m.i)
          x.dep, x.units = x.dep - m.d, x.units + m.n
        end
      end
    end
  end
  for k, c in pairs(sRoot and sRoot.chars or {}) do
    if S.SameServer(k, c) then
      for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
        if type(d) ~= "string" or d < fromDay then lines = nil end
        for _, l in ipairs(type(lines) == "table" and lines or {}) do
          if type(l) == "table" and (l[2] == "expire" or l[2] == "cancel") and type(l[3]) == "number" and type(l[1]) == "number" then
            local lost = At(l[3]).lost
            lost[#lost + 1] = { l[1], tonumber(l[4]) or 0 }
          end
        end
      end
    end
  end
  -- (lo ya sumado por día, gold-history-forever: con patrones, sin partir cada fila)
  for k, c in pairs(gRoot and gRoot.chars or {}) do
    for d, text in pairs(SameServer(k, mine) and type(c) == "table" and type(c.old) == "table" and c.old or {}) do
      if d >= fromDay and type(text) == "string" then
        for id, dep, units in text:gmatch("ah,post,(%d+),,,%-,(%d+),(%d+)") do
          if tonumber(units) > 0 then
            local x = At(tonumber(id))
            x.dep, x.units = x.dep + tonumber(dep), x.units + tonumber(units)
          end
        end
      end
    end
  end
  for k, c in pairs(sRoot and sRoot.chars or {}) do
    for d, text in pairs(type(c) == "table" and type(c.old) == "table" and S.SameServer(k, c) and c.old or {}) do
      local n = d >= fromDay and type(text) == "string" and GB.DayNumber(d)
      for _, kind in ipairs(n and { "expire", "cancel" } or {}) do
        for id, units in text:gmatch(kind .. ",(%d+),(%d+)") do
          local lost = At(tonumber(id)).lost
          lost[#lost + 1] = { n * 86400 + 43200, tonumber(units) } -- (el mediodía de ese día)
        end
      end
    end
  end
  depIndex, depKey = idx, key
  return idx
end
function Invest.LostDeposits(itemID, since, till)
  local x = DepositIndex()[itemID]
  if not x or x.units <= 0 then return 0 end
  local units = 0
  for _, l in ipairs(x.lost) do if l[1] >= (since or 0) and (not till or l[1] <= till) then units = units + l[2] end end
  return math.floor(units * x.dep / x.units + 0.5)
end

function Invest:Item(itemID)
  local entry = Invest.Book()[itemID]
  local moves = entry and type(entry.moves) == "table" and entry.moves or {}
  local history = ES.PriceHistory:Get(itemID)
  local r = Invest.Compute(moves, history and history.now.price)
  -- Lo ganado de verdad: el realizado, menos los depósitos que perdiste desde tu primer movimiento
  -- (cerrada: hasta 2 días después del último, lo que tarda en caducar y cobrarse lo que anunciaste;
  -- lo que anuncies de ese objeto meses después ya no es de esta inversión)
  local first, last = moves[1] and moves[1].t, nil
  for _, m in ipairs(moves) do if type(m.t) == "number" and (not last or m.t > last) then last = m.t end end
  r.deposits = first and Invest.LostDeposits(itemID, first, r.closed and last and last + 2 * 86400 or nil) or 0
  if r.deposits > 0 and not r.broken then r.realized = r.realized - r.deposits end
  r.itemID, r.moves, r.history = itemID, moves, history
  r.stale = history and history.now.stale or false
  return r
end

-- Toda la cartera: { open = { ... }, closed = { ... }, broken = { ... }, totals }
-- totals = { cost, value, net, cut, latent, latentPct, realized, priced, missing }
--   cost: lo invertido en lo que tienes; value/net/latent: solo lo que tiene precio
function Invest:Summary()
  local open, closed, broken = {}, {}, {}
  local t = { cost = 0, costPriced = 0, value = 0, net = 0, cut = 0, latent = 0, realized = 0, priced = 0, missing = 0 }
  for itemID in pairs(Invest.Book()) do
    if type(itemID) == "number" then
      local e = self:Item(itemID)
      if e.broken then
        broken[#broken + 1] = e
      elseif e.closed then
        closed[#closed + 1] = e
        t.realized = t.realized + e.realized
      elseif e.units > 0 then
        open[#open + 1] = e
        t.cost = t.cost + e.cost
        t.realized = t.realized + e.realized
        if e.value then
          t.priced = t.priced + 1
          t.costPriced = t.costPriced + e.cost
          t.value, t.net, t.cut, t.latent = t.value + e.value, t.net + e.net, t.cut + e.cut, t.latent + e.latent
        else
          t.missing = t.missing + 1
        end
      end
    end
  end
  t.latentPct = t.costPriced > 0 and t.latent / t.costPriced or nil
  -- Lo que más gana primero; sin precio, al final (por lo invertido)
  table.sort(open, function(a, b)
    if (a.latent ~= nil) ~= (b.latent ~= nil) then return a.latent ~= nil end
    if a.latent and a.latent ~= b.latent then return a.latent > b.latent end
    if a.cost ~= b.cost then return a.cost > b.cost end
    return a.itemID < b.itemID
  end)
  table.sort(closed, function(a, b)
    if a.realized ~= b.realized then return a.realized > b.realized end
    return a.itemID < b.itemID
  end)
  table.sort(broken, function(a, b) return a.itemID < b.itemID end)
  return { open = open, closed = closed, broken = broken, totals = t }
end
