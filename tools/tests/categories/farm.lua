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

-- El jugador en una zona (con su nombre y tipo de mapa)
local function Zone(mapID, name)
  SetMapInfo(mapID, name or ("Zona " .. mapID), 3, 1414)
  SetPlayerMap(mapID)
  FireEvent("ZONE_CHANGED_NEW_AREA")
end

local function Wait(seconds) NOW = NOW + seconds end

-- El chat de botín propio de un objeto
local function ChatLoot(itemID, qty)
  if qty and qty > 1 then
    FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF_MULTIPLE, Link(itemID), qty))
  else
    FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, Link(itemID)))
  end
end

-- Un despojo completo: hechizo (si lo hay), LOOT_READY, el chat de lo que entra en las
-- bolsas y LOOT_CLOSED. opts: spell, fishing, guid, money (cobre), take = false (no se
-- coge nada: bolsas llenas), chatDelay (s entre cerrar la ventana y el chat)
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
    for _, it in ipairs(items) do ChatLoot(it[1], it[2] or 1) end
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

test("compartir apagado y sin farmeos", function()
  Community(0, { sharing = false })
  expect_eq(ES.FarmData.Read().state, "sharing", "estado")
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
  expect(page.dash.sort:IsShown(), "el orden en Spots de farmeo")
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect_eq(FarmUI.view.mode, "mine", "vista")
  expect(Card(TANARIS .. ":mining") and not Card(TANARIS + 1 .. ":skinning"), "en Mis farmeos, solo los tuyos")
  expect(not page.dash.sort:IsShown(), "el orden por saturación en Mis farmeos")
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
  expect(text:find("Minería", 1, true), "la actividad")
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

test("las cifras de arriba: spots, el mejor y el de tu zona; en Mis farmeos, zonas, tiempo y tu mejor", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 1 }
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  for _, id in ipairs({ LIGHT_LEATHER, 8169, COPPER_ORE }) do ES.db.scans[ES:RealmKey()].items[id] = nil end
  Community(2)
  CraftersJournalCommunity.farms[1].moneyPerHour = 5000 -- (TANARIS + 1, el mejor)
  SetPlayerMap(UNGORO)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 }, 0, 1800)
  farm.sessions[2] = Fake(2, TANARIS, "skinning", { [COPPER_ORE] = 5 }, 0, 1800)
  farm.sessions[3] = Fake(3, UNGORO, "mining", { [COPPER_ORE] = 5 }, 0, 3600)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  local spots = FarmUI.Spots()
  expect_eq(page.statLabels.first:GetText(), "Spots", "etiqueta")
  expect_eq(page.stats.first:GetText(), "2", "spots que se ven")
  expect_eq(page.statLabels.second:GetText(), "Mejor spot", "etiqueta")
  expect_eq(page.stats.second:GetText(), string.format("%s/h", ES.Money(math.floor(spots[1].perHour + 0.5))), "el mejor")
  expect_eq(page.statLabels.third:GetText(), "Esta zona", "etiqueta")
  expect(page.stats.third:GetText():find("—", 1, true), "sin spot en tu zona: %s", page.stats.third:GetText())
  SetPlayerMap(TANARIS + 2)
  ES:RenderFarm()
  local here = FarmUI.Spots()[1]
  expect(here.here, "la de tu zona, primero")
  expect_eq(page.stats.third:GetText(), string.format("%s/h", ES.Money(math.floor(here.perHour + 0.5))), "el de tu zona")
  -- Mis farmeos
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect_eq(page.statLabels.first:GetText(), "Zonas", "etiqueta")
  expect_eq(page.stats.first:GetText(), "2", "Tanaris y Un'Goro")
  expect_eq(page.statLabels.second:GetText(), "Tiempo farmeado", "etiqueta")
  expect_eq(page.stats.second:GetText(), "2 h 0 min", "media hora, media hora y una hora")
  expect_eq(page.statLabels.third:GetText(), "Mejor oro por hora", "etiqueta")
  expect_eq(page.stats.third:GetText(), string.format("%s/h", ES.Money(200)), "tu mejor: 10 menas en media hora")
