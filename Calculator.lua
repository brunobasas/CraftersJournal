local _, ES = ...

-- Calculadora de beneficio de una receta, como una hoja de cálculo: materiales (lo
-- intermedio que sabes fabricar, como el Bolt of Silk Cloth, se compra hecho o se
-- fabrica con su tela: lo más barato, o lo que elijas con un clic en su fila), el
-- precio de cada uno, la venta y la comisión de la AH (el depósito se enseña aparte:
-- se devuelve si se vende).
-- Los precios salen solos (lo más barato entre la AH del último escaneo y el vendedor,
-- con el descuento de la capital donde tienes más reputación) y cada uno se puede
-- escribir a mano: se guarda en ese cálculo y no cambia nada más del addon.
-- Los cálculos se guardan (varios, de recetas distintas) hasta que los borras.
--
-- CraftersJournalDB.calcs = { list = { calc, ... }, nextID, selected }
--   calc = { id, prof, recipe (hechizo), qty (fabricaciones), prices = { [itemID] = cobre },
--            sale (cobre por unidad, a mano), hours (duración de la subasta), time,
--            via = { [itemID] = "craft" | "buy" } (lo intermedio, si no es lo más barato) }

local Calc = {}
ES.Calc = Calc

local MAX_DEPTH = 3 -- intermedios dentro de intermedios, como mucho

-- Capitales de cada bando: los vendedores hacen descuento según tu reputación con la
-- ciudad (los materiales básicos, hilo, tintes, viales, sal..., se venden en todas)
local CITIES = { Alliance = { 72, 47, 69, 54 }, Horde = { 76, 81, 68, 530 } }
local REP_DISCOUNT = { [5] = 0.05, [6] = 0.10, [7] = 0.15, [8] = 0.20 } -- amistoso .. exaltado

---------------------------------------------------------------------------
-- Cálculos guardados
---------------------------------------------------------------------------
local function Store()
  if type(ES.db.calcs) ~= "table" then ES.db.calcs = {} end
  local s = ES.db.calcs
  -- (lo guardado sin su lista o sin el número siguiente: la Calculadora daba error al abrirla)
  if type(s.list) ~= "table" then s.list = {} end
  if type(s.nextID) ~= "number" then
    local top = 0
    for _, c in ipairs(s.list) do if type(c) == "table" and type(c.id) == "number" and c.id > top then top = c.id end end
    s.nextID = top + 1
  end
  return s
end

function Calc:List() return Store().list end

function Calc:Find(id)
  for i, c in ipairs(Store().list) do if c.id == id then return c, i end end
end

function Calc:Selected()
  local s = Store()
  return s.selected and self:Find(s.selected) or s.list[1]
end

function Calc:Select(id) Store().selected = id end

-- Añade un cálculo (arriba de la lista) y lo deja elegido
function Calc:Add(prof, spellID)
  local s = Store()
  local c = { id = s.nextID, prof = prof, recipe = spellID, qty = 1, prices = {}, time = time() }
  s.nextID = s.nextID + 1
  table.insert(s.list, 1, c)
  s.selected = c.id
  return c
end

-- Duración de la subasta del cálculo (2, 8 o 24 h; por defecto 24): cambia el depósito
Calc.DURATIONS = { 2, 8, 24 }
function Calc.Hours(c)
  for _, h in ipairs(Calc.DURATIONS) do if c.hours == h then return h end end
  return 24
end

-- Por dónde se vende: "ah" (comisión y depósito), "trade" (chat de comercio, cara a
-- cara: sin comisión ni depósito) o "vendor" (al precio del vendedor: venta segura,
-- sin comisión ni depósito). Por defecto, la AH
Calc.CHANNELS = { "ah", "trade", "vendor" }
function Calc.Channel(c)
  return (c.channel == "trade" or c.channel == "vendor") and c.channel or "ah"
end

-- Depósito mínimo por subasta en Forever: 1s, aunque el porcentaje dé menos
-- (noviembre de 2026; por montón en lo que se apila). Blizzard ha dicho que volverá a la
-- fórmula de Classic: entonces bastará con cambiar este valor
Calc.MIN_DEPOSIT = 100

