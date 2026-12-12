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
  ES.db.earnMinProfit = 1 -- (todas las que dejan algo: la prueba es de las cuentas, no del mínimo)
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
      expect_near(e.ahNet, e.ahPrice * (1 - e.cut) - e.deposit, 0.01, name .. ": neto en la AH = precio - comisión - depósito")
      expect_near(e.cut, 0.05, 1e-9, name .. ": comisión de la AH de tu facción")
      expect_near(idea.sale, e.ahNet * e.qty, 0.01, name .. ": venta por fabricación")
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
  -- neto = precio de venta × 95% - depósito; beneficio = neto - 25
  expect_near(e.deposit, vendor * 0.05 * 2 / 2, 0.01, "depósito de 2 h (las subastas del lote)")
  expect_eq(e.cost, 25, "coste: una Light Leather")
  expect_eq(e.ahMin, 1000, "precio más bajo en la AH")
  note("precio de venta %s, depósito %s (venta al vendedor %s), neto %s, beneficio %s",
    tostring(e.ahPrice), tostring(e.deposit), tostring(vendor), tostring(e.ahNet), tostring(e.profit))
  expect(e.ahPrice <= 1000 and e.ahPrice >= 990, "precio de venta %s: el más bajo de la AH o justo por debajo", tostring(e.ahPrice))
  expect_near(e.ahNet, e.ahPrice * 0.95 - e.deposit, 0.01, "neto")
  expect_near(e.profit, e.ahNet - 25, 0.01, "beneficio por fabricación")
  expect_eq(idea.sellWhere, "ah", "se vende en la AH")
end, { state = "full" })

-- Discord: al fabricar las de una línea, la cifra de la fila bajaba con cada una (era el
-- beneficio de las que faltan) y parecía que se perdía dinero. La fila enseña el lote
-- entero (las que tienes y las que faltan) y lo que llevas, como "tienes 2/N"
test("lote: al fabricar, el beneficio de la fila no baja", function()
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
  expect_eq(before.made, 0, "sin kits en las bolsas, ninguno hecho")
  expect_near(before.lotProfit, before.profit, 0.5, "sin kits en las bolsas, el lote es lo que se fabrica")
  local total = before.crafts
  -- Fabricadas 2
  BAGS[kit] = 2
  local after = expect(Find(), "con 2 kits en las bolsas el kit sale del lote")
  if not after then return end
  note("lote de %d: beneficio %.0f; con 2 hechos, fabrica %d y deja %.0f (el lote, %.0f)",
    total, before.lotProfit, after.crafts, after.profit, after.lotProfit)
  expect_eq(after.made, 2, "kits hechos")
  expect_eq(after.crafts, total - 2, "faltan por fabricar")
  expect(after.profit < before.profit - 1, "lo que faltan deja lo mismo que el lote: la prueba no prueba nada")
  expect_near(after.lotProfit, before.lotProfit, 1, "beneficio del lote tras fabricar 2")
  -- La fila de la pestaña: el beneficio del lote y "tienes 2/N"
  OpenPage("money")
  ES:RenderEarn()
  local row
  for _, r in ipairs(ES.earnPage.rows or {}) do
    if r:IsShown() and r.item == kit and r.value:GetText() ~= "" then row = r break end
  end
  expect(row, "no sale la fila del kit en la pestaña")
  if not row then return end
  expect_eq(row.value:GetText(), ES.UI.Signed(-after.lotProfit), "cifra de la fila")
  local want = string.format(ES.L[" · tienes %d/%d"], 2, total)
  expect(tostring(row.sub:GetText()):find(want, 1, true), "la fila no dice %q: %s", want, tostring(row.sub:GetText()))
end, { state = "full" })

