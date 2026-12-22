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

-- Discord (0.80.0): para entrenar Experto en Darnassus decía solo «Boat in Wetlands»; en
-- Forever hay barco de Ventormenta a Auberdine
test("otro continente: a Darnassus, barco en Ventormenta; a Theramore, en los Humedales; la Horda, zepelín", function()
  local NAMES = { [1414] = "Kalimdor", [1415] = "Eastern Kingdoms", [1453] = "Stormwind City", [1437] = "Wetlands",
    [1439] = "Darkshore", [1445] = "Dustwallow Marsh", [1420] = "Tirisfal Glades", [1434] = "Stranglethorn Vale",
    [1411] = "Durotar" }
  local function Setup(faction)
    FACTION = faction
    Boot("scan")
    UseRealMaps()
    C_Map.GetMapInfo = function(m)
      if m == 1414 or m == 1415 then return { mapID = m, mapType = 2, name = NAMES[m] } end
      local r = MAP_RECTS[m]
      return r and { mapID = m, mapType = 3, name = NAMES[m] or tostring(m), parentMapID = r[1] == 1 and 1414 or 1415 }
    end
  end
  local function Crossing(npc) return (select(2, ES.Assistant.TravelHint(npc))) end
  local function Text(key, a, b)
    return string.format(ES.L[key], b and (a .. ES.L[" o "] .. b) or a)
  end
  Setup("Alliance")
  -- Los instructores de la Alianza en Darnassus, Teldrassil y Costa Oscura, de todas las profesiones
  local seen = 0
  for key, data in pairs(ES.Data) do
    for _, row in ipairs(type(data) == "table" and type(key) == "string" and data.trainers or {}) do
      local npc = ES.Waypoints.NPC(row[1])
      if npc and npc.side ~= "H" and (npc.map == 1457 or npc.map == 1438 or npc.map == 1439) then
        seen = seen + 1
        expect_eq(Crossing(npc), Text("Barco en %s", "Stormwind City", "Wetlands"), key .. ", instructor " .. row[1])
      end
    end
  end
  expect(seen > 5, "pocos instructores en Darnassus y alrededores: %d", seen)
  -- (justo después de Darnassus: no se queda con el texto anterior)
  expect_eq(Crossing({ map = 1445, x = 0.66, y = 0.45 }), Text("Barco en %s", "Wetlands"), "a Theramore")
  expect_eq(Crossing({ map = 1453, x = 0.5, y = 0.5 }), Text("Barco en %s", "Darkshore", "Dustwallow Marsh"), "a Ventormenta")
  Setup("Horde")
  expect_eq(Crossing({ map = 1411, x = 0.5, y = 0.5 }), Text("Zepelín en %s", "Tirisfal Glades", "Stranglethorn Vale"), "Horda a Kalimdor")
  expect_eq(Crossing({ map = 1420, x = 0.5, y = 0.5 }), Text("Zepelín en %s", "Durotar"), "Horda a los Reinos")
end, { boot = false })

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

-- Lote empezado de Ganar dinero (openspec start-money-batch) ------------------------

local LIGHT_LEATHER, KIT_RECIPE = 2318, 2152
local function KitBatch(started)
  KNOWN_SPELLS[KIT_RECIPE] = true
  local kit = ES.Data.Leatherworking.recipes[KIT_RECIPE].out[1]
  local line = { recipeID = KIT_RECIPE, profKey = "Leatherworking", itemID = kit, qty = 1, crafts = 15, done = 0,
    sellWhere = "ah", price = 1000, have0 = 0, buy = { { itemID = LIGHT_LEATHER, per = 1, source = "ah", unit = 25 } }, made = {} }
  ES.charData.batch = { started = started or NOW, scanTime = NOW, lines = { line } }
  return line, kit
end
local function BatchCurrent()
  for _, l in ipairs(ES:BatchLines({ buy = true }) or {}) do if l.current then return l end end
end

