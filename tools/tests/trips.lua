-- Simulador de recados del asistente: sigue una ruta paso a paso como un jugador que
-- hace lo que le dice el asistente, y mide los viajes (openspec fewer-route-trips, D11).
--
--   UseRealMaps()                      C_Map y la posición del jugador con tools/tests/maps.lua
--   TripYards(npcA, npcB)              yardas entre dos PNJ (WP.Yards: cruzar de continente
--                                      cuesta TRIP_CROSS_YARDS más lo que hay desde donde llegas)
--   SimulateRoute(prof, from, to, { faction = "Horde", whole = true, start = npcID, trace = true })
--     -> { yards, trips, trainer, back, avoidable, pending3 = { ... }, causes = { ... },
--          moves = { "texto", ... }, log = { { rank, cause, title, recipe, place, start, yards } },
--          stuck = motivo o nil, reached, slots }
--     Con o.record(e): cada vuelta, lo que pasó (para tools/sim_web.py): { i, rank, after,
--       title, sub, level, kind, npc, zone, map, pos, move = { yards, from, to, back,
--       extra, place } o nil, made, slots, stuck }
--   Viajes de más ("avoidable"): volver a la ciudad de salida o a un sitio ya visitado. Los
--   de una receta fuera de la ciudad de salida, o sin sitio que medir, van aparte
--   (pending3: el nivel 3, que no entra en este change), y también los que pide la ruta
--   y no el orden de los recados: volver a un instructor a por lo que solo se aprende
--   ahora (trainerAgain), volver a comprar tras una receta que paraba la compra
--   (afterRecipe; ver Planner.WholeStop) y, por tramos, volver a la AH a por el tramo
--   siguiente (nextPhase)
--
-- El jugador empieza junto a un subastador de la capital de su bando (Stormwind u
-- Orgrimmar). En cada vuelta mira el paso actual del asistente (ES:RouteLines con las
-- compras, lo mismo que pinta el asistente):
--   · con destino (go): va a ese PNJ y hace lo que pide (comprar: lo de la AH va al
--     correo; recoger el correo; entrenar; comprar la receta);
--   · fabricar: fabrica sin moverse, subiendo puntos con la probabilidad de cada nivel
--     (lo esperado, sin suerte), hasta el siguiente nivel en el que pasa algo.
-- Un sitio es un grupo de PNJ a menos de TRIP_PLACE_YARDS. Un viaje es ir a otro sitio.
-- Una vuelta atrás es llegar a un sitio para hacer algo que ya se podía hacer allí la
-- última vez que te fuiste.

-- (las del addon: Waypoints.lua)
TRIP_PLACE_YARDS = ES.Waypoints.PLACE_YARDS
TRIP_CROSS_YARDS = ES.Waypoints.CROSS_YARDS

-- Junto a un subastador de la capital: Stormwind (1453) y Orgrimmar (1454)
TRIP_START_MAPS = { Alliance = 1453, Horde = 1454 }

local function Vec(a, b) return { x = a, y = b, GetXY = function(self) return self.x, self.y end } end

-- Posición en el mundo { continente, x, y } de un sitio de un mapa (0-1), o nil
function MapToWorld(map, x, y)
  local r = MAP_RECTS[map]
  if not (r and x and y) then return nil end
  return { r[1], r[4] - y * (r[4] - r[2]), r[5] - x * (r[5] - r[3]) }
end

-- El juego, con los mapas de verdad: C_Map.GetWorldPosFromMapPos y UnitPosition (dónde
-- está el jugador: SIM_POS)
function UseRealMaps()
  CreateVector2D = Vec
  C_Map = C_Map or {}
  C_Map.GetWorldPosFromMapPos = function(map, v)
    local w = MapToWorld(map, v.x, v.y)
    if not w then return nil end
    return w[1], Vec(w[2], w[3])
  end
  UnitPosition = function(u)
    if u == "player" and SIM_POS then return SIM_POS[2], SIM_POS[3], 0, SIM_POS[1] end
  end
  if ES.Waypoints and ES.Waypoints.ResetCache then ES.Waypoints.ResetCache() end
end

function NpcWorld(npcID)
  local npc = npcID and ES.Waypoints.NPC(npcID)
  return npc and npc.map and MapToWorld(npc.map, npc.x, npc.y) or nil
end

