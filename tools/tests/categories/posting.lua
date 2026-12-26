-- Publicar en la AH (openspec one-post-flow): los cuatro sitios que publican (la ventana de vender,
-- el Inventario, las ventas de la ruta y el paso «Anunciar» del lote) hacen lo mismo con el mismo
-- precio. Cada caso se prueba en los cuatro pulsando su fila de verdad.
-- Bruno 26-12: «si el precio ha cambiado no se vende automáticamente y te sale este mensaje
-- superpuesto»; «si ya es el más barato, que se venda solo con un clic»; «nunca que se venda a un
-- precio muy caro o muy barato»

local G = 10000
local P = 100 * G -- lo que vale el objeto y lo que enseña la fila
local LEATHER, KIT_RECIPE = 2318, 2152

-- Prepara cada sitio: devuelve el objeto que vende y una función que da { click, shown, notice }
local PLACES = {}
function PLACES.panel(w)
  local id = LEATHER
  w.entries[1] = { itemID = id }
  return id, function()
    ES.AuctionSell:Refresh()
    local panel = CraftersJournalAuctionSellPanel
    panel.IsMouseOver = function() return false end
    return function()
      for _, r in ipairs(panel.rows) do if r._shown ~= false and r.entry and r.entry.itemID == id then return r end end
    end
  end
end
function PLACES.inventory(w)
  local id = LEATHER
  w.entries[1] = { itemID = id }
  return id, function()
    if w.opened then ES:RenderInventory() else OpenPage("inventory") w.opened = true end
    return function()
      for _, r in ipairs(ES.inventoryPage.rows) do if r._shown ~= false and r.item == id and r.onClick then return r end end
    end
  end
end
function PLACES.route(w)
  local page, plan = StartRoute("Tailoring", 1, 150)
  local id = plan.destinations[1].itemID
  w.entries[1] = { itemID = id }
  return id, function()
    if w.opened then ES:RenderPlan(page) else ES:SelectProfessionView(page, "profit") w.opened = true end
    return function()
      for _, r in ipairs(page.rows) do if r._shown ~= false and r.item == id and r.onClick then return r end end
    end
  end
end
function PLACES.batch(w)
  KNOWN_SPELLS[KIT_RECIPE] = true
  local id = ES.Data.Leatherworking.recipes[KIT_RECIPE].out[1]
  ES.charData.batch = { started = NOW, scanTime = NOW, lines = { { recipeID = KIT_RECIPE, profKey = "Leatherworking", itemID = id,
    qty = 1, crafts = 1, done = 1, sellWhere = "ah", price = P, have0 = 0, made = {},
    buy = { { itemID = LEATHER, per = 1, source = "ah", unit = 25 } } } } }
  BAGS[LEATHER] = 0
  return id, function()
    ES.Assistant.Update()
    return function() return ES.Assistant.Frame().banner end
  end
end
local ORDER = { "panel", "inventory", "route", "batch" }

