-- Lista de compra: lo que pide la ruta empezada y lo que añades desde Ganar dinero o
-- la Calculadora; lo que llevas en las bolsas se descuenta al enseñarla

local function ItemsOf(status, kind)
  local out = {}
  for _, s in ipairs(status.lists) do
    if not kind or s.list.kind == kind then
      for _, e in ipairs(s.items) do out[e.it.itemID] = e end
    end
  end
  return out
end

local function Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Las líneas que añade un tooltip (fn(...))
local function TooltipLines(fn, ...)
  local lines = {}
  local add, add2 = GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
  GameTooltip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " | " .. tostring(b) end
  local ok, err = pcall(fn, ...)
  GameTooltip.AddLine, GameTooltip.AddDoubleLine = add, add2
  if not ok then error(err, 0) end
  return lines
end

-- Da por aprendidas las recetas de pergamino de `profKey` (menos las de `except`): así
-- las pruebas que no van de eso no se paran en una receta que hay que ir a buscar a un
-- vendedor (Planner.RecipePending: sus materiales no se piden hasta tenerla)
local function KnowScrollRecipes(profKey, except)
  for id, r in pairs(ES.Data[profKey].recipes) do
    if r.scroll and not (except and except[id]) then KNOWN_SPELLS[id] = true end
  end
end

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la pestaña se abre: " .. state, function()
    OpenPage("shopping")
    expect(ES:GetMainFrame().pages.shopping:IsShown(), "la página no se ve")
  end, { state = state })
end

test("lista añadida: pide solo lo que falta con lo que llevas", function()
  -- (datos completos: una lista con 10 Light Leather y 20 Linen Cloth; en las bolsas
  -- 4 Light Leather y 30 Linen Cloth)
  local items = ItemsOf(ES.Shopping.Status(), "money")
  local leather, linen = expect(items[2318], "falta Light Leather"), expect(items[2589], "falta Linen Cloth")
  expect_eq(leather.bought, 4, "Light Leather que llevas")
  expect_eq(leather.left, 6, "Light Leather que falta")
  expect_eq(linen.left, 0, "Linen Cloth que falta (llevas de sobra)")
  local id, n = ES.Shopping.NextToBuy(ES.Shopping.Status())
  expect_eq(id, 2318, "lo siguiente que comprar")
  expect_eq(n, 6, "cuántas")
  OpenPage("shopping")
end, { state = "full" })