test("lote en el asistente: primero comprar, luego fabricar y, con todo fabricado, anunciar", function()
  A = ES.Assistant
  local line, kit = KitBatch()
  BAGS[LIGHT_LEATHER] = 0
  local cur = expect(BatchCurrent(), "sin paso actual en el lote")
  expect(cur and cur.buyRow == "ah" and cur.buyItems[1].itemID == LIGHT_LEATHER,
    "sin materiales el paso no es comprar Light Leather en la AH: %s", tostring(cur and cur.title))
  BAGS[LIGHT_LEATHER] = 15
  cur = BatchCurrent()
  expect(cur and cur.stepRecipe == KIT_RECIPE and cur.level == "0/15",
    "con todo comprado el paso no es fabricar el kit: %s (%s)", tostring(cur and cur.title), tostring(cur and cur.level))
  -- El asistente lo sigue: la franja de nivel dice el avance
  A.Update()
  local st = A.State()
  expect_eq(st.profKey, A.BATCH, "lo que sigue el asistente")
  expect_eq(st.line and st.line.level, "0/15", "la franja de nivel del banner")
  -- Todo fabricado y en las bolsas: anunciar
  line.done = 15
  BAGS[LIGHT_LEATHER], BAGS[kit] = 0, 15
  cur = BatchCurrent()
  expect(cur and cur.saleRow == "ah" and cur.title:find("15", 1, true),
    "con todo fabricado el paso no es anunciar los 15: %s", tostring(cur and cur.title))
  -- Con la AH abierta, el clic los anuncia al precio del lote
  ES.ahOpen = true
  local posted
  local post = ES.AuctionSell.Post
  ES.AuctionSell.Post = function(itemID, n, unit) posted = { itemID, n, unit } end
  cur = BatchCurrent()
  if cur and cur.onClick then cur.onClick() end
  ES.AuctionSell.Post = post
  ES.ahOpen = nil
  expect(posted and posted[1] == kit and posted[2] == 15, "el clic no anuncia los 15 kits")
end)

test("lote en el asistente: el paso de fabricar un material no lleva el avance del objeto final", function()
  A = ES.Assistant
  local line = KitBatch()
  -- El kit se hace con Bolt of Linen Cloth que fabricas tú (en el simulacro, uno por kit)
  line.made = { { itemID = 2996, recipeID = 2963, per = 1 } }
  KNOWN_SPELLS[2963] = true
  BAGS[LIGHT_LEATHER], BAGS[2996] = 15, 0
  local made, kit
  for _, l in ipairs(ES:BatchLines({ buy = true }) or {}) do
    if l.batchMade and l.item == 2996 then made = l end
    if l.batchLine == line then kit = l end
  end
  made = expect(made, "sin paso de fabricar el material")
  kit = expect(kit, "sin paso de fabricar el kit")
  if not (made and kit) then return end
  expect_eq(made.level, "", "el nivel del paso del material (vacío: sin el avance del kit, pero paso)")
  expect_eq(kit.level, "0/15", "el avance en el paso del kit")
  -- El asistente lo enseña como paso (solo cuenta las filas con nivel)
  A.Update()
  local cur = A.State().line
  expect(cur and cur.item == 2996, "el paso actual del asistente no es fabricar el material: %s", tostring(cur and cur.title))
end)