end)

test("tarjeta de tus farmeos: oro por hora, sin saturación y la hilera con lo que cae", function()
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
  expect_eq(spots[1].saturation, 0, "sin la app no se sabe la saturación")
  expect_eq(spots[1].items[1].itemID, COPPER_ORE, "el que más vale por hora, primero")
  expect_near(spots[1].items[1].perHour, 20, 0.01, "unidades por hora")
  OpenPage("farm")
  local card = Card(TANARIS .. ":mining")
  expect(card, "no hay tarjeta")
  expect(card.gold:GetText():find("/h", 1, true), "oro por hora: %s", card.gold:GetText())
  -- (en lugar de la saturación, tus sesiones, tu tiempo y lo que sacaste)
  expect_eq(card.source:GetText(), "1 sesiones · 30 min", "sesiones y tiempo")
  expect_eq(card.satLabel:GetText(), "Valor del botín", "etiqueta")
  expect_eq(card.satText:GetText(), ES.Money(204), "lo que sacaste: 100 + 4 + 100")
  expect(not card.meter[1]:IsShown(), "el medidor de saturación")
  expect(card.items[1]:IsShown() and card.items[2]:IsShown() and not card.items[3]:IsShown(), "la hilera: dos objetos")
  expect_eq(card.items[1].itemID, COPPER_ORE, "primer objeto")
  ResetTooltip()
  card.items[1]:GetScript("OnEnter")(card.items[1])
  expect(table.concat(TOOLTIP, "\n"):find("20.0/h", 1, true), "tooltip del objeto:\n%s", table.concat(TOOLTIP, "\n"))
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local tip = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "tus farmeos", "Lo que cae por hora:", "Copper Ore", "Dinero suelto", "Clic: ver el detalle." }) do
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

