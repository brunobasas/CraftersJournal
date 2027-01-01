local _, ES = ...
local L = ES.L

-- Ir al instructor o al vendedor más cercano:
--   · Qué instructor enseña qué profesión y hasta qué nivel viene en los datos
--     (ES.Data.<Profesión>.trainers, de QuestieDB); quién vende un objeto y dónde
--     está cada PNJ, en Data/Sources.lua (de QuestieDB), o de QuestieDB en el juego.
--   · El más cercano: por distancia en línea recta en tu continente; con Shortest
--     Path Forever, entre los más cercanos, por tiempo de viaje.
--   · El camino: la ruta de Shortest Path Forever si está, si no la flecha de
--     TomTom, si no el punto de ruta del mapa del juego en seguimiento (sale en
--     el minimapa y en la lista de seguimiento).

local WP = {}
ES.Waypoints = WP

local CONTRACT = 2 -- versión del contrato de LibQuestieDB para la que está escrito
-- Imprescindible: vendedores y PNJ. Opcional: misiones (si esta QuestieDB no
-- las trae, instructores y vendedores siguen funcionando)
local FIELDS = {
  Item = { "vendors" },
  Npc = { "name", "spawns", "zoneID", "friendlyToFaction" },
}
local QUEST_FIELDS = {
  Item = { "vendors", "questRewards" },
  Quest = { "name", "startedBy", "requiredLevel", "requiredRaces" },
}
local hasQuests = false
-- Razas (máscara de requiredRaces): Humano, Enano, Elfo de la noche, Gnomo | Orco, No-muerto, Tauren, Trol
local ALLIANCE_RACES, HORDE_RACES = 77, 178
local SIDES = { A = "A", H = "H", AH = "" }
local FACTION_CODES = { Alliance = "A", Horde = "H" }
-- Capitales por área: un PNJ "amistoso con ambos" dentro de una solo atiende a ese bando
local CAPITALS = { [1519] = "A", [1537] = "A", [1657] = "A", [1637] = "H", [1497] = "H", [1638] = "H" }
local MAX_ESTIMATES = 6 -- cuántos de los más cercanos se miden por tiempo de viaje

-- Libros de rango Experto de las secundarias (se compran a un vendedor)
WP.RANK_BOOKS = { Cooking = { [225] = 16072 }, FirstAid = { [225] = 16084 } }

local lib, zones, npcs, items = nil, nil, {}, {}

-- Tablas de zonas de QuestieDB (las guarda como código Lua de una tabla)
local function Table(source)
  local chunk = type(source) == "string" and loadstring(source)
  if not chunk then return nil end
  setfenv(chunk, {})
  local ok, value = pcall(chunk)
  return ok and type(value) == "table" and value or nil
end

-- QuestieDB tal como se lee aquí; nil si no está o no es la versión esperada
local function Load()
  if lib then return lib end
  local db = LibQuestieDB
  if type(db) ~= "table" or type(db.RequireContract) ~= "function" then return nil end
  local called, fits = pcall(db.RequireContract, CONTRACT)
  if not (called and fits) then return nil end
  local function Has(fieldSets)
    for name, fields in pairs(fieldSets) do
      local meta = type(db.Meta) == "table" and db.Meta[name .. "Meta"]
      local keys, reader = meta and meta[name:lower() .. "Keys"], db[name]
      if type(keys) ~= "table" or type(reader) ~= "table" or type(reader.GetAll) ~= "function" then return false end
      for _, field in ipairs(fields) do
        if not keys[field] then return false end
      end
    end
    return true
  end
  if not Has(FIELDS) then return nil end
  hasQuests = Has(QUEST_FIELDS)
  local zoneDB = type(db.Support) == "table" and type(db.Support.Get) == "function" and db.Support.Get("ZoneDB")
  local private = type(zoneDB) == "table" and zoneDB.private
  if type(private) ~= "table" then return nil end
  local area, parent = Table(private.areaIdToUiMapId), Table(private.subZoneToParentZone)
  if not (area and parent) then return nil end
  zones = {
    area = area, parent = parent,
    areaOverride = Table(private.areaIdToUiMapIdOverride) or {},
    parentOverride = Table(private.subZoneToParentZoneOverride) or {},
  }
  lib = db
  return lib
end

-- Vacía lo leído (para pruebas, o si cambian los datos)
function WP.ResetCache()
  npcs, items = {}, {}
  if WP.ResetPlaces then WP.ResetPlaces() end
end
ES.MemPart("PNJ y objetos leídos de Questie", function() return { npcs, items } end)

-- ¿Se sabe dónde está cada PNJ? Con los datos propios (Data/Sources.lua,
-- generados desde QuestieDB) siempre; si faltaran, con QuestieDB en el juego.
function WP.Available()
  return ES.Data.NPCs ~= nil or Load() ~= nil
end

local function Map(area)
  local map = zones.areaOverride[area] or zones.area[area]
  local parent = not map and (zones.parentOverride[area] or zones.parent[area])
  map = map or (parent and (zones.areaOverride[parent] or zones.area[parent]))
  return type(map) == "number" and map or nil
end