test("lote en el asistente: el material que contaba con que llevabas y ya no está sale como paso de fabricarlo", function()
  A = ES.Assistant
  -- Una receta de Sastrería con Bolt of Linen Cloth (2996), que se fabrica con otra receta
  local T, BOLT = ES.Data.Tailoring.recipes, 2996
  local boltRecipe, robe, per
  for id, r in pairs(T) do
    if r.out and r.out[1] == BOLT and r.r and #r.r > 0 and (not boltRecipe or id < boltRecipe) then boltRecipe = id end
  end
  for id, r in pairs(T) do
    for _, rq in ipairs(r.r or {}) do
      if rq[1] == BOLT and r.out and r.out[1] ~= BOLT and (not robe or id < robe) then robe, per = id, rq[2] end
    end
  end
  boltRecipe, robe = expect(boltRecipe, "sin receta de Bolt of Linen Cloth"), expect(robe, "sin receta que use Bolt of Linen Cloth")
  if not (boltRecipe and robe) then return end
  KNOWN_SPELLS[boltRecipe], KNOWN_SPELLS[robe] = true, true
  -- Al empezar el lote las llevabas: la línea ni las compra ni las fabrica
  local line = { recipeID = robe, profKey = "Tailoring", itemID = T[robe].out[1], qty = 1, crafts = 2, done = 0,
    sellWhere = "ah", price = 1000, have0 = 0, buy = {}, made = {} }
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = { line } }
  for _, rq in ipairs(T[robe].r) do BAGS[rq[1]] = 100 end
  BAGS[BOLT] = 0
  local made
  for _, l in ipairs(ES:BatchLines({ buy = true }) or {}) do
    if l.batchMade and l.item == BOLT then made = l end
  end
  made = expect(made, "sin las Bolt of Linen Cloth en las bolsas no sale el paso de fabricarlas")
  local outPer = math.max(1, T[boltRecipe].out[2] or 1)
  if made then
    expect_eq(made.stepRecipe, boltRecipe, "la receta del paso")
    expect_eq(made.craftCount, math.ceil(per * 2 / outPer - 0.001), "cuántas fabricar")
    A.Update()
    local cur = A.State().line
    expect(cur and cur.item == BOLT, "el paso actual del asistente no es fabricar las bolts: %s", tostring(cur and cur.title))
  end
  -- Con las que hacen falta en las bolsas, no
  BAGS[BOLT] = per * 2
  for _, l in ipairs(ES:BatchLines({ buy = true }) or {}) do
    expect(not (l.batchMade and l.item == BOLT), "con las bolts en las bolsas sigue el paso de fabricarlas")
  end
  ES.charData.batch = nil
end)

test("lote terminado: el asistente acaba con un paso que lo dice y el beneficio previsto", function()
  A = ES.Assistant
  local line = KitBatch()
  line.profit = 12345
  A.Update()
  expect_eq(A.State().profKey, A.BATCH, "con el lote empezado")
  ES.Earn.StopBatch(true)
  A.Update()
  expect(A.Frame():IsShown(), "al terminar el lote el asistente se va sin decirlo")
  local cur = A.State().line
  expect(cur and cur.batchDone, "el último paso no es el de lote terminado: %s", tostring(cur and cur.title))
  if cur then
    expect_eq(cur.title, ES.L["Lote terminado"], "título del último paso")
    expect(tostring(cur.sub):find(ES.Money(12345), 1, true), "el último paso no dice el beneficio previsto: %s", tostring(cur.sub))
  end
  -- Con la X se va y no vuelve
  A.Close()
  A.Update()
  expect(not A.Frame():IsShown(), "cerrado con la X, el paso de lote terminado vuelve")
  ES.charData.lastBatch = nil
end)

-- Anunciar el lote al precio del último escaneo (openspec batch-post-current-price) -----

-- Precio del kit en el escaneo (nil: el escaneo no lo tiene)
local function KitScan(kit, price)
  ES.db.scans = ES.db.scans or {}
  local key = ES:RealmKey()
  ES.db.scans[key] = ES.db.scans[key] or { time = NOW, items = {} }
  ES.db.scans[key].items[kit] = price and { listings = 5, quantity = 50, minUnit = price, avgUnit = price, sellers = 3,
    topShare = 0.3, median = price, ladder = { price, 50 } } or nil
end
-- Lote de kits empezado a 50s, todo fabricado, 5 en las bolsas y la AH abierta: la fila de
-- anunciar con el kit a `price` en el escaneo, y a cuánto los anuncia su clic
local function KitSaleRow(price)
  local line, kit = KitBatch()
  line.price, line.done = 5000, 15
  BAGS[LIGHT_LEATHER], BAGS[kit] = 0, 5
  KitScan(kit, price)
  ES.ahOpen = true
  local posted
  local post = ES.AuctionSell.Post
  ES.AuctionSell.Post = function(itemID, n, unit) posted = { itemID = itemID, n = n, unit = unit } end
  local ok, cur = pcall(BatchCurrent)
  if ok and cur and cur.onClick then ok, cur = pcall(function() cur.onClick() return cur end) end
  ES.AuctionSell.Post = post
  ES.ahOpen = nil
  if not ok then error(cur, 0) end
  expect(cur and cur.saleRow == "ah", "el paso no es anunciar los kits: %s", tostring(cur and cur.title))
  return cur, posted or {}
