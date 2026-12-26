-- Tirones: lo que hace el addon en un evento frecuente no puede crecer con lo que sabe o lleva
-- el jugador (openspec earn-ranking-hangs: CurseForge 20-12, «se me cuelga el cliente 10-30 s
-- cada vez que el addon hace algo» con la 0.80.x). Se cuentan filas pintadas e instrucciones de
-- Lua, que no dependen del equipo

-- Instrucciones de Lua (en millones) que cuesta fn
local function MInstr(fn)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1000)
  local ok, err = pcall(fn)
  debug.sethook()
  if not ok then error(err, 0) end
  return n / 1000
end

-- Un personaje veterano: Sastrería, Encantamiento, Cocina y Primeros auxilios a 300 con todas
-- sus recetas sabidas (616 en «Tus recetas» con la 0.80.4)
local function Veteran()
  for _, key in ipairs({ "Tailoring", "Enchanting", "Cooking", "FirstAid" }) do
    local data = ES.Data[key]
    SKILLS[data.skillLine] = { 300, 300 }
    for id, r in pairs(data.recipes) do if not r.gone then KNOWN_SPELLS[id] = true end end
  end
  FireEvent("SKILL_LINES_CHANGED")
  RunTimers()
end

local function ShownRows(page)
  local n = 0
  for _, r in ipairs(page.rows or {}) do if r:IsShown() then n = n + 1 end end
  return n
end

-- Con la 0.79.0 la página pintaba 33-40 filas; con la 0.80.0-0.80.4, una por receta sabida
-- fuera del lote (300-600), repintadas con cada despojo, compra o fabricación
Stalls = { EARN_ROWS = 80, EARN_BAG_MINSTR = 1.5 }

test("Ganar dinero: un cambio de bolsas con muchas recetas sabidas pinta pocas filas (tirones de la 0.80)", function()
  Veteran()
  OpenMain()
  OpenPage("money")
  local page = ES.earnPage
  local m = MInstr(function()
    FireEvent("BAG_UPDATE_DELAYED")
    RunTimers()
  end)
  local rows = ShownRows(page)
  note("filas pintadas: %d; cambio de bolsas: %.2f M instrucciones", rows, m)
  expect(rows <= Stalls.EARN_ROWS, "Ganar dinero pinta %d filas en cada repintado (como mucho %d): cientos de filas son tirones en el juego", rows, Stalls.EARN_ROWS)
  expect(m <= Stalls.EARN_BAG_MINSTR, "un cambio de bolsas con Ganar dinero abierto cuesta %.2f M instrucciones (como mucho %.2f)", m, Stalls.EARN_BAG_MINSTR)
end, { state = "full" })

test("Ganar dinero: abrir la AH con muchas recetas sabidas no repinta cientos de filas", function()
  Veteran()
  OpenMain()
  OpenPage("money")
  local m = MInstr(function()
    FireEvent("AUCTION_HOUSE_SHOW")
    RunTimers()
  end)
  note("AUCTION_HOUSE_SHOW: %.2f M instrucciones, %d filas", m, ShownRows(ES.earnPage))
  expect(ShownRows(ES.earnPage) <= Stalls.EARN_ROWS, "Ganar dinero pinta %d filas al abrir la AH", ShownRows(ES.earnPage))
end, { state = "full" })

-- Lo que no cambió en la 0.80 y tiene que seguir barato: el contador de farmeo, el despojo y
-- las bolsas con la ventana en otra pestaña
test("farmeo en marcha: despojar y el reloj del panel no recalculan lo de toda la pestaña", function()
  Veteran()
  OpenMain()
  OpenPage("inventory")
  ES.Farm.Start()
  RunTimers()
  local m = MInstr(function()
    for _ = 1, 5 do
      FireEvent("LOOT_READY")
      FireEvent("CHAT_MSG_LOOT", "You receive loot: [Light Leather].")
      FireEvent("LOOT_CLOSED")
      FireEvent("BAG_UPDATE", 0)
      FireEvent("BAG_UPDATE_DELAYED")
      RunTimers()
    end
    for _ = 1, 10 do if ES.FarmUI and ES.FarmUI.RenderPanel then ES.FarmUI.RenderPanel() end end
  end)
  note("5 despojos y 10 segundos de panel: %.2f M instrucciones", m)
  expect(m <= 2, "5 despojos y 10 segundos del panel de farmeo cuestan %.2f M instrucciones (como mucho 2)", m)
end, { state = "full" })

