-- Viajes del asistente: el simulador de recados (tools/tests/trips.lua) sigue la ruta
-- paso a paso como un jugador y mide las yardas, los viajes, las vueltas atrás y los
-- viajes de más (openspec fewer-route-trips, D11).
--
-- Rutas 1-300 de las 8 profesiones, con los dos bandos y los dos modos de compra: cada
-- una tiene que llegar al final sin atascarse (sin mandar fabricar sin materiales o sin
-- la receta), sin ninguna vuelta atrás, y sus números no pueden subir (budget: la referencia está en
-- tools/tests/snapshots/trips.json; si bajan, se avisa y se pone al día con
-- --update-snapshots). Después, los casos reportados, como fallos conocidos hasta que se
-- arreglen.

local PROFS = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "FirstAid", "Leatherworking", "Tailoring" }

local function Route(prof, faction, whole)
  local res = SimulateRoute(prof, 1, 300, { faction = faction, whole = whole })
  local s = TripSummary(res)
  note("%d yd · %d viajes (%d al instructor) · %d vueltas atrás · %d de más · %d del nivel 3 · %s",
    s.yards, s.trips, s.trainer, s.back, s.avoidable, s.pending3, s.causes)
  for _, m in ipairs(res.pending3) do note("nivel 3: %s", m) end
  expect_eq(s.stuck, "", "la ruta se atasca")
  local plan = ProfessionPage(prof).plan
  local last = math.min(300, plan and (plan.reached or plan.to) or 300)
  expect(s.reached >= last, "llega a %d de %d", s.reached, last)
  local key = prof .. "." .. faction .. "." .. (whole and "entera" or "tramos")
  -- (lo mismo cada vez: las rutas y el simulador no tienen azar)
  budget(key .. ".yards", s.yards, 0.01)
  budget(key .. ".trips", s.trips, 0)
  -- (vueltas atrás: ninguna, en ninguna ruta; ver la spec route-errand-trips)
  expect_eq(s.back, 0, "vueltas atrás")
  budget(key .. ".avoidable", s.avoidable, 0)
end

for _, prof in ipairs(PROFS) do
  for _, faction in ipairs({ "Alliance", "Horde" }) do
    for _, whole in ipairs({ false, true }) do
      test(string.format("1-300 %s, %s, %s", prof, faction == "Horde" and "Horda" or "Alianza",
        whole and "ruta entera" or "por tramos"), function()
        Route(prof, faction, whole)
      end, { boot = false })
    end
  end
end

---------------------------------------------------------------------------
-- Casos reportados
---------------------------------------------------------------------------

-- Discord (captura): Alquimia 225-275 con "ruta entera", Alianza. El instructor de
-- Artesano más cercano es Shurome (Felwood): al llegar no tiene vendedor de viales y te
-- mandaba a uno a 1500 yd; y luego volvías a él a por la receta de 230
test("Alquimia 225-275, ruta entera, Alianza (Shurome): un viaje al instructor y nada de más", function()
  local res = SimulateRoute("Alchemy", 225, 275, { faction = "Alliance", whole = true })
  local s = TripSummary(res)
  note("%d yd · %d viajes · %s", s.yards, s.trips, s.causes)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  expect_eq(s.trainer, 1, "viajes al instructor")
  expect_eq(s.back, 0, "vueltas atrás")
  expect_eq(s.avoidable, 0, "viajes de más")
end, { boot = false })