end
local function Orange(s) return tostring(s or ""):find("|cffff9933", 1, true) ~= nil end
local DROPPED_TIP = "Ha bajado desde que empezaste el lote: se anuncia al precio del último escaneo para que se venda. Lo que dice Ganar dinero del lote sigue siendo lo que esperabas al empezarlo."
-- Las líneas que añade el tooltip de una fila
local function TooltipLines(fn, ...)
  local lines = {}
  local add, add2 = GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
  GameTooltip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " | " .. tostring(b) end
  local ok, err = pcall(fn, ...)
  GameTooltip.AddLine, GameTooltip.AddDoubleLine = add, add2
  if not ok then error(err, 0) end
  return table.concat(lines, "\n")
end

-- Bruno (15-12): «no me convence pulsar 2 veces para vender». Con la AH abierta, la fila de
-- anunciar comprueba sola su precio al pintarse; el primer clic ya anuncia, al de ahora
test("lote: la fila de anunciar comprueba sola el precio y un clic anuncia", function()
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice }
  local searched = 0
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searched = searched + 1 cb(4800) end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    local line, kit = KitBatch()
    line.price, line.done = 5000, 15
    BAGS[LIGHT_LEATHER], BAGS[kit] = 0, 5
    KitScan(kit, 5000)
    ES.ahOpen = true
    local posted
    local post = ES.AuctionSell.Post
    ES.AuctionSell.Post = function(itemID, n, unit) posted = { itemID = itemID, n = n, unit = unit } end
    local ok2, err2 = pcall(function()
      BatchCurrent() -- (pintar la fila: comprueba sola)
      expect_eq(searched, 1, "la fila no comprueba sola el precio en la AH")
      local cur = BatchCurrent()
      expect(cur and cur.onClick, "sin clic de anunciar")
      if cur and cur.onClick then cur.onClick() end
      expect(posted, "el primer clic no anuncia (vuelve a buscar)")
      if posted then expect_eq(posted.unit, 4800, "anuncia al precio de ahora") end
      expect_eq(searched, 1, "el clic vuelve a buscar")
    end)
    ES.AuctionSell.Post = post
    ES.ahOpen = nil
    if not ok2 then error(err2, 0) end
  end)
  ES.CanLiveSearch, ES.LiveMinPrice = unpack(saved)
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end)

test("lote: la fila de anunciar sigue comprobada al rato y un clic anuncia", function()
  -- Bruno 16-12: «sigue saliendo» el «pulsa otra vez para anunciar». La fila se comprobó,
  -- el asistente no se volvió a pintar y, pasados 90 s, el clic buscaba otra vez. (19-12: ya
  -- no se repasa sola cada 15 s, que buscaba en la AH sin parar; al llevar el ratón a la fila
  -- para pulsar, se vuelve a mirar, y el clic anuncia)
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, NOW }
  local searched = 0
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searched = searched + 1 cb(4800) end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    local line, kit = KitBatch()
    line.price, line.done = 5000, 15
    BAGS[LIGHT_LEATHER], BAGS[kit] = 0, 5
    KitScan(kit, 5000)
    ES.ahOpen = true
    local posted, printed
    local post, print0 = ES.AuctionSell.Post, ES.Print
    ES.AuctionSell.Post = function(itemID, n, unit) posted = { itemID = itemID, n = n, unit = unit } end
    ES.Print = function(_, msg) printed = msg end
    local ok2, err2 = pcall(function()
      local cur = BatchCurrent() -- (pintar la fila: comprueba sola)
      expect_eq(searched, 1, "la fila no comprueba sola el precio en la AH")
      -- Dos minutos y medio sin volver a pintar el asistente
      RunTimers(150)
      NOW = saved[3] + 150
      expect_eq(searched, 1, "sin el ratón encima, vuelve a buscar sola en la AH")
      -- El ratón llega a la fila (su tooltip): se vuelve a mirar, y el clic anuncia
      if cur and cur.tooltip then cur.tooltip(CreateFrame("Frame")) end
      expect_eq(searched, 2, "con el precio caducado, pasar el ratón no lo mira")
      if cur and cur.onClick then cur.onClick() end
      expect(posted, "pasado el rato, el clic no anuncia: %s", tostring(printed))
      if posted then expect_eq(posted.unit, 4800, "anuncia al precio comprobado") end
      ES.AuctionSell.HoverEnd()
    end)
    ES.AuctionSell.Post, ES.Print = post, print0
    ES.ahOpen = nil
    if not ok2 then error(err2, 0) end
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, NOW = unpack(saved)
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end)

