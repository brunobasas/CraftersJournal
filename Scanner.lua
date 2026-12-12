local _, ES = ...
local L = ES.L

-- Escaneo completo de la AH. Dos modos (la opción «Modo de escaneo», UsesAuctionator): en
-- el modo Auctionator, el botón Escanear lanza el suyo y el addon lee esas subastas; en
-- modo Crafter's Journal (también sin Auctionator), lo pide el propio addon y el de
-- Auctionator no se lee. En los dos se leen los escaneos completos que pida otro addon
-- que no sea Auctionator. Con cualquiera de las dos APIs:
--  * Clásica: QueryAuctionItems(getAll) + AUCTION_ITEM_LIST_UPDATE
--  * Moderna: C_AuctionHouse.ReplicateItems + REPLICATE_ITEM_LIST_UPDATE
-- Ambas devuelven los mismos campos en el mismo orden por subasta.

local Scanner = { state = "idle" }
ES.Scanner = Scanner

local BATCH_SIZE = 300   -- sin debugprofilestop: subastas por fotograma

-- ms por fotograma que gasta el escaneo al leer, resumir y guardar: el 25 % de lo que
-- dura un fotograma (GetFramerate), entre 2 y 6 ms; 4 ms si el juego no da los fps.
-- Antes eran 12 ms fijos, pensados para cuando el addon era el único que procesaba el
-- escaneo: con Auctionator y otros addons leyéndolo a la vez, el juego perdía fluidez
-- (a 144 fps, un fotograma de 7 ms pasaba a 19)
local BUDGET_SHARE, BUDGET_MIN, BUDGET_MAX, BUDGET_DEFAULT = 0.25, 2, 6, 4
function Scanner.FrameBudget()
  local fps = GetFramerate and GetFramerate()
  if type(fps) ~= "number" or fps ~= fps or fps <= 0 or fps == math.huge then return BUDGET_DEFAULT end
  return math.max(BUDGET_MIN, math.min(BUDGET_MAX, BUDGET_SHARE * 1000 / fps))
end
-- s esperando al servidor; si no responde, se abandona. Con 60 s, en los días de
-- lanzamiento (reinos llenos) se abandonaban escaneos que el servidor sí iba a mandar
local TIMEOUT = 120
-- s que el número de subastas debe quedarse quieto para darlas por recibidas: el
-- servidor las manda por tandas (un escaneo se quedó en 1024 justas con 2 s)
local STABLE_SECONDS = 4
-- (stuck-ah-scan) s como mucho esperando a que el número de subastas se quede quieto
-- una vez que empiezan a llegar. Antes no había límite: si otro addon (ForeverForge)
-- seguía moviendo la lista, el botón se quedaba en «5%» para siempre. Un escaneo
-- completo tarda ~45 s en llegar
local ARRIVE_LIMIT = 300
-- Cada cuántos s se apunta en el registro cómo va la espera (para entender un atasco)
local WAIT_LOG_EVERY = 30
local SERVER_LIMIT = 15 * 60

-- Límite del servidor: el de Forever no responde a un escaneo completo si el
-- anterior fue hace menos de 15 min, aunque el cliente diga que se puede. Así que
-- se cuentan 15 min desde cada petición (la de Auctionator o la de otro addon, que
-- ve el gancho: OnForeignScan) y el botón muestra la cuenta atrás: mejor esperar
-- viendo el tiempo que pulsar y que no pase nada.
-- El límite es de la CUENTA, no del personaje: un escaneo con un personaje gasta el
-- de todos.
-- CraftersJournalDB.lastFullScan["otro addon"] = hora de la última petición (de
-- versiones anteriores, cuando el addon escaneaba por su cuenta, puede haber también
-- una por personaje); cuenta la más reciente de todas.
local OTHER_ADDON = "otro addon"
local function LastFullScan()
  if type(ES.db.lastFullScan) ~= "table" then ES.db.lastFullScan = {} end
  return ES.db.lastFullScan
end

local function LastRequest()
  local last
  for _, t in pairs(LastFullScan()) do
    if type(t) == "number" and (not last or t > last) then last = t end
  end
  return last
end

function Scanner:SecondsUntilNextScan()
  if not ES.db then return 0 end
  local last = LastRequest()
  return last and math.max(0, SERVER_LIMIT - (time() - last)) or 0
end

local frame = CreateFrame("Frame")

