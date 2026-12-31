local _, ES = ...

---------------------------------------------------------------------------
-- Herramientas del desarrollador. ESTE ARCHIVO NO SE PUBLICA: en el .toc va dentro
-- de #@do-not-package@ (el empaquetador de CurseForge quita esas líneas) y .pkgmeta y
-- tools/package.py lo dejan fuera del zip. Los jugadores no tienen estos comandos.
--
--   /cj whatsnew            todas las novedades (como mucho 3), sin contar como vistas
--   /cj whatsnew 0.55.0     solo las de esa versión
--   /cj hoy                 «Tus ventas», «Con Ganar dinero» y Enfriamientos en Mi oro, con tus datos, hasta /reload; otra vez, los quita
--   /cj esquina             el globo que enseña a agrandar la ventana, otra vez
--   /cj mem                 en qué se va la memoria del addon (estimado, por partes) y
--                           cuánto había en cada momento de la entrada
--   /cj mem clear           cuánto libera vaciar cada caché
--   /cj cpu                 empieza a cronometrar lo que corre aunque no abras la ventana
--                           (el asistente, las bolsas, el chat...); otra vez: el resultado
--   /cj cpu reset           vuelve a empezar
--   /cj sonda               enciende / apaga la sonda del botín (change add-farming-tab,
--                           tarea 1.1); /cj sonda borrar vacía lo apuntado
--   /cj sonda correo        enciende / apaga la sonda del correo (change
--                           invest-mail-sales, tarea 1.1); /cj sonda correo borrar
--   /cj farmeo on | off     enciende / apaga Farmeo, en desarrollo (pestaña, panel, aviso
--                           de zona, su opción y la grabación; ES.FarmEnabled, Core.lua).
--                           Con este archivo cargado está encendido por defecto; off se
--                           guarda en la cuenta (ES.db.devFarm = false) y vale tras
--                           /reload. Con Farmeo apagado, /cj farmeo dice cómo está
---------------------------------------------------------------------------

-- Esta es la copia del desarrollador: Farmeo encendido salvo /cj farmeo off (Core.lua lo
-- mira en ADDON_LOADED, cuando ya se han cargado todos los archivos)
ES.devToolsLoaded = true

-- Bytes aproximados de un valor y lo que cuelga de él (Lua 5.1 de 64 bits: tabla 56,
-- casilla de array 16, nodo del hash 40 redondeado a potencia de 2, cadena 24 + largo).
-- `seen` comparte lo ya contado: lo que cuelga de dos sitios cuenta en el primero
local function Size(v, seen)
  local t = type(v)
  if t == "string" then
    if seen[v] then return 0 end
    seen[v] = true
    return 24 + #v
  end
  if t ~= "table" or seen[v] then return 0 end
  seen[v] = true
  local n = #v
  local hash = 0
  local bytes = 56 + n * 16
  for k, x in pairs(v) do
    if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then hash = hash + 1 end
    bytes = bytes + Size(k, seen) + Size(x, seen)
  end
  local nodes = 1
  while nodes < hash do nodes = nodes * 2 end
  return bytes + (hash > 0 and nodes * 40 or 0)
end

-- Memoria del addon ahora (KB), tras recoger la basura
local function AddonKB()
  collectgarbage("collect")
  local Update = (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage) or UpdateAddOnMemoryUsage
  local Usage = (C_AddOns and C_AddOns.GetAddOnMemoryUsage) or GetAddOnMemoryUsage
  if Update then Update() end
  return Usage and Usage("CraftersJournal") or 0
end

