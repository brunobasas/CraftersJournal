-- Casa de Subastas: escanear, precios, historial, compras y vender

local function OpenAH()
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
end

-- Un escaneo cancelado: el chat lleva la cuenta atrás de ese momento; el motivo guardado
-- no, porque el tooltip de Escanear lo enseña después ("Último intento (13:01): …") y ya
-- tiene su propia cuenta atrás, la de ahora: la de entonces se quedaba parada ("en 14:53")
local function CheckCancelSaid(printed, key)
  local text, again = ES.L[key], ES.L["Podrás volver a escanear en %s."]:match("^(.-)%%")
  local said
  for i = printed + 1, #PRINTS do
    if PRINTS[i]:find(text, 1, true) then said = PRINTS[i] end
  end
  expect(said, "el chat no dice «%s»", text)
  expect(said and said:find(again, 1, true), "el chat no dice cuándo se puede volver a escanear: %s", tostring(said))
  local fail = expect(ES:LastScanFail(), "junto al último escaneo no dice que se canceló")
  expect_eq(fail.reason, text, "motivo guardado para el tooltip (sin la cuenta atrás, que se queda parada)")
end

-- (con Auctionator, Escanear lanza su escaneo y el addon lee esas subastas; sin él, lo
-- pide el propio addon: ver Scanner.lua y las pruebas "sin Auctionator" de más abajo)
test("escaneo completo: guarda el precio por unidad más bajo de cada objeto", function()
  InstallAuctionator()
  AUCTIONS = {
    { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 },  -- 25 c/u
    { item = 2318, count = 10, buyout = 300, owner = "Pepe", tl = 4 }, -- 30 c/u
    { item = 2589, count = 20, buyout = 400, owner = "Luis", tl = 3 }, -- 20 c/u
    { item = 2589, count = 1, buyout = 18, owner = "Ana", tl = 2 },    -- 18 c/u
  }
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect_eq(scan.items[2589].minUnit, 18, "Linen Cloth")
  expect_eq(scan.items[2318].quantity, 15, "Light Leather a la venta")
  expect_eq(scan.items[2589].listings, 2, "subastas de Linen Cloth")
  expect_eq(scan.total, 4, "subastas leídas")
  OpenMain()
end, { state = "empty" })

test("el servidor devuelve 0 subastas: no se borra el escaneo bueno", function()
  InstallAuctionator()
  local before = ES.db.scans[ES:RealmKey()]
  AUCTIONS = {}
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "escaneos de Auctionator lanzados")
  expect(ES.db.scans[ES:RealmKey()] == before, "el escaneo vacío sustituyó al bueno")
end, { state = "scan" })

test("no se escanea dos veces en 15 minutos", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "primer escaneo")
  OpenMain()
  ES:RefreshScanButtons()
  expect(ES:GetMainFrame().scanButton._enabled == false, "el botón Escanear se puede pulsar antes de 15 min")
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "pidió otra vez antes de 15 min")
  NOW = NOW + 16 * 60
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, 2, "pasados 15 min no deja escanear")
  RunTimers()
end, { state = "empty" })

-- Sin Auctionator, el escaneo lo pide el propio addon (Scanner:StartOwn). Cuenta las
-- peticiones de escaneo completo al servidor mientras corre `fn`
local function CountFullScanRequests(fn)
  local n, saved = 0, QueryAuctionItems
  QueryAuctionItems = function(...)
    if select(7, ...) then n = n + 1 end
    return saved(...)
  end
  local ok, err = pcall(fn)
  QueryAuctionItems = saved
  if not ok then error(err, 0) end
  return n
end

test("sin Auctionator, Escanear pide el escaneo una vez y lo lee para todas las pestañas", function()
  AUCTIONS = {
    { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 },  -- 25 c/u
    { item = 2589, count = 20, buyout = 400, owner = "Luis", tl = 3 }, -- 20 c/u
  }
  OpenAH()
  local printed = #PRINTS
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  expect_eq(n, 1, "peticiones de escaneo completo")
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect_eq(scan.items[2589].minUnit, 20, "Linen Cloth")
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "el escaneo propio no cuenta para el límite de 15 min")
  local said = table.concat(PRINTS, "\n", printed + 1)
  expect(said:find(ES.L["Escaneo completado: %d subastas, %d objetos distintos."]:sub(1, 10), 1, true),
    "el chat no dice que se completó tu escaneo")
  expect(not said:find("Auctionator", 1, true), "el chat habla de Auctionator sin Auctionator: %s", said)
end, { state = "empty" })

test("sin Auctionator, no se pide otro escaneo dentro de los 15 min del propio", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
    OpenMain()
    ES:RefreshScanButtons()
    expect(ES:GetMainFrame().scanButton._enabled == false, "el botón Escanear se puede pulsar antes de 15 min")
    ES.Scanner:Start()
  end)
  expect_eq(n, 1, "pidió otra vez antes de 15 min")
  NOW = NOW + 16 * 60
  n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  expect_eq(n, 1, "pasados 15 min no deja escanear")
end, { state = "empty" })

test("sin Auctionator, los demás marcos no oyen el aviso mientras llega el escaneo propio", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local other, heard = CreateFrame("Frame"), 0
  other:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
  other:SetScript("OnEvent", function() heard = heard + 1 end)
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no espera el escaneo propio")
  expect(not other._events.AUCTION_ITEM_LIST_UPDATE, "el otro marco sigue apuntado al aviso mientras llega")
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(heard, 0, "veces que el otro marco oyó el aviso del escaneo propio")
  expect(other._events.AUCTION_ITEM_LIST_UPDATE, "el otro marco no vuelve a estar apuntado al acabar")
end, { state = "empty" })

-- (forever-slow-ah-scan) Eran 2 min; el servidor de Forever tarda a veces más en empezar a
-- mandar las subastas: ahora 10 min, como auxForever
test("sin Auctionator, si el servidor no responde en 10 min se deja de esperar y los marcos vuelven a oír", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  AH_RESPONDS = false
  local other = CreateFrame("Frame")
  other:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no espera el escaneo propio")
  RunTimers(300)
  expect(ES.Scanner:IsBusy(), "a los 5 min ya no espera (Forever tarda a veces más de 2 min)")
  RunTimers(310)
  AH_RESPONDS = true
  expect(not ES.Scanner:IsBusy(), "sigue esperando sin respuesta")
  CheckCancelSaid(0, "El servidor no respondió: solo permite un escaneo completo cada 15 min.")
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "sin cuenta atrás tras no responder")
  expect(ES.db.scans[ES:RealmKey()] == nil, "guardó un escaneo sin respuesta")
  expect(other._events.AUCTION_ITEM_LIST_UPDATE, "el otro marco se quedó silenciado")
end, { state = "empty" })

-- (el WoW simulado tiene la AH clásica; la de Forever es la moderna: sin
-- QueryAuctionItems, con C_AuctionHouse.ReplicateItems y las subastas desde el índice 0)
test("sin Auctionator, con la AH moderna (la de Forever) se pide ReplicateItems y se lee", function()
  AUCTIONS = {
    { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 },  -- 25 c/u
    { item = 2589, count = 1, buyout = 18, owner = "Ana", tl = 2 },   -- 18 c/u
  }
  local replicated, got = 0, false
  QueryAuctionItems = nil
  C_AuctionHouse = {
    ReplicateItems = function()
      replicated = replicated + 1
      C_Timer.After(3, function() got = true FireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
    end,
    GetNumReplicateItems = function() return got and #AUCTIONS or 0 end,
    GetReplicateItemInfo = function(i) return GetAuctionItemInfo("list", i + 1) end,
    GetReplicateItemTimeLeft = function(i) return AUCTIONS[i + 1] and AUCTIONS[i + 1].tl - 1 end,
  }
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no espera el escaneo propio")
  RunTimers()
  expect_eq(replicated, 1, "veces que se pidió ReplicateItems")
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect_eq(scan.items[2589].minUnit, 18, "Linen Cloth")
end, { state = "empty" })

-- (forever-slow-ah-scan) Varios jugadores sin Auctionator, 2026-12-15: el escaneo «falla la
-- mitad de las veces». El addon pedía el escaneo y esperaba 2 min; en Forever el servidor
-- tarda a veces más en empezar a mandarlo (auxForever: más de 5 min), y si la AH estaba
-- con otra petición (la búsqueda de la ventana de Blizzard al abrirse...) tiraba la nuestra
local function ModernAH(opts)
  opts = opts or {}
  local ah = { replicated = 0, got = false }
  QueryAuctionItems = nil
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return NOW >= (opts.busyUntil or 0) end,
    ReplicateItems = function()
      ah.replicated = ah.replicated + 1
      local dropped = NOW < (opts.busyUntil or 0) or ah.replicated <= (opts.drops or 0)
      if dropped then
        C_Timer.After(0.1, function() FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") end)
        return
      end
      C_Timer.After(opts.answer or 3, function() ah.got = true FireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
    end,
    GetNumReplicateItems = function() return ah.got and #AUCTIONS or 0 end,
    GetReplicateItemInfo = function(i) return GetAuctionItemInfo("list", i + 1) end,
    GetReplicateItemTimeLeft = function(i) return AUCTIONS[i + 1] and AUCTIONS[i + 1].tl - 1 end,
  }
  return ah
end

test("sin Auctionator, el servidor tarda 4 min en mandar las subastas: se espera y se guarda", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local ah = ModernAH({ answer = 240 })
  OpenAH()
  ES.Scanner:Start()
  RunTimers(200)
  expect(ES.Scanner:IsBusy(), "a los 200 s se dejó de esperar (antes, a los 120 s: «El servidor no respondió»)")
  RunTimers(120)
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect_eq(ah.replicated, 1, "veces que se pidió ReplicateItems")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo que llegó a los 4 min")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect(not ES:LastScanFail(), "dice que el escaneo se canceló")
end, { state = "empty" })

-- (partial-ah-scan) Discord 18-12: con «Precios: tu escaneo · hace 9 min», la Calculadora
-- daba «sin precio» a Dreamfoil y Mountain Silversage y vendía Greater Arcane Elixir al
-- vendedor. El servidor manda las subastas por tandas: si tardaba más de 4 s entre una y
-- otra, se guardaba solo la primera, y ese escaneo a medias sustituía al bueno
local DREAMFOIL, SILVERSAGE, GAE = 13463, 13465, 13454
local function TrancheAH(first, gap)
  local ah = ModernAH()
  local answered
  local replicate = C_AuctionHouse.ReplicateItems
  C_AuctionHouse.ReplicateItems = function()
    replicate()
    answered = NOW + 3
  end
  C_AuctionHouse.GetNumReplicateItems = function()
    if not ah.got then return 0 end
    return NOW < answered + gap and first or #AUCTIONS
  end
  return ah
end

local function ManyAuctions(n)
  AUCTIONS = {}
  for i = 1, n do
    local item = i <= n / 10 and 2318 or ({ DREAMFOIL, SILVERSAGE, GAE })[i % 3 + 1]
    AUCTIONS[i] = { item = item, count = 1, buyout = item == 2318 and 25 or 5000 + i, owner = "Ana", tl = 4 }
  end
end

test("las subastas llegan en dos tandas con 10 s entre medias: se guardan todas", function()
  ManyAuctions(1000)
  ES.db.scans[ES:RealmKey()].total = 1000 -- (el último escaneo, completo)
  TrancheAH(100, 10)
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  local scan = ES.db.scans[ES:RealmKey()]
  expect_eq(scan.total, 1000, "subastas guardadas (100: solo la primera tanda)")
  for _, id in ipairs({ DREAMFOIL, SILVERSAGE, GAE }) do
    expect(scan.items[id] and scan.items[id].minUnit, "el escaneo guardado no tiene precio de %d", id)
  end
  local log = table.concat(ES.db.scanLog or {}, "\n")
  expect(log:find("parece una tanda", 1, true), "el registro no dice que se esperó a la tanda siguiente: %s", log)
end, { state = "scan" })

test("si de verdad hay muchas menos subastas que en el último escaneo, se guardan igual", function()
  ManyAuctions(100)
  ES.db.scans[ES:RealmKey()].total = 1000
  ModernAH()
  OpenAH()
  ES.Scanner:Start()
  RunTimers(20)
  expect(ES.Scanner:IsBusy(), "a los 20 s ya se dio por acabado un escaneo con la décima parte de subastas")
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect_eq(ES.db.scans[ES:RealmKey()].total, 100, "subastas guardadas")
  expect(not ES:LastScanFail(), "dice que el escaneo se canceló")
end, { state = "scan" })

test("sin Auctionator, con la AH ocupada al pulsar Escanear: se pide cuando acepta peticiones", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local opts = {}
  local ah = ModernAH(opts)
  OpenAH()
  opts.busyUntil = NOW + 2 -- (OpenAH adelanta el reloj)
  ES.Scanner:Start()
  expect_eq(ah.replicated, 0, "se pidió con la AH ocupada (la AH la tira sin decir nada)")
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect_eq(ah.replicated, 1, "veces que se pidió ReplicateItems")
  expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  local log = table.concat(ES.db.scanLog or {}, "\n")
  expect(log:find("ocupada con otra petición", 1, true), "el registro no dice que se esperó a la AH: %s", log)
end, { state = "empty" })

test("sin Auctionator, la AH tira la petición del escaneo: se vuelve a pedir", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local ah = ModernAH({ drops = 1 })
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect_eq(ah.replicated, 2, "veces que se pidió ReplicateItems (la primera, tirada)")
  expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
end, { state = "empty" })

test("sin Auctionator, la AH se queda en «ocupada»: se pide igual a los 10 s y como mucho 3 veces", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local opts = {}
  local ah = ModernAH(opts)
  OpenAH()
  opts.busyUntil = NOW + 10000
  ES.Scanner:Start()
  RunTimers(60)
  expect(ah.replicated >= 1, "no se pidió nunca con la AH atascada en «ocupada»")
  expect(ah.replicated <= 3, "se pidió %d veces", ah.replicated)
  expect(ES.Scanner:IsBusy(), "dejó de esperar al minuto")
end, { state = "empty" })

-- Con Auctionator cargado y el modo de escaneo Crafter's Journal: solo Crafter's Journal
test("Auctionator cargado y la opción desactivada: Escanear pide el escaneo propio, sin avisos del modo resumen", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false -- (en modo resumen: con la opción, avisaría)
  ES:SetOption("noAuctionator", false)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  expect(not ES.Scanner.AuctionatorSummaryMode(), "en modo propio, se mira el modo resumen de Auctionator")
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  expect_eq(n, 1, "peticiones de escaneo completo")
  expect_eq(AUCTIONATOR_FULL_SCANS, nil, "se lanzó el escaneo de Auctionator")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  -- Su escaneo resumido (su autoscan al abrir la AH) no avisa de nada
  ES.Scanner:OnAuctionatorSummaryScan()
  local said = table.concat(PRINTS, "\n", printed + 1)
  expect(said:find(ES.L[" (con el escaneo de Crafter's Journal)"], 1, true), "el chat no dice que fue el escaneo de Crafter's Journal: %s", said)
  local summary = ES.L["Auctionator ha hecho un escaneo en modo resumen, que Crafter's Journal no usa (solo trae el precio mínimo de cada objeto). Para actualizar el addon, pulsa Escanear en Crafter's Journal, o activa en las opciones de Auctionator «%s»."]:match("^(.-)%%")
  expect(not said:find(summary, 1, true), "avisa del modo resumen de Auctionator en modo propio")
end, { state = "empty" })

test("Auctionator cargado y la opción desactivada: el escaneo propio apunta la cuenta de 15 min de Auctionator", function()
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local frameRef = Auctionator.State.FullScanFrameRef
  expect(frameRef:CanInitiate(), "Auctionator ya esperaba antes de escanear")
  local t = time()
  ES.Scanner:Start()
  RunTimers()
  expect_eq(Auctionator.SavedState.TimeOfLastReplicateScan, t, "hora apuntada en Auctionator")
  expect(not frameRef:CanInitiate(), "tras el escaneo propio, Auctionator deja otro escaneo completo")
  NOW = NOW + 16 * 60
  expect(frameRef:CanInitiate(), "pasados 15 min, Auctionator sigue esperando")
  -- Un Auctionator sin esa cuenta: sin errores
  Auctionator.SavedState = nil
  ES.Scanner:Start()
  RunTimers()
end, { state = "empty" })

-- hooksecurefunc como el del juego (el WoW simulado no lo tiene): llama a la original y
-- luego al gancho; y los ganchos del escáner, puestos
local function EnableHooks()
  hooksecurefunc = function(a, b, c)
    local tbl, name, fn = a, b, c
    if type(a) == "string" then tbl, name, fn = _G, a, b end
    local orig = tbl[name]
    tbl[name] = function(...)
      local r = { orig(...) }
      fn(...)
      return unpack(r)
    end
  end
  ES.Scanner.hookedQuery, ES.Scanner.hookedReplicate = nil, nil
  ES.Scanner:InstallHooks()
end

test("solo CJ con Auctionator cargado: el escaneo que pide Auctionator por su cuenta no se lee", function()
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  -- Su botón o su autoscan (sin ganchos, se sigue a mano como haría el gancho)
  Auctionator.State.FullScanFrameRef:InitiateScan()
  ES.Scanner:OnForeignScan("legacy")
  expect(not ES.Scanner:IsBusy(), "se lee el escaneo de Auctionator en modo propio")
  RunTimers()
  expect(ES.db.scans[ES:RealmKey()] == nil, "se guardó el escaneo de Auctionator en modo propio")
  expect_eq(#PRINTS, printed, "escribe en el chat por el escaneo de Auctionator")
  -- Pero cuenta para los 15 min (el servidor no contestará a otro)
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "el escaneo de Auctionator no cuenta para los 15 min")
end, { state = "empty" })

test("solo CJ con Auctionator cargado, con los ganchos del juego: su escaneo no se lee, el propio sí", function()
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  EnableHooks()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  Auctionator.State.FullScanFrameRef:InitiateScan() -- (el gancho de QueryAuctionItems lo ve)
  expect(not ES.Scanner:IsBusy(), "el gancho sigue el escaneo de Auctionator en modo propio")
  RunTimers()
  expect(ES.db.scans[ES:RealmKey()] == nil, "se guardó el escaneo de Auctionator en modo propio")
  expect(ES.db.lastFullScan["otro addon"], "el escaneo de Auctionator no cuenta para los 15 min")
  -- Pasados los 15 min, el botón del addon pide el suyo y ese sí se lee (el gancho no lo
  -- toma por el de otro addon)
  NOW = NOW + 16 * 60
  ES.db.lastFullScan = {}
  local scans = AUCTIONATOR_FULL_SCANS
  ES.Scanner:Start()
  RunTimers()
  expect_eq(AUCTIONATOR_FULL_SCANS, scans, "Escanear lanzó el de Auctionator")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo propio")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect(ES.db.lastFullScan["otro addon"] == nil, "el gancho tomó el escaneo propio por el de otro addon")
end, { state = "empty" })

test("modo Auctionator, con los ganchos del juego: Escanear lanza el suyo una vez y se lee como tuyo", function()
  InstallAuctionator()
  EnableHooks()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  expect_eq(n, 1, "peticiones")
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "escaneos de Auctionator")
  expect(ES.db.scans[ES:RealmKey()], "no se guardó")
  expect(table.concat(PRINTS, "\n", printed + 1):find(ES.L[" (con el escaneo de Auctionator)"], 1, true), "el chat no dice que fue con Auctionator")
end, { state = "empty" })

-- Otro addon engancha la misma función después (ForeverForge_Auction engancha
-- ReplicateItems al cargar): al abrir la AH el addon vuelve a enganchar, y su gancho de
-- antes sigue en la cadena. Cada petición se oía dos veces, y una más por cada apertura
test("ganchos: con otro addon enganchado después, cada petición se oye una vez aunque abras la AH varias veces", function()
  InstallAuctionator()
  EnableHooks()
  C_AuctionHouse = { ReplicateItems = function() end, GetNumReplicateItems = function() return 0 end }
  ES.Scanner.hookedReplicate = nil
  ES.Scanner:InstallHooks()
  -- (ForeverForge_Auction y su gancho: cambia las dos funciones)
  hooksecurefunc(C_AuctionHouse, "ReplicateItems", function() end)
  hooksecurefunc("QueryAuctionItems", function() end)
  for _ = 1, 3 do ES.Scanner:InstallHooks() end -- (tres aperturas de la AH)
  local heard = {}
  local saved = ES.Scanner.OnForeignScan
  ES.Scanner.OnForeignScan = function(_, api) heard[api] = (heard[api] or 0) + 1 end
  local ok, err = pcall(function()
    C_AuctionHouse.ReplicateItems()
    QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  end)
  ES.Scanner.OnForeignScan = saved
  if not ok then error(err, 0) end
  expect_eq(heard.modern, 1, "veces que se oyó una petición de ReplicateItems")
  expect_eq(heard.legacy, 1, "veces que se oyó una petición de QueryAuctionItems")
end, { state = "empty" })

-- Comentario en CurseForge: en modo Auctionator, «a los 1-2 min dice que el servidor no
-- respondió» y no era el límite de 15 min. Si las subastas llegan y la lista se vacía
-- antes de leerla (otro addon pide otro escaneo completo a la vez), se esperaba hasta los
-- 120 s y se culpaba al servidor
-- (stuck-ah-scan) Bruno, 2026-12-09: «se queda escaneando forever» en «Other addon · 5%»
-- (ForeverForge_Auction escanea a los 3 s de abrir la AH). Si las subastas empiezan a
-- llegar pero su número no se queda quieto, no había límite: se espera como mucho 5 min,
-- se deja con un aviso y el registro dice cómo iba
test("las subastas llegan y su número no se queda quieto: se deja a los 5 min, no se espera para siempre", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local n = 0
  QueryAuctionItems = nil
  C_AuctionHouse = {
    ReplicateItems = function() end,
    GetNumReplicateItems = function() n = n + 1 return n end, -- (cambia en cada consulta)
    GetReplicateItemInfo = function(i) return GetAuctionItemInfo("list", i + 1) end,
    GetReplicateItemTimeLeft = function(i) return AUCTIONS[i + 1] and AUCTIONS[i + 1].tl - 1 end,
  }
  OpenAH()
  local printed = #PRINTS
  C_AuctionHouse.ReplicateItems()
  ES.Scanner:OnForeignScan("modern", "ForeverForge_Auction")
  expect(ES.Scanner:IsBusy(), "no sigue el escaneo de otro addon")
  RunTimers(200)
  expect(ES.Scanner:IsBusy(), "se dejó antes de tiempo")
  RunTimers(200)
  expect(not ES.Scanner:IsBusy(), "a los 400 s sigue esperando: se quedaría así para siempre")
  local log = table.concat(ES.db.scanLog or {}, "\n")
  expect(log:find("esperando 30 s:", 1, true), "el registro no dice cómo iba la espera: %s", log)
  expect(log:find("no dejan de cambiar", 1, true), "el registro no dice por qué se dejó: %s", log)
  expect(ES.db.scans[ES:RealmKey()] == nil, "guardó un escaneo a medias")
  expect(not ES:GetMainFrame() or not tostring(ES:GetMainFrame().scanButton:GetText()):find("%%"), "el botón sigue con el %%")
end, { state = "empty" })

test("las subastas llegan y la lista se vacía: se deja pronto y no se culpa al servidor", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local got = false
  QueryAuctionItems = nil
  C_AuctionHouse = {
    ReplicateItems = function()
      C_Timer.After(3, function() got = true FireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
      C_Timer.After(5, function() got = false end) -- (la vacía otra petición)
    end,
    GetNumReplicateItems = function() return got and #AUCTIONS or 0 end,
    GetReplicateItemInfo = function(i) return GetAuctionItemInfo("list", i + 1) end,
    GetReplicateItemTimeLeft = function(i) return AUCTIONS[i + 1] and AUCTIONS[i + 1].tl - 1 end,
  }
  OpenAH()
  local printed = #PRINTS
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no espera el escaneo")
  RunTimers(20)
  expect(not ES.Scanner:IsBusy(), "con la lista vacía, sigue esperando (hasta los 10 min)")
  CheckCancelSaid(printed, "Las subastas empezaron a llegar, pero la lista se vació antes de poder leerla: quizá otro addon pidió otro escaneo completo a la vez.")
  local server = ES.L["El servidor no respondió: solo permite un escaneo completo cada 15 min."]
  expect(not table.concat(PRINTS, "\n", printed + 1):find(server, 1, true), "culpa al servidor, que sí respondió")
  expect(ES.db.scans[ES:RealmKey()] == nil, "guardó un escaneo vacío")
end, { state = "empty" })

test("solo CJ: el escaneo completo de otro addon (no Auctionator) se sigue leyendo", function()
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  -- (ForeverForge u otro: Auctionator no está escaneando)
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  expect(ES.Scanner:IsBusy(), "no se sigue el escaneo de otro addon")
  RunTimers()
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo de otro addon")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
end, { state = "empty" })

test("sin Auctionator, con la API clásica sin permiso del servidor no se pide nada", function()
  local can = CanSendAuctionQuery
  CanSendAuctionQuery = function() return true, false end
  OpenAH()
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  CanSendAuctionQuery = can
  expect_eq(n, 0, "peticiones de escaneo completo")
  expect(not ES.Scanner:IsBusy(), "se quedó escaneando")
  expect(table.concat(PRINTS, "\n"):find(ES.L["El servidor aún no permite un escaneo completo (quizá otro addon escaneó hace poco). Inténtalo más tarde."], 1, true),
    "el chat no dice que el servidor aún no deja")
end, { state = "empty" })

test("con Auctionator sin su marco de escaneo aún: en gris y no se lanza nada", function()
  InstallAuctionator()
  Auctionator.State.FullScanFrameRef = nil -- (lo crea al abrirse la AH)
  OpenAH()
  OpenMain()
  ES:RefreshScanButtons()
  expect(ES:GetMainFrame().scanButton._enabled == false, "el botón Escanear se puede pulsar")
  -- (con Auctionator nunca se pide un escaneo propio, tampoco si aún no está listo)
  local n = CountFullScanRequests(function()
    ES.Scanner:Start()
    RunTimers()
  end)
  expect_eq(n, 0, "el addon pidió su propio escaneo con Auctionator cargado")
  expect(not ES.Scanner:IsBusy(), "se quedó escaneando")
  expect(table.concat(PRINTS, "\n"):find(ES.L["Auctionator aún no está listo para escanear: espera un momento o vuelve a abrir la AH."], 1, true),
    "el chat no dice que espere a Auctionator")
end, { state = "empty" })

test("el escaneo automático de Auctionator se lee y pone la cuenta atrás", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  -- Auctionator lo pide por su cuenta al abrir la AH (el gancho de QueryAuctionItems)
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  expect(ES.Scanner:IsBusy(), "no sigue el escaneo de Auctionator")
  RunTimers()
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "no cuenta para el límite de 15 min")
  for i = printed + 1, #PRINTS do
    expect(not PRINTS[i]:find(ES.L["Escaneo completado: %d subastas, %d objetos distintos."]:sub(1, 10), 1, true),
      "el escaneo automático escribió en el chat: %s", PRINTS[i])
  end
end, { state = "empty" })

test("modo Auctionator: el escaneo que Auctionator pide por su cuenta dice Auctionator, no «otro addon»", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  Auctionator.State.FullScanFrameRef:InitiateScan() -- (su botón: marca «en curso» y lo pide)
  ES.Scanner:OnForeignScan("legacy")
  expect(ES.Scanner:IsBusy(), "no sigue el escaneo de Auctionator")
  expect_eq(ES.Scanner.source, "auctionator", "de quién es el escaneo")
  local other = ES.L["Leyendo el escaneo que pidió otro addon... %d s"]:match("^(.-)%.%.%.")
  RunTimers(2)
  expect(not tostring(ES.Scanner.statusText):find(other, 1, true), "el estado dice otro addon: %s", tostring(ES.Scanner.statusText))
  RunTimers()
  expect(tostring(ES.Scanner.statusText):find(ES.L[" (con el escaneo de Auctionator)"], 1, true),
    "al acabar no dice que fue el de Auctionator: %s", tostring(ES.Scanner.statusText))
end, { state = "empty" })

-- Cambiar de modo con un escaneo en curso: el del otro modo no se guarda (antes, el de
-- Auctionator se guardaba en modo Crafter's Journal y al revés)
test("cambiar a Crafter's Journal con el escaneo de Auctionator en curso: no se guarda", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy() and ES.Scanner.source == "auctionator", "no sigue el escaneo de Auctionator")
  ES:SetOption("noAuctionator", false)
  expect(not ES.Scanner:IsBusy(), "sigue leyendo el escaneo de Auctionator en modo Crafter's Journal")
  RunTimers()
  expect(ES.db.scans[ES:RealmKey()] == nil, "se guardó el escaneo de Auctionator en modo Crafter's Journal")
  local said = table.concat(PRINTS, "\n", printed + 1)
  expect(said:find(ES.L["Has cambiado el modo de escaneo: el escaneo en curso no se guarda."], 1, true), "el chat no lo dice: %s", said)
end, { state = "empty" })

test("cambiar a Auctionator con el escaneo propio en curso: no se guarda y los marcos vuelven a oír", function()
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local other = CreateFrame("Frame")
  other:RegisterEvent("AUCTION_ITEM_LIST_UPDATE")
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy() and ES.Scanner.source == "own", "no espera el escaneo propio")
  ES:SetOption("noAuctionator", true)
  expect(not ES.Scanner:IsBusy(), "sigue leyendo el escaneo propio en modo Auctionator")
  expect(other._events.AUCTION_ITEM_LIST_UPDATE, "el otro marco se quedó silenciado")
  RunTimers()
  expect(ES.db.scans[ES:RealmKey()] == nil, "se guardó el escaneo propio en modo Auctionator")
end, { state = "empty" })

