-- Farmeo padre (farm-parent-groups): un spot es zona + actividad + tipo de farmeo. Los sátiros
-- y los elementales de Felwood son dos tarjetas, cada una con sus farmeos. A3 trae `group` (la
-- clave) y `groupName` (el nombre) en cada farmeo; sin ellos, toda la zona, como antes.

local FELWOOD = 1448
local LIGHT_LEATHER = 2318

local function Farm(group, groupName, sessions)
  return { mapID = FELWOOD, activity = "mobs", weekly = false, players = 3, sessions = sessions or 3, hours = 4,
    minLevel = 50, maxLevel = 55, moneyPerHour = 9000, items = { { LIGHT_LEATHER, 12 } },
    group = group, groupName = groupName }
end

local function Community(farms)
  CraftersJournalCommunity = { v = 1, generated = NOW - 3600, sharing = true, member = true, uploadedThrough = 0,
    week = "2026-W49", total = #farms, farms = farms }
end

local function Keys()
  local out = {}
  for _, s in ipairs(ES.FarmData.Spots({ source = "community" })) do out[#out + 1] = s.key end
  table.sort(out)
  return table.concat(out, " ")
end

test("A3: group y groupName se leen; una clave mala o sin clave, toda la zona", function()
  Community({ Farm("jadefire", "  Jadefire\n Satyr "), Farm("Mal Clave", "No"), Farm(nil, "Sin clave"), Farm(7) })
  local farms = ES.FarmData.Read().farms
  expect_eq(farms[1].group, "jadefire", "clave")
  expect_eq(farms[1].groupName, "Jadefire Satyr", "nombre limpio")
  for i = 2, 4 do
    expect_eq(farms[i].group, nil, "sin clave buena " .. i)
    expect_eq(farms[i].groupName, nil, "sin nombre " .. i)
  end
end)

test("sátiros y oozes de Felwood: dos tarjetas con su clave y su nombre", function()
  Community({ Farm("jadefire", "Jadefire Satyr", 2), Farm("ooze", "Cursed Ooze", 1) })
  expect_eq(Keys(), FELWOOD .. ":mobs:jadefire " .. FELWOOD .. ":mobs:ooze", "claves")
  local s = ES.FarmData.Spot(FELWOOD .. ":mobs:jadefire")
  expect(s, "el spot por su clave")
  expect_eq(s.groupName, "Jadefire Satyr", "nombre")
  expect_eq(s.community.sessions, 2, "sus farmeos")
  -- El nombre del padre sale junto a la actividad (tarjeta, tooltip y detalle)
  local name = ES.FarmUI.ActivitiesName(s)
  -- (farm-qa-fixes 4) en español, el nombre de QuestieDB
  expect(name:find("Sátiro Fuego de Jade", 1, true), "en la línea de la actividad: %s", name)
  local d = ES.FarmUI.Detail(s.key)
  expect(d and d.zone:find("Sátiro Fuego de Jade", 1, true), "en el título del detalle")
end)

test("con una app de antes (sin group), varios de la misma zona no se pisan", function()
  Community({ Farm(nil, nil, 2), Farm(nil, nil, 1) })
  local spots = ES.FarmData.Spots({ source = "community" })
  expect_eq(#spots, 2, "dos tarjetas")
  expect(spots[1].key ~= spots[2].key, "claves distintas")
end)

test("sin padre: la clave de siempre y el nombre de siempre", function()
  Community({ Farm(nil, nil, 2) })
  expect_eq(Keys(), FELWOOD .. ":mobs", "clave de toda la zona")
  local s = ES.FarmData.Spot(FELWOOD .. ":mobs")
  expect_eq(s.groupName, nil, "sin nombre")
  expect(not ES.FarmUI.ActivitiesName(s):find(ES.SEP, 1, true), "sin separador de más")
end)

---------------------------------------------------------------------------
-- Una mazmorra, una sola tarjeta; matar y desollar al mismo bicho, también (one-spot-per-dungeon,
-- Bruno 12-23: «Tendría que haber una única con todas las otras dentro»)
---------------------------------------------------------------------------
local ZULFARRAK, BLACKROCK = -209, -230
local SILK = 4306
local DAY = 86400

local function Run(day, seconds, killed)
  return { day = day * DAY, level = 48, seconds = seconds or 3600, moneyPerHour = 1000, items = { { SILK, 10, 10 } }, killed = killed }
end

local function Split(mapID, activity, group, sessions, hours, extra)
  local f = { mapID = mapID, activity = activity, weekly = false, players = 1, sessions = sessions, hours = hours,
    minLevel = 44, maxLevel = 50, moneyPerHour = 1000, items = { { SILK, 10 } }, group = group, groupName = group, samples = {} }
  for k, v in pairs(extra or {}) do f[k] = v end
  return f
end

local function Session(i, mapID, seconds, acts, extra)
  local s = { id = "s" .. i, started = 1000 + i * 10, ended = 1000 + i * 10 + seconds, char = "A-1", realm = "gm14", faction = "Alliance",
    level = 48, class = "ROGUE", segs = { { mapID = mapID, zone = "Z", time = seconds, instance = mapID < 0, group = false, acts = acts } } }
  for k, v in pairs(extra or {}) do s.segs[1][k] = v end
  return s
end

local function Act(loots, extra)
  local a = { money = 100, loots = loots, items = { [SILK] = loots } }
  for k, v in pairs(extra or {}) do a[k] = v end
  return a
end

local function Has(list, a)
  for _, b in ipairs(list or {}) do if a == b then return true end end
  return false
end

test("un archivo con Zul'Farrak partido por bichos: una sola tarjeta con todos los farmeos dentro", function()
  Community({
    Split(ZULFARRAK, "mobs", "sandfury", 41, 40, { players = 3, items = { { SILK, 10 }, { LIGHT_LEATHER, 5 } }, moneyPerHour = 1000,
      samples = { Run(30), Run(10) }, runsPerHour = 2, runSeconds = 1800, classes = { { "MAGE", 40 }, { "ROGUE", 1 } } }),
    Split(ZULFARRAK, "mobs", "scarab", 6, 10, { items = { { SILK, 20 } }, moneyPerHour = 6000, samples = { Run(20) }, weekly = true,
      minLevel = 40, runsPerHour = 1, runSeconds = 3600, classes = { { "ROGUE", 6 } } }),
    Split(ZULFARRAK, "chests", nil, 1, 0, { samples = { Run(40) }, note = "Entra por la izquierda." }),
    Split(ZULFARRAK, "mobs", nil, 1, 0, { samples = { Run(5) } }),
  })
  CraftersJournalCommunity.total = 9
  local data = ES.FarmData.Read()
  expect_eq(#data.farms, 1, "un farmeo")
  expect_eq(data.more, 5, "los que faltan no cambian al juntar")
  local f = data.farms[1]
  expect_eq(f.activity, "mobs", "actividad de la clave")
  expect_eq(f.group, nil, "sin padre")
  expect_eq(f.sessions, 49, "todas las sesiones")
  expect_eq(f.hours, 50, "todas las horas")
  expect_eq(f.players, 3, "jugadores: el mayor")
  expect_eq(f.minLevel, 40, "nivel más bajo")
  expect_near(f.moneyPerHour, 2000, 0.001, "dinero por hora según las horas")
  expect_near(f.items[1].perHour, 12, 0.001, "seda: 40 h a 10 y 10 h a 20")
  expect_near(f.items[2].perHour, 4, 0.001, "cuero: 40 h a 5 y 10 h a 0")
  expect_near(f.runsPerHour, 1.8, 0.001, "runs por hora")
  expect_near(f.runSeconds, 2000, 0.001, "duración de un run")
  expect(f.weekly, "de la semana si uno lo era")
  expect_eq(f.note, "Entra por la izquierda.", "la nota")
  expect_eq(table.concat(f.also, ","), "chests", "lo que se hizo de verdad")
  expect_eq(ES.FarmData.ClassCount(f, "ROGUE"), 7, "pícaros")
  local days = {}
  for i, s in ipairs(f.samples) do days[i] = s.day / DAY end
  expect_eq(table.concat(days, ","), "40,30,20,10,5", "todos los farmeos, del más reciente al más antiguo")
  expect_eq(Keys(), ZULFARRAK .. ":mobs", "una tarjeta")
  expect_eq(#ES.FarmData.Runs(ES.FarmData.Spots()[1].community).rows, 5, "y en el visor, los cinco")
end)

test("una clave de antes lleva a la tarjeta de ahora", function()
  Community({ Split(ZULFARRAK, "mobs", "sandfury", 2, 2), Split(FELWOOD, "skinning", "devilsaur", 1, 1) })
  expect_eq(ES.FarmData.Spot(ZULFARRAK .. ":mobs:sandfury").key, ZULFARRAK .. ":mobs", "la mazmorra por bicho")
  expect_eq(ES.FarmData.Spot(ZULFARRAK .. ":pickpocket").key, ZULFARRAK .. ":mobs", "la mazmorra por actividad")
  expect_eq(ES.FarmData.Spot(FELWOOD .. ":skinning:devilsaur").key, FELWOOD .. ":mobs:devilsaur", "el desuello")
  expect_eq(ES.FarmData.Spot(FELWOOD .. ":mining"), nil, "la que no hay")
  expect_eq(ES.FarmData.Spot("rota"), nil, "una clave rota")
end)

test("Profundidades de Roca Negra: robar y matar es una tarjeta; el filtro Robar la encuentra", function()
  Community({ Split(BLACKROCK, "pickpocket", "grim-patron", 4, 4, { also = { "mobs", "chests" } }), Split(BLACKROCK, "mobs", nil, 1, 1),
    Split(FELWOOD, "mobs", "jadefire", 1, 1, { also = { "pickpocket" } }) })
  local spots = ES.FarmData.Spots({ source = "community", activity = "pickpocket" })
  expect_eq(#spots, 1, "solo la mazmorra: matar sátiros y robarles de paso no es un farmeo de robar")
  expect_eq(spots[1].key, BLACKROCK .. ":mobs", "clave")
  expect_eq(spots[1].community.sessions, 5, "las cinco sesiones")
  expect(Has(spots[1].also, "pickpocket"), "Robar, en sus iconos")
  expect_eq(#ES.FarmData.Spots({ source = "community", activity = "herbalism" }), 0, "Herboristería, no")
end)

test("mundo abierto: desollar y matar a los mismos bichos, una tarjeta; otra familia, robar y hierbas, aparte", function()
  Community({
    Split(FELWOOD, "skinning", "devilsaur", 3, 3, { lootsPerHour = 30, also = { "mobs" } }),
    Split(FELWOOD, "mobs", "devilsaur", 1, 1, { lootsPerHour = 50 }),
    Split(FELWOOD, "mobs", "jadefire", 1, 1),
    Split(FELWOOD, "pickpocket", "jadefire", 1, 1),
    Split(FELWOOD, "herbalism", nil, 1, 1),
  })
  expect_eq(Keys(), table.concat({ FELWOOD .. ":herbalism", FELWOOD .. ":mobs:devilsaur", FELWOOD .. ":mobs:jadefire",
    FELWOOD .. ":pickpocket:jadefire" }, " "), "tarjetas")
  local s = ES.FarmData.Spot(FELWOOD .. ":mobs:devilsaur")
  expect_eq(s.community.sessions, 4, "las cuatro")
  expect_eq(table.concat(s.also, ","), "skinning", "también, desuello")
  expect_eq(s.community.lootsPerHour, 50, "despojos por hora: desollar no es otro bicho")
  local skin = ES.FarmData.Spots({ source = "community", activity = "skinning" })
  expect_eq(#skin, 1, "el filtro Desuello encuentra ese y no los otros de bichos")
  expect_eq(skin[1].key, s.key, "el del desuello")
end)

test("lo tuyo: varios farmeos de una mazmorra son una fila, con su tiempo una vez, y va a la tarjeta de la comunidad", function()
  local farm = ES.Farm.DB()
  farm.sessions[1] = Session(1, BLACKROCK, 3600, { pickpocket = Act(30), mobs = Act(5, { mobs = { [9545] = 5 } }) }, { runs = 1 })
  farm.sessions[2] = Session(2, BLACKROCK, 1800, { mobs = Act(20, { mobs = { [9545] = 20 } }) }, { runs = 2 })
  farm.sessions[3] = Session(3, BLACKROCK, 1800, { pickpocket = Act(10) }, { runs = 1 })
  -- (totals: cada actividad apuntó el tiempo entero)
  farm.totals[BLACKROCK] = { mobs = { time = 7200, money = 10, runs = 3, items = { [SILK] = 1 } },
    pickpocket = { time = 7200, money = 20, runs = 3, items = { [SILK] = 2 } } }
  local zones = ES.Farm.Zones()
  expect_eq(#zones, 1, "una fila")
  local row = zones[1]
  expect_eq(row.activity, "mobs", "actividad")
  expect_eq(row.sessions, 3, "sesiones")
  expect_eq(row.time, 3600 + 1800 + 1800 + 7200, "el tiempo de cada tramo, una vez")
  expect_eq(row.runs, 7, "las veces que se entró, también")
  expect_eq(row.items[SILK], 35 + 20 + 10 + 3, "todo lo que cayó")
  expect_eq(row.money, 400 + 30, "y el dinero")
  expect(Has(row.also, "pickpocket"), "Robar, en también")
  Community({ Split(BLACKROCK, "pickpocket", "grim-patron", 4, 4) })
  local spots = ES.FarmData.Spots()
  expect_eq(#spots, 1, "lo tuyo y lo de la comunidad, juntos")
  expect(spots[1].community and spots[1].own, "los dos")
  -- Sus runs: los tres, y solo dicen los bichos los que mataron
  local runs = ES.Farm.SpotRuns(BLACKROCK, "mobs").samples
  expect_eq(#runs, 3, "tres runs")
  expect_eq(runs[1].killed, nil, "solo robar: no dice cuántos mató")
  expect_eq(runs[2].killed, 20, "matar")
  expect_eq(runs[3].killed, 5, "robar y matar: los matados")
  expect_eq(runs[3].seconds, 3600, "su tiempo, una vez")
  expect_eq(runs[3].money, 200, "con el dinero de las dos")
  local loots = ES.Farm.SpotLoots(BLACKROCK, "mobs")
  expect_eq(loots.kills, 25, "bichos matados")
  expect_eq(loots.time, 5400, "en los tramos que lo dicen")
end)

test("lo tuyo: lo que más hiciste sale en también aunque no llegue al 25 % del tiempo", function()
  local farm = ES.Farm.DB()
  farm.sessions[1] = Session(1, ZULFARRAK, 36000, { mobs = Act(200) })
  farm.sessions[2] = Session(2, ZULFARRAK, 700, { herbalism = Act(9) })
  farm.sessions[3] = Session(3, ZULFARRAK, 700, { mobs = Act(9), chests = Act(1) })
  expect_eq(table.concat(ES.Farm.Zones()[1].also, ","), "herbalism", "las hierbas sí; un cofre de paso, no")
end)

test("matar y desollar al mismo bicho en un tramo no son dos", function()
  local farm = ES.Farm.DB()
  farm.sessions[1] = Session(1, FELWOOD, 3600, { mobs = Act(8, { mobs = { [5419] = 8 } }), skinning = Act(9, { mobs = { [5419] = 6, [5420] = 3 } }) })
  expect_eq(ES.Farm.Zones()[1].activity, "mobs", "una fila de bichos")
  local k = ES.Farm.SpotKills(FELWOOD, "mobs")
  expect_eq(k[5419], 8, "el mayor de los dos")
  expect_eq(k[5420], 3, "el que solo se desolló")
  expect_eq(ES.Farm.SpotRuns(FELWOOD, "mobs").samples[1].killed, 8, "matados")
end)

-- La lista «Sesiones» de la ficha, con la misma regla que el total y el visor: antes comparaba la
-- actividad exacta y las de solo robar o solo desollar no salían
test("ficha: la lista de tus sesiones enseña todas las del spot, también las de solo robar o desollar", function()
  local farm = ES.Farm.DB()
  farm.sessions[1] = Session(1, BLACKROCK, 3600, { pickpocket = Act(30), mobs = Act(5) }, { runs = 1 })
  farm.sessions[2] = Session(2, BLACKROCK, 1800, { pickpocket = Act(10) }, { runs = 1 })
  farm.sessions[3] = Session(3, FELWOOD, 1800, { skinning = Act(10) })
  farm.sessions[4] = Session(4, FELWOOD, 1800, { herbalism = Act(10) })
  for _, c in ipairs({ { BLACKROCK, 2 }, { FELWOOD, 1 } }) do
    local d = ES.FarmUI.Detail(c[1] .. ":mobs", "mine")
    expect_eq(#d.sessions, c[2], "sesiones de " .. c[1])
    local shown = 0
    for _, l in ipairs(ES.FarmUI.SessionLines(d.spot)) do if l.session then shown = shown + 1 end end
    expect_eq(shown, c[2], "filas de " .. c[1])
  end
  -- (la de robar y matar: su tiempo, una vez, y lo de las dos)
  local s = ES.FarmUI.Detail(BLACKROCK .. ":mobs", "mine").sessions[2]
  expect_eq(s.time, 3600, "tiempo")
  expect_eq(s.value, ES.Farm.Value({ [SILK] = 35 }, 200), "valor")
end)
