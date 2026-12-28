-- Diario de oro (GoldBook.lua, openspec add-gold-book): saldo diario por personaje,
-- ingresos y gastos por categoría según el contexto, lo viejo sumado por día y la opción.
-- Formato: docs/GOLD_FORMATS.md (lo lee la app de Windows)

local GB = ES.GoldBook
local DAY = 86400
local T0 = 1765800000 -- (mediados de diciembre de 2025: fechas de verdad para date())

-- Empieza el día con el personaje dentro y `money` de cobre
local function Start(money)
  NOW = T0
  MONEY = money or 100000
  GB.Reset()
  FireEvent("PLAYER_ENTERING_WORLD")
end

local function Change(delta)
  MONEY = MONEY + delta
  FireEvent("PLAYER_MONEY")
end

local function Today()
  local c = ES.db.goldBook.chars[ES:CharKey()]
  return c and c.days[GB.Day()], c
end

-- Ganchos como los del juego (hooksecurefunc no está en la API simulada)
local function Hooks()
  hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
  end
  TakeInboxMoney = function() end
  AutoLootMailItem = function() end
  SendMail = function() end
  RepairAllItems = function() end
  GB.hooked = nil
  GB.Install()
end

test("al entrar: el saldo del día, sin ingresos ni gastos", function()
  Start(120000)
  local day, c = Today()
  expect(day, "no hay día de hoy")
  expect_eq(day.gold, 120000, "oro del día")
  expect_eq(next(day.inc or {}), nil, "ingresos al entrar")
  expect_eq(next(day.out or {}), nil, "gastos al entrar")
  expect_eq(ES.db.goldBook.v, 1, "versión del formato")
  expect_eq(c.name, "Bruno", "nombre")
  expect_eq(c.level, 60, "nivel")
  expect(type(c.realmKey) == "string" and c.realmKey:match("^gm"), "realmKey: %s", tostring(c.realmKey))
end)

test("categorías por la ventana abierta", function()
  Start(1000000)
  local cases = {
    { "MERCHANT_SHOW", "MERCHANT_CLOSED", 50, "vendor" },
    { "MERCHANT_SHOW", "MERCHANT_CLOSED", -30, "vendor" },
    { "TRAINER_SHOW", "TRAINER_CLOSED", -900, "trainer" },
    { "TAXIMAP_OPENED", "TAXIMAP_CLOSED", -200, "taxi" },
    { "TRADE_SHOW", "TRADE_CLOSED", 5000, "trade" },
    { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", -700, "ah" },
    { "MAIL_SHOW", "MAIL_CLOSED", -30, "mail" },
    { "LOOT_OPENED", "LOOT_SLOT_CLEARED", 12, "loot" },
    { "QUEST_COMPLETE", "QUEST_FINISHED", 450, "quest" },
  }
  for _, k in ipairs(cases) do
    FireEvent(k[1])
    Change(k[3])
    FireEvent(k[2])
    NOW = NOW + 20 -- (pasa la gracia de la ventana cerrada y la del botín)
  end
  local day = Today()
  expect_eq(day.inc.vendor, 50, "inc.vendor")
  expect_eq(day.out.vendor, 30, "out.vendor")
  expect_eq(day.out.trainer, 900, "out.trainer")
  expect_eq(day.out.taxi, 200, "out.taxi")
  expect_eq(day.inc.trade, 5000, "inc.trade")
  expect_eq(day.out.ah, 700, "out.ah")
  expect_eq(day.out.mail, 30, "out.mail")
  expect_eq(day.inc.loot, 12, "inc.loot")
  expect_eq(day.inc.quest, 450, "inc.quest")
  expect_eq(day.gold, MONEY, "oro al final")
  expect_eq(day.inc.other, nil, "nada en other")
end)

test("sin contexto: other; la ventana cerrada hace un momento aún cuenta", function()
  Start(1000000)
  Change(-123)
  FireEvent("TRADE_SHOW")
  FireEvent("TRADE_CLOSED")
  NOW = NOW + 1
  Change(800) -- (el dinero del comercio llega tras cerrarse)
  NOW = NOW + 10
  Change(77)
  local day = Today()
  expect_eq(day.out.other, 123, "out.other")
  expect_eq(day.inc.trade, 800, "inc.trade (tras cerrar)")
  expect_eq(day.inc.other, 77, "inc.other")
end)

test("botín sin LOOT_CLOSED ni chat: LOOT_OPENED reciente; misión entregada sin ventana", function()
  Start(1000000)
  FireEvent("LOOT_OPENED")
  NOW = NOW + 3 -- (despojo a mano: el dinero llega al pulsar la moneda)
  Change(35)
  NOW = NOW + 30
  Change(5) -- (pasado el margen del botín: other)
  NOW = NOW + 10
  FireEvent("QUEST_TURNED_IN", 123, 0, 2500)
  Change(2500)
  local day = Today()
  expect_eq(day.inc.loot, 35, "inc.loot")
  expect_eq(day.inc.other, 5, "inc.other pasado el margen")
  expect_eq(day.inc.quest, 2500, "inc.quest")
  -- Sin sesión de farmeo nadie escucha el chat ni LOOT_CLOSED (Farm.lua, textos secretos)
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "LOOT_CLOSED", "CHAT_MSG_MONEY", "CHAT_MSG_LOOT" }) do
    expect_eq(FireEvent(e, "x"), 0, "marcos que escuchan " .. e)
  end
  local _ = f
end)

test("correo: con factura de la AH es ah, sin ella mail; mandar y reparar", function()
  Start(1000000)
  Hooks()
  local invoice = { [1] = "seller", [2] = nil }
  GetInboxInvoiceInfo = function(i) return invoice[i] end
  FireEvent("MAIL_SHOW")
  TakeInboxMoney(1)
  Change(40000)
  AutoLootMailItem(2)
  Change(1500)
  SendMail("Otro", "hola", "")
  Change(-30)
  FireEvent("MAIL_CLOSED")
  NOW = NOW + 10
  FireEvent("MERCHANT_SHOW")
  RepairAllItems()
  Change(-2200)
  Change(90) -- (la acción solo vale para el primer cambio: esto es vender)
  FireEvent("MERCHANT_CLOSED")
  local day = Today()
  expect_eq(day.inc.ah, 40000, "inc.ah (factura)")
  expect_eq(day.inc.mail, 1500, "inc.mail (sin factura)")
  expect_eq(day.out.mail, 30, "out.mail (mandar)")
  expect_eq(day.out.repair, 2200, "out.repair")
  expect_eq(day.inc.vendor, 90, "inc.vendor tras reparar")
end)

test("cada día el suyo: el oro es el último visto de ese día", function()
  Start(500000)
  Change(1000)
  NOW = NOW + DAY
  Change(-400)
  local _, c = Today()
  local d1, d2 = GB.Day(T0), GB.Day(T0 + DAY)
  expect(d1 ~= d2, "dos días distintos")
  expect_eq(c.days[d1].gold, 501000, "oro del día 1")
  expect_eq(c.days[d1].inc.other, 1000, "inc del día 1")
  expect_eq(c.days[d2].gold, 500600, "oro del día 2")
  expect_eq(c.days[d2].out.other, 400, "out del día 2")
  expect_eq(c.days[d2].inc, nil, "sin ingresos el día 2")
end)

test("poda: solo lo roto; los días viejos y los personajes que no entran se quedan", function()
  Start(1000)
  local key = ES:CharKey()
  local root = ES.db.goldBook
  local c = root.chars[key]
  local old, kept = GB.Day(T0 - 130 * DAY), GB.Day(T0 - 100 * DAY)
  c.days[old] = { gold = 5 }
  c.days[kept] = { gold = 6, inc = { vendor = 3, bogus = 9 }, out = "roto" }
  c.days["ayer"] = { gold = 1 }
  root.chars["Otro-Player-1-2"] = { days = { [old] = { gold = 1 } } }
  root.chars["Roto"] = "x"
  GB.Prune(T0)
  expect_eq(c.days[old] and c.days[old].gold, 5, "día de hace 130")
  expect(c.days[kept], "día de hace 100")
  expect_eq(c.days[kept].inc.vendor, 3, "categoría buena")
  expect_eq(c.days[kept].inc.bogus, nil, "categoría desconocida")
  expect_eq(c.days[kept].out, nil, "out roto")
  expect_eq(c.days["ayer"], nil, "clave que no es fecha")
  expect(root.chars["Otro-Player-1-2"], "un personaje que no entra desde hace 130 días pierde su oro")
  expect_eq(root.chars["Roto"], nil, "personaje roto")
end)

test("lo guardado roto o de otra versión se rehace al arrancar", function()
  local db = Fixtures.State("scan")
  db.goldBook = { v = 99, chars = "x" }
  NOW = T0
  Boot(db)
  RunTimers()
  expect_eq(ES.db.goldBook.v, 1, "versión")
  expect(type(ES.db.goldBook.chars) == "table", "chars")
  expect(Today(), "día de hoy apuntado al entrar")
end, { boot = false })