-- (las del addon: en línea recta, y cruzar de continente con su coste fijo más lo que hay
-- desde donde llegas; ver WP.Yards)
local function Yards(a, b) return ES.Waypoints.Yards(a, b) end
TripDistance = Yards

function TripYards(a, b) return Yards(NpcWorld(a), NpcWorld(b)) end

-- El subastador de tu bando en la capital donde se empieza
function TripStart(faction)
  local map = TRIP_START_MAPS[faction]
  local best
  for _, id in ipairs(ES.Data.Auctioneers or {}) do
    local npc = ES.Waypoints.NPC(id)
    if npc and npc.map == map and (not best or id < best) then best = id end
  end
  return best
end

-- Qué recado es una fila (para las vueltas atrás: lo mismo, aunque cambie la cantidad)
local function ErrandKey(l)
  if l.buyRow then
    local ids = {}
    for _, it in ipairs(l.buyItems or {}) do ids[#ids + 1] = it.itemID end
    return "buy:" .. l.buyRow .. ":" .. table.concat(ids, ",")
  end
  if l.mailRow then return "mail" end
  if l.rankCap then return "rank:" .. l.rankCap end
  if l.trainerLearn or l.prepLearn then return "learn:" .. tostring(l.learnID or l.prepLearn) end
  if l.recipeName then return "recipe:" .. l.recipeName end
  if l.learnProfession then return "profession" end
  return nil
end
TripErrandKey = ErrandKey

local function Cause(l)
  if l.buyRow then return l.buyRow == "ah" and "AH" or l.buyRow == "vendor" and "vendedor" or "banco" end
  if l.mailRow then return "buzón" end
  if l.rankCap or l.trainerLearn or l.prepLearn or l.learnProfession then return "instructor" end
  if l.recipeName or l.learnRow then return "receta" end
  return "otro"
end

-- Texto sin colores ni iconos
function TripPlain(s)
  return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

local function FirstLevel(l)
  return tonumber(tostring(l.level or ""):match("^(%d+)"))
end

-- ¿Se puede hacer ya este recado? (las vueltas atrás solo cuentan lo que ya se podía)
local function Doable(l, rank)
  if l.done or l.notNow or not l.go then return false end
  if l.trainerLearn or l.prepLearn then return (l.learnAt or 0) <= rank end
  if l.rankCap then return (FirstLevel(l) or 0) <= rank end
  return true
end

-- Recados de comprar (lo que va a la AH, al vendedor, al banco o al buzón)
PURCHASE = { AH = true, vendedor = true, banco = true, ["buzón"] = true }

-- ¿El recado `l` es conseguir la receta en la que se paraba la compra? (ruta entera:
-- Planner.WholeStop; por tramos, una receta por conseguir: sus materiales no se piden
-- hasta tenerla, Planner.RecipePending)
function HeldRecipe(prof, l, rank, whole)
  local id = (l.recipeName or l.trainerLearn) and l.learnID
  local plan = id and ES:LockedPlan(prof)
  if not plan then return false end
  for _, st in ipairs(plan.steps or {}) do
    if st.id == id and st.to > rank then
      if not ES.Planner.RecipePending(plan, st) then return false end
      if not whole then return true end
      local stop = ES.Planner.WholeStop(plan, rank, plan.reached or plan.to or rank + 1, prof)
      return stop ~= nil and stop.id == id
    end
  end
  return false
end

-- Fabricar una vez la receta `r`: false si faltan materiales o la herramienta
local function CraftOnce(r)
  for _, rq in ipairs(r.r or {}) do
    if (BAGS[rq[1]] or 0) < rq[2] then return false end
  end
  for _, tool in ipairs(ES.Planner.RecipeTools(r) or {}) do
    if (BAGS[tool.item] or 0) < 1 then return false end
  end
  for _, rq in ipairs(r.r or {}) do BAGS[rq[1]] = BAGS[rq[1]] - rq[2] end
  if r.out then BAGS[r.out[1]] = (BAGS[r.out[1]] or 0) + (r.out[2] or 1) end
  return true
end

-- Las casillas de bolsa que ocupa lo que llevas (pilas de 20: lo normal en materiales)
local function Slots()
  local n = 0
  for _, q in pairs(BAGS) do if q > 0 then n = n + math.ceil(q / 20) end end
  return n
end

function SimulateRoute(prof, from, to, o)
  o = o or {}
  FACTION = o.faction or "Alliance"
  Boot("scan")
  -- (el oro: lo de la AH no se cobra, así que el jugador que sigue la ruta tiene para
  -- toda ella; con o.money, lo que digas. Ver Planner.WholeStop)
  MONEY = o.money or 1e9
  UseRealMaps()
  ES.db.prof[prof] = ES.db.prof[prof] or {}
  ES.db.prof[prof].byPhase = not o.whole
  local data = ES.Data[prof]
  local line = data.skillLine
  local start = o.start or TripStart(FACTION)
  SIM_POS = NpcWorld(start)
  expect(SIM_POS, "sin sitio de salida para %s", FACTION)
  -- Con la profesión a `from` y el tope de su rango (a 225, aún sin Artesano)
  -- (como StartRoute, pero con el tope del rango: la ruta cuenta con entrenar los rangos)
  local cap = math.min(300, math.max(75, math.ceil(from / 75) * 75))
  SKILLS[line] = { from, cap }
  OpenPage(prof)
  local page = ProfessionPage(prof)
  page.toBox._text = tostring(to)
  if page.toBox._scripts.OnEnterPressed then page.toBox._scripts.OnEnterPressed(page.toBox) end
  RunTimers()
  expect(page.plan and #page.plan.steps > 0, "%s: la página no tiene ruta que empezar", prof)
  ES:StartRoute(page)
  RunTimers()
  expect(ES:RouteLock(prof), "%s: la ruta no se fijó", prof)
  local acc = 0 -- (lo que va sumando la probabilidad de punto en el nivel actual)
  local res = { yards = 0, trips = 0, trainer = 0, back = 0, avoidable = 0, trainerAgain = 0, afterRecipe = 0, nextPhase = 0,
    pending3 = {}, causes = {}, moves = {}, log = {}, slots = Slots() }
  local held = false -- (se hizo el recado de una receta que paraba la compra; ver afterRecipe)
  local places = {} -- { pos, arrivals, left = { [recado] = true }, start }
  local function PlaceOf(pos)
    for _, p in ipairs(places) do
      if Yards(p.pos, pos) <= TRIP_PLACE_YARDS then return p end
    end
    local p = { pos = pos, arrivals = 0, index = #places + 1 }
    places[#places + 1] = p
    return p
  end
  local here = PlaceOf(SIM_POS)
  here.start = true
  local scrolls = {} -- [receta] = pergamino comprado y aún sin aprender
  local lastState, same = nil, 0
  local lastEv -- (o.record: la vuelta en curso, para apuntarla si se atasca)
  res.iterations = 0
  for _ = 1, 4000 do
    res.iterations = res.iterations + 1
    local rank = SKILLS[line][1]
    if rank >= to then break end
    -- Lo comprado que ya se puede aprender (el pergamino de antes de tiempo)
    for id, scroll in pairs(scrolls) do
      local r = data.recipes[id]
      if r and rank >= (r.train or 0) then
        KNOWN_SPELLS[id], BAGS[scroll], scrolls[id] = true, nil, nil
      end
    end
    local lines = ES:RouteLines(prof, { buy = true, lean = true }) or {}
    local cur
    for _, l in ipairs(lines) do if l.current then cur = l break end end
    -- (sin paso actual y al final del plan: la ruta llega hasta ahí, Primeros auxilios a 270)
    local plan = ProfessionPage(prof).plan
    if not cur and plan and rank >= (plan.reached or plan.to or to) then break end
    if not cur then res.stuck = "sin paso actual a " .. rank break end
    if o.inspect then o.inspect(rank, lines, cur, SIM_POS) end
    -- (para o.record: lo que pasa en esta vuelta; se apunta al acabarla o al atascarse)
    local ev
    if o.record then
      ev = { i = res.iterations, rank = rank, title = TripPlain(cur.title), sub = TripPlain(cur.bannerSub or cur.sub),
        level = tostring(cur.level or ""), pos = SIM_POS,
        kind = cur.go and Cause(cur) or cur.stepRecipe and "fabrica" or cur.convert and "convierte"
          or cur.useItem and "pergamino" or cur.markHave and "marca" or cur.rankCap and "rango" or "otro" }
      lastEv = ev
    end
    if o.trace then
      res.moves[#res.moves + 1] = string.format("   · %d %s%s", rank, (tostring(cur.title):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")),
        cur.go and " (va)" or "")
    end
    -- (atascado: el mismo paso con todo igual varias veces)
    local state = tostring(cur.title) .. "|" .. rank .. "|" .. Slots()
    if state == lastState then same = same + 1 else same, lastState = 0, state end
    if same > 3 then res.stuck = "atascado en «" .. tostring(cur.title) .. "» a " .. rank break end
    if cur.go then
      local ok, npc = pcall(cur.go)
      local pos = ok and npc and NpcWorld(npc)
      if not pos then
        -- Sin sitio que medir (misión sin quien la da, un PNJ de un mapa nuevo de Forever
        -- como Mount Hyjal, 2482, que maps.lua no tiene): se hace sin moverse y se apunta
        -- aparte, con las del nivel 3
        res.pending3[#res.pending3 + 1] = string.format("%s a %d (sin destino: %s)",
          tostring(cur.recipeName or cur.learnName or TripPlain(cur.title)), rank, tostring(npc))
        pos = SIM_POS
      end
      local d = Yards(SIM_POS, pos)
      local key = ErrandKey(cur)
      if ev then
        local whom = ok and npc and ES.Waypoints.NPC(npc)
        ev.npc = whom and whom.name or nil
        ev.zone = whom and tostring(ES.Waypoints.ZoneName(whom) or whom.map) or nil
        ev.map = whom and whom.map or nil
        ev.nodest = not (ok and npc and NpcWorld(npc)) or nil
        ev.to = pos
      end
      -- (lejos de donde estabas, pero en el mismo sitio: del buzón de una punta de la
      -- ciudad al instructor de la otra, junto a la AH donde empezaste. No es un viaje)
      local there = d > TRIP_PLACE_YARDS and PlaceOf(pos)
      if there and there ~= here then
        -- Te vas: lo que quedaba por hacer aquí y ya se podía
        here.left = {}
        for _, l in ipairs(lines) do
          local k = ErrandKey(l)
          if k and l ~= cur and Doable(l, rank) then
            local ok2, id = pcall(l.go, true) -- (solo mirar: no fija instructores)
            local w = ok2 and id and NpcWorld(id)
            if w and Yards(w, here.pos) <= TRIP_PLACE_YARDS then here.left[k] = true end
          end
        end
        there.arrivals = there.arrivals + 1
        local cause = Cause(cur)
        res.trips = res.trips + 1
        res.yards = res.yards + d
        res.causes[cause] = (res.causes[cause] or 0) + 1
        if cause == "instructor" then res.trainer = res.trainer + 1 end
        local back = there.left and key and there.left[key]
        if back then res.back = res.back + 1 end
        -- Viaje de más: volver a la ciudad de salida o a un sitio ya visitado. Los de una
        -- receta que no se vende en la ciudad de salida, aparte (nivel 3), y también,
        -- aparte, los que pide la ruta y no el orden de los recados (nivel 3: el plan no
        -- cambia de receta por los viajes):
        --   · again: volver a un instructor a por lo que solo se aprende ahora (no se
        --     podía la última vez que te fuiste de allí: si no, es una vuelta atrás);
        --   · afterRecipe: volver a comprar tras una receta que paraba la compra (stock
        --     limitado, misión, sin oro; ver Planner.WholeStop): sus materiales esperaban
        --     a tenerla
        local extra = there.start or there.arrivals > 1
        local recipeTrip = cause == "receta" and not there.start
        local again = extra and not recipeTrip and cause == "instructor" and not back
        local afterRecipe = extra and not recipeTrip and not again and held and PURCHASE[cause]
        -- (por tramos: volver a la AH a por el tramo siguiente, que al irte aún no se
        -- pedía, es lo que hace ese modo de compra. Al vendedor no: lo que solo se vende
        -- lejos de la AH se compra hasta el final del paso, ver Planner.PhaseNeed)
        local nextPhase = extra and not recipeTrip and not again and not afterRecipe and not o.whole
          and not back and (cause == "AH" or cause == "buzón")
        if recipeTrip then
          if there.arrivals == 1 then res.pending3[#res.pending3 + 1] = string.format("%s a %d", tostring(cur.recipeName), rank) end
        elseif again then
          res.trainerAgain = res.trainerAgain + 1
        elseif afterRecipe then
          res.afterRecipe = res.afterRecipe + 1
        elseif nextPhase then
          res.nextPhase = res.nextPhase + 1
        elseif extra then
          res.avoidable = res.avoidable + 1
        end
        local avoidable = extra and not recipeTrip and not again and not afterRecipe and not nextPhase
        local who = ok and npc and ES.Waypoints.NPC(npc)
        res.moves[#res.moves + 1] = string.format("%d: %s %dyd -> %s%s%s", rank, TripPlain(cur.title),
          math.floor(d + 0.5), who and (who.name .. " (" .. tostring(ES.Waypoints.ZoneName(who) or who.map) .. ")") or "?",
          back and " VUELTA ATRÁS" or "", avoidable and " (de más)" or again and " (instructor otra vez)"
            or afterRecipe and " (tras la receta)" or nextPhase and " (tramo siguiente)" or "")
        if ev then
          ev.move = { yards = math.floor(d + 0.5), back = back and true or nil, extra = avoidable or nil,
            again = again or nil, afterRecipe = afterRecipe or nil, nextPhase = nextPhase or nil,
            recipeTrip = recipeTrip or nil, place = there.index }
        end
        here = there
        -- (held sigue hasta ponerse a fabricar: lo que esperaba a la receta puede estar en
        -- más de un sitio ya visitado. Sastrería 253 tras Pexmit en Mount Hyjal: la AH de
        -- Everlook y el Rune Thread de Darnall, los dos vistos antes de tener el patrón.
        -- Volver a un sitio a por algo que ya se podía comprar al irse sigue siendo una
        -- vuelta atrás)
      end
      -- (la receta que paraba la compra: lo de después espera a tenerla, y se compra al
      -- volver, hasta ponerse a fabricar; ver afterRecipe)
      if HeldRecipe(prof, cur, rank, o.whole) then held = true end
      SIM_POS = pos
      -- (cada recado, con su sitio: para las pruebas de un caso concreto)
      res.log[#res.log + 1] = { rank = rank, cause = Cause(cur), title = TripPlain(cur.title), recipe = cur.recipeName,
        place = here.index, start = here.start or false, yards = d }
      -- Lo que pide el recado
      if cur.learnProfession then
        SKILLS[line] = { 1, 75 }
      elseif cur.buyRow == "ah" then
        for _, it in ipairs(cur.buyItems) do ES.Ledger.AddOnWay(it.itemID, it.quantity, "sim") end
        NOW = NOW + 11 -- (la misma compra repetida no se toma por la misma: DUP_WINDOW)
      elseif cur.buyRow then
        for _, it in ipairs(cur.buyItems) do BAGS[it.itemID] = (BAGS[it.itemID] or 0) + it.quantity end
      elseif cur.mailRow then
        for itemID, n in pairs(ES.Ledger.OnWayItems()) do BAGS[itemID] = (BAGS[itemID] or 0) + n end
      elseif cur.rankCap then
        SKILLS[line] = { rank, cur.rankCap }
        -- (y lo de «aprende también», como en el instructor)
        for _, l in ipairs(cur.alsoLearn or {}) do KNOWN_SPELLS[l.learnID] = true end
      elseif cur.trainerLearn or cur.prepLearn then
        KNOWN_SPELLS[cur.learnID or cur.prepLearn] = true
        for _, l in ipairs(cur.alsoLearn or {}) do KNOWN_SPELLS[l.learnID] = true end
      elseif cur.questFirst then
        QUESTS_DONE[cur.questFirst.q or 0] = true
      elseif cur.recipeName and cur.learnID then
        local r = data.recipes[cur.learnID]
        if r and rank >= (r.train or 0) then
          KNOWN_SPELLS[cur.learnID] = true
        elseif r and r.scroll then
          BAGS[r.scroll], scrolls[cur.learnID] = 1, r.scroll
        else
          KNOWN_SPELLS[cur.learnID] = true
        end
      elseif cur.markHave then
        cur.markHave()
      else
        res.stuck = "no sé hacer «" .. tostring(cur.title) .. "»"
        break
      end
      res.slots = math.max(res.slots, Slots())
    elseif cur.useItem and cur.learnID then
      -- El pergamino en las bolsas: aprenderlo
      KNOWN_SPELLS[cur.learnID], BAGS[cur.useItem], scrolls[cur.learnID] = true, nil, nil
    elseif cur.stepRecipe then
      local id = cur.stepRecipe
      local r = data.recipes[id] or ES:RecipeByID(id)
      if not ES:IsRecipeKnown(id) and not (r and (r.basic or r.intermediate)) then
        res.stuck = "manda fabricar sin la receta: " .. tostring(r and r.name or id)
        break
      end
      -- (la fila del paso lleva su tramo de niveles, "230–265"; la de preparar un
      -- intermedio, solo uno; la de lo que sobra de un paso acabado también da puntos)
      local skillStep = cur.leftover ~= nil or tostring(cur.level or ""):find("%D") ~= nil
      if skillStep then
        -- Hasta el siguiente nivel en el que pasa algo (otra fila) o hasta quedarse sin
        local stop = math.min(to, SKILLS[line][2])
        for _, l in ipairs(lines) do
          local lv = not l.done and FirstLevel(l)
          if lv and lv > rank and lv < stop then stop = lv end
        end
        local made = 0
        while rank < stop do
          local p = r.t and ES.Planner.Chance(r.t, rank) or 1
          if p <= 0 or not CraftOnce(r) then break end
          made = made + 1
          acc = acc + p
          if acc >= 1 - 1e-9 then acc, rank = acc - 1, rank + 1 SKILLS[line][1] = rank end
          if cur.leftover and made >= cur.leftover.crafts then break end
        end
        if ev then ev.made = made end
        if made > 0 then held = false end
        if made == 0 then
          if cur.markHave then cur.markHave() else res.stuck = "no puede fabricar «" .. tostring(cur.title) .. "» a " .. rank break end
        end
        if cur.leftover and made > 0 and cur.markHave then cur.markHave() end
      else
        -- Preparación (intermedios): lo que pide la fila, sin puntos
        local n = cur.craftCount or 1
        local made = 0
        for _ = 1, n do if CraftOnce(r) then made = made + 1 else break end end
        if ev then ev.made, ev.kind = made, "prepara" end
        if made == 0 then res.stuck = "no puede fabricar «" .. tostring(cur.title) .. "»" break end
      end
    elseif cur.convert then
      -- Esencias: clic derecho en las de origen, las veces que hagan falta
      local made = 0
      for _ = 1, 1000 do
        if not CraftOnce(cur.convert) then break end
        made = made + 1
        if (BAGS[cur.item] or 0) >= (cur.convertNeed or math.huge) then break end
      end
      if made == 0 then res.stuck = "no puede convertir «" .. tostring(cur.title) .. "»" break end
    elseif cur.markHave then
      cur.markHave()
    elseif cur.rankCap then
      SKILLS[line] = { rank, cur.rankCap } -- (Artesano de las secundarias: una misión)
    else
      res.stuck = "no sé hacer «" .. tostring(cur.title) .. "»"
      break
    end
    if ev then
      ev.after, ev.slots = SKILLS[line][1], Slots()
      o.record(ev)
      lastEv = nil
    end
    RunTimers(1)
  end
  -- (o.record: dónde se quedó, con la vuelta en la que pasó si la hay)
  if o.record and res.stuck then
    local e = lastEv or { i = res.iterations, rank = SKILLS[line][1], title = "", kind = "atasco" }
    e.after, e.stuck, e.slots = SKILLS[line][1], res.stuck, Slots()
    o.record(e)
  end
  if res.stuck and o.trace then
    -- (con la traza: las filas del asistente donde se quedó)
    for _, l in ipairs(ES:RouteLines(prof, { buy = true, lean = true }) or {}) do
      res.moves[#res.moves + 1] = string.format("     | %s %s%s%s", tostring(l.level or ""),
        (tostring(l.title):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")),
        l.done and " [hecho]" or "", l.current and " [actual]" or "")
    end
    local inv = {}
    for id, q in pairs(BAGS) do if q > 0 then inv[#inv + 1] = (ES:ItemName(id) or id) .. "×" .. q end end
    table.sort(inv)
    res.moves[#res.moves + 1] = "     bolsas: " .. table.concat(inv, ", ")
  end
  res.reached = SKILLS[line][1]
  res.yards = math.floor(res.yards + 0.5)
  return res
end

-- Resumen corto de una simulación (para la instantánea y las notas)
function TripSummary(res)
  local causes = {}
  for k, v in pairs(res.causes) do causes[#causes + 1] = k .. "=" .. v end
  table.sort(causes)
  return {
    yards = res.yards, trips = res.trips, trainer = res.trainer, back = res.back,
    avoidable = res.avoidable, trainerAgain = res.trainerAgain, afterRecipe = res.afterRecipe, nextPhase = res.nextPhase,
    pending3 = #res.pending3, causes = table.concat(causes, " "),
    reached = res.reached, stuck = res.stuck or "",
  }
end