-- (farm-scroll-stalls, Bruno 12-23: «haciendo scroll hacia abajo se va parando el juego») La lista de
-- Farmeo solo tiene los spots que se ven: al bajar, el juego no recoloca los demás. Y la rueda no mide el
-- contenido entero con cada golpe. Lo que tarda el juego en dibujar no se mide aquí: se cuentan marcos
Stalls.FARM_SPOTS, Stalls.FARM_VIEW_H, Stalls.FARM_WHEEL_MINSTR = 120, 470, 0.5
for _, mode in ipairs({ "list", "grid" }) do
  test("Farmeo (" .. mode .. "): al bajar solo existen los spots que se ven", function()
    OpenMain()
    ES.db.farmView = mode
    OpenPage("farm")
    local FarmUI = ES.FarmUI
    local spots = {}
    for i = 1, Stalls.FARM_SPOTS do
      spots[i] = { key = "1446:" .. i, mapID = 1446, activity = "mobs", perHour = 1000 * (Stalls.FARM_SPOTS - i), items = {},
        community = { mapID = 1446, activity = "mobs", sessions = 3, items = {} } }
    end
    FarmUI.Spots = function() return spots end
    local page = ES.farmPage
    local scroll = page.listScroll
    scroll.GetHeight = function() return Stalls.FARM_VIEW_H end
    local measured = 0
    scroll.UpdateScrollChildRect = function() measured = measured + 1 end
    ES:RenderFarm()
    measured = 0
    local dash = page.dash
    local list = mode == "list"
    local pool = list and dash.rows or dash.cards
    local step = list and (FarmUI.LIST_ROW_H + FarmUI.LIST_ROW_GAP) or (FarmUI.CARD_H_SPOTS + 14)
    local cols = list and 1 or 3
    local top = FarmUI.BAR_H + 8
    local most = (math.ceil(Stalls.FARM_VIEW_H / step) + 1) * cols
    -- Cada spot que toca la vista tiene su marco, relleno con él; y no hay más marcos de los que caben
    local function Check(where)
      local seen = {}
      for _, f in ipairs(pool) do
        if f:IsShown() then
          expect(not seen[f.spot], "%s: un spot repetido", where)
          seen[f.spot] = true
        end
      end
      local y = scroll:GetVerticalScroll()
      for i = 1, #spots do
        local a = top + math.floor((i - 1) / cols) * step
        if a < y + Stalls.FARM_VIEW_H and a + step - 14 > y then expect(seen[spots[i]], "%s: falta el spot %d", where, i) end
      end
      expect(#pool <= most, "%s: %d marcos (como mucho %d) para %d spots: el juego los recoloca todos al bajar", where, #pool, most, #spots)
    end
    Check("arriba")
    local wheel, worst, turns = scroll:GetScript("OnMouseWheel"), 0, 0
    local last = -1
    while scroll:GetVerticalScroll() ~= last do
      last = scroll:GetVerticalScroll()
      worst = math.max(worst, MInstr(function() wheel(scroll, -1) end))
      turns = turns + 1
      Check("bajando")
    end
    expect_eq(last, rawget(dash, "_height") - Stalls.FARM_VIEW_H, "hasta el final")
    note("%d golpes de rueda, el peor %.3f M instrucciones; %d marcos", turns, worst, #pool)
    expect_eq(measured, 0, "la rueda mide el contenido entero")
    expect(worst <= Stalls.FARM_WHEEL_MINSTR, "un golpe de rueda cuesta %.2f M instrucciones", worst)
    -- Otra vez arriba, y con menos spots la vista no se queda más abajo del final
    scroll:SetVerticalScroll(0)
    Check("de vuelta arriba")
    scroll:SetVerticalScroll(last)
    for i = #spots, 4, -1 do spots[i] = nil end
    ES:RenderFarm()
    expect_eq(scroll:GetVerticalScroll(), 0, "con 3 spots, arriba")
    Check("con 3 spots")
  end, { state = "full" })
end

-- openspec shopping-any-item: el buscador de la Lista de compra carga por tandas los nombres
-- que el juego no tiene (una AH entera, miles de objetos): nunca todos de golpe, y para al
-- dejar la casilla
Stalls.NAMES_BATCH, Stalls.NAMES_MINSTR = 50, 3
test("Lista de compra: buscar un objeto con una AH entera sin nombres no se para", function()
  local asked = 0
  C_Item = {
    IsItemDataCachedByID = function(id) return not UNCACHED[id] end,
    RequestLoadItemDataByID = function(id) asked = asked + 1 C_Timer.After(0.05, function() UNCACHED[id] = nil end) end,
  }
  local items = ES:CurrentScan().items
  for id = 500001, 508000 do
    items[id] = { minUnit = 100, quantity = 1, listings = 1, median = 100 }
    UNCACHED[id] = true
  end
  OpenPage("shopping")
  local page = ES.shoppingPage
  expect_eq(asked, 0, "objetos pedidos solo por abrir la pestaña")
  page.add:SetFocus()
  local open = MInstr(function() page.add:GetScript("OnEditFocusGained")(page.add) end)
  expect(asked <= Stalls.NAMES_BATCH, "al pulsar en la casilla pide %d objetos de golpe", asked)
  page.add:SetText("item 5079")
  local key = MInstr(page.addRefresh)
  -- Medio segundo: unas tandas
  local before = asked
  RunTimers(0.5)
  expect(asked > before and asked - before <= 6 * Stalls.NAMES_BATCH, "en 0,5 s pide %d", asked - before)
  local worst, last = 0, nil
  while asked ~= last do
    last = asked
    worst = math.max(worst, MInstr(function() RunTimers(0.1) end))
  end
  RunTimers(5)
  expect_eq(asked, 8000, "nombres pedidos")
  expect_eq(page.addResults.rows[1].itemID, 507900, "lo encuentra al llegar")
  note("pulsar: %.2f M, una letra: %.2f M, la peor tanda: %.2f M instrucciones", open, key, worst)
  expect(math.max(open, key, worst) <= Stalls.NAMES_MINSTR, "un paso cuesta %.2f M instrucciones", math.max(open, key, worst))
  -- Al dejar la casilla se para
  page.add:ClearFocus()
  ES.Shopping.DropNameIndex()
  for id = 500001, 508000 do UNCACHED[id] = true end
  page.add:SetFocus()
  page.add:GetScript("OnEditFocusGained")(page.add)
  page.add:ClearFocus()
  before = asked
  RunTimers(5)
  expect_eq(asked, before, "sigue pidiendo nombres sin la casilla")
end, { state = "scan" })
