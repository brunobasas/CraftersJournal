-- Datos generados (Data/*.lua): lo que el resto del addon da por hecho de ellos.
-- Si una prueba falla tras regenerar los datos, el generador ha cambiado algo.

local D

local function Each(fn)
  for _, prof in ipairs(ProfessionKeys()) do
    local data = ES.Data[prof]
    for id, r in pairs(data.recipes) do fn(prof, id, r) end
  end
end

local function Report(bad, what, max)
  if #bad == 0 then return end
  table.sort(bad)
  local shown = {}
  for i = 1, math.min(#bad, max or 12) do shown[i] = bad[i] end
  error(string.format("%d %s:\n    %s%s", #bad, what, table.concat(shown, "\n    "), #bad > #shown and "\n    …" or ""), 0)
end

test("las 8 profesiones tienen datos", function()
  for _, prof in ipairs(ProfessionKeys()) do
    local data = ES.Data[prof]
    expect(data and type(data.recipes) == "table" and next(data.recipes), "%s sin recetas", prof)
    expect(type(data.skillLine) == "number", "%s sin skillLine", prof)
    -- (Venenos no tiene rangos: su tope va por el nivel del personaje, levelCap)
    if data.levelCap then
      expect(#(data.ranks or {}) == 0, "%s: tope por nivel y con rangos", prof)
    else
      expect(#(data.ranks or {}) >= 3, "%s: rangos de instructor", prof)
    end
    expect(#(data.trainers or {}) > 0, "%s sin instructores", prof)
  end
end, { boot = false })

test("recetas: los cuatro niveles de color en orden", function()
  local bad = {}
  Each(function(prof, id, r)
    local t = r.t
    local ok = type(t) == "table" and #t == 4
    if ok then
      for i = 1, 4 do ok = ok and type(t[i]) == "number" and t[i] >= 0 and t[i] <= 400 end
      ok = ok and t[1] <= t[2] and t[2] <= t[3] and t[3] <= t[4]
    end
    if not ok then
      bad[#bad + 1] = string.format("%s %d %s: t = {%s}", prof, id, tostring(r.name),
        type(t) == "table" and table.concat({ tostring(t[1]), tostring(t[2]), tostring(t[3]), tostring(t[4]) }, ", ") or tostring(t))
    end
  end)
  -- (hay alguna así en los datos del cliente: Coarse/Heavy Sharpening Stone. Se guarda
  -- la lista: una nueva sale como cambio de la instantánea)
  table.sort(bad)
  note("%d recetas con los colores desordenados", #bad)
  snapshot("recetas con los colores desordenados", bad)
end, { boot = false })

-- rep = { facción, nivel } con los niveles del juego (FACTION_STANDING_LABEL: 5 amistoso,
-- 6 honorable, 7 venerado, 8 exaltado). ItemSparse los cuenta desde 0 (4 amistoso...):
-- sin sumarle 1, Mantle of the Timbermaw salía honorable y pide venerado
test("recetas: la reputación que piden, con los niveles del juego", function()
  local bad = {}
  Each(function(prof, id, r)
    if r.rep and not (type(r.rep[1]) == "number" and type(r.rep[2]) == "number" and r.rep[2] >= 5 and r.rep[2] <= 8) then
      bad[#bad + 1] = string.format("%s %d %s: rep = {%s, %s}", prof, id, tostring(r.name), tostring(r.rep[1]), tostring(r.rep[2]))
    end
  end)
  Report(bad, "recetas con un nivel de reputación por debajo de amistoso o fuera de rango")
  -- Timbermaw Hold (576)
  local cases = {
    { "Tailoring", 23663, "Mantle of the Timbermaw", 7 },  -- venerado
    { "Tailoring", 23662, "Wisdom of the Timbermaw", 6 },  -- honorable
    { "Alchemy", 17561, "Transmute: Earth to Water", 5 },  -- amistoso
    { "Enchanting", 23800, "Enchant Weapon - Agility", 6 },
    { "Leatherworking", 23704, "Timbermaw Brawlers", 7 },
  }
  for _, c in ipairs(cases) do
    local r = expect(ES.Data[c[1]].recipes[c[2]], "%s no está en %s", c[3], c[1])
    expect_eq(r.name, c[3], "receta %d", c[2])
    expect(r.rep and r.rep[1] == 576, "%s sin reputación con Timbermaw Hold", c[3])
    expect_eq(r.rep[2], c[4], c[3] .. ": nivel de reputación")
  end
end, { boot = false })

test("recetas: materiales y resultado con cantidades positivas", function()
  local bad = {}
  Each(function(prof, id, r)
    local where = string.format("%s %d %s", prof, id, tostring(r.name))
    if type(r.r) ~= "table" or #r.r == 0 then bad[#bad + 1] = where .. ": sin materiales" end
    for _, m in ipairs(r.r or {}) do
      if type(m[1]) ~= "number" or m[1] <= 0 or type(m[2]) ~= "number" or m[2] <= 0 then
        bad[#bad + 1] = string.format("%s: material {%s, %s}", where, tostring(m[1]), tostring(m[2]))
      end
    end
    -- (los encantamientos de equipo no dan objeto: sin out)
    if r.out and (type(r.out[1]) ~= "number" or r.out[1] <= 0 or type(r.out[2]) ~= "number" or r.out[2] <= 0) then
      bad[#bad + 1] = string.format("%s: resultado {%s, %s}", where, tostring(r.out[1]), tostring(r.out[2]))
    end
    if not r.out and prof ~= "Enchanting" then bad[#bad + 1] = where .. ": sin resultado" end
    if type(r.name) ~= "string" or r.name == "" then bad[#bad + 1] = where .. ": sin nombre" end
  end)
  Report(bad, "recetas con materiales o resultado raros")
end, { boot = false })

test("recetas: se aprenden de algún sitio", function()
  -- fee/train (instructor), basic (sola), trainer, scroll (pergamino: de dónde sale
  -- en Data/Sources.lua) o favor (Merchant's Favor)
  local bad = {}
  Each(function(prof, id, r)
    if not (r.fee or r.train or r.basic or r.trainer or r.scroll or r.favor or r.gone) then
      bad[#bad + 1] = string.format("%s %d %s", prof, id, tostring(r.name))
    end
  end)
  -- (de misión, especialización...: se guarda la lista, una nueva sale como cambio)
  table.sort(bad)
  note("%d recetas sin forma de aprenderlas en los datos", #bad)
  snapshot("recetas sin forma de aprenderlas", bad)
end, { boot = false })

-- Spec recipe-requirements. CurseForge: "filter and not include recipes that require a
-- specialization, like Tribal Leatherworking". Solo llevaban `spec` las de instructor de
-- especialización; los pergaminos que la piden (RequiredAbility del objeto en el
-- cliente) se colaban en la ruta: Frostsaber Boots en Peletería, Blazing Rapier en
-- Herrería
test("recetas de especialización: también las de pergamino llevan su especialización", function()
  local want = {
    { "Leatherworking", 19066, "Frostsaber Boots", "Tribal" },
    { "Leatherworking", 19059, "Volcanic Leggings", "Elemental" },
    { "Leatherworking", 19085, "Black Dragonscale Breastplate", "Dragonscale" },
    { "Blacksmithing", 16978, "Blazing Rapier", "Swordsmith" },
    { "Blacksmithing", 16973, "Enchanted Battlehammer", "Hammersmith" },
    { "Blacksmithing", 16970, "Dawn's Edge", "Axesmith" },
    { "Blacksmithing", 15296, "Dark Iron Plate", "Armorsmith" },
    { "Blacksmithing", 16995, "Heartseeker", "Weaponsmith" },
    { "Engineering", 23078, "Goblin Jumper Cables XL", "Goblin" },
    { "Engineering", 23129, "World Enlarger", "Gnomish" },
    { "Engineering", 23096, "Alarm-O-Bot", "Gnomish" },
    -- (de instructor de especialización: ya la llevaban)
    { "Engineering", 12758, "Goblin Rocket Helmet", "Goblin" },
  }
  local bad = {}
  for _, w in ipairs(want) do
    local r = ES.Data[w[1]].recipes[w[2]]
    if not r then bad[#bad + 1] = string.format("%s %d %s: no está en los datos", w[1], w[2], w[3])
    elseif r.spec ~= w[4] then
      bad[#bad + 1] = string.format("%s %s: spec = %s (pide %s)", w[1], w[3], tostring(r.spec), w[4])
    end
  end
  Report(bad, "recetas de especialización sin su marca")
  -- Toda la lista, por profesión: una que gana o pierde la marca sale como cambio
  local list = {}
  Each(function(prof, id, r)
    if r.spec then
      list[prof] = list[prof] or {}
      table.insert(list[prof], string.format("%s (%s)", r.nameEN or r.name, r.spec))
    end
  end)
  local n = 0
  for _, l in pairs(list) do table.sort(l) n = n + #l end
  note("%d recetas de especialización", n)
  snapshot("recetas de especialización", list)
end, { boot = false })

-- Expert Cookbook y Expert First Aid - Under Wraps no piden nivel (cliente de Forever,
-- RequiredLevel 0; un jugador aprendió Experto de Cocina a nivel 33). Artesano: las
-- misiones Clamlette Surprise y Triage piden 35 (QuestieDB)
test("rangos de Cocina y Primeros auxilios: Experto no pide nivel, Artesano pide 35", function()
  for _, prof in ipairs({ "Cooking", "FirstAid" }) do
    local levels = {}
    for _, rank in ipairs(ES.Data[prof].ranks) do levels[rank[1]] = rank[4] end
    expect_eq(levels[225], 0, prof .. ": nivel de personaje de Experto (225)")
    expect_eq(levels[300], 35, prof .. ": nivel de personaje de Artesano (300)")
  end
end, { boot = false })

-- Change reagents-from-other-professions. CurseForge: "76 Mithril Ore that could be
-- smelted, and it tells me to buy bars". Minería no es una profesión del addon, pero su
-- fundición está en Data/Mining.lua para que la ruta de Herrería pueda fundir
test("Minería: solo la fundición, con lo que fabrica cada receta", function()
  local data = ES.Data.Mining
  expect(data and type(data.recipes) == "table", "sin ES.Data.Mining")
  local function Has(id, name, out, reagents)
    local r = data.recipes[id]
    expect(r, "falta %s (%d)", name, id)
    expect_eq(r.out and r.out[1], out, name .. ": lo que fabrica")
    local got = {}
    for _, rq in ipairs(r.r) do got[rq[1]] = rq[2] end
    for item, qty in pairs(reagents) do expect_eq(got[item], qty, string.format("%s: material %d", name, item)) end
  end
  Has(10097, "Smelt Mithril", 3860, { [3858] = 1 })
  Has(2659, "Smelt Bronze", 2841, { [2840] = 1, [3576] = 1 })
  Has(3569, "Smelt Steel", 3859, { [3575] = 1, [3857] = 1 })
  local bad, n = {}, 0
  for id, r in pairs(data.recipes) do
    n = n + 1
    if not r.out then bad[#bad + 1] = string.format("%d %s: sin out", id, tostring(r.name)) end
    if type(r.r) ~= "table" or #r.r == 0 then bad[#bad + 1] = string.format("%d %s: sin materiales", id, tostring(r.name)) end
    if r.fee or r.scroll or r.train then bad[#bad + 1] = string.format("%d %s: con instructor o pergamino", id, tostring(r.name)) end
  end
  Report(bad, "recetas de Minería raras")
  note("%d recetas de fundición", n)
  for _, p in ipairs(ES.PROFESSIONS) do expect(p.key ~= "Mining", "Minería no es una profesión del addon") end
end, { boot = false })

-- Spec recipe-trainers. Discord: la flecha de «Entrenar Soft-soled Linen Boots» llevaba a
-- Lawrence Schneider (Journeyman Tailor) y quien la enseñaba era Sellandus (Expert
-- Tailor). Forever bajó la receta de 80 a 55 (tramo de Aprendiz), pero la sigue
-- enseñando el instructor de Classic, el del tramo de Oficial. Los datos de Forever
-- decían que Lawrence también, y la receta se quedaba sin `tr`
test("Soft-soled Linen Boots la enseña Sellandus, no Lawrence Schneider", function()
  local r = expect(ES.Data.Tailoring.recipes[3845], "Soft-soled Linen Boots (3845) no está en los datos")
  local tr = expect(r.tr, "Soft-soled Linen Boots sin `tr`: la fila «Entrenar» lleva a cualquier instructor de Aprendiz")
  local has = {}
  for _, npc in ipairs(tr) do has[npc] = true end
  expect(has[5567], "Sellandus (5567) no está entre los que la enseñan")
  expect(not has[1300], "Lawrence Schneider (1300) está entre los que la enseñan")
end, { boot = false })

-- Jugador, 2026-11-28: a 180 la ruta mandaba a Hahrana Ironhide (Artesano, Feralas) a
-- aprender Nightscape Headband y no se la enseñaba. En Forever las del tramo 180-200 que en
-- Classic enseñaban Drakk Stonehand y Hahrana las enseñan Una y Telonis (Experto)
test("Nightscape Headband y las de su tramo las enseñan Una y Telonis, no Hahrana", function()
  local UNA, TELONIS, HAHRANA = 3007, 4212, 11098
  local bad = {}
  for _, id in ipairs({ 10499, 10507, 10511, 10518, 14930, 14932 }) do
    local r = ES.Data.Leatherworking.recipes[id]
    if not r then
      bad[#bad + 1] = string.format("%d: no está en los datos", id)
    else
      local has = {}
      for _, npc in ipairs(r.tr or {}) do has[npc] = true end
      if not (has[UNA] and has[TELONIS]) or has[HAHRANA] then
        bad[#bad + 1] = string.format("%s: tr = {%s}", tostring(r.name), table.concat(r.tr or {}, ", "))
      end
    end
  end
  Report(bad, "recetas de Peletería 180-200 que no llevan a Una y Telonis")
end, { boot = false })

-- Discord, 2026-11-26: en «Entrenar Artesano» de Peletería, la flecha decía «No se conoce
-- ninguno de tu bando cerca» a un jugador de la Alianza. El Artesano de la Alianza, Drakk
-- Stonehand, lleva el subtítulo «Master Leatherworking Trainer» (no «Master
-- Leatherworker») y gen_profession.py lo dejaba fuera: solo quedaba Hahrana (Horda)
test("cada rango de cada profesión tiene instructor para la Alianza y para la Horda", function()
  local WP = ES.Waypoints
  local bad = {}
  for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }) do
    for _, cap in ipairs({ 75, 150, 225, 300 }) do
      local sides = {}
      for _, npc in ipairs(WP.Trainers(prof, cap)) do
        local row = ES.Data.NPCs[npc]
        local side = row and row[2]
        if side == "" then sides.A, sides.H = true, true elseif side then sides[side] = true end
      end
      for _, side in ipairs({ "A", "H" }) do
        if not sides[side] then bad[#bad + 1] = string.format("%s %d: ninguno de %s", prof, cap, side) end
      end
    end
  end
  Report(bad, "rangos sin instructor de un bando")
  local drakk = {}
  for _, npc in ipairs(WP.Trainers("Leatherworking", 300)) do drakk[npc] = true end
  expect(drakk[11097], "Drakk Stonehand (11097) no enseña Artesano de Peletería")
end)

-- QuestieDB de noviembre perdió el bando de Dala Fairmaw (256629), la única que vende
-- Pattern: Mooncloth Reagent Bag: salía hostil a los dos ("X") y la ruta 1-300 de
-- Sastrería se paraba en 295. Quien vende algo es de algún bando
test("ningún vendedor es hostil a los dos bandos", function()
  local bad = {}
  for item, src in pairs(ES.Data.ItemSources) do
    for _, npc in ipairs(src.v or {}) do
      local row = ES.Data.NPCs[npc]
      if row and row[2] == "X" then bad[#bad + 1] = string.format("%s (%d) vende %d", row[1], npc, item) end
    end
  end
  Report(bad, "vendedores hostiles a los dos bandos")
  local dala = expect(ES.Data.NPCs[256629], "Dala Fairmaw (256629) no está en los datos")
  expect_eq(dala[2], "", "bando de Dala Fairmaw")
end, { boot = false })

-- Parche de diciembre de 2026 (spec forever-patch-reagents): Forever cambió los reactivos
-- de 191 recetas (las de reputación más baratas, Runecloth Bag sin tintes...) y nuestros CSV
-- de tools/wago son de antes. tools/forever/reagent_changes.csv trae la lista nueva completa
-- de cada una y gen_profession.py la pone en Data/*.lua
test("recetas con reactivos nuevos de Forever: Data/*.lua lleva los de reagent_changes.csv", function()
  local f = assert(io.open(ADDON_DIR .. "/tools/forever/reagent_changes.csv", "rb"))
  local bad, n = {}, 0
  local header = true
  for line in f:lines() do
    line = line:gsub("\r$", "")
    if line:sub(1, 1) ~= "#" and line ~= "" then
      if header then
        header = false
      else
        local prof, spell, list = line:match("^(%a+),(%d+),.-,([%d:;]+),")
        expect(prof, "fila sin leer: %s", line)
        spell = tonumber(spell)
        local data = ES.Data[prof]
        local r = data and data.recipes[spell]
        local want = {}
        for item, q in list:gmatch("(%d+):(%d+)") do want[#want + 1] = item .. "x" .. q end
        local have = {}
        for _, rq in ipairs(r and r.r or {}) do have[#have + 1] = rq[1] .. "x" .. rq[2] end
        want, have = table.concat(want, " "), table.concat(have, " ")
        if not r then
          bad[#bad + 1] = string.format("%s %d: no está en los datos", prof, spell)
        elseif want ~= have then
          bad[#bad + 1] = string.format("%s %d %s: %s (debe ser %s)", prof, spell, r.name, have, want)
        end
        n = n + 1
      end
    end
  end
  f:close()
  expect(n >= 221, "reagent_changes.csv: %d filas", n)
  Report(bad, "recetas con los reactivos de antes del parche")
  -- Ejemplos: la Runecloth Bag ya no pide tintes; el Pristine Circlet, sin Greater Astral
  -- Essence; las SAF-T Tabs, Linen Cloth en vez de Linen Cloak (25 nov)
  local bag = ES.Data.Tailoring.recipes[18405]
  expect_eq(#bag.r, 3, "reactivos de la Runecloth Bag")
  for _, rq in ipairs(ES.Data.Tailoring.recipes[1257400].r) do
    expect(rq[1] ~= 11082, "Pristine Circlet sigue pidiendo Greater Astral Essence")
  end
  expect_eq(ES.Data.Engineering.recipes[1266893].r[1][1], 2589, "SAF-T Tabs: Linen Cloth")
  -- Hotfix del 11 dic: frascos y elixires de alquimia más baratos (Flask of the Titans: 20
  -- Gromsblood y 6 Stonescale Oil) y Crystal Vial en vez de Imbued Vial (Elixir of Sages)
  local titans = ES.Data.Alchemy.recipes[17635].r
  expect_eq(titans[1][2] .. "/" .. titans[2][2], "20/6", "Flask of the Titans: Gromsblood/Stonescale Oil")
  expect_eq(ES.Data.Alchemy.recipes[1250787].r[3][1], 8925, "Elixir of Sages: Crystal Vial")
  -- Lo que paga el vendedor (7 dic): Lich's Index Finger y compañía, 50 s
  for _, id in ipairs({ 273125, 273127, 273128, 273129, 273130, 273131 }) do
    expect_eq(ES.Data.SellPrices[id], 5000, "precio de venta de " .. id)
  end
  note("%d recetas", n)
end, { boot = false })

-- Discord, 2026-12-20 (spec remove-unavailable-recipes): la lista de Encantamiento traía
-- pergaminos de Season of Discovery y recetas de Ahn'Qiraj, de la Hermandad del Torio y de
-- los Zandalari, que en Forever no se consiguen. tools/forever/unavailable_scrolls.csv los
-- lista y gen_profession.py no los usa: ninguna receta los lleva como pergamino
test("recetas: ningún pergamino que no se consigue en Forever (unavailable_scrolls.csv)", function()
  local f = assert(io.open(ADDON_DIR .. "/tools/forever/unavailable_scrolls.csv", "rb"))
  local gone, n = {}, 0
  for line in f:lines() do
    local item = line:match("^(%d+),")
    if item then gone[tonumber(item)], n = true, n + 1 end
  end
  f:close()
  expect(n >= 390, "unavailable_scrolls.csv: %d filas", n)
  local bad = {}
  Each(function(prof, id, r)
    if r.scroll and gone[r.scroll] then
      bad[#bad + 1] = string.format("%s %d %s: pergamino %d", prof, id, tostring(r.name), r.scroll)
    end
  end)
  Report(bad, "recetas con un pergamino que no se consigue en Forever")
  local E = ES.Data.Enchanting.recipes
  -- Season of Discovery, AQ40, Hermandad del Torio y Zandalar: fuera
  for _, id in ipairs({ 430409, 439156, 1231128, 25072, 23804, 25129 }) do
    expect(not E[id], "Encantamiento %d sigue en los datos", id)
  end
  -- Otras profesiones: Lokhtos (Dark Iron Helm), Rin'wosho (Darksoul Breastplate), Naxxramas (Icebane)
  expect(not ES.Data.Blacksmithing.recipes[23636], "Dark Iron Helm sigue en los datos")
  expect(not ES.Data.Blacksmithing.recipes[24139], "Darksoul Breastplate sigue en los datos")
  expect(not ES.Data.Blacksmithing.recipes[28242], "Icebane Breastplate sigue en los datos")
  -- Con otro pergamino que sí existe: el de Kania (Círculo Cenarion), no la copia de SoD
  -- (229008) que la Hermandad del Torio no vende en Forever
  expect_eq(E[25081] and E[25081].scroll, 20732, "Greater Fire Resistance: pergamino de Kania")
  expect_eq(E[25081] and E[25081].rep and E[25081].rep[1], 609, "Greater Fire Resistance: Círculo Cenarion")
  -- Las de reputación que sí se venden en Forever se quedan (Timbermaw, Alba Argenta)
  expect(E[23800] and E[23801], "Enchant Weapon - Agility (Timbermaw) y Bracer - Mana Regeneration (Alba Argenta)")
  note("%d pergaminos fuera", n)
end, { boot = false })

-- Quién enseña cada receta en Classic (tools/cmangos/trainer_spells.csv, filas sin rank_step)
local function ClassicTeachers()
  local f = assert(io.open(ADDON_DIR .. "/tools/cmangos/trainer_spells.csv", "rb"))
  local teach = {}
  local header = true
  for line in f:lines() do
    if header then
      header = false
    else
      local npc, spell, rest = line:match("^(%d+),(%d+),(.*)$")
      local step = rest and rest:match(",([^,]*)%s*$")
      if npc and (step == nil or step == "" or step == "\r") then
        spell = tonumber(spell)
        teach[spell] = teach[spell] or {}
        teach[spell][#teach[spell] + 1] = tonumber(npc)
      end
    end
  end
  f:close()
  return teach
end

-- Forever bajó el nivel de muchas recetas a un tramo más bajo que el de todos sus
-- instructores de Classic (Soft-soled Linen Boots: de 80 a 55). Sin `tr`, la fila
-- «Entrenar» lleva a un instructor del tramo por nivel, que no la tiene
test("ninguna receta de instructor manda al tramo equivocado", function()
  local classic = ClassicTeachers()
  local function Bit(level)
    return level <= 75 and 1 or level <= 150 and 2 or level <= 225 and 4 or 8
  end
  local bad = {}
  for _, prof in ipairs(ProfessionKeys()) do
    local data = ES.Data[prof]
    local masks = {}
    for _, t in ipairs(data.trainers) do masks[t[1]] = t[2] end
    for id, r in pairs(data.recipes) do
      if r.fee and r.train and not r.tr then
        local bit, known, inRank = Bit(r.train), 0, false
        for _, npc in ipairs(classic[id] or {}) do
          if masks[npc] and npc < 200000 then
            known = known + 1
            if math.floor(masks[npc] / bit) % 2 == 1 then inRank = true end
          end
        end
        if known > 0 and not inRank then
          bad[#bad + 1] = string.format("%s %d %s (aprender a %d)", prof, id, tostring(r.name), r.train)
        end
      end
    end
  end
  Report(bad, "recetas que solo enseñan instructores de un tramo más alto y no dicen quién", 60)
end, { boot = false })

-- Un PNJ con sitio: { nombre, facción, zona, x, y [, ...] }
local function HasPlace(npc)
  local e = ES.Data.NPCs[npc]
  return type(e) == "table" and type(e[1]) == "string" and type(e[3]) == "number" and e[3] > 0
    and type(e[4]) == "number" and type(e[5]) == "number"
end

test("instructores, vendedores, buzones y banqueros tienen sitio", function()
  local bad = {}
  local function Check(npc, what)
    if not HasPlace(npc) then
      local e = ES.Data.NPCs[npc]
      bad[#bad + 1] = string.format("%s %s (%s)", what, tostring(npc), e and tostring(e[1]) or "no está en ES.Data.NPCs")
    end
  end
  for _, prof in ipairs(ProfessionKeys()) do
    for _, tr in ipairs(ES.Data[prof].trainers) do Check(tr[1], "instructor de " .. prof) end
  end
  for item, list in pairs(ES.Data.MatVendors or {}) do
    for _, npc in ipairs(list) do Check(npc, "vendedor de " .. item) end
  end
  for _, npc in ipairs(ES.Data.Mailboxes or {}) do Check(npc, "buzón") end
  for _, npc in ipairs(ES.Data.Bankers or {}) do Check(npc, "banquero") end
  -- (los robots de ingeniero no tienen sitio fijo; se guarda la lista, uno nuevo sale
  -- como cambio de la instantánea)
  table.sort(bad)
  note("%d PNJ sin sitio", #bad)
  snapshot("PNJ sin sitio", bad)
end, { boot = false })

-- Los vendedores a los que puede llevar una ruta no mandan a nadie a la capital del otro
-- bando: la ruta solo elige los de tu bando o neutrales (WP.Usable), así que un neutral
-- ("") dentro de una capital llevaría allí a los dos bandos, y uno de un bando en la
-- capital del otro es un dato mal generado. Los de bando raro ("X") no salen en ninguna
-- ruta: solo se cuentan
local CAPITALS = { [1453] = "A", [1455] = "A", [1457] = "A", [1454] = "H", [1456] = "H", [1458] = "H" }
test("vendedores: ninguno lleva a la capital del otro bando", function()
  local bad, odd, seen = {}, {}, {}
  local function Check(npc, what)
    if seen[npc] then return end
    seen[npc] = true
    local e = ES.Data.NPCs[npc]
    if not e then return end -- (lo mira «instructores, vendedores... tienen sitio»)
    local capital, side = CAPITALS[e[3]], e[2]
    if capital and side ~= capital then
      bad[#bad + 1] = string.format("%s %d %s: bando %q en una capital de %s (mapa %d)", what, npc, tostring(e[1]), tostring(side), capital, e[3])
    elseif side ~= "A" and side ~= "H" and side ~= "" then
      odd[#odd + 1] = string.format("%d %s (%s)", npc, tostring(e[1]), tostring(side))
    end
  end
  for item, list in pairs(ES.Data.MatVendors or {}) do
    for _, npc in ipairs(list) do Check(npc, "vendedor de " .. item) end
  end
  for item, s in pairs(ES.Data.ItemSources or {}) do
    for _, npc in ipairs(s.v or {}) do Check(npc, "vendedor de " .. item) end
  end
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  table.sort(odd)
  note("%d vendedores; de bando raro, nunca en rutas: %s", n, #odd > 0 and table.concat(odd, ", ") or "ninguno")
  Report(bad, "vendedores que mandarían a la capital del otro bando")
end, { boot = false })

test("fuentes: vendedores y misiones que existen", function()
  local bad = {}
  for item, s in pairs(ES.Data.ItemSources) do
    for _, v in ipairs(s.v or {}) do
      if not ES.Data.NPCs[v] then bad[#bad + 1] = string.format("objeto %d: vendedor %s", item, tostring(v)) end
    end
    for _, q in ipairs(s.q or {}) do
      if not ES.Data.Quests[q] then bad[#bad + 1] = string.format("objeto %d: misión %s", item, tostring(q)) end
    end
  end
  Report(bad, "fuentes que apuntan a lo que no existe")
end, { boot = false })

-- Discord (Octani), 2026-12-20: el addon mandaba a Harlown Darkweave a por Pattern:
-- Herbalist's Gloves y en Forever no la vende: la suelta Shadethicket Raincaller. Como esa,
-- otras 23 que en Classic vendía un PNJ, según Wowhead Forever (también las dos de Raptor
-- Hide de GitHub #14). tools/forever/scroll_drops.csv las lista: sin vendedor, sin precio
-- de vendedor y con su criatura
test("recetas que en Forever ya no vende nadie: su botín, sin vendedor (scroll_drops.csv)", function()
  local f = assert(io.open(ADDON_DIR .. "/tools/forever/scroll_drops.csv", "rb"))
  -- (un pergamino puede salir de varias criaturas: una fila por cada una, como el Handbook
  -- of Deadly Poison V de los seis jefes de Ruins of Ahn'Qiraj)
  local mobs, n = {}, 0
  for line in f:lines() do
    local item, mob = line:match("^(%d+),%a+,.-,(%d+),")
    if item then
      item = tonumber(item)
      mobs[item] = mobs[item] or {}
      table.insert(mobs[item], tonumber(mob))
      n = n + 1
    end
  end
  f:close()
  expect(n >= 24, "scroll_drops.csv: %d filas", n)
  expect_eq(mobs[7361] and #mobs[7361] == 1 and mobs[7361][1], 3783, "Herbalist's Gloves: Shadethicket Raincaller")
  local bad, seen = {}, {}
  for item, list in pairs(mobs) do
    local s = ES.Data.ItemSources[item] or {}
    if s.v or s.lim then bad[#bad + 1] = string.format("%d: sigue con vendedor", item) end
    local listed = {}
    for _, m in ipairs(s.d or {}) do listed[m] = true end
    if #(s.d or {}) ~= #list then bad[#bad + 1] = string.format("%d: %d criaturas en los datos y %d en el CSV", item, #(s.d or {}), #list) end
    for _, mob in ipairs(list) do
      local npc = ES.Data.NPCs[mob]
      if not listed[mob] then bad[#bad + 1] = string.format("%d: no lleva a la criatura %d", item, mob) end
      if not (npc and npc[3] and ES.Data.NPCLevels[mob]) then bad[#bad + 1] = string.format("%d: la criatura %d, sin sitio o sin nivel", item, mob) end
    end
  end
  Each(function(prof, id, r)
    if r.scroll and mobs[r.scroll] then
      seen[r.scroll] = true
      if r.scrollPrice or r.gone then bad[#bad + 1] = string.format("%s %d %s: con precio de vendedor o como desaparecida", prof, id, r.name) end
    end
  end)
  for item in pairs(mobs) do
    if not seen[item] then bad[#bad + 1] = string.format("%d: no es pergamino de ninguna receta", item) end
  end
  Report(bad, "recetas que en Forever solo son botín")
  -- Las que sí se venden en Forever siguen con su vendedor
  expect_eq((ES.Data.ItemSources[7362].v or {})[1], 3537, "Earthen Leather Shoulders: Zixil")
  note("%d recetas", n)
end, { boot = false })

test("los pergaminos de receta tienen de dónde salir", function()
  local bad = {}
  Each(function(prof, id, r)
    if r.scroll and not (ES.Data.ItemSources[r.scroll] or r.favor or r.gone) then
      bad[#bad + 1] = string.format("%s %d %s: pergamino %s", prof, id, tostring(r.name), tostring(r.scroll))
    end
  end)
  -- (botín del mundo que QuestieDB no tiene: sale como «dónde: desconocido» en la
  -- Colección. Se guarda cuántos, por profesión: si crece, el generador ha perdido fuentes)
  local byProf = {}
  for _, line in ipairs(bad) do local prof = line:match("^(%S+)") byProf[prof] = (byProf[prof] or 0) + 1 end
  note("%d pergaminos sin fuente conocida", #bad)
  snapshot("pergaminos sin fuente, por profesión", byProf)
end, { boot = false })

-- Su nombre no siempre es "Recipe: " + el de la receta (spec recipe-scroll-names): la ruta
-- lo muestra tal cual, y en inglés solo lo tiene ES.Data.ItemNames mientras el juego no lo
-- carga. Los que faltan son los que el cliente de Forever no trae (ItemSparse)
test("los pergaminos de receta tienen su nombre en inglés", function()
  expect_eq(ES.Data.ItemNames[3832], "Recipe: Elixir of Detect Lesser Invisibility", "pergamino de Draught of Detect Lesser Invisibility")
  -- (era Carrie's Cookbook, de Grand Lobster Banquet: de Season of Discovery, ya no está)
  expect_eq(ES.Data.ItemNames[273115], "Blueprint: Iron Oven", "pergamino de Iron Oven")
  local missing, n = {}, 0
  Each(function(prof, id, r)
    if r.scroll then
      n = n + 1
      if not ES.Data.ItemNames[r.scroll] then missing[prof] = (missing[prof] or 0) + 1 end
    end
  end)
  note("%d pergaminos", n)
  snapshot("pergaminos sin nombre en inglés, por profesión", missing)
end, { boot = false })

test("cajas de Merchant's Favor: rellenos con objeto, cantidad y nombre", function()
  local bad = {}
  expect(#ES.Data.Crates > 0, "sin cajas")
  for _, c in ipairs(ES.Data.Crates) do
    if type(c.id) ~= "number" or type(c.favor) ~= "number" or c.favor <= 0 then bad[#bad + 1] = "caja " .. tostring(c.id) .. ": favor" end
    if type(c.fills) ~= "table" or #c.fills == 0 then bad[#bad + 1] = "caja " .. tostring(c.id) .. ": sin rellenos" end
    for _, f in ipairs(c.fills or {}) do
      if type(f[1]) ~= "number" or type(f[2]) ~= "number" or f[2] <= 0 then
        bad[#bad + 1] = string.format("caja %s: relleno {%s, %s}", tostring(c.id), tostring(f[1]), tostring(f[2]))
      elseif not ES.Data.ItemNames[f[1]] then
        bad[#bad + 1] = string.format("caja %s: relleno %d sin nombre", tostring(c.id), f[1])
      end
    end
  end
  Report(bad, "cajas raras")
end, { boot = false })

test("herramientas: cada una con su objeto", function()
  local bad = {}
  for id, t in pairs(ES.Data.Tools or {}) do
    if type(t) ~= "table" or type(t.item) ~= "number" then bad[#bad + 1] = "herramienta " .. tostring(id) end
  end
  Each(function(prof, id, r)
    for _, key in ipairs({ "tool", "tool2" }) do
      if r[key] and not ES.Data.Tools[r[key]] then
        bad[#bad + 1] = string.format("%s %d %s: %s %s no está en ES.Data.Tools", prof, id, tostring(r.name), key, tostring(r[key]))
      end
    end
  end)
  Report(bad, "herramientas sin datos")
end, { boot = false })

test("precios de vendedor: enteros positivos", function()
  local bad = {}
  for id, p in pairs(ES.Data.VendorPrices or {}) do
    if type(p) ~= "number" or p <= 0 or p ~= math.floor(p) then bad[#bad + 1] = string.format("%d: %s", id, tostring(p)) end
  end
  for id, p in pairs(ES.Data.SellPrices or {}) do
    if type(p) ~= "number" or p < 0 or p ~= math.floor(p) then bad[#bad + 1] = string.format("venta %d: %s", id, tostring(p)) end
  end
  Report(bad, "precios raros")
end, { boot = false })

-- Spec recipe-trainers. Discord 2026-11-23: a 260 la ruta mandaba aprender Major
-- Discolored Healing Potion y el instructor no la enseña hasta 270 (My Forever Recipe
-- Book decía 250; corregido en tools/forever/trainer_fees.csv)
test("Major Discolored Healing Potion se aprende a 270", function()
  local r = expect(ES.Data.Alchemy.recipes[1231583], "falta Major Discolored Healing Potion")
  expect_eq(r.train, 270, "nivel de aprenderla")
end, { boot = false })

-- Spec recipe-requirements. Discord 2026-11-23: Apothecary Renferrel no enseña las
-- Discolored Healing Potion hasta hacer su misión, y la ruta mandaba allí sin decirlo
test("las seis Discolored Healing Potion piden antes la misión de su instructor", function()
  local CHAIN = { 4508, 1244645, 1244646, 1244647, 1244648, 1231583 }
  for _, id in ipairs(CHAIN) do
    local r = expect(ES.Data.Alchemy.recipes[id], "falta la receta %d", id)
    local u = r.unlock
    expect(u and u.A and u.H, "%s: sin misión de los dos bandos", r.name)
    expect_eq(u.A.q, 92110, r.name .. ": misión del Alliance")
    expect_eq(u.A.npc, 249713, r.name .. ": quién la da en el Alliance (Odd Child)")
    expect_eq(u.H.npc, 1937, r.name .. ": quién la da en la Horde (Apothecary Renferrel)")
  end
end, { boot = false })

test("recetas con misión: quien da la misión tiene sitio", function()
  local bad = {}
  Each(function(prof, id, r)
    for side, u in pairs(r.unlock or {}) do
      local npc = ES.Data.NPCs and ES.Data.NPCs[u.npc]
      if type(u.npc) ~= "number" or not npc then
        bad[#bad + 1] = string.format("%s %d %s (%s): PNJ %s", prof, id, tostring(r.name), side, tostring(u.npc))
      end
      if u.q ~= nil and type(u.q) ~= "number" then
        bad[#bad + 1] = string.format("%s %d %s (%s): misión %s", prof, id, tostring(r.name), side, tostring(u.q))
      end
    end
  end)
  Report(bad, "recetas con misión sin PNJ conocido")
end, { boot = false })

-- La ruta le pone precio a una receta de misión por lo que piden ella y su cadena. La
-- cantidad sale del texto de la misión (o de QUEST_COUNTS en tools/gen_sources.py): si
-- no se lee, ese objeto no suma y la receta sale más barata de lo que es. Solo puede
-- faltar en objetos que no se compran (de misión, botín, monedas de festival)
test("misiones: se sabe cuántos piden de todo lo que se compra o se fabrica", function()
  local traded = {} -- material de alguna receta, o lo que fabrica una
  Each(function(_, _, r)
    for _, m in ipairs(r.r or {}) do traded[m[1]] = true end
    if r.out then traded[r.out[1]] = true end
  end)
  local sold = ES.Data.ItemSources or {}
  local bad, n = {}, 0
  for q, baked in pairs(ES.Data.Quests) do
    local list = baked[7] or {}
    for i = 1, #list, 2 do
      local item, qty = list[i], list[i + 1]
      n = n + 1
      expect(type(qty) == "number" and qty >= 0, "misión %d: cantidad %s", q, tostring(qty))
      if qty == 0 and (traded[item] or (sold[item] and sold[item].v)) then
        bad[#bad + 1] = string.format("misión %d %s: objeto %d", q, tostring(baked[1]), item)
      end
    end
  end
  expect(n > 100, "solo %d objetos pedidos en las misiones", n)
  Report(bad, "objetos que se compran o fabrican sin cantidad")
end, { boot = false })

test("misiones: las cantidades que el texto no dice bien (Imperial Plate, Bolts of Runecloth)", function()
  local function Qty(q, item)
    local list = expect(ES.Data.Quests[q], "falta la misión %d", q)[7] or {}
    for i = 1, #list, 2 do if list[i] == item then return list[i + 1] end end
  end
  local THORIUM_BAR = 12359
  expect_eq(Qty(7656, THORIUM_BAR), 60, "Imperial Plate Chest: Thorium Bars (sin texto)")
  expect_eq(Qty(7654, THORIUM_BAR), 40, "Imperial Plate Boots: Thorium Bars (sin texto)")
  expect_eq(Qty(95769, 14048), 6, "Threading a Solution: \"6 Bolts of Runecloth\"")
  expect_eq(Qty(5124, 7910), 4, "Fiery Plate Gauntlets: \"4 Star Rubies\"")
  expect_eq(Qty(2752, 7958), 4, "On Iron Pauldrons: \"four Bronze Battleaxes\" (Bronze Battle Axe)")
  expect_eq(Qty(713, 3829), 1, "Coolant Heads Prevail: \"Find Frost Oil\"")
  expect_eq(Qty(484, 3397), 6, "Young Crocolisk Skins: el texto dice 4, Forever pide 6")
end, { boot = false })

test("la prueba de los colores detecta una receta desordenada", function()
  -- (en una copia en memoria: así se sabe que la de arriba de verdad comprueba)
  local id, r = next(ES.Data.Cooking.recipes)
  local saved = r.t
  r.t = { saved[1], saved[1] - 1, saved[3], saved[4] }
  local ok = saved[1] - 1 >= saved[1]
  local found = false
  Each(function(prof, rid, rr) if rid == id and rr.t[2] < rr.t[1] then found = true end end)
  r.t = saved
  expect(found and not ok, "no se detectó la receta desordenada")
end, { boot = false })

-- Data/MapOverlays.lua (tools/gen_map_overlays.py): las capas de exploración de los mapas
-- de zona, para pintar el mapa de Farmeo sin niebla de guerra
test("MapOverlays: va en el .toc y tiene las zonas de farmeo con sus piezas completas", function()
  -- (en el .toc del módulo de Farmeo, split-farming-module)
  local f = assert(io.open(ADDON_DIR .. "/CraftersJournal_Farming/CraftersJournal_Farming.toc", "r"))
  local toc = f:read("*a")
  f:close()
  expect(toc:find("Data\\MapOverlays.lua", 1, true), "Data\\MapOverlays.lua no está en el .toc de Farmeo")
  local data = ES.Data.MapOverlays
  expect(type(data) == "table" and data[1446] and data[1451], "sin las capas de Tanaris y Silithus")
  local maps, layers, bad = 0, 0, 0
  for mapID, list in pairs(data) do
    maps = maps + 1
    expect(ES.Data.FarmSpawns[mapID], "capas de un mapa que no es de farmeo: %d", mapID)
    for _, o in ipairs(list) do
      layers = layers + 1
      local cols, rows = math.ceil(o[1] / 256), math.ceil(o[2] / 256)
      if #o - 4 ~= cols * rows or o[3] < 0 or o[4] < 0 or o[3] + o[1] > 1024 or o[4] + o[2] > 768 then bad = bad + 1 end
      for i = 5, #o do if type(o[i]) ~= "number" or o[i] <= 0 then bad = bad + 1 end end
    end
  end
  expect_eq(bad, 0, "capas con piezas de menos, sin archivo o fuera del mapa")
  expect(maps >= 40 and layers > 300, "%d mapas, %d capas", maps, layers)
  note("%d mapas, %d capas de exploración", maps, layers)
end, { boot = false })

-- Data/FarmSpawns.lua (tools/gen_farm_spawns.py): dónde salen los bichos y nodos de lo
-- que se farmea, para el mapa grande de la vista de detalle de Farmeo
test("FarmSpawns: va en el .toc y cada sitio está dentro del mapa", function()
  -- (en el .toc del módulo de Farmeo, split-farming-module)
  local f = assert(io.open(ADDON_DIR .. "/CraftersJournal_Farming/CraftersJournal_Farming.toc", "r"))
  local toc = f:read("*a")
  f:close()
  expect(toc:find("Data\\FarmSpawns.lua", 1, true), "Data\\FarmSpawns.lua no está en el .toc de Farmeo")
  local spawns, drops = ES.Data.FarmSpawns, ES.Data.FarmDrops
  expect(type(spawns) == "table" and next(spawns), "sin ES.Data.FarmSpawns")
  expect(type(drops) == "table" and next(drops), "sin ES.Data.FarmDrops")
  local zones, mobs, points, bad = 0, 0, 0, 0
  local where = { npc = {}, obj = {} }
  for mapID, zone in pairs(spawns) do
    zones = zones + 1
    expect(type(mapID) == "number" and mapID > 0, "mapa %s", tostring(mapID))
    for kind, list in pairs(zone) do
      expect(kind == "npc" or kind == "obj", "tipo %s en %d", tostring(kind), mapID)
      for id, e in pairs(list) do
        mobs = mobs + 1
        where[kind][id] = true
        expect(type(e[1]) == "string" and e[1] ~= "", "%s %d sin nombre", kind, id)
        expect(type(e[2]) == "number" and type(e[3]) == "number" and e[3] >= e[2], "%s %d: niveles %s-%s", kind, id, tostring(e[2]), tostring(e[3]))
        -- (los sitios exactos, 4 caracteres cada uno; FarmData.Points los descodifica)
        local raw = e[4]
        expect(type(raw) == "string" and #raw > 0 and #raw % 4 == 0 and not raw:find("[^%w%+%-]"),
          "%s %d: sitios mal codificados", kind, id)
        local flat = ES.FarmData.Points(raw)
        expect_eq(#flat, #raw / 2, string.format("%s %d: sitios descodificados", kind, id))
        for i = 1, #flat, 2 do
          points = points + 1
          local x, y = flat[i], flat[i + 1]
          if not (x >= 0 and x <= 1 and y >= 0 and y <= 1) then bad = bad + 1 end
        end
      end
    end
  end
  expect_eq(bad, 0, "sitios fuera del mapa")
  expect(points > 90000, "sitios: %d (QuestieDB tiene unos 97 000)", points)
  -- Cada criatura o nodo de FarmDrops sale en alguna zona
  local missing = {}
  for itemID, d in pairs(drops) do
    expect(d.npc or d.obj, "objeto %d sin nada", itemID)
    for _, kind in ipairs({ "npc", "obj" }) do
      for _, id in ipairs(d[kind] or {}) do
        if not where[kind][id] then missing[#missing + 1] = kind .. " " .. id .. " (" .. itemID .. ")" end
      end
    end
  end
  expect_eq(#missing, 0, "en FarmDrops sin zona: " .. table.concat(missing, ", ", 1, math.min(10, #missing)))
  -- Las criaturas son todas las que se pueden atacar, no solo las de FarmDrops: el mapa
  -- pinta las que el jugador mató (en Silithus, los Sand Skitterer)
  local dropper, others = {}, 0
  for _, d in pairs(drops) do for _, id in ipairs(d.npc or {}) do dropper[id] = true end end
  for id in pairs(where.npc) do if not dropper[id] then others = others + 1 end end
  expect(others > 1000, "criaturas que no sueltan objetos de comercio: %d", others)
  expect(spawns[1451] and spawns[1451].npc and spawns[1451].npc[11738], "Sand Skitterer en Silithus")
  -- (y el archivo no se dispara: lo carga el juego al entrar)
  local fs = assert(io.open(ADDON_DIR .. "/CraftersJournal_Farming/Data/FarmSpawns.lua", "rb"))
  local size = fs:seek("end")
  fs:close()
  expect(size < 900 * 1024, "Data/FarmSpawns.lua pesa %d KB", math.floor(size / 1024))
  note("%d zonas, %d bichos y nodos (%d criaturas sin objetos de comercio), %d sitios, %d KB",
    zones, mobs, others, points, math.floor(size / 1024))
  -- (la mena de cobre sale de vetas, no del botín del mundo)
  expect(drops[2770] and drops[2770].obj and not drops[2770].npc, "Copper Ore: vetas, sin las 782 criaturas")
end, { boot = false })

-- Venenos (pícaro): sin rangos, tope = nivel x 5 y cada receta de instructor pide un nivel de
-- personaje. Datos: cliente de Forever (recetas, umbrales, materiales) y CMaNGOS (instructor:
-- precio, habilidad y nivel). En CMaNGOS la habilidad que pide es 5 x nivel - 20 (lo que deja
-- el tope de ese nivel menos 20), salvo la primera (Crippling Poison, 1 a nivel 20)
test("Venenos: tope por nivel, solo de pícaro, y cada receta de instructor con su nivel", function()
  local data = ES.Data.Poisons
  expect(data and type(data.recipes) == "table", "sin ES.Data.Poisons")
  expect_eq(data.skillLine, 40, "skillLine de Venenos")
  expect_eq(data.levelCap, 5, "puntos de tope por nivel")
  expect_eq(data.minLevel, 20, "nivel de la misión de Venenos")
  local bad, n, trained = {}, 0, 0
  for id, r in pairs(data.recipes) do
    n = n + 1
    if r.class ~= "ROGUE" then bad[#bad + 1] = string.format("%d %s: clase %s", id, r.name, tostring(r.class)) end
    if r.fee then
      trained = trained + 1
      if not r.lvl then
        bad[#bad + 1] = string.format("%d %s: de instructor sin nivel de personaje", id, r.name)
      elseif r.train ~= (r.lvl == data.minLevel and 1 or 5 * r.lvl - 20) then
        bad[#bad + 1] = string.format("%d %s: pide %d a nivel %d (5 x nivel - 20 = %d)", id, r.name, r.train, r.lvl, 5 * r.lvl - 20)
      end
    end
  end
  Report(bad, "recetas de Venenos raras")
  expect_eq(n, 26, "recetas de Venenos")
  expect_eq(trained, 19, "recetas de Venenos del instructor")
  -- Instant Poison se aprende con la profesión (AcquireMethod 1 del cliente)
  expect(data.recipes[8681] and data.recipes[8681].basic, "Instant Poison no es básica")
  local deadly = data.recipes[2835]
  expect(deadly, "falta Deadly Poison (2835)")
  -- (precio de Forever, visto en el instructor: 81s con Honorable = 90s; tools/forever/trainer_fees.csv)
  expect_eq(deadly.fee, 9000, "Deadly Poison: precio")
  expect_eq(deadly.lvl, 30, "Deadly Poison: nivel de personaje")
  expect_eq(deadly.train, 130, "Deadly Poison: habilidad")
  expect(#(data.trainers or {}) > 0, "Venenos sin instructores (de pícaro)")
  -- Los de Season of Discovery no los enseña ningún instructor de Forever (vistos tres, uno de
  -- Forever): «En Forever no la enseña ningún instructor», no «Fuente desconocida»
  for _, id in ipairs({ 439500, 439503, 439505, 458822, 1214168 }) do
    expect(data.recipes[id] and data.recipes[id].gone, "%d (%s) no está marcada como que no la enseña nadie", id,
      tostring(data.recipes[id] and data.recipes[id].name))
  end
  -- Deadly Poison V: su libro lo sueltan los seis jefes de Ruins of Ahn'Qiraj (Wowhead Forever,
  -- «Unchanged»; tools/forever/scroll_drops.csv), no «Fuente desconocida»
  expect_eq(data.recipes[25347] and data.recipes[25347].scroll, 21302, "Deadly Poison V: su libro")
  local src = ES.Data.ItemSources and ES.Data.ItemSources[21302]
  local mobs = {}
  for _, id in ipairs(src and src.d or {}) do mobs[id] = true end
  for _, boss in ipairs({ 15339, 15340, 15341, 15348, 15369, 15370 }) do
    expect(mobs[boss], "Handbook of Deadly Poison V: falta el jefe %d de AQ20 entre los que lo sueltan", boss)
    expect(ES.Data.NPCs[boss], "el jefe %d de AQ20 no está en ES.Data.NPCs", boss)
  end
end, { boot = false })

