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
  -- `mobs` (opcional, spots de bichos): { [npcID] = despojos por hora }, o nil si no hay
  if type(raw.mobs) == "table" then
    for _, m in ipairs(raw.mobs) do
      if type(m) == "table" and Num(m[1]) and m[1] > 0 and Num(m[2]) and m[2] > 0 then
        f.mobs = f.mobs or {}
        f.mobs[m[1]] = m[2]
      end
    end
  end
  return f
end

-- Lo que hay: { state =, farms =, total =, more =, member =, sharing =, ageDays =, stale = }
--   state "none":    no hay archivo (o no se entiende)
--         "update":  el archivo es de un formato más nuevo
--         "sharing": hay archivo, la cuenta no comparte y no trae farmeos
--         "list":    hay farmeos (o ninguno, compartiendo)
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
  local out = { farms = farms, member = raw.member == true, sharing = raw.sharing == true }
  out.total = Num(raw.total) and math.max(raw.total, #farms) or #farms
  out.more = out.total - #farms
  out.week = type(raw.week) == "string" and raw.week or nil
  if Num(raw.generated) then
    local now = (GetServerTime and GetServerTime()) or time()
    out.ageDays = math.max(0, math.floor((now - raw.generated) / 86400))
    out.stale = out.ageDays > FarmData.STALE_DAYS
  end
  out.state = (#farms == 0 and not out.sharing) and "sharing" or "list"
  return out
end

-- Hasta cuándo ha subido la app las sesiones paradas (hora del servidor), o nil
function FarmData.UploadedThrough()
  local raw = _G.CraftersJournalCommunity
  if type(raw) ~= "table" or type(raw.v) ~= "number" or raw.v > FarmData.FORMAT then return nil end
  if Num(raw.uploadedThrough) and raw.uploadedThrough > 0 then return raw.uploadedThrough end
  return nil
end

-- Cobre por hora de un farmeo de la comunidad con los precios del jugador
function FarmData.PerHour(farm)
  local v = farm.moneyPerHour or 0
  for _, it in ipairs(farm.items) do v = v + ES.Farm.ItemValue(it.itemID) * it.perHour end
  return v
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

---------------------------------------------------------------------------
-- Saturación: cuánta gente farmea a la vez en un spot. La cifra es la media de
-- jugadores de la app farmeando allí a la vez: `crowd` del archivo si el servidor la
-- manda (A3, campo opcional) o, si no, las horas de la semana entre las 168 que tiene.
-- Son solo los que usan la app: sirve para comparar spots, no para contar a todos.
---------------------------------------------------------------------------
FarmData.SATURATION = { 0.5, 1.5, 3 } -- jugadores a la vez: hasta aquí, nivel 1, 2 y 3; más, 4
local WEEK_HOURS = 7 * 24

-- Jugadores a la vez de un farmeo de la comunidad, o nil si no se sabe
function FarmData.Crowd(f)
  if not f then return nil end
  if Num(f.crowd) then return f.crowd end
  if Num(f.hours) and f.hours > 0 then return f.hours / WEEK_HOURS end
  return nil
end

-- Nivel de saturación de 1 (libre) a 4 (saturado), o 0 si no se sabe
function FarmData.SaturationLevel(crowd)
  if not Num(crowd) then return 0 end
  for i, top in ipairs(FarmData.SATURATION) do
    if crowd < top then return i end
  end
  return #FarmData.SATURATION + 1
end

-- Los spots de farmeo para las tarjetas de la pestaña: uno por zona y actividad, con lo
-- de la comunidad y lo tuyo juntos. Cada uno:
--   { key, mapID, activity, perHour, ownPerHour, community (farmeo de Read), own (fila de
--     Farm.Zones), items = { { itemID, perHour, value } } del que más vale por hora al
--     que menos, crowd, saturation (0-4), here (estás en esa zona), weekly }
-- opts.source: "community" (solo los de la comunidad: la vista Spots de farmeo), "own"
-- (solo los tuyos: Mis farmeos) o nada (los dos juntos).
-- opts.activity: solo esa actividad. opts.sort = "quiet": los menos saturados primero
-- (los que no se sabe, al final); si no, por oro por hora. La zona en la que estás, siempre
-- la primera
function FarmData.Spots(opts)
  opts = opts or {}
  local community, own = opts.source ~= "own", opts.source ~= "community"
  local byKey, out = {}, {}
  local function Spot(mapID, activity)
    local key = mapID .. ":" .. activity
    local s = byKey[key]
    if not s then
      s = { key = key, mapID = mapID, activity = activity, items = {}, saturation = 0 }
      byKey[key] = s
      out[#out + 1] = s
    end
    return s
  end
  local function AddItem(s, itemID, perHour)
    for _, it in ipairs(s.items) do if it.itemID == itemID then return end end
    s.items[#s.items + 1] = { itemID = itemID, perHour = perHour, value = ES.Farm.ItemValue(itemID) * perHour }
  end
  for _, f in ipairs(community and FarmData.Read().farms or {}) do
    local s = Spot(f.mapID, f.activity)
    s.community, s.weekly = f, f.weekly
    s.perHour = FarmData.PerHour(f)
    s.crowd = FarmData.Crowd(f)
    s.saturation = FarmData.SaturationLevel(s.crowd)
    for _, it in ipairs(f.items) do AddItem(s, it.itemID, it.perHour) end
  end
  for _, row in ipairs(own and ES.Farm.Zones() or {}) do
    if row.perHour and row.mapID and row.mapID > 0 then
      local s = Spot(row.mapID, row.activity)
      s.own, s.ownPerHour = row, row.perHour
      s.perHour = s.perHour or row.perHour
      for itemID, n in pairs(row.items) do AddItem(s, itemID, n * 3600 / math.max(row.time, 1)) end
    end
  end
  local here = ES.Farm.PlayerMap()
  local kept = {}
  for _, s in ipairs(out) do
    s.here = here == s.mapID
    table.sort(s.items, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return a.itemID < b.itemID
    end)
    if not opts.activity or opts.activity == s.activity then kept[#kept + 1] = s end
  end
  table.sort(kept, function(a, b)
    if a.here ~= b.here then return a.here end
    if opts.sort == "quiet" and a.saturation ~= b.saturation then
      if a.saturation == 0 or b.saturation == 0 then return b.saturation == 0 end
      return a.saturation < b.saturation
    end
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

local function Circles(flat)
  local out = {}
  flat = type(flat) == "table" and flat or {}
  for i = 1, #flat - 2, 3 do out[#out + 1] = { x = flat[i], y = flat[i + 1], r = flat[i + 2] } end
  return out
end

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
--     si FarmSpawns los tiene; si no, sin círculos.
-- { { id, kind, name, minLevel, maxLevel, circles = { { x, y, r } }, items = { itemID },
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
        circles = here and Circles(e[4]) or {}, items = {}, kills = n }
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
          mob = { id = id, kind = kind, name = e[1], minLevel = e[2] or 0, maxLevel = e[3] or 0, circles = Circles(e[4]), items = {} }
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