-- Unidades por montón de un objeto (1 si no se apila o el juego aún no lo tiene)
function Calc.StackSize(itemID)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local stack = get and select(8, get(itemID))
  return (type(stack) == "number" and stack > 1) and stack or 1
end

-- Depósito de vender `units` unidades: una subasta por montón lleno y otra con lo que
-- sobre, cada una con el mínimo. Devuelve depósito y número de subastas
function Calc.Deposit(perUnit, units, stack)
  if units <= 0 then return 0, 0 end
  local full = math.floor(units / stack)
  local rest = units - full * stack
  local deposit = full * math.max(Calc.MIN_DEPOSIT, perUnit * stack)
  if rest > 0.001 then deposit = deposit + math.max(Calc.MIN_DEPOSIT, perUnit * rest) end
  return deposit, full + (rest > 0.001 and 1 or 0)
end

-- Depósito de una duración en % del precio de vendedor (5/20/60; más en la AH neutral)
function Calc.DepositPct(hours)
  return math.floor(ES.Planner.AuctionCosts(100, { hours = hours, neutral = ES:IsNeutralAH() }) + 0.5)
end

function Calc:Remove(id)
  local s = Store()
  local _, i = self:Find(id)
  if i then table.remove(s.list, i) end
  if s.selected == id then s.selected = s.list[1] and s.list[1].id end
end

---------------------------------------------------------------------------
-- Precios
---------------------------------------------------------------------------
-- Mayor descuento de vendedor por reputación con una capital de tu bando, y cuál
function Calc.CityDiscount()
  local best, bestID = 0, nil
  for _, id in ipairs(CITIES[UnitFactionGroup and UnitFactionGroup("player") or ""] or {}) do
    local d = REP_DISCOUNT[(ES:Standing(id))] or 0
    if d > best then best, bestID = d, id end
  end
  return best, bestID and ES:FactionName(bestID)
end

-- Precio de la AH de un objeto: el del último escaneo. Devuelve precio y fuente
-- ("ah"), o nil
function Calc.AHPrice(itemID, scan)
  local entry = scan and scan.items and scan.items[itemID]
  if entry and entry.minUnit then return entry.minUnit, "ah" end
  return nil
end

-- Lo que cuestan `n` unidades en la AH: subiendo por la escalera de precios del escaneo,
-- de la más barata a la más cara, como las rutas (Planner.LadderCost); si hace falta más
-- de lo que hay a la venta, el resto a la mediana. nil sin precio. (Antes era la más
-- barata por la cantidad: con cantidades grandes el coste salía por debajo del real)
function Calc.AHCost(itemID, n, scan)
  local entry = scan and scan.items and scan.items[itemID]
  local P = ES.Planner
  local ladder = P.Ladder(entry)
  if not ladder or n <= 0 then return nil end
  local fromAH = math.min(n, P.LadderSupply(ladder))
  local median = (entry and entry.median) or P.MedianPrice(ladder)
  local cost = fromAH > 0 and (P.LadderCost(ladder, 0, fromAH) or fromAH * median) or 0
  return cost + (n - fromAH) * median
end

-- Lo que cuestan `n` de un material: lo más barato entre el vendedor (con el descuento
-- de ciudad) y la AH (Calc.AHCost). Devuelve el total y la fuente ("vendor" o "ah"), o nil
function Calc.AutoCost(itemID, n, scan, discount)
  local vendor = ES.Data.VendorPrices and ES.Data.VendorPrices[itemID]
  local vendorTotal = vendor and math.floor(vendor * (1 - (discount or 0)) + 0.5) * n
  local ah = Calc.AHCost(itemID, n, scan)
  if vendorTotal and (not ah or vendorTotal <= ah) then return vendorTotal, "vendor" end
  if ah then return ah, "ah" end
  return nil
end

