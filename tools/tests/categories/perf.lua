-- Rendimiento con datos reales (openspec release-safety-net). Los tirones de la 0.80.x
-- (el cliente colgado 10-30 s) solo salen con muchos datos: aquí el addon arranca con
-- los SavedVariables de Bruno (4 MB: 30 escaneos de historial, escaneo de 7.500 objetos,
-- cartera, farmeos) y los datos de la app (precios de la comunidad de 340.000 subastas y
-- los farmeos de todos), tools/tests/realdata.lua.
--
-- Se mide por «fotogramas»: cada cosa que el juego hace de una vez y que congela la
-- pantalla mientras dura (un evento, un temporizador, un clic). Los cálculos largos
-- (rutas) van troceados por Jobs.lua con el reloj de verdad, como en el juego.
--   - millones de instrucciones de Lua de la fase (todas sus partes): presupuesto
--     guardado (tools/tests/snapshots/perf.json), +15% falla. No depende del equipo.
--   - el fotograma más largo, en millones de instrucciones: no puede pasar de
--     FRAME_LIMIT (fijo, abajo). Un fotograma de más de ~250 ms es un tirón que se nota.
--   - los milisegundos salen como dato (-v): dependen del equipo y de la carga.

-- Fotograma más largo permitido, en millones de instrucciones de Lua. Medido aquí (Lua 5.1
-- de lupa, parecido al del juego): 1 millón son de 6 a 30 ms según lo que haga (las
-- funciones de C, ordenar o cadenas, no cuentan instrucciones). 15 ≈ 100-400 ms: un tirón
local FRAME_LIMIT = 15
-- Y en milisegundos de verdad, con margen (las pruebas van en paralelo y el reloj se
-- llega a doblar): más de 1,5 s aquí es un cuelgue seguro en el juego
local FRAME_LIMIT_MS = 1500

local clock = PRECISE_CLOCK or os.clock
local ticks = 0          -- miles de instrucciones
local rec                -- la fase que se mide
local depth = 0

local function Where(f)
  local info = debug.getinfo(f, "S")
  return info and (info.short_src:gsub("^.*[/\\]", "") .. ":" .. info.linedefined) or "?"
end

-- Un fotograma: lo que hace `f` de una vez
local function Frame(label, f, ...)
  if depth > 0 or not rec then return f(...) end
  depth = 1
  local t0, k0 = clock(), ticks
  local res = { pcall(f, ...) }
  depth = 0
  local k, ms = ticks - k0, (clock() - t0) * 1000
  rec.n, rec.total = rec.n + 1, rec.total + k
  if k > rec.worst then rec.worst, rec.what, rec.worstMs = k, label, ms end
  if ms > rec.maxMs then rec.maxMs, rec.maxWhat = ms, label end
  if not res[1] then error(res[2], 0) end
  return unpack(res, 2)
end

local fireEvent = FireEvent
local function Install()
  -- (el reloj de verdad: Jobs.lua trocea las rutas en fotogramas de 8 ms, como en el juego)
  debugprofilestop = function() return clock() * 1000 end
  FireEvent = function(e, ...) return Frame(e, fireEvent, e, ...) end
  TIMER_PROBE = function(f) Frame(Where(f), f) end
end

-- Mide la fase `name` (fn) y la comprueba
local function Phase(name, fn)
  rec = { n = 0, total = 0, worst = 0, maxMs = 0 }
  collectgarbage("collect")
  debug.sethook(function() ticks = ticks + 1 end, "", 1000)
  local ok, err = pcall(fn)
  debug.sethook()
  local r = rec
  rec = nil
  if not ok then error(err, 0) end
  local total, worst = r.total / 1000, r.worst / 1000
  note("%s: %d fotogramas, %.1f millones de instrucciones; el más largo %.1f millones (%s, %.0f ms); el más lento %.0f ms (%s)",
    name, r.n, total, worst, tostring(r.what), r.worstMs or 0, r.maxMs, tostring(r.maxWhat))
  budget("millones de instrucciones: " .. name, math.floor(total * 10 + 0.5) / 10, 0.15, 1)
  expect(worst <= FRAME_LIMIT, "%s: un fotograma de %.1f millones de instrucciones (%s, %.0f ms aquí): el juego da un tirón",
    name, worst, tostring(r.what), r.worstMs or 0)
  expect(r.maxMs <= FRAME_LIMIT_MS, "%s: un fotograma de %.0f ms (%s): el juego se cuelga", name, r.maxMs, tostring(r.maxWhat))
  return r