-- Peletería 1-300 de la Alianza: Artesano se puede entrenar a 200 en Drakk Stonehand
-- (The Hinterlands), pero no hace falta hasta 225. Iba a 203 solo a por él (y, con la
-- ruta entera, a por el Silken Thread de Nioma, a su lado) y volvía a 225 a por Cured
-- Rugged Hide. Ahora se espera al viaje que hace falta de todos modos: una sola vez
-- (una prueba por modo: el simulador empieza de cero en cada una)
for _, whole in ipairs({ false, true }) do
  test(string.format("Peletería 1-300, Alianza, %s: un solo viaje a Drakk Stonehand (%s espera)",
    whole and "ruta entera" or "por tramos", whole and "el hilo de Nioma, a su lado," or "Artesano"), function()
    local res = SimulateRoute("Leatherworking", 1, 300, { faction = "Alliance", whole = whole })
    local s = TripSummary(res)
    expect_eq(s.stuck, "", "atasco")
    local place
    for _, e in ipairs(res.log) do
      if e.title:find("Artesano", 1, true) then place = e.place end
    end
    expect(place, "la ruta no entrena Artesano")
    local trips = 0
    for _, e in ipairs(res.log) do
      if e.place == place and not e.start and e.yards > TRIP_PLACE_YARDS then
        trips = trips + 1
        note("%s: viaje a %d: %s", whole and "entera" or "tramos", e.rank, TripPlain(e.title))
      end
    end
    expect_eq(trips, 1, "viajes al sitio de Drakk Stonehand")
  end, { boot = false })
end

-- Alquimia 230-300, Horda: la receta de Elixir of Superior Defense se vende en
-- Orgrimmar; hoy se pide a 265, tras ir a Felwood, y obliga a volver
test("Alquimia 230-300, ruta entera, Horda: Recipe: Elixir of Superior Defense al salir de Orgrimmar", function()
  local res = SimulateRoute("Alchemy", 230, 300, { faction = "Horde", whole = true })
  local at, left
  for i, e in ipairs(res.log) do
    if not left and not e.start then left = i end
    if not at and e.title:find("Superior Defense", 1, true) then at = i end
  end
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect(at, "la ruta no pide la receta de Elixir of Superior Defense")
  expect(res.log[at].start, "la receta se pide fuera de Orgrimmar (a %d)", res.log[at].rank)
  expect(not left or at < left, "la receta se pide después de salir de Orgrimmar (a %d)", res.log[at].rank)
  -- (y antes que la AH: así la compra ya pide los materiales de sus pasos)
  for i = 1, at - 1 do
    expect(res.log[i].cause ~= "AH", "la AH va antes que la receta (%s)", res.log[i].title)
  end
end, { boot = false })