test("comunidad con compartir apagado: pide activarlo en la app", function()
  Community(0, { sharing = false })
  expect(Has(FarmUI.CommunityLines(), "Activa compartir en la app"), "aviso")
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
      expect(l.sub:find("28 jugadores", 1, true) and l.sub:find("niveles 44-60", 1, true), "respaldo y niveles: %s", l.sub)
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
  for _, want in ipairs({ "Farming spots (3)", "My farms (1)", "Spots", "Best spot", "This zone", "47 more farms with the membership.",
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
  for _, want in ipairs({ "Mining", "Zones", "Time farmed", "Best gold per hour", "Sessions in Tanaris", "1 sessions", "Loot value" }) do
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
-- Saturación de los spots, tarjetas con lo de la comunidad y lo tuyo, filtros, orden
-- y el mapa de la zona
---------------------------------------------------------------------------
test("saturación: «crowd» del archivo o las horas de la semana entre 168, en 4 niveles", function()
  local FD = ES.FarmData
  expect_eq(FD.Crowd({ crowd = 2.4, hours = 1 }), 2.4, "crowd del servidor manda")
  expect_near(FD.Crowd({ hours = 84 }), 0.5, 0.0001, "84 h de 168: medio jugador a la vez")
  expect_eq(FD.Crowd({ hours = 0 }), nil, "sin horas, no se sabe")
  expect_eq(FD.Crowd(nil), nil, "sin farmeo de la comunidad")
  expect_eq(FD.SaturationLevel(nil), 0, "sin datos")
  expect_eq(FD.SaturationLevel(0.2), 1, "libre")
  expect_eq(FD.SaturationLevel(0.5), 2, "tranquila (el tope de libre no entra)")
  expect_eq(FD.SaturationLevel(2), 3, "concurrida")
  expect_eq(FD.SaturationLevel(3), 4, "saturada")
  expect_eq(FD.SaturationLevel(0 / 0), 0, "NaN")
  -- (crowd roto en el archivo: se ignora y se usan las horas)
  Community(1)
  CraftersJournalCommunity.farms[1].crowd = "mucho"
  CraftersJournalCommunity.farms[1].hours = 336
  local spot = FarmUI.Spots()[1]
  expect_near(spot.crowd, 2, 0.0001, "336 h: 2 a la vez")
  expect_eq(spot.saturation, 3, "concurrida")
  OpenPage("farm")
  local card = Card(spot.key)
  expect(card.satText:GetText():find("Concurrida", 1, true), "nombre del nivel: %s", card.satText:GetText())
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  expect(table.concat(TOOLTIP, "\n"):find("2.0 jugadores de la app", 1, true), "tooltip:\n%s", table.concat(TOOLTIP, "\n"))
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

test("filtro por actividad y orden por saturación (los que no se saben, al final)", function()
  Community(3)
  local c = CraftersJournalCommunity.farms
  c[1].hours, c[2].hours, c[3].hours = 600, 10, 200
  c[3].activity = "mining"
  c[1].moneyPerHour = 100000
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(#FarmUI.Spots(), 3, "todos")
  expect_eq(FarmUI.Spots()[1].mapID, TANARIS + 1, "por oro: el que más rinde")
  -- (orden: menos saturados primero)
  page.dash.sort:GetScript("OnClick")(page.dash.sort)
  expect_eq(FarmUI.view.sort, "quiet", "orden")
  local order = {}
  for i, s in ipairs(FarmUI.Spots()) do order[i] = s.mapID end
  expect_eq(table.concat(order, ","), table.concat({ TANARIS + 2, TANARIS + 3, TANARIS + 1 }, ","), "menos saturados primero")
  expect(page.dash.sort:GetText():find("Menos saturados", 1, true), "el botón dice el orden")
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
  expect(page.dash.empty.text:GetText():find("Aún no hay spots de farmeo: llegan con los farmeos de la comunidad", 1, true), "texto del aviso: %s", page.dash.empty.text:GetText())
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
end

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
  for _, want in ipairs({ "Farming spots (1)", "Saturation", "Busy", "You are here", "Most gold per hour" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Spots de farmeo", "Saturación", "Concurrida", "Estás aquí", "Más oro por hora" }) do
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
      obj = { [VEIN] = { "Copper Vein", 0, 0, { 0.5, 0.5, 0.05, 0.2, 0.3, 0.02 } } },
      npc = { [BASILISK] = { "Glasshide Basilisk", 44, 46, { 0.4, 0.6, 0.03 } } },
    },
    [UNGORO] = { obj = { [9999] = { "Otra veta", 0, 0, { 0.1, 0.1, 0.02 } } } },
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
  expect_eq(#m.mobs[1].circles, 2, "sus dos sitios")
  expect_near(m.mobs[1].circles[2].x, 0.2, 0.0001, "x del segundo")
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
  expect_eq(m.figures.players, 28, "jugadores")
  expect_eq(m.figures.sessions, 61, "sesiones")
  expect_eq(m.figures.hours, 74.5, "horas")
  expect_eq(m.figures.minLevel, 44, "nivel")
  expect_eq(m.figures.saturation, 2, "saturación")
  expect_eq(m.figures.crowd, 0.8, "a la vez")
  expect_near(m.figures.perHour, ES.FarmData.PerHour(ES.FarmData.Read().farms[1]), 0.01, "oro por hora")
  -- Desuello: criaturas. El basilisco suelta cuero, pero en otra zona (TANARIS + 1 no tiene)
  expect_eq(m.spawnKind, "npc", "criaturas")
  expect_eq(#m.mobs, 0, "sin datos en esa zona")
  expect_eq(m.listNote, "La comunidad aún no dice qué bichos se matan aquí.", "nota de la comunidad")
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
  expect(page.detail.tags:GetText():find("de la semana", 1, true) and page.detail.tags:GetText():find("comunidad", 1, true),
    "etiquetas: %s", page.detail.tags:GetText())
  page.detail.back:GetScript("OnClick")(page.detail.back)
  expect_eq(FarmUI.view.detail, nil, "Volver")
  expect(page.dash:IsShown() and not page.detail:IsShown(), "las tarjetas")
  -- Mis farmeos
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  key = TANARIS .. ":mining"
  Card(key):GetScript("OnClick")(Card(key))
  expect_eq(FarmUI.view.detail, key, "abierto desde Mis farmeos")
  expect(page.detail.tags:GetText():find("tus farmeos", 1, true), "de dónde: %s", page.detail.tags:GetText())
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

test("detalle: un anillo por sitio en el mapa grande, con su tooltip, y tu punto", function()
  Prices()
  Spawns()
  MapArt()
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
  expect_eq(d.ringsShown, 1, "un anillo")
  local ring = d.rings[1]
  expect(ring:IsShown(), "se ve")
  local scale = 470 / 1002
  expect_near(ring.size, 2 * 0.03 * 470, 0.01, "ancho del anillo")
  local visH = math.min(668, 313 / scale)
  expect_near(ring.px, 0.4 * 470, 0.01, "x")
  expect_near(ring.py, (0.6 * 668 - (668 - visH) / 2) * scale, 0.01, "y (con el recorte de arriba)")
  -- (sin el mapa del juego, estirado al recuadro)
  local sx, sy = FarmUI.MapPoint(UNGORO, 470, 313, 0.5, 0.5)
  expect_near(sx, 235, 0.01, "x sin mapa")
  expect_near(sy, 156.5, 0.01, "y sin mapa")
  ResetTooltip()
  ring:GetScript("OnEnter")(ring)
  local tip = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "Glasshide Basilisk", "Nivel 44-46", "10 despojos", "Suelta de lo que cae aquí:", "Linen Cloth" }) do
    expect(tip:find(want, 1, true), "falta en el tooltip «%s»:\n%s", want, tip)
  end
  expect(d.player:IsShown(), "tu punto")
  expect_near(d.player.px, 0.25 * 470, 0.01, "tu x")
  expect(#d.tiles > 0 and d.tiles[1]:IsShown(), "el mapa de la zona")
  expect_eq(d.mapNote:GetText(), "", "sin nota")
  -- La lista de bichos y la tabla de lo que cae
  expect(d.mobRows[1]:IsShown(), "la fila del basilisco")
  expect_eq(d.mobRows[1].cols[1]:GetText(), "Glasshide Basilisk", "su nombre")
  expect_eq(d.mobRows[1].cols[2]:GetText(), "44-46", "sus niveles")
  expect_eq(d.mobRows[1].cols[3]:GetText(), "10 despojos", "tus despojos")
  expect(d.lootRows[1]:IsShown() and d.lootRows[2]:IsShown(), "lo que cae: dos filas")
  expect_eq(d.lootRows[1].cols[3]:GetText(), "80 %", "% del lino: 8 en 10 despojos")
  -- Minería: dos anillos de la veta; fuera de la zona, sin tu punto
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  SetPlayerMap(UNGORO)
  FarmUI.OpenDetail(TANARIS .. ":mining")
  expect_eq(d.ringsShown, 2, "dos sitios de la veta")
  expect(not d.rings[3] or not d.rings[3]:IsShown(), "el tercero, escondido")
  expect(not d.player:IsShown(), "tu punto fuera de la zona")
end)

test("detalle: anillos solo de los bichos que despojaste; los que no tienen sitios, en la lista sin anillo", function()
  Prices()
  Spawns()
  -- En la zona salen tres criaturas; solo despojaste el basilisco y otra que no tiene
  -- sitios aquí (sí en Un'Goro) y otra que no está en ningún sitio
  ES.Data.FarmSpawns[TANARIS].npc[777] = { "Sand Skitterer", 40, 41, { 0.7, 0.7, 0.05, 0.1, 0.2, 0.03 } }
  ES.Data.FarmSpawns[TANARIS].npc[778] = { "Dune Smasher", 45, 46, { 0.3, 0.3, 0.04 } }
  ES.Data.FarmSpawns[UNGORO].npc = { [888] = { "Devilsaur", 52, 54, { 0.5, 0.5, 0.1 } } }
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
  for i, mob in ipairs(m.mobs) do names[i] = mob.name .. "=" .. mob.kills .. "/" .. #mob.circles end
  expect_eq(table.concat(names, ","), "Glasshide Basilisk=8/1,#999=3/0,Devilsaur=2/0", "los despojados, del que más al que menos")
  expect_eq(d.ringsShown, 1, "solo el anillo del basilisco (ni el Sand Skitterer ni el Dune Smasher)")
  for i = 1, d.ringsShown do expect_eq(d.rings[i].mob.id, BASILISK, "anillo " .. i) end
  expect_eq(m.mobs[3].minLevel, 52, "el de otra zona, con sus niveles")
  expect_eq(d.mapNote:GetText(), "", "con anillos, sin nota")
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
  expect_eq(d.ringsShown, 0, "sin anillos")
  expect(d.mapNote:GetText():find("Sin datos de dónde salen los bichos que matas aquí.", 1, true), "nota: %s", d.mapNote:GetText())
  expect(not d.mobNote:IsShown(), "la lista tiene al Devilsaur")
end)

test("detalle: spot de bichos de la comunidad, con sus mobs (A3): anillos y despojos/h; los tuyos mandan", function()
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  ES.Data.FarmSpawns[TANARIS].npc[777] = { "Sand Skitterer", 40, 41, { 0.7, 0.7, 0.05 } }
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
  for i, mob in ipairs(m.mobs) do names[i] = mob.name .. "=" .. mob.perHour .. "/" .. #mob.circles end
  expect_eq(table.concat(names, ","), "Glasshide Basilisk=30.5/1,Sand Skitterer=12/1,#999=4/0", "del que más al que menos")
  expect_eq(m.mobs[1].kills, nil, "no son despojos tuyos")
  expect_eq(m.listNote, nil, "sin nota en la lista")
  expect_eq(d.ringsShown, 2, "anillos de los dos con sitios")
  expect_eq(d.mobRows[1].cols[3]:GetText(), "30.5/h", "despojos por hora")
  ResetTooltip()
  d.mobRows[1]:GetScript("OnEnter")(d.mobRows[1])
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Despojos por hora: 30.5/h", 1, true), "tooltip: %s", tip)
  -- Sin mobs en A3: la nota de antes
  f.mobs = { { 0, 5 } }
  m = FarmUI.Detail(TANARIS .. ":mobs")
  expect_eq(#m.mobs, 0, "sin bichos")
  expect_eq(m.listNote, "La comunidad aún no dice qué bichos se matan aquí.", "nota de la comunidad")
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
  expect_eq(d.ringsShown, 0, "sin anillos")
  expect(d.mapNote:GetText():find("La pesca y los cofres no tienen sitios fijos", 1, true), "nota: %s", d.mapNote:GetText())
  -- (una sesión de antes, sin las criaturas apuntadas: que grabe otra)
  FarmUI.OpenDetail(UNGORO .. ":mobs")
  expect_eq(d.ringsShown, 0, "sin anillos en Un'Goro")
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
  for _, want in ipairs({ "Back", "Gold per hour (community)", "Your gold per hour", "Loot per hour", "Players", "Loots per hour",
      "What drops", "Per loot", "Share of value", "Veins and herbs (1)", "community and your farms", "Sessions in Tanaris" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Volver", "Oro por hora (comunidad)", "Lo que cae", "Por despojo", "Vetas y hierbas", "comunidad y tus farmeos" }) do
    expect(not text:find(es, 1, true), "sigue en español: %s", es)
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