test("añadir lo mismo dos veces lo junta", function()
  local list = ES.Shopping.Add("calc", "x", {
    { itemID = 2592, quantity = 3, unit = 40, source = "ah" },
    { itemID = 2592, quantity = 2, unit = 40, source = "ah" },
    { itemID = 2589, quantity = 5, unit = 15, source = "craft" }, -- (lo que se fabrica no se compra)
  })
  expect_eq(#list.items, 1, "materiales en la lista")
  expect_eq(list.items[1].need, 5, "Wool Cloth juntado")
  expect_eq(list.items[1].unit, 40, "precio por unidad")
  expect_eq(ES.Shopping.Add("calc", "nada", { { itemID = 2592, quantity = 0 } }), nil, "una lista vacía no se añade")
end, { state = "full" })

test("añadir con la misma clave sustituye la anterior", function()
  ES.Shopping.Add("calc", "uno", { { itemID = 2592, quantity = 3, unit = 40 } }, { key = 7 })
  ES.Shopping.Add("calc", "dos", { { itemID = 2592, quantity = 9, unit = 40 } }, { key = 7 })
  local n, need = 0, nil
  for _, l in ipairs(ES.Shopping.Lists()) do if l.kind == "calc" and l.key == 7 then n = n + 1 need = l.items[1].need end end
  expect_eq(n, 1, "listas con la misma clave")
  expect_eq(need, 9, "la nueva")
end, { state = "full" })

test("Ganar dinero añade a la lista lo que compra el lote", function()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  expect(#res.batch > 0, "sin lote")
  local shopping = res.shopping
  expect(shopping and #shopping > 0, "el lote no compra nada")
  local total = 0
  for _, it in ipairs(shopping) do
    expect(it.itemID and (it.quantity or it.need or 0) > 0, "material sin cantidad")
    total = total + (it.quantity or it.need)
  end
  note("el lote compra %d materiales (%d unidades)", #shopping, total)
end, { state = "full" })

test("ruta empezada: su lista sale sola y descuenta las bolsas", function()
  local page, plan = StartRoute("Tailoring", 1, 75)
  local status = ES.Shopping.Status()
  local items = ItemsOf(status, "phase")
  local first = next(items)
  expect(first, "la ruta empezada no tiene lista")
  local e = items[first]
  local need = e.it.need
  -- Con la mitad en las bolsas, falta la otra mitad
  BAGS[first] = math.floor(need / 2)
  ES.Earn:Clear()
  items = ItemsOf(ES.Shopping.Status(), "phase")
  expect_eq(items[first].left, need - math.floor(need / 2), "lo que falta con la mitad en las bolsas")
  note("material %d: pide %d, llevas %d", first, need, math.floor(need / 2))
  OpenPage("shopping")
end, { state = "scan" })

-- El modo de compra (por tramos o ruta entera) se ve y se elige ANTES de empezar la
-- ruta, y empezarla lo respeta. CurseForge: elegías la ruta viendo 326 Silk Cloth y al
-- empezarla la lista pasaba sola a "por tramos" (32): parecía que te la cambiaban

-- La vista Materiales de Sastrería 120-175 sin empezar la ruta. (Con las recetas de
-- pergamino aprendidas, para que no espere a una de vendedor; entonces 120-150 era un
-- solo tramo y, con su margen, pedía más que la ruta entera)
local function ShopView()
  KnowScrollRecipes("Tailoring")
  SKILLS[ES.Data.Tailoring.skillLine] = { 120, 225 }
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  page.toBox._text = "175"
  if page.toBox._scripts.OnEnterPressed then page.toBox._scripts.OnEnterPressed(page.toBox) end
  RunTimers()
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  expect(not ES:RouteLock("Tailoring"), "la ruta ya estaba empezada")
  return page
end

-- Las filas de materiales ("×N" y el objeto) de la vista
local function Materials(page)
  local t = {}
  for _, l in ipairs(page.lines) do if l.item then t[#t + 1] = tostring(l.level) .. " " .. l.item end end
  return table.concat(t, ", ")
end

-- Unidades que piden las filas de materiales de la vista ("×N")
local function MaterialUnits(page)
  local n = 0
  for _, l in ipairs(page.lines) do
    if l.item then n = n + (tonumber(tostring(l.level):match("(%d+)")) or 0) end
  end
  return n
end

test("sin empezar la ruta, Materiales dice el modo de compra y la lista lo sigue", function()
  local page = ShopView()
  local line = page.lines[1]
  expect(line and line.phaseLine and line.onClick, "la primera fila de Materiales no es la del modo de compra")
  expect(tostring(line.title):find("por tramos · Tramo", 1, true), "sin elegir nada debería decir por tramos y el tramo: «%s»", tostring(line.title))
  expect(tostring(line.sub):find("la ruta entera", 1, true), "debería decir que al pulsar se compra la ruta entera: «%s»", tostring(line.sub))
  line.tooltip(CreateFrame("Frame"))
  local stage = MaterialUnits(page)
  expect(stage > 0, "Materiales no tiene filas de materiales")
  -- (el clic en la fila, como en el juego): pasa a la ruta entera y la lista cambia
  page.rows[1]._scripts.OnClick(page.rows[1], "LeftButton")
  RunTimers()
  expect(tostring(page.rows[1].title._text):find("la ruta entera", 1, true), "la fila pintada no cambia: «%s»", tostring(page.rows[1].title._text))
  expect_eq(ES.db.prof.Tailoring.byPhase, false, "modo guardado tras pulsar")
  local whole = MaterialUnits(page)
  note("Materiales: primer tramo %d unidades · ruta entera %d", stage, whole)
  expect(whole > stage, "con ruta entera la lista debería pedir más que el primer tramo (%d y %d)", whole, stage)
  page.lines[1].onClick()
  RunTimers()
  expect_eq(ES.db.prof.Tailoring.byPhase, nil, "vuelve a por tramos (el de por defecto)")
  expect(tostring(page.lines[1].title):find("por tramos", 1, true), "la fila no vuelve a decir por tramos")
  expect_eq(MaterialUnits(page), stage, "unidades otra vez por tramos")
  expect(not ES:RouteLock("Tailoring"), "cambiar el modo empezó la ruta")
  expect(not (ES.db.prof.Tailoring.stocked), "la vista previa apuntó lo comprado")
end, { state = "scan" })

-- Lo que sale al empezar con ruta entera: un aviso con "Ruta entera", "Por tramos" y
-- "No volver a mostrar este aviso"
local function Notice() return CraftersJournalPostConfirm end

-- Unidades que pide la lista de la ruta empezada
local function PhaseUnits()
  local n = 0
  for _, s in ipairs(ES.Shopping.Status().lists) do
    if s.list.kind == "phase" then for _, e in ipairs(s.items) do n = n + e.it.need end end
  end
  return n
end

test("empezar la ruta respeta el modo elegido antes", function()
  -- Sin elegir nada: por tramos, sin aviso
  ShopView()
  StartRoute("Tailoring", 120, 175)
  expect_eq(ES.db.prof.Tailoring.byPhase, nil, "empezar la ruta no toca el modo")
  expect(ES.Shopping.ByPhase("Tailoring"), "sin elegir nada debería comprar por tramos")
  expect(not (Notice() and Notice()._shown), "por tramos no hay que avisar de nada")
  local phase = PhaseUnits()
  ES:StopRoute("Tailoring")
  -- Ruta entera elegida antes de empezar (la fila de Materiales)
  local page = ShopView()
  page.lines[1].onClick()
  RunTimers()
  StartRoute("Tailoring", 120, 175)
  expect_eq(ES.db.prof.Tailoring.byPhase, false, "empezar la ruta no toca el modo")
  local d = expect(Notice(), "con ruta entera no sale el aviso")
  expect(d._shown, "con ruta entera no sale el aviso")
  expect(tostring(d.text._text):find("asistente", 1, true), "el aviso no dice que se cambia en el asistente: «%s»", tostring(d.text._text))
  d.ok._scripts.OnClick(d.ok) -- "Ruta entera": sigue igual
  expect_eq(ES.db.prof.Tailoring.byPhase, false, "seguir con ruta entera")
  local whole = PhaseUnits()
  note("lista por tramos: %d unidades · ruta entera: %d", phase, whole)
  expect(phase > 0 and whole > phase, "con ruta entera la lista debería pedir más que el tramo (%d y %d)", whole, phase)
  -- Y la fila de Materiales con la ruta empezada dice lo mismo
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  expect(tostring(page.lines[1].title):find(ES.L["Compras: la ruta entera"], 1, true), "con la ruta empezada la fila no dice ruta entera: «%s»", tostring(page.lines[1].title))
end, { state = "scan" })

test("el aviso de ruta entera: «Por tramos» cambia el modo y la casilla lo apaga", function()
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 120, 150)
  local d = expect(Notice(), "no sale el aviso")
  expect(d._shown, "no sale el aviso")
  d.check:SetChecked(true)
  d.cancel._scripts.OnClick(d.cancel) -- "Por tramos"
  expect_eq(ES.db.prof.Tailoring.byPhase, nil, "«Por tramos» vuelve a por tramos")
  expect_eq(ES.db.noWholeRouteNotice, true, "la casilla apaga el aviso")
  expect(not d._shown, "el aviso no se cierra")
  -- Apagado: otra ruta con ruta entera ya no avisa
  ES:StopRoute("Tailoring")
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 120, 150)
  expect(not d._shown, "apagado, sigue avisando")
  -- Y la opción lo vuelve a encender (Asistente de ruta)
  local opt
  for _, o in ipairs(ES.OPTIONS) do if o.key == "noWholeRouteNotice" then opt = o end end
  expect(opt and opt.cat == "assistant", "falta la opción del aviso en Asistente de ruta")
end, { state = "scan" })

-- Ruta entera con margen (openspec fewer-route-trips, D8): el margen sale de los niveles
-- en los que el punto no es seguro. Toda en naranja, pide justo lo de media; con
-- amarillos, más (las de Sastrería 120-150 y su tooltip: pruebas de route)
test("ruta entera: toda en naranja pide justo lo de media; con amarillos, más", function()
  ES.db.prof.FirstAid = ES.db.prof.FirstAid or {}
  ES.db.prof.FirstAid.byPhase = false
  local _, plan = StartRoute("FirstAid", 1, 30)
  for s = 1, 29 do
    expect((plan.pointChance and plan.pointChance[s] or 1) >= 1, "Primeros auxilios 1-30 no es toda naranja (%d): la prueba no prueba nada", s)
  end
  local need = ES.Planner.RouteNeed("FirstAid", plan, 1)
  expect(next(need), "la ruta no pide nada")
  for itemID, n in pairs(need) do
    expect_eq(n.need, math.ceil(n.expected - 0.001), "lo que pide de " .. itemID .. " sobre lo de media")
  end
  ES:StopRoute("FirstAid")
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 120, 150)
  local tplan = LearnRouteRecipes("Tailoring") -- (sin esperar a una receta de vendedor)
  local more = false
  for _, n in pairs(ES.Planner.RouteNeed("Tailoring", tplan, 120)) do
    if n.need > math.ceil(n.expected - 0.001) then more = true end
  end
  expect(more, "Sastrería 120-150 (con amarillos) no pide más que lo de media de nada")
end, { state = "scan" })

-- Lo ya convertido cuenta en la lista de la ruta (spec route-shopping-mode). Discord:
-- convirtió las Greater Magic Essence en Lesser como pedía la ruta y la Lista de compra
-- volvió a pedir todas las Greater; Materiales y el asistente sí las contaban. Con los
-- precios de las pruebas, Encantamiento 110-130 (Greater Magic Wand) compra Greater
-- Magic Essence y las convierte en Lesser (1 -> 3)
local LESSER_MAGIC, GREATER_MAGIC = 10938, 10939

-- Empieza Encantamiento 110-130 y pone `lesser` Lesser Magic Essence en las bolsas.
-- Devuelve la ruta fijada
local function ConvertedRoute(lesser, byPhase)
  if byPhase == false then
    ES.db.prof.Enchanting = ES.db.prof.Enchanting or {}
    ES.db.prof.Enchanting.byPhase = false
  end
  local _, plan = StartRoute("Enchanting", 110, 130)
  local made = false
  for _, c in ipairs(plan.crafted or {}) do
    if c.itemID == LESSER_MAGIC and c.recipe and c.recipe.conversion then made = true end
  end
  expect(made, "la ruta de Encantamiento 110-130 ya no convierte Greater Magic Essence en Lesser")
  BAGS[GREATER_MAGIC], BAGS[LESSER_MAGIC] = 0, lesser
  ES.Earn:Clear()
  return plan
end

-- La fila de un material en la lista de la ruta empezada
local function PhaseRow(itemID)
  return expect(ItemsOf(ES.Shopping.Status(), "phase")[itemID], "la lista de la ruta no pide el objeto %d", itemID)
end

test("ruta empezada: las esencias ya convertidas cuentan como las que se compran", function()
  local plan = ConvertedRoute(36)
  local e = PhaseRow(GREATER_MAGIC)
  note("pide %d Greater Magic Essence; con 36 Lesser: tienes %d, faltan %d", e.it.need, e.bought, e.left)
  expect(e.it.need > 12, "el tramo pide solo %d Greater Magic Essence", e.it.need)
  expect_eq(e.bought, 12, "Greater Magic Essence que tienes (36 Lesser convertidas)")
  expect_eq(e.converted, 12, "las que vienen de lo convertido")
  expect_eq(e.left, e.it.need - 12, "Greater Magic Essence que faltan")
  -- (lo mismo que cuentan Materiales y el asistente)
  expect_eq(e.left, e.it.need - ES.RouteHave(plan, 110)(GREATER_MAGIC), "la lista no pide lo mismo que Materiales")
end)

test("ruta entera: las esencias ya convertidas también cuentan", function()
  ConvertedRoute(36, false)
  local e = PhaseRow(GREATER_MAGIC)
  expect(ES.Shopping.PhaseLists()[1].whole, "la lista no es de la ruta entera")
  expect_eq(e.bought, 12, "Greater Magic Essence que tienes (36 Lesser convertidas)")
  expect_eq(e.left, e.it.need - 12, "Greater Magic Essence que faltan")
end)

test("ruta empezada: las esencias convertidas de más no cuentan", function()
  local plan = ConvertedRoute(600)
  -- (lo que aún gasta la ruta con el colchón de la compra: el material se compra con él)
  local cap = ES.Planner.Conversions(plan, 110).cap[LESSER_MAGIC]
  local bare = math.ceil(ES.Planner.CraftedNeedFrom(plan, LESSER_MAGIC, 110) - 0.001)
  local e = PhaseRow(GREATER_MAGIC)
  note("la ruta aún gasta %d Lesser (%d con colchón); con 600 tienes %d Greater de %d", bare, cap, e.bought, e.it.need)
  expect(cap < 600, "la ruta gasta %d Lesser Magic Essence", cap)
  expect(cap >= bare, "el tope (%d) es menos de lo que gasta la ruta (%d)", cap, bare)
  expect_eq(e.bought, math.min(e.it.need, math.floor(cap / 3)), "Greater Magic Essence que tienes")
end)

test("lo convertido cuenta una vez: otra lista que pide las Lesser no las cuenta", function()
  ConvertedRoute(36)
  ES.Shopping.Add("money", "Lesser", { { itemID = LESSER_MAGIC, quantity = 10, unit = 100, source = "ah" } })
  local route = PhaseRow(GREATER_MAGIC)
  local other = expect(ItemsOf(ES.Shopping.Status(), "money")[LESSER_MAGIC], "falta la lista guardada")
  expect_eq(route.bought, 12, "Greater Magic Essence que tienes")
  expect_eq(other.bought, 0, "Lesser Magic Essence de la lista guardada (ya cuentan para la ruta)")
  expect_eq(other.left, 10, "Lesser Magic Essence que faltan en la lista guardada")
end)

test("una lista guardada no cuenta las Lesser como Greater", function()
  BAGS[GREATER_MAGIC], BAGS[LESSER_MAGIC] = 0, 36
  ES.Shopping.Add("money", "Greater", { { itemID = GREATER_MAGIC, quantity = 10, unit = 300, source = "ah" } })
  local e = expect(ItemsOf(ES.Shopping.Status(), "money")[GREATER_MAGIC], "falta la lista guardada")
  expect_eq(e.bought, 0, "Greater Magic Essence que tienes")
  expect_eq(e.left, 10, "Greater Magic Essence que faltan")
end)

-- Discord: el lote de Ganar dinero con 20 Runecloth Reagent Bag (5 Bolt of Runecloth
-- cada una) pedía 500 Runecloth aunque llevabas 34 Bolts ya hechos: la lista guardada
-- no sabía que los Bolts son Runecloth convertido (la de la ruta sí)
local RUNECLOTH, BOLT_RUNECLOTH, RUNE_THREAD, REAGENT_BAG = 14047, 14048, 14341, 22249

local function RunebagShopping()
  local BOLT_RECIPE, BAG_RECIPE = 900001, 900002
  local ctx = { data = { recipes = {
    [BOLT_RECIPE] = { r = { { RUNECLOTH, 5 } }, out = { BOLT_RUNECLOTH, 1 } },
    [BAG_RECIPE] = { r = { { BOLT_RUNECLOTH, 5 }, { RUNE_THREAD, 1 } }, out = { REAGENT_BAG, 1 } },
  } } }
  local idea = { itemID = REAGENT_BAG, ctx = ctx, actions = {
    { kind = "ah", item = RUNECLOTH, qty = 500, cost = 500 * 476 },
    { kind = "craft", item = BOLT_RUNECLOTH, qty = 100, cost = 500 * 476, recipe = BOLT_RECIPE },
    { kind = "vendor", item = RUNE_THREAD, qty = 20, cost = 20 * 4431 },
    { kind = "craft", item = REAGENT_BAG, qty = 20, recipe = BAG_RECIPE },
  } }
  return ES.Earn.Shopping({ idea })
end

test("Ganar dinero: los Bolts que llevas cuentan como su Runecloth en la lista", function()
  BAGS[RUNECLOTH], BAGS[BOLT_RUNECLOTH] = 2, 34
  local shopping = RunebagShopping()
  expect(ES.Shopping.Add("money", "lote", shopping), "no se añadió la lista")
  local e = expect(ItemsOf(ES.Shopping.Status(), "money")[RUNECLOTH], "la lista no pide Runecloth")
  expect_eq(e.it.need, 500, "Runecloth del lote")
  expect_eq(e.converted, 170, "Runecloth que vienen de los 34 Bolts")
  expect_eq(e.bought, 172, "Runecloth que tienes (2 sueltos y 34 Bolts)")
  expect_eq(e.left, 328, "Runecloth que faltan")
end)

test("Ganar dinero: los Bolts de más no cuentan como Runecloth", function()
  BAGS[RUNECLOTH], BAGS[BOLT_RUNECLOTH] = 0, 150
  ES.Shopping.Add("money", "lote", RunebagShopping())
  local e = ItemsOf(ES.Shopping.Status(), "money")[RUNECLOTH]
  expect(not e or e.left == 0, "con 150 Bolts (pide 100) aún faltan Runecloth")
end)

-- Discord: junto a la AH, la fila decía "AH ~4g76s/ea · you have 172 of 500 (170 fro..."
-- cortado y no se entendía. La fila de lo que falta dice solo cuántas tienes; de dónde
-- salen (bolsas, Bolts ya hechos, correo), su tooltip
test("panel de la AH: lo que tienes cabe en la fila y el tooltip dice de dónde sale", function()
  BAGS[RUNECLOTH], BAGS[BOLT_RUNECLOTH] = 2, 34
  ES.Shopping.Add("money", "lote", RunebagShopping())
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.ahOpen = true
  ES:RenderShopping()
  local mini = expect(ES.ShoppingMini and ES.ShoppingMini(), "sin la lista de junto a la AH")
  local row
  for _, r in ipairs(mini.rows or {}) do
    if r:IsShown() and r.line and r.line.item == RUNECLOTH then row = r end
  end
  row = expect(row, "junto a la AH no sale el Runecloth")
  local L = ES.L
  local sub = Plain(row.sub:GetText())
  expect(sub:find(string.format(L["tienes %d de %d"], 172, 500), 1, true), "la fila no dice cuántos tienes: «%s»", sub)
  expect(not sub:find(string.format(L["(%d de lo ya convertido)"], 170), 1, true), "la fila sigue con lo convertido detrás: «%s»", sub)
  local tip = table.concat(TooltipLines(row.line.tooltip, row), "\n")
  expect(tip:find(string.format(L["Tienes %d de %d:"], 172, 500), 1, true), "el tooltip no dice cuántos tienes:\n%s", tip)
  expect(tip:find(string.format(L["%d en las bolsas"], 2), 1, true), "el tooltip no dice los de las bolsas:\n%s", tip)
  expect(tip:find(string.format(L["%d de tus %d× %s"], 170, 34, ES.UI.ItemLabel(BOLT_RUNECLOTH, "")), 1, true),
    "el tooltip no dice los Bolts:\n%s", tip)
end)

---------------------------------------------------------------------------
-- El lote empezado de Ganar dinero (openspec start-money-batch): su lista es viva,
-- como la de la ruta. Con la lista guardada «money», fabricar el producto gastaba los
-- materiales y la lista volvía a pedirlos
---------------------------------------------------------------------------
local LIGHT_LEATHER, KIT_RECIPE = 2318, 2152
local function SetBatch(lines)
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = lines }
  return ES.charData.batch
end
local function KitLine(crafts)
  return { recipeID = KIT_RECIPE, profKey = "Leatherworking", itemID = ES.Data.Leatherworking.recipes[KIT_RECIPE].out[1], qty = 1,
    crafts = crafts, done = 0, sellWhere = "ah", price = 1000, have0 = 0,
    buy = { { itemID = LIGHT_LEATHER, per = 1, source = "ah", unit = 25 } }, made = {} }
end

test("lote empezado: fabricar no vuelve a pedir los materiales", function()
  local line = KitLine(15)
  SetBatch({ line })
  BAGS[LIGHT_LEATHER] = 15
  local e = expect(ItemsOf(ES.Shopping.Status(), "batch")[LIGHT_LEATHER], "la lista del lote no pide Light Leather")
  expect(e and e.it.need == 15 and e.left == 0, "con todo comprado: pide %s y faltan %s", tostring(e and e.it.need), tostring(e and e.left))
  -- Fabrica 5: gasta 5 Light Leather
  for _ = 1, 5 do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", KIT_RECIPE) end
  BAGS[LIGHT_LEATHER] = 10
  expect_eq(line.done, 5, "fabricaciones hechas")
  for itemID, it in pairs(ItemsOf(ES.Shopping.Status(), "batch")) do
    expect_eq(it.left, 0, "falta de " .. itemID .. " tras fabricar 5 de 15")
  end
  expect_eq(ItemsOf(ES.Shopping.Status(), "batch")[LIGHT_LEATHER].it.need, 10, "Light Leather para las 10 que quedan")
  -- Todo fabricado: el lote ya no pide nada
  for _ = 1, 10 do FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", KIT_RECIPE) end
  BAGS[LIGHT_LEATHER] = 0
  expect(ES.Shopping.BatchList() == nil, "con todo fabricado el lote aún pide algo")
end)

test("lote empezado: los Bolts que llevas cuentan como su Runecloth", function()
  local BOLT_RECIPE, BAG_RECIPE, RUNECLOTH_BAG = 18401, 18405, 14046
  SetBatch({ { recipeID = BAG_RECIPE, profKey = "Tailoring", itemID = RUNECLOTH_BAG, qty = 1, crafts = 20, done = 0,
    sellWhere = "ah", price = 50000, have0 = 0,
    buy = { { itemID = RUNECLOTH, per = 25, source = "ah", unit = 476 }, { itemID = RUNE_THREAD, per = 1, source = "vendor", unit = 4431 } },
    made = { { itemID = BOLT_RUNECLOTH, recipeID = BOLT_RECIPE, per = 5 } } } })
  BAGS[RUNECLOTH], BAGS[BOLT_RUNECLOTH] = 2, 34
  local e = expect(ItemsOf(ES.Shopping.Status(), "batch")[RUNECLOTH], "la lista del lote no pide Runecloth")
  if not e then return end
  expect_eq(e.it.need, 500, "Runecloth del lote")
  expect_eq(e.converted, 170, "Runecloth que vienen de los 34 Bolts")
  expect_eq(e.left, 328, "Runecloth que faltan")
  local thread = ItemsOf(ES.Shopping.Status(), "batch")[RUNE_THREAD]
  expect(thread and thread.it.source == "vendor", "el Rune Thread no se compra al vendedor")
end)

test("lote empezado: lo comprado en la AH para el lote avisa; lo demás, no", function()
  SetBatch({ KitLine(15) })
  expect(ES.Shopping.Wants(LIGHT_LEATHER), "comprar Light Leather del lote no cuenta")
  expect(not ES.Shopping.Wants(2589), "comprar Linen Cloth (no es del lote) cuenta")
  -- Y el panel de la AH lo compra: lo siguiente que comprar es lo del lote
  local id, n = ES.Shopping.NextToBuy(ES.Shopping.Status())
  expect_eq(id, LIGHT_LEATHER, "lo siguiente que comprar en la AH")
  expect_eq(n, 15, "cuántas")
  -- Dejar el lote quita su lista
  ES.Earn.StopBatch()
  expect(ES.Shopping.BatchList() == nil, "la lista del lote sigue tras dejarlo")
  expect(not ES.Shopping.Wants(LIGHT_LEATHER), "sin lote, comprar Light Leather cuenta")
end)

test("con lo convertido, el botón de la AH compra solo lo que falta", function()
  ConvertedRoute(36)
  local e = PhaseRow(GREATER_MAGIC)
  local id, n = ES.Shopping.NextToBuy(ES.Shopping.Status(), GREATER_MAGIC)
  expect_eq(id, GREATER_MAGIC, "lo siguiente que comprar")
  expect_eq(n, e.it.need - 12, "cuántas Greater Magic Essence compra")
  expect(ES.Shopping.PendingAH() > 0, "no queda nada de la AH")
  -- La fila dice cuántas tienes y su tooltip, de dónde salen (lo convertido)
  OpenPage("shopping")
  local text = AllText()
  expect(text:find(string.format("tienes 12 de %d", e.it.need), 1, true), "la fila no dice cuántas tienes")
  local row
  for _, r in ipairs(ES.shoppingPage.rows or {}) do
    if r:IsShown() and r.item == GREATER_MAGIC then row = r end
  end
  row = expect(row and row.tooltip and row, "la pestaña no tiene la fila de Greater Magic Essence con tooltip")
  local tip = table.concat(TooltipLines(row.tooltip, row), "\n")
  local lesser = ES.UI.ItemLabel(LESSER_MAGIC, "")
  expect(tip:find(string.format(ES.L["%d de tus %d× %s"], 12, 36, lesser), 1, true), "el tooltip no dice lo convertido:\n%s", tip)
end)

---------------------------------------------------------------------------
-- Pergaminos de la AH en la lista de la ruta (spec route-shopping-mode). Con «ruta
-- entera» la lista solo llevaba materiales: tras comprarlo todo, el asistente volvía a
-- mandarte a la AH a por cada pergamino. Sastrería 100-175 con los pergaminos de la
-- Bolsa roja de lana (106-132) y de la Capa de seda azur (148-170) a 1c en la AH (más
-- barato que el vendedor: la mejor fuente es la AH). El de la Bolsa de componentes de
-- lana (100-106) sigue en el vendedor
---------------------------------------------------------------------------
local RED_BAG_SCROLL, AZURE_CLOAK_SCROLL, WOOL_POUCH_SCROLL = 5772, 7089, 253668
local RED_BAG, AZURE_CLOAK = 6688, 8786

-- (y las demás recetas de pergamino, aprendidas, salvo con `noLearn`: la de la Bolsa de
-- componentes de lana, de vendedor, pararía la compra en 100)
local function ScrollsInAH(noLearn)
  for _, scroll in ipairs({ RED_BAG_SCROLL, AZURE_CLOAK_SCROLL }) do
    ES.db.scans[ES:RealmKey()].items[scroll] = { listings = 1, quantity = 1, minUnit = 1, avgUnit = 1, median = 1, ladder = { 1, 1 } }
  end
  if not noLearn then KnowScrollRecipes("Tailoring", { [RED_BAG] = true, [AZURE_CLOAK] = true }) end
end

-- Empieza Sastrería desde `from` hasta 175 con los pergaminos en la AH. byPhase = false:
-- ruta entera. Devuelve la ruta fijada
local function ScrollRoute(from, byPhase, noLearn)
  ScrollsInAH(noLearn)
  if byPhase == false then
    ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
    ES.db.prof.Tailoring.byPhase = false
  end
  local _, plan = StartRoute("Tailoring", from, 175)
  local uses = {}
  for _, st in ipairs(plan.steps) do uses[st.id] = true end
  expect(uses[RED_BAG] and (from > 148 or uses[AZURE_CLOAK]), "la ruta de Sastrería ya no usa las recetas de pergamino de la prueba")
  ES.Earn:Clear()
  return plan
end

local function RouteItems() return ItemsOf(ES.Shopping.Status(), "phase") end

test("ruta entera: la lista pide los pergaminos de la AH y no los de vendedor", function()
  ScrollRoute(100, false)
  expect(ES.Shopping.PhaseLists()[1].whole, "la lista no es de la ruta entera")
  local items = RouteItems()
  local red = expect(items[RED_BAG_SCROLL], "la lista no pide el pergamino de la Bolsa roja de lana")
  local cloak = expect(items[AZURE_CLOAK_SCROLL], "la lista no pide el pergamino de la Capa de seda azur")
  expect_eq(red.it.need, 1, "pergaminos de la Bolsa roja de lana")
  expect_eq(cloak.it.need, 1, "pergaminos de la Capa de seda azur")
  expect_eq(red.it.source, "ah", "de dónde se compra el pergamino")
  expect_eq(items[WOOL_POUCH_SCROLL], nil, "pide el pergamino de vendedor de la Bolsa de componentes de lana")
end)

test("por tramos: la lista pide solo el pergamino del tramo", function()
  ScrollRoute(110)
  expect(not ES.Shopping.PhaseLists()[1].whole, "la lista no es por tramos")
  local items = RouteItems()
  expect_eq(items[RED_BAG_SCROLL] and items[RED_BAG_SCROLL].it.need, 1, "pergamino del tramo (Bolsa roja de lana)")
  expect_eq(items[AZURE_CLOAK_SCROLL], nil, "pide el pergamino de un tramo posterior (Capa de seda azur)")
end)

---------------------------------------------------------------------------
-- Recetas que hay que ir a buscar (vendedor, misión, Favor...): sus materiales no se
-- compran hasta tenerla. CurseForge: "antes de mandarte a por el plano te hace comprar
-- los materiales; asegúrate de que te llega el oro para las dos cosas". Sastrería
-- 100-175: la Woolen Reagent Bag (100-106) es de un pergamino de vendedor
---------------------------------------------------------------------------
local WOOLEN_REAGENT_BAG = 1257017

local function StepOf(plan, id)
  for _, st in ipairs(plan.steps) do if st.id == id then return st end end
end

-- Lo que gastan los niveles de `from` a `to` (lo que puede pedir la compra hasta ahí)
local function ItemsBefore(plan, from, to)
  local set = {}
  for s = from, to - 1 do
    for itemID in pairs(plan.pointNeed and plan.pointNeed[s] or {}) do set[itemID] = true end
  end
  return set
end

test("por tramos: sin la receta de vendedor del paso, la lista no pide sus materiales", function()
  local plan = ScrollRoute(100, nil, true)
  local st = expect(StepOf(plan, WOOLEN_REAGENT_BAG), "la ruta ya no usa la Woolen Reagent Bag")
  expect_eq(st.from, 100, "dónde empieza la Woolen Reagent Bag")
  expect(ES.Planner.RecipePending and ES.Planner.RecipePending(plan, st), "la receta de vendedor no cuenta como por conseguir")
  local items = RouteItems()
  for itemID in pairs(items) do expect(false, "sin la receta, la lista pide %d", itemID) end
  -- Con el pergamino en las bolsas, ya sí
  BAGS[WOOL_POUCH_SCROLL] = 1
  ES.Earn:Clear()
  expect(next(RouteItems()) ~= nil, "con el pergamino en las bolsas la lista no pide nada")
  -- Y aprendida, también
  BAGS[WOOL_POUCH_SCROLL] = 0
  KNOWN_SPELLS[WOOLEN_REAGENT_BAG] = true
  ES.CheckLearned()
  ES.Earn:Clear()
  expect(next(RouteItems()) ~= nil, "con la receta aprendida la lista no pide nada")
end)

test("ruta entera: compra solo hasta la siguiente receta que hay que ir a buscar", function()
  -- (sin los pergaminos en la AH: la Bolsa roja de lana y la Capa de seda azur, al vendedor)
  -- (sin oro: una receta de vendedor sin stock limitado también para la compra; ver
  -- Planner.WholeStop y las pruebas de Slitherskin Mackerel)
  MONEY = 0
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 100, 175)
  KNOWN_SPELLS[WOOLEN_REAGENT_BAG] = true
  ES.CheckLearned()
  ES.Earn:Clear()
  local plan = ES:LockedPlan("Tailoring")
  local stop = expect(ES.Planner.WholeStop and ES.Planner.WholeStop(plan, 100, 175, "Tailoring"), "ninguna receta de la ruta hay que ir a buscarla")
  expect(stop.from > 100, "la primera receta por conseguir está en %d", stop.from)
  local before = ItemsBefore(plan, 100, stop.from)
  local items = RouteItems()
  expect(next(items) ~= nil, "la lista no pide nada")
  for itemID in pairs(items) do
    expect(before[itemID], "pide %d, que solo gastan los pasos desde %d (%s, sin la receta)", itemID, stop.from, stop.recipe.name)
  end
  local list = ES.Shopping.PhaseLists()[1]
  expect(list.whole, "la lista no es de la ruta entera")
  expect(list.title:find("100%-" .. stop.from), "el título no dice hasta dónde compra: %s", list.title)
  note("compra hasta %d (%s)", stop.from, stop.recipe.name)
end)

