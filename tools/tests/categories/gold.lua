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
test("Mi oro: oro ahora, hoy y 7 días con las cuentas de la web (arrastre, renombre, personaje nuevo, correo neto)", function()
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
  -- (los 2000 con los que aparece Bea ya los tenía: no son un cambio)
  expect_eq(sum.week, 82000 - 50000 - 2000, "cambio en 7 días")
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
  -- Comprobación: fin - inicio - lo que ya tenían los nuevos = Σ(cambio de cada día)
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

-- (Bruno 24-12) «como una cuenta corriente… tenemos que auditar si funciona bien»: cada movimiento con
-- su objeto y el saldo de la cuenta; cuadra al cobre con los días y con el oro de ahora
test("Extracto: cada movimiento con su objeto y el saldo; cuadra con los días y el oro de ahora", function()
  Start(100000)
  Hooks()
  -- Venta de la AH al cobrar el correo (Sales avisa antes del dinero)
  FireEvent("MAIL_SHOW")
  GB.Note("sale", 2589, 20)
  TakeInboxMoney(1)
  Change(950)
  FireEvent("MAIL_CLOSED")
  NOW = NOW + 10
  -- Vendedor: el aviso de las bolsas llega después del dinero
  FireEvent("MERCHANT_SHOW")
  Change(300)
  GB.Note("vsale", 2589, 3)
  RepairAllItems()
  Change(-2000)
  FireEvent("MERCHANT_CLOSED")
  -- Un depósito justo tras reparar no se pega a la reparación, ni 60 s después a otro gasto
  GB.Note("post", 2589, 5)
  NOW = NOW + 60
  Change(-40)
  -- Juegas en otro PC: al volver hay 5000 más sin apuntar
  NOW = NOW + 3600
  MONEY = MONEY + 5000
  GB.Reset()
  FireEvent("PLAYER_ENTERING_WORLD")
  Change(-100)
  local rows = GB.Statement()
  expect_eq(rows[1].d, -100, "el más nuevo, arriba")
  expect_eq(rows[1].balance, MONEY, "el saldo de arriba es tu oro")
  expect_eq(rows[1].balance, GB.Summary().now, "y el oro de ahora de Mi oro")
  local gap, sale, vsale, repair, late
  for _, r in ipairs(rows) do
    if r.gap then gap = r end
    if r.k == "sale" then sale = r end
    if r.k == "vsale" then vsale = r end
    if r.c == "repair" then repair = r end
    if r.d == -40 then late = r end
  end
  expect(gap and gap.d == 5000, "falta la fila sin apuntar de 5000")
  expect(sale and sale.d == 950 and sale.i == 2589 and sale.n == 20, "la venta sin su objeto")
  expect(ES.GoldMoveTitle(sale):find(ES.L["Venta en la AH"], 1, true), "título: %s", ES.GoldMoveTitle(sale))
  expect(vsale and vsale.d == 300, "la venta al vendedor sin su objeto")
  local cs = {} for _, r in ipairs(rows) do cs[#cs + 1] = tostring(r.c) .. ":" .. tostring(r.d) .. ":" .. tostring(r.i) end
  expect(repair and not repair.i, "la reparación no lleva objeto: %s", table.concat(cs, " "))
  expect(late and not late.i, "el depósito de hace 60 s no se pega a otro gasto")
  -- Cada fila: saldo = el de la de abajo + su importe
  for i = 1, #rows - 1 do
    expect_eq(rows[i].balance, rows[i + 1].balance + rows[i].d, "saldo de la fila " .. i)
  end
  expect_eq(rows[#rows].balance - rows[#rows].d, 100000, "el primero sale de tu oro de antes")
  -- Σ movimientos apuntados = ganado - gastado del día (lo mismo que ve /gold)
  local day, s = Today(), 0
  for _, r in ipairs(rows) do if not r.gap then s = s + r.d end end
  local inc, out = 0, 0
  for _, v in pairs(day.inc or {}) do inc = inc + v end
  for _, v in pairs(day.out or {}) do out = out + v end
  expect_eq(s, inc - out, "los movimientos no cuadran con el día")
  -- Las filas de la pestaña: la cabecera y hoy, abierto, con su saldo al cerrar el día
  local lines = ES:GoldLines()
  expect(lines[1].head, "primero, los títulos de las columnas")
  expect_eq(lines[2].extractDay, GB.Day(), "hoy, arriba")
  expect(lines[2].open, "hoy abierto")
  expect(lines[2].value:find(ES.Money(MONEY - MONEY % 100), 1, true), "saldo del día: %s", tostring(lines[2].value))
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

-- (Bruno 24-12) «muy bonita… lo que has gastado más esta semana, mes… tu mejor inversión, cuánto has
-- ganado», con su gráfica; y la pestaña solo con la app
test("Mi oro: el panel (ganado, gastado, en qué, gráfica, mejor inversión) y solo con la app", function()
  Start(1000)
  local AD, T = GB.AddDays, GB.Day()
  ES.db.goldBook = { v = 1, chars = {
    ["Ana-Player-1-A"] = { name = "Ana", days = {
      [AD(T, -20)] = { gold = 50000, out = { taxi = 3000 } },
      [AD(T, -3)] = { gold = 80000, inc = { ah = 40000, mail = 5000 }, out = { repair = 15000 } },
      [AD(T, -1)] = { gold = 95000 },
      [T] = { gold = 90000, out = { repair = 5000, vendor = 1000 } },
    } },
  } }
  local dash = ES:GoldDashboard(T, "week")
  expect_eq(dash.week.inc, 45000, "ganado en 7 días")
  expect_eq(dash.week.out, 21000, "gastado en 7 días")
  expect_eq(dash.month.out, 24000, "gastado en 30 días (con el vuelo)")
  expect_eq(dash.spent[1].cat, "repair", "en lo que más gastaste")
  expect_eq(dash.spent[1].v, 20000, "reparaciones de la semana")
  expect_eq(dash.earned[1].cat, "ah", "lo que más te dio")
  expect_eq(ES:GoldDashboard(T, "month").spent[2].cat, "taxi", "el mes trae el vuelo")
  -- La gráfica: desde el primer día con datos, hasta hoy
  local pts = ES:GoldChartPoints(T, 30)
  expect_eq(#pts, 21, "desde el primer día con oro (hace 20) hasta hoy")
  expect_eq(pts[#pts].dayText, T, "el último es hoy")
  expect_eq(pts[#pts].price, 90000, "oro de hoy")
  expect_eq(#ES:GoldChartPoints(T, 1), 0, "con un solo día, sin gráfica")
  -- La página con el panel se pinta sin errores, y el panel va encima de la lista
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  OpenPage("gold")
  ES:RenderGold()
  local page = ES.goldPage
  expect(page.dash:IsShown(), "sin panel")
  expect(page.topPad and page.topPad > 300, "la lista no deja sitio al panel: %s", tostring(page.topPad))
  expect(page.dash.earned.total:GetText():find("4", 1, true), "ganado: %s", tostring(page.dash.earned.total:GetText()))
  expect_eq(page.dash.spent.list[1].cat, "repair", "barras de gasto")
  page.range.buttons[3]:GetScript("OnClick")()
  expect_eq(page.goldRange, 90, "90 días")
  page.range.buttons[2]:GetScript("OnClick")()
  expect_eq(page.goldRange, 30, "un solo periodo: 30 días")
  expect_eq(page.dash.spent.list[2].cat, "taxi", "el mes en las barras")
  -- Arriba, toda la cuenta al cobre: el guardado de cada personaje con el conectado en vivo (Bruno 24-12)
  ES.db.goldBook.chars["Bea-Player-1-B"] = { name = "Bea", class = "MAGE", days = { [AD(T, -2)] = { gold = 1234 } } }
  ES.db.goldBook.chars[ES:CharKey()] = { name = "Bruno", days = { [T] = { gold = 777 } } } -- (viejo: manda GetMoney)
  MONEY = 4321
  local live = GB.Live()
  expect_eq(live.mine, 4321, "en tu bolsa, en vivo")
  expect_eq(live.account, 90000 + 1234 + 4321, "toda la cuenta")
  expect_eq(live.chars, 3, "personajes")
  expect_eq(live.list[1].name, "Ana", "de más a menos")
  local me
  for _, x in ipairs(live.list) do if x.me then me = x end end
  expect(me and me.gold == 4321, "el conectado marcado y en vivo")
  ES:RenderGold()
  expect(page.dash.hero.value:GetText():find(ES.Money(live.account), 1, true), "la cuenta arriba: %s", tostring(page.dash.hero.value:GetText()))
  expect(page.dash.hero.rows[1].name:IsShown() and page.dash.hero.rows[3].name:IsShown(), "desglose por personaje")
  -- El extracto, detrás del botón de la cabecera
  page.action:GetScript("OnClick")()
  expect_eq(page.goldView, "statement", "al extracto")
  expect(not page.dash:IsShown(), "en el extracto no salen las tarjetas")
  expect(page.range:IsShown(), "el periodo manda también en el extracto")
  expect(page.tabs:IsShown() and page.tabs.value == "statement", "las pestañas, en Extracto")
  expect_eq(page.topPad, 0, "el extracto empieza arriba")
  expect(page.back:IsShown() and page.back._points[1][1] == "LEFT" and not page.action:IsShown(), "Volver, a la izquierda")
  page.back:GetScript("OnClick")()
  expect_eq(page.goldView, "summary", "vuelta al resumen")
  -- Lo que más oro te ha dado: de las transacciones (cobrado menos pagado por objeto), no de Inversiones
  ES.db.goldBook.chars["Ana-Player-1-A"].moves = {
    { t = NOW - 20 * DAY, d = 9000, c = "ah", g = 60000, k = "sale", i = 12, n = 1 },
    { t = NOW - 2 * DAY, d = -1000, c = "ah", g = 59000, i = 10, n = 2 },
    { t = NOW - DAY, d = 3000, c = "ah", g = 62000, k = "sale", i = 10, n = 2 },
    { t = NOW, d = 500, c = "vendor", g = 62500, k = "vsale", i = 11, n = 1 },
  }
  local top = ES:GoldTopItems(T, 7, 3)
  expect_eq(#top, 2, "los dos objetos de la semana")
  expect_eq(top[1].itemID, 10, "el que más deja primero")
  expect_eq(top[1].net, 2000, "cobrado menos pagado")
  expect_eq(top[1].sold, 2, "vendidas")
  expect_eq(top[1].bought, 2, "compradas")
  expect_eq(ES:GoldTopItems(T, 30, 3)[1].itemID, 12, "en 30 días entra la vieja")
  ES:RenderGold()
  page.dash.top.rows[1]:GetScript("OnClick")(page.dash.top.rows[1])
  expect_eq(page.goldView, "item", "clic: sus movimientos")
  expect_eq(page.goldItem, 12, "del objeto pulsado (30 días)")
  page.back:GetScript("OnClick")()
  expect_eq(page.goldView, "summary", "vuelta")
  -- Ganado y gastado se pulsan: los orígenes y el detalle del primero
  page.dash.earned.onClick()
  expect_eq(page.goldView, "earned", "a la tabla de lo ganado")
  local lines, origins = ES:GoldDetailLines(T, "earned", 7)
  expect_eq(origins.cat, "ah", "el primer origen, elegido")
  local sale
  for _, l in ipairs(lines) do if l.item == 10 then sale = l end end
  expect(sale and sale.group.total == 3000, "la venta, dentro")
  for _, l in ipairs((ES:GoldDetailLines(T, "spent", 7))) do expect(not (l.move and l.move.d > 0), "en lo gastado no hay cobros") end
  page.back:GetScript("OnClick")()
  -- (Bruno 27-12) Sin la app, Mi oro entero; solo cambia en qué pestaña se abre el addon
  local saved, savedP = CraftersJournalCommunity, CraftersJournalPrices
  CraftersJournalCommunity, CraftersJournalPrices = nil, nil
  ES:RenderGold()
  expect(page.dash:IsShown() and page.dash.hero:IsShown() and page.dash.earned:IsShown(), "sin la app faltan tus cifras")
  expect(page.action:IsShown() and page.range:IsShown() and page.edit:IsShown(), "y sus botones")
  expect(ES.Tabs.StartKey() ~= "gold", "sin la app se abre en la de siempre")
  CraftersJournalCommunity = { v = 1, farms = {} }
  expect_eq(ES.Tabs.StartKey(), "gold", "con la app, Mi oro es la portada")
  CraftersJournalCommunity, CraftersJournalPrices = saved, savedP
end)
-- Lo que te ha dado Ganar dinero (openspec add-earn-tally)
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
  local none = E.TallySummary()
  expect(none.units == 0 and none.left == 5 and none.total == 0, "sin ventas: solo lo que queda por vender")
  -- Vende 20: cuentan 5 (la parte de lo cobrado: 20 × 3000 - 3000 de comisión = 57000 → 5/20 = 14250)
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
  -- En Mi oro: la sección encima del extracto, con el total y el objeto
  local lines = ES:GoldLines(GB.Day(NOW))
  expect_eq(lines[1].section, ES.L["Con Ganar dinero"], "sección primero")
  expect(lines[2].title:find(ES.Money(14650), 1, true), "total: %s", tostring(lines[2].title))
  expect_eq(lines[3].item, BAG, "fila del objeto")
  -- Lo roto se quita sin fallar
  ES.db.earnTally.items[BAG].u = "x"
  ES.db.earnTally.pool[OTHER] = { { "a", 1 } }
  ES.db.earnTally.months.bad = { g = 1 }
  expect_eq(E.TallySummary(NOW), nil, "roto fuera")
  expect_eq(ES.db.earnTally.pool[OTHER], nil, "bote roto fuera")
  ES.db.earnTally = nil
end)

-- (link-batch-invest, 25-12) Enseñaba lo cobrado como si fuera beneficio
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
  -- 5 bolsas con 1000 de materiales; se venden 2: 2000 - 100 de comisión - 400 de materiales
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
  -- A perder: el título lo dice
  ES.db.earnTally = nil
  Batch(1, 5000)
  S.Add(NOW + 1, "sale", BAG, 1, 1000, 0)
  expect_eq(E.TallySummary(NOW + 2).total, -4000, "a perder")
  local title = ES:GoldLines(GB.Day(NOW), "earn")[2].title
  expect_eq(title, string.format(ES.L["Te ha costado %s"], ES.Money(4000)), "título a perder")
  -- Lo de antes de apuntar materiales: no se inventa, y se dice cuántas son
  ES.db.earnTally = { v = 1, pool = { [BAG] = { { NOW, 1 } } }, items = { [BAG] = { u = 3, g = 900 } }, months = {} }
  S.Add(NOW + 1, "sale", BAG, 1, 300, 0)
  sum = E.TallySummary(NOW + 2)
  expect_eq(sum.total, 1200, "lo de antes, sin restar")
  expect_eq(sum.noCost, 4, "unidades sin coste")
  S.Paid, ES.db.earnTally = savedPaid, nil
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
-- Con todos los widgets a la vista (gold-widgets: de inicio salen seis)
local function AllWidgets()
  ES.db.goldWidgets = {}
  for i, def in ipairs(ES.GOLD_BLOCKS) do ES.db.goldWidgets[i] = def.key end
end
-- (Bruno 24-12) La portada, de bloques sueltos; el periodo de arriba cambia todos
test("Mi oro: bloques (ritmo, récords, oro por hora) y el periodo los cambia todos", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} } -- (con la app)
  local AD, T = GB.AddDays, GB.Day()
  local key = ES:CharKey()
  ES.db.goldBook = { v = 1, chars = {
    ["Ana-Player-1-A"] = { name = "Ana", days = {
      [AD(T, -20)] = { gold = 50000, inc = { ah = 20000 }, play = 7200 },
      [AD(T, -3)] = { gold = 80000, inc = { ah = 40000 }, out = { repair = 10000 }, play = 18000 },
      [AD(T, -1)] = { gold = 75000, out = { repair = 5000 } },
    }, moves = {
      { t = NOW - 20 * DAY, d = 20000, c = "ah", g = 50000, k = "sale", i = 12, n = 4 },
      { t = NOW - 3 * DAY, d = 40000, c = "ah", g = 90000, k = "sale", i = 10, n = 2 },
    } },
  } }
  ES.db.sales = { v = 1, chars = { [key] = { name = "Bruno", days = {
    [AD(T, -20)] = { { NOW - 20 * DAY, "sale", 12, 4, 5000, 0 }, { NOW - 20 * DAY, "expire", 12, 4, 0, 0 } },
    [AD(T, -3)] = { { NOW - 3 * DAY, "sale", 10, 2, 21000, 2000 }, { NOW - 3 * DAY, "buy", 9, 10, 100, 0 } },
  } } } }
  local s7, s30 = ES:GoldStats(T, 7), ES:GoldStats(T, 30)
  expect_eq(s7.playSecs, 18000, "tiempo jugado en 7 días")
  expect_eq(s30.playSecs, 25200, "y en 30")
  expect_eq(s7.best.net, 30000, "mejor día de la semana")
  expect_eq(s7.worst.net, -5000, "peor día")
  expect_eq(s30.peak.total, 80000, "máximo de oro")
  -- La página: todos los bloques, y el periodo los cambia todos
  AllWidgets()
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView = "summary"
  page.range.buttons[1]:GetScript("OnClick")()
  local d = page.dash
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    if def.key ~= "earn" and def.key ~= "cooldowns" and def.key ~= "app" and def.key ~= "sales" then expect(d[def.key], "falta el bloque %s", def.key) expect(d[def.key]:IsShown(), "con datos sale el bloque %s", def.key) end
  end
  local function Snap()
    return { earned = d.earned.total:GetText(), top = #d.top.items,
      pace = d.pace.value:GetText(), hour = d.pace.rows[2].value:GetText() }
  end
  local a = Snap()
  page.range.buttons[2]:GetScript("OnClick")()
  local b = Snap()
  for _, k in ipairs({ "earned", "top", "pace", "hour" }) do
    expect(a[k] ~= b[k], "el bloque %s no cambia con el periodo: %s", k, tostring(a[k]))
  end
  expect_eq(b.top, 2, "en 30 días entra el objeto viejo")
  -- (gold-fewer-cards, Bruno 29-12) Tu ritmo lleva el mejor día y el oro por hora
  expect_eq(d.pace.rows[1].value:GetText(), ES.UI.Signed(-s30.best.net), "el mejor día")
  expect_eq(d.pace.rows[2].label:GetText(), ES.L["Neto por hora"], "por hora")
  -- (Bruno 29-12: «22g al día» y «1005g en 30 días» no cuadraban) suma el oro de ahora, y el texto lo dice
  expect_eq(d.pace.rows[3].label:GetText(), ES.L["Tendrás en 30 días"], "el oro que tendrás")
  expect_eq(d.pace.rows[3].value:GetText(), ES.Money(GB.Live().account + s30.change / s30.span * 30), "el de ahora más 30 días así")
  for _, k in ipairs({ "invest", "records", "hour", "ah" }) do expect(not ES.GoldWidgets.Info(k), "%s sigue", k) end
  expect(not (d.earn and d.earn:IsShown()), "Ganar dinero sin lote: fuera (Bruno 24-12: nada de tarjetas vacías)")
  -- El tiempo jugado: se suma cada minuto y un salto largo no cuenta
  GB.Reset()
  GB.TickPlay(NOW)
  GB.TickPlay(NOW + 60)
  GB.TickPlay(NOW + 60 + 3600)
  expect_eq(ES.db.goldBook.chars[key].days[GB.Day()].play, 60, "un minuto; la hora dormida no")
end)
-- (Bruno 24-12 y 27-12) Mi oro, la portada, en su pestaña; Inversiones sigue en la suya
test("Mi oro es la primera pestaña e Inversiones tiene la suya", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  ES.db.tabOrder, ES.db.hiddenTabs = nil, nil
  expect_eq(ES.Tabs.Order()[1], "gold", "la primera en el orden de siempre")
  expect(ES.Tabs.Info("invest"), "Inversiones, con su icono")
  local f = ES:GetMainFrame()
  local function Checked()
    for _, t in ipairs(f.tabs) do if t:IsShown() and t.selected[1]:IsShown() then return t.key end end
  end
  OpenPage("gold")
  expect_eq(Checked(), "gold", "el icono de Mi oro")
  ES:SelectPage("invest")
  expect_eq(Checked(), "invest", "el de Inversiones")
  expect(not f.back:IsShown(), "sin Volver en Inversiones")
  ES:SelectPage("investItem")
  expect_eq(Checked(), "invest", "el detalle, dentro de Inversiones")
  expect(f.back:IsShown(), "con Volver")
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

test("Ganado y Gastado: orígenes de más a menos y cada uno agrupado por su regla, al cobre", function()
  Start(1000)
  local T = DetailBook()
  local o = ES:GoldOrigins(T, 7, "earned")
  expect_eq(o.total, 4000 + 6000 + 900 + 450 + 2300, "total ganado")
  expect_eq(o.list[1].cat, "ah", "la subasta, la primera")
  local seen = {}
  for i, x in ipairs(o.list) do
    seen[x.cat] = true
    if i > 1 then expect(o.list[i - 1].v >= x.v, "de más a menos") end
  end
  expect(not seen.repair and not seen.quest, "sin los orígenes de cero")
  -- Subasta: una fila por objeto con unidades, precio medio y total
  local lines = ES:GoldDetailLines(T, "earned", 7, "ah")
  expect(lines[1].head and #lines[1].cols == 2, "títulos: objeto, unidades, precio medio, total")
  local linen
  for _, l in ipairs(lines) do if l.item == 2589 then linen = l end end
  expect(linen, "Linen Cloth")
  expect_eq(linen.group.units, 30, "unidades de dos ventas")
  expect_eq(linen.group.total, 9000, "total de las dos ventas")
  expect_eq(linen.cols[1], "30", "columna de unidades")
  expect_eq(linen.cols[2], ES.Money(300), "precio medio")
  expect_eq(Sum(lines), 10000, "la subasta cuadra al cobre")
  -- Botín: por zona con los bichos; lo viejo sin zona, por día
  lines = ES:GoldDetailLines(T, "earned", 7, "loot")
  local kinds = {}
  for _, l in ipairs(lines) do if l.group then kinds[#kinds + 1] = l.group.kind .. ":" .. tostring(l.group.label or l.group.day) end end
  expect_eq(table.concat(kinds, " "), "day:" .. T .. " zone:Felwood zone:Tanaris", "el día sin zona y las zonas, lo último arriba")
  expect_eq(lines[4].cols[1], "30", "los bichos de Tanaris")
  expect_eq(Sum(lines), 900, "el botín cuadra")
  -- Vendedor: lo gris en una sola fila
  lines = ES:GoldDetailLines(T, "earned", 7, "vendor")
  local grey, others = nil, 0
  for _, l in ipairs(lines) do
    if l.group and l.group.kind == "grey" then grey = l elseif l.group then others = others + 1 end
  end
  expect(grey and grey.group.total == 400 and grey.group.units == 4, "objetos grises juntos")
  expect_eq(others, 1, "y el resto, por objeto")
  -- Correo: por persona; lo que no tiene movimiento, en su fila para cuadrar
  lines = ES:GoldDetailLines(T, "earned", 7, "mail")
  expect_eq(lines[2].group.kind, "person", "por persona")
  expect_eq(lines[2].group.label, "Ana", "Ana")
  expect_eq(lines[2].cols[1], "2", "envíos")
  expect_eq(lines[#lines].group.kind, "oldday", "sin detalle al final, con su día")
  -- (Bruno 24-12: «se corta y no se entiende»): título corto y la explicación en el tooltip
  expect(lines[#lines].sub:find(ES.L["Sin desglose"], 1, true), "debajo, corto: Sin desglose")
  expect(type(lines[#lines].tooltip) == "function", "la explicación, en el tooltip")
  lines[#lines].tooltip(CreateFrame("Frame"))
  expect_eq(Sum(lines), 2300, "el correo cuadra al cobre")
  -- Gastado: los depósitos juntos al final; las reparaciones por día
  local spent = ES:GoldOrigins(T, 7, "spent")
  expect_eq(spent.list[1].cat, "ah", "lo que más gastaste")
  lines = ES:GoldDetailLines(T, "spent", 7, "ah")
  local posts
  for _, l in ipairs(lines) do if l.group and l.group.kind == "deposits" then posts = l.group end end
  expect(posts and posts.total == 250 and posts.count == 2, "depósitos, juntos")
  expect_eq(Sum(lines), 1250, "lo gastado en la subasta cuadra")
  lines = ES:GoldDetailLines(T, "spent", 7, "repair")
  expect_eq(lines[2].group.day, T, "hoy primero")
  expect_eq(lines[2].cols[1], "2", "dos reparaciones hoy")
  expect_eq(lines[3].group.day, GB.AddDays(T, -1), "luego ayer")
  expect_eq(Sum(lines), 1200, "reparaciones al cobre")
  -- Clic en un objeto: sus ventas una a una, y volver
  local items = ES:GoldDetailLines(T, "earned", 7, "ah", 2589)
  expect(items[1].item == 2589 and not items[1].onClick, "arriba, de qué objeto son")
  local sales = 0
  for _, l in ipairs(items) do if l.move then sales = sales + 1 end end
  expect_eq(sales, 2, "una fila por venta")
  -- En las tablas, hasta la plata; en las tarjetas, oro redondo
  expect_eq(ES.GoldCoins(12345), ES.Money(12300), "plata")
  expect_eq(ES.GoldCoins(45), ES.Money(45), "menos de una de plata, entero")
  expect_eq(ES.GoldRoundGold(25600), ES.Money(30000), "oro redondo")
end)

test("Extracto: un día por fila, hoy abierto, y dentro cada origen que cuadra con el día", function()
  Start(1000)
  local T = DetailBook()
  local lines = ES:GoldExtractLines(T, 7, {}, {})
  expect(lines[1].head and #lines[1].cols == 3, "títulos: día, entró, salió, neto, saldo")
  expect_eq(lines[2].extractDay, T, "hoy primero")
  expect(lines[2].open and lines[2].arrow == "open", "hoy abierto con su flecha")
  local yesterday
  local children, inSum, outSum = {}, 0, 0
  for _, l in ipairs(lines) do
    if l.extractDay == GB.AddDays(T, -1) then yesterday = l end
    if l.child then
      children[#children + 1] = l.child
      local amount = l.child.rest and math.abs(l.child.total) or l.child.total
      local earned = l.child.earned
      if l.child.rest and l.child.total < 0 then earned = not earned end
      if earned then inSum = inSum + amount else outSum = outSum + amount end
    end
  end
  expect(yesterday and not yesterday.open and yesterday.arrow == "closed", "ayer cerrado")
  expect_eq(inSum, 6000 + 900 + 450 + 2300, "lo que entró hoy, al cobre")
  expect_eq(outSum, 1250 + 700, "lo que salió hoy, al cobre")
  local first = children[1]
  expect(first.cat == "ah" and first.earned, "la subasta, primero: %s", tostring(first.key))
  local post
  for _, c in ipairs(children) do
    if c.cat == "ah" and not c.earned then
      for _, g in ipairs(ES.GoldExtractGroups(c)) do if g.kind == "deposits" then post = g end end
    end
  end
  expect(post and post.total == 250, "los depósitos en una fila, dentro de la subasta")
  -- Abrir el botín de hoy: por zona
  local key
  for _, c in ipairs(children) do if c.cat == "loot" then key = T .. "|" .. c.key end end
  local opened = ES:GoldExtractLines(T, 7, {}, { [key] = true })
  local zones = 0
  for _, l in ipairs(opened) do if l.dim and l.group and l.group.kind == "zone" then zones = zones + 1 end end
  expect_eq(zones, 2, "las dos zonas dentro del botín")
  -- Abrir ayer y cerrar hoy
  local swapped = ES:GoldExtractLines(T, 7, { [T] = false, [GB.AddDays(T, -1)] = true }, {})
  expect(not swapped[2].open, "hoy cerrado")
  expect(swapped[3].open, "ayer abierto")
end)

test("Mi oro: Toda la cuenta o Este personaje con un clic, se recuerda y cambia todo", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  local T = DetailBook()
  ES.db.goldBook.chars["Ana-Player-1-A"] = { name = "Ana", days = { [T] = { gold = 50000, inc = { quest = 7000 } } },
    moves = { { t = NOW - 60, d = 7000, c = "quest", g = 50000, z = "Tanaris" } } }
  ES.db.goldScope = nil
  expect_eq(GB.Scope(), "account", "toda la cuenta, por defecto")
  local all = GB.Totals(T, 7)
  expect_eq(all.incBy.quest, 7000, "las misiones de Ana cuentan")
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView = "summary"
  ES:RenderGold()
  -- (Bruno 25-12) dos enlaces encima de la cifra, no un botón en la barra
  local links = page.dash.hero.scope
  expect(links.account.on and not links.char.on, "toda la cuenta, marcada")
  links.char:GetScript("OnClick")()
  expect_eq(ES.db.goldScope, "char", "se recuerda")
  expect_eq(GB.Totals(T, 7).incBy.quest, nil, "solo este personaje")
  expect_eq(GB.Live().account, MONEY, "la cuenta es tu bolsa")
  expect(links.char.on and not links.account.on, "lo dice arriba")
  for _, r in ipairs(GB.Statement()) do expect(r.name ~= "Ana", "el extracto, sin Ana") end
  links.account:GetScript("OnClick")()
  expect_eq(ES.db.goldScope, nil, "toda la cuenta no se guarda")
  expect_eq(GB.Totals(T, 7).incBy.quest, 7000, "vuelve Ana")
end)

test("Mi oro: pestañas Ganado, Gastado y Extracto, orígenes a la izquierda y la lista vuelve arriba", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  ES.db.goldScope = nil
  local T = DetailBook()
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView = "summary"
  ES:RenderGold()
  expect(not page.tabs:IsShown() and not page.origins:IsShown(), "en la portada, sin pestañas ni orígenes")
  page.dash.earned.onClick()
  expect(page.tabs:IsShown() and page.tabs.value == "earned", "pestaña Ganado")
  expect(page.origins:IsShown(), "los orígenes")
  expect(not page.dash:IsShown(), "sin el panel de la portada")
  local b1, b2 = page.origins.buttons[1], page.origins.buttons[2]
  expect(b1.selected and b1.cat == "ah", "el primero, elegido")
  -- (stretch-main-window) Al estirar la ventana, los orígenes se reparten el alto nuevo
  local function SecondY() local pts = b2._points return -pts[#pts][5] end
  page.origins.GetHeight = function() return 160 end
  page.origins:GetScript("OnSizeChanged")(page.origins)
  local small = SecondY()
  page.origins.GetHeight = function() return 900 end
  page.origins:GetScript("OnSizeChanged")(page.origins)
  expect(SecondY() > small, "los orígenes no crecen con la ventana: %s y %s", small, SecondY())
  expect(page.width and page.width < ES.UI.LIST_WIDTH, "la lista, a la derecha de los orígenes: %s", tostring(page.width))
  -- Bajas la lista y eliges otro origen: vuelve arriba
  page.listScroll:SetVerticalScroll(300)
  b2:GetScript("OnClick")(b2)
  expect_eq(page.goldCat, b2.cat, "otro origen")
  expect_eq(page.listScroll:GetVerticalScroll(), 0, "la lista vuelve arriba al cambiar de origen")
  -- Un objeto y vuelta
  page.goldCat = "ah"
  ES:RenderGold()
  local row
  for _, r in ipairs(page.rows) do if r:IsShown() and r.item == 2589 then row = r end end
  expect(row and row.onClick, "la fila del objeto se pulsa")
  page.listScroll:SetVerticalScroll(200)
  row.onClick()
  expect_eq(page.goldItem, 2589, "sus ventas")
  expect_eq(page.listScroll:GetVerticalScroll(), 0, "arriba al entrar en un objeto")
  page.content.GetHeight, page.listScroll.GetHeight = function() return 900 end, function() return 400 end
  page.back:GetScript("OnClick")()
  page.content.GetHeight, page.listScroll.GetHeight = nil, nil
  expect(page.goldItem == nil and page.goldView == "earned" and page.goldCat == "ah", "Volver: todos los objetos, un paso cada vez")
  expect_eq(page.listScroll:GetVerticalScroll(), 200, "y la lista donde estaba")
  -- Gastado y Extracto
  page.tabs.buttons[2]:GetScript("OnClick")()
  expect_eq(page.goldView, "spent", "pestaña Gastado")
  page.tabs.buttons[3]:GetScript("OnClick")()
  expect_eq(page.goldView, "statement", "pestaña Extracto")
  expect(not page.origins:IsShown(), "el extracto, a todo el ancho")
  local dayRow
  for _, r in ipairs(page.rows) do if r:IsShown() and r.arrow and r.arrow:IsShown() and r.arrow.state == "open" then dayRow = r break end end
  expect(dayRow, "hoy, abierto con la flecha (textura)")
  dayRow.onClick()
  expect_eq(page.goldOpen[T], false, "se cierra con un clic")
  page.back:GetScript("OnClick")()
  expect_eq(page.goldView, "summary", "Volver al resumen")
  expect(not page.tabs:IsShown(), "sin pestañas")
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

-- (Bruno 24-12) «queremos más espacio, que sea un dashboard limpio»: sin cabecera, una fila arriba,
-- nada de tarjetas vacías, oro por hora con horas suficientes, «Otros» explicado, y las etiquetas
-- de las tarjetas acaban antes de su valor
test("Mi oro: sin cabecera, una sola fila arriba, sin tarjetas vacías y sin textos montados", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  local AD, T = GB.AddDays, GB.Day()
  ES.db.goldBook = { v = 1, chars = {
    ["Ana-Player-1-A"] = { name = "Ana", days = {
      [AD(T, -2)] = { gold = 50000, inc = { loot = 3000 }, play = 3960 },
      [AD(T, -1)] = { gold = 46000, inc = { other = 2000 }, out = { repair = 9000 } },
    }, moves = {
      { t = NOW - DAY, d = 2000, c = "other", g = 46000 },
    } },
  } }
  ES.db.sales = { v = 1, chars = {} }
  AllWidgets()
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView = "summary"
  ES:RenderGold()
  expect_eq(page.action:GetParent(), page.bar, "el botón del extracto en la fila")
  expect_eq(page.range:GetParent(), page.bar, "7/30/90 en la fila")
  expect_eq(page.tabs:GetParent(), page.bar, "Ganado/Gastado/Extracto en la fila")
  local d = page.dash
  expect(not (d.earn and d.earn:IsShown()), "sin datos, fuera")
  expect(d.pace:IsShown(), "ritmo sí")
  expect_eq(d.pace.rows[2].label:GetText(), ES.L["Días en positivo"], "sin horas jugadas, los días en positivo")
  -- «Tu mejor día»: la etiqueta, con su fecha, acaba antes de la cifra
  local best = d.pace.rows[1]
  local anchored = false
  for _, p in ipairs(best.label._points or {}) do
    if p[1] == "RIGHT" and p[2] == best.value then anchored = true end
  end
  expect(anchored, "la etiqueta acaba antes de su valor")
  -- «Otros»: qué es, en su fila y en el detalle
  page.goldView, page.goldCat = "earned", "other"
  ES:RenderGold()
  local lines = ES:GoldDetailLines(T, "earned", 7, "other")
  expect_eq(lines[2].title, ES.L["Qué es «Otros»"], "la explicación, la primera")
  expect(lines[2].info, "y sin importe")
end)

-- (Bruno 24-12) «Otros · 226 veces» desplegaba 226 filas de 1s: en el extracto el dinero suelto no
-- se despliega moneda a moneda; las compras y ventas de un objeto, sí
test("Extracto: el dinero suelto no se despliega; un objeto con varias ventas, sí", function()
  local moves = {}
  for k = 1, 226 do moves[k] = { t = NOW - k, d = 30, c = "other" } end
  expect(not ES.GoldExtractExpandable({ cat = "other", earned = true, moves = moves }), "226 monedas: sin flecha")
  local zones = { { t = NOW, d = 50, c = "loot", z = "Stratholme" }, { t = NOW - 5, d = 40, c = "loot", z = "Scholomance" } }
  expect(ES.GoldExtractExpandable({ cat = "loot", earned = true, moves = zones }), "dos zonas: se abre por zona")
  local one = { { t = NOW, d = 50, c = "loot", z = "Stratholme" }, { t = NOW - 5, d = 40, c = "loot", z = "Stratholme" } }
  expect(not ES.GoldExtractExpandable({ cat = "loot", earned = true, moves = one }), "una sola zona: nada que abrir")
  local sales = { { t = NOW, d = 500, c = "ah", i = 10, k = "sale" }, { t = NOW - 5, d = 400, c = "ah", i = 10, k = "sale" } }
  expect(ES.GoldExtractExpandable({ cat = "ah", earned = true, moves = sales }), "los objetos, siempre se abren")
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

-- (Bruno 25-12: «solo sale que he vendido 2») Un día abierto enseña todos los orígenes, y el vendedor abierto,
-- todo lo vendido: antes 4 por lado y el resto en una fila que no se abría
test("Movimientos de oro: todos los orígenes a la vista y, al abrir uno, todos sus objetos al cobre", function()
  Start(1000)
  local T = GB.Day()
  local moves, inc, gold = {}, {}, 0
  local function Add(d, cat, more)
    gold = gold + d
    local m = { t = NOW - 100 + #moves, d = d, c = cat, g = gold }
    for k, v in pairs(more or {}) do m[k] = v end
    moves[#moves + 1] = m
    inc[cat] = (inc[cat] or 0) + d
  end
  for k = 1, 17 do Add(1000 + k, "vendor", { k = "vsale", i = 9000 + k, n = 1, nm = "Cosa " .. k }) end
  Add(26110, "vendor") -- (una venta sin saber de qué)
  for k, cat in ipairs({ "ah", "loot", "quest", "mail", "trade", "other" }) do Add(50 * k, cat) end
  ES.db.goldBook = { v = 1, chars = { ["Ana-Player-1-A"] = { name = "Ana", days = { [T] = { gold = gold, inc = inc } }, moves = moves } } }
  local key = T .. "|+vendor"
  local lines = ES:GoldExtractLines(T, 7, {}, { [key] = true })
  local origins, items, sum, vendor, last = 0, 0, 0, nil, nil
  for _, l in ipairs(lines) do
    if l.child then origins = origins + 1 if l.child.cat == "vendor" then vendor = l end end
    if l.group then
      sum, last = sum + l.group.total, l
      if l.item then items = items + 1 end
    end
  end
  expect_eq(origins, 7, "los siete orígenes, ninguno junto a otros")
  expect(vendor.title:find(string.format(ES.L["%d objetos"], 18), 1, true), "cuántos objetos: %s", vendor.title)
  expect_eq(items, 17, "los 17 objetos vendidos")
  expect_eq(sum, vendor.child.total, "suman el vendedor al cobre")
  expect(last.title:find(ES.L["Sin identificar"], 1, true), "lo que no se sabe, dicho y al final: %s", last.title)
end)

-- (Bruno 24-12, «¿no teníamos datos de antes?»): de antes solo hay el total del día por origen;
-- en vez de una fila «Sin desglose», una por día con su total
test("Ganado: lo de antes sale por día con su total, no en una sola fila", function()
  local T = GB.Day()
  local moves = { { t = NOW, d = 500, c = "vendor", i = 10 } }
  local totals = { [T] = 500, [GB.AddDays(T, -1)] = 3000, [GB.AddDays(T, -2)] = 2000 }
  local list = ES.GoldGroups(moves, "vendor", true, 5500, totals)
  expect_eq(#list, 3, "el objeto y dos días")
  expect_eq(list[2].kind, "oldday", "ayer")
  expect_eq(list[2].day, GB.AddDays(T, -1), "ayer primero")
  expect_eq(list[3].total, 2000, "anteayer")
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

-- (Bruno 24-12, rendimiento): vender 20 grises con Mi oro abierto pinta una vez, no 20
test("rendimiento: muchos cambios de dinero seguidos, una sola pintada", function()
  Start(100000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  OpenPage("gold")
  local queued = {}
  local savedTimer = C_Timer
  C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
  local savedRender, renders = ES.RenderGold, 0
  ES.RenderGold = function(self) renders = renders + 1 return savedRender(self) end
  FireEvent("MERCHANT_SHOW")
  for _ = 1, 20 do Change(15) end
  local n = #queued
  for k = 1, n do queued[k]() end
  expect_eq(renders, 1, "una pintada")
  for k = n, 1, -1 do table.remove(queued, k) end
  Change(15)
  for _, fn in ipairs(queued) do fn() end
  expect_eq(renders, 2, "y la siguiente tanda vuelve a pintar")
  C_Timer, ES.RenderGold = savedTimer, savedRender
  FireEvent("MERCHANT_CLOSED")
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
  local found
  for _, l in ipairs(ES:GoldExtractLines(GB.Day(), 7, {}, { [GB.Day() .. "|-ah"] = true })) do if l.item == 260822 then found = true end end
  expect(found, "sale en el extracto")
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

---------------------------------------------------------------------------
-- Widgets (openspec gold-widgets, Bruno 25-12): ocultar, mostrar y mover las tarjetas de Mi oro
---------------------------------------------------------------------------
local W = ES.GoldWidgets

-- Mi oro abierta con datos de todo (menos Ganar dinero)
local function WidgetPage()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  CraftersJournalCommunity.cards = { cooldowns = time() + DAY, earn = time() + DAY } -- (las enciende la app)
  ES.db.goldAuto = type(ES.db.goldWidgets) == "table" and { cooldowns = true, earn = true } or nil -- (un orden guardado ya la conoce)
  local AD, T = GB.AddDays, GB.Day()
  ES.db.goldBook = { v = 1, chars = { ["Ana-Player-1-A"] = { name = "Ana", days = {
    [AD(T, -3)] = { gold = 80000, inc = { ah = 40000 }, out = { ah = 9000, repair = 1000 }, play = 20000 },
    [AD(T, -1)] = { gold = 75000, out = { repair = 5000 } },
  } } } }
  ES.db.sales = { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", days = {
    [AD(T, -1)] = { { NOW - DAY, "sale", 10, 2, 5000, 500 }, { NOW - DAY, "buy", 9, 10, 100, 0 } },
  } } } }
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView, page.goldRange = "summary", 7
  ES:RenderGold()
  return page
end
local function Keys(list) return table.concat(list, ",") end
local function Press(b) b:GetScript("OnClick")(b) end
local START = "today,earned,spent,cooldowns,earn,top"

-- El ratón en el punto (x, y) del panel (y crece hacia abajo), con la esquina en (50, 900)
local function MouseAt(page, x, y)
  local d = page.dash
  d.GetLeft = function() return 50 end
  d.GetTop = function() return 900 end
  d.GetEffectiveScale = function() return 1.5 end
  GetCursorPosition = function() return (50 + x) * 1.5, (900 - y) * 1.5 end
end
local function DragTo(page, key, x, y)
  local b = page.dash.edits[key]
  MouseAt(page, x, y)
  b:GetScript("OnDragStart")(b)
  expect(page.goldGhost:IsShown(), "al arrastrar no sale el fantasma")
  return b
end
local function DropIt(page, b)
  b:GetScript("OnDragStop")(b)
  expect(not page.goldGhost:IsShown() and not page.dash.dropBox:IsShown(), "al soltar queda algo del arrastre")
end

test("Widgets: las filas llenan el ancho con cualquier número y cualquier ventana", function()
  for _, width in ipairs({ 762, 1000, 1330, 1900, 2500 }) do
    for n = 1, #ES.GOLD_BLOCKS do
      local cells, bottom = W.Cells(n, width, W.H, 40)
      expect_eq(#cells, n, "celdas")
      local rows = {}
      for i, c in ipairs(cells) do
        expect(c.w >= math.min(W.MIN_W, (762 - 2 * W.GAP) / 3) - 0.01, "%d en %d: el %d mide %d", n, width, i, c.w)
        local r = rows[c.y] or { n = 0, right = 0 }
        rows[c.y] = r
        expect_near(c.x, r.n == 0 and 0 or r.right + W.GAP, 0.01, "pegado al anterior")
        r.n, r.right = r.n + 1, c.x + c.w
      end
      local least, most
      for _, r in pairs(rows) do
        expect_near(r.right, width, 0.01, string.format("%d widgets en %d: queda un hueco", n, width))
        least, most = math.min(least or r.n, r.n), math.max(most or r.n, r.n)
      end
      expect(most - least <= 1, "filas desiguales con %d en %d: %d y %d", n, width, least, most)
      expect_near(bottom, cells[n].y + W.H, 0.01, "dónde acaban")
    end
  end
  local seven = W.Cells(7, 762, W.H, 0)
  expect(seven[4].y == seven[5].y and seven[6].y == seven[7].y and seven[5].y < seven[6].y, "siete: 3, 2 y 2")
  expect(W.Cells(4, 1900, W.H, 0)[4].y == 0, "en una ventana ancha caben cuatro en una fila")
end)

test("Widgets: de inicio salen seis, un clic oculta y otro lo devuelve a su sitio", function()
  ES.db.goldWidgets = nil
  local page = WidgetPage()
  local d = page.dash
  expect_eq(Keys(W.Visible()), START, "los de inicio")
  expect_eq(Keys(d.shown), "today,earned,spent,cooldowns,earn", "sin objetos: no hay ninguno que enseñar")
  expect(page.edit:IsShown() and not page.editReset:IsShown(), "Editar, sin Volver a los de inicio")
  Press(page.edit)
  expect(page.goldEdit, "modo editar")
  expect(d.hero:IsShown() and d.chartCard:IsShown() and d.lock:IsShown(), "lo de arriba, en su sitio y apagado")
  expect(page.action:IsShown() and page.range:IsShown() and page.barLock:IsShown(), "y los botones de siempre")
  expect(d.edits.pace:IsShown() and d.edits.pace.isHidden and d.edits.pace.click:GetText() == ES.L["Clic: mostrar"], "los ocultos, debajo")
  -- (Bruno 26-12) las tarjetas de verdad, con sus datos, y encima la capa que dice qué hacer
  for _, b in pairs(d.edits) do b.SetFrameLevel = function(self, v) self._level = v end end
  ES:RenderGold()
  for _, def in ipairs(ES.GOLD_BLOCKS) do if W.Info(def.key) then
    local c, b = d[def.key], d.edits[def.key]
    expect(c and c:IsShown() and b:IsShown(), "%s no se ve al editar", def.key)
    expect(b._level and b._level > (tonumber(c:GetFrameLevel()) or 0), "%s: la capa no queda encima", def.key)
    expect(b.drag:GetText() == ES.L["Arrastrar: mover"], "%s: no dice que se arrastra", def.key)
    -- (Bruno 27-12) mostrado u oculto, de un vistazo
    expect(b.hiddenText:IsShown() == (b.isHidden and true or false) and b.shade:IsShown() == (b.isHidden and true or false), "%s: no se ve si está oculta", def.key)
  end end
  expect(d.earned.total:GetText():find(ES.Money(40000), 1, true), "Ganado sin su cifra al editar: %s", d.earned.total:GetText())
  expect_eq(d.edits.earned.click:GetText(), ES.L["Clic: ocultar"], "los visibles")
  Press(d.edits.spent)
  expect_eq(Keys(W.Visible()), "today,earned,cooldowns,earn,top", "oculto Gastado")
  expect(d.edits.spent.isHidden and d.spent:IsShown(), "se ve oculta, sin perder sus datos")
  expect(page.editReset:IsShown(), "ya se puede volver a los de inicio")
  Press(d.edits.spent)
  expect_eq(Keys(W.Visible()), START, "de vuelta en su sitio")
  expect_eq(ES.db.goldWidgets, nil, "con los de inicio no se guarda nada")
  Press(d.edits.pace)
  expect_eq(Keys(W.Visible()), START .. ",pace", "uno nuevo, al final")
  Press(page.edit)
  expect(not page.goldEdit and not d.lock:IsShown() and not page.barLock:IsShown(), "Hecho")
  expect(d.pace:IsShown() and not d.edits.pace:IsShown(), "tu ritmo, puesto")
  -- Se pueden ocultar todos, y volver
  Press(page.edit)
  for _, key in ipairs(W.Visible()) do Press(d.edits[key]) end
  expect_eq(#W.Visible(), 0, "ninguno")
  expect(d.edits.earned:IsShown() and not d.noneText:IsShown(), "siguen en su sitio")
  Press(page.edit) Press(page.edit)
  expect(d.noneText:IsShown() and d.edits.earned:IsShown(), "al volver a editar, dice cómo ponerlos")
  Press(page.editReset)
  expect_eq(Keys(W.Visible()), START, "vuelven los de inicio")
  -- Al cambiar de pestaña se sale de editar
  OpenPage("home")
  expect(not page.goldEdit, "sigue editando tras cambiar de pestaña")
  -- (28-12: de nueve a seis) Quien ya las ordenó conserva las suyas
  -- (29-12: las que ya no existen se saltan)
  ES.db.goldWidgets, ES.db.goldAuto = { "records", "pace", "hour", "today", "invest", "ah" }, { cooldowns = true, earn = true }
  expect_eq(Keys(W.Visible()), "pace,today", "las que eligió")
  -- (Tu negocio en la subasta, retirada: ni hueco en la portada ni sitio en Editar; con solo retiradas, las de inicio)
  OpenPage("gold")
  page.goldView = "summary"
  ES:RenderGold()
  expect(Keys(d.shown) == "pace,today" and not d.ah, "sin hueco: %s", Keys(d.shown))
  for _, key in ipairs(W.Hidden()) do expect(key ~= "ah", "sigue en Editar") end
  ES.db.goldWidgets = { "ah" }
  expect_eq(Keys(W.Visible()), START, "solo tenía la retirada")
  ES.db.goldWidgets = {}
  expect_eq(#W.Visible(), 0, "quien no quiere ninguna sigue sin ninguna")
  ES.db.goldWidgets = nil
end)

-- (openspec gold-edit-in-place; Bruno 29-12: «que la UI no se mueva, se quede intacta»)
local function Places(page)
  local out = {}
  local function Of(name, f)
    local p = f._points and f._points[1]
    if f:IsShown() then out[name] = string.format("%s %.1f %.1f %.1f", p[1], p[4], p[5], rawget(f, "_width")) end
  end
  Of("arriba", page.dash.hero) Of("gráfica", page.dash.chartCard)
  for _, def in ipairs(ES.GOLD_BLOCKS) do if page.dash[def.key] then Of(def.key, page.dash[def.key]) end end
  return out
end
local function SamePlaces(page, before, what, except)
  local now = Places(page)
  for name, at in pairs(before) do
    if not (except and except[name]) then expect_eq(now[name], at, what .. ": se mueve " .. name) end
  end
end

test("Widgets: al pulsar Editar, ocultar o mostrar no se mueve nada; el hueco se cierra con Hecho", function()
  -- (Ganar dinero, puesto pero sin datos, en medio: no abre hueco al entrar)
  for _, saved in ipairs({ { "today", "earned", "earn", "spent", "cooldowns", "pace" }, { "earned", "earn", "spent" }, { "pace" } }) do
    ES.db.goldWidgets = saved
    local page = WidgetPage()
    local d = page.dash
    page.listScroll:SetVerticalScroll(120)
    local before = Places(page)
    expect(before["arriba"] and before["gráfica"] and before[saved[1]], "sin tarjetas que comparar")
    Press(page.edit)
    SamePlaces(page, before, "al pulsar Editar")
    expect_eq(page.listScroll:GetVerticalScroll(), 120, "la lista salta")
    local editing = Places(page)
    for _, def in ipairs(ES.GOLD_BLOCKS) do
      local b = d.edits[def.key]
      if b and b:IsShown() then
        expect_eq(string.format("%.1f %.1f", b._points[1][4], b._points[1][5]), string.format("%.1f %.1f", d[def.key]._points[1][4], d[def.key]._points[1][5]), "la capa, sobre su tarjeta")
        Press(b)
        SamePlaces(page, editing, "un clic en " .. def.key)
        Press(b)
        SamePlaces(page, editing, "otro clic en " .. def.key)
      end
    end
    expect_eq(Keys(W.Visible()), Keys(saved), "dos clics en cada una: como estaba")
    -- Varias ocultas y mostradas en otro orden: cada una en su hueco
    for _, key in ipairs(saved) do Press(d.edits[key]) end
    for _, key in ipairs(saved) do Press(d.edits[key]) end
    expect_eq(Keys(W.Visible()), Keys(saved), "el orden, el mismo")
    Press(page.edit)
    SamePlaces(page, before, "al pulsar Hecho sin cambios")
  end
  ES.db.goldWidgets = { "today", "earned", "spent", "cooldowns" }
  local page = WidgetPage()
  Press(page.edit)
  Press(page.dash.edits.earned)
  Press(page.edit)
  expect_eq(Keys(page.dash.shown), "today,spent,cooldowns", "con Hecho se cierra el hueco")
  ES.db.goldWidgets = nil
end)

test("Widgets: arrastrar cambia dos de sitio y nada más; fuera o al cerrar, nada", function()
  ES.db.goldWidgets = { "today", "earned", "spent", "earn", "top", "pace" }
  local page = WidgetPage()
  local d = page.dash
  Press(page.edit)
  local w = d.width
  local function Center(key)
    for _, s in ipairs(d.slots) do if s.key == key then return s.x + s.w / 2, s.y + s.h / 2 end end
  end
  local function Onto(key, other) local x, y = Center(other) return DragTo(page, key, x, y) end
  local before = Places(page)
  local b = Onto("pace", "today")
  expect(d.dropBox:IsShown(), "el hueco de destino no se ilumina")
  expect_eq(d.dropBox._points[1][4], d.today._points[1][4], "y es el de debajo del ratón")
  SamePlaces(page, before, "mientras se arrastra")
  DropIt(page, b)
  expect_eq(Keys(W.Visible()), "pace,earned,spent,earn,top,today", "cambiadas")
  SamePlaces(page, before, "al soltar", { pace = true, today = true })
  local now = Places(page)
  expect(now.pace == before.today and now.today == before.pace, "cada una en el hueco de la otra")
  -- Una oculta, de abajo a arriba: queda puesta, y la otra baja sin perderse
  before = Places(page)
  DropIt(page, Onto("cooldowns", "spent"))
  SamePlaces(page, before, "una de abajo", { cooldowns = true, spent = true })
  expect_eq(Keys(W.Visible()), "pace,earned,cooldowns,earn,top,today,spent", "puesta donde cae")
  -- Una recién ocultada se arrastra y sigue oculta
  Press(d.edits.earned)
  DropIt(page, Onto("earned", "pace"))
  expect(d.edits.earned.isHidden, "moverla no la muestra")
  Press(d.edits.earned)
  expect_eq(Keys(W.Visible()), "earned,pace,cooldowns,earn,top,today,spent", "y al mostrarla, en su hueco nuevo")
  -- En su propio hueco no se ilumina nada
  b = Onto("cooldowns", "cooldowns")
  expect(not d.dropBox:IsShown(), "su hueco se ilumina")
  DropIt(page, b)
  -- Fuera del panel
  before = Keys(W.Visible())
  DropIt(page, DragTo(page, "cooldowns", 20, 9000))
  DropIt(page, DragTo(page, "cooldowns", w + 200, 20))
  DropIt(page, DragTo(page, "cooldowns", 20, 20))
  expect_eq(Keys(W.Visible()), before, "soltado fuera, o sobre lo de arriba")
  -- Llega dinero a mitad: no se repinta hasta soltarlo. Cerrar a mitad no deja nada
  b = Onto("cooldowns", "earned")
  local token = ES.goldRenderToken
  ES:RenderGold()
  expect_eq(ES.goldRenderToken, token, "se repinta a mitad del arrastre")
  ES:GetMainFrame():Hide()
  expect(not page.goldDrag and not page.goldGhost:IsShown() and not page.goldEdit, "al cerrar sigue el arrastre")
  b:GetScript("OnDragStop")(b)
  expect_eq(Keys(W.Visible()), before, "cerrar a mitad cambia el orden")
  -- Se recuerda, y lo roto no rompe
  expect_eq(Keys(ES.db.goldWidgets), before, "guardado")
  ES.db.goldWidgets = { "pace", 7, "noexiste", "pace", "top" }
  expect_eq(Keys(W.Visible()), "pace,top", "sin repetidos ni lo que no existe")
  ES.db.goldWidgets = "roto"
  expect_eq(Keys(W.Visible()), START, "roto: los de inicio")
  GetCursorPosition = function() return 0, 0 end
end)

test("Widgets: uno oculto no se crea ni calcula nada", function()
  ES.db.goldWidgets = { "earned" }
  local calls = {}
  local function Count(t, name)
    local orig = t[name]
    t[name] = function(...) calls[name] = (calls[name] or 0) + 1 return orig(...) end
  end
  Count(ES, "GoldStats") Count(ES, "GoldTopItems") Count(ES.Earn, "CooldownBoard") Count(ES.SalesCard, "Stats") Count(ES.Earn, "TallySummary")
  local page = WidgetPage()
  for name, n in pairs(calls) do expect(false, "%s se calcula %d veces sin ningún widget que lo use", name, n) end
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    expect((page.dash[def.key] ~= nil) == (def.key == "earned"), "%s: creado sin verse", def.key)
  end
  Press(page.edit) -- (al editar sí: se ven todos)
  for name in pairs(calls) do calls[name] = nil end
  -- Y lo que se usa, una sola vez
  ES.db.goldWidgets = { "pace" }
  Press(page.edit) -- (Hecho)
  expect_eq(calls.GoldStats, 1, "las cifras de tu ritmo, una vez")
end)

-- (25-12) Fel Crystal salía con +15g 58s y se había perdido oro: las compras de la subasta se apuntan sin objeto
-- en el diario y solo están en el libro de ventas
test("Lo que más oro te ha dado resta lo pagado en la subasta", function()
  local T = GB.Day()
  WidgetPage()
  ES.db.goldBook.chars["Ana-Player-1-A"].moves = {
    { t = NOW, d = 9000, c = "ah", g = 60000, k = "sale", i = 10, n = 3 },
    { t = NOW, d = -100, c = "ah", g = 59900, k = "post", i = 11, n = 5 },
    { t = NOW, d = 5000, c = "ah", g = 64900, k = "sale", i = 11, n = 5 },
  }
  ES.db.sales = { v = 1, chars = { ["Ana-Player-1-A"] = { name = "Ana", days = {
    [GB.AddDays(T, -8)] = { { NOW - 8 * DAY, "buy", 11, 10, 1000, 0 } },
    [T] = { { NOW, "buy", 10, 4, 2500, 0 }, { NOW, "buy", 11, 2, 1000, 0 }, { NOW, "buy", 12, 1, 700, 0 } },
  } } } }
  local top = ES:GoldTopItems(T, 7, 3)
  expect_eq(#top, 1, "lo que ha perdido oro no sale")
  expect_eq(top[1].itemID, 11, "el que sí ha dejado oro")
  expect_eq(top[1].net, 2900, "cobrado menos depósito y menos lo pagado en esos días")
  expect_eq(top[1].bought, 2, "un depósito no es una compra")
  expect_eq(#ES:GoldTopItems(T, 30, 3), 0, "en 30 días entra la compra vieja y se queda en pérdida")
end)

-- (Bruno 25-12) «uno que sea Today… el oro que has ganado hoy»
test("Widgets: Hoy enseña solo lo de hoy, con cualquier periodo", function()
  ES.db.goldWidgets = nil
  local page = WidgetPage()
  local c = page.dash.today
  expect_eq(c.empty:GetText():find(ES.L["Nada todavía hoy. Lo que ganes y gastes sale aquí solo."], 1, true) ~= nil, true, "sin nada hoy, lo dice")
  ES.db.goldBook.chars["Ana-Player-1-A"].days[GB.Day()] = { gold = 80000, inc = { vendor = 7000, loot = 1000 }, out = { repair = 3000 } }
  for i = 1, 3 do
    page.range.buttons[i]:GetScript("OnClick")()
    local function Has(text, copper) return text:find(ES.Money(copper), 1, true) ~= nil end
    expect(Has(c.value:GetText(), 5000), "lo de hoy: %s", c.value:GetText())
    expect(Has(c.rows[1].value:GetText(), 8000) and Has(c.rows[2].value:GetText(), 3000), "ganado y gastado")
    expect(c.rows[3].label:GetText():find(ES.GoldCats.vendor, 1, true) and Has(c.rows[3].value:GetText(), 7000), "de dónde vino más")
  end
end)

-- (Bruno 26-12) «los CDs con el icono, el nombre y una bolita en verde o en rojo… cuánto queda»
test("Widgets: Enfriamientos, verde listo, rojo con lo que falta, y los de tus otros personajes", function()
  local ARCANITE, LEGIONITE, IRON, MOONCLOTH = 17187, 1317279, 11479, 18560
  ES.db.goldWidgets = nil
  WidgetPage()
  local savedSpell, savedKnown, savedChars, savedOpen = GetSpellCooldown, {}, ES.db.characters, ES.OpenRecipe
  GetSpellCooldown = function() return 0, 0, 1 end
  for _, id in ipairs({ ARCANITE, LEGIONITE, IRON, MOONCLOTH }) do savedKnown[id] = KNOWN_SPELLS[id] or false end
  local ok, err = pcall(function()
    local page = ES.goldPage
    for id in pairs(savedKnown) do KNOWN_SPELLS[id] = nil end
    ES.Earn.ResetCooldownRecipes()
    ES.charData.cdReady = {}
    ES:RenderGold()
    expect(page.dash.cooldowns:IsShown() and not page.dash.cooldowns.rows[1]:IsShown(), "sin recetas con enfriamiento, la tarjeta sale igual")
    expect(page.dash.cooldowns.empty:GetText():find("Mooncloth", 1, true), "y dice qué abrir")
    KNOWN_SPELLS[ARCANITE], KNOWN_SPELLS[LEGIONITE], KNOWN_SPELLS[IRON], KNOWN_SPELLS[MOONCLOTH] = true, true, true, true
    local function R(id)
      for _, p in ipairs(ES.PROFESSIONS) do local r = ES.Data[p.key].recipes[id] if r then return r end end
    end
    ES.charData.cdReady = { [ARCANITE] = NOW + 12000, [LEGIONITE] = NOW + 12000, [IRON] = NOW - 5 }
    ES.db.goldBook.chars["Ana-Player-1-A"].class = "MAGE"
    ES.db.characters = { [UnitGUID("player")] = ES.charData, ["Player-1-A"] = { cdReady = { [MOONCLOTH] = NOW + 2 * DAY + 5 * 3600, [ARCANITE] = NOW + 90 * DAY } } }
    ES:RenderGold()
    local c = page.dash.cooldowns
    expect(c and c:IsShown(), "con enfriamientos, sale")
    expect_eq(#c.list, 4, "Arcanite y Legionite comparten: una fila. Y la de Ana")
    local iron, arcanite, ana, unknown = c.rows[1], c.rows[2], c.rows[3], c.rows[4]
    expect(iron.name:GetText():find(R(IRON).name, 1, true) and iron.color == "Green" and iron.state:GetText() == ES.L["Listo"], "lista, en verde")
    expect(arcanite.name:GetText():find(R(ARCANITE).name, 1, true) and arcanite.color == "Red", "la que falta, en rojo")
    expect_eq(arcanite.state:GetText(), string.format(ES.L["%d h %d min"], 3, 20), "lo que falta")
    expect_eq(#arcanite.cd.ids, 2, "las dos que lo comparten")
    expect(ana.name:GetText():find("Ana", 1, true) and ana.name:GetText():find(R(MOONCLOTH).name, 1, true), "la de Ana, con su nombre")
    expect_eq(ana.state:GetText(), string.format(ES.L["%d d %d h"], 2, 5), "días y horas")
    expect(unknown.cd.left == nil and unknown.color == "Gray", "sin saberlo no se inventa")
    -- Clic: abre la receta, la tuya
    local opened
    ES.OpenRecipe = function(_, id) opened = id return true end
    Press(ana)
    expect_eq(opened, nil, "la de otro personaje no se abre")
    Press(arcanite)
    expect_eq(opened, ARCANITE, "la receta")
    -- Pasa el tiempo con la página abierta
    ES.charData.cdReady[ARCANITE], ES.charData.cdReady[LEGIONITE] = NOW - 1, NOW - 1
    c:GetScript("OnUpdate")(c, 11)
    expect(c.rows[2].color == "Green", "se acaba y sigue en rojo")
    -- (Bruno 27-12: «poder definir qué cooldowns queremos que se muestren») Editar, la rueda, y un clic
    -- (gold-details) La de otro personaje no se abre desde aquí: lleva al detalle, con todos
    expect_eq(page.goldView, "cooldowns", "el detalle")
    expect(not page.range:IsShown() and page.liveTick:IsShown(), "sin periodo, y el tiempo se repinta")
    local all = ES:GoldLines(nil, "cooldowns", 7)
    expect_eq(#all, 1 + #ES.GoldCooldowns(true), "la cifra y todos")
    for i = 2, #all do expect((all[i].cd.who == nil) == (all[i].onClick ~= nil), "solo los tuyos abren su receta") end
    Press(page.back)
    Press(page.edit)
    local b = page.dash.edits.cooldowns
    expect(b.gear and b.gear:IsShown(), "sin la rueda")
    for _, def in ipairs(ES.GOLD_BLOCKS) do
      if not def.settings and W.Info(def.key) then expect(not page.dash.edits[def.key].gear, "%s: rueda sin nada que elegir", def.key) end
    end
    local before = Keys(W.Visible())
    Press(b.gear)
    expect_eq(Keys(W.Visible()), before, "la rueda no oculta la tarjeta")
    local p = page.goldSettings
    expect(p.back:IsShown(), "los ajustes")
    local function Row(text)
      for _, r in ipairs(p.rows) do if r:IsShown() and r.name:GetText():find(text, 1, true) then return r end end
    end
    local n = 0
    for _, r in ipairs(p.rows) do if r:IsShown() then n = n + 1 expect(not r.hiddenText:IsShown(), "de inicio, todos visibles") end end
    expect_eq(n, 4, "una fila por enfriamiento")
    Press(Row(R(IRON).name))
    expect(Row(R(IRON).name).hiddenText:IsShown() and Row(R(IRON).name).shade:IsShown(), "no se ve que está oculto")
    expect_eq(#c.list, 3, "la tarjeta de detrás, sin él")
    Press(Row("Ana"))
    expect(page.editReset:IsShown(), "se puede volver a lo de inicio")
    Press(p.done)
    expect(not p.back:IsShown() and page.goldEdit, "Hecho cierra los ajustes y sigue editando")
    Press(page.edit)
    expect_eq(#c.list, 2, "fuera de editar")
    for _, x in ipairs(c.list) do expect(x.id ~= IRON and not x.who, "sale uno oculto") end
    -- Aprender otra que comparte uno visible no cambia nada; olvidarla y volver, tampoco
    KNOWN_SPELLS[LEGIONITE] = nil
    ES.Earn.ResetCooldownRecipes()
    expect_eq(#ES.GoldCooldowns(), 2, "los mismos con una receta menos del grupo")
    KNOWN_SPELLS[LEGIONITE] = true
    ES.Earn.ResetCooldownRecipes()
    -- Todos ocultos: sin tarjeta; al editar dice cómo volver
    for _, x in ipairs(ES.GoldCooldowns(true)) do W.Info("cooldowns").settings.set(x.key, true) end
    ES:RenderGold()
    expect(not c:IsShown(), "una tarjeta vacía")
    Press(page.edit)
    expect(c:IsShown() and c.empty:GetText():find(ES.L["Los has ocultado todos. Con Editar y la rueda vuelven."], 1, true), "al editar no dice cómo volver")
    Press(b.gear)
    ES:GetMainFrame():Hide()
    expect(not p.back:IsShown(), "al cerrar la ventana siguen los ajustes")
    OpenPage("gold")
    Press(page.edit)
    Press(page.editReset)
    expect_eq(ES.db.goldCooldownsHidden, nil, "Volver a los de inicio los devuelve")
    Press(page.edit)
    ES.db.goldCooldownsHidden = "roto"
    expect_eq(#ES.GoldCooldowns(), 4, "roto: todos")
    ES.db.goldCooldownsHidden = nil
    -- Solo este personaje
    GB.SetScope("char")
    expect_eq(#ES.GoldCooldowns(), 3, "solo los de este")
    for _, x in ipairs(ES.GoldCooldowns()) do expect(not x.who, "con Este personaje salen los de otro") end
    expect_eq(ES.GoldTimeLeft(20), string.format(ES.L["%d min"], 1), "nunca 0 min")
  end)
  GB.SetScope("account")
  GetSpellCooldown, ES.db.characters, ES.OpenRecipe = savedSpell, savedChars, savedOpen
  for id, was in pairs(savedKnown) do KNOWN_SPELLS[id] = was or nil end
  ES.Earn.ResetCooldownRecipes()
  if not ok then error(err, 0) end
end)

-- Al arrastrar cerca del borde, la lista se desplaza: no caben todas las tarjetas a su tamaño
test("Widgets: arrastrar cerca del borde desplaza la página", function()
  ES.db.goldWidgets = nil
  local page = WidgetPage()
  Press(page.edit)
  local sc = page.listScroll
  sc.GetTop, sc.GetBottom, sc.GetEffectiveScale = function() return 900 end, function() return 400 end, function() return 1.5 end
  sc.GetVerticalScrollRange = function() return 25 end
  sc:SetVerticalScroll(0)
  local b = DragTo(page, "today", 20, 200)
  expect_eq(sc:GetVerticalScroll(), 0, "en medio no se mueve")
  GetCursorPosition = function() return 100, 410 * 1.5 end
  for _ = 1, 5 do W.UpdateDrag(page) end
  expect_eq(sc:GetVerticalScroll(), 25, "hasta el final, sin pasarse")
  GetCursorPosition = function() return 100, 890 * 1.5 end
  for _ = 1, 5 do W.UpdateDrag(page) end
  expect_eq(sc:GetVerticalScroll(), 0, "y hasta arriba")
  W.StopDrag(page, false)
  GetCursorPosition = function() return 0, 0 end
end)

test("Widgets: nombre y explicación en todos los idiomas", function()
  for _, def in ipairs(ES.GOLD_BLOCKS) do
    for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
      expect(ES.Locales[lang][def.name], "%s sin nombre en %s", def.key, lang)
      expect(ES.Locales[lang][def.desc], "%s sin explicación en %s", def.key, lang)
    end
  end
end)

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

---------------------------------------------------------------------------
-- Mi oro con un año (openspec finish-gold-tab)
---------------------------------------------------------------------------
local function CompactAll() while ES.Archive.Step(NOW) do end end
-- Lo ganado y gastado por día sale de los mismos movimientos, para que cuadre
local function FillDays(root)
  for _, c in pairs(root.chars) do
    for _, day in pairs(c.days) do day.inc, day.out = {}, {} end
    for _, m in ipairs(c.moves) do
      local day = c.days[GB.Day(m.t)]
      if day then
        local side = m.d > 0 and day.inc or day.out
        side[m.c] = (side[m.c] or 0) + math.abs(m.d)
      end
    end
  end
end
local function SumLines(lines)
  local s = 0
  for _, l in ipairs(lines) do
    if l.group then s = s + l.group.total elseif l.more then s = s + l.total elseif l.move then s = s + math.abs(l.move.d) end
  end
  return s
end

test("Mi oro en un año: las tablas cuentan también lo viejo, cuadran al cobre y no pasan del tope de filas", function()
  Start(1000)
  local root = Year(3, 380, 40)
  FillDays(root)
  CompactAll()
  local T = GB.Day()
  local t = GB.Totals(T, 365)
  for _, side in ipairs({ "earned", "spent" }) do
    for cat, v in pairs(side == "earned" and t.incBy or t.outBy) do
      local lines = ES:GoldDetailLines(T, side, 365, cat)
      expect_eq(SumLines(lines), v, side .. " " .. cat)
      expect(#lines <= ES.GOLD_MAX_ROWS + 3, "%d filas en %s", #lines, cat)
      for _, l in ipairs(lines) do
        expect(not (l.group and (l.group.kind == "rest" or l.group.kind == "oldday")) or cat == "mail", "%s: queda sin desglose lo que sí se guardó", cat)
      end
    end
  end
  -- Un objeto: sus ventas sueltas y las viejas por día, de más nueva a más vieja, y lo que no cabe, sumado
  local all = 0
  for _, g in ipairs((ES.GoldGroups(ES.GoldPeriodMoves(T, 365), "vendor", true))) do if g.item == 2005 then all = g.total end end
  local lines = ES:GoldDetailLines(T, "earned", 365, "vendor", 2005)
  expect_eq(SumLines(lines), all, "las ventas del objeto")
  expect(lines[#lines].more, "sin la fila de lo que no cabe")
  local last = math.huge
  for _, l in ipairs(lines) do if l.move then expect(l.move.t <= last, "desordenadas") last = l.move.t end end
end)

test("Mi oro en un año: Movimientos de oro, un mes por fila que se abre en sus días", function()
  Start(1000)
  local root = Year(2, 380, 12)
  FillDays(root)
  CompactAll()
  local T = GB.Day()
  local lines = ES:GoldExtractLines(T, 365, {}, {})
  local months, days, children = {}, 0, 0
  for _, l in ipairs(lines) do
    if l.extractMonth then months[#months + 1] = l elseif l.extractDay then days = days + 1 elseif l.child then children = children + 1 end
  end
  expect(#months == 12 or #months == 13, "%d meses", #months)
  expect(months[1].open and not months[2].open, "solo el mes de hoy, abierto")
  expect_eq(days, tonumber(T:sub(9)), "los días del mes de hoy")
  expect(children > 0, "hoy, abierto")
  -- Un mes viejo y un día suyo: con su detalle, aunque ya esté sumado por día
  local old = months[#months - 2].extractMonth
  local day = old .. "-10"
  lines = ES:GoldExtractLines(T, 365, { [old] = true, [day] = true }, {})
  local inside, total, line = false, 0, nil
  for _, l in ipairs(lines) do
    if l.extractDay then inside = l.extractDay == day if inside then line = l end
    elseif l.extractMonth then inside = false
    elseif inside and l.child then
      expect(not l.child.rest or l.child.total < 0, "sin desglose en un día viejo que sí lo tiene")
      total = total + 1
    end
  end
  expect(line and total >= 3, "el día viejo se abre en %d orígenes", total)
  -- 90 días siguen igual: por días
  for _, l in ipairs(ES:GoldExtractLines(T, 90, {}, {})) do expect(not l.extractMonth, "meses en 90 días") end
end)

test("más de 5.000 movimientos en 90 días: Mi oro los cuenta todos", function()
  Start(1000)
  local root = Year(2, 80, 60)
  FillDays(root)
  local T = GB.Day()
  expect_eq(SumLines(ES:GoldDetailLines(T, "earned", 90, "vendor")), GB.Totals(T, 90).incBy.vendor, "vendedor")
  local n = 0
  for _, c in pairs(root.chars) do n = n + #c.moves end
  expect_eq(#ES.GoldPeriodMoves(T, 90), n, "movimientos")
end)

test("Mi oro con poco historial: el oro que ya tenías no es ganado, y las medias van por los días que hay", function()
  Start(1000)
  local T = GB.Day()
  -- Diez días apuntados: empieza con 500 de oro (5.000.000) y gana 10.000 al día
  local days = {}
  for d = 9, 0, -1 do days[GB.AddDays(T, -d)] = { gold = 5000000 + (10 - d) * 10000, inc = { loot = 10000 }, out = {} } end
  ES.db.goldBook = { v = GB.VERSION, chars = { [ES:CharKey()] = { name = "Ana", days = days, moves = {} } } }
  for _, n in ipairs({ 30, 90, 365 }) do
    local t, s = GB.Totals(T, n), ES:GoldStats(T, n)
    expect_eq(t.change, 100000, "cambio en " .. n)
    expect_eq(t.span, 10, "días que hay en " .. n)
    expect_eq(s.change / s.span, 10000, "ritmo en " .. n)
  end
  expect_eq(GB.Totals(T, 7).change, 70000, "con historial de sobra, como siempre")
  -- Otro personaje que aparece hoy con su oro: tampoco es una ganancia de hoy
  ES.db.goldBook.chars["Bea-Player-1-0000000B"] = { name = "Bea", days = { [T] = { gold = 900000, inc = {}, out = {} } } }
  local sum = GB.Summary(T)
  expect_eq(sum.today, 10000, "hoy")
  expect_eq(sum.week, 70000, "la semana")
end)

test("la gráfica de un año: pocos puntos, unidos, con el primero, el máximo y hoy", function()
  Start(1000)
  local T = GB.Day()
  local days = {}
  for d = 364, 0, -1 do days[GB.AddDays(T, -d)] = { gold = d == 101 and 99000000 or 1000000 + (364 - d) * 1000, inc = {}, out = {} } end
  ES.db.goldBook = { v = GB.VERSION, chars = { [ES:CharKey()] = { name = "Ana", days = days, moves = {} } } }
  local pts = ES:GoldChartPoints(T, 365)
  expect(#pts >= 90 and #pts <= 95, "%d puntos", #pts)
  expect_eq(pts[1].dayText, GB.AddDays(T, -364), "el primero")
  expect_eq(pts[#pts].dayText, T, "hoy")
  local top = 0
  for i, p in ipairs(pts) do
    top = math.max(top, p.price)
    if i > 1 then expect(p.day - pts[i - 1].day <= pts.gap, "la línea se corta") end
  end
  expect_eq(top, 99000000, "el máximo")
  expect_eq(#ES:GoldChartPoints(T, 90), 90, "90 días, todos")
end)

-- Con un año de tres personajes que juegan mucho: cada vista, sin tirones. Millones de instrucciones de una
-- pintada (lo que el juego hace de una vez): 15 es el límite de un tirón (perf.lua)
test("Mi oro con un año de datos: ninguna vista da un tirón", function()
  Start(1000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  local root = Year(3, 380, 40)
  FillDays(root)
  CompactAll()
  OpenPage("gold")
  local page = ES.goldPage
  local worst = 0
  for _, x in ipairs({ { "summary", 7 }, { "summary", 365 }, { "summary", 365 }, { "earned", 365 }, { "spent", 365 }, { "statement", 365 }, { "statement", 90 },
    { "day", 7 }, { "top", 365 }, { "pace", 365 } }) do
    page.goldView, page.goldRange = x[1], x[2]
    local ticks, t0 = 0, os.clock()
    debug.sethook(function() ticks = ticks + 1 end, "", 1000)
    local ok, err = pcall(ES.RenderGold, ES)
    debug.sethook()
    if not ok then error(err, 0) end
    note("%s %d: %.1f millones, %.0f ms", x[1], x[2], ticks / 1000, (os.clock() - t0) * 1000)
    worst = math.max(worst, ticks / 1000)
    expect(ticks / 1000 < 15, "%s con %d días: %.1f millones de instrucciones de una vez", x[1], x[2], ticks / 1000)
  end
end)

-- (Bruno 27-12: «piensa que verán los usuarios con addon pero sin app de windows en esta pestaña»)
test("Mi oro sin la app: una tarjeta más, la última, con el enlace; se oculta y no vuelve; con la app no existe", function()
  local page = WidgetPage()
  local saved, savedP, savedWeb, savedDialog = CraftersJournalCommunity, CraftersJournalPrices, ES.WebEnabled, ES.ShowReportDialog
  ES.WebEnabled = function() return true end
  local ok, err = pcall(function()
    local d = page.dash
    ES.db.noAppPromo, ES.db.goldWidgets = nil, nil
    ES:RenderGold()
    expect(not d.app, "existe teniendo la app")
    expect(W.IsDefault(), "con la app, los de inicio son los de inicio")
    CraftersJournalCommunity, CraftersJournalPrices = nil, nil
    ES:RenderGold()
    expect(d.app and d.app:IsShown() and d.shown[#d.shown] == "app", "la última")
    expect(d.earned:IsShown() and d.spent:IsShown(), "y las demás, igual")
    local kind
    ES.ShowReportDialog = function(_, k) kind = k end
    Press(d.app.button)
    expect_eq(kind, "app", "el enlace de la app")
    Press(d.app.close)
    expect(not d.app:IsShown(), "la X no la quita")
    ES:RenderGold()
    expect(not d.app:IsShown(), "vuelve a salir")
    Press(page.edit)
    expect(d.edits.app:IsShown() and d.edits.app.isHidden, "en Editar, con las ocultas")
    -- Instala la app a mitad de editar: ni la tarjeta ni su capa
    CraftersJournalCommunity = { v = 1, farms = {} }
    ES:RenderGold()
    expect(not d.app:IsShown() and not d.edits.app:IsShown(), "con la app sigue en Editar")
    CraftersJournalCommunity = nil
    Press(page.edit)
    -- Quien quitó el aviso de la app en otro sitio tampoco la ve; ni la copia sin la web
    W.Reset()
    ES:SetAppPromoHidden(true)
    expect(not d.app:IsShown(), "con el aviso quitado")
    ES.db.noAppPromo = nil
    ES.WebEnabled = function() return false end
    ES:RenderGold()
    expect(not d.app:IsShown(), "en la copia sin la web")
  end)
  CraftersJournalCommunity, CraftersJournalPrices, ES.WebEnabled, ES.ShowReportDialog = saved, savedP, savedWeb, savedDialog
  ES.db.noAppPromo, ES.db.goldWidgets = nil, nil
  if not ok then error(err, 0) end
end)

test("Mi oro el primer día, sin la app: tu oro, y ninguna tarjeta vacía", function()
  Start(123456)
  local saved, savedP = CraftersJournalCommunity, CraftersJournalPrices
  CraftersJournalCommunity, CraftersJournalPrices = nil, nil
  ES.db.goldBook, ES.db.sales, ES.db.goldWidgets = nil, nil, nil
  local chars = ES.db.characters
  ES.db.characters = nil
  local ok, err = pcall(function()
    GB.Reset()
    FireEvent("PLAYER_ENTERING_WORLD")
    OpenPage("gold")
    local page = ES.goldPage
    page.goldView, page.goldRange = "summary", 7
    ES:RenderGold()
    local d = page.dash
    expect(d:IsShown() and d.hero.value:GetText() == ES.Money(123456), "el oro que llevas")
    expect_eq(Keys(d.shown), ES:AppPromoOn() and "today,app" or "today", "Hoy, que dice cuándo se llena, y la de la app")
    expect(d.today.empty:GetText():find(ES.L["Nada todavía hoy. Lo que ganes y gastes sale aquí solo."], 1, true), "Hoy no dice qué hacer")
    expect(d.hero.change:GetText():find("123456", 1, true) == nil and GB.Totals(GB.Day(), 7).change == 0, "tu oro de siempre sale como ganado")
  end)
  CraftersJournalCommunity, CraftersJournalPrices, ES.db.characters = saved, savedP, chars
  if not ok then error(err, 0) end
end)

---------------------------------------------------------------------------
-- (link-earn-gold, Bruno 27-12: «quiero que ates bien el make money con la nueva vista de oro») El recorrido entero
---------------------------------------------------------------------------
local BAG = 14046 -- Runecloth Bag
-- Un lote de `crafts` bolsas: 1g de materiales y 50s de beneficio previsto cada una
local function EarnBatch(crafts, started)
  ES.charData.batch = { started = started or NOW, scanTime = NOW, lines = { { recipeID = 18405, profKey = "tailoring", itemID = BAG,
    qty = 1, crafts = crafts, done = 0, have0 = 0, invest = crafts * 10000, profit = crafts * 5000, buy = {}, made = {} } } }
  for _ = 1, crafts do ES.Earn.BatchCrafted(18405) end
end
-- El correo de la AH: mails[i] = { subject, money, days, invoice, item } (como en sales.lua). Lo cobra todo
local function TakeMail(mails)
  local saved = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, AUCTION_EXPIRED_MAIL_SUBJECT, ES.Ledger.ItemIDByName }
  AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
  ES.Ledger.ItemIDByName = function(n) return n == "Runecloth Bag" and BAG or nil end
  GetInboxNumItems = function() return #mails, #mails end
  GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, "Auction House", m.subject or "x", m.money or 0, 0, m.days or 30, m.item and 1 or 0 end
  GetInboxInvoiceInfo = function(i) local v = mails[i].invoice if v then return v[1], v[2], nil, v[3], v[3], 0, v[4], 0, 0, 0, v[5], false end end
  GetInboxItem = function(i, a) local it = mails[i].item if it and (a or 1) == 1 then return "item", it[1], 134400, it[2], 1, true end end
  local ok, err = pcall(function()
    for i = 1, #mails do ES.InvestMail.OnTake(i) ES.Sales.OnTake(i) end -- (en el orden de sus ganchos)
  end)
  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, AUCTION_EXPIRED_MAIL_SUBJECT, ES.Ledger.ItemIDByName = unpack(saved, 1, 6)
  if not ok then error(err, 0) end
end
local function EarnStart()
  Start(1000000)
  ES.db.earnTally, ES.db.sales = nil, nil
  ES.charData.batch, ES.charData.lastBatch = nil, nil
end

test("Ganar dinero y Mi oro: de fabricar a cobrar el correo, lo ganado frente a lo previsto", function()
  EarnStart()
  local E, lot = ES.Earn, NOW
  EarnBatch(10)
  E.StopBatch(true)
  -- Anuncia las 10 con 50s de depósito (5s cada una)
  FireEvent("AUCTION_HOUSE_SHOW")
  ES.Sales.Add(NOW, "post", BAG, 10, 16000)
  Change(-5000)
  FireEvent("AUCTION_HOUSE_CLOSED")
  -- Se venden 6 a 1g 60s: 9g 60s - 48s de comisión = 9g 12s; caducan 4
  NOW = NOW + 2 * DAY
  TakeMail({ { money = 91200, days = 29, invoice = { "seller", "Runecloth Bag", 96000, 4800, 6 } },
    { subject = "Auction expired: Runecloth Bag", days = 29.5, item = { BAG, 4 } } })
  local t = E.TallySummary()
  expect_eq(t.total, 31200, "9g 12s - 6g de materiales")
  expect_eq(t.plan, 30000, "lo previsto de esas 6")
  expect_eq(t.left, 4, "quedan 4")
  expect_eq(t.leftPlan, 20000 - 2000, "lo que se espera de ellas, menos el depósito perdido")
  -- Vende las 4 a 1g 40s: 5g 60s - 28s; 4g de materiales y 20s del depósito perdido
  NOW = NOW + DAY
  TakeMail({ { money = 53200, days = 30, invoice = { "seller", "Runecloth Bag", 56000, 2800, 4 } } })
  t = E.TallySummary()
  expect_eq(t.total, 31200 + 11200, "el ejemplo de la propuesta: +4g 24s")
  expect_eq(t.plan, 50000, "previsto: 5g")
  expect_eq(t.left, 0, "nada por vender")
  local x = t.items[1]
  expect_eq(x.got - x.cost - x.lost, x.g, "cobrado - materiales - depósitos = beneficio")
  expect_eq(x.lost, 2000, "los depósitos")
  -- La app resta c de g: lo mismo que se ve aquí
  local e = ES.db.earnTally.items[BAG]
  expect_eq(e.g - e.c, t.total, "lo que lee la app")
  local month = ES.db.earnTally.months[os.date("%Y-%m", NOW)]
  expect_eq(month.g - month.c, t.total, "y el mes")
  -- El lote, completo
  local r = ES.db.earnTally.lots[lot]
  for _, y in ipairs({ r, r.it[BAG] }) do
    expect(y.n == 10 and y.u == 10 and y.x == 4 and y.d == 2000 and y.p == 50000 and y.sp == 50000, "el lote guardado")
    expect_eq(math.floor(y.g - y.c + 0.5), t.total, "y lo que dejó")
  end
  -- Mi oro: la tarjeta y su lista
  local world = CraftersJournalCommunity
  CraftersJournalCommunity = { v = 1, farms = {}, cards = { earn = time() + DAY } }
  ES.db.goldWidgets = { "earn" }
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView = "summary"
  ES:RenderGold()
  local c = page.dash.earn
  expect(c:IsShown() and c.value:GetText() == ES.UI.Signed(-42400), "la cifra: %s", tostring(c.value:GetText()))
  expect_eq(c.rows[2].value:GetText(), ES.UI.Signed(-50000), "lo previsto")
  expect_eq(c.rows[3].value:GetText(), "0", "por vender")
  c:GetScript("OnMouseUp")(c)
  expect_eq(page.goldView, "earn", "el clic abre sus recetas")
  local lines = ES:GoldLines(nil, "earn")
  expect_eq(lines[3].item, BAG, "la receta")
  expect(lines[3].sub:find(string.format(ES.L["%d vendidas"], 10), 1, true), "sus ventas: %s", lines[3].sub)
  local shown
  local show = ES.ShowMainFrame
  ES.ShowMainFrame = function(_, k) shown = k end
  lines[2].onClick()
  ES.ShowMainFrame = show
  expect_eq(shown, "money", "de ahí, a Ganar dinero")
  -- Ganar dinero: el lote terminado, con lo suyo, y de vuelta a Mi oro
  ES.charData.lastBatch.day = E.Day(time())
  local row
  local render = ES.UI.RenderLines
  ES.UI.RenderLines = function(p, ls, ...)
    if p == ES.earnPage then for _, l in ipairs(ls) do if l.lot then row = l end end end
    return render(p, ls, ...)
  end
  OpenPage("money")
  ES:RenderEarn()
  ES.UI.RenderLines = render
  expect(row and row.title == string.format(ES.L["Vendidas %d de %d"], 10, 10) and row.value == ES.UI.Signed(-42400), "la fila del lote")
  page.goldView = "summary"
  row.onClick()
  expect_eq(page.goldView, "earn", "de vuelta a Mi oro")
  ES.ShowMainFrame = function(_, k) shown = k end
  shown = nil
  page.back:GetScript("OnClick")()
  ES.ShowMainFrame = show
  expect_eq(shown, "money", "y Volver lleva a Ganar dinero, de donde vienes")
  page.goldView = "summary"
  -- Sin la tarjeta (nadie la enciende) o con la pestaña oculta: la fila dice cómo ha ido, sin enlace a lo que no está
  local cards = CraftersJournalCommunity
  for _, hidden in ipairs({ false, true }) do
    CraftersJournalCommunity = hidden and cards or nil
    ES.Tabs.SetHidden("gold", hidden)
    row = nil
    ES.UI.RenderLines = function(p, ls, ...)
      if p == ES.earnPage then for _, l in ipairs(ls) do if l.lot then row = l end end end
      return render(p, ls, ...)
    end
    OpenPage("money")
    ES:RenderEarn()
    ES.UI.RenderLines = render
    expect(row and row.value == ES.UI.Signed(-42400) and not row.onClick and not row.sub, "sin enlace (oculta: %s)", tostring(hidden))
  end
  ES.Tabs.SetHidden("gold", false)
  CraftersJournalCommunity = world
  ES.db.goldWidgets, ES.charData.lastBatch, ES.db.earnTally = nil, nil, nil
end)

test("Ganar dinero y Mi oro: qué ventas son del lote (otra de antes, por partes, otro personaje, otra subasta)", function()
  EarnStart()
  local E, S = ES.Earn, ES.Sales
  EarnBatch(5)
  ES.charData.batch = nil
  -- Vendida ayer y cobrada hoy: no pudo salir de este lote
  S.Add(NOW - DAY, "sale", BAG, 2, 20000, 0)
  expect_eq(E.TallySummary().units, 0, "una venta de antes de fabricarlas")
  -- Por partes, cada una con lo suyo
  S.Add(NOW + 60, "sale", BAG, 1, 20000, 1000)
  local t = E.TallySummary(NOW + 61)
  expect(t.total == 9000 and t.plan == 5000 and t.left == 4, "una de cinco")
  -- Desde otro personaje de la misma subasta, cuenta; desde otra subasta, no
  local realm, charKey = ES.RealmKey, ES.CharKey
  ES.CharKey = function() return "Bea-Player-1-B" end
  S.Add(NOW + 70, "sale", BAG, 1, 20000, 1000)
  expect_eq(E.TallySummary(NOW + 71).units, 2, "otro personaje")
  ES.RealmKey = function() return "gm-otra-subasta" end
  S.Add(NOW + 80, "sale", BAG, 1, 20000, 1000)
  S.Add(NOW + 81, "expire", BAG, 1, 0)
  ES.RealmKey, ES.CharKey = realm, charKey
  t = E.TallySummary(NOW + 90)
  expect(t.units == 2 and t.left == 3 and t.items[1].leftLost == 0, "otra subasta no cuenta")
  -- Caducada: sigue por vender 30 días más desde que volvió
  NOW = NOW + 25 * DAY
  S.Add(NOW, "expire", BAG, 3, 0)
  NOW = NOW + 20 * DAY
  expect_eq(E.TallySummary().left, 3, "volvió hace 20 días: sigue")
  NOW = NOW + 11 * DAY
  t = E.TallySummary()
  expect(t.left == 0 and t.total == 18000, "31 días sin moverse: fuera, sin ganar ni perder")
  -- Roto: no falla
  ES.db.earnTally.lots = { [NOW] = "x" }
  ES.db.earnTally.pool[BAG] = { { NOW, 2, 1, p = "x", d = -4, r = 7, l = NOW } }
  S.Add(NOW + 1, "expire", BAG, 1, 0)
  S.Add(NOW + 2, "sale", BAG, 1, 100, 0)
  expect(E.TallySummary(NOW + 3), "con lo guardado roto")
  ES.db.earnTally = nil
end)

test("Ganar dinero e Inversiones: ninguna venta en los dos sitios", function()
  EarnStart()
  local I, IM = ES.Invest, ES.InvestMail
  local book, savedFlush = I.Book()[BAG], IM.Flush
  IM.Flush = function() end
  IM.Forget()
  ES.db.investMail = nil
  I.Book()[BAG] = { moves = { { t = NOW - DAY, kind = "buy", n = 10, unit = 9000 } } }
  local ok, err = pcall(function()
    EarnBatch(4)
    ES.charData.batch = nil
    NOW = NOW + DAY
    -- Vendes 6: 4 son del lote; en Inversiones se proponen las otras 2, con su parte
    TakeMail({ { money = 114000, days = 30, invoice = { "seller", "Runecloth Bag", 120000, 6000, 6 } } })
    expect_eq(ES.Earn.TallySummary().units, 4, "las del lote")
    local line = IM.pending[BAG]
    expect(line and line.n == 2 and line.bid == 40000 and line.cut == 2000, "en Inversiones, las otras 2")
    -- Todas del lote: Inversiones no pregunta
    IM.Clear()
    EarnBatch(3)
    ES.charData.batch = nil
    TakeMail({ { money = 57000, days = 30, invoice = { "seller", "Runecloth Bag", 60000, 3000, 3 } } })
    expect_eq(IM.pending[BAG], nil, "pregunta por las del lote")
    -- Las que apuntas con «Fabricar» se siguen en Inversiones
    EarnBatch(3)
    ES.charData.batch = nil
    expect(I:Craft(BAG, 18405, 2, 2), "Fabricar")
    expect_eq(ES.Earn.TallySummary().left, 1, "salen del lote")
  end)
  IM.Clear()
  IM.Flush, I.Book()[BAG] = savedFlush, book
  I.Dirty()
  ES.db.earnTally = nil
  if not ok then error(err, 0) end
end)

test("Ganar dinero: los resultados de tus lotes no cambian lo que propone (la mejora es de la app)", function()
  EarnStart()
  EarnBatch(8)
  ES.charData.batch = nil
  for i = 1, 3 do ES.Sales.Add(NOW + i, "expire", BAG, 8, 0) end
  local saved = CraftersJournalCommunity
  CraftersJournalCommunity = nil
  expect_eq(ES.Earn.SalesHint(BAG), nil, "sin nota de la app, sin ajuste")
  CraftersJournalCommunity, ES.db.earnTally = saved, nil
end)

-- (Bruno 27-12: «en la tarjeta de make money debería, si aún no hay nada, haberlo, o un cta para que hagas el primer batch»)
test("Con Ganar dinero, la tarjeta: sin lotes invita al primero; con uno sin vender, lo que queda; con ventas, lo ganado", function()
  local page = WidgetPage()
  ES.db.goldWidgets, ES.db.earnTally, ES.charData.batch = nil, nil, nil
  ES:RenderGold()
  local profs = ES.Earn.MyProfessions
  ES.Earn.MyProfessions = function() return { "tailoring" } end
  ES:RenderGold()
  local c = page.dash.earn
  expect(c and c:IsShown() and c.start:IsShown(), "sin lotes, la tarjeta con su botón")
  expect_eq(c.start:GetText(), ES.L["Haz tu primer lote"], "el botón")
  local shown
  local show = ES.ShowMainFrame
  ES.ShowMainFrame = function(_, k) shown = k end
  Press(c.start)
  ES.ShowMainFrame = show
  expect_eq(shown, "money", "lleva a Ganar dinero")
  -- Lote empezado, sin fabricar nada
  EarnBatch(0)
  ES:RenderGold()
  expect_eq(c.start:GetText(), ES.L["Seguir con el lote"], "con uno en marcha")
  -- Fabricado y sin vender
  EarnBatch(4)
  ES.charData.batch = nil
  ES:RenderGold()
  expect(not c.start:IsShown(), "el botón sobra")
  expect_eq(c.rows[1].value:GetText(), "4", "por vender")
  expect_eq(c.rows[2].value:GetText(), ES.UI.Signed(-20000), "previsto")
  -- Con ventas
  ES.Sales.Add(NOW + 1, "sale", BAG, 1, 20000, 1000)
  ES:RenderGold()
  expect_eq(c.value:GetText(), ES.UI.Signed(-9000), "lo ganado")
  -- A cuántas ventas se ajusta: a la derecha de la cifra, solo si algo cambia
  expect_eq(c.sub:GetText(), "", "sin ajuste no presume")
  local tuned = ES.Earn.TunedText
  ES.Earn.TunedText = function() return "AJUSTE", true end
  ES:RenderGold()
  expect(c.sub:GetText():find("AJUSTE", 1, true), "con ajuste, lo dice")
  ES.Earn.TunedText = tuned
  -- Oculta a mano, sigue oculta
  ES.db.earnTally = nil
  W.Hide("earn")
  ES:RenderGold()
  expect(not c:IsShown(), "oculta a mano")
  W.Reset()
  ES:RenderGold()
  expect(c:IsShown(), "Volver a los de inicio la trae")
  ES.Earn.MyProfessions = profs
end)

test("Depósitos: tres objetos a la vez son tres subastas, y se reconocen los tres", function()
  Start(1000000)
  ES.db.goldBook = nil
  FireEvent("AUCTION_HOUSE_SHOW")
  ES.Sales.Add(NOW, "post", BAG, 3, 16000)
  Change(-3442) Change(-3442) Change(-3442) Change(-3442)
  FireEvent("AUCTION_HOUSE_CLOSED")
  local moves = ES.db.goldBook.chars[ES:CharKey()].moves
  for i = 1, 3 do expect(moves[i].k == "post" and moves[i].i == BAG and moves[i].n == 1, "el depósito %d", i) end
  expect_eq(moves[4].i, nil, "un cuarto no es suyo")
  expect_eq(GB.DepositOf(BAG, NOW), 3442, "por unidad")
  -- Los de antes: el primero con las tres y los otros dos sueltos
  moves[1].n, moves[2].k, moves[2].i, moves[3].k, moves[3].i = 3, nil, nil, nil, nil
  expect_eq(GB.DepositOf(BAG, NOW), 3442, "también en lo ya guardado")
end)

-- (gold-details, Bruno 27-12: «que cada tarjeta sea clicable… y poder volver hacia atrás»)
test("Mi oro: cada tarjeta se pulsa y abre su detalle, que cuadra con ella, y Volver da un paso atrás", function()
  Start(100000)
  CraftersJournalCommunity = CraftersJournalCommunity or { v = 1, farms = {} }
  local T = DetailBook()
  ES.db.earnTally = nil
  ES.db.sales = { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", days = {
    [T] = { { NOW - 3500, "buy", 2770, 10, 100, 0 }, { NOW - 3000, "expire", 4306, 5, 0, 0 } } } } } }
  AllWidgets()
  OpenPage("gold")
  local page = ES.goldPage
  page.goldView, page.goldRange = "summary", 7
  ES:RenderGold()
  local want = { today = "day", earned = "earned", spent = "spent", top = "top", pace = "pace" }
  for key, view in pairs(want) do
    local card = page.dash[key]
    expect(card and card:IsShown() and card.arrow:IsShown(), "%s: sin tarjeta o sin su flecha", key)
    card:GetScript("OnMouseUp")(card)
    expect_eq(page.goldView, view, key)
    expect(page.back:IsShown() and not page.dash:IsShown() and not page.edit:IsShown(), "%s: el detalle, solo", key)
    expect(page.tabs:IsShown() ~= page.viewTitle:IsShown(), "%s: su título", key)
    expect(page.rows[1]:IsShown() and page.rows[2]:IsShown(), "%s: vacío", key)
    Press(page.back)
    expect_eq(page.goldView, "summary", key .. ": de vuelta")
  end
  -- Lo que suma cada uno (las filas sin la cifra de arriba)
  local function Lines(view, days) return (ES:GoldLines(T, view, days or 7)) end
  local function Find(lines, fn) for _, l in ipairs(lines) do if fn(l) then return l end end end
  -- Hoy: lo ganado y lo gastado, una fila por zona u objeto y nunca por moneda
  local day = Lines("day")
  local d = GB.Totals(T, 1)
  expect_eq(day[1].value, ES.UI.Signed(-(d.inc - d.out)), "hoy, el neto")
  expect(Find(day, function(l) return l.title == "Tanaris" end) and Find(day, function(l) return l.item == 2589 end), "zonas y objetos")
  expect(#day < 20, "%d filas", #day)
  -- De Tu ritmo a un día, a un objeto, y de vuelta paso a paso con el mismo periodo
  page.goldRange = 30
  page.dash.pace.onClick()
  local row
  for _, r in ipairs(page.rows) do if r:IsShown() and r.onClick then row = r break end end
  row.onClick()
  expect(page.goldView == "day" and page.goldDay and not page.range:IsShown(), "un día")
  local goldDay = page.goldDay
  row = nil
  for _, r in ipairs(page.rows) do if r:IsShown() and r.item and r.onClick then row = r break end end
  row.onClick()
  expect(page.goldView == "item" and page.goldDay == goldDay, "sus movimientos de ese día")
  for _, l in ipairs(Lines("item")) do expect(not l.move or l.move.day == goldDay, "solo de ese día") end
  Press(page.back)
  expect(page.goldView == "day" and page.goldDay == goldDay, "al día")
  Press(page.back)
  expect(page.goldView == "pace" and page.goldDay == nil and page.goldRange == 30, "a tu ritmo")
  Press(page.back)
  expect_eq(page.goldView, "summary", "y a la portada")
  -- Al editar, el clic no abre nada
  Press(page.edit)
  page.dash.pace.onClick()
  expect_eq(page.goldView, "summary", "editando no se abre")
  Press(page.edit)
  -- Un objeto comprado cuenta una vez, aunque el diario también sepa cuál es
  local moves = ES.db.goldBook.chars[ES:CharKey()].moves
  moves[#moves + 1] = { t = NOW - 3500, d = -1000, c = "ah", g = 1, k = "buy", i = 2770, n = 10 }
  local ore
  for _, x in ipairs(ES:GoldItems(T, 7)) do if x.itemID == 2770 then ore = x end end
  expect(ore.v == -1000 and ore.bought == 10, "la compra, una vez: %d", ore.v)
  -- Sin nada hoy, la tarjeta Hoy no abre un detalle vacío
  local char = ES.db.goldBook.chars[ES:CharKey()]
  char.days[T], char.moves = { gold = 1 }, {}
  ES:RenderGold()
  expect(not page.dash.today.arrow:IsShown(), "sin flecha")
  page.dash.today.onClick()
  expect_eq(page.goldView, "summary", "y no se abre")
  ES.db.goldWidgets, ES.db.sales = nil, nil
end)

-- (repaso del 28-12, tras lo de Inversiones en la 0.80.10) Lo guardado de verdad, en cuatro personajes de dos
-- reinos, con la fecha de hoy, mucho oro y el límite de números del juego: todas las vistas, periodos y clics
test("Mi oro al actualizar con tu historial de verdad en varios personajes: todas las pantallas, sin fallos", function()
  local db = RealData("db").CraftersJournalDB
  local TODAY = 1798450000 -- (28-12-2026)
  local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
  end
  -- El último movimiento pasa a ser de hoy, y con él todo lo demás
  local last = 0
  for _, c in pairs(db.goldBook.chars) do for _, m in ipairs(c.moves or {}) do last = math.max(last, m.t) end end
  local shift = math.floor((TODAY - last) / DAY)
  local function Days(days)
    local out = {}
    for d, x in pairs(days or {}) do out[GB.AddDays(d, shift)] = x end
    return out
  end
  for _, c in pairs(db.goldBook.chars) do
    c.days = Days(c.days)
    for _, m in ipairs(c.moves or {}) do m.t = m.t + shift * DAY end
  end
  for _, c in pairs(db.sales and db.sales.chars or {}) do
    c.days = Days(c.days)
    for _, lines in pairs(c.days) do for _, l in ipairs(lines) do l[1] = l[1] + shift * DAY end end
  end
  local key, best
  for k, c in pairs(db.goldBook.chars) do if not best or #(c.moves or {}) > #(best.moves or {}) then key, best = k, c end end
  -- (los datos de prueba son de antes de apuntar tanto: el que más tiene se completa con tres meses de juego)
  if #(best.moves or {}) < 500 then
    NOW, ES.db = TODAY, db
    local own, all = db.goldBook, Year(1, 95, 12)
    FillDays(all)
    db.goldBook = own
    local _, full = next(all.chars)
    best.days, best.moves = full.days, full.moves
    local lines = {}
    for d = 0, 60 do
      local t = TODAY - d * DAY
      lines[GB.Day(t)] = { { t, "sale", 2589, 5, 400, 100 }, { t, "sale", 2589, 5, 400, 100 }, { t, "buy", 4338, 20, 300, 0 },
        { t, "expire", 4306, 5, 0, 0 }, { t, "post", 4306, 5, 900, 0 } }
    end
    db.sales = db.sales or { v = 1, chars = {} }
    db.sales.chars[key] = { name = best.name, days = lines }
  end
  for i = 2, 4 do
    local c = Copy(best)
    c.name, c.realmKey = "Otro" .. i, i > 2 and "gm14-Horde" or c.realmKey
    for _, d in pairs(c.days) do d.gold = 1900000000 end -- (190.000 de oro cada uno: la suma pasa de 2^31)
    db.goldBook.chars["Otro" .. i .. "-Player-1-0000009" .. i] = c
    if db.sales and db.sales.chars[key] then db.sales.chars["Otro" .. i .. "-Player-1-0000009" .. i] = Copy(db.sales.chars[key]) end
  end
  -- Como lo deja la 0.80.11: sin nada de Mi oro
  db.goldWidgets, db.goldCooldownsHidden, db.goldScope, db.earnTally = nil, nil, nil, nil
  if db.sales then db.sales.doubles = nil end
  NOW = TODAY
  Boot(db)
  AllWidgets()
  OpenPage("gold")
  local page, seen = ES.goldPage, 0
  local function Check(what)
    local ok, err = pcall(ES.RenderGold, ES)
    if not ok then error(what .. ": " .. tostring(err), 0) end
    expect(page.dash:IsShown() or page.rows[1]:IsShown(), "%s: en blanco", what)
    seen = seen + 1
  end
  for _, scope in ipairs({ "account", "char", "account" }) do
    GB.SetScope(scope)
    for _, days in ipairs({ 7, 30, 90, 365 }) do
      page.goldRange = days
      for _, view in ipairs({ "summary", "earned", "spent", "statement", "day", "top", "pace", "cooldowns" }) do
        page.goldView, page.goldCat, page.goldItem, page.goldDay, page.goldStack = view, nil, nil, nil, nil
        Check(view .. " " .. days .. " " .. scope)
        if view ~= "summary" and view ~= "statement" and view ~= "cooldowns" then
          -- Y dentro de la primera fila que abre algo, con vuelta
          for _, r in ipairs(page.rows) do
            if r:IsShown() and r.onClick and page.goldView == view then
              r.onClick()
              if page.goldView ~= view or page.goldItem then
                Check(view .. ": dentro")
                Press(page.back)
                expect_eq(page.goldView, view, "Volver")
              end
              break
            end
          end
        end
      end
    end
  end
  note("%d pantallas; oro de la cuenta: %.0f", seen, GB.Summary().now)
  expect(GB.Summary().now > 2 ^ 31, "la cuenta no pasa del límite: la prueba no prueba nada")
  page.goldView, page.goldStack = "summary", nil
  Press(page.edit)
  Press(page.edit)
  for _, tab in ipairs({ "invest", "money", "shopping", "home" }) do OpenPage(tab) end
  expect_eq(#RECORDED_ERRORS, 0, "errores apuntados: " .. table.concat(RECORDED_ERRORS, "; "))
end, { boot = false })

-- (openspec earn-lot-chart; Bruno 28-12: «¿cómo veo que ha mejorado el make money?»)
test("Con Ganar dinero: dos barras por lote, del más viejo al más nuevo; a medio vender o a pérdida se entiende", function()
  Start(1000000)
  local E = ES.Earn
  ES.db.earnTally, ES.db.sales = nil, nil
  local page = ES.goldPage
  if not page then OpenPage("gold") page = ES.goldPage end
  local function Show()
    page.goldView, page.goldRange, page.goldStack = "earn", 7, nil
    ES:RenderGold()
    return page.lotChart
  end
  OpenPage("gold")
  -- Uno solo, con los números del primer lote de Bruno
  local one = NOW - 9 * DAY
  E.TallyMade(10004, 3, one, 10279, 4457, one)
  E.TallySold(one + 60, "sale", 10004, 3, 16399, 2457)
  local c = Show()
  expect(c and c:IsShown() and page.topPad > 0, "sin gráfico")
  expect_eq(#c.lots, 1, "un lote")
  local g = c.groups[1]
  expect(c.lots[1].gain == 15903 and c.lots[1].plan == 13371, "ganado y previsto: %s y %s", c.lots[1].gain, c.lots[1].plan)
  expect(g.plan:IsShown() and g.won:IsShown() and not g.wait:IsShown() and g.left:GetText() == "", "dos barras y nada por vender")
  expect_eq(g.value:GetText(), ES.UI.Signed(-15903), "la cifra, la de la tarjeta")
  -- A medio vender: se compara con lo previsto de lo vendido; el resto, en claro
  local two = NOW - 5 * DAY
  E.TallyMade(10004, 4, two, 10000, 5000, two)
  E.TallySold(two + 60, "sale", 10004, 1, 16000, 800)
  -- A pérdida, y otro sin vender nada
  local three, four = NOW - 3 * DAY, NOW - DAY
  E.TallyMade(2589, 2, three, 9000, 1000, three)
  E.TallySold(three + 60, "sale", 2589, 2, 5000, 500)
  E.TallyMade(4306, 5, four, 100, 50, four)
  c = Show()
  expect(#c.lots == 4 and c.lots[1].t == one and c.lots[4].t == four, "en orden")
  local x = c.lots[2]
  expect(x.gain == 5200 and x.plan == 5000 and x.left == 3 and x.leftPlan == 15000, "a medio vender: %s, %s, %s, %s", x.gain, x.plan, x.left, x.leftPlan)
  expect(c.groups[2].wait:IsShown() and c.groups[2].left:GetText() == string.format(ES.L["quedan %d por vender"], 3), "lo que queda se ve")
  expect(c.lots[3].gain == -8500 and c.groups[3].won:IsShown(), "a pérdida: %s", c.lots[3].gain)
  expect_eq(c.groups[4].value:GetText(), "", "sin vender nada, ninguna cifra")
  expect(c.groups[4].wait:IsShown() and not c.groups[4].won:IsShown() and not c.groups[4].plan:IsShown(), "solo lo que se espera")
  local sum = 0
  for _, l in ipairs(c.lots) do sum = sum + l.gain end
  expect_eq(sum, E.TallySummary().total, "suma lo que dice la tarjeta")
  -- Todo cabe, con cualquier ancho y muchos lotes
  for k = 1, 30 do
    local t = NOW - DAY + k * 600
    E.TallyMade(4306, 1, t, 100, 50, t)
    E.TallySold(t + 1, "sale", 4306, 1, 200 + k, 10)
  end
  for _, w in ipairs({ 762, 1000, 1330, 1900 }) do
    expect(ES.UI.EarnLotChart(page, w) > 0, "ancho %d", w)
    expect(#c.lots <= 12 and #c.lots * 95 <= w, "%d lotes en %d", #c.lots, w)
  end
  -- En las demás vistas no sale; caducado el plazo, lo que no se vendió ya no se espera
  page.goldView = "summary"
  ES:RenderGold()
  expect(not c:IsShown(), "sigue en la portada")
  for _, l in ipairs(E.LotHistory(50, NOW + 40 * DAY)) do expect(l.left == 0 and l.u > 0, "un lote viejo sin vender sigue") end
  ES.db.earnTally = nil
end)

-- (28-12, datos de Bruno) Tres túnicas cobradas del correo de golpe llegaron en dos cobros: una quedó sin nombre
test("ventas del correo cobradas de golpe: cada cobro con sus objetos y unidades, aunque lleguen juntas", function()
  Start(1000000)
  FireEvent("MAIL_SHOW")
  local _, c = Today()
  local function Moves()
    local out = {}
    for _, m in ipairs(c.moves or {}) do out[#out + 1] = m end
    return out
  end
  for _ = 1, 3 do
    GB.Note("sale", 10004, 1)
    GB.MailSale(10004, 1, 19022)
  end
  Change(38044)
  Change(19022)
  local m = Moves()
  expect(#m == 2 and m[1].i == 10004 and m[1].n == 2 and m[2].i == 10004 and m[2].n == 1, "dos y una: %d movimientos, %s y %s", #m, tostring(m[1].n), tostring(m[2] and m[2].n))
  -- Dos objetos distintos en un cobro: uno por objeto, y suman lo mismo
  GB.MailSale(10004, 1, 19022)
  GB.MailSale(2589, 20, 1500)
  Change(20522)
  m = Moves()
  expect(#m == 4 and m[3].i == 10004 and m[3].d == 19022 and m[4].i == 2589 and m[4].n == 20 and m[4].d == 1500, "uno por objeto")
  expect_eq(m[4].g, MONEY, "el saldo encadena")
  -- Lo que no casa no se inventa
  GB.MailSale(2589, 5, 700)
  Change(333)
  expect(Moves()[5].i == nil, "un cobro de otra cosa se lleva el objeto")
  expect_eq((Today()).inc.ah, 38044 + 19022 + 20522, "todo, de la subasta")
  FireEvent("MAIL_CLOSED")
end)

-- (captura de Bruno, 28-12) «Lo que compraste en la subasta»: sin línea debajo, el nombre se quedaba arriba
test("tarjetas con objetos: sin segunda línea, el nombre va a la altura del icono", function()
  Start(1000000)
  if not ES.goldPage then OpenPage("gold") end
  local c = ES.GoldKit.TopCard(ES.goldPage.content, ES.goldPage, "x")
  local function Point(r) return rawget(r.name, "_points")[1][1] end
  c:SetItems({ { itemID = 2589, value = 5 }, { itemID = 4306, value = 5, sub = "2 u." } }, "")
  expect_eq(Point(c.rows[1]), "LEFT", "sin segunda línea, centrado")
  expect_eq(Point(c.rows[2]), "TOPLEFT", "con ella, arriba")
end)

-- (openspec gold-item-dates; Bruno 29-12: «¿se podría poner la fecha?, para ver cuándo pasó esto»)
test("Ganado y Gastado: cada fila dice cuándo pasó; de varios días, la última vez; de lo viejo, sin hora", function()
  Start(1000)
  local T = GB.Day()
  ITEM_INFO[2589] = { name = "Linen Cloth", quality = 1 }
  ITEM_INFO[4306] = { name = "Silk Cloth", quality = 1 }
  local function Rows(moves, side, cat)
    local out = {}
    local total = 0
    for _, m in ipairs(moves) do total = total + math.abs(m.d) end
    local day = { gold = 1000, inc = {}, out = {} }
    day[side == "spent" and "out" or "inc"][cat] = total
    ES.db.goldBook = { v = 1, chars = { [ES:CharKey()] = { name = "Yo", now = 1000, days = { [T] = day }, moves = moves } } }
    ES.GoldForgetOld()
    for _, l in ipairs(ES:GoldDetailLines(T, side, 30, cat)) do
      if l.group then out[l.item or l.group.label or l.group.kind] = l end
    end
    return out
  end
  local function At(t) return ES.GoldDayLabel(GB.Day(t), T) .. " " .. os.date("%H:%M", t) end
  local a, b = NOW - 5 * DAY, NOW - 2 * DAY
  for _, x in ipairs({ { "earned", 1, "vsale" }, { "spent", -1, "vbuy" } }) do
    local side, sign, k = x[1], x[2], x[3]
    local r = Rows({
      { t = a, d = sign * 100, c = "vendor", g = 1, k = k, i = 2589, n = 1 },
      { t = a + 60, d = sign * 300, c = "vendor", g = 1, k = k, i = 4306, n = 1 },
      { t = b, d = sign * 100, c = "vendor", g = 1, k = k, i = 2589, n = 1 },
    }, side, "vendor")
    expect(r[4306].sub:find(At(a + 60), 1, true) and not r[4306].sub:find(string.format(ES.L["Última vez: %s"], ""), 1, true), "%s: un día: %s", side, tostring(r[4306].sub))
    expect(r[2589].sub:find(string.format(ES.L["Última vez: %s"], At(b)), 1, true), "%s: la última: %s", side, tostring(r[2589].sub))
  end
  -- Por zona y por persona, también
  expect(Rows({ { t = b, d = 50, c = "loot", g = 1, z = "Tanaris", x = 3 } }, "earned", "loot").Tanaris.sub:find(At(b), 1, true), "por zona")
  expect(Rows({ { t = b, d = 50, c = "mail", g = 1, p = "Ana" } }, "earned", "mail").Ana.sub:find(At(b), 1, true), "por persona")
  -- Lo viejo sumado por día: el día, sin una hora inventada
  local each = GB.EachOld
  local old = GB.AddDays(T, -9)
  GB.EachOld = function(_, _, fn) fn({ day = old, d = 700, c = "vendor", k = "vsale", i = 2589, n = 7, x = 1 }) end
  local r = Rows({ { t = b, d = 100, c = "vendor", g = 1, k = "vsale", i = 4306, n = 1 } }, "earned", "vendor")
  GB.EachOld = each
  ES.GoldForgetOld()
  expect(r[2589] and r[2589].sub:find(ES.GoldDayLabel(old, T), 1, true), "el día de lo viejo")
  expect(not r[2589].sub:find("%d:%d%d"), "con una hora que no se sabe: %s", r[2589].sub)
end)

-- (Bruno 29-12: «veo ítems de viernes, sábado, viernes, sábado, jueves… tendría que estar ordenado por fecha»)
test("Ganado y Gastado: por fecha, lo más reciente arriba, también lo gris, los depósitos y lo viejo", function()
  Start(1000)
  local T, AD = GB.Day(), GB.AddDays
  for id, q in pairs({ [2589] = 1, [4306] = 1, [2770] = 1, [3300] = 0 }) do ITEM_INFO[id] = { name = "Obj" .. id, quality = q } end
  local function Order(side, cat, moves, days, olds)
    ES.db.goldBook = { v = 1, chars = { [ES:CharKey()] = { name = "Yo", now = 1000, days = days, moves = moves } } }
    ES.GoldForgetOld()
    local each = GB.EachOld
    if olds then GB.EachOld = function(_, _, fn) for _, o in ipairs(olds) do fn(o) end end end
    local out = {}
    for _, l in ipairs((ES:GoldDetailLines(T, side, 30, cat))) do
      local g = l.group
      if g then out[#out + 1] = tostring(g.item or g.label or (g.kind == "oldday" and "sin" or g.kind)) end
    end
    GB.EachOld = each
    ES.GoldForgetOld()
    return table.concat(out, " ")
  end
  local function M(ago, d, c, k, i) return { t = NOW - ago * DAY, d = d, c = c, g = 1, k = k, i = i, n = 1 } end
  -- Vendedor: el más caro es el más viejo; el gris, en medio; un objeto con dos ventas, por la última;
  -- lo viejo sin hora, en su día; y un día del que solo queda el total, en el suyo
  local olds = { { day = AD(T, -9), d = 50, c = "vendor", k = "vsale", i = 2770, n = 1, x = 1 } }
  local days = { [T] = { gold = 1000, inc = {} }, [AD(T, -1)] = { gold = 1000, inc = { vendor = 100 } }, [AD(T, -2)] = { gold = 1000, inc = { vendor = 5 } },
    [AD(T, -5)] = { gold = 1000, inc = { vendor = 9100 } }, [AD(T, -7)] = { gold = 1000, inc = { vendor = 30 } }, [AD(T, -9)] = { gold = 1000, inc = { vendor = 50 } } }
  expect_eq(Order("earned", "vendor", { M(5, 9000, "vendor", "vsale", 4306), M(5, 100, "vendor", "vsale", 2589), M(2, 5, "vendor", "vsale", 3300),
    M(1, 100, "vendor", "vsale", 2589) }, days, olds), "2589 grey 4306 sin 2770", "vendedor")
  -- Gastado en la subasta: los depósitos, en su fecha y no siempre al final
  expect_eq(Order("spent", "ah", { M(3, -900, "ah", "buy", 4306), M(1, -10, "ah", "post", 4306), M(2, -20, "ah", "buy", 2589) },
    { [T] = { gold = 1000, out = {} }, [AD(T, -3)] = { gold = 1, out = { ah = 900 } }, [AD(T, -2)] = { gold = 1, out = { ah = 20 } }, [AD(T, -1)] = { gold = 1, out = { ah = 10 } } }),
    "deposits 2589 4306", "gastado en la subasta")
end)

-- (openspec gold-sales-card; Bruno 29-12) Las tarjetas que enciende la app: existen solo con su señal
test("tarjetas de la app: solo con su señal, salen solas con su reborde, y ocultas se quedan ocultas", function()
  local page = WidgetPage()
  local d, world = page.dash, CraftersJournalCommunity
  local ok, err = pcall(function()
    ES.db.goldWidgets, ES.db.goldAuto = { "earned", "today" }, nil
    local function Set(cards) CraftersJournalCommunity = { v = 1, farms = {}, cards = cards } ES:RenderGold() end
    local t = time()
    for name, till in pairs({ sin = false, caducada = t, lejos = t + 90 * DAY, rota = "x" }) do
      Set({ sales = till or nil, cooldowns = till or nil, earn = till or nil })
      expect_eq(Keys(W.Visible()), "earned,today", name)
      Press(page.edit)
      for _, key in ipairs({ "sales", "cooldowns", "earn" }) do expect(not (d.edits[key] and d.edits[key]:IsShown()), "%s, %s: sale al editar", key, name) end
      Press(page.edit)
    end
    -- (lo que la app escribía para «Qué fabricar hoy», ya quitada, no enciende nada)
    CraftersJournalCommunity = { v = 1, farms = {}, rec = { expires = t + DAY, up = { { i = 10, s = "up", n = 1, p = 1, g = 1 } } }, cards = { craft = t + DAY } }
    ES:RenderGold()
    expect_eq(Keys(W.Visible()), "earned,today", "la de antes")
    Set({ sales = t + DAY })
    expect_eq(Keys(W.Visible()), "earned,today,sales", "sale sola")
    expect(d.sales:IsShown() and d.sales.edge and d.sales.title:GetText():find(ES.UI.EARN_STAR, 1, true), "con su reborde y su estrella")
    expect(not d.earned.edge, "las demás, sin él")
    Press(page.edit) Press(d.edits.sales) Press(page.edit)
    Set({ sales = t + 2 * DAY })
    expect_eq(Keys(W.Visible()), "earned,today", "vuelve sola tras ocultarla")
    Press(page.edit) Press(d.edits.sales) Press(page.edit)
    expect_eq(Keys(W.Visible()), "earned,today,sales", "puesta otra vez")
    Set(nil)
    Press(page.edit) Press(d.edits.today) Press(page.edit)
    Set({ sales = t + DAY })
    expect_eq(Keys(W.Visible()), "earned,sales", "al volver la señal")
    W.Reset()
    Set({ sales = t + DAY, cooldowns = t + DAY, earn = t + DAY })
    expect_eq(Keys(W.Visible()), "today,earned,spent,cooldowns,sales,earn,top", "de inicio, con las tres")
    expect(d.earn.edge, "la de Ganar dinero, con su reborde")
    -- (Bruno 29-12, «roto»: la banda dorada acababa a media cifra) el brillo se apaga: nunca un color liso
    expect(not d.earn.shine or d.earn.shine.SetGradient, "el brillo, en degradado")
    -- (un orden guardado con la tarjeta de antes)
    ES.db.goldWidgets, ES.db.goldAuto = { "earned", "craft", "today" }, { craft = true, cooldowns = true, earn = true }
    expect_eq(Keys(W.Visible()), "earned,today,sales", "con un orden de antes")
  end)
  CraftersJournalCommunity = world
  ES.db.goldWidgets, ES.db.goldAuto = nil, nil
  if not ok then error(err, 0) end
end)

test("Tus ventas: cuánto tarda sin inventar la hora, beneficio solo si se sabe el coste, lo que vuelve y las dos semanas", function()
  local page = WidgetPage()
  local world, ledger, book, tally = CraftersJournalCommunity, ES.db.sales, ES.db.goldBook, ES.db.earnTally
  local ok, err = pcall(function()
    CraftersJournalCommunity = { v = 1, farms = {}, cards = { sales = time() + DAY } }
    ES.db.goldWidgets, ES.db.goldAuto = nil, nil
    local AD, T, H = GB.AddDays, GB.Day(), 3600
    local base = NOW - 3 * DAY
    local lines, moves = {}, {}
    local function L(t, kind, id, n, unit, fee) local k = ES.Sales.Day(t) lines[k] = lines[k] or {} table.insert(lines[k], { t, kind, id, n, unit or 0, fee or 0 }) end
    local function Got(t, id) moves[#moves + 1] = { t = t, d = 100, c = "ah", g = 1, k = "sale", i = id, n = 1 } end
    -- 1: la hora es la suya (se cobró después): 5 h. Comprado antes de anunciarlo: se sabe el coste
    L(base - H, "buy", 101, 2, 300) L(base, "post", 101, 2, 1000) L(base + 5 * H, "sale", 101, 2, 1000, 100) Got(base + 20 * H, 101)
    -- 2: la hora es la del cobro: solo «menos de»; la compra fue después de anunciarlo, no cuenta como coste
    L(base, "post", 102, 1, 500) L(base + 60, "buy", 102, 1, 400) L(base + 19.5 * H, "sale", 102, 1, 500, 25) Got(base + 19.5 * H, 102)
    -- 3: volvió, y al ponerla otra vez se vendió: cuenta desde la segunda vez. Cobrada dos días después: «< 24 h»
    L(base - 10 * H, "post", 103, 1, 900) L(base, "expire", 103, 1) L(base + 1, "post", 103, 1, 800) L(base + 2 * DAY, "sale", 103, 1, 800, 40) Got(base + 2 * DAY, 103)
    -- 4: de un lote de Ganar dinero; sin su anuncio apuntado, sin tiempo
    L(base, "sale", 104, 3, 1000, 150)
    -- 5: solo volvió. 6: lo de otro personaje no casa con el anuncio de este
    L(base, "cancel", 105, 4)
    L(base, "post", 106, 1, 10)
    -- 7: justo antes del periodo: no cuenta
    L(NOW - 8 * DAY, "sale", 107, 1, 100, 5)
    local k = ES.Sales.Day(base + H)
    ES.db.sales = { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", days = lines },
      ["Zoe-Player-1-Z"] = { name = "Zoe", days = { [k] = { { base + H, "sale", 106, 1, 10, 0 } } } } } }
    ES.db.goldBook = { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", moves = moves, days = {
      [AD(T, -13)] = { gold = 10 }, [AD(T, -8)] = { gold = 3010, inc = { ah = 3000 } }, [AD(T, -2)] = { gold = 10010, inc = { ah = 7000 } } } } } }
    ES.db.earnTally = { v = 1, pool = {}, items = { [104] = { u = 3, g = 2850, c = 1200, nc = 0, last = base } }, months = {}, lots = {} }
    ES.SalesCard.Clear()
    local s = ES.SalesCard.Stats(T, 7)
    local by = {}
    for _, x in ipairs(s.items) do by[x.itemID] = x end
    local Wait = ES.SalesCard.Wait
    expect_eq(Wait(by[101].wait), string.format(ES.L["%d h"], 5), "hora de verdad")
    expect_eq(by[101].profit, 1900 - 600, "lo cobrado menos lo que costó")
    expect_eq(Wait(by[102].wait), "< " .. string.format(ES.L["%d h"], 20), "hora del cobro")
    expect_eq(by[102].profit, nil, "comprado después de anunciarlo")
    expect_eq(Wait(by[103].wait), "< " .. string.format(ES.L["%d h"], 24), "nunca más de lo que dura una subasta")
    expect_eq(by[103].back, 1, "volvió una vez")
    expect(by[104].wait == nil and by[104].profit == 2850 - 1200, "el lote de Ganar dinero")
    expect(by[105].sold == 0 and by[105].back == 4 and by[105].profit == nil, "solo volvió")
    expect(by[106].wait == nil and not by[107], "otro personaje, y fuera del periodo")
    expect_eq(s.best.itemID, 104, "la que más beneficio")
    expect_eq(Wait(s.wait), "< " .. string.format(ES.L["%d h"], 20), "la mediana, con algún tope, también lo es")
    expect(s.week == 7000 and s.before == 3000, "7 días y los 7 de antes: %s, %s", tostring(s.week), tostring(s.before))
    -- La tarjeta y su lista
    ES:RenderGold()
    local c = page.dash.sales
    expect(c:IsShown() and c.sub:GetText():find(ES.Money(3000), 1, true), "los 7 de antes")
    expect_eq(c.rows[1].value:GetText(), Wait(s.wait), "tarda")
    expect_eq(c.rows[2].value:GetText(), string.format(ES.L["%d de %d"], s.lost, s.sales + s.lost), "volvió")
    -- (en subastas, no en unidades: 4 ventas de 7 unidades y 2 vueltas de 5; el otro personaje, según el ámbito)
    expect(s.lost == 2 and s.sales < s.sold and by[104].sales == 1 and by[105].lost == 1, "en subastas: %d de %d", s.lost, s.sales + s.lost)
    c.onClick()
    expect_eq(page.goldView, "sales", "su lista")
    local shown = 0
    for _, r in ipairs(page.rows) do if r:IsShown() then shown = shown + 1 end end
    expect_eq(shown, 2 + #s.items, "una fila por objeto")
    Press(page.back)
    -- Sin historial de los 7 de antes no se comparan; y con algo nuevo en el libro se vuelve a calcular
    ES.db.goldBook.chars[ES:CharKey()].days[AD(T, -13)], ES.db.goldBook.chars[ES:CharKey()].days[AD(T, -8)] = nil, nil
    ES.Sales.Add(NOW, "sale", 101, 1, 1000, 50)
    s = ES.SalesCard.Stats(T, 7)
    expect_eq(s.before, nil, "sin historial")
    for _, x in ipairs(s.items) do if x.itemID == 101 then expect(x.sold == 3 and x.profit == nil, "la tercera no se sabe lo que costó") end end
    ES:RenderGold()
    expect_eq(c.sub:GetText(), ES.L["en 7 días"], "sin comparar")
    -- Sin ventas: cómo empezar, nunca en blanco
    ES.db.sales, ES.db.goldBook = { v = 1, chars = {} }, { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", days = { [T] = { gold = 500 } } } } }
    ES.SalesCard.Clear()
    ES:RenderGold()
    expect(c:IsShown() and #c.empty:GetText() > 40 and c.sub:GetText() == "", "en blanco")
    -- Lo roto no la tira
    ES.db.sales = { v = 1, chars = { [ES:CharKey()] = { days = { [T] = { 7, {}, { "x", "sale", 1 }, { NOW, "sale", "a", 1 }, { NOW, "sale", 5 }, { NOW, "sale", 5, 1 } } } } } }
    ES.SalesCard.Clear()
    expect_eq(ES.SalesCard.Stats(T, 7).sold, 1, "con líneas rotas")
  end)
  CraftersJournalCommunity, ES.db.sales, ES.db.goldBook, ES.db.earnTally = world, ledger, book, tally
  ES.db.goldWidgets, ES.db.goldAuto = nil, nil
  ES.SalesCard.Clear()
  if not ok then error(err, 0) end
end)

test("Tus ventas para quien acaba de hacerse miembro: con historial, llena; sin una venta, dice cómo empezar", function()
  local db = RealData("db").CraftersJournalDB
  db.goldWidgets, db.goldAuto, db.sales, db.goldBook, db.earnTally = nil, nil, nil, nil, nil
  BootReal({ db = db, app = false, before = function() CraftersJournalCommunity = { v = 1, farms = {}, cards = { sales = NOW + DAY } } end })
  MONEY = 50000
  FireEvent("PLAYER_MONEY")
  OpenPage("gold")
  local c = ES.goldPage.dash.sales
  expect(c and c:IsShown() and #c.empty:GetText() > 40 and not c.rows[1].label:IsShown(), "sin ventas")
  ES.Sales.Add(NOW - 3600, "post", 2589, 1, 100, 0)
  ES.Sales.Add(NOW, "sale", 2589, 1, 100, 5)
  ES:RenderGold()
  expect(c.empty:GetText() == "" and c.rows[1].label:IsShown(), "con la primera venta ya se llena")
  expect_eq(#RECORDED_ERRORS, 0, table.concat(RECORDED_ERRORS, "; "))
end, { boot = false })

-- (Bruno 29-12: «que un usuario que sea miembro y tenga la app le salgan») El camino de verdad: el archivo tal como lo
-- escribe la app (a3.rs, write_data_addon), cargado antes que el addon, con lo guardado de verdad. Ningún comando
for _, case in ipairs({ { "miembro con la app", true, 0, true, true }, { "con la app y sin ser miembro", false, 0, false, false },
                        { "miembro que lleva dos días sin abrir la app", true, 2 * DAY, true, true },
                        { "miembro que lleva ocho días sin abrir la app", true, 8 * DAY, false, false } }) do
  test("tarjetas de miembro, solas al entrar: " .. case[1], function()
    local db = RealData("db").CraftersJournalDB
    db.goldWidgets, db.goldAuto, db.goldCooldownsHidden = nil, nil, nil
    BootReal({ db = db, app = false, before = function()
    local text = "CraftersJournalCommunity = {\n  v = 1,\n  generated = " .. NOW .. ",\n  sharing = true,\n  member = " .. tostring(case[2])
      .. ",\n  week = \"2026-W53\",\n  total = 0,\n  farms = {\n  },\n"
    if case[2] then
      text = text .. string.format("  cards = { cooldowns = %d, sales = %d, earn = %d },\n", NOW + 7 * DAY, NOW + 7 * DAY, NOW + 7 * DAY)
    end
    local f = assert(loadstring(text .. "}\n"))
    setfenv(f, _G)
    f()
    NOW = NOW + case[3]
    end })
    OpenPage("gold")
    note("%s; %d enfriamientos", ES:RealmKey(), #ES.GoldCooldowns())
    local seen, d = {}, ES.goldPage.dash
    for _, key in ipairs(ES.GoldWidgets.Visible()) do seen[key] = true end
    expect_eq(seen.sales or false, case[4], "Tus ventas")
    expect_eq(seen.cooldowns or false, case[5], "Enfriamientos")
    expect_eq(seen.earn or false, case[4], "Con Ganar dinero")
    expect_eq((d.sales and d.sales:IsShown()) and true or false, case[4], "Tus ventas, a la vista")
    expect_eq((d.cooldowns and d.cooldowns:IsShown()) and true or false, case[5], "Enfriamientos, a la vista")
    expect_eq(#RECORDED_ERRORS, 0, table.concat(RECORDED_ERRORS, "; "))
  end, { boot = false })
end

-- Quien actualiza desde la 0.80.11 sin la app: lo suyo sigue igual y ve Mi oro sin nada de miembro
test("actualizar desde la 0.80.11 sin la app: se abre donde siempre, todo se pinta y nada de miembro", function()
  local db = RealData("db").CraftersJournalDB
  for _, k in ipairs({ "goldWidgets", "goldAuto", "goldCooldownsHidden", "goldScope", "earnTally" }) do db[k] = nil end
  db.tabOrder = { "money", "invest", "home", "shopping", "calc", "inventory", "favor", "patterns" }
  local invest = 0
  for _ in pairs(db.invest and db.invest.chars or {}) do invest = invest + 1 end
  BootReal({ db = db, app = false })
  expect(not ES.HasApp(), "con app: la prueba no prueba nada")
  expect_eq(ES.Tabs.Visible()[1], "gold", "Mi oro, arriba")
  expect_eq(ES.Tabs.Visible()[2], "money", "y luego las suyas")
  expect_eq(ES.Tabs.StartKey(), "money", "se abre donde siempre")
  local after = 0
  for _ in pairs(ES.db.invest and ES.db.invest.chars or {}) do after = after + 1 end
  expect_eq(after, invest, "sus inversiones")
  for _, key in ipairs(ES.Tabs.Visible()) do if key ~= "farm" then OpenPage(key) end end
  OpenPage("gold")
  local page = ES.goldPage
  local d = page.dash
  Press(page.edit)
  for _, key in ipairs({ "sales", "cooldowns", "earn" }) do
    expect(not d[key] and not (d.edits[key] and d.edits[key]:IsShown()), "%s sale sin la app", key)
  end
  Press(page.edit)
  expect_eq(#RECORDED_ERRORS, 0, "errores: " .. table.concat(RECORDED_ERRORS, "; "))
end, { boot = false })

-- (openspec earn-member-card) A cuántas ventas se ajusta: solo las de recetas que sabes y que de verdad cambian
test("Tus ventas ajustan N recetas: cuenta solo lo que cambia, y sin la tarjeta Ganar dinero no lee las notas", function()
  local world, known = CraftersJournalCommunity, ES.IsRecipeKnown
  local ids = {}
  for spell, r in pairs(ES.Data.Alchemy.recipes) do
    if type(r.out) == "table" and r.out[1] and #ES.Invest.Recipes(r.out[1]) == 1 then ids[#ids + 1] = { item = r.out[1], spell = spell } end
  end
  table.sort(ids, function(a, b) return a.item < b.item end)
  local up, same, other = ids[1], ids[2], ids[3]
  local ok, err = pcall(function()
    ES.IsRecipeKnown = function(_, spell) return spell == up.spell or spell == same.spell end
    local function Set(cards, items) CraftersJournalCommunity = { v = 1, farms = {}, cards = cards, earn = { day = ES.Earn.Day(NOW), items = items } } end
    local notes = { [up.item] = { w = 1.3, p = 0, s = "sells", n = 0 }, [same.item] = { w = 1, p = 0, s = "ok", n = 0 }, [other.item] = { w = 0.5, p = 0, s = "slow", n = 0 } }
    Set({ cooldowns = NOW + DAY }, notes)
    expect(ES.Earn.SalesHint(up.item) == nil and ES.Earn.TunedText() == nil, "sin cards.earn no se lee nada")
    Set({ earn = NOW + DAY }, notes)
    expect(ES.Earn.SalesHint(up.item) ~= nil, "con cards.earn, sí")
    local x = ES.Earn.SalesTuned()
    expect(x.recipes == 1 and x.list[1].id == up.item and x.list[1].up, "una receta, y sube: %d", x.recipes)
    expect_eq(ES.Earn.TunedText(), ES.L["Tus ventas ajustan 1 receta"], "el texto")
    ES.IsRecipeKnown = function() return true end
    Set({ earn = NOW + DAY }, { [up.item] = notes[up.item], [same.item] = notes[same.item], [other.item] = notes[other.item] })
    x = ES.Earn.SalesTuned()
    expect(x.recipes == 2 and x.list[2].id == other.item and not x.list[2].up, "dos, la segunda baja")
    expect_eq(ES.Earn.TunedText(), string.format(ES.L["Tus ventas ajustan %d recetas"], 2), "en plural")
    ES.IsRecipeKnown = function(_, spell) return spell == up.spell or spell == same.spell end
    Set({ earn = NOW + DAY }, { [same.item] = notes[same.item], [other.item] = notes[other.item] })
    local text, on = ES.Earn.TunedText()
    expect(text == ES.L["Se ajustará a tus ventas cuando vendas más de lo que fabricas."] and on == false, "si nada cambia, no presume")
  end)
  CraftersJournalCommunity, ES.IsRecipeKnown = world, known
  if not ok then error(err, 0) end
end)

-- (openspec earn-streak; Bruno 29-12: «incentivar que hagan un batch cada día, para no perder la racha»)
test("racha de lotes: días seguidos con cualquier personaje, hoy no cuenta en contra y un día sin nada rentable no la rompe", function()
  Start(1000)
  local E, AD, T = ES.Earn, GB.AddDays, ES.Earn.Day(NOW)
  local chars, off = ES.db.characters, ES.db.streakOff
  local ok, err = pcall(function()
    local function Set(mine, alt, skip)
      local function H(list) local h = {} for k, n in pairs(list or {}) do h[AD(T, -k)] = { batches = n, lines = 1, invest = 0, profit = 0 } end return h end
      ES.db.characters = { a = { batchHistory = H(mine) }, b = { batchHistory = H(alt) }, c = {}, d = 7 }
      ES.db.streakOff = {}
      for _, k in ipairs(skip or {}) do ES.db.streakOff[AD(T, -k)] = true end
      return E.Streak()
    end
    local function Is(s, days, filled, total, today, what)
      expect(s.days == days and s.filled == filled and s.total == total and s.today == today, "%s: %d días, %d segmentos, %d lotes, hoy %s", what, s.days, s.filled, s.total, tostring(s.today))
    end
    Is(Set(), 0, 0, 0, false, "sin nada")
    Is(Set({ [0] = 1 }), 1, 1, 1, true, "el primero")
    Is(Set({ [0] = 2, [1] = 1 }), 2, 2, 3, true, "dos el mismo día: un día y dos lotes")
    Is(Set({ [1] = 1, [2] = 1 }), 2, 2, 2, false, "hoy aún no")
    Is(Set({ [2] = 1, [3] = 1 }), 0, 0, 2, false, "ayer nada: perdida, y el total sigue")
    Is(Set({ [0] = 1, [2] = 1 }, { [1] = 1, [3] = 1 }), 4, 4, 4, true, "entre dos personajes")
    Is(Set({ [0] = 1, [1] = 1, [2] = 1, [3] = 1, [4] = 1 }), 5, 5, 5, true, "cinco: llena")
    Is(Set({ [0] = 1, [1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1 }), 6, 1, 6, true, "seis: empieza otra")
    Is(Set({ [0] = 1, [3] = 1 }, nil, { 1, 2 }), 2, 2, 2, true, "dos días sin nada rentable: ni suman ni la rompen")
    -- Qué día cuenta como sin nada rentable: con precios de hoy, y nunca si en algún momento lo hubo
    ES.db.streakOff = nil
    local res = { scanTime = NOW - DAY, profs = { "x" }, known = 3 }
    E.StreakNote(res, false)
    expect(ES.db.streakOff == nil, "con precios de ayer no se sabe")
    res.scanTime = NOW
    E.StreakNote(res, false)
    expect_eq(ES.db.streakOff[T], true, "nada que hacer hoy")
    E.StreakNote(res, true)
    expect_eq(ES.db.streakOff[T], false, "luego sí lo hubo")
    E.StreakNote(res, false)
    expect_eq(ES.db.streakOff[T], false, "y ya no se deshace")
    -- La barra, en Ganar dinero y en Hoy
    Set({ [1] = 1, [2] = 1, [3] = 1 })
    OpenPage("money")
    local b = ES.earnPage.streak
    local head, title = ES.earnPage.head, ES.earnPage.titleLabel
    local gw, tw = head.GetWidth, title.GetStringWidth
    title.GetStringWidth = function() return 170 end
    head.GetWidth = function() return 900 end
    ES:RenderEarn()
    local shown = 0
    for _, s in ipairs(b.segs) do if s.fill:IsShown() then shown = shown + 1 end end
    expect(b:IsShown() and shown == 3 and b.days:GetText() == string.format(ES.L["Racha: %d"], 3), "la barra: %d", shown)
    -- (ventana estrecha: más corta y, si no cabe, fuera; nunca encima del título ni del calendario)
    for _, x in ipairs({ { 900, 200 }, { 634, 116 }, { 560, false } }) do
      head.GetWidth = function() return x[1] end
      ES:RenderEarn()
      expect_eq(b:IsShown() and math.floor(b._width + 0.5) or false, x[2], "con " .. x[1])
    end
    head.GetWidth, title.GetStringWidth = gw, tw
    ES.db.goldBook = { v = 1, chars = { [ES:CharKey()] = { name = "Bruno", days = { [GB.Day()] = { gold = 500 } } } } }
    ES.db.goldWidgets = nil
    OpenPage("gold")
    ES.goldPage.goldView = "summary"
    ES:RenderGold()
    local c = ES.goldPage.dash.today
    expect(c.streak:IsShown() and c.streak.streak.days == 3, "en Hoy")
  end)
  ES.db.characters, ES.db.streakOff = chars, off
  if not ok then error(err, 0) end
end)