-- Un punto al que apuntar: en la zona habitual del PNJ, el aparecimiento más
-- cercano al centro de los suyos (QuestieDB da 0-100 en el mapa de la zona)
local function Spawn(spawns, home)
  if type(spawns) ~= "table" then return nil end
  local area = type(spawns[home]) == "table" and home or nil
  if not area then
    for candidate in pairs(spawns) do
      if type(candidate) == "number" and (not area or candidate < area) then area = candidate end
    end
  end
  local spots, sumX, sumY = {}, 0, 0
  for _, xy in ipairs(area and type(spawns[area]) == "table" and spawns[area] or {}) do
    local x, y = tonumber(xy[1]), tonumber(xy[2])
    if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
      spots[#spots + 1] = { x, y }
      sumX, sumY = sumX + x, sumY + y
    end
  end
  local best, bestDistance
  for _, spot in ipairs(spots) do
    local d = (spot[1] - sumX / #spots) ^ 2 + (spot[2] - sumY / #spots) ^ 2
    if not bestDistance or d < bestDistance then best, bestDistance = spot, d end
  end
  if not best then return area end
  return area, best[1] / 100, best[2] / 100
end

-- PNJ de temporada: solo están en el juego durante su fiesta. Fuera de ella no cuentan
-- para nada (como los del otro bando). Discord (JoyToxin, dic 2026): la ruta mandaba
-- una y otra vez a Khole Jinglepocket (Smokywood Pastures, Stormwind) a por Recipe:
-- Gingerbread Cookie antes de que empezara el Festival de Invierno
WP.SEASONS = {
  -- Feast of Winter Veil: del 15 de diciembre al 2 de enero (hora del reino)
  winterveil = function(month, day) return (month == 12 and day >= 15) or (month == 1 and day <= 2) end,
}
WP.SEASONAL_NPCS = {
  -- Smokywood Pastures: Recipe: Gingerbread Cookie y Egg Nog, Holiday Spices y Spirits
  [13420] = "winterveil", -- Penney Copperpinch (Orgrimmar)
  [13429] = "winterveil", -- Nardstrum Copperpinch (Undercity)
  [13432] = "winterveil", -- Seersa Copperpinch (Thunder Bluff)
  [13433] = "winterveil", -- Wulmort Jinglepocket (Ironforge)
  [13435] = "winterveil", -- Khole Jinglepocket (Stormwind)
  [216902] = "winterveil", -- Wulmort Jinglepocket (Ironforge, el de Forever)
}

-- ¿Es la temporada de esta fiesta? Con la fecha del reino (C_DateAndTime); sin ella,
-- la del reloj del servidor
function WP.InSeason(season)
  local test = WP.SEASONS[season]
  if not test then return true end
  local month, day
  local now = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
  if type(now) == "table" and now.month and now.monthDay then
    month, day = now.month, now.monthDay
  elseif date then
    local t = date("*t", GetServerTime and GetServerTime() or time())
    month, day = t.month, t.day
  end
  return month and test(month, day) and true or false
end

-- Lo que entra en la clave de las cachés que dependen de qué PNJ están: cambia al
-- empezar o acabar una fiesta
function WP.SeasonStamp()
  local out = ""
  for _, season in ipairs({ "winterveil" }) do out = out .. (WP.InSeason(season) and "1" or "0") end
  return out
end

-- Nombre, bando y sitio de un PNJ (mapa y coordenadas 0-1), o nil
function WP.NPC(npcID)
  if npcs[npcID] ~= nil then return npcs[npcID] or nil end
  local npc = false
  local baked = ES.Data.NPCs and ES.Data.NPCs[npcID]
  if baked then
    npc = { name = baked[1], side = baked[2], season = WP.SEASONAL_NPCS[npcID] }
    if baked[3] and baked[3] ~= 0 then
      npc.map, npc.x, npc.y = baked[3], baked[4], baked[5]
    end
    -- mazmorra: el nombre de la zona; con mapa, ese sitio es su entrada (un instructor:
    -- Annora, en Uldaman)
    npc.area = baked[6]
    npcs[npcID] = npc
    return npc
  end
  local values = Load() and lib.Npc.GetAll(npcID, FIELDS.Npc)
  if values and type(values[1]) == "string" then
    local area, x, y = Spawn(values[2], values[3])
    local side = SIDES[values[4]]
    if side == "" and area then
      side = CAPITALS[area] or CAPITALS[zones.parentOverride[area] or zones.parent[area]] or ""
    end
    npc = { name = values[1], side = side, season = WP.SEASONAL_NPCS[npcID] }
    local map = area and x and Map(area)
    if map then npc.map, npc.x, npc.y = map, x, y else npc.area = area end
  end
  npcs[npcID] = npc
  return npc or nil
end

local function IDs(list)
  local out = {}
  for _, id in ipairs(type(list) == "table" and list or {}) do
    if type(id) == "number" then out[#out + 1] = id end
  end
  return out
end

-- Quién vende un objeto y qué misiones lo dan de recompensa
local function Item(itemID)
  if items[itemID] == nil then
    local baked = ES.Data.ItemSources and ES.Data.ItemSources[itemID]
    -- Materiales de profesión: quién los vende en Forever (Data/MatVendors.lua) manda
    -- sobre QuestieDB, que da los de Classic (Discord: mandaba a Edna Mullby a por Rune
    -- Thread, y en Forever no lo vende)
    local mat = ES.Data.MatVendors and ES.Data.MatVendors[itemID]
    if mat then
      items[itemID] = { vendors = mat, quests = baked and baked.q or {} }
    elseif baked then
      items[itemID] = { vendors = baked.v or {}, quests = baked.q or {} }
    elseif ES.Data.ItemSources and not Load() then
      items[itemID] = { vendors = {}, quests = {} } -- los datos propios no le conocen fuente
    else
      local values = Load() and lib.Item.GetAll(itemID, hasQuests and QUEST_FIELDS.Item or FIELDS.Item)
      items[itemID] = { vendors = IDs(values and values[1]), quests = IDs(hasQuests and values and values[2]) }
    end
  end
  return items[itemID]
end

-- Quién vende un objeto: solo los datos del addon (Data/MatVendors.lua, QuestieDB),
-- iguales para todos. No se aprende de los vendedores que abres: cada jugador tendría
-- resultados distintos según los que hubiera abierto
function WP.Vendors(itemID)
  return Item(itemID).vendors
end

-- Botín: { npcs = { criaturas }, world = nº si es botín del mundo, levels = { mín, máx }
-- de esas criaturas, objects = nº de cofres } o nil
function WP.Drops(itemID)
  local baked = ES.Data.ItemSources and ES.Data.ItemSources[itemID]
  if not baked or not (baked.d or baked.w or baked.o) then return nil end
  return { npcs = baked.d or {}, world = baked.w, levels = baked.wl, objects = baked.o }
end

-- Nivel de una criatura que suelta pergaminos: "12" o "12-14" (nil si no se sabe)
function WP.NPCLevel(npcID)
  local lv = ES.Data.NPCLevels and ES.Data.NPCLevels[npcID]
  if not lv then return nil end
  return lv[1] == lv[2] and tostring(lv[1]) or (lv[1] .. "-" .. lv[2])
end

-- Solo la zona de un PNJ (sin coordenadas)
function WP.ZoneName(npc)
  local info = npc.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(npc.map)
  if info then return info.name end
  return npc.area and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(npc.area) or L["lugar desconocido"]
end

local quests = {}
ES.MemPart("misiones leídas de Questie", function() return quests end)

-- Una misión: nombre, quién la da, nivel mínimo y bando ("" los dos)
function WP.Quest(questID)
  if quests[questID] ~= nil then return quests[questID] or nil end
  local q = false
  local baked = ES.Data.Quests and ES.Data.Quests[questID]
  if baked then
    -- (asks: el texto de lo que pide entregar; chain: misiones antes en su cadena; pre:
    -- cuáles, para ponerles precio a lo que piden: Planner.QuestCost)
    q = { id = questID, name = baked[1], side = baked[2], level = baked[3] or 0, starters = baked[4] or {},
      asks = baked[5], chain = baked[6] or 0, pre = baked[8] }
    quests[questID] = q
    return q
  end
  local values = Load() and hasQuests and lib.Quest.GetAll(questID, QUEST_FIELDS.Quest)
  if values and type(values[1]) == "string" then
    local races = tonumber(values[4]) or 0
    local alliance, horde = bit.band(races, ALLIANCE_RACES) ~= 0, bit.band(races, HORDE_RACES) ~= 0
    local starters = type(values[2]) == "table" and IDs(values[2][1]) or {}
    q = { id = questID, name = values[1], starters = starters, level = tonumber(values[3]) or 0,
      side = alliance == horde and "" or (alliance and "A" or "H") }
  end
  quests[questID] = q
  return q or nil
end

-- Misiones de tu bando que dan este objeto
function WP.QuestsFor(itemID)
  local list = {}
  local mine = FACTION_CODES[UnitFactionGroup("player")]
  for _, questID in ipairs(Item(itemID).quests) do
    local q = WP.Quest(questID)
    if q and (q.side == "" or q.side == mine) then list[#list + 1] = q end
  end
  return list
end

-- Instructores de una profesión que enseñan el rango de `level`: el rango hasta
-- 150 para subir el tope a 150 o para recetas de 76 a 150, etc. En Forever cada
-- rango tiene sus instructores (Georgio Bolero solo enseña Experto); en los datos,
-- { PNJ, máscara }: 1 aprendiz, 2 oficial, 4 experto, 8 artesano.
function WP.RankBit(level)
  if level <= 75 then return 1 elseif level <= 150 then return 2 elseif level <= 225 then return 4 end
  return 8
end

function WP.Trainers(profKey, level)
  local list = {}
  local data = ES.Data[profKey]
  local bit = WP.RankBit(level)
  for _, row in ipairs(data and data.trainers or {}) do
    if math.floor(row[2] / bit) % 2 == 1 then list[#list + 1] = row[1] end
  end
  return list
end

-- De tu bando (o neutral) y en el juego ahora (los de temporada, solo en su fiesta)
local function Usable(npc)
  local side = npc and npc.side
  if npc and npc.season and not WP.InSeason(npc.season) then return false end
  return side == "" or (side ~= nil and side == FACTION_CODES[UnitFactionGroup("player")])
end

-- Distancias en yardas, en línea recta. Cruzar al otro continente (barco o zepelín y su
-- espera) cuenta CROSS_YARDS fijas más lo que hay desde donde llegas a ese continente
-- (ARRIVALS). Un "sitio" son PNJ a menos de PLACE_YARDS (la AH, el vendedor y el buzón
-- de una capital); un instructor está "lejos" sin un subastador de tu bando a menos de
-- FAR_YARDS. Ver openspec fewer-route-trips (D1, D6)
WP.PLACE_YARDS = 300
WP.CROSS_YARDS = 5000
WP.FAR_YARDS = 500
-- Donde te deja un barco o un zepelín de tu bando en cada continente (0 Reinos del Este,
-- 1 Kalimdor): { { mapa, x, y }, ... }; cuenta el más cercano al destino. Alianza:
-- Menethil, Auberdine y Theramore; Horda: las torres de zepelines de Tirisfal, Grom'gol
-- y Orgrimmar (Durotar). Los dos: el barco de Booty Bay a Ratchet
local BOOTY_BAY, RATCHET = { 1434, 0.257, 0.73 }, { 1413, 0.636, 0.389 }
local ARRIVALS = {
  Alliance = {
    [0] = { { 1437, 0.05, 0.63 }, BOOTY_BAY },
    [1] = { { 1439, 0.32, 0.44 }, { 1445, 0.71, 0.56 }, RATCHET },
  },
  Horde = {
    [0] = { { 1420, 0.61, 0.59 }, { 1434, 0.315, 0.29 }, BOOTY_BAY },
    [1] = { { 1411, 0.51, 0.13 }, RATCHET },
  },
}

local function CanMeasure()
  return C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D and true or false
end

-- Posición en el mundo de un sitio de un mapa { instancia, x, y }, o false
local function MapWorld(map, x, y)
  if not (map and x and y and CanMeasure()) then return false end
  local ok, instance, position = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if not (ok and instance and position) then return false end
  return { instance, position:GetXY() }
end

-- De unos sitios { mapa, x, y }, el número del más cercano a un PNJ; 1 si no se sabe
function WP.NearestSpot(npc, spots)
  local w = npc and MapWorld(npc.map, npc.x, npc.y)
  local best, bestD = 1, math.huge
  for i, s in ipairs(w and spots or {}) do
    local p = MapWorld(s[1], s[2], s[3])
    local d = p and p[1] == w[1] and (p[2] - w[2]) ^ 2 + (p[3] - w[3]) ^ 2
    if d and d < bestD then best, bestD = i, d end
  end
  return best
end

-- Posición en el mundo de un PNJ { instancia, x, y } (o false), guardada en el PNJ
local function WorldPos(npc)
  if not npc.map or not CanMeasure() then return false end
  if npc.world == nil then npc.world = MapWorld(npc.map, npc.x, npc.y) end
  return npc.world
end

local arrivals, farCache = {}, {} -- (ver Arrival y WP.IsFar)
function WP.ResetPlaces() arrivals, farCache = {}, {} end
-- Donde llegas a un continente: { posición en el mundo, ... } ([bando][instancia])
local function Arrivals(instance)
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local spots = faction and ARRIVALS[faction] and ARRIVALS[faction][instance]
  if not spots then return nil end
  arrivals[faction] = arrivals[faction] or {}
  if arrivals[faction][instance] == nil then
    local list = {}
    for _, s in ipairs(spots) do list[#list + 1] = MapWorld(s[1], s[2], s[3]) or nil end
    arrivals[faction][instance] = list
  end
  return arrivals[faction][instance]
end

-- Yardas entre dos posiciones del mundo { instancia, x, y }; math.huge sin posición
function WP.Yards(a, b)
  if not (a and b) then return math.huge end
  if a[1] == b[1] then return math.sqrt((a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end
  local best = 0
  for i, arr in ipairs(Arrivals(b[1]) or {}) do
    local d = math.sqrt((arr[2] - b[2]) ^ 2 + (arr[3] - b[3]) ^ 2)
    if i == 1 or d < best then best = d end
  end
  return WP.CROSS_YARDS + best
end

-- Dónde está un PNJ en el mundo (por su id), o nil
function WP.WorldOf(npcID)
  local npc = npcID and WP.NPC(npcID)
  return npc and WorldPos(npc) or nil
end

-- Yardas entre dos PNJ por su id (math.huge si no se sabe dónde está alguno)
function WP.Between(a, b)
  return WP.Yards(WP.WorldOf(a), WP.WorldOf(b))
end

-- Dónde estás tú { instancia, x, y }, o nil
function WP.PlayerWorld()
  if not UnitPosition then return nil end
  local px, py, _, instance = UnitPosition("player")
  if not (px and instance) then return nil end
  return { instance, px, py }
end

-- ¿Están dos PNJ en el mismo sitio (a menos de PLACE_YARDS)?
function WP.SamePlace(a, b)
  return WP.Between(a, b) <= WP.PLACE_YARDS
end

-- ¿Queda lejos este PNJ (ningún subastador de tu bando a menos de FAR_YARDS)? nil si no
-- se sabe dónde está
function WP.IsFar(npcID)
  local w = WP.WorldOf(npcID)
  if not w then return nil end
  local faction = UnitFactionGroup and UnitFactionGroup("player") or "?"
  local key = faction .. ":" .. npcID
  if farCache[key] ~= nil then return farCache[key] end
  local far = true
  for _, id in ipairs(ES.Data.Auctioneers or {}) do
    local npc = WP.NPC(id)
    local a = npc and Usable(npc) and WorldPos(npc)
    if a and a[1] == w[1] and WP.Yards(a, w) <= WP.FAR_YARDS then far = false break end
  end
  farCache[key] = far
  return far
end

-- Distancia al cuadrado de ti a un PNJ; en otro continente, la de cruzar (WP.Yards);
-- infinita sin posición
local function Distance(npc)
  if not UnitPosition then return math.huge end
  local w = WorldPos(npc)
  local me = WP.PlayerWorld()
  if not (w and me) then return math.huge end
  local d = WP.Yards(me, w)
  return d * d
end

-- Distancia (al cuadrado, en yardas) de ti a un PNJ por su id; math.huge si no se sabe
-- (otro continente, sin posición). Para elegir entre dos recados el más cercano
function WP.DistanceTo(npcID)
  local npc = npcID and WP.NPC(npcID)
  if not npc then return math.huge end
  local ok, d = pcall(Distance, npc)
  return ok and d or math.huge
end

-- El de `npcIDs` más cercano a otro PNJ (`refID`), no a ti: el vendedor de al lado del
-- instructor al que vas a ir igualmente. Sin posición del de referencia, el más
-- cercano a ti (WP.Nearest)
function WP.NearestTo(npcIDs, refID)
  local ref = refID and WP.NPC(refID)
  local r = ref and WorldPos(ref)
  if not r then return WP.Nearest(npcIDs) end
  local best, bestD
  for _, id in ipairs(npcIDs or {}) do
    local npc = WP.NPC(id)
    local w = npc and Usable(npc) and WorldPos(npc)
    if w and w[1] == r[1] then
      local d = (w[2] - r[2]) ^ 2 + (w[3] - r[3]) ^ 2
      if not bestD or d < bestD then best, bestD = id, d end
    end
  end
  return best or WP.Nearest(npcIDs)
end

-- Vendedores que, al abrirlos, no tenían un material (stock, datos que no cuadran):
-- [npcID][itemID] = true, solo esta sesión (VendorUI.lua, BuyExact). No se vuelve a
-- mandar ahí a por eso
WP.vendorLacks = {}
function WP.MarkVendorLacks(npcID, itemID)
  if not (npcID and itemID) then return end
  WP.vendorLacks[npcID] = WP.vendorLacks[npcID] or {}
  WP.vendorLacks[npcID][itemID] = true
end

local NEAR_YARDS = 100 -- "al lado del instructor": como mucho esto (si no, el más cercano a ti)
WP.NEAR_YARDS = NEAR_YARDS

-- Vendedores de tu bando que venden un objeto según los datos del addon (WP.Vendors),
-- sin los que no lo tenían al abrirlos. Los del otro bando no cuentan: uno de la
-- Alianza que vendía más de la fila ganaba y la fila de la Horda se quedaba sin destino
local function SellersOf(itemID)
  local out = {}
  for _, v in ipairs(WP.Vendors(itemID) or {}) do
    if not (WP.vendorLacks[v] and WP.vendorLacks[v][itemID]) then
      local npc = WP.NPC(v)
      if npc and Usable(npc) then out[#out + 1] = v end
    end
  end
  return out
end

-- ¿Lo vende alguien junto a la AH que tienes más cerca (a menos de PLACE_YARDS)? El
-- Rune Thread no se vende junto a la AH de Everlook: hay que ir a Darnall, en Moonglade.
-- true si no se sabe (sin posición, sin AH de tu bando o sin vendedores de tu bando)
function WP.SoldNearMyAH(itemID)
  local sellers = SellersOf(itemID)
  if not sellers[1] then return true end
  local ah = WP.Nearest(WP.Usable(ES.Data.Auctioneers or {}))
  if not (ah and WP.WorldOf(ah)) then return true end
  for _, v in ipairs(sellers) do
    if WP.Between(v, ah) <= WP.PLACE_YARDS then return true end
  end
  return false
end

-- Reparte los materiales de una compra al vendedor en grupos que vende entero un mismo
-- vendedor de tu bando: { { itemID, ... }, ... }. Discord: la fila de Mild Spices y
-- Bottle of Dalaran Noir llevaba a Barkeep Morag, que solo vende el Bottle. Solo con
-- los datos (no con dónde estás): las filas no cambian al moverte. Voraz: el que vende
-- más de lo que queda (empate: el que vende el itemID más bajo; luego, npcID más bajo).
-- Lo que no vende nadie de tu bando, en un último grupo (sin destino)
function WP.VendorGroups(itemIDs)
  local rest, none, sellers, pos = {}, {}, {}, {}
  for _, id in ipairs(itemIDs or {}) do
    if not pos[id] then
      pos[id] = #rest + #none + 1
      local set = {}
      for _, v in ipairs(SellersOf(id)) do set[v] = true end
      sellers[id] = set
      if next(set) then rest[#rest + 1] = id else none[#none + 1] = id end
    end
  end
  local groups = {}
  while #rest > 0 do
    local count, low = {}, {}
    for _, id in ipairs(rest) do
      for v in pairs(sellers[id]) do
        count[v] = (count[v] or 0) + 1
        if not low[v] or id < low[v] then low[v] = id end
      end
    end
    local best
    for v, n in pairs(count) do
      if not best or n > count[best] or (n == count[best] and (low[v] < low[best]
          or (low[v] == low[best] and v < best))) then
        best = v
      end
    end
    local group, left = {}, {}
    for _, id in ipairs(rest) do
      if sellers[id][best] then group[#group + 1] = id else left[#left + 1] = id end
    end
    groups[#groups + 1] = group
    rest = left
  end
  -- (en el orden en que llegaron: el de su primer material)
  table.sort(groups, function(a, b) return pos[a[1]] < pos[b[1]] end)
  if none[1] then groups[#groups + 1] = none end
  return groups
end

-- El vendedor para una fila de compra con varios materiales: el de tu bando que vende
-- más de ellos (los datos del addon: WP.Vendors; sin los que no los tenían al abrirlos;
-- con una fila de WP.VendorGroups, uno que los vende todos) y, de esos, el más cercano
-- a `refID` (el instructor al que vas igualmente) si está a menos de NEAR_YARDS de él;
-- si no, el más cercano a ti. Con `anyDistance`, el más cercano a `refID` aunque esté
-- más lejos (el de la ciudad más cercano a la AH: un recado de ese sitio)
function WP.VendorFor(itemIDs, refID, anyDistance)
  local cover, all = {}, {}
  for _, itemID in ipairs(itemIDs or {}) do
    for _, v in ipairs(SellersOf(itemID)) do
      if not cover[v] then cover[v] = 0 all[#all + 1] = v end
      cover[v] = cover[v] + 1
    end
  end
  local most = 0
  for _, v in ipairs(all) do most = math.max(most, cover[v]) end
  local best = {}
  for _, v in ipairs(all) do if cover[v] == most then best[#best + 1] = v end end
  if #best == 0 then return nil end
  local ref = refID and WP.NPC(refID)
  local r = ref and WorldPos(ref)
  if r then
    local near, nearD
    for _, id in ipairs(best) do
      local npc = WP.NPC(id)
      local w = npc and Usable(npc) and WorldPos(npc)
      if w and w[1] == r[1] then
        local d = (w[2] - r[2]) ^ 2 + (w[3] - r[3]) ^ 2
        if (anyDistance or d <= NEAR_YARDS * NEAR_YARDS) and (not nearD or d < nearD) then near, nearD = id, d end
      end
    end
    if near then return near end
  end
  return WP.Nearest(best)
end

local function ShortestPath()
  local api = ShortestPathForever and ShortestPathForever.API
  return api and type(api.version) == "number" and api.version >= 1 and api or nil
end

local function PlayerMapPosition()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  local position = map and C_Map.GetPlayerMapPosition(map, "player")
  if not position then return nil end
  local x, y = position:GetXY()
  return { map = map, x = x, y = y }
end

-- El más cercano de tu bando entre estos PNJ, o nil. En el otro continente cuenta
-- cruzar y lo que hay desde donde llegas (WP.Yards): antes, con todos allí no se elegía
-- ninguno y la fila "Entrenar Artesano" de la Alianza se quedaba sin destino. Sin
-- saber dónde estás, con varios no se elige ninguno (el orden de los datos no dice cuál).
-- (`anySide`: también los que no son de tu bando; ver WP.QuestStarter)
function WP.Nearest(npcIDs, anySide)
  local candidates = {}
  for index, npcID in ipairs(npcIDs or {}) do
    local npc = WP.NPC(npcID)
    if npc and (anySide or Usable(npc)) then
      candidates[#candidates + 1] = { npcID = npcID, npc = npc, distance = Distance(npc), index = index }
    end
  end
  table.sort(candidates, function(a, b)
    if a.distance ~= b.distance then return a.distance < b.distance end
    return a.index < b.index
  end)
  local first = candidates[1]
  local best = first and (first.distance < math.huge or #candidates == 1) and first or nil
  -- Con Shortest Path Forever, entre los más cercanos gana el de menos tiempo de viaje
  local api = first and not (InCombatLockdown and InCombatLockdown()) and ShortestPath()
  local from = api and type(api.Estimate) == "function" and PlayerMapPosition()
  if from then
    local bestSeconds
    for i = 1, math.min(#candidates, MAX_ESTIMATES) do
      local npc = candidates[i].npc
      local seconds = npc.map and api.Estimate(from.map, from.x, from.y, npc.map, npc.x, npc.y)
      if seconds and (not bestSeconds or seconds < bestSeconds) then best, bestSeconds = candidates[i], seconds end
    end
  end
  return best and best.npcID
end

-- Dónde llevar a por el botín de unos mobs (una receta de drop): el más cercano de
-- cualquier bando, porque los mobs son hostiles ("X" en los datos) y WP.Nearest solo
-- elegía de tu bando: «Show on map» decía «None of your faction known nearby» (Pattern:
-- Wizardweave Robe, Dark Caster). Sin distancias que comparar, el primero con sitio en el
-- mapa; si no, el primero que se conoce (WP.Mark dice en qué mazmorra está). Su sitio es
-- el aparecimiento más cercano al centro de los suyos (Spawn, Data/Sources.lua). Ver
-- openspec fix-drop-show-on-map
function WP.NearestMob(npcIDs)
  local best = WP.Nearest(npcIDs, true)
  if best then return best end
  local known
  for _, npcID in ipairs(npcIDs or {}) do
    local npc = WP.NPC(npcID)
    if npc and npc.map then return npcID end
    known = known or (npc and npcID)
  end
  return known or nil
end

-- PNJ de esta lista con los que tu bando puede tratar
-- Quién te da una misión (de tu bando: WP.QuestsFor). QuestieDB marca a algunos como de
-- ningún bando ("X": Taskmaster Fizzule, hostil hasta que lo saludas; Halea, centauro
-- de Desolace que la da con reputación): si no hay otro, el más cercano de ellos. Sin
-- esto el asistente no llevaba a ninguna parte (Thistle Tea de la Horde, Formula: Enchant
-- Bracer - Lesser Healing Power)
function WP.QuestStarter(q)
  local starters = q and q.starters or {}
  local npc = WP.Nearest(starters)
  if npc then return npc end
  local unfriendly = {}
  for _, npcID in ipairs(starters) do
    local n = WP.NPC(npcID)
    if n and n.side == "X" then unfriendly[#unfriendly + 1] = npcID end
  end
  return WP.Nearest(unfriendly, true)
end

function WP.Usable(npcIDs)
  local list = {}
  for _, npcID in ipairs(npcIDs or {}) do
    local npc = WP.NPC(npcID)
    if npc and Usable(npc) then list[#list + 1] = npcID end
  end
  return list
end

---------------------------------------------------------------------------
-- De dónde sale una receta de pergamino (prueba piloto: Cocina)
---------------------------------------------------------------------------
-- Profesiones en las que las recetas de pergamino se buscan por sus fuentes reales
-- (todas desde que las fuentes vienen en Data/Sources.lua)
WP.SOURCED_PROFESSIONS = {
  Alchemy = true, Blacksmithing = true, Cooking = true, Enchanting = true,
  Engineering = true, FirstAid = true, Leatherworking = true, Tailoring = true,
}

local sourceCache, sourceKey = {}, nil
ES.MemPart("dónde conseguir cada receta", function() return sourceCache end)

-- Fuentes de la receta para tu personaje y la mejor (la más barata):
--   quest  = misión de tu bando que la da (gratis)
--   vendor = la vende un PNJ de tu bando (su precio)
--   ah     = la más barata anunciada ahora en la AH
-- `prices` es la tabla de precios del escaneo (ctx.prices). Sin ninguna fuente, best = nil.
-- `buy` es la mejor sin contar el pergamino que llevas (best la cambia por "owned", ver
-- WithOwned): de dónde se compra. La Lista de compra pide los de la AH (Planner.AddRouteScrolls)
-- Con `noQuests` (icono de misión desactivado) las misiones no cuentan: se listan
-- en el tooltip como desactivadas y la receta solo se consigue comprándola.
-- Con `noLimited` (opción: no contar con vendedores de stock limitado) el vendedor
-- de una receta con stock limitado (Data/Sources.lua, lim) no cuenta: se lista como
-- desactivado y la receta se consigue por misión o en la AH, si se puede
-- Con `noVendors` (icono «Recetas de vendedor» desactivado) no cuenta ningún vendedor,
-- de stock limitado o no (Discord: la ruta de Sastrería mandaba a Feralas a por Pattern:
-- Azure Silk Cloak con todo desactivado). vendorsOff dice por qué: "all" o "limited"
-- Con `noAH` (icono «Recetas de la Casa de Subastas» desactivado) el pergamino anunciado
-- en la AH no cuenta (src.ahOff; src.ah sigue diciendo a cuánto está): Bruno no quería
-- pasos de comprar Pattern: Wizardweave Robe en la AH
function WP.RecipeSource(recipe, prices, noQuests, noLimited, noVendors, noAH)
  if not recipe.scroll then return nil end
  -- Se recalcula con otro escaneo, otro bando, el filtro de misiones o cuando Questie pasa a estar disponible
  local key = tostring(prices) .. (UnitFactionGroup("player") or "") .. tostring(WP.Available()) .. tostring(noQuests and true)
    .. tostring(noLimited and true) .. tostring(noVendors and true) .. tostring(noAH and true) .. (ES.repStamp or "")
    .. WP.SeasonStamp()
  if sourceKey ~= key then sourceCache, sourceKey = {}, key end
  local cached = sourceCache[recipe.scroll]
  if cached then return WP.WithOwned(cached, recipe.scroll) end
  local src = { options = {}, questsOff = noQuests and true or nil }
  if WP.Available() then
    src.quests = WP.QuestsFor(recipe.scroll)
    src.vendors = WP.Usable(WP.Vendors(recipe.scroll))
  else
    src.quests, src.vendors, src.noQuestie = {}, {}, true
  end
  local ah = prices and prices[recipe.scroll]
  if src.quests[1] and not noQuests then
    src.options[#src.options + 1] = { kind = "quest", cost = 0, quest = src.quests[1] }
  end
  local item = ES.Data.ItemSources and ES.Data.ItemSources[recipe.scroll]
  src.limited = item and item.lim and src.vendors[1] ~= nil or nil
  if src.vendors[1] and noVendors then
    src.vendorsOff = "all"
  elseif src.vendors[1] and src.limited and noLimited then
    src.vendorsOff = "limited"
  elseif src.vendors[1] then
    src.options[#src.options + 1] = { kind = "vendor", cost = recipe.scrollPrice or 0,
      unknownPrice = not recipe.scrollPrice }
  end
  if ah and ah.minUnit then
    src.ah = { price = ah.minUnit, listings = ah.listings or 1 }
    if noAH then
      src.ahOff = true
    else
      src.options[#src.options + 1] = { kind = "ah", cost = ah.minUnit }
    end
  end
  -- La más barata; a igual precio, misión antes que vendedor antes que AH
  for _, o in ipairs(src.options) do
    if not src.best or o.cost < src.best.cost then src.best = o end
  end
  -- Sin la reputación que pide no se puede aprender, venga de donde venga
  if recipe.rep and not ES:RepMet(recipe.rep) then
    src.repLocked = { faction = recipe.rep[1], need = recipe.rep[2], have = (ES:Standing(recipe.rep[1])) }
    src.best = nil
  end
  src.buy = src.best
  sourceCache[recipe.scroll] = src
  return WP.WithOwned(src, recipe.scroll)
end

-- "Pide Amistoso con Bastión Fauces de Madera (tienes Neutral)"
function WP.RepText(lock)
  return string.format(L["Pide %s con %s (tienes %s)"], ES.StandingName(lock.need), ES:FactionName(lock.faction),
    ES.StandingName(lock.have))
end

-- Si llevas el pergamino en bolsas o banco, esa es la mejor fuente (gratis).
-- No se guarda en caché: tus bolsas cambian.
function WP.WithOwned(src, scrollID)
  local have = ES:ItemCount(scrollID)
  if have <= 0 or src.repLocked then return src end
  local owned = { kind = "owned", cost = 0, count = have }
  local copy = {}
  for k, v in pairs(src) do copy[k] = v end
  copy.owned, copy.best = have, owned
  return copy
end

-- "Zona  45, 60" de un PNJ; en una mazmorra con su entrada, "Uldaman (entrada: Zona  45, 12)"
function WP.LocationText(npc)
  local info = npc.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(npc.map)
  local dungeon = npc.area and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(npc.area)
  if info and dungeon then
    return string.format(L["%s (entrada: %s  %.0f, %.0f)"], dungeon, info.name, npc.x * 100, npc.y * 100)
  end
  if info then return string.format("%s  %.0f, %.0f", info.name, npc.x * 100, npc.y * 100) end
  return npc.area and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(npc.area) or L["lugar desconocido"]
end

-- Lo que hay que saber de un PNJ para verlo, y que los datos no dicen: un texto corto
-- (para una línea) y uno largo (para el tooltip), o nil. Magnus Frostwake, el vendedor de
-- planos de Herrería de Caer Darrow, es un fantasma: sin el abalorio Spectral Essence
-- (13544) puesto no sale (un jugador, por correo)
local NOTES = {
  [11278] = function()
    local essence = ES.ItemName and ES:ItemName(13544) or "Spectral Essence"
    return string.format(L["fantasma: pide %s"], essence),
      string.format(L["Es un fantasma de Caer Darrow: solo lo ves con el abalorio %s puesto. Lo da la misión «Kirtonos the Herald» de Eva Sarkhoff, en Scholomance."], essence)
  end,
}

function WP.NPCNote(npcID)
  local note = npcID and NOTES[npcID]
  if note then return note() end
end

-- Un solo sistema para llevarte a un PNJ (la ventana y el asistente): el destino se
-- marca con lo mejor que haya, y eso lo pinta en el mapa grande y en el minimapa:
--   1. la ruta de Shortest Path Forever, 2. la flecha de TomTom, 3. el punto de ruta
--   del juego en seguimiento.
-- Un destino nuevo sustituye al anterior (no se acumulan puntos de TomTom). Devuelve
-- cómo se marcó ("shortestpath", "tomtom", "game") o nil si no se pudo.
-- `silent`: sin chat (el asistente, que lo hace solo a cada paso)
local tomtomUid -- el último punto que pusimos en TomTom (para quitarlo al cambiar)

function WP.Mark(npcID, silent)
  local npc = WP.NPC(npcID)
  if not npc then return nil end
  local function Say(msg) if not silent then ES:Print(msg) end end
  if not npc.map then
    if npc.area then -- en una mazmorra: se dice cuál
      Say(string.format(L["%s está en %s."], npc.name, WP.LocationText(npc)))
    else -- PNJ nuevo de Forever que las bases de datos aún no han situado
      Say(string.format(L["Aún no se sabe dónde está %s: es nuevo de Forever y las bases de datos no lo tienen situado."], npc.name))
    end
    return nil
  end
  local where = WP.LocationText(npc)
  local how
  local api = ShortestPath()
  if api and type(api.Navigate) == "function" then
    local ok, res = pcall(api.Navigate, "Crafter's Journal", npc.map, npc.x, npc.y, npc.name)
    if ok and res then how = "shortestpath" end
  end
  if not how and TomTom and TomTom.AddWaypoint then
    if tomtomUid and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid) end
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, npc.map, npc.x, npc.y, { title = npc.name, from = "Crafter's Journal" })
    if ok then tomtomUid, how = uid, "tomtom" end
  end
  if not how and C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(npc.map)
      and UiMapPoint and C_Map.SetUserWaypoint then
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(npc.map, npc.x, npc.y))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    how = "game"
  end
  if not how then
    Say(string.format(L["%s está en %s."], npc.name, where))
    return nil
  end
  Say(string.format(how == "shortestpath" and L["Ruta marcada hacia %s, %s."] or L["Punto de ruta marcado hacia %s, %s."], npc.name, where))
  WP.lastMark = how
  return how
end

-- Quita lo último que marcamos (el paso nuevo no tiene a dónde ir, o no se encontró su
-- PNJ): si no, seguía el camino al destino del paso anterior (Discord: el banner decía
-- "Recoge el correo" y el camino seguía al subastador). Shortest Path, si tiene cómo
function WP.ClearMark()
  local how = WP.lastMark
  WP.lastMark = nil
  if how == "tomtom" and tomtomUid and TomTom and TomTom.RemoveWaypoint then
    pcall(TomTom.RemoveWaypoint, TomTom, tomtomUid)
    tomtomUid = nil
  elseif how == "game" and C_Map and C_Map.ClearUserWaypoint then
    pcall(C_Map.ClearUserWaypoint)
  elseif how == "shortestpath" then
    local api = ShortestPath()
    for _, name in ipairs({ "Stop", "Cancel", "Clear" }) do
      if api and type(api[name]) == "function" then pcall(api[name], "Crafter's Journal") break end
    end
  end
end

-- Al pulsar un PNJ en la ventana: se marca y, si el asistente está en marcha, su
-- flecha pasa a apuntar a él (mismo destino en todas partes). true si se marcó
function WP.SetWaypoint(npcID)
  local how = WP.Mark(npcID)
  if ES.Assistant and ES.Assistant.SetTarget then ES.Assistant.SetTarget(npcID, how) end
  return how ~= nil
end

---------------------------------------------------------------------------
-- Estrella sobre el PNJ al que te manda el addon (como RestedXP). Poner una marca
-- está protegido: el addon no puede hacerlo él solo ("bloqueado de una acción
-- solo disponible para la interfaz de Blizzard"), solo como respuesta a un clic
-- tuyo, con una macro (/targetexact nombre + /tm estrella) en un botón seguro.
---------------------------------------------------------------------------
local STAR = 1

-- Macro que selecciona al PNJ por su nombre exacto y le pone la estrella. Antes
-- quita el objetivo: si el PNJ no está cerca, /targetexact no encuentra a nadie y
-- /tm no marca a quien tuvieras seleccionado; y entonces se recupera el que
-- tenías (/targetlasttarget). En combate no hace nada
function WP.MarkMacro(name)
  return "/cleartarget [nocombat]\n/targetexact [nocombat] " .. name .. "\n/tm [nocombat,exists] " .. STAR
    .. "\n/targetlasttarget [nocombat,noexists]"
end

-- Clic en una fila de instructor o vendedor (ProfessionUI.lua): al pasar el ratón
-- se le pone encima un botón seguro invisible con la macro, así tu clic le pone la
-- estrella si está cerca y luego marca el camino como siempre. Es uno solo y cuelga
-- de UIParent: un botón seguro dentro de la ventana la volvería protegida y
-- cerrarla en combate daría el aviso de acción bloqueada. Se suelta al entrar en
-- combate (en ese momento aún se puede); en combate, la fila funciona como antes.
-- El mismo botón usa el objeto de las filas que lo piden (row.useItem: "Aprender
-- receta", con el pergamino en la bolsa). Antes ese era un botón seguro hijo de la
-- fila y dejaba protegida la ventana (GitHub #11)
local hover
local function ReleaseHover()
  if not hover or (InCombatLockdown and InCombatLockdown()) then return end
  if hover.row then hover.row:UnlockHighlight() end
  hover.row = nil
  hover:ClearAllPoints()
  hover:Hide()
end

-- ¿Se puede seleccionar? Los buzones (Data/Mailboxes.lua) van como PNJ para marcar el
-- camino, pero son objetos: /targetexact no los encuentra y la macro volvía a tu objetivo
-- de antes (Discord: en "Recoge el correo", el clic seleccionaba al subastador)
local mailboxSet
-- The window a row is in: its ancestor just under UIParent
local function WindowOf(region)
  while region and region:GetParent() and region:GetParent() ~= UIParent do region = region:GetParent() end
  return region
end

-- A row's tooltip opens at the right end of the row. With another window over that end, open
-- it beside the part in view instead, ending where that window begins
function WP.TooltipBesideRow(row)
  local window = WindowOf(row)
  if not (window and window:IsToplevel() and GameTooltip:GetOwner() == row) then return end
  local _, covered = ES.CoveredEnds(row, window, hover)
  if not covered or covered <= 0 then return end
  if GameTooltip.SetAnchorType then GameTooltip:SetAnchorType("ANCHOR_NONE") end
  GameTooltip:ClearAllPoints()
  GameTooltip:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT",
    -covered * row:GetEffectiveScale() / GameTooltip:GetEffectiveScale(), 0)
end

function WP.Targetable(npcID)
  if not mailboxSet then
    mailboxSet = {}
    for _, id in ipairs(ES.Data.Mailboxes or {}) do mailboxSet[id] = true end
  end
  return npcID ~= nil and not mailboxSet[npcID]
end

function WP.HoverRow(row)
  if InCombatLockdown and InCombatLockdown() then return end
  -- Usar un objeto de las bolsas (no depende de los PNJ); si no, la estrella
  local itemID = row.useItem
  local npc
  if not itemID then
    local id = WP.Available() and row.go and row.go(true)
    npc = id and WP.NPC(id)
    if not (npc and npc.name) then
      -- (la fila repintada con el botón encima ya no lleva a nadie: fuera, ver StyleRow)
      if hover and hover.row == row then ReleaseHover() end
      return
    end
    -- (sin estrella para lo que no se puede seleccionar: el clic hace lo de la fila)
    if not WP.Targetable(id) then ReleaseHover() return end
  end
  -- Another window over part of the row: the button only covers what is in view
  local window, coveredLeft, coveredRight = WindowOf(row), 0, 0
  if window and window:IsToplevel() then
    coveredLeft, coveredRight = ES.CoveredEnds(row, window, hover)
    if not coveredLeft then ReleaseHover() return end
  end
  if not hover then
    hover = CreateFrame("Button", "CraftersJournalRowMarkButton", UIParent, "SecureActionButtonTemplate")
    -- Solo el botón izquierdo, como la fila (bajando o soltando, según la opción del juego)
    hover:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    -- Después de la macro, lo que haga la fila (marcar el camino, buscar en la AH...).
    -- Tras usar un objeto, nada más: la fila no tiene otra acción
    hover:HookScript("PostClick", function(self, _, down)
      local onClick = not down and self.row and self:GetAttribute("type") == "macro" and self.row:GetScript("OnClick")
      if onClick then onClick(self.row) end
    end)
    -- The button is not a child of the row's window, so a click on it would not bring the
    -- window to the front: do it here
    hover:HookScript("OnMouseDown", function(self)
      local w = WindowOf(self.row)
      if w and w:IsToplevel() then ES.RaiseWindow(w) end
    end)
    hover:SetScript("OnEnter", function(self)
      if not self.row then return end
      self.row:LockHighlight()
      if self.row.tooltip then self.row.tooltip(self.row) end
      WP.TooltipBesideRow(self.row)
    end)
    hover:SetScript("OnLeave", function()
      GameTooltip:Hide()
      ReleaseHover()
    end)
    -- La rueda sigue moviendo la lista de debajo
    hover:EnableMouseWheel(true)
    hover:SetScript("OnMouseWheel", function(self, delta)
      local p = self.row
      while p and not p:GetScript("OnMouseWheel") do p = p:GetParent() end
      if p then p:GetScript("OnMouseWheel")(p, delta) end
    end)
  end
  hover.row = row
  -- (row.hoverStrata: una capa por encima de la de la fila. El asistente la usa: su banner
  -- va en DIALOG y, solo con el nivel, a veces quedaba encima del botón y tu clic no
  -- lanzaba la macro de la estrella)
  -- Over a MEDIUM window, in HIGH: a raised window would cover it, whatever its frame level
  local strata = row:GetFrameStrata()
  hover:SetFrameStrata(row.hoverStrata or (strata == "MEDIUM" and "HIGH") or strata)
  hover:SetFrameLevel(row:GetFrameLevel() + 5)
  hover:ClearAllPoints()
  -- Sin tapar la ✕ de la fila (ni los botones de la esquina del asistente: row.hoverInset)
  -- ni el icono de un objeto: encima de él sale el tooltip del objeto (row.iconHover,
  -- ProfessionUI.lua); en el resto de la fila, el de la fila. Antes lo tapaba (vista
  -- Profit: el icono enseñaba el tooltip de la fila)
  local left = 0
  local ih = row.iconHover
  if ih and ih:IsShown() then
    local r, l = tonumber(ih:GetRight()), tonumber(row:GetLeft())
    if r and l and r > l then left = r - l end
  end
  -- (the covered ends are in the row's units; the button's are the screen's, and the window
  -- may be resized)
  local scale = coveredLeft + coveredRight > 0 and row:GetEffectiveScale() / UIParent:GetEffectiveScale() or 1
  left = math.max(left, coveredLeft * scale)
  local right = math.max(row.hoverInset or (row.onSkip and 28 or 0), coveredRight * scale)
  -- (only the icon in view: nothing left for the button)
  if coveredRight > 0 and ((tonumber(row:GetRight()) or 0) - (tonumber(row:GetLeft()) or 0)) * scale - right <= left then
    ReleaseHover()
    return
  end
  hover:SetPoint("TOPLEFT", row, "TOPLEFT", left, 0)
  hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -right, 0)
  -- Un modo u otro, nunca los dos: sin el atributo del otro (si no, un botón que fue
  -- estrella podría usar un objeto, o al revés)
  if itemID then
    hover:SetAttribute("type", "item")
    hover:SetAttribute("macrotext", nil)
    hover:SetAttribute("item", "item:" .. itemID)
  else
    hover:SetAttribute("type", "macro")
    hover:SetAttribute("item", nil)
    hover:SetAttribute("macrotext", WP.MarkMacro(npc.name))
  end
  hover:Show()
end
WP.HoverButton = function() return hover end -- para pruebas
WP.ReleaseHover = ReleaseHover -- al cerrar la ventana (UI.lua)

-- Al entrar en combate se suelta (en ese momento aún se puede): la ventana no queda
-- atada a un botón seguro
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "PLAYER_REGEN_DISABLED")
  f:SetScript("OnEvent", ReleaseHover)
end

-- Para una fila de la ruta: devuelve una función que elige el PNJ al pulsar
-- (la posición del jugador puede cambiar) y las líneas del tooltip.
-- kind: "trainer" (profKey, cap), "vendor" (itemID), "auction" (subastador) o
-- "sell" (un PNJ que compra lo que fabricas: posadero o vendedor de materiales)
function WP.Target(kind, a, b)
  return function()
    if kind == "trainer" then return WP.Nearest(WP.Trainers(a, b)) end
    if kind == "auction" then return WP.Nearest(ES.Data.Auctioneers) end
    if kind == "sell" then return WP.Nearest(ES.Data.SellVendors) end
    if kind == "bank" then return WP.Nearest(ES.Data.Bankers or {}) end -- (Data/Bankers.lua: asistente)
    if kind == "mailbox" then return WP.Nearest(ES.Data.Mailboxes or {}) end -- (Data/Mailboxes.lua: asistente)
    return WP.Nearest(WP.Vendors(a))
  end
end

-- Añade al tooltip "Más cercano: nombre / zona" y qué hace el clic. Sin `pick` (una
-- fila que no lleva a ninguna parte), nada: ni el PNJ ni "Clic: marcar el camino"
function WP.AddToTooltip(label, pick)
  if type(pick) ~= "function" then return end
  GameTooltip:AddLine(" ")
  if not WP.Available() then
    GameTooltip:AddLine(L["Instala Questie para ver dónde está y marcar el camino."], 0.6, 0.6, 0.6, true)
    return
  end
  local npcID = pick(true) -- (solo mirar: no fija el instructor de la ruta, ES:RouteTrainer)
  local npc = npcID and WP.NPC(npcID)
  if not npc then
    GameTooltip:AddLine(L["No se conoce ninguno de tu bando cerca (o está en otro continente)."], 0.6, 0.6, 0.6, true)
    return
  end
  GameTooltip:AddDoubleLine(label, npc.name, 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(" ", WP.LocationText(npc), 1, 1, 1, 0.6, 0.6, 0.6)
  GameTooltip:AddLine(L["Clic: marcar el camino (mapa, minimapa y seguimiento)."], 0.5, 0.8, 1)
end

-- Al pulsar: marcar el camino al PNJ elegido
function WP.Go(pick)
  if not WP.Available() then
    ES:Print(L["Instala Questie para poder marcar el camino al instructor o al vendedor."])
    return
  end
  local npcID = pick(true) -- (solo mirar: no fija el instructor de la ruta, ES:RouteTrainer)
  if not npcID then
    ES:Print(L["No se conoce ninguno de tu bando cerca."])
    return
  end
  WP.SetWaypoint(npcID)
end

-- Aviso de una receta que su instructor solo enseña tras una misión (Planner.QuestFirst;
-- spec recipe-requirements): «Antes: misión «My First Real Potion»» o, sin saber qué
-- misión es, «Antes: una misión de Apothecary Renferrel». El nombre, el del juego si lo
-- tiene (en tu idioma); si no, el de los datos (en inglés)
function WP.QuestFirstText(q)
  local name
  if q.q and C_QuestLog and C_QuestLog.GetTitleForQuestID then
    local ok, title = pcall(C_QuestLog.GetTitleForQuestID, q.q)
    if ok and type(title) == "string" and title ~= "" then name = title end
  end
  name = name or q.name
  if name then return string.format(L["Antes: misión «%s»"], name) end
  local npc = q.npc and WP.NPC(q.npc)
  return string.format(L["Antes: una misión de %s"], npc and npc.name or "?")
end
