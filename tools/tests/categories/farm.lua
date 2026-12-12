-- Farmeo: la grabadora de sesiones (Farm.lua), lo guardado (formato A1) y los farmeos de
-- la comunidad (FarmData.lua, formato A3). Los ids de hechizo y los tipos de GUID son los
-- de Classic; en Forever están por comprobar en el juego (add-farming-tab, tarea 1.1)

local Farm = ES.Farm
local TANARIS, UNGORO = 1446, 1449
local MINING, HERBALISM, SKINNING, PICKPOCKET = 2575, 2366, 8613, 921
local CREATURE = "Creature-0-1-0-0-5419-0000000001"
local NODE = "GameObject-0-1-0-0-1731-0000000002"
local BAG_ITEM = "Item-1-0-4000000000000001"
local LINEN, LIGHT_LEATHER, COPPER_ORE, SMALLFISH, SILK, STRANGE_DUST = 2589, 2318, 2770, 6291, 4306, 10940

-- Farmeo está en desarrollo (ES.FarmEnabled, Core.lua): encendido solo en la copia del
-- desarrollador, la que carga DevTools.lua, como estas pruebas. Las de Farmeo apagado
-- (al final) arrancan como lo publicado (Package) o con /cj farmeo off (OffState)
local function OffState(name)
  local db = Fixtures.State(name or "scan")
  db.devFarm = false
  return db
end
-- Como el zip publicado: sin DevTools.lua (ni su marca ni sus comandos). Antes de Boot
local function Package() ES.devToolsLoaded, ES.DevCommand = nil, nil end

local function Link(itemID) return "|cffffffff|Hitem:" .. itemID .. "::::::::::|h[Item " .. itemID .. "]|h|r" end
-- El enlace con el color de calidad del cliente nuevo (|cnIQ2: verde), como en Forever
local function QualityLink(quality)
  return function(itemID) return "|cnIQ" .. quality .. ":|Hitem:" .. itemID .. "::::::::60:::::|h[Item " .. itemID .. "]|h|r" end
end

-- El jugador en una zona (con su nombre y tipo de mapa)
local function Zone(mapID, name)
  SetMapInfo(mapID, name or ("Zona " .. mapID), 3, 1414)
  SetPlayerMap(mapID)
  FireEvent("ZONE_CHANGED_NEW_AREA")
end

local function Wait(seconds) NOW = NOW + seconds end

-- El chat de botín propio de un objeto
local function ChatLoot(itemID, qty, link)
  link = link or Link
  if qty and qty > 1 then
    FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF_MULTIPLE, link(itemID), qty))
  else
    FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, link(itemID)))
  end
end

-- Un despojo completo: hechizo (si lo hay), LOOT_READY, el chat de lo que entra en las
-- bolsas y LOOT_CLOSED. opts: spell, fishing, guid, money (cobre), take = false (no se
-- coge nada: bolsas llenas), chatDelay (s entre cerrar la ventana y el chat), link (cómo
-- escribe el chat el enlace del objeto)
local function Loot(items, opts)
  opts = opts or {}
  local guid = opts.guid or CREATURE
  if opts.spell then FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-" .. opts.spell, opts.spell) end
  LOOT.slots, LOOT.fishing = {}, opts.fishing or false
  if opts.money then LOOT.slots[#LOOT.slots + 1] = { money = true, guid = guid } end
  for _, it in ipairs(items) do LOOT.slots[#LOOT.slots + 1] = { itemID = it[1], qty = it[2] or 1, guid = guid } end
  FireEvent("LOOT_READY", true)
  local function Chat()
    if opts.take == false then return end
    for _, it in ipairs(items) do ChatLoot(it[1], it[2] or 1, opts.link) end
    if opts.money then FireEvent("CHAT_MSG_MONEY", string.format(YOU_LOOT_MONEY, string.format(COPPER_AMOUNT, opts.money))) end
  end
  if opts.chatDelay then
    FireEvent("LOOT_CLOSED")
    Wait(opts.chatDelay)
    Chat()
  else
    Chat()
    FireEvent("LOOT_CLOSED")
  end
  LOOT.slots = {}
end

-- Recargar la interfaz (o salir y volver `away` segundos después)
local function Reload(away)
  FireEvent("PLAYER_LOGOUT")
  local db = CraftersJournalDB
  Wait(away or 0)
  Boot(db)
end

local function Act(session, mapID, act)
  for _, seg in ipairs(session.segs) do
    if seg.mapID == mapID then return seg.acts[act], seg end
  end
end

local function Start(mapID)
  SetMapInfo(mapID or TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(mapID or TANARIS)
  return Farm.Start()
end

---------------------------------------------------------------------------
-- Start, Pausa y Stop: el tiempo
---------------------------------------------------------------------------
test("empezar: sesión en marcha con su formato", function()
  expect_eq(Farm.State(), nil, "sin sesión")
  local cur = Start()
  expect_eq(Farm.State(), "running", "estado")
  expect_eq(ES.db.farm.v, 1, "farm.v")
  expect(cur.id:match("^[0-9a-z]+$") and #cur.id == 12, "id en base 36 de 12: %s", cur.id)
  expect_eq(Farm.Start(), nil, "no empieza otra con una en marcha")
end)

test("pausa de 5 minutos: ni el tiempo ni el botín cuentan", function()
  local cur = Start()
  Wait(600)
  Loot({ { LINEN, 1 } })
  expect(Farm.Pause(), "pausar")
  expect_eq(Farm.State(), "paused", "estado")
  Loot({ { SILK, 2 } })
  Wait(300)
  expect(Farm.Resume(), "reanudar")
  expect_eq(Farm.Elapsed(cur), 600, "segundos en marcha")
  local a = Act(cur, TANARIS, "mobs")
  expect_eq(a.items[LINEN], 1, "lo de antes de la pausa")
  expect_eq(a.items[SILK], nil, "lo despojado en pausa")
  Wait(60)
  expect_eq(Farm.Elapsed(cur), 660, "tras reanudar sigue contando")
end)

test("recargar la interfaz: la sesión sigue con su tiempo y su botín", function()
  local cur = Start()
  Wait(600)
  Loot({ { LINEN, 3 } })
  local id = cur.id
  Reload()
  cur = Farm.Current()
  expect(cur, "la sesión no sigue")
  expect_eq(cur.id, id, "id")
  expect_eq(Farm.State(), "running", "estado")
  -- (Boot deja pasar hasta 30 s de juego con sus temporizadores, el del recorrido también:
  -- esos sí cuentan)
  local t = Farm.Elapsed(cur)
  expect(t >= 600 and t <= 630, "segundos tras recargar: %s", t)
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 3, "botín")
  Wait(30)
  Loot({ { LINEN, 1 } })
  expect_eq(Farm.Elapsed(cur), t + 30, "sigue contando")
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 4, "sigue grabando")
end)

test("salir del juego una hora: el tiempo de fuera no cuenta", function()
  local cur = Start()
  Wait(600)
  Loot({ { LINEN, 1 } })
  Reload(3600)
  cur = Farm.Current()
  expect(cur, "la sesión no sigue")
  local t = Farm.Elapsed(cur)
  expect(t >= 600 and t <= 630, "segundos sin la hora de fuera: %s", t)
  Wait(120)
  local saved = Farm.Stop()
  expect_eq(Farm.Elapsed(saved), t + 120, "segundos al parar")
  expect(saved.ended - saved.started >= 720, "las horas del servidor abarcan el tiempo en marcha")
end)

test("una sesión en pausa sigue en pausa tras recargar", function()
  local cur = Start()
  Wait(100)
  Loot({ { LINEN, 1 } })
  Farm.Pause()
  Reload(500)
  expect_eq(Farm.State(), "paused", "estado")
  expect(not Farm.Listening(), "en pausa no escucha")
  Wait(100)
  expect_eq(Farm.Elapsed(Farm.Current()), 100, "segundos")
end)

---------------------------------------------------------------------------
-- Eventos solo con la sesión en marcha (D9)
---------------------------------------------------------------------------
test("sin sesión: el botín y el chat no registran ni tocan nada", function()
  local f = CreateFrame("Frame") -- (para que FireEvent conozca los eventos)
  expect(not Farm.Listening(), "escucha sin sesión")
  -- (el cambio de zona sí se escucha siempre: es el aviso de zona de farmeo, FarmUI.CheckZone)
  for _, e in ipairs({ "LOOT_READY", "LOOT_CLOSED", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY" }) do
    expect_eq(FireEvent(e, "player"), 0, "marcos que escuchan " .. e)
  end
  Loot({ { LINEN, 1 } }, { money = 15 })
  expect_eq(ES.db.farm, nil, "no crea nada en lo guardado")
  Start()
  expect(FireEvent("LOOT_CLOSED") >= 1, "en marcha sí escucha")
  Farm.Pause()
  expect_eq(FireEvent("LOOT_CLOSED"), 0, "en pausa no")
  Farm.Resume()
  Farm.Stop()
  expect_eq(FireEvent("CHAT_MSG_LOOT", "x"), 0, "tras parar no")
  local _ = f
end)

---------------------------------------------------------------------------
-- La actividad sale del origen del botín (D1) y solo cuenta lo que entra (D2)
---------------------------------------------------------------------------
test("desollar va a skinning, no a mobs", function()
  local cur = Start()
  Loot({ { LIGHT_LEATHER, 2 } }, { spell = SKINNING })
  expect_eq(Act(cur, TANARIS, "skinning").items[LIGHT_LEATHER], 2, "skinning")
  expect_eq(Act(cur, TANARIS, "mobs"), nil, "mobs")
end)

test("matar y despojar: el objeto y el dinero van a mobs", function()
  local cur = Start()
  Loot({ { LINEN, 1 } }, { money = 15 })
  local a = Act(cur, TANARIS, "mobs")
  expect_eq(a.items[LINEN], 1, "Linen Cloth")
  expect_eq(a.money, 15, "cobres")
  expect_eq(a.loots, 1, "despojos")
end)

test("el hechizo de desollar solo vale para su despojo", function()
  local cur = Start()
  Loot({ { LIGHT_LEATHER, 1 } }, { spell = SKINNING })
  Wait(2)
  Loot({ { LINEN, 1 } })
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 1, "el cadáver siguiente es mobs")
  expect_eq(Act(cur, TANARIS, "skinning").items[LINEN], nil, "no skinning")
end)

test("minar va a mining; herborizar, a herbalism; un cofre, a chests", function()
  local cur = Start()
  Loot({ { COPPER_ORE, 3 } }, { spell = MINING, guid = NODE })
  Loot({ { 765, 2 } }, { spell = HERBALISM, guid = NODE })
  Loot({ { 858, 1 } }, { guid = NODE, money = 40 })
  expect_eq(Act(cur, TANARIS, "mining").items[COPPER_ORE], 3, "mining")
  expect_eq(Act(cur, TANARIS, "herbalism").items[765], 2, "herbalism")
  expect_eq(Act(cur, TANARIS, "chests").items[858], 1, "chests")
  expect_eq(Act(cur, TANARIS, "chests").money, 40, "dinero del cofre")
end)

test("un hechizo de recolección de hace más de 10 s no cuenta", function()
  local cur = Start()
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-2575", MINING)
  Wait(11)
  Loot({ { COPPER_ORE, 1 } }, { guid = NODE })
  expect_eq(Act(cur, TANARIS, "mining"), nil, "mining")
  expect_eq(Act(cur, TANARIS, "chests").items[COPPER_ORE], 1, "chests")
end)

test("pescar va a fishing", function()
  local cur = Start()
  Loot({ { SMALLFISH, 1 } }, { fishing = true, guid = NODE })
  expect_eq(Act(cur, TANARIS, "fishing").items[SMALLFISH], 1, "fishing")
end)

test("robar va a pickpocket", function()
  local cur = Start()
  Loot({ { 5428, 1 } }, { spell = PICKPOCKET, money = 30 })
  local a = Act(cur, TANARIS, "pickpocket")
  expect_eq(a.items[5428], 1, "objeto")
  expect_eq(a.money, 30, "dinero")
end)

-- (el cirílico va con escapes: la prueba de glifos de test_ui.py solo lo admite en los
-- archivos del ruso. Son los textos del cliente ruso del chat de botín y sus monedas)
test("cliente en ruso: minar cuenta en mining igual", function()
  LOOT_ITEM_SELF = "\208\146\208\176\209\136\208\176 \208\180\208\190\208\177\209\139\209\135\208\176: %s."
  LOOT_ITEM_SELF_MULTIPLE = "\208\146\208\176\209\136\208\176 \208\180\208\190\208\177\209\139\209\135\208\176: %sx%d."
  YOU_LOOT_MONEY = "\208\146\208\176\209\136\208\176 \208\180\208\190\208\177\209\139\209\135\208\176: %s"
  GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d \208\183.", "%d \209\129.", "%d \208\188."
  Farm.ResetPatterns()
  local cur = Start()
  Loot({ { COPPER_ORE, 3 } }, { spell = MINING, guid = NODE })
  Loot({ { LINEN, 1 } }, { money = 15 })
  expect_eq(Act(cur, TANARIS, "mining").items[COPPER_ORE], 3, "mining")
  expect_eq(Act(cur, TANARIS, "mobs").money, 15, "dinero")
end)

test("textos del juego con argumentos numerados (%1$s)", function()
  LOOT_ITEM_SELF_MULTIPLE = "Recibes botín: %1$sx%2$d."
  LOOT_ITEM_SELF = "Recibes botín: %1$s."
  Farm.ResetPatterns()
  local itemID, qty = Farm.ParseLoot("Recibes botín: " .. Link(LINEN) .. "x4.")
  expect_eq(itemID, LINEN, "objeto")
  expect_eq(qty, 4, "cantidad")
  itemID, qty = Farm.ParseLoot("Recibes botín: " .. Link(LINEN) .. ".")
  expect_eq(qty, 1, "uno")
end)

-- Bug: con el color nuevo de los enlaces (|cnIQ2:) la cantidad salía del 2 de IQ2: todo
-- despojo de varios de un objeto verde contaba 2 (fix-farm-stack-count)
test("enlaces con color de calidad (|cnIQ2:): cada despojo cuenta su cantidad", function()
  local FELCLOTH, RUNECLOTH = 14256, 14047
  local cur = Start()
  Loot({ { FELCLOTH, 3 } }, { link = QualityLink(2) })
  Loot({ { FELCLOTH, 3 } }, { link = QualityLink(2) })
  Loot({ { RUNECLOTH, 12 } }, { link = QualityLink(1) })
  Loot({ { FELCLOTH, 1 } }, { link = QualityLink(2) })
  local a = Act(cur, TANARIS, "mobs")
  expect_eq(a.items[FELCLOTH], 7, "Felcloth: 3 + 3 + 1")
  expect_eq(a.items[RUNECLOTH], 12, "Runecloth")
  local itemID, qty = Farm.ParseLoot(string.format(LOOT_ITEM_SELF_MULTIPLE, QualityLink(4)(FELCLOTH), 20))
  expect_eq(itemID, FELCLOTH, "objeto")
  expect_eq(qty, 20, "cantidad de un épico")
end)

test("el dinero: oro, plata y cobre", function()
  expect_eq(Farm.ParseMoney("You loot 1 Gold, 2 Silver, 3 Copper"), 10203, "todo")
  expect_eq(Farm.ParseMoney("Your share of the loot is 5 Silver."), 500, "tu parte en grupo")
  expect_eq(Farm.ParseMoney("Received 5 Silver."), nil, "lo que no es botín")
end)

test("bolsas llenas: lo que se queda en el cadáver no cuenta", function()
  local cur = Start()
  Loot({ { SILK, 1 } }, { take = false })
  expect_eq(Act(cur, TANARIS, "mobs"), nil, "mobs")
  Wait(600)
  expect_eq(Farm.Stop(), nil, "sin botín no se guarda")
end)

test("botín que se lleva otro del grupo: no cuenta", function()
  local cur = Start()
  IN_GROUP = true
  LOOT.slots = { { itemID = SILK, qty = 1, guid = CREATURE } }
  FireEvent("LOOT_READY", true)
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM, "Otro", Link(SILK)))
  FireEvent("LOOT_CLOSED")
  expect_eq(Act(cur, TANARIS, "mobs"), nil, "mobs")
end)

test("recompensa de misión: ni el objeto ni el dinero cuentan", function()
  local cur = Start()
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_PUSHED_SELF, Link(SILK)))
  ChatLoot(SILK, 1) -- (aunque llegara como botín: no venía de una ventana de botín)
  FireEvent("CHAT_MSG_MONEY", "Received 5 Silver.")
  expect_eq(Act(cur, TANARIS, "mobs"), nil, "mobs")
end)

test("desencantar: no cuenta, ni su dinero va a mobs", function()
  local cur = Start()
  Loot({ { STRANGE_DUST, 2 } }, { guid = BAG_ITEM, money = 10 })
  expect_eq(next(cur.segs[1].acts), nil, "actividades")
end)

test("el chat 2 s después de cerrar la ventana cuenta; a los 6 s, no", function()
  local cur = Start()
  Loot({ { LINEN, 1 } }, { chatDelay = 2 })
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 1, "a los 2 s")
  Loot({ { SILK, 1 } }, { chatDelay = 6 })
  expect_eq(Act(cur, TANARIS, "mobs").items[SILK], nil, "a los 6 s")
end)

test("LOOT_READY repetido con la ventana abierta no duplica", function()
  local cur = Start()
  LOOT.slots = { { itemID = LINEN, qty = 2, guid = CREATURE } }
  FireEvent("LOOT_READY", true)
  FireEvent("LOOT_READY", true)
  ChatLoot(LINEN, 2)
  ChatLoot(LINEN, 2)
  FireEvent("LOOT_CLOSED")
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 2, "Linen Cloth")
end)

