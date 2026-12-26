local _, ES = ...

-- Lista de la compra: lo que TÚ añades desde una ruta, Ganar dinero o la calculadora
-- (botón "Añadir a la lista de compra"). La enseña la pestaña Lista de compra
-- (ShoppingUI.lua), desde donde se compra con la AH abierta.
--
-- Cada lista guarda sus materiales tal cual al añadirla. Lo que falta de la AH se
-- cuenta al precio del último escaneo si es más nuevo que la lista (CurrentUnit).
-- Lo que tienes se cuenta con tus bolsas: lo que llevas de cada material llena
-- primero la lista del tramo (si la hay) y luego las guardadas, de la más antigua a
-- la más nueva.
--
-- Por personaje: ES.charData.shopping[i] =
--   { t, kind ("route" | "money" | "calc"), key, title, items = { { itemID, need, unit, source } } }
-- y una sola de kind "items": los objetos sueltos que añades tú (Shopping.AddItem)

local Shopping = {}
ES.Shopping = Shopping
local L = ES.L

local MAX_LISTS = 20

function Shopping.Lists()
  local c = ES.charData
  if not c then return {} end
  if type(c.shopping) ~= "table" then c.shopping = {} end
  return c.shopping
end

-- Añade una lista. items = { { itemID, quantity, unit, source } } (se juntan los
-- repetidos; source "craft" no se compra y no entra). opts:
--   key:       si ya hay una lista de ese tipo con esa clave (la ruta de una profesión,
--              el mismo cálculo), se sustituye en vez de duplicarla
--   minusBags: descontar lo que ya llevas (la ruta ya lo descuenta; el lote no)
-- items.conv (Earn.Shopping: los intermedios que fabricas por el camino) se guarda con
-- la lista: lo que llevas de ellos cuenta como su material (Status), como en la ruta.
-- Devuelve la lista, o nil si no hay nada que comprar.
function Shopping.Add(kind, title, items, opts)
  opts = opts or {}
  local merged, order = {}, {}
  for _, it in ipairs(items or {}) do
    if it.itemID and it.source ~= "craft" and (it.quantity or 0) > 0 then
      local m = merged[it.itemID]
      if not m then
        m = { itemID = it.itemID, quantity = 0, cost = 0, source = it.source or "ah" }
        merged[it.itemID] = m
        order[#order + 1] = m
      end
      m.quantity = m.quantity + it.quantity
      m.cost = m.cost + (it.unit or 0) * it.quantity
    end
  end
  local list = { t = time(), kind = kind, key = opts.key, title = title, items = {}, conv = items and items.conv }
  for _, m in ipairs(order) do
    -- (lo que llevas no se resta aquí: se cuenta al enseñarla, ver Status)
    local need = math.ceil(m.quantity - 0.001)
    if need > 0 then
      list.items[#list.items + 1] = { itemID = m.itemID, need = need, unit = m.cost / m.quantity, source = m.source }
    end
  end
  if #list.items == 0 then return nil end
  local lists = Shopping.Lists()
  if opts.key then
    for i = #lists, 1, -1 do
      if lists[i].kind == kind and lists[i].key == opts.key then table.remove(lists, i) end
    end
  end
  lists[#lists + 1] = list
  while #lists > MAX_LISTS do
    -- (la de los objetos sueltos no: suele ser la más antigua y no la hizo ningún botón)
    table.remove(lists, lists[1].kind == "items" and 2 or 1)
  end
  return list
end

---------------------------------------------------------------------------
-- Objetos sueltos (openspec shopping-any-item; Discord, LadyXan: Bronze Tube para una
-- misión, Big Iron Fishing Pole): cualquier objeto con su cantidad, sin receta. Van
-- todos en una lista más, que se compra como las otras (AH, vendedor). Lo de la AH no
-- guarda precio (unit nil, t = 0): cuenta siempre el del último escaneo
---------------------------------------------------------------------------
local MAX_NEED = 9999

local function ItemsList()
  for _, list in ipairs(Shopping.Lists()) do
    if list.kind == "items" then return list end
  end
end

-- Añade `qty` (1 por defecto) de un objeto; si ya estaba, se suman. Devuelve su línea
function Shopping.AddItem(itemID, qty)
  if type(itemID) ~= "number" or not ES.charData then return nil end
  qty = math.max(1, math.floor(tonumber(qty) or 1))
  local list = ItemsList()
  if not list then
    list = { t = 0, kind = "items", key = "items", title = L["Objetos sueltos"], items = {} }
    local lists = Shopping.Lists()
    lists[#lists + 1] = list
  end
  local item
  for _, it in ipairs(list.items) do if it.itemID == itemID then item = it end end
  if not item then
    item = { itemID = itemID, need = 0 }
    list.items[#list.items + 1] = item
  end
  item.need = math.min(MAX_NEED, item.need + qty)
  -- De dónde, como la Calculadora: lo más barato entre el vendedor y la AH
  local _, source = ES.Calc.AutoCost(itemID, item.need, ES:CurrentScan())
  item.source = source or "ah"
  item.unit = item.source == "vendor" and ES.Data.VendorPrices[itemID] or nil
  return item
end

-- Los − y + de su fila (para quitarlo del todo, la ✕)
function Shopping.StepItem(item, delta)
  item.need = math.max(1, math.min(MAX_NEED, item.need + delta))
end

---------------------------------------------------------------------------
-- Buscar un objeto por su nombre: los de los datos del addon (en su idioma y en inglés)
-- y todo lo del último escaneo. El juego no busca por nombre, y de lo escaneado que no
-- está en los datos (Big Iron Fishing Pole) solo sabe el nombre si lo tiene cargado: el
-- resto se carga por tandas mientras escribes (LoadNames), nunca todo de golpe
---------------------------------------------------------------------------
local LOAD_BATCH, LOAD_GAP, LOAD_TRIES = 50, 0.1, 30
local MIN_QUERY, MAX_FOUND = 2, 8
local index -- { ids, lows, lang, missing, at, waiting, tries }

local function Cached(id)
  local f = C_Item and C_Item.IsItemDataCachedByID
  if not f then return false end
  local ok, yes = pcall(f, id)
  return ok and yes == true
end

local function AddName(idx, id)
  local name, en = ES:DataItemName(id), ES.Data.ItemNames[id]
  if not name and Cached(id) then name = (ES:GetItemData(id)) end
  if not name then return false end
  local low = name:lower()
  if en and en ~= name then low = low .. "\n" .. en:lower() end
  idx.ids[#idx.ids + 1], idx.lows[#idx.lows + 1] = id, low
  return true
end

local function NameIndex()
  if index and index.lang == ES.lang then return index end
  index = { ids = {}, lows = {}, lang = ES.lang, missing = {}, at = 0, waiting = {}, tries = {} }
  for id in pairs(ES.Data.ItemNames) do AddName(index, id) end
  local scan = ES:CurrentScan()
  for id in pairs(scan and scan.items or {}) do
    if type(id) == "number" and not ES.Data.ItemNames[id] and not AddName(index, id) then
      index.missing[#index.missing + 1] = id
    end
  end
  return index
end

-- ¿Quedan nombres por cargar?
local function Loading(idx)
  return C_Item ~= nil and C_Item.RequestLoadItemDataByID ~= nil and C_Item.IsItemDataCachedByID ~= nil
    and (idx.at < #idx.missing or #idx.waiting > 0)
end

-- Carga los nombres que faltan, por tandas, mientras `active()` (el buscador tiene el
-- foco). `onChange()` cuando llegan nombres o se acaba
function Shopping.LoadNames(active, onChange)
  local idx = NameIndex()
  if idx.running or not Loading(idx) then return end
  idx.running = true
  local function Tick()
    if idx ~= index or not active() then idx.running = nil return end
    local added, waiting = false, {}
    for _, id in ipairs(idx.waiting) do
      if Cached(id) then
        added = AddName(idx, id) or added
      else
        idx.tries[id] = (idx.tries[id] or 0) + 1
        if idx.tries[id] < LOAD_TRIES then waiting[#waiting + 1] = id end
      end
    end
    for _ = 1, LOAD_BATCH do
      local id = idx.missing[idx.at + 1]
      if not id then break end
      idx.at = idx.at + 1
      waiting[#waiting + 1] = id
      pcall(C_Item.RequestLoadItemDataByID, id)
    end
    idx.waiting = waiting
    local more = Loading(idx)
    idx.running = more or nil
    if added or not more then onChange() end
    if more then C_Timer.After(LOAD_GAP, Tick) end
  end
  Tick()
end

-- (al cerrar la página: unos miles de nombres)
function Shopping.DropNameIndex() index = nil end

-- ¿Seguro que no se puede comprar? (ligado al recogerlo o de misión, y ni en la AH ni de un
-- vendedor conocido). Solo se sabe de lo que el juego ya tiene cargado
local function NotForSale(id, scan)
  if ES.Data.VendorPrices[id] or (scan and scan.items and scan.items[id]) then return false end
  local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local bind = GetInfo and select(14, GetInfo(id))
  return bind == 1 or bind == 4
end

local function Find(idx, query)
  local found = {}
  for i, low in ipairs(idx.lows) do
    local at = low:find(query, 1, true)
    if at then
      found[#found + 1] = { id = idx.ids[i], low = low, starts = at == 1 or low:sub(at - 1, at - 1) == "\n" }
    end
  end
  table.sort(found, function(a, b)
    if a.starts ~= b.starts then return a.starts end
    if a.low ~= b.low then return a.low < b.low end
    return a.id < b.id
  end)
  local out, scan = {}, ES:CurrentScan()
  for _, e in ipairs(found) do
    if #out >= MAX_FOUND then break end
    if not NotForSale(e.id, scan) then out[#out + 1] = e.id end
  end
  return out
end

-- Lo escrito en el buscador: "bronze tube", "5 bronze tube" o "5x bronze tube". Devuelve
-- los objetos (como mucho MAX_FOUND; nil si aún es corto), la cantidad y si quedan nombres
-- por cargar
function Shopping.Search(text)
  local query = strtrim(text or ""):lower()
  if #query < MIN_QUERY then return nil, 1, false end
  local idx = NameIndex()
  -- (primero tal cual: hay nombres que empiezan por un número, 10 Pound Mud Snapper)
  local out, qty = Find(idx, query), 1
  local n, rest = query:match("^(%d+)%s*x?%s+(.+)$")
  if #out == 0 and n then
    if #rest < MIN_QUERY then return nil, 1, false end
    qty, query = math.max(1, math.min(MAX_NEED, tonumber(n))), rest
    out = Find(idx, query)
  end
  if #out == 0 then
    -- (entero y ya cargado por el juego, aunque no esté en la AH ni en los datos)
    local id = ES.Ledger.ItemIDByName(query)
    if id then out[1] = id end
  end
  return out, qty, Loading(idx)
end

function Shopping.Remove(list)
  local lists = Shopping.Lists()
  for i = #lists, 1, -1 do
    if lists[i] == list then table.remove(lists, i) return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Precio de antes que ya no está: la lista y la ruta empezada guardan el precio de
-- cuando se hicieron, y lo barato pudo venderse después. Discord: la ruta de Cocina
-- pedía 133 Strider Meat a 21c (una subasta mal puesta que ya no estaba) y la lista y
-- el asistente seguían diciendo 21c con todo a 3s21c en la AH. Con un escaneo más
-- nuevo, se compara lo que falta con lo que costaría ahora y se avisa en la fila
---------------------------------------------------------------------------
Shopping.STALE_RATIO = 1.5  -- ahora cuesta al menos un 50 % más por unidad
Shopping.STALE_MIN = 1000   -- y al menos 10s más por lo que falta

-- Precio por unidad de comprar `qty` en la AH con el último escaneo: subiendo por la
-- escalera y, si no hay bastantes, el resto a la mediana (como la ruta). nil si no hay
-- escaneo o no está a la venta
function Shopping.PriceNow(itemID, qty)
  local scan = ES.db and ES:CurrentScan()
  local P = ES.Planner
  local ladder = scan and scan.items and P.Ladder(scan.items[itemID])
  if not ladder or not qty or qty <= 0 then return nil end
  local supply = P.LadderSupply(ladder)
  local fromAH = math.min(qty, supply)
  local median = scan.items[itemID].median or P.MedianPrice(ladder)
  local cost = (fromAH > 0 and (P.LadderCost(ladder, 0, fromAH) or fromAH * median) or 0) + (qty - fromAH) * median
  return cost / qty
end

-- ¿El precio `unit` (de cuando se hizo la lista o se empezó la ruta: `since`, la hora
-- del escaneo o de la lista) se ha quedado viejo para comprar `qty`? Devuelve el
-- precio por unidad de ahora si un escaneo más nuevo lo da bastante más caro
-- (STALE_RATIO y STALE_MIN); si no, nil
function Shopping.StalePrice(itemID, qty, unit, since)
  if not (unit and unit > 0 and qty and qty > 0 and since) then return nil end
  local scan = ES.db and ES:CurrentScan()
  if not (scan and scan.time and scan.time > since) then return nil end
  local now = Shopping.PriceNow(itemID, qty)
  if not now then return nil end
  if now >= unit * Shopping.STALE_RATIO and (now - unit) * qty >= Shopping.STALE_MIN then return now end
  return nil
end

-- Precio por unidad con el que se cuenta lo que falta (fix-shopping-current-prices).
-- La lista guarda el precio de cuando se hizo; con un escaneo más nuevo que eso (el
-- tuyo o el de la comunidad, ES:CurrentScan) cuenta el de ese escaneo para comprar
-- `qty`: Bruno, Calculadora de Gloves of Spell Mastery, la fila decía «AH ~38g 87s/u»
-- con la Mooncloth a 41g 50s en la AH y su escaneo de hacía 3 min. Sin escaneo más
-- nuevo, o si ya no está a la venta, el de la lista. Devuelve precio, y true si es el
-- del escaneo
function Shopping.CurrentUnit(itemID, qty, unit, since)
  local scan = ES.db and ES:CurrentScan()
  if since and scan and scan.time and scan.time > since then
    local now = Shopping.PriceNow(itemID, qty)
    if now then return now, true end
  end
  return unit, false
end

-- Quita un material de una lista (si se queda vacía, se quita la lista)
function Shopping.RemoveItem(list, itemID)
  for i = #list.items, 1, -1 do
    if list.items[i].itemID == itemID then table.remove(list.items, i) end
  end
  if #list.items == 0 then Shopping.Remove(list) end
end

---------------------------------------------------------------------------
-- Lista de una ruta empezada, calculada al vuelo (no se añade a mano): por tramos
-- (por defecto, Planner.Phase) lo del tramo en el que estás con su colchón; con
-- "Ruta entera", todo lo que pide la ruta desde tu nivel. Lo que llevas se cuenta
-- al enseñarla (Status)
---------------------------------------------------------------------------
function Shopping.ByPhase(profKey)
  local s = ES.db and ES.db.prof and ES.db.prof[profKey]
  return not (s and s.byPhase == false)
end

-- Fuente y precio de un material según la ruta (en los dos sitios, donde va la mayor
-- parte; el vendedor, si te cobra menos: Planner.BuySource)
local function SourceOf(plan, itemID)
  local found = ES.Planner.BuySource(plan, itemID)
  if found then return found.source, found.unit end
  return (ES.Data.VendorPrices and ES.Data.VendorPrices[itemID]) and "vendor" or "ah", 0
end

-- ¿Quitaste de la Lista de compra la de esta ruta empezada (su ✕)? Se guarda con la
-- ruta (settings.shopHidden = lock.started): una ruta nueva vuelve a tener su lista, y
-- se recupera desde la fila "Lista de compra" de la vista Materiales de la ruta
function Shopping.RouteListHidden(profKey)
  local s = ES.db and ES.db.prof and ES.db.prof[profKey]
  local lock = ES.RouteLock and ES:RouteLock(profKey)
  return s ~= nil and lock ~= nil and s.shopHidden ~= nil and s.shopHidden == lock.started
end

function Shopping.SetRouteListHidden(profKey, hidden)
  local s = ES.db.prof[profKey]
  local lock = ES:RouteLock(profKey)
  if not (s and lock) then return end
  s.shopHidden = hidden and lock.started or nil
end

-- Lista de la ruta empezada de una profesión (del tramo o de la ruta entera), o nil
function Shopping.PhaseList(profKey)
  local lock = ES.RouteLock and ES:RouteLock(profKey)
  if not lock or lock.completed then return nil end
  if Shopping.RouteListHidden(profKey) then return nil end
  local plan = ES:LockedPlan(profKey)
  local data = ES.Data[profKey]
  if not (plan and data) then return nil end
  local level = math.max(plan.from, ES:GetProfessionSkill(data.skillLine) or plan.from)
  -- (conv: lo ya convertido cuenta como su material, como en Materiales: ver Status)
  -- (pricesTime: el escaneo de los precios de la ruta, para StalePrice)
  local list = { t = 0, kind = "phase", key = profKey, live = true, items = {}, conv = ES.Planner.Conversions(plan, level),
    pricesTime = lock.scanTime }
  -- (la misma regla que Materiales y la ventana del vendedor: Planner.RouteNeed)
  -- (upTo: con ruta entera, hasta dónde compra si la para una receta por conseguir)
  local wanted, phase, upTo = ES.Planner.RouteNeed(profKey, plan, level) -- [itemID] = { need, expected }
  if Shopping.ByPhase(profKey) then
    if not phase then return nil end
    list.phase = phase
    list.title = string.format(phase.trip and L["%s: viaje %d-%d"] or L["%s: tramo %d-%d"], ES:ProfLabel(profKey), phase.from, phase.batchTo or phase.to)
      .. (phase.batchTo and L[" · por tandas (en verde)"] or "")
  else
    list.whole = true
    list.title = string.format(L["%s: ruta %d-%d"], ES:ProfLabel(profKey), level, upTo or lock.to)
  end
  for itemID, w in pairs(wanted) do
    local source, unit = SourceOf(plan, itemID)
    -- (un pergamino trae su fuente y su precio: Planner.AddRouteScrolls)
    if w.source then source, unit = w.source, w.unit or unit end
    list.items[#list.items + 1] = { itemID = itemID, need = w.need, expected = w.expected, unit = unit, source = source,
      recipe = w.recipe }
  end
  table.sort(list.items, function(a, b) return a.need * (a.unit or 0) > b.need * (b.unit or 0)
    or (a.need * (a.unit or 0) == b.need * (b.unit or 0) and a.itemID < b.itemID) end)
  return #list.items > 0 and list or nil
end

-- Tramo nuevo en la lista de una ruta por tramos: al pasar de tramo la lista cambia sola
-- y parecía que "añadía cosas" (informe de un jugador). La fila de aviso sale en la
-- Lista de compra hasta que la has visto (Shopping.SeePhase, al cerrarla). Lo visto se
-- guarda con la ruta (settings.shopSeen = { started = lock.started, phase }); la primera
-- vez no se avisa: empezar la ruta ya dice "Añadido a la lista de compra"
local function PhaseKey(phase)
  local first = phase.steps and phase.steps[1]
  -- (el mismo tramo aunque subas dentro de él, como ES:PhaseNotices)
  return (first and first.from or phase.from) .. ":" .. (phase.batchTo or phase.to)
end

local function SeenState(list)
  if not (list and list.live and list.phase and not list.whole) then return nil end
  local s = ES.db and ES.db.prof and ES.db.prof[list.key]
  local lock = ES.RouteLock and ES:RouteLock(list.key)
  if not (s and lock) then return nil end
  return s, lock
end

-- ¿Es nuevo el tramo de esta lista (aún no lo has visto en la Lista de compra)?
function Shopping.NewPhase(list)
  local s, lock = SeenState(list)
  if not s then return false end
  local key, seen = PhaseKey(list.phase), s.shopSeen
  if type(seen) ~= "table" or seen.started ~= lock.started then
    s.shopSeen = { started = lock.started, phase = key }
    return false
  end
  return seen.phase ~= key
end

function Shopping.SeePhase(list)
  local s, lock = SeenState(list)
  if s then s.shopSeen = { started = lock.started, phase = PhaseKey(list.phase) } end
end

-- Las listas de todas las rutas empezadas
function Shopping.PhaseLists()
  local out = {}
  for _, p in ipairs(ES.PROFESSIONS or {}) do
    local list = ES.Data[p.key] and Shopping.PhaseList(p.key)
    if list then out[#out + 1] = list end
  end
  return out
end

-- Lista del lote empezado de Ganar dinero (Earn.ActiveBatch), calculada al vuelo como la de la
-- ruta: lo que compran las fabricaciones que le quedan a cada línea (lo ya fabricado no
-- pide nada), juntando el mismo material de varias líneas y redondeando una vez al
-- final, y una de cada estación de campamento que le falte (Earn.BatchStations). Lo que
-- llevas de sus intermedios cuenta como su material (conv). nil sin lote
-- o sin nada que comprar
function Shopping.BatchList()
  local batch = ES.Earn and ES.Earn.ActiveBatch and ES.Earn.ActiveBatch()
  if not batch then return nil end
  local need, order, crafted, craftedOf = {}, {}, {}, {}
  for _, line in ipairs(batch.lines) do
    local left = ES.Earn.BatchLeft(line)
    if left > 0 then
      for _, b in ipairs(line.buy) do
        if type(b) == "table" and type(b.itemID) == "number" and type(b.per) == "number" and b.per > 0 then
          local n = need[b.itemID]
          if not n then
            n = { itemID = b.itemID, need = 0, cost = 0, source = b.source == "vendor" and "vendor" or "ah" }
            need[b.itemID] = n
            order[#order + 1] = n
          end
          n.need = n.need + b.per * left
          n.cost = n.cost + (tonumber(b.unit) or 0) * b.per * left
          -- Paga hasta (Earn.PayUpTo): el más bajo de las líneas que aún lo piden
          local max = tonumber(b.max)
          if max and n.source == "ah" then n.max = math.min(n.max or math.huge, max) end
        end
      end
      for _, m in ipairs(line.made) do
        if type(m) == "table" and type(m.itemID) == "number" and type(m.per) == "number" then
          local r = ES:RecipeByID(m.recipeID)
          if r and r.r and r.out then
            local c = craftedOf[m.itemID]
            if not c then
              c = { itemID = m.itemID, recipe = r, quantity = 0 }
              craftedOf[m.itemID] = c
              crafted[#crafted + 1] = c
            end
            c.quantity = c.quantity + m.per * left
          end
        end
      end
    end
  end
  local list = { t = batch.started, kind = "batch", key = "batch", live = true, batch = true,
    title = L["Lote de Ganar dinero"], items = {}, pricesTime = batch.scanTime }
  for _, n in ipairs(order) do
    local q = math.ceil(n.need - 0.001)
    if q > 0 then
      list.items[#list.items + 1] = { itemID = n.itemID, need = q, unit = n.cost / n.need, source = n.source, max = n.max }
    end
  end
  -- (un jugador, 23-12: el Tanning Rack salía en la lista de antes de empezar, Earn.Shopping,
  -- y desaparecía al empezar el lote)
  for _, st in ipairs(ES.Earn.BatchStations(batch)) do
    list.items[#list.items + 1] = { itemID = st.itemID, need = 1, unit = st.unit, source = "ah" }
  end
  table.sort(list.items, function(a, b) return a.need * (a.unit or 0) > b.need * (b.unit or 0)
    or (a.need * (a.unit or 0) == b.need * (b.unit or 0) and a.itemID < b.itemID) end)
  if #crafted > 0 then
    for _, c in ipairs(crafted) do c.quantity = math.ceil(c.quantity - 0.001) end
    list.conv = ES.Planner.Conversions({ crafted = crafted })
    list.crafted = crafted
  end
  return #list.items > 0 and list or nil
end

-- Estado de toda la lista:
--   { lists = { { list, items = { { it, bought (lo que llevas para ella), left,
--       converted (de bought, lo que viene de lo ya convertido; en las de ruta y las que
--         traen sus intermedios, list.conv), convertedFrom ({ { itemID del intermedio,
--         n de ellos, units del material } }),
--       mail (de bought, lo comprado en la AH que sigue en el correo),
--       stale (precio por unidad de ahora si ya no está el de la lista: StalePrice),
--       unit (precio por unidad con el que se cuenta lo que falta: CurrentUnit),
--       repriced (true si unit es el del último escaneo y no el de la lista) } }, done, total, cost } },
--     done, total (materiales), cost (lo que falta, al precio del último escaneo si es
--       más nuevo que la lista; si no, al de cuando se añadió),
--     bySource = { ah = { done, total, cost }, vendor = { ... } } }
function Shopping.Status()
  local res = { lists = {}, done = 0, total = 0, cost = 0,
    bySource = { ah = { done = 0, total = 0, cost = 0 }, vendor = { done = 0, total = 0, cost = 0 } } }
  -- Lo que llevas de cada material y lo comprado en la AH que aún está en el correo
  -- (Ledger.OnWay), que se va repartiendo entre las listas. Dos montones: primero se
  -- gastan las bolsas y después el correo, y la fila dice cuánto salió del correo (un
  -- "tienes 70 de 70" sin tener ninguno en las bolsas no se entendía)
  local bags, mail = {}, {}
  local function Left(itemID)
    if bags[itemID] == nil then
      bags[itemID] = ES:ItemCount(itemID) or 0
      mail[itemID] = ES.Ledger and ES.Ledger.OnWay and ES.Ledger.OnWay(itemID) or 0
    end
    return bags[itemID] + mail[itemID]
  end
  -- Gasta n (ya comprobado que hay): devuelve cuántas salieron del correo
  local function Spend(itemID, n)
    local fromBags = math.min(bags[itemID], n)
    bags[itemID] = bags[itemID] - fromBags
    mail[itemID] = mail[itemID] - (n - fromBags)
    return n - fromBags
  end
  local function Take(itemID, need)
    local n = math.min(Left(itemID), need)
    return n, Spend(itemID, n)
  end
  -- Lo que falta de un material de una ruta, de lo ya convertido (conv =
  -- Planner.Conversions; used = intermedios ya gastados así en esa lista): los
  -- intermedios que se cuentan se quitan de lo que llevas, para que no valgan también
  -- en otra lista (Discord: 108 Lesser Magic Essence convertidas no contaban como las 36
  -- Greater de la ruta y la lista volvía a pedirlas)
  -- from: si se da, apunta de qué intermedios sale ({ itemID, n intermedios, units })
  local function TakeConverted(conv, used, itemID, need, from)
    local got = 0
    for _, x in ipairs(conv.inside[itemID] or {}) do
      if got >= need then break end
      local top, per = x[1], x[2]
      local avail = math.min(math.max(0, Left(top) - (conv.reserved[top] or 0)),
        (conv.cap[top] or math.huge) - (used[top] or 0))
      local units = math.min(need - got, math.floor(avail * per + 0.001))
      if units > 0 then
        local spend = math.min(avail, math.ceil(units / per - 0.001))
        Spend(top, spend) -- (lo convertido no se marca como correo: ya dice "de lo convertido")
        used[top] = (used[top] or 0) + spend
        got = got + units
        if from then from[#from + 1] = { itemID = top, n = spend, units = units } end
      end
    end
    return got
  end
  local function AddList(list)
    local s = { list = list, items = {}, done = 0, total = 0, cost = 0 }
    -- (primero lo que llevas tal cual de todos sus materiales; después, lo convertido)
    local have, fromMail = {}, {}
    for i, it in ipairs(list.items) do have[i], fromMail[i] = Take(it.itemID, it.need) end
    local converted, used, from = {}, {}, {}
    if list.conv then
      for i, it in ipairs(list.items) do
        from[i] = {}
        converted[i] = TakeConverted(list.conv, used, it.itemID, it.need - have[i], from[i])
        have[i] = have[i] + converted[i]
      end
    end
    for i, it in ipairs(list.items) do
      local missing = it.need - have[i]
      s.items[#s.items + 1] = { it = it, bought = have[i], left = missing,
        converted = (converted[i] or 0) > 0 and converted[i] or nil,
        convertedFrom = from[i] and #from[i] > 0 and from[i] or nil,
        mail = fromMail[i] > 0 and fromMail[i] or nil,
        -- (lo de la AH con un escaneo más nuevo que lo da bastante más caro: StalePrice)
        stale = it.source ~= "vendor" and missing > 0
          and Shopping.StalePrice(it.itemID, missing, it.unit, list.pricesTime or list.t) or nil }
      -- (lo de la AH, al precio del último escaneo si es más nuevo que la lista: CurrentUnit)
      local e = s.items[#s.items]
      e.unit, e.repriced = it.unit or 0, nil
      if it.source ~= "vendor" and missing > 0 then
        local u, fromScan = Shopping.CurrentUnit(it.itemID, missing, it.unit, list.pricesTime or list.t)
        e.unit = u or 0
        e.repriced = fromScan or nil
        -- (Discord 19-12: «my shopping list always says 0c each». Ni la lista ni el último
        -- escaneo tienen precio: «sin precio», no 0c, que parece gratis y esconde el fallo)
        if e.unit <= 0 then e.noPrice = true end
      end
      s.total = s.total + 1
      local src = res.bySource[it.source == "vendor" and "vendor" or "ah"]
      if e.noPrice then
        s.noPrice = (s.noPrice or 0) + 1
        src.noPrice = (src.noPrice or 0) + 1
      end
      if missing == 0 then s.done = s.done + 1 else s.cost = s.cost + missing * e.unit end
      -- (y por dónde se compra: el panel de la AH solo cuenta lo de la AH)
      src.total = src.total + 1
      if missing == 0 then src.done = src.done + 1 else src.cost = src.cost + missing * e.unit end
    end
    res.lists[#res.lists + 1] = s
    res.done, res.total, res.cost = res.done + s.done, res.total + s.total, res.cost + s.cost
    if s.noPrice then res.noPrice = (res.noPrice or 0) + s.noPrice end
  end
  -- Rutas por tramos: su lista viva va primero y la guardada de la ruta entera no sale
  local phased = {}
  for _, list in ipairs(Shopping.PhaseLists()) do
    phased[list.key] = true
    AddList(list)
  end
  -- El lote empezado de Ganar dinero, al lado de las rutas
  local batchList = Shopping.BatchList()
  if batchList then AddList(batchList) end
  -- Las guardadas, de la más antigua a la más nueva. La de una ruta ya acabada (la
  -- profesión llegó a su objetivo) se quita sola: no queda nada que comprar para ella
  local lists = Shopping.Lists()
  for i = #lists, 1, -1 do
    if lists[i].kind == "route" and Shopping.RouteDone(lists[i].key) then table.remove(lists, i) end
  end
  local loose -- (los objetos sueltos: Shopping.AddItem)
  for _, list in ipairs(lists) do
    if list.kind == "items" then loose = list
    elseif not (list.kind == "route" and phased[list.key]) then AddList(list) end
  end
  -- Los objetos sueltos, arriba (debajo de una ruta larga no se veía lo que acabas de
  -- añadir); lo que llevas, antes para las rutas y las demás listas
  if loose then
    AddList(loose)
    table.insert(res.lists, 1, table.remove(res.lists))
  end
  return res
end

-- ¿Pide este objeto la Lista de compra o una ruta empezada? Lo usa el aviso de la compra
-- en la AH (Ledger.AddOnWay): antes salía con todo lo que comprabas, también lo que no
-- tenía nada que ver (Stonescale Eel sin ruta ni lista). Cuenta: las listas guardadas,
-- la del tramo (o la ruta entera) de cada ruta empezada, y lo que la ruta empezada pide
-- en cualquier tramo aunque su lista esté quitada: lo que compra, lo que fabrica (sus
-- intermedios, que valen como su material) y sus pergaminos
function Shopping.Wants(itemID)
  if not itemID then return false end
  for _, list in ipairs(Shopping.Lists()) do
    for _, it in ipairs(list.items or {}) do
      if it.itemID == itemID then return true end
    end
  end
  for _, list in ipairs(Shopping.PhaseLists()) do
    for _, it in ipairs(list.items) do
      if it.itemID == itemID then return true end
    end
  end
  -- (el lote empezado: lo que compra y sus intermedios, aunque ya no le falte)
  local batch = ES.Earn and ES.Earn.ActiveBatch and ES.Earn.ActiveBatch()
  for _, line in ipairs(batch and batch.lines or {}) do
    if type(line.station) == "table" and line.station.itemID == itemID then return true end
    for _, b in ipairs(line.buy) do
      if type(b) == "table" and b.itemID == itemID then return true end
    end
    for _, m in ipairs(line.made) do
      if type(m) == "table" and m.itemID == itemID then return true end
    end
  end
  for _, p in ipairs(ES.PROFESSIONS or {}) do
    local lock = ES.Data[p.key] and ES.RouteLock and ES:RouteLock(p.key)
    local plan = lock and not lock.completed and ES:LockedPlan(p.key)
    if plan then
      for _, e in ipairs(plan.shopping or {}) do
        if e.itemID == itemID then return true end
      end
      for _, c in ipairs(plan.crafted or {}) do
        if c.itemID == itemID then return true end
      end
      for _, st in ipairs(plan.steps or {}) do
        if st.recipe and st.recipe.scroll == itemID then return true end
      end
    end
  end
  return false
end

-- ¿Ha terminado la ruta de esta profesión? (ruta empezada y completada, o tu nivel ya
-- llega al objetivo)
function Shopping.RouteDone(profKey)
  local data = profKey and ES.Data[profKey]
  if not data then return false end
  local lock = ES.RouteLock and ES:RouteLock(profKey)
  if lock and lock.completed then return true end
  local rank = data.skillLine and ES:GetProfessionSkill(data.skillLine)
  local target = lock and lock.to or (ES.ProfessionTarget and ES:ProfessionTarget(profKey))
  return rank ~= nil and target ~= nil and rank >= target
end

-- Lo siguiente que comprar en la AH: el material `current` si aún falta (la compra se
-- recorta a las baratas: se vuelve a pulsar para el resto); si no, el primero que
-- falte después de él, y si no, el primero. Devuelve itemID, cuántos, precio por unidad y,
-- si solo lo pide el lote de Ganar dinero, hasta cuánto pagar (Earn.PayUpTo)
function Shopping.NextToBuy(status, current)
  local list = {}
  for _, s in ipairs(status.lists) do
    for _, e in ipairs(s.items) do
      if e.it.source == "ah" and e.left > 0 then list[#list + 1] = e end
    end
  end
  if #list == 0 then return nil end
  local pick, start = nil, 1
  for i, e in ipairs(list) do
    if e.it.itemID == current then pick = pick or e start = i + 1 end
  end
  pick = pick or list[start] or list[1]
  -- (si el mismo material está en dos listas, se compra lo de todas juntas)
  local left, max = 0, pick.it.max
  for _, e in ipairs(list) do
    if e.it.itemID == pick.it.itemID then
      left = left + e.left
      -- (también lo pide otra lista: sin tope, la compra es de todas)
      max = e.it.max and max and math.min(max, e.it.max) or nil
    end
  end
  return pick.it.itemID, left, pick.it.unit, max
end

-- Cuántos materiales de la AH faltan (para el botón de la AH)
function Shopping.PendingAH()
  local n = 0
  for _, s in ipairs(Shopping.Status().lists) do
    for _, e in ipairs(s.items) do
      if e.it.source == "ah" and e.left > 0 then n = n + 1 end
    end
  end
  return n
end
