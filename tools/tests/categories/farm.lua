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

-- Farmeo se publica desde la 0.79.0 (ES.FarmEnabled, Core.lua): encendido para todos; solo
-- la copia del desarrollador (la que carga DevTools.lua, como estas pruebas) lo apaga con
-- /cj farmeo off (OffState). Las del final arrancan como lo publicado (Package)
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

test("sin pausa: no hay Farm.Pause ni Farm.Resume y el tiempo parado esperando cuenta (remove-farm-pause)", function()
  -- (Bruno 12-17: pausando mientras reaparecen los bichos se inflaba el oro por hora)
  local cur = Start()
  expect_eq(Farm.Pause, nil, "sigue Farm.Pause")
  expect_eq(Farm.Resume, nil, "sigue Farm.Resume")
  Wait(600)
  Loot({ { LINEN, 1 } })
  Wait(300)
  expect_eq(Farm.State(), "running", "estado")
  expect_eq(Farm.Elapsed(cur), 900, "los 5 min de espera cuentan")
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

test("entrar con otro personaje: la sesión del anterior se para y se guarda, sin el botín del nuevo", function()
  -- (Bruno 12-20: lo guardado es de la cuenta y la sesión seguía con el otro personaje,
  -- sumando su botín con la clase y el nivel del primero)
  local name, guid = UnitName, UnitGUID
  local ok, err = pcall(function()
    local cur = Start()
    local id, first = cur.id, cur.char
    Wait(900)
    Loot({ { LINEN, 2 } })
    local left = NOW
    -- (sale y entra una hora después con otro personaje)
    FireEvent("PLAYER_LOGOUT")
    local db = CraftersJournalDB
    Wait(3600)
    UnitName = function() return "Alter" end
    UnitGUID = function(u) if u == "player" then return "Player-1-00000002" end end
    Boot(db)
    expect_eq(Farm.Current(), nil, "la sesión sigue con el otro personaje")
    local saved = ES.db.farm.sessions[#ES.db.farm.sessions]
    expect(saved and saved.id == id, "no se guardó la sesión del primero")
    expect_eq(saved.char, first, "personaje de la sesión guardada")
    expect_eq(saved.ended, left, "acaba cuando saliste")
    expect_eq(Farm.Elapsed(saved), 900, "tiempo de la sesión")
    expect(not saved.left, "se queda la marca de salida")
    Loot({ { LINEN, 5 } })
    expect_eq(Act(saved, TANARIS, "mobs").items[LINEN], 2, "el botín del otro personaje se suma")
    -- (y volver con el mismo personaje sigue la misma sesión: el resto de pruebas de recargar)
  end)
  UnitName, UnitGUID = name, guid
  if not ok then error(err, 0) end
end)

test("una sesión que quedó en pausa con una versión anterior sigue en marcha al entrar (remove-farm-pause)", function()
  local cur = Start()
  Wait(100)
  Loot({ { LINEN, 1 } })
  -- (como la dejaba la pausa de antes)
  cur.running, cur.mark = false, nil
  Reload(500)
  local before = Farm.Elapsed(Farm.Current())
  expect(before < 500, "el tiempo de fuera cuenta: %d", before)
  expect_eq(Farm.State(), "running", "estado")
  expect(Farm.Listening(), "no escucha")
  Wait(100)
  expect_eq(Farm.Elapsed(Farm.Current()), before + 100, "vuelve a contar")
end)

---------------------------------------------------------------------------
-- Eventos solo con la sesión en marcha (D9)
---------------------------------------------------------------------------
test("sin sesión: el botín y el chat no registran ni tocan nada", function()
  local f = CreateFrame("Frame") -- (para que FireEvent conozca los eventos)
  expect(not Farm.Listening(), "escucha sin sesión")
  -- (el cambio de zona sí se escucha siempre: es el aviso de zona de farmeo, FarmUI.CheckZone)
  -- (LOOT_READY sí lo escucha el diario de oro, GoldBook: solo apunta la hora, para que el dinero
  -- del botín automático rápido no salga en «Otros»; Farm no, ver Farm.Listening)
  for _, e in ipairs({ "LOOT_CLOSED", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY" }) do
    expect_eq(FireEvent(e, "player"), 0, "marcos que escuchan " .. e)
  end
  Loot({ { LINEN, 1 } }, { money = 15 })
  expect_eq(ES.db.farm, nil, "no crea nada en lo guardado")
  Start()
  expect(FireEvent("LOOT_CLOSED") >= 1, "en marcha sí escucha")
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

---------------------------------------------------------------------------
-- Solo cuenta lo que despojas tú en el mundo (farm-only-own-loot, Bruno 12-19: «si
-- crafteas algo con el contador activo, ¿te lo marca como farmeado? sería fácil hacer trampa»)
---------------------------------------------------------------------------
local DEEPROCK_SALT, CLAM = 8150, 7973

-- Un botín cuyo origen el juego no dice (en mazmorras el GUID es secreto o no viene)
local function LootNoSource(items, money)
  LOOT.slots, LOOT.fishing = {}, false
  if money then LOOT.slots[#LOOT.slots + 1] = { money = true, guid = nil } end
  for _, it in ipairs(items) do LOOT.slots[#LOOT.slots + 1] = { itemID = it[1], qty = it[2] or 1, guid = nil } end
  FireEvent("LOOT_READY", true)
  for _, it in ipairs(items) do ChatLoot(it[1], it[2] or 1) end
  if money then FireEvent("CHAT_MSG_MONEY", string.format(YOU_LOOT_MONEY, string.format(COPPER_AMOUNT, money))) end
  FireEvent("LOOT_CLOSED")
  LOOT.slots = {}
end

-- hooksecurefunc como el del juego: (tabla, nombre, f) o (nombre, f); f después del original
local function HookSecure()
  hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    rawset(t, name, function(...) local r = { orig(...) } fn(...) return unpack(r) end)
  end
  Farm.ResetItemUseHook()
end

test("fabricar con el contador en marcha no cuenta, aunque ese objeto esté en una ventana de botín", function()
  local cur = Start()
  LOOT_ITEM_CREATED_SELF = LOOT_ITEM_CREATED_SELF or "You create: %s."
  LOOT_ITEM_CREATED_SELF_MULTIPLE = LOOT_ITEM_CREATED_SELF_MULTIPLE or "You create: %sx%d."
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-8150", 8150)
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_CREATED_SELF, Link(DEEPROCK_SALT)))
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_CREATED_SELF_MULTIPLE, Link(DEEPROCK_SALT), 5))
  -- (con la sal en el cadáver sin coger: el «You create» no la confirma)
  LOOT.slots = { { itemID = DEEPROCK_SALT, qty = 1, guid = CREATURE } }
  FireEvent("LOOT_READY", true)
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_CREATED_SELF, Link(DEEPROCK_SALT)))
  FireEvent("LOOT_CLOSED")
  LOOT.slots = {}
  expect_eq(next(cur.segs[1].acts), nil, "actividades")
end)

test("comprar, el correo, comerciar o el banco: sin ventana de botín no cuenta", function()
  local cur = Start()
  -- (comprar al vendedor y sacar del correo dan «You receive item»; la subasta, el comercio
  -- y el banco no dicen nada en el chat de botín)
  FireEvent("CHAT_MSG_LOOT", string.format(LOOT_ITEM_PUSHED_SELF, Link(SILK)))
  ChatLoot(SILK, 20) -- (ni aunque el juego lo escribiera como botín)
  expect_eq(next(cur.segs[1].acts), nil, "actividades")
end)

test("abrir de las bolsas algo comprado sin que el juego diga de dónde viene (mazmorra): no cuenta", function()
  HookSecure()
  local cur = Start()
  BAGS = { [CLAM] = 3 }
  C_Container.UseContainerItem(0, 1)
  LootNoSource({ { 7974, 1 } }, 40)
  expect_eq(next(cur.segs[1].acts), nil, "la almeja, ni su dinero")
  -- (pasados ITEM_USE_WINDOW s, un cadáver sin origen claro vuelve a ser de un bicho)
  Wait(Farm.ITEM_USE_WINDOW + 1)
  LootNoSource({ { LINEN, 2 } })
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 2, "el cadáver de después")
  -- (y con el GUID claro de un bicho cuenta aunque acabes de abrir algo)
  C_Container.UseContainerItem(0, 1)
  Loot({ { SILK, 1 } })
  expect_eq(Act(cur, TANARIS, "mobs").items[SILK], 1, "el bicho con su GUID")
end)

test("usar algo sin botín (una poción) no quita el cadáver de después", function()
  HookSecure()
  local cur = Start()
  BAGS = { [929] = 2 }
  local info = C_Container.GetContainerItemInfo
  C_Container.GetContainerItemInfo = function(b, sl) local t = info(b, sl) if t then t.hasLoot = false end return t end
  C_Container.UseContainerItem(0, 1)
  LootNoSource({ { LINEN, 1 } })
  expect_eq(Act(cur, TANARIS, "mobs").items[LINEN], 1, "cuenta")
end)

test("desencantar o forzar una cerradura sin origen del botín: no cuenta", function()
  local cur = Start()
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-13262", 13262)
  LootNoSource({ { STRANGE_DUST, 3 } })
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-1804", 1804)
  LootNoSource({ { SILK, 2 } }, 25)
  expect_eq(next(cur.segs[1].acts), nil, "actividades")
end)

test("dinero sin ventana de botín: solo «tu parte» en grupo cuenta", function()
  local cur = Start()
  FireEvent("CHAT_MSG_MONEY", string.format(YOU_LOOT_MONEY, string.format(COPPER_AMOUNT, 50)))
  FireEvent("CHAT_MSG_MONEY", string.format(LOOT_MONEY_SPLIT, string.format(COPPER_AMOUNT, 30)))
  expect_eq(next(cur.segs[1].acts), nil, "en solitario, nada")
  IN_GROUP = true
  FireEvent("CHAT_MSG_MONEY", string.format(YOU_LOOT_MONEY, string.format(COPPER_AMOUNT, 50)))
  FireEvent("CHAT_MSG_MONEY", string.format(LOOT_MONEY_SPLIT, string.format(COPPER_AMOUNT, 30)))
  expect_eq(Act(cur, TANARIS, "mobs").money, 30, "solo tu parte del grupo")
end)

test("un contenedor del mundo cuenta al cogerlo; su contenido al abrirlo, no (no se cuenta dos veces)", function()
  HookSecure()
  local cur = Start()
  Loot({ { CLAM, 1 } })
  expect_eq(Act(cur, TANARIS, "mobs").items[CLAM], 1, "la almeja")
  BAGS = { [CLAM] = 1 }
  C_Container.UseContainerItem(0, 1)
  Loot({ { 7974, 1 } }, { guid = BAG_ITEM })
  expect_eq(Act(cur, TANARIS, "mobs").items[7974], nil, "lo de dentro")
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
-- Mazmorras (farm-dungeons): Forever no tiene mapas de mazmorra (GetBestMapForUnit da nil
-- dentro). El tramo va con mapID = -instanceID y cuenta sus runs
---------------------------------------------------------------------------
local ZF, ZF_ID = -209, 209

-- Entrar en Zul'Farrak (pantalla de carga) y salir a Tanaris
local function EnterZF()
  IN_INSTANCE, INSTANCE = true, { id = ZF_ID, name = "Zul'Farrak" }
  SetPlayerMap(nil)
  FireEvent("PLAYER_ENTERING_WORLD")
end
local function LeaveZF()
  IN_INSTANCE, INSTANCE = false, nil
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS)
  FireEvent("PLAYER_ENTERING_WORLD")
end

test("dos horas en Zul'Farrak: el tramo se guarda con mapID -209 (antes se tiraba por no tener mapa)", function()
  Start()
  Wait(60)
  EnterZF()
  Loot({ { SILK, 3 } }, { money = 5000 })
  Wait(7200)
  local saved = Farm.Stop()
  IN_INSTANCE, INSTANCE = false, nil
  expect(saved, "la sesión no se guardó")
  local a, seg = Act(saved, ZF, "mobs")
  expect(seg, "sin tramo de Zul'Farrak")
  if not seg then return end
  expect_eq(seg.time, 7200, "tiempo dentro")
  expect_eq(seg.instance, true, "instancia")
  expect_eq(seg.runs, 1, "runs")
  expect_eq(seg.zone, "Zul'Farrak", "nombre")
  expect_eq(a.items[SILK], 3, "botín")
  expect_eq(a.money, 5000, "dinero")
  expect_eq(Farm.ZoneName(ZF), "Zul'Farrak", "nombre de la zona")
  expect_eq(Farm.Dungeon(ZF).map, TANARIS, "la entrada está en Tanaris (Data/Dungeons.lua)")
  local row
  for _, r in ipairs(Farm.Zones()) do if r.mapID == ZF then row = r end end
  expect(row and row.runs == 1 and row.runsPerHour and row.runSeconds == 7200, "fila de la mazmorra con sus runs")
  local spot
  for _, s in ipairs(ES.FarmData.Spots({ source = "own" })) do if s.mapID == ZF then spot = s end end
  expect(spot and spot.dungeon, "el spot de la mazmorra sale en Mis farmeos")
end)

test("runs de una mazmorra: el tiempo fuera reiniciando cuenta para ella; con botín fuera o /reload no", function()
  IN_INSTANCE, INSTANCE = true, { id = ZF_ID, name = "Zul'Farrak" }
  SetPlayerMap(nil)
  local cur = Farm.Start()
  Loot({ { SILK, 1 } })
  Wait(600)
  LeaveZF()
  Wait(120)                 -- reiniciar, sin botín: va a la mazmorra
  EnterZF()
  Wait(300)
  Reload()                  -- (dentro: no es otro run)
  cur = Farm.Current()
  Wait(300)
  LeaveZF()
  Wait(60)
  Loot({ { LINEN, 1 } })    -- botín en Tanaris: ese rato ya es de otro farmeo
  Wait(60)
  EnterZF()
  Wait(300)
  local _, seg = Act(cur, ZF, "mobs")
  local _, out = Act(cur, TANARIS, "mobs")
  local total = Farm.Elapsed(cur) -- (/reload también lleva su rato: Boot)
  local saved = Farm.Stop()
  IN_INSTANCE, INSTANCE = false, nil
  expect_eq(seg.runs, 3, "runs")
  -- En Tanaris solo queda el rato del botín (60 + 60); los 120 del primer reinicio son de la mazmorra
  expect_eq(out.time, 120, "en Tanaris queda el rato con botín")
  expect_eq(seg.time, total - 120, "tiempo de la mazmorra con el reinicio")
  expect(seg.time >= 600 + 120 + 300 + 300 + 300, "tiempo de la mazmorra: %s", tostring(seg.time))
  expect(saved, "guardada")
end)