---------------------------------------------------------------------------
-- Tramos por mapa (D3), grupo e instancia
---------------------------------------------------------------------------
test("cambiar de zona: dos tramos con su tiempo y su botín", function()
  local cur = Start()
  Wait(1200)
  Loot({ { LINEN, 5 } })
  Zone(UNGORO, "Un'Goro Crater")
  Wait(600)
  Loot({ { SILK, 2 } })
  expect_eq(Farm.Elapsed(cur), 1800, "la sesión entera")
  expect_eq(#cur.segs, 2, "tramos")
  local a1, s1 = Act(cur, TANARIS, "mobs")
  local a2, s2 = Act(cur, UNGORO, "mobs")
  expect_eq(s1.time, 1200, "tiempo en la primera")
  expect_eq(s2.time, 600, "tiempo en la segunda")
  expect_eq(s2.zone, "Un'Goro Crater", "nombre para mostrar")
  expect_eq(a1.items[LINEN], 5, "botín de la primera")
  expect_eq(a1.items[SILK], nil, "lo de la segunda no está en la primera")
  expect_eq(a2.items[SILK], 2, "botín de la segunda")
end)

test("volver a la primera zona suma a su tramo", function()
  local cur = Start()
  Wait(100)
  Zone(UNGORO)
  Wait(50)
  Zone(TANARIS, "Tanaris")
  Wait(25)
  Loot({ { LINEN, 1 } })
  expect_eq(Farm.Elapsed(cur), 175, "la sesión entera")
  expect_eq(#cur.segs, 2, "tramos")
  local a, seg = Act(cur, TANARIS, "mobs")
  expect_eq(seg.time, 125, "tiempo")
  expect_eq(a.items[LINEN], 1, "botín")
end)

test("una subzona (micro) cuenta en su zona", function()
  SetMapInfo(1446, "Tanaris", 3, 1414)
  SetMapInfo(9999, "Gadgetzan", 5, 1446)
  SetPlayerMap(9999)
  local cur = Farm.Start()
  expect_eq(cur.segs[1].mapID, 1446, "mapa de zona")
  expect_eq(cur.segs[1].zone, "Tanaris", "nombre")
end)

test("despojar en grupo marca el tramo; la instancia también", function()
  local cur = Start()
  Loot({ { LINEN, 1 } })
  expect_eq(cur.segs[1].group, false, "en solitario")
  IN_GROUP = true
  Loot({ { LINEN, 1 } })
  expect_eq(cur.segs[1].group, true, "en grupo")
  IN_GROUP, IN_INSTANCE = false, true
  SetMapInfo(219, "Zul'Farrak", 4, 1446)
  SetPlayerMap(219)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  Loot({ { SILK, 1 } })
  local _, seg = Act(cur, 219, "mobs")
  expect_eq(seg.instance, true, "instancia")
  expect_eq(seg.group, false, "sin grupo en la instancia")
end)

---------------------------------------------------------------------------
-- Qué criaturas se despojan (acts.mobs, por el npcID del GUID): el mapa de la vista de
-- detalle pinta solo sus sitios
---------------------------------------------------------------------------
local OTHER_MOB = "Creature-0-1-0-0-5420-0000000003"

test("el npcID sale del GUID: criaturas y vehículos sí; objetos, mascotas y bolsas no", function()
  expect_eq(Farm.NpcID(CREATURE), 5419, "criatura")
  expect_eq(Farm.NpcID("Vehicle-0-1-0-0-1234-0000000005"), 1234, "vehículo")
  expect_eq(Farm.NpcID(NODE), nil, "veta")
  expect_eq(Farm.NpcID("Pet-0-1-0-0-416-0000000004"), nil, "mascota")
  expect_eq(Farm.NpcID(BAG_ITEM), nil, "objeto de las bolsas")
  expect_eq(Farm.NpcID(nil), nil, "sin GUID")
  expect_eq(Farm.NpcID("Creature-roto"), nil, "roto")
end)

test("despojar cuenta cada criatura en su actividad; la veta, la pesca y el cofre no", function()
  local cur = Start()
  Loot({ { LINEN, 1 } }, { money = 15 })
  Loot({ { LINEN, 1 } })
  Loot({ { LIGHT_LEATHER, 2 } }, { spell = SKINNING })
  Loot({ { 5428, 1 } }, { spell = PICKPOCKET })
  Loot({ { COPPER_ORE, 3 } }, { spell = MINING, guid = NODE })
  Loot({ { SMALLFISH, 1 } }, { fishing = true, guid = CREATURE })
  Loot({ { 858, 1 } }, { guid = NODE })
  expect_eq(Act(cur, TANARIS, "mobs").mobs[5419], 2, "dos cadáveres en mobs")
  expect_eq(Act(cur, TANARIS, "skinning").mobs[5419], 1, "uno desollado")
  expect_eq(Act(cur, TANARIS, "pickpocket").mobs[5419], 1, "uno robado")
  expect_eq(Act(cur, TANARIS, "mining").mobs, nil, "la veta no")
  expect_eq(Act(cur, TANARIS, "fishing").mobs, nil, "la pesca no (aunque el GUID parezca de criatura)")
  expect_eq(Act(cur, TANARIS, "chests").mobs, nil, "el cofre no")
  -- Botín en área: dos criaturas en la misma ventana cuentan una vez cada una
  LOOT.slots = { { itemID = LINEN, qty = 1, guid = CREATURE }, { itemID = SILK, qty = 1, guid = OTHER_MOB },
    { itemID = SILK, qty = 1, guid = OTHER_MOB } }
  FireEvent("LOOT_READY", true)
  ChatLoot(LINEN, 1)
  ChatLoot(SILK, 1)
  ChatLoot(SILK, 1)
  FireEvent("LOOT_CLOSED")
  local a = Act(cur, TANARIS, "mobs")
  expect_eq(a.mobs[5419], 3, "el primero, otra vez")
  expect_eq(a.mobs[5420], 1, "el segundo, una vez aunque diera dos cosas")
  expect_eq(a.loots, 3, "despojos: uno por ventana, como antes")
  -- Nada cogido (bolsas llenas): ni la criatura
  Loot({ { LINEN, 1 } }, { guid = OTHER_MOB, take = false })
  expect_eq(a.mobs[5420], 1, "sin coger nada no cuenta")
end)

---------------------------------------------------------------------------
-- El recorrido (ES.db.farmPaths): solo local, fuera de A1
---------------------------------------------------------------------------
local function At(x, y)
  C_Map.GetPlayerMapPosition = function(m, u)
    if u == "player" and x then return { GetXY = function() return x, y end } end
  end
end

test("el recorrido: un punto al empezar y cada 5 s si te mueves, redondeado a 3 decimales", function()
  SetPlayerMap(TANARIS)
  At(0.41234, 0.5)
  local cur = Start()
  local p = Farm.Path(cur.id, TANARIS)
  expect(p, "sin recorrido al empezar")
  expect_eq(#p, 2, "un punto")
  expect_eq(p[1], 0.412, "x con 3 decimales")
  -- Quieto (o casi): no apunta
  At(0.4132, 0.5)
  expect_eq(Farm.SamplePath(), false, "se movió menos de 0.003")
  At(0.42, 0.51)
  expect_eq(Farm.SamplePath(), true, "se movió")
  expect_eq(#p, 4, "dos puntos")
  -- Con el reloj: cada 5 s
  local n = 0
  C_Map.GetPlayerMapPosition = function()
    n = n + 1
    return { GetXY = function() return 0.1 + n * 0.01, 0.5 end }
  end
  RunTimers(16)
  expect_eq(#p / 2, 2 + 3, "tres más en 16 s")
  -- Sin posición (cueva, instancia): nada
  At(nil)
  expect_eq(Farm.SamplePath(), false, "sin posición")
  -- En pausa no apunta ni corre el reloj
  Farm.Pause()
  At(0.9, 0.9)
  expect_eq(Farm.SamplePath(), false, "en pausa")
  RunTimers(30)
  expect_eq(#p / 2, 5, "nada en pausa")
  -- Otra zona: su propia lista
  Farm.Resume()
  Zone(UNGORO, "Un'Goro")
  At(0.3, 0.3)
  Farm.SamplePath()
  expect(Farm.Path(cur.id, UNGORO), "Un'Goro aparte")
end)

test("el recorrido lleno: fuera uno de cada dos y apunta la mitad de veces", function()
  SetPlayerMap(TANARIS)
  At(0.001, 0.5)
  local cur = Start()
  for i = 2, 399 do
    At(i * 0.002, 0.5 + (i % 2) * 0.003)
    Farm.SamplePath()
  end
  local p = Farm.Path(cur.id, TANARIS)
  expect_eq(#p / 2, 399, "399 puntos")
  At(0.9, 0.9)
  Farm.SamplePath()
  p = Farm.Path(cur.id, TANARIS)
  expect_eq(#p / 2, 201, "con 400, la mitad (y el último)")
  expect_eq(p.every, 2, "apunta uno de cada dos")
  expect_eq(p[1], 0.001, "el primero sigue")
  expect_eq(p[#p - 1], 0.9, "el último sigue")
  local hits = 0
  for i = 1, 10 do
    At(0.1 + i * 0.01, 0.2)
    if Farm.SamplePath() then hits = hits + 1 end
  end
  expect_eq(hits, 5, "la mitad de las veces")
end)

test("el recorrido no va en la sesión (A1) y se borra con ella", function()
  SetPlayerMap(TANARIS)
  At(0.5, 0.5)
  local cur = Start()
  Loot({ { LINEN, 1 } })
  Wait(60)
  local s = Farm.Stop()
  expect(s and Farm.Path(s.id, TANARIS), "guardado aparte")
  expect_eq(s.path, nil, "nada en la sesión")
  for _, seg in ipairs(s.segs) do expect_eq(seg.path, nil, "nada en el tramo") end
  expect_eq(ES.db.farm.paths, nil, "nada en farm")
  -- Parar sin botín: fuera
  local c2 = Start()
  Wait(30)
  Farm.Stop()
  expect_eq(Farm.Path(c2.id, TANARIS), nil, "sesión sin guardar: sin recorrido")
  -- Reiniciar: fuera el de la reiniciada
  local c3 = Start()
  local c4 = Farm.Reset()
  expect_eq(Farm.Path(c3.id, TANARIS), nil, "la reiniciada")
  expect(Farm.Path(c4.id, TANARIS), "la nueva empieza el suyo")
  Farm.Stop()
  -- Borrar la sesión
  expect(Farm.Delete(s.id), "borrada")
  expect_eq(ES.db.farmPaths, nil, "sin recorridos, ni la tabla")
  -- Los de sesiones que ya no están se van al entrar
  ES.db.farmPaths = { huerfano = { [TANARIS] = { 0.1, 0.1, 0.2, 0.2 } } }
  Reload()
  expect_eq(ES.db.farmPaths, nil, "huérfano fuera al recargar")
  local _ = cur
end)

---------------------------------------------------------------------------
-- Guardar al parar: el formato A1 (D4). Si esta prueba cambia, cambia docs/FARM_FORMATS.md
---------------------------------------------------------------------------
local SESSION_FIELDS = { "id", "started", "ended", "char", "realm", "faction", "level", "class", "locale", "addon", "segs" }
local SEG_FIELDS = { "mapID", "zone", "time", "instance", "group", "acts" }
-- (mobs es opcional: solo en las actividades de criaturas con un GUID de criatura; aquí
-- las dos lo son)
local ACT_FIELDS = { "money", "loots", "items", "mobs" }

local function Keys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  return table.concat(keys, ",")
end
local function Sorted(list)
  local copy = {}
  for i, v in ipairs(list) do copy[i] = v end
  table.sort(copy)
  return table.concat(copy, ",")
end

test("la sesión guardada: todos los campos de A1 y ningún valor en oro", function()
  GetLocale = function() return "esES" end
  local started = NOW
  Start()
  Wait(900)
  Loot({ { LINEN, 4 } }, { money = 120 })
  Loot({ { LIGHT_LEATHER, 2 } }, { spell = SKINNING })
  Wait(100)
  local s = Farm.Stop()
  expect(s, "no se guardó")
  expect_eq(Farm.State(), nil, "sin sesión tras parar")
  expect_eq(#ES.db.farm.sessions, 1, "sesiones")
  expect(ES.db.farm.sessions[1] == s, "es la guardada")
  expect_eq(Keys(s), Sorted(SESSION_FIELDS), "campos de la sesión")
  expect_eq(s.started, started, "started (hora del servidor)")
  expect_eq(s.ended, started + 1000, "ended")
  expect_eq(s.char, ES:CharKey(), "char (local)")
  expect_eq(s.realm, "gm14", "realm: en Forever, el modo de juego")
  expect_eq(s.faction, "Alliance", "bando")
  expect_eq(s.level, 60, "nivel")
  expect_eq(s.class, "WARRIOR", "clase (classFile)")
  expect_eq(s.locale, "esES", "idioma del cliente")
  expect(type(s.addon) == "string" and s.addon ~= "", "versión del addon")
  expect_eq(#s.segs, 1, "tramos")
  local seg = s.segs[1]
  expect_eq(Keys(seg), Sorted(SEG_FIELDS), "campos del tramo")
  expect_eq(seg.mapID, TANARIS, "mapID")
  expect_eq(seg.time, 1000, "time")
  expect_eq(Keys(seg.acts), "mobs,skinning", "actividades")
  for act, a in pairs(seg.acts) do
    expect_eq(Keys(a), Sorted(ACT_FIELDS), "campos de " .. act)
    for itemID, n in pairs(a.items) do
      expect(type(itemID) == "number" and type(n) == "number" and n % 1 == 0, "%s: cantidades enteras por id", act)
    end
  end
  expect_eq(seg.acts.mobs.money, 120, "dinero")
  expect_eq(seg.acts.mobs.loots, 1, "despojos de mobs")
  expect_eq(seg.acts.mobs.items[LINEN], 4, "objetos")
  expect_eq(seg.acts.skinning.items[LIGHT_LEATHER], 2, "desuello")
  expect_eq(seg.acts.mobs.mobs[5419], 1, "la criatura despojada (npcID del GUID)")
  expect_eq(seg.acts.skinning.mobs[5419], 1, "y la desollada")
  -- (el recorrido no va aquí: es local, ES.db.farmPaths)
  expect_eq(ES.db.farm.paths, nil, "sin recorridos en farm")
end)

test("con reino (cliente anterior), realm es el reino", function()
  REALM = "Doomhowl"
  Start()
  Loot({ { LINEN, 1 } })
  Wait(10)
  expect_eq(Farm.Stop().realm, "Doomhowl", "realm")
end)

test("el id no cambia al recargar; dos sesiones tienen ids distintos", function()
  Start()
  Loot({ { LINEN, 1 } })
  Wait(10)
  local id1 = Farm.Stop().id
  Reload()
  Reload()
  expect_eq(ES.db.farm.sessions[1].id, id1, "id tras recargar")
  Start()
  Loot({ { LINEN, 1 } })
  Wait(10)
  local id2 = Farm.Stop().id
  expect(id1 ~= id2, "ids iguales: %s", id1)
  expect_eq(#ES.db.farm.sessions, 2, "sesiones")
end)

test("parar sin botín no guarda nada", function()
  Start()
  Wait(600)
  expect_eq(Farm.Stop(), nil, "devuelve")
  expect_eq(#ES.db.farm.sessions, 0, "sesiones")
  expect_eq(ES.db.farm.current, nil, "current")
end)

test("lo guardado roto o de otra forma no da error", function()
  for _, bad in ipairs({ "x", 5, { sessions = "no", totals = 3, current = "x" }, { current = { id = "a" } } }) do
    ES.db.farm = bad
    no_error(function()
      expect_eq(Farm.State(), nil, "sin sesión")
      expect_eq(#Farm.Zones(), 0, "zonas")
      Start()
      Loot({ { LINEN, 1 } })
      Wait(5)
      expect(Farm.Stop(), "graba")
    end)
  end
end)

---------------------------------------------------------------------------
-- Tope de sesiones (D6)
---------------------------------------------------------------------------
local function Fake(i, mapID, act, items, money, seconds)
  return { id = "fake" .. i, started = 1000 + i * 10, ended = 1000 + i * 10 + (seconds or 600), char = "A-1", realm = "gm14",
    faction = "Alliance", level = 60, class = "MAGE", locale = "enUS", addon = "dev",
    segs = { { mapID = mapID, zone = "Z", time = seconds or 600, instance = false, group = false,
      acts = { [act] = { money = money or 0, loots = 1, items = items } } } } }
end

local function Fill(n)
  local farm = Farm.DB()
  for i = 1, n do farm.sessions[i] = Fake(i, TANARIS, "mobs", { [LINEN] = i }, 10) end
  return farm
end

test("con 501 sesiones quedan 500 y la sacada está en totals", function()
  local farm = Fill(500)
  local before = Farm.Zones()[1]
  Start()
  Loot({ { SILK, 1 } })
  Wait(60)
  Farm.Stop()
  expect_eq(#farm.sessions, 500, "sesiones")
  expect_eq(farm.sessions[1].id, "fake2", "la más vieja ha salido")
  local t = farm.totals[TANARIS].mobs
  expect_eq(t.time, 600, "tiempo en totals")
  expect_eq(t.money, 10, "dinero en totals")
  expect_eq(t.items[LINEN], 1, "objetos en totals")
  -- («Tus farmeos» no cambia por mover una sesión a totals: lo mismo salvo la sesión nueva)
  local after = Farm.Zones()[1]
  expect_eq(after.time, before.time + 60, "tiempo de la zona")
  expect_eq(after.items[LINEN], before.items[LINEN], "Linen de la zona")
  expect_eq(after.money, before.money, "dinero de la zona")
end)

test("con uploadedThrough sale la más vieja de las subidas, no la más vieja de todas", function()
  local farm = Fill(501)
  -- la 1 es de otro personaje que aún no ha subido (más vieja); la app subió hasta la 3
  farm.sessions[1].started = 5000
  CraftersJournalCommunity = { v = 1, uploadedThrough = 1030, farms = {} }
  Farm.Trim()
  expect_eq(#farm.sessions, 500, "sesiones")
  expect_eq(farm.sessions[1].id, "fake1", "la no subida sigue")
  expect_eq(farm.sessions[2].id, "fake3", "ha salido la 2 (la más vieja subida)")
  expect_eq(farm.totals[TANARIS].mobs.items[LINEN], 2, "en totals")
end)

test("las criaturas de un spot se suman entre sesiones y siguen al salir a totals", function()
  local farm = Fill(500)
  farm.sessions[1].segs[1].acts.mobs.mobs = { [5419] = 4 }
  farm.sessions[2].segs[1].acts.mobs.mobs = { [5419] = 1, [5420] = 2 }
  local k = Farm.SpotKills(TANARIS, "mobs")
  expect_eq(k[5419], 5, "el basilisco en las dos")
  expect_eq(k[5420], 2, "el otro")
  expect_eq(Farm.SpotKills(TANARIS, "skinning"), nil, "otra actividad: ninguna")
  expect_eq(Farm.SpotKills(UNGORO, "mobs"), nil, "otra zona: ninguna")
  -- Al pasar de 500, la 1 sale a totals con sus criaturas: la suma no cambia
  Start()
  Loot({ { SILK, 1 } })
  Wait(60)
  Farm.Stop()
  expect_eq(farm.sessions[1].id, "fake2", "la más vieja ha salido")
  expect_eq(farm.totals[TANARIS].mobs.mobs[5419], 4, "en totals")
  k = Farm.SpotKills(TANARIS, "mobs")
  expect_eq(k[5419], 5 + 1, "la suma de antes más el de la sesión nueva")
  expect_eq(k[5420], 2, "el otro igual")
end)

test("el recorrido sale con su sesión de las 500", function()
  local farm = Fill(500)
  ES.db.farmPaths = { fake1 = { [TANARIS] = { 0.1, 0.1, 0.2, 0.2 } }, fake2 = { [TANARIS] = { 0.3, 0.3, 0.4, 0.4 } } }
  Start()
  Loot({ { SILK, 1 } })
  Wait(60)
  Farm.Stop()
  expect_eq(farm.sessions[1].id, "fake2", "la 1 ha salido")
  expect_eq(ES.db.farmPaths.fake1, nil, "su recorrido también")
  expect(ES.db.farmPaths.fake2, "el de la 2 sigue")
end)

---------------------------------------------------------------------------
-- Valor y oro por hora con los precios de ahora
---------------------------------------------------------------------------
local function SetPrice(itemID, price)
  ES.db.scans[ES:RealmKey()].items[itemID] = { listings = 5, quantity = 100, minUnit = price, avgUnit = price,
    sellers = 3, topShare = 0.3, median = price, ladder = { price, 100 } }
end

test("un escaneo nuevo cambia el valor de una sesión parada", function()
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 1 }
  SetPrice(SILK, 1000)
  Start()
  Wait(3600)
  Loot({ { SILK, 20 } })
  local s = Farm.Stop()
  local _, _, value = Farm.SessionLoot(s)
  expect_near(value, 20 * 950, 0.01, "valor con el primer precio (menos el 5 %)")
  expect_near(Farm.Zones()[1].perHour, 20 * 950, 0.01, "oro por hora de la zona")
  SetPrice(SILK, 2000)
  _, _, value = Farm.SessionLoot(s)
  expect_near(value, 20 * 1900, 0.01, "valor con el precio nuevo")
  expect_near(Farm.Zones()[1].value, 20 * 1900, 0.01, "valor de la zona")
end)

test("un objeto sin precio de AH vale lo del vendedor; y el mayor de los dos", function()
  ITEM_INFO[858] = { name = "Lesser Healing Potion", sell = 25 }
  ES.db.scans[ES:RealmKey()].items[858] = nil
  local v, source = Farm.ItemValue(858)
  expect_eq(v, 25, "vendedor")
  expect_eq(source, "vendor", "origen")
  SetPrice(858, 20) -- (en la AH deja 19: menos que el vendedor)
  expect_eq(Farm.ItemValue(858), 25, "el mayor")
  SetPrice(858, 100)
  v, source = Farm.ItemValue(858)
  expect_near(v, 95, 0.01, "AH neta")
  expect_eq(source, "ah", "origen")
end)

test("con 40 s no hay oro por hora; con 60 s sí", function()
  expect_eq(Farm.PerHour(1000, 40), nil, "40 s")
  expect_near(Farm.PerHour(1000, 60), 60000, 0.01, "60 s")
end)

---------------------------------------------------------------------------
-- «Tus farmeos» y las sesiones guardadas
---------------------------------------------------------------------------
test("dos personajes en la misma zona y actividad salen juntos", function()
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 0, 600)
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 0, 300)
  farm.sessions[2].char = "B-2"
  farm.sessions[3] = Fake(3, UNGORO, "mining", { [COPPER_ORE] = 1 }, 0, 300)
  local zones = Farm.Zones()
  expect_eq(#zones, 2, "filas")
  local row
  for _, z in ipairs(zones) do if z.mapID == TANARIS then row = z end end
  expect_eq(row.activity, "mining", "actividad")
  expect_eq(row.time, 900, "tiempo de los dos")
  expect_eq(row.items[COPPER_ORE], 15, "botín de los dos")
  expect_eq(row.sessions, 2, "sesiones")
end)

test("el oro por hora de una zona es el mismo antes y después de mover una sesión a totals", function()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 5 }
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 30, 600)
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 0, 300)
  local before = Farm.Zones()[1]
  local saved = Farm.MAX_SESSIONS
  Farm.MAX_SESSIONS = 1
  Farm.Trim()
  Farm.MAX_SESSIONS = saved
  expect_eq(#farm.sessions, 1, "sesiones")
  local after = Farm.Zones()[1]
  expect_eq(after.time, before.time, "tiempo")
  expect_near(after.perHour, before.perHour, 0.0001, "oro por hora")
  expect_eq(after.value, before.value, "valor")
end)

test("el detalle de una zona: cantidad, parte y valor de cada objeto", function()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 30 }
  ES.db.scans[ES:RealmKey()].items[COPPER_ORE], ES.db.scans[ES:RealmKey()].items[LINEN] = nil, nil
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mobs", { [COPPER_ORE] = 10, [LINEN] = 10 }, 0, 600)
  local row = Farm.Zones()[1]
  local items = Farm.ZoneItems(row)
  expect_eq(items[1].itemID, LINEN, "el que más vale, primero")
  expect_eq(items[1].count, 10, "cantidad")
  expect_eq(items[1].value, 300, "valor")
  expect_near(items[1].share, 0.75, 0.0001, "parte")
  expect_near(items[2].share, 0.25, 0.0001, "parte del otro")
end)

test("borrar quita la sesión y deja de contar en su zona", function()
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 })
  farm.sessions[2] = Fake(2, UNGORO, "mining", { [COPPER_ORE] = 5 })
  expect(Farm.Delete("fake1"), "borrar")
  expect_eq(#farm.sessions, 1, "sesiones")
  local zones = Farm.Zones()
  expect_eq(#zones, 1, "zonas")
  expect_eq(zones[1].mapID, UNGORO, "la que queda")
  expect(not Farm.Delete("no-existe"), "borrar una que no existe")
end)

test("no hay «no compartir»: ni la función ni sus textos", function()
  expect_eq(Farm.SetNoShare, nil, "Farm.SetNoShare")
  for _, key in ipairs({ "No se comparte.", "Clic: volver a compartirla.", "Clic: no compartirla.", "no se comparte" }) do
    expect(not ES.Locales.en[key], "sigue la clave «%s»", key)
  end
end)

---------------------------------------------------------------------------
-- Farmeos de la comunidad: leer el addon de datos (formato A3, D5)
---------------------------------------------------------------------------
local function Community(n, extra)
  local c = { v = 1, generated = NOW - 3600, sharing = true, member = false, uploadedThrough = 0,
    week = "2026-W49", total = 50, farms = {} }
  for i = 1, n do
    c.farms[i] = { mapID = TANARIS + i, activity = "skinning", weekly = true, players = 28, sessions = 61, hours = 74.5,
      minLevel = 44, maxLevel = 60, moneyPerHour = 1800, items = { { LIGHT_LEATHER, 41.2 }, { 8169, 3.1 } } }
  end
  for k, v in pairs(extra or {}) do c[k] = v end
  CraftersJournalCommunity = c
  return c
end

test("sin el addon de datos, con una tabla rota o de otro tipo: sin error", function()
  CraftersJournalCommunity = nil
  expect_eq(ES.FarmData.Read().state, "none", "sin la global")
  for _, bad in ipairs({ "texto", 7, {}, { v = "1" }, { v = 0 } }) do
    CraftersJournalCommunity = bad
    no_error(function() expect_eq(ES.FarmData.Read().state, "none", "rota") end)
    expect_eq(ES.FarmData.UploadedThrough(), nil, "uploadedThrough")
  end
  CraftersJournalCommunity = { v = 1, farms = { "x", { mapID = "a" }, { mapID = 5, activity = "dancing" },
    { mapID = 5, activity = "mining", items = { "x", { "a", 1 }, { 2770, 3 } } } }, total = "muchos", generated = "ayer" }
  local data = ES.FarmData.Read()
  expect_eq(#data.farms, 1, "solo el farmeo con la forma buena")
  expect_eq(#data.farms[1].items, 1, "solo el objeto con la forma buena")
  expect_eq(data.more, 0, "sin total, ninguno más")
end)

test("con una v mayor que la entendida: pide actualizar", function()
  Community(3, { v = 2 })
  local data = ES.FarmData.Read()
  expect_eq(data.state, "update", "estado")
  expect_eq(#data.farms, 0, "no enseña nada de un formato que no entiende")
  expect_eq(ES.FarmData.UploadedThrough(), nil, "uploadedThrough")
end)

test("sharing = false en el archivo (app vieja): se ve como la lista (enlazar la app es compartir)", function()
  Community(0, { sharing = false })
  expect_eq(ES.FarmData.Read().state, "list", "estado sin farmeos")
  Community(3, { sharing = false })
  local data = ES.FarmData.Read()
  expect_eq(data.state, "list", "estado con farmeos")
  expect_eq(#data.farms, 3, "farmeos")
end)

test("3 de 50 enseña 3 y 47 más; todos, ninguno más", function()
  Community(3)
  local data = ES.FarmData.Read()
  expect_eq(data.state, "list", "estado")
  expect_eq(#data.farms, 3, "farmeos")
  expect_eq(data.more, 47, "más con la membresía")
  expect(data.farms[1].weekly, "de la semana")
  Community(5, { total = 5 })
  expect_eq(ES.FarmData.Read().more, 0, "todos")
end)

test("member = true con 3 de 50 enseña 3, ni uno más", function()
  Community(3, { member = true })
  local data = ES.FarmData.Read()
  expect_eq(#data.farms, 3, "farmeos")
  expect_eq(data.member, true, "member")
end)

test("datos de hace 10 días: se ven con su aviso", function()
  Community(3, { generated = NOW - 10 * 86400 })
  local data = ES.FarmData.Read()
  expect_eq(#data.farms, 3, "farmeos")
  expect_eq(data.ageDays, 10, "días")
  expect_eq(data.stale, true, "aviso")
  Community(3, { generated = NOW - 6 * 86400 })
  expect_eq(ES.FarmData.Read().stale, false, "6 días: sin aviso")
end)

test("zona en ruso por su mapID", function()
  Community(1)
  SetMapInfo(TANARIS + 1, "\208\162\208\176\208\189\208\176\209\128\208\184\209\129", 3, 1414)
  local data = ES.FarmData.Read()
  expect_eq(Farm.ZoneName(data.farms[1].mapID), "\208\162\208\176\208\189\208\176\209\128\208\184\209\129", "nombre de la zona")
end)

test("el oro por hora de un farmeo de la comunidad, con los precios del jugador", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 100 }
  ES.db.scans[ES:RealmKey()].items[LIGHT_LEATHER], ES.db.scans[ES:RealmKey()].items[8169] = nil, nil
  Community(1)
  local f = ES.FarmData.Read().farms[1]
  expect_near(ES.FarmData.PerHour(f), 1800 + 41.2 * 10 + 3.1 * 100, 0.01, "cobre por hora")
  SetPrice(LIGHT_LEATHER, 200)
  expect_near(ES.FarmData.PerHour(f), 1800 + 41.2 * 190 + 3.1 * 100, 0.01, "con precio de AH")
end)

---------------------------------------------------------------------------
-- Pestaña Farmeo y panel de sesión (FarmUI.lua)
---------------------------------------------------------------------------
local FarmUI = ES.FarmUI

local function Titles(lines)
  local out = {}
  for _, l in ipairs(lines) do out[#out + 1] = l.section and ("[" .. l.section .. "]") or (l.title or "") end
  return table.concat(out, "\n")
end
local function Has(lines, text) return Titles(lines):find(text, 1, true) ~= nil end

-- La tarjeta de la página que enseña un spot (por su clave "mapID:actividad")
local function Card(key)
  local page = ES:GetMainFrame().pages.farm
  for _, c in ipairs(page.dash and page.dash.cards or {}) do
    if c:IsShown() and c.spot and c.spot.key == key then return c end
  end
end

-- Los textos de la vista de detalle (AllText no llega tan hondo)
local function DetailText()
  local seen, out = {}, {}
  local function walk(t, depth)
    if type(t) ~= "table" or seen[t] or depth > 10 then return end
    seen[t] = true
    local s = rawget(t, "_text")
    if s then out[#out + 1] = s end
    for k, v in pairs(t) do
      if type(v) == "table" and k ~= "_parent" then walk(v, depth + 1) end
    end
  end
  walk(ES:GetMainFrame().pages.farm.detail, 0)
  return table.concat(out, "\n")
end

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la pestaña se abre: " .. state, function()
    OpenPage("farm")
    local page = ES:GetMainFrame().pages.farm
    expect(page:IsShown(), "la página no se ve")
    expect_eq(page.panel:GetText(), "Panel", "botón")
    -- (sin la app: el aviso de la comunidad, en la línea de estado)
    expect(page.status:GetText():find("disponibles con la app de Crafter's Journal", 1, true), "sin el aviso de la app: %s", page.status:GetText())
  end, { state = state })
end

test("la pestaña no graba: ni Empezar ni Pausa, ni reloj; su único botón abre el panel", function()
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(page.start, nil, "botón Empezar")
  expect_eq(page.pause, nil, "botón Pausa")
  expect_eq(page.panel, page.action, "el botón de la cabecera es el del panel")
  expect_eq(page:GetScript("OnUpdate"), nil, "reloj cada segundo")
  page.panel:GetScript("OnClick")(page.panel)
  expect(FarmUI.PanelShown(), "no abre el panel")
  page.panel:GetScript("OnClick")(page.panel)
  expect(not FarmUI.PanelShown(), "no cierra el panel")
  -- Lo que se graba (desde el panel o Farm.lua) sale en Mis farmeos, no en Spots de farmeo
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Start()
  Wait(125)
  Loot({ { LINEN, 3 } }, { money = 50 })
  Farm.Stop()
  expect_eq(#ES.db.farm.sessions, 1, "sesión guardada")
  expect_eq(#FarmUI.Spots("spots"), 0, "tu sesión en Spots de farmeo")
  expect_eq(#FarmUI.Spots("mine"), 1, "la tarjeta de la zona en Mis farmeos")
  expect(not AllText():find("Tus sesiones", 1, true), "la lista de tus sesiones sigue en la pestaña")
end)

test("las dos vistas: sus botones cambian las tarjetas y se recuerda la elegida", function()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Community(2)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 })
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(FarmUI.view.mode, "spots", "la de partida")
  expect_eq(page.dash.spots.text:GetText(), "Spots de farmeo (2)", "botón de los spots")
  expect_eq(page.dash.mine.text:GetText(), "Mis farmeos (1)", "botón de los tuyos")
  expect(Card(TANARIS + 1 .. ":skinning") and not Card(TANARIS .. ":mining"), "en Spots de farmeo, solo los de la comunidad")
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect_eq(FarmUI.view.mode, "mine", "vista")
  expect(Card(TANARIS .. ":mining") and not Card(TANARIS + 1 .. ":skinning"), "en Mis farmeos, solo los tuyos")
  -- (se recuerda al cerrar y volver a abrir la pestaña)
  ES:SelectPage("home")
  OpenPage("farm")
  expect_eq(FarmUI.view.mode, "mine", "vista al volver")
  expect(Card(TANARIS .. ":mining"), "tu tarjeta al volver")
  page.dash.spots:GetScript("OnClick")(page.dash.spots)
  expect_eq(FarmUI.view.mode, "spots", "vuelta a los spots")
  expect(Card(TANARIS + 1 .. ":skinning"), "los de la comunidad")
end)

test("pestaña sin la app y con sesiones guardadas: el aviso de la app y su tarjeta en Mis farmeos", function()
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 })
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.status:GetText():find("disponibles con la app", 1, true), "el aviso de la app")
  expect(AllText():find("Spots de farmeo (0)", 1, true), "sin spots de la comunidad")
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  local text = AllText()
  expect(text:find("Tanaris", 1, true), "la zona")
  expect(not text:find("Tanaris · Minería", 1, true), "la actividad sigue en el título de la tarjeta")
  expect(text:find("Mis farmeos (1)", 1, true), "el botón de la vista")
  expect(not page.status:GetText():find("disponibles con la app", 1, true), "el aviso de la app en Mis farmeos")
end)

test("la línea de estado: los avisos de la comunidad; sin ellos, los precios", function()
  Community(3)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.status:GetText():find("47 farmeos más con la membresía.", 1, true), "los que faltan: %s", page.status:GetText())
  Community(3, { total = 3 })
  ES:RenderFarm()
  expect(page.status:GetText():find("Con los precios de tu último escaneo.", 1, true), "sin avisos: %s", page.status:GetText())
  ES.db.scans[ES:RealmKey()] = nil
  ES:RenderFarm()
  expect(page.status:GetText():find("Sin escaneo de la AH", 1, true), "sin escaneo: %s", page.status:GetText())
  Community(3, { generated = NOW - 10 * 86400 })
  ES:RenderFarm()
  expect(page.status:GetText():find("Datos de hace 10 días.", 1, true) and page.status:GetText():find("47 farmeos más", 1, true),
    "dos avisos en una línea: %s", page.status:GetText())
end)

test("sin la franja de cifras de arriba en las dos vistas; sigue la línea de precios (remove-farm-stats-strip)", function()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  Community(2)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 0, 1800)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(FarmUI.Stats, nil, "FarmUI.Stats ya no existe")
  expect_eq(next(page.stats), nil, "sin cifras en la página")
  -- (el simulador apunta la altura pedida en _height; GetHeight siempre da 100)
  expect_eq(page.strip._height, 0, "la franja no ocupa sitio: las tarjetas suben")
  local no = { "Mejor spot", "Esta zona", "Tiempo farmeado", "Mejor oro por hora" }
  for _, mode in ipairs({ "spots", "mine" }) do
    if mode == "mine" then page.dash.mine:GetScript("OnClick")(page.dash.mine) end
    expect_eq(FarmUI.view.mode, mode, "vista")
    -- La línea de aviso sigue: en Spots, el de la comunidad; en Mis farmeos, la de los precios
    local want = mode == "spots" and "farmeos más con la membresía." or "Con los precios de tu último escaneo."
    expect(page.status:GetText():find(want, 1, true), "%s: sigue la línea de aviso: %s", mode, page.status:GetText())
    local text = AllText()
    for _, word in ipairs(no) do expect(not text:find(word, 1, true), "%s: sigue «%s»", mode, word) end
  end
end)

test("tarjeta de tus farmeos: oro por hora, valor del botín y la hilera con lo que cae", function()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 1 }
  ES.db.scans[ES:RealmKey()].items[COPPER_ORE], ES.db.scans[ES:RealmKey()].items[LINEN] = nil, nil
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10, [LINEN] = 4 }, 100, 1800)
  FarmUI.view.mode = "mine"
  local spots = FarmUI.Spots()
  expect_eq(#spots, 1, "spots")
  expect_eq(spots[1].key, TANARIS .. ":mining", "clave")
  expect_near(spots[1].perHour, (100 + 4 + 100) * 2, 0.01, "oro por hora (cobre)")
  expect_eq(spots[1].items[1].itemID, COPPER_ORE, "el que más vale por hora, primero")
  expect_near(spots[1].items[1].perHour, 20, 0.01, "unidades por hora")
  OpenPage("farm")
  local card = Card(TANARIS .. ":mining")
  expect(card, "no hay tarjeta")
  expect(card.gold:GetText():find("/h", 1, true), "oro por hora: %s", card.gold:GetText())
  -- (tus sesiones, tu tiempo y lo que sacaste)
  expect_eq(card.source:GetText(), "1 sesiones · 30 min", "sesiones y tiempo")
  expect_eq(card.valueLabel:GetText(), "Valor del botín", "etiqueta")
  expect_eq(card.valueText:GetText(), ES.Money(204), "lo que sacaste: 100 + 4 + 100")
  expect(card.items[1]:IsShown() and card.items[2]:IsShown() and not card.items[3]:IsShown(), "la hilera: dos objetos")
  expect_eq(card.items[1].itemID, COPPER_ORE, "primer objeto")
  ResetTooltip()
  card.items[1]:GetScript("OnEnter")(card.items[1])
  expect(table.concat(TOOLTIP, "\n"):find("20.0/h", 1, true), "tooltip del objeto:\n%s", table.concat(TOOLTIP, "\n"))
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local tip = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "Tu oro por hora", "Lo que cae por hora:", "Copper Ore", "Dinero suelto", "Clic: ver el detalle." }) do
    expect(tip:find(want, 1, true), "falta en el tooltip «%s»:\n%s", want, tip)
  end
  expect(not tip:find("Saturación", 1, true), "saturación en una tarjeta tuya:\n%s", tip)
end)

-- Las filas de sesiones de la vista de detalle que se ven
local function SessionRows(page)
  local out = {}
  for _, r in ipairs(page.detail and page.detail.listView.rows or {}) do
    if r:IsShown() and r.onRightClick then out[#out + 1] = r end
  end
  return out
end

test("Mis farmeos: el detalle trae tus sesiones; clic no hace nada, clic derecho borra", function()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 0, 1800)
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 4 }, 0, 600)
  farm.sessions[3] = Fake(3, UNGORO, "mining", { [COPPER_ORE] = 4 }, 0, 600)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  local key = TANARIS .. ":mining"
  expect_eq(#SessionRows(page), 0, "sesiones sin abrir el detalle")
  local card = Card(key)
  card:GetScript("OnClick")(card)
  expect_eq(FarmUI.view.detail, key, "detalle abierto")
  expect_eq(#SessionRows(page), 2, "las dos sesiones de Tanaris, no la de Un'Goro")
  expect(DetailText():find("Sesiones en Tanaris", 1, true), "el título de la lista")
  -- (sin «no compartir»: el clic no marca nada y el tooltip solo dice borrar)
  local row = SessionRows(page)[1]
  row:GetScript("OnClick")(row, "LeftButton")
  expect_eq(farm.sessions[2].noShare, nil, "noShare")
  ResetTooltip()
  row:GetScript("OnEnter")(row)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Clic derecho: borrarla.", 1, true), "tooltip:\n%s", tip)
  expect(not tip:find("compart", 1, true), "tooltip con compartir:\n%s", tip)
  -- (la más nueva arriba: la 2)
  SessionRows(page)[1]:GetScript("OnClick")(SessionRows(page)[1], "RightButton")
  expect_eq(#farm.sessions, 2, "borrada")
  expect_eq(farm.sessions[1].id, "fake1", "la que queda")
  expect_eq(#SessionRows(page), 1, "ya no sale")
  expect_eq(FarmUI.view.detail, key, "sigue en el detalle")
  -- (borrada la última: vuelve a las tarjetas)
  SessionRows(page)[1]:GetScript("OnClick")(SessionRows(page)[1], "RightButton")
  expect_eq(FarmUI.view.detail, nil, "sin sesiones, el spot ya no está")
  expect(page.dash:IsShown(), "las tarjetas")
end)

test("/cj farm abre el panel y otra vez lo cierra", function()
  expect(not FarmUI.PanelShown(), "abierto sin pedirlo")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(FarmUI.PanelShown(), "/cj farm no lo abre")
  expect_eq(FarmUI.Panel().start:GetText(), "Empezar", "botón del panel")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(not FarmUI.PanelShown(), "/cj farm no lo cierra")
end)

-- align-core-decisions (farm-views): el panel de sesión no fabrica
test("el panel de sesión no tiene nada de fabricar (botones, listas ni cifras)", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  Start()
  SlashCmdList.CRAFTERSJOURNAL("farm")
  local panel = FarmUI.Panel()
  Wait(120)
  Loot({ { LINEN, 5 } }, { money = 100 })
  FarmUI.RenderPanel()
  local seen, texts, keys = {}, {}, {}
  local function Walk(t, depth)
    if type(t) ~= "table" or seen[t] or depth > 6 then return end
    seen[t] = true
    if type(t.GetText) == "function" then
      local ok, s = pcall(t.GetText, t)
      if ok and type(s) == "string" and s ~= "" then texts[#texts + 1] = s end
    end
    for k, v in pairs(t) do
      if type(k) == "string" then keys[#keys + 1] = k end
      Walk(v, depth + 1)
    end
  end
  Walk(panel, 0)
  expect(#texts > 5, "el recorrido no ha encontrado los textos del panel (%d)", #texts)
  for _, s in ipairs(texts) do
    local low = s:lower()
    for _, bad in ipairs({ "fabric", "craft", "receta", "recipe" }) do
      expect(not low:find(bad, 1, true), "texto de fabricar en el panel: «%s»", s)
    end
  end
  for _, k in ipairs(keys) do
    local low = k:lower()
    expect(not (low:find("craft", 1, true) or low:find("fabric", 1, true)), "campo de fabricar en el panel: %s", k)
  end
  -- Y nada de fabricar fuera del panel: ni cola ni cuenta de lo fabricado
  expect_eq(ES.db.farm.crafted, nil, "farm.crafted")
  expect_eq(ES.db.farmCountCrafted, nil, "farmCountCrafted")
  SlashCmdList.CRAFTERSJOURNAL("farm")
end)

test("el panel: zona, tiempo, las cuatro fichas, el dinero y la lista del botín", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  ES.db.scans[ES:RealmKey()].items[LINEN] = nil
  Start()
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  Wait(40)
  Loot({ { LINEN, 5 } }, { money = 100 })
  FarmUI.RenderPanel()
  expect(panel.zone:GetText():find("Tanaris", 1, true), "zona: %s", panel.zone:GetText())
  expect_eq(panel.status:GetText(), "En marcha", "estado")
  expect_eq(panel.clock:GetText(), "0:40", "tiempo")
  expect_eq(panel.tiles.count.value:GetText(), "5", "objetos")
  expect_eq(FarmUI.Summary().value, 200, "total farmeado: 5 × 20 + 100")
  expect_eq(panel.tiles.value.value:GetText(), ES.Money(200), "ficha del total")
  expect_eq(panel.money:GetText(), ES.Money(100), "dinero despojado")
  -- (con menos de 1 min, sin «por hora» y su nota)
  expect_eq(panel.tiles.perHour.value:GetText(), "", "con 40 s sale oro por hora")
  expect_eq(panel.tiles.perHour.note:GetText(), "tras 1 min", "nota del oro por hora")
  expect_eq(panel.tiles.countPerHour.note:GetText(), "tras 1 min", "nota de objetos por hora")
  expect_eq(#panel.lines, 1, "filas")
  local line = panel.lines[1]
  expect_eq(line.itemID, LINEN, "objeto de la fila")
  expect_eq(line.count, "x5", "cantidad")
  expect(line.value:find(" v", 1, true), "a precio de vendedor sin la v: %s", line.value)
  expect(panel.rows[1]:IsShown() and panel.rows[1].itemID == LINEN, "la fila no se ve")
  Wait(20)
  FarmUI.RenderPanel()
  expect_eq(panel.tiles.countPerHour.value:GetText(), "300", "objetos por hora con 60 s")
  expect_eq(panel.tiles.perHour.value:GetText(), ES.Money(200 * 60), "oro por hora con 60 s")
  expect_eq(panel.tiles.perHour.note:GetText(), "", "nota con 60 s")
  expect_eq(panel.pause:GetText(), "Pausa", "botón de pausa")
  expect(panel.reset:IsEnabled(), "Reiniciar apagado con sesión")
  panel.pause:GetScript("OnClick")(panel.pause)
  expect_eq(Farm.State(), "paused", "Pausa")
  expect_eq(panel.status:GetText(), "En pausa", "estado en pausa")
  expect_eq(panel.pause:GetText(), "Reanudar", "el botón pasa a Reanudar")
  panel.start:GetScript("OnClick")(panel.start)
  expect_eq(Farm.State(), nil, "Parar")
  expect_eq(#ES.db.farm.sessions, 1, "guardada en A1 al parar")
  -- Sin sesión: la última en el estado, y los botones de la sesión apagados
  expect(panel.status:GetText():find("Última:", 1, true), "sin la última: %s", panel.status:GetText())
  expect_eq(panel.clock:GetText(), "1:00", "tiempo de la última")
  expect(not panel.pause:IsEnabled() and not panel.reset:IsEnabled(), "Pausa o Reiniciar encendidos sin sesión")
  expect_eq(panel.empty:GetText(), "Pulsa Empezar y farmea.", "lista vacía")
end)

test("el panel: clic derecho cuenta un objeto al precio del vendedor y otra vez al de la AH", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  SetPrice(LINEN, 100) -- (95 en la AH, menos la comisión: más que el vendedor)
  Start()
  Loot({ { LINEN, 2 } })
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  local row = panel.rows[1]
  expect_eq(row.itemID, LINEN, "fila")
  expect(not panel.lines[1].value:find(" v", 1, true), "a precio de la AH con la v")
  expect_eq(Farm.OtherSource(LINEN), "vendor", "el clic derecho pasaría al vendedor")
  row:GetScript("OnClick")(row, "RightButton")
  expect_eq(ES.db.farmPriceSource and ES.db.farmPriceSource[LINEN], "vendor", "apuntado")
  expect_eq(FarmUI.Summary().value, 40, "valor al precio del vendedor")
  expect(panel.lines[1].value:find(" v", 1, true), "sin la v: %s", panel.lines[1].value)
  -- (la pestaña y «Tus farmeos» cuentan igual)
  expect_eq(Farm.ItemValue(LINEN), 20, "Farm.ItemValue")
  row:GetScript("OnClick")(row, "RightButton")
  expect_eq(ES.db.farmPriceSource, nil, "vuelve al mayor sin apuntar nada")
  expect_near(FarmUI.Summary().value, 190, 0.01, "valor al precio de la AH")
  -- El clic izquierdo no cambia nada; sin otro precio, el derecho tampoco
  row:GetScript("OnClick")(row, "LeftButton")
  expect_eq(ES.db.farmPriceSource, nil, "el clic izquierdo cambia el precio")
  ES.db.scans[ES:RealmKey()].items[LINEN] = nil
  expect_eq(Farm.OtherSource(LINEN), nil, "sin precio de la AH no hay otro")
  expect_eq(Farm.TogglePriceSource(LINEN), false, "cambia sin otro precio")
  -- Lo elegido no va en lo que se sube (A1)
  SetPrice(LINEN, 100)
  row:GetScript("OnClick")(row, "RightButton")
  local saved = Farm.Stop()
  expect_eq(saved.farmPriceSource, nil, "en la sesión")
  expect_eq(Act(saved, TANARIS, "mobs").items[LINEN], 2, "cantidad guardada")
end)

test("el panel: Reiniciar borra lo contado sin guardarlo y sigue en marcha o en pausa", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  local first = Start()
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  Wait(300)
  Loot({ { LINEN, 4 } }, { money = 50 })
  panel.reset:GetScript("OnClick")(panel.reset)
  local cur = Farm.Current()
  expect(cur and cur ~= first and cur.id ~= first.id, "no hay sesión nueva")
  expect_eq(Farm.State(), "running", "sigue en marcha")
  expect_eq(Farm.Elapsed(cur), 0, "tiempo a cero")
  expect_eq(#FarmUI.Summary().items, 0, "objetos a cero")
  expect_eq(FarmUI.Summary().money, 0, "dinero a cero")
  expect_eq(#ES.db.farm.sessions, 0, "la reiniciada se ha guardado")
  expect_eq(panel.clock:GetText(), "0:00", "cronómetro")
  -- Sigue grabando
  Loot({ { LINEN, 1 } })
  expect_eq(FarmUI.Summary().items[1].count, 1, "tras reiniciar no graba")
  -- En pausa, sigue en pausa
  Farm.Pause()
  Farm.Reset()
  expect_eq(Farm.State(), "paused", "en pausa pasa a en marcha")
  expect_eq(#FarmUI.Summary().items, 0, "en pausa no borra")
  Loot({ { LINEN, 1 } })
  expect_eq(#FarmUI.Summary().items, 0, "en pausa graba")
  -- Sin sesión no hace nada
  Farm.Stop()
  expect_eq(Farm.Reset(), nil, "sin sesión crea una")
  expect_eq(Farm.Current(), nil, "sin sesión")
end)

test("el panel: con más de 10 objetos, la rueda del ratón mueve la lista", function()
  Start()
  local items = {}
  for i = 1, 14 do
    ITEM_INFO[50000 + i] = { name = "Item " .. i, sell = 1000 - i }
    items[i] = { 50000 + i, 1 }
  end
  Loot(items)
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  expect_eq(#panel.lines, 14, "filas")
  expect_eq(panel.rows[1].itemID, 50001, "la que más vale, arriba")
  expect_eq(#panel.rows, FarmUI.PANEL_ROWS, "filas pintadas")
  expect(panel.more:IsShown() and panel.more:GetText():find("1-10 de 14", 1, true), "aviso de más: %s", panel.more:GetText())
  panel.Inset:GetScript("OnMouseWheel")(panel.Inset, -1)
  expect_eq(panel.offset, 3, "bajar 3")
  expect_eq(panel.rows[1].itemID, 50004, "primera fila tras bajar")
  panel.Inset:GetScript("OnMouseWheel")(panel.Inset, -1)
  expect_eq(panel.offset, 4, "no pasa del final")
  expect(panel.more:GetText():find("5-14 de 14", 1, true), "aviso al final: %s", panel.more:GetText())
  panel.Inset:GetScript("OnMouseWheel")(panel.Inset, 5)
  expect_eq(panel.offset, 0, "no pasa del principio")
end)

test("el panel: la flecha lo pliega en una barra y se recuerda tras recargar", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  Start()
  Wait(90)
  Loot({ { LINEN, 3 } })
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  panel.collapse:GetScript("OnClick")(panel.collapse)
  local mini = FarmUI.Mini()
  expect(not panel:IsShown() and mini:IsShown(), "no se pliega")
  expect(FarmUI.PanelShown(), "plegado cuenta como abierto")
  expect_eq(ES.db.farmPanel.collapsed, true, "plegado guardado")
  expect_eq(mini.clock:GetText(), "1:30", "tiempo en la barra")
  expect_eq(mini.value:GetText(), ES.Money(60), "total en la barra")
  expect(mini.perHour:GetText():find(ES.Money(60 * 40), 1, true), "oro por hora en la barra: %s", mini.perHour:GetText())
  Reload()
  expect(FarmUI.Mini() and FarmUI.Mini():IsShown(), "tras recargar no sale plegado")
  expect(not FarmUI.Panel():IsShown(), "tras recargar sale desplegado")
  -- /cj farm lo cierra entero; otra vez, plegado
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(not FarmUI.PanelShown(), "/cj farm no cierra la barra")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(FarmUI.Mini():IsShown(), "/cj farm no abre la barra")
  FarmUI.Mini().expand:GetScript("OnClick")(FarmUI.Mini().expand)
  expect(FarmUI.Panel():IsShown() and not FarmUI.Mini():IsShown(), "no se despliega")
  expect_eq(ES.db.farmPanel.collapsed, nil, "desplegado guardado")
end)

test("el panel: Zonas abre la pestaña Farmeo con tus farmeos por zona", function()
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  panel.zones:GetScript("OnClick")(panel.zones)
  RunTimers()
  local page = ES:GetMainFrame().pages.farm
  expect(ES:GetMainFrame():IsShown() and page:IsShown(), "no abre la pestaña Farmeo")
  expect_eq(FarmUI.view.mode, "mine", "abre Mis farmeos")
end)

test("el panel: tooltip de un objeto con los dos precios y el clic derecho", function()
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  SetPrice(LINEN, 100)
  Start()
  Loot({ { LINEN, 2 } })
  FarmUI.ShowPanel()
  local row = FarmUI.Panel().rows[1]
  for k in pairs(TOOLTIP) do TOOLTIP[k] = nil end
  row:GetScript("OnEnter")(row)
  local text = table.concat(TOOLTIP, "\n")
  expect(text:find("AH (tu último escaneo)", 1, true), "sin el precio de la AH:\n%s", text)
  expect(text:find("Vendedor", 1, true), "sin el del vendedor:\n%s", text)
  expect(text:find("Clic derecho: contar al precio del vendedor", 1, true), "sin el clic derecho:\n%s", text)
end)

test("el panel recuerda su sitio y sigue abierto tras recargar", function()
  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  panel.GetPoint = function() return "TOPLEFT", UIParent, "TOPLEFT", 321, -123 end
  panel:GetScript("OnDragStop")(panel)
  expect_eq(ES.db.farmPanel.x, 321, "x guardada")
  Reload()
  expect(FarmUI.PanelShown(), "tras recargar no sigue abierto")
  expect_eq(ES.db.farmPanel.point, "TOPLEFT", "punto")
  expect_eq(ES.db.farmPanel.x, 321, "x")
  expect_eq(ES.db.farmPanel.y, -123, "y")
  FarmUI.HidePanel()
  Reload()
  expect(not FarmUI.PanelShown(), "cerrado, tras recargar se abre solo")
  for _, bad in ipairs({ "x", { point = 5, x = "a" } }) do
    ES.db.farmPanel = bad
    no_error(FarmUI.ShowPanel)
  end
end)

---------------------------------------------------------------------------
-- Los tres estados de la comunidad y sus textos (D7)
---------------------------------------------------------------------------
test("comunidad sin app: el aviso de la app; formato nuevo: actualizar", function()
  CraftersJournalCommunity = nil
  expect(Has(FarmUI.CommunityLines(), "disponibles con la app de Crafter's Journal"), "sin app")
  Community(3, { v = 2 })
  local lines = FarmUI.CommunityLines()
  expect(Has(lines, "Actualiza Crafter's Journal"), "formato nuevo")
  expect_eq(#lines, 2, "sin farmeos de un formato que no entiende")
end)

test("comunidad con sharing = false: no pide activar compartir (ya no existe) y dice que aún no hay", function()
  Community(0, { sharing = false })
  local lines = FarmUI.CommunityLines()
  expect(not Has(lines, "compartir en la app"), "aviso de compartir")
  expect(Has(lines, "Aún no hay spots de farmeo publicados."), "sin farmeos")
  for _, key in ipairs(FarmUI.COMMUNITY_TEXTS) do
    expect(not key:find("Activa compartir", 1, true), "sigue el texto «%s»", key)
  end
  expect(not ES.Locales.en["Activa compartir en la app para recibir los farmeos de la semana."], "sigue la traducción")
end)

local function CommunityRows(lines)
  local n = 0
  for _, l in ipairs(lines) do if l.community then n = n + 1 end end
  return n
end

test("comunidad: 3 de 50 enseña 3 con su oro por hora y «47 farmeos más»", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  Community(3)
  local lines = FarmUI.CommunityLines()
  expect_eq(CommunityRows(lines), 3, "farmeos")
  expect(Has(lines, "47 farmeos más con la membresía."), "los que faltan:\n%s", Titles(lines))
  expect(Has(lines, "de la semana"), "marcados de la semana")
  for _, l in ipairs(lines) do
    if l.community then
      expect(l.value ~= "" and not l.value:find("—", 1, true), "sin oro por hora: %s", l.value)
      expect_eq(l.sub, "Niveles 44-60", "solo los niveles (hide-farm-community-stats)")
    end
  end
end)

test("comunidad: todos, sin aviso de membresía; member = true con 3 de 50 enseña 3", function()
  Community(5, { total = 5 })
  local lines = FarmUI.CommunityLines()
  expect_eq(CommunityRows(lines), 5, "farmeos")
  expect(not Has(lines, "membresía"), "aviso de membresía con todos")
  Community(3, { member = true })
  expect_eq(CommunityRows(FarmUI.CommunityLines()), 3, "con member, los que trae el archivo")
end)

test("comunidad: datos de hace 10 días, con su aviso", function()
  Community(3, { generated = NOW - 10 * 86400 })
  local lines = FarmUI.CommunityLines()
  expect_eq(CommunityRows(lines), 3, "farmeos")
  expect(Has(lines, "Datos de hace 10 días."), "aviso")
end)

test("comunidad: la zona sale en ruso por su mapID", function()
  Community(1)
  SetMapInfo(TANARIS + 1, "\208\162\208\176\208\189\208\176\209\128\208\184\209\129", 3, 1414)
  expect(Has(FarmUI.CommunityLines(), "\208\162\208\176\208\189\208\176\209\128\208\184\209\129"), "nombre de la zona")
end)

-- Política de addons de Blizzard: en el juego, ni enlaces ni precios ni pedir dinero
test("comunidad: ningún texto, en ningún idioma, lleva enlaces, precios ni pide pagar", function()
  local BAD = { "http", "www%.", "%.com", "%.net", "%.org", "%.io", "€", "%$%s*%d", "%d%s*%$", "USD", "EUR", "£", "¥",
    "[Pp]aypal", "[Pp]atreon", "[Dd]onat", "[Dd]ona ", "[Ss]penden", "[Pp]agar", "[Cc]omprar", "[Bb]uy ", "[Kk]aufen", "[Aa]cheter", "[\208\154\208\186]\209\131\208\191\208\184" }
  local langs = { "es" }
  for _, l in ipairs(ES.LANGS) do if l.key ~= "es" then langs[#langs + 1] = l.key end end
  expect(#FarmUI.COMMUNITY_TEXTS >= 10, "pocos textos de la comunidad: ¿ha cambiado la lista?")
  -- (la lista tiene todos los textos que usa esa parte del código)
  local src = io.open(ADDON_DIR .. "/FarmUI.lua"):read("*a")
  local from, to = src:find("function FarmUI.CommunityLines", 1, true), src:find("\r?\n%-%- Pestaña\r?\n")
  expect(from and to, "no se encuentra la parte de la comunidad en FarmUI.lua")
  local listed = {}
  for _, k in ipairs(FarmUI.COMMUNITY_TEXTS) do listed[k] = true end
  local tooltipFrom = src:find("local function CommunityTooltip", 1, true)
  for key in src:sub(tooltipFrom, to):gmatch('L%["(.-)"%]') do
    expect(listed[key], "texto de la comunidad fuera de COMMUNITY_TEXTS: %s", key)
  end
  for _, lang in ipairs(langs) do
    for _, key in ipairs(FarmUI.COMMUNITY_TEXTS) do
      local text = lang == "es" and key or (ES.Locales[lang] and ES.Locales[lang][key])
      expect(text, "%s: sin traducir: %s", lang, key)
      for _, bad in ipairs(BAD) do
        expect(not text:find(bad), "%s: «%s» lleva «%s»", lang, text, bad)
      end
    end
  end
end, { boot = false })

test("en inglés: la pestaña y el panel salen en inglés", function()
  ES:SetLanguage("en")
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 })
  Community(3)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(page.panel:GetText(), "Panel", "botón")
  local text = AllText()
  -- (sin «Best spot» ni «This zone»: la franja de cifras ya no está, remove-farm-stats-strip)
  for _, want in ipairs({ "Farming spots (3)", "My farms (1)", "47 more farms with the membership.",
      "Farming spots: where to farm" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Spots de farmeo", "Mis farmeos", "Mejor spot", "Esta zona", "farmeos más" }) do
    expect(not text:find(es, 1, true), "sigue en español: %s", es)
  end
  -- Mis farmeos y las sesiones de una tarjeta
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  local card = Card(TANARIS .. ":mining")
  card:GetScript("OnClick")(card)
  text = AllText() .. "\n" .. DetailText()
  for _, want in ipairs({ "Mining", "Sessions in Tanaris", "1 sessions", "Loot value" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Minería", "Tiempo farmeado", "Sesiones en", "sesiones ·", "Valor del botín" }) do
    expect(not text:find(es, 1, true), "sigue en español: %s", es)
  end
  FarmUI.ShowPanel()
  expect_eq(FarmUI.Panel().start:GetText(), "Start", "botón del panel")
end)

---------------------------------------------------------------------------
-- La zona en la que estás: aviso en el chat y lista de lo que cae (FarmUI.CheckZone)
---------------------------------------------------------------------------
local function Chat() return table.concat(PRINTS, "\n") end
local function ClearChat() for i = #PRINTS, 1, -1 do PRINTS[i] = nil end end

test("zona de farmeo: los de la comunidad y los tuyos, con sus objetos por hora", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 100 }
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 5 }
  for _, id in ipairs({ LIGHT_LEATHER, 8169, COPPER_ORE }) do ES.db.scans[ES:RealmKey()].items[id] = nil end
  Community(1) -- (desuello en TANARIS + 1)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS + 1, "mining", { [COPPER_ORE] = 20 }, 0, 1800)
  farm.sessions[2] = Fake(2, UNGORO, "mining", { [COPPER_ORE] = 20 }, 0, 1800)
  local farms = ES.FarmData.ZoneFarms(TANARIS + 1)
  expect_eq(#farms, 2, "farmeos de la zona")
  expect_eq(farms[1].source, "community", "el que más rinde, primero")
  expect_eq(farms[1].activity, "skinning", "actividad")
  expect_eq(farms[1].items[1].itemID, LIGHT_LEATHER, "el objeto que más vale por hora, primero")
  expect_near(farms[1].items[1].value, 412, 0.01, "valor por hora del objeto")
  expect_eq(farms[2].source, "own", "el tuyo")
  expect_near(farms[2].items[1].perHour, 40, 0.01, "tus unidades por hora")
  expect_near(farms[2].perHour, 200, 0.01, "tu oro por hora")
  expect_eq(#ES.FarmData.ZoneFarms(9999), 0, "zona sin farmeos")
  expect_eq(#ES.FarmData.ZoneFarms(nil), 0, "sin mapa")
end)

test("al entrar en una zona de farmeo lo dice en el chat, una vez por zona", function()
  Community(1)
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  SetMapInfo(UNGORO, "Un'Goro Crater", 3, 1414)
  ClearChat()
  SetPlayerMap(UNGORO)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 0, "avisa en una zona sin farmeos: " .. Chat())
  SetPlayerMap(TANARIS + 1)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 1, "avisos al entrar")
  expect(Chat():find("Zona de farmeo: Tanaris.", 1, true), "el aviso: %s", Chat())
  expect(Chat():find("Desuello", 1, true), "la actividad: %s", Chat())
  SetPlayerMap(UNGORO)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  SetPlayerMap(TANARIS + 1)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 1, "al volver a la zona no repite")
end)

test("el aviso de zona también con tus farmeos, sin la app; no en instancia; y se apaga en las opciones", function()
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 20 }, 100, 1800)
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS)
  ClearChat()
  IN_INSTANCE = true
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 0, "en instancia")
  IN_INSTANCE = false
  ES:SetOption("noFarmZoneNotice", false)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 0, "con la opción apagada")
  ES:SetOption("noFarmZoneNotice", true)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 1, "con tus farmeos")
  expect(Chat():find("Minería", 1, true), "la actividad: %s", Chat())
end)

test("la tarjeta de la zona en la que estás va primero, marcada «Estás aquí»", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 1 }
  ES.db.scans[ES:RealmKey()].items[LIGHT_LEATHER], ES.db.scans[ES:RealmKey()].items[8169] = nil, nil
  Community(2) -- (desuello en TANARIS + 1 y TANARIS + 2: rinden igual)
  CraftersJournalCommunity.farms[1].moneyPerHour = 5000 -- (el de TANARIS + 1 rinde más)
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  SetMapInfo(TANARIS + 2, "Feralas", 3, 1414)
  SetPlayerMap(UNGORO)
  local spots = FarmUI.Spots()
  expect_eq(spots[1].mapID, TANARIS + 1, "sin estar en ninguna, el que más rinde primero")
  expect(not spots[1].here, "no estás allí")
  SetPlayerMap(TANARIS + 2)
  spots = FarmUI.Spots()
  expect_eq(spots[1].mapID, TANARIS + 2, "la tuya, primero")
  expect(spots[1].here, "here")
  expect_eq(#spots[1].items, 2, "objetos que caen")
  expect_eq(spots[1].items[1].itemID, LIGHT_LEATHER, "el que más vale por hora, primero")
  -- (con la pestaña abierta, cambiar de zona la repinta)
  OpenPage("farm")
  expect(Card(TANARIS + 2 .. ":skinning").hereTag:GetText():find("Estás aquí", 1, true), "la marca de tu zona")
  expect_eq(Card(TANARIS + 1 .. ":skinning").hereTag:GetText(), "", "la otra no lleva la marca")
  SetPlayerMap(UNGORO)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect(not AllText():find("Estás aquí", 1, true), "tras salir de la zona sigue la marca")
end)

---------------------------------------------------------------------------
-- Tarjetas con lo de la comunidad y lo tuyo, filtros, sin saturación y el mapa de la zona
---------------------------------------------------------------------------
test("sin saturación (hide-farm-crowding): ni en la tarjeta, ni en su tooltip, ni en el detalle, ni botón de orden", function()
  Community(1)
  CraftersJournalCommunity.farms[1].crowd = 2
  CraftersJournalCommunity.farms[1].hours = 336
  local spot = FarmUI.Spots()[1]
  expect_eq(spot.crowd, nil, "el spot no lleva crowd")
  expect_eq(spot.saturation, nil, "ni saturación")
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(page.dash.sort, nil, "botón de orden")
  local card = Card(spot.key)
  expect_eq(card.meter, nil, "medidor")
  expect_eq(card.valueLabel:GetText(), "", "fila vacía en una tarjeta de la comunidad")
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local all = AllText() .. "\n" .. table.concat(TOOLTIP, "\n")
  local m = FarmUI.Detail(spot.key)
  expect_eq(m.figures.saturation, nil, "saturación en el detalle")
  expect_eq(m.figures.crowd, nil, "jugadores a la vez en el detalle")
  card:GetScript("OnClick")(card)
  all = all .. "\n" .. AllText()
  for _, no in ipairs({ "Saturación", "Concurrida", "jugadores de la app a la vez", "Jugadores a la vez", "Menos saturados" }) do
    expect(not all:find(no, 1, true), "sigue «%s»:\n%s", no, all)
  end
end)

test("sin jugadores, sesiones, horas ni «comunidad» en un spot (hide-farm-community-stats)", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  Community(1)
  local f = CraftersJournalCommunity.farms[1]
  f.players, f.sessions, f.hours = 28, 61, 74.5
  local spot = FarmUI.Spots()[1]
  -- Lo tuyo en el mismo spot: antes el detalle decía «comunidad y tus farmeos»
  Farm.DB().sessions[1] = Fake(1, spot.mapID, spot.activity, { [LIGHT_LEATHER] = 5 }, 0, 3600)
  OpenPage("farm")
  local card = Card(spot.key)
  -- Los niveles y, detrás, si es orientativo o popular (farm-popularity-meter)
  expect_eq(card.source:GetText():find("Niveles 44-60", 1, true), 1, "la tarjeta dice los niveles, como la web (farm-cards-like-web)")
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Oro por hora", 1, true), "el tooltip dice «Oro por hora»:\n%s", tip)
  local all = AllText() .. "\n" .. tip
  local m = FarmUI.Detail(spot.key)
  expect_eq(m.source, "both", "lo de la comunidad y lo tuyo")
  expect_eq(m.figures.players, nil, "jugadores en el modelo")
  expect_eq(m.figures.sessions, nil, "sesiones de la comunidad en el modelo")
  expect_eq(m.figures.hours, nil, "horas de la comunidad en el modelo")
  card:GetScript("OnClick")(card)
  local detail = AllText()
  expect(detail:find("Oro por hora", 1, true), "el detalle dice «Oro por hora»")
  expect(detail:find("Tus sesiones", 1, true), "lo tuyo sigue")
  all = all .. "\n" .. detail
  for _, no in ipairs({ "28 jugadores", "Jugadores", "Horas", "74 h", "75 h", "comunidad" }) do
    expect(not all:find(no, 1, true), "sigue «%s»:\n%s", no, all)
  end
end)

test("orientativo o popular con medidor: regla y lo que falta (farm-popularity-meter)", function()
  local FD = ES.FarmData
  -- La regla: 3 sesiones y 2 horas, las dos (igual que isPopular de la web)
  expect(FD.Popular({ sessions = 3, hours = 2 }), "3 sesiones y 2 h: popular")
  expect(not FD.Popular({ sessions = 2, hours = 10 }), "2 sesiones: orientativo")
  expect(not FD.Popular({ sessions = 4, hours = 0.5 }), "muchas sesiones cortas: orientativo")
  expect(not FD.Popular({}), "sin datos: orientativo")
  -- Un segmento por sesión hasta 3, y lo que falta
  local function P(s, h)
    local p = FD.Popularity({ sessions = s, hours = h })
    return string.format("%s %d %d %d", tostring(p.popular), p.filled, p.missingSessions, p.missingMinutes)
  end
  expect_eq(P(0, 0), "false 0 3 120", "0 sesiones")
  expect_eq(P(1, 0.5), "false 1 2 90", "1 sesión")
  expect_eq(P(2, 2.5), "false 2 1 0", "2 sesiones con horas")
  expect_eq(P(3, 1.3), "false 3 0 42", "3 sesiones sin horas")
  expect_eq(P(3, 2), "true 3 0 0", "popular")
  expect_eq(P(91, 64.5), "true 3 0 0", "muchas")
  local H = function(s, h) return FarmUI.PopularityHelp({ sessions = s, hours = h }) end
  expect_eq(H(2, 3), "Falta 1 muestra para Popular", "falta una")
  expect_eq(H(1, 3), "Faltan 2 muestras para Popular", "faltan dos")
  expect_eq(H(3, 1.5), "Faltan 30 min para Popular", "faltan minutos")
  expect_eq(H(2, 1.5), "Falta 1 muestra y 30 min para Popular", "las dos cosas")
  expect_eq(H(0, 0), "Faltan 3 muestras y 120 min para Popular", "nada")
  expect_eq(H(4, 2), "Popular: 4 muestras de este sitio.", "popular")
end)

test("orientativo o popular con medidor: tarjeta, tooltip y detalle (farm-popularity-meter)", function()
  Community(5)
  local farms = CraftersJournalCommunity.farms
  local cases = { { 0, 0, 0 }, { 1, 0.5, 1 }, { 2, 3, 2 }, { 3, 1.5, 3 }, { 3, 2, 3 } }
  for i, c in ipairs(cases) do farms[i].sessions, farms[i].hours = c[1], c[2] end
  OpenPage("farm")
  local count = function(s, needle)
    local n, at = 0, 1
    while true do
      local a, b = s:find(needle, at, true)
      if not a then return n end
      n, at = n + 1, b + 1
    end
  end
  for i, c in ipairs(cases) do
    local text = Card(TANARIS + i .. ":skinning").source:GetText()
    local popular = c[1] >= 3 and c[2] >= 2
    local on = popular and FarmUI.METER_ON_POPULAR or FarmUI.METER_ON_ROUGH
    expect_eq(count(text, on), c[3], "segmentos llenos con " .. c[1] .. " sesiones y " .. c[2] .. " h: " .. text)
    expect_eq(count(text, FarmUI.METER_OFF), 3 - c[3], "segmentos vacíos con " .. c[1] .. " sesiones: " .. text)
    expect(text:find(popular and "Popular" or "Orientativo", 1, true), "etiqueta con %d sesiones: %s", c[1], text)
    expect(not text:find("Fiable", 1, true), "sin «Fiable»: %s", text)
  end
  -- El tooltip dice lo que falta
  local short = Card(TANARIS + 4 .. ":skinning")
  ResetTooltip()
  short:GetScript("OnEnter")(short)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Faltan 30 min para Popular", 1, true), "el tooltip dice lo que falta:\n%s", tip)
  -- El detalle, en las etiquetas de arriba
  expect_eq(FarmUI.Detail(TANARIS + 4 .. ":skinning").popular, false, "orientativo en el modelo")
  expect_eq(FarmUI.Detail(TANARIS + 5 .. ":skinning").popular, true, "popular en el modelo")
  local pop = Card(TANARIS + 5 .. ":skinning")
  pop:GetScript("OnClick")(pop)
  local page = ES:GetMainFrame().pages.farm
  local tags = page.detail.tags:GetText()
  expect(tags:find("Popular", 1, true) and tags:find(FarmUI.METER_ON_POPULAR, 1, true), "etiqueta del detalle: %s", tags)
  local all = AllText() .. "\n" .. tip
  for _, no in ipairs({ "Fiable", "Sesiones" }) do
    expect(not all:find(no, 1, true), "sigue «%s»:\n%s", no, all)
  end
end)

test("un spot con lo de la comunidad y lo tuyo es una sola tarjeta, con el oro de la comunidad", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 1 }
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 1 }
  for _, id in ipairs({ LIGHT_LEATHER, 8169, LINEN }) do ES.db.scans[ES:RealmKey()].items[id] = nil end
  Community(1)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS + 1, "skinning", { [LIGHT_LEATHER] = 5, [LINEN] = 3 }, 0, 3600)
  farm.sessions[2] = Fake(2, TANARIS + 1, "mining", { [COPPER_ORE] = 5 }, 0, 3600)
  -- (por separado: la comunidad en Spots de farmeo, lo tuyo en Mis farmeos)
  local community = ES.FarmData.Spots({ source = "community" })
  expect_eq(#community, 1, "solo el desuello de la comunidad")
  expect(community[1].community and not community[1].own, "sin lo tuyo")
  local own = ES.FarmData.Spots({ source = "own" })
  expect_eq(#own, 2, "tu desuello y tu minería")
  expect(not own[1].community and not own[2].community, "sin lo de la comunidad")
  expect_eq(#FarmUI.Spots("spots"), 1, "la vista Spots de farmeo")
  expect_eq(#FarmUI.Spots("mine"), 2, "la vista Mis farmeos")
  -- (sin source, los dos juntos)
  local spots = ES.FarmData.Spots()
  expect_eq(#spots, 2, "desuello (comunidad y tuyo) y minería (tuyo)")
  local s = spots[1]
  expect_eq(s.key, TANARIS + 1 .. ":skinning", "el de la comunidad rinde más")
  expect(s.community and s.own, "lleva los dos")
  expect_near(s.perHour, ES.FarmData.PerHour(s.community), 0.01, "oro por hora de la comunidad")
  expect_near(s.ownPerHour, 53, 0.01, "y el tuyo aparte")
  expect_eq(#s.items, 3, "los objetos de los dos, sin repetir")
  expect(s.weekly, "de la semana")
end)

test("filtro por actividad; siempre por oro por hora (aunque haya más gente)", function()
  Community(3)
  local c = CraftersJournalCommunity.farms
  c[1].hours, c[2].hours, c[3].hours = 600, 10, 200
  c[1].crowd, c[2].crowd, c[3].crowd = 9, 0, 0.1
  c[3].activity = "mining"
  c[1].moneyPerHour = 100000
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(#FarmUI.Spots(), 3, "todos")
  expect_eq(FarmUI.Spots()[1].mapID, TANARIS + 1, "por oro: el que más rinde, aunque tenga más gente")
  -- (filtro: solo minería, desde su botón)
  local mining
  for _, b in ipairs(page.dash.filters) do if b.activity == "mining" then mining = b end end
  mining:GetScript("OnClick")(mining)
  expect_eq(#FarmUI.Spots(), 1, "solo minería")
  expect(Card(TANARIS + 3 .. ":mining"), "su tarjeta")
  expect(not Card(TANARIS + 1 .. ":skinning"), "las demás, escondidas")
  expect(AllText():find("Spots de farmeo (1)", 1, true), "el título cuenta los que se ven")
  -- (sin ninguno de esa actividad: el aviso)
  FarmUI.view.activity = "fishing"
  ES:RenderFarm()
  expect(page.dash.empty:IsShown() and AllText():find("Ningún spot de esta actividad", 1, true), "aviso de vacío")
end)

test("sin spots: el aviso de dónde salen; sin farmeos tuyos, abrir el Panel y grabar", function()
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.dash.empty:IsShown(), "sin el aviso")
  expect(page.dash.empty.text:GetText():find("Aún no hay spots de farmeo publicados. Los tuyos están en Mis farmeos.", 1, true), "texto del aviso: %s", page.dash.empty.text:GetText())
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect(page.dash.empty:IsShown(), "sin el aviso en Mis farmeos")
  expect(page.dash.empty.text:GetText():find("Abre el Panel y graba una sesión", 1, true), "texto del aviso: %s", page.dash.empty.text:GetText())
  expect(not page.dash.empty.text:GetText():find("Empezar", 1, true), "pide pulsar Empezar en la pestaña")
end)

-- C_Map simulado con el mapa de una zona de Classic: 1002 × 668 en trozos de 256 (4 × 3)
local function MapArt()
  C_Map = C_Map or {}
  C_Map.GetMapArtLayers = function(m)
    if m == TANARIS then return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end
  end
  C_Map.GetMapArtLayerTextures = function(m)
    if m ~= TANARIS then return {} end
    local t = {}
    for i = 1, 12 do t[i] = 1000 + i end
    return t
  end
  -- (sin capas de exploración: las de verdad las prueba «el mapa sin niebla»)
  ES.Data.MapOverlays = {}
end

test("el mapa sin niebla: las capas de exploración encima de las piezas, recortadas igual", function()
  MapArt()
  -- Una capa de 300 × 100 en (900, 10): 2 piezas en la fila; la segunda, 44 × 100
  -- (de la que solo se ve hasta el borde, 1002) en un archivo de 64 × 128
  ES.Data.MapOverlays = { [TANARIS] = { { 300, 100, 900, 10, 501, 502 } }, [UNGORO] = { { 10, 10, 0, 0 } } }
  local o = FarmUI.MapOverlays(TANARIS, 1)
  expect_eq(#o, 2, "dos piezas")
  expect_eq(o[2].file, 502, "por filas")
  expect_eq(o[2].x, 900 + 256, "x de la segunda")
  expect_eq(o[2].w, 44, "lo que se ve")
  expect_eq(o[2].fw, 64, "su archivo: potencia de 2")
  expect_eq(o[1].fh, 128, "alto del archivo")
  expect_eq(#FarmUI.MapOverlays(UNGORO, 1), 0, "capa sin piezas: fuera")
  expect_eq(#FarmUI.MapOverlays(9, 1), 0, "zona sin capas")
  local tiles = FarmUI.MapTiles(TANARIS, 1002, 668)
  expect_eq(#tiles, 13, "12 piezas y la que se ve de la capa")
  local a, b = tiles[13], tiles[14]
  expect(a.overlay and not tiles[1].overlay, "marcada como capa")
  expect_eq(a.file, 501, "la primera")
  expect_near(a.x, 900, 0.001, "x")
  expect_near(a.w, 102, 0.001, "recortada al borde del mapa")
  expect_near(a.right, 102 / 256, 0.0001, "coordenada de textura")
  expect_near(a.bottom, 100 / 128, 0.0001, "alto en su archivo")
  expect_eq(b, nil, "la segunda, fuera del mapa visible") -- (900 + 256 > 1002)
end)

test("el mapa de la zona: trozos a lo ancho, recortado arriba y abajo por igual", function()
  expect_eq(FarmUI.MapTiles(TANARIS, 172, 92), nil, "sin la API del mapa")
  MapArt()
  expect_eq(FarmUI.MapTiles(UNGORO, 172, 92), nil, "zona sin mapa")
  local tiles = FarmUI.MapTiles(TANARIS, 172, 92)
  expect(tiles, "sin trozos")
  local scale = 172 / 1002
  local visH = 92 / scale
  local y0 = (668 - visH) / 2
  -- (se ven las filas de trozos que tocan [y0, y0 + visH]: las 3)
  expect_eq(#tiles, 12, "trozos")
  local right, bottom = 0, 0
  for _, t in ipairs(tiles) do
    expect(t.left >= 0 and t.right <= 1 and t.top >= 0 and t.bottom <= 1 and t.left < t.right and t.top < t.bottom, "coordenadas de textura")
    right, bottom = math.max(right, t.x + t.w), math.max(bottom, t.y + t.h)
    expect(t.x >= -0.001 and t.y >= -0.001, "dentro del recuadro")
  end
  expect_near(right, 172, 0.01, "llena el ancho")
  expect_near(bottom, 92, 0.01, "llena el alto")
  expect_near(tiles[1].top, y0 / 256, 0.0001, "recorte de arriba")
  expect_near(tiles[4].right, (1002 - 768) / 256, 0.0001, "la última columna solo hasta el borde del mapa")
  -- (la tarjeta pinta los trozos)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 5 }, 100, 1800)
  FarmUI.view.mode = "mine"
  OpenPage("farm")
  local card = Card(TANARIS .. ":mining")
  expect_eq(#card.tiles, 12, "trozos en la tarjeta")
  expect(card.tiles[1]:IsShown(), "se ven")
end)

test("las tarjetas en inglés", function()
  ES:SetLanguage("en")
  Community(1)
  CraftersJournalCommunity.farms[1].hours = 336
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS + 1)
  OpenPage("farm")
  local text = AllText()
  for _, want in ipairs({ "Farming spots (1)", "My farms (0)", "You are here" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Spots de farmeo", "Mis farmeos", "Estás aquí" }) do
    expect(not text:find(es, 1, true), "sigue en español: %s", es)
  end
end)

---------------------------------------------------------------------------
-- Vista de detalle de un spot: mapa grande con dónde salen los bichos o nodos (Data/
-- FarmSpawns.lua), las cifras, lo que cae con su % por despojo y tus sesiones
---------------------------------------------------------------------------
local VEIN, BASILISK = 1731, 5419

-- Dónde salen, simulado: una veta de cobre en Tanaris (2 sitios) y un basilisco que suelta
-- lino (1 sitio). Y una veta en Un'Goro que no es de este spot
local function Spawns()
  ES.Data.FarmDrops = { [COPPER_ORE] = { obj = { VEIN, 9999 } }, [LINEN] = { npc = { BASILISK } },
    [LIGHT_LEATHER] = { npc = { BASILISK } } }
  ES.Data.FarmSpawns = {
    [TANARIS] = {
      obj = { [VEIN] = { "Copper Vein", 0, 0, { 0.5, 0.5, 0.2, 0.3 } } },
      npc = { [BASILISK] = { "Glasshide Basilisk", 44, 46, { 0.4, 0.6 } } },
    },
    [UNGORO] = { obj = { [9999] = { "Otra veta", 0, 0, { 0.1, 0.1 } } } },
  }
end

-- Una sesión de un spot con sus despojos (acts.loots)
local function Looted(i, mapID, act, items, loots, seconds, money)
  local s = Fake(i, mapID, act, items, money or 0, seconds or 3600)
  s.segs[1].acts[act].loots = loots
  return s
end

local function Prices()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 5 }
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 100 }
  for _, id in ipairs({ COPPER_ORE, LINEN, LIGHT_LEATHER, 8169 }) do ES.db.scans[ES:RealmKey()].items[id] = nil end
end

local function DetailItem(model, itemID)
  for _, it in ipairs(model.items) do if it.itemID == itemID then return it end end
end

test("detalle: tus despojos dan el % por despojo; lo que no se sabe, nil", function()
  Prices()
  Spawns()
  local farm = Farm.DB()
  -- 2 sesiones de minería en Tanaris: 40 despojos, 30 menas y 4 linos en 2 h
  farm.sessions[1] = Looted(1, TANARIS, "mining", { [COPPER_ORE] = 20, [LINEN] = 4 }, 25, 3600, 360)
  farm.sessions[2] = Looted(2, TANARIS, "mining", { [COPPER_ORE] = 10 }, 15, 3600)
  local m = FarmUI.Detail(TANARIS .. ":mining")
  expect(m, "sin modelo")
  expect_eq(m.source, "own", "de dónde")
  local ore = DetailItem(m, COPPER_ORE)
  expect_near(ore.dropPct, 30 / 40 * 100, 0.001, "% de la mena")
  expect_near(DetailItem(m, LINEN).dropPct, 4 / 40 * 100, 0.001, "% del lino")
  expect_near(ore.perHour, 15, 0.001, "menas por hora")
  -- (la parte del valor: entre lo que caen los objetos y el dinero suelto)
  local total = 15 * 10 + 2 * 5 + 180
  expect_near(ore.share, 150 / total, 0.0001, "parte del valor")
  expect_eq(m.items[1].itemID, COPPER_ORE, "el que más vale, primero")
  expect_near(m.figures.lootsPerHour, 20, 0.001, "despojos por hora")
  expect_near(m.figures.moneyPerHour, 180, 0.001, "dinero suelto por hora")
  expect_eq(m.figures.ownSessions, 2, "tus sesiones")
  expect_eq(m.figures.ownTime, 7200, "tu tiempo")
  expect_eq(m.figures.perHour, nil, "sin comunidad")
  -- Minería: las vetas de la zona que dan algo de lo que cae (no la de Un'Goro ni el basilisco)
  expect_eq(m.spawnKind, "obj", "vetas")
  expect_eq(#m.mobs, 1, "una veta")
  expect_eq(m.mobs[1].name, "Copper Vein", "nombre")
  expect_eq(#m.mobs[1].points, 4, "sus dos sitios")
  expect_near(m.mobs[1].points[3], 0.2, 0.0001, "x del segundo")
  expect_eq(m.mobs[1].items[1], COPPER_ORE, "lo que da")
  expect_eq(#m.sessions, 2, "tus sesiones en la lista")
  -- (sesiones sin despojos apuntados, de antes: no se sabe)
  farm.sessions[1].segs[1].acts.mining.loots = 0
  farm.sessions[2].segs[1].acts.mining.loots = nil
  m = FarmUI.Detail(TANARIS .. ":mining")
  expect_eq(DetailItem(m, COPPER_ORE).dropPct, nil, "sin despojos no hay %")
  expect_eq(m.figures.lootsPerHour, nil, "ni despojos por hora")
  -- (una pila de varias en cada despojo: hasta 100)
  expect_eq(ES.FarmData.DropPct(30, 10), 100, "tope")
  expect_eq(ES.FarmData.DropPct(3, 0), nil, "sin despojos")
  expect_eq(FarmUI.Detail("1:mining"), nil, "spot que no existe")
end)

test("detalle: de la comunidad, el % sale de lootsPerHour (A3); roto o sin él, nil", function()
  Prices()
  Spawns()
  Community(1)
  CraftersJournalCommunity.farms[1].lootsPerHour = 50
  CraftersJournalCommunity.farms[1].crowd = 0.8
  local key = TANARIS + 1 .. ":skinning"
  local m = FarmUI.Detail(key)
  expect_eq(m.source, "community", "de dónde")
  expect_near(DetailItem(m, LIGHT_LEATHER).dropPct, 41.2 / 50 * 100, 0.001, "% del cuero")
  expect_near(DetailItem(m, 8169).dropPct, 3.1 / 50 * 100, 0.001, "% de la piel")
  expect_eq(m.figures.lootsPerHour, 50, "despojos por hora")
  expect_eq(m.figures.players, nil, "sin jugadores (hide-farm-community-stats)")
  expect_eq(m.figures.sessions, nil, "sin sesiones de la comunidad")
  expect_eq(m.figures.hours, nil, "sin horas de la comunidad")
  expect_eq(m.figures.minLevel, 44, "nivel")
  expect_eq(m.figures.saturation, nil, "sin saturación (hide-farm-crowding)")
  expect_eq(m.figures.crowd, nil, "sin jugadores a la vez")
  expect_near(m.figures.perHour, ES.FarmData.PerHour(ES.FarmData.Read().farms[1]), 0.01, "oro por hora")
  -- Desuello: criaturas. El basilisco suelta cuero, pero en otra zona (TANARIS + 1 no tiene)
  expect_eq(m.spawnKind, "npc", "criaturas")
  expect_eq(#m.mobs, 0, "sin datos en esa zona")
  expect_eq(m.listNote, "Este farmeo aún no dice qué bichos se matan aquí.", "nota del farmeo")
  expect_eq(m.mapNote, m.listNote, "y en el mapa")
  for _, bad in ipairs({ "mucho", -3, 0 / 0 }) do
    CraftersJournalCommunity.farms[1].lootsPerHour = bad
    m = FarmUI.Detail(key)
    expect_eq(DetailItem(m, LIGHT_LEATHER).dropPct, nil, "lootsPerHour roto: " .. tostring(bad))
  end
  CraftersJournalCommunity.farms[1].lootsPerHour = nil
  expect_eq(ES.FarmData.Read().farms[1].lootsPerHour, nil, "sin el campo")
  expect_eq(DetailItem(FarmUI.Detail(key), LIGHT_LEATHER).dropPct, nil, "sin él, nil")
end)

test("detalle: se abre desde las dos vistas; Volver, Esc y la pestaña vuelven a las tarjetas", function()
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetMapInfo(TANARIS + 1, "Feralas", 3, 1414)
  Community(1)
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mining", { [COPPER_ORE] = 20 }, 20)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  -- Spots de farmeo
  local key = TANARIS + 1 .. ":skinning"
  Card(key):GetScript("OnClick")(Card(key))
  expect_eq(FarmUI.view.detail, key, "abierto")
  expect(page.detail:IsShown() and not page.dash:IsShown(), "el detalle en lugar de las tarjetas")
  expect(page.detail.title:GetText():find("Feralas", 1, true), "título: %s", page.detail.title:GetText())
  expect(page.detail.tags:GetText():find("de la semana", 1, true) and not page.detail.tags:GetText():find("comunidad", 1, true),
    "etiquetas (sin «comunidad», hide-farm-community-stats): %s", page.detail.tags:GetText())
  page.detail.back:GetScript("OnClick")(page.detail.back)
  expect_eq(FarmUI.view.detail, nil, "Volver")
  expect(page.dash:IsShown() and not page.detail:IsShown(), "las tarjetas")
  -- Mis farmeos
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  key = TANARIS .. ":mining"
  Card(key):GetScript("OnClick")(Card(key))
  expect_eq(FarmUI.view.detail, key, "abierto desde Mis farmeos")
  expect_eq(page.detail.tags:GetText(), "", "sin etiqueta de origen (hide-farm-community-stats)")
  -- Esc: vuelve y no deja pasar la tecla; otra tecla sí pasa
  page.detail:GetScript("OnKeyDown")(page.detail, "W")
  expect_eq(FarmUI.view.detail, key, "otra tecla no cierra")
  page.detail:GetScript("OnKeyDown")(page.detail, "ESCAPE")
  expect_eq(FarmUI.view.detail, nil, "Esc")
  expect(page.dash:IsShown(), "las tarjetas tras Esc")
  -- La pestaña otra vez
  Card(key):GetScript("OnClick")(Card(key))
  local tab
  for _, t in ipairs(ES:GetMainFrame().tabs) do if t.key == "farm" then tab = t end end
  tab:GetScript("OnClick")(tab)
  expect_eq(FarmUI.view.detail, nil, "pulsar la pestaña")
  expect(page.dash:IsShown() and page:IsShown(), "las tarjetas tras la pestaña")
end)

test("detalle: un pin por sitio en el mapa grande, con su tooltip y coordenadas, y tu punto", function()
  Prices()
  Spawns()
  MapArt()
  -- (una capa de exploración: sale encima de las piezas, sin niebla)
  ES.Data.MapOverlays = { [TANARIS] = { { 300, 100, 100, 300, 501, 502 } } }
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS)
  C_Map.GetPlayerMapPosition = function(m, u)
    if m == TANARIS and u == "player" then return { GetXY = function() return 0.25, 0.5 end } end
  end
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8, [COPPER_ORE] = 2 }, 10)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 10 }
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d and d:IsShown(), "sin detalle")
  -- Bichos: el basilisco que despojaste (suelta lino)
  expect_eq(d.model.spawnKind, "npc", "criaturas")
  expect_eq(#d.model.mobs, 1, "el basilisco")
  expect_eq(d.pinsShown, 1, "un pin")
  local pin = d.pins[1]
  expect(pin.dot:IsShown() and pin.edge:IsShown(), "se ve")
  expect_eq(pin.mob, d.model.mobs[1], "del basilisco")
  local c = pin.mob.color
  expect(c and c == d.model.mobs[1].color, "del color de su fila")
  local scale = 470 / 1002
  local visH = math.min(668, 313 / scale)
  expect_near(pin.px, 0.4 * 470, 0.01, "x")
  expect_near(pin.py, (0.6 * 668 - (668 - visH) / 2) * scale, 0.01, "y (con el recorte de arriba)")
  -- (sin el mapa del juego, estirado al recuadro)
  local sx, sy = FarmUI.MapPoint(UNGORO, 470, 313, 0.5, 0.5)
  expect_near(sx, 235, 0.01, "x sin mapa")
  expect_near(sy, 156.5, 0.01, "y sin mapa")
  -- El ratón cerca del pin: su tooltip con las coordenadas; lejos, nada
  expect_eq(FarmUI.PinAt(d, pin.px + 3, pin.py - 3), pin, "a 3 píxeles")
  expect_eq(FarmUI.PinAt(d, pin.px + 20, pin.py), nil, "a 20 píxeles")
  ResetTooltip()
  FarmUI.HoverPin(d, pin.px + 1, pin.py)
  local tip = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "Glasshide Basilisk", "Coordenadas: 40.0, 60.0", "Nivel 44-46", "10 despojos", "Suelta de lo que cae aquí:", "Linen Cloth" }) do
    expect(tip:find(want, 1, true), "falta en el tooltip «%s»:\n%s", want, tip)
  end
  -- (el marco del ratón usa el cursor: en los marcos simulados el mapa está en 100, 100,
  -- con escala 100)
  GetCursorPosition = function() return (100 + pin.px) * 100, (100 - pin.py) * 100 end
  ResetTooltip()
  d.hoverPin = nil
  d.hover:GetScript("OnEnter")(d.hover)
  d.hover:GetScript("OnUpdate")(d.hover, 1)
  expect(table.concat(TOOLTIP, "\n"):find("Glasshide Basilisk", 1, true), "tooltip desde el cursor")
  d.hover:GetScript("OnLeave")(d.hover)
  expect_eq(d.hover:GetScript("OnUpdate"), nil, "deja de mirar al salir")
  GetCursorPosition = function() return 0, 0 end
  -- Resaltar desde la fila
  d.mobRows[1]:GetScript("OnEnter")(d.mobRows[1])
  expect_eq(d.focus, pin.mob, "resaltado")
  d.mobRows[1]:GetScript("OnLeave")(d.mobRows[1])
  expect_eq(d.focus, nil, "al salir, todos normales")
  expect(d.player:IsShown(), "tu punto")
  expect_near(d.player.px, 0.25 * 470, 0.01, "tu x")
  expect(#d.tiles > 0 and d.tiles[1]:IsShown(), "el mapa de la zona")
  local overlays = 0
  for _, t in ipairs(d.tiles) do if t:IsShown() and t.overlay then overlays = overlays + 1 end end
  expect_eq(overlays, 2, "las dos piezas de la capa de exploración en el detalle")
  expect_eq(d.mapNote:GetText(), "", "sin nota")
  -- La lista de bichos y la tabla de lo que cae
  expect(d.mobRows[1]:IsShown(), "la fila del basilisco")
  expect_eq(d.mobRows[1].cols[1]:GetText(), "Glasshide Basilisk", "su nombre")
  expect_eq(d.mobRows[1].cols[2]:GetText(), "44-46", "sus niveles")
  expect_eq(d.mobRows[1].cols[3]:GetText(), "10 despojos", "tus despojos")
  expect(d.lootRows[1]:IsShown() and d.lootRows[2]:IsShown(), "lo que cae: dos filas")
  expect_eq(d.lootRows[1].cols[3]:GetText(), "80 %", "% del lino: 8 en 10 despojos")
  -- Minería: dos pines de la veta; fuera de la zona, sin tu punto
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  SetPlayerMap(UNGORO)
  FarmUI.OpenDetail(TANARIS .. ":mining")
  expect_eq(d.pinsShown, 2, "dos sitios de la veta")
  expect_near(d.pins[1].x, 0.5, 0.0001, "cada uno en su sitio")
  expect_near(d.pins[2].y, 0.3, 0.0001, "el segundo en el suyo")
  expect(not d.pins[3] or not d.pins[3].dot:IsShown(), "el tercero, escondido")
  -- Resaltar: los pines de los demás se atenúan (aquí todos son de la veta)
  FarmUI.FocusMob(d, {})
  expect(d.pins[1].alpha < 1 and d.pins[2].alpha < 1, "atenuados")
  FarmUI.FocusMob(d, d.pins[1].mob)
  expect_eq(d.pins[1].alpha, 1, "los suyos, enteros")
  FarmUI.FocusMob(d, nil)
  expect_eq(d.pins[2].alpha, 1, "todos normales")
  expect(not d.player:IsShown(), "tu punto fuera de la zona")
end)

test("detalle: anillos solo de los bichos que despojaste; los que no tienen sitios, en la lista sin anillo", function()
  Prices()
  Spawns()
  -- En la zona salen tres criaturas; solo despojaste el basilisco y otra que no tiene
  -- sitios aquí (sí en Un'Goro) y otra que no está en ningún sitio
  ES.Data.FarmSpawns[TANARIS].npc[777] = { "Sand Skitterer", 40, 41, { 0.7, 0.7, 0.1, 0.2 } }
  ES.Data.FarmSpawns[TANARIS].npc[778] = { "Dune Smasher", 45, 46, { 0.3, 0.3 } }
  ES.Data.FarmSpawns[UNGORO].npc = { [888] = { "Devilsaur", 52, 54, { 0.5, 0.5 } } }
  -- (el Sand Skitterer también suelta lino: antes salía en el mapa aunque no lo mataras)
  ES.Data.FarmDrops[LINEN] = { npc = { BASILISK, 777 } }
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 10)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 7, [888] = 2 }
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mobs", { [LINEN] = 2 }, 4)
  Farm.DB().sessions[2].segs[1].acts.mobs.mobs = { [BASILISK] = 1, [999] = 3 }
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local m = d.model
  local names = {}
  for i, mob in ipairs(m.mobs) do names[i] = mob.name .. "=" .. mob.kills .. "/" .. #mob.points / 2 end
  expect_eq(table.concat(names, ","), "Glasshide Basilisk=8/1,#999=3/0,Devilsaur=2/0", "los despojados, del que más al que menos")
  expect_eq(d.pinsShown, 1, "solo el pin del basilisco (ni el Sand Skitterer ni el Dune Smasher)")
  for i = 1, d.pinsShown do expect_eq(d.pins[i].mob.id, BASILISK, "pin " .. i) end
  expect_eq(m.mobs[3].minLevel, 52, "el de otra zona, con sus niveles")
  expect_eq(d.mapNote:GetText(), "", "con pines, sin nota")
  expect(d.mobRows[3]:IsShown() and d.mobRows[3].cols[1]:GetText() == "Devilsaur", "el de sin sitios, en la lista")
  ResetTooltip()
  d.mobRows[3]:GetScript("OnEnter")(d.mobRows[3])
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Sin datos de dónde sale en esta zona.", 1, true), "tooltip: %s", tip)
  expect(not tip:find("Suelta de lo que cae aquí:", 1, true), "no suelta nada de aquí: %s", tip)
  expect(d.mobTitle:GetText():find("Bichos que despojas (3)", 1, true), "título: %s", d.mobTitle:GetText())
  -- Sin ningún anillo (solo los que no tienen sitios): lo dice el mapa
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [888] = 2 }
  Farm.DB().sessions[2].segs[1].acts.mobs.mobs = nil
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  expect_eq(d.pinsShown, 0, "sin pines")
  expect(d.mapNote:GetText():find("Sin datos de dónde salen los bichos que matas aquí.", 1, true), "nota: %s", d.mapNote:GetText())
  expect(not d.mobNote:IsShown(), "la lista tiene al Devilsaur")
end)

test("detalle: spot de bichos de la comunidad, con sus mobs (A3): anillos y despojos/h; los tuyos mandan", function()
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  ES.Data.FarmSpawns[TANARIS].npc[777] = { "Sand Skitterer", 40, 41, { 0.7, 0.7 } }
  Community(1)
  local f = CraftersJournalCommunity.farms[1]
  f.mapID, f.activity = TANARIS, "mobs"
  f.mobs = { { BASILISK, 30.5 }, { 777, 12 }, { 999, 4 }, { 0, 5 }, { 778, -1 }, "x", { "a", 1 } }
  local data = ES.FarmData.Read()
  local n = 0
  for _ in pairs(data.farms[1].mobs) do n = n + 1 end
  expect_eq(n, 3, "solo los pares buenos")
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local m = d.model
  expect_eq(m.source, "community", "de la comunidad")
  local names = {}
  for i, mob in ipairs(m.mobs) do names[i] = mob.name .. "=" .. mob.perHour .. "/" .. #mob.points / 2 end
  expect_eq(table.concat(names, ","), "Glasshide Basilisk=30.5/1,Sand Skitterer=12/1,#999=4/0", "del que más al que menos")
  expect_eq(m.mobs[1].kills, nil, "no son despojos tuyos")
  expect_eq(m.listNote, nil, "sin nota en la lista")
  expect_eq(d.pinsShown, 2, "pines de los dos con sitios")
  expect_eq(d.mobRows[1].cols[3]:GetText(), "30.5/h", "despojos por hora")
  ResetTooltip()
  d.mobRows[1]:GetScript("OnEnter")(d.mobRows[1])
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Despojos por hora: 30.5/h", 1, true), "tooltip: %s", tip)
  -- Sin mobs en A3: la nota de antes
  f.mobs = { { 0, 5 } }
  m = FarmUI.Detail(TANARIS .. ":mobs")
  expect_eq(#m.mobs, 0, "sin bichos")
  expect_eq(m.listNote, "Este farmeo aún no dice qué bichos se matan aquí.", "nota del farmeo")
  -- Con tus despojos en el spot, mandan los tuyos
  f.mobs = { { 777, 12 } }
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 10)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 7 }
  m = FarmUI.Detail(TANARIS .. ":mobs")
  expect_eq(#m.mobs, 1, "solo el tuyo")
  expect_eq(m.mobs[1].kills, 7, "tus despojos")
  expect_eq(m.mobs[1].perHour, nil, "sin los de la comunidad")
end)

test("detalle: tu recorrido en la zona, una línea por sesión y la más nueva más clara", function()
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  local farm = Farm.DB()
  farm.sessions[1] = Looted(1, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  farm.sessions[2] = Looted(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  farm.sessions[3] = Looted(3, UNGORO, "mining", { [COPPER_ORE] = 5 }, 5)
  ES.db.farmPaths = {
    fake1 = { [TANARIS] = { 0.1, 0.1, 0.2, 0.1, 0.3, 0.2 } },          -- 2 trozos
    fake2 = { [TANARIS] = { 0.5, 0.5, 0.6, 0.6 }, [UNGORO] = { 0.1, 0.1, 0.9, 0.9 } }, -- 1 trozo aquí
    fake3 = { [UNGORO] = { 0.2, 0.2, 0.3, 0.3 } },
  }
  FarmUI.OpenDetail(TANARIS .. ":mining")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(#d.model.paths, 2, "las dos sesiones de Tanaris")
  expect_eq(d.linesShown, 3, "tres trozos de línea")
  -- La más nueva (fake2) primero y más clara
  local first, last = d.lines[1], d.lines[3]
  expect(first:IsShown() and last:IsShown(), "se ven")
  expect(first.alpha > last.alpha, "la más nueva más clara: %s y %s", tostring(first.alpha), tostring(last.alpha))
  expect_near(first.x1, 0.5 * 470, 0.01, "empieza donde la sesión 2")
  expect_near(last.x2, 0.3 * 470, 0.01, "acaba donde la sesión 1")
  -- Un spot sin recorridos: las líneas se esconden
  FarmUI.OpenDetail(UNGORO .. ":mining")
  expect_eq(d.linesShown, 1, "Un'Goro: la de la sesión 3")
  expect(not d.lines[2]:IsShown() and not d.lines[3]:IsShown(), "las de Tanaris, escondidas")
  -- (de la comunidad, sin sesiones tuyas: ninguna)
  ES.db.farmPaths = nil
  FarmUI.OpenDetail(TANARIS .. ":mining")
  expect_eq(d.linesShown, 0, "sin recorridos guardados")
end)

test("detalle: pesca sin sitios y spots sin datos, con su nota; % que no se sabe, «—»", function()
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "fishing", { [SMALLFISH] = 6 }, 6)
  Farm.DB().sessions[2] = Looted(2, UNGORO, "mobs", { [LINEN] = 3 }, 0)
  FarmUI.OpenDetail(TANARIS .. ":fishing")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.pinsShown, 0, "sin pines")
  expect(d.mapNote:GetText():find("La pesca y los cofres no tienen sitios fijos", 1, true), "nota: %s", d.mapNote:GetText())
  -- (una sesión de antes, sin las criaturas apuntadas: que grabe otra)
  FarmUI.OpenDetail(UNGORO .. ":mobs")
  expect_eq(d.pinsShown, 0, "sin pines en Un'Goro")
  expect(d.mapNote:GetText():find("Graba una sesión nueva para ver aquí los bichos que matas.", 1, true), "nota: %s", d.mapNote:GetText())
  expect(d.mobNote:IsShown() and d.mobNote:GetText():find("Graba una sesión nueva", 1, true), "la nota en la lista")
  -- (minería sin vetas que den lo que cae: sin datos)
  Farm.DB().sessions[3] = Looted(3, UNGORO, "mining", { [LINEN] = 3 }, 3)
  FarmUI.OpenDetail(UNGORO .. ":mining")
  expect(d.mapNote:GetText():find("Sin datos de dónde sale lo que cae aquí.", 1, true), "nota: %s", d.mapNote:GetText())
  FarmUI.OpenDetail(UNGORO .. ":mobs")
  expect(d.lootRows[1].cols[3]:GetText():find("—", 1, true), "%% que no se sabe: %s", d.lootRows[1].cols[3]:GetText())
  local loots
  for i, l in ipairs(d.figLabels) do if l:IsShown() and l:GetText() == "Despojos por hora" then loots = d.figValues[i]:GetText() end end
  expect(loots and loots:find("—", 1, true), "despojos por hora sin despojos apuntados: %s", tostring(loots))
end)

test("detalle en inglés", function()
  ES:SetLanguage("en")
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Community(1)
  CraftersJournalCommunity.farms[1].mapID = TANARIS
  CraftersJournalCommunity.farms[1].activity = "mining"
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mining", { [COPPER_ORE] = 20 }, 20)
  FarmUI.OpenDetail(TANARIS .. ":mining")
  OpenPage("farm")
  local text = DetailText()
  for _, want in ipairs({ "Back", "Gold per hour", "Your gold per hour", "Loot per hour", "Levels", "Loots per hour",
      "What drops", "Per loot", "Share of value", "Veins and herbs (1)", "Sessions in Tanaris" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Volver", "Oro por hora", "Lo que cae", "Por despojo", "Vetas y hierbas" }) do
    expect(not text:find(es, 1, true), "sigue en español: %s", es)
  end
  for _, no in ipairs({ "community", "Players", "Hours" }) do
    expect(not text:find(no, 1, true), "sigue «%s» (hide-farm-community-stats)", no)
  end
end)

---------------------------------------------------------------------------
-- Farmeo apagado (lo de los jugadores mientras está en desarrollo) y el interruptor
-- del desarrollador (/cj farmeo on | off, DevTools.lua)
---------------------------------------------------------------------------
local function HasKey(list, key)
  for _, k in ipairs(list) do if k == key then return true end end
  return false
end

test("copia de desarrollo (con DevTools.lua) sin nada guardado: Farmeo encendido", function()
  Boot("scan")
  expect(ES.devToolsLoaded, "las pruebas no cargan DevTools.lua")
  expect_eq(ES.db.devFarm, nil, "devFarm guardado")
  expect(ES.FarmEnabled(), "Farmeo apagado en la copia de desarrollo")
  expect(ES.Tabs.Info("farm"), "sin pestaña de Farmeo")
  expect(OpenMain().pages.farm, "sin página de Farmeo")
  expect(Farm.Start(), "no graba")
end, { boot = false })

test("lo publicado (sin DevTools.lua), aunque haya devFarm = true: ni pestaña, ni página, ni fila en Pestañas, ni opción", function()
  Package()
  local db = Fixtures.State("full")
  db.devFarm = true
  Boot(db)
  expect(not ES.FarmEnabled(), "Farmeo sale encendido en lo publicado")
  expect_eq(ES.Tabs.Info("farm"), nil, "Farmeo en ES.Tabs")
  expect(not HasKey(ES.Tabs.Order(), "farm"), "Farmeo en el orden")
  -- (un orden guardado con Farmeo, de cuando estaba encendido, no la trae)
  ES.db.tabOrder = { "farm", "calc" }
  expect(not HasKey(ES.Tabs.Visible(), "farm"), "Farmeo visible por un orden guardado")
  ES.db.tabOrder = nil
  local main = OpenMain()
  expect_eq(main.pages.farm, nil, "la página de Farmeo se crea")
  for _, tab in ipairs(main.tabs) do expect(tab.key ~= "farm", "la pestaña de Farmeo se crea") end
  expect_eq(ES.farmPage, nil, "ES.farmPage")
  ES:SelectPage("farm")
  expect_eq(ES.db.lastPage, ES.Tabs.StartKey(), "abrir «farm» lleva a la de inicio")
  ES:OpenOptions("tabs")
  RunTimers()
  for _, row in ipairs(ES:OptionsWindow().pages.tabs.rows) do
    expect(not (row:IsShown() and row.key == "farm"), "fila de Farmeo en Pestañas")
  end
  for _, cb in ipairs(ES:OptionsWindow().checks) do
    expect(cb.option.key ~= "noFarmZoneNotice", "la opción del aviso de zona sale en las opciones")
  end
  expect(not AllText():find("Farmeo", 1, true), "algún texto dice Farmeo")
end, { boot = false })

test("lo publicado: sin aviso de zona, sin panel y sin grabar nada", function()
  Community(1)
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS + 1)
  Package()
  Boot("scan")
  FireEvent("ZONE_CHANGED_NEW_AREA")
  no_error(FarmUI.CheckZone)
  expect(not Chat():find("Zona de farmeo", 1, true), "aviso de zona: %s", Chat())
  expect_eq(Farm.Start(), nil, "empieza una sesión")
  Loot({ { LINEN, 2 } }, { money = 50 })
  expect_eq(ES.db.farm, nil, "crea CraftersJournalDB.farm")
  expect(not Farm.Listening(), "escucha el botín")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(not FarmUI.PanelShown(), "/cj farm abre el panel")
  FarmUI.ShowPanel()
  expect(FarmUI.Panel() == nil, "el panel se crea")
  expect_eq(ES.db.farmPanel, nil, "guarda el sitio del panel")
end, { boot = false })

test("apagado con /cj farmeo off y datos de cuando estaba encendido: ni se escucha ni se toca nada", function()
  local db = OffState()
  db.farm = { v = 1, sessions = { Fake(1, TANARIS, "mobs", { [LINEN] = 3 }) }, totals = {},
    current = { id = "abc", started = 1, segs = {}, running = true, mark = 5 } }
  db.farmPanel = { shown = true }
  Boot(db)
  expect(not ES.FarmEnabled(), "con devFarm = false sale encendido")
  expect(not Farm.Listening(), "la sesión en marcha se escucha")
  expect(not FarmUI.PanelShown(), "el panel sale abierto")
  Loot({ { LINEN, 2 } })
  FireEvent("PLAYER_LOGOUT")
  expect_eq(#ES.db.farm.sessions, 1, "sesiones guardadas")
  expect_eq(ES.db.farm.current.mark, 5, "la sesión en marcha cambia")
  expect_eq(#ES.db.farm.current.segs, 0, "tramos de la sesión en marcha")
end, { boot = false })

test("/cj farmeo off | on: se guarda en la cuenta, pide /reload y vale al recargar", function()
  Boot("scan")
  expect(ES.FarmEnabled(), "la copia de desarrollo no empieza encendida")
  -- Encendido, /cj farmeo a secas abre el panel (como /cj farm)
  SlashCmdList.CRAFTERSJOURNAL("farmeo")
  expect(FarmUI.PanelShown(), "/cj farmeo encendido no abre el panel")
  FarmUI.HidePanel()
  ClearChat()
  SlashCmdList.CRAFTERSJOURNAL("farmeo off")
  expect_eq(ES.db.devFarm, false, "apagado no se guarda")
  expect(Chat():find("desactivado.", 1, true) and Chat():find("/reload", 1, true), "apagar: %s", Chat())
  expect(ES.FarmEnabled(), "se apaga sin /reload")
  Reload()
  expect(not ES.FarmEnabled(), "no se apaga al recargar")
  expect_eq(ES.Tabs.Info("farm"), nil, "pestaña tras apagarlo")
  expect_eq(OpenMain().pages.farm, nil, "página tras apagarlo")
  expect_eq(Farm.Start(), nil, "graba tras apagarlo")
  ClearChat()
  SlashCmdList.CRAFTERSJOURNAL("farmeo")
  expect(Chat():find("Farmeo (en desarrollo): desactivado.", 1, true), "estado: %s", Chat())
  expect(not FarmUI.PanelShown(), "/cj farmeo apagado abre el panel")
  ClearChat()
  SlashCmdList.CRAFTERSJOURNAL("farmeo on")
  expect_eq(ES.db.devFarm, nil, "encendido (lo de por defecto) se guarda algo")
  expect(Chat():find("activado.", 1, true) and Chat():find("/reload", 1, true), "encender: %s", Chat())
  ClearChat()
  SlashCmdList.CRAFTERSJOURNAL("farmeo quizá")
  expect(Chat():find("/cj farmeo on | off", 1, true), "uso: %s", Chat())
  expect_eq(ES.db.devFarm, nil, "un argumento raro cambia el ajuste")
  Reload()
  expect(ES.FarmEnabled(), "no se vuelve a encender al recargar")
  expect(Farm.Start(), "no graba tras volver a encenderlo")
end, { boot = false })

test("el interruptor no se publica: DevTools.lua va dentro de #@do-not-package@", function()
  local f = assert(io.open(ADDON_DIR .. "/CraftersJournal.toc", "r"))
  local toc = f:read("*a")
  f:close()
  expect(toc:find("#@do%-not%-package@%s*\r?\nDevTools%.lua"), "DevTools.lua ya no va dentro de #@do-not-package@")
end)

---------------------------------------------------------------------------
-- Pulido de la pestaña (polish-farm-tab): raros, Nivel 60, despojos 0, sin «comunidad»
---------------------------------------------------------------------------
-- Un farmeo corto (2 h): la piel salió 4 veces (2/h × 2 h, raro), el cuero 82
local function ShortFarm(extra)
  Community(1)
  local f = CraftersJournalCommunity.farms[1]
  f.hours, f.minLevel, f.maxLevel, f.lootsPerHour = 2, 60, 60, 0
  f.items = { { LIGHT_LEATHER, 41 }, { 8169, 2 } }
  for k, v in pairs(extra or {}) do f[k] = v end
  return TANARIS + 1 .. ":skinning"
end

test("raros: lo que salió menos de 5 veces no cuenta en el oro por hora y va aparte, al final", function()
  Prices()
  local key = ShortFarm()
  local f = ES.FarmData.Read().farms[1]
  expect(ES.FarmData.IsRare(f, 2), "4 en todo el farmeo es raro")
  expect(not ES.FarmData.IsRare(f, 41), "82 no es raro")
  expect(not ES.FarmData.IsRare(f, 2.5), "justo 5 no es raro")
  expect(not ES.FarmData.IsRare({ hours = 0 }, 0.1), "sin horas no se sabe: no es raro")
  -- cuero 41 × 10 + dinero 1800; la piel (2 × 100 = 200/h) va aparte
  expect_near(ES.FarmData.PerHour(f), 41 * 10 + 1800, 0.001, "oro por hora sin la piel")
  expect_near(ES.FarmData.RarePerHour(f), 200, 0.001, "lo raro aparte")
  local spot = ES.FarmData.Spot(key)
  expect_near(spot.perHour, 41 * 10 + 1800, 0.001, "la tarjeta, sin raros")
  expect_near(spot.rarePerHour, 200, 0.001, "rarePerHour del spot")
  expect_eq(spot.items[#spot.items].itemID, 8169, "la piel, al final aunque valga más por unidad")
  expect(spot.items[#spot.items].rare and not spot.items[1].rare, "marcado como raro")
  local m = FarmUI.Detail(key)
  expect_near(m.figures.lootPerHour, 410, 0.001, "botín por hora sin raros")
  expect_near(m.figures.rarePerHour, 200, 0.001, "raros aparte en el detalle")
  expect(DetailItem(m, 8169).rare, "fila rara")
  expect_near(DetailItem(m, 8169).share, 200 / (410 + 200 + 1800), 0.0001, "parte del valor, con los raros")
  -- (con las horas de siempre, nada es raro)
  Community(1)
  expect_eq(ES.FarmData.Spot(key).rarePerHour, nil, "sin raros")
end)

test("detalle: Nivel 60 (no «Niveles 60-60»), despojos por hora 0 = «—», raros en su fila", function()
  Prices()
  Spawns()
  local key = ShortFarm()
  local lines = FarmUI.CommunityLines()
  local row
  for _, l in ipairs(lines) do if l.community then row = l end end
  expect_eq(row.sub, "Nivel 60", "nivel en la lista")
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local text = DetailText()
  expect(not text:find("60-60", 1, true), "sigue 60-60")
  expect(text:find("Raros (aparte)", 1, true), "falta la fila de raros")
  expect(text:find("· raro", 1, true) or text:find("raro", 1, true), "falta la marca raro")
  local d = ES:GetMainFrame().pages.farm.detail
  local lootsValue
  for i, l in ipairs(d.figLabels) do
    if l:IsShown() and l:GetText() == "Despojos por hora" then lootsValue = d.figValues[i]:GetText() end
  end
  expect(lootsValue and lootsValue:find("—", 1, true), "despojos por hora 0 debería ser —: %s", tostring(lootsValue))
  FarmUI.CloseDetail()
end)

test("la pestaña no dice «comunidad» en los textos de los spots (hide-farm-community-stats)", function()
  for _, key in ipairs(FarmUI.COMMUNITY_TEXTS) do
    expect(not key:lower():find("comunidad", 1, true), "texto con comunidad: %s", key)
    local en = ES.Locales.en[key]
    expect(not (en and en:lower():find("community", 1, true)), "traducción con community: %s", tostring(en))
  end
  for _, key in ipairs({ "Lo que saca la comunidad por hora:", "Farmeos de la comunidad", "La comunidad aún no dice qué bichos se matan aquí." }) do
    expect(not ES.Locales.en[key], "sigue la clave «%s»", key)
  end
end)

test("tarjeta como la web: zona y actividad en el mapa, niveles, «de la semana» y la hilera dentro (farm-cards-like-web)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  local card = Card(spot.key)
  expect(card, "sin tarjeta")
  local zone = card.zone:GetText()
  expect(not zone:find(FarmUI.ActivityName(spot.activity), 1, true), "el título lleva la actividad: %s", zone)
  expect(not zone:find("·", 1, true), "el título lleva separador: %s", zone)
  expect_eq(card.act:GetText(), FarmUI.ActivityName(spot.activity), "la actividad, debajo de la zona")
  expect_eq(card.source:GetText():find("Nivel 60", 1, true), 1, "los niveles en la tarjeta")
  expect(spot.weekly and card.weekTag:GetText():find("de la semana", 1, true), "la tarjeta de un farmeo de la semana lleva «de la semana»")
  expect(card.weekBg:IsShown(), "el fondo de «de la semana»")
  local n, size = FarmUI.CARD_ITEMS, FarmUI.CARD_ITEM_SIZE
  expect(FarmUI.CardItemX(1) >= 6, "el primer objeto pegado al borde")
  -- (el hueco n + 1 es el del «+N»)
  expect(FarmUI.CardItemX(n + 1) + size <= FarmUI.CARD_W - 6, "el «+N» se sale o toca el borde: %.1f", FarmUI.CardItemX(n + 1) + size)
  expect(FarmUI.CardItemX(2) - FarmUI.CardItemX(1) - size >= 2, "objetos pegados entre sí")
  expect(FarmUI.CARD_W * 3 + 14 * 2 <= 762, "no caben 3 tarjetas por fila")
end)

test("tarjeta: la cantidad por hora sobre cada icono y «+N» con más de 6 objetos (farm-cards-like-web)", function()
  Prices()
  ShortFarm({ items = { { LIGHT_LEATHER, 41.2 }, { 8169, 3.14 }, { 2, 2 }, { 3, 12 }, { 4, 11 }, { 5, 10 }, { 6, 9 }, { 7, 8 } } })
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  local card = Card(spot.key)
  for i = 1, FarmUI.CARD_ITEMS do
    local b = card.items[i]
    expect(b:IsShown(), "objeto %d", i)
    expect_eq(b.count:GetText(), FarmUI.CountText(b.perHour), "cantidad del objeto " .. i)
  end
  expect_eq(card.more:GetText(), "+2", "los que no caben")
  expect_eq(FarmUI.CountText(41.2), "41", "desde 10, sin decimales")
  expect_eq(FarmUI.CountText(3.14), "3.1", "con un decimal")
  expect_eq(FarmUI.CountText(2), "2", "sin «.0»")
  -- Con 6 o menos, sin «+N»
  ShortFarm()
  ES:RenderFarm()
  expect_eq(Card(FarmUI.Spots()[1].key).more:GetText(), "", "sin «+N» con dos objetos")
end)

test("tarjeta: «+ X en raros» al lado del oro por hora (farm-cards-like-web)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  expect(spot.rarePerHour and spot.rarePerHour > 0, "el spot tiene raros")
  local card = Card(spot.key)
  expect(card.rare:GetText():find(ES.Money(math.floor(spot.rarePerHour + 0.5)), 1, true), "lo de los raros: %s", card.rare:GetText())
  expect(card.rare:GetText():find("en raros", 1, true), "«en raros»: %s", card.rare:GetText())
  ShortFarm({ items = { { LIGHT_LEATHER, 41 } } })
  ES:RenderFarm()
  expect_eq(Card(FarmUI.Spots()[1].key).rare:GetText(), "", "sin raros, nada")
end)

test("tarjeta: «+ X en raros» va en su línea, debajo del oro por hora (al lado se cortaba; captura de Bruno)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local card = Card(FarmUI.Spots()[1].key)
  local p = rawget(card.rare, "_points")[1]
  expect(p[2] == card.gold and p[1] == "TOPLEFT" and p[3] == "BOTTOMLEFT", "los raros no van debajo del oro: %s %s",
    tostring(p[1]), tostring(p[3]))
  local src = rawget(card.source, "_points")[1]
  expect(src[2] == card.gold and src[1] == "TOPLEFT" and src[5] <= -18, "los niveles no dejan sitio a la línea de los raros: %s",
    tostring(src[5]))
  -- La hilera de objetos (abajo) no pisa la línea de los valores: art + oro + raros + niveles + valor + objetos
  expect(FarmUI.CARD_H >= 4 + 108 + 9 + 18 + 16 + 14 + 18 + 30 + 10, "la tarjeta es baja: %d", FarmUI.CARD_H)
end)

test("actividades combinadas: A3 `also` da varios iconos y «Desuello + Bichos» (farm-cards-like-web)", function()
  Prices()
  ShortFarm({ also = { "mobs", "skinning", "bailar", 5, "mobs", "pickpocket" } })
  local f = ES.FarmData.Read().farms[1]
  expect_eq(table.concat(f.also, ","), "mobs,pickpocket", "solo las conocidas, sin la propia ni repetidas")
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  expect_eq(table.concat(spot.also, ","), "mobs,pickpocket", "el spot")
  local card = Card(spot.key)
  for i = 1, 3 do expect(card.actIcons[i].icon:IsShown(), "icono %d", i) end
  expect(not card.actIcons[4].icon:IsShown(), "solo tres iconos")
  expect_eq(card.act:GetText(), "Desuello + Bichos + Robar", "los nombres")
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  expect(table.concat(TOOLTIP, "\n"):find("Desuello + Bichos + Robar", 1, true), "el tooltip:\n%s", table.concat(TOOLTIP, "\n"))
  -- Sin `also` (o roto), un icono
  ShortFarm({ also = "mobs" })
  ES:RenderFarm()
  local one = Card(FarmUI.Spots()[1].key)
  expect(one.actIcons[1].icon:IsShown() and not one.actIcons[2].icon:IsShown(), "un icono sin also")
  expect_eq(one.act:GetText(), "Desuello", "una actividad")
end)

test("actividades combinadas en Mis farmeos: de tus tramos, con al menos un 25 % del tiempo (farm-cards-like-web)", function()
  Prices()
  local farm = Farm.DB()
  -- Tramo 1 (30 min): minería y herboristería; tramo 2 (60 min): solo minería; tramo 3 (10 min): minería y pesca
  local s = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 0, 1800)
  s.segs[1].acts.herbalism = { money = 0, loots = 1, items = { [LINEN] = 1 } }
  s.segs[2] = { mapID = TANARIS, zone = "Z", time = 3600, instance = false, group = false,
    acts = { mining = { money = 0, loots = 1, items = { [COPPER_ORE] = 5 } } } }
  s.segs[3] = { mapID = TANARIS, zone = "Z", time = 600, instance = false, group = false,
    acts = { mining = { money = 0, loots = 1, items = { [COPPER_ORE] = 1 } }, fishing = { money = 0, loots = 1, items = {} } } }
  farm.sessions[1] = s
  local mining
  for _, row in ipairs(Farm.Zones()) do if row.activity == "mining" then mining = row end end
  -- 1800 / 6000 = 30 % con hierbas; 600 / 6000 = 10 % con pesca
  expect_eq(table.concat(mining.also, ","), "herbalism", "solo lo que llega al 25 %")
  FarmUI.view.mode = "mine"
  OpenPage("farm")
  local card = Card(TANARIS .. ":mining")
  expect(card.actIcons[2].icon:IsShown() and not card.actIcons[3].icon:IsShown(), "dos iconos")
  expect_eq(card.act:GetText(), "Minería + Herboristería", "los nombres")
  FarmUI.view.mode = "spots"
end)

test("detalle: sin datos de despojo no hay columna «Por despojo»; con ellos, sí (farm-loot-table-honest)", function()
  Prices()
  Spawns()
  local key = ShortFarm()
  CraftersJournalCommunity.farms[1].lootsPerHour = nil
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.lootHasDrop, false, "sin datos")
  local head = d.lootHead[1]
  expect(not head.cols[3]:IsShown(), "la columna «Por despojo» se ve sin datos")
  expect(not d.lootRows[1].cols[3]:IsShown(), "la celda «Por despojo» se ve sin datos")
  expect(head.cols[4]:IsShown() and head.cols[2]:IsShown(), "por hora y valor por hora siguen")
  ResetTooltip()
  head.tooltip(head)
  expect(not table.concat(TOOLTIP, "\n"):find("Por despojo", 1, true), "el tooltip explica «Por despojo» sin datos")
  FarmUI.CloseDetail()
  CraftersJournalCommunity.farms[1].lootsPerHour = 50
  FarmUI.OpenDetail(key)
  ES:RenderFarm()
  expect_eq(d.lootHasDrop, true, "con datos")
  expect(head.cols[3]:IsShown() and head.cols[3]:GetText():find("Por despojo", 1, true), "la columna con datos")
  FarmUI.CloseDetail()
end)

test("detalle: los raros son orientativos, con «~» (farm-loot-table-honest)", function()
  Prices()
  Spawns()
  local key = ShortFarm()
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local rare, normal
  for _, row in ipairs(d.lootRows) do
    if row:IsShown() then
      if row.cols[1]:GetText():find("orientativo", 1, true) then rare = row else normal = row end
    end
  end
  expect(rare, "falta la fila rara con «raro · orientativo»")
  expect(rare.cols[2]:GetText():find("~", 1, true), "por hora del raro sin «~»: %s", rare.cols[2]:GetText())
  expect(rare.cols[4]:GetText():find("~", 1, true), "valor del raro sin «~»: %s", rare.cols[4]:GetText())
  expect(normal and not normal.cols[2]:GetText():find("~", 1, true), "la fila normal lleva «~»")
  expect(DetailText():find("~", 1, true), "Raros (aparte) sin «~»")
  FarmUI.CloseDetail()
end)

test("tarjeta: «de la semana» es una pastilla dorada con estrella; sin semana, nada (Bruno: «más bonito»)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local card = Card(FarmUI.Spots()[1].key)
  expect(card.weekTag:GetText():find("de la semana", 1, true), "el texto")
  for _, k in ipairs({ "weekEdge", "weekBg", "weekShine", "weekStarBg", "weekStar" }) do
    expect(card[k] and card[k]:IsShown(), "falta o no se ve %s", k)
  end
  ShortFarm({ weekly = false })
  ES:RenderFarm()
  local plain = Card(FarmUI.Spots()[1].key)
  expect_eq(plain.weekTag:GetText(), "", "sin semana, sin texto")
  for _, k in ipairs({ "weekEdge", "weekBg", "weekShine", "weekStarBg", "weekStar" }) do
    expect(not plain[k]:IsShown(), "se ve %s sin ser de la semana", k)
  end
end)

test("panel: «Última:» en corto para que no choque con el reloj (captura de Bruno)", function()
  expect_eq(FarmUI.ShortMoney(38639), ES.Money(40000), "3g 86s 39c -> 4g")
  expect_eq(FarmUI.ShortMoney(133250), ES.Money(130000), "13g 32s 50c -> 13g")
  expect_eq(FarmUI.ShortMoney(8639), ES.Money(8600), "86s 39c -> 86s")
  expect_eq(FarmUI.ShortMoney(42), ES.Money(42), "cobre suelto")
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mobs", {}, 38639, 1043)
  FarmUI.ShowPanel()
  FarmUI.RenderPanel()
  local text = FarmUI.Panel().status:GetText()
  expect(text:find("Última:", 1, true), "sin la última: %s", text)
  expect(not text:find(ES.Money(38639), 1, true), "sigue con plata y cobre: %s", text)
  FarmUI.HidePanel()
end)

---------------------------------------------------------------------------
-- Las muestras de un spot en el detalle (farm-samples-in-addon)
---------------------------------------------------------------------------
local DAY = 86400

-- Una muestra de A3: día n (hacia atrás desde el 30/11/2026), cobre/h de dinero y cuero/h
local function RawSample(n, money, leather, extra)
  local s = { day = 1796000000 - (1796000000 % DAY) - n * DAY, level = 50, seconds = 3600, moneyPerHour = money,
    items = { { LIGHT_LEATHER, leather } } }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

local function WithSamples(samples)
  local c = Community(1)
  c.farms[1].samples = samples
  return c.farms[1]
end

test("muestras: se leen de A3; las rotas se saltan; como mucho 30 y 8 objetos", function()
  Prices()
  local many = {}
  for i = 1, 40 do
    many[i] = RawSample(i, 100, 1)
    if i == 1 then
      many[i].items = {}
      for k = 1, 12 do many[i].items[k] = { 1000 + k, k } end
    end
  end
  many[2] = "nada"
  many[3] = RawSample(3, 100, 1, { seconds = 0 })
  many[4] = RawSample(4, 100, 1, { level = 0 })
  many[5] = RawSample(5, -1, 1)
  many[6] = RawSample(6, 100, 1, { day = 1.5 })
  many[7] = RawSample(7, 100, 1, { items = { { 0, 5 }, { "x", 1 }, { LIGHT_LEATHER, 0 }, { 8169, 2 } } })
  WithSamples(many)
  local f = ES.FarmData.Read().farms[1]
  expect_eq(#f.samples, 30, "como mucho 30")
  expect_eq(f.samples[1].day, many[1].day, "en el orden del archivo (la más reciente primero)")
  expect_eq(#f.samples[1].items, 8, "como mucho 8 objetos")
  expect_eq(f.samples[2].day, many[7].day, "las rotas (2 a 6) se saltan")
  expect_eq(#f.samples[2].items, 1, "solo el objeto con forma")
  expect_eq(f.samples[2].items[1].itemID, 8169, "el bueno")
  -- Sin samples, o que no son una tabla: ninguna, sin error
  WithSamples(nil)
  expect_eq(#ES.FarmData.Read().farms[1].samples, 0, "sin el campo")
  WithSamples("muchas")
  expect_eq(#ES.FarmData.Read().farms[1].samples, 0, "de otro tipo")
end)

test("muestras: oro por hora con tus precios y sin raros; por oro o por fecha; de 10 en 10; lo normal", function()
  Prices()
  -- (cuero: 10 de vendedor; un raro del farmeo: SILK, 0,05/h en 74,5 h = 3,7 veces)
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 1000 }
  ES.db.scans[ES:RealmKey()].items[SILK] = nil
  local farm = WithSamples({
    RawSample(1, 1000, 20, { items = { { LIGHT_LEATHER, 20 }, { SILK, 2 }, { LINEN, 50 } } }), -- 1000 + 200
    RawSample(2, 500, 10),   -- 600
    RawSample(3, 2000, 0),   -- 2000 (sin cuero: el objeto no tiene forma y se salta)
    RawSample(4, 800, 30),   -- 1100
    RawSample(5, 50000, 0),  -- 50000: se sale de lo normal
  })
  farm.items[#farm.items + 1] = { SILK, 0.05 }
  local f = ES.FarmData.Read().farms[1]
  local s = ES.FarmData.SampleRows(f)
  expect_eq(s.total, 5, "todas")
  expect_eq(s.order, "gold", "por oro por hora, por defecto")
  local got = {}
  for i, r in ipairs(s.rows) do got[i] = r.perHour end
  expect_eq(table.concat(got, ","), "50000,2000,1200,1100,600", "de más a menos (sin seda ni lino)")
  expect(s.rows[1].outlier, "la de 50000 se sale")
  for i = 2, 5 do expect(not s.rows[i].outlier, "la %d es normal", i) end
  expect_eq(s.range.min, 600, "lo normal desde la peor normal")
  expect_eq(s.range.max, 2000, "hasta la mejor normal")
  expect_eq(#s.rows[3].items, 1, "solo el cuero en la del día 1")
  local d = ES.FarmData.SampleRows(f, "date")
  expect_eq(d.rows[1].day, f.samples[1].day, "por fecha: la más nueva primero")
  expect_eq(d.rows[5].day, f.samples[5].day, "y la más vieja al final")
  -- Con menos de 4 no se busca lo que se sale; con menos de 2 normales, sin rango
  WithSamples({ RawSample(1, 100, 0), RawSample(2, 90000, 0) })
  local two = ES.FarmData.SampleRows(ES.FarmData.Read().farms[1])
  expect(not two.rows[1].outlier and not two.rows[2].outlier, "con 2 no se marca nada")
  expect_eq(two.range.max, 90000, "rango con las dos")
  WithSamples({ RawSample(1, 100, 0) })
  expect_eq(ES.FarmData.SampleRows(ES.FarmData.Read().farms[1]).range, nil, "una sola: sin rango")
  -- Páginas de 10
  local many = {}
  for i = 1, 23 do many[i] = RawSample(i, i * 100, 0) end
  WithSamples(many)
  f = ES.FarmData.Read().farms[1]
  local p1, p3, past = ES.FarmData.SampleRows(f, "gold", 1), ES.FarmData.SampleRows(f, "gold", 3), ES.FarmData.SampleRows(f, "gold", 9)
  expect_eq(p1.pages, 3, "23 en 3 páginas")
  expect_eq(#p1.rows, 10, "10 en la primera")
  expect_eq(p1.rows[1].perHour, 2300, "la mejor primero")
  expect_eq(#p3.rows, 3, "3 en la última")
  expect_eq(p3.rows[3].perHour, 100, "la peor al final")
  expect_eq(past.page, 3, "pasarse lleva a la última")
end)

test("detalle: «Muestras (N)» con orden, páginas y lo normal; sin muestras, no sale", function()
  Prices()
  local many = {}
  for i = 1, 23 do many[i] = RawSample(i, i * 100, 0) end
  WithSamples(many)
  local key = (TANARIS + 1) .. ":skinning"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d and d:IsShown(), "sin detalle")
  expect(d.sampleTitle:IsShown(), "sin la sección")
  expect_eq(d.sampleTitle:GetText(), "Muestras (23)", "título")
  expect(d.sampleRange:GetText():find("Lo normal: de", 1, true), "lo normal: %s", d.sampleRange:GetText())
  local shown = 0
  for _, row in ipairs(d.sampleRows) do if row:IsShown() then shown = shown + 1 end end
  expect_eq(shown, 10, "10 filas")
  expect_eq(d.sampleRows[1].sample.perHour, 2300, "por oro por hora")
  expect(not d.sortGold:IsEnabled() and d.sortDate:IsEnabled(), "el orden puesto, apagado")
  expect_eq(d.pageText:GetText(), "Página 1 de 3", "páginas")
  expect(d.pageText:IsShown() and not d.prevPage:IsEnabled() and d.nextPage:IsEnabled(), "en la primera")
  -- Clic en «>»: la segunda página
  d.nextPage:GetScript("OnClick")(d.nextPage)
  expect_eq(d.pageText:GetText(), "Página 2 de 3", "a la 2")
  expect_eq(d.sampleRows[1].sample.perHour, 1300, "la 11.ª")
  -- Por fecha: vuelve a la página 1, la más nueva primero
  d.sortDate:GetScript("OnClick")(d.sortDate)
  expect_eq(d.pageText:GetText(), "Página 1 de 3", "otra vez en la 1")
  expect_eq(d.sampleRows[1].sample.day, many[1].day, "la más nueva primero")
  expect(d.sortGold:IsEnabled() and not d.sortDate:IsEnabled(), "ahora por fecha")
  -- El tooltip de una fila: el día, el nivel y el oro por hora
  ResetTooltip()
  d.sampleRows[1].tooltip(d.sampleRows[1])
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(FarmUI.SampleDay(many[1].day), 1, true) and tip:find("Nivel 50", 1, true), "tooltip:\n%s", tip)
  -- Con 10 o menos, sin páginas; sin muestras, sin la sección
  WithSamples({ RawSample(1, 100, 0) })
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  expect_eq(d.sampleTitle:GetText(), "Muestras (1)", "una")
  expect(not d.pageText:IsShown() and not d.nextPage:IsShown(), "sin páginas")
  expect(d.sampleRange:GetText():find("Con más muestras", 1, true), "sin rango: %s", d.sampleRange:GetText())
  WithSamples(nil)
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  expect(not d.sampleTitle:IsShown() and not d.sortGold:IsShown(), "sin muestras, sin sección")
  for _, row in ipairs(d.sampleRows) do expect(not row:IsShown(), "sin filas") end
  FarmUI.CloseDetail()
end)

test("muestras: textos en los 4 idiomas", function()
  for _, key in ipairs({ "Muestras (%d)", "Por oro por hora", "Por fecha", "Lo normal: de %s a %s por hora",
    "Con más muestras saldrá lo normal de este spot.", "Día", "Duración", "Lo que más cayó", "fuera de lo normal",
    "Fuera de lo normal: no cuenta en el rango.", "Página %d de %d" }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
      expect(ES.Locales[lang] and ES.Locales[lang][key], "falta «%s» en %s", key, lang)
    end
  end
end)