-- fn(w): w.id, w.place, w.click(), w.kind(), w.text() (lo que se lee en la fila), w.price() (lo que
-- enseña la fila), w.answer(precio) (contesta la AH), w.posted, w.searches, w.busy, w.fresh(precio)
local function Stage(place, fn)
  local Sell, Earn, L, M = ES.AuctionSell, ES.Earn, ES.Ledger, ES.Market
  local real = { throttle = C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady }
  local w = { place = place, posted = {}, searches = {}, entries = {}, busy = false, usual = P, scan = P, n = 1 }
  local id, open = PLACES[place](w)
  w.id = id
  BAGS[id] = w.n
  local waiting = {} -- itemID -> los que esperan la respuesta
  local last
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, item, cb)
    w.searches[#w.searches + 1] = item
    waiting[item] = waiting[item] or {}
    table.insert(waiting[item], cb)
    last = item
  end
  ES.LiveSearching = function(_, item) return waiting[item] ~= nil end
  L.PostOnAH = function(_, item, n, unit, hours)
    w.posted[#w.posted + 1] = { id = item, n = n, unit = unit, hours = hours }
    L.pendingPost = { itemID = item }
    return n
  end
  ES.Print = function() end
  C_AuctionHouse = C_AuctionHouse or {}
  C_AuctionHouse.IsThrottledMessageSystemReady = function() return not w.busy end
  local scan = { time = time(), items = setmetatable({}, { __index = function(_, k)
    if k == id and w.scan then return { minUnit = w.scan, listings = 5, quantity = 5, ladder = { w.scan, 5 } } end
  end }) }
  ES.CurrentScan = function() return scan end
  M.ReferencePrice = function(_, item) if item == id then return w.usual end end
  M.UsualPrice = function(_, item) if item == id then return w.usual end end
  M.AuctionatorPrice = function() end
  M.AddToTooltip = function() end
  ES.Inventory.List = function()
    local out = {}
    for _, e in ipairs(w.entries) do
      if (BAGS[e.itemID] or 0) > 0 then
        local unit = w.unit or P
        local live = Earn.LiveLast(e.itemID)
        local price = live and Sell.LivePrice(unit, live) or unit
        if w.unit == false then price = nil end
        out[#out + 1] = { itemID = e.itemID, count = BAGS[e.itemID], keep = 0, sellN = BAGS[e.itemID], ahN = BAGS[e.itemID], vendorN = 0,
          ahUnit = price or 1, listPrice = price, hours = 24, verdict = "good", value = P, depositUnit = 0 }
      end
    end
    return out
  end
  ES.ahOpen = true
  Earn.ClearLive()
  Sell.ResetAutoCheck()
  Sell.closed = nil
  if place == "panel" then AuctionFrame:Show() end
  local Row = open()
  waiting, w.searches = {}, {}
  Sell.ResetAutoCheck()
  Earn.ClearLive()
  NOW = NOW + 10
  function w.row() return Row() end
  function w.repaint() open() end
  function w.click()
    local r = expect(Row(), "%s: no hay fila que pulsar", place)
    r:GetScript("OnClick")(r, "LeftButton")
  end
  function w.kind() return (Sell.Notice(place, id)) end
  -- Lo que se ve: el aviso sobre la fila, o el texto del banner
  function w.text()
    local r = Row()
    if not r then return "" end
    if place == "batch" then return r.notice and tostring(r.sub:GetText()) or "" end
    if not (r.notice and r.notice.cover._shown) then return "" end
    return tostring(r.notice.text:GetText()) .. " " .. tostring(r.notice.why:GetText())
  end
  function w.answer(price, item)
    item = item or last
    local q = expect(waiting[item], "%s: no hay ninguna búsqueda en marcha", place)
    waiting[item] = nil
    for _, cb in ipairs(q) do cb(price) end
  end
  function w.waiting() return waiting[last] ~= nil end
  function w.fresh(price) Earn.SetLive(id, price) open() NOW = NOW + 5 w.posted = {} end
  function w.offers(price, why)
    expect_eq(w.kind(), "offer", place .. ": lo que enseña la fila")
    local text = w.text()
    expect(text:find(ES.MoneyExact(price), 1, true), "%s: el aviso no dice %s: «%s»", place, ES.MoneyExact(price), text)
    if why then expect(text:find(ES.L[why], 1, true), "%s: el aviso no dice «%s»: «%s»", place, why, text) end
  end
  fn(w, Sell)
  if real.throttle then C_AuctionHouse.IsThrottledMessageSystemReady = real.throttle end
end

-- Una prueba por sitio (cada una, con el addon recién cargado)
local function everywhere(name, fn)
  for _, place in ipairs(ORDER) do
    test(name .. " (" .. place .. ")", function() Stage(place, fn) end, { state = "scan" })
  end
end

everywhere("precio comprobado, el de la fila y normal: un clic publica, y justo a ese precio", function(w, Sell)
  for i, mode in ipairs({ "match", "undercut" }) do
    Sell.SetPriceMode(mode)
    ES.Ledger.pendingPost = nil
    -- (1 cobre menos: es lo que enseña la fila)
    w.fresh(P - 40000)
    local want = P - 40000 - (i - 1)
    NOW = NOW + 5
    w.click()
    expect_eq(#w.posted, 1, w.place .. ", " .. mode .. ": anuncios con un clic")
    expect_eq(w.posted[1] and w.posted[1].unit, want, w.place .. ", " .. mode .. ": precio")
    expect_eq(w.posted[1] and w.posted[1].id, w.id, "objeto")
    w.click()
    expect_eq(#w.posted, 1, w.place .. ": un doble clic publica dos veces")
  end
  Sell.SetPriceMode("match")
  expect_eq(#w.searches, 0, "búsquedas")
end)

everywhere("sin comprobar: «comprobando», el precio, y el segundo clic publica a ese precio", function(w)
  w.click()
  expect_eq(w.kind(), "checking", "al pulsar")
  expect(w.text():find(ES.L["comprobando…"], 1, true), "no se ve «comprobando…»: %s", w.text())
  w.click()
  expect_eq(#w.searches, 1, "búsquedas")
  w.answer(P)
  expect_eq(#w.posted, 0, "publica sin tu clic (el juego lo bloquea)")
  w.offers(P)
  w.click() -- (el segundo clic de un doble clic, justo cuando llega el precio)
  expect_eq(#w.posted, 0, "un doble clic lo acepta")
  NOW = NOW + 1
  w.click()
  expect_eq(w.posted[1] and w.posted[1].unit, P, "precio publicado")
  expect_eq(w.kind(), "posting", "publicando")
end)

for _, c in ipairs({
  { "muy barato", 20 * G, "muy barato" }, { "muy caro", 400 * G, "muy caro" },
  { "ha bajado", 90 * G, "ha bajado" }, { "ha subido", 120 * G, "ha subido" },
}) do
  everywhere("precio de ahora " .. c[1] .. ": lo dice y no publica sin otro clic", function(w, Sell)
    w.click()
    w.answer(c[2])
    w.offers(c[2], c[3])
    NOW = NOW + 0.5 -- (con motivo, más margen contra el doble clic)
    w.click()
    expect_eq(#w.posted, 0, "un clic seguido lo acepta")
    -- Sin pulsar, se va solo
    RunTimers(Sell.OFFER_KEEP + 1)
    expect_eq(w.kind(), nil, "el aviso se queda")
    expect_eq(w.text(), "", "el aviso se sigue viendo")
    expect_eq(#w.posted, 0, "publica solo")
    -- Y con el otro clic, a lo que decía. Barato o caro, avisa aunque la fila ya enseñe ese precio
    w.fresh(c[2])
    w.click()
    if w.kind() == "offer" then
      w.offers(c[2], c[3])
      NOW = NOW + 1
      w.click()
    else
      expect(c[1] ~= "muy barato" and c[1] ~= "muy caro", "%s con un solo clic", c[1])
    end
    expect_eq(w.posted[1] and w.posted[1].unit, c[2], "precio publicado")
  end)
end

everywhere("sin respuesta de la AH o sin nadie más que lo venda: sin comparar, no publica con un clic", function(w)
  for _, live in ipairs({ "nil", false }) do
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    ES.Ledger.pendingPost, w.posted = nil, {}
    w.repaint()
    if not w.waiting() then w.click() else w.answer(nil) ES.AuctionSell.ResetAutoCheck() NOW = NOW + 5 w.repaint() w.click() end
    if live == "nil" then w.answer(nil) else w.answer(false) end
    w.offers(P, "sin comparar")
    expect_eq(#w.posted, 0, "publica sin comparar")
    NOW = NOW + 1
    w.click()
    expect_eq(w.posted[1] and w.posted[1].unit, P, "precio publicado")
  end
end)

everywhere("la AH ocupada: el clic no se pierde ni publica, y si no se libera, sin comparar", function(w, Sell)
  w.busy = true
  w.click()
  expect_eq(w.kind(), "checking", "ocupada")
  RunTimers(1)
  expect_eq(#w.searches, 0, "busca con la AH ocupada (se tiraría en silencio)")
  w.busy = false
  RunTimers(1)
  expect_eq(#w.searches, 1, "libre otra vez, no busca")
  w.answer(P)
  w.offers(P)
  -- Ocupada justo al aceptar: espera, y no publica
  NOW = NOW + 1
  w.busy = true
  w.click()
  expect_eq(#w.posted, 0, "publica con la AH ocupada")
  expect(w.text():find(ES.L["espera…"], 1, true), "no dice que espere: %s", w.text())
  w.busy = false
  Sell:PaintStates()
  w.offers(P)
  w.click()
  expect_eq(#w.posted, 1, "libre, el clic siguiente")
  -- Nunca se libera
  ES.Ledger.pendingPost, w.posted = nil, {}
  ES.Earn.ClearLive()
  w.busy = true
  w.click()
  RunTimers(Sell.CHECK_MAX + 1)
  w.offers(P, "sin comparar")
  NOW = NOW + 1
  w.click()
  expect_eq(#w.posted, 0, "publica con la AH ocupada")
end)

everywhere("el precio cambia entre el aviso y el clic, o caduca: no publica al de antes", function(w)
  w.click()
  w.answer(P)
  NOW = NOW + 1
  ES.Earn.SetLive(w.id, 90 * G)
  w.click()
  expect_eq(#w.posted, 0, "publica al precio de antes")
  w.offers(90 * G, "ha bajado")
  NOW = NOW + ES.Earn.LIVE_FRESH + 1
  w.click()
  expect_eq(#w.posted, 0, "publica con un precio de hace medio minuto")
  expect_eq(w.kind(), "checking", "caducado")
end)

everywhere("ya no llevas el objeto, o llevas menos: no publica", function(w)
  w.click()
  w.answer(P)
  NOW = NOW + 1
  local row = w.row()
  BAGS[w.id] = 0
  row:GetScript("OnClick")(row, "LeftButton")
  expect_eq(#w.posted, 0, "publica lo que ya no llevas")
  expect_eq(w.kind(), nil, "el aviso sigue")
end)

everywhere("cerrar la AH a medias: no queda nada y no publica", function(w)
  w.click()
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  ES.ahOpen = nil
  if w.waiting() then w.answer(P) end
  RunTimers(30)
  expect_eq(#w.posted, 0, "publica")
  expect_eq(w.kind(), nil, "queda un aviso")
  local before = #w.searches
  expect_eq(ES.AuctionSell.Post(w.id, 1, P, 24, nil, nil, w.place), nil, "con la AH cerrada")
  expect_eq(#w.posted, 0, "publica con la AH cerrada")
  expect_eq(#w.searches, before, "busca con la AH cerrada")
end)

everywhere("sin precio que valga, nunca publica", function(w, Sell)
  for _, unit in ipairs({ 0, -5, 0 / 0, math.huge, "x" }) do
    ES.Earn.ClearLive()
    Sell.ResetAutoCheck()
    Sell.Post(w.id, 1, unit, 24, nil, nil, w.place)
    if w.waiting() then w.answer(nil) end
    NOW = NOW + 2
    Sell.Post(w.id, 1, unit, 24, nil, nil, w.place)
    if w.waiting() then w.answer(nil) end
    expect_eq(#w.posted, 0, "publica a " .. tostring(unit))
  end
  Sell.Post(w.id, 1, nil, 24, nil, nil, w.place)
  if w.waiting() then w.answer(0) end
  NOW = NOW + 2
  Sell.Post(w.id, 1, nil, 24, nil, nil, w.place)
  expect_eq(#w.posted, 0, "publica sin precio")
end)

everywhere("dos filas seguidas: el aviso pasa a la última y solo publica la que aceptas", function(w, Sell)
  w.click()
  local other = 2592
  BAGS[other] = 5
  expect_eq(Sell.Post(other, 5, 2 * G, 24, nil, nil, "other"), "search", "la segunda")
  expect_eq(w.kind(), nil, "la primera se queda con su aviso")
  expect_eq(w.text(), "", "la primera sigue tapada")
  w.answer(P, w.id) -- (contesta la primera: no cambia nada en la segunda)
  expect_eq((Sell.Notice("other", other)), "checking", "la segunda")
  RunTimers(1)
  w.answer(2 * G, other)
  expect_eq((Sell.Notice("other", other)), "offer", "la segunda, comprobada")
  NOW = NOW + 1
  Sell.Post(other, 5, 2 * G, 24, nil, nil, "other")
  expect_eq(#w.posted, 1, "anuncios")
  expect_eq(w.posted[1] and w.posted[1].id, other, "objeto publicado")
end)

everywhere("escaneando la AH, el clic no publica ni busca", function(w)
  local had = ES.Ledger.PostPriceState
  ES.Ledger.PostPriceState = function() return "scanning", 40 end
  w.click()
  ES.Ledger.PostPriceState = had
  expect_eq(#w.posted + #w.searches, 0, "publica o busca")
  expect_eq(w.kind(), nil, "aviso")
end)

everywhere("lo que avisa al anunciar todas pese a las alertas sale en el chat al publicar, no antes", function(w, Sell)
  local said = {}
  ES.Print = function(_, t) said[#said + 1] = t end
  Sell.Post(w.id, 1, P, 24, nil, "ojo", w.place)
  w.answer(P)
  expect_eq(#said, 0, "líneas de chat antes de publicar")
  NOW = NOW + 1
  Sell.Post(w.id, 1, P, 24, nil, "ojo", w.place)
  expect_eq(table.concat(said, "|"), "ojo", "al publicar")
end)

everywhere("la AH no contesta al anuncio o lo rechaza: el «anunciando…» se quita", function(w)
  for _, answer in ipairs({ "nil", false }) do
    ES.Ledger.pendingPost, w.posted = nil, {}
    w.fresh(P)
    w.click()
    expect_eq(w.kind(), "posting", "publicando")
    expect(w.text() ~= "", "no se ve que está anunciando")
    ES.Ledger.pendingPost.name = "X"
    if answer == "nil" then ES.Ledger:ConfirmPost(nil) else ES.Ledger:ConfirmPost(false, "error") end
    if w.place == "batch" then RunTimers(1) end
    expect_eq(w.text(), "", "sigue diciendo «anunciando…»")
  end
end)

everywhere("lo comprobado sin enseñar se ve al repintar, y no lo tapa el precio de antes", function(w)
  if w.place == "batch" then return end -- (el banner no lleva el precio)
  ES.Earn.SetLive(w.id, P - 40000, true)
  w.repaint()
  RunTimers(0.1)
  local r = w.row()
  expect_eq(r.sale and r.sale.price, P - 40000, w.place .. ": precio de la fila")
end)

-- Los límites (Sell.Why): cuánto y cuándo
test("límites por abajo y por arriba: solo si la diferencia es grande y en total llega a 1g", function()
  local Sell = ES.AuctionSell
  local known = { ES.AuctionSell.KnownPrice, ES.CurrentScan }
  ES.CurrentScan = function() end
  for _, c in ipairs({
    -- lo que vale, precio, cuántas, motivo
    { 360 * G, 76 * G, 1, "cheap" }, { 360 * G, 241 * G, 1, nil }, { 360 * G, 239 * G, 1, "cheap" },
    { 100, 20, 5, nil }, { 100, 20, 200, "cheap" }, -- (8 cobres de 1g en total no, 1g 60s sí)
    { 100 * G, 149 * G, 1, nil }, { 100 * G, 151 * G, 1, "high" }, { 100, 900, 5, nil }, { 100, 900, 20, "high" },
  }) do
    Sell.KnownPrice = function() return c[1], c[1] end
    expect_eq(Sell.Why(LEATHER, c[3], c[2], c[2]), c[4], string.format("vale %d, a %d × %d", c[1], c[2], c[3]))
  end
  Sell.KnownPrice = function() end
  expect_eq(Sell.Why(LEATHER, 1, 11 * G, 11 * G), "unchecked", "11g sin saber lo que vale")
  expect_eq(Sell.Why(LEATHER, 1, 9 * G, 9 * G), nil, "9g sin saber lo que vale")
  Sell.KnownPrice, ES.CurrentScan = known[1], known[2]
end)

test("lo que vale: Auctionator cuenta para lo barato, no para lo caro", function()
  local M, Sell = ES.Market, ES.AuctionSell
  local saved = { M.ReferencePrice, M.UsualPrice, M.AuctionatorPrice }
  M.ReferencePrice, M.UsualPrice = function() return 10 * G end, function() return 12 * G end
  M.AuctionatorPrice = function() return 400 * G end -- (de hace un momento, con el pico)
  local low, high = Sell.KnownPrice(LEATHER)
  expect_eq(low, 400 * G, "para lo barato")
  expect_eq(high, 12 * G, "para lo caro")
  M.ReferencePrice, M.UsualPrice, M.AuctionatorPrice = saved[1], saved[2], saved[3]
end, { state = "scan" })

test("el aviso cabe en los 5 idiomas, con precios largos y sin tapar el motivo", function()
  local PRICE = 1234 * G + 5678
  local function Measure(t)
    t = t:gsub("|T.-|t", "##"):gsub("|A.-|a", "##"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return select(2, t:gsub("[^\128-\191]", "")) * 6
  end
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES:SetLanguage(lang)
    local text = string.format(ES.L["Ahora está a %s · pulsa para vender"], ES.MoneyExact(PRICE))
    -- (si no cabe, la letra pequeña: 10 en vez de 12)
    expect(Measure(text) * 10 / 12 <= ES.AuctionSell.TEXT_W, "%s: no cabe (%d de %d): %s", lang, Measure(text), ES.AuctionSell.TEXT_W, text)
  end
  ES:SetLanguage("es")
end)