end

local function Boot(skills)
  local db = RealData("db").CraftersJournalDB
  Install()
  Phase("entrar al juego", function() BootReal({ db = db, skills = skills }) end)
end

test("entrar al juego con tus datos", function()
  Boot()
end, { boot = false })

-- Abrir la ventana y cada pestaña (con su página ya pintada y lo que lance)
local function Open(key)
  Frame("abrir " .. key, function()
    if not ES:GetMainFrame() or not ES:GetMainFrame():IsShown() then ES:ShowMainFrame() end
    ES:SelectPage(key)
  end)
  RunTimers(60)
end

test("abrir la ventana con tus datos", function()
  Boot()
  Phase("abrir la ventana", function() Open("home") end)
end, { boot = false })

for _, key in ipairs({ "money", "shopping", "inventory", "invest", "favor", "calc", "patterns", "farm" }) do
  test("abrir la pestaña " .. key .. " con tus datos", function()
    Boot()
    Open("home")
    Phase("abrir la pestaña " .. key, function() Open(key) end)
  end, { boot = false })
end

-- (farm-list-view) Farmeo en modo lista: una fila por spot, sin mapas
test("abrir la pestaña farm en modo lista con tus datos", function()
  Boot()
  ES.db.farmView = "list"
  Open("home")
  Phase("abrir la pestaña farm en lista", function() Open("farm") end)
end, { boot = false })

