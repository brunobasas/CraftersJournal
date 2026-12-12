local _, ES = ...

---------------------------------------------------------------------------
-- Farmeo: graba sesiones de farmeo (Start / Pausa / Reanudar / Stop) y apunta cada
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
Farm.MIN_RATE_TIME = 60  -- con menos tiempo en marcha no hay oro por hora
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

local frame = CreateFrame("Frame")
local LOOT_EVENTS = { "LOOT_READY", "LOOT_CLOSED", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "ZONE_CHANGED_NEW_AREA" }
local listening = false
local lastSpell           -- { act =, at = GetTime() }: el último hechizo de recolección
local window              -- la ventana de botín abierta: { closed =, group =, counted = {} }
local pending = {}        -- [itemID] = { { act =, qty =, win = }, ... }
local pendingMoney = {}   -- { { act = | false, win = }, ... }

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

-- "running", "paused" o nil (sin sesión)
function Farm.State()
  local cur = Farm.Current()
  if not cur then return nil end
  return cur.running and "running" or "paused"
end

---------------------------------------------------------------------------
-- Zona: el mapa del jugador en el nivel de zona (uiMapID) y su nombre para mostrar
---------------------------------------------------------------------------
local MAPTYPE_ZONE, MAPTYPE_DUNGEON, MAPTYPE_ORPHAN = 3, 4, 6

function Farm.PlayerMap()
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
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
  if info and type(info.name) == "string" and info.name ~= "" then return info.name end
  if type(saved) == "string" and saved ~= "" then return saved end
  return "#" .. tostring(mapID)
end

