-- Sentido común con datos reales (openspec release-safety-net). Las demás categorías
-- comprueban lo que se programó; esta, que el resultado tenga sentido para un jugador,
-- con los datos de verdad de Bruno (tools/tests/realdata.lua: su escaneo, sus recetas,
-- los precios de la comunidad de la app). La 0.80.0 pasaba más de 1.300 pruebas y
-- proponía 40 Minor Arcane Elixir por 18s: aquí falla.
--
-- Los umbrales van escritos aquí, fijos, y NO salen de las constantes del addon: si un
-- cambio las mueve (MAX_BATCH = 40, mínimo en %), la prueba no se mueve con él. Si un
-- umbral tiene que cambiar, es una decisión de Bruno: se cambia aquí y se dice por qué.

local SENSE = {
  MIN_LINE = 1000,           -- 10s: con los ajustes por defecto, ninguna línea del lote deja menos (Bruno 21-12: «si y si», 10s por defecto como hasta la 0.79.1; antes 50s)
  MAX_CRAFTS_AH = 10,        -- fabricaciones por línea de la AH (las que ya llevas cuentan)
  MAX_CRAFTS_COOLDOWN = 1,   -- con enfriamiento: una
  MIN_RETURN = 0.15,         -- cada línea deja al menos un 15% de lo que inviertes en ella (Bruno 25-12: «invertir 109g y un retorno de 15g, nadie va a hacer esto»; antes 4%)
  MIN_CRAFT = 1000,          -- y 10s por fabricación (Bruno 25-12; con topes de menos de 10g, 1s)
  MIN_CRAFT_SMALL = 100,
  MAX_SECONDS_AH = 15 * 60,  -- de fabricar, por línea de la AH
  MAX_SECONDS_VENDOR = 20 * 60, -- por línea de venta al vendedor
  MIN_GPH_VENDOR = 120000,   -- 12g por hora de fabricar al vendedor (nivel 60)
  -- Rutas: lo que se compra, frente a lo que gastan los pasos de media
  BUY_OVER = 1.4,            -- con el colchón (1 desviación) como mucho un 40% más...
  BUY_SLACK = 10,            -- ...y 10 unidades
  -- Lo que compra la ruta frente a lo que gastan sus pasos contado aquí aparte (una cota
  -- aproximada: no sigue los intermedios que un paso hace y otro gasta, como las Coarse
  -- Grinding Stone de Herrería, ni las varas de Encantamiento): como mucho un 25% más
  STEPS_OVER = 1.25,
}

-- Dinero en texto plano para las notas y los fallos ("12.34g")
local function G(c) return string.format("%.2fg", (c or 0) / 10000) end

-- Los ajustes de Ganar dinero, como los de un jugador que no los ha tocado (sin mínimo
-- guardado, sin cantidades elegidas por él, todas sus profesiones encendidas)
local function DefaultEarn(db, cap)
  for _, k in ipairs({ "earnMinProfit", "earnMinPct", "earnMinMode", "earnMinGold", "earnMinGPH", "earnQty", "earnProfOff" }) do
    db[k] = nil
  end
  db.earnInvestCap = cap
end

local function Name(itemID) return tostring(ES:DataItemName(itemID) or itemID) end

local function Finite(x) return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge end

