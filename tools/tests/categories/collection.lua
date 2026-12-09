-- Colección de recetas: cuántas tienes de cada profesión y dónde conseguir las demás

for _, state in ipairs({ "empty", "scan", "full" }) do
  test("la portada y la colección de cada profesión se abren: " .. state, function()
    OpenPage("patterns")
    for _, prof in ipairs(ProfessionKeys()) do
      ES:SelectPage("pattern:" .. prof)
      RunTimers()
      expect(ES:GetMainFrame().pages["pattern:" .. prof]:IsShown(), "la colección de %s no se ve", prof)
    end
  end, { state = state })
end

test("las cuentas de una profesión cuadran", function()
  local known = {}
  local n = 0
  for id, r in pairs(ES.Data.Tailoring.recipes) do
    if r.fee and n < 7 then KNOWN_SPELLS[id], known[id], n = true, true, n + 1 end
  end
  SKILLS[ES.Data.Tailoring.skillLine] = { 120, 150 }
  local res = ES.Collection:Build("Tailoring")
  expect_eq(res.total, #res.entries, "total = recetas listadas")
  local k, sumTotal, sumKnown = 0, 0, 0
  for _, e in ipairs(res.entries) do
    if e.known then k = k + 1 end
    expect(e.known == (KNOWN_SPELLS[e.id] == true), "%s: sabida %s", tostring(e.recipe.name), tostring(e.known))
    expect(res.by[e.main], "%s: fuente %s desconocida", tostring(e.recipe.name), tostring(e.main))
  end
  for _, b in pairs(res.by) do sumTotal, sumKnown = sumTotal + b.total, sumKnown + b.known end
  expect_eq(res.known, k, "sabidas")
  expect_eq(res.known, 7, "sabidas (las 7 marcadas)")
  expect_eq(sumTotal, res.total, "suma por fuente")
  expect_eq(sumKnown, res.known, "sabidas por fuente")
  local pk, pt = ES.Collection:Progress("Tailoring")
  expect_eq(pk, 7, "progreso de la portada: sabidas")
  expect(pt >= res.total - 50 and pt > 0, "progreso de la portada: total %d (colección %d)", pt, res.total)
end)

test("una receta de instructor que no tienes: dónde y si ya puedes aprenderla", function()
  SKILLS[ES.Data.Tailoring.skillLine] = { 100, 150 }
  local res = ES.Collection:Build("Tailoring")
  local found
  for _, e in ipairs(res.entries) do
    if not e.known and e.recipe.fee and e.recipe.train and e.recipe.train <= 100 then found = e break end
  end
  expect(found, "ninguna receta de instructor por debajo de 100")
  local trainer = false
  for _, s in ipairs(found.sources) do if s.kind == "trainer" then trainer = true end end
  expect(trainer, "%s no dice que es de instructor", tostring(found.recipe.name))
  expect(found.learnableNow, "%s (instructor, nivel %d) no sale como que ya puedes aprenderla", tostring(found.recipe.name), found.recipe.train)
  expect(#res.next > 0, "sin «siguientes recetas»")
end)

-- Spec recipe-requirements: los pergaminos que piden especialización lo dicen, como las
-- de instructor (antes solo salía en las de instructor)
test("una receta de pergamino de especialización dice cuál pide", function()
  SKILLS[ES.Data.Leatherworking.skillLine] = { 250, 300 }
  OpenPage("patterns")
  ES:SelectPage("pattern:Leatherworking")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Leatherworking"].collectionFrame
  expect(frame and frame.data, "la colección de Peletería no se ha pintado")
  local e
  for _, x in ipairs(frame.data.entries) do if x.id == 19066 then e = x end end -- Frostsaber Boots
  expect(e, "Frostsaber Boots no está en la colección de Peletería")
  expect(e.recipe.scroll, "Frostsaber Boots no es de pergamino: la prueba no prueba nada")
  ES:SelectCollectionEntry(frame, e)
  RunTimers()
  local want = string.format(ES.L["solo con la especialización %s"], "Tribal")
  expect(AllText():find(want, 1, true), "la ficha de Frostsaber Boots no dice «%s»", want)
end)

test("una receta de especialización que no tienes no sale como «puedes aprenderla ya»", function()
  SKILLS[ES.Data.Engineering.skillLine] = { 270, 300 }
  local function Entry()
    for _, e in ipairs(ES.Collection:Build("Engineering").entries) do
      if e.id == 12758 then return e end -- Goblin Rocket Helmet (instructor de Goblin, 245)
    end
  end
  local e = expect(Entry(), "Goblin Rocket Helmet no está en la colección")
  expect(not e.learnableNow, "sin Goblin Engineering, Goblin Rocket Helmet sale como «puedes aprenderla ya»")
  KNOWN_SPELLS[20222] = true -- Goblin Engineering
  expect(Entry().learnableNow, "con Goblin Engineering, Goblin Rocket Helmet no sale como «puedes aprenderla ya»")
end)

-- Spec recipe-requirements: su instructor no enseña las Discolored Healing Potion hasta
-- hacer una misión (Discord 2026-11-23). La ficha lo dice y no sale como «puedes aprenderla ya»
test("una Discolored sin la misión: la ficha dice qué misión es y no se puede aprender ya", function()
  local LESSER = 1244645
  FACTION = "Horde"
  SKILLS[ES.Data.Alchemy.skillLine] = { 100, 150 }
  OpenPage("patterns")
  ES:SelectPage("pattern:Alchemy")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Alchemy"].collectionFrame
  expect(frame and frame.data, "la colección de Alquimia no se ha pintado")
  local e
  for _, x in ipairs(frame.data.entries) do if x.id == LESSER then e = x end end
  e = expect(e, "Lesser Discolored Healing Potion no está en la colección")
  expect(not e.learnableNow, "sin la misión sale como «puedes aprenderla ya»")
  expect(e.questFirst and e.questFirst.npc == 1937, "no pide la misión de Apothecary Renferrel")
  ES:SelectCollectionEntry(frame, e)
  RunTimers()
  local want = string.format(ES.L["Antes: una misión de %s"], "Apothecary Renferrel")
  expect(AllText():find(want, 1, true), "la ficha no dice «%s»", want)
  -- Vista en la lista de Renferrel: ya se puede aprender
  ES.db.unlockSeen = { [ES:CharKey()] = { [LESSER] = true } }
  for _, x in ipairs(ES.Collection:Build("Alchemy").entries) do
    if x.id == LESSER then expect(x.learnableNow and not x.questFirst, "desbloqueada, no sale como «puedes aprenderla ya»") end
  end
end)

-- Magnus Frostwake, el vendedor de planos de Herrería de Caer Darrow, es un fantasma: no
-- se ve sin el abalorio Spectral Essence (un jugador, por correo). Su receta lo dice
test("una receta de Magnus Frostwake avisa de que es un fantasma (Spectral Essence)", function()
  local MAGNUS = 11278
  local WP = ES.Waypoints
  local short, long = WP.NPCNote(MAGNUS)
  expect(short and long, "Magnus Frostwake no tiene nota")
  expect(long:find("Kirtonos the Herald", 1, true), "la nota no dice qué misión da el abalorio: %s", long)
  expect(WP.NPCNote(10637) == nil, "Malyfous Darkhammer (no es un fantasma) tiene nota")
  SKILLS[ES.Data.Blacksmithing.skillLine] = { 275, 300 }
  OpenPage("patterns")
  ES:SelectPage("pattern:Blacksmithing")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Blacksmithing"].collectionFrame
  expect(frame and frame.data, "la colección de Herrería no se ha pintado")
  local e
  for _, x in ipairs(frame.data.entries) do
    for _, src in ipairs(x.sources or {}) do
      if src.kind == "vendor" and src.vendors and #src.vendors == 1 and src.vendors[1] == MAGNUS then e = e or x end
    end
  end
  e = expect(e, "ninguna receta de Herrería la vende solo Magnus Frostwake")
  ES:SelectCollectionEntry(frame, e)
  RunTimers()
  local text = AllText()
  expect(text:find("Magnus Frostwake", 1, true), "la ficha de %s no dice que la vende Magnus Frostwake", tostring(e.recipe.name))
  expect(text:find(short, 1, true), "la ficha de %s no avisa de que Magnus es un fantasma («%s»)", tostring(e.recipe.name), short)
end)

-- Un jugador (Discord, 7/12): en Recetas, al pasar el ratón por el icono de un
-- encantamiento no salía nada (no fabrica un objeto: el tooltip era solo el del objeto).
-- Ahora sale el del hechizo de la receta, que dice qué hace; con objeto, el del objeto
local function IconTooltip(profKey, recipeID)
  SKILLS[ES.Data[profKey].skillLine] = { 300, 300 }
  OpenPage("patterns")
  ES:SelectPage("pattern:" .. profKey)
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:" .. profKey].collectionFrame
  expect(frame and frame.data, "la colección de %s no se ha pintado", profKey)
  local e
  for _, x in ipairs(frame.data.entries) do if x.id == recipeID then e = x end end
  e = expect(e, "la receta %d no está en la colección de %s", recipeID, profKey)
  ES:SelectCollectionEntry(frame, e)
  RunTimers()
  local shown = {}
  local saved = { GameTooltip.SetHyperlink, GameTooltip.SetSpellByID, GameTooltip.Show }
  GameTooltip.SetHyperlink = function(_, link) shown[#shown + 1] = link end
  GameTooltip.SetSpellByID = function(_, id) shown[#shown + 1] = "spell:" .. id end
  GameTooltip.Show = function() shown.visible = true end
  local icon = frame.detail.icon
  local ok, err = pcall(icon:GetScript("OnEnter"), icon)
  GameTooltip.SetHyperlink, GameTooltip.SetSpellByID, GameTooltip.Show = saved[1], saved[2], saved[3]
  if not ok then error(err, 0) end
  return shown, e
end

test("Recetas: el icono de un encantamiento enseña qué hace (el tooltip del hechizo)", function()
  local shown, e = IconTooltip("Enchanting", 20035) -- Enchant 2H Weapon - Major Spirit
  expect(not e.itemID, "Enchant 2H Weapon - Major Spirit fabrica un objeto: la prueba no prueba nada")
  expect(shown.visible, "pasar el ratón por el icono del encantamiento no enseña nada")
  expect_eq(shown[1], "spell:20035", "tooltip del icono")
end)

test("Recetas: el icono de lo que fabrica un objeto enseña el objeto", function()
  local shown, e = IconTooltip("Alchemy", 17636) -- Flask of Distilled Wisdom
  expect(e.itemID, "Flask of Distilled Wisdom no fabrica un objeto")
  expect(shown.visible, "pasar el ratón por el icono no enseña nada")
  expect_eq(shown[1], "item:" .. e.itemID, "tooltip del icono")
end)

-- Spec recipe-search: en español la receta 6695 se llama «Mochila negra de seda» (como en
-- la ventana de profesión), pero lo que fabrica es la «Talega de seda negra» (5765)
local function SearchTailoring(text)
  ES:SetLanguage("es")
  OpenPage("patterns")
  ES:SelectPage("pattern:Tailoring")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Tailoring"].collectionFrame
  expect(frame, "la colección de Sastrería no se ha pintado")
  frame.search:SetText(text)
  ES:RenderCollection(frame)
  for _, e in ipairs(frame.list or {}) do
    if e.id == 6695 then return e, frame end
  end
  return nil, frame
end

test("buscar «talega» en Recetas encuentra la Mochila negra de seda", function()
  local e, frame = SearchTailoring("talega")
  expect(e, "«talega» no encuentra la receta 6695 (%d recetas en la lista)", #(frame.list or {}))
  expect_eq(e.recipe.name, "Mochila negra de seda", "nombre que se muestra")
  expect(AllText():find("Mochila negra de seda", 1, true), "la fila no dice «Mochila negra de seda»")
end)

test("buscar en Recetas no depende de que el juego tenga el objeto cargado", function()
  UNCACHED[5765], UNCACHED[2325] = true, true -- Talega de seda negra y Tinte negro
  expect(SearchTailoring("tinte negro"), "sin caché, «tinte negro» (material) no encuentra la receta 6695")
  expect(SearchTailoring("talega"), "sin caché, «talega» no encuentra la receta 6695")
end)

-- Discord 2026-11-29: «black gloves» no encontraba nada en Recetas de Sastrería. Black
-- Gloves, Black Cord y Black Slippers (y sus otros colores) tienen amarilla == gris en el
-- cliente y gen_profession.py las dejaba fuera de los datos. Son naranjas hasta ahí
test("Recetas encuentra las de amarilla == gris (Black Gloves, Black Cord, Black Slippers)", function()
  ES:SetLanguage("en")
  OpenPage("patterns")
  ES:SelectPage("pattern:Tailoring")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Tailoring"].collectionFrame
  expect(frame, "la colección de Sastrería no se ha pintado")
  for _, want in ipairs({ { 1257476, "black gloves", 240 }, { 1257447, "black cord", 195 }, { 1257429, "black slippers", 145 } }) do
    local id, text, grey = want[1], want[2], want[3]
    local r = expect(ES.Data.Tailoring.recipes[id], "la receta %d (%s) no está en los datos", id, text)
    expect(r.t[2] == grey and r.t[4] == grey, "%s: umbrales %d/%d (amarilla == gris = %d)", text, r.t[2], r.t[4], grey)
    expect_eq(ES.Planner.Chance(r.t, grey - 1), 1, text .. ": naranja un punto antes de gris")
    expect_eq(ES.Planner.Chance(r.t, grey), 0, text .. ": gris en " .. grey)
    frame.search:SetText(text)
    ES:RenderCollection(frame)
    local found = false
    for _, e in ipairs(frame.list or {}) do if e.id == id then found = true end end
    expect(found, "«%s» no la encuentra en Recetas (%d en la lista)", text, #(frame.list or {}))
  end
end)

-- Mooncloth Bag pide 1 Mooncloth, que se fabrica con 2 Felcloth pero tiene enfriamiento
-- (una cada pocos días). Salía a 93s (2 Felcloth) en vez de los 60g de la AH
local function SetPrice(itemID, price)
  ES.db.scans[ES:RealmKey()].items[itemID] = { listings = 5, quantity = 50, minUnit = price, avgUnit = price,
    sellers = 3, topShare = 0.3, median = price, ladder = { price, 50 } }
end

local function MoonclothCost()
  for _, e in ipairs(ES.Collection:Build("Tailoring").entries) do
    if e.id == 18445 then -- Mooncloth Bag
      for _, rg in ipairs(e.reagents or {}) do
        if rg.item == 14342 then return rg.cost, rg.kinds end
      end
    end
  end
end

test("un material con enfriamiento (Mooncloth) se compra en la AH, no se fabrica", function()
  SetPrice(14256, 4694)    -- Felcloth: 46s 94c
  SetPrice(14342, 609999)  -- Mooncloth: 60g 99s 99c
  local cost, kinds = MoonclothCost()
  expect_eq(cost, 609999, "Mooncloth de la Mooncloth Bag")
  expect(kinds and kinds.ah, "la Mooncloth no sale comprada en la AH")
  -- Si no hay ninguna a la venta, no se fabrica: Mooncloth pide el Moonwell, de sitio
  -- fijo, y lo intermedio que pide estación no se fabrica (openspec
  -- route-crafting-stations, Data/Stations.lua): sin precio
  ES.db.scans[ES:RealmKey()].items[14342] = nil
  cost = MoonclothCost()
  expect(cost == nil, "sin Mooncloth en la AH, se fabrica (%s), y pide el Moonwell", tostring(cost))
  -- (sin el Moonwell en los datos, sí: 2 Felcloth)
  ES.Data.StationRecipes[18560] = nil
  cost = MoonclothCost()
  expect_eq(cost, 2 * 4694, "sin Mooncloth en la AH ni estación: fabricada")
end)

-- Robe of Winter Night (Discord 2026-11-27): la ficha decía «Vender lo fabricado 40g25 (AH)»
-- con la más barata a 53g99. Era el precio inflado (referencia 35g × 1,15), pero no lo decía
test("Recetas: un precio inflado lo dice, con la más barata de ahora", function()
  local ROBE, RECIPE, NOW, REF = 14136, 18436, 539968, 350000
  SKILLS[ES.Data.Tailoring.skillLine] = { 245, 300 }
  for _, rg in ipairs(ES.Data.Tailoring.recipes[RECIPE].r) do SetPrice(rg[1], 100) end
  SetPrice(ROBE, NOW)
  local ref = ES.Market.ReferencePrice
  ES.Market.ReferencePrice = function(self, id)
    if id == ROBE then return REF, 3, 0 end
    return ref(self, id)
  end
  OpenPage("patterns")
  ES:SelectPage("pattern:Tailoring")
  RunTimers()
  local frame = ES:GetMainFrame().pages["pattern:Tailoring"].collectionFrame
  expect(frame and frame.data, "la colección de Sastrería no se ha pintado")
  local e
  for _, x in ipairs(frame.data.entries) do if x.id == RECIPE then e = x end end
  e = expect(e, "Robe of Winter Night no está en la colección")
  expect(e.fair and e.fair.inflated, "el precio de la AH no sale inflado: la prueba no prueba nada")
  expect_eq(e.sellWhere, "ah", "dónde se vende")
  ES:SelectCollectionEntry(frame, e)
  RunTimers()
  ES.Market.ReferencePrice = ref
  local text = AllText()
  expect(text:find(ES.L[" · ahora inflado"], 1, true), "la ficha no dice que está inflado")
  expect(text:find(ES.L["La más barata en la AH"], 1, true), "la ficha no dice la más barata de ahora")
  expect(text:find(ES.Money(NOW), 1, true), "la ficha no dice el precio de ahora (%s)", ES.Money(NOW))
  expect(text:find(ES.Money(402500), 1, true), "la ficha no cuenta al precio de los últimos días × 1,15 (40g 25s)")
end)

test("las recetas sabidas se guardan por personaje", function()
  SKILLS[ES.Data.Cooking.skillLine] = { 50, 75 }
  for id in pairs(ES.Data.Cooking.recipes) do KNOWN_SPELLS[id] = true break end
  ES.Collection:SaveKnown("Cooking")
  local mine = ES.db.known and ES.db.known[ES:CharKey()]
  expect(mine and mine.Cooking and #mine.Cooking >= 1, "no se guardaron")
end)

-- Por nombre y GUID, no por reino (el cliente de Forever ya no lo da: Keys.lua). En
-- Forever dos personajes de la cuenta pueden llamarse igual
test("recetas sabidas: dos personajes con el mismo nombre, y el alter sale con su nombre", function()
  SKILLS[ES.Data.Cooking.skillLine] = { 50, 75 }
  local first
  for id in pairs(ES.Data.Cooking.recipes) do first = id break end
  KNOWN_SPELLS[first] = true
  local guid = UnitGUID
  UnitGUID = function(u) if u == "player" then return "Player-6940-0000AAAA" end end
  ES.Collection:SaveKnown("Cooking")
  UnitGUID = function(u) if u == "player" then return "Player-6945-0000BBBB" end end
  KNOWN_SPELLS[first] = nil
  ES.Collection:SaveKnown("Cooking")
  local a, b = ES.db.known["Bruno-Player-6940-0000AAAA"], ES.db.known["Bruno-Player-6945-0000BBBB"]
  expect(a and b, "no se guardaron aparte")
  expect(#a.Cooking == #b.Cooking + 1, "uno pisó al otro (%d y %d recetas)", #a.Cooking, #b.Cooking)
  -- El segundo (no la sabe) ve que el primero sí, con su nombre
  local e
  for _, x in ipairs(ES.Collection:Build("Cooking").entries) do if x.id == first then e = x end end
  UnitGUID = guid
  e = expect(e, "la receta no sale en la colección")
  expect_eq(table.concat(e.alts or {}, ","), "Bruno", "alters que la saben")
end)