local function SegFor(cur, mapID, zone, instance)
  for _, seg in ipairs(cur.segs) do
    if seg.mapID == mapID then return seg end
  end
  local seg = { mapID = mapID, zone = zone or "", time = 0, instance = instance and true or false, group = false, acts = {} }
  cur.segs[#cur.segs + 1] = seg
  return seg
end

local function CurrentSeg(cur)
  if cur.mapID == nil then
    local id, zone, instance = Farm.PlayerMap()
    cur.mapID = id
    return SegFor(cur, id, zone, instance)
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

local function Listen(on)
  if on == listening then return end
  listening = on
  if on then
    for _, e in ipairs(LOOT_EVENTS) do ES.SafeRegister(frame, e) end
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
    lastSpell, window, pending, pendingMoney = nil, nil, {}, {}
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
-- Start / Pausa / Reanudar / Stop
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

function Farm.Pause()
  local cur = Farm.Current()
  if not (cur and cur.running) then return false end
  Tick(cur)
  cur.running, cur.mark = false, nil
  Listen(false)
  Changed()
  return true
end

function Farm.Resume()
  local cur = Farm.Current()
  if not cur or cur.running then return false end
  cur.running, cur.mark = true, Now()
  -- (la zona puede haber cambiado en pausa)
  local id, zone, instance = Farm.PlayerMap()
  cur.mapID = id
  SegFor(cur, id, zone, instance)
  Listen(true)
  Changed()
  return true
end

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
    AddToTotals(farm.totals, out)
    DropPath(out.id)
  end
end

-- Para la sesión: la guarda (formato A1) si tiene botín. Devuelve la guardada o nil
function Farm.Stop()
  local farm = Farm.DB()
  local cur = farm and farm.current
  if not cur then return nil end
  Tick(cur)
  Listen(false)
  farm.current = nil
  local saved
  if HasLoot(cur) then
    cur.ended = Now()
    if cur.ended <= cur.started then cur.ended = cur.started + 1 end
    cur.running, cur.mark, cur.mapID = nil, nil, nil
    -- (fuera los tramos sin tiempo ni botín, y lo que no tiene mapa: no sirve a nadie)
    local segs = {}
    for _, seg in ipairs(cur.segs) do
      if seg.mapID and seg.mapID > 0 and ((seg.time or 0) > 0 or next(seg.acts)) then segs[#segs + 1] = seg end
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
-- en marcha o en pausa como estaba. Devuelve la nueva
function Farm.Reset()
  local farm = Farm.DB()
  local cur = farm and farm.current
  if not cur then return nil end
  local running = cur.running
  Listen(false)
  farm.current = nil
  DropPath(cur.id)
  local new = Farm.Start()
  if not running then Farm.Pause() end
  return new
end

---------------------------------------------------------------------------
-- Botín: de dónde viene (D1) y qué entra en las bolsas (D2)
---------------------------------------------------------------------------
local CREATURE = { Creature = true, Vehicle = true, Pet = true }

-- La actividad de un hueco del botín, o nil si no es farmeo (viene de un objeto de las
-- bolsas: desencantar, abrir una caja)
function Farm.Classify(guid, fishing, spellAct)
  if fishing then return "fishing" end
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

-- El id de la criatura de un GUID de botín ("Creature-0-[servidor]-[instancia]-[zona]-
-- [npcID]-[spawn]", también "Vehicle-"), o nil (objetos, mascotas, bolsas, pesca)
local NPC_GUID = { Creature = true, Vehicle = true }
function Farm.NpcID(guid)
  if type(guid) ~= "string" then return nil end
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
  if not (kind and NPC_GUID[kind]) then return nil end
  id = tonumber(id)
  return id and id > 0 and id or nil
end

-- Las actividades que apuntan qué criaturas se despojan (acts.mobs)
local MOB_ACTS = { mobs = true, skinning = true, pickpocket = true }
Farm.MOB_ACTS = MOB_ACTS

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
  local fishing = IsFishingLoot and IsFishingLoot() and true or false
  local spellAct = lastSpell and (Clock() - lastSpell.at <= Farm.SPELL_WINDOW) and lastSpell.act or nil
  lastSpell = nil
  local n = GetNumLootItems and GetNumLootItems() or 0
  for slot = 1, n do
    local guid = GetLootSourceInfo and GetLootSourceInfo(slot) or nil
    local act = Farm.Classify(guid, fishing, spellAct)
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
  local a = seg.acts[act]
  if not a then a = { money = 0, loots = 0, items = {} } seg.acts[act] = a end
  if itemID then a.items[itemID] = (a.items[itemID] or 0) + qty end
  if money then a.money = a.money + money end
  if win then
    if not win.counted[act] then
      win.counted[act] = true
      a.loots = a.loots + 1
      -- (y cada criatura de la ventana que dio algo de esta actividad, una vez)
      local mobs = win.mobs and win.mobs[act]
      if mobs and next(mobs) then
        if type(a.mobs) ~= "table" then a.mobs = {} end
        for _, npcID in pairs(mobs) do a.mobs[npcID] = (a.mobs[npcID] or 0) + 1 end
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
    coins = {},
  }
  for _, fmt in ipairs({ YOU_LOOT_MONEY, LOOT_MONEY_SPLIT, YOU_LOOT_MONEY_GUILD, LOOT_MONEY_SPLIT_GUILD }) do
    local p = ToPattern(fmt)
    if p then patterns.money[#patterns.money + 1] = p end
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
  Count(cur, "mobs", nil, nil, nil, copper) -- (tu parte del dinero que despojó otro del grupo)
end

local function OnZoneChanged()
  local cur = Farm.Current()
  if not (cur and cur.running) then return end
  Tick(cur) -- (lo de hasta ahora, al tramo de antes)
  local id, zone, instance = Farm.PlayerMap()
  cur.mapID = id
  SegFor(cur, id, zone, instance)
  Changed()
end

-- Al entrar (también tras recargar): la sesión en marcha sigue, sin el tiempo de fuera
local function OnLogin()
  if not ES.FarmEnabled() then Listen(false) return end
  if type(ES.db.farm) ~= "table" then return end -- (nunca ha farmeado: no se crea nada)
  local cur = Farm.Current()
  CleanPaths(Farm.DB())
  if not cur then return end
  if cur.running then
    cur.mark = Now()
    local id, zone, instance = Farm.PlayerMap()
    cur.mapID = id
    SegFor(cur, id, zone, instance)
    Listen(true)
  else
    cur.mark = nil
  end
end

-- Al salir o recargar: lo contado hasta ahora queda guardado
local function OnLogout()
  if type(ES.db.farm) ~= "table" then return end
  local cur = Farm.Current()
  if cur and cur.running then
    Tick(cur)
    cur.mark = nil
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
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a1 == "player" and Farm.GATHER_SPELLS[a3] then lastSpell = { act = Farm.GATHER_SPELLS[a3], at = Clock() } end
  elseif event == "ZONE_CHANGED_NEW_AREA" then OnZoneChanged()
  elseif event == "PLAYER_LOGIN" then
    listening = false
    if pathTicker then pathTicker:Cancel() pathTicker = nil end
    OnLogin()
  elseif event == "PLAYER_LOGOUT" then OnLogout()
  end
end)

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

-- Lo que vale una unidad: lo que deja venderla en la AH (el mínimo del último escaneo
-- menos la comisión) o lo que paga el vendedor: el elegido o, si no, el mayor.
-- Devuelve valor, "ah" / "vendor" y los dos precios (ah, vendor; 0 si no hay)
function Farm.ItemValue(itemID)
  local scan = ES.db and ES:CurrentScan()
  local entry = scan and scan.items and scan.items[itemID]
  local ah = entry and entry.minUnit and entry.minUnit * (1 - Farm.AH_CUT) or 0
  local vendor = ES:VendorSellPrice(itemID) or 0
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
function Farm.AlsoOf(co, time)
  local out = {}
  if type(co) ~= "table" or not time or time <= 0 then return out end
  for _, a in ipairs(Farm.ACTIVITIES) do
    if (co[a] or 0) / time >= Farm.ALSO_SHARE then out[#out + 1] = a end
  end
  local rank = {}
  for i, a in ipairs(out) do rank[a] = i end
  table.sort(out, function(a, b)
    if co[a] ~= co[b] then return co[a] > co[b] end
    return rank[a] < rank[b]
  end)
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
      for act, t in pairs(acts) do
        if type(t) == "table" then
          local row = Row(mapID, act)
          row.time = row.time + (t.time or 0)
          row.money = row.money + (t.money or 0)
          for itemID, n in pairs(t.items or {}) do row.items[itemID] = (row.items[itemID] or 0) + n end
        end
      end
    end
  end
  for _, s in ipairs(farm.sessions) do
    for _, seg in ipairs(s.segs or {}) do
      for act, a in pairs(seg.acts or {}) do
        local row = Row(seg.mapID, act, seg.zone)
        -- El tiempo que comparte con las otras actividades del tramo (farm-cards-like-web)
        for other in pairs(seg.acts) do
          if other ~= act then
            row.co = row.co or {}
            row.co[other] = (row.co[other] or 0) + (seg.time or 0)
          end
        end
        row.time = row.time + (seg.time or 0)
        row.money = row.money + (a.money or 0)
        row.sessions = row.sessions + 1
        for itemID, n in pairs(a.items or {}) do row.items[itemID] = (row.items[itemID] or 0) + n end
      end
    end
  end
  for _, row in ipairs(list) do
    row.value = Farm.Value(row.items, row.money)
    row.perHour = Farm.PerHour(row.value, row.time)
    row.also = Farm.AlsoOf(row.co, row.time)
    row.co = nil
  end
  table.sort(list, function(a, b)
    local pa, pb = a.perHour or -1, b.perHour or -1
    if pa ~= pb then return pa > pb end
    if a.mapID ~= b.mapID then return a.mapID < b.mapID end
    return a.activity < b.activity
  end)
  return list
end

-- Los despojos de tus sesiones guardadas en un spot (zona y actividad), para el % de
-- botín de la vista de detalle: { loots, time, items = { [itemID] = n } }. Solo cuentan
-- los tramos que apuntan sus despojos (acts.loots > 0); los de totals no los tienen
function Farm.SpotLoots(mapID, activity)
  local out = { loots = 0, time = 0, items = {} }
  local farm = Farm.DB()
  for _, s in ipairs(farm and farm.sessions or {}) do
    for _, seg in ipairs(s.segs or {}) do
      local a = seg.mapID == mapID and type(seg.acts) == "table" and seg.acts[activity]
      if type(a) == "table" and type(a.loots) == "number" and a.loots > 0 then
        out.loots = out.loots + a.loots
        out.time = out.time + (seg.time or 0)
        for itemID, n in pairs(a.items or {}) do out.items[itemID] = (out.items[itemID] or 0) + n end
      end
    end
  end
  return out
end

-- Las criaturas que despojaste en un spot (acts.mobs de tus sesiones y de totals):
-- { [npcID] = despojos }, o nil si ninguna sesión lo apunta (las de antes no lo tienen)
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
  local zone = farm.totals[mapID]
  local t = type(zone) == "table" and zone[activity]
  if type(t) == "table" then Add(t.mobs) end
  for _, s in ipairs(farm.sessions) do
    for _, seg in ipairs(type(s) == "table" and s.segs or {}) do
      local a = seg.mapID == mapID and type(seg.acts) == "table" and seg.acts[activity]
      if type(a) == "table" then Add(a.mobs) end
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
