-- Calculadora: cuánto ganas con una receta, como en una hoja de cálculo

local Calc

local function SetPrice(itemID, price, qty)
  local scan = ES.db.scans[ES:RealmKey()]
  qty = qty or 50
  scan.items[itemID] = { listings = 5, quantity = qty, minUnit = price, avgUnit = price, sellers = 3, topShare = 0.3,
    median = price, ladder = { price, qty } }
end

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la pestaña se abre: " .. state, function()
    OpenPage("calc")
    expect(ES:GetMainFrame().pages.calc:IsShown(), "la página no se ve")
  end, { state = state })
end

test("con un cálculo guardado, la pestaña lo pinta", function()
  ES.Calc:Add("Leatherworking", 2152)
  OpenPage("calc")
  RunTimers()
end, { state = "full" })

test("dinero escrito a mano: plata, oro y cobre", function()
  Calc = ES.Calc
  expect_eq(Calc.ParseMoney("2,7"), 270, "2,7 = 2s 70c")
  expect_eq(Calc.ParseMoney("2.7"), 270, "2.7")
  expect_eq(Calc.ParseMoney("1g 20s 5c"), 12005, "1g 20s 5c")
  expect_eq(Calc.ParseMoney("1o 20p 5c"), 12005, "en español")
  expect_eq(Calc.ParseMoney(""), nil, "vacío")
  expect_eq(Calc.ParseMoney("hola"), nil, "texto")
  expect_eq(Calc.FormatMoney(12005), "1g 20s 5c", "al revés")
  expect_eq(Calc.FormatMoney(0), "0c", "cero")
end, { boot = false })

test("una receta con precios conocidos: la cuenta hecha a mano", function()
  -- Light Armor Kit: 1 Light Leather (25c); el kit a 1000c en la AH
  local r = ES.Data.Leatherworking.recipes[2152]
  local kit = r.out[1]
  SetPrice(2318, 25, 500)
  SetPrice(2934, 100000, 500)
  SetPrice(kit, 1000, 40)
  local c = ES.Calc:Add("Leatherworking", 2152)
  c.qty = 10
  local res = ES.Calc:Compute(c)
  expect(res and not res.missing, "faltan precios")
  expect_eq(res.cost, 250, "materiales de 10 kits")
  expect_eq(res.outN, 10 * r.out[2], "unidades fabricadas")
  local sale = res.ahSale
  note("venta %s, comisión %s, depósito %s, beneficio en la AH %s", tostring(sale), tostring(res.cut), tostring(res.deposit), tostring(res.profitAH))
  expect(sale and sale <= 1000 and sale >= 990, "venta %s: la subasta más barata o justo por debajo", tostring(sale))
  expect_near(res.profitAH, sale * res.outN * 0.95 - 250, 0.5, "beneficio en la AH = venta - 5% - materiales")
  expect_near(res.profitTrade, sale * res.outN - 250, 0.5, "beneficio por el chat (sin comisión)")
  expect_near(res.profitVendor, ES:VendorSellPrice(kit) * res.outN - 250, 0.5, "beneficio al vendedor")
end, { state = "full" })

-- Discord 21-12 (Thorium Grenade): los materiales salían al precio de la AH, pero la venta a
-- otro más bajo (el habitual + 15 %, Market:FairPrice) con la etiqueta «AH»
test("la venta es la subasta más barata, aunque esté por encima del precio habitual", function()
  local kit = ES.Data.Leatherworking.recipes[2152].out[1]
  SetPrice(2318, 25, 500)
  SetPrice(kit, 1000, 40)
  local M = ES.Market
  local saved = M.ReferencePrice
  M.ReferencePrice = function(self, id) if id == kit then return 300, 3, 0 end return saved(self, id) end
  local ok, err = pcall(function()
    expect(M:FairPrice(kit, 1000).inflated, "la prueba no llega al caso: el precio no sale inflado")
    local c = ES.Calc:Add("Leatherworking", 2152)
    local res = ES.Calc:Compute(c)
    expect_eq(res.sale, 1000, "venta por unidad (la más barata de la AH)")
    expect_eq(res.saleSource, "ah", "fuente")
    expect_near(res.profitAH, 1000 * res.outN * 0.95 - 25, 0.5, "beneficio en la AH")
    expect_eq(res.saleUsual, 300, "precio de los últimos días (para el tooltip)")
    -- El habitual, en el tooltip del precio de venta; con tu precio a mano, no
    OpenPage("calc")
    local box = ES:GetMainFrame().pages.calc.saleBox
    local function Usual()
      local found
      local add = GameTooltip.AddDoubleLine
      GameTooltip.AddDoubleLine = function(self, l, r, ...) if l == ES.L["Precio de los últimos días"] then found = r end return add(self, l, r, ...) end
      local okTip, errTip = pcall(box:GetScript("OnEnter"), box)
      GameTooltip.AddDoubleLine = add
      if not okTip then error(errTip, 0) end
      return found
    end
    expect_eq(Usual(), ES.Money(300), "el tooltip no dice el precio de los últimos días")
    c.sale, c.saleTime = 700, time() + 3600
    ES:RenderCalculator()
    expect_eq(Usual(), nil, "con un precio a mano no toca")
  end)
  M.ReferencePrice = saved
  if not ok then error(err, 0) end
end, { state = "full" })

