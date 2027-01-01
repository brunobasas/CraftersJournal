-- Arranque y eventos: el addon carga y abre su ventana con cualquier cosa guardada,
-- y ningún evento que registra da error

-- Abre la ventana y pasa por todas las pestañas (sin errores, es lo que se comprueba)
-- (oneProf: solo la página de una profesión; las 8 cuestan, con precios, varios segundos)
local function VisitAllTabs(oneProf)
  OpenMain()
  for _, key in ipairs({ "home", "shopping", "money", "inventory", "invest", "favor", "calc", "patterns" }) do
    ES:SelectPage(key)
    RunTimers()
  end
  -- El detalle de cada inversión (si hay cartera)
  for itemID in pairs(ES.Invest.Book()) do
    ES:ShowInvestItem(itemID)
    RunTimers()
  end
  for _, prof in ipairs(oneProf and { "Leatherworking" } or ProfessionKeys()) do
    ES:SelectPage(prof)
    RunTimers()
  end
end

test("sin nada guardado: carga y abre la ventana", function()
  expect(ES.db and type(ES.db.scans) == "table", "no creó lo guardado")
  OpenMain()
  expect(ES:GetMainFrame():IsShown(), "la ventana no se abrió")
  VisitAllTabs()
end, { state = "empty" })

test("con un escaneo: todas las pestañas se abren", function() VisitAllTabs() end, { state = "scan" })
test("con datos completos: todas las pestañas se abren", function() VisitAllTabs() end, { state = "full" })

test("los datos de prueba son siempre los mismos", function()
  local function Same(a, b, path)
    if type(a) ~= type(b) then error(path .. ": " .. type(a) .. " / " .. type(b)) end
    if type(a) ~= "table" then
      if a ~= b then error(path .. ": " .. tostring(a) .. " / " .. tostring(b)) end
      return
    end
    for k, v in pairs(a) do Same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. ": falta en la primera") end end
  end
  Same(Fixtures.State("full"), Fixtures.State("full"), "full")
  Same(Fixtures.State("scan"), Fixtures.State("scan"), "scan")
end, { boot = false })

-- Formatos antiguos que el addon sabe migrar -----------------------------------

-- (earn-gold-minimum) Quien ya había pasado por la vez de la 0.79.0 y tenía el % guardado:
-- en la 0.80.5 vuelve al mínimo en oro por defecto (1g), una sola vez
test("Ganar dinero: el % guardado se borra una vez y vuelve el mínimo en oro de por defecto", function()
  Boot({ scans = {}, earnMinInOptions = true, earnMinMode = "pct", earnMinPct = 5, earnMinProfit = 100 })
  local db = ES.db
  expect(db.earnMinPct == nil and db.earnMinMode == nil and db.earnMinProfit == nil, "el % de antes sigue guardado")
  expect(db.earnMinGold and db.earnMinInOptions == nil, "sin la marca de la vez")
  expect_eq(ES.Earn.MinLineProfit(), ES.Earn.DEFAULT_MIN_LINE, "el mínimo por defecto")
  expect_eq(ES.Earn.DEFAULT_MIN_LINE, 1000, "por defecto, 10s por fabricación")
  -- (earn-worth-crafting) El de la 0.80.5-0.80.10 era por receta: 50s no pasan a ser 50s por fabricación
  Boot({ scans = {}, earnMinGold = true, earnMinProfit = 5000 })
  expect_eq(ES.Earn.MinLineProfit(), 1000, "los 50s por receta de antes cuentan como 50s por fabricación")
  expect_eq(ES.Earn.MinReturn(), 15, "retorno mínimo por defecto")
  -- (lo que elija después se queda)
  Boot({ scans = {}, earnMinGold = true, earnMinPerCraft = true, earnMinProfit = 50000, earnMinPct = 30 })
  expect_eq(ES.Earn.MinLineProfit(), 50000, "el mínimo elegido no sobrevive a /reload")
  expect_eq(ES.Earn.MinReturn(), 30, "el retorno elegido no sobrevive a /reload")
end, { boot = false })

