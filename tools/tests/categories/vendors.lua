-- Vendedores e instructores: comprar justo lo que falta y aprender con un clic

-- Un material de la lista de compra (la de la ruta entera) que se compra al vendedor
local function VendorMaterial()
  local best
  for _, s in ipairs(ES.Shopping.Status().lists) do
    for _, e in ipairs(s.items) do
      if e.it.source == "vendor" and (not best or e.it.itemID < best) then best = e.it.itemID end
    end
  end
  return best
end

-- La ruta de Sastrería de 1 a 125, con la lista de la ruta entera (no por tramos)
local function TailoringRoute()
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  local page = StartRoute("Tailoring", 1, 125)
  return page, LearnRouteRecipes("Tailoring") -- (sin esperar a una receta de vendedor)
end

test("vendedor abierto sin ruta: ventana sin errores", function()
  OpenMerchant({ { item = 2320, price = 10 }, { item = 2324, price = 25 } })
  ES.VendorShop:Refresh()
  expect_eq(#ES.VendorShop:List(), 0, "sin ruta ni lista no hay nada que comprar")
  CloseMerchant()
end, { state = "scan" })

test("vendedor abierto: ofrece justo lo que falta y lo compra", function()
  TailoringRoute()
  local itemID = VendorMaterial()
  expect(itemID, "la ruta de Sastrería no pide nada de vendedor")
  local list
  OpenMerchant({ { item = itemID, price = ES.Data.VendorPrices[itemID] } })
  list = ES.VendorShop:List()
  local e = expect(list[1], "el vendedor no ofrece %d", itemID)
  expect_eq(e.itemID, itemID, "material")
  BAGS[itemID] = 1
  list = ES.VendorShop:List()
  e = list[1]
  expect_eq(e.qty, e.need - 1, "con 1 en las bolsas, lo que falta")
  ES.VendorShop:Buy(e)
  RunTimers()
  expect_eq(BAGS[itemID], e.need, "unidades tras comprar")
  local again = ES.VendorShop:List()[1]
  expect_eq(again and again.qty, 0, "tras comprar ya no falta nada")
  note("material %d: pedía %d", itemID, e.need)
end, { state = "scan" })

test("lista de la Calculadora con materiales «AH»: el vendedor que los vende los ofrece", function()
  -- (Discord, 0.78.0: Calculadora de Iron Oven ×300, con Simple Flour y Refreshing Spring
  -- Water marcados «AH» porque la AH estaba igual o 1c más barata; el vendedor los vendía
  -- y la ventana junto a él no salía: solo miraba lo marcado «vendedor»)
  local FLOUR, WATER, SPICES = 10284, 159, 3713
  ES.Shopping.Add("calc", "Iron Oven", {
    { itemID = FLOUR, quantity = 3000, unit = 162, source = "ah" },
    { itemID = WATER, quantity = 1500, unit = 4, source = "ah" },
    { itemID = SPICES, quantity = 1148, unit = 130, source = "ah" },
  })
  OpenMerchant({ { item = FLOUR, price = 162 }, { item = WATER, price = 21, batch = 5 } })
  local got = {}
  for _, e in ipairs(ES.VendorShop:List()) do got[e.itemID] = e end
  expect(got[FLOUR], "no ofrece la Simple Flour de la lista de la Calculadora")
  expect(got[WATER], "no ofrece la Refreshing Spring Water de la lista de la Calculadora")
  expect_eq(got[FLOUR] and got[FLOUR].need, 3000, "Simple Flour que pide")
  expect(not got[SPICES], "ofrece algo que este vendedor no vende")
  CloseMerchant()
end, { state = "scan" })

test("vendedor que también vende un pergamino que la ruta compra en la AH: no lo propone", function()
  -- (spec route-shopping-mode: el pergamino de la Bolsa roja de lana, a 1c en la AH, va
  -- a la Lista de compra con la AH; el vendedor de recetas no lo ofrece)
  local RED_BAG_SCROLL = 5772
  ES.db.scans[ES:RealmKey()].items[RED_BAG_SCROLL] = { listings = 1, quantity = 1, minUnit = 1, avgUnit = 1, median = 1, ladder = { 1, 1 } }
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 100, 175)
  LearnRouteRecipes("Tailoring") -- (la Bolsa de componentes de lana, de vendedor, pararía la compra en 100)
  local scroll
  for _, s in ipairs(ES.Shopping.Status().lists) do
    for _, e in ipairs(s.items) do if e.it.itemID == RED_BAG_SCROLL then scroll = e end end
  end
  expect(scroll, "la lista no pide el pergamino de la Bolsa roja de lana: la prueba no prueba nada")
  OpenMerchant({ { item = RED_BAG_SCROLL, price = 500 } })
  for _, e in ipairs(ES.VendorShop:List()) do
    expect(e.itemID ~= RED_BAG_SCROLL, "la ventana del vendedor propone el pergamino que la ruta compra en la AH")
  end
  CloseMerchant()
end, { state = "scan" })

test("vendedor que vende por lotes: compra lotes enteros", function()
  TailoringRoute()
  local itemID = VendorMaterial()
  expect(itemID, "sin material de vendedor")
  OpenMerchant({ { item = itemID, price = 50, batch = 5 } })
  local e = expect(ES.VendorShop:List()[1], "no lo ofrece")
  expect_eq(e.qty % 5, 0, "lotes de 5")
  expect(e.qty >= e.need, "compra %d y faltan %d", e.qty, e.need)
end, { state = "scan" })