-- (simplify-addon-options, Bruno 18-12) Sin opción: se apunta siempre, aunque quedara
-- guardada apagada de antes (sin ventana en el addon, no había nada que ver al apagarla)
test("sin opción: se apunta siempre, aunque estuviera apagada", function()
  Start(1000000)
  for _, o in ipairs(ES.OPTIONS) do expect(o.key ~= "noGoldBook", "sigue la opción del historial de oro") end
  ES.db.noGoldBook = true
  FireEvent("MERCHANT_SHOW")
  Change(500)
  local day = Today()
  expect_eq(day.inc and day.inc.vendor, 500, "con lo guardado de antes no se apunta")
  expect_eq(day.gold, MONEY, "oro al día")
  ES.db.noGoldBook = nil
end)

-- Pestaña Mi oro (add-gold-tab): las cuentas de la web (server/src/gold/report.ts), al cobre
test("Mi oro: oro ahora, hoy y 7 días como la web (arrastre, renombre, personaje nuevo, correo neto)", function()
  Start(1000)
  local AD = GB.AddDays
  expect_eq(AD("2026-03-01", -1), "2026-02-28", "días: fin de febrero")
  expect_eq(AD("2024-03-01", -1), "2024-02-29", "días: bisiesto")
  expect_eq(AD("2026-12-31", 1), "2027-01-01", "días: fin de año")
  expect_eq(GB.WeekDay("2026-12-24"), 5, "24-12-2026 es jueves (wday 5)")
  local T = "2026-12-24"
  ES.db.goldBook = { v = 1, chars = {
    -- A: juega hace 9 días, hace 3 y hoy (los demás días arrastra su último oro)
    ["Ana-Player-1-A"] = { days = {
      [AD(T, -9)] = { gold = 50000 },
      [AD(T, -3)] = { gold = 80000, inc = { ah = 40000, mail = 5000 }, out = { repair = 15000 } },
      [T] = { gold = 70000, out = { mail = 10000 } },
    } },
    -- El mismo personaje con su nombre de antes (manda el GUID: no cuenta dos veces)
    ["Viejo-Player-1-A"] = { days = { [AD(T, -12)] = { gold = 40000 } } },
    -- B: aparece hace 1 día (nuevo: su saldo de partida no estaba al empezar) y cobra el correo de A hoy
    ["Bea-Player-1-B"] = { days = {
      [AD(T, -1)] = { gold = 2000 },
      [T] = { gold = 12000, inc = { mail = 10000 } },
    } },
  } }
  local sum = GB.Summary(T)
  expect(sum, "sin resumen")
  expect_eq(sum.now, 82000, "oro ahora (70000 + 12000)")
  -- 7 días: del 18 al 24; al empezar solo A, con 50000 (su último antes del 18)
  expect_eq(sum.week, 82000 - 50000, "cambio en 7 días")
  -- Hoy: ayer 80000 + 2000; hoy 82000
  expect_eq(sum.today, 0, "cambio de hoy")
  expect_eq(#sum.days, 7, "siete días")
  local today = sum.days[7]
  expect_eq(today.incBy.mail, nil, "correo de hoy neto (A manda 10000, B los cobra)")
  expect_eq(today.outBy.mail, nil, "correo de hoy neto (salida)")
  expect_eq(today.inc, 0, "ganado hoy")
  local d3 = sum.days[4]
  expect_eq(d3.day, AD(T, -3), "día de hace 3")
  expect_eq(d3.change, 30000, "cambio de hace 3 días")
  expect_eq(d3.inc, 45000, "ganado hace 3 (un solo personaje: el correo no se netea con nadie)")
  expect_eq(d3.out, 15000, "gastado hace 3")
  -- Comprobación de la web: fin − inicio = Σ(cambio de cada día)
  local s = 0
  for _, l in ipairs(sum.days) do s = s + l.change end
  expect_eq(s, sum.week, "los días suman el cambio de la semana")
end)

-- Bruno (23-12): Mi oro decía «ganado en reparaciones / instructor». Reparar, el instructor y los
-- vuelos solo cuestan: lo que entra con ellos es de otra cosa
test("lo que entra nunca es reparación, instructor ni vuelo", function()
  Start(1000000)
  Hooks()
  FireEvent("TRAINER_SHOW")
  Change(500) -- (p. ej. el botín de un compañero de grupo o un correo cobrado por otro addon)
  Change(-900)
  FireEvent("TRAINER_CLOSED")
  NOW = NOW + 10
  FireEvent("MERCHANT_SHOW")
  RepairAllItems()
  Change(300) -- (vende algo justo después de pulsar reparar, antes de que llegue el cargo)
  Change(-2200)
  FireEvent("MERCHANT_CLOSED")
  local day = Today()
  expect_eq(day.inc.trainer, nil, "ganado en instructor")
  expect_eq(day.inc.repair, nil, "ganado en reparaciones")
  expect_eq(day.inc.other, 500, "lo que entró con el instructor abierto")
  expect_eq(day.inc.vendor, 300, "la venta justo tras reparar")
  expect_eq(day.out.trainer, 900, "el instructor sigue cobrando")
  expect_eq(day.out.repair, 2200, "y la reparación también")
end)

test("Extracto: lo viejo y lo que pasa del tope, sumado por día; lo roto, fuera", function()
  Start(1000)
  local c = ES.db.goldBook.chars[ES:CharKey()]
  c.moves = { { t = NOW - (GB.MOVE_DAYS + 1) * DAY, d = 5, c = "ah", g = 5 }, { t = NOW, d = 1, c = "bank", g = 1 }, "mal",
    { t = NOW - DAY, d = 7, c = "vendor", g = 1007 } }
  GB.Prune(NOW)
  while ES.Archive.Step(NOW) do end
  expect_eq(#c.moves, 1, "solo el bueno")
  expect_eq(c.old[GB.Day(NOW - (GB.MOVE_DAYS + 1) * DAY)], "ah,,,,,+,5,0,1", "el viejo, sumado en su día")
  expect_eq(c.moves[1].d, 7, "el del vendedor")
  c.moves = {}
  for i = 1, GB.MAX_MOVES + 5 do GB.AddMove(c, 1, "loot", i) end
  while ES.Archive.Step(NOW) do end
  expect_eq(#c.moves, GB.MAX_MOVES, "tope de movimientos")
  expect_eq(c.moves[1].g, 6, "salen los más viejos")
  expect_eq(c.old[GB.Day(NOW)], "loot,,,,,+,5,0,5", "y quedan sumados")
end)

-- (24-12) El oro que te mandas entre tus personajes no cuenta como ganado ni gastado, aunque llegue otro día
test("Mi oro: el correo entre tus personajes no es ni ganado ni gastado", function()
  Start(1000)
  local AD, T = GB.AddDays, GB.Day()
  ES.db.goldBook = { v = 1, chars = {
    ["Ana-Player-1-A"] = { name = "Ana", days = { [AD(T, -2)] = { gold = 10000, out = { mail = 5000, repair = 100 } } } },
    ["Bea-Player-1-B"] = { name = "Bea", days = { [AD(T, -1)] = { gold = 9000, inc = { mail = 5000, ah = 700 } } } },
  } }
  local t = GB.Totals(T, 7)
  expect_eq(t.incBy.mail, nil, "lo recibido de tu alter no es ganado")
  expect_eq(t.outBy.mail, nil, "lo enviado a tu alter no es gastado")
  expect_eq(t.inc, 700, "solo la AH")
  expect_eq(t.out, 100, "solo la reparación")
end)

-- (Bruno 24-12, propuesta aprobada) Al apuntar: la zona del botín y de las misiones, la persona del
-- correo y del comercio, y el botín seguido de la misma zona y día sumado en un contador
test("Diario de oro: el botín se suma por zona y día; el correo y el comercio guardan con quién", function()
  Start(100000)
  Hooks()
  local zone = "Tanaris"
  GetRealZoneText = function() return zone end
  for _ = 1, 5 do
    FireEvent("LOOT_OPENED")
    Change(37)
    NOW = NOW + 30
  end
  zone = "Felwood"
  FireEvent("LOOT_OPENED")
  Change(12)
  NOW = NOW + 30
  local _, c = Today()
  local loot = {}
  for _, m in ipairs(c.moves) do if m.c == "loot" then loot[#loot + 1] = m end end
  expect_eq(#loot, 2, "un movimiento por zona seguida, no uno por bicho")
  expect_eq(loot[1].z, "Tanaris", "la zona")
  expect_eq(loot[1].x, 5, "las veces")
  expect_eq(loot[1].d, 185, "la suma al cobre")
  expect_eq(loot[2].z, "Felwood", "otra zona, otro movimiento")
  local day = Today()
  expect_eq(day.inc.loot, 197, "el día cuadra con los movimientos")
  -- El correo: quién lo manda (al cobrar) y a quién (al mandarlo)
  GetInboxHeaderInfo = function() return nil, nil, "Ana" end
  GetInboxInvoiceInfo = function() return nil end
  FireEvent("MAIL_SHOW")
  TakeInboxMoney(1)
  Change(5000)
  SendMail("Bea", "hola", "")
  Change(-2000)
  FireEvent("MAIL_CLOSED")
  NOW = NOW + 30
  -- El comercio: con quién
  local realUnitName = UnitName
  UnitName = function(u) if u == "NPC" then return "Carla" end return realUnitName(u) end
  FireEvent("TRADE_SHOW")
  Change(700)
  FireEvent("TRADE_CLOSED")
  local got, sent, traded
  for _, m in ipairs(c.moves) do
    if m.c == "mail" and m.d > 0 then got = m end
    if m.c == "mail" and m.d < 0 then sent = m end
    if m.c == "trade" then traded = m end
  end
  expect(got and got.p == "Ana", "quién te lo mandó: %s", tostring(got and got.p))
  expect(sent and sent.p == "Bea", "a quién se lo mandaste: %s", tostring(sent and sent.p))
  expect(traded and traded.p == "Carla", "con quién comerciaste")
  -- El extracto los lleva
  local zoned
  for _, r in ipairs(GB.Statement()) do if r.z == "Tanaris" then zoned = r end end
  expect(zoned and zoned.x == 5, "el extracto lleva la zona y las veces")
  GetRealZoneText, GetInboxHeaderInfo, GetInboxInvoiceInfo, UnitName = nil, nil, nil, realUnitName
end)

-- Los datos de un periodo de prueba: hoy y ayer, de todo un poco
local function DetailBook()
  local AD, T = GB.AddDays, GB.Day()
  local t0 = NOW - 3600
  ITEM_INFO[2589] = { name = "Linen Cloth", quality = 1 }
  ITEM_INFO[4306] = { name = "Silk Cloth", quality = 1 }
  ITEM_INFO[3300] = { name = "Rabbit's Foot", quality = 0 }
  ITEM_INFO[3301] = { name = "Sharp Claw", quality = 0 }
  ES.db.goldBook = { v = 1, chars = {
    [ES:CharKey()] = { name = "Bruno", days = {
      [AD(T, -1)] = { gold = 90000, inc = { ah = 4000 }, out = { repair = 500 } },
      -- (el correo de 300 de más es de antes de apuntar cada movimiento: sale en «Sin detalle»)
      [T] = { gold = 100000, inc = { ah = 6000, loot = 900, vendor = 450, mail = 2300 }, out = { ah = 1250, repair = 700 } },
    }, moves = {
      { t = t0 - DAY, d = 4000, c = "ah", g = 94000, k = "sale", i = 2589, n = 20 },
      { t = t0 - DAY + 60, d = -500, c = "repair", g = 93500 },
      { t = t0, d = 5000, c = "ah", g = 98500, k = "sale", i = 2589, n = 10 },
      { t = t0 + 60, d = 1000, c = "ah", g = 99500, k = "sale", i = 4306, n = 2 },
      { t = t0 + 120, d = -1000, c = "ah", g = 98500 },
      { t = t0 + 130, d = -150, c = "ah", g = 98350, k = "post", i = 4306, n = 5 },
      { t = t0 + 140, d = -100, c = "ah", g = 98250, k = "post", i = 2589, n = 5 },
      { t = t0 + 200, d = 600, c = "loot", g = 98850, z = "Tanaris", x = 30 },
      { t = t0 + 300, d = 200, c = "loot", g = 99050, z = "Felwood", x = 8 },
      { t = t0 + 310, d = 100, c = "loot", g = 99150 }, -- (viejo: sin zona)
      { t = t0 + 400, d = 300, c = "vendor", g = 99450, k = "vsale", i = 3300, n = 3 },
      { t = t0 + 410, d = 100, c = "vendor", g = 99550, k = "vsale", i = 3301, n = 1 },
      { t = t0 + 420, d = 50, c = "vendor", g = 99600, k = "vsale", i = 2589, n = 1 },
      { t = t0 + 500, d = -400, c = "repair", g = 99200 },
      { t = t0 + 510, d = -300, c = "repair", g = 98900 },
      { t = t0 + 600, d = 1500, c = "mail", g = 100400, p = "Ana" },
      { t = t0 + 610, d = 500, c = "mail", g = 100900, p = "Ana" },
    } },
  } }
  return T
end

local function Sum(lines)
  local s = 0
  for _, l in ipairs(lines) do if l.group then s = s + l.group.total end end
  return s
end

-- (Bruno 24-12) el dinero de los bichos con el botín automático rápido salía en «Otros»: el
-- dinero llega antes de LOOT_OPENED (o sin él); LOOT_READY ya dice que es botín
test("botín automático rápido: el dinero tras LOOT_READY es botín, no Otros", function()
  Start(1000000)
  FireEvent("LOOT_READY")
  NOW = NOW + 1
  Change(156)
  NOW = NOW + 30
  Change(9) -- (sin botín reciente: other)
  local day = Today()
  expect_eq(day.inc.loot, 156, "inc.loot")
  expect_eq(day.inc.other, 9, "inc.other")
end)

-- (Bruno 24-12) lo que el botín rápido dejó en «Otros» antes del arreglo pasa a Botín, una vez
test("Otros que eran botín: pasan a Botín una sola vez y solo lo seguro", function()
  Start(1000)
  local T = GB.Day()
  ES.db.goldBook = { v = 1, chars = { ["Ana-Player-1-A"] = { name = "Ana",
    days = { [T] = { gold = 9000, inc = { other = 50 + 60 + 70000 + 80, loot = 20 } } },
    moves = {
      { t = NOW - 300, d = 20, c = "loot", g = 1000 },
      { t = NOW - 290, d = 50, c = "other", g = 1050 },               -- junto al botín: sí
      { t = NOW - 280, d = 60, c = "other", g = 1110, p = "Bob" },    -- con persona: no
      { t = NOW - 270, d = 70000, c = "other", g = 71110 },           -- mucho dinero: no
      { t = NOW - 10, d = 80, c = "other", g = 71190 },               -- lejos del botín: no
    } } } }
  expect_eq(GB.FixFastLoot(), 1, "solo uno")
  local c = ES.db.goldBook.chars["Ana-Player-1-A"]
  expect_eq(c.moves[2].c, "loot", "el de junto al botín")
  expect_eq(c.days[T].inc.loot, 70, "el día también")
  expect_eq(c.days[T].inc.other, 60 + 70000 + 80, "lo demás se queda")
  expect_eq(GB.FixFastLoot(), 0, "una sola vez")
end)

---------------------------------------------------------------------------
-- Auditoría del registro (Bruno 24-12: «no quiero que haya bugs»): cada caso cuadra al cobre, con
-- su categoría, y las unidades bien
---------------------------------------------------------------------------
local function DayTotal(day, side)
  local s = 0
  for _, v in pairs(day[side] or {}) do s = s + v end
  return s
end
local function MovesOf(c, from)
  local out = {}
  for k = from or 1, #c.moves do out[#out + 1] = c.moves[k] end
  return out
end

test("auditoría: abrir todo el buzón de golpe, cada dinero con su correo (subasta o persona)", function()
  Start(1000000)
  Hooks()
  local mails = {
    [1] = { "seller", "Subasta", 40000 },
    [2] = { nil, "Ana", 1500 },
    [3] = { "seller", "Subasta", 2500 },
  }
  GetInboxInvoiceInfo = function(i) return mails[i] and mails[i][1] end
  GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, m[2], "x", m[3], 0 end
  FireEvent("MAIL_SHOW")
  -- (se piden los tres antes de que llegue ningún dinero, y llega en otro orden)
  TakeInboxMoney(1) TakeInboxMoney(2) TakeInboxMoney(3)
  Change(1500) Change(40000) Change(2500)
  FireEvent("MAIL_CLOSED")
  local day, c = Today()
  expect_eq(day.inc.ah, 42500, "las dos facturas, subasta")
  expect_eq(day.inc.mail, 1500, "lo de Ana, correo")
  local ana
  for _, m in ipairs(c.moves) do if m.c == "mail" then ana = m end end
  expect_eq(ana and ana.p, "Ana", "con quién")
  expect_eq(day.gold, MONEY, "cuadra")
  GetInboxInvoiceInfo, GetInboxHeaderInfo = nil, nil
end)

test("auditoría: contra reembolso, franqueo, reparar, vuelo, instructor y comercio", function()
  Start(1000000)
  Hooks()
  FireEvent("MAIL_SHOW")
  Change(-5000) -- (pagar un contra reembolso al coger el objeto)
  SendMail("Bob", "x", "")
  Change(-30)
  FireEvent("MAIL_CLOSED")
  NOW = NOW + 20
  FireEvent("MERCHANT_SHOW")
  RepairAllItems()
  Change(-1234)
  FireEvent("MERCHANT_CLOSED")
  NOW = NOW + 20
  FireEvent("TAXIMAP_OPENED")
  FireEvent("TAXIMAP_CLOSED")
  NOW = NOW + 1
  Change(-900) -- (el vuelo se cobra con el mapa ya cerrado)
  NOW = NOW + 20
  FireEvent("TRAINER_SHOW")
  Change(-10000)
  FireEvent("TRAINER_CLOSED")
  NOW = NOW + 20
  FireEvent("TRADE_SHOW")
  Change(25000)
  FireEvent("TRADE_CLOSED")
  local day = Today()
  expect_eq(day.out.mail, 5030, "reembolso y franqueo")
  expect_eq(day.out.repair, 1234, "reparar")
  expect_eq(day.out.taxi, 900, "vuelo")
  expect_eq(day.out.trainer, 10000, "instructor")
  expect_eq(day.inc.trade, 25000, "comercio")
  expect_eq(day.out.other, nil, "nada en otros")
  expect_eq(1000000 + DayTotal(day, "inc") - DayTotal(day, "out"), MONEY, "cuadra al cobre")
end)

test("auditoría: subasta (puja, compra directa, depósito) y la puja devuelta por correo", function()
  Start(1000000)
  Hooks()
  FireEvent("AUCTION_HOUSE_SHOW")
  Change(-2000)   -- puja
  Change(-15000)  -- compra directa
  Change(-300)    -- depósito
  FireEvent("AUCTION_HOUSE_CLOSED")
  NOW = NOW + 20
  GetInboxInvoiceInfo = function() return "buyer" end
  GetInboxHeaderInfo = function() return nil, nil, "Subasta", "x", 2000, 0 end
  FireEvent("MAIL_SHOW")
  TakeInboxMoney(1)
  Change(2000) -- (te superan la puja: vuelve por correo)
  FireEvent("MAIL_CLOSED")
  local day = Today()
  expect_eq(day.out.ah, 17300, "puja, compra y depósito")
  expect_eq(day.inc.ah, 2000, "la puja devuelta es de la subasta")
  expect_eq(day.gold, MONEY, "cuadra")
  GetInboxInvoiceInfo, GetInboxHeaderInfo = nil, nil
end)

test("auditoría: botín, misión, /reload y desconexión a mitad, y cambio de personaje", function()
  Start(1000000)
  FireEvent("LOOT_READY")
  Change(77)
  NOW = NOW + 30
  FireEvent("QUEST_TURNED_IN", 1, 0, 900)
  Change(900)
  -- /reload: se pierde lo de memoria; al volver, el oro es la base y no se cuenta dos veces
  local before = MONEY
  GB.Reset()
  MONEY = MONEY + 500 -- (mientras recarga entra dinero que el addon no ve como cambio)
  FireEvent("PLAYER_ENTERING_WORLD")
  local day = Today()
  expect_eq(day.inc.loot, 77, "botín")
  expect_eq(day.inc.quest, 900, "misión")
  expect_eq(day.gold, before + 500, "tras recargar, el oro de verdad")
  expect_eq(day.inc.other, nil, "lo de la recarga no se inventa como movimiento")
  Change(10)
  expect_eq(Today().inc.other, 10, "y lo siguiente se apunta con normalidad")
end)

-- (coordinador 24-12: «que el registro de oro no tenga fallos») Secuencias al azar y repetibles (semilla fija) que
-- mezclan vendedor rápido, correo (subasta y personas), subasta, comercio, botín, misiones, reparar, vuelos, cambio
-- de día y /reload. Tras cada paso: el oro del día es el de verdad, los días suman al cobre lo que se movió, los
-- movimientos también, y ninguno sale dos veces (cada cambio de dinero es un movimiento, o una vez más en el botín
-- o la misión que se juntan por zona)
test("auditoría al azar: 40 secuencias de 150 pasos cuadran al cobre y sin repetidos", function()
  local savedInv, savedHead = GetInboxInvoiceInfo, GetInboxHeaderInfo
  for seed = 1, 40 do
    local s = seed * 7919
    local function Rand(n) s = (s * 1103515245 + 12345) % 2147483648 return (math.floor(s / 65536) % n) + 1 end
    ES.db.goldBook, ES.db.sales, ES.db.invest = nil, nil, nil
    Start(5000000)
    Hooks()
    -- (una inversión de la que se anuncia, caduca, se retira y se vende: Inversiones debe cuadrar con el registro)
    local ID, COST = 13463, 500
    ES.Invest:Add(ID, "buy", 5000, COST)
    local inv = { postUnits = 0, postDep = 0, posts = 0, lost = 0, soldUnits = 0, soldNet = 0 }
    local seen, changes = 0, 0 -- (lo que el addon vio cambiar, y cuántas veces)
    local want = { inc = {}, out = {} } -- (lo que debe sumar cada categoría)
    local function Move(d, cat)
      if MONEY + d < 0 then d = -MONEY end
      if d == 0 then d = 1 end
      Change(d)
      seen, changes = seen + d, changes + 1
      local side = d > 0 and "inc" or "out"
      want[side][cat] = (want[side][cat] or 0) + math.abs(d)
    end
    local mails = {}
    GetInboxInvoiceInfo = function(i) return mails[i] and mails[i][1] end
    GetInboxHeaderInfo = function(i) local m = mails[i] if not m then return nil end return nil, nil, m[2], "x", m[3], 0 end
    local function Check(step, what)
      local root = ES.db.goldBook
      local c = root.chars[ES:CharKey()]
      local day = c.days[GB.Day()]
      local where = string.format("semilla %d, paso %d (%s)", seed, step, what) .. (DEBUG_GOLD and (" · " .. table.concat(DEBUG_GOLD, ",")) or "")
      expect_eq(day and day.gold, MONEY, "oro del día: " .. where)
      local net = 0
      for _, d in pairs(c.days) do net = net + DayTotal(d, "inc") - DayTotal(d, "out") end
      expect_eq(net, seen, "los días suman lo movido: " .. where)
      local sum, count, refs = 0, 0, {}
      for _, m in ipairs(c.moves or {}) do
        expect(not refs[m], "movimiento repetido: " .. where)
        refs[m] = true
        sum, count = sum + m.d, count + (tonumber(m.x) or 1)
      end
      expect_eq(sum, seen, "los movimientos suman lo movido: " .. where)
      expect_eq(count, changes, "un movimiento por cambio: " .. where)
      local got = { inc = {}, out = {} }
      for _, d in pairs(c.days) do
        for _, side in ipairs({ "inc", "out" }) do
          for cat, v in pairs(d[side] or {}) do got[side][cat] = (got[side][cat] or 0) + v end
        end
      end
      local catsOk = true
      for _, side in ipairs({ "inc", "out" }) do
        for cat, v in pairs(want[side]) do
          if got[side][cat] ~= v then catsOk = false end
          expect_eq(got[side][cat], v, side .. " " .. cat .. ": " .. where)
        end
        for cat, v in pairs(got[side]) do
          if not want[side][cat] then catsOk = false end
          expect(want[side][cat], "%s %s de más (%d): %s", side, cat, v, where)
        end
      end
      if not catsOk then return false end
      -- Inversiones con el registro: depósitos perdidos, lo ganado y los anuncios marcados en el extracto
      local item = ES.Invest:Item(ID)
      local dep = inv.postUnits > 0 and math.floor(inv.lost * inv.postDep / inv.postUnits + 0.5) or 0
      expect_eq(item.deposits, dep, "depósitos perdidos: " .. where)
      expect_eq(item.realized, inv.soldNet - inv.soldUnits * COST - dep, "lo ganado en Inversiones: " .. where)
      local stamped = 0
      for _, m in ipairs(c.moves or {}) do if m.k == "post" and m.i == ID then stamped = stamped + 1 end end
      expect_eq(stamped, inv.posts, "cada depósito con su objeto en el extracto: " .. where)
      local listed = ES.Sales.Listed(ID)
      expect(listed and listed >= 0 and listed <= inv.postUnits, "anunciado imposible (%s): %s", tostring(listed), where)
      if item.deposits ~= dep or stamped ~= inv.posts then return false end
      return net == seen and sum == seen and count == changes and day and day.gold == MONEY
    end
    for step = 1, 150 do
      local a = Rand(16)
      local what
      if a == 1 then
        what = "vendedor rápido"
        FireEvent("MERCHANT_SHOW")
        for _ = 1, Rand(4) do Move(Rand(2) == 1 and -(Rand(50) * 10) or Rand(300), "vendor") end
        FireEvent("MERCHANT_CLOSED")
      elseif a == 2 then
        what = "buzón"
        local n = Rand(3)
        for k = 1, n do mails[k] = { Rand(2) == 1 and "seller" or nil, Rand(2) == 1 and "Subasta" or "Ana", Rand(50000) } end
        FireEvent("MAIL_SHOW")
        for k = 1, n do TakeInboxMoney(k) end
        for k = n, 1, -1 do Move(mails[k][3], mails[k][1] == "seller" and "ah" or "mail") end
        if Rand(2) == 1 then SendMail("Bob", "x", "") Move(-30, "mail") end
        FireEvent("MAIL_CLOSED")
        mails = {}
      elseif a == 3 then
        what = "subasta"
        FireEvent("AUCTION_HOUSE_SHOW")
        for _ = 1, Rand(3) do Move(-Rand(20000), "ah") end
        FireEvent("AUCTION_HOUSE_CLOSED")
      elseif a == 4 then
        what = "comercio"
        FireEvent("TRADE_SHOW")
        Move(Rand(2) == 1 and Rand(9000) or -Rand(9000), "trade")
        FireEvent("TRADE_CLOSED")
      elseif a == 5 then
        what = "botín"
        FireEvent("LOOT_READY")
        Move(Rand(500), "loot")
        FireEvent("LOOT_CLOSED")
      elseif a == 6 then
        what = "misión"
        FireEvent("QUEST_TURNED_IN", 1, 0, 900)
        Move(Rand(3000), "quest")
      elseif a == 7 then
        what = "reparar"
        FireEvent("MERCHANT_SHOW")
        RepairAllItems()
        Move(-Rand(5000), "repair")
        FireEvent("MERCHANT_CLOSED")
      elseif a == 8 then
        what = "vuelo"
        FireEvent("TAXIMAP_OPENED")
        FireEvent("TAXIMAP_CLOSED")
        NOW = NOW + 1
        Move(-Rand(900), "taxi")
      elseif a == 9 then
        what = "/reload"
        GB.Reset()
        Hooks()
        MONEY = MONEY + Rand(3) - 2 + 1 -- (algo que entra mientras recarga: no se ve)
        FireEvent("PLAYER_ENTERING_WORLD")
      elseif a == 10 then
        what = "cambio de hora o de día"
        NOW = NOW + (Rand(4) == 1 and 6 * 3600 or Rand(200))
        FireEvent("PLAYER_MONEY") -- (sin cambio de dinero)
      elseif a == 12 then
        what = "anunciar"
        FireEvent("AUCTION_HOUSE_SHOW")
        local n = Rand(20)
        local dep = n * Rand(30)
        ES.Sales.Add(NOW, "post", ID, n, 800)
        Move(-dep, "ah")
        inv.postUnits, inv.postDep, inv.posts = inv.postUnits + n, inv.postDep + dep, inv.posts + 1
        FireEvent("AUCTION_HOUSE_CLOSED")
      elseif a == 13 then
        what = "caducada o retirada"
        local n = Rand(10)
        ES.Sales.Add(NOW, Rand(2) == 1 and "expire" or "cancel", ID, n, 0)
        inv.lost = inv.lost + n
      elseif a == 14 then
        what = "venta cobrada"
        local n = Rand(10)
        local bid = n * 800
        local cut = math.floor(bid * 0.05)
        mails[1] = { "seller", "Subasta", bid - cut }
        FireEvent("MAIL_SHOW")
        TakeInboxMoney(1)
        ES.Sales.Add(NOW, "sale", ID, n, 800, cut)
        ES.Invest:Add(ID, "sell", n, bid, true, { cut = cut, mail = true })
        Move(bid - cut, "ah")
        FireEvent("MAIL_CLOSED")
        mails = {}
        inv.soldUnits, inv.soldNet = inv.soldUnits + n, inv.soldNet + bid - cut
      elseif a == 15 then
        what = "recompra al vendedor"
        FireEvent("MERCHANT_SHOW")
        Move(-Rand(800), "vendor")
        FireEvent("MERCHANT_CLOSED")
      else
        what = "dinero suelto"
        NOW = NOW + GB.LOOT_GRACE + 1 -- (lejos de cualquier ventana: si no, el dinero que llega después es suyo)
        Move(Rand(2) == 1 and Rand(1000) or -Rand(1000), "other")
      end
      NOW = NOW + Rand(30)
      if DEBUG_GOLD then local c = ES.db.goldBook.chars[ES:CharKey()] local m = c.moves and c.moves[#c.moves] DEBUG_GOLD[#DEBUG_GOLD + 1] = what .. ":" .. tostring(m and m.c) .. tostring(m and m.d) end
      if not Check(step, what) then break end
    end
  end
  GetInboxInvoiceInfo, GetInboxHeaderInfo = savedInv, savedHead
end)
-- (fallo de la auditoría al azar, 24-12) Lo de justo después de cerrar una ventana es de lo más reciente: el
-- botín de un bicho tras cerrar el comercio era «comercio»
test("auditoría: el botín justo después de cerrar el comercio es botín", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("TRADE_SHOW")
  Change(-4000)
  FireEvent("TRADE_CLOSED")
  NOW = NOW + 1
  FireEvent("LOOT_READY")
  Change(86)
  local day = Today()
  expect_eq(day.inc.loot, 86, "botín")
  expect_eq(day.inc.trade, nil, "nada de comercio que entre")
  expect_eq(day.out.trade, 4000, "el comercio")
end)
-- (fallo de la auditoría al azar, 24-12) Comprar en la subasta y anunciar al momento: la compra no es el depósito
test("auditoría: anunciar justo después de comprar en la subasta marca el depósito, no la compra", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("AUCTION_HOUSE_SHOW")
  Change(-2300) -- (compra directa)
  ES.Sales.Add(NOW, "post", 13463, 5, 800)
  Change(-250) -- (el depósito)
  FireEvent("AUCTION_HOUSE_CLOSED")
  local _, c = Today()
  local buy, dep = c.moves[#c.moves - 1], c.moves[#c.moves]
  expect_eq(buy.d, -2300, "la compra")
  expect_eq(buy.k, nil, "la compra no lleva el anuncio")
  expect_eq(dep.k, "post", "el depósito lleva el anuncio")
  expect_eq(dep.i, 13463, "con su objeto")
end)
-- (versión que solo recoge datos, 24-12) Actualizar desde la 0.80.8: lo que ya había (días con su oro y sus
-- categorías) sigue igual, los movimientos y el libro de ventas empiezan a apuntarse, y lo que lee la app
-- publicada (v, chars, días con gold, inc y out) mantiene su forma
test("actualizar desde la 0.80.8: los días de antes siguen, y empiezan los movimientos y el libro de ventas", function()
  local key = "Bruno-Player-1-00000001"
  NOW = T0
  local today = GB.Day()
  local yesterday = GB.AddDays(today, -1)
  ES.db.sales = nil
  ES.db.goldBook = { v = 1, chars = { [key] = { name = "Bruno", realmKey = "forever-eu", class = "MAGE", level = 60,
    days = { [yesterday] = { gold = 90000, inc = { other = 500, loot = 200 }, out = { repair = 300 } } } } } }
  MONEY = 100000
  GB.Reset()
  FireEvent("PLAYER_ENTERING_WORLD")
  local c = ES.db.goldBook.chars[key]
  expect_eq(ES.db.goldBook.v, 1, "la versión no cambia: la app publicada lo sigue leyendo")
  expect_eq(c.days[yesterday].gold, 90000, "el oro de ayer sigue")
  expect_eq(c.days[yesterday].inc.other, 500, "lo de ayer no se toca (sin movimientos no hay nada que arreglar)")
  expect_eq(c.days[today].gold, 100000, "hoy, el oro al entrar")
  expect_eq(c.moves, nil, "al entrar no hay movimiento")
  FireEvent("LOOT_READY")
  Change(150)
  expect_eq(#c.moves, 1, "el primer movimiento")
  expect_eq(c.days[today].inc.loot, 150, "en su categoría")
  ES.Sales.Add(NOW, "post", 2589, 5, 100)
  expect_eq(#ES.Sales.Root().chars[ES:CharKey()].days[ES.Sales.Day(NOW)], 1, "el libro de ventas empieza")
  for k in pairs(c.days[today]) do
    expect(k == "gold" or k == "inc" or k == "out" or k == "play", "un campo nuevo en el día: %s", tostring(k))
  end
end)

---------------------------------------------------------------------------
-- (openspec gold-log-truth, Bruno 25-12: «he hecho un Zul'Farrak… solo sale que he vendido 2»)
---------------------------------------------------------------------------
test("ventana que se quedó abierta: el botín de Zul'Farrak y lo vendido después no son Correo", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("MAIL_SHOW") -- (y el juego no avisa de que se cerró)
  NOW = NOW + 300
  LOOT.slots = { { guid = "Creature-0-1-209-1-5648-000001" } }
  FireEvent("LOOT_READY")
  Change(1433)
  NOW = NOW + 60
  FireEvent("MAIL_SHOW")
  NOW = NOW + 60
  FireEvent("MERCHANT_SHOW")
  Change(28042)
  FireEvent("MERCHANT_CLOSED")
  NOW = NOW + 60
  FireEvent("MAIL_SHOW")
  FireEvent("PLAYER_ENTERING_WORLD") -- (pantalla de carga)
  NOW = NOW + 60
  Change(-500)
  local day = Today()
  expect_eq(day.inc.loot, 1433, "botín")
  expect_eq(day.inc.vendor, 28042, "vendedor")
  expect_eq(day.inc.mail, nil, "nada de correo que entre")
  expect_eq(day.out.other, 500, "tras la carga, el buzón está cerrado")
end)

test("abrir una almeja con el vendedor abierto no lo cierra; el comercio aguanta otra ventana", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("MERCHANT_SHOW")
  LOOT.slots = { { guid = "Item-4746-0-4000000000000001" } }
  FireEvent("LOOT_READY")
  Change(-300)
  FireEvent("MERCHANT_CLOSED")
  NOW = NOW + 60
  FireEvent("TRADE_SHOW")
  FireEvent("MAIL_SHOW")
  NOW = NOW + 5
  Change(700)
  local day = Today()
  expect_eq(day.out.vendor, 300, "sigue en el vendedor")
  expect_eq(day.inc.trade, 700, "sigue el comercio")
end)

test("la venta de importe exacto que cayó en otra ventana pasa a Vendedor, también en el día", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("MAIL_SHOW")
  Change(28042)
  GB.Note("vsale", 9379, 1, 28042)
  Change(900)
  GB.Note("vsale", 9379, 1, 28042) -- (otro importe: no se toca)
  local day, c = Today()
  expect_eq(day.inc.vendor, 28042, "vendedor")
  expect_eq(day.inc.mail, 900, "correo")
  expect_eq(c.moves[1].i, 9379, "con su objeto")
  expect_eq(c.moves[2].i, nil, "el otro, sin él")
end)

test("compra de la subasta: al recogerla del correo dice qué se compró, solo si el importe casa", function()
  ES.db.goldBook = nil
  Start(1000000)
  FireEvent("AUCTION_HOUSE_SHOW")
  Change(-5600)
  Change(-81920)
  FireEvent("AUCTION_HOUSE_CLOSED")
  NOW = NOW + 5
  expect(GB.NoteBuy(260822, 2, 81920, NOW), "la encuentra")
  expect(not GB.NoteBuy(260822, 2, 81920, NOW), "una sola vez")
  expect(not GB.NoteBuy(2589, 1, 5601, NOW), "otro importe, no")
  local _, c = Today()
  expect_eq(c.moves[2].k .. ":" .. c.moves[2].i .. ":" .. c.moves[2].n, "buy:260822:2", "su objeto")
  expect_eq(c.moves[1].i, nil, "la otra sigue sin objeto")
end)

test("lo guardado mal se corrige una vez, con el libro de ventas y el farmeo, sin cambiar el total del día", function()
  Start(1000)
  local T, key = GB.Day(), "Ana-Player-1-A"
  local function M(t, d, cat, g, more) local m = { t = NOW + t, d = d, c = cat, g = g } for k, v in pairs(more or {}) do m[k] = v end return m end
  ES.db.goldBook = { v = 1, chars = { [key] = { name = "Ana",
    days = { [T] = { gold = 39039, inc = { mail = 717 + 500 + 28042 + 90, vendor = 2997 }, out = { ah = 5600 } } },
    moves = {
      M(-900, -5600, "ah", 6693),
      M(-600, 717, "mail", 7410),                                    -- farmeando y sin remitente: botín
      M(-590, 500, "mail", 7910, { p = "Bea" }),                     -- de Bea: correo
      M(-300, 2997, "vendor", 10907, { k = "vsale", i = 6302, n = 1 }), -- eran cuatro objetos
      M(-200, 28042, "mail", 38949),                                 -- la espada
      M(-100, 90, "mail", 39039),                                    -- fuera del farmeo: se queda
    } } } }
  ES.db.sales = { v = 1, chars = { [key] = { name = "Ana", days = { [T] = {
    { NOW - 895, "buy", 251291, 1, 5600, 0 },
    { NOW - 300, "vsale", 9242, 1, 2421, 0 },
    { NOW - 300, "vsale", 2608, 1, 63, 0 }, { NOW - 300, "vsale", 8750, 1, 1863, 0 },
    { NOW - 300, "vsale", 6300, 1, 443, 0 }, { NOW - 300, "vsale", 6302, 1, 628, 0 },
    { NOW - 200, "vsale", 9379, 1, 28042, 0 },
  } } } } }
  ES.db.farm = { v = 1, totals = {}, sessions = { { char = key, started = NOW - 700, ended = NOW - 500, segs = {} } } }
  local before = GB.Report(T, T).days[1]
  expect_eq(GB.FixLog(), 4, "cuatro arreglos")
  local c = ES.db.goldBook.chars[key]
  local day = c.days[T]
  expect_eq(day.inc.loot, 717, "botín")
  expect_eq(day.inc.vendor, 2997 + 28042, "vendedor")
  expect_eq(day.inc.mail, 590, "correo: lo de Bea y lo que no se sabe")
  local after = GB.Report(T, T).days[1]
  expect_eq(after.inc - after.out, before.inc - before.out, "el neto del día no cambia")
  expect_eq(#c.moves, 9, "uno por objeto")
  expect_eq(c.moves[1].k, "buy", "la compra, con su objeto")
  local g = c.moves[1].g - c.moves[1].d
  for k, m in ipairs(c.moves) do
    g = g + m.d
    expect_eq(m.g, g, "el oro encadena en el movimiento " .. k)
  end
  expect_eq(GB.FixLog(), 0, "una sola vez")
end)

-- La cuenta de Ganar dinero (add-earn-tally, link-batch-invest): se apunta aunque aquí no se enseñe
test("Con Ganar dinero: solo lo del lote y vendido; si te dice 5 y haces 20, cuentan 5", function()
  Start(100000)
  local E, S = ES.Earn, ES.Sales
  ES.db.earnTally = nil
  local BAG, OTHER = 14046, 4306 -- Runecloth Bag, Silk Cloth
  local line = { recipeID = 18405, profKey = "tailoring", itemID = BAG, qty = 1, crafts = 5, done = 0, buy = {}, made = {} }
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = { line } }
  -- 5 con el lote; la sexta ya no es del lote (las 15 de más se hacen fuera)
  for _ = 1, 6 do E.BatchCrafted(18405) end
  expect_eq(line.done, 5, "fabricaciones del lote")
  ES.charData.batch = nil
  expect_eq(E.TallySummary(), nil, "sin ventas, nada que enseñar")
  -- Vende 20: cuentan 5 (la parte de lo cobrado: 20 × 3000 − 3000 de comisión = 57000 → 5/20 = 14250)
  S.Add(NOW + 60, "sale", BAG, 20, 3000, 3000)
  -- Caducadas y retiradas no sacan nada; otro objeto no cuenta
  S.Add(NOW + 70, "expire", BAG, 4, 0)
  S.Add(NOW + 80, "sale", OTHER, 10, 500, 250)
  local sum = E.TallySummary(NOW + 90)
  expect(sum, "resumen")
  expect_eq(sum.units, 5, "unidades")
  expect_eq(sum.total, 14250, "oro")
  expect_eq(#sum.items, 1, "objetos")
  expect_eq(sum.items[1].itemID, BAG, "objeto")
  expect_eq(sum.month, 14250, "este mes")
  local month = ES.db.earnTally.months[os.date("%Y-%m", NOW)]
  expect_eq(month.it[BAG], 5, "recetas del mes")
  expect_eq(month.it[OTHER], nil, "otro objeto fuera del mes")
  -- El bote está vacío: otra venta ya no cuenta
  expect_eq(S.Add(NOW + 100, "sale", BAG, 3, 3000, 450) and E.TallySummary(NOW + 110).units, 5, "bote vacío")
  -- Otro lote de 2 (2 por fabricación) y una venta al vendedor de 10: cuentan 4
  local line2 = { recipeID = 18405, profKey = "tailoring", itemID = BAG, qty = 2, crafts = 2, done = 0, buy = {}, made = {} }
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = { line2 } }
  E.BatchCrafted(18405); E.BatchCrafted(18405)
  ES.charData.batch = nil
  S.Add(NOW + 200, "vsale", BAG, 10, 100, 0)
  sum = E.TallySummary(NOW + 210)
  expect_eq(sum.units, 9, "unidades con el vendedor")
  expect_eq(sum.total, 14250 + 400, "oro con el vendedor")
  -- Lo del lote que pasa 30 días sin venderse caduca
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = { { recipeID = 18405, itemID = BAG, qty = 1, crafts = 1, done = 0, buy = {}, made = {} } } }
  E.BatchCrafted(18405)
  ES.charData.batch = nil
  NOW = NOW + 31 * DAY
  S.Add(NOW, "sale", BAG, 1, 3000, 150)
  expect_eq(E.TallySummary(NOW).units, 9, "bote caducado")
  -- Lo roto se quita sin fallar
  ES.db.earnTally.items[BAG].u = "x"
  ES.db.earnTally.pool[OTHER] = { { "a", 1 } }
  ES.db.earnTally.months.bad = { g = 1 }
  expect_eq(E.TallySummary(NOW), nil, "roto fuera")
  expect_eq(ES.db.earnTally.pool[OTHER], nil, "bote roto fuera")
  ES.db.earnTally = nil
end)

test("Con Ganar dinero: se restan los materiales, y puede salir a perder", function()
  Start(100000)
  local E, S = ES.Earn, ES.Sales
  local savedPaid = S.Paid
  S.Paid = function() end
  local BAG, CLOTH = 14046, 14047
  local function Batch(crafts, invest)
    ES.charData.batch = { started = NOW, scanTime = NOW, lines = { { recipeID = 18405, itemID = BAG, qty = 1, crafts = crafts,
      done = 0, made = {}, invest = invest, buy = { { itemID = CLOTH, per = 5, source = "ah", unit = 40 } } } } }
    for _ = 1, crafts do E.BatchCrafted(18405) end
    ES.charData.batch = nil
  end
  -- 5 bolsas con 1000 de materiales; se venden 2: 2000 − 100 de comisión − 400 de materiales
  ES.db.earnTally = nil
  Batch(5, 1000)
  S.Add(NOW + 1, "sale", BAG, 2, 1000, 100)
  local sum = E.TallySummary(NOW + 2)
  expect_eq(sum.total, 1500, "total")
  expect_eq(sum.month, 1500, "este mes")
  expect_eq(sum.items[1].g, 1500, "la receta")
  expect_eq(sum.noCost, 0, "sin coste apuntado")
  -- Pagaste cada tela a 60 y no a 40: 100 más por bolsa
  ES.db.earnTally = nil
  S.Paid = function(id) return id == CLOTH and 60 or nil end
  Batch(5, 1000)
  S.Paid = function() end
  S.Add(NOW + 1, "sale", BAG, 2, 1000, 100)
  expect_eq(E.TallySummary(NOW + 2).total, 1300, "con lo pagado de verdad")
  -- A perder
  ES.db.earnTally = nil
  Batch(1, 5000)
  S.Add(NOW + 1, "sale", BAG, 1, 1000, 0)
  expect_eq(E.TallySummary(NOW + 2).total, -4000, "a perder")
  -- Lo de antes de apuntar materiales: no se inventa, y se dice cuántas son
  ES.db.earnTally = { v = 1, pool = { [BAG] = { { NOW, 1 } } }, items = { [BAG] = { u = 3, g = 900 } }, months = {} }
  S.Add(NOW + 1, "sale", BAG, 1, 300, 0)
  sum = E.TallySummary(NOW + 2)
  expect_eq(sum.total, 1200, "lo de antes, sin restar")
  expect_eq(sum.noCost, 4, "unidades sin coste")
  S.Paid, ES.db.earnTally = savedPaid, nil
end)

test("Listas: indicador de scroll con la última fila difuminada, y ResetScrolls las sube todas", function()
  local parent = CreateFrame("Frame", nil, UIParent)
  local scroll = ES.UI.WheelScroll(parent)
  local content = CreateFrame("Frame", nil, scroll)
  scroll:SetScrollChild(content)
  local ind = scroll.cjIndicator
  expect(ind, "la guía se pone sola al poner el contenido")
  expect_eq(ES.UI.ScrollIndicator(scroll, content, 8), ind, "pedirla otra vez da la misma")
  content.GetHeight = function() return 500 end
  scroll.GetHeight = function() return 200 end
  ind.GetHeight = function() return 200 end
  ind:Update()
  expect(ind:IsShown(), "con más contenido del que cabe, se ve")
  expect(ind.fade:IsShown(), "la última fila, difuminada")
  scroll:SetVerticalScroll(300)
  expect(not ind.fade:IsShown(), "al final, sin difuminar")
  ES.UI.ResetScrolls(parent)
  expect_eq(scroll:GetVerticalScroll(), 0, "arriba")
  expect(ind.fade:IsShown(), "y vuelve a difuminarse")
  content.GetHeight = function() return 150 end
  ind:Update()
  expect(not ind:IsShown() and not ind.fade:IsShown(), "si cabe, ni guía ni difuminado")
end)

-- (openspec release-without-gold-tab, Bruno 25-12) La versión sin Mi oro, con lo guardado por la que sí lo lleva
test("sin Mi oro: lo guardado por la versión que lo lleva abre bien, Inversiones es una pestaña y no se pierde nada", function()
  local db = Fixtures.State("scan")
  db.lastPage = "gold"
  db.tabOrder = { "gold", "calc", "home", "shopping", "money", "farm", "inventory", "favor", "patterns" }
  db.hiddenTabs = { favor = true }
  db.goldWidgets, db.goldScope = { "today", "earned" }, "char"
  CraftersJournalCommunity = { v = 1, farms = {} } -- (con la app, Mi oro era la portada)
  NOW = T0
  Boot(db)
  RunTimers()
  expect(ES.CreateGoldPage == nil and ES.GoldWidgets == nil, "sigue Mi oro")
  expect(ES.Tabs.Info("gold") == nil, "sigue su pestaña")
  expect_eq(ES.Tabs.StartKey(), "calc", "se abre en la siguiente de tu orden")
  OpenMain()
  local f = ES:GetMainFrame()
  expect(f.pages.gold == nil and f.goldSub == nil, "ni su página ni las subpestañas")
  ES:SelectPage("gold")
  expect_eq(ES.db.lastPage, "calc", "pedir Mi oro lleva a la de inicio")
  ES:SelectPage("invest")
  local tab
  for _, x in ipairs(f.tabs) do if x:IsShown() and x.selected[1]:IsShown() then tab = x.key end end
  expect_eq(tab, "invest", "Inversiones, con su icono marcado")
  expect(not f.back:IsShown(), "sin Volver en Inversiones")
  ES:SelectPage("investItem")
  expect(f.back:IsShown(), "Volver, en el detalle de una inversión")
  -- Al volver a la otra versión, todo como estaba
  expect_eq(ES.db.tabOrder[1], "gold", "tu orden de pestañas")
  expect_eq(table.concat(ES.db.goldWidgets, ","), "today,earned", "tus widgets")
  expect_eq(ES.db.goldScope, "char", "toda la cuenta o este personaje")
  -- El registro sigue apuntando
  Start(1000)
  FireEvent("MERCHANT_SHOW")
  Change(500)
  expect_eq(Today().inc.vendor, 500, "el oro se sigue apuntando")
end, { boot = false })

-- openspec gold-log-keep-more: Mi oro (sin publicar) enseña hasta 90 días. Lo que se borre antes no vuelve
test("registro de oro: el detalle de 90 días de quien juega mucho sigue ahí al volver a entrar", function()
  local GB = ES.GoldBook
  local days, perDay = 89, 50 -- (4.450 movimientos)
  local moves = {}
  for d = days, 1, -1 do
    for k = 1, perDay do moves[#moves + 1] = { t = NOW - d * 86400 + k, d = 1, c = "vendor", g = #moves + 1, k = "vsale", i = 2589, n = 1 } end
  end
  ES.db.goldBook = { v = GB.VERSION, chars = { [ES:CharKey()] = { days = { [GB.Day(NOW)] = { gold = #moves } }, moves = moves } } }
  GB.Prune(NOW)
  local kept = ES.db.goldBook.chars[ES:CharKey()].moves
  expect_eq(#kept, days * perDay, "se han borrado movimientos")
  expect_eq(GB.Day(kept[1].t), GB.Day(NOW - days * 86400 + 1), "el más viejo")
end)

---------------------------------------------------------------------------
-- openspec gold-history-forever (Bruno 26-12: «que no se borre»): el detalle viejo se suma por día
---------------------------------------------------------------------------
-- Lo ganado y gastado por día y todo lo que se sabe de cada movimiento, de los sueltos y de los sumados
local function Everything()
  local by, n = {}, 0
  local function Put(day, key, cat, k, i, z, p, d, units, x)
    local id = table.concat({ day, key, cat, tostring(k), tostring(i), tostring(z), tostring(p), d > 0 and "+" or "-" }, "|")
    by[id] = by[id] or { 0, 0, 0 }
    by[id][1], by[id][2], by[id][3] = by[id][1] + d, by[id][2] + (units or 0), by[id][3] + (x or 1)
    n = n + 1
  end
  for key, c in pairs(ES.db.goldBook.chars) do
    for _, m in ipairs(c.moves or {}) do Put(GB.Day(m.t), key, m.c, m.k, m.i, m.z, m.p, m.d, m.n, m.x) end
  end
  GB.EachOld("0000-00-00", "9999-99-99", function(o) Put(o.day, o.key, o.c, o.k, o.i, o.z, o.p, o.d, o.n, o.x) end)
  local out = {}
  for id, v in pairs(by) do out[#out + 1] = id .. "=" .. table.concat(v, "/") end
  table.sort(out)
  return table.concat(out, "\n"), n
end

-- `chars` personajes que juegan `days` días con `perDay` movimientos al día
local function Year(chars, days, perDay)
  local root = { v = GB.VERSION, chars = {} }
  local zones = { "Tanaris", "Zul'Farrak", "Bahía; del, \"Botín\" 100%", "Un'Goro" }
  for c = 1, chars do
    local list, book, gold = {}, {}, 1000000
    for d = days, 0, -1 do
      for k = 1, perDay do
        local kind = k % 4
        local delta = (kind == 3 and -1 or 1) * (10 + (k * 7 + d) % 900)
        gold = gold + delta
        local m = { t = NOW - d * DAY - perDay * 20 + k * 20, d = delta, g = gold }
        if kind == 0 then m.c, m.z, m.x = "loot", zones[1 + (d + k) % 4], 1 + k % 5
        elseif kind == 1 then m.c, m.k, m.i, m.n, m.nm = "vendor", "vsale", 2000 + (k + d) % 30, 1 + k % 20, "Algo"
        elseif kind == 2 then m.c, m.p = "mail", k % 3 == 0 and "Ana, la; de %3B" or "Bea"
        else m.c, m.k, m.i, m.n = "ah", "post", 3000 + k % 10, 5 end
        list[#list + 1] = m
      end
      book[GB.Day(NOW - d * DAY)] = { gold = gold, inc = { loot = 5 }, out = { ah = 3 } }
    end
    root.chars[c == 1 and ES:CharKey() or ("Alter" .. c .. "-Player-1-0000000" .. c)] = { name = "P" .. c, days = book, moves = list }
  end
  ES.db.goldBook = root
  return root
end

test("un año de oro: ni un cobre, unidad, zona o persona se pierde al sumar lo viejo por día", function()
  Start(1000)
  local root = Year(3, 365, 40)
  local before = Everything()
  local daysBefore = 0
  for _, c in pairs(root.chars) do for _ in pairs(c.days) do daysBefore = daysBefore + 1 end end
  GB.Prune(NOW)
  local steps, worst = 0, 0
  while true do
    local left = 0
    for _, c in pairs(root.chars) do left = left + #c.moves end
    if not ES.Archive.Step(NOW) then break end
    for _, c in pairs(root.chars) do left = left - #c.moves end
    steps, worst = steps + 1, math.max(worst, left)
    if steps == 50 then expect_eq(Everything(), before, "a medias (se cierra el juego) también cuadra") end
    if steps > 5000 then error("no acaba") end
  end
  expect(worst <= GB.COMPACT_STEP, "un paso de %d movimientos", worst)
  local after = Everything()
  expect(after == before, "lo sumado no cuadra con lo de antes")
  local daysAfter = 0
  for _, c in pairs(root.chars) do
    for _ in pairs(c.days) do daysAfter = daysAfter + 1 end
    expect(#c.moves <= GB.MAX_MOVES and c.moves[1].t >= NOW - GB.MOVE_DAYS * DAY, "quedan sueltos de más")
  end
  expect_eq(daysAfter, daysBefore, "días")
  local r = GB.Report(GB.AddDays(GB.Day(), -364), GB.Day())
  expect(r.start > 0 and r.days[1].total > 0, "la gráfica de un año empieza vacía")
end)

test("tope de la cuenta: con muchos personajes salen los movimientos más viejos, sin perder nada", function()
  Start(1000)
  local root = Year(6, 80, 60)
  local before = Everything()
  while ES.Archive.Step(NOW) do end
  local n = 0
  for _, c in pairs(root.chars) do n = n + #c.moves end
  expect_eq(n, GB.MAX_ALL_MOVES, "movimientos sueltos de la cuenta")
  expect(Everything() == before, "se ha perdido algo")
end)

test("lo viejo se suma un rato después de entrar y nunca en combate", function()
  Start(1000)
  local root = Year(1, 200, 5)
  local c = root.chars[ES:CharKey()]
  local n = #c.moves
  GB.Reset()
  FireEvent("PLAYER_ENTERING_WORLD")
  expect_eq(#c.moves, n, "al entrar, nada")
  local A, saved = ES.Archive, InCombatLockdown
  expect(A.frame:IsShown(), "no queda apuntado para después")
  A.Tick(A.START_DELAY - 1)
  expect_eq(#c.moves, n, "antes de tiempo")
  InCombatLockdown = function() return true end
  A.Tick(2)
  expect_eq(#c.moves, n, "en combate")
  InCombatLockdown = function() return false end
  A.Tick(A.COMBAT_WAIT + 1)
  expect(#c.moves < n, "al acabar el combate no sigue")
  for _ = 1, 2000 do if A.frame:IsShown() then A.Tick(1) end end
  InCombatLockdown = saved
  expect(not A.frame:IsShown(), "sigue gastando con todo hecho")
  expect(c.moves[1].t >= NOW - GB.MOVE_DAYS * DAY, "queda algo viejo")
end)

-- La actualización, con los datos de verdad guardados por la 0.80.9 (tools/tests/real)
test("actualizar desde la 0.80.9 con datos reales: no se pierde ningún día, movimiento ni venta", function()
  local db = RealData("db").CraftersJournalDB
  local function Count(d)
    local r = { days = 0, play = 0, gold = 0, moves = 0, net = 0, lines = 0, units = 0, chars = 0 }
    for _, c in pairs(d.goldBook and d.goldBook.chars or {}) do
      r.chars = r.chars + 1
      for _, day in pairs(c.days) do r.days, r.gold, r.play = r.days + 1, r.gold + (day.gold or 0), r.play + (day.play or 0) end
      for _, m in ipairs(c.moves or {}) do r.moves, r.net = r.moves + 1, r.net + m.d end
      for _, text in pairs(c.old or {}) do
        ES.Archive.Each(text, GB.OLD_KEYS, function(f) r.moves, r.net = r.moves + f[9], r.net + (f[6] == "-" and -f[7] or f[7]) end)
      end
    end
    for _, c in pairs(d.sales and d.sales.chars or {}) do
      for _, lines in pairs(c.days) do for _, l in ipairs(lines) do r.lines, r.units = r.lines + 1, r.units + l[4] end end
      for _, text in pairs(c.old or {}) do ES.Archive.Each(text, ES.Sales.OLD_KEYS, function(f) r.lines, r.units = r.lines + f[6], r.units + f[3] end) end
    end
    return r
  end
  -- (sin las correcciones de una vez, que parten movimientos: tienen sus pruebas)
  if db.goldBook then db.goldBook.logFix, db.goldBook.lootFix = 1, 1 end
  Boot(db)
  local a = Count(ES.db)
  GB.Prune(NOW)
  ES.Sales.Prune(NOW)
  -- Y pasado un año sin tocar nada, todo a la suma
  local later = NOW + 400 * DAY
  while ES.Archive.Step(later) do end
  local b = Count(ES.db)
  note("%d personajes, %d días, %d movimientos y %d líneas", a.chars, a.days, a.moves, a.lines)
  expect(a.chars > 0, "los datos reales no traen el registro de oro")
  -- (los movimientos de botín llevan sus veces: al sumarse cuentan las veces, así que se comparan los netos)
  for _, k in ipairs({ "chars", "days", "gold", "play", "net", "lines", "units" }) do expect_eq(b[k], a[k], k) end
end, { boot = false })

test("Depósitos: tres objetos a la vez son tres subastas, y se reconocen los tres", function()
  Start(1000000)
  ES.db.goldBook = nil
  FireEvent("AUCTION_HOUSE_SHOW")
  ES.Sales.Add(NOW, "post", 14046, 3, 16000)
  Change(-3442) Change(-3442) Change(-3442) Change(-3442)
  FireEvent("AUCTION_HOUSE_CLOSED")
  local moves = ES.db.goldBook.chars[ES:CharKey()].moves
  for i = 1, 3 do expect(moves[i].k == "post" and moves[i].i == 14046 and moves[i].n == 1, "el depósito %d", i) end
  expect_eq(moves[4].i, nil, "un cuarto no es suyo")
end)
