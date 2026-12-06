-- Asistente de ruta: el banner con el paso que toca de la ruta empezada

local A

local function Steps()
  local lines = ES:RouteLines("Tailoring", { buy = true })
  local current
  for _, l in ipairs(lines or {}) do if l.current then current = l end end
  return lines, current
end

test("sacar del banco: con las bolsas normales llenas, va a la de componentes", function()
  A = ES.Assistant
  local CC, moves = C_Container, {}
  -- Banco (-1): 20 Linen Cloth; bolsa 0: una casilla, ocupada; bolsa de componentes: vacía
  CC.GetContainerNumSlots = function(bag)
    if bag == -1 or bag == 0 then return 1 end
    if bag == 5 then return 16 end
    return 0
  end
  CC.GetContainerItemInfo = function(bag, slot)
    if bag == -1 and slot == 1 then return { itemID = 2589, stackCount = 20 } end
    if bag == 0 and slot == 1 then return { itemID = 2318, stackCount = 1 } end
  end
  CC.PickupContainerItem = function(bag, slot) moves[#moves + 1] = bag .. ":" .. slot end
  CursorHasItem = function() return false end
  A.SetBankOpen(true)
  local left = A.TakeFromBank({ { itemID = 2589, quantity = 20 } })
  expect_eq(left, 0, "unidades que no cupieron")
  expect_eq(table.concat(moves, " "), "-1:1 5:1", "movimientos (del banco a la bolsa de componentes)")
end)

-- En combate o en mazmorras el juego da algunos números como "secretos" (issecretvalue):
-- convertirlos (tonumber, math.max...), compararlos u operar con ellos es un error de
-- taint. El asistente los convertía: "attempt to perform numeric conversion on a secret
-- number value (execution tainted by 'CraftersJournal')". Un secreto de mentira: una
-- tabla, que da error al convertirla igual que el de verdad
local SECRET = setmetatable({}, { __tostring = function() return "secreto" end })
local function SecretNav()
  issecretvalue = function(v) return rawequal(v, SECRET) end
  local function V(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
  CreateVector2D = V
  local maps = { [1414] = { mapID = 1414, mapType = 2, name = "Kalimdor" },
    [1453] = { mapID = 1453, mapType = 3, parentMapID = 1414, name = "Stormwind" } }
  local nav = { player = V(0.5, 0.5), facing = 0, speed = 7 }
  C_Map = {
    GetMapInfo = function(m) return maps[m] end,
    GetBestMapForUnit = function() return 1453 end,
    GetPlayerMapPosition = function(m) return m == 1414 and nav.player or nil end,
    GetWorldPosFromMapPos = function(m, v) return 0, V(v.x * 1000, v.y * 2000) end,
    GetMapPosFromWorldPos = function(_, w, m) return m, V(w.x / 1000, w.y / 2000) end,
  }
  GetPlayerFacing = function() return nav.facing end
  GetUnitSpeed = function() return 0, nav.speed end
  local npc = { name = "Georgio Bolero", map = 1414, x = 0.6, y = 0.5, side = "" }
  ES.Waypoints.NPC = function(id) return id == 777 and npc or nil end
  ES.db.prof = { Tailoring = {} }
  local lock = { from = 100, to = 120, started = 4242 }
  ES.RouteLock = function(_, k) return k == "Tailoring" and lock or nil end
  ES.RouteLines = function() return {
    { level = "110", title = "Entrenar Oficial", current = true, icon = 134400, go = function() return 777 end },
  } end
  ES.GetProfessionSkill = function() return 110, 150 end
  return nav, V
end

test("números secretos del juego (combate, mazmorras): el asistente no da error", function()
  A = ES.Assistant
  local nav, V = SecretNav()
  local ok, err = pcall(A.Update)
  expect(ok, "sin secretos ya falla: %s", tostring(err))
  local f = A.Frame()
  expect(tostring(f.nav.big._text):find("^100 yd"), "sin secretos, la flecha no marca 100 yd: %s", tostring(f.nav.big._text))
  local cases = {
    { "la velocidad", function() nav.speed = SECRET end, function() nav.speed = 7 end },
    { "hacia dónde miras", function() nav.facing = SECRET end, function() nav.facing = 0 end },
    { "tu posición", function() nav.player = V(SECRET, SECRET) end, function() nav.player = V(0.5, 0.5) end },
    { "el ratón", function() GetCursorPosition = function() return SECRET, SECRET end end,
      function() GetCursorPosition = function() return 0, 0 end end },
    { "el ancho del minimapa", function() Minimap.GetWidth = function() return SECRET end end,
      function() Minimap.GetWidth = nil end },
  }
  for _, c in ipairs(cases) do
    c[2]()
    local okU, errU = pcall(A.Update)
    local okT, errT = pcall(A.NavTick)
    local okS, errS = pcall(A.SlideTab, 0.1)
    expect(okU, "%s secreta: el asistente da error al actualizarse: %s", c[1], tostring(errU))
    expect(okT, "%s secreta: la flecha da error: %s", c[1], tostring(errT))
    expect(okS, "%s secreta: las pestañas dan error: %s", c[1], tostring(errS))
    c[3]()
  end
  -- Sin posición (secreta), como en una mazmorra: lo dice, sin flecha
  nav.player = V(SECRET, SECRET)
  A.NavTick()
  expect(f.nav.arrow._shown == false, "con la posición secreta se ve la flecha")
end)

test("la flecha pasa a otro PNJ del paso si queda claramente más cerca", function()
  A = ES.Assistant
  local nav = SecretNav()
  local npcs = {
    [777] = { name = "Lejos", map = 1414, x = 0.6, y = 0.5, side = "" },
    [778] = { name = "Cerca", map = 1414, x = 0.3, y = 0.5, side = "" },
  }
  ES.Waypoints.NPC = function(id) return npcs[id] end
  local pos = { 500, 1000 } -- (en el mundo: x * 1000, y * 2000)
  UnitPosition = function() return pos[1], pos[2], 0, 0 end
  local target = 777
  ES.RouteLines = function() return {
    { level = "110", title = "Compra 5× Mild Spices", current = true, icon = 134400, go = function() return target end },
  } end
  A.Update()
  local f = A.Frame()
  expect_eq(f.nav.go(), 777, "destino al empezar el paso")
  -- A medio camino: 778 está más cerca, pero no lo bastante
  target = 778
  pos[1] = 440
  A.Retarget()
  expect_eq(f.nav.go(), 777, "destino con 778 algo más cerca")
  -- Junto a 778
  pos[1] = 320
  A.Retarget()
  expect_eq(f.nav.go(), 778, "destino con 778 mucho más cerca")
end)

test("ojeando una compra de la AH con la AH abierta: el clic compra", function()
  A = ES.Assistant
  SecretNav()
  local bought, other = 0, 0
  ES.RouteLines = function() return {
    { level = "110", title = "Compra 5× Mild Spices", current = true, icon = 134400, buyRow = "vendor",
      onClick = function() other = other + 1 end },
    { level = "110", title = "Compra 146× Chunk of Boar Meat", icon = 134400, buyRow = "ah",
      onClick = function() bought = bought + 1 end },
    { level = "110", title = "Fabrica", icon = 134400, stepRecipe = "x" },
  } end
  A.Update()
  local f, st = A.Frame(), A.State()
  f.arrows.next._scripts.OnClick(f.arrows.next)
  expect_eq(st.peek, 2, "paso ojeado")
  f.banner._scripts.OnClick(f.banner, "LeftButton")
  expect_eq(bought, 1, "compras abiertas con el clic")
  expect_eq(other, 0, "clics al paso actual")
  -- Ojeando un paso sin clic propio: el clic vuelve al actual
  f.arrows.next._scripts.OnClick(f.arrows.next)
  expect_eq(st.peek, 3, "paso ojeado")
  f.banner._scripts.OnClick(f.banner, "LeftButton")
  expect(st.peek == nil, "el clic ojeando un paso sin clic propio no vuelve al paso actual")
end)

test("ojeando un paso de fabricar: el clic fabrica", function()
  A = ES.Assistant
  SecretNav()
  local crafted = 0
  ES.RouteLines = function() return {
    { level = "120", title = "Fabrica 27× Bolt of Silk Cloth", icon = 134400, stepRecipe = "bolt",
      onClick = function() crafted = crafted + 1 end },
    { level = "131", title = "Fabrica 9× Small Silk Pack", current = true, icon = 134400, stepRecipe = "pack" },
  } end
  A.Update()
  local f, st = A.Frame(), A.State()
  f.arrows.prev._scripts.OnClick(f.arrows.prev)
  expect_eq(st.peek, 1, "paso ojeado")
  f.banner._scripts.OnClick(f.banner, "LeftButton")
  expect_eq(crafted, 1, "fabricaciones con el clic")
end)

test("sin ruta empezada no sale", function()
  A = ES.Assistant
  A.Update()
  local f = A.Frame()
  expect(not (f and f:IsShown()), "el asistente sale sin ruta")
end)

test("con una ruta empezada sale con el paso que toca", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  RunTimers()
  local f = expect(A.Frame(), "no hay ventana del asistente")
  expect(f:IsShown(), "con una ruta empezada el asistente debería verse")
  local st = A.State()
  local lines, current = Steps()
  expect(current, "la ruta no tiene paso actual")
  expect(#st.steps > 0, "el asistente no tiene pasos")
  local title = tostring(f.banner.title._text)
  expect(title == tostring(current.bannerTitle or current.title), "el banner dice «%s» y el paso actual de la ruta es «%s»",
    title, tostring(current.bannerTitle or current.title))
  note("paso: %s · %s", tostring(f.banner.level._text), title)
end, { state = "scan" })

-- Spec route-row-actions: el paso de aprender una receta dice cómo quitarla de la ruta
-- (Discord: quien no quería ir a por las Discolored buscaba cómo en las opciones)
test("el paso de aprender una receta dice cómo quitarla de la ruta", function()
  A = ES.Assistant
  FACTION = "Horde"
  StartRoute("Alchemy", 85, 125)
  A.Update()
  RunTimers()
  local f, st = A.Frame(), A.State()
  local idx
  for i, l in ipairs(st.steps) do
    if l.learnRow and l.trainerLearn and l.learnID == 1244645 then idx = idx or i end
  end
  idx = expect(idx, "el asistente no tiene el paso de aprender Lesser Discolored Healing Potion")
  if idx ~= st.index then A.Peek(idx) end
  ResetTooltip()
  f.banner._scripts.OnEnter(f.banner)
  local tip = table.concat(TOOLTIP, "\n")
  local want = ES.L["¿No quieres aprender esta receta? Abre la ruta en la ventana (el icono del addon, arriba en el asistente) y quítala con la X de su fila: la ruta busca otra."]
  expect(tip:find(want, 1, true), "el tooltip del paso no dice cómo quitarla:\n    %s", tip:gsub("\n", "\n    "))
  local quest = string.format(ES.L["Antes: una misión de %s"], "Apothecary Renferrel")
  expect(tip:find(quest, 1, true), "el tooltip del paso no avisa de la misión de Apothecary Renferrel")
end, { state = "scan" })

test("flechas: ojear el paso siguiente y volver", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  local f, st = A.Frame(), A.State()
  if #st.steps < 2 then note("solo un paso: nada que ojear") return end
  local title = f.banner.title._text
  f.arrows.next._scripts.OnClick(f.arrows.next)
  expect(st.peek, "no ojea el siguiente")
  f.arrows.prev._scripts.OnClick(f.arrows.prev)
  expect(st.peek == nil and f.banner.title._text == title, "no vuelve al paso actual")
end, { state = "scan" })

test("al subir de nivel pasa al paso siguiente", function()
  A = ES.Assistant
  local page, plan = StartRoute("Tailoring", 1, 75)
  A.Update()
  local before = A.State().index
  local first = plan.steps[1]
  expect(first and plan.steps[2], "la ruta tiene un solo paso")
  SKILLS[ES.Data.Tailoring.skillLine] = { first.to, 75 }
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
  A.Update()
  RunTimers()
  local _, current = Steps()
  local f = A.Frame()
  expect(A.State().index ~= before or tostring(f.banner.title._text) == tostring(current.bannerTitle or current.title),
    "el asistente no avanza al subir a %d", first.to)
  expect(tostring(f.banner.title._text) == tostring(current.bannerTitle or current.title), "el banner no es el paso actual")
end, { state = "scan" })

-- CurseForge: comprando por tramos, la compra pedía Silk Cloth para 8 Bolt y el
-- asistente decía "Craft 82× Bolt of Silk Cloth" (los de toda la ruta)
test("por tramos, el paso del intermedio pide lo del tramo", function()
  A = ES.Assistant
  StartRoute("Tailoring", 120, 150)
  local plan = LearnRouteRecipes("Tailoring") -- (sin esperar a una receta de vendedor)
  A.Update()
  RunTimers()
  local c = expect(plan.crafted[1], "la ruta de Sastrería 120-150 no fabrica intermedios: la prueba no prueba nada")
  local step
  for _, l in ipairs(A.State().steps) do
    if l.item == c.itemID and l.stepRecipe then step = l end
  end
  step = expect(step, "el asistente no tiene el paso de fabricar %d", c.itemID)
  local n = tonumber(tostring(step.bannerTitle or step.title):match("(%d+)×"))
  local inPhase = ES.Planner.PhaseCraftedNeed(plan, c.itemID, 120)
  note("asistente: %s · tramo: %s · ruta entera: %d", tostring(n), tostring(inPhase), ES.Planner.CraftedTotal(c))
  expect(inPhase and inPhase < ES.Planner.CraftedTotal(c), "el tramo pide lo mismo que la ruta: la prueba no prueba nada")
  expect_eq(n, inPhase, "intermedios que pide el paso del asistente")
end, { state = "scan" })

test("en combate no se toca lo protegido", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  IN_COMBAT = true
  FireEvent("PLAYER_REGEN_DISABLED")
  A.Update()
  IN_COMBAT = false
  FireEvent("PLAYER_REGEN_ENABLED")
  RunTimers()
end, { state = "scan" })

-- Cuántas veces se hacen las filas de la ruta empezada (ES:RouteLines) desde ahora
local function CountRouteLines()
  local n, lines = 0, ES.RouteLines
  ES.RouteLines = function(...) n = n + 1 return lines(...) end
  return function() return n end
end

-- Antes el asistente y los avisos de tramo del chat hacían las mismas filas cada uno
-- con cada cambio de las bolsas (PR #8): ahora los avisos salen de las del asistente
test("cambio en las bolsas: las filas de la ruta se hacen una vez", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  RunTimers()
  ES.phaseState.Tailoring = ES.phaseState.Tailoring or {} -- (los avisos, en marcha: lo pone la subida de nivel)
  local built = CountRouteLines()
  local notices, given, phase = 0, 0, ES.PhaseNotices
  ES.PhaseNotices = function(self, profKey, lines, ...)
    notices = notices + 1
    if lines then given = given + 1 end
    return phase(self, profKey, lines, ...)
  end
  BAGS[2589] = (BAGS[2589] or 0) + 5
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect_eq(built(), 1, "veces que se hacen las filas de la ruta")
  expect_eq(notices, 1, "pasadas de los avisos de tramo")
  expect_eq(given, 1, "pasadas de los avisos con las filas del asistente")
  expect(ES.phaseState.Tailoring.last, "los avisos de tramo no miraron el tramo")
end, { state = "scan" })

-- Questeando con una ruta empezada y la ventana cerrada, cada botín cambia las bolsas:
-- lo que trabaja el addon por cada cambio (miles de instrucciones de Lua), con algo que
-- la ruta no usa y con un material de la ruta. Si sube, el addon pesa más al questear
test("questeando: lo que trabaja el addon con cada botín", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 150)
  A.Update()
  ES:HideMainFrame()
  RunTimers(120)
  local function Loot(itemID)
    BAGS[itemID] = (BAGS[itemID] or 0) + 1
    local ticks = 0
    debug.sethook(function() ticks = ticks + 1 end, "", 1000)
    local ok, err = pcall(function()
      FireEvent("BAG_UPDATE")
      FireEvent("BAG_UPDATE_DELAYED")
      RunTimers(5)
    end)
    debug.sethook()
    if not ok then error(err, 0) end
    return ticks
  end
  Loot(4865) -- (la primera vez puede preparar cosas: no cuenta)
  local other = Loot(4865)     -- Ruined Pelt: no es de la ruta
  local material = Loot(2589)  -- Linen Cloth: sí
  note("miles de instrucciones por botín: %d (algo que la ruta no usa), %d (un material de la ruta)", other, material)
  budget("miles de instrucciones por botín fuera de la ruta (Sastrería 1-150)", other, 0.2, 20)
  budget("miles de instrucciones por botín de la ruta (Sastrería 1-150)", material, 0.2, 20)
end, { state = "scan" })

-- Al salir del combate solo falta volver a poner el botón seguro: antes se rehacía la
-- ruta entera tras cada pelea (PR #8)
test("al salir del combate el asistente se repinta sin rehacer la ruta", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  RunTimers()
  local title = tostring(A.Frame().banner.title._text)
  local built = CountRouteLines()
  IN_COMBAT = true
  FireEvent("PLAYER_REGEN_DISABLED")
  IN_COMBAT = false
  FireEvent("PLAYER_REGEN_ENABLED")
  RunTimers()
  expect_eq(built(), 0, "veces que se hacen las filas de la ruta al salir del combate")
  expect(A.Frame():IsShown(), "el asistente se escondió")
  expect_eq(tostring(A.Frame().banner.title._text), title, "paso del banner")
end, { state = "scan" })

---------------------------------------------------------------------------
-- El simulador de recados (tools/tests/trips.lua): sigue el asistente como un jugador
-- y mide los viajes. La categoría trips mide las rutas 1-300; aquí, rutas cortas
---------------------------------------------------------------------------
test("simulador: Primeros auxilios 1-75 en Orgrimmar, un solo viaje (al instructor)", function()
  local res = SimulateRoute("FirstAid", 1, 75, { faction = "Horde" })
  local s = TripSummary(res)
  note("%d yd, %d viajes, %s", s.yards, s.trips, s.causes)
  expect_eq(s.stuck, "", "atasco")
  expect_eq(s.reached, 75, "nivel al acabar")
  expect_eq(s.trips, 1, "viajes")
  expect_eq(s.trainer, 1, "viajes al instructor")
  expect_eq(s.back, 0, "vueltas atrás")
  expect(s.yards > 100 and s.yards < 1000, "%d yd hasta el instructor de Orgrimmar", s.yards)
end, { boot = false })

---------------------------------------------------------------------------
-- El orden de los recados (openspec fewer-route-trips, D2 y D3): las filas como las
-- deja el asistente (ArrangeTrip), con los mapas de verdad y el jugador en SIM_POS
---------------------------------------------------------------------------
local ORG_AH, SHUROME_NPC = 8673, 259585

local function Errands(at, rows)
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(at)
  rows[1].current = true
  ES.UI.ArrangeTrip(rows, 225)
  for _, l in ipairs(rows) do if l.current then return l end end
end

local function TrainRow()
  return { level = "225", rankCap = 300, title = "Entrenar Artesano", go = function() return SHUROME_NPC end }
end

local function AHRow()
  return { level = "225", buyRow = "ah", title = "Compra en la AH", buyItems = { { itemID = 8838, quantity = 20 } },
    go = function() return ORG_AH end }
end

test("orden de los recados: empezando en la ciudad, la AH va antes que el instructor de otra zona", function()
  local train, ah = TrainRow(), AHRow()
  local cur = Errands(ORG_AH, { train, ah })
  expect(cur == ah, "el paso actual es «%s», no la compra de la AH (estás en Orgrimmar)", tostring(cur and cur.title))
end, { boot = false })

test("orden de los recados: empezando junto al instructor, se entrena ahí y luego la AH", function()
  local train, ah = TrainRow(), AHRow()
  local cur = Errands(SHUROME_NPC, { ah, train })
  expect(cur == train, "el paso actual es «%s», no entrenar (estás junto a Shurome)", tostring(cur and cur.title))
end, { boot = false })

test("orden de los recados: el buzón antes de irse al instructor de otra zona", function()
  local train = TrainRow()
  local mail = { level = "225", mailRow = true, title = "Recoge el correo",
    go = function() return ES.Waypoints.Nearest(ES.Data.Mailboxes) end }
  local cur = Errands(ORG_AH, { train, mail })
  expect(cur == mail, "el paso actual es «%s», no recoger el correo", tostring(cur and cur.title))
end, { boot = false })

-- Auditoría: por tramos, al irte de la AH al instructor lejano, no se adelanta la receta
-- de la AH de un paso de mucho más adelante (cada tramo compra solo lo suyo). Con la ruta
-- entera sí: es el «compra también» de la AH
test("orden de los recados: por tramos, la receta de la AH de 280 no se adelanta al irte", function()
  local function Rows()
    local train = TrainRow()
    local craft = { level = "225", stepRecipe = 12345, title = "Fabrica" }
    local recipe = { level = "280", recipeName = "Recipe: de 280", sourceKind = "ah", scroll = 99999,
      title = "Conseguir Recipe: de 280", go = function() return ORG_AH end }
    return { train, craft, recipe }, train, recipe
  end
  local rows, train = Rows()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(ORG_AH)
  train.current = true
  ES.UI.ArrangeTrip(rows, 225, true, true)
  local cur
  for _, l in ipairs(rows) do if l.current then cur = l end end
  expect(cur == train, "por tramos, el paso actual es «%s», no ir al instructor", tostring(cur and cur.title))
  -- (con la ruta entera, la receta va en el mismo viaje a la AH)
  local rows2, train2, recipe2 = Rows()
  train2.current = true
  ES.UI.ArrangeTrip(rows2, 225, true, false)
  cur = nil
  for _, l in ipairs(rows2) do if l.current then cur = l end end
  expect(cur == recipe2, "con la ruta entera, el paso actual es «%s», no la receta de la AH", tostring(cur and cur.title))
end, { boot = false })

-- Primeros auxilios por tramos, Alianza: Deneb Walker (Arathi) enseña Experto y vende los
-- manuales de 180 y 210. Antes se compraban cada uno a su nivel: dos viajes de vuelta
test("orden de los recados: los manuales de Deneb Walker se compran al entrenar Experto con él", function()
  local res = SimulateRoute("FirstAid", 1, 270, { faction = "Alliance" })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  local place, manuals = nil, 0
  for _, e in ipairs(res.log) do
    if e.title:find("Experto", 1, true) then place = e.place end
  end
  expect(place, "la ruta no entrena Experto")
  for _, e in ipairs(res.log) do
    if e.title:find("Manual", 1, true) then
      manuals = manuals + 1
      expect_eq(e.place, place, "sitio donde se consigue " .. e.title)
    end
  end
  expect(manuals >= 2, "la ruta solo pide %d manuales", manuals)
  expect_eq(s.back, 0, "vueltas atrás")
end, { boot = false })

-- Con la ruta entera, la receta de vendedor de la ciudad de un paso de más adelante se
-- compra al salir (openspec fewer-route-trips, D9): Alquimia 230-300 de la Horda, en la
-- AH de Orgrimmar; Recipe: Elixir of Superior Defense (265) la vende Kor'geld, al lado
local KORGELD, SUPERIOR_DEFENSE_SCROLL, SUNGRASS = 3348, 13478, 8838
local function SuperiorDefenseRoute()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(ORG_AH)
  ES.db.prof.Alchemy = ES.db.prof.Alchemy or {}
  ES.db.prof.Alchemy.byPhase = false
  SKILLS[ES.Data.Alchemy.skillLine] = { 230, 300 }
  OpenPage("Alchemy")
  local page = ProfessionPage("Alchemy")
  page.toBox._text = "300"
  page.toBox._scripts.OnEnterPressed(page.toBox)
  RunTimers()
  ES:StartRoute(page)
  RunTimers()
  local plan = ES:LockedPlan("Alchemy")
  local uses = false
  for _, st in ipairs(plan.steps) do
    if st.recipe and st.recipe.scroll == SUPERIOR_DEFENSE_SCROLL then uses = true end
  end
  expect(uses, "la ruta de Alquimia 230-300 ya no usa Elixir of Superior Defense: la prueba no prueba nada")
  return plan
end

local function Current()
  for _, l in ipairs(ES:RouteLines("Alchemy", { buy = true, lean = true }) or {}) do
    if l.current then return l end
  end
end

test("ruta entera: la receta de 265 que vende Kor'geld se compra al empezar en Orgrimmar", function()
  local plan = SuperiorDefenseRoute()
  local cur = Current()
  expect(cur and cur.scroll == SUPERIOR_DEFENSE_SCROLL, "el paso actual es «%s», no la receta", tostring(cur and TripPlain(cur.title)))
  expect_eq(cur and cur.go and cur.go(), KORGELD, "a quién lleva la fila")
  local before = ES.Planner.RouteNeed("Alchemy", plan, 230)[SUNGRASS]
  BAGS[SUPERIOR_DEFENSE_SCROLL] = 1
  local after = ES.Planner.RouteNeed("Alchemy", plan, 230)[SUNGRASS]
  note("Sungrass: %s sin la receta, %s con ella", tostring(before and before.need), tostring(after and after.need))
  expect(after and (not before or after.need > before.need), "con la receta, la compra no pide el Sungrass de 265 en adelante")
end, { boot = false })

test("ruta entera: si Kor'geld no tiene la receta, la compra no pide sus materiales", function()
  local plan = SuperiorDefenseRoute()
  local before = ES.Planner.RouteNeed("Alchemy", plan, 230)[SUNGRASS]
  -- Abres a Kor'geld y no la tiene (stock limitado): al cerrarlo se apunta
  local guid = UnitGUID
  UnitGUID = function(u) if u == "npc" then return "Creature-0-0-0-0-" .. KORGELD .. "-0" end return guid(u) end
  OpenMerchant({ { item = 3371, price = 5 } })
  CloseMerchant()
  UnitGUID = guid
  local lacks = ES.Waypoints.vendorLacks[KORGELD]
  expect(lacks and lacks[SUPERIOR_DEFENSE_SCROLL], "no se apuntó que Kor'geld no tiene la receta")
  local cur = Current()
  local to = cur and cur.go and cur.go()
  expect(not (cur and cur.cityRecipe), "sin existencias, la receta sigue siendo un recado de la ciudad (lleva a %s)",
    tostring(to and ES.Waypoints.NPC(to) and ES.Waypoints.NPC(to).name))
  local after = ES.Planner.RouteNeed("Alchemy", plan, 230)[SUNGRASS]
  expect_eq(after and after.need, before and before.need, "Sungrass que pide la compra sin la receta")
end, { boot = false })

-- Auditoría: si al cerrar a Kor'geld el juego aún no había cargado algún objeto de su
-- lista, la receta podía ser ese: no se da por agotada (antes se apuntaba que no la tenía
-- y la ruta dejaba de llevar a él durante la sesión)
test("ruta entera: con la lista de Kor'geld sin cargar del todo, la receta no se da por agotada", function()
  SuperiorDefenseRoute()
  local guid, itemID = UnitGUID, GetMerchantItemID
  UnitGUID = function(u) if u == "npc" then return "Creature-0-0-0-0-" .. KORGELD .. "-0" end return guid(u) end
  GetMerchantItemID = function(i) if i == 2 then return nil end return itemID(i) end -- (la 2.ª, sin cargar)
  local ok, err = pcall(function()
    OpenMerchant({ { item = 3371, price = 5 }, { item = SUPERIOR_DEFENSE_SCROLL, price = 5000 } })
    CloseMerchant()
  end)
  UnitGUID, GetMerchantItemID = guid, itemID
  expect(ok, "abrir y cerrar el vendedor da error: %s", tostring(err))
  local lacks = ES.Waypoints.vendorLacks[KORGELD]
  expect(not (lacks and lacks[SUPERIOR_DEFENSE_SCROLL]), "Kor'geld apuntado sin la receta con su lista sin cargar")
end, { boot = false })

-- Red de seguridad del orden de los recados: si falla con un caso no visto, las filas
-- quedan como venían (orden, destino y paso actual), el error se apunta en /cj errores y
-- el asistente sigue: como mucho un paseo de más
-- Los errores que la prueba provoca a propósito (si no, el lanzador la da por fallida):
-- los quita de RECORDED_ERRORS y dice cuántos había
local function TakeExpected(text)
  local n = 0
  for i = #RECORDED_ERRORS, 1, -1 do
    if RECORDED_ERRORS[i]:find(text, 1, true) then n = n + 1 table.remove(RECORDED_ERRORS, i) end
  end
  return n
end

test("orden de los recados: si falla, las filas como venían y el error apuntado", function()
  FACTION = "Horde"
  Boot("scan")
  UseRealMaps()
  SIM_POS = NpcWorld(ORG_AH)
  local train, ah = TrainRow(), AHRow()
  local trainGo, ahGo = train.go, ah.go
  train.current = true
  local rows = { train, ah }
  ES.db.errorLog = nil
  local first = ES.UI.FirstSite
  ES.UI.FirstSite = function() error("fallo de prueba en el orden") end
  local ok, res = pcall(ES.UI.SafeArrangeTrip, rows, 225, true)
  ES.UI.FirstSite = first
  expect(ok, "la red de seguridad deja pasar el error: %s", tostring(res))
  expect_eq(res, false, "dice que el orden ha ido bien")
  expect(rows[1] == train and rows[2] == ah and #rows == 2, "las filas no quedan como venían")
  expect(train.current and not ah.current, "el paso actual no queda como venía")
  expect(train.go == trainGo and ah.go == ahGo, "el destino de las filas no queda como venía")
  local e = ES.db.errorLog and ES.db.errorLog[1]
  expect(e and e.kind == "orden de los recados" and e.msg:find("fallo de prueba", 1, true), "el error no se apuntó en /cj errores")
  TakeExpected("fallo de prueba en el orden")
end, { boot = false })

test("orden de los recados: si falla, el asistente sigue con un paso actual", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  local first = ES.UI.FirstSite
  ES.UI.FirstSite = function() error("fallo de prueba en el orden") end
  local ok, lines = pcall(ES.RouteLines, ES, "Tailoring", { buy = true })
  local okA, errA = pcall(A.Update)
  ES.UI.FirstSite = first
  expect(ok, "las filas de la ruta dan error: %s", tostring(lines))
  expect(okA, "el asistente da error: %s", tostring(errA))
  local current
  for _, l in ipairs(ok and lines or {}) do if l.current then current = l end end
  expect(current, "la ruta se queda sin paso actual")
  expect(TakeExpected("fallo de prueba en el orden") > 0, "el orden no llegó a fallar: la prueba no prueba nada")
end, { state = "scan" })

-- El orden se calcula al rehacer las filas (con cada cambio de las bolsas, una vez), no al
-- pintar el asistente
test("orden de los recados: se calcula al rehacer las filas, no al pintar", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  RunTimers()
  local n, first = 0, ES.UI.FirstSite
  ES.UI.FirstSite = function(...) n = n + 1 return first(...) end
  IN_COMBAT = true
  FireEvent("PLAYER_REGEN_DISABLED")
  IN_COMBAT = false
  FireEvent("PLAYER_REGEN_ENABLED")
  RunTimers()
  expect_eq(n, 0, "veces que se ordenan los recados al repintar")
  BAGS[2589] = (BAGS[2589] or 0) + 5
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  expect(n <= 1, "veces que se ordenan los recados con un cambio de las bolsas: %d", n)
  ES.UI.FirstSite = first
end, { state = "scan" })

-- La fila "Fabrica N× Bolt of Woolen Cloth" va delante del primer paso que lo usa. Con
-- la ruta empezada y ese paso hecho, se quedaba allí y nunca era el paso actual: el
-- asistente mandaba fabricar la Red Woolen Bag sin los Bolt y la ruta se atascaba a 107
test("ruta empezada: lo que se fabrica antes pasa al paso que aún queda (Bolt para la Red Woolen Bag)", function()
  local res = SimulateRoute("Tailoring", 100, 150, { faction = "Alliance" })
  expect_eq(res.stuck or "", "", "atasco")
  expect_eq(res.reached, 150, "nivel al acabar")
end, { boot = false })

-- Fabricar junto al instructor lejano (openspec fewer-route-trips, D10). Alquimia 225-275
-- de la Alianza: tras entrenar Artesano con Shurome (Felwood, lejos de la AH), toca
-- fabricar y lo siguiente es volver a él a 230. El banner lo dice y no hay flecha a otro
-- sitio: no se va a la ciudad para volver luego
local function StayAtShurome()
  local found
  SimulateRoute("Alchemy", 225, 275, { faction = "Alliance", whole = true, inspect = function(rank, lines, cur)
    if not found and cur.stayAt then found = { rank = rank, cur = cur } end
  end })
  return found
end

test("junto a Shurome: el banner dice que a 230 aprendes Draught of Detect Undead allí mismo", function()
  local f = expect(StayAtShurome(), "fabricando junto a Shurome, el banner no dice qué aprendes allí")
  local plan = ProfessionPage("Alchemy").plan
  local at230
  for _, st in ipairs(plan.steps) do if st.from == 230 then at230 = st end end
  expect(at230, "la ruta ya no aprende nada a 230: la prueba no prueba nada")
  expect(f.rank < 230, "lo dice a %d", f.rank)
  expect_eq(f.cur.stayAt.learnID, at230 and at230.id, "receta que aprendes allí")
  local sub = tostring(f.cur.bannerSub)
  expect(sub:find("aquí mismo", 1, true) and sub:find("230", 1, true) and sub:find(tostring(f.cur.stayAt.learnName), 1, true),
    "el banner no dice qué aprendes ni a qué nivel: «%s»", sub)
  expect(f.cur.stepRecipe and not f.cur.go, "el paso no es fabricar allí, sin flecha")
end, { boot = false })

test("fabricar junto al instructor: no en Herrería, Minería ni Cocina", function()
  for _, p in ipairs({ "Blacksmithing", "Mining", "Cooking" }) do
    expect(ES.UI.STAY_UNKNOWN_SITE[p], "%s no está en las que no lo sugieren", p)
  end
  -- (con Alquimia en la lista, junto a Shurome ya no lo dice)
  ES.UI.STAY_UNKNOWN_SITE.Alchemy = true
  local ok, f = pcall(StayAtShurome)
  ES.UI.STAY_UNKNOWN_SITE.Alchemy = nil
  if not ok then error(f, 0) end
  expect(not f, "lo dice a %d en una profesión de la lista", f and f.rank or 0)
end, { boot = false })

-- (si el aviso falla, sin él: es solo un texto. La ruta sigue y el error, apuntado)
test("fabricar junto al instructor: si falla, sin el aviso y el error apuntado", function()
  -- (la tabla de las profesiones sin el aviso solo la mira el aviso: que falle al mirarla)
  local skip = ES.UI.STAY_UNKNOWN_SITE
  setmetatable(skip, { __index = function() error("fallo de prueba en el aviso") end })
  local found, errors, stuck
  local ok, err = pcall(function()
    local res = SimulateRoute("Alchemy", 225, 275, { faction = "Alliance", whole = true, inspect = function(rank, lines, cur)
      if cur.stayAt then found = true end
      errors = ES.db.errorLog
    end })
    stuck = TripSummary(res).stuck
  end)
  setmetatable(skip, nil)
  expect(ok, "la ruta da error: %s", tostring(err))
  expect_eq(stuck, "", "atasco")
  expect(not found, "con el fallo, el banner sigue diciendo «Fabrica aquí»")
  local seen
  for _, e in ipairs(errors or {}) do if e.kind == "fabricar junto al instructor" then seen = true end end
  expect(seen, "el error no se apuntó en /cj errores")
  TakeExpected("fallo de prueba en el aviso")
end, { boot = false })