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
  GetInboxItem = function(i)
    local it = MAILS[i] and MAILS[i].item
    if not it then return nil end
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
test("la forma: tipos y cifras malas fuera; días viejos se podan; apagado no apunta", function()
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
  expect_eq(n, 1, "el día de hace 200 días se poda")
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

-- (Bruno 24-12, rendimiento): con más de MAX_CHAR_LINES líneas, fuera los días más viejos enteros
-- (nunca recortados: la app subiría el día recortado encima del completo) y nunca los recientes
test("tope por personaje: fuera días viejos enteros, nunca recortados ni recientes", function()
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
  local days = ES.db.sales.chars[key].days
  expect_eq(days[Day(40)], nil, "el más viejo, fuera")
  expect_eq(days[Day(30)], nil, "y el siguiente")
  expect_eq(days[Day(20)], nil, "y el siguiente")
  expect_eq(#days[Day(3)], 6, "lo reciente se queda entero aunque pase del tope")
  expect_eq(#days[Day(0)], 6, "hoy, entero")
  S.MAX_CHAR_LINES = savedMax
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
test("la poda del libro de ventas corre al entrar al juego, no solo al cargar", function()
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
  expect(not (c and c.days[old]), "el día viejo sigue tras entrar")
  -- (una vez por sesión)
  ES.db.sales.chars[key] = { name = "Bruno", days = { [old] = { { 1, "sale", 2589, 1, 10, 0 } } } }
  FireEvent("PLAYER_ENTERING_WORLD")
  expect(ES.db.sales.chars[key].days[old], "otra poda en la misma sesión")
end)