test("cambiar de modo a mitad de guardar el escaneo del otro modo: tampoco se guarda", function()
  InstallAuctionator()
  -- 400 objetos y sin debugprofilestop: el resumen va por tandas de 300 (varios fotogramas)
  AUCTIONS = {}
  for i = 1, 400 do AUCTIONS[i] = { item = 100000 + i, count = 1, buyout = 100, owner = "Ana", tl = 4 } end
  local savedProfile = debugprofilestop
  debugprofilestop = nil
  local ok, err = pcall(function()
    OpenAH()
    ES.Scanner:Start()
    -- Un temporizador cada vez, hasta que esté guardando
    for _ = 1, 200 do
      if ES.Scanner.state == "saving" then break end
      table.sort(TIMERS, function(a, b) return a.at < b.at end)
      local t = table.remove(TIMERS, 1)
      if not t then break end
      if t.at > NOW then NOW = t.at end
      t.f()
    end
    expect_eq(ES.Scanner.state, "saving", "el escaneo no llegó a guardarse por tandas")
    ES:SetOption("noAuctionator", false)
    expect(not ES.Scanner:IsBusy(), "sigue guardando el escaneo de Auctionator en modo Crafter's Journal")
    RunTimers()
    expect(ES.db.scans[ES:RealmKey()] == nil, "se guardó el escaneo de Auctionator en modo Crafter's Journal")
  end)
  debugprofilestop = savedProfile
  if not ok then error(err, 0) end
end, { state = "empty" })

test("cambiar de modo con el escaneo de otro addon (no Auctionator) en curso: se sigue leyendo", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil) -- (ForeverForge, por ejemplo)
  ES.Scanner:OnForeignScan("legacy")
  expect(ES.Scanner:IsBusy() and ES.Scanner.source == "other", "no sigue el escaneo de otro addon")
  ES:SetOption("noAuctionator", false)
  expect(ES.Scanner:IsBusy(), "se canceló el escaneo de otro addon al cambiar de modo")
  RunTimers()
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo de otro addon")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
end, { state = "empty" })

test("con Auctionator, si el servidor no responde en 10 min se deja de esperar", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  AH_RESPONDS = false
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no espera el escaneo de Auctionator")
  RunTimers(300)
  expect(ES.Scanner:IsBusy(), "a los 5 min ya no espera (los reinos llenos tardan)")
  RunTimers(310)
  AH_RESPONDS = true
  expect(not ES.Scanner:IsBusy(), "sigue esperando sin respuesta")
  CheckCancelSaid(0, "El servidor no respondió: solo permite un escaneo completo cada 15 min.")
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "sin cuenta atrás tras no responder")
  expect(ES.db.scans[ES:RealmKey()] == nil, "guardó un escaneo sin respuesta")
end, { state = "empty" })

test("tu escaneo a medio leer al cerrar la AH: cuenta atrás en el chat, no en el motivo guardado", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local printed = #PRINTS
  ES.Scanner:Start()
  RunTimers(5)
  expect(ES.Scanner:IsBusy(), "el addon ya terminó de leer: la prueba no cierra a medio leer")
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  CheckCancelSaid(printed, "Has cerrado la Casa de Subastas; escaneo cancelado. Déjala abierta hasta que termine.")
end, { state = "empty" })

-- GitHub: «último escaneo hace X h» justo después de escanear con Auctionator y cerrar la
-- AH. Auctionator ya tenía las subastas, pero el addon aún las leía: al cerrar se
-- cancelaba sin decir nada y la cabecera seguía con la hora del escaneo anterior
local CLOSED_MID_READ = "Has cerrado la Casa de Subastas antes de que Crafter's Journal terminara de leer el escaneo: sus precios no se han guardado. Déjala abierta hasta que termine (el botón Escanear muestra el progreso)."
local function CloseAHNow()
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
end

test("escaneo de Auctionator a medio leer al cerrar la AH: lo dice en el chat y junto al último escaneo", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local before = ES.db.scans[ES:RealmKey()]
  OpenMain()
  OpenAH()
  local printed = #PRINTS
  -- Auctionator lo pide por su cuenta (su botón Escanear o su escaneo automático)
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  RunTimers(5) -- (las subastas llegan a los 3 s; el addon las lee cuando dejan de llegar)
  expect(ES.Scanner:IsBusy(), "el addon ya terminó de leer: la prueba no cierra a medio leer")
  CloseAHNow()
  expect(not ES.Scanner:IsBusy(), "sigue leyendo con la AH cerrada")
  expect(ES.db.scans[ES:RealmKey()] == before, "guardó un escaneo a medio leer")
  CheckCancelSaid(printed, CLOSED_MID_READ)
  ES:UpdateLastScan()
  local head = ES:GetMainFrame().lastScan:GetText()
  expect(head:find(ES.L["Cancelado"] .. ES.SEP, 1, true) and head:find(ES.L["tu escaneo"], 1, true),
    "la cabecera dice «%s» y no que se canceló con tu escaneo al lado", tostring(head))
end, { state = "scan" })

-- Con Auctionator y el botón Escanear oculto, la cabecera solo decía «Último escaneo» o
-- «Cancelado»: no se veía que escaneaba. Ahora dice el % como el botón de encima de la AH
test("botón Escanear oculto: la cabecera dice que escanea y el %", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES:SetOption("noScanButtons", false) -- (oculto en las opciones)
  local main = OpenMain()
  OpenAH()
  expect(not main.scanButton:IsShown(), "el botón de la cabecera se ve: la prueba no prueba nada")
  local scanning = ES.L["Escaneando la AH... %d%%"]:match("^(.-)%%")
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil) -- (el escaneo de Auctionator)
  ES.Scanner:OnForeignScan("legacy")
  RunTimers(2)
  expect(ES.Scanner:IsBusy(), "ya no escanea: la prueba llega tarde")
  local text = main.lastScan:GetText() or ""
  expect(text:find(scanning, 1, true) and text:find("%d+%%"), "mientras escanea, la cabecera dice «%s»", text)
  -- (1 subasta frente a las miles del escaneo de antes: parece una tanda y se espera 30 s
  -- quieta antes de leerla, partial-ah-scan)
  RunTimers(40)
  expect(not ES.Scanner:IsBusy(), "el escaneo no acaba")
  text = main.lastScan:GetText() or ""
  expect(text:find(ES.L["tu escaneo"], 1, true), "al acabar, la cabecera dice «%s»", text)
end, { state = "scan" })

-- Tras un /reload justo después de escanear, al abrir la AH Auctionator (u otro addon)
-- pide su escaneo automático: dentro del límite de 15 min el servidor no responde. El
-- addon se quedaba "escaneando" 2 min y reiniciaba la cuenta atrás desde esa petición
test("escaneo de otro addon dentro del límite de 15 min: no se espera ni mueve la cuenta atrás", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  local last = time() - 60 -- (el escaneo de antes del /reload, guardado)
  ES.db.lastFullScan = { ["otro addon"] = last }
  OpenAH()
  local wait = ES.Scanner:SecondsUntilNextScan()
  expect(wait > 0, "la prueba espera el límite de 15 min activo")
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  expect(not ES.Scanner:IsBusy(), "espera un escaneo que el servidor no va a mandar")
  expect_eq(ES.db.lastFullScan["otro addon"], last, "la cuenta atrás se reinició con una petición ignorada")
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "se quedó escaneando")
end, { state = "scan" })

-- Un error al leer las subastas (datos raros del servidor, p. ej. justo tras un /reload)
-- rompía la cadena de pasos y el escaneo se quedaba "ocupado" para siempre: no se podía
-- volver a escanear ni anunciar. Ahora se apunta y se cancela
test("un error al leer las subastas no deja el escaneo bloqueado", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenAH()
  local read = ES.Scanner.ReadAuction
  ES.Scanner.ReadAuction = function() error("subasta rota") end
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  RunTimers()
  ES.Scanner.ReadAuction = read
  expect(not ES.Scanner:IsBusy(), "el escaneo se quedó ocupado tras el error")
  -- (el error se apunta: aquí es el esperado, no un fallo de la prueba)
  local found = false
  for i = #RECORDED_ERRORS, 1, -1 do
    if RECORDED_ERRORS[i]:find("subasta rota", 1, true) then found = true table.remove(RECORDED_ERRORS, i) end
  end
  expect(found, "no se apuntó el error del escaneo")
end, { state = "empty" })

test("escaneo de otro addon sin respuesta aún al cerrar la AH: nada en el chat", function()
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  AH_RESPONDS = false
  OpenAH()
  local printed = #PRINTS
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  RunTimers(5)
  CloseAHNow()
  AH_RESPONDS = true
  expect(not ES.Scanner:IsBusy(), "sigue esperando con la AH cerrada")
  expect_eq(#PRINTS, printed, "escribió en el chat por un escaneo que no llegó a empezar")
  expect(not ES:LastScanFail(), "marca cancelado un escaneo que no llegó a empezar")
end, { state = "scan" })

test("con Auctionator, Escanear lanza su escaneo y el addon lo lee para todas las pestañas", function()
  InstallAuctionator()
  AUCTIONS = {
    { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 },
    { item = 2589, count = 20, buyout = 400, owner = "Luis", tl = 3 },
  }
  OpenAH()
  local own = 0
  local saved = QueryAuctionItems
  QueryAuctionItems = function(...) if not AUCTIONATOR_FULL_SCANS then own = own + 1 end return saved(...) end
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "escaneos de Auctionator lanzados")
  expect_eq(own, 0, "el addon pidió su propio escaneo además del de Auctionator")
  RunTimers()
  QueryAuctionItems = saved
  expect(not ES.Scanner:IsBusy(), "no termina de leer el escaneo de Auctionator")
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather, del escaneo de Auctionator")
  expect(table.concat(PRINTS, "\n"):find(ES.L[" (con el escaneo de Auctionator)"], 1, true), "el chat no dice que fue con Auctionator")
  -- Y cuenta para el límite de 15 min
  expect(ES.Scanner:SecondsUntilNextScan() > 0, "el escaneo de Auctionator no cuenta para el límite")
end, { state = "empty" })

test("con Auctionator, Escanear en gris si Auctionator aún no deja otro escaneo", function()
  InstallAuctionator()
  AUCTIONATOR_WAITING = true
  OpenAH()
  OpenMain()
  ES:RefreshScanButtons()
  expect(ES:GetMainFrame().scanButton._enabled == false, "el botón Escanear se puede pulsar")
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, nil, "lanzó el escaneo de Auctionator sin poder")
  expect(not ES.Scanner:IsBusy(), "se quedó escaneando")
end, { state = "empty" })

-- CurseForge: con los botones del addon ocultos, el botón Escanear de Auctionator no
-- actualizaba nada. Con la AH moderna, su botón y su autoscan hacen por defecto un
-- escaneo en modo resumen (solo mínimo y unidades), que el addon no usa: el addon solo
-- usa escaneos completos, lo detecta, enseña sus botones y avisa
test("modo resumen de Auctionator: se detecta por su configuración", function()
  local Summary = ES.Scanner.AuctionatorSummaryMode
  expect(type(Summary) == "function", "no hay Scanner.AuctionatorSummaryMode")
  expect(not Summary(), "sin Auctionator, en modo resumen")
  InstallAuctionator()
  expect(not Summary(), "Auctionator en modo completo, tomado por resumen")
  AUCTIONATOR_REPLICATE = false
  expect(Summary(), "Auctionator por defecto (resumen) no se detecta")
  -- AH clásica (sin IncrementalScan.Events): su botón siempre hace el completo
  Auctionator.IncrementalScan = {}
  expect(not Summary(), "con la AH clásica, en modo resumen")
  Auctionator.IncrementalScan = { Events = {} }
  -- Sin su API de configuración, o si da error: como antes
  local get = Auctionator.Config.Get
  Auctionator.Config.Get = nil
  expect(not Summary(), "sin Config.Get, en modo resumen")
  Auctionator.Config.Get = function() error("Auctionator: error simulado") end
  expect(not Summary(), "con Config.Get que falla, en modo resumen")
  Auctionator.Config = nil
  expect(not Summary(), "sin Config, en modo resumen")
  Auctionator.Config = { Options = {}, Get = get }
  expect(not Summary(), "sin la opción REPLICATE_SCAN, en modo resumen")
end, { state = "empty" })

-- Las líneas del tooltip de un botón (la 1, el título)
local function TooltipLines(button)
  local lines = {}
  local add = GameTooltip.AddLine
  GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
  button._scripts.OnEnter(button)
  GameTooltip.AddLine = add
  return lines
end

-- Quien escondió los botones de escanear: si con Auctionator no se puede actualizar el
-- addon (en modo resumen), salen en gris y el tooltip dice lo que falta
local LOCKED_SUMMARY = "Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Activa en las opciones de Auctionator «%s», o desmarca «Esconder el botón Escanear» en las opciones de Crafter's Journal."
local function ExpectLocked(button, text, where)
  expect(button:IsShown(), "%s: sigue oculto", where)
  expect(button._enabled == false, "%s: se puede pulsar", where)
  local lines = TooltipLines(button)
  expect_eq(lines[2], text, where .. ": lo primero del tooltip")
end

test("modo resumen de Auctionator: con los botones ocultos en las opciones, salen en gris con lo que falta", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false
  ES:SetOption("noScanButtons", false) -- (ocultos en las opciones)
  local main = OpenMain()
  OpenAH()
  local header = main.scanButton
  local button = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  local text = string.format(ES.L[LOCKED_SUMMARY], "Use alternate slower scan mode by default")
  ExpectLocked(header, text, "botón de la cabecera")
  -- (el de encima de la AH no va con la opción: a la vista y pulsable, abre el addon)
  expect(button:IsShown() and button._enabled == true, "el botón de encima de la AH, escondido o en gris")
  -- (y el «usa este botón» del modo resumen no sale: no se puede pulsar)
  local used = ES.L["Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Usa este botón, o activa en las opciones de Auctionator «%s»."]:match("^(.-)%%")
  expect(not table.concat(TooltipLines(header), "\n"):find(used, 1, true), "el tooltip en gris dice que uses el botón")
  expect_eq(ES.db.noScanButtons, true, "se cambió la opción guardada")
  -- Al volver a activar la opción, normales: se pueden pulsar
  ES:SetOption("noScanButtons", true)
  expect(header._enabled == true, "con la opción activada, el botón de la cabecera sigue en gris")
  expect(button._enabled == true, "con la opción activada, el botón de encima de la AH sigue en gris")
  ES:SetOption("noScanButtons", false)
  expect(header._enabled == false, "al ocultarlos otra vez, el botón de la cabecera no se pone en gris")
  -- Auctionator en modo completo (su casilla marcada): al volver a abrir la AH, la opción manda
  AUCTIONATOR_REPLICATE = true
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  OpenAH()
  expect(not header:IsShown(), "con Auctionator en modo completo, el botón de la cabecera sale aunque esté oculto")
  expect(button:IsShown(), "con el botón Escanear escondido, se fue también el de encima de la AH")
  -- Y al revés con la ventana del addon cerrada: al abrirla, el de la cabecera sigue el modo
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  main:Hide()
  AUCTIONATOR_REPLICATE = false
  OpenMain()
  expect(header:IsShown(), "al abrir el addon, el botón de la cabecera no sigue el modo de Auctionator")
end, { state = "empty" })

test("modo resumen de Auctionator: con los botones a la vista, se pueden pulsar como siempre", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false
  local main = OpenMain()
  OpenAH()
  expect(main.scanButton._enabled == true, "el botón de la cabecera, en gris")
  expect(CraftersJournalAHButton._enabled == true, "el botón de encima de la AH, en gris")
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "Escanear no pidió el escaneo completo de Auctionator")
  RunTimers()
end, { state = "empty" })

test("sin Auctionator, el botón Escanear se puede pulsar y su tooltip no pide instalarlo", function()
  local main = OpenMain()
  OpenAH()
  local button = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect(main.scanButton._enabled == true, "el botón de la cabecera, en gris sin Auctionator")
  expect(button._enabled == true, "el botón de encima de la AH, en gris sin Auctionator")
  expect_eq(button:GetText(), ES.L["Crafter's Journal: Escanear"], "texto del botón de encima de la AH")
  for _, b in ipairs({ main.scanButton, button }) do
    local tip = table.concat(TooltipLines(b), "\n")
    expect(not tip:find("Auctionator", 1, true), "el tooltip habla de Auctionator sin él: %s", tip)
  end
end, { state = "empty" })

test("sin Auctionator: con los botones ocultos en las opciones, se ven y se pueden pulsar", function()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES:SetOption("noScanButtons", false) -- (ocultos en las opciones)
  local main = OpenMain()
  OpenAH()
  local button = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect(main.scanButton:IsShown(), "sin Auctionator, el botón de la cabecera sigue oculto")
  expect(button:IsShown(), "sin Auctionator, el botón de encima de la AH sigue oculto")
  expect(main.scanButton._enabled == true, "sin Auctionator, el botón de la cabecera en gris")
  expect(button._enabled == true, "sin Auctionator, el botón de encima de la AH en gris")
  expect_eq(ES.db.noScanButtons, true, "se cambió la opción guardada")
  -- Y escanea: lo pide el addon
  button._scripts.OnClick(button)
  RunTimers()
  local scan = expect(ES.db.scans[ES:RealmKey()], "el botón de encima de la AH no escaneó")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
end, { state = "empty" })

test("Auctionator cargado y la opción desactivada: los botones ocultos se ven, se pulsan y dicen que escanea CJ", function()
  InstallAuctionator() -- (en modo completo: con la opción, los ocultos no se verían)
  ES:SetOption("noScanButtons", false)
  ES:SetOption("noAuctionator", false)
  local main = OpenMain()
  OpenAH()
  local button = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect(main.scanButton:IsShown() and button:IsShown(), "los botones ocultos no se ven en modo propio")
  expect(main.scanButton._enabled == true and button._enabled == true, "los botones en gris en modo propio")
  local tip = table.concat(TooltipLines(main.scanButton), "\n")
  expect(tip:find(ES.L["El escaneo lo pide Crafter's Journal."], 1, true), "el tooltip no dice quién escanea: %s", tip)
  -- Al volver a activarla: los ocultos se esconden y el tooltip dice Auctionator
  ES:SetOption("noAuctionator", true)
  expect(not main.scanButton:IsShown(), "con Auctionator en modo completo, los ocultos se ven")
  ES:SetOption("noScanButtons", true)
  tip = table.concat(TooltipLines(main.scanButton), "\n")
  expect(tip:find(ES.L["Con Auctionator: el escaneo lo hace Auctionator (así guarda su historial de precios) y el addon lee esos mismos datos para todas las pestañas."], 1, true),
    "con la opción activada, el tooltip no dice que escanea Auctionator: %s", tip)
  ES.Scanner:Start()
  expect_eq(AUCTIONATOR_FULL_SCANS, 1, "con la opción activada, no se lanza el escaneo de Auctionator")
  RunTimers()
end, { state = "empty" })

-- Avisos del addon en el chat que contienen `text`
local function PrintsWith(text)
  local n = 0
  for _, line in ipairs(PRINTS) do if line:find(text, 1, true) then n = n + 1 end end
  return n
end

test("modo resumen de Auctionator: su escaneo no se usa y se avisa una vez por sesión", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false
  AUCTIONATOR_L_CONFIG_ALTERNATE_SCAN = "Modo de escaneo alternativo"
  -- (un hooksecurefunc mínimo, como el del juego, solo en esta prueba)
  hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
  end
  local before = ES.db.scans[ES:RealmKey()]
  local wait = ES.Scanner:SecondsUntilNextScan()
  OpenMain()
  OpenAH()
  RunTimers()
  local frame = Auctionator.State.IncrementalScanFrameRef
  local warning = ES.L["Auctionator ha hecho un escaneo en modo resumen, que Crafter's Journal no usa (solo trae el precio mínimo de cada objeto). Para actualizar el addon, pulsa Escanear en Crafter's Journal, o activa en las opciones de Auctionator «%s»."]
  local text = string.format(warning, AUCTIONATOR_L_CONFIG_ALTERNATE_SCAN)
  -- Su botón Escanear (o su autoscan) lanza el resumen: el gancho avisa, una vez
  frame:InitiateScan()
  RunTimers()
  expect_eq(AUCTIONATOR_SUMMARY_SCANS, 1, "escaneos resumidos de Auctionator")
  expect_eq(PrintsWith(text), 1, "avisos en el chat tras el primer escaneo resumido")
  frame:InitiateScan()
  ES.Scanner:OnAuctionatorSummaryScan()
  RunTimers()
  expect_eq(PrintsWith(text), 1, "el aviso se repite en la misma sesión")
  -- Y el escaneo guardado, el límite de 15 min y el estado no cambian
  expect(ES.db.scans[ES:RealmKey()] == before, "el escaneo resumido cambió el escaneo guardado")
  expect_eq(ES.Scanner:SecondsUntilNextScan(), wait, "el escaneo resumido cuenta para el límite de 15 min")
  expect(not ES.Scanner:IsBusy(), "el addon se puso a leer el escaneo resumido")
end)

test("modo resumen de Auctionator: con los botones ocultos, el aviso del chat no dice que pulses Escanear", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false
  ES:SetOption("noScanButtons", false)
  OpenMain()
  OpenAH()
  ES.Scanner:OnAuctionatorSummaryScan()
  local text = string.format(ES.L[LOCKED_SUMMARY], "Use alternate slower scan mode by default")
  expect_eq(PrintsWith(text), 1, "avisos en el chat con lo que falta activar")
  local press = ES.L["Auctionator ha hecho un escaneo en modo resumen, que Crafter's Journal no usa (solo trae el precio mínimo de cada objeto). Para actualizar el addon, pulsa Escanear en Crafter's Journal, o activa en las opciones de Auctionator «%s»."]:match("^(.-)%%")
  expect_eq(PrintsWith(press), 0, "el chat dice que pulses un botón en gris")
end, { state = "empty" })

test("modo resumen de Auctionator: el tooltip de los botones de escanear lo dice", function()
  InstallAuctionator()
  AUCTIONATOR_REPLICATE = false
  local main = OpenMain()
  OpenAH()
  local line = ES.L["Auctionator está en modo resumen: su botón Escanear no actualiza Crafter's Journal. Usa este botón, o activa en las opciones de Auctionator «%s»."]
  local text = string.format(line, "Use alternate slower scan mode by default") -- (sin su texto traducido)
  local function TooltipOf(button)
    local lines = {}
    local add = GameTooltip.AddLine
    GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
    button._scripts.OnEnter(button)
    GameTooltip.AddLine = add
    return table.concat(lines, "\n")
  end
  expect(TooltipOf(main.scanButton):find(text, 1, true), "el tooltip del botón de la cabecera no avisa del modo resumen")
  expect(TooltipOf(CraftersJournalAHButton):find(text, 1, true), "el tooltip del botón de encima de la AH no avisa del modo resumen")
  -- En modo completo, no
  AUCTIONATOR_REPLICATE = true
  expect(not TooltipOf(main.scanButton):find(text, 1, true), "con Auctionator en modo completo, el tooltip avisa del modo resumen")
end, { state = "empty" })

-- CurseForge: con el botón Escanear de Auctionator, los de Crafter's Journal sobraban.
-- Los dos (cabecera y encima de la AH) van con una opción, activada por defecto: el
-- usuario ve siempre el botón de escanear salvo que lo quite
local function ScanButtonsOption()
  for _, opt in ipairs(ES.OPTIONS) do
    if opt.key == "noScanButtons" then return opt end
  end
end