-- "2,7" o "2.7" = 2s 70c (en plata, como en una hoja de cálculo); también "1g 20s 5c"
-- (o "1o 20p 5c"). Devuelve cobre, o nil si está vacío o no se entiende
function Calc.ParseMoney(text)
  text = ((text or ""):lower():gsub(",", "."):gsub("^%s+", ""):gsub("%s+$", ""))
  if text == "" then return nil end
  if text:find("[gospc]") then
    local total, any = 0, false
    for num, unit in text:gmatch("([%d%.]+)%s*([gospc])") do
      local n = tonumber(num)
      if not n then return nil end
      local mult = (unit == "g" or unit == "o") and 10000 or (unit == "s" or unit == "p") and 100 or 1
      total, any = total + n * mult, true
    end
    return any and math.floor(total + 0.5) or nil
  end
  local n = tonumber(text)
  return n and n >= 0 and math.floor(n * 100 + 0.5) or nil
end

-- Cobre en texto para escribirlo en una casilla: "1g 2s 70c"
function Calc.FormatMoney(copper)
  if not copper then return "" end
  copper = math.floor(copper + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
  return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Cálculo
---------------------------------------------------------------------------
-- Receta de la profesión que fabrica un objeto y sabes (para desglosarlo en crudo)
local function Producer(data, itemID)
  for spellID, r in pairs(data.recipes) do
    if r.out and r.out[1] == itemID and not r.conversion and ES:IsRecipeKnown(spellID) then
      return r, ES.Planner.Cooldown(r, spellID) and true or nil
    end
  end
end

-- Cómo se consigue un intermedio si no lo eliges tú: lo más barato, salvo lo que tiene
-- enfriamiento (Mooncloth: una cada pocos días), que se compra si se puede. Igual que
-- las rutas, la Colección y Ganar dinero (Acquire en Planner.lua)
function Calc.DefaultMode(m)
  return (m.buyCost and (m.cooldown or not m.craftCost or m.buyCost < m.craftCost)) and "buy" or "craft"
end

-- Lo intermedio que sabes fabricar (Bolt of Mageweave, Cured Light Hide...): comprarlo
-- hecho o fabricarlo con sus materiales. Por defecto, lo más barato; en la hoja se
-- cambia con un clic y se guarda en el cálculo: c.via[itemID] = "craft" | "buy"
-- ctx = { scan, discount, prices (los escritos a mano), via }
-- Lo que cuesta comprar `n` de un objeto: a tu precio escrito a mano, o Calc.AutoCost
local function BuyCost(ctx, id, n)
  if ctx.prices[id] then return ctx.prices[id] * n end
  return (Calc.AutoCost(id, n, ctx.scan, ctx.discount))
end

local ItemCost
-- Lo que cuestan los materiales de `crafts` fabricaciones (nil si alguno no tiene precio)
local function RecipeRaw(ctx, data, recipe, crafts, depth)
  local total = 0
  for _, rq in ipairs(recipe.r or {}) do
    local cost = ItemCost(ctx, data, rq[1], rq[2] * crafts, depth)
    if not cost then return nil end
    total = total + cost
  end
  return total
end

-- Comprarlo hecho o fabricarlo: lo elegido, o si no lo más barato (sin precio de
-- compra, se fabrica; sin poder costear la fabricación, se compra)
local function Mode(ctx, id, buyCost, craftCost, cooldown)
  local chosen = ctx.via[id]
  if chosen == "craft" or chosen == "buy" then return chosen, true end
  return Calc.DefaultMode({ buyCost = buyCost, craftCost = craftCost, cooldown = cooldown }), false
end

-- Lo que cuesta conseguir `n` de un objeto (a tu manera: comprado o fabricado)
function ItemCost(ctx, data, id, n, depth)
  local buyCost = BuyCost(ctx, id, n)
  local sub, cooldown
  if depth < MAX_DEPTH then sub, cooldown = Producer(data, id) end
  if not sub then return buyCost end
  local craftCost = RecipeRaw(ctx, data, sub, n / ((sub.out and sub.out[2]) or 1), depth + 1)
  return Mode(ctx, id, buyCost, craftCost, cooldown) == "craft" and craftCost or buyCost
end

-- Suma a `need` lo que hay que conseguir para `crafts` fabricaciones; `made` apunta
-- cada intermedio con lo que cuesta de cada forma y cómo se consigue (la hoja lo
-- enseña y deja cambiarlo). `display` es el orden de la hoja, como un árbol: cada
-- intermedio ({ made = m, depth }) con lo suyo debajo, un nivel más adentro
-- ({ item = itemID, depth }); comprado hecho, debajo sale él mismo. Un material que
-- piden dos sitios distintos sale una vez, sin sangría (su cantidad es la de todos)
local function Expand(ctx, data, recipe, crafts, need, order, made, depth, display, parent)
  for _, rq in ipairs(recipe.r or {}) do
    local id, n = rq[1], rq[2] * crafts
    local sub, cooldown
    if depth < MAX_DEPTH then sub, cooldown = Producer(data, id) end
    local mode, m
    if sub then
      local buyCost = BuyCost(ctx, id, n)
      local subCrafts = n / ((sub.out and sub.out[2]) or 1)
      local craftCost = RecipeRaw(ctx, data, sub, subCrafts, depth + 1)
      local chosen
      mode, chosen = Mode(ctx, id, buyCost, craftCost, cooldown)
      m = { itemID = id, qty = n, mode = mode, chosen = chosen, buyCost = buyCost, craftCost = craftCost,
        cooldown = cooldown, depth = depth }
      made[#made + 1] = m
      display[#display + 1] = { made = m, depth = depth }
      if mode == "craft" then Expand(ctx, data, sub, subCrafts, need, order, made, depth + 1, display, m) end
    end
    if not sub or mode == "buy" then
      if not need[id] then need[id] = 0 order[#order + 1] = id end
      need[id] = need[id] + n
      -- (comprado hecho: debajo de su fila de intermedio)
      local owner, d = m or parent, m and depth + 1 or depth
      local node = display.byItem[id]
      if not node then
        node = { item = id, depth = d, owner = owner }
        display.byItem[id] = node
        display[#display + 1] = node
      elseif node.owner ~= owner then
        node.depth, node.owner = 0, nil -- (lo piden dos sitios: sin sangría)
      end
    end
  end
end

-- Cambia cómo se consigue un intermedio en un cálculo (clic en su fila de la hoja):
-- de lo que sale ahora a lo otro. Si lo otro es lo de por defecto, deja de estar elegido
function Calc:ToggleVia(c, m)
  c.via = c.via or {}
  local other = m.mode == "craft" and "buy" or "craft"
  c.via[m.itemID] = other ~= Calc.DefaultMode(m) and other or nil
end

-- Todo el cálculo de una receta guardada:
-- { recipe, rows = { { itemID, qty, price, source ("manual"/"vendor"/"ah"), total } },
--   made, display (el orden de la hoja: ver Expand), cost, missing, outID, outN, sale, saleSource, saleUsual, revenue, cut, cutRate, deposit,
--   profit, discount, city }; nil si la receta ya no existe en los datos
function Calc:Compute(c)
  local data = ES.Data[c.prof]
  local recipe = data and data.recipes and data.recipes[c.recipe]
  if not recipe then return nil end
  local scan = ES:CurrentScan()
  local discount, city = Calc.CityDiscount()
  local need, order, made = {}, {}, {}
  -- Un precio escrito a mano vale hasta que llega un escaneo posterior con ese objeto:
  -- entonces manda el escaneo (al escanear se ponen bien los precios de todos los
  -- cálculos guardados). Lo que el escaneo no trae se queda con el tuyo
  local scanTime = scan and scan.time or 0
  local function Stale(id, when)
    local entry = scan and scan.items and scan.items[id]
    return entry and entry.minUnit and scanTime > (when or 0)
  end
  -- (los escritos antes de guardar la hora cuentan como de ahora: los quita el próximo escaneo)
  c.priceTimes = c.priceTimes or {}
  for id in pairs(c.prices) do
    c.priceTimes[id] = c.priceTimes[id] or time()
    if Stale(id, c.priceTimes[id]) then c.prices[id], c.priceTimes[id] = nil, nil end
  end
  if c.sale then
    c.saleTime = c.saleTime or time()
    if recipe.out and Stale(recipe.out[1], c.saleTime) then c.sale, c.saleTime = nil, nil end
  end
  -- (después de quitar los precios a mano caducados: comprar o fabricar se decide con los buenos)
  local display = { byItem = {} }
  Expand({ scan = scan, discount = discount, prices = c.prices, via = c.via or {} }, data, recipe, c.qty or 1,
    need, order, made, 0, display, nil)
  display.byItem = nil
  local res = { recipe = recipe, rows = {}, made = made, display = display, cost = 0, missing = false, discount = discount, city = city }
  for _, id in ipairs(order) do
    -- (a mano: tu precio por la cantidad; si no, la AH por la escalera o el vendedor:
    -- row.price es entonces el precio medio por unidad)
    local price, source, total = c.prices[id], "manual", nil
    if price then
      total = need[id] * price
    else
      total, source = Calc.AutoCost(id, need[id], scan, discount)
      price = total and need[id] > 0 and total / need[id] or nil
    end
    local row = { itemID = id, qty = need[id], price = price, source = price and source or nil }
    if price then
      row.total = total
      res.cost = res.cost + row.total
    else
      res.missing = true
    end
    res.rows[#res.rows + 1] = row
  end

  -- Venta: a mano, o la subasta más barata, tal cual (como los materiales: la hoja dice
  -- «AH»); sin subastas, al vendedor. Nada de Market:FairPrice aquí: con el mínimo muy por
  -- encima del habitual ponía el habitual + 15 % como si fuera el de la AH (Discord 21-12).
  -- El habitual va aparte (saleUsual), en el tooltip del precio
  res.outID = recipe.out and recipe.out[1]
  res.outN = res.outID and (recipe.out[2] or 1) * (c.qty or 1) or 0
  if res.outID then
    if c.sale then
      res.sale, res.saleSource = c.sale, "manual"
    else
      local ahMin, ahSource = Calc.AHPrice(res.outID, scan)
      if ahMin then
        res.sale, res.saleSource = ahMin, ahSource
        res.saleUsual = ES.Market:ReferencePrice(res.outID)
      else
        res.sale, res.saleSource = ES:VendorSellPrice(res.outID), "vendor"
      end
    end
  end
  res.vendorSale = res.outID and ES:VendorSellPrice(res.outID) or nil
  res.vendorRevenue = (res.vendorSale or 0) * res.outN
  res.cut, res.cutRate, res.deposit = 0, 0, 0
  res.hours = Calc.Hours(c)
  res.depositPct = Calc.DepositPct(res.hours)
  res.channel = Calc.Channel(c)
  -- Se puede elegir AH, chat o vendedor salvo si solo se puede vender al vendedor
  -- (sin subastas ni precio a mano)
  res.canChoose = res.outID ~= nil and res.saleSource ~= "vendor"
  if not res.canChoose and res.channel ~= "ah" then res.channel = "ah" end
  -- Al vendedor: su precio, sin comisión ni depósito (la casilla sigue mandando en AH y chat)
  res.ahSale, res.ahSaleSource = res.sale, res.saleSource
  if res.channel == "vendor" then res.sale, res.saleSource = res.vendorSale, "vendor" end
  res.revenue = (res.sale or 0) * res.outN
  local ahRevenue = (res.ahSale or 0) * res.outN
  local ahCut = 0
  if res.canChoose then
    -- En la AH: comisión sobre la venta y depósito según la duración (2/8/24 h: 5/20/60%
    -- del precio de vendedor, la fórmula de Classic). El depósito se devuelve si se
    -- vende: no resta del beneficio, solo se arriesga
    local perUnit, cut = ES.Planner.AuctionCosts(ES:VendorSellPrice(res.outID) or 0, { hours = res.hours, neutral = ES:IsNeutralAH() })
    res.cutRate, ahCut = cut, ahRevenue * cut
    if res.channel == "ah" then
      res.cut = ahCut
      res.deposit, res.listings = Calc.Deposit(perUnit, res.outN, Calc.StackSize(res.outID))
    end
  end
  -- Los tres beneficios, para comparar: en la AH, por el chat (sin comisión) y al vendedor
  res.profitAH = ahRevenue - ahCut - res.cost
  res.profitTrade = ahRevenue - res.cost
  res.profitVendor = res.vendorSale and (res.vendorRevenue - res.cost) or nil
  res.profit = res.revenue - res.cut - res.cost
  return res
end