-- Cuándo crece: la memoria en cada momento de la entrada (para /cj mem)
local timeline = {}
local function Mark(label) timeline[#timeline + 1] = { label, AddonKB() } end
Mark("archivos cargados")
-- Lo que ocupan el código y sus constantes (estimado): la memoria con los archivos
-- cargados menos los datos que cuelgan de ES en ese momento. (Este archivo va casi al
-- final del .toc: lo que se carga después no cuenta, es poco)
local codeKB = math.max(0, timeline[1][2] - Size(ES, {}) / 1024)
do
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do f:RegisterEvent(e) end
  local entered
  f:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" and name ~= "CraftersJournal" then return end
    Mark(event)
    if event == "PLAYER_ENTERING_WORLD" and not entered and C_Timer then
      entered = true
      for _, s in ipairs({ 3, 6, 10, 20, 40, 90 }) do C_Timer.After(s, function() Mark("+" .. s .. " s") end) end
    end
  end)
end

-- Cuánto libera vaciar cada caché que se puede vaciar sin romper nada (se rehace al usarla)
local function ClearReport()
  local function Freed(label, fn)
    local before = AddonKB()
    pcall(fn)
    ES:Print(string.format("  %6.2f MB  %s", (before - AddonKB()) / 1024, label))
  end
  ES:Print("Vaciando cachés (lo que libera cada una):")
  Freed("rutas de la portada (homePlanCache)", function() ES:ClearHomeCache() end)
  Freed("Ganar dinero (Earn)", function() ES.Earn:Clear() end)
  Freed("Merchant's Favor", function() ES.Favor.Clear() end)
  Freed("demanda de TSM", function() ES.Market.ClearTSM() end)
end