test("lote: se anuncia al precio del último escaneo, no al de cuando empezaste", function()
  -- Escaneo nuevo con la más barata a 45s: a 45s (igualando, sin rebajar 1 cobre), no a 50s
  local cur, posted = KitSaleRow(4500)
  expect_eq(posted.unit, 4500, "precio del anuncio con la más barata a 45s")
  expect_eq(posted.n, 5, "kits anunciados")
  expect(tostring(cur.bannerSub):find(ES.Money(4500), 1, true), "el texto del clic no dice 45s: %s", tostring(cur.bannerSub))
  -- El escaneo no tiene el kit: al de cuando empezaste
  cur, posted = KitSaleRow(nil)
  expect_eq(posted.unit, 5000, "precio del anuncio sin el kit en el escaneo")
end)

test("lote: la fila de anunciar avisa si el precio ha bajado desde que empezaste", function()
  local cur, posted = KitSaleRow(4500)
  expect(Orange(cur.sub) and cur.sub:find(ES.Money(4500), 1, true) and cur.sub:find(ES.Money(5000), 1, true),
    "la fila no dice el precio de ahora y el de entonces en naranja: %s", tostring(cur.sub))
  expect_eq(posted.unit, 4500, "con el aviso se puede anunciar igual")
  local tip = TooltipLines(cur.tooltip, {})
  expect(tip:find(ES.L[DROPPED_TIP], 1, true), "el tooltip no explica el aviso:\n%s", tip)
  -- Más alto que al empezar: sin aviso
  cur = KitSaleRow(6000)
  expect(not Orange(cur.sub) and cur.sub:find(ES.Money(6000), 1, true), "con el precio más alto, aviso o precio mal: %s", tostring(cur.sub))
  tip = TooltipLines(cur.tooltip, {})
  expect(not tip:find(ES.L[DROPPED_TIP], 1, true), "con el precio más alto, el tooltip avisa")
end)

test("lote: anunciar usa el precio del escaneo que acabó después de pintar el paso", function()
  -- La fila, pintada con la más barata a 50s (anuncia a 50s)
  local cur = KitSaleRow(5000)
  local kit = cur and cur.item
  if not (kit and cur.onClick) then return end
  expect(tostring(cur.bannerSub):find(ES.Money(5000), 1, true), "la fila no se pintó a 50s: %s", tostring(cur.bannerSub))
  -- Acaba un escaneo nuevo con la más barata a 40s y no se vuelve a pintar la fila
  ES.db.scans[ES:RealmKey()] = { time = NOW + 60, items = {} }
  KitScan(kit, 4000)
  local posted
  local post = ES.AuctionSell.Post
  ES.AuctionSell.Post = function(itemID, n, unit) posted = { itemID = itemID, n = n, unit = unit } end
  ES.ahOpen = true
  local ok, err = pcall(cur.onClick)
  ES.AuctionSell.Post = post
  ES.ahOpen = nil
  if not ok then error(err, 0) end
  posted = expect(posted, "el clic no anuncia nada")
  if posted then
    expect_eq(posted.unit, 4000, "precio del anuncio tras el escaneo nuevo (más barata a 40s)")
    expect_eq(posted.n, 5, "kits anunciados")
  end
end)