test("formatos antiguos: se migran al cargar", function()
  local guid = UnitGUID("player")
  Boot({
    scans = {},
    minimap = { angle = 200 },                    -- (antes de LibDBIcon)
    chars = { ["Bruno-Realm"] = { prof = {} } },  -- (rutas por nombre, antes del GUID)
    charsMigrated = true,
    sellSeen = { [2318] = 10 }, sellSeenCleaned = true,
    mail = { x = 1 }, earnBudget = 100, activeAH = "Realm-Neutral", sellGear = true, useGPS = true,
    noForeignScans = true, -- (opción "Leer los escaneos de otros addons": ya se leen siempre)
    investNoAuctionatorTip = true, -- (la X del consejo de instalar Auctionator: ya no hay consejo)
    noNeutralAHNotice = true, -- (el aviso de la AH neutral ya no es una opción)
    -- (el mínimo de Ganar dinero elegido en la cabecera, que ya no está ahí: Bruno 16-12)
    earnMinPct = 30, earnMinMode = "pct", earnMinProfit = 10000, earnInvestCap = 5000000,
    characters = { [guid] = {
      prof = { Leatherworking = { target = 225, useAH = false }, Tailoring = { target = 152 } },
      shopping = { { kind = "route", key = "Leatherworking", title = "vieja", items = {} },
                   { kind = "money", title = "mía", items = { { itemID = 2318, need = 5, unit = 25, source = "ah" } } } },
    } },
  })
  local db = ES.db
  expect(db.chars == nil and db.charsMigrated == nil, "chars sigue ahí")
  expect(db.sellSeen == nil and db.mail == nil and db.earnBudget == nil and db.activeAH == nil, "claves antiguas sin quitar")
  expect(db.noForeignScans == nil, "la opción de no leer los escaneos de otros addons sigue guardada")
  expect(db.investNoAuctionatorTip == nil, "la X del consejo de instalar Auctionator sigue guardada")
  expect(db.noNeutralAHNotice == nil, "el aviso de la AH neutral sigue apagado")
  expect(db.earnMinPct == nil and db.earnMinMode == nil and db.earnMinProfit == nil,
    "el mínimo elegido en la cabecera (que ya no se ve) sigue mandando: un 30% dejaba el lote vacío")
  expect_eq(db.earnInvestCap, 5000000, "el tope de lo que inviertes no sobrevive a /reload")
  local c = db.characters[guid]
  expect_eq(c.prof.Leatherworking.target, nil, "objetivo 225 antiguo")
  expect_eq(c.prof.Leatherworking.useAH, nil, "useAH")
  expect_eq(c.prof.Tailoring.target, nil, "objetivo 152 (nivel + 150 antiguo)")
  expect_eq(#c.shopping, 1, "listas de ruta antiguas quitadas")
  expect_eq(c.shopping[1].kind, "money", "la lista que queda")
  expect(type(db.minimap) == "table", "minimapa")
  note("minimapa tras migrar: angle=%s minimapPos=%s", tostring(db.minimap.angle), tostring(db.minimap.minimapPos))
  VisitAllTabs()
end, { boot = false })

-- Lo guardado roto: cada caso por separado, para saber cuál falla --------------

-- (con la clave de antes del parche, como Fixtures: al arrancar pasa a la nueva)
local function RealmKey() return "Realm-" .. FACTION end

local BROKEN = {
  { "un escaneo sin objetos", function(db) db.scans[RealmKey()] = { time = NOW } end },
  { "un escaneo vacío", function(db) db.scans[RealmKey()] = {} end,
    check = function()
      expect(ES.db.scans[RealmKey()] == nil and ES.db.scans[ES:RealmKey()] == nil, "el escaneo vacío sigue guardado")
    end },
  { "escaneos que no son una tabla", function(db) db.scans = "roto" end },
  { "historial vacío del reino", function(db) db.history = { [RealmKey()] = {} } end },
  { "personaje vacío", function(db) db.characters = { [UnitGUID("player")] = {} } end },
  { "ajustes de profesión vacíos", function(db) db.characters = { [UnitGUID("player")] = { prof = { Leatherworking = {}, Tailoring = { lock = {} } } } } end,
    check = function() expect(ES:RouteLock("Tailoring") == nil, "la ruta fijada vacía sigue guardada") end },
  { "ruta fijada que no es una tabla", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lock = true } } } } end,
    check = function() expect(ES:RouteLock("Tailoring") == nil, "la ruta fijada rota sigue guardada") end },
  { "ruta fijada buena: se queda", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lock = { from = 1, to = 75, started = 5 } } } } } end,
    check = function() expect(ES:RouteLock("Tailoring"), "se quitó una ruta fijada con sus niveles") end },
  -- Última ruta guardada (settings.lastRoute, ver ES:StorePlan): se descarta y se calcula
  { "ruta guardada que no es una tabla", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lastRoute = true } } } } end,
    check = function() ES:CachedPlan("Tailoring", 1, 75) expect(ES.db.prof.Tailoring.lastRoute == nil, "la ruta guardada rota sigue guardada") end },
  { "ruta guardada sin recetas", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lastRoute = { key = "x", reached = 75 } } } } } end,
    check = function() ES:CachedPlan("Tailoring", 1, 75) expect(ES.db.prof.Tailoring.lastRoute == nil, "la ruta guardada sin recetas sigue guardada") end },
  { "ruta guardada con las recetas vacías", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lastRoute = { key = "x", reached = 75, choice = {} } } } } } end,
    check = function() ES:CachedPlan("Tailoring", 1, 75) expect(ES.db.prof.Tailoring.lastRoute == nil, "la ruta guardada vacía sigue guardada") end },
  { "ruta guardada con recetas que no son números", function(db) db.characters = { [UnitGUID("player")] = { prof = { Tailoring = { lastRoute = { key = "x", reached = 75, choice = { [1] = "Linen" }, bags = 3 } } } } } end,
    check = function() ES:CachedPlan("Tailoring", 1, 75) expect(ES.db.prof.Tailoring.lastRoute == nil, "la ruta guardada rota sigue guardada") end },
  { "lista de compra sin materiales", function(db) db.characters = { [UnitGUID("player")] = { shopping = { { kind = "money", title = "x", items = {} } } } } end },
  -- Lote empezado de Ganar dinero (Earn.ActiveBatch)
  { "lote empezado que no es una tabla", function(db) db.characters = { [UnitGUID("player")] = { batch = true } } end,
    check = function() expect(ES.Earn.ActiveBatch() == nil, "el lote roto cuenta como empezado") end },
  { "lote empezado con líneas rotas", function(db) db.characters = { [UnitGUID("player")] = { batch = { started = 5, lines = { "x", { recipeID = 2152 } } } } } end,
    check = function() expect(ES.Earn.ActiveBatch() == nil, "el lote roto cuenta como empezado") end },
  { "lote empezado bueno: se queda", function(db) db.characters = { [UnitGUID("player")] = { batch = { started = 5, scanTime = 1,
      lines = { { recipeID = 2152, profKey = "Leatherworking", itemID = 2304, qty = 1, crafts = 4, done = 1, sellWhere = "ah", price = 1000, have0 = 0,
        buy = { { itemID = 2318, per = 1, source = "ah", unit = 25 }, "roto" }, made = {} } } } } } end,
    check = function() expect(ES.Earn.ActiveBatch() and ES.Earn.ActiveBatch().lines[1].done == 1, "se quitó un lote empezado bueno") end },
  { "cálculos vacíos", function(db) db.calcs = {} end,
    check = function() expect(ES.Calc:Add("Leatherworking", 2152).id == 1, "el primer cálculo no es el 1") end },
  { "cálculos con lista pero sin número siguiente", function(db) db.calcs = { list = { { id = 4, prof = "Leatherworking", recipe = 2152, qty = 1, prices = {} } } } end,
    check = function() expect_eq(ES.Calc:Add("Leatherworking", 2152).id, 5, "número del cálculo nuevo") end },
  { "cálculo sin receta", function(db) db.calcs = { nextID = 2, selected = 1, list = { { time = NOW } } } end },
  { "recetas sabidas vacías", function(db) db.known = { ["Bruno-Realm"] = {} } end },
  { "asistente vacío", function(db) db.assistant = {} end },
  { "registro de errores vacío", function(db) db.errorLog = {} end },
  { "precios de instructor vacíos", function(db) db.trainerFees = {} db.trainerUnknown = {} end },
  { "stock de vendedor vacío", function(db) db.vendorStock = { [1347] = {} } end },
  { "idioma desconocido", function(db) db.lang = "xx" end },
  { "página guardada que ya no existe", function(db) db.lastPage = "auctions" end },
  { "minimapa que no es una tabla", function(db) db.minimap = true end },
  { "recetas desbloqueadas que no son una tabla", function(db) db.unlockSeen = true end },
  { "recetas desbloqueadas de un personaje que no son una tabla", function(db) db.unlockSeen = { ["Bruno-Player-1-00000001"] = 5 } end },
}

for _, case in ipairs(BROKEN) do
  test("lo guardado roto: " .. case[1], function()
    local db = Fixtures.State("scan")
    case[2](db)
    Boot(db)
    VisitAllTabs(true)
    if case.check then case.check() end
  end, { boot = false, known = case[3] })
end