-- CurseForge: el mínimo en porcentaje de lo que inviertes (10%: 10s por 1g, 50s por 5g)
-- en vez de oro fijo. El Light Armor Kit con Light Leather a 10s y el kit a 11s50: deja
-- un ~8% sobre lo que cuesta (lo exacto, de su cuenta). Sale con un mínimo por debajo
-- de eso y no por encima; y en porcentaje sale aunque el margen interno de siempre
-- (10%, el de en oro) no lo dejaría
test("mínimo en porcentaje: la línea sale si deja ese porcentaje de lo que inviertes", function()
  SetPrice(2318, 1000, 500)
  SetPrice(2934, 100000, 500) -- Ruined Leather Scraps (caras: la piel se compra)
  local kit = ES.Data.Leatherworking.recipes[2152].out[1]
  SetPrice(kit, 1150, 40)
  KNOWN_SPELLS[2152] = true
  local function Find(list)
    for _, i in ipairs(list) do if i.e.id == 2152 then return i end end
  end
  -- (lo que deja la línea entera sobre lo que invierte)
  local function Meets(i, pct) return (i.lotProfit or i.profit) >= (i.lotInvest or i.invest) * pct / 100 - 1e-6 end
  -- (el mínimo en oro, casi nada: aquí se prueba el porcentaje)
  ES.db.earnMinMode, ES.db.earnMinPct, ES.db.earnMinProfit = "pct", 0, 1
  ES.Earn:Clear()
  local idea = Find(ES.Earn:Ideas().ideas)
  expect(idea, "con un 0% no sale el kit: la prueba no prueba nada")
  if not idea then return end
  local ratio = idea.e.profit / idea.e.cost * 100
  note("el kit deja un %.1f%% (beneficio %.0f, coste %.0f)", ratio, idea.e.profit, idea.e.cost)
  expect(ratio > 5 and ratio < 15, "el kit deja un %.1f%%: la prueba quiere entre 5 y 15", ratio)
  local below, above = math.floor(ratio), math.ceil(ratio)
  ES.db.earnMinPct = below
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  idea = Find(res.batch)
  expect(idea, "con un mínimo del %d%% el kit (%.1f%%) no sale en el lote", below, ratio)
  for _, list in ipairs({ res.batch, res.vendor }) do
    for _, i in ipairs(list) do
      if not i.custom then
        expect(Meets(i, below), "%s deja %.0f por %.0f invertido: menos del %d%%", tostring(i.e.recipe.name), i.profit, i.invest, below)
      end
    end
  end
  expect_eq(res.minText, below .. "% · " .. ES.Money(1), "el mínimo como texto")
  -- En porcentaje sigue valiendo el mínimo en oro: por encima de lo que deja el kit, fuera
  local value = ES.Earn.LineValue(idea)
  ES.db.earnMinProfit = math.floor(value) + 1
  ES.Earn:Clear()
  res = ES.Earn:Ideas()
  expect(not Find(res.ideas), "con un %d%% y un mínimo en oro de %d sale el kit, que deja %.0f", below, ES.db.earnMinProfit, value)
  for _, list in ipairs({ res.batch, res.vendor }) do
    for _, i in ipairs(list) do
      expect(i.custom or ES.Earn.LineValue(i) >= ES.db.earnMinProfit, "%s deja menos que el mínimo en oro", tostring(i.e.recipe.name))
    end
  end
  ES.db.earnMinProfit = 1
  ES.db.earnMinPct = above
  ES.Earn:Clear()
  expect(not Find(ES.Earn:Ideas().ideas), "con un mínimo del %d%% sale el kit (%.1f%%)", above, ratio)
  -- En oro, el margen de siempre (10%): si el kit deja menos, no sale ni sin mínimo
  ES.db.earnMinMode, ES.db.earnMinProfit = nil, 0
  ES.Earn:Clear()
  expect_eq(Find(ES.Earn:Ideas().ideas) ~= nil, ratio >= 10, "en oro, el margen interno del 10%")
end, { state = "full" })

