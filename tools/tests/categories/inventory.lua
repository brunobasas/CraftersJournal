-- Inventario: qué vender de tus bolsas, dónde (vendedor o AH) y qué guardar

local function Entry(list, itemID)
  for _, e in ipairs(list) do if e.itemID == itemID then return e end end
end

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la pestaña se abre: " .. state, function()
    BAGS[2589], BAGS[2318], BAGS[4306] = 12, 5, 3
    OpenPage("inventory")
    expect(ES:GetMainFrame().pages.inventory:IsShown(), "la página no se ve")
  end, { state = state })
end

test("cada objeto: lo que se guarda y lo que se vende suman lo que llevas", function()
  BAGS[2589], BAGS[2318], BAGS[2592], BAGS[4306], BAGS[2934], BAGS[2320] = 40, 12, 20, 7, 30, 5
  local list = ES.Inventory:List()
  expect(#list > 0, "no propone nada")
  for _, e in ipairs(list) do
    local where = "objeto " .. e.itemID
    local sold = (e.vendorN or 0) + (e.ahN or 0) + (e.ahLater or 0)
    expect(e.keep >= 0 and e.keep <= e.count, "%s: guarda %s de %s", where, tostring(e.keep), tostring(e.count))
    expect(sold <= e.count - e.keep, "%s: vende %d y guarda %d de %d", where, sold, e.keep, e.count)
    expect_near(e.value, (e.ahN or 0) * (e.ahUnit or 0) + (e.vendorN or 0) * (e.vendorUnit or 0), 0.5, where .. ": valor")
    expect_finite(e.value, where .. ": valor")
  end
  note("%d objetos en la lista", #list)
end)

-- CurseForge: querían anunciar siempre a 2 h en vez de 8. Automática (por defecto): 24 h
-- lo que se vende bien y 8 h lo demás; fijada en las opciones, esa para todo, y el
-- depósito con ella
test("duración de las subastas: automática según las alertas, o la de las opciones", function()
  BAGS[2589], BAGS[2318], BAGS[2592], BAGS[4306], BAGS[2934], BAGS[2320] = 40, 12, 20, 7, 30, 5
  local function OnAH()
    local out = {}
    for _, e in ipairs(ES.Inventory:List()) do if e.hours then out[#out + 1] = e end end
    return out
  end
  local auto = OnAH()
  expect(#auto > 0, "ningún objeto tiene precio de la AH")
  for _, e in ipairs(auto) do
    expect_eq(e.hours, e.verdict == "good" and 24 or 8, "automática, objeto " .. e.itemID .. " (" .. tostring(e.verdict) .. ")")
  end
  for _, h in ipairs({ 2, 8, 24 }) do
    ES.db.auctionHours = h
    for _, e in ipairs(OnAH()) do
      local where = h .. " h, objeto " .. e.itemID
      expect_eq(e.hours, h, where)
      local perUnit = ES.Planner.AuctionCosts(ES:VendorSellPrice(e.itemID) or 0, { hours = h, neutral = ES:IsNeutralAH() })
      expect_near(e.depositUnit, perUnit, 0.001, where .. ": depósito")
    end
  end
  ES.db.auctionHours = "x" -- (un valor que no es una duración: automática)
  for _, e in ipairs(OnAH()) do expect_eq(e.hours, e.verdict == "good" and 24 or 8, "valor raro, objeto " .. e.itemID) end
  ES.db.auctionHours = nil
  note("%d objetos a la AH", #auto)
end)

test("lo que marcas para no vender nunca se guarda entero", function()
  BAGS[2318] = 12
  ES.Inventory.SetNeverSell(2318, true)
  local e = expect(Entry(ES.Inventory:List(), 2318), "Light Leather no sale en la lista")
  expect_eq(e.keep, 12, "Light Leather guardada")
  expect_eq(e.vendorN + e.ahN + (e.ahLater or 0), 0, "Light Leather vendida")
end)

test("lo gris va siempre al vendedor", function()
  BAGS[4306] = 7
  BAG_FLAGS[4306] = { quality = 0 }
  local e = expect(Entry(ES.Inventory:List(), 4306), "no sale en la lista")
  expect_eq(e.ahN, 0, "a la AH")
  expect_eq(e.vendorN, 7, "al vendedor")
end)

test("sin precio de la AH: al vendedor, y lo dice", function()
  BAGS[4306] = 7
  ES.db.scans[ES:RealmKey()].items[4306] = nil
  local e = expect(Entry(ES.Inventory:List(), 4306), "no sale en la lista")
  expect(e.noAH, "no dice que no hay precio de la AH")
  expect_eq(e.vendorN, 7, "al vendedor")
end)

test("precio de respaldo de Auctionator: solo en el modo de escaneo Auctionator", function()
  ES.db.scans[ES:RealmKey()].items[4306] = nil -- (tu escaneo no lo tiene)
  InstallAuctionator()
  AUCTIONATOR_LATEST = { [4306] = { price = 500, age = 0 } }
  local p = expect(ES.Market:AddonPrice(4306), "con Auctionator, sin su precio de respaldo")
  expect_eq(p.source, "Auctionator", "fuente")
  expect_eq(p.price, 500, "precio")
  ES:SetOption("noAuctionator", false)
  expect_eq(ES.Market:AddonPrice(4306), nil, "con la opción desactivada, se usa el precio de Auctionator")
end)

test("lo que pide tu ruta empezada se guarda", function()
  local page, plan = StartRoute("Tailoring", 1, 75)
  local need = ES.Planner.RouteNeed("Tailoring", plan, 1, { keep = true })
  local itemID, n = next(need)
  expect(itemID, "la ruta no pide nada")
  BAGS[itemID] = n.need + 3
  local e = expect(Entry(ES.Inventory:List(), itemID), "el material no sale en la lista")
  expect(e.keep >= math.ceil(n.need - 0.001), "guarda %d y la ruta pide %s", e.keep, tostring(n.need))
end)

test("el pergamino de un paso futuro de tu ruta se guarda", function()
  -- (spec route-shopping-mode: Sastrería 100-175 compra en la AH el pergamino de la Capa
  -- de seda azur, de 148. Comprado y en las bolsas, no se propone venderlo)
  local AZURE_CLOAK_SCROLL = 7089
  ES.db.scans[ES:RealmKey()].items[AZURE_CLOAK_SCROLL] = { listings = 1, quantity = 1, minUnit = 1, avgUnit = 1, median = 1, ladder = { 1, 1 } }
  local _, plan = StartRoute("Tailoring", 100, 175)
  local uses = false
  for _, st in ipairs(plan.steps) do if st.recipe.scroll == AZURE_CLOAK_SCROLL then uses = true end end
  expect(uses, "la ruta ya no usa la Capa de seda azur: la prueba no prueba nada")
  BAGS[AZURE_CLOAK_SCROLL] = 1
  local e = expect(Entry(ES.Inventory:List(), AZURE_CLOAK_SCROLL), "el pergamino no sale en el Inventario")
  expect_eq(e.keep, 1, "pergaminos que se guardan")
  expect_eq((e.vendorN or 0) + (e.ahN or 0) + (e.ahLater or 0), 0, "pergaminos que se proponen vender")
end)

---------------------------------------------------------------------------
-- Bolsa de componentes (la 5 en Forever): cuenta como las demás bolsas
---------------------------------------------------------------------------
test("bolsa de componentes: CarriedBags la incluye, y sin Enum no se toma la 1.ª del banco", function()
  local bags = ES.CarriedBags()
  expect_eq(bags[#bags], 5, "última bolsa con Enum.BagIndex.ReagentBag")
  expect_eq(ES.ReagentBag(), 5, "ES.ReagentBag")
  Enum = nil
  NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
  bags = ES.CarriedBags()
  expect_eq(#bags, 6, "bolsas con NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5")
  expect_eq(bags[#bags], 5, "última bolsa con NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5")
  NUM_TOTAL_EQUIPPED_BAG_SLOTS = nil
  bags = ES.CarriedBags()
  expect_eq(#bags, 5, "bolsas de un cliente sin bolsa de componentes")
  expect(ES.ReagentBag() == nil, "sin bolsa de componentes, ES.ReagentBag da %s", tostring((ES.ReagentBag())))
end)

test("las bolsas puestas en las casillas de bolsa no cuentan como que las tienes", function()
  local RUNECLOTH_BAG = 14046
  BAGS[RUNECLOTH_BAG] = 1
  EQUIPPED_BAGS[2] = RUNECLOTH_BAG
  expect_eq(GetItemCount(RUNECLOTH_BAG), 2, "el juego cuenta la puesta")
  expect_eq(ES:ItemCount(RUNECLOTH_BAG), 1, "Runecloth Bag (una puesta y otra en la mochila)")
  EQUIPPED_BAGS[5] = RUNECLOTH_BAG
  BAGS[RUNECLOTH_BAG] = 0
  expect_eq(ES:ItemCount(RUNECLOTH_BAG), 0, "solo las puestas (también en la casilla de componentes)")
end)

test("bolsa de componentes: lo que hay en ella sale en la pestaña y se cuenta", function()
  BAGS[2589] = 10
  REAGENT_BAG[2589], REAGENT_BAG[2318] = 30, 12
  local cloth = expect(Entry(ES.Inventory:List(), 2589), "Linen Cloth no sale en la lista")
  expect_eq(cloth.count, 40, "Linen Cloth en las dos bolsas")
  local leather = expect(Entry(ES.Inventory:List(), 2318), "Light Leather (solo en la de componentes) no sale")
  expect_eq(leather.count, 12, "Light Leather")
  expect_eq(ES.Ledger.BagCount(2318), 12, "BagCount (lo que se anuncia en la AH)")
end)

test("bolsa de componentes: el vendedor vende lo que hay en ella", function()
  REAGENT_BAG[4306] = 7
  BAG_FLAGS[4306] = { quality = 0 }
  OpenPage("inventory")
  OpenMerchant({})
  local list = ES.VendorShop:SellList()
  local e = expect(Entry(list, 4306), "la ventana del vendedor no propone lo de la bolsa de componentes")
  expect_eq(e.n, 7, "unidades a vender")
  ES.VendorShop:Sell(list)
  RunTimers()
  expect(REAGENT_BAG[4306] == 0, "no se vendió (quedan %s)", tostring(REAGENT_BAG[4306]))
end)

test("bolsa de componentes: con las normales llenas, la pila partida va a ella", function()
  local free = C_Container.GetContainerNumFreeSlots
  C_Container.GetContainerNumFreeSlots = function(bag)
    if bag <= 4 then return 0, 0 end
    return free(bag)
  end
  REAGENT_BAG[2589] = 3
  local bag, slot = ES.Ledger.EmptySlot()
  expect_eq(bag, 5, "bolsa del hueco libre")
  expect_eq(slot, 2, "casilla del hueco libre (la 1 está ocupada)")
end)

test("vender al vendedor: con él abierto, el botón vende lo de esa sección", function()
  BAGS[4306] = 7
  BAG_FLAGS[4306] = { quality = 0 }
  OpenPage("inventory")
  OpenMerchant({})
  local sec = ES.Inventory:Sections()
  expect(sec.vendor and #sec.vendor > 0, "nada que vender al vendedor")
  ES.VendorShop:Sell(ES.VendorShop:SellList())
  RunTimers()
  expect(BAGS[4306] == 0, "no se vendió el gris (quedan %s)", tostring(BAGS[4306]))
end)

-- CurseForge (cada versión): marcaban algo como «no vender nunca» con un clic derecho
-- sin querer y no encontraban cómo deshacerlo. La sección "No se venden", donde se
-- deshace, va la primera de la pestaña, no al final de una lista larga
test("«No se venden» sale arriba del todo, encima de lo que se vende", function()
  BAGS[2318], BAGS[4306] = 12, 7
  BAG_FLAGS[4306] = { quality = 0 }
  ES.Inventory.SetNeverSell(2318, true)
  local render, sections = ES.UI.RenderLines, {}
  ES.UI.RenderLines = function(page, lines)
    if page == ES.inventoryPage then
      for _, l in ipairs(lines) do if l.section then sections[#sections + 1] = l.section end end
    end
    return render(page, lines)
  end
  OpenPage("inventory")
  ES:RenderInventory()
  ES.UI.RenderLines = render
  expect(#sections >= 2, "secciones pintadas: %d (falta la de vender o la de no vender)", #sections)
  expect_eq(sections[1], ES.L["No se venden"], "primera sección")
  -- (el aviso del clic derecho va en la primera sección de vender, no en esta)
  expect(sections[2]:find(ES.L["Vender al vendedor"], 1, true), "la segunda no es la del vendedor: %s", sections[2])
end)

-- Discord (13-12): «journal is so wildly inaccurate». La ventana de vender en la AH proponía
-- el Elixir of Holy Power a 5g 79s (el precio de su escaneo) con la más barata a 1g 69s.
-- Ahora el precio se comprueba en la AH al anunciar: el primer clic busca, el segundo
-- anuncia con el de ahora, y la fila ya lo cuenta así
test("vender de las bolsas en la AH: el precio se comprueba en la AH antes de anunciar", function()
  BAGS[2589] = 40
  local list = ES.Inventory:List()
  local e = expect(Entry(list, 2589), "el Linen Cloth no sale")
  if not e then return end
  expect(e.listPrice and e.listPrice > 10, "sin precio de la AH: la prueba no prueba nada")
  local planned = e.listPrice
  local live = math.floor(planned / 3) -- (lo han hundido desde el escaneo)
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm }
  local posted, searched
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, itemID, cb) searched = itemID cb(live) end
  ES.Ledger.PostOnAH = function(_, itemID, n, unit) posted = { itemID = itemID, n = n, unit = unit } end
  ES.Confirm = function(_, o) if o.onYes then o.onYes() end end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    expect_eq(ES.AuctionSell.Post(2589, 5, planned, 24), "search", "primer clic")
    expect_eq(searched, 2589, "no busca el precio en la AH")
    expect(not posted, "el primer clic anuncia al precio del escaneo")
    local again = Entry(ES.Inventory:List(), 2589)
    expect_eq(again and again.listPrice, live, "la fila, tras comprobarlo, con el precio de ahora (igualando)")
    ES.AuctionSell.Post(2589, 5, planned, 24)
    posted = expect(posted, "el segundo clic no anuncia")
    if posted then expect_eq(posted.unit, ES.Ledger.PostPrice(live), "anuncia igual que la más barata de ahora, sin rebajar 1 cobre") end
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm = unpack(saved)
  ES.Earn.ClearLive()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno (14-12): con «Ocultar el cobre cuando hay oro» (por defecto), la más barata a
-- 31g 0s 93c salía en el chat como «31g 1s» y parecía que se iba a anunciar por encima de
-- toda la AH. Los precios de anunciar y los de la AH en vivo van siempre con sus cobres
test("anunciar: el chat da la más barata y el precio con sus cobres aunque se oculte el cobre", function()
  ES.db.hideCopper = nil -- (activada: por defecto)
  local LIVE = 310093
  expect(ES.Money(LIVE) == ES.Money(310100), "con el cobre oculto, 31g 0s 93c ya no se redondea: la prueba no prueba nada")
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, ES.Print, ES.Ledger.PostOnAH }
  local said = {}
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, itemID, cb) cb(LIVE) end
  ES.Print = function(_, msg) said[#said + 1] = msg end
  ES.Ledger.PostOnAH = function() end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.Post(2589, 1, 310500, 24)
    local text = table.concat(said, "\n")
    expect(text:find(ES.MoneyExact(LIVE), 1, true), "el chat no da la más barata con sus cobres: %s", text)
    expect(text:find(ES.MoneyExact(LIVE), 1, true), "el chat no da el precio de anunciar con sus cobres: %s", text)
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, ES.Print, ES.Ledger.PostOnAH = unpack(saved)
  ES.Earn.ClearLive()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno (14-12): al abrir la ventana de vender con la AH, las filas comprueban solas su
-- precio (de una en una, todas las que van a la AH) y salen en verde como «comprobado»
test("ventana de vender: las filas se comprueban solas en la AH", function()
  BAGS[2589], BAGS[2318] = 40, 12
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice }
  local now0 = NOW
  -- (entre búsqueda y búsqueda, la pausa que deja la AH libre: AUTO_GAP)
  local function Check(list) NOW = NOW + ES.AuctionSell.AUTO_GAP ES.AuctionSell:AutoCheck(list) end
  local searched = {}
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, itemID, cb) searched[#searched + 1] = itemID cb(false) end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    local list = { { itemID = 2589, ahN = 5 }, { itemID = 2318, ahN = 3 }, { itemID = 2592, ahN = 0 } }
    Check(list)
    local first = list[1] and list[1].itemID
    expect(#searched >= 1, "no comprueba ninguna fila sola")
    expect_eq(searched[1], first, "la primera que comprueba")
    expect(ES.Earn.LiveFresh(first) ~= nil, "la comprobada no queda como precio de ahora")
    -- (la siguiente, al repintar; sin repetir las ya comprobadas ni las que no van a la AH)
    Check(list)
    Check(list)
    expect_eq(table.concat(searched, ","), "2589,2318", "las filas comprobadas")
    -- (más allá de las 5 primeras: todas las que van a la AH)
    local many = {}
    for i = 1, 8 do many[i] = { itemID = 90000 + i, ahN = 1 } end
    for _ = 1, 8 do Check(many) end -- (una cada pausa; más vueltas ya repasan las primeras)
    expect_eq(#searched, 2 + 8, "comprueba todas las filas, no solo las 5 primeras")
    local seen = {}
    for _, id in ipairs(searched) do
      expect(not seen[id], "comprueba dos veces %d", id)
      seen[id] = true
    end
  end)
  ES.CanLiveSearch, ES.LiveMinPrice = unpack(saved)
  NOW = now0
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno (14-12, en el juego): «no puede ser que se necesiten N clics para anunciar algo».
-- Con el precio comprobado, un clic anuncia (sin la pregunta de «¿Anunciar N?»). Y si la
-- AH no contesta a la búsqueda, el clic siguiente anuncia al precio de la fila: antes
-- cada clic volvía a buscar y no anunciaba nunca
test("ventana de vender: un clic, un anuncio", function()
  BAGS[2589] = 40
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm, ES.Ledger.PostPriceState }
  local posted, searches, asked = {}, 0, 0
  ES.CanLiveSearch = function() return true end
  ES.Ledger.PostOnAH = function(_, itemID, n, unit) posted[#posted + 1] = { itemID = itemID, n = n, unit = unit } end
  ES.Confirm = function() asked = asked + 1 end
  ES.Ledger.PostPriceState = function() return "old", "2 h" end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    -- Comprobado (la ventana lo hizo sola): el clic anuncia las 5, sin preguntar
    ES.Earn.SetLive(2589, 900)
    ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(searches, 0, "busca otra vez con el precio ya comprobado")
    expect_eq(asked, 0, "pregunta antes de anunciar con el precio comprobado")
    expect_eq(#posted, 1, "el clic no anuncia")
    if posted[1] then expect_eq(posted[1].n, 5, "cuántas anuncia") end
    -- La AH no contesta: un clic busca, el siguiente anuncia al de la fila
    ES.Earn.ClearLive()
    posted = {}
    ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(nil) end
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(searches, 1, "vuelve a buscar en cada clic")
    expect_eq(#posted, 1, "sin respuesta de la AH no llega a anunciar")
    expect_eq(asked, 0, "pregunta antes de anunciar")
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm, ES.Ledger.PostPriceState = unpack(saved)
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 16-12: el precio con el que se anuncia es de hace segundos (vale 30 s; al pasar el
-- ratón por la fila se vuelve a mirar) y el selector de arriba elige igualar o 1 cobre menos
test("ventana de vender: precio de hace segundos, e igualar o 1 cobre menos", function()
  BAGS[2589] = 40
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm, ES.Ledger.PostPriceState, NOW, ES.db.postPrice }
  local posted, searches = {}, 0
  ES.CanLiveSearch = function() return true end
  ES.Ledger.PostOnAH = function(_, itemID, n, unit) posted[#posted + 1] = { itemID = itemID, n = n, unit = unit } end
  ES.Confirm = function() end
  ES.Ledger.PostPriceState = function() return "fresh" end
  ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    -- Igualar (por defecto)
    ES.Earn.SetLive(2589, 900)
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(posted[1] and posted[1].unit, 900, "igualando, anuncia a la más barata")
    -- 1 cobre menos
    ES.AuctionSell.SetPriceMode("undercut")
    expect_eq(ES.AuctionSell.PriceMode(), "undercut", "el selector no guarda 1 cobre menos")
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(posted[2] and posted[2].unit, 899, "con 1 cobre menos, anuncia 1 cobre por debajo")
    ES.AuctionSell.SetPriceMode("match")
    expect_eq(ES.db.postPrice, nil, "igualar no es la de por defecto")
    -- Pasados 40 s, ese precio ya no vale: el clic vuelve a mirar la AH en lugar de anunciar
    posted, searches = {}, 0
    NOW = saved[6] + 40
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(#posted, 0, "anuncia con un precio de hace 40 s")
    expect_eq(searches, 1, "no vuelve a mirar la AH")
    -- El ratón sobre la fila: se vuelve a mirar ya, y el clic de después anuncia
    NOW = saved[6] + 80
    ES.AuctionSell.CheckNow(2589)
    expect_eq(searches, 2, "pasar el ratón no vuelve a mirar la AH")
    ES.AuctionSell.Post(2589, 5, 1000, 24)
    expect_eq(#posted, 1, "tras pasar el ratón, el clic no anuncia")
    -- (recién mirado, pasar el ratón otra vez no busca)
    ES.AuctionSell.CheckNow(2589)
    expect_eq(searches, 2, "busca otra vez con el precio de hace un momento")
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH, ES.Confirm, ES.Ledger.PostPriceState, NOW, ES.db.postPrice = unpack(saved)
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 18-12: la fila entera anuncia, así que la duración no se podía elegir en la
-- ventana de vender. El selector de debajo de Igualar / 1 cobre menos (Auto, 2, 8 o 24 h)
-- la cambia para todas las filas, con su depósito, y es la misma opción de /cj opciones
test("ventana de vender: el selector de duración cambia todas las subastas", function()
  BAGS[2589], BAGS[2318], BAGS[2592], BAGS[4306], BAGS[2934], BAGS[2320] = 40, 12, 20, 7, 30, 5
  local Sell = ES.AuctionSell
  local saved = { ES.Ledger.PostOnAH, ES.Ledger.PostPriceState, ES.db.auctionHours }
  local posted = {}
  ES.Ledger.PostOnAH = function(_, itemID, n, unit, hours) posted[#posted + 1] = { itemID = itemID, hours = hours } end
  ES.Ledger.PostPriceState = function() return "fresh" end
  local ok, err = pcall(function()
    expect_eq(Sell.HoursMode(), "auto", "sin tocar nada no es automática")
    local auto = Sell:List()
    expect(#auto > 0, "la ventana de vender no tiene filas")
    local deposit24 = {}
    for _, h in ipairs({ 2, 8, 24 }) do
      Sell.SetHoursMode(h)
      expect_eq(ES.db.auctionHours, h, "no se guarda en la opción de /cj opciones")
      expect_eq(Sell.HoursMode(), h, "el selector no marca " .. h .. " h")
      for _, e in ipairs(Sell:List()) do
        local where = h .. " h, objeto " .. e.itemID
        expect_eq(e.hours, h, where)
        local perUnit = ES.Planner.AuctionCosts(ES:VendorSellPrice(e.itemID) or 0, { hours = h, neutral = ES:IsNeutralAH() })
        expect_near(e.depositUnit, perUnit, 0.001, where .. ": depósito")
        if h == 24 then deposit24[e.itemID] = e.depositUnit end
      end
    end
    -- Con 2 h el depósito es más barato que con 24 h
    Sell.SetHoursMode(2)
    local cheaper = 0
    for _, e in ipairs(Sell:List()) do
      if deposit24[e.itemID] and deposit24[e.itemID] > 0 then
        expect(e.depositUnit < deposit24[e.itemID], "objeto %d: el depósito a 2 h no es menor que a 24 h", e.itemID)
        cheaper = cheaper + 1
      end
    end
    expect(cheaper > 0, "ningún objeto con depósito para comparar")
    -- El clic en una fila anuncia con la duración elegida
    local e = Sell:List()[1]
    Sell.Post(e.itemID, 1, e.listPrice, e.hours, nil, nil, true)
    expect_eq(posted[1] and posted[1].hours, 2, "la fila no anuncia a 2 h")
    -- Auto: vuelve a la elección según las alertas (y no se guarda nada)
    Sell.SetHoursMode("auto")
    expect_eq(ES.db.auctionHours, nil, "automática guarda un valor")
    expect_eq(Sell.HoursMode(), "auto", "el selector no vuelve a Auto")
    for _, x in ipairs(Sell:List()) do
      expect_eq(x.hours, x.verdict == "good" and 24 or 8, "Auto, objeto " .. x.itemID)
    end
    -- (una duración que la AH no tiene: automática)
    Sell.SetHoursMode(4)
    expect_eq(ES.db.auctionHours, nil, "4 h no es una duración de la AH")
  end)
  ES.Ledger.PostOnAH, ES.Ledger.PostPriceState, ES.db.auctionHours = unpack(saved)
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 18-12: la Journeyman's Backpack salía en la ventana de vender un segundo y se
-- iba. La comprobación en la AH la pasaba al vendedor (la más barata de ahora casi no
-- deja más que él); a los 30 s esa comprobación caducaba, volvía el precio del escaneo y
-- la fila salía otra vez hasta la siguiente. Ahora vale la última comprobada (10 min)
test("ventana de vender: lo que la comprobación pasa al vendedor no vuelve a los 30 s", function()
  BAGS[2589], BAGS[2318], BAGS[2592], BAGS[4306], BAGS[2934], BAGS[2320] = 40, 12, 20, 7, 30, 5
  local Sell = ES.AuctionSell
  local saved = NOW
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    local e
    for _, x in ipairs(Sell:List()) do if (x.vendorUnit or 0) > 0 then e = x break end end
    e = expect(e, "ninguna fila de la ventana de vender con precio del vendedor")
    local function InSell()
      for _, x in ipairs(Sell:List()) do if x.itemID == e.itemID then return true end end
      return false
    end
    -- La más barata de ahora, al precio del vendedor: mejor el vendedor
    ES.Earn.SetLive(e.itemID, e.vendorUnit)
    expect(not InSell(), "objeto %d: con la AH al precio del vendedor sigue en la ventana", e.itemID)
    NOW = saved + 40
    expect(not InSell(), "objeto %d: a los 40 s vuelve a la ventana con el precio del escaneo", e.itemID)
    NOW = saved + ES.Earn.LIVE_KEEP + 1
    expect(InSell(), "objeto %d: pasados %d s no vuelve a mirarse", e.itemID, ES.Earn.LIVE_KEEP)
  end)
  NOW = saved
  ES.Earn.ClearLive()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 18-12: debajo de la ventana de vender, un aviso de que lo quitado con clic derecho
-- vuelve desde la pestaña Inventario («No se venden»). Con la cruz no vuelve a salir
test("ventana de vender: el aviso de «no venderlo nunca» se cierra para siempre", function()
  local Sell = ES.AuctionSell
  local saved = ES.db.noNeverSellTip
  local ok, err = pcall(function()
    ES.db.noNeverSellTip = nil
    expect(Sell.NeverTipOn(), "el aviso no sale la primera vez")
    local text = string.format(ES.L["Lo que quitas con clic derecho vuelve desde la pestaña %s del addon, en «%s»."],
      ES.L["Inventario"], ES.L["No se venden"])
    expect(text:find(ES.L["No se venden"], 1, true), "el aviso no dice dónde recuperarlo")
    Sell.CloseNeverTip()
    expect(not Sell.NeverTipOn(), "cerrado con la cruz, vuelve a salir")
    expect_eq(ES.db.noNeverSellTip, true, "no se guarda que se cerró")
  end)
  ES.db.noNeverSellTip = saved
  if not ok then error(err, 0) end
end)

-- Bruno 16-12: «La Casa de Subastas está ocupada: vuelve a pulsar» al vender, sobre todo
-- fuera de la vista de comprar. Las comprobaciones solas no buscan con la AH ocupada, en
-- otra vista (vender, detalle, tus subastas) ni dos seguidas sin una pausa
test("ventana de vender: las comprobaciones solas dejan la AH libre para tu clic", function()
  BAGS[2589] = 40
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, C_AuctionHouse, AuctionHouseFrame, AuctionHouseFrameDisplayMode, NOW }
  local searches = 0
  local ready, mode = true, "buy"
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
  C_AuctionHouse = setmetatable({ IsThrottledMessageSystemReady = function() return ready end }, { __index = saved[3] })
  AuctionHouseFrameDisplayMode = { Buy = "buy", ItemSell = "sell", ItemBuy = "detail" }
  AuctionHouseFrame = { GetDisplayMode = function() return mode end }
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    ES.AuctionSell.ResetAutoCheck()
    local list = { { itemID = 2589, ahN = 5 }, { itemID = 2318, ahN = 3 } }
    local noop = function() end
    -- En el detalle de un objeto (enseña resultados de búsqueda): nada
    mode = "detail"
    ES.AuctionSell:AutoCheck(list, noop)
    ES.AuctionSell.CheckNow(2589, noop)
    ES.AuctionSell.HoverEnd()
    expect_eq(searches, 0, "busca estando en el detalle de un objeto")
    -- AH ocupada: nada
    mode, ready = "buy", false
    ES.AuctionSell:AutoCheck(list, noop)
    expect_eq(searches, 0, "busca con la AH ocupada")
    -- Libre y en comprar: una; la siguiente, no hasta la pausa
    ready = true
    ES.AuctionSell:AutoCheck(list, noop)
    expect_eq(searches, 1, "con la AH libre no comprueba")
    ES.AuctionSell:AutoCheck(list, noop)
    expect_eq(searches, 1, "dos búsquedas seguidas, sin pausa")
    NOW = NOW + ES.AuctionSell.AUTO_GAP
    ES.AuctionSell:AutoCheck(list, noop)
    expect_eq(searches, 2, "tras la pausa no sigue con la siguiente fila")
    -- El ratón sobre una fila recién comprobada no busca (la AH, libre para el clic)
    ES.AuctionSell.CheckNow(2589, noop)
    expect_eq(searches, 2, "pasar el ratón busca con el precio de hace un momento")
  end)
  ES.AuctionSell.HoverEnd()
  ES.CanLiveSearch, ES.LiveMinPrice, C_AuctionHouse, AuctionHouseFrame, AuctionHouseFrameDisplayMode = saved[1], saved[2], saved[3], saved[4], saved[5]
  NOW = saved[6]
  RunTimers(0)
  ES.Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Un jugador (19-12, con la 0.80.1): «está todo el rato actualizando precios, la subasta
-- protesta y Auctionator va deshabilitando y habilitando el botón de crear subasta». Con la AH
-- abierta, la ventana de vender volvía a buscar cada fila cada 15 s (LIVE_REFRESH) sin parar:
-- una búsqueda cada 2 s mientras siguiera abierta, y cada una ocupa la AH (el botón de anunciar
-- se apaga hasta que queda libre) y refresca los precios de la vista de vender. Ahora cada fila
-- se comprueba sola una vez por visita a la AH; después, solo al pasar el ratón o al hacer clic
test("ventana de vender: con la AH abierta no busca sin parar", function()
  BAGS[2589], BAGS[2318] = 40, 12
  local Sell = ES.AuctionSell
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, NOW }
  local searches = 0
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    Sell.ResetAutoCheck()
    RunTimers(0)
    local list = { { itemID = 2589, ahN = 5 }, { itemID = 2318, ahN = 3 } }
    -- (el repintado vuelve a llamar a la comprobación, como la ventana y el asistente del lote)
    local function again() Sell:AutoCheck(list, again) end
    again()
    local fired = RunTimers(600) -- 10 min con la AH abierta y la ventana a la vista
    expect_eq(searches, 2, "búsquedas en 10 min con 2 filas")
    expect(fired < 10, "%d temporizadores en 10 min: repinta sin parar", fired)
    -- El ratón sobre una fila cuyo precio caducó sí la vuelve a mirar (el clic buscaría igual)
    Sell.CheckNow(2589, function() end)
    expect_eq(searches, 3, "pasar el ratón por una fila caducada no la mira")
    Sell.HoverEnd()
    -- Al cerrar y volver a abrir la AH, se comprueban otra vez
    Sell.ResetAutoCheck()
    NOW = NOW + ES.Earn.LIVE_FRESH + 1
    again()
    RunTimers(60)
    expect_eq(searches, 5, "al volver a abrir la AH no se comprueban otra vez")
  end)
  Sell.HoverEnd()
  ES.CanLiveSearch, ES.LiveMinPrice, NOW = saved[1], saved[2], saved[3]
  RunTimers(0)
  ES.Earn.ClearLive()
  Sell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Discord (20-12, con la 0.80.4): en la pestaña de vender de Auctionator, el botón de publicar se
-- apagaba y encendía y las filas de la ventana de vender iban de «comprobado» a «espera a la AH».
-- Las pestañas de Auctionator (su LibAHTab) dejan AuctionHouseFrame.displayMode a nil, y una
-- vista nil contaba como libre: se buscaba de fondo mientras vendías con Auctionator. Una vista
-- que no es del juego (nil o de otro addon) no deja buscar ni solo ni al pasar el ratón
test("ventana de vender: no busca en las pestañas de Auctionator", function()
  BAGS[2589] = 40
  local Sell = ES.AuctionSell
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, AuctionHouseFrame, AuctionHouseFrameDisplayMode, NOW }
  local searches = 0
  local mode = nil -- (la pestaña de Auctionator: displayMode = nil)
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
  AuctionHouseFrameDisplayMode = { Buy = "buy", ItemSell = "sell", CommoditiesSell = "csell" }
  AuctionHouseFrame = { GetDisplayMode = function() return mode end }
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    Sell.ResetAutoCheck()
    local list = { { itemID = 2589, ahN = 5 } }
    local noop = function() end
    NOW = NOW + Sell.AUTO_GAP
    Sell:AutoCheck(list, noop)
    Sell.CheckNow(2589, noop)
    Sell.HoverEnd()
    expect_eq(searches, 0, "busca en la pestaña de Auctionator")
    -- (otra vista de otro addon, una tabla vacía: tampoco)
    mode = {}
    Sell:AutoCheck(list, noop)
    expect_eq(searches, 0, "busca en la vista de otro addon")
    -- De vuelta en comprar del juego: se comprueba
    mode = "buy"
    Sell:AutoCheck(list, noop)
    expect_eq(searches, 1, "en comprar del juego no comprueba la fila")
  end)
  Sell.HoverEnd()
  ES.CanLiveSearch, ES.LiveMinPrice, AuctionHouseFrame, AuctionHouseFrameDisplayMode, NOW = unpack(saved, 1, 5)
  RunTimers(0)
  ES.Earn.ClearLive()
  Sell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- CurseForge (19-12): «the new update broke the scan with Auctionator, it takes a very long
-- time». Las comprobaciones de la ventana de vender ocupaban la AH mientras Auctionator
-- escaneaba (su escaneo completo o el resumen, que pide páginas de la AH una tras otra y
-- espera a que quede libre). Mientras Auctionator (u otro) escanea, nada de búsquedas solas
-- ni al pasar el ratón; el clic sí busca (lo pides tú)
test("ventana de vender: no busca mientras Auctionator escanea", function()
  BAGS[2589] = 40
  local Sell = ES.AuctionSell
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, NOW, Auctionator }
  local searches = 0
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, _, cb) searches = searches + 1 cb(900) end
  InstallAuctionator()
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    Sell.ResetAutoCheck()
    local list = { { itemID = 2589, ahN = 5 } }
    local noop = function() end
    -- Su escaneo completo, en marcha (su marco, «en curso»)
    local fr = Auctionator.State.FullScanFrameRef
    fr.inProgress = true
    NOW = NOW + Sell.AUTO_GAP
    Sell:AutoCheck(list, noop)
    Sell.CheckNow(2589, noop)
    Sell.HoverEnd()
    expect_eq(searches, 0, "busca con el escaneo completo de Auctionator en marcha")
    fr.inProgress = nil
    -- Su escaneo en modo resumen: van llegando páginas de la AH
    FireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    NOW = NOW + 1
    Sell:AutoCheck(list, noop)
    Sell.CheckNow(2589, noop)
    Sell.HoverEnd()
    expect_eq(searches, 0, "busca mientras llegan páginas del escaneo resumido de Auctionator")
    -- Acabado (sin páginas un rato), la fila se comprueba
    NOW = NOW + Sell.OTHERS_QUIET + 1
    Sell:AutoCheck(list, noop)
    expect_eq(searches, 1, "acabado el escaneo de Auctionator, no se comprueba la fila")
  end)
  Sell.HoverEnd()
  ES.CanLiveSearch, ES.LiveMinPrice, NOW, Auctionator = saved[1], saved[2], saved[3], saved[4]
  RunTimers(0)
  ES.Earn.ClearLive()
  Sell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 18-12 (captura de la ventana de vender): aún hacían falta varios clics y salía
-- «The Auction House is busy». Pasar el ratón buscaba aunque el precio aún valía (la
-- búsqueda ocupaba la AH justo en el clic), en la pestaña de vender no se comprobaba nada
-- y el repaso de fondo seguía con el ratón encima. Ahora: en vender sí; con el ratón
-- encima, ninguna búsqueda salvo la fila bajo él si su precio caducó; la fila dice si el
-- clic anuncia ya y, con la AH ocupada, el clic no hace nada (ni chat ni búsqueda)
test("ventana de vender: el ratón encima deja la AH libre y la fila dice si el clic anuncia", function()
  BAGS[2589], BAGS[2318] = 40, 12
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, C_AuctionHouse, AuctionHouseFrame, AuctionHouseFrameDisplayMode, NOW,
    ES.Ledger.PostOnAH, ES.Print, ES.Ledger.pendingPost }
  local searches, posted, said = {}, 0, 0
  local ready = true
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, id, cb) searches[#searches + 1] = id cb(900) end
  ES.Ledger.PostOnAH = function() posted = posted + 1 end
  ES.Print = function() said = said + 1 end
  C_AuctionHouse = setmetatable({ IsThrottledMessageSystemReady = function() return ready end }, { __index = saved[3] })
  AuctionHouseFrameDisplayMode = { Buy = "buy", ItemSell = "sell", CommoditiesSell = "csell" }
  AuctionHouseFrame = { GetDisplayMode = function() return "csell" end }
  local Sell = ES.AuctionSell
  local ok, err = pcall(function()
    ES.Earn.ClearLive()
    Sell.ResetAutoCheck()
    local noop = function() end
    local list = { { itemID = 2589, ahN = 5 }, { itemID = 2318, ahN = 3 } }
    -- En la pestaña de vender (commodities) se comprueba
    Sell:AutoCheck(list, noop)
    expect_eq(#searches, 1, "en la pestaña de vender no comprueba")
    expect_eq(Sell.RowState(2589), "ready", "la fila comprobada no está lista")
    -- Ratón sobre la fila comprobada: no busca, ni al pasar ni en el repaso de fondo
    NOW = NOW + Sell.AUTO_GAP
    Sell.CheckNow(2589, noop)
    Sell:AutoCheck(list, noop)
    expect_eq(#searches, 1, "con el ratón encima busca (la AH ocupada justo en el clic)")
    -- Se va el ratón: el repaso sigue con la otra fila
    Sell.HoverEnd()
    Sell:AutoCheck(list, noop)
    expect_eq(table.concat(searches, ","), "2589,2318", "al irse el ratón no sigue comprobando")
    -- Ratón sobre una fila cuyo precio caducó: esa sí se mira (el clic buscaría igual)
    NOW = NOW + ES.Earn.LIVE_FRESH + 1
    Sell.CheckNow(2318, noop)
    expect_eq(searches[3], 2318, "con el precio caducado, pasar el ratón no lo mira")
    -- La AH ocupada: la fila lo dice y el clic no hace nada
    ready = false
    expect_eq(Sell.RowState(2318), "busy", "con la AH ocupada, la fila no dice que espera")
    expect_eq(Sell.Post(2589, 5, 1000, 24), "busy", "con la AH ocupada busca un precio que se tiraría")
    ready = true
    -- El anuncio anterior sin confirmar también es esperar
    ES.Ledger.pendingPost = { itemID = 1 }
    expect_eq(Sell.RowState(2318), "busy", "con un anuncio por confirmar, la fila no dice que espera")
    ES.Ledger.pendingPost = nil
    expect_eq(Sell.RowState(2318), "ready", "con la AH libre, la fila no vuelve a estar lista")
    ES.Ledger.PostOnAH = saved[7]
    posted = 0
    ES.Ledger.PostOnAH = function() posted = posted + 1 end
    Sell.Post(2318, 3, 1000, 24)
    expect_eq(posted, 1, "lista, el clic no anuncia")
  end)
  ES.CanLiveSearch, ES.LiveMinPrice, C_AuctionHouse, AuctionHouseFrame, AuctionHouseFrameDisplayMode, NOW = unpack(saved, 1, 6)
  ES.Ledger.PostOnAH, ES.Print, ES.Ledger.pendingPost = saved[7], saved[8], saved[9]
  RunTimers(0)
  ES.Earn.ClearLive()
  Sell.ResetAutoCheck()
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Bruno 16-12: «Precios de hace 1 h: escanea antes de anunciar» ¿aplica ahora? No: con la
-- AH que deja buscar, al anunciar se mira la más barata de ahora; el aviso solo sale sin ella
test("precios viejos: sin aviso de escanear si al anunciar se comprueba la AH", function()
  ES.CommunityPrices.STALE_MINUTES = 60 -- (corte de 1 h: el de por defecto es 6 h desde el 16-12)
  local saved = { ES.CanLiveSearch, ES.CurrentScan }
  local can = true
  ES.CanLiveSearch = function() return can end
  ES.CurrentScan = function() return { time = time() - 3 * 3600, items = {} } end
  local ok, err = pcall(function()
    expect_eq(ES.Ledger:PostPriceState(), nil, "con la comprobación en vivo, sigue diciendo que los precios son viejos")
    expect_eq(ES.Ledger:PostPriceWarning(), nil, "con la comprobación en vivo, sigue el aviso de escanear antes")
    can = false
    expect_eq(ES.Ledger:PostPriceState(), "old", "sin poder mirar la AH, no avisa del escaneo viejo")
  end)
  ES.CanLiveSearch, ES.CurrentScan = unpack(saved)
  if not ok then error(err, 0) end
end, { state = "scan" })

-- Mismo nombre, otro objeto: en la AH solo hay de otro nivel de objeto (Shadowcraft
-- Bracers de nivel 57 de mazmorra frente a los tuyos de nivel 50). No cuentan como la
-- más barata y la fila lo dice
test("en vivo: los de otro nivel de objeto no cuentan como la más barata", function()
  local ID = 2589
  local hadA = C_AuctionHouse
  C_AuctionHouse = C_AuctionHouse or {}
  local A, CC = C_AuctionHouse, C_Container
  local savedA, savedLink, savedInfo = {}, CC.GetContainerItemLink, GetDetailedItemLevelInfo
  for _, k in ipairs({ "MakeItemKey", "GetNumItemSearchResults", "GetItemSearchResultInfo", "GetNumCommoditySearchResults" }) do savedA[k] = A[k] end
  BAGS[ID] = 1
  local results = {
    { buyoutAmount = 19080, quantity = 1, itemKey = { itemID = ID, itemLevel = 57 } },
    { buyoutAmount = 19995, quantity = 1, itemKey = { itemID = ID, itemLevel = 57 } },
  }
  A.MakeItemKey = function(id) return { itemID = id } end
  A.GetNumCommoditySearchResults = function() return 0 end
  A.GetNumItemSearchResults = function() return #results end
  A.GetItemSearchResultInfo = function(_, i) return results[i] end
  CC.GetContainerItemLink = function() return "|Hitem:" .. ID .. "|h[x]|h" end
  GetDetailedItemLevelInfo = function() return 50 end
  local ok, err = pcall(function()
    expect_eq(ES.LiveMinFromResults(ID), nil, "cuenta los de nivel 57 como la más barata de los tuyos (nivel 50)")
    expect_eq(ES:LiveOtherLevel(ID), 57, "no apunta que en la AH son de otro nivel")
    results[3] = { buyoutAmount = 17000, quantity = 1, itemKey = { itemID = ID, itemLevel = 50 } }
    expect_eq(ES.LiveMinFromResults(ID), 17000, "con uno de tu nivel, la más barata es esa")
  end)
  for _, k in ipairs({ "MakeItemKey", "GetNumItemSearchResults", "GetItemSearchResultInfo", "GetNumCommoditySearchResults" }) do A[k] = savedA[k] end
  C_AuctionHouse = hadA
  CC.GetContainerItemLink, GetDetailedItemLevelInfo = savedLink, savedInfo
  if not ok then error(err, 0) end
end)