-- Un material de vendedor de la ruta de Sastrería, vendido de 5 en 5, con lo que llevas
-- puesto para que falte un número que no es de 5 en 5 (openspec buy-exact-vendor-batches)
local function BatchMaterial()
  TailoringRoute()
  local itemID = expect(VendorMaterial(), "sin material de vendedor")
  OpenMerchant({ { item = itemID, price = 50, batch = 5 } })
  local e = expect(ES.VendorShop:List()[1], "no lo ofrece")
  BAGS[itemID] = (e.need % 5 == 0) and 2 or 0
  e = ES.VendorShop:List()[1]
  local left = e.need - BAGS[itemID]
  expect(left % 5 ~= 0, "faltan %d: múltiplo de 5, la prueba no prueba nada", left)
  return itemID, e, left
end

-- Ninguna compra pidió con cantidad un lote o más (con la lectura en lotes, de más)
local function NoBigCalls(itemID)
  for _, b in ipairs(BOUGHT) do
    if b.itemID == itemID then expect(not b.n or b.n < 5, "BuyMerchantItem(i, %d) de uno de 5 en 5", b.n or 0) end
  end
end

test("por lotes, el juego da sueltas: compra justo lo que falta", function()
  local itemID, e, left = BatchMaterial()
  local have = BAGS[itemID]
  ES.VendorShop:Buy(e)
  RunTimers(300)
  expect_eq(BAGS[itemID], have + left, "unidades tras comprar (faltaban " .. left .. ")")
  NoBigCalls(itemID)
  expect_eq(ES.VendorShop.loose, true, "aprendió que se vende suelto")
  expect_eq(ES.db.vendorLoose, true, "y lo guarda")
  local again = ES.VendorShop:List()[1]
  expect_eq(again and again.qty, 0, "tras comprar ya no falta nada")
end, { state = "scan" })

test("por lotes, el juego cuenta lotes: compra lotes enteros, nunca de más", function()
  MERCHANT_BUY_IN_BATCHES = true
  local itemID, e, left = BatchMaterial()
  local have = BAGS[itemID]
  ES.VendorShop:Buy(e)
  RunTimers(300)
  expect_eq(BAGS[itemID], have + math.ceil(left / 5) * 5, "unidades tras comprar (faltaban " .. left .. ")")
  NoBigCalls(itemID)
  expect_eq(ES.VendorShop.loose, false, "aprendió que no se vende suelto")
  -- Otra compra en la sesión: ya no prueba, va en lotes
  BAGS[itemID] = have + 2
  local n = #BOUGHT
  ES.VendorShop:Buy(ES.VendorShop:List()[1])
  RunTimers(300)
  expect_eq((BAGS[itemID] - have - 2) % 5, 0, "en lotes")
  for i = n + 1, #BOUGHT do expect(BOUGHT[i].n == nil, "volvió a probar con BuyMerchantItem(i, %d)", BOUGHT[i].n or 0) end
end, { state = "scan" })

test("por lotes, ya se sabe que da sueltas: la fila dice lo justo y lo compra el asistente", function()
  ES.db.vendorLoose = true
  local itemID, e, left = BatchMaterial()
  expect_eq(e.qty, left, "la fila compra lo que falta")
  expect_eq(e.cost, math.ceil(left * 50 / 5), "y cuesta eso")
  -- (el asistente: BuyExact, lo que falta de la fila)
  local have = BAGS[itemID]
  local bought = ES.VendorShop:BuyExact({ { itemID = itemID, quantity = left, need = e.need } })
  expect_eq(bought[1] and bought[1].qty, left, "BuyExact compra lo que falta")
  RunTimers(300)
  expect_eq(BAGS[itemID], have + left, "unidades tras comprar")
  NoBigCalls(itemID)
end, { state = "scan" })