-- (qué API pedir en modo Crafter's Journal, y cuál seguir si no hay ganchos: StartWithAuctionator)
local function UseLegacyAPI()
  return QueryAuctionItems ~= nil
end

-- ¿Está Auctionator cargado? (desactivado en la lista de addons no está cargado: cuenta
-- como sin él). Solo para la opción y la cuenta de 15 min de Auctionator: de dónde salen
-- los datos lo dice UsesAuctionator
function Scanner.HasAuctionator()
  return type(Auctionator) == "table"
end

-- ¿Se usa Auctionator? Cargado y con «Auctionator» elegido en el «Modo de escaneo» (ES.db.noAuctionator
-- sin marcar). Dos modos, cada uno con una sola fuente: con Auctionator, su escaneo y su
-- historial de precios; si no («solo Crafter's Journal»), el escaneo del addon y sus días
-- apuntados, y nada leído de Auctionator (PriceHistory, Market:AddonPrice, InvestUI)
function Scanner.UsesAuctionator()
  return Scanner.HasAuctionator() and not (ES.db and ES.db.noAuctionator)
end

local function SetStatus(text)
  if text ~= Scanner.statusText and not text:find("%d+ / %d+") and not text:find("%d+ s") then
    ES:ScanLog("estado: " .. text) -- sin el contador de cada segundo
  end
  Scanner.statusText = text
end

function Scanner:IsBusy()
  return self.state ~= "idle"
end

-- ¿De quién es el escaneo que se está leyendo, si no lo pediste tú con Escanear?
-- "auctionator" (su escaneo automático al abrir la AH, o su botón), "other" (otro addon)
-- o nil (no escaneando, o es tuyo: el del addon o el de Auctionator lanzado con nuestro
-- botón). Para que los botones no enseñen su progreso como si fuera nuestro
-- (show-whose-ah-scan)
function Scanner:ForeignSource()
  if not self:IsBusy() or self.mine or self.source == "own" then return nil end
  return self.source == "auctionator" and "auctionator" or "other"
end

-- Nombre de quién lanzó el escaneo, para los botones: "Auctionator", el nombre del addon
-- que lo pidió (si se supo por la pila de la llamada: Scanner.CallerAddon) u "Otro addon"
function Scanner.ForeignName(source)
  if source == "auctionator" then return "Auctionator" end
  return Scanner.foreignAddon or L["Otro addon"]
end

-- (name-foreign-scan-addon) ¿Qué addon hizo la llamada? Se busca en la pila (debugstack)
-- la primera carpeta de Interface/AddOns que no sea la nuestra ni de Blizzard. nil si no
-- se ve (p. ej. una macro o /run)
function Scanner.CallerAddon(stack)
  if type(stack) ~= "string" then return nil end
  for name in stack:gmatch("[Ii]nterface[/\\][Aa]dd[Oo]ns[/\\]([^/\\]+)[/\\]") do
    if name ~= "CraftersJournal" and not name:find("^Blizzard_") then return name end
  end
  return nil
end

-- Progreso del escaneo (0-1) para el botón de la cabecera: al pedir los datos,
-- WAIT_PROGRESS; al procesarlos, de ahí al 100% según las subastas leídas
local WAIT_PROGRESS = 0.05
local function SetProgress(p)
  Scanner.progress = p
  if ES.OnScanProgress then ES:OnScanProgress(p) end
end

-- `origin`: desde dónde se pidió («botón de la AH», «cabecera», «/cj scan»...), para el
-- registro (open-ah-without-scan: saber quién lanzó un escaneo que no esperabas)
function Scanner:Start(origin)
  ES:ScanLog("Escanear pulsado: " .. tostring(origin or "?"))
  if self:IsBusy() then
    ES:Print(L["Ya hay un escaneo en curso."])
    return
  end
  if not ES:IsAuctionHouseOpen() then
    ES:Print(L["Abre la Casa de Subastas para analizarla."])
    return
  end

  -- No pedir lo que el servidor no va a contestar
  local wait = self:SecondsUntilNextScan()
  if wait > 0 then
    local msg = string.format(L["El servidor solo permite un escaneo completo cada 15 min: podrás volver a escanear en %s."], ES.Countdown(wait))
    ES:Print(msg)
    SetStatus(msg)
    return
  end

  -- En el modo Auctionator, el escaneo lo pide Auctionator y el addon lee esos mismos
  -- datos: un solo escaneo para los dos (el servidor solo deja uno cada 15 min, y el de
  -- Auctionator solo escucha lo que pide él: si pidiera el addon, su botón se quedaría sin
  -- respuesta), y Auctionator guarda su historial de precios, el que usa la pestaña
  -- Inversiones. En ese modo nunca se pide uno propio, tampoco si aún no deja escanear
  if Scanner.UsesAuctionator() then
    local problem = Scanner.AuctionatorProblem()
    if problem then
      ES:Print(problem)
      SetStatus(problem)
      return
    end
    self:StartWithAuctionator(Scanner.AuctionatorFrame())
    return
  end
  self:StartOwn()
end

-- En modo Crafter's Journal (con Auctionator o sin él), el escaneo lo pide el addon (con
-- la API que tenga el cliente)
function Scanner:StartOwn()
  local api
  if UseLegacyAPI() then
    local _, canGetAll = CanSendAuctionQuery()
    if not canGetAll then
      local msg = L["El servidor aún no permite un escaneo completo (quizá otro addon escaneó hace poco). Inténtalo más tarde."]
      ES:Print(msg)
      SetStatus(msg)
      return
    end
    api = "legacy"
  elseif C_AuctionHouse and C_AuctionHouse.ReplicateItems then
    api = "modern"
  else
    ES:Print(L["No se encontró ninguna API de subastas compatible en este cliente."])
    return
  end
  ES:ScanLog("escaneo propio (modo Crafter's Journal)")
  self:Begin(api, nil, true)
end

-- Con Auctionator cargado pero en modo Crafter's Journal, el escaneo propio
-- también gasta el suyo: su escaneo completo no escucha un ReplicateItems que no pidió y
-- lleva su propia cuenta de 15 min (SavedState.TimeOfLastReplicateScan, en sus
-- SavedVariables). Se apunta ahí la hora, la misma que pone él al lanzar el suyo: así su
-- botón de escaneo completo dice cuánto falta y su autoscan espera, en vez de pedir uno al
-- que el servidor no contestará
function Scanner.TellAuctionator(t)
  if not Scanner.HasAuctionator() then return end
  pcall(function()
    local state = Auctionator.SavedState
    if type(state) == "table" then state.TimeOfLastReplicateScan = t end
  end)
end

-- Silencia a otros marcos (la UI de Blizzard, otros addons) mientras llega el escaneo
-- propio: intentar pintar decenas de miles de subastas congela el juego. Siguiendo el
-- escaneo de otro addon no se silencia a nadie: ese addon necesita su evento
function Scanner:MuteOthers(event)
  if not GetFramesRegisteredForEvent then return end
  self.muted = { GetFramesRegisteredForEvent(event) }
  self.mutedEvent = event
  for _, f in ipairs(self.muted) do
    if f ~= frame then f:UnregisterEvent(event) end
  end
end

function Scanner:UnmuteOthers()
  if not self.muted then return end
  for _, f in ipairs(self.muted) do
    if f ~= frame then f:RegisterEvent(self.mutedEvent) end
  end
  self.muted, self.mutedEvent = nil, nil
end

---------------------------------------------------------------------------
-- Escanear con Auctionator. Su escaneo completo es el que lanza su botón Escanear
-- (Auctionator.State.FullScanFrameRef:InitiateScan; el marco lo crea al abrir la AH).
-- El gancho de QueryAuctionItems / ReplicateItems (OnForeignScan) lo sigue y lee esos
-- datos para todo el addon, como el escaneo de cualquier otro addon
---------------------------------------------------------------------------
function Scanner.AuctionatorFrame()
  local st = Auctionator and Auctionator.State
  local f = type(st) == "table" and st.FullScanFrameRef
  if type(f) == "table" and type(f.InitiateScan) == "function" then return f end
end

-- ¿El escaneo completo que se acaba de pedir es el de Auctionator? Su marco se marca «en
-- curso» (inProgress) justo antes de pedirlo, con la AH moderna y con la clásica, y así
-- sigue hasta acabar o cerrar la AH (OnForeignScan: en modo «solo Crafter's Journal» no
-- se lee)
function Scanner.AuctionatorScanning()
  local f = Scanner.AuctionatorFrame()
  return f ~= nil and f.inProgress == true
end

-- ¿Auctionator aún no deja otro escaneo? (su propia cuenta atrás, o ya escaneando)
function Scanner.AuctionatorWaits()
  local f = Scanner.AuctionatorFrame()
  if not f or type(f.CanInitiate) ~= "function" then return false end
  local ok, can = pcall(f.CanInitiate, f)
  return ok and not can
end

-- ¿Qué falta en Auctionator para poder escanear? nil si nada, o si no se usa (entonces
-- escanea el addon). La AH abierta y el límite de 15 min se miran aparte
function Scanner.AuctionatorProblem()
  if not Scanner.UsesAuctionator() then
    return nil
  elseif not Scanner.AuctionatorFrame() then
    -- (su marco de escaneo lo crea al abrirse la AH)
    return L["Auctionator aún no está listo para escanear: espera un momento o vuelve a abrir la AH."]
  elseif Scanner.AuctionatorWaits() then
    return L["Auctionator aún no deja otro escaneo completo: espera a que acabe su cuenta atrás."]
  end
end

-- ¿El botón Escanear de Auctionator (y su autoscan) hará un escaneo en modo resumen?
-- Con la AH moderna (la de Forever) y su opción REPLICATE_SCAN desactivada, la de por
-- defecto, hace un resumen (C_AuctionHouse.SendBrowseQuery: solo el mínimo y las
-- unidades de cada objeto) y no el completo (ReplicateItems), y el addon solo usa
-- escaneos completos. Con la AH clásica siempre hace el completo. Si falta algo de su
-- configuración o da error: falso, como antes de mirarlo. En modo Crafter's Journal,
-- también falso: su botón no es el del addon y no hay nada que avisar
-- (lo mismo sin mirar el modo del addon: lo que hace su escaneo, se lea o no)
local function AuctionatorScansSummary()
  if not Scanner.HasAuctionator() then return false end
  local inc, cfg = Auctionator.IncrementalScan, Auctionator.Config
  -- (Events solo lo define Auctionator con la AH moderna)
  if type(inc) ~= "table" or type(inc.Events) ~= "table" then return false end
  if type(cfg) ~= "table" or type(cfg.Get) ~= "function" or type(cfg.Options) ~= "table" then return false end
  local option = cfg.Options.REPLICATE_SCAN
  if option == nil then return false end
  local ok, replicate = pcall(cfg.Get, option)
  return ok and not replicate
end

function Scanner.AuctionatorSummaryMode()
  return Scanner.UsesAuctionator() and AuctionatorScansSummary()
end

-- Minutos del escaneo automático de Auctionator al abrir la AH (su opción AUTOSCAN,
-- apagada por defecto, y AUTOSCAN_INTERVAL), o nil: apagado, en modo resumen (eso ya
-- tiene su aviso), o si falta algo de su configuración o da error. Solo se lee: el addon
-- nunca cambia la configuración de Auctionator (voluntary-ah-scan)
function Scanner.AuctionatorAutoscan()
  if not Scanner.HasAuctionator() then return nil end
  local cfg = Auctionator.Config
  if type(cfg) ~= "table" or type(cfg.Get) ~= "function" or type(cfg.Options) ~= "table" then return nil end
  local option = cfg.Options.AUTOSCAN
  if option == nil then return nil end
  local ok, on = pcall(cfg.Get, option)
  if not ok or not on or AuctionatorScansSummary() then return nil end
  local minutes
  if cfg.Options.AUTOSCAN_INTERVAL ~= nil then
    local okI, v = pcall(cfg.Get, cfg.Options.AUTOSCAN_INTERVAL)
    minutes = okI and tonumber(v) or nil
  end
  if not minutes or minutes <= 0 then minutes = 15 end
  return math.floor(minutes)
end

-- El escaneo automático de Auctionator al abrir la AH, con precios de menos de 2 h: se
-- dice una vez por sesión, con cómo quitarlo (voluntary-ah-scan). Se mira al oír la
-- petición, con los precios de antes de leerla. No cuenta el que lanza nuestro botón
-- (launchingAuctionator) ni su botón pulsado más tarde (solo en los primeros segundos
-- tras abrir la AH, cuando salta su escaneo automático)
local AUTOSCAN_WINDOW = 5
function Scanner:NoteAuctionatorAutoscan()
  if self.autoscanSaid or self.launchingAuctionator or self:IsBusy() then return end
  if not Scanner.AuctionatorScanning() then return end
  if not ES.ahShownAt or time() - ES.ahShownAt > AUTOSCAN_WINDOW then return end
  local minutes = Scanner.AuctionatorAutoscan()
  if not minutes then return end
  local scan, _, stale = ES:ScanFreshness()
  if not scan or stale then return end
  self.autoscanSaid = true
  ES:ScanLog(string.format("escaneo automático de Auctionator (cada %d min) con precios recientes: se avisa", minutes))
  ES:Print(string.format(L["Auctionator escanea solo al abrir la Casa de Subastas (cada %d min), aunque los precios tienen menos de %s. Si no lo quieres, desactiva su escaneo automático o sube el intervalo en sus opciones."],
    minutes, ES.ScanStaleText()))
  -- (notify-auctionator-autoscan) Y un aviso en la AH, hasta que lo descartes
  if ES.ShowAutoscanNotice then pcall(ES.ShowAutoscanNotice, ES, minutes) end
end

-- El comando de Auctionator (/atr o /auctionator): la clave de SlashCmdList que lo
-- registró, o nil. Para abrir sus opciones sin tocarlas (notify-auctionator-autoscan)
function Scanner.AuctionatorSlash()
  if type(SlashCmdList) ~= "table" then return nil end
  for key, fn in pairs(SlashCmdList) do
    if type(fn) == "function" and type(key) == "string" then
      for i = 1, 9 do
        local cmd = _G["SLASH_" .. key .. i]
        if cmd == nil then break end
        cmd = tostring(cmd):lower()
        if cmd == "/atr" or cmd == "/auctionator" then return key end
      end
    end
  end
  return nil
end

-- Abre las opciones de Auctionator con su propio comando («/atr config»). true si pudo
function Scanner.OpenAuctionatorOptions()
  local key = Scanner.AuctionatorSlash()
  if not key then return false end
  return (pcall(SlashCmdList[key], "config"))
end

-- Nombre de la opción de Auctionator que hace que su botón haga el escaneo completo, en
-- el idioma del juego (Auctionator exporta sus textos como globales AUCTIONATOR_L_*)
local ALTERNATE_SCAN = "Use alternate slower scan mode by default"
function Scanner.AuctionatorScanOptionName()
  local name = AUCTIONATOR_L_CONFIG_ALTERNATE_SCAN
  return type(name) == "string" and name ~= "" and name or ALTERNATE_SCAN
end

-- Auctionator empieza un escaneo en modo resumen (su botón Escanear o su autoscan): el
-- addon no lo usa (solo trae el mínimo de cada objeto, ver AuctionatorSummaryMode).
-- Se dice en el chat una vez por sesión, con cómo tener uno completo
function Scanner:OnAuctionatorSummaryScan()
  ES:ScanLog("Auctionator empezó un escaneo en modo resumen (no se usa)")
  -- (en modo Crafter's Journal, el addon escanea solo: nada que avisar)
  if self.summaryWarned or not Scanner.UsesAuctionator() then return end
  self.summaryWarned = true
  -- (con los botones escondidos, en gris: lo que falta, sin "pulsa Escanear")
  local lock = ES.ScanButtonsLock and ES:ScanButtonsLock()
  ES:Print(lock or string.format(L["Auctionator ha hecho un escaneo en modo resumen, que Crafter's Journal no usa (solo trae el precio mínimo de cada objeto). Para actualizar el addon, pulsa Escanear en Crafter's Journal, o activa en las opciones de Auctionator «%s»."],
    Scanner.AuctionatorScanOptionName()))
end

-- Gancho en el inicio del escaneo resumido de Auctionator (su marco lo crea al abrirse la
-- AH, como el del completo: se intenta al refrescar los botones con la AH abierta, antes
-- de su autoscan, que sale 2 s después). Una vez por marco
function Scanner:HookAuctionatorSummary()
  if not hooksecurefunc then return end
  local st = Auctionator and Auctionator.State
  local f = type(st) == "table" and st.IncrementalScanFrameRef
  if type(f) ~= "table" or type(f.InitiateScan) ~= "function" or f == self.hookedSummaryFrame then return end
  self.hookedSummaryFrame = f
  hooksecurefunc(f, "InitiateScan", function() Scanner:OnAuctionatorSummaryScan() end)
end

function Scanner:StartWithAuctionator(f)
  ES:ScanLog("escaneo con Auctionator")
  -- (el gancho sigue su escaneo en cuanto lo pide; launchingAuctionator: es tu escaneo,
  -- con sus mensajes en el chat)
  self.launchingAuctionator = true
  local ok, err = pcall(f.InitiateScan, f)
  -- Sin ganchos (hooksecurefunc no está), se sigue a mano
  if ok and not self:IsBusy() then self:OnForeignScan(UseLegacyAPI() and "legacy" or "modern") end
  self.launchingAuctionator = nil
  if not ok then ES:RecordError("scan", err) end
  ES:RefreshScanButtons()
end

-- Cada paso del escaneo (esperar, leer, resumir) va en el siguiente fotograma: si uno da
-- error, la cadena se rompía y el escaneo se quedaba "ocupado" para siempre (no se
-- podía volver a escanear ni anunciar). Con error, se apunta y se cancela
local function Guarded(fn, what)
  return function()
    local ok, err = pcall(fn)
    if ok then return end
    ES:RecordError("scan", err)
    ES:ScanLog(what .. ": error " .. tostring(err))
    if Scanner.state == "saving" then Scanner.state = "processing" end -- (Abort no cancela al guardar)
    Scanner:Abort(L["El escaneo falló al leer las subastas: vuelve a escanear cuando el botón lo permita."])
  end
end
Scanner.Guarded = Guarded -- (pruebas)

-- Medidas de cada fase de un escaneo ya llegado (leer, resumir, guardar), para el
-- registro de escaneos (/cj, Informar de un error): fotogramas, la CPU del addon (lo que
-- duran sus pasos), el paso más largo, los segundos de reloj y los fps. Si los fps caen
-- mucho más de lo que explica la CPU del addon, el bajón es de otro (Auctionator, otros
-- addons que leen el mismo escaneo)
local meter -- la de la fase en curso
local function Fps()
  local f = GetFramerate and GetFramerate()
  if type(f) == "number" and f == f and f > 0 and f < math.huge then return f end
end
local function MeterStart(name, what)
  meter = { name = name, what = what, frames = 0, cpu = 0, worst = 0, t0 = GetTime(), fps0 = Fps() }
end
local function MeterLog(m)
  local wall = GetTime() - m.t0
  local cpu = debugprofilestop and string.format("%.0f ms de CPU, el más largo %.1f ms, ", m.cpu, m.worst) or ""
  ES:ScanLog(string.format("%s: %s%d fotogramas, %s%.1f s de reloj, %s fps (al empezar %s)",
    m.name, m.what and (m.what .. ", ") or "", m.frames, cpu, wall,
    wall > 0 and string.format("%.0f", m.frames / wall) or "?", m.fps0 and string.format("%.0f", m.fps0) or "?"))
end
-- Un paso (un fotograma) de una fase: lo que dura cuenta en su medida. El paso que la
-- acaba (meter.done) apunta la línea
local function Metered(fn)
  return function()
    local m = meter
    local t = debugprofilestop and debugprofilestop()
    fn()
    if not m then return end
    if t then
      local ms = debugprofilestop() - t
      m.cpu = m.cpu + ms
      if ms > m.worst then m.worst = ms end
    end
    m.frames = m.frames + 1
    if m.done then
      if meter == m then meter = nil end
      MeterLog(m)
    end
  end
end

---------------------------------------------------------------------------
-- Trabajo largo repartido entre fotogramas (Scanner:Sliced): antes de leer, mirar el
-- escaneo anterior (History.PrevReach, ~40 ms con uno grande) y guardar (la foto del
-- historial, History:Record con el escaneo anterior e Invest.RecordScan: ~0,2-0,4 s).
-- De golpe, cada uno era un tirón. Van en una corrutina que se reanuda cada fotograma
-- con el mismo tope que la lectura (FrameBudget), y esas funciones llaman a
-- ES.ScanYield dentro de sus bucles largos: cede si el fotograma se ha acabado. Siguen
-- siendo funciones normales: fuera de Sliced, ScanYield no hace nada
---------------------------------------------------------------------------
local yieldCo                  -- la corrutina que puede ceder ahora
local stepStart, stepBudget = 0, BUDGET_DEFAULT
local YIELD_EVERY = 16         -- el reloj, una de cada 16 llamadas (como ES.Yield)
local yieldCalls = 0
function ES.ScanYield()
  if not yieldCo then return end
  yieldCalls = yieldCalls + 1
  if yieldCalls < YIELD_EVERY then return end
  yieldCalls = 0
  if debugprofilestop() - stepStart > stepBudget and coroutine.running() == yieldCo then coroutine.yield() end
end

-- Cede hasta el fotograma siguiente (dentro de Sliced; fuera, nada)
local function ScanPause()
  if yieldCo and coroutine.running() == yieldCo then coroutine.yield() end
end

-- Como pcall, pero `fn` puede ceder con ES.ScanYield (desde dentro de un pcall no se
-- puede ceder en Lua 5.1): va en su propia corrutina, y cuando cede, cede también la de
-- Sliced. Fuera de Sliced, la llama sin más
local function Protected(fn, ...)
  local outer = yieldCo
  if not outer then return pcall(fn, ...) end
  local co = coroutine.create(fn)
  yieldCo = co
  local ok, err = coroutine.resume(co, ...)
  while ok and coroutine.status(co) ~= "dead" do
    yieldCo = outer
    coroutine.yield()
    yieldCo = co
    ok, err = coroutine.resume(co)
  end
  yieldCo = outer
  return ok, err
end

-- fn() repartida entre fotogramas; al acabar, done(lo que devuelve fn). Devuelve el
-- primer paso, para llamarlo o programarlo; los siguientes van solos, un fotograma cada
-- uno, y cuentan en la medida de la fase (Metered). Un error se trata como en Guarded
-- (`what`). Si se cancela el escaneo entre medias (scanID), se deja. Sin
-- debugprofilestop (fuera del juego), todo de golpe
function Scanner:Sliced(what, fn, done)
  local id = self.scanID
  if not (debugprofilestop and coroutine) then
    return Guarded(function() done(fn()) end, what)
  end
  local co = coroutine.create(fn)
  local SafeStep
  local function Step()
    if self.scanID ~= id then return end
    stepStart, stepBudget, yieldCalls = debugprofilestop(), Scanner.FrameBudget(), 0
    yieldCo = co
    local ok, res = coroutine.resume(co)
    yieldCo = nil
    if not ok then error(res, 0) end
    if coroutine.status(co) ~= "dead" then
      C_Timer.After(0, SafeStep)
    elseif self.scanID == id then
      done(res)
    end
  end
  local GuardedStep = Guarded(Step, what)
  SafeStep = Metered(GuardedStep)
  return GuardedStep
end

-- Empieza a esperar los datos de un escaneo completo para leerlos cuando lleguen.
-- Sin `own`, lo acaba de pedir Auctionator u otro addon (ver OnForeignScan): no se pide
-- nada ni se silencia a nadie, ese addon necesita su evento. Con `own` (modo Crafter's
-- Journal), lo pide el addon: apunta la petición para el límite de 15 min, silencia a los demás
-- marcos mientras llega (MuteOthers) y lo pide al servidor.
-- `before`: las subastas que había cuando se pidió
function Scanner:Begin(api, before, own)
  self.api = api
  self.event = api == "legacy" and "AUCTION_ITEM_LIST_UPDATE" or "REPLICATE_ITEM_LIST_UPDATE"
  self.follow = not own or nil
  -- (el escaneo de Auctionator que pediste con Escanear)
  self.viaAuctionator = not own and self.launchingAuctionator or nil
  -- Tu escaneo: el que pediste con Escanear, en cualquiera de los dos modos (mensajes en
  -- el chat y aviso de fallo junto al último escaneo)
  self.mine = own or self.viaAuctionator or nil
  -- De quién es: "own" (lo pidió el addon), "auctionator" (lo pidió Auctionator: con
  -- Escanear o por su cuenta) u "other" (otro addon). Al cambiar de modo, el del otro
  -- modo se cancela (OnModeChanged)
  self.source = own and "own"
    or (self.viaAuctionator or (Scanner.HasAuctionator() and Scanner.AuctionatorScanning())) and "auctionator"
    or "other"
  -- (name-foreign-scan-addon) el addon que lo pidió, si se supo
  Scanner.foreignAddon = (not own and self.pendingCaller) or nil
  if Scanner.foreignAddon == "Auctionator" and self.source == "other" then self.source = "auctionator" end
  self.pendingCaller = nil

  ES:ScanLog((own and "pedido por el addon, API " or self.source == "auctionator" and "leyendo el escaneo de Auctionator, API "
    or "leyendo el escaneo de otro addon, API ") .. self.api)
  self.state = "waiting"
  self.scanID = (self.scanID or 0) + 1
  self.key = ES:RealmKey() -- AH en la que empezó el escaneo
  self.requestTime = time()
  self.waited, self.waitLoggedAt = 0, nil
  self.gotEvent = false
  self.arrived = nil
  if own then
    -- La barrera cuenta desde la petición: el servidor la cuenta aunque no responda
    -- (la de otro addon ya la anotó OnForeignScan)
    LastFullScan()[ES:CharKey()] = self.requestTime
    Scanner.TellAuctionator(self.requestTime)
    self:MuteOthers(self.event)
  end
  ES.SafeRegister(frame, self.event) -- si no existe, el sondeo de cada segundo detecta los datos igual
  ES:RefreshScanButtons()
  SetProgress(WAIT_PROGRESS)

  before = before or self:CountResults()

  if own then
    self.ownRequest = true -- para que el gancho no lo tome por otro addon
    if self.api == "legacy" then
      -- Evita un error conocido de la UI clásica con calidad -1
      if ITEM_QUALITY_COLORS and not ITEM_QUALITY_COLORS[-1] then
        ITEM_QUALITY_COLORS[-1] = { r = 0, g = 0, b = 0 }
      end
      pcall(QueryAuctionItems, "", nil, nil, 0, nil, nil, true, false, nil)
    else
      pcall(C_AuctionHouse.ReplicateItems)
    end
    self.ownRequest = nil
  end

  -- Contador visible + sondeo por si el evento no llega
  local id = self.scanID
  local started = GetTime()
  local lastCount, stableTicks, changed, emptyTicks = before, 0, false, 0

  local SafeTick
  local function Tick()
    if self.scanID ~= id or self.state ~= "waiting" then return end
    local elapsed = math.floor(GetTime() - started)

    local count = self:CountResults()
    -- Llegan datos: cambió el número, o llegó el evento (con la API clásica el número
    -- puede ser el mismo que el del escaneo anterior)
    -- (una vez cambiado, sigue contando aunque vuelva al número de antes: el nuevo
    -- escaneo puede acabar con las mismas subastas que el anterior)
    changed = changed or count ~= before
    local arriving = count > 0 and (changed or self.gotEvent)
    -- (ya llegan: el otro addon las tiene, y cerrar la AH ahora las pierde, ver Abort)
    if arriving then
      self.arrived, emptyTicks = true, 0
    elseif self.arrived then
      -- Llegaron y la lista se vació antes de leerla (otro addon pidió otro escaneo
      -- completo a la vez). Antes se esperaba hasta TIMEOUT y se decía que el servidor
      -- no había respondido, que no era verdad. Vacía STABLE_SECONDS seguidos: se deja
      emptyTicks = emptyTicks + 1
      if emptyTicks >= STABLE_SECONDS then
        ES:ScanLog(string.format("las subastas llegaron y la lista se vació (%d s)", elapsed))
        self:Abort(L["Las subastas empezaron a llegar, pero la lista se vació antes de poder leerla: quizá otro addon pidió otro escaneo completo a la vez."])
        return
      end
    end
    if elapsed >= TIMEOUT and not self.arrived then
      -- Sin respuesta (p. ej. otro addon escaneó hace poco): se abandona y la
      -- cuenta atrás de 15 min ya corre desde esta petición
      ES:ScanLog(string.format("sin respuesta del servidor en %d s (%d subastas)", elapsed, count))
      self:Abort(L["El servidor no respondió: solo permite un escaneo completo cada 15 min."])
      return
    end
    if self.arrived and elapsed >= ARRIVE_LIMIT then
      ES:ScanLog(string.format("las subastas no dejan de cambiar en %d s (%d, antes %d): se deja", elapsed, count, before))
      self:Abort(L["Las subastas no terminaron de llegar (otro addon puede estar pidiendo datos de la AH a la vez): vuelve a escanear cuando el botón lo permita."])
      return
    end
    if elapsed > 0 and elapsed % WAIT_LOG_EVERY == 0 and elapsed ~= self.waitLoggedAt then
      self.waitLoggedAt = elapsed
      ES:ScanLog(string.format("esperando %d s: %d subastas (antes %d), %s, %s", elapsed, count, before,
        self.arrived and "llegando" or "sin llegar", self.gotEvent and "con evento" or "sin evento"))
    end
    self.waited = elapsed
    SetProgress(WAIT_PROGRESS) -- el botón muestra los segundos de espera

    -- Si el número de resultados cambió y se mantiene estable STABLE_SECONDS, procesamos
    -- (el evento no basta: llega con la primera tanda, y en Forever a veces ni llega)
    if arriving then
      if count == lastCount then
        stableTicks = stableTicks + 1
        if stableTicks >= STABLE_SECONDS then
          -- (la llegada, en una sola línea: antes una por segundo, ~23 en un escaneo
          -- grande, y el registro de 40 perdía las medidas de las fases)
          local fps = Fps()
          ES:ScanLog(string.format("llegada: %d subastas en %d s (%s), %s fps", count, elapsed,
            self.gotEvent and "con evento" or "sin evento", fps and string.format("%.0f", fps) or "?"))
          self:Process()
          return
        end
      else
        stableTicks = 0
      end
    end
    lastCount = count

    SetStatus(self.source == "auctionator" and string.format(L["Escaneando con Auctionator... %d s"], elapsed)
      or not self.follow and string.format(L["Pidiendo los datos de la AH al servidor... %d s"], elapsed)
      or string.format(L["Leyendo el escaneo que pidió otro addon... %d s"], elapsed))
    C_Timer.After(1, SafeTick)
  end
  SafeTick = Guarded(Tick, "esperando")
  SafeTick()
end

function Scanner:CountResults()
  if self.api == "legacy" then
    return (GetNumAuctionItems("list")) or 0
  end
  return C_AuctionHouse.GetNumReplicateItems() or 0
end

-- `reason`: por qué se cancela, sin la cuenta atrás (la pone el chat al decirlo).
-- `closedAH`: se cancela porque cerraste la AH (Core.lua, AUCTION_HOUSE_CLOSED)
function Scanner:Abort(reason, closedAH)
  -- (guardando lo ya leído, ver Finish: no hace falta la AH y se termina)
  if not self:IsBusy() or self.state == "saving" then return end
  -- (las subastas del otro addon ya llegaban o se estaban leyendo)
  local arrived = self.arrived or self.state == "processing"
  frame:UnregisterAllEvents()
  self:UnmuteOthers()
  self.state, self.phase = "idle", nil
  meter = nil
  self.arrived = nil
  self.scanID = (self.scanID or 0) + 1 -- invalida lotes pendientes
  if self.follow and not self.viaAuctionator and closedAH and arrived then
    -- El escaneo de otro addon (el botón Escanear de Auctionator, su escaneo automático)
    -- ya había llegado y el addon aún lo leía al cerrar la AH. Ese addon ya lo tiene y
    -- parece terminado: sin decirlo, "Último escaneo: hace 2 h" parecía un fallo al
    -- guardar (GitHub). Se dice en el chat y con "Cancelado" junto al último escaneo
    reason = L["Has cerrado la Casa de Subastas antes de que Crafter's Journal terminara de leer el escaneo: sus precios no se han guardado. Déjala abierta hasta que termine (el botón Escanear muestra el progreso)."]
    ES:ScanLog("AH cerrada a medio leer el escaneo de otro addon")
  elseif self.follow and not self.viaAuctionator then
    -- Leyendo el escaneo de otro addon, que aún no había llegado (el servidor no
    -- respondió, o cerraste la AH antes): no lo pediste tú, así que ni aviso en el chat
    -- ni "Cancelado" junto al último escaneo; solo el estado y el registro
    local fromAuctionator = self.source == "auctionator"
    self.follow, self.source = nil, nil
    ES:ScanLog("no se pudo leer el escaneo de " .. (fromAuctionator and "Auctionator" or "otro addon") .. ": " .. tostring(reason))
    SetStatus(fromAuctionator and L["No se pudo leer el escaneo de Auctionator. Puedes escanear tú cuando el botón lo permita."]
      or L["No se pudo leer el escaneo de otro addon. Puedes escanear tú cuando el botón lo permita."])
    ES:RefreshScanButtons()
    return
  end
  -- Para avisar junto a "Último escaneo" de que el último intento no acabó
  -- (si no, "hace 2 días" parece un fallo al guardar). Sin la cuenta atrás: el tooltip
  -- de Escanear lo enseña más tarde ("Último intento (13:01): …") junto a la suya, la de
  -- ahora, y la de entonces se quedaba parada ("en 14:53")
  if type(ES.db.lastScanFail) ~= "table" then ES.db.lastScanFail = {} end
  ES.db.lastScanFail[self.key or ES:RealmKey()] = { time = time(), reason = reason }
  self.follow, self.viaAuctionator, self.mine, self.source = nil, nil, nil, nil
  if reason then
    -- En el chat, sí: es de ese momento y no cambia
    local wait = self:SecondsUntilNextScan()
    ES:Print(wait > 0 and (reason .. " " .. string.format(L["Podrás volver a escanear en %s."], ES.Countdown(wait))) or reason)
    SetStatus(reason)
  end
  ES:RefreshScanButtons()
end

-- Cambió el modo de escaneo (la opción noAuctionator, Options.lua): un escaneo en curso
-- que es del otro modo se cancela, también si ya se estaba guardando. Si no, se guardaría
-- en el modo nuevo lo que no es suyo: el de Auctionator en modo «solo Crafter's Journal»
-- o el propio en modo Auctionator. El de otro addon se lee en los dos modos: sigue
function Scanner:OnModeChanged()
  if not self:IsBusy() then return end
  local uses = Scanner.UsesAuctionator()
  if not ((uses and self.source == "own") or (not uses and self.source == "auctionator")) then return end
  ES:ScanLog("cambio de modo de escaneo: se cancela el escaneo en curso (" .. tostring(self.source) .. ")")
  frame:UnregisterAllEvents()
  self:UnmuteOthers()
  self.state, self.phase = "idle", nil
  meter = nil
  self.arrived = nil
  self.scanID = (self.scanID or 0) + 1 -- invalida lotes pendientes (también los de guardar)
  self.follow, self.viaAuctionator, self.mine, self.source = nil, nil, nil, nil
  local msg = L["Has cambiado el modo de escaneo: el escaneo en curso no se guarda."]
  ES:Print(msg)
  SetStatus(msg)
  ES:RefreshScanButtons()
end

function Scanner:ReadAuction(index)
  if self.api == "legacy" then
    return GetAuctionItemInfo("list", index)
  end
  return C_AuctionHouse.GetReplicateItemInfo(index)
end

-- Categoría de tiempo restante normalizada a 1 (corto) .. 4 (muy largo)
function Scanner:ReadTimeLeft(index)
  if self.api == "legacy" then
    return GetAuctionItemTimeLeft and GetAuctionItemTimeLeft("list", index) or 0
  end
  if C_AuctionHouse.GetReplicateItemTimeLeft then
    local tl = C_AuctionHouse.GetReplicateItemTimeLeft(index)
    return tl and tl + 1 or 0
  end
  return 0
end

-- La fase en curso de un escaneo ya llegado ("leer", "resumir", "guardar" y, al acabar,
-- "avisar"; nil si no hay): para el registro y las pruebas. Cada fase empieza en su
-- propio fotograma (C_Timer.After(0)), sin sumarse al último paso de la anterior
function Scanner:Process()
  frame:UnregisterEvent(self.event)
  self.state = "processing"
  self.phase = "leer"

  local total, first
  if self.api == "legacy" then
    total = GetNumAuctionItems("list")
    first = 1
  else
    total = C_AuctionHouse.GetNumReplicateItems()
    first = 0
  end
  local last = first + total - 1
  MeterStart("leer")

  local items = {}
  local sigs = {}
  local id = self.scanID
  local index = first
  -- Firmas (History.Signature: una cadena por subasta) solo para las que se leen
  -- después (lighter-memory): las que pueden quedar cerca del mínimo de su objeto
  -- (hasta STUCK_BAND sobre el mínimo hasta ahora: el mínimo solo baja, así que una más
  -- cara ya no puede) y las que History:Record busca del escaneo anterior (hasta
  -- `reach` de su objeto). Las de solo puja no las mira nadie
  local History = ES.History
  local band = History.STUCK_BAND
  local reach -- (PrevReach, al empezar: ver abajo)

  local SafeStep
  local function Step()
    if self.scanID ~= id then return end

    -- Por tiempo y no por número: procesa todo lo que quepa en el tope del fotograma
    -- (FrameBudget; en un PC rápido son miles de subastas, no 300)
    local started = debugprofilestop and debugprofilestop()
    local budget = Scanner.FrameBudget()
    -- El progreso de lo leído hasta ahora, al empezar el paso: así lo que cuesta repintar
    -- los botones (ES:OnScanProgress) cuenta dentro del tope del fotograma
    SetStatus(string.format(L["Procesando subastas... %d / %d"], index - first, total))
    SetProgress(WAIT_PROGRESS + (1 - WAIT_PROGRESS) * (index - first) / math.max(1, total))
    local stop = last
    if not started then stop = math.min(index + BATCH_SIZE - 1, last) end
    local i = index
    while i <= stop do
      if started and (i - index) % 50 == 49 and debugprofilestop() - started > budget then
        stop = i
      end
      -- name, texture, count, quality, canUse, level, levelType, minBid,
      -- minIncrement, buyoutPrice, bidAmount, highBidder, bidderFullName,
      -- owner, ownerFullName, saleStatus, itemID, hasAllInfo
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = self:ReadAuction(i)
      if itemID and itemID > 0 and count and count > 0 then
        local entry = items[itemID]
        if not entry then
          entry = { listings = 0, quantity = 0, buyoutQty = 0, buyoutTotal = 0, owners = {} }
          items[itemID] = entry
        end
        entry.listings = entry.listings + 1
        entry.quantity = entry.quantity + count
        local ownerKey = (owner and owner ~= "") and owner or "?"
        if ownerKey ~= "?" then
          entry.owners[ownerKey] = (entry.owners[ownerKey] or 0) + 1
          entry.knownOwners = (entry.knownOwners or 0) + 1
        end

        if History:IsTracked(itemID) then
          if buyout and buyout > 0 then
            local unit, min, r = buyout / count, entry.minUnit, reach[itemID]
            if not min or unit <= min * band or (r and unit <= r) then
              History.AddAuction(sigs, History.Signature(itemID, count, buyout, ownerKey), self:ReadTimeLeft(i))
            end
          end
          -- Escalera de precios: cuántas unidades hay a cada precio por unidad
          if buyout and buyout > 0 then
            entry.ladder = entry.ladder or {}
            local unit = math.floor(buyout / count + 0.5)
            entry.ladder[unit] = (entry.ladder[unit] or 0) + count
          end
        end
        if buyout and buyout > 0 then
          local unit = buyout / count
          if not entry.minUnit or unit < entry.minUnit then entry.minUnit = unit end
          entry.buyoutQty = entry.buyoutQty + count
          entry.buyoutTotal = entry.buyoutTotal + buyout
        end
      end
      i = i + 1
    end

    index = stop + 1

    if index > last then
      -- Si mientras se procesaba llegó otra tanda, se lee también
      local now = self:CountResults()
      if now > total then
        ES:ScanLog(string.format("llegaron más al procesar: %d -> %d", total, now))
        total = now
        last = first + total - 1
      end
    end
    if index <= last then
      C_Timer.After(0, SafeStep)
    else
      if meter then meter.what, meter.done = total .. " subastas", true end
      self:Finish(items, sigs, total)
    end
  end

  SafeStep = Metered(Guarded(Step, "leyendo"))
  -- Antes de leer, hasta qué precio mirar las subastas de cada objeto: PrevReach recorre
  -- el escaneo anterior guardado (~40 ms de golpe con uno grande), repartido
  C_Timer.After(0, Metered(self:Sliced("leyendo", function()
    return History.PrevReach(ES.db.track and ES.db.track[self.key or ES:RealmKey()])
  end, function(r)
    reach = r
    C_Timer.After(0, SafeStep)
  end)))
end

-- { [precio] = cantidad } -> { p1, q1, p2, q2, ... } ordenado de más barato a más
-- caro, y la mediana calculada con todos los precios. Para no guardar demasiado se
-- conservan MAX_LADDER_LEVELS niveles: lo que sobra se junta en el último a su
-- precio medio, así no se pierden existencias (antes se descartaba y la mediana
-- y las unidades a la venta salían por debajo de las reales).
local MAX_LADDER_LEVELS = 40
-- (tablas de trabajo, las mismas para todos los objetos: una nueva por objeto era
-- basura en cada escaneo; el resultado se crea al final con su tamaño justo)
local prices, flat = {}, {}
local function BuildLadder(levels)
  if not levels then return nil end
  local n, total = 0, 0
  for price, qty in pairs(levels) do
    n = n + 1
    prices[n] = price
    total = total + qty
  end
  for i = #prices, n + 1, -1 do prices[i] = nil end -- (lo del objeto anterior)
  table.sort(prices)
  local median, acc = nil, 0
  for _, price in ipairs(prices) do
    acc = acc + levels[price]
    if acc >= total / 2 then median = price break end
  end
  local m = 0
  for i = 1, math.min(n, MAX_LADDER_LEVELS - 1) do
    flat[m + 1], flat[m + 2] = prices[i], levels[prices[i]]
    m = m + 2
  end
  if n >= MAX_LADDER_LEVELS then
    local qty, value = 0, 0
    for i = MAX_LADDER_LEVELS, n do
      qty = qty + levels[prices[i]]
      value = value + levels[prices[i]] * prices[i]
    end
    flat[m + 1], flat[m + 2] = math.floor(value / qty + 0.5), qty
    m = m + 2
  end
  return { unpack(flat, 1, m) }, median
end

-- Resumen de lo leído (escaleras de precios y medianas de cada objeto), por tandas de
-- FRAME_BUDGET ms como la lectura: con 280.000 subastas son unos 6.500 objetos y de
-- golpe era un tirón al acabar (CurseForge: "se congela al abrir la AH" con el
-- escaneo de otro addon). Mientras, el estado es "saving": sigue ocupado (no se
-- escanea ni se anuncia con los precios de antes) pero cerrar la AH no lo cancela,
-- los datos ya están leídos
function Scanner:Finish(items, sigs, total)
  -- (ya está todo leído: los marcos silenciados por el escaneo propio vuelven a oírlo)
  self:UnmuteOthers()
  -- Un escaneo vacío es un fallo del servidor: guardarlo borraría los precios
  -- buenos y haría creer que todo se ha vendido
  if total == 0 then
    self.state, self.phase = "idle", nil
    meter = nil
    self.follow, self.viaAuctionator, self.mine, self.source = nil, nil, nil, nil
    local msg = L["El servidor devolvió 0 subastas; no se guarda este escaneo. Inténtalo más tarde."]
    ES:Print(msg)
    SetStatus(msg)
    ES:RefreshScanButtons()
    return
  end

  self.state = "saving"
  self.phase = "resumir"
  local id = self.scanID
  local ids = {}
  for itemID in pairs(items) do ids[#ids + 1] = itemID end
  local saved, knownOwners, i = {}, 0, 1
  -- (el mínimo sin redondear de cada objeto con firmas: History:Record lo usa para
  -- quedarse con las cercanas, el mismo que saldría de las firmas)
  local mins = {}
  MeterStart("resumir", #ids .. " objetos")

  local SafeStep
  local function Step()
    if self.scanID ~= id then return end
    local started = debugprofilestop and debugprofilestop()
    local budget = Scanner.FrameBudget()
    if i == 1 then
      -- Todo leído (con el cambio de fase, los botones se repintan: dentro del tope)
      SetStatus(string.format(L["Procesando subastas... %d / %d"], total, total))
      SetProgress(1)
    end
    local stop = started and #ids or math.min(i + BATCH_SIZE - 1, #ids)
    while i <= stop do
      local itemID = ids[i]
      local e = items[itemID]
      knownOwners = knownOwners + (e.knownOwners or 0)
      local sellers, top = 0, 0
      for _, n in pairs(e.owners) do
        sellers = sellers + 1
        if n > top then top = n end
      end
      local ladder, median = BuildLadder(e.ladder)
      if e.minUnit and ES.History:IsTracked(itemID) then mins[itemID] = e.minUnit end
      saved[itemID] = {
        listings = e.listings,
        quantity = e.quantity,
        minUnit = e.minUnit and math.floor(e.minUnit + 0.5) or nil,
        avgUnit = e.buyoutQty > 0 and math.floor(e.buyoutTotal / e.buyoutQty + 0.5) or nil,
        sellers = sellers > 0 and sellers or nil,
        -- Solo fiable si conocemos el vendedor de al menos la mitad de las subastas
        topShare = (e.knownOwners or 0) * 2 >= e.listings
          and math.floor(top / e.knownOwners * 100 + 0.5) / 100 or nil,
        ladder = ladder,
        median = median,
      }
      i = i + 1
      if started and i % 10 == 0 and debugprofilestop() - started > budget then break end
    end
    if i <= #ids then
      C_Timer.After(0, SafeStep)
      return
    end
    -- (el guardado, en el fotograma siguiente: ver Save)
    if meter then meter.done = true end
    self.phase = "guardar"
    MeterStart("guardar")
    C_Timer.After(0, Metered(Guarded(function()
      if self.scanID == id then self:Save(saved, #ids, knownOwners, sigs, total, mins) end
    end, "guardando")))
  end
  SafeStep = Metered(Guarded(Step, "resumiendo"))
  C_Timer.After(0, SafeStep)
end

-- Guarda el escaneo resumido (ver Finish) y avisa a las vistas. Mientras, el estado
-- sigue en "saving": ocupado (no se escanea ni se anuncia con los precios de antes) y
-- cerrar la AH no lo cancela. Primero se calcula todo, repartido (la foto, lo de
-- History:Record con el escaneo anterior y los precios de Inversiones), y luego se
-- escribe de una vez (WriteScan); en el fotograma siguiente, el mensaje y
-- ES:OnScanComplete. Sin debugprofilestop (fuera del juego), todo de golpe
function Scanner:Save(saved, unique, knownOwners, sigs, total, mins)
  self.phase = "guardar"
  -- (el primer paso, en este mismo fotograma: ya cuenta en la medida de quien llama, Finish)
  self:Sliced("guardando", function()
    local scan = self:WriteScan(saved, unique, knownOwners, sigs, total, mins)
    -- (el aviso a las vistas, en su propio fotograma: ya no cuenta en el guardado)
    if meter then meter.done = true end
    self.phase = "avisar"
    ScanPause()
    return scan
  end, function(scan) self:Saved(scan, unique, total) end)()
end

-- Lo que se escribe al guardar (Save), calculado repartido y escrito de una vez al
-- final: devuelve el escaneo guardado
function Scanner:WriteScan(saved, unique, knownOwners, sigs, total, mins)
  local now = time()
  local key = self.key or ES:RealmKey()
  local scan = { time = now, total = total, unique = unique, items = saved,
    ownerPct = total > 0 and math.floor(knownOwners / total * 100 + 0.5) or 0 }

  -- Foto compacta de los objetos de profesiones para el historial:
  -- ";itemID:mínimo:subastas:mediana:unidades a la venta;..." (por bloques y sin una
  -- cadena por objeto, como History.Pack: menos basura al acabar el escaneo)
  local Yield = ES.ScanYield
  local parts, blocks, n = {}, {}, 0
  for itemID, e in pairs(saved) do
    Yield()
    if e.minUnit and ES.History:IsTracked(itemID) then
      parts[n + 1], parts[n + 2], parts[n + 3], parts[n + 4], parts[n + 5] = ";", itemID, ":", e.minUnit, ":"
      parts[n + 6], parts[n + 7], parts[n + 8], parts[n + 9], parts[n + 10] = e.listings, ":", e.median or e.minUnit, ":", e.quantity
      n = n + 10
      if n >= 500 then blocks[#blocks + 1] = table.concat(parts, "", 1, n) n = 0 end
    end
  end
  if n > 0 then blocks[#blocks + 1] = table.concat(parts, "", 1, n) end
  local snap = #blocks > 0 and table.concat(blocks) or ";"
  local rec = ES.History:Prepare(key, sigs, snap, now, mins)
  -- Precio del día de lo que tienes en la cartera de inversiones (Invest.lua). Un error
  -- aquí no tira el escaneo: se apunta y se sigue
  local days, investErr
  if ES.Invest then
    local ok, res = Protected(ES.Invest.PrepareScan, scan)
    if ok then days = res else investErr = res end
  end

  -- Todo calculado: se escribe de una vez, en este mismo fotograma y sin ceder. Si el
  -- guardado se corta antes (cambio de modo de escaneo, /reload, desconexión), no queda
  -- nada a medias: ni el escaneo sin su entrada del historial ni precios de Inversiones
  -- de un escaneo que no se guardó
  local co = yieldCo
  yieldCo = nil
  ES.db.scans[key] = scan
  ES.History:Commit(rec)
  if investErr then
    ES:RecordError("invest", investErr)
  elseif ES.Invest then
    local ok, err = pcall(ES.Invest.CommitScan, days)
    if not ok then ES:RecordError("invest", err) end
  end
  yieldCo = co
  return scan
end

-- Guardado el escaneo: el mensaje, los botones y las vistas (ES:OnScanComplete)
function Scanner:Saved(scan, unique, total)
  self.state, self.phase = "idle", nil
  local scans = ES.History:Summary()

  local msg = string.format(L["Escaneo completado: %d subastas, %d objetos distintos."], total, unique)
  local followed = self.follow
  local mine, source = self.mine, self.source
  if source == "auctionator" then
    msg = msg .. L[" (con el escaneo de Auctionator)"]
  elseif mine then
    msg = msg .. L[" (con el escaneo de Crafter's Journal)"]
  elseif followed then
    msg = msg .. L[" (con el escaneo que pidió otro addon)"]
  end
  self.follow, self.viaAuctionator, self.mine, self.source = nil, nil, nil, nil
  if scans < 3 and mine then
    msg = msg .. L[" Las alertas de mercado necesitan unos días de escaneos: con 1-2 al día basta."]
  end
  -- El escaneo de otro addon (el automático de Auctionator o de ForeverForge, cada vez
  -- que abres la AH) no escribe en el chat: se repetía en cada visita. Se ve en "Último
  -- escaneo: hace 0 min" y el estado. El que pediste con Escanear (con Auctionator o
  -- sin él), sí
  if mine then ES:Print(msg) end
  SetStatus(msg)
  ES:RefreshScanButtons()
  ES:OnScanComplete(scan, followed)
end

-- Auctionator (con su botón, el de Crafter's Journal o su escaneo automático),
-- ForeverForge_Auction... piden un escaneo completo: gasta los 15 min de la cuenta. Se
-- anota la barrera (el botón muestra la cuenta atrás real) y se leen esos mismos datos
-- cuando lleguen (Begin). El que pide el propio addon en modo Crafter's Journal
-- (ownRequest) no es de otro addon: lo sigue su Begin
function Scanner:OnForeignScan(api, caller)
  -- (name-foreign-scan-addon) quién llamó, para «ForeverForge · 5%» en vez de «Otro addon»
  self.pendingCaller = caller
  if self.ownRequest or not ES.db then return end
  -- Dentro del límite del servidor (la petición anterior fue hace menos de 15 min) no
  -- va a responder: no se espera nada ni se mueve la cuenta atrás. Pasaba tras un
  -- /reload justo después de escanear: al abrir la AH, el escaneo automático de
  -- Auctionator u otro addon dejaba el botón "escaneando" 2 min y reiniciaba los 15 min
  -- desde una petición que el servidor ignoraba. (Uno que pides tú con Escanear ya no se
  -- lanza dentro del límite: Start)
  local wait = self:SecondsUntilNextScan()
  if wait > 0 and not self:IsBusy() and not self.launchingAuctionator then
    ES:ScanLog(string.format("otro addon pidió un escaneo completo (API %s) dentro del límite del servidor (faltan %s): no se espera respuesta",
      api, ES.Countdown(wait)))
    ES:RefreshScanButtons()
    return
  end
  self:NoteAuctionatorAutoscan()
  LastFullScan()[OTHER_ADDON] = time()
  -- En modo «solo Crafter's Journal» con Auctionator cargado, el
  -- escaneo que pida Auctionator por su cuenta (su botón o su autoscan) no se lee: o todo
  -- de Auctionator o todo de Crafter's Journal. Solo cuenta para los 15 min del servidor
  if not Scanner.UsesAuctionator() and Scanner.HasAuctionator() and Scanner.AuctionatorScanning() then
    ES:ScanLog("Auctionator pidió su escaneo completo (API " .. api .. "): en modo solo Crafter's Journal no se lee")
    if not self:IsBusy() then
      SetStatus(string.format(L["Auctionator acaba de pedir un escaneo completo: el servidor no permitirá otro hasta dentro de %s."],
        ES.Countdown(self:SecondsUntilNextScan())))
    end
    ES:RefreshScanButtons()
    return
  end
  ES:ScanLog("otro addon pidió un escaneo completo (API " .. api .. (caller and ", " .. caller or "") .. ")")
  if not self:IsBusy() then
    -- Lo que hay ahora, antes de que lleguen los datos nuevos (para no tomar por
    -- nuevas las subastas de un escaneo anterior)
    local saved = self.api
    self.api = api
    local ok, before = pcall(self.CountResults, self)
    self.api = saved
    before = ok and before or 0
    -- (ese addon suele pedirlo al abrirse la AH, quizá antes de que la marquemos
    -- abierta: se mira otra vez un momento después)
    local function Follow()
      if self:IsBusy() then return end
      if ES:IsAuctionHouseOpen() then self:Begin(api, before) end
    end
    if ES:IsAuctionHouseOpen() then Follow() return end
    C_Timer.After(0.3, Follow)
    SetStatus(string.format(L["Otro addon acaba de pedir un escaneo completo: el servidor no permitirá otro hasta dentro de %s."],
      ES.Countdown(self:SecondsUntilNextScan())))
  end
  if not self:IsBusy() then
    SetStatus(string.format(L["Otro addon acaba de pedir un escaneo completo: el servidor no permitirá otro hasta dentro de %s."],
      ES.Countdown(self:SecondsUntilNextScan())))
  end
  ES:RefreshScanButtons()
end

-- Ganchos sobre las dos APIs (se rehacen si algo cambia la función por otra, al abrir la
-- AH). Solo avisa el último de cada una: si otro addon engancha la función después
-- (ForeverForge_Auction engancha ReplicateItems al cargar), la función cambia y se vuelve
-- a enganchar, pero el gancho de antes sigue dentro de la cadena. Antes avisaban todos:
-- cada petición se oía dos veces, y una más cada vez que abrías la AH
function Scanner:InstallHooks()
  if not hooksecurefunc then return end
  if C_AuctionHouse and C_AuctionHouse.ReplicateItems and C_AuctionHouse.ReplicateItems ~= self.hookedReplicate then
    local gen = (self.replicateHook or 0) + 1
    self.replicateHook = gen
    hooksecurefunc(C_AuctionHouse, "ReplicateItems", function()
      if gen == Scanner.replicateHook then
        Scanner:OnForeignScan("modern", Scanner.CallerAddon(debugstack and debugstack(2)))
      end
    end)
    self.hookedReplicate = C_AuctionHouse.ReplicateItems
  end
  if QueryAuctionItems and QueryAuctionItems ~= self.hookedQuery then
    local gen = (self.queryHook or 0) + 1
    self.queryHook = gen
    hooksecurefunc("QueryAuctionItems", function(_, _, _, _, _, _, getAll)
      if getAll and gen == Scanner.queryHook then
        Scanner:OnForeignScan("legacy", Scanner.CallerAddon(debugstack and debugstack(2)))
      end
    end)
    self.hookedQuery = QueryAuctionItems
  end
end
pcall(Scanner.InstallHooks, Scanner)

frame:SetScript("OnEvent", function(_, event)
  -- Solo se anota: procesar aquí cogía solo la primera tanda; el sondeo de cada
  -- segundo procesa cuando el número de subastas deja de crecer
  if event == Scanner.event and Scanner.state == "waiting" and not Scanner.gotEvent then
    Scanner.gotEvent = true
    ES:ScanLog(string.format("evento %s: %d subastas", event, Scanner:CountResults()))
  end
end)