test("ficha de una mazmorra: «Mazmorra», el mapa de Tanaris con la puerta, sin bichos ni recorrido, con sus runs", function()
  IN_INSTANCE, INSTANCE = true, { id = ZF_ID, name = "Zul'Farrak" }
  SetPlayerMap(nil)
  Farm.Start()
  Loot({ { SILK, 4 } }, { money = 9000 })
  Wait(600)
  LeaveZF()
  Wait(60)
  EnterZF()
  Loot({ { SILK, 2 } })
  Wait(540)
  Farm.Stop()
  IN_INSTANCE, INSTANCE = false, nil
  local spot
  for _, s in ipairs(ES.FarmData.Spots({ source = "own" })) do if s.mapID == ZF then spot = s end end
  expect(spot, "sin spot de la mazmorra")
  if not spot then return end
  expect(ES.FarmUI.ActivitiesName(spot):find(ES.L["Mazmorra"], 1, true) == 1, "la tarjeta dice Mazmorra: %s", ES.FarmUI.ActivitiesName(spot))
  expect_eq(ES.FarmUI.ArtMap(ZF), TANARIS, "se pinta el mapa de la entrada")
  local dots = ES.FarmUI.CardDots(spot)
  expect(#dots == 2 and math.abs(dots[1] - 0.387) < 0.001, "la tarjeta marca la puerta")
  local d = ES.FarmUI.Detail(spot)
  expect(d.dungeon, "la ficha sabe que es una mazmorra")
  expect(d.door and math.abs(d.door.x - 0.387) < 0.001 and math.abs(d.door.y - 0.201) < 0.001, "la puerta en la ficha")
  expect_eq(#d.mobs, 0, "sin bichos en el mapa")
  expect_eq(#d.paths, 0, "sin recorrido")
  expect_eq(d.figures.runsPerHour, 2 * 3600 / 1200, "runs por hora")
  expect_eq(d.figures.runSeconds, 600, "run media (con el reinicio)")
  local labels = {}
  for _, r in ipairs(ES.FarmUI.FigureRows(d)) do labels[r[1]] = r[2] end
  expect(labels[ES.L["Runs por hora"]] == "6" and labels[ES.L["Por run"]] and labels[ES.L["Run media"]], "las filas de los runs")
end)

test("categoría «Mazmorra»: su filtro deja solo las mazmorras y su icono va primero en la tarjeta", function()
  IN_INSTANCE, INSTANCE = true, { id = ZF_ID, name = "Zul'Farrak" }
  SetPlayerMap(nil)
  Farm.Start()
  Loot({ { SILK, 4 } })
  Wait(600)
  Farm.Stop()
  IN_INSTANCE, INSTANCE = false, nil
  SetPlayerMap(TANARIS)
  Farm.Start()
  Loot({ { SILK, 3 } })
  Wait(600)
  Farm.Stop()
  local function maps(activity)
    local out = {}
    for _, s in ipairs(ES.FarmData.Spots({ source = "own", activity = activity })) do out[#out + 1] = s.mapID end
    table.sort(out)
    return table.concat(out, ",")
  end
  expect_eq(maps("dungeon"), tostring(ZF), "el filtro Mazmorra deja solo Zul'Farrak")
  expect_eq(maps("mobs"), ZF .. "," .. TANARIS, "el filtro Bichos sigue con las dos")
  expect_eq(table.concat(ES.FarmUI.CardActs({ mapID = ZF, activity = "mobs" }), ","), "dungeon,mobs", "icono de mazmorra primero")
  expect_eq(table.concat(ES.FarmUI.CardActs({ mapID = TANARIS, activity = "mobs" }), ","), "mobs", "fuera, sin él")
  expect(ES.FarmUI.ACTIVITY_ICON.dungeon:find("Dungeon", 1, true), "icono propio")
  expect_eq(ES.FarmUI.ActivityName("dungeon"), ES.L["Mazmorra"], "su nombre en el filtro")
end)

test("runs de una mazmorra: más de Farm.OUTSIDE_MAX fuera no se cuenta como reinicio", function()
  IN_INSTANCE, INSTANCE = true, { id = ZF_ID, name = "Zul'Farrak" }
  SetPlayerMap(nil)
  local cur = Farm.Start()
  Loot({ { SILK, 1 } })
  Wait(600)
  LeaveZF()
  Wait(Farm.OUTSIDE_MAX + 60)
  EnterZF()
  Wait(60)
  local _, seg = Act(cur, ZF, "mobs")
  Farm.Stop()
  IN_INSTANCE, INSTANCE = false, nil
  expect_eq(seg.runs, 2, "runs")
  expect_eq(seg.time, 660, "sin el rato fuera")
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
  -- (en mazmorras el GUID del botín puede ser secreto: ni se lee; ver vendors)
  local SECRET = setmetatable({}, { __index = function() error("secreto indexado", 2) end })
  local secret = issecretvalue
  issecretvalue = function(v) return rawequal(v, SECRET) end
  local ok, id = pcall(Farm.NpcID, SECRET)
  local okC, act = pcall(Farm.Classify, SECRET)
  issecretvalue = secret
  expect(ok and id == nil, "GUID secreto: %s", tostring(id))
  expect(okC and act == "mobs", "GUID secreto al clasificar: %s", tostring(act))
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
  -- Otra zona: su propia lista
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
-- (`sell`, farm-vendor-value: el precio de venta al vendedor de lo que cae; es del juego, no una valoración)
local ACT_FIELDS = { "money", "loots", "items", "mobs", "sell" }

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
  expect_eq(seg.acts.mobs.sell[LINEN], ES:VendorSellPrice(LINEN), "precio de vendedor del lino")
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
  Wait(600) -- (farm-min-session) 10 min: si no, no cuenta
  Farm.Stop()
  expect_eq(#farm.sessions, 500, "sesiones")
  expect_eq(farm.sessions[1].id, "fake2", "la más vieja ha salido")
  local t = farm.totals[TANARIS].mobs
  expect_eq(t.time, 600, "tiempo en totals")
  expect_eq(t.money, 10, "dinero en totals")
  expect_eq(t.items[LINEN], 1, "objetos en totals")
  -- («Tus farmeos» no cambia por mover una sesión a totals: lo mismo salvo la sesión nueva)
  local after = Farm.Zones()[1]
  expect_eq(after.time, before.time + 600, "tiempo de la zona")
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
  Wait(600) -- (farm-min-session)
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

test("farm-min-session: una sesión de menos de 10 min no cuenta en tus farmeos (como la web)", function()
  expect_eq(Farm.MIN_FARM_SESSION, 600, "10 min, como MIN_FARM_SESSION_SECONDS de la web")
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 1 }
  SetPrice(SILK, 1000)
  Start()
  Wait(3600)
  Loot({ { SILK, 20 } })
  local long = Farm.Stop()
  -- La 2451 de la web: 99 s con 4 objetos, que pasado a una hora sale disparado
  Start()
  Wait(99)
  Loot({ { SILK, 4 } })
  local short = Farm.Stop()
  expect(Farm.CountsAsFarm(long), "la de 1 h cuenta")
  expect(not Farm.CountsAsFarm(short), "la de 99 s no")
  local zones = Farm.Zones()
  expect_eq(#zones, 1, "un farmeo")
  expect_eq(zones[1].sessions, 1, "solo con la larga")
  expect_near(zones[1].perHour, 20 * 950, 0.01, "su oro por hora no lo sube la corta")
  local runs = Farm.SpotRuns(zones[1].mapID, zones[1].activity)
  expect_eq(#runs.samples, 1, "en tus farmeos del spot, solo la larga")
  expect_eq(Farm.SpotLoots(zones[1].mapID, zones[1].activity).items[SILK] or 0, 20, "los despojos del spot, sin la corta")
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

-- Paridad con la web (farm-vendor-value, Bruno 12-19: el widget y la web tienen que dar lo mismo). Los MISMOS casos y
-- resultados que CraftersJournal-Services/server/test/farm-value-parity.test.ts: si cambia uno, cambian los dos.
local function ParityPrices()
  local AH_MIN = { [4338] = 60, [9641] = 5000, [7974] = 200, [5498] = 3000, [5500] = 4000 }
  local VENDOR = { [4338] = 25, [9641] = 18750, [18083] = 2400, [5498] = 400 }
  local items = ES.db.scans[ES:RealmKey()].items
  for _, id in ipairs({ 4338, 9641, 18083, 7973, 7974, 7971, 5498, 5500, 13926, 99999 }) do
    ITEM_INFO[id] = { name = "#" .. id, sell = VENDOR[id] or 0 }
    items[id] = nil
  end
  for id, p in pairs(AH_MIN) do SetPrice(id, p) end
end

test("paridad con la web: cada objeto y la sesión valen lo mismo que en /farms y el admin", function()
  local UNIT = { { 4338, 57 }, { 9641, 18750 }, { 18083, 2400 }, { 7973, 361 }, { 99999, 0 } }
  ParityPrices()
  expect_eq(Farm.AH_CUT, 0.05, "la comisión de la AH")
  for _, c in ipairs(UNIT) do
    expect_near(Farm.ItemValue(c[1]), c[2], 1e-6, "objeto %d", c[1])
  end
  local cur = Start()
  Loot({ { 4338, 34 }, { 9641, 1 }, { 18083, 2 }, { 7973, 2 }, { 99999, 1 } }, { money = 53793 })
  Wait(3600)
  local s = Farm.Stop()
  local _, money, value = Farm.SessionLoot(s)
  expect_eq(money, 53793, "dinero suelto")
  expect_near(value, 80003, 1e-6, "la sesión: dinero suelto + objetos")
  expect_near(Farm.PerHour(value, 3600), 80003, 1e-6, "oro por hora del widget")
end)

-- (farm-median-latest-scan) Los mismos casos que «la portada es la mediana» de farm-value-parity.test.ts
test("paridad con la web: la portada es la mediana de los farmeos (par, impar y sin farmeos)", function()
  ParityPrices()
  local function S(mph, items)
    local out = {}
    for i, it in ipairs(items) do out[i] = { itemID = it[1], perHour = it[2] } end
    return { day = 20000, level = 60, seconds = 3600, moneyPerHour = mph, items = out }
  end
  -- 1570 (1000 + 10 × 57), 23750 (5000 + 18750), 2000, 4800 (2 × 2400)
  local all = { S(1000, { { 4338, 10 } }), S(5000, { { 9641, 1 } }), S(2000, {}), S(0, { { 18083, 2 } }) }
  local function F(samples)
    return { mapID = 1446, hours = 4, moneyPerHour = 2000, items = { { itemID = 4338, perHour = 2.5 } }, samples = samples }
  end
  expect_near(ES.FarmData.PerHour(F(all)), 3400, 1e-6, "par: la media de los dos del medio")
  expect_near(ES.FarmData.PerHour(F({ all[1], all[2], all[3] })), 2000, 1e-6, "impar: el del medio")
  expect_near(ES.FarmData.PerHour(F({})), 2000 + 2.5 * 57, 1e-6, "sin farmeos: la media de antes")
end)

-- (farm-qa-fixes) Los mismos casos que farm-qa-fixes.test.ts de la web
test("farm-qa-fixes 7: la mediana, con lo que cayó ÷ la duración, no con el por hora redondeado", function()
  ParityPrices()
  -- 1 en 3 h: 0,333…/h (redondeado, 0,3); el dinero suelto, 1000 en 3 h
  local s = { day = 0, level = 50, seconds = 10800, moneyPerHour = 333, money = 1000,
    items = { { itemID = 4338, perHour = 0.3, count = 1 } } }
  expect_near(ES.FarmData.MedianPerHour({ samples = { s } }), 1000 / 3 + 57 / 3, 1e-6, "sin redondeo")
  -- sin cantidad (app de antes): el por hora que trae
  s.items[1].count, s.money = nil, nil
  expect_near(ES.FarmData.MedianPerHour({ samples = { s } }), 333 + 0.3 * 57, 1e-6, "como antes")
end)

test("farm-addon-data-as-is: cada muestra con el vendedor que mandó su addon (paridad con la web)", function()
  ParityPrices()
  -- 1 de cada en 1 h. Sin `sell`: 9641 al vendedor de hoy (18750), 4338 a la AH neta (57)
  local raw = { day = 0, level = 50, seconds = 3600, moneyPerHour = 0, money = 0, items = { { 9641, 1, 1 }, { 4338, 1, 1 } } }
  expect_near(ES.FarmData.MedianPerHour({ samples = { ES.FarmData.Sample(raw) } }), 18750 + 57, 1e-6, "sin vendedor propio")
  -- Con el suyo: 9641 a 100 (gana la AH neta, 4750) y 4338 a 60 (gana a la AH neta, 57)
  raw.sell = { { 9641, 100 }, { 4338, 60 }, { "x", 3 } }
  local s = ES.FarmData.Sample(raw)
  expect_eq(s.sell[9641], 100, "se lee")
  expect_near(ES.FarmData.MedianPerHour({ samples = { s } }), 4750 + 60, 1e-6, "con el suyo")
  -- Sin tope de objetos
  raw.items = {}
  for i = 1, 60 do raw.items[i] = { 1000 + i, 1, 1 } end
  expect_eq(#ES.FarmData.Sample(raw).items, 60, "todos los objetos")
end)

test("one-session-one-farm: la sesión entera va al farmeo de su actividad principal (como la web)", function()
  expect_eq(Farm.MainActivity({ segs = { { acts = { mobs = { loots = 52 }, pickpocket = { loots = 606 }, chests = { loots = 58 } } } } }),
    "pickpocket", "la de más botines")
  expect_eq(Farm.MainActivity({ segs = { { acts = { mobs = { loots = 18 }, skinning = { loots = 18 } } } } }),
    "skinning", "empatadas, en el orden de la web")
  local farm = Farm.DB()
  expect(farm, "sin base de farmeo")
  if not farm then return end
  local sessions, totals = farm.sessions, farm.totals
  farm.sessions, farm.totals = { { started = 1, ended = 3601, segs = { { mapID = 1446, zone = "Tanaris", time = 3600, acts = {
    pickpocket = { money = 1000, loots = 600, items = { [5432] = 2 } },
    mobs = { money = 500, loots = 50, items = { [4338] = 3 } },
    chests = { money = 0, loots = 58, items = { [11966] = 1 } } } } } } }, {}
  local rows = {}
  for _, r in ipairs(Farm.Zones()) do if r.mapID == 1446 then rows[#rows + 1] = r end end
  farm.sessions, farm.totals = sessions, totals
  expect_eq(#rows, 1, "un solo farmeo")
  expect_eq(rows[1] and rows[1].activity, "pickpocket", "el de robar")
  expect_eq(rows[1] and rows[1].money, 1500, "con el dinero de todas")
  expect_eq(rows[1] and rows[1].items[4338], 3, "y lo que cayó de los bichos")
  expect_eq(rows[1] and rows[1].items[11966], 1, "y de los cofres")
end)

test("farm-qa-fixes 5 / rare-once: en un farmeo, lo que el spot no lista solo es «raro» si cayó una vez; «Resto» cierra la tabla", function()
  local common = { [4338] = true, [9641] = false }
  -- (rare-jackpot) worth y total del farmeo: 500 de 1000 llega a la quinta parte; 19 de 399, no
  expect_eq(ES.FarmData.RunItemRare({ mapID = 1446 }, common, 2589, 8, 500, 1000), false, "8 veces: no")
  expect_eq(ES.FarmData.RunItemRare({ mapID = 1446 }, common, 2589, 2, 500, 1000), false, "2 veces: no (rare-once)")
  expect_eq(ES.FarmData.RunItemRare({ mapID = 1446 }, common, 2589, 1, 500, 1000), true, "1 vez y vale: sí")
  expect_eq(ES.FarmData.RunItemRare({ mapID = 1446 }, common, 2589, 1, 19, 399), false, "1 vez y barato: no (rare-jackpot)")
  expect_eq(ES.FarmData.RunItemRare({ mapID = 1446 }, common, 9641, 9, 0, 1000), true, "el spot lo da por raro")
  expect_eq(ES.FarmData.RunItemRare({ mapID = -209 }, common, 2589, 1, 500, 1000), false, "en mazmorras, nada")
  local model = { spot = { community = {} }, figures = { perHour = 1570, moneyPerHour = 1000 },
    items = { { itemID = 4338, value = 380 } } }
  expect_near(ES.FarmUI.LootRest(model), 190, 1e-9, "lo que falta para el titular")
  model.figures.perHour = 1380.4
  expect_eq(ES.FarmUI.LootRest(model), nil, "menos de 1 cobre: sin fila")
  model.spot.community = nil
  model.figures.perHour = 5000
  expect_eq(ES.FarmUI.LootRest(model), nil, "lo tuyo: sin fila")
end)

-- (rare-jackpot, Bruno 2026-12-20: «solo es el staff») El mismo caso que rare-jackpot.test.ts de la web: el desuello de
-- las Estepas Ardientes (1428, «Cachorrillo negro») marcaba como raros 11 objetos de una unidad; solo lo es el bastón
test("rare-jackpot: raro = salió una vez y vale al menos la quinta parte del farmeo (solo el bastón)", function()
  local STAFF, LEATHER = 812, 4234
  local junk = {}
  for i = 1, 10 do junk[i] = 3000 + i end
  local scan = ES.db.scans[ES:RealmKey()].items
  local function Price(id, sell) ITEM_INFO[id] = { name = "#" .. id, sell = sell }; scan[id] = nil end
  Price(STAFF, 1860000)
  Price(LEATHER, 1000)
  for _, id in ipairs(junk) do Price(id, 2000) end
  -- Una hora: 40 cueros, 50 platas sueltas, diez objetos de 20 platas y el bastón (186 g)
  local function Run(withStaff)
    local items = { { itemID = LEATHER, perHour = 40, count = 40 } }
    for _, id in ipairs(junk) do items[#items + 1] = { itemID = id, perHour = 1, count = 1 } end
    if withStaff then items[#items + 1] = { itemID = STAFF, perHour = 1, count = 1 } end
    return { day = 0, level = 45, seconds = 3600, moneyPerHour = 5000, money = 5000, items = items }
  end
  local function Rares(list)
    local out = {}
    for _, it in ipairs(list) do if it.rare then out[#out + 1] = it.itemID end end
    table.sort(out)
    return table.concat(out, ",")
  end
  local listed = {}
  for i, it in ipairs(Run(true).items) do listed[i] = { itemID = it.itemID, perHour = it.perHour } end
  local farm = { mapID = 1428, activity = "skinning", hours = 1, moneyPerHour = 5000, items = listed, samples = { Run(true) } }
  -- El spot: solo el bastón, y suma
  local spotRares = {}
  for _, it in ipairs(farm.items) do spotRares[#spotRares + 1] = { itemID = it.itemID, rare = ES.FarmData.IsRare(farm, it.perHour, it.itemID) } end
  expect_eq(Rares(spotRares), "812", "spot: solo el bastón")
  expect_near(ES.FarmData.RarePerHour(farm), 1860000, 1e-6, "en raros, lo del bastón")
  expect(ES.FarmData.PerHour(farm) > ES.FarmData.RarePerHour(farm), "ya sumado")
  -- El farmeo suelto: lo que el spot lista se hereda
  expect_eq(Rares(ES.FarmData.ValueSamples(farm)[1].items), "812", "farmeo: solo el bastón")
  -- Lo que el spot no lista: una vez y al menos la quinta parte de ese farmeo
  local trimmed = { mapID = 1428, activity = "skinning", hours = 4, moneyPerHour = 5000, items = { { itemID = LEATHER, perHour = 40 } }, samples = { Run(true) } }
  expect_eq(Rares(ES.FarmData.ValueSamples(trimmed)[1].items), "812", "sin listar: solo el bastón")
  trimmed.samples = { Run(false) }
  expect_eq(Rares(ES.FarmData.ValueSamples(trimmed)[1].items), "", "sin el bastón, nada")
  -- Sin precio, con el farmeo a 0 o en mazmorras, no
  expect(not ES.FarmData.IsJackpot(0, 1000), "sin precio")
  expect(not ES.FarmData.IsJackpot(500, 0), "farmeo a 0")
  expect(ES.FarmData.IsJackpot(ES.FarmData.RARE_SHARE * 1000, 1000), "justo la quinta parte")
  expect(not ES.FarmData.IsJackpot(ES.FarmData.RARE_SHARE * 1000 - 1, 1000), "por debajo")
  expect(not ES.FarmData.IsRare({ mapID = -209, hours = 1 }, 1, STAFF, 1000), "en mazmorras, nada")
  expect(not ES.FarmData.IsRare(farm, 2, STAFF, 1000), "dos veces: no (rare-once)")
  for _, id in ipairs(junk) do ITEM_INFO[id] = nil end
  ITEM_INFO[STAFF], ITEM_INFO[LEATHER] = nil, nil
end)

test("farm-qa-fixes 4: las criaturas, con su nombre en español (QuestieDB)", function()
  ES:SetLanguage("es")
  expect_eq(ES:NpcName(3099, "Dire Mottled Boar"), "Jabalí jaspeado feroz", "por la criatura")
  expect_eq(ES:NpcLabel("Dire Mottled Boar"), "Jabalí jaspeado feroz", "el farmeo padre, por el nombre")
  expect_eq(ES:NpcLabel("Mi farmeo"), "Mi farmeo", "lo que no es una criatura, tal cual")
  ES:SetLanguage("en")
  expect_eq(ES:NpcName(3099, "Dire Mottled Boar"), "Dire Mottled Boar", "en inglés, el de siempre")
  expect_eq(ES:NpcLabel("Dire Mottled Boar"), "Dire Mottled Boar", "y el padre")
  ES:SetLanguage("es")
end)

test("farm-qa-fixes 16: con un solo farmeo no hay «Mejor farmeo»", function()
  local d = { tileBest = {}, tileMoney = {}, tileRare = {} }
  local model = { figures = {}, samples = { best = 3000, total = 1, bestRun = { day = 0 } } }
  expect_eq(#ES.FarmUI.SmallTiles(d, model), 0, "uno solo")
  model.samples.total = 2
  expect_eq(ES.FarmUI.SmallTiles(d, model)[1][1], d.tileBest, "con dos, sí")
end)

test("paridad con la web: los raros suman; en una mazmorra ni se marcan", function()
  ParityPrices()
  -- 2 h; el amuleto (1 en total) y los guantes (2) serían raros fuera de una mazmorra
  local items = { { itemID = 4338, perHour = 17 }, { itemID = 9641, perHour = 0.5 }, { itemID = 18083, perHour = 1 } }
  local dungeon = { mapID = -209, hours = 2, moneyPerHour = 26896, items = items }
  local zone = { mapID = 1446, hours = 2, moneyPerHour = 26896, items = items }
  expect(not ES.FarmData.IsRare(dungeon, 0.5, 9641), "en Zul'Farrak, 1 en todo el farmeo no es raro")
  expect_near(ES.FarmData.PerHour(dungeon), 39640, 1e-6, "mazmorra: todo cuenta")
  -- Fuera, el amuleto (1 en total) es raro: se marca, pero suma (9375 de los 39640, más de la quinta parte: rare-jackpot;
  -- Bruno 12-19). Los guantes (2), ya no (rare-once)
  expect(ES.FarmData.IsRare(zone, 0.5, 9641), "fuera, 1 en todo el farmeo es raro")
  expect_near(ES.FarmData.PerHour(zone), 39640, 1e-6, "zona: los raros suman")
  expect(not ES.FarmData.IsRare(zone, 1, 18083), "fuera, 2 en todo el farmeo ya no es raro (rare-once)")
  expect_near(ES.FarmData.RarePerHour(zone), 9375, 1e-6, "zona: cuánto es de raros")
end)

test("cada despojo apunta el precio de vendedor de lo que cae, para valorarlo en la web (farm-vendor-value)", function()
  local AMULET = 9641 -- (Lifeblood Amulet: en ZF cae, en la AH casi nunca está)
  ITEM_INFO[AMULET] = { name = "Lifeblood Amulet", sell = 18750, quality = 3 }
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 0 }
  local cur = Start()
  Loot({ { AMULET, 1 }, { SILK, 3 } })
  Wait(600)
  local a = Act(cur, TANARIS, "mobs")
  expect(a and a.sell, "el acto tiene precios de vendedor")
  if not (a and a.sell) then return end
  expect_eq(a.sell[AMULET], 18750, "el del amuleto")
  expect_eq(a.sell[SILK], nil, "lo que no se vende al vendedor, sin precio")
  Farm.Stop()
end)

test("una caja que se abre vale lo que trae de media, no su precio (container-contents-value)", function()
  local BOX = 999001
  ES.Data.Containers[BOX] = { m = 150, i = { [LINEN] = 2, [SILK] = 0.5 } }
  SetPrice(LINEN, 100)
  SetPrice(SILK, 1000)
  SetPrice(BOX, 5000) -- (aunque alguien la venda: cuenta lo de dentro)
  local v, source = Farm.ItemValue(BOX)
  expect_near(v, 150 + 2 * 95 + 0.5 * 950, 0.01, "dinero + cada objeto × su cantidad × su precio")
  expect_eq(source, "contents", "origen")
  local box = Farm.Contents(BOX)
  expect_eq(box.items[1].itemID, SILK, "lo que suele traer, de más a menos valor")
  expect_near(box.items[2].value, 190, 0.01, "valor de lo que trae")
  expect_eq(Farm.OtherSource(BOX), nil, "el clic derecho no cambia el precio de una caja")
  expect_eq(Farm.Contents(LINEN), nil, "lo que no se abre no tiene contenido")
  -- La de verdad: la Mithril Bound Trunk de la pesca de Azshara (1,5 s y Bolt of Mageweave...)
  local trunk = ES.Data.Containers[21228]
  expect_eq(trunk and trunk.m, 150, "Mithril Bound Trunk: dinero")
  expect(trunk and (trunk.i[4339] or 0) > 0.5, "Mithril Bound Trunk: Bolt of Mageweave")
  SetPrice(4339, 2000)
  expect(Farm.ItemValue(21228) > 1500, "la Mithril Bound Trunk ya no vale 0")
  ES.Data.Containers[BOX] = nil
  -- (QA 12-19) Las cajas de chatarra de robar bolsillos, por su contenido: los venenos sí; la Teebu's
  -- Blazing Longsword del 0,1 %, no como si saliera una de cada tres
  local heavy = ES.Data.Containers[16885]
  expect(heavy and (heavy.i[5173] or 0) > 0.5, "Heavy Junkbox: Deathweed")
  expect(heavy and heavy.i[1728] == nil, "Heavy Junkbox: sin la Teebu's")
  expect(ES.Data.Containers[16884], "Sturdy Junkbox")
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
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 0, 600) -- (farm-min-session) 10 min
  farm.sessions[2].char = "B-2"
  farm.sessions[3] = Fake(3, UNGORO, "mining", { [COPPER_ORE] = 1 }, 0, 600)
  local zones = Farm.Zones()
  expect_eq(#zones, 2, "filas")
  local row
  for _, z in ipairs(zones) do if z.mapID == TANARIS then row = z end end
  expect_eq(row.activity, "mining", "actividad")
  expect_eq(row.time, 1200, "tiempo de los dos")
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
    c.farms[i] = { mapID = TANARIS + i, activity = "mobs", weekly = true, players = 28, sessions = 61, hours = 74.5,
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
    -- (la primera vez, el panel se abre solo: el botón dice que lo oculta)
    expect_eq(page.panel:GetText(), "Ocultar panel", "botón")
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
  expect(FarmUI.PanelShown(), "la primera vez no se abre solo")
  page.panel:GetScript("OnClick")(page.panel)
  expect(not FarmUI.PanelShown(), "no cierra el panel")
  page.panel:GetScript("OnClick")(page.panel)
  expect(FarmUI.PanelShown(), "no abre el panel")
  -- Lo que se graba (desde el panel o Farm.lua) sale en Mis farmeos, no en Spots de farmeo
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Start()
  Wait(600) -- (farm-min-session) 10 min, para que salga en Mis farmeos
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
  expect(Card(TANARIS + 1 .. ":mobs") and not Card(TANARIS .. ":mining"), "en Spots de farmeo, solo los de la comunidad")
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect_eq(FarmUI.view.mode, "mine", "vista")
  expect(Card(TANARIS .. ":mining") and not Card(TANARIS + 1 .. ":mobs"), "en Mis farmeos, solo los tuyos")
  -- (se recuerda al cerrar y volver a abrir la pestaña)
  ES:SelectPage("home")
  OpenPage("farm")
  expect_eq(FarmUI.view.mode, "mine", "vista al volver")
  expect(Card(TANARIS .. ":mining"), "tu tarjeta al volver")
  page.dash.spots:GetScript("OnClick")(page.dash.spots)
  expect_eq(FarmUI.view.mode, "spots", "vuelta a los spots")
  expect(Card(TANARIS + 1 .. ":mobs"), "los de la comunidad")
end)

-- (farm-list-view, Bruno 12-21: «en pantalla solo caben 3») Modo lista: una fila de una línea por spot
local function ListRow(key)
  local page = ES:GetMainFrame().pages.farm
  for _, r in ipairs(page.dash and page.dash.rows or {}) do
    if r:IsShown() and r.spot and r.spot.key == key then return r end
  end
end

test("modo lista: una fila por spot en vez de tarjetas, se recuerda y el clic abre el detalle", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  Community(3)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 10 })
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  expect(not ES.db.farmView and Card(TANARIS + 1 .. ":mobs") and (dash.shownRows or 0) == 0, "de partida, las fichas")
  dash.views.list:GetScript("OnClick")(dash.views.list)
  expect_eq(ES.db.farmView, "list", "vista guardada")
  expect_eq(dash.shownRows, 3, "una fila por spot")
  expect(not Card(TANARIS + 1 .. ":mobs"), "sin tarjetas")
  local row = ListRow(TANARIS + 1 .. ":mobs")
  expect(row, "la fila del spot")
  expect_eq(rawget(row, "_height"), FarmUI.LIST_ROW_H, "una sola línea")
  expect(row.name:GetText():find("Tanaris", 1, true), "la zona: %s", row.name:GetText())
  expect(row.gold:GetText():find("/h", 1, true), "oro por hora: %s", row.gold:GetText())
  expect_eq(row.farms:GetText(), "61 farmeos", "cuántos farmeos")
  expect(row.tag:GetText():find("de la semana", 1, true), "la etiqueta: %s", row.tag:GetText())
  local ids = { [row.items[1].itemID or 0] = true, [row.items[2].itemID or 0] = true }
  expect(ids[LIGHT_LEATHER] and ids[8169], "lo que cae")
  expect(row.items[2]:IsShown() and not row.items[3]:IsShown(), "solo los que hay")
  -- (la lista entera cabe en el alto que se da a la página)
  local h = rawget(dash, "_height")
  expect_eq(h, FarmUI.BAR_H + 8 + 3 * (FarmUI.LIST_ROW_H + FarmUI.LIST_ROW_GAP) - FarmUI.LIST_ROW_GAP, "alto")
  -- Mis farmeos, también en lista
  dash.mine:GetScript("OnClick")(dash.mine)
  expect(ListRow(TANARIS .. ":mining") and dash.shownRows == 1, "tu farmeo, en una fila")
  expect_eq(ListRow(TANARIS .. ":mining").farms:GetText(), "1 farmeo", "tus sesiones")
  dash.spots:GetScript("OnClick")(dash.spots)
  -- (se recuerda al cerrar y volver)
  ES:SelectPage("home")
  OpenPage("farm")
  expect(ListRow(TANARIS + 1 .. ":mobs"), "lista al volver")
  -- Clic en la fila: su detalle
  row = ListRow(TANARIS + 2 .. ":mobs")
  row:GetScript("OnClick")(row)
  expect_eq(FarmUI.view.detail, TANARIS + 2 .. ":mobs", "detalle")
  FarmUI.CloseDetail()
  -- Fichas otra vez
  dash.views.grid:GetScript("OnClick")(dash.views.grid)
  expect(ES.db.farmView == nil and dash.shownRows == 0 and Card(TANARIS + 1 .. ":mobs"), "vuelta a las fichas")
  expect(not ListRow(TANARIS + 1 .. ":mobs"), "sin filas")
end)

-- (hide-farm-total-nonmembers, Bruno 12-14) El contador de la pestaña cuenta los spots que se ven,
-- nunca el total publicado: a quien no es miembro solo le llegan los de la semana
test("sin membresía, el contador de Spots de farmeo no enseña el total publicado", function()
  Community(3, { total = 57, member = false })
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect_eq(page.dash.spots.text:GetText(), "Spots de farmeo (3)", "los que llegan")
  for _, list in ipairs({ "grid", "list" }) do
    page.dash.views[list]:GetScript("OnClick")(page.dash.views[list])
    local text = AllText() .. " " .. tostring(page.status:GetText())
    expect(not text:find("57", 1, true), "%s: el total publicado se ve en la pestaña", list)
  end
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

-- (farm-app-note-clickable) Sin la app, «disponibles con la app» de la línea de estado se pulsa y
-- abre la ventana con el enlace de la app; con la app (o en Mis farmeos) no se pulsa
test("sin la app, el aviso de la línea de estado se pulsa y da el enlace de la app", function()
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.status:GetText():find("disponibles con la app", 1, true), "el aviso de la app")
  local hit = expect(page.statusHit, "el aviso no se puede pulsar")
  expect(hit:IsShown(), "el aviso no se puede pulsar")
  hit:GetScript("OnEnter")(hit)
  hit:GetScript("OnLeave")(hit)
  hit:GetScript("OnClick")(hit)
  local d = CraftersJournalReportDialog
  d:GetScript("OnShow")(d)
  expect_eq(d.kind, "app", "la ventana")
  expect_eq(d.box:GetText(), ES.APP_URL, "no da el enlace de la app")
  d:Hide()
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect(not hit:IsShown(), "se pulsa en Mis farmeos, sin el aviso")
end)

test("con la app, la línea de estado no se pulsa", function()
  Community(3, { total = 3 }) -- (con todos: si faltan, se pulsa para la web, farm-more-on-web)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(not page.statusHit:IsShown(), "la línea de estado se pulsa con la app")
end)

-- (farm-dash-no-overlap, captura de Bruno 12-18) «My farms (5)» se montaba encima de «Top gold»: la fila de
-- arriba (las dos vistas, el orden, el nivel y los iconos de actividad) cabe sin solaparse, con hueco
test("la barra de Farmeo cabe sin solaparse: vistas, orden, nivel e iconos (farm-dash-no-overlap)", function()
  Community(3)
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  local function W(f) return rawget(f, "_width") or 0 end
  local icons = 0
  for _, b in ipairs(dash.filters) do icons = icons + W(b) end
  icons = icons + FarmUI.FILTER_GAP * (#dash.filters - 1)
  -- (farm-filters) la primera fila: las vistas y los iconos de actividad
  -- (farm-list-view) y entre ellos, los botones Lista/Fichas
  icons = icons + FarmUI.VIEW_GAP + W(dash.views[1]) + 6 + W(dash.views[2])
  local gap = ES.UI.LIST_WIDTH - icons - (W(dash.spots) + 4 + W(dash.mine))
  expect(gap >= 6, "«Mis farmeos» y los iconos se solapan (hueco %d px)", gap)
  -- La segunda fila: los desplegables y, a la izquierda, buscar con al menos SEARCH_MIN_W
  for _, mode in ipairs({ "spots", "mine" }) do
    local drops = W(dash.sort)
    if mode == "spots" then drops = drops + W(dash.level) + W(dash.class) + 2 * FarmUI.DROP_GAP end
    local room = ES.UI.LIST_WIDTH - drops - 10
    expect(room >= FarmUI.SEARCH_MIN_W, "%s: buscar se queda en %d px", mode, room)
  end
  -- Lo de los desplegables cabe en todos los idiomas (unos 6 px por letra, con la flecha y el icono)
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    local function T(k) return lang == "es" and k or ES.Locales[lang][k] end
    local function Fits(s, w, extra)
      local n = select(2, s:gsub("[^\128-\191]", ""))
      expect(n * 6 + 26 + (extra or 0) <= w, "%s: «%s» no cabe en %d px", lang, s, w)
    end
    Fits(T("Todas las clases"), FarmUI.CLASS_W)
    for _, k in ipairs({ "Guerrero", "Paladín", "Cazador", "Pícaro", "Sacerdote", "Chamán", "Mago", "Brujo", "Druida" }) do
      Fits(T(k), FarmUI.CLASS_W, 16) -- (con el icono)
    end
  end
  -- Y el texto de las vistas cabe en su botón en todos los idiomas (unos 6,5 px por letra, con «(99)»)
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    for _, key in ipairs({ "Spots de farmeo (%d)", "Mis farmeos (%d)" }) do
      local s = string.format(lang == "es" and key or ES.Locales[lang][key], 99)
      local n = select(2, s:gsub("[^\128-\191]", ""))
      expect(n * 6.5 <= FarmUI.MODE_W - 8, "%s: «%s» no cabe en %d px", lang, s, FarmUI.MODE_W)
    end
  end
end)

-- (farm-more-on-web, Bruno 12-18) Con solo los de la semana parecía roto: el aviso dice que hay muchos
-- más en la web y se pulsa para el enlace de /farms. Sin el número, sin membresía, y solo si faltan
test("con solo los de la semana, «hay muchos más en la web» se pulsa y da el enlace de /farms (farm-more-on-web)", function()
  Community(3)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  local text = page.status:GetText()
  expect(text:find("Estos son los spots de la semana. Hay muchos más en la web.", 1, true), "el aviso: %s", text)
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  expect(not plain:find("%d") and not plain:lower():find("miembro", 1, true) and not text:lower():find("membres", 1, true),
    "con número o membresía: %s", plain)
  local hit = page.statusHit
  expect(hit:IsShown() and hit.kind == "farms", "el aviso no se pulsa")
  ResetTooltip()
  hit:GetScript("OnEnter")(hit)
  expect(table.concat(TOOLTIP, "\n"):find("verlos en la web", 1, true), "tooltip:\n%s", table.concat(TOOLTIP, "\n"))
  hit:GetScript("OnLeave")(hit)
  hit:GetScript("OnClick")(hit)
  local d = CraftersJournalReportDialog
  d:GetScript("OnShow")(d)
  expect_eq(d.box:GetText(), "https://crafterjournalforever.com/farms", "el enlace")
  expect(not d.hide:IsShown(), "con «No volver a mostrar»")
  for _, fs in ipairs({ d.title, d.text, d.label }) do
    local s = fs:GetText() or ""
    expect(not s:lower():find("membres", 1, true) and not s:find("Discord", 1, true), "texto de la ventana: %s", s)
  end
  d:Hide()
  -- Con todos (miembro), ni aviso ni enlace
  Community(3, { total = 3 })
  ES:RenderFarm()
  expect(not page.status:GetText():find("muchos más", 1, true) and not hit:IsShown(), "con todos sale el aviso")
  for _, k in ipairs({ "Estos son los spots de la semana. Hay muchos más en la web.", "Clic: el enlace para verlos en la web.",
      "En la web están todos los spots, con lo que rinden y lo que cae. Copia el enlace y ábrelo en tu navegador." }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
end)

test("la línea de estado: los avisos de la comunidad; sin ellos, los precios", function()
  Community(3)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.status:GetText():find("Estos son los spots de la semana. Hay muchos más en la web.", 1, true), "los que faltan: %s", page.status:GetText())
  expect(not page.status:GetText():find("47", 1, true), "sin el número de los que faltan: %s", page.status:GetText())
  Community(3, { total = 3 })
  ES:RenderFarm()
  expect(page.status:GetText():find("Con los precios de tu último escaneo.", 1, true), "sin avisos: %s", page.status:GetText())
  ES.db.scans[ES:RealmKey()] = nil
  ES:RenderFarm()
  expect(page.status:GetText():find("Sin escaneo de la AH", 1, true), "sin escaneo: %s", page.status:GetText())
  Community(3, { generated = NOW - 10 * 86400 })
  ES:RenderFarm()
  expect(page.status:GetText():find("Datos de hace 10 días.", 1, true) and page.status:GetText():find("Hay muchos más", 1, true),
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
    local want = mode == "spots" and "Estos son los spots de la semana. Hay muchos más en la web." or "Con los precios de tu último escaneo."
    expect(page.status:GetText():find(want, 1, true), "%s: sigue la línea de aviso: %s", mode, page.status:GetText())
    local text = AllText()
    for _, word in ipairs(no) do expect(not text:find(word, 1, true), "%s: sigue «%s»", mode, word) end
  end
end)

test("tarjeta de tus farmeos: como la de la comunidad, oro por hora, «N farmeos» y la hilera (farm-mine-like-spots)", function()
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
  -- (como la de la comunidad: «N farmeos», sin sesiones · tiempo ni valor del botín; y baja)
  expect_eq(card.farms:GetText(), "1 farmeo", "cuántos farmeos")
  expect_eq(card.source:GetText(), "", "sesiones y tiempo")
  expect_eq(card.valueLabel:GetText(), "", "etiqueta del valor")
  expect_eq(card.valueText:GetText(), "", "valor del botín")
  expect_eq(rawget(card, "_height"), FarmUI.CARD_H_SPOTS, "la tarjeta tuya no es la baja")
  expect(card.items[1]:IsShown() and card.items[2]:IsShown() and not card.items[3]:IsShown(), "la hilera: dos objetos")
  expect_eq(card.items[1].itemID, COPPER_ORE, "primer objeto")
  ResetTooltip()
  card.items[1]:GetScript("OnEnter")(card.items[1])
  expect(table.concat(TOOLTIP, "\n"):find("20.0/h", 1, true), "tooltip del objeto:\n%s", table.concat(TOOLTIP, "\n"))
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local tip = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "Tu oro por hora", "Lo que cae por hora:", "Copper Ore", "Monedas recogidas", "Clic: ver el detalle." }) do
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

test("Mis farmeos: el detalle es como el de un spot: media, mejor, visor de tus runs y «Borrar» con confirmación (farm-mine-like-spots)", function()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 10 }
  ES.db.scans[ES:RealmKey()].items[COPPER_ORE] = nil
  local farm = Farm.DB()
  -- (de 45 min o más: las dos pueden ser «el mejor», elevate-farm-ui)
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 20 }, 0, 3600)
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 18 }, 0, 2700)
  farm.sessions[3] = Fake(3, UNGORO, "mining", { [COPPER_ORE] = 4 }, 0, 600)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  local key = TANARIS .. ":mining"
  local card = Card(key)
  card:GetScript("OnClick")(card)
  expect_eq(FarmUI.view.detail, key, "detalle abierto")
  local d = page.detail
  -- Las casillas y el visor, como un spot de la comunidad; sin la lista de sesiones repetida
  local text = DetailText()
  expect(text:find("Media de 2 farmeos", 1, true), "la media de tus dos runs de Tanaris:\n%s", text)
  expect(text:find("Mejor farmeo", 1, true), "el mejor farmeo")
  expect(not text:find("Sesiones en Tanaris", 1, true), "sigue la lista de sesiones")
  -- (Bruno 12-16) «Lo que cae» siempre a la vista y, debajo, tus runs una a una
  expect(d.runBar:IsShown() and d.lootPanel:IsShown() and d.runBox:IsShown(), "«Lo que cae» y, debajo, el visor")
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 2", "las dos de Tanaris, no la de Un'Goro")
  expect(d.runBest:IsShown(), "el primero por oro es el mejor")
  expect(d.runInfo:GetText():find("Nv 60", 1, true), "nivel: %s", d.runInfo:GetText())
  -- (la mejor: 18 en 45 min = 24/h > 20 en 1 h = 20/h)
  expect(d.runInfo:GetText():find(ES.Money(240), 1, true), "oro por hora de la mejor: %s", d.runInfo:GetText())
  expect(d.runRows[1]:IsShown() and d.runRows[1].cols[2]:GetText() == "18", "su botín: 18 de cobre")
  d.runNext:GetScript("OnClick")(d.runNext)
  expect_eq(d.runTitle:GetText(), "Farmeo 2 de 2", "la flecha pasa a la otra")
  expect_eq(d.runRows[1].cols[2]:GetText(), "20", "la otra: 20 de cobre")
  -- Borrar: el primer clic pide confirmar y no borra
  expect(d.runDelete:IsShown(), "sin «Borrar»")
  expect_eq(d.runDelete:GetText(), "Borrar", "botón")
  d.runDelete:GetScript("OnClick")(d.runDelete)
  expect_eq(#farm.sessions, 3, "borrada sin confirmar")
  expect_eq(d.runDelete:GetText(), "¿Seguro? Pulsa otra vez", "pide confirmar")
  -- (pasar a otra run quita la confirmación)
  d.runPrev:GetScript("OnClick")(d.runPrev)
  expect_eq(d.runDelete:GetText(), "Borrar", "la confirmación sigue en otra run")
  d.runNext:GetScript("OnClick")(d.runNext)
  d.runDelete:GetScript("OnClick")(d.runDelete)
  d.runDelete:GetScript("OnClick")(d.runDelete)
  expect_eq(#farm.sessions, 2, "no se borró")
  expect_eq(farm.sessions[1].id, "fake2", "borró la que se veía (la 1, la de 20 de cobre)")
  expect_eq(FarmUI.view.detail, key, "sigue en el detalle")
  -- (queda una: sin flechas ni orden)
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 1", "queda una")
  expect(not d.runPrev:IsShown() and not d.runNext:IsShown() and not d.sortGold:IsShown(), "con una sola, sin flechas ni orden")
  expect(d.runDelete:IsShown(), "«Borrar» de la única")
  -- (borrada la última: vuelve a las tarjetas)
  d.runDelete:GetScript("OnClick")(d.runDelete)
  d.runDelete:GetScript("OnClick")(d.runDelete)
  expect_eq(FarmUI.view.detail, nil, "sin sesiones, el spot ya no está")
  expect(page.dash:IsShown(), "las tarjetas")
end)

test("tus runs: una sesión que pasa dos veces por la zona cuenta un farmeo; sin nivel, sin «Nv» (farm-mine-like-spots)", function()
  local farm = Farm.DB()
  local s = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 2 }, 0, 600)
  s.level = 0
  s.segs[2] = { mapID = UNGORO, zone = "U", time = 300, acts = { mining = { money = 0, items = { [COPPER_ORE] = 1 } } } }
  s.segs[3] = { mapID = TANARIS, zone = "Z", time = 600, acts = { mining = { money = 5, items = { [COPPER_ORE] = 3 } } } }
  farm.sessions[1] = s
  farm.sessions[2] = Fake(2, TANARIS, "mining", { [COPPER_ORE] = 1 }, 0, 30) -- (menos de un minuto: fuera)
  local row
  for _, r in ipairs(Farm.Zones()) do if r.mapID == TANARIS then row = r end end
  -- (farm-min-session) la de 30 s ya no cuenta ni en la tarjeta: queda la de los tres tramos, una vez
  expect_eq(row.sessions, 1, "una por sesión, no por tramo; la corta, fuera")
  local runs = Farm.SpotRuns(TANARIS, "mining")
  expect_eq(#runs.samples, 1, "la de 30 s no es una run")
  local r = runs.samples[1]
  expect_eq(r.seconds, 1200, "los dos tramos de Tanaris")
  expect_eq(r.money, 5, "dinero")
  expect_eq(r.items[1].count, 5, "objetos de los dos tramos")
  expect_eq(r.sessionID, "fake1", "la sesión")
  local rows = ES.FarmData.Runs(runs).rows
  expect_eq(rows[1].sessionID, "fake1", "Runs pasa la sesión")
  expect(not rows[1].items[1].rare, "tus objetos no son raros (cuentan en su oro por hora, como en tu media)")
  expect(not FarmUI.RunInfo(rows[1]):find("Nv", 1, true), "«Nv 0»: %s", FarmUI.RunInfo(rows[1]))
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
  -- (elevate-farm-ui, la maqueta: zona y reloj arriba; el estado es el color del reloj)
  expect_eq(panel.state, "running", "estado")
  expect_eq(panel.status:GetText(), "", "sin línea de estado con sesión")
  expect_eq(panel.clock:GetText(), "0:40", "tiempo")
  -- (sin fichas ni líneas sueltas: la cifra grande y la lista; farm-panel-essentials)
  expect(panel.tiles == nil and panel.money == nil, "siguen las fichas o el dinero despojado")
  expect_eq(FarmUI.Summary().value, 200, "total farmeado: 5 × 20 + 100")
  expect(panel.sub == nil and panel.looted == nil and panel.items == nil, "siguen «Llevas», «Dinero despojado» u «objetos»")
  -- (desde el primer despojo, sin esperar al minuto: el primer minuto cuenta entero, 200 × 60;
  -- farm-panel-essentials, Bruno 12-18)
  expect(panel.gold:GetText():find(ES.Money(200 * 60), 1, true), "con 40 s, oro por hora: %s", panel.gold:GetText())
  expect_eq(panel.goldNote:GetText(), "", "sin «tras 1 min»")
  expect_eq(FarmUI.LiveRate(0, 40), nil, "sin nada aún, sin cifra")
  expect_eq(FarmUI.LiveRate(1, 5), 60, "un bicho a los 5 s: 60/h, no 720/h")
  expect_eq(FarmUI.LiveRate(3, 1800), 6, "pasado el minuto, el de verdad")
  expect_eq(#panel.lines, 2, "filas: el lino y el dinero suelto")
  local line = panel.lines[1]
  expect_eq(line.itemID, LINEN, "objeto de la fila")
  expect_eq(line.count, "x5", "cantidad")
  expect(line.value:find(" v", 1, true), "a precio de vendedor sin la v: %s", line.value)
  expect(panel.rows[1]:IsShown() and panel.rows[1].itemID == LINEN, "la fila no se ve")
  expect(panel.lines[2].itemID == nil and panel.lines[2].title == "Monedas recogidas" and panel.lines[2].value == ES.Money(100),
    "el dinero suelto, la última fila: %s %s", tostring(panel.lines[2].title), tostring(panel.lines[2].value))
  Wait(20)
  FarmUI.RenderPanel()
  expect(panel.gold:IsShown() and panel.gold:GetText():find(ES.Money(200 * 60), 1, true), "oro por hora con 60 s, en grande: %s", panel.gold:GetText())
  expect_eq(panel.goldNote:GetText(), "", "nota con 60 s")
  expect_eq(panel.start:GetText(), "Terminar", "con sesión, «Terminar»")
  -- (remove-farm-pause) sin botón de pausa: Terminar a la izquierda y «...» a su lado
  expect_eq(panel.pause, nil, "sigue el botón de pausa")
  expect_eq(rawget(panel.start, "_points")[1][1], "BOTTOMLEFT", "Terminar, el primero")
  expect_eq(rawget(panel.reset, "_points")[1][2], panel.start, "Reiniciar junto a Terminar")
  expect(panel.reset:IsEnabled(), "Reiniciar apagado con sesión")
  panel.start:GetScript("OnClick")(panel.start)
  expect_eq(Farm.State(), nil, "Parar")
  expect_eq(#ES.db.farm.sessions, 1, "guardada en A1 al parar")
  -- Sin sesión: sin la última (farm-panel-essentials), y los botones de la sesión apagados
  expect_eq(panel.status:GetText(), "", "sigue la última")
  -- (Bruno 12-16: título corto y sin reloj; el largo se cortaba y el reloj parecía de una sesión en marcha)
  expect_eq(panel.zone:GetText(), "Sin sesión", "el título sin sesión")
  expect_eq(panel.clock:GetText(), "", "reloj sin sesión")
  expect(not panel.reset:IsEnabled(), "Reiniciar encendido sin sesión")
  expect_eq(panel.empty:GetText(), "Pulsa Empezar y farmea.", "lista vacía")
  expect(not panel.gold:IsShown() and not panel.stats.kills.value:IsShown(), "sin sesión, sin la cifra grande")
end)

-- (promote-app-in-addon) Al parar una sesión guardada sin la app, el panel dice cómo
-- compartirla y abre la ventana de la descarga; se va al empezar otra, con «No volver a
-- mostrar» y con la app
test("el panel: tras parar sin la app, «Compártela: instala la app» abre la descarga", function()
  local savedPrices, savedCommunity = CraftersJournalPrices, CraftersJournalCommunity
  local ok, err = pcall(function()
    CraftersJournalPrices, CraftersJournalCommunity = nil, nil
    ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
    SetMapInfo(TANARIS, "Tanaris", 3, 1414)
    SetPlayerMap(TANARIS)
    FarmUI.ShowPanel()
    local panel = FarmUI.Panel()
    panel.start:GetScript("OnClick")(panel.start)
    expect(not panel.appNudge:IsShown(), "la línea de la app sale con la sesión en marcha")
    Loot({ { LINEN, 5 } })
    Wait(60)
    panel.start:GetScript("OnClick")(panel.start)
    expect_eq(#ES.db.farm.sessions, 1, "no se guardó")
    expect(panel.appNudge:IsShown(), "sin la app, tras parar no sale la línea de la app")
    expect_eq(panel.appNudge.text:GetText(), "Compártela: instala la app de Crafter's Journal", "texto")
    panel.appNudge:GetScript("OnEnter")(panel.appNudge)
    panel.appNudge:GetScript("OnLeave")(panel.appNudge)
    panel.appNudge:GetScript("OnClick")(panel.appNudge)
    local d = CraftersJournalReportDialog
    d:GetScript("OnShow")(d)
    expect_eq(d.box:GetText(), ES.APP_URL, "no abre la descarga de la app")
    d:Hide()
    -- Otra sesión: fuera; parada sin botín: no vuelve
    panel.start:GetScript("OnClick")(panel.start)
    expect(not panel.appNudge:IsShown(), "sigue con otra sesión en marcha")
    panel.start:GetScript("OnClick")(panel.start)
    expect(not panel.appNudge:IsShown(), "sale tras una sesión sin botín (no se guarda)")
    -- Con «No volver a mostrar», fuera al momento
    panel.start:GetScript("OnClick")(panel.start)
    Loot({ { LINEN, 1 } })
    panel.start:GetScript("OnClick")(panel.start)
    expect(panel.appNudge:IsShown(), "no sale tras la segunda sesión guardada")
    ES:SetAppPromoHidden(true)
    expect(not panel.appNudge:IsShown(), "sigue con «No volver a mostrar»")
    ES:SetAppPromoHidden(false)
    -- Con la app, nunca
    CraftersJournalCommunity = { v = 1 }
    FarmUI.RenderPanel()
    expect(not panel.appNudge:IsShown(), "sale con la app")
  end)
  CraftersJournalPrices, CraftersJournalCommunity = savedPrices, savedCommunity
  if not ok then error(err, 0) end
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

test("el panel: Reiniciar borra lo contado sin guardarlo y sigue en marcha", function()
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
  -- /cj farm con la barra lo despliega (farm-panel-essentials); otra vez, lo cierra
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(FarmUI.Panel():IsShown() and not FarmUI.Mini():IsShown(), "/cj farm no despliega la barra")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(not FarmUI.PanelShown(), "/cj farm no lo cierra")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  FarmUI.SetCollapsed(true)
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
-- Que el panel no se pierda (farm-panel-discoverable)
---------------------------------------------------------------------------
test("primera vez en la pestaña: el panel se abre solo con el aviso sobre Empezar; luego ya no", function()
  expect(not FarmUI.PanelShown(), "abierto al entrar al juego")
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(FarmUI.Panel() and FarmUI.Panel():IsShown(), "no se abre la primera vez")
  expect_eq(ES.db.farmPanel.seen, true, "no se guarda que ya lo vio")
  local tip = FarmUI.Tip()
  expect(tip and tip:IsShown(), "sin el aviso")
  expect(tip.text:GetText():find("Empezar", 1, true) and tip.text:GetText():find("oro por hora", 1, true), "texto: %s", tip.text:GetText())
  -- Se cierra y se vuelve a la pestaña: ni panel ni aviso
  FarmUI.HidePanel()
  page:Hide()
  page:GetScript("OnShow")(page)
  expect(not FarmUI.PanelShown(), "se vuelve a abrir solo")
  -- Tras recargar, tampoco
  Reload()
  OpenPage("farm")
  expect(not FarmUI.PanelShown(), "se abre solo tras recargar")
  -- Y quien ya lo había abierto con /cj farm, nunca
  ES.db.farmPanel = nil
  SlashCmdList.CRAFTERSJOURNAL("farm")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  ES:GetMainFrame().pages.farm:GetScript("OnShow")(ES:GetMainFrame().pages.farm)
  expect(not FarmUI.PanelShown(), "se abre solo tras abrirlo con /cj farm")
end)

test("botón de la pestaña: «¡A farmear!» con el panel oculto, «Ocultar panel» a la vista", function()
  ES.db.farmPanel = { seen = true }
  OpenPage("farm")
  local b = ES:GetMainFrame().pages.farm.panel
  expect_eq(b:GetText(), "¡A farmear!", "oculto")
  b:GetScript("OnClick")(b)
  expect_eq(b:GetText(), "Ocultar panel", "abierto con el botón")
  local panel = FarmUI.Panel()
  panel.CloseButton:GetScript("OnClick")(panel.CloseButton)
  expect_eq(b:GetText(), "¡A farmear!", "cerrado con la X")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect_eq(b:GetText(), "Ocultar panel", "abierto con /cj farm")
  panel.collapse:GetScript("OnClick")(panel.collapse)
  expect_eq(b:GetText(), "Ocultar panel", "plegado")
  -- (plegado, /cj farm lo despliega; otra vez, lo cierra: farm-panel-essentials)
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect_eq(b:GetText(), "Ocultar panel", "desplegado con /cj farm")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect_eq(b:GetText(), "¡A farmear!", "cerrado con /cj farm")
end)

test("aviso de la primera vez: se va con su X, con Empezar y al cerrar o plegar el panel", function()
  OpenPage("farm")
  local tip = FarmUI.Tip()
  tip.close:GetScript("OnClick")(tip.close)
  expect(not tip:IsShown(), "la X no lo cierra")
  FarmUI.ShowTip()
  local panel = FarmUI.Panel()
  panel.start:GetScript("OnClick")(panel.start)
  expect(Farm.Current(), "Empezar no empieza")
  expect(not tip:IsShown(), "Empezar no lo cierra")
  FarmUI.ShowTip()
  panel.collapse:GetScript("OnClick")(panel.collapse)
  FarmUI.SetCollapsed(false)
  expect(not tip:IsShown(), "sigue tras plegar")
  FarmUI.ShowTip()
  FarmUI.HidePanel()
  FarmUI.ShowPanel()
  expect(not tip:IsShown(), "sigue tras cerrar")
end)

test("«?» del panel: cómo funciona, una línea por botón, sin membresía ni pagos", function()
  FarmUI.ShowPanel()
  local help = FarmUI.Panel().help
  expect(help and help:IsShown(), "sin el botón «?»")
  for k in pairs(TOOLTIP) do TOOLTIP[k] = nil end
  help:GetScript("OnEnter")(help)
  local text = table.concat(TOOLTIP, "\n")
  for _, want in ipairs({ "Empezar", "Reiniciar", "Zonas", "la app las comparte" }) do
    expect(text:find(want, 1, true), "sin «%s»:\n%s", want, text)
  end
  expect(not text:find("Pausa", 1, true), "la ayuda aún habla de la pausa:\n%s", text)
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES:SetLanguage(lang)
    for _, line in ipairs(FarmUI.HelpLines()) do
      local low = line:lower()
      for _, bad in ipairs({ "membres", "member", "mitglied", "pago", "pay", "€" }) do
        expect(not low:find(bad, 1, true), "%s: habla de membresía o pagos: %s", lang, line)
      end
    end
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

test("comunidad: 3 de 50 enseña 3 con su oro por hora y «hay más», sin decir cuántos", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  Community(3)
  local lines = FarmUI.CommunityLines()
  expect_eq(CommunityRows(lines), 3, "farmeos")
  expect(Has(lines, "Estos son los spots de la semana. Hay muchos más en la web."), "los que faltan:\n%s", Titles(lines))
  -- El total de publicados no se enseña (hide-farm-total-nonmembers): ningún aviso lleva números
  for _, l in ipairs(lines) do
    if l.note then expect(not l.title:gsub("|c%x%x%x%x%x%x%x%x", ""):find("%d"), "aviso con número: %s", l.title) end
  end
  -- con uno solo, el mismo texto (sin número)
  Community(3, { total = 4 })
  expect(Has(FarmUI.CommunityLines(), "Estos son los spots de la semana. Hay muchos más en la web."), "uno más:\n%s", Titles(FarmUI.CommunityLines()))
  Community(3)
  lines = FarmUI.CommunityLines()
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
  expect(not Has(lines, "Estos son los spots de la semana. Hay muchos más en la web."), "aviso de los que faltan con todos")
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
  local src = io.open(ADDON_DIR .. "/CraftersJournal_Farming/FarmUI.lua"):read("*a")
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
  expect_eq(page.panel:GetText(), "Hide panel", "botón (la primera vez, el panel se abre solo)")
  FarmUI.HidePanel()
  expect_eq(page.panel:GetText(), "Let's farm!", "botón con el panel oculto")
  local text = AllText()
  -- (sin «Best spot» ni «This zone»: la franja de cifras ya no está, remove-farm-stats-strip)
  for _, want in ipairs({ "Farming spots (3)", "My farms (1)", "There are many more on the website.",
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
  for _, want in ipairs({ "Run 1 of 1", "What drops", "Average of 1 run", "Delete" }) do
    expect(text:find(want, 1, true), "falta en inglés: %s", want)
  end
  for _, es in ipairs({ "Minería", "Tiempo farmeado", "Farmeo 1 de", "Media de", "Borrar" }) do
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
  Community(1) -- (bichos en TANARIS + 1)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS + 1, "mining", { [COPPER_ORE] = 20 }, 0, 1800)
  farm.sessions[2] = Fake(2, UNGORO, "mining", { [COPPER_ORE] = 20 }, 0, 1800)
  local farms = ES.FarmData.ZoneFarms(TANARIS + 1)
  expect_eq(#farms, 2, "farmeos de la zona")
  expect_eq(farms[1].source, "community", "el que más rinde, primero")
  expect_eq(farms[1].activity, "mobs", "actividad")
  expect_eq(farms[1].items[1].itemID, LIGHT_LEATHER, "el objeto que más vale por hora, primero")
  expect_near(farms[1].items[1].value, 412, 0.01, "valor por hora del objeto")
  expect_eq(farms[2].source, "own", "el tuyo")
  expect_near(farms[2].items[1].perHour, 40, 0.01, "tus unidades por hora")
  expect_near(farms[2].perHour, 200, 0.01, "tu oro por hora")
  expect_eq(#ES.FarmData.ZoneFarms(9999), 0, "zona sin farmeos")
  expect_eq(#ES.FarmData.ZoneFarms(nil), 0, "sin mapa")
end)

test("el aviso de zona está apagado: al entrar en una zona de farmeo no dice nada (remove-farm-zone-notice)", function()
  -- (Bruno 12-17: «quita esta detección… lo haremos más adelante»)
  expect_eq(FarmUI.ZONE_NOTICE, false, "el interruptor")
  Community(1)
  SetMapInfo(TANARIS + 1, "Tanaris", 3, 1414)
  ClearChat()
  SetPlayerMap(TANARIS + 1)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 0, "avisa: " .. Chat())
  expect(FarmUI.ZoneNotice(), "el texto del aviso se ha perdido (se retomará)")
  SetPlayerMap(UNGORO)
end)

-- (los dos siguientes, con el interruptor encendido: lo que hará cuando se retome)
test("al entrar en una zona de farmeo lo dice en el chat, una vez por zona", function()
  FarmUI.ZONE_NOTICE = true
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
  expect(Chat():find("Bichos", 1, true), "la actividad: %s", Chat())
  SetPlayerMap(UNGORO)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  SetPlayerMap(TANARIS + 1)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 1, "al volver a la zona no repite")
  FarmUI.ZONE_NOTICE = false
end)

-- (simplify-addon-options, Bruno 18-12: el aviso ya no tiene opción; si vuelve, sale siempre)
test("el aviso de zona también con tus farmeos, sin la app; no en instancia", function()
  FarmUI.ZONE_NOTICE = true
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 20 }, 100, 1800)
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  SetPlayerMap(TANARIS)
  ClearChat()
  IN_INSTANCE = true
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect_eq(#PRINTS, 0, "en instancia")
  IN_INSTANCE = false
  ES.db.noFarmZoneNotice = true -- (lo guardado de la opción quitada ya no cuenta)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  ES.db.noFarmZoneNotice = nil
  expect_eq(#PRINTS, 1, "con tus farmeos")
  expect(Chat():find("Minería", 1, true), "la actividad: %s", Chat())
  FarmUI.ZONE_NOTICE = false
end)

test("la tarjeta de la zona en la que estás va primero, marcada «Estás aquí»", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  ITEM_INFO[8169] = { name = "Thick Hide", sell = 1 }
  ES.db.scans[ES:RealmKey()].items[LIGHT_LEATHER], ES.db.scans[ES:RealmKey()].items[8169] = nil, nil
  Community(2) -- (bichos en TANARIS + 1 y TANARIS + 2: rinden igual)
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
  expect(Card(TANARIS + 2 .. ":mobs").hereTag:GetText():find("Estás aquí", 1, true), "la marca de tu zona")
  expect_eq(Card(TANARIS + 1 .. ":mobs").hereTag:GetText(), "", "la otra no lleva la marca")
  SetPlayerMap(UNGORO)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  expect(not AllText():find("Estás aquí", 1, true), "tras salir de la zona sigue la marca")
end)

---------------------------------------------------------------------------
-- El orden de las tarjetas: más oro por hora o lo más reciente (farm-sort-spots, Bruno 12-17)
---------------------------------------------------------------------------
test("orden de los spots: por oro por hora (tu zona delante) o por el farmeo más reciente; un solo selector", function()
  ITEM_INFO[LIGHT_LEATHER] = { name = "Light Leather", sell = 10 }
  local c = Community(3)
  -- (el 1 da más oro y es el más viejo; el 3, el que menos y el más reciente; el 2, sin muestras)
  c.farms[1].moneyPerHour, c.farms[2].moneyPerHour, c.farms[3].moneyPerHour = 9000, 5000, 1000
  -- (farm-median-latest-scan: la portada es la mediana de sus farmeos, que dan lo mismo que el spot)
  local function Sample(day, mph) return { day = day, level = 60, seconds = 3600, moneyPerHour = mph, items = {} } end
  c.farms[1].samples = { Sample(NOW - 30 * 86400, 900000), Sample(NOW - 20 * 86400, 900000) }
  c.farms[3].samples = { Sample(NOW - 86400, 1000) }
  SetPlayerMap(TANARIS)
  local function Keys(list)
    local t = {}
    for i, sp in ipairs(list) do t[i] = sp.mapID - TANARIS end
    return table.concat(t, ",")
  end
  expect_eq(Keys(ES.FarmData.Spots({ source = "community" })), "1,2,3", "por oro por hora")
  expect_eq(Keys(ES.FarmData.Spots({ source = "community", sort = "recent" })), "3,1,2", "por fecha: el más reciente primero, sin fecha al final")
  expect_eq(ES.FarmData.Spots({ source = "community", sort = "recent" })[2].recent, NOW - 20 * 86400, "la fecha del spot es la de su farmeo más reciente")
  -- Por oro, tu zona va delante; por fecha manda la fecha
  SetPlayerMap(TANARIS + 2)
  expect_eq(Keys(ES.FarmData.Spots({ source = "community" })), "2,1,3", "tu zona delante")
  expect_eq(Keys(ES.FarmData.Spots({ source = "community", sort = "recent" })), "3,1,2", "por fecha, sin adelantar tu zona")
  SetPlayerMap(TANARIS)
  -- El selector: un botón con el orden de ahora y un menú de dos
  ES.FarmUI.SetSort(nil)
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  expect_eq(dash.sort.text:GetText(), "Más oro", "por defecto")
  expect(not dash.sortMenu:IsShown(), "menú abierto")
  dash.sort:GetScript("OnClick")(dash.sort)
  expect(dash.sortMenu:IsShown() and #dash.sortMenu.options == 2, "el menú, con dos órdenes")
  dash.sortMenu.options[2]:GetScript("OnClick")(dash.sortMenu.options[2])
  expect(not dash.sortMenu:IsShown(), "elegir cierra el menú")
  expect_eq(ES.FarmUI.Sort(), "recent", "orden elegido")
  expect_eq(dash.sort.text:GetText(), "Recientes", "el botón dice el orden")
  -- (farm-filters) el orden, el último de la segunda fila, y el de nivel a su izquierda
  expect_eq(rawget(dash.sort, "_points")[1][2], dash, "el orden, pegado a la derecha")
  expect_eq(rawget(dash.level, "_points")[1][2], dash.sort, "el nivel, junto al orden")
  for _, k in ipairs({ "Más oro", "Recientes", "Primero el que más oro da por hora, o el farmeo más reciente." }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
  ES.FarmUI.SetSort(nil)
  expect_eq(dash.sort.text:GetText(), "Más oro", "de vuelta")
end)

test("orden por fecha en Mis farmeos: tu sesión más reciente primero, y el selector sin hueco", function()
  ITEM_INFO[COPPER_ORE] = { name = "Copper Ore", sell = 5 }
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 90 }, 0, 1800)
  farm.sessions[2] = Fake(2, UNGORO, "mining", { [COPPER_ORE] = 10 }, 0, 1800)
  farm.sessions[1].ended, farm.sessions[2].ended = NOW - 5 * 86400, NOW - 3600
  local gold = ES.FarmData.Spots({ source = "own" })
  local recent = ES.FarmData.Spots({ source = "own", sort = "recent" })
  expect_eq(recent[1].mapID, UNGORO, "la más reciente primero")
  expect(gold[1].mapID ~= recent[1].mapID or gold[1].here, "por oro manda el oro")
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  dash.mine:GetScript("OnClick")(dash.mine)
  expect(dash.sort:IsShown(), "sin selector en Mis farmeos")
  -- (farm-filters) sin Nivel ni Clase en Mis farmeos: buscar, pegado al orden, sin hueco
  expect(not dash.level:IsShown() and not dash.class:IsShown(), "sin nivel ni clase en Mis farmeos")
  expect_eq(rawget(dash.search, "_points")[2][2], dash.sort, "buscar, pegado al orden (sin selector de nivel)")
  dash.spots:GetScript("OnClick")(dash.spots)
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
  -- (farm-sort-spots: hay selector de orden, pero sin «menos gente»: solo oro por hora y recientes)
  expect_eq(#FarmUI.SORTS, 2, "órdenes")
  for _, b in ipairs(page.dash.sortMenu.options) do
    expect(b.sort == false or b.sort == "recent", "orden de más: %s", tostring(b.sort))
  end
  local card = Card(spot.key)
  expect_eq(card.meter, nil, "medidor de saturación")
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
  -- Llega a 60: sin etiqueta de nivel en la tarjeta (farm-card-badges); los niveles, en el detalle
  expect(not card.levelTag:IsShown(), "etiqueta de nivel en un spot que llega a 60")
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
  -- (el oro por hora del spot, en la casilla «Media de N farmeos», farm-detail-runs)
  expect(detail:find("Media de 61 farmeos", 1, true), "el detalle dice «Media de 61 farmeos»")
  expect(detail:find("Tus sesiones", 1, true), "lo tuyo sigue")
  all = all .. "\n" .. detail
  for _, no in ipairs({ "28 jugadores", "Jugadores", "Horas", "74 h", "75 h", "comunidad" }) do
    expect(not all:find(no, 1, true), "sigue «%s»:\n%s", no, all)
  end
end)

test("la regla de popular sigue en FarmData (el modelo del detalle), aunque ya no se enseña (farm-count-not-meter)", function()
  local FD = ES.FarmData
  -- La regla de popular: 3 sesiones y 2 horas, las dos (igual que isPopular de la web)
  expect(FD.Popular({ sessions = 3, hours = 2 }), "3 sesiones y 2 h: popular")
  expect(not FD.Popular({ sessions = 2, hours = 10 }), "2 sesiones: no")
  expect(not FD.Popular({ sessions = 4, hours = 0.5 }), "muchas sesiones cortas: no")
  expect(not FD.Popular({}), "sin datos: no")
  -- Las claves del medidor ya no están, en ningún idioma; las de la cuenta, en todos
  for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
    for _, old in ipairs({ "Nuevo", "Probado", "Popular", "Orientativo", "raro · orientativo", "Sus cifras son orientativas.",
      "Popular: %d muestras de este sitio.", "Media de %d muestras: el oro por hora y los raros son estables.",
      "Ya hay %d muestras y las cifras empiezan a cuadrar.", "Falta 1 muestra para Popular", "Faltan %d min para Popular",
      "Solo hay 1 muestra: es una primera idea de lo que da este sitio. Las cifras cambiarán cuando se suban más." }) do
      expect(not ES.Locales[lang][old], "sigue «%s» en %s", old, lang)
    end
    for _, key in ipairs({ "1 farmeo", "%d farmeos", "Sus cifras pueden cambiar mucho." }) do
      expect(ES.Locales[lang][key], "falta «%s» en %s", key, lang)
    end
  end
  local en = ES.Locales.en
  expect_eq(en["1 farmeo"] .. " / " .. string.format(en["%d farmeos"], 10), "1 farm run / 10 farm runs", "en inglés")
  for _, gone in ipairs({ "Meter", "MeterBar", "LevelName", "PopularityText", "PopularityHelp", "CARD_METER_W" }) do
    expect(FarmUI[gone] == nil, "sigue FarmUI.%s", gone)
  end
end)

test("«N farmeos» en la tarjeta, el tooltip y el detalle; sin barras ni Nuevo/Probado/Popular ni hueco (farm-count-not-meter)", function()
  Community(5)
  local farms = CraftersJournalCommunity.farms
  -- sesiones, horas, lo que dice
  local cases = { { 0, 0, "0 farmeos" }, { 1, 0.5, "1 farmeo" }, { 2, 3, "2 farmeos" }, { 3, 1.5, "3 farmeos" }, { 10, 20, "10 farmeos" } }
  for i, c in ipairs(cases) do farms[i].sessions, farms[i].hours = c[1], c[2] end
  OpenPage("farm")
  expect_eq(FarmUI.FarmCount({ sessions = 1 }), "1 farmeo", "singular")
  expect_eq(FarmUI.FarmCount({ sessions = 10 }), "10 farmeos", "plural")
  local seen = {}
  for i, c in ipairs(cases) do
    local card = Card(TANARIS + i .. ":mobs")
    expect_eq(card.farms:GetText(), c[3], "la tarjeta con " .. c[1] .. " sesiones")
    expect(card.bars == nil, "sigue card.bars")
    ResetTooltip()
    card:GetScript("OnEnter")(card)
    local tip = table.concat(TOOLTIP, "\n")
    expect(tip:find(c[3], 1, true), "«%s» en el tooltip:\n%s", c[3], tip)
    seen[#seen + 1] = card.farms:GetText() .. "\n" .. tip
  end
  -- La cuenta va en la línea de los raros (a su derecha) y la bandeja es toda de los objetos
  local card = Card(TANARIS + 5 .. ":mobs")
  local right
  for _, p in ipairs(rawget(card.rare, "_points")) do if p[1] == "RIGHT" then right = p end end
  expect(right and right[2] == card.farms, "los raros no dejan sitio a la cuenta")
  local n, size = FarmUI.CARD_ITEMS, FarmUI.CARD_ITEM_SIZE
  local gap = FarmUI.CARD_W - FarmUI.CARD_PAD - (FarmUI.CardItemX(n + 1) + size)
  expect(gap >= 0 and gap < 1, "hueco vacío a la derecha de la bandeja: %.1f px", gap)
  -- El detalle, en las etiquetas de arriba
  card:GetScript("OnClick")(card)
  local tags = ES:GetMainFrame().pages.farm.detail.tags:GetText()
  expect(tags:find("10 farmeos", 1, true), "etiqueta del detalle: %s", tags)
  local all = table.concat(seen, "\n") .. "\n" .. AllText() .. "\n" .. tags
  for _, no in ipairs({ "WHITE8X8:5:4", "WHITE8X8:9:4", "WHITE8X8:13:4", "Nuevo", "Probado", "Popular", "Fiable", "Orientativo", "muestras y las cifras" }) do
    expect(not all:find(no, 1, true), "sigue «%s»:\n%s", no, all)
  end
end)

test("el tramo de nivel empieza en el tuyo y filtra por rango, como /farms?lvl= de la web (farm-level-range)", function()
  local FarmData = ES.FarmData
  -- Tramos: el de un nivel, y si el rango del spot lo toca; sin niveles, vale
  expect_eq(FarmData.BracketOf(1), 1, "1")
  expect_eq(FarmData.BracketOf(30), 3, "30")
  expect_eq(FarmData.BracketOf(31), 4, "31")
  expect_eq(FarmData.BracketOf(60), 6, "60")
  expect_eq(FarmData.BracketOf(nil), 6, "sin nivel: el máximo")
  expect(FarmData.InRange({ minLevel = 44, maxLevel = 60 }, 51, 60), "44-60 toca 51-60")
  expect(FarmData.InRange({ minLevel = 25, maxLevel = 32 }, 21, 30), "25-32 toca 21-30")
  expect(not FarmData.InRange({ minLevel = 44, maxLevel = 50 }, 51, 60), "44-50 no toca 51-60")
  expect(not FarmData.InRange({ minLevel = 10, maxLevel = 18 }, 21, 30), "10-18 no toca 21-30")
  expect(FarmData.InRange({}, 1, 10), "sin niveles")
  local realLevel = UnitLevel
  UnitLevel = function() return 27 end
  Community(4)
  local farms = CraftersJournalCommunity.farms
  farms[1].minLevel, farms[1].maxLevel = 22, 28
  farms[2].minLevel, farms[2].maxLevel = 44, 60
  farms[3].minLevel, farms[3].maxLevel = nil, nil
  farms[4].minLevel, farms[4].maxLevel = 12, 21
  FarmUI.view.bracket = nil
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  local sel = page.dash.level
  expect(sel:IsShown(), "el selector en Spots de farmeo")
  expect_eq(sel.text:GetText(), "Niveles 21-30", "empieza en tu tramo, sin escribir nada")
  expect(Card(TANARIS + 1 .. ":mobs"), "22-28")
  expect(not Card(TANARIS + 2 .. ":mobs"), "fuera 44-60")
  expect(Card(TANARIS + 3 .. ":mobs"), "el que no tiene niveles")
  expect(Card(TANARIS + 4 .. ":mobs"), "12-21 toca 21-30")
  -- El menú: todos y los 6 tramos
  sel:GetScript("OnClick")(sel)
  expect(page.dash.levelMenu:IsShown(), "abre el menú")
  local opts = page.dash.levelMenu.options
  expect_eq(#opts, 7, "todos + 6 tramos")
  expect_eq(opts[1].text:GetText(), "Todos los niveles", "el primero")
  expect_eq(opts[7].text:GetText(), "Niveles 51-60", "el último")
  opts[7]:GetScript("OnClick")(opts[7])
  expect(not page.dash.levelMenu:IsShown(), "se cierra al elegir")
  expect_eq(sel.text:GetText(), "Niveles 51-60", "51-60")
  expect(Card(TANARIS + 2 .. ":mobs") and not Card(TANARIS + 1 .. ":mobs"), "solo el de 44-60 y el sin niveles")
  opts[1]:GetScript("OnClick")(opts[1])
  expect(Card(TANARIS + 1 .. ":mobs") and Card(TANARIS + 2 .. ":mobs") and Card(TANARIS + 4 .. ":mobs"), "todos")
  -- Ninguno en el tramo: lo dice
  opts[2]:GetScript("OnClick")(opts[2])
  farms[3].minLevel, farms[3].maxLevel = 50, 60
  ES:RenderFarm()
  expect(page.dash.empty:IsShown(), "sin spots: el aviso")
  expect(page.dash.empty.text:GetText():find("niveles 1-10", 1, true), "aviso: %s", page.dash.empty.text:GetText())
  -- En Mis farmeos no está
  FarmUI.view.mode = "mine"
  ES:RenderFarm()
  expect(not sel:IsShown(), "sin selector en Mis farmeos")
  FarmUI.view.mode, FarmUI.view.bracket = "spots", nil
  UnitLevel = realLevel
  -- Todos los idiomas; las claves de la casilla, fuera
  for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
    for _, key in ipairs({ "Todos los niveles", "Nivel del spot", "El de quienes lo farmean. Empieza en el tuyo.",
      "Ningún spot de niveles %d-%d con estos filtros." }) do
      expect(ES.Locales[lang][key], "falta «%s» en %s", key, lang)
    end
    for _, old in ipairs({ "Tu nivel", "Solo mi nivel (%d)" }) do expect(not ES.Locales[lang][old], "sigue «%s» en %s", old, lang) end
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
  expect_eq(#community, 1, "solo los bichos de la comunidad")
  expect(community[1].community and not community[1].own, "sin lo tuyo")
  local own = ES.FarmData.Spots({ source = "own" })
  expect_eq(#own, 2, "tus bichos (los desollaste) y tu minería")
  expect(not own[1].community and not own[2].community, "sin lo de la comunidad")
  expect_eq(#FarmUI.Spots("spots"), 1, "la vista Spots de farmeo")
  expect_eq(#FarmUI.Spots("mine"), 2, "la vista Mis farmeos")
  -- (sin source, los dos juntos)
  local spots = ES.FarmData.Spots()
  expect_eq(#spots, 2, "bichos (comunidad y tuyo) y minería (tuyo)")
  local s = spots[1]
  expect_eq(s.key, TANARIS + 1 .. ":mobs", "el de la comunidad rinde más")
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
  expect(not Card(TANARIS + 1 .. ":mobs"), "las demás, escondidas")
  expect(AllText():find("Spots de farmeo (1)", 1, true), "el título cuenta los que se ven")
  -- (sin ninguno de esa actividad: el aviso)
  FarmUI.view.activity = "fishing"
  ES:RenderFarm()
  expect(page.dash.empty:IsShown() and AllText():find("Ningún spot de esta actividad", 1, true), "aviso de vacío")
end)

test("sin spots: el aviso de dónde salen; sin farmeos tuyos, grabar en el panel", function()
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  expect(page.dash.empty:IsShown(), "sin el aviso")
  expect(page.dash.empty.text:GetText():find("Aún no hay spots de farmeo publicados. Los tuyos están en Mis farmeos.", 1, true), "texto del aviso: %s", page.dash.empty.text:GetText())
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  expect(page.dash.empty:IsShown(), "sin el aviso en Mis farmeos")
  expect(page.dash.empty.text:GetText():find("Graba una sesión en el panel", 1, true), "texto del aviso: %s", page.dash.empty.text:GetText())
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
local TRUNK = 21228 -- Mithril Bound Trunk (de los bancos de restos)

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
  -- Bancos de pesca (map-every-farm): en Tanaris, restos flotantes (dan el baúl, 2 sitios) y
  -- un banco de peces que no da nada del spot (1 sitio). En Un'Goro, ninguno
  ES.Data.FishingPools = {
    names = { [180751] = "Floating Wreckage", [180184] = "School of Fish" },
    loot = { [180751] = { TRUNK } },
    zones = { [TANARIS] = { [180751] = { 0.3, 0.4, 0.35, 0.45 }, [180184] = { 0.7, 0.2 } } },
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
  -- (lo tuyo solo: tu media, en la casilla como la de un spot; farm-mine-like-spots)
  expect_eq(m.figures.perHour, m.figures.ownPerHour, "sin comunidad, tu media")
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
  local key = TANARIS + 1 .. ":mobs"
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
  local key = TANARIS + 1 .. ":mobs"
  Card(key):GetScript("OnClick")(Card(key))
  expect_eq(FarmUI.view.detail, key, "abierto")
  expect(page.detail:IsShown() and not page.dash:IsShown(), "el detalle en lugar de las tarjetas")
  expect(page.detail.title:GetText():find("Feralas", 1, true), "título: %s", page.detail.title:GetText())
  expect(page.detail.badges.week:IsShown() and page.detail.badges.week.text:GetText():find("de la semana", 1, true)
    and not page.detail.tags:GetText():find("comunidad", 1, true),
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
  for _, want in ipairs({ "Basilisco Cristaldermo", "Coordenadas: 40.0, 60.0", "Nivel 44-46", "10 despojos", "Suelta de lo que cae aquí:", "Linen Cloth" }) do
    expect(tip:find(want, 1, true), "falta en el tooltip «%s»:\n%s", want, tip)
  end
  -- (el marco del ratón usa el cursor: en los marcos simulados el mapa está en 100, 100,
  -- con escala 100)
  GetCursorPosition = function() return (100 + pin.px) * 100, (100 - pin.py) * 100 end
  ResetTooltip()
  d.hoverPin = nil
  d.hover:GetScript("OnEnter")(d.hover)
  d.hover:GetScript("OnUpdate")(d.hover, 1)
  expect(table.concat(TOOLTIP, "\n"):find("Basilisco Cristaldermo", 1, true), "tooltip desde el cursor")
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
  -- (farm-run-kill-map: su farmeo es de antes de guardar dónde matas, y lo dice)
  expect(d.mapNote:GetText():find("Puntos de aparición de los bichos", 1, true), "nota: %s", d.mapNote:GetText())
  -- La lista de bichos y la tabla de lo que cae
  expect(d.mobRows[1]:IsShown(), "la fila del basilisco")
  expect_eq(d.mobRows[1].cols[1]:GetText(), "Basilisco Cristaldermo", "su nombre")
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
  ES.Data.FarmSpawns[UNGORO].npc = { [9999888] = { "Devilsaur", 52, 54, { 0.5, 0.5 } } }
  -- (el Sand Skitterer también suelta lino: antes salía en el mapa aunque no lo mataras)
  ES.Data.FarmDrops[LINEN] = { npc = { BASILISK, 777 } }
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 10)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 7, [9999888] = 2 }
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mobs", { [LINEN] = 2 }, 4)
  Farm.DB().sessions[2].segs[1].acts.mobs.mobs = { [BASILISK] = 1, [9999999] = 3 }
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local m = d.model
  local names = {}
  for i, mob in ipairs(m.mobs) do names[i] = mob.name .. "=" .. mob.kills .. "/" .. #mob.points / 2 end
  expect_eq(table.concat(names, ","), "Basilisco Cristaldermo=8/1,#9999999=3/0,Devilsaur=2/0", "los despojados, del que más al que menos")
  expect_eq(d.pinsShown, 1, "solo el pin del basilisco (ni el Sand Skitterer ni el Dune Smasher)")
  for i = 1, d.pinsShown do expect_eq(d.pins[i].mob.id, BASILISK, "pin " .. i) end
  expect_eq(m.mobs[3].minLevel, 52, "el de otra zona, con sus niveles")
  expect(d.mapNote:GetText():find("Puntos de aparición de los bichos", 1, true), "con pines, la nota de farmeo antiguo: %s", d.mapNote:GetText())
  expect(d.mobRows[3]:IsShown() and d.mobRows[3].cols[1]:GetText() == "Devilsaur", "el de sin sitios, en la lista")
  ResetTooltip()
  d.mobRows[3]:GetScript("OnEnter")(d.mobRows[3])
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Sin datos de dónde sale en esta zona.", 1, true), "tooltip: %s", tip)
  expect(not tip:find("Suelta de lo que cae aquí:", 1, true), "no suelta nada de aquí: %s", tip)
  expect(d.mobTitle:GetText():find("Bichos que despojas (3)", 1, true), "título: %s", d.mobTitle:GetText())
  -- Sin ningún anillo (solo los que no tienen sitios): lo dice el mapa
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [9999888] = 2 }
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
  f.mobs = { { BASILISK, 30.5 }, { 777, 12 }, { 9999999, 4 }, { 0, 5 }, { 778, -1 }, "x", { "a", 1 } }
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
  expect_eq(table.concat(names, ","), "Basilisco Cristaldermo=30.5/1,Sand Skitterer=12/1,#9999999=4/0", "del que más al que menos")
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

test("detalle: tu recorrido en la zona, el de la sesión del farmeo elegido (farm-run-kill-map)", function()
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
  -- (farm-run-kill-map: el recorrido es el del farmeo del visor; el 1 es la más nueva, fake2)
  FarmUI.RunIndex(1)
  expect_eq(#d.model.paths, 1, "solo la sesión del farmeo elegido")
  expect_eq(d.linesShown, 1, "un trozo de línea")
  expect(d.lines[1]:IsShown(), "se ve")
  expect_near(d.lines[1].x1, 0.5 * 470, 0.01, "empieza donde la sesión 2")
  FarmUI.RunIndex(2)
  expect_eq(d.linesShown, 2, "la sesión 1: dos trozos")
  expect_near(d.lines[2].x2, 0.3 * 470, 0.01, "acaba donde la sesión 1")
  expect(not d.lines[3] or not d.lines[3]:IsShown(), "la de la sesión 2, escondida")
  -- Sin visor (spot sin farmeos tuyos de 1 min): todas las sesiones, la más nueva más clara
  local model = { mapID = TANARIS, paths = { { points = { 0, 0 } } } }
  expect_eq(FarmUI.ApplyRunKills(model), false, "sin visor no cambia nada")
  expect_eq(#model.paths, 1, "los recorridos, igual")
  -- Un spot sin recorridos: las líneas se esconden
  FarmUI.OpenDetail(UNGORO .. ":mining")
  expect_eq(d.linesShown, 1, "Un'Goro: la de la sesión 3")
  expect(not d.lines[2]:IsShown(), "las de Tanaris, escondidas")
  -- (de la comunidad, sin sesiones tuyas: ninguna)
  ES.db.farmPaths = nil
  FarmUI.OpenDetail(TANARIS .. ":mining")
  expect_eq(d.linesShown, 0, "sin recorridos guardados")
end)

test("detalle: cofres sin sitios, pesca sin bancos y spots sin datos, con su nota; % que no se sabe, «—»", function()
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "chests", { [SMALLFISH] = 6 }, 6)
  Farm.DB().sessions[2] = Looted(2, UNGORO, "mobs", { [LINEN] = 3 }, 0)
  FarmUI.OpenDetail(TANARIS .. ":chests")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.pinsShown, 0, "sin pines")
  expect(d.mapNote:GetText():find("Los cofres no tienen sitios fijos", 1, true), "nota: %s", d.mapNote:GetText())
  -- (pesca en una zona sin bancos en los datos: lo dice; map-every-farm)
  Farm.DB().sessions[3] = Looted(3, UNGORO, "fishing", { [SMALLFISH] = 6 }, 6)
  FarmUI.OpenDetail(UNGORO .. ":fishing")
  expect_eq(d.pinsShown, 0, "sin pines en la pesca de Un'Goro")
  expect(d.mapNote:GetText():find("Sin datos de bancos de pesca en esta zona.", 1, true), "nota: %s", d.mapNote:GetText())
  -- (una sesión de antes, sin las criaturas apuntadas: que grabe otra)
  FarmUI.OpenDetail(UNGORO .. ":mobs")
  expect_eq(d.pinsShown, 0, "sin pines en Un'Goro")
  expect(d.mapNote:GetText():find("Graba una sesión nueva para ver aquí los bichos que matas.", 1, true), "nota: %s", d.mapNote:GetText())
  expect(d.mobNote:IsShown() and d.mobNote:GetText():find("Graba una sesión nueva", 1, true), "la nota en la lista")
  -- (minería sin vetas que den lo que cae: sin datos)
  Farm.DB().sessions[4] = Looted(4, UNGORO, "mining", { [LINEN] = 3 }, 3)
  FarmUI.OpenDetail(UNGORO .. ":mining")
  expect(d.mapNote:GetText():find("Sin datos de dónde sale lo que cae aquí.", 1, true), "nota: %s", d.mapNote:GetText())
  FarmUI.OpenDetail(UNGORO .. ":mobs")
  expect(d.lootRows[1].cols[3]:GetText():find("—", 1, true), "%% que no se sabe: %s", d.lootRows[1].cols[3]:GetText())
  local loots
  for i, l in ipairs(d.figLabels) do if l:IsShown() and l:GetText() == "Despojos por hora" then loots = d.figValues[i]:GetText() end end
  -- (elevate-farm-ui: sin dato no hay fila; antes, «Despojos por hora —»)
  expect_eq(loots, nil, "despojos por hora sin despojos apuntados: sin fila")
end)

-- dungeon-npc-names (Bruno 12-19): en un farmeo de Maraudon las criaturas salían «#12201»
test("dungeon-npc-names: las criaturas de mazmorra tienen nombre, en inglés y en español", function()
  local lang = ES.lang
  ES.lang = "en"
  expect_eq(ES.FarmData.NpcName(12201), "Princess Theradras", "inglés, de QuestieDB")
  expect_eq(ES.FarmData.NpcName(13596), "Rotgrip", "inglés")
  local mobs = ES.FarmData.SpotMobs(-349, "mobs", {}, { [12201] = 1, [13601] = 2 })
  local names = {}
  for _, m in ipairs(mobs) do names[m.id] = m.name end
  expect_eq(names[12201], "Princess Theradras", "en el detalle del spot")
  expect_eq(names[13601], "Tinkerer Gizlock", "en el detalle del spot")
  ES.lang = "es"
  expect_eq(ES.FarmData.NpcName(12201), "Princesa Theradras", "español")
  expect_eq(ES.FarmData.NpcName(13596), "Escamapodrida", "español")
  expect_eq(ES.FarmData.NpcName(999999999), "#999999999", "sin nada, el número")
  ES.lang = lang
end)

-- map-every-farm: ningún spot con el mapa vacío
test("pesca: los bancos de la zona, los que dan lo que cae primero; en aguas abiertas, todos y la nota", function()
  Spawns()
  expect_eq(ES.FarmData.SpawnKind("fishing"), "pool", "la pesca mira bancos")
  local pools = ES.FarmData.SpotMobs(TANARIS, "fishing", { TRUNK, SMALLFISH })
  expect_eq(#pools, 2, "los dos bancos de Tanaris")
  expect_eq(pools[1].name, "Floating Wreckage", "el que da el baúl, primero")
  expect_eq(pools[1].items[1], TRUNK, "lo que da")
  expect_eq(#pools[1].points, 4, "sus dos sitios")
  expect_eq(#pools[2].items, 0, "el otro no da nada del spot")
  expect_eq(#ES.FarmData.SpotMobs(UNGORO, "fishing", { TRUNK }), 0, "Un'Goro, sin bancos")
  ES.Data.FishingPools = nil
  expect_eq(#ES.FarmData.SpotMobs(TANARIS, "fishing", { TRUNK }), 0, "sin el archivo, nada")
  -- El detalle: pines de los bancos, título y, en aguas abiertas, la nota en la «i»
  MapArt()
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "fishing", { [TRUNK] = 6 }, 6)
  Farm.DB().sessions[2] = Looted(2, TANARIS, "fishing", { [SMALLFISH] = 6 }, 6)
  FarmUI.OpenDetail(TANARIS .. ":fishing")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.pinsShown, 3, "un pin por sitio de cada banco")
  expect(d.mobTitle:GetText():find("Bancos de pesca (2)", 1, true), "título: %s", d.mobTitle:GetText())
  expect_eq(d.mobRows[1].cols[1]:GetText(), "Floating Wreckage", "el banco del baúl, primero")
  expect(not d.mapInfo:IsShown(), "con un banco que da lo que cae, sin nota")
  FarmUI.CloseDetail()
end)

test("pesca en aguas abiertas: se ven los bancos de la zona y lo dice", function()
  MapArt()
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "fishing", { [SMALLFISH] = 6 }, 6)
  FarmUI.OpenDetail(TANARIS .. ":fishing")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.pinsShown, 3, "los bancos de la zona")
  expect(d.mapInfo:IsShown(), "la «i» con la nota")
  expect(d.model.listNote:find("zona de pesca", 1, true), "nota: %s", tostring(d.model.listNote))
  -- (con el agua de pesca aproximada de la zona: la primera fila, con sus sitios)
  ES.Data.FishingPools.water = { [TANARIS] = { 0.9, 0.5, 0.9, 0.6 } }
  FarmUI.OpenDetail(TANARIS .. ":fishing")
  expect_eq(d.pinsShown, 5, "el agua y los bancos")
  expect_eq(d.mobRows[1].cols[1]:GetText(), "Zona de pesca", "el agua, primero")
  -- (si un banco da lo que cae, sin agua aproximada)
  expect_eq(#ES.FarmData.SpotMobs(TANARIS, "fishing", { TRUNK }), 2, "solo los bancos")
  FarmUI.CloseDetail()
end)

test("nodos del mismo nombre en una sola fila, con todos sus sitios (Blindweed de Classic y de Forever)", function()
  ES.Data.FarmDrops = { [8839] = { obj = { 142143, 657400 } } }
  ES.Data.FarmSpawns = { [1435] = { obj = {
    [142143] = { "Blindweed", 0, 0, { 0.1, 0.2, 0.3, 0.4 } },
    [657400] = { "Blindweed", 0, 0, { 0.5, 0.6 } },
  } } }
  local nodes = ES.FarmData.SpotMobs(1435, "herbalism", { 8839 })
  expect_eq(#nodes, 1, "una fila")
  expect_eq(#nodes[1].points, 6, "los tres sitios")
  expect_eq(#nodes[1].items, 1, "el objeto, una vez")
end)

test("las tarjetas llevan puntos de dónde se farmea (bichos, vetas y pesca), como mucho CARD_DOTS", function()
  MapArt()
  Prices()
  Spawns()
  local farm = Farm.DB()
  farm.sessions[1] = Looted(1, TANARIS, "fishing", { [TRUNK] = 6 }, 6)
  farm.sessions[2] = Looted(2, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  FarmUI.view.mode = "mine"
  OpenPage("farm")
  expect_eq(Card(TANARIS .. ":fishing").dotsShown, 3, "los sitios de los bancos")
  expect_eq(Card(TANARIS .. ":mining").dotsShown, 2, "los de la veta")
  expect(Card(TANARIS .. ":fishing").dots[1]:IsShown(), "se ven")
  -- (muchos sitios: repartidos, no más de CARD_DOTS)
  local many = {}
  for i = 1, 300 do many[#many + 1], many[#many + 2] = (i % 100) / 100, 0.5 end
  ES.Data.FishingPools.zones[TANARIS][180751] = many
  expect_eq(#FarmUI.CardDots(FarmUI.OwnSpot(TANARIS .. ":fishing")) / 2, FarmUI.CARD_DOTS, "repartidos")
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
  for _, want in ipairs({ "Back", "Average of 61 runs", "Your gold per hour", "Levels", "Loots per hour",
      "What drops", "Item", "Value/h", "Veins and herbs (1)", "Sessions in Tanaris" }) do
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
-- Farmeo en lo publicado (encendido desde la 0.79.0) y el interruptor del desarrollador
-- (/cj farmeo on | off, DevTools.lua), para probar el addon con Farmeo apagado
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

-- (release-0-79-0) Lo publicado lleva Farmeo para todos: aunque haya un devFarm = false
-- guardado (de la copia del desarrollador), está encendido y no hay interruptor
test("lo publicado (sin DevTools.lua), aunque haya devFarm = false: pestaña, página, fila en Pestañas y opción", function()
  Package()
  local db = Fixtures.State("full")
  db.devFarm = false
  Boot(db)
  expect(ES.FarmEnabled(), "Farmeo sale apagado en lo publicado")
  expect(ES.Tabs.Info("farm"), "Farmeo no está en ES.Tabs")
  expect(HasKey(ES.Tabs.Order(), "farm"), "Farmeo no está en el orden")
  local main = OpenMain()
  expect(main.pages.farm, "sin página de Farmeo")
  local tabbed = false
  for _, tab in ipairs(main.tabs) do tabbed = tabbed or tab.key == "farm" end
  expect(tabbed, "sin pestaña de Farmeo")
  ES:OpenOptions("tabs")
  RunTimers()
  local row = false
  for _, r in ipairs(ES:OptionsWindow().pages.tabs.rows) do row = row or (r:IsShown() and r.key == "farm") end
  expect(row, "sin fila de Farmeo en Pestañas")
  local option = false
  for _, cb in ipairs(ES:OptionsWindow().checks) do option = option or cb.option.key == "noFarmZoneNotice" end
  expect(not option, "sigue la opción del aviso de zona (quitada: simplify-addon-options)")
end, { boot = false })

test("lo publicado: /cj farm abre el panel y la sesión graba; /cj farmeo off no existe", function()
  Package()
  Boot("scan")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(FarmUI.PanelShown(), "/cj farm no abre el panel")
  FarmUI.HidePanel()
  expect(Farm.Start(), "no empieza una sesión")
  expect(Farm.Listening(), "no escucha el botín")
  SlashCmdList.CRAFTERSJOURNAL("farmeo off")
  expect_eq(ES.db.devFarm, nil, "/cj farmeo off guarda algo en lo publicado")
  Reload()
  expect(ES.FarmEnabled(), "se apaga en lo publicado")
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
  f.hours, f.minLevel, f.maxLevel, f.lootsPerHour = 0.5, 60, 60, 0 -- la piel (2/h): 1 en todo el farmeo, rara (rare-once)
  -- (rare-jackpot) con 300 de dinero suelto, la piel (200/h) es más de la quinta parte del farmeo (910/h): rara
  f.moneyPerHour = 300
  f.items = { { LIGHT_LEATHER, 41 }, { 8169, 2 } }
  for k, v in pairs(extra or {}) do f[k] = v end
  return TANARIS + 1 .. ":mobs"
end

-- Bruno, 2026-12-19: los raros se marcan, pero SUMAN («no modificamos el valor de los farmeos»)
test("raros: lo que salió una sola vez se marca y va al final, pero suma en el oro por hora (rare-once)", function()
  Prices()
  local key = ShortFarm()
  local f = ES.FarmData.Read().farms[1]
  expect(ES.FarmData.IsRare(f, 2, 8169), "1 en todo el farmeo es raro")
  expect(not ES.FarmData.IsRare(f, 41, LIGHT_LEATHER), "20,5 no es raro")
  expect(not ES.FarmData.IsRare(f, 4, 8169), "justo 2 no es raro")
  expect(not ES.FarmData.IsRare({ hours = 1 }, 1.9, 8169, 100), "1,9/h en 1,0 h (2 redondeados a 0,1) no es raro")
  expect(not ES.FarmData.IsRare({ hours = 0 }, 0.1, 8169, 1), "sin horas no se sabe: no es raro")
  -- (rare-jackpot) con 1800 de dinero suelto, la piel (200 de 2410) no llega a la quinta parte: no es rara
  expect(not ES.FarmData.IsRare(f, 2, 8169, 41 * 10 + 1800 + 200), "barata para el farmeo: no es rara")
  -- cuero 41 × 10 + dinero 300 + la piel (2 × 100 = 200/h), marcada rara
  expect_near(ES.FarmData.PerHour(f), 41 * 10 + 300 + 200, 0.001, "oro por hora con la piel")
  expect_near(ES.FarmData.RarePerHour(f), 200, 0.001, "cuánto es de raros")
  local spot = ES.FarmData.Spot(key)
  expect_near(spot.perHour, 41 * 10 + 300 + 200, 0.001, "la tarjeta, con los raros")
  expect_near(spot.rarePerHour, 200, 0.001, "rarePerHour del spot")
  expect_eq(spot.items[#spot.items].itemID, 8169, "la piel, al final aunque valga más por unidad")
  expect(spot.items[#spot.items].rare and not spot.items[1].rare, "marcado como raro")
  local m = FarmUI.Detail(key)
  expect_near(m.figures.lootPerHour, 610, 0.001, "botín por hora con los raros")
  expect_near(m.figures.rarePerHour, 200, 0.001, "cuánto es de raros en el detalle")
  expect(DetailItem(m, 8169).rare, "fila rara")
  expect_near(DetailItem(m, 8169).share, 200 / (410 + 200 + 300), 0.0001, "parte del valor, con los raros")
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
  expect(text:find("En raros", 1, true), "falta la fila de raros")
  expect(text:find("· raro", 1, true) or text:find("raro", 1, true), "falta la marca raro")
  local d = ES:GetMainFrame().pages.farm.detail
  local lootsValue
  for i, l in ipairs(d.figLabels) do
    if l:IsShown() and l:GetText() == "Despojos por hora" then lootsValue = d.figValues[i]:GetText() end
  end
  -- (elevate-farm-ui: con 0 despojos por hora no hay fila)
  expect_eq(lootsValue, nil, "despojos por hora 0: sin fila")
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
  expect(not card.levelTag:IsShown() and card.source:GetText() == "", "nivel 60: ni etiqueta ni línea de niveles (farm-card-badges)")
  expect(card.farms:GetText():find("farmeo", 1, true), "cuántos farmeos, en la tarjeta: %s", card.farms:GetText())
  expect(spot.weekly and card.weekTag:GetText():find("de la semana", 1, true), "la tarjeta de un farmeo de la semana lleva «de la semana»")
  expect(card.weekBg:IsShown(), "el fondo de «de la semana»")
  local n, size = FarmUI.CARD_ITEMS, FarmUI.CARD_ITEM_SIZE
  expect(FarmUI.CardItemX(1) >= 6, "el primer objeto pegado al borde")
  -- (el hueco n + 1 es el del «+N»)
  expect(FarmUI.CardItemX(n + 1) + size <= FarmUI.CARD_W - FarmUI.CARD_PAD + 0.01, "el «+N» se sale: %.1f", FarmUI.CardItemX(n + 1) + size)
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

test("tarjeta: una sola insignia (Estás aquí > de la semana > Se busca) y «+N» en su hueco (elevate-farm-ui)", function()
  Prices()
  expect_eq(FarmUI.CardBadge({ here = true, weekly = true }), "here", "estás aquí gana")
  expect_eq(FarmUI.CardBadge({ weekly = true }), "week", "luego la semana")
  expect_eq(FarmUI.CardBadge({}), nil, "ninguna")
  local key = ShortFarm({ weekly = true, items = { { LIGHT_LEATHER, 41.2 }, { 8169, 3.14 }, { 2, 2 }, { 3, 12 }, { 4, 11 }, { 5, 10 }, { 6, 9 }, { 7, 8 } } })
  OpenPage("farm")
  local card = Card(key)
  expect_eq(card.badge, "week", "de la semana")
  expect(card.weekTag:GetText():find("de la semana", 1, true) and card.hereTag:GetText() == "" and not card.wantedTag:IsShown(), "solo «de la semana»")
  -- «+N», en un hueco como los de los objetos
  expect(card.moreBox:IsShown() and card.more:GetText() == "+2", "el hueco de «+2»")
  expect_eq(rawget(card.moreBox, "_width"), FarmUI.CARD_ITEM_SIZE, "del tamaño de un objeto")
  -- (Bruno 12-16: fuera «Ver ficha» al pasar el ratón)
  expect_eq(card.open, nil, "sigue «Ver ficha»")
  -- En tu zona: solo «Estás aquí» (la semana sigue en la ficha)
  SetPlayerMap(card.spot.mapID)
  ES:RenderFarm()
  card = Card(key)
  expect_eq(card.badge, "here", "estás aquí")
  expect(card.hereTag:GetText():find("Estás aquí", 1, true) and card.weekTag:GetText() == "", "solo «Estás aquí»: %s", card.weekTag:GetText())
  FarmUI.OpenDetail(key)
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d.badges.week:IsShown() and d.badges.here:IsShown(), "en la ficha, las dos")
  FarmUI.CloseDetail()
  SetPlayerMap(UNGORO)
end)

test("panel: Empezar/Terminar, Reiniciar y Zonas a la vista, sin menú «...» (restore-farm-panel-stats)", function()
  -- (Bruno 12-17: «no me gusta el botón de 3 puntos, que sea un desplegable con más botones»)
  FarmUI.ShowPanel()
  local p = FarmUI.Panel()
  expect_eq(p.menu, nil, "sigue el botón «...»")
  expect_eq(p.menuBox, nil, "sigue el menú")
  expect(rawget(p.reset, "_parent") == p and rawget(p.zones, "_parent") == p, "Reiniciar y Zonas no están en el panel")
  expect_eq(rawget(p.start, "_points")[1][1], "BOTTOMLEFT", "Empezar, el primero")
  expect_eq(rawget(p.reset, "_points")[1][2], p.start, "Reiniciar, a su lado")
  expect_eq(rawget(p.zones, "_points")[1][2], p.reset, "Zonas, al final")
  expect_eq(p.start:GetText(), "Empezar", "sin sesión")
  expect(not p.reset:IsEnabled(), "Reiniciar encendido sin sesión")
  Start()
  FarmUI.RenderPanel()
  expect_eq(p.start:GetText(), "Terminar", "con sesión, Empezar pasa a Terminar")
  p.reset:GetScript("OnClick")(p.reset)
  expect_eq(Farm.State(), "running", "Reiniciar deja la sesión en marcha desde cero")
  Farm.Stop()
  FarmUI.RenderPanel()
  FarmUI.HidePanel()
end)

test("panel: lo esencial, oro por hora y debajo bichos, objetos y total; el dinero suelto en la lista (farm-panel-essentials)", function()
  -- (Bruno 12-18: «los mobs que hemos matado, los ítems que hemos looteado, el dinero que hemos
  -- hecho y la proporción dinero-hora»; fuera «Llevas X · media del spot», «Dinero despojado» y
  -- «N objetos · X/h»)
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  Start()
  FarmUI.ShowPanel()
  local p = FarmUI.Panel()
  Wait(1800)
  Loot({ { LINEN, 4 } }, { money = 350 })
  FarmUI.RenderPanel()
  expect_eq(FarmUI.ZoneAverage, nil, "sigue la media del spot")
  expect(p.sub == nil and p.looted == nil and p.items == nil and p.kills == nil, "siguen las líneas de antes")
  -- Las tres cifras, con su nombre encima, entre el oro por hora y la barra
  local s = p.stats
  expect_eq(s.kills.label:GetText(), "Bichos", "nombre de los bichos")
  expect_eq(s.items.label:GetText(), "Objetos", "nombre de los objetos")
  expect_eq(s.total.label:GetText(), "Total", "nombre del total")
  expect_eq(s.kills.value:GetText(), "1 (2/h)", "un bicho en 30 min")
  expect_eq(s.items.value:GetText(), "4", "cuatro telas")
  expect_eq(s.total.value:GetText(), ES.Money(4 * 20 + 350), "lo que llevas")
  local goldY = rawget(p.gold, "_points")[1][5]
  local statY = rawget(s.kills.label, "_points")[1][5]
  local barY = rawget(p.progressText, "_points")[1][5]
  expect(goldY > statY and statY > barY, "orden: oro %s, cifras %s, barra %s", goldY, statY, barY)
  for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
    for _, k in ipairs({ "Bichos", "Objetos", "Total" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
  -- Desde 1 de oro, sin el cobre (para que quepa)
  expect_eq(FarmUI.PanelStats({ value = 17549, items = {}, kills = 0, seconds = 30 }).total, ES.Money(17500), "sin cobre")
  expect_eq(FarmUI.PanelStats({ value = 0, items = {}, kills = 0, seconds = 30 }).kills, "0", "sin bichos, 0")
  -- El dinero suelto, la última fila de la lista
  local last = p.lines[#p.lines]
  expect(last.title == "Monedas recogidas" and last.value == ES.Money(350), "última fila: %s %s", tostring(last.title), tostring(last.value))
  Farm.Stop()
  FarmUI.RenderPanel()
  expect(not s.kills.value:IsShown() and not s.total.label:IsShown(), "las cifras se ven sin sesión")
  -- Sin dinero suelto, sin su fila
  Start()
  Wait(10)
  Loot({ { LINEN, 1 } })
  FarmUI.RenderPanel()
  expect_eq(#p.lines, 1, "sin dinero, solo el lino")
  Farm.Stop()
  FarmUI.HidePanel()
end)
test("ficha: «Precio» de cada objeto en «Lo que cae», el mismo que la web (farm-unit-price)", function()
  Prices()
  local key = ShortFarm()
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.lootHead[1].cols[6]:GetText():find("Precio", 1, true) ~= nil, true, "cabecera «Precio»")
  local row = d.lootRows[1]
  expect(row:IsShown() and row.cols[6]:IsShown(), "la columna se ve")
  expect_eq(row.cols[6]:GetText(), ES.Money(math.floor(ES.Farm.ItemValue(row.itemID) + 0.5)), "lo que vale una")
  FarmUI.CloseDetail()
end)

test("tarjeta: «X en raros, ya sumado» al lado del oro por hora (farm-cards-like-web)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  expect(spot.rarePerHour and spot.rarePerHour > 0, "el spot tiene raros")
  local card = Card(spot.key)
  expect(card.rare:GetText():find(ES.Money(math.floor(spot.rarePerHour + 0.5)), 1, true), "lo de los raros: %s", card.rare:GetText())
  expect(card.rare:GetText():find("en raros, ya sumado", 1, true), "«en raros, ya sumado»: %s", card.rare:GetText())
  ShortFarm({ items = { { LIGHT_LEATHER, 41 } } })
  ES:RenderFarm()
  expect_eq(Card(FarmUI.Spots()[1].key).rare:GetText(), "", "sin raros, nada")
end)

test("tarjeta con estructura: nivel en etiqueta solo si no llega a 60, medidor en la bandeja (farm-card-badges)", function()
  expect_eq(FarmUI.CardLevel({ minLevel = 50, maxLevel = 55 }), "Nv 50-55", "rango")
  expect_eq(FarmUI.CardLevel({ minLevel = 52, maxLevel = 52 }), "Nv 52", "un nivel")
  expect_eq(FarmUI.CardLevel({ minLevel = 54, maxLevel = 60 }), nil, "llega a 60")
  expect_eq(FarmUI.CardLevel({ minLevel = 60, maxLevel = 60 }), nil, "60")
  expect_eq(FarmUI.CardLevel({ minLevel = 0, maxLevel = 0 }), nil, "sin nivel")
  expect_eq(FarmUI.CardLevel(nil), nil, "lo tuyo")
  Prices()
  ShortFarm({ minLevel = 50, maxLevel = 55 })
  FarmUI.view.bracket = 0
  OpenPage("farm")
  local card = Card(FarmUI.Spots()[1].key)
  expect(card.levelTag:IsShown(), "sin etiqueta en un spot de 50-55")
  expect_eq(card.levelTag.text:GetText(), "Nv 50-55", "la etiqueta")
  expect_eq(card.source:GetText(), "", "los niveles no se repiten en el cuerpo")
  local z = rawget(card.zone, "_points")
  local right
  for _, p in ipairs(z) do if p[1] == "RIGHT" then right = p end end
  expect(right and right[2] == card.levelTag, "la zona no deja sitio a la etiqueta")
  expect(card.tray and card.farms:GetText():find("farmeo", 1, true), "la bandeja y cuántos farmeos")
  expect(not AllText():find("Nivel 50", 1, true) and not AllText():find("Niveles 50", 1, true), "el nivel en texto suelto")
  FarmUI.view.bracket = nil
end)

test("tarjeta de la comunidad sin hueco vacío entre los raros y la bandeja (captura de Bruno, farm-card-badges)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local card = Card(FarmUI.Spots()[1].key)
  expect_eq(rawget(card, "_height"), FarmUI.CARD_H_SPOTS, "la tarjeta de la comunidad no es la baja")
  expect(FarmUI.CARD_H_SPOTS < FarmUI.CARD_H, "la baja no es más baja: %s", tostring(FarmUI.CARD_H_SPOTS))
  -- Lo de arriba (margen + mapa + oro + raros) y la bandeja (objetos + márgenes) llenan la tarjeta
  local top = 4 + 108 + 9 + 18 + 4 + 12
  local tray = FarmUI.CARD_ITEM_SIZE + 18 + 1
  local gap = FarmUI.CARD_H_SPOTS - top - tray
  expect(gap >= 2 and gap <= 10, "hueco entre los raros y la bandeja: %d px", gap)
  -- Las tuyas, también bajas (farm-mine-like-spots: ya no llevan sesiones ni valor)
  expect_eq(FarmUI.CardHeight({ { community = {} }, {} }), FarmUI.CARD_H_SPOTS, "con una tuya")
  expect_eq(FarmUI.CardHeight({ { community = {} } }), FarmUI.CARD_H_SPOTS, "solo de la comunidad")
end)

test("el detalle lleva las mismas etiquetas que su tarjeta, con el mismo dibujo, no texto suelto (farm-detail-like-card)", function()
  Prices()
  ShortFarm({ minLevel = 50, maxLevel = 55, also = { "skinning" } })
  FarmUI.view.bracket = 0
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  expect(spot.weekly, "el spot de prueba no es de la semana")
  local card = Card(spot.key)
  card:GetScript("OnClick")(card)
  local d = ES:GetMainFrame().pages.farm.detail
  local week, level = d.badges.week, d.badges.level
  -- «de la semana»: la pastilla dorada (degradado o dorado liso, marco oscuro, brillo) con el texto oscuro de la tarjeta
  expect(week:IsShown() and week.text:GetText() == card.weekTag:GetText(), "pastilla de la semana: %s / %s",
    tostring(week.text:GetText()), tostring(card.weekTag:GetText()))
  expect(week.shine and week.edge and week.bg, "la pastilla sin marco o brillo")
  -- El nivel, igual que en la tarjeta
  expect(level:IsShown() and level.text:GetText() == card.levelTag.text:GetText(), "nivel: %s", tostring(level.text:GetText()))
  expect_eq(level.kind, card.levelTag.kind, "el mismo dibujo de nivel")
  expect(not d.badges.wanted:IsShown(), "«Se busca» con «de la semana» (en la tarjeta gana la semana)")
  -- Iconos de las dos actividades en cuadros; el título es solo la zona, sin repetir las actividades
  -- (farm-run-totals, Bruno 12-15): sus nombres van en el tooltip de los iconos
  expect(d.actIcons[1].bg:IsShown() and d.actIcons[2].icon:IsShown() and not d.actIcons[3].bg:IsShown(), "dos iconos en sus cuadros")
  expect_eq(d.title:GetText(), d.model.zone, "título: solo la zona")
  for _, name in ipairs({ FarmUI.ActivityName(spot.activity), FarmUI.ActivityName("skinning") }) do
    expect(not d.title:GetText():find(name, 1, true), "el título repite «%s»: %s", name, d.title:GetText())
  end
  ResetTooltip()
  d.actHit:GetScript("OnEnter")(d.actHit)
  expect(table.concat(TOOLTIP, "\n"):find(FarmUI.ActivitiesName(spot), 1, true), "tooltip de los iconos:\n%s", table.concat(TOOLTIP, "\n"))
  local hit = rawget(d.actHit, "_points")[1]
  expect(hit[1] == "TOPLEFT" and hit[2] == d.actIcons[1].bg, "la zona del tooltip, sobre los iconos")
  -- Las etiquetas en fila detrás del título y «N farmeos» al final, en gris; nada de «de la semana» en texto
  expect_eq(rawget(week, "_points")[1][2], d.title, "la pastilla, detrás del título")
  expect_eq(rawget(level, "_points")[1][2], week, "el nivel, detrás de la pastilla")
  expect(d.tags:GetText():find("farmeo", 1, true) and not d.tags:GetText():find("de la semana", 1, true), "texto: %s", d.tags:GetText())
  FarmUI.CloseDetail()
  FarmUI.view.bracket = nil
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

-- (farm-card-text-fit, captura de Bruno 12-21: «Skinning + Chests + Mobs · Draconic M…» y
-- «Dungeon · Pickpocketing + Chests + M…») La línea de las actividades no se corta
test("tarjeta: la línea de las actividades no se corta, quita lo que ya se ve en otro sitio", function()
  local function Upto(n) return function(text) return #text <= n end end
  local spot = { mapID = -230, activity = "pickpocket", also = { "mobs", "skinning" }, groupName = "Dark Iron" }
  local full = FarmUI.ActivitiesName(spot)
  expect_eq(FarmUI.CardActText(spot, Upto(999)), full, "si cabe, entera")
  local acts = "Robar + Bichos + Desuello"
  expect_eq(FarmUI.CardActText(spot, Upto(#full - 1)), "Mazmorra" .. ES.SEP .. acts, "primero, sin el farmeo padre")
  expect_eq(FarmUI.CardActText(spot, Upto(#acts)), acts, "luego, sin «Mazmorra»")
  expect_eq(FarmUI.CardActText(spot, Upto(#acts - 1)), "Robar + Bichos +1", "luego, «+N»")
  expect_eq(FarmUI.CardActText(spot, Upto(3)), "Robar +2", "como mucho, la primera y «+N»")
  -- En la tarjeta y en la fila de la lista, con el ancho de verdad (~6 px por letra)
  Prices()
  ShortFarm({ also = { "skinning", "pickpocket" }, group = "mastiff", groupName = "Draconic Mastiff Pack Leader" })
  OpenPage("farm")
  local key = FarmUI.Spots()[1].key
  local function Measure(fs)
    fs.GetUnboundedStringWidth = function(self)
      local t = (self:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      return select(2, t:gsub("[^\128-\191]", "")) * 6
    end
  end
  Measure(Card(key).act)
  ES:RenderFarm()
  local act = Card(key).act
  expect(FarmUI.TextWidth(act) <= FarmUI.CARD_W - 8 - 13, "la tarjeta corta «%s»", act:GetText())
  expect_eq(act:GetText(), "Bichos + Desuello + Robar", "sin el farmeo padre")
  ES.db.farmView = "list"
  ES:RenderFarm()
  local row = ES:GetMainFrame().pages.farm.dash.rows[1]
  Measure(row.name)
  ES:RenderFarm()
  local room = ES.UI.LIST_WIDTH - FarmUI.LIST_NAME_X - FarmUI.LIST_NAME_RIGHT
  expect(FarmUI.TextWidth(row.name) <= room, "la fila corta «%s» (%d px de %d)", row.name:GetText(), FarmUI.TextWidth(row.name), room)
  expect(not row.name:GetText():find("Mastiff", 1, true), "el farmeo padre no cabe: la zona sola (%s)", row.name:GetText())
end)

-- (stretch-main-window) Con la ventana ensanchada, más tarjetas por fila, y el detalle, a todo el ancho
test("ventana ensanchada: más tarjetas por fila, centradas, y las tablas del detalle hasta el borde", function()
  Prices()
  ShortFarm({})
  OpenPage("farm")
  local main = ES:GetMainFrame()
  local page = main.pages.farm
  ES.db.farmView = nil
  ES:RenderFarm()
  local w = page.dash.window
  expect_eq(w.cols, 3, "tarjetas por fila con el ancho normal")
  expect_eq(w.left, 0, "pegadas a la izquierda")
  local W = ES.UI.LIST_WIDTH
  for extra = 0, 900, 50 do
    main.GetWidth = function() return 840 + extra end
    ES:RenderFarm()
    w = page.dash.window
    local used = w.cols * FarmUI.CARD_W + (w.cols - 1) * w.gapX
    expect(w.left >= 0 and w.left + used <= W + extra + 0.01, "se salen con %d más: %s + %s", extra, w.left, used)
    expect(w.gapX >= 10 and w.gapX <= 28, "hueco de %s entre tarjetas con %d más", w.gapX, extra)
  end
  expect_eq(w.cols, 6, "tarjetas por fila con 900 más")
  FarmUI.OpenDetail(FarmUI.Spots()[1].key)
  expect_eq(page.detail.lootPanel.width, W + 900, "la tabla del detalle")
  expect_eq(rawget(page.content, "_width"), W + 900, "el contenido")
end)

-- (farm-list-icons-only, Bruno 12-23: «ya salen los iconos… es redundante») En la fila, la zona sin el
-- texto de las actividades; sus iconos, todos; y en gris, el farmeo padre si cabe
test("modo lista: sin el texto de las actividades, con todos sus iconos", function()
  Prices()
  ShortFarm({ also = { "skinning", "pickpocket" }, group = "satyr", groupName = "Satyr" })
  OpenPage("farm")
  ES.db.farmView = "list"
  ES:RenderFarm()
  local spot = FarmUI.Spots()[1]
  local row = ES:GetMainFrame().pages.farm.dash.rows[1]
  local name = row.name:GetText()
  for _, a in ipairs({ "mobs", "skinning", "pickpocket" }) do
    expect(not name:find(FarmUI.ActivityName(a), 1, true), "la fila repite «%s»: %s", FarmUI.ActivityName(a), name)
  end
  expect(name:find("|cff9d9d9d" .. ES.SEP .. "Satyr", 1, true), "el farmeo padre, en gris: %s", name)
  for i = 1, 3 do expect(row.actIcons[i]:IsShown(), "icono %d", i) end
  expect(not row.actIcons[4]:IsShown(), "solo tres iconos")
  ResetTooltip()
  row:GetScript("OnEnter")(row)
  expect(table.concat(TOOLTIP, "\n"):find(FarmUI.ActivitiesName(spot), 1, true), "sus nombres, en el tooltip:\n%s", table.concat(TOOLTIP, "\n"))
end)

test("actividades combinadas: A3 `also` da varios iconos y «Bichos + Desuello» (farm-cards-like-web)", function()
  Prices()
  ShortFarm({ also = { "mobs", "skinning", "bailar", 5, "mobs", "pickpocket" } })
  local f = ES.FarmData.Read().farms[1]
  expect_eq(table.concat(f.also, ","), "skinning,pickpocket", "solo las conocidas, sin la propia ni repetidas")
  OpenPage("farm")
  local spot = FarmUI.Spots()[1]
  expect_eq(table.concat(spot.also, ","), "skinning,pickpocket", "el spot")
  local card = Card(spot.key)
  for i = 1, 3 do expect(card.actIcons[i].icon:IsShown(), "icono %d", i) end
  expect(not card.actIcons[4].icon:IsShown(), "solo tres iconos")
  expect_eq(card.act:GetText(), "Bichos + Desuello + Robar", "los nombres")
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  expect(table.concat(TOOLTIP, "\n"):find("Bichos + Desuello + Robar", 1, true), "el tooltip:\n%s", table.concat(TOOLTIP, "\n"))
  -- Sin `also` (o roto), un icono
  ShortFarm({ also = "skinning" })
  ES:RenderFarm()
  local one = Card(FarmUI.Spots()[1].key)
  expect(one.actIcons[1].icon:IsShown() and not one.actIcons[2].icon:IsShown(), "un icono sin also")
  expect_eq(one.act:GetText(), "Bichos", "una actividad")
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
  -- (en la columna de la derecha la cabecera es «%»; «Por despojo» lo explica su tooltip, farm-detail-fill)
  expect(head.cols[3]:IsShown() and head.cols[3]:GetText():find("%", 1, true), "la columna con datos")
  ResetTooltip()
  head.tooltip(head)
  expect(table.concat(TOOLTIP, "\n"):find("Por despojo", 1, true), "el tooltip explica «Por despojo» con datos")
  FarmUI.CloseDetail()
end)

test("detalle: los raros dicen solo «raro» (farm-confidence-levels), con «~» (farm-loot-table-honest)", function()
  Prices()
  Spawns()
  local key = ShortFarm()
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local rare, normal
  for _, row in ipairs(d.lootRows) do
    if row:IsShown() then
      if row.cols[1]:GetText():find("raro", 1, true) then rare = row else normal = row end
    end
  end
  expect(rare, "falta la fila rara con «raro»")
  expect(not rare.cols[1]:GetText():find("orientativo", 1, true), "sigue «orientativo»: %s", rare.cols[1]:GetText())
  expect(rare.cols[1]:GetText():find(ES.SEP .. "raro|r", 1, true), "la etiqueta es «raro»: %s", rare.cols[1]:GetText())
  -- (farm-qa-fixes 8) sin «~»: los raros ya van marcados
  expect(not rare.cols[2]:GetText():find("~", 1, true), "por hora del raro con «~»: %s", rare.cols[2]:GetText())
  expect(not rare.cols[4]:GetText():find("~", 1, true), "valor del raro con «~»: %s", rare.cols[4]:GetText())
  expect(normal and not normal.cols[2]:GetText():find("~", 1, true), "la fila normal lleva «~»")
  expect(not DetailText():find("~", 1, true), "En raros con «~»")
  -- La ayuda de la cabecera: sin «orientativas»
  local head = d.lootHead[1]
  ResetTooltip()
  head.tooltip(head)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Sus cifras pueden cambiar mucho.", 1, true) and not tip:find("orientativ", 1, true), "ayuda de raros:\n%s", tip)
  FarmUI.CloseDetail()
end)

test("tarjeta: «de la semana» es una pastilla dorada solo con texto, sin estrella; sin semana, nada (Bruno 12-14)", function()
  Prices()
  ShortFarm()
  OpenPage("farm")
  local card = Card(FarmUI.Spots()[1].key)
  expect(card.weekTag:GetText():find("de la semana", 1, true), "el texto")
  for _, k in ipairs({ "weekEdge", "weekBg", "weekShine" }) do
    expect(card[k] and card[k]:IsShown(), "falta o no se ve %s", k)
  end
  expect(not card.weekStar and not card.weekStarBg, "la estrella con el círculo negro ya no está")
  ShortFarm({ weekly = false })
  ES:RenderFarm()
  local plain = Card(FarmUI.Spots()[1].key)
  expect_eq(plain.weekTag:GetText(), "", "sin semana, sin texto")
  for _, k in ipairs({ "weekEdge", "weekBg", "weekShine" }) do
    expect(not plain[k]:IsShown(), "se ve %s sin ser de la semana", k)
  end
end)

test("panel parado: sin «Última: X, Y/h»; /cj farm lo abre desplegado y /cj help lo dice (farm-panel-essentials)", function()
  -- (Bruno 12-18: «lo del last, que no sé de dónde sale… quitemos lo del last del panel»)
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mobs", {}, 38639, 1043)
  FarmUI.ShowPanel()
  FarmUI.RenderPanel()
  local p = FarmUI.Panel()
  expect_eq(p.zone:GetText(), "Sin sesión", "título")
  expect_eq(p.status:GetText(), "", "sigue la última sesión")
  -- Plegado en la barra: /cj farm lo despliega; otra vez, lo cierra
  FarmUI.SetCollapsed(true)
  expect(not p:IsShown() and FarmUI.Mini():IsShown(), "no se plegó")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(p:IsShown() and not FarmUI.Mini():IsShown(), "/cj farm no lo despliega")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(not FarmUI.PanelShown(), "/cj farm otra vez no lo cierra")
  SlashCmdList.CRAFTERSJOURNAL("farm")
  expect(p:IsShown(), "/cj farm no lo vuelve a abrir desplegado")
  FarmUI.HidePanel()
  -- /cj help: los comandos, con /cj farm
  local n = #PRINTS
  SlashCmdList.CRAFTERSJOURNAL("help")
  local said = table.concat(PRINTS, "\n", n + 1)
  expect(said:find("/cj farm", 1, true) and said:find("/cj scan", 1, true), "la ayuda: %s", said)
  for _, k in ipairs({ "Comandos:", "abre o cierra la ventana del addon", "abre el panel de la sesión de farmeo",
      "escanea la Casa de Subastas (con ella abierta)", "cancela el escaneo en curso", "abre las opciones",
      "enseña u oculta el botón del minimapa" }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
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

test("muestras: se leen de A3; las rotas se saltan; como mucho 30, con todos sus objetos (farm-addon-data-as-is)", function()
  Prices()
  local many = {}
  for i = 1, 40 do
    many[i] = RawSample(i, 100, 1)
    if i == 1 then
      many[i].items = {}
      for k = 1, 50 do many[i].items[k] = { 1000 + k, k, k * 3 } end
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
  expect_eq(#f.samples[1].items, 50, "todos los objetos, sin tope")
  expect_eq(f.samples[1].items[2].count, 6, "con la cantidad de la sesión")
  expect_eq(f.samples[2].day, many[7].day, "las rotas (2 a 6) se saltan")
  expect_eq(#f.samples[2].items, 1, "solo el objeto con forma")
  expect_eq(f.samples[2].items[1].itemID, 8169, "el bueno")
  expect_eq(f.samples[2].items[1].count, nil, "sin cantidad en A3 (app de antes): nil")
  expect_eq(f.samples[2].money, nil, "sin money: nil")
  -- La cantidad y el dinero total, con forma o nada (farm-run-totals)
  WithSamples({ RawSample(1, 100, 1, { money = 250, items = { { 8169, 2, 4 }, { 8170, 1, 0 }, { 4304, 1, 2.5 } } }),
    RawSample(2, 100, 1, { money = -1 }) })
  local g = ES.FarmData.Read().farms[1]
  expect_eq(g.samples[1].money, 250, "money")
  expect_eq(g.samples[1].items[1].count, 4, "cantidad")
  expect(g.samples[1].items[2].count == nil and g.samples[1].items[3].count == nil, "cantidades sin forma: nil")
  expect_eq(#g.samples[1].items, 3, "los objetos siguen")
  expect_eq(g.samples[2].money, nil, "money negativo: nil")
  -- Sin samples, o que no son una tabla: ninguna, sin error
  WithSamples(nil)
  expect_eq(#ES.FarmData.Read().farms[1].samples, 0, "sin el campo")
  WithSamples("muchas")
  expect_eq(#ES.FarmData.Read().farms[1].samples, 0, "de otro tipo")
end)

test("farmeos: oro por hora con tus precios, raros incluidos; por oro o por fecha; el mejor; lo normal (farm-detail-runs)", function()
  Prices()
  -- (cuero: 10 de vendedor; SILK, 0,01/h en 74,5 h = 0,7 veces: 1, rare-once, pero 10/h de un spot de 2000/h no llega a la
  -- quinta parte: rare-jackpot, no es rara)
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 1000 }
  ES.db.scans[ES:RealmKey()].items[SILK] = nil
  local farm = WithSamples({
    RawSample(1, 1000, 20, { items = { { LIGHT_LEATHER, 20 }, { SILK, 2 }, { LINEN, 50 } } }), -- 1000 + 200 + 2000 + 250 (los raros suman, Bruno 12-19)
    RawSample(2, 500, 10),   -- 600
    RawSample(3, 2000, 0),   -- 2000 (sin cuero: el objeto no tiene forma y se salta)
    RawSample(4, 800, 30),   -- 1100
    RawSample(5, 50000, 0),  -- 50000: se sale de lo normal
  })
  farm.items[#farm.items + 1] = { SILK, 0.01 }
  local f = ES.FarmData.Read().farms[1]
  local s = ES.FarmData.Runs(f)
  expect_eq(s.total, 5, "todas")
  expect_eq(#s.rows, 5, "todas en el visor, sin páginas")
  expect_eq(s.order, "gold", "por oro por hora, por defecto")
  local got = {}
  for i, r in ipairs(s.rows) do got[i] = r.perHour end
  expect_eq(table.concat(got, ","), "50000,3450,2000,1100,600", "de más a menos (con la seda y el lino)")
  expect_eq(s.best, 50000, "el mejor: el mayor oro por hora")
  expect(s.rows[1].best, "marcado el mejor")
  for i = 2, 5 do expect(not s.rows[i].best, "solo uno es el mejor (%d)", i) end
  expect(s.rows[1].outlier, "la de 50000 se sale")
  for i = 2, 5 do expect(not s.rows[i].outlier, "la %d es normal", i) end
  expect_eq(s.range.min, 600, "lo normal desde la peor normal")
  expect_eq(s.range.max, 3450, "hasta la mejor normal")
  -- El botín real del farmeo: todos sus objetos; los raros, marcados y sumados al oro
  local r1 = s.rows[2]
  expect_eq(#r1.items, 3, "cuero, seda y lino")
  local byID = {}
  for _, it in ipairs(r1.items) do byID[it.itemID] = it end
  -- (farm-qa-fixes 5) lo que el spot no lista solo es raro si cayó una vez en el farmeo (rare-once); lo que lista, lo que
  -- diga el spot: la seda, para él, no es rara (rare-jackpot)
  expect(not byID[LIGHT_LEATHER].rare and not byID[SILK].rare, "la seda hereda «no rara» del spot")
  expect_eq(byID[LINEN].rare, byID[LINEN].count < 2, "el lino, por lo que cayó")
  expect_eq(byID[LIGHT_LEATHER].perHour, 20, "por hora, el de la muestra")
  expect_eq(r1.moneyPerHour, 1000, "dinero suelto de la muestra")
  local d = ES.FarmData.Runs(f, "date")
  expect_eq(d.rows[1].day, f.samples[1].day, "por fecha: la más nueva primero")
  expect_eq(d.rows[5].day, f.samples[5].day, "y la más vieja al final")
  expect_eq(d.best, 50000, "por fecha, el mejor es el mismo")
  for _, r in ipairs(d.rows) do expect_eq(r.best == true, r.perHour == 50000, "marcado por fecha") end
  -- Con menos de 4 no se busca lo que se sale; con menos de 2 normales, sin rango
  WithSamples({ RawSample(1, 100, 0), RawSample(2, 90000, 0) })
  local two = ES.FarmData.Runs(ES.FarmData.Read().farms[1])
  expect(not two.rows[1].outlier and not two.rows[2].outlier, "con 2 no se marca nada")
  expect_eq(two.range.max, 90000, "rango con las dos")
  WithSamples({ RawSample(1, 100, 0) })
  expect_eq(ES.FarmData.Runs(ES.FarmData.Read().farms[1]).range, nil, "una sola: sin rango")
  expect_eq(ES.FarmData.SampleRows, nil, "fuera la lista por páginas")
end)

local function FigureText(d)
  local out = {}
  for i, l in ipairs(d.figLabels) do
    if l:IsShown() then out[#out + 1] = l:GetText() .. " = " .. tostring(d.figValues[i]:GetText()) end
  end
  return table.concat(out, "\n")
end

test("mejor farmeo: solo entre los de 45 min o más; si ninguno llega, no hay mejor (elevate-farm-ui)", function()
  Prices()
  -- La 1: 20 min a 90000/h (un rato con suerte). La 2: 45 min justos a 3000/h. La 3: 1 h a 2000/h
  WithSamples({ RawSample(1, 90000, 0, { seconds = 1200 }), RawSample(2, 3000, 0, { seconds = 2700 }),
    RawSample(3, 2000, 0) })
  expect_eq(ES.FarmData.BEST_MIN_SECONDS, 2700, "45 min")
  local s = ES.FarmData.Runs(ES.FarmData.Read().farms[1])
  expect_eq(s.best, 3000, "el mejor: el de 45 min, no el rato corto")
  expect_eq(s.rows[1].perHour, 90000, "el corto sigue primero por oro")
  expect(not s.rows[1].best and s.rows[2].best, "la medalla, en el de 45 min")
  -- En la ficha: la casilla dice 3000 y la medalla no va en el corto
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d.tileBest:IsShown() and d.tileBest.value:GetText():find(ES.Money(3000), 1, true), "la casilla: %s", tostring(d.tileBest.value:GetText()))
  FarmUI.RunIndex(1)
  expect(not d.runBest:IsShown(), "medalla en el rato corto")
  FarmUI.RunIndex(2)
  expect(d.runBest:IsShown(), "sin medalla en el de 45 min")
  FarmUI.CloseDetail()
  -- Ninguno llega a 45 min: sin mejor, sin casilla ni medalla
  WithSamples({ RawSample(1, 90000, 0, { seconds = 1200 }), RawSample(2, 3000, 0, { seconds = 2699 }) })
  s = ES.FarmData.Runs(ES.FarmData.Read().farms[1])
  expect(s.best == nil and s.bestRun == nil, "sin mejor: %s", tostring(s.best))
  FarmUI.OpenDetail(key)
  expect(d.tileAvg:IsShown() and not d.tileBest:IsShown(), "sin la casilla del mejor")
  FarmUI.RunIndex(1)
  expect(not d.runBest:IsShown(), "sin medalla")
  FarmUI.CloseDetail()
end)

test("detalle: las criaturas en la columna, con el nombre y los niveles enteros y sin iconos (captura de Bruno 12-16)", function()
  local rw = 264
  local cols, iconsX, nIcons = FarmUI.MobCols(rw, true)
  expect_eq(nIcons, 0, "sin iconos en la columna (van en el tooltip)")
  expect(cols[1][2] >= 100, "el nombre, con sitio para «Child of Tortolla»: %s", tostring(cols[1][2]))
  expect(cols[2][2] >= 44, "los niveles («57-58») enteros: %s", tostring(cols[2][2]))
  expect(cols[1][1] <= cols[2][1] - cols[2][2] and cols[2][1] <= cols[3][1] - cols[3][2], "las columnas se pisan")
  expect(cols[3][1] <= rw, "se sale de la fila")
end)

test("detalle: la nota del mapa va en una «i» con tooltip, no escrita encima (elevate-farm-ui)", function()
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "chests", { [SMALLFISH] = 6 }, 6)
  FarmUI.OpenDetail(TANARIS .. ":chests")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(not d.mapNote:IsShown(), "la nota sigue escrita sobre el mapa")
  expect(d.mapInfo:IsShown(), "sin la «i»")
  ResetTooltip()
  d.mapInfo:GetScript("OnEnter")(d.mapInfo)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Los cofres no tienen sitios fijos", 1, true), "la nota, en el tooltip: %s", tip)
  FarmUI.CloseDetail()
end)

test("detalle: casillas «Media de N farmeos» y «Mejor farmeo», sin repetir el oro (farm-detail-runs)", function()
  Prices()
  local many = {}
  for i = 1, 14 do many[i] = RawSample(i, i * 100, 0) end
  local farm = WithSamples(many)
  farm.sessions, farm.moneyPerHour = 14, 0
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local m = d.model
  expect(d.tileAvg:IsShown() and d.tileBest:IsShown(), "las dos casillas")
  -- (la maqueta) «Oro por hora» y, debajo de la cifra, «Lo normal · Media de N farmeos»
  expect_eq(d.tileAvg.label:GetText(), "Oro por hora", "el título de la casilla grande")
  expect(d.tileAvg.note:GetText():find("Mediana de 14 farmeos", 1, true), "con cuántos farmeos: %s", d.tileAvg.note:GetText())
  expect(d.tileAvg.value:GetText():find(ES.Money(math.floor(m.figures.perHour + 0.5)), 1, true),
    "la media es el oro por hora del spot: %s", d.tileAvg.value:GetText())
  -- (la fecha entera, debajo en gris, farm-best-run-medal)
  expect_eq(d.tileBest.label:GetText(), "Mejor farmeo", "el mejor, sin fecha en la etiqueta")
  expect(d.tileBest.note:IsShown(), "con su nota")
  expect_eq(d.tileBest.note:GetText(), FarmUI.SampleDay(many[14].day), "su fecha entera")
  expect(d.tileBest.value:GetText():find(ES.Money(1400), 1, true), "el mejor es la muestra más alta: %s", d.tileBest.value:GetText())
  -- (elevate-farm-ui, la maqueta) La media, grande y a todo el ancho de la columna; debajo, las
  -- pequeñas en una fila (aquí solo el mejor: sin dinero suelto ni raros)
  local colW = ES.UI.LIST_WIDTH - d.figX - 4
  local pa, pb = rawget(d.tileAvg, "_points")[1], rawget(d.tileBest, "_points")[1]
  local function Wd(t) return rawget(t, "_width") end
  local function Ht(t) return rawget(t, "_height") end
  expect_eq(Wd(d.tileAvg), colW, "la media, a todo el ancho de la columna")
  expect_eq(Wd(d.tileBest), colW, "el mejor solo, a todo el ancho")
  expect(pb[4] == pa[4] and -pb[5] >= -pa[5] + Ht(d.tileAvg), "el mejor, debajo de la media")
  expect(Ht(d.tileAvg) > Ht(d.tileBest), "la media es la casilla grande")
  expect(d.tileAvg.note:IsShown() and d.tileAvg.note:GetText():find("Lo normal: ", 1, true),
    "«Lo normal», bajo la cifra grande: %s", tostring(d.tileAvg.note:GetText()))
  local figs = FigureText(d)
  -- Sin filas que repitan el oro: ni «Botín por hora» ni «Lo normal» ni «Dinero suelto» en la lista
  for _, no in ipairs({ "Oro por hora", "Botín por hora", "Monedas recogidas", "Lo normal", "Despojos por hora" }) do
    expect(not figs:find(no, 1, true), "repite el oro con «%s»:\n%s", no, figs)
  end
  expect(not d.tileMoney:IsShown() and not d.tileRare:IsShown(), "sin dinero suelto ni raros, sin sus casillas")
  -- Con dinero suelto: su casilla pequeña, debajo del mejor; «Botín por hora» ya no existe
  CraftersJournalCommunity.farms[1].moneyPerHour = 500
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  figs = FigureText(d)
  expect(not figs:find("Botín por hora", 1, true) and not figs:find("Monedas recogidas", 1, true), "en filas:\n%s", figs)
  expect(d.tileMoney:IsShown() and d.tileMoney.label:GetText() == "Monedas recogidas", "la casilla del dinero suelto")
  expect(d.tileMoney.value:GetText():find(ES.Money(500), 1, true), "su valor: %s", d.tileMoney.value:GetText())
  expect_eq(d.tileMoney.note:GetText(), "por hora", "su nota")
  -- En una fila con el mejor, del mismo ancho y alto
  local pm = rawget(d.tileMoney, "_points")[1]
  expect(pm[2] == d.tileBest and pm[3] == "TOPRIGHT", "el dinero suelto, a la derecha del mejor")
  expect_near(Wd(d.tileMoney), (colW - 6) / 2, 0.01, "dos casillas: media columna cada una")
  expect(Wd(d.tileBest) == Wd(d.tileMoney) and Ht(d.tileBest) == Ht(d.tileMoney), "iguales")
  -- Sin muestras (app 0.1.2): la media sola, a todo el ancho; sin «Mejor farmeo» ni visor
  WithSamples(nil)
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  expect(d.tileAvg:IsShown() and not d.tileBest:IsShown(), "sin muestras, sin el mejor")
  expect(not d.runBox:IsShown() and not d.runBar:IsShown(), "sin muestras, sin visor ni barra")
  expect(not d.tileAvg.note:GetText():find("Lo normal", 1, true), "sin muestras, sin lo normal")
  FarmUI.CloseDetail()
end)

test("detalle: el visor de farmeos pasa con flechas, se apaga en los extremos y ordena por fecha (farm-detail-runs)", function()
  Prices()
  local many = {}
  for i = 1, 14 do many[i] = RawSample(i, i * 100, i) end
  many[1].items = { { LIGHT_LEATHER, 3 }, { SILK, 1 } }
  -- (la seda a 50: el farmeo 1 sigue siendo el más pobre, 180 contra 220, ahora que los raros suman; y es más de la
  -- quinta parte de su farmeo, así que es rara: rare-jackpot)
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 50 }
  ES.db.scans[ES:RealmKey()].items[SILK] = nil
  WithSamples(many)
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  -- (Bruno 12-16) «Lo que cae» siempre a la vista, a todo el ancho bajo el mapa; debajo, la
  -- barra de los farmeos y la tabla del que toca: pasar de farmeo no quita «Lo que cae»
  expect(d.runBar:IsShown() and d.lootPanel:IsShown() and d.runBox:IsShown(), "las dos tablas a la vez")
  local lootAt, bar = rawget(d.lootPanel, "_points")[1], rawget(d.runBar, "_points")[1]
  expect(lootAt[4] == 0 and -lootAt[5] >= 313, "«Lo que cae», debajo del mapa: %s", tostring(lootAt[5]))
  expect_eq(d.lootPanel.width, ES.UI.LIST_WIDTH, "a todo el ancho")
  expect(bar[4] == 0 and -bar[5] >= -lootAt[5] + rawget(d.lootPanel, "_height"), "la barra de los farmeos, debajo de «Lo que cae»")
  expect(d.runAll == nil, "sigue el botón «Todos»")
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 14", "empieza en el primero")
  expect(not d.runPrev:IsEnabled() and d.runNext:IsEnabled(), "< apagada en el primero")
  -- El mejor, con la medalla y su tooltip; ya sin la etiqueta de texto (farm-best-run-medal)
  expect(d.runBest:IsShown() and d.runBest.icon, "el primero por oro es el mejor: su medalla")
  expect_eq(d.runBest.text, nil, "sin etiqueta de texto")
  -- (Bruno 12-16: la ficha del Alba Argenta no se entendía) Una copa propia, de Media: el archivo está
  expect_eq(FarmUI.MedalIcon(), "Interface\\AddOns\\CraftersJournal\\Media\\Farm\\Trophy", "la copa del addon")
  local tga = io.open(ADDON_DIR .. "/Media/Farm/Trophy.tga", "rb")
  if expect(tga, "no está Media/Farm/Trophy.tga") then
    local head = tga:read(18); tga:close()
    expect(head:byte(3) == 2 and head:byte(13) == 64 and head:byte(15) == 64 and head:byte(17) == 32, "TGA sin comprimir, 64x64 y con alfa")
  end
  ResetTooltip()
  d.runBest:GetScript("OnEnter")(d.runBest)
  local tip = table.concat(TOOLTIP, "\n") .. tostring(rawget(GameTooltip, "_text"))
  expect(tip:find("Mejor farmeo", 1, true), "tooltip «Mejor farmeo»: %s", tip)
  expect(d.runInfo:GetText():find("Nv 50", 1, true), "nivel: %s", d.runInfo:GetText())
  expect(d.runInfo:GetText():find(ES.Money(1400 + 14 * 10), 1, true), "oro por hora: %s", d.runInfo:GetText())
  expect(not d.sortGold:IsEnabled() and d.sortDate:IsEnabled(), "el orden puesto, apagado")
  -- La tabla del farmeo, debajo de su barra y a todo el ancho
  local box = rawget(d.runBox, "_points")[1]
  expect(-box[5] > -bar[5], "debajo de la barra: %s", tostring(box[5]))
  expect_eq(box[4], 0, "el visor, desde la izquierda")
  -- La tabla del farmeo: sus objetos, uno por fila
  local function ShownRows()
    local out = {}
    for _, row in ipairs(d.runRows) do if row:IsShown() then out[#out + 1] = row end end
    return out
  end
  local rows = ShownRows()
  expect_eq(#rows, 2, "cuero y dinero suelto")
  expect_eq(rows[1].itemID, LIGHT_LEATHER, "el cuero")
  expect_eq(rows[1].cols[2]:GetText(), "14", "cantidad (sin ella en A3: por hora × 1 h)")
  expect(rows[1].cols[3]:GetText():find("14.0", 1, true), "por hora: %s", rows[1].cols[3]:GetText())
  expect_eq(rows[2].cols[1]:GetText(), "Monedas recogidas", "el dinero suelto, al final")
  -- > hasta el final
  d.runNext:GetScript("OnClick")(d.runNext)
  expect_eq(d.runTitle:GetText(), "Farmeo 2 de 14", "al 2")
  expect(d.runPrev:IsEnabled(), "< encendida")
  expect(not d.runBest:IsShown(), "el 2 no es el mejor")
  for _ = 1, 20 do d.runNext:GetScript("OnClick")(d.runNext) end
  expect_eq(d.runTitle:GetText(), "Farmeo 14 de 14", "no se pasa del último")
  expect(not d.runNext:IsEnabled() and d.runPrev:IsEnabled(), "> apagada en el último")
  -- El último por oro es el más pobre: el de cuero y seda (rara, marcada)
  rows = ShownRows()
  expect_eq(#rows, 3, "cuero, seda y dinero suelto")
  expect(rows[2].cols[1]:GetText():find("raro", 1, true) or rows[1].cols[1]:GetText():find("raro", 1, true), "la seda, rara")
  ResetTooltip()
  rows[1].tooltip(rows[1])
  expect(#TOOLTIP > 0, "tooltip del objeto")
  d.runPrev:GetScript("OnClick")(d.runPrev)
  expect_eq(d.runTitle:GetText(), "Farmeo 13 de 14", "< vuelve")
  -- Por fecha: vuelve al primero, el más nuevo
  d.sortDate:GetScript("OnClick")(d.sortDate)
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 14", "otra vez en el 1")
  expect(d.runInfo:GetText():find(FarmUI.SampleDay(many[1].day), 1, true), "el más nuevo: %s", d.runInfo:GetText())
  expect(d.sortGold:IsEnabled() and not d.sortDate:IsEnabled(), "ahora por fecha")
  expect(d.lootPanel:IsShown() and d.lootRows[1]:IsShown(), "«Lo que cae» sigue a la vista al pasar de farmeo")
  -- Sin el total de spots ni la lista de antes
  expect_eq(d.sampleTitle, nil, "fuera «Muestras (N)»")
  for _, k in ipairs({ "Muestras (%d)", "Página %d de %d", "Lo normal: de %s a %s por hora", "Lo que más cayó" }) do
    expect(not ES.Locales.en[k], "sigue la clave «%s»", k)
  end
  for _, k in ipairs({ "Media de %d farmeos", "Mejor farmeo", "Farmeo %d de %d", "Lo normal" }) do
    expect(ES.Locales.en[k] and ES.Locales.de[k] and ES.Locales.fr[k] and ES.Locales.ru[k], "falta «%s» en algún idioma", k)
  end
  expect(not ES.Locales.en["el mejor"], "sigue la clave «el mejor» (ahora es la medalla)")
  FarmUI.CloseDetail()
end)

test("visor: cada objeto con la cantidad de toda la sesión, por hora y lo que vale (farm-run-totals)", function()
  Prices()
  -- 100 cueros en 2 h (50/h), un raro y 3000 cobre de dinero suelto (1500/h)
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 1000 }
  ES.db.scans[ES:RealmKey()].items[SILK] = nil
  WithSamples({ RawSample(1, 1500, 0, { seconds = 7200, money = 3000,
    items = { { LIGHT_LEATHER, 50, 100 }, { SILK, 0.5, 1 } } }), RawSample(2, 1, 0) })
  local f = ES.FarmData.Read().farms[1]
  local r = ES.FarmData.Runs(f).rows[1]
  local byID = {}
  for _, it in ipairs(r.items) do byID[it.itemID] = it end
  local price = ES.Farm.ItemValue(LIGHT_LEATHER)
  expect_eq(byID[LIGHT_LEATHER].count, 100, "la cantidad de A3")
  expect_eq(byID[LIGHT_LEATHER].perHour, 50, "por hora")
  expect_eq(byID[LIGHT_LEATHER].worth, price * 100, "lo que vale la cantidad")
  expect_eq(byID[LIGHT_LEATHER].value, price * 50, "y por hora (para el oro por hora)")
  expect_eq(r.money, 3000, "dinero total")
  -- En el visor: cantidad, /h y valor
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  FarmUI.RunIndex(1)
  local head = d.runHead[1]
  local names = {}
  for c = 1, 4 do names[c] = head.cols[c]:GetText() or "" end
  for c, want in ipairs({ "Objeto", "Cantidad", "/h", "Valor" }) do
    expect(names[c]:find(want, 1, true), "cabecera %d: %s", c, names[c])
  end
  local shown = {}
  for _, row in ipairs(d.runRows) do if row:IsShown() then shown[#shown + 1] = row end end
  local leather, money
  for _, row in ipairs(shown) do
    if row.itemID == LIGHT_LEATHER then leather = row end
    if row.cols[1]:GetText() == "Monedas recogidas" then money = row end
  end
  expect(leather, "fila del cuero")
  expect_eq(leather.cols[2]:GetText(), "100", "cantidad")
  expect(leather.cols[3]:GetText():find("50.0", 1, true), "por hora: %s", leather.cols[3]:GetText())
  expect(leather.cols[4]:GetText():find(ES.Money(price * 100), 1, true), "valor: %s", leather.cols[4]:GetText())
  -- (farm-unit-price) y lo que vale cada uno
  expect(head.cols[6]:GetText():find("Precio", 1, true), "cabecera «Precio»: %s", tostring(head.cols[6]:GetText()))
  expect_eq(leather.cols[6]:GetText(), ES.Money(math.floor(price + 0.5)), "precio de uno")
  expect(money, "fila del dinero")
  expect_eq(money.cols[6]:GetText(), "", "el dinero, sin precio por unidad")
  expect(money.cols[3]:GetText():find(ES.Money(1500), 1, true), "dinero por hora: %s", money.cols[3]:GetText())
  expect_eq(money.cols[4]:GetText(), ES.Money(3000), "dinero total")
  -- Sin cantidad ni money en A3 (app de antes): por hora × duración
  WithSamples({ RawSample(1, 1500, 0, { seconds = 7200, items = { { LIGHT_LEATHER, 50 } } }) })
  local old = ES.FarmData.Runs(ES.FarmData.Read().farms[1]).rows[1]
  expect_eq(old.items[1].count, 100, "cantidad estimada")
  expect_eq(old.money, 3000, "dinero estimado")
  FarmUI.CloseDetail()
end)

test("visor: fila «Total» y «Monedas recogidas» con su ayuda (farm-run-total)", function()
  Prices()
  -- 100 cueros en 2 h y 3000 cobre de monedas (1500/h): el total, las monedas más lo que valen los cueros
  WithSamples({ RawSample(1, 1500, 0, { seconds = 7200, money = 3000, items = { { LIGHT_LEATHER, 50, 100 } } }), RawSample(2, 1, 0) })
  local r = ES.FarmData.Runs(ES.FarmData.Read().farms[1]).rows[1]
  local price = ES.Farm.ItemValue(LIGHT_LEATHER)
  expect_eq(FarmUI.RunTotal(r), math.floor(3000 + price * 100 + 0.5), "total = monedas + valor de los objetos")
  expect_eq(FarmUI.RunTotal({ money = 48919, items = { { worth = 1861500 }, { worth = 66419.4 }, { worth = 0 } } }),
    48919 + 1861500 + 66419, "el del bastón, como la web (runTotal)")
  FarmUI.OpenDetail((TANARIS + 1) .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  FarmUI.RunIndex(1)
  local total = d.runTotals and d.runTotals[1]
  if not expect(total and total:IsShown(), "sin fila «Total»") then return end
  expect(total.cols[1]:GetText():find("Total", 1, true), "«Total»: %s", tostring(total.cols[1]:GetText()))
  expect_eq(total.cols[2]:GetText(), "", "sin cantidad")
  expect_eq(total.cols[6]:GetText(), "", "sin precio")
  -- «/h»: el oro por hora del farmeo, el mismo de su línea de datos
  expect_eq(total.cols[3]:GetText(), ES.Money(math.floor(r.perHour + 0.5)), "el oro por hora")
  expect(d.runInfo:GetText():find(ES.Money(math.floor(r.perHour + 0.5)), 1, true), "el mismo de la línea: %s", d.runInfo:GetText())
  expect_eq(total.cols[4]:GetText(), ES.Money(FarmUI.RunTotal(r)), "lo que ganó")
  -- Debajo de todas las filas del farmeo
  local last = 0
  for _, row in ipairs(d.runRows) do
    if row:IsShown() then last = math.max(last, -rawget(row, "_points")[1][5]) end
  end
  expect(-rawget(total, "_points")[1][5] > last, "el total, al final")
  -- Las monedas: «Monedas recogidas», con su ayuda
  local money
  for _, row in ipairs(d.runRows) do if row:IsShown() and row.cols[1]:GetText() == "Monedas recogidas" then money = row end end
  if expect(money, "fila «Monedas recogidas»") then
    ResetTooltip()
    money.tooltip(money)
    local tip = table.concat(TOOLTIP, "\n") .. tostring(rawget(GameTooltip, "_text"))
    expect(tip:find("Las monedas que soltaron los bichos y los cofres", 1, true), "ayuda: %s", tip)
  end
  -- El mismo nombre en toda la pestaña: también la tarjeta y «Lo que cae» sin objetos
  expect(not ES.Locales.en["Solo dinero suelto"], "sigue la clave «Solo dinero suelto»")
  expect_eq(ES.Locales.en["Solo monedas recogidas"], "Only coins looted", "«Solo monedas recogidas» en inglés")
  local ui = io.open(ADDON_DIR .. "/CraftersJournal_Farming/FarmUI.lua", "r")
  if expect(ui, "no se abre FarmUI.lua") then
    local src = ui:read("*a"); ui:close()
    expect(not src:find('L["Dinero suelto"]', 1, true) and not src:find('L["Solo dinero suelto"]', 1, true), "queda «dinero suelto» a la vista en FarmUI.lua")
  end
  for _, k in ipairs({ "Monedas recogidas", "Las monedas que soltaron los bichos y los cofres", "Solo monedas recogidas" }) do
    expect(ES.Locales.en[k] and ES.Locales.de[k] and ES.Locales.fr[k] and ES.Locales.ru[k], "falta «%s» en algún idioma", k)
  end
  expect_eq(ES.Locales.en["Monedas recogidas"], "Coins looted", "en inglés")
  expect(not ES.Locales.en["Dinero suelto"], "sigue la clave «Dinero suelto»")
  FarmUI.CloseDetail()
end)

test("mejor farmeo: el que más vale con el último escaneo, aunque traiga lo de su día (farm-median-latest-scan)", function()
  Prices()
  local ah = ES:RealmKey()
  -- La 1: hoy 1000/h, su día 9000/h. La 2: hoy 3000/h, su día 2000/h. La 3: sin valor de su día (otra AH)
  WithSamples({
    RawSample(1, 1000, 0, { perHourThen = { [ah] = 9000, ["gm99-Horde"] = 1 } }),
    RawSample(2, 3000, 0, { perHourThen = { [ah] = 2000, [5] = 7, x = "y" } }),
    RawSample(3, 2500, 0, { perHourThen = { ["gm99-Horde"] = 99999 } }),
  })
  local f = ES.FarmData.Read().farms[1]
  expect_eq(f.samples[2].perHourThen[ah], 2000, "se lee")
  expect(f.samples[2].perHourThen[5] == nil and f.samples[2].perHourThen.x == nil, "lo que no tiene forma se salta")
  -- (farm-median-latest-scan, Bruno 12-19: «cada objeto se valora siempre con el último escaneo») lo de
  -- su día ya no cuenta: el mejor es el que más vale hoy, sin «hoy vale» ni «ese día»
  local s = ES.FarmData.Runs(f)
  expect_eq(s.best, 3000, "el mejor es el que más vale hoy")
  expect_eq(s.bestRun.day, f.samples[2].day, "la 2")
  expect(s.rows[1].best, "la etiqueta va en la primera por oro")
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.tileBest.label:GetText(), "Mejor farmeo", "la etiqueta, sola")
  expect(d.tileBest.value:GetText():find(ES.Money(3000), 1, true), "el de hoy: %s", d.tileBest.value:GetText())
  expect_eq(d.tileBest.note:GetText(), FarmUI.SampleDay(f.samples[2].day), "solo la fecha")
  expect_eq(d.tileBest.tip, nil, "sin «hoy vale»")
  FarmUI.RunIndex(1)
  expect(not d.runInfo:GetText():find("ese día", 1, true), "sin «ese día»: %s", d.runInfo:GetText())
  FarmUI.CloseDetail()
end)

test("ficha: las tres casillas pequeñas en una fila, con la fecha entera y sin cortes en ningún idioma (la maqueta)", function()
  Prices()
  local ah = ES:RealmKey()
  -- (rare-jackpot) la seda, a 1000 g: 0,01/h son 100000/h, más de la quinta parte de los 390400/h del spot
  ITEM_INFO[SILK] = { name = "Silk Cloth", sell = 10000000 }
  ES.db.scans[ES:RealmKey()].items[SILK] = nil
  local farm = WithSamples({ RawSample(1, 285400, 0, { perHourThen = { [ah] = 300000 } }),
    RawSample(2, 495400, 0, { perHourThen = { [ah] = 2895400 } }) })
  farm.moneyPerHour = 500
  farm.items[#farm.items + 1] = { SILK, 0.01 } -- (un raro: 1 en todo el farmeo, rare-once)
  local key = (TANARIS + 1) .. ":mobs"
  local hadDate = date
  date = date or os.date
  local day = FarmUI.SampleDay(ES.FarmData.Read().farms[1].samples[2].day)
  expect(day:find("^%d%d/%d%d/%d%d%d%d$"), "día, mes y año: %s", day)
  -- Medida a ojo de la letra pequeña del juego: 6.5 px por letra
  local W = 6.5
  local colW = ES.UI.LIST_WIDTH - (470 + 8 + 14) - 4
  local room = (colW - 12) / 3 - 12
  local function Measure(self)
    local w = 0
    local text = (self._text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "MM")
    for line in (text .. "\n"):gmatch("(.-)\n") do w = math.max(w, W * #line:gsub("[\128-\191]", "")) end
    return w
  end
  expect(W * #day <= room, "la fecha entera cabe en un tercio de la columna")
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES:SetLanguage(lang)
    RunTimers()
    OpenPage("farm")
    FarmUI.OpenDetail(key)
    local d = ES:GetMainFrame().pages.farm.detail
    local tiles = { d.tileBest, d.tileMoney, d.tileRare }
    for _, t in ipairs(tiles) do t.label.GetUnboundedStringWidth = Measure end
    FarmUI.CloseDetail()
    FarmUI.OpenDetail(key)
    expect(d.tileBest:IsShown() and d.tileMoney:IsShown() and d.tileRare:IsShown(), "%s: las tres casillas", lang)
    expect_eq(d.tileBest.note:GetText(), day, lang .. ": la fecha entera, sola")
    local p2, p3 = rawget(d.tileMoney, "_points")[1], rawget(d.tileRare, "_points")[1]
    expect(p2[2] == d.tileBest and p3[2] == d.tileMoney, "%s: en una fila", lang)
    for _, t in ipairs(tiles) do
      expect_near(rawget(t, "_width"), (colW - 12) / 3, 0.01, lang .. ": un tercio cada una")
      expect_eq(rawget(t, "_height"), rawget(d.tileBest, "_height"), lang .. ": igual de altas")
      -- (cada línea de la etiqueta cabe: si no cabía en una, va en dos)
      expect(Measure(t.label) <= room, "%s: se corta «%s» (%.0f > %.0f)", lang, tostring(t.label:GetText()), Measure(t.label), room)
      t.label.GetUnboundedStringWidth = nil
    end
    FarmUI.CloseDetail()
  end
  date = hadDate
  ES:SetLanguage("es")
  RunTimers()
  for _, k in ipairs({ "por hora", "ya sumados" }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
end)

---------------------------------------------------------------------------
-- El detalle sin huecos junto al mapa (farm-detail-fill)
---------------------------------------------------------------------------
local MAP_BOTTOM = 26 + 8 + 313 + 8 -- la barra, el margen, el mapa y su marco

-- Dónde acaba la última cifra de la derecha (cada fila mide 21)
local function FiguresBottom(d)
  local last
  for _, l in ipairs(d.figLabels) do if l:IsShown() then last = l end end
  return -rawget(last, "_points")[1][5] - 2 + 21
end

local function PanelTop(p) return -rawget(p, "_points")[1][5] end
local function H(p) return rawget(p, "_height") end

test("detalle sin muestras (Monte Hyjal, app 0.1.2): «Lo que cae» a todo el ancho bajo el mapa, sin barra (elevate-farm-ui)", function()
  Prices()
  local farm = WithSamples(nil)
  farm.sessions, farm.moneyPerHour = 14, 0
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d.tileAvg:IsShown() and not d.tileBest:IsShown(), "la media sola")
  expect(not d.runBar:IsShown() and not d.runBox:IsShown(), "sin muestras: sin barra ni farmeo")
  local p = d.lootPanel
  expect(p:IsShown(), "sin el panel de «Lo que cae»")
  local pt = rawget(p, "_points")[1]
  expect(pt[2] == d and pt[4] == 0, "desde la izquierda: x = %s", tostring(pt[4]))
  expect_eq(p.width, ES.UI.LIST_WIDTH, "a todo el ancho")
  local gap = PanelTop(p) - MAP_BOTTOM
  expect(gap >= 0 and gap <= 16, "justo debajo del mapa: hueco de %s", tostring(gap))
  expect_eq(d.lootTitle:GetText(), "Lo que cae", "el título en la franja")
  expect(d.lootRows[1]:IsShown() and d.lootRows[1].cols[1]:GetText():find("Light Leather", 1, true), "el cuero, primero: %s",
    d.lootRows[1].cols[1]:GetText())
  expect(d.lootRows[1].edge:IsShown(), "el icono, con el borde de su calidad")
  -- (las cifras, sin «/h»: va en la cabecera)
  expect(not d.lootRows[1].cols[2]:GetText():find("/h", 1, true) and not d.lootRows[1].cols[4]:GetText():find("/h", 1, true),
    "«/h» repetido en la fila: %s, %s", d.lootRows[1].cols[2]:GetText(), d.lootRows[1].cols[4]:GetText())
  expect(d.lootHead[1].cols[4]:GetText():find("Valor/h", 1, true), "«/h», en la cabecera")
  -- Las criaturas (aquí, la nota de que no hay datos) caben junto al mapa: a la derecha, bajo las cifras
  expect_eq(d.mobsCompact, true, "las criaturas, en la columna")
  local mp = rawget(d.mobPanel, "_points")[1]
  expect_eq(mp[4], d.figX, "su panel, en la columna")
  local mgap = PanelTop(d.mobPanel) - FiguresBottom(d)
  expect(mgap >= 0 and mgap <= 10, "justo debajo de las cifras: hueco de %s", tostring(mgap))
  expect(PanelTop(d.mobPanel) + H(d.mobPanel) <= MAP_BOTTOM, "sin pasar del mapa")
  expect(not d.lootMore[1]:IsShown(), "sin «+N más» con 2 objetos")
  FarmUI.CloseDetail()
end)

test("detalle: «Lo que cae» con más de 10 objetos: 9 filas y «+N más» con los demás en su tooltip", function()
  Prices()
  local c = Community(1)
  local f = c.farms[1]
  f.items = {}
  for k = 1, 16 do
    ITEM_INFO[1000 + k] = { name = "Cosa " .. k, sell = 100 - k }
    f.items[k] = { 1000 + k, 30 }
  end
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local n = #d.model.items
  expect_eq(d.lootShown, 9, "nueve filas y la de «+N más»: diez como mucho")
  local more = d.lootMore[1]
  expect(more:IsShown(), "sin «+N más»")
  expect_eq(more.cols[1]:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "+" .. (n - d.lootShown) .. " más", "el texto")
  local p = d.lootPanel
  expect(PanelTop(p) >= MAP_BOTTOM and rawget(p, "_points")[1][4] == 0, "bajo el mapa, desde la izquierda")
  for i = d.lootShown + 1, #d.lootRows do expect(not d.lootRows[i]:IsShown(), "fila %d de más", i) end
  ResetTooltip()
  more.tooltip(more)
  local tip = table.concat(TOOLTIP, "\n")
  local last = d.model.items[n]
  expect(tip:find(ITEM_INFO[last.itemID].name, 1, true), "el último, en el tooltip:\n%s", tip)
  -- Con 10 justos, todos y sin «+N más»
  for k = 11, 16 do f.items[k] = nil end
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  expect(#d.model.items > 10 or (d.lootShown == #d.model.items and not d.lootMore[1]:IsShown()), "con 10, todos")
  FarmUI.CloseDetail()
end)

test("detalle: la parte del valor es una barra en su columna y su número va en el tooltip; columnas que caben", function()
  Prices()
  local key = ShortFarm()
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  local row = d.lootRows[1]
  local it = d.model.items[1]
  expect(row.bar:IsShown(), "sin raya")
  local rw = d.lootPanel.width - 2
  -- (la maqueta: «Parte del valor» es una columna con su barra de 110, sin texto en las filas)
  expect_near(row.barWidth, it.share * 110, 0.01, "largo proporcional a la parte del valor")
  expect(row.track and row.track:IsShown(), "sin el carril de la barra")
  expect(not row.cols[5]:IsShown(), "texto en la columna de la barra")
  expect(d.lootHead[1].cols[5]:IsShown() and d.lootHead[1].cols[5]:GetText():find("Parte del valor", 1, true), "la cabecera de la columna")
  ResetTooltip()
  row.tooltip(row)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Parte del valor", 1, true) and tip:find(string.format("%.0f %%", it.share * 100), 1, true), "el número, en el tooltip:\n%s", tip)
  -- Todas las columnas, dentro de la fila; el nombre, a la izquierda de «/h»
  local cols = FarmUI.LootCols(rw, true)
  for c, col in pairs(cols) do
    expect(col[1] <= rw and col[1] - col[2] >= 0, "la columna %d se sale: %s, %s", c, col[1], col[2])
  end
  expect(cols[1][1] <= cols[2][1] - cols[2][2], "el nombre pisa «/h»")
  local mc, iconsX, nIcons = FarmUI.MobCols(rw, true)
  expect(iconsX >= mc[1][1] and iconsX + nIcons * 17 <= mc[2][1] - mc[2][2], "los iconos de las criaturas pisan algo")
  -- Las claves nuevas, en los 4 idiomas
  for _, k in ipairs({ "/h", "Valor/h", "+%d más" }) do
    expect(ES.Locales.en[k] and ES.Locales.de[k] and ES.Locales.fr[k] and ES.Locales.ru[k], "falta «%s» en algún idioma", k)
  end
  FarmUI.CloseDetail()
end)

-- (fit-ui-texts) Ancho estimado de un texto en letra de 10 px, como en el juego: letras
-- estrechas 3 px, anchas 8,5, cirílico 6,2, el resto 5,6; un icono de moneda, 12
local function TextW(s)
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local icons = select(2, s:gsub("|T.-|t", ""))
  s = s:gsub("|T.-|t", "")
  local w = icons * 12
  for ch in s:gmatch("[%z\1-\127\192-\255][\128-\191]*") do
    if #ch > 1 then w = w + ((ch:byte(1) == 208 or ch:byte(1) == 209) and 6.2 or 5.6)
    elseif ch:find("[iljtfr%.,:;' ]") then w = w + 3
    elseif ch:find("[mwMW]") then w = w + 8.5
    else w = w + 5.6 end
  end
  return w
end

test("fit-ui-texts: «Lo que cae» y las criaturas caben en sus columnas en los 4 idiomas", function()
  local COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
  local rw = 264 -- (el ancho de las filas del panel de las criaturas en la columna de la derecha)
  local loot, lootDrop = FarmUI.LootCols(rw, false), FarmUI.LootCols(rw, true)
  local mobs = FarmUI.MobCols(rw, true)
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES.lang = lang
    local L = ES.L
    -- Desde 100/h, sin decimal; antes, con uno
    expect(not FarmUI.RateText(123.4):find("[.,]"), "[%s] 123,4/h con decimal: %s", lang, FarmUI.RateText(123.4))
    expect(FarmUI.RateText(12.34):find("12[.,]3"), "[%s] 12,34/h sin decimal: %s", lang, FarmUI.RateText(12.34))
    expect(not L["%.1f/h"]:find("Std", 1, true), "[%s] «/Std.» no cabe: %s", lang, L["%.1f/h"])
    -- «~99.9/h» y «~14g 47s/h» (el peor caso de cada una), en las dos formas de la tabla
    local rate = "~" .. FarmUI.RateText(99.94)
    local value = "~" .. string.format(L["%s/h"], "14" .. COIN .. " 47" .. COIN)
    for _, cols in ipairs({ loot, lootDrop }) do
      expect(TextW(rate) <= cols[2][2], "[%s] «%s» (%.0f px) no cabe en «/h» (%d)", lang, rate, TextW(rate), cols[2][2])
      expect(TextW(value) <= cols[4][2], "[%s] «%s» (%.0f px) no cabe en «Valor/h» (%d)", lang, value, TextW(value), cols[4][2])
    end
    -- Las criaturas en la columna: «123 despojos» y «12.3/h»
    for _, t in ipairs({ string.format(L["%d despojos"], 123), FarmUI.RateText(12.34) }) do
      expect(TextW(t) <= mobs[3][2], "[%s] «%s» (%.0f px) no cabe en la columna de las criaturas (%d)", lang, t, TextW(t), mobs[3][2])
    end
  end
  ES.lang = "es"
end)

test("fit-ui-texts: los botones del panel de farmeo, cada uno del ancho de su texto", function()
  Start()
  SlashCmdList.CRAFTERSJOURNAL("farm")
  local p = FarmUI.Panel()
  expect(p and p.start, "sin panel")
  -- (restore-farm-panel-stats: Empezar/Terminar, Reiniciar y Zonas a la vista)
  local total = 290 - 2 * 12 - 2 * 4
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES.lang = lang
    local L = ES.L
    for _, texts in ipairs({ { L["Empezar"] }, { L["Terminar"] } }) do
      p.start:SetText(texts[1])
      p.reset:SetText(L["Reiniciar"])
      p.zones:SetText(L["Zonas"])
      FarmUI.LayoutPanelButtons(p)
      local sum = 0
      for _, b in ipairs({ p.start, p.reset, p.zones }) do
        local w = rawget(b, "_width")
        sum = sum + w
        expect(w >= b:GetTextWidth() + 8, "[%s] «%s» (%d px) no cabe en su botón (%d)", lang, b:GetText(), b:GetTextWidth(), w)
      end
      expect(sum <= total, "[%s] los botones se salen del panel: %d > %d", lang, sum, total)
    end
  end
  ES.lang = "es"
end)

---------------------------------------------------------------------------
-- La nota del admin de un spot (farm-spot-note)
---------------------------------------------------------------------------
test("nota del spot: se lee de A3 sin espacios de más; vacía o que no es texto, nada", function()
  local c = Community(1)
  c.farms[1].note = "  Rodea el lago\n\n y vuelve  "
  expect_eq(ES.FarmData.Read().farms[1].note, "Rodea el lago y vuelve", "limpia")
  expect_eq(ES.FarmData.Spot((TANARIS + 1) .. ":mobs").note, "Rodea el lago y vuelve", "en el spot")
  for _, bad in ipairs({ "   ", 7, false }) do
    c.farms[1].note = bad
    expect_eq(ES.FarmData.Read().farms[1].note, nil, "nada con " .. tostring(bad))
  end
  c.farms[1].note = nil
  expect_eq(ES.FarmData.Read().farms[1].note, nil, "sin el campo")
end)

test("detalle: la nota sale bajo las cifras con la cita de la ruta; sin nota, no sale", function()
  Prices()
  local c = Community(1)
  c.farms[1].note = "Rodea el lago en sentido horario; de noche hay menos gente."
  local key = (TANARIS + 1) .. ":mobs"
  FarmUI.OpenDetail(key)
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect(d and d:IsShown(), "sin detalle")
  local row = d.noteView.rows[1]
  expect(d.noteHost:IsShown() and row and row:IsShown(), "sin la nota")
  -- La misma fila de cita que la ruta (ProfessionUI: line.quote): comillas y texto
  expect_eq(row.quote:GetText(), c.farms[1].note, "el texto")
  expect(row.quoteOpen:IsShown() and row.quoteClose:IsShown(), "sin las comillas")
  expect(not row.title:GetText() or row.title:GetText() == "", "sin título")
  -- En la columna de las cifras, debajo de la última
  local p = d.noteHost._points[1]
  local x, y = p[4], p[5]
  expect_eq(x, d.figX, "en la columna de la derecha")
  expect(y < -(21 * 4), "debajo de las cifras: %s", tostring(y))
  expect_eq(ES.UI.ListWidth(d.noteView), ES.UI.LIST_WIDTH - d.figX, "del ancho de la columna")
  -- Sin nota: no sale
  c.farms[1].note = nil
  FarmUI.CloseDetail()
  FarmUI.OpenDetail(key)
  expect(not d.noteHost:IsShown(), "sin nota, sin cita")
  for _, r in ipairs(d.noteView.rows) do expect(not r:IsShown(), "sin filas") end
  FarmUI.CloseDetail()
end)

test("farmeos del detalle: textos en los 4 idiomas (farm-detail-runs)", function()
  for _, key in ipairs({ "Por oro por hora", "Por fecha", "fuera de lo normal", "Media de 1 farmeo",
    "Media de %d farmeos", "Mejor farmeo", "Lo normal", "Farmeo %d de %d", "Nv %s" }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
      expect(ES.Locales[lang] and ES.Locales[lang][key], "falta «%s» en %s", key, lang)
    end
  end
end)

---------------------------------------------------------------------------
-- Hacia los 60 minutos y «Se busca» (farm-hour-progress)
---------------------------------------------------------------------------
test("panel: barra hacia los 60 min con el tiempo grabado; sin sesión no se ve (farm-hour-progress)", function()
  expect_eq(FarmUI.COUNTS_AFTER, 3600, "el umbral")
  -- (elevate-farm-ui, Bruno 12-16) Por vueltas: los minutos que faltan para la hora; al
  -- completarla, la barra vuelve a 0 y a la derecha sale «x1», luego «x2»…
  local p0 = FarmUI.HourProgress(0)
  expect_eq(p0.text, "Faltan 60 min para completar la hora", "a 0")
  expect_eq(p0.fill, 0, "a 0, vacía")
  expect(not p0.done and p0.badge == nil and p0.hours == 0, "a 0 ya lleva horas")
  local p59 = FarmUI.HourProgress(3599)
  expect_eq(p59.text, "Faltan 1 min para completar la hora", "a 59:59")
  expect_near(p59.fill, 3599 / 3600, 0.0001, "casi llena")
  local p60 = FarmUI.HourProgress(3600)
  expect_eq(p60.text, "Faltan 60 min para la siguiente hora", "a 60: vuelve a empezar")
  expect(p60.done and p60.fill == 0 and p60.badge == "x1" and p60.hours == 1, "a 60: a 0 y «x1»")
  local p90 = FarmUI.HourProgress(5400)
  expect(p90.fill == 0.5 and p90.badge == "x1" and p90.left == 30, "a 90 min: media barra y «x1»")
  local p150 = FarmUI.HourProgress(9000)
  expect(p150.fill == 0.5 and p150.badge == "x2", "a 150 min: «x2»")

  FarmUI.ShowPanel()
  local panel = FarmUI.Panel()
  FarmUI.RenderPanel()
  expect(not panel.progressText:IsShown() and not panel.progressBg:IsShown() and not panel.progressFill:IsShown(),
    "sin sesión se ve la barra")
  local cur = Start()
  FarmUI.RenderPanel()
  expect(panel.progressText:IsShown() and panel.progressBg:IsShown(), "con sesión no se ve")
  expect_eq(panel.progressText:GetText(), "Faltan 60 min para completar la hora", "al empezar")
  expect_eq(panel.progressBadge:GetText(), "", "sin horas hechas, sin «x»")
  -- 30 min y 29 más: 59 min grabados
  Wait(30 * 60)
  FarmUI.RenderPanel()
  expect_eq(panel.progressText:GetText(), "Faltan 30 min para completar la hora", "a los 30 min")
  Wait(29 * 60)
  FarmUI.RenderPanel()
  expect_eq(Farm.Elapsed(cur), 3540, "tiempo grabado")
  expect_eq(panel.progressText:GetText(), "Faltan 1 min para completar la hora", "a los 59 min")
  expect_near(panel.progress.fill, 3540 / 3600, 0.0001, "casi llena")
  expect(not panel.progress.done, "a los 59 min ya cuenta")
  Wait(60)
  FarmUI.RenderPanel()
  expect_eq(panel.progressText:GetText(), "Faltan 60 min para la siguiente hora", "a los 60 min")
  expect(panel.progress.done and panel.progress.fill == 0 and not panel.progressFill:IsShown(), "a los 60, la barra vuelve a 0")
  expect(panel.progressBadge:IsShown() and panel.progressBadge:GetText() == "x1", "«x1» a la derecha: %s", tostring(panel.progressBadge:GetText()))
  Wait(90 * 60)
  FarmUI.RenderPanel()
  expect_eq(panel.progressBadge:GetText(), "x2", "a las 2 h 30: «x2»")
  expect_eq(panel.progressText:GetText(), "Faltan 30 min para la siguiente hora", "y media hora de la tercera")
  expect(panel.progressFill:IsShown(), "media barra")
  -- La lista baja para dejar sitio a la fila; al parar, vuelve arriba
  local withSession = panel.insetTop
  Farm.Stop()
  FarmUI.RenderPanel()
  expect(not panel.progressText:IsShown() and not panel.progressBg:IsShown() and not panel.progressBadge:IsShown(), "tras parar se ve la barra")
  expect(panel.insetTop > withSession, "sin sesión la lista no sube")
  FarmUI.HidePanel()
end)

test("«Se busca» apagado: ninguna tarjeta ni detalle lo lleva, ni con pocas horas (farm-wanted-off)", function()
  expect_eq(FarmUI.WANTED_ENABLED, false, "«Se busca» sigue encendido")
  Prices()
  local key = ShortFarm({ weekly = false, hours = 0.5 })
  OpenPage("farm")
  local card = Card(key)
  expect(not FarmUI.Wanted(ES.FarmData.Spot(key)) and card.badge == nil and not card.wantedTag:IsShown(), "la tarjeta lleva «Se busca»")
  card:GetScript("OnClick")(card)
  expect(not ES:GetMainFrame().pages.farm.detail.badges.wanted:IsShown(), "el detalle lleva «Se busca»")
  FarmUI.CloseDetail()
end)

test("tarjeta: «Se busca» con menos de 2 horas; con 2 no; «de la semana» gana; en Mis farmeos nunca (farm-hour-progress)", function()
  -- (apagado por ahora, farm-wanted-off: aquí se enciende para ver que sigue funcionando al volver)
  FarmUI.WANTED_ENABLED = true
  Prices()
  local key = ShortFarm({ weekly = false, hours = 1.5 })
  OpenPage("farm")
  local card = Card(key)
  expect(card.wantedTag:IsShown(), "1,5 h sin «Se busca»")
  expect(card.wantedTag.text:GetText():find("Se busca", 1, true), "el texto: %s", card.wantedTag.text:GetText())
  ResetTooltip()
  card.wantedTag:GetScript("OnEnter")(card.wantedTag)
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find("Pocos datos todavía: un farmeo de 60 min aquí ayuda mucho.", 1, true), "tooltip:\n%s", tip)
  expect(not tip:find("1[,.]5") and not tip:find("hora", 1, true), "el tooltip lleva cifras de horas:\n%s", tip)
  card.wantedTag:GetScript("OnLeave")(card.wantedTag)
  -- su clic abre el detalle, como el resto de la tarjeta
  card.wantedTag:GetScript("OnClick")(card.wantedTag)
  expect_eq(FarmUI.view.detail, key, "el clic en la etiqueta no abre el detalle")
  FarmUI.CloseDetail()

  ShortFarm({ weekly = false, hours = 2 })
  ES:RenderFarm()
  expect(not Card(key).wantedTag:IsShown(), "2 h con «Se busca»")
  expect(not FarmUI.Wanted(ES.FarmData.Spot(key)), "Wanted con 2 h")

  ShortFarm({ weekly = true, hours = 1.5 })
  ES:RenderFarm()
  expect(FarmUI.Wanted(ES.FarmData.Spot(key)), "Wanted de la semana con 1,5 h")
  expect(not Card(key).wantedTag:IsShown() and Card(key).weekTag:GetText():find("de la semana", 1, true),
    "con las dos, no gana «de la semana»")

  -- Mis farmeos: tu sesión en el mismo sitio, sin etiqueta
  ShortFarm({ weekly = false, hours = 1.5 })
  Farm.DB().sessions[1] = Fake(1, TANARIS + 1, "skinning", { [LIGHT_LEATHER] = 10 })
  local page = ES:GetMainFrame().pages.farm
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  local mine = Card(key)
  expect(mine, "sin tu tarjeta")
  expect(not mine.wantedTag:IsShown(), "tu tarjeta lleva «Se busca»")
  for _, spot in ipairs(ES.FarmData.Spots({ source = "own" })) do
    expect(not FarmUI.WantedTag(spot), "un spot tuyo con «Se busca»: %s", spot.key)
  end
  page.dash.spots:GetScript("OnClick")(page.dash.spots)
  FarmUI.WANTED_ENABLED = false
end)

test("ayuda «?»: la última línea dice que cada hora completa cuenta (farm-hour-progress, elevate-farm-ui)", function()
  local lines = FarmUI.HelpLines()
  expect_eq(lines[#lines], "Cada hora completa cuenta: la barra vuelve a empezar y suma x1, x2…", "última línea")
  ES:SetLanguage("en")
  lines = FarmUI.HelpLines()
  expect_eq(lines[#lines], "Every full hour counts: the bar starts over and adds x1, x2…", "en inglés")
  ES:SetLanguage("es")
end)

test("textos de farm-hour-progress: en los 4 idiomas, sin membresía, pagos, días ni web", function()
  local KEYS = { "Faltan %d min para completar la hora", "Faltan %d min para la siguiente hora", "Se busca",
    "Pocos datos todavía: un farmeo de 60 min aquí ayuda mucho.", "Cada hora completa cuenta: la barra vuelve a empezar y suma x1, x2…" }
  local BAD = { "membres", "member", "mitglied", "adhésion", "abonn", "pago", "pay", "zahl", "paie", "€", "web", "http",
    "www", "%.com", "día", "day", "tag", "jour", "premi", "prize", "reward", "belohn", "récomp",
    "\208\191\208\190\208\180\208\191\208\184\209\129", "\208\190\208\191\208\187\208\176\209\130", "\208\180\208\189" }
  for _, key in ipairs(KEYS) do
    local texts = { es = key }
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
      texts[lang] = ES.Locales[lang] and ES.Locales[lang][key]
      expect(texts[lang], "falta «%s» en %s", key, lang)
    end
    for lang, text in pairs(texts) do
      local low = text:lower()
      for _, bad in ipairs(BAD) do
        expect(not low:find(bad), "%s: «%s» lleva «%s»", lang, text, bad)
      end
      if lang == "ru" then expect(not text:find("·", 1, true), "ru: «·» no está en la fuente rusa: %s", text) end
    end
  end
end)

test("ningún texto de la comunidad, en ningún idioma, habla de membresía, pagos ni la web (farm-hour-progress)", function()
  local BAD = { "membres", "member", "mitglied", "adhésion", "abonn", "suscrip", "subscri", "pago", "pay", "zahl",
    "paie", "€", "web", "http", "www", "%.com", "\208\191\208\190\208\180\208\191\208\184\209\129", "\208\190\208\191\208\187\208\176\209\130" }
  local langs = { "es", "en", "de", "fr", "ru" }
  -- (farm-more-on-web, Bruno 12-18: el aviso de que faltan sí nombra la web, para que no parezca roto; sin enlace)
  local WEB_OK = { ["web"] = true }
  local function Check(lang, text)
    local low = text:lower()
    local webLine = low:find("web", 1, true) and (low:find("semana", 1, true) or low:find("week", 1, true) or low:find("woche", 1, true) or low:find("semaine", 1, true))
    for _, bad in ipairs(BAD) do
      if not (webLine and WEB_OK[bad]) then expect(not low:find(bad), "%s: «%s» lleva «%s»", lang, text, bad) end
    end
  end
  for _, key in ipairs(FarmUI.COMMUNITY_TEXTS) do
    for _, lang in ipairs(langs) do
      Check(lang, lang == "es" and key or (ES.Locales[lang] and ES.Locales[lang][key] or key))
    end
  end
  -- Lo que se ve de verdad: «47 más» y «1 más», en cada idioma
  for _, lang in ipairs(langs) do
    ES:SetLanguage(lang)
    for _, total in ipairs({ 50, 4 }) do
      Community(3, { total = total })
      local notes = 0
      for _, line in ipairs(FarmUI.CommunityLines()) do
        if line.note then notes = notes + 1 Check(lang, line.title) end
      end
      expect_eq(notes, 1, lang .. ": el aviso de los que faltan")
    end
  end
  ES:SetLanguage("es")
end)


test("un spot tuyo que también es de la comunidad: en Mis farmeos, tus runs; en Spots, las de la comunidad (farm-mine-like-spots)", function()
  Prices()
  local many = {}
  for i = 1, 5 do many[i] = RawSample(i, i * 100, i) end
  local f = WithSamples(many)
  local key = f.mapID .. ":" .. f.activity
  Farm.DB().sessions[1] = Fake(1, f.mapID, f.activity, { [LIGHT_LEATHER] = 3 }, 0, 3600)
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  FarmUI.OpenDetail(key)
  local d = page.detail
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 5", "Spots de farmeo: las de la comunidad")
  expect(not d.runDelete:IsShown(), "«Borrar» en una muestra de la comunidad")
  local m = FarmUI.Detail(key, "mine")
  expect_eq(m.source, "own", "en Mis farmeos, solo lo tuyo")
  FarmUI.CloseDetail()
  page.dash.mine:GetScript("OnClick")(page.dash.mine)
  FarmUI.OpenDetail(key)
  expect_eq(d.runTitle:GetText(), "Farmeo 1 de 1", "Mis farmeos: tu run")
  expect(d.runDelete:IsShown(), "sin «Borrar» en tu run")
  local text = DetailText()
  expect(text:find("Media de 1 farmeo", 1, true), "tu media:\n%s", text)
  expect(not text:find("Tu oro por hora", 1, true), "«Tu oro por hora» repetido con la casilla")
  FarmUI.CloseDetail()
  FarmUI.view.mode = "spots"
end)

---------------------------------------------------------------------------
-- Dónde matas (farm-run-kill-map): A1 acts.kills, las muestras y el mapa del detalle
---------------------------------------------------------------------------
test("dónde matas: una terna por criatura y ventana, en milésimas; sin posición nada; llena, la mitad", function()
  SetPlayerMap(TANARIS)
  C_Map.GetPlayerMapPosition = function(m, u) if m == TANARIS and u == "player" then return { GetXY = function() return 0.4123, 0.6 end } end end
  local cur = Start()
  Loot({ { LINEN, 1 } })
  Loot({ { LIGHT_LEATHER, 2 } }, { spell = SKINNING })
  Loot({ { COPPER_ORE, 3 } }, { spell = MINING, guid = NODE })
  local a = Act(cur, TANARIS, "mobs")
  expect_eq(table.concat(a.kills, ","), "412,600,5419", "x, y en milésimas y el npcID")
  expect_eq(table.concat(Act(cur, TANARIS, "skinning").kills, ","), "412,600,5419", "el desuello también")
  expect_eq(Act(cur, TANARIS, "mining").kills, nil, "la veta no")
  -- Botín en área: una terna por criatura, en el mismo sitio
  LOOT.slots = { { itemID = LINEN, qty = 1, guid = CREATURE }, { itemID = SILK, qty = 1, guid = "Creature-0-1-0-0-5420-0000000003" } }
  FireEvent("LOOT_READY", true)
  ChatLoot(LINEN, 1)
  ChatLoot(SILK, 1)
  FireEvent("LOOT_CLOSED")
  expect_eq(#a.kills, 9, "dos ternas más")
  -- Sin coger nada, ni la muerte; sin posición (cueva), el despojo cuenta y la muerte no
  Loot({ { LINEN, 1 } }, { take = false })
  expect_eq(#a.kills, 9, "sin coger nada")
  Wait(10)
  C_Map.GetPlayerMapPosition = function() return nil end
  Loot({ { LINEN, 1 } })
  expect_eq(a.mobs[5419], 3, "el despojo cuenta")
  expect_eq(#a.kills, 9, "sin posición no hay muerte")
  -- Llena: una de cada dos
  local max = Farm.KILLS_MAX
  Farm.KILLS_MAX = 4
  C_Map.GetPlayerMapPosition = function() return { GetXY = function() return 0.9, 0.1 end } end
  Loot({ { LINEN, 1 } })
  Farm.KILLS_MAX = max
  expect_eq(#a.kills / 3, 2, "con 4, la 1 y la 3")
  expect_eq(a.kills[1], 412, "la primera sigue")
  -- Se guarda con la sesión (A1)
  Wait(100)
  local s = Farm.Stop()
  expect_eq(#s.segs[1].acts.mobs.kills, 6, "en la sesión guardada")
end)

test("dónde matas: tus runs y las muestras de A3 llevan sus muertes; las ternas rotas se saltan, como mucho 60", function()
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mobs", { [LINEN] = 4 }, 0, 3600)
  farm.sessions[1].segs[1].acts.mobs.kills = { 100, 200, 5419, 300, 400, 5420 }
  farm.sessions[2] = Fake(2, TANARIS, "mobs", { [LINEN] = 2 }, 0, 3600)
  local runs = Farm.SpotRuns(TANARIS, "mobs")
  expect_eq(#runs.samples, 2, "dos runs")
  expect_eq(table.concat(runs.samples[2].kills, ","), "100,200,5419,300,400,5420", "la 1, con las suyas")
  expect_eq(runs.samples[1].kills, nil, "la 2, sin")
  local kills = { 1, 2, 3, -1, 5, 6, 1001, 1, 2, 4.5, 1, 2, 7, 8, 0, "x", 1, 2, 9, 9, 9 }
  local s = ES.FarmData.Sample({ day = 0, level = 50, seconds = 3600, moneyPerHour = 1, items = {}, kills = kills })
  expect_eq(table.concat(s.kills, ","), "1,2,3,9,9,9", "solo las ternas buenas")
  local many = {}
  for i = 1, 100 do many[#many + 1], many[#many + 2], many[#many + 3] = i, i, 1 end
  s = ES.FarmData.Sample({ day = 0, level = 50, seconds = 3600, moneyPerHour = 1, items = {}, kills = many })
  expect_eq(#s.kills / 3, 60, "como mucho 60")
  expect_eq(ES.FarmData.Sample({ day = 0, level = 50, seconds = 3600, moneyPerHour = 1, items = {}, kills = "x" }).kills, nil, "rota: sin")
end)

test("detalle: el mapa enseña las muertes del farmeo del visor y cambia con él; sin muertes, los sitios y la nota", function()
  Prices()
  Spawns()
  MapArt()
  ES.Data.FarmSpawns[TANARIS].npc[777] = { "Sand Skitterer", 40, 41, { 0.7, 0.7 } }
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  local farm = Farm.DB()
  farm.sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 10)
  farm.sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 2 }
  farm.sessions[1].segs[1].acts.mobs.kills = { 100, 200, BASILISK, 150, 250, BASILISK }
  farm.sessions[2] = Looted(2, TANARIS, "mobs", { [LINEN] = 4 }, 10)
  farm.sessions[2].segs[1].acts.mobs.mobs = { [BASILISK] = 1, [777] = 1 }
  farm.sessions[2].segs[1].acts.mobs.kills = { 800, 700, BASILISK, 810, 710, 777 }
  farm.sessions[3] = Looted(3, TANARIS, "mobs", { [LINEN] = 1 }, 10)
  farm.sessions[3].segs[1].acts.mobs.mobs = { [BASILISK] = 3 }
  ES.db.farmPaths = { fake1 = { [TANARIS] = { 0.1, 0.1, 0.2, 0.2 } }, fake2 = { [TANARIS] = { 0.8, 0.8, 0.9, 0.9 } } }
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  -- Farmeo 1 (el de más oro): sus dos muertes del basilisco, no su sitio de aparición (0.4, 0.6)
  FarmUI.RunIndex(1)
  expect_eq(d.pinsShown, 2, "dos muertes")
  expect_near(d.pins[1].x, 0.1, 0.0001, "la primera, en su sitio")
  expect_near(d.pins[2].y, 0.25, 0.0001, "la segunda, en el suyo")
  expect_eq(d.pins[1].mob.name, "Basilisco Cristaldermo", "del basilisco (en español, farm-qa-fixes 4)")
  expect(d.mapNote:GetText():find("dónde se mató cada bicho en este farmeo", 1, true), "nota: %s", d.mapNote:GetText())
  expect_eq(#d.model.paths, 1, "solo el recorrido de esa sesión")
  expect_eq(d.model.paths[1].points[1], 0.1, "el suyo")
  -- El Sand Skitterer no lo mató en este farmeo: en la lista, sin puntos y lo dice
  local skitter
  for _, m in ipairs(d.model.mobs) do if m.id == 777 then skitter = m end end
  expect(skitter and skitter.notInRun and #skitter.points == 0, "el Sand Skitterer, fuera de este farmeo")
  -- Farmeo 2: las suyas (una de cada bicho), de colores distintos
  FarmUI.RunIndex(2)
  expect_eq(d.pinsShown, 2, "dos muertes")
  local seen = {}
  for i = 1, d.pinsShown do seen[d.pins[i].mob.id] = d.pins[i].x end
  expect_near(seen[BASILISK], 0.8, 0.0001, "el basilisco del 2")
  expect_near(seen[777], 0.81, 0.0001, "el Sand Skitterer del 2")
  expect(d.pins[1].mob.color ~= d.pins[2].mob.color, "cada bicho, su color")
  expect_eq(d.model.paths[1].points[1], 0.8, "el recorrido del 2")
  -- Farmeo 3 (de antes): los sitios de aparición y la nota
  FarmUI.RunIndex(3)
  expect_eq(d.pinsShown, 2, "el sitio del basilisco y el del Sand Skitterer")
  expect(d.mapNote:GetText():find("Puntos de aparición de los bichos", 1, true), "nota: %s", d.mapNote:GetText())
  expect_eq(#d.model.paths, 0, "sin recorrido guardado de esa sesión")
  FarmUI.CloseDetail()
end)
test("detalle: se abre siempre arriba del todo; al volver, las tarjetas siguen donde estaban (Bruno 12-18)", function()
  Prices()
  Spawns()
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mining", { [COPPER_ORE] = 5 }, 5)
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mobs", { [LINEN] = 5 }, 5)
  OpenPage("farm")
  local scroll = ES:GetMainFrame().pages.farm.listScroll
  expect(scroll, "sin la barra de la página")
  -- En las tarjetas, bajado un poco: el detalle sale arriba
  scroll:SetVerticalScroll(120)
  FarmUI.OpenDetail(TANARIS .. ":mining")
  expect_eq(scroll:GetVerticalScroll(), 0, "el detalle, arriba")
  -- Bajas en el detalle y vuelves: las tarjetas donde estaban
  scroll:SetVerticalScroll(300)
  FarmUI.CloseDetail()
  expect_eq(scroll:GetVerticalScroll(), 120, "las tarjetas, donde estaban")
  -- Otro detalle: arriba, no por donde ibas en el anterior
  FarmUI.OpenDetail(TANARIS .. ":mining")
  scroll:SetVerticalScroll(300)
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  expect_eq(scroll:GetVerticalScroll(), 0, "el otro detalle, arriba")
  -- Cambiar de farmeo en el visor no sube la página
  scroll:SetVerticalScroll(200)
  FarmUI.RunIndex(1)
  expect_eq(scroll:GetVerticalScroll(), 200, "el visor no mueve la página")
  FarmUI.CloseDetail()
  expect_eq(scroll:GetVerticalScroll(), 120, "y al volver, las tarjetas donde estaban")
end)
test("farmeo de antes: una zona aproximada, los sitios más cercanos al más denso (Bruno 12-18)", function()
  local FD = ES.FarmData
  -- Un grupo de 5 al sur (0.5, 0.9) y 3 sueltos por el mapa
  local pts = { { x = 0.1, y = 0.1 }, { x = 0.5, y = 0.9 }, { x = 0.52, y = 0.9 }, { x = 0.9, y = 0.2 },
    { x = 0.5, y = 0.92 }, { x = 0.48, y = 0.88 }, { x = 0.51, y = 0.91 }, { x = 0.3, y = 0.5 } }
  expect_eq(table.concat(FD.ApproxPick(pts, 5), ","), "2,3,5,6,7", "los cinco del sur")
  expect_eq(#FD.ApproxPick(pts, 20), 8, "con menos sitios que muertes, todos")
  expect_eq(FD.ApproxCount(3600, 20), 20, "1 h a 20/h")
  expect_eq(FD.ApproxCount(600, 20), FD.APPROX_MIN, "como poco 6")
  expect_eq(FD.ApproxCount(36000, nil), FD.APPROX_MAX, "como mucho 60; sin despojos/h, 30/h")
  -- En el detalle: un farmeo sin muertes pinta solo esa zona y lo dice
  Prices()
  Spawns()
  MapArt()
  local flat = {}
  for _, p in ipairs(pts) do flat[#flat + 1], flat[#flat + 2] = p.x, p.y end
  ES.Data.FarmSpawns[TANARIS].npc[BASILISK][4] = flat
  SetMapInfo(TANARIS, "Tanaris", 3, 1414)
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 5, 900)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 5 }
  FarmUI.OpenDetail(TANARIS .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  expect_eq(d.pinsShown, 6, "15 min a 20 despojos/h = 5, como poco 6")
  for i = 1, d.pinsShown do expect(d.pins[i].y > 0.4 or d.pins[i].x == 0.3, "pin %d lejos de la zona: %s, %s", i, d.pins[i].x, d.pins[i].y) end
  expect(d.mapNote:GetText():find("Puntos de aparición de los bichos", 1, true), "nota: %s", d.mapNote:GetText())
  FarmUI.CloseDetail()
end)
-- farm-kill-counts (Bruno 12-18): los bichos matados, en total y por hora, en todo el farmeo
test("bichos matados: panel de sesión, cifras de la ficha y línea de cada farmeo (farm-kill-counts)", function()
  -- Lo que cuenta: los cadáveres de `mobs` (sin `mobs`, sus despojos); despellejar no suma otra vez
  expect_eq(Farm.KillCount("mobs", { loots = 7, mobs = { [1] = 3, [2] = 2 } }), 5, "la suma de mobs")
  expect_eq(Farm.KillCount("mobs", { loots = 7 }), 7, "sesión de antes: sus despojos")
  expect_eq(Farm.KillCount("skinning", { loots = 7, mobs = { [1] = 7 } }), 0, "despellejar no es otra muerte")
  expect_eq(FarmUI.KillsText(12, 1800), "12 bichos (24/h)", "total y por hora")
  expect_eq(FarmUI.KillsText(3, 30), "3 bichos", "sin minuto, solo el total")
  expect_eq(FarmUI.KillsText(0, 1800), nil, "sin bichos, nada")
  for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
    for _, k in ipairs({ "Bichos por hora", "Tus bichos", "%d bichos", "%d bichos (%d/h)" }) do
      expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang)
    end
  end
  -- Panel: a la derecha del oro por hora
  ITEM_INFO[LINEN] = { name = "Linen Cloth", sell = 20 }
  local cur = Start()
  FarmUI.ShowPanel()
  local p = FarmUI.Panel()
  Wait(1800)
  Loot({ { LINEN, 1 } })
  Wait(10)
  Loot({ { LIGHT_LEATHER, 1 } }, { spell = SKINNING })
  Wait(10)
  Loot({ { LINEN, 1 } })
  FarmUI.RenderPanel()
  expect_eq(Farm.SessionKills(cur), 2, "dos bichos (el desuello no suma)")
  expect(p.stats.kills.value:IsShown() and p.stats.kills.value:GetText():find("^2 "), "panel: %s", p.stats.kills.value:GetText())
  Farm.Stop()
  FarmUI.RenderPanel()
  expect(not p.stats.kills.value:IsShown(), "sin sesión no se ve")
  FarmUI.HidePanel()
  -- Ficha y visor: «Bichos por hora» en vez de «Despojos por hora», tu total y los de cada farmeo
  Farm.DB().sessions = {}
  Prices()
  Spawns()
  Farm.DB().sessions[1] = Looted(1, TANARIS, "mobs", { [LINEN] = 8 }, 6, 1800)
  Farm.DB().sessions[1].segs[1].acts.mobs.mobs = { [BASILISK] = 6 }
  Farm.DB().sessions[2] = Looted(2, TANARIS, "mobs", { [LINEN] = 4 }, 4, 3600)
  local m = FarmUI.Detail(TANARIS .. ":mobs", "mine")
  local labels = {}
  for _, r in ipairs(FarmUI.FigureRows(m)) do labels[r[1]] = r[2] end
  expect_eq(labels["Despojos por hora"], nil, "sin la cifra repetida")
  expect_eq(labels["Bichos por hora"], "7", "10 bichos en 1,5 h")
  expect_eq(labels["Tus bichos"], "10", "tu total")
  local runs = Farm.SpotRuns(TANARIS, "mobs")
  expect_eq(runs.samples[1].killed, 4, "la más nueva, sin mobs: sus despojos")
  expect_eq(runs.samples[2].killed, 6, "la otra")
  local rows = ES.FarmData.Runs(runs).rows
  local line = ""
  for _, r in ipairs(rows) do line = line .. FarmUI.RunInfo(r) .. "\n" end
  expect(line:find("4 bichos (4/h)", 1, true) and line:find("6 bichos (12/h)", 1, true), "líneas: %s", line)
  -- Los de la comunidad: el campo `killed` de A3, opcional; roto, fuera
  expect_eq(ES.FarmData.Sample({ day = 1, level = 60, seconds = 3600, moneyPerHour = 1, killed = 40 }).killed, 40, "killed")
  for _, bad in ipairs({ -1, 1.5, "x" }) do
    expect_eq(ES.FarmData.Sample({ day = 1, level = 60, seconds = 3600, moneyPerHour = 1, killed = bad }).killed, nil, "roto: " .. tostring(bad))
  end
  -- (one-spot-per-dungeon) desollar en la misma zona va al mismo farmeo y no es otra muerte: ni sus botines ni su tiempo
  Farm.DB().sessions[3] = Looted(3, TANARIS, "skinning", { [LIGHT_LEATHER] = 8 }, 6, 1800)
  labels = {}
  for _, r in ipairs(FarmUI.FigureRows(FarmUI.Detail(TANARIS .. ":mobs", "mine"))) do labels[r[1]] = r[2] end
  expect_eq(labels["Bichos por hora"], "7", "desollar no suma bichos por hora")
  expect_eq(labels["Tus bichos"], "10", "ni bichos matados")
  local mixed = Farm.SpotRuns(TANARIS, "mobs")
  expect_eq(#mixed.samples, 3, "pero su farmeo sale con los otros")
  expect_eq(mixed.samples[1].killed, nil, "sin decir cuántos mató")
end)
-- farm-dungeon-resets (Bruno 12-18): reinicios y límite de 5 instancias por hora, solo dentro de una mazmorra
test("mazmorra: reinicios y límite de instancias en el panel, solo dentro (farm-dungeon-resets)", function()
  INSTANCE_RESET_SUCCESS = "%s has been reset."
  ES.db.dungeonLock = nil
  -- Fuera de una mazmorra, nada
  local cur = Farm.Start()
  FarmUI.ShowPanel()
  local p = FarmUI.Panel()
  FarmUI.RenderPanel()
  expect_eq(Farm.DungeonStatus(), nil, "fuera, sin estado")
  expect(not p.dungeon:IsShown(), "fuera se ve la línea de la mazmorra")
  local outsideInset = p.insetTop
  -- Dentro: una entrada (instancia nueva)
  EnterZF()
  FarmUI.RenderPanel()
  local st = Farm.DungeonStatus()
  expect(st and st.used == 1 and st.resets == 0 and st.freeIn == nil, "primera entrada: %s", st and st.used)
  expect(p.dungeon:IsShown() and p.dungeon:GetText():find("Reinicios 0", 1, true) and p.dungeon:GetText():find("Instancias 1/5", 1, true),
    "línea: %s", tostring(p.dungeon:GetText()))
  expect(p.insetTop < outsideInset, "la lista no baja para hacer sitio")
  -- Salir y volver sin reiniciar: la misma instancia, no cuenta
  Wait(60) LeaveZF() Wait(30) EnterZF()
  expect_eq(Farm.DungeonStatus().used, 1, "volver sin reiniciar no gasta otra")
  -- Reiniciar (mensaje del juego) y volver: otra instancia y un reinicio; otro mensaje del chat no cuenta
  LeaveZF()
  FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
  FireEvent("CHAT_MSG_SYSTEM", "Bruno has come online.")
  EnterZF()
  st = Farm.DungeonStatus()
  expect(st.used == 2 and st.resets == 1, "tras reiniciar: %d entradas, %d reinicios", st.used, st.resets)
  -- Con el límite lleno, cuánto falta para la primera
  for _ = 1, 3 do
    Wait(60) LeaveZF()
    FireEvent("CHAT_MSG_SYSTEM", "Zul'Farrak has been reset.")
    EnterZF()
  end
  FarmUI.RenderPanel()
  st = Farm.DungeonStatus()
  expect(st.used == 5 and st.resets == 4 and st.freeIn and st.freeIn > 0 and st.freeIn < 3600, "límite: %d, libre en %s", st.used, tostring(st.freeIn))
  expect(p.dungeon:GetText():find("Instancias 5/5", 1, true) and p.dungeon:GetText():find("libre en", 1, true), "línea: %s", p.dungeon:GetText())
  -- Pasada la hora, sale la primera
  Wait(3600)
  expect(Farm.DungeonStatus().used < 5, "pasada la hora sigue lleno")
  -- Al salir, la línea se va y la lista sube
  LeaveZF()
  FarmUI.RenderPanel()
  expect(not p.dungeon:IsShown() and p.insetTop == outsideInset, "fuera sigue la línea")
  for _, k in ipairs({ "Reinicios %d", "Instancias %d/%d", "libre en %s" }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
  Farm.Stop()
  FarmUI.HidePanel()
  IN_INSTANCE, INSTANCE = false, nil
end)

---------------------------------------------------------------------------
-- (farm-filters, Bruno 12-19) Filtros de clase, sitio y objeto; iconos de clase y firma del farmeo
---------------------------------------------------------------------------
local function ResetFilters()
  FarmUI.view.class, FarmUI.view.place, FarmUI.view.search, FarmUI.view.mode, FarmUI.view.bracket = nil, nil, nil, "spots", 0
  FarmUI.view.activity, FarmUI.view.detail = nil, nil
end

-- Dos spots: Tanaris+1 de pícaros y magos (3 + 2), Tanaris+2 de mazmorra (-209) de sacerdote
local function ClassCommunity()
  Prices()
  local c = Community(2)
  local s = {}
  for i = 1, 5 do
    s[i] = RawSample(i, 1000 * i, 10, { class = i <= 3 and "ROGUE" or "MAGE", name = i == 1 and "Thrall" or nil })
  end
  c.farms[1].samples = s
  c.farms[2].mapID = -209
  c.farms[2].samples = { RawSample(1, 500, 5, { class = "PRIEST" }) }
  return c
end

test("A3: class y name de cada muestra y classes del farmeo; lo roto se salta (farm-filters)", function()
  local c = ClassCommunity()
  c.farms[1].samples[2].class = "JEDI"
  c.farms[1].samples[3].name = "Mal Nombre"
  local f = ES.FarmData.Read().farms
  expect_eq(f[1].samples[1].class, "ROGUE", "clase")
  expect_eq(f[1].samples[1].name, "Thrall", "nombre")
  expect_eq(f[1].samples[2].class, nil, "clase rota")
  expect_eq(f[1].samples[3].name, nil, "nombre con espacio")
  -- Sin `classes`, contadas de las muestras: la que más primero
  expect_eq(f[1].classes[1][1] .. f[1].classes[1][2] .. f[1].classes[2][1] .. f[1].classes[2][2], "ROGUE2MAGE2", "contadas (empate: en el orden de las clases)")
  -- Con `classes`, las del archivo (todas las sesiones, no solo las 30 muestras)
  c.farms[1].classes = { { "ROGUE", 40 }, { "MAGE", 7 }, { "NOPE", 3 }, { "DRUID", -1 } }
  f = ES.FarmData.Read().farms
  expect_eq(#f[1].classes, 2, "solo las buenas")
  expect_eq(f[1].classes[1][2], 40, "del archivo")
  expect_eq(ES.FarmData.CharName("Ñandú-Player-1-0001"), "Ñandú", "nombre con tildes, sin la clave")
  expect_eq(ES.FarmData.CharName("A"), nil, "una letra")
  expect_eq(ES.FarmData.CharName("Abc1"), nil, "con números")
  expect_eq(ES.FarmData.CharName(7), nil, "no es texto")
  ResetFilters()
end)

test("filtro de clase: deja los spots de esa clase y cuenta solo sus farmeos, con su mediana (farm-filters)", function()
  ClassCommunity()
  local all = ES.FarmData.Spots({ source = "community" })
  expect_eq(#all, 2, "sin clase, todos")
  local mage = ES.FarmData.Spots({ source = "community", class = "MAGE" })
  expect_eq(#mage, 1, "solo el de magos")
  expect_eq(mage[1].classCount, 2, "dos farmeos de mago")
  expect_eq(mage[1].perHour, ES.FarmData.MedianPerHour(ES.FarmData.Read().farms[1], "MAGE"), "la mediana de los de mago")
  expect(mage[1].perHour ~= all[1].perHour or all[1].key ~= mage[1].key, "la mediana de todos")
  expect_eq(#ES.FarmData.Spots({ source = "community", class = "WARLOCK" }), 0, "ninguno de brujo")
  expect_eq(#ES.FarmData.Spots({ source = "community", class = "JEDI" }), 2, "una clase que no existe no filtra")
  ResetFilters()
end)

test("filtro de sitio: mundo abierto o mazmorras (farm-filters)", function()
  ClassCommunity()
  local open = ES.FarmData.Spots({ source = "community", place = "open" })
  local dun = ES.FarmData.Spots({ source = "community", place = "dungeon" })
  expect(#open == 1 and open[1].mapID > 0, "mundo abierto")
  expect(#dun == 1 and dun[1].mapID == -209, "mazmorras")
  ResetFilters()
end)

test("buscar objeto: quedan los spots donde cae, el objeto primero; sin mayúsculas y en el idioma del juego (farm-filters)", function()
  ClassCommunity()
  local hits = ES.FarmData.Spots({ source = "community", search = "  thick HIDE " })
  expect_eq(#hits, 2, "los dos tienen Thick Hide")
  for _, s in ipairs(hits) do
    expect(s.match and s.match[8169], "marcado")
    expect_eq(s.items[1].itemID, 8169, "el buscado, primero")
  end
  expect_eq(#ES.FarmData.Spots({ source = "community", search = "lotus" }), 0, "nada")
  expect_eq(#ES.FarmData.Spots({ source = "community", search = "t" }), 2, "con una letra no busca")
  ResetFilters()
end)

test("la pestaña: clase por defecto todas, aunque haya clases; el desplegable con las 9 clases, su icono y su nombre (farm-filters, farm-class-all)", function()
  ClassCommunity()
  ResetFilters()
  FarmUI.view.bracket = 0
  local old = CLASS
  CLASS = "ROGUE"
  -- (farm-class-all, Bruno 12-20) sin elegir, todas: no la de tu personaje (como la web)
  expect_eq(FarmUI.Class(), nil, "por defecto, todas aunque seas pícaro")
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  expect(dash.class:IsShown() and dash.search:IsShown(), "la segunda fila")
  expect_eq(dash.class.text:GetText(), "Todas las clases", "el botón, por defecto")
  expect_eq(#FarmUI.Spots(), 2, "por defecto, todos")
  -- Elegir pícaro: solo los suyos
  for _, b in ipairs(dash.classMenu.options) do
    if b.value == "ROGUE" then b:GetScript("OnClick")(b) end
  end
  expect_eq(FarmUI.Class(), "ROGUE", "elegida")
  expect(dash.class.text:GetText():find("Pícaro", 1, true), "dice la clase: %s", dash.class.text:GetText())
  expect(dash.class.text:GetText():find("UI-CHARACTERCREATE-CLASSES", 1, true), "con su icono")
  expect_eq(#FarmUI.Spots(), 1, "solo los de pícaro")
  expect_eq(#dash.classMenu.options, 10, "todas y las 9")
  -- Cada clase: su icono (un trozo distinto de la hoja) y su nombre, en todos los idiomas
  local seen = {}
  for i, c in ipairs(ES.FarmData.CLASSES) do
    local b = dash.classMenu.options[i + 1]
    expect_eq(b.value, c, "orden")
    local icon = FarmUI.ClassIconText(c)
    expect(icon ~= "" and not seen[icon], "icono de %s", c)
    seen[icon] = true
    expect(b.label:find(icon, 1, true) and b.label:find(FarmUI.ClassName(c), 1, true), "%s: %s", c, b.label)
  end
  local es = { "Guerrero", "Paladín", "Cazador", "Pícaro", "Sacerdote", "Chamán", "Mago", "Brujo", "Druida" }
  for _, k in ipairs(es) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
  -- El nombre del juego, si lo da
  LOCALIZED_CLASS_NAMES_MALE = { PRIEST = "Prêtre" }
  expect_eq(FarmUI.ClassName("PRIEST"), "Prêtre", "el del juego")
  expect_eq(FarmUI.ClassName("MAGE"), "Mago", "sin él, el del addon")
  LOCALIZED_CLASS_NAMES_MALE = nil
  -- «Todas las clases»
  dash.classMenu.options[1]:GetScript("OnClick")(dash.classMenu.options[1])
  expect_eq(FarmUI.Class(), nil, "todas")
  expect_eq(#FarmUI.Spots(), 2, "todos")
  expect_eq(dash.class.text:GetText(), "Todas las clases", "el botón")
  -- Sin clases en el archivo (app de antes), empieza en todas
  Community(2)
  FarmUI.view.class = nil
  expect_eq(FarmUI.Class(), nil, "sin clases: todas")
  CLASS = old
  for _, k in ipairs({ "Todas las clases", "Clase", "Buscar objeto o zona…",
    "Buscar objeto o zona", "Escribe parte del nombre de un objeto o de una zona.", "Ningún spot con «%s» con estos filtros.",
    "Ningún spot de %s con estos filtros. Prueba con «Todas las clases».", "Ningún spot de mazmorra todavía.",
    "Los spots que ha farmeado esa clase." }) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do expect(ES.Locales[lang][k], "falta «%s» en %s", k, lang) end
  end
  ResetFilters()
end)

test("pintar la pestaña lee el archivo de la comunidad una vez y cada precio una vez (farm-perf)", function()
  -- (Bruno 12-20: «por qué hay problemas de rendimiento en el farmeo») Cada FarmData.Read comprobaba
  -- todo el archivo y pintar la pestaña lo pedía unas 7 veces (Spots, el contador, HasClasses...)
  ClassCommunity()
  ResetFilters()
  FarmUI.view.bracket = 0
  local real = CraftersJournalCommunity
  local reads = 0
  CraftersJournalCommunity = setmetatable({}, { __index = function(_, k)
    if k == "farms" then reads = reads + 1 end
    return real[k]
  end })
  OpenPage("farm")
  expect(#FarmUI.Spots() == 2, "los dos spots")
  reads = 0
  ES:RenderFarm()
  local one = reads
  reads = 0
  ES:RenderFarm()
  expect_eq(reads, one, "lo mismo en cada pintado")
  expect(one > 0 and one <= 2, "una lectura por pintado (2 accesos a farms): %d", one)
  -- Dentro de un lote, lo mismo; fuera, se vuelve a leer (las pruebas y la app cambian el archivo)
  ES.FarmData.Batch(function()
    expect(ES.FarmData.Read() == ES.FarmData.Read(), "en el lote, la misma lectura")
    expect(ES.Farm.valueMemo, "en el lote, los precios recordados")
  end)
  expect(ES.FarmData.Read() ~= ES.FarmData.Read(), "fuera del lote, cada vez")
  expect_eq(ES.Farm.valueMemo, nil, "fuera del lote, sin recordar precios")
  -- Un error dentro del lote no lo deja abierto
  expect(not pcall(ES.FarmData.Batch, function() error("x") end), "el error sale")
  expect(ES.FarmData.Read() ~= ES.FarmData.Read() and ES.Farm.valueMemo == nil, "y el lote se cierra")
  CraftersJournalCommunity = real
  ResetFilters()
end)

test("tarjeta: los iconos de las clases que lo farmean y sus nombres en el tooltip (farm-filters)", function()
  local c = ClassCommunity()
  c.farms[1].classes = { { "ROGUE", 9 }, { "MAGE", 4 }, { "PRIEST", 2 }, { "DRUID", 1 }, { "SHAMAN", 1 } }
  ResetFilters()
  FarmUI.view.class = "all"
  OpenPage("farm")
  local key = (TANARIS + 1) .. ":mobs"
  local card = expect(Card(key), "sin tarjeta")
  expect_eq(card.classesShown, 3, "tres iconos")
  expect_eq(card.classIcons[1].class, "ROGUE", "la que más, primero")
  expect(card.classIcons[1]:IsShown() and card.classIcons[3]:IsShown(), "los iconos se ven")
  expect_eq(card.classMore:GetText(), "+2", "y las demás")
  ResetTooltip()
  card:GetScript("OnEnter")(card)
  local tip = table.concat(TOOLTIP, "\n")
  for _, cl in ipairs({ "Pícaro", "Mago", "Sacerdote", "Druida", "Chamán" }) do expect(tip:find(cl, 1, true), "%s en el tooltip:\n%s", cl, tip) end
  -- Con una clase elegida, cuántos farmeos son de ella
  FarmUI.view.class = "MAGE"
  ES:RenderFarm()
  card = expect(Card(key), "sin tarjeta de magos")
  expect_eq(card.farms:GetText(), "4 farmeos", "solo los de mago")
  -- Sin clases: sin iconos
  Community(1)
  FarmUI.view.class = "all"
  ES:RenderFarm()
  expect_eq(Card(key).classesShown, 0, "sin clases, sin iconos")
  ResetFilters()
end)

test("buscar en la pestaña; «Mazmorra» no es una actividad y ya no hay desplegable «Sitio» (farm-filters, farm-no-place-dropdown)", function()
  ClassCommunity()
  ResetFilters()
  FarmUI.view.class = "all"
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  for _, b in ipairs(dash.filters) do expect(b.activity ~= "dungeon", "el icono de Mazmorra sigue en las actividades") end
  -- (Bruno 12-20) con el icono de Mazmorra en la fila, el desplegable «Sitio» sobraba
  expect(dash.place == nil and dash.placeMenu == nil, "sigue el desplegable «Sitio»")
  for _, k in ipairs({ "Sitio", "Mundo abierto", "Todos los sitios", "En el mundo abierto o dentro de una mazmorra." }) do
    expect(not ES.Locales.en[k], "sobra la clave «%s»", k)
  end
  -- Buscar: escribir filtra y el objeto sale con el marco dorado
  dash.search:SetText("light leather")
  dash.search:GetScript("OnTextChanged")(dash.search)
  expect_eq(FarmUI.view.search, "light leather", "guardado")
  local card = expect(Card((TANARIS + 1) .. ":mobs"), "sin tarjeta")
  expect(card.items[1].match and card.items[1].glow:IsShown(), "el buscado brilla")
  expect(not card.items[2].match and not (card.items[2].glow and card.items[2].glow:IsShown()), "el otro no")
  dash.search:SetText("zzz")
  dash.search:GetScript("OnTextChanged")(dash.search)
  expect(dash.empty:IsShown() and dash.empty.text:GetText():find("zzz", 1, true), "vacío: %s", dash.empty.text:GetText())
  dash.search.clear:GetScript("OnClick")(dash.search.clear)
  dash.search:GetScript("OnTextChanged")(dash.search)
  expect_eq(FarmUI.view.search, nil, "vaciada")
  ResetFilters()
end)

test("la firma del farmeo en el visor: icono y nombre de la clase y el personaje; sin datos, sin hueco (farm-filters)", function()
  local sign = FarmUI.RunSignature({ class = "PRIEST", name = "Thrall" })
  expect(sign:find("Thrall", 1, true) and sign:find("Sacerdote", 1, true) and sign:find(FarmUI.ClassIconText("PRIEST"), 1, true), "firma: %s", sign)
  expect(sign:find("|cffffffff", 1, true), "el nombre en el color de su clase")
  expect(FarmUI.RunSignature({ class = "MAGE" }):find("Mago", 1, true), "sin nombre: icono y clase")
  expect(FarmUI.RunSignature({ name = "Thrall" }):find("Thrall", 1, true), "sin clase: el nombre")
  expect_eq(FarmUI.RunSignature({}), nil, "sin nada")
  local info = FarmUI.RunInfo({ class = "PRIEST", name = "Thrall", day = 1796000000, level = 60, seconds = 3600, perHour = 1000 })
  expect(info:find("Thrall", 1, true) == 1 or info:find("Thrall", 1, true), "en la línea del farmeo: %s", info)
  local plain = FarmUI.RunInfo({ day = 1796000000, level = 60, seconds = 3600, perHour = 1000 })
  expect(not plain:find("^|cff9d9d9d"), "sin firma, no empieza con un separador: %s", plain)
  -- Tus farmeos: el nombre de tu personaje (la clave «Nombre-GUID») y tu clase
  local farm = Farm.DB()
  farm.sessions[1] = Fake(1, TANARIS, "mining", { [COPPER_ORE] = 90 }, 0, 1800)
  farm.sessions[1].char = "Bruno-Player-1-00000001"
  local runs = Farm.SpotRuns(TANARIS, "mining")
  expect_eq(runs.samples[1].name, "Bruno", "tu nombre")
  expect_eq(runs.samples[1].class, "MAGE", "tu clase")
  ResetFilters()
end)
-- (Bruno 12-19: «el filtro de las clases no funciona … no veo el de 200 y pico gold») Con la app de antes
-- ningún farmeo trae clase: elegir una no esconde nada y el desplegable está apagado y lo explica
test("sin clases en los farmeos, elegir una clase no esconde ningún spot (farm-filters)", function()
  Community(2)
  ResetFilters()
  FarmUI.view.class = "PRIEST"
  expect_eq(FarmUI.Class(), nil, "no filtra")
  expect_eq(#FarmUI.Spots(), 2, "los dos siguen")
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  expect_eq(dash.class.text:GetText(), "Todas las clases", "dice todas")
  expect(dash.class.tipBody and dash.class.tipBody:find("próxima versión de la app", 1, true), "explica por qué")
  ResetFilters()
end)

-- (farm-filters) Los farmeos de mazmorra de la comunidad (mapID negativo) se tiraban al leer A3
test("A3: un farmeo de mazmorra de la comunidad (mapID negativo) se lee (farm-filters)", function()
  local c = Community(1)
  c.farms[1].mapID = -209
  expect_eq(#ES.FarmData.Read().farms, 1, "se lee")
  c.farms[1].mapID = -209.5
  expect_eq(#ES.FarmData.Read().farms, 0, "con decimales, no")
  ResetFilters()
end)

---------------------------------------------------------------------------
-- (Bruno 12-20) Arreglos de la pestaña: marcos que parpadeaban, dinero cortado en el visor,
-- el icono «Mazmorra» y buscar por zona
---------------------------------------------------------------------------
test("los marcos de calidad no vuelven al gris si el juego olvida un objeto un momento (farm-quality-flicker)", function()
  ResetFilters()
  Prices()
  Community(1)
  local key = (TANARIS + 1) .. ":mobs"
  OpenPage("farm")
  local page = ES:GetMainFrame().pages.farm
  local card = expect(Card(key), "sin tarjeta")
  if not card then return end
  local b = card.items[1]
  rawset(b.border, "SetColorTexture", function(self, r, g, bl, a) rawset(self, "_color", { r, g, bl, a }) end)
  local function Color() local t = rawget(b.border, "_color") or {} return table.concat(t, ",") end
  local quality = select(2, ES:GetItemData(b.itemID))
  if not expect(quality ~= nil, "el objeto de prueba no tiene calidad") then return end
  ES:RenderFarm()
  local before = Color()
  expect(before ~= "" and before ~= "0.4,0.4,0.4,0.9", "con su color de calidad: %s", before)
  -- Tras un escaneo de la AH el cliente olvida el objeto: GetItemInfo da nil un rato
  local real = ES.GetItemData
  ES.GetItemData = function(self, id) if id == b.itemID then return nil, nil, nil end return real(self, id) end
  ES:RenderFarm()
  ES.GetItemData = real
  expect_eq(Color(), before, "el marco sigue con su color")
  expect(not (page.pendingItemIDs and page.pendingItemIDs[b.itemID]), "no se queda esperándolo (no se repinta sin parar)")
  expect_eq(FarmUI.ItemQuality(b.itemID), quality, "la calidad recordada")
  ResetFilters()
end)

test("visor: el dinero por hora de «Monedas recogidas» y «Total» no se corta (farm-run-money-cut)", function()
  ResetFilters()
  Prices()
  -- 1 016 023 cobre por hora: «101 oro 60 plata», lo de la captura de Bruno
  WithSamples({ RawSample(1, 1016023, 0, { seconds = 3600, money = 1016023, items = { { LIGHT_LEATHER, 60, 60 } } }), RawSample(2, 1, 0) })
  FarmUI.OpenDetail((TANARIS + 1) .. ":mobs")
  OpenPage("farm")
  local d = ES:GetMainFrame().pages.farm.detail
  FarmUI.RunIndex(1)
  local cols = FarmUI.RunCols(ES.UI.LIST_WIDTH - 8)
  local function Fits(row, what)
    local fs = row.cols[3]
    local text = fs:GetText()
    -- (unos 6 px por letra; cada icono de moneda, como 2 letras: GetTextWidth de wow.lua)
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "WW")
    local w = select(2, plain:gsub("[^\128-\191]", "")) * 6
    expect(rawget(fs, "_width") >= w, "%s: «%s» (%d px) no cabe en %d px", what, text, w, rawget(fs, "_width"))
    expect(rawget(fs, "_width") > cols[3][2], "%s: sigue en el ancho de una cifra", what)
  end
  local money
  for _, row in ipairs(d.runRows) do if row:IsShown() and row.cols[1]:GetText() == "Monedas recogidas" then money = row end end
  if expect(money, "fila «Monedas recogidas»") then
    Fits(money, "monedas")
    expect_eq(money.cols[2]:GetText(), "", "sin «—» en la cantidad: ahí va el dinero")
  end
  local total = d.runTotals and d.runTotals[1]
  if expect(total and total:IsShown(), "fila «Total»") then Fits(total, "total") end
  -- Las filas de objetos siguen con su columna de cifra
  for _, row in ipairs(d.runRows) do
    if row:IsShown() and row.itemID then expect_eq(rawget(row.cols[3], "_width"), cols[3][2], "la cifra del objeto") end
  end
  FarmUI.CloseDetail()
  ResetFilters()
end)

test("el icono «Mazmorra» en la fila de filtros: solo mazmorras, otro clic todos los sitios (farm-dungeon-icon)", function()
  ClassCommunity()
  ResetFilters()
  FarmUI.view.class = "all"
  OpenPage("farm")
  local dash = ES:GetMainFrame().pages.farm.dash
  local icon
  for _, b in ipairs(dash.filters) do if b.place == "dungeon" then icon = b end end
  if not expect(icon, "sin el icono de Mazmorra") then return end
  expect_eq(icon.activity, nil, "no es una actividad")
  expect_eq(dash.filters[1], icon, "a la derecha del todo")
  ResetTooltip()
  icon:GetScript("OnEnter")(icon)
  local tip = table.concat(TOOLTIP, "\n") .. tostring(rawget(GameTooltip, "_text"))
  expect(tip:find("Mazmorra", 1, true), "su nombre: %s", tip)
  icon:GetScript("OnClick")(icon)
  expect_eq(FarmUI.view.place, "dungeon", "solo mazmorras")
  expect_eq(#FarmUI.Spots(), 1, "una mazmorra")
  expect_eq(FarmUI.view.activity, nil, "las actividades, sin tocar")
  icon:GetScript("OnClick")(icon)
  expect_eq(FarmUI.view.place, nil, "otro clic: todos los sitios")
  expect_eq(#FarmUI.Spots(), 2, "los dos")
  ResetFilters()
end)

test("buscar por zona: «hyjal» deja los spots de esa zona, sin marcar objetos (farm-zone-search)", function()
  ClassCommunity()
  ResetFilters()
  FarmUI.view.class = "all"
  SetMapInfo(TANARIS + 1, "Mount Hyjal")
  local spots = ES.FarmData.Spots({ source = "community", search = "hyjal" })
  expect_eq(#spots, 1, "solo el de Mount Hyjal")
  expect_eq(spots[1] and spots[1].mapID, TANARIS + 1, "ese")
  expect_eq(spots[1] and spots[1].match, nil, "sin objetos marcados")
  -- Las mazmorras, por su nombre (Data/Dungeons.lua)
  local zf = ES.FarmData.Spots({ source = "community", search = "farrak" })
  expect_eq(#zf, 1, "Zul'Farrak")
  expect_eq(zf[1] and zf[1].mapID, -209, "la mazmorra")
  -- Y los objetos siguen igual
  expect_eq(#ES.FarmData.Spots({ source = "community", search = "light leather" }), 2, "por objeto, los dos")
  expect_eq(#ES.FarmData.Spots({ source = "community", search = "zzz" }), 0, "nada")
  MAP_INFO[TANARIS + 1] = nil
  ResetFilters()
end)
