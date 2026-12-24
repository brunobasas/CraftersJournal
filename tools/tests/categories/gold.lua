-- Diario de oro (GoldBook.lua, openspec add-gold-book): saldo diario por personaje,
-- ingresos y gastos por categoría según el contexto, poda de 120 días y la opción.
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

test("poda: fuera lo de más de 120 días y lo roto", function()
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
  expect_eq(c.days[old], nil, "día de hace 130")
  expect(c.days[kept], "día de hace 100")
  expect_eq(c.days[kept].inc.vendor, 3, "categoría buena")
  expect_eq(c.days[kept].inc.bogus, nil, "categoría desconocida")
  expect_eq(c.days[kept].out, nil, "out roto")
  expect_eq(c.days["ayer"], nil, "clave que no es fecha")
  expect_eq(root.chars["Otro-Player-1-2"], nil, "personaje sin días que guardar")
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

test("Extracto: poda de 35 días y de 2.000, y lo roto fuera", function()
  Start(1000)
  local c = ES.db.goldBook.chars[ES:CharKey()]
  c.moves = { { t = NOW - 40 * DAY, d = 5, c = "ah", g = 5 }, { t = NOW, d = 1, c = "bank", g = 1 }, "mal",
    { t = NOW - DAY, d = 7, c = "vendor", g = 1007 } }
  GB.Prune(NOW)
  expect_eq(#c.moves, 1, "solo el bueno")
  expect_eq(c.moves[1].d, 7, "el del vendedor")
  c.moves = {}
  for i = 1, GB.MAX_MOVES + 5 do GB.AddMove(c, 1, "loot", i) end
  expect_eq(#c.moves, GB.MAX_MOVES, "tope de movimientos")
  expect_eq(c.moves[1].g, 6, "se van los más viejos")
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
      -- El libro de ventas con lo que pasó (anuncios, caducadas y retiradas, ventas) y los anuncios
      -- marcados en el extracto (lo que leerán Inversiones y Mi oro)
      local got = { post = 0, lost = 0, sale = 0, saleNet = 0 }
      for _, lines in pairs(ES.Sales.Root().chars[ES:CharKey()] and ES.Sales.Root().chars[ES:CharKey()].days or {}) do
        for _, l in ipairs(lines) do
          if l[3] == ID then
            if l[2] == "post" then got.post = got.post + l[4]
            elseif l[2] == "expire" or l[2] == "cancel" then got.lost = got.lost + l[4]
            elseif l[2] == "sale" then got.sale, got.saleNet = got.sale + l[4], got.saleNet + l[4] * l[5] - l[6] end
          end
        end
      end
      expect_eq(got.post, inv.postUnits, "anunciado en el libro: " .. where)
      expect_eq(got.lost, inv.lost, "caducado o retirado en el libro: " .. where)
      expect_eq(got.sale, inv.soldUnits, "vendido en el libro: " .. where)
      expect_eq(got.saleNet, inv.soldNet, "cobrado neto en el libro: " .. where)
      local stamped = 0
      for _, m in ipairs(c.moves or {}) do if m.k == "post" and m.i == ID then stamped = stamped + 1 end end
      expect_eq(stamped, inv.posts, "cada depósito con su objeto en el extracto: " .. where)
      local listed = ES.Sales.Listed(ID)
      expect(listed and listed >= 0 and listed <= inv.postUnits, "anunciado imposible (%s): %s", tostring(listed), where)
      if got.post ~= inv.postUnits or got.saleNet ~= inv.soldNet or stamped ~= inv.posts then return false end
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