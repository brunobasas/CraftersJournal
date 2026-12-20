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
