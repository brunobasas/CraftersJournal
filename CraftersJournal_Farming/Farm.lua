local ES = CraftersJournal -- (el núcleo, Core.lua: este es otro addon, split-farming-module)

---------------------------------------------------------------------------
-- Farmeo: graba sesiones de farmeo (Start / Stop; sin pausa) y apunta cada
-- botín en su actividad (mobs, skinning, pickpocket, mining, herbalism, fishing,
-- chests) y en el tramo de su zona. Lo guardado (CraftersJournalDB.farm) es el
-- formato A1 que lee la app de Windows: ver docs/FARM_FORMATS.md. Si cambia algo de
-- lo que se guarda en `sessions`, cambia allí y sube Farm.FORMAT.
--
--   * La actividad sale del origen del botín (GetLootSourceInfo) y del último hechizo
--     de recolección del jugador, por id: no depende del idioma.
--   * Solo cuenta lo que entra en las bolsas: LOOT_READY apunta lo que hay en la
--     ventana como pendiente y el chat de botín propio lo confirma.
--   * No se guardan valores en oro: se calculan con los precios del último escaneo.
--   * Sin sesión en marcha no se escucha el botín, el dinero ni el chat.
--     (El aviso de zona de farmeo de FarmUI.lua sí mira la zona al cambiar de zona.)
---------------------------------------------------------------------------
local Farm = {}
ES.Farm = Farm

Farm.FORMAT = 1          -- versión del formato A1 (farm.v)
Farm.MAX_SESSIONS = 500  -- sesiones paradas que se guardan; las demás, a `totals`
Farm.SPELL_WINDOW = 10   -- s que vale el último hechizo de recolección
Farm.PENDING_TTL = 5     -- s tras cerrar la ventana de botín en que aún vale el chat
Farm.ITEM_USE_WINDOW = 3 -- s en que un botín sin origen claro se toma por abrir algo de las bolsas (farm-only-own-loot)
Farm.MIN_RATE_TIME = 60  -- con menos tiempo en marcha no hay oro por hora
-- (farm-min-session, Bruno 12-19) una sesión de menos de 10 min no cuenta en ningún farmeo (como
-- MIN_FARM_SESSION_SECONDS de la web): con tan poco tiempo el oro por hora no dice nada
Farm.MIN_FARM_SESSION = 600
Farm.AH_CUT = 0.05       -- comisión de la AH al vender

Farm.ACTIVITIES = { "mobs", "skinning", "pickpocket", "mining", "herbalism", "fishing", "chests" }

-- Hechizos de recolección por id (todos los rangos). Son los de Classic: en Forever
-- están POR COMPROBAR en el juego (add-farming-tab, tarea 1.1, con /cj sonda)
Farm.GATHER_SPELLS = {
  [2575] = "mining", [2576] = "mining", [3564] = "mining", [10248] = "mining",
  [2366] = "herbalism", [2368] = "herbalism", [3570] = "herbalism", [11993] = "herbalism",
  [8613] = "skinning", [8617] = "skinning", [8618] = "skinning", [10768] = "skinning",
  [921] = "pickpocket",
}

-- (farm-only-own-loot) Hechizos que abren un botín de un objeto de las bolsas: Desencantar y
-- Forzar cerradura. Su botín no es farmeo aunque el juego no diga de dónde viene
Farm.ITEM_LOOT_SPELLS = { [13262] = true, [1804] = true }

local frame = CreateFrame("Frame")
-- (PLAYER_ENTERING_WORLD: al entrar o salir de una mazmorra hay pantalla de carga; farm-dungeons)
-- (CHAT_MSG_SYSTEM: los reinicios de instancia, farm-dungeon-resets)
local LOOT_EVENTS = { "LOOT_READY", "LOOT_CLOSED", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD",
  "CHAT_MSG_SYSTEM" }
local listening = false
local lastSpell           -- { act =, at = GetTime() }: el último hechizo de recolección
local window              -- la ventana de botín abierta: { closed =, group =, counted = {} }
local pending = {}        -- [itemID] = { { act =, qty =, win = }, ... }
local pendingMoney = {}   -- { { act = | false, win = }, ... }
local lastItemUse         -- GetTime() del último objeto de las bolsas abierto o desencantado (farm-only-own-loot)

local function Now() return (GetServerTime and GetServerTime()) or time() end
local function Clock() return (GetTime and GetTime()) or time() end

---------------------------------------------------------------------------
-- Lo guardado
---------------------------------------------------------------------------
-- CraftersJournalDB.farm, con su forma arreglada si viene rota o de otra versión.
-- Con Farmeo apagado (ES.FarmEnabled, Core.lua) no hay nada: ni se crea ni se lee, y
-- sin sesión no se escucha ningún evento
function Farm.DB()
  local db = ES.db
  if not db or not ES.FarmEnabled() then return nil end
  local farm = db.farm
  if type(farm) ~= "table" then farm = {} db.farm = farm end
  farm.v = Farm.FORMAT
  if type(farm.sessions) ~= "table" then farm.sessions = {} end
  if type(farm.totals) ~= "table" then farm.totals = {} end
  if farm.current ~= nil and (type(farm.current) ~= "table" or type(farm.current.segs) ~= "table") then farm.current = nil end
  return farm
end

function Farm.Current()
  local farm = Farm.DB()
  return farm and farm.current or nil
end

-- "running" o nil (sin sesión); ya no hay pausa (remove-farm-pause)
function Farm.State()
  local cur = Farm.Current()
  if not cur then return nil end
  return "running"
end

---------------------------------------------------------------------------
-- Zona: el mapa del jugador en el nivel de zona (uiMapID) y su nombre para mostrar
---------------------------------------------------------------------------
local MAPTYPE_ZONE, MAPTYPE_DUNGEON, MAPTYPE_ORPHAN = 3, 4, 6

