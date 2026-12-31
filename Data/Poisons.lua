-- Generado por tools/gen_profession.py (Poisons). No editar a mano.
-- Datos: cliente de WoW Forever (wago.tools DB2), instructores de CMaNGOS classic-db, vendedores de QuestieDB.
local _, ES = ...
ES.Data = ES.Data or {}

-- t = { naranja, amarilla, verde, gris }; fee/train = precio y habilidad del instructor
-- (sin fee = se aprende de pergamino: de dónde sale, en Data/Sources.lua; scrollPrice = su precio si lo vende un PNJ)
-- rep = { facción, nivel } que pide el pergamino para aprenderla (5 amistoso, 6 honorable, 7 venerado, 8 exaltado)
-- r = { {itemID, cantidad} }; out = { itemID, cantidad }
-- sq / oq = calidad del pergamino / de lo fabricado (0 pobre, 1 común, 2 poco común, 3 raro, 4 épico)
-- faction = bando que puede aprenderla, si solo es de uno
-- class = clase que puede aprenderla, si solo es de una (UnitClass, en inglés y mayúsculas)
-- bop = lo fabricado se liga al recogerlo: no se puede vender en la AH (sí al vendedor)
-- favor / favorRep = se compra con Merchant's Favor en el campamento de tu bando, y la reputación que pide
-- train ajustado a Forever: nivel de Classic menos lo que Forever bajó la amarilla de esa receta
-- unlock = { A = { q = misión, name = su nombre, npc = quién la da }, H = {...} }: el instructor solo la
--   enseña tras esa misión (sin q ni name: aún no se sabe qué misión es)
-- basic = se aprende sola al coger la profesión; trainer = de instructor sin precio conocido
--   (receta nueva de Forever que no está en CMaNGOS: se aprende al ponerse amarilla)
-- lvl = nivel de personaje que pide el instructor (solo en las de tope por nivel: Venenos)
ES.Data.Poisons = {
  skillLine = 40,
  -- Sin rangos: el tope es el nivel del personaje x levelCap (300 a nivel 60), y cada
  -- receta pide un nivel de personaje (lvl). minLevel = nivel para aprender la profesión
  levelCap = 5, minLevel = 20,
  ranks = { -- { tope, precio, habilidad requerida, nivel de personaje }
  },
  -- { PNJ instructor, rangos que enseña: 1 aprendiz (75), 2 oficial (150), 4 experto (225), 8 artesano (300) }
  trainers = { { 915, 15 }, { 916, 15 }, { 917, 15 }, { 918, 15 }, { 1234, 15 }, { 1411, 15 }, { 2122, 15 }, { 2130, 15 }, { 3155, 15 }, { 3170, 15 }, { 3327, 15 }, { 3328, 15 }, { 3401, 15 }, { 3594, 15 }, { 3599, 15 }, { 4163, 15 }, { 4214, 15 }, { 4215, 15 }, { 4582, 15 }, { 4583, 15 }, { 4584, 15 }, { 5165, 15 }, { 5166, 15 }, { 5167, 15 }, { 13283, 15 }, { 251389, 15 }, { 252379, 15 }, { 254087, 15 } },
  recipes = {
    [2835] = { name = "Deadly Poison", t = { 1, 175, 200, 225 }, fee = 9000, train = 130, lvl = 30, class = "ROGUE", r = { { 5173, 1 }, { 3372, 1 } }, out = { 2892, 1 }, oq = 1 },
    [2837] = { name = "Deadly Poison II", t = { 1, 215, 240, 265 }, fee = 16000, train = 170, lvl = 38, class = "ROGUE", r = { { 5173, 2 }, { 3372, 1 } }, out = { 2893, 1 }, oq = 1 },
    [3420] = { name = "Crippling Poison", t = { 1, 125, 150, 175 }, fee = 4300, train = 1, lvl = 20, class = "ROGUE", r = { { 2930, 1 }, { 3371, 1 } }, out = { 3775, 1 }, oq = 1 },
    [3421] = { name = "Crippling Poison II", t = { 1, 275, 300, 325 }, fee = 44000, train = 230, lvl = 50, class = "ROGUE", r = { { 8923, 3 }, { 8925, 1 } }, out = { 3776, 1 }, oq = 1 },
    [5763] = { name = "Mind-numbing Poison", t = { 1, 150, 175, 200 }, fee = 6000, train = 100, lvl = 24, class = "ROGUE", r = { { 2928, 1 }, { 2930, 1 }, { 3371, 1 } }, out = { 5237, 1 }, oq = 1 },
    [6510] = { name = "Blinding Powder", t = { 1, 170, 195, 220 }, fee = 14000, train = 150, lvl = 34, class = "ROGUE", r = { { 3818, 1 } }, out = { 5530, 3 }, oq = 1 },
    [8681] = { name = "Instant Poison", t = { 1, 125, 150, 175 }, basic = true, class = "ROGUE", r = { { 2928, 1 }, { 3371, 1 } }, out = { 6947, 1 }, oq = 1 },
    [8687] = { name = "Instant Poison II", t = { 1, 165, 190, 215 }, fee = 8000, train = 120, lvl = 28, class = "ROGUE", r = { { 2928, 3 }, { 3372, 1 } }, out = { 6949, 1 }, oq = 1 },
    [8691] = { name = "Instant Poison III", t = { 1, 205, 230, 255 }, fee = 15000, train = 160, lvl = 36, class = "ROGUE", r = { { 8924, 1 }, { 3372, 1 } }, out = { 6950, 1 }, oq = 1 },
    [8694] = { name = "Mind-numbing Poison II", t = { 1, 215, 240, 265 }, fee = 16000, train = 170, lvl = 38, class = "ROGUE", r = { { 2928, 4 }, { 2930, 4 }, { 3372, 1 } }, out = { 6951, 1 }, oq = 1 },
    [11341] = { name = "Instant Poison IV", t = { 1, 245, 270, 295 }, fee = 23000, train = 200, lvl = 44, class = "ROGUE", r = { { 8924, 2 }, { 8925, 1 } }, out = { 8926, 1 }, oq = 1 },
    [11342] = { name = "Instant Poison V", t = { 1, 285, 310, 335 }, fee = 45000, train = 240, lvl = 52, class = "ROGUE", r = { { 8924, 3 }, { 8925, 1 } }, out = { 8927, 1 }, oq = 1 },
    [11343] = { name = "Instant Poison VI", t = { 1, 325, 350, 375 }, fee = 51000, train = 280, lvl = 60, class = "ROGUE", r = { { 8924, 4 }, { 8925, 1 } }, out = { 8928, 1 }, oq = 1 },
    [11357] = { name = "Deadly Poison III", t = { 1, 255, 280, 305 }, fee = 25000, train = 210, lvl = 46, class = "ROGUE", r = { { 5173, 3 }, { 8925, 1 } }, out = { 8984, 1 }, oq = 1 },
    [11358] = { name = "Deadly Poison IV", t = { 1, 295, 320, 345 }, fee = 46000, train = 250, lvl = 54, class = "ROGUE", r = { { 5173, 5 }, { 8925, 1 } }, out = { 8985, 1 }, oq = 1 },
    [11400] = { name = "Mind-numbing Poison III", t = { 1, 285, 310, 335 }, fee = 45000, train = 240, lvl = 52, class = "ROGUE", r = { { 8924, 2 }, { 8923, 2 }, { 8925, 1 } }, out = { 9186, 1 }, oq = 1 },
    [13220] = { name = "Wound Poison", t = { 1, 185, 210, 235 }, fee = 13000, train = 140, lvl = 32, class = "ROGUE", r = { { 2930, 1 }, { 5173, 1 }, { 3372, 1 } }, out = { 10918, 1 }, oq = 1 },
    [13228] = { name = "Wound Poison II", t = { 1, 225, 250, 275 }, fee = 19000, train = 180, lvl = 40, class = "ROGUE", r = { { 2930, 1 }, { 5173, 2 }, { 3372, 1 } }, out = { 10920, 1 }, oq = 1 },
    [13229] = { name = "Wound Poison III", t = { 1, 265, 290, 315 }, fee = 43000, train = 220, lvl = 48, class = "ROGUE", r = { { 8923, 1 }, { 5173, 2 }, { 8925, 1 } }, out = { 10921, 1 }, oq = 1 },
    [13230] = { name = "Wound Poison IV", t = { 1, 305, 330, 355 }, fee = 48000, train = 260, lvl = 56, class = "ROGUE", r = { { 8923, 2 }, { 5173, 2 }, { 8925, 1 } }, out = { 10922, 1 }, oq = 1 },
    [25347] = { name = "Deadly Poison V", t = { 1, 300, 325, 350 }, scroll = 21302, train = 290, sq = 3, class = "ROGUE", r = { { 5173, 7 }, { 8925, 1 } }, out = { 20844, 1 }, oq = 1 },
    [439500] = { name = "Sebacious Poison", t = { 1, 300, 325, 350 }, gone = true, class = "ROGUE", r = { { 8923, 4 }, { 8925, 1 } }, out = { 217345, 1 }, oq = 1 },
    [439503] = { name = "Atrophic Poison", t = { 1, 300, 325, 350 }, gone = true, class = "ROGUE", r = { { 8924, 7 }, { 8925, 1 } }, out = { 217347, 1 }, oq = 1 },
    [439505] = { name = "Numbing Poison", t = { 1, 300, 325, 350 }, gone = true, class = "ROGUE", r = { { 8924, 3 }, { 8925, 1 }, { 8923, 1 } }, out = { 217346, 1 }, oq = 1 },
    [458822] = { name = "Occult Poison I", t = { 1, 295, 320, 345 }, gone = true, class = "ROGUE", r = { { 5173, 5 }, { 8925, 1 }, { 8923, 5 } }, out = { 226374, 1 }, oq = 1 },
    [1214168] = { name = "Occult Poison II", t = { 1, 300, 325, 350 }, gone = true, class = "ROGUE", r = { { 5173, 7 }, { 8925, 1 } }, out = { 234444, 1 }, oq = 1 },
  },
}

