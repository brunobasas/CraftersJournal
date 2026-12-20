local ADDON_NAME, ES = ...
local L = ES.L
_G.CraftersJournal = ES

ES.ICON = "Interface\\Icons\\Trade_BlackSmithing" -- martillo y yunque: profesiones (minimapa y lista de addons)
ES.ahOpen = false

-- Cachés que cuelgan de variables locales de un archivo y no de ES (el índice de
-- mercado, las ideas de Ganar dinero...): /cj mem (DevTools.lua, solo en la copia de
-- desarrollo) no las vería y saldrían en "el resto". Cada archivo apunta las suyas:
-- ES.MemPart("nombre", function() return lo_que_ocupa end)
ES.MemParts = {}
function ES.MemPart(name, get) ES.MemParts[#ES.MemParts + 1] = { name = name, get = get } end

-- AH abierta: por el evento o porque su ventana está a la vista (si el evento se
-- pierde, el botón de escanear no debe quedarse en gris con la AH delante)
-- El cliente puede tener las dos ventanas (moderna y clásica): vale cualquiera
-- (sin crear una tabla en cada llamada: se mira con cada GET_ITEM_INFO_RECEIVED)
local function AHFrameShown()
  local f = AuctionHouseFrame
  if f and f.IsShown and f:IsShown() then return true end
  f = AuctionFrame
  if f and f.IsShown and f:IsShown() then return true end
  return false
end

function ES:IsAuctionHouseOpen()
  if self.neutralAH then return false end -- (la neutral no tiene soporte: ver DetectAuctionHouse)
  if self.ahOpen then return true end
  if AHFrameShown() then
    self.ahOpen = true
    return true
  end
  return false
end

-- Recetas que solo puede aprender el otro bando (p. ej. el estandarte de facción) u
-- otra clase (Thistle Tea, solo pícaro): fuera de los datos, así no salen en la
-- colección, las rutas ni los contadores. Sin bando o sin clase, eso no se quita
function ES:DropOtherFactionRecipes()
  local mine = UnitFactionGroup and UnitFactionGroup("player")
  if mine ~= "Alliance" and mine ~= "Horde" then mine = nil end
  local class = UnitClass and select(2, UnitClass("player"))
  -- Profesiones de otra clase (Venenos, de pícaro): fuera de la lista, sin tarjeta, página
  -- ni ruta. Sin clase, se quedan. Se rehace desde la lista completa (ALL_PROFESSIONS) y
  -- en la misma tabla, que otros módulos guardan: así no depende de la clase de antes
  if class then
    self.ALL_PROFESSIONS = self.ALL_PROFESSIONS or { unpack(self.PROFESSIONS) }
    for i = #self.PROFESSIONS, 1, -1 do self.PROFESSIONS[i] = nil end
    for _, p in ipairs(self.ALL_PROFESSIONS) do
      if not (p.class and p.class ~= class) then self.PROFESSIONS[#self.PROFESSIONS + 1] = p end
    end
    self.recipeDataKeys = nil -- (ES:RecipeDataKeys la vuelve a hacer sin ellas)
  end
  for _, prof in ipairs(self.PROFESSIONS) do
    local data = self.Data[prof.key]
    for id, r in pairs(data and data.recipes or {}) do
      if (mine and r.faction and r.faction ~= mine) or (class and r.class and r.class ~= class) then
        data.recipes[id] = nil
      end
    end
  end
end

-- Icono de misión ("!" amarillo): el atlas en alta resolución del cliente si lo
-- tiene; si no, la textura clásica (pixelada a tamaño grande)
local QUEST_ATLAS, QUEST_TEXTURE = "QuestNormal", "Interface\\GossipFrame\\AvailableQuestIcon"
local function HasAtlas(name)
  return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end
-- Para el texto: |A...|a o |T...|t
function ES.QuestIconMarkup(size)
  if HasAtlas(QUEST_ATLAS) then return string.format("|A:%s:%d:%d|a", QUEST_ATLAS, size, size) end
  return string.format("|T%s:%d|t", QUEST_TEXTURE, size)
end
-- Para una textura
function ES.SetQuestIcon(tex)
  if HasAtlas(QUEST_ATLAS) and tex.SetAtlas then tex:SetAtlas(QUEST_ATLAS) else tex:SetTexture(QUEST_TEXTURE) end
end
-- Las filas aceptan icon = ES.QUEST_ICON y lo pintan con ES.SetQuestIcon
ES.QUEST_ICON = "quest"

-- Diario del escaneo en CraftersJournalDB.scanLog (últimas 40 entradas): qué eventos
-- de la AH llegaron y cómo acabó cada escaneo. Para diagnosticar fallos en el juego.
function ES:ScanLog(text)
  if not self.db then return end
  if type(self.db.scanLog) ~= "table" then self.db.scanLog = {} end
  local log = self.db.scanLog
  log[#log + 1] = (date and date("%H:%M:%S") or tostring(time())) .. " " .. text
  while #log > 40 do table.remove(log, 1) end
end

-- Nivel máximo de las profesiones (Artesano): los planes llegan hasta aquí
ES.MAX_SKILL = 300

-- Profesiones de fabricación (tarjetas de la portada). `key` es el nombre de su
-- tabla en ES.Data; `icon`, su imagen en el juego.
-- El orden de esta lista es el orden interno de las tarjetas (la portada y
-- Patterns, ver ES.SortProfessionCards): las principales y, al final, las
-- secundarias (Cocina, Primeros auxilios)
local ICONS = "Interface\\Icons\\"
ES.PROFESSIONS = {
  { key = "Alchemy",        label = "Alquimia",      icon = ICONS .. "Trade_Alchemy" },
  { key = "Blacksmithing",  label = "Herrería",      icon = ICONS .. "Trade_BlackSmithing" },
  { key = "Enchanting",     label = "Encantam.",     icon = ICONS .. "Trade_Engraving", name = "Encantamiento" },
  { key = "Engineering",    label = "Ingeniería",    icon = ICONS .. "Trade_Engineering" },
  { key = "Leatherworking", label = "Peletería",     icon = ICONS .. "INV_Misc_ArmorKit_17" },
  { key = "Tailoring",      label = "Sastrería",     icon = ICONS .. "Trade_Tailoring" },
  -- Secundarias
  { key = "Cooking",        label = "Cocina",        icon = ICONS .. "INV_Misc_Food_15" },
  { key = "FirstAid",       label = "Primeros aux.", icon = ICONS .. "Spell_Holy_SealOfSacrifice", name = "Primeros auxilios" },
  -- De clase: solo la ve un pícaro (ES:DropOtherFactionRecipes la quita a las demás clases).
  -- Sin rangos: su tope es el nivel del personaje x 5 y cada receta pide un nivel (Data/Poisons.lua)
  { key = "Poisons",        label = "Venenos",       icon = ICONS .. "Trade_BrewPoison", class = "ROGUE" },
}

-- Orden de las tarjetas de profesión (la portada y Patterns): primero las que
-- tiene el personaje y luego las demás; dentro de cada sección, el orden de
-- ES.PROFESSIONS. entries = { { learned, order } } (order: su posición en la lista)
function ES.SortProfessionCards(entries)
  table.sort(entries, function(a, b)
    if a.learned ~= b.learned then return a.learned end
    return a.order < b.order
  end)
end

-- Otras recetas que no son de una profesión del addon (sin página ni ruta): la fundición
-- de Minería (Data/Mining.lua). La ruta de otra profesión las usa si el personaje las
-- sabe (ES:ForeignProducers)
ES.EXTRA_RECIPE_DATA = {
  { key = "Mining", label = "Minería" },
}

function ES:ProfLabel(key)
  for _, p in ipairs(self.PROFESSIONS) do
    if p.key == key then return L[p.name or p.label] end
  end
  for _, p in ipairs(self.EXTRA_RECIPE_DATA) do
    if p.key == key then return L[p.label] end
  end
  return key
end

-- Las tablas de ES.Data con recetas: las de las profesiones y las de EXTRA_RECIPE_DATA
function ES:RecipeDataKeys()
  if not self.recipeDataKeys then
    local keys = {}
    for _, p in ipairs(self.PROFESSIONS) do keys[#keys + 1] = p.key end
    for _, p in ipairs(self.EXTRA_RECIPE_DATA) do keys[#keys + 1] = p.key end
    self.recipeDataKeys = keys
  end
  return self.recipeDataKeys
end

-- Una receta por su id (el hechizo), de cualquier profesión o de la fundición:
-- receta, clave de su tabla en ES.Data. nil si no está en los datos
function ES:RecipeByID(id)
  if not id then return nil end
  for _, key in ipairs(self:RecipeDataKeys()) do
    local data = ES.Data[key]
    local r = data and data.recipes and data.recipes[id]
    if r then return r, key end
  end
end

local DEFAULTS = {
  minimap = { minimapPos = 225 }, -- (LibDBIcon: posición en grados y hide)
  scans = {},
}

-- Números para mostrar en español: coma decimal ("2,5"), sin decimales a
-- partir de 10 ("15", no "14.7", que en español parece catorce mil)
function ES.Num(x)
  if not x then return "—" end
  if math.abs(x) >= 10 then return tostring(math.floor(x + 0.5)) end
  local s = string.format("%.1f", x):gsub("%.0$", "")
  if ES.lang ~= "en" then s = s:gsub("%.", ",") end -- (coma en español, alemán y francés; punto en inglés)
  return s
end

function ES:Print(msg)
  print("|cff33ccffCrafter's Journal|r: " .. tostring(msg))
end

-- La clave de la AH de tu ruleset y bando (ES:RealmKey) y la del personaje
-- (ES:CharKey): Keys.lua. La AH neutral no tiene soporte (ver DetectAuctionHouse)

-- Los mapas de las tres AH neutrales: en Classic, Bahía del Botín, Gadgetzan y Vista
-- Eterna no tienen mapa propio, el mapa es el de su zona
local NEUTRAL_AH_MAPS = {
  [1434] = true, -- Tuercespina (Bahía del Botín)
  [1446] = true, -- Tanaris (Gadgetzan)
  [1452] = true, -- Cuna del Invierno (Vista Eterna)
}

-- Al abrir la AH: es la neutral si el subastador no es de ninguna de las dos facciones
-- y estás en una de las tres zonas de arriba. Un subastador sin facción en otra zona (el
-- Skyborne de Valanaar, de WoW Forever) conecta con la AH de tu facción; también si el
-- juego no dice en qué mapa estás (las tres ciudades goblin siempre lo dicen).
-- La AH neutral no tiene soporte: el addon hace como si no hubiera ninguna AH abierta
-- (ni escanea, ni lee el escaneo de otro addon, ni abre sus ventanas) y sigue con los
-- precios de la de tu facción. Antes pasaba a usar los de la neutral, casi nunca
-- escaneada, y las rutas se quedaban sin precios hasta volver a abrir la de tu facción.
-- Devuelve true si es la neutral
local function DetectAuctionHouse()
  local npcFaction = UnitFactionGroup("npc")
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  ES:ScanLog("mapa " .. tostring(map) .. ", subastador " .. tostring(npcFaction))
  local neutral = UnitExists("npc") and npcFaction ~= "Alliance" and npcFaction ~= "Horde"
    and NEUTRAL_AH_MAPS[map] == true
  ES.neutralAH = neutral or nil
  if neutral and not ES.neutralWarned then
    ES.neutralWarned = true -- (una vez por sesión: no en cada visita)
    ES:NeutralAHNotice()
  end
  return neutral
end

-- Aviso en una ventana (antes, una línea en el chat que pasaba desapercibida): en la
-- neutral el addon aún no funciona. Sale una vez por sesión, sin casilla para apagarlo
-- ni opción (antes, ES.db.noNeutralAHNotice: se borra al cargar)
function ES:NeutralAHNotice()
  if not self.Confirm then return end
  self:Confirm({
    noCheck = true, single = true, extra = 32,
    title = L["Casa de Subastas neutral"],
    text = L["Crafter's Journal aún no funciona en la Casa de Subastas neutral. Aquí no escanea ni abre sus ventanas; tus rutas y precios siguen siendo los de la Casa de Subastas de tu facción."],
    yes = L["Aceptar"], closeOn = "AUCTION_HOUSE_CLOSED",
    onYes = function() end,
  })
end

local function ApplyDefaults(db, defaults)
  for k, v in pairs(defaults) do
    if type(v) == "table" then
      if type(db[k]) ~= "table" then db[k] = {} end
      ApplyDefaults(db[k], v)
    elseif db[k] == nil then
      db[k] = v
    end
  end
end

-- Helpers de objetos compatibles con API antigua y moderna
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantCompat = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- Nombres de recetas y objetos de un idioma (Data/Names_esES.lua, _deDE, _frFR, _ruRU; los
-- genera tools/gen_names.py): { spells, items }, o nil (inglés: los de los datos).
-- Cada archivo los deja como una sola cadena ("S<receta>=nombre" / "I<objeto>=nombre",
-- una por línea), que ocupa ~3 veces menos que la tabla: se convierte en tabla la
-- primera vez que se pide el idioma, y solo se quedan convertidos los que se usan (el
-- del addon y el del cliente: ES.ReleaseUnusedNames). Un jugador en inglés no
-- convierte ninguno.
local expandedNames = {} -- [idioma] = { spells, items }
ES.MemPart("nombres de otros idiomas convertidos", function() return expandedNames end)
function ES.NamesFor(lang)
  local set = expandedNames[lang]
  if set then return set end
  local raw = ES.Data.Names and ES.Data.Names[lang]
  -- (farm-qa-fixes 4) y las criaturas de los farmeos (Data/NpcNames_*.lua, «N<criatura>=nombre»)
  local npcRaw = ES.Data.NpcNames and ES.Data.NpcNames[lang]
  if type(raw) ~= "string" and type(npcRaw) ~= "string" then return raw end
  set = { spells = {}, items = {}, npcs = {} }
  local spells, items, npcs = set.spells, set.items, set.npcs
  for line in ((type(raw) == "string" and raw or "") .. "\n" .. (type(npcRaw) == "string" and npcRaw or "")):gmatch("[^\n]+") do
    local kind, id, name = line:match("^([SIN])(%d+)=(.*)$")
    if kind == "S" then spells[tonumber(id)] = name elseif kind == "I" then items[tonumber(id)] = name
    elseif kind == "N" then npcs[tonumber(id)] = name end
  end
  expandedNames[lang] = set
  return set
end

-- (farm-qa-fixes 4) El nombre de una criatura en el idioma del addon (los de QuestieDB,
-- Data/NpcNames_*.lua); sin él, el inglés de FarmSpawns
function ES:NpcName(npcID, english)
  local names = ES.NamesFor(self.lang)
  return names and names.npcs and names.npcs[npcID] or english
end

-- Lo mismo por el nombre inglés (el farmeo padre llega con el nombre, no con la criatura): el
-- de la criatura de FarmSpawns que se llama así, si solo hay una traducción; si no, tal cual
local npcsByEnglish = {} -- [idioma] = { [inglés] = nombre o false }
function ES:NpcLabel(english)
  if type(english) ~= "string" or english == "" then return english end
  local names = ES.NamesFor(self.lang)
  if not (names and names.npcs and next(names.npcs)) then return english end
  local map = npcsByEnglish[self.lang]
  if not map then
    map = {}
    local spawns = ES.Data and type(ES.Data.FarmSpawns) == "table" and ES.Data.FarmSpawns or {}
    for _, zone in pairs(spawns) do
      for id, e in pairs(type(zone) == "table" and type(zone.npc) == "table" and zone.npc or {}) do
        local es = type(e) == "table" and names.npcs[id]
        if es then
          local had = map[e[1]]
          map[e[1]] = (had == nil or had == es) and es or false
        end
      end
    end
    npcsByEnglish[self.lang] = map
  end
  return map[english] or english
end

-- Olvida los idiomas convertidos (y los nombres por inglés): al cargar el módulo de Farmeo
-- llegan los nombres de sus criaturas (Data/NpcNames_*.lua, split-farming-module)
function ES.ForgetExpandedNames()
  for lang in pairs(expandedNames) do expandedNames[lang] = nil end
  for lang in pairs(npcsByEnglish) do npcsByEnglish[lang] = nil end
end

-- ¿Está convertido en tabla ese idioma? (pruebas y /cj mem)
function ES.NamesExpanded(lang) return expandedNames[lang] ~= nil end

-- Suelta los idiomas convertidos que ya no se usan (ni el del addon ni el del cliente):
-- vuelven a ocupar solo su cadena. Al cambiar de idioma (ES:SetLanguage)
function ES.ReleaseUnusedNames()
  local client = ES.DefaultLanguage()
  for lang in pairs(expandedNames) do
    if lang ~= ES.lang and lang ~= client then expandedNames[lang] = nil end
  end
end

-- Nombre de un objeto en el idioma del addon según los datos propios (Data/Names_*.lua)
-- o en inglés (ES.Data.ItemNames); nil si no lo tenemos
function ES:DataItemName(itemID)
  local names = ES.NamesFor(self.lang)
  local local_ = names and names.items[itemID]
  if local_ then return local_ end
  return ES.Data.ItemNames and ES.Data.ItemNames[itemID] -- si no cambia, es igual que en inglés
end

-- ¿Sale el objeto al buscar `query` (en minúsculas)? Por su nombre en el idioma del addon
-- o en inglés, de los datos propios: no depende de lo que el cliente tenga en caché
local function ItemMatches(itemID, query)
  if not itemID then return false end
  local here = ES:DataItemName(itemID)
  if here and here:lower():find(query, 1, true) then return true end
  local en = ES.Data.ItemNames and ES.Data.ItemNames[itemID]
  return en ~= nil and en ~= here and en:lower():find(query, 1, true) ~= nil
end

-- ¿Sale la receta al buscar `query` (en minúsculas)? Por su nombre, el del objeto que
-- fabrica o el de su pergamino; con `withMaterials`, también por los materiales. En
-- español la receta y su objeto a menudo se llaman distinto (Mochila negra de seda
-- fabrica la Talega de seda negra), y el jugador busca lo que ve en la bolsa
function ES:RecipeMatches(recipe, query, withMaterials)
  if (recipe.name or ""):lower():find(query, 1, true) or (recipe.nameEN or ""):lower():find(query, 1, true) then
    return true
  end
  if ItemMatches(recipe.out and recipe.out[1], query) or ItemMatches(recipe.scroll, query) then return true end
  if withMaterials then
    for _, rq in ipairs(recipe.r or {}) do
      if ItemMatches(rq[1], query) then return true end
    end
  end
  return false
end

-- Datos de un objeto. El nombre que da el juego va en el idioma del cliente: si el
-- addon está en otro idioma, se usa el de los datos propios (si lo tenemos)
function ES:GetItemData(itemID)
  local name, _, quality, _, _, _, _, _, _, texture = GetItemInfoCompat(itemID)
  if not texture and GetItemInfoInstantCompat then
    texture = select(5, GetItemInfoInstantCompat(itemID))
  end
  if name and self.lang ~= ES.DefaultLanguage() then name = self:DataItemName(itemID) or name end
  return name, quality, texture
end

-- Recetas con el nombre en el idioma del addon: el de Data/Names_<idioma>.lua; en
-- inglés (o si ese idioma no lo cambia), el original (guardado en nameEN, que también
-- usa el buscador)
function ES:LocalizeRecipeNames()
  local set = ES.NamesFor(self.lang)
  local names = set and set.spells or {}
  for _, key in ipairs(self:RecipeDataKeys()) do
    for id, r in pairs(ES.Data[key] and ES.Data[key].recipes or {}) do
      if names[id] then
        r.nameEN = r.nameEN or r.name
        r.name = names[id]
      elseif r.nameEN then
        r.name = r.nameEN
      end
    end
  end
end

-- Cuántas unidades tienes de cada material de una profesión. Solo las bolsas: el
-- banco (y el correo) no se cuentan, lo que no llevas encima no se puede usar ya
-- y solo daba malentendidos ("tienes 88" con las chatarras ya convertidas)
-- Unidades de un objeto en las bolsas. GetItemCount cuenta también las bolsas puestas en
-- las casillas de bolsa: esas se están usando, no se venden ni sirven de material
-- ("tienes 2" con una sola Runecloth Bag en la mochila). Lo demás equipado sí cuenta (la
-- caña de pescar o el martillo puestos siguen siendo la herramienta que tienes)
function ES:ItemCount(itemID)
  local get = (C_Item and C_Item.GetItemCount) or GetItemCount
  local n = get and (get(itemID, false) or 0) or 0
  if n > 0 then n = math.max(0, n - ES.EquippedBags(itemID)) end
  return n
end

-- Cuántas bolsas de este objeto llevas puestas en las casillas de bolsa
function ES.EquippedBags(itemID)
  if not GetInventoryItemID then return 0 end
  local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
  local n = 0
  for _, bag in ipairs(ES.CarriedBags()) do
    if bag > 0 then
      local ok, slot = false, nil
      if toInv then ok, slot = pcall(toInv, bag) end
      if not (ok and slot) then slot = (CONTAINER_BAG_OFFSET or 19) + bag end
      if GetInventoryItemID("player", slot) == itemID then n = n + 1 end
    end
  end
  return n
end

-- Las bolsas que llevas encima: 0 a NUM_BAG_SLOTS y, en Forever, la de componentes
-- (Enum.BagIndex.ReagentBag = 5). Sin ella, las hierbas que caían ahí no contaban: el
-- paso "Recoge el correo" no se completaba al recogerlas
-- (sin Enum.BagIndex, NUM_TOTAL_EQUIPPED_BAG_SLOTS: las normales más la de componentes.
-- No se da por hecho que la 5 lo sea: en los clientes clásicos es la 1.ª del banco)
function ES.CarriedBags()
  local list = {}
  for bag = 0, NUM_BAG_SLOTS or 4 do list[#list + 1] = bag end
  local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagent then
    if reagent > list[#list] then list[#list + 1] = reagent end
  else
    for bag = list[#list] + 1, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0 do list[#list + 1] = bag end
  end
  return list
end

-- La bolsa de componentes (o nil): solo admite materiales
function ES.ReagentBag()
  local list = ES.CarriedBags()
  local last = list[#list]
  if last > (NUM_BAG_SLOTS or 4) then return last end
end

-- ¿El personaje ya sabe esta receta? (las recetas son hechizos del libro de hechizos)
function ES:IsRecipeKnown(spellID)
  if not spellID or spellID <= 0 then return false end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
    if ok and known then return true end
  end
  if IsPlayerSpell then
    local ok, known = pcall(IsPlayerSpell, spellID)
    if ok and known then return true end
  end
  return false
end

-- Especializaciones (recipe.spec): el hechizo que se aprende al elegirla (la misma tabla
-- que SPEC_SPELLS en tools/gen_profession.py). Swordsmith, Hammersmith y Axesmith son
-- los maestros de armas de Weaponsmith (Blazing Rapier pide Master Swordsmith)
local SPEC_SPELLS = {
  Armorsmith = 9788, Weaponsmith = 9787,
  Swordsmith = 17039, Hammersmith = 17040, Axesmith = 17041,
  Gnomish = 20219, Goblin = 20222,
  Dragonscale = 10656, Elemental = 10658, Tribal = 10660,
}
local SPEC_ORDER = { "Armorsmith", "Weaponsmith", "Swordsmith", "Hammersmith", "Axesmith",
  "Gnomish", "Goblin", "Dragonscale", "Elemental", "Tribal" }
function ES:HasSpecialization(spec)
  return self:IsRecipeKnown(SPEC_SPELLS[spec])
end
-- Firma de las especializaciones que tienes (para la clave de la ruta: aprender una
-- cambia qué recetas puede usar)
function ES:SpecStamp()
  local have = {}
  for _, spec in ipairs(SPEC_ORDER) do
    if self:HasSpecialization(spec) then have[#have + 1] = spec end
  end
  return table.concat(have, "+")
end

---------------------------------------------------------------------------
-- Working Overtime (talento de legado de Forever, árbol de Professions): +4% de
-- probabilidad de subir punto por rango (5 rangos: +20%). El árbol de legado es un
-- árbol de talentos moderno (C_Traits, sistema 45), y se lee como lo lee Questie su
-- talento Diplomat: el nodo cuyo hechizo es Working Overtime, y su rango comprado.
-- Se reconoce por su hechizo (1225451) o, si cambiara, por
-- el nombre; el ID encontrado se guarda (ES.db.overtimeSpell).
-- LAS RUTAS LO CUENTAN, MULTIPLICANDO: la probabilidad base x (1 + 0,04 x rango), no
-- sumando puntos. Medido: 408 fabricaciones amarillas y verdes a 5/5 (SkillUp Forever
-- #741, https://github.com/cjber/skillup-forever/issues/741, CSV en
-- https://gist.github.com/jp7312/e7961014d2f5b43617263ed67e9ebc50) dan x1,20 (IC 95%
-- 1,11-1,24); +20 puntos queda a z = -5 y da por seguro un fallo registrado (Wicked
-- Leather Belt a 299, base 80%). Sumado, la ruta prometía menos de la mitad de las
-- fabricaciones (CurseForge: "casi el triple"). Los rangos 1-4 se extrapolan de la
-- curva del juego (4/8/12/16/20). COUNT_OVERTIME = false lo vuelve a dejar fuera
---------------------------------------------------------------------------
ES.COUNT_OVERTIME = true
local LEGACY_SYSTEM_ID = 45
local OVERTIME_SPELL = 1225451
local OVERTIME_NAME = "Working Overtime"
local OVERTIME_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_03"
ES.OVERTIME_PER_RANK = 0.04

-- Icono del talento (el del juego; si no lo da, el reloj de bolsillo de su ficha)
function ES:OvertimeIcon()
  local spellID = (self.db and self.db.overtimeSpell) or OVERTIME_SPELL
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, tex = pcall(C_Spell.GetSpellTexture, spellID)
    if ok and tex then return tex end
  end
  if GetSpellTexture then
    local ok, tex = pcall(GetSpellTexture, spellID)
    if ok and tex then return tex end
  end
  return OVERTIME_ICON
end

local function SpellNameOf(spellID)
  if C_Spell and C_Spell.GetSpellName then
    local ok, name = pcall(C_Spell.GetSpellName, spellID)
    if ok and name then return name end
  end
  if GetSpellInfo then
    local ok, name = pcall(GetSpellInfo, spellID)
    if ok then return name end
  end
end

-- Rango de Working Overtime (0-5) y su hechizo, o nil si el juego no deja leerlo
function ES:ReadWorkingOvertime()
  local T = C_Traits
  if not (T and T.GetConfigIDBySystemID and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo
    and T.GetEntryInfo and T.GetDefinitionInfo) then return nil end
  local ok, configID = pcall(T.GetConfigIDBySystemID, LEGACY_SYSTEM_ID)
  if not ok or not configID then return nil end
  local okInfo, configInfo = pcall(T.GetConfigInfo, configID)
  if not okInfo or not configInfo or not configInfo.treeIDs then return nil end
  local known = self.db and self.db.overtimeSpell
  for _, treeID in ipairs(configInfo.treeIDs) do
    local okNodes, nodes = pcall(T.GetTreeNodes, treeID)
    for _, nodeID in ipairs(okNodes and nodes or {}) do
      local okNode, node = pcall(T.GetNodeInfo, configID, nodeID)
      for _, entryID in ipairs(okNode and node and node.entryIDs or {}) do
        local okEntry, entry = pcall(T.GetEntryInfo, configID, entryID)
        local okDef, def = false, nil
        if okEntry and entry and entry.definitionID then okDef, def = pcall(T.GetDefinitionInfo, entry.definitionID) end
        local spellID = okDef and def and def.spellID
        if spellID and (spellID == OVERTIME_SPELL or spellID == known or SpellNameOf(spellID) == OVERTIME_NAME
          or def.overrideName == OVERTIME_NAME) then
          if self.db then self.db.overtimeSpell = spellID end
          return node.currentRank or node.ranksPurchased or 0, spellID
        end
      end
    end
  end
  return 0, nil -- (el árbol se lee, pero no tiene el talento)
end

-- Lee el rango (el indicador) y, si las rutas lo cuentan (ES.COUNT_OVERTIME) y cambió,
-- lo aplica a las rutas (Planner.SKILL_BONUS) y las rehace
function ES:UpdateSkillUpBonus()
  local rank = self:ReadWorkingOvertime()
  if rank == nil then return end -- (sin datos aún: se queda lo que había)
  local bonus = ES.COUNT_OVERTIME and rank * ES.OVERTIME_PER_RANK or 0
  self.overtimeRank = rank
  if ES.Planner and ES.Planner.SKILL_BONUS ~= bonus then
    ES.Planner.SKILL_BONUS = bonus
    if self.ClearHomeCache then self:ClearHomeCache() end
    if self.RefreshAllViews then pcall(self.RefreshAllViews, self) end
  end
  -- (el indicador de la cabecera, si la ventana está creada)
  if self.RefreshOvertimeBadge then pcall(self.RefreshOvertimeBadge, self) end
end

do
  local f = CreateFrame("Frame")
  -- (con pcall: ES.SafeRegister se define más abajo; un evento que el cliente no tenga, se salta)
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "TRAIT_CONFIG_UPDATED", "TRAIT_NODE_CHANGED", "TRAIT_TREE_CHANGED" }) do
    pcall(f.RegisterEvent, f, e)
  end
  f:SetScript("OnEvent", function()
    if not ES.db then return end
    -- (al entrar el árbol puede no estar aún: se mira otra vez un poco después)
    ES:UpdateSkillUpBonus()
    if C_Timer then C_Timer.After(3, function() if ES.db then ES:UpdateSkillUpBonus() end end) end
  end)
end

---------------------------------------------------------------------------
-- Reputación (recetas que piden un nivel con una facción: rep = { facción, nivel })
---------------------------------------------------------------------------
-- Nombres por si el juego aún no conoce la facción (no la has descubierto)
local FACTION_NAMES = ES.Localize({
  [59] = "Hermandad del Torio", [270] = "Tribu Zandalar", [529] = "El Alba Argenta",
  [576] = "Bastión Fauces de Madera", [609] = "Círculo Cenarion", [749] = "Srs. del Agua de Hydraxis",
})

-- Nivel actual con la facción (1 odiado ... 4 neutral ... 8 exaltado); neutral si no la conoces
function ES:Standing(factionID)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, data = pcall(C_Reputation.GetFactionDataByID, factionID)
    if ok and data and data.reaction then return data.reaction, data.name end
  end
  if GetFactionInfoByID then
    local ok, name, _, standing = pcall(GetFactionInfoByID, factionID)
    if ok and standing then return standing, name end
  end
  return 4, nil
end

function ES:FactionName(factionID)
  local _, name = self:Standing(factionID)
  return name or FACTION_NAMES[factionID] or (L["facción "] .. factionID)
end

function ES.StandingName(standing)
  return _G["FACTION_STANDING_LABEL" .. standing] or (L["nivel "] .. standing)
end

-- ¿Tienes la reputación que pide? (sin requisito, sí)
function ES:RepMet(rep)
  return not rep or (self:Standing(rep[1])) >= rep[2]
end

-- Firma de tus niveles con las facciones que piden recetas: cambia solo al subir
-- de nivel (UPDATE_FACTION salta con cada punto de reputación)
function ES:RepStamp()
  if not self.repFactions then
    self.repFactions = {}
    local seen = {}
    for _, data in pairs(ES.Data) do
      if type(data) == "table" and data.recipes then
        for _, r in pairs(data.recipes) do
          if r.rep and not seen[r.rep[1]] then
            seen[r.rep[1]] = true
            self.repFactions[#self.repFactions + 1] = r.rep[1]
          end
        end
      end
    end
    table.sort(self.repFactions)
  end
  local parts = {}
  for i, f in ipairs(self.repFactions) do parts[i] = (self:Standing(f)) end
  return table.concat(parts, ",")
end

-- Lo que llevas de los materiales de una profesión y, con `foreign` (ES:ForeignProducers),
-- también de los de las recetas de otras profesiones que la ruta puede usar (el Mithril
-- Ore que se funde para Herrería)
function ES:GetOwnedReagents(data, foreign)
  local owned, seen = {}, {}
  local function Count(recipes)
    for _, r in pairs(recipes) do
      for _, rq in ipairs(r.r) do
        local itemID = rq[1]
        if not seen[itemID] then
          seen[itemID] = true
          local count = ES:ItemCount(itemID)
          if count and count > 0 then owned[itemID] = count end
        end
      end
    end
  end
  Count(data.recipes)
  if foreign then Count(foreign.recipes) end
  -- Herramientas (bastones rúnicos)
  for itemID, count in pairs(ES:CarriedTools()) do owned[itemID] = count end
  return owned
end

-- Las herramientas que llevas (bastones rúnicos, martillo, llave...): { [itemID] = unidades }.
-- La ruta las mira siempre, con o sin "usar lo de las bolsas": no se gastan y una vara
-- mejor sirve de las inferiores (CurseForge: pedía el Runed Silver Rod llevando el de oro)
function ES:CarriedTools()
  local tools = {}
  for _, tool in pairs(ES.Data.Tools or {}) do
    local count = ES:ItemCount(tool.item)
    if count and count > 0 then tools[tool.item] = count end
  end
  return tools
end

-- Familias de herramientas que piden las recetas de una profesión: { [familia] = true }
local toolFamilies = {}
local function ToolFamilies(profKey)
  if toolFamilies[profKey] then return toolFamilies[profKey] end
  local fams, tools = {}, ES.Data.Tools or {}
  local data = ES.Data[profKey]
  for _, r in pairs(data and data.recipes or {}) do
    for _, t in ipairs({ r.tool, r.tool2 }) do
      if tools[t] then fams[tools[t].family or "rod"] = true end
    end
  end
  toolFamilies[profKey] = fams
  return fams
end

-- La mejor herramienta de cada familia en `tools` (nil: las que llevas), para la clave
-- de la ruta: "rod7,hammer4" (solo cambia si cambia lo que la ruta da por hecho). Con
-- `profKey`, solo las familias que piden sus recetas: un martillo no cambia la ruta de
-- Encantamiento, y Peletería (sin herramientas) no mira las bolsas
function ES:ToolsStamp(tools, profKey)
  local fams = profKey and ToolFamilies(profKey)
  if fams and not next(fams) then return "" end
  local best = {}
  for _, tool in pairs(ES.Data.Tools or {}) do
    local fam = tool.family or "rod"
    if not fams or fams[fam] then
      local have = tools and tools[tool.item] or (not tools and ES:ItemCount(tool.item)) or 0
      if have > 0 and tool.mask > (best[fam] or 0) then best[fam] = tool.mask end
    end
  end
  local parts = {}
  for fam, mask in pairs(best) do parts[#parts + 1] = fam .. mask end
  table.sort(parts)
  return table.concat(parts, ",")
end

-- Recetas de otras profesiones (y de la fundición de Minería) que el personaje sabe y
-- fabrican algo que usa `profKey`: un minero que sube Herrería funde el mineral en vez
-- de comprar las barras (CurseForge: "76 Mithril Ore that could be smelted"). También lo
-- que piden esas recetas (Iron Bar para Smelt Steel). Solo las que ya sabes: la ruta no
-- propone aprender recetas de otra profesión.
-- { producers = { [objeto] = { receta, ... } }, recipes = { [receta] = r },
--   prof = { [receta] = clave de su profesión }, stamp = "ids sabidas" (para la clave estable) }
-- Se guarda hasta que cambian las recetas sabidas (CheckLearned) o se vacía ES.knownStamp
ES.foreignCache = {}
function ES:ForeignProducers(profKey)
  if self.foreignCacheFor ~= self.knownStamp then
    self.foreignCache, self.foreignCacheFor = {}, self.knownStamp
  end
  local cached = self.foreignCache[profKey]
  if cached then return cached end
  -- (de las profesiones, solo las que tiene el personaje: no puede saber recetas de las demás)
  local out = ES.Planner.ForeignProducers(profKey, self:RecipeDataKeys(), function(_, d)
    return not d.ranks or (d.skillLine and self.GetProfessionSkill and self:GetProfessionSkill(d.skillLine))
  end)
  self.foreignCache[profKey] = out
  return out
end

---------------------------------------------------------------------------
-- Botón del minimapa: con LibDBIcon (la librería estándar), no un botón propio.
-- Leatrix Plus avisaba ("This is a custom button. Please ask the addon author to use
-- the standard LibDBIcon library") y los addons que agrupan botones del minimapa
-- (MinimapButtonButton...) no lo reconocían. ES.db.minimap = { hide, minimapPos }:
-- la posición de antes (angle, en grados y con la misma convención) se conserva
---------------------------------------------------------------------------
local MINIMAP_NAME = "CraftersJournal"

local function CreateMinimapButton()
  local db = ES.db.minimap
  if db.minimapPos == nil and db.angle then db.minimapPos = db.angle % 360 end
  db.angle = nil
  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  local icon = LibStub and LibStub("LibDBIcon-1.0", true)
  if not (LDB and icon) then return end
  local object = LDB:NewDataObject(MINIMAP_NAME, {
    type = "launcher",
    text = "Crafter's Journal",
    icon = ES.ICON,
    OnClick = function() ES:ToggleMainFrame() end,
    OnTooltipShow = function(tt)
      tt:AddLine("Crafter's Journal")
      tt:AddLine(L["Clic: abrir/cerrar panel"], 1, 1, 1)
      tt:AddLine(L["Arrastrar: mover botón"], 1, 1, 1)
    end,
  })
  if not icon:IsRegistered(MINIMAP_NAME) then icon:Register(MINIMAP_NAME, object, db) end
  ES.minimapIcon = icon
end
ES.CreateMinimapButton = CreateMinimapButton -- (pruebas)

-- Enseñar u ocultar el botón (/cj minimap)
function ES:SetMinimapShown(show)
  self.db.minimap.hide = not show or nil
  if not self.minimapIcon then return end
  if show then self.minimapIcon:Show(MINIMAP_NAME) else self.minimapIcon:Hide(MINIMAP_NAME) end
end

-- Recalcula todos los apartados que dependen de los datos de la AH activa (tras
-- un escaneo o al cambiar de AH). Lo que no está a la vista se recalcula al mostrarse.
function ES:RefreshAllViews()
  if self.ClearHomeCache then self:ClearHomeCache() end        -- precios nuevos: planes de las tarjetas
  if self.RenderHome then self:RenderHome() end                -- portada (tarjetas)
  if self.RefreshProfessionPages then self:RefreshProfessionPages() end -- planes de cada profesión
  if self.Earn then self.Earn:Clear() end                       -- Ganar dinero
  if self.RenderEarn then self:RenderEarn() end
  if self.RenderInventory then self:RenderInventory() end      -- Inventario
  if self.RefreshPatternPages then self:RefreshPatternPages() end -- Colección de recetas
  if self.RenderCalculator then self:RenderCalculator() end    -- Calculadora (sus precios salen del escaneo)
  if self.RenderShopping then self:RenderShopping() end        -- Lista de compra
  if self.Favor then self.Favor.Clear() end                     -- Merchant's Favor (precios de cajas y paquetes)
  if self.RenderFavor then self:RenderFavor() end
  if self.AuctionSell and self.AuctionSell.Refresh then self.AuctionSell:Refresh() end -- ventana de vender junto a la AH
  -- (y el asistente: el paso de anunciar el lote, al precio de este escaneo)
  if self.Assistant and self.Assistant.Refresh then pcall(self.Assistant.Refresh) end
end

-- Menú de addons del minimapa (compartment)
function CraftersJournal_OnAddonCompartmentClick()
  ES:ToggleMainFrame()
end

---------------------------------------------------------------------------
-- Eventos
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
-- Registro protegido: si un evento no existe en este cliente, no rompe la carga del addon
function ES.SafeRegister(frame, event)
  local ok = pcall(frame.RegisterEvent, frame, event)
  return ok
end
-- Id del PNJ con el que hablas (vendedor, instructor), sacado de su GUID. Dentro de
-- bandas y mazmorras el juego da ese GUID como "secreto" (issecretvalue): leerlo es un
-- error de taint ("attempt to index local 'guid' (a secret string value...)", el robot
-- de reparaciones de Cima Hyjal, issue #22). Entonces no hay id: allí no hace falta
function ES.NpcID(unit)
  local guid = UnitGUID and UnitGUID(unit or "npc")
  if guid == nil or (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return nil end
  return tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end
-- Lo de cada personaje: las rutas empezadas, los ajustes de cada profesión (objetivo,
-- opciones, recetas quitadas) y la última profesión vista. Se guarda en
-- ES.db.characters[GUID del personaje]; mientras juegas, ES.db.prof y ES.db.lastProf
-- son los suyos. Así otro personaje no ve tu ruta, y al volver con este la recuperas.
-- Por GUID y no por "nombre-reino": en Forever varios personajes de la cuenta
-- pueden llamarse igual en el mismo reino (Ventura...) y compartían rutas.
local PENDING = "pending" -- el juego aún no da el GUID (se corrige al entrar al mundo)
local function CharDataKey()
  local guid = UnitGUID and UnitGUID("player")
  return (type(guid) == "string" and guid ~= "") and guid or PENDING
end

local function LoadCharacterData()
  local db = ES.db
  local key = CharDataKey()
  -- Lo guardado por nombre (ES.db.chars) o para toda la cuenta no se sabe de qué
  -- personaje es: no se reparte (cada uno empieza de cero una vez)
  db.chars, db.charsMigrated = nil, nil
  db.characters = db.characters or {}
  local c = db.characters[key] or {}
  db.characters[key] = c
  c.prof = c.prof or {}
  -- El máximo pasó de 225 a 300: el objetivo guardado en 225 era el máximo de
  -- antes, no uno elegido; pasa al nuevo (una vez; una ruta empezada no se toca)
  if not c.max300 then
    for _, settings in pairs(c.prof) do
      if type(settings) == "table" and settings.target == 225 and not settings.lock then settings.target = nil end
    end
    c.max300 = true
  end
  -- El objetivo por defecto pasó del máximo a tu nivel + 150 (las rutas largas tardan
  -- mucho en calcularse). Antes se guardaba siempre: el 300 guardado era el de
  -- entonces, no uno elegido; pasa al nuevo (una vez; una ruta empezada no se toca)
  if not c.target150 then
    for _, settings in pairs(c.prof) do
      if type(settings) == "table" and settings.target == 300 and not settings.lock then settings.target = nil end
    end
    c.target150 = true
  end
  -- El objetivo por defecto pasó de tu nivel + 150 (151, 152...) al final de tu tope
  -- (150, 225 o 300). Los guardados que no son uno de esos salían de ese nivel + 150
  -- (al subir, el anterior se quedaba guardado): fuera, una vez (sin tocar rutas empezadas)
  if not c.targetCaps then
    for _, settings in pairs(c.prof) do
      local t = type(settings) == "table" and settings.target
      if t and not settings.lock and t ~= 150 and t ~= 225 and t ~= 300 then settings.target = nil end
    end
    c.targetCaps = true
  end
  c.books = nil -- (la contabilidad del dinero ya no existe: fuera lo que guardó)
  db.tabs = nil -- (orden y pestañas ocultas: se quitó de Opciones)
  db.autoCraft = nil -- (pulsar un paso siempre fabrica: ya no es una opción)
  for _, settings in pairs(c.prof) do -- (ruta sin AH: ya no existe; la ruta siempre puede usarla)
    if type(settings) == "table" then
      settings.useAH = nil
      -- Ruta empezada sin sus niveles (lo guardado roto): no se puede rehacer y daba
      -- error al pintar la portada. Fuera: la ruta se vuelve a calcular y se puede
      -- empezar otra vez
      local lock = settings.lock
      if lock ~= nil and not (type(lock) == "table" and type(lock.from) == "number" and type(lock.to) == "number") then
        settings.lock = nil
      end
    end
  end
  -- Las listas de la compra de una ruta ya no se añaden a mano: con la ruta empezada
  -- salen solas (Shopping.PhaseList). Las guardadas de antes se quitan, una vez
  if not c.routeListsLive and type(c.shopping) == "table" then
    for i = #c.shopping, 1, -1 do
      if type(c.shopping[i]) == "table" and c.shopping[i].kind == "route" then table.remove(c.shopping, i) end
    end
  end
  c.routeListsLive = true
  db.prof, db.lastProf = c.prof, c.lastProf
  ES.charData, ES.charDataKey = c, key
end

-- Al entrar al mundo el GUID ya es seguro: si al cargar el addon el juego aún no lo
-- daba, lo de esta sesión (guardado como pendiente) pasa a ser de este personaje
local function CheckCharacterData()
  local key = CharDataKey()
  if not ES.charDataKey or ES.charDataKey == key or key == PENDING then return end
  local db = ES.db
  local old = db.characters[ES.charDataKey]
  db.characters[ES.charDataKey] = nil
  if ES.charDataKey == PENDING and not db.characters[key] then db.characters[key] = old end
  LoadCharacterData()
end

-- Al salir: lo del personaje queda solo en ES.db.characters (sin copias sueltas en ES.db)
local function SaveCharacterData()
  if not (ES.db and ES.charData) then return end
  ES.charData.lastProf = ES.db.lastProf
  ES.db.prof, ES.db.lastProf = nil, nil
end

ES.LoadCharacterData, ES.SaveCharacterData = LoadCharacterData, SaveCharacterData -- para pruebas

---------------------------------------------------------------------------
-- Registro de errores: las acciones que el juego le bloquea o prohíbe a este addon
-- (siempre) y sus errores de Lua (solo con /cj errores grabar, ver abajo) se apuntan
-- en CraftersJournalDB.errorLog (los mismos juntos, con cuántas veces), para
-- revisarlos después (/cj errores, o el archivo de SavedVariables). Los errores siguen
-- saliendo como siempre (ventana de errores, BugSack...).
---------------------------------------------------------------------------
local MAX_ERRORS = 50

-- La versión instalada, del .toc. Lo publicado lleva la de la etiqueta (el empaquetador
-- sustituye @project-version@; sin la v de "v0.64.0"). La copia de desarrollo, enlazada
-- al repositorio, lleva el marcador sin sustituir: "dev". Sin metadatos, nil
local function AddonVersion()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local v = get and get(ADDON_NAME, "Version")
  if type(v) ~= "string" or v == "" then return nil end
  if v:find("@", 1, true) then return "dev" end
  return (v:gsub("^[vV]", ""))
end
ES.AddonVersion = AddonVersion

function ES:RecordError(kind, msg, stack)
  if not self.db then return end
  msg = tostring(msg or "?"):sub(1, 300)
  self.db.errorLog = self.db.errorLog or {}
  local log, now = self.db.errorLog, time()
  for _, e in ipairs(log) do
    if e.kind == kind and e.msg == msg then
      e.count, e.last = e.count + 1, now
      return
    end
  end
  log[#log + 1] = { kind = kind, msg = msg, stack = stack and tostring(stack):sub(1, 1500) or nil, count = 1,
    first = now, last = now, version = AddonVersion() or "?" }
  while #log > MAX_ERRORS do table.remove(log, 1) end
end

do
  -- Errores de Lua: SOLO si el jugador lo pide (/cj errores grabar), hasta la próxima
  -- recarga. Antes el manejador se ponía siempre (al cargar y al entrar al mundo) y el
  -- código del addon corría en los errores de otros addons y del juego: lo que el
  -- juego hacía después quedaba contaminado (taint) a nombre de Crafter's Journal y le
  -- prohibía acciones protegidas (UseContainerItem al abrir una caja desde las bolsas,
  -- junto a EllesmereUI). Grabando, se apuntan solo los que pasan por los archivos de
  -- este addon y se pasan al manejador que hubiera (el del juego, BugGrabber...)
  -- (busy: por si los dos se llaman entre sí)
  local previous, busy
  -- Errores ya vistos que no son de este addon: no se vuelven a mirar. Un addon que da
  -- el mismo error en cada fotograma (yendo montado, por ejemplo) hacía que aquí se
  -- sacara la pila (debugstack, caro) sin parar, y ese tiempo se apuntaba a este
  -- addon (CurseForge: "CPU alta yendo montado")
  local notOurs, notOursN = {}, 0
  local function Handler(msg, ...)
    if busy then return end -- (el otro manejador nos ha vuelto a llamar: se corta aquí)
    busy = true
    local text = tostring(msg)
    if not notOurs[text] then
      local stack = debugstack and debugstack(2) or ""
      if text:find(ADDON_NAME, 1, true) or stack:find(ADDON_NAME, 1, true) then
        pcall(ES.RecordError, ES, "lua", msg, stack)
      else
        if notOursN >= 200 then notOurs, notOursN = {}, 0 end
        notOurs[text], notOursN = true, notOursN + 1
      end
    end
    if previous then pcall(previous, msg, ...) end
    busy = false
  end
  -- Empieza a grabar (/cj errores grabar). Devuelve true si se pudo
  function ES.RecordLuaErrors()
    if not (geterrorhandler and seterrorhandler) then return false end
    local current = geterrorhandler()
    if current ~= Handler then
      previous = current
      seterrorhandler(Handler)
    end
    return true
  end
  function ES.RecordingLuaErrors()
    return geterrorhandler ~= nil and geterrorhandler() == Handler
  end
  -- Acciones bloqueadas y prohibidas por el juego (funciones protegidas): siempre. Solo
  -- escuchan eventos, no se meten en la ejecución de nadie
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "ADDON_ACTION_BLOCKED")
  ES.SafeRegister(f, "ADDON_ACTION_FORBIDDEN")
  -- Si lo bloqueado es del mando (SetPreferredGamepadInteractTarget...), el jugador
  -- juega con mando y la compra en la AH le ha contaminado su interfaz: una vez por
  -- sesión, en el chat, la opción que lo evita (ES:GamepadSafe, AuctionUI.lua). Así
  -- quien no usa mando no pierde nada y quien sí sabe qué hacer
  local padHinted
  f:SetScript("OnEvent", function(_, event, addon, func)
    if addon == ADDON_NAME then
      ES:RecordError(event == "ADDON_ACTION_FORBIDDEN" and "prohibida" or "bloqueada", tostring(func),
        debugstack and debugstack(2) or nil)
      if not padHinted and tostring(func):lower():find("gamepad", 1, true)
        and not (ES.GamepadSafe and ES:GamepadSafe()) then
        padHinted = true
        ES:Print(L["El juego ha bloqueado el mando por culpa de Crafter's Journal (al comprar en la Casa de Subastas). Si juegas con mando, activa «Modo seguro para mando» en /cj opciones, Casa de Subastas, y haz /reload."])
      end
    end
  end)
end

ES.SafeRegister(events, "ADDON_LOADED")
ES.SafeRegister(events, "PLAYER_LOGIN")
ES.SafeRegister(events, "PLAYER_LOGOUT")
ES.SafeRegister(events, "AUCTION_HOUSE_SHOW")
ES.SafeRegister(events, "AUCTION_HOUSE_CLOSED")
ES.SafeRegister(events, "UPDATE_FACTION")

-- Farmeo (pestaña, panel y grabación) es un addon aparte, CraftersJournal_Farming
-- (split-farming-module, Bruno 2026-12-22: «lo mete todo», Reddit): LoadOnDemand, va en el
-- mismo zip y solo se carga al usarlo (ES.LoadFarm): al abrir la pestaña, con /cj farm o al
-- entrar con una sesión en marcha o el panel abierto. Quien no farmea no carga sus ~3 MB; quien
-- no lo quiere lo desmarca en la lista de addons y no hay pestaña. Guarda en lo del núcleo
-- (CraftersJournalDB.farm: la app de Windows lo lee ahí).
-- En la copia del desarrollador (la que carga DevTools.lua, que no se publica) se puede
-- apagar además con /cj farmeo off (ES.db.devFarm = false; ES.farmOn, en ADDON_LOADED).
ES.FARM_ADDON = "CraftersJournal_Farming"
ES.FARM_ICON = "Interface\\Icons\\INV_Pick_02"

local function AddOnAPI(name) return (C_AddOns and C_AddOns[name]) or _G[name] end

-- ¿Está el módulo cargado (y Farmeo encendido)? Lo que hace falta para usar ES.Farm y ES.FarmUI
function ES.FarmEnabled() return ES.farmOn == true and ES.Farm ~= nil end

-- ¿Se puede tener Farmeo? El módulo está instalado y activado en la lista de addons (cargado o
-- por cargar). Con esto sale la pestaña
function ES.FarmAvailable()
  if ES.farmOn ~= true then return false end
  if ES.Farm then return true end
  local info = AddOnAPI("GetAddOnInfo")
  if not info then return false end
  local ok, _, _, _, loadable, reason = pcall(info, ES.FARM_ADDON)
  if not ok then return false end
  return loadable == true or reason == "DEMAND_LOADED"
end

-- Carga el módulo si no lo está (una vez). true si Farmeo queda listo
function ES.LoadFarm()
  if ES.Farm then return ES.FarmEnabled() end
  if not ES.FarmAvailable() then return false end
  local load = AddOnAPI("LoadAddOn")
  if load then pcall(load, ES.FARM_ADDON) end
  if not ES.Farm then return false end
  -- (los nombres de criaturas llegan con el módulo: los idiomas ya convertidos se rehacen)
  ES.ForgetExpandedNames()
  return ES.FarmEnabled()
end

-- ¿Hay que cargarlo al entrar? Con una sesión en marcha (para seguir grabando y cerrarla si
-- entras con otro personaje) o con el panel de la sesión abierto
local function FarmNeededAtLogin(db)
  local farm = type(db.farm) == "table" and db.farm or nil
  if farm and type(farm.current) == "table" then return true end
  return type(db.farmPanel) == "table" and db.farmPanel.shown == true
end

-- Exportar la ruta a la web (Export.lua: botón de la cabecera, su ventana y su opción):
-- publicado desde la 0.79.0, con la web ya en producción (Export.URL)
function ES.WebEnabled() return true end

events:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
    CraftersJournalDB = CraftersJournalDB or {}
    ApplyDefaults(CraftersJournalDB, DEFAULTS)
    ES.db = CraftersJournalDB
    -- Farmeo: encendido; solo la copia del desarrollador lo apaga (ver ES.FarmEnabled)
    ES.farmOn = not (ES.devToolsLoaded == true and ES.db.devFarm == false)
    -- La clave de la AH y del personaje, y lo guardado con las de antes a las nuevas
    -- (Keys.lua: el cliente ya no da el reino)
    ES.Keys.Refresh()
    -- Escaneos sin hora o sin objetos (lo guardado roto): no sirven y rompían la
    -- ventana al abrirla ("Último escaneo: hace..." con la hora en nil). Fuera
    for key, scan in pairs(ES.db.scans) do
      if type(scan) ~= "table" or type(scan.time) ~= "number" or type(scan.items) ~= "table" then
        ES.db.scans[key] = nil
      end
    end
    LoadCharacterData()
    ES.lang = ES.db.lang or ES.DefaultLanguage()
    ES.ApplyClientFont()
    ES.db.lastGetAll, ES.db.serverLimit = nil, nil -- claves de versiones anteriores (ver Scanner.lua)
    -- (de versiones anteriores: modo desarrollo, pestaña Subastas y comandos de depuración)
    ES.db.userPreview, ES.db.topSortBy, ES.db.topWindow, ES.db.debugFrame, ES.db.trainerFeesCSV = nil, nil, nil, nil, nil
    ES.db.useGPS = nil -- (/cj gps de las pruebas: el GPS ya es el planificador de todos)
    ES.db.mail = nil   -- (lo que se leía del buzón en versiones anteriores: ya no se guarda nada del correo)
    ES.db.earnBudget = nil -- (presupuesto de Ganar dinero de versiones antiguas; el tope de ahora es earnInvestCap)
    -- El mínimo de Ganar dinero salió de la cabecera a Opciones (Bruno 16-12): lo que se
    -- eligió en la cabecera ya no se ve allí (un 30% olvidado dejaba el lote vacío). Una
    -- vez, vuelve al de por defecto
    -- En la 0.80.5 el mínimo vuelve a ser en oro (openspec earn-gold-minimum): el % guardado
    -- ya no vale y todos empiezan con el de por defecto (10s por receta desde el 21-12), una vez
    if not ES.db.earnMinGold then
      ES.db.earnMinPct, ES.db.earnMinMode, ES.db.earnMinProfit = nil, nil, nil
      ES.db.earnMinGold = true
    end
    -- (openspec earn-worth-crafting, 25-12) El mínimo en oro es por fabricación, no por receta, y vuelve el
    -- de retorno: lo guardado (50s por receta) no vale como 50s por fabricación. Una vez
    if not ES.db.earnMinPerCraft then
      ES.db.earnMinPct, ES.db.earnMinProfit = nil, nil
      ES.db.earnMinPerCraft = true
    end
    ES.db.earnMinInOptions = nil -- (la marca de la vez de la 0.79.0)
    ES.db.activeAH = nil -- (la última AH abierta: siempre es la de tu facción, ver RealmKey)
    ES.db.sellGear = nil -- (la opción del equipo es ahora protectGear, desactivada por defecto)
    ES.db.atrPrices = nil -- (precios de las búsquedas en Auctionator: ya no hay botón)
    ES:MigrateWindowOptions() -- (la ventana de vender en la AH, ahora con su propia opción)
    ES.db.devTools = nil -- (/cj devtools de una prueba: ahora es DevTools.lua, sin publicar)
    ES.Ledger:CleanTrainerFees() -- (lecturas de instructor con un nivel equivocado, una vez)
    -- Precios de vendedor "aprendidos" de tus ventas: ya no se usan (Ledger.lua; dos
    -- ventas cobradas juntas dejaban el doble). Fuera, con lo que se hubiera apuntado mal
    ES.db.sellSeen, ES.db.sellSeenCleaned = nil, nil
    -- (opción "Leer los escaneos de otros addons": ahora se leen siempre, ver Scanner.lua)
    ES.db.noForeignScans = nil
    -- (la X del consejo de instalar Auctionator en Inversiones: ya no hay consejo, sin
    -- Auctionator escanea el addon)
    ES.db.investNoAuctionatorTip = nil
    -- (opción del aviso de la AH neutral: ya no es una opción, sale una vez por sesión)
    ES.db.noNeutralAHNotice = nil
    -- (opciones de Inversiones de versiones de desarrollo: la cartera es siempre de la
    -- cuenta, y el precio se elige con investPriceMode)
    ES.db.investPerChar, ES.db.investPriceTotal = nil, nil
    ES.ApplyLocalization()
    ES:LocalizeRecipeNames()
    -- Farmeo con una sesión en marcha o el panel abierto: el módulo se carga ya, antes de
    -- PLAYER_LOGIN (retoma la sesión como siempre). Si no, espera a que lo abras
    if ES.farmOn and FarmNeededAtLogin(ES.db) then ES.LoadFarm() end
  elseif event == "PLAYER_LOGOUT" then
    SaveCharacterData()
  elseif event == "PLAYER_LOGIN" then
    CheckCharacterData()
    ES:DropOtherFactionRecipes()
    CreateMinimapButton()
    ES.repStamp = ES:RepStamp()
  elseif event == "UPDATE_FACTION" then
    -- Al subir de nivel con una facción, las recetas que pedía pasan a estar disponibles
    local stamp = ES:RepStamp()
    if ES.repStamp and stamp ~= ES.repStamp then
      ES.repStamp = stamp
      if ES.ClearHomeCache then ES:ClearHomeCache() end
      if ES.RenderHome then ES:RenderHome() end
      if ES.RefreshProfessionPages then ES:RefreshProfessionPages() end
      if ES.RefreshPatternPages then ES:RefreshPatternPages() end
    end
    ES.repStamp = stamp
  elseif event == "AUCTION_HOUSE_SHOW" then
    -- (con el modo de Auctionator: en resumen, su botón no actualiza el addon)
    ES:ScanLog("AUCTION_HOUSE_SHOW" .. (ES.Scanner.AuctionatorSummaryMode() and ", Auctionator en modo resumen" or ""))
    ES.ahSession = (ES.ahSession or 0) + 1
    ES.ahShownAt = time() -- (el escaneo automático de Auctionator salta al abrir: Scanner)
    -- La neutral: como si no hubiera AH abierta (sin botones ni ventanas del addon)
    if DetectAuctionHouse() then
      ES:ScanLog("AH neutral: sin soporte")
      if ES.HideAuctionHouseUI then ES:HideAuctionHouseUI() end
      ES:RefreshScanButtons()
      return
    end
    ES.ahOpen = true
    ES:RefreshScanButtons() -- lo primero: si algo de abajo falla, el botón ya está activo
    -- Antes que los addons que escanean solos al abrir (ForeverForge, a los 3 s)
    pcall(ES.Scanner.InstallHooks, ES.Scanner)
    ES:OnAuctionHouseShow()
    ES:RefreshAllViews()
  elseif event == "AUCTION_HOUSE_CLOSED" then
    -- Puede llegar con la ventana aún abierta (p. ej. tras un escaneo completo):
    -- solo cuenta como cerrada si la ventana de la AH ya no se ve
    ES:ScanLog("AUCTION_HOUSE_CLOSED, ventana visible: " .. tostring(AHFrameShown()))
    local session = ES.ahSession
    C_Timer.After(0.2, function()
      if session ~= ES.ahSession or AHFrameShown() then return end -- ya se reabrió, o sigue abierta
      ES.ahOpen = false
      ES.neutralAH = nil
      -- El servidor ya contó la petición: hay que esperar sus 15 min igualmente
      ES.Scanner:Abort(L["Has cerrado la Casa de Subastas; escaneo cancelado. Déjala abierta hasta que termine."], true)
      ES:RefreshScanButtons()
    end)
  end
end)

---------------------------------------------------------------------------
-- Comandos
---------------------------------------------------------------------------
SLASH_CRAFTERSJOURNAL1 = "/craftersjournal"
SLASH_CRAFTERSJOURNAL2 = "/cj"
SLASH_CRAFTERSJOURNAL3 = "/es" -- el de antes (cuando se llamaba EasySkills)
SlashCmdList.CRAFTERSJOURNAL = function(msg)
  msg = strtrim(msg or ""):lower()
  -- Comandos del desarrollador (DevTools.lua: solo en su copia, no se publica)
  if ES.DevCommand and ES.DevCommand(msg) then return end
  if msg == "scan" then
    ES:ShowMainFrame()
    ES.Scanner:Start("/cj scan")
  elseif msg == "cancel" then
    if ES.Scanner:IsBusy() then
      ES.Scanner:Abort(L["Escaneo cancelado."])
    else
      ES:Print(L["No hay ningún escaneo en curso."])
    end
  elseif msg == "opciones" or msg == "options" or msg == "config" then
    ES:OpenOptions()
  elseif (msg == "farm" or msg == "farmeo") and ES.LoadFarm() then
    -- El panel de la sesión de farmeo (FarmUI.lua), desplegado aunque lo dejaras plegado; si ya
    -- está a la vista, lo cierra
    ES.FarmUI.CommandPanel()
  elseif msg == "help" or msg == "ayuda" or msg == "?" then
    -- Los comandos (farm-panel-essentials, Bruno 12-18)
    ES:Print(L["Comandos:"])
    print("  /cj — " .. L["abre o cierra la ventana del addon"])
    if ES.FarmAvailable() then print("  /cj farm — " .. L["abre el panel de la sesión de farmeo"]) end
    print("  /cj scan — " .. L["escanea la Casa de Subastas (con ella abierta)"])
    print("  /cj cancel — " .. L["cancela el escaneo en curso"])
    print("  /cj opciones — " .. L["abre las opciones"])
    print("  /cj minimap — " .. L["enseña u oculta el botón del minimapa"])
  elseif msg == "mini" and ES.Assistant then
    -- El asistente de la ruta empezada (Assistant.lua). Aún solo en la copia de
    -- desarrollo: no se publica (#@do-not-package@ en el .toc)
    ES.Assistant.Toggle()
  elseif msg == "minimap" then
    ES:SetMinimapShown(ES.db.minimap.hide and true or false)
  elseif msg == "errores grabar" or msg == "errors record" then
    -- Graba los errores de Lua del addon hasta la próxima recarga (ver arriba)
    if ES.RecordLuaErrors() then
      ES:Print(L["Grabando los errores de Lua del addon hasta la próxima recarga (/reload). Repite lo que fallaba y mira /cj errores."])
    end
  elseif msg == "errores" or msg == "errors" or msg == "errores borrar" or msg == "errors clear" then
    -- Lo apuntado por ES:RecordError (ver arriba)
    if msg:find(" ") then
      ES.db.errorLog = nil
      ES:Print(L["Registro de errores vaciado."])
      return
    end
    local log = ES.db.errorLog or {}
    if #log == 0 then
      ES:Print(L["Ningún error registrado."])
    else
      ES:Print(string.format(L["%d errores distintos registrados (el más reciente al final):"], #log))
      for _, e in ipairs(log) do
        print(string.format("|cffff6060[%s]|r x%d %s %s%s", e.kind, e.count, date and date("%d/%m %H:%M", e.last) or "",
          e.msg, ""))
      end
      ES:Print(L["Detalle completo en CraftersJournalDB.errorLog (SavedVariables, tras /reload). /cj errores borrar para vaciarlo."])
    end
    if ES.RecordingLuaErrors() then
      ES:Print(L["Grabando los errores de Lua del addon hasta la próxima recarga (/reload)."])
    else
      ES:Print(L["Los errores de Lua del addon solo se graban con /cj errores grabar (hasta la próxima recarga)."])
    end
  else
    ES:ToggleMainFrame()
  end
end