test("lote: las subastas del asistente duran 24 h, sin selector", function()
  A = ES.Assistant
  local cur = KitSaleRow(5000)
  local hours
  local post = ES.AuctionSell.Post
  ES.AuctionSell.Post = function(itemID, n, unit, h) hours = h end
  ES.ahOpen = true
  local ok, err = pcall(cur.onClick)
  ES.AuctionSell.Post, ES.ahOpen = post, nil
  if not ok then error(err, 0) end
  expect_eq(hours, 24, "duración de las subastas del lote")
  A.Update()
  expect(A.Frame().duration == nil, "sigue el selector de duración: el lote se vende de una sola forma")
end)

test("el asistente sigue lo último que empezaste: la ruta, el lote y otra vez la ruta", function()
  A = ES.Assistant
  StartRoute("Tailoring", 1, 75)
  A.Update()
  expect_eq(A.State().profKey, "Tailoring", "con la ruta empezada")
  local top = A.Frame().topTab
  -- (el simulacro no guarda los tamaños: se apunta el último SetWidth)
  local width
  local setWidth = top.SetWidth
  top.SetWidth = function(self, w) width = w return setWidth(self, w) end
  A.FitTopTab()
  local routeW = width
  expect(A.Frame().mode:IsShown(), "sin el selector por tramos / ruta entera con la ruta")
  local lock = ES:RouteLock("Tailoring")
  KitBatch((lock.started or NOW) + 1)
  A.Update()
  expect_eq(A.State().profKey, A.BATCH, "con el lote empezado después")
  -- El lote no tiene modo de compra (y sus subastas duran siempre 24 h)
  expect(not A.Frame().mode:IsShown(), "el selector por tramos / ruta entera sale con el lote")
  -- La X se guarda en el lote
  A.Close()
  A.Update()
  expect(not A.Frame():IsShown(), "cerrado con la X, el asistente vuelve a salir con el lote")
  expect_eq(ES.charData.batch.assistantHidden, ES.charData.batch.started, "la X guardada en el lote")
  ES.Earn.StopBatch()
  A.Update()
  expect_eq(A.State().profKey, "Tailoring", "al dejar el lote")
  expect(A.Frame():IsShown(), "al dejar el lote el asistente no vuelve a la ruta")
  expect_eq(width, routeW, "al volver a la ruta, el ancho de la pestaña de arriba")
  top.SetWidth = setWidth
end, { state = "scan" })

test("el botón del asistente en Ganar dinero lo vuelve a abrir con el lote tras cerrarlo con la X", function()
  A = ES.Assistant
  OpenPage("money")
  ES:RenderEarn()
  local page = ES.earnPage
  expect(not page.assistButton:IsShown(), "el botón del asistente sale sin lote empezado")
  -- Una ruta empezada después del lote: el botón abre el lote igual
  KitBatch(NOW - 10)
  StartRoute("Tailoring", 1, 75)
  OpenPage("money") -- (empezar la ruta abre su página)
  ES:RenderEarn()
  expect(page.assistButton:IsShown(), "sin botón del asistente con el lote empezado")
  A.Update()
  expect_eq(A.State().profKey, "Tailoring", "antes de pulsarlo sigue la ruta, la última empezada")
  page.assistButton._scripts.OnClick(page.assistButton)
  expect_eq(A.State().profKey, A.BATCH, "pulsarlo no pasa al lote")
  expect(A.Frame():IsShown(), "pulsarlo no abre el asistente")
  -- Cerrado con la X: el botón lo vuelve a abrir
  A.Close()
  A.Update()
  expect(not A.Frame():IsShown(), "cerrado con la X, el asistente sigue a la vista")
  page.assistButton._scripts.OnClick(page.assistButton)
  expect(A.Frame():IsShown(), "tras la X, el botón no lo vuelve a abrir")
  expect_eq(A.State().profKey, A.BATCH, "tras la X, lo que sigue")
  -- Otra vez: lo cierra
  page.assistButton._scripts.OnClick(page.assistButton)
  expect(not A.Frame():IsShown(), "pulsarlo otra vez no lo cierra")
  ES.Earn.StopBatch()
  ES:RenderEarn()
  expect(not page.assistButton:IsShown(), "el botón del asistente sigue tras dejar el lote")
end, { state = "scan" })