test("materiales de la AH: se compran subiendo por la escalera, como en las rutas", function()
  -- Light Armor Kit pide 1 Light Leather: 20 a la venta a 25c y 1000 a 40c
  local scan = ES.db.scans[ES:RealmKey()]
  scan.items[2318] = { listings = 30, quantity = 1020, minUnit = 25, median = 40, ladder = { 25, 20, 40, 1000 } }
  SetPrice(2934, 100000, 500)
  local c = ES.Calc:Add("Leatherworking", 2152)
  c.qty = 50
  local res = ES.Calc:Compute(c)
  -- 20 × 25c + 30 × 40c = 1700c (no 50 × 25c = 1250c)
  expect_eq(res.cost, 1700, "materiales de 50 kits")
  local row
  for _, r in ipairs(res.rows) do if r.itemID == 2318 then row = r end end
  expect(row and row.source == "ah", "Light Leather no sale de la AH")
  expect_eq(row.total, 1700, "total de Light Leather")
  expect_eq(row.price, 34, "precio medio por unidad")
  -- Más de lo que hay a la venta: el resto, a la mediana (como las rutas)
  scan.items[2318] = { listings = 2, quantity = 20, minUnit = 25, median = 30, ladder = { 25, 10, 30, 10 } }
  c.qty = 30
  -- 10 × 25 + 10 × 30 + 10 × 30 (mediana) = 850
  expect_eq(ES.Calc:Compute(c).cost, 850, "con menos a la venta de lo que hace falta")
end, { state = "full" })

test("un precio escrito a mano manda hasta el siguiente escaneo", function()
  SetPrice(2318, 25, 500)
  SetPrice(2934, 100000, 500)
  local c = ES.Calc:Add("Leatherworking", 2152)
  c.prices[2318] = 40
  expect_eq(ES.Calc:Compute(c).cost, 40, "con el precio a mano")
  -- Escaneo nuevo (más reciente que el precio escrito): manda el escaneo
  NOW = NOW + 3600
  ES.db.scans[ES:RealmKey()].time = NOW
  expect_eq(ES.Calc:Compute(c).cost, 25, "tras escanear")
  expect_eq(c.prices[2318], nil, "el precio a mano caducado se quita")
end, { state = "full" })