test("opción: los botones de escanear, a la vista por defecto en la cabecera y encima de la AH", function()
  InstallAuctionator()
  ES.db.scanButtons = nil -- (de la prueba en que venían desactivados: ya no cuenta)
  ES:MigrateWindowOptions()
  expect_eq(ES.db.noScanButtons, nil, "sin haber quitado nada, salen quitados")
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  OpenMain()
  OpenAH()
  local header = ES:GetMainFrame().scanButton
  local button = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  local list = expect(ES.ahListButton, "no hay botón de la lista de compra")
  expect(ScanButtonsOption(), "no está la opción en la ventana de opciones")
  expect(header:IsShown(), "el botón de la cabecera no sale por defecto")
  expect(button:IsShown(), "el botón de encima de la AH no sale por defecto")
  expect(list._anchorTo == button, "la lista de compra no va junto al botón")
  -- «Esconder el botón Escanear» (marcada = escondido): al momento, con la AH abierta,
  -- solo el de la cabecera; el de encima de la AH sigue para abrir el addon
  local opt = ScanButtonsOption()
  expect(not opt.get(), "sin tocarla, la casilla sale marcada")
  opt.set(true)
  expect_eq(ES.db.noScanButtons, true, "opción guardada")
  expect(opt.get(), "marcada, la casilla no lo dice")
  expect(not header:IsShown(), "el botón de la cabecera sigue con la opción marcada")
  expect(button:IsShown(), "se fue también el botón de encima de la AH")
  expect(list:IsShown(), "se fue también la lista de compra")
  expect(list._anchorTo == button, "la lista de compra no sigue junto al botón de la AH")
  -- "Último escaneo" sigue a la vista, en el sitio del botón
  local lastScan = ES:GetMainFrame().lastScan
  expect_eq(lastScan:GetNumPoints(), 1, "anclajes del último escaneo (no se movió al sitio del botón)")
  -- Sin los botones, el escaneo de Auctionator (su botón) se sigue leyendo
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy")
  RunTimers()
  local scan = expect(ES.db.scans[ES:RealmKey()], "sin los botones no se leyó el escaneo de Auctionator")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  -- Al volver a abrir la AH siguen quitados
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  OpenAH()
  expect(not header:IsShown(), "el botón de la cabecera vuelve al abrir otra vez la AH")
  expect(button:IsShown(), "el botón de encima de la AH no sale al abrir otra vez la AH")
  -- Y vuelven al desmarcarla
  opt.set(false)
  expect_eq(ES.db.noScanButtons, nil, "opción guardada")
  expect(header:IsShown(), "el botón de la cabecera no vuelve al activar la opción")
  expect(button:IsShown(), "el botón de encima de la AH no vuelve al activar la opción")
  expect(list._anchorTo == button, "la lista de compra no vuelve junto al botón")
end, { state = "empty" })

test("opción antigua de quitar el botón de encima de la AH: se borra y no esconde el de la cabecera", function()
  local savedDB = ES.db
  -- Lo quitó en una versión antigua (noAHButton): ese botón sale ahora siempre, y la
  -- opción de esconder es solo la de la cabecera, que no pidió esconder
  local m = { noAHButton = true }
  ES.db = m
  ES:MigrateWindowOptions()
  expect_eq(m.noScanButtons, nil, "se escondió el botón de la cabecera sin pedirlo")
  expect_eq(m.noAHButton, nil, "queda la opción de antes")
  -- No lo quitó: siguen a la vista, aunque los apagara la prueba de desactivados por defecto
  m = { scanButtons = nil, noAHButton = false, sellWindowSplit = true }
  ES.db = m
  ES:MigrateWindowOptions()
  expect_eq(m.noScanButtons, nil, "se quitaron los botones sin pedirlo")
  expect(ES:ScanButtonsOn(), "los botones no salen")
  ES.db = savedDB
end, { state = "empty" })

test("historial: tres escaneos y lo que se vendió entre ellos", function()
  local n, comparisons = ES.History:Summary()
  expect_eq(n, 3, "escaneos en el historial")
  expect_eq(comparisons, 2, "comparaciones")
end, { state = "full" })

test("precio de mercado: con un escaneo, el más bajo", function()
  local fp = ES.Market:FairPrice(2318, 25)
  expect(fp and fp.price, "sin precio")
  expect_eq(fp.price, 25, "precio de Light Leather")
  local sig = ES.Market:Signals(2318)
  expect(sig and sig.verdict, "sin veredicto de mercado")
end, { state = "scan" })

test("una compra en la AH cuenta para la lista de compra", function()
  OpenAH()
  ES.ahOpen = true
  ERR_AUCTION_WON_S = "You won an auction for %s"
  local id, n = ES.Ledger.ParseAuctionWon("You won an auction for |cffffffff|Hitem:765::|h[Silverleaf]|h|rx21")
  expect(id == 765 and n == 21, "no lee el mensaje: %s %s", tostring(id), tostring(n))
  FireEvent("CHAT_MSG_SYSTEM", "You won an auction for |cffffffff|Hitem:765::|h[Silverleaf]|h|rx21")
  expect_eq(ES:HaveForShopping(765), 21, "comprado y aún en el correo")
  BAGS[765] = 21
  expect_eq(ES:HaveForShopping(765), 21, "recogido: no cuenta dos veces")
end, { state = "full" })

-- Sin enlace y sin el objeto en el juego, el pergamino se reconoce por su nombre real
-- (spec ah-purchase-tracking): «Recipe: Elixir of Detect Lesser Invisibility» enseña
-- Draught of Detect Lesser Invisibility, y quitarle el prefijo y buscar la receta no lo
-- encontraba. (Si cuenta de camino, la fila de la ruta pasa a comprada: Ledger.OnWay)
test("compra de un pergamino sin enlace: se reconoce por su nombre aunque no sea el de la receta", function()
  OpenAH()
  ES.ahOpen = true
  ERR_AUCTION_WON_S = "You won an auction for %s"
  UNCACHED[3832], UNCACHED[5640] = true, true
  local id, n = ES.Ledger.ParseAuctionWon("You won an auction for Recipe: Elixir of Detect Lesser Invisibility")
  expect(id == 3832 and n == 1, "no reconoce el pergamino de Draught of Detect Lesser Invisibility: %s %s", tostring(id), tostring(n))
  FireEvent("CHAT_MSG_SYSTEM", "You won an auction for Recipe: Elixir of Detect Lesser Invisibility")
  expect_eq(ES.Ledger.OnWay(3832), 1, "pergamino de camino al buzón")
  -- (el que se llama como la receta, como hasta ahora)
  id, n = ES.Ledger.ParseAuctionWon("You won an auction for Recipe: Rage Potion")
  expect(id == 5640 and n == 1, "no reconoce el pergamino de Rage Potion: %s %s", tostring(id), tostring(n))
end, { state = "full" })

test("dos compras iguales seguidas cuentan las dos", function()
  OpenAH()
  ES.ahOpen = true
  ERR_AUCTION_WON_S = "You won an auction for %s"
  local msg = "You won an auction for |cffffffff|Hitem:765::|h[Silverleaf]|h|rx5"
  FireEvent("CHAT_MSG_SYSTEM", msg)
  NOW = NOW + 1
  FireEvent("CHAT_MSG_SYSTEM", msg)
  expect_eq(ES:HaveForShopping(765), 10, "dos compras de 5")
end, { state = "full" })

-- El aviso "Compra detectada... cuenta ya para la ruta y la lista de compra" solo con lo
-- que piden la Lista de compra o una ruta empezada (salía con cualquier compra:
-- Stonescale Eel sin ruta ni lista)
local STONESCALE_EEL, LINEN_CLOTH = 13757, 2589
local function BuyAndSaid(itemID)
  local key = ES.L["Compra detectada: %s ×%d. Cuenta ya para la ruta y la lista de compra."]:match("^(.-)%%")
  local printed = #PRINTS
  OpenAH()
  ES.ahOpen = true
  ERR_AUCTION_WON_S = "You won an auction for %s"
  NOW = NOW + 1
  FireEvent("CHAT_MSG_SYSTEM", string.format("You won an auction for |cffffffff|Hitem:%d::|h[x]|h|rx1", itemID))
  local said = false
  for i = printed + 1, #PRINTS do
    if PRINTS[i]:find(key, 1, true) then said = true end
  end
  return said
end

test("compra en la AH: solo avisa si la pide la lista de compra o la ruta", function()
  expect(not BuyAndSaid(STONESCALE_EEL), "avisa de una compra que no pide nada")
  expect_eq(ES:HaveForShopping(STONESCALE_EEL), 1, "la compra no se apuntó (debe contar si luego se añade)")
  ES.Shopping.Add("calc", "peces", { { itemID = STONESCALE_EEL, quantity = 5, unit = 100, source = "ah" } })
  expect(BuyAndSaid(STONESCALE_EEL), "no avisa de un material de la lista de compra")
end)

test("compra en la AH: avisa de un material de la ruta empezada", function()
  StartRoute("Tailoring", 1, 75)
  expect(BuyAndSaid(LINEN_CLOTH), "no avisa de un material de la ruta empezada")
  expect(not BuyAndSaid(STONESCALE_EEL), "avisa de una compra que la ruta no pide")
end)

---------------------------------------------------------------------------
-- Lo comprado deja de contar al llegar a las bolsas aunque el addon esté cerrado
-- (Discord: sacaba del buzón las Mithril Bar compradas, las gastaba con el addon
-- cerrado y la lista seguía diciendo "tienes 70 de 70"; la ruta, 140 Mithril Ore)
---------------------------------------------------------------------------
local MITHRIL_BAR, MITHRIL_ORE, SILVERLEAF = 3860, 3858, 765

-- Gana una subasta de n unidades con la AH abierta (el mensaje del juego)
local function WinAuction(itemID, n)
  ERR_AUCTION_WON_S = "You won an auction for %s"
  NOW = NOW + 1 -- (dos compras iguales son dos mensajes, en fotogramas distintos)
  FireEvent("CHAT_MSG_SYSTEM", string.format("You won an auction for |cffffffff|Hitem:%d::|h[x]|h|rx%d", itemID, n))
end

-- Cierra la AH: sin ninguna ventana del addon que mire las bolsas
local function CloseAH()
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  NOW = NOW + 60 -- (fuera ya del margen en que se lee el chat tras cerrarla)
  RunTimers()
end

-- Las bolsas pasan a tener n del objeto (lo que el juego avisa al terminar el cambio)
local function SetBags(itemID, n)
  BAGS[itemID] = n > 0 and n or nil
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
end

test("compra sacada del buzón y gastada con el addon cerrado: ya no cuenta", function()
  OpenAH()
  ES.ahOpen = true
  WinAuction(MITHRIL_BAR, 70)
  expect_eq(ES:HaveForShopping(MITHRIL_BAR), 70, "comprado y aún en el correo")
  CloseAH()
  SetBags(MITHRIL_BAR, 70) -- (sacadas del buzón)
  SetBags(MITHRIL_BAR, 0)  -- (gastadas fabricando)
  expect_eq(ES:HaveForShopping(MITHRIL_BAR), 0, "sigue contando lo que ya se gastó")
end)

test("varias compras sacadas y gastadas con el addon cerrado no se acumulan", function()
  for _ = 1, 2 do
    OpenAH()
    ES.ahOpen = true
    WinAuction(MITHRIL_ORE, 70)
    CloseAH()
    SetBags(MITHRIL_ORE, 70)
    SetBags(MITHRIL_ORE, 0)
  end
  expect_eq(ES:HaveForShopping(MITHRIL_ORE), 0, "Mithril Ore fantasma")
end)

test("gastar lo que ya tenías antes de recoger la compra no la confunde", function()
  BAGS[SILVERLEAF] = 10
  OpenAH()
  ES.ahOpen = true
  WinAuction(SILVERLEAF, 21)
  expect_eq(ES:HaveForShopping(SILVERLEAF), 31, "10 en las bolsas y 21 en el correo")
  CloseAH()
  SetBags(SILVERLEAF, 0)  -- (gastas las 10 que llevabas)
  SetBags(SILVERLEAF, 21) -- (sacas las 21 del buzón)
  expect_eq(ES:HaveForShopping(SILVERLEAF), 21, "las de las bolsas, ni más ni menos")
end)