local function MemoryReport()
  local total = AddonKB()
  local seen, rows = {}, {}
  local function Add(name, v) rows[#rows + 1] = { name, Size(v, seen) } end
  -- Primero lo guardado (por clave), los datos y los textos (las páginas apuntan a
  -- ellos: así no se les cuentan); después las rutas calculadas de cada profesión, el
  -- resto de ES y las cachés de variables locales (ES.MemPart)
  for k, v in pairs(ES.db or {}) do Add("db." .. tostring(k), v) end
  Add("Data", ES.Data)
  Add("Locales", ES.Locales)
  local plans = {}
  for _, page in ipairs(ES.professionPages or {}) do plans[#plans + 1] = { page.plan, page.lines } end
  Add("rutas calculadas (páginas de profesión)", plans)
  Add("rutas de la portada (homePlanCache)", ES.homePlanCache)
  for k, v in pairs(ES) do
    if type(v) == "table" and k ~= "db" and k ~= "Data" and k ~= "Locales" and k ~= "MemParts" then Add("ES." .. tostring(k), v) end
  end
  for _, part in ipairs(ES.MemParts or {}) do
    local ok, v = pcall(part.get)
    if ok then Add("local: " .. part.name, v) end
  end
  rows[#rows + 1] = { "código y constantes (estimado al cargar)", codeKB * 1024 }
  table.sort(rows, function(a, b) return a[2] > b[2] end)
  local reached = 0
  for _, r in ipairs(rows) do reached = reached + r[2] end
  ES:Print(string.format("Memoria: %.1f MB en total (tras recoger la basura); %.1f MB localizados (estimado)",
    total / 1024, reached / 1048576))
  for i = 1, math.min(25, #rows) do
    if rows[i][2] < 50 * 1024 then break end
    ES:Print(string.format("  %6.2f MB  %s", rows[i][2] / 1048576, rows[i][1]))
  end
  ES:Print(string.format("  %6.2f MB  el resto (marcos de la ventana, funciones creadas al pintar...)",
    math.max(0, total / 1024 - reached / 1048576)))
  ES:Print("Al entrar (MB, tras recoger la basura):")
  local prev
  for _, m in ipairs(timeline) do
    ES:Print(string.format("  %6.2f  %s%s", m[2] / 1024, m[1],
      prev and string.format("  (%+.2f)", (m[2] - prev) / 1024) or ""))
    prev = m[2]
  end
end
ES.MemoryReport, ES.MemoryClearReport = MemoryReport, ClearReport -- (pruebas)

---------------------------------------------------------------------------
-- /cj cpu: cuánto tiempo se lleva lo que corre fuera de la ventana. Sin el perfilado
-- del juego (scriptProfile, que ralentiza todo): se cronometran con debugprofilestop
-- las funciones de abajo (las que se llamen por su tabla, ES.Assistant.Refresh...) y
-- el OnUpdate del asistente (la flecha, 20 veces por segundo). Con scriptProfile
-- activo (/console scriptProfile 1 y /reload), también el total del addon
---------------------------------------------------------------------------
local CPU_TARGETS = {
  { "Assistant", "Refresh", "asistente: releer la ruta" },
  { nil, "RefreshAfterBags", "bolsas cambiadas" },
  { nil, "RefreshAfterLearn", "receta aprendida" },
  { nil, "RouteLines", "filas de la ruta" },
  { "Earn", "Ideas", "Ganar dinero: ideas" },
  { "Planner", "Plan", "calcular una ruta" },
  { "Ledger", "OnChatLine", "chat: compras en la AH" },
  { "Market", "Index", "índice de mercado" },
}
local cpu = { stats = {}, installed = {} }

local function Count(s, t, ...)
  local d = debugprofilestop() - t
  s.n, s.ms = s.n + 1, s.ms + d
  if d > s.max then s.max = d end
  return ...
end

local function Stat(label)
  local s = cpu.installed[label]
  if not s then
    s = { label = label, n = 0, ms = 0, max = 0 }
    cpu.installed[label] = s
    cpu.stats[#cpu.stats + 1] = s
  end
  return s
end

local function InstallCPU()
  for _, t in ipairs(CPU_TARGETS) do
    local owner = t[1] and ES[t[1]] or ES
    local f = owner and owner[t[2]]
    if type(f) == "function" and not cpu.installed[t[3]] then
      local s = Stat(t[3])
      owner[t[2]] = function(...) return Count(s, debugprofilestop(), f(...)) end
    end
  end
  -- La flecha del asistente (su OnUpdate), si ya existe y no se ha cronometrado
  local frame = ES.Assistant and ES.Assistant.Frame and ES.Assistant.Frame()
  if frame and not cpu.installed["asistente: flecha (OnUpdate)"] and not (InCombatLockdown and InCombatLockdown()) then
    local h = frame:GetScript("OnUpdate")
    if h then
      local s = Stat("asistente: flecha (OnUpdate)")
      frame:SetScript("OnUpdate", function(self, elapsed) return Count(s, debugprofilestop(), h(self, elapsed)) end)
    end
  end
end

local function AddonCPU()
  if not (GetCVar and GetCVar("scriptProfile") == "1") then return nil end
  local Update = (C_AddOns and C_AddOns.UpdateAddOnCPUUsage) or UpdateAddOnCPUUsage
  local Usage = (C_AddOns and C_AddOns.GetAddOnCPUUsage) or GetAddOnCPUUsage
  if not (Update and Usage) then return nil end
  Update()
  return Usage("CraftersJournal")
end

local function ResetCPU()
  for _, s in ipairs(cpu.stats) do s.n, s.ms, s.max = 0, 0, 0 end
  cpu.started, cpu.addon0 = GetTime(), AddonCPU()
end

local function CPUReport()
  local secs = math.max(1, GetTime() - cpu.started)
  ES:Print(string.format("CPU en %d s (ms en total, ms por segundo, llamadas, la más larga):", secs))
  table.sort(cpu.stats, function(a, b) return a.ms > b.ms end)
  for _, s in ipairs(cpu.stats) do
    if s.n > 0 then
      ES:Print(string.format("  %8.1f ms  %6.2f ms/s  %6d×  máx %6.1f ms  %s", s.ms, s.ms / secs, s.n, s.max, s.label))
    end
  end
  local now = AddonCPU()
  if now and cpu.addon0 then
    ES:Print(string.format("  Todo el addon (scriptProfile): %.1f ms, %.2f ms/s", now - cpu.addon0, (now - cpu.addon0) / secs))
  else
    ES:Print("  (el total del addon: /console scriptProfile 1 y /reload; luego vuelve a desactivarlo, ralentiza)")
  end
end

-- /cj cpu: la primera vez empieza; las siguientes, el resultado. /cj cpu reset: de cero
local function CPUCommand(arg)
  if not debugprofilestop then return end
  InstallCPU()
  if not cpu.started or arg == "reset" then
    ResetCPU()
    ES:Print("Cronometrando. Juega un rato (questea, saquea...) y escribe /cj cpu para ver el resultado.")
    return
  end
  CPUReport()
end
ES.CPUCommand = CPUCommand -- (pruebas)

---------------------------------------------------------------------------
-- /cj sonda: apunta en CraftersJournalDB.devProbe lo que da el juego al recolectar y
-- despojar (hechizos del jugador, cada hueco del botín con su origen, el chat de
-- botín y de dinero, el mapa), para comprobar en Forever la tabla D1 del diseño de
-- add-farming-tab. Temporal: se quita al cerrar la tarea 1.1. Tras farmear, /reload
-- para que el juego guarde el archivo.
---------------------------------------------------------------------------
local PROBE_MAX = 3000 -- eventos como mucho
local probe = { on = false }

local function ProbeData()
  if not ES.db then return nil end
  ES.db.devProbe = ES.db.devProbe or { events = {} }
  return ES.db.devProbe
end

-- El mapa de ahora: el más concreto y el de la zona que lo contiene
local function ProbeMap()
  local m = { zone = GetRealZoneText and GetRealZoneText(), sub = GetSubZoneText and GetSubZoneText() }
  if IsInInstance then m.instance, m.instanceType = IsInInstance() end
  local best = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  m.best = best
  local id, guard = best, 0
  while id and C_Map.GetMapInfo and guard < 10 do
    local info = C_Map.GetMapInfo(id)
    if not info then break end
    m.chain = m.chain or {}
    m.chain[#m.chain + 1] = { id = info.mapID, type = info.mapType, name = info.name }
    id, guard = info.parentMapID, guard + 1
    if id == 0 then break end
  end
  return m
end

local function ProbeAdd(rec)
  local d = ProbeData()
  if not d then return end
  if #d.events >= PROBE_MAX then
    if probe.on then
      probe.on = false
      probe.frame:UnregisterAllEvents()
      ES:Print("Sonda: lleno (" .. PROBE_MAX .. " eventos). Apagada; haz /reload para guardar.")
    end
    return
  end
  rec.t = GetTime and math.floor(GetTime() * 1000) / 1000
  rec.server = GetServerTime and GetServerTime()
  rec.group = IsInGroup and IsInGroup() or false
  d.events[#d.events + 1] = rec
end

-- Cada hueco del botín: tipo, objeto, cantidad y sus orígenes (GUID y cantidad)
local function ProbeLoot(event, autoLoot)
  local slots = {}
  local n = GetNumLootItems and GetNumLootItems() or 0
  for i = 1, n do
    local s = { slot = i }
    if GetLootSlotType then s.type = GetLootSlotType(i) end
    if GetLootSlotInfo then
      local ok, _, name, qty = pcall(GetLootSlotInfo, i)
      if ok then s.name, s.qty = name, qty end
    end
    local link = GetLootSlotLink and GetLootSlotLink(i)
    s.item = link and tonumber(link:match("item:(%d+)"))
    if GetLootSourceInfo then
      local r = { pcall(GetLootSourceInfo, i) }
      if r[1] then
        s.sources = {}
        for k = 2, #r, 2 do s.sources[#s.sources + 1] = { guid = r[k], qty = r[k + 1] } end
      else
        s.sourceError = tostring(r[2])
      end
    end
    slots[#slots + 1] = s
  end
  local fishing = IsFishingLoot and IsFishingLoot() or false
  ProbeAdd({ e = event, auto = autoLoot, fishing = fishing, slots = slots, map = ProbeMap() })
  local first = slots[1] and slots[1].sources and slots[1].sources[1]
  ES:Print(string.format("Sonda: %s, %d huecos, origen %s%s", event, n,
    first and tostring(first.guid):match("^(%a+)") or "?", fishing and ", pesca" or ""))
end

local function ProbeOnEvent(_, event, ...)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, castGUID, spellID = ...
    if unit ~= "player" then return end
    local name = GetSpellInfo and GetSpellInfo(spellID)
    ProbeAdd({ e = event, spell = spellID, name = name, cast = castGUID })
  elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
    ProbeLoot(event, ...)
  elseif event == "CHAT_MSG_LOOT" or event == "CHAT_MSG_MONEY" then
    ProbeAdd({ e = event, msg = (...) })
  elseif event == "LOOT_SLOT_CLEARED" then
    ProbeAdd({ e = event, slot = (...) })
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    ProbeAdd({ e = event, map = ProbeMap() })
  else
    ProbeAdd({ e = event })
  end
end

local PROBE_EVENTS = { "LOOT_READY", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED", "CHAT_MSG_LOOT",
  "CHAT_MSG_MONEY", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE" }

local function ProbeCommand(arg)
  local d = ProbeData()
  if not d then return end
  if arg == "borrar" or arg == "clear" then
    d.events = {}
    ES:Print("Sonda: vaciada.")
    return
  end
  probe.frame = probe.frame or CreateFrame("Frame")
  if probe.on then
    probe.on = false
    probe.frame:UnregisterAllEvents()
    ES:Print(string.format("Sonda: apagada, %d eventos apuntados. Haz /reload para que se guarden.", #d.events))
    return
  end
  probe.on = true
  probe.frame:SetScript("OnEvent", ProbeOnEvent)
  for _, e in ipairs(PROBE_EVENTS) do pcall(probe.frame.RegisterEvent, probe.frame, e) end
  if not (probe.frame.RegisterUnitEvent and pcall(probe.frame.RegisterUnitEvent, probe.frame, "UNIT_SPELLCAST_SUCCEEDED", "player")) then
    pcall(probe.frame.RegisterEvent, probe.frame, "UNIT_SPELLCAST_SUCCEEDED")
  end
  ProbeAdd({ e = "PROBE_ON", map = ProbeMap(), locale = GetLocale and GetLocale(), build = GetBuildInfo and select(4, GetBuildInfo()) })
  ES:Print("Sonda: encendida. Despoja, desuella, mina, herboriza, pesca, abre un cofre y desencanta; luego /cj sonda y /reload.")
end
ES.ProbeCommand = ProbeCommand -- (pruebas)

---------------------------------------------------------------------------
-- /cj sonda correo: apunta en CraftersJournalDB.devMailProbe lo que da el juego en el
-- buzón (change invest-mail-sales, tarea 1.1): cabecera y factura de cada correo al
-- abrir el buzón y al cambiar, y al cobrar (TakeInboxMoney, AutoLootMailItem,
-- TakeInboxItem) lo que se lee justo después y medio segundo más tarde. Así se ve si
-- Forever da las unidades vendidas (count, la 11.ª de GetInboxInvoiceInfo) y si la
-- factura se lee al cobrar con «Abrir todo». También dice en el chat lo de cada correo
-- cobrado. Tras cobrar, /cj sonda correo y /reload para que se guarde el archivo.
-- Temporal: se quita al cerrar la tarea 1.1.
---------------------------------------------------------------------------
local MAIL_PROBE_MAX = 400
local mailProbe = { on = false, seen = {} }
local HEADER_FIELDS = { "packageIcon", "stationeryIcon", "sender", "subject", "money", "COD", "daysLeft",
  "itemCount", "wasRead", "wasReturned", "textCreated", "canReply", "isGM" }
local INVOICE_FIELDS = { "invoiceType", "itemName", "playerName", "bid", "buyout", "deposit", "consignment",
  "moneyDelay", "etaHour", "etaMin", "count", "commerceAuction" }

local function MailProbeData()
  if not ES.db then return nil end
  ES.db.devMailProbe = ES.db.devMailProbe or { events = {} }
  return ES.db.devMailProbe
end

-- Lo que devuelve una función con nombres: { campo = valor, returns = cuántos devolvió }
-- (o { error = ... })
local function Pack(...) return { n = select("#", ...), ... } end
local function Named(fields, fn, ...)
  if not fn then return { missing = true } end
  local r = Pack(pcall(fn, ...))
  if not r[1] then return { error = tostring(r[2]) } end
  local out = { returns = r.n - 1 }
  for i = 2, r.n do
    local v = r[i]
    if type(v) == "table" or type(v) == "function" or type(v) == "userdata" then v = tostring(v) end
    out[fields[i - 1] or ("r" .. (i - 1))] = v
  end
  return out
end

-- Todo lo de un correo: cabecera, factura y el primer objeto adjunto
local function MailSnapshot(index)
  local s = { index = index }
  s.header = Named(HEADER_FIELDS, GetInboxHeaderInfo, index)
  s.invoice = Named(INVOICE_FIELDS, GetInboxInvoiceInfo, index)
  if GetInboxItemLink then
    local ok, link = pcall(GetInboxItemLink, index, 1)
    if ok and link then s.itemLink = link end
  end
  if GetInboxItem then s.item = Named({ "name", "itemID", "texture", "count", "quality", "canUse" }, GetInboxItem, index, 1) end
  return s
end

local function MailProbeAdd(rec)
  local d = MailProbeData()
  if not d then return end
  if #d.events >= MAIL_PROBE_MAX then
    if mailProbe.on then
      mailProbe.on = false
      if mailProbe.frame then mailProbe.frame:UnregisterAllEvents() end
      ES:Print("Sonda correo: lleno (" .. MAIL_PROBE_MAX .. " eventos). Apagada; haz /reload para guardar.")
    end
    return
  end
  rec.t = GetTime and math.floor(GetTime() * 1000) / 1000
  rec.server = GetServerTime and GetServerTime()
  rec.money = GetMoney and GetMoney()
  d.events[#d.events + 1] = rec
end

-- Al abrir el buzón o cambiar: cada correo, una vez (los que ya se vieron igual, no)
local function MailProbeInbox(event)
  local n, total = 0, 0
  if GetInboxNumItems then n, total = GetInboxNumItems() end
  local mails = {}
  for i = 1, n or 0 do
    local snap = MailSnapshot(i)
    local h, v = snap.header, snap.invoice
    local key = table.concat({ tostring(h.subject), tostring(h.money), tostring(h.daysLeft), tostring(v.invoiceType),
      tostring(v.bid), tostring(v.count) }, "|")
    if not mailProbe.seen[key] then
      mailProbe.seen[key] = true
      mails[#mails + 1] = snap
    end
  end
  MailProbeAdd({ e = event, count = n, total = total, mails = mails })
end

-- Al cobrar: lo de ese correo justo después y medio segundo después
local function MailProbeTake(fn, index)
  if not mailProbe.on then return end
  local now = MailSnapshot(index)
  MailProbeAdd({ e = fn, index = index, after = now })
  local h, v = now.header, now.invoice
  ES:Print(string.format("Sonda correo: %s(%s): %s · %s · factura %s, %s x%s, bid %s, comisión %s",
    fn, tostring(index), tostring(h.subject), ES.Money and h.money and ES.Money(h.money) or tostring(h.money),
    tostring(v.invoiceType), tostring(v.itemName), tostring(v.count), tostring(v.bid), tostring(v.consignment)))
  if C_Timer and C_Timer.After then
    C_Timer.After(0.5, function()
      if mailProbe.on then MailProbeAdd({ e = fn .. "+0.5s", index = index, after = MailSnapshot(index) }) end
    end)
  end
end

local MAIL_PROBE_EVENTS = { "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "CLOSE_INBOX_ITEM", "MAIL_SUCCESS",
  "MAIL_FAILED", "PLAYER_MONEY", "CHAT_MSG_SYSTEM" }

local function MailProbeOnEvent(_, event, ...)
  if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" then
    MailProbeInbox(event)
  elseif event == "CHAT_MSG_SYSTEM" then
    MailProbeAdd({ e = event, msg = (...) })
  else
    MailProbeAdd({ e = event, arg = (...) })
  end
end

local function MailProbeCommand(arg)
  local d = MailProbeData()
  if not d then return end
  if arg == "borrar" or arg == "clear" then
    d.events = {}
    mailProbe.seen = {}
    ES:Print("Sonda correo: vaciada.")
    return
  end
  mailProbe.frame = mailProbe.frame or CreateFrame("Frame")
  if mailProbe.on then
    mailProbe.on = false
    mailProbe.frame:UnregisterAllEvents()
    ES:Print(string.format("Sonda correo: apagada, %d eventos apuntados. Haz /reload para que se guarden.", #d.events))
    return
  end
  mailProbe.on = true
  mailProbe.seen = {}
  mailProbe.frame:SetScript("OnEvent", MailProbeOnEvent)
  for _, e in ipairs(MAIL_PROBE_EVENTS) do pcall(mailProbe.frame.RegisterEvent, mailProbe.frame, e) end
  -- (los ganchos, una vez: hooksecurefunc no se quita; con la sonda apagada no hacen nada)
  if not mailProbe.hooked and hooksecurefunc then
    mailProbe.hooked = true
    for _, fn in ipairs({ "TakeInboxMoney", "AutoLootMailItem", "TakeInboxItem" }) do
      if _G[fn] then hooksecurefunc(fn, function(index) MailProbeTake(fn, index) end) end
    end
  end
  local strings = {}
  for _, k in ipairs({ "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT",
    "AUCTION_REMOVED_MAIL_SUBJECT", "AUCTION_OUTBID_MAIL_SUBJECT", "ERR_AUCTION_SOLD_S", "ERR_AUCTION_WON_S" }) do
    strings[k] = _G[k]
  end
  MailProbeAdd({ e = "PROBE_ON", locale = GetLocale and GetLocale(), build = GetBuildInfo and select(4, GetBuildInfo()),
    strings = strings })
  if MailFrame and MailFrame.IsShown and MailFrame:IsShown() then MailProbeInbox("ALREADY_OPEN") end
  ES:Print("Sonda correo: encendida. Abre el buzón y cobra ventas de la AH (una a mano y otras con «Abrir todo»); luego /cj sonda correo y /reload.")
end
ES.MailProbeCommand = MailProbeCommand -- (pruebas)

---------------------------------------------------------------------------
-- /cj farmeo on | off: el interruptor de Farmeo (en desarrollo). Aquí, encendido por
-- defecto (nada guardado); off guarda false. Para los jugadores no existe (este archivo
-- no se publica): Farmeo queda apagado y no hay nada de él
---------------------------------------------------------------------------
local function FarmSwitchCommand(arg)
  local L = ES.L
  if arg == "on" or arg == "off" then
    if arg == "off" then ES.db.devFarm = false else ES.db.devFarm = nil end
  elseif arg ~= "" then
    ES:Print(L["Uso: /cj farmeo on | off"])
    return
  end
  local on = ES.db.devFarm ~= false
  ES:Print(on and L["Farmeo (en desarrollo): activado."] or L["Farmeo (en desarrollo): desactivado."])
  if on ~= ES.FarmAvailable() then
    ES:Print(L["Haz /reload para aplicar el cambio."])
  elseif arg == "" then
    ES:Print(L["Uso: /cj farmeo on | off"])
  end
end
ES.FarmSwitchCommand = FarmSwitchCommand -- (pruebas)

-- Lo llama el comando /cj (Core.lua) antes que los suyos. Devuelve true si era de aquí
function ES.DevCommand(msg)
  -- (con Farmeo encendido, /cj farmeo a secas abre el panel, como /cj farm)
  local farmArg = msg:match("^farmeo%s+(%S+)%s*$")
  if msg == "hoy" then
    local g = _G.CraftersJournalCommunity
    if type(g) ~= "table" then g = { v = 1, farms = {} } _G.CraftersJournalCommunity = g end
    if type(g.cards) == "table" and g.cards.sample then g.cards = nil
    elseif ES.AppCard("cooldowns") and ES.AppCard("sales") and ES.AppCard("earn") then
      ES:Print("La app ya trae tus tarjetas de miembro: no hace falta encenderlas.")
      return true
    else g.cards = { sample = true, cooldowns = time() + 86400, sales = time() + 86400, earn = time() + 86400 } end
    ES:Print(g.cards and "«Tus ventas», «Con Ganar dinero» y Enfriamientos: encendidas para probarlas. Otra vez /cj hoy, o /reload, las quita." or "Tarjetas de miembro: apagadas.")
    ES:ShowMainFrame("gold")
    ES:RenderGold()
    return true
  end
  if farmArg or (msg == "farmeo" and not ES.FarmAvailable()) then FarmSwitchCommand(farmArg or "") return true end
  local mailArg = msg:match("^sonda%s+correo%s*(%S*)%s*$") or msg:match("^probe%s+mail%s*(%S*)%s*$")
  if mailArg then MailProbeCommand(mailArg) return true end
  local probeArg = msg:match("^sonda%s*(%S*)%s*$") or msg:match("^probe%s*(%S*)%s*$")
  if probeArg then ProbeCommand(probeArg) return true end
  -- (app-hint-first-install) /cj app: ver el aviso de la app aunque la tengas (bajo Escanear y
  -- encima del botón de la AH); otra vez, como antes. /cj bienvenida: la de una instalación nueva
  if msg:match("^app%s*$") then
    ES.devForceAppPromo = not ES.devForceAppPromo or nil
    ES:UpdateAppPromo()
    ES:Print(ES.devForceAppPromo and "Aviso de la app: visible aunque tengas la app (abre la subasta para verlo encima del botón)."
      or "Aviso de la app: como lo ve el jugador.")
    return true
  end
  if msg:match("^bienvenida%s*$") then
    ES:ShowWhatsNew({ { version = ES.AddonVersion(), items = { ES.APP_HINT } } }, true, true)
    return true
  end
  if msg:match("^esquina%s*$") then
    ES.db.stretchTipSeen = nil
    local f = ES:GetMainFrame()
    if f:IsShown() then ES:RefreshStretchTip() else f:Show() end
    return true
  end
  if msg:match("^mem%s*$") then MemoryReport() return true end
  if msg:match("^mem%s+clear%s*$") then ClearReport() return true end
  local cpuArg = msg:match("^cpu%s*(%S*)%s*$")
  if cpuArg then CPUCommand(cpuArg) return true end
  local version = msg:match("^whatsnew%s*(%S*)$")
  if not version then return false end
  local notes = {}
  for _, v in ipairs(ES.WHATS_NEW) do
    if version == "" or v.version == version then notes[#notes + 1] = v end
    if #notes >= 3 then break end
  end
  if #notes == 0 then
    ES:Print("No hay notas de la versión " .. version .. " en ES.WHATS_NEW (WhatsNew.lua).")
  else
    ES:ShowWhatsNew(notes, true)
  end
  return true
end
