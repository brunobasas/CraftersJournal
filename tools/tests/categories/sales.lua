-- Libro de ventas (Sales.lua, openspec add-sales-ledger): ventas, compras, caducadas y retiradas del correo, anuncios
-- y vendedor, por personaje y día. Formato: docs/SALES_FORMATS.md (lo sube la app de Windows, A7)

local S = ES.Sales
local T0 = 1765800000 -- (mediados de diciembre de 2025: fechas de verdad para date())

local function Lines()
  local c = ES.db.sales and ES.db.sales.chars[ES:CharKey()]
  local out = {}
  for _, lines in pairs(c and c.days or {}) do
    for _, l in ipairs(lines) do out[#out + 1] = l end
  end
  table.sort(out, function(a, b) return a[1] < b[1] end)
  return out, c
end

local function Fresh()
  NOW = T0
  ES.db.sales = nil
  ES.db.noSalesLedger = nil
end

-- Un buzón simulado: MAILS[i] = { subject, money, days, invoice = { tipo, nombre, bid, comisión, count }, item = { id, n } }
local MAILS
local function Mailbox(list)
  MAILS = list
  GetInboxNumItems = function() return #MAILS, #MAILS end
  GetInboxHeaderInfo = function(i)
    local m = MAILS[i]
    if not m then return nil end
    return nil, nil, "Auction House", m.subject or "x", m.money or 0, 0, m.days or 30, m.item and 1 or 0
  end
  GetInboxInvoiceInfo = function(i)
    local v = MAILS[i] and MAILS[i].invoice
    if not v then return nil end
    return v[1], v[2], nil, v[3], v[3], 0, v[4], 0, 0, 0, v[5], false
  end
  GetInboxItem = function(i, a)
    local it = MAILS[i] and MAILS[i].item
    if not it or (a or 1) > 1 then return nil end
    return "item", it[1], 134400, it[2], 1, true
  end
end

test("venta del correo: unidades, precio por unidad y comisión de la factura, con la hora del correo", function()
  Fresh()
  local id = ES.Ledger.ItemIDByName and ES.Ledger.ItemIDByName("Linen Cloth")
  expect(id, "sin nombre da el id de la tela (datos del addon)")
  Mailbox({ { money = 950, days = 29, invoice = { "seller", "Linen Cloth", 1000, 50, 20 } } })
  S.OnTake(1)
  S.OnTake(1) -- (un addon de correo llama dos veces antes de que el servidor lo borre)
  local lines = Lines()
  expect_eq(#lines, 1, "una línea")
  local l = lines[1]
  expect_eq(l[2], "sale", "tipo")
  expect_eq(l[3], id, "objeto")
  expect_eq(l[4], 20, "unidades")
  expect_eq(l[5], 50, "precio por unidad")
  expect_eq(l[6], 50, "comisión")
  expect_eq(l[1], T0 - 86400, "llegó hace un día (quedan 29 de 30)")
end)

test("caducada, retirada y compra: con el objeto del correo", function()
  Fresh()
  AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
  AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
  Mailbox({
    { subject = "Auction expired: Linen Cloth", item = { 2589, 5 } },
    { subject = "Auction cancelled: Linen Cloth", item = { 2589, 3 } },
    { subject = "Auction won: Copper Ore", invoice = { "buyer", "Copper Ore", 600, 0, 10 }, item = { 2770, 10 } },
    { subject = "Hola", item = { 2589, 1 } }, -- (un correo de otro jugador: nada)
  })
  for i = 1, 4 do S.OnTake(i) end
  local kinds = {}
  for _, l in ipairs(Lines()) do kinds[#kinds + 1] = l[2] .. ":" .. l[3] .. ":" .. l[4] .. ":" .. l[5] end
  table.sort(kinds)
  expect_eq(table.concat(kinds, ","), "buy:2770:10:60,cancel:2589:3:0,expire:2589:5:0")
end)

test("anuncio: lo que pasa por C_AuctionHouse", function()
  Fresh()
  local saved = C_Item and C_Item.GetItemID
  C_Item = C_Item or {}
  C_Item.GetItemID = function(loc) return loc.id end
  S.OnPost({ id = 2589 }, 20, 55)
  C_Item.GetItemID = saved
  local l = Lines()[1]
  expect(l, "sin línea de anuncio")
  expect_eq(l[2] .. ":" .. l[3] .. ":" .. l[4] .. ":" .. l[5], "post:2589:20:55")
end)

test("vendedor: lo comprado y lo vendido, con lo que cambia el dinero", function()
  Fresh()
  local bags = { [2589] = 10 }
  local savedBags = S.Bags
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  MONEY = 10000
  S.MerchantShow()
  -- Compra 5 viales por 100
  bags[3371] = 5
  MONEY = MONEY - 100
  S.MerchantBags()
  -- Vende las 10 telas por 30
  bags[2589] = nil
  MONEY = MONEY + 30
  S.MerchantBags()
  -- Las bolsas antes que el dinero (los avisos del juego no van en orden): se espera al dinero
  bags[2770] = 2
  S.MerchantBags()
  MONEY = MONEY - 50
  S.MerchantBags()
  -- Algo cambia sin dinero (lo tiras): pasado el rato, nada
  bags[3371] = 4
  S.MerchantBags()
  NOW = NOW + 10
  S.MerchantBags()
  S.MerchantClosed()
  S.Bags = savedBags
  local got = {}
  for _, l in ipairs(Lines()) do got[#got + 1] = l[2] .. ":" .. l[3] .. ":" .. l[4] .. ":" .. l[5] end
  table.sort(got)
  expect_eq(table.concat(got, ","), "vbuy:2770:2:25,vbuy:3371:5:20,vsale:2589:10:3")
end)

-- (Bruno 24-12) dos compras seguidas de 10 galletas a 1g 8s salieron como 15 y 5 unidades por el
-- mismo dinero: las bolsas ya tenían parte de la segunda cuando llegó el dinero de la primera
test("vendedor: compras seguidas, las unidades salen del precio y no de las bolsas", function()
  Fresh()
  local bags = {}
  local savedBags = S.Bags
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  local saved = { GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo }
  GetMerchantNumItems = function() return 1 end
  GetMerchantItemID = function() return 13724 end
  GetMerchantItemInfo = function() return "Enriched Manna Biscuit", nil, 5400, 5 end -- (5 por 54s)
  MONEY = 100000
  S.MerchantShow()
  bags[13724] = 15 -- (10 de la primera y 5 de la segunda ya en las bolsas)
  MONEY = MONEY - 10800
  S.MerchantBags()
  bags[13724] = 20
  MONEY = MONEY - 10800
  S.MerchantBags()
  S.MerchantClosed()
  S.Bags = savedBags
  GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo = saved[1], saved[2], saved[3]
  local got = {}
  for _, l in ipairs(Lines()) do got[#got + 1] = l[2] .. ":" .. l[3] .. ":" .. l[4] .. ":" .. l[5] end
  expect_eq(table.concat(got, ","), "vbuy:13724:10:1080,vbuy:13724:10:1080")
end)
test("vendedor: ventas seguidas de un mismo objeto, cada una con sus unidades", function()
  Fresh()
  local bags = { [2589] = 40 }
  local savedBags = S.Bags
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  local savedInfo = GetItemInfo
  GetItemInfo = function(id) if id == 2589 then return "Linen", nil, 1, 1, 1, "", "", 20, "", "", 13 end end
  MONEY = 1000
  S.MerchantShow()
  bags[2589] = 0 -- (las dos pilas de 20 ya fuera, el dinero de la primera)
  MONEY = MONEY + 260
  S.MerchantBags()
  MONEY = MONEY + 260
  S.MerchantBags()
  S.MerchantClosed()
  S.Bags, GetItemInfo = savedBags, savedInfo
  local got = {}
  for _, l in ipairs(Lines()) do got[#got + 1] = l[2] .. ":" .. l[3] .. ":" .. l[4] .. ":" .. l[5] end
  expect_eq(table.concat(got, ","), "vsale:2589:20:13,vsale:2589:20:13")
end)

test("vendedor: dos compras en un solo aviso de bolsas reparten sus unidades en el diario de oro", function()
  Fresh()
  ES.GoldBook.Reset()
  FireEvent("PLAYER_ENTERING_WORLD")
  local bags = {}
  local savedBags = S.Bags
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  local saved = { GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo }
  GetMerchantNumItems = function() return 1 end
  GetMerchantItemID = function() return 13724 end
  GetMerchantItemInfo = function() return "Biscuit", nil, 5400, 5 end
  FireEvent("MERCHANT_SHOW")
  S.MerchantShow()
  local c = ES.db.goldBook.chars[ES:CharKey()]
  local from = #(c.moves or {}) + 1
  MONEY = MONEY - 10800 FireEvent("PLAYER_MONEY")
  MONEY = MONEY - 10800 FireEvent("PLAYER_MONEY")
  bags[13724] = 20
  S.MerchantBags()
  S.MerchantClosed()
  FireEvent("MERCHANT_CLOSED")
  S.Bags = savedBags
  GetMerchantNumItems, GetMerchantItemID, GetMerchantItemInfo = saved[1], saved[2], saved[3]
  expect_eq(c.moves[from].n, 10, "la primera, 10")
  expect_eq(c.moves[from + 1].n, 10, "la segunda, 10")
  expect_eq(c.moves[from].i, 13724, "con su objeto")
end)
test("la forma: tipos y cifras malas fuera; los días viejos se quedan; apagado no apunta", function()
  Fresh()
  expect(not S.Add(T0, "steal", 1, 1, 1), "tipo malo")
  expect(not S.Add(T0, "sale", -1, 1, 1), "objeto malo")
  expect(not S.Add(T0, "sale", 1, 0, 1), "sin unidades")
  local l = S.Add(T0 + 3600, "buy", 1, 2, 10, 99)
  expect_eq(l[1], T0, "una hora del futuro: ahora")
  expect_eq(l[6], 0, "comisión solo en ventas")
  S.Add(T0 - 200 * 86400, "sale", 1, 1, 1)
  S.Prune(T0)
  local _, c = Lines()
  local n = 0
  for _ in pairs(c.days) do n = n + 1 end
  expect_eq(n, 2, "el día de hace 200 días se queda")
  ES.db.noSalesLedger = true
  expect(not S.Add(T0, "sale", 1, 1, 1), "apagado")
  ES.db.noSalesLedger = nil
end)

test("Mi oro: las últimas ventas de todos los personajes, de la más nueva, netas de comisión", function()
  Fresh()
  ES.db.sales = { v = 1, chars = {
    ["A-Player-1-A"] = { name = "Ana", days = { ["2025-12-14"] = {
      { T0 - 500, "sale", 2589, 10, 100, 50 }, { T0 - 100, "buy", 2589, 1, 1, 0 } } } },
    ["B-Player-1-B"] = { name = "Bea", days = { ["2025-12-15"] = {
      { T0 - 50, "sale", 2770, 2, 300, 30 }, { T0 - 900, "sale", 2770, 1, 10, 0 } } } },
  } }
  local r = S.Recent(2)
  expect_eq(#r, 2, "solo las 2 últimas")
  expect_eq(r[1].name, "Bea", "la más nueva primero")
  expect_eq(r[1].net, 2 * 300 - 30, "neto")
  expect_eq(r[2].net, 10 * 100 - 50, "la segunda, de otro personaje")
  expect_eq(#S.Recent(), 3, "sin límite: las 3 ventas (la compra no)")
end)

-- (Services smart-earn-sales, Bruno 24-12: «en las inversiones teníamos que imputar las cosas manualmente») La compra
-- de la AH recogida del correo va sola a Inversiones si ya inviertes en ese objeto; si no, o con la opción apagada, no
test("compra de la AH del correo: sola a Inversiones si ya inviertes en ese objeto", function()
  Fresh()
  local savedInvest = ES.db.invest
  ES.db.invest = nil
  ES.db.noInvestAutoBuy = nil
  expect(ES.Invest:Add(2770, "buy", 5, 50), "la primera compra a mano")
  local buy = function(id, n, bid) return { subject = "Auction won", invoice = { "buyer", "x", bid, 0, n }, item = { id, n } } end
  Mailbox({ buy(2770, 10, 600), buy(2589, 20, 400) })
  S.OnTake(1)
  S.OnTake(2)
  local book = ES.Invest.Book()
  local moves = book[2770].moves
  expect_eq(#moves, 2, "la compra del correo no se apunta")
  expect_eq(moves[2].n, 10, "unidades")
  expect_eq(moves[2].unit, 60, "precio por unidad")
  expect(moves[2].auto, "sin marca de apuntada sola")
  expect(book[2589] == nil, "apunta lo que no está en tu cartera")
  expect_eq(ES.Invest.Compute(moves).units, 15, "unidades en la cartera")
  -- Opción apagada: nada
  ES.db.noInvestAutoBuy = true
  Mailbox({ buy(2770, 3, 300) })
  S.OnTake(1)
  expect_eq(#book[2770].moves, 2, "con la opción apagada se apunta")
  ES.db.noInvestAutoBuy = nil
  -- Una inversión cerrada (vendido todo) se reabre (Discord 30-12, invest-auto-buys)
  NOW = NOW + 60
  ES.Invest:Add(2770, "sell", 15, 100)
  expect(ES.Invest.Compute(book[2770].moves).closed, "hace falta cerrada")
  NOW = NOW + 60
  Mailbox({ buy(2770, 4, 400) })
  S.OnTake(1)
  local r = ES.Invest.Compute(book[2770].moves)
  expect(r.units == 4 and r.avg == 100, "cerrada: %d unidades a %s", r.units, tostring(r.avg))
  ES.db.invest = savedInvest
end)

-- (link-batch-invest, 25-12) Lo que compras para el lote en marcha es para fabricar: entraba solo en Inversiones si
-- ya tenías ese material en la cartera, y seguía ahí después de gastarlo
test("compras para el lote en marcha: no entran solas en Inversiones, solo lo de más", function()
  Fresh()
  local savedInvest, savedBatch = ES.db.invest, ES.charData.batch
  ES.db.invest, ES.db.noInvestAutoBuy = nil, nil
  expect(ES.Invest:Add(2770, "buy", 5, 50), "la primera compra a mano")
  expect(ES.Invest:Add(3371, "buy", 5, 20), "la primera compra a mano (vendedor)")
  local function Units(id) return ES.Invest.Compute(ES.Invest.Book()[id].moves).units end
  local function Bought(id, n, bid)
    Mailbox({ { subject = "Auction won", invoice = { "buyer", "x", bid, 0, n }, item = { id, n } } })
    S.OnTake(1)
  end
  local function Line(recipeID)
    return { recipeID = recipeID, itemID = 2840, qty = 1, crafts = 5, done = 0, made = {},
      buy = { { itemID = 2770, per = 1, source = "ah", unit = 60 }, { itemID = 3371, per = 1, source = "vendor", unit = 20 } } }
  end
  -- (dos líneas de 5: el lote pide 10 de cada)
  ES.charData.batch = { started = T0 - 3600, scanTime = T0, lines = { Line(2657), Line(2658) } }
  Bought(2770, 6, 360)
  expect_eq(Units(2770), 5, "tras 6 de las 10 del lote")
  Bought(2770, 7, 420)
  expect_eq(Units(2770), 8, "tras 7 más: solo las 3 que sobran")
  S.Add(T0, "vbuy", 3371, 10, 20)
  expect_eq(Units(3371), 5, "lo del lote comprado al vendedor")
  S.Add(T0, "vbuy", 3371, 2, 20)
  expect_eq(Units(3371), 7, "lo de más comprado al vendedor")
  -- Sin lote, como siempre
  ES.charData.batch = nil
  Bought(2770, 4, 240)
  expect_eq(Units(2770), 12, "sin lote")
  ES.db.invest, ES.charData.batch = savedInvest, savedBatch
end)

-- (Bruno 24-12, rendimiento): con más de MAX_CHAR_LINES líneas, a la suma los días más viejos enteros
-- (nunca recortados: la app subiría el día recortado encima del completo) y nunca los recientes
test("tope por personaje: días viejos enteros a la suma, nunca recortados ni recientes", function()
  Fresh()
  local savedMax = S.MAX_CHAR_LINES
  S.MAX_CHAR_LINES = 10
  local key = ES:CharKey()
  local function Day(n) return S.Day(T0 - n * 86400) end
  local function L(n) local t = {} for k = 1, n do t[k] = { T0, "vsale", 1, 1, 1, 0 } end return t end
  ES.db.sales = { v = 1, chars = { [key] = { name = "Bruno", days = {
    [Day(40)] = L(4), [Day(30)] = L(4), [Day(20)] = L(4), [Day(3)] = L(6), [Day(0)] = L(6),
  } } } }
  S.Prune(T0)
  while S.CompactStep(T0) do end
  local days = ES.db.sales.chars[key].days
  expect_eq(ES.db.sales.chars[key].old[Day(40)], "vsale,1,4,4,0,4", "el más viejo, sumado")
  expect_eq(days[Day(40)], nil, "el más viejo, fuera")
  expect_eq(days[Day(30)], nil, "y el siguiente")
  expect_eq(days[Day(20)], nil, "y el siguiente")
  expect_eq(#days[Day(3)], 6, "lo reciente se queda entero aunque pase del tope")
  expect_eq(#days[Day(0)], 6, "hoy, entero")
  S.MAX_CHAR_LINES = savedMax
end)

-- (Bruno 24-12: «el automatismo de Inversiones con el registro nuevo»): lo comprado al vendedor de
-- un objeto en el que ya inviertes entra solo; lo vendido al vendedor no (pide confirmar, como el correo)
test("vendedor: comprar algo en lo que ya inviertes entra solo en Inversiones", function()
  Fresh()
  local savedInvest = ES.db.invest
  ES.db.invest = nil
  ES.db.noInvestAutoBuy = nil
  expect(ES.Invest:Add(3371, "buy", 5, 20), "la primera compra a mano")
  local bags = { [3371] = 5 }
  local savedBags = S.Bags
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  MONEY = 10000
  S.MerchantShow()
  bags[3371] = 25
  MONEY = MONEY - 400
  S.MerchantBags()
  bags[2589] = 3 -- (algo en lo que no inviertes)
  MONEY = MONEY - 90
  S.MerchantBags()
  bags[3371] = 20
  MONEY = MONEY + 25 -- (vender: no se apunta solo)
  S.MerchantBags()
  S.MerchantClosed()
  S.Bags = savedBags
  local book = ES.Invest.Book()
  expect_eq(#book[3371].moves, 2, "la compra al vendedor, apuntada")
  expect_eq(book[3371].moves[2].n, 20, "sus unidades")
  expect_eq(book[3371].moves[2].unit, 20, "su precio")
  expect(book[3371].moves[2].auto, "marcada como sola")
  expect(book[2589] == nil, "lo que no está en la cartera, no")
  ES.db.invest = savedInvest
end)

-- (earn-real-sell-price, mejora 1, Bruno 24-12: «beneficio real») Al apuntar una fabricación en Inversiones, un
-- material de fuera que compraste en la AH propone lo que pagaste de verdad (media de 14 días), no el de hoy
test("Inversiones: un material comprado en la AH propone lo que pagaste, no el precio de hoy", function()
  Fresh()
  local id = 13463
  local savedVendor = ES.Data.VendorPrices and ES.Data.VendorPrices[id]
  if ES.Data.VendorPrices then ES.Data.VendorPrices[id] = nil end
  expect_eq(S.Paid(id), nil, "sin compras: nada")
  S.Add(T0 - 3600, "buy", id, 10, 300)
  S.Add(T0 - 1800, "buy", id, 30, 500)
  S.Add(T0 - 20 * 86400, "buy", id, 50, 9999) -- (de hace 20 días: no cuenta)
  S.Add(T0 - 600, "sale", id, 5, 2000, 0) -- (una venta no es lo que pagaste)
  expect_eq(S.Paid(id), 450, "media de lo pagado ((10x3s + 30x5s) / 40)")
  local price, src = ES.Invest.ProposedPrice(id)
  expect_eq(src, "paid", "de dónde sale")
  expect_eq(price, 450, "lo propuesto")
  ES.db.noSalesLedger = true
  local _, src2 = ES.Invest.ProposedPrice(id)
  expect(src2 ~= "paid", "sin libro de ventas: como antes")
  ES.db.noSalesLedger = nil
  if ES.Data.VendorPrices then ES.Data.VendorPrices[id] = savedVendor end
end)
-- (earn-real-sell-price, mejora 1: «lo ganado de verdad, con comisión y depósitos») Lo que caduca o retiras
-- pierde su depósito: se resta del realizado de su inversión; lo vendido no (el depósito vuelve con el cobro)
test("Inversiones: los depósitos de lo que caducó o retiraste se restan de lo ganado", function()
  Fresh()
  local id = 13463
  local savedBook, savedGold = ES.db.invest, ES.db.goldBook
  ES.db.invest = nil
  ES.Invest:Add(id, "buy", 20, 100)
  ES.Invest:Add(id, "sell", 10, 300, false, { cut = 150 })
  local before = ES.Invest:Item(id)
  expect_eq(before.deposits, 0, "sin anuncios: nada")
  ES.db.goldBook = { v = ES.GoldBook.VERSION, chars = { [ES:CharKey()] = { days = {}, moves = {
    { t = T0 + 10, d = -50, c = "ah", g = 1000, k = "post", i = id, n = 10 }, -- (5c por unidad)
    { t = T0 + 20, d = -30, c = "ah", g = 970, k = "post", i = id, n = 2 },
  } } } }
  NOW = T0 + 100
  S.Add(T0 + 50, "expire", id, 4, 0)
  S.Add(T0 + 60, "cancel", id, 2, 0)
  S.Add(T0 - 5000, "expire", id, 9, 0) -- (de antes de invertir: no cuenta)
  local item = ES.Invest:Item(id)
  local dep = math.floor(6 * 80 / 12 + 0.5)
  expect_eq(item.deposits, dep, "depósitos perdidos (6 u a la media de 80c / 12 u)")
  expect_eq(item.realized, before.realized - dep, "lo ganado, sin los depósitos")
  expect_eq(ES.Invest:Summary().totals.realized, before.realized - dep, "el total también")
  -- Cerrada: lo que caduca de ese objeto semanas después ya no es de esta inversión
  ES.Invest:Add(id, "sell", 10, 300, false, { cut = 150 })
  local closed = ES.Invest:Item(id)
  expect(closed.closed, "cerrada")
  NOW = T0 + 10 * 86400 + 100
  S.Add(T0 + 10 * 86400, "expire", id, 6, 0)
  expect_eq(ES.Invest:Item(id).deposits, dep, "lo de después de cerrar no cuenta")
  ES.db.invest, ES.db.goldBook = savedBook, savedGold
end)
-- Varios personajes: lo anunciado y lo pagado son de tu servidor; un alter de otro reino no cuenta
test("varios personajes: lo anunciado y lo pagado de un alter de otro servidor no cuentan", function()
  Fresh()
  local id = 13463
  S.Add(T0 - 600, "post", id, 3, 100)
  S.Add(T0 - 600, "buy", id, 10, 200)
  local root = S.Root()
  root.chars["Alter-Player-1-000000AA"] = { days = { [S.Day(T0)] = { { T0 - 300, "post", id, 5, 100 }, { T0 - 300, "buy", id, 10, 400 } } } }
  root.chars["Lejos-Player-77-000000BB"] = { days = { [S.Day(T0)] = { { T0 - 300, "post", id, 50, 100 }, { T0 - 300, "buy", id, 10, 9000 } } } }
  expect_eq(S.Listed(id), 8, "tuyo y del alter de tu servidor")
  expect_eq(S.Paid(id), 300, "media de tu servidor")
  expect(S.SameServer("Otro-Player-1-0000CC"), "mismo servidor")
  expect(not S.SameServer("Otro-Player-77-0000CC"), "otro servidor")
  -- Mismo servidor y otro bando (otra subasta): no cuenta
  root.chars["Horda-Player-1-000000DD"] = { realmKey = ES:RealmKey() .. "-otro-bando",
    days = { [S.Day(T0)] = { { T0 - 300, "post", id, 40, 100 } } } }
  root.chars["Alter-Player-1-000000AA"].realmKey = ES:RealmKey()
  expect_eq(S.Listed(id), 8, "lo del otro bando no cuenta")
end)
-- (revisión de la versión que solo recoge datos, 24-12) En el juego, al cargar el archivo aún no hay ES.db:
-- la poda de Install no hacía nada y el libro crecía sin tope. Se poda al entrar, una vez
test("los días viejos del libro de ventas se suman después de entrar al juego", function()
  Fresh()
  local old = S.Day(T0 - (S.KEEP_DAYS + 5) * 86400)
  local key = ES:CharKey()
  local savedHook = hooksecurefunc
  hooksecurefunc = hooksecurefunc or function() end
  S.hooked, S.prunedOnce = nil, nil
  S.Install() -- (como al cargar el archivo en el juego)
  hooksecurefunc = savedHook
  ES.db.sales = { v = 1, chars = { [key] = { name = "Bruno", days = { [old] = { { 1, "sale", 2589, 1, 10, 0 } } } } } }
  FireEvent("PLAYER_ENTERING_WORLD")
  local c = ES.db.sales.chars[key]
  expect(c.days[old], "al entrar no se toca (después, por pasos)")
  while ES.Archive.Step(NOW) do end
  expect_eq(c.days[old], nil, "el día viejo no se suma")
  expect_eq(c.old[old], "sale,2589,1,10,0,1", "su suma")
end)

-- (openspec gold-log-truth, Bruno 25-12) Los avisos del vendedor, al libro y al diario
-- (sin hooksecurefunc en la simulación, el marco de Sales no existe: se le llama a mano; bookFirst: el
-- diario se entera antes que el libro)
local ON = { MERCHANT_SHOW = "MerchantShow", MERCHANT_CLOSED = "MerchantClosed", PLAYER_MONEY = "MerchantBags", BAG_UPDATE_DELAYED = "MerchantBags" }
local function Vendor(event, bookFirst)
  if bookFirst then FireEvent(event) end
  S[ON[event]]()
  if not bookFirst then FireEvent(event) end
end
local function VendorDay(fn)
  Fresh()
  ES.db.goldBook = nil
  ES.GoldBook.Reset()
  MONEY = 100000
  FireEvent("PLAYER_ENTERING_WORLD")
  local bags, prices = {}, { [9242] = 2421, [2608] = 63, [8750] = 1863, [6300] = 443, [15281] = 26110 }
  local savedBags, savedInfo = S.Bags, GetItemInfo
  S.Bags = function() local c = {} for k, v in pairs(bags) do c[k] = v end return c end
  GetItemInfo = function(id) if prices[id] then return "x" .. id, nil, 1, 1, 1, "", "", 20, "", "", prices[id] end end
  fn(bags)
  S.Bags, GetItemInfo = savedBags, savedInfo
  local c = ES.db.goldBook.chars[ES:CharKey()]
  local got, ledger = {}, {}
  for _, m in ipairs(c.moves or {}) do got[#got + 1] = tostring(m.i) .. ":" .. m.d end
  for _, l in ipairs(Lines()) do ledger[#ledger + 1] = l[3] .. ":" .. l[5] end
  table.sort(got) table.sort(ledger)
  return table.concat(got, ","), table.concat(ledger, ","), c
end

test("vendedor: varios objetos en un mismo aviso, un movimiento por objeto (llegue antes el dinero o las bolsas)", function()
  local want = "2608:63,6300:443,8750:1863,9242:2421"
  for _, moneyFirst in ipairs({ true, false }) do
    local got, ledger, c = VendorDay(function(bags)
      for _, id in ipairs({ 9242, 2608, 8750, 6300 }) do bags[id] = 1 end
      Vendor("MERCHANT_SHOW")
      for id in pairs(bags) do bags[id] = nil end
      MONEY = MONEY + 4790
      if moneyFirst then Vendor("PLAYER_MONEY", true) Vendor("BAG_UPDATE_DELAYED")
      else Vendor("BAG_UPDATE_DELAYED") Vendor("PLAYER_MONEY") end
      Vendor("MERCHANT_CLOSED")
    end)
    local how = moneyFirst and " (dinero antes)" or " (bolsas antes)"
    expect_eq(got, want, "movimientos" .. how)
    expect_eq(ledger, want, "libro de ventas" .. how)
    expect_eq(c.moves[4].g, MONEY, "el oro encadena" .. how)
    expect_eq(c.days[S.Day(NOW)].inc.vendor, 4790, "el día" .. how)
  end
end)

test("vendedor: vender algo que acababas de quitarte se apunta aunque pase un rato", function()
  local got, ledger = VendorDay(function(bags)
    Vendor("MERCHANT_SHOW")
    bags[15281] = 1 -- (te lo quitas: entra en las bolsas sin dinero)
    Vendor("BAG_UPDATE_DELAYED")
    NOW = NOW + 20
    bags[15281] = nil
    MONEY = MONEY + 26110
    Vendor("PLAYER_MONEY")
    Vendor("BAG_UPDATE_DELAYED")
    Vendor("MERCHANT_CLOSED")
  end)
  expect_eq(ledger, "15281:26110", "libro de ventas")
  expect_eq(got, "15281:26110", "movimiento con su objeto")
end)

test("vendedor: el dinero que llega tarde sigue siendo de lo que salió de las bolsas", function()
  local _, ledger = VendorDay(function(bags)
    bags[15281] = 1
    Vendor("MERCHANT_SHOW")
    bags[15281] = nil
    Vendor("BAG_UPDATE_DELAYED")
    NOW = NOW + 5
    MONEY = MONEY + 26110
    Vendor("PLAYER_MONEY")
    Vendor("MERCHANT_CLOSED")
  end)
  expect_eq(ledger, "15281:26110", "libro de ventas")
end)

---------------------------------------------------------------------------
-- openspec gold-history-forever (Bruno 26-12: «que no se borre»)
---------------------------------------------------------------------------
test("lo sumado por día sigue contando en Tus ventas, en lo comprado y en los depósitos perdidos", function()
  Fresh()
  local key, mine = ES:CharKey(), ES.db.invest
  local days, moves = {}, {}
  local kinds = { "sale", "buy", "expire", "cancel", "post", "vsale", "vbuy" }
  for d = 0, 300 do
    local lines = {}
    for k = 1, 21 do
      local kind = kinds[1 + k % 7]
      lines[k] = { T0 - d * 86400, kind, 2589 + k % 3, 1 + k, 10 * k, kind == "sale" and k or 0 }
    end
    days[S.Day(T0 - d * 86400)] = lines
    moves[#moves + 1] = { t = T0 - (300 - d) * 86400, d = -(50 + d), c = "ah", g = 1000, k = "post", i = 2589, n = 5 }
  end
  ES.db.sales = { v = 1, chars = { [key] = { name = "Bruno", realmKey = ES:RealmKey(), days = days } } }
  ES.db.goldBook = { v = 1, chars = { [key] = { name = "Bruno", days = { [S.Day(T0)] = { gold = 1000 } }, moves = moves } } }
  local small = ES.SalesCard.SMALL
  ES.Invest.Book()[2589] = { moves = { { t = T0 - 300 * 86400, kind = "buy", n = 10, unit = 5 } } }
  local since = T0 - 280 * 86400
  local function Figures()
    ES.SalesCard.Clear()
    ES.SalesCard.SMALL = math.huge -- (de una vez)
    local b, out = ES.SalesCard.Stats(S.Day(T0), 280), {}
    for _, k in ipairs({ "sold", "sales", "back", "lost" }) do out[#out + 1] = b[k] end
    local net, bought, paid = 0, 0, 0
    for _, x in ipairs(b.items) do net = net + x.net end
    for _, x in ipairs(ES:GoldItems(S.Day(T0), 280)) do bought, paid = bought + x.bought, paid + x.paid end
    out[#out + 1] = table.concat({ net, bought, paid }, " ")
    expect(b.sold > 0 and b.lost > 0 and bought > 0, "sin nada que comparar")
    out[#out + 1] = "depósitos " .. ES.Invest.LostDeposits(2589, since)
    return table.concat(out, " ")
  end
  local before = Figures()
  while ES.Archive.Step(T0) do end
  expect_eq(days[S.Day(T0 - 200 * 86400)], nil, "lo viejo no se ha sumado")
  expect(days[S.Day(T0 - 100 * 86400)], "lo de hace 100 días ya no tiene sus líneas")
  expect_eq(Figures(), before, "las cifras cambian al sumar")
  expect(ES.Invest.LostDeposits(2589, since) > 0, "sin depósitos perdidos")
  ES.SalesCard.SMALL = small
  ES.SalesCard.Clear()
  ES.db.invest = mine
end)

test("lo que llega tarde a un día ya sumado, y la línea 2.001 del día, no se pierden", function()
  Fresh()
  local key, day = ES:CharKey(), S.Day(T0 - 20 * 86400)
  ES.db.sales = { v = 1, chars = { [key] = { name = "Bruno", days = {}, old = { [day] = "sale,2589,20,1000,50,1" } } } }
  local c = ES.db.sales.chars[key]
  expect(S.Add(T0 - 20 * 86400, "sale", 2589, 10, 60, 30), "la línea tardía")
  expect_eq(c.days[day], nil, "empieza otra vez un día ya subido entero")
  expect_eq(c.old[day], "sale,2589,30,1600,80,2", "se suma")
  local saved = S.MAX_DAY_LINES
  S.MAX_DAY_LINES = 3
  for _ = 1, 5 do expect(S.Add(T0, "vsale", 2589, 1, 7), "línea del día lleno") end
  S.MAX_DAY_LINES = saved
  expect_eq(#c.days[S.Day(T0)], 3, "líneas del día")
  expect_eq(c.old[S.Day(T0)], "vsale,2589,2,14,0,2", "las que pasan del tope, sumadas")
end)

test("tope de la cuenta: 60.000 líneas; con más, a la suma los días más viejos", function()
  Fresh()
  local saved = S.MAX_ALL_LINES
  S.MAX_ALL_LINES = 30
  local chars = {}
  for k = 1, 4 do
    local days = {}
    for d = 0, 4 do
      local l = {}
      for n = 1, 3 do l[n] = { T0, "vsale", 1, 1, 1, 0 } end
      days[S.Day(T0 - (d * 10 + k) * 86400)] = l
    end
    chars["P" .. k .. "-Player-1-" .. k] = { name = "P" .. k, days = days }
  end
  ES.db.sales = { v = 1, chars = chars }
  while S.CompactStep(T0) do end
  local lines, old = 0, 0
  for _, c in pairs(chars) do
    for _, l in pairs(c.days) do lines = lines + #l end
    for _, t in pairs(c.old or {}) do ES.Archive.Each(t, S.OLD_KEYS, function(f) old = old + f[6] end) end
  end
  S.MAX_ALL_LINES = saved
  expect_eq(lines, 30, "líneas que quedan")
  expect_eq(lines + old, 60, "ninguna se pierde")
end)

-- La limpieza de unas ventas estimadas de versiones muy viejas borraba el libro recién empezado de quien
-- estrena el addon (corría la primera vez que se miraba el historial de la subasta)
test("estrenar el addon: la limpieza del formato viejo no borra el libro de ventas", function()
  Fresh()
  S.Add(T0, "vsale", 2589, 5, 10)
  ES.db.historyCleaned = nil
  ES.History:Entries()
  local lines = Lines()
  expect_eq(#lines, 1, "líneas del libro")
  ES.db.historyCleaned, ES.db.sales = nil, { [2589] = 3 }
  ES.History:Entries()
  expect_eq(ES.db.sales, nil, "lo estimado de antes sí se borra")
end)

-- GitHub #27, el mismo error al apuntar lo que anuncias: PostItem recibe el precio de CADA objeto
test("anunciar varios objetos iguales: se apunta el precio de cada uno, sin dividirlo", function()
  local Sales = ES.Sales
  local saved = { hooksecurefunc, C_AuctionHouse, Sales.hooked, Sales.Add, Sales.Enabled, C_Item, CreateFrame }
  local hooks, got = {}, {}
  hooksecurefunc = function(t, name, f) if type(t) == "table" then hooks[name] = f end end
  C_AuctionHouse = { PostItem = function() end, PostCommodity = function() end }
  C_Item = setmetatable({ GetItemID = function() return 2318 end }, { __index = saved[6] })
  CreateFrame = nil
  Sales.hooked, Sales.Enabled = nil, function() return true end
  Sales.Add = function(_, kind, itemID, n, unit) got[#got + 1] = { kind, itemID, n, unit } end
  local ok, err = pcall(function()
    Sales.Install()
    hooks.PostItem({}, 3, 8, nil, 131100)
    hooks.PostItem({}, 3, 2, 90000, nil) -- (solo puja)
    hooks.PostCommodity({}, 3, 20, 150)
  end)
  hooksecurefunc, C_AuctionHouse, Sales.hooked, Sales.Add, Sales.Enabled, C_Item, CreateFrame = unpack(saved, 1, 7)
  if not ok then error(err, 0) end
  for i, want in ipairs({ { 8, 131100 }, { 2, 90000 }, { 20, 150 } }) do
    expect_eq(got[i] and got[i][3], want[1], "anuncio " .. i .. ": unidades")
    expect_eq(got[i] and got[i][4], want[2], "anuncio " .. i .. ": precio de cada una")
  end
end)

-- (gold-details, 27-12: a Bruno le salieron dobles una venta de 28g y una compra de 45 telas)
test("correo: cada uno una vez aunque se cobre dos veces, y una compra en varios correos es una sola", function()
  Fresh()
  local id = ES.Ledger.ItemIDByName("Linen Cloth")
  local function Sale() return { subject = "Sold", money = 950, days = 29, invoice = { "seller", "Linen Cloth", 1000, 50, 20 } } end
  -- Cobrada dos veces, y entre medias el servidor borra otro correo
  Mailbox({ Sale(), { subject = "Hola" }, { subject = "Hola" } })
  S.OnTake(1)
  table.remove(MAILS)
  S.OnTake(1)
  expect_eq(#Lines(), 1, "una venta")
  -- Dos ventas iguales de verdad: las dos
  Fresh()
  Mailbox({ Sale(), Sale(), { subject = "Hola" }, { subject = "x" } })
  S.OnTake(1)
  table.remove(MAILS, 1)
  S.OnTake(1)
  S.OnTake(1)
  expect_eq(#Lines(), 2, "dos ventas iguales")
  -- 45 telas de una compra en tres correos con la factura entera, el primero un segundo antes
  Fresh()
  local function Buy(n, days) return { subject = "Won", days = days, invoice = { "buyer", "Linen Cloth", 18855, 0, 45 }, item = { 2589, n } } end
  Mailbox({ Buy(20, 29.9), Buy(20, 29.9), Buy(5, 29.9 - 1 / 86400) })
  for i = 3, 1, -1 do S.OnTake(i) table.remove(MAILS, i) end
  local l = Lines()
  expect(#l == 1 and l[1][4] == 45 and l[1][5] == 419, "una compra de 45: %d líneas", #l)
  -- Dos compras iguales de una unidad: las dos
  Fresh()
  local function One() return { subject = "Won", days = 29.9, invoice = { "buyer", "Linen Cloth", 500, 0, 1 }, item = { 2589, 1 } } end
  Mailbox({ One(), One() })
  S.OnTake(2) table.remove(MAILS, 2)
  S.OnTake(1)
  expect_eq(#Lines(), 2, "dos compras iguales")
  expect(id, "la tela")
end)

test("lo doble de antes se quita una vez, solo si tu oro lo demuestra, y nunca una venta de verdad", function()
  Fresh()
  local key, day = ES:CharKey(), S.Day(T0)
  local savedBook = ES.db.goldBook
  -- lines: { hora, tipo, objeto, unidades, precio, comisión }; moves: { hora, cobre }
  local function Try(lines, moves)
    ES.db.sales = { v = 1, chars = { [key] = { days = { [day] = lines } } } }
    local list = { { t = T0 - 9000, d = 1, c = "loot", g = 1 } }
    for _, m in ipairs(moves) do list[#list + 1] = { t = m[1], d = m[2], c = "ah", g = 1 } end
    ES.db.goldBook = { v = 1, chars = { [key] = { name = "Ana", moves = list, days = { [day] = { gold = 1 } } } } }
    local before = #lines
    local n = S.FixDoubles()
    local c = ES.db.sales.chars[key]
    expect_eq(#lines + #(c.doubled or {}), before, "lo quitado no se pierde: queda aparte")
    expect_eq(S.FixDoubles(), 0, "solo una vez")
    return n
  end
  local function Sale(t) return { t or T0, "sale", 10, 1, 1000, 50 } end
  local function Buy(t) return { t or T0, "buy", 11, 45, 419, 0 } end
  local PAY = -45 * 419
  local function Post() return { T0, "post", 12, 1, 5, 0 } end
  expect_eq(Try({ Sale(), Sale(), Buy(), Buy(), Post(), Post() }, { { T0 - 500, PAY }, { T0 + 1, 970 } }), 2, "sobran una venta y una compra")
  -- De verdad: nada se toca
  expect_eq(Try({ Sale(), Sale() }, { { T0 + 60, 970 }, { T0 + 9000, 1940 } }), 0, "vendidas a la vez y cobradas más tarde, con otro cobro parecido al lado")
  expect_eq(Try({ Sale(), Sale() }, { { T0, 970 }, { T0 + 1, 970 } }), 0, "dos ventas iguales")
  expect_eq(Try({ Sale(), Sale() }, { { T0, 1940 } }), 0, "cobradas de una vez")
  expect_eq(Try({ Sale(), Sale(), Sale() }, { { T0, 970 }, { T0, 1940 } }), 0, "tres, dos de una vez")
  expect_eq(Try({ Sale(), Sale() }, {}), 0, "sin el cobro apuntado no se sabe")
  expect_eq(Try({ Sale(), Sale() }, { { T0 + 5000, 970 } }), 0, "un cobro de otro rato no dice nada")
  expect_eq(Try({ Sale(), Sale(), Sale(T0 + 1) }, { { T0, 970 }, { T0 + 1, 970 } }), 0, "otra igual un segundo después: no se sabe cuál sobra")
  expect_eq(Try({ Buy(), Buy() }, { { T0 - 500, PAY }, { T0 - 400, PAY } }), 0, "dos compras iguales")
  expect_eq(Try({ Buy(), Buy() }, { { T0 - 500, 2 * PAY } }), 0, "pagadas de una vez")
  expect_eq(Try({ Buy(), Buy() }, {}), 0, "sin el pago apuntado")
  -- (una puja de hace 2 h y una compra de ahora, recogidas juntas)
  expect_eq(Try({ Buy(), Buy() }, { { T0 - 8000, PAY }, { T0 - 10, PAY } }), 0, "pagadas en días u horas distintas")
  -- Lo que falte de oro por otra cosa no se lo lleva una pareja de verdad
  expect_eq(Try({ { T0 - 3000, "sale", 13, 1, 90000, 0 }, Sale(), Sale() }, { { T0, 970 }, { T0 + 1, 970 } }), 0, "un cobro sin apuntar de otra venta")
  ES.db.goldBook, ES.db.sales = savedBook, nil
end)

test("lo doble de antes: quien vende mucho no nota la limpieza al entrar", function()
  Fresh()
  local savedBook, key = ES.db.goldBook, ES:CharKey()
  local days, moves = {}, {}
  for d = 20, 0, -1 do -- (3 s por tanda de 5 ventas iguales; 300 al día y otras tantas compras)
    local lines = {}
    for k = 1, 60 do
      local t = T0 - d * 86400 + k * 30
      for n = 1, 5 do
        lines[#lines + 1] = { t, "sale", 10, 1, 1000, 50 }
        lines[#lines + 1] = { t, "buy", 11, 1, 700, 0 }
        moves[#moves + 1] = { t = t, d = 970, c = "ah", g = 1 }
        moves[#moves + 1] = { t = t, d = -700, c = "ah", g = 1 }
      end
    end
    days[S.Day(T0 - d * 86400)] = lines
  end
  ES.db.sales = { v = 1, chars = { [key] = { days = days } } }
  ES.db.goldBook = { v = 1, chars = { [key] = { name = "Ana", moves = moves, days = {} } } }
  local ticks = 0
  debug.sethook(function() ticks = ticks + 1 end, "", 1000)
  local ok, n = pcall(S.FixDoubles)
  debug.sethook()
  expect(ok, "%s", tostring(n))
  expect_eq(n, 0, "todas son de verdad")
  note("%d líneas: %.1f millones", 21 * 600, ticks / 1000)
  expect(ticks / 1000 < 15, "%.1f millones de instrucciones al entrar", ticks / 1000)
  ES.db.goldBook, ES.db.sales = savedBook, nil
end)

test("anuncio: el más barato que había, aparte de las líneas", function()
  Fresh()
  local E, scan, item = ES.Earn, ES.CurrentScan, C_Item and C_Item.GetItemID
  local live = E.LiveFresh
  C_Item = C_Item or {}
  C_Item.GetItemID = function(loc) return loc.id end
  ES.CurrentScan = function() return { time = T0 - 100, items = { [2589] = { minUnit = 60 } } } end
  E.LiveFresh = function() return 58 end
  S.OnPost({ id = 2589 }, 20, 55)
  E.LiveFresh = function() return false end
  S.OnPost({ id = 2589 }, 20, 55)
  E.LiveFresh = function() return nil end
  S.OnPost({ id = 2589 }, 20, 55)
  S.OnPost({ id = 2590 }, 1, 55)
  E.LiveFresh, ES.CurrentScan, C_Item.GetItemID = live, scan, item
  local lines, c = Lines()
  for _, l in ipairs(lines) do expect_eq(#l, 6, "la app lee 6 campos justos") end
  local low = c.low[S.Day(T0)]
  expect(#low == 3 and low[1][3] == 58 and low[1][4] == T0, "mirado al anunciar")
  expect(low[2][3] == 0 and low[3][3] == 60 and low[3][4] == T0 - 100, "nadie más, y el del escaneo con su hora")
  NOW = T0 + (S.KEEP_DAYS + 2) * 86400
  S.CompactStep(NOW)
  expect_eq(c.low, nil, "dura lo que sus líneas")
  Fresh()
end)

-- (Discord 30-12, invest-auto-buys) Con el lote empezado, sus materiales no entraban en Inversiones aunque ya estuviera
-- todo fabricado: contaba todas las fabricaciones, no las que faltan
test("compras con el lote a medias: solo se queda lo que falta por fabricar", function()
  Fresh()
  local savedInvest, savedBatch = ES.db.invest, ES.charData.batch
  local line
  local function Batch(done)
    ES.db.invest, ES.db.noInvestAutoBuy = nil, nil
    ES.Invest:Add(2770, "buy", 1, 50)
    line = { recipeID = 2657, itemID = 2840, qty = 1, crafts = 10, done = done, made = {},
      buy = { { itemID = 2770, per = 1, source = "ah", unit = 60 } } }
    ES.charData.batch = { started = T0 - 3600, scanTime = T0, lines = { line } }
  end
  local function Bought(n)
    NOW = NOW + 60
    Mailbox({ { subject = "Won", invoice = { "buyer", "x", 60 * n, 0, n }, item = { 2770, n } } })
    S.OnTake(1)
    return ES.Invest.Compute(ES.Invest.Book()[2770].moves).units - 1
  end
  local ok, err = pcall(function()
    Batch(10)
    expect_eq(Bought(8), 8, "todo fabricado: a Inversiones")
    Batch(6) -- (6 hechas con lo que ya llevabas: faltan 4)
    expect_eq(Bought(7), 3, "a medias: solo lo de más")
    expect_eq(Bought(2), 5, "lo que faltaba ya está comprado")
    Batch(0)
    expect_eq(Bought(10), 0, "sin empezar: todo para el lote")
    line.done = 5 -- (gastadas 5 de las 10 compradas: quedan 5 para las 5 que faltan)
    expect_eq(Bought(3), 3, "tras fabricar la mitad con lo comprado")
  end)
  ES.db.invest, ES.charData.batch = savedInvest, savedBatch
  if not ok then error(err, 0) end
end)

test("lo que se apunta solo en Inversiones se dice en el chat, una línea por objeto", function()
  Fresh()
  local savedInvest, savedPrint, said = ES.db.invest, ES.Print, {}
  ES.db.invest, ES.db.noInvestAutoBuy = nil, nil
  RunTimers(ES.Invest.SAY_WAIT + 0.1) -- (lo de las pruebas de antes)
  ES.Print = function(_, text) said[#said + 1] = text end
  local ok, err = pcall(function()
    ES.Invest:Add(2770, "buy", 1, 50)
    local function Won(id, n, bid) return { subject = "Won", days = 29.9, invoice = { "buyer", "x", bid, 0, n }, item = { id, n } } end
    Mailbox({ Won(2770, 10, 500), Won(2770, 5, 300), Won(2589, 20, 400) })
    for i = 1, 3 do S.OnTake(i) end
    expect_eq(#said, 0, "líneas antes de acabar de recoger")
    RunTimers(ES.Invest.SAY_WAIT + 0.1)
    expect_eq(#said, 1, "una línea, y nada de lo que no está en la cartera")
    expect(said[1]:find("15 x", 1, true) and said[1]:find(ES.Money(800), 1, true), "suma mal: %s", tostring(said[1]))
    RunTimers(ES.Invest.SAY_WAIT + 0.1)
    expect_eq(#said, 1, "se repite")
  end)
  ES.db.invest, ES.Print = savedInvest, savedPrint
  if not ok then error(err, 0) end
end)