-- Lo publicado (sin DevTools.lua) -----------------------------------------------
-- Farmeo y Exportar la ruta a la web se publican desde la 0.79.0 (release-0-79-0):
-- encendidos para todos (ES.FarmEnabled y ES.WebEnabled, Core.lua). Las pruebas cargan
-- DevTools.lua: para arrancar como el zip de CurseForge se quita su marca antes de Boot
local function OptionKeys()
  ES:OpenOptions("general")
  RunTimers()
  local keys = {}
  for _, cb in ipairs(ES:OptionsWindow().checks) do keys[cb.option.key] = true end
  return keys
end

test("lo publicado (sin DevTools.lua): con pestaña de Farmeo y botón Exportar, y sus opciones", function()
  ES.devToolsLoaded, ES.DevCommand = nil, nil
  local db = Fixtures.State("full")
  db.devFarm = false -- (el interruptor del desarrollador no cuenta en lo publicado)
  Boot(db)
  expect(ES.FarmEnabled(), "Farmeo apagado en lo publicado")
  expect(ES.WebEnabled(), "Exportar a la web apagado en lo publicado")
  local main = OpenMain()
  expect(main.pages.farm, "sin página de Farmeo")
  local tabbed = false
  for _, tab in ipairs(main.tabs) do tabbed = tabbed or tab.key == "farm" end
  expect(tabbed, "sin pestaña de Farmeo")
  -- (el botón solo sale con una ruta calculada en la página: engine.lua)
  expect(main.exportButton, "sin botón Exportar a la web")
  local keys = OptionKeys()
  expect(keys.noExportButton, "sin la opción del botón Exportar a la web")
  -- Sin DevTools.lua no hay comandos del desarrollador (ni /cj sonda correo)
  expect_eq(ES.DevCommand, nil, "comandos del desarrollador en lo publicado")
end, { boot = false })

local function ReadFile(path)
  local f = assert(io.open(ADDON_DIR .. "/" .. path, "r"))
  local s = f:read("*a")
  f:close()
  return s
end