-- Auditoría con la simulación de las rutas (tools/sim_web.py): Cocina de la Alianza con
-- la ruta entera. La receta de Slitherskin Mackerel (de 1) la vende Kriggon Talsone, en
-- Westfall, sin stock limitado. La compra se paraba en ella: ibas a Westfall y volvías a
-- la AH de Stormwind a por el pescado. Ahora, si te llega el oro, la AH primero y la
-- receta de camino (Planner.WholeStop). Con stock limitado o sin oro, se para como antes
local SLITHERSKIN, SLITHERSKIN_SCROLL = 7752, 6326
local function SlitherskinRoute()
  ES.db.prof.Cooking = ES.db.prof.Cooking or {}
  ES.db.prof.Cooking.byPhase = false
  local _, plan = StartRoute("Cooking", 1, 75)
  local st = expect(StepOf(plan, SLITHERSKIN), "la ruta de Cocina de 1 ya no usa Slitherskin Mackerel")
  expect(ES.Planner.RecipePending(plan, st), "la receta de Slitherskin Mackerel ya no hay que ir a buscarla: la prueba no prueba nada")
  ES.Earn:Clear()
  return plan, st, st.recipe.r[1][1]
end

-- (con lim = true en la receta: stock limitado; se deja como estaba aunque falle)
local function WithLimited(scroll, fn)
  local sources = ES.Data.ItemSources
  local saved = sources[scroll]
  local copy = {}
  for k, v in pairs(saved or {}) do copy[k] = v end
  copy.lim = true
  sources[scroll] = copy
  local ok, err = pcall(fn)
  sources[scroll] = saved
  if not ok then error(err, 0) end
end

test("ruta entera: una receta de vendedor sin stock limitado no para la compra", function()
  local plan, st, fish = SlitherskinRoute()
  local stop = ES.Planner.WholeStop(plan, 1, plan.reached or 75, "Cooking")
  expect(stop ~= st, "la compra se para en la receta de Slitherskin Mackerel")
  local fishRow = expect(RouteItems()[fish], "la lista no pide el pescado de Slitherskin Mackerel")
  note("pide %d× %s; para en %s", fishRow.it.need, ES:ItemName(fish) or fish, stop and stop.recipe.name or "nada")
  -- Decidido con la ruta empezada, no cambia al gastar el oro en la AH
  MONEY = 0
  ES.Earn:Clear()
  expect(ES.Planner.WholeStop(plan, 1, plan.reached or 75, "Cooking") ~= st, "sin oro tras comprar, la compra vuelve a pararse en la receta")
end)

test("ruta entera: sin oro para la receta y sus materiales, la compra se para en ella", function()
  MONEY = 0
  local plan, st, fish = SlitherskinRoute()
  expect(ES.Planner.WholeStop(plan, 1, plan.reached or 75, "Cooking") == st, "la compra no se para en la receta de Slitherskin Mackerel")
  expect(not RouteItems()[fish], "sin la receta ni oro para ella, la lista pide el pescado")
end)

test("ruta entera: una receta de stock limitado para la compra", function()
  expect_eq(ES.Data.Cooking.recipes[SLITHERSKIN].scroll, SLITHERSKIN_SCROLL, "el pergamino de Slitherskin Mackerel")
  WithLimited(SLITHERSKIN_SCROLL, function()
    local plan, st, fish = SlitherskinRoute()
    expect(ES.Planner.WholeStop(plan, 1, plan.reached or 75, "Cooking") == st, "la compra no se para en la receta de stock limitado")
    expect(not RouteItems()[fish], "sin la receta de stock limitado, la lista pide el pescado")
  end)
end)

-- Discord (0.74.0): Alquimia 212-275 con la ruta entera, sin empezarla. El primer paso
-- (Nature Protection Potion) es de una receta de vendedor: la compra no pide nada hasta
-- tenerla y Materiales ponía «Ya no hace falta» en todos los materiales sin haber
-- comprado ninguno. Tiene que decir que se compran al tener la receta, y cuál es
test("Materiales: con la receta del primer paso por conseguir, no dice «Ya no hace falta»", function()
  ES.db.prof.Alchemy = ES.db.prof.Alchemy or {}
  ES.db.prof.Alchemy.byPhase = false
  SKILLS[ES.Data.Alchemy.skillLine] = { 212, 300 }
  OpenPage("Alchemy")
  local page = ProfessionPage("Alchemy")
  page.toBox._text = "275"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  expect(not ES:RouteLock("Alchemy"), "la ruta ya estaba empezada")
  local plan = page.plan
  local stop = expect(ES.Planner.RecipeStop(plan, 212, plan.reached or 275), "la ruta de Alquimia 212-275 ya no tiene una receta por conseguir")
  expect_eq(stop.from, 212, "dónde está la primera receta por conseguir")
  local L = ES.L
  local after = string.format(L["Después de conseguir la receta: %s"], stop.recipe.name)
  local section, rows, waitLine = nil, 0, nil
  for _, l in ipairs(page.lines) do
    if l.section then section = l.section end
    if l.waitLine then waitLine = l end
    if l.item and (section == L["Comprar en la Casa de Subastas"] or section == L["Comprar al vendedor"]) then
      rows = rows + 1
      local sub = tostring(l.sub)
      expect(not sub:find(L["Ya no hace falta"], 1, true), "%d: «Ya no hace falta» sin haber comprado nada: %s", l.item, sub)
      expect(sub:find(after, 1, true), "%d: no dice que se compra al tener la receta: %s", l.item, sub)
    end
  end
  expect(rows > 0, "Materiales no tiene filas de compra")
  expect(waitLine and tostring(waitLine.title):find(stop.recipe.name, 1, true), "Materiales no dice qué receta conseguir primero")
  expect(page.lines[1].phaseLine and page.lines[2] == waitLine, "la fila de la receta no va debajo de la del modo")
  waitLine.tooltip(CreateFrame("Frame"))
  note("%d materiales esperan a %s", rows, stop.recipe.name)
end, { state = "full" })

