local ES = CraftersJournal -- (el núcleo, Core.lua: este es otro addon, split-farming-module)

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
FarmData.MAX_SAMPLE_ITEMS = math.huge -- todos los de la sesión (farm-addon-data-as-is; antes 40)

-- Una muestra de A3, comprobada: { day, level, seconds, moneyPerHour, money?, items = { { itemID, perHour,
-- count? } } }, o nil si no tiene la forma (los objetos sin forma se saltan). `count` (lo que cayó en toda la
-- sesión) y `money` (cobre total de dinero suelto) son de farm-run-totals: sin ellos (app de antes), nil
function FarmData.Sample(raw)
  if type(raw) ~= "table" then return nil end
  if not (Int(raw.day) and Int(raw.level) and raw.level >= 1 and Int(raw.seconds) and raw.seconds > 0
    and Num(raw.moneyPerHour)) then return nil end
  local s = { day = raw.day, level = raw.level, seconds = raw.seconds, moneyPerHour = raw.moneyPerHour,
    money = Int(raw.money) and raw.money or nil, items = {} }
  -- `perHourThen` (opcional, farm-best-run-then): el oro por hora de aquel día en cada Casa de
  -- Subastas ({ ["gm15-Horde"] = cobre/h }). Lo que no sea texto → número ≥ 0 se salta
  if type(raw.perHourThen) == "table" then
    for ah, v in pairs(raw.perHourThen) do
      if type(ah) == "string" and Num(v) then
        s.perHourThen = s.perHourThen or {}
        s.perHourThen[ah] = v
      end
    end
  end
  if type(raw.items) == "table" then
    for _, it in ipairs(raw.items) do
      if type(it) == "table" and Int(it[1]) and it[1] > 0 and Num(it[2]) and it[2] > 0 then
        s.items[#s.items + 1] = { itemID = it[1], perHour = it[2], count = Int(it[3]) and it[3] >= 1 and it[3] or nil }
        if #s.items >= FarmData.MAX_SAMPLE_ITEMS then break end
      end
    end
  end
  -- `sell` (opcional, farm-addon-data-as-is): { { itemID, cobre } }, el precio de vendedor que mandó
  -- el addon de quien farmeó; roto, se salta
  if type(raw.sell) == "table" then
    for _, x in ipairs(raw.sell) do
      if type(x) == "table" and Int(x[1]) and x[1] > 0 and Int(x[2]) and x[2] > 0 then
        s.sell = s.sell or {}
        s.sell[x[1]] = x[2]
      end
    end
  end
  s.kills = FarmData.Kills(raw.kills, FarmData.MAX_SAMPLE_KILLS)
  -- `killed` (opcional, farm-kill-counts): bichos matados en la sesión; roto, se salta
  s.killed = Int(raw.killed) and raw.killed or nil
  -- `class` (opcional, farm-filters): la clase de quien lo farmeó ("PRIEST"…); otra cosa, nil
  s.class = FarmData.IsClass(raw.class) and raw.class or nil
  -- `name` (opcional, farm-filters): el personaje que lo firma; otra cosa, nil
  s.name = FarmData.CharName(raw.name)
  return s
end

-- (farm-filters, Bruno 12-19: «el nombre que firma el farmeo») El nombre de un personaje: lo de
-- antes del primer guion (la clave del personaje es «Nombre-GUID»), solo letras, de 2 a 12. Si no, nil
function FarmData.CharName(v)
  if type(v) ~= "string" then return nil end
  local name = v:match("^[^%-]+")
  if not name or name:find("[^A-Za-z\128-\255]") then return nil end
  local n = 0
  for _ in name:gmatch("[^\128-\191]") do n = n + 1 end -- (letras, no bytes: «Ñandú»)
  if n < 2 or n > 12 then return nil end
  return name
end

-- Las 9 clases de Classic, en el orden del desplegable (farm-filters), con su icono de clase
FarmData.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local IS_CLASS = {}
for _, c in ipairs(FarmData.CLASSES) do IS_CLASS[c] = true end
function FarmData.IsClass(c) return type(c) == "string" and IS_CLASS[c] == true end

-- Las clases de un farmeo: { { clase, farmeos } } de la que más a la que menos (a igualdad, en el
-- orden de CLASSES). De A3 `classes` o, sin él, contadas de sus muestras. Sin ninguna, {}
local CLASS_ORDER = {}
for i, c in ipairs(FarmData.CLASSES) do CLASS_ORDER[c] = i end
function FarmData.ClassList(raw, samples)
  local count = {}
  if type(raw) == "table" then
    for _, e in ipairs(raw) do
      if type(e) == "table" and FarmData.IsClass(e[1]) and Int(e[2]) and e[2] > 0 then count[e[1]] = (count[e[1]] or 0) + e[2] end
    end
  end
  if not next(count) then
    for _, s in ipairs(samples or {}) do
      if s.class then count[s.class] = (count[s.class] or 0) + 1 end
    end
  end
  local out = {}
  for c, n in pairs(count) do out[#out + 1] = { c, n } end
  table.sort(out, function(a, b)
    if a[2] ~= b[2] then return a[2] > b[2] end
    return CLASS_ORDER[a[1]] < CLASS_ORDER[b[1]]
  end)
  return out
end

-- Cuántos farmeos de una clase tiene un farmeo de la comunidad (0 si ninguno)
function FarmData.ClassCount(farm, class)
  for _, e in ipairs(farm and farm.classes or {}) do
    if e[1] == class then return e[2] end
  end
  return 0
end

-- Si algún farmeo del archivo trae clase (con una app de antes, ninguno: el filtro empieza en todas)
function FarmData.HasClasses()
  for _, f in ipairs(FarmData.Read().farms) do
    if #f.classes > 0 then return true end
  end
  return false
end

-- Muertes de cada muestra, como mucho (farm-run-kill-map; el servidor ya manda 60)
FarmData.MAX_SAMPLE_KILLS = 60

-- Las muertes de un farmeo (farm-run-kill-map): { x, y, npcID, ... } con x, y enteros de 0 a
-- 1000 y npcID entero > 0. Las ternas sin forma se saltan; como mucho `max`. Sin ninguna, nil
function FarmData.Kills(raw, max)
  if type(raw) ~= "table" then return nil end
  local out
  for i = 1, #raw - 2, 3 do
    local x, y, npc = raw[i], raw[i + 1], raw[i + 2]
    if Int(x) and x <= 1000 and Int(y) and y <= 1000 and Int(npc) and npc > 0 then
      out = out or {}
      out[#out + 1], out[#out + 2], out[#out + 3] = x, y, npc
      if max and #out / 3 >= max then break end
    end
  end
  return out
end

-- Un farmeo del archivo, comprobado, o nil si no tiene la forma esperada
local function Farm(raw)
  if type(raw) ~= "table" then return nil end
  -- (negativo: mazmorra, farm-dungeons. farm-filters: Num no deja negativos y los farmeos de mazmorra
  -- de la comunidad se tiraban; ahora un entero distinto de 0)
  local m = raw.mapID
  if not (type(m) == "number" and m == math.floor(m) and m ~= 0 and math.abs(m) < 1e9 and ACTIVITY[raw.activity]) then return nil end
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
    -- (farm-dungeons) runs por hora y duración media de un run (s), solo en mazmorras
    runsPerHour = Num(raw.runsPerHour) and raw.runsPerHour > 0 and raw.runsPerHour or nil,
    runSeconds = Num(raw.runSeconds) and raw.runSeconds > 0 and raw.runSeconds or nil,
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
  -- `classes` (opcional, farm-filters): { { clase, farmeos } }; sin él, de las muestras
  f.classes = FarmData.ClassList(raw.classes, f.samples)
  -- `note` (opcional, farm-spot-note): la nota del admin del spot, un texto corto que sale
  -- como cita en el detalle. Sin espacios de más; vacía o que no es texto, nada
  if type(raw.note) == "string" then
    local note = raw.note:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if note ~= "" then f.note = note end
  end
  -- `group` y `groupName` (opcionales, farm-parent-groups): el farmeo padre dentro de la zona y
  -- actividad (sátiros y elementales de Felwood son dos spots) y su nombre. Clave en minúsculas,
  -- cifras y guiones; el nombre solo con clave
  if type(raw.group) == "string" and #raw.group <= 40 and raw.group:match("^[a-z0-9][a-z0-9%-]*$") then
    f.group = raw.group
    if type(raw.groupName) == "string" then
      local name = raw.groupName:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
      if name ~= "" then f.groupName = name end
    end
  end
  return f
end

-- Lo que hay: { state =, farms =, total =, more =, member =, ageDays =, stale = }
--   state "none":    no hay archivo (o no se entiende)
--         "update":  el archivo es de un formato más nuevo
--         "list":    hay farmeos (o ninguno)
-- Enlazar la app es compartir (align-core-decisions): el `sharing` del archivo ya no cambia nada.
-- (farm-perf, Bruno 12-20: «por qué hay problemas de rendimiento en el farmeo») Leer el archivo es
-- comprobar cada farmeo, muestra y muerte, y pintar la pestaña lo pedía unas 7 veces. Dentro de
-- FarmData.Batch se lee una sola vez (lo de dentro no cambia el archivo); fuera, cada vez, como antes.
-- Y lo que vale cada objeto (Farm.ItemValue), también una vez por lote
local batch -- nil: sin lote; false: lote sin leer aún; tabla: lo leído en el lote
function FarmData.Batch(fn, ...)
  if batch ~= nil then return fn(...) end
  batch = false
  ES.Farm.valueMemo = {}
  local res = { pcall(fn, ...) }
  batch = nil
  ES.Farm.valueMemo = nil
  if not res[1] then error(res[2], 0) end
  return unpack(res, 2)
end

-- (one-spot-per-dungeon) Varios farmeos del archivo que son el mismo spot, en uno. Las medias por hora,
-- según las horas de cada uno; los farmeos (samples), todos, del más reciente al más antiguo. Los
-- jugadores no se pueden sumar (serían los mismos): el mayor
local function Merge(list)
  local first = list[1]
  local out = { mapID = first.mapID, activity = first.activity, group = first.group, groupName = first.groupName,
    weekly = false, players = 0, sessions = 0, hours = 0, moneyPerHour = 0, items = {}, also = {}, samples = {}, classes = {} }
  for _, f in ipairs(list) do out.hours = out.hours + f.hours end
  local seen, items, classes, runs, runTime = {}, {}, {}, 0, 0
  local lootH, loots, crowdH, crowd, runH = 0, 0, 0, 0, 0
  for _, f in ipairs(list) do
    local w = out.hours > 0 and f.hours / out.hours or 1 / #list
    out.weekly = out.weekly or f.weekly
    out.players = math.max(out.players, f.players)
    out.sessions = out.sessions + f.sessions
    if f.minLevel then out.minLevel = math.min(out.minLevel or f.minLevel, f.minLevel) end
    if f.maxLevel then out.maxLevel = math.max(out.maxLevel or f.maxLevel, f.maxLevel) end
    out.moneyPerHour = out.moneyPerHour + f.moneyPerHour * w
    out.note = out.note or f.note
    out.groupName = out.groupName or f.groupName
    for _, it in ipairs(f.items) do
      if not items[it.itemID] then
        items[it.itemID] = { itemID = it.itemID, perHour = 0 }
        out.items[#out.items + 1] = items[it.itemID]
      end
      items[it.itemID].perHour = items[it.itemID].perHour + it.perHour * w
    end
    for npcID, n in pairs(f.mobs or {}) do
      out.mobs = out.mobs or {}
      out.mobs[npcID] = (out.mobs[npcID] or 0) + n * w
    end
    if f.lootsPerHour then lootH, loots = lootH + f.hours, loots + f.lootsPerHour * f.hours end
    if f.crowd then crowdH, crowd = crowdH + f.hours, crowd + f.crowd * f.hours end
    if f.runsPerHour then
      local n = f.runsPerHour * f.hours
      runH, runs, runTime = runH + f.hours, runs + n, runTime + n * (f.runSeconds or 3600 / f.runsPerHour)
    end
    for _, a in ipairs(f.also) do
      if not seen[a] then seen[a] = true out.also[#out.also + 1] = a end
    end
    for _, s in ipairs(f.samples) do out.samples[#out.samples + 1] = s end
    for _, c in ipairs(f.classes) do classes[#classes + 1] = c end
  end
  if lootH > 0 then out.lootsPerHour = loots / lootH end
  if crowdH > 0 then out.crowd = crowd / crowdH end
  if runs > 0 then out.runsPerHour, out.runSeconds = runs / runH, runTime / runs end
  local at = {}
  for i, s in ipairs(out.samples) do at[s] = i end
  table.sort(out.samples, function(a, b)
    if a.day ~= b.day then return a.day > b.day end
    return at[a] < at[b]
  end)
  out.classes = FarmData.ClassList(classes, {})
  return out
end

-- (one-spot-per-dungeon, Bruno 12-23: «una única de Zul'Farrak») Los farmeos del archivo, uno por spot
-- (Farm.SpotActivity): una mazmorra partida (un archivo de antes: por bicho o por actividad) es uno
-- solo, y matar y desollar a los mismos bichos de una zona, también. Lo que se hizo de verdad queda en
-- `also`. En el mundo abierto, dos de la misma zona, actividad y padre no se tocan (una app de antes
-- de los padres los manda así y son sitios distintos)
local function OnePerSpot(farms)
  local slots, byKey = {}, {}
  for _, f in ipairs(farms) do
    local act, real, dungeon = ES.Farm.SpotActivity(f.mapID, f.activity), f.activity, f.mapID < 0
    if dungeon then f.group, f.groupName = nil, nil end
    if act ~= real then
      local also = { real }
      for _, a in ipairs(f.also) do if a ~= act then also[#also + 1] = a end end
      -- (desollar o robar no es otra muerte: sus botines no son los del spot)
      f.activity, f.also, f.lootsPerHour = act, also, nil
    end
    local key = f.mapID .. ":" .. act .. ":" .. (f.group or "")
    byKey[key] = byKey[key] or {}
    local slot
    for _, x in ipairs(byKey[key]) do
      if not slot and (dungeon or not x.real[real]) then slot = x end
    end
    if not slot then
      slot = { list = {}, real = {} }
      table.insert(byKey[key], slot)
      slots[#slots + 1] = slot
    end
    slot.list[#slot.list + 1], slot.real[real] = f, true
  end
  local out = {}
  for i, x in ipairs(slots) do out[i] = #x.list > 1 and Merge(x.list) or x.list[1] end
  return out
end

-- ¿Lleva el spot esta actividad? La suya o, en los que juntan varias, las de `also`: todas en una
-- mazmorra y el desuello en los de bichos (spotHasActivity de la web)
function FarmData.SpotHasActivity(s, activity)
  if s.activity == activity then return true end
  if s.mapID > 0 and not (s.activity == "mobs" and activity == "skinning") then return false end
  for _, a in ipairs(s.also or {}) do if a == activity then return true end end
  return false
end

local ReadNow
function FarmData.Read()
  if batch then return batch end
  local out = ReadNow()
  if batch == false then batch = out end
  return out
end

ReadNow = function()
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
  local out = { farms = OnePerSpot(farms), member = raw.member == true }
  -- (los que faltan, contados antes de juntar)
  out.more = Num(raw.total) and math.max(raw.total - #farms, 0) or 0
  out.total = #out.farms + out.more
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
-- horas, redondeado): puede haber caído por suerte, así que se marca, pero SUMA en el oro por
-- hora (Bruno, 2026-12-19: el farmeo sale tal cual, idéntico en el addon y la web).
-- (rare-once, Bruno 12-19) Solo lo que salió una vez: con 5, un farmeo de 1 hora marcaba casi todo
FarmData.RARE_UNITS = 2

-- (rare-jackpot, Bruno 2026-12-20: «solo es el staff») Además de salir una sola vez, un raro tiene
-- que valer al menos esta parte del farmeo (la quinta): en un desuello de ~215 g/h, un bastón de
-- 186 g es raro; una capa de 20 platas que cayó una vez, no. Sin precio (valor 0) o con el farmeo a
-- 0, no es raro. Igual que RARE_SHARE de la web (Services spots.ts)
FarmData.RARE_SHARE = 0.2

-- ¿Vale lo bastante para ser raro? value y total en la misma unidad (por hora en un spot, total en
-- un farmeo). Igual que isJackpot de la web
function FarmData.IsJackpot(value, total)
  value, total = tonumber(value) or 0, tonumber(total) or 0
  return total > 0 and value > 0 and value >= FarmData.RARE_SHARE * total
end

-- Raro en un spot: salió una vez en todo el farmeo (perHour × horas) y su valor por hora
-- (Farm.ItemValue × perHour) es al menos RARE_SHARE de su oro por hora (total; por defecto
-- FarmData.PerHour(farm): en un bucle, pásalo calculado una vez).
-- En una mazmorra (mapID negativo, farm-dungeons) no hay raros: lo bueno cae poco por run y
-- es a lo que se va, así que cuenta todo, como en el widget (Bruno, 2026-12-19; igual en la web)
function FarmData.IsRare(farm, perHour, itemID, total)
  if farm and (tonumber(farm.mapID) or 0) < 0 then return false end
  local hours = farm and farm.hours or 0
  if not (hours > 0 and math.floor((perHour or 0) * hours + 0.5) < FarmData.RARE_UNITS) then return false end
  if not itemID then return false end
  total = total or FarmData.PerHour(farm)
  return FarmData.IsJackpot(ES.Farm.ItemValue(itemID) * (perHour or 0), total)
end

-- Un farmeo de la comunidad es «popular» con al menos POPULAR_SESSIONS sesiones y
-- POPULAR_HOURS horas en total; si no, «nuevo» o «probado» (farm-confidence-levels; antes
-- «orientativo» y «fiable»). Las dos cosas: tres sesiones de 5 minutos no bastan. Igual que
-- isPopular de la web (Services spots.ts).
FarmData.POPULAR_SESSIONS = 3
FarmData.POPULAR_HOURS = 2

function FarmData.Popular(farm)
  return (farm and farm.sessions or 0) >= FarmData.POPULAR_SESSIONS and (farm and farm.hours or 0) >= FarmData.POPULAR_HOURS
end

-- El medidor (farm-confidence-levels): 3 niveles, uno por segmento, y segmentos llenos = nivel
-- (nunca 3 sin ser popular): "new" (1 muestra o ninguna), "tested" (2, o 3 o más que aún no
-- suman POPULAR_HOURS) y "popular". Más cuántas sesiones y minutos faltan para «popular».
-- Igual que popularity() de la web.
function FarmData.Popularity(farm)
  local n = math.max(0, math.floor(farm and tonumber(farm.sessions) or 0))
  local h = math.max(0, farm and tonumber(farm.hours) or 0)
  -- Hacia arriba, sin que 1,9999 h dé «1 min» por coma flotante
  local minutes = math.ceil(math.floor((FarmData.POPULAR_HOURS - h) * 60 * 1000 + 0.5) / 1000)
  local popular = n >= FarmData.POPULAR_SESSIONS and h >= FarmData.POPULAR_HOURS
  local level = popular and "popular" or (n >= 2 and "tested" or "new")
  return {
    popular = popular,
    level = level,
    filled = popular and 3 or (n >= 2 and 2 or 1),
    missingSessions = math.max(0, FarmData.POPULAR_SESSIONS - n),
    missingMinutes = math.max(0, minutes),
  }
end

-- Cobre por hora de un farmeo de la comunidad con los precios del jugador (farm-median-latest-scan,
-- Bruno 12-19: «mediana en portada»): la MEDIANA de sus farmeos, cada uno con su dinero suelto por
-- hora y todos sus objetos por hora (raros incluidos); con un número par, la media de los dos del
-- medio. Sin farmeos, la media: dinero suelto y todos los objetos. Igual que la web (spots.ts
-- medianPerHour y toSpot)
-- (farm-qa-fixes 7) Lo de una muestra por hora sin redondear: lo que cayó ÷ la duración (`count`,
-- `money`); sin ellos (app de antes), el por hora redondeado a 0,1 que trae
function FarmData.SampleRate(s, it)
  local hours = (s.seconds or 0) / 3600
  if it then return (it.count and hours > 0) and it.count / hours or (it.perHour or 0) end
  return (s.money and hours > 0) and s.money / hours or (s.moneyPerHour or 0)
end

-- (farm-qa-fixes 5) ¿Raro en un farmeo suelto? Lo que el spot da por raro; lo que el spot no lista
-- (lo recorta a 15 objetos de 0,5/h o más) solo si cayó menos de RARE_UNITS veces (una sola) y
-- (rare-jackpot) su worth (precio × cantidad) es al menos RARE_SHARE de lo que dio ese farmeo
-- (total: dinero suelto + el worth de todos sus objetos). En mazmorras, nada
function FarmData.RunItemRare(farm, common, itemID, count, worth, total)
  if farm and (farm.mapID or 0) < 0 then return false end
  if common[itemID] then return false end
  if common[itemID] == false then return true end
  return math.floor((count or 0) + 0.5) < FarmData.RARE_UNITS -- (Math.round de la web)
    and FarmData.IsJackpot(worth, total)
end

-- (farm-addon-data-as-is, Bruno 12-19: «lo que llega del addon es sagrado… lo único dinámico, el
-- precio de la AH») Lo que vale una unidad en una muestra: con el precio de vendedor que mandó su
-- addon, el mayor entre la AH de hoy y ese (como unitWithSell de la web); sin él, Farm.ItemValue
function FarmData.SampleItemValue(s, itemID)
  local value, source, ah = ES.Farm.ItemValue(itemID)
  local own = s and s.sell and s.sell[itemID]
  if not own or source == "contents" then return value end
  ah = ah or 0
  return ah > own and ah or own
end

-- class (farm-filters): solo los farmeos de esa clase
function FarmData.MedianPerHour(farm, class)
  local vals = {}
  for _, s in ipairs(farm and farm.samples or {}) do
    if (s.seconds or 0) > 0 and (not class or s.class == class) then
      local v = FarmData.SampleRate(s)
      for _, it in ipairs(s.items or {}) do v = v + FarmData.SampleItemValue(s, it.itemID) * FarmData.SampleRate(s, it) end
      vals[#vals + 1] = v
    end
  end
  if #vals == 0 then return nil end
  table.sort(vals)
  local mid = (#vals + 1) / 2
  return (vals[math.floor(mid)] + vals[math.ceil(mid)]) / 2
end

function FarmData.PerHour(farm)
  local median = FarmData.MedianPerHour(farm)
  if median then return median end
  local v = farm.moneyPerHour or 0
  for _, it in ipairs(farm.items) do
    v = v + ES.Farm.ItemValue(it.itemID) * it.perHour
  end
  return v
end

-- Cobre por hora de los raros de un farmeo de la comunidad (cuánto de PerHour viene de ellos)
function FarmData.RarePerHour(farm, total)
  local v = 0
  total = total or FarmData.PerHour(farm)
  for _, it in ipairs(farm.items) do
    if FarmData.IsRare(farm, it.perHour, it.itemID, total) then v = v + ES.Farm.ItemValue(it.itemID) * it.perHour end
  end
  return v
end

---------------------------------------------------------------------------
-- Las muestras de un farmeo de la comunidad (farm-samples-in-addon), como la ficha de la
-- web (Services spots.ts: valueSamples, markOutliers, samplesRange, sortSamples, pageOf)
---------------------------------------------------------------------------
FarmData.OUTLIER_MIN = 4 -- desde cuántas muestras se buscan las que se salen de lo normal

-- Cuartil q (0–1) de una lista ordenada, interpolando
local function Quantile(sorted, q)
  local pos = (#sorted - 1) * q
  local lo, hi = math.floor(pos), math.ceil(pos)
  return sorted[lo + 1] + (sorted[hi + 1] - sorted[lo + 1]) * (pos - lo)
end

-- Las muestras valoradas con tus precios, como la media: dinero + todos los objetos. Cada una { index, day, level, seconds, perHour,
-- moneyPerHour, money, items = { { itemID, count, perHour, value, worth, rare } } del que más
-- vale al que menos, outlier }. Los objetos son todos los de la muestra (el botín real del
-- farmeo, farm-detail-runs); los raros (o que el farmeo no lista) van marcados y suman al
-- oro. `count` es lo que cayó en toda la sesión y `worth` lo que vale (farm-run-totals); sin
-- la cantidad en A3 (app de antes), por hora × duración. `money`: el dinero suelto total.
-- `perHourThen` (farm-best-run-then): lo que ganó su día en tu Casa de Subastas (con los
-- precios de entonces, del servidor), o nil si el archivo no lo trae
function FarmData.ValueSamples(farm)
  local ah = ES.RealmKey and ES:RealmKey()
  local common = {}
  local spotTotal = farm and farm.items and #farm.items > 0 and FarmData.PerHour(farm) or 0
  for _, it in ipairs(farm and farm.items or {}) do
    common[it.itemID] = not FarmData.IsRare(farm, it.perHour, it.itemID, spotTotal) -- (false: el spot lo da por raro)
  end
  local rows = {}
  for i, s in ipairs(farm and farm.samples or {}) do
    local items, loot = {}, 0
    local hours = s.seconds / 3600
    local money = s.money or math.floor(s.moneyPerHour * hours + 0.5)
    local total = money -- (rare-jackpot) lo que dio el farmeo: dinero suelto + el worth de todo
    for _, it in ipairs(s.items) do
      local price = FarmData.SampleItemValue(s, it.itemID)
      local rate = FarmData.SampleRate(s, it) -- (farm-qa-fixes 7) sin redondear
      local value = price * rate
      local count = it.count or math.floor(it.perHour * hours + 0.5)
      items[#items + 1] = { itemID = it.itemID, count = count, perHour = rate, value = value,
        worth = price * count }
      total = total + price * count
      loot = loot + value
    end
    -- Segunda pasada: con el total del farmeo, qué es raro
    for _, it in ipairs(items) do
      it.rare = FarmData.RunItemRare(farm, common, it.itemID, it.count, it.worth, total)
    end
    table.sort(items, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      if a.perHour ~= b.perHour then return a.perHour > b.perHour end
      return a.itemID < b.itemID
    end)
    rows[#rows + 1] = { index = i, day = s.day, level = s.level, seconds = s.seconds, moneyPerHour = s.moneyPerHour,
      money = s.money or math.floor(s.moneyPerHour * hours + 0.5),
      -- (farm-median-latest-scan: todo con el último escaneo; el de su día ya no se usa)
      perHourThen = nil,
      perHour = math.floor(FarmData.SampleRate(s) + loot + 0.5), items = items, outlier = false,
      sessionID = s.sessionID, -- (tus runs, Farm.SpotRuns: la sesión, para borrarla)
      kills = s.kills, -- (dónde mató, farm-run-kill-map; o nil)
      killed = s.killed, -- (cuántos bichos, farm-kill-counts; o nil)
      class = s.class, name = s.name } -- (la clase y el nombre de quien lo farmeó, farm-filters; o nil)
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

-- Lo mínimo que dura un farmeo para poder ser «el mejor» (elevate-farm-ui): 45 min
FarmData.BEST_MIN_SECONDS = 45 * 60

-- Los farmeos de un spot para el visor del detalle (farm-detail-runs):
--   { total, order, range, best (el oro por hora del mejor), bestRun (su fila), rows (todas, en orden) }
-- order: "gold" (por oro por hora, de más a menos; por defecto) o "date" (la más nueva
-- primero). El mejor (farm-best-run-then) es el que más ganó su día (`perHourThen`; sin él, el
-- de hoy), desempata el de hoy; su fila lleva `best` y `best` es lo que ganó su día (o hoy)
function FarmData.Runs(farm, order)
  order = order == "date" and "date" or "gold"
  local all = FarmData.ValueSamples(farm)
  local sorted = {}
  for i, r in ipairs(all) do sorted[i] = r end
  -- (index: la del archivo, de la más reciente a la más antigua; desempata)
  local function ByGold(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.day ~= b.day then return a.day > b.day end
    return a.index < b.index
  end
  -- El mejor farmeo, solo entre los de al menos BEST_MIN_SECONDS
  -- (elevate-farm-ui: un rato corto con suerte no es «el mejor»); si ninguno llega, no hay mejor
  local best
  for _, r in ipairs(all) do
    if (tonumber(r.seconds) or 0) >= FarmData.BEST_MIN_SECONDS then
      local score, top = r.perHourThen or r.perHour, best and (best.perHourThen or best.perHour)
      if not best or score > top or (score == top and ByGold(r, best)) then best = r end
    end
  end
  table.sort(sorted, ByGold)
  if best then best.best = true end
  if order == "date" then
    table.sort(sorted, function(a, b)
      if a.day ~= b.day then return a.day > b.day end
      return a.index < b.index
    end)
  end
  return { total = #all, order = order, range = FarmData.SamplesRange(all),
    best = best and (best.perHourThen or best.perHour), bestRun = best, rows = sorted }
end

-- Los farmeos conocidos de una zona, del que más rinde al que menos: los de la comunidad
-- que trae el archivo y los tuyos («Tus farmeos») con al menos un minuto. Cada uno:
-- { activity, source = "community" | "own", perHour, items = { { itemID, perHour } },
--   players, hours (comunidad), time (tuyos) }. Los objetos, del que más vale por hora
-- al que menos: es la lista de lo que cae en la zona
function FarmData.ZoneFarms(mapID)
  local out = {}
  if type(mapID) ~= "number" or mapID == 0 then return out end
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

-- El filtro de nivel por tramos (farm-level-range, como /farms?lvl= de la web, inRange de spots.ts):
-- 1-10, 11-20 … 51-60. Un spot de la comunidad vale si su rango de niveles (los de quienes lo
-- farmean) toca el tramo; sin niveles, vale
FarmData.MAX_LEVEL = 60
FarmData.BRACKETS = { { 1, 10 }, { 11, 20 }, { 21, 30 }, { 31, 40 }, { 41, 50 }, { 51, 60 } }
-- El tramo (su índice) en que cae un nivel
function FarmData.BracketOf(level)
  level = math.max(1, math.min(FarmData.MAX_LEVEL, math.floor(tonumber(level) or FarmData.MAX_LEVEL)))
  return math.ceil(level / 10)
end
function FarmData.InRange(f, lo, hi)
  local min = f and tonumber(f.minLevel)
  if not (lo and hi and min and min > 0) then return true end
  local max = math.max(min, tonumber(f.maxLevel) or min)
  return min <= hi and max >= lo
end


-- (farm-filters) Buscar un objeto: el texto en minúsculas y sin espacios de más, o nil con menos
-- de SEARCH_MIN letras (con una sola salen casi todos)
FarmData.SEARCH_MIN = 2
function FarmData.SearchText(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " "):lower()
  if #text < FarmData.SEARCH_MIN then return nil end
  return text
end

-- Si el nombre de un objeto contiene el texto buscado (ya de SearchText): en el idioma del addon y
-- en el del juego. Un objeto que el juego aún no tiene cargado no casa (se pide y vuelve a pintarse)
function FarmData.ItemMatches(itemID, text)
  if not text then return false end
  local names = { (ES:GetItemData(itemID)) }
  local raw = GetItemInfo and GetItemInfo(itemID)
  if raw then names[#names + 1] = raw end
  for _, name in ipairs(names) do
    if type(name) == "string" and name:lower():find(text, 1, true) then return true end
  end
  return false
end

-- (farm-zone-search, Bruno 12-20: «que al buscar la zona ya te salga») Si el nombre de la zona de un
-- spot contiene el texto buscado (ya de SearchText): el que sale en su tarjeta (idioma del juego) y,
-- en las mazmorras, el de Data/Dungeons.lua. Lo mismo que la web (/farms)
function FarmData.ZoneMatches(s, text)
  if not text or not s then return false end
  local names = { ES.Farm.ZoneName(s.mapID, s.own and s.own.zone) }
  local d = ES.Farm.Dungeon(s.mapID)
  if d and d.name then names[#names + 1] = d.name end
  for _, name in ipairs(names) do
    if type(name) == "string" and name:lower():find(text, 1, true) then return true end
  end
  return false
end

-- Los spots de farmeo para las tarjetas de la pestaña: uno por zona y actividad, con lo
-- de la comunidad y lo tuyo juntos. Cada uno:
--   { key, mapID, activity, perHour, ownPerHour, community (farmeo de Read), own (fila de
--     Farm.Zones), items = { { itemID, perHour, value, rare } } del que más vale por hora
--     al que menos (los raros al final), rarePerHour (cobre/h de los raros, ya dentro
--     de perHour), here (estás en esa zona), weekly, also (las otras actividades que se hacen
--     a la vez: de A3 `also` y de tus tramos; farm-cards-like-web), note (la nota del
--     admin del spot, de A3 `note`; farm-spot-note) }
-- opts.source: "community" (solo los de la comunidad: la vista Spots de farmeo), "own"
-- (solo los tuyos: Mis farmeos) o nada (los dos juntos).
-- opts.activity: solo esa actividad. Por oro por hora; la zona en la que estás, siempre
-- la primera. opts.range: { lo, hi } de niveles (InRange; los tuyos solos no se filtran)
-- (farm-filters) opts.class: solo los de la comunidad con farmeos de esa clase (classCount y oro por
-- hora, de los de esa clase); opts.place: "open" | "dungeon"; opts.search: texto del objeto o de la zona
-- (match = { [itemID] = true }, esos objetos primero). Cada spot de la comunidad lleva `classes`
function FarmData.Spots(opts)
  opts = opts or {}
  local community, own = opts.source ~= "own", opts.source ~= "community"
  local byKey, out = {}, {}
  -- Clave "mapID:actividad" o, con farmeo padre (farm-parent-groups), "mapID:actividad:padre"
  local zoneSpots = {}
  local function Spot(mapID, activity, group)
    local key = mapID .. ":" .. activity .. (group and (":" .. group) or "")
    local s = byKey[key]
    if not s then
      s = { key = key, mapID = mapID, activity = activity, group = group, items = {}, also = {}, dungeon = mapID < 0 or nil }
      byKey[key] = s
      out[#out + 1] = s
      local zk = mapID .. ":" .. activity
      zoneSpots[zk] = zoneSpots[zk] or {}
      table.insert(zoneSpots[zk], s)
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
  -- (farm-filters) opts.class: solo los farmeos con alguno de esa clase
  local class = FarmData.IsClass(opts.class) and opts.class or nil
  local function AddCommunity(i, f)
    local group = f.group
    -- Con una app de antes de los padres llegan varios de la misma zona y actividad sin `group`:
    -- cada uno en su tarjeta en vez de pisarse
    local plain = f.mapID .. ":" .. f.activity .. (group and (":" .. group) or "")
    if byKey[plain] and byKey[plain].community then group = (group or "") .. "#" .. i end
    local s = Spot(f.mapID, f.activity, group)
    s.community, s.weekly, s.note, s.groupName = f, f.weekly, f.note, f.groupName
    s.perHour = FarmData.PerHour(f)
    local total = s.perHour -- (rare-jackpot) el oro por hora del spot, para los raros (sin filtro de clase)
    s.classes = f.classes
    if class then
      -- (farm-filters) un spot de varias clases cuenta solo los farmeos de esa, con su mediana
      s.classCount = FarmData.ClassCount(f, class)
      s.perHour = FarmData.MedianPerHour(f, class) or s.perHour
    end
    AddAlso(s, f.also)
    -- (farm-sort-spots) el día de su farmeo más reciente, para ordenar por fecha
    for _, sample in ipairs(f.samples or {}) do
      if not s.recent or sample.day > s.recent then s.recent = sample.day end
    end
    local rare = FarmData.RarePerHour(f, total)
    s.rarePerHour = rare > 0 and rare or nil
    for _, it in ipairs(f.items) do AddItem(s, it.itemID, it.perHour, FarmData.IsRare(f, it.perHour, it.itemID, total)) end
  end
  for i, f in ipairs(community and FarmData.Read().farms or {}) do
    if not class or FarmData.ClassCount(f, class) > 0 then AddCommunity(i, f) end
  end
  for _, row in ipairs(own and ES.Farm.Zones() or {}) do
    if row.perHour and row.mapID and row.mapID ~= 0 then
      -- Lo tuyo va por zona y actividad: con un solo padre de la comunidad allí, en su tarjeta
      local zone = zoneSpots[row.mapID .. ":" .. row.activity]
      local s = (zone and #zone == 1) and zone[1] or Spot(row.mapID, row.activity)
      s.own, s.ownPerHour = row, row.perHour
      AddAlso(s, row.also)
      local at = row.recent
      if type(at) == "number" and (not s.recent or at > s.recent) then s.recent = at end
      s.perHour = s.perHour or row.perHour
      for itemID, n in pairs(row.items) do AddItem(s, itemID, n * 3600 / math.max(row.time, 1)) end
    end
  end
  local here = ES.Farm.PlayerMap()
  local kept = {}
  local search = FarmData.SearchText(opts.search)
  for _, s in ipairs(out) do
    s.here = here == s.mapID
    -- (farm-filters) los objetos buscados: s.match = { [itemID] = true }, o nil
    s.match = nil
    if search then
      for _, it in ipairs(s.items) do
        if FarmData.ItemMatches(it.itemID, search) then
          s.match = s.match or {}
          s.match[it.itemID] = true
        end
      end
    end
    local match = s.match
    table.sort(s.items, function(a, b)
      -- (farm-filters) el objeto buscado, primero
      if match and (match[a.itemID] or false) ~= (match[b.itemID] or false) then return match[a.itemID] == true end
      if (a.rare or false) ~= (b.rare or false) then return not a.rare end
      if a.value ~= b.value then return a.value > b.value end
      return a.itemID < b.itemID
    end)
    -- (farm-dungeons) «dungeon» no es una actividad: deja los spots de mazmorra (mapID negativo)
    local dungeon = (tonumber(s.mapID) or 0) < 0
    local actOk = not opts.activity or FarmData.SpotHasActivity(s, opts.activity) or (opts.activity == "dungeon" and dungeon)
    -- (farm-filters) el sitio: "open" (mundo abierto) o "dungeon" (mazmorras)
    local placeOk = (opts.place ~= "open" or not dungeon) and (opts.place ~= "dungeon" or dungeon)
    -- (farm-zone-search) buscar vale también por el nombre de la zona: el spot entero, sin marcar objetos
    if actOk and placeOk and (not search or match or FarmData.ZoneMatches(s, search))
      and (not s.community or not opts.range or FarmData.InRange(s.community, opts.range[1], opts.range[2])) then
      kept[#kept + 1] = s
    end
  end
  -- (farm-sort-spots, Bruno 12-17) opts.sort = "recent": el farmeo más reciente primero (los que no
  -- tienen fecha, al final); si no, el que más oro da por hora, con tu zona delante
  local recent = opts.sort == "recent"
  table.sort(kept, function(a, b)
    if recent then
      if (a.recent or 0) ~= (b.recent or 0) then return (a.recent or 0) > (b.recent or 0) end
    elseif a.here ~= b.here then return a.here end
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.mapID ~= b.mapID then return a.mapID < b.mapID end
    if a.activity ~= b.activity then return a.activity < b.activity end
    return a.key < b.key
  end)
  return kept
end

-- El spot de una clave ("mapID:actividad" o "mapID:actividad:padre"), con lo de la comunidad y lo
-- tuyo juntos, o nil
function FarmData.Spot(key)
  local spots = FarmData.Spots()
  for _, s in ipairs(spots) do
    if s.key == key then return s end
  end
  -- (one-spot-per-dungeon) una clave de antes («-209:pickpocket:x», «1449:skinning:devilsaur»)
  local mapID, act, group = tostring(key):match("^(%-?%d+):(%a+)(.*)$")
  if not mapID then return nil end
  local now = mapID .. ":" .. ES.Farm.SpotActivity(mapID, act) .. (tonumber(mapID) < 0 and "" or group)
  for _, s in ipairs(now ~= key and spots or {}) do
    if s.key == now then return s end
  end
  return nil
end

---------------------------------------------------------------------------
-- Dónde salen los bichos y los nodos de un spot (Data/FarmSpawns.lua, de QuestieDB):
-- para el mapa grande de la vista de detalle
---------------------------------------------------------------------------
-- Qué se mira de cada actividad: "npc" (criaturas), "obj" (vetas y hierbas), "pool" (bancos
-- de pesca, Data/FishingPools.lua; map-every-farm) o nil (cofres: no hay de dónde sacarlo)
local SPAWN_KIND = { mobs = "npc", skinning = "npc", pickpocket = "npc", mining = "obj", herbalism = "obj",
  fishing = "pool" }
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

-- (dungeon-npc-names, Bruno 12-19: en Maraudon salía «#12201») El nombre de una criatura en el
-- idioma del addon: el traducido (Data/NpcNames_<idioma>.lua) o el inglés de FarmSpawns; si
-- FarmSpawns no la tiene (las de mazmorra), el inglés de QuestieDB (Data/NpcNames_enUS.lua,
-- como npc-names-en.json de la web); si nada, «#id»
local extraNpcs -- { [npcID] = nombre inglés }, convertido de la cadena la primera vez que hace falta
function FarmData.NpcName(id, english)
  local name = ES:NpcName(id, english)
  if name then return name end
  if not extraNpcs then
    extraNpcs = {}
    local raw = ES.Data and ES.Data.NpcNamesEn
    for n, s in (type(raw) == "string" and raw or ""):gmatch("N(%d+)=([^\r\n]*)") do extraNpcs[tonumber(n)] = s end
  end
  return extraNpcs[id] or ("#" .. id)
end

-- Una criatura de FarmSpawns en cualquier zona (para el nombre y los niveles de un bicho
-- que no tiene sitios en la del spot)
local function AnyNpc(spawns, id)
  for _, zone in pairs(spawns) do
    local e = type(zone) == "table" and type(zone.npc) == "table" and zone.npc[id]
    if type(e) == "table" then return e end
  end
end

-- Los bancos de pesca de la zona (Data/FishingPools.lua): todos, los que dan algo de lo que
-- cae primero (con eso en `items`); en aguas abiertas ninguno lo da y se ven igual, como
-- «dónde hay agua de pesca». Del mismo formato que los nodos de SpotMobs
local function SpotPools(mapID, itemIDs)
  local data = ES.Data or {}
  local fp = type(data.FishingPools) == "table" and data.FishingPools or {}
  local zone = type(fp.zones) == "table" and fp.zones[mapID]
  local out = {}
  if type(zone) ~= "table" then zone = {} end
  local names = type(fp.names) == "table" and fp.names or {}
  local loot = type(fp.loot) == "table" and fp.loot or {}
  for id, raw in pairs(zone) do
    local points = Points(raw)
    if #points > 0 then
      local gives = {}
      for _, it in ipairs(type(loot[id]) == "table" and loot[id] or {}) do gives[it] = true end
      local mob = { id = id, kind = "pool", name = names[id] or ("#" .. id), minLevel = 0, maxLevel = 0,
        points = points, items = {} }
      for _, itemID in ipairs(itemIDs or {}) do
        if gives[itemID] then mob.items[#mob.items + 1] = itemID end
      end
      out[#out + 1] = mob
    end
  end
  table.sort(out, function(a, b)
    if #a.items ~= #b.items then return #a.items > #b.items end
    if #a.points ~= #b.points then return #a.points > #b.points end
    return a.id < b.id
  end)
  -- Ningún banco conocido da lo que cae (aguas abiertas, o bancos sin sitios en los datos):
  -- el agua de pesca aproximada de la zona (water, sacada de su mapa), la primera
  local water = type(fp.water) == "table" and Points(fp.water[mapID]) or {}
  if #water > 0 and not (out[1] and #out[1].items > 0) then
    table.insert(out, 1, { id = 0, kind = "pool", name = ES.L and ES.L["Zona de pesca"] or "Zona de pesca", minLevel = 0, maxLevel = 0,
      points = water, items = {}, water = true })
  end
  return out
end

-- Los bichos o nodos de un spot:
--   * Vetas y hierbas (minería, herboristería): las de la zona que dan algo de lo que cae.
--     Las del mismo nombre (Blindweed 142143 y 657400 de Forever), en una sola fila con
--     todos sus sitios (map-every-farm).
--   * Pesca: los bancos de la zona (SpotPools).
--   * Criaturas (bichos, desuello, robar): solo las que despojaste allí, `killed` =
--     Farm.SpotKills ({ [npcID] = despojos }; sin él, ninguna). Con sus sitios en la zona
--     si FarmSpawns los tiene; si no, sin sitios.
-- { { id, kind, name, minLevel, maxLevel, points = { x1, y1, x2, y2, ... }, items = { itemID },
-- kills } }: las criaturas, de la más despojada a la que menos; los nodos, los que dan más
-- objetos del spot primero. itemIDs: lo que cae, del que más vale al que menos (el orden
-- de `items` de cada uno)
function FarmData.SpotMobs(mapID, activity, itemIDs, killed)
  local kind = SPAWN_KIND[activity]
  if kind == "pool" then return SpotPools(mapID, itemIDs) end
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
      -- (dungeon-npc-names) sin FarmSpawns (las de mazmorra), el nombre de QuestieDB: Data/NpcNames_*.lua
      local mob = { id = id, kind = kind, name = FarmData.NpcName(id, type(e) == "table" and e[1] or nil),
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
  -- (byID: por nombre; seen: los nodos ya sumados)
  local seen = {}
  for _, itemID in ipairs(itemIDs or {}) do
    local d = drops[itemID]
    for _, id in ipairs(type(d) == "table" and d[kind] or {}) do
      local e = list[id]
      if type(e) == "table" then
        local mob = byID[e[1]]
        if not mob then
          mob = { id = id, kind = kind, name = e[1], minLevel = e[2] or 0, maxLevel = e[3] or 0, points = {}, items = {} }
          byID[e[1]] = mob
          out[#out + 1] = mob
        end
        if not seen[id] then
          seen[id] = true
          for _, v in ipairs(Points(e[4])) do mob.points[#mob.points + 1] = v end
        end
        local has = false
        for _, x in ipairs(mob.items) do if x == itemID then has = true break end end
        if not has then mob.items[#mob.items + 1] = itemID end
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

---------------------------------------------------------------------------
-- Zona aproximada de un farmeo sin muertes guardadas (farm-run-kill-map, Bruno 12-18): en
-- vez de todos los sitios de aparición de la zona, los `n` más cercanos al sitio más
-- denso (el que tiene más sitios a APPROX_RADIUS). Como approxKills de la web (spots.ts)
---------------------------------------------------------------------------
FarmData.APPROX_RADIUS = 0.08 -- en anchos del mapa (el alto mide 2/3)
FarmData.APPROX_MIN, FarmData.APPROX_MAX = 6, 60
FarmData.APPROX_LOOTS_PER_HOUR = 30 -- sin despojos por hora del spot

-- Cuántas muertes pintar: horas × despojos por hora, entre APPROX_MIN y APPROX_MAX
function FarmData.ApproxCount(seconds, lootsPerHour)
  local lph = (Num(lootsPerHour) and lootsPerHour > 0) and lootsPerHour or FarmData.APPROX_LOOTS_PER_HOUR
  local n = math.floor((tonumber(seconds) or 0) / 3600 * lph + 0.5)
  return math.max(FarmData.APPROX_MIN, math.min(FarmData.APPROX_MAX, n))
end

-- points: { { x, y, ... }, ... } (de 0 a 1). Devuelve los índices elegidos, en orden
function FarmData.ApproxPick(points, n)
  local count = #points
  if count <= n then
    local all = {}
    for i = 1, count do all[i] = i end
    return all
  end
  local r2 = FarmData.APPROX_RADIUS * FarmData.APPROX_RADIUS
  local function D2(a, b)
    local dx, dy = a.x - b.x, (a.y - b.y) * 2 / 3
    return dx * dx + dy * dy
  end
  local best, bestN = 1, -1
  for i = 1, count do
    local near = 0
    for j = 1, count do
      if D2(points[i], points[j]) <= r2 then near = near + 1 end
    end
    if near > bestN then best, bestN = i, near end
  end
  local order = {}
  for i = 1, count do order[i] = { i = i, d = D2(points[best], points[i]) } end
  table.sort(order, function(a, b)
    if a.d ~= b.d then return a.d < b.d end
    return a.i < b.i
  end)
  local out = {}
  for k = 1, n do out[k] = order[k].i end
  table.sort(out)
  return out
end

-- % aproximado de que salga un objeto en cada despojo: unidades por despojo × 100 (hasta
-- 100), o nil si no se sabe
function FarmData.DropPct(units, loots)
  if not (Num(units) and Num(loots) and loots > 0) then return nil end
  return math.min(100, units / loots * 100)
end
