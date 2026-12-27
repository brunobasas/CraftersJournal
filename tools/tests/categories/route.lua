-- Subir profesiones: la portada, la página de cada profesión y las rutas que calcula
-- el planificador, con los precios fijos de tools/tests/fixtures.lua

local function Finite(x) return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge end

-- Lo que cumple cualquier ruta válida (devuelve los problemas, vacío si ninguno)
local function RouteProblems(prof, plan, from, to)
  local bad = {}
  local function Bad(...) bad[#bad + 1] = string.format(...) end
  if type(plan) ~= "table" then return { "no hay ruta" } end
  if plan.from ~= from or plan.to ~= to then Bad("de %s a %s (pedida de %d a %d)", tostring(plan.from), tostring(plan.to), from, to) end
  local recipes = ES.Data[prof].recipes
  local prevFrom, prevTo = from, from
  for i, s in ipairs(plan.steps) do
    local r = recipes[s.id]
    local where = string.format("paso %d (%s, %s-%s)", i, r and r.name or tostring(s.id), tostring(s.from), tostring(s.to))
    if not r then Bad("%s: receta que no es de %s", where, prof) end
    if not (s.from and s.to and s.from <= s.to) then Bad("%s: niveles al revés", where) end
    if s.from and s.from < prevFrom then Bad("%s: el nivel baja (antes %d)", where, prevFrom) end
    if s.from and s.from < from or (s.to and s.to > to) then Bad("%s: fuera de la ruta", where) end
    if not (Finite(s.crafts) and s.crafts > 0) then Bad("%s: fabricaciones %s", where, tostring(s.crafts)) end
    if not (Finite(s.unitCost) and s.unitCost >= 0) then Bad("%s: coste por fabricación %s", where, tostring(s.unitCost)) end
    if r then
      -- Gris al fabricarla: ya no da puntos
      if s.from >= r.t[4] then Bad("%s: gris a %d (gris desde %d)", where, s.from, r.t[4]) end
      -- Se aprende antes de usarla
      local learn = ES.Planner.LearnSkill(r, ES:PlanOptions(prof, from, to))
      if not learn then Bad("%s: no se puede aprender", where)
      elseif learn > s.from then Bad("%s: se aprende a %d y se usa a %d", where, learn, s.from) end
    end
    prevFrom, prevTo = s.from or prevFrom, s.to or prevTo
  end
  for _, k in ipairs({ "reagentCost", "fees", "resale", "net" }) do
    if not Finite(plan[k]) then Bad("%s = %s", k, tostring(plan[k])) end
  end
  if Finite(plan.reagentCost) and plan.reagentCost < 0 then Bad("materiales negativos: %s", plan.reagentCost) end
  if Finite(plan.fees) and plan.fees < 0 then Bad("instructor negativo: %s", plan.fees) end
  if Finite(plan.resale) and plan.resale < 0 then Bad("reventa negativa: %s", plan.resale) end
  -- El total es la suma de sus partes
  local sum = (plan.reagentCost or 0) + (plan.fees or 0) + (plan.toolsCost or 0) - (plan.resale or 0)
  if Finite(plan.net) and math.abs(plan.net - sum) > 1 then
    Bad("total %.0f y materiales + instructor + herramientas - reventa = %.0f", plan.net, sum)
  end
  if not (type(plan.reached) == "number" and plan.reached > from and plan.reached <= to) then
    Bad("llega a %s", tostring(plan.reached))
  end
  return bad
end

-- Si no llega al objetivo, ¿lo dice? (lo que ve el jugador: las filas de la página)
local function SaysWhyItStops(prof, from, to)
  SKILLS[ES.Data[prof].skillLine] = { from, to }
  local page
  OpenPage(prof)
  page = ProfessionPage(prof)
  page.toBox._text = tostring(to)
  if page.toBox._scripts.OnEnterPressed then page.toBox._scripts.OnEnterPressed(page.toBox) end
  RunTimers()
  local plan = page.plan
  expect(plan, "la página no tiene ruta")
  if plan.reached >= to then return true end
  -- La fila "El plan se queda en N" con su motivo
  for _, l in ipairs(page.lines or {}) do
    if tostring(l.title):find(L_STOP, 1, true) and tostring(l.title):find(tostring(plan.reached), 1, true) then
      return true, tostring(l.sub)
    end
  end
  return false, string.format("la ruta llega a %d de %d y la página no dice dónde se para ni por qué", plan.reached, to)
end
L_STOP = "El plan se queda en"

local function Summary(prof, plan)
  local recipes = ES.Data[prof].recipes
  local list = {}
  for _, s in ipairs(plan.steps) do
    local r = recipes[s.id]
    list[#list + 1] = string.format("%d-%d %s ×%d", s.from, s.to, r and (r.nameEN or r.name) or tostring(s.id), s.crafts)
  end
  return {
    reached = plan.reached, steps = #plan.steps, recipes = list,
    net = math.floor(plan.net + 0.5), fees = math.floor(plan.fees + 0.5),
    reagents = math.floor(plan.reagentCost + 0.5), resale = math.floor(plan.resale + 0.5),
  }
end

-- Interfaz ------------------------------------------------------------------------

local function VisitProfessions()
  OpenPage("home")
  for _, prof in ipairs(ProfessionKeys()) do
    ES:SelectPage(prof)
    RunTimers()
    local page = expect(ProfessionPage(prof), "falta la página de %s", prof)
    expect(page:IsShown(), "la página de %s no se ve", prof)
  end
  -- Flechas: dan la vuelta a todas las profesiones
  ES:SelectPage("Leatherworking")
  local seen = {}
  for _ = 1, #ProfessionKeys() do
    ES:SelectSiblingPage(1)
    RunTimers()
    seen[ES.db.lastPage] = true
  end
  for _, prof in ipairs(ProfessionKeys()) do expect(seen[prof], "las flechas no pasan por %s", prof) end
end

test("portada y páginas de profesión: usuario nuevo", VisitProfessions, { state = "empty" })
test("portada y páginas de profesión: con un escaneo", VisitProfessions, { state = "scan" })
test("portada y páginas de profesión: datos completos", VisitProfessions, { state = "full" })

test("sin escaneo, la ruta dice que escanees", function()
  OpenPage("Leatherworking")
  local page = ProfessionPage("Leatherworking")
  local text = AllText()
  expect(text:find("scan", 1, true) or text:find("Escanea", 1, true) or text:find("escane", 1, true),
    "no dice que hay que escanear")
end, { state = "empty" })

test("la página de una profesión calcula su ruta al abrirla", function()
  SKILLS[ES.Data.Tailoring.skillLine] = { 50, 75 }
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  expect_eq(page.from, 50, "nivel detectado")
  expect(page.plan and #page.plan.steps > 0, "no hay ruta en la página")
  local bad = RouteProblems("Tailoring", page.plan, page.plan.from, page.plan.to)
  expect(#bad == 0, "ruta de la página:\n    %s", table.concat(bad, "\n    "))
end)

-- CurseForge: "falta 105-135 de Encantamiento" tras dejar la ruta a medias. La lista
-- estaba bajada hasta el paso actual (la abre así el asistente); al dejar la ruta se
-- rehace desde tu nivel, más corta, y se quedaba desplazada más allá del final: las
-- primeras filas, arriba y fuera de la vista, y un hueco vacío debajo
test("ruta más corta tras dejarla: la lista no se queda desplazada más allá del final", function()
  local page = StartRoute("Tailoring", 1, 150)
  local longH = expect(page.content._height, "la lista no tiene alto")
  -- Bajada hasta el final de la ruta larga
  page.scroll:SetVerticalScroll(math.max(0, longH - page.scroll:GetHeight()))
  local before = page.scroll:GetVerticalScroll()
  -- Subes casi hasta el objetivo y dejas la ruta: se rehace desde ahí, mucho más corta
  SKILLS[ES.Data.Tailoring.skillLine] = { 140, 150 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  -- (lo que hace el botón Dejar ruta)
  ES:StopRoute("Tailoring")
  ES:ClearHomeCache()
  ES:CalculatePlan(page)
  RunTimers()
  expect_eq(page.plan.from, 140, "la ruta nueva empieza en tu nivel")
  local shortH = page.content._height
  expect(shortH < before, "la ruta nueva no es más corta (%s y antes bajada %s): la prueba no prueba nada", tostring(shortH), tostring(before))
  local range = math.max(0, shortH - page.scroll:GetHeight())
  local cur = page.scroll:GetVerticalScroll()
  expect(cur <= range, "desplazada %s con un máximo de %s: las primeras %s px de la ruta quedan fuera de la vista",
    tostring(cur), tostring(range), tostring(cur - range))
end, { state = "scan" })

-- CurseForge: "Profit ignora las Small Silk Pack". Estaban (la primera fila), pero la
-- lista seguía bajada como la de Materiales y quedaban arriba, fuera de la vista
test("al cambiar de vista la lista empieza arriba", function()
  local page = StartRoute("Tailoring", 1, 150)
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  local h = expect(page.content._height, "la lista no tiene alto")
  page.scroll:SetVerticalScroll(math.max(0, h - page.scroll:GetHeight()))
  expect(page.scroll:GetVerticalScroll() > 0, "Materiales no se puede bajar: la prueba no prueba nada")
  ES:SelectProfessionView(page, "profit")
  RunTimers()
  expect_eq(page.scroll:GetVerticalScroll(), 0, "desplazamiento de Profit")
  -- Abierta desde el asistente, la vista Ruta sigue bajando hasta el paso actual
  SKILLS[ES.Data.Tailoring.skillLine] = { 140, 150 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  ES:SelectProfessionView(page, "route")
  RunTimers()
  expect_eq(page.scroll:GetVerticalScroll(), 0, "desplazamiento de Ruta al cambiar de vista")
  ES.Assistant.Update()
  ES.Assistant.OpenWindow("route")
  RunTimers()
  expect(page.scroll:GetVerticalScroll() > 0, "abierta desde el asistente no baja hasta el paso actual")
end, { state = "scan" })

-- Intermedios con la ruta empezada: la fila "Fabrica N× <Bolt>" pide los que da el paño
-- que pide la compra (por tramos: el del tramo). CurseForge: la compra del tramo pedía
-- 32 Silk Cloth y la fila "Fabrica 82× Bolt of Silk Cloth", los de toda la ruta. Con
-- los precios de las pruebas, la ruta de Sastrería 120-150 usa Bolt of Woolen Cloth

-- Ruta de Sastrería 120-150 empezada, con el modo de compra `byPhase` (nil: el de por
-- defecto, por tramos; false: ruta entera). Devuelve un resumen del primer intermedio
-- de la ruta: { item, whole (lo que gasta la ruta), row (lo que pide su fila), raw
-- (su material), per (material por unidad), buy (lo que pide la compra de ese material) }
local function PrepRoute(byPhase)
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = byPhase
  local page = StartRoute("Tailoring", 120, 150)
  local plan = LearnRouteRecipes("Tailoring") -- (sin esperar a una receta de vendedor)
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local c = expect(plan.crafted[1], "la ruta de Sastrería 120-150 no fabrica intermedios: la prueba no prueba nada")
  local res = { page = page, plan = plan, item = c.itemID, whole = ES.Planner.CraftedTotal(c) }
  for _, l in ipairs(page.lines or {}) do
    if l.item == c.itemID and l.stepRecipe then res.row = tonumber(tostring(l.title):match("(%d+)×")) break end
  end
  expect(res.row, "no hay fila de fabricar %d en la vista Ruta", c.itemID)
  local rq = c.recipe.r[1]
  res.raw, res.per = rq[1], rq[2] / ((c.recipe.out and c.recipe.out[2]) or 1)
  local need = ES.Planner.RouteNeed("Tailoring", plan, 120)
  res.buy = need[res.raw] and need[res.raw].need or 0
  note("fila: %s × %d · compra: %d × %d (%s por unidad) · ruta entera: %d", tostring(res.row), res.item,
    res.buy, res.raw, tostring(res.per), res.whole)
  return res
end

-- La fila pide lo que da el material de la compra, redondeando hacia arriba
local function RowMatchesBuy(r)
  expect(r.buy > 0, "la compra no pide el material del intermedio")
  expect(r.row * r.per >= r.buy and r.row * r.per < r.buy + r.per,
    "la fila pide %d (son %s de material) y la compra %d", r.row, tostring(r.row * r.per), r.buy)
end

-- Pasado el paso que lo fabrica, el intermedio que aún falta para los siguientes es el
-- paso actual (Bolt of Silk Cloth del paso de 120 estando en 131: el asistente seguía en
-- el paso de 131 sin poder fabricarlo)
test("ruta empezada: el intermedio de un paso ya pasado que aún falta es el paso actual", function()
  local r = PrepRoute(false)
  local c = r.plan.crafted[1]
  local at
  for _, l in ipairs(r.page.lines or {}) do
    if l.item == r.item and l.stepRecipe then at = tonumber(l.level) break end
  end
  local passed
  for _, st in ipairs(r.plan.steps) do
    if st.from == at then passed = st end
  end
  expect(passed and passed.to < 150, "no hay paso de %s antes de 150 tras el que seguir", tostring(at))
  KNOWN_SPELLS[c.recipe.id] = true
  BAGS[r.raw] = c.recipe.r[1][2]
  SKILLS[ES.Data.Tailoring.skillLine] = { passed.to, 150 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  local row, cur
  -- (sin las filas de compra: al empezar el tramo, comprar va delante)
  for _, l in ipairs(ES:RouteLines("Tailoring") or {}) do
    if l.item == r.item and l.stepRecipe and not row then row = l end
    if l.current and not cur then cur = l end
  end
  row = expect(row, "a %d ya no sale la fila de fabricar %d", passed.to, r.item)
  expect(row == cur, "a %d el paso actual es «%s», no «%s»", passed.to, tostring(cur and cur.title), tostring(row.title))
end, { state = "scan" })

test("ruta empezada por tramos: la fila del intermedio pide lo del tramo, como la compra", function()
  local r = PrepRoute(nil)
  expect(r.row < r.whole, "la fila pide %d, los de toda la ruta (%d), no los del tramo", r.row, r.whole)
  RowMatchesBuy(r)
end, { state = "scan" })

-- Con el colchón de la compra (openspec fewer-route-trips, D8): más que lo de media de
-- toda la ruta (82 Bolt of Silk Cloth) y lo que da el Silk que pide la compra
test("ruta empezada con ruta entera: la fila del intermedio pide lo que queda de ruta, con margen", function()
  local r = PrepRoute(false)
  expect(r.row > r.whole, "la fila pide %d, no más que lo de media de la ruta (%d)", r.row, r.whole)
  RowMatchesBuy(r)
end, { state = "scan" })

test("cambiar de modo con la ruta empezada cambia la fila del intermedio", function()
  local r = PrepRoute(nil)
  local function Row()
    ES:RenderPlan(r.page)
    RunTimers()
    for _, l in ipairs(r.page.lines) do
      if l.item == r.item and l.stepRecipe then return tonumber(tostring(l.title):match("(%d+)×")) end
    end
  end
  ES.db.prof.Tailoring.byPhase = false
  local whole = Row()
  expect(whole and whole > r.whole and whole ~= r.row, "con ruta entera pide %s (de media en la ruta %d, en el tramo %d)",
    tostring(whole), r.whole, r.row)
  ES.db.prof.Tailoring.byPhase = nil
  expect_eq(Row(), r.row, "otra vez por tramos")
end, { state = "scan" })

-- Puntos que la ruta deja de ganar con un intermedio que fabrica luego, ya en gris
-- (openspec route-intermediate-points). Jugador de Forever, 2026-12-17: Sastrería
-- 143-170 Azure Silk Cloak y a 170 «fabrica 89 Bolt of Mageweave», que hasta 150 aún
-- daban puntos. Por cada intermedio de plan.crafted (de esta profesión, que da puntos):
-- los niveles de su tramo de color (desde que se aprende hasta el gris o hasta que se
-- fabrica) que la ruta sube con otra receta y que esas fabricaciones habrían cubierto.
-- Devuelve { { name, points, made, from, id, winFrom, winTo } }
local function MissedIntermediatePoints(prof, plan, from, to)
  local opts = ES:PlanOptions(prof, from, to)
  local at = {}
  for _, st in ipairs(plan.steps or {}) do for s = st.from, st.to - 1 do at[s] = st.id end end
  local out = {}
  for _, c in ipairs(plan.crafted or {}) do
    local r = c.recipe
    if r and r.id and not c.prof and not r.intermediate and not r.conversion and r.t and ES.Data[prof].recipes[r.id] then
      local learn = math.max(from, ES.Planner.LearnSkill(r, opts) or r.train or 1)
      local made = ES.Planner.CraftedTotal(c) / ((r.out and r.out[2]) or 1)
      local crafts, n = 0, 0
      local last = math.min(r.t[4], c.from or r.t[4], plan.reached or to)
      for s = learn, last - 1 do
        local p = ES.Planner.Chance(r.t, s)
        if at[s] and at[s] ~= r.id and p > 0 then
          crafts = crafts + 1 / p
          if crafts > made then break end
          n = n + 1
        end
      end
      if n > 0 then
        out[#out + 1] = { name = r.nameEN or r.name, points = n, made = math.floor(made), from = c.from, id = r.id,
          winFrom = learn, winTo = last }
      end
    end
  end
  return out
end
ROUTE_MISSED_POINTS = MissedIntermediatePoints -- (pruebas sueltas)

-- Rutas de 1 a 300 de cada profesión, e instantánea ------------------------------

for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring", "Cooking", "FirstAid" }) do
  test("ruta de 1 a 300: " .. prof, function()
    -- Lo que cuesta calcularla, en lo que no depende del equipo ni de lo que esté
    -- haciendo (con WoW abierto y las pruebas en paralelo, los segundos llegan a
    -- duplicarse sin cambiar nada): las pasadas del planificador y las instrucciones de
    -- Lua que ejecuta (con el mismo código, siempre las mismas). Una ruta que de golpe
    -- tarda mucho más se ve antes de publicar. Los segundos, solo como dato
    local ticks = 0
    local passes0, cpu0 = ES.Planner.passes, os.clock()
    debug.sethook(function() ticks = ticks + 1 end, "", 1000) -- (una llamada cada 1000 instrucciones)
    local ok, plan = pcall(PlanRoute, prof, 1, 300)
    debug.sethook()
    if not ok then error(plan, 0) end
    local passes, cpu = ES.Planner.passes - passes0, os.clock() - cpu0
    budget("pasadas 1-300 " .. prof, passes, 0.15, 5)
    budget("millones de instrucciones 1-300 " .. prof, math.floor(ticks / 100 + 0.5) / 10, 0.15, 2)
    note("%.1f s de CPU (solo informativo: depende del equipo y de la carga)", cpu)
    local bad = RouteProblems(prof, plan, 1, 300)
    -- Un intermedio que se fabrica luego en gris y que antes daba puntos: la misma ruta
    -- con un paso de su receta en su tramo de color no puede salir más barata y con
    -- menos fabricaciones (openspec route-intermediate-points). Si sale más cara, dejarlo
    -- para después es lo bueno (los Solid Blasting Powder de Ingeniería en verde)
    local function Crafts(p)
      local n = 0
      for _, st in ipairs(p.steps) do n = n + st.crafts + (st.aheadCrafts or 0) end
      for _, c in ipairs(p.crafted or {}) do n = n + c.quantity end
      return n
    end
    for _, m in ipairs(MissedIntermediatePoints(prof, plan, 1, 300)) do
      if m.points >= 3 then
        local o = ES:PlanOptions(prof, 1, 300)
        o.forced, o.via = {}, plan.ctx.via
        for s, id in pairs(plan.choice) do o.forced[s] = id end
        for s = m.winFrom, m.winTo - 1 do o.forced[s] = m.id end
        local alt = ES.Planner:Plan(ES.Data[prof], o)
        note("%s %d-%d: %d puntos; con su paso %+.0f cobre y %+.0f fabricaciones", m.name, m.winFrom, m.winTo, m.points,
          alt.net - plan.net, Crafts(alt) - Crafts(plan))
        if alt.reached >= plan.reached and alt.net < plan.net - 100 and Crafts(alt) <= Crafts(plan) then
          bad[#bad + 1] = string.format("%s: %d puntos que daba a %d-%d y se fabrican %d ya en gris a %s (con su paso, %.0f cobre menos)",
            m.name, m.points, m.winFrom, m.winTo, m.made, tostring(m.from), plan.net - alt.net)
        end
      end
    end
    note("%d pasos, llega a %s, total %.0f cobre%s", #plan.steps, tostring(plan.reached), plan.net,
      (plan.reached or 0) < 300 and (" · se para: " .. tostring(plan.why or plan.stuck or (plan.missingPrice and "falta precio de " .. tostring(next(plan.missingPrice))) or "info pendiente")) or "")
    expect(#bad == 0, "%s:\n    %s", prof, table.concat(bad, "\n    "))
    snapshot("ruta 1-300 " .. prof, Summary(prof, plan))
  end)
end

-- Icono "Recetas en verde" (CurseForge: "an option to NOT use green skill up recipes";
-- "Menos fabricaciones" dejaba 20 o más puntos verdes en varias rutas 1-300)
local function GreenPoints(prof, plan)
  local out = {}
  for _, st in ipairs(plan.steps) do
    local r = ES.Data[prof].recipes[st.id]
    for s = st.from, st.to - 1 do
      if r and r.t and s >= r.t[3] then out[#out + 1] = { s = s, name = r.nameEN or r.name } end
    end
  end
  return out
end

test("icono recetas en verde: activado por defecto, el clic lo cambia y recalcula", function()
  OpenPage("Enchanting")
  local page = expect(ProfessionPage("Enchanting"), "falta la página de Enchanting")
  local b = expect(page.greenButton, "falta el icono de recetas en verde")
  expect(not b.cross:IsShown(), "el icono sale tachado por defecto")
  expect_eq(ES:PlanOptions("Enchanting", 1, 300).noGreen, nil, "por defecto la ruta usa verdes")
  local key = ES:StableRouteKey("Enchanting", 1, 300, 300)
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES.db.prof.Enchanting.noGreen, true, "el clic no lo desactiva")
  expect(b.cross:IsShown(), "desactivado no sale tachado")
  expect_eq(ES:PlanOptions("Enchanting", 1, 300).noGreen, true, "no pasa al plan")
  expect(ES:StableRouteKey("Enchanting", 1, 300, 300) ~= key, "la caché no distingue el icono")
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES.db.prof.Enchanting.noGreen, nil, "el segundo clic no lo vuelve a activar")
  expect_eq(ES:StableRouteKey("Enchanting", 1, 300, 300), key, "activado, la clave de siempre")
  -- Sin la opción, el recargo de siempre
  expect_eq(ES.Planner.GreenRisk({ 1, 2, 3, 13 }, 8, 0.5), ES.Planner.GreenRisk({ 1, 2, 3, 13 }, 8, 0.5, {}), "recargo sin la opción")
  expect(ES.Planner.GreenRisk({ 1, 2, 3, 13 }, 8, 0.5, { noGreen = true }) > 10 * ES.Planner.GreenRisk({ 1, 2, 3, 13 }, 8, 0.5), "con la opción, el recargo no sube")
end)

-- Discord (0.77.0, «Guide route included a vendor recipe despite me having disabled
-- them»): con todo desactivado salvo «Menos fabricaciones», la ruta de Sastrería mandaba de
-- Stormwind a Feralas a por Pattern: Azure Silk Cloak (7089, Brienna Starglow): no es de
-- stock limitado, y no había forma de quitar las recetas de vendedor. Icono «Recetas de
-- vendedor» (settings.noVendors): desactivado, ningún vendedor cuenta
local DISCORD_TAILORING = { useQuests = false, noLimited = true, useBags = false, fewerCrafts = true, noGreen = true }

-- Pasos de la ruta cuya receta se consigue en un vendedor: "nombre (pergamino)"
local function VendorSteps(prof, plan)
  local out = {}
  for _, st in ipairs(plan.steps) do
    local r = st.id and ES.Data[prof].recipes[st.id]
    if r and r.scroll and not ES:IsRecipeKnown(st.id) then
      local src = ES.Planner.RecipeSource(plan.ctx, r)
      if src and src.buy and src.buy.kind == "vendor" then out[#out + 1] = string.format("%s (%d)", r.name, r.scroll) end
    end
  end
  return out
end

for _, faction in ipairs({ "Alliance", "Horde" }) do
  test("sin recetas de vendedor: Sastrería 1-300 (" .. faction .. ", opciones del jugador de Discord) no manda a ningún vendedor", function()
    FACTION, NPC_FACTION = faction, faction
    ES.db.prof = ES.db.prof or {}
    local settings = {}
    for k, v in pairs(DISCORD_TAILORING) do settings[k] = v end
    ES.db.prof.Tailoring = settings
    -- Lo de antes: con los vendedores, la ruta usa Azure Silk Cloak (la prueba mira algo)
    local before = VendorSteps("Tailoring", PlanRoute("Tailoring", 1, 300))
    expect(#before > 0, "con vendedores, la ruta de Sastrería ya no usa ninguna receta de vendedor: la prueba no prueba nada")
    note("con vendedores: %s", table.concat(before, ", "))
    if faction == "Alliance" then
      expect(table.concat(before, ","):find("(7089)", 1, true), "con vendedores, no sale Azure Silk Cloak (el caso de Discord)")
    end
    settings.noVendors = true
    expect_eq(ES:PlanOptions("Tailoring", 1, 300).noVendors, true, "la opción no pasa al plan")
    local plan = PlanRoute("Tailoring", 1, 300)
    local after = VendorSteps("Tailoring", plan)
    expect(#after == 0, "sin vendedores, la ruta aún aprende recetas de vendedor: %s", table.concat(after, ", "))
    local bad = RouteProblems("Tailoring", plan, 1, 300)
    expect(#bad == 0, "ruta sin vendedores no válida:\n    %s", table.concat(bad, "\n    "))
  end)
end

test("sin recetas de vendedor: las 8 profesiones 1-300 dan una ruta válida sin vendedores", function()
  for _, prof in ipairs(ProfessionKeys()) do
    ES.db.prof[prof] = { noVendors = true }
    local plan = PlanRoute(prof, 1, 300)
    local bad = RouteProblems(prof, plan, 1, 300)
    expect(#bad == 0, "%s: ruta sin vendedores no válida:\n    %s", prof, table.concat(bad, "\n    "))
    local vend = VendorSteps(prof, plan)
    expect(#vend == 0, "%s: aún aprende recetas de vendedor: %s", prof, table.concat(vend, ", "))
    note("%s: %d pasos, llega a %s", prof, #plan.steps, tostring(plan.reached or plan.to))
  end
end)

-- Sin vendedores, Sastrería se para en 255 con la AH de las pruebas (lo que sigue son
-- pergaminos): el motivo dice que es por el icono, no que no los venda nadie
test("sin recetas de vendedor: si la ruta se para, el motivo nombra el icono", function()
  ES.db.prof.Tailoring = { noVendors = true }
  local ok, why = SaysWhyItStops("Tailoring", 225, 300)
  expect(ok, why)
  note("motivo: %s", tostring(why))
  expect(why ~= true and tostring(why):find("pergaminos de vendedor", 1, true), "el motivo no dice que son de vendedor: «%s»", tostring(why))
end)

test("sin recetas de vendedor: Azure Silk Cloak sale de la AH y el tooltip dice por qué", function()
  local WP = ES.Waypoints
  local recipe
  for _, r in pairs(ES.Data.Tailoring.recipes) do if r.scroll == 7089 then recipe = r end end
  expect(recipe, "falta Azure Silk Cloak (7089) en los datos")
  local prices = { [7089] = { minUnit = 50000, listings = 1 } }
  local on = WP.RecipeSource(recipe, prices, true, true, nil)
  expect(on.vendors[1] and on.best.kind == "vendor", "con vendedores, Azure Silk Cloak se compra al vendedor (%s)", tostring(on.best and on.best.kind))
  expect(not on.limited, "Azure Silk Cloak no es de stock limitado: por eso no la quitaba el otro icono")
  local off = WP.RecipeSource(recipe, prices, true, true, true)
  expect_eq(off.vendorsOff, "all", "vendorsOff")
  expect_eq(off.best and off.best.kind, "ah", "sin vendedores, la mejor fuente")
  local none = WP.RecipeSource(recipe, {}, true, nil, true)
  expect(not none.best, "sin vendedores y sin AH, la receta no tiene de dónde salir")
  -- El tooltip de los iconos
  OpenPage("Tailoring")
  local page = expect(ProfessionPage("Tailoring"), "falta la página de Tailoring")
  local b = expect(page.vendorButton, "falta el icono de recetas de vendedor")
  expect(not b.cross:IsShown(), "el icono sale tachado por defecto")
  expect_eq(ES:PlanOptions("Tailoring", 1, 300).noVendors, nil, "por defecto la ruta cuenta con los vendedores")
  local key = ES:StableRouteKey("Tailoring", 1, 300, 300)
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES.db.prof.Tailoring.noVendors, true, "el clic no lo desactiva")
  expect(b.cross:IsShown(), "desactivado no sale tachado")
  expect(ES:StableRouteKey("Tailoring", 1, 300, 300) ~= key, "la caché no distingue el icono")
  ResetTooltip()
  b:GetScript("OnEnter")(b)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(ES.L["Recetas de vendedor"], 1, true), "el tooltip no lleva el nombre:\n    %s", tip)
  local lim = expect(page.limitedButton, "falta el icono de stock limitado")
  ResetTooltip()
  lim:GetScript("OnEnter")(lim)
  tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(ES.L["Ahora no cambia nada: las recetas de vendedor están desactivadas."], 1, true),
    "el icono de stock limitado no dice que ahora no cambia nada:\n    %s", tip)
  -- (Bruno: en gris y sin clic mientras no cambia nada)
  expect(lim.disabled, "con las recetas de vendedor desactivadas, el icono de stock limitado no sale en gris")
  local limBefore = ES.db.prof.Tailoring.noLimited
  lim:GetScript("OnClick")(lim)
  expect_eq(ES.db.prof.Tailoring.noLimited, limBefore, "en gris, el clic cambia el icono de stock limitado")
  expect(not tip:find(ES.L["Pulsa para cambiarlo."], 1, true), "en gris, el tooltip dice que se puede pulsar")
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES.db.prof.Tailoring.noVendors, nil, "el segundo clic no lo vuelve a activar")
  expect(not lim.disabled, "con las recetas de vendedor activadas, el icono de stock limitado sigue en gris")
  expect_eq(ES:StableRouteKey("Tailoring", 1, 300, 300), key, "activado, la clave de siempre")
end)

-- Bruno: «¿cómo saco de la ruta tener que comprar recipes en la AH?». Pasos de comprar
-- Pattern: Wizardweave Robe y Felcloth Shoulders en la AH y ningún icono para quitarlos.
-- Icono «Recetas de la Casa de Subastas» (settings.noAHRecipes): desactivado, el pergamino
-- anunciado en la AH no cuenta

-- Pasos de la ruta cuya receta se compra en la AH: "nombre (pergamino)"
local function AHSteps(prof, plan)
  local out = {}
  for _, st in ipairs(plan.steps) do
    local r = st.id and ES.Data[prof].recipes[st.id]
    if r and r.scroll and not ES:IsRecipeKnown(st.id) then
      local src = ES.Planner.RecipeSource(plan.ctx, r)
      if src and src.buy and src.buy.kind == "ah" then out[#out + 1] = string.format("%s (%d)", r.name, r.scroll) end
    end
  end
  return out
end

-- Pone a la venta en la AH del escaneo los pergaminos de `prof` (a 1 g), para que la
-- ruta tenga recetas de la AH que quitar
local function ScrollsOnAH(prof)
  local scan = ES.db.scans[ES:RealmKey()]
  for _, r in pairs(ES.Data[prof].recipes) do
    if r.scroll and not scan.items[r.scroll] then
      scan.items[r.scroll] = { listings = 1, quantity = 1, minUnit = 10000, avgUnit = 10000, median = 10000, ladder = { 10000, 1 } }
    end
  end
end

test("sin recetas de la AH: Sastrería 1-300 no compra ningún pergamino en la AH", function()
  ScrollsOnAH("Tailoring")
  ES.db.prof.Tailoring = { noVendors = true }
  local before = AHSteps("Tailoring", PlanRoute("Tailoring", 1, 300))
  expect(#before > 0, "con la AH, la ruta no compra ningún pergamino en ella: la prueba no prueba nada")
  note("con la AH: %s", table.concat(before, ", "))
  ES.db.prof.Tailoring.noAHRecipes = true
  expect_eq(ES:PlanOptions("Tailoring", 1, 300).noAHRecipes, true, "la opción no pasa al plan")
  local plan = PlanRoute("Tailoring", 1, 300)
  local after = AHSteps("Tailoring", plan)
  expect(#after == 0, "sin recetas de la AH, la ruta aún compra pergaminos en ella: %s", table.concat(after, ", "))
  local bad = RouteProblems("Tailoring", plan, 1, 300)
  expect(#bad == 0, "ruta sin recetas de la AH no válida:\n    %s", table.concat(bad, "\n    "))
  note("sin AH ni vendedores, llega a %s", tostring(plan.reached))
end)

-- Hasta dónde llega cada profesión solo con recetas de instructor (sin AH, vendedores,
-- misiones ni Merchant's Favor; con los precios de las pruebas): para decírselo a Bruno
test("sin recetas de la AH: las 8 profesiones 1-300 dan una ruta válida", function()
  for _, prof in ipairs(ProfessionKeys()) do
    ScrollsOnAH(prof) -- (todos sus pergaminos a la venta: la ruta los compraría)
    ES.db.prof[prof] = { noAHRecipes = true }
    local plan = PlanRoute(prof, 1, 300)
    local bad = RouteProblems(prof, plan, 1, 300)
    expect(#bad == 0, "%s: ruta sin recetas de la AH no válida:\n    %s", prof, table.concat(bad, "\n    "))
    local ah = AHSteps(prof, plan)
    expect(#ah == 0, "%s: aún compra pergaminos en la AH: %s", prof, table.concat(ah, ", "))
    local only = { noAHRecipes = true, noVendors = true, useQuests = false }
    ES.db.prof[prof] = only
    local p2 = PlanRoute(prof, 1, 300)
    note("%s: sin AH llega a %s; solo instructor, a %s", prof, tostring(plan.reached), tostring(p2.reached))
  end
end)

test("sin recetas de la AH: Azure Silk Cloak sale del vendedor, el icono recalcula y el motivo lo nombra", function()
  local WP = ES.Waypoints
  local recipe
  for _, r in pairs(ES.Data.Tailoring.recipes) do if r.scroll == 7089 then recipe = r end end
  expect(recipe, "falta Azure Silk Cloak (7089) en los datos")
  local cheap = { [7089] = { minUnit = 1, listings = 1 } }
  expect_eq(WP.RecipeSource(recipe, cheap, true, nil, nil, nil).best.kind, "ah", "a 1 c en la AH, la mejor fuente")
  local off = WP.RecipeSource(recipe, cheap, true, nil, nil, true)
  expect(off.ahOff and off.ah, "sin recetas de la AH, src.ah sigue y ahOff lo marca")
  expect_eq(off.best and off.best.kind, "vendor", "sin recetas de la AH, la mejor fuente")
  expect(not WP.RecipeSource(recipe, cheap, true, nil, true, true).best, "sin AH ni vendedores no hay de dónde sacarla")
  -- El icono
  OpenPage("Tailoring")
  local page = expect(ProfessionPage("Tailoring"), "falta la página de Tailoring")
  local b = expect(page.ahRecipeButton, "falta el icono de recetas de la AH")
  expect(not b.cross:IsShown(), "el icono sale tachado por defecto")
  local key = ES:StableRouteKey("Tailoring", 1, 300, 300)
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES.db.prof.Tailoring.noAHRecipes, true, "el clic no lo desactiva")
  expect(b.cross:IsShown(), "desactivado no sale tachado")
  expect(ES:StableRouteKey("Tailoring", 1, 300, 300) ~= key, "la caché no distingue el icono")
  ResetTooltip()
  b:GetScript("OnEnter")(b)
  expect(table.concat(TOOLTIP, "\n"):find(ES.L["Recetas de la Casa de Subastas"], 1, true), "el tooltip no lleva el nombre")
  b:GetScript("OnClick")(b)
  RunTimers()
  expect_eq(ES:StableRouteKey("Tailoring", 1, 300, 300), key, "activado, la clave de siempre")
  -- Primeros auxilios con sus pergaminos en la AH llega a 300; sin recetas de la AH se
  -- para, y el motivo nombra el icono (no «no están en la AH»)
  ScrollsOnAH("FirstAid")
  ES.db.prof.FirstAid = { noAHRecipes = true }
  local ok, why = SaysWhyItStops("FirstAid", 225, 300)
  expect(ok, why or "")
  note("motivo: %s", tostring(why))
  expect(why and tostring(why):find("están en la AH (actívalos", 1, true), "el motivo no nombra el icono de la AH: «%s»", tostring(why))
end)

-- Discord: «no veo que cambie nada la ruta de 1 a 150 de Peletería» sin verdes. Tenía un
-- solo punto en verde: el tooltip del icono dice cuántos tiene la ruta que se ve
test("icono recetas en verde: el tooltip dice cuántos puntos en verde tiene la ruta", function()
  local P = ES.Planner
  local function Step(from, to, t) return { from = from, to = to, recipe = { t = t } } end
  expect_eq(P.GreenPoints({ steps = {} }), 0, "ruta vacía")
  expect_eq(P.GreenPoints({ steps = { Step(75, 98, { 1, 90, 97, 105 }) } }), 1, "Cured Medium Hide 75-98 (verde desde 97)")
  expect_eq(P.GreenPoints({ steps = { Step(1, 30, { 1, 20, 30, 40 }), Step(30, 60, { 1, 50, 60, 70 }) } }), 0, "acaban justo al ponerse verdes")
  expect_eq(P.GreenPoints({ steps = { Step(225, 232, { 1, 225, 230, 235 }), Step(240, 250, { 1, 200, 210, 260 }) } }), 12, "2 + 10")
  -- La de la página, como la cuenta la prueba de las rutas sin verdes
  OpenPage("Enchanting")
  local page = expect(ProfessionPage("Enchanting"), "falta la página de Enchanting")
  RunTimers()
  local plan = expect(page.plan, "la página de Enchanting no tiene ruta")
  local n = #GreenPoints("Enchanting", plan)
  expect_eq(P.GreenPoints(plan), n, "puntos verdes de la ruta de la página")
  expect(n > 1, "la ruta de Enchanting no tiene varios puntos verdes: la prueba no prueba nada")
  local b = page.greenButton
  ResetTooltip()
  b:GetScript("OnEnter")(b)
  local want = string.format(ES.L["Esta ruta tiene %d puntos en verde."], n)
  expect(table.concat(TOOLTIP, "\n"):find(want, 1, true), "el tooltip no dice «%s»:\n    %s", want, table.concat(TOOLTIP, "\n    "))
  -- Discord: sin verdes, Sastrería 1-300 pasaba de 250 a 953 g y solo se veía en el
  -- total. Con las dos rutas calculadas (al pulsar el icono), el tooltip dice la diferencia
  local SAYS_COST = "Sin verdes, esta ruta cuesta"
  local function Tip()
    ResetTooltip()
    b:GetScript("OnEnter")(b)
    return table.concat(TOOLTIP, "\n")
  end
  expect(not Tip():find(SAYS_COST, 1, true), "dice cuánto cuesta sin verdes sin haber calculado esa ruta")
  local withGreens = plan.net
  b:GetScript("OnClick")(b)
  RunTimers()
  local without = expect(page.plan, "sin verdes, la página no tiene ruta")
  expect(without ~= plan, "al pulsar el icono no se recalcula la ruta")
  local delta = without.net - withGreens
  local abs = math.floor(math.abs(delta) + 0.5)
  want = abs < 1 and ES.L["Sin verdes, esta ruta cuesta lo mismo."]
    or string.format(delta > 0 and ES.L["Sin verdes, esta ruta cuesta %s más."] or ES.L["Sin verdes, esta ruta cuesta %s menos."], ES.Money(abs))
  local tip = Tip()
  expect(tip:find(want, 1, true), "sin verdes, el tooltip no dice «%s»:\n    %s", want, tip:gsub("\n", "\n    "))
  note("Enchanting 1-300: sin verdes %+.0f c", delta)
  -- Otra vez con verdes: la misma diferencia (las dos siguen calculadas)
  b:GetScript("OnClick")(b)
  RunTimers()
  tip = Tip()
  expect(tip:find(want, 1, true), "de vuelta con verdes, el tooltip no dice «%s»:\n    %s", want, tip:gsub("\n", "\n    "))
  -- Con otro objetivo ya no es la misma ruta: sin la cifra hasta calcular las dos
  page.toBox._text = "250"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  expect(not Tip():find(SAYS_COST, 1, true), "con otro objetivo sigue diciendo la diferencia de la ruta anterior")
end)

test("sin recetas en verde: las rutas 1-300 solo las usan donde no hay otra", function()
  -- Medido con los precios de las pruebas: sin la opción, Enchanting 45 puntos verdes,
  -- Cooking 52, Tailoring 31 y First Aid 65. Sin verdes solo quedan los forzados:
  -- Tailoring 285-300 (Venomspew Gloves, Mooncloth Reagent Bag) y First Aid 210-270
  -- (Mageweave Bandage)
  local FORCED = { Tailoring = 285, FirstAid = 210 }
  for _, prof in ipairs({ "Enchanting", "Cooking", "Tailoring", "FirstAid" }) do
    local before = PlanRoute(prof, 1, 300)
    local greenBefore = #GreenPoints(prof, before)
    ES.db.prof = ES.db.prof or {}
    ES.db.prof[prof] = ES.db.prof[prof] or {}
    ES.db.prof[prof].noGreen = true
    ES.lastRoutes = {}
    local plan = PlanRoute(prof, 1, 300)
    ES.db.prof[prof].noGreen = nil
    expect_eq(plan.reached, before.reached, prof .. ": sin verdes llega a otro nivel")
    expect(#RouteProblems(prof, plan, 1, 300) == 0, "%s: ruta sin verdes no válida", prof)
    local green = GreenPoints(prof, plan)
    for _, g in ipairs(green) do
      expect(FORCED[prof] and g.s >= FORCED[prof], "%s: punto verde evitable a %d (%s)", prof, g.s, g.name)
    end
    expect(#green < greenBefore, "%s: los mismos puntos verdes con y sin la opción (%d)", prof, greenBefore)
    note("%s: %d puntos verdes -> %d · total %.0f -> %.0f c", prof, greenBefore, #green, before.net, plan.net)
  end
end)

-- Spec recipe-requirements. CurseForge: "filter and not include recipes that require a
-- specialization, like Tribal Leatherworking" (Frostsaber Boots en la ruta de Peletería)
test("sin especialización, ninguna ruta 1-300 usa recetas de especialización", function()
  -- (además de las que llevan `spec`, las dos que se colaban antes, por si la pierden)
  local KNOWN = { [19066] = "Tribal", [16978] = "Swordsmith" } -- Frostsaber Boots, Blazing Rapier
  local bad = {}
  for _, prof in ipairs(ProfessionKeys()) do
    local plan = PlanRoute(prof, 1, 300)
    for i, s in ipairs(plan.steps) do
      local r = ES.Data[prof].recipes[s.id]
      local spec = r and (r.spec or KNOWN[s.id])
      if spec then
        bad[#bad + 1] = string.format("%s paso %d %d-%d: %s (pide %s)", prof, i, s.from, s.to, r.nameEN or r.name, spec)
      end
    end
  end
  expect(#bad == 0, "%d pasos con recetas de especialización:\n    %s", #bad, table.concat(bad, "\n    "))
end)

-- Thistle Tea solo la aprende el pícaro (Recipe: Thistle Tea sale de su misión): la ruta
-- de Cocina 1-300 la ponía a todos en 69-100
local THISTLE_TEA = 9513
local function UsesThistleTea(plan)
  for _, s in ipairs(plan.steps) do if s.id == THISTLE_TEA then return true end end
end

test("Thistle Tea, solo de pícaro: con otra clase no sale ni en la ruta de Cocina", function()
  expect_eq(CLASS, "WARRIOR", "clase de las pruebas")
  expect(not ES.Data.Cooking.recipes[THISTLE_TEA], "un guerrero tiene Thistle Tea en los datos de Cocina")
  expect(not UsesThistleTea(PlanRoute("Cooking", 1, 300)), "la ruta de Cocina 1-300 de un guerrero usa Thistle Tea")
end)

test("Thistle Tea, solo de pícaro: el pícaro sí la tiene", function()
  CLASS = "ROGUE"
  Boot("scan")
  expect_eq(ES.Data.Cooking.recipes[THISTLE_TEA] and ES.Data.Cooking.recipes[THISTLE_TEA].class, "ROGUE",
    "Thistle Tea en los datos del pícaro")
  expect(UsesThistleTea(PlanRoute("Cooking", 1, 300)), "la ruta de Cocina 1-300 del pícaro ya no usa Thistle Tea (con los precios de las pruebas, la mejor en 69-100)")
end, { boot = false })

test("con una especialización, solo se aprenden sus recetas", function()
  local LW, BS = ES.Data.Leatherworking, ES.Data.Blacksmithing
  ES.Planner.Annotate(LW)
  ES.Planner.Annotate(BS)
  local boots, volcanic, rapier = LW.recipes[19066], LW.recipes[19059], BS.recipes[16978]
  expect(boots and volcanic and rapier, "faltan Frostsaber Boots, Volcanic Leggings o Blazing Rapier en los datos")
  local opts = { includeScrolls = true }
  expect(ES.Planner.LearnSkill(boots, opts) == nil, "sin Tribal se puede aprender Frostsaber Boots")
  KNOWN_SPELLS[10660] = true -- Tribal Leatherworking
  expect(ES.Planner.LearnSkill(boots, opts), "con Tribal no se puede aprender Frostsaber Boots")
  expect(ES.Planner.LearnSkill(volcanic, opts) == nil, "con Tribal se puede aprender Volcanic Leggings (Elemental)")
  KNOWN_SPELLS[9787] = true -- Weaponsmith, sin Master Swordsmith
  expect(ES.Planner.LearnSkill(rapier, opts) == nil, "con Weaponsmith pero sin Master Swordsmith se puede aprender Blazing Rapier")
  KNOWN_SPELLS[17039] = true -- Master Swordsmith
  expect(ES.Planner.LearnSkill(rapier, opts), "con Master Swordsmith no se puede aprender Blazing Rapier")
end)

-- Recetas que piden una estación que no está en la ciudad (Data/Stations.lua): de
-- campamento de Forever o de un sitio fijo. La ruta no las usa nunca, ni sabiéndolas
-- (openspec route-crafting-stations, opción (a)).
--  - CurseForge: «fui a Felwood a fabricar Viridian Dye y no llevaba el Fermenter que pide»
--  - Discord (0.73.0): «de 290 a 300 la guía manda hacer Blue Suede Hat, que pide una
--    Sewing Machine, y la máquina solo se pone con Peletería 300»
--  - Cured Rugged Hide (Tanning Rack): la ruta 1-300 de Peletería la fabricaba de 225 a 232
-- Para cada una, una ruta en la que solo se puede usar esa receta (y las intermedias), ya
-- sabida: sin la estación en los datos la usa (la prueba mira lo que debe); con ella, no
test("recetas con estación de campamento o fija: la ruta no las usa ni sabiéndolas", function()
  local CASES = {
    { "Alchemy", 1249632, 2248, 230, 250 },        -- Viridian Dye: Fermenter
    { "Leatherworking", 1255017, 2264, 290, 300 }, -- Blue Suede Hat: Sewing Machine
    { "Leatherworking", 19047, 2249, 225, 235 },   -- Cured Rugged Hide: Tanning Rack
  }
  for _, c in ipairs(CASES) do
    local prof, id, focus, from, to = c[1], c[2], c[3], c[4], c[5]
    local data = ES.Data[prof]
    ES.Planner.Annotate(data)
    local r = data.recipes[id]
    expect_eq(ES.Data.StationRecipes[id], focus, r.name .. ": foco en Data/Stations.lua")
    local function Route()
      local opts = ES:PlanOptions(prof, from, to)
      opts.includeScrolls = true
      opts.excluded = {}
      for rid, rr in pairs(data.recipes) do
        if rid ~= id and not rr.intermediate then opts.excluded[rid] = true end
      end
      local plan = ES.Planner:Plan(data, opts)
      for _, st in ipairs(plan and plan.steps or {}) do
        if st.id == id then return true end
      end
      return false
    end
    KNOWN_SPELLS[id] = true
    local station = r.station
    ES.Data.StationRecipes[id], r.station = nil, nil
    local used = Route()
    ES.Data.StationRecipes[id], r.station = focus, station
    expect(used, "%s: sin la estación, la ruta de %d a %d no la usa: la prueba no prueba nada", r.name, from, to)
    expect(ES.Planner.LearnSkill(r, ES:PlanOptions(prof, from, to)) == nil,
      "%s: sabiéndola, se puede usar (pide %s)", r.name, ES.Data.StationFoci[focus][2])
    used = Route()
    KNOWN_SPELLS[id] = nil
    expect(not used, "la ruta de %s de %d a %d manda hacer %s, que pide %s", prof, from, to, r.name, ES.Data.StationFoci[focus][2])
  end
end)

-- Las de yunque, forja y fuego sí: están en la ciudad, junto a los instructores
test("las recetas de yunque, forja y fuego se siguen usando", function()
  local ANVIL, FIRE = 2663, 2538 -- Copper Bracers (yunque), Charred Wolf Meat (fuego)
  expect(ES.Data.StationRecipes[ANVIL] == nil and ES.Data.StationRecipes[FIRE] == nil,
    "Copper Bracers o Charred Wolf Meat en Data/Stations.lua")
  ES.Planner.Annotate(ES.Data.Blacksmithing)
  ES.Planner.Annotate(ES.Data.Cooking)
  expect(not ES.Planner.NeedsStation(ES.Data.Blacksmithing.recipes[ANVIL]), "Copper Bracers pide estación")
  expect(not ES.Planner.NeedsStation(ES.Data.Cooking.recipes[FIRE]), "Charred Wolf Meat pide estación")
end)

-- Ninguna ruta 1-300 usa una receta antes del nivel de su estación
test("las rutas 1-300 no usan recetas con estación antes de su nivel", function()
  local bad = {}
  for _, prof in ipairs(ProfessionKeys()) do
    local plan = PlanRoute(prof, 1, 300)
    for i, s in ipairs(plan.steps) do
      local r = ES.Data[prof].recipes[s.id]
      local need = r and ES.Planner.StationSkill(r)
      if need and s.from < need then
        bad[#bad + 1] = string.format("%s paso %d %d-%d: %s (estación a %d)", prof, i, s.from, s.to, r.name, need)
      end
    end
  end
  expect(#bad == 0, "%d pasos con estación antes de su nivel:\n    %s", #bad, table.concat(bad, "\n    "))
end)

-- Spec recipe-trainers. Discord: la fila «Entrenar Soft-soled Linen Boots» llevaba a
-- Lawrence Schneider (Journeyman Tailor, no la tiene) y quien la enseña es Sellandus
-- (Expert Tailor), los dos en Ventormenta. El jugador, al lado de Lawrence
test("la fila «Entrenar» de Soft-soled Linen Boots lleva a Sellandus, no a Lawrence", function()
  local BOOTS, LAWRENCE, SELLANDUS = 3845, 1300, 5567
  -- Las demás recetas que aún dan puntos a 55, «ya no se enseñan»: la ruta va por las botas
  ES.db.trainerMissing = {}
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if id ~= BOOTS and r.t[4] > 55 then ES.db.trainerMissing[id] = "gone" end
  end
  local page, plan = StartRoute("Tailoring", 55, 80)
  local uses = false
  local names = {}
  for _, s in ipairs(plan.steps) do
    uses = uses or s.id == BOOTS
    names[#names + 1] = string.format("%d-%d %s", s.from, s.to, tostring(ES.Data.Tailoring.recipes[s.id] and ES.Data.Tailoring.recipes[s.id].name or s.id))
  end
  expect(uses, "la ruta 55-80 no usa Soft-soled Linen Boots: la prueba no prueba nada (%s)", table.concat(names, ", "))
  -- En Ventormenta, más cerca de Lawrence (53.5, 81.5) que de Sellandus (52.2, 83.1)
  CreateVector2D = function(a, b) return { x = a, y = b } end
  C_Map = C_Map or {}
  C_Map.GetWorldPosFromMapPos = function(m, v)
    local wx, wy = m * 10 + v.x, v.y
    return 1, { GetXY = function() return wx, wy end }
  end
  UnitPosition = function() return 1453 * 10 + 0.535, 0.812, 0, 1 end
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local row
  for _, l in ipairs(page.lines or {}) do
    if l.trainerLearn and l.learnID == BOOTS then row = l end
  end
  row = expect(row, "no hay fila «Entrenar Soft-soled Linen Boots»")
  local to = expect(row.go and row.go(), "la fila «Entrenar» no lleva a ningún instructor")
  expect(to ~= LAWRENCE, "la fila «Entrenar» lleva a Lawrence Schneider, que no la enseña")
  expect_eq(to, SELLANDUS, "instructor de la fila «Entrenar»")
end, { state = "scan" })

-- Desde un nivel intermedio con recetas aprendidas: no las vuelve a cobrar
for _, case in ipairs({ { "Leatherworking", 120 }, { "Tailoring", 150 }, { "Cooking", 100 }, { "Blacksmithing", 90 } }) do
  local prof, level = case[1], case[2]
  test(string.format("ruta desde %d con recetas aprendidas: %s", level, prof), function()
    local data = ES.Data[prof]
    SKILLS[data.skillLine] = { level, 300 }
    -- Aprendidas: las que se ponen naranjas antes de ese nivel
    local known = 0
    for id, r in pairs(data.recipes) do
      if r.t[1] <= level and (r.fee or r.basic) then KNOWN_SPELLS[id] = true known = known + 1 end
    end
    local to = math.min(300, level + 75)
    local plan = PlanRoute(prof, level, to)
    local bad = RouteProblems(prof, plan, level, to)
    for i, s in ipairs(plan.steps) do
      if KNOWN_SPELLS[s.id] and (s.fee or 0) > 0 then
        bad[#bad + 1] = string.format("paso %d: cobra %s por una receta aprendida (%s)", i, tostring(s.fee), tostring(data.recipes[s.id].name))
      end
    end
    note("%d recetas aprendidas; %d pasos hasta %d", known, #plan.steps, to)
    expect(#bad == 0, "%s desde %d:\n    %s", prof, level, table.concat(bad, "\n    "))
  end)
end

test("una ruta que no llega al objetivo dice por qué: Primeros auxilios", function()
  -- (a 270 lo que sigue son pergaminos de botín que no están en la AH de las pruebas)
  local ok, why = SaysWhyItStops("FirstAid", 225, 300)
  expect(ok, why)
  note("motivo: %s", why)
  expect(why:find("pergaminos", 1, true), "el motivo no dice que lo que sigue son pergaminos: «%s»", why)
  expect(why:find("Cataplasma poderosa", 1, true) or why:find("Torniquete", 1, true) or why:find(",", 1, true),
    "el motivo no nombra las recetas: «%s»", why)
end)

test("con el pergamino en la AH, deja de ser motivo de parada", function()
  -- Si un pergamino de los que faltan está en la AH, la ruta lo usa o, si no, ya no lo
  -- da como motivo de que no haya de dónde sacarlo
  local scan = ES.db.scans[ES:RealmKey()]
  for _, id in ipairs({ 1259345, 1259349, 1244436 }) do
    local r = ES.Data.FirstAid.recipes[id]
    if r and r.scroll then scan.items[r.scroll] = { listings = 1, quantity = 1, minUnit = 5000, avgUnit = 5000, median = 5000, ladder = { 5000, 1 } } end
  end
  local ok, why = SaysWhyItStops("FirstAid", 225, 300)
  expect(ok, why or "")
  -- (sin motivo: llega al objetivo)
  expect(why == nil, "con los pergaminos en la AH la ruta debería llegar a 300; se para: «%s»", tostring(why))
  local plan = ProfessionPage("FirstAid").plan
  expect_eq(plan.reached, 300, "nivel al que llega")
  note("llega a %d", plan.reached)
end)

-- Cuándo se calcula la ruta (spec route-recalculation) ----------------------------
-- CurseForge: "cada vez que abro el addon se calculan las rutas"

-- Como al salir del juego y volver a entrar: lo guardado se queda, la memoria no
local function Reload()
  ES.homePlanCache, ES.lastRoutes, ES.lockedPlans, ES.planFailed, ES.knownStamp = {}, {}, {}, {}, {}
  ES.planGen, ES.planGens = 0, {}
end

-- La ruta de la página de una profesión (nivel `from`, tope `cap`), ya calculada
local function PageRoute(prof, from, cap)
  SKILLS[ES.Data[prof].skillLine] = { from, cap }
  OpenPage(prof)
  local page = ProfessionPage(prof)
  RunTimers()
  local plan = expect(page.plan, "%s: la página no tiene ruta", prof)
  expect(#plan.steps > 0, "%s: la ruta no tiene pasos: la prueba no prueba nada", prof)
  return page, plan, page.detected and page.detected.cap
end

-- Búsquedas completas de ruta (el GPS) desde ahora. (Planner.passes no sirve para esto:
-- cada cálculo en segundo plano lo pone a 0 para su barra de progreso)
local function CountSearches()
  local P, n = ES.Planner, 0
  local gps = P.PlanGPS
  P.PlanGPS = function(...) n = n + 1 return gps(...) end
  return function() return n end
end

local function Card(prof)
  for _, c in ipairs(ES.homePage and ES.homePage.cards or {}) do
    if c.key == prof and c:IsShown() then return c end
  end
end
local function Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local OPEN_TO_CALC = Plain(ES.L["Abrir para calcular|r"])

test("la portada no calcula rutas: dice «Abrir para calcular»", function()
  SKILLS[ES.Data.Tailoring.skillLine] = { 50, 75 }
  SKILLS[ES.Data.Leatherworking.skillLine] = { 60, 75 }
  local passes, searches = ES.Planner.passes, CountSearches()
  OpenPage("home")
  expect_eq(ES.Planner.passes - passes, 0, "pasadas del planificador al abrir la portada")
  expect_eq(searches(), 0, "rutas buscadas al abrir la portada")
  expect(not ES.Jobs.Queued("plan:"), "hay rutas en cola al abrir la portada")
  for _, prof in ipairs({ "Tailoring", "Leatherworking" }) do
    local card = expect(Card(prof), "no hay tarjeta de %s", prof)
    expect_eq(Plain(card.note:GetText()), OPEN_TO_CALC, "nota de la tarjeta de " .. prof)
  end
end, { state = "scan" })

test("la portada enseña el coste de una ruta ya calculada sin calcularla", function()
  local _, plan = PageRoute("Tailoring", 50, 75)
  local passes, searches = ES.Planner.passes, CountSearches()
  OpenPage("home")
  expect_eq(ES.Planner.passes - passes, 0, "pasadas del planificador al abrir la portada")
  expect_eq(searches(), 0, "rutas buscadas al abrir la portada")
  local card = expect(Card("Tailoring"), "no hay tarjeta de Sastrería")
  expect(Plain(card.note:GetText()) ~= OPEN_TO_CALC, "la tarjeta dice «%s» con la ruta calculada", OPEN_TO_CALC)
  expect(Plain(card.cost:GetText()):find("%d"), "la tarjeta no enseña el coste: «%s»", Plain(card.cost:GetText()))
  -- Tras recargar: la guardada, rehecha en una pasada
  Reload()
  passes = ES.Planner.passes
  ES:RenderHome()
  expect_eq(ES.Planner.passes - passes, 1, "pasadas para enseñar la ruta guardada")
  expect_eq(searches(), 0, "rutas buscadas tras recargar")
  expect(Plain(card.cost:GetText()):find("%d"), "tras recargar, la tarjeta no enseña el coste")
  note("coste: %s (%.0f)", Plain(card.cost:GetText()), plan.net)
end, { state = "scan" })

test("volver a abrir una profesión ya calculada no la calcula", function()
  PageRoute("Tailoring", 50, 75)
  ES:HideMainFrame()
  local searches = CountSearches()
  OpenPage("Tailoring")
  expect_eq(searches(), 0, "rutas buscadas al volver a abrirla")
end, { state = "scan" })

test("clave estable: cambia con las recetas sabidas, el instructor, el standing y la versión", function()
  SKILLS[ES.Data.Tailoring.skillLine] = { 50, 75 }
  SKILLS[ES.Data.Leatherworking.skillLine] = { 50, 75 }
  local function K(prof) return ES:StableRouteKey(prof or "Tailoring", 50, 75, 75) end
  local base, lw = K(), K("Leatherworking")
  expect_eq(K(), base, "sin cambiar nada")
  -- Recetas sabidas
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.fee and not KNOWN_SPELLS[id] then KNOWN_SPELLS[id] = true break end
  end
  ES.CheckLearned()
  local known = K()
  expect(known ~= base, "aprender una receta no cambia la clave")
  -- Precios de instructor (solo los de esa profesión)
  local recipes = {}
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.fee and #recipes < 2 then recipes[#recipes + 1] = { id = id, r = r } end
  end
  local services = {}
  for i, x in ipairs(recipes) do
    services[i] = { name = x.r.nameEN or x.r.name, kind = "available", cost = 4321 + i, skill = x.r.train or 1, spell = x.id }
  end
  GetNumTrainerServices = function() return #services end
  GetTrainerServiceInfo = function(i) local s = services[i] return s.name, "", s.kind end
  GetTrainerServiceCost = function(i) return services[i].cost end
  GetTrainerServiceSkillReq = function(i) return "Tailoring", services[i].skill, true end
  GetTrainerServiceSkillLine = function() return ES:ProfLabel("Tailoring") end
  GetTrainerServiceItemLink = function() return nil end
  GetTrainerServiceLink = function(i) return "|Hspell:" .. services[i].spell .. "|h[x]|h" end
  GetTrainerServiceTypeFilter = function() return true end
  SetTrainerServiceTypeFilter = function() end
  FireEvent("TRAINER_SHOW")
  RunTimers()
  FireEvent("TRAINER_CLOSED")
  RunTimers()
  local trainer = K()
  expect(trainer ~= known, "un precio de instructor nuevo no cambia la clave")
  expect_eq(K("Leatherworking"), lw, "clave de Peletería tras el instructor de Sastrería")
  -- Standing con las facciones que dan recetas
  local standing = ES.Standing
  ES.Standing = function() return 8 end
  expect(K() ~= trainer, "cambiar el standing no cambia la clave")
  ES.Standing = standing
  expect_eq(K(), trainer, "con el standing de antes")
  -- Especializaciones (spec recipe-requirements: aprender Tribal cambia qué recetas sirven)
  KNOWN_SPELLS[10660] = true
  expect(K("Leatherworking") ~= lw, "aprender Tribal Leatherworking no cambia la clave")
  KNOWN_SPELLS[10660] = nil
  expect_eq(K("Leatherworking"), lw, "sin Tribal otra vez")
  -- Versión del addon
  GetAddOnMetadata = function(_, field) if field == "Version" then return "99.0.0" end end
  expect(K() ~= trainer, "otra versión del addon no cambia la clave")
end, { state = "scan" })

test("ruta guardada: tras recargar se rehace en una pasada, con las mismas recetas y coste", function()
  local _, plan, cap = PageRoute("Tailoring", 150, 225)
  local saved = expect(ES.db.prof.Tailoring.lastRoute, "no se guardó la ruta")
  expect_eq(saved.key, ES:StableRouteKey("Tailoring", plan.from, plan.to, cap), "clave guardada")
  Reload()
  local passes = ES.Planner.passes
  local again = expect(ES:CachedPlan("Tailoring", plan.from, plan.to, cap), "tras recargar no se usa la ruta guardada")
  expect_eq(ES.Planner.passes - passes, 1, "pasadas del planificador para rehacerla")
  expect_eq(#again.steps, #plan.steps, "pasos")
  for i, s in ipairs(plan.steps) do
    expect_eq(again.steps[i].id, s.id, "receta del paso " .. i)
  end
  expect_near(again.net, plan.net, 1, "coste")
  -- Y la página la enseña sin buscarla
  Reload()
  ES:HideMainFrame()
  local searches = CountSearches()
  OpenPage("Tailoring")
  expect(ProfessionPage("Tailoring").plan, "la página no tiene ruta tras recargar")
  expect_eq(searches(), 0, "rutas buscadas al abrir la página tras recargar")
end, { state = "scan" })

test("ruta guardada: no se guarda si faltaban precios de vendedor", function()
  ES:StorePlan("Cooking", "k", "stable", { choice = { [1] = 2538 }, reached = 2, steps = {}, pendingItems = { [159] = true } })
  expect(not (ES.db.prof.Cooking and ES.db.prof.Cooking.lastRoute), "se guardó una ruta con precios pendientes")
  ES:StorePlan("Cooking", "k", "stable", { choice = { [1] = 2538 }, reached = 2, steps = {} })
  expect(ES.db.prof.Cooking.lastRoute, "no se guardó una ruta completa")
end, { state = "scan" })

test("ruta guardada que no se puede rehacer: se descarta y se calcula", function()
  local _, plan, cap = PageRoute("Tailoring", 50, 75)
  local saved = ES.db.prof.Tailoring.lastRoute
  saved.choice[plan.from] = 999999 -- (una receta que ya no está en los datos)
  Reload()
  expect(ES:CachedPlan("Tailoring", plan.from, plan.to, cap) == nil, "se usó una ruta guardada que no se puede rehacer")
  expect(ES.db.prof.Tailoring.lastRoute == nil, "la ruta guardada que no vale sigue guardada")
  ES:RequestPlan("Tailoring", plan.from, plan.to, cap)
  RunTimers()
  local again = expect(ES:CachedPlan("Tailoring", plan.from, plan.to, cap), "no se calcula una ruta nueva")
  expect(#again.steps > 0, "la ruta nueva no tiene pasos")
  expect(ES.db.prof.Tailoring.lastRoute, "no se guardó la ruta nueva")
end, { state = "scan" })

test("ruta guardada: deja de valer con escaneo nuevo, receta aprendida, otro nivel u otra versión", function()
  local _, plan, cap = PageRoute("Tailoring", 50, 75)
  local saved = ES.db.prof.Tailoring.lastRoute
  local function Reused(from)
    Reload()
    ES.db.prof.Tailoring.lastRoute = saved
    return ES:CachedPlan("Tailoring", from or plan.from, plan.to, cap) ~= nil
  end
  expect(Reused(), "sin cambios no se reutiliza")
  -- Subir de nivel
  expect(not Reused(plan.from + 1), "se reutiliza la ruta de %d para %d", plan.from, plan.from + 1)
  -- Escaneo nuevo
  local scan = ES.db.scans[ES:RealmKey()]
  scan.time = scan.time + 60
  expect(not Reused(), "se reutiliza tras un escaneo nuevo")
  scan.time = scan.time - 60
  expect(Reused(), "con el escaneo de antes no se reutiliza")
  -- Receta aprendida entre sesiones
  local learned
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.fee and not KNOWN_SPELLS[id] then learned = id break end
  end
  KNOWN_SPELLS[learned] = true
  expect(not Reused(), "se reutiliza tras aprender una receta")
  KNOWN_SPELLS[learned] = nil
  -- Especialización aprendida entre sesiones
  KNOWN_SPELLS[9788] = true -- Armorsmith
  expect(not Reused(), "se reutiliza tras aprender una especialización")
  KNOWN_SPELLS[9788] = nil
  expect(Reused(), "sin la especialización otra vez no se reutiliza")
  -- Versión nueva del addon
  GetAddOnMetadata = function(_, field) if field == "Version" then return "99.0.0" end end
  expect(not Reused(), "se reutiliza con otra versión del addon")
end, { state = "scan" })

test("ruta guardada que ya no vale: sirve de pista y no hace buscar más", function()
  local _, plan = PageRoute("Tailoring", 150, 225)
  local scan = ES.db.scans[ES:RealmKey()]
  scan.time = scan.time + 60 -- (la guardada ya no vale tal cual)
  Reload()
  local passes = ES.Planner.passes
  PlanRoute("Tailoring", plan.from, plan.to)
  local withHint = ES.Planner.passes - passes
  Reload()
  ES.db.prof.Tailoring.lastRoute = nil
  passes = ES.Planner.passes
  PlanRoute("Tailoring", plan.from, plan.to)
  local without = ES.Planner.passes - passes
  note("pasadas con la pista: %d · sin ella: %d", withHint, without)
  expect(withHint <= without, "con la pista guardada busca más (%d pasadas) que sin ella (%d)", withHint, without)
end, { state = "scan" })

-- Con "usar lo de las bolsas": solo los objetos de la ruta la invalidan
local function BagRoute(prof, from, cap)
  ES.db.prof[prof] = ES.db.prof[prof] or {}
  ES.db.prof[prof].useBags = true
  return PageRoute(prof, from, cap)
end

test("bolsas: lootear un objeto que la ruta no usa no la recalcula", function()
  local page, plan = BagRoute("Tailoring", 50, 75)
  local items = ES.RouteItems(plan)
  local other = 999001
  expect(not items[other], "el objeto de prueba está en la ruta")
  local searches = CountSearches()
  BAGS[other] = 5
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect_eq(searches(), 0, "rutas buscadas tras lootear otra cosa")
  expect(page.plan == plan, "la ruta de la página cambió")
end, { state = "scan" })

test("bolsas: cambiar un material de la ruta la invalida solo en su profesión", function()
  local _, lwPlan, lwCap = BagRoute("Leatherworking", 50, 75)
  local lwItems = ES.RouteItems(lwPlan)
  local page, plan = BagRoute("Tailoring", 50, 75)
  local item
  for id in pairs(ES.RouteItems(plan)) do
    if not lwItems[id] then item = id break end
  end
  expect(item, "todos los objetos de Sastrería están en la ruta de Peletería: la prueba no prueba nada")
  local searches = CountSearches()
  BAGS[item] = (BAGS[item] or 0) + 3
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect_eq(searches(), 1, "rutas buscadas tras conseguir " .. item .. " (de la ruta de Sastrería)")
  expect(page.plan ~= plan, "la página sigue con la ruta de antes")
  expect(ES:CachedPlan("Leatherworking", lwPlan.from, lwPlan.to, lwCap) == lwPlan, "la ruta de Peletería dejó de valer")
end, { state = "scan" })

test("bolsas: con la opción desactivada, nada de las bolsas invalida la ruta", function()
  local page, plan = PageRoute("Tailoring", 50, 75)
  expect(not ES.db.prof.Tailoring.useBags, "la opción está activada: la prueba no prueba nada")
  local item = next(ES.RouteItems(plan))
  local searches = CountSearches()
  BAGS[item] = (BAGS[item] or 0) + 3
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect_eq(searches(), 0, "rutas buscadas tras cambiar un material de la ruta")
  expect(page.plan == plan, "la ruta de la página cambió")
end, { state = "scan" })

-- CurseForge: «en Encantamiento 150+ propone fabricar el Silver Rod aunque llevo un
-- Golden Rod, que sirve de cualquiera de los inferiores». Con "usar lo de las bolsas"
-- desactivado, la ruta no miraba las herramientas que llevas: pedía las varas de plata
-- y de oro (y la de oro salía con ✓, porque la fila sí mira las bolsas)
test("herramientas: la vara que llevas cuenta aunque la ruta no use lo de las bolsas", function()
  local SILVER, GOLDEN = 6339, 11130
  local function Rods(plan)
    local ids = {}
    for _, tl in ipairs(plan.tools or {}) do ids[#ids + 1] = tl.item end
    return ids
  end
  local function Has(plan, item)
    for _, tl in ipairs(plan.tools or {}) do if tl.item == item then return true end end
    return false
  end
  expect(not (ES.db.prof and ES.db.prof.Enchanting and ES.db.prof.Enchanting.useBags), "la opción está activada: la prueba no prueba nada")
  local without = PlanRoute("Enchanting", 140, 220)
  expect(Has(without, SILVER) and Has(without, GOLDEN), "sin varas, la ruta no pide la de plata y la de oro: la prueba no prueba nada (pide %s)",
    table.concat(Rods(without), ", "))
  local key = ES:StableRouteKey("Enchanting", 140, 220, 225)
  BAGS[GOLDEN] = 1
  expect(ES:StableRouteKey("Enchanting", 140, 220, 225) ~= key, "conseguir la vara de oro no cambia la clave de la ruta")
  local plan = PlanRoute("Enchanting", 140, 220)
  expect_eq(#Rods(plan), 0, "varas que pide la ruta llevando la de oro (%s)", table.concat(Rods(plan), ", "))
  -- Y la página abierta se recalcula al conseguirla (sin "usar lo de las bolsas")
  BAGS[GOLDEN] = nil
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Enchanting = ES.db.prof.Enchanting or {}
  ES.db.prof.Enchanting.target = 220
  local page, before = PageRoute("Enchanting", 140, 225)
  expect(Has(before, GOLDEN), "la ruta de la página (%d-%d) no pide la vara de oro: la prueba no prueba nada (pide %s)",
    before.from or 0, before.to or 0, table.concat(Rods(before), ", "))
  BAGS[GOLDEN] = 1
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect(page.plan ~= before, "la página sigue con la ruta de antes de conseguir la vara")
  expect(not Has(page.plan, GOLDEN), "la ruta de la página sigue pidiendo la vara de oro")
end, { state = "scan" })

test("bolsas: la ruta guardada no vale si al entrar llevas otra cantidad de un material suyo", function()
  local _, plan, cap = BagRoute("Tailoring", 50, 75)
  local saved = expect(ES.db.prof.Tailoring.lastRoute, "no se guardó la ruta")
  expect(saved.bags, "la ruta guardada no apunta lo que llevabas")
  Reload()
  expect(ES:CachedPlan("Tailoring", plan.from, plan.to, cap), "con lo mismo en las bolsas no se reutiliza")
  local item = next(saved.bags)
  BAGS[item] = (BAGS[item] or 0) + 3
  Reload()
  expect(ES:CachedPlan("Tailoring", plan.from, plan.to, cap) == nil, "se reutiliza con otra cantidad de %d", item)
end, { state = "scan" })

-- Botones seguros de las filas (spec route-row-actions) ---------------------------
-- GitHub #11: el botón que usa el pergamino era hijo de la fila; un hijo protegido
-- vuelve protegida la ventana entera, y cerrarla en combate (Escape) daba "acción
-- bloqueada". Ahora es el botón compartido de la estrella (Waypoints.lua, HoverRow),
-- suelto en UIParent y colocado encima de la fila al pasar el ratón

-- Una fila de la lista de la página de Sastrería (dentro de la ventana), con `line`
local function WindowRow(line)
  local page = ProfessionPage("Tailoring")
  local row = ES.UI.CreateRow(page.content)
  ES.UI.StyleRow(row, line)
  return row
end
local function Enter(row) row:GetScript("OnEnter")(row) end
local function UseLine(itemID) return { title = "Aprender receta: X", icon = 134400, useItem = itemID } end
local function TrainerLine()
  local id = expect(ES.Waypoints.Trainers("Tailoring", 1)[1], "Sastrería no tiene instructores: la prueba no prueba nada")
  return { title = "Instructor", icon = 134400, go = function() return id end }
end

test("las filas no vuelven protegida la ventana (pergamino en la bolsa y estrella)", function()
  OpenPage("Tailoring")
  local main = ES:GetMainFrame()
  local useRow, starRow = WindowRow(UseLine(12345)), WindowRow(TrainerLine())
  local p = useRow
  while p and p ~= main do p = p:GetParent() end
  expect(p == main, "la fila no está dentro de la ventana: la prueba no prueba nada")
  Enter(useRow)
  Enter(starRow)
  Enter(useRow)
  expect(not main:IsProtected(), "un botón seguro cuelga de la ventana: cerrarla en combate da acción bloqueada")
end, { state = "scan" })

test("el botón compartido usa el objeto de la fila o pone la estrella, nunca las dos cosas", function()
  OpenPage("Tailoring")
  local useRow, starRow = WindowRow(UseLine(12345)), WindowRow(TrainerLine())
  Enter(useRow)
  local h = expect(ES.Waypoints.HoverButton(), "pasar el ratón por la fila del pergamino no pone el botón seguro")
  expect(h:GetParent() == UIParent, "el botón seguro no cuelga de UIParent")
  expect(h._shown and h.row == useRow, "el botón seguro no está sobre la fila del pergamino")
  expect_eq(h:GetAttribute("type"), "item", "tipo del botón sobre el pergamino")
  expect_eq(h:GetAttribute("item"), "item:12345", "objeto que usa")
  expect(h:GetAttribute("macrotext") == nil, "sobre el pergamino el botón aún lleva la macro de la estrella")
  -- Su clic usa el pergamino y nada más (sin la acción de la fila después)
  local clicked = false
  useRow:SetScript("OnClick", function() clicked = true end)
  h:GetScript("PostClick")(h, "LeftButton", false)
  expect(not clicked, "tras usar el pergamino, el clic también hizo lo de la fila")
  Enter(starRow)
  expect(h.row == starRow, "el botón no pasó a la fila del instructor")
  expect_eq(h:GetAttribute("type"), "macro", "tipo del botón sobre el instructor")
  expect(h:GetAttribute("item") == nil, "sobre el instructor el botón aún usa el pergamino")
  Enter(useRow)
  expect(h:GetAttribute("macrotext") == nil and h:GetAttribute("item") == "item:12345", "de vuelta al pergamino, el botón no lo usa")
end, { state = "scan" })

test("la fila cambia con el ratón encima: el botón usa lo de la fila nueva", function()
  OpenPage("Tailoring")
  local row = WindowRow(UseLine(12345))
  Enter(row)
  local h = ES.Waypoints.HoverButton()
  ES.UI.StyleRow(row, UseLine(67890))
  expect(h._shown and h:GetAttribute("item") == "item:67890", "repintada con otro pergamino, el botón usa el de antes: %s", tostring(h:GetAttribute("item")))
  ES.UI.StyleRow(row, { title = "Otra fila", icon = 134400 })
  expect(not h._shown and h.row == nil, "repintada sin objeto, el botón sigue sobre la fila con el pergamino")
end, { state = "scan" })

test("en combate no hay botón de usar objetos sobre las filas", function()
  OpenPage("Tailoring")
  local row = WindowRow(UseLine(12345))
  Enter(row)
  local h = ES.Waypoints.HoverButton()
  local ok, err = pcall(function()
    -- Al entrar en combate (en el evento aún se puede tocar) se suelta
    FireEvent("PLAYER_REGEN_DISABLED")
    IN_COMBAT = true
    expect(not h._shown and h:GetNumPoints() == 0, "al entrar en combate el botón sigue anclado a la fila")
    Enter(row)
    expect(not h._shown, "en combate el botón vuelve a ponerse sobre la fila")
    IN_COMBAT = false
    FireEvent("PLAYER_REGEN_ENABLED")
    Enter(row)
    expect(h._shown and h.row == row and h:GetAttribute("item") == "item:12345", "al salir de combate el botón no vuelve a la fila")
  end)
  IN_COMBAT = false
  if not ok then error(err, 0) end
end, { state = "scan" })

test("la comprobación de rutas detecta un nivel que baja", function()
  local plan = PlanRoute("FirstAid", 1, 75)
  expect(#plan.steps >= 2, "la ruta de prueba tiene pocos pasos")
  plan.steps[2].from = plan.steps[1].from - 1
  expect(#RouteProblems("FirstAid", plan, 1, 75) > 0, "no lo detectó")
end)

-- La ordenación final del GPS puntuaba las dos rutas en cada comparación (~40.000 con
-- Ingeniería 1-300) y una ordenación no puede ceder el fotograma: el juego se paraba
-- casi medio segundo (PR #8). Cada ruta se puntúa una vez
test("ordenar las rutas guardadas: cada una se puntúa una vez", function()
  local P = ES.Planner
  local scores, score = 0, P.RouteScore
  P.RouteScore = function(...) scores = scores + 1 return score(...) end
  local sort, worst, size = table.sort, 0, 0
  table.sort = function(t, cmp)
    local before = scores
    sort(t, cmp)
    if scores - before > worst then worst, size = scores - before, #t end
  end
  local ok, err = pcall(PlanRoute, "Cooking", 1, 300)
  table.sort, P.RouteScore = sort, score
  if not ok then error(err, 0) end
  expect(size > 1, "ninguna ordenación puntuó rutas: la prueba no prueba nada")
  note("la ordenación que más puntúa: %d puntuaciones para %d rutas", worst, size)
  expect(worst <= size, "%d puntuaciones para ordenar %d rutas", worst, size)
end)

-- Las alternativas de cada paso se calculan poco a poco, y con la ventana cerrada o en
-- combate seguían gastando hasta 8 ms de cada fotograma (PR #8): ahora esperan
test("alternativas de cada paso: esperan en combate y con la ventana cerrada", function()
  local page, plan = PageRoute("Tailoring", 1, 75)
  RunTimers()
  expect(plan.alts, "la ruta no calcula sus alternativas: la prueba no prueba nada")
  -- En combate
  plan.alts, plan.altsRunning = nil, nil
  IN_COMBAT = true
  ES:ComputeAlternatives(page, plan)
  RunTimers(5)
  expect(not plan.alts, "en combate se calcularon las alternativas")
  IN_COMBAT = false
  RunTimers(5)
  expect(plan.alts, "al salir del combate no se acabaron las alternativas")
  -- Con la ventana cerrada
  plan.alts, plan.altsRunning = nil, nil
  ES:HideMainFrame()
  ES:ComputeAlternatives(page, plan)
  RunTimers(5)
  expect(not plan.alts, "con la ventana cerrada se calcularon las alternativas")
  ES:GetMainFrame():Show()
  RunTimers(5)
  expect(page.plan ~= plan or plan.alts, "al abrir la ventana no se acabaron las alternativas")
end, { state = "scan" })

-- Materiales con recetas de otras profesiones (spec route-reagent-sources) -----------
-- CurseForge: "I have 76 Mithril Ore that could be smelted, and it tells me to buy bars".
-- La ruta solo fabricaba con recetas de la profesión que se sube

local ORE, BAR, SMELT = 3858, 3860, 10097 -- Mithril Ore, Mithril Bar, Smelt Mithril
local THORIUM_BAR, SMELT_THORIUM = 12359, 16153

-- Precio de un objeto en el escaneo de las pruebas (`qty` a la venta a ese precio)
local function SetPrice(itemID, unit, qty)
  qty = qty or 5000
  ES.db.scans[ES:RealmKey()].items[itemID] = { listings = 4, quantity = qty, minUnit = unit, avgUnit = unit,
    sellers = 3, topShare = 0.4, median = unit, ladder = { unit, qty } }
end

-- Aprende (o deja de saber) recetas, como al volver del instructor
local function Know(ids, known)
  for _, id in ipairs(ids) do KNOWN_SPELLS[id] = known ~= false or nil end
  ES.CheckLearned()
end

-- Lo que hace falta para conseguir `qty` de un objeto en la ruta de `prof` (sus acciones)
local function AcquireActions(prof, itemID, qty, from, to)
  local opts = ES:PlanOptions(prof, from or 175, to or 225)
  local ctx = ES.Planner.NewContext(ES.Data[prof], opts)
  local cost, _, _, actions = ES.Planner.RecipeCost(ctx, { r = { { itemID, qty } } }, 1, {})
  return actions or {}, cost
end
local function Find(actions, kind, item)
  for _, a in ipairs(actions) do
    if a.kind == kind and a.item == item then return a end
  end
end
local function Qty(actions, kind, item)
  local n = 0
  for _, a in ipairs(actions) do
    if a.kind == kind and a.item == item then n = n + a.qty end
  end
  return n
end

local function Shopping(plan, itemID)
  for _, it in ipairs(plan.shopping or {}) do if it.itemID == itemID then return it end end
end
local function Crafted(plan, itemID)
  for _, c in ipairs(plan.crafted or {}) do if c.itemID == itemID then return c end end
end

test("recetas de otras profesiones: con Smelt Mithril, Herrería puede fundir Mithril Bar; sin ella, no", function()
  local idx = ES:ForeignProducers("Blacksmithing")
  expect(not idx.producers[BAR], "sin saber Smelt Mithril ya está en el índice")
  expect_eq(idx.stamp, "", "firma sin recetas de otras profesiones")
  Know({ SMELT })
  idx = ES:ForeignProducers("Blacksmithing")
  local list = expect(idx.producers[BAR], "con Smelt Mithril, Mithril Bar no está en el índice de Herrería")
  expect_eq(list[1], SMELT, "receta que fabrica Mithril Bar")
  expect_eq(idx.prof[SMELT], "Mining", "profesión de Smelt Mithril")
  expect_eq(idx.stamp, tostring(SMELT), "firma")
  -- (Sastrería no usa Mithril Bar: su índice no la tiene ni cambia su firma)
  expect_eq(ES:ForeignProducers("Tailoring").stamp, "", "firma de Sastrería")
end, { state = "scan" })

test("un minero que sube Herrería funde el mineral y la compra pide mineral", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  local actions = AcquireActions("Blacksmithing", BAR, 40)
  local craft = expect(Find(actions, "craft", BAR), "no funde las Mithril Bar")
  expect_eq(craft.recipe, SMELT, "receta")
  expect_eq(craft.prof, "Mining", "profesión de la receta")
  expect_eq(Qty(actions, "ah", ORE), 40, "Mithril Ore comprado")
  expect_eq(Qty(actions, "ah", BAR), 0, "Mithril Bar comprado")
  -- La ruta entera: funde, la compra pide mineral y los pasos son de Herrería
  local plan = PlanRoute("Blacksmithing", 175, 225)
  local c = expect(Crafted(plan, BAR), "la ruta de Herrería 175-225 no funde Mithril Bar")
  expect_eq(c.prof, "Mining", "profesión de la fila de fundir")
  expect_eq(c.recipe and c.recipe.id, SMELT, "receta de la fila de fundir")
  expect(Shopping(plan, ORE), "la compra no pide Mithril Ore")
  expect(not Shopping(plan, BAR), "la compra pide Mithril Bar")
  local bad = RouteProblems("Blacksmithing", plan, 175, 225)
  expect(#bad == 0, "ruta:\n    %s", table.concat(bad, "\n    "))
  note("funde %d Mithril Bar; compra %d Mithril Ore", c.quantity, Shopping(plan, ORE).quantity)
end, { state = "scan" })

test("sin Minería, la ruta de Herrería compra las barras", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  local actions = AcquireActions("Blacksmithing", BAR, 40)
  expect(not Find(actions, "craft", BAR), "funde sin saber Smelt Mithril")
  expect_eq(Qty(actions, "ah", BAR), 40, "Mithril Bar comprado")
  local plan = PlanRoute("Blacksmithing", 175, 225)
  for _, c in ipairs(plan.crafted) do
    expect(not c.prof, "fabrica %s con otra profesión (%s)", tostring(c.itemID), tostring(c.prof))
  end
  expect(not Shopping(plan, ORE), "la compra pide Mithril Ore")
  for id in pairs(plan.prepLearn or {}) do expect(not ES.Data.Mining.recipes[id], "propone aprender %d de Minería", id) end
end, { state = "scan" })

test("si la barra sale más barata que el mineral, la compra hecha", function()
  SetPrice(ORE, 1300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  local actions = AcquireActions("Blacksmithing", BAR, 40)
  expect(not Find(actions, "craft", BAR), "funde aunque la barra sale más barata")
  expect_eq(Qty(actions, "ah", BAR), 40, "Mithril Bar comprado")
  -- (y si ahorra menos de lo que se pide a un intermedio por fabricación, tampoco)
  SetPrice(ORE, 1208)
  expect(not Find(AcquireActions("Blacksmithing", BAR, 40), "craft", BAR), "funde por 2 cobres de ahorro por barra")
end, { state = "scan" })

test("un minero que no sabe Smelt Thorium compra Thorium Bar", function()
  SetPrice(10620, 100) -- Thorium Ore, muy barato
  SetPrice(ORE, 300)
  Know({ SMELT })
  local actions = AcquireActions("Blacksmithing", THORIUM_BAR, 20, 250, 300)
  expect(not Find(actions, "craft", THORIUM_BAR), "funde Thorium sin saber Smelt Thorium")
  expect_eq(Qty(actions, "ah", THORIUM_BAR), 20, "Thorium Bar comprado")
  Know({ SMELT_THORIUM })
  expect(Find(AcquireActions("Blacksmithing", THORIUM_BAR, 20, 250, 300), "craft", THORIUM_BAR), "sabiendo Smelt Thorium no funde")
end, { state = "scan" })

test("un peletero que sube Ingeniería hace el Heavy Leather con su receta de Peletería", function()
  local HEAVY = 4234
  local rid
  for id, r in pairs(ES.Data.Leatherworking.recipes) do
    if r.out and r.out[1] == HEAVY and not r.conversion and (not rid or id < rid) then rid = id end
  end
  expect(rid, "no hay receta de Heavy Leather en Peletería")
  local uses = false
  for _, r in pairs(ES.Data.Engineering.recipes) do
    for _, rq in ipairs(r.r) do if rq[1] == HEAVY then uses = true end end
  end
  expect(uses, "Ingeniería no usa Heavy Leather: la prueba no prueba nada")
  SKILLS[ES.Data.Leatherworking.skillLine] = { 150, 225 }
  SetPrice(HEAVY, 5000)
  for _, rq in ipairs(ES.Data.Leatherworking.recipes[rid].r) do SetPrice(rq[1], 20) end
  local actions = AcquireActions("Engineering", HEAVY, 10)
  expect(not Find(actions, "craft", HEAVY), "fabrica Heavy Leather sin saber la receta")
  Know({ rid })
  actions = AcquireActions("Engineering", HEAVY, 10)
  local craft = expect(Find(actions, "craft", HEAVY), "sabiendo la receta de Peletería no fabrica Heavy Leather")
  expect_eq(craft.prof, "Leatherworking", "profesión de la receta")
end, { state = "scan" })

test("Transmute: Arcanite no se usa si Arcanite Bar está en la AH", function()
  local ARCANITE, TRANSMUTE = 12360, 17187
  expect(ES.Data.Alchemy.recipes[TRANSMUTE], "no está Transmute: Arcanite en los datos")
  SKILLS[ES.Data.Alchemy.skillLine] = { 275, 300 }
  SetPrice(ARCANITE, 90000)
  for _, rq in ipairs(ES.Data.Alchemy.recipes[TRANSMUTE].r) do SetPrice(rq[1], 10) end
  Know({ TRANSMUTE })
  expect(ES:ForeignProducers("Blacksmithing").producers[ARCANITE], "Transmute: Arcanite no está en el índice: la prueba no prueba nada")
  local actions = AcquireActions("Blacksmithing", ARCANITE, 5, 275, 300)
  expect(not Find(actions, "craft", ARCANITE), "transmuta aunque Arcanite Bar está en la AH")
  expect_eq(Qty(actions, "ah", ARCANITE), 5, "Arcanite Bar comprado")
end, { state = "scan" })

test("con «usar lo de las bolsas», cuentan las barras y el mineral que llevas", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Blacksmithing = { useBags = true }
  BAGS[BAR] = 17
  local only = AcquireActions("Blacksmithing", BAR, 312)
  expect_eq(Qty(only, "owned", BAR), 17, "barras de las bolsas")
  BAGS[ORE] = 76
  expect_eq(ES:PlanOptions("Blacksmithing", 175, 225).owned[ORE], 76, "mineral de las bolsas en la ruta")
  local both = AcquireActions("Blacksmithing", BAR, 312)
  expect_eq(Qty(both, "owned", BAR), 17, "barras de las bolsas")
  expect_eq(Qty(both, "owned", ORE), 76, "mineral de las bolsas")
  expect_eq(Qty(both, "ah", ORE) + Qty(both, "ah", BAR), 312 - 17 - 76, "lo que se compra")
  expect_eq(Qty(only, "ah", ORE) - Qty(both, "ah", ORE), 76, "mineral comprado de menos con el de las bolsas")
  -- Y la ruta tiene el mineral entre sus objetos (su cambio la invalida)
  local plan = PlanRoute("Blacksmithing", 175, 225)
  expect(Crafted(plan, BAR), "la ruta no funde: la prueba no prueba nada")
  expect(ES.RouteItems(plan)[ORE], "Mithril Ore no está entre los objetos de la ruta")
end, { state = "scan" })

test("clave estable: aprender Smelt Thorium cambia la de Herrería y no la de Sastrería", function()
  SKILLS[ES.Data.Blacksmithing.skillLine] = { 250, 300 }
  local function K(prof) return ES:StableRouteKey(prof, 250, 300, 300) end
  local bs, tail = K("Blacksmithing"), K("Tailoring")
  ES:InvalidatePlan("Tailoring")
  local tailGen = ES.planGens.Tailoring
  Know({ SMELT_THORIUM })
  expect(K("Blacksmithing") ~= bs, "aprender Smelt Thorium no cambia la clave de Herrería")
  expect_eq(K("Tailoring"), tail, "clave de Sastrería")
  expect_eq(ES.planGens.Tailoring, tailGen, "aprender Smelt Thorium rehace la ruta de Sastrería")
  -- Entre sesiones: la guardada no se reutiliza
  Know({ SMELT_THORIUM }, false)
  expect_eq(K("Blacksmithing"), bs, "sin Smelt Thorium otra vez")
end, { state = "scan" })

test("ruta que funde: minar más mineral la invalida y la guardada se rehace con las mismas filas", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Blacksmithing = { useBags = true }
  BAGS[ORE] = 20
  local _, plan, cap = PageRoute("Blacksmithing", 175, 225)
  local c = expect(Crafted(plan, BAR), "la ruta de la página no funde: la prueba no prueba nada")
  local saved = expect(ES.db.prof.Blacksmithing.lastRoute, "no se guardó la ruta")
  expect_eq(saved.bags and saved.bags[ORE], 20, "mineral apuntado con la ruta")
  -- Rehecha tras recargar: las mismas filas de fundir
  Reload()
  local again = expect(ES:CachedPlan("Blacksmithing", plan.from, plan.to, cap), "tras recargar no se usa la ruta guardada")
  local c2 = expect(Crafted(again, BAR), "rehecha, la ruta no funde")
  expect_eq(c2.quantity, c.quantity, "barras que funde la ruta rehecha")
  expect_eq(c2.prof, "Mining", "profesión de la fila rehecha")
  -- Minar más mineral: ya no vale
  BAGS[ORE] = 35
  expect(not ES.RouteBagsMatch(saved.bags), "con más mineral la ruta sigue valiendo")
  Reload()
  expect(ES:CachedPlan("Blacksmithing", plan.from, plan.to, cap) == nil, "con más mineral se reutiliza la ruta guardada")
end, { state = "scan" })

-- Lo que cuesta calcular la ruta de un minero que sube Herrería sabiendo todas las
-- fundiciones, con todos los minerales en la AH (como las rutas de 1 a 300)
test("ruta de 1 a 300: Blacksmithing de un minero", function()
  local scan = ES.db.scans[ES:RealmKey()]
  local ids = {}
  for id, r in pairs(ES.Data.Mining.recipes) do
    ids[#ids + 1] = id
    for _, rq in ipairs(r.r) do
      if not scan.items[rq[1]] then SetPrice(rq[1], Fixtures.Price(rq[1]), 20 + (rq[1] % 7) * 10) end
    end
  end
  Know(ids)
  expect(next(ES:ForeignProducers("Blacksmithing").producers), "Herrería sin recetas de Minería: la prueba no prueba nada")
  local ticks = 0
  local passes0, cpu0 = ES.Planner.passes, os.clock()
  debug.sethook(function() ticks = ticks + 1 end, "", 1000)
  local ok, plan = pcall(PlanRoute, "Blacksmithing", 1, 300)
  debug.sethook()
  if not ok then error(plan, 0) end
  local passes, cpu = ES.Planner.passes - passes0, os.clock() - cpu0
  budget("pasadas 1-300 Blacksmithing de un minero", passes, 0.15, 5)
  budget("millones de instrucciones 1-300 Blacksmithing de un minero", math.floor(ticks / 100 + 0.5) / 10, 0.15, 2)
  note("%.1f s de CPU (solo informativo)", cpu)
  local bad = RouteProblems("Blacksmithing", plan, 1, 300)
  expect(#bad == 0, "ruta:\n    %s", table.concat(bad, "\n    "))
  local smelts = {}
  for _, c in ipairs(plan.crafted) do
    if c.prof then smelts[#smelts + 1] = string.format("%d× %s", c.quantity, ES:DataItemName(c.itemID) or c.itemID) end
  end
  table.sort(smelts)
  expect(#smelts > 0, "la ruta de un minero no funde nada")
  note("%d pasos, total %.0f cobre; funde %s", #plan.steps, plan.net, table.concat(smelts, ", "))
end, { state = "scan" })

-- La fila de fundir en la vista Ruta (y en el asistente, que usa las mismas filas)
local function SmeltLine(page)
  for _, l in ipairs(page.lines or {}) do
    if l.item == BAR and l.craftProf then return l end
  end
end

test("la fila de fundir dice que es con Minería, abre Smelt Mithril y su X hace comprar las barras", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  local page = PageRoute("Blacksmithing", 175, 225)
  local line = expect(SmeltLine(page), "no hay fila de fundir Mithril Bar en la vista Ruta")
  expect_eq(line.craftProf, "Mining", "profesión de la fila")
  expect(tostring(line.title):find(ES:ProfLabel("Mining"), 1, true), "la fila no dice que es con Minería: «%s»", tostring(line.title))
  -- Pasar el ratón y pulsarla, sin errores; el clic abre Smelt Mithril
  no_error(line.tooltip, CreateFrame("Frame"))
  local opened
  local open, craft = ES.OpenRecipe, ES.CraftRecipe
  ES.OpenRecipe = function(_, id) opened = id return true end
  ES.CraftRecipe = function(_, id) opened = id end
  BAGS[ORE] = 5
  expect_eq(ES.CraftableFromBags(SMELT), 5, "fundiciones que salen del mineral de las bolsas")
  no_error(line.onClick)
  ES.OpenRecipe, ES.CraftRecipe = open, craft
  expect_eq(opened, SMELT, "receta que abre el clic")
  -- El asistente lee las mismas filas (las de la ruta empezada)
  ES:StartRoute(page)
  RunTimers()
  local inAssistant
  for _, l in ipairs(ES:RouteLines("Blacksmithing") or {}) do
    if l.item == BAR and l.craftProf == "Mining" then inAssistant = l end
  end
  expect(inAssistant, "las filas del asistente no tienen la de fundir")
  expect(tostring(inAssistant.bannerTitle or inAssistant.title):find(ES:ProfLabel("Mining"), 1, true),
    "en el asistente la fila no dice que es con Minería")
  -- X: no fundir, comprar las barras
  line = expect(SmeltLine(page), "con la ruta empezada no hay fila de fundir")
  expect(line.onSkip, "la fila de fundir no tiene X")
  line.onSkip()
  RunTimers()
  expect(ES.db.prof.Blacksmithing.noCraft[BAR], "la X no apunta Mithril Bar en noCraft")
  local plan = expect(page.plan, "sin ruta tras la X")
  expect(not Crafted(plan, BAR), "tras la X la ruta sigue fundiendo")
  expect(not Shopping(plan, ORE), "tras la X la compra sigue pidiendo Mithril Ore")
  -- (sin fundir, la ruta puede dejar las recetas de Mithril: las que pidan barras, las compra)
  local actions = AcquireActions("Blacksmithing", BAR, 40)
  expect_eq(Qty(actions, "ah", BAR), 40, "tras la X, Mithril Bar comprado")
  expect(not Find(actions, "craft", BAR), "tras la X se sigue fundiendo")
end, { state = "scan" })

-- CurseForge (Big Black Mace): la compra pedía el mineral con su colchón (337 Mithril Ore)
-- y la fila de fundir, las barras sin él (268). Fundido todo, las 69 barras del colchón
-- no contaban como mineral y la compra volvía a pedir 69 Mithril Ore (y así cada vez)
test("ruta que funde: la fila de fundir pide lo que da el mineral comprado y fundirlo todo no pide más mineral", function()
  SetPrice(ORE, 300)
  SetPrice(BAR, 1210)
  Know({ SMELT })
  local _, plan = StartRoute("Blacksmithing", 235, 245)
  plan = LearnRouteRecipes("Blacksmithing")
  local c = expect(Crafted(plan, BAR), "la ruta de 235 a 245 no funde: la prueba no prueba nada")
  local need = ES.Planner.RouteNeed("Blacksmithing", plan, 235, { phase = true })
  local ore = expect(need[ORE], "la compra no pide Mithril Ore").need
  expect(ore > ES.Planner.CraftedTotal(c), "la compra no lleva colchón (%d mineral, funde %d): la prueba no prueba nada",
    ore, ES.Planner.CraftedTotal(c))
  local function Lines()
    local smelt, buysOre
    for _, l in ipairs(ES:RouteLines("Blacksmithing", { buy = true }) or {}) do
      if l.item == BAR and l.craftProf then smelt = l end
      for _, it in ipairs(l.buyRow and l.buyItems or {}) do
        if it.itemID == ORE then buysOre = it.quantity end
      end
    end
    return smelt, buysOre
  end
  -- Con el mineral comprado: la fila funde todo lo comprado
  BAGS[ORE] = ore
  RunTimers()
  local smelt, buysOre = Lines()
  smelt = expect(smelt, "no hay fila de fundir")
  expect_eq(buysOre, nil, "con el mineral comprado, Mithril Ore que pide comprar")
  expect_eq(smelt.craftCount, ore, "barras que pide fundir con %d Mithril Ore comprado", ore)
  -- Fundido todo: no pide más mineral
  BAGS[ORE], BAGS[BAR] = 0, ore
  RunTimers()
  smelt, buysOre = Lines()
  expect_eq(buysOre, nil, "fundido todo, Mithril Ore que pide comprar")
  expect_eq(smelt and smelt.craftCount, nil, "fundido todo, barras que pide fundir")
end, { state = "scan" })

-- Lo que la ruta explica de sus cifras (spec route-explanations) ------------------
-- CurseForge: "is -11g after the vendor sale or only materials?", "why you suggest
-- something". Las cifras ya eran buenas; no se veía de dónde salían

-- Cobre de un texto con dinero (ES.Money: números con los iconos de oro, plata y cobre)
local function Copper(text)
  local n, found = 0, false
  for num, kind in tostring(text or ""):gmatch("(%d+)|TInterface\\MoneyFrame\\UI%-(%a+)Icon") do
    found = true
    n = n + tonumber(num) * (kind == "Gold" and 10000 or kind == "Silver" and 100 or 1)
  end
  return found and n or nil
end

-- Las líneas de un tooltip: AddLine tal cual y AddDoubleLine como "izquierda | derecha"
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
local function LineStarting(lines, prefix)
  for _, l in ipairs(lines) do
    if l:sub(1, #prefix) == prefix then return l end
  end
end
local function Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Las filas de los pasos de la vista Ruta, cada una con su paso: { { line, st } }
local function StepRows(page, plan)
  local out, k = {}, 0
  for _, l in ipairs(page.lines or {}) do
    if l.stepRecipe and tostring(l.level):find("–", 1, true) then
      k = k + 1
      out[#out + 1] = { line = l, st = plan.steps[k] }
    end
  end
  return out
end

-- El neto por fabricación que dice la línea de debajo de un paso (negativo si "ganas")
local function RowNet(sub)
  sub = Plain(sub)
  for _, key in ipairs({ "neto %s", "ganas %s" }) do
    local prefix = ES.L[key]:gsub("%%s.*$", "")
    local i = sub:find(prefix, 1, true)
    if i then
      local money = Copper(sub:sub(i + #prefix):match("^(.-)/") or "")
      if money then return key == "ganas %s" and -money or money end
    end
  end
end

test("la fila de cada paso dice su neto por fabricación, el que da la cifra de la fila", function()
  local page, plan = PageRoute("Tailoring", 50, 75)
  local rows = StepRows(page, plan)
  expect(#rows > 0 and rows[1].st, "no hay filas de pasos")
  local withSale = false
  for i, x in ipairs(rows) do
    local st, l = x.st, x.line
    if not l.done then
      local net = expect(RowNet(l.sub), "paso %d: la línea de debajo no dice el neto: «%s»", i, Plain(l.sub))
      expect_near(net, st.unitCost - st.unitValue, 1, "paso " .. i .. ": neto por fabricación")
      -- (la cifra de la fila: el neto por las fabricaciones del paso)
      local value = (Copper(l.value) or 0) * (Plain(l.value):find("^%+") and -1 or 1)
      expect_near(net * st.crafts, value, st.crafts + 1, "paso " .. i .. ": neto × fabricaciones frente a la cifra de la fila")
      -- (con venta, el neto no es el coste de los materiales: así se ve que no enseña ese)
      if st.unitValue >= 2 then withSale = true end
    end
  end
  expect(withSale, "ningún paso recupera nada vendiéndolo: la prueba no prueba lo del neto")
end, { state = "scan" })

test("el tooltip de un paso acaba con su cuenta: materiales, lo que se recupera y el neto", function()
  local page, plan = PageRoute("Tailoring", 50, 75)
  local x = expect(StepRows(page, plan)[1], "no hay filas de pasos")
  local lines = TooltipLines(x.line.tooltip, CreateFrame("Frame"))
  local mats = expect(LineStarting(lines, ES.L["Materiales"] .. " | "), "el tooltip no dice los materiales del paso")
  local back = expect(LineStarting(lines, ES.L["Se recupera vendiéndolo"] .. " | ") or LineStarting(lines, ES.L["Se recupera (vendido o guardado)"] .. " | "),
    "el tooltip no dice lo que se recupera")
  local net = expect(LineStarting(lines, ES.L["Neto"] .. " | ") or LineStarting(lines, ES.L["Ganas"] .. " | "), "el tooltip no dice el neto")
  local st = x.st
  expect_near(Copper(mats), st.crafts * st.unitCost, 1, "materiales del paso")
  expect_near(Copper(back), st.crafts * st.unitValue, 1, "lo que se recupera")
  expect_near(Copper(net), math.abs(st.total - st.fee), 1, "neto del paso")
  expect_near(Copper(net), Copper(x.line.value) or 0, 1, "el neto del tooltip y la cifra de la fila")
  note("%s · %s · %s", Plain(mats), Plain(back), Plain(net))
end, { state = "scan" })

test("el tooltip de un paso que guarda parte de lo que fabrica lo dice en lo que se recupera", function()
  local found
  for _, case in ipairs({ { "Tailoring", 1, 75 }, { "Tailoring", 75, 150 }, { "Leatherworking", 1, 75 }, { "Blacksmithing", 1, 75 } }) do
    local page, plan = PageRoute(case[1], case[2], case[3])
    for _, x in ipairs(StepRows(page, plan)) do
      local r = x.st and x.st.recipe
      if r and r.out and (plan.keptByItem[r.out[1]] or 0) > 0 then found = x break end
    end
    if found then break end
  end
  expect(found, "ninguna ruta de prueba guarda lo que fabrica un paso: la prueba no prueba nada")
  local lines = TooltipLines(found.line.tooltip, CreateFrame("Frame"))
  expect(LineStarting(lines, ES.L["Se recupera (vendido o guardado)"] .. " | "),
    "el tooltip de un paso que guarda lo que fabrica no dice «vendido o guardado»")
end, { state = "scan" })

-- El neto como lo escribe la ruta ("neto 46s" / "ganas 12s"), sin colores
local function NetLabel(net)
  if net <= -0.5 then return Plain(string.format(ES.L["ganas %s"], ES.Money(-net))) end
  return Plain(string.format(ES.L["neto %s"], ES.Money(math.max(0, net))))
end

test("cada alternativa dice cuánto más cuesta en total, con su neto y fabricaciones frente a los del paso", function()
  local page, plan = PageRoute("Tailoring", 50, 75)
  RunTimers(10)
  expect(plan.alts, "la ruta no calculó sus alternativas")
  local rows, checked = StepRows(page, plan), 0
  for i, x in ipairs(rows) do
    local list = plan.alts[i]
    if list and #list > 0 and not x.line.done then
      local lines = TooltipLines(x.line.tooltip, CreateFrame("Frame"))
      local st = x.st
      for n = 1, math.min(3, #list) do
        local alt = list[n]
        local r = ES.Data.Tailoring.recipes[alt.id]
        local head = expect(LineStarting(lines, string.format("%d. %s | ", n + 1, r.name)), "paso %d: no está la alternativa %s", i, r.name)
        if math.abs(alt.delta) >= 0.5 then
          local prefix = Plain(alt.delta > 0 and ES.L["+%s en total"] or ES.L["-%s en total"]):gsub("%%s.*$", "")
          expect(Plain(head):find(" | " .. prefix, 1, true), "paso %d, %s: la cifra no dice «en total»: «%s»", i, r.name, Plain(head))
          expect_near(Copper(head), math.abs(alt.delta), 1, "paso " .. i .. ", " .. r.name .. ": cifra de la alternativa")
        end
        -- La línea de debajo: su neto por fabricación y el del paso, y las fabricaciones
        local below
        for k, l in ipairs(lines) do if l == head then below = Plain(lines[k + 1]) end end
        local a = alt.step
        expect(below and below:find(NetLabel(a.unitCost - a.unitValue), 1, true), "paso %d, %s: sin su neto: «%s»", i, r.name, tostring(below))
        expect(below:find(NetLabel(st.unitCost - st.unitValue), 1, true), "paso %d, %s: sin el neto del paso: «%s»", i, r.name, below)
        expect(below:find(tostring(math.floor(a.crafts + 0.5)), 1, true), "paso %d, %s: sin sus fabricaciones: «%s»", i, r.name, below)
        checked = checked + 1
      end
    end
  end
  expect(checked > 0, "ningún paso con alternativas: la prueba no prueba nada")
  note("%d alternativas comprobadas", checked)
end, { state = "scan" })

local function Hover(frame)
  local fn = expect(frame and frame._scripts and frame._scripts.OnEnter, "el marco no tiene tooltip")
  return TooltipLines(fn, frame)
end

-- Lo corto de cómo elige la ruta, tal como sale en la línea de estado
local HOW_SHORT = Plain(ES.L["Precios de la AH de hace %d min · busca el menor neto: materiales menos ventas al vendedor"]):match("· (.*)$")

-- En la línea de estado, no en una línea aparte: dos líneas diciendo casi lo mismo
-- dejaban la página cargada
test("la línea de estado dice cómo elige la ruta, y su tooltip da el texto entero", function()
  local page = PageRoute("Tailoring", 50, 75)
  local status = Plain(page.status:GetText())
  expect(status:find(HOW_SHORT, 1, true), "la línea de estado no dice cómo elige la ruta: «%s»", status)
  expect(page.howLine == nil, "sigue la línea aparte bajo las cifras")
  local lines = Hover(page.statusHover)
  expect(LineStarting(lines, ES.L["Cómo elige la ruta"]), "al pasar el ratón no sale «Cómo elige la ruta»")
  expect(#lines >= 2 and #lines[2] > #HOW_SHORT, "el tooltip no da el texto entero")
end, { state = "scan" })

test("sin escaneo, la línea de estado no explica cómo elige la ruta", function()
  OpenPage("Tailoring")
  RunTimers()
  local page = expect(ProfessionPage("Tailoring"), "no hay página de Sastrería")
  expect(not Plain(page.status:GetText()):find(HOW_SHORT, 1, true), "sin escaneo dice cómo elige la ruta")
  expect_eq(#Hover(page.statusHover), 0, "líneas del tooltip sin escaneo")
end, { state = "empty" })

test("el tooltip del Total da su cuenta: materiales menos ventas más instructor", function()
  local page, plan = PageRoute("Tailoring", 50, 75)
  local lines = Hover(page.totalHover)
  local mats = expect(LineStarting(lines, ES.L["Materiales"] .. " | "), "sin materiales")
  local sales = expect(LineStarting(lines, ES.L["Ventas al vendedor"] .. " | "), "sin ventas al vendedor")
  local fees = expect(LineStarting(lines, ES.L["Instructor y herramientas"] .. " | "), "sin instructor y herramientas")
  local total = expect(LineStarting(lines, ES.L["Total"] .. " | ") or LineStarting(lines, ES.L["Ganas"] .. " | "), "sin total")
  local sign = LineStarting(lines, ES.L["Ganas"] .. " | ") and -1 or 1
  expect_near((Copper(mats) or 0) - (Copper(sales) or 0) + (Copper(fees) or 0), sign * (Copper(total) or 0), 2, "materiales - ventas + instructor")
  expect_near(sign * (Copper(total) or 0), plan.net, 1, "total del tooltip y de la ruta")
  expect(LineStarting(lines, ES.L["Cómo elige la ruta"]), "el tooltip del Total no explica cómo elige la ruta")
  note("%s · %s · %s · %s", Plain(mats), Plain(sales), Plain(fees), Plain(total))
end, { state = "scan" })

-- El margen de la compra en los tooltips de Materiales y de las filas de compra del
-- asistente. Ruta de Sastrería 120-150 empezada con el modo `byPhase` (nil: por tramos)
local MARGIN_PREFIX = Plain(ES.L["Los pasos piden %d y se compran %d (%d de margen), por si los puntos tardan en subir. Si te sobran, sirven para el tramo siguiente."]):match("^(.-)%%d")
local function MarginTooltips(byPhase)
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  ES.db.prof.Tailoring.byPhase = byPhase
  local page = StartRoute("Tailoring", 120, 150)
  local plan = LearnRouteRecipes("Tailoring") -- (sin esperar a una receta de vendedor)
  local need = ES.Planner.RouteNeed("Tailoring", plan, 120)
  local found, rows = {}, 0
  local function Scan(lines)
    for _, l in ipairs(lines or {}) do
      if l.tooltip and (l.buyRow or l.item) then
        rows = rows + 1
        for _, t in ipairs(TooltipLines(l.tooltip, CreateFrame("Frame"))) do
          local s = Plain(t)
          local i = s:find(MARGIN_PREFIX, 1, true)
          if i then
            local avg, ask, extra = s:sub(i):match("(%d+)%D+(%d+)%D+(%d+)")
            found[#found + 1] = { avg = tonumber(avg), ask = tonumber(ask), extra = tonumber(extra), text = s }
          end
        end
      end
    end
  end
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  Scan(page.lines)
  Scan(ES:RouteLines("Tailoring", { buy = true }))
  return found, need, rows
end

test("compra por tramos: el tooltip explica el margen (lo que piden los pasos, lo que se compra y la diferencia)", function()
  local found, need, rows = MarginTooltips(nil)
  expect(rows > 0, "no hay filas de compra: la prueba no prueba nada")
  expect(#found > 0, "ninguna fila de compra explica el margen")
  for _, f in ipairs(found) do
    expect_eq(f.ask - f.avg, f.extra, "margen de «" .. f.text .. "»")
    local ok = false
    for _, n in pairs(need) do
      if n.expected and n.need == f.ask and (n.base or math.ceil(n.expected - 0.001)) == f.avg then ok = true end
    end
    expect(ok, "«%s» no cuadra con lo que pide la compra del tramo", f.text)
  end
  note("%s", found[1].text)
end, { state = "scan" })

-- Con ruta entera también hay margen (openspec fewer-route-trips, D8): el tooltip lo
-- explica con lo que pide la compra, y sin hablar del tramo siguiente
test("con ruta entera, el tooltip explica el margen y no habla del tramo siguiente", function()
  local found, need, rows = MarginTooltips(false)
  expect(rows > 0, "no hay filas de compra: la prueba no prueba nada")
  expect(#found > 0, "ninguna fila de compra explica el margen")
  local nextPhase = Plain(ES.L["Los pasos piden %d y se compran %d (%d de margen), por si los puntos tardan en subir. Si te sobran, sirven para el tramo siguiente."]):match("%.%s*(.-)$")
  for _, f in ipairs(found) do
    expect_eq(f.ask - f.avg, f.extra, "margen de «" .. f.text .. "»")
    expect(not f.text:find(nextPhase, 1, true), "«%s» habla del tramo siguiente", f.text)
    local ok = false
    for _, n in pairs(need) do
      if n.expected and n.need == f.ask and (n.base or math.ceil(n.expected - 0.001)) == f.avg then ok = true end
    end
    expect(ok, "«%s» no cuadra con lo que pide la compra", f.text)
  end
  note("%s", found[1].text)
end, { state = "scan" })

-- Recetas en enfriamiento (Discord: la ruta de Sastrería pedía Mooncloth con ella en
-- enfriamiento). Las que se sabe que no están listas no salen en la ruta; las listas
-- o sin saber, sí. Vale para todas las profesiones (Earn.OnCooldown)
test("una receta en enfriamiento no sale en la ruta (Mooncloth)", function()
  local MOONCLOTH, FELCLOTH, MOONCLOTH_ITEM = 18560, 14256, 14342
  local r = expect(ES.Data.Tailoring.recipes[MOONCLOTH], "no está Mooncloth en los datos")
  expect(ES.Planner.Cooldown(r, MOONCLOTH), "Mooncloth sin enfriamiento")
  -- (Mooncloth pide el Moonwell, de sitio fijo, y la ruta no la usaría nunca: aquí se
  -- prueba el enfriamiento, así que como si no lo pidiera; ver Data/Stations.lua)
  ES.Data.StationRecipes[MOONCLOTH] = nil
  SKILLS[ES.Data.Tailoring.skillLine] = { 233, 300 }
  -- (barata de hacer y cara de vender: lista, la ruta la elige para su punto)
  SetPrice(FELCLOTH, 1)
  SetPrice(MOONCLOTH_ITEM, 500000)
  Know({ MOONCLOTH })
  ES.Earn.ResetCooldownRecipes()
  local function UsesMooncloth(plan)
    for _, st in ipairs(plan.steps) do
      if st.recipe == r or (st.recipe and st.recipe.id == MOONCLOTH) then return true end
    end
    for _, id in pairs(plan.choice) do if id == MOONCLOTH then return true end end
    return false
  end
  local readyKey = ES:StableRouteKey("Tailoring", 233, 250, 300)
  expect(UsesMooncloth(PlanRoute("Tailoring", 233, 250)), "lista, la ruta no usa Mooncloth: la prueba no prueba nada")
  -- En enfriamiento (leído al abrir la profesión): fuera de la ruta y otra clave
  ES.charData.cdReady = { [MOONCLOTH] = time() + 3 * 86400 }
  local opts = ES:PlanOptions("Tailoring", 233, 250)
  expect(opts.excluded and opts.excluded[MOONCLOTH], "en enfriamiento, Mooncloth no está entre las excluidas")
  expect(not (ES.db.prof and ES.db.prof.Tailoring and ES.db.prof.Tailoring.excluded
    and ES.db.prof.Tailoring.excluded[MOONCLOTH]), "el enfriamiento se apuntó como receta quitada a mano")
  expect(ES:StableRouteKey("Tailoring", 233, 250, 300) ~= readyKey, "el enfriamiento no cambia la clave de la ruta")
  expect(not UsesMooncloth(PlanRoute("Tailoring", 233, 250)), "en enfriamiento, la ruta usa Mooncloth")
  -- Lista otra vez: vuelve
  NOW = NOW + 4 * 86400
  expect_eq(ES:StableRouteKey("Tailoring", 233, 250, 300), readyKey, "clave con el enfriamiento ya pasado")
  expect(UsesMooncloth(PlanRoute("Tailoring", 233, 250)), "lista otra vez, la ruta no usa Mooncloth")
end, { state = "scan" })

-- La ruta depende de la AH: la de otro ruleset (otro modo de juego, Keys.lua) no vale
-- aunque tenga el mismo escaneo
test("ruta guardada: no se reutiliza en otro ruleset", function()
  local _, plan, cap = PageRoute("Tailoring", 50, 75)
  local saved = expect(ES.db.prof.Tailoring.lastRoute, "no se guardó la ruta")
  local function Reused()
    Reload()
    ES.db.prof.Tailoring.lastRoute = saved
    return ES:CachedPlan("Tailoring", plan.from, plan.to, cap) ~= nil
  end
  expect(Reused(), "sin cambios no se reutiliza")
  ES.db.scans["gm15-Alliance"] = ES.db.scans[ES:RealmKey()] -- (el mismo escaneo en las dos AH)
  SetGameMode(15)
  RunTimers()
  expect(not Reused(), "la ruta del ruleset 14 se reutiliza en el 15")
  SetGameMode(14)
  RunTimers()
  expect(Reused(), "de vuelta en el 14 no se reutiliza")
end, { state = "scan" })

-- CurseForge: Peletería de 65 a 150, un paso cura Medium Hide y las Hillman's Shoulders
-- gastan esos Cured Medium Hide. Con suerte en el paso de curarlas quedan menos de los
-- previstos y la compra pedía los que faltaban hechos en la AH, sin la Medium Hide ni la
-- Salt para curarlos ni la fila de fabricarlos
test("lo que fabricó un paso anterior y falta: se compran sus materiales y se fabrica", function()
  local CURED, HIDE, SALT = 4233, 4232, 4289
  ES.db.prof.Leatherworking = { excluded = { [3764] = true, [9074] = true, [9068] = true, [9146] = true } }
  local _, plan = StartRoute("Leatherworking", 65, 150)
  KNOWN_SPELLS[3817], KNOWN_SPELLS[3768] = true, true
  -- (la ruta tiene que curar las Medium Hide en un paso y gastarlas en uno posterior)
  local maker, user
  for _, st in ipairs(plan.steps) do
    if st.id == 3817 then maker = st end
    for _, rg in ipairs(st.reagents) do
      if rg.item == CURED and rg.kinds.stock and maker and st ~= maker then user = st end
    end
  end
  expect(maker and user, "la ruta no cura Medium Hide para un paso posterior: la prueba no prueba nada")
  -- Al empezar las hombreras llevas 21 de los ~26 que hizo el paso de curarlas
  SKILLS[ES.Data.Leatherworking.skillLine] = { user.from, 150 }
  BAGS[CURED], BAGS[2319], BAGS[2321] = 21, 400, 100
  ES.Earn:Clear()
  local need = ES.Planner.RouteNeed("Leatherworking", plan, user.from)
  -- (los que hace de media el paso de curarlas, con los que hace de más para pasos
  -- siguientes mientras aún dan puntos: ver AheadRoom en Planner.lua)
  local ahead = 0
  for _, a in ipairs(maker.ahead or {}) do ahead = ahead + a.quantity end
  local made = math.ceil(maker.expected + ahead - 0.001)
  local short = made - 21
  expect(short > 0, "con 21 no falta ninguno: la prueba no prueba nada")
  local buy = ES.RouteBuy(plan, "Leatherworking", user.from, { phase = true })
  local function Buys(itemID)
    for _, src in ipairs({ "ah", "vendor" }) do
      for _, it in ipairs(buy[src]) do if it.itemID == itemID then return it.quantity end end
    end
    return 0
  end
  note("hechos %d, llevas 21 · compra: %d Cured, %d Medium Hide, %d Salt", made, Buys(CURED), Buys(HIDE), Buys(SALT))
  expect_eq(Buys(CURED), 0, "Cured Medium Hide que se compran hechos")
  expect(Buys(HIDE) >= short, "compra %d Medium Hide y faltan %d Cured Medium Hide", Buys(HIDE), short)
  expect(Buys(SALT) >= short, "compra %d Salt y faltan %d Cured Medium Hide", Buys(SALT), short)
  expect(need[CURED] and need[CURED].need <= 21, "la lista pide %s Cured Medium Hide con 21 en las bolsas", tostring(need[CURED] and need[CURED].need))
  -- Y la fila de fabricarlas, delante de las hombreras
  local row
  for _, l in ipairs(ES:RouteLines("Leatherworking", { buy = true })) do
    if l.item == CURED and l.stepRecipe == 3817 and not l.done then row = l end
  end
  row = expect(row, "no hay fila de fabricar los Cured Medium Hide que faltan")
  local n = tonumber(Plain(row.title):match("(%d+)×"))
  expect(n and n >= short, "la fila dice «%s» y faltan %d", Plain(row.title), short)
  -- Sin que la ruta fabrique ninguno de más (solo gasta los del paso de curarlas): la
  -- fila sale igual, sin ✕ (quitaría ese paso)
  local locked = ES:LockedPlan("Leatherworking")
  local kept = {}
  for _, c in ipairs(locked.crafted) do if c.itemID ~= CURED then kept[#kept + 1] = c end end
  locked.crafted = kept
  row = nil
  for _, l in ipairs(ES:RouteLines("Leatherworking", { buy = true })) do
    if l.item == CURED and l.stepRecipe == 3817 and not l.done then row = l end
  end
  row = expect(row, "sin intermedio en la ruta, no hay fila de fabricar los que faltan")
  n = tonumber(Plain(row.title):match("(%d+)×"))
  expect_eq(n, short, "Cured Medium Hide que pide fabricar la fila")
  expect(not row.onSkip, "la fila del paso anterior lleva la X de quitar (quitaría ese paso)")
  -- Con todos los que hizo el paso, la fila solo pide los que la ruta ya fabricaba de más
  -- (si se acaban en las hombreras) y la compra, solo sus materiales
  BAGS[CURED] = made
  ES.Earn:Clear()
  buy = ES.RouteBuy(plan, "Leatherworking", user.from, { phase = true })
  local extra = ES.Planner.PhaseCraftedNeed(plan, CURED, user.from) or 0
  expect_eq(Buys(CURED), 0, "con todos: Cured Medium Hide que se compran")
  expect(Buys(HIDE) <= extra, "con todos: compra %d Medium Hide (la ruta fabricaba %d de más)", Buys(HIDE), extra)
  for _, l in ipairs(ES:RouteLines("Leatherworking", { buy = true })) do
    local k = l.item == CURED and l.stepRecipe == 3817 and not l.done and tonumber(Plain(l.title):match("(%d+)×"))
    if k then expect(k <= extra, "con todos los Cured la fila dice «%s» (la ruta fabricaba %d de más)", Plain(l.title), extra) end
  end
end, { state = "scan" })

-- CurseForge: "140-146 Mageweave Bolts, 146-175 Azure Silk Cloaks, 175: Craft 94 more
-- Bolts of Mageweave" (y lo mismo con Silk y Runecloth). Los bolts que la ruta pide
-- después se fabricaban al llegar, ya en gris, en vez de al final de su paso, donde aún
-- daban puntos gratis (Bolt of Mageweave gris a 150). Sin bolts en la AH, que es cuando
-- la ruta los fabrica: ningún paso de una receta acaba antes de que se ponga gris si
-- luego la ruta fabrica más de lo mismo como preparación
test("Sastrería: los bolts que se fabrican luego dan antes sus puntos en su paso", function()
  for _, scan in pairs(ES.db.scans) do
    for _, id in ipairs({ 4305, 4339, 14048 }) do scan.items[id] = nil end -- Bolt of Silk, Mageweave, Runecloth
  end
  local plan = PlanRoute("Tailoring", 1, 300)
  local R = ES.Data.Tailoring.recipes
  local checked = 0
  for _, c in ipairs(plan.crafted or {}) do
    for _, st in ipairs(plan.steps) do
      local r = R[st.id]
      if r == c.recipe and st.to < (c.from or 0) then
        checked = checked + 1
        note("%s: paso %d-%d (gris a %d), %d más a %d", r.nameEN or r.name, st.from, st.to, r.t[4],
          ES.Planner.CraftedTotal(c), c.from)
        expect(st.to >= r.t[4] or st.to >= plan.reached,
          "%s acaba su paso a %d (gris a %d) y a %d se fabrican %d más ya en gris",
          r.nameEN or r.name, st.to, r.t[4], c.from, ES.Planner.CraftedTotal(c))
      end
    end
  end
  expect(checked >= 2, "la ruta no fabrica luego los bolts de un paso anterior (%d): la prueba no prueba nada", checked)
end, { state = "scan" })

-- Spec recipe-trainers: la ruta no aprende Major Discolored Healing Potion antes de 270
-- (Discord 2026-11-23: a 260 mandaba aprenderla y el instructor no la enseña hasta 270)
test("Alquimia: Major Discolored Healing Potion no se aprende antes de 270", function()
  local MAJOR = 1231583
  local r = expect(ES.Data.Alchemy.recipes[MAJOR], "falta Major Discolored Healing Potion")
  local opts = ES:PlanOptions("Alchemy", 250, 300)
  local learn = ES.Planner.LearnSkill(r, opts)
  expect(learn and learn >= 270, "se puede aprender a %s", tostring(learn))
  for _, from in ipairs({ 250, 260 }) do
    for _, st in ipairs(PlanRoute("Alchemy", from, 300).steps) do
      if st.id == MAJOR then expect(st.from >= 270, "desde %d: paso de Major desde %d", from, st.from) end
    end
  end
end, { state = "scan" })

-- Recetas que el instructor solo enseña tras una misión (spec recipe-requirements) ----
-- Discord 2026-11-23: Apothecary Renferrel (Horde, Silverpine) no enseña las Discolored
-- Healing Potion hasta hacer su misión, y la ruta mandaba allí sin decirlo. El jugador
-- desactivó el icono de misión y no cambió nada
local LESSER, GREATER = 1244645, 1244647
local DISCOLORED = { [4508] = true, [1244645] = true, [1244646] = true, [1244647] = true, [1244648] = true, [1231583] = true }
local QUEST_A, ODD_CHILD, RENFERREL = 92110, 249713, 1937

local function Alchemy(id)
  ES.Planner.Annotate(ES.Data.Alchemy)
  return expect(ES.Data.Alchemy.recipes[id], "falta la receta %d", id)
end

local function DiscoloredSteps(plan)
  local list = {}
  for _, st in ipairs(plan.steps) do if DISCOLORED[st.id] then list[#list + 1] = st end end
  return list
end

-- Un instructor de Alquimia con estas recetas (por nombre, como en el juego)
local function OpenAlchemyTrainer(ids, npc)
  local services = {}
  for i, id in ipairs(ids) do
    local r = ES.Data.Alchemy.recipes[id]
    services[i] = { name = r.nameEN or r.name, kind = "available", cost = 100 + i, skill = r.train or 1 }
  end
  GetNumTrainerServices = function() return #services end
  GetTrainerServiceInfo = function(i) local s = services[i] return s.name, "", s.kind end
  GetTrainerServiceCost = function(i) return services[i].cost end
  GetTrainerServiceSkillReq = function(i) return "Alchemy", services[i].skill, true end
  GetTrainerServiceSkillLine = function() return ES:ProfLabel("Alchemy") end
  GetTrainerServiceItemLink = function() return nil end
  GetTrainerServiceTypeFilter = function() return true end
  SetTrainerServiceTypeFilter = function() end
  local guid = UnitGUID
  UnitGUID = function(u) if u == "npc" then return "Creature-0-0-0-0-" .. npc .. "-0000000000" end return guid(u) end
  FireEvent("TRAINER_SHOW")
  RunTimers()
  FireEvent("TRAINER_CLOSED")
  RunTimers()
  UnitGUID = guid
end

test("misiones hechas simuladas: C_QuestLog.IsQuestFlaggedCompleted", function()
  QUESTS_DONE[QUEST_A] = true
  expect(C_QuestLog.IsQuestFlaggedCompleted(QUEST_A), "la misión hecha no sale como hecha")
  expect(not C_QuestLog.IsQuestFlaggedCompleted(QUEST_A + 1), "una misión sin hacer sale como hecha")
  expect(IsQuestFlaggedCompleted(QUEST_A), "IsQuestFlaggedCompleted no dice lo mismo")
end)

test("receta que pide una misión: cuándo está desbloqueada", function()
  local P = ES.Planner
  local lesser, greater = Alchemy(LESSER), Alchemy(GREATER)
  -- Sin misión: cualquier receta normal está desbloqueada
  local plain
  for id, r in pairs(ES.Data.Alchemy.recipes) do if r.fee and not r.unlock then plain = plain or Alchemy(id) end end
  expect(P.Unlocked(plain), "%s (sin misión) sale como bloqueada", plain.name)
  -- Alliance: la misión 92110
  FACTION = "Alliance"
  expect(not P.Unlocked(lesser), "sin la misión, Lesser Discolored sale desbloqueada")
  expect_eq(P.QuestFirst(lesser).npc, ODD_CHILD, "quien da la misión en el Alliance")
  QUESTS_DONE[QUEST_A] = true
  expect(P.Unlocked(lesser) and P.Unlocked(greater), "con la misión hecha sigue bloqueada")
  expect(P.QuestFirst(lesser) == nil, "con la misión hecha sigue pidiéndola")
  QUESTS_DONE[QUEST_A] = nil
  -- Ya sabida
  KNOWN_SPELLS[LESSER] = true
  expect(P.Unlocked(lesser), "sabida, sigue bloqueada")
  expect(not P.Unlocked(greater), "saber Lesser desbloquea Greater")
  KNOWN_SPELLS[LESSER] = nil
  -- Horde: sin número de misión; la del Alliance no le vale
  FACTION = "Horde"
  QUESTS_DONE[QUEST_A] = true
  expect(not P.Unlocked(lesser), "la misión del Alliance desbloquea a la Horde")
  local q = expect(P.QuestFirst(lesser), "a la Horde no le pide misión")
  expect_eq(q.npc, RENFERREL, "quien da la misión en la Horde")
  expect(q.q == nil, "la misión de la Horde tiene número: actualiza la prueba")
  -- Vista en la lista del instructor por este personaje
  ES.db.unlockSeen = { [ES:CharKey()] = { [LESSER] = true } }
  expect(P.Unlocked(lesser), "vista en el instructor, sigue bloqueada")
  expect(not P.Unlocked(greater), "ver Lesser desbloquea Greater")
  ES.db.unlockSeen = nil
  expect(not P.Unlocked(lesser), "sin unlockSeen guardado, desbloqueada")
end)

test("el instructor que te lista la receta la desbloquea solo para ese personaje", function()
  FACTION = "Horde"
  local lesser = Alchemy(LESSER)
  SKILLS[ES.Data.Alchemy.skillLine] = { 90, 150 }
  OpenAlchemyTrainer({ LESSER }, RENFERREL)
  local me = ES:CharKey()
  expect(ES.db.unlockSeen and ES.db.unlockSeen[me] and ES.db.unlockSeen[me][LESSER], "no se apunta que el instructor la lista")
  expect(ES.Planner.Unlocked(lesser), "listada por el instructor, sigue bloqueada")
  -- Otro personaje de la misma cuenta
  local name, guid = UnitName, UnitGUID
  UnitName = function() return "Otro" end
  UnitGUID = function(u) if u == "player" then return "Player-1-00000002" end end
  expect(ES:CharKey() ~= me, "la clave del otro personaje es la misma")
  expect(not ES.Planner.Unlocked(lesser), "otro personaje de la cuenta la tiene desbloqueada")
  UnitName, UnitGUID = name, guid
end, { state = "scan" })

test("abrir un instructor antes de la misión no da por quitadas sus recetas", function()
  FACTION = "Horde"
  SKILLS[ES.Data.Alchemy.skillLine] = { 90, 150 }
  -- Un instructor de Alquimia con la lista entera de 80 a 180, sin ninguna Discolored
  local ids, skipped = {}, nil
  for id, r in pairs(ES.Data.Alchemy.recipes) do
    if r.fee and not r.unlock and r.train and r.train >= 80 and r.train <= 180 then
      if skipped then ids[#ids + 1] = id else skipped = id end -- (una se queda fuera: la prueba lee)
    end
  end
  table.sort(ids)
  -- Una lectura antigua que las dio por quitadas
  ES.db.trainerMissing = { [LESSER] = "gone" }
  OpenAlchemyTrainer(ids, 3184) -- (un instructor de Alquimia cualquiera)
  local missing = ES.db.trainerMissing or {}
  expect(missing[skipped], "la receta que no listó el instructor no se da por quitada: la prueba no lee la lista entera")
  for id in pairs(DISCOLORED) do
    expect(missing[id] == nil, "%s: el instructor la da por %s", ES.Data.Alchemy.recipes[id].name, tostring(missing[id]))
  end
  -- Hecha la misión (vista en Renferrel), se puede usar
  ES.db.trainerMissing[LESSER] = "gone"
  OpenAlchemyTrainer({ LESSER }, RENFERREL)
  ES.db.trainerMissing[LESSER] = "gone" -- (aunque quede una lectura antigua)
  expect(ES.Planner.LearnSkill(Alchemy(LESSER), ES:PlanOptions("Alchemy", 90, 150)), "desbloqueada, Lesser Discolored no se puede aprender")
end, { state = "scan" })

test("icono de misión desactivado: sin la misión, la ruta no usa las Discolored", function()
  FACTION = "Alliance"
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Alchemy = ES.db.prof.Alchemy or {}
  local with = DiscoloredSteps(PlanRoute("Alchemy", 1, 300))
  expect(#with > 0, "con el icono activado la ruta 1-300 no usa ninguna Discolored: la prueba no prueba nada")
  ES.db.prof.Alchemy.useQuests = false
  local off = DiscoloredSteps(PlanRoute("Alchemy", 1, 300))
  expect(#off == 0, "con el icono desactivado y sin la misión, la ruta usa %s", off[1] and ES.Data.Alchemy.recipes[off[1].id].name)
  QUESTS_DONE[QUEST_A] = true
  local done = DiscoloredSteps(PlanRoute("Alchemy", 1, 300))
  expect(#done > 0, "con la misión hecha y el icono desactivado, la ruta no usa ninguna Discolored")
  for _, st in ipairs(done) do expect(st.questFirst == nil, "con la misión hecha, el paso de %s la pide", st.recipe.name) end
end, { state = "scan" })

---------------------------------------------------------------------------
-- Pergaminos por su nombre de objeto (spec recipe-scroll-names). La ruta pedía «Recipe:
-- Draught of Detect Lesser Invisibility», que no existe: el pergamino es «Recipe: Elixir
-- of Detect Lesser Invisibility». (Cliente simulado en español: con el addon en otro
-- idioma, el nombre sale de los datos, como en el juego)
---------------------------------------------------------------------------
local DRAUGHT, DRAUGHT_SCROLL = 3453, 3832 -- Draught of Detect Lesser Invisibility
-- Iron Oven (Blueprint: Iron Oven; antes Grand Lobster Banquet con Carrie's Cookbook, que es
-- de Season of Discovery y ya no está en los datos) y Rage Potion
local OVEN, RAGE = 1263067, 6617

test("pergaminos: con el addon en inglés y sin el objeto en el juego, su nombre de los datos", function()
  ES:SetLanguage("en")
  UNCACHED[DRAUGHT_SCROLL] = true
  local draught = ES.Data.Alchemy.recipes[DRAUGHT]
  local name, plain, wait = ES.ScrollName(draught)
  expect_eq(plain, "Recipe: Elixir of Detect Lesser Invisibility", "pergamino de Draught of Detect Lesser Invisibility")
  expect_eq(Plain(name), plain, "nombre con su color")
  expect_eq(wait, nil, "espera al juego teniendo el nombre en los datos")
  expect_eq(ES.ScrollTeaches(draught, plain), string.format(ES.L["enseña %s"], "Draught of Detect Lesser Invisibility"), "qué receta enseña")
  -- (con otro prefijo que el de la profesión: tal cual)
  expect_eq(select(2, ES.ScrollName(ES.Data.Cooking.recipes[OVEN])), "Blueprint: Iron Oven", "pergamino de Iron Oven")
  -- (mismo nombre que la receta: no lo repite)
  local rage = ES.Data.Alchemy.recipes[RAGE]
  local ragePlain = select(2, ES.ScrollName(rage))
  expect_eq(ragePlain, "Recipe: Rage Potion", "pergamino de Rage Potion")
  expect_eq(ES.ScrollTeaches(rage, ragePlain), nil, "repite qué receta enseña con el mismo nombre")
end)

-- El caso del informe, con los datos reales y el addon en inglés: la fila de conseguir la
-- receta, su tooltip, el clic de la AH y el nombre que usa «compra también»
test("informe: la fila de Draught of Detect Lesser Invisibility pide «Recipe: Elixir of Detect Lesser Invisibility»", function()
  ES:SetLanguage("en")
  UNCACHED[DRAUGHT_SCROLL] = true -- (sin cargar en el juego: el nombre sale de los datos)
  ES.db.scans[ES:RealmKey()].items[DRAUGHT_SCROLL] = { listings = 3, quantity = 3, minUnit = 500, avgUnit = 500, median = 500, ladder = { 500, 500 } }
  local plan = PlanRoute("Alchemy", 215, 235)
  local r = ES.Data.Alchemy.recipes[DRAUGHT]
  local line = expect(ES.SourcedLearnLine(r, { id = DRAUGHT, recipe = r, from = 215, to = 235 }, "Alchemy", plan),
    "sin fila de conseguir la receta")
  local REAL, WRONG = "Recipe: Elixir of Detect Lesser Invisibility", "Recipe: Draught of Detect Lesser Invisibility"
  expect_eq(Plain(line.title), "Get " .. REAL, "título de la fila")
  expect(Plain(line.sub):find("teaches Draught of Detect Lesser Invisibility", 1, true), "la fila no dice qué receta enseña: «%s»", Plain(line.sub))
  expect_eq(line.ahItem, DRAUGHT_SCROLL, "objeto que busca en la AH")
  expect_eq(line.scrollName, REAL, "nombre para «compra también»")
  local tip = TooltipLines(line.tooltip, CreateFrame("Frame"))
  expect_eq(Plain(tip[1]), REAL, "primera línea del tooltip")
  for _, t in ipairs({ Plain(line.title), Plain(line.sub), table.concat(tip, "\n") }) do
    expect(not Plain(t):find(WRONG, 1, true), "dice «%s», que no existe: %s", WRONG, Plain(t))
  end
end, { state = "scan" })

-- Todos los pergaminos de los datos, no solo el del informe: con el addon en inglés y sin
-- cargar en el juego, la ruta dice el nombre de su objeto. Cuenta los que no son
-- "prefijo + receta" (los que antes salían con un nombre inventado)
test("pergaminos: todos se nombran por su objeto, también los que no se llaman como la receta", function()
  ES:SetLanguage("en")
  local renamed, bad = 0, {}
  for _, prof in ipairs(ProfessionKeys()) do
    for id, r in pairs(ES.Data[prof].recipes) do
      local real = r.scroll and ES.Data.ItemNames[r.scroll]
      if real then
        UNCACHED[r.scroll] = true
        local plain = select(2, ES.ScrollName(r))
        if plain ~= real then bad[#bad + 1] = string.format("%s %d: «%s» en vez de «%s»", prof, id, tostring(plain), real) end
        if ES.ScrollTeaches(r, real) then renamed = renamed + 1 end
      end
    end
  end
  expect(#bad == 0, "%d pergaminos con otro nombre: %s", #bad, table.concat(bad, "; "):sub(1, 600))
  note("%d pergaminos no se llaman como su receta", renamed)
  -- (eran 30; 28 desde que salen los de Season of Discovery, spec remove-unavailable-recipes)
  expect(renamed >= 28, "solo %d pergaminos se llaman distinto que su receta: ¿han cambiado los datos?", renamed)
end)

test("pergaminos: en español, sin el objeto en el juego, su nombre español de los datos", function()
  ES:SetLanguage("es")
  UNCACHED[DRAUGHT_SCROLL] = true
  expect_eq(select(2, ES.ScrollName(ES.Data.Alchemy.recipes[DRAUGHT])), "Receta: elixir de detección de invisibilidad inferior",
    "pergamino de Draught of Detect Lesser Invisibility")
end)

test("pergaminos: el nombre del juego manda; sin él ni datos, el de la receta y espera al juego", function()
  ES:SetLanguage("es") -- (el del cliente: el nombre del juego vale tal cual)
  ITEM_INFO[DRAUGHT_SCROLL] = { name = "Recipe: Something Forever Renamed" }
  expect_eq(select(2, ES.ScrollName(ES.Data.Alchemy.recipes[DRAUGHT])), "Recipe: Something Forever Renamed", "nombre del juego")
  UNCACHED[999991] = true
  local _, plain, wait = ES.ScrollName({ name = "Made-up Recipe", scroll = 999991 })
  expect_eq(plain, "Made-up Recipe", "sin nombre en el juego ni en los datos")
  expect_eq(wait, 999991, "pergamino al que esperar")
  -- (una receta sin pergamino, por si acaso: su nombre, sin esperar a nada)
  local _, p2, w2 = ES.ScrollName({ name = "Trainer Recipe" })
  expect_eq(p2, "Trainer Recipe", "receta sin pergamino")
  expect_eq(w2, nil, "receta sin pergamino: espera a algo")
end)

test("sin la misión, el paso de aprender una Discolored la pide", function()
  FACTION = "Alliance"
  local steps = DiscoloredSteps(PlanRoute("Alchemy", 1, 300))
  local first
  for _, st in ipairs(steps) do if st.learnSource == "trainer" then first = first or st end end
  first = expect(first, "la ruta 1-300 no aprende ninguna Discolored del instructor: la prueba no prueba nada")
  local q = expect(first.questFirst, "el paso de aprender %s no pide la misión", first.recipe.name)
  expect_eq(q.q, QUEST_A, "misión del paso")
  expect_eq(q.npc, ODD_CHILD, "quien la da")
end, { state = "scan" })

-- Discord 2026-11-29 (0.73.0): en Fire Oil a 151, con 100 Firefin Snapper y sin Empty
-- Vial, el paso decía «Compra 2× Firefin Snapper · Para seguir fabricando, compra más».
-- Lo que te impide fabricar son los viales: el paso es la fila que los compra
test("sin poder fabricar a mitad de paso, el paso es la compra de lo que falta", function()
  local _, plan = StartRoute("Alchemy", 145, 175)
  local vendor = ES.Data.VendorPrices
  local st, ahItem, vendorItem, per
  for _, s in ipairs(plan.steps) do
    local r = ES.Data.Alchemy.recipes[s.id]
    local a, v, q
    for _, rq in ipairs(r and r.r or {}) do
      if vendor[rq[1]] then v = v or rq[1] else a, q = a or rq[1], q or rq[2] end
    end
    if a and v and s.to - s.from >= 2 and (not st or s.id == 7837) then st, ahItem, vendorItem, per = s, a, v, q end
  end
  st = expect(st, "la ruta de Alquimia 145-175 no tiene un paso con material de la AH y del vendedor")
  note("%s %d-%d: AH %d, vendedor %d", ES.Data.Alchemy.recipes[st.id].name, st.from, st.to, ahItem, vendorItem)
  -- (a 151 si el paso llega, como en la captura, con Experto ya entrenado: tope 225)
  local level = (st.from < 151 and st.to > 151) and 151 or st.from + 1
  SKILLS[ES.Data.Alchemy.skillLine] = { level, 225 }
  KNOWN_SPELLS[st.id] = true
  local counts = {}
  ES.ItemCount = function(_, id) return counts[id] or 100000 end
  ES:RouteLines("Alchemy", { buy = true }) -- con todo: fabricar (y el tramo queda comprado)
  counts[ahItem], counts[vendorItem] = per, 0 -- para una fabricación del de la AH; ningún vial
  local cur, ahRow
  for _, l in ipairs(ES:RouteLines("Alchemy", { buy = true }) or {}) do
    if l.current then cur = cur or l end
    if l.buyRow == "ah" then
      for _, it in ipairs(l.buyItems or {}) do if it.itemID == ahItem then ahRow = l end end
    end
  end
  expect(ahRow, "no hay fila de la AH del material que ya tienes: la prueba no prueba nada")
  cur = expect(cur, "ningún paso actual")
  local ids = {}
  for _, it in ipairs(cur.buyItems or {}) do ids[it.itemID] = true end
  expect(cur.buyRow and ids[vendorItem], "el paso es «%s» (%s), no la compra de %d",
    Plain(tostring(cur.title)), tostring(cur.buyRow), vendorItem)
end, { state = "scan" })

-- La fila «Entrenar» de una Discolored en la ventana, sin la misión
local function DiscoloredTrainRow(faction)
  FACTION = faction
  local page = StartRoute("Alchemy", 85, 125)
  ES:SelectProfessionView(page, "route")
  RunTimers()
  for _, l in ipairs(page.lines or {}) do
    if l.trainerLearn and DISCOLORED[l.learnID] then return l, page end
  end
  local titles = {}
  for _, l in ipairs(page.lines or {}) do titles[#titles + 1] = Plain(tostring(l.title)) end
  error("la ruta de Alquimia 85-125 no tiene fila «Entrenar» de una Discolored: " .. table.concat(titles, " | "), 0)
end

local function RowTooltip(l)
  ResetTooltip()
  l.tooltip({ onSkip = l.onSkip })
  return table.concat(TOOLTIP, "\n")
end

test("la fila «Entrenar» de la Horde nombra a Apothecary Renferrel y lleva a él", function()
  local row = DiscoloredTrainRow("Horde")
  local want = string.format(ES.L["Antes: una misión de %s"], "Apothecary Renferrel")
  expect(Plain(tostring(row.sub)):find(want, 1, true), "la fila dice «%s», no «%s»", Plain(tostring(row.sub)), want)
  expect_eq(row.go and row.go(), RENFERREL, "a quién lleva la fila")
  expect(RowTooltip(row):find(want, 1, true), "el tooltip no dice «%s»", want)
end, { state = "scan" })

test("la fila «Entrenar» del Alliance nombra «My First Real Potion» y lleva a Odd Child", function()
  local row = DiscoloredTrainRow("Alliance")
  local want = string.format(ES.L["Antes: misión «%s»"], "My First Real Potion")
  expect(Plain(tostring(row.sub)):find(want, 1, true), "la fila dice «%s», no «%s»", Plain(tostring(row.sub)), want)
  expect_eq(row.go and row.go(), ODD_CHILD, "a quién lleva la fila")
end, { state = "scan" })

test("entregar la misión quita el aviso del paso", function()
  local _, page = DiscoloredTrainRow("Alliance")
  QUESTS_DONE[QUEST_A] = true
  FireEvent("QUEST_TURNED_IN", QUEST_A, 0, 0)
  RunTimers()
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local warn = string.format(ES.L["Antes: misión «%s»"], "My First Real Potion")
  local seen = 0
  for _, l in ipairs(page.lines or {}) do
    if l.trainerLearn and DISCOLORED[l.learnID] then
      seen = seen + 1
      expect(not l.questFirst and not Plain(tostring(l.sub)):find(warn, 1, true), "tras entregar la misión, la fila sigue diciendo «%s»", Plain(tostring(l.sub)))
    end
  end
  expect(seen > 0, "tras entregar la misión no queda ninguna fila «Entrenar» de una Discolored: la prueba no prueba nada")
end, { state = "scan" })

test("la clave estable de la ruta cambia al desbloquear una receta con misión", function()
  FACTION = "Alliance"
  SKILLS[ES.Data.Alchemy.skillLine] = { 85, 150 }
  local before = ES:StableRouteKey("Alchemy", 85, 125, 150)
  QUESTS_DONE[QUEST_A] = true
  expect(ES:StableRouteKey("Alchemy", 85, 125, 150) ~= before, "la clave no cambia al hacer la misión")
end)

test("el icono de misión dice que también quita las recetas de instructor que piden una misión", function()
  SKILLS[ES.Data.Alchemy.skillLine] = { 85, 150 }
  OpenPage("Alchemy")
  local page = ProfessionPage("Alchemy")
  RunTimers()
  local b = expect(page.questButton, "la página de Alquimia no tiene icono de misión")
  local function Tip()
    ResetTooltip()
    b:GetScript("OnEnter")(b)
    return table.concat(TOOLTIP, "\n")
  end
  local on = ES.L["Las recetas de instructor que piden antes una misión se usan: el paso dice qué misión hacer."]
  expect(Tip():find(on, 1, true), "activado, el tooltip no dice «%s»", on)
  b:GetScript("OnClick")(b)
  RunTimers()
  local off = ES.L["Tampoco se usan las recetas de instructor que piden antes una misión que no has hecho."]
  expect(Tip():find(off, 1, true), "desactivado, el tooltip no dice «%s»", off)
end, { state = "scan" })

-- Spec route-row-actions: la fila de aprender dice que su X la quita (Discord: el
-- jugador buscaba cómo quitar la receta en las opciones)
test("la fila «Entrenar» dice en su tooltip que la X quita la receta", function()
  local row = DiscoloredTrainRow("Alliance")
  expect(row.onSkip, "la fila «Entrenar» no tiene X")
  local want = ES.L["X de la fila: quitar esta receta y que la ruta busque otra (se recupera con la fila de recetas quitadas)."]
  expect(RowTooltip(row):find(want, 1, true), "el tooltip de «%s» no dice «%s»", Plain(tostring(row.title)), want)
end, { state = "scan" })

-- Pergaminos de la AH en la Lista de compra (spec route-shopping-mode) ---------------
-- Con «ruta entera» la lista no llevaba los pergaminos: tras comprarlo todo, el asistente
-- volvía a mandarte a la AH a por cada uno. Para saber cuáles se compran en la AH hace
-- falta la fuente sin contar el que ya llevas (con él en la bolsa, best es "owned")
local RED_WOOL_BAG = 6688 -- Bolsa roja de lana: su pergamino lo vende un vendedor

test("con el pergamino en las bolsas, la receta sigue diciendo de dónde se compra", function()
  local r = expect(ES.Data.Tailoring.recipes[RED_WOOL_BAG], "falta la Bolsa roja de lana")
  expect(r.scroll, "la Bolsa roja de lana ya no es de pergamino: la prueba no prueba nada")
  local prices = ES.db.scans[ES:RealmKey()].items
  SetPrice(r.scroll, 1, 1) -- (más barato que en el vendedor: la mejor fuente es la AH)
  local src = expect(ES.Waypoints.RecipeSource(r, prices), "sin fuentes")
  expect_eq(src.best and src.best.kind, "ah", "mejor fuente sin el pergamino en las bolsas")
  expect_eq(src.buy and src.buy.kind, "ah", "de dónde se compra sin el pergamino en las bolsas")
  BAGS[r.scroll] = 1
  src = ES.Waypoints.RecipeSource(r, prices)
  expect_eq(src.best and src.best.kind, "owned", "mejor fuente con el pergamino en las bolsas")
  expect_eq(src.buy and src.buy.kind, "ah", "de dónde se compra con el pergamino en las bolsas")
end, { state = "scan" })

-- GitHub #14 y Discord (SeptilSyren, con la 0.73.1): «Get Pattern: Raptor Hide Harness»
-- mandaba a Androd Fadran (Alianza), que no la vende. En Forever no la vende nadie
-- (Wowhead Forever: la suelta Dragonmaw Centurion; en Classic, Tunkk, de la Horda). La fila,
-- su tooltip y su clic, en los dos bandos: a la AH, sin vendedor
test("Raptor Hide Harness: la fila de conseguirla no lleva a ningún vendedor", function()
  ES:SetLanguage("en")
  local HARNESS, TUNKK, ANDROD = 4096, 2819, 2816
  local r = ES.Data.Leatherworking.recipes[HARNESS]
  -- (en la AH, como en la captura: 19 a la venta; si no, no habría fila)
  ES.db.scans[ES:RealmKey()].items[r.scroll] = { listings = 19, quantity = 19, minUnit = 42299, avgUnit = 42299,
    median = 42299, ladder = { 42299 } }
  for _, side in ipairs({ "Alliance", "Horde" }) do
    FACTION = side
    local plan = PlanRoute("Leatherworking", 140, 170)
    local src = expect(ES.Planner.RecipeSource(plan.ctx, r), "%s: sin fuentes", side)
    local line = expect(ES.SourcedLearnLine(r, { id = HARNESS, recipe = r, from = 140, to = 170 }, "Leatherworking", plan),
      "%s: sin fila de conseguirla", side)
    local tip = table.concat(TooltipLines(line.tooltip, CreateFrame("Frame")), "\n")
    local npc = line.go and line.go()
    note("%s: vendedores {%s} · mejor %s · clic %s", side, table.concat(src.vendors, ", "), tostring(src.best and src.best.kind),
      tostring(npc))
    expect(not tip:find("Androd", 1, true) and not tip:find("Tunkk", 1, true), "%s: el tooltip nombra a un vendedor:\n    %s", side,
      (tip:gsub("\n", "\n    ")))
    expect(npc ~= ANDROD and npc ~= TUNKK, "%s: el clic lleva a un vendedor (%s)", side, tostring(npc))
    expect(#src.vendors == 0, "%s: vendedores {%s}", side, table.concat(src.vendors, ", "))
    expect_eq(src.best and src.best.kind, "ah", side .. ": mejor fuente")
  end
end, { state = "scan" })

-- Jugador, 2026-12-01: «a 121 me manda a aprender Azure Silk Hood a Georgio Bolero en
-- Ventormenta, y no la enseña hasta 125». La había visto en Georgio, y la fila Entrenar
-- llevaba «al instructor donde la viste»; Georgio es de Experto y no enseña nada sin ese
-- rango (se entrena a 125). Los de rango alto listan también las de nivel bajo (Timothy
-- Worthington, de Artesano, lista de 1 a 210): verla en uno no dice que el de su rango
-- no la tenga. La fila lleva al de su rango (Oficial), y se aprende a 120
local HOOD, VEST, GEORGIO, TIMOTHY, SELLANDUS = 8760, 2399, 1346, 11052, 5567

-- Solo Green Woolen Vest (da puntos hasta 120), la capucha y lo intermedio: la ruta
-- 115-140 hace chalecos hasta 120 y luego capuchas
local function HoodOnly()
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Tailoring = ES.db.prof.Tailoring or {}
  local excluded = {}
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if id ~= HOOD and id ~= VEST and not r.intermediate then excluded[id] = true end
  end
  ES.db.prof.Tailoring.excluded = excluded
end

local function HoodAt(plan)
  for _, st in ipairs(plan.steps) do
    if st.id == HOOD then return st.from end
  end
end

test("Azure Silk Hood vista en Georgio Bolero (Experto): la fila Entrenar lleva al de Oficial", function()
  local T = ES.Data.Tailoring
  ES.Planner.Annotate(T)
  local hood = T.recipes[HOOD]
  expect(hood and hood.train == 120 and not hood.tr, "Azure Silk Hood ya no es de 120 sin `tr`: revisar la prueba")
  ES.db.trainerFees = ES.db.trainerFees or {}
  ES.db.trainerMissing = {}
  local function Learn(to, cap) return ES.Planner.LearnSkill(hood, ES:PlanOptions("Tailoring", 121, to or 200, cap)) end
  -- Vista en Georgio o en Timothy (Artesano): se sigue aprendiendo a 120, del de Oficial
  for _, npc in ipairs({ GEORGIO, TIMOTHY }) do
    ES.db.trainerFees[HOOD] = { cost = 600, skill = 120, prof = "Tailoring", time = NOW, npc = npc }
    expect_eq(Learn(), 120, "vista en " .. npc)
    expect_eq(ES.Planner.SeenTrainer(hood), nil, "instructor donde la viste (" .. npc .. ")")
  end
  ES.db.trainerFees[HOOD].npc = SELLANDUS
  expect_eq(ES.Planner.SeenTrainer(hood), SELLANDUS, "vista en Sellandus (Oficial): se va a él")
  -- La fila de la ruta, al lado de Georgio en Ventormenta: a Sellandus, no a Georgio
  ES.db.trainerFees[HOOD].npc = GEORGIO
  HoodOnly()
  local page, plan = StartRoute("Tailoring", 115, 140)
  local at = HoodAt(plan)
  expect(at and at < 125, "la ruta 115-140 no usa Azure Silk Hood antes de 125 (a %s): la prueba no prueba nada", tostring(at))
  CreateVector2D = function(a, b) return { x = a, y = b } end
  C_Map = C_Map or {}
  C_Map.GetWorldPosFromMapPos = function(m, v)
    local wx, wy = m * 10 + v.x, v.y
    return 1, { GetXY = function() return wx, wy end }
  end
  UnitPosition = function() return 1453 * 10 + 0.5308, 0.8135, 0, 1 end -- (donde Georgio)
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local row
  for _, l in ipairs(page.lines or {}) do
    if l.trainerLearn and l.learnID == HOOD then row = l end
  end
  row = expect(row, "no hay fila «Entrenar Azure Silk Hood»")
  local to = expect(row.go and row.go(), "la fila «Entrenar» no lleva a ningún instructor")
  expect(to ~= GEORGIO, "la fila «Entrenar» lleva a Georgio Bolero, que no la enseña sin Experto")
  expect_eq(to, SELLANDUS, "instructor de la fila «Entrenar»")
end, { state = "scan" })

-- Si el de Oficial, con su lista entera, no la tiene (Forever la habría subido a
-- Experto), la fila lleva al de Experto y hace falta ese rango: a 125. La ruta empezada
-- que la aprendía antes se suelta y se calcula otra (antes: «El plan se queda en 120»)
test("Azure Silk Hood que el de Oficial no tiene: a 125, y la ruta empezada se suelta", function()
  local T = ES.Data.Tailoring
  ES.Planner.Annotate(T)
  local hood = T.recipes[HOOD]
  ES.db.trainerFees = ES.db.trainerFees or {}
  ES.db.trainerFees[HOOD] = nil
  ES.db.trainerMissing = {}
  HoodOnly()
  local _, plan = StartRoute("Tailoring", 115, 140)
  local at = HoodAt(plan)
  expect(plan.steps[1].id ~= HOOD and at and at < 125,
    "la ruta 115-140 no hace otra cosa y luego Azure Silk Hood antes de 125 (a %s): la prueba no prueba nada", tostring(at))
  -- Sellandus (Oficial) con su lista entera de 60 a 125, sin la capucha
  local services = {}
  for id, r in pairs(T.recipes) do
    if id ~= HOOD and r.fee and not r.scroll and r.train and r.train >= 60 and r.train <= 125 then
      services[#services + 1] = { name = r.nameEN or r.name, skill = r.train }
    end
  end
  table.sort(services, function(a, b) return a.name < b.name end)
  GetNumTrainerServices = function() return #services end
  GetTrainerServiceInfo = function(i) return services[i].name, "", "available" end
  GetTrainerServiceCost = function() return 100 end
  GetTrainerServiceSkillReq = function(i) return "Tailoring", services[i].skill, true end
  GetTrainerServiceSkillLine = function() return ES:ProfLabel("Tailoring") end
  GetTrainerServiceItemLink = function() return nil end
  GetTrainerServiceTypeFilter = function() return true end
  SetTrainerServiceTypeFilter = function() end
  local guid = UnitGUID
  UnitGUID = function(u) if u == "npc" then return "Creature-0-0-0-0-" .. SELLANDUS .. "-0000000000" end return guid(u) end
  FireEvent("TRAINER_SHOW")
  RunTimers()
  FireEvent("TRAINER_CLOSED")
  RunTimers()
  UnitGUID = guid
  expect_eq(ES.db.trainerMissing[HOOD], "rank", "Sellandus no la tiene")
  local function Learn(to, cap) return ES.Planner.LearnSkill(hood, ES:PlanOptions("Tailoring", 115, to or 200, cap)) end
  expect_eq(Learn(), 125, "sin Experto")
  expect_eq(Learn(150), nil, "con la ruta hasta 150 (no se entrena Experto)")
  expect_eq(Learn(200, 225), 120, "con Experto ya entrenado")
  -- Vista luego en Georgio: ahí sí se va (es del rango que pide)
  ES.db.trainerFees[HOOD] = { cost = 600, skill = 120, prof = "Tailoring", time = NOW, npc = GEORGIO }
  expect_eq(ES.Planner.SeenTrainer(hood), GEORGIO, "instructor donde la viste, con Experto pedido")
  expect(not ES:RouteLock("Tailoring"), "la ruta empezada sigue fijada con Azure Silk Hood antes de 125")
end, { state = "scan" })

-- Recetas de misión con precio ---------------------------------------------------------
-- Discord: la ruta de Peletería usaba Wild Leather Leggings «gratis» (de misión) entre 200 y
-- 250, y la misión y su cadena (Armor, Shoulders, Vest, Helmet) pedían objetos por casi 20
-- de oro (Turtle Scale, Nightscape, Thick Armor Kits, Wildvines) que la ruta no contaba
local WL_LEGGINGS, WL_LEGGINGS_Q = 10572, 2859 -- (la de la Horde: Jangdor Swiftstrider)
local WL_CHAIN = { 2854, 2855, 2856, 2857 }
local TURTLE_HELM, THICK_LEATHER, WILDVINE = 8191, 4304, 8153

local function QuestOption(src)
  for _, o in ipairs(src and src.options or {}) do if o.kind == "quest" then return o end end
end

local function WildLeatherPlan(scrollPrice)
  FACTION = "Horde"
  local r = expect(ES.Data.Leatherworking.recipes[WL_LEGGINGS], "falta Wild Leather Leggings")
  SetPrice(TURTLE_HELM, 5000)
  SetPrice(WILDVINE, 1000)
  SetPrice(THICK_LEATHER, 400)
  ES.db.scans[ES:RealmKey()].items[r.scroll] = nil
  if scrollPrice then SetPrice(r.scroll, scrollPrice, 1) end
  return PlanRoute("Leatherworking", 225, 260), r
end

test("receta de misión: cuesta lo que piden la misión y su cadena (Wild Leather Leggings)", function()
  local P = ES.Planner
  local plan, r = WildLeatherPlan()
  local src = expect(P.RecipeSource(plan.ctx, r), "Wild Leather Leggings sin fuentes")
  local o = expect(QuestOption(src), "Wild Leather Leggings sin misión para la Horde")
  expect_eq(o.quest.id, WL_LEGGINGS_Q, "misión que la da")
  -- Lo que pide: la misión (2 Turtle Scale Helms, 2 Wildvines...) y su cadena (10 Thick
  -- Leather de Wild Leather Armor, un Wildvine en cada una de las otras tres)
  local asks = {}
  for _, it in ipairs(o.items or {}) do asks[it.item] = (asks[it.item] or 0) + it.qty end
  expect_eq(asks[TURTLE_HELM], 2, "Turtle Scale Helms que pide la misión")
  expect_eq(asks[THICK_LEATHER], 10, "Thick Leather de Wild Leather Armor (su cadena)")
  expect_eq(asks[WILDVINE], 5, "Wildvines de toda la cadena")
  local sum = 0
  for _, it in ipairs(o.items) do sum = sum + (it.cost or 0) end
  expect(o.cost > 0, "la misión sale gratis")
  expect_near(o.cost, sum, 0.5, "coste de la misión = suma de lo que pide")
  expect(o.cost >= 4000, "10 Thick Leather (400c) y 5 Wildvines (1000c) cuestan al menos 4000c: sale %s", o.cost)
  expect_eq(src.best and src.best.kind, "quest", "mejor fuente sin el pergamino en la AH")
  local cost, kind = P.LearnCost(plan.ctx, r)
  expect_eq(kind, "quest", "de dónde se aprende")
  expect_near(cost, o.cost, 0.5, "lo que cuesta aprenderla en la ruta")
  -- Lo ya pagado por otro paso de la ruta (Vest, de la misma cadena) no se cuenta dos veces
  local paid = {}
  for _, q in ipairs(WL_CHAIN) do paid[q] = true end
  local onlyQuest, _, items = P.QuestCost(plan.ctx, o.quest, paid)
  expect_eq(#items, 3, "objetos de la misión sola (Helms, Bracers y Wildvines)")
  expect(onlyQuest < o.cost, "sin su cadena no sale más barata (%s y %s)", onlyQuest, o.cost)
  -- Con la cadena hecha, tampoco
  for _, q in ipairs(WL_CHAIN) do QUESTS_DONE[q] = true end
  expect_near((P.QuestCost(plan.ctx, o.quest)), onlyQuest, 0.5, "con la cadena hecha")
  -- Su fila: el tooltip dice qué pide y cuánto cuesta cada cosa
  local line = expect(ES.SourcedLearnLine(r, { id = WL_LEGGINGS, recipe = r, from = 225, to = 260, fee = o.cost },
    "Leatherworking", plan), "sin fila de conseguir la receta")
  local tip = table.concat(TooltipLines(line.tooltip, CreateFrame("Frame")), "\n")
  expect(tip:find(ES.L["Lo que piden ella y su cadena:"], 1, true), "el tooltip no lista lo que pide: %s", Plain(tip))
  expect(tip:find(ES:ItemName(TURTLE_HELM), 1, true), "el tooltip no nombra las Turtle Scale Helms: %s", Plain(tip))
  expect(not Plain(tostring(line.value)):find(Plain(ES.L["gratis|r"]), 1, true), "la fila sigue diciendo «gratis»")
end, { state = "scan" })

test("receta de misión: si el pergamino sale más barato en la AH que lo que pide la misión, se compra", function()
  local plan, r = WildLeatherPlan(100)
  local src = expect(ES.Planner.RecipeSource(plan.ctx, r), "Wild Leather Leggings sin fuentes")
  expect(QuestOption(src).cost > 100, "la misión cuesta menos que el pergamino a 100c")
  expect_eq(src.best and src.best.kind, "ah", "mejor fuente con el pergamino a 100c en la AH")
  expect_eq(select(2, ES.Planner.LearnCost(plan.ctx, r)), "ah", "de dónde se aprende en la ruta")
end, { state = "scan" })

-- Dos recetas de la ruta con la misma cadena: el segundo paso solo paga lo que falta, y su
-- tooltip tiene que decir lo mismo que la fila (antes listaba y sumaba la cadena entera)
test("receta de misión: con la cadena ya pagada por otro paso, el tooltip dice lo que paga la fila", function()
  local P = ES.Planner
  local plan, r = WildLeatherPlan()
  local o = expect(QuestOption(P.RecipeSource(plan.ctx, r)), "Wild Leather Leggings sin misión para la Horde")
  local paid = {}
  for _, q in ipairs(WL_CHAIN) do paid[q] = true end
  local fee, unpriced, items = P.QuestCost(plan.ctx, o.quest, paid)
  local st = { id = WL_LEGGINGS, recipe = r, from = 225, to = 260, fee = fee,
    questCost = { cost = fee, unpriced = unpriced or nil, items = items, quest = o.quest } }
  local line = expect(ES.SourcedLearnLine(r, st, "Leatherworking", plan), "sin fila de conseguir la receta")
  local tip = Plain(table.concat(TooltipLines(line.tooltip, CreateFrame("Frame")), "\n"))
  expect(tip:find(Plain(ES.Money(fee)), 1, true), "el tooltip no dice lo que paga el paso (%s): %s", Plain(ES.Money(fee)), tip)
  expect(not tip:find(Plain(ES.Money(o.cost)), 1, true), "el tooltip sigue con el coste de toda la cadena: %s", tip)
  expect(not tip:find(ES:ItemName(THICK_LEATHER), 1, true), "el tooltip lista el Thick Leather de Wild Leather Armor, ya pagado: %s", tip)
  expect(tip:find(ES:ItemName(TURTLE_HELM), 1, true), "el tooltip no nombra las Turtle Scale Helms: %s", tip)
end, { state = "scan" })

-- (el caso del informe, en la ruta: sin el arreglo, el paso sale gratis)
test("ruta: el paso de Wild Leather Leggings paga lo que piden la misión y su cadena", function()
  local plan = WildLeatherPlan()
  local step
  for _, st in ipairs(plan.steps) do
    if st.id == WL_LEGGINGS and st.learnSource then step = st end
  end
  step = expect(step, "la ruta 225-260 de la Horde ya no usa Wild Leather Leggings: la prueba no prueba nada")
  expect_eq(step.learnSource, "quest", "de dónde se aprende")
  note("Wild Leather Leggings: %s", step.fee)
  expect(step.fee >= 4000, "el paso cuesta %s: 10 Thick Leather (400c) y 5 Wildvines (1000c) ya son 4000c", step.fee)
end, { state = "scan" })

---------------------------------------------------------------------------
-- El instructor de la ruta, fijo desde que se empieza (openspec fewer-route-trips, D5)
---------------------------------------------------------------------------
local ORGRIMMAR_AH, ROGVAR_NPC, SHUROME_NPC = 8673, 1386, 259585
-- En Swamp of Sorrows, lejos de Stonard (más cerca de Rogvar que de Shurome, sin estar a su lado)
local function NearStonard() return MapToWorld(1435, 0.3, 0.3) end

-- Alquimia de 200 a 300 de la Horda, empezada junto a la AH de Orgrimmar (con el tope de
-- Experto: la fila de Artesano está por hacer). Devuelve la fila "Entrenar Artesano"
local function ArtisanRow()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(ORGRIMMAR_AH)
  ES.db.prof.Alchemy = ES.db.prof.Alchemy or {}
  SKILLS[ES.Data.Alchemy.skillLine] = { 200, 225 }
  OpenPage("Alchemy")
  local page = ProfessionPage("Alchemy")
  page.toBox._text = "300"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  ES:StartRoute(page)
  RunTimers()
  for _, l in ipairs(ES:RouteLines("Alchemy", { lean = true })) do
    if l.rankCap == 300 and l.go then return l end
  end
  expect(false, "sin fila de Artesano en la ruta de Alquimia 200-300")
end

test("instructor de la ruta: moverse después de empezar no cambia la fila Entrenar", function()
  local row = ArtisanRow()
  -- Mirar la fila (su tooltip) no la fija
  SIM_POS = NpcWorld(ROGVAR_NPC)
  expect_eq(row.go(true), ROGVAR_NPC, "mirando junto a Rogvar")
  SIM_POS = NpcWorld(ORGRIMMAR_AH)
  local first = row.go()
  expect(first, "sin instructor de Artesano")
  expect(ES:RouteLock("Alchemy").trainers, "la ruta no guardó el instructor")
  expect_eq(first, SHUROME_NPC, "Artesano desde Orgrimmar")
  -- En Swamp of Sorrows, más cerca de Rogvar: antes, la fila cambiaba al más cercano a ti
  SIM_POS = NearStonard()
  expect(ES.Waypoints.DistanceTo(ROGVAR_NPC) < ES.Waypoints.DistanceTo(SHUROME_NPC), "la prueba quiere a Rogvar más cerca")
  expect_eq(row.go(), first, "instructor tras moverte a Swamp of Sorrows")
  local again
  for _, l in ipairs(ES:RouteLines("Alchemy", { lean = true })) do if l.rankCap == 300 then again = l end end
  expect_eq(again.go(), first, "instructor de la fila rehecha")
  -- Ya junto a otro que lo enseña: ese (estás allí)
  SIM_POS = NpcWorld(ROGVAR_NPC)
  expect_eq(row.go(), ROGVAR_NPC, "junto a Rogvar")
  SIM_POS = NpcWorld(ORGRIMMAR_AH)
  expect_eq(row.go(), ROGVAR_NPC, "y se queda con él")
end, { boot = false })

test("instructor de la ruta: una ruta de antes, sin guardados, se rellena sin rehacerse", function()
  local row = ArtisanRow()
  local lock = ES:RouteLock("Alchemy")
  local plan = ES:LockedPlan("Alchemy")
  lock.trainers = nil
  local pick = row.go()
  expect(pick and lock.trainers and next(lock.trainers), "no se guardó el instructor")
  expect(ES:LockedPlan("Alchemy") == plan, "la ruta se rehizo")
  SIM_POS = NearStonard()
  expect_eq(row.go(), pick, "instructor tras moverte")
end, { boot = false })

test("instructor de la ruta: el guardado del otro bando se cambia", function()
  local row = ArtisanRow()
  local lock = ES:RouteLock("Alchemy")
  local alliance -- un instructor de Artesano de Alquimia de la Alianza
  for _, id in ipairs(ES.Waypoints.Trainers("Alchemy", 300)) do
    local npc = ES.Waypoints.NPC(id)
    if npc and npc.side == "A" then alliance = id end
  end
  expect(alliance, "sin instructor de Artesano de la Alianza en los datos")
  row.go() -- (la fila toca: se fija)
  for k in pairs(lock.trainers) do lock.trainers[k] = alliance end
  local pick = row.go()
  expect(pick and pick ~= alliance, "sigue llevando al de la Alianza")
  expect_eq(ES.Waypoints.NPC(pick).side ~= "A", true, "el nuevo es de la Horda o neutral")
  local saved
  for _, v in pairs(lock.trainers) do if v == pick then saved = true end end
  expect(saved, "no se guardó el nuevo")
end, { boot = false })

-- Auditoría: la herramienta que fabrica la ruta (la Runed Truesilver Rod de Encantamiento
-- desde 200) pasa a "Fabrica 1×" y para el paso que la necesita; con su receta de
-- instructor hay antes una fila de aprenderla. Si la receta fuera de un vendedor, un
-- pergamino o un botín, no había fila de conseguirla y el paso se quedaba atascado en
-- fabricar algo que no sabes: entonces la fila solo lo dice, como antes
test("herramienta cuya receta no es de instructor: no atasca el paso", function()
  StartRoute("Enchanting", 200, 300)
  local function Rows() return ES:RouteLines("Enchanting", { buy = true, lean = true }) end
  local row
  -- (la fila pasa a fabricarla cuando la ruta llega a la herramienta sin tenerla)
  local skill = SKILLS[ES.Data.Enchanting.skillLine]
  for level = 200, 260 do
    skill[1] = level
    for _, l in ipairs(Rows()) do if l.toolCraft then row = l end end
    if row then note("a %d: %s", level, TripPlain and TripPlain(row.title) or tostring(row.title)) break end
  end
  expect(row, "la ruta de Encantamiento 200-300 no fabrica ninguna herramienta: la prueba no prueba nada")
  if not row then return end
  local tool = row.toolCraft
  expect(not ES:IsRecipeKnown(tool.id), "la receta de la herramienta ya se sabe: la prueba no prueba nada")
  local learnCost = ES.Planner.LearnCost
  ES.Planner.LearnCost = function(ctx, r, ...)
    if r == tool.recipe then return 500, "vendor" end
    return learnCost(ctx, r, ...)
  end
  local ok, lines = pcall(Rows)
  ES.Planner.LearnCost = learnCost
  expect(ok, "las filas dan error: %s", tostring(lines))
  if not ok then return end
  for _, l in ipairs(lines) do
    expect(not l.toolCraft, "con la receta de vendedor y sin saberla, «%s» pide fabricarla", TripPlain and TripPlain(l.title) or tostring(l.title))
  end
end, { state = "scan" })

-- Cantidades de un material, iguales en todas las vistas -----------------------------
-- CurseForge (Herrería 250-300 con Minería y barras en la bolsa): los pasos sumaban 308
-- Mithril Bar, la fila «Fabrica 5× Mithril Bar» decía 299 en total, Materiales «Mithril
-- Ore 5/7» sin mineral y «Mithril Bar 294/350». Lo mismo con el Thorium (800, 784, 715)

-- Herrería 250-300 con la ruta del jugador (Dazzling Mithril Rapier, Ornate Thorium
-- Handaxe, Thorium Leggings: se quitan las demás recetas con la ✕), Minería para fundir,
-- «usar lo de las bolsas» y 294 Mithril Bar y 97 Thorium Bar en las bolsas
local BARS = { mithril = 3860, mithrilOre = 3858, thorium = 12359, thoriumOre = 10620 }
local function SmithBars(byPhase)
  BAGS[BARS.mithril], BAGS[BARS.thorium] = 294, 97
  SKILLS[186] = { 250, 300 } -- Minería
  KNOWN_SPELLS[10097], KNOWN_SPELLS[16153] = true, true -- Smelt Mithril, Smelt Thorium
  if ES.CheckLearned then ES.CheckLearned() end
  SKILLS[ES.Data.Blacksmithing.skillLine] = { 250, 300 }
  ES.db.prof.Blacksmithing = ES.db.prof.Blacksmithing or {}
  local set = ES.db.prof.Blacksmithing
  set.byPhase, set.useBags, set.excluded = byPhase, true, {}
  local want = { [10005] = true, [10013] = true, [16969] = true, [16662] = true }
  for id in pairs(want) do KNOWN_SPELLS[id] = true end
  for _ = 1, 30 do
    local again = false
    for _, st in ipairs(PlanRoute("Blacksmithing", 250, 300).steps) do
      if not want[st.id] then set.excluded[st.id], again = true, true end
    end
    if not again then break end
  end
  OpenPage("Blacksmithing")
  local page = ProfessionPage("Blacksmithing")
  page.toBox._text = "300"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  local plan = page.plan
  local crafted = {}
  for _, c in ipairs(plan.crafted or {}) do crafted[c.itemID] = c end
  expect(crafted[BARS.mithril] and crafted[BARS.thorium], "la ruta no funde Mithril ni Thorium: la prueba no prueba nada")
  return page, plan
end

-- Lo que dicen los pasos de un material: la suma de "Materiales de este paso"
local function StepsSay(plan, itemID)
  local n = 0
  for _, st in ipairs(plan.steps) do
    for _, rg in ipairs(st.reagents or {}) do
      if rg.item == itemID then n = n + math.ceil(rg.qty - 0.001) end
    end
  end
  return n
end

test("intermedio: la fila «Fabrica» dice en total lo que suman los pasos", function()
  local page, plan = SmithBars(false)
  ES:SelectProfessionView(page, "route")
  RunTimers()
  for _, id in ipairs({ BARS.mithril, BARS.thorium }) do
    local row
    for _, l in ipairs(page.lines or {}) do
      if l.item == id and l.stepRecipe then row = l end
    end
    expect(row, "no hay fila «Fabrica» de %d", id)
    if row then
      local total = tonumber(Plain(tostring(row.sub)):match("(%d+) "))
      expect_eq(total, StepsSay(plan, id), "total de la fila de " .. id .. " frente a la suma de los pasos")
      expect_eq(tonumber(Plain(tostring(row.title)):match("(%d+)×")), StepsSay(plan, id) - BAGS[id], "fabricaciones de " .. id)
    end
  end
end, { state = "scan" })

for _, mode in ipairs({ { "por tramos", nil }, { "ruta entera", false } }) do
  test("intermedio con barras en la bolsa (" .. mode[1] .. "): el mineral es solo el mineral y el margen va en él", function()
    local _, plan = SmithBars(mode[2])
    local buy = ES.RouteBuy(plan, "Blacksmithing", 250, { preview = true })
    -- Sin mineral en las bolsas: las barras no cuentan también como mineral
    expect_eq(buy.Have(BARS.mithrilOre), 0, "Mithril Ore que tienes (sin mineral, con 294 barras)")
    expect_eq(buy.Have(BARS.thoriumOre), 0, "Thorium Ore que tienes (sin mineral, con 97 barras)")
    -- De las barras, solo las tuyas: el margen no pide barras que la ruta no fabrica
    expect_eq(buy.need[BARS.mithril], 294, "Mithril Bar que pide")
    -- Y el mineral da para lo que suman los pasos (sin el margen, lo que dice "para los pasos")
    expect_eq(buy.base[BARS.mithrilOre], StepsSay(plan, BARS.mithril) - 294, "Mithril Ore para los pasos")
    expect(buy.need[BARS.mithrilOre] >= buy.base[BARS.mithrilOre], "el mineral con margen (%s) es menos que sin él (%s)",
      tostring(buy.need[BARS.mithrilOre]), tostring(buy.base[BARS.mithrilOre]))
    if mode[2] == false then
      expect_eq(buy.need[BARS.thorium], 97, "Thorium Bar que pide")
      expect_eq(buy.base[BARS.thoriumOre], StepsSay(plan, BARS.thorium) - 97, "Thorium Ore para los pasos")
    end
  end, { state = "scan" })
end

test("Materiales: cada fila de compra dice una sola cuenta (lo que compras es lo que falta)", function()
  local page = SmithBars(false)
  ES:SelectProfessionView(page, "shop")
  RunTimers()
  local rows = 0
  for _, l in ipairs(page.lines or {}) do
    local sub = l.sub and Plain(tostring(l.sub)) or ""
    local have, need = sub:match("^(%d+)/(%d+)", (sub:find("%d")))
    local buyN = l.level and tostring(l.level):match("^×(%d+)$")
    if have and buyN and not l.section then
      rows = rows + 1
      local missing = math.max(0, tonumber(need) - tonumber(have))
      if missing > 0 then
        expect_eq(tonumber(buyN), missing, "fila " .. Plain(tostring(l.title)) .. ": ×N frente a lo que falta (" .. sub .. ")")
      end
      -- Una herramienta, una vez: no lleva margen
      if l.item == 5956 then expect_eq(tonumber(need), 1, "Blacksmith Hammer que pide") end
    end
  end
  expect(rows > 3, "solo %d filas con cuenta en Materiales", rows)
end, { state = "scan" })

-- Un material intermedio que pide estación no se fabrica: se compra. Cured Rugged Hide
-- (Tanning Rack) para Peletería, y Viridian Dye (Fermenter) para un sastre que también
-- es alquimista y la sabe (Mooncloth Reagent Bag pide 10 por bolsa)
test("un material que pide estación no se fabrica en la ruta: se compra", function()
  local HIDE, RUGGED, SALT = 15407, 8171, 15409
  local DYE, VINE, VIAL, VIRIDIAN = 249431, 249274, 8925, 1249632
  -- Fabricarlos sale mucho más barato que comprarlos
  SetPrice(HIDE, 50000)
  SetPrice(RUGGED, 100)
  SetPrice(SALT, 100)
  SetPrice(DYE, 50000)
  SetPrice(VINE, 100)
  SetPrice(VIAL, 100)
  -- (sastre de 250 que también es alquimista)
  SKILLS[ES.Data.Tailoring.skillLine] = { 250, 300 }
  SKILLS[ES.Data.Alchemy.skillLine] = { 250, 300 }
  Know({ 19047, VIRIDIAN })
  local function Crafts(prof, item)
    local actions = AcquireActions(prof, item, 10, 250, 300)
    return Find(actions, "craft", item) ~= nil
  end
  local function Without(id, focus, f)
    ES.Data.StationRecipes[id] = nil
    ES.foreignCache = {}
    local ok, v = pcall(f)
    ES.Data.StationRecipes[id] = focus
    ES.foreignCache = {}
    if not ok then error(v, 0) end
    return v
  end
  expect(Without(19047, 2249, function() return Crafts("Leatherworking", HIDE) end),
    "sin la estación, Peletería no fabrica Cured Rugged Hide: la prueba no prueba nada")
  expect(not Crafts("Leatherworking", HIDE), "Peletería fabrica Cured Rugged Hide, que pide el Tanning Rack")
  expect(Without(VIRIDIAN, 2248, function() return Crafts("Tailoring", DYE) end),
    "sin la estación, el sastre alquimista no fabrica Viridian Dye: la prueba no prueba nada")
  expect(not Crafts("Tailoring", DYE), "el sastre alquimista fabrica Viridian Dye, que pide el Fermenter")
end, { state = "scan" })

-- Bruno (captura de Herrería sin aprender): «Level 1 (not learned)» empujaba la casilla
-- del objetivo debajo de los iconos de filtro. Sin la profesión, «No la tienes» en lugar
-- del nivel (más corto que «Nivel 1»... + «(no la tienes)»)
test("profesión sin aprender: la cabecera dice «No la tienes» en lugar del nivel, sin alargarse", function()
  SKILLS[ES.Data.Blacksmithing.skillLine] = nil
  OpenPage("Blacksmithing")
  local page = expect(ProfessionPage("Blacksmithing"), "falta la página de Herrería")
  ES:DetectSkill(page)
  local text = tostring(page.levelText:GetText())
  local want = string.format(ES.L["%sNo la tienes|r   %sObjetivo:|r"], "", "")
  expect(text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == want:gsub("|r", ""), "la cabecera dice «%s»", text)
  local learned = string.format(ES.L["Nivel %s%d|r%s   %sObjetivo:|r"], "", 1, "", ""):gsub("|r", "")
  expect(#text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") <= #learned + 6, "sin la profesión la cabecera es más larga que con ella: «%s»", text)
end)

-- openspec restore-excluded-refresh: al recuperar las recetas quitadas (fila de arriba de
-- la Ruta), la búsqueda parte de la ruta de antes de quitarlas. Partía de la ruta sin la
-- receta y, como se queda con la que ya tenías salvo que haya otra claramente mejor, la
-- ruta no cambiaba (Bruno: «lo recupero con la fila de deshacer y la ruta no se refresca»)
test("recuperar recetas quitadas: la ruta se rehace desde la de antes de quitarlas", function()
  Boot("scan")
  SKILLS[ES.Data.Tailoring.skillLine] = { 150, 300 }
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  page.toBox._text = "225"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  local first = page.plan.steps[1].id
  -- La ✕ del primer paso
  local skip
  for _, l in ipairs(page.lines) do if l.onSkip and l.stepRecipe == first then skip = l end end
  expect(skip, "el primer paso no tiene la X de quitar")
  skip.onSkip()
  RunTimers()
  expect(page.plan.steps[1].id ~= first, "la receta quitada sigue de primer paso")
  -- La fila de recuperarlas: lo que recibe la búsqueda
  local restore
  for _, l in ipairs(page.lines) do if l.excludedRow then restore = l end end
  expect(restore, "falta la fila de recetas quitadas")
  local hint
  local orig = ES.PlanOptions
  ES.PlanOptions = function(self, ...)
    local o = orig(self, ...)
    hint = hint or o.hint or false
    return o
  end
  ES:InvalidatePlan("Tailoring") -- (como en el juego, sin la ruta de antes en la caché)
  restore.onClick()
  RunTimers()
  ES.PlanOptions = orig
  local used = false
  for _, id in pairs(hint and hint.choice or {}) do if id == first then used = true end end
  expect(hint == false or used, "la búsqueda parte de la ruta sin la receta recuperada")
  expect_eq(page.plan.steps[1].id, first, "primer paso tras recuperarla")
end, { boot = false })

-- Reporte de Discord (0.80.0, Peletería en 225): quitando recetas con la ✕ una y otra vez
-- la ruta se quedó vacía, decía «especialización que no tienes» y no había forma de
-- volver: la fila de recetas quitadas solo salía con pasos. Ahora sale con la ruta vacía y
-- el aviso dice que es por lo quitado
test("ruta vacía por quitar recetas con la X: dice por qué y deja recuperarlas", function()
  Boot("scan")
  SKILLS[ES.Data.Tailoring.skillLine] = { 150, 300 }
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  page.toBox._text = "225"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  expect(#page.plan.steps > 0, "sin quitar nada la ruta de prueba ya está vacía")
  -- Quitar todas las que dan puntos a 150 (lo que hizo el jugador, ✕ a ✕)
  local settings = ES.db.prof.Tailoring
  settings.excluded = {}
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.t and r.t[4] > 150 and (r.train or r.t[1] or 1) <= 150 then settings.excluded[id] = true end
  end
  ES:StopRoute("Tailoring")
  ES:CalculatePlan(page)
  RunTimers()
  expect_eq(#page.plan.steps, 0, "pasos con todo quitado")
  local status = Plain(page.status:GetText())
  local want = Plain(ES.L["quitaste de la ruta lo que sigue (pulsa la fila de abajo para recuperarlo): %s"]):gsub("%%s.*", "")
  expect(status:find(want, 1, true), "el aviso no dice que es por lo quitado: %s", status)
  local restore
  for _, l in ipairs(page.lines or {}) do if l.excludedRow then restore = l end end
  expect(restore, "con la ruta vacía no está la fila para recuperar las recetas quitadas")
  restore.onClick()
  RunTimers()
  expect(settings.excluded == nil, "las recetas siguen quitadas tras pulsar la fila")
  expect(#page.plan.steps > 0, "tras recuperarlas la ruta sigue vacía")
end, { boot = false })

-- openspec row-text-cuts y buy-made-hint: la fila «Fabrica N× Bolt» dice cuántas y lo que
-- tienes, sin el porqué ni el margen (al tooltip; se cortaba: «no materials: keep going
-- with the step, they're bought with the next batch · 208 in total (48 extra) · you have
-- 32 · |…»). Y la X de la fila dice que es comprarlo hecho y cuánto más caro sale
test("fila de fabricar un intermedio: corta, y la X dice comprarlo hecho y cuánto más caro", function()
  Boot("scan")
  local page = StartRoute("Tailoring", 120, 150)
  local plan = LearnRouteRecipes("Tailoring")
  ES:SelectProfessionView(page, "route")
  RunTimers()
  local c = expect(plan.crafted[1], "la ruta de prueba no fabrica intermedios")
  BAGS[c.itemID] = 3
  ES:RenderPlan(page)
  local row
  for _, l in ipairs(page.lines) do if l.item == c.itemID and l.stepRecipe then row = l end end
  expect(row, "no hay fila de fabricar el intermedio")
  local sub = Plain(row.sub)
  note("%s · %s", Plain(row.title), sub)
  local letters = #(sub:gsub("|T.-|t", "--"):gsub("[\128-\191]", ""))
  expect(letters <= 60, "la fila sigue larga (%d letras): %s", letters, sub)
  expect(sub:find(string.format(ES.L["%d en total · tienes %d"], c.quantity or 0, 3), 1, true) or sub:find(ES.L["tienes"] or "tienes", 1, true),
    "la fila no dice lo que tienes: %s", sub)
  expect(not sub:find("pasos siguientes", 1, true) and not sub:find("margen", 1, true), "la fila sigue con el porqué o el margen: %s", sub)
  -- La X: comprarlo hecho, con lo que cuesta de más
  if row.onSkip then
    expect_eq(row.skipTitle, ES.L["Comprarlo hecho"], "título de la X")
    expect(row.extraBuy ~= nil, "la X no sabe cuánto más caro sale comprarlo hecho")
    note("comprarlo hecho: ~%s más", ES.Money(row.extraBuy or 0))
    ResetTooltip()
    row.tooltip(CreateFrame("Frame"))
    local tip = Plain(table.concat(TOOLTIP, "\n"))
    expect(tip:find(Plain(ES.L["%s a la derecha: comprarlo hecho, ~%s más caro."]):match("^%%s (.-),"), 1, true)
      or tip:find(Plain(ES.L["%s a la derecha: comprarlo hecho en vez de fabricarlo."]):match("^%%s (.-) en"), 1, true),
      "el tooltip de la fila no dice qué hace la X:\n    %s", tip)
  end
end, { boot = false })

-- openspec route-overbuy-rollback (deshace green-risk-net de la 0.79.0): en verde, cada
-- fabricación de más por mala suerte cuenta sus materiales, como en la 0.78.0. Con el
-- coste neto las rutas se llenaban de verdes para vender lo fabricado y sobraba de todo
-- (un jugador desinstaló). Solo lo que la ruta gasta después (reused: Bolt of Mageweave)
-- cuenta a su neto, para que no se deje para cuando ya está en gris
test("recargo de mala suerte en verde: los materiales, como en la 0.78.0; lo reutilizado, a su neto", function()
  local P = ES.Planner
  local cost, value, crafts = 30000, 18900, 1 -- (3g de materiales, 1g 89s al vendedor)
  expect_eq(P.RiskUnit(cost, value, crafts, {}), cost, "Wizardweave Robe: sus materiales, no el neto")
  expect_eq(P.RiskUnit(cost, value, crafts, { noGreen = true }), cost, "sin verdes: los materiales")
  expect_eq(P.RiskUnit(500, 450, 1, {}), 500, "receta barata")
  expect_eq(P.RiskUnit(cost, 25000, 2, {}, true), 2500, "reutilizada después: lo que vale de menos, por fabricación")
  expect_eq(P.RiskUnit(cost, cost, 1, {}, true), 0, "reutilizada y vale lo mismo: nada")
end, { boot = false })

-- openspec route-overbuy-rollback: deshacer green-risk-net no toca lo demás de la 0.79.0.
-- Working Overtime (GitHub, joshdurham) multiplica la probabilidad de subir punto en
-- amarillo y verde, y con él la ruta pide menos fabricaciones
test("Working Overtime: multiplica la probabilidad en amarillo y verde y la ruta pide menos fabricaciones", function()
  local P = ES.Planner
  local keep = P.SKILL_BONUS
  local t = { 1, 100, 110, 120 }
  P.SKILL_BONUS = 0
  local p0 = P.Chance(t, 115)
  P.SKILL_BONUS = 0.20
  expect_eq(P.Chance(t, 50), 1, "naranja: el 100%")
  expect(math.abs(P.Chance(t, 115) - p0 * 1.2) < 1e-9, "verde: ×1,2 (%.3f frente a %.3f)", P.Chance(t, 115), p0)
  expect_eq(P.Chance(t, 120), 0, "gris: nada")
  local opts = ES:PlanOptions("Tailoring", 1, 300, nil)
  opts.hint = nil
  local with = P:Plan(ES.Data.Tailoring, opts)
  P.SKILL_BONUS = 0
  local o2 = ES:PlanOptions("Tailoring", 1, 300, nil)
  o2.hint = nil
  local without = P:Plan(ES.Data.Tailoring, o2)
  P.SKILL_BONUS = keep
  note("Sastrería 1-300: %d fabricaciones sin Working Overtime, %d con 5/5", P.TotalCrafts(without), P.TotalCrafts(with))
  expect(P.TotalCrafts(with) < P.TotalCrafts(without), "con Working Overtime %d fabricaciones, sin él %d",
    P.TotalCrafts(with), P.TotalCrafts(without))
end)

-- openspec route-overbuy-rollback: con materiales baratos frente al vendedor (todo el
-- escaneo ×0,6), la 0.80.4 casi doblaba Herrería 1-300 (318g → 730g, de 19 a 73 puntos en
-- verde) y Peletería (213g → 451g) por fabricar para vender. Con los precios de las
-- pruebas, todo a ×0,6: la ruta de Peletería no compra más de un 80% de los materiales
-- que con los precios de siempre (la misma ruta, un 60%; la 0.80.4, un 86%) ni hace más
-- de un 35% más de fabricaciones (la 0.80.4: de 333 a 485)
test("rutas 1-300 con materiales baratos: no se llenan de verdes para vender lo fabricado", function()
  local P = ES.Planner
  for _, prof in ipairs({ "Blacksmithing", "Leatherworking" }) do
    local opts = ES:PlanOptions(prof, 1, 300, nil)
    opts.hint = nil
    local base = P:Plan(ES.Data[prof], opts)
    local scan = ES:CurrentScan()
    local cheap = {}
    for id, e in pairs(scan and scan.items or {}) do
      local c = {}
      for k, v in pairs(e) do c[k] = v end
      local function S(v) return v and math.max(1, math.floor(v * 0.6 + 0.5)) or nil end
      c.minUnit, c.avgUnit, c.median = S(e.minUnit), S(e.avgUnit), S(e.median)
      if e.ladder then
        c.ladder = {}
        for i, v in ipairs(e.ladder) do c.ladder[i] = (i % 2 == 1) and S(v) or v end
      end
      cheap[id] = c
    end
    local o2 = ES:PlanOptions(prof, 1, 300, nil)
    o2.hint, o2.prices, o2.pricesTime = nil, cheap, scan and scan.time
    local p = P:Plan(ES.Data[prof], o2)
    local ratio = p.reagentCost / math.max(1, base.reagentCost)
    local cb, cc = P.TotalCrafts(base), P.TotalCrafts(p)
    note("%s, todo a ×0,6: materiales %.2fg a %.2fg (%.0f%%), fabricaciones %d a %d, verdes %d a %d", prof,
      base.reagentCost / 10000, p.reagentCost / 10000, ratio * 100, cb, cc, P.GreenPoints(base), P.GreenPoints(p))
    expect(ratio <= 0.80, "%s: con materiales un 40%% más baratos la ruta compra un %.0f%% de lo de siempre", prof, ratio * 100)
    expect(cc <= cb * 1.35, "%s: con materiales baratos %d fabricaciones frente a %d", prof, cc, cb)
  end
end)

-- Discord (JoyToxin, 13 dic 2026): «It keeps telling me to journey to Khole Jinglepocket».
-- Khole (Smokywood Pastures, Stormwind) solo está durante el Festival de Invierno (en
-- Forever, del 15 de diciembre al 2 de enero) y vende Recipe: Gingerbread Cookie. Fuera
-- de la fiesta la ruta de Cocina mandaba a comprarla a un vendedor que no está
local GINGERBREAD, KHOLE = 21143, 13435

local function UsesGingerbread(plan)
  for _, s in ipairs(plan.steps) do if s.id == GINGERBREAD then return true end end
end

local function CalendarDay(month, day)
  C_DateAndTime = { GetCurrentCalendarTime = function() return { year = 2026, month = month, monthDay = day } end }
end

test("Festival de Invierno: fuera de la fiesta la ruta no manda a Khole Jinglepocket", function()
  local WP = ES.Waypoints
  local r = expect(ES.Data.Cooking.recipes[GINGERBREAD], "falta Gingerbread Cookie en los datos")
  SetPrice(17194, 1) -- Holiday Spices
  SetPrice(6889, 1)  -- Small Egg
  local prices = ES.db.scans[ES:RealmKey()].items
  -- En la fiesta, la receta se compra a Khole y la ruta la usa (la prueba mira algo)
  CalendarDay(12, 20)
  local src = WP.RecipeSource(r, prices)
  local sellers = table.concat(src.vendors, ",")
  expect(sellers:find(tostring(KHOLE), 1, true), "en la fiesta, Khole no vende Recipe: Gingerbread Cookie (%s)", sellers)
  expect(UsesGingerbread(PlanRoute("Cooking", 1, 60)), "en la fiesta y con todo barato, la ruta de Cocina 1-60 no usa Gingerbread Cookie: la prueba no prueba nada")
  -- Antes del 15 de diciembre (el aviso) y después del 2 de enero, no está
  for _, d in ipairs({ { 12, 13 }, { 1, 3 }, { 7, 1 } }) do
    CalendarDay(d[1], d[2])
    src = WP.RecipeSource(r, prices)
    expect(not src.vendors[1], "el %d/%d la receta aún tiene vendedores: %s", d[2], d[1], table.concat(src.vendors, ","))
    expect(not UsesGingerbread(PlanRoute("Cooking", 1, 60)), "el %d/%d la ruta de Cocina usa Gingerbread Cookie (Khole no está)", d[2], d[1])
    expect(not WP.Nearest({ KHOLE }), "el %d/%d Khole sale como destino", d[2], d[1])
  end
  -- El 2 de enero aún está
  CalendarDay(1, 2)
  expect(WP.RecipeSource(r, prices).vendors[1], "el 2 de enero la receta ya no tiene vendedores")
end, { state = "scan" })

-- openspec route-intermediate-points. Sastrería en Forever con la seda barata frente al
-- Mageweave (la captura del jugador: 143-170 Azure Silk Cloak y a 170 «Craft 89× Bolt of
-- Mageweave»): los bolts que piden las Black Mageweave Leggings se fabricaban en gris a
-- 170, cuando a 143-150 aún daban puntos. El recargo de mala suerte en verde contaba cada
-- bolt de más como perdido, y la ruta los necesita todos después
test("Sastrería: los Bolt of Mageweave que pide la ruta dan sus puntos antes de 150", function()
  SetPrice(4338, 388) -- Mageweave Cloth
  SetPrice(4339, 2049) -- Bolt of Mageweave
  SetPrice(4306, 220) -- Silk Cloth
  SetPrice(4305, 900) -- Bolt of Silk Cloth
  ES.Earn:Clear()
  local plan = PlanRoute("Tailoring", 143, 225)
  local R = ES.Data.Tailoring.recipes
  local steps = {}
  for _, st in ipairs(plan.steps) do steps[#steps + 1] = string.format("%d-%d %s", st.from, st.to, R[st.id].nameEN or R[st.id].name) end
  note("%s", table.concat(steps, " · "))
  local bolt
  for _, st in ipairs(plan.steps) do if st.id == 3865 then bolt = st end end
  local later = 0
  for _, c in ipairs(plan.crafted or {}) do if c.itemID == 4339 then later = ES.Planner.CraftedTotal(c) end end
  expect(later > 0, "la ruta ya no fabrica Bolt of Mageweave: la prueba no prueba nada")
  bolt = expect(bolt, "sin paso de Bolt of Mageweave y fabrica %d luego, en gris", later)
  expect(bolt.to >= 150, "el paso de Bolt of Mageweave acaba a %d (gris a 150)", bolt.to)
  local missed = MissedIntermediatePoints("Tailoring", plan, 143, 225)
  for _, m in ipairs(missed) do note("%s: %d puntos perdidos", m.name, m.points) end
  expect_eq(#missed, 0, "intermedios con puntos perdidos")
end, { state = "scan" })

-- Venenos (pícaro): sin rangos; el tope es el nivel del personaje x 5 y cada receta del
-- instructor pide un nivel (Data/Poisons.lua, lvl). La ruta no pasa del tope de tu nivel
-- ni usa recetas que piden más nivel del que tienes: si no, mandaba hacer lo que no se puede
local function RogueAt(level)
  CLASS = "ROGUE"
  UnitLevel = function() return level end
  Boot("scan")
end

test("Venenos: solo la tiene el pícaro", function()
  local function Has()
    for _, p in ipairs(ES.PROFESSIONS) do if p.key == "Poisons" then return true end end
    return false
  end
  expect_eq(CLASS, "WARRIOR", "clase de las pruebas")
  Boot("scan")
  expect(not Has(), "un guerrero tiene Venenos entre sus profesiones")
  -- (en el mismo arranque de Lua: la lista se rehace con la clase nueva)
  RogueAt(60)
  expect(Has(), "el pícaro no tiene Venenos entre sus profesiones")
  expect(next(ES.Data.Poisons.recipes), "el pícaro tiene Venenos sin recetas")
end, { boot = false })

test("Venenos: a nivel 30 la ruta se para en 150 y no usa recetas de más nivel", function()
  RogueAt(30)
  SKILLS[40] = { 1, 150 }
  local plan = PlanRoute("Poisons", 1, 300)
  expect(plan and #plan.steps > 0, "sin ruta de Venenos a nivel 30")
  expect(plan.reached <= 150, "a nivel 30 (tope 150) la ruta llega a %s", tostring(plan.reached))
  local recipes = ES.Data.Poisons.recipes
  for _, s in ipairs(plan.steps) do
    local r = recipes[s.id]
    expect(not (r.lvl and r.lvl > 30), "a nivel 30 la ruta usa %s, que pide nivel %s", r.name, tostring(r.lvl))
  end
  -- Wound Poison pide nivel 32: a 30 no se aprende; a 32, sí
  local wound = recipes[13220]
  ES.Planner.Annotate(ES.Data.Poisons)
  expect(ES.Planner.LearnSkill(wound, ES:PlanOptions("Poisons", 1, 300)) == nil, "a nivel 30 se puede aprender Wound Poison (nivel 32)")
  UnitLevel = function() return 32 end
  expect_eq(ES.Planner.LearnSkill(wound, ES:PlanOptions("Poisons", 1, 300)), wound.train, "a nivel 32, Wound Poison")
end, { boot = false })

test("Venenos: la Ruta dice que se para por el nivel", function()
  RogueAt(30)
  local ok, why = SaysWhyItStops("Poisons", 1, 300)
  expect(ok, "%s", tostring(why))
  expect(tostring(why):find("(30)", 1, true) and tostring(why):find("150", 1, true),
    "el motivo no dice tu nivel ni el tope: %s", tostring(why))
end, { boot = false })

test("Venenos: a nivel 60, ruta válida de 1 a 300", function()
  RogueAt(60)
  SKILLS[40] = { 1, 300 }
  local plan = PlanRoute("Poisons", 1, 300)
  local bad = RouteProblems("Poisons", plan, 1, 300)
  expect(#bad == 0, "ruta de Venenos 1-300:\n    %s", table.concat(bad, "\n    "))
  expect_eq(plan.reached, 300, "a nivel 60 la ruta llega a")
  local list = {}
  for _, st in ipairs(plan.steps) do
    list[#list + 1] = string.format("%s %d-%d (%d)", ES.Data.Poisons.recipes[st.id].name, st.from, st.to, st.crafts)
  end
  note("Venenos 1-300 a nivel 60: %s", table.concat(list, ", "))
end, { boot = false })

-- Venenos al tope de tu nivel con la fabricación en serie en marcha: el aviso dice que subas de
-- nivel, no que aprendas el rango siguiente en el instructor (Venenos no tiene rangos)
test("Venenos: al llegar al tope de tu nivel, el aviso dice que subas de nivel", function()
  RogueAt(30)
  C_TradeSkillUI = C_TradeSkillUI or {}
  C_TradeSkillUI.GetRecipeRepeatCount = function() return 5 end
  C_TradeSkillUI.StopRecipeRepeat = function() end
  ES.RouteLock = function(_, k) return k == "Poisons" and { from = 1, to = 300 } or nil end
  for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
  SKILLS[40] = { 149, 150 }
  ES:CheckCraftStop()
  SKILLS[40] = { 150, 150 }
  ES:CheckCraftStop()
  local said = table.concat(PRINTS, "\n")
  expect(said:find("parado", 1, true), "al tope no avisó: %s", said)
  expect(said:find("Sube de nivel", 1, true), "el aviso no dice que subas de nivel: %s", said)
  expect(not said:find("rango", 1, true), "el aviso manda aprender un rango: %s", said)
end, { boot = false })

-- Venenos al subir de nivel: el tope sube 5 (el juego lo dice con SKILL_LINES_CHANGED) y la ruta
-- tiene que seguir hasta el tope nuevo sin /reload. Jugador, 2026-12-20: a nivel 31 la ventana
-- de Venenos del juego decía 155 y el addon seguía en 150
local function PoisonsPageAt(target)
  OpenPage("Poisons")
  local page = ProfessionPage("Poisons")
  page.toBox._text = tostring(target)
  if page.toBox._scripts.OnEnterPressed then page.toBox._scripts.OnEnterPressed(page.toBox) end
  RunTimers()
  return page
end
local function LevelStopCap(page)
  for _, l in ipairs(page.lines or {}) do
    local cap = tostring(l.title):find(L_STOP, 1, true) and tostring(l.title):match("(%d+)|r$")
    if cap then return tonumber(cap) end
  end
end
local function DingTo31()
  UnitLevel = function() return 31 end
  SKILLS[40] = { 150, 155 }
  FireEvent("PLAYER_LEVEL_UP", 31)
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers(20)
end

test("Venenos: al subir de nivel con la página abierta, la ruta sigue hasta el tope nuevo", function()
  RogueAt(30)
  SKILLS[40] = { 150, 150 }
  local page = PoisonsPageAt(300)
  -- Al tope de tu nivel: sin pasos, y el estado dice que subas de nivel (antes, la página vacía)
  expect(page.plan and #page.plan.steps == 0, "a 150 de 150 la ruta tiene pasos")
  local status = tostring(page.status._text)
  expect(status:find("Tu nivel (30)", 1, true) and status:find("150", 1, true), "a 150 de 150 no dice que es por el nivel: %s", status)
  DingTo31()
  expect_eq(LevelStopCap(page), 155, "a nivel 31 (sin /reload), la ruta se para en")
  expect(page.plan and page.plan.reached == 155, "a nivel 31 la ruta llega a %s", tostring(page.plan and page.plan.reached))
end, { boot = false })

-- Justo al subir de nivel, UnitLevel puede dar aún el nivel de antes: el juego ya dice tope 155
-- (y avisa) pero el nivel sigue en 30, y la ruta se quedaba en el tope de nivel 30 (150) sin
-- nada que la hiciera mirar otra vez. El addon vuelve a mirar en los segundos siguientes
test("Venenos: si UnitLevel tarda en dar el nivel nuevo, la ruta lo coge igual", function()
  RogueAt(30)
  SKILLS[40] = { 150, 150 }
  local page = PoisonsPageAt(300)
  SKILLS[40] = { 150, 155 }
  FireEvent("PLAYER_LEVEL_UP", 31) -- (UnitLevel sigue en 30)
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers(0.4)
  UnitLevel = function() return 31 end -- (sin evento)
  RunTimers(20)
  expect(page.plan and page.plan.reached == 155, "con el nivel tardío, la ruta llega a %s", tostring(page.plan and page.plan.reached))
  expect_eq(LevelStopCap(page), 155, "con el nivel tardío, la ruta se para en")
end, { boot = false })

-- Y al revés: avisa de la subida antes de cambiar el tope (aún 150) y no vuelve a avisar
test("Venenos: si el juego sube el tope después de avisar, la ruta lo coge igual", function()
  RogueAt(30)
  SKILLS[40] = { 150, 150 }
  local page = PoisonsPageAt(300)
  UnitLevel = function() return 31 end
  FireEvent("PLAYER_LEVEL_UP", 31)
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers(0.2)
  SKILLS[40] = { 150, 155 } -- (sin evento)
  RunTimers(20)
  expect(page.plan and page.plan.reached == 155, "con el tope tardío, la ruta llega a %s", tostring(page.plan and page.plan.reached))
  expect_eq(LevelStopCap(page), 155, "con el tope tardío, la ruta se para en")
end, { boot = false })

test("Venenos: al subir de nivel con la ventana cerrada, al abrirla la ruta sigue hasta el tope nuevo", function()
  RogueAt(30)
  SKILLS[40] = { 150, 150 }
  PoisonsPageAt(300)
  ES:GetMainFrame():Hide()
  DingTo31()
  local page = PoisonsPageAt(300)
  expect_eq(LevelStopCap(page), 155, "a nivel 31, al abrir la ventana, la ruta se para en")
end, { boot = false })

test("Venenos: al subir de nivel con la ruta empezada y acabada en el tope, sigue hasta el tope nuevo", function()
  RogueAt(30)
  SKILLS[40] = { 1, 150 }
  local page = PoisonsPageAt(300)
  ES:StartRoute(page)
  RunTimers()
  expect(ES:RouteLock("Poisons"), "la ruta no se fijó")
  SKILLS[40] = { 150, 150 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers(20)
  DingTo31()
  page = ProfessionPage("Poisons")
  expect(page.plan and page.plan.reached == 155, "con la ruta empezada, a nivel 31 llega a %s", tostring(page.plan and page.plan.reached))
end, { boot = false })

-- Los venenos de Season of Discovery van como «no la enseña ningún instructor» (gone): si un
-- instructor la lista en el juego (Ledger:ReadTrainer, trainerFees), manda lo visto y se puede
-- aprender, sin esperar a otros datos (Planner.Gone)
test("Venenos: una receta sin instructor (gone) se puede aprender si un instructor la lista en el juego", function()
  RogueAt(60)
  local data = ES.Data.Poisons
  ES.Planner.Annotate(data)
  local sebacious = data.recipes[439500]
  expect(sebacious and sebacious.gone, "Sebacious Poison no está marcada como que no la enseña nadie")
  local opts = ES:PlanOptions("Poisons", 1, 300)
  expect(ES.Planner.Gone(sebacious), "sin verla en un instructor, Planner.Gone debería decir que sí")
  expect(ES.Planner.LearnSkill(sebacious, opts) == nil, "sin verla en un instructor se puede aprender")
  ES.db.trainerFees = ES.db.trainerFees or {}
  ES.db.trainerFees[439500] = { cost = 50000, skill = 300, prof = "Poisons", npc = 918, time = time() }
  expect(not ES.Planner.Gone(sebacious), "vista en un instructor, sigue como que no la enseña nadie")
  expect_eq(ES.Planner.LearnSkill(sebacious, opts), 300, "vista en un instructor (habilidad 300), se aprende a")
end, { boot = false })