test("la compra que sigue en el buzón cuenta aunque cambien las bolsas, hasta las 2 h", function()
  OpenAH()
  ES.ahOpen = true
  WinAuction(SILVERLEAF, 21)
  CloseAH()
  SetBags(2589, 5)  -- (otras cosas: botín, el vendedor...)
  SetBags(2589, 0)
  expect_eq(ES:HaveForShopping(SILVERLEAF), 21, "sin ir al buzón")
  NOW = NOW + 2 * 3600 + 1
  SetBags(2589, 3)
  expect_eq(ES:HaveForShopping(SILVERLEAF), 0, "pasadas 2 h")
  expect_eq(#(ES.charData.ahOnWay or {}), 0, "la compra caducada sigue guardada")
end)

test("sin compras de camino, cambiar las bolsas no crea nada", function()
  ES.charData.ahOnWay = nil
  SetBags(2589, 5)
  expect_eq(ES.charData.ahOnWay, nil, "crea la lista de camino")
end)

test("al abrir la AH: lista de compra y ventana de vender sin errores", function()
  BAGS[2589], BAGS[2318] = 40, 12
  OpenAH()
  if ES.AuctionSell and ES.AuctionSell.Refresh then ES.AuctionSell:Refresh() end
  local mini = ES.ShoppingMini and ES.ShoppingMini()
  note("lista de compra junto a la AH: %s", mini and tostring(mini:IsShown()) or "no hay")
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  expect(not ES.ahOpen, "la AH sigue contando como abierta al cerrarla")
end, { state = "full" })

---------------------------------------------------------------------------
-- Índice de mercado (Market.lua): memoria y mismos resultados
---------------------------------------------------------------------------
-- Memoria de Lua ocupada (KB), tras recoger la basura
local function KB()
  collectgarbage("collect")
  collectgarbage("collect")
  return collectgarbage("count")
end

-- El índice, construido de golpe (sin debugprofilestop no se reparte entre fotogramas)
local function BuildIndexNow()
  local saved = debugprofilestop
  debugprofilestop = nil
  local idx = ES.Market:Index()
  debugprofilestop = saved
  return idx
end

-- Las señales como se calculaban antes (una fila por dato del historial), para
-- comprobar que el índice por objeto da exactamente lo mismo. Copia de Market.lua
-- antes de reduce-market-memory: no cambiarla al cambiar Market.lua
local Ref = {}
do
  local HOUR, DAY = 3600, 86400
  local WINDOW = 7 * DAY
  function Ref.Build()
    local now = time()
    local history = ES.History:Entries()
    local track = ES.db.track and ES.db.track[ES:RealmKey()]
    local idx = { points = {}, stuck = {}, offers = {} }
    for _, entry in ipairs(history) do
      if now - entry.time < WINDOW then
        if entry.snap then
          for id, m, l, q in entry.snap:gmatch(";(%d+):(%d+):(%d+):?%d*:?(%d*)") do
            id = tonumber(id)
            local list = idx.points[id] or {}
            idx.points[id] = list
            list[#list + 1] = { time = entry.time, min = tonumber(m), listings = tonumber(l), quantity = tonumber(q) }
          end
        end
        if entry.stuck and entry.elapsed and entry.elapsed >= 15 * 60 then
          for id, r, t in entry.stuck:gmatch(";(%d+):(%d+):(%d+)") do
            id = tonumber(id)
            local list = idx.stuck[id] or {}
            idx.stuck[id] = list
            list[#list + 1] = { entry.elapsed, tonumber(r), tonumber(t) }
          end
        end
      end
    end
    local function each(fn)
      if not track then return end
      if type(track.sigs) == "table" then
        for sig, packed in pairs(track.sigs) do fn(sig, tonumber(packed)) end
      elseif type(track.packed) == "string" then
        for sig, packed in track.packed:gmatch(";([^;=]+)=(%d+)") do fn(sig, tonumber(packed)) end
      end
    end
    each(function(sig, packed)
      local id, count, buyout = sig:match("^(%d+):(%d+):(%d+):")
      id, count, buyout = tonumber(id), tonumber(count), tonumber(buyout)
      if buyout > 0 and count > 0 then
        local _, k = ES.History.Unpack(packed)
        local list = idx.offers[id] or {}
        idx.offers[id] = list
        list[#list + 1] = { buyout / count, count, k }
      end
    end)
    return idx
  end
  function Ref.Stuck(idx, itemID)
    local hazard, exposure, hours, rem, tot = 0, 0, 0, 0, 0
    for _, c in ipairs(idx.stuck[itemID] or {}) do
      local r, t = c[2], c[3]
      if t > 0 then
        local h = c[1] / HOUR
        hazard = hazard + t * -math.log(math.max(r / t, 0.02))
        exposure = exposure + t * h
        hours = hours + h
        rem, tot = rem + r, tot + t
      end
    end
    -- (gone: las baratas que se van al día, las que había menos las que seguían)
    local gone = hours > 0 and (tot - rem) / hours * 24 or nil
    if exposure < 24 or hours < 6 then return { known = false, rem = rem, tot = tot, hours = hours, gone = gone } end
    local life = hazard > 0 and exposure / hazard or math.huge
    return { known = true, flag = life >= 24, life = life, rem = rem, tot = tot, hours = hours, gone = gone }
  end
  function Ref.PriceStuck(points)
    if #points < 2 then return { known = false } end
    local last = points[#points]
    local since = last.time
    for i = #points - 1, 1, -1 do
      if math.abs(points[i].min - last.min) > last.min * 0.03 then break end
      since = points[i].time
    end
    local covered = (last.time - points[1].time) / DAY
    if covered < 0.5 then return { known = false } end
    local days = (last.time - since) / DAY
    return { known = true, flag = days >= 1, days = days, price = last.min }
  end
  function Ref.Supply(points)
    local last = points[#points]
    if not last or not last.quantity then return { known = false } end
    local old
    for i = #points - 1, 1, -1 do
      if points[i].quantity and last.time - points[i].time >= 20 * HOUR then old = points[i] break end
    end
    if not old then return { known = false } end
    local growth = (last.quantity - old.quantity) / math.max(old.quantity, 1)
    return { known = true, flag = growth >= 0.5 and last.quantity - old.quantity >= 10,
      from = old.quantity, to = last.quantity, growth = growth, hours = (last.time - old.time) / HOUR }
  end
  function Ref.Wall(idx, itemID)
    local offers = idx.offers[itemID]
    if not offers then return { known = false } end
    local min
    for _, o in ipairs(offers) do if not min or o[1] < min then min = o[1] end end
    local listings, units = 0, 0
    for _, o in ipairs(offers) do
      if o[1] <= min * 1.05 then listings, units = listings + o[3], units + o[2] * o[3] end
    end
    return { known = true, flag = listings >= 5, listings = listings, units = units, price = min }
  end
  function Ref.Reference(points)
    if not points or #points < 2 then return nil end
    local last = points[#points].time
    local byDay = {}
    for _, p in ipairs(points) do
      if p.time <= last - 6 * HOUR then
        local day = math.floor(p.time / DAY)
        if not byDay[day] or p.min < byDay[day] then byDay[day] = p.min end
      end
    end
    local days = {}
    for day in pairs(byDay) do days[#days + 1] = day end
    if #days == 0 then return nil end
    table.sort(days, function(a, b) return a > b end)
    local mins = {}
    for i = 1, math.min(3, #days) do mins[i] = byDay[days[i]] end
    table.sort(mins)
    local n = #mins
    local ref = n % 2 == 1 and mins[(n + 1) / 2] or (mins[n / 2] + mins[n / 2 + 1]) / 2
    return ref, n, math.floor(last / DAY) - days[1]
  end
end

-- ¿Iguales campo a campo? (exactos: también los decimales)
local function SameTable(a, b, what)
  for k, v in pairs(a) do
    if b[k] ~= v then error(string.format("%s.%s: antes %s, ahora %s", what, tostring(k), tostring(v), tostring(b[k])), 2) end
  end
  for k, v in pairs(b) do
    if a[k] == nil then error(string.format("%s.%s: antes nada, ahora %s", what, tostring(k), tostring(v)), 2) end
  end
end

-- Compara, objeto a objeto, las señales y el precio de referencia con los de antes
local function CompareWithReference(ids)
  local ref = Ref.Build()
  BuildIndexNow()
  local checked, known = 0, { stuck = 0, price = 0, supply = 0, wall = 0, ref = 0 }
  local all = {}
  for _, id in ipairs(ids) do all[#all + 1] = id end
  all[#all + 1] = 999999 -- (uno sin ningún dato)
  for _, id in ipairs(all) do
    local s = ES.Market:Signals(id)
    local points = ref.points[id] or {}
    local want = { stuck = Ref.Stuck(ref, id), price = Ref.PriceStuck(points), supply = Ref.Supply(points), wall = Ref.Wall(ref, id) }
    for k, w in pairs(want) do
      SameTable(w, s[k], id .. "." .. k)
      if w.known then known[k] = known[k] + 1 end
    end
    local r1, n1, a1 = Ref.Reference(ref.points[id])
    local r2, n2, a2 = ES.Market:ReferencePrice(id)
    expect(r1 == r2 and n1 == n2 and a1 == a2, "%d: referencia antes %s/%s/%s, ahora %s/%s/%s",
      id, tostring(r1), tostring(n1), tostring(a1), tostring(r2), tostring(n2), tostring(a2))
    if r1 then known.ref = known.ref + 1 end
    local cur = 100 + id % 300
    SameTable(ES.Market:FairPrice(id, cur), ES.Market:FairPrice(id, cur), id .. ".fair") -- (sin errores)
    checked = checked + 1
  end
  -- (que la prueba mire de verdad: hay objetos con cada señal conocida)
  for k, n in pairs(known) do expect(n > 0, "ningún objeto con %s conocido: la prueba no lo comprueba", k) end
  return checked, known
end

test("índice de mercado: mismas señales y referencia que recorriendo el historial", function()
  local ids = Fixtures.BigMarket(40, 300, 4000)
  local checked, known = CompareWithReference(ids)
  note("%d objetos; conocidos: estancado %d, clavado %d, oferta %d, competencia %d, referencia %d",
    checked, known.stuck, known.price, known.supply, known.wall, known.ref)
end)

test("índice de mercado: 60 escaneos de 2.000 objetos caben en 2 MB", function()
  Fixtures.BigMarket(60, 2000, 60000)
  local before = KB()
  local idx = BuildIndexNow()
  local used = (KB() - before) / 1024
  note("índice: %.2f MB", used)
  expect(idx and not idx.empty, "no se construyó el índice")
  expect(used <= 2, "el índice ocupa %.1f MB (tope 2 MB)", used)
end)

test("índice de mercado: más escaneos no lo agrandan", function()
  Fixtures.BigMarket(30, 1000, 10000)
  local before = KB()
  BuildIndexNow()
  local m30 = KB() - before
  Fixtures.BigMarket(60, 1000, 10000)
  before = KB()
  BuildIndexNow()
  local m60 = KB() - before + m30 -- (el nuevo sustituye al de 30)
  note("30 escaneos: %.2f MB; 60 escaneos: %.2f MB", m30 / 1024, m60 / 1024)
  expect(m60 <= m30 * 1.5, "con 60 escaneos ocupa %.1fx lo de 30 (tope 1,5x)", m60 / m30)
end)

---------------------------------------------------------------------------
-- Subastas del último escaneo (ES.db.track): empaquetadas en una cadena (v = 3)
---------------------------------------------------------------------------
-- [firma] = número, como las arma el escaneo: `n` subastas distintas
local function MakeSigs(n, offset)
  local S, t = ES.History, {}
  for i = 1, n do
    local id = 100001 + i % 400
    local count = 1 + i % 20
    S.AddAuction(t, S.Signature(id, count, count * (50 + (i + (offset or 0)) % 37), i % 7 == 0 and "Ana" or "?"), 1 + i % 4)
  end
  return t
end

-- Las partes de una cadena ";a;b;c" ordenadas (el orden de pairs no importa)
local function Parts(s)
  local t = {}
  for p in (s or ""):gmatch("[^;]+") do t[#t + 1] = p end
  table.sort(t)
  return table.concat(t, ";")
end

test("track: se lee igual en el formato antiguo (tabla) y en el nuevo (cadena)", function()
  local sigs = MakeSigs(500)
  local function Read(track)
    local got = {}
    ES.History.EachSig(track, function(sig, packed) got[sig] = packed end)
    return got
  end
  local old = Read({ time = NOW, sigs = sigs, v = 2 })
  local new = Read({ time = NOW, packed = ES.History.Pack(sigs), v = 3 })
  local n = 0
  for sig, packed in pairs(sigs) do
    n = n + 1
    expect_eq(old[sig], packed, "antiguo " .. sig)
    expect_eq(new[sig], packed, "nuevo " .. sig)
  end
  for sig in pairs(new) do expect(sigs[sig], "firma de más al leer la cadena: %s", sig) end
  note("%d firmas", n)
  -- (el vendedor no puede romper la cadena)
  expect_eq(ES.History.Signature(1, 2, 3, "a:b;c=d"), "1:2:3:a?b?c?d", "firma con separadores")
end)

test("track: dos escaneos dan la misma comparación con el formato antiguo y el nuevo", function()
  local key = ES:RealmKey()
  local first, second = MakeSigs(2000), MakeSigs(1500, 3)
  local t1, t2 = NOW - 3600, NOW
  -- Escaneo anterior guardado por la versión de antes (v = 2) y uno nuevo
  ES.db.history[key], ES.db.track = {}, { [key] = { time = t1, sigs = first, v = 2 } }
  local elapsedOld = ES.History:Record(key, second, ";1:1:1", t2)
  local entryOld = ES.db.history[key][1]
  local track = ES.db.track[key]
  expect_eq(track.v, 3, "tras el primer escaneo, el formato nuevo")
  expect(type(track.packed) == "string" and track.sigs == nil, "se guarda la cadena y no la tabla")
  -- Los dos escaneos con la versión nueva
  ES.db.history[key], ES.db.track = {}, {}
  ES.History:Record(key, first, ";1:1:1", t1)
  local elapsedNew = ES.History:Record(key, second, ";1:1:1", t2)
  local entryNew = ES.db.history[key][2]
  expect(entryOld.stuck and #entryOld.stuck > 10, "la comparación no tiene baratas que siguen")
  expect_eq(Parts(entryNew.stuck), Parts(entryOld.stuck), "baratas que siguen")
  expect_eq(elapsedNew, elapsedOld, "tiempo desde el anterior")
  expect_eq(entryNew.elapsed, 3600, "elapsed")
end)

test("track: con el formato antiguo guardado, la competencia no cambia", function()
  local ids = Fixtures.BigMarket(10, 200, 3000) -- (deja track en el formato antiguo)
  local key = ES:RealmKey()
  BuildIndexNow()
  local old = {}
  for _, id in ipairs(ids) do old[id] = ES.Market:Wall(id) end
  local sigs = ES.db.track[key].sigs
  ES.db.track[key] = { time = NOW, packed = ES.History.Pack(sigs), v = 3 }
  NOW = NOW + 1 -- (otra marca: el índice se rehace)
  ES.db.history[key][#ES.db.history[key]].time = NOW
  BuildIndexNow()
  local known = 0
  for _, id in ipairs(ids) do
    SameTable(old[id], ES.Market:Wall(id), id .. ".wall")
    if old[id].known then known = known + 1 end
  end
  expect(known > 0, "ningún objeto en la AH: la prueba no comprueba nada")
end)

test("track: 60.000 subastas ocupan la mitad o menos en una cadena", function()
  local before = KB()
  local sigs = MakeSigs(60000)
  local asTable = KB() - before
  local packed = ES.History.Pack(sigs)
  sigs = nil
  local asString = KB() - before
  note("tabla %.2f MB, cadena %.2f MB (%d bytes)", asTable / 1024, asString / 1024, #packed)
  expect(asString <= asTable / 2, "la cadena ocupa %.1f MB y la tabla %.1f MB", asString / 1024, asTable / 1024)
end)

---------------------------------------------------------------------------
-- Escaneo grande con precios realistas (lighter-memory): memoria temporal del
-- escaneo y lo guardado en ES.db.track, con los mismos resultados
---------------------------------------------------------------------------
local BIG_SCAN = 150000

-- ¿Iguales, también dentro de las tablas?
local function SameDeep(a, b, what)
  if type(a) ~= "table" or type(b) ~= "table" then
    if a ~= b then error(string.format("%s: antes %s, ahora %s", what, tostring(a), tostring(b)), 0) end
    return
  end
  for k, v in pairs(a) do SameDeep(v, b[k], what .. "." .. tostring(k)) end
  for k, v in pairs(b) do
    if a[k] == nil then error(string.format("%s.%s: antes nada, ahora %s", what, tostring(k), tostring(v)), 0) end
  end
end

-- Precio por unidad más bajo de cada objeto seguido (con precio de compra)
local function MinUnits(auctions)
  local min = {}
  for _, a in ipairs(auctions) do
    if a.buyout > 0 and ES.History:IsTracked(a.item) then
      local u = a.buyout / a.count
      if not min[a.item] or u < min[a.item] then min[a.item] = u end
    end
  end
  return min
end

-- Hace un escaneo completo (con Auctionator) de `auctions`, 16 min después del anterior
local function DoScan(auctions)
  AUCTIONS = auctions
  NOW = NOW + 16 * 60
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  RunTimers()
  ES.Scanner:Start()
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
end

-- Memoria (MB) que crea un escaneo con el recolector parado: lo que el jugador ve
-- justo al acabar. (Sin dejar que el addon ayude al recolector mientras se mide)
local function ScanAllocMB(auctions)
  AUCTIONS = auctions
  local real = collectgarbage
  local before = KB()
  real("stop")
  collectgarbage = function(opt, ...)
    if opt == "step" or opt == "collect" then return false end
    return real(opt, ...)
  end
  local ok, err = pcall(DoScan, auctions)
  local peak = real("count")
  collectgarbage = real
  real("restart")
  if not ok then error(err, 0) end
  return (peak - before) / 1024
end

test("subastas realistas: unas pocas cerca del mínimo", function()
  local auctions = Fixtures.RealisticAuctions(BIG_SCAN)
  local min = MinUnits(auctions)
  local near, all = 0, 0
  for _, a in ipairs(auctions) do
    if a.buyout > 0 and min[a.item] then
      all = all + 1
      if a.buyout / a.count <= min[a.item] * 1.10 then near = near + 1 end
    end
  end
  local share = near / all
  note("%d subastas de objetos seguidos, %.0f %% cerca del mínimo", all, share * 100)
  expect(share >= 0.10 and share <= 0.30, "%.0f %% cerca del mínimo (se esperaba un 15-20 %%)", share * 100)
end, { state = "empty" })

-- Lo que creaban estos dos escaneos antes de lighter-memory (medido con ScanAllocMB y
-- el código de entonces): cada uno puede crear como mucho la mitad
local REF_ALLOC_MB = { 74.9, 88.4 }

test("escaneo grande: cada escaneo crea la mitad o menos de memoria que antes", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(BIG_SCAN)
  local m1 = ScanAllocMB(first)
  local m2 = ScanAllocMB(Fixtures.RealisticAuctions(BIG_SCAN, first))
  note("1.er escaneo %.1f MB (antes %.1f), 2.º escaneo %.1f MB (antes %.1f), recolector parado",
    m1, REF_ALLOC_MB[1], m2, REF_ALLOC_MB[2])
  expect(m1 <= REF_ALLOC_MB[1] / 2, "el 1.er escaneo crea %.1f MB (tope %.1f)", m1, REF_ALLOC_MB[1] / 2)
  expect(m2 <= REF_ALLOC_MB[2] / 2, "el 2.º escaneo crea %.1f MB (tope %.1f)", m2, REF_ALLOC_MB[2] / 2)
end, { state = "empty" })

-- El resumen de cada objeto como lo guardaba el escaneo antes de lighter-memory (copia
-- de Scanner:Process, Finish y BuildLadder de entonces: no cambiarla con Scanner.lua)
local function RefSummary(auctions)
  local items = {}
  for _, a in ipairs(auctions) do
    local e = items[a.item]
    if not e then
      e = { listings = 0, quantity = 0, buyoutQty = 0, buyoutTotal = 0, owners = {} }
      items[a.item] = e
    end
    e.listings, e.quantity = e.listings + 1, e.quantity + a.count
    local owner = a.owner ~= "" and a.owner or "?"
    if owner ~= "?" then
      e.owners[owner] = (e.owners[owner] or 0) + 1
      e.knownOwners = (e.knownOwners or 0) + 1
    end
    if ES.History:IsTracked(a.item) and a.buyout > 0 then
      e.ladder = e.ladder or {}
      local unit = math.floor(a.buyout / a.count + 0.5)
      e.ladder[unit] = (e.ladder[unit] or 0) + a.count
    end
    if a.buyout > 0 then
      local unit = a.buyout / a.count
      if not e.minUnit or unit < e.minUnit then e.minUnit = unit end
      e.buyoutQty, e.buyoutTotal = e.buyoutQty + a.count, e.buyoutTotal + a.buyout
    end
  end
  local function Ladder(levels)
    if not levels then return nil end
    local prices, total = {}, 0
    for price, qty in pairs(levels) do prices[#prices + 1] = price total = total + qty end
    table.sort(prices)
    local median, acc = nil, 0
    for _, price in ipairs(prices) do
      acc = acc + levels[price]
      if acc >= total / 2 then median = price break end
    end
    local flat = {}
    for i = 1, math.min(#prices, 39) do flat[#flat + 1] = prices[i] flat[#flat + 1] = levels[prices[i]] end
    if #prices >= 40 then
      local qty, value = 0, 0
      for i = 40, #prices do qty = qty + levels[prices[i]] value = value + levels[prices[i]] * prices[i] end
      flat[#flat + 1] = math.floor(value / qty + 0.5)
      flat[#flat + 1] = qty
    end
    return flat, median
  end
  local out = {}
  for id, e in pairs(items) do
    local sellers, top = 0, 0
    for _, n in pairs(e.owners) do sellers = sellers + 1 if n > top then top = n end end
    local ladder, median = Ladder(e.ladder)
    out[id] = { listings = e.listings, quantity = e.quantity, minUnit = e.minUnit and math.floor(e.minUnit + 0.5) or nil,
      avgUnit = e.buyoutQty > 0 and math.floor(e.buyoutTotal / e.buyoutQty + 0.5) or nil, sellers = sellers > 0 and sellers or nil,
      topShare = (e.knownOwners or 0) * 2 >= e.listings and math.floor(top / e.knownOwners * 100 + 0.5) / 100 or nil,
      ladder = ladder, median = median }
  end
  return out
end

test("escaneo grande: el resumen guardado (escalera, vendedores, mediana) es el de antes", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(30000)
  local second = Fixtures.RealisticAuctions(30000, first)
  DoScan(first)
  DoScan(second) -- (el segundo, con escaleras de otro tamaño que las del primero)
  local scan = ES.db.scans[ES:RealmKey()]
  local want, n, ladders = RefSummary(second), 0, 0
  SameDeep(want, scan.items, "items")
  for _, e in pairs(want) do
    n = n + 1
    if e.ladder then ladders = ladders + 1 end
  end
  note("%d objetos iguales, %d con escalera", n, ladders)
  expect(ladders > 1000, "pocos objetos con escalera: la prueba no comprueba nada")
end, { state = "empty" })

-- Las firmas de un escaneo como las montaba antes el escaneo: todas las subastas de los
-- objetos seguidos (Scanner:Process antes de lighter-memory)
local function FullSigs(auctions)
  local S, t = ES.History, {}
  for _, a in ipairs(auctions) do
    if S:IsTracked(a.item) then
      S.AddAuction(t, S.Signature(a.item, a.count, a.buyout, a.owner ~= "" and a.owner or "?"), a.tl)
    end
  end
  return t
end

-- "Baratas que siguen" como se calculaban antes, con todas las firmas del escaneo
-- anterior y del nuevo. Copia de History:Record antes de lighter-memory: no cambiarla
-- al cambiar History.lua
local function RefStuck(prev, sigs)
  local minUnit = {}
  for sig in pairs(prev) do
    local item, count, buyout = sig:match("^(%d+):(%d+):(%d+):")
    count, buyout = tonumber(count), tonumber(buyout)
    if buyout > 0 and count > 0 and (not minUnit[item] or buyout / count < minUnit[item]) then
      minUnit[item] = buyout / count
    end
  end
  local rem, tot = {}, {}
  for sig, packed in pairs(prev) do
    local item, count, buyout = sig:match("^(%d+):(%d+):(%d+):")
    count, buyout = tonumber(count), tonumber(buyout)
    if buyout > 0 and count > 0 and buyout / count <= minUnit[item] * 1.10 then
      local prevCounts, prevTotal = ES.History.Unpack(packed)
      local remaining = 0
      if sigs[sig] then
        local nowCounts, nowTotal = ES.History.Unpack(sigs[sig])
        local new = math.max(0, nowTotal - prevTotal, nowCounts[4] - prevCounts[4])
        remaining = math.min(prevTotal, nowTotal - new)
      end
      tot[item] = (tot[item] or 0) + prevTotal
      rem[item] = (rem[item] or 0) + remaining
    end
  end
  local parts = {}
  for item, n in pairs(tot) do parts[#parts + 1] = item .. ":" .. rem[item] .. ":" .. n end
  return ";" .. table.concat(parts, ";")
end

local function LastEntry() local h = ES.History:Entries() return h[#h] end

test("track: solo las subastas cerca del mínimo (100, 105 y 110 sí; 150 y solo puja no)", function()
  local S, sigs = ES.History, {}
  for _, price in ipairs({ 100, 105, 110, 150 }) do S.AddAuction(sigs, S.Signature(2318, 1, price, "Ana"), 4) end
  S.AddAuction(sigs, S.Signature(2318, 1, 0, "Ana"), 4)
  local key = ES:RealmKey()
  S:Record(key, sigs, ";1:1:1", NOW)
  local got = {}
  S.EachSig(ES.db.track[key], function(sig) got[#got + 1] = sig end)
  table.sort(got)
  expect_eq(table.concat(got, " "), "2318:1:100:Ana 2318:1:105:Ana 2318:1:110:Ana", "subastas guardadas")
end, { state = "empty" })

test("track: lo guardado cubre la competencia (STUCK_BAND >= WALL_BAND)", function()
  expect(ES.History.STUCK_BAND >= ES.Market.WALL_BAND,
    "History.STUCK_BAND (%s) es menor que Market.WALL_BAND (%s): la competencia saldría de menos subastas",
    tostring(ES.History.STUCK_BAND), tostring(ES.Market.WALL_BAND))
end, { state = "empty" })

test("track reducido: mismas baratas que siguen, competencia y señales que guardando todas", function()
  InstallAuctionator()
  local key = ES:RealmKey()
  local scans = { Fixtures.RealisticAuctions(30000) }
  scans[2] = Fixtures.RealisticAuctions(30000, scans[1])
  scans[3] = Fixtures.RealisticAuctions(30000, scans[2])
  for i, auctions in ipairs(scans) do
    DoScan(auctions)
    if i > 1 then
      local entry = LastEntry()
      expect(entry.stuck and #entry.stuck > 100, "escaneo %d: sin baratas que siguen", i)
      expect_eq(Parts(entry.stuck), Parts(RefStuck(FullSigs(scans[i - 1]), FullSigs(auctions))),
        "baratas que siguen del escaneo " .. i)
    end
  end
  -- Señales y competencia con lo guardado ahora, y con todas las subastas (como antes)
  local ids = {}
  for id in pairs(MinUnits(scans[3])) do ids[#ids + 1] = id end
  table.sort(ids)
  BuildIndexNow()
  local got = {}
  for _, id in ipairs(ids) do got[id] = { signals = ES.Market:Signals(id), wall = ES.Market:Wall(id) } end
  local track = ES.db.track[key]
  -- (otra hora: el índice se rehace; la hora de track no cuenta en ninguna señal)
  ES.db.track[key] = { time = track.time + 1, packed = ES.History.Pack(FullSigs(scans[3])), v = 3 }
  expect(#ES.db.track[key].packed > #track.packed * 2, "lo guardado no es más pequeño que todas las subastas")
  BuildIndexNow()
  local walls = 0
  for _, id in ipairs(ids) do
    SameDeep(ES.Market:Wall(id), got[id].wall, id .. ".wall")
    SameDeep(ES.Market:Signals(id), got[id].signals, id .. ".signals")
    if got[id].wall.known then walls = walls + 1 end
  end
  note("%d objetos comparados, %d con competencia", #ids, walls)
  expect(walls > 100, "pocos objetos con competencia: la prueba no comprueba nada")
end, { state = "empty" })

test("track: primer escaneo tras actualizar, con todas las subastas guardadas por la versión anterior", function()
  InstallAuctionator()
  local key = ES:RealmKey()
  local first = Fixtures.RealisticAuctions(30000)
  local second = Fixtures.RealisticAuctions(30000, first)
  local full1 = FullSigs(first)
  ES.History:Entries() -- (crea el historial del reino)
  ES.db.track = { [key] = { time = NOW, packed = ES.History.Pack(full1), v = 3 } }
  DoScan(second)
  local entry = LastEntry()
  expect(entry.stuck and #entry.stuck > 100, "no se comparó con lo guardado por la versión anterior")
  expect_eq(Parts(entry.stuck), Parts(RefStuck(full1, FullSigs(second))), "baratas que siguen")
  -- Lo nuevo, solo las cercanas al mínimo, y todas ellas
  local min, n = MinUnits(second), 0
  ES.History.EachSig(ES.db.track[key], function(sig)
    local id, count, buyout = sig:match("^(%d+):(%d+):(%d+):")
    id, count, buyout = tonumber(id), tonumber(count), tonumber(buyout)
    expect(buyout > 0 and buyout / count <= min[id] * 1.10, "guardada una subasta lejos del mínimo: %s", sig)
    n = n + 1
  end)
  local want = 0
  for _ in pairs(ES.History.NearMin(FullSigs(second))) do want = want + 1 end
  expect_eq(n, want, "subastas guardadas cerca del mínimo")
end, { state = "empty" })

test("track: con precios realistas, lo guardado ocupa 1/4 o menos que todas las subastas", function()
  InstallAuctionator()
  local auctions = Fixtures.RealisticAuctions(BIG_SCAN)
  DoScan(auctions)
  local kept = #ES.db.track[ES:RealmKey()].packed
  local all = #ES.History.Pack(FullSigs(auctions))
  note("guardado %.2f MB; todas %.2f MB (%.0f %%)", kept / 1048576, all / 1048576, kept / all * 100)
  expect(kept <= all / 4, "lo guardado es el %.0f %% de todas las subastas (tope 25 %%)", kept / all * 100)
end, { state = "empty" })

---------------------------------------------------------------------------
-- (spec ah-scan-performance) Leer, resumir y guardar sin hacer perder fluidez al juego
---------------------------------------------------------------------------
test("tope por fotograma: el 25 % del fotograma, entre 2 y 6 ms, y 4 ms sin los fps", function()
  local S = ES.Scanner
  FRAMERATE = 60
  expect_near(S.FrameBudget(), 250 / 60, 1e-9, "a 60 fps")
  FRAMERATE = 144
  expect_eq(S.FrameBudget(), 2, "a 144 fps (el mínimo)")
  FRAMERATE = 20
  expect_eq(S.FrameBudget(), 6, "a 20 fps (el máximo)")
  FRAMERATE = 0
  expect_eq(S.FrameBudget(), 4, "con 0 fps")
  FRAMERATE = 0 / 0
  expect_eq(S.FrameBudget(), 4, "con fps que no son un número")
  local saved = GetFramerate
  GetFramerate = nil
  local b = S.FrameBudget()
  GetFramerate = saved
  expect_eq(b, 4, "sin GetFramerate")
end, { state = "empty" })

-- De qué fase del escaneo es cada fotograma (MeasureTimers: el que empieza la lectura,
-- el de esperar las subastas, cuenta en ella)
local function ScanPhase() return ES.Scanner.phase end

-- Ningún paso de esas fases pasa del tope del fotograma más 1 ms, y cada una se repartió.
-- (Ruido del sistema: las pruebas corren en paralelo, y si el sistema para el proceso a
-- mitad de un paso, ese paso dura más sin que el addon haga más. Se tolera un paso suelto
-- por encima de cada 50, nunca más del doble del tope: un paso que no corta a tiempo se
-- pasa en todos los escaneos y por mucho, como el guardado de golpe de antes)
-- (Con todas las pruebas a la vez el ruido sube: se mide otra vez con otro escaneo,
-- hasta TRIES veces, y vale con una limpia. Un paso que no corta a tiempo se pasa en
-- todas)
local function WithinBudget(steps, phases)
  local budget = ES.Scanner.FrameBudget()
  local limit = budget + 1
  local lines, problem = {}, nil
  for _, p in ipairs(phases) do
    local s = steps[p] or { n = 0, worst = 0, total = 0, list = {} }
    local over = 0
    for _, ms in ipairs(s.list) do if ms > limit then over = over + 1 end end
    lines[#lines + 1] = string.format("%s: %d fotogramas, %.0f ms en total, el más largo %.2f ms (tope %.2f + 1), %d por encima",
      p, s.n, s.total, s.worst, budget, over)
    if not problem then
      if s.n <= 1 then
        problem = string.format("%s: no se repartió entre fotogramas (%d)", p, s.n)
      elseif s.worst > 2 * budget + 1 then
        problem = string.format("%s: un fotograma de %.2f ms (tope %.2f + 1 ms)", p, s.worst, budget)
      elseif over > math.max(1, math.floor(s.n / 50)) then
        problem = string.format("%s: %d fotogramas de %d por encima de %.2f ms (el más largo %.2f)", p, over, s.n, limit, s.worst)
      end
    end
  end
  return problem, lines
end

local TRIES = 3
-- Mide escaneos seguidos (nextScan() da las subastas de cada uno) hasta uno limpio
local function ExpectScansWithinBudget(nextScan, phases)
  local problem, lines
  for try = 1, TRIES do
    local auctions = nextScan()
    collectgarbage("collect")
    problem, lines = WithinBudget(MeasureTimers(function() DoScan(auctions) end, ScanPhase), phases)
    if not problem then
      for _, l in ipairs(lines) do note("%s", l) end
      if try > 1 then note("(limpio al %d.º intento)", try) end
      return
    end
  end
  for _, l in ipairs(lines) do note("%s", l) end
  error(string.format("%s (en los %d intentos)", problem, TRIES), 0)
end

test("escaneo grande a 60 fps: ningún paso de la lectura ni del resumen pasa del tope más 1 ms", function()
  InstallAuctionator()
  FRAMERATE = 60
  local prev
  ExpectScansWithinBudget(function()
    prev = Fixtures.RealisticAuctions(BIG_SCAN, prev)
    return prev
  end, { "leer", "resumir" })
end, { state = "empty" })

test("segundo escaneo grande: ningún paso del guardado pasa del tope más 1 ms", function()
  InstallAuctionator()
  FRAMERATE = 60
  local prev = Fixtures.RealisticAuctions(BIG_SCAN)
  DoScan(prev)
  ExpectScansWithinBudget(function()
    prev = Fixtures.RealisticAuctions(BIG_SCAN, prev)
    return prev
  end, { "leer", "resumir", "guardar" })
  local entry = ES.History:Entries()[#ES.History:Entries()]
  expect(entry.stuck and #entry.stuck > 100, "el escaneo no se comparó con el anterior")
end, { state = "empty" })

-- Un reloj que avanza 1 ms cada vez que el escaneo lo mira: así cada fase se reparte en
-- muchos fotogramas aunque el escaneo sea pequeño. Fuera del escaneo, parado
local function WithTickingClock(fn)
  local saved, clock = debugprofilestop, 0
  debugprofilestop = function()
    if ES.Scanner.phase then clock = clock + 1 end
    return clock
  end
  local ok, err = pcall(fn)
  debugprofilestop = saved
  if not ok then error(err, 0) end
end

-- Los temporizadores de uno en uno hasta que se cumpla `cond`
local function RunUntil(cond, what)
  for _ = 1, 5000 do
    if cond() then return end
    table.sort(TIMERS, function(a, b) return a.at < b.at end)
    local t = table.remove(TIMERS, 1)
    if not t then break end
    if t.at > NOW then NOW = t.at end
    t.f()
  end
  expect(cond(), "no se llegó a: %s", what)
end

local function Copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = Copy(x) end
  return t
end

-- Lo guardado de un reino, para ver si algo cambió (las tablas, no copias; Inversiones,
-- una copia: se escribe en la misma tabla)
local function Written()
  local key = ES:RealmKey()
  return { scan = ES.db.scans[key], track = ES.db.track and ES.db.track[key],
    entries = #ES.History:Entries(key), invest = ES.db.investPrices and Copy(ES.db.investPrices[key]) }
end
-- A medio guardar no se ha escrito nada: se escribe todo de una vez al final. Si no, un
-- guardado cortado (cambio de modo, /reload) dejaba el escaneo sin su entrada del
-- historial, o los precios de un escaneo que el chat dice que no se guarda
local function ExpectUnwritten(before, when)
  local now = Written()
  expect(now.scan == before.scan, "%s: el escaneo ya está en ES.db.scans", when)
  expect(now.track == before.track, "%s: ES.db.track ya tiene el escaneo nuevo", when)
  expect_eq(now.entries, before.entries, when .. ": entradas del historial")
  SameDeep(now.invest, before.invest, when .. ": precios de Inversiones")
end

-- El temporizador siguiente (un fotograma)
local function NextTimer()
  table.sort(TIMERS, function(a, b) return a.at < b.at end)
  local t = expect(table.remove(TIMERS, 1), "no quedan temporizadores")
  if t.at > NOW then NOW = t.at end
  t.f()
end

-- Un segundo escaneo pedido con Escanear, parado a medio guardar: unos fotogramas
-- después de empezar, aún calculando. Devuelve lo que había guardado antes
local MID_SAVE_STEPS = 5
local function ScanToMidSave(first, second)
  DoScan(first)
  local before = Written()
  expect(before.invest and next(before.invest), "sin precios de Inversiones: la prueba no los comprueba")
  AUCTIONS = second
  NOW = NOW + 16 * 60
  OpenAH()
  ES.Scanner:Start()
  RunUntil(function() return ES.Scanner.phase == "guardar" end, "a guardar el segundo escaneo")
  for _ = 1, MID_SAVE_STEPS do NextTimer() end
  expect_eq(ES.Scanner.phase, "guardar", "el guardado acabó en " .. MID_SAVE_STEPS .. " fotogramas: no se para a medias")
  ExpectUnwritten(before, "a medio guardar")
  return before.entries, before
end

test("cerrar la AH mientras se guarda: el escaneo se guarda entero y las vistas se ponen al día al acabar", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(3000)
  local second = Fixtures.RealisticAuctions(3000, first)
  WithTickingClock(function()
    local entries = ScanToMidSave(first, second)
    local refreshed = 0
    local refresh = ES.RefreshAllViews
    ES.RefreshAllViews = function(...) refreshed = refreshed + 1 return refresh(...) end
    AuctionFrame:Hide()
    FireEvent("AUCTION_HOUSE_CLOSED")
    expect(ES.Scanner:IsBusy(), "cerrar la AH canceló el guardado")
    expect_eq(refreshed, 0, "las vistas se repintaron a medio guardar")
    RunTimers()
    ES.RefreshAllViews = refresh
    expect(not ES.Scanner:IsBusy(), "el guardado no termina")
    expect_eq(#ES.History:Entries(), entries + 1, "entradas del historial")
    local entry = ES.History:Entries()[entries + 1]
    expect(entry.stuck and #entry.stuck > 10, "el segundo escaneo no se comparó con el primero")
    expect(refreshed > 0, "las vistas no se pusieron al día al acabar")
    expect(not (ES.db.lastScanFail and ES.db.lastScanFail[ES:RealmKey()]), "se apuntó como un escaneo fallido")
  end)
end, { state = "empty" })

test("mientras se guarda, el escaneo sigue ocupado: Escanear en gris con el %% y sin anunciar", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(3000)
  local second = Fixtures.RealisticAuctions(3000, first)
  OpenMain()
  WithTickingClock(function()
    ScanToMidSave(first, second)
    expect(ES.Scanner:IsBusy(), "a medio guardar no está ocupado")
    ES:RefreshScanButtons()
    local button = ES:GetMainFrame().scanButton
    expect(not button:IsEnabled(), "Escanear se puede pulsar a medio guardar")
    expect(button:GetText():find("%d+%%"), "Escanear no muestra el progreso: %s", button:GetText())
    expect_eq(ES.postBusy, true, "el panel de vender anunciaría con los precios de antes")
    RunTimers()
    expect(not ES.Scanner:IsBusy(), "el guardado no termina")
    expect(not button:GetText():find("%d+%%"), "al acabar sigue el progreso: %s", button:GetText())
  end)
end, { state = "empty" })

test("en cada fotograma del guardado repartido no hay nada escrito: todo va de una vez al final", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(3000)
  local second = Fixtures.RealisticAuctions(3000, first)
  local steps = 0
  WithTickingClock(function()
    DoScan(first)
    local before = Written()
    expect(before.invest and next(before.invest), "sin precios de Inversiones: la prueba no los comprueba")
    AUCTIONS = second
    NOW = NOW + 16 * 60
    OpenAH()
    ES.Scanner:Start()
    RunUntil(function() return ES.Scanner.phase == "guardar" end, "a guardar el segundo escaneo")
    while ES.Scanner.phase == "guardar" do
      ExpectUnwritten(before, "tras " .. steps .. " fotogramas del guardado")
      NextTimer()
      steps = steps + 1
    end
    local after = Written()
    expect(after.scan ~= before.scan and after.track ~= before.track, "al acabar no se escribió el escaneo")
    expect_eq(after.entries, before.entries + 1, "entradas del historial al acabar")
    RunTimers()
  end)
  expect(steps > MID_SAVE_STEPS + 1, "el guardado duró %d fotogramas: las pruebas que lo paran a medias no paran a medias", steps)
  note("guardado en %d fotogramas, sin nada escrito hasta el último", steps)
end, { state = "empty" })

test("cambiar de modo a mitad del guardado repartido: no queda nada escrito del escaneo", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(3000)
  local second = Fixtures.RealisticAuctions(3000, first)
  WithTickingClock(function()
    local _, before = ScanToMidSave(first, second)
    expect_eq(ES.Scanner.source, "auctionator", "de quién es el escaneo")
    ES:SetOption("noAuctionator", false)
    expect(not ES.Scanner:IsBusy(), "sigue guardando el escaneo de Auctionator en modo Crafter's Journal")
    RunTimers()
    ExpectUnwritten(before, "tras cambiar de modo")
  end)
end, { state = "empty" })

test("botones al leer: como mucho 4 veces por segundo por el progreso, y en cada cambio de fase", function()
  OpenMain()
  local S, calls = ES.Scanner, 0
  local refresh = ES.RefreshScanButtons
  ES.RefreshScanButtons = function(...) calls = calls + 1 return refresh(...) end
  local savedState = S.state
  local ok, err = pcall(function()
    -- Una lectura de 10 s a 60 fps: el progreso cambia en cada fotograma
    S.state = "processing"
    for f = 1, 600 do
      NOW = NOW + 1 / 60
      S.progress = f / 600
      ES:OnScanProgress()
    end
    expect(calls <= 41, "%d repintados por el progreso en 10 s (tope 40 y el del cambio de fase)", calls)
    expect(calls >= 30, "solo %d repintados en 10 s: el %% no avanza", calls)
    local before = calls
    S.state = "saving"
    ES:OnScanProgress()
    expect_eq(calls, before + 1, "repintados al pasar a guardar (cambio de fase)")
  end)
  S.state = savedState
  ES.RefreshScanButtons = refresh
  if not ok then error(err, 0) end
  note("%d repintados en una lectura de 10 s", calls)
end, { state = "empty" })

test("al terminar el escaneo, el botón y la cabecera dejan de mostrar el %% enseguida", function()
  InstallAuctionator()
  OpenMain()
  local auctions = Fixtures.RealisticAuctions(3000)
  WithTickingClock(function()
    AUCTIONS = auctions
    NOW = NOW + 16 * 60
    OpenAH()
    ES.Scanner:Start()
    RunUntil(function() return ES.Scanner.state == "processing" end, "a leer")
    RunUntil(function() return not ES.Scanner:IsBusy() end, "al final del escaneo")
    local main = ES:GetMainFrame()
    expect(not main.scanButton:GetText():find("%d+%%"), "el botón sigue con el %%: %s", main.scanButton:GetText())
    expect(not main.lastScan:GetText():find("%d+%%"), "la cabecera sigue con el %%: %s", main.lastScan:GetText())
    RunTimers()
  end)
end, { state = "empty" })

-- El índice de mercado (Market.lua) se vuelve a construir justo al acabar cada escaneo,
-- repartido entre fotogramas. Con 3 ms fijos, a 144 fps era casi la mitad de cada uno:
-- ahora, el tope del escaneo (FrameBudget) y nunca más de esos 3 ms. Con un reloj que
-- avanza 0,05 ms cada vez que se mira
test("índice de mercado: en cada fotograma, el tope según los fps y nunca más de 3 ms", function()
  InstallAuctionator()
  local saved = debugprofilestop
  debugprofilestop = nil -- (los escaneos, de golpe)
  local ok, err = pcall(function()
    local prev
    for _ = 1, 3 do
      prev = Fixtures.RealisticAuctions(20000, prev)
      DoScan(prev)
    end
  end)
  debugprofilestop = saved
  if not ok then error(err, 0) end
  local track = ES.db.track[ES:RealmKey()]
  for _, case in ipairs({ { fps = 144, budget = 2 }, { fps = 60, budget = 3 } }) do
    FRAMERATE = case.fps
    track.time = track.time + 1 -- (otro índice: se vuelve a construir)
    local clock, steps, worst = 0, 0, 0
    local probe = TIMER_PROBE
    debugprofilestop = function() clock = clock + 0.05 return clock end
    TIMER_PROBE = function(f)
      local c = clock
      f()
      steps = steps + 1
      if clock - c > worst then worst = clock - c end
    end
    ok, err = pcall(function()
      ES.Market:Index()
      RunTimers()
    end)
    TIMER_PROBE, debugprofilestop = probe, saved
    if not ok then error(err, 0) end
    expect(not ES.Market:Index().empty, "a %d fps el índice no se construyó", case.fps)
    expect(steps > 5, "a %d fps el índice no se repartió (%d fotogramas)", case.fps, steps)
    expect(worst <= case.budget + 0.2, "a %d fps, un fotograma de %.2f ms (tope %d)", case.fps, worst, case.budget)
    note("a %d fps: %d fotogramas, el más largo %.2f ms", case.fps, steps, worst)
  end
end, { state = "empty" })

test("un error a mitad del guardado se apunta y se puede volver a escanear", function()
  InstallAuctionator()
  local first = Fixtures.RealisticAuctions(3000)
  DoScan(first)
  local prepare = ES.History.Prepare
  ES.History.Prepare = function() error("historial roto") end
  local ok, err = pcall(DoScan, Fixtures.RealisticAuctions(3000, first))
  ES.History.Prepare = prepare
  if not ok then error(err, 0) end
  expect(not ES.Scanner:IsBusy(), "el escaneo se quedó ocupado tras el error")
  local found = false
  for i = #RECORDED_ERRORS, 1, -1 do
    if RECORDED_ERRORS[i]:find("historial roto", 1, true) then found = true table.remove(RECORDED_ERRORS, i) end
  end
  expect(found, "no se apuntó el error del guardado")
  -- (cuando el servidor lo permita: DoScan espera los 15 min)
  local entries = #ES.History:Entries()
  DoScan(Fixtures.RealisticAuctions(3000))
  expect_eq(#ES.History:Entries(), entries + 1, "el escaneo siguiente no se guardó")
end, { state = "empty" })

test("un error en los precios de Inversiones no tira el guardado del escaneo", function()
  InstallAuctionator()
  local prepare = ES.Invest.PrepareScan
  ES.Invest.PrepareScan = function() error("inversiones rotas") end
  local ok, err = pcall(DoScan, Fixtures.RealisticAuctions(3000))
  ES.Invest.PrepareScan = prepare
  if not ok then error(err, 0) end
  local found = false
  for i = #RECORDED_ERRORS, 1, -1 do
    if RECORDED_ERRORS[i]:find("invest: ", 1, true) and RECORDED_ERRORS[i]:find("inversiones rotas", 1, true) then
      found = true
      table.remove(RECORDED_ERRORS, i)
    end
  end
  expect(found, "no se apuntó el error de Inversiones")
  expect_eq(#ES.History:Entries(), 1, "el escaneo no se guardó")
end, { state = "empty" })

-- Las líneas del registro de escaneos que casan con `pattern`
local function LogLines(pattern)
  local out = {}
  for _, line in ipairs(ES.db.scanLog or {}) do
    if line:find(pattern) then out[#out + 1] = line end
  end
  return out
end

-- Una línea de cada fase, con sus medidas: "leer: 3000 subastas, 12 fotogramas, 48 ms de
-- CPU, el más largo 4.0 ms, 0.0 s de reloj, ? fps (al empezar 60)"
local PHASE_LINE = ": %d+ fotogramas, %d+ ms de CPU, el más largo [%d.]+ ms, [%d.]+ s de reloj, [%d?]+ fps %(al empezar 60%)"
local function ExpectPhaseLines()
  local log = table.concat(ES.db.scanLog or {}, "\n")
  -- (lo que va entre el nombre de la fase y sus medidas: qué se ha leído o resumido)
  for _, p in ipairs({ { "leer", " %d+ subastas," }, { "resumir", " %d+ objetos," }, { "guardar", "" } }) do
    local head = " " .. p[1] .. ":" .. p[2]
    expect(log:find(head .. PHASE_LINE:sub(2)), "%s sin sus medidas:\n%s", p[1], log)
    expect_eq(#LogLines(" " .. p[1] .. ": "), 1, "líneas de " .. p[1])
  end
end

test("registro de escaneos: una línea de llegada y una por fase, con fotogramas, CPU y fps", function()
  InstallAuctionator()
  local auctions = Fixtures.RealisticAuctions(3000)
  WithTickingClock(function() DoScan(auctions) end)
  local arrival = LogLines(" llegada: ")
  expect_eq(#arrival, 1, "líneas de llegada")
  expect(arrival[1]:find("llegada: 3000 subastas en %d+ s %(con evento%), 60 fps"), "llegada: %s", arrival[1])
  ExpectPhaseLines()
end, { state = "empty" })

test("registro de escaneos: un escaneo que tarda 25 s en llegar ocupa una sola línea", function()
  InstallAuctionator()
  local all = Fixtures.RealisticAuctions(2500)
  AUCTIONS = {}
  NOW = NOW + 16 * 60
  OpenAH()
  -- (llegan 100 cada segundo durante 25 s)
  for k = 1, 25 do
    C_Timer.After(k, function()
      for i = (k - 1) * 100 + 1, k * 100 do AUCTIONS[#AUCTIONS + 1] = all[i] end
    end)
  end
  WithTickingClock(function()
    ES.Scanner:Start()
    RunTimers(60)
  end)
  expect(not ES.Scanner:IsBusy(), "el escaneo no termina")
  expect_eq(ES.db.scans[ES:RealmKey()].total, 2500, "subastas guardadas")
  local arrival = LogLines(" llegada: ")
  expect_eq(#arrival, 1, "líneas de llegada")
  local secs = tonumber(arrival[1]:match("llegada: 2500 subastas en (%d+) s"))
  expect(secs and secs >= 25, "llegada: %s", arrival[1])
  expect_eq(#LogLines("llegando"), 0, "líneas de «llegando» (una por segundo)")
  expect(#ES.db.scanLog <= 40, "el registro tiene %d líneas", #ES.db.scanLog)
  ExpectPhaseLines()
end, { state = "empty" })

-- Lo guardado tras un escaneo (copia), para comparar dos formas de guardarlo
local function SavedState()
  local key = ES:RealmKey()
  local h = ES.History:Entries(key)
  local entry = h[#h]
  return Copy({ scan = ES.db.scans[key], snap = entry and entry.snap, stuck = entry and entry.stuck,
    track = ES.db.track and ES.db.track[key], invest = ES.db.investPrices and ES.db.investPrices[key] })
end

test("repartido entre fotogramas, lo guardado es idéntico a guardarlo todo de golpe", function()
  InstallAuctionator()
  local scans = { Fixtures.RealisticAuctions(30000) }
  scans[2] = Fixtures.RealisticAuctions(30000, scans[1])
  local start = NOW
  -- Repartido: cada fase en muchos fotogramas
  local split, frames = {}, 0
  WithTickingClock(function()
    for i, auctions in ipairs(scans) do
      local probe = TIMER_PROBE
      TIMER_PROBE = function(f) if ES.Scanner.phase == "guardar" then frames = frames + 1 end f() end
      NOW = start + (i - 1) * 3600 -- (la misma hora en las dos formas)
      DoScan(auctions)
      TIMER_PROBE = probe
      split[i] = SavedState()
    end
  end)
  expect(frames > 20, "el guardado no se repartió (%d fotogramas)", frames)
  -- De golpe (sin debugprofilestop), desde lo mismo que había antes
  ES.db.scans, ES.db.track, ES.db.history, ES.db.investPrices = {}, nil, {}, nil
  ES.db.lastFullScan = {}
  Auctionator.SavedState.TimeOfLastReplicateScan = nil
  NOW = start
  local saved = debugprofilestop
  debugprofilestop = nil
  local ok, err = pcall(function()
    for i, auctions in ipairs(scans) do
      NOW = start + (i - 1) * 3600
      DoScan(auctions)
      SameDeep(SavedState(), split[i], "escaneo " .. i)
    end
  end)
  debugprofilestop = saved
  if not ok then error(err, 0) end
  local s = split[2]
  expect(s.stuck and #s.stuck > 100 and s.invest and next(s.invest), "lo comparado está vacío: la prueba no comprueba nada")
  note("guardado de los dos escaneos en %d fotogramas: igual que de golpe", frames)
end, { state = "empty" })

---------------------------------------------------------------------------
-- Tras un escaneo, el addon ayuda al recolector de basura (Jobs.CollectGarbage)
---------------------------------------------------------------------------
test("tras un escaneo grande, la basura se recoge en segundos", function()
  InstallAuctionator()
  local auctions = Fixtures.RealisticAuctions(BIG_SCAN)
  KB()
  collectgarbage("stop") -- (el recolector automático parado: solo recoge lo que ayude el addon)
  local ok, err = pcall(DoScan, auctions)
  RunTimers(10)
  local raw = collectgarbage("count")
  collectgarbage("restart")
  if not ok then error(err, 0) end
  local live = KB()
  note("al acabar %.1f MB; tras recoger toda la basura %.1f MB (+%.0f %%)", raw / 1024, live / 1024, (raw / live - 1) * 100)
  expect(raw <= live * 1.25, "quedan %.1f MB sin recoger sobre %.1f MB (tope 25 %%)", (raw - live) / 1024, live / 1024)
end, { state = "empty" })

-- Ayuda al recolector con un reloj de mentira: cost(n) es lo que tarda el paso n y
-- done(n) si con él acaba un ciclo. Devuelve los fotogramas: { ms, pasos, el más caro }
local function GCFrames(cost, done, maxFrames)
  local real, savedClock = collectgarbage, debugprofilestop
  local clock, steps, frames, frame = 0, 0, {}, nil
  debugprofilestop = function() return clock end
  collectgarbage = function(opt, ...)
    if opt ~= "step" then return real(opt, ...) end
    steps = steps + 1
    local c = cost(steps)
    clock = clock + c
    if frame then
      frame.steps = frame.steps + 1
      if c > frame.top then frame.top = c end
    end
    return done and done(steps) or false
  end
  local ok, err = pcall(function()
    ES.Jobs.CollectGarbage()
    for _ = 1, maxFrames or 20 do
      local t = table.remove(TIMERS, 1)
      if not t then break end
      local before = clock
      frame = { steps = 0, top = 0 }
      t.f()
      frame.ms = clock - before
      frames[#frames + 1] = frame
      frame = nil
    end
  end)
  collectgarbage, debugprofilestop = real, savedClock
  local left = #TIMERS
  for i = #TIMERS, 1, -1 do TIMERS[i] = nil end
  if not ok then error(err, 0) end
  return frames, steps, left
end

test("ayudar al recolector: como mucho 2 ms por fotograma", function()
  local frames, steps = GCFrames(function() return 0.3 end)
  local worst = 0
  for _, f in ipairs(frames) do worst = math.max(worst, f.ms) end
  note("%d pasos en %d fotogramas; el más largo %.1f ms", steps, #frames, worst)
  expect(#frames > 1 and steps > 0, "no ayudó al recolector")
  -- (antes daba pasos hasta pasarse: 7 de 0.3 ms, 2.1 ms)
  expect(worst <= ES.Jobs.GC_BUDGET + 1e-9, "un fotograma de %.1f ms (tope %.1f)", worst, ES.Jobs.GC_BUDGET)
end, { state = "empty" })

-- Como en el juego tras un escaneo grande (medido): casi todos los pasos tardan
-- centésimas, hay tramos de 0.5 ms por paso, y alguno suelto recorre de golpe una tabla
-- enorme y tarda más que todo el tope
test("ayudar al recolector: con pasos de coste variable no se pasa del tope, y el paso que no cabe en ninguno no lo atasca", function()
  local HUGE = 150
  local function Cost(n)
    if n == HUGE then return 2.5 end
    if n > 60 and n <= 120 then return 0.45 end
    return 0.01
  end
  local frames, steps, left = GCFrames(Cost, function(n) return n == 200 or n == 400 end, 100)
  local worst, over = 0, {}
  for i, f in ipairs(frames) do
    -- Solo se puede pasar el fotograma del paso enorme, y con él solo (no se empieza otro detrás)
    if f.top < 2.5 then
      worst = math.max(worst, f.ms)
      if f.ms > ES.Jobs.GC_BUDGET + 1e-9 then over[#over + 1] = string.format("#%d %.2f ms (%d pasos)", i, f.ms, f.steps) end
    end
  end
  note("%d pasos en %d fotogramas; sin contar el del paso enorme, el más largo %.2f ms", steps, #frames, worst)
  expect(#over == 0, "fotogramas por encima del tope de %.1f ms: %s", ES.Jobs.GC_BUDGET, table.concat(over, ", "))
  expect_eq(steps, 400, "pasos del recolector (acaba al segundo ciclo, en el paso 400)")
  expect_eq(left, 0, "acabados los dos ciclos, sigue programado")
end, { state = "empty" })

test("ayudar al recolector: si el juego no deja, el escaneo se guarda igual y sin errores", function()
  InstallAuctionator()
  local real = collectgarbage
  local tried = 0
  collectgarbage = function(opt, ...)
    if opt == "step" then tried = tried + 1 error("collectgarbage: no permitido") end
    return real(opt, ...)
  end
  local ok, err = pcall(DoScan, Fixtures.RealisticAuctions(3000))
  collectgarbage = real
  if not ok then error(err, 0) end
  expect(tried > 0, "no llegó a intentarlo")
  expect(ES.db.scans[ES:RealmKey()], "no se guardó el escaneo")
  -- Y sin collectgarbage
  collectgarbage = nil
  ok, err = pcall(DoScan, Fixtures.RealisticAuctions(3000))
  collectgarbage = real
  if not ok then error(err, 0) end
  expect_eq(ES.db.scans[ES:RealmKey()].total, 3000, "no se guardó el segundo escaneo")
end, { state = "empty" })

test("ayudar al recolector: en combate espera a que acabe", function()
  InstallAuctionator()
  local real = collectgarbage
  local steps = 0
  collectgarbage = function(opt, ...)
    if opt == "step" then steps = steps + 1 return false end
    return real(opt, ...)
  end
  IN_COMBAT = true
  local ok, err = pcall(DoScan, Fixtures.RealisticAuctions(3000))
  local inCombat = steps
  IN_COMBAT = false
  if ok then ok, err = pcall(RunTimers, 5) end
  collectgarbage = real
  if not ok then error(err, 0) end
  expect_eq(inCombat, 0, "pasos del recolector en combate")
  expect(steps > 0, "al salir del combate no ayudó al recolector")
end, { state = "empty" })

-- (spec auction-house-detection) La neutral: subastador sin facción en una ciudad
-- goblin (Gadgetzan en Tanaris, 1446; Bahía del Botín en Tuercespina, 1434)
test("AH neutral: sin soporte, sin errores", function()
  NPC_FACTION = nil
  SetPlayerMap(1446)
  OpenAH()
  expect(ES.neutralAH, "no detecta la neutral")
  expect(not ES.ahOpen, "la neutral cuenta como AH abierta")
  NPC_FACTION = "Alliance"
end, { state = "scan" })

test("AH neutral: también en Bahía del Botín (Tuercespina)", function()
  NPC_FACTION = nil
  SetPlayerMap(1434)
  OpenAH()
  expect(ES.neutralAH, "no detecta la neutral de Bahía del Botín")
  expect(not ES.ahOpen, "la neutral cuenta como AH abierta")
end, { state = "scan" })

-- El subastador Skyborne de Valanaar (zona de WoW Forever) no tiene facción, pero
-- conecta con la AH de tu facción: antes contaba como la neutral y el addon no escaneaba
test("AH sin facción fuera de las ciudades goblin (Skyborne): es la de tu facción", function()
  local text = ES.L["Crafter's Journal aún no funciona en la Casa de Subastas neutral. Aquí no escanea ni abre sus ventanas; tus rutas y precios siguen siendo los de la Casa de Subastas de tu facción."]
  NPC_FACTION = nil
  SetPlayerMap(9999) -- (un mapa que no es Tuercespina, Tanaris ni Cuna del Invierno)
  OpenAH()
  expect(not ES.neutralAH, "Skyborne cuenta como la neutral")
  expect(ES.ahOpen, "Skyborne no cuenta como AH abierta")
  expect(not ES:IsNeutralAH(), "Skyborne usa la comisión de la neutral")
  local d = ES.ConfirmFrame and ES.ConfirmFrame()
  expect(not (d and d:IsShown() and d.text._text == text), "sale el aviso de la neutral en Skyborne")
end, { state = "scan" })

test("AH sin facción y el juego no da el mapa: es la de tu facción", function()
  NPC_FACTION = nil
  SetPlayerMap(nil)
  OpenAH()
  expect(not ES.neutralAH, "sin mapa cuenta como la neutral")
  expect(ES.ahOpen, "sin mapa no cuenta como AH abierta")
end, { state = "scan" })

-- El mapa queda en el diario del escaneo, para ver en el juego qué mapa da cada AH
test("al abrir la AH, el diario del escaneo apunta el mapa", function()
  SetPlayerMap(1453)
  OpenAH()
  local found
  for _, line in ipairs(ES.db.scanLog or {}) do
    if line:find("mapa 1453", 1, true) then found = true end
  end
  expect(found, "el diario no apunta el mapa: %s", table.concat(ES.db.scanLog or {}, " | "))
end, { state = "scan" })

-- Antes era una línea en el chat que pasaba desapercibida
test("AH neutral: una ventana avisa de que aún no funciona (una vez por sesión, sin casilla ni opción)", function()
  local text = ES.L["Crafter's Journal aún no funciona en la Casa de Subastas neutral. Aquí no escanea ni abre sus ventanas; tus rutas y precios siguen siendo los de la Casa de Subastas de tu facción."]
  NPC_FACTION = nil
  SetPlayerMap(1446)
  OpenAH()
  local d = expect(ES.ConfirmFrame(), "no sale ninguna ventana")
  expect(d:IsShown(), "no sale la ventana del aviso")
  expect_eq(d.text._text, text, "texto del aviso")
  expect(d.ok:IsShown() and not d.cancel:IsShown(), "el aviso debería tener un solo botón (Aceptar)")
  -- Ya no se apaga: sin «No volver a mostrar este aviso» y sin opción
  expect(not d.check:IsShown() and not d.note:IsShown(), "el aviso tiene la casilla para apagarlo")
  for _, o in ipairs(ES.OPTIONS) do expect(o.key ~= "noNeutralAHNotice", "sigue la opción del aviso") end
  -- Al cerrar la AH se va
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  expect(not d:IsShown(), "el aviso sigue tras cerrar la AH")
  -- Una vez por sesión
  OpenAH()
  expect(not d:IsShown(), "el aviso sale en cada visita")
  -- En otra sesión vuelve (aunque estuviera apagado con la opción de antes); Aceptar lo cierra
  ES.db.noNeutralAHNotice = true
  ES.neutralWarned = nil
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
  OpenAH()
  expect(d:IsShown(), "el aviso no vuelve en otra sesión")
  d.ok:GetScript("OnClick")(d.ok)
  expect(not d:IsShown(), "Aceptar no cierra el aviso")
  NPC_FACTION = "Alliance"
end, { state = "scan" })

-- Anunciar en la AH (spec ah-posting) ---------------------------------------------
-- GitHub #10: cuando la AH pide confirmar un anuncio del addon (PostItem devuelve
-- needsConfirmation), el «Aceptar» del juego no hace nada con él: el addon esconde esa
-- ventana, pregunta con la suya y confirma con ConfirmPostItem / ConfirmPostCommodity

local POST_ITEM = 2318 -- Light Leather
local function Before(key) return (ES.L[key]:match("^(.-)%%")) end
local function SaidSince(from, text)
  for i = from + 1, #PRINTS do if PRINTS[i]:find(text, 1, true) then return PRINTS[i] end end
end

-- La AH de Forever simulada mientras dura `fn(ah)`. opts.needs: la AH pide confirmar;
-- opts.commodity: es un material; opts.confirmError: confirmar da error. ah.calls: las
-- llamadas a la AH con sus argumentos; ah.popup: la ventana de confirmación del juego
local function PostingAH(opts, fn)
  local saved = { C_AuctionHouse, ItemLocation, ES.IsAuctionHouseOpen, StaticPopup_Visible, StaticPopup_Hide }
  local ah = { calls = {}, popup = false }
  local function Call(name, needs, fails)
    return function(...)
      ah.calls[#ah.calls + 1] = { name, ... }
      if fails then error("Item not found") end
      if needs then
        ah.popup = true -- (el juego saca su ventana con el aviso)
        FireEvent("AUCTION_HOUSE_POST_WARNING")
      end
      return needs
    end
  end
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return true end,
    GetItemCommodityStatus = function() return opts.commodity and 2 or 1 end,
    PostItem = Call("PostItem", opts.needs), PostCommodity = Call("PostCommodity", opts.needs),
    ConfirmPostItem = Call("ConfirmPostItem", false, opts.confirmError),
    ConfirmPostCommodity = Call("ConfirmPostCommodity", false, opts.confirmError),
  }
  ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
  StaticPopup_Visible = function(name) return name == "AUCTION_HOUSE_POST_WARNING" and ah.popup end
  StaticPopup_Hide = function(name) if name == "AUCTION_HOUSE_POST_WARNING" then ah.popup = false end end
  ES.IsAuctionHouseOpen = function() return true end
  BAGS[POST_ITEM] = 5
  ES.Ledger.pendingPost, ES.Ledger.ahBusy = nil, nil
  local ok, err = pcall(fn, ah)
  local d = ES.ConfirmFrame()
  if d then d.pending = nil d:Hide() end
  ES.Ledger.pendingPost, BAGS[POST_ITEM] = nil, nil
  C_AuctionHouse, ItemLocation, ES.IsAuctionHouseOpen, StaticPopup_Visible, StaticPopup_Hide = unpack(saved, 1, 5)
  if not ok then error(err, 0) end
end

test("pregunta sin casilla (noCheck): siempre pregunta, y Escape la cancela", function()
  local yes, cancels = 0, 0
  ES.db.noBulkConfirm = true -- (un aviso apagado con su casilla)
  ES:Confirm({ key = "noBulkConfirm", title = "T", text = "X", onYes = function() yes = yes + 1 end })
  expect_eq(yes, 1, "con la opción apagada, el aviso normal no se hace sin preguntar")
  ES:Confirm({ noCheck = true, title = "T", text = "X", onYes = function() yes = yes + 1 end,
    onCancel = function() cancels = cancels + 1 end })
  local d = ES.ConfirmFrame()
  expect(d._shown and yes == 1, "la pregunta sin casilla se hizo sin preguntar")
  expect(not d.check._shown and not d.note._shown, "la pregunta sin casilla enseña la casilla")
  d:Hide() -- (Escape)
  expect_eq(cancels, 1, "Escape no cancela la pregunta")
  ES.db.noBulkConfirm = nil
  ES:Confirm({ key = "noBulkConfirm", title = "T", text = "X", onYes = function() end, onNo = function() yes = -1 end })
  expect(d.check._shown, "el aviso normal ya no enseña su casilla")
  d:Hide()
  expect(yes ~= -1, "Escape hizo la acción de «No» (onNo)")
end, { state = "scan" })

test("fit-ui-texts: los botones de la pregunta crecen con su texto y la ventana con ellos", function()
  local long = "Mettre en vente quand même" -- (el «Anunciar igual» francés: no cabía en 120 px)
  ES:Confirm({ noCheck = true, title = "T", text = "X", yes = long, no = "Non", onYes = function() end })
  local d = ES.ConfirmFrame()
  local okW, noW, dW = rawget(d.ok, "_width"), rawget(d.cancel, "_width"), rawget(d, "_width")
  expect(okW >= d.ok:GetTextWidth() + 16, "«%s» (%d px) no cabe en su botón (%s)", long, d.ok:GetTextWidth(), tostring(okW))
  expect_eq(noW, 120, "el botón corto, como siempre")
  expect(dW >= 2 * okW + 8 + 32, "los botones se salen de la ventana: %s y %s en %s", tostring(okW), tostring(noW), tostring(dW))
  d:Hide()
  -- Con textos cortos, todo como antes
  ES:Confirm({ noCheck = true, title = "T", text = "X", onYes = function() end })
  expect(rawget(d.ok, "_width") == 120 and rawget(d, "_width") == 380, "con textos cortos cambió el tamaño: %s, %s",
    tostring(rawget(d.ok, "_width")), tostring(rawget(d, "_width")))
  d:Hide()
end, { state = "scan" })

test("fit-ui-texts: los botones del aviso del escaneo automático caben en los 4 idiomas", function()
  ES.Scanner.AuctionatorSlash = function() return true end
  OpenAH()
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES.lang = lang
    ES.db.noAutoscanNotice = nil
    ES:ShowAutoscanNotice(15)
    local n = expect(ES.autoscanNotice, "no sale el aviso")
    local sum = 0
    for _, b in ipairs({ n.options, n.never }) do
      local w = rawget(b, "_width")
      sum = sum + w
      expect(w >= b:GetTextWidth() + 16, "[%s] «%s» (%d px) no cabe en su botón (%d)", lang, b:GetText(), b:GetTextWidth(), w)
    end
    expect(rawget(n, "_width") >= sum + 8 + 12, "[%s] los botones se salen del aviso", lang)
    n:Hide()
  end
  ES.lang = "es"
end, { state = "scan" })

-- Anuncia 5 a 1g cada uno, 24 h, y deja pasar el fotograma. Devuelve la pregunta del addon
local function Post()
  ES.Ledger:PostOnAH(POST_ITEM, 5, 10000, 24)
  RunTimers(0)
  local d = ES.ConfirmFrame()
  return d and d._shown and d.pending and d or nil
end

-- El panel de vender de la AH decía «2 × 8s 99c» y anunciaba a 8s: se perdían los cobres
-- (Discord). Todo anuncio va con cobres (Forever los admite)
test("anunciar con cobres: el panel de vender anuncia a 8s 99c, no a 8s", function()
  PostingAH({ commodity = true }, function(ah)
    ES.Earn.SetLive(POST_ITEM, 899)
    ES.AuctionSell.Post(POST_ITEM, 2, 899, 8)
    local call = expect(ah.calls[1], "no llama a la AH")
    expect_eq(call[1], "PostCommodity", "llamada")
    expect_eq(call[5], 899, "precio anunciado")
    ES.Ledger.pendingPost = nil
    ES.Ledger:PostOnAH(POST_ITEM, 1, 12345, 2) -- (anunciar directamente, igual)
    call = expect(ah.calls[2], "no llama a la AH la segunda vez")
    expect_eq(call[5], 12345, "precio con cobres")
  end)
end, { state = "scan" })

-- La duración elegida en la ventana de vender (ES.db.auctionHours) vale también para lo
-- que anuncia la ruta (Sell.Post sin duración); sin fijar, 24 h
test("duración elegida: lo que anuncia la ruta va con ella (sin fijar, 24 h)", function()
  PostingAH({ commodity = true }, function(ah)
    ES.Earn.SetLive(POST_ITEM, 899)
    for i, case in ipairs({ { nil, 3, 24 }, { 2, 1, 2 }, { 8, 2, 8 }, { 24, 3, 24 } }) do
      ES.db.auctionHours = case[1]
      ES.Ledger.pendingPost = nil
      ES.AuctionSell.Post(POST_ITEM, 2, 899, nil) -- (como la ruta: SaleAction, ProfessionUI.lua)
      local call = expect(ah.calls[i], "no llama a la AH")
      expect_eq(call[3], case[2], tostring(case[1]) .. " h: índice de duración de la AH")
    end
    ES.db.auctionHours = nil
  end)
end, { state = "scan" })

-- (simplify-addon-options, Bruno 18-12) Anunciar ya no pregunta: ni «¿Anunciar N × X?» con
-- varias unidades ni «Precios de la AH viejos» con un escaneo viejo (anunciar comprueba la
-- AH en vivo: ese doble clic hace de confirmación). Aunque quede guardado de las opciones
-- quitadas, anuncia directamente y no escanea
test("anunciar no pregunta: ni con varias unidades ni con precios viejos", function()
  ES.CommunityPrices.STALE_MINUTES = 60 -- (corte de 1 h)
  PostingAH({ commodity = true }, function(ah)
    local scan = ES.db.scans[ES:RealmKey()]
    local when, start = scan.time, ES.Scanner.Start
    local scans = 0
    ES.Scanner.Start = function() scans = scans + 1 end
    local ok, err = pcall(function()
      scan.time = time() - 2 * 3600 - 60
      ES.db.noPostConfirm, ES.db.noOldPricesConfirm = nil, nil
      ES.Earn.SetLive(POST_ITEM, 899)
      ES.AuctionSell.Post(POST_ITEM, 5, 899, 8)
      local d = ES.ConfirmFrame()
      expect(not (d and d._shown), "pregunta antes de anunciar")
      local call = expect(ah.calls[1], "no anuncia directamente")
      if call then expect_eq(call[5], 899, "precio anunciado") end
      expect_eq(scans, 0, "escanea al anunciar")
      -- La línea naranja de la ventana sigue diciendo que el escaneo es viejo
      expect(tostring(ES.Ledger:PostPriceWarning()):find("2 h", 1, true), "la línea naranja no dice la edad")
    end)
    scan.time, ES.Scanner.Start = when, start
    if not ok then error(err, 0) end
  end)
end, { state = "scan" })

-- Discord 25-12 (Elementals Deck a ~70g valiendo 360g, con un clic): se pregunta SOLO si queda
-- muy por debajo de lo que vale o si no se pudo comparar y vale mucho (confirm-cheap-post). Con el
-- aviso de la fila (one-post-flow; los cuatro sitios, en posting.lua), hasta la AH de verdad
local function CheapCase(c, fn)
  local M, Earn = ES.Market, ES.Earn
  local scan = ES.db.scans[ES:RealmKey()]
  local saved = { M.ReferencePrice, M.UsualPrice, M.AuctionatorPrice, scan.items[POST_ITEM] }
  M.ReferencePrice = function() return c.usual end
  M.UsualPrice = function() return c.usual end
  M.AuctionatorPrice = function() return c.auctionator end
  scan.items[POST_ITEM] = c.scan and { minUnit = c.scan } or nil
  Earn.ClearLive()
  ES.AuctionSell.ResetAutoCheck() -- (otra visita a la AH: sin lo elegido en la anterior)
  if c.live ~= nil then Earn.SetLive(POST_ITEM, c.live) end
  local ok, err = pcall(PostingAH, c.ah or {}, fn)
  Earn.ClearLive()
  M.ReferencePrice, M.UsualPrice, M.AuctionatorPrice, scan.items[POST_ITEM] = saved[1], saved[2], saved[3], saved[4]
  if not ok then error(err, 0) end
end
local function Offered(id)
  local kind, text, why = ES.AuctionSell.Notice("panel", id or POST_ITEM)
  return kind == "offer" and { text = tostring(text), why = why } or nil
end
local G = 10000
local CHEAP_CASES = {
  { "suelto a 76g, lo habitual 360g", { live = 76 * G, usual = 360 * G }, 360 * G, 1, true },
  { "suelto a 76g, 360g en Auctionator y 61g de habitual", { live = 76 * G, usual = 61 * G, auctionator = 360 * G }, 76 * G, 1, true },
  { "sin habitual ni Auctionator, 360g en el escaneo", { live = 76 * G, scan = 360 * G }, 360 * G, 1, true },
  { "la AH no contesta, 76g", {}, 76 * G, 1, true },
  { "nadie más lo vende, 76g", { live = false }, 76 * G, 1, true },
  { "a su precio", { live = 350 * G, usual = 360 * G }, 360 * G, 1, false },
  { "justo en dos tercios", { live = 240 * G, usual = 360 * G, scan = 240 * G }, 240 * G, 1, false },
  { "algo por encima de lo habitual", { live = 80 * G, usual = 61 * G }, 76 * G, 1, false },
  { "seis veces lo habitual", { live = 360 * G, usual = 61 * G }, 76 * G, 1, true },
  { "un material que baja unos cobres", { live = 100, usual = 300, ah = { commodity = true } }, 300, 5, false },
  { "sin comparar, pero vale poco", { live = false }, 2 * G, 5, false },
}

test("anunciar demasiado barato o caro: otro clic solo si se sale de lo normal o no se pudo comparar", function()
  for _, c in ipairs(CHEAP_CASES) do
    local name, case, unit, n, ask = c[1], c[2], c[3], c[4], c[5]
    CheapCase(case, function(ah)
      local price = type(case.live) == "number" and case.live or unit
      local function Click() ES.AuctionSell.Post(POST_ITEM, n, price, 24, nil, nil, "panel") end
      Click()
      local d = Offered()
      if not ask then
        expect(not d, "%s: pide otro clic sin hacer falta", name)
        expect_eq(#ah.calls, 1, name .. ": anuncios con un clic")
        return
      end
      if not expect(d, "%s: anuncia con un clic", name) then return end
      expect(d.text:find(ES.MoneyExact(price), 1, true) and d.why, "%s: no dice a cuánto o por qué: %s", name, d.text)
      Click()
      expect_eq(#ah.calls, 0, name .. ": un doble clic anuncia")
      NOW = NOW + 1
      Click()
      expect_eq(#ah.calls, 1, name .. ": el segundo clic no anuncia")
      if ah.calls[1] then expect_eq(ah.calls[1][6], price, name .. ": precio anunciado") end
    end)
  end
end, { state = "scan" })

test("ha bajado desde el escaneo: otro clic; aceptado, no se repite en esa visita al mismo precio", function()
  local Sell = ES.AuctionSell
  local function Click(price) Sell.Post(POST_ITEM, 1, price, 24, nil, nil, "panel") end
  -- (la fila ya enseña el precio de ahora: aun así se dice, que es menos de lo que esperabas)
  CheapCase({ live = 146033, usual = 182530, scan = 182530 }, function(ah)
    Click(146033)
    local d = expect(Offered(), "14g 60s contando con 18g 25s: no avisa")
    if not d then return end
    expect_eq(d.why, ES.L["ha bajado"], "el motivo")
    NOW = NOW + 1
    Click(146033)
    expect_eq(ah.calls[1] and ah.calls[1][6], 146033, "al cobre")
    ES.Ledger.pendingPost = nil
    Click(146033)
    expect_eq(#ah.calls, 2, "vuelve a avisar de lo mismo")
    -- Si el precio cambia, o en la visita siguiente, avisa
    ES.Ledger.pendingPost = nil
    ES.Earn.SetLive(POST_ITEM, 140000)
    Click(140000)
    expect(Offered(), "con otro precio no avisa")
    ES.Earn.SetLive(POST_ITEM, 146033)
    Sell.ResetAutoCheck()
    Click(146033)
    expect(Offered(), "en otra visita no avisa")
  end)
  -- Por unos cobres, o si baja menos del 5 %, iguala con un clic
  for _, c in ipairs({ { live = 80, usual = 100, scan = 100 }, { live = 96 * G, usual = 100 * G, scan = 100 * G } }) do
    CheapCase(c, function(ah)
      Click(c.live)
      expect(not Offered(), "a %d: avisa sin hacer falta", c.live)
      expect_eq(#ah.calls, 1, "anuncios a " .. c.live)
    end)
  end
end, { state = "scan" })

test("muy barato: avisa siempre, aunque ya lo aceptaras", function()
  CheapCase({ live = 76 * G, usual = 360 * G }, function(ah)
    for i = 1, 2 do
      ES.AuctionSell.Post(POST_ITEM, 1, 76 * G, 24, nil, nil, "panel")
      local d = expect(Offered(), "la vez %d no avisa", i)
      if not d then return end
      expect_eq(d.why, ES.L["muy barato"], "el motivo")
      NOW = NOW + 1
      ES.AuctionSell.Post(POST_ITEM, 1, 76 * G, 24, nil, nil, "panel")
      expect_eq(#ah.calls, i, "anuncios")
      ES.Ledger.pendingPost = nil
    end
  end)
end, { state = "scan" })

test("si la AH pide confirmar después del aviso, su pregunta sale y se queda", function()
  CheapCase({ live = 76 * G, usual = 360 * G, ah = { needs = true } }, function(ah)
    ES.AuctionSell.Post(POST_ITEM, 1, 76 * G, 24, nil, nil, "panel")
    NOW = NOW + 1
    ES.AuctionSell.Post(POST_ITEM, 1, 76 * G, 24, nil, nil, "panel")
    local d = ES.ConfirmFrame()
    if not expect(d and d._shown and d.pending, "la pregunta de la AH no sale") then return end
    d.ok:GetScript("OnClick")(d.ok)
    expect_eq(ah.calls[2] and ah.calls[2][1], "ConfirmPostItem", "lo que hace el «Sí»")
    expect(not d._shown, "la pregunta sigue abierta")
  end)
end, { state = "scan" })

-- El corte de precios viejos (6 h fijas; CommunityPrices.STALE_MINUTES) decide la línea
-- naranja de la ventana de vender: con un corte de 30 min, un escaneo de hace 45 min
-- está viejo; con el de verdad (6 h), no
test("precios viejos: la línea naranja de la ventana de vender usa el corte de 6 h", function()
  PostingAH({ commodity = true }, function(ah)
    local scan = ES.db.scans[ES:RealmKey()]
    local when = scan.time
    local ok, err = pcall(function()
      scan.time = time() - 45 * 60
      expect_eq(ES.CommunityPrices.StaleMinutes(), 360, "el corte no es de 6 h")
      expect(ES.Ledger:PostPriceWarning() == nil, "con 6 h, línea naranja con 45 min")
      ES.db.scanStaleMinutes = 30 -- (guardado de la opción quitada: ya no cuenta)
      expect(ES.Ledger:PostPriceWarning() == nil, "lo guardado de «Precios viejos a partir de» sigue contando")
      ES.db.scanStaleMinutes = nil
      ES.CommunityPrices.STALE_MINUTES = 30
      expect(tostring(ES.Ledger:PostPriceWarning()):find("45 min", 1, true), "la línea naranja no dice la edad")
    end)
    scan.time = when
    if not ok then error(err, 0) end
  end)
end, { state = "scan" })

test("la AH pide confirmar un anuncio del addon: sale su pregunta, sin «no confirmó»", function()
  PostingAH({ needs = true }, function(ah)
    local from = #PRINTS
    local d = expect(Post(), "no sale la pregunta del addon")
    expect(not ah.popup, "la ventana de confirmación del juego sigue a la vista")
    expect(not d.check._shown, "la pregunta lleva la casilla «No volver a mostrar este aviso»")
    local text = tostring(d.text:GetText())
    expect(text:find("5", 1, true) and text:find("24", 1, true), "la pregunta no dice qué se anuncia: %s", text)
    RunTimers(10)
    expect(not SaidSince(from, Before("La Casa de Subastas no confirmó el anuncio de %s: míralo en Subastas.")),
      "con la pregunta abierta, el chat dice que la AH no confirmó el anuncio")
    expect(#ah.calls == 1, "se confirmó sin pulsar «Sí»")
  end)
end, { state = "scan" })

test("la AH no pide confirmar: no sale ninguna pregunta", function()
  PostingAH({}, function(ah)
    expect(not Post(), "sale una pregunta aunque la AH no pidió confirmar")
    FireEvent("AUCTION_HOUSE_AUCTION_CREATED")
    expect(ES.Ledger.pendingPost == nil, "el anuncio no se dio por hecho")
  end)
end, { state = "scan" })

test("«Sí» confirma el mismo anuncio y espera la respuesta de la AH", function()
  for _, commodity in ipairs({ false, true }) do
    PostingAH({ needs = true, commodity = commodity }, function(ah)
      local from = #PRINTS
      local d = expect(Post(), "no sale la pregunta del addon")
      d.ok:GetScript("OnClick")(d.ok)
      local post, confirm = ah.calls[1], expect(ah.calls[2], "«Sí» no confirmó el anuncio")
      expect_eq(confirm[1], commodity and "ConfirmPostCommodity" or "ConfirmPostItem", "lo que se llama al confirmar")
      for i = 2, 6 do expect(confirm[i] == post[i], "argumento %d distinto del anuncio: %s / %s", i - 1, tostring(confirm[i]), tostring(post[i])) end
      expect(not d._shown, "la pregunta sigue abierta tras «Sí»")
      FireEvent("AUCTION_HOUSE_AUCTION_CREATED")
      expect(SaidSince(from, Before("Anunciados %d de %s a %s cada uno (%d h).")), "confirmado, el chat no dice «Anunciados»")
      expect(ES.Ledger.pendingPost == nil, "tras crearse queda un anuncio pendiente")
    end)
  end
end, { state = "scan" })

test("«Sí» y la AH no responde: «no confirmó» a los 4 s del «Sí»", function()
  PostingAH({ needs = true }, function()
    local noConfirm = Before("La Casa de Subastas no confirmó el anuncio de %s: míralo en Subastas.")
    local from = #PRINTS
    local d = expect(Post(), "no sale la pregunta del addon")
    NOW = NOW + 3 -- (tardas 3 s en contestar; RunTimers solo avanza la hora hasta un temporizador)
    d.ok:GetScript("OnClick")(d.ok)
    NOW = NOW + 3.5 -- (6,5 s desde el anuncio, 3,5 desde el «Sí»)
    RunTimers(0)
    expect(not SaidSince(from, noConfirm), "«no confirmó» contando desde el anuncio, no desde el «Sí»")
    RunTimers(1)
    expect(SaidSince(from, noConfirm), "sin respuesta tras el «Sí», el chat no dice que la AH no confirmó")
  end)
end, { state = "scan" })

test("«Sí» y la AH rechaza el anuncio: el chat dice cuál fue el error", function()
  ERR_AUCTION_DATABASE_ERROR = ERR_AUCTION_DATABASE_ERROR or "Internal auction error" -- (texto del juego)
  PostingAH({ needs = true }, function()
    expect(ES.Ledger.IsAuctionError(ERR_AUCTION_DATABASE_ERROR), "el error de prueba no cuenta como de la AH: la prueba no prueba nada")
    local from = #PRINTS
    local d = expect(Post(), "no sale la pregunta del addon")
    d.ok:GetScript("OnClick")(d.ok)
    FireEvent("UI_ERROR_MESSAGE", 1, ERR_AUCTION_DATABASE_ERROR)
    expect(SaidSince(from, ERR_AUCTION_DATABASE_ERROR), "el chat no dice que la AH rechazó el anuncio confirmado")
    expect(ES.Ledger.pendingPost == nil, "tras el rechazo queda un anuncio pendiente")
  end)
end, { state = "scan" })

test("«Sí» y confirmar da error: lo dice y no queda nada pendiente", function()
  PostingAH({ needs = true, confirmError = true }, function()
    local from = #PRINTS
    local d = expect(Post(), "no sale la pregunta del addon")
    d.ok:GetScript("OnClick")(d.ok)
    expect(SaidSince(from, ES.L["No se pudo anunciar: "]), "el error al confirmar no sale en el chat")
    expect(ES.Ledger.pendingPost == nil, "tras el error queda un anuncio pendiente")
  end)
end, { state = "scan" })

test("«No», Escape o cerrar la AH cancelan el anuncio sin falsas alarmas", function()
  for _, how in ipairs({ "No", "Escape", "cerrar la AH" }) do
    PostingAH({ needs = true }, function(ah)
      local from = #PRINTS
      local d = expect(Post(), "%s: no sale la pregunta del addon", how)
      if how == "No" then d.cancel:GetScript("OnClick")(d.cancel)
      elseif how == "Escape" then d:Hide() -- (Escape esconde los UISpecialFrames)
      else FireEvent("AUCTION_HOUSE_CLOSED") end
      expect(not d._shown, "%s: la pregunta sigue abierta", how)
      expect(#ah.calls == 1, "%s: se confirmó el anuncio", how)
      expect(ES.Ledger.pendingPost == nil, "%s: el anuncio sigue pendiente", how)
      expect(SaidSince(from, Before("Anuncio cancelado: %s")), "%s: el chat no dice que se canceló", how)
      RunTimers(10)
      expect(not SaidSince(from, Before("La Casa de Subastas no confirmó el anuncio de %s: míralo en Subastas.")),
        "%s: el chat dice que la AH no confirmó el anuncio", how)
      -- Lo siguiente se anuncia sin «la AH está ocupada»
      local n = ES.Ledger:PostOnAH(POST_ITEM, 5, 10000, 24)
      expect(n > 0 and #ah.calls == 2, "%s: el siguiente anuncio no se hace", how)
    end)
  end
end, { state = "scan" })

test("un anuncio de la pantalla de Blizzard: su ventana de confirmar no se toca", function()
  PostingAH({}, function(ah)
    ah.popup = true -- (anuncio desde la pantalla del juego, que pide confirmar)
    FireEvent("AUCTION_HOUSE_POST_WARNING")
    RunTimers(0)
    expect(ah.popup, "el addon escondió la ventana de confirmar de un anuncio del juego")
    local d = ES.ConfirmFrame()
    expect(not (d and d._shown), "sale la pregunta del addon para un anuncio del juego")
  end)
end, { state = "scan" })

-- tools/earn_audit.py: cuántas de las subastas baratas se van al día (cota de ventas),
-- contadas tal cual: las que había menos las que seguían, por las horas observadas
test("estancado: las baratas que se van al día (gone)", function()
  local key, ITEM, t = ES:RealmKey(), 777001, time()
  ES.db.history = { [key] = {
    -- 2 h: de 10 baratas siguen 2 · 4 h: de 8 siguen 6
    { time = t - 4 * 3600, elapsed = 2 * 3600, stuck = ";" .. ITEM .. ":2:10" },
    { time = t - 60, elapsed = 4 * 3600, stuck = ";" .. ITEM .. ":6:8" },
  } }
  BuildIndexNow()
  local st = ES.Market:Stuck(ITEM)
  expect(st.known, "6 h y 52 subastas·hora: debería poder opinar")
  expect_near(st.gone, (18 - 8) / 6 * 24, 1e-6, "baratas que se van al día")
  -- Con todas idas, no se extrapola (la vida sí: -log de la supervivencia mínima)
  ES.db.history = { [key] = { { time = t - 60, elapsed = 6 * 3600, stuck = ";" .. ITEM .. ":0:5" } } }
  BuildIndexNow()
  expect_near(ES.Market:Stuck(ITEM).gone, 5 / 6 * 24, 1e-6, "todas idas: las que había")
  expect_eq(ES.Market:Stuck(999999).gone, nil, "sin datos: nil")
end, { state = "scan" })

-- El addon no mira si hay mando. En 0.74.0, con la interfaz de mando del juego activada
-- (GamePadEnable), la AH solo escribía el nombre en la búsqueda y lo avisaba en el chat;
-- pero el juego da el mando por activado sin tener uno (un Razer Tartarus, o nada), y la
-- Lista de compra dejó de abrir la compra de los materiales (Discord). Con GamePadEnable
-- encendido, comprar y buscar en la AH van como siempre, sin aviso
test("con la interfaz de mando del juego activada, comprar y buscar en la AH van como siempre", function()
  local ITEM = 2318
  local name = ES:GetItemData(ITEM)
  expect(name, "el objeto de la prueba no tiene nombre")
  OpenAH()
  local calls, searched = {}, nil
  local function Count(what) return function() calls[what] = (calls[what] or 0) + 1 end end
  AuctionHouseFrameDisplayMode = { Buy = "browse" }
  AuctionHouseFrame = {
    SelectBrowseResult = Count("SelectBrowseResult"),
    SetDisplayMode = Count("SetDisplayMode"),
    CommoditiesBuyFrame = { IsShown = function() return true end,
      BuyDisplay = { SetQuantitySelected = Count("SetQuantitySelected") } },
    SearchBar = { SetSearchText = function(_, t) searched = t end, StartSearch = Count("StartSearch"),
      SearchBox = { SetText = Count("SearchBox.SetText") } },
  }
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end,
    GetNumCommoditySearchResults = function() return 0 end }
  local savedPad, savedCVar = C_GamePad, GetCVarBool
  C_GamePad = { IsEnabled = function() return true end }
  GetCVarBool = function(cvar) if cvar == "GamePadEnable" then return true end return savedCVar and savedCVar(cvar) end

  local printed = #PRINTS
  ES.AuctionState.buying = nil
  ES:OpenAuctionBuy(ITEM, 7)
  expect_eq(calls.SelectBrowseResult, 1, "veces que se abrió la compra del material")
  ES:SearchAuction(ITEM)
  expect_eq(searched, name, "búsqueda lanzada en la AH")
  expect_eq(calls.StartSearch, 1, "veces que se lanzó la búsqueda")
  expect(not calls["SearchBox.SetText"], "escribió en la caja de búsqueda en vez de buscar")
  RunTimers()
  for i = printed + 1, #PRINTS do
    expect(not PRINTS[i]:lower():find("gamepad", 1, true), "aviso de mando en el chat: %s", PRINTS[i])
  end
  C_GamePad, GetCVarBool = savedPad, savedCVar
end, { state = "scan" })

-- «Modo seguro para mando» (ES.db.gamepadSafe, /cj opciones): apagado por defecto, para
-- quien de verdad juega con mando y ve el mando roto tras comprar en la AH (Discord).
-- Encendido, la AH solo recibe el nombre en su búsqueda: ni abrir la compra, ni volver a
-- la lista, ni lanzar la búsqueda (los paneles de Blizzard que contaminaban el mando)
local function FakeModernAH()
  local calls, searched = {}, nil
  local function Count(what) return function() calls[what] = (calls[what] or 0) + 1 end end
  AuctionHouseFrameDisplayMode = { Buy = "browse" }
  AuctionHouseFrame = {
    SelectBrowseResult = Count("SelectBrowseResult"),
    SetDisplayMode = Count("SetDisplayMode"),
    CommoditiesBuyFrame = { IsShown = function() return true end,
      BuyDisplay = { SetQuantitySelected = Count("SetQuantitySelected") } },
    SearchBar = { SetSearchText = function(_, t) searched = t end, StartSearch = Count("StartSearch"),
      SearchBox = { SetText = function(_, t) calls["SearchBox.SetText"] = t end } },
  }
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end,
    GetNumCommoditySearchResults = function() return 0 end }
  return calls, function() return searched end
end

test("modo seguro para mando: apagado por defecto, la AH abre la compra con la cantidad", function()
  local ITEM = 2318
  OpenAH()
  local calls = FakeModernAH()
  expect_eq(ES:GamepadSafe(), false, "modo seguro sin tocar nada")
  ES.AuctionState.buying = nil
  ES:OpenAuctionBuy(ITEM, 7)
  expect_eq(calls.SelectBrowseResult, 1, "veces que se abrió la compra del material")
  expect(not calls["SearchBox.SetText"], "solo escribió el nombre sin el modo seguro")
end, { state = "scan" })

test("modo seguro para mando: encendido, solo el nombre en la búsqueda y un aviso", function()
  local ITEM = 2318
  local name = ES:GetItemData(ITEM)
  expect(name, "el objeto de la prueba no tiene nombre")
  OpenAH()
  local calls, Searched = FakeModernAH()
  ES.db.gamepadSafe = true
  local printed = #PRINTS
  ES.AuctionState.buying = nil
  ES:OpenAuctionBuy(ITEM, 7)
  ES:SearchAuction(ITEM)
  RunTimers()
  expect_eq(calls["SearchBox.SetText"], name, "nombre en la caja de búsqueda")
  expect(not calls.SelectBrowseResult, "abrió la compra del material con el modo seguro")
  expect(not calls.SetDisplayMode, "cambió el panel de la AH con el modo seguro")
  expect(not calls.SetQuantitySelected, "puso la cantidad con el modo seguro")
  expect(not calls.StartSearch and not Searched(), "lanzó la búsqueda con el modo seguro")
  expect_eq(#PRINTS - printed, 1, "avisos en el chat (uno por sesión)")
end, { state = "scan" })

-- Si el juego le prohíbe al addon algo del mando, el chat dice qué opción lo evita (una
-- vez por sesión); con el modo seguro ya puesto, o si lo bloqueado no es del mando, no
test("acción del mando bloqueada: el chat apunta al modo seguro, una vez", function()
  local function Hints(from)
    local n = 0
    for i = from + 1, #PRINTS do
      if PRINTS[i]:find("/cj", 1, true) and PRINTS[i]:find("reload", 1, true) then n = n + 1 end
    end
    return n
  end
  local printed = #PRINTS
  FireEvent("ADDON_ACTION_FORBIDDEN", "CraftersJournal", "UseContainerItem()")
  FireEvent("ADDON_ACTION_FORBIDDEN", "OtroAddon", "SetPreferredGamepadInteractTarget()")
  expect_eq(Hints(printed), 0, "aviso sin ser del mando o de otro addon")
  FireEvent("ADDON_ACTION_FORBIDDEN", "CraftersJournal", "SetPreferredGamepadInteractTarget()")
  FireEvent("ADDON_ACTION_BLOCKED", "CraftersJournal", "SetPreferredGamepadInteractTarget()")
  expect_eq(Hints(printed), 1, "avisos del modo seguro")
  -- (lo prohibido se apunta en el registro: aquí es lo esperado, no un fallo)
  for i = #RECORDED_ERRORS, 1, -1 do table.remove(RECORDED_ERRORS, i) end
end, { state = "scan" })

test("acción del mando bloqueada con el modo seguro puesto: sin aviso", function()
  ES.db.gamepadSafe = true
  local printed = #PRINTS
  FireEvent("ADDON_ACTION_FORBIDDEN", "CraftersJournal", "SetPreferredGamepadInteractTarget()")
  for i = printed + 1, #PRINTS do
    expect(not PRINTS[i]:find("reload", 1, true), "aviso con el modo seguro ya puesto: %s", PRINTS[i])
  end
  for i = #RECORDED_ERRORS, 1, -1 do table.remove(RECORDED_ERRORS, i) end
end, { state = "scan" })
-- Precios de la comunidad (CommunityPrices.lua): para los miembros, la app escribe en
-- CraftersJournalData el último escaneo de la comunidad de cada Casa de Subastas -----

-- CraftersJournalPrices con un escaneo de la comunidad de `key`, `lead` s más nuevo que el tuyo
local function CommunityPrices(lead, key, extra)
  key = key or ES:RealmKey()
  local own = ES.db.scans and ES.db.scans[key]
  local t = (own and own.time or NOW - 7200) + lead
  CraftersJournalPrices = { v = 1, region = "eu", generated = t + 60,
    houses = { [key] = { time = t, total = 3, items = ";2318:999:40:4:1100:1050;2589:15:200:9:0:0;" } } }
  for k, v in pairs(extra or {}) do CraftersJournalPrices[k] = v end
  return t
end

test("precios de la comunidad: sin el addon de datos, el escaneo es el tuyo", function()
  CraftersJournalPrices = nil
  expect(ES:CurrentScan() == ES.db.scans[ES:RealmKey()], "no es tu escaneo")
  for _, bad in ipairs({ "texto", 7, {}, { v = 2, houses = {} }, { v = 1, houses = { [ES:RealmKey()] = { time = "x", items = 5 } } } }) do
    CraftersJournalPrices = bad
    no_error(function() expect(ES:CurrentScan() == ES.db.scans[ES:RealmKey()], "rota: no es tu escaneo") end)
  end
end, { state = "scan" })

test("precios de la comunidad: más nuevos que tu escaneo, mandan (sin guardarse en lo tuyo)", function()
  local own = ES.db.scans[ES:RealmKey()]
  local t = CommunityPrices(2 * 3600)
  local scan = ES:CurrentScan()
  expect(scan and scan.community, "no usa el de la comunidad")
  expect_eq(scan.time, t, "hora del escaneo de la comunidad")
  expect_eq(scan.items[2318].minUnit, 999, "mínimo")
  expect_eq(scan.items[2318].median, 1100, "mediana")
  expect_eq(scan.items[2589].median, nil, "mediana 0: no se sabe")
  expect_eq(scan.unique, 2, "objetos")
  local _, _, ah = ES.Farm.ItemValue(2318)
  expect_near(ah, 999 * (1 - ES.Farm.AH_CUT), 0.01, "valor en la AH del farmeo")
  expect(ES.db.scans[ES:RealmKey()] == own, "ha tocado tu escaneo guardado")
  OpenMain()
  ES:UpdateLastScan()
  local text = ES:GetMainFrame().lastScan:GetText() or ""
  expect(text:find(ES.L["escaneo de otro jugador"], 1, true), "la cabecera no dice que es de otro jugador: %s", text)
end, { state = "scan" })

-- (app-prices-everywhere, Bruno 25-12: antes tenía que ser al menos 1 h más nuevo)
test("precios de la comunidad: manda el escaneo más reciente, aunque sea por 1 min", function()
  CommunityPrices(60)
  expect(ES:CurrentScan().community, "1 min más nuevo y no manda el de la comunidad")
  CommunityPrices(0)
  expect(ES:CurrentScan() == ES.db.scans[ES:RealmKey()], "a la misma hora (el tuyo, subido por la app): no es tu escaneo")
  CommunityPrices(-60)
  expect(ES:CurrentScan() == ES.db.scans[ES:RealmKey()], "el tuyo es más nuevo y no manda")
end, { state = "scan" })

test("precios de la comunidad: sin escaneo tuyo, el de la comunidad; otra Casa de Subastas, nada", function()
  ES.db.scans = {}
  CommunityPrices(0)
  expect(ES:CurrentScan() and ES:CurrentScan().community, "sin escaneo tuyo no usa el de la comunidad")
  expect_eq(ES:CurrentScan("gm15-Horde"), nil, "otra Casa de Subastas")
end, { state = "empty" })

-- change community-price-ladder: la escalera de precios de la comunidad -----------------

local CP = setmetatable({}, { __index = function(_, k) return ES.CommunityPrices[k] end })

test("precios de la comunidad: la escalera se lee; una mal formada se ignora", function()
  ES.db.scans = {}
  CommunityPrices(0, nil, nil)
  local key = ES:RealmKey()
  CraftersJournalPrices.houses[key].ladder = ";2318=999,10,1200,30;2589=15,5,16;777=1,1;"
  CP.Clear()
  local scan = ES:CurrentScan()
  expect(scan and scan.community, "no usa el de la comunidad")
  expect_eq(table.concat(scan.items[2318].ladder or {}, ","), "999,10,1200,30", "escalera de Light Leather")
  expect_eq(scan.items[2589].ladder, nil, "impar: sin escalera")
  expect_eq(scan.items[777], nil, "un objeto que no está en items no se añade")
  expect_eq(scan.ladders, 1, "objetos con escalera")
  -- Sin ladder (app vieja), como antes
  CraftersJournalPrices.houses[key].ladder = nil
  CP.Clear()
  expect_eq(ES:CurrentScan().items[2318].ladder, nil, "sin ladder")
  expect_eq(ES:CurrentScan().ladders, 0, "sin ladder: 0")
  for _, bad in ipairs({ ";2318=0,10;", ";2318=;", ";2318=a,b;", 5, ";x;" }) do
    CraftersJournalPrices.houses[key].ladder = bad
    CP.Clear()
    no_error(function() expect_eq(ES:CurrentScan().items[2318].ladder, nil, "mal formada: " .. tostring(bad)) end)
  end
end, { state = "empty" })

test("precios de la comunidad: con escalera, la ruta cuesta lo mismo que con tu escaneo", function()
  -- Ruined Leather Scraps (2934): 10 a 1 c y 1000 a 40 c; Light Leather (2318): poca y cara
  local key = ES:RealmKey()
  local own = { time = NOW - 600, total = 1020, unique = 2, items = {
    [2934] = { minUnit = 1, quantity = 1010, listings = 20, median = 40, avgUnit = 40, ladder = { 1, 10, 40, 1000 } },
    [2318] = { minUnit = 900, quantity = 5, listings = 1, median = 900, avgUnit = 900, ladder = { 900, 5 } },
  } }
  local function Cost()
    local plan = ES.Planner:Plan(ES.Data.Leatherworking, ES:PlanOptions("Leatherworking", 1, 20))
    return plan.reagentCost, plan.reached
  end
  ES.db.scans = { [key] = own }
  CraftersJournalPrices = nil
  CP.Clear()
  local mine, reached = Cost()
  expect(reached >= 20, "la ruta no llega: %s", tostring(reached))
  -- La misma, de la comunidad (sin escaneo tuyo)
  ES.db.scans = {}
  CraftersJournalPrices = { v = 1, region = "eu", generated = NOW, houses = { [key] = { time = NOW - 600, total = 1020,
    items = ";2318:900:5:1:900:900;2934:1:1010:20:40:40;", ladder = ";2318=900,5;2934=1,10,40,1000;" } } }
  CP.Clear()
  expect(ES:CurrentScan().community, "no usa el de la comunidad")
  local community = Cost()
  expect_eq(community, mine, "coste con la escalera de la comunidad")
  -- Sin escalera (lo de antes): todo al mínimo, más barato de la cuenta
  CraftersJournalPrices.houses[key].ladder = nil
  CP.Clear()
  local flat = Cost()
  expect(flat < mine, "sin escalera debería salir más barato: %s >= %s", tostring(flat), tostring(mine))
end, { state = "empty" })

-- change community-prices-source: edad máxima, origen de los precios y seenHouses ---

-- CraftersJournalPrices con un escaneo de la comunidad de `key` hecho a la hora `t`
local function CommunityAt(t, key)
  key = key or ES:RealmKey()
  CraftersJournalPrices = { v = 1, region = "eu", generated = NOW,
    houses = { [key] = { time = t, total = 3, items = ";2318:999:40:4:1100:1050;2589:15:200:9:0:0;" } } }
end

test("precios de la comunidad: de más de 72 h no se usan; de 2 h sí", function()
  ES.db.scans = {}
  CommunityAt(time() - 80 * 3600)
  expect_eq(ES:CurrentScan(), nil, "uno de hace 80 h no se usa: sin escaneo")
  CommunityAt(time() - 2 * 3600)
  expect(ES:CurrentScan() and ES:CurrentScan().community, "uno de hace 2 h sí")
  expect_eq(ES.CommunityPrices.MAX_AGE, 72 * 3600, "edad máxima")
end, { state = "empty" })

test("precios de la comunidad: el tuyo 30 min más viejo que el de la comunidad, el de la comunidad; comunidad vieja, el tuyo", function()
  local own = ES.db.scans[ES:RealmKey()]
  own.time = time() - 3 * 3600
  CommunityAt(own.time + 1800)
  expect(ES:CurrentScan().community, "30 min más nuevo: el de la comunidad")
  own.time = time() - 100 * 3600
  CommunityAt(time() - 80 * 3600)
  expect(ES:CurrentScan() == own, "la de la comunidad tiene más de 72 h: tu escaneo viejo")
end, { state = "scan" })

-- (fresh-community-scan) «Precios de hace 25 min · escaneo de otro jugador»: que se note que otro jugador
-- escaneó hace poco y que no hace falta escanear; las mismas palabras que la web y la app
test("origen de los precios: «Precios de hace 25 min · escaneo de otro jugador» y «… · tu escaneo», con color por edad y tooltip corto sin membresía ni enlaces", function()
  local CP, L = ES.CommunityPrices, ES.L
  expect_eq(CP.SourceText(nil), nil, "sin escaneo")
  local community = CP.SourceText({ time = time() - 25 * 60, community = true })
  expect_eq(community, "|cff40ff40" .. string.format(L["Precios de %s"], string.format(L["hace %d min"], 25)) .. ES.SEP
    .. L["escaneo de otro jugador"] .. "|r", "comunidad")
  expect_eq(L["Precios de %s"]:format(L["hace %d min"]:format(25)) .. ES.SEP .. L["escaneo de otro jugador"],
    "Precios de hace 25 min · escaneo de otro jugador", "en español, la frase de la propuesta")
  local own = CP.SourceText({ time = time() - 3 * 3600 })
  expect_eq(own, "|cff40ff40" .. string.format(L["Precios de %s"], string.format(L["hace %d h"], 3)) .. ES.SEP .. L["tu escaneo"] .. "|r",
    "tuyo de 3 h: fresco (menos de 6 h), verde")
  expect(CP.SourceText({ time = time() - 7 * 3600, community = true }):find("^|cffffd100"), "7 h: amarillo")
  expect(CP.SourceText({ time = time() - 30 * 3600 }):find("^|cff9d9d9d"), "más de 24 h: gris")
  -- Con un escaneo de la comunidad de hace 25 min y ninguno tuyo, la cabecera lo dice
  ES.db.scans = {}
  CommunityAt(time() - 25 * 60)
  OpenMain()
  ES:UpdateLastScan()
  local main = ES:GetMainFrame()
  expect_eq(main.lastScan:GetText(), community, "cabecera")
  -- El tooltip: una línea, que lo subió otro jugador y no hace falta escanear; nada de membresía ni enlaces
  local lines = TooltipLines(main.lastScanHover)
  local all = table.concat(lines, "\n")
  expect(all:find(L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], 1, true), "tooltip: %s", all)
  expect(not all:find(L["Escanear"], 1, true), "el tooltip habla de escanear: %s", all)
  for _, bad in ipairs({ "miembro", "member", "http", "www", "%.com" }) do
    expect(not all:lower():find(bad), "el tooltip dice «%s»: %s", bad, all)
  end
  main.lastScanHover._scripts.OnLeave(main.lastScanHover)
  -- Viejo (7 h): ya no dice que no hace falta escanear
  CommunityAt(time() - 7 * 3600)
  ES:UpdateLastScan()
  all = table.concat(TooltipLines(main.lastScanHover), "\n")
  expect(all:find(L["Lo subió otro jugador de tu Casa de Subastas."], 1, true), "tooltip con 7 h: %s", all)
  expect(not all:find(L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], 1, true), "con 7 h dice que no hace falta: %s", all)
  main.lastScanHover._scripts.OnLeave(main.lastScanHover)
end, { state = "empty" })

-- (fresh-community-scan) El mismo formato de edad que la web y la app: unos segundos, min, h hasta 48 h,
-- días; siempre hacia abajo. Antes, de 24 a 48 h salía «hace 1 días»
test("formato de edad: cortes de 1 min, 1 h y 48 h, hacia abajo, sin «hace 1 días»", function()
  local L = ES.L
  local function ago(s) return ES.TimeAgo(time() - s) end
  expect_eq(ago(59), L["hace unos segundos"], "59 s")
  expect_eq(ago(60), string.format(L["hace %d min"], 1), "1 min")
  expect_eq(ago(3599), string.format(L["hace %d min"], 59), "59 min 59 s: hacia abajo")
  expect_eq(ago(3600), string.format(L["hace %d h"], 1), "1 h")
  expect_eq(ago(30 * 3600), string.format(L["hace %d h"], 30), "30 h: en horas, como la web")
  expect_eq(ago(48 * 3600 - 1), string.format(L["hace %d h"], 47), "47 h 59 min")
  expect_eq(ago(48 * 3600), string.format(L["hace %d días"], 2), "48 h: 2 días")
  expect_eq(ago(72 * 3600 - 1), string.format(L["hace %d días"], 2), "71 h 59 min: hacia abajo")
  expect_eq(ago(30 * 3600), "hace 30 h", "en español")
  for h = 0, 24 * 30 do
    expect(not ago(h * 3600):find(string.format(L["hace %d días"], 1), 1, true), "«hace 1 días» con %d h", h)
  end
end, { state = "empty" })

-- (Bruno 18-12) Con un intento de escaneo cancelado después de tu escaneo, la cabecera
-- decía «Cancelado · último: hace 38 min» aunque los precios fueran los de la app: no se
-- veía de dónde salían. Ahora las dos cosas: «Cancelado · Precios: de la app · hace 38 min»
test("escaneo cancelado con precios de la app: la cabecera dice las dos cosas", function()
  local L = ES.L
  ES.db.scans = { [ES:RealmKey()] = { time = time() - 7 * 86400, total = 1, unique = 1,
    items = { [2318] = { minUnit = 25, quantity = 5, listings = 1 } } } }
  ES.db.lastScanFail = { [ES:RealmKey()] = { time = time() - 60, reason = "prueba" } }
  CommunityAt(time() - 38 * 60)
  OpenMain()
  ES:UpdateLastScan()
  local main = ES:GetMainFrame()
  local text = main.lastScan:GetText() or ""
  expect(text:find(L["Cancelado"] .. ES.SEP, 1, true), "no dice que se canceló: %s", text)
  expect(text:find(L["escaneo de otro jugador"], 1, true), "no dice que los precios son de otro jugador: %s", text)
  expect(text:find(ES.TimeAgo(time() - 38 * 60), 1, true), "no dice de cuándo son: %s", text)
  expect(main.lastScanScan and main.lastScanScan.community, "sin el tooltip de la app")
  -- Sin la app: cancelado y tu escaneo viejo
  CraftersJournalPrices = nil
  ES.CommunityPrices.Clear()
  ES:UpdateLastScan()
  text = main.lastScan:GetText() or ""
  expect(text:find(L["Cancelado"] .. ES.SEP, 1, true) and text:find(L["tu escaneo"], 1, true),
    "sin la app: %s", text)
  -- Sin ningún escaneo: «Cancelado · último: nunca», como antes
  ES.db.scans = {}
  ES:UpdateLastScan()
  text = main.lastScan:GetText() or ""
  expect(text:find(L["Cancelado · último: "] .. L["nunca"], 1, true), "sin escaneo: %s", text)
end, { state = "empty" })

test("textos del origen de los precios: ni membresía ni enlaces, en ningún idioma; el de otro jugador lo dice", function()
  local keys = { "Precios de %s", "escaneo de otro jugador", "tu escaneo", "Precios de tu escaneo",
    "Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees.",
    "Lo subió otro jugador de tu Casa de Subastas.",
    "Tu último escaneo completo de la Casa de Subastas. %d objetos." }
  for lang, t in pairs(ES.Locales) do
    for _, k in ipairs(keys) do
      local s = (t[k] or k):lower()
      expect(t[k], "%s: falta «%s»", lang, k)
      for _, bad in ipairs({ "miembro", "member", "mitglied", "membre", "\209\131\209\135\208\176\209\129\209\130" --[[ "miembro" en ruso, en bytes ]], "http", "www", "%.com" }) do
        expect(not s:find(bad), "%s: «%s» dice «%s»", lang, s, bad)
      end
    end
    -- «Precios de %s» lleva la edad una vez; «otro jugador» y «tu escaneo» no se confunden
    local _, n = (t["Precios de %s"] or ""):gsub("%%s", "")
    expect_eq(n, 1, lang .. ": «Precios de %s» sin la edad")
    expect(t["escaneo de otro jugador"] ~= t["tu escaneo"], "%s: «otro jugador» y «tu escaneo» dicen lo mismo", lang)
  end
end, { state = "empty" })

test("seenHouses: la clave buena se apunta al entrar; la provisional y la antigua no; las de más de 60 días se borran", function()
  ES.db.seenHouses = { ["gm15-Horde"] = time() - 61 * 86400, ["gm99-Horde"] = time() - 10 * 86400,
    ["pending-Alliance"] = time(), ["Soulseeker-Horde"] = time() }
  ES.Keys.Reset()
  ES.Keys.Refresh()
  local key = ES:RealmKey()
  expect(key:match("^gm%d+%-%a+$"), "clave buena: %s", key)
  expect_eq(ES.db.seenHouses[key], time(), "la de ahora")
  expect_eq(ES.db.seenHouses["gm15-Horde"], nil, "61 días: fuera")
  expect_eq(ES.db.seenHouses["gm99-Horde"], time() - 10 * 86400, "10 días: se queda")
  expect_eq(ES.db.seenHouses["pending-Alliance"], nil, "provisional: fuera")
  expect_eq(ES.db.seenHouses["Soulseeker-Horde"], nil, "antigua: fuera")
  -- Sin modo de juego aún: clave provisional, no se apunta
  ES.db.seenHouses = {}
  ES.Keys.Reset()
  ES.db.dataKey = nil
  SetGameMode(0)
  ES.Keys.Refresh()
  expect(ES.Keys.IsPending(ES:RealmKey()), "sin modo: provisional (%s)", ES:RealmKey())
  expect_eq(next(ES.db.seenHouses), nil, "la provisional no se apunta")
  SetGameMode(14)
  ES.Keys.Refresh()
  expect_eq(ES.db.seenHouses["gm14-" .. UnitFactionGroup("player")], time(), "al llegar el modo, sí")
end, { state = "scan" })

-- change voluntary-ah-scan: el addon no escanea solo; al abrir la AH se ve cuánto tienen
-- los precios y el botón brilla solo si hace falta escanear. Con el escaneo automático de
-- Auctionator: se dice, sin tocar sus ajustes -----------------------------------------

local function AHTooltip() return table.concat(TooltipLines(CraftersJournalAHButton), "\n") end

local function CloseAHFully()
  AuctionFrame:Hide()
  FireEvent("AUCTION_HOUSE_CLOSED")
  RunTimers()
end

-- Un escaneo tuyo de la Casa de Subastas de ahora hecho a la hora `t`
local function OwnScanAt(t)
  ES.db.scans = ES.db.scans or {}
  ES.db.scans[ES:RealmKey()] = { time = t, total = 1, unique = 1,
    items = { [2318] = { minUnit = 25, quantity = 5, listings = 1 } } }
end

-- Peticiones de escaneo completo (las dos API) mientras corre `fn`
local function CountAnyFullScan(fn)
  local replicated = 0
  local saved = C_AuctionHouse and C_AuctionHouse.ReplicateItems
  if saved then C_AuctionHouse.ReplicateItems = function(...) replicated = replicated + 1 return saved(...) end end
  local ok, n = pcall(CountFullScanRequests, fn)
  if saved then C_AuctionHouse.ReplicateItems = saved end
  if not ok then error(n, 0) end
  return n + replicated
end

test("abrir la AH no pide ningún escaneo: sin Auctionator", function()
  expect_eq(CountAnyFullScan(OpenAH), 0, "peticiones al abrir la AH")
  expect(not ES.Scanner:IsBusy(), "se puso a escanear al abrir la AH")
end, { state = "empty" })

test("abrir la AH no pide ningún escaneo: con Auctionator, en los dos modos", function()
  InstallAuctionator()
  expect_eq(CountAnyFullScan(OpenAH), 0, "modo Auctionator: peticiones al abrir la AH")
  expect_eq(AUCTIONATOR_FULL_SCANS, nil, "modo Auctionator: lanzó el escaneo de Auctionator")
  CloseAHFully()
  ES:SetOption("noAuctionator", false)
  expect_eq(CountAnyFullScan(OpenAH), 0, "solo Crafter's Journal: peticiones al abrir la AH")
  expect_eq(AUCTIONATOR_FULL_SCANS, nil, "solo Crafter's Journal: lanzó el escaneo de Auctionator")
end, { state = "empty" })

test("al abrir la AH, junto al botón: de dónde salen los precios y cuánto tienen", function()
  local CP, L = ES.CommunityPrices, ES.L
  ES.db.scans = {}
  CommunityAt(time() - 25 * 60)
  OpenAH()
  local b = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  local age = expect(b.ageText, "no hay texto de la edad de los precios")
  expect(age:IsShown(), "el texto de la edad no se ve")
  expect_eq(age:GetText(), CP.SourceText(ES:CurrentScan()), "comunidad de hace 25 min")
  expect(age:GetText():find(L["escaneo de otro jugador"], 1, true), "no dice que es de otro jugador: %s", age:GetText())
  -- Tu escaneo de hace 3 h
  CraftersJournalPrices = nil
  OwnScanAt(time() - 3 * 3600)
  ES:RefreshScanButtons()
  expect_eq(age:GetText(), CP.SourceText(ES.db.scans[ES:RealmKey()]), "tu escaneo de hace 3 h")
  -- Sin precios
  ES.db.scans = {}
  ES:RefreshScanButtons()
  expect_eq(age:GetText(), L["Sin precios de esta Casa de Subastas"], "sin precios")
  -- Con la AH cerrada no se ve
  CloseAHFully()
  expect(not age:IsVisible(), "con la AH cerrada se ve el texto")
end, { state = "empty" })

-- (Bruno 16-12: al anunciar se mira la AH en vivo; el botón solo brilla con precios de
-- más de 6 h y sin otros más nuevos de la app. Aquí, con el corte de 1 h elegido)
test("el botón de la AH brilla solo sin precios o más viejos que el corte (6 h por defecto), y el tooltip dice si hace falta escanear", function()
  local L = ES.L
  expect_eq(ES.CommunityPrices.StaleSeconds(), 6 * 3600, "umbral por defecto")
  ES.CommunityPrices.STALE_MINUTES = 60
  ES.db.scans = {}
  OpenAH()
  local b = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect(b.stale == true, "sin precios no brilla")
  expect(b.glow and b.glow:IsShown(), "sin precios no se ve el brillo")
  expect(AHTooltip():find(L["No hay precios de esta Casa de Subastas: escanea para tenerlos."], 1, true),
    "tooltip sin precios: %s", AHTooltip())
  -- Tu escaneo de hace 3 h: brilla
  local t = time() - 3 * 3600
  OwnScanAt(t)
  ES:RefreshScanButtons()
  expect(b.stale == true, "con 3 h no brilla")
  local old = string.format(L["Precios de %s: escanea para actualizarlos."], ES.TimeAgo(t))
  expect(AHTooltip():find(old, 1, true), "tooltip con 3 h: %s", AHTooltip())
  -- Comunidad de hace 30 min: no brilla
  ES.db.scans = {}
  CommunityAt(time() - 30 * 60)
  ES:RefreshScanButtons()
  expect(b.stale == false, "con 30 min brilla")
  expect(not b.glow:IsShown(), "con 30 min se ve el brillo")
  -- (fresh-community-scan) De otro jugador y fresco: lo dice y no habla de escanear
  local tip = AHTooltip()
  expect(tip:find(L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], 1, true), "tooltip con 30 min: %s", tip)
  expect(not tip:find(L["Abre Crafter's Journal. Con precios recientes no escanea: si quieres escanear igual, usa Escanear en la cabecera del addon."], 1, true),
    "con el escaneo fresco de otro jugador habla de escanear: %s", tip)
  -- Tuyo y fresco: como antes, «no hace falta escanear»
  CraftersJournalPrices = nil
  ES.CommunityPrices.Clear()
  OwnScanAt(time() - 30 * 60)
  ES:RefreshScanButtons()
  expect(b.stale == false, "tuyo de 30 min: brilla")
  local fresh = string.format(L["Los precios tienen menos de %s: no hace falta escanear."], ES.ScanStaleText())
  expect(AHTooltip():find(fresh, 1, true), "tooltip con tu escaneo de 30 min: %s", AHTooltip())
  ES.db.scans = {}
  -- Escaneando no brilla (no se puede pulsar para escanear)
  CraftersJournalPrices = nil
  ES:RefreshScanButtons()
  expect(b.stale == true, "sin precios otra vez, no brilla")
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no empezó el escaneo")
  expect(b.stale == false, "brilla escaneando")
  RunTimers()
  -- Y al acabar, con precios de ahora, tampoco
  expect(not ES.Scanner:IsBusy(), "no acabó el escaneo")
  expect(b.stale == false, "brilla con el escaneo recién hecho")
end, { state = "empty" })

local AUTOSCAN_TIP = "Auctionator escanea solo al abrir la Casa de Subastas (como mucho cada %d min)."
local AUTOSCAN_SAID = "Auctionator escanea solo al abrir la Casa de Subastas (cada %d min), aunque los precios tienen menos de %s. Si no lo quieres, desactiva su escaneo automático o sube el intervalo en sus opciones."

-- Auctionator pide su escaneo completo (sin ganchos: se sigue a mano, como el gancho)
local function AuctionatorScans()
  Auctionator.State.FullScanFrameRef:InitiateScan()
  ES.Scanner:OnForeignScan("legacy")
  RunTimers()
end

-- Abrir la AH y, en ese mismo momento, el escaneo automático de Auctionator (como en el
-- juego: salta al crear su marco, el mismo segundo que AUCTION_HOUSE_SHOW)
local function OpenAHWithAutoscan()
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  AuctionatorScans()
end

test("escaneo automático de Auctionator con precios recientes: se lee, el tooltip lo dice y el chat una vez por sesión", function()
  local L = ES.L
  InstallAuctionator()
  AUCTIONATOR_AUTOSCAN, AUCTIONATOR_AUTOSCAN_INTERVAL = true, 30
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  local tip = string.format(L[AUTOSCAN_TIP], 30)
  expect(AHTooltip():find(tip, 1, true), "el tooltip no dice que Auctionator escanea solo: %s", AHTooltip())
  local said = string.format(L[AUTOSCAN_SAID], 30, ES.ScanStaleText())
  expect_eq(PrintsWith(said), 0, "avisos en el chat antes de su escaneo")
  CloseAHFully()
  OpenAHWithAutoscan()
  local scan = expect(ES.db.scans[ES:RealmKey()], "no se leyó el escaneo de Auctionator")
  expect_eq(scan.items[2318].minUnit, 25, "Light Leather")
  expect_eq(PrintsWith(said), 1, "avisos en el chat tras su escaneo automático")
  -- Otra vez en la misma sesión: no se repite
  CloseAHFully()
  NOW = NOW + 31 * 60
  CommunityAt(time() - 5 * 60)
  OpenAHWithAutoscan()
  expect_eq(PrintsWith(said), 1, "el aviso se repite en la misma sesión")
  -- Sus ajustes, sin tocar
  expect_eq(AUCTIONATOR_CONFIG_SETS, nil, "se cambió la configuración de Auctionator")
  expect_eq(AUCTIONATOR_AUTOSCAN, true, "se apagó su escaneo automático")
end, { state = "empty" })

test("escaneo automático de Auctionator: con precios viejos, apagado o con nuestro botón, nada en el chat", function()
  ES.CommunityPrices.STALE_MINUTES = 60 -- (corte de 1 h: el de por defecto es 6 h desde el 16-12)
  local L = ES.L
  local prefix = L[AUTOSCAN_SAID]:match("^(.-)%(")
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  -- Apagado (lo normal en Auctionator): ni tooltip ni chat
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  expect(not AHTooltip():find(L[AUTOSCAN_TIP]:match("^(.-)%("), 1, true), "tooltip sin escaneo automático: %s", AHTooltip())
  CloseAHFully()
  OpenAHWithAutoscan()
  expect_eq(PrintsWith(prefix), 0, "chat sin escaneo automático")
  -- Encendido y precios recientes, pero su botón pulsado un rato después de abrir: es tuyo
  CloseAHFully()
  NOW = NOW + 16 * 60
  AUCTIONATOR_AUTOSCAN = true
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  NOW = NOW + 30 -- (medio minuto después, su botón)
  AuctionatorScans()
  expect(ES.db.scans[ES:RealmKey()], "no se leyó su escaneo")
  expect_eq(PrintsWith(prefix), 0, "chat con su botón pulsado después de abrir")
  -- Encendido y precios de 3 h: ese escaneo hacía falta
  CloseAHFully()
  NOW = NOW + 16 * 60
  AUCTIONATOR_AUTOSCAN = true
  ES.db.scans = {}
  CommunityAt(time() - 3 * 3600)
  OpenAHWithAutoscan()
  expect(ES.db.scans[ES:RealmKey()], "no se leyó")
  expect_eq(PrintsWith(prefix), 0, "chat con precios de 3 h")
  -- Encendido, precios recientes y nuestro botón: es tu escaneo
  CloseAHFully()
  NOW = NOW + 16 * 60
  OpenAH()
  ES.Scanner:Start()
  RunTimers()
  expect_eq(PrintsWith(prefix), 0, "chat con el escaneo de nuestro botón")
  -- Encendido en modo resumen: ya hay su propio aviso, este no
  CloseAHFully()
  NOW = NOW + 16 * 60
  AUCTIONATOR_REPLICATE = false
  OpenAH()
  expect(not AHTooltip():find(L[AUTOSCAN_TIP]:match("^(.-)%("), 1, true), "tooltip en modo resumen: %s", AHTooltip())
  expect_eq(ES.Scanner.AuctionatorAutoscan(), nil, "en modo resumen, escaneo automático completo")
end, { state = "empty" })

test("escaneo automático de Auctionator en modo solo Crafter's Journal: no se lee y se avisa una vez", function()
  local L = ES.L
  InstallAuctionator()
  ES:SetOption("noAuctionator", false)
  AUCTIONATOR_AUTOSCAN = true -- (intervalo por defecto, 15 min)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  expect(AHTooltip():find(string.format(L[AUTOSCAN_TIP], 15), 1, true), "tooltip: %s", AHTooltip())
  CloseAHFully()
  OpenAHWithAutoscan()
  expect(ES.db.scans[ES:RealmKey()] == nil, "se leyó el escaneo de Auctionator en modo propio")
  expect_eq(PrintsWith(string.format(L[AUTOSCAN_SAID], 15, ES.ScanStaleText())), 1, "avisos en el chat")
end, { state = "empty" })

-- (show-whose-ah-scan) Bruno, 2026-12-09: al abrir la AH con precios de 16 min, el botón
-- Escanear se puso en «5% · 4s» sin pulsarlo. Era el escaneo automático de Auctionator
-- (cada 15 min), que el addon lee: los botones lo enseñaban como si fuera nuestro
test("escaneo automático de Auctionator al abrir la AH: los botones dicen que es de Auctionator, no nuestro", function()
  local L = ES.L
  InstallAuctionator()
  AUCTIONATOR_AUTOSCAN = true -- (cada 15 min)
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.db.scans = {}
  CommunityAt(time() - 16 * 60)
  ES:ShowMainFrame()
  local main = ES:GetMainFrame()
  AuctionFrame:Show()
  FireEvent("AUCTION_HOUSE_SHOW")
  expect(not ES.Scanner:IsBusy(), "el addon empezó un escaneo solo al abrir la AH")
  Auctionator.State.FullScanFrameRef:InitiateScan()
  ES.Scanner:OnForeignScan("legacy")
  expect(ES.Scanner:IsBusy(), "no se sigue el escaneo de Auctionator")
  expect_eq(ES.Scanner:ForeignSource(), "auctionator", "de quién es el escaneo")
  ES:RefreshScanButtons()
  local text = tostring(main.scanButton:GetText())
  expect(text:find("^Auctionator" .. ES.SEP:gsub("%p", "%%%0") .. "%d+%%$"), "cabecera: %s", text)
  local ahText = tostring(CraftersJournalAHButton:GetText())
  expect(ahText:find(string.format(L["Leyendo el escaneo de %s: %s"], "Auctionator", ""), 1, true), "botón de la AH: %s", ahText)
  local said = string.format(L["Este escaneo lo ha pedido %s, no Crafter's Journal: el addon solo lee sus datos."], "Auctionator")
  expect(AHTooltip():find(said, 1, true), "tooltip de la AH: %s", AHTooltip())
  local header = table.concat(TooltipLines(main.scanButton), "\n")
  expect(header:find(said, 1, true), "tooltip de la cabecera: %s", header)
  expect(header:find(string.format(L[AUTOSCAN_TIP], 15), 1, true), "la cabecera no dice cada cuánto: %s", header)
  RunTimers()
  expect(not ES.Scanner:IsBusy(), "no acabó")
  expect(ES.db.scans[ES:RealmKey()], "no se leyó el escaneo de Auctionator")
  expect_eq(ES.Scanner:ForeignSource(), nil, "al acabar sigue siendo de otro")
  expect(not tostring(main.scanButton:GetText()):find("Auctionator", 1, true), "al acabar la cabecera sigue con Auctionator")
end, { state = "empty" })

test("escaneo de otro addon: «Otro addon · N%»; el tuyo, solo el % como antes", function()
  local L = ES.L
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES:ShowMainFrame()
  local main = ES:GetMainFrame()
  OpenAH()
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil) -- (ForeverForge, por ejemplo)
  ES.Scanner:OnForeignScan("legacy")
  expect_eq(ES.Scanner:ForeignSource(), "other", "de quién es el escaneo")
  ES:RefreshScanButtons()
  local text = tostring(main.scanButton:GetText())
  expect(text:find(L["Otro addon"] .. ES.SEP, 1, true) == 1, "cabecera: %s", text)
  RunTimers()
  -- El tuyo (modo Crafter's Journal), 16 min después
  CloseAHFully()
  NOW = NOW + 16 * 60
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no empezó tu escaneo")
  expect_eq(ES.Scanner:ForeignSource(), nil, "tu escaneo cuenta como de otro")
  ES:RefreshScanButtons()
  text = tostring(main.scanButton:GetText())
  expect(text:find("^%d+%%"), "cabecera con tu escaneo: %s", text)
  expect(tostring(CraftersJournalAHButton:GetText()):find("Crafter's Journal: ", 1, true) == 1, "botón de la AH con tu escaneo: %s",
    tostring(CraftersJournalAHButton:GetText()))
  RunTimers()
  -- Y el de Auctionator lanzado con nuestro botón (modo Auctionator)
  CloseAHFully()
  NOW = NOW + 16 * 60
  InstallAuctionator()
  OpenAH()
  ES.Scanner:Start()
  expect(ES.Scanner:IsBusy(), "no empezó el escaneo con Auctionator")
  expect_eq(ES.Scanner:ForeignSource(), nil, "el de Auctionator con nuestro botón cuenta como de otro")
  RunTimers()
end, { state = "empty" })

-- (notify-auctionator-autoscan) Bruno, 2026-12-09: «¿pero podríamos informar?». Un aviso en
-- la AH, una vez por sesión, hasta «No volver a mostrar»; con un botón a sus opciones
local NOTICE = "Auctionator escanea solo al abrir la Casa de Subastas (cada %d min). Con Crafter's Journal no hace falta: escanea cuando quieras con su botón. Para quitarlo: /atr config y desmarca su escaneo automático."

test("escaneo automático de Auctionator: aviso en la AH con sus opciones, hasta «No volver a mostrar»", function()
  local L = ES.L
  InstallAuctionator()
  local called
  SlashCmdList = SlashCmdList or {}
  SlashCmdList.AUCTIONATOR_TEST = function(msg) called = msg end
  SLASH_AUCTIONATOR_TEST1 = "/atr"
  local ok, err = pcall(function()
    AUCTIONATOR_AUTOSCAN = true
    AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
    ES.db.scans = {}
    CommunityAt(time() - 20 * 60)
    OpenAH()
    expect(not (CraftersJournalAutoscanNotice and CraftersJournalAutoscanNotice:IsShown()), "aviso antes de su escaneo")
    CloseAHFully()
    OpenAHWithAutoscan()
    local n = expect(CraftersJournalAutoscanNotice, "no hay aviso")
    expect(n:IsShown(), "el aviso no se ve")
    expect_eq(n.text:GetText(), string.format(L[NOTICE], 15), "texto del aviso")
    expect(n.options:IsShown(), "sin el botón a las opciones de Auctionator")
    n.options._scripts.OnClick(n.options)
    expect_eq(called, "config", "no abrió las opciones de Auctionator")
    expect(not n:IsShown(), "el aviso sigue tras abrir las opciones")
    -- Otra sesión (el aviso es una vez por sesión): sale otra vez; «No volver a mostrar»
    ES.Scanner.autoscanSaid = nil
    CloseAHFully()
    NOW = NOW + 16 * 60
    CommunityAt(time() - 5 * 60)
    OpenAHWithAutoscan()
    expect(n:IsShown(), "en otra sesión no sale")
    n.never._scripts.OnClick(n.never)
    expect(ES.db.noAutoscanNotice == true, "no se guardó «No volver a mostrar»")
    expect(not n:IsShown(), "sigue tras «No volver a mostrar»")
    ES.Scanner.autoscanSaid = nil
    CloseAHFully()
    NOW = NOW + 16 * 60
    CommunityAt(time() - 5 * 60)
    local before = PrintsWith(string.format(L[AUTOSCAN_SAID], 15, ES.ScanStaleText()))
    OpenAHWithAutoscan()
    expect(not n:IsShown(), "sale tras «No volver a mostrar»")
    expect_eq(PrintsWith(string.format(L[AUTOSCAN_SAID], 15, ES.ScanStaleText())), before + 1, "la línea del chat ya no sale")
    expect_eq(AUCTIONATOR_CONFIG_SETS, nil, "se cambió la configuración de Auctionator")
  end)
  SlashCmdList.AUCTIONATOR_TEST, SLASH_AUCTIONATOR_TEST1 = nil, nil
  if not ok then error(err, 0) end
end, { state = "empty" })

test("aviso del escaneo automático de Auctionator: sin autoscan, con precios viejos o sin su comando", function()
  ES.CommunityPrices.STALE_MINUTES = 60 -- (corte de 1 h: el de por defecto es 6 h desde el 16-12)
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  CloseAHFully()
  OpenAHWithAutoscan() -- (autoscan apagado)
  expect(not (CraftersJournalAutoscanNotice and CraftersJournalAutoscanNotice:IsShown()), "aviso sin autoscan")
  CloseAHFully()
  NOW = NOW + 16 * 60
  AUCTIONATOR_AUTOSCAN = true
  ES.db.scans = {}
  CommunityAt(time() - 3 * 3600)
  OpenAHWithAutoscan()
  expect(not (CraftersJournalAutoscanNotice and CraftersJournalAutoscanNotice:IsShown()), "aviso con precios de 3 h")
  -- Sin su comando: aviso sin el botón de opciones
  CloseAHFully()
  NOW = NOW + 16 * 60
  CommunityAt(time() - 5 * 60)
  OpenAHWithAutoscan()
  local n = expect(CraftersJournalAutoscanNotice, "no hay aviso")
  expect(n:IsShown(), "no sale el aviso")
  expect(not n.options:IsShown(), "botón de opciones sin el comando de Auctionator")
  expect_eq(ES.Scanner.OpenAuctionatorOptions(), false, "abrir opciones sin su comando")
end, { state = "empty" })

-- (name-foreign-scan-addon) Bruno, 2026-12-09: «¿no podemos saber qué otro addon lanza los
-- scans?». Por la pila de la llamada
test("CallerAddon: el addon de la pila, sin el nuestro ni los de Blizzard", function()
  local C = ES.Scanner.CallerAddon
  expect_eq(C(nil), nil, "sin pila")
  expect_eq(C("[string \"@macro\"]:1: in main chunk"), nil, "una macro")
  expect_eq(C("Interface/AddOns/CraftersJournal/Scanner.lua:10: in function\nInterface/AddOns/ForeverForge_Auction/Scan.lua:42: in function 'Go'"),
    "ForeverForge_Auction", "con / y el nuestro delante")
  expect_eq(C("Interface\\AddOns\\Blizzard_AuctionUI\\Blizzard_AuctionUI.lua:5\nInterface\\AddOns\\Auctioneer\\Core.lua:9"),
    "Auctioneer", "con \\ y Blizzard delante")
end, { state = "empty" })

test("escaneo de otro addon con nombre en la pila: los botones lo nombran", function()
  local L = ES.L
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES:ShowMainFrame()
  local main = ES:GetMainFrame()
  OpenAH()
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy", "ForeverForge_Auction")
  ES:RefreshScanButtons()
  local text = tostring(main.scanButton:GetText())
  -- (en la cabecera, de 120 px, el nombre largo se corta: se salía del botón)
  expect(text:find("ForeverForg…" .. ES.SEP, 1, true) == 1, "cabecera: %s", text)
  local ahText = tostring(CraftersJournalAHButton:GetText())
  expect(ahText:find(string.format(L["Leyendo el escaneo de %s: %s"], "ForeverForge_Auction", ""), 1, true), "botón de la AH: %s", ahText)
  local said = string.format(L["Este escaneo lo ha pedido %s, no Crafter's Journal: el addon solo lee sus datos."], "ForeverForge_Auction")
  expect(AHTooltip():find(said, 1, true), "tooltip: %s", AHTooltip())
  local logged = false
  for _, line in ipairs(ES.db.scanLog or {}) do if line:find("ForeverForge_Auction", 1, true) then logged = true end end
  expect(logged, "el registro no dice qué addon")
  RunTimers()
  -- Otro sin nombre en la pila, 16 min después: «Otro addon»
  CloseAHFully()
  NOW = NOW + 16 * 60
  OpenAH()
  QueryAuctionItems("", nil, nil, 0, nil, nil, true, false, nil)
  ES.Scanner:OnForeignScan("legacy", nil)
  ES:RefreshScanButtons()
  text = tostring(main.scanButton:GetText())
  expect(text:find(L["Otro addon"] .. ES.SEP, 1, true) == 1, "cabecera sin nombre: %s", text)
  RunTimers()
end, { state = "empty" })

-- (open-ah-without-scan) Bruno, 2026-12-10: «¿por qué se lanza un scan si tengo uno reciente
-- de la app?». Pulsaba el botón de encima de la AH para abrir el addon, y ese botón
-- también escaneaba. Con precios de menos de 2 h ahora solo abre el addon
test("botón de la AH con precios recientes: abre el addon sin escanear; con precios viejos, escanea", function()
  ES.CommunityPrices.STALE_MINUTES = 60 -- (corte de 1 h: el de por defecto es 6 h desde el 16-12)
  local L = ES.L
  InstallAuctionator()
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  OpenAH()
  local b = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect_eq(b:GetText(), "Crafter's Journal", "texto con precios recientes")
  -- (fresh-community-scan) De otro jugador y recientes: lo dice, sin hablar de escanear
  expect(AHTooltip():find(L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], 1, true),
    "tooltip con precios recientes: %s", AHTooltip())
  b._scripts.OnClick(b)
  expect(not ES.Scanner:IsBusy(), "escaneó con precios de 20 min")
  expect_eq(AUCTIONATOR_FULL_SCANS or 0, 0, "pidió el escaneo de Auctionator con precios de 20 min")
  expect(ES:GetMainFrame():IsShown(), "no abrió el addon")
  -- La cabecera sí escanea aunque sean recientes
  ES:GetMainFrame().scanButton._scripts.OnClick(ES:GetMainFrame().scanButton)
  expect(ES.Scanner:IsBusy(), "la cabecera no escanea")
  RunTimers()
  local log = table.concat(ES.db.scanLog or {}, "\n")
  expect(log:find("Escanear pulsado: cabecera", 1, true), "el registro no dice desde dónde: %s", log)
  -- Precios de 3 h, 16 min después: el botón de la AH escanea
  CloseAHFully()
  NOW = NOW + 16 * 60
  ES.db.scans = {}
  CommunityAt(time() - 3 * 3600)
  OpenAH()
  expect_eq(b:GetText(), L["Crafter's Journal: Escanear"], "texto con precios viejos")
  b._scripts.OnClick(b)
  expect(ES.Scanner:IsBusy(), "con precios de 3 h no escanea")
  RunTimers()
  log = table.concat(ES.db.scanLog or {}, "\n")
  expect(log:find("Escanear pulsado: botón de la AH", 1, true), "el registro no dice desde dónde: %s", log)
end, { state = "empty" })

test("opción «Escanear al abrir el addon desde la AH»: siempre, si hace falta (por defecto) o nunca", function()
  local L = ES.L
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  expect_eq(ES:AHButtonScanMode(), "stale", "por defecto")
  -- Siempre: con precios de 20 min, escanea
  ES.db.scans = {}
  CommunityAt(time() - 20 * 60)
  ES.db.ahButtonScan = "always"
  OpenAH()
  local b = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect_eq(b:GetText(), L["Crafter's Journal: Escanear"], "texto con Siempre")
  b._scripts.OnClick(b)
  expect(ES.Scanner:IsBusy(), "con Siempre no escanea")
  RunTimers()
  b._scripts.OnClick(b)
  expect(not ES.Scanner:IsBusy(), "pidió otro escaneo dentro de los 15 min")
  -- Nunca: sin precios, ni escanea ni brilla
  CloseAHFully()
  NOW = NOW + 16 * 60
  ES.db.scans = {}
  CraftersJournalPrices = nil
  ES.db.ahButtonScan = "never"
  OpenAH()
  expect_eq(b:GetText(), "Crafter's Journal", "texto con Nunca")
  expect(b.stale == false, "con Nunca brilla")
  expect(AHTooltip():find(L["Abre Crafter's Journal. Para escanear, usa Escanear en la cabecera del addon (lo has elegido en las opciones)."], 1, true),
    "tooltip con Nunca: %s", AHTooltip())
  b._scripts.OnClick(b)
  expect(not ES.Scanner:IsBusy(), "con Nunca escanea")
  -- La cabecera sí
  ES:GetMainFrame().scanButton._scripts.OnClick(ES:GetMainFrame().scanButton)
  expect(ES.Scanner:IsBusy(), "con Nunca, la cabecera no escanea")
  RunTimers()
end, { state = "empty" })

-- (choose-scan-stale-minutes) Bruno: elegir en las opciones a partir de cuántos minutos
-- el botón de la AH escanea (por defecto 60), según la edad de los precios con los que
-- trabaja el addon (los de la app o el tuyo)
test("precios viejos: 6 h fijas, el botón de la AH escanea según la edad de los precios", function()
  local L = ES.L
  local CP = ES.CommunityPrices
  AUCTIONS = { { item = 2318, count = 5, buyout = 125, owner = "Ana", tl = 4 } }
  expect_eq(CP.StaleMinutes(), 360, "por defecto")
  expect_eq(ES.ScanStaleText(), string.format(L["%d h"], 6), "texto por defecto")
  ES.CommunityPrices.STALE_MINUTES = 60 -- (lo de abajo, con el corte de 1 h)
  -- Precios de la app de hace 45 min: no escanea
  ES.db.scans = {}
  CommunityAt(time() - 45 * 60)
  OpenAH()
  local b = expect(CraftersJournalAHButton, "no hay botón encima de la AH")
  expect_eq(b:GetText(), "Crafter's Journal", "texto con 45 min")
  expect(b.stale == false, "con 45 min brilla")
  b._scripts.OnClick(b)
  expect(not ES.Scanner:IsBusy(), "escaneó con precios de 45 min")
  -- De hace 75 min: escanea
  CloseAHFully()
  CommunityAt(time() - 75 * 60)
  OpenAH()
  expect_eq(b:GetText(), L["Crafter's Journal: Escanear"], "texto con 75 min")
  expect(b.stale == true, "con 75 min no brilla")
  -- Con la opción en 120 min, los de 75 min ya no
  ES.CommunityPrices.STALE_MINUTES = 120
  ES:RefreshScanButtons()
  expect_eq(b:GetText(), "Crafter's Journal", "texto con 75 min y la opción en 120")
  expect(b.stale == false, "con 75 min y la opción en 120 brilla")
  expect(AHTooltip():find(L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], 1, true),
    "tooltip con la opción en 120: %s", AHTooltip())
  b._scripts.OnClick(b)
  expect(not ES.Scanner:IsBusy(), "escaneó con 75 min y la opción en 120")
  -- Con 30 min, sí
  ES.CommunityPrices.STALE_MINUTES = 30
  ES:RefreshScanButtons()
  b._scripts.OnClick(b)
  expect(ES.Scanner:IsBusy(), "no escaneó con 75 min y la opción en 30")
  RunTimers()
  -- El verde de la edad sigue el mismo corte
  ES.CommunityPrices.STALE_MINUTES = 90
  expect_eq(CP.AgeColor(80 * 60), "|cff40ff40", "80 min con la opción en 90")
  expect(CP.AgeColor(100 * 60) ~= "|cff40ff40", "100 min con la opción en 90 sale en verde")
  expect_eq(CP.MinutesText(90), string.format(L["%d h %d min"], 1, 30), "90 min")
  expect_eq(CP.MinutesText(45), string.format(L["%d min"], 45), "45 min")
end, { state = "empty" })

test("Auctionator con el escaneo automático sin su configuración o con error: como si no lo tuviera", function()
  local Autoscan = ES.Scanner.AuctionatorAutoscan
  expect(type(Autoscan) == "function", "no hay Scanner.AuctionatorAutoscan")
  expect_eq(Autoscan(), nil, "sin Auctionator")
  InstallAuctionator()
  expect_eq(Autoscan(), nil, "apagado")
  AUCTIONATOR_AUTOSCAN = true
  expect_eq(Autoscan(), 15, "encendido, intervalo por defecto")
  AUCTIONATOR_AUTOSCAN_INTERVAL = 60
  expect_eq(Autoscan(), 60, "intervalo de 60 min")
  Auctionator.Config.Get = function() error("Auctionator: error simulado") end
  no_error(function() expect_eq(Autoscan(), nil, "con Config.Get que falla") end)
  Auctionator.Config = { Options = {}, Get = function() return true end }
  expect_eq(Autoscan(), nil, "sin la opción AUTOSCAN")
end, { state = "empty" })

test("textos del escaneo voluntario: en todos los idiomas, sin membresía, app ni enlaces", function()
  local keys = { "Sin precios de esta Casa de Subastas", "No hay precios de esta Casa de Subastas: escanea para tenerlos.",
    "Precios de %s: escanea para actualizarlos.", "Los precios tienen menos de %s: no hace falta escanear.",
    AUTOSCAN_TIP, AUTOSCAN_SAID, "Otro addon", "Leyendo el escaneo de %s: %s",
    "Este escaneo lo ha pedido %s, no Crafter's Journal: el addon solo lee sus datos.",
    "Abrir opciones de Auctionator", NOTICE }
  for lang, t in pairs(ES.Locales) do
    for _, k in ipairs(keys) do
      local s = expect(t[k], "%s: falta «%s»", lang, k):lower()
      for _, bad in ipairs({ "miembro", "member", "mitglied", "membre", "\209\131\209\135\208\176\209\129\209\130", " app", "http", "www", "%.com" }) do
        expect(not s:find(bad), "%s: «%s» dice «%s»", lang, s, bad)
      end
      -- (los mismos %d y %s, en el mismo orden)
      local function Specs(x) local o = {} for sp in x:gmatch("%%[ds]") do o[#o + 1] = sp end return table.concat(o) end
      expect_eq(Specs(t[k]), Specs(k), lang .. ": formatos de «" .. k .. "»")
    end
  end
end, { state = "empty" })