-- Lo que tiene que cumplir cualquier lote de Ganar dinero. Devuelve cuántas líneas
local function CheckBatch(res, cap)
  local Earn = ES.Earn
  local invest, profit = 0, 0
  for _, i in ipairs(res.batch) do
    local name = Name(i.itemID)
    local units = (i.crafts or 0) + (i.made or 0)
    local value = Earn.LineValue(i)
    note("lote: %s ×%d · invierte %s · deja %s · %ds", name, units, G(i.invest or 0), G(value), i.seconds or 0)
    expect(not i.custom, "%s: cantidad elegida a mano en un lote por defecto", name)
    expect(Finite(i.invest) and Finite(i.profit) and Finite(value), "%s: coste o beneficio no son números normales", name)
    expect(value >= SENSE.MIN_LINE, "%s: la línea deja %s, menos de %s (con los ajustes por defecto)", name, G(value), G(SENSE.MIN_LINE))
    if i.cooldown then
      expect((i.crafts or 0) <= SENSE.MAX_CRAFTS_COOLDOWN, "%s: %d fabricaciones de una receta con enfriamiento", name, i.crafts or 0)
    else
      expect(units <= SENSE.MAX_CRAFTS_AH, "%s: %d fabricaciones en una línea (más de %d)", name, units, SENSE.MAX_CRAFTS_AH)
    end
    local perCraft = cap and cap < 100000 and SENSE.MIN_CRAFT_SMALL or SENSE.MIN_CRAFT
    expect(value >= perCraft * units - 1, "%s: %s por fabricación, menos de %s", name, G(value / math.max(1, units)), G(perCraft))
    if (i.crafts or 0) > 0 then
      expect(i.invest > 0, "%s: fabrica %d sin invertir nada", name, i.crafts)
      expect(i.sale and i.sale > 0, "%s: sin precio de venta", name)
      expect(i.profit >= i.invest * SENSE.MIN_RETURN, "%s: invierte %s para ganar %s (menos del %d%%)", name,
        G(i.invest), G(i.profit), SENSE.MIN_RETURN * 100)
      expect((i.seconds or 0) <= SENSE.MAX_SECONDS_AH, "%s: %d min de fabricar en una línea", name, math.floor((i.seconds or 0) / 60))
    end
    invest, profit = invest + (i.invest or 0), profit + (i.lotProfit or i.profit or 0)
  end
  expect_near(res.invest, invest, 1, "lo invertido del lote es la suma de sus líneas")
  expect_near(res.profit, profit, 1, "el beneficio del lote es la suma de sus líneas")
  if cap then expect(res.invest <= cap + 1, "el lote invierte %s con un tope de %s", G(res.invest), G(cap)) end
  -- La lista de la compra del lote: cada material con cantidad y precio, y en total lo invertido
  local total = 0
  for _, s in ipairs(res.shopping or {}) do
    expect(s.quantity and s.quantity > 0, "lista del lote: %s sin cantidad", Name(s.itemID))
    expect(s.source == "ah" or s.source == "vendor", "lista del lote: %s sin dónde comprarlo (%s)", Name(s.itemID), tostring(s.source))
    expect(Finite(s.unit) and s.unit > 0, "lista del lote: %s sin precio", Name(s.itemID))
    total = total + s.total
  end
  expect(math.abs(total - invest) <= invest * 0.01 + 1, "la lista de la compra del lote cuesta %s y el lote invierte %s",
    G(total), G(invest))
  -- Venta al vendedor
  for _, i in ipairs(res.vendor or {}) do
    local name = Name(i.itemID)
    note("vendedor: %s ×%d · deja %s · %ds", name, i.crafts or 0, G(i.profit or 0), i.seconds or 0)
    expect(i.crafts > 0 and i.profit >= SENSE.MIN_LINE, "%s (vendedor): deja %s", name, G(i.profit or 0))
    expect((i.seconds or 0) <= SENSE.MAX_SECONDS_VENDOR + 60, "%s (vendedor): %d min de fabricar", name, math.floor((i.seconds or 0) / 60))
    expect((i.gph or 0) >= SENSE.MIN_GPH_VENDOR, "%s (vendedor): %s por hora de fabricar", name, G(i.gph or 0))
  end
  -- «Tus recetas»: cada una con su motivo
  for _, rk in ipairs(res.ranking or {}) do
    expect(type(rk.why) == "string" and rk.why ~= "" and not rk.why:find("nan", 1, true),
      "%s: sin motivo de por qué no está en el lote", Name(rk.e.itemID))
    expect(rk.unit == nil or Finite(rk.unit), "%s: beneficio por fabricación roto", Name(rk.e.itemID))
  end
  note("%d líneas, invierte %s, deja %s; %d al vendedor; %d en «Tus recetas»", #res.batch, G(res.invest),
    G(res.profit), #(res.vendor or {}), #(res.ranking or {}))
  return #res.batch
end

-- Todas las profesiones de las que el personaje sabe recetas, a 300
local function AllKnown(db)
  local skills = {}
  for prof in pairs(db.known[REAL_CHAR] or {}) do
    if ES.Data[prof] and ES.Data[prof].skillLine and ES.Data[prof].recipes then skills[prof] = { 300, 300 } end
  end
  return skills
end

local function EarnScenario(opts)
  local db = RealData("db").CraftersJournalDB
  BootReal({ db = db, app = opts.app, skills = opts.all and AllKnown(db) or nil,
    before = function(d) DefaultEarn(d, opts.cap) end })
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  note("escaneo: %s", ES:CurrentScan().community and "de la comunidad (la app)" or "el tuyo")
  return CheckBatch(res, opts.cap), res
end

test("Ganar dinero con tus datos: Alquimia y Sastrería, precios de la app, tope de 50g", function()
  EarnScenario({ cap = 500000 })
end, { boot = false })

test("Ganar dinero con tus datos: Alquimia y Sastrería, tu escaneo, tope de 50g", function()
  EarnScenario({ app = false, cap = 500000 })
end, { boot = false })

test("Ganar dinero con tus datos: Alquimia y Sastrería, tu escaneo, sin tope", function()
  EarnScenario({ app = false })
end, { boot = false })

test("Ganar dinero con tus datos: todas tus profesiones, tu escaneo, tope de 250g", function()
  local n = EarnScenario({ app = false, all = true, cap = 2500000 })
  -- (con nueve profesiones a 300 y 250g, algo tiene que salir)
  expect(n > 0, "con todas tus profesiones a 300 y 250g de tope, el lote sale vacío")
end, { boot = false })

test("Ganar dinero con tus datos: todas tus profesiones, precios de la app, sin tope", function()
  EarnScenario({ all = true })
end, { boot = false })

-- Rutas ---------------------------------------------------------------------

-- Lo que gastan los pasos de la ruta de media, en materiales que se compran: cada paso,
-- sus fabricaciones esperadas por lo que pide cada una; lo intermedio que fabricas por el
-- camino (Bolt of Silk Cloth) se cuenta en sus materiales. Es una cota por arriba: los
-- pasos que fabrican un intermedio para subir también lo gastan después. Devuelve
-- { [itemID] = unidades } y lo que puede subir por redondear (una fabricación más por paso)
local function StepsUse(plan)
  local made = {}
  for _, c in ipairs(plan.crafted or {}) do made[c.itemID] = c.recipe end
  local use, round = {}, {}
  local function Add(item, q, per, depth)
    local r = made[item]
    if r and r.r and depth < 4 then
      local out = r.out and r.out[2] or 1
      for _, rq in ipairs(r.r) do Add(rq[1], q / out * rq[2], per / out * rq[2] + rq[2], depth + 1) end
      return
    end
    use[item] = (use[item] or 0) + q
    round[item] = (round[item] or 0) + per
  end
  for _, st in ipairs(plan.steps or {}) do
    if st.recipe and st.recipe.r then
      for _, rq in ipairs(st.recipe.r) do Add(rq[1], (st.expected or st.crafts or 0) * rq[2], rq[2], 0) end
    end
  end
  return use, round
end

local function CheckRoute(prof, from, to)
  local plan = PlanRoute(prof, from, to)
  expect(plan and plan.steps and #plan.steps > 0, "%s %d-%d: sin ruta", prof, from, to)
  note("%s %d-%d: %d pasos, llega a %s, materiales %s", prof, from, to, #plan.steps, tostring(plan.reached), G(plan.reagentCost or 0))
  expect(Finite(plan.reagentCost) and plan.reagentCost > 0, "%s: el coste de la ruta no es un número normal (%s)", prof, tostring(plan.reagentCost))
  local scan = ES:CurrentScan()
  local use, round = StepsUse(plan)
  -- Lo que compra la ruta (plan.shopping): con precio, y no más de lo que gastan los pasos
  for _, e in ipairs(plan.shopping or {}) do
    local name = Name(e.itemID)
    expect(e.quantity and e.quantity > 0, "%s: compra %s sin cantidad", prof, name)
    expect(Finite(e.unit) and e.unit > 0, "%s: compra %s sin precio (%s)", prof, name, e.source)
    local u = use[e.itemID]
    if u then
      local limit = u * SENSE.STEPS_OVER + (round[e.itemID] or 0) + SENSE.BUY_SLACK
      expect(e.quantity <= limit, "%s: la ruta compra %d %s y sus pasos gastan %.0f", prof, e.quantity, name, u)
    end
  end
  -- Sin precio: solo lo que de verdad no está en el escaneo
  for itemID in pairs(plan.missingPrice or {}) do
    if type(itemID) == "number" then
      local item = scan and scan.items and scan.items[itemID]
      expect(not (item and (item.minUnit or 0) > 0), "%s: %s sale sin precio y el escaneo lo tiene a %s", prof, Name(itemID),
        G(item and item.minUnit or 0))
    end
  end
  -- La lista de la compra (la ruta entera y el primer tramo, con el colchón): lo que llega
  -- para lo que se espera gastar, y no mucho más
  local function Compare(need, what)
    local n, over = 0, 0
    for itemID, x in pairs(need) do
      local name = Name(itemID)
      if x.expected and x.expected > 0 then
        n = n + 1
        expect(x.need >= math.floor(x.expected), "%s (%s): pide %d %s y se esperan gastar %.1f", prof, what, x.need, name, x.expected)
        local limit = x.expected * SENSE.BUY_OVER + SENSE.BUY_SLACK
        expect(x.need <= limit, "%s (%s): pide %d %s y se esperan gastar %.1f (como mucho %d)", prof, what, x.need, name, x.expected, math.floor(limit))
        local u = use[itemID]
        if u then
          expect(x.expected <= u * SENSE.STEPS_OVER + (round[itemID] or 0) + SENSE.BUY_SLACK, "%s (%s): espera gastar %.1f %s y sus pasos gastan %.0f",
            prof, what, x.expected, name, u)
        end
        over = over + (x.need - x.expected) * (scan and scan.items and scan.items[itemID] and scan.items[itemID].minUnit or 0)
      end
    end
    note("%s: %d materiales; el colchón cuesta %s", what, n, G(math.floor(over)))
    return over
  end
  local cushion = Compare(ES.Planner.RouteNeed(prof, plan, from, { keep = true }), "ruta entera")
  local phase = ES.Planner.PhaseNeed(plan, from)
  local list = {}
  for itemID, x in pairs(phase) do list[itemID] = { need = x.target, expected = x.expected } end
  Compare(list, "primer tramo")
  -- Lo que sobra al acabar (la auditoría del 20-12: desde la 0.79.0, green-risk-net hace
  -- fabricar más en verde para vender, y el jugador vende perdiendo): lo fabricado para
  -- vender (plan.resale) y lo que se compra de colchón, en oro. Presupuestos: si suben más
  -- de un 10%, falla. El umbral fijo lo pone el arreglo («Dejar de comprar materiales de
  -- más en las rutas»): al bajarlos, --update-snapshots
  local greens = 0
  for _, st in ipairs(plan.steps) do
    if st.recipe and st.recipe.t and st.to > st.recipe.t[3] then greens = greens + 1 end
  end
  note("lo fabricado para vender: %s; el colchón: %s; pasos que acaban en verde: %d", G(plan.resale), G(cushion), greens)
  return plan, cushion
end

-- Las profesiones del alquimista, como las tiene (los ajustes de su ruta son los suyos).
-- Referencia de Enchanting, 2026-12-22: el colchón pasa de 5g a 9g (materiales, de 56,90g a
-- 63,22g) porque Enchant Cloak - Superior Defense, con la que acababa la ruta, en Forever ya
-- no la vende nadie (tools/forever/scroll_drops.csv); acaba con Enchant Shield - Greater
-- Stamina, que gasta Dream Dust
for _, prof in ipairs({ "Alchemy", "Tailoring", "Blacksmithing", "Leatherworking", "Engineering", "Enchanting", "Cooking", "FirstAid" }) do
  test("ruta 1-300 de " .. prof .. " con tus precios: compra lo que gastan sus pasos y todo tiene precio", function()
    BootReal({ skills = { [prof] = { 1, 300 } } })
    local plan, cushion = CheckRoute(prof, 1, 300)
    budget("oro de lo fabricado para vender 1-300 " .. prof, math.floor((plan.resale or 0) / 10000 + 0.5), 0.10, 2)
    budget("oro del colchón 1-300 " .. prof, math.floor(cushion / 10000 + 0.5), 0.10, 2)
  end, { boot = false })
end

test("ruta de Alquimia desde tu nivel guardado con tus recetas: lo mismo", function()
  local skills = { Alchemy = { 150, 300 } }
  BootReal({ skills = skills })
  CheckRoute("Alchemy", 150, 300)
end, { boot = false })