test("instructor abierto: apunta los precios que enseña", function()
  -- Un instructor de Sastrería con dos recetas de los datos
  local recipes = {}
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.fee and #recipes < 2 then recipes[#recipes + 1] = { id = id, r = r } end
  end
  local services = {}
  for i, x in ipairs(recipes) do
    services[i] = { name = x.r.nameEN or x.r.name, kind = "available", cost = 1234 + i, skill = x.r.train or 1, spell = x.id }
  end
  GetNumTrainerServices = function() return #services end
  GetTrainerServiceInfo = function(i) local s = services[i] return s.name, "", s.kind end
  GetTrainerServiceCost = function(i) return services[i].cost end
  GetTrainerServiceSkillReq = function(i) return "Tailoring", services[i].skill, true end
  GetTrainerServiceSkillLine = function() return ES:ProfLabel("Tailoring") end -- (en el idioma del cliente)
  GetTrainerServiceItemLink = function() return nil end
  GetTrainerServiceLink = function(i) return "|Hspell:" .. services[i].spell .. "|h[x]|h" end
  GetTrainerServiceTypeFilter = function() return true end
  SetTrainerServiceTypeFilter = function() end
  FireEvent("TRAINER_SHOW")
  RunTimers()
  local fees = ES.db.trainerFees or {}
  local seen = 0
  for _, x in ipairs(recipes) do if fees[x.id] then seen = seen + 1 end end
  note("precios apuntados: %d de %d", seen, #recipes)
  expect_eq(seen, #recipes, "recetas con el precio del instructor")
  FireEvent("TRAINER_CLOSED")
end, { state = "scan" })

-- Filas de compra al vendedor: cada una lleva a quien vende todo lo suyo ------------
-- Discord: First Aid 140-150 (Simple Poultice, Horda) mandaba a Barkeep Morag a por
-- Mild Spices y Bottle of Dalaran Noir; Morag solo vende el Bottle

local MILD_SPICES, DALARAN_NOIR, MORAG = 2678, 2723, 5611
-- Vendedores inventados: A1 de la Alianza; H1, H2, H3 de la Horda
local A1, H1, H2, H3 = 990001, 990002, 990003, 990004

-- Personaje de la Horda con el escaneo de la AH (el escaneo se guarda por reino y
-- bando: hay que elegir el bando antes de arrancar)
local function BootHorde()
  FACTION = "Horde"
  Boot("scan")
end

-- Posiciones simuladas (sin ellas, entre varios vendedores no se elige ninguno): un
-- continente; cada mapa, 10 unidades más allá. Estás en `map` (x, y)
local function MockPositions(map, x, y)
  CreateVector2D = function(a, b) return { x = a, y = b } end
  C_Map = C_Map or {}
  C_Map.GetWorldPosFromMapPos = function(m, v)
    local wx, wy = m * 10 + v.x, v.y
    return 1, { GetXY = function() return wx, wy end }
  end
  UnitPosition = function() return map * 10 + x, y, 0, 1 end
end

-- Materiales inventados: 900001 lo venden A1 y H1; 900002, A1 y H2 (juntos, solo A1);
-- 900003 solo A1; 900004 solo H3; 900005, H3 y H2
local function FakeVendors()
  local N, M = ES.Data.NPCs, ES.Data.MatVendors
  N[A1] = { "Vendedor de la Alianza", "A", 1453, 0.5, 0.5 }
  N[H1] = { "Vendedor de la Horda 1", "H", 1454, 0.4, 0.4 }
  N[H2] = { "Vendedor de la Horda 2", "H", 1454, 0.6, 0.6 }
  N[H3] = { "Vendedor de la Horda 3", "H", 1454, 0.7, 0.7 }
  M[900001], M[900002], M[900003] = { A1, H1 }, { A1, H2 }, { A1 }
  M[900004], M[900005] = { H3 }, { H3, H2 }
end

local function Has(list, x)
  for _, v in ipairs(list or {}) do if v == x then return true end end
  return false
end

local function GroupsText(groups)
  local parts = {}
  for _, g in ipairs(groups) do parts[#parts + 1] = "{" .. table.concat(g, ",") .. "}" end
  return table.concat(parts, " ")
end

test("vendedor de una fila: solo cuentan los de tu bando", function()
  BootHorde()
  MockPositions(1454, 0.5, 0.5)
  FakeVendors()
  -- Solo A1 (Alianza) vende los dos: antes ganaba él y la fila se quedaba sin destino
  local v = ES.Waypoints.VendorFor({ 900001, 900002 })
  expect(v == H1 or v == H2, "la fila lleva a %s, no a un vendedor de la Horda", tostring(v))
end, { boot = false })

test("materiales de vendedor: un grupo por vendedor que los vende", function()
  BootHorde()
  MockPositions(1454, 0.544, 0.68) -- (en la posada de Orgrimmar, al lado de Morag)
  FakeVendors()
  local WP = ES.Waypoints
  local groups = WP.VendorGroups({ MILD_SPICES, DALARAN_NOIR })
  expect_eq(GroupsText(groups), "{2678} {2723}", "Mild Spices y Bottle (nadie vende los dos)")
  local spices = WP.VendorFor(groups[1])
  expect(spices and spices ~= MORAG and Has(WP.Vendors(MILD_SPICES), spices),
    "la fila de Mild Spices lleva a %s, que no las vende", tostring(spices))
  expect(Has(WP.Vendors(DALARAN_NOIR), WP.VendorFor(groups[2])), "la fila del Bottle no lleva a quien lo vende")
  -- Morag vende los dos: una sola fila
  expect_eq(GroupsText(WP.VendorGroups({ DALARAN_NOIR, 2596 })), "{2723,2596}", "dos que vende Morag")
  -- Lo que solo vende la Alianza, aparte y al final, sin destino
  groups = WP.VendorGroups({ 900003, 900004 })
  expect_eq(GroupsText(groups), "{900004} {900003}", "material sin vendedor de la Horda")
  expect_eq(WP.VendorFor(groups[2]), nil, "destino del grupo sin vendedor")
  -- Siempre el mismo reparto
  local ids = { MILD_SPICES, DALARAN_NOIR, 2596, 900001, 900002, 900005 }
  expect_eq(GroupsText(WP.VendorGroups(ids)), GroupsText(WP.VendorGroups(ids)), "dos llamadas iguales")
  note("%s", GroupsText(WP.VendorGroups(ids)))
end, { boot = false })

test("materiales de vendedor: lo que un vendedor no tenía pasa a otro grupo", function()
  BootHorde()
  MockPositions(1454, 0.5, 0.5)
  FakeVendors()
  local WP = ES.Waypoints
  expect_eq(GroupsText(WP.VendorGroups({ 900004, 900005 })), "{900004,900005}", "H3 vende los dos")
  WP.MarkVendorLacks(H3, 900005)
  local groups = WP.VendorGroups({ 900004, 900005 })
  expect_eq(GroupsText(groups), "{900004} {900005}", "H3 no tenía 900005")
  expect_eq(WP.VendorFor(groups[2]), H2, "900005, al otro que lo vende")
end, { boot = false })

test("filas de compra: una por vendedor cuando nadie lo vende todo", function()
  BootHorde()
  local function It(id) return { itemID = id, quantity = 1, need = 1, unit = 1, total = 1, source = "vendor" } end
  local groups = ES.UI.BuyGroups({ bank = {}, ah = {}, vendor = { It(MILD_SPICES), It(DALARAN_NOIR) } })
  local parts = {}
  for _, g in ipairs(groups) do
    local ids = {}
    for _, it in ipairs(g[2]) do ids[#ids + 1] = it.itemID end
    parts[#parts + 1] = g[1] .. ":" .. table.concat(ids, ",")
  end
  expect_eq(table.concat(parts, " "), "vendor:2678 vendor:2723", "filas")
end, { boot = false })

-- La ruta de First Aid de 140 a 150 por Simple Poultice (Horda, en Orgrimmar): la lana y
-- la Bruiseweed muy caras, para que no salgan Heavy Wool Bandage ni Healing Potion.
-- `known`: Simple Poultice ya aprendida (sin ella, la ruta pasa antes por el instructor
-- y lo del vendedor se compra al de al lado: ArrangeTrip)
local function PoulticeRoute(known)
  FACTION = "Horde"
  Fixtures.FIXED[2592], Fixtures.FIXED[2453], Fixtures.FIXED[3174] = 100000, 100000, 1
  if known then KNOWN_SPELLS[1259342] = true end
  Boot("scan")
  MockPositions(1454, 0.544, 0.68)
  local _, plan = StartRoute("FirstAid", 140, 150)
  expect_eq(plan.steps[1] and plan.steps[1].id, 1259342, "la ruta de prueba va por Simple Poultice")
end

-- Las filas de compra al vendedor de la ruta: [itemID] = fila (la de su material)
local function VendorRows()
  local rows = {}
  for _, l in ipairs(ES:RouteLines("FirstAid", { buy = true }) or {}) do
    if l.buyRow == "vendor" then
      for _, it in ipairs(l.buyItems) do rows[it.itemID] = l end
    end
  end
  return rows
end

for _, known in ipairs({ false, true }) do
  test("Simple Poultice: cada fila del vendedor lleva a quien vende lo suyo" .. (known and " (receta aprendida)" or " (al lado del instructor)"), function()
    PoulticeRoute(known)
    local WP = ES.Waypoints
    local rows = VendorRows()
    local spices, noir = rows[MILD_SPICES], rows[DALARAN_NOIR]
    expect(spices and noir, "faltan filas de Mild Spices o de Bottle")
    expect(spices ~= noir, "Mild Spices y Bottle en la misma fila: nadie vende los dos")
    local to = spices.go and spices.go()
    expect(to and to ~= MORAG and Has(WP.Vendors(MILD_SPICES), to), "la fila de Mild Spices lleva a %s", tostring(to))
    local toNoir = noir.go and noir.go()
    expect(Has(WP.Vendors(DALARAN_NOIR), toNoir), "la fila del Bottle lleva a %s", tostring(toNoir))
    note("Mild Spices: %s · Bottle: %s%s", WP.NPC(to).name, WP.NPC(toNoir).name, spices.nearTrainer and " (al lado del instructor)" or "")
  end, { boot = false })
end

test("Simple Poultice: saltar la fila de Mild Spices no salta la del Bottle", function()
  PoulticeRoute(true)
  local rows = VendorRows()
  expect(rows[MILD_SPICES].markHave, "la fila de Mild Spices no se puede saltar")
  rows[MILD_SPICES].markHave()
  rows = VendorRows()
  expect(rows[MILD_SPICES].skipped, "la fila de Mild Spices no sale como saltada")
  expect(not rows[DALARAN_NOIR].done, "la fila del Bottle también se saltó")
end, { boot = false })

-- (un hooksecurefunc mínimo, como el del juego: ProfessionUI.lua apunta las compras con él)
local function HookSecure()
  hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
  end
end

test("Simple Poultice: cerrar a Morag no da por visitada la fila de Mild Spices", function()
  HookSecure()
  PoulticeRoute(true)
  local notEnough = ES.L["No había suficiente"]
  OpenMerchant({ { item = DALARAN_NOIR, price = 50 } }) -- (Morag: vende el Bottle, no las Mild Spices)
  BuyMerchantItem(1, 1)
  CloseMerchant()
  local rows = VendorRows()
  local spices, noir = rows[MILD_SPICES], rows[DALARAN_NOIR]
  expect(not spices.sub:find(notEnough, 1, true), "la fila de Mild Spices dice «No había suficiente»: %s", spices.sub)
  expect(not spices.done, "la fila de Mild Spices dejó de estar pendiente")
  expect(noir.sub:find(notEnough, 1, true), "la fila del Bottle no se dio por visitada: %s", noir.sub)
end, { boot = false })

test("Simple Poultice: cerrar a Morag sin comprar no dice «No había suficiente»", function()
  HookSecure()
  PoulticeRoute(true)
  local notEnough = ES.L["No había suficiente"]
  OpenMerchant({ { item = DALARAN_NOIR, price = 50 } })
  CloseMerchant()
  local noir = VendorRows()[DALARAN_NOIR]
  expect(not noir.sub:find(notEnough, 1, true), "la fila del Bottle dice «No había suficiente» sin comprar: %s", noir.sub)
end, { boot = false })

test("Simple Poultice: abrir a Morag deja como paso actual la fila del Bottle", function()
  PoulticeRoute(true)
  BAGS[3174] = 1000 -- (sin la compra de la AH delante: los dos recados son del vendedor)
  OpenMerchant({ { item = DALARAN_NOIR, price = 50 } })
  local cur
  for _, l in ipairs(ES:RouteLines("FirstAid", { buy = true }) or {}) do
    if l.current then cur = l break end
  end
  local id = cur and cur.buyItems and cur.buyItems[1] and cur.buyItems[1].itemID
  expect_eq(id, DALARAN_NOIR, "material de la fila actual con Morag abierto")
  CloseMerchant()
end, { boot = false })

test("vendedor con la lista sin cargar: no se apunta que le falta", function()
  PoulticeRoute(true)
  local guid, itemID = UnitGUID, GetMerchantItemID
  UnitGUID = function(u) if u == "npc" then return "Creature-0-0-0-0-" .. MORAG .. "-0" end return guid(u) end
  GetMerchantItemID = function() return nil end -- (el juego aún no lo ha cargado)
  OpenMerchant({ { item = DALARAN_NOIR, price = 50 } })
  local noir = VendorRows()[DALARAN_NOIR]
  local lacks = ES.Waypoints.vendorLacks[MORAG]
  expect(not (lacks and lacks[DALARAN_NOIR]), "Morag apuntado como sin Bottle antes de cargar su lista")
  expect(noir.onClick, "la fila del Bottle no compra aquí con la lista sin cargar")
  GetMerchantItemID = itemID
  CloseMerchant()
  UnitGUID = guid
end, { boot = false })

-- Dentro de bandas y mazmorras el GUID del PNJ es "secreto" (issecretvalue): leerlo da
-- "attempt to index local 'guid' (a secret string value, while execution tainted by
-- 'CraftersJournal')" (CurseForge: el robot de reparaciones de Cima Hyjal; issue #22).
-- Un secreto de mentira: indexarlo da error, como el de verdad
test("GUID secreto del PNJ (bandas, mazmorras): vendedor e instructor sin error", function()
  PoulticeRoute(true)
  local SECRET = setmetatable({}, { __index = function() error("attempt to index a secret string value", 2) end })
  local guid, secret = UnitGUID, issecretvalue
  UnitGUID = function(u) if u == "npc" then return SECRET end return guid(u) end
  issecretvalue = function(v) return rawequal(v, SECRET) end
  local okShow, errShow = pcall(OpenMerchant, { { item = 2320, price = 10 } })
  local okRows, errRows = pcall(VendorRows)
  local okClose, errClose = pcall(CloseMerchant)
  -- (un instructor de Alquimia con una receta: Ledger:ReadTrainer lee el GUID)
  local id, r = next(ES.Data.Alchemy.recipes)
  local saved = { GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceCost, GetTrainerServiceSkillReq,
    GetTrainerServiceSkillLine, GetTrainerServiceItemLink, GetTrainerServiceTypeFilter, SetTrainerServiceTypeFilter }
  GetNumTrainerServices = function() return 1 end
  GetTrainerServiceInfo = function() return r.nameEN or r.name, "", "available" end
  GetTrainerServiceCost = function() return 100 end
  GetTrainerServiceSkillReq = function() return "Alchemy", r.train or 1, true end
  GetTrainerServiceSkillLine = function() return ES:ProfLabel("Alchemy") end
  GetTrainerServiceItemLink = function() return nil end
  GetTrainerServiceTypeFilter = function() return true end
  SetTrainerServiceTypeFilter = function() end
  local okTrainer, errTrainer = pcall(function() FireEvent("TRAINER_SHOW") RunTimers() end)
  pcall(function() FireEvent("TRAINER_CLOSED") RunTimers() end)
  GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceCost, GetTrainerServiceSkillReq,
    GetTrainerServiceSkillLine, GetTrainerServiceItemLink, GetTrainerServiceTypeFilter, SetTrainerServiceTypeFilter = unpack(saved, 1, 8)
  UnitGUID, issecretvalue = guid, secret
  expect(okShow, "abrir el vendedor da error: %s", tostring(errShow))
  expect(okRows, "las filas del vendedor dan error: %s", tostring(errRows))
  expect(okClose, "cerrar el vendedor da error: %s", tostring(errClose))
  expect(okTrainer, "abrir el instructor da error: %s", tostring(errTrainer))
  expect_eq(ES.buyTried.npc, nil, "id del vendedor con el GUID secreto")
  expect_eq(ES.NpcID and ES.NpcID(), nil, "sin PNJ")
  expect(ES.db.trainerFees and ES.db.trainerFees[id], "el instructor no se ha leído (la prueba no llega al GUID)")
end, { boot = false })

-- Cada venta o compra trae MERCHANT_UPDATE y BAG_UPDATE_DELAYED, y cada repintado repasa
-- todas tus bolsas (Inventory:List): antes se repintaba dos veces (PR #8)
test("vender o comprar: la ventana del vendedor se repinta una vez", function()
  OpenMerchant({ { item = 2320, price = 10 } })
  local V, n = ES.VendorShop, 0
  local refresh = V.Refresh
  V.Refresh = function(self, ...) n = n + 1 return refresh(self, ...) end
  FireEvent("MERCHANT_UPDATE")
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect_eq(n, 1, "repintados de la ventana del vendedor por una venta")
  CloseMerchant()
end, { state = "scan" })

---------------------------------------------------------------------------
-- Distancias entre PNJ con los mapas de verdad (tools/tests/maps.lua, UseRealMaps):
-- sitios, cruzar de continente e instructores lejos (openspec fewer-route-trips, D1, D6)
---------------------------------------------------------------------------
local THATHUNG, WABANG, KORGELD = 8673, 8724, 3348 -- subastadores y vendedor de reactivos de Orgrimmar
local SHUROME, ROGVAR, KYLANNA = 259585, 1386, 7948 -- Alquimia Artesano: Felwood, Stonard, Feathermoon
local CRYSTAL_VIAL = 3371

test("distancias: la AH y el vendedor de Orgrimmar son un sitio; Shurome, lejos de todo", function()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  local WP = ES.Waypoints
  local d = WP.Between(THATHUNG, KORGELD)
  expect(d > 50 and d <= WP.PLACE_YARDS, "Thathung y Kor'geld a %.0f yd (mismo sitio: a menos de %d)", d, WP.PLACE_YARDS)
  expect(WP.SamePlace(THATHUNG, WABANG), "dos subastadores de Orgrimmar no son el mismo sitio")
  -- El buzón más cercano a la AH, en el mismo sitio
  local box, boxD
  for _, id in ipairs(ES.Data.Mailboxes or {}) do
    local b = WP.Between(THATHUNG, id)
    if not boxD or b < boxD then box, boxD = id, b end
  end
  expect(box and boxD <= WP.PLACE_YARDS, "sin buzón a menos de %d yd de la AH de Orgrimmar (%s)", WP.PLACE_YARDS, tostring(boxD))
  -- Shurome (Felwood): ningún vendedor de Crystal Vial a menos de FAR_YARDS (el más
  -- cercano, Dala Fairmaw en Mount Hyjal, a unas 600 yd: antes de que el simulador
  -- tuviera los mapas de Forever, Mount Hyjal no tenía sitio y salía a más de 1000)
  local near, nearest = math.huge, nil
  for _, v in ipairs(WP.Vendors(CRYSTAL_VIAL) or {}) do
    local b = WP.Between(SHUROME, v)
    if b < near then near, nearest = b, v end
  end
  expect(near > WP.FAR_YARDS and near < math.huge, "el vendedor de viales más cercano a Shurome está a %.0f yd", near)
  note("vendedor de viales más cercano a Shurome: %s", tostring(nearest and WP.NPC(nearest) and WP.NPC(nearest).name))
  -- Otro continente: el coste de cruzar más lo que hay desde donde llegas
  local cross = WP.Between(THATHUNG, ROGVAR)
  expect(cross > WP.CROSS_YARDS and cross < WP.CROSS_YARDS + 5000, "de Orgrimmar a Stonard: %.0f yd", cross)
  note("Thathung-Kor'geld %.0f yd, buzón %.0f yd, viales desde Shurome %.0f yd, a Stonard %.0f yd", d, boxD, near, cross)
end, { boot = false })

test("instructor lejos: Shurome, Rogvar y Kylanna sí; los de las capitales, no", function()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  local WP = ES.Waypoints
  expect_eq(WP.IsFar(SHUROME), true, "Shurome (Felwood)")
  expect_eq(WP.IsFar(ROGVAR), true, "Rogvar (Stonard)")
  -- Los instructores de Alquimia de Orgrimmar (la AH de la Horda a menos de FAR_YARDS)
  local inCity = 0
  for _, id in ipairs(WP.Trainers("Alchemy", 1)) do
    local npc = WP.NPC(id)
    if npc and npc.map == 1454 then
      inCity = inCity + 1
      expect_eq(WP.IsFar(id), false, "instructor de Alquimia de Orgrimmar " .. id)
    end
  end
  expect(inCity > 0, "sin instructores de Alquimia en Orgrimmar")
  FACTION = "Alliance"
  Boot("scan")
  UseRealMaps()
  expect_eq(ES.Waypoints.IsFar(KYLANNA), true, "Kylanna Windwhisper (Feathermoon)")
end, { boot = false })

test("el más cercano en el otro continente: se elige uno (Artesano de la Alianza desde Stormwind)", function()
  FACTION = "Alliance"
  Boot("scan")
  UseRealMaps()
  local WP = ES.Waypoints
  SIM_POS = NpcWorld(TripStart("Alliance"))
  -- Los de Artesano de Alquimia de la Alianza están en Kalimdor: antes no se elegía
  -- ninguno y la fila "Entrenar Artesano" se quedaba sin destino
  local list = WP.Usable(WP.Trainers("Alchemy", 300))
  local here = 0
  for _, id in ipairs(list) do
    local w = WP.WorldOf(id)
    if w and w[1] == SIM_POS[1] then here = here + 1 end
  end
  expect(#list > 1 and here == 0, "la prueba quiere varios instructores, ninguno en tu continente (%d, %d aquí)", #list, here)
  local pick = WP.Nearest(list)
  expect(pick, "ningún instructor de Artesano elegido desde Stormwind")
  -- El más cercano a donde llega el barco (Auberdine): Shurome, en Felwood, antes que Kylanna
  expect_eq(pick, SHUROME, "instructor de Artesano desde Stormwind")
end, { boot = false })

-- Las filas «Entrenar Artesano» con un instructor y la de comprar los Crystal Vial, como
-- las deja el asistente (ArrangeTrip), con el jugador en la AH de Orgrimmar
local REAL_CRYSTAL_VIAL = 8925
local function TrainerAndVials(trainer)
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(THATHUNG)
  local train = { level = "225", rankCap = 300, current = true, title = "Entrenar Artesano",
    go = function() return trainer end }
  local vials = { level = "225", buyRow = "vendor", title = "Compra Crystal Vial",
    buyItems = { { itemID = REAL_CRYSTAL_VIAL, quantity = 40 } }, go = function() return ES.Waypoints.VendorFor({ REAL_CRYSTAL_VIAL }) end }
  local lines = { train, vials }
  ES.UI.ArrangeTrip(lines, 225)
  return lines, train, vials
end

test("vendedor junto al instructor: con Rogvar, los viales van detrás de él y al vendedor de Stonard", function()
  local lines, train, vials = TrainerAndVials(ROGVAR)
  local WP = ES.Waypoints
  expect(lines[1] == train and lines[2] == vials, "la fila de los viales no va detrás de la de entrenar")
  expect(vials.nearTrainer, "la fila de los viales no se tomó como del instructor")
  local to = vials.go()
  expect(to and WP.Between(to, ROGVAR) <= WP.NEAR_YARDS, "los viales llevan a %s, a %.0f yd de Rogvar",
    tostring(to and WP.NPC(to).name), to and WP.Between(to, ROGVAR) or -1)
  expect(train.current, "el paso actual no es entrenar (los viales son de allí)")
end, { boot = false })

test("vendedor junto al instructor: con Shurome, sin vendedor cerca, los viales se compran antes en la ciudad", function()
  local lines, train, vials = TrainerAndVials(SHUROME)
  local WP = ES.Waypoints
  expect(lines[1] == vials, "la fila de los viales no va antes que la de entrenar")
  expect(not vials.nearTrainer, "la fila de los viales se tomó como del instructor (Felwood no tiene)")
  expect(vials.current, "el paso actual no es comprar los viales (estás en Orgrimmar)")
  local to = vials.go()
  expect(to and WP.Between(to, THATHUNG) <= WP.PLACE_YARDS, "los viales llevan a %s, a %.0f yd de la AH",
    tostring(to and WP.NPC(to).name), to and WP.Between(to, THATHUNG) or -1)
end, { boot = false })

-- Discord (13 dic): un jugador de la Horda con la ruta de Sastrería iba a Dalaran (Alterac
-- Mountains) a por Pattern: Azure Silk Cloak (7089) a Norvin Alderman (251997), que solo
-- atiende a la Alianza. QuestieDB no dice su bando y gen_sources.py lo daba por de los dos;
-- Dalaran es de la Alianza en Forever (como una capital: DALARAN en gen_sources.py)
local DALARAN = { map = 1416, x1 = 0.08, x2 = 0.23, y1 = 0.55, y2 = 0.77 }

test("Dalaran es de la Alianza: la Horda no compra Azure Silk Cloak a Norvin Alderman", function()
  BootHorde()
  local WP = ES.Waypoints
  local recipe
  for _, r in pairs(ES.Data.Tailoring.recipes) do if r.scroll == 7089 then recipe = r end end
  expect(recipe, "falta Azure Silk Cloak (7089) en los datos")
  local src = WP.RecipeSource(recipe, {}, true, nil, nil)
  local names = {}
  for _, v in ipairs(src.vendors) do names[#names + 1] = WP.NPC(v).name end
  note("vendedores de la Horda: %s", table.concat(names, ", "))
  for _, v in ipairs(src.vendors) do
    expect(v ~= 251997, "la Horda compra Azure Silk Cloak a Norvin Alderman (Dalaran, solo Alianza)")
  end
  expect(src.vendors[1], "la Horda se queda sin vendedor de Azure Silk Cloak (tiene a Jun'ha en Hammerfall)")
  -- Ningún PNJ de Dalaran atiende a la Horda (los buzones, 9000000 en adelante, no son PNJ)
  local bad = {}
  for id, n in pairs(ES.Data.NPCs) do
    if id < 9000000 and n[3] == DALARAN.map and n[4] >= DALARAN.x1 and n[4] <= DALARAN.x2 and n[5] >= DALARAN.y1 and n[5] <= DALARAN.y2
      and n[2] ~= "A" and n[2] ~= "X" then
      bad[#bad + 1] = string.format("%s (%d, «%s»)", n[1], id, n[2])
    end
  end
  table.sort(bad)
  expect(#bad == 0, "PNJ de Dalaran que no son solo de la Alianza: %s", table.concat(bad, ", "))
end, { boot = false })

local function InDalaran(n)
  return n and n.map == DALARAN.map and n.x >= DALARAN.x1 and n.x <= DALARAN.x2 and n.y >= DALARAN.y1 and n.y <= DALARAN.y2
end

-- Discord (18 dic, captura de la 0.78.0): la ruta de Sastrería 140-150 de la Horda decía
-- «Get Pattern: Azure Silk Cloak · Recipe vendor» con Norvin Alderman en Alterac Mountains.
-- Lo mismo con la ruta entera: ningún paso de comprar receta de la Horda, en ninguna
-- profesión, cuenta con un vendedor de Dalaran ni de la Alianza
test("Dalaran es de la Alianza: ninguna ruta 1-300 de la Horda compra recetas a un vendedor de Dalaran", function()
  BootHorde()
  local WP = ES.Waypoints
  local bad, seen = {}, 0
  for _, prof in ipairs(ProfessionKeys()) do
    local plan = PlanRoute(prof, 1, 300)
    for _, st in ipairs(plan.steps) do
      local r = st.id and ES.Data[prof].recipes[st.id]
      local src = r and r.scroll and ES.Planner.RecipeSource(plan.ctx, r)
      if src and src.buy and src.buy.kind == "vendor" then
        seen = seen + 1
        for _, v in ipairs(src.vendors) do
          local n = WP.NPC(v)
          if InDalaran(n) or (n and n.side == "A") then
            bad[#bad + 1] = string.format("%s: %s a %s (%d)", prof, r.name, n.name, v)
          end
        end
      end
    end
  end
  note("%d pasos de comprar receta al vendedor", seen)
  expect(seen > 0, "las rutas de la Horda no compran ninguna receta al vendedor: la prueba no prueba nada")
  expect(#bad == 0, "la Horda compra recetas a vendedores que no la atienden:\n    %s", table.concat(bad, "\n    "))
end, { boot = false })

-- openspec route-real-vendor-price (Discord, riverjack 22-12): Heavy Silken Thread a 16s 20c en
-- el vendedor (20s de base, con descuento) y la ruta mandaba a la AH a 17s 50c
test("ruta empezada: lo que el vendedor cobra más barato que la AH se compra al vendedor", function()
  local THREAD = 8343
  local items = ES.db.scans[ES:RealmKey()].items
  local function SetAH(p) items[THREAD] = { listings = 9, quantity = 5000, minUnit = p, avgUnit = p, median = p, sellers = 5, topShare = 0.2, ladder = { p, 5000 } } end
  SetAH(1750)
  -- (solo las recetas que gastan el hilo, sabidas: la ruta tiene que pedirlo)
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    local uses = false
    for _, rq in ipairs(r.r or {}) do if rq[1] == THREAD then uses = true end end
    if uses then KNOWN_SPELLS[id] = true else ES.Data.Tailoring.recipes[id] = nil end
  end
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 221, 240)
  local plan = LearnRouteRecipes("Tailoring")
  local total = plan.shopping[1].total
  local function Where(source, unit, what)
    local inList, inRows
    for _, s in ipairs(ES.Shopping.Status().lists) do
      for _, e in ipairs(s.items) do if e.it.itemID == THREAD then inList = e end end
    end
    for _, l in ipairs(ES:RouteLines("Tailoring", { buy = true }) or {}) do
      for _, it in ipairs(l.buyItems or {}) do if it.itemID == THREAD then inRows = { l.buyRow, it.unit } end end
    end
    expect_eq(expect(inList, "%s: el hilo no está en la lista", what).it.source, source, what .. ": lista")
    expect_near(inList.unit, unit, 0.01, what .. ": precio de la lista")
    expect_eq(expect(inRows, "%s: el asistente no pide el hilo", what)[1], source, what .. ": asistente")
    expect_near(inRows[2], unit, 0.01, what .. ": precio del asistente")
  end
  local function Visit(price, avail)
    OpenMerchant({ { item = THREAD, price = price, avail = avail } })
    CloseMerchant()
  end
  Where("ah", 1750, "sin ver ningún vendedor")
  Visit(2000)
  Where("ah", 1750, "vendedor sin descuento")
  Visit(1620, 2)
  Where("ah", 1750, "existencias limitadas")
  Visit(1620)
  Where("vendor", 1620, "vendedor con descuento")
  expect_eq(ES:LockedPlan("Tailoring").shopping[1].total, total, "el total de la ruta no cambia")
  -- Un escaneo más nuevo con la AH por debajo del vendedor: otra vez la AH
  ES.db.scans[ES:RealmKey()].time = NOW + 60
  SetAH(1200)
  expect_eq(ES.Planner.BuySource(plan, THREAD).source, "ah", "AH más barata en un escaneo nuevo")
end, { state = "scan" })

-- openspec shopping-any-item: un objeto suelto de la lista lo compra la ventana del
-- vendedor que lo tiene, aunque no sea un material de los datos, y no se propone venderlo
test("objeto suelto de la lista: sale en su vendedor y no se propone vender lo comprado", function()
  local ITEM = 6529 -- (Shiny Bauble: sin receta)
  ES.Shopping.AddItem(ITEM, 3)
  local L = ES.Ledger
  local saved = { GetMerchantNumItems, L.MerchantItemID, L.MerchantInfo }
  GetMerchantNumItems = function() return 1 end
  L.MerchantItemID = function() return ITEM end
  L.MerchantInfo = function() return 50, 1, -1, true end
  local list = ES.VendorShop:List()
  GetMerchantNumItems, L.MerchantItemID, L.MerchantInfo = unpack(saved)
  expect_eq(#list, 1, "filas del vendedor")
  expect_eq(list[1].qty, 3, "cuántos compra")
  BAGS[ITEM] = 4
  ITEM_INFO[ITEM] = { name = "Shiny Bauble", sell = 12 }
  for _, e in ipairs(ES.Inventory:List()) do
    if e.itemID == ITEM then expect_eq(e.keep, 3, "se guardan los de la lista") return end
  end
  expect(false, "no está en el inventario")
end, { state = "scan" })