-- Herramientas: [categoría] = { objeto, máscara } (un bastón superior cubre a los inferiores)
ES.Data.Tools = ES.Data.Tools or {}
ES.Data.Tools[12] = { item = 9149, mask = 1, family = "stone" }
ES.Data.Tools[14] = { item = 6219, mask = 1, family = "spanner" }
ES.Data.Tools[15] = { item = 10498, mask = 2, family = "adjustor" }
ES.Data.Tools[162] = { item = 5956, mask = 4, family = "hammer" }
ES.Data.Tools[373] = { item = 6218, mask = 1, family = "rod" }
ES.Data.Tools[374] = { item = 6339, mask = 3, family = "rod" }
ES.Data.Tools[375] = { item = 11130, mask = 7, family = "rod" }
ES.Data.Tools[376] = { item = 11145, mask = 15, family = "rod" }
ES.Data.Tools[377] = { item = 16207, mask = 31, family = "rod" }

ES.Data.VendorPrices = ES.Data.VendorPrices or {}
ES.Data.SellPrices = ES.Data.SellPrices or {}
ES.Data.VendorPrices[2928] = 20
ES.Data.VendorPrices[2930] = 50
ES.Data.VendorPrices[3371] = 4
ES.Data.VendorPrices[3372] = 40
ES.Data.VendorPrices[5173] = 100
ES.Data.VendorPrices[8923] = 200
ES.Data.VendorPrices[8924] = 100
ES.Data.VendorPrices[8925] = 500
ES.Data.SellPrices[2892] = 30
ES.Data.SellPrices[2893] = 55
ES.Data.SellPrices[2928] = 5
ES.Data.SellPrices[2930] = 12
ES.Data.SellPrices[3371] = 1
ES.Data.SellPrices[3372] = 10
ES.Data.SellPrices[3775] = 13
ES.Data.SellPrices[3776] = 175
ES.Data.SellPrices[3818] = 125
ES.Data.SellPrices[5173] = 25
ES.Data.SellPrices[5237] = 18
ES.Data.SellPrices[5530] = 125
ES.Data.SellPrices[6947] = 5
ES.Data.SellPrices[6949] = 20
ES.Data.SellPrices[6950] = 30
ES.Data.SellPrices[6951] = 75
ES.Data.SellPrices[8923] = 50
ES.Data.SellPrices[8924] = 25
ES.Data.SellPrices[8925] = 125
ES.Data.SellPrices[8926] = 75
ES.Data.SellPrices[8927] = 100
ES.Data.SellPrices[8928] = 125
ES.Data.SellPrices[8984] = 100
ES.Data.SellPrices[8985] = 150
ES.Data.SellPrices[9186] = 175
ES.Data.SellPrices[10918] = 42
ES.Data.SellPrices[10920] = 67
ES.Data.SellPrices[10921] = 125
ES.Data.SellPrices[10922] = 175
ES.Data.SellPrices[20844] = 150
ES.Data.SellPrices[217345] = 175
ES.Data.SellPrices[217346] = 175
ES.Data.SellPrices[217347] = 175
ES.Data.SellPrices[226374] = 250
ES.Data.SellPrices[234444] = 250