test("Calculadora y Ganar dinero: mismo coste de materiales y misma venta", function()
  ES.db.earnMinProfit, ES.db.earnMinPct = 1, 0
  ES.Earn:Clear()
  local res = ES.Earn:Ideas()
  local checked, diffs = 0, {}
  for _, idea in ipairs(res.ideas) do
    if idea.sellWhere == "ah" and not idea.cooldown then
      local e = idea.e
      local c = ES.Calc:Add(idea.profKey, e.id)
      c.qty = 1
      local calc = ES.Calc:Compute(c)
      checked = checked + 1
      if math.abs((calc.cost or -1) - e.cost) > 0.5 then
        diffs[#diffs + 1] = string.format("%s: materiales %s en la Calculadora, %s en Ganar dinero", e.recipe.name, tostring(calc.cost), tostring(e.cost))
      end
      if math.abs((calc.ahSale or -1) - (idea.price or -2)) > 0.5 then
        diffs[#diffs + 1] = string.format("%s: venta %s en la Calculadora, %s en Ganar dinero", e.recipe.name, tostring(calc.ahSale), tostring(idea.price))
      end
    end
  end
  expect(checked > 0, "ninguna idea de AH para comparar")
  note("%d recetas comparadas", checked)
  expect(#diffs == 0, "%d diferencias:\n    %s", #diffs, table.concat(diffs, "\n    "))
end, { state = "full" })

test("un intermedio con enfriamiento (Mooncloth) se compra hecho, como en la Colección", function()
  -- Sabes fabricar Mooncloth (2 Felcloth), pero es una cada pocos días: la Mooncloth Bag
  -- la contaba a 93s en vez de los 60g de la AH
  KNOWN_SPELLS[18560] = true
  SetPrice(14256, 4694)    -- Felcloth: 46s 94c
  SetPrice(14342, 609999)  -- Mooncloth: 60g 99s 99c
  local c = ES.Calc:Add("Tailoring", 18445) -- Mooncloth Bag
  c.qty = 1
  local res = ES.Calc:Compute(c)
  local m
  for _, x in ipairs(res.made) do if x.itemID == 14342 then m = x end end
  expect(m, "Mooncloth no sale como intermedio")
  expect(m.cooldown, "no sabe que tiene enfriamiento")
  expect_eq(m.mode, "buy", "cómo se consigue")
  expect_eq(m.craftCost, 2 * 4694, "fabricarla")
  -- La misma Mooncloth que la Colección
  local coll
  for _, e in ipairs(ES.Collection:Build("Tailoring").entries) do
    if e.id == 18445 then
      for _, rg in ipairs(e.reagents or {}) do if rg.item == 14342 then coll = rg.cost end end
    end
  end
  expect_eq(m.buyCost, coll, "Mooncloth en la Calculadora y en la Colección")
  -- Con un clic se fabrica (si tienes el enfriamiento listo), y otro la vuelve a comprar
  ES.Calc:ToggleVia(c, m)
  expect_eq(c.via[14342], "craft", "elegido fabricarla")
  res = ES.Calc:Compute(c)
  for _, x in ipairs(res.made) do if x.itemID == 14342 then m = x end end
  expect_eq(m.mode, "craft", "tras el clic")
  ES.Calc:ToggleVia(c, m)
  expect_eq(c.via[14342], nil, "vuelve a lo de por defecto")
  OpenPage("calc")
  RunTimers()
end, { state = "full" })

test("quitar un cálculo", function()
  local a = ES.Calc:Add("Leatherworking", 2152)
  local b = ES.Calc:Add("Tailoring", 2385)
  ES.Calc:Remove(b.id)
  expect(ES.Calc:Find(b.id) == nil, "sigue ahí")
  expect(ES.Calc:Find(a.id), "se fue el otro")
  OpenPage("calc")
end, { state = "full" })

test("muchos cálculos guardados: la lista se desplaza con la rueda y sigue al elegido", function()
  -- (Discord: con muchos cálculos, la lista se salía por debajo del panel)
  for _ = 1, 10 do ES.Calc:Add("Leatherworking", 2152) end
  OpenPage("calc")
  RunTimers()
  local page = ES:GetMainFrame().pages.calc
  local scroll = page.listScroll
  expect(scroll, "la lista de guardados no tiene marco desplazable")
  expect(page.saved[1]:GetParent() == page.listChild, "las filas no van dentro del marco desplazable")
  -- (la guía, ES.UI.ScrollIndicator, no se comprueba: mide con GetHeight, que en el
  -- WoW simulado siempre da 100)
  expect(scroll.overflow, "10 cálculos caben en 100 px")
  expect_eq(scroll:GetVerticalScroll(), 0, "el nuevo (arriba) a la vista")
  -- Elegir el último: la lista baja hasta él (y no más allá del final)
  local list = ES.Calc:List()
  ES.Calc:Select(list[#list].id)
  ES:RenderCalculator()
  local maxScroll = 2 * 6 + 9 * 38 + 36 - 100
  expect_eq(scroll:GetVerticalScroll(), maxScroll, "con el último elegido")
  -- La rueda hacia arriba sube
  scroll:GetScript("OnMouseWheel")(scroll, 1)
  expect(scroll:GetVerticalScroll() < maxScroll, "la rueda no sube la lista")
  -- Se borran hasta quedar uno: no se queda desplazada ni con guía
  while #ES.Calc:List() > 1 do ES.Calc:Remove(ES.Calc:List()[1].id) end
  ES:RenderCalculator()
  expect(not scroll.overflow, "un cálculo no cabe")
  expect_eq(scroll:GetVerticalScroll(), 0, "desplazamiento con uno solo")
end, { state = "full" })

-- Spec recipe-search: en español la receta 6695 se llama «Mochila negra de seda» y
-- fabrica la «Talega de seda negra» (5765), que se aprende con el 5775 (Patrón: talega...)
local function CalcSearch(text)
  ES:SetLanguage("es")
  OpenPage("calc")
  RunTimers()
  local page = ES:GetMainFrame().pages.calc
  page.search:SetText(text)
  page.searchRefresh()
  local ids = {}
  for _, row in ipairs(page.results.rows) do
    if row:IsShown() and row.result then ids[#ids + 1] = row.result.id end
  end
  return ids, page
end

local function Has(ids, id)
  for _, x in ipairs(ids) do if x == id then return true end end
  return false
end

test("buscar en la Calculadora por el objeto fabricado o su pergamino", function()
  for _, text in ipairs({ "talega de seda", "Patrón: talega" }) do
    local ids = CalcSearch(text)
    expect(Has(ids, 6695), "«%s» no da la receta 6695 (%d resultados)", text, #ids)
  end
  expect(AllText():find("Mochila negra de seda", 1, true), "el resultado no dice «Mochila negra de seda»")
end)

test("la Calculadora no busca por materiales", function()
  local ids, page = CalcSearch("tinte negro") -- material de la 6695 y de otras, sin receta propia
  expect_eq(#ids, 0, "resultados con «tinte negro»")
  expect_eq(page.results.rows[1].text:GetText(), ES.L["Sin resultados"], "primera fila")
end)

-- (captura de Bruno, 11 dic 2026: «you buy it ready-made · not the ch…»)
test("la fila de un intermedio no se corta: si no cabe, la nota va en una segunda línea", function()
  -- Sabes Bolt of Silk Cloth (4 Silk Cloth) y fabricarla sale más barato que comprarla:
  -- con un clic la compras hecha y la fila dice «lo compras hecho · no es lo más barato»
  KNOWN_SPELLS[3839] = true
  SetPrice(4306, 100)   -- Silk Cloth: 1s
  SetPrice(4305, 1000)  -- Bolt of Silk Cloth: 10s (fabricarla, 4s)
  local c = ES.Calc:Add("Tailoring", 8760) -- Azure Silk Hood
  local res = ES.Calc:Compute(c)
  local m
  for _, x in ipairs(res.made) do if x.itemID == 4305 then m = x end end
  expect(m, "Bolt of Silk Cloth no sale como intermedio")
  expect_eq(m.mode, "craft", "lo de por defecto: lo más barato")
  ES.Calc:ToggleVia(c, m)
  ES.Calc:Select(c.id)
  OpenPage("calc")
  local page = ES:GetMainFrame().pages.calc
  local function Plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local function Source()
    for _, row in ipairs(page.madeRows or {}) do
      if row:IsShown() and row.m and row.m.itemID == 4305 then return row.source end
    end
  end
  -- Medida a ojo: 5 px por letra. La hoja, ancha: todo en una línea
  local W = 5
  local L = ES.L
  for _, lang in ipairs({ "es", "en", "de", "fr", "ru" }) do
    ES:SetLanguage(lang)
    RunTimers()
    page = ES:GetMainFrame().pages.calc
    page.sheet.GetWidth = function() return 900 end
    ES:RenderCalculator()
    local fs = Source()
    expect(fs, "%s: no sale la fila del intermedio", lang)
    fs.GetUnboundedStringWidth = function(self) return W * #Plain(self._text) end
    ES:RenderCalculator()
    local full = L["lo compras hecho"] .. L[" · no es lo más barato"]
    expect_eq(Plain(fs:GetText()), full, lang .. ": ancha, en una línea")
    expect(not fs.twoLines, "%s: ancha, partida en dos", lang)
    -- Estrecha (como la captura): el estado arriba y la nota debajo, entera y sin « · »
    local room = W * #full - 40
    page.sheet.GetWidth = function() return room + 12 + (196 + 14 + 4) + 104 end
    ES:RenderCalculator()
    local lines = {}
    for line in (Plain(fs:GetText()) .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    expect(fs.twoLines, "%s: estrecha y sigue en una línea", lang)
    expect_eq(#lines, 2, lang .. ": líneas")
    expect_eq(lines[1], L["lo compras hecho"], lang .. ": primera línea")
    expect(not lines[2]:find("·", 1, true) and not lines[2]:find("^%s*%-"), "%s: la nota lleva su separador: %s", lang, lines[2])
    expect(L[" · no es lo más barato"]:find(lines[2], 1, true), "%s: la nota no está entera: %s", lang, lines[2])
    expect(W * #lines[1] <= room and W * #lines[2] <= room, "%s: ni en dos líneas cabe", lang)
    fs.GetUnboundedStringWidth = nil
  end
  page.sheet.GetWidth = nil
  ES:SetLanguage("es")
end, { state = "full" })