-- (farm-dungeons) Dentro de una mazmorra o banda, Forever no tiene mapa (ningún UiMap de
-- tipo 4: GetBestMapForUnit da nil). El tramo va con mapID = -instanceID (el 8.º valor de
-- GetInstanceInfo; Zul'Farrak = 209 → -209) y el nombre de la instancia. Los campos de
-- batalla y arenas no: ahí no se farmea
local function PlayerInstance()
  if not (IsInInstance and GetInstanceInfo) then return nil end
  local inside, kind = IsInInstance()
  if not inside or (kind ~= "party" and kind ~= "raid") then return nil end
  local ok, name, _, _, _, _, _, _, iid = pcall(GetInstanceInfo)
  if not (ok and type(iid) == "number" and iid > 0) then return nil end
  return -iid, type(name) == "string" and name or nil
end

function Farm.PlayerMap()
  local dungeon, dungeonName = PlayerInstance()
  if dungeon then
    if not dungeonName or dungeonName == "" then dungeonName = Farm.ZoneName(dungeon) end
    return dungeon, dungeonName, true
  end
  local C = C_Map
  local id = C and C.GetBestMapForUnit and C.GetBestMapForUnit("player")
  local name
  if id and C.GetMapInfo then
    for _ = 1, 10 do
      local info = C.GetMapInfo(id)
      if not info then break end
      name = info.name
      local t = info.mapType
      if t == nil or t <= MAPTYPE_ZONE or t == MAPTYPE_DUNGEON or t == MAPTYPE_ORPHAN then break end
      if not info.parentMapID or info.parentMapID == 0 then break end
      id = info.parentMapID
    end
  end
  if type(name) ~= "string" or name == "" then name = GetRealZoneText and GetRealZoneText() or nil end
  local instance = IsInInstance and IsInInstance() and true or false
  return type(id) == "number" and id or 0, name or "", instance
end

-- El nombre de una zona por su mapa, en el idioma del juego (o lo guardado)
function Farm.ZoneName(mapID, saved)
  if type(mapID) == "number" and mapID < 0 then
    -- (farm-dungeons) una mazmorra: su nombre en el idioma del juego, o el de Data/Dungeons.lua
    local name = GetRealZoneText and GetRealZoneText(-mapID)
    if type(name) == "string" and name ~= "" then return name end
    if type(saved) == "string" and saved ~= "" then return saved end
    local d = Farm.Dungeon(mapID)
    return d and d.name or ("#" .. tostring(mapID))
  end
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
  if info and type(info.name) == "string" and info.name ~= "" then return info.name end
  if type(saved) == "string" and saved ~= "" then return saved end
  return "#" .. tostring(mapID)
end

-- (farm-dungeons) La mazmorra de un mapID negativo (Data/Dungeons.lua): { name, map, x, y },
-- con la entrada en el mapa `map` de la zona de fuera; o nil
function Farm.Dungeon(mapID)
  if type(mapID) ~= "number" or mapID >= 0 then return nil end
  local all = ES.Data and ES.Data.Dungeons
  local d = type(all) == "table" and all[-mapID]
  return type(d) == "table" and d or nil
end

local function SegFor(cur, mapID, zone, instance)
  for _, seg in ipairs(cur.segs) do
    if seg.mapID == mapID then return seg end
  end
  local seg = { mapID = mapID, zone = zone or "", time = 0, instance = instance and true or false, group = false, acts = {} }
  if mapID < 0 then seg.runs = 0 end
  cur.segs[#cur.segs + 1] = seg
  return seg
end

-- (farm-dungeons) Runs de una mazmorra: cada vez que se entra cuenta uno. El tiempo fuera
-- (salir, reiniciar, esperar el límite de 5 por hora) se apunta en cur.outside = { mapID de
-- la mazmorra, time, segs = { [mapID] = s } } y, si se vuelve a la misma mazmorra sin haber
-- despojado nada fuera y antes de OUTSIDE_MAX, pasa al tramo de la mazmorra: el oro por hora
-- de la mazmorra cuenta todo el tiempo que cuesta
Farm.OUTSIDE_MAX = 65 * 60

-- (farm-dungeon-resets, Bruno 12-18) El límite de 5 instancias por hora y los reinicios, para el
-- panel dentro de una mazmorra. Va en ES.db.dungeonLock (no en A1: la app no lo lee):
--   entries = { hora, ... } las entradas a una instancia nueva de la última hora,
--   last = { [instanceID] = hora } la última entrada a cada mazmorra (un reinicio lo vacía),
--   resets = { session = id de la sesión, n = reinicios en ella }
-- Una entrada cuenta para el límite si es a una instancia nueva: la primera vez, tras un
-- reinicio o si la última fue hace más de una hora (la de antes ya se cerró)
Farm.INSTANCE_LIMIT = 5
Farm.INSTANCE_WINDOW = 3600

function Farm.DungeonLock()
  local db = ES.db
  if not db then return nil end
  local lock = db.dungeonLock
  if type(lock) ~= "table" then lock = {} db.dungeonLock = lock end
  if type(lock.entries) ~= "table" then lock.entries = {} end
  if type(lock.last) ~= "table" then lock.last = {} end
  if type(lock.resets) ~= "table" then lock.resets = {} end
  -- (solo las de la última hora)
  local now, keep = Now(), {}
  for _, t in ipairs(lock.entries) do
    if type(t) == "number" and now - t < Farm.INSTANCE_WINDOW then keep[#keep + 1] = t end
  end
  lock.entries = keep
  return lock
end

local function NoteDungeonEntry(iid)
  local lock = Farm.DungeonLock()
  if not lock then return end
  local now, last = Now(), lock.last[iid]
  if type(last) ~= "number" or now - last >= Farm.INSTANCE_WINDOW then
    lock.entries[#lock.entries + 1] = now
  end
  lock.last[iid] = now
end

-- Un reinicio de instancias (el mensaje del juego INSTANCE_RESET_SUCCESS, «X has been reset.»):
-- la próxima entrada es a una instancia nueva, y suma a los reinicios de la sesión
local function OnSystemMessage(msg)
  local fmt = INSTANCE_RESET_SUCCESS
  if type(msg) ~= "string" or type(fmt) ~= "string" then return end
  local pattern = "^" .. fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", ".+") .. "$"
  if not msg:find(pattern) then return end
  local lock = Farm.DungeonLock()
  if not lock then return end
  lock.last = {}
  local cur = Farm.Current()
  if cur then
    if lock.resets.session ~= cur.id then lock.resets = { session = cur.id, n = 0 } end
    lock.resets.n = (lock.resets.n or 0) + 1
  end
end

-- Lo del panel dentro de una mazmorra: { resets (de la sesión en marcha), used (entradas de la
-- última hora), limit, freeIn (segundos hasta que sale la más vieja, con el límite lleno) } o
-- nil fuera de mazmorra o sin sesión
function Farm.DungeonStatus()
  local cur = Farm.Current()
  if not cur then return nil end
  local id = PlayerInstance()
  if not id then return nil end
  local lock = Farm.DungeonLock()
  if not lock then return nil end
  local used = #lock.entries
  local freeIn
  if used >= Farm.INSTANCE_LIMIT then
    local oldest = math.huge
    for _, t in ipairs(lock.entries) do oldest = math.min(oldest, t) end
    freeIn = math.max(0, oldest + Farm.INSTANCE_WINDOW - Now())
  end
  return { resets = lock.resets.session == cur.id and (lock.resets.n or 0) or 0, used = used,
    limit = Farm.INSTANCE_LIMIT, freeIn = freeIn }
end

local function EnterMap(cur, prev, id, zone, instance)
  cur.mapID = id
  local seg = SegFor(cur, id, zone, instance)
  if id < 0 and id ~= prev then
    NoteDungeonEntry(-id)
    seg.runs = (seg.runs or 0) + 1
    local out = cur.outside
    if out and out.mapID == id and out.time <= Farm.OUTSIDE_MAX then
      for _, s in ipairs(cur.segs) do
        local t = out.segs[s.mapID]
        if t and s ~= seg then
          t = math.min(t, s.time or 0)
          s.time = (s.time or 0) - t
          seg.time = seg.time + t
        end
      end
    end
    cur.outside = nil
  elseif type(prev) == "number" and prev < 0 and id >= 0 then
    cur.outside = { mapID = prev, time = 0, segs = {} }
  end
  return seg
end

local function CurrentSeg(cur)
  if cur.mapID == nil then
    local id, zone, instance = Farm.PlayerMap()
    return EnterMap(cur, nil, id, zone, instance)
  end
  return SegFor(cur, cur.mapID)
end

---------------------------------------------------------------------------
-- Tiempo: solo cuenta en marcha. `mark` es la hora del servidor hasta la que ya está
-- contado; al salir o recargar se cuenta hasta ahí y al volver se empieza de nuevo
---------------------------------------------------------------------------
local function Tick(cur)
  if not (cur and cur.running) then return end
  local now = Now()
  if cur.mark then
    local dt = now - cur.mark
    if dt > 0 then
      local seg = CurrentSeg(cur)
      seg.time = seg.time + dt
      local out = cur.outside -- (farm-dungeons: el tiempo fuera de la mazmorra)
      if out and seg.mapID >= 0 then
        out.time = out.time + dt
        out.segs[seg.mapID] = (out.segs[seg.mapID] or 0) + dt
      end
    end
  end
  cur.mark = now
end

-- Segundos en marcha de una sesión (la de ahora, al día)
function Farm.Elapsed(session)
  if not session then return 0 end
  if session == Farm.Current() then Tick(session) end
  local t = 0
  for _, seg in ipairs(session.segs) do t = t + (seg.time or 0) end
  return t
end

---------------------------------------------------------------------------
-- Eventos: solo con la sesión en marcha
---------------------------------------------------------------------------
local pathTicker -- (el reloj del recorrido: Farm.SamplePath cada Farm.PATH_EVERY s)

---------------------------------------------------------------------------
-- (farm-only-own-loot) Abrir algo de las bolsas (una almeja o una caja compradas, una caja
-- del correo) o desencantar abre una ventana de botín. Si el juego dice de dónde viene
-- (GUID "Item-") ya no cuenta; pero en mazmorras el GUID es secreto y a veces no viene: sin
-- esto ese botín contaba como de un bicho. Se apunta cuándo usas un objeto de las bolsas
-- que tiene botín, y el botín sin origen de los ITEM_USE_WINDOW s siguientes no cuenta
---------------------------------------------------------------------------
local function OpensLoot(bag, slot)
  local C = C_Container
  if C and C.GetContainerItemInfo then
    local ok, info = pcall(C.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" and info.hasLoot ~= nil then return info.hasLoot and true or false end
  elseif GetContainerItemInfo then
    local ok, _, _, _, _, _, lootable = pcall(GetContainerItemInfo, bag, slot)
    if ok and lootable ~= nil then return lootable and true or false end
  end
  return true -- (sin saberlo: mejor no contar que contar de más)
end

function Farm.OnItemUse(bag, slot)
  if not listening then return end
  if OpensLoot(bag, slot) then lastItemUse = Clock() end
end

local hookedItemUse
function Farm.HookItemUse()
  if hookedItemUse or not hooksecurefunc then return end
  hookedItemUse = true
  if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot) Farm.OnItemUse(bag, slot) end)
  end
  if UseContainerItem then
    hooksecurefunc("UseContainerItem", function(bag, slot) Farm.OnItemUse(bag, slot) end)
  end
end
function Farm.ResetItemUseHook() hookedItemUse = nil end -- (pruebas)

local function Listen(on)
  if on == listening then return end
  listening = on
  if on then
    for _, e in ipairs(LOOT_EVENTS) do ES.SafeRegister(frame, e) end
    Farm.HookItemUse()
    if not (frame.RegisterUnitEvent and pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")) then
      ES.SafeRegister(frame, "UNIT_SPELLCAST_SUCCEEDED")
    end
    if C_Timer and C_Timer.NewTicker then
      pathTicker = C_Timer.NewTicker(Farm.PATH_EVERY, function() Farm.SamplePath() end)
    end
    Farm.SamplePath()
  else
    for _, e in ipairs(LOOT_EVENTS) do frame:UnregisterEvent(e) end
    frame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    lastSpell, window, pending, pendingMoney, lastItemUse = nil, nil, {}, {}, nil
    if pathTicker then pathTicker:Cancel() pathTicker = nil end
  end
end
function Farm.Listening() return listening end

local function Changed()
  if ES.FarmChanged then pcall(ES.FarmChanged) end
end

---------------------------------------------------------------------------
-- El recorrido: por dónde anda el jugador con la sesión en marcha, para la línea del
-- mapa de la vista de detalle (FarmUI.lua). Solo en local, fuera de `farm` (lo que sube
-- la app no lo lleva): ES.db.farmPaths[id de la sesión] = { [mapID] = { x1, y1, x2, y2,
-- ..., every = n } }, de 0 a 1 con 3 decimales. Un punto cada PATH_EVERY × every s si se
-- ha movido PATH_MIN_MOVE; con PATH_MAX puntos en un mapa sale uno de cada dos y `every`
-- se dobla. Se borra con su sesión (al borrarla, al salir de las 500 o si no se guarda)
---------------------------------------------------------------------------
Farm.PATH_EVERY = 5
Farm.PATH_MAX = 400
Farm.PATH_MIN_MOVE = 0.003

local pathTicks = 0

local function Round3(v) return math.floor(v * 1000 + 0.5) / 1000 end

-- Los puntos de una sesión en un mapa ({ x1, y1, ... }) o nil
function Farm.Path(sessionID, mapID)
  local all = ES.db and ES.db.farmPaths
  local s = type(all) == "table" and all[sessionID]
  local p = type(s) == "table" and s[mapID]
  return type(p) == "table" and p or nil
end

local function DropPath(id)
  local all = ES.db and ES.db.farmPaths
  if type(all) ~= "table" then return end
  if id ~= nil then all[id] = nil end
  if next(all) == nil then ES.db.farmPaths = nil end
end

-- Fuera los recorridos de sesiones que ya no están (ni en marcha ni guardadas)
local function CleanPaths(farm)
  local all = ES.db and ES.db.farmPaths
  if all == nil then return end
  if type(all) ~= "table" then ES.db.farmPaths = nil return end
  local keep = {}
  if farm.current then keep[farm.current.id or false] = true end
  for _, s in ipairs(farm.sessions) do if type(s) == "table" and s.id then keep[s.id] = true end end
  for id in pairs(all) do if not keep[id] then all[id] = nil end end
  DropPath(nil)
end

-- Apunta dónde está el jugador (lo llama el reloj del recorrido). true si apuntó
function Farm.SamplePath()
  local cur = Farm.Current()
  if not (cur and cur.running and cur.id and type(cur.mapID) == "number" and cur.mapID > 0) then return false end
  pathTicks = pathTicks + 1
  local paths = ES.db.farmPaths
  local s = type(paths) == "table" and paths[cur.id]
  local p = type(s) == "table" and s[cur.mapID]
  local every = type(p) == "table" and tonumber(p.every) or 1
  if every > 1 and pathTicks % every ~= 0 then return false end
  local C = C_Map
  local pos = C and C.GetPlayerMapPosition and C.GetPlayerMapPosition(cur.mapID, "player")
  local x, y
  if type(pos) == "table" then
    if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
  end
  if not (type(x) == "number" and type(y) == "number" and x > 0 and y > 0 and x <= 1 and y <= 1) then return false end
  x, y = Round3(x), Round3(y)
  local n = type(p) == "table" and #p or 0
  if n >= 2 then
    local dx, dy = x - p[n - 1], y - p[n]
    if dx * dx + dy * dy < Farm.PATH_MIN_MOVE * Farm.PATH_MIN_MOVE then return false end
  end
  if type(paths) ~= "table" then paths = {} ES.db.farmPaths = paths end
  if type(s) ~= "table" then s = {} paths[cur.id] = s end
  if type(p) ~= "table" then p = { every = 1 } s[cur.mapID] = p end
  p[n + 1], p[n + 2] = x, y
  local count = (n + 2) / 2
  if count >= Farm.PATH_MAX then
    -- Lleno: uno de cada dos (el primero y el último se quedan) y la mitad de puntos
    local half = { every = every * 2 }
    for i = 1, count do
      if i % 2 == 1 or i == count then
        half[#half + 1], half[#half + 2] = p[2 * i - 1], p[2 * i]
      end
    end
    s[cur.mapID] = half
  end
  return true
end

---------------------------------------------------------------------------
-- Start / Stop
---------------------------------------------------------------------------
local ID_CHARS = "0123456789abcdefghijklmnopqrstuvwxyz"
function Farm.NewID()
  local t = {}
  for i = 1, 12 do
    local n = math.random(1, 36)
    t[i] = ID_CHARS:sub(n, n)
  end
  return table.concat(t)
end

-- El reino: el que da el juego o, en Forever (no lo da), el modo de juego ("gm14")
local function Realm()
  local r = GetRealmName and GetRealmName()
  if type(r) == "string" and r ~= "" then return r end
  local G = C_GameRules
  local ok, mode = pcall(function() return G and G.GetCurrentGameModeRecordID and G.GetCurrentGameModeRecordID() end)
  if ok and type(mode) == "number" and mode > 0 then return "gm" .. mode end
  return "?"
end

function Farm.Start()
  local farm = Farm.DB()
  if not farm or farm.current then return nil end
  local _, classFile = UnitClass("player")
  local cur = {
    id = Farm.NewID(),
    started = Now(),
    char = ES:CharKey() or (UnitName and UnitName("player")) or "?",
    realm = Realm(),
    faction = UnitFactionGroup and UnitFactionGroup("player") or "?",
    level = UnitLevel and UnitLevel("player") or 0,
    class = classFile or "?",
    locale = GetLocale and GetLocale() or "enUS",
    addon = ES.AddonVersion and ES.AddonVersion() or "dev",
    segs = {},
    running = true,
  }
  farm.current = cur
  cur.mark = Now()
  CurrentSeg(cur)
  Listen(true)
  Changed()
  return cur
end

-- (remove-farm-pause, Bruno 12-17) Sin pausa: pausando mientras reaparecen los bichos se inflaba el
-- oro por hora de un farmeo compartido. Quien tiene que irse, termina la sesión y empieza otra

local function HasLoot(session)
  for _, seg in ipairs(session.segs) do
    if next(seg.acts) then return true end
  end
  return false
end

-- Suma una sesión a los totales por zona y actividad (lo que sale de la lista).
-- Como el servidor: cada actividad de un tramo cuenta el tiempo entero del tramo
local function AddToTotals(totals, session)
  for _, seg in ipairs(session.segs) do
    for act, a in pairs(seg.acts) do
      local zone = totals[seg.mapID]
      if type(zone) ~= "table" then zone = {} totals[seg.mapID] = zone end
      local t = zone[act]
      if type(t) ~= "table" then t = { time = 0, money = 0, items = {} } zone[act] = t end
      t.time = t.time + (seg.time or 0)
      t.money = t.money + (a.money or 0)
      if (seg.runs or 0) > 0 then t.runs = (t.runs or 0) + seg.runs end -- (farm-dungeons)
      for itemID, n in pairs(a.items or {}) do t.items[itemID] = (t.items[itemID] or 0) + n end
      if type(a.mobs) == "table" and next(a.mobs) then
        if type(t.mobs) ~= "table" then t.mobs = {} end
        for npcID, n in pairs(a.mobs) do t.mobs[npcID] = (t.mobs[npcID] or 0) + n end
      end
    end
  end
end

-- Tope de sesiones: sale la más vieja de las ya subidas por la app (started <=
-- uploadedThrough del addon de datos) y, si no hay ninguna, la más vieja
function Farm.Trim()
  local farm = Farm.DB()
  if not farm then return end
  local list = farm.sessions
  local through = ES.FarmData and ES.FarmData.UploadedThrough() or nil
  while #list > Farm.MAX_SESSIONS do
    local pick = 1
    if through then
      for i, s in ipairs(list) do
        if type(s.started) == "number" and s.started <= through then pick = i break end
      end
    end
    local out = table.remove(list, pick)
    -- (farm-min-session) una sesión corta tampoco cuenta al salir a los totales
    if Farm.CountsAsFarm(out) then AddToTotals(farm.totals, out) end
    DropPath(out.id)
  end
end

-- Para la sesión: la guarda (formato A1) si tiene botín. Devuelve la guardada o nil
-- ¿La sesión es de otro personaje que el de ahora? Solo si se sabe quién eres (sin nombre
-- ni GUID todavía, no se cierra nada). Las de antes de la clave con GUID van solo con el nombre
function Farm.OtherChar(cur)
  if type(cur) ~= "table" or type(cur.char) ~= "string" or cur.char == "?" then return false end
  local key = ES:CharKey()
  if not key then return false end
  local name = UnitName and UnitName("player")
  return cur.char ~= key and cur.char ~= name
end

function Farm.Stop(at)
  local farm = Farm.DB()
  local cur = farm and farm.current
  if not cur then return nil end
  Tick(cur)
  cur.left = nil
  Listen(false)
  farm.current = nil
  local saved
  if HasLoot(cur) then
    cur.ended = tonumber(at) or Now()
    if cur.ended <= cur.started then cur.ended = cur.started + 1 end
    cur.running, cur.mark, cur.mapID, cur.outside = nil, nil, nil, nil
    -- (fuera los tramos sin tiempo ni botín, y lo que no tiene mapa: no sirve a nadie. Una
    -- mazmorra va con mapID negativo y sí se guarda: farm-dungeons)
    local segs = {}
    for _, seg in ipairs(cur.segs) do
      if type(seg.mapID) == "number" and seg.mapID ~= 0 and ((seg.time or 0) > 0 or next(seg.acts)) then segs[#segs + 1] = seg end
    end
    cur.segs = segs
    if #segs > 0 then
      farm.sessions[#farm.sessions + 1] = cur
      saved = cur
      Farm.Trim()
    end
  end
  if not saved then DropPath(cur.id) end
  Changed()
  return saved
end

-- Reiniciar: borra lo contado en la sesión (sin guardarlo) y empieza otra desde cero,
-- en marcha. Devuelve la nueva
function Farm.Reset()
  local farm = Farm.DB()
  local cur = farm and farm.current
  if not cur then return nil end
  Listen(false)
  farm.current = nil
  DropPath(cur.id)
  return Farm.Start()
end

---------------------------------------------------------------------------
-- Botín: de dónde viene (D1) y qué entra en las bolsas (D2)
---------------------------------------------------------------------------
local CREATURE = { Creature = true, Vehicle = true, Pet = true }

-- La actividad de un hueco del botín, o nil si no es farmeo (viene de un objeto de las
-- bolsas: desencantar, abrir una caja)
function Farm.Classify(guid, fishing, spellAct)
  if fishing then return "fishing" end
  if issecretvalue and issecretvalue(guid) then guid = nil end -- (mazmorras: ES.NpcID)
  local kind = type(guid) == "string" and guid:match("^(%a+)%-") or nil
  if kind == "Item" then return nil end
  if kind == "GameObject" then
    if spellAct == "mining" or spellAct == "herbalism" then return spellAct end
    return "chests"
  end
  if kind == nil or CREATURE[kind] then
    if kind == nil and (spellAct == "mining" or spellAct == "herbalism") then return spellAct end
    if spellAct == "skinning" or spellAct == "pickpocket" then return spellAct end
    return "mobs"
  end
  return nil
end

-- (farm-only-own-loot) ¿El GUID dice que el botín viene de algo del mundo (criatura u objeto)?
function Farm.KnownSource(guid)
  if guid == nil or (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return false end
  local kind = guid:match("^(%a+)%-")
  return kind == "GameObject" or (kind ~= nil and CREATURE[kind]) or false
end

-- El id de la criatura de un GUID de botín ("Creature-0-[servidor]-[instancia]-[zona]-
-- [npcID]-[spawn]", también "Vehicle-"), o nil (objetos, mascotas, bolsas, pesca)
local NPC_GUID = { Creature = true, Vehicle = true }
function Farm.NpcID(guid)
  if guid == nil or (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return nil end
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
  if not (kind and NPC_GUID[kind]) then return nil end
  id = tonumber(id)
  return id and id > 0 and id or nil
end

-- Las actividades que apuntan qué criaturas se despojan (acts.mobs)
local MOB_ACTS = { mobs = true, skinning = true, pickpocket = true }
Farm.MOB_ACTS = MOB_ACTS

---------------------------------------------------------------------------
-- Dónde matas (farm-run-kill-map): acts[mobs|skinning|pickpocket].kills = { x, y, npcID,
-- ... }, una terna por criatura despojada (la misma regla que acts.mobs), con x, y en
-- milésimas del mapa del tramo (enteros de 0 a 1000). Es la posición del jugador al abrir
-- el botín: el juego no da la del cadáver. Con KILLS_MAX ternas se queda una de cada dos
---------------------------------------------------------------------------
Farm.KILLS_MAX = 500

-- Dónde está el jugador en el mapa del tramo, en milésimas, o nil
function Farm.KillSpot(cur)
  local mapID = cur and cur.mapID
  if not (type(mapID) == "number" and mapID > 0) then return nil end
  local C = C_Map
  local pos = C and C.GetPlayerMapPosition and C.GetPlayerMapPosition(mapID, "player")
  local x, y
  if type(pos) == "table" then
    if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
  end
  if not (type(x) == "number" and type(y) == "number" and x > 0 and y > 0 and x <= 1 and y <= 1) then return nil end
  return math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end

local function AddKill(a, x, y, npcID)
  local k = a.kills
  if type(k) ~= "table" then k = {} a.kills = k end
  local n = #k
  k[n + 1], k[n + 2], k[n + 3] = x, y, npcID
  if (n + 3) / 3 >= Farm.KILLS_MAX then
    -- Lleno: una de cada dos (la primera se queda)
    local half, count = {}, (n + 3) / 3
    for i = 1, count, 2 do
      half[#half + 1], half[#half + 2], half[#half + 3] = k[3 * i - 2], k[3 * i - 1], k[3 * i]
    end
    a.kills = half
  end
end

local function Valid(entry)
  local closed = entry.win and entry.win.closed
  return not closed or Clock() - closed <= Farm.PENDING_TTL
end

-- Quita lo caducado del principio de una cola y devuelve la primera entrada que vale
local function First(queue)
  while queue[1] and not Valid(queue[1]) do table.remove(queue, 1) end
  return queue[1]
end

local LOOT_SLOT_ITEM_, LOOT_SLOT_MONEY_ = 1, 2

local function OnLootReady()
  if window and not window.closed then return end -- (el juego lo repite con la ventana abierta)
  local cur = Farm.Current()
  if not (cur and cur.running) then return end
  window = { counted = {}, group = IsInGroup and IsInGroup() and true or false }
  window.x, window.y = Farm.KillSpot(cur)
  local fishing = IsFishingLoot and IsFishingLoot() and true or false
  local spellAct = lastSpell and (Clock() - lastSpell.at <= Farm.SPELL_WINDOW) and lastSpell.act or nil
  lastSpell = nil
  -- (farm-only-own-loot) acabas de abrir o desencantar algo de las bolsas: lo que no diga
  -- claramente que viene de un bicho o de algo del mundo, no cuenta
  local fromBag = not fishing and lastItemUse and (Clock() - lastItemUse <= Farm.ITEM_USE_WINDOW)
  lastItemUse = nil
  local n = GetNumLootItems and GetNumLootItems() or 0
  for slot = 1, n do
    local guid = GetLootSourceInfo and GetLootSourceInfo(slot) or nil
    local act = Farm.Classify(guid, fishing, spellAct)
    if fromBag and act and not Farm.KnownSource(guid) then act = nil end
    local npcID = act and MOB_ACTS[act] and Farm.NpcID(guid)
    if npcID then
      window.mobs = window.mobs or {}
      window.mobs[act] = window.mobs[act] or {}
      window.mobs[act][guid] = npcID
    end
    local slotType = GetLootSlotType and GetLootSlotType(slot) or LOOT_SLOT_ITEM_
    if slotType == LOOT_SLOT_MONEY_ then
      pendingMoney[#pendingMoney + 1] = { act = act or false, win = window }
    elseif slotType == LOOT_SLOT_ITEM_ then
      local link = GetLootSlotLink and GetLootSlotLink(slot)
      local itemID = type(link) == "string" and tonumber(link:match("|Hitem:(%d+)")) or nil
      local _, _, qty = GetLootSlotInfo(slot)
      if itemID and act then
        local q = pending[itemID]
        if not q then q = {} pending[itemID] = q end
        q[#q + 1] = { act = act, qty = tonumber(qty) or 1, win = window }
      end
    end
  end
end

local function OnLootClosed()
  if window and not window.closed then window.closed = Clock() end
end

local function Count(cur, act, win, itemID, qty, money)
  local seg = CurrentSeg(cur)
  -- (farm-dungeons) botín fuera de la mazmorra: ese tiempo ya es de otro farmeo
  if seg.mapID >= 0 then cur.outside = nil end
  local a = seg.acts[act]
  if not a then a = { money = 0, loots = 0, items = {} } seg.acts[act] = a end
  if itemID then
    a.items[itemID] = (a.items[itemID] or 0) + qty
    -- (farm-vendor-value) el precio de venta al vendedor, para que la web valore lo que no está en la AH
    -- (los verdes y azules de mazmorra, los grises) igual que el addon
    local sell = tonumber(ES:VendorSellPrice(itemID))
    if sell and sell > 0 then
      a.sell = a.sell or {}
      a.sell[itemID] = math.floor(sell)
    end
  end
  if money then a.money = a.money + money end
  if win then
    if not win.counted[act] then
      win.counted[act] = true
      a.loots = a.loots + 1
      -- (y cada criatura de la ventana que dio algo de esta actividad, una vez)
      local mobs = win.mobs and win.mobs[act]
      if mobs and next(mobs) then
        if type(a.mobs) ~= "table" then a.mobs = {} end
        for _, npcID in pairs(mobs) do
          a.mobs[npcID] = (a.mobs[npcID] or 0) + 1
          -- (y dónde: farm-run-kill-map)
          if win.x then AddKill(a, win.x, win.y, npcID) end
        end
      end
    end
    if win.group then seg.group = true end
  elseif IsInGroup and IsInGroup() then
    seg.group = true
  end
  Changed()
end

-- Un texto del juego con %s / %d (también %1$s) convertido en patrón de Lua
local function ToPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local p = fmt:gsub("%%%d+%$", "%%")          -- %1$s -> %s
  p = p:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

local patterns -- (se hacen al usarlos: los textos del juego ya están cargados)
local function Patterns()
  if patterns then return patterns end
  patterns = {
    multiple = ToPattern(LOOT_ITEM_SELF_MULTIPLE),
    single = ToPattern(LOOT_ITEM_SELF),
    money = {},
    split = {},
    coins = {},
  }
  for _, fmt in ipairs({ YOU_LOOT_MONEY, LOOT_MONEY_SPLIT, YOU_LOOT_MONEY_GUILD, LOOT_MONEY_SPLIT_GUILD }) do
    local p = ToPattern(fmt)
    if p then patterns.money[#patterns.money + 1] = p end
  end
  -- (farm-only-own-loot) «Tu parte del botín»: el dinero que reparte el grupo
  for _, fmt in ipairs({ LOOT_MONEY_SPLIT, LOOT_MONEY_SPLIT_GUILD }) do
    local p = ToPattern(fmt)
    if p then patterns.split[#patterns.split + 1] = p end
  end
  for _, c in ipairs({ { GOLD_AMOUNT, 10000 }, { SILVER_AMOUNT, 100 }, { COPPER_AMOUNT, 1 } }) do
    local p = ToPattern(c[1])
    if p then patterns.coins[#patterns.coins + 1] = { p:sub(2, -2), c[2] } end
  end
  return patterns
end
function Farm.ResetPatterns() patterns = nil end -- (pruebas: otro idioma)

-- Un mensaje de botín propio: objeto y cantidad, o nil
function Farm.ParseLoot(msg)
  if type(msg) ~= "string" then return nil end
  local P = Patterns()
  local qty
  if P.multiple and msg:match(P.multiple) then
    -- (sin el enlace ni los colores, de los dos formatos: |cAARRGGBB y el de calidad
    -- |cnIQ2: del cliente nuevo, cuyo 2 salía como cantidad)
    local rest = msg:gsub("|H.-|h.-|h", ""):gsub("|cn[^:|]*:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    qty = tonumber(rest:match("(%d+)")) or 1
  elseif P.single and msg:match(P.single) then
    qty = 1
  else
    return nil
  end
  local itemID = tonumber(msg:match("|Hitem:(%d+)"))
  if not itemID then return nil end
  return itemID, qty
end

-- Un mensaje de dinero despojado: cobre, o nil si no es de botín
function Farm.ParseMoney(msg)
  if type(msg) ~= "string" then return nil end
  local P = Patterns()
  local isLoot = #P.money == 0
  for _, p in ipairs(P.money) do
    if msg:match(p) then isLoot = true break end
  end
  if not isLoot then return nil end
  local copper = 0
  for _, c in ipairs(P.coins) do
    local n = msg:match(c[1])
    if n then copper = copper + tonumber(n) * c[2] end
  end
  return copper > 0 and copper or nil
end

-- (farm-only-own-loot) ¿Es «Tu parte del botín: N»?
function Farm.IsSplitMoney(msg)
  if type(msg) ~= "string" then return false end
  for _, p in ipairs(Patterns().split) do
    if msg:match(p) then return true end
  end
  return false
end

local function OnChatLoot(msg)
  local cur = Farm.Current()
  if not (cur and cur.running) then return end
  local itemID, qty = Farm.ParseLoot(msg)
  if not itemID then return end
  local q = pending[itemID]
  local entry = q and First(q)
  if not entry then return end -- (no venía de un botín apuntado: misión, correo, fabricado...)
  entry.qty = entry.qty - qty
  if entry.qty <= 0 then table.remove(q, 1) end
  Count(cur, entry.act, entry.win, itemID, qty)
end

local function OnChatMoney(msg)
  local cur = Farm.Current()
  if not (cur and cur.running) then return end
  local copper = Farm.ParseMoney(msg)
  if not copper then return end
  local entry = First(pendingMoney)
  if entry then
    table.remove(pendingMoney, 1)
    if entry.act then Count(cur, entry.act, entry.win, nil, nil, copper) end
    return
  end
  -- (tu parte del dinero que despojó otro del grupo; farm-only-own-loot: solo «tu parte» y en
  -- grupo. Un «Despojas N» sin ventana de botín apuntada no es de un bicho)
  if not (IsInGroup and IsInGroup()) or not Farm.IsSplitMoney(msg) then return end
  Count(cur, "mobs", nil, nil, nil, copper)
end

local function OnZoneChanged()
  local cur = Farm.Current()
  if not (cur and cur.running) then return end
  Tick(cur) -- (lo de hasta ahora, al tramo de antes)
  local id, zone, instance = Farm.PlayerMap()
  EnterMap(cur, cur.mapID, id, zone, instance) -- (y los runs de una mazmorra: farm-dungeons)
  Changed()
end

-- Al entrar (también tras recargar): la sesión en marcha sigue, sin el tiempo de fuera
local function OnLogin()
  if not ES.FarmEnabled() then Listen(false) return end
  if type(ES.db.farm) ~= "table" then return end -- (nunca ha farmeado: no se crea nada)
  local cur = Farm.Current()
  CleanPaths(Farm.DB())
  if not cur then return end
  -- (Bruno 12-20: lo guardado es de la cuenta. Si entras con otro personaje, la sesión del
  -- anterior se para y se guarda, como con Parar, con la hora a la que saliste: si no, el
  -- botín del segundo se sumaba a la del primero, con su clase y su nivel)
  if Farm.OtherChar(cur) then
    Farm.Stop(cur.left)
    return
  end
  cur.left = nil
  -- (una sesión que quedó en pausa con una versión anterior sigue en marcha: ya no hay pausa)
  cur.running = true
  cur.mark = Now()
  local id, zone, instance = Farm.PlayerMap()
  -- (tras /reload dentro de la misma mazmorra no es otro run: cur.mapID se guarda)
  EnterMap(cur, cur.mapID, id, zone, instance)
  Listen(true)
end

-- Al salir o recargar: lo contado hasta ahora queda guardado
local function OnLogout()
  if type(ES.db.farm) ~= "table" then return end
  local cur = Farm.Current()
  if cur and cur.running then
    Tick(cur)
    cur.mark = nil
    cur.left = Now() -- (por si entras con otro personaje: OnLogin la cierra a esta hora)
  end
end

ES.SafeRegister(frame, "PLAYER_LOGIN")
ES.SafeRegister(frame, "PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(_, event, a1, _, a3)
  if not ES.db then return end
  if event == "LOOT_READY" then OnLootReady()
  elseif event == "LOOT_CLOSED" then OnLootClosed()
  elseif event == "CHAT_MSG_LOOT" then OnChatLoot(a1)
  elseif event == "CHAT_MSG_MONEY" then OnChatMoney(a1)
  elseif event == "CHAT_MSG_SYSTEM" then
    OnSystemMessage(a1)
    if ES.FarmUI and ES.FarmUI.RenderPanel then ES.FarmUI.RenderPanel() end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a1 == "player" and Farm.GATHER_SPELLS[a3] then lastSpell = { act = Farm.GATHER_SPELLS[a3], at = Clock() } end
    if a1 == "player" and Farm.ITEM_LOOT_SPELLS[a3] then lastItemUse = Clock() end
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then OnZoneChanged()
  elseif event == "PLAYER_LOGIN" then
    listening = false
    if pathTicker then pathTicker:Cancel() pathTicker = nil end
    OnLogin()
  elseif event == "PLAYER_LOGOUT" then OnLogout()
  end
end)
-- (módulo cargado después de entrar, al abrir la pestaña: PLAYER_LOGIN ya pasó, split-farming-module)
if IsLoggedIn and IsLoggedIn() then frame:GetScript("OnEvent")(frame, "PLAYER_LOGIN") end

---------------------------------------------------------------------------
-- Sesiones guardadas: borrar (todas se comparten: la app sube las paradas en cuanto
-- puede, al recargar o salir del juego)
---------------------------------------------------------------------------
local function Find(id)
  local farm = Farm.DB()
  if not farm then return nil end
  for i, s in ipairs(farm.sessions) do
    if s.id == id then return s, i, farm end
  end
end

function Farm.Delete(id)
  local s, i, farm = Find(id)
  if not s then return false end
  table.remove(farm.sessions, i)
  DropPath(id)
  Changed()
  return true
end


---------------------------------------------------------------------------
-- Valor: con los precios de ahora (nunca se guarda)
---------------------------------------------------------------------------
-- Con qué precio cuenta un objeto si el jugador lo eligió (clic derecho en la lista del
-- panel): ES.db.farmPriceSource = { [itemID] = "vendor" o "ah" }. Sin elegir, el mayor.
-- Es de la cuenta y no va en A1 (no hay valores en oro en lo que se sube)
local function Chosen(itemID)
  local chosen = ES.db and ES.db.farmPriceSource
  return type(chosen) == "table" and chosen[itemID] or nil
end

-- Lo que trae de media un objeto que se abre (Mithril Bound Trunk, almejas...: Data/Containers.lua,
-- container-contents-value): { money, items = { { itemID, count, value } } } de más a menos valor, o nil
function Farm.Contents(itemID, depth)
  local box = ES.Data and ES.Data.Containers and ES.Data.Containers[itemID]
  if type(box) ~= "table" or (depth or 0) > 2 then return nil end
  local out = { money = tonumber(box.m) or 0, items = {}, value = tonumber(box.m) or 0 }
  for id, n in pairs(box.i or {}) do
    local unit = Farm.ItemValue(id, (depth or 0) + 1)
    out.items[#out.items + 1] = { itemID = id, count = n, value = unit * n }
    out.value = out.value + unit * n
  end
  table.sort(out.items, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.itemID < b.itemID
  end)
  return out
end

-- Lo que vale una unidad: lo que deja venderla en la AH (el mínimo del último escaneo
-- menos la comisión) o lo que paga el vendedor: el elegido o, si no, el mayor. Una caja que
-- se abre vale lo que trae de media («contents», Farm.Contents): sin abrirla no vale nada.
-- Devuelve valor, "ah" / "vendor" / "contents" y los dos precios (ah, vendor; 0 si no hay)
-- (farm-perf) Dentro de un lote (Farm.valueMemo = {}, lo pone FarmData.Batch al pintar la pestaña) los
-- precios no cambian: cada objeto se calcula una vez. Fuera, cada vez
local ItemValueNow
function Farm.ItemValue(itemID, depth)
  local memo = not depth and Farm.valueMemo
  if not memo then return ItemValueNow(itemID, depth) end
  local m = memo[itemID]
  if not m then
    m = { ItemValueNow(itemID) }
    memo[itemID] = m
  end
  return m[1], m[2], m[3], m[4]
end

ItemValueNow = function(itemID, depth)
  local scan = ES.db and ES:CurrentScan()
  local entry = scan and scan.items and scan.items[itemID]
  local ah = entry and entry.minUnit and entry.minUnit * (1 - Farm.AH_CUT) or 0
  local vendor = ES:VendorSellPrice(itemID) or 0
  local box = Farm.Contents(itemID, depth)
  if box then return box.value, "contents", ah, vendor end
  local chosen = Chosen(itemID)
  if chosen == "vendor" and vendor > 0 then return vendor, "vendor", ah, vendor end
  if chosen == "ah" and ah > 0 then return ah, "ah", ah, vendor end
  if ah > vendor then return ah, "ah", ah, vendor end
  return vendor, "vendor", ah, vendor
end

-- Lo que hace el clic derecho en un objeto: "vendor", "ah" o nil (no hay otro precio)
function Farm.OtherSource(itemID)
  local _, source, ah, vendor = Farm.ItemValue(itemID)
  if source == "ah" and vendor > 0 then return "vendor" end
  if source == "vendor" and ah > 0 then return "ah" end
  return nil
end

-- Clic derecho: el objeto pasa a contar al otro precio (vendedor <-> AH). Si el otro es
-- el que saldría solo (el mayor), no se apunta nada
function Farm.TogglePriceSource(itemID)
  local db = ES.db
  local to = db and Farm.OtherSource(itemID)
  if not to then return false end
  if type(db.farmPriceSource) ~= "table" then db.farmPriceSource = {} end
  db.farmPriceSource[itemID] = nil
  local _, auto = Farm.ItemValue(itemID)
  if auto ~= to then db.farmPriceSource[itemID] = to end
  if next(db.farmPriceSource) == nil then db.farmPriceSource = nil end
  Changed()
  return true
end

-- Valor de unas cantidades: { [itemID] = n } más dinero
function Farm.Value(items, money)
  local v = money or 0
  for itemID, n in pairs(items or {}) do v = v + Farm.ItemValue(itemID) * n end
  return v
end

-- Todo el botín de una sesión junto: objetos, dinero y valor
function Farm.SessionLoot(session)
  local items, money = {}, 0
  for _, seg in ipairs(session and session.segs or {}) do
    for _, a in pairs(seg.acts) do
      money = money + (a.money or 0)
      for itemID, n in pairs(a.items or {}) do items[itemID] = (items[itemID] or 0) + n end
    end
  end
  return items, money, Farm.Value(items, money)
end

-- Cobre por hora, o nil con menos de un minuto en marcha
function Farm.PerHour(value, seconds)
  if not seconds or seconds < Farm.MIN_RATE_TIME then return nil end
  return value * 3600 / seconds
end

---------------------------------------------------------------------------
-- «Tus farmeos»: por zona y actividad, de todos los personajes (totals + sessions)
---------------------------------------------------------------------------
-- { { mapID, zone, activity, time, money, items, sessions, value, perHour }, ... } del
-- que más rinde al que menos
-- Parte del tiempo de una actividad que otra tiene que compartir en los mismos tramos para
-- salir con ella en la tarjeta (farm-cards-like-web; el servidor usa lo mismo, ALSO_SHARE)
Farm.ALSO_SHARE = 0.25

-- De { [actividad] = segundos compartidos } y el tiempo total: las actividades que llegan a
-- ALSO_SHARE, de la que más comparte a la que menos (en el orden de ACTIVITIES si empatan)
-- keep = { [actividad] = true }: salen aunque no lleguen (one-spot-per-dungeon)
function Farm.AlsoOf(co, time, keep)
  local out = {}
  if type(co) ~= "table" or not time or time <= 0 then return out end
  for _, a in ipairs(Farm.ACTIVITIES) do
    if co[a] and (co[a] / time >= Farm.ALSO_SHARE or (keep and keep[a])) then out[#out + 1] = a end
  end
  local rank = {}
  for i, a in ipairs(out) do rank[a] = i end
  table.sort(out, function(a, b)
    if co[a] ~= co[b] then return co[a] > co[b] end
    return rank[a] < rank[b]
  end)
  return out
end

-- (one-session-one-farm, Bruno 12-19: «una sesión = un farmeo», como la web) La actividad principal
-- de una sesión: la de más botines; empatadas, en este orden (MAIN_ACTIVITY_ORDER de la web)
Farm.MAIN_ACTIVITY_ORDER = { "pickpocket", "skinning", "mining", "herbalism", "fishing", "mobs", "chests" }
function Farm.MainActivity(s)
  local loots = {}
  for _, seg in ipairs(s and s.segs or {}) do
    for act, a in pairs(seg.acts or {}) do loots[act] = (loots[act] or 0) + (tonumber(a.loots) or 0) end
  end
  local rank = {}
  for i, a in ipairs(Farm.MAIN_ACTIVITY_ORDER) do rank[a] = i end
  local best
  for act, n in pairs(loots) do
    if not best or n > loots[best] or (n == loots[best] and ((rank[act] or 99) < (rank[best] or 99)
      or ((rank[act] or 99) == (rank[best] or 99) and act < best))) then best = act end
  end
  return best
end

-- Los segundos de una sesión guardada: todos sus tramos (como la «duración» de la web)
function Farm.SessionSeconds(s)
  local t = 0
  for _, seg in ipairs(type(s) == "table" and s.segs or {}) do t = t + (tonumber(seg.time) or 0) end
  return t
end

-- ¿Cuenta la sesión en los farmeos? (farm-min-session: al menos MIN_FARM_SESSION)
function Farm.CountsAsFarm(s)
  return Farm.SessionSeconds(s) >= Farm.MIN_FARM_SESSION
end

-- (one-spot-per-dungeon, Bruno 12-23: «tendría que salir una única de Zul'Farrak») Con qué actividad
-- va un farmeo en su spot. Una mazmorra (mapID negativo) es un solo spot, se haga lo que se haga
-- dentro; en el mundo abierto, matar y desollar al mismo bicho es el mismo farmeo. En los dos casos
-- «mobs»; lo que se hizo de verdad va en `also`. Igual que spotActivity de la web (Services)
function Farm.SpotActivity(mapID, act)
  if (tonumber(mapID) or 0) < 0 or act == "skinning" then return "mobs" end
  return act
end

-- Las actividades de un tramo que son de un spot (activity ya es la del spot): { { actividad, datos } }
local function SpotActs(seg, mapID, activity)
  local out = {}
  if type(seg) ~= "table" or seg.mapID ~= mapID or type(seg.acts) ~= "table" then return out end
  for _, act in ipairs(Farm.ACTIVITIES) do
    local a = seg.acts[act]
    if type(a) == "table" and Farm.SpotActivity(mapID, act) == activity then out[#out + 1] = { act, a } end
  end
  return out
end

function Farm.Zones()
  local farm = Farm.DB()
  local byKey, list = {}, {}
  if not farm then return list end
  local function Row(mapID, act, zone)
    local key = mapID .. ":" .. act
    local row = byKey[key]
    if not row then
      row = { mapID = mapID, activity = act, zone = Farm.ZoneName(mapID, zone), time = 0, money = 0, items = {}, sessions = 0 }
      byKey[key] = row
      list[#list + 1] = row
    end
    return row
  end
  for mapID, acts in pairs(farm.totals) do
    if type(mapID) == "number" and type(acts) == "table" then
      -- (one-spot-per-dungeon) cada actividad de totals apuntó el tiempo entero de sus tramos: las que
      -- van al mismo spot no lo suman otra vez, cuenta el mayor (y las veces que se entró)
      local best = {}
      for act, t in pairs(acts) do
        if type(t) == "table" then
          local row = Row(mapID, Farm.SpotActivity(mapID, act))
          local b = best[row] or { time = 0, runs = 0 }
          best[row] = b
          b.time, b.runs = math.max(b.time, t.time or 0), math.max(b.runs, t.runs or 0)
          row.money = row.money + (t.money or 0)
          for itemID, n in pairs(t.items or {}) do row.items[itemID] = (row.items[itemID] or 0) + n end
          if act ~= row.activity then
            row.co, row.keep = row.co or {}, row.keep or {}
            row.co[act], row.keep[act] = (row.co[act] or 0) + (t.time or 0), true
          end
        end
      end
      for row, b in pairs(best) do
        row.time = row.time + b.time
        if b.runs > 0 then row.runs = (row.runs or 0) + b.runs end -- (farm-dungeons)
      end
    end
  end
  for _, s in ipairs(farm.sessions) do
    -- (one-session-one-farm) toda la sesión en el farmeo de su actividad principal: cada tramo, con
    -- el dinero y lo que cayó de todas sus actividades; las otras, en «también»
    local main = Farm.CountsAsFarm(s) and Farm.MainActivity(s) -- (farm-min-session) las cortas, fuera
    for _, seg in ipairs(s.segs or {}) do
      if main and next(seg.acts or {}) then
        local row = Row(seg.mapID, Farm.SpotActivity(seg.mapID, main), seg.zone)
        for other in pairs(seg.acts) do
          if other ~= row.activity then
            row.co = row.co or {}
            row.co[other] = (row.co[other] or 0) + (seg.time or 0)
          end
        end
        -- (one-spot-per-dungeon) la principal de verdad sale siempre en «también»
        if main ~= row.activity then
          row.co, row.keep = row.co or {}, row.keep or {}
          row.co[main], row.keep[main] = row.co[main] or 0, true
        end
        row.time = row.time + (seg.time or 0)
        if (seg.runs or 0) > 0 then row.runs = (row.runs or 0) + seg.runs end -- (farm-dungeons)
        -- (una vez por sesión, aunque pase por la zona en varios tramos; farm-mine-like-spots)
        if row.last ~= s then row.sessions, row.last = row.sessions + 1, s end
        -- (farm-sort-spots) cuándo fue tu última sesión ahí, para ordenar por fecha
        local at = s.ended or s.started
        if type(at) == "number" and (not row.recent or at > row.recent) then row.recent = at end
        for _, a in pairs(seg.acts) do
          row.money = row.money + (a.money or 0)
          for itemID, n in pairs(a.items or {}) do row.items[itemID] = (row.items[itemID] or 0) + n end
        end
      end
    end
  end
  for _, row in ipairs(list) do
    row.value = Farm.Value(row.items, row.money)
    row.perHour = Farm.PerHour(row.value, row.time)
    row.also = Farm.AlsoOf(row.co, row.time, row.keep)
    row.co, row.last, row.keep = nil, nil, nil
    -- (farm-dungeons) en una mazmorra: runs por hora, lo que da un run y cuánto dura (con el
    -- tiempo fuera entre runs: Farm.OUTSIDE_MAX)
    if (row.runs or 0) > 0 and row.time > 0 then
      row.runsPerHour = row.runs * 3600 / row.time
      row.runValue = row.value / row.runs
      row.runSeconds = row.time / row.runs
    end
  end
  table.sort(list, function(a, b)
    local pa, pb = a.perHour or -1, b.perHour or -1
    if pa ~= pb then return pa > pb end
    if a.mapID ~= b.mapID then return a.mapID < b.mapID end
    return a.activity < b.activity
  end)
  return list
end

-- Los bichos matados de una actividad de un tramo (farm-kill-counts): solo en `mobs`, los
-- cadáveres despojados (la suma de `mobs`, o `loots` en las sesiones que no lo apuntan).
-- Despellejar o robar al mismo bicho no lo cuenta otra vez; sin botín, el juego no avisa
function Farm.KillCount(activity, a)
  if activity ~= "mobs" or type(a) ~= "table" then return 0 end
  local n = 0
  if type(a.mobs) == "table" and next(a.mobs) then
    for _, c in pairs(a.mobs) do if type(c) == "number" and c > 0 then n = n + c end end
    return n
  end
  return (type(a.loots) == "number" and a.loots > 0) and a.loots or 0
end

-- Los bichos matados en una sesión (la que está en marcha o una guardada), en todas sus zonas
function Farm.SessionKills(s)
  local n = 0
  for _, seg in ipairs(type(s) == "table" and s.segs or {}) do
    if type(seg.acts) == "table" then n = n + Farm.KillCount("mobs", seg.acts.mobs) end
  end
  return n
end

-- Los despojos de tus sesiones guardadas en un spot (zona y actividad), para el % de
-- botín de la vista de detalle: { loots, time, items = { [itemID] = n }, kills (bichos
-- matados, farm-kill-counts) }. Solo cuentan los tramos que apuntan sus despojos
-- (acts.loots > 0); los de totals no los tienen. En un spot de bichos (one-spot-per-dungeon), los
-- despojos son los de `mobs`: desollar o robar al mismo no es otro; lo que cayó, de todo el tramo
function Farm.SpotLoots(mapID, activity)
  local out = { loots = 0, time = 0, items = {}, kills = 0 }
  local farm = Farm.DB()
  for _, s in ipairs(farm and farm.sessions or {}) do
    for _, seg in ipairs(Farm.CountsAsFarm(s) and s.segs or {}) do -- (farm-min-session)
      local a = seg.mapID == mapID and type(seg.acts) == "table" and seg.acts[activity]
      if type(a) == "table" and type(a.loots) == "number" and a.loots > 0 then
        out.loots = out.loots + a.loots
        out.time = out.time + (seg.time or 0)
        out.kills = out.kills + Farm.KillCount(activity, a)
        for _, x in ipairs(SpotActs(seg, mapID, activity)) do
          for itemID, n in pairs(x[2].items or {}) do out.items[itemID] = (out.items[itemID] or 0) + n end
        end
      end
    end
  end
  return out
end

-- Las criaturas que despojaste en un spot (acts.mobs de tus sesiones y de totals):
-- { [npcID] = despojos }, o nil si ninguna sesión lo apunta (las de antes no lo tienen). De las
-- actividades de un mismo tramo, el mayor de cada una: matar y desollar al mismo no son dos
function Farm.SpotKills(mapID, activity)
  local farm = Farm.DB()
  if not farm then return nil end
  local out
  local function Add(mobs)
    if type(mobs) ~= "table" then return end
    for npcID, n in pairs(mobs) do
      if type(npcID) == "number" and type(n) == "number" and n > 0 then
        out = out or {}
        out[npcID] = (out[npcID] or 0) + n
      end
    end
  end
  -- (one-spot-per-dungeon) lo de todas las actividades del spot en un tramo, sin contar dos veces
  local function AddActs(seg)
    local most = {}
    for _, x in ipairs(SpotActs(seg, mapID, activity)) do
      for npcID, n in pairs(type(x[2].mobs) == "table" and x[2].mobs or {}) do
        if type(n) == "number" and n > (most[npcID] or 0) then most[npcID] = n end
      end
    end
    Add(most)
  end
  AddActs({ mapID = mapID, acts = farm.totals[mapID] })
  for _, s in ipairs(farm.sessions) do
    for _, seg in ipairs(type(s) == "table" and Farm.CountsAsFarm(s) and s.segs or {}) do -- (farm-min-session)
      AddActs(seg)
    end
  end
  return out
end

-- Tus sesiones guardadas en un spot como un farmeo con muestras (farm-mine-like-spots), para el
-- mismo visor que los de la comunidad (FarmData.Runs): { items = { { itemID, perHour } } (todos los
-- que cayeron, con hours = 0: ninguno es raro, tu media tampoco los aparta), hours = 0, samples = { { day, level, seconds, moneyPerHour, money, items =
-- { { itemID, perHour, count } }, sessionID, kills = { x, y, npcID, ... } o nil, killed (bichos matados, solo en
-- `mobs`; farm-kill-counts) } } }, de la más nueva a la más vieja. Cada muestra,
-- lo que hizo esa sesión en la zona con las actividades del spot (one-spot-per-dungeon: en una
-- mazmorra, todas; `killed` solo si la sesión apuntó `mobs`); las de menos de MIN_RATE_TIME, fuera, y las
-- sesiones de menos de MIN_FARM_SESSION en total (farm-min-session)
function Farm.SpotRuns(mapID, activity)
  local out = { items = {}, hours = 0, samples = {} }
  local seen = {}
  local farm = Farm.DB()
  local sessions = farm and farm.sessions or {}
  for i = #sessions, 1, -1 do
    local s = sessions[i]
    local time, money, items, found, kills, killed = 0, 0, {}, false, nil, nil
    for _, seg in ipairs(type(s) == "table" and s.segs or {}) do
      for k, x in ipairs(SpotActs(seg, mapID, activity)) do
        local act, a = x[1], x[2]
        found = true
        if k == 1 then time = time + (seg.time or 0) end -- (el tiempo del tramo, una vez)
        money = money + (a.money or 0)
        if act == "mobs" then killed = (killed or 0) + Farm.KillCount(act, a) end
        for itemID, n in pairs(a.items or {}) do items[itemID] = (items[itemID] or 0) + n end
        -- (dónde mataste en esa sesión, farm-run-kill-map)
        if type(a.kills) == "table" then
          for i = 1, #a.kills - 2, 3 do
            kills = kills or {}
            kills[#kills + 1], kills[#kills + 2], kills[#kills + 3] = a.kills[i], a.kills[i + 1], a.kills[i + 2]
          end
        end
      end
    end
    -- (farm-min-session) la sesión entera tiene que durar al menos MIN_FARM_SESSION
    if found and time >= Farm.MIN_RATE_TIME and Farm.CountsAsFarm(s) then
      local list = {}
      for itemID, n in pairs(items) do
        list[#list + 1] = { itemID = itemID, perHour = n * 3600 / time, count = n }
        if not seen[itemID] then
          seen[itemID] = true
          out.items[#out.items + 1] = { itemID = itemID, perHour = n * 3600 / time }
        end
      end
      table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.itemID < b.itemID
      end)
      out.samples[#out.samples + 1] = { day = tonumber(s.started) or 0, level = tonumber(s.level) or 0,
        seconds = time, moneyPerHour = money * 3600 / time, money = money, items = list, sessionID = s.id,
        kills = kills, killed = killed,
        class = ES.FarmData and ES.FarmData.IsClass(s.class) and s.class or nil, -- (farm-filters)
        name = ES.FarmData and ES.FarmData.CharName(s.char) or nil }
    end
  end
  return out
end

-- El detalle de una fila de Farm.Zones():{ { itemID, count, value, share }, ... } del
-- que más vale al que menos (share: su parte del valor, de 0 a 1)
function Farm.ZoneItems(row)
  local out = {}
  for itemID, n in pairs(row.items or {}) do
    out[#out + 1] = { itemID = itemID, count = n, value = Farm.ItemValue(itemID) * n }
  end
  local total = (row.value and row.value > 0) and row.value or 1
  for _, it in ipairs(out) do it.share = it.value / total end
  table.sort(out, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.itemID < b.itemID
  end)
  return out
end