test("una receta de pergamino de la AH no corta la compra", function()
  local plan = ScrollRoute(110)
  local st = expect(StepOf(plan, RED_BAG), "la ruta ya no usa la Bolsa roja de lana")
  expect(not ES.Planner.RecipePending(plan, st), "el pergamino de la AH cuenta como receta por ir a buscar")
  expect(next(RouteItems()) ~= nil, "la lista no pide nada")
end)

test("ruta acabada: su lista guardada se quita sola", function()
  local list = ES.Shopping.Add("route", "vieja", { { itemID = 2589, quantity = 5, unit = 15 } }, { key = "Tailoring" })
  expect(list, "no se añadió")
  SKILLS[ES.Data.Tailoring.skillLine] = { 300, 300 }
  ES.Shopping.Status()
  for _, l in ipairs(ES.Shopping.Lists()) do expect(not (l.kind == "route" and l.key == "Tailoring"), "la lista de la ruta acabada sigue") end
end, { state = "full" })

---------------------------------------------------------------------------
-- Lo comprado en la AH que sigue en el correo: cuenta, y la fila lo dice (Discord:
-- "tienes 70 de 70" Mithril Bar sin tener ninguno en las bolsas no se entendía)
---------------------------------------------------------------------------
local MITHRIL_BAR, SOLID_STONE, MAGEWEAVE = 3860, 7912, 4338

-- Gana una subasta de n unidades con la AH abierta (el mensaje del juego)
local function WinAuction(itemID, n)
  ERR_AUCTION_WON_S = "You won an auction for %s"
  NOW = NOW + 1
  FireEvent("CHAT_MSG_SYSTEM", string.format("You won an auction for |cffffffff|Hitem:%d::|h[x]|h|rx%d", itemID, n))
end