-- La página de una profesión con su ruta hasta 300 (como al escribir el objetivo): la
-- ruta va troceada en fotogramas (Jobs.lua)
for _, prof in ipairs({ "Alchemy", "Tailoring" }) do
  test("calcular la ruta de " .. prof .. " en su página con tus datos", function()
    Boot({ [prof] = { 1, 300 } })
    Open("home")
    local page
    Phase("ruta de " .. prof .. " en su página", function()
      Open(prof)
      page = ProfessionPage(prof)
      expect(page and page.toBox, "%s: sin la página", prof)
      Frame("objetivo " .. prof, function()
        page.toBox._text = "300"
        page.toBox._scripts.OnEnterPressed(page.toBox)
      end)
      RunTimers(600)
    end)
    expect(page.plan and #page.plan.steps > 0, "%s: la página no llegó a tener ruta", prof)
  end, { boot = false })
end

test("Ganar dinero con tus datos: calcular el lote", function()
  Boot()
  ES.Earn:Clear()
  Phase("calcular Ganar dinero", function() Frame("Earn:Ideas", function() ES.Earn:Ideas() end) end)
end, { boot = false })

-- Lo que pasa a menudo mientras juegas, con la ventana abierta en Ganar dinero: cada evento
-- 10 veces, con lo que lance (temporizadores) detrás
test("eventos frecuentes con tus datos y la ventana abierta", function()
  Boot()
  Open("money")
  local events = {
    { "BAG_UPDATE_DELAYED", function(i) BAGS[2589] = i end },
    { "PLAYER_MONEY", function(i) MONEY = MONEY + 100 * i end },
    { "UNIT_SPELLCAST_SUCCEEDED", nil, "player", "Cast-1", 3275 },
    { "GET_ITEM_INFO_RECEIVED", nil, 2589, true },
    { "ZONE_CHANGED_NEW_AREA" },
    { "SKILL_LINES_CHANGED" },
    { "TRADE_SKILL_LIST_UPDATE" },
    { "UPDATE_FACTION" },
  }
  for _, ev in ipairs(events) do
    Phase("evento " .. ev[1], function()
      for i = 1, 10 do
        if ev[2] then ev[2](i) end
        FireEvent(ev[1], select(3, unpack(ev)))
        RunTimers(2)
      end
    end)
  end
end, { boot = false })

-- La Casa de Subastas con Auctionator (como la usa Bruno): abrirla con la ventana del
-- addon abierta, dejar pasar un minuto y cerrarla
test("abrir y cerrar la Casa de Subastas con tus datos y Auctionator", function()
  Boot()
  InstallAuctionator()
  Open("money")
  Phase("abrir la Casa de Subastas", function()
    FireEvent("AUCTION_HOUSE_SHOW")
    RunTimers(60)
  end)
  Phase("cerrar la Casa de Subastas", function()
    FireEvent("AUCTION_HOUSE_CLOSED")
    RunTimers(10)
  end)
end, { boot = false })

-- (earn-real-sell-price, coordinador 24-12: «medir lo nuevo con el peor caso») Libro de ventas y registro de oro al tope
-- (4 personajes, 30.000 líneas cada uno en 130 días, 5.000 movimientos con sus anuncios) sobre tus datos, con las
-- recetas de tu lote y 60 inversiones: abrir Ganar dinero, Inversiones y anunciar o cobrar seguido (cambiar de profesión no usa nada de esto)
local function FillLedgers()
  ES.Earn:Clear()
  local ids = {}
  for _, i in ipairs(ES.Earn:Ideas().ideas or {}) do ids[#ids + 1] = i.e.itemID end
  for k = #ids + 1, 60 do ids[k] = 2000 + k end
  local now = time()
  local srv = (UnitGUID("player") or "Player-1-0"):match("^(Player%-%d+%-)") or "Player-1-"
  local sales = { v = ES.Sales.VERSION, chars = {} }
  local gold = { v = ES.GoldBook.VERSION, chars = {} }
  local kinds = { "post", "post", "sale", "expire", "cancel", "buy" }
  for c = 1, 4 do
    local key = c == 1 and ES:CharKey() or ("Alter" .. c .. "-" .. srv .. string.format("%08X", c))
    local days = {}
    for n = 1, ES.Sales.MAX_CHAR_LINES do
      local t = now - math.floor((n / ES.Sales.MAX_CHAR_LINES) * 129 * 86400)
      local d = ES.Sales.Day(t)
      days[d] = days[d] or {}
      local l = days[d]
      l[#l + 1] = { t, kinds[(n % #kinds) + 1], ids[(n % #ids) + 1], 1 + n % 20, 100 + n % 900, n % 3 == 0 and 50 or 0 }
    end
    sales.chars[key] = { days = days, realmKey = ES:RealmKey() }
    local moves = {}
    for n = 1, ES.GoldBook.MAX_MOVES do
      moves[n] = { t = now - (ES.GoldBook.MAX_MOVES - n) * 600, d = -(10 + n % 90), c = "ah", g = 100000, k = "post",
        i = ids[(n % #ids) + 1], n = 1 + n % 20 }
    end
    gold.chars[key] = { days = {}, moves = moves }
  end
  ES.db.sales, ES.db.goldBook = sales, gold
  local book = ES.Invest.Book()
  for k = 1, 60 do
    book[ids[k]] = { moves = { { t = now - 20 * 86400, kind = "buy", n = 100, unit = 500 },
      { t = now - 86400, kind = "sell", n = 30, unit = 900, cut = 1000 } } }
  end
  ES.Invest.Dirty()
  return ids
end

test("libro de ventas y registro al tope: Ganar dinero, Inversiones y anunciar seguido", function()
  Boot()
  local ids = FillLedgers()
  Open("home")
  Phase("Ganar dinero con el libro al tope", function()
    ES.Earn:Clear()
    Open("money")
  end)
  Phase("abrir Inversiones con el libro al tope", function() Open("invest") end)
  -- (gold-sales-card: Tus ventas lee el libro entero)
  local world = CraftersJournalCommunity
  CraftersJournalCommunity = { v = 1, farms = {}, cards = { sales = time() + 86400 } }
  for _, c in pairs(ES.db.goldBook.chars) do c.days[ES.GoldBook.Day()] = { gold = 100000, inc = { ah = 5000 } } end
  ES.db.goldWidgets, ES.db.goldAuto = nil, nil
  Phase("abrir Mi oro con Tus ventas y el libro al tope", function() Open("gold") end)
  expect(ES.goldPage.dash.sales and ES.goldPage.dash.sales:IsShown(), "Tus ventas no está a la vista")
  ES.goldPage.goldRange = 365
  Phase("Tus ventas de un año con el libro al tope", function() Frame("un año", function() ES:RenderGold() end) end)
  Phase("volver a pintar Mi oro con Tus ventas", function() Frame("repintar", function() ES:RenderGold() end) end)
  CraftersJournalCommunity = world
  Open("money")
  Phase("anunciar y cobrar 40 seguidos con el libro al tope", function()
    for k = 1, 40 do
      Frame("anuncio " .. k, function()
        ES.Sales.Add(time(), k % 2 == 0 and "post" or "sale", ids[(k % #ids) + 1], 5, 300, 0)
        MONEY = MONEY + (k % 2 == 0 and -20 or 1500)
        fireEvent("PLAYER_MONEY")
        fireEvent("BAG_UPDATE_DELAYED")
      end)
      RunTimers(1)
    end
  end)
end, { boot = false })