-- Farmeo (split-farming-module): sus archivos y sus datos (Data/FarmSpawns.lua, las capas de
-- exploración de Data/MapOverlays.lua) van en el zip desde la 0.79.0, ahora en su módulo
-- CraftersJournal_Farming (LoadOnDemand, al lado del núcleo: move-folders de .pkgmeta, y
-- tools/package.py lo mismo). Si faltaran los datos (un zip roto), el addon carga y abre igual
test("lo publicado lleva el módulo de Farmeo con sus datos (y arranca aun sin ellos)", function()
  local toc = ReadFile("CraftersJournal.toc")
  local packaged = toc:gsub("#@do%-not%-package@.-#@end%-do%-not%-package@", "")
  local farmToc = ReadFile("CraftersJournal_Farming/CraftersJournal_Farming.toc")
  expect(farmToc:find("\n## LoadOnDemand: 1", 1, true), "el módulo de Farmeo no es LoadOnDemand")
  expect(farmToc:find("\n## Dependencies: CraftersJournal", 1, true), "el módulo de Farmeo no depende del núcleo")
  expect(farmToc:find("\n## Version: @project-version@", 1, true), "el .toc de Farmeo sin @project-version@")
  expect(not farmToc:find("## SavedVariables", 1, true), "Farmeo con SavedVariables propias (la app lee CraftersJournalDB.farm)")
  for _, name in ipairs({ "Farm.lua", "FarmData.lua", "FarmUI.lua", "Data\\FarmSpawns.lua", "Data\\MapOverlays.lua" }) do
    expect(farmToc:find("\n" .. name, 1, true), "%s no va en el .toc de Farmeo", name)
    expect(not packaged:find(name, 1, true), "%s sigue en el .toc del núcleo", name)
  end
  local pkgmeta = ReadFile(".pkgmeta")
  expect(pkgmeta:find("move%-folders:%s*\n%s*CraftersJournal/CraftersJournal_Farming: CraftersJournal_Farming"), ".pkgmeta no saca el módulo al lado del núcleo")
  expect(not pkgmeta:find("%- CraftersJournal_Farming"), ".pkgmeta ignora el módulo")
  local py = ReadFile("tools/package.py")
  expect(py:find('MODULES = ("CraftersJournal_Farming",)', 1, true), "tools/package.py no empaqueta el módulo")
  local ignored = py:match("\nIGNORE_FILES = (%b{})") or ""
  expect(#ignored > 0 and not ignored:find("Farm", 1, true), "tools/package.py ignora algo de Farmeo")
  local release = ReadFile(".github/workflows/release.yml")
  expect(release:find("CraftersJournal_Farming/CraftersJournal_Farming.toc", 1, true), "release.yml no pone la versión en el .toc de Farmeo")
  -- (lo que sigue sin publicarse)
  expect(not packaged:find("DevTools.lua", 1, true), "DevTools.lua va en el .toc publicado")
  expect(not packaged:find("Bankers.lua", 1, true), "Data\\Bankers.lua va en el .toc publicado")
  -- Sin DevTools.lua ni los datos
  ES.devToolsLoaded, ES.DevCommand = nil, nil
  ES.Data.FarmSpawns, ES.Data.FarmDrops, ES.Data.MapOverlays = nil, nil, nil
  Boot("full")
  VisitAllTabs(true)
  no_error(function()
    ES.FarmData.SpotMobs(1446, "mining", { 2770 })
    ES.FarmData.SpotMobs(1446, "mobs", { 2589 }, { [5419] = 3 })
  end)
end, { boot = false })

-- (package-without-dev-files) Los informes de tools/earn_audit.py (earn_audit_*.txt, con
-- los precios del desarrollador) están en la carpeta del addon y git los ignora, pero el
-- empaquetador local los metía en el zip de la 0.79.0. Ni el zip ni CurseForge los llevan
test("el empaquetador deja fuera lo que git ignora (los informes earn_audit_*.txt)", function()
  local py = ReadFile("tools/package.py")
  local globs = py:match("\nIGNORE_GLOBS = (%b())") or ""
  expect(globs:find('"earn_audit_*.txt"', 1, true), "tools/package.py no deja fuera earn_audit_*.txt")
  expect(py:find("check-ignore", 1, true), "tools/package.py no deja fuera lo que git ignora")
  expect(ReadFile(".pkgmeta"):find('%- "?earn_audit_%*%.txt"?'), ".pkgmeta no ignora earn_audit_*.txt")
end)

-- (release-0-78-0, release-0-79-0) Lo que no se publica en el addon (la membresía, los
-- pagos, los precios de la comunidad de la app) tampoco se anuncia: ni en la última
-- sección del CHANGELOG (las notas de CurseForge) ni en las novedades de la última
-- versión. Farmeo y Exportar la ruta sí, desde la 0.79.0 (la web, solo como el sitio
-- donde se abre la ruta exportada, que es lo que dice el botón). Las novedades sí pueden
-- nombrar la app gratis y que trae el escaneo que sube cualquier jugador (Bruno,
-- 2026-12-18), pero sin la palabra «comunidad»: ni membresía ni pagos
local function Mentions(text, words)
  local low = text:lower()
  for _, w in ipairs(words) do
    if low:find("%f[%w]" .. w .. "%f[%W]") then return w end
  end
end

test("el CHANGELOG y las novedades de la última versión no anuncian la membresía, los pagos ni la comunidad", function()
  local changelog = ReadFile("CHANGELOG.md")
  local last = changelog:match("\n## [%d%.]+%s*\n(.-)\n## ") or ""
  expect(#last > 0, "sin sección de la última versión en el CHANGELOG")
  local word = Mentions(last, { "community", "membership", "member", "members", "premium", "subscription",
    "payment", "payments", "paid", "app" })
  expect(not word, "el CHANGELOG de la última versión habla de «" .. tostring(word) .. "»")
  local newest = ES.WHATS_NEW[1]
  for _, it in ipairs(newest.items) do
    local w = Mentions(it.title .. " " .. it.text, { "comunidad", "membresía", "miembros", "socios", "premium",
      "suscripción", "pago", "pagos" })
    expect(not w, "las novedades de la " .. newest.version .. " hablan de «" .. tostring(w) .. "»: " .. it.title)
  end
end)

-- (farm-app-note-clickable) La app de Windows es gratis y ya está publicada: la novedad de Farmeo
-- la nombra (sin enlace, sin membresía ni pagos), para que se sepa de dónde salen otros spots
test("la novedad de Farmeo de la 0.79.0 nombra la app", function()
  -- (la versión que estrenó Farmeo; las siguientes traen sus propias novedades)
  local newest
  for _, v in ipairs(ES.WHATS_NEW) do if v.version == "0.79.0" then newest = v end end
  if not expect(newest, "sin novedades de la 0.79.0") then return end
  local farm
  for _, it in ipairs(newest.items) do
    if it.title == "Nueva pestaña: Farmeo" then farm = it end
  end
  expect(farm, "sin la novedad de Farmeo en la " .. newest.version)
  expect(Mentions(farm.text, { "app" }), "la novedad de Farmeo no nombra la app: " .. farm.text)
  expect(not farm.text:find("http", 1, true), "la novedad lleva un enlace")
end)

test("la copia del desarrollador (con DevTools.lua): con Farmeo y el botón Exportar a la web", function()
  Boot("full")
  expect(ES.devToolsLoaded, "las pruebas no cargan DevTools.lua")
  local main = OpenMain()
  expect(main.pages.farm, "sin página de Farmeo")
  -- (el botón solo sale con una ruta calculada en la página: engine.lua)
  expect(main.exportButton, "sin botón Exportar a la web")
  local keys = OptionKeys()
  expect(keys.noExportButton, "sin la opción del botón Exportar a la web")
end, { boot = false })

-- Eventos ------------------------------------------------------------------------

-- Argumentos habituales de cada evento (los demás, sin argumentos)
local ARGS = {
  ADDON_LOADED = { "CraftersJournal" },
  CHAT_MSG_SYSTEM = { "Has aprendido a fabricar: Light Armor Kit." },
  CHAT_MSG_SKILL = { "Your skill in Leatherworking has increased to 50." },
  UI_ERROR_MESSAGE = { 0, "No puedes hacer eso ahora." },
  UNIT_SPELLCAST_SUCCEEDED = { "player", "Cast-3-0-0-0-2152-0000000000", 2152 },
  GET_ITEM_INFO_RECEIVED = { 2318, true },
  CURRENCY_DISPLAY_UPDATE = { 3402, 10, 1 },
  NEW_RECIPE_LEARNED = { 2152 },
  LEARNED_SPELL_IN_TAB = { 2152, 1 },
  QUEST_TURNED_IN = { 92110, 0, 0 },
  TRAIT_CONFIG_UPDATED = { 1 },
  TRAIT_NODE_CHANGED = { 1 },
  TRAIT_TREE_CHANGED = { 1 },
  ADDON_ACTION_BLOCKED = { "OtroAddon", "UseAction()" },
  ADDON_ACTION_FORBIDDEN = { "OtroAddon", "UseAction()" },
}
-- PLAYER_LOGOUT va aparte: es el último del juego (guarda y suelta lo del personaje)
local LAST = { PLAYER_LOGOUT = true }

local function FireAll(withArgs)
  local fired = {}
  for _, e in ipairs(EVENT_ORDER) do
    if not LAST[e] then
      local ok, err
      if withArgs and ARGS[e] then ok, err = pcall(FireEvent, e, unpack(ARGS[e]))
      else ok, err = pcall(FireEvent, e) end
      if not ok then error(e .. (withArgs and " (con argumentos)" or " (sin argumentos)") .. ": " .. tostring(err), 0) end
      RunTimers()
      fired[#fired + 1] = e
    end
  end
  return fired
end

test("eventos sin argumentos, con la ventana cerrada", function()
  local fired = FireAll(false)
  expect(#fired >= 20, "pocos eventos registrados: %d", #fired)
  note("%d eventos: %s", #fired, table.concat(fired, " "))
end, { state = "full" })

test("eventos con sus argumentos, con la ventana cerrada", function() FireAll(true) end, { state = "full" })

test("eventos sin argumentos, con la ventana abierta en cada pestaña", function()
  for _, key in ipairs({ "home", "shopping", "money", "inventory", "favor", "calc", "patterns", "Leatherworking" }) do
    OpenPage(key)
    FireAll(false)
  end
end, { state = "full" })

test("eventos con sus argumentos, con la ventana abierta", function()
  OpenPage("Leatherworking")
  FireAll(true)
end, { state = "full" })

test("eventos sin profesiones ni escaneo (usuario nuevo)", function()
  FireAll(false)
  FireAll(true)
end, { state = "empty" })

-- Registro de errores (Core.lua) ------------------------------------------------
-- El addon no se pone delante del manejador de errores del juego: si no, su código
-- corría en los errores de otros addons y el juego le prohibía lo que venía después
-- (UseContainerItem al abrir una caja desde las bolsas, junto a EllesmereUI)
test("el addon no cambia el manejador de errores del juego", function()
  expect(geterrorhandler() == GAME_ERROR_HANDLER, "al cargar, el manejador es el del addon")
  FireEvent("PLAYER_ENTERING_WORLD")
  RunTimers()
  expect(geterrorhandler() == GAME_ERROR_HANDLER, "al entrar en el mundo, el manejador es el del addon")
end)

-- Lo que apuntó ES:RecordError a propósito en la prueba (si no, el lanzador lo da por fallo)
local function TakeRecorded()
  local list = {}
  for i = 1, #RECORDED_ERRORS do list[i] = RECORDED_ERRORS[i] end
  for i = #RECORDED_ERRORS, 1, -1 do RECORDED_ERRORS[i] = nil end
  return list
end

local L = ES.L

local function Printed(text)
  for _, p in ipairs(PRINTS) do if p:find(text, 1, true) then return true end end
  return false
end

test("/cj errores grabar: graba los errores de Lua del addon, no los ajenos", function()
  debugstack = function() return "pila de prueba" end
  SlashCmdList.CRAFTERSJOURNAL("errores grabar")
  local handler = geterrorhandler()
  expect(handler ~= GAME_ERROR_HANDLER and ES.RecordingLuaErrors(), "no se enganchó el manejador")
  expect(Printed(L["Grabando los errores de Lua del addon hasta la próxima recarga (/reload). Repite lo que fallaba y mira /cj errores."]),
    "no avisó de que graba")
  handler("Interface/AddOns/CraftersJournal/Core.lua:1: error de prueba")
  handler("Interface/AddOns/OtroAddon/OtroAddon.lua:1: error ajeno")
  -- Otra vez el comando: no se pone delante de sí mismo (si no, se llamaría en bucle)
  SlashCmdList.CRAFTERSJOURNAL("errors record")
  geterrorhandler()("Interface/AddOns/OtroAddon/OtroAddon.lua:2: otro ajeno")
  local log = ES.db.errorLog or {}
  expect_eq(#log, 1, "errores apuntados (solo el del addon)")
  expect_eq(log[1].kind, "lua", "tipo")
  expect(log[1].msg:find("error de prueba", 1, true), "mensaje apuntado: %s", log[1].msg)
  expect_eq(log[1].stack, "pila de prueba", "pila")
  expect_eq(#GAME_ERRORS, 3, "errores que llegan al manejador del juego")
  expect_eq(#TakeRecorded(), 1, "errores apuntados con ES:RecordError")
  PRINTS = {}
  SlashCmdList.CRAFTERSJOURNAL("errores")
  expect(Printed(L["Grabando los errores de Lua del addon hasta la próxima recarga (/reload)."]), "/cj errores no dice que está grabando")
end)

test("/cj errores sin grabar: no se apuntan errores de Lua y dice cómo grabarlos", function()
  -- (en una sesión normal nadie llama al manejador del addon: no está puesto)
  expect(not ES.RecordingLuaErrors(), "graba sin pedirlo")
  SlashCmdList.CRAFTERSJOURNAL("errores")
  expect(Printed(L["Ningún error registrado."]), "no dice que no hay errores")
  expect(Printed(L["Los errores de Lua del addon solo se graban con /cj errores grabar (hasta la próxima recarga)."]),
    "no dice cómo grabar los errores de Lua")
end)

test("acción prohibida al addon: se apunta siempre, sin grabar", function()
  FireEvent("ADDON_ACTION_FORBIDDEN", "CraftersJournal", "UseContainerItem()")
  FireEvent("ADDON_ACTION_FORBIDDEN", "CraftersJournal", "UseContainerItem()")
  FireEvent("ADDON_ACTION_FORBIDDEN", "OtroAddon", "UseContainerItem()")
  local log = ES.db.errorLog or {}
  expect_eq(#log, 1, "entradas")
  expect_eq(log[1].kind, "prohibida", "tipo")
  expect_eq(log[1].msg, "UseContainerItem()", "función")
  expect_eq(log[1].count, 2, "veces")
  expect_eq(#TakeRecorded(), 2, "apuntadas con ES:RecordError")
  SlashCmdList.CRAFTERSJOURNAL("errores")
  expect(Printed("[prohibida]|r x2"), "/cj errores no la lista")
end)

test("salir del juego guarda lo del personaje", function()
  OpenPage("Leatherworking")
  ES.db.lastProf = "Leatherworking"
  FireEvent("PLAYER_LOGOUT")
  expect(ES.db.prof == nil, "lo del personaje sigue suelto en ES.db")
  expect_eq(ES.charData.lastProf, "Leatherworking", "última profesión guardada")
end, { state = "full" })

-- Claves de lo guardado (Keys.lua, change ruleset-keys) ---------------------------
-- Desde el parche del cliente de Forever del 21/11/2026 el juego no da el reino: lo de
-- la AH va por modo de juego (ruleset) y bando, y lo del personaje por nombre y GUID

-- La clave de la AH con este cliente (como en una sesión nueva)
local function KeyFor(mode, faction, realm, noModes)
  GAME_MODE, FACTION, REALM = mode, faction, realm or ""
  local rules = C_GameRules
  if noModes then C_GameRules = nil end
  ES.Keys.Reset()
  local key = ES:RealmKey()
  C_GameRules = rules
  return key
end

test("claves: la de la AH es el modo de juego y el bando", function()
  expect_eq(KeyFor(14, "Alliance"), "gm14-Alliance", "PvP, Alianza")
  expect_eq(KeyFor(15, "Alliance"), "gm15-Alliance", "Normal, Alianza")
  expect_eq(KeyFor(14, "Horde"), "gm14-Horde", "PvP, Horda")
  expect_eq(KeyFor(0, "Alliance", "Realm", true), "Realm-Alliance", "cliente sin modos, con reino")
  expect_eq(ES:CharKey(), "Bruno-Player-1-00000001", "personaje")
end)

test("claves: sin modo al cargar, lo apuntado pasa a la clave buena cuando llega", function()
  GAME_MODE = 0
  Boot({})
  expect(ES.Keys.IsPending(ES:RealmKey()), "sin modo ni clave anterior, la clave no es la provisional: %s", ES:RealmKey())
  expect(ES.Invest:Add(4306, "buy", 5, 100), "no se apunta la compra")
  ES.History:Entries() -- (leer no crea nada)
  SetGameMode(14)
  RunTimers()
  expect_eq(ES:RealmKey(), "gm14-Alliance", "clave al llegar el modo")
  local book = ES.db.invest.account["gm14-Alliance"]
  expect(book and book[4306] and #book[4306].moves == 1, "la compra no pasó a la clave del modo")
  expect_eq(table.concat(BadKeys(ES.db), " "), "", "claves provisionales o vacías")
end, { boot = false })

test("claves: sin modo al cargar, se usa la última clave buena", function()
  GAME_MODE = 0
  Boot({ dataKey = { Alliance = "gm14-Alliance" }, scans = { ["gm14-Alliance"] = Fixtures.Scan() } })
  expect_eq(ES:RealmKey(), "gm14-Alliance", "clave sin modo")
  expect(ES.db.scans[ES:RealmKey()], "no se ve el escaneo de la última clave buena")
end, { boot = false })

test("claves: una sesión entera sin modo no guarda claves provisionales ni vacías", function()
  GAME_MODE = 0
  Boot({})
  ES.Invest:Add(4306, "buy", 5, 100)
  ES.Collection:SaveKnown("Cooking")
  FireEvent("PLAYER_LOGOUT")
  expect_eq(table.concat(BadKeys(ES.db), " "), "", "claves provisionales o vacías al salir")
end, { boot = false })

-- Antes llegaba un UNIT_SPELLCAST_SUCCEEDED por cada hechizo de cualquiera a tu
-- alrededor; los manejadores solo miran los tuyos (PR #8: RegisterUnitEvent)
test("hechizos lanzados: solo llegan los tuyos", function()
  local cast = { "Cast-3-0-0-0-2152-0000000000", 2152 }
  local mine = FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", unpack(cast))
  RunTimers()
  local others = FireEvent("UNIT_SPELLCAST_SUCCEEDED", "target", unpack(cast))
  RunTimers()
  expect(mine >= 2, "solo %d marcos reciben tus hechizos (Ganar dinero y las recetas con enfriamiento)", mine)
  expect_eq(others, 0, "marcos que reciben los hechizos de otro")
end)

-- Juntar lo de dos claves: no se pierde nada y dos veces da lo mismo que una
test("migración: juntar no pierde nada y es idempotente", function()
  local M = ES.Keys.Merge
  local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
  end
  local function Twice(merge, dst, src) return merge(merge(Copy(dst), Copy(src)), Copy(src)) end
  -- Cartera: los movimientos de las dos, sin repetir el que está en ambas, en orden
  local a = { [1] = { moves = { { t = 10, kind = "buy", n = 5, unit = 100 }, { t = 30, kind = "sell", n = 2, unit = 150 } } } }
  local b = { [1] = { moves = { { t = 20, kind = "buy", n = 1, unit = 90 }, { t = 10, kind = "buy", n = 5, unit = 100 } } },
              [2] = { moves = { { t = 5, kind = "buy", n = 3, total = 300 } } } }
  local book = Twice(M.Book, a, b)
  expect_eq(#book[1].moves, 3, "movimientos del objeto 1")
  expect_eq(book[1].moves[1].t .. "," .. book[1].moves[2].t .. "," .. book[1].moves[3].t, "10,20,30", "orden")
  expect(book[2] and #book[2].moves == 1, "el objeto que solo estaba en una se perdió")
  -- Historial: todas las entradas, por hora
  local h = Twice(M.History, { { time = 1 }, { time = 3 } }, { { time = 2 }, { time = 3 } })
  expect_eq(#h, 3, "entradas del historial")
  -- Precios por día: todos los días; uno repetido se queda con el de la clave nueva
  local d = Twice(M.Days, { [7] = "100:5;102:7" }, { [7] = "101:6;102:9", [8] = "100:1" })
  expect_eq(d[7], "100:5;101:6;102:7", "días del objeto 7")
  expect_eq(d[8], "100:1", "días del objeto 8")
  -- Escaneo: el más reciente entero
  expect_eq(M.Newer({ time = 5, items = {} }, { time = 9, items = {} }).time, 9, "escaneo más reciente")
  expect_eq(M.Newer({ time = 9, items = {} }, { time = 5, items = {} }).time, 9, "no cambia por uno más viejo")
  -- Recetas sabidas: todas
  local k = Twice(M.Known, { Cooking = { 1, 2 } }, { Cooking = { 2, 3 }, Tailoring = { 4 } })
  expect_eq(#k.Cooking, 3, "recetas de Cocina")
  expect(k.Tailoring and #k.Tailoring == 1, "se perdió Sastrería")
end)

-- Lo guardado como el SavedVariables de un jugador tras el parche: la cartera, el
-- escaneo y sus precios con la clave del reino, una compra y recetas apuntadas después
-- con las claves vacías ("-Alliance", "Bruno-")
local OLD = "CAMWOW EU4 Realm 6 PvP"
local function PlayerDB()
  local function Moves(t, n) return { moves = { { t = t, kind = "buy", n = n, unit = 100 } } } end
  local book = {}
  for i, id in ipairs({ 249391, 4306, 2592, 13468, 9258, 2589, 2318, 4338 }) do book[id] = Moves(1795000000 + i, 10 * i) end
  local scan = Fixtures.Scan()
  scan.time = 1795217572
  return {
    scans = { [OLD .. "-Alliance"] = scan },
    track = { [OLD .. "-Alliance"] = { time = 1795217572, v = 3, packed = "" } },
    history = { [OLD .. "-Alliance"] = { { time = 1794644173, elapsed = 1, snap = "" } }, ["-Alliance"] = {} },
    invest = { account = { [OLD .. "-Alliance"] = book, ["-Alliance"] = { [4306] = Moves(1795300000, 5) } } },
    investPrices = { [OLD .. "-Alliance"] = { [4306] = "20770:197" } },
    known = { ["Bruno-" .. OLD] = { Cooking = { 2538 } }, ["Bruno-"] = { Tailoring = { 2963 } } },
    lastFullScan = { ["Bruno-" .. OLD] = 1795210979, ["otro addon"] = 1795217538 },
  }
end

test("migración: lo guardado con el reino vuelve a salir con el cliente sin reino", function()
  Boot(PlayerDB())
  local key = ES:RealmKey()
  expect_eq(key, "gm14-Alliance", "clave")
  local n = 0
  for _ in pairs(ES.Invest.Book()) do n = n + 1 end
  expect_eq(n, 8, "objetos de la cartera")
  expect_eq(#ES.Invest.Book()[4306].moves, 2, "movimientos de Silk Cloth (el de antes y el de después del parche)")
  expect(ES.db.scans[key] and ES.db.scans[key].time == 1795217572, "el escaneo no está en la clave nueva")
  expect_eq(ES.db.investPrices[key] and ES.db.investPrices[key][4306], "20770:197", "precios por día")
  expect_eq(#ES.History:Entries(), 1, "entradas del historial")
  local me = ES.db.known[ES:CharKey()]
  expect(me and me.Cooking and me.Tailoring, "las recetas sabidas no pasaron al personaje")
  OpenPage("invest")
  expect_eq(ES:GetMainFrame().pages.invest.shownCards, 8, "fichas en la pestaña Inversiones")
  -- No queda nada con las claves de antes ni vacías
  expect_eq(table.concat(BadKeys(ES.db), " "), "", "claves vacías")
  for name, t in pairs(KeyedTables(ES.db)) do
    for k in pairs(t) do expect(not tostring(k):find(OLD, 1, true), "queda %s/%s", name, tostring(k)) end
  end
  -- Entrar otra vez no cambia nada
  ES.Keys.Reset()
  FireEvent("PLAYER_LOGIN")
  FireEvent("PLAYER_ENTERING_WORLD")
  RunTimers()
  expect_eq(#ES.Invest.Book()[4306].moves, 2, "movimientos de Silk Cloth al entrar otra vez")
  expect_eq(#ES.History:Entries(), 1, "entradas del historial al entrar otra vez")
end, { boot = false })

-- Dos rulesets en la misma cuenta: cada reino antiguo va al ruleset de sus personajes
test("migración: cada reino antiguo va al ruleset de sus personajes", function()
  local scanPvP, scanNormal = Fixtures.Scan(), Fixtures.Scan()
  scanPvP.time, scanNormal.time = 1000, 2000
  local db = {
    scans = { ["Reino PvP-Alliance"] = scanPvP, ["Reino Normal-Alliance"] = scanNormal },
    known = { ["Bruno-Reino PvP"] = { Cooking = { 2538 } }, ["Ana-Reino Normal"] = { Cooking = { 2539 } } },
  }
  GAME_MODE = 14
  Boot(db)
  expect(ES.db.scans["gm14-Alliance"] and ES.db.scans["gm14-Alliance"].time == 1000, "el PvP no pasó al 14")
  expect(ES.db.scans["Reino Normal-Alliance"], "lo del reino Normal se tocó al entrar en PvP")
  -- Después entra Ana, del reino Normal, en el ruleset Normal
  UnitName = function() return "Ana" end
  UnitGUID = function(u) if u == "player" then return "Player-6945-0000BBBB" end end
  GAME_MODE = 15
  ES.Keys.Reset()
  FireEvent("PLAYER_LOGIN")
  RunTimers()
  expect(ES.db.scans["gm15-Alliance"] and ES.db.scans["gm15-Alliance"].time == 2000, "el Normal no pasó al 15")
  expect(ES.db.scans["gm14-Alliance"].time == 1000, "el 14 cambió")
  expect(ES.db.known["Ana-Player-6945-0000BBBB"], "las recetas de Ana no pasaron a su personaje")
end, { boot = false })

-- Sin pistas de a qué reino era el personaje, y con varios reinos antiguos: no se adivina
test("migración: con varios reinos antiguos y sin pistas, no se toca nada", function()
  local db = { scans = { ["Reino A-Alliance"] = Fixtures.Scan(), ["Reino B-Alliance"] = Fixtures.Scan() } }
  Boot(db)
  expect(ES.db.scans["Reino A-Alliance"] and ES.db.scans["Reino B-Alliance"], "se borró un reino antiguo")
  expect(not ES.db.scans["gm14-Alliance"], "se movió un reino antiguo sin saber cuál era")
end, { boot = false })

-- Window stacking: other addons' windows can go in front of ours ------------------

-- Another addon's window, like TradeSkillMaster's in game: MEDIUM and toplevel
local function OtherWindow()
  local f = CreateFrame("Frame", nil, UIParent)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:Raise()
  return f
end
-- What the game does on a click: raise the toplevel window the clicked frame belongs to
local function Click(frame)
  while frame and not frame:IsToplevel() do frame = frame:GetParent() end
  if frame then frame:Raise() end
end
local function Level(f)
  return f.GetRaisedFrameLevel and f:GetRaisedFrameLevel() or f:GetFrameLevel()
end
local function InFront(a, b)
  return a:GetFrameStrata() == b:GetFrameStrata() and Level(a) > Level(b)
end

test("another window goes in front of the main one, and a click brings it back", function()
  local other = OtherWindow()
  OpenMain()
  local main = ES:GetMainFrame()
  expect_eq(main:GetFrameStrata(), "MEDIUM", "main window strata")
  expect(main:IsToplevel(), "the main window is not toplevel: the game would not reorder it on a click")
  expect(InFront(main, other), "opened, it is not in front")
  Click(other)
  expect(InFront(other, main), "the clicked window did not go in front")
  Click(main.back)
  expect(InFront(main, other), "clicking the main window did not bring it back")
  -- Opening it again while it is behind (AH button, /cj scan, the assistant)
  Click(other)
  ES:ShowMainFrame()
  expect(InFront(main, other), "opening it while open but behind did not bring it to the front")
  -- A scan ending is not the player opening it
  Click(other)
  ES:OnScanComplete(nil, false)
  expect(InFront(other, main), "the end of a scan put the open window over the other one")
  ES:HideMainFrame()
  ES:OnScanComplete(nil, false)
  expect(main:IsShown() and InFront(main, other), "the end of a scan no longer opens it in front")
end)

test("options and What's New open above the main window and can go behind others", function()
  local other = OtherWindow()
  OpenMain()
  local main = ES:GetMainFrame()
  ES:OpenOptions()
  ES:ShowWhatsNew({ ES.WHATS_NEW[1] }, true)
  for name, w in pairs({ options = ES:OptionsWindow(), ["What's New"] = ES.WhatsNewFrame() }) do
    expect(w:IsToplevel() and w:GetFrameStrata() == "MEDIUM", "%s cannot go behind other windows", name)
    expect(InFront(w, main), "%s did not open above the main window", name)
    Click(other)
    expect(InFront(other, w), "%s stayed above the clicked window", name)
  end
  ES:OpenOptions()
  expect(InFront(ES:OptionsWindow(), other), "/cj opciones with the options behind did not bring them to the front")
  ES:ShowWhatsNew({ ES.WHATS_NEW[1] }, true)
  expect(InFront(ES.WhatsNewFrame(), other), "/cj whatsnew with it behind did not bring it to the front")
  -- Confirmations stay in a strata above the windows they belong to
  ES:Confirm({ key = "noSellAllConfirm", title = "t", text = "x", onYes = function() end })
  expect_eq(CraftersJournalPostConfirm:GetFrameStrata(), "FULLSCREEN_DIALOG", "confirmation strata")
end)

test("the gear brings covered options to the front, and closes visible ones", function()
  OpenMain()
  local main = ES:GetMainFrame()
  local gear = main.optionsButton
  local function Press()
    gear:GetScript("OnEnter")(gear)
    Click(gear)
    gear:GetScript("OnClick")(gear)
  end
  Press()
  local w = ES:OptionsWindow()
  expect(w:IsShown(), "the gear did not open the options")
  Click(main)
  expect(InFront(main, w), "the test does not cover the options")
  Press()
  expect(w:IsShown() and InFront(w, main), "the gear did not bring the covered options to the front")
  -- (in front, the mouse comes back to the gear)
  gear:GetScript("OnEnter")(gear)
  Click(gear)
  gear:GetScript("OnClick")(gear)
  expect(not w:IsShown(), "the gear did not close the options")
end)

test("a click on the secure button over a row brings the window to the front", function()
  local other = OtherWindow()
  OpenPage("Tailoring")
  local page = ProfessionPage("Tailoring")
  local main = ES:GetMainFrame()
  local row = ES.UI.CreateRow(page.content)
  ES.UI.StyleRow(row, { title = "Learn", icon = 134400, useItem = 12345 })
  row:GetScript("OnEnter")(row)
  local hover = expect(ES.Waypoints.HoverButton(), "no secure button over the row")
  -- A strata above: in the window's own, raising the window would cover the button
  expect_eq(hover:GetFrameStrata(), "HIGH", "secure button strata")
  Click(other)
  hover:GetScript("OnMouseDown")(hover, "LeftButton")
  expect(InFront(main, other), "the click did not bring the window to the front")
end)

test("in combat: the window opens in front, and a protected frame is not raised", function()
  local other = OtherWindow()
  IN_COMBAT = true
  OpenMain()
  expect(InFront(ES:GetMainFrame(), other), "opened in combat, it is not in front")
  local secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
  local level = secure:GetFrameLevel()
  ES.RaiseWindow(secure)
  expect_eq(secure:GetFrameLevel(), level, "a protected frame was raised in combat")
  IN_COMBAT = false
end)

test("the farming panel and its collapsed bar are toplevel and open in front", function()
  ES.FarmUI.ShowPanel()
  local panel, mini = ES.FarmUI.Panel(), ES.FarmUI.Mini()
  local other = CreateFrame("Frame", nil, UIParent) -- (MEDIUM, like the game's own windows)
  other:SetToplevel(true)
  for _, collapsed in ipairs({ false, true }) do
    ES.FarmUI.SetCollapsed(collapsed)
    local w = collapsed and mini or panel
    expect(w:IsToplevel(), "the farming %s is not toplevel", collapsed and "bar" or "panel")
    expect_eq(w:GetFrameStrata(), "MEDIUM", "farming strata")
    other:Raise()
    ES.FarmUI.ShowPanel()
    expect(InFront(w, other), "opening the farming %s did not bring it to the front", collapsed and "bar" or "panel")
  end
end)

test("a window over part of a row: the secure button only covers what is in view", function()
  local cursorX, saved = 0, GetCursorPosition
  GetCursorPosition = function() return cursorX, 125 end
  OpenPage("Tailoring")
  local main = ES:GetMainFrame()
  local row = ES.UI.CreateRow(ProfessionPage("Tailoring").content)
  ES.UI.StyleRow(row, { title = "Learn", icon = 134400, useItem = 12345 })
  row._rect = { 100, 900, 100, 150 }
  -- Another addon's window over the row, from `l` to `r`
  local other = CreateFrame("Frame", nil, UIParent)
  other:SetFrameStrata("MEDIUM")
  other:SetToplevel(true)
  other:EnableMouse(true)
  local function Place(l, r) other._rect = { l, r, 0, 600 } end
  UIParent._effective = 1
  -- The mouse enters the row at `x`: how far the button stays from each end, or nil without it
  local function Hover(x)
    cursorX = x
    ES.Waypoints.ReleaseHover()
    row:GetScript("OnEnter")(row)
    local h = ES.Waypoints.HoverButton()
    if not (h and h:IsShown()) then return nil end
    return h._points[1][4], -h._points[2][4]
  end
  local function Expect(x, left, right, what)
    local l, r = Hover(x)
    expect_eq(l, left, what .. ": left end")
    expect_eq(r, right, what .. ": right end")
  end
  Place(500, 1000)
  Click(main)
  Expect(600, 0, 0, "a window behind")
  Click(other)
  Expect(200, 0, 400, "right part covered, mouse on the part in view")
  Expect(600, nil, nil, "mouse on the covered part")
  Place(0, 300)
  Expect(600, 200, 0, "left part covered")
  Place(400, 600)
  Expect(200, 0, 500, "middle covered, mouse on the left")
  Expect(800, 500, 0, "middle covered, mouse on the right")
  other._rect = { 0, 1000, 300, 600 }
  Expect(600, 0, 0, "a window above the row, not over it")
  Place(500, 1000)
  other:Hide()
  Expect(600, 0, 0, "a closed window")
  other:Show()
  other:SetToplevel(false)
  other:EnableMouse(false)
  Expect(600, 0, 0, "a frame the mouse goes through")
  -- What is docked outside a window in front
  other:SetToplevel(true)
  Place(950, 1000)
  local docked = CreateFrame("Frame", nil, other)
  docked:EnableMouse(true)
  docked._rect = { 700, 950, 0, 600 }
  Expect(200, 0, 200, "a panel docked to a window in front")
  other:Hide()
  -- Our own options over the middle of the row
  ES:OpenOptions()
  ES:OptionsWindow()._rect = { 300, 700, 0, 600 }
  Expect(500, nil, nil, "mouse on the options")
  Expect(150, 0, 600, "beside the options")
  UIParent._effective, GetCursorPosition = nil, saved
end)

test("a window over a row: its tooltip opens beside the part in view, at any window size", function()
  local saved = GetCursorPosition
  GetCursorPosition = function() return 600, 125 end
  OpenPage("Tailoring")
  local main = ES:GetMainFrame()
  local row = ES.UI.CreateRow(ProfessionPage("Tailoring").content)
  ES.UI.StyleRow(row, { title = "Learn", icon = 134400, useItem = 12345 })
  row.tooltip = function(r) GameTooltip:SetOwner(r, "ANCHOR_RIGHT") end
  row._rect = { 100, 900, 100, 150 }
  local other = CreateFrame("Frame", nil, UIParent)
  other:SetFrameStrata("MEDIUM")
  other:SetToplevel(true)
  other:EnableMouse(true)
  UIParent._effective, GameTooltip._effective = 1, 1
  local function Enter()
    ES.Waypoints.ReleaseHover()
    row:GetScript("OnEnter")(row)
    return ES.Waypoints.HoverButton()
  end
  -- Where the tooltip was put, if it was moved from the row's right end
  local function Tooltip(x, what)
    local p = GameTooltip._points and GameTooltip._points[1]
    if not x then expect_eq(p, nil, what .. ": the tooltip stays") return end
    expect_eq(p and p[1], "BOTTOMRIGHT", what .. ": tooltip corner")
    expect_eq(p and p[2], row, what .. ": tooltip anchor")
    expect_eq(p and p[4], x, what .. ": tooltip offset")
  end
  other._rect = { 750, 1500, 0, 600 }
  Click(main)
  Enter()
  Tooltip(nil, "a window behind")
  Click(other)
  local h = Enter()
  Tooltip(-150, "right part covered, from the row")
  GameTooltip:SetOwner(UIParent)
  h:GetScript("OnEnter")(h)
  Tooltip(-150, "right part covered, from the button")
  -- The window made 1.5 times bigger: the row is 150 to 1350 on screen
  row._effective = 1.5
  h = Enter()
  expect_eq(-h._points[2][4], 600, "resized: where the button ends")
  Tooltip(-600, "resized")
  other:Hide()
  h = Enter()
  expect_eq(-h._points[2][4], 0, "a closed window: the button")
  Tooltip(nil, "a closed window")
  UIParent._effective, GameTooltip._effective, GetCursorPosition = nil, nil, saved
end)
