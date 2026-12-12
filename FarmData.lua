local _, ES = ...

---------------------------------------------------------------------------
-- Farmeos de la comunidad: lo que deja la app de Windows en el addon de datos
-- CraftersJournalData (la global CraftersJournalCommunity, formato A3: ver
-- docs/FARM_FORMATS.md). El addon enseña lo que trae el archivo, nada más: no decide
-- quién recibe qué. `member` solo sirve para elegir textos.
-- Un archivo roto, de otro tipo o de otra versión se ignora sin error.
---------------------------------------------------------------------------
local FarmData = {}
ES.FarmData = FarmData

FarmData.FORMAT = 1     -- versión de A3 que entiende este addon
FarmData.STALE_DAYS = 7 -- con más días, se avisa de cuántos tienen los datos

local ACTIVITY = {}
for _, a in ipairs(ES.Farm.ACTIVITIES) do ACTIVITY[a] = true end

local function Num(v) return type(v) == "number" and v == v and v >= 0 and v < math.huge end
local function Int(v) return Num(v) and v == math.floor(v) end

-- Muestras de un farmeo (farm-samples-in-addon), como mucho, y objetos de cada una
FarmData.MAX_SAMPLES = 30
FarmData.MAX_SAMPLE_ITEMS = 8

-- Una muestra de A3, comprobada: { day, level, seconds, moneyPerHour, items = { { itemID, perHour } } },
-- o nil si no tiene la forma (los objetos sin forma se saltan)
function FarmData.Sample(raw)
  if type(raw) ~= "table" then return nil end
  if not (Int(raw.day) and Int(raw.level) and raw.level >= 1 and Int(raw.seconds) and raw.seconds > 0
    and Num(raw.moneyPerHour)) then return nil end
  local s = { day = raw.day, level = raw.level, seconds = raw.seconds, moneyPerHour = raw.moneyPerHour, items = {} }
  if type(raw.items) == "table" then
    for _, it in ipairs(raw.items) do
      if type(it) == "table" and Int(it[1]) and it[1] > 0 and Num(it[2]) and it[2] > 0 then
        s.items[#s.items + 1] = { itemID = it[1], perHour = it[2] }
        if #s.items >= FarmData.MAX_SAMPLE_ITEMS then break end
      end
    end
  end
  return s
end

-- Un farmeo del archivo, comprobado, o nil si no tiene la forma esperada
local function Farm(raw)
  if type(raw) ~= "table" then return nil end
  if not (Num(raw.mapID) and raw.mapID > 0 and ACTIVITY[raw.activity]) then return nil end
  local f = {
    mapID = raw.mapID, activity = raw.activity, weekly = raw.weekly == true,
    players = Num(raw.players) and raw.players or 0,
    sessions = Num(raw.sessions) and raw.sessions or 0,
    hours = Num(raw.hours) and raw.hours or 0,
    minLevel = Num(raw.minLevel) and raw.minLevel or nil,
    maxLevel = Num(raw.maxLevel) and raw.maxLevel or nil,
    moneyPerHour = Num(raw.moneyPerHour) and raw.moneyPerHour or 0,
    crowd = Num(raw.crowd) and raw.crowd or nil,
    lootsPerHour = Num(raw.lootsPerHour) and raw.lootsPerHour or nil,
    items = {},
  }
  if type(raw.items) == "table" then
    for _, it in ipairs(raw.items) do
      if type(it) == "table" and Num(it[1]) and it[1] > 0 and Num(it[2]) then
        f.items[#f.items + 1] = { itemID = it[1], perHour = it[2] }
      end
    end
  end
  -- `also` (opcional, farm-combined-activities): las otras actividades que se hacen en los
  -- mismos tramos. Solo las conocidas, sin la del farmeo ni repetidas
  f.also = {}
  if type(raw.also) == "table" then
    local seen = { [raw.activity] = true }
    for _, a in ipairs(raw.also) do
      if type(a) == "string" and ACTIVITY[a] and not seen[a] then
        seen[a] = true
        f.also[#f.also + 1] = a
      end
    end
  end
  -- `mobs` (opcional, spots de bichos): { [npcID] = despojos por hora }, o nil si no hay
  if type(raw.mobs) == "table" then
    for _, m in ipairs(raw.mobs) do
      if type(m) == "table" and Num(m[1]) and m[1] > 0 and Num(m[2]) and m[2] > 0 then
        f.mobs = f.mobs or {}
        f.mobs[m[1]] = m[2]
      end
    end
  end
  -- `samples` (opcional, farm-samples-in-addon): las sesiones del farmeo, como mucho
  -- MAX_SAMPLES; las que no tienen la forma se saltan
  f.samples = {}
  if type(raw.samples) == "table" then
    for _, r in ipairs(raw.samples) do
      local s = FarmData.Sample(r)
      if s then f.samples[#f.samples + 1] = s end
      if #f.samples >= FarmData.MAX_SAMPLES then break end
    end
  end
  return f
end

-- Lo que hay: { state =, farms =, total =, more =, member =, ageDays =, stale = }
--   state "none":    no hay archivo (o no se entiende)
--         "update":  el archivo es de un formato más nuevo
--         "list":    hay farmeos (o ninguno)
-- Enlazar la app es compartir (align-core-decisions): el `sharing` del archivo ya no cambia nada.
function FarmData.Read()
  local raw = _G.CraftersJournalCommunity
  if type(raw) ~= "table" or type(raw.v) ~= "number" then return { state = "none", farms = {} } end
  if raw.v > FarmData.FORMAT then return { state = "update", farms = {} } end
  if raw.v < 1 then return { state = "none", farms = {} } end
  local farms = {}
  if type(raw.farms) == "table" then
    for _, r in ipairs(raw.farms) do
      local f = Farm(r)
      if f then farms[#farms + 1] = f end
    end
  end
  local out = { farms = farms, member = raw.member == true }
  out.total = Num(raw.total) and math.max(raw.total, #farms) or #farms
  out.more = out.total - #farms
  out.week = type(raw.week) == "string" and raw.week or nil
  if Num(raw.generated) then
    local now = (GetServerTime and GetServerTime()) or time()
    out.ageDays = math.max(0, math.floor((now - raw.generated) / 86400))
    out.stale = out.ageDays > FarmData.STALE_DAYS
  end
  out.state = "list"
  return out
end

-- Hasta cuándo ha subido la app las sesiones paradas (hora del servidor), o nil
function FarmData.UploadedThrough()
  local raw = _G.CraftersJournalCommunity
  if type(raw) ~= "table" or type(raw.v) ~= "number" or raw.v > FarmData.FORMAT then return nil end
  if Num(raw.uploadedThrough) and raw.uploadedThrough > 0 then return raw.uploadedThrough end
  return nil
end

-- Un objeto es «raro» si en todo el farmeo salió menos de RARE_UNITS veces (por hora ×
-- horas): puede haber caído por suerte, así que va aparte y no cuenta en el oro por hora
-- (polish-farm-tab; la web usa la misma regla)
FarmData.RARE_UNITS = 5

function FarmData.IsRare(farm, perHour)
  local hours = farm and farm.hours or 0
  return hours > 0 and (perHour or 0) * hours < FarmData.RARE_UNITS
end

-- Un farmeo de la comunidad es «popular» con al menos POPULAR_SESSIONS sesiones y
-- POPULAR_HOURS horas en total; si no, «orientativo» (farm-popularity-meter, antes «fiable» en
-- farm-reliability-label). Las dos cosas: tres sesiones de 5 minutos no bastan. Igual que
-- isPopular de la web (Services spots.ts).
FarmData.POPULAR_SESSIONS = 3
FarmData.POPULAR_HOURS = 2

function FarmData.Popular(farm)
  return (farm and farm.sessions or 0) >= FarmData.POPULAR_SESSIONS and (farm and farm.hours or 0) >= FarmData.POPULAR_HOURS
end

-- El medidor (farm-popularity-meter): segmentos llenos (uno por sesión, hasta 3) y cuántas
-- sesiones y minutos faltan para «popular». Igual que popularity() de la web.
function FarmData.Popularity(farm)
  local n = math.max(0, math.floor(farm and tonumber(farm.sessions) or 0))
  local h = math.max(0, farm and tonumber(farm.hours) or 0)
  -- Hacia arriba, sin que 1,9999 h dé «1 min» por coma flotante
  local minutes = math.ceil(math.floor((FarmData.POPULAR_HOURS - h) * 60 * 1000 + 0.5) / 1000)
  return {
    popular = n >= FarmData.POPULAR_SESSIONS and h >= FarmData.POPULAR_HOURS,
    filled = math.min(n, FarmData.POPULAR_SESSIONS),
    missingSessions = math.max(0, FarmData.POPULAR_SESSIONS - n),
    missingMinutes = math.max(0, minutes),
  }
end

-- Cobre por hora de un farmeo de la comunidad con los precios del jugador, sin los raros
function FarmData.PerHour(farm)
  local v = farm.moneyPerHour or 0
  for _, it in ipairs(farm.items) do
    if not FarmData.IsRare(farm, it.perHour) then v = v + ES.Farm.ItemValue(it.itemID) * it.perHour end
  end
  return v
end

-- Cobre por hora de los raros de un farmeo de la comunidad (lo que queda fuera de PerHour)
function FarmData.RarePerHour(farm)
  local v = 0
  for _, it in ipairs(farm.items) do
    if FarmData.IsRare(farm, it.perHour) then v = v + ES.Farm.ItemValue(it.itemID) * it.perHour end
  end
  return v
end

---------------------------------------------------------------------------
-- Las muestras de un farmeo de la comunidad (farm-samples-in-addon), como la ficha de la
-- web (Services spots.ts: valueSamples, markOutliers, samplesRange, sortSamples, pageOf)
---------------------------------------------------------------------------
FarmData.SAMPLES_PAGE = 10
FarmData.OUTLIER_MIN = 4 -- desde cuántas muestras se buscan las que se salen de lo normal

-- Cuartil q (0–1) de una lista ordenada, interpolando
local function Quantile(sorted, q)
  local pos = (#sorted - 1) * q
  local lo, hi = math.floor(pos), math.ceil(pos)
  return sorted[lo + 1] + (sorted[hi + 1] - sorted[lo + 1]) * (pos - lo)
end

-- Las muestras valoradas con tus precios, como la media: dinero + objetos que el farmeo no
-- da por raros (ni los que no lista). Cada una { index, day, level, seconds, perHour,
-- items = { { itemID, perHour, value } } del que más vale al que menos, outlier }
function FarmData.ValueSamples(farm)
  local common = {}
  for _, it in ipairs(farm and farm.items or {}) do
    if not FarmData.IsRare(farm, it.perHour) then common[it.itemID] = true end
  end
  local rows = {}
  for i, s in ipairs(farm and farm.samples or {}) do
    local items, loot = {}, 0
    for _, it in ipairs(s.items) do
      if common[it.itemID] then
        local value = ES.Farm.ItemValue(it.itemID) * it.perHour
        items[#items + 1] = { itemID = it.itemID, perHour = it.perHour, value = value }
        loot = loot + value
      end
    end
    table.sort(items, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      if a.perHour ~= b.perHour then return a.perHour > b.perHour end
      return a.itemID < b.itemID
    end)
    rows[#rows + 1] = { index = i, day = s.day, level = s.level, seconds = s.seconds,
      perHour = math.floor(s.moneyPerHour + loot + 0.5), items = items, outlier = false }
  end
  if #rows >= FarmData.OUTLIER_MIN then
    local sorted = {}
    for i, r in ipairs(rows) do sorted[i] = r.perHour end
    table.sort(sorted)
    local q1, q3 = Quantile(sorted, 0.25), Quantile(sorted, 0.75)
    local iqr = q3 - q1
    for _, r in ipairs(rows) do r.outlier = r.perHour < q1 - 1.5 * iqr or r.perHour > q3 + 1.5 * iqr end
  end
  return rows
end

-- El rango normal: de la peor a la mejor muestra que no se sale. Con menos de 2, nil
function FarmData.SamplesRange(rows)
  local lo, hi, n
  n = 0
  for _, r in ipairs(rows) do
    if not r.outlier then
      n = n + 1
      lo = (not lo or r.perHour < lo) and r.perHour or lo
      hi = (not hi or r.perHour > hi) and r.perHour or hi
    end
  end
  if n < 2 then return nil end
  return { min = lo, max = hi }
end

-- Las muestras de un farmeo, para la sección del detalle:
--   { total, order, range, rows (la página), page, pages }
-- order: "gold" (por oro por hora, de más a menos; por defecto) o "date" (la más nueva
-- primero). page desde 1; si se pasa, la última
function FarmData.SampleRows(farm, order, page)
  order = order == "date" and "date" or "gold"
  local all = FarmData.ValueSamples(farm)
  local sorted = {}
  for i, r in ipairs(all) do sorted[i] = r end
  -- (index: la del archivo, de la más reciente a la más antigua; desempata)
  table.sort(sorted, function(a, b)
    if order == "gold" and a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.day ~= b.day then return a.day > b.day end
    return a.index < b.index
  end)
  local size = FarmData.SAMPLES_PAGE
  local pages = math.max(1, math.ceil(#sorted / size))
  local p = math.min(math.max(1, math.floor(tonumber(page) or 1)), pages)
  local rows = {}
  for i = (p - 1) * size + 1, math.min(p * size, #sorted) do rows[#rows + 1] = sorted[i] end
  return { total = #all, order = order, range = FarmData.SamplesRange(all), rows = rows, page = p, pages = pages }
end

-- Los farmeos conocidos de una zona, del que más rinde al que menos: los de la comunidad
-- que trae el archivo y los tuyos («Tus farmeos») con al menos un minuto. Cada uno:
-- { activity, source = "community" | "own", perHour, items = { { itemID, perHour } },
--   players, hours (comunidad), time (tuyos) }. Los objetos, del que más vale por hora
-- al que menos: es la lista de lo que cae en la zona
function FarmData.ZoneFarms(mapID)
  local out = {}
  if type(mapID) ~= "number" or mapID <= 0 then return out end
  for _, f in ipairs(FarmData.Read().farms) do
    if f.mapID == mapID then
      local items = {}
      for i, it in ipairs(f.items) do items[i] = { itemID = it.itemID, perHour = it.perHour } end
      out[#out + 1] = { activity = f.activity, source = "community", perHour = FarmData.PerHour(f), items = items,
        moneyPerHour = f.moneyPerHour, players = f.players, hours = f.hours, weekly = f.weekly }
    end
  end
  for _, row in ipairs(ES.Farm.Zones()) do
    if row.mapID == mapID and row.perHour then
      local items = {}
      for itemID, n in pairs(row.items) do items[#items + 1] = { itemID = itemID, perHour = n * 3600 / row.time } end
      out[#out + 1] = { activity = row.activity, source = "own", perHour = row.perHour, items = items,
        moneyPerHour = row.money * 3600 / row.time, time = row.time }
    end
  end
  for _, farm in ipairs(out) do
    for _, it in ipairs(farm.items) do it.value = ES.Farm.ItemValue(it.itemID) * it.perHour end
    table.sort(farm.items, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return a.itemID < b.itemID
    end)
  end
  table.sort(out, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.source ~= b.source then return a.source < b.source end
    return a.activity < b.activity
  end)
  return out
end

-- (La saturación, con `crowd`, no se enseña: con pocos jugadores de la app no es
-- fiable; hide-farm-crowding. `crowd` se sigue leyendo de A3 por si vuelve.)

-- Los spots de farmeo para las tarjetas de la pestaña: uno por zona y actividad, con lo
-- de la comunidad y lo tuyo juntos. Cada uno:
--   { key, mapID, activity, perHour, ownPerHour, community (farmeo de Read), own (fila de
--     Farm.Zones), items = { { itemID, perHour, value, rare } } del que más vale por hora
--     al que menos (los raros al final), rarePerHour (cobre/h de los raros, fuera de
--     perHour), here (estás en esa zona), weekly, also (las otras actividades que se hacen
--     a la vez: de A3 `also` y de tus tramos; farm-cards-like-web) }
-- opts.source: "community" (solo los de la comunidad: la vista Spots de farmeo), "own"
-- (solo los tuyos: Mis farmeos) o nada (los dos juntos).
-- opts.activity: solo esa actividad. Por oro por hora; la zona en la que estás, siempre
-- la primera
function FarmData.Spots(opts)
  opts = opts or {}
  local community, own = opts.source ~= "own", opts.source ~= "community"
  local byKey, out = {}, {}
  local function Spot(mapID, activity)
    local key = mapID .. ":" .. activity
    local s = byKey[key]
    if not s then
      s = { key = key, mapID = mapID, activity = activity, items = {}, also = {} }
      byKey[key] = s
      out[#out + 1] = s
    end
    return s
  end
  -- Las actividades combinadas, sin repetir (lo de la comunidad primero, luego lo tuyo)
  local function AddAlso(s, list)
    for _, a in ipairs(list or {}) do
      local have = a == s.activity
      for _, b in ipairs(s.also) do if b == a then have = true end end
      if not have then s.also[#s.also + 1] = a end
    end
  end
  local function AddItem(s, itemID, perHour, rare)
    for _, it in ipairs(s.items) do if it.itemID == itemID then return end end
    s.items[#s.items + 1] = { itemID = itemID, perHour = perHour, value = ES.Farm.ItemValue(itemID) * perHour,
      rare = rare or nil }
  end
  for _, f in ipairs(community and FarmData.Read().farms or {}) do
    local s = Spot(f.mapID, f.activity)
    s.community, s.weekly = f, f.weekly
    s.perHour = FarmData.PerHour(f)
    AddAlso(s, f.also)
    local rare = FarmData.RarePerHour(f)
    s.rarePerHour = rare > 0 and rare or nil
    for _, it in ipairs(f.items) do AddItem(s, it.itemID, it.perHour, FarmData.IsRare(f, it.perHour)) end
  end
  for _, row in ipairs(own and ES.Farm.Zones() or {}) do
    if row.perHour and row.mapID and row.mapID > 0 then
      local s = Spot(row.mapID, row.activity)
      s.own, s.ownPerHour = row, row.perHour
      AddAlso(s, row.also)
      s.perHour = s.perHour or row.perHour
      for itemID, n in pairs(row.items) do AddItem(s, itemID, n * 3600 / math.max(row.time, 1)) end
    end
  end
  local here = ES.Farm.PlayerMap()
  local kept = {}
  for _, s in ipairs(out) do
    s.here = here == s.mapID
    table.sort(s.items, function(a, b)
      if (a.rare or false) ~= (b.rare or false) then return not a.rare end
      if a.value ~= b.value then return a.value > b.value end
      return a.itemID < b.itemID
    end)
    if not opts.activity or opts.activity == s.activity then kept[#kept + 1] = s end
  end
  table.sort(kept, function(a, b)
    if a.here ~= b.here then return a.here end
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.mapID ~= b.mapID then return a.mapID < b.mapID end
    return a.activity < b.activity
  end)
  return kept
end

-- El spot de una clave ("mapID:actividad"), con lo de la comunidad y lo tuyo juntos, o nil
function FarmData.Spot(key)
  for _, s in ipairs(FarmData.Spots()) do
    if s.key == key then return s end
  end
  return nil
end

---------------------------------------------------------------------------
-- Dónde salen los bichos y los nodos de un spot (Data/FarmSpawns.lua, de QuestieDB):
-- para el mapa grande de la vista de detalle
---------------------------------------------------------------------------
-- Qué se mira de cada actividad: "npc" (criaturas), "obj" (vetas y hierbas) o nil (pesca y
-- cofres: no hay de dónde sacarlo)
local SPAWN_KIND = { mobs = "npc", skinning = "npc", pickpocket = "npc", mining = "obj", herbalism = "obj" }
function FarmData.SpawnKind(activity) return SPAWN_KIND[activity] end

-- Los sitios exactos de un bicho o nodo en la zona: { x1, y1, x2, y2, ... } de 0 a 1.
-- FarmSpawns los guarda en una cadena (tools/gen_farm_spawns.py): 4 caracteres por sitio,
-- x e y en milésimas, cada una en 2 dígitos de base 64. También vale una tabla plana
-- { x, y, ... } de 0 a 1. Se descodifican solo los del spot que se abre
local B64 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
local DIGIT = {}
for i = 1, #B64 do DIGIT[B64:byte(i)] = i - 1 end

local function Points(raw)
  local out = {}
  if type(raw) == "string" then
    local byte = string.byte
    for i = 1, #raw - 3, 4 do
      local a, b, c, d = byte(raw, i, i + 3)
      a, b, c, d = DIGIT[a], DIGIT[b], DIGIT[c], DIGIT[d]
      if a and b and c and d then
        out[#out + 1] = (a * 64 + b) / 1000
        out[#out + 1] = (c * 64 + d) / 1000
      end
    end
  elseif type(raw) == "table" then
    for i = 1, #raw - 1, 2 do
      if type(raw[i]) == "number" and type(raw[i + 1]) == "number" then
        out[#out + 1], out[#out + 2] = raw[i], raw[i + 1]
      end
    end
  end
  return out
end
FarmData.Points = Points

-- Una criatura de FarmSpawns en cualquier zona (para el nombre y los niveles de un bicho
-- que no tiene sitios en la del spot)
local function AnyNpc(spawns, id)
  for _, zone in pairs(spawns) do
    local e = type(zone) == "table" and type(zone.npc) == "table" and zone.npc[id]
    if type(e) == "table" then return e end
  end
end

-- Los bichos o nodos de un spot:
--   * Vetas y hierbas (minería, herboristería): las de la zona que dan algo de lo que cae.
--   * Criaturas (bichos, desuello, robar): solo las que despojaste allí, `killed` =
--     Farm.SpotKills ({ [npcID] = despojos }; sin él, ninguna). Con sus sitios en la zona
--     si FarmSpawns los tiene; si no, sin sitios.
-- { { id, kind, name, minLevel, maxLevel, points = { x1, y1, x2, y2, ... }, items = { itemID },
-- kills } }: las criaturas, de la más despojada a la que menos; los nodos, los que dan más
-- objetos del spot primero. itemIDs: lo que cae, del que más vale al que menos (el orden
-- de `items` de cada uno)
function FarmData.SpotMobs(mapID, activity, itemIDs, killed)
  local kind = SPAWN_KIND[activity]
  local data = ES.Data or {}
  local spawns = type(data.FarmSpawns) == "table" and data.FarmSpawns or {}
  local zone = kind and spawns[mapID]
  local list = type(zone) == "table" and zone[kind]
  local drops = type(data.FarmDrops) == "table" and data.FarmDrops or {}
  local out, byID = {}, {}
  if kind == "npc" then
    if type(killed) ~= "table" then return out end
    for id, n in pairs(killed) do
      local e = type(list) == "table" and list[id]
      local here = type(e) == "table"
      if not here then e = AnyNpc(spawns, id) end
      local mob = { id = id, kind = kind, name = type(e) == "table" and e[1] or ("#" .. id),
        minLevel = type(e) == "table" and e[2] or 0, maxLevel = type(e) == "table" and e[3] or 0,
        points = here and Points(e[4]) or {}, items = {}, kills = n }
      for _, itemID in ipairs(itemIDs or {}) do
        local d = drops[itemID]
        for _, x in ipairs(type(d) == "table" and d.npc or {}) do
          if x == id then mob.items[#mob.items + 1] = itemID break end
        end
      end
      out[#out + 1] = mob
    end
    table.sort(out, function(a, b)
      if a.kills ~= b.kills then return a.kills > b.kills end
      if a.name ~= b.name then return a.name < b.name end
      return a.id < b.id
    end)
    return out
  end
  if type(list) ~= "table" then return out end
  for _, itemID in ipairs(itemIDs or {}) do
    local d = drops[itemID]
    for _, id in ipairs(type(d) == "table" and d[kind] or {}) do
      local e = list[id]
      if type(e) == "table" then
        local mob = byID[id]
        if not mob then
          mob = { id = id, kind = kind, name = e[1], minLevel = e[2] or 0, maxLevel = e[3] or 0, points = Points(e[4]), items = {} }
          byID[id] = mob
          out[#out + 1] = mob
        end
        mob.items[#mob.items + 1] = itemID
      end
    end
  end
  table.sort(out, function(a, b)
    if #a.items ~= #b.items then return #a.items > #b.items end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return out
end

-- % aproximado de que salga un objeto en cada despojo: unidades por despojo × 100 (hasta
-- 100), o nil si no se sabe
function FarmData.DropPct(units, loots)
  if not (Num(units) and Num(loots) and loots > 0) then return nil end
  return math.min(100, units / loots * 100)
end