-- Lo que dicen debajo del nombre las filas que se ven, una por línea
local function Subs(rows)
  local t = {}
  for _, r in ipairs(rows or {}) do
    if r:IsShown() then t[#t + 1] = tostring(r.sub:GetText()) end
  end
  return table.concat(t, "\n")
end

test("la lista de compra dice lo que sigue en el correo", function()
  BAGS[SOLID_STONE] = 8
  ES.Shopping.Add("calc", "Dazzling Mithril Rapier", {
    { itemID = MITHRIL_BAR, quantity = 70, unit = 500, source = "ah" },
    { itemID = SOLID_STONE, quantity = 20, unit = 140, source = "ah" },
    { itemID = MAGEWEAVE, quantity = 10, unit = 388, source = "ah" }, -- (algo por comprar: sale la lista de junto a la AH)
  })
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.ahOpen = true
  WinAuction(MITHRIL_BAR, 70)
  WinAuction(SOLID_STONE, 12)
  local items = ItemsOf(ES.Shopping.Status(), "calc")
  expect_eq(items[MITHRIL_BAR].bought, 70, "Mithril Bar que tienes")
  expect_eq(items[MITHRIL_BAR].mail, 70, "Mithril Bar en el correo")
  expect_eq(items[SOLID_STONE].bought, 20, "Solid Stone que tienes")
  expect_eq(items[SOLID_STONE].mail, 12, "Solid Stone en el correo (las 8 de las bolsas cuentan antes)")
  expect_eq(items[MAGEWEAVE].mail, nil, "Mageweave Cloth sin comprar")
  local L = ES.L
  local bar = string.format(L["tienes %d de %d"], 70, 70) .. " " .. string.format(L["(%d en el correo)"], 70)
  local stone = string.format(L["tienes %d de %d"], 20, 20) .. " " .. string.format(L["(%d en el correo)"], 12)
  -- Junto a la AH
  ES:RenderShopping()
  local mini = expect(ES.ShoppingMini and ES.ShoppingMini(), "sin la lista de junto a la AH")
  expect(mini:IsShown(), "la lista de junto a la AH no sale")
  local text = Subs(mini.rows)
  expect(text:find(bar, 1, true) and text:find(stone, 1, true), "junto a la AH no dice lo del correo:\n%s", text)
  -- En la pestaña
  OpenPage("shopping")
  text = Subs(ES.shoppingPage.rows)
  expect(text:find(bar, 1, true) and text:find(stone, 1, true), "la pestaña no dice lo del correo:\n%s", text)
  -- Recogido del buzón: lo mismo, sin nada del correo
  BAGS[MITHRIL_BAR], BAGS[SOLID_STONE] = 70, 20
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  items = ItemsOf(ES.Shopping.Status(), "calc")
  expect(items[MITHRIL_BAR].bought == 70 and items[MITHRIL_BAR].mail == nil, "Mithril Bar recogido sigue en el correo")
  expect(items[SOLID_STONE].bought == 20 and items[SOLID_STONE].mail == nil, "Solid Stone recogido sigue en el correo")
  ES:RenderShopping()
  text = Subs(ES.shoppingPage.rows)
  expect(not text:find(string.format(L["(%d en el correo)"], 70), 1, true), "recogido y la fila sigue diciendo el correo:\n%s", text)
end)

-- Pergaminos de la AH (ver ScrollRoute): cuándo cuentan como comprados y cuándo dejan
-- de pedirse

test("pergamino comprado en la AH: en el correo cuenta como comprado", function()
  ScrollRoute(100, false)
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.ahOpen = true
  WinAuction(RED_BAG_SCROLL, 1)
  local e = expect(RouteItems()[RED_BAG_SCROLL], "la lista no pide el pergamino de la Bolsa roja de lana")
  expect_eq(e.bought, 1, "pergaminos que tienes")
  expect_eq(e.mail, 1, "pergaminos en el correo")
  expect_eq(e.left, 0, "pergaminos que faltan")
  local id = ES.Shopping.NextToBuy(ES.Shopping.Status(), RED_BAG_SCROLL)
  expect(id ~= RED_BAG_SCROLL, "el botón de la AH vuelve a comprar el pergamino que está en el correo")
end)

test("pergamino: al aprender la receta deja de pedirse", function()
  ScrollRoute(100, false)
  BAGS[RED_BAG_SCROLL] = 1
  local e = expect(RouteItems()[RED_BAG_SCROLL], "con el pergamino en las bolsas la fila desaparece antes de aprenderla")
  expect_eq(e.left, 0, "pergaminos que faltan con él en las bolsas")
  -- Lo usas: se aprende y el pergamino se gasta
  BAGS[RED_BAG_SCROLL] = 0
  KNOWN_SPELLS[RED_BAG] = true
  ES.CheckLearned()
  ES.Earn:Clear()
  expect_eq(RouteItems()[RED_BAG_SCROLL], nil, "la lista vuelve a pedir el pergamino de una receta aprendida")
  expect(RouteItems()[AZURE_CLOAK_SCROLL], "la lista deja de pedir el pergamino de la Capa de seda azur")
end)

test("pergamino: el de una receta quitada de la ruta no se pide", function()
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.excluded = { [AZURE_CLOAK] = true } -- (la ✕ de su fila)
  ES.db.prof.Tailoring.byPhase = false
  ScrollsInAH()
  local _, plan = StartRoute("Tailoring", 100, 175)
  for _, st in ipairs(plan.steps) do expect(st.id ~= AZURE_CLOAK, "la ruta usa la Capa de seda azur quitada") end
  ES.Earn:Clear()
  local items = RouteItems()
  expect_eq(items[AZURE_CLOAK_SCROLL], nil, "pide el pergamino de la receta quitada")
  expect(items[RED_BAG_SCROLL], "deja de pedir el pergamino de la Bolsa roja de lana")
end)

test("pergamino: sin él a la venta en la AH, la lista no lo pide", function()
  -- (solo el de la Bolsa roja en la AH: el de la Capa de seda azur, al vendedor)
  ES.db.scans[ES:RealmKey()].items[RED_BAG_SCROLL] = { listings = 1, quantity = 1, minUnit = 1, avgUnit = 1, median = 1, ladder = { 1, 1 } }
  ES.db.scans[ES:RealmKey()].items[AZURE_CLOAK_SCROLL] = nil
  KnowScrollRecipes("Tailoring", { [RED_BAG] = true, [AZURE_CLOAK] = true })
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = false
  StartRoute("Tailoring", 100, 175)
  ES.Earn:Clear()
  local items = RouteItems()
  expect(items[RED_BAG_SCROLL], "no pide el pergamino que sí está en la AH")
  expect_eq(items[AZURE_CLOAK_SCROLL], nil, "pide un pergamino que no está a la venta en la AH")
end)

test("pergamino que también vende un PNJ: se compra en la AH con el botón de la lista", function()
  -- (con precio de vendedor, la lista lo mandaba al vendedor y el botón de la AH no lo compraba)
  ES.Data.VendorPrices[RED_BAG_SCROLL] = 500
  local plan = ScrollRoute(100, false)
  local e = expect(RouteItems()[RED_BAG_SCROLL], "la lista no pide el pergamino de la Bolsa roja de lana")
  expect_eq(e.it.source, "ah", "de dónde se compra el pergamino")
  expect_eq(e.it.unit, 1, "precio del pergamino (el de la AH)")
  local id, n = ES.Shopping.NextToBuy(ES.Shopping.Status(), RED_BAG_SCROLL)
  expect_eq(id, RED_BAG_SCROLL, "lo siguiente que compra el botón de la AH")
  expect_eq(n, 1, "cuántos pergaminos compra")
  expect(ES.Shopping.PendingAH() > 0, "no queda nada de la AH")
  -- Y las filas de compra de la ruta y del asistente lo compran en la AH
  local inAH = false
  for _, it in ipairs(ES.RouteBuy(plan, "Tailoring", 100).ah) do
    if it.itemID == RED_BAG_SCROLL then inAH = it.unit == 1 end
  end
  expect(inAH, "la compra en la AH de la ruta no lleva el pergamino a su precio de la AH")
end)

-- Los pergaminos que enseña Materiales sin empezar la ruta (con el modo elegido) y los que
-- pide la lista al empezarla
local function PreviewScrolls(byPhase)
  ScrollsInAH()
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  if byPhase == false then ES.db.prof.Tailoring.byPhase = false else ES.db.prof.Tailoring.byPhase = nil end
  SKILLS[ES.Data.Tailoring.skillLine] = { 100, 175 }
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  page.toBox._text = "175"
  if page.toBox._scripts.OnEnterPressed then page.toBox._scripts.OnEnterPressed(page.toBox) end
  RunTimers()
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  expect(not ES:RouteLock("Tailoring"), "la ruta ya estaba empezada")
  local seen = {}
  for _, l in ipairs(page.lines) do
    if l.item == RED_BAG_SCROLL or l.item == AZURE_CLOAK_SCROLL then seen[l.item] = true end
  end
  StartRoute("Tailoring", 100, 175)
  ES.Earn:Clear()
  local listed = {}
  for itemID in pairs(RouteItems()) do
    if itemID == RED_BAG_SCROLL or itemID == AZURE_CLOAK_SCROLL then listed[itemID] = true end
  end
  return seen, listed
end

test("sin empezar la ruta, Materiales enseña los pergaminos que pedirá la lista", function()
  local seen, listed = PreviewScrolls(false)
  expect(seen[RED_BAG_SCROLL] and seen[AZURE_CLOAK_SCROLL], "con ruta entera Materiales no enseña los dos pergaminos")
  for _, scroll in ipairs({ RED_BAG_SCROLL, AZURE_CLOAK_SCROLL }) do
    expect_eq(listed[scroll], seen[scroll], "la lista y Materiales no piden lo mismo del pergamino " .. scroll)
  end
  ES:StopRoute("Tailoring")
  -- Por tramos: los del primer tramo, y la lista lo mismo
  seen, listed = PreviewScrolls()
  expect(not seen[AZURE_CLOAK_SCROLL], "por tramos Materiales enseña el pergamino de un tramo posterior")
  for _, scroll in ipairs({ RED_BAG_SCROLL, AZURE_CLOAK_SCROLL }) do
    expect_eq(listed[scroll], seen[scroll], "por tramos, la lista y Materiales no piden lo mismo del pergamino " .. scroll)
  end
end)

test("comprar el pergamino en la AH: la fila de compra queda hecha y la receta, comprada", function()
  local plan = ScrollRoute(110)
  local function InAH()
    for _, it in ipairs(ES.RouteBuy(plan, "Tailoring", 110, { phase = true }).ah) do
      if it.itemID == RED_BAG_SCROLL then return it end
    end
  end
  expect(InAH(), "la compra en la AH del tramo no lleva el pergamino de la Bolsa roja de lana")
  -- (la fila nombra el pergamino por su objeto: spec recipe-scroll-names)
  local name = ES:ItemName(RED_BAG_SCROLL)
  local function Before(key) return (ES.L[key]:gsub("%%s.*$", "")) end
  local GET, BOUGHT = Before("Conseguir %s"), Before("Comprado: %s")
  local function LearnTitle()
    for _, l in ipairs(ES:RouteLines("Tailoring")) do
      local t = tostring(l.title or "")
      if t:find(name, 1, true) and (t:find(GET, 1, true) or t:find(BOUGHT, 1, true)) then return t end
    end
  end
  expect(tostring(LearnTitle()):find(GET, 1, true), "sin comprar, la fila de %s no dice «Conseguir»", name)
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.ahOpen = true
  WinAuction(RED_BAG_SCROLL, 1)
  ES.Earn:Clear()
  expect_eq(InAH(), nil, "con el pergamino comprado, la compra en la AH lo sigue pidiendo")
  expect(tostring(LearnTitle()):find(BOUGHT, 1, true), "comprado, la fila dice «%s»", tostring(LearnTitle()))
end)

-- Pergamino que no se llama "prefijo + receta" (spec recipe-scroll-names; Discord: la ruta
-- pedía «Recipe: Draught of Detect Lesser Invisibility», que no existe, y el pergamino
-- es «Recipe: Elixir of Detect Lesser Invisibility»). Aquí, el de la Bolsa roja de lana
-- con otro nombre en el juego
local RENAMED = "Pattern: Crimson Wool Sack"
local function ScrollRow(lines, scroll)
  for _, l in ipairs(lines) do
    if l.learnRow and (l.ahItem == scroll or Plain(l.title):find(ES.Data.Tailoring.recipes[RED_BAG].name, 1, true)
      or (l.scrollName and l.scrollName == ES:ItemName(scroll))) then return l end
  end
end
test("pergamino con otro nombre: la fila y su tooltip dicen el del objeto y qué receta enseña", function()
  ITEM_INFO[RED_BAG_SCROLL] = { name = RENAMED }
  ScrollRoute(110)
  local recipe = ES.Data.Tailoring.recipes[RED_BAG].name
  local row = expect(ScrollRow(ES:RouteLines("Tailoring"), RED_BAG_SCROLL), "no hay fila de conseguir el pergamino de la Bolsa roja de lana")
  local title = Plain(row.title)
  expect_eq(title, string.format(ES.L["Conseguir %s"], RENAMED), "título de la fila")
  expect(not title:find(recipe, 1, true), "el título usa el nombre de la receta: «%s»", title)
  expect(Plain(row.sub):find(string.format(ES.L["enseña %s"], recipe), 1, true), "la línea de debajo no dice qué receta enseña: «%s»", Plain(row.sub))
  local tip = TooltipLines(row.tooltip, CreateFrame("Frame"))
  expect_eq(Plain(tip[1]), RENAMED, "primera línea del tooltip")
  expect_eq(Plain(tip[2]), string.format(ES.L["enseña %s"], recipe), "segunda línea del tooltip")
  for _, t in ipairs(tip) do
    expect(not Plain(t):find(": " .. recipe, 1, true), "el tooltip nombra un pergamino que no existe: «%s»", Plain(t))
  end
end)

test("ruta entera en la AH: «compra también» nombra los pergaminos por su objeto", function()
  ITEM_INFO[AZURE_CLOAK_SCROLL] = { name = RENAMED }
  -- (sabiendo las de instructor, desde 110 el paso actual es el pergamino de la Bolsa roja
  -- de lana, en la AH: con la ruta entera, pide también el de la Capa de seda azur)
  for id, r in pairs(ES.Data.Tailoring.recipes) do if r.fee then KNOWN_SPELLS[id] = true end end
  BAGS[2997] = 500 -- (Bolt of Woolen Cloth: sin fabricarlo antes)
  -- (sin aprender las demás de pergamino: aprendida, la Colorful Kilt pasa a 110-112)
  ScrollRoute(110, false, true)
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.ahOpen = true
  local key = (ES.L["compra también %s"]:gsub("%%s.*$", ""))
  local found
  for _, l in ipairs(ES:RouteLines("Tailoring")) do
    local sub = Plain(l.sub)
    local at = sub:find(key, 1, true)
    if l.current and at then found = sub:sub(at) end
  end
  found = expect(found, "la fila actual de la AH no dice «%s»", key)
  expect(found:find(RENAMED, 1, true), "«compra también» no nombra el pergamino de la Capa de seda azur por su objeto: «%s»", found)
  expect(not found:find(ES.Data.Tailoring.recipes[AZURE_CLOAK].name, 1, true), "«compra también» usa el nombre de la receta: «%s»", found)
end)

test("pergamino sin nombre al pintar la ruta: la fila se actualiza cuando el juego lo carga", function()
  ES:SetLanguage("en") -- (con el addon en otro idioma que el cliente, el nombre sale de los datos)
  local saved = ES.Data.ItemNames[RED_BAG_SCROLL]
  ES.Data.ItemNames[RED_BAG_SCROLL] = nil
  UNCACHED[RED_BAG_SCROLL] = true
  local page = ScrollRoute(110) and ProfessionPage("Tailoring")
  local recipe = ES.Data.Tailoring.recipes[RED_BAG].name
  local row = expect(ScrollRow(page.lines, RED_BAG_SCROLL), "no hay fila del pergamino de la Bolsa roja de lana")
  expect(Plain(row.title):find(recipe, 1, true), "sin nombre del pergamino, la fila no dice el de la receta: «%s»", Plain(row.title))
  expect(page.pendingItemIDs and page.pendingItemIDs[RED_BAG_SCROLL], "la página no espera al pergamino")
  -- (llega el objeto del juego)
  ES.Data.ItemNames[RED_BAG_SCROLL] = saved
  UNCACHED[RED_BAG_SCROLL] = nil
  FireEvent("GET_ITEM_INFO_RECEIVED", RED_BAG_SCROLL, true)
  RunTimers()
  row = expect(ScrollRow(page.lines, RED_BAG_SCROLL), "tras cargarse, no hay fila del pergamino")
  expect_eq(Plain(row.title), string.format(ES.L["Conseguir %s"], saved), "título tras cargarse el pergamino")
end)

test("las listas guardadas no llevan los pergaminos de la ruta", function()
  -- (una lista guardada es fija: al aprender la receta y gastarse el pergamino lo
  -- volvería a pedir. Los pergaminos van solo en la lista viva de la ruta)
  ScrollRoute(100, false)
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  local items = res.shopping and #res.shopping > 0 and res.shopping
    or { { itemID = 2592, quantity = 3, unit = 40, source = "ah" } }
  expect(ES.Shopping.Add("money", "lote", items), "no se añadió la lista guardada")
  for _, s in ipairs(ES.Shopping.Status().lists) do
    if s.list.kind ~= "phase" then
      for _, e in ipairs(s.items) do
        expect(e.it.itemID ~= RED_BAG_SCROLL and e.it.itemID ~= AZURE_CLOAK_SCROLL,
          "la lista guardada «%s» lleva el pergamino %d", tostring(s.list.title), e.it.itemID)
      end
    end
  end
  expect(RouteItems()[RED_BAG_SCROLL], "el pergamino dejó de estar en la lista de la ruta")
end)

test("ruta entera con los materiales comprados: sigue pidiendo el pergamino que falta", function()
  -- Con todo comprado, la ruta lo apunta (SetStocked) y, mientras puedas fabricar, no pide
  -- nada más (hold). El pergamino no cuenta para eso: si no, la lista lo dejaría de pedir
  -- o, sin él, nunca daría la compra por hecha
  local plan = ScrollRoute(100, false)
  for itemID, e in pairs(RouteItems()) do
    if itemID ~= RED_BAG_SCROLL and itemID ~= AZURE_CLOAK_SCROLL then BAGS[itemID] = e.it.need end
  end
  ES.Earn:Clear()
  ES.Shopping.Status()
  expect(ES.Planner.Stocked("Tailoring", plan, 100), "con los materiales comprados y sin los pergaminos, la compra no se da por hecha")
  -- (y lo que gasta el paso en el que estás, ya fabricado: puedes fabricarlo)
  for _, rq in ipairs(plan.steps[1].recipe.r) do BAGS[rq[1]] = math.max(BAGS[rq[1]] or 0, rq[2]) end
  ES.Earn:Clear()
  expect(ES.Planner.PhaseHold("Tailoring", plan, 100), "con todo comprado y el paso aprendido no se sigue con lo que llevas")
  local items = RouteItems()
  local red = expect(items[RED_BAG_SCROLL], "con todo comprado deja de pedir el pergamino de la Bolsa roja de lana")
  expect_eq(red.left, 1, "pergaminos de la Bolsa roja de lana que faltan")
  expect(items[AZURE_CLOAK_SCROLL] and items[AZURE_CLOAK_SCROLL].left == 1, "con todo comprado deja de pedir el pergamino de la Capa de seda azur")
end)

-- Rangos que no son ir al instructor ------------------------------------------------
-- CurseForge: subiendo First Aid hasta 225 la lista le hizo comprar de más Mageweave
-- Cloth y vendió 88. La ruta a 300 sube con Mageweave Bandage de 210 a 270 y la tanda
-- de 210 llegaba a 258: 107 telas. Pero a 225 el tope solo se sube con la misión de
-- Artesano (nivel 35); quien se queda ahí gasta 19. La tanda se para en ese rango
local MAGEWEAVE = 4338

local function FirstAidAt210(cap)
  -- (Mageweave Bandage se aprende con un manual de vendedor: aprendida, la compra no
  -- espera a conseguirla; ver Planner.RecipePending)
  KNOWN_SPELLS[10840] = true
  local _, plan = StartRoute("FirstAid", 210, 300)
  SKILLS[ES.Data.FirstAid.skillLine] = { 210, cap } -- (el tope real del personaje)
  local need, phase = ES.Planner.RouteNeed("FirstAid", plan, 210)
  return need[MAGEWEAVE] and need[MAGEWEAVE].need or 0, phase, plan
end

test("First Aid a 300 con el tope en 225: la tanda no pasa de 225", function()
  local n, phase, plan = FirstAidAt210(225)
  local st = plan.steps[#plan.steps]
  expect(st.recipe.out[1] == 8544 and st.to > 225, "la ruta ya no sube con Mageweave Bandage más allá de 225: la prueba no prueba nada")
  expect_eq(phase.batchTo or phase.to, 225, "hasta dónde llega la tanda")
  expect(n > 0 and n <= 22, "pide %d Mageweave Cloth para 210-225 (hacen falta ~19)", n)
  note("pide %d Mageweave Cloth", n)
end)

test("First Aid con Artesano ya aprendido: la tanda sigue más allá de 225", function()
  local n, phase = FirstAidAt210(300)
  expect((phase.batchTo or phase.to) > 225, "la tanda se para en 225 con el rango ya aprendido")
  expect(n > 40, "pide solo %d Mageweave Cloth", n)
end)

test("rango que pide más nivel de personaje: la tanda se para; con el nivel, no", function()
  -- Peletería: Artesano (225 → 300) pide nivel 35; Experto (150 → 225) no es un problema a 60
  local plan = PlanRoute("Leatherworking", 200, 260)
  SKILLS[ES.Data.Leatherworking.skillLine] = { 200, 225 }
  local level = UnitLevel
  UnitLevel = function() return 30 end
  expect_eq(ES.Planner.RankStop(plan, 200, 260), 225, "nivel 30: dónde se para la tanda")
  UnitLevel = level
  expect_eq(ES.Planner.RankStop(plan, 200, 260), nil, "nivel 60: dónde se para la tanda")
  -- (un rango de instructor sin requisitos no la para: Oficial, a 75)
  SKILLS[ES.Data.Leatherworking.skillLine] = { 60, 75 }
  expect_eq(ES.Planner.RankStop(PlanRoute("Leatherworking", 60, 100), 60, 100), nil, "Oficial a nivel 60")
end)

-- Por tramos, comprar por viajes (openspec fewer-route-trips, D7): con un instructor
-- lejano (Shurome, en Felwood) en el tramo, se compra de una vez lo que se fabrica hasta
-- la última visita a él. Con los mapas de verdad y el jugador junto a la AH de la capital
-- de su bando (como el simulador de viajes)
local function TripRoute(prof, from, to, faction)
  FACTION = faction
  Boot("scan")
  UseRealMaps()
  ES.db.prof[prof] = ES.db.prof[prof] or {}
  ES.db.prof[prof].byPhase = true
  SIM_POS = NpcWorld(TripStart(faction))
  -- (con el tope de su rango: la ruta cuenta con entrenar los siguientes)
  SKILLS[ES.Data[prof].skillLine] = { from, math.min(300, math.max(75, math.ceil(from / 75) * 75)) }
  OpenPage(prof)
  local page = ProfessionPage(prof)
  page.toBox._text = tostring(to)
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  ES:StartRoute(page)
  RunTimers()
  return expect(ES:LockedPlan(prof), "%s: la ruta no se fijó", prof)
end

-- Lo mismo sin viajes (sin saber con qué instructores entrena la ruta)
local function NoTrip(fn)
  local hook = ES.Planner.TrainerEvents
  ES.Planner.TrainerEvents = nil
  local ok, a, b = pcall(fn)
  ES.Planner.TrainerEvents = hook
  if not ok then error(a, 0) end
  return a, b
end

test("por viajes: Alquimia 225-275 de la Alianza con Shurome (Felwood) pide de 225 a 275", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  local plan = LearnRouteRecipes("Alchemy") -- (la de Nature Protection Potion, de Booty Bay, ya comprada)
  local ph = ES.Planner.Phase(plan, 225)
  expect(ph.trip, "el tramo no es un viaje")
  local far = ph.trip and ES.Waypoints.NPC(ph.trip.far)
  expect_eq(far and far.name, "Master Mycologist Shurome", "instructor del viaje")
  expect_eq(ph.from, 225, "el tramo empieza")
  expect_eq(ph.to, 275, "el tramo acaba")
  local plain = NoTrip(function() return ES.Planner.Phase(plan, 225) end)
  expect(plain.to < 275, "sin viajes el tramo ya llegaba a 275: la prueba no prueba nada")
  note("sin viajes: %d-%d", plain.from, plain.to)
end, { boot = false })

test("por viajes: Materiales y la Lista de compra dicen que es un viaje, hasta dónde y por qué", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  LearnRouteRecipes("Alchemy")
  local page = ProfessionPage("Alchemy")
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  local row = page.lines[1]
  expect(tostring(row.title):find("Viaje 225-275", 1, true), "la fila del modo no dice el viaje: «%s»", tostring(row.title))
  expect(tostring(row.sub):find("Shurome", 1, true),
    "la fila del modo no dice por qué: «%s»", tostring(row.sub))
  local list = expect(ES.Shopping.PhaseList("Alchemy"), "sin Lista de compra de la ruta")
  expect(tostring(list.title):find("viaje 225-275", 1, true), "la Lista de compra no dice el viaje: «%s»", tostring(list.title))
end, { boot = false })

test("por viajes: con instructores de capital, el tramo es el de siempre", function()
  -- (Sastrería 120-200 de la Alianza: Experto, en Stormwind)
  local plan = LearnRouteRecipes((function() TripRoute("Tailoring", 120, 200, "Alliance") return "Tailoring" end)())
  local events = ES.Planner.TrainerEvents(plan, 120) or {}
  expect(events[1], "la ruta no entrena nada: la prueba no prueba nada")
  for _, e in ipairs(events) do
    expect(not ES.Waypoints.IsFar(e.npc), "instructor lejos a %d: la prueba no prueba nada", e.level)
  end
  local level = 120
  while level < 200 do
    local ph = ES.Planner.Phase(plan, level)
    local plain = NoTrip(function() return ES.Planner.Phase(plan, level) end)
    expect(not ph.trip, "a %d el tramo es un viaje", level)
    expect_eq(ph.from .. "-" .. ph.to, plain.from .. "-" .. plain.to, "el tramo de " .. level)
    level = ph.to
  end
  -- (y la Lista de compra dice «tramo», como siempre)
  local list = expect(ES.Shopping.PhaseList("Tailoring"), "sin Lista de compra de la ruta")
  expect(tostring(list.title):find("tramo", 1, true), "con instructores de capital no dice «tramo»: «%s»", tostring(list.title))
end, { boot = false })

test("por viajes: una receta que hay que ir a buscar a otra ciudad corta el viaje", function()
  -- Alquimia 260-300 de la Alianza: a 265, Recipe: Elixir of Superior Defense, de Soolie
  -- Berryfizz (Ironforge); el viaje a Shurome compra hasta ahí. Con ella, sigue
  -- (desde 260: desde 230 la ruta hace ahora Stonescale Oil 250-260, que corta antes el
  -- viaje; openspec route-intermediate-points)
  local plan = TripRoute("Alchemy", 260, 300, "Alliance")
  local stop = ES.Planner.RecipeStop(plan, 261, 300)
  expect(stop and stop.from == 265, "la ruta ya no espera a la receta de 265: la prueba no prueba nada")
  local ph = ES.Planner.Phase(plan, 261)
  expect(ph.trip, "el tramo no es un viaje")
  expect_eq(ph.to, 265, "el viaje acaba")
  KNOWN_SPELLS[stop.id] = true
  ph = ES.Planner.Phase(plan, 261)
  expect(ph.to > 265, "con la receta, el viaje sigue acabando en %d", ph.to)
end, { boot = false })

-- Auditoría: donde la ruta entrena con otro instructor se acaba el viaje, pero el viaje
-- solo alarga el tramo: antes, si ese entrenamiento caía dentro del tramo de siempre, lo
-- recortaba y había que volver a comprar antes
test("por viajes: entrenar con otro instructor no acorta el tramo de siempre", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  local plan = LearnRouteRecipes("Alchemy")
  local plain = NoTrip(function() return ES.Planner.Phase(plan, 225) end)
  expect(plain.to - plain.from >= 2, "el tramo de siempre es de %d-%d: la prueba no prueba nada", plain.from, plain.to)
  local SHUROME, CITY = 259585, TripStart("Alliance") -- (CITY: junto a la AH, no lejos)
  expect(ES.Waypoints.IsFar(SHUROME) and not ES.Waypoints.IsFar(CITY), "Shurome no está lejos o la ciudad sí")
  local cut = plain.from + 1 -- (otro instructor dentro del tramo de siempre)
  local hook = ES.Planner.TrainerEvents
  ES.Planner.TrainerEvents = function()
    return { { level = plain.from, npc = SHUROME, ids = { SHUROME } }, { level = cut, npc = CITY, ids = { CITY } } }
  end
  local ok, ph = pcall(ES.Planner.Phase, plan, 225)
  ES.Planner.TrainerEvents = hook
  expect(ok, "el tramo da error: %s", tostring(ph))
  if not ok then return end
  expect(ph.to >= plain.to, "el viaje acorta el tramo: %d-%d, sin viajes %d-%d", ph.from, ph.to, plain.from, plain.to)
end, { boot = false })

-- Auditoría: saber con qué instructores entrena la ruta no busca el más cercano en cada
-- paso (se hacía en cada tramo y el asistente pide tramos al pintar, con Shortest Path
-- Forever midiendo el tiempo de viaje de cada uno)
test("por viajes: el tramo no busca el instructor más cercano de cada paso", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  local plan = LearnRouteRecipes("Alchemy")
  ES:RouteLock("Alchemy").trainers = nil
  local WP = ES.Waypoints
  local nearest, calls = WP.Nearest, 0
  WP.Nearest = function(...) calls = calls + 1 return nearest(...) end
  local ok, ph = pcall(ES.Planner.Phase, plan, 225)
  WP.Nearest = nearest
  expect(ok, "el tramo da error: %s", tostring(ph))
  local events = ES.Planner.TrainerEvents(plan, 225) or {}
  expect(#events >= 3, "la ruta entrena %d veces: la prueba no prueba nada", #events)
  expect(calls <= 1, "un tramo busca el instructor más cercano %d veces", calls)
end, { boot = false })

-- Red de seguridad: si lo nuevo de los viajes falla con un caso no visto, el tramo es el
-- de siempre (sin alargarlo) y el error queda en /cj errores; no se rompe la compra
test("por viajes: si falla, el tramo de siempre y el error apuntado", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  local plan = LearnRouteRecipes("Alchemy")
  local plain = NoTrip(function() return ES.Planner.Phase(plan, 225) end)
  ES.db.errorLog = nil
  local hook = ES.Planner.TrainerEvents
  ES.Planner.TrainerEvents = function() error("fallo de prueba en los viajes") end
  local ok, ph = pcall(ES.Planner.Phase, plan, 225)
  local okNeed, need = pcall(ES.Planner.PhaseNeed, plan, 225)
  ES.Planner.TrainerEvents = hook
  expect(ok, "el tramo da error: %s", tostring(ph))
  expect(okNeed and need, "la compra del tramo da error: %s", tostring(need))
  if not ok then return end
  expect(not ph.trip, "con el fallo, el tramo sigue siendo un viaje")
  expect_eq(ph.from .. "-" .. ph.to, plain.from .. "-" .. plain.to, "tramo con el fallo")
  local e = ES.db.errorLog and ES.db.errorLog[1]
  expect(e and e.kind == "comprar por viajes" and e.msg:find("fallo de prueba", 1, true), "el error no se apuntó en /cj errores")
  -- (provocado a propósito: si no, el lanzador da la prueba por fallida)
  for i = #RECORDED_ERRORS, 1, -1 do
    if RECORDED_ERRORS[i]:find("fallo de prueba en los viajes", 1, true) then table.remove(RECORDED_ERRORS, i) end
  end
end, { boot = false })

test("por viajes: el margen del viaje no pasa de la suma de los de sus tramos", function()
  TripRoute("Alchemy", 225, 275, "Alliance")
  local plan = LearnRouteRecipes("Alchemy")
  local trip, ph = ES.Planner.PhaseNeed(plan, 225)
  expect(ph and ph.trip, "el tramo no es un viaje")
  local sum, phases = {}, 0
  local level = 225
  while level < ph.to do
    local need, p = NoTrip(function() return ES.Planner.PhaseNeed(plan, level) end)
    for id, n in pairs(need) do sum[id] = (sum[id] or 0) + (n.target - n.expected) end
    phases = phases + 1
    level = p.batchTo or p.to
  end
  expect(phases > 1, "sin viajes es un solo tramo: la prueba no prueba nada")
  for id, n in pairs(trip) do
    local m = n.target - n.expected
    expect(m <= (sum[id] or 0) + 1e-6, "%s: margen del viaje %.1f, de los tramos %.1f", ES:DataItemName(id) or id, m, sum[id] or 0)
  end
end, { boot = false })

-- Precio de antes que ya no está (Shopping.StalePrice). Discord: la ruta de Cocina
-- pedía 133 Strider Meat a 21c (había una subasta así al empezarla); se vendieron, en
-- la AH quedaban a 3s21c y la Lista de compra y el asistente seguían diciendo 21c
local STRIDER_MEAT, STRIDER_STEW = 5469, 6416
local MEAT_NOW = { 321, 115, 322, 27, 323, 126, 324, 82, 325, 88, 725, 9, 1000, 283 }

local function SetMeat(ladder, scanTime)
  local key = ES:RealmKey()
  if scanTime then
    -- (un escaneo nuevo: el mismo con otra hora; la ruta empezada guarda los precios del suyo)
    local old, items = ES.db.scans[key], {}
    for id, e in pairs(old.items) do items[id] = e end
    ES.db.scans[key] = { time = scanTime, total = old.total, unique = old.unique, items = items }
  end
  local qty = 0
  for i = 2, #ladder, 2 do qty = qty + ladder[i] end
  ES.db.scans[key].items[STRIDER_MEAT] = { listings = 10, quantity = qty, minUnit = ladder[1], avgUnit = ladder[1],
    median = ES.Planner.MedianPrice(ladder), ladder = ladder }
end

-- Ruta de Cocina 50-125 empezada con 200 Strider Meat a 21c a la venta
local function StartMeatRoute()
  local cheap = { 21, 200 }
  for _, v in ipairs(MEAT_NOW) do cheap[#cheap + 1] = v end
  SetMeat(cheap)
  KNOWN_SPELLS[STRIDER_STEW] = true -- (receta de pergamino: si no, la lista no pide su carne)
  local page, plan = StartRoute("Cooking", 50, 125)
  local meat = expect(ItemsOf(ES.Shopping.Status())[STRIDER_MEAT], "la lista de la ruta no pide Strider Meat")
  expect_eq(math.floor(meat.it.unit + 0.5), 21, "precio de la carne en la ruta")
  expect(not meat.stale, "sin escaneo nuevo ya dice que el precio es viejo")
  return page, plan
end

test("ruta empezada: lo barato de entonces ya no está y la lista dice el precio de ahora", function()
  StartMeatRoute()
  local lock = ES:RouteLock("Cooking")
  SetMeat(MEAT_NOW, lock.scanTime + 3600)
  BAGS[STRIDER_MEAT] = 10
  local meat = expect(ItemsOf(ES.Shopping.Status())[STRIDER_MEAT], "la lista ya no pide Strider Meat")
  expect(meat.left > 0, "no falta carne")
  local stale = expect(meat.stale, "con todo a 3s21c, la lista no avisa (sigue a %s/u)", tostring(meat.it.unit))
  expect(stale >= 321 and stale < 330, "precio de ahora: %s", tostring(stale))
  expect_eq(math.floor(meat.it.unit + 0.5), 21, "el precio de la ruta no cambia solo")
  -- La fila de la pestaña lo dice: el precio de la fila ya es el de ahora
  -- (fix-shopping-current-prices), en naranja
  expect_eq(math.floor(meat.unit + 0.5), math.floor(stale + 0.5), "la lista no cuenta el precio de ahora")
  OpenPage("shopping")
  -- (la «~» se pinta con un icono al enseñarla)
  local prefix = ES.L["AH ~%s/u"]:match("^(.-)~")
  local price = ES.Money(math.floor(stale + 0.5)) .. "/u"
  local found
  for l in AllText():gmatch("[^\n]+") do
    local at = l:find(prefix, 1, true)
    if at and l:find(price, at, true) then found = l end
  end
  expect(found, "la pestaña no dice «%s%s»", prefix, price)
  -- Actualizar precios: la ruta ya va con los de ahora y no se avisa
  ES:RefreshRoutePrices("Cooking")
  local after = ItemsOf(ES.Shopping.Status())[STRIDER_MEAT]
  expect(not (after and after.stale), "con los precios actualizados sigue avisando")
end, { state = "scan" })

test("ruta empezada: el asistente avisa en la compra de lo que ya no está barato", function()
  StartMeatRoute()
  SetMeat(MEAT_NOW, ES:RouteLock("Cooking").scanTime + 3600)
  local lines = ES:RouteLines("Cooking", { buy = true, lean = true })
  local row
  for _, l in ipairs(lines) do
    if l.buyRow == "ah" and l.buyItems and l.buyItems[1].itemID == STRIDER_MEAT then row = l end
  end
  row = expect(row, "el asistente no tiene la fila de comprar Strider Meat")
  expect(row.stale and row.stale >= 321, "la fila no avisa del precio de ahora (%s)", tostring(row.stale))
  local want = string.format(ES.L["ahora ~%s/u"], ES.Money(math.floor(row.stale + 0.5)))
  expect(tostring(row.bannerSub):find(want, 1, true), "el banner no lo dice: %s", tostring(row.bannerSub))
  ResetTooltip()
  row.tooltip({})
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(ES.L["Pulsa Actualizar precios en la ruta para rehacerla con los precios de ahora."], 1, true),
    "el tooltip no dice que se pulse Actualizar precios")
end, { state = "scan" })

test("precio viejo: un poco más caro o sin escaneo nuevo no avisa; en una lista guardada, sí", function()
  local S = ES.Shopping
  SetMeat({ 21, 50, 25, 500 }, NOW + 60)
  expect(not S.StalePrice(STRIDER_MEAT, 40, 21, NOW), "de 21c a 21c-25c no es precio viejo")
  expect(not S.StalePrice(STRIDER_MEAT, 40, 21, NOW + 60), "el mismo escaneo no es más nuevo")
  SetMeat(MEAT_NOW, NOW + 120)
  expect(not S.StalePrice(STRIDER_MEAT, 2, 21, NOW), "por 2 unidades (6s de diferencia) no se avisa")
  expect(S.StalePrice(STRIDER_MEAT, 40, 21, NOW), "40 a 21c con todo a 3s21c no avisa")
  -- (una lista guardada: sus precios son de cuando se añadió, list.t)
  SetMeat({ 21, 200 }, NOW - 60)
  ES.Shopping.Add("calc", "carne", { { itemID = STRIDER_MEAT, quantity = 40, unit = 21, source = "ah" } })
  expect(not ItemsOf(ES.Shopping.Status(), "calc")[STRIDER_MEAT].stale, "lista recién añadida")
  SetMeat(MEAT_NOW, NOW + 60)
  expect(ItemsOf(ES.Shopping.Status(), "calc")[STRIDER_MEAT].stale, "lista guardada con lo barato vendido")
end, { state = "scan" })

-- Discord 19-12: «my shopping list always says 0c each». Sin precio al hacer la lista y sin
-- él en el último escaneo, cada fila decía «AH ~0c/u» y 0c: parecía gratis. Ahora «sin
-- precio», «?» en vez de 0c y « + N sin precio» junto a lo que falta
test("material sin precio en la lista ni en el escaneo: dice «sin precio», no 0c", function()
  local DREAMFOIL = 13463
  ES.db.scans[ES:RealmKey()].items[DREAMFOIL] = nil
  ES.Shopping.Add("calc", "elixir", {
    { itemID = DREAMFOIL, quantity = 20, source = "ah" },              -- (sin precio)
    { itemID = STRIDER_MEAT, quantity = 5, unit = 21, source = "ah" }, -- (con precio)
  })
  NOW = NOW + 60
  ES.db.scans[ES:RealmKey()].time = NOW -- (un escaneo más nuevo que la lista, y sin Dreamfoil)
  local st = ES.Shopping.Status()
  local items = ItemsOf(st, "calc")
  expect(items[DREAMFOIL].noPrice, "Dreamfoil sin precio no se marca como tal")
  expect(not items[STRIDER_MEAT].noPrice, "Strider Meat tiene precio y sale como sin precio")
  expect_eq(st.noPrice, 1, "materiales sin precio")
  expect_eq(st.bySource.ah.noPrice, 1, "materiales de la AH sin precio")
  OpenPage("shopping")
  local text = AllText()
  local zero = string.format(ES.L["AH ~%s/u"], ES.Money(0))
  expect(not text:find(zero, 1, true), "la pestaña dice «%s»", zero)
  expect(text:find(ES.L["sin precio"], 1, true), "la pestaña no dice «%s»", ES.L["sin precio"])
  expect(text:find(string.format(ES.L[" + %d sin precio"], 1), 1, true), "lo que falta no dice que hay 1 sin precio")
end, { state = "scan" })

-- openspec fix-shopping-current-prices. Bruno: lista de la Calculadora (Gloves of Spell
-- Mastery) con «4× Mooncloth · AH ~38g 87s/u» y la Mooncloth a 41g 50s en la AH, con su
-- escaneo de hacía 3 min. La lista guardaba el precio de cuando se hizo y solo avisaba
-- con un 50 % más caro; ahora lo que falta se cuenta al precio del último escaneo
test("lista guardada: con un escaneo más nuevo, lo que falta va al precio de ese escaneo", function()
  SetMeat({ 21, 200 }, NOW - 60)
  ES.Shopping.Add("calc", "carne", { { itemID = STRIDER_MEAT, quantity = 40, unit = 21, source = "ah" } })
  local before = ItemsOf(ES.Shopping.Status(), "calc")[STRIDER_MEAT]
  expect_eq(math.floor(before.unit + 0.5), 21, "sin escaneo nuevo, el precio de la lista")
  expect(not before.repriced, "sin escaneo nuevo dice que es el del escaneo")
  -- Un poco más caro (no es «lo barato ya no está»): 24c-25c
  SetMeat({ 24, 10, 25, 500 }, NOW + 60)
  OpenPage("shopping")
  ES:RefreshAllViews() -- (lo que hace un escaneo al acabar)
  local st = ES.Shopping.Status()
  local meat = ItemsOf(st, "calc")[STRIDER_MEAT]
  expect(not meat.stale, "un 15 %% más caro avisa de precio viejo")
  expect(meat.repriced, "con un escaneo más nuevo no se usa su precio")
  local want = (10 * 24 + 30 * 25) / 40
  expect(math.abs(meat.unit - want) < 0.01, "precio de ahora %.2f, quería %.2f", meat.unit, want)
  expect(math.abs(st.bySource.ah.cost - 40 * want) < 0.5, "lo que falta suma %s, no %s", tostring(st.bySource.ah.cost), tostring(40 * want))
  -- La fila de la pestaña (repintada) lo dice, y el tooltip el precio de la lista
  local row
  for _, l in ipairs(ES.shoppingPage.lines or {}) do if l.item == STRIDER_MEAT then row = l end end
  row = expect(row, "la pestaña no tiene la fila de Strider Meat")
  expect_eq(math.floor(row.unit + 0.5), 25, "la fila no va al precio de ahora")
  expect(tostring(row.sub):find(ES.Money(25) .. "/u", 1, true), "la fila no dice %s/u: %s", ES.Money(25), tostring(row.sub))
  ResetTooltip()
  row.tooltip({})
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(string.format(ES.L["Precio de tu último escaneo. Cuando se hizo la lista: %s/u."], ES.Money(21)), 1, true),
    "el tooltip no dice el precio de la lista: %s", tip)
end, { state = "scan" })

-- openspec fix-partial-buy-skip. Bruno (Sastrería 254-295): el asistente pedía «Compra 4×
-- Runecloth» y con comprar 1 pasaba al paso siguiente: en cuanto podía fabricar una vez,
-- la ruta daba por buena la compra (Planner.PhaseHold) y la fila desaparecía
local RUNE_THREAD = 14341
local function RuneThreadRoute()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  local plan = LearnRouteRecipes("Tailoring")
  SKILLS[ES.Data.Tailoring.skillLine] = { 256, 300 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  for id, n in pairs(ES.Planner.PhaseNeed(plan, 256)) do BAGS[id] = math.ceil(n.target) end
  BAGS[RUNE_THREAD] = 0
end
local function RuneThreadRow()
  local row, cur
  for _, l in ipairs(ES:RouteLines("Tailoring", { buy = true }) or {}) do
    if l.buyRow and l.buyItems and l.buyItems[1].itemID == RUNE_THREAD then row = l end
    if l.current then cur = cur or l end
  end
  return row, cur
end

test("ruta empezada: comprar 1 de los que pide la fila no la da por hecha", function()
  RuneThreadRoute()
  local row, cur = RuneThreadRow()
  expect(row, "sin Rune Thread no hay fila que lo compre")
  local want = row.buyItems[1].quantity
  expect(cur == row, "sin Rune Thread el paso actual no es comprarlo: %s", cur and Plain(cur.title) or "nada")
  BAGS[RUNE_THREAD] = 1
  row, cur = RuneThreadRow()
  expect(row, "con 1 de %d comprado, la fila de Rune Thread desaparece", want)
  expect_eq(row.buyItems[1].quantity, want - 1, "Rune Thread que faltan")
  expect(cur == row, "con 1 de %d comprado, el paso actual ya no es comprar: %s", want, cur and Plain(cur.title) or "nada")
  -- Todo comprado: a fabricar
  BAGS[RUNE_THREAD] = want
  row, cur = RuneThreadRow()
  expect(not row, "con todo comprado sigue la fila de Rune Thread")
  expect(cur and cur.stepRecipe, "con todo comprado el paso actual no es fabricar: %s", cur and Plain(cur.title) or "nada")
end, { boot = false })

test("ruta empezada: la compra a medias se olvida al subir de nivel", function()
  RuneThreadRoute()
  RuneThreadRow()
  BAGS[RUNE_THREAD] = 1
  RuneThreadRow()
  SKILLS[ES.Data.Tailoring.skillLine] = { 257, 300 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  local row, cur = RuneThreadRow()
  expect(cur and cur.stepRecipe, "tras subir un punto con lo que llevas, el paso actual no es fabricar: %s", cur and Plain(cur.title) or "nada")
end, { boot = false })

-- openspec buy-cushion: cuánto se compra en amarillo y verde (Segura o Media, en Opciones).
-- Optimista se quitó (openspec remove-lucky-cushion: doblaba los viajes a la AH sin
-- ahorrar oro); guardada, cuenta como Segura
local BOLT_RUNECLOTH = 14048
test("compra en amarillo: media pide menos que segura; optimista guardada cuenta como segura", function()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  local plan = LearnRouteRecipes("Tailoring")
  local got = {}
  for _, c in ipairs({ "safe", "mean", "lucky" }) do
    ES.db.buyCushion = c
    local need = ES.Planner.PhaseNeed(plan, 254)
    got[c] = need[BOLT_RUNECLOTH] and need[BOLT_RUNECLOTH].target or 0
  end
  ES.db.buyCushion = "lucky"
  expect_eq(ES.Planner.BuyCushion(), "safe", "Optimista guardada")
  ES.db.buyCushion = nil
  note("Bolt of Runecloth del tramo: segura %d · media %d · (optimista guardada) %d", got.safe, got.mean, got.lucky)
  expect(got.mean < got.safe, "media (%d) no pide menos que segura (%d)", got.mean, got.safe)
  expect_eq(got.lucky, got.safe, "Optimista guardada compra como Segura")
  local opt
  for _, o in ipairs(ES.OPTIONS or {}) do if o.key == "buyCushion" then opt = o end end
  if opt then expect_eq(#opt.choices, 2, "opciones de cuánto compras (Segura y Media)") end
end, { boot = false })

test("pestaña Ruta: arriba, el modo de compra con su tramo (sin la fila del nivel); el clic cambia", function()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  LearnRouteRecipes("Tailoring")
  local lines = ES:RouteLines("Tailoring")
  expect(lines[1].buyModeRow, "la primera fila de la Ruta no es la del modo de compra: %s", Plain(lines[1].title))
  for _, l in ipairs(lines) do
    expect(not l.buyCushionRow and not l.segmented, "la Ruta sigue con la fila del nivel de compra: %s", Plain(l.title))
  end
  expect(Plain(lines[1].title):find(Plain(ES.L["Compras: por tramos"]), 1, true), "el modo por defecto no es por tramos: %s", Plain(lines[1].title))
  -- (con el tramo, de qué nivel a qué nivel, como en Materiales)
  local ph = select(2, ES.Planner.PhaseNeed(ES:LockedPlan("Tailoring"), 254))
  local range = string.format("%d-%d", ph.from, ph.batchTo or ph.to)
  expect(Plain(lines[1].title):find(range, 1, true), "la fila del modo no dice el tramo %s: %s", range, Plain(lines[1].title))
  note("%s", Plain(lines[1].title))
  lines[1].onClick()
  expect(not ES.Shopping.ByPhase("Tailoring"), "el clic en el modo no pasa a la ruta entera")
  lines = ES:RouteLines("Tailoring")
  expect(Plain(lines[1].title):find(Plain(ES.L["Compras: la ruta entera"]), 1, true), "la fila no dice ruta entera: %s", Plain(lines[1].title))
  -- (el asistente no la lleva)
  for _, l in ipairs(ES:RouteLines("Tailoring", { buy = true })) do
    expect(not l.buyModeRow, "el asistente lleva la fila de cómo compras")
  end
end, { boot = false })
-- openspec route-leftovers: con la ruta completada, lo que ha sobrado de toda la ruta y
-- dónde se vende (AH o vendedor, como la pestaña Inventario), arriba de Profit; en la
-- Ruta, una fila que lleva allí en vez de la nota del último paso (no se repite)
test("ruta completada: lo que sobra, en Profit con dónde venderlo; en la Ruta, una fila que lleva allí", function()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  local plan = LearnRouteRecipes("Tailoring")
  local lock = ES:RouteLock("Tailoring")
  local page = ProfessionPage("Tailoring")
  -- Llegas al final con material de la ruta en las bolsas
  local mat = plan.shopping[1].itemID
  SKILLS[ES.Data.Tailoring.skillLine] = { lock.to, 300 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  ES:CalculatePlan(page)
  RunTimers()
  expect(ES:RouteLock("Tailoring") and ES:RouteLock("Tailoring").completed, "la ruta no sale como completada")
  BAGS[mat] = 7
  local lines = ES:RouteLines("Tailoring")
  local pointer
  for _, l in ipairs(lines) do
    if l.leftoverPointer then pointer = l end
    expect(not l.leftoverNote, "con la ruta completada sigue la nota del último paso: %s", Plain(l.sub))
  end
  expect(pointer, "la Ruta completada no dice que ha sobrado material")
  note("%s · %s", Plain(pointer.title), Plain(pointer.sub))
  pointer.onClick()
  expect_eq(page.view, "profit", "la fila no lleva a Profit")
  local row, total
  for _, l in ipairs(page.lines) do
    if l.leftoverRow and l.item == mat then row = l end
    if l.leftoverTotal then total = l end
  end
  expect(page.lines[1] and page.lines[1].section == ES.L["Te ha sobrado de la ruta"], "Profit no empieza por lo que ha sobrado")
  expect(row, "Profit no lista el material que ha sobrado")
  local sub = Plain(row.sub)
  note("%s ×7: %s", ES:DataItemName(mat) or mat, sub)
  expect(sub:find("AH", 1, true) or sub:find(Plain(ES.L["vendedor: %d a %s"]):match("^[^:]+"), 1, true) or sub:find(ES.L["no se vende"], 1, true),
    "no dice dónde venderlo: %s", sub)
  expect(total, "falta la fila del total de lo que ha sobrado")
  -- Sin nada en las bolsas, ni fila ni sección
  BAGS[mat] = 0
  for _, l in ipairs(ES:RouteLines("Tailoring")) do expect(not l.leftoverPointer, "sin nada en las bolsas sigue la fila de lo que sobra") end
  ES:SelectProfessionView(page, "profit")
  for _, l in ipairs(page.lines) do expect(not l.leftoverRow, "sin nada en las bolsas sigue la sección de lo que sobra") end
end, { boot = false })

-- openspec row-text-cuts: la fila de comprar de Materiales, sin repetir lo que dice el
-- clic ni lo que ya dice la sección (Bruno, captura: «Click: open the AH purchase of 1675 ·
-- You have 50/1725 · 1675 missing · AH · 4s 97c/u…», cortado)
test("Materiales con la AH abierta: la fila de comprar no repite lo que falta ni dice AH", function()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  LearnRouteRecipes("Tailoring")
  local page = ProfessionPage("Tailoring")
  local open = ES.IsAuctionHouseOpen
  ES.IsAuctionHouseOpen = function() return true end
  ES:SelectProfessionView(page, "shop")
  local row
  for _, l in ipairs(page.lines) do
    if l.onClick and l.item and Plain(l.sub):find(Plain(ES.L["Clic: "]), 1, true) then row = row or l end
  end
  ES.IsAuctionHouseOpen = open
  local sub = expect(row, "no hay fila de comprar en la AH") and Plain(row.sub)
  note("%s", sub)
  local missing = tonumber(sub:match("(%d+)"))
  expect(sub:find(string.format(ES.L["comprar %d"], missing), 1, true), "el clic no dice «comprar %d»: %s", missing, sub)
  local faltan = Plain(ES.L["Tienes %d/%d · faltan %s%d|r"]):match("· (%S+)")
  local margen = (Plain(ES.L["%d para los pasos + %d de margen"]):gsub("%%d ", "")):sub(1, 10)
  expect(not sub:find(faltan, 1, true), "repite lo que falta: %s", sub)
  expect(not sub:find("AH ", 1, true) and not sub:find(margen, 1, true),
    "dice AH o el margen (están en la sección y el tooltip): %s", sub)
  local letters = #(sub:gsub("|T.-|t", "--"):gsub("[\128-\191]", ""))
  expect(letters <= 70, "la fila sigue larga (%d letras): %s", letters, sub)
end, { boot = false })
-- openspec leftover-note: en el paso hecho, qué ha sobrado de sus materiales y adónde va
test("paso hecho: dice lo que sobra, lo que usa la ruta y dónde vender el resto", function()
  Boot("scan")
  StartRoute("Tailoring", 254, 295)
  local plan = LearnRouteRecipes("Tailoring")
  local st = plan.steps[1]
  local r = ES.Data.Tailoring.recipes[st.id]
  -- Ya pasado el primer paso, con material suyo en las bolsas: uno que pide el siguiente y
  -- otro que ya no pide nadie (se vende)
  local later = {}
  for i = 2, #plan.steps do
    for _, rq in ipairs(ES.Data.Tailoring.recipes[plan.steps[i].id].r or {}) do later[rq[1]] = true end
  end
  local used, spare
  for _, rq in ipairs(r.r) do
    if later[rq[1]] then used = used or rq[1] else spare = spare or rq[1] end
  end
  expect(used and spare, "la ruta de prueba no tiene un material que siga y otro que no")
  SKILLS[ES.Data.Tailoring.skillLine] = { st.to, 300 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  BAGS[used], BAGS[spare] = 3, 4
  local done
  for _, l in ipairs(ES:RouteLines("Tailoring")) do
    if l.done and l.stepRecipe == st.id then done = l end
  end
  expect(done and done.leftoverNote, "el paso hecho no dice lo que sobra")
  local sub = Plain(done.sub)
  note("%s", sub)
  expect(sub:find(ES:DataItemName(used), 1, true), "no nombra %s (lo usa la ruta): %s", ES:DataItemName(used), sub)
  expect(sub:find(ES:DataItemName(spare), 1, true), "no nombra %s (sobra): %s", ES:DataItemName(spare), sub)
  local sell = sub:find(Plain(ES.L["véndelos en la AH"]), 1, true) or sub:find(Plain(ES.L["véndelos al vendedor"]), 1, true)
    or sub:find(Plain(ES.L["gástalos («Gasta lo que sobra»)"]), 1, true)
  expect(sell, "no dice dónde venderlo: %s", sub)
  expect(sub:find(Plain(ES.L["los usa el paso de %s"]):gsub("%%s", ""), 1, true), "no dice que la ruta lo usa: %s", sub)
  -- Sin nada en las bolsas, el paso hecho no dice nada más
  BAGS[used], BAGS[spare] = 0, 0
  for _, l in ipairs(ES:RouteLines("Tailoring")) do
    if l.done and l.stepRecipe == st.id then expect(not l.leftoverNote, "sin material en las bolsas sigue la nota") end
  end
end, { boot = false })

-- Bruno (captura): «Buying: trip by trip · Trip 1-80 (…) · in batches (…» cortado con sitio
-- de sobra. Las filas sin valor a la derecha (el modo de compra) reservaban la columna del
-- valor, 170 px vacíos: ahora llegan hasta el borde
test("filas sin valor: el texto llega hasta el borde, sin la columna vacía del valor", function()
  StartRoute("Tailoring", 254, 295)
  local page = ProfessionPage("Tailoring")
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local seen = {}
  for i, row in ipairs(page.rows or {}) do
    local orig = row.title.SetPoint
    row.title.SetPoint = function(fs, p, rel, rp, x, y)
      if p == "RIGHT" and rel == row then seen[i] = x end
      return orig(fs, p, rel, rp, x, y)
    end
  end
  ES:RenderPlan(page)
  RunTimers()
  local mode
  for i, l in ipairs(page.lines) do if l.buyModeRow then mode = i end end
  expect(mode, "la Ruta no lleva la fila del modo de compra")
  expect(seen[mode] and seen[mode] > -40, "la fila del modo (sin valor) acaba a %s px del borde", tostring(seen[mode]))
  local total
  for i, l in ipairs(page.lines) do if l.value and l.value ~= "" and page.rows[i] then total = i end end
  expect(total and seen[total] and seen[total] <= -170, "una fila con valor ya no deja su columna: %s", tostring(total and seen[total]))
end)
---------------------------------------------------------------------------
-- Objetos sueltos (openspec shopping-any-item; Discord, LadyXan: Bronze Tube para una
-- misión y Big Iron Fishing Pole no se podían poner en la lista)
---------------------------------------------------------------------------
local BRONZE_TUBE, FISHING_POLE = 4371, 6367

-- Un cliente que carga los objetos al pedirlos: lo de UNCACHED no está hasta RequestLoad
local function AsyncItems()
  local asked = {}
  C_Item = {
    IsItemDataCachedByID = function(id) return not UNCACHED[id] end,
    RequestLoadItemDataByID = function(id)
      asked[#asked + 1] = id
      C_Timer.After(0.05, function() UNCACHED[id] = nil end)
    end,
  }
  return asked
end

local function ItemRow(itemID)
  for _, l in ipairs(ES.shoppingPage.lines or {}) do if l.item == itemID then return l end end
end

local function Type(text)
  local page = ES.shoppingPage
  page.add:SetFocus()
  page.add:GetScript("OnEditFocusGained")(page.add)
  page.add:SetText(text)
  page.addRefresh()
end

test("objeto suelto: escribir «5 bronze tube» lo añade con su cantidad y su precio", function()
  OpenPage("shopping")
  local page = ES.shoppingPage
  Type("5 bronze tube")
  expect(page.addResults:IsShown(), "no salen resultados")
  expect_eq(page.addResults.rows[1].itemID, BRONZE_TUBE, "primer resultado")
  expect(page.addResults.rows[1].text:GetText():find("5× ", 1, true), "el resultado no dice la cantidad")
  page.add:GetScript("OnEnterPressed")(page.add)
  expect_eq(page.add:GetText(), "", "la casilla no se vacía")
  local it = expect(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE], "no está en la lista")
  expect_eq(it.left, 5, "cuántos faltan")
  expect(it.unit > 0, "sin precio")
  expect(ES.Shopping.Wants(BRONZE_TUBE), "la compra en la AH no lo reconoce como de la lista")
  local row = expect(ItemRow(BRONZE_TUBE), "la pestaña no tiene su fila")
  -- − y + en la fila; por debajo de 1 no baja; la ✕ lo quita y con él la lista
  row.onStep(5)
  expect_eq(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE].left, 10, "tras +5")
  row.onStep(-50)
  expect_eq(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE].left, 1, "no baja de 1")
  ES.Shopping.AddItem(BRONZE_TUBE, 2)
  expect_eq(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE].left, 3, "añadirlo otra vez suma")
  ItemRow(BRONZE_TUBE).onSkip()
  expect_eq(#ES.Shopping.Lists(), 0, "listas tras quitarlo")
end, { state = "scan" })

test("objeto suelto que no sale en ninguna receta: su nombre se carga y se compra en la AH", function()
  ITEM_INFO[FISHING_POLE] = { name = "Big Iron Fishing Pole", sell = 100 }
  UNCACHED[FISHING_POLE] = true
  expect(not ES.Data.ItemNames[FISHING_POLE], "está en los datos: la prueba no prueba nada")
  ES:CurrentScan().items[FISHING_POLE] = { minUnit = 25000, quantity = 1, listings = 1, median = 25000, ladder = { 25000, 1 } }
  AsyncItems()
  OpenPage("shopping")
  local page = ES.shoppingPage
  Type("big iron f") -- (sin la f, Big Iron Bomb, que sí está en los datos)
  expect_eq(page.addResults.rows[1].itemID, nil, "aún sin nombre y ya sale")
  expect_eq(Plain(page.addResults.rows[1].text:GetText()), ES.L["Buscando nombres…"], "mientras se cargan")
  RunTimers()
  expect_eq(page.addResults.rows[1].itemID, FISHING_POLE, "al llegar su nombre")
  -- Con «big iron» salen las dos
  Type("big iron")
  expect_eq(page.addResults.found, 2, "resultados de «big iron»")
  Type("big iron f")
  page.addResults.rows[1]:GetScript("OnClick")(page.addResults.rows[1])
  local e = expect(ItemsOf(ES.Shopping.Status(), "items")[FISHING_POLE], "no está en la lista")
  expect_eq(e.it.source, "ah", "de dónde sale")
  expect_eq(e.unit, 25000, "precio del escaneo")
  -- Comprar siguiente lo abre
  local id, n = ES.Shopping.NextToBuy(ES.Shopping.Status())
  expect_eq(id, FISHING_POLE, "lo siguiente que comprar")
  expect_eq(n, 1, "cuántos")
  -- El precio es siempre el del último escaneo, y el tooltip no compara con «0c»
  ES:CurrentScan().items[FISHING_POLE] = { minUnit = 50000, quantity = 1, listings = 1, median = 50000, ladder = { 50000, 1 } }
  ES:RenderShopping()
  local row = ItemRow(FISHING_POLE)
  expect_eq(row.unit, 50000, "precio tras otro escaneo")
  expect(not row.stale, "avisa de precio viejo")
  local tip = table.concat(TooltipLines(row.tooltip, {}), "\n")
  expect(not tip:find("Cuando se hizo la lista", 1, true), "el tooltip compara con un precio que no hay: %s", tip)
end, { state = "scan" })

test("objeto suelto: arrastrarlo a la casilla o Mayús+clic en su enlace", function()
  local cursor
  GetCursorInfo = function() if cursor then return "item", cursor, "item:" .. cursor end end
  ClearCursor = function() cursor = nil end
  local hook
  HandleModifiedItemClick = function() end
  local old = hooksecurefunc
  hooksecurefunc = function(a, b, c) if a == "HandleModifiedItemClick" then hook = b elseif old then old(a, b, c) end end
  OpenPage("shopping")
  local page = ES.shoppingPage
  cursor = FISHING_POLE
  page.add:GetScript("OnReceiveDrag")(page.add)
  expect_eq(cursor, nil, "el cursor sigue con el objeto")
  expect_eq(ItemsOf(ES.Shopping.Status(), "items")[FISHING_POLE].left, 1, "arrastrado")
  -- Sin nada en el cursor, un clic en la casilla no añade nada
  page.add:GetScript("OnMouseDown")(page.add)
  local shift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local link = "|cffffffff|Hitem:" .. BRONZE_TUBE .. "::::|h[Bronze Tube]|h|r"
  expect(hook, "sin gancho de los enlaces")
  hook(link)
  expect(not ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE], "sin la casilla activa, Mayús+clic también añade")
  page.add:SetFocus()
  page.add:SetText("20 ")
  hook(link)
  IsShiftKeyDown = shift
  expect_eq(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE].left, 20, "con la cantidad escrita")
end, { state = "scan" })

test("objetos sueltos: se buscan en cada idioma y un nombre que empieza por número no es cantidad", function()
  for _, l in ipairs(ES.LANGS) do
    ES:SetLanguage(l.key)
    local found = ES.Shopping.Search("3 " .. ES:DataItemName(BRONZE_TUBE))
    local ok = false
    for _, id in ipairs(found) do ok = ok or id == BRONZE_TUBE end
    expect(ok, "%s: «%s» no lo encuentra", l.key, ES:DataItemName(BRONZE_TUBE))
  end
  ES:SetLanguage("en")
  ES.Shopping.DropNameIndex()
  ES.Data.ItemNames[6292] = "10 Pound Mud Snapper"
  local found, qty = ES.Shopping.Search("10 pound mud")
  expect_eq(found[1], 6292, "10 Pound Mud Snapper")
  expect_eq(qty, 1, "su cantidad")
  found, qty = ES.Shopping.Search("4x 10 pound mud")
  expect_eq(found[1], 6292, "con la cantidad delante")
  expect_eq(qty, 4, "la cantidad de delante")
end, { state = "scan" })

test("objetos sueltos: arriba de la lista, pero las bolsas cuentan antes para las demás", function()
  ES.Shopping.AddItem(BRONZE_TUBE, 5)
  ES.Shopping.Add("calc", "x", { { itemID = BRONZE_TUBE, quantity = 4, unit = 800, source = "vendor" } })
  -- (añadida después de la de objetos sueltos: aun así, esta va primera)
  BAGS[BRONZE_TUBE] = 6
  local st = ES.Shopping.Status()
  expect_eq(st.lists[1].list.kind, "items", "la primera")
  expect_eq(ItemsOf(st, "items")[BRONZE_TUBE].left + ItemsOf(st, "calc")[BRONZE_TUBE].left, 3, "falta entre las dos")
  expect_eq(ItemsOf(st, "calc")[BRONZE_TUBE].left, 0, "la de la Calculadora, llena")
  -- Y no se va aunque se añadan muchas listas
  for i = 1, 25 do ES.Shopping.Add("calc", "l" .. i, { { itemID = 2592, quantity = 1, unit = 1, source = "ah" } }) end
  expect(ItemsOf(ES.Shopping.Status(), "items")[BRONZE_TUBE], "25 listas nuevas echan los objetos sueltos")
  expect(#ES.Shopping.Lists() <= 20, "%d listas", #ES.Shopping.Lists())
end, { state = "scan" })
