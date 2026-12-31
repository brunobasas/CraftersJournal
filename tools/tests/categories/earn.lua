-- Ganar dinero: qué fabricar hoy con tus recetas porque da beneficio

local function Finite(x) return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge end

-- Precio de un objeto en el escaneo de las pruebas (y que no se pueda fabricar más barato)
local function SetPrice(itemID, price, qty)
  local scan = ES.db.scans[ES:RealmKey()]
  qty = qty or 50
  scan.items[itemID] = { listings = 5, quantity = qty, minUnit = price, avgUnit = price, sellers = 3, topShare = 0.3,
    median = price, ladder = { price, qty } }
end

local function Ideas()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0 -- (todas las que dejan algo: la prueba es de las cuentas, no del mínimo)
  ES.Earn:Clear()
  return ES.Earn:Ideas()
end

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la pestaña se abre: " .. state, function()
    OpenPage("money")
    expect(ES:GetMainFrame().pages.money:IsShown(), "la página no se ve")
  end, { state = state })
end

test("sin profesiones ni escaneo: no propone nada", function()
  local res = Ideas()
  expect_eq(#res.batch, 0, "ideas sin escaneo")
end, { state = "empty" })

test("las cuentas de cada idea cuadran", function()
  local res = Ideas()
  expect(#res.batch > 0, "no hay ninguna idea en el lote (recetas sabidas: las primeras de 3 profesiones)")
  local invest, profit = 0, 0
  for _, idea in ipairs(res.batch) do
    local name = tostring(idea.e.recipe and idea.e.recipe.name)
    for _, k in ipairs({ "profit", "invest", "sale", "crafts" }) do
      expect_finite(idea[k], name .. ": " .. k)
    end
    expect(idea.crafts >= 0 and idea.crafts == math.floor(idea.crafts), "%s: %s fabricaciones", name, tostring(idea.crafts))
    expect(idea.invest >= 0, "%s: invierte %s", name, tostring(idea.invest))
    expect_near(idea.profit, idea.sale * idea.crafts - idea.invest, 0.5, name .. ": beneficio = venta × fabricaciones - inversión")
    invest, profit = invest + idea.invest, profit + idea.lotProfit
    expect_near(idea.lotProfit, idea.profit + (idea.made or 0) * (idea.sale - idea.e.cost), 0.5,
      name .. ": beneficio del lote = el de las que fabricas + el de las que ya tienes")
    local e = idea.e
    if idea.sellWhere == "ah" then
      expect_near(e.ahNet, e.ahPrice * (1 - e.cut), 0.01, name .. ": neto en la AH = precio - comisión (el depósito se devuelve al vender)")
      expect_near(e.cut, 0.05, 1e-9, name .. ": comisión de la AH de tu facción")
      -- (venta prudente: al precio con el que se cuenta, el de 24 h por defecto; Earn.Pricing)
      expect_near(idea.sale, idea.price * (1 - e.cut) * e.qty, 0.01, name .. ": venta por fabricación")
      expect(idea.price <= e.ahMin, "%s: se cuenta con %s, más que la más barata (%s)", name, tostring(idea.price), tostring(e.ahMin))
    end
    expect_near(e.profit, math.max(e.vendor, e.ahNet or 0) * e.qty - e.cost, 0.5, name .. ": beneficio por fabricación")
  end
  expect_near(res.invest, invest, 0.5, "inversión del lote = suma de las líneas")
  expect_near(res.profit, profit, 0.5, "beneficio del lote = suma de las líneas")
  note("%d ideas en el lote, beneficio %.0f, invierte %.0f", #res.batch, res.profit, res.invest)
end, { state = "full" })

test("una idea con precios conocidos: la cuenta hecha a mano", function()
  -- Light Armor Kit (Peletería, 2152): 1 Light Leather. Light Leather a 25c y las
  -- chatarras para fabricarla, caras (así se compra); el kit, a 1000c en la AH
  local r = ES.Data.Leatherworking.recipes[2152]
  local kit = r.out[1]
  expect_eq(#r.r, 1, "materiales del kit")
  expect_eq(r.r[1][1], 2318, "material del kit")
  expect_eq(r.r[1][2], 1, "cantidad de Light Leather")
  SetPrice(2318, 25, 500)
  SetPrice(2934, 100000, 500) -- Ruined Leather Scraps
  SetPrice(kit, 1000, 40)
  KNOWN_SPELLS[2152] = true
  local res = Ideas()
  local idea
  for _, i in ipairs(res.ideas) do if i.e.id == 2152 then idea = i end end
  expect(idea, "el kit no sale en Ganar dinero")
  local e = idea.e
  local vendor = ES:VendorSellPrice(kit)
  -- A mano: depósito = venta al vendedor × 5% × horas / 2 (la fórmula de Classic), con
  -- las horas a las que anuncia el lote (2 h por defecto: ver la prueba del depósito);
  -- neto = precio de venta × 95% (el depósito no se resta: se devuelve al vender, Bruno 21-12);
  expect_near(e.deposit, vendor * 0.05 * 24 / 2, 0.01, "depósito de 24 h (anunciar y esperar, el modo por defecto)")
  expect_eq(e.cost, 25, "coste: una Light Leather")
  expect_eq(e.ahMin, 1000, "precio más bajo en la AH")
  note("precio de venta %s, depósito %s (venta al vendedor %s), neto %s, beneficio %s",
    tostring(e.ahPrice), tostring(e.deposit), tostring(vendor), tostring(e.ahNet), tostring(e.profit))
  expect(e.ahPrice <= 1000 and e.ahPrice >= 990, "precio de venta %s: el más bajo de la AH o justo por debajo", tostring(e.ahPrice))
  expect_near(e.ahNet, e.ahPrice * 0.95, 0.01, "neto (sin restar el depósito)")
  expect_near(e.profit, e.ahNet - 25, 0.01, "beneficio por fabricación")
  expect_eq(idea.sellWhere, "ah", "se vende en la AH")
  -- Sin historial ni TSM: se cuenta con el mínimo de ahora (igualando, sin rebajar 1 cobre), avisando de pocos datos
  expect_eq(idea.price, 1000, "precio con el que se cuenta")
  expect_eq(idea.priceSource, "none", "de dónde sale el precio")
  expect_near(idea.sale, 1000 * 0.95, 0.01, "venta prudente por fabricación")
end, { state = "full" })

-- Bruno 21-12: Ganar dinero es fabricar desde cero y vender. Lo que llevas en las bolsas no
-- cuenta: con 12 Mana Potion para la raid salía «Ya tienes 12× Mana Potion, anúncialas». Con
-- kits en las bolsas, el lote propone lo mismo que sin ellos y no sale ninguna fila «Ya tienes»
-- (antes, «al fabricar, el beneficio de la fila no baja», con lo que llevabas como hecho)
test("lote desde cero: lo que llevas en las bolsas no cuenta (Bruno 21-12)", function()
  SetPrice(2318, 25, 500)
  SetPrice(2934, 100000, 500) -- Ruined Leather Scraps (caras: la piel se compra)
  local kit = ES.Data.Leatherworking.recipes[2152].out[1]
  SetPrice(kit, 1000, 40)
  KNOWN_SPELLS[2152] = true
  local function Find()
    for _, i in ipairs(Ideas().batch) do if i.e.id == 2152 then return i end end
  end
  BAGS[kit] = nil
  local before = Find()
  expect(before and before.crafts > 2, "el kit no sale en el lote con más de 2: la prueba no prueba nada")
  if not before then return end
  -- Con más kits en las bolsas de los que pide el lote
  BAGS[kit] = before.crafts + 5
  local after = expect(Find(), "con kits en las bolsas el kit sale del lote")
  if after then
    expect_eq(after.made, 0, "lo que llevas cuenta como hecho")
    expect_eq(after.crafts, before.crafts, "lo que llevas quita fabricaciones")
    expect_near(after.lotProfit, before.lotProfit, 0.5, "beneficio del lote")
  end
  OpenPage("money")
  ES:RenderEarn()
  local ya = ES.L["Ya tienes %d× %s"]:match("^[^%%]+")
  for _, r in ipairs(ES.earnPage.rows or {}) do
    if r:IsShown() and r.title then
      expect(not tostring(r.title:GetText()):find(ya, 1, true), "sale una fila de lo que ya llevas: %s", tostring(r.title:GetText()))
    end
  end
  BAGS[kit] = nil
end, { state = "full" })

-- (earn-worth-crafting) El mínimo en oro es lo que deja cada fabricación, no la línea entera (Bruno
-- 25-12: 111 fabricaciones para ganar 15g). El Light Armor Kit con Light Leather a 10s y el kit a
-- 11s50: sale con un mínimo por debajo de lo que deja cada uno y no por encima
test("mínimo en oro por fabricación: la línea sale si cada una deja eso, no si lo dejan todas juntas", function()
  SetPrice(2318, 1000, 500)
  SetPrice(2934, 100000, 500) -- Ruined Leather Scraps (caras: la piel se compra)
  local kit = ES.Data.Leatherworking.recipes[2152].out[1]
  SetPrice(kit, 1150, 40)
  KNOWN_SPELLS[2152] = true
  local function Find(list)
    for _, i in ipairs(list) do if i.e.id == 2152 then return i end end
  end
  ES.db.earnMinProfit, ES.db.earnMinPct = 0, 0
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  local idea = Find(res.ideas)
  expect(idea, "sin mínimo no sale el kit: la prueba no prueba nada")
  if not idea then return end
  expect_eq(res.minText, "", "sin mínimo, sin texto")
  expect((idea.crafts or 0) > 1, "con una sola fabricación la prueba no prueba nada")
  local value = ES.Earn.LineValue(idea) / math.max(1, (idea.crafts or 0) + (idea.made or 0))
  note("cada kit deja %.0f, en %d fabricaciones", value, idea.crafts or 0)
  ES.db.earnMinProfit = math.floor(value)
  ES.Earn:Clear()
  res = ES.Earn:Ideas()
  expect(Find(res.batch), "con un mínimo de %d el kit, que deja %.0f, no sale en el lote", ES.db.earnMinProfit, value)
  expect_eq(res.minText, ES.Money(ES.db.earnMinProfit), "el mínimo como texto")
  ES.db.earnMinProfit = math.floor(value) + 1
  ES.Earn:Clear()
  res = ES.Earn:Ideas()
  expect(not Find(res.ideas), "con un mínimo de %d sale el kit, que deja %.0f", ES.db.earnMinProfit, value)
  for _, list in ipairs({ res.batch, res.vendor }) do
    for _, i in ipairs(list) do
      expect(i.custom or ES.Earn.MeetsMin(i), "%s deja menos que el mínimo", tostring(i.e.recipe.name))
    end
  end
  -- El retorno mínimo: por debajo de lo que deja sobre lo que cuesta, sale; por encima, no
  local pct = math.floor(value / (idea.lotInvest / ((idea.crafts or 0) + (idea.made or 0))) * 100)
  expect(pct >= 1, "el kit no llega al 1%%: la prueba no prueba nada")
  ES.db.earnMinProfit, ES.db.earnMinPct = 0, pct
  ES.Earn:Clear()
  res = ES.Earn:Ideas()
  expect(Find(res.batch), "deja un %d%% y con ese retorno mínimo no sale", pct)
  expect_eq(res.minText, pct .. "%", "el retorno mínimo como texto")
  ES.db.earnMinPct = pct + 1
  ES.Earn:Clear()
  expect(not Find(ES.Earn:Ideas().ideas), "deja un %d%% y sale con un retorno mínimo del %d%%", pct, pct + 1)
  ES.db.earnMinProfit, ES.db.earnMinPct = nil, nil
  ES.Earn:Clear()
end, { state = "full" })

-- Bruno 16-12: un solo control en la cabecera, junto a «Invertir como mucho»; 20-12: en oro
-- (10s por defecto desde el 21-12, como hasta la 0.79.1)
-- 25-12: vuelve el del retorno, al lado (earn-worth-crafting)
test("los dos mínimos en la cabecera: oro por fabricación (10s) y retorno (15%), cada uno con su deslizador", function()
  OpenPage("money")
  local page = ES.earnPage
  local saved = ES.db.earnMinProfit
  ES.db.earnMinProfit, ES.db.earnMinPct = nil, nil
  ES.Earn:Clear()
  ES:RenderEarn()
  expect_eq(ES.Earn.MinLineProfit(), 1000, "por defecto, 10s")
  expect_eq(ES.Earn.MinReturn(), 15, "por defecto, 15%")
  expect(page.returnBox and page.returnBox:IsShown() and page.returnSlider, "no está el deslizador del retorno")
  expect_eq(page.returnBox.title:GetText(), ES.L["Retorno mínimo"], "rótulo del retorno")
  expect_eq(page.returnBox.value:GetText(), "15%", "no enseña el 15% por defecto")
  expect(page.minBox and page.minBox:IsShown() and page.minSlider, "no está el deslizador en la cabecera")
  expect(page.minMode == nil, "sigue el botón g / %")
  expect_eq(page.minBox.title:GetText(), ES.L["Beneficio mínimo por fabricación"], "rótulo")
  expect_eq(page.minBox.value:GetText(), ES.Money(1000), "no enseña los 10s por defecto")
  for _, o in ipairs(ES.OPTIONS) do expect(o.key ~= "earnMinPct" and o.key ~= "earnMinProfit", "el mínimo sigue también en Opciones") end
  -- En dos pisos (Bruno 16-12: «no cabe todo»): el deslizador debajo del tope, y la línea
  -- de estado debajo de las cifras, sin llegar a la columna de la derecha
  local cap = page.budgetCap
  local function Anchor(f, point)
    for _, q in ipairs(f._points or {}) do if q[1] == point then return q end end
  end
  local m = Anchor(page.minBox, "TOPLEFT")
  expect(m and m[2] == cap and m[3] == "BOTTOMLEFT", "el deslizador no va debajo de «Invertir como mucho»")
  local st = Anchor(page.status, "TOPLEFT")
  expect(st and st[2] == page.stats.invest and st[3] == "BOTTOMLEFT", "la línea de estado no va debajo de las cifras")
  local r = Anchor(page.status, "RIGHT")
  expect(r and r[2] == cap and r[3] == "LEFT", "la línea de estado puede pisar los ajustes de la derecha")
  local chips = 0
  for _, b in ipairs(cap.quick.buttons) do chips = chips + (b._width or 0) end
  expect(6 + (page.budgetBox._width or 0) + 6 + 13 + 10 + chips + 2 <= (cap._width or 0), "los botones no caben en la columna de la derecha (%s)", tostring(cap._width))
  -- (los dos caben uno al lado del otro en la columna)
  local ret = Anchor(page.returnBox, "TOPLEFT")
  expect(ret and ret[2] == cap and ret[4] >= (page.minBox._width or 0), "los dos deslizadores se pisan")
  expect(ret and ret[4] + (page.returnBox._width or 0) <= (cap._width or 0), "el del retorno se sale de la columna")
  -- El retorno, a 30%
  local r30
  for i, v in ipairs(ES.Earn.MIN_RETURN_STEPS) do if v == 30 then r30 = i end end
  page.returnSlider._scripts.OnValueChanged(page.returnSlider, r30)
  expect_eq(page.returnBox.value:GetText(), "30%", "al moverlo no cambia el valor")
  RunTimers(1)
  expect_eq(ES.Earn.MinReturn(), 30, "el deslizador del retorno no cuenta")
  page.returnSlider._scripts.OnValueChanged(page.returnSlider, 1)
  RunTimers(1)
  expect_eq(ES.Earn.MinReturn(), 0, "el primer escalón no es sin mínimo")
  ES.db.earnMinPct = nil
  -- Moverlo a 5g
  local steps, i5 = ES.Earn.MIN_LINE_STEPS
  for i, v in ipairs(steps) do if v == 50000 then i5 = i end end
  page.minSlider._scripts.OnValueChanged(page.minSlider, i5)
  expect_eq(page.minBox.value:GetText(), ES.Money(50000), "al moverlo no cambia el valor")
  RunTimers(1)
  expect_eq(ES.Earn.MinLineProfit(), 50000, "el deslizador no cuenta")
  -- De 0 a 10g, con 1s para los topes pequeños; el 0 se lee «Sin mínimo»
  expect_eq(steps[1], 0, "no empieza en 0")
  expect_eq(steps[2], 100, "sin escalón de 1s")
  expect_eq(steps[#steps], 100000, "no llega a 10g")
  -- La rueda: un escalón
  page.minSlider._scripts.OnMouseWheel(page.minSlider, -1)
  page.minSlider._scripts.OnValueChanged(page.minSlider, page.minSlider:GetValue()) -- (el juego lo avisa solo)
  RunTimers(1)
  expect_eq(ES.Earn.MinLineProfit(), steps[i5 - 1], "la rueda no baja un escalón")
  page.minSlider._scripts.OnValueChanged(page.minSlider, 1)
  RunTimers(1)
  expect_eq(ES.Earn.MinLineProfit(), 0, "el primer escalón no es sin mínimo")
  expect_eq(page.minBox.value:GetText(), ES.L["Sin mínimo"], "el 0 no se lee «Sin mínimo»")
  -- Con el lote empezado no sale (como la caja del tope)
  ES.Earn.StartBatch()
  ES:RenderEarn()
  expect(not page.minBox:IsShown() and not page.returnBox:IsShown(), "con el lote empezado siguen los deslizadores")
  ES.Earn.StopBatch()
  ES.db.earnMinProfit = saved
  ES.Earn:Clear()
end, { state = "full" })

-- Spec recipe-requirements: «Recetas que podrías aprender» no propone las de una
-- especialización que no tienes (Frostsaber Boots pide Tribal Leatherworking)
test("recetas para aprender: solo las de tu especialización", function()
  local r = ES.Data.Leatherworking.recipes[19066] -- Frostsaber Boots
  expect(r and r.scroll and r.spec == "Tribal", "Frostsaber Boots no es un pergamino de Tribal: la prueba no prueba nada")
  SKILLS[ES.Data.Leatherworking.skillLine] = { 260, 300 }
  for _, m in ipairs(r.r) do SetPrice(m[1], 1, 5000) end -- materiales baratos
  SetPrice(r.scroll, 100, 1)                              -- el patrón, en la AH
  SetPrice(r.out[1], 500000, 40)                          -- lo fabricado, caro
  local function Offered()
    for _, idea in ipairs(Ideas().learnable) do
      if idea.e.id == 19066 then return true end
    end
    return false
  end
  expect(not Offered(), "sin Tribal Leatherworking propone aprender Frostsaber Boots")
  KNOWN_SPELLS[10660] = true
  expect(Offered(), "con Tribal Leatherworking no propone aprender Frostsaber Boots (la prueba no prueba nada)")
end, { state = "full" })

-- CurseForge: proponía aprender Mooncloth Shoulders por una sola subasta a 350g: con
-- una o dos subastas no se sabe si ese es el precio ni si hay mercado
test("recetas para aprender: con muy pocas subastas de lo fabricado no se proponen", function()
  local r = ES.Data.Leatherworking.recipes[19066] -- Frostsaber Boots
  SKILLS[ES.Data.Leatherworking.skillLine] = { 260, 300 }
  KNOWN_SPELLS[10660] = true
  for _, m in ipairs(r.r) do SetPrice(m[1], 1, 5000) end
  SetPrice(r.scroll, 100, 1)
  SetPrice(r.out[1], 500000, 40)
  local function Find()
    for _, idea in ipairs(Ideas().learnable) do
      if idea.e.id == 19066 then return idea end
    end
  end
  local items = ES.db.scans[ES:RealmKey()].items
  items[r.out[1]].listings = ES.Earn.LEARN_MIN_LISTINGS
  expect(Find(), "con %d subastas no propone aprender Frostsaber Boots (la prueba no prueba nada)", ES.Earn.LEARN_MIN_LISTINGS)
  -- Una sola subasta (una unidad), cara
  items[r.out[1]].listings, items[r.out[1]].quantity = 1, 1
  items[r.out[1]].ladder = { 500000, 1 }
  expect(not Find(), "con una sola subasta propone aprender Frostsaber Boots")
  -- La fila dice cuántos hay a la venta
  items[r.out[1]].listings, items[r.out[1]].quantity = 5, 40
  items[r.out[1]].ladder = { 500000, 40 }
  ES.Earn:Clear()
  OpenPage("money")
  local found
  for _, row in ipairs(ES.earnPage.rows or {}) do
    if row:IsShown() and row.item == r.out[1] then found = row end
  end
  expect(found, "no sale la fila de Frostsaber Boots en «Recetas que podrías aprender»")
  local sub = tostring(found.sub:GetText())
  local want = string.format(ES.L["AH %s/u (%d a la venta) · %s"], "", 40, ""):match("%((.-)%)")
  expect(sub:find(want, 1, true), "la fila no dice cuántos hay a la venta: %s", sub)
end, { state = "full" })

-- Spec recipe-requirements: con el icono de misión de la profesión desactivado, no se
-- propone aprender una receta que su instructor solo enseña tras una misión que no has
-- hecho (Discolored Healing Potion: Odd Child / Apothecary Renferrel)
test("recetas para aprender: sin la misión y con el icono desactivado, no salen las Discolored", function()
  local LESSER = 1244645
  local r = ES.Data.Alchemy.recipes[LESSER]
  expect(r and r.unlock, "Lesser Discolored Healing Potion no pide misión: la prueba no prueba nada")
  FACTION = "Alliance"
  SKILLS[ES.Data.Alchemy.skillLine] = { 100, 150 }
  for _, m in ipairs(r.r) do SetPrice(m[1], 1, 5000) end -- materiales baratos
  SetPrice(r.out[1], 500000, 40)                          -- lo fabricado, caro
  local function Offered()
    for _, idea in ipairs(Ideas().learnable) do
      if idea.e.id == LESSER then return true end
    end
    return false
  end
  expect(Offered(), "con el icono de misión activado no propone aprender Lesser Discolored (la prueba no prueba nada)")
  ES.db.prof = ES.db.prof or {}
  ES.db.prof.Alchemy = ES.db.prof.Alchemy or {}
  ES.db.prof.Alchemy.useQuests = false
  expect(not Offered(), "con el icono desactivado y sin la misión, propone aprender Lesser Discolored")
  QUESTS_DONE[92110] = true
  expect(Offered(), "con la misión hecha no propone aprender Lesser Discolored")
end, { state = "full" })

test("quitar una receta de Ganar dinero y recuperarla", function()
  local res = Ideas()
  local first = expect(res.batch[1], "sin ideas")
  local id = first.e.id
  ES.Earn.SetHidden(id, true)
  res = Ideas()
  for _, i in ipairs(res.ideas) do expect(i.e.id ~= id, "la receta quitada sigue en las ideas") end
  expect(res.removed >= 1, "no cuenta la quitada")
  ES.Earn.SetHidden(id, false)
  res = Ideas()
  local back = false
  for _, i in ipairs(res.ideas) do if i.e.id == id then back = true end end
  expect(back, "la receta no vuelve")
end, { state = "full" })

-- Materiales que llevas y no usas: qué objetos salen (por número)
local function LeftoverIDs()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  local set = {}
  for _, it in ipairs((ES.Earn:Leftovers())) do set[it.itemID] = true end
  return set
end

-- Discord: a un cazador le proponía vender sus 2116 Razor Arrow (las pide Explosive
-- Arrow de Ingeniería, que no sabe). La munición no se propone vender
test("materiales que no usas: la munición no se propone vender", function()
  local ARROW, POWDER = 3030, 10505 -- Razor Arrow; Solid Blasting Powder (de Ingeniería, no es munición)
  expect(ES.History:IsTracked(ARROW), "Razor Arrow ya no la pide ninguna receta: la prueba no prueba nada")
  ITEM_INFO[ARROW] = { name = "Razor Arrow", sell = 1, equipLoc = "INVTYPE_AMMO", classID = 6 }
  BAGS[ARROW], BAGS[POWDER] = 2116, 20
  local left = LeftoverIDs()
  expect(left[POWDER], "Solid Blasting Powder no sale: la prueba no prueba nada")
  expect(not left[ARROW], "propone vender las flechas")
end, { state = "full" })

-- Los materiales para vender (que no se invierten) también piden el mínimo en oro: sin él
-- salían hasta los de unos cobres
test("materiales que no usas: el mínimo en oro", function()
  local POWDER = 10505 -- Solid Blasting Powder
  BAGS[POWDER] = 20
  local function Has()
    for _, it in ipairs((ES.Earn:Leftovers())) do if it.itemID == POWDER then return it end end
  end
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  local it = Has()
  expect(it, "Solid Blasting Powder no sale con un mínimo de 1c: la prueba no prueba nada")
  if not it then return end
  ES.db.earnMinProfit = math.floor(it.value) + 1
  expect(not Has(), "sale aunque valga %.0f y el mínimo sea %d", it.value, ES.db.earnMinProfit)
end, { state = "full" })

test("materiales que no usas: quitar uno con la X y recuperarlo con la fila del final", function()
  local POWDER = 10505
  BAGS[POWDER] = 20
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  OpenPage("money")
  -- Las filas pintadas (las que se ven)
  local function Find(pred)
    ES:RenderEarn()
    for _, row in ipairs(ES.earnPage.rows or {}) do
      if row:IsShown() and pred(row) then return row end
    end
  end
  local row = Find(function(r) return r.item == POWDER end)
  expect(row, "Solid Blasting Powder no sale en la página: la prueba no prueba nada")
  if not row then return end
  expect(row.onSkip and row.skip:IsShown(), "la fila de Solid Blasting Powder no tiene X")
  if not row.onSkip then return end
  row.onSkip()
  expect(ES.Earn.IsItemHidden(POWDER), "la X no lo quita")
  expect(not LeftoverIDs()[POWDER], "sigue en los materiales para vender")
  expect(not Find(function(r) return r.item == POWDER end), "sigue en la página")
  local want = string.format(ES.L["Materiales quitados de Ganar dinero: %d"], 1)
  local restore = Find(function(r) return r.title:GetText() == want end)
  expect(restore and restore.onClick, "no sale la fila para recuperarlos")
  if not restore then return end
  restore.onClick()
  expect(not ES.Earn.IsItemHidden(POWDER), "la fila del final no lo recupera")
  expect(LeftoverIDs()[POWDER], "no vuelve a los materiales para vender")
end, { state = "full" })

test("cambiar la cantidad de una línea con los botones", function()
  local res = Ideas()
  local idea
  for _, i in ipairs(res.batch) do if i.sellWhere == "ah" and not i.cooldown then idea = i break end end
  expect(idea, "sin ideas de AH en el lote")
  local before = idea.crafts
  ES.Earn.StepQuantity(idea, 5)
  res = Ideas()
  local after
  for _, i in ipairs(res.ideas) do if i.e.id == idea.e.id then after = i end end
  expect(after and after.custom, "la cantidad elegida no se guarda")
  expect_eq(after.crafts, before + 5, "fabricaciones tras +5")
  -- y la página se pinta con ella
  OpenPage("money")
end, { state = "full" })

-- Enfriamiento con el PC reiniciado después de transmutar: GetSpellCooldown da el inicio
-- desbordado (2^32 ms más tarde). Salía "Listo en 1195 h" con 59 min de verdad (Arcanite Bar)
test("enfriamiento empezado antes de arrancar el PC: las horas de verdad", function()
  local ARCANITE, WRAP = 17187, 2 ^ 32 / 1000
  local left = 59 * 60
  -- (transmutación: 1 día; empezó hace 23 h y 1 min, contado desde antes del arranque)
  GetSpellCooldown = function(id)
    if id == ARCANITE then return NOW - (86400 - left) + WRAP, 86400, 1 end
    return 0, 0, 1
  end
  expect_near(ES.Earn.CooldownLeft(ARCANITE), left, 1, "segundos que faltan")
  expect_near(ES.charData.cdReady[ARCANITE] - time(), left, 1, "lo guardado")
  -- Sin desbordar, igual
  GetSpellCooldown = function() return NOW - (86400 - left), 86400, 1 end
  expect_near(ES.Earn.CooldownLeft(ARCANITE), left, 1, "segundos que faltan (sin desbordar)")
  -- Lo guardado antes del arreglo (1193 h de más) no se fía: no se sabe
  GetSpellCooldown = function() return 0, 0, 1 end
  ES.charData.cdReady[ARCANITE] = time() + WRAP + left
  expect_eq(ES.Earn.CooldownLeft(ARCANITE), nil, "lo guardado con 1193 h de más")
  expect_eq(ES.charData.cdReady[ARCANITE], nil, "se borra lo guardado mal")
end, { state = "full" })

-- Recetas que comparten enfriamiento (Planner.CooldownGroup): Arcanite Bar y Legionite
-- Bar salían las dos en el lote de hoy y solo se puede hacer una (Discord). Va la que
-- más deja, aunque salga después; la otra, ni en el lote ni en "Más opciones"
local ARCANITE, LEGIONITE = 17187, 1317279
local function TwoTransmutes(arcanitePrice, legionitePrice)
  local A = ES.Data.Alchemy.recipes
  SKILLS[ES.Data.Alchemy.skillLine] = { 300, 300 }
  KNOWN_SPELLS[ARCANITE], KNOWN_SPELLS[LEGIONITE] = true, true
  for _, id in ipairs({ ARCANITE, LEGIONITE }) do
    for _, m in ipairs(A[id].r) do SetPrice(m[1], 100, 500) end
  end
  SetPrice(A[ARCANITE].out[1], arcanitePrice, 40)
  SetPrice(A[LEGIONITE].out[1], legionitePrice, 40)
  ES.Earn.ResetCooldownRecipes()
  local res = Ideas()
  local found = {}
  for _, i in ipairs(res.ideas) do found[i.e.id] = i end
  return res, found
end

for _, case in ipairs({ { "Legionite deja más", 20000, 30000, LEGIONITE, ARCANITE },
                        { "Arcanite deja más", 30000, 20000, ARCANITE, LEGIONITE } }) do
  test("enfriamiento compartido: al lote solo la que más deja (" .. case[1] .. ")", function()
    local res, found = TwoTransmutes(case[2], case[3])
    local best, other = found[case[4]], found[case[5]]
    expect(best and other, "las dos transmutaciones no salen en Ganar dinero: la prueba no prueba nada")
    if not (best and other) then return end
    expect(best.cooldown and other.cooldown, "no se ven como recetas con enfriamiento")
    expect(best.profit > other.profit, "la elegida deja %s y la otra %s", tostring(best.profit), tostring(other.profit))
    expect(best.inBatch, "la que más deja no está en el lote")
    expect(not other.inBatch, "las dos en el lote de hoy: comparten enfriamiento")
    expect(other.sharedWith == best, "la que no entra no dice con cuál comparte")
    -- La sección Enfriamientos lo dice, y "Más opciones" no la ofrece
    local cd
    for _, c in ipairs(ES.Earn:Cooldowns()) do if c.id == case[5] then cd = c end end
    expect(cd and cd.sharedWith == best.e.itemID, "Enfriamientos no dice con cuál comparte")
    OpenPage("money")
    local want = ES.L["Comparte enfriamiento con %s, que deja más"]:match("^(.-)%%s")
    expect(AllText():find(want, 1, true), "la página no dice que comparte enfriamiento")
  end, { state = "full" })
end

-- Bruno 22-12: Arcanite «+10g 73s, en el lote» y Legionite «+14g 19s, comparte enfriamiento
-- con Arcanite, que deja más». Se elegía con el precio de 24 h y se enseñaba el de ahora
test("enfriamiento compartido: la cifra de cada fila es con la que se elige", function()
  local legionite = ES.Data.Alchemy.recipes[LEGIONITE].out[1]
  local M = ES.Market
  local savedRef = M.ReferencePrice
  -- (Legionite, hoy a 2g 80s y lo habitual 1g 90s, sin llegar a inflado; Arcanite, a 2g)
  M.ReferencePrice = function(self, itemID)
    if itemID == legionite then return 19000, 3, 0 end
    return savedRef(self, itemID)
  end
  local ok, err = pcall(function()
    local _, found = TwoTransmutes(20000, 28000)
    local best, other = found[ARCANITE], found[LEGIONITE]
    expect(best and other, "las dos transmutaciones no salen en Ganar dinero: la prueba no prueba nada")
    if not (best and other) then return end
    expect(other.e.profit > best.e.profit, "al precio de ahora Legionite no deja más: la prueba no prueba nada")
    expect(other.sharedWith == best, "no se elige Arcanite, la que más deja al precio de 24 h")
    local cd = {}
    for _, c in ipairs(ES.Earn:Cooldowns()) do cd[c.id] = c end
    expect(cd[ARCANITE].profit > cd[LEGIONITE].profit, "elige Arcanite (%s) y enseña más en Legionite (%s)",
      tostring(cd[ARCANITE].profit), tostring(cd[LEGIONITE].profit))
    expect_near(cd[ARCANITE].profit, best.profit, 0.01, "la cifra de Arcanite no es la del lote")
  end)
  M.ReferencePrice = savedRef
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

test("enfriamiento compartido: fabricar una pone en marcha el de la otra", function()
  TwoTransmutes(30000, 20000)
  GetSpellCooldown = function() return 0, 0, 1 end
  expect_eq(ES.Earn.CooldownLeft(LEGIONITE), nil, "antes de fabricar no se sabe")
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", ARCANITE)
  local left = ES.Earn.CooldownLeft(LEGIONITE)
  expect(left and left > 0, "Legionite sigue lista después de transmutar Arcanite")
  local res = Ideas()
  for _, i in ipairs(res.batch) do
    expect(i.e.id ~= ARCANITE and i.e.id ~= LEGIONITE, "%s en el lote recién transmutada", tostring(i.e.recipe.name))
  end
end, { state = "full" })

---------------------------------------------------------------------------
-- Con la ventana cerrada un rato se sueltan las cachés (lighter-memory, UI.lua)
---------------------------------------------------------------------------
local function KB()
  collectgarbage("collect")
  collectgarbage("collect")
  return collectgarbage("count")
end

-- Las ideas de Ganar dinero en texto (para comparar dos cálculos)
local function Digest(res)
  local t = {}
  for _, list in ipairs({ res.batch or {}, res.vendor or {} }) do
    for _, idea in ipairs(list) do
      t[#t + 1] = string.format("%s:%s:%s:%.4f:%.4f:%.4f", tostring(idea.profKey), tostring(idea.e.id), tostring(idea.crafts),
        idea.profit or 0, idea.invest or 0, idea.sale or 0)
    end
  end
  return table.concat(t, "\n"), #t
end

local function OpenMoney()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0 -- (todas las que dejan algo)
  OpenPage("money")
  return ES.Earn:Ideas()
end

test("ventana cerrada un minuto: se sueltan las cachés de Ganar dinero", function()
  OpenMoney()
  -- Lo que ocupa la caché de Ganar dinero
  local with = KB()
  ES.Earn:Clear()
  local cache = with - KB()
  OpenMoney()
  ES:HideMainFrame()
  RunTimers(ES.IDLE_RELEASE - 5)
  local closed = KB()
  RunTimers(10)
  local freed = closed - KB()
  note("caché de Ganar dinero %.0f KB; liberado al minuto %.0f KB", cache, freed)
  expect(cache > 50, "la caché de Ganar dinero ocupa %.0f KB: la prueba no comprueba nada", cache)
  expect(freed >= cache * 0.9, "al minuto se liberan %.0f KB y la caché ocupaba %.0f KB", freed, cache)
end, { state = "full" })

test("ventana cerrada y abierta otra vez antes del minuto: Ganar dinero no se recalcula", function()
  local res = OpenMoney()
  ES:HideMainFrame()
  RunTimers(30)
  OpenMain()
  RunTimers(ES.IDLE_RELEASE)
  expect(ES.Earn:Ideas() == res, "Ganar dinero se recalculó al volver a abrir antes del minuto")
  -- Abrir y cerrar otra vez: cuenta el último cierre
  ES:HideMainFrame()
  RunTimers(30)
  expect(ES.Earn:Ideas() == res, "se soltó antes del minuto desde el último cierre")
  RunTimers(ES.IDLE_RELEASE)
  expect(ES.Earn:Ideas() ~= res, "no se soltó al minuto del último cierre")
end, { state = "full" })

test("ventana cerrada un minuto: la ruta empezada no se recalcula", function()
  local _, plan = StartRoute("Tailoring", 1, 75)
  local calls = 0
  local Plan = ES.Planner.Plan
  ES.Planner.Plan = function(...) calls = calls + 1 return Plan(...) end
  ES:HideMainFrame()
  local ok, err = pcall(RunTimers, ES.IDLE_RELEASE + 5)
  ES.Planner.Plan = Plan
  if not ok then error(err, 0) end
  expect(ES:LockedPlan("Tailoring") == plan, "la ruta fijada cambió al soltar las cachés")
  expect_eq(calls, 0, "rutas calculadas con la ventana cerrada")
end, { state = "full" })

test("soltadas las cachés, Ganar dinero da lo mismo al volver", function()
  local before, n = Digest(OpenMoney())
  ES:HideMainFrame()
  RunTimers(ES.IDLE_RELEASE + 5)
  local t = os.clock()
  local after = Digest(OpenMoney())
  note("%d líneas; recalcular al volver a abrir: %.0f ms (en el Lua de las pruebas)", n, (os.clock() - t) * 1000)
  expect(n > 0, "sin ideas: la prueba no comprueba nada")
  expect_eq(after, before, "ideas, cantidades y beneficios")
end, { state = "full" })

test("soltadas las cachés, la ventana de fabricar calcula sus ideas", function()
  local res = OpenMoney()
  local prof = expect(res.batch[1], "sin ideas").profKey
  local function List()
    local t = {}
    for _, idea in ipairs(ES.CraftWindow:List(prof)) do t[#t + 1] = idea.e.id .. "x" .. idea.crafts end
    return table.concat(t, " ")
  end
  local before = List()
  ES:HideMainFrame()
  RunTimers(ES.IDLE_RELEASE + 5)
  expect(ES.Earn:Ideas() ~= res, "no se soltó la caché")
  expect_eq(List(), before, "ideas de la ventana de fabricar de " .. prof)
  expect(before ~= "", "la ventana de fabricar no tiene ideas: la prueba no comprueba nada")
end, { state = "full" })

-- Las filas pintadas guardan sus funciones de clic, tooltip y - / +, y con ellas la idea
-- (y todo su cálculo): soltada la caché, seguían en memoria mientras no se repintara
test("soltadas las cachés, las filas de Ganar dinero no se quedan con las ideas", function()
  local res = OpenMoney()
  local idea
  for _, i in ipairs(res.batch) do if i.sellWhere == "ah" and not i.cooldown then idea = i break end end
  expect(idea, "sin ideas de AH en el lote (con botones - y +): la prueba no comprueba nada")
  local weak = setmetatable({ idea = idea }, { __mode = "v" })
  idea, res = nil, nil
  ES:HideMainFrame()
  RunTimers(ES.IDLE_RELEASE + 5)
  collectgarbage("collect")
  collectgarbage("collect")
  expect(weak.idea == nil, "la idea sigue en memoria tras soltar las cachés (la guarda una fila)")
  -- Al volver, la página se pinta entera otra vez
  OpenMoney()
  local shown = 0
  for _, row in ipairs(ES.earnPage.rows or {}) do if row:IsShown() then shown = shown + 1 end end
  expect(shown > 0, "al volver a abrir Ganar dinero no se pinta")
end, { state = "full" })

test("una fila que se repinta sin botones - y + suelta los de antes", function()
  OpenMoney()
  local page = ES.earnPage
  local withStep
  for _, row in ipairs(page.rows) do if row.onStep then withStep = row break end end
  expect(withStep, "ninguna fila con botones - y +: la prueba no comprueba nada")
  ES.UI.RenderLines(page, { { title = "a" }, { title = "b" } })
  for i, row in ipairs(page.rows) do
    expect(row.onStep == nil and row.onClick == nil and row.tooltip == nil, "la fila %d se queda con lo de antes", i)
  end
end, { state = "full" })

test("dinero: negativos, NaN e infinito no dan error al pintarse", function()
  for _, v in ipairs({ -12345, 0, 1, 99999999, 0 / 0, math.huge, -math.huge }) do
    no_error(ES.Money, v)
  end
end)

-- Lote empezado (openspec start-money-batch) ------------------------------------

-- El Light Armor Kit en el lote de hoy: Light Leather a 25c (se compra) y el kit a 10s
local function KitBatch()
  SetPrice(2318, 25, 500)
  SetPrice(2934, 100000, 500) -- Ruined Leather Scraps (caras: la piel se compra)
  local kit = ES.Data.Leatherworking.recipes[2152].out[1]
  SetPrice(kit, 1000, 40)
  KNOWN_SPELLS[2152] = true
  BAGS[kit] = nil
  Ideas()
  return kit
end

local function KitLine(batch)
  for _, l in ipairs(batch and batch.lines or {}) do if l.recipeID == 2152 then return l end end
end

local function Craft(spellID, unit)
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", unit or "player", "Cast-1", spellID)
end

test("empezar lote fija sus líneas: un escaneo nuevo no las cambia", function()
  KitBatch()
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = expect(KitLine(batch), "el kit no está en el lote empezado")
  if not line then return end
  expect(line.crafts > 2, "el kit con %s fabricaciones: la prueba no prueba nada", tostring(line.crafts))
  expect_eq(line.done, 0, "hechas al empezar")
  expect_eq(line.sellWhere, "ah", "dónde se vende")
  expect_eq(#line.buy, 1, "materiales que compra")
  expect_eq(line.buy[1].itemID, 2318, "compra Light Leather")
  expect_eq(line.buy[1].source, "ah", "en la AH")
  expect_near(line.buy[1].per, 1, 1e-6, "una Light Leather por fabricación")
  expect_near(line.buy[1].unit, 25, 0.01, "a 25c")
  local crafts, price = line.crafts, line.price
  -- (y lo que dice Ganar dinero del lote: lo que esperabas al empezar, openspec
  -- batch-post-current-price; el precio de anunciar sí es el de ahora)
  OpenPage("money")
  ES:RenderEarn()
  local stats = ES.earnPage.stats
  local profit, invest = stats.profit:GetText(), stats.invest:GetText()
  expect(profit and profit ~= "", "Ganar dinero no dice el beneficio del lote empezado")
  -- Escaneo nuevo con el kit al triple y la piel más cara
  local scan = ES.db.scans[ES:RealmKey()]
  scan.time = scan.time + 3600
  SetPrice(line.itemID, 3000, 40)
  SetPrice(2318, 60, 500)
  ES.Earn:Clear()
  ES.Earn:Ideas()
  expect(ES.Earn.ActiveBatch() == batch, "el lote cambió con el escaneo nuevo")
  expect_eq(line.crafts, crafts, "fabricaciones tras el escaneo")
  expect_eq(line.price, price, "precio de venta tras el escaneo")
  expect_near(line.buy[1].unit, 25, 0.01, "precio de la piel tras el escaneo")
  ES:RenderEarn()
  expect_eq(stats.profit:GetText(), profit, "beneficio del lote en Ganar dinero tras el escaneo")
  expect_eq(stats.invest:GetText(), invest, "inversión del lote en Ganar dinero tras el escaneo")
  expect(ES.Earn.StartBatch() == nil, "se empezó otro lote con uno empezado")
end, { state = "full" })

test("sin líneas en el lote de hoy no se empieza", function()
  local res = Ideas()
  expect_eq(#res.batch, 0, "lote de hoy sin escaneo")
  expect(ES.Earn.StartBatch() == nil, "se empezó un lote vacío")
  expect(ES.Earn.ActiveBatch() == nil, "hay un lote guardado")
end, { state = "empty" })

test("el lote se guarda por personaje y sigue al recargar", function()
  KitBatch()
  local batch = ES.Earn.StartBatch()
  local line = expect(KitLine(batch), "el kit no está en el lote empezado")
  if not line then return end
  Craft(2152)
  local db = ES.db
  expect(db.characters[ES.charDataKey].batch == batch, "el lote no está en lo guardado del personaje")
  Boot(db)
  local again = expect(ES.Earn.ActiveBatch(), "el lote no sigue tras recargar")
  local l2 = KitLine(again)
  expect(l2 and l2.crafts == line.crafts and l2.done == 1, "la línea del kit tras recargar: %s/%s",
    tostring(l2 and l2.done), tostring(l2 and l2.crafts))
end, { state = "full" })

test("el avance cuenta las fabricaciones, hasta las de la línea", function()
  local kit = KitBatch()
  local batch = ES.Earn.StartBatch()
  local line = expect(KitLine(batch), "el kit no está en el lote empezado")
  if not line then return end
  for _ = 1, 3 do Craft(2152) end
  expect_eq(line.done, 3, "hechas tras 3 fabricaciones")
  Craft(2152, "party1")
  expect_eq(line.done, 3, "el hechizo de otro cuenta")
  Craft(2153) -- (otra receta)
  expect_eq(line.done, 3, "otra receta cuenta")
  -- Vender lo fabricado no lo deshace
  BAGS[kit] = 3
  FireEvent("BAG_UPDATE_DELAYED")
  BAGS[kit] = nil
  FireEvent("BAG_UPDATE_DELAYED")
  expect_eq(line.done, 3, "hechas tras quitar el producto de las bolsas")
  for _ = 1, line.crafts + 2 do Craft(2152) end
  expect_eq(line.done, line.crafts, "no pasa del total de la línea")
end, { state = "full" })

test("Ganar dinero con un lote empezado: el botón, las líneas con su avance y dejarlo", function()
  local kit = KitBatch()
  OpenPage("money")
  ES:RenderEarn()
  local page, L = ES.earnPage, ES.L
  expect_eq(page.addButton:GetText(), L["Empezar lote"], "el botón sin lote")
  expect(page.addButton:IsEnabled(), "«Empezar lote» desactivado con líneas en el lote de hoy")
  page.addButton._scripts.OnClick(page.addButton)
  local batch = expect(ES.Earn.ActiveBatch(), "pulsar «Empezar lote» no lo empieza")
  local line = KitLine(batch)
  if not line then return end
  Craft(2152)
  ES:RenderEarn()
  expect_eq(page.addButton:GetText(), L["Dejar lote"], "el botón con el lote empezado")
  local row
  for _, r in ipairs(page.rows or {}) do
    if r:IsShown() and r.item == kit and r.onClick then row = r break end
  end
  row = expect(row, "no sale la fila del kit en el lote empezado")
  if not row then return end
  local want = string.format(L["%s hechas"], string.format("%d/%d", 1, line.crafts))
  expect(tostring(row.sub:GetText()):find(want, 1, true), "la fila no dice %q: %s", want, tostring(row.sub:GetText()))
  local asked
  local craft = ES.CraftRecipe
  ES.CraftRecipe = function(_, id, n) asked = { id, n } end
  row.onClick(row)
  ES.CraftRecipe = craft
  expect(asked and asked[1] == 2152 and asked[2] == line.crafts - 1, "el clic pide fabricar %s de %s",
    tostring(asked and asked[2]), tostring(asked and asked[1]))
  -- Dejar el lote a medias: su lista sale y vuelve el lote de hoy
  page.addButton._scripts.OnClick(page.addButton)
  expect(ES.Earn.ActiveBatch() == nil, "«Dejar lote» no lo deja")
  expect(ES.Shopping.BatchList() == nil, "la lista del lote sigue en la Lista de compra")
  ES:RenderEarn()
  expect_eq(page.addButton:GetText(), L["Empezar lote"], "el botón tras dejar el lote")
  expect(AllText():find(L["Lote de hoy"], 1, true), "Ganar dinero no vuelve a enseñar el lote de hoy")
end, { state = "full" })

-- Aviso de una palabra pegado al objeto (openspec earn-hold-up-and-hierarchy, D5):
-- «inflado» en gris o el reloj del enfriamiento, como mucho uno; inflado manda
local function KitRow(kit)
  for _, r in ipairs(ES.earnPage.rows or {}) do
    if r:IsShown() and r.item == kit and r.value:GetText() ~= "" then return r end
  end
end

test("aviso junto al objeto: «inflado», el reloj del enfriamiento y nunca los dos", function()
  local L, Tag = ES.L, ES.UI.EarnAlertTag
  expect(Tag(true, true):find(L["inflado"], 1, true) and not Tag(true, true):find("PocketWatch", 1, true),
    "con los dos, no manda «inflado»: %s", Tag(true, true))
  expect(Tag(nil, true):find("PocketWatch", 1, true), "sin inflado, la receta con enfriamiento no lleva el reloj")
  expect_eq(Tag(nil, nil), "", "sin avisos")
  local kit = KitBatch()
  local idea
  for _, i in ipairs(ES.Earn:Ideas().batch) do if i.e.id == 2152 then idea = i end end
  idea = expect(idea, "el kit no está en el lote de hoy")
  if not idea then return end
  OpenPage("money")
  ES:RenderEarn()
  local row = expect(KitRow(kit), "no sale la fila del kit")
  if not row then return end
  local title = tostring(row.title:GetText())
  expect(not title:find(L["inflado"], 1, true) and not title:find("PocketWatch", 1, true), "la fila del kit lleva un aviso sin señal: %s", title)
  -- Con enfriamiento (y listo): el reloj, sin la frase de antes en la línea de abajo
  idea.cooldown = true
  ES:RenderEarn()
  row = KitRow(kit)
  title = tostring(row and row.title:GetText())
  expect(title:find("PocketWatch", 1, true), "la fila de una receta con enfriamiento no lleva el reloj: %s", title)
  expect(not tostring(row and row.sub:GetText()):find("enfriamiento", 1, true), "la línea de abajo sigue hablando del enfriamiento: %s", tostring(row and row.sub:GetText()))
  -- Precio inflado: «inflado» y ya no el reloj
  idea.e.fair = { inflated = true, price = 900, current = 1000, ref = 600 }
  ES:RenderEarn()
  row = KitRow(kit)
  title = tostring(row and row.title:GetText())
  expect(title:find(L["inflado"], 1, true), "la fila con el precio inflado no lo dice: %s", title)
  expect(not title:find("PocketWatch", 1, true), "la fila lleva dos avisos: %s", title)
  -- Al empezar el lote, la línea lo guarda y su fila lo sigue diciendo
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = KitLine(batch)
  expect(line and line.inflated and line.cooldown, "la línea del lote no guarda los avisos")
  ES:RenderEarn()
  row = KitRow(kit)
  title = tostring(row and row.title:GetText())
  expect(title:find(L["inflado"], 1, true), "la fila del lote empezado no dice «inflado»: %s", title)
end, { state = "full" })

-- El lote empezado en el orden en que se hace (D6): Comprar → Fabricar → Anunciar, con
-- encabezados de una palabra; los intermedios en Fabricar antes de su producto
test("lote empezado en tres pasos: Comprar, Fabricar (intermedio antes) y Anunciar", function()
  local L = ES.L
  local kit = KitBatch()
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = KitLine(batch)
  if not line then return end
  expect(#batch.lines > 1, "un lote de una línea: la prueba no prueba nada")
  -- El kit con un intermedio que fabricas tú (Bolt of Linen Cloth, uno por kit); las
  -- demás líneas, ya fabricadas; sin pieles en las bolsas (hay que comprar)
  line.made = { { itemID = 2996, recipeID = 2963, per = 1 } }
  KNOWN_SPELLS[2963] = true
  BAGS[2318], BAGS[2996] = 0, 0
  for _, l in ipairs(batch.lines) do if l ~= line then l.done = l.crafts end end
  OpenPage("money")
  ES:RenderEarn()
  local seq = {}
  for _, r in ipairs(ES.earnPage.rows or {}) do
    if r:IsShown() then
      local s = r.section and r.section:GetText()
      if s and s ~= "" then seq[#seq + 1] = s
      elseif r.item == 2996 then seq[#seq + 1] = "bolt"
      elseif r.item == kit then seq[#seq + 1] = "kit"
      elseif tostring(r.title:GetText()) == L["Lista de compra"] then seq[#seq + 1] = "lista"
      elseif r.item then seq[#seq + 1] = "hecha" end
    end
  end
  local text = table.concat(seq, " > ")
  local function At(what, from)
    for i = from or 1, #seq do if seq[i] == what or tostring(seq[i]):find(what, 1, true) then return i end end
  end
  local buy, craft, post = At(L["Comprar"]), At(L["Fabricar"]), At(L["Anunciar"])
  expect(buy and craft and post and buy < craft and craft < post, "los pasos no van Comprar, Fabricar, Anunciar: %s", text)
  if not (buy and craft and post) then return end
  expect_eq(seq[buy + 1], "lista", "debajo de Comprar")
  local bolt, k = At("bolt", craft), At("kit", craft)
  expect(bolt and k and bolt < k and k < post, "en Fabricar, el intermedio no va antes del kit: %s", text)
  expect_eq(seq[post + 1], "hecha", "debajo de Anunciar (las líneas ya fabricadas)")
  -- El clic de la Lista de compra la abre
  local opened
  local show = ES.ShowMainFrame
  ES.ShowMainFrame = function(_, page) opened = page end
  for _, r in ipairs(ES.earnPage.rows) do
    if r:IsShown() and tostring(r.title:GetText()) == L["Lista de compra"] and r.onClick then r.onClick(r) end
  end
  ES.ShowMainFrame = show
  expect_eq(opened, "shopping", "el clic de la Lista de compra abre")
  -- Todo fabricado: solo Anunciar
  line.done = line.crafts
  BAGS[kit] = line.crafts
  ES:RenderEarn()
  local heads = {}
  for _, r in ipairs(ES.earnPage.rows) do
    local s = r:IsShown() and r.section and r.section:GetText()
    if s and s ~= "" and (s:find(L["Comprar"], 1, true) or s:find(L["Fabricar"], 1, true) or s:find(L["Anunciar"], 1, true)) then heads[#heads + 1] = s end
  end
  expect(#heads == 1 and heads[1]:find(L["Anunciar"], 1, true), "con todo fabricado, los pasos: %s", table.concat(heads, " > "))
end, { state = "full" })

test("con un lote empezado, la ventana junto a la profesión enseña lo que falta del lote", function()
  KitBatch()
  local function KitStep(list)
    for _, entry in ipairs(list) do
      if entry.step and entry.step.stepRecipe == 2152 then return entry.step end
    end
  end
  local before = ES.CraftWindow:List("Leatherworking")
  expect(#before > 0 and before[1].e, "sin lote, la ventana no enseña las ideas de Ganar dinero")
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = KitLine(batch)
  if not line then return end
  local list = ES.CraftWindow:List("Leatherworking")
  for _, entry in ipairs(list) do
    expect(entry.step and not entry.e, "con el lote, la ventana enseña una idea de hoy en vez de las filas del lote")
  end
  local step = expect(KitStep(list), "la ventana no enseña el kit del lote")
  if not step then return end
  expect_eq(step.craftCount, line.crafts, "cuántos kits pide la ventana")
  Craft(2152)
  step = expect(KitStep(ES.CraftWindow:List("Leatherworking")), "tras fabricar uno, el kit no sigue en la ventana")
  if step then expect_eq(step.craftCount, line.crafts - 1, "cuántos kits pide la ventana tras fabricar uno") end
  -- De otra profesión, nada del lote
  for _, entry in ipairs(ES.CraftWindow:List("Tailoring")) do
    expect(not (entry.step and entry.step.stepRecipe == 2152), "el kit sale en la ventana de Sastrería")
  end
  ES.Earn.StopBatch()
  local after = ES.CraftWindow:List("Leatherworking")
  expect(#after > 0 and after[1].e, "al dejar el lote la ventana no vuelve a las ideas de Ganar dinero")
end, { state = "full" })

test("sin líneas que fabricar, «Empezar lote» está desactivado", function()
  OpenPage("money")
  ES:RenderEarn()
  expect(not ES.earnPage.addButton:IsEnabled(), "«Empezar lote» activado sin escaneo")
end, { state = "empty" })

test("el lote termina al fabricarlo todo y quitarlo de las bolsas", function()
  local kit = KitBatch()
  local batch = ES.Earn.StartBatch()
  local line = expect(KitLine(batch), "el kit no está en el lote empezado")
  if not line then return end
  -- (solo el kit: las demás líneas, ya hechas)
  for _, l in ipairs(batch.lines) do if l ~= line then l.done = l.crafts end end
  for _ = 1, line.crafts do Craft(2152) end
  BAGS[kit] = line.crafts
  FireEvent("BAG_UPDATE_DELAYED")
  expect(ES.Earn.ActiveBatch() == batch, "el lote terminó con lo fabricado aún en las bolsas")
  PRINTS = {}
  BAGS[kit] = nil
  FireEvent("BAG_UPDATE_DELAYED")
  expect(ES.Earn.ActiveBatch() == nil, "el lote no terminó al anunciarlo todo")
  local said = false
  for _, p in ipairs(PRINTS) do if p:find(ES.L["Lote terminado: todo fabricado y anunciado o vendido."], 1, true) then said = true end end
  expect(said, "el chat no dice que el lote ha terminado: %s", table.concat(PRINTS, " | "))
  -- Queda apuntado que hoy está hecho, y Ganar dinero lo dice
  local last = expect(ES.Earn.LastBatch(true), "no queda apuntado el lote terminado hoy")
  if last then
    expect_eq(last.lines, #batch.lines, "recetas del lote terminado")
    expect(last.profit and last.profit > 0, "sin el beneficio previsto del lote terminado: %s", tostring(last.profit))
  end
  OpenPage("money")
  ES:RenderEarn()
  expect(AllText():find(ES.L["Lote de hoy terminado"], 1, true), "Ganar dinero no dice que el lote de hoy está terminado")
  -- Y el calendario de lotes (botón de la cabecera): hoy marcado, con el beneficio previsto
  local today = expect(ES.Earn.BatchDay(ES.Earn.Day(time())), "el día de hoy no está en el calendario de lotes")
  if today then expect_eq(today.batches, 1, "lotes terminados hoy") end
  local page = ES.earnPage
  expect(page.calButton.done:IsShown(), "el botón del calendario no lleva el tick del lote de hoy terminado")
  -- El icono es un archivo del addon (Media/Earn/Calendar.tga, 64x64) y el día de hoy va
  -- encima, en la parte blanca de la hoja (antes eran texturas planas y el número se salía)
  local path = ES.CALENDAR_ICON and ES.CALENDAR_ICON:match("CraftersJournal\\(.+)$")
  local tga = path and io.open(ADDON_DIR .. "/" .. path:gsub("\\", "/") .. ".tga", "rb")
  if expect(tga, "no está el icono del calendario: %s", tostring(ES.CALENDAR_ICON)) then
    local head = tga:read(18); tga:close()
    expect_eq(head:byte(13) + head:byte(14) * 256, 64, "ancho del icono del calendario")
    expect(not page.calButton.page and not page.calButton.band, "el botón del calendario sigue dibujado con texturas planas")
  end
  expect_eq(page.calButton.day:GetText(), tostring((date or os.date)("*t", time()).day), "día del botón del calendario")
  page.calButton._scripts.OnClick(page.calButton)
  ES:RenderEarn()
  local cal = expect(page.calendar, "el botón no abre el calendario")
  if cal then
    expect(cal:IsShown() and not page.list:IsShown(), "el calendario no sustituye a la lista")
    local cell
    for _, c in ipairs(cal.cells) do if c.key == ES.Earn.Day(time()) then cell = c end end
    cell = expect(cell, "el calendario no tiene el día de hoy")
    if cell and last then
      expect(cell.done, "el día de hoy no sale marcado")
      expect(tostring(cell.gold:GetText()):find(ES.Money(last.profit), 1, true), "el día de hoy no dice el beneficio: %s", tostring(cell.gold:GetText()))
    end
    expect_eq(cal.month.days, 1, "días con lote en el mes")
    -- (stretch-main-window) Al estirar la ventana, las casillas se reparten el alto nuevo
    local calH = 400
    cal.GetHeight = function() return calH end
    local function LastRowY() local pts = cal.cells[42]._points return -pts[#pts][5] end
    cal:GetScript("OnSizeChanged")(cal)
    local before = LastRowY()
    calH = 800
    cal:GetScript("OnSizeChanged")(cal)
    expect(LastRowY() > before * 1.5, "el calendario no crece con la ventana: %s y %s", before, LastRowY())
  page.calendar.back._scripts.OnClick(page.calendar.back) -- (Volver, arriba a la izquierda; el icono también cierra)
    ES:RenderEarn()
    expect(not cal:IsShown() and page.list:IsShown(), "clic otra vez no vuelve a la lista")
  end
  -- Dejarlo a medias no cuenta como terminado
  ES.charData.lastBatch, ES.charData.batchHistory = nil, nil
  KitBatch()
  ES.Earn.StartBatch()
  ES.Earn.StopBatch()
  expect(ES.Earn.LastBatch() == nil, "dejar el lote lo apunta como terminado")
end, { state = "full" })

-- Estaciones (openspec route-crafting-stations y earn-camp-stations). Viridian Dye
-- (Fermenter), sabida, barata de hacer y cara de vender. Bruno (15-12): con una estación
-- de campamento (se compra o se fabrica) se propone, contando lo que cuesta una en el
-- lote; con una de sitio fijo (Moonwell), no; sin saberla, tampoco para aprender
test("estaciones: la de campamento se propone contando lo que cuesta; la de sitio fijo, no (Viridian Dye)", function()
  local VIRIDIAN, DYE, VINE, VIAL, FERMENTER = 1249632, 249431, 249274, 8925, 279970
  SKILLS[ES.Data.Alchemy.skillLine] = { 260, 300 }
  SetPrice(VINE, 10, 500)
  SetPrice(VIAL, 10, 500)
  SetPrice(DYE, 50000, 40)
  SetPrice(FERMENTER, 3000, 10)
  KNOWN_SPELLS[VIRIDIAN] = true
  ES.CheckLearned()
  local function Find(list)
    for _, i in ipairs(list or {}) do if i.e.id == VIRIDIAN then return i end end
  end
  local saved = ES.Data.StationRecipes[VIRIDIAN]
  local ok, err = pcall(function()
    ES.Data.StationRecipes[VIRIDIAN] = nil
    local free = Find(Ideas().batch)
    expect(free, "sin estación, Viridian Dye no entra en el lote: la prueba no prueba nada")
    -- De campamento: entra, con el Fermenter (30s) en lo que invierte
    ES.Data.StationRecipes[VIRIDIAN] = 2248
    local res = Ideas()
    local idea = expect(Find(res.batch), "con el Fermenter (de campamento), Viridian Dye no entra en el lote")
    if idea and free then
      expect_eq(idea.stationCost, 3000, "lo que cuesta el Fermenter")
      expect_eq(idea.stationItem, FERMENTER, "la estación que paga la línea")
      local bought = false
      for _, b in ipairs(res.shopping and res.shopping.items or res.shopping or {}) do
        if (b.itemID or b.item) == FERMENTER then bought = true end
      end
      expect(bought, "el Fermenter no está en la lista de compra del lote")
    end
    -- Ya llevas uno: no se cuenta
    BAGS[FERMENTER] = 1
    idea = Find(Ideas().batch)
    expect(idea and not idea.stationCost, "con un Fermenter en las bolsas, se cuenta otro")
    BAGS[FERMENTER] = nil
    -- De sitio fijo: ni en las ideas
    ES.Data.StationRecipes[VIRIDIAN] = 883
    res = Ideas()
    expect(not Find(res.ideas) and not Find(res.learnable), "propone Viridian Dye con una estación de sitio fijo")
    -- De campamento pero sin saberla: tampoco para aprender
    ES.Data.StationRecipes[VIRIDIAN] = 2248
    KNOWN_SPELLS[VIRIDIAN] = nil
    ES.CheckLearned()
    expect(not Find(Ideas().learnable), "propone aprender una receta que pide estación")
  end)
  ES.Data.StationRecipes[VIRIDIAN] = saved
  BAGS[FERMENTER] = nil
  if not ok then error(err, 0) end
end, { state = "full" })

-- (openspec earn-mooncloth-moonwell; Bruno 29-12) Mooncloth pide un Moonwell, de sitio fijo, y no salía
test("Mooncloth: una por enfriamiento, dice que es en un Moonwell; las demás de sitio fijo, igual", function()
  local MOONCLOTH, FELCLOTH, ITEM = 18560, 14256, 14342
  SKILLS[ES.Data.Tailoring.skillLine] = { 300, 300 }
  SetPrice(FELCLOTH, 10000, 200)
  SetPrice(ITEM, 400000, 40)
  local function Find(list)
    for _, i in ipairs(list or {}) do if i.e.id == MOONCLOTH then return i end end
  end
  local savedStore, savedSpell = ES.charData.cooldowns, GetSpellCooldown
  local ok, err = pcall(function()
    -- Sin saberla: entre las que podrías aprender, con el sitio
    KNOWN_SPELLS[MOONCLOTH] = nil
    ES.CheckLearned()
    ES.Earn.ResetCooldownRecipes()
    expect(Find(Ideas().learnable), "no sale entre las que podrías aprender")
    ES.db.earnSections = nil
    OpenPage("money")
    expect(AllText():find(ES.L[" · en un Moonwell"], 1, true), "la de aprender no dice dónde")
    -- Sabida: en el lote, una, y lo dice; sin cobrar ninguna estación
    KNOWN_SPELLS[MOONCLOTH] = true
    ES.CheckLearned()
    ES.Earn.ResetCooldownRecipes()
    local res = Ideas()
    local idea = expect(Find(res.batch), "Mooncloth no entra en el lote")
    if idea then
      expect_eq(idea.crafts, 1, "una por uso")
      expect(idea.cooldown and not idea.stationCost, "con enfriamiento y sin pagar estación")
      local line = ES.UI.EarnIdeaLine(idea)
      expect(line.sub:find(ES.L[" · en un Moonwell"], 1, true), "la fila no dice dónde: %s", line.sub)
      for _, alt in ipairs(line.subAlt) do expect(alt:find(ES.L[" · en un Moonwell"], 1, true), "al acortarse se pierde: %s", alt) end
    end
    -- Recién hecha: fuera hasta que vuelva a estar lista
    GetSpellCooldown = function() return 0, 0, 1 end
    FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", MOONCLOTH)
    expect((ES.Earn.CooldownLeft(MOONCLOTH) or 0) > 0, "no se apunta el enfriamiento: la prueba no prueba nada")
    expect(not Find(Ideas().batch), "en el lote con el enfriamiento en marcha")
  end)
  GetSpellCooldown = savedSpell
  ES.charData.cooldowns = savedStore
  KNOWN_SPELLS[MOONCLOTH] = nil
  ES.Earn.ResetCooldownRecipes()
  if not ok then error(err, 0) end
  -- De sitio fijo o de campamento y con enfriamiento, solo ella: las transmutaciones no piden nada
  for _, p in ipairs(ES.PROFESSIONS) do
    for id, r in pairs(ES.Data[p.key] and ES.Data[p.key].recipes or {}) do
      if ES.Planner.NeedsStation(r, id) and ES.Planner.Cooldown(r, id) then
        expect_eq(id, MOONCLOTH, "otra con enfriamiento y sitio: " .. tostring(r.name))
      end
    end
  end
  -- (blanca, de sitio fijo y sin enfriamiento, sabida: como antes, fuera)
  KNOWN_SPELLS[14891] = true
  expect(not ES.Earn.KeepStation(ES.Data.Mining.recipes[14891], 14891), "Smelt Dark Iron ha empezado a salir")
  KNOWN_SPELLS[14891] = nil
end, { state = "full" })

-- (openspec earn-mooncloth-moonwell) Abrir la ventana en Ganar dinero la pintaba dos veces
test("abrir la ventana en Ganar dinero la pinta una vez, y otra al volver", function()
  OpenPage("money")
  local f, render, n = ES:GetMainFrame(), ES.RenderEarn, 0
  f:Hide()
  ES.RenderEarn = function(...) n = n + 1 return render(...) end
  local ok, err = pcall(function()
    ES:ShowMainFrame("money")
    expect_eq(n, 1, "al abrir la ventana")
    f:Hide()
    ES:ShowMainFrame("money")
    expect_eq(n, 2, "al abrirla otra vez")
    ES:SelectPage("home")
    ES:SelectPage("money")
    expect_eq(n, 3, "al volver desde otra pestaña")
  end)
  ES.RenderEarn = render
  if not ok then error(err, 0) end
end, { state = "full" })

-- Un jugador (CurseForge, 23-12): peletero, el lote no le decía que comprara el Tanning
-- Rack. Estaba en la lista de antes de empezar (Earn.Shopping) y desaparecía al empezarlo
-- (Shopping.BatchList). Con todas las estaciones de campamento: una por lote, hasta ponerla
test("estaciones: el lote empezado pide comprar una, hasta que la pones", function()
  local KIT, KIT2, LEATHER2 = 2152, 2165, 2319
  local savedKit, savedKit2 = ES.Data.StationRecipes[KIT], ES.Data.StationRecipes[KIT2]
  local ok, err = pcall(function()
    for focus, item in pairs(ES.Earn.STATION_ITEMS) do
      local name = "foco " .. focus
      BAGS[item] = nil
      ES.Data.StationRecipes[KIT], ES.Data.StationRecipes[KIT2] = focus, focus
      local function Idea(id, leather, paid)
        local r = ES.Data.Leatherworking.recipes[id]
        return { e = { id = id, itemID = r.out[1], qty = 1, recipe = r }, profKey = "Leatherworking", crafts = 5,
          sellWhere = "ah", price = 1000, sale = 1000, invest = 100, profit = 900,
          stationItem = paid and item or nil, stationCost = paid and 3000 or nil,
          reagents = { { item = leather, qty = 5, cost = 100, kinds = { ah = 5 } } } }
      end
      -- La primera línea paga la estación; las dos la usan
      local ideas = { Idea(KIT, 2318, true), Idea(KIT2, LEATHER2, false) }
      local before
      for _, n in ipairs(ES.Earn.Shopping(ideas)) do if n.itemID == item then before = n.quantity end end
      expect_eq(before, 1, name .. ": antes de empezar")
      local lines = ES.Earn.BatchLinesFrom(ideas)
      ES.charData.batch = { started = NOW, scanTime = NOW, lines = lines }
      local function Row()
        for _, s in ipairs(ES.Shopping.Status().lists) do
          if s.list.kind == "batch" then
            for _, e in ipairs(s.items) do if e.it.itemID == item then return e end end
          end
        end
      end
      local e = Row()
      expect(e, "%s: empezado el lote, su lista no pide la estación", name)
      if not e then return end
      expect_eq(e.it.need, 1, name .. ": una para las dos líneas")
      expect_eq(e.left, 1, name .. ": falta")
      expect_eq(e.it.unit, 3000, name .. ": precio")
      expect_eq(e.it.source, "ah", name .. ": dónde")
      expect(ES.Shopping.Wants(item), "%s: comprarla no cuenta como del lote", name)
      -- El asistente manda a comprarla
      local buy = ES.UI.BatchBuy()
      local told = false
      for _, it in ipairs(buy and buy.ah or {}) do if it.itemID == item then told = true end end
      expect(told, "%s: el asistente no manda comprarla", name)
      -- Sin fabricaciones en la línea que la pagaba, la otra aún la necesita
      local crafts = lines[1].crafts
      lines[1].crafts = 0
      expect(Row(), "%s: sin la línea que la pagaba, deja de pedirla", name)
      lines[1].crafts = crafts
      -- Comprada: ya no falta. Puesta (se gasta): no pide otra
      BAGS[item] = 1
      FireEvent("BAG_UPDATE_DELAYED")
      e = Row()
      expect(e and e.left == 0, "%s: con una en las bolsas, aún falta", name)
      BAGS[item] = nil
      FireEvent("BAG_UPDATE_DELAYED")
      expect(not Row(), "%s: puesta, pide otra", name)
      -- La de otro (cualquiera la usa junto a la hoguera): con algo ya fabricado, tampoco
      ES.charData.batch.stationHad = nil
      expect(Row(), "%s: sin haberla llevado ni fabricado nada, no la pide", name)
      lines[2].done = 1
      expect(not Row(), "%s: ya fabricando con ella, la pide", name)
      -- Ya la llevabas al empezar (no se paga): no sale en la lista
      ES.charData.batch.lines = ES.Earn.BatchLinesFrom({ Idea(KIT, 2318, false) })
      expect(not Row(), "%s: sin pagarla el lote, la pide", name)
      ES.charData.batch = nil
    end
  end)
  ES.Data.StationRecipes[KIT], ES.Data.StationRecipes[KIT2] = savedKit, savedKit2
  if not ok then error(err, 0) end
end, { state = "full" })

-- …salvo las azules y épicas que ya sabes (openspec earn-known-station-recipes; un
-- seguidor, 14 dic 2026: «desde hace un par de versiones no me ofrece recetas azules ni
-- épicas»: en 0.78.0 se fueron 80 de 107 épicas). Onyxia Scale Breastplate (épica, Sewing
-- Machine), sabida y con beneficio: en el lote o en más opciones, y el tooltip dice qué
-- estación pide. Sin saberla, tampoco entre las recetas para aprender
test("propone las azules y épicas que sabes aunque pidan estación (Onyxia Scale Breastplate)", function()
  local ONY, CHEST = 19106, 15141
  local r = ES.Data.Leatherworking.recipes[ONY]
  expect(r and (r.oq or 1) >= 3 and ES.Planner.NeedsStation(r, ONY), "Onyxia Scale Breastplate ya no es épica con estación")
  SKILLS[ES.Data.Leatherworking.skillLine] = { 300, 300 }
  for _, rg in ipairs(r.r) do SetPrice(rg[1], 100, 500) end
  SetPrice(CHEST, 5000000, 3)
  local function Find()
    local res = Ideas()
    for _, list in ipairs({ res.ideas or {}, res.learnable or {}, res.avoided or {} }) do
      for _, i in ipairs(list) do if i.e.id == ONY then return i, list == res.learnable end end
    end
  end
  KNOWN_SPELLS[ONY] = nil
  ES.CheckLearned()
  local _, learnable = Find()
  expect(not learnable, "propone aprender una épica que pide estación")
  KNOWN_SPELLS[ONY] = true
  ES.CheckLearned()
  local idea, inLearnable = Find()
  idea = expect(idea and not inLearnable and idea, "Ganar dinero no propone Onyxia Scale Breastplate, épica sabida con estación")
  if not idea then return end
  ResetTooltip()
  ES.EarnIdeaTooltip(idea)({})
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(ES.L["Pide la estación %s."]:gsub("%%s.*", ""), 1, true)
    or tip:find(ES.L["Pide una estación de fabricación."], 1, true), "el tooltip no dice que pide estación: %s", tip)
end, { state = "full" })

-- Captura de un usuario (11 dic 2026): en la ventana junto a la profesión,
-- «10× Forceful Rugged Armor Kit» con +11 g 71 s 40 c se leía «…Armor Kit+11 71 40»: el
-- nombre acababa a 74 px fijos del borde y el beneficio, más ancho, se pintaba encima
-- (tapaba el icono del oro). El nombre tiene que acabar antes del valor medido
test("el beneficio no se monta encima del nombre en las ventanas laterales ni en las filas grandes", function()
  local WIDE = 120 -- lo que mide «+11 g 71 s 40 c» con sus iconos (más de los 74 px de antes)
  -- Distancia del borde derecho de la fila a la que acaba el nombre (su último RIGHT)
  local function RightInset(fs)
    local inset
    for _, p in ipairs(fs._points or {}) do
      if p[1] == "RIGHT" then inset = -(p[4] or 0) end
    end
    return expect(inset, "el nombre no tiene borde derecho")
  end
  -- 1) La ventana junto a la profesión (la de la captura)
  local Craft = ES.CraftWindow
  local savedList, savedOpen, savedPF = Craft.List, Craft.OpenProfession, ProfessionsFrame
  local idea = { profKey = "Leatherworking", crafts = 10, sellWhere = "ah", invest = 704610, lotProfit = 117140,
    e = { id = 19149, itemID = 15564, qty = 1, recipe = { name = "Forceful Rugged Armor Kit" } } }
  Craft.List = function() return { idea } end
  Craft.OpenProfession = function() return "Leatherworking" end
  ProfessionsFrame = CreateFrame("Frame")
  ProfessionsFrame:Show()
  local ok, err = pcall(function()
    Craft.closed = nil
    Craft:Refresh()
    local panel = expect(_G.CraftersJournalCraftPanel or nil, "no sale la ventana junto a la profesión")
    local row = panel.rows[1]
    row.cost.GetStringWidth = function() return WIDE end
    Craft:Refresh()
    expect(row.cost:GetText():find("+", 1, true), "la fila no lleva el beneficio")
    local inset = RightInset(row.name)
    expect(inset >= 4 + WIDE + 6, "el nombre acaba a %d px del borde y el beneficio ocupa %d: se montan", inset, 4 + WIDE)
    -- Un beneficio corto no le quita sitio al nombre: la columna de siempre
    row.cost.GetStringWidth = function() return 30 end
    Craft:Refresh()
    expect_eq(RightInset(row.name), 74, "con un beneficio corto, el nombre usa el ancho de antes")
  end)
  Craft.List, Craft.OpenProfession, ProfessionsFrame = savedList, savedOpen, savedPF
  Craft:Refresh()
  if not ok then error(err, 0) end
  -- 2) Las filas de las listas de la ventana grande (Ganar dinero, ruta…): 170 px como
  -- mínimo; con un valor más ancho (y la ✕ de la fila), lo que ocupe
  local row = ES.UI.CreateRow(CreateFrame("Frame"))
  row.value.GetStringWidth = function() return 160 end
  ES.UI.StyleRow(row, { title = "10× Forceful Rugged Armor Kit", sub = "AH", value = "+1234g 56s 78c", icon = 134400,
    onSkip = function() end })
  local inset = RightInset(row.title)
  expect(inset >= 30 + 160 + 6, "fila grande: el nombre acaba a %d px y el valor llega a %d", inset, 30 + 160)
  expect(RightInset(row.sub) >= 30 + 160 + 6, "fila grande: la línea de abajo se mete debajo del valor")
  row.value.GetStringWidth = function() return 60 end
  ES.UI.StyleRow(row, { title = "Turtle Scale Helm", value = "+1g", icon = 134400 })
  expect_eq(RightInset(row.title), 170, "fila grande con valor corto: el ancho de siempre")
end)

-- Auditoría de las dos ventanas de Ganar dinero (11 dic 2026). Captura: la pestaña y la
-- ventana junto a la profesión enseñaban lotes distintos (otras 8 recetas, otras
-- cifras). Las dos leen Earn:Ideas, pero la pestaña no se repintaba al cambiar las
-- bolsas (se quedaba con el lote de antes) y la ventana pequeña no se repintaba con lo
-- que cambiaba la pestaña (- / +). Las dos tienen que decir lo mismo, en el mismo orden
test("las dos ventanas de Ganar dinero enseñan el mismo lote, también al fabricar y con - / +", function()
  local kit = KitBatch()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  local L = ES.L
  local function Plain(t)
    return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", ""))
  end
  local prof = ES:ProfLabel("Leatherworking")
  -- La pestaña: las filas del lote de hoy y de venta al vendedor de Peletería con algo
  -- que fabricar («N× nombre», no «Ya tienes» ni el total)
  local function Big()
    local t, section = {}, nil
    for _, r in ipairs(ES.earnPage.rows or {}) do
      if r:IsShown() then
        local head = Plain(r.section:GetText())
        if head ~= "" then
          section = head:find(L["Lote de hoy"], 1, true) and "batch"
            or head:find(L["Venta segura al vendedor"], 1, true) and "vendor" or "other"
        elseif (section == "batch" or section == "vendor") and Plain(r.title:GetText()):match("^%d+× ")
          and Plain(r.sub:GetText()):sub(1, #prof) == prof then
          -- (la rentabilidad, «· 12%», solo sale en la pestaña: la ventana pequeña no tiene sitio)
          t[#t + 1] = Plain(r.title:GetText()) .. " = " .. Plain(r.value:GetText()):gsub("%s*" .. ES.SEP:gsub("%p", "%%%0") .. "%-?%d+%%$", "")
        end
      end
    end
    return table.concat(t, " | ")
  end
  -- La ventana junto a la profesión
  local Craft = ES.CraftWindow
  local function Small()
    local panel = _G.CraftersJournalCraftPanel
    local t = {}
    for _, r in ipairs(panel and panel:IsShown() and panel.rows or {}) do
      if r:IsShown() then t[#t + 1] = Plain(r.name:GetText()) .. " = " .. Plain(r.cost:GetText()) end
    end
    return table.concat(t, " | ")
  end
  local savedOpen, savedPF = Craft.OpenProfession, ProfessionsFrame
  Craft.OpenProfession = function() return "Leatherworking" end
  ProfessionsFrame = CreateFrame("Frame")
  ProfessionsFrame:Show()
  local ok, err = pcall(function()
    Craft.closed = nil
    OpenPage("money")
    ES:RenderEarn()
    local before = Big()
    expect(before:find("Light Armor Kit", 1, true), "el kit no sale en la pestaña: la prueba no prueba nada (%s)", before)
    expect_eq(Small(), before, "al abrir")
    -- Fabricas 2 kits: las bolsas cambian y las dos ventanas se repintan igual (desde el
    -- 21-12 lo que llevas no cuenta: el lote es desde cero, así que no cambia)
    BAGS[kit] = 2
    FireEvent("BAG_UPDATE_DELAYED")
    RunTimers(1)
    local after = Big()
    expect_eq(after, before, "lo que llevas en las bolsas cambia el lote")
    expect_eq(Small(), after, "tras fabricar 2")
    -- + en la pestaña: la ventana pequeña dice la cantidad nueva
    local row
    for _, r in ipairs(ES.earnPage.rows) do
      if r:IsShown() and r.item == kit and r.onStep then row = r break end
    end
    row = expect(row, "la fila del kit no tiene - / +")
    row.onStep(1)
    local stepped = Big()
    expect(stepped ~= after, "el + no cambió la fila de la pestaña: %s", stepped)
    expect_eq(Small(), stepped, "tras pulsar + en la pestaña")
  end)
  Craft.OpenProfession, ProfessionsFrame = savedOpen, savedPF
  BAGS[kit] = nil
  Craft:Refresh()
  if not ok then error(err, 0) end
end, { state = "full" })

-- El beneficio descuenta el depósito de las subastas a las que anuncia el lote: 24 h
-- (anunciar al precio de 24 h y esperar; openspec realistic-earn-sale-price). Antes había un
-- selector de 2, 8 o 24 h. El depósito pesa en lo que vale mucho en el vendedor (Turtle
-- Scale Helm, 77s 80c: 46s 68c por casco a 24 h)
test("el depósito de Ganar dinero es el de las subastas de 24 h del lote", function()
  local kit = KitBatch()
  local vendor = ES:VendorSellPrice(kit)
  expect(vendor and vendor > 0, "el kit no tiene precio de vendedor: la prueba no prueba nada")
  local e
  for _, idea in ipairs(Ideas().ideas) do if idea.e.itemID == kit then e = idea.e end end
  e = expect(e, "el kit no sale en Ganar dinero")
  if not e then return end
  expect_eq(ES.Earn.DepositHours(), 24, "horas de las subastas del lote")
  expect_eq(ES.Assistant.BatchHours(), 24, "horas a las que anuncia el asistente")
  local deposit = ES.Planner.AuctionCosts(vendor, { hours = 24, neutral = ES:IsNeutralAH() })
  expect_near(e.deposit, deposit, 0.01, "depósito de 24 h")
  expect_near(e.ahNet, e.ahPrice * (1 - e.cut), 0.01, "lo que te queda: el depósito no se resta (se devuelve al vender)")
end, { state = "full" })

---------------------------------------------------------------------------
-- Precio de 24 h (openspec realistic-earn-sale-price). Discord (12-12): «de ~17g
-- proyectados me quedarán menos de 5g»: el lote contaba con el mínimo de ahora y, al
-- anunciar, undercuts hasta el precio de siempre. Antes el precio habitual solo entraba
-- si el mínimo pasaba de 1,5 veces; ahora entra siempre (Market.P24_BAND)
---------------------------------------------------------------------------
local function KitIdea()
  for _, i in ipairs(Ideas().ideas) do if i.e.id == 2152 then return i end end
end

-- Con el precio habitual del kit puesto a mano (`ref`: tus escaneos; `tsm`: venta media de TSM)
local function WithUsual(kit, ref, tsm, fn)
  local M = ES.Market
  local savedRef, savedTSM = M.ReferencePrice, M.TSMDemand
  M.ReferencePrice = function(self, itemID) if itemID == kit and ref then return ref, 3, 0 end return savedRef(self, itemID) end
  M.TSMDemand = function(self, itemID) if itemID == kit and tsm then return { rate = 0.5, sold = 10, avg = tsm } end return savedTSM(self, itemID) end
  local ok, err = pcall(fn)
  M.ReferencePrice, M.TSMDemand = savedRef, savedTSM
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end

test("precio de 24 h: el mínimo un 40% por encima de lo habitual no se cuenta entero (Discord)", function()
  local kit = KitBatch()
  SetPrice(kit, 1400, 40)
  WithUsual(kit, 1000, nil, function()
    local idea = expect(KitIdea(), "el kit no sale en Ganar dinero")
    if not idea then return end
    expect_eq(idea.price, 1000, "se cuenta con el precio habitual, no con la más barata de ahora (1400)")
    expect_eq(idea.priceSource, "history", "de dónde sale")
    expect(idea.priceCut, "no dice que ahora está más caro de lo habitual")
    local e = idea.e
    expect_near(idea.sale, 1000 * 0.95, 0.01, "venta prudente por fabricación")
    expect(idea.saleNow > idea.sale, "al precio de ahora tendría que dejar más")
    expect(idea.lotProfitNow and idea.lotProfitNow > idea.lotProfit, "sin rango: %s / %s", tostring(idea.lotProfitNow), tostring(idea.lotProfit))
  end)
end, { state = "full" })

test("precio de 24 h: con TSM manda su venta media; por debajo de lo habitual, se iguala la más barata", function()
  local kit = KitBatch()
  SetPrice(kit, 1400, 40)
  WithUsual(kit, 1000, 900, function()
    local idea = expect(KitIdea(), "el kit no sale en Ganar dinero")
    if not idea then return end
    expect_eq(idea.price, 900, "la venta media de TSM manda sobre tus escaneos")
    expect_eq(idea.priceSource, "tsm", "de dónde sale")
  end)
  SetPrice(kit, 800, 40)
  WithUsual(kit, 1000, nil, function()
    local idea = expect(KitIdea(), "el kit no sale en Ganar dinero")
    if not idea then return end
    expect_eq(idea.price, 800, "más barato que lo habitual: igualar a la más barata (nadie compra la tuya más cara)")
  end)
  -- Por encima de lo habitual, pero dentro de la banda (5%): el mínimo de ahora
  SetPrice(kit, 1040, 40)
  WithUsual(kit, 1000, nil, function()
    local idea = expect(KitIdea(), "el kit no sale en Ganar dinero")
    if idea then expect_eq(idea.price, 1040, "dentro de la banda: igual que la más barata, sin rebajar 1 cobre") end
  end)
end, { state = "full" })

-- Discord 21-12: filas «good» (0.78.0) u «ojo» (0.80.5) en «Con beneficio pero las alertas
-- dicen evitar», sin decir por qué. Van ahí por TSM (poca demanda en la región) aunque el
-- veredicto de las señales no sea «evitar»: la fila y el tooltip dicen el motivo
test("evitada solo por TSM: la fila dice el motivo, no el veredicto (Discord)", function()
  local kit = KitBatch()
  local M = ES.Market
  local saved = M.TSMDemand
  M.TSMDemand = function(self, itemID) if itemID == kit then return { rate = 0.01, sold = 0.2 } end return saved(self, itemID) end
  local ok, err = pcall(function()
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    ES.Earn:Clear()
    local res = ES.Earn:Ideas()
    local idea
    for _, i in ipairs(res.avoided) do if i.e.itemID == kit then idea = i end end
    expect(idea and idea.tsmAvoid and idea.verdict ~= "avoid", "el kit no va a «alertas dicen evitar» solo por TSM: la prueba no prueba nada")
    if not idea then return end
    OpenPage("money")
    ES:RenderEarn()
    local row
    for _, r in ipairs(ES.earnPage.rows or {}) do
      if r:IsShown() and r.item == kit then row = r end
    end
    expect(row, "no sale la fila del kit en la pestaña")
    if not row then return end
    local sub = tostring(row.sub:GetText())
    expect(sub:find(ES.L["TSM: poca demanda"], 1, true), "la fila no dice el motivo: %s", sub)
    expect(not sub:find(M.LABELS[idea.verdict], 1, true), "la fila dice %q en una sección de evitar: %s", M.LABELS[idea.verdict], sub)
    local _, long = ES.UI.EarnTSMReason(idea)
    expect(long and long:find(M.Dec(0.2), 1, true), "el tooltip no dice cuántos se venden al día: %s", tostring(long))
  end)
  M.TSMDemand = saved
  ES.db.earnMinProfit = nil
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

-- Bruno 21-12: el + de una fila de «alertas dicen evitar» la mete en el lote, como en «Más
-- opciones»; el - por debajo de 1 la devuelve a su sección
test("«alertas dicen evitar»: el + la mete en el lote y el - la devuelve (Bruno 21-12)", function()
  local kit = KitBatch()
  local M = ES.Market
  local saved = M.TSMDemand
  M.TSMDemand = function(self, itemID) if itemID == kit then return { rate = 0.01, sold = 0.2 } end return saved(self, itemID) end
  local ok, err = pcall(function()
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    ES.db.earnQty = nil
    ES.Earn:Clear()
    local function Find(list) for _, i in ipairs(list) do if i.e.itemID == kit then return i end end end
    OpenPage("money")
    ES:RenderEarn()
    local row
    for _, r in ipairs(ES.earnPage.rows or {}) do if r:IsShown() and r.item == kit then row = r end end
    expect(Find(ES.Earn:Ideas().avoided), "el kit no va a «alertas dicen evitar»: la prueba no prueba nada")
    expect(row and row.onStep, "la fila de «evitar» no tiene +")
    if not (row and row.onStep) then return end
    row.onStep(1)
    local res = ES.Earn:Ideas()
    local idea = Find(res.batch)
    expect(idea, "con el + no entra en el lote")
    expect(not Find(res.avoided), "con el + sigue en «evitar»")
    if not idea then return end
    expect(idea.forced and idea.custom, "no queda como metida por ti")
    expect_eq(idea.crafts, 1, "el primer + es una fabricación")
    ES.Earn.StepQuantity(idea, 1)
    idea = Find(ES.Earn:Ideas().batch)
    expect(idea and idea.crafts == 2, "el + en el lote no sube a 2")
    if not idea then return end
    ES.Earn.StepQuantity(idea, -1)
    idea = Find(ES.Earn:Ideas().batch)
    expect(idea and idea.crafts == 1, "el - de 2 la saca del lote en vez de bajar a 1")
    if not idea then return end
    ES.Earn.StepQuantity(idea, -1)
    res = ES.Earn:Ideas()
    expect(not Find(res.batch) and Find(res.avoided), "el - por debajo de 1 no la devuelve a «evitar»")
  end)
  M.TSMDemand = saved
  ES.db.earnMinProfit, ES.db.earnQty = nil, nil
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

-- Bruno 21-12: el depósito se devuelve al vender, así que en Ganar dinero es un riesgo y no
-- un coste (Discord: Turtle Scale Gloves, ~21s de depósito por guante, fuera del lote)
test("el depósito no se resta del beneficio de Ganar dinero (se devuelve al vender)", function()
  local kit = KitBatch()
  -- Lo que vale mucho en el vendedor: con el depósito restado perdería dinero
  local e = { sellWhere = "ah", itemID = kit, ahMin = 1000, cut = 0.05, deposit = 500, vendor = 15, qty = 1, cost = 600 }
  local p = ES.Earn.Pricing(e)
  expect(p, "sin precio")
  if not p then return end
  expect_near(p.low, 950, 0.01, "lo que te queda por unidad: el precio menos la comisión")
  expect_near(p.profit, 350, 0.01, "beneficio por fabricación (con el depósito restado serían -150)")
  expect_eq(p.sellWhere, "ah", "se vende en la AH")
  -- Lo mismo en las entradas de las recetas (Planner:RecipeMarket con depositRisk)
  local idea
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == kit then idea = i end end
  expect(idea and idea.e.deposit > 0, "el kit no tiene depósito: la prueba no prueba nada")
  if idea then expect_near(idea.e.ahNet, idea.e.ahPrice * (1 - idea.e.cut), 0.01, "el neto de la receta resta el depósito") end
end, { state = "full" })

-- Bruno 21-12: «Earn.lua:703: attempt to call a nil value» en StationName, 17 veces, al
-- pasar el ratón por una receta con estación. Forever no tiene GetItemInfo global (es un
-- cliente moderno): C_Item.GetItemInfo
test("nombre de la estación sin GetItemInfo global (cliente de Forever)", function()
  local D = ES.Data
  local id, focus
  for rid, f in pairs(D.StationRecipes or {}) do
    if D.Stations and D.Stations[f] and D.Stations[f].item then id, focus = rid, f break end
  end
  expect(id, "ninguna receta con estación con objeto: la prueba no prueba nada")
  if not id then return end
  local savedGet, savedC = rawget(_G, "GetItemInfo"), rawget(_G, "C_Item")
  rawset(_G, "GetItemInfo", nil)
  rawset(_G, "C_Item", { GetItemInfo = function(item) return "Estación " .. item end })
  local ok, name = pcall(ES.Earn.StationName, nil, id)
  rawset(_G, "GetItemInfo", savedGet)
  rawset(_G, "C_Item", savedC)
  expect(ok, "error sin GetItemInfo global: %s", tostring(name))
  if ok then expect_eq(name, "Estación " .. D.Stations[focus].item, "el nombre, de C_Item.GetItemInfo") end
end)

-- Líneas que un tooltip añade (AddLine y AddDoubleLine, la izquierda y la derecha juntas)
local function TipLines(fn)
  local lines = {}
  local add, double = GameTooltip.AddLine, GameTooltip.AddDoubleLine
  GameTooltip.AddLine = function(_, t) lines[#lines + 1] = tostring(t) end
  GameTooltip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. " | " .. tostring(b) end
  local ok, err = pcall(fn)
  GameTooltip.AddLine, GameTooltip.AddDoubleLine = add, double
  if not ok then error(err, 0) end
  return table.concat(lines, "\n")
end

-- CurseForge pedía «un 10% de rentabilidad»; Bruno 21-12: sin opción, el % en el tooltip
test("la rentabilidad de cada línea del lote sale en su fila y en su tooltip", function()
  local kit = KitBatch()
  local idea
  for _, i in ipairs(Ideas().batch) do if i.e.itemID == kit then idea = i end end
  expect(idea and idea.invest > 0, "el kit no sale en el lote: la prueba no prueba nada")
  if not idea then return end
  local tip = TipLines(function() ES.EarnIdeaTooltip(idea)({}) end)
  local want = ES.L["Rentabilidad"] .. " | " .. string.format("%d%%", math.floor(idea.profit / idea.invest * 100 + 0.5))
  expect(tip:find(want, 1, true), "el tooltip no dice %q:\n%s", want, tip)
  -- Y en la propia fila, junto al beneficio (Bruno 21-12: en el tooltip quedaba escondida)
  local pct = string.format("%d%%", math.floor(idea.profit / idea.invest * 100 + 0.5))
  OpenPage("money")
  ES:RenderEarn()
  local row
  for _, r in ipairs(ES.earnPage.rows or {}) do
    if r:IsShown() and r.item == kit and r.value:GetText() ~= "" then row = r break end
  end
  expect(row, "no sale la fila del kit en la pestaña")
  if row then
    local v = tostring(row.value:GetText())
    expect(v:find(ES.UI.Signed(-(idea.lotProfit or idea.profit)), 1, true), "la fila no dice el beneficio: %s", v)
    expect(v:find(ES.SEP .. pct, 1, true), "la fila no dice la rentabilidad %s: %s", pct, v)
  end
end, { state = "full" })

-- Bruno 21-12: «Tus recetas» se quitó por los tirones y Psykaos no sabía por qué sus Turtle
-- Scale Gloves no salían. Con la profesión abierta, el tooltip de lo que fabrica una receta
-- que sabes dice qué hace Ganar dinero con ella, una receta cada vez
test("con la profesión abierta, el tooltip dice por qué una receta no sale en Ganar dinero", function()
  local kit = KitBatch()
  local L = ES.L
  local Craft = ES.CraftWindow
  local savedOpen = Craft.ProfessionOpen
  local function Why() return ES.Earn.WhyText(kit) or "" end
  local ok, err = pcall(function()
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    ES.Earn:Clear()
    expect(Why():find(L["En el lote de hoy: %d× (%s)."]:match("^[^:]+"), 1, true), "en el lote: %s", Why())
    -- No llega al mínimo
    ES.db.earnMinProfit = 200000
    ES.Earn:Clear()
    expect(Why():find(L["Deja %s (%s) por fabricación y pides %s (%s): no entra en el lote."]:match("^%S+"), 1, true) and Why():find(ES.Money(200000), 1, true),
      "por debajo del mínimo: %s", Why())
    -- Sin beneficio
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    SetPrice(kit, 20, 40)
    ES.Earn:Clear()
    expect_eq(Why(), L["No da beneficio al precio habitual de 24 h."], "a 20c el kit")
    SetPrice(kit, 1000, 40)
    -- Quitada con la ✕
    ES.Earn.SetHidden(2152, true)
    expect_eq(Why(), L["La quitaste de Ganar dinero (se recupera al final de la pestaña)."], "quitada")
    ES.Earn.SetHidden(2152, false)
    -- El tooltip: solo con la profesión abierta; por el objeto y por la receta
    Craft.ProfessionOpen = function() return false end
    expect(not ES.UI.EarnWhyTooltip(GameTooltip, kit), "con la profesión cerrada, el tooltip también lo dice")
    Craft.ProfessionOpen = function() return true end
    ES.Earn:Clear()
    local tip = TipLines(function() ES.UI.EarnWhyTooltip(GameTooltip, kit) end)
    expect(tip:find(L["Ganar dinero: "], 1, true), "el tooltip del objeto no dice nada de Ganar dinero: %s", tip)
    tip = TipLines(function() ES.UI.EarnWhyTooltip(GameTooltip, 2152, true) end)
    expect(tip:find(L["Ganar dinero: "], 1, true), "el tooltip de la receta no dice nada de Ganar dinero: %s", tip)
    expect(not ES.Earn.WhyText(2934), "un material que no fabricas dice algo: %s", tostring(ES.Earn.WhyText(2934)))
  end)
  Craft.ProfessionOpen = savedOpen
  ES.db.earnMinProfit = nil
  ES.Earn.SetHidden(2152, false)
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

test("margen fino: con un 10% menos de precio la línea ya no deja nada", function()
  local kit = KitBatch()
  SetPrice(kit, 1000, 40)
  local idea = expect(KitIdea(), "el kit no sale en Ganar dinero")
  if not idea then return end
  expect(not idea.thin, "con el mínimo de 1c no es margen fino")
  -- El kit a un precio que deja un 5% sobre lo que cuesta: con un 10% menos, pierde
  SetPrice(2318, 6000, 500)
  SetPrice(kit, math.ceil(6000 * 1.05 / 0.95), 40)
  ES.Earn:Clear()
  idea = expect(KitIdea(), "con un 5% de margen el kit ya no sale")
  if not idea then return end
  local units = idea.crafts + (idea.made or 0)
  local at90 = idea.lotProfit - (idea.sale - idea.sale90) * units
  expect(at90 < 0 and idea.lotProfit > 0, "deja %s y con un 10%% menos %s: la prueba no prueba nada", tostring(idea.lotProfit), tostring(at90))
  expect(idea.thin, "deja %s y con un 10%% menos %s: no avisa de margen fino", tostring(idea.lotProfit), tostring(at90))
  expect(idea.score < idea.profit, "el margen fino no puntúa como «ojo»")
end, { state = "full" })

test("anunciar con el precio en vivo: cuándo igualar, cuándo esperar y cuándo preguntar", function()
  local D = ES.Earn.LiveDecision
  local function Check(planned, live, price, dip, what)
    local p, d = D(planned, live)
    expect_eq(p, price, what .. ": precio")
    expect_eq(d and true or false, dip, what .. ": ¿pregunta?")
  end
  Check(1000, nil, 1000, false, "sin precio en vivo")
  Check(1000, false, 1000, false, "nadie más lo vende")
  Check(1000, 1200, 1200, false, "hay hueco por encima: hasta la más barata, sin rebajar 1 cobre")
  Check(1000, 980, 980, false, "un poco por debajo: igualar, sin rebajar 1 cobre")
  Check(1000, 700, 1000, true, "hundido: tu precio y pregunta")
end)

-- (el flujo entero, en posting.lua: aquí, que la línea va por él con su precio y 24 h)
test("anunciar una línea del lote: por el mismo camino que los demás sitios, igualando y 24 h", function()
  local kit = KitBatch()
  SetPrice(kit, 1000, 40)
  local bl = { itemID = kit, price = 999, sellWhere = "ah" }
  local saved = { ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH }
  local live, posted = 1100, nil
  BAGS[kit], ES.ahOpen = 5, true
  ES.CanLiveSearch = function() return true end
  ES.LiveMinPrice = function(_, itemID, cb) cb(live) end
  ES.Ledger.PostOnAH = function(_, itemID, n, unit, hours) posted = { unit = unit, hours = hours, n = n } end
  local ok, err = pcall(function()
    -- Hay hueco por encima de lo que contabas, lo han hundido, o la AH no contesta
    for _, c in ipairs({ { 1100, 1100 }, { 600, 600 }, { nil, 1000 } }) do
      live, posted = c[1], nil
      ES.Earn.ClearLive()
      ES.AuctionSell.ResetAutoCheck()
      expect_eq(ES.Earn.PostBatchLine(bl, 5), "ask", "primer clic")
      expect(not posted, "el primer clic ya anuncia (el juego pide otro clic tuyo para anunciar)")
      NOW = NOW + 1
      expect_eq(ES.Earn.PostBatchLine(bl, 5), "post", "segundo clic")
      expect_eq(posted and posted.unit, c[2], "precio con la más barata a " .. tostring(c[1]))
      expect_eq(posted and posted.hours, 24, "duración")
    end
  end)
  ES.AuctionSell.ResetAutoCheck()
  ES.CanLiveSearch, ES.LiveMinPrice, ES.Ledger.PostOnAH = unpack(saved)
  BAGS[kit], ES.ahOpen = nil, nil
  ES.Earn.ClearLive()
  if not ok then error(err, 0) end
end, { state = "full" })

---------------------------------------------------------------------------
-- Solo recetas que aguantan, paga hasta, cifra grande y barra por fila (openspec
-- earn-hold-up-and-hierarchy)
---------------------------------------------------------------------------
local LEATHER = 2318

-- Con los precios habituales (Market:ReferencePrice: mediana de tus últimos días) puestos a
-- mano: refs[itemID] = cobre, o false (sin historial)
local function WithRefs(refs, fn)
  local M = ES.Market
  local saved = M.ReferencePrice
  M.ReferencePrice = function(self, itemID)
    if refs[itemID] ~= nil then
      if refs[itemID] then return refs[itemID], 3, 0 end
      return nil
    end
    return saved(self, itemID)
  end
  ES.Earn:Clear()
  local ok, err = pcall(fn)
  M.ReferencePrice = saved
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end

local function KitIn(list)
  for _, i in ipairs(list or {}) do if i.e.id == 2152 then return i end end
end

test("aguanta: un material barato solo hoy deja la receta fuera del lote y en Más opciones", function()
  local kit = KitBatch()
  -- La piel, hoy a 25c; lo habitual, 20s: con eso el kit (a ~10s) pierde
  WithRefs({ [kit] = 1000, [LEATHER] = 2000 }, function()
    local res = Ideas()
    local idea = expect(KitIn(res.ideas), "el kit no sale en Ganar dinero (con los precios de ahora sí da beneficio)")
    if not idea then return end
    expect(idea.shaky, "no dice que el kit no aguanta con los precios habituales")
    expect(not KitIn(res.batch), "el kit entra en el lote aunque solo da beneficio con la piel de hoy")
    expect(not idea.inBatch and ES.Earn.MeetsMin(idea), "el kit no saldría en «Más opciones con beneficio»")
    -- Y en la página, en «Más opciones», sin texto nuevo
    OpenPage("money")
    ES:RenderEarn()
    local inMore
    for _, r in ipairs(ES.earnPage.rows) do
      if r:IsShown() and r.item == kit then inMore = true end
    end
    expect(inMore, "el kit no sale en ninguna fila de Ganar dinero")
  end)
  -- Con la piel habitual también barata, aguanta y entra
  WithRefs({ [kit] = 1000, [LEATHER] = 30 }, function()
    local res = Ideas()
    local idea = expect(KitIn(res.batch), "con la piel habitual a 30c el kit no entra en el lote")
    if idea then expect(not idea.shaky, "dice que no aguanta con todo barato") end
  end)
  -- Sin historial del kit (escaneo de un día): como antes
  WithRefs({ [kit] = false, [LEATHER] = 2000 }, function()
    expect(KitIn(Ideas().batch), "sin historial del kit, el kit ya no entra en el lote (tendría que ser como antes)")
  end)
end, { state = "full" })

-- Bruno (15-12): una receta de «Más opciones» se mete a mano en el lote con el + de su
-- fila (sin botón nuevo); el - no hace nada (aún no está en el lote)
test("más opciones: el + de la fila mete la receta en el lote", function()
  local kit = KitBatch()
  WithRefs({ [kit] = 1000, [LEATHER] = 2000 }, function()
    ES.db.earnQty = {}
    local idea = KitIn(Ideas().ideas)
    if not expect(idea and not idea.inBatch, "el kit no está en «Más opciones»: la prueba no prueba nada") then return end
    OpenPage("money")
    ES:RenderEarn()
    local row
    for _, r in ipairs(ES.earnPage.rows) do
      if r:IsShown() and r.item == kit then row = r end
    end
    row = expect(row, "el kit no sale en ninguna fila")
    if not row then return end
    expect(row.onStep, "la fila de «Más opciones» no tiene + para meterla en el lote")
    if not row.onStep then return end
    row.onStep(-1)
    expect(not KitIn(Ideas().batch), "el menos mete la receta en el lote")
    row.onStep(1)
    local inBatch = KitIn(Ideas().batch)
    expect(inBatch and inBatch.custom, "el + no mete el kit en el lote")
  end)
  ES.db.earnQty = {}
  ES.Earn:Clear()
end, { state = "full" })

test("aguanta: el producto vendido a su precio habitual también tiene que dejar el mínimo", function()
  local kit = KitBatch()
  local e
  WithRefs({ [kit] = 1000, [LEATHER] = 25 }, function()
    local idea = KitIn(Ideas().ideas)
    e = idea and idea.e
    expect(e and ES.Earn.HoldsUp(e), "el kit con todo a su precio de siempre no aguanta")
  end)
  if not e then return end
  -- Lo habitual del kit, 30c: con la piel a 25c no deja ni el margen
  WithRefs({ [kit] = 30 }, function()
    expect(not ES.Earn.HoldsUp(e), "vendido a 30c (lo habitual) con la piel a 25c, dice que aguanta")
  end)
end, { state = "full" })

---------------------------------------------------------------------------
-- Lo habitual, con días frescos (openspec earn-fresh-usual-price; Bruno 25-12: tras 5 días sin
-- escanear, «lo habitual» era de hace una semana y dejaba fuera recetas buenas)
---------------------------------------------------------------------------
-- Tu historial: { { hace días, { [itemID] = { precio, unidades } } }, ... } de más viejo a más nuevo, y los
-- días de la app (los tres últimos completos) con `app` = { [itemID] = precio }
local function WithDays(scans, app, fn)
  local key = ES:RealmKey()
  local savedHistory, savedTrack, savedApp = ES.db.history[key], ES.db.track, CraftersJournalPrices
  local entries = {}
  for _, s in ipairs(scans) do
    local snap = ";"
    for id, p in pairs(s[2]) do snap = snap .. id .. ":" .. p[1] .. ":" .. p[1] .. "::" .. p[2] .. ";" end
    entries[#entries + 1] = { time = NOW - s[1] * 86400, snap = snap }
  end
  ES.db.history[key] = entries
  if app then
    local today, text = math.floor(NOW / 86400), ";"
    for id, price in pairs(app) do
      text = text .. id .. "=" .. (today - 3) .. ":" .. price .. "," .. (today - 2) .. ":" .. price .. "," .. (today - 1) .. ":" .. price .. ";"
    end
    CraftersJournalPrices = { v = 1, region = "eu", generated = NOW, houses = { [key] = { time = NOW - 60, total = 0, items = ";", history = text } } }
  else
    CraftersJournalPrices = nil
  end
  local function Reindex()
    ES.Market:Index()
    RunTimers()
    ES.Earn:Clear()
  end
  Reindex()
  local ok, err = pcall(fn)
  ES.db.history[key], ES.db.track, CraftersJournalPrices = savedHistory, savedTrack, savedApp
  Reindex()
  if not ok then error(err, 0) end
end

test("lo habitual: los días que no escaneaste salen de la app y la receta entra en el lote", function()
  local kit = KitBatch()
  local old = { [LEATHER] = { 2000, 500 }, [kit] = { 1000, 40 } }
  local now = { [LEATHER] = { 25, 500 }, [kit] = { 1000, 40 } }
  local scans = { { 6, old }, { 5, old }, { 0, now } }
  -- Sin la app: la piel, a lo de hace 5 días, y el kit no aguanta
  WithDays(scans, nil, function()
    expect_eq(ES.Market:ReferencePrice(LEATHER), 2000, "sin la app, tus escaneos de hace 5 y 6 días")
    local idea = expect(KitIn(Ideas().ideas), "el kit no sale en Ganar dinero")
    expect(idea and idea.shaky, "el kit aguanta sin la app: la prueba no prueba nada")
  end)
  -- Con la app: la piel lleva tres días a 25c
  WithDays(scans, { [LEATHER] = 25, [kit] = 1000 }, function()
    local ref, days = ES.Market:ReferencePrice(LEATHER)
    expect_eq(ref, 25, "no cuenta los días de la app")
    expect_eq(days, 3, "días usados")
    local idea = expect(KitIn(Ideas().ideas), "el kit no sale en Ganar dinero")
    expect(idea and not idea.shaky and idea.inBatch, "el kit se queda fuera por un precio de hace 5 días")
  end)
end, { state = "full" })

test("lo habitual: el día que escaneaste manda tu precio, no el de la app", function()
  local kit = KitBatch()
  local mine = { [kit] = { 900, 40 } }
  WithDays({ { 3, mine }, { 2, mine }, { 1, mine }, { 0, mine } }, { [kit] = 100 }, function()
    expect_eq(ES.Market:ReferencePrice(kit), 900, "la app pisa tus escaneos")
  end)
end, { state = "full" })

test("más oferta: una foto de hace 5 días no cuenta como si fuera de ayer", function()
  local kit = KitBatch()
  local few, many = { [kit] = { 1000, 40 } }, { [kit] = { 1000, 400 } }
  WithDays({ { 2, few }, { 0, many } }, nil, function()
    expect(ES.Market:Signals(kit).supply.flag, "de 40 a 400 en 2 días y no avisa: la prueba no prueba nada")
  end)
  WithDays({ { 5, few }, { 0, many } }, nil, function()
    expect(not ES.Market:Signals(kit).supply.flag, "avisa de más oferta comparando con hace 5 días")
  end)
end, { state = "full" })

-- Earth to Life (61g la receta) se proponía por +4g 56s sabiendo Arcanite, que deja 11g con el
-- mismo enfriamiento
for _, case in ipairs({ { "la que sabes deja más", 30000, 20000, false }, { "la que sabes deja menos", 20000, 30000, true } }) do
  test("enfriamiento compartido: aprender otra transmutación, solo si deja más (" .. case[1] .. ")", function()
    local EARTH_TO_LIFE = 17566
    local A = ES.Data.Alchemy.recipes
    SKILLS[ES.Data.Alchemy.skillLine] = { 300, 300 }
    KNOWN_SPELLS[ARCANITE], KNOWN_SPELLS[EARTH_TO_LIFE] = true, nil
    for _, id in ipairs({ ARCANITE, EARTH_TO_LIFE }) do
      for _, m in ipairs(A[id].r) do SetPrice(m[1], 100, 500) end
    end
    SetPrice(A[ARCANITE].out[1], case[2], 40)
    SetPrice(A[EARTH_TO_LIFE].out[1], case[3], 40)
    SetPrice(A[EARTH_TO_LIFE].scroll, 50000, 5)
    ES.Earn.ResetCooldownRecipes()
    local found = false
    for _, i in ipairs(Ideas().learnable) do if i.e.id == EARTH_TO_LIFE then found = true end end
    expect_eq(found, case[4], "¿propone aprender Earth to Life?")
  end, { state = "full" })
end

test("arriesgada: la que no aguanta lo dice en la fila y en el tooltip", function()
  local kit = KitBatch()
  WithRefs({ [kit] = 1000, [LEATHER] = 2000 }, function()
    local idea = expect(KitIn(Ideas().ideas), "el kit no sale en Ganar dinero")
    if not idea then return end
    expect(idea.shaky and not idea.inBatch, "el kit aguanta: la prueba no prueba nada")
    OpenPage("money")
    expect(AllText():find(ES.L[" · arriesgada"], 1, true), "la fila no dice que es arriesgada")
    local said
    local saved = GameTooltip.AddLine
    GameTooltip.AddLine = function(self, text, ...)
      if text == ES.L["Arriesgada: hoy da beneficio, pero con los precios de los últimos días no. Por eso no entra en el lote."] then said = true end
      return saved(self, text, ...)
    end
    local ok, err = pcall(ES.EarnIdeaTooltip(idea), CreateFrame("Frame"))
    GameTooltip.AddLine = saved
    if not ok then error(err, 0) end
    expect(said, "el tooltip no dice por qué no entra en el lote")
  end)
end, { state = "full" })

---------------------------------------------------------------------------
-- Todo lo que da beneficio se ve (openspec earn-show-all-profit; Bruno 25-12: «todo lo que dé profit»)
---------------------------------------------------------------------------
test("todo lo que gana: la que no llega al retorno mínimo sale en su sección, dice por qué y su + la mete en el lote", function()
  SetPrice(2318, 6000, 500)
  local kit = KitBatch()
  SetPrice(2318, 6000, 500)
  SetPrice(kit, 100000, 40)
  local cost = KitIn(Ideas().ideas).e.cost
  SetPrice(kit, math.ceil(cost * 1.03 / 0.95), 40)
  WithRefs({ [kit] = false, [LEATHER] = false }, function()
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 15
    ES.Earn:Clear()
    local res = ES.Earn:Ideas()
    expect(not KitIn(res.ideas), "deja un 3% y entra como las demás: la prueba no prueba nada")
    local idea = expect(KitIn(res.small), "da beneficio y no sale en ningún sitio")
    if not idea then return end
    expect_eq(idea.small, "min", "motivo")
    expect(not idea.shaky, "sin historial no es arriesgada")
    local why = tostring(ES.Earn.WhyText(kit))
    expect(why:find("15%", 1, true) and (why:find("(3%)", 1, true) or why:find("(2%)", 1, true)), "el tooltip del objeto dice: %s", why)
    OpenPage("money")
    expect(AllText():find(ES.L["También dan beneficio (poco o arriesgado)"], 1, true), "no sale la sección")
    -- El + la mete en el lote
    local line = ES.UI.EarnIdeaLine(idea, true)
    expect(line.onStep, "la fila no tiene +")
    if line.onStep then line.onStep(1) end
    res = ES.Earn:Ideas()
    expect(KitIn(res.batch), "el + no la mete en el lote")
    expect(not KitIn(res.small), "sale en el lote y en «También dan beneficio»")
  end)
  ES.Earn:Clear()
end, { state = "full" })

test("todo lo que gana: la que no llega a tu mínimo se ve, y no cambia el lote", function()
  local kit = KitBatch()
  WithRefs({ [kit] = false, [LEATHER] = false }, function()
    expect(KitIn(Ideas().batch), "el kit no está en el lote con el mínimo a 1c: la prueba no prueba nada")
    ES.db.earnMinProfit = 100000000
    ES.Earn:Clear()
    local res = ES.Earn:Ideas()
    expect_eq(#res.batch, 0, "recetas en el lote por debajo del mínimo")
    local idea = expect(KitIn(res.small), "da beneficio y no sale en ningún sitio")
    expect(idea and idea.small == "min", "motivo: %s", tostring(idea and idea.small))
  end)
end, { state = "full" })

test("todo lo que gana: la que solo gana al precio de ahora sale marcada, la última y sin +", function()
  local kit = KitBatch()
  -- (hoy a 10s; lo habitual, 7s, y la piel a 7s50: a 24 h pierde)
  SetPrice(2318, 750, 500)
  WithUsual(kit, 700, nil, function()
    local res = Ideas()
    expect(not KitIn(res.ideas), "entra como las demás: la prueba no prueba nada")
    local idea = expect(KitIn(res.small), "gana al precio de ahora y no sale en ningún sitio")
    if not idea then return end
    expect(idea.shaky and idea.nowOnly, "no la marca como arriesgada")
    local risky = false
    for _, i in ipairs(res.small) do
      if i.shaky then risky = true else expect(not risky, "una segura detrás de una arriesgada") end
    end
    local line = ES.UI.EarnIdeaLine(idea, true)
    expect(line.sub:find(ES.L[" · arriesgada"], 1, true), "la fila no dice que es arriesgada: %s", tostring(line.sub))
    expect(not line.onStep, "lleva + aunque a 24 h pierde")
  end)
end, { state = "full" })

test("todo lo que gana: cada receta sabida con beneficio sale en alguna sección, y en una sola", function()
  KitBatch()
  local all, orig = {}, ES.Planner.RecipeMarket
  ES.Planner.RecipeMarket = function(self, ...)
    local a, b, c = orig(self, ...)
    all[#all + 1] = a
    return a, b, c
  end
  ES.db.earnMinProfit, ES.db.earnMinPct = 1000, 15
  ES.Earn:Clear()
  local ok, res = pcall(ES.Earn.Ideas, ES.Earn)
  ES.Planner.RecipeMarket = orig
  if not ok then error(res, 0) end
  local seen = {}
  local function Add(list, keep)
    for _, i in ipairs(list) do if not keep or keep(i) then seen[i.e.id] = (seen[i.e.id] or 0) + 1 end end
  end
  Add(res.ideas, function(i) return i.inBatch or i.sharedWith or ES.Earn.MeetsMin(i) end)
  Add(res.avoided) Add(res.vendor) Add(res.small)
  local n = 0
  for _, list in ipairs(all) do
    for _, e in ipairs(list) do
      local p = e.learnSource == "known" and e.cost and e.profit and (ES.Earn.Pricing(e) or { profit = e.profit })
      if p and p.profit >= 100 and not ES.Planner.Cooldown(e.recipe, e.id) and not ES.Earn.IsHidden(e.id) then
        n = n + 1
        expect_eq(seen[e.id], 1, "veces que sale " .. tostring(e.recipe.name))
      end
    end
  end
  expect(n > 3, "solo %d recetas con beneficio: la prueba no prueba nada", n)
  note("%d recetas con beneficio", n)
end, { state = "full" })


-- Bruno 25-12: «invertir 109g y un retorno de 15g, con más de 60 crafteos: nadie va a hacer esto»
test("mínimos: muchas fabricaciones de poco beneficio no entran aunque juntas pasen del mínimo", function()
  local kit = KitBatch()
  WithRefs({ [kit] = false, [LEATHER] = false }, function()
    local idea = expect(KitIn(Ideas().batch), "el kit no está en el lote sin mínimos: la prueba no prueba nada")
    if not idea then return end
    local n = idea.crafts + (idea.made or 0)
    local all = ES.Earn.LineValue(idea)
    expect(n > 1, "una sola fabricación: la prueba no prueba nada")
    -- (un mínimo que pasan todas juntas, pero no cada una)
    ES.db.earnMinProfit, ES.db.earnMinPct = math.floor(all / n) + 1, 0
    expect(all >= ES.db.earnMinProfit, "el mínimo pasa de lo que deja la línea: la prueba no prueba nada")
    ES.Earn:Clear()
    local res = ES.Earn:Ideas()
    expect(not KitIn(res.batch), "%d fabricaciones a %s cada una entran con un mínimo de %s", n, ES.Money(math.floor(all / n)), ES.Money(ES.db.earnMinProfit))
    expect(KitIn(res.small), "tampoco sale debajo")
  end)
  ES.db.earnMinProfit, ES.db.earnMinPct = nil, nil
  ES.Earn:Clear()
end, { state = "full" })

test("paga hasta: cada material de la AH del lote lleva el precio más alto que deja el mínimo", function()
  KitBatch()
  local res = Ideas()
  local idea = expect(KitIn(res.batch), "el kit no está en el lote")
  if not idea then return end
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = batch and KitLine(batch)
  if not line then return end
  local b = line.buy[1]
  expect_eq(b.itemID, LEATHER, "material")
  -- A mano: la piel puede subir hasta que el coste por fabricación (solo piel: 1 por kit)
  -- deje el margen del 10% (y 5c) sobre la venta prudente
  local S = idea.sale
  local m = ES.Earn.Margin()
  local want = math.floor(math.min(S / (1 + m), S - 5))
  expect_eq(b.max, want, "paga hasta (venta prudente por fabricación %s)", tostring(S))
  expect(b.max > b.unit, "el tope %s no pasa del precio de ahora %s", tostring(b.max), tostring(b.unit))
  expect(S - b.max >= b.max * m - 1e-6, "a ese precio ya no deja el margen")
  -- La lista del lote lo lleva (solo en el tooltip de la Lista de compra): el más bajo de
  -- las líneas que piden la piel (así ninguna baja del mínimo)
  local function ListMax()
    local list = ES.Shopping.BatchList()
    for _, x in ipairs(list and list.items or {}) do if x.itemID == LEATHER then return x.max end end
  end
  local lowest
  for _, l in ipairs(batch.lines) do
    for _, x in ipairs(l.buy) do
      if x.itemID == LEATHER and x.max and ES.Earn.BatchLeft(l) > 0 then lowest = math.min(lowest or math.huge, x.max) end
    end
  end
  expect_eq(ListMax(), lowest, "paga hasta en la lista del lote")
  batch.lines = { line } -- (solo el kit, para lo que sigue)
  expect_eq(ListMax(), b.max, "paga hasta en la lista del lote con solo el kit")
  -- «Comprar siguiente»: con tope solo si nadie más pide la piel
  local onlyBatch, seen = true, false
  for _, s in ipairs(ES.Shopping.Status().lists) do
    for _, e in ipairs(s.items) do
      if e.it.itemID == LEATHER and e.left > 0 then
        seen = true
        if not s.list.batch then onlyBatch = false end
      end
    end
  end
  if seen then
    local status = ES.Shopping.Status()
    local id, _, _, max = ES.Shopping.NextToBuy(status, LEATHER)
    expect_eq(id, LEATHER, "siguiente a comprar")
    expect_eq(max, onlyBatch and b.max or nil, "tope de «Comprar siguiente»")
  end
end, { state = "full" })

test("paga hasta: la compra en la AH no pone más de lo que hay a ese precio y el lote baja fabricaciones", function()
  KitBatch()
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = batch and KitLine(batch)
  if not line then return end
  batch.lines = { line } -- (solo el kit: otras líneas también compran piel)
  local max, crafts, profit = line.buy[1].max, line.crafts, line.profit
  expect(crafts > 2, "el kit con %s fabricaciones: la prueba no prueba nada", tostring(crafts))
  -- AH moderna: 2 pieles a ese precio o menos, el resto 1 cobre más caras
  local saved = { AuctionHouseFrame, AuctionHouseFrameDisplayMode, C_AuctionHouse }
  local selected
  AuctionHouseFrameDisplayMode = { Buy = "browse" }
  AuctionHouseFrame = { SelectBrowseResult = function() end, SetDisplayMode = function() end,
    CommoditiesBuyFrame = { IsShown = function() return true end,
      BuyDisplay = { SetQuantitySelected = function(_, q) selected = q end } } }
  local results = { { unitPrice = max - 1, quantity = 1 }, { unitPrice = max, quantity = 1 }, { unitPrice = max + 1, quantity = 500 } }
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end,
    GetNumCommoditySearchResults = function() return #results end,
    GetCommoditySearchResultInfo = function(_, i) return results[i] end }
  local ok, err = pcall(function()
    ES.AuctionState.buying = nil
    PRINTS = {}
    ES:OpenAuctionBuy(LEATHER, crafts, line.buy[1].unit, max)
    expect_eq(selected, 2, "pieles puestas en la compra (solo 2 a %s o menos)", ES.Money(max))
    expect_eq(line.crafts, 2, "fabricaciones del kit tras ver que solo hay 2 pieles a ese precio")
    expect_near(line.profit, profit * 2 / crafts, 0.01, "beneficio de la línea a escala")
    local said
    for _, p in ipairs(PRINTS) do if p:find(string.format("; el lote baja %d", crafts - 2), 1, true) then said = true end end
    expect(said, "el chat no dice cuántas fabricaciones baja: %s", table.concat(PRINTS, " | "))
    -- Sin tope (otra lista también la pide), todo lo que falta
    ES.AuctionState.buying = nil
    selected = nil
    ES:OpenAuctionBuy(LEATHER, 7, line.buy[1].unit)
    expect_eq(selected, 7, "sin tope, las que faltan")
    expect_eq(line.crafts, 2, "sin tope, el lote cambia")
  end)
  AuctionHouseFrame, AuctionHouseFrameDisplayMode, C_AuctionHouse = unpack(saved)
  ES.AuctionState.buying = nil
  if not ok then error(err, 0) end
end, { state = "full" })

test("paga hasta: en la Lista de compra, solo en el tooltip", function()
  KitBatch()
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = batch and KitLine(batch)
  if not line then return end
  batch.lines = { line }
  BAGS[LEATHER] = nil -- (sin piel en las bolsas: la del lote falta)
  OpenPage("shopping")
  ES:RenderShopping()
  local row
  for _, l in ipairs(ES.shoppingPage.lines or {}) do if l.item == LEATHER and l.payUpTo then row = l end end
  local seen = {}
  for _, l in ipairs(ES.shoppingPage.lines or {}) do seen[#seen + 1] = tostring(l.item) .. ":" .. tostring(l.title) end
  row = expect(row, "la Lista de compra no tiene la fila de la piel del lote con su tope: %s", table.concat(seen, " | "))
  if not row then return end
  expect_eq(row.payUpTo, line.buy[1].max, "tope de la fila")
  local want = string.format(ES.L["Paga hasta %s/u"], ES.Money(line.buy[1].max))
  expect(not tostring(row.sub):find(want, 1, true), "la fila lo dice (solo en el tooltip): %s", tostring(row.sub))
  ResetTooltip()
  row.tooltip({})
  local tip = table.concat(TOOLTIP, "\n")
  expect(tip:find(want, 1, true), "el tooltip no dice «%s»: %s", want, tip)
end, { state = "full" })

test("paga hasta: sin ninguna a ese precio, la línea sale del lote", function()
  KitBatch()
  local batch = expect(ES.Earn.StartBatch(), "no se empieza el lote")
  local line = batch and KitLine(batch)
  if not line then return end
  -- (con otra línea que no compra piel: esa se queda)
  local other = { recipeID = 1, itemID = 1, crafts = 2, done = 0, buy = {}, made = {} }
  batch.lines = { line, other }
  local crafts = line.crafts
  expect_eq(ES.Earn.CapBatchBuy(LEATHER, crafts), crafts, "fabricaciones que bajó")
  expect(not KitLine(ES.Earn.ActiveBatch()), "el kit sigue en el lote sin pieles a su precio")
  expect(ES.Earn.ActiveBatch() and batch.lines[1] == other and #batch.lines == 1, "la otra línea no se queda sola en el lote")
  -- Sin ninguna línea, el lote se deja
  batch.lines = { line }
  line.crafts = 4
  ES.Earn.CapBatchBuy(LEATHER, 4)
  expect(ES.Earn.ActiveBatch() == nil, "un lote sin líneas sigue empezado")
end, { state = "full" })

-- Bruno (15-12): «no se ve claro cuánto inviertes» y «hay mucho texto». La cabecera, dos
-- cifras en grande: beneficio e inversión. El desglose (bolsas, pagas, vuelve,
-- fabricaciones), solo con el ratón; la línea de estado, solo la edad de los precios
test("cabecera: el beneficio y lo que inviertes, en grande; el resto con el ratón", function()
  KitBatch()
  OpenPage("money")
  ES:RenderEarn()
  local res = ES.Earn:Ideas()
  local page, L = ES.earnPage, ES.L
  expect(#res.batch > 0, "sin lote: la prueba no prueba nada")
  expect_eq(page.stats.profit:GetText(), ES.UI.Signed(-res.profit), "cifra grande")
  expect_eq(page.stats.invest:GetText(), ES.Money(res.invest), "lo que inviertes, en grande y solo la cifra")
  expect(page.investLabel:IsShown() and page.investLabel:GetText() == L["Inviertes"], "sin el rótulo «Inviertes»")
  -- Primero lo que inviertes (a la izquierda) y, a su derecha, el beneficio (Bruno 15-12)
  local p = page.stats.profit._points and page.stats.profit._points[1]
  expect(p and p[2] == page.stats.invest and p[3] == "BOTTOMRIGHT", "el beneficio no va a la derecha de lo que inviertes")
  local q = page.investLabel._points and page.investLabel._points[1]
  expect(q and q[2] == nil and q[1] == "TOPLEFT", "«Inviertes» no es lo primero de la cabecera")
  expect(page.investBags == nil, "sigue la línea «ya tienes · pagas» en la cabecera")
  local status = tostring(page.status:GetText())
  expect(not status:find("24", 1, true) and not status:find(" · ", 1, true), "la línea de estado dice más que la edad de los precios: %s", status)
  local crafts, back = 0, 0
  for _, idea in ipairs(res.batch) do
    crafts = crafts + idea.crafts
    back = back + idea.sale * (idea.crafts + (idea.made or 0))
  end
  TOOLTIP = {}
  page.investHover._scripts.OnEnter(page.investHover)
  local text = table.concat(TOOLTIP, "\n")
  expect(text:find(ES.Money(back), 1, true), "el tooltip no dice lo que vuelve: %s", text)
  expect(text:find(L["Fabricaciones"], 1, true) and text:find(tostring(crafts), 1, true), "el tooltip no dice las fabricaciones: %s", text)
  -- Con el lote empezado, las suyas
  local batch = ES.Earn.StartBatch()
  ES:RenderEarn()
  local invest, profit = 0, 0
  for _, l in ipairs(batch.lines) do invest, profit = invest + l.invest, profit + l.profit end
  expect_eq(page.stats.profit:GetText(), ES.UI.Signed(-profit), "cifra grande del lote empezado")
  expect_eq(page.stats.invest:GetText(), ES.Money(invest), "inversión del lote empezado")
end, { state = "full" })

-- Bruno 16-12: «quiero decir: voy a invertir 50g». Con un tope, el lote no pasa de él:
-- primero lo que más deja por oro invertido y la última receta, recortada
test("tope de inversión: el lote no pasa de lo que escribes en «Inviertes»", function()
  ES.db.earnInvestCap = nil
  local ok, err = pcall(function()
    local res = Ideas()
    local full, lines = res.invest, #res.batch
    expect(lines >= 2 and full > 0, "lote de prueba con menos de 2 líneas: no prueba nada")
    -- La mitad de lo que invertía
    local cap = math.floor(full / 2)
    ES.Earn.SetBudget(cap)
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    res = ES.Earn:Ideas()
    expect(#res.batch > 0, "con la mitad del dinero no queda nada en el lote")
    expect(res.invest <= cap, "invierte %s con un tope de %s", ES.Money(res.invest), ES.Money(cap))
    expect(res.invest < full, "el tope no cambia nada")
    local sum = 0
    for _, idea in ipairs(res.batch) do sum = sum + idea.invest end
    expect_near(res.invest, sum, 0.5, "inversión del lote = suma de las líneas")
    -- Lo que no cabe sale en Más opciones (no desaparece)
    local out = 0
    for _, idea in ipairs(res.ideas) do if idea.overBudget and not idea.inBatch then out = out + 1 end end
    local cut = 0
    for _, idea in ipairs(res.batch) do if idea.budgetCut then cut = cut + 1 end end
    expect(out + cut > 0, "con el tope ninguna receta se recorta ni se queda fuera")
    note("sin tope %s en %d líneas; tope %s: %s en %d (%d recortadas, %d fuera)",
      ES.Money(full), lines, ES.Money(cap), ES.Money(res.invest), #res.batch, cut, out)
    -- Sin tope otra vez: como antes
    ES.Earn.SetBudget(nil)
    expect_eq(ES.db.earnInvestCap, nil, "quitar el tope no lo borra")
    res = Ideas()
    expect_near(res.invest, full, 0.5, "sin tope, el lote no vuelve a ser el de antes")
    -- En la pantalla: la caja siempre a la vista junto a «Inviertes»; se escribe 5 (oro) e Intro
    OpenPage("money")
    ES:RenderEarn()
    local page, L = ES.earnPage, ES.L
    local box = page.budgetBox
    expect(box and page.budgetCap:IsShown(), "la caja del tope no está a la vista")
    expect(page.budgetCap.title:GetText() == L["Invertir como mucho"], "la caja no dice qué es")
    expect(box.empty:IsShown() and box.empty:GetText() == L["sin tope"], "vacía, no dice «sin tope»")
    box:SetText("5")
    box._scripts.OnEnterPressed(box)
    box._scripts.OnEditFocusLost(box) -- (Intro quita el foco: el juego lo avisa así)
    expect_eq(ES.db.earnInvestCap, 50000, "5 en la caja no es un tope de 5 oros")
    expect_eq(box:GetText(), "5", "la caja no enseña el tope que hay")
    expect(not box.empty:IsShown(), "con tope, sigue «sin tope»")
    expect_eq(page.investLabel:GetText(), L["Inviertes"], "el rótulo cambia")
    -- Esc: deja el que había
    box:SetText("80")
    box._scripts.OnEscapePressed(box)
    box._scripts.OnEditFocusLost(box)
    expect_eq(ES.db.earnInvestCap, 50000, "Esc cambia el tope")
    -- Vacía: sin tope
    box:SetText("")
    box._scripts.OnEditFocusLost(box)
    expect_eq(ES.db.earnInvestCap, nil, "la caja vacía no quita el tope")
    expect(box.empty:IsShown(), "sin tope, no lo dice")
    -- Valores de un clic: 500 y Sin tope
    local quick = page.budgetCap.quick
    quick.buttons[4]._scripts.OnClick(quick.buttons[4])
    expect_eq(ES.db.earnInvestCap, 500 * 10000, "el botón 500 no pone un tope de 500 oros")
    expect_eq(box:GetText(), "500", "la caja no enseña el tope del botón")
    expect_eq(quick.value, 500 * 10000, "el botón 500 no queda marcado")
    quick.buttons[5]._scripts.OnClick(quick.buttons[5])
    expect_eq(ES.db.earnInvestCap, nil, "Sin tope no quita el tope")
    -- «Sin tope» cabe entero en su botón (Bruno 16-12 veía «No c…»)
    local last = quick.buttons[5]
    expect((last._width or 0) >= 70, "el botón «Sin tope» mide %s: se corta", tostring(last._width))
    expect((quick._width or 999) <= (page.budgetCap._width or 0) - 8, "los botones rápidos (%s) no caben en su caja (%s)",
      tostring(quick._width), tostring(page.budgetCap._width))
    -- Abajo, solo la edad de los precios (Bruno 16-12: fuera «No cabe X…»)
    ES.Earn.SetBudget(cap)
    ES:RenderEarn()
    expect(not tostring(page.status:GetText()):find("(", 1, true), "la línea de estado lleva más que la edad: %s", tostring(page.status:GetText()))
    ES.Earn.SetBudget(nil)
    -- Tan poco que no da para nada: la línea de estado lo dice (no una raya sin más)
    ES.Earn.SetBudget(1)
    ES:RenderEarn()
    expect(tostring(page.status:GetText()):find(string.format(L["Con %s no da para ninguna receta: sube lo que inviertes."], ES.Money(1)), 1, true),
      "lote vacío por el tope sin decir por qué: %s", tostring(page.status:GetText()))
    ES.Earn.SetBudget(nil)
    -- Con un mínimo que no deja ninguna (Bruno: un mínimo olvidado), lo dice y dónde cambiarlo
    local savedMin = ES.db.earnMinProfit
    ES.db.earnMinProfit = 200000
    ES.Earn:Clear()
    ES:RenderEarn()
    expect_eq(#ES.Earn:Ideas().batch, 0, "con un mínimo imposible el lote no queda vacío: la prueba no prueba nada")
    expect(tostring(page.status:GetText()):find(string.format(L["Ninguna receta deja tu beneficio mínimo (%s): bájalo arriba."], ES.Money(200000)), 1, true),
      "lote vacío por el mínimo sin decir por qué: %s", tostring(page.status:GetText()))
    ES.db.earnMinProfit = savedMin
    ES.Earn:Clear()
    ES:RenderEarn()
    -- Con un lote empezado, la caja no sale (el lote ya está fijado)
    ES.Earn.StartBatch()
    ES:RenderEarn()
    expect(not page.budgetCap:IsShown(), "con el lote empezado sigue la caja del tope")
    ES.Earn.StopBatch()
  end)
  ES.db.earnInvestCap = nil
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

-- Bruno 16-12: «Con el Make Money actual, la gente que quiere hacer silvers no puede?»
test("tope de inversión para quien gana platas: botones según tu oro, y suelo de 1s", function()
  ES.db.earnInvestCap, ES.db.earnMinProfit = nil, nil
  local savedMoney = MONEY
  local ok, err = pcall(function()
    OpenPage("money")
    local page = ES.earnPage
    local cap, box = page.budgetCap, page.budgetBox
    -- Con 100g o más, los de siempre
    MONEY = 100 * 10000
    ES:RenderEarn()
    expect(cap.quickRich:IsShown() and not cap.quickPoor:IsShown(), "con 100g no salen 50 · 100 · 250 · 500")
    -- Con 3g encima: 1 · 5 · 10 · 25
    MONEY = 3 * 10000
    ES:RenderEarn()
    expect(cap.quickPoor:IsShown() and not cap.quickRich:IsShown(), "con 3g siguen los botones de cientos de oros")
    expect_eq(cap.quick, cap.quickPoor, "los botones que se usan no son los que se ven")
    local b = cap.quickPoor.buttons[1]
    b._scripts.OnClick(b)
    expect_eq(ES.db.earnInvestCap, 10000, "el primer botón no pone 1 oro")
    expect_eq(box:GetText(), "1", "la caja no enseña 1")
    -- (sin decimales en la caja: Bruno 16-12 los descartó; 5 = 5 oros)
    box:SetText("5")
    box._scripts.OnEditFocusLost(box)
    expect_eq(ES.db.earnInvestCap, 50000, "5 en la caja no son 5 oros")
    -- Suelo por receta: 1s con un tope por debajo de 10g; 10s sin tope o con uno grande
    expect_eq(ES.Earn.MinLineProfit(), ES.Earn.SMALL_MIN_LINE, "con tope de 5g el suelo sigue en 10s")
    ES.Earn.SetBudget(50 * 10000)
    expect_eq(ES.Earn.MinLineProfit(), ES.Earn.DEFAULT_MIN_LINE, "con 50g el suelo baja")
    ES.Earn.SetBudget(nil)
    expect_eq(ES.Earn.MinLineProfit(), ES.Earn.DEFAULT_MIN_LINE, "sin tope el suelo no es 10s")
  end)
  MONEY = savedMoney
  ES.db.earnInvestCap, ES.db.earnMinProfit = nil, nil
  ES.Earn:Clear()
  if not ok then error(err, 0) end
end, { state = "full" })

test("barra por fila: cada fila del lote, la parte del beneficio que aporta", function()
  KitBatch()
  OpenPage("money")
  ES:RenderEarn()
  local res = ES.Earn:Ideas()
  local byItem = {}
  for _, idea in ipairs(res.batch) do byItem[idea.e.itemID] = idea end
  local total, bars = 0, 0
  for _, r in ipairs(ES.earnPage.rows) do
    if r:IsShown() and r.share then
      bars = bars + 1
      total = total + r.share
      local idea = byItem[r.item]
      expect(idea, "una fila con barra que no es del lote (#%s)", tostring(r.item))
      if idea then
        expect_near(r.share, idea.lotProfit / res.profit, 1e-6, "parte de la fila")
        expect(r.shareBar:IsShown(), "la barra no se ve")
      end
    end
  end
  expect_eq(bars, #res.batch, "filas con barra")
  expect_near(total, 1, 1e-6, "las barras suman el lote entero")
  -- Las de fuera del lote, sin barra (también al repintar con otras filas)
  ES.db.earnCollapsed = { batch = true }
  ES:RenderEarn()
  for _, r in ipairs(ES.earnPage.rows) do
    expect(not (r:IsShown() and r.shareBar and r.shareBar:IsShown()), "con el lote plegado queda una barra a la vista")
  end
end, { state = "full" })

-- Captura de Bruno (13/12/2026): la barra pegada a la segunda línea y la fila siguiente
-- enseguida. Las filas con barra son algo más altas, con hueco entre texto y barra
test("barra por fila: con aire, bajo el texto y dentro de la fila (lote de hoy y empezado)", function()
  local lay = ES.UI.BarRowLayout()
  local extra = lay.height - ES.UI.ROW_HEIGHT
  expect(extra >= 4 and extra <= 6, "la fila con barra crece %s px (4-6)", tostring(extra))
  expect_eq(lay.iconTop, (lay.height - 30) / 2, "icono centrado")
  local gap = lay.barTop - lay.subBottom
  expect(gap >= 3 and gap <= 4, "hueco entre la segunda línea y la barra: %s px (3-4)", tostring(gap))
  expect(lay.barBottom <= lay.height - lay.inset, "la barra se sale del recuadro de la fila")
  expect(lay.barBottom >= lay.height - lay.inset - 2, "la barra no queda abajo de la fila")
  expect_eq(lay.barLeft, 6 + 30 + 10, "la barra empieza donde el texto")
  KitBatch()
  OpenPage("money")
  local function Check(what)
    ES:RenderEarn()
    local bars, normal = 0, 0
    for _, r in ipairs(ES.earnPage.rows) do
      if r:IsShown() then
        if r.share then
          bars = bars + 1
          expect_eq(r._height, lay.height, what .. ": alto de una fila con barra")
          expect(r.barLayout and r.barLayout.barTop == lay.barTop, what .. ": medidas de la barra")
        elseif r._height == ES.UI.ROW_HEIGHT then
          normal = normal + 1
        end
      end
    end
    expect(bars > 0, what .. ": ninguna fila con barra")
    -- Las demás filas de la página (el total del lote...), con su alto de siempre
    expect(normal > 0, what .. ": ninguna fila con el alto de siempre")
  end
  Check("lote de hoy")
  ES.Earn.StartBatch()
  Check("lote empezado")
  -- Las demás listas no cambian de alto
  expect_eq(ES.UI.ROW_HEIGHT, 40, "alto de fila común")
end, { state = "full" })


---------------------------------------------------------------------------
-- openspec earn-more-money (Bruno 19-12: «22g para ganar 5g» y los frascos que no salen)
---------------------------------------------------------------------------

-- 1. Cuántas por línea (earn-gold-minimum, 20-12: «40 pociones para ganar 20s»): 10 como
-- mucho, como en la 0.79.0, aunque se vendan cientos al día; y nunca más del 30% de lo que
-- hay a la venta. (La 0.80.0 llegaba a 40 con lo que se vende al día)
test("lote: 10 fabricaciones por línea como mucho, aunque se venda mucho", function()
  local function B(gone, quantity, listings, verdict, known)
    local idea = { sellWhere = "ah", verdict = verdict or "good",
      signals = { demand = { known = false }, stuck = { known = known ~= false, gone = gone } } }
    return ES.Earn.Batch(idea, { quantity = quantity, listings = listings, qty = 1 })
  end
  expect_eq(ES.Earn.MAX_BATCH, 10, "el tope por línea no es 10")
  expect_eq((B(nil, 400, 40)), 10, "sin ventas sabidas")
  expect_eq((B(200, 400, 40)), 10, "con ~2000 vendidas al día pasa de 10")
  expect_eq((B(200, 20, 2)), 6, "más del 30% de lo que hay a la venta (20)")
  expect_eq((B(200, 400, 40, "watch")), 3, "«ojo»: unos pocos para probar")
end)

-- Recetas fáciles de las profesiones del personaje de prueba, todas con beneficio: un
-- material barato y el producto caro. Devuelve cuántas
local function ManyIdeas(n)
  local done, used = 0, {}
  for _, p in ipairs(ES.PROFESSIONS) do
    local data = ES.Data[p.key]
    if data and ES:GetProfessionSkill(data.skillLine) then
      local ids = {}
      for id in pairs(data.recipes) do ids[#ids + 1] = id end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local r = data.recipes[id]
        if done < n and r.out and r.r and #r.r == 1 and not used[r.out[1]] and not used[r.r[1][1]]
            and not ES.Planner.Cooldown(r, id) and not ES.Planner.NeedsStation(r, id) and (r.out[2] or 1) == 1 then
          used[r.out[1]], used[r.r[1][1]] = true, true
          SetPrice(r.r[1][1], 1, 5000)
          SetPrice(r.out[1], 100000, 500)
          KNOWN_SPELLS[id] = true
          done = done + 1
        end
      end
    end
  end
  return done
end

-- 2. Con tope, el lote no se para en 8 recetas mientras quede tope (con 8 baratas se
-- quedaban 200g de 250g sin usar); sin tope, 8 como antes
test("tope: el lote sigue pasadas las 8 recetas mientras quede tope", function()
  local made = ManyIdeas(14)
  expect(made >= 12, "solo %d recetas de prueba: la prueba no prueba nada", made)
  ES.Earn.SetBudget(nil)
  local res = Ideas()
  expect(#res.ideas > 8, "solo %d ideas: la prueba no prueba nada", #res.ideas)
  expect_eq(#res.batch, 8, "sin tope, recetas en el lote")
  ES.Earn.SetBudget(1000000000)
  res = Ideas()
  expect(#res.batch > 8, "con un tope de sobra, el lote se para en %d recetas", #res.batch)
  note("%d ideas: %d en el lote con tope", #res.ideas, #res.batch)
  ES.Earn.SetBudget(nil)
end, { state = "full" })

-- earn-fill-by-gold (Bruno 25-12: «le pongo cap 500 pero da igual, solo me ofrece hacer 1g
-- invirtiendo 9»): con tope de sobra, las recetas de cobres (mucho %) llenaban las 20 líneas y
-- las que más oro dan se quedaban fuera con cientos de oros sin usar
test("tope: con dinero de sobra, las recetas de cobres no dejan fuera a las que más oro dan", function()
  local cheap, big, used = 0, {}, {}
  for _, p in ipairs(ES.PROFESSIONS) do
    local data = ES.Data[p.key]
    if data and ES:GetProfessionSkill(data.skillLine) then
      local ids = {}
      for id in pairs(data.recipes) do ids[#ids + 1] = id end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local r = data.recipes[id]
        if (#big < 3 or cheap < 24) and r.out and r.r and #r.r == 1 and not used[r.out[1]] and not used[r.r[1][1]]
            and not ES.Planner.Cooldown(r, id) and not ES.Planner.NeedsStation(r, id) and (r.out[2] or 1) == 1 then
          used[r.out[1]], used[r.r[1][1]] = true, true
          KNOWN_SPELLS[id] = true
          if #big < 3 then -- (cuesta 5g y se vende a 6g: ~14 %)
            big[#big + 1] = r.out[1]
            SetPrice(r.r[1][1], math.floor(50000 / r.r[1][2]), 5000)
            SetPrice(r.out[1], 60000, 500)
          else -- (cuesta cobres y se vende a 20s: miles de %)
            cheap = cheap + 1
            SetPrice(r.r[1][1], 1, 5000)
            SetPrice(r.out[1], 2000, 500)
          end
        end
      end
    end
  end
  if not expect(#big == 3 and cheap >= 21, "solo %d baratas y %d caras: la prueba no prueba nada", cheap, #big) then return end
  ES.db.earnMinProfit = 100
  ES.Earn.SetBudget(500 * 10000)
  local res = Ideas()
  expect(#res.batch <= 20, "el lote pasa de 20 líneas (%d)", #res.batch)
  expect(res.invest <= 500 * 10000, "el lote pasa del tope: %s", ES.Money(res.invest))
  local inBatch = {}
  for _, idea in ipairs(res.batch) do inBatch[idea.itemID] = true end
  for _, id in ipairs(big) do
    expect(inBatch[id], "#%d deja más oro que las baratas y se queda fuera, con %s de 500g invertidos", id, ES.Money(res.invest))
  end
  note("%d baratas y 3 caras: %d líneas, invierte %s, deja %s", cheap, #res.batch, ES.Money(res.invest), ES.Money(res.profit))
  ES.db.earnMinProfit = nil
  ES.Earn.SetBudget(nil)
end, { state = "full" })

test("tope: quién ocupa las líneas (entera, recortada, las tuyas y las de enfriamiento, y sin sobrar tope)", function()
  local Pick = ES.Earn.PickForBudget
  local function I(name, invest, score, extra)
    local i = { name = name, invest = invest, score = score, crafts = 10 }
    for k, v in pairs(extra or {}) do i[k] = v end
    return i
  end
  local function Names(list, n)
    local t = {}
    for k = 1, n or #list do t[k] = list[k].name end
    return table.concat(t, " ")
  end
  -- Sobra tope: la cara entra por la que menos deja, y la lista no pierde a nadie
  local list = Pick({ I("a", 10, 100), I("b", 10, 50), I("c", 500, 400) }, 1000, 2)
  expect_eq(Names(list, 2), "a c", "la que más deja no entra")
  expect_eq(#list, 3, "se pierde una receta")
  -- No cabe entera: con las fabricaciones que quepan, y la última (se recorta al costearla)
  expect_eq(Names(Pick({ I("a", 10, 100), I("b", 10, 50), I("c", 1000, 900) }, 510, 2), 2), "a c", "recortada no entra")
  expect_eq(Names(Pick({ I("c", 1000, 900, { custom = true }), I("a", 10, 100), I("b", 10, 50) }, 2000, 2), 2), "c a", "cambia sin hacer falta")
  -- Tan poco tope que ni una fabricación cabe: se queda la barata
  expect_eq(Names(Pick({ I("a", 10, 100), I("b", 10, 50), I("c", 1000, 900) }, 60, 2), 2), "a b", "entra una que no cabe")
  -- Las tuyas y las de enfriamiento no ceden su sitio
  expect_eq(Names(Pick({ I("mia", 1, 1, { custom = true }), I("cd", 1, 2, { cooldown = true }), I("c", 10, 400) }, 1000, 2), 2), "mia cd", "quita las tuyas")
  -- Las que no van a entrar (no aguantan) no ocupan sitio
  expect_eq(Names(Pick({ I("a", 10, 100), I("b", 10, 50), I("c", 10, 900, { shaky = true }) }, 1000, 2), 2), "a b", "mete una que no aguanta")
  -- Falta tope: manda lo que deja cada oro, como siempre
  local fill = { I("a", 100, 100), I("b", 100, 50), I("c", 100, 60) }
  expect(Pick(fill, 150, 2) == fill, "con el tope justo cambia el orden")
end)

-- 3. Los iconos de las profesiones en la cabecera: clic apaga (en gris) y la profesión deja
-- de contar en Ganar dinero; otro clic la vuelve a encender
test("profesiones: el icono de la cabecera apaga y enciende la profesión", function()
  local res = Ideas()
  local key = res.batch[1] and res.batch[1].profKey
  if not expect(key and #res.allProfs >= 2, "sin lote o con una sola profesión: la prueba no prueba nada") then return end
  OpenPage("money")
  ES:RenderEarn()
  local page = ES.earnPage
  local icon
  for _, b in ipairs(page.profIcons) do if b:IsShown() and b.key == key then icon = b end end
  icon = expect(icon, "no hay icono de %s en la cabecera", key)
  if not icon then return end
  expect(icon.on, "encendida, el icono sale apagado")
  icon._scripts.OnClick(icon)
  expect(not ES.Earn.ProfOn(key) and not icon.on, "el clic no apaga %s", key)
  res = ES.Earn:Ideas()
  local function Has(list) for _, x in ipairs(list or {}) do if x.profKey == key then return true end end end
  expect(not Has(res.batch) and not Has(res.ideas) and not Has(res.learnable) and not Has(res.vendor),
    "apagada, %s sigue dando ideas", key)
  expect(not Has(ES.Earn:Cooldowns()), "apagada, sus enfriamientos siguen")
  local inAll, inOn = false, false
  for _, k in ipairs(res.allProfs) do if k == key then inAll = true end end
  for _, k in ipairs(res.profs) do if k == key then inOn = true end end
  expect(inAll and not inOn, "el icono desaparece o la profesión sigue contando")
  -- Todas apagadas: la cabecera y la lista lo dicen
  for _, k in ipairs(res.allProfs) do ES.Earn.SetProfOn(k, false) end
  ES:RenderEarn()
  expect(tostring(page.subtitle:GetText()):find(ES.L["Todas apagadas: clic en un icono."], 1, true), "con todas apagadas la cabecera no lo dice: %s", tostring(page.subtitle:GetText()))
  for _, k in ipairs(res.allProfs) do ES.Earn.SetProfOn(k, true) end
  expect_eq(ES.db.earnProfOff, nil, "encendidas todas, queda algo guardado")
  ES:RenderEarn()
  expect(icon.on, "otro clic no la vuelve a encender")
  expect(Has(ES.Earn:Ideas().batch), "encendida otra vez, %s no vuelve al lote", key)
end, { state = "full" })

-- 4. (earn-gold-minimum) La 0.80.0 cambió «Más opciones con beneficio» y «Con beneficio
-- pero las alertas dicen evitar» por «Tus recetas»: todas las sabidas con su motivo, cientos
-- de filas en cada repintado (los tirones del addon). Vuelven las de antes, con su tope
test("más opciones: vuelven las listas de antes, con pocas filas y sin «Tus recetas»", function()
  local n = ManyIdeas(14)
  expect(n >= 12, "solo %d recetas fáciles: la prueba no prueba nada", n)
  ES.db.earnInvestCap, ES.db.earnMinProfit = nil, 1
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  expect(res.ranking == nil, "sigue «Tus recetas»")
  local render, painted = ES.UI.RenderLines, {}
  ES.UI.RenderLines = function(page, lines)
    if page == ES.earnPage then painted = lines end
    return render(page, lines)
  end
  OpenPage("money")
  local ok, err = pcall(ES.RenderEarn, ES)
  ES.UI.RenderLines = render
  ES.db.earnMinProfit = nil
  ES.Earn:Clear()
  if not ok then error(err, 0) end
  local L, more, rows = ES.L, 0, 0
  local inMore = false
  for _, l in ipairs(painted) do
    if l.section then
      inMore = l.section:find(L["Más opciones con beneficio"], 1, true) ~= nil
    elseif inMore then
      more = more + 1
    end
    rows = rows + 1
  end
  expect(more > 0, "no sale «Más opciones con beneficio» con %d recetas con beneficio", n)
  expect(more <= 40, "«Más opciones» con %d filas", more) -- (25-12: 40, «todo lo que dé profit»; antes 15)
  expect(rows <= 80, "la página pinta %d filas", rows)
end, { state = "full" })

-- Ganar dinero con tus ventas (Services add-sales-ledger-web D5): la nota que escribe la app en CraftersJournalData
test("las notas de tus ventas: suben lo que se te vende, bajan lo atascado; viejas, malas o sin nota, nada cambia", function()
  local saved = CraftersJournalCommunity
  local function Score(itemID)
    for _, i in ipairs(Ideas().ideas) do if i.e.itemID == itemID then return i end end
  end
  local res = Ideas()
  expect(#res.ideas >= 2, "hacen falta dos ideas")
  local a, b = res.ideas[1], res.ideas[2]
  local sa, sb = a.score, b.score
  local today = os.date("%Y-%m-%d", time())
  -- (un precio real por encima del de la AH: no cambia la cifra, earn-real-sell-price)
  local pb = math.floor((b.pricing and b.pricing.low or 1000) * 2) + 777
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = today, items = {
    [a.e.itemID] = { w = 0.3, p = 0, s = "stuck", n = 4 },
    [b.e.itemID] = { w = 1.5, p = pb, s = "sells", n = 0 },
  } } }
  local ib = Score(b.e.itemID)
  -- (add-gold-tab, Bruno 24-12: «que el lote mute») Atascada: fuera del lote, con «evitar» y su + para meterla
  expect(Score(a.e.itemID) == nil, "atascada: sigue en el lote")
  local ia
  for _, i in ipairs(Ideas().avoided) do if i.e.itemID == a.e.itemID then ia = i end end
  expect(ia and ia.salesAvoid, "atascada: no sale con las de evitar")
  if not ia then CraftersJournalCommunity = saved return end
  expect_near(ib.score, sb * 1.5, 0.01, "se vende: puntúa un 150 %")
  expect_eq(ib.salesHint.p, pb, "tu precio real")
  expect_eq(ia.salesHint.n, 4, "lo que tienes anunciado")
  expect(ES.UI.EarnHintTag(ib.salesHint):find(ES.L[" · se te vende"], 1, true), "la marca de la fila")
  expect_eq(ES.UI.EarnHintTag(nil), "", "sin nota no hay marca")
  expect(ES.UI.EarnHintTag({ s = "loss", w = 0.5, p = 0, n = 0 }):find(ES.L[" · pierdes dinero"], 1, true), "la marca de pierdes dinero")
  -- El tooltip con la nota no falla y lo dice
  local tip = TipLines(function() ES.EarnIdeaTooltip(ia)({}) end)
  expect(tip:find(string.format(ES.L["Ya tienes unas %d anunciadas."], 4), 1, true), "el tooltip dice lo anunciado: %s", tip)
  expect(tip:find(ES.L["Fuera del lote por tus ventas de 14 días."], 1, true), "el tooltip dice por qué sale del lote: %s", tip)
  local tipB = TipLines(function() ES.EarnIdeaTooltip(ib)({}) end)
  expect(tipB:find(ES.L["Tu precio real de venta (14 días)"], 1, true), "el tooltip da tu precio real")
  -- Cuándo se te vende más (D17): con «when», el tooltip lo dice; con un día malo, nada
  local whenFmt = ES.L["Lo tuyo se vende más los %s, de %d:00 a %d:00 (hora del reino): anúncialo un poco antes."]
  local thursday = ({ string.match(ES.L["lunes,martes,miércoles,jueves,viernes,sábados,domingos"], "([^,]+),([^,]+),([^,]+),([^,]+)") })[4]
  expect(not TipLines(function() ES.EarnIdeaTooltip(ib)({}) end):find(string.format(whenFmt, thursday, 13, 16), 1, true), "sin when no lo dice")
  CraftersJournalCommunity.earn.when = { d = 3, h = 13 }
  tipB = TipLines(function() ES.EarnIdeaTooltip(ib)({}) end)
  expect(tipB:find(string.format(whenFmt, thursday, 13, 16), 1, true), "el tooltip dice cuándo se vende: %s", tipB)
  CraftersJournalCommunity.earn.when = { d = 9, h = 13 }
  expect(ES.Earn.SalesWhen() == nil, "día malo: nada")
  CraftersJournalCommunity.earn.when = nil
  -- Peso fuera de rango o motivo desconocido: no se usa
  CraftersJournalCommunity.earn.items[a.e.itemID] = { w = 9, p = 0, s = "stuck", n = 0 }
  CraftersJournalCommunity.earn.items[b.e.itemID] = { w = 1.2, p = 0, s = "compra ya", n = 0 }
  expect_near(Score(a.e.itemID).score, sa, 0.01, "peso malo: sin cambio")
  expect_near(Score(b.e.itemID).score, sb, 0.01, "motivo malo: sin cambio")
  -- Una nota de hace una semana: no se usa
  CraftersJournalCommunity.earn = { day = os.date("%Y-%m-%d", time() - 7 * 86400), items = { [a.e.itemID] = { w = 0.3, p = 0, s = "stuck", n = 0 } } }
  expect_near(Score(a.e.itemID).score, sa, 0.01, "nota vieja: sin cambio")
  CraftersJournalCommunity = saved
  expect_near(Score(a.e.itemID).score, sa, 0.01, "sin la app: como siempre")
end, { state = "full" })

test("lo que ya tienes anunciado (nota de la app) se dice, sin quitar fabricaciones", function()
  local saved = CraftersJournalCommunity
  CraftersJournalCommunity = nil
  local res = Ideas()
  local pick
  for _, i in ipairs(res.batch) do if i.sellWhere == "ah" and (i.crafts or 0) >= 3 and not i.cooldown then pick = i break end end
  expect(pick, "hace falta una idea de la AH con 3 o más fabricaciones")
  local id, crafts, qty = pick.e.itemID, pick.crafts, math.max(1, pick.e.qty or 1)
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()),
    items = { [id] = { w = 1, p = 0, s = "ok", n = 2 * qty } } } }
  local again
  ES.db.noSalesLedger = true -- (sin libro de ventas: lo anunciado, de la nota de la app)
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == id then again = i end end
  ES.db.noSalesLedger = nil
  CraftersJournalCommunity = saved
  expect(again, "la idea desaparece")
  expect_eq(again.crafts, crafts, "fabrica las mismas")
  expect_eq(again.listed, 2 * qty, "lo anunciado")
  expect(again.why2 and again.why2:find(string.format(ES.L["Ya tienes unas %d anunciadas."], 2 * qty), 1, true), "lo dice")
end, { state = "full" })
-- (batch-ignores-listed; Discord, Eri 27-12: «i cannot craft anymore bags»): en la 0.80.10, con muchas anunciadas
-- la receta se quedaba en 0 fabricaciones («Ya tienes 0×» o fuera del lote). El lote no cambia por lo anunciado
test("con muchas anunciadas, la receta sigue en el lote con sus fabricaciones y su beneficio", function()
  local savedSales, savedMin, savedPct = ES.db.sales, ES.db.earnMinProfit, ES.db.earnMinPct
  for _, min in ipairs({ 0, 100 }) do -- (sin mínimos, como Eri, y con ellos)
    ES.db.sales, ES.db.earnMinProfit, ES.db.earnMinPct = nil, min, 0
    local before, pick = Ideas(), nil
    for _, i in ipairs(before.batch) do if i.sellWhere == "ah" and (i.crafts or 0) >= 1 and not i.cooldown then pick = i break end end
    expect(pick, "hace falta una idea de la AH en el lote")
    if pick then
      local id, crafts, units = pick.e.itemID, pick.crafts, (pick.crafts + 10) * math.max(1, pick.e.qty or 1)
      local invest, profit = before.invest, before.profit
      ES.Sales.Add(time() - 3600, "post", id, units, 100)
      local res, again = Ideas(), nil
      for _, i in ipairs(res.batch) do if i.e.itemID == id then again = i end end
      expect(again, "mínimo %d: la receta sale del lote", min)
      expect_near(res.invest, invest, 0.01, "lo que inviertes")
      expect_near(res.profit, profit, 0.01, "el beneficio")
      if again then
        expect_eq(again.crafts, crafts, "fabricaciones")
        local row = ES.UI.EarnIdeaLine(again)
        expect(row.onClick and row.onStep, "se puede fabricar y cambiar la cantidad")
        expect(row.title:find(crafts .. "× ", 1, true), "la fila dice cuántas: %s", row.title)
        expect(row.sub:find(string.format(ES.L[" · %d anunciadas"], units), 1, true), "la fila dice lo anunciado: %s", row.sub)
      end
    end
  end
  ES.db.sales, ES.db.earnMinProfit, ES.db.earnMinPct = savedSales, savedMin, savedPct
end, { state = "full" })
-- (earn-real-sell-price, mejora 3): lo que anunciaste hoy y aún no se ha vendido sale del libro de ventas al
-- momento, sin esperar a la app; lo vendido o caducado deja de contar
test("lo que tienes anunciado, del libro de ventas, sin esperar a la app", function()
  local saved, savedSales = CraftersJournalCommunity, ES.db.sales
  CraftersJournalCommunity = nil
  ES.db.sales = nil
  local pick
  for _, i in ipairs(Ideas().batch) do if i.sellWhere == "ah" and (i.crafts or 0) >= 3 and not i.cooldown then pick = i break end end
  expect(pick, "hace falta una idea de la AH con 3 o más fabricaciones")
  if not pick then CraftersJournalCommunity, ES.db.sales = saved, savedSales return end
  local id, crafts, qty = pick.e.itemID, pick.crafts, math.max(1, pick.e.qty or 1)
  local now = time()
  ES.Sales.Add(now - 3600, "post", id, 2 * qty, 100)
  ES.Sales.Add(now - 7200, "post", id, 5 * qty, 100) -- (de hace 2 h: ya caducó o se vendió)
  ES.Sales.Add(now - 600, "expire", id, 5 * qty, 0)
  expect_eq(ES.Sales.Listed(id), 2 * qty, "anunciadas ahora")
  local again
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == id then again = i end end
  expect(again, "la idea sigue")
  if again then
    expect_eq(again.crafts, crafts, "fabrica las mismas")
    expect_eq(again.listed, 2 * qty, "lo anunciado")
  end
  ES.Sales.Add(now - 60, "sale", id, 2 * qty, 100)
  expect_eq(ES.Sales.Listed(id), 0, "vendidas: ya no hay")
  -- Anunciado hace 30 h y su caducada sin cobrar: no cuenta, ni se lleva las ventas de hoy
  ES.db.sales = nil
  ES.Sales.Add(now - 30 * 3600, "post", id, 9, 100)
  expect_eq(ES.Sales.Listed(id), 0, "lo de hace más de un día no cuenta")
  ES.Sales.Add(now - 3600, "post", id, 6, 100)
  ES.Sales.Add(now - 600, "sale", id, 2, 100)
  expect_eq(ES.Sales.Listed(id), 4, "la venta de hoy es de lo de hoy")
  -- Lo de ayer caduca y lo cobras hoy, después de anunciar otra vez: se lleva lo de ayer, no lo de hoy
  ES.Sales.Add(now - 10, "expire", id, 9, 0)
  expect_eq(ES.Sales.Listed(id), 4, "la caducada de ayer no se lleva lo de hoy")
  CraftersJournalCommunity, ES.db.sales = saved, savedSales
end, { state = "full" })

-- (add-gold-tab, Bruno 24-12) El lote cambia con tus ventas: lo que pierde dinero sale; lo que se vende poco, la mitad
test("con tus ventas: «pierdes dinero» sale del lote y «se vende poco» fabrica la mitad", function()
  local saved = CraftersJournalCommunity
  CraftersJournalCommunity = nil
  local pick, other
  for _, i in ipairs(Ideas().batch) do
    if i.sellWhere == "ah" and not i.cooldown and not i.custom then
      if not pick and (i.wanted or 0) >= 2 then pick = i elseif not other then other = i end
    end
  end
  expect(pick and other, "hacen falta dos ideas de la AH, una con 2 o más fabricaciones")
  if not (pick and other) then CraftersJournalCommunity = saved return end
  local wanted = pick.wanted
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()), items = {
    [pick.e.itemID] = { w = 0.6, p = 0, s = "slow", n = 0 },
    [other.e.itemID] = { w = 0.5, p = 0, s = "loss", n = 0 },
  } } }
  local res = Ideas()
  local slow, lost
  for _, i in ipairs(res.ideas) do
    if i.e.itemID == pick.e.itemID then slow = i end
    if i.e.itemID == other.e.itemID then lost = i end
  end
  expect(slow, "la lenta ya no está")
  if slow then
    expect_eq(slow.wanted, math.ceil(wanted / 2), "la lenta: la mitad")
    expect(slow.slowCut, "sin marca de la mitad")
    local tip = TipLines(function() ES.EarnIdeaTooltip(slow)({}) end)
    expect(tip:find(ES.L["Se fabrica la mitad: se te vende poco."], 1, true), "el tooltip no dice la mitad")
  end
  expect(lost == nil, "la que pierde dinero sigue en el lote")
  local avoided
  for _, i in ipairs(res.avoided) do if i.e.itemID == other.e.itemID then avoided = i end end
  expect(avoided and avoided.salesAvoid, "la que pierde dinero no sale con las de evitar")
  CraftersJournalCommunity = saved
end, { state = "full" })

-- (earn-real-sell-price, Bruno 24-12: «que aprenda de tus ventas y se vea»): si de verdad lo vendes más barato,
-- cuenta con tu precio y la fila lo dice en dorado; más caro, no cambia nada
test("con tus ventas: si lo vendes más barato cuenta con tu precio, y la fila lo dice", function()
  local saved = CraftersJournalCommunity
  CraftersJournalCommunity = nil
  local pick
  for _, i in ipairs(Ideas().ideas) do
    if i.sellWhere == "ah" and not i.cooldown and not i.custom and i.pricing then pick = i break end
  end
  expect(pick, "hace falta una idea de la AH")
  if not pick then CraftersJournalCommunity = saved return end
  local id, low, sale = pick.e.itemID, pick.pricing.low, pick.sale
  local mine = math.floor(low * 0.8)
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()), items = {
    [id] = { w = 1, p = mine, s = "ok", n = 0 } } } }
  local again
  local res = Ideas()
  for _, list in ipairs({ res.ideas, res.avoided }) do
    for _, i in ipairs(list) do if i.e.itemID == id then again = i end end
  end
  expect(again, "la idea sigue")
  if again then
    expect_eq(again.realPrice, mine, "con tu precio")
    expect(again.sale < sale, "vende por menos: %s, antes %s", tostring(again.sale), tostring(sale))
    local line = ES.UI.EarnIdeaLine and ES.UI.EarnIdeaLine(again) or nil
    local text = line and (line.sub or "") or ""
    if line then expect(text:find(ES.L["tu precio %s/u"]:gsub("%%s", ""):sub(1, 9), 1, true), "la fila lo dice: %s", text) end
    local tip = TipLines(function() ES.EarnIdeaTooltip(again)({}) end)
    expect(tip:find(ES.L["Cuenta con tu precio"] or "Cuenta con tu precio", 1, true) or tip:find("tu precio", 1, true) or tip:find("your price", 1, true), "el tooltip lo explica")
  end
  -- Más caro que lo de la AH: no cambia
  CraftersJournalCommunity.earn.items[id].p = math.floor(low * 2)
  local same
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == id then same = i end end
  expect(same and not same.realPrice, "más caro: manda el precio de hoy")
  -- Por debajo de lo que paga el vendedor: no se cuenta con él (mejor el vendedor que la AH)
  local vendor = 0
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == id then vendor = i.e.vendor or 0 end end
  if vendor > 1 and vendor < low then
    CraftersJournalCommunity.earn.items[id].p = vendor - 1
    for _, i in ipairs(Ideas().ideas) do
      if i.e.itemID == id then expect(not i.realPrice, "por debajo del vendedor se cuenta con tu precio") end
    end
  end
  CraftersJournalCommunity = saved
end, { state = "full" })
-- (Services smart-earn-sales) La comunidad en tu subasta: hot sube y lo dice; cold baja; la nota mala no se usa
-- (apagadas hasta que Bruno decida, 24-12: sin encenderlas, la app puede mandarlas y no cambia nada)
test("ventas de la comunidad en tu subasta: apagadas; al encenderlas, «se vende» sube y «no se vende» baja", function()
  local saved = CraftersJournalCommunity
  expect(ES.Earn.COMMUNITY_NOTES == false, "encendidas sin decisión de Bruno")
  CraftersJournalCommunity = nil
  local res = Ideas()
  expect(#res.ideas >= 2, "hacen falta dos ideas")
  local a, b = res.ideas[1], res.ideas[2]
  local sa, sb = a.score, b.score
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()), items = {
    [a.e.itemID] = { w = 1.2, p = 0, s = "hot", n = 0 },
    [b.e.itemID] = { w = 0.7, p = 0, s = "cold", n = 0 },
  } } }
  expect(ES.Earn.SalesHint(a.e.itemID) == nil and ES.Earn.SalesHint(b.e.itemID) == nil, "la nota se lee estando apagada")
  for _, i in ipairs(Ideas().ideas) do
    if i.e.itemID == a.e.itemID then expect_near(i.score, sa, 0.01, "apagadas, el mismo orden") end
  end
  ES.Earn.COMMUNITY_NOTES = true
  local ia, ib
  for _, i in ipairs(Ideas().ideas) do
    if i.e.itemID == a.e.itemID then ia = i end
    if i.e.itemID == b.e.itemID then ib = i end
  end
  expect(ia and ib, "las dos siguen en las ideas")
  if ia and ib then
    expect_near(ia.score, sa * 1.2, 0.01, "hot: sube un 20 %")
    expect_near(ib.score, sb * 0.7, 0.01, "cold: baja un 30 %")
    expect(ES.UI.EarnHintTag(ia.salesHint):find(ES.L[" · se vende en tu subasta"], 1, true), "la marca de hot")
    expect(ES.UI.EarnHintTag(ib.salesHint):find(ES.L[" · no se vende en tu subasta"], 1, true), "la marca de cold")
    local tip = TipLines(function() ES.EarnIdeaTooltip(ia)({}) end)
    expect(tip:find(ES.L["En tu subasta, entre los jugadores de Crafter's Journal, se vende casi todo lo que se anuncia (14 días)."], 1, true), "el tooltip de hot: %s", tip)
  end
  ES.Earn.COMMUNITY_NOTES = false
  CraftersJournalCommunity = saved
end, { state = "full" })

-- (Services smart-earn-sales, Bruno 24-12: «que se note cuándo actúa») Borde dorado y estrella en la fila de lo que
-- cambia con las ventas, y en el tooltip de dónde sale, «vendiste X de Y» y lo que esperas ganar. Sin nota, nada
test("lo que cambia con tus ventas lleva borde dorado y estrella; sin la nota de la app, ninguna fila", function()
  local saved = CraftersJournalCommunity
  local function Painted()
    local render, painted = ES.UI.RenderLines, {}
    ES.UI.RenderLines = function(page, lines)
      if page == ES.earnPage then painted = lines end
      return render(page, lines)
    end
    OpenPage("money")
    local ok, err = pcall(ES.RenderEarn, ES)
    ES.UI.RenderLines = render
    if not ok then error(err, 0) end
    return painted
  end
  CraftersJournalCommunity = nil
  ES.Earn:Clear()
  for _, l in ipairs(Painted()) do expect(not l.smart, "sin nota, fila dorada: %s", tostring(l.title)) end
  local pick
  for _, i in ipairs(Ideas().batch) do if i.sellWhere == "ah" and (i.crafts or 0) > 0 and not i.cooldown then pick = i break end end
  expect(pick, "hace falta una idea de la AH en el lote")
  if not pick then CraftersJournalCommunity = saved return end
  ES.Earn.SALES_NOTES = true -- (la versión publicada las lleva apagadas)
  CraftersJournalCommunity = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()), items = {
    [pick.e.itemID] = { w = 1.3, p = 0, s = "sells", n = 0, k = 37, c = 40 } } } }
  ES.Earn:Clear()
  local smart = 0
  for _, l in ipairs(Painted()) do
    if l.smart then
      smart = smart + 1
      expect(l.item == pick.e.itemID, "dorada la que no es: %s", tostring(l.title))
      expect(l.title:find(ES.UI.EARN_STAR, 1, true) == 1, "sin estrella delante")
    end
  end
  expect(smart >= 1, "la que se te vende no sale dorada")
  local idea
  for _, i in ipairs(Ideas().ideas) do if i.e.itemID == pick.e.itemID then idea = i end end
  local tip = TipLines(function() ES.EarnIdeaTooltip(idea)({}) end)
  expect(tip:find(ES.L["Con tus ventas"], 1, true), "el tooltip no dice de dónde sale: %s", tip)
  expect(tip:find(string.format(ES.L["14 días: vendiste %d de %d anunciadas."], 37, 40), 1, true), "sin «vendiste 37 de 40»")
  expect(tip:find(ES.L["Esperas ganar"], 1, true), "sin lo que esperas ganar")
  -- La nota con recuentos malos: sin recuento, pero la nota vale
  CraftersJournalCommunity.earn.items[pick.e.itemID] = { w = 1.3, p = 0, s = "sells", n = 0, k = 50, c = 40 }
  local h = ES.Earn.SalesHint(pick.e.itemID)
  expect(h and h.k == nil and h.c == nil, "recuento malo: se usa")
  CraftersJournalCommunity = saved
  ES.Earn:Clear()
end, { state = "full" })

-- (Bruno 24-12: «que la fila no se corte nunca») Si la línea de abajo no cabe, la fila prueba las versiones cortas de la
-- idea: sin las marcas, sin el veredicto y sin la profesión; la primera que quepa
test("la línea de abajo de una receta nunca se corta: versiones más cortas si no cabe", function()
  local saved = CraftersJournalCommunity
  CraftersJournalCommunity = nil
  local pick
  for _, i in ipairs(Ideas().ideas) do if i.sellWhere == "ah" then pick = i break end end
  expect(pick, "hace falta una idea de la AH")
  if not pick then CraftersJournalCommunity = saved return end
  local line = ES.UI.EarnIdeaLine(pick)
  expect(type(line.subAlt) == "table" and #line.subAlt == 3, "sin versiones cortas")
  for k = 1, 3 do
    expect(#line.subAlt[k] <= #(k == 1 and line.sub or line.subAlt[k - 1]), "la versión %d no es más corta", k)
  end
  expect(not line.subAlt[3]:find(ES:ProfLabel(pick.profKey), 1, true), "la más corta aún lleva la profesión")
  local row = ES.UI.CreateRow(CreateFrame("Frame"))
  local text = ""
  local setText = row.sub.SetText
  row.sub.SetText = function(self, s) text = s or "" return setText(self, s) end
  row.sub.GetWidth = function() return 240 end
  row.sub.GetStringWidth = function() return #text * 3 end
  ES.UI.StyleRow(row, line)
  local want
  for _, alt in ipairs({ line.sub, unpack(line.subAlt) }) do if #alt * 3 <= 240 then want = alt break end end
  want = want or line.subAlt[3]
  expect_eq(text, want, "la que cabe")
  -- Con sitio, la entera
  row.sub.GetWidth = function() return 100000 end
  ES.UI.StyleRow(row, line)
  expect_eq(text, line.sub, "con sitio, la entera")
  CraftersJournalCommunity = saved
end, { state = "full" })

-- Un aviso (27-12): Ganar dinero «isn't popping up anymore». La 0.80.10 subió los mínimos y, sin ninguna
-- receta que llegara, la ventana junto a la profesión dejó de salir sin decir nada (craft-window-never-vanishes)
test("sin nada en el lote, la ventana junto a la profesión sale, dice tus mínimos y lo que también da beneficio", function()
  local kit = KitBatch()
  local L, Craft = ES.L, ES.CraftWindow
  local savedOpen, savedPF, savedShow = Craft.OpenProfession, ProfessionsFrame, ES.ShowMainFrame
  Craft.OpenProfession = function() return "Leatherworking" end
  ProfessionsFrame = CreateFrame("Frame")
  ProfessionsFrame:Show()
  local function Panel()
    ES.Earn:Clear()
    Craft.closed = nil
    Craft:Refresh()
    local p = _G.CraftersJournalCraftPanel
    return p and p:IsShown() and p or nil
  end
  local ok, err = pcall(function()
    ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
    local p = expect(Panel(), "con el kit en el lote no sale la ventana")
    expect(p.rows[1].idea, "con el kit en el lote, la fila no es de fabricar: la prueba no prueba nada")
    -- Con un mínimo al que no llega nada
    ES.db.earnMinProfit = 100000000
    p = expect(Panel(), "sin nada en el lote, la ventana desaparece sin explicación")
    local sub = p.sub:GetText()
    expect(sub:find(ES.Earn.MinText(), 1, true), "no dice tus mínimos: %s", sub)
    expect(sub:find(L["También dan beneficio:"], 1, true), "no presenta lo que también da beneficio: %s", sub)
    local row
    for _, r in ipairs(p.rows) do if r:IsShown() and r.small and r.small.itemID == kit then row = r end end
    row = expect(row, "el kit, que da beneficio, no sale")
    expect(row.cost:GetText():find("+", 1, true), "la fila no dice el beneficio")
    expect(not row.name:GetText():gsub("^|cff999999", ""):find("|c", 1, true), "la fila no se ve gris: %s", row.name:GetText())
    ResetTooltip()
    row:GetScript("OnEnter")(row)
    expect(#TOOLTIP > 0, "la fila no explica el motivo")
    local opened
    ES.ShowMainFrame = function(_, page) opened = page end
    row:GetScript("OnClick")(row, "LeftButton")
    expect_eq(opened, "money", "el clic en una gris")
    -- Al bajar el mínimo, la ventana de siempre
    ES.db.earnMinProfit = 1
    p = expect(Panel(), "al bajar el mínimo no sale")
    expect(p.rows[1].idea and not p.rows[1].small, "la fila se queda como la gris de antes")
    -- Una que llega a tus mínimos pero se quedó fuera por arriesgada: se puede fabricar, y lo dice
    ES.Earn:Clear()
    local idea
    for _, i in ipairs(ES.Earn:Ideas().batch) do if i.itemID == kit then idea = i end end
    idea = expect(idea, "el kit no está en el lote")
    idea.inBatch, idea.shaky = nil, true
    local savedCraftList = Craft.List
    Craft.List = function() return {} end
    Craft:Refresh()
    Craft.List = savedCraftList
    local first = _G.CraftersJournalCraftPanel.rows[1]
    expect_eq(first.idea and first.idea.itemID, kit, "la primera fila")
    expect(first.qty:GetText():find(L[" · arriesgada"], 1, true), "no dice que es arriesgada: %s", first.qty:GetText())
    -- Quitada en las opciones, no sale
    ES.db.earnMinProfit = 100000000
    ES.db.noCraftWindow = true
    expect(not Panel(), "quitada en las opciones y sale")
    ES.db.noCraftWindow = nil
    -- Con un lote empezado del que no queda nada aquí, tampoco (como siempre)
    local savedActive, savedList = ES.Earn.ActiveBatch, Craft.BatchList
    ES.Earn.ActiveBatch = function() return { lines = {} } end
    Craft.BatchList = function() return {} end
    local shown = Panel()
    ES.Earn.ActiveBatch, Craft.BatchList = savedActive, savedList
    expect(not shown, "con lo del lote de esta profesión acabado, sale")
  end)
  Craft.OpenProfession, ProfessionsFrame, ES.ShowMainFrame = savedOpen, savedPF, savedShow
  ES.db.earnMinProfit, ES.db.earnMinPct, ES.db.noCraftWindow = nil, nil, nil
  ES.Earn:Clear()
  Craft:Refresh()
  if not ok then error(err, 0) end
end, { state = "full" })

-- (openspec batch-sold-notice; Bruno 28-12: recogió 3 ventas del lote y «no ha sucedido nada»)
test("al recoger del correo ventas de un lote, un aviso por recogida con lo ganado y lo previsto", function()
  Boot("empty")
  local E, S, said, shown = ES.Earn, ES.Sales, {}, {}
  local print, frame = ES.Print, UIErrorsFrame
  ES.Print = function(_, m) said[#said + 1] = m end
  UIErrorsFrame = { AddMessage = function(_, m) shown[#shown + 1] = m end }
  ITEM_INFO[10004] = { name = "Shadoweave Robe", quality = 2 }
  local lot = time()
  for _ = 1, 3 do E.TallyMade(10004, 1, lot, 10279, 4457, lot) end
  -- Los tres correos, uno detrás de otro (los números de su primer lote)
  for _ = 1, 3 do S.Add(time(), "sale", 10004, 1, 16399, 820) end
  expect_eq(#said, 0, "aún no: pueden llegar más")
  RunTimers()
  expect(#said == 1 and #shown == 1 and said[1] == shown[1], "un aviso, no tres: %d", #said)
  local profit = 3 * (16399 - 820 - 10279)
  expect(said[1]:find("3× ", 1, true) and said[1]:find("Shadoweave Robe", 1, true), "qué: %s", said[1])
  expect(said[1]:find(ES.UI.Signed(-profit), 1, true) and said[1]:find(ES.UI.Signed(-13371), 1, true), "ganado y previsto: %s", said[1])
  expect_eq(E.TallySummary().total, profit, "lo mismo que la tarjeta de Mi oro")
  -- Ya sin nada del lote: ni eso, ni lo que no es de un lote, ni venderlo al vendedor
  S.Add(time(), "sale", 10004, 1, 16399, 820)
  S.Add(time(), "sale", 2589, 5, 100, 5)
  E.TallyMade(2589, 1, lot, 10, 5, lot)
  S.Add(time(), "vsale", 2589, 1, 50, 0)
  -- Uno viejo sin el coste apuntado: no se inventa el beneficio
  E.TallyMade(2589, 1, lot, nil, nil, nil)
  S.Add(time(), "sale", 2589, 1, 100, 5)
  RunTimers()
  expect_eq(#said, 1, "avisos de más")
  -- Dos objetos a la vez, uno a pérdida: un solo aviso con la suma
  E.TallyMade(10004, 1, lot, 20000, 100, lot)
  E.TallyMade(2589, 1, lot, 10, 5, lot)
  S.Add(time(), "sale", 10004, 1, 16399, 820)
  S.Add(time(), "sale", 2589, 1, 100, 5)
  RunTimers()
  expect(#said == 2 and said[2]:find(string.format(ES.L["y %d más"], 1), 1, true), "los dos, juntos: %s", tostring(said[2]))
  expect(said[2]:find(ES.UI.Signed(-(16399 - 820 - 20000 + 85)), 1, true), "a pérdida se dice: %s", said[2])
  ES.Print, UIErrorsFrame = print, frame
end, { boot = false })

-- (openspec release-gold-tab) Con el interruptor apagado, lo que escriba la app no toca Ganar dinero
test("notas de ventas de la app: con ellas apagadas, no cambian nada aunque estén", function()
  local saved, on = CraftersJournalCommunity, ES.Earn.SALES_NOTES
  local function Shown()
    local out = {}
    for _, i in ipairs(Ideas().ideas) do out[#out + 1] = i.e.itemID .. "=" .. math.floor(i.score) end
    return table.concat(out, ",")
  end
  ES.Earn.SALES_NOTES = false
  CraftersJournalCommunity = nil
  local before, items = Shown(), {}
  for _, i in ipairs(Ideas().ideas) do items[i.e.itemID] = { w = 0.3, p = 0, s = "slow", n = 0 } end
  local notes = { v = 1, farms = {}, earn = { day = os.date("%Y-%m-%d", time()), items = items, when = { d = 1, h = 20 } } }
  CraftersJournalCommunity = notes
  expect_eq(Shown(), before, "las recetas cambian con las notas")
  expect_eq(ES.Earn.SalesWhen(), nil, "cuándo vendes más")
  ES.Earn.SALES_NOTES = true
  expect(Shown() ~= before and ES.Earn.SalesWhen(), "encendidas no hacen nada: la prueba no mide")
  CraftersJournalCommunity, ES.Earn.SALES_NOTES = saved, on
end, { state = "full" })