-- Las recetas de otra ciudad, de otro continente, de misión o de botín (las que no se
-- venden en la ciudad de salida): su viaje sale en la lista del nivel 3, pendiente de
-- que el coste de la ruta cuente los viajes, y es una sola visita por sitio (Cocina de
-- la Horda: Grub, Tari'qa, Vendor-Tron 1000, Gikkix...)
test("recetas de otra ciudad: en la lista del nivel 3 y una sola visita por sitio", function()
  local res = SimulateRoute("Cooking", 1, 300, { faction = "Horde", whole = true })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  local trips, seen = 0, {}
  for _, e in ipairs(res.log) do
    if e.cause == "receta" and not e.start and e.yards > TRIP_PLACE_YARDS then
      trips = trips + 1
      expect(not seen[e.place], "se vuelve al sitio %d a por otra receta (%s)", e.place, e.title)
      seen[e.place] = true
      local listed = false
      for _, p in ipairs(res.pending3) do
        if e.recipe and p:find(tostring(e.recipe), 1, true) then listed = true end
      end
      expect(listed, "el viaje a por «%s» no sale en la lista del nivel 3", e.title)
    end
  end
  expect(trips > 0, "la ruta no va a por ninguna receta fuera de la ciudad: la prueba no prueba nada")
end, { boot = false })

-- Auditoría con la simulación de las rutas (tools/sim_web.py), ruta entera:
--   · Cocina de la Alianza a 1: la compra se paraba en la receta de Slitherskin Mackerel
--     (Kriggon Talsone, Westfall, sin stock limitado): ibas a Westfall y volvías a la AH
--     de Stormwind a por el pescado. Ahora la AH primero (Planner.WholeStop)
-- (hasta 24: a 25, la receta de Skywall Souffle es de misión de Zephras Isle y sí para la
-- compra, como Thistle Tea a 65; la ruta la usa desde que Forever la abarató el 25 nov 2026)
test("Cocina 1-24, ruta entera, Alianza: la AH antes que la receta de Westfall, sin volver", function()
  local res = SimulateRoute("Cooking", 1, 24, { faction = "Alliance", whole = true })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  expect_eq(s.avoidable, 0, "viajes de más")
  expect_eq(s.afterRecipe, 0, "vueltas a comprar tras la receta")
  local ah, recipe
  for i, e in ipairs(res.log) do
    if not ah and e.cause == "AH" then ah = i end
    if not recipe and e.cause == "receta" and not e.start then recipe = i end
  end
  expect(ah and recipe, "la ruta no compra en la AH o no va a por ninguna receta fuera de Stormwind")
  expect(ah < recipe, "la receta de %s va antes que la AH", tostring(res.log[recipe].recipe))
end, { boot = false })

--   · Ingeniería: lo que sobraba de Coarse Dynamite subía de 90 a 97, en el paso de Silver
--     Contact (salían 35 menos), y a 145, 7 Large Copper Bomb con lo que sobraba gastaban
--     Silver Contact del colchón de las Big Bronze Bomb: a 145 había que volver a la AH a
--     por ellos (Planner.Leftover)
for _, faction in ipairs({ "Alliance", "Horde" }) do
  test(string.format("Ingeniería 1-170, ruta entera, %s: lo que sobra no deja sin Silver Contact",
    faction == "Horde" and "Horda" or "Alianza"), function()
    local res = SimulateRoute("Engineering", 1, 170, { faction = faction, whole = true })
    local s = TripSummary(res)
    for _, m in ipairs(res.moves) do note("%s", m) end
    expect_eq(s.stuck, "", "atasco")
    for _, e in ipairs(res.log) do
      expect(not (e.cause == "AH" and e.rank > 1 and e.title:find("Silver Contact", 1, true)),
        "a %d vuelve a la AH: %s", e.rank, e.title)
    end
    expect_eq(s.avoidable, 0, "viajes de más")
  end, { boot = false })
end

--   (por tramos, lo mismo a 90: lo que sobraba se gastaba en mitad del paso de Silver
--   Contact y a 146 había que fabricar otra vez 10 Silver Contact)
test("Ingeniería 1-170, por tramos, Alianza: lo que sobra no se gasta en el paso de Silver Contact", function()
  local again = {}
  local res = SimulateRoute("Engineering", 1, 170, { faction = "Alliance", whole = false, record = function(e)
    if e.kind == "prepara" and e.title:find("Silver Contact", 1, true) then again[#again + 1] = e.rank .. ": " .. e.title end
  end })
  local s = TripSummary(res)
  expect_eq(s.stuck, "", "atasco")
  expect(not again[1], "vuelve a fabricar los Silver Contact del paso: %s", table.concat(again, "; "))
end, { boot = false })

-- Por tramos, lo que no se vende junto a la AH donde estás se compra hasta el final del
-- paso (Planner.PhaseNeed): si no, cada tramo era ir a la AH y además a ese vendedor.
-- Sastrería a 282: el Rune Thread de Darnall (Moonglade), y otra vez a 299 (a 237 y a 282
-- sí: son pasos distintos, y el de 282 espera a su receta). Desde que el simulador sitúa
-- Mount Hyjal (donde está el patrón de 282), el vendedor más cercano es Lardan (Ashenvale):
-- se cuenta cualquier vendedor de Rune Thread
test("Sastrería 1-300, por tramos, Alianza: una sola vez a por Rune Thread en el paso de la Mooncloth Reagent Bag", function()
  local res = SimulateRoute("Tailoring", 1, 300, { faction = "Alliance", whole = false })
  local s = TripSummary(res)
  expect_eq(s.stuck, "", "atasco")
  local trips = {}
  for _, m in ipairs(res.moves) do
    local rank = tonumber(m:match("^(%d+):"))
    if rank and rank >= 282 and m:find("Rune Thread", 1, true) then trips[#trips + 1] = m end
  end
  for _, m in ipairs(trips) do note("%s", m) end
  expect(trips[1], "la ruta no va a por Rune Thread desde 282: la prueba no prueba nada")
  expect(#trips == 1, "va %d veces a por Rune Thread desde 282: %s", #trips, table.concat(trips, "; "))
end, { boot = false })

-- Lo que mide el simulador (tools/tests/trips.lua):
--   · la vuelta a la AH tras una receta que paraba la compra sigue siéndolo aunque antes
--     pases por un vendedor de otro sitio (Cocina de la Alianza a 176: Vendor-Tron 1000,
--     Maliynn y la AH);
--   · por tramos, volver a la AH a por el tramo siguiente es lo que hace ese modo: va
--     aparte de las de más (Herrería de la Horda a 75, de Snarl a la AH de Orgrimmar)
test("Cocina 1-200, por tramos, Alianza: la AH tras la receta de Jungle Stew, pasando por Maliynn", function()
  local res = SimulateRoute("Cooking", 1, 200, { faction = "Alliance", whole = false })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  local found
  for _, m in ipairs(res.moves) do
    if m:find("Tiger Meat", 1, true) then found = m break end
  end
  expect(found, "la ruta no compra Tiger Meat: la prueba no prueba nada")
  expect(found:find("(tras la receta)", 1, true), "la vuelta a por Tiger Meat no cuenta como tras la receta: %s", found)
end, { boot = false })

test("Herrería 1-150, por tramos, Horda: volver a la AH a por el tramo siguiente no es de más", function()
  local res = SimulateRoute("Blacksmithing", 1, 150, { faction = "Horde", whole = false })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  expect(s.nextPhase > 0, "ninguna vuelta a la AH por el tramo siguiente: la prueba no prueba nada")
  expect_eq(s.avoidable, 0, "viajes de más")
end, { boot = false })

--   · llegar al sitio en el que ya estás no es un viaje (Alquimia de la Horda a 75: de
--     Shimra, en una punta de Orgrimmar, a Yelmak, junto a la AH de la que saliste);
--   · las vueltas que pide la ruta van aparte de las de más: a Odd Child a 177 a por la
--     Greater Discolored Healing Potion, que solo se aprende entonces, y luego a la AH a
--     por sus materiales, que esperaban a esa receta (de misión)
test("Alquimia 1-80, ruta entera, Horda: cruzar la ciudad donde estás no es un viaje", function()
  local res = SimulateRoute("Alchemy", 1, 80, { faction = "Horde", whole = true })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  for _, m in ipairs(res.moves) do expect(not m:find("Yelmak", 1, true), "ir a Yelmak cuenta como viaje: %s", m) end
  expect_eq(s.avoidable + s.trainerAgain + s.afterRecipe, 0, "vueltas a un sitio ya visitado")
end, { boot = false })

test("Alquimia 1-300, ruta entera, Alianza: las vueltas que pide la ruta no son de más", function()
  local res = SimulateRoute("Alchemy", 1, 300, { faction = "Alliance", whole = true })
  local s = TripSummary(res)
  for _, m in ipairs(res.moves) do note("%s", m) end
  expect_eq(s.stuck, "", "atasco")
  expect(s.trainerAgain > 0, "ninguna vuelta al instructor por lo que solo se aprende entonces: la prueba no prueba nada")
  expect(s.afterRecipe > 0, "ninguna vuelta a comprar tras una receta: la prueba no prueba nada")
  expect_eq(s.avoidable, 0, "viajes de más")
end, { boot = false })

-- Rutas que empiezan a mitad (encontradas simulando cada profesión desde cada 25 niveles):
--   · Encantamiento desde 200: la ruta fabrica la Runed Truesilver Rod de 220 (compra sus
--     materiales), pero su fila "Herramienta:" solo lo decía y el asistente pasaba al
--     encantamiento que la necesita, sin ella. Ahora la fila es aprender su receta y
--     fabricarla, y va antes que el paso;
--   · Ingeniería desde 200 con la ruta entera: la Mithril Gyro-Shot sale en 246-250 y en
--     256-260; lo que sobraba de las Hi-Explosive Bomb subía por encima del primero y su
--     fila de aprenderla se quedaba allí: a 256 mandaba fabricarla sin saberla
-- (una prueba por caso: el simulador empieza de cero en cada una)
local MID_ROUTES = {
  { "Enchanting", 200, "Alliance", false }, { "Enchanting", 200, "Alliance", true },
  { "Enchanting", 200, "Horde", false }, { "Enchanting", 200, "Horde", true },
  { "Engineering", 200, "Alliance", true }, { "Engineering", 200, "Horde", true },
}
for _, c in ipairs(MID_ROUTES) do
  local prof, from, faction, whole = c[1], c[2], c[3], c[4]
  test(string.format("%s %d-300, %s, %s: llega sin fabricar sin herramienta ni receta", prof, from,
    faction == "Horde" and "Horda" or "Alianza", whole and "ruta entera" or "por tramos"), function()
    local res = SimulateRoute(prof, from, 300, { faction = faction, whole = whole })
    local s = TripSummary(res)
    note("%d yd · %d viajes · %s", s.yards, s.trips, s.causes)
    expect_eq(s.stuck, "", "atasco")
    expect_eq(s.reached, 300, "nivel al acabar")
    expect_eq(s.back, 0, "vueltas atrás")
  end, { boot = false })
end

-- Alquimia 200-300 (Discord): ninguna vuelta atrás, con los dos bandos y los dos modos;
-- con "ruta entera", tampoco ningún viaje de más (una prueba por caso: el simulador
-- empieza de cero en cada una)
local ALCHEMY_200 = {
  -- { bando, ruta entera, fallo conocido }
  { "Alliance", false, nil }, { "Alliance", true, nil },
  { "Horde", false, nil }, { "Horde", true, nil },
}
for _, c in ipairs(ALCHEMY_200) do
  local faction, whole = c[1], c[2]
  test(string.format("Alquimia 200-300, %s, %s: ninguna vuelta atrás%s", faction == "Horde" and "Horda" or "Alianza",
    whole and "ruta entera" or "por tramos", whole and " ni viaje de más" or ""), function()
    local res = SimulateRoute("Alchemy", 200, 300, { faction = faction, whole = whole })
    local s = TripSummary(res)
    note("%d yd · %d viajes · %s", s.yards, s.trips, s.causes)
    for _, m in ipairs(res.moves) do note("%s", m) end
    expect_eq(s.stuck, "", "atasco")
    expect_eq(s.back, 0, "vueltas atrás")
    if whole then expect_eq(s.avoidable, 0, "viajes de más") end
  end, { boot = false, known = c[3] })
end

-- Recados sin sitio adonde ir (la web de la simulación: «Sin destino conocido»). El
-- asistente no mandaba a nadie: la misión de Formula: Enchant Bracer - Lesser Healing
-- Power la da Halea, que QuestieDB marca de ningún bando (WP.QuestStarter), y el
-- Artesano de Encantamiento lo enseña Annora, dentro de Uldaman (sin posición: ahora, su
-- entrada en Tierras Inhóspitas). Y los de Mount Hyjal (mapa 2482, de Forever: Dala
-- Fairmaw, Pexmit, Kal'tinzan), que el simulador no situaba: tools/tests/maps.lua salía solo
-- de los mapas de Era; ahora también de los de Forever
for _, faction in ipairs({ "Alliance", "Horde" }) do
  test(string.format("Encantamiento 200-260, %s: todo recado lleva a alguien con sitio (Halea, Annora)",
    faction == "Horde" and "Horda" or "Alianza"), function()
    local res = SimulateRoute("Enchanting", 200, 260, { faction = faction })
    local none = {}
    for _, m in ipairs(res.pending3) do
      if m:find("sin destino", 1, true) then none[#none + 1] = m end
    end
    expect_eq(TripSummary(res).stuck, "", "atasco")
    expect(#none == 0, "%d recados sin destino:\n    %s", #none, table.concat(none, "\n    "))
  end, { boot = false })
end
for _, faction in ipairs({ "Alliance", "Horde" }) do
  test(string.format("Sastrería 250-300, %s: todo recado lleva a alguien con sitio (Mount Hyjal)",
    faction == "Horde" and "Horda" or "Alianza"), function()
    local res = SimulateRoute("Tailoring", 250, 300, { faction = faction })
    local none = {}
    for _, m in ipairs(res.pending3) do
      if m:find("sin destino", 1, true) then none[#none + 1] = m end
    end
    expect_eq(TripSummary(res).stuck, "", "atasco")
    expect(#none == 0, "%d recados sin destino:\n    %s", #none, table.concat(none, "\n    "))
  end, { boot = false })
end