test("mínimo en porcentaje: el botón g / % y el deslizador", function()
  OpenPage("money")
  local page = ES.earnPage
  ES:RenderEarn()
  expect_eq(page.minMode:GetText(), ES.L["Oro"], "empieza en oro (el botón dice Oro, no g)")
  -- El botón va a la derecha del deslizador, no encima: el texto del mínimo no se
  -- corta contra él ("Minimum: 10% · 2...")
  expect(page.minLabel._anchorTo ~= page.minMode, "el texto del mínimo acaba en el botón: se corta")
  expect_eq(page.minBox._anchorTo, page.minMode, "el deslizador, a la izquierda del botón")
  page.minMode._scripts.OnClick(page.minMode)
  expect_eq(ES.Earn.MinMode(), "pct", "el botón pasa a porcentaje")
  expect_eq(page.minMode:GetText(), "%", "el botón dice %")
  -- (con el mínimo en oro, que sigue valiendo: el de por defecto)
  local gold = ES.Money(ES.Earn.DEFAULT_MIN_LINE)
  local function Label(pct) return string.format(ES.L["Mínimo: %s"], pct .. "% · " .. gold) end
  expect_eq(page.minLabel:GetText(), Label(ES.Earn.DEFAULT_MIN_PCT), "texto del mínimo por defecto")
  local savedAfter = C_Timer.After
  C_Timer.After = function(_, fn) fn() end
  page.minSlider._scripts.OnValueChanged(page.minSlider, 6)
  expect_eq(ES.Earn.MinPct(), ES.Earn.MIN_PCT_STEPS[6], "el deslizador fija el porcentaje")
  expect_eq(page.minLabel:GetText(), Label(ES.Earn.MIN_PCT_STEPS[6]), "texto del deslizador")
  -- Al 0%: solo el oro
  page.minSlider._scripts.OnValueChanged(page.minSlider, 1)
  expect_eq(page.minLabel:GetText(), string.format(ES.L["Mínimo: %s"], gold), "al 0%, solo el oro")
  page.minSlider._scripts.OnValueChanged(page.minSlider, 6)
  C_Timer.After = savedAfter
  -- De vuelta a oro: el mínimo en oro de antes, intacto
  local flat = ES.Earn.MinLineProfit()
  page.minMode._scripts.OnClick(page.minMode)
  expect_eq(ES.Earn.MinMode(), "flat", "el botón vuelve a oro")
  expect_eq(ES.Earn.MinLineProfit(), flat, "el mínimo en oro no cambia")
  expect_eq(page.minLabel:GetText(), string.format(ES.L["Mínimo: %s"], ES.Money(flat)), "texto en oro")
  expect_eq(ES.Earn.MinPct(), ES.Earn.MIN_PCT_STEPS[6], "el porcentaje se guarda para la próxima vez")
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
  ES.db.earnMinProfit = 1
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

-- Con el mínimo en porcentaje, los materiales para vender (que no se invierten) se quedaban
-- sin mínimo y salían hasta los de unos cobres: siguen con el mínimo en oro
test("materiales que no usas: con el mínimo en porcentaje, el mínimo en oro", function()
  local POWDER = 10505 -- Solid Blasting Powder
  BAGS[POWDER] = 20
  local function Has()
    for _, it in ipairs((ES.Earn:Leftovers())) do if it.itemID == POWDER then return it end end
  end
  ES.db.earnMinMode, ES.db.earnMinPct, ES.db.earnMinProfit = "pct", 10, 1
  local it = Has()
  expect(it, "Solid Blasting Powder no sale con un mínimo de 1c: la prueba no prueba nada")
  if not it then return end
  ES.db.earnMinProfit = math.floor(it.value) + 1
  expect(not Has(), "en porcentaje, sale aunque valga %.0f y el mínimo en oro sea %d", it.value, ES.db.earnMinProfit)
end, { state = "full" })

test("materiales que no usas: quitar uno con la X y recuperarlo con la fila del final", function()
  local POWDER = 10505
  BAGS[POWDER] = 20
  ES.db.earnMinProfit = 1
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
  ES.db.earnMinProfit = 1 -- (todas las que dejan algo)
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

-- Las filas pintadas guardan sus funciones de clic, tooltip y − / +, y con ellas la idea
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
    page.calButton._scripts.OnClick(page.calButton)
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

-- Las recetas que piden una estación de campamento o de un sitio fijo no se proponen
-- (openspec route-crafting-stations, como en las rutas; Discord: proponía recetas de
-- cocina que piden una estación cara). Viridian Dye (Fermenter), sabida, barata de hacer
-- y cara de vender: sin la estación en los datos sale (la prueba mira lo que debe); con
-- ella, ni en las ideas ni entre las recetas para aprender
test("no propone recetas que piden una estación de campamento o fija (Viridian Dye)", function()
  local VIRIDIAN, DYE, VINE, VIAL = 1249632, 249431, 249274, 8925
  SKILLS[ES.Data.Alchemy.skillLine] = { 260, 300 }
  SetPrice(VINE, 10, 500)
  SetPrice(VIAL, 10, 500)
  SetPrice(DYE, 50000, 40)
  KNOWN_SPELLS[VIRIDIAN] = true
  ES.CheckLearned()
  local function Proposed()
    local res = Ideas()
    for _, list in ipairs({ res.ideas or {}, res.learnable or {} }) do
      for _, i in ipairs(list) do if i.e.id == VIRIDIAN then return true end end
    end
    return false
  end
  ES.Data.StationRecipes[VIRIDIAN] = nil
  local before = Proposed()
  ES.Data.StationRecipes[VIRIDIAN] = 2248
  expect(before, "sin la estación, Ganar dinero no propone Viridian Dye: la prueba no prueba nada")
  expect(not Proposed(), "Ganar dinero propone Viridian Dye, que pide el Fermenter")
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
  ES.db.earnMinProfit = 1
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
          t[#t + 1] = Plain(r.title:GetText()) .. " = " .. Plain(r.value:GetText())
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
    -- Fabricas 2 kits: las bolsas cambian y las dos ventanas se repintan con el lote nuevo
    BAGS[kit] = 2
    FireEvent("BAG_UPDATE_DELAYED")
    RunTimers(1)
    local after = Big()
    expect(after ~= before, "la pestaña sigue con el lote de antes de fabricar: %s", after)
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

-- El beneficio descuenta el depósito de la duración a la que anuncia el lote (el
-- selector del asistente: 2 h por defecto). Antes, siempre 24 h: 12 veces el depósito
-- de verdad (Turtle Scale Helm, que vale 77s 80c en el vendedor: 46s 68c por casco)
test("el depósito de Ganar dinero es el de la duración de las subastas del lote", function()
  local kit = KitBatch()
  local vendor = ES:VendorSellPrice(kit)
  expect(vendor and vendor > 0, "el kit no tiene precio de vendedor: la prueba no prueba nada")
  local function KitEntry()
    for _, idea in ipairs(Ideas().ideas) do if idea.e.itemID == kit then return idea.e end end
  end
  ES.db.assistant = ES.db.assistant or {}
  local saved = ES.db.assistant.batchHours
  local ok, err = pcall(function()
    for _, h in ipairs({ 2, 8, 24 }) do
      ES.db.assistant.batchHours = h ~= 2 and h or nil
      local e = expect(KitEntry(), "el kit no sale en Ganar dinero con subastas de %d h", h)
      local deposit = ES.Planner.AuctionCosts(vendor, { hours = h, neutral = ES:IsNeutralAH() })
      expect_near(e.deposit, deposit, 0.01, string.format("depósito con subastas de %d h", h))
      expect_near(e.ahNet, e.ahPrice * (1 - e.cut) - deposit, 0.01, string.format("lo que te queda con subastas de %d h", h))
    end
  end)
  ES.db.assistant.batchHours = saved
  if not ok then error(err, 0) end
end, { state = "full" })