-- Nombre de cada objeto (inglés, del cliente): se muestra mientras el juego no lo ha cargado
ES.Data.ItemNames = ES.Data.ItemNames or {}
ES.Data.ItemNames[2892] = "Deadly Poison"
ES.Data.ItemNames[2893] = "Deadly Poison II"
ES.Data.ItemNames[2928] = "Dust of Decay"
ES.Data.ItemNames[2930] = "Essence of Pain"
ES.Data.ItemNames[3371] = "Empty Vial"
ES.Data.ItemNames[3372] = "Leaded Vial"
ES.Data.ItemNames[3775] = "Crippling Poison"
ES.Data.ItemNames[3776] = "Crippling Poison II"
ES.Data.ItemNames[3818] = "Fadeleaf"
ES.Data.ItemNames[5173] = "Deathweed"
ES.Data.ItemNames[5237] = "Mind-numbing Poison"
ES.Data.ItemNames[5530] = "Blinding Powder"
ES.Data.ItemNames[6947] = "Instant Poison"
ES.Data.ItemNames[6949] = "Instant Poison II"
ES.Data.ItemNames[6950] = "Instant Poison III"
ES.Data.ItemNames[6951] = "Mind-numbing Poison II"
ES.Data.ItemNames[8923] = "Essence of Agony"
ES.Data.ItemNames[8924] = "Dust of Deterioration"
ES.Data.ItemNames[8925] = "Crystal Vial"
ES.Data.ItemNames[8926] = "Instant Poison IV"
ES.Data.ItemNames[8927] = "Instant Poison V"
ES.Data.ItemNames[8928] = "Instant Poison VI"
ES.Data.ItemNames[8984] = "Deadly Poison III"
ES.Data.ItemNames[8985] = "Deadly Poison IV"
ES.Data.ItemNames[9186] = "Mind-numbing Poison III"
ES.Data.ItemNames[10918] = "Wound Poison"
ES.Data.ItemNames[10920] = "Wound Poison II"
ES.Data.ItemNames[10921] = "Wound Poison III"
ES.Data.ItemNames[10922] = "Wound Poison IV"
ES.Data.ItemNames[20844] = "Deadly Poison V"
ES.Data.ItemNames[217345] = "Sebacious Poison"
ES.Data.ItemNames[217346] = "Numbing Poison"
ES.Data.ItemNames[217347] = "Atrophic Poison"
ES.Data.ItemNames[226374] = "Occult Poison I"
ES.Data.ItemNames[234444] = "Occult Poison II"
-- Nombre de cada pergamino de receta (inglés, del cliente): no siempre es "Recipe: " + el de la receta
ES.Data.ItemNames[21302] = "Handbook of Deadly Poison V"

-- Material -> profesión de recolección que lo consigue (393 Desuello, 182 Herboristería, 186 Minería).
-- Sin uso por ahora: reservado para la vía "Vender en bruto" de Ganar dinero (docs/PLAN.md, G1).
ES.Data.GatheredBy = ES.Data.GatheredBy or {}
ES.Data.GatheredBy[3818] = 182
