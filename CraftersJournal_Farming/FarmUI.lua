local ES = CraftersJournal -- (el núcleo, Core.lua: este es otro addon, split-farming-module)
local L = ES.L

---------------------------------------------------------------------------
-- Pestaña Farmeo y panel de sesión (Farm.lua graba; FarmData.lua lee los farmeos de la
-- comunidad). La pestaña es de información, no graba: dos vistas con tarjetas, «Spots
-- de farmeo» (los de la comunidad) y «Mis farmeos» (los tuyos por zona y actividad). Clic
-- en una tarjeta: su vista de detalle (mapa grande con dónde salen los bichos o nodos, las
-- cifras, lo que cae con su % y tus sesiones allí, con clic derecho para borrar).
-- Para grabar está el panel: el widget del Farm Logger, para tenerlo abierto mientras
-- se farmea (/cj farm o el botón Panel de la pestaña; ver «Panel de sesión»).
-- Los textos de la parte de la comunidad no llevan enlaces, precios ni peticiones de
-- pago (política de addons de Blizzard): los revisa la categoría de pruebas farm.
---------------------------------------------------------------------------
local FarmUI = {}
ES.FarmUI = FarmUI

local Farm, FarmData = ES.Farm, ES.FarmData
local GREEN, GREY, ORANGE, GOLD = "|cff40ff40", "|cff9d9d9d", "|cffff9933", "|cffffd100"
local ICON = "Interface\\Icons\\INV_Pick_02"
FarmUI.ICON = ICON
local MAX_SESSIONS_SHOWN = 30

local ACTIVITY = ES.Localize({ mobs = "Bichos", skinning = "Desuello", pickpocket = "Robar", mining = "Minería",
  herbalism = "Herboristería", fishing = "Pesca", chests = "Cofres" })
local ACTIVITY_ICON = {
  mobs = "Interface\\Icons\\Ability_DualWield", skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
  pickpocket = "Interface\\Icons\\INV_Misc_Bag_11", mining = "Interface\\Icons\\Trade_Mining",
  herbalism = "Interface\\Icons\\Trade_Herbalism", fishing = "Interface\\Icons\\Trade_Fishing",
  chests = "Interface\\Icons\\INV_Box_01",
  -- (farm-dungeons) la categoría «Mazmorra»: no es una actividad, filtra los spots de mazmorra (mapID negativo)
  dungeon = "Interface\\Icons\\Achievement_Dungeon_ClassicDungeonMaster",
}
FarmUI.DUNGEON = "dungeon"
FarmUI.ACTIVITY_ICON = ACTIVITY_ICON
function FarmUI.ActivityName(act)
  if act == FarmUI.DUNGEON then return L["Mazmorra"] end
  return ACTIVITY[act] or act
end

---------------------------------------------------------------------------
-- Clases (farm-filters): icono, nombre en el idioma del juego y color de cada una
---------------------------------------------------------------------------
-- La hoja de iconos de clase del juego y el trozo de cada una (los de CLASS_ICON_TCOORDS de Blizzard,
-- aquí por si el cliente no trae la tabla)
FarmUI.CLASS_SHEET = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
FarmUI.CLASS_COORDS = {
  WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.49609375, 0, 0.25 }, ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
  DRUID = { 0.7421875, 0.98828125, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 }, SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 },
  PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 }, WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
}
-- El color de cada clase (RAID_CLASS_COLORS), en hex
FarmUI.CLASS_COLORS = {
  WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff",
  SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a",
}
-- Los nombres por si el cliente no trae LOCALIZED_CLASS_NAMES_MALE (claves de L, en español)
local CLASS_NAMES = ES.Localize({ WARRIOR = "Guerrero", PALADIN = "Paladín", HUNTER = "Cazador", ROGUE = "Pícaro",
  PRIEST = "Sacerdote", SHAMAN = "Chamán", MAGE = "Mago", WARLOCK = "Brujo", DRUID = "Druida" })

-- El nombre de una clase en el idioma del juego (el del addon si el juego no lo da)
function FarmUI.ClassName(class)
  local names = _G.LOCALIZED_CLASS_NAMES_MALE
  return (type(names) == "table" and names[class]) or CLASS_NAMES[class] or tostring(class)
end

-- Su color («|cffxxxxxx»)
function FarmUI.ClassColor(class) return "|cff" .. (FarmUI.CLASS_COLORS[class] or "ffffff") end

-- Pone el icono de una clase en una textura
function FarmUI.SetClassIcon(tex, class)
  local c = FarmUI.CLASS_COORDS[class]
  if not c then return false end
  tex:SetTexture(FarmUI.CLASS_SHEET)
  tex:SetTexCoord(c[1], c[2], c[3], c[4])
  return true
end

-- El icono de una clase dentro de un texto, de `size` px, o "" si no es una clase
function FarmUI.ClassIconText(class, size)
  local c = FarmUI.CLASS_COORDS[class]
  if not c then return "" end
  size = size or 14
  return string.format("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t", FarmUI.CLASS_SHEET, size, size,
    math.floor(c[1] * 256 + 0.5), math.floor(c[2] * 256 + 0.5), math.floor(c[3] * 256 + 0.5), math.floor(c[4] * 256 + 0.5))
end

-- La firma de un farmeo (farm-filters, Bruno 12-19: «el nombre que firma el farmeo»): el icono de
-- su clase, el nombre del personaje en el color de su clase y el nombre de la clase. Sin nombre,
-- el icono y la clase; sin clase, el nombre solo; sin nada, nil (no deja hueco)
function FarmUI.RunSignature(r)
  local class = r and FarmData.IsClass(r.class) and r.class or nil
  local name = r and r.name
  if not class and not name then return nil end
  if not class then return GOLD .. name .. "|r" end
  local color = FarmUI.ClassColor(class)
  if name then return FarmUI.ClassIconText(class) .. " " .. color .. name .. "|r " .. GREY .. FarmUI.ClassName(class) .. "|r" end
  return FarmUI.ClassIconText(class) .. " " .. color .. FarmUI.ClassName(class) .. "|r"
end

local function ItemLabel(itemID) return ES.UI.ItemLabel(itemID, "#" .. itemID) end
local function ItemIcon(itemID)
  local _, _, texture = ES:GetItemData(itemID)
  return texture or (GetItemIcon and GetItemIcon(itemID)) or ICON
end

-- (farm-quality-flicker, Bruno 12-20: al actualizarse la AH los marcos de los objetos se ponían
-- grises y volvían a su color) La calidad de un objeto, recordada: el cliente a veces olvida los
-- datos de un objeto que ya tenía (tras un escaneo pide miles) y GetItemInfo da nil un momento.
-- Con la que ya se vio, el marco no vuelve al gris ni la página se repinta esperándolo.
-- Devuelve la calidad (o nil si aún no se ha visto nunca)
local knownQuality = {}
function FarmUI.ItemQuality(itemID)
  if not itemID then return nil end
  local _, quality = ES:GetItemData(itemID)
  if quality ~= nil then knownQuality[itemID] = quality return quality end
  return knownQuality[itemID]
end

-- "12:05" o "1:02:05"
local function Clock(seconds)
  seconds = math.max(0, math.floor(seconds or 0))
  local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
FarmUI.Clock = Clock

-- "45 min", "2 h 10 min"
local function Span(seconds)
  local mins = math.floor((seconds or 0) / 60 + 0.5)
  if mins < 60 then return string.format(L["%d min"], mins) end
  return string.format(L["%d h %d min"], math.floor(mins / 60), mins % 60)
end

local function PerHourText(perHour)
  if not perHour then return GREY .. "—|r" end
  return string.format(L["%s/h"], ES.Money(math.floor(perHour + 0.5)))
end

-- Unidades por hora en una columna estrecha (fit-ui-texts): con un decimal, y sin él desde 100
-- («123/h» y no «123.0/h», que no cabía)
function FarmUI.RateText(perHour)
  perHour = tonumber(perHour) or 0
  if perHour >= 99.95 then
    return string.format((L["%.1f/h"]:gsub("%%%.1f", "%%.0f")), perHour)
  end
  return string.format(L["%.1f/h"], perHour)
end

-- Los bichos matados y por hora (farm-kill-counts): «12 bichos (24/h)»; sin minuto aún, solo el
-- total. nil sin ninguno (o sin el dato)
function FarmUI.KillsText(killed, seconds)
  killed = math.floor(tonumber(killed) or 0)
  if killed <= 0 then return nil end
  local rate = Farm.PerHour(killed, seconds or 0)
  if not rate then return string.format(L["%d bichos"], killed) end
  return string.format(L["%d bichos (%d/h)"], killed, math.floor(rate + 0.5))
end

---------------------------------------------------------------------------
-- Lo que se ve de la sesión en curso (lo comparten la pestaña y el panel)
---------------------------------------------------------------------------
-- El ritmo por hora de la sesión en marcha (farm-panel-essentials, Bruno 12-18: «con el primer mob
-- que lotees ya te empiecen a salir métricas»): desde el primer despojo, sin esperar al minuto. El
-- primer minuto cuenta como un minuto entero, para que un despojo a los 5 s no dé un ritmo
-- disparatado (×720): la cifra sube hasta la de verdad y a partir del minuto es la de verdad. nil
-- sin nada aún
function FarmUI.LiveRate(n, seconds)
  n = tonumber(n) or 0
  if n <= 0 then return nil end
  return n * 3600 / math.max(tonumber(seconds) or 0, Farm.MIN_RATE_TIME)
end

-- { state, seconds, value, perHour, money, items = { { itemID, count, value, source } }, kills }
-- (kills: bichos matados en la sesión, farm-kill-counts)
function FarmUI.Summary()
  local cur = Farm.Current()
  if not cur then return { state = nil, seconds = 0, value = 0, money = 0, items = {} } end
  local items, money, value = Farm.SessionLoot(cur)
  local seconds = Farm.Elapsed(cur)
  local list = {}
  for itemID, n in pairs(items) do
    local unit, source = Farm.ItemValue(itemID)
    list[#list + 1] = { itemID = itemID, count = n, value = unit * n, source = source }
  end
  table.sort(list, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.itemID < b.itemID
  end)
  return { state = Farm.State(), seconds = seconds, value = value, money = money, items = list,
    perHour = FarmUI.LiveRate(value, seconds), kills = Farm.SessionKills(cur) }
end

---------------------------------------------------------------------------
-- Farmeos de la comunidad: los textos de cada estado (D7 del diseño)
---------------------------------------------------------------------------
-- Todos los textos de esta parte, en español (las claves de L): la prueba de farm los
-- recorre en todos los idiomas
FarmUI.COMMUNITY_TEXTS = {
  "Spots de farmeo",
  "Spots de farmeo: disponibles con la app de Crafter's Journal.",
  "Actualiza Crafter's Journal para ver los spots de farmeo.",
  "Estos son los spots de la semana. Hay muchos más en la web.",
  "Datos de hace %d días.",
  "Aún no hay spots de farmeo publicados.",
  "de la semana",
  "%.1f/h",
  "Lo que cae por hora:",
  "raro",
  "contenido",
  "Valor de su contenido",
  "Suele traer:",
  "Monedas recogidas",
  "Las monedas que soltaron los bichos y los cofres",
  "Zona de farmeo: %s.",
  "Lo que cae aquí está en la pestaña Farmeo. /cj farm abre el panel para grabar tu sesión.",
  "Esta zona: %s",
  "Se busca",
  "Pocos datos todavía: un farmeo de 60 min aquí ayuda mucho.",
}

-- Los niveles de un farmeo de la comunidad («Niveles 44-60»), o "" sin ellos. Ni
-- jugadores, ni sesiones, ni horas, ni nombres: no se enseña cuánta gente forma el dato
-- (hide-farm-community-stats)
local function LevelsText(f)
  if not (f.minLevel and f.maxLevel) then return "" end
  if f.minLevel == f.maxLevel then return string.format(L["Nivel %d"], f.minLevel) end
  return L["Niveles"] .. " " .. string.format("%d-%d", f.minLevel, f.maxLevel)
end

-- La etiqueta de nivel de la tarjeta (farm-card-badges): solo en los spots que no llegan a 60
-- (los de subir nivel), «Nv 50-55» o «Nv 52»; los de 60, nada (casi todos lo son y el
-- desplegable de tramos ya filtra). nil: sin etiqueta
function FarmUI.CardLevel(f)
  local lo = f and tonumber(f.minLevel) or 0
  if lo <= 0 then return nil end
  local hi = math.max(lo, tonumber(f.maxLevel) or 0)
  if hi >= ES.FarmData.MAX_LEVEL then return nil end
  return string.format(L["Nv %s"], lo == hi and tostring(lo) or string.format("%d-%d", lo, hi))
end

-- Cuántos farmeos hay detrás de la media de un spot (farm-count-not-meter): «1 farmeo» / «N farmeos».
-- Sustituye al medidor de 3 niveles (Nuevo/Probado/Popular), que nadie entendía (Bruno, 2026-12-14).
-- Igual que FarmCount de la web
function FarmUI.FarmCount(f)
  local n = math.max(0, math.floor(f and tonumber(f.sessions) or 0))
  return n == 1 and L["1 farmeo"] or string.format(L["%d farmeos"], n)
end

-- «Se busca» (farm-hour-progress): un spot de la comunidad con menos de POPULAR_HOURS horas en
-- total (el mismo umbral que la web). Sin cifras. Los tuyos solos (Mis farmeos) no tienen
-- `community`. En la tarjeta, «de la semana» gana: las dos no caben en la esquina
local WANTED_COLOR = "|cff7fb6ea" -- el azul que era el de «Nuevo»
-- (farm-wanted-off, Bruno 12-18: «de momento no sabemos qué zonas wanted queremos porque queremos de
-- todo ahora») Apagado: ningún spot lleva «Se busca». Para volver a encenderlo, true (y la web:
-- WANTED_ENABLED en server/src/farms/wanted.ts)
FarmUI.WANTED_ENABLED = false
function FarmUI.Wanted(spot)
  if not FarmUI.WANTED_ENABLED then return false end
  local f = spot and spot.community
  return f ~= nil and (tonumber(f.hours) or 0) < FarmData.POPULAR_HOURS
end
function FarmUI.WantedTag(spot) return FarmUI.Wanted(spot) and not spot.weekly end

-- La única insignia de arriba a la derecha de la tarjeta (elevate-farm-ui): "here" (estás en la
-- zona), "week" (farmeo de la semana), "wanted" (se busca) o nil, por ese orden
function FarmUI.CardBadge(spot)
  if spot.here then return "here" end
  if spot.weekly then return "week" end
  if FarmUI.WantedTag(spot) then return "wanted" end
  return nil
end

local function CommunityTooltip(f)
  return function(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(f.mapID) .. ES.SEP .. FarmUI.ActivityName(f.activity))
    GameTooltip:AddLine(L["Lo que cae por hora:"], 1, 0.82, 0)
    local total = FarmData.PerHour(f) -- (rare-jackpot) una vez para todos
    for _, it in ipairs(f.items) do
      GameTooltip:AddDoubleLine(FarmUI.ItemTags(ItemLabel(it.itemID), it.itemID, FarmData.IsRare(f, it.perHour, it.itemID, total)), string.format(L["%.1f/h"], it.perHour), 1, 1, 1, 1, 1, 1)
    end
    if (f.moneyPerHour or 0) > 0 then
      GameTooltip:AddDoubleLine(L["Monedas recogidas"], PerHourText(f.moneyPerHour), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
  end
end

-- El azul de lo que se pulsa para el enlace de la app (como la línea de la app del panel)
local APP_BLUE = "|cff80ccff"

-- Las líneas de la parte de la comunidad (para ES.UI.RenderLines)
function FarmUI.CommunityLines()
  local data = FarmData.Read()
  local lines = { { section = L["Spots de farmeo"] } }
  local function Note(text, color)
    lines[#lines + 1] = { icon = ICON, title = (color or GREY) .. text .. "|r", sub = "", value = "", note = true }
  end
  if data.state == "none" then
    -- (en azul: en la pestaña se pulsa y da el enlace de la app; farm-app-note-clickable)
    Note(L["Spots de farmeo: disponibles con la app de Crafter's Journal."], APP_BLUE)
    return lines, data
  elseif data.state == "update" then
    Note(L["Actualiza Crafter's Journal para ver los spots de farmeo."], ORANGE)
    return lines, data
  end
  if data.stale then Note(string.format(L["Datos de hace %d días."], data.ageDays), ORANGE) end
  if #data.farms == 0 then Note(L["Aún no hay spots de farmeo publicados."]) end
  local farms = {}
  for i, f in ipairs(data.farms) do farms[i] = { f = f, perHour = FarmData.PerHour(f) } end
  table.sort(farms, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.f.mapID ~= b.f.mapID then return a.f.mapID < b.f.mapID end
    return a.f.activity < b.f.activity
  end)
  for _, e in ipairs(farms) do
    local f = e.f
    local sub = LevelsText(f)
    lines[#lines + 1] = {
      icon = ACTIVITY_ICON[f.activity] or ICON,
      title = Farm.ZoneName(f.mapID) .. ES.SEP .. FarmUI.ActivityName(f.activity)
        .. (f.weekly and (GOLD .. "  " .. L["de la semana"] .. "|r") or ""),
      sub = sub, value = PerHourText(e.perHour), tooltip = CommunityTooltip(f), community = f,
    }
  end
  -- (neutro: nada de membresía dentro del addon; política de Blizzard. farm-hour-progress)
  -- Sin decir cuántos: el total de farmeos publicados no se enseña (hide-farm-total-nonmembers, en Services)
  -- (farm-more-on-web, Bruno 12-18: con solo los de la semana parecía roto) Claro y en azul: en la
  -- pestaña se pulsa y da el enlace de /farms de la web
  if data.more > 0 then Note(L["Estos son los spots de la semana. Hay muchos más en la web."], APP_BLUE) end
  return lines, data
end

-- Los avisos de la comunidad en una línea (los de FarmUI.CommunityLines, con sus
-- colores), o nil si no hay ninguno: van en la línea de estado de la pestaña
function FarmUI.CommunityNotice()
  local parts = {}
  for _, line in ipairs((FarmUI.CommunityLines())) do
    if line.note then parts[#parts + 1] = line.title end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, "  ")
end

---------------------------------------------------------------------------
-- Pestaña
---------------------------------------------------------------------------
local function SessionTooltip(s)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(date and date("%d/%m/%Y %H:%M", s.started) or tostring(s.started))
    for _, seg in ipairs(s.segs) do
      GameTooltip:AddDoubleLine(Farm.ZoneName(seg.mapID, seg.zone), Span(seg.time), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Clic derecho: borrarla."], 0.5, 0.8, 1, true)
    GameTooltip:Show()
  end
end

-- La pestaña es de información: arriba, tres cifras de la vista; luego una tarjeta por
-- spot de farmeo (zona y actividad) con el mapa de la zona, el oro por hora (en «Mis
-- farmeos», tus sesiones, tu tiempo y lo que sacaste) y una hilera con lo que cae. Por
-- oro por hora. Clic en una tarjeta: su vista de detalle (ver «Vista de detalle»).
-- (Sin saturación: con pocos jugadores de la app no es fiable; hide-farm-crowding.)
--   [Spots de farmeo (n)][Mis farmeos (n)]          [Todas][iconos de actividad]
--   ┌────────────────┐ ┌────────────────┐ ┌────────────────┐   como las de la web
--   │[⚔][🔪]  semana │ │                │ │                │   (farm-cards-like-web):
--   │ mapa           │ │                │ │                │   CARD_W × CARD_H, 3 por fila
--   │ Zona           │ │                │ │                │
--   │ Bichos + Desuello                  │ │                │
--   │ 12g /h         │
--   │ + 3g en raros  │   (en su línea: al lado se cortaba)
--   │▒▢▢▢▢▢▢ +3  ▂▄▆▒│   bandeja del botín (cantidad por hora en cada icono) y el medidor
--   (el nivel, «Nv 50-55», en una etiqueta abajo a la derecha del mapa, solo si no llega a 60;
--   farm-card-badges)
--   └────────────────┘
local CARD_W, CARD_H, CARD_GAP, ART_H = 244, 236, 14, 108
-- La barra de filtros: dos filas (farm-filters), la de las vistas y actividades y la de buscar y los desplegables
local ROW_H, ROW2_Y = 22, 28
local BAR_H = ROW2_Y + ROW_H + 4
FarmUI.BAR_H, FarmUI.ROW2_Y = BAR_H, ROW2_Y
local HEAD_H = 26 -- la cabecera del detalle (Volver, iconos y zona): una fila
local CARD_ITEMS = 6    -- objetos de la hilera de cada tarjeta (y luego «+N» si hay más)
local ITEM_SIZE = 28    -- con su borde de calidad
local CARD_PAD = 8      -- margen de la hilera de objetos a los bordes de la tarjeta
local CARD_ACTS = 4     -- iconos de actividad como mucho, arriba a la izquierda del mapa
local ACT_SIZE = 24
local CLASS_SIZE = 18   -- (farm-filters) los iconos de clase de la tarjeta, a la derecha del oro
FarmUI.CARD_CLASSES = 3 -- como mucho; luego «+N»
-- La hilera de objetos (y el hueco del «+N») cabe entera dentro de la tarjeta, repartida a lo ancho
-- Sin el medidor (farm-count-not-meter) la bandeja es toda de los objetos: «N farmeos» no cabía al
-- lado y va en la línea de los raros, sin hueco vacío
local TRAY_H = ITEM_SIZE + 18 -- la bandeja oscura del botín, abajo
local ITEM_GAP = (CARD_W - 2 * CARD_PAD - (CARD_ITEMS + 1) * ITEM_SIZE) / CARD_ITEMS
-- Las de la comunidad no llevan sesiones ni valor: más bajas, sin hueco entre los raros y la
-- bandeja (captura de Bruno, farm-card-badges): mapa + oro + raros + un respiro + bandeja
local CARD_H_SPOTS = 4 + ART_H + 9 + 18 + 4 + 12 + 6 + TRAY_H + 1
FarmUI.CARD_W, FarmUI.CARD_H, FarmUI.CARD_H_SPOTS = CARD_W, CARD_H, CARD_H_SPOTS

-- El alto de las tarjetas de una vista (CARD_H queda para quien lo mida)
function FarmUI.CardHeight(spots)
  -- (las tuyas ya no llevan sesiones ni valor: todas bajas, como las de la comunidad; farm-mine-like-spots)
  return CARD_H_SPOTS
end

-- Dónde empieza (x desde la izquierda de la tarjeta) el objeto i de la hilera (CARD_ITEMS + 1: el «+N»)
function FarmUI.CardItemX(i) return CARD_PAD + (i - 1) * (ITEM_SIZE + ITEM_GAP) end
FarmUI.CARD_ITEMS, FarmUI.CARD_ITEM_SIZE, FarmUI.CARD_ACTS = CARD_ITEMS, ITEM_SIZE, CARD_ACTS
FarmUI.CARD_PAD = CARD_PAD

-- La cantidad por hora sobre el icono, como la web: sin decimales desde 10, si no con uno
-- (sin «.0»): 41.2 → "41", 3.1 → "3.1", 2 → "2"
function FarmUI.CountText(n)
  n = tonumber(n) or 0
  if n >= 10 then return tostring(math.floor(n + 0.5)) end
  local s = string.format("%.1f", n)
  return (s:gsub("%.0$", ""))
end

-- La actividad del spot y las que se hacen a la vez: «Matar bichos + Desuello»
function FarmUI.ActivitiesName(spot)
  local names = { FarmUI.ActivityName(spot.activity) }
  for _, a in ipairs(spot.also or {}) do names[#names + 1] = FarmUI.ActivityName(a) end
  -- El farmeo padre (farm-parent-groups): «Bichos · Jadefire Satyr»
  local text = table.concat(names, " + ")
  if spot.groupName then text = text .. ES.SEP .. ES:NpcLabel(spot.groupName) end
  -- (farm-dungeons) «Mazmorra · Bichos»
  if type(spot.mapID) == "number" and spot.mapID < 0 then text = L["Mazmorra"] .. ES.SEP .. text end
  return text
end

-- (farm-card-text-fit, Bruno 12-21: «que no se corten los textos en las tarjetas») La línea de las
-- actividades de la tarjeta, la más larga que cabe: fits(texto) dice si cabe. Quita, por orden, lo que
-- ya se ve en otro sitio: el farmeo padre (en el detalle y el tooltip), «Mazmorra ·» (lo dice la zona)
-- y, al final, las actividades de detrás de la primera, que pasan a «+N» (sus iconos están en el mapa)
-- El ancho entero de un texto, aunque se corte al pintarlo
function FarmUI.TextWidth(fs)
  local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
  return tonumber(w) or 0
end

function FarmUI.CardActText(spot, fits)
  local names = { FarmUI.ActivityName(spot.activity) }
  for _, a in ipairs(spot.also or {}) do names[#names + 1] = FarmUI.ActivityName(a) end
  local acts = table.concat(names, " + ")
  local dungeon = type(spot.mapID) == "number" and spot.mapID < 0
  local tries = { FarmUI.ActivitiesName(spot) }
  if spot.groupName then
    tries[#tries + 1] = dungeon and (L["Mazmorra"] .. ES.SEP .. acts) or acts
  end
  if dungeon then tries[#tries + 1] = acts end
  for n = #names - 1, 1, -1 do
    tries[#tries + 1] = table.concat(names, " + ", 1, n) .. " +" .. (#names - n)
  end
  for _, text in ipairs(tries) do
    if fits(text) then return text end
  end
  return tries[#tries]
end
local TOOLTIP_ITEMS = 8 -- objetos en el tooltip de la tarjeta

-- Lo elegido en la pestaña (hasta /reload): la vista ("spots" | "mine"), el filtro por
-- actividad, el tramo de nivel (bracket: nil = el de tu nivel, 0 = todos, 1-6 = FarmData.BRACKETS;
-- farm-level-range) y el spot cuyo
-- detalle se ve (su clave, o nil: las tarjetas)
-- sort: nil = más oro por hora, "recent" = lo más reciente, farm-sort-spots)
-- (farm-filters) class: nil = la tuya (si hay clases), "all" = todas, o una clase; place: nil |
-- "open" | "dungeon"; search: el texto de buscar objeto, o nil
local view = { mode = "spots", activity = nil, bracket = nil, detail = nil, sort = nil, class = nil, place = nil, search = nil }
FarmUI.view = view

-- Los trozos del mapa de una zona para pintarlo en w × h (a lo ancho, recortando
-- arriba y abajo por igual): { { file, x, y, w, h, left, right, top, bottom } } o nil si
-- el juego no da el mapa (C_Map.GetMapArtLayers / GetMapArtLayerTextures)
-- (farm-dungeons) El mapa que se pinta para un spot: el suyo o, en una mazmorra (mapID
-- negativo), el de la zona de su entrada (Forever no tiene mapas de mazmorra)
function FarmUI.ArtMap(mapID)
  local d = Farm.Dungeon(mapID)
  if d then return d.map end
  return mapID
end

function FarmUI.MapTiles(mapID, w, h)
  mapID = FarmUI.ArtMap(mapID)
  local C = C_Map
  if not (C and C.GetMapArtLayers and C.GetMapArtLayerTextures) or type(mapID) ~= "number" or mapID <= 0 then return nil end
  local layers = C.GetMapArtLayers(mapID)
  local layer = type(layers) == "table" and layers[1]
  local files = C.GetMapArtLayerTextures(mapID, 1)
  if type(layer) ~= "table" or type(files) ~= "table" or #files == 0 then return nil end
  local LW, LH, TW, TH = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
  if not (LW and LH and TW and TH and LW > 0 and LH > 0 and TW > 0 and TH > 0) then return nil end
  local cols = math.ceil(LW / TW)
  local scale = w / LW
  local visH = math.min(LH, h / scale)       -- alto del mapa que se ve (en píxeles del mapa)
  local y0 = (LH - visH) / 2                  -- lo que se recorta arriba
  local tiles = {}
  -- Un trozo de (px0, py0) a (px1, py1) en píxeles del mapa, de un archivo cuyo rincón está
  -- en (fx, fy) y mide fw × fh, recortado a lo que se ve
  local function Add(file, fx, fy, fw, fh, px1, py1, overlay)
    local x0, x1 = math.max(fx, 0), math.min(px1, LW)
    local y1, y2 = math.max(fy, y0), math.min(py1, LH, y0 + visH)
    if x1 > x0 and y2 > y1 then
      tiles[#tiles + 1] = { file = file, x = x0 * scale, y = (y1 - y0) * scale, w = (x1 - x0) * scale, h = (y2 - y1) * scale,
        left = (x0 - fx) / fw, right = (x1 - fx) / fw, top = (y1 - fy) / fh, bottom = (y2 - fy) / fh, overlay = overlay }
    end
  end
  for i, file in ipairs(files) do
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    Add(file, c * TW, r * TH, TW, TH, c * TW + TW, r * TH + TH)
  end
  local nBase = #tiles
  -- Sin niebla de guerra: todas las capas de exploración encima (Data/MapOverlays.lua)
  for _, o in ipairs(FarmUI.MapOverlays(mapID, TW / 256)) do Add(o.file, o.x, o.y, o.fw, o.fh, o.x + o.w, o.y + o.h, true) end
  return nBase > 0 and tiles or nil
end

-- Las piezas de las capas de exploración de una zona (Data/MapOverlays.lua, todas: la zona
-- como explorada), en píxeles de la capa del mapa (`k` = tileWidth / 256):
-- { { file, x, y, w, h (lo que se ve), fw, fh (lo que mide su archivo) } }. Como
-- MapExplorationPin de Blizzard: piezas de 256 por filas; la última de cada fila o columna
-- solo hasta el borde de la capa, en un archivo de lado potencia de 2 (desde 32)
local OVERLAY_TILE = 256
local function FileSide(px)
  if px >= OVERLAY_TILE then return OVERLAY_TILE end
  local side = 32
  while side < px do side = side * 2 end
  return side
end

function FarmUI.MapOverlays(mapID, k)
  local out = {}
  local data = ES.Data and ES.Data.MapOverlays
  local layers = type(data) == "table" and data[mapID]
  if type(layers) ~= "table" then return out end
  k = k or 1
  for _, o in ipairs(layers) do
    local W, H, X, Y = o[1], o[2], o[3], o[4]
    if type(W) == "number" and type(H) == "number" and W > 0 and H > 0 then
      local cols, rows = math.ceil(W / OVERLAY_TILE), math.ceil(H / OVERLAY_TILE)
      if #o - 4 == cols * rows then
        for r = 0, rows - 1 do
          local ph = math.min(OVERLAY_TILE, H - r * OVERLAY_TILE)
          local fh = FileSide(ph)
          for c = 0, cols - 1 do
            local pw = math.min(OVERLAY_TILE, W - c * OVERLAY_TILE)
            local fw = FileSide(pw)
            out[#out + 1] = { file = o[5 + r * cols + c],
              x = (X + c * OVERLAY_TILE) * k, y = (Y + r * OVERLAY_TILE) * k,
              w = pw * k, h = ph * k, fw = fw * k, fh = fh * k }
          end
        end
      end
    end
  end
  return out
end

-- Los spots de las tarjetas de una vista ("spots": los de la comunidad; "mine": los
-- tuyos, por oro por hora), con el filtro de la pestaña. Sin vista, la de la pestaña
-- Tu nivel (el del personaje; sin él, el máximo)
function FarmUI.PlayerLevel()
  local n = UnitLevel and tonumber(UnitLevel("player"))
  return n and n >= 1 and math.floor(n) or FarmData.MAX_LEVEL
end

-- El tramo elegido (índice; 0 = todos), por defecto el de tu nivel, y sus niveles { lo, hi } (todos: nil)
function FarmUI.Bracket()
  return view.bracket or FarmData.BracketOf(FarmUI.PlayerLevel())
end
function FarmUI.LevelRange()
  return FarmData.BRACKETS[FarmUI.Bracket()]
end
-- «Niveles 51-60» o «Todos los niveles»
function FarmUI.BracketName(i)
  local b = FarmData.BRACKETS[i]
  return b and (L["Niveles"] .. " " .. b[1] .. "-" .. b[2]) or L["Todos los niveles"]
end

function FarmUI.Spots(mode)
  mode = mode or view.mode
  if mode == "mine" then
    return FarmData.Spots({ source = "own", activity = view.activity, sort = view.sort, place = view.place, search = view.search })
  end
  return FarmData.Spots({ source = "community", activity = view.activity, range = FarmUI.LevelRange(), sort = view.sort,
    class = FarmUI.Class(), place = view.place, search = view.search })
end

-- El orden de las tarjetas (farm-sort-spots): nil = más oro por hora, "recent" = lo más reciente
FarmUI.SORTS = { false, "recent" }
function FarmUI.SortName(sort)
  return sort == "recent" and L["Recientes"] or L["Más oro"]
end
function FarmUI.Sort() return view.sort end
function FarmUI.SetSort(sort)
  view.sort = sort == "recent" and "recent" or nil
  ES:RenderFarm()
end

local function SpotTooltip(spot)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone) .. ES.SEP .. FarmUI.ActivitiesName(spot))
    local f, row = spot.community, spot.own
    if f then
      GameTooltip:AddDoubleLine(L["Oro por hora"], PerHourText(spot.perHour), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(FarmUI.FarmCount(f), 0.8, 0.8, 0.8)
      -- (farm-filters) quién lo farmea: el icono y el nombre de cada clase, con sus farmeos
      local classes = FarmUI.ClassesText(spot.classes)
      if classes then GameTooltip:AddLine(classes, 1, 1, 1, true) end
    end
    if row then
      GameTooltip:AddDoubleLine(L["Tu oro por hora"], PerHourText(row.perHour), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(Span(row.time) .. ES.SEP .. ES.Money(math.floor(row.value + 0.5)), 0.8, 0.8, 0.8)
    end
    if #spot.items > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(L["Lo que cae por hora:"], 1, 0.82, 0)
      for i, it in ipairs(spot.items) do
        if i > TOOLTIP_ITEMS then break end
        GameTooltip:AddDoubleLine(string.format("%s  " .. GREY .. L["%.1f/h"] .. "|r", (ItemLabel(it.itemID)), it.perHour),
          PerHourText(it.value), 1, 1, 1, 1, 1, 1)
      end
    end
    local money = (f and f.moneyPerHour) or (row and row.money * 3600 / math.max(row.time, 1)) or 0
    if money > 0 then GameTooltip:AddDoubleLine(L["Monedas recogidas"], PerHourText(money), 1, 1, 1, 1, 1, 1) end
    GameTooltip:AddLine(L["Con los precios de tu último escaneo (lo que deja la AH o el vendedor, el mayor)."], 0.6, 0.6, 0.6, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Clic: ver el detalle."], 0.5, 0.8, 1, true)
    GameTooltip:Show()
  end
end

-- El nombre de un objeto con sus etiquetas en gris: « · contenido» si es una caja que vale lo que
-- trae (container-contents-value) y « · raro» si salió pocas veces
function FarmUI.ItemTags(name, itemID, rare)
  local tags = ""
  if Farm.Contents(itemID) then tags = tags .. ES.SEP .. L["contenido"] end
  if rare then tags = tags .. ES.SEP .. L["raro"] end
  return tags ~= "" and (name .. GREY .. tags .. "|r") or name
end

-- Una caja que se abre (container-contents-value): «Valor de su contenido» y lo que suele traer
-- (los CONTENTS_TIP de más valor). Sin líneas si no es una caja. Devuelve si lo era
FarmUI.CONTENTS_TIP = 5
function FarmUI.ContentsTip(itemID)
  local box = Farm.Contents(itemID)
  if not box then return false end
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(L["Valor de su contenido"], ES.Money(math.floor(box.value + 0.5)), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddLine(L["Suele traer:"], 1, 0.82, 0)
  for i = 1, math.min(FarmUI.CONTENTS_TIP, #box.items) do
    local it = box.items[i]
    GameTooltip:AddDoubleLine(string.format("%s x%s", (ItemLabel(it.itemID)), FarmUI.CountNum(it.count)),
      it.value > 0 and ES.Money(math.floor(it.value + 0.5)) or (GREY .. "—|r"), 1, 1, 1, 1, 1, 1)
  end
  if box.money > 0 then
    GameTooltip:AddDoubleLine(L["Monedas recogidas"], ES.Money(math.floor(box.money + 0.5)), 1, 1, 1, 1, 1, 1)
  end
  return true
end

-- Cantidad media con lo justo: «0.8», «1.2», «2» (dos decimales por debajo de 0,1)
function FarmUI.CountNum(n)
  n = tonumber(n) or 0
  if n >= 0.1 then
    local s = string.format("%.1f", n):gsub("%.0$", "")
    return s
  end
  return (string.format("%.2f", n))
end

local function ItemTip(self)
  if not self.itemID then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:AddLine((ItemLabel(self.itemID))) end
  FarmUI.ContentsTip(self.itemID)
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(string.format(L["%.1f/h"], self.perHour or 0), PerHourText(self.value), 1, 0.82, 0, 1, 1, 1)
  -- (en «Lo que cae», la parte del valor: en la fila es solo la raya, farm-detail-fill)
  if self.share then
    GameTooltip:AddDoubleLine(L["Parte del valor"], string.format("%.0f %%", self.share * 100), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:Show()
end

local function Backdrop(f, r, g, b, a)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  f:SetBackdropColor(r, g, b, a)
  f:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
end

local BORDER, BORDER_HOVER, BORDER_HERE = { 0.52, 0.38, 0.17 }, { 1, 0.82, 0.25 }, { 0.35, 0.85, 0.4 }
local function CardBorder(card, hover)
  local c = hover and BORDER_HOVER or (card.spot and card.spot.here and BORDER_HERE) or BORDER
  card:SetBackdropBorderColor(c[1], c[2], c[3], 1)
end

-- Las etiquetas de un spot (farm-detail-like-card), con el mismo dibujo en la tarjeta y en el detalle:
--   week   «de la semana»: pastilla dorada con degradado, marco oscuro y un brillo fino arriba
--   level  «Nv 50-55»: borde dorado sobre fondo oscuro
--   wanted «Se busca»: pastilla oscura con el texto azul
--   here   «Estás aquí»: pastilla oscura con el texto verde
-- FarmUI.SetBadge(b, texto) le pone el texto y el ancho; sin texto, la esconde
local BADGE_TEXT = { week = "|cff2a1805", wanted = WANTED_COLOR, here = GREEN, level = "", dungeon = "|cff5fd6cf" }
function FarmUI.Badge(parent, kind, frameType)
  local b = CreateFrame(frameType or "Frame", nil, parent)
  b.kind = kind
  b:SetHeight(kind == "week" and 20 or kind == "level" and 18 or 16)
  b:SetFrameLevel((tonumber(parent:GetFrameLevel()) or 0) + 2)
  b.edge = b:CreateTexture(nil, "BACKGROUND", nil, 0)
  b.edge:SetAllPoints()
  b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
  if kind == "week" or kind == "level" then
    b.bg:SetPoint("TOPLEFT", 1, -1)
    b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  else
    b.bg:SetAllPoints()
  end
  if kind == "week" then
    b.edge:SetColorTexture(0.22, 0.14, 0.04, 0.95)
    if CreateColor and b.bg.SetGradient then
      b.bg:SetColorTexture(1, 1, 1, 1)
      b.bg:SetGradient("VERTICAL", CreateColor(0.80, 0.56, 0.16, 1), CreateColor(1, 0.86, 0.42, 1))
    else
      b.bg:SetColorTexture(0.92, 0.72, 0.28, 1)
    end
    b.shine = b:CreateTexture(nil, "BORDER")
    b.shine:SetColorTexture(1, 0.96, 0.75, 0.8)
    b.shine:SetPoint("TOPLEFT", b.bg, "TOPLEFT", 0, 0)
    b.shine:SetPoint("TOPRIGHT", b.bg, "TOPRIGHT", 0, 0)
    b.shine:SetHeight(1)
  elseif kind == "level" then
    b.edge:SetColorTexture(0.79, 0.64, 0.29, 1)
    b.bg:SetColorTexture(0.10, 0.07, 0.03, 1)
  else
    b.edge:SetColorTexture(0, 0, 0, 0)
    b.bg:SetColorTexture(0.06, 0.04, 0.02, 0.85)
  end
  b.text = ES.UI.Label(b, "", "GameFontNormalSmall")
  b.text:SetPoint("CENTER", 0, 0)
  if kind == "week" and b.text.SetShadowOffset then b.text:SetShadowOffset(0, 0) end
  b:Hide()
  return b
end

function FarmUI.SetBadge(b, text)
  if not text or text == "" then
    b.text:SetText("")
    b:Hide()
    return
  end
  b.text:SetText((BADGE_TEXT[b.kind] or "") .. text .. (BADGE_TEXT[b.kind] ~= "" and "|r" or ""))
  b:SetWidth((tonumber(b.text:GetStringWidth()) or 0) + (b.kind == "week" and 14 or b.kind == "level" and 12 or 10))
  b:Show()
end

-- La medalla del mejor farmeo en el visor (farm-best-run-medal): una copa con el tooltip
-- «Mejor farmeo», en vez de la etiqueta «el mejor»
-- (Bruno 12-16: el icono de antes, la ficha del Alba Argenta, no se entendía) Una copa dorada
-- propia, en Media: está seguro en cualquier cliente
FarmUI.MEDAL_ICON = "Interface\\AddOns\\CraftersJournal\\Media\\Farm\\Trophy"
function FarmUI.MedalIcon() return FarmUI.MEDAL_ICON end
function FarmUI.Medal(parent)
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(20, 20)
  m:SetFrameLevel((tonumber(parent:GetFrameLevel()) or 0) + 2)
  -- (la copa sola, sin marco: su dibujo ya lleva el borde)
  m.icon = m:CreateTexture(nil, "ARTWORK")
  m.icon:SetAllPoints()
  m.icon:SetTexture(FarmUI.MedalIcon())
  if m.EnableMouse then m:EnableMouse(true) end
  m:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Mejor farmeo"], 1, 0.82, 0)
    GameTooltip:Show()
  end)
  m:SetScript("OnLeave", function() GameTooltip:Hide() end)
  m:Hide()
  return m
end

-- Una tarjeta vacía (StyleCard la llena)
local function CreateCard(parent)
  local Label = ES.UI.Label
  local card = CreateFrame("Button", nil, parent, "BackdropTemplate")
  card:SetSize(CARD_W, CARD_H)
  Backdrop(card, 0.13, 0.10, 0.07, 0.96)
  -- El mapa: trozos dentro de un marco a 4 px del borde
  card.art = CreateFrame("Frame", nil, card)
  card.art:SetPoint("TOPLEFT", 4, -4)
  card.art:SetSize(CARD_W - 8, ART_H)
  card.artBg = card.art:CreateTexture(nil, "BACKGROUND")
  card.artBg:SetAllPoints()
  card.tiles = {}
  -- Banda oscura abajo del mapa con la zona y, debajo, la actividad (o las actividades)
  card.band = card.art:CreateTexture(nil, "ARTWORK")
  card.band:SetPoint("BOTTOMLEFT")
  card.band:SetPoint("BOTTOMRIGHT")
  card.band:SetHeight(40)
  card.band:SetColorTexture(0, 0, 0, 0.66)
  card.zone = Label(card.art, "", "GameFontNormalLarge")
  card.zone:SetPoint("BOTTOMLEFT", 7, 19)
  card.zone:SetPoint("RIGHT", card.art, "RIGHT", -6, 0)
  card.zone:SetJustifyH("LEFT")
  card.zone:SetWordWrap(false)
  card.act = Label(card.art, "", "GameFontHighlightSmall")
  card.act:SetPoint("BOTTOMLEFT", 7, 6)
  card.act:SetPoint("RIGHT", card.art, "RIGHT", -6, 0)
  card.act:SetJustifyH("LEFT")
  card.act:SetWordWrap(false)
  -- Arriba a la izquierda, un icono por actividad (la del spot primero), en un cuadro oscuro
  card.actIcons = {}
  for i = 1, CARD_ACTS do
    local bg = card.art:CreateTexture(nil, "ARTWORK")
    bg:SetSize(ACT_SIZE, ACT_SIZE)
    bg:SetPoint("TOPLEFT", 5 + (i - 1) * (ACT_SIZE + 4), -5)
    bg:SetColorTexture(0.06, 0.04, 0.02, 0.85)
    local icon = card.art:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("TOPLEFT", bg, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    card.actIcons[i] = { bg = bg, icon = icon }
  end
  card.actIcon = card.actIcons[1].icon
  -- Arriba a la derecha: «de la semana» (fondo dorado, como la web) y «Estás aquí»
  -- «de la semana»: pastilla dorada con degradado y borde oscuro, solo texto (Bruno 12-14: fuera la
  -- estrella con el círculo negro)
  card.weekTag = Label(card.art, "", "GameFontNormalSmall")
  card.weekTag:SetPoint("TOPRIGHT", -11, -10)
  if card.weekTag.SetShadowOffset then card.weekTag:SetShadowOffset(0, 0) end
  card.weekEdge = card.art:CreateTexture(nil, "ARTWORK", nil, 1)
  card.weekEdge:SetColorTexture(0.22, 0.14, 0.04, 0.95)
  card.weekEdge:SetPoint("TOPLEFT", card.weekTag, "TOPLEFT", -7, 5)
  card.weekEdge:SetPoint("BOTTOMRIGHT", card.weekTag, "BOTTOMRIGHT", 7, -5)
  card.weekBg = card.art:CreateTexture(nil, "ARTWORK", nil, 2)
  card.weekBg:SetPoint("TOPLEFT", card.weekEdge, "TOPLEFT", 1, -1)
  card.weekBg:SetPoint("BOTTOMRIGHT", card.weekEdge, "BOTTOMRIGHT", -1, 1)
  if CreateColor and card.weekBg.SetGradient then
    card.weekBg:SetColorTexture(1, 1, 1, 1)
    card.weekBg:SetGradient("VERTICAL", CreateColor(0.80, 0.56, 0.16, 1), CreateColor(1, 0.86, 0.42, 1))
  else
    card.weekBg:SetColorTexture(0.92, 0.72, 0.28, 1)
  end
  -- (un brillo fino arriba, como el borde de una moneda)
  card.weekShine = card.art:CreateTexture(nil, "ARTWORK", nil, 3)
  card.weekShine:SetColorTexture(1, 0.96, 0.75, 0.8)
  card.weekShine:SetPoint("TOPLEFT", card.weekBg, "TOPLEFT", 0, 0)
  card.weekShine:SetPoint("TOPRIGHT", card.weekBg, "TOPRIGHT", 0, 0)
  card.weekShine:SetHeight(1)
  card.hereTag = Label(card.art, "", "GameFontNormalSmall")
  card.hereTag:SetPoint("TOPRIGHT", -6, -8)
  -- «Se busca» (farm-hour-progress): spots con pocos datos, arriba a la derecha (donde iría «de la
  -- semana», que gana). Botón para su tooltip; su clic es el de la tarjeta
  local wanted = FarmUI.Badge(card.art, "wanted", "Button")
  wanted:SetPoint("TOPRIGHT", -6, -6)
  wanted:SetScript("OnEnter", function(self)
    CardBorder(card, true)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Se busca"])
    GameTooltip:AddLine(L["Pocos datos todavía: un farmeo de 60 min aquí ayuda mucho."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  wanted:SetScript("OnLeave", function() GameTooltip:Hide() CardBorder(card, false) end)
  wanted:SetScript("OnClick", function() if card.onClick then card.onClick(card) end end)
  wanted:Hide()
  card.wantedTag = wanted
  -- Abajo a la derecha del mapa, la etiqueta de nivel de los spots de subir nivel (farm-card-badges):
  -- borde dorado sobre fondo oscuro; los de 60 no la llevan
  local lvl = FarmUI.Badge(card.art, "level")
  lvl:SetPoint("BOTTOMRIGHT", -6, 7)
  card.levelTag = lvl
  -- Oro por hora, grande, y debajo lo de los raros aparte (al lado no cabía: se cortaba)
  card.gold = Label(card, "", "GameFontNormalLarge")
  card.gold:SetPoint("TOPLEFT", card.art, "BOTTOMLEFT", 4, -9)
  card.gold:SetPoint("RIGHT", -8, 0)
  card.gold:SetJustifyH("LEFT")
  -- (farm-filters) Las clases que lo farmean, a la derecha del oro: la que más, la primera (de
  -- derecha a izquierda, la primera la más pegada al borde); «+N» si hay más
  card.classIcons = {}
  for i = 1, FarmUI.CARD_CLASSES do
    local slot = CreateFrame("Frame", nil, card)
    slot:SetSize(CLASS_SIZE, CLASS_SIZE)
    slot.edge = slot:CreateTexture(nil, "BACKGROUND")
    slot.edge:SetAllPoints()
    slot.edge:SetColorTexture(0, 0, 0, 0.9)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetPoint("TOPLEFT", 1, -1)
    slot.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    slot:Hide()
    card.classIcons[i] = slot
  end
  card.classMore = Label(card, "", "GameFontDisableSmall")
  -- Cuántos farmeos hay detrás de la media (farm-count-not-meter), a la derecha de la línea de los
  -- raros: así esa línea no queda vacía cuando no hay raros
  card.farms = Label(card, "", "GameFontDisableSmall")
  card.farms:SetPoint("TOPRIGHT", card.gold, "BOTTOMRIGHT", 0, -4)
  card.farms:SetJustifyH("RIGHT")
  card.rare = Label(card, "", "GameFontDisableSmall")
  card.rare:SetPoint("TOPLEFT", card.gold, "BOTTOMLEFT", 0, -4)
  card.rare:SetPoint("RIGHT", card.farms, "LEFT", -6, 0)
  card.rare:SetJustifyH("LEFT")
  card.rare:SetWordWrap(false)
  -- Los niveles (en Mis farmeos, tus sesiones y tu tiempo)
  card.source = Label(card, "", "GameFontDisableSmall")
  card.source:SetPoint("TOPLEFT", card.gold, "BOTTOMLEFT", 0, -20)
  card.source:SetPoint("RIGHT", -8, 0)
  card.source:SetJustifyH("LEFT")
  card.source:SetWordWrap(false)
  -- En Mis farmeos, lo que sacaste: «Valor del botín» y la cifra
  card.valueLabel = Label(card, "", "GameFontDisableSmall")
  card.valueLabel:SetPoint("TOPLEFT", card.source, "BOTTOMLEFT", 0, -6)
  card.valueText = Label(card, "", "GameFontHighlightSmall")
  card.valueText:SetPoint("LEFT", card.valueLabel, "RIGHT", 6, 0)
  -- La bandeja del botín (farm-card-badges): franja oscura abajo con una raya arriba y los objetos
  card.tray = card:CreateTexture(nil, "BORDER")
  card.tray:SetPoint("BOTTOMLEFT", 4, 4)
  card.tray:SetPoint("BOTTOMRIGHT", -4, 4)
  card.tray:SetHeight(TRAY_H - 4)
  card.tray:SetColorTexture(0.05, 0.04, 0.03, 0.9)
  card.trayLine = card:CreateTexture(nil, "ARTWORK")
  card.trayLine:SetPoint("BOTTOMLEFT", card.tray, "TOPLEFT", 0, 0)
  card.trayLine:SetPoint("BOTTOMRIGHT", card.tray, "TOPRIGHT", 0, 0)
  card.trayLine:SetHeight(1)
  card.trayLine:SetColorTexture(0.24, 0.20, 0.13, 1)
  -- La hilera de objetos, con la cantidad por hora sobre cada icono, y «+N» si hay más
  card.items = {}
  for i = 1, CARD_ITEMS do
    local b = CreateFrame("Button", nil, card)
    b:SetSize(ITEM_SIZE, ITEM_SIZE)
    b:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", FarmUI.CardItemX(i), CARD_PAD + 2)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.count = Label(b, "", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.count:SetJustifyH("RIGHT")
    b:SetScript("OnEnter", function(self) ItemTip(self) CardBorder(card, true) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() CardBorder(card, false) end)
    card.items[i] = b
  end
  -- «+N» (elevate-farm-ui): un hueco más de la bandeja, del tamaño de un objeto, con su borde
  card.moreBox = card:CreateTexture(nil, "ARTWORK", nil, 1)
  card.moreBox:SetSize(ITEM_SIZE, ITEM_SIZE)
  card.moreBox:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", FarmUI.CardItemX(CARD_ITEMS + 1), CARD_PAD + 2)
  card.moreBox:SetColorTexture(0.30, 0.25, 0.16, 0.9)
  card.moreFill = card:CreateTexture(nil, "ARTWORK", nil, 2)
  card.moreFill:SetPoint("TOPLEFT", card.moreBox, "TOPLEFT", 1, -1)
  card.moreFill:SetPoint("BOTTOMRIGHT", card.moreBox, "BOTTOMRIGHT", -1, 1)
  card.moreFill:SetColorTexture(0.09, 0.07, 0.05, 1)
  card.more = Label(card, "", "GameFontHighlightSmall")
  card.more:SetPoint("CENTER", card.moreBox, "CENTER", 0, 0)
  card.noItems = Label(card, "", "GameFontDisableSmall")
  card.noItems:SetPoint("BOTTOMLEFT", 10, 14)
  card:SetScript("OnEnter", function(self)
    CardBorder(self, true)
    if self.tooltip then self.tooltip(self) end
  end)
  card:SetScript("OnLeave", function(self)
    CardBorder(self, false)
    GameTooltip:Hide()
  end)
  card:SetScript("OnClick", function(self) if self.onClick then self.onClick(self) end end)
  return card
end

-- Los puntos del mapa de una tarjeta (map-every-farm): los sitios de lo mismo que pinta su
-- detalle (las criaturas que despojaste o que dice la comunidad, los nodos que dan lo que cae
-- o los bancos de pesca), repartidos si pasan de CARD_DOTS. { x1, y1, x2, y2, ... } de 0 a 1
local CARD_DOTS = 40
FarmUI.CARD_DOTS = CARD_DOTS
function FarmUI.CardDots(spot)
  -- (farm-dungeons) una mazmorra: solo su puerta, en el mapa de la zona de la entrada
  if type(spot.mapID) == "number" and spot.mapID < 0 then
    local d = Farm.Dungeon(spot.mapID)
    return d and { d.x, d.y } or {}
  end
  local ids = {}
  for i, it in ipairs(spot.items or {}) do ids[i] = it.itemID end
  local kind = FarmData.SpawnKind(spot.activity)
  local killed
  if kind == "npc" then
    killed = spot.own and Farm.SpotKills(spot.mapID, spot.activity) or nil
    killed = killed or (spot.community and spot.community.mobs) or nil
  end
  local all = {}
  for _, m in ipairs(FarmData.SpotMobs(spot.mapID, spot.activity, ids, killed)) do
    for _, v in ipairs(m.points) do all[#all + 1] = v end
  end
  local n = #all / 2
  if n <= CARD_DOTS then return all end
  local out, step = {}, n / CARD_DOTS
  for i = 0, CARD_DOTS - 1 do
    local k = math.floor(i * step) * 2 + 1
    out[#out + 1], out[#out + 2] = all[k], all[k + 1]
  end
  return out
end

-- El mapa de la zona en la tarjeta; sin mapa, el icono de la actividad en grande y oscuro
local function PaintArt(card, spot)
  local tiles = FarmUI.MapTiles(spot.mapID, CARD_W - 8, ART_H)
  for _, t in ipairs(card.tiles) do t:Hide() end
  -- (encima, los puntos de dónde se farmea: texturas reutilizadas, sin ratón)
  card.dots = card.dots or {}
  local shown = 0
  if tiles then
    local p = FarmUI.CardDots(spot)
    for i = 1, #p - 1, 2 do
      local px, py = FarmUI.MapPoint(spot.mapID, CARD_W - 8, ART_H, p[i], p[i + 1])
      if py >= 0 and py <= ART_H then
        shown = shown + 1
        local dot = card.dots[shown]
        if not dot then
          dot = card.art:CreateTexture(nil, "ARTWORK", nil, -1)
          dot:SetTexture("Interface\\AddOns\\CraftersJournal\\Media\\Assistant\\Dot")
          dot:SetSize(6, 6)
          dot:SetVertexColor(1, 0.82, 0.25, 0.95)
          card.dots[shown] = dot
        end
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", card.art, "TOPLEFT", px, -py)
        dot:Show()
      end
    end
  end
  for i = shown + 1, #card.dots do card.dots[i]:Hide() end
  card.dotsShown = shown
  if tiles then
    card.artBg:SetColorTexture(0.05, 0.04, 0.03, 1)
    card.artBg:SetTexCoord(0, 1, 0, 1)
    card.artBg:SetVertexColor(1, 1, 1, 1)
    for i, t in ipairs(tiles) do
      local tex = card.tiles[i]
      if not tex then
        tex = card.art:CreateTexture(nil, "BORDER")
        card.tiles[i] = tex
      end
      tex:SetDrawLayer("BORDER", t.overlay and 1 or 0)
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", t.x, -t.y)
      tex:SetSize(t.w, t.h)
      tex:SetTexture(t.file)
      tex:SetTexCoord(t.left, t.right, t.top, t.bottom)
      tex:SetVertexColor(0.9, 0.9, 0.9, 1)
      tex:Show()
    end
  else
    card.artBg:SetTexture(ACTIVITY_ICON[spot.activity] or ICON)
    card.artBg:SetTexCoord(0.15, 0.85, 0.3, 0.7)
    card.artBg:SetVertexColor(0.45, 0.4, 0.35, 1)
  end
end

-- Los iconos de la tarjeta: en una mazmorra, el de «Mazmorra» primero (farm-dungeons); luego la actividad y las
-- que se hacen a la vez
function FarmUI.CardActs(spot)
  local acts = {}
  if (tonumber(spot.mapID) or 0) < 0 then acts[1] = FarmUI.DUNGEON end
  acts[#acts + 1] = spot.activity
  for _, x in ipairs(spot.also or {}) do acts[#acts + 1] = x end
  return acts
end

-- (farm-filters) Los iconos de clase de la tarjeta, a la derecha del oro: los CARD_CLASSES que más
-- lo farmean, de izquierda a derecha, y «+N» con las demás. Sin clases, nada
function FarmUI.PaintCardClasses(card, classes)
  classes = classes or {}
  local n = math.min(#classes, FarmUI.CARD_CLASSES)
  local rest = #classes - n
  card.classMore:ClearAllPoints()
  card.classMore:SetPoint("TOPRIGHT", card.art, "BOTTOMRIGHT", -4, -12)
  card.classMore:SetText(rest > 0 and ("+" .. rest) or "")
  local right = rest > 0 and card.classMore or nil
  for i = FarmUI.CARD_CLASSES, 1, -1 do
    local slot = card.classIcons[i]
    local c = i <= n and classes[i][1] or nil
    slot.class = c
    if c and FarmUI.SetClassIcon(slot.icon, c) then
      slot:ClearAllPoints()
      if right then slot:SetPoint("RIGHT", right, "LEFT", right == card.classMore and -3 or -2, 0)
      else slot:SetPoint("TOPRIGHT", card.art, "BOTTOMRIGHT", -4, -8) end
      right = slot
      slot:Show()
    else
      slot:Hide()
    end
  end
  card.classesShown = n
end

-- (farm-filters) Las clases de un spot en una línea, con su icono, su nombre y cuántos farmeos:
-- «[i] Sacerdote 3  [i] Pícaro 2». nil sin clases
function FarmUI.ClassesText(classes)
  if not classes or #classes == 0 then return nil end
  local parts = {}
  for _, e in ipairs(classes) do
    parts[#parts + 1] = FarmUI.ClassIconText(e[1]) .. " " .. FarmUI.ClassColor(e[1]) .. FarmUI.ClassName(e[1]) .. "|r " .. e[2]
  end
  return table.concat(parts, "   ")
end

local function StyleCard(card, spot)
  card.spot = spot
  card.tooltip = SpotTooltip(spot)
  PaintArt(card, spot)
  -- Los iconos: la actividad del spot y las que se hacen a la vez (farm-cards-like-web)
  local acts = FarmUI.CardActs(spot)
  for i, slot in ipairs(card.actIcons) do
    local x = acts[i]
    if x then
      slot.icon:SetTexture(ACTIVITY_ICON[x] or ICON)
      slot.bg:Show()
      slot.icon:Show()
    else
      slot.bg:Hide()
      slot.icon:Hide()
    end
  end
  card.acts = acts
  -- La zona, grande (si no cabe, más pequeña) y debajo el nombre de las actividades
  -- La etiqueta de nivel (solo si no llega a 60) quita sitio a la zona y a las actividades
  local level = FarmUI.CardLevel(spot.community)
  local room = CARD_W - 8 - 13
  card.zone:ClearAllPoints()
  card.zone:SetPoint("BOTTOMLEFT", 7, 19)
  card.act:ClearAllPoints()
  card.act:SetPoint("BOTTOMLEFT", 7, 6)
  if level then
    FarmUI.SetBadge(card.levelTag, level)
    card.zone:SetPoint("RIGHT", card.levelTag, "LEFT", -4, 0)
    card.act:SetPoint("RIGHT", card.levelTag, "LEFT", -4, 0)
    room = room - (tonumber(card.levelTag:GetWidth()) or 0) - 4
  else
    card.levelTag:Hide()
    card.zone:SetPoint("RIGHT", card.art, "RIGHT", -6, 0)
    card.act:SetPoint("RIGHT", card.art, "RIGHT", -6, 0)
  end
  card.zone:SetFontObject(GameFontNormalLarge)
  card.zone:SetText(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone))
  if (tonumber(card.zone:GetStringWidth()) or 0) > room then
    card.zone:SetFontObject(GameFontNormal)
    if (tonumber(card.zone:GetStringWidth()) or 0) > room then card.zone:SetFontObject(GameFontNormalSmall) end
  end
  -- (farm-card-text-fit) sin «…»: la más larga que cabe
  card.act:SetText(FarmUI.CardActText(spot, function(text)
    card.act:SetText(text)
    return FarmUI.TextWidth(card.act) <= room
  end))
  card.weekTag:SetText(spot.weekly and ("|cff2a1805" .. L["de la semana"] .. "|r") or "")
  for _, part in ipairs({ card.weekEdge, card.weekBg, card.weekShine }) do
    if spot.weekly then part:Show() else part:Hide() end
  end
  local wanted = FarmUI.WantedTag(spot)
  FarmUI.SetBadge(card.wantedTag, wanted and L["Se busca"] or nil)
  card.hereTag:SetText(spot.here and (GREEN .. L["Estás aquí"] .. "|r") or "")
  -- (elevate-farm-ui) Una sola insignia arriba a la derecha: «Estás aquí» gana a «de la semana»,
  -- y esta a «Se busca». Las demás siguen en la ficha
  local badge = FarmUI.CardBadge(spot)
  card.badge = badge
  if badge ~= "week" then
    card.weekTag:SetText("")
    for _, part in ipairs({ card.weekEdge, card.weekBg, card.weekShine }) do part:Hide() end
  end
  if badge ~= "wanted" then card.wantedTag:Hide() end
  if badge ~= "here" then card.hereTag:SetText("") end
  card.gold:SetText(PerHourText(spot.perHour))
  -- Cuánto del oro por hora viene de lo que cayó pocas veces (ya sumado, Bruno 12-19)
  card.rare:SetText(spot.rarePerHour and string.format(L["%s en raros, ya sumado"], ES.Money(math.floor(spot.rarePerHour + 0.5))) or "")
  local f, row = spot.community, spot.own
  if f then
    -- Cada cosa en su sitio (farm-card-badges): el nivel, en la etiqueta del mapa (solo si no
    -- llega a 60); cuántos farmeos, en la línea de los raros; aquí nada
    card.source:SetText("")
    -- (farm-filters) con una clase elegida, solo los farmeos de esa clase
    card.farms:SetText(FarmUI.FarmCount(spot.classCount and { sessions = spot.classCount } or f))
    card.valueLabel:SetText("")
    card.valueText:SetText("")
  else
    -- Lo tuyo, como la de la comunidad (farm-mine-like-spots): cuántos farmeos (tus sesiones)
    card.source:SetText("")
    card.farms:SetText(FarmUI.FarmCount({ sessions = row and row.sessions or 0 }))
    card.valueLabel:SetText("")
    card.valueText:SetText("")
  end
  FarmUI.PaintCardClasses(card, spot.classes)
  local pending = {}
  for i, b in ipairs(card.items) do
    local it = spot.items[i]
    if it then
      b.itemID, b.perHour, b.value = it.itemID, it.perHour, it.value
      b.match = spot.match and spot.match[it.itemID] or nil -- (farm-filters) el objeto buscado
      b.icon:SetTexture(ItemIcon(it.itemID))
      b.count:SetText(FarmUI.CountText(it.perHour))
      local quality = FarmUI.ItemQuality(it.itemID)
      if quality == nil then pending[#pending + 1] = it.itemID end
      local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
      if qc then b.border:SetColorTexture(qc.r, qc.g, qc.b, 0.9) else b.border:SetColorTexture(0.4, 0.4, 0.4, 0.9) end
      -- (farm-filters) el objeto buscado, con un marco dorado y brillo alrededor
      if b.match then
        b.border:SetColorTexture(1, 0.82, 0.2, 1)
        if not b.glow then
          b.glow = b:CreateTexture(nil, "OVERLAY")
          b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
          b.glow:SetBlendMode("ADD")
          b.glow:SetPoint("CENTER", 0, 0)
          b.glow:SetSize(ITEM_SIZE * 1.85, ITEM_SIZE * 1.85)
          b.glow:SetVertexColor(1, 0.82, 0.2, 0.9)
        end
        b.glow:Show()
      elseif b.glow then
        b.glow:Hide()
      end
      b:Show()
    else
      b.itemID, b.match = nil, nil
      if b.glow then b.glow:Hide() end
      b:Hide()
    end
  end
  card.noItems:SetText(#spot.items == 0 and L["Solo monedas recogidas"] or "")
  local rest = #spot.items - CARD_ITEMS
  card.more:SetText(rest > 0 and ("+" .. rest) or "")
  card.moreBox:SetShown(rest > 0)
  card.moreFill:SetShown(rest > 0)
  CardBorder(card, false)
  return pending
end

---------------------------------------------------------------------------
-- (farm-list-view, Bruno 12-21: «en pantalla solo caben 3») Modo lista: una fila de una línea
-- por spot, como las de Inversiones. Sin mapa ni puntos (lo que más cuesta de la tarjeta):
--   [⚔][🌿] Zona                    de la semana   80g 29s/h   3 farmeos   ▢▢▢▢▢▢ +9
-- (farm-list-icons-only, Bruno 12-23) Las actividades, solo con sus iconos (todas: hasta CARD_ACTS); sus
-- nombres, en el tooltip. Detrás de la zona, en gris, solo el farmeo padre: distingue dos spots de una zona
-- Columnas desde la derecha: objetos, farmeos, oro por hora, etiqueta; la zona, lo que queda
---------------------------------------------------------------------------
local LIST_ROW_H, LIST_ROW_GAP = 26, 3
local LIST_ACTS, LIST_ACT = CARD_ACTS, 18          -- iconos de actividad de la fila y su tamaño
local LIST_ITEM, LIST_ITEM_GAP = 20, 3     -- los objetos de la fila (CARD_ITEMS, sin cifra: en su tooltip)
local LIST_ITEMS_W = CARD_ITEMS * (LIST_ITEM + LIST_ITEM_GAP) + 26 -- y el «+N»
local LIST_FARMS_W, LIST_GOLD_W, LIST_TAG_W = 76, 112, 92
FarmUI.LIST_ROW_H, FarmUI.LIST_ROW_GAP = LIST_ROW_H, LIST_ROW_GAP
FarmUI.LIST_FARMS_W, FarmUI.LIST_TAG_W = LIST_FARMS_W, LIST_TAG_W
-- Dónde empieza el nombre y cuánto ocupan las columnas de su derecha
FarmUI.LIST_NAME_X = 5 + LIST_ACTS * (LIST_ACT + 2) + 4
FarmUI.LIST_NAME_RIGHT = LIST_ITEMS_W + 8 + LIST_FARMS_W + 8 + LIST_GOLD_W + 10 + LIST_TAG_W + 8

-- La vista de la pestaña: "list" o "grid" (la de siempre). Se recuerda (ES.db.farmView)
function FarmUI.ListView() return ES.db and ES.db.farmView == "list" or false end

local function CreateListRow(parent)
  local Label = ES.UI.Label
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetHeight(LIST_ROW_H)
  Backdrop(row, 0.13, 0.10, 0.07, 0.96)
  row.actIcons = {}
  for i = 1, LIST_ACTS do
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(LIST_ACT, LIST_ACT)
    icon:SetPoint("LEFT", 5 + (i - 1) * (LIST_ACT + 2), 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.actIcons[i] = icon
  end
  -- Los objetos, a la derecha, y el «+N» detrás
  row.more = Label(row, "", "GameFontDisableSmall")
  row.more:SetPoint("RIGHT", -6, 0)
  row.items = {}
  for i = 1, CARD_ITEMS do
    local b = CreateFrame("Button", nil, row)
    b:SetSize(LIST_ITEM, LIST_ITEM)
    b:SetPoint("RIGHT", row, "RIGHT", -(LIST_ITEMS_W - (i - 1) * (LIST_ITEM + LIST_ITEM_GAP) - LIST_ITEM), 0)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetScript("OnEnter", function(self) ItemTip(self) CardBorder(row, true) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() CardBorder(row, false) end)
    b:SetScript("OnClick", function() if row.onClick then row.onClick(row) end end)
    row.items[i] = b
  end
  row.noItems = Label(row, "", "GameFontDisableSmall")
  row.noItems:SetPoint("LEFT", row, "RIGHT", -LIST_ITEMS_W, 0)
  local right = LIST_ITEMS_W + 8
  row.farms = Label(row, "", "GameFontDisableSmall")
  row.farms:SetPoint("RIGHT", -right, 0)
  row.farms:SetWidth(LIST_FARMS_W)
  row.farms:SetJustifyH("RIGHT")
  right = right + LIST_FARMS_W + 8
  row.gold = Label(row, "", "GameFontHighlight")
  row.gold:SetPoint("RIGHT", -right, 0)
  row.gold:SetWidth(LIST_GOLD_W)
  row.gold:SetJustifyH("RIGHT")
  right = right + LIST_GOLD_W + 10
  row.tag = Label(row, "", "GameFontNormalSmall")
  row.tag:SetPoint("RIGHT", -right, 0)
  row.tag:SetWidth(LIST_TAG_W)
  row.tag:SetJustifyH("RIGHT")
  row.tag:SetWordWrap(false)
  row.name = Label(row, "", "GameFontNormal")
  row.name:SetPoint("LEFT", FarmUI.LIST_NAME_X, 0)
  row.name:SetPoint("RIGHT", -FarmUI.LIST_NAME_RIGHT, 0)
  row.name:SetJustifyH("LEFT")
  row.name:SetWordWrap(false)
  row:SetScript("OnEnter", function(self)
    CardBorder(self, true)
    if self.tooltip then self.tooltip(self) end
  end)
  row:SetScript("OnLeave", function(self)
    CardBorder(self, false)
    GameTooltip:Hide()
  end)
  row:SetScript("OnClick", function(self) if self.onClick then self.onClick(self) end end)
  return row
end

-- Llena una fila con su spot; devuelve los objetos que faltan por cargar (como StyleCard)
local function StyleListRow(row, spot)
  row.spot = spot
  row.tooltip = SpotTooltip(spot)
  local acts = FarmUI.CardActs(spot)
  for i, icon in ipairs(row.actIcons) do
    if acts[i] then icon:SetTexture(ACTIVITY_ICON[acts[i]] or ICON) icon:Show() else icon:Hide() end
  end
  local zone = Farm.ZoneName(spot.mapID, spot.own and spot.own.zone)
  row.name:SetText(spot.groupName and (zone .. GREY .. ES.SEP .. ES:NpcLabel(spot.groupName) .. "|r") or zone)
  -- (farm-card-text-fit) sin «…»: si no cabe, la zona sola (el padre está en el tooltip y en el detalle)
  local room = ES.UI.WideWidth() - FarmUI.LIST_NAME_X - FarmUI.LIST_NAME_RIGHT
  if spot.groupName and FarmUI.TextWidth(row.name) > room then row.name:SetText(zone) end
  -- Una sola etiqueta, como la insignia de la tarjeta; si no, el nivel (solo si no llega a 60)
  local badge = FarmUI.CardBadge(spot)
  row.badge = badge
  local tag = badge == "here" and (GREEN .. L["Estás aquí"] .. "|r")
    or badge == "week" and (GOLD .. L["de la semana"] .. "|r")
    or badge == "wanted" and (WANTED_COLOR .. L["Se busca"] .. "|r")
    or FarmUI.CardLevel(spot.community)
  row.tag:SetText(tag or "")
  row.gold:SetText(PerHourText(spot.perHour))
  local f = spot.community
  if f then
    row.farms:SetText(FarmUI.FarmCount(spot.classCount and { sessions = spot.classCount } or f))
  else
    row.farms:SetText(FarmUI.FarmCount({ sessions = spot.own and spot.own.sessions or 0 }))
  end
  local pending = {}
  for i, b in ipairs(row.items) do
    local it = spot.items[i]
    if it then
      b.itemID, b.perHour, b.value = it.itemID, it.perHour, it.value
      b.match = spot.match and spot.match[it.itemID] or nil
      b.icon:SetTexture(ItemIcon(it.itemID))
      local quality = FarmUI.ItemQuality(it.itemID)
      if quality == nil then pending[#pending + 1] = it.itemID end
      local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
      if b.match then b.border:SetColorTexture(1, 0.82, 0.2, 1)
      elseif qc then b.border:SetColorTexture(qc.r, qc.g, qc.b, 0.9)
      else b.border:SetColorTexture(0.4, 0.4, 0.4, 0.9) end
      b:Show()
    else
      b.itemID, b.match = nil, nil
      b:Hide()
    end
  end
  row.noItems:SetText(#spot.items == 0 and L["Solo monedas recogidas"] or "")
  local rest = #spot.items - CARD_ITEMS
  row.more:SetText(rest > 0 and ("+" .. rest) or "")
  CardBorder(row, false)
  return pending
end

-- Botón pequeño con icono para filtrar por actividad (nil: todas)
local function FilterButton(bar, activity, onClick)
  local b = CreateFrame("Button", nil, bar, "BackdropTemplate")
  b:SetSize(22, 22)
  Backdrop(b, 0.10, 0.08, 0.05, 0.9)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 3, -3)
  b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
  b.icon:SetTexture(activity and ACTIVITY_ICON[activity] or ICON)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.activity = activity
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(activity and FarmUI.ActivityName(activity) or L["Todas las actividades"])
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- Botón de una vista, como una pestaña: borde dorado y letra clara la que se ve
-- (farm-sort-spots: 8 menos cada uno, para el selector del orden. farm-dash-no-overlap, captura de Bruno
-- 12-18: con el filtro de Mazmorra, 9 iconos, «Mis farmeos» se montaba encima del orden; 6 menos cada uno,
-- y los iconos y el nivel más juntos.
-- La fila entera cabe en LIST_WIDTH: FarmUI.DashFits, con su prueba)
local MODE_W = 146
FarmUI.MODE_W = MODE_W
FarmUI.FILTER_GAP, FarmUI.LEVEL_GAP = 2, 8 -- (entre los iconos; entre los iconos y el selector)
FarmUI.VIEW_SIZE, FarmUI.VIEW_GAP = 20, 12 -- (farm-list-view) los botones Lista/Fichas, a la izquierda de los filtros
local function ModeButton(bar, mode)
  local b = CreateFrame("Button", nil, bar, "BackdropTemplate")
  b:SetSize(MODE_W, 22)
  Backdrop(b, 0.10, 0.08, 0.05, 0.9)
  b.text = ES.UI.Label(b, "", "GameFontNormal")
  b.text:SetPoint("CENTER", 0, 0)
  b.mode = mode
  b:SetScript("OnClick", function(self)
    if view.mode == self.mode then return end
    view.mode = self.mode
    ES:RenderFarm()
  end)
  return b
end

-- (farm-filters) Los anchos de los desplegables de la segunda fila y lo que queda para buscar
FarmUI.CLASS_W, FarmUI.LEVEL_W, FarmUI.SORT_W = 142, 122, 104
FarmUI.DROP_GAP, FarmUI.SEARCH_MIN_W = 6, 180
local DROP_H, OPTION_H = 22, 20

-- Un desplegable de la barra, todos iguales (farm-filters): fondo oscuro, borde dorado, el texto
-- de lo elegido y una flecha; clic, el menú debajo con cada opción (la elegida en dorado). Cada
-- opción guarda su valor en `field` (b.bracket, b.sort…). onPick(valor). Devuelve botón y menú
local function Dropdown(bar, w, entries, field, onPick, tipTitle, tipBody)
  local Label = ES.UI.Label
  local btn = CreateFrame("Button", nil, bar, "BackdropTemplate")
  btn:SetSize(w, DROP_H)
  Backdrop(btn, 0.10, 0.08, 0.05, 0.92)
  btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  btn.text = Label(btn, "", "GameFontHighlightSmall")
  btn.text:SetPoint("LEFT", 8, 0)
  btn.text:SetPoint("RIGHT", -18, 0)
  btn.text:SetJustifyH("LEFT")
  if btn.text.SetWordWrap then btn.text:SetWordWrap(false) end
  local caret = btn:CreateTexture(nil, "OVERLAY")
  caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  caret:SetSize(12, 12)
  caret:SetPoint("RIGHT", -4, -2)
  local menu = CreateFrame("Frame", nil, btn, "BackdropTemplate")
  menu:SetSize(w, #entries * OPTION_H + 8)
  menu:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
  menu:SetFrameStrata("TOOLTIP")
  menu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  menu:SetBackdropColor(0.055, 0.05, 0.043, 0.99)
  menu:SetBackdropBorderColor(0.57, 0.43, 0.20, 1)
  menu:Hide()
  menu.options = {}
  for i, e in ipairs(entries) do
    local b = CreateFrame("Button", nil, menu)
    b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * OPTION_H)
    b:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * OPTION_H)
    b:SetHeight(OPTION_H)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.text = Label(b, e.text, "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 8, 0)
    b.label = e.text
    b.value = e.value
    b[field] = e.value
    b:SetScript("OnClick", function(self)
      menu:Hide()
      onPick(self.value)
    end)
    menu.options[#menu.options + 1] = b
  end
  btn.menu = menu
  btn:SetScript("OnClick", function() menu:SetShown(not menu:IsShown()) end)
  btn:SetScript("OnHide", function() menu:Hide() end)
  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(tipTitle)
    GameTooltip:AddLine(self.tipBody or tipBody, 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return btn, menu
end

-- Pone lo elegido en un desplegable: su texto en el botón y esa opción en dorado
local function SetDropdown(btn, value)
  local text
  for _, b in ipairs(btn.menu.options) do
    local on = b.value == value
    if on then text = b.label end
    b.text:SetText(on and (GOLD .. b.label .. "|r") or b.label)
  end
  btn.text:SetText(text or "")
end
FarmUI.SetDropdown = SetDropdown

-- «[icono] Sacerdote»: una clase en el desplegable, con su icono y su color
function FarmUI.ClassLabel(class)
  return FarmUI.ClassIconText(class, 14) .. " " .. FarmUI.ClassColor(class) .. FarmUI.ClassName(class) .. "|r"
end

-- La caja de buscar objeto (farm-filters): fondo oscuro con borde dorado como los desplegables, la
-- lupa a la izquierda, «Buscar objeto o zona…» en gris mientras está vacía y una ✕ para vaciarla. Cada
-- letra vuelve a pintar las tarjetas
function FarmUI.SearchBox(bar)
  local Label = ES.UI.Label
  local box = CreateFrame("EditBox", nil, bar, "BackdropTemplate")
  box:SetHeight(DROP_H)
  Backdrop(box, 0.06, 0.05, 0.04, 0.95)
  box:SetAutoFocus(false)
  box:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
  box:SetTextInsets(24, 22, 0, 0)
  box:SetMaxLetters(40)
  box.glass = box:CreateTexture(nil, "OVERLAY")
  box.glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
  box.glass:SetSize(14, 14)
  box.glass:SetPoint("LEFT", 7, -1)
  box.glass:SetVertexColor(0.85, 0.72, 0.45, 1)
  box.hint = Label(box, L["Buscar objeto o zona…"], "GameFontDisableSmall")
  box.hint:SetPoint("LEFT", 24, 0)
  box.clear = CreateFrame("Button", nil, box)
  box.clear:SetSize(16, 16)
  box.clear:SetPoint("RIGHT", -4, 0)
  box.clear.text = Label(box.clear, "|cffb0a080×|r", "GameFontNormal")
  box.clear.text:SetPoint("CENTER", 0, 1)
  box.clear:SetScript("OnClick", function()
    box:SetText("")
    box:ClearFocus()
  end)
  box.clear:Hide()
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEditFocusGained", function(self) self:SetBackdropBorderColor(1, 0.82, 0.25, 1) end)
  box:SetScript("OnEditFocusLost", function(self) self:SetBackdropBorderColor(0.52, 0.38, 0.17, 1) end)
  box:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(text ~= "")
    if (view.search or "") == text then return end
    view.search = text ~= "" and text or nil
    ES:RenderFarm()
  end)
  box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Buscar objeto o zona"])
    GameTooltip:AddLine(L["Escribe parte del nombre de un objeto o de una zona."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  box:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return box
end

-- La clase del filtro (farm-filters): la elegida. nil = todas
-- (Bruno 12-19: «el filtro de las clases no funciona»: con la app de antes ningún farmeo trae clase y
-- elegir una escondía todos los spots) Sin clases en el archivo, el filtro no quita nada
-- (farm-class-all, Bruno 12-20: «podríamos poner por defecto todas las clases») Sin elegir, todas: ya no
-- empieza en la de tu personaje. Como la web
function FarmUI.Class()
  if view.class == "all" or not FarmData.HasClasses() then return nil end
  return view.class
end

-- La barra de arriba de las tarjetas: las dos vistas y el filtro por actividad
local function CreateDash(page)
  local Label = ES.UI.Label
  local dash = CreateFrame("Frame", nil, page.content)
  dash:SetPoint("TOPLEFT", 0, 0)
  dash:SetSize(ES.UI.LIST_WIDTH, BAR_H)
  dash.spots = ModeButton(dash, "spots")
  dash.spots:SetPoint("TOPLEFT", 0, 0)
  dash.mine = ModeButton(dash, "mine")
  dash.mine:SetPoint("LEFT", dash.spots, "RIGHT", 4, 0)
  dash.filters = {}
  local acts = { false }
  for _, a in ipairs(Farm.ACTIVITIES) do acts[#acts + 1] = a end
  -- (farm-dungeon-icon, Bruno 12-20: «podríamos ponerla como icono de filtro») «Mazmorra» vuelve a
  -- la fila, a la derecha: no es una actividad, es el sitio (view.place; ya sin desplegable «Sitio»).
  -- Clic: solo mazmorras; otro clic: todos los sitios
  acts[#acts + 1] = FarmUI.DUNGEON
  for i = #acts, 1, -1 do
    local b = FilterButton(dash, acts[i] or nil, function(self)
      if self.place then
        view.place = view.place ~= self.place and self.place or nil
      else
        view.activity = self.activity
      end
      ES:RenderFarm()
    end)
    if acts[i] == FarmUI.DUNGEON then b.activity, b.place = nil, FarmUI.DUNGEON end
    local right = dash.filters[#dash.filters]
    if right then b:SetPoint("RIGHT", right, "LEFT", -FarmUI.FILTER_GAP, 0) else b:SetPoint("TOPRIGHT", dash, "TOPRIGHT", 0, 0) end
    dash.filters[#dash.filters + 1] = b
  end
  -- (farm-list-view) Lista o fichas, con los iconos de Inversiones, a la izquierda de los filtros
  dash.views = {}
  for i, v in ipairs({
    { key = "grid", icon = "ViewGrid", title = L["Fichas"], text = L["Tarjetas con el mapa de la zona."] },
    { key = "list", icon = "ViewList", title = L["Lista"], text = L["Una fila por spot: muchos de un vistazo, con menos scroll."] },
  }) do
    local b = CreateFrame("Button", nil, dash)
    b:SetSize(FarmUI.VIEW_SIZE, FarmUI.VIEW_SIZE)
    if i == 1 then
      b:SetPoint("RIGHT", dash.filters[#dash.filters], "LEFT", -FarmUI.VIEW_GAP, 0)
    else
      b:SetPoint("RIGHT", dash.views[1], "LEFT", -6, 0)
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\AddOns\\CraftersJournal\\Media\\Invest\\" .. v.icon)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", -3, 3)
    hl:SetPoint("BOTTOMRIGHT", 3, -3)
    hl:SetColorTexture(1, 0.82, 0.25, 0.15)
    b.view = v.key
    b:SetScript("OnClick", function(self)
      ES.db.farmView = self.view == "list" and "list" or nil
      ES:RenderFarm()
    end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(v.title)
      GameTooltip:AddLine(v.text, 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    dash.views[i], dash.views[v.key] = b, b
  end
  dash.rows = {}
  -- (farm-filters, Bruno 12-19: «más filtros» y «mira que la UI quede bonita») La segunda fila: a la
  -- izquierda, buscar un objeto; a la derecha, los desplegables, todos iguales: Clase, Nivel y
  -- Orden (RenderDash los coloca: en Mis farmeos no hay ni Clase ni Nivel)
  dash.search = FarmUI.SearchBox(dash)
  -- La clase (farm-filters): «Todas las clases» y las 9, con su icono y su nombre en tu idioma
  local classes = { { value = false, text = L["Todas las clases"] } }
  for _, c in ipairs(FarmData.CLASSES) do classes[#classes + 1] = { value = c, text = FarmUI.ClassLabel(c) } end
  dash.class, dash.classMenu = Dropdown(dash, FarmUI.CLASS_W, classes, "class", function(v)
    view.class = v or "all"
    ES:RenderFarm()
  end, L["Clase"], L["Los spots que ha farmeado esa clase."])
  -- (farm-no-place-dropdown, Bruno 12-20: «si ya hemos puesto el icono de las dungeons en filtros podemos
  -- quitar esto») Sin desplegable «Sitio»: las mazmorras, con su icono en la fila de filtros
  -- El tramo de nivel (farm-level-range): «Niveles 51-60 ▾» que empieza en el de tu nivel
  -- (UnitLevel); con «Todos los niveles» y los 6 tramos. Solo en Spots de farmeo
  local brackets = {}
  for i = 0, #FarmData.BRACKETS do brackets[#brackets + 1] = { value = i, text = FarmUI.BracketName(i) } end
  dash.level, dash.levelMenu = Dropdown(dash, FarmUI.LEVEL_W, brackets, "bracket", function(v)
    view.bracket = v
    ES:RenderFarm()
  end, L["Nivel del spot"], L["El de quienes lo farmean. Empieza en el tuyo."])
  -- El orden (farm-sort-spots, Bruno 12-17): «Más oro» o «Recientes». En las dos vistas
  local sorts = {}
  for _, key in ipairs(FarmUI.SORTS) do sorts[#sorts + 1] = { value = key, text = FarmUI.SortName(key) } end
  dash.sort, dash.sortMenu = Dropdown(dash, FarmUI.SORT_W, sorts, "sort", function(v)
    FarmUI.SetSort(v)
  end, L["Orden"], L["Primero el que más oro da por hora, o el farmeo más reciente."])
  dash.cards = {}
  dash.empty = CreateFrame("Frame", nil, dash, "BackdropTemplate")
  Backdrop(dash.empty, 0.13, 0.10, 0.07, 0.9)
  dash.empty:SetPoint("TOPLEFT", 0, -(BAR_H + 8))
  dash.empty:SetSize(ES.UI.LIST_WIDTH, 64)
  dash.empty.icon = dash.empty:CreateTexture(nil, "ARTWORK")
  dash.empty.icon:SetSize(36, 36)
  dash.empty.icon:SetPoint("LEFT", 14, 0)
  dash.empty.icon:SetTexture(ICON)
  dash.empty.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  dash.empty.text = Label(dash.empty, "", "GameFontHighlight")
  dash.empty.text:SetPoint("LEFT", dash.empty.icon, "RIGHT", 12, 0)
  dash.empty.text:SetPoint("RIGHT", -14, 0)
  dash.empty.text:SetJustifyH("LEFT")
  page.dash = dash
  return dash
end

-- (farm-scroll-stalls, Bruno 12-23: «haciendo scroll hacia abajo se va parando el juego») Las tarjetas o
-- filas, solo las que caben a la vista (más una fila), como la lista de Patrones: antes existían todas y
-- el juego las recolocaba enteras (cientos de texturas cada una) con cada golpe de rueda. Cada spot va
-- siempre en el mismo hueco (su número módulo los huecos): al bajar una fila solo se rellena la que
-- entra. force: rellenarlas todas (los datos han cambiado). Devuelve los objetos que faltan por cargar
local function PlaceSpots(page, force)
  local dash, scroll = page.dash, page.listScroll
  local w = dash.window
  local pool, other = dash.cards, dash.rows
  if w.asList then pool, other = other, pool end
  local offset = math.max(0, (tonumber(scroll:GetVerticalScroll()) or 0) - (BAR_H + 8))
  local size = (math.ceil((tonumber(scroll:GetHeight()) or 0) / w.step) + 1) * w.cols
  if size ~= dash.windowSize then dash.windowSize, force = size, true end
  local first = math.floor(offset / w.step) * w.cols + 1
  local pending = {}
  local function Clear(f)
    f.spot, f.tooltip, f.onClick, f.index = nil, nil, nil, nil
    f:Hide()
  end
  for i = first, first + size - 1 do
    local k = (i - 1) % size + 1
    local f, spot = pool[k], w.spots[i]
    if not spot then
      if f and f.index then Clear(f) end
    elseif force or not f or f.index ~= i then
      if not f then
        f = w.asList and CreateListRow(dash) or CreateCard(dash)
        pool[k] = f
      end
      f.index = i
      f:ClearAllPoints()
      local r = math.floor((i - 1) / w.cols)
      f:SetPoint("TOPLEFT", w.left + (i - 1) % w.cols * (CARD_W + w.gapX), -(BAR_H + 8 + r * w.step))
      if w.asList then f:SetWidth(w.width) else f:SetHeight(w.cardH) end
      -- (clic: su vista de detalle)
      f.onClick = function(self) FarmUI.OpenDetail(self.spot.key) end
      for _, id in ipairs((w.asList and StyleListRow or StyleCard)(f, spot)) do pending[#pending + 1] = id end
      f:Show()
    end
  end
  for k = size + 1, #pool do if pool[k].index then Clear(pool[k]) end end
  for _, f in ipairs(other) do if f.index then Clear(f) end end
  return pending
end

-- Al desplazarse (o cambiar el alto de la ventana): las filas que entran a la vista. Los objetos suyos que
-- faltan por cargar se suman a los que espera la página
function FarmUI.OnScroll(page)
  local dash = page.dash
  if not (dash and dash.window and dash:IsVisible()) then return end
  for _, id in ipairs(PlaceSpots(page)) do
    page.pendingItemIDs = page.pendingItemIDs or {}
    page.pendingItemIDs[id], page.pendingItems = true, true
  end
end

-- Pinta las tarjetas de la vista y devuelve su alto y los objetos que faltan por cargar.
-- counts: cuántas tarjetas tiene cada vista (con el filtro), para sus botones
local function RenderDash(page, spots, counts)
  local dash = page.dash or CreateDash(page)
  local width = ES.UI.WideWidth() -- (la ventana se ensancha: más tarjetas por fila)
  dash:SetWidth(width)
  dash.empty:SetWidth(width)
  local mine = view.mode == "mine"
  dash.spots.text:SetText(string.format(L["Spots de farmeo (%d)"], counts.spots))
  dash.mine.text:SetText(string.format(L["Mis farmeos (%d)"], counts.mine))
  for _, b in ipairs({ dash.spots, dash.mine }) do
    local on = b.mode == view.mode
    b:SetBackdropBorderColor(on and 1 or 0.52, on and 0.82 or 0.38, on and 0.25 or 0.17, 1)
    if on then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(0.6, 0.6, 0.6) end
  end
  -- (farm-filters) La segunda fila: de derecha a izquierda Orden, Nivel y Clase (en Mis
  -- farmeos, sin Nivel ni Clase), y buscar ocupa lo que queda a la izquierda
  SetDropdown(dash.class, FarmUI.Class() or false)
  -- Sin clases en los farmeos (la app de antes no las manda), la clase está apagada y lo dice
  local hasClasses = FarmData.HasClasses()
  dash.class:SetEnabled(hasClasses)
  if hasClasses then dash.class.text:SetTextColor(1, 1, 1) else dash.class.text:SetTextColor(0.5, 0.5, 0.5) end
  dash.class.tipBody = not hasClasses and L["Los farmeos de la comunidad aún no dicen su clase: llegará con la próxima versión de la app."] or nil
  if not hasClasses then dash.classMenu:Hide() end
  SetDropdown(dash.level, FarmUI.Bracket())
  SetDropdown(dash.sort, view.sort or false)
  local row = mine and { dash.sort } or { dash.sort, dash.level, dash.class }
  for _, d in ipairs({ dash.class, dash.level, dash.sort }) do d:Hide() d:ClearAllPoints() end
  local right
  for _, d in ipairs(row) do
    if right then d:SetPoint("RIGHT", right, "LEFT", -FarmUI.DROP_GAP, 0)
    else d:SetPoint("TOPRIGHT", dash, "TOPRIGHT", 0, -ROW2_Y) end
    d:Show()
    right = d
  end
  dash.search:ClearAllPoints()
  dash.search:SetPoint("TOPLEFT", dash, "TOPLEFT", 0, -ROW2_Y)
  dash.search:SetPoint("RIGHT", right, "LEFT", -10, 0)
  if (dash.search:GetText() or "") ~= (view.search or "") then dash.search:SetText(view.search or "") end
  for _, b in ipairs(dash.filters) do
    local on
    if b.place then on = view.place == b.place else on = b.activity == view.activity end
    b:SetBackdropBorderColor(on and 1 or 0.52, on and 0.82 or 0.38, on and 0.25 or 0.17, 1)
    b.icon:SetDesaturated(not on)
  end
  -- (farm-list-view) Lista o fichas: el botón de la elegida, en dorado
  local asList = FarmUI.ListView()
  dash.views.list.icon:SetVertexColor(asList and 1 or 0.55, asList and 0.82 or 0.55, asList and 0.25 or 0.55)
  dash.views.grid.icon:SetVertexColor(asList and 0.55 or 1, asList and 0.55 or 0.82, asList and 0.55 or 0.25)
  local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_W + CARD_GAP)))
  -- (lo que sobra, entre las tarjetas; si es mucho, a los dos lados y no un hueco entre ellas)
  local gapX = cols > 1 and math.min(CARD_GAP * 2, (width - cols * CARD_W) / (cols - 1)) or 0
  local left = math.floor((width - cols * CARD_W - (cols - 1) * gapX) / 2)
  local cardH = FarmUI.CardHeight(spots)
  dash.window = { spots = spots, asList = asList, cols = asList and 1 or cols, gapX = gapX, left = asList and 0 or left, width = width, cardH = cardH,
    step = asList and (LIST_ROW_H + LIST_ROW_GAP) or (cardH + CARD_GAP) }
  dash.shownRows = asList and #spots or 0 -- (las filas de la lista, se vean o no)
  local height
  if #spots == 0 then
    local text
    -- (los quita tu nivel: sin él sí habría)
    local range = FarmUI.LevelRange()
    local class = not mine and FarmUI.Class() or nil
    local search = FarmData.SearchText(view.search)
    if search then
      -- (farm-filters) lo quita la búsqueda
      text = string.format(L["Ningún spot con «%s» con estos filtros."], view.search)
    elseif class and #FarmData.Spots({ source = "community", activity = view.activity, range = range, place = view.place }) > 0 then
      -- (farm-filters) los quita la clase: sin ella sí habría
      text = string.format(L["Ningún spot de %s con estos filtros. Prueba con «Todas las clases»."], FarmUI.ClassName(class))
    elseif view.place == "dungeon" and #FarmData.Spots({ source = mine and "own" or "community", place = "dungeon" }) == 0 then
      text = L["Ningún spot de mazmorra todavía."]
    elseif range and not mine and #FarmData.Spots({ source = "community", activity = view.activity, class = class, place = view.place }) > 0 then
      text = string.format(L["Ningún spot de niveles %d-%d con estos filtros."], range[1], range[2])
    elseif view.activity then
      text = L["Ningún spot de esta actividad todavía."]
    elseif mine then
      text = L["Aún no has guardado ningún farmeo. Graba una sesión en el panel: cada zona que farmees sale aquí como una tarjeta, con lo que rinde y lo que cae."]
    else
      text = L["Aún no hay spots de farmeo publicados. Los tuyos están en Mis farmeos."]
    end
    dash.empty.text:SetText(text)
    dash.empty:Show()
    height = BAR_H + 8 + 64
  else
    dash.empty:Hide()
    if asList then
      height = BAR_H + 8 + #spots * (LIST_ROW_H + LIST_ROW_GAP) - LIST_ROW_GAP
    else
      local rows = math.ceil(#spots / cols)
      height = BAR_H + 8 + rows * cardH + (rows - 1) * CARD_GAP
    end
  end
  dash:SetHeight(height)
  dash.window.height = height
  -- (con el filtro quedan menos: no se queda la vista más abajo de la última fila)
  local scroll = page.listScroll
  local last = math.max(0, height - (tonumber(scroll:GetHeight()) or 0))
  if (tonumber(scroll:GetVerticalScroll()) or 0) > last then scroll:SetVerticalScroll(last) end
  return height, PlaceSpots(page, true)
end

-- Lo de una sesión que cae en un spot: el tiempo y el valor de sus tramos en esa zona con las
-- actividades del spot (one-spot-per-dungeon, Farm.SpotActivity: en una mazmorra, todas; desollar va con
-- matar), o nil si no farmeó allí. El tiempo de un tramo, una vez
local function SessionPart(s, mapID, activity)
  local time, money, items, found = 0, 0, {}, false
  for _, seg in ipairs(s.segs or {}) do
    local here = false
    for act, a in pairs(seg.mapID == mapID and type(seg.acts) == "table" and seg.acts or {}) do
      if type(a) == "table" and Farm.SpotActivity(mapID, act) == activity then
        here = true
        money = money + (a.money or 0)
        for itemID, n in pairs(a.items or {}) do items[itemID] = (items[itemID] or 0) + n end
      end
    end
    if here then found, time = true, time + (seg.time or 0) end
  end
  if not found then return nil end
  return time, Farm.Value(items, money)
end

-- Tus sesiones guardadas de un spot (para ES.UI.RenderLines, en su vista de detalle), de
-- la más nueva a la más vieja: fecha, tiempo y oro por hora allí y lo que sacaste allí.
-- Clic derecho: borrarla
function FarmUI.SessionLines(spot)
  local name = Farm.ZoneName(spot.mapID, spot.own and spot.own.zone) .. ES.SEP .. FarmUI.ActivityName(spot.activity)
  local lines = { { section = string.format(L["Sesiones en %s"], name) } }
  local farm = Farm.DB()
  local sessions = farm and farm.sessions or {}
  local shown = 0
  for i = #sessions, 1, -1 do
    local s = sessions[i]
    local time, value = SessionPart(s, spot.mapID, spot.activity)
    if time and shown < MAX_SESSIONS_SHOWN then
      shown = shown + 1
      local id = s.id
      lines[#lines + 1] = { icon = ACTIVITY_ICON[spot.activity] or ICON,
        title = date and date("%d/%m/%Y %H:%M", s.started) or "",
        sub = Span(time) .. ES.SEP .. PerHourText(Farm.PerHour(value, time)),
        value = ES.Money(math.floor(value + 0.5)), tooltip = SessionTooltip(s), session = s,
        onRightClick = function() Farm.Delete(id) end }
    end
  end
  if shown == 0 then
    -- (las más viejas pasan a los totales: cuentan en la tarjeta, pero ya no una a una)
    lines[#lines + 1] = { icon = ICON, title = GREY .. L["Sus sesiones son antiguas: ya solo cuentan en el total."] .. "|r",
      sub = "", value = "", note = true }
  end
  return lines
end

---------------------------------------------------------------------------
-- Vista de detalle de un spot (clic en una tarjeta de cualquiera de las dos vistas).
-- Ocupa el sitio de las tarjetas; se vuelve con Volver, con Esc o pulsando la pestaña:
--   [Volver]  Tanaris · Minería   Estás aquí · de la semana
--   ┌────────────────────────────┐   Oro por hora ........ 12g/h
--   │ el mapa de la zona (sin    │   Tu oro por hora ................. 10g/h
--   │ niebla), un pin en cada    │   Botín por hora / Dinero suelto...
--   │ sitio exacto donde         │   ┌ Lo que cae ─────────────────┐
--   │ salen sus bichos o nodos   │   │ objeto · /h · % · valor/h   │ (farm-detail-fill: junto al
--   │ (un color por bicho) y tu  │   │ (raya: parte del valor)     │  mapa, hasta su alto; «+N más»)
--   │ punto si estás en la zona  │   └─────────────────────────────┘
--   └────────────────────────────┘   [Dónde salen, si cabe aquí]
--   Visor de farmeos (con muestras)
--   Dónde salen (si no cupo a la derecha): bicho o nodo · niveles · lo que suelta de aquí
--   Sesiones en Tanaris · Minería (las tuyas, en un spot de la comunidad; clic derecho: borrarla).
--   Desde «Mis farmeos», solo lo tuyo: tus sesiones van en el visor, con «Borrar» (farm-mine-like-spots)
---------------------------------------------------------------------------
local MAP_W, MAP_H = 470, 313
local DETAIL_ROW = 22
local PANEL_BAND = 20     -- la franja del título de los paneles de «Lo que cae» y las criaturas
local PANEL_HEAD = 16     -- la fila de cabecera de «Lo que cae»
local PANEL_ROW = 20      -- las filas de los paneles
local MIN_LOOT_ROWS = 4   -- filas de «Lo que cae» aunque no quepan al lado del mapa
local TILE_H = 46         -- las casillas de la media y el mejor farmeo (farm-detail-runs)
local TILE_NOTE = 13      -- de más por cada línea gris del mejor farmeo: fecha y «hoy X/h» (farm-best-run-medal)
local TILE_LINE = 12      -- de más, si una etiqueta va en dos líneas (para que no se corte)
local HERO_H = 66         -- la casilla grande de la media, con «Lo normal» debajo (elevate-farm-ui)
local SMALL_TILE_H = 40   -- las casillas pequeñas: mejor farmeo, dinero suelto, raros (elevate-farm-ui)
local RUN_BAR_H = 22      -- la barra «Todos · ‹ Farmeo i de N ›» encima de la tabla (elevate-farm-ui)
local SHARE_W = 110         -- la barra de «Parte del valor» de «Lo que cae»
local LOOT_MAX_ROWS = 10  -- filas de «Lo que cae» a todo el ancho; las demás, en «+N más»
local MAX_PINS = 2000     -- pines en el mapa, como mucho (un sitio exacto cada uno)
local PIN, PIN_EDGE = 7, 9 -- lado del pin y de su borde oscuro, en píxeles
local PIN_HOVER = 6       -- a cuántos píxeles del ratón un pin enseña su tooltip
local PIN_DIM = 0.2       -- alfa de los pines de los demás al resaltar un bicho de la lista
local MOB_ITEMS = 8       -- iconos de lo que suelta cada bicho en su fila
local MAX_PATHS = 5       -- recorridos de tus sesiones en el mapa, como mucho
local MAX_LINES = 1500    -- trozos de línea de los recorridos, como mucho
local MEDIA = "Interface\\AddOns\\CraftersJournal\\Media\\"
local DOT = MEDIA .. "Assistant\\Dot"
-- Un color por bicho o nodo (sus pines y su marca en la lista)
local MOB_COLORS = {
  { 1, 0.35, 0.3 }, { 0.35, 0.75, 1 }, { 1, 0.85, 0.25 }, { 0.55, 1, 0.45 },
  { 0.95, 0.5, 1 }, { 1, 0.6, 0.2 }, { 0.4, 1, 0.9 }, { 0.85, 0.85, 0.85 },
}
FarmUI.MOB_COLORS = MOB_COLORS

-- Tus sesiones de un spot: { { session, time, value } }, de la más nueva a la más vieja
local function SpotSessions(mapID, activity)
  local out = {}
  local farm = Farm.DB()
  local sessions = farm and farm.sessions or {}
  for i = #sessions, 1, -1 do
    local time, value = SessionPart(sessions[i], mapID, activity)
    if time then out[#out + 1] = { session = sessions[i], time = time, value = value } end
  end
  return out
end

-- El spot de una clave solo con lo tuyo (el detalle abierto desde «Mis farmeos»,
-- farm-mine-like-spots: tus runs, no las de la comunidad), o nil
function FarmUI.OwnSpot(key)
  for _, s in ipairs(FarmData.Spots({ source = "own" })) do
    if s.key == key then return s end
  end
  return nil
end

-- Lo que enseña la vista de detalle de un spot (su clave "mapID:actividad" o el spot de
-- FarmData.Spots; con mode "mine", solo lo tuyo), o nil si ya no está:
--   { key, mapID, activity, zone, here, weekly, source ("community" | "own" | "both"),
--     figures = { perHour, ownPerHour, lootPerHour, moneyPerHour, rarePerHour,
--       ownSessions, ownTime, minLevel, maxLevel, lootsPerHour, ownKills },
--     items = { { itemID, perHour, value, share (0-1), dropPct (0-100 o nil), rare } }
--       (por valor; los raros, fuera de lootPerHour y al final),
--     mobs = FarmData.SpotMobs (con color; las criaturas, solo las que despojaste aquí),
--     spawnKind ("npc" | "obj" | nil), mapNote / listNote (por qué no hay anillos o filas),
--     sessions = { { session, time, value } },
--     paths = { { points = { x1, y1, ... }, recent } } (tu recorrido, Farm.Path),
--     note (la nota del admin del spot, o nil; farm-spot-note) }
-- El % por despojo es aproximado: unidades por despojo × 100 (hasta 100), de sesiones de
-- verdad: `lootsPerHour` del archivo (comunidad) o los despojos que apuntan tus sesiones
function FarmUI.Detail(spotOrKey, mode)
  local spot = type(spotOrKey) == "table" and spotOrKey
    or (mode == "mine" and FarmUI.OwnSpot(spotOrKey) or FarmData.Spot(spotOrKey))
  if not spot then return nil end
  local f, row = spot.community, spot.own
  local own = Farm.SpotLoots(spot.mapID, spot.activity)
  local d = { spot = spot, key = spot.key, mapID = spot.mapID, activity = spot.activity,
    zone = Farm.ZoneName(spot.mapID, row and row.zone) .. (spot.groupName and (ES.SEP .. ES:NpcLabel(spot.groupName)) or ""),
    here = spot.here, weekly = spot.weekly,
    source = (f and row) and "both" or (f and "community" or "own"), note = spot.note }
  -- Lo de la comunidad: popular (true) o aún no (false; nuevo o probado, farm-confidence-levels); lo tuyo solo, nil
  if f then d.popular = FarmData.Popular(f) end
  local moneyPerHour = (f and f.moneyPerHour) or (row and row.money * 3600 / math.max(row.time, 1)) or 0
  local communityRate = {}
  for _, it in ipairs(f and f.items or {}) do communityRate[it.itemID] = it.perHour end
  local lootValue, rareValue = 0, 0
  for _, it in ipairs(spot.items) do
    if it.rare then rareValue = rareValue + it.value else lootValue = lootValue + it.value end
  end
  local total = lootValue + rareValue + moneyPerHour
  d.items = {}
  for _, it in ipairs(spot.items) do
    local pct
    if f and f.lootsPerHour and communityRate[it.itemID] then pct = FarmData.DropPct(communityRate[it.itemID], f.lootsPerHour) end
    if not pct and own.loots > 0 then pct = FarmData.DropPct(own.items[it.itemID], own.loots) end
    d.items[#d.items + 1] = { itemID = it.itemID, perHour = it.perHour, value = it.value,
      share = total > 0 and it.value / total or 0, dropPct = pct, rare = it.rare }
  end
  local ids = {}
  for i, it in ipairs(d.items) do ids[i] = it.itemID end
  d.spawnKind = FarmData.SpawnKind(spot.activity)
  -- Criaturas: las que despojaste aquí; si no hay, las que dice la comunidad (despojos/h)
  local killed = d.spawnKind == "npc" and row and Farm.SpotKills(spot.mapID, spot.activity) or nil
  local communityMobs = d.spawnKind == "npc" and not killed and f and f.mobs or nil
  d.mobs = FarmData.SpotMobs(spot.mapID, spot.activity, ids, killed or communityMobs)
  if communityMobs then
    for _, m in ipairs(d.mobs) do m.perHour, m.kills = m.kills, nil end
  end
  local pins = 0
  for _, m in ipairs(d.mobs) do pins = pins + #m.points / 2 end
  local openWater = d.spawnKind == "pool" and #d.mobs > 0
  for _, m in ipairs(d.mobs) do if #m.items > 0 then openWater = false end end
  if not d.spawnKind then
    d.listNote = L["Los cofres no tienen sitios fijos en el mapa."]
    d.mapNote = d.listNote
  elseif d.spawnKind == "pool" and #d.mobs == 0 then
    d.listNote = L["Sin datos de bancos de pesca en esta zona."]
    d.mapNote = d.listNote
  elseif openWater then
    -- (pesca en aguas abiertas: ningún banco da lo que cae; los pines dicen dónde hay agua)
    d.listNote = L["Ningún banco con sitio conocido da lo que cae aquí: el mapa marca la zona de pesca."]
    d.mapNote = d.listNote
  elseif d.spawnKind == "npc" and not killed and not communityMobs and not row then
    d.listNote = L["Este farmeo aún no dice qué bichos se matan aquí."]
    d.mapNote = d.listNote
  elseif d.spawnKind == "npc" and not killed and not communityMobs then
    d.listNote = L["Graba una sesión nueva para ver aquí los bichos que matas."]
    d.mapNote = d.listNote
  elseif #d.mobs == 0 then
    d.listNote = L["Sin datos de dónde sale lo que cae aquí."]
    d.mapNote = d.listNote
  elseif pins == 0 then
    d.mapNote = L["Sin datos de dónde salen los bichos que matas aquí."]
  end
  -- (farm-dungeons) Una mazmorra: el mapa es el de la zona de la entrada, con la puerta; dentro
  -- el juego no da tu posición ni qué bichos matas (GUID secretos)
  if spot.mapID < 0 then
    d.dungeon = true
    d.mobs = {}
    local dg = Farm.Dungeon(spot.mapID)
    d.door = dg and { x = dg.x, y = dg.y } or nil
    d.listNote = L["Dentro de una mazmorra el juego no dice qué bichos matas."]
    d.mapNote = L["Dentro de una mazmorra el juego no da tu posición: el mapa marca su entrada."]
  end
  local lo, hi
  for i, m in ipairs(d.mobs) do
    m.color = MOB_COLORS[(i - 1) % #MOB_COLORS + 1]
    if m.minLevel > 0 then lo = math.min(lo or m.minLevel, m.minLevel) end
    if m.maxLevel > 0 then hi = math.max(hi or m.maxLevel, m.maxLevel) end
  end
  local ownLootsPerHour = own.time >= Farm.MIN_RATE_TIME and own.loots * 3600 / own.time or nil
  d.figures = {
    -- (lo tuyo solo: tu media, en la casilla como la de la comunidad; farm-mine-like-spots)
    perHour = f and spot.perHour or (row and row.perHour) or nil, ownPerHour = row and row.perHour or nil,
    -- (los raros suman, como en la web: Bruno 12-19) rarePerHour dice cuánto de ello son raros
    lootPerHour = lootValue + rareValue, moneyPerHour = moneyPerHour, rarePerHour = rareValue > 0 and rareValue or nil,
    ownSessions = row and row.sessions or nil, ownTime = row and row.time or nil,
    minLevel = (f and f.minLevel) or lo, maxLevel = (f and f.maxLevel) or hi,
    lootsPerHour = (f and f.lootsPerHour) or ownLootsPerHour,
    -- (farm-kill-counts) los bichos que mataste aquí, en total
    ownKills = (spot.activity == "mobs" and own.kills > 0) and own.kills or nil,
    -- (farm-dungeons) runs por hora, lo que da un run y cuánto dura (con el tiempo fuera)
    runsPerHour = (f and f.runsPerHour) or (row and row.runsPerHour) or nil,
    runSeconds = (f and f.runSeconds) or (row and row.runSeconds) or nil,
  }
  local fg = d.figures
  if fg.runsPerHour and fg.perHour then fg.runValue = fg.perHour / fg.runsPerHour end
  d.sessions = row and SpotSessions(spot.mapID, spot.activity) or {}
  -- Tu recorrido en la zona: el de tus últimas sesiones allí (Farm.Path), la más nueva primero
  d.paths = {}
  for _, s in ipairs(d.sessions) do
    if #d.paths >= MAX_PATHS then break end
    local p = Farm.Path(s.session.id, spot.mapID)
    if p and #p >= 4 then d.paths[#d.paths + 1] = { points = p, recent = #d.paths == 0 } end
  end
  return d
end

-- Dónde cae un punto del mapa (x, y de 0 a 1) en el mapa pintado en w × h como
-- FarmUI.MapTiles (a lo ancho, recortado arriba y abajo): píxeles desde arriba a la
-- izquierda y la escala (píxeles por unidad de x). Sin el mapa del juego, estirado
function FarmUI.MapPoint(mapID, w, h, x, y)
  mapID = FarmUI.ArtMap(mapID)
  local C = C_Map
  local layers = C and C.GetMapArtLayers and type(mapID) == "number" and C.GetMapArtLayers(mapID)
  local layer = type(layers) == "table" and layers[1]
  local LW, LH = type(layer) == "table" and layer.layerWidth, type(layer) == "table" and layer.layerHeight
  if not (LW and LH and LW > 0 and LH > 0) then return x * w, y * h, w end
  local scale = w / LW
  local visH = math.min(LH, h / scale)
  local y0 = (LH - visH) / 2
  return x * w, (y * LH - y0) * scale, w
end

-- La barra de desplazamiento de la página Farmeo (ES.UI.ListPage), o nil
local function ListScroll()
  local page = ES.farmPage
  return page and page.listScroll or nil
end
FarmUI.ListScroll = ListScroll

function FarmUI.OpenDetail(key)
  -- (otro spot: su visor empieza por oro por hora y en el primer farmeo, el mejor)
  -- (elevate-farm-ui: y en «Todos», lo que cae de media)
  if key ~= view.detail then view.sampleOrder, view.runIndex = "gold", 1 end
  -- (Bruno 12-18: el detalle se abre siempre arriba del todo, no por donde ibas en las
  -- tarjetas ni en el detalle anterior; al volver, las tarjetas siguen donde estaban)
  local scroll = ListScroll()
  if scroll and not view.detail then view.dashScroll = tonumber(scroll:GetVerticalScroll()) or 0 end
  view.detail = key
  ES:RenderFarm()
  if scroll then scroll:SetVerticalScroll(0) end
end

-- El visor de farmeos del detalle (farm-detail-runs): ordenar ("gold" | "date", vuelve al
-- primero) y pasar al farmeo i (sin salirse: las flechas se apagan en los extremos)
function FarmUI.SampleOrder(order)
  view.sampleOrder, view.runIndex = order == "date" and "date" or "gold", 1
  ES:RenderFarm()
end

function FarmUI.RunIndex(i)
  view.runIndex = math.max(1, math.floor(tonumber(i) or 1))
  ES:RenderFarm()
end

-- Los farmeos de un spot para el visor (de la comunidad o, lo tuyo solo, tus sesiones), con el orden y el que toca
-- (FarmData.Runs + `index` y `run`), o nil si el archivo no trae muestras
function FarmUI.Samples(spot)
  local f = spot and spot.community
  -- Lo tuyo solo (Mis farmeos): tus sesiones en el spot, como muestras (farm-mine-like-spots)
  if not f and spot and spot.own then f = Farm.SpotRuns(spot.mapID, spot.activity) end
  if not (f and f.samples and #f.samples > 0) then return nil end
  local s = FarmData.Runs(f, view.sampleOrder)
  s.index = math.min(math.max(1, view.runIndex or 1), #s.rows)
  view.runIndex = s.index
  s.run = s.rows[s.index]
  return s
end

-- El mapa del farmeo del visor (farm-run-kill-map), en el modelo del detalle (con model.samples):
--   * Con muertes guardadas: cada bicho pasa a tener como `points` las suyas en ese farmeo
--     (los que no mató en él, sin puntos y con `notInRun`); los que mató y no estaban en la
--     lista se añaden. La nota del mapa lo dice.
--   * Sin muertes (farmeos de antes): los sitios de aparición, como siempre, con la nota.
--   * En tus farmeos, el recorrido es solo el de esa sesión.
-- Solo spots de criaturas; sin visor, nada cambia. Devuelve true si pinta muertes
function FarmUI.ApplyRunKills(model)
  local run = model and model.samples and model.samples.run
  if not run then return false end
  if run.sessionID then
    local p = Farm.Path(run.sessionID, model.mapID)
    model.paths = (p and #p >= 4) and { { points = p, recent = true } } or {}
  end
  if model.spawnKind ~= "npc" then return false end
  local kills = run.kills
  if not (kills and #kills >= 3) then
    -- Farmeo de antes: una zona aproximada (Bruno 12-18), los sitios de aparición más
    -- cercanos al más denso, tantos como muertes razonables en su duración. Si ya hay nota
    -- (no hay sitios que enseñar), se queda esa
    local all = {}
    for _, mob in ipairs(model.mobs) do
      local p = mob.points
      for i = 1, #p - 1, 2 do all[#all + 1] = { x = p[i], y = p[i + 1], mob = mob } end
    end
    if #all == 0 then
      model.mapNote = model.mapNote or L["El mapa enseña dónde aparecen los bichos de este farmeo."]
      return false
    end
    local n = FarmData.ApproxCount(run.seconds, model.figures and model.figures.lootsPerHour)
    local had = {}
    for _, mob in ipairs(model.mobs) do had[mob] = #mob.points > 0 mob.points = {} end
    for _, i in ipairs(FarmData.ApproxPick(all, n)) do
      local p = all[i].mob.points
      p[#p + 1], p[#p + 2] = all[i].x, all[i].y
    end
    for _, mob in ipairs(model.mobs) do mob.notInRun = had[mob] and #mob.points == 0 and "approx" or nil end
    model.approx = true
    model.mapNote = L["Puntos de aparición de los bichos de este farmeo."]
    return false
  end
  local byID, missing = {}, nil
  for _, mob in ipairs(model.mobs) do
    byID[mob.id] = mob
    mob.points, mob.notInRun = {}, true
  end
  for i = 1, #kills - 2, 3 do
    local npc = kills[i + 2]
    if not byID[npc] then
      missing = missing or {}
      missing[npc] = (missing[npc] or 0) + 1
    end
  end
  if missing then
    local ids = {}
    for i, it in ipairs(model.items or {}) do ids[i] = it.itemID end
    for _, mob in ipairs(FarmData.SpotMobs(model.mapID, model.activity, ids, missing)) do
      mob.color = MOB_COLORS[#model.mobs % #MOB_COLORS + 1]
      mob.points = {}
      model.mobs[#model.mobs + 1] = mob
      byID[mob.id] = mob
    end
  end
  for i = 1, #kills - 2, 3 do
    local mob = byID[kills[i + 2]]
    if mob then
      local p = mob.points
      p[#p + 1], p[#p + 2] = kills[i] / 1000, kills[i + 1] / 1000
      mob.notInRun = nil
    end
  end
  model.mapNote = L["Los puntos son dónde se mató cada bicho en este farmeo."]
  return true
end

function FarmUI.CloseDetail()
  if not view.detail then return false end
  view.detail = nil
  ES:RenderFarm()
  local scroll = ListScroll()
  if scroll then scroll:SetVerticalScroll(view.dashScroll or 0) end
  view.dashScroll = nil
  return true
end

-- El tooltip de un bicho o nodo; con x, y (de 0 a 1), el de uno de sus pines, con sus
-- coordenadas
local function MobTooltip(mob, x, y)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(mob.name, mob.color[1], mob.color[2], mob.color[3])
    if x and y then
      GameTooltip:AddLine(string.format(L["Coordenadas: %.1f, %.1f"], x * 100, y * 100), 0.8, 0.8, 0.8)
    end
    if mob.minLevel > 0 then
      local text = mob.maxLevel > mob.minLevel and string.format(L["Nivel %d-%d"], mob.minLevel, mob.maxLevel)
        or string.format(L["Nivel %d"], mob.minLevel)
      GameTooltip:AddLine(text, 0.8, 0.8, 0.8)
    end
    if mob.kills then GameTooltip:AddLine(string.format(L["%d despojos"], mob.kills), 1, 1, 1) end
    if mob.perHour then
      GameTooltip:AddLine(L["Despojos por hora"] .. ": " .. string.format(L["%.1f/h"], mob.perHour), 1, 1, 1)
    end
    if mob.notInRun == "approx" then
      GameTooltip:AddLine(L["Fuera de la zona de este farmeo."], 0.6, 0.6, 0.6, true)
    elseif mob.notInRun then
      GameTooltip:AddLine(L["No lo mataste en este farmeo."], 0.6, 0.6, 0.6, true)
    elseif #mob.points == 0 then
      GameTooltip:AddLine(L["Sin datos de dónde sale en esta zona."], 0.6, 0.6, 0.6, true)
    end
    if #mob.items > 0 then
      GameTooltip:AddLine(L["Suelta de lo que cae aquí:"], 1, 0.82, 0)
      for _, itemID in ipairs(mob.items) do GameTooltip:AddLine((ItemLabel(itemID)), 1, 1, 1) end
    end
    GameTooltip:Show()
  end
end

local function TipScripts(f)
  f:SetScript("OnEnter", function(self) if self.tooltip then self.tooltip(self) end end)
  f:SetScript("OnLeave", function(self)
    GameTooltip:Hide()
    if self.onLeave then self.onLeave(self) end
  end)
end

-- El pin más cercano a (px, py) (píxeles desde arriba a la izquierda del mapa), a
-- PIN_HOVER o menos, o nil
function FarmUI.PinAt(d, px, py)
  local best, bestD
  for i = 1, d.pinsShown or 0 do
    local p = d.pins[i]
    local dx, dy = p.px - px, p.py - py
    local dist = dx * dx + dy * dy
    if dist <= PIN_HOVER * PIN_HOVER and (not bestD or dist < bestD) then best, bestD = p, dist end
  end
  return best
end

-- Resalta los pines de un bicho de la lista (nil: todos normales)
function FarmUI.FocusMob(d, mob)
  d.focus = mob
  for i = 1, d.pinsShown or 0 do
    local p = d.pins[i]
    local a = (not mob or p.mob == mob) and 1 or PIN_DIM
    p.alpha = a
    p.dot:SetAlpha(a)
    p.edge:SetAlpha(a)
  end
end

-- El tooltip del pin bajo el ratón (lo llama el marco que cubre el mapa)
local function HoverPin(d, px, py)
  local pin = FarmUI.PinAt(d, px, py)
  if pin == d.hoverPin then return end
  d.hoverPin = pin
  if pin then
    MobTooltip(pin.mob, pin.x, pin.y)(d.hover)
  else
    GameTooltip:Hide()
  end
end
FarmUI.HoverPin = HoverPin

local function CreateDetail(page)
  local Label = ES.UI.Label
  local W = ES.UI.LIST_WIDTH
  local d = CreateFrame("Frame", nil, page.content)
  d:SetPoint("TOPLEFT", 0, 0)
  d:SetSize(W, 1)
  -- Esc vuelve a las tarjetas (las demás teclas siguen a lo suyo)
  if d.EnableKeyboard then
    d:EnableKeyboard(true)
    d:SetScript("OnKeyDown", function(self, key)
      if InCombatLockdown and InCombatLockdown() then return end
      local esc = key == "ESCAPE"
      self:SetPropagateKeyboardInput(not esc)
      if esc then FarmUI.CloseDetail() end
    end)
  end
  d.back = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  d.back:SetSize(90, 22)
  d.back:SetPoint("TOPLEFT", 0, 0)
  d.back:SetText(L["Volver"])
  d.back:SetScript("OnClick", function() FarmUI.CloseDetail() end)
  -- La cabecera, como la tarjeta (farm-detail-like-card): un icono por actividad en su cuadro oscuro,
  -- la zona en grande con las actividades en gris, y las mismas etiquetas (FarmUI.Badge)
  d.actIcons = {}
  for i = 1, CARD_ACTS do
    local bg = d:CreateTexture(nil, "ARTWORK")
    bg:SetSize(ACT_SIZE, ACT_SIZE)
    bg:SetPoint("LEFT", d.back, "RIGHT", 12 + (i - 1) * (ACT_SIZE + 4), 0)
    bg:SetColorTexture(0.06, 0.04, 0.02, 0.85)
    local icon = d:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("TOPLEFT", bg, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    d.actIcons[i] = { bg = bg, icon = icon }
  end
  d.actIcon = d.actIcons[1].icon
  -- Encima de los iconos, una zona con el tooltip de las actividades (farm-run-totals: el título ya
  -- no repite su nombre)
  d.actHit = CreateFrame("Button", nil, d)
  d.actHit:SetPoint("TOPLEFT", d.actIcons[1].bg, "TOPLEFT", 0, 0)
  d.actHit:SetSize(ACT_SIZE, ACT_SIZE)
  d.actHit.tooltip = function(self)
    if not self.text then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:AddLine(self.text, 1, 0.82, 0)
    GameTooltip:Show()
  end
  TipScripts(d.actHit)
  d.title = Label(d, "", "GameFontNormalLarge")
  d.title:SetWordWrap(false)
  d.badges = { week = FarmUI.Badge(d, "week"), wanted = FarmUI.Badge(d, "wanted"),
    level = FarmUI.Badge(d, "level"), here = FarmUI.Badge(d, "here"), dungeon = FarmUI.Badge(d, "dungeon") }
  -- Detrás de las etiquetas, «N farmeos» en gris pequeño (como en la tarjeta)
  d.tags = Label(d, "", "GameFontDisableSmall")
  d.tags:SetJustifyH("LEFT")
  d.tags:SetWordWrap(false)
  -- El mapa
  d.map = CreateFrame("Frame", nil, d, "BackdropTemplate")
  d.map:SetPoint("TOPLEFT", 0, -(HEAD_H + 8))
  d.map:SetSize(MAP_W + 8, MAP_H + 8)
  Backdrop(d.map, 0.05, 0.04, 0.03, 1)
  d.art = CreateFrame("Frame", nil, d.map)
  d.art:SetPoint("TOPLEFT", 4, -4)
  d.art:SetSize(MAP_W, MAP_H)
  d.artBg = d.art:CreateTexture(nil, "BACKGROUND")
  d.artBg:SetAllPoints()
  d.tiles, d.pins, d.lines = {}, {}, {}
  -- Un solo marco encima del mapa para los tooltips de los pines (no un botón por pin):
  -- con el ratón encima, mira cada poco qué pin tiene debajo
  d.hover = CreateFrame("Frame", nil, d.art)
  d.hover:SetAllPoints()
  d.hover:EnableMouse(true)
  d.hover:SetScript("OnEnter", function(self)
    self:SetScript("OnUpdate", function(f, elapsed)
      f.wait = (f.wait or 0) - (elapsed or 0)
      if f.wait > 0 then return end
      f.wait = 0.05
      local scale = d.art:GetEffectiveScale()
      local cx, cy = GetCursorPosition()
      local left, top = d.art:GetLeft(), d.art:GetTop()
      if not (scale and scale > 0 and cx and left and top) then return end
      HoverPin(d, cx / scale - left, top - cy / scale)
    end)
  end)
  d.hover:SetScript("OnLeave", function(self)
    self:SetScript("OnUpdate", nil)
    d.hoverPin = nil
    GameTooltip:Hide()
  end)
  d.player = d.art:CreateTexture(nil, "OVERLAY")
  d.player:SetSize(12, 12)
  d.player:SetTexture(DOT)
  d.player:SetVertexColor(1, 0.9, 0.2, 1)
  -- La nota del mapa («aún no dice qué bichos…») ya no va escrita encima del mapa (elevate-farm-ui):
  -- una «i» pequeña en su esquina, con la nota en el tooltip. d.mapNote guarda el texto
  d.mapNote = Label(d.art, "", "GameFontDisableSmall")
  d.mapNote:Hide()
  local info = CreateFrame("Button", nil, d.art)
  info:SetSize(18, 18)
  info:SetPoint("BOTTOMRIGHT", -6, 6)
  info:SetFrameLevel((tonumber(d.hover:GetFrameLevel()) or 0) + 2)
  info.bg = info:CreateTexture(nil, "BACKGROUND")
  info.bg:SetAllPoints()
  info.bg:SetColorTexture(0.04, 0.03, 0.02, 0.85)
  info.text = Label(info, "i", "GameFontNormalSmall")
  info.text:SetPoint("CENTER", 0, 0)
  info.tooltip = function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine(d.mapNote:GetText() or "", 1, 1, 1, true)
    GameTooltip:Show()
  end
  TipScripts(info)
  info:Hide()
  d.mapInfo = info
  -- Las cifras, a la derecha del mapa
  d.figLabels, d.figValues = {}, {}
  d.figX = MAP_W + 8 + 14
  -- La nota del admin del spot (farm-spot-note), bajo las cifras: la misma fila de cita
  -- que la ruta (ES.UI.RenderLines con line.quote), en una lista del ancho de la columna
  d.noteHost = CreateFrame("Frame", nil, d)
  d.noteHost:SetSize(W - d.figX, 1)
  d.noteView = { content = d.noteHost, rows = {}, width = W - d.figX }
  -- «Lo que cae» y las criaturas, cada uno en su panel (farm-detail-fill): fondo oscuro, borde
  -- dorado fino y una franja arriba con el título, como las casillas
  local function Panel()
    local p = CreateFrame("Frame", nil, d)
    p.edge = p:CreateTexture(nil, "BACKGROUND", nil, 0)
    p.edge:SetAllPoints()
    p.edge:SetColorTexture(0.52, 0.38, 0.17, 1)
    p.bg = p:CreateTexture(nil, "BACKGROUND", nil, 1)
    p.bg:SetPoint("TOPLEFT", 1, -1)
    p.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    p.bg:SetColorTexture(0.10, 0.07, 0.03, 1)
    p.band = p:CreateTexture(nil, "BACKGROUND", nil, 2)
    p.band:SetPoint("TOPLEFT", 1, -1)
    p.band:SetPoint("TOPRIGHT", -1, -1)
    p.band:SetHeight(PANEL_BAND)
    p.band:SetColorTexture(0.17, 0.12, 0.05, 1)
    p.bandLine = p:CreateTexture(nil, "BACKGROUND", nil, 3)
    p.bandLine:SetPoint("TOPLEFT", p.band, "BOTTOMLEFT", 0, 0)
    p.bandLine:SetPoint("TOPRIGHT", p.band, "BOTTOMRIGHT", 0, 0)
    p.bandLine:SetHeight(1)
    p.bandLine:SetColorTexture(0.52, 0.38, 0.17, 0.8)
    p.title = Label(p, "", "GameFontNormalSmall")
    p.title:SetPoint("LEFT", p.band, "LEFT", 7, 0)
    p.title:SetPoint("RIGHT", p.band, "RIGHT", -7, 0)
    p.title:SetJustifyH("LEFT")
    p.title:SetWordWrap(false)
    p:Hide()
    return p
  end
  d.lootPanel, d.mobPanel = Panel(), Panel()
  d.lootRows, d.mobRows, d.lootHead, d.lootMore, d.lootRest = {}, {}, {}, {}, {}
  d.lootTitle, d.mobTitle = d.lootPanel.title, d.mobPanel.title
  d.mobNote = Label(d.mobPanel, "", "GameFontDisableSmall")
  d.mobNote:SetJustifyH("LEFT")
  -- Arriba de las cifras, las dos casillas (farm-detail-runs): la media y el mejor farmeo,
  -- con el marco dorado de las etiquetas de la tarjeta
  local function Tile()
    local t = CreateFrame("Frame", nil, d)
    t:SetHeight(TILE_H)
    t.edge = t:CreateTexture(nil, "BACKGROUND", nil, 0)
    t.edge:SetAllPoints()
    t.edge:SetColorTexture(0.79, 0.64, 0.29, 1)
    t.bg = t:CreateTexture(nil, "BACKGROUND", nil, 1)
    t.bg:SetPoint("TOPLEFT", 1, -1)
    t.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    t.bg:SetColorTexture(0.10, 0.07, 0.03, 1)
    t.label = Label(t, "", "GameFontDisableSmall")
    t.label:SetPoint("TOPLEFT", 8, -6)
    t.label:SetPoint("RIGHT", -8, 0)
    t.label:SetJustifyH("LEFT")
    t.label:SetWordWrap(false)
    t.value = Label(t, "", "GameFontHighlight")
    t.value:SetPoint("BOTTOMLEFT", 8, 7)
    t.value:SetPoint("RIGHT", -8, 0)
    t.value:SetJustifyH("LEFT")
    t.value:SetWordWrap(false)
    -- Debajo del valor, pequeño y en gris (el mejor farmeo a precios de hoy, farm-best-run-then)
    t.note = Label(t, "", "GameFontDisableSmall")
    t.note:SetPoint("BOTTOMLEFT", 8, 6)
    t.note:SetPoint("RIGHT", -8, 0)
    t.note:SetJustifyH("LEFT")
    t.note:SetWordWrap(false)
    t.note:Hide()
    t:Hide()
    return t
  end
  d.tileAvg, d.tileBest = Tile(), Tile()
  -- (elevate-farm-ui) La media es la cifra que se vende: en grande, y debajo «Lo normal» en gris.
  -- Debajo, casillas pequeñas: el mejor farmeo, el dinero suelto y los raros (las que tengan dato)
  d.tileAvg.value:SetFontObject(GameFontNormalHuge)
  d.tileAvg.value:SetTextColor(1, 1, 1)
  d.tileMoney, d.tileRare = Tile(), Tile()
  d.smallTiles = { d.tileBest, d.tileMoney, d.tileRare }
  for _, t in ipairs(d.smallTiles) do
    t.label:ClearAllPoints()
    t.label:SetPoint("TOPLEFT", 6, -6)
    t.label:SetPoint("RIGHT", -6, 0)
    t.value:ClearAllPoints()
    t.value:SetPoint("BOTTOMLEFT", 6, 7 + TILE_NOTE)
    t.value:SetPoint("RIGHT", -6, 0)
    t.note:ClearAllPoints()
    t.note:SetPoint("BOTTOMLEFT", 6, 6)
    t.note:SetPoint("RIGHT", -6, 0)
    -- (el mejor farmeo: lo que valdría hoy, en su tooltip)
    if t.EnableMouse then t:EnableMouse(true) end
    t:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.label:GetText() or "", 1, 0.82, 0)
      GameTooltip:AddLine(self.tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  -- El visor de farmeos (farm-detail-runs), debajo del mapa: una caja con ‹ «Farmeo i de N» ›,
  -- los datos del farmeo, «el mejor», el orden y la tabla de lo que cayó en él
  d.runBox = CreateFrame("Frame", nil, d, "BackdropTemplate")
  d.runBox:SetWidth(W)
  Backdrop(d.runBox, 0.06, 0.045, 0.03, 0.9)
  if d.runBox.SetBackdropBorderColor then d.runBox:SetBackdropBorderColor(0.52, 0.38, 0.17, 1) end
  d.runBox:Hide()
  -- (elevate-farm-ui) Encima de la tabla, una barra: «Todos» (lo que cae de media) o un farmeo
  -- con ‹ › (su botín real). Una sola tabla debajo: «Lo que cae» o la del farmeo
  d.runBar = CreateFrame("Frame", nil, d)
  d.runBar:SetSize(W, RUN_BAR_H)
  d.runBar:Hide()
  local function SmallButton(text, w, onClick)
    local b = CreateFrame("Button", nil, d.runBar, "UIPanelButtonTemplate")
    b:SetSize(w, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  d.runPrev = SmallButton("<", 28, function() FarmUI.RunIndex((view.runIndex or 1) - 1) end)
  d.runPrev:SetPoint("LEFT", 0, 0)
  d.runTitle = Label(d.runBar, "", "GameFontNormal")
  d.runTitle:SetPoint("LEFT", d.runPrev, "RIGHT", 8, 0)
  d.runNext = SmallButton(">", 28, function() FarmUI.RunIndex((view.runIndex or 1) + 1) end)
  d.runNext:SetPoint("LEFT", d.runTitle, "RIGHT", 8, 0)
  d.runBest = FarmUI.Medal(d.runBar)
  d.runBest:SetPoint("LEFT", d.runNext, "RIGHT", 10, 0)
  d.sortDate = SmallButton(L["Por fecha"], 90, function() FarmUI.SampleOrder("date") end)
  d.sortDate:SetPoint("RIGHT", 0, 0)
  d.sortGold = SmallButton(L["Por oro por hora"], 130, function() FarmUI.SampleOrder("gold") end)
  -- (fit-ui-texts: «Nach Gold pro Stunde» casi no cabía)
  ES.UI.FitButton(d.sortDate, 90, 150)
  ES.UI.FitButton(d.sortGold, 130, 190)
  d.sortGold:SetPoint("RIGHT", d.sortDate, "LEFT", -6, 0)
  -- Tus runs (Mis farmeos): borrar la que se ve, con un segundo clic para confirmar (farm-mine-like-spots)
  -- (hijo del detalle y no de la barra: con un solo farmeo no hay barra y sigue haciendo falta)
  d.runDelete = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  d.runDelete:SetSize(70, 20)
  d.runDelete:SetText(L["Borrar"])
  d.runDelete:SetScript("OnClick", function(self) FarmUI.DeleteRun(self) end)
  d.runDelete:Hide()
  -- La línea del farmeo (día · nivel · duración · oro por hora), arriba de su tabla
  d.runInfo = Label(d.runBox, "", "GameFontHighlightSmall")
  d.runInfo:SetPoint("TOPLEFT", 10, -9)
  d.runInfo:SetJustifyH("LEFT")
  d.runRows, d.runHead = {}, {}
  d.listHost = CreateFrame("Frame", nil, d)
  d.listHost:SetSize(W, 1)
  d.listView = { content = d.listHost, rows = {}, wide = true }
  page.detail = d
  return d
end

-- Una cifra de la columna de la derecha (fila i, desde `top`): etiqueta y valor
local function Figure(d, i, label, value, top)
  local Label = ES.UI.Label
  local l, v = d.figLabels[i], d.figValues[i]
  if not l then
    l = Label(d, "", "GameFontNormalSmall")
    l:SetJustifyH("LEFT")
    v = Label(d, "", "GameFontHighlight")
    v:SetJustifyH("RIGHT")
    d.figLabels[i], d.figValues[i] = l, v
  end
  l:ClearAllPoints()
  l:SetPoint("TOPLEFT", d, "TOPLEFT", d.figX, -(top + 2 + (i - 1) * 21))
  v:ClearAllPoints()
  v:SetPoint("TOPRIGHT", d, "TOPRIGHT", -4, -(top + (i - 1) * 21))
  l:SetText(label)
  v:SetText(value)
  l:Show()
  v:Show()
end

local function PaintDetailMap(d, model)
  local tiles = FarmUI.MapTiles(model.mapID, MAP_W, MAP_H)
  for _, t in ipairs(d.tiles) do t:Hide() end
  if tiles then
    d.artBg:SetColorTexture(0.05, 0.04, 0.03, 1)
    for i, t in ipairs(tiles) do
      local tex = d.tiles[i]
      if not tex then
        tex = d.art:CreateTexture(nil, "BORDER")
        d.tiles[i] = tex
      end
      -- (las capas de exploración, encima de las piezas)
      tex:SetDrawLayer("BORDER", t.overlay and 1 or 0)
      tex.overlay = t.overlay
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", t.x, -t.y)
      tex:SetSize(t.w, t.h)
      tex:SetTexture(t.file)
      tex:SetTexCoord(t.left, t.right, t.top, t.bottom)
      tex:Show()
    end
  else
    d.artBg:SetColorTexture(0.12, 0.10, 0.07, 1)
  end
  -- Tu recorrido: una línea fina por sesión (la más nueva, más clara)
  local nl = 0
  for _, path in ipairs(model.paths or {}) do
    local p = path.points
    local alpha = path.recent and 0.75 or 0.3
    local x0, y0
    for i = 1, #p - 1, 2 do
      local px, py = FarmUI.MapPoint(model.mapID, MAP_W, MAP_H, p[i], p[i + 1])
      if x0 and nl < MAX_LINES then
        nl = nl + 1
        local line = d.lines[nl]
        if not line then
          line = d.art:CreateLine(nil, "ARTWORK")
          line:SetThickness(1.5)
          d.lines[nl] = line
        end
        line:SetColorTexture(0.85, 0.95, 1, alpha)
        line:SetStartPoint("TOPLEFT", d.art, x0, -y0)
        line:SetEndPoint("TOPLEFT", d.art, px, -py)
        line.x1, line.y1, line.x2, line.y2, line.alpha = x0, y0, px, py, alpha
        line:Show()
      end
      x0, y0 = px, py
    end
  end
  for i = nl + 1, #d.lines do d.lines[i]:Hide() end
  d.linesShown = nl
  -- Un pin en cada sitio exacto de cada bicho o nodo, del color de su fila (como Wowhead).
  -- Texturas reutilizadas (no marcos): el tooltip lo da d.hover. Con más de MAX_PINS, se
  -- quedan fuera los de los últimos de la lista
  local n = 0
  for _, mob in ipairs(model.mobs) do
    local p = mob.points
    for i = 1, #p - 1, 2 do
      if n >= MAX_PINS then break end
      n = n + 1
      local pin = d.pins[n]
      if not pin then
        pin = { edge = d.art:CreateTexture(nil, "ARTWORK", nil, 0), dot = d.art:CreateTexture(nil, "ARTWORK", nil, 1) }
        pin.edge:SetSize(PIN_EDGE, PIN_EDGE)
        pin.edge:SetTexture(DOT)
        pin.edge:SetVertexColor(0, 0, 0, 0.85)
        pin.dot:SetSize(PIN, PIN)
        pin.dot:SetTexture(DOT)
        d.pins[n] = pin
      end
      local px, py = FarmUI.MapPoint(model.mapID, MAP_W, MAP_H, p[i], p[i + 1])
      pin.px, pin.py, pin.x, pin.y, pin.mob = px, py, p[i], p[i + 1], mob
      pin.edge:ClearAllPoints()
      pin.edge:SetPoint("CENTER", d.art, "TOPLEFT", px, -py)
      pin.dot:ClearAllPoints()
      pin.dot:SetPoint("CENTER", d.art, "TOPLEFT", px, -py)
      pin.dot:SetVertexColor(mob.color[1], mob.color[2], mob.color[3], 1)
      pin.alpha = 1
      pin.edge:SetAlpha(1)
      pin.dot:SetAlpha(1)
      pin.edge:Show()
      pin.dot:Show()
    end
  end
  for i = n + 1, #d.pins do
    d.pins[i].mob = nil
    d.pins[i].edge:Hide()
    d.pins[i].dot:Hide()
  end
  d.pinsShown, d.focus, d.hoverPin = n, nil, nil
  -- Tú, si estás en la zona
  local pos = model.here and C_Map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(model.mapID, "player")
  local x, y
  if type(pos) == "table" then
    if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
  end
  d.player:ClearAllPoints()
  if x and y and x > 0 and y > 0 then
    local px, py = FarmUI.MapPoint(model.mapID, MAP_W, MAP_H, x, y)
    d.player:SetPoint("CENTER", d.art, "TOPLEFT", px, -py)
    d.player.px, d.player.py = px, py
    d.player:Show()
  else
    d.player:Hide()
  end
  -- (farm-dungeons) La puerta de la mazmorra, en el mapa de la zona de la entrada
  if not d.door then
    d.door = { edge = d.art:CreateTexture(nil, "OVERLAY", nil, 0), dot = d.art:CreateTexture(nil, "OVERLAY", nil, 1) }
    d.door.edge:SetSize(PIN_EDGE + 8, PIN_EDGE + 8)
    d.door.edge:SetTexture(DOT)
    d.door.edge:SetVertexColor(0, 0, 0, 0.9)
    d.door.dot:SetSize(PIN + 8, PIN + 8)
    d.door.dot:SetTexture(DOT)
    d.door.dot:SetVertexColor(0.11, 0.6, 0.58, 1)
  end
  local door = model.door
  for _, t in ipairs({ d.door.edge, d.door.dot }) do
    t:ClearAllPoints()
    if door then
      local px, py = FarmUI.MapPoint(model.mapID, MAP_W, MAP_H, door.x, door.y)
      t:SetPoint("CENTER", d.art, "TOPLEFT", px, -py)
      t:Show()
    else
      t:Hide()
    end
  end
  -- Sin pines: por qué
  d.mapNote:SetText(model.mapNote or "")
  d.mapInfo:SetShown(model.mapNote ~= nil)
end

-- Las cifras de la derecha del mapa (elevate-farm-ui): arriba, la casilla grande de la media con
-- «Lo normal» debajo; luego casillas pequeñas (mejor farmeo, dinero suelto, raros: las que tengan
-- dato) y debajo solo las filas que dicen algo nuevo: lo tuyo, el nivel y los despojos por hora
-- (si se saben). «Botín por hora» ya no va: era la media menos el dinero suelto
function FarmUI.FigureRows(model)
  local fg = model.figures
  local rows = {}
  local function Add(label, value) rows[#rows + 1] = { label, value } end
  -- (lo tuyo solo: tu oro por hora y tus sesiones ya están en las casillas; farm-mine-like-spots)
  if model.source == "both" then Add(L["Tu oro por hora"], PerHourText(fg.ownPerHour)) end
  if fg.ownSessions and model.source == "both" then Add(L["Tus sesiones"], tostring(fg.ownSessions)) end
  if fg.ownTime then Add(L["Tu tiempo"], Span(fg.ownTime)) end
  if fg.minLevel and fg.maxLevel then
    if fg.minLevel == fg.maxLevel then Add(L["Nivel"], tostring(fg.minLevel))
    else Add(L["Niveles"], string.format("%d-%d", fg.minLevel, fg.maxLevel)) end
  end
  -- (farm-kill-counts) en los de bichos cada despojo es un bicho: la misma cifra, con su nombre, y
  -- tu total
  if (fg.lootsPerHour or 0) > 0 then
    Add(model.activity == "mobs" and L["Bichos por hora"] or L["Despojos por hora"], string.format("%.0f", fg.lootsPerHour))
  end
  if fg.ownKills then Add(L["Tus bichos"], tostring(fg.ownKills)) end
  -- (farm-dungeons) en una mazmorra: los runs
  if fg.runsPerHour then Add(L["Runs por hora"], FarmUI.CountText(fg.runsPerHour)) end
  if fg.runValue then Add(L["Por run"], ES.Money(math.floor(fg.runValue + 0.5))) end
  if fg.runSeconds then Add(L["Run media"], Span(fg.runSeconds)) end
  return rows
end

-- (farm-qa-fixes 5) Lo que le falta a «Lo que cae» para sumar el oro por hora (cobre/h, puede ser
-- negativo), o nil: solo en un farmeo de la comunidad con farmeos y precios, y si es de 1 cobre o más
function FarmUI.LootRest(model)
  local fg = model and model.figures
  if not (fg and fg.perHour and model.spot and model.spot.community) then return nil end
  local sum = fg.moneyPerHour or 0
  for _, it in ipairs(model.items or {}) do sum = sum + (it.value or 0) end
  local rest = fg.perHour - sum
  if math.abs(rest) < 1 then return nil end
  return rest
end

-- Las casillas pequeñas que tocan (elevate-farm-ui, la maqueta), en orden y en una fila:
-- { tile, etiqueta, valor, nota gris, tooltip }: el mejor farmeo con su fecha, el dinero suelto
-- por hora y los raros, que no cuentan en el oro por hora
function FarmUI.SmallTiles(d, model)
  local fg, s = model.figures, model.samples
  local out = {}
  local function Short(copper) return ES.Money(math.floor(copper + 0.5)) end
  -- (farm-qa-fixes 16) con un solo farmeo no hay «mejor»
  if s and s.best and (s.total or 0) > 1 then
    local run = s.bestRun
    local tip = run and run.perHourThen and string.format(L["hoy vale %s"], PerHourText(run.perHour)) or nil
    out[#out + 1] = { d.tileBest, L["Mejor farmeo"], Short(s.best), run and FarmUI.SampleDay(run.day) or "", tip }
  end
  if (fg.moneyPerHour or 0) > 0 then out[#out + 1] = { d.tileMoney, L["Monedas recogidas"], Short(fg.moneyPerHour), L["por hora"] } end
  if fg.rarePerHour then out[#out + 1] = { d.tileRare, L["En raros"], Short(fg.rarePerHour), L["ya sumados"] } end
  return out
end

local function PaintFigures(d, model)
  local fg, s = model.figures, model.samples
  local top = HEAD_H + 10
  local colW = ES.UI.WideWidth() - d.figX - 4
  d.tileAvg:Hide()
  for _, t in ipairs(d.smallTiles) do t:Hide() end
  if fg.perHour then
    local n = model.spot.community and math.floor(tonumber(model.spot.community.sessions) or 0)
      or (s and s.total) or (fg.ownSessions or 0)
    -- La casilla grande (la maqueta): «Oro por hora», la cifra en grande y debajo, en gris,
    -- «Lo normal: X – Y/h · Media de N farmeos» (si no cabe en una línea, en dos)
    local t = d.tileAvg
    t.label:SetText(L["Oro por hora"])
    t.value:SetText(PerHourText(fg.perHour))
    local range = s and s.range
    -- (farm-median-latest-scan) lo de la comunidad con farmeos: la mediana; lo tuyo: la media
    local median = model.spot.community and FarmData.MedianPerHour(model.spot.community)
    local count = median and (n == 1 and L["Mediana de 1 farmeo"] or string.format(L["Mediana de %d farmeos"], n))
      or (n == 1 and L["Media de 1 farmeo"] or string.format(L["Media de %d farmeos"], n))
    local normal = range and (L["Lo normal"] .. ": " .. ES.Money(math.floor(range.min + 0.5)) .. " – " .. PerHourText(range.max))
    local lines = normal and FarmUI.FitTileLabel(t.note, normal, count, colW - 16) or 1
    if not normal then t.note:SetText(count) end
    t.note:Show()
    d.avgCount, d.avgNormal = count, normal
    local h = HERO_H + (lines - 1) * TILE_NOTE
    t:SetHeight(h)
    t:SetWidth(colW)
    t.value:ClearAllPoints()
    t.value:SetPoint("BOTTOMLEFT", 8, 8 + lines * TILE_NOTE)
    t.value:SetPoint("RIGHT", -8, 0)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", d, "TOPLEFT", d.figX, -top)
    t:Show()
    top = top + h + 6
    -- Las pequeñas, en una fila, del mismo ancho y alto; nada se corta (la etiqueta, en dos
    -- líneas si no cabe)
    local small = FarmUI.SmallTiles(d, model)
    if #small > 0 then
      local gap = 6
      local w = (colW - gap * (#small - 1)) / #small
      local labelLines = 1
      for _, it in ipairs(small) do
        labelLines = math.max(labelLines, FarmUI.FitTileLabel(it[1].label, it[2], nil, w - 12))
      end
      local h2 = SMALL_TILE_H + TILE_NOTE + (labelLines - 1) * TILE_LINE
      for k, it in ipairs(small) do
        local tile = it[1]
        tile:SetHeight(h2)
        tile:SetWidth(w)
        tile.value:SetText(it[3])
        tile.note:SetText(it[4] or "")
        tile.note:Show()
        tile.tip = it[5]
        tile:ClearAllPoints()
        if k == 1 then
          tile:SetPoint("TOPLEFT", d, "TOPLEFT", d.figX, -top)
        else
          tile:SetPoint("TOPLEFT", small[k - 1][1], "TOPRIGHT", gap, 0)
        end
        tile:Show()
      end
      top = top + h2 + 6
    end
    top = top + 4
  end
  local rows = FarmUI.FigureRows(model)
  for i, r in ipairs(rows) do Figure(d, i, r[1], r[2], top) end
  for k = #rows + 1, #d.figLabels do
    d.figLabels[k]:Hide()
    d.figValues[k]:Hide()
  end
  top = top + #rows * 21
  return top
end

-- Una fila de las tablas del detalle: icono (con el borde de su calidad, si se pone) y textos
-- en columnas; en «Lo que cae», una raya dorada abajo con la parte del valor (farm-detail-fill)
local function DetailRow(d, list, i)
  local row = list[i]
  if row then return row end
  local Label = ES.UI.Label
  row = CreateFrame("Button", nil, d)
  row:SetSize(ES.UI.LIST_WIDTH, DETAIL_ROW)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.035 or 0)
  row.edge = row:CreateTexture(nil, "BORDER")
  row.edge:SetSize(18, 18)
  row.edge:SetPoint("LEFT", 5, 0)
  row.edge:Hide()
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", 4, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.bar = row:CreateTexture(nil, "ARTWORK")
  row.bar:SetHeight(2)
  row.bar:SetColorTexture(0.79, 0.64, 0.29, 0.75)
  row.bar:Hide()
  row.cols = {}
  for c = 1, 6 do
    local fs = Label(row, "", c == 1 and "GameFontHighlightSmall" or "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    row.cols[c] = fs
  end
  row.icons = {}
  TipScripts(row)
  list[i] = row
  return row
end

-- Columnas de las tablas de debajo del mapa (elevate-farm-ui), para filas de ancho rw:
-- { derecha, ancho }. La 1, el nombre, desde el icono; las cifras alineadas a la derecha y en el
-- mismo sitio en «Lo que cae» y en la de un farmeo: el valor al final, «/h» antes y, delante,
-- «%» (lo que cae) o la cantidad (un farmeo). Sin «%», el nombre se queda ese hueco
function FarmUI.LootCols(rw, third)
  -- (la maqueta) Al final, «Parte del valor»: una barra de SHARE_W en su columna
  local share = { rw - 8, SHARE_W }
  local value = { share[1] - SHARE_W - 14, 90 }
  -- (farm-unit-price) lo que vale una unidad, antes del valor por hora
  local unit = { value[1] - value[2] - 8, 80 }
  local perHour = { unit[1] - unit[2] - 8, 60 }
  local extra = third and { perHour[1] - perHour[2] - 8, 60 } or nil
  local nameW = (extra and extra[1] - extra[2] or perHour[1] - perHour[2]) - 8 - 28
  return { [1] = { 28 + nameW, nameW }, [2] = perHour, [3] = extra, [4] = value, [5] = share, [6] = unit }
end
-- (la tabla de un farmeo: Objeto · Cantidad · /h · Precio · Valor, sin la parte del valor)
function FarmUI.RunCols(rw)
  local value = { rw - 8, 110 }
  local unit = { rw - 126, 80 } -- (farm-unit-price) lo que vale una unidad
  local perHour = { rw - 214, 60 }
  local count = { rw - 284, 60 }
  local nameW = count[1] - count[2] - 8 - 28
  return { [1] = { 28 + nameW, nameW }, [2] = count, [3] = perHour, [4] = value, [6] = unit }
end
-- (farm-run-money-cut, captura de Bruno 12-20: «101 [oro] 60...» cortado) En «Monedas recogidas»
-- y «Total» la columna «/h» lleva dinero (oro y plata), que no cabe en los 60 px de una cifra:
-- ahí ocupa también el hueco de «Cantidad», que en esas filas va vacío
function FarmUI.RunMoneyRateW(cols)
  return cols[3][1] - cols[2][1] + cols[2][2] - 4
end

-- Una cifra por hora sin «/h» (elevate-farm-ui: el «/h» va solo en la cabecera)
function FarmUI.RateNum(perHour)
  perHour = tonumber(perHour) or 0
  return string.format(perHour >= 99.95 and "%.0f" or "%.1f", perHour)
end
local function MoneyNum(copper)
  if not copper then return GREY .. "—|r" end
  return ES.Money(math.floor(copper + 0.5))
end

-- Columnas de las criaturas: a todo el ancho, como antes; en la columna, compactas, con sitio
-- y sin iconos. Devuelve también dónde va el primer
-- icono y cuántos caben
function FarmUI.MobCols(rw, compact)
  if not compact then
    return { { 330, 300 }, { 420, 80 }, { 515, 90 } }, 530, MOB_ITEMS
  end
  -- (fit-ui-texts: «123 despojos» no cabía en 44)
  -- (Bruno 12-16, captura: «Child of Torto…» y «57-…» cortados) En la columna no caben los iconos
  -- de lo que suelta (van en el tooltip): el sitio, para el nombre y los niveles enteros
  local perHour = { rw - 6, 70 }
  local level = { rw - 80, 44 }
  local nameW = level[1] - level[2] - 6 - 28
  return { { 28 + nameW, nameW }, level, perHour }, 28 + nameW, 0
end

local function PlaceCols(row, cols)
  for c, fs in ipairs(row.cols) do
    local col = cols[c]
    fs:ClearAllPoints()
    if col then
      fs:SetWidth(col[2])
      if c == 1 then
        fs:SetPoint("LEFT", row, "LEFT", 28, 0)
        fs:SetJustifyH("LEFT")
      else
        fs:SetPoint("RIGHT", row, "LEFT", col[1], 0)
        fs:SetJustifyH("RIGHT")
      end
      fs:Show()
    else
      fs:Hide()
    end
  end
end

-- El borde de calidad de un icono (como la bandeja de la tarjeta); sin saberla aún, gris y a
-- la lista de los que faltan por cargar
local function QualityEdge(tex, itemID, pending)
  local quality = FarmUI.ItemQuality(itemID)
  if quality == nil and pending then pending[#pending + 1] = itemID end
  local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if qc then tex:SetColorTexture(qc.r, qc.g, qc.b, 0.9) else tex:SetColorTexture(0.4, 0.4, 0.4, 0.9) end
  tex:Show()
end

-- Una fila de un panel, en su sitio (desde arriba del panel) y del ancho de dentro
local function PanelRow(p, list, i, y, h)
  local row = DetailRow(p, list, i)
  row:SetSize(p.width - 2, h)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -y)
  row.icon:SetSize(16, 16)
  row.icon:ClearAllPoints()
  row.icon:SetPoint("LEFT", row, "LEFT", 7, 0)
  row.edge:ClearAllPoints()
  row.edge:SetPoint("LEFT", row, "LEFT", 6, 0)
  return row
end

-- «Lo que cae» (elevate-farm-ui), en un panel a todo el ancho que empieza en `top`, debajo del
-- mapa: hasta LOOT_MAX_ROWS filas, y las demás en «+N más», con su tooltip. Devuelve dónde acaba
-- y los objetos que faltan por cargar
local function PaintLoot(d, model, top)
  local p = d.lootPanel
  local W = ES.UI.WideWidth()
  p:SetWidth(W)
  p.width = W
  p:ClearAllPoints()
  p:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -top)
  p:Show()
  local rw = W - 2
  local pending = {}
  -- «%» (por despojo) solo si algún objeto lo sabe (farm-loot-table-honest)
  local hasDrop = false
  for _, it in ipairs(model.items) do if it.dropPct then hasDrop = true end end
  d.lootHasDrop = hasDrop
  local cols = FarmUI.LootCols(rw, hasDrop)
  local y = PANEL_BAND + 2
  -- La cabecera es una fila más, sin icono
  local head = PanelRow(p, d.lootHead, 1, y, PANEL_HEAD)
  PlaceCols(head, cols)
  head.icon:Hide()
  head.edge:Hide()
  head.bar:Hide()
  local names = { L["Objeto"], L["/h"], "%", L["Valor/h"], L["Parte del valor"], L["Precio"] }
  for c, fs in ipairs(head.cols) do fs:SetText(names[c] and (GOLD .. names[c] .. "|r") or "") end
  -- (en las filas, esa columna es la barra: sin texto)
  local rowCols = { cols[1], cols[2], cols[3], cols[4], nil, cols[6] }
  head.tooltip = function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_TOP")
    if hasDrop then
      GameTooltip:AddLine(L["Por despojo"])
      GameTooltip:AddLine(L["Unidades que salen por cada despojo, de los farmeos publicados o de tus sesiones. Una pila de varias cuenta varias veces, hasta 100 %."], 1, 1, 1, true)
      GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine(L["Raros: objetos que salieron una sola vez en todo el farmeo y valen al menos la quinta parte de lo que da. Cuentan en el oro por hora, pero se marcan porque pueden haber caído por suerte."] .. " " .. L["Sus cifras pueden cambiar mucho."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end
  y = y + PANEL_HEAD
  local shown = #model.items
  if shown > LOOT_MAX_ROWS then shown = LOOT_MAX_ROWS - 1 end
  d.lootShown = shown
  for i = 1, shown do
    local it = model.items[i]
    local row = PanelRow(p, d.lootRows, i, y, PANEL_ROW)
    PlaceCols(row, rowCols)
    row.icon:SetTexture(ItemIcon(it.itemID))
    row.icon:Show()
    QualityEdge(row.edge, it.itemID, pending)
    local name, _, missing = ES.UI.ItemLabel(it.itemID, "#" .. it.itemID)
    if missing then pending[#pending + 1] = it.itemID end
    -- Los raros: con pocas sesiones son casi suerte (farm-loot-table-honest), con la etiqueta «raro»
    -- (farm-confidence-levels). «~» y no «≈»: la fuente del juego quizá no lo tenga
    local approx = "" -- (farm-qa-fixes 8: sin «~»; los raros ya van marcados)
    row.cols[1]:SetText(FarmUI.ItemTags(name, it.itemID, it.rare))
    row.cols[2]:SetText(approx .. FarmUI.RateNum(it.perHour))
    row.cols[3]:SetText(it.dropPct and string.format("%.0f %%", it.dropPct) or (GREY .. "—|r"))
    row.cols[4]:SetText(it.value and (approx .. MoneyNum(it.value)) or MoneyNum(nil))
    -- (farm-unit-price) lo que vale cada una: Farm.ItemValue, el mismo que la web
    local unitPrice = ES.Farm.ItemValue(it.itemID)
    row.cols[6]:SetText(unitPrice > 0 and MoneyNum(unitPrice) or MoneyNum(nil))
    -- La parte del valor: una barra en su columna, de largo proporcional, sobre su carril oscuro
    local share = math.max(0, math.min(1, it.share or 0))
    if not row.track then
      row.track = row:CreateTexture(nil, "BORDER")
      row.track:SetColorTexture(0, 0, 0, 0.45)
      row.track:SetSize(SHARE_W, 6)
    end
    row.track:ClearAllPoints()
    row.track:SetPoint("LEFT", row, "LEFT", cols[5][1] - SHARE_W, 0)
    row.track:Show()
    row.bar:ClearAllPoints()
    row.bar:SetPoint("LEFT", row.track, "LEFT", 0, 0)
    row.bar:SetHeight(6)
    row.barWidth = math.max(1, share * SHARE_W)
    row.bar:SetWidth(row.barWidth)
    if share > 0 then row.bar:Show() else row.bar:Hide() end
    row.itemID, row.perHour, row.value, row.share = it.itemID, it.perHour, it.value, it.share
    row.tooltip = ItemTip
    row:Show()
    y = y + PANEL_ROW
  end
  for i = shown + 1, #d.lootRows do d.lootRows[i]:Hide() end
  -- «+N más»: lo que no cabe, en su tooltip
  local rest = #model.items - shown
  local more = PanelRow(p, d.lootMore, 1, y, PANEL_ROW)
  if rest > 0 then
    PlaceCols(more, { [1] = { rw - 8, rw - 36 } })
    more.icon:Hide()
    more.edge:Hide()
    more.bar:Hide()
    more.cols[1]:SetText(GREY .. string.format(L["+%d más"], rest) .. "|r")
    more.tooltip = function(frame)
      GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
      GameTooltip:AddLine(L["Lo que cae"])
      for i = shown + 1, #model.items do
        local it = model.items[i]
        local name = ES.UI.ItemLabel(it.itemID, "#" .. it.itemID)
        GameTooltip:AddDoubleLine(FarmUI.ItemTags(name, it.itemID, it.rare),
          PerHourText(it.value), 1, 1, 1, 1, 1, 1)
      end
      GameTooltip:Show()
    end
    more:Show()
    y = y + PANEL_ROW
  else
    more:Hide()
  end
  -- (farm-qa-fixes 5) La tabla suma el titular: «Resto» es lo que cae y no sale en la lista (el
  -- servidor la recorta a 15 objetos de 0,5/h o más) y la diferencia hasta la mediana de los
  -- farmeos. Solo en los de la comunidad, con precios
  local restRow = PanelRow(p, d.lootRest, 1, y, PANEL_ROW)
  -- (one-session-one-farm, QA 12-19) fuera la fila: era el redondeo del «por hora» y no se entendía
  local restValue = nil
  if restValue and #model.items > 0 then
    PlaceCols(restRow, { [1] = rowCols[1], [4] = rowCols[4] })
    restRow.icon:Hide()
    restRow.edge:Hide()
    restRow.bar:Hide()
    restRow.cols[1]:SetText(GREY .. L["Resto"] .. "|r")
    restRow.cols[4]:SetText((restValue < 0 and "-" or "") .. MoneyNum(math.abs(restValue)))
    restRow.tooltip = function(frame)
      GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
      GameTooltip:AddLine(L["Resto"])
      GameTooltip:AddLine(L["Lo que cae y no sale en la lista y la diferencia hasta el oro por hora, que es la mediana de los farmeos."], 1, 1, 1, true)
      GameTooltip:Show()
    end
    restRow:Show()
    y = y + PANEL_ROW
  else
    restRow:Hide()
  end
  if #model.items == 0 then
    head:Hide()
    d.lootTitle:SetText(L["Lo que cae"] .. GREY .. "  " .. L["Solo monedas recogidas"] .. "|r")
    y = PANEL_BAND + 2
  else
    head:Show()
    d.lootTitle:SetText(L["Lo que cae"])
  end
  p:SetHeight(y + 3)
  return top + y + 3, pending
end

-- Lo alto del panel de las criaturas
function FarmUI.MobPanelHeight(model)
  return PANEL_BAND + 2 + (#model.mobs == 0 and 22 or #model.mobs * PANEL_ROW) + 3
end

-- Las criaturas (o vetas y hierbas), en su panel en (x, top) y de ancho w; compact: en la
-- columna de la derecha. Devuelve dónde acaba
local function PaintMobs(d, model, x, top, w, compact)
  local p = d.mobPanel
  p:SetWidth(w)
  p.width = w
  p:ClearAllPoints()
  p:SetPoint("TOPLEFT", d, "TOPLEFT", x, -top)
  p:Show()
  d.mobsCompact = compact
  d.mobTitle:SetText(string.format(model.spawnKind == "obj" and L["Vetas y hierbas (%d)"]
    or model.spawnKind == "npc" and L["Bichos que despojas (%d)"]
    or model.spawnKind == "pool" and L["Bancos de pesca (%d)"] or L["Dónde salen (%d)"], #model.mobs))
  local y = PANEL_BAND + 2
  d.mobNote:ClearAllPoints()
  if #model.mobs == 0 then
    d.mobNote:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -(y + 4))
    d.mobNote:SetPoint("RIGHT", p, "RIGHT", -8, 0)
    d.mobNote:SetText(model.listNote or L["Sin datos de dónde sale lo que cae aquí."])
    d.mobNote:Show()
    y = y + 22
  else
    d.mobNote:Hide()
  end
  local rw = w - 2
  local cols, iconsX, nIcons = FarmUI.MobCols(rw, compact)
  for i, mob in ipairs(model.mobs) do
    local row = PanelRow(p, d.mobRows, i, y, PANEL_ROW)
    PlaceCols(row, cols)
    row.icon:SetTexture(DOT)
    row.icon:SetTexCoord(0, 1, 0, 1)
    row.icon:SetSize(12, 12)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", row, "LEFT", 9, 0)
    row.edge:Hide()
    row.bar:Hide()
    -- (sin sitios en el mapa, la marca apagada)
    row.icon:SetVertexColor(mob.color[1], mob.color[2], mob.color[3], #mob.points > 0 and 1 or 0.3)
    row.icon:Show()
    row.cols[1]:SetText(mob.name)
    row.cols[2]:SetText(mob.minLevel > 0 and string.format("%d-%d", mob.minLevel, math.max(mob.minLevel, mob.maxLevel)) or "")
    row.cols[3]:SetText(mob.kills and string.format(L["%d despojos"], mob.kills)
      or mob.perHour and FarmUI.RateText(mob.perHour) or "")
    row.iconEdges = row.iconEdges or {}
    for k = 1, MOB_ITEMS do
      local ic, edge = row.icons[k], row.iconEdges[k]
      if not ic then
        edge = row:CreateTexture(nil, "BORDER")
        edge:SetSize(16, 16)
        ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(14, 14)
        ic:SetPoint("CENTER", edge, "CENTER", 0, 0)
        ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.icons[k], row.iconEdges[k] = ic, edge
      end
      edge:ClearAllPoints()
      edge:SetPoint("LEFT", row, "LEFT", iconsX + (k - 1) * 17, 0)
      local itemID = k <= nIcons and mob.items[k]
      if itemID then
        ic:SetTexture(ItemIcon(itemID))
        ic:Show()
        QualityEdge(edge, itemID)
      else
        ic:Hide()
        edge:Hide()
      end
    end
    -- (con el ratón en la fila, sus pines resaltan y los de los demás se apagan)
    local tip = MobTooltip(mob)
    row.mob = mob
    row.tooltip = function(self)
      FarmUI.FocusMob(d, mob)
      tip(self)
    end
    row.onLeave = function() FarmUI.FocusMob(d, nil) end
    row:Show()
    y = y + PANEL_ROW
  end
  for i = #model.mobs + 1, #d.mobRows do
    d.mobRows[i].mob = nil
    d.mobRows[i]:Hide()
  end
  p:SetHeight(y + 3)
  return top + y + 3
end

-- Columnas de la tabla del visor (farm-detail-runs; farm-run-totals): objeto, cantidad de toda la
-- sesión, por hora y lo que vale esa cantidad

-- Una muestra en texto: el día (UTC, sin hora)
function FarmUI.SampleDay(day)
  return date and date("!%d/%m/%Y", day) or tostring(day)
end

-- La etiqueta de una casilla, sin cortarse: «nombre · día» en una línea si cabe en `room`; si
-- no, en dos (el día debajo; sin día, el nombre partido). Devuelve cuántas líneas ocupa.
-- (Lo que mide entera, aunque se corte; por si un cliente no la tiene, GetStringWidth)
local function FullWidth(fs)
  return tonumber(fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
end
function FarmUI.FitTileLabel(fs, name, day, room)
  fs:SetWordWrap(false)
  fs:SetText(day and (name .. ES.SEP .. day) or name)
  if FullWidth(fs) <= room then return 1 end
  fs:SetWordWrap(true)
  if day then
    fs:SetText(name .. "\n" .. day)
  else
    -- Sin día: partido por el espacio que deja las dos mitades más parejas
    local best, cut = math.huge, nil
    for i in name:gmatch("() ") do
      local long = math.max(#name:sub(1, i - 1), #name:sub(i + 1))
      if long < best then best, cut = long, i end
    end
    fs:SetText(cut and (name:sub(1, cut - 1) .. "\n" .. name:sub(cut + 1)) or name)
  end
  return 2
end

-- Las notas grises del mejor farmeo (farm-best-run-medal): «día · hoy X/h» en una línea si cabe
-- en `room`; si no, el día y debajo el primer «hoy» de `nows` que quepa (si ninguno, el último,
-- en las líneas que ocupe). Sin `nows`, solo el día. Devuelve cuántas líneas ocupa: nunca se corta
function FarmUI.FitTileNote(fs, day, nows, room)
  local first = nows and nows[1]
  fs:SetWordWrap(false)
  fs:SetText(first and (day .. ES.SEP .. first) or day)
  if not first or FullWidth(fs) <= room then return 1 end
  local pick
  for _, t in ipairs(nows) do
    pick = t
    fs:SetText(t)
    if FullWidth(fs) <= room then break end
  end
  local extra = math.max(0, math.ceil(FullWidth(fs) / room) - 1)
  fs:SetWordWrap(true)
  fs:SetText(day .. "\n" .. pick)
  return 2 + extra
end

-- La línea de datos de un farmeo del visor: día · Nv L · duración · oro por hora
function FarmUI.RunInfo(r)
  local parts = {}
  -- (farm-filters) primero quién lo firma: icono y nombre de su clase y el del personaje
  local sign = FarmUI.RunSignature(r)
  if sign then parts[1] = sign end
  parts[#parts + 1] = FarmUI.SampleDay(r.day)
  -- (tus sesiones de antes pueden no saber el nivel)
  if (tonumber(r.level) or 0) >= 1 then parts[#parts + 1] = string.format(L["Nv %s"], tostring(r.level)) end
  parts[#parts + 1] = Span(r.seconds)
  parts[#parts + 1] = PerHourText(r.perHour)
  -- Lo que ganó su día, si el archivo lo trae (farm-best-run-then)
  if r.perHourThen then parts[#parts + 1] = string.format(L["ese día %s"], PerHourText(r.perHourThen)) end
  -- Los bichos que mató, en los farmeos de bichos que lo saben (farm-kill-counts)
  local kills = FarmUI.KillsText(r.killed, r.seconds)
  if kills then parts[#parts + 1] = kills end
  local text = table.concat(parts, GREY .. ES.SEP .. "|r")
  if r.outlier then text = text .. GREY .. ES.SEP .. L["fuera de lo normal"] .. "|r" end
  return text
end

-- Las filas de la tabla de un farmeo: sus objetos (los raros, marcados) y el dinero suelto
-- si lo hay. Cada una { itemID (nil en el dinero), count, perHour, value, worth, rare }; el
-- dinero: { money = true, value = cobre por hora, worth = cobre total }
function FarmUI.RunLoot(r)
  local out = {}
  for _, it in ipairs(r.items) do out[#out + 1] = it end
  if (r.moneyPerHour or 0) > 0 then out[#out + 1] = { money = true, value = r.moneyPerHour, worth = r.money } end
  return out
end

-- (farm-run-total, Bruno 12-20) Lo que ganó un farmeo en total (cobre): las monedas más lo que
-- vale todo lo que cayó (el `worth` de cada objeto). El mismo que la web (runTotal)
function FarmUI.RunTotal(r)
  local total = tonumber(r.money) or 0
  for _, it in ipairs(r.items or {}) do
    local w = tonumber(it.worth) or 0
    if w > 0 then total = total + w end
  end
  return math.floor(total + 0.5)
end

-- La ayuda de «Monedas recogidas» (farm-run-total)
local function MoneyTip(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(L["Monedas recogidas"])
  GameTooltip:AddLine(L["Las monedas que soltaron los bichos y los cofres"], 1, 1, 1, true)
  GameTooltip:Show()
end

-- Una cantidad de la tabla del visor: entera, con separador de miles si lo hay
local function CountText(n)
  n = math.floor((n or 0) + 0.5)
  return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-- «Borrar» del visor (tus runs, farm-mine-like-spots): el primer clic pide confirmar; el segundo
-- borra la sesión y el visor se queda en el mismo sitio (o en el último, si era el último)
function FarmUI.DeleteRun(button)
  local id = button and button.sessionID
  if not id then return false end
  if button.armed ~= id then
    button.armed = id
    ES:RenderFarm()
    return false
  end
  button.armed = nil
  local ok = Farm.Delete(id)
  ES:RenderFarm()
  return ok
end

-- «Borrar» de tu farmeo `r` (Mis farmeos), con el punto `point` en el mismo de `host` (+x, +y);
-- sin `r` o si no es tuyo, escondido
local function PlaceDelete(d, r, host, point, x, y)
  local del = d.runDelete
  local id = r and r.sessionID
  if del.armed ~= id then del.armed = nil end
  del.sessionID = id
  del:SetText(del.armed and L["¿Seguro? Pulsa otra vez"] or L["Borrar"])
  ES.UI.FitButton(del, 70, 190)
  del:ClearAllPoints()
  if id then del:SetPoint(point, host, point, x, y) end
  del:SetShown(id ~= nil)
end

-- La barra de los farmeos (elevate-farm-ui; Bruno 12-16: «Lo que cae» se queda siempre arriba y
-- los farmeos van debajo), en `y`: ‹ «Farmeo i de N» ›, la copa del mejor y el orden. Con un
-- solo farmeo, sin flechas ni orden. Sin muestras, nada. Devuelve dónde acaba
local function PaintRunBar(d, model, y)
  local s = model.samples
  if not s then
    d.runBar:Hide()
    return y
  end
  local bar = d.runBar
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  bar:Show()
  local many = s.total > 1
  d.runTitle:SetText(string.format(L["Farmeo %d de %d"], s.index, s.total))
  d.runPrev:SetShown(many)
  d.runNext:SetShown(many)
  d.runPrev:SetEnabled(s.index > 1)
  d.runNext:SetEnabled(s.index < s.total)
  d.runTitle:ClearAllPoints()
  if many then d.runTitle:SetPoint("LEFT", d.runPrev, "RIGHT", 8, 0) else d.runTitle:SetPoint("LEFT", bar, "LEFT", 2, 0) end
  d.runBest:ClearAllPoints()
  d.runBest:SetPoint("LEFT", many and d.runNext or d.runTitle, "RIGHT", 10, 0)
  d.runBest:SetShown((s.run.best and many) and true or false)
  d.sortGold:SetShown(many)
  d.sortDate:SetShown(many)
  d.sortGold:SetEnabled(s.order ~= "gold")
  d.sortDate:SetEnabled(s.order ~= "date")
  return y + RUN_BAR_H + 6
end

-- La tabla de un farmeo (farm-detail-runs), en `y` y a todo el ancho, debajo de su barra: su
-- línea de datos y lo que cayó en él. Devuelve dónde acaba
local function PaintRuns(d, model, y, pending)
  local s = model.samples
  local box = d.runBox
  box:ClearAllPoints()
  box:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  local r = s.run
  PlaceDelete(d, r, box, "TOPRIGHT", -8, -5)
  d.runInfo:SetText(FarmUI.RunInfo(r))
  -- La tabla: cabecera y una fila por objeto, con las cifras donde las de «Lo que cae»
  local rw = ES.UI.WideWidth() - 8
  local cols = FarmUI.RunCols(rw)
  local inner = 30
  local head = DetailRow(box, d.runHead, 1)
  head:SetSize(rw, PANEL_HEAD)
  head:ClearAllPoints()
  head:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -inner)
  PlaceCols(head, cols)
  head.icon:Hide()
  local names = { L["Objeto"], L["Cantidad"], L["/h"], L["Valor"], nil, L["Precio"] }
  for c, fs in ipairs(head.cols) do fs:SetText(names[c] and (GOLD .. names[c] .. "|r") or "") end
  head:Show()
  inner = inner + PANEL_HEAD
  local rows = FarmUI.RunLoot(r)
  for i, it in ipairs(rows) do
    local row = DetailRow(box, d.runRows, i)
    row:SetSize(rw, PANEL_ROW)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -inner)
    PlaceCols(row, cols)
    if it.money then
      row.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
      row.cols[1]:SetText(L["Monedas recogidas"])
      row.cols[2]:SetText("")
      row.cols[3]:SetWidth(FarmUI.RunMoneyRateW(cols))
      row.cols[3]:SetText(MoneyNum(it.value))
      row.cols[6]:SetText("")
      row.itemID = nil
      row.tooltip = MoneyTip
    else
      local name, _, missing = ES.UI.ItemLabel(it.itemID, "#" .. it.itemID)
      if missing then pending[#pending + 1] = it.itemID end
      row.icon:SetTexture(ItemIcon(it.itemID))
      row.cols[1]:SetText(FarmUI.ItemTags(name, it.itemID, it.rare))
      row.cols[2]:SetText(CountText(it.count))
      row.cols[3]:SetText(FarmUI.RateNum(it.perHour))
      -- (farm-unit-price) lo que vale cada una (lo de toda la sesión entre la cantidad)
      row.cols[6]:SetText(((it.worth or 0) > 0 and (it.count or 0) > 0) and MoneyNum(it.worth / it.count) or (GREY .. "—|r"))
      row.itemID, row.perHour, row.value = it.itemID, it.perHour, it.value
      row.tooltip = ItemTip
    end
    -- Lo que vale la cantidad de toda la sesión (farm-run-totals); sin precio, «—»
    row.cols[4]:SetText((it.worth or 0) > 0 and (ES.Money(math.floor(it.worth + 0.5)))
      or (GREY .. "—|r"))
    row.icon:Show()
    row:Show()
    inner = inner + PANEL_ROW
  end
  for i = #rows + 1, #d.runRows do
    d.runRows[i].itemID = nil
    d.runRows[i]:Hide()
  end
  -- (farm-run-total, Bruno 12-20) «Total» al final: el oro por hora del farmeo (el de su línea)
  -- y lo que ganó en total, en dorado y con una raya encima. Sin filas, nada
  d.runTotals = d.runTotals or {}
  local total = DetailRow(box, d.runTotals, 1)
  if #rows > 0 then
    total:SetSize(rw, PANEL_ROW)
    total:ClearAllPoints()
    total:SetPoint("TOPLEFT", box, "TOPLEFT", 4, -inner)
    PlaceCols(total, cols)
    total.icon:Hide()
    total.bg:SetColorTexture(1, 1, 1, 0)
    if not total.line then
      total.line = total:CreateTexture(nil, "BORDER")
      total.line:SetHeight(1)
      total.line:SetColorTexture(0.79, 0.64, 0.29, 0.5)
      total.line:SetPoint("TOPLEFT", total, "TOPLEFT", 0, 0)
      total.line:SetPoint("TOPRIGHT", total, "TOPRIGHT", 0, 0)
    end
    total.cols[1]:SetText(GOLD .. L["Total"] .. "|r")
    total.cols[2]:SetText("")
    total.cols[3]:SetWidth(FarmUI.RunMoneyRateW(cols))
    total.cols[3]:SetText(MoneyNum(r.perHour))
    total.cols[4]:SetText(ES.Money(FarmUI.RunTotal(r)))
    total.cols[6]:SetText("")
    total.itemID = nil
    total.tooltip = nil
    total:Show()
    inner = inner + PANEL_ROW
  else
    total:Hide()
  end
  if #rows == 0 then head:Hide() end
  inner = inner + 6
  box:SetHeight(inner)
  box:Show()
  return y + inner
end

-- La nota del admin del spot (farm-spot-note), bajo las cifras de la derecha y con la
-- misma cita entre comillas que la ruta. Devuelve dónde acaba la columna de la derecha
local function PaintNote(d, model, figH)
  ES.UI.RenderLines(d.noteView, model.note and { { quote = model.note } } or {})
  if not model.note then
    d.noteHost:Hide()
    return figH
  end
  d.noteHost:ClearAllPoints()
  d.noteHost:SetPoint("TOPLEFT", d, "TOPLEFT", d.figX, -(figH + 8))
  d.noteHost:Show()
  return figH + 8 + (tonumber(d.noteHost:GetHeight()) or 0)
end

-- La cabecera del detalle (farm-detail-like-card): iconos, título y, en fila detrás, las etiquetas
-- que lleva su tarjeta y «N farmeos». Lo que no toca, escondido
function FarmUI.PaintDetailHead(d, model)
  local spot = model.spot
  local acts = FarmUI.CardActs({ mapID = model.mapID, activity = model.activity, also = spot.also })
  local last = d.actIcons[1].bg
  for i, slot in ipairs(d.actIcons) do
    if acts[i] then
      slot.icon:SetTexture(ACTIVITY_ICON[acts[i]] or ICON)
      slot.bg:Show()
      slot.icon:Show()
      last = slot.bg
    else
      slot.bg:Hide()
      slot.icon:Hide()
    end
  end
  -- Los nombres de las actividades, en el tooltip de los iconos: el título es solo la zona (Bruno
  -- 12-15: «repetimos el icono de skinning y la palabra skinning cuando no hace falta»)
  d.actHit:SetWidth(math.min(#acts, #d.actIcons) * (ACT_SIZE + 4) - 4)
  d.actHit.text = FarmUI.ActivitiesName(spot)
  d.title:ClearAllPoints()
  d.title:SetPoint("LEFT", last, "RIGHT", 8, 0)
  d.title:SetText(model.zone)
  local wanted = FarmUI.WantedTag(spot)
  local texts = {
    { d.badges.dungeon, model.dungeon and L["Mazmorra"] or nil }, -- (farm-dungeons)
    { d.badges.week, model.weekly and L["de la semana"] or nil },
    { d.badges.wanted, wanted and L["Se busca"] or nil },
    { d.badges.level, FarmUI.CardLevel(spot.community) },
    { d.badges.here, model.here and L["Estás aquí"] or nil },
  }
  local anchor, gap = d.title, 12
  for _, t in ipairs(texts) do
    local b = t[1]
    FarmUI.SetBadge(b, t[2])
    b:ClearAllPoints()
    if t[2] then
      b:SetPoint("LEFT", anchor, "RIGHT", gap, 0)
      anchor, gap = b, 6
    end
  end
  d.tags:ClearAllPoints()
  d.tags:SetPoint("LEFT", anchor, "RIGHT", anchor == d.title and 12 or 10, 0)
  d.tags:SetText(model.popular ~= nil and FarmUI.FarmCount(spot.community) or "")
end

-- Pinta la vista de detalle y devuelve su alto y los objetos que faltan por cargar
local function RenderDetail(page, model)
  local d = page.detail or CreateDetail(page)
  d.model = model
  -- (al ancho de la ventana: el mapa mide lo mismo; las cifras y las tablas, lo que quede)
  local W = ES.UI.WideWidth()
  d:SetWidth(W)
  d.runBox:SetWidth(W)
  d.runBar:SetWidth(W)
  d.noteView.width = W - d.figX
  FarmUI.PaintDetailHead(d, model)
  -- (los farmeos, antes del mapa y de las cifras: el mapa enseña las muertes del farmeo del
  -- visor, farm-run-kill-map; las casillas usan el mejor y «Lo normal»)
  model.samples = FarmUI.Samples(model.spot)
  FarmUI.ApplyRunKills(model)
  PaintDetailMap(d, model)
  local figH = PaintFigures(d, model)
  figH = PaintNote(d, model, figH)
  -- Junto al mapa (elevate-farm-ui): las cifras, la nota y, si caben enteras sin pasar del
  -- mapa, las criaturas. La tabla ya no va aquí: a todo el ancho, debajo
  local mapBottom = HEAD_H + 8 + MAP_H + 8
  local colY = figH
  local colW = ES.UI.WideWidth() - d.figX - 4
  local mobsInCol = colY + 8 + FarmUI.MobPanelHeight(model) <= mapBottom
  if mobsInCol then colY = PaintMobs(d, model, d.figX, colY + 8, colW, true) end
  local y = math.max(mapBottom, colY) + 14
  -- Debajo del mapa, a todo el ancho: «Lo que cae», siempre; debajo, los farmeos uno a uno con
  -- sus flechas (Bruno 12-16: al pasar de farmeo no se quita la tabla que estabas viendo). Luego
  -- las criaturas, si no cupieron a la derecha
  local pending
  y, pending = PaintLoot(d, model, y)
  if model.samples then
    y = PaintRunBar(d, model, y + 14)
    y = PaintRuns(d, model, y, pending)
  else
    d.runBar:Hide()
    d.runBox:Hide()
    d.runDelete:Hide()
  end
  if not mobsInCol then y = PaintMobs(d, model, 0, y + 14, ES.UI.WideWidth(), false) end
  -- Tus sesiones allí
  local lines = {}
  -- (lo tuyo solo: ya están en el visor, con «Borrar»; farm-mine-like-spots)
  if model.spot.own and model.source == "both" then lines = FarmUI.SessionLines(model.spot) end
  d.listHost:ClearAllPoints()
  d.listHost:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -(y + 12))
  ES.UI.RenderLines(d.listView, lines)
  local listH = #lines > 0 and (tonumber(d.listHost:GetHeight()) or 0) or 0
  if listH > 0 then y = y + 12 + listH end
  d:SetHeight(y)
  d:Show()
  if d.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then d:SetPropagateKeyboardInput(true) end
  return y, pending
end

function ES:CreateFarmPage(page)
  -- Sin la franja de cifras de arriba (remove-farm-stats-strip): solo la línea de aviso y las tarjetas
  ES.UI.ListPage(page, L["Farmeo"], ICON, {})
  page.subtitle:SetText(L["Los spots de farmeo: dónde farmear, cuánto rinde y lo que cae."])
  -- (farm-scroll-stalls) La rueda, sin UpdateScrollChildRect: ese recálculo mide todo lo que hay dentro
  -- (en el detalle, cientos de pines) con cada golpe, varias veces por fotograma si se gira deprisa. Aquí
  -- el alto se sabe: el que da el pintado (page.contentHeight)
  local scroll = page.listScroll
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local range = math.max(0, (page.contentHeight or 0) - (tonumber(self:GetHeight()) or 0))
    local cur = tonumber(self:GetVerticalScroll()) or 0
    local to = math.max(0, math.min(range, cur - delta * 40))
    if to ~= cur then self:SetVerticalScroll(to) end
  end)
  scroll:HookScript("OnVerticalScroll", function() FarmUI.OnScroll(page) end)
  scroll:HookScript("OnSizeChanged", function() FarmUI.OnScroll(page) end)
  -- Sin la app, «Spots de farmeo: disponibles con la app» se pulsa y da el enlace para descargarla
  -- (farm-app-note-clickable; ES.RenderFarm lo enseña solo entonces). Sin membresía ni pagos
  local hit = CreateFrame("Button", nil, page)
  page.statusHit = hit
  hit:SetAllPoints(page.status)
  -- (farm-more-on-web) Con solo los de la semana, «Hay muchos más en la web» da el enlace de /farms
  hit:SetScript("OnClick", function(self) GameTooltip:Hide() ES:ShowReportDialog(self.kind or "app") end)
  hit:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    if self.kind == "farms" then
      GameTooltip:AddLine(L["Spots de farmeo"])
      GameTooltip:AddLine(L["Clic: el enlace para verlos en la web."], 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine(L["App de Crafter's Journal"])
      GameTooltip:AddLine(L["Clic: el enlace para descargarla."], 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  hit:Hide()
  -- El único botón: abre (o cierra) el panel de sesión, el que graba. Dice lo que hace:
  -- «¡A farmear!» con el panel oculto, «Ocultar panel» con él a la vista
  -- (farm-panel-discoverable: FarmUI.UpdatePanelButton)
  page.panel = page.action
  page.panel:SetScript("OnClick", function() FarmUI.TogglePanel() end)
  page.panel:Show()
  page.Render = function() ES:RenderFarm() end
  -- (pulsar la pestaña con la vista de detalle abierta: vuelve a las tarjetas)
  page.onReselect = function() FarmUI.CloseDetail() end
  -- La primera vez que se entra, el panel se abre solo (FarmUI.FirstVisit)
  page:SetScript("OnShow", function()
    FarmUI.FirstVisit()
    page.Render()
  end)
  self.farmPage = page
  FarmUI.UpdatePanelButton()
end

-- El botón de la pestaña: «¡A farmear!» con el panel oculto, «Ocultar panel» con él a la
-- vista (abierto o plegado). Lo llaman ShowPanel y HidePanel, así vale abra o cierre quien sea
function FarmUI.UpdatePanelButton()
  local b = ES.farmPage and ES.farmPage.panel
  if not b then return end
  b:SetText(FarmUI.PanelShown() and L["Ocultar panel"] or L["¡A farmear!"])
  local fs = b.GetFontString and b:GetFontString()
  local w = fs and tonumber(fs:GetStringWidth()) or 0
  b:SetWidth(math.max(110, math.floor(w + 30)))
end

-- (farm-perf) Todo el pintado en un lote: el archivo de la comunidad se lee una vez (FarmData.Batch)
local RenderFarmNow
function ES:RenderFarm()
  local page = self.farmPage
  if not page or not page:IsVisible() then return end
  return FarmData.Batch(RenderFarmNow, page)
end

RenderFarmNow = function(page)
  local mine = view.mode == "mine"
  local spots = FarmUI.Spots()
  -- (farm-perf) la vista que se ve ya está calculada: no se repite para su contador
  local counts = { spots = mine and #FarmUI.Spots("spots") or #spots, mine = mine and #spots or #FarmUI.Spots("mine") }
  -- La línea de estado: los avisos de la comunidad (en Spots de farmeo) o los precios
  local notice = not mine and FarmUI.CommunityNotice()
  -- Sin la app, el aviso se pulsa: la ventana con el enlace para descargarla
  -- (y con solo los de la semana, el enlace de la web: farm-more-on-web)
  local data = FarmData.Read()
  page.statusHit.kind = data.state == "none" and "app" or (data.state == "list" and (data.more or 0) > 0) and "farms" or nil
  page.statusHit:SetShown(notice and page.statusHit.kind ~= nil or false)
  local scan = ES:CurrentScan()
  if notice then
    page.status:SetText(notice)
  elseif not scan then
    page.status:SetText(ORANGE .. L["Sin escaneo de la AH: el botín cuenta a precio de vendedor."] .. "|r")
  else
    page.status:SetText(GREY .. L["Con los precios de tu último escaneo."] .. "|r")
  end
  page.empty:SetText("")
  -- Las tarjetas o, con una elegida, su vista de detalle
  local model = view.detail and FarmUI.Detail(view.detail, view.mode)
  if view.detail and not model then view.detail = nil end -- (ya no está: borrada)
  local height, pending
  if model then
    if page.dash then page.dash:Hide() end
    height, pending = RenderDetail(page, model)
  else
    if page.detail then page.detail:Hide() end
    height, pending = RenderDash(page, spots, counts)
    page.dash:Show()
  end
  page.content:SetWidth(ES.UI.WideWidth())
  page.contentHeight = math.max(1, height)
  page.content:SetHeight(page.contentHeight)
  if page.listScroll.UpdateScrollChildRect then page.listScroll:UpdateScrollChildRect() end
  -- (los objetos que faltaban por cargar, de las tarjetas: su llegada repinta)
  local waiting = {}
  for _, id in ipairs(pending) do waiting[id] = true end
  page.pendingItemIDs = waiting
  page.pendingItems = next(waiting) ~= nil
end

---------------------------------------------------------------------------
-- Panel de sesión (el widget de farmeo, /cj farm): el del Farm Logger, que adapta el
-- panel de FishLog (de Vystery, licencia MIT: NOTICE-FishLog.txt). La ventana de
-- Blizzard con retrato (una bolsa) y las mismas medidas:
--   PortraitFrameTemplate
--     zona, a la derecha del retrato ...................... cronómetro
--     oro por hora (grande) ........................ bichos (X/h)
--     la barra de la hora
--     lista del botín en el Inset: icono + nombre | xN | valor (v = vendedor); al final, el dinero suelto
--     [Parar] [Pausa] [Reiniciar] [Zonas]
-- La ventana crece con la lista (hasta PANEL_ROWS filas; con más, rueda del ratón).
-- Clic derecho en un objeto: contarlo al precio del vendedor o al de la AH (Farm.lua,
-- TogglePriceSource). Zonas abre la pestaña Farmeo. La flecha junto a la ✕ lo pliega
-- en una barra de una línea: tiempo, total farmeado y oro por hora.
-- Lo suyo se guarda en ES.db.farmPanel = { point, relPoint, x, y (sitio del panel),
-- shown, collapsed, mini = { x, y } (esquina de arriba a la derecha de la barra) }
---------------------------------------------------------------------------
local panel, mini

-- Los botones de la sesión del panel
-- Al parar una sesión guardada sin la app: una línea en el panel, «Compártela: instala
-- la app de Crafter's Journal», que abre la ventana con la dirección de la descarga (el
-- aviso de la app de la cabecera, HeaderUI.lua). Solo hasta empezar otra sesión, y nunca
-- con la app ni con «No volver a mostrar» (ES:AppPromoOn). Sin membresía ni pagos
FarmUI.appNudge = false
function FarmUI.ShowAppNudge()
  if Farm.Current() then FarmUI.appNudge = false end -- (otra sesión, empezada desde donde sea)
  return FarmUI.appNudge and ES.AppPromoOn ~= nil and ES:AppPromoOn() or false
end

local function StartStop()
  FarmUI.HideTip()
  if Farm.Current() then
    local saved = Farm.Stop()
    if not saved then ES:Print(L["Sesión de farmeo sin botín: no se guarda."]) end
    FarmUI.appNudge = saved ~= nil
    FarmUI.RenderPanel() -- (Farm.Stop ya lo repintó, antes de saber esto)
  else
    FarmUI.appNudge = false
    Farm.Start()
  end
end

local WIDTH = 290
local PAD = 12            -- todo a PAD de los dos bordes
local TOP = 30            -- primera línea bajo la barra de título
local PORTRAIT_W = 64     -- lo que va a la derecha del retrato empieza aquí
local TILE_H, TILE_GAP = 34, 8
local SECTION_GAP = 8
local ROW_H, LINE_H = 18, 14
local BUTTON_H = 22
local INSET_PAD = 5
local GOLD_H = 24             -- la cifra grande del oro por hora del panel
local PROGRESS_H = 8      -- la barra hacia los 60 min (farm-hour-progress)
local COUNT_W, VALUE_W = 30, 76
local PANEL_ROWS = 10
local MINI_H, MINI_GAP = 28, 14  -- barra plegada: alto y hueco entre tiempo, valor y oro/hora
local ARROW = 20                 -- botón de la flecha (plegar / desplegar)
local BAG_ICON = "Interface\\Icons\\INV_Misc_Bag_10"
FarmUI.PANEL_ROWS = PANEL_ROWS

local function PanelDB()
  if type(ES.db.farmPanel) ~= "table" then ES.db.farmPanel = {} end
  return ES.db.farmPanel
end

local function Text(parent, font, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

-- Una plantilla de Blizzard, o un marco normal si este cliente no la tiene
local function TemplateFrame(kind, parent, template)
  local ok, f = pcall(CreateFrame, kind, nil, parent, template)
  if ok and type(f) == "table" then return f end
  return CreateFrame(kind, nil, parent)
end

local function TrySetFont(fs, font)
  if _G[font] then pcall(fs.SetFontObject, fs, font) end
end

local function Atlas(tex, atlas, r, g, b, a)
  if not (tex.SetAtlas and pcall(tex.SetAtlas, tex, atlas)) then tex:SetColorTexture(r, g, b, a) end
end

-- Dónde estás: "Zona - Subzona"
local function Location()
  local _, zone = Farm.PlayerMap()
  zone = (GetRealZoneText and GetRealZoneText()) or zone or ""
  local sub = GetSubZoneText and GetSubZoneText() or ""
  if type(sub) == "string" and sub ~= "" and sub ~= zone then return zone .. " - " .. sub end
  return zone
end

-- Valor de una fila: la v gris si cuenta al precio del vendedor
local function ValueText(it)
  return ES.Money(math.floor(it.value + 0.5)) .. ((it.source == "vendor" and it.value > 0) and (GREY .. " v|r") or "")
end
FarmUI.ValueText = ValueText

local function SavePanelPosition()
  local point, _, relPoint, x, y = panel:GetPoint(1)
  local db = PanelDB()
  db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
end

local function PlacePanel()
  local db = PanelDB()
  panel:ClearAllPoints()
  if type(db.point) == "string" and type(db.x) == "number" and type(db.y) == "number" then
    panel:SetPoint(db.point, UIParent, type(db.relPoint) == "string" and db.relPoint or db.point, db.x, db.y)
  else
    panel:SetPoint("RIGHT", UIParent, "RIGHT", -120, 60)
  end
end

-- Esquina de arriba a la derecha de un marco, en coordenadas de la pantalla
local function TopRight(f)
  return tonumber(f:GetRight()), tonumber(f:GetTop())
end

-- Pone la esquina de arriba a la derecha de `f` en (x, y)
local function PlaceTopRight(f, x, y)
  if not (x and y) then return end
  f:ClearAllPoints()
  f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", x, y)
end

-- Tooltip de un objeto: el del juego, los dos precios y qué hace el clic derecho
local function ItemTooltip(row, itemID)
  local _, _, ah, vendor = Farm.ItemValue(itemID)
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink("item:" .. itemID)
  -- Una caja (container-contents-value): cuenta lo que trae, no su precio
  if FarmUI.ContentsTip(itemID) then
    GameTooltip:Show()
    return
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(L["AH (tu último escaneo)"], ah > 0 and ES.Money(ah) or L["sin precio"], 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(L["Vendedor"], vendor > 0 and ES.Money(vendor) or L["sin precio"], 1, 0.82, 0, 1, 1, 1)
  local to = Farm.OtherSource(itemID)
  if to then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(to == "vendor" and L["Clic derecho: contar al precio del vendedor"]
      or L["Clic derecho: contar al precio de la AH"], 0.4, 0.8, 1)
  end
  GameTooltip:Show()
end

-- Una fila de la lista: icono + nombre y, a la derecha, cantidad y valor
local function Row(parent)
  local row = CreateFrame("Button", nil, parent)
  row:SetHeight(ROW_H)
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  Atlas(hl, "auctionhouse-ui-row-highlight", 1, 1, 1, 0.08)
  -- HIGHLIGHT se pinta encima del texto: sumado (ADD) no lo tapa
  if hl.SetBlendMode then pcall(hl.SetBlendMode, hl, "ADD") end
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.icon:SetPoint("LEFT", 2, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.value = Text(row, "GameFontHighlightSmall", "RIGHT")
  row.value:SetPoint("RIGHT", -4, 0)
  row.value:SetWidth(VALUE_W)
  row.count = Text(row, "GameFontDisableSmall", "RIGHT")
  row.count:SetPoint("RIGHT", row.value, "LEFT", -6, 0)
  row.count:SetWidth(COUNT_W)
  row.title = Text(row, "GameFontHighlightSmall", "LEFT")
  row.title:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
  row.title:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
  row:SetScript("OnEnter", function(self) if self.itemID then ItemTooltip(self, self.itemID) end end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Clic derecho: vendedor <-> AH
  row:SetScript("OnClick", function(self, button)
    if button == "RightButton" and self.itemID then
      Farm.TogglePriceSource(self.itemID)
      if GameTooltip:IsOwned(self) then ItemTooltip(self, self.itemID) end
    end
  end)
  return row
end

-- Los cuatro botones de abajo (Empezar, Pausa, Reiniciar, Zonas), cada uno del ancho de su texto
-- y el sitio que sobra repartido (fit-ui-texts: a partes iguales, «Zurücksetzen» no cabía y
-- «Zonas» iba sobrado). Sin poder medir el texto (pruebas), a partes iguales
function FarmUI.LayoutPanelButtons(p)
  -- (elevate-farm-ui) Empezar/Parar y Pausa se reparten el ancho; «...» (Reiniciar, Zonas), fijo
  -- (restore-farm-panel-stats) los tres a la vista, sin menú: Empezar/Terminar, Reiniciar, Zonas
  local list = { p.start, p.reset, p.zones }
  local total = WIDTH - 2 * PAD - 2 * 4
  local need, sum = {}, 0
  for i, b in ipairs(list) do
    need[i] = (tonumber(b.GetTextWidth and b:GetTextWidth()) or 0) + 14
    sum = sum + need[i]
  end
  local extra = (total - sum) / #list
  local used = 0
  for i, b in ipairs(list) do
    local w = i < #list and math.floor(need[i] + extra) or (total - used)
    b:SetWidth(w)
    used = used + w
  end
  return need, total
end

local function Stat(p, label)
  local tile = CreateFrame("Frame", nil, p)
  tile:SetHeight(TILE_H)
  tile.label = Text(tile, "GameFontNormalSmall", "LEFT")
  tile.label:SetPoint("TOPLEFT", 0, 0)
  tile.label:SetPoint("RIGHT", 0, 0)
  tile.label:SetText(label)
  tile.value = Text(tile, "GameFontHighlightLarge", "LEFT")
  tile.value:SetPoint("BOTTOMLEFT", 0, 0)
  tile.note = Text(tile, "GameFontDisableSmall", "LEFT")
  tile.note:SetPoint("LEFT", tile.value, "RIGHT", 4, -1)
  tile.note:SetPoint("RIGHT", 0, 0)
  return tile
end

-- Flechita blanca: "Down" pliega, "Up" despliega. El dibujo de Arrow-Down-* está arriba
-- de su textura y el de Arrow-Up-* abajo: se compensa. Va al nivel de la ✕ para que la
-- barra del título no la tape
local function ArrowButton(parent, dir, tip, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(ARROW, ARROW)
  local close = rawget(parent, "CloseButton")
  local level = type(close) == "table" and tonumber(close:GetFrameLevel())
  b:SetFrameLevel(level or (tonumber(parent:GetFrameLevel()) or 0) + 5)
  local dy = dir == "Down" and -3 or 3
  local file = "Interface\\Buttons\\Arrow-" .. dir .. "-Up"
  local art = b:CreateTexture(nil, "OVERLAY")
  art:SetTexture(file)
  art:SetSize(14, 14)
  art:SetPoint("CENTER", 0, dy)
  art:SetDesaturated(true)
  art:SetVertexColor(1, 1, 1)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture(file)
  hl:SetAllPoints(art)
  hl:SetDesaturated(true)
  hl:SetBlendMode("ADD")
  -- Pulsado: un píxel más abajo
  b:SetScript("OnMouseDown", function() art:SetPoint("CENTER", 1, dy - 1) end)
  b:SetScript("OnMouseUp", function() art:SetPoint("CENTER", 0, dy) end)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(tip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

-- Repintar cada segundo mientras se ve (el cronómetro y lo de por hora)
local function EverySecond(f)
  local acc = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc < 1 then return end
    acc = 0
    if Farm.State() == "running" then FarmUI.RenderPanel() end
  end)
end

-- Ventana de Blizzard con retrato (la bolsa), título, ✕ e Inset. Si falta la
-- plantilla, otras parecidas; si no hay ninguna, un marco con borde
local function Window(title)
  local f
  for _, template in ipairs({ "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
    local ok, made = pcall(CreateFrame, "Frame", nil, UIParent, template)
    if ok and type(made) == "table" then f = made break end
  end
  f = f or CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  if type(rawget(f, "TitleText")) ~= "table" and type(rawget(f, "TitleContainer")) ~= "table" then
    f.TitleText = Text(f, "GameFontNormal", "CENTER")
    f.TitleText:SetPoint("TOP", 0, -6)
  end
  -- (lo de las plantillas, SetTitle y SetPortraitToAsset, va en el propio marco: Mixin)
  if type(rawget(f, "SetTitle")) == "function" then pcall(f.SetTitle, f, title) end
  if type(rawget(f, "TitleText")) == "table" then f.TitleText:SetText(title) end
  local tc = rawget(f, "TitleContainer")
  if type(tc) == "table" and type(rawget(tc, "TitleText")) == "table" then tc.TitleText:SetText(title) end
  if type(rawget(f, "CloseButton")) ~= "table" then
    f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.CloseButton:SetPoint("TOPRIGHT", 3, 3)
  end
  if type(rawget(f, "Inset")) ~= "table" then f.Inset = TemplateFrame("Frame", f, "InsetFrameTemplate") end
  local pc = rawget(f, "PortraitContainer")
  local portrait = (type(pc) == "table" and rawget(pc, "portrait")) or rawget(f, "portrait")
  if type(rawget(f, "SetPortraitToAsset")) == "function" then
    pcall(f.SetPortraitToAsset, f, BAG_ICON)
  elseif type(portrait) == "table" and SetPortraitToTexture then
    pcall(SetPortraitToTexture, portrait, BAG_ICON)
  end
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePanelPosition()
  end)
  return f
end

-- La ayuda del «?»: una línea por botón y otra de qué pasa con las sesiones. Nada de
-- membresía ni pagos dentro del addon (política de Blizzard: eso va en la web y la app)
function FarmUI.HelpLines()
  local function Name(s) return "|cffffd100" .. s .. "|r" end
  return {
    string.format(L["%s: apunta botín y oro mientras farmeas."], Name(L["Empezar"])),
    string.format(L["%s: descarta la sesión."], Name(L["Reiniciar"])),
    string.format(L["%s: lo que llevas en cada zona."], Name(L["Zonas"])),
    L["Las sesiones terminadas se guardan y la app las comparte."],
    L["Cada hora completa cuenta: la barra vuelve a empezar y suma x1, x2…"], -- (elevate-farm-ui)
  }
end

-- Hacia los 60 minutos (farm-hour-progress): con el tiempo grabado de la sesión (el del reloj,
-- sin pausas), { fill (0-1), done, text }. Los minutos que faltan, hacia arriba
FarmUI.COUNTS_AFTER = 3600
function FarmUI.HourProgress(seconds)
  seconds = math.max(0, tonumber(seconds) or 0)
  local total = FarmUI.COUNTS_AFTER
  -- (elevate-farm-ui, Bruno 12-16) Por vueltas: la barra se llena con los minutos de la hora en
  -- curso; al completarla vuelve a 0 y a la derecha sale «x1», luego «x2»…: las horas hechas
  local hours = math.floor(seconds / total)
  local into = seconds - hours * total
  local left = math.max(1, math.ceil((total - into) / 60))
  return { fill = into / total, done = hours >= 1, hours = hours, left = left,
    badge = hours >= 1 and ("x" .. hours) or nil,
    text = string.format(hours >= 1 and L["Faltan %d min para la siguiente hora"]
      or L["Faltan %d min para completar la hora"], left) }
end

local function HelpButton(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(ARROW, ARROW)
  local close = rawget(parent, "CloseButton")
  local level = type(close) == "table" and tonumber(close:GetFrameLevel())
  b:SetFrameLevel(level or (tonumber(parent:GetFrameLevel()) or 0) + 5)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.text:SetPoint("CENTER", 0, 0)
  b.text:SetText("?")
  b:SetScript("OnEnter", function(self)
    self.text:SetTextColor(1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(L["Sesión de farmeo"])
    for _, line in ipairs(FarmUI.HelpLines()) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    self.text:SetTextColor(1, 0.82, 0)
    GameTooltip:Hide()
  end)
  return b
end

-- El aviso de la primera vez: un bocadillo sobre Empezar con una flecha que lo señala y
-- su ✕. Se va con la ✕, al pulsar Empezar y al cerrar o plegar el panel. No se guarda
local TIP_W = 210
local function CreateTip(p)
  local t = TemplateFrame("Frame", p, "BackdropTemplate")
  t:SetWidth(TIP_W)
  t:SetFrameStrata("DIALOG")
  t:Hide()
  if t.SetBackdrop then
    t:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 16,
      insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    t:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
    t:SetBackdropBorderColor(1, 0.82, 0, 1)
  end
  t.text = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t.text:SetPoint("TOPLEFT", 10, -10)
  t.text:SetPoint("RIGHT", -24, 0)
  t.text:SetJustifyH("LEFT")
  t.text:SetWordWrap(true)
  t.close = CreateFrame("Button", nil, t, "UIPanelCloseButton")
  t.close:SetSize(22, 22)
  t.close:SetPoint("TOPRIGHT", 1, 1)
  t.close:SetScript("OnClick", function() t:Hide() end)
  -- La flecha, bajo el bocadillo y encima del centro de Empezar
  t.arrow = t:CreateTexture(nil, "OVERLAY")
  t.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  t.arrow:SetSize(22, 22)
  t.arrow:SetVertexColor(1, 0.82, 0)
  t.arrow:SetPoint("TOP", p.start, "TOP", 0, 20)
  t:SetPoint("BOTTOMLEFT", p.start, "TOPLEFT", -4, 16)
  return t
end

function FarmUI.Tip() return panel and panel.tip end

function FarmUI.ShowTip()
  if not (panel and panel:IsShown()) then return end
  panel.tip = panel.tip or CreateTip(panel)
  local t = panel.tip
  t.text:SetText(string.format(L["Pulsa %s cuando te pongas a farmear. Apunta lo que cae y tu oro por hora."],
    "|cffffd100" .. L["Empezar"] .. "|r"))
  local h = tonumber(t.text.GetStringHeight and t.text:GetStringHeight()) or 0
  t:SetHeight(math.max(h, 42) + 20)
  t:Show()
end

function FarmUI.HideTip()
  if panel and panel.tip then panel.tip:Hide() end
end

-- La línea de la hora y su barra, en `y` (más abajo dentro de una mazmorra: farm-dungeon-resets)
local function PlaceProgress(p, y)
  p.progressBadge:ClearAllPoints()
  p.progressBadge:SetPoint("TOPRIGHT", -PAD, y)
  p.progressText:ClearAllPoints()
  p.progressText:SetPoint("TOPLEFT", PAD, y)
  p.progressText:SetPoint("RIGHT", p.progressBadge, "LEFT", -6, 0)
  p.progressBg:ClearAllPoints()
  p.progressBg:SetPoint("TOPLEFT", PAD, y - LINE_H - 1)
end

-- La línea de la mazmorra (farm-dungeon-resets): «Reinicios 3 · Instancias 4/5» y, con el límite
-- lleno, «· libre en 12:30». nil fuera de mazmorra
function FarmUI.DungeonLine()
  local st = Farm.DungeonStatus()
  if not st then return nil end
  local text = string.format(L["Reinicios %d"], st.resets) .. ES.SEP .. string.format(L["Instancias %d/%d"], st.used, st.limit)
  if st.freeIn then
    text = text .. ES.SEP .. "|cffff6060" .. string.format(L["libre en %s"], Clock(st.freeIn)) .. "|r"
  end
  return text
end

local function CreatePanel()
  local p = Window(L["Sesión de farmeo"])
  p:SetSize(WIDTH, 300)
  p:Hide()
  p.CloseButton:SetScript("OnClick", function() FarmUI.HidePanel() end)

  -- (elevate-farm-ui, la maqueta de Bruno) Arriba la zona y, a la derecha, el reloj (verde en
  -- marcha, dorado en pausa); debajo, el oro por hora en grande con los bichos a la derecha;
  -- luego la barra de la hora y la lista
  p.clock = Text(p, "GameFontHighlight", "RIGHT")
  p.clock:SetPoint("TOPRIGHT", -PAD, -TOP)
  p.zone = Text(p, "GameFontNormal", "LEFT")
  p.zone:SetPoint("TOPLEFT", PORTRAIT_W, -TOP)
  p.zone:SetPoint("RIGHT", p.clock, "LEFT", -6, 0)
  if p.zone.SetWordWrap then p.zone:SetWordWrap(false) end
  -- (sin sesión: la última, en gris, bajo la zona)
  p.status = Text(p, "GameFontDisableSmall", "LEFT")
  p.status:SetPoint("TOPLEFT", PORTRAIT_W, -(TOP + LINE_H + 4))
  p.status:SetPoint("RIGHT", -PAD, 0)
  if p.status.SetWordWrap then p.status:SetWordWrap(false) end
  local goldY = -(TOP + LINE_H + 4 + LINE_H + SECTION_GAP)
  p.gold = Text(p, "GameFontNormalHuge", "LEFT")
  p.gold:SetPoint("TOPLEFT", PAD, goldY)
  p.gold:SetTextColor(1, 1, 1)
  p.goldNote = Text(p, "GameFontDisableSmall", "LEFT")
  p.goldNote:SetPoint("BOTTOMLEFT", p.gold, "BOTTOMRIGHT", 6, 3)
  -- (farm-panel-essentials, Bruno 12-18: «los mobs que hemos matado, los ítems que hemos looteado,
  -- el dinero que hemos hecho y la proporción dinero-hora») Debajo del oro por hora, tres cifras
  -- con su nombre encima: bichos (con su ritmo), objetos y el total. Fuera «Llevas X · media del
  -- spot», «Dinero despojado» y «N objetos · X/h»; el dinero suelto va en la lista
  local statY = goldY - GOLD_H - 6
  local cellW = math.floor((WIDTH - 2 * PAD) / 3)
  p.stats = {}
  for i, key in ipairs({ "kills", "items", "total" }) do
    local c = {}
    c.label = Text(p, "GameFontDisableSmall", "LEFT")
    c.label:SetPoint("TOPLEFT", PAD + (i - 1) * cellW, statY)
    c.label:SetWidth(cellW - 4)
    c.value = Text(p, "GameFontHighlight", "LEFT")
    c.value:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -2)
    c.value:SetWidth(cellW - 4)
    if c.value.SetWordWrap then c.value:SetWordWrap(false) end
    p.stats[key] = c
  end
  p.stats.kills.label:SetText(L["Bichos"])
  p.stats.items.label:SetText(L["Objetos"])
  p.stats.total.label:SetText(L["Total"])

  -- (farm-dungeon-resets, Bruno 12-18: «cuando detectemos que está farmeando en una dungeon,
  -- podrían salir los reseteos, pero si no, no») Dentro de una mazmorra, una línea más: los
  -- reinicios de la sesión y el límite de instancias por hora. Fuera, ni se ve ni ocupa sitio
  local dungeonY = statY - 2 * LINE_H - 6
  p.dungeon = Text(p, "GameFontHighlightSmall", "LEFT")
  p.dungeon:SetPoint("TOPLEFT", PAD, dungeonY)
  p.dungeon:SetPoint("RIGHT", -PAD, 0)
  if p.dungeon.SetWordWrap then p.dungeon:SetWordWrap(false) end
  p.dungeon:Hide()

  -- La hora, por vueltas (FarmUI.HourProgress): una línea y debajo la barra, solo con sesión.
  -- Sin sesión no ocupa sitio: RenderPanel sube la lista (p.insetTop)
  local progressY = statY - 2 * LINE_H - 2 - SECTION_GAP
  p.progressY, p.progressYDungeon = progressY, progressY - LINE_H - 2
  -- (a la derecha, las horas ya hechas: «x1», «x2»…)
  p.progressBadge = Text(p, "GameFontGreenSmall", "RIGHT")
  p.progressText = Text(p, "GameFontHighlightSmall", "LEFT")
  if p.progressText.SetWordWrap then p.progressText:SetWordWrap(false) end
  p.progressBg = p:CreateTexture(nil, "ARTWORK")
  PlaceProgress(p, progressY)
  p.progressBg:SetSize(WIDTH - 2 * PAD, PROGRESS_H)
  p.progressBg:SetColorTexture(0, 0, 0, 0.6)
  p.progressFill = p:CreateTexture(nil, "OVERLAY")
  p.progressFill:SetPoint("TOPLEFT", p.progressBg, "TOPLEFT", 0, 0)
  p.progressFill:SetHeight(PROGRESS_H)
  p.progressFill:SetWidth(1)
  for _, part in ipairs({ p.progressText, p.progressBadge, p.progressBg, p.progressFill }) do part:Hide() end

  -- La lista del botín, en el Inset con el fondo de la AH (si el cliente lo tiene)
  p.insetTopNoSession = -(TOP + LINE_H + 4 + LINE_H + SECTION_GAP)
  p.insetTopSession = progressY - LINE_H - 1 - PROGRESS_H - SECTION_GAP
  p.insetTopDungeon = p.progressYDungeon - LINE_H - 1 - PROGRESS_H - SECTION_GAP
  p.insetTop = p.insetTopNoSession
  local art = p.Inset:CreateTexture(nil, "BACKGROUND", nil, 2)
  if art.SetAtlas and pcall(art.SetAtlas, art, "auctionhouse-background-index") then
    art:SetPoint("TOPLEFT", 3, -3)
    art:SetPoint("BOTTOMRIGHT", -3, 3)
  else
    art:Hide()
  end
  p.Inset:ClearAllPoints()
  p.Inset:SetPoint("TOPLEFT", PAD, p.insetTop)
  p.Inset:SetPoint("TOPRIGHT", -PAD, p.insetTop)
  p.more = Text(p.Inset, "GameFontDisableSmall", "LEFT")
  p.empty = Text(p.Inset, "GameFontDisableSmall", "CENTER")
  -- (FarmUI.ShowAppNudge) la línea de la app tras parar una sesión
  local nudge = CreateFrame("Button", nil, p.Inset)
  p.appNudge = nudge
  nudge:SetHeight(LINE_H)
  nudge.text = Text(nudge, "GameFontNormalSmall", "CENTER")
  nudge.text:SetPoint("CENTER", 0, 0)
  nudge.text:SetTextColor(0.5, 0.8, 1)
  nudge:SetScript("OnClick", function() GameTooltip:Hide() ES:ShowReportDialog("app") end)
  nudge:SetScript("OnEnter", function(self)
    self.text:SetTextColor(1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["App de Crafter's Journal"])
    GameTooltip:AddLine(L["Clic: el enlace para descargarla."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  nudge:SetScript("OnLeave", function(self)
    self.text:SetTextColor(0.5, 0.8, 1)
    GameTooltip:Hide()
  end)
  nudge:Hide()
  p.rows = {}
  p.offset = 0
  -- Más objetos de los que caben: la rueda del ratón mueve la lista, y una barra fina
  -- en el borde derecho dice dónde estás
  p.Inset:EnableMouseWheel(true)
  p.Inset:SetScript("OnMouseWheel", function(_, delta)
    p.offset = math.max(0, (p.offset or 0) - delta * 3)
    FarmUI.RenderPanel()
  end)
  p.thumb = p.Inset:CreateTexture(nil, "OVERLAY")
  p.thumb:SetWidth(3)
  p.thumb:SetColorTexture(0.80, 0.62, 0.26, 0.8)
  p.thumb:Hide()

  local function Button(text, onClick, parent)
    local b = CreateFrame("Button", nil, parent or p, "UIPanelButtonTemplate")
    b:SetHeight(BUTTON_H)
    -- (fit-ui-texts) Letra pequeña: cuatro botones en 266 px y «Zurücksetzen» o «Продолжить»
    -- no cabían con la normal
    b:SetNormalFontObject(GameFontNormalSmall)
    b:SetHighlightFontObject(GameFontHighlightSmall)
    b:SetDisabledFontObject(GameFontDisableSmall)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  p.start = Button(L["Empezar"], StartStop)
  -- (restore-farm-panel-stats, Bruno 12-17: «no me gusta el botón de 3 puntos… ensucia mucho») los
  -- tres a la vista: Empezar/Terminar, Reiniciar y Zonas; fuera el menú «...»
  p.reset = Button(L["Reiniciar"], function() Farm.Reset() end)
  p.reset:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L["Reiniciar"])
    GameTooltip:AddLine(L["Borra lo contado en esta sesión, sin guardarlo, y vuelve a empezar desde cero."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  p.reset:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- (Zonas: la pestaña en «Mis farmeos», tus farmeos por zona)
  p.zones = Button(L["Zonas"], function()
    view.mode, view.detail = "mine", nil
    ES:ShowMainFrame("farm")
    if ES.farmPage and ES.farmPage:IsVisible() then ES:RenderFarm() end
  end)
  local gap = 4
  FarmUI.LayoutPanelButtons(p)
  p.start:SetPoint("BOTTOMLEFT", PAD, PAD)
  p.reset:SetPoint("LEFT", p.start, "RIGHT", gap, 0)
  p.zones:SetPoint("LEFT", p.reset, "RIGHT", gap, 0)
  p.Inset:SetPoint("BOTTOM", p.start, "TOP", 0, SECTION_GAP)

  -- Flecha junto a la ✕: plegar en la barra de una línea
  p.collapse = ArrowButton(p, "Down", L["Plegar"], function() FarmUI.SetCollapsed(true) end)
  p.collapse:SetPoint("RIGHT", p.CloseButton, "LEFT", 4, 0)
  -- «?» junto a la flecha: cómo funciona el panel, en un tooltip (FarmUI.HelpLines)
  p.help = HelpButton(p)
  p.help:SetPoint("RIGHT", p.collapse, "LEFT", 0, 0)

  EverySecond(p)
  -- Nombres de objetos que llegan y cambios de subzona: se repinta, una vez cada poco.
  -- Solo mientras se ve
  local events = { "GET_ITEM_INFO_RECEIVED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }
  p:SetScript("OnEvent", function(self)
    if self.refreshQueued then return end
    self.refreshQueued = true
    C_Timer.After(0.3, function()
      self.refreshQueued = false
      FarmUI.RenderPanel()
    end)
  end)
  p:SetScript("OnShow", function(self)
    for _, e in ipairs(events) do ES.SafeRegister(self, e) end
    FarmUI.RenderPanel()
  end)
  p:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
  return p
end

-- Barra plegada: una línea, sin ventana ni bolsa. Tiempo · total farmeado · oro/h
local function CreateMini()
  local m = TemplateFrame("Frame", UIParent, "BackdropTemplate")
  m:SetHeight(MINI_H)
  m:Hide()
  if m.SetBackdrop then
    m:SetBackdrop({
      bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
  end
  m:SetFrameStrata("MEDIUM")
  m:SetToplevel(true)
  m:SetClampedToScreen(true)
  m:SetMovable(true)
  m:EnableMouse(true)
  m:RegisterForDrag("LeftButton")
  m:SetScript("OnDragStart", function(self) self:StartMoving() end)
  m:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = TopRight(self)
    PlaceTopRight(self, x, y)
    if x and y then PanelDB().mini = { x = x, y = y } end
  end)
  m.clock = Text(m, "GameFontHighlightLarge", "LEFT")
  m.clock:SetPoint("LEFT", 10, 0)
  m.value = Text(m, "GameFontHighlightLarge", "LEFT")
  m.value:SetPoint("LEFT", m.clock, "RIGHT", MINI_GAP, 0)
  m.perHour = Text(m, "GameFontHighlightLarge", "LEFT")
  m.perHour:SetPoint("LEFT", m.value, "RIGHT", MINI_GAP, 0)
  m.expand = ArrowButton(m, "Up", L["Desplegar"], function() FarmUI.SetCollapsed(false) end)
  m.expand:SetPoint("RIGHT", -4, 0)
  EverySecond(m)
  m:SetScript("OnShow", function() FarmUI.RenderPanel() end)
  local pos = PanelDB().mini
  if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
    PlaceTopRight(m, pos.x, pos.y)
  else
    m:SetPoint("RIGHT", UIParent, "RIGHT", -120, 160)
  end
  return m
end

-- Las tres cifras de debajo del oro por hora (farm-panel-essentials), en texto: { kills = «6
-- (180/h)» (el ritmo, desde el minuto), items = objetos despojados, total = lo que llevas hecho,
-- sin cobre desde 1 de oro (para que quepa) }
function FarmUI.PanelStats(sum)
  local kills = math.floor(tonumber(sum.kills) or 0)
  local rate = FarmUI.LiveRate(kills, sum.seconds)
  local count = 0
  for _, it in ipairs(sum.items or {}) do count = count + it.count end
  local value = math.max(0, math.floor((sum.value or 0) + 0.5))
  if value >= 10000 then value = math.floor(value / 100 + 0.5) * 100 end
  return {
    kills = tostring(kills) .. (rate and (" (" .. string.format(L["%s/h"], tostring(math.floor(rate + 0.5))) .. ")") or ""),
    items = tostring(count),
    total = ES.Money(value),
  }
end

-- La última sesión guardada (para el panel sin sesión): { value, perHour, seconds } o nil
function FarmUI.LastSession()
  local farm = Farm.DB()
  local s = farm and farm.sessions[#farm.sessions]
  if not s then return nil end
  local _, _, value = Farm.SessionLoot(s)
  local seconds = Farm.Elapsed(s)
  return { value = value, perHour = Farm.PerHour(value, seconds), seconds = seconds }
end

local STATE_FONT = { running = "GameFontGreenSmall", paused = "GameFontNormalSmall", none = "GameFontDisableSmall" }

-- Sin sesión, la última. En pausa, el tiempo en gris
local function RenderMini(sum)
  local m = mini
  local src = sum.state and { value = sum.value, perHour = sum.perHour, seconds = sum.seconds } or FarmUI.LastSession() or {}
  m.clock:SetText(Clock(src.seconds or 0))
  TrySetFont(m.clock, sum.state == "running" and "GameFontHighlightLarge" or "GameFontDisableLarge")
  m.value:SetText(ES.Money(math.floor((src.value or 0) + 0.5)))
  m.perHour:SetText(src.perHour and string.format(L["%s/h"], ES.Money(math.floor(src.perHour + 0.5))) or string.format(L["%s/h"], "-"))
  local w = 0
  for _, fs in ipairs({ m.clock, m.value, m.perHour }) do w = w + (tonumber(fs:GetStringWidth()) or 0) end
  m:SetWidth(10 + w + 2 * MINI_GAP + 8 + ARROW + 4)
end

-- La lista del botín: caben PANEL_ROWS; con más, se desplaza con la rueda. Devuelve el alto
local function RenderList(p, sum)
  local lines = {}
  for _, it in ipairs(sum.items) do
    local name, texture = ItemLabel(it.itemID)
    lines[#lines + 1] = { itemID = it.itemID, icon = texture or ItemIcon(it.itemID), title = name,
      count = it.count ~= 1 and ("x" .. it.count) or "", value = ValueText(it), source = it.source }
  end
  -- El dinero suelto, la última fila (farm-panel-essentials: antes, «Dinero despojado» aparte)
  if (sum.money or 0) > 0 then
    lines[#lines + 1] = { icon = "Interface\\Icons\\INV_Misc_Coin_01", title = L["Monedas recogidas"], count = "",
      value = ES.Money(math.floor(sum.money + 0.5)) }
  end
  p.lines = lines
  p.offset = math.max(0, math.min(p.offset or 0, #lines - PANEL_ROWS))
  local y, shown = -INSET_PAD, 0
  for i = p.offset + 1, math.min(#lines, p.offset + PANEL_ROWS) do
    shown = shown + 1
    local line, row = lines[i], p.rows[shown] or Row(p.Inset)
    p.rows[shown] = row
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", p.Inset, "TOPLEFT", INSET_PAD, y)
    row:SetPoint("TOPRIGHT", p.Inset, "TOPRIGHT", -INSET_PAD, y)
    row.icon:SetTexture(line.icon)
    row.title:SetText(line.title or "")
    row.count:SetText(line.count)
    row.value:SetText(line.value)
    row.itemID = line.itemID
    row:Show()
    y = y - ROW_H
  end
  for i = shown + 1, #p.rows do p.rows[i]:Hide() p.rows[i].itemID = nil end
  local h = -y
  if #lines > PANEL_ROWS then
    p.more:ClearAllPoints()
    p.more:SetPoint("TOPLEFT", INSET_PAD + 4, -h - 2)
    p.more:SetText(string.format(L["%d-%d de %d · rueda del ratón para ver más"], p.offset + 1, p.offset + PANEL_ROWS, #lines))
    p.more:Show()
    local listH = PANEL_ROWS * ROW_H
    local thumbH = math.max(12, listH * PANEL_ROWS / #lines)
    p.thumb:ClearAllPoints()
    p.thumb:SetPoint("TOPRIGHT", p.Inset, "TOPRIGHT", -1, -INSET_PAD - (listH - thumbH) * p.offset / (#lines - PANEL_ROWS))
    p.thumb:SetHeight(thumbH)
    p.thumb:Show()
    h = h + LINE_H
  else
    p.more:Hide()
    p.thumb:Hide()
  end
  if #lines == 0 then
    p.empty:ClearAllPoints()
    p.empty:SetPoint("TOP", 0, -h - 4)
    p.empty:SetText(sum.state and L["Aún no has despojado nada en esta sesión."] or L["Pulsa Empezar y farmea."])
    p.empty:Show()
    h = h + LINE_H + 4
  else
    p.empty:Hide()
  end
  if FarmUI.ShowAppNudge() then
    local n = p.appNudge
    n.text:SetText(L["Compártela: instala la app de Crafter's Journal"])
    n:SetWidth(math.max(1, n.text:GetStringWidth() or 0))
    n:ClearAllPoints()
    n:SetPoint("TOP", 0, -h - 2)
    n:Show()
    h = h + LINE_H + 2
  else
    p.appNudge:Hide()
  end
  return h
end

function FarmUI.RenderPanel()
  local sum
  if mini and mini:IsShown() then
    sum = FarmUI.Summary()
    RenderMini(sum)
  end
  local p = panel
  if not (p and p:IsShown()) then return end
  sum = sum or FarmUI.Summary()

  -- Zona y reloj; sin sesión, cómo empezar y la última
  p.state = sum.state
  if sum.state then
    p.zone:SetText(Location())
    p.status:SetText("")
    p.clock:SetText(Clock(sum.seconds))
    p.clock:SetTextColor(0.35, 0.85, 0.4)
    -- El oro por hora, en grande, desde el primer despojo (FarmUI.LiveRate); sin nada aún, «-»
    p.gold:SetText(sum.perHour and PerHourText(sum.perHour) or "-")
    p.goldNote:SetText("")
    local st = FarmUI.PanelStats(sum)
    p.stats.kills.value:SetText(st.kills)
    p.stats.items.value:SetText(st.items)
    p.stats.total.value:SetText(st.total)
  else
    -- Sin sesión: un título corto (el largo se cortaba y repetía el de la lista; captura de Bruno 12-16)
    p.zone:SetText(L["Sin sesión"])
    -- (sin «Última: X, Y/h»: no se entendía de dónde salía; Bruno 12-18, farm-panel-essentials)
    p.status:SetText("")
    -- (sin reloj: el de la última sesión parecía uno en marcha)
    p.clock:SetText("")
    p.gold:SetText("")
    p.goldNote:SetText("")
  end
  for _, part in ipairs({ p.gold, p.goldNote }) do part:SetShown(sum.state ~= nil) end
  for _, c in pairs(p.stats) do
    c.label:SetShown(sum.state ~= nil)
    c.value:SetShown(sum.state ~= nil)
  end

  p.start:SetText(sum.state and L["Terminar"] or L["Empezar"])
  FarmUI.LayoutPanelButtons(p)
  p.reset:SetEnabled(sum.state ~= nil)

  -- Hacia los 60 min, en marcha y en pausa; sin sesión, ni se ve ni ocupa sitio (farm-hour-progress)
  local insetTop = p.insetTopNoSession
  if sum.state then
    local prog = FarmUI.HourProgress(sum.seconds)
    p.progressText:SetText(prog.text)
    p.progressBadge:SetText(prog.badge or "")
    p.progressFill:SetColorTexture(0.80, 0.62, 0.26, 0.9)
    p.progressFill:SetWidth(math.max(1, math.floor((WIDTH - 2 * PAD) * prog.fill + 0.5)))
    p.progress = prog
    for _, part in ipairs({ p.progressText, p.progressBadge, p.progressBg }) do part:Show() end
    if prog.fill > 0 then p.progressFill:Show() else p.progressFill:Hide() end
    insetTop = p.insetTopSession
  else
    p.progress = nil
    for _, part in ipairs({ p.progressText, p.progressBadge, p.progressBg, p.progressFill }) do part:Hide() end
  end
  -- Dentro de una mazmorra, los reinicios y el límite; la barra baja una línea (farm-dungeon-resets)
  local line = sum.state and FarmUI.DungeonLine() or nil
  p.dungeon:SetText(line or "")
  p.dungeon:SetShown(line ~= nil)
  local inDungeon = line ~= nil
  if inDungeon ~= (p.progressInDungeon or false) then
    p.progressInDungeon = inDungeon
    PlaceProgress(p, inDungeon and p.progressYDungeon or p.progressY)
  end
  if inDungeon then insetTop = p.insetTopDungeon end
  if insetTop ~= p.insetTop then
    p.insetTop = insetTop
    p.Inset:ClearAllPoints()
    p.Inset:SetPoint("TOPLEFT", PAD, insetTop)
    p.Inset:SetPoint("TOPRIGHT", -PAD, insetTop)
    p.Inset:SetPoint("BOTTOM", p.start, "TOP", 0, SECTION_GAP)
  end

  local h = RenderList(p, sum)
  -- Alto: lo de encima del Inset + el Inset + botones
  p:SetHeight(-p.insetTop + h + INSET_PAD + SECTION_GAP + BUTTON_H + PAD)
end

function FarmUI.Panel() return panel end
function FarmUI.Mini() return mini end
function FarmUI.PanelShown() return (panel ~= nil and panel:IsShown()) or (mini ~= nil and mini:IsShown()) end

-- Abre el panel, plegado o no según lo dejaste
function FarmUI.ShowPanel()
  if not ES.FarmEnabled() then return end -- (Farmeo apagado: Core.lua)
  if not panel then
    panel = CreatePanel()
    mini = CreateMini()
  end
  local db = PanelDB()
  db.shown = true
  db.seen = true -- (ya lo ha visto: la pestaña no lo vuelve a abrir sola)
  if db.collapsed then
    panel:Hide()
    mini:Show()
  else
    mini:Hide()
    PlacePanel()
    panel:Show()
  end
  ES.RaiseWindow(db.collapsed and mini or panel)
  FarmUI.RenderPanel()
  FarmUI.UpdatePanelButton()
end

function FarmUI.HidePanel()
  FarmUI.HideTip()
  if panel then panel:Hide() end
  if mini then mini:Hide() end
  if ES.db then PanelDB().shown = nil end
  FarmUI.UpdatePanelButton()
end

-- La primera vez que se entra en la pestaña Farmeo, el panel se abre solo, con el aviso
-- que señala Empezar. Quien ya lo abrió alguna vez (seen) no lo ve. Nunca al entrar al juego
function FarmUI.FirstVisit()
  if not ES.db or PanelDB().seen or FarmUI.PanelShown() then return end
  FarmUI.ShowPanel()
  FarmUI.ShowTip()
end

function FarmUI.TogglePanel()
  if FarmUI.PanelShown() then FarmUI.HidePanel() else FarmUI.ShowPanel() end
end

-- /cj farm (farm-panel-essentials, Bruno 12-18: «que te despliegue directamente el widget»): el
-- panel abierto y desplegado, aunque lo dejaras plegado en la barra; si ya está desplegado a la
-- vista, se cierra
function FarmUI.CommandPanel()
  if panel and panel:IsShown() then return FarmUI.HidePanel() end
  FarmUI.ShowPanel()
  if mini and mini:IsShown() then FarmUI.SetCollapsed(false) end
end

-- Plegar (true) o desplegar (false). La esquina de arriba a la derecha se queda donde
-- estaba, así la flecha no se mueve. Se recuerda al volver a entrar
function FarmUI.SetCollapsed(on)
  if not panel then return end
  local db = PanelDB()
  db.collapsed = on or nil
  if on then
    FarmUI.HideTip()
    local x, y = TopRight(panel)
    panel:Hide()
    PlaceTopRight(mini, x, y)
    if x and y then db.mini = { x = x, y = y } end
    mini:Show()
  else
    local x, y = TopRight(mini)
    mini:Hide()
    PlaceTopRight(panel, x, y)
    if x and y then SavePanelPosition() end
    panel:Show()
  end
  ES.RaiseWindow(on and mini or panel)
  FarmUI.RenderPanel()
end

-- Cambia algo de la sesión o de lo guardado (Farm.lua): se repinta lo que se ve
function FarmUI.Refresh()
  if ES.farmPage and ES.farmPage:IsVisible() then ES:RenderFarm() end
  FarmUI.RenderPanel()
end
ES.FarmChanged = FarmUI.Refresh

local zoneFrame = CreateFrame("Frame") -- (el aviso de zona, abajo)

-- Al entrar: el panel sigue abierto si lo estaba (con su sitio). Y si el idioma cambia,
-- se hace de nuevo con los textos nuevos. Con Farmeo apagado (Core.lua) ni panel ni
-- eventos de zona
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "PLAYER_LOGIN")
  f:SetScript("OnEvent", function()
    if panel then panel:Hide() panel = nil end
    if mini then mini:Hide() mini = nil end
    if not ES.FarmEnabled() then
      zoneFrame:UnregisterAllEvents()
      return
    end
    ES.SafeRegister(zoneFrame, "ZONE_CHANGED_NEW_AREA")
    ES.SafeRegister(zoneFrame, "PLAYER_ENTERING_WORLD")
    if ES.db and type(ES.db.farmPanel) == "table" and ES.db.farmPanel.shown then FarmUI.ShowPanel() end
  end)
  -- (módulo cargado después de entrar, al abrir la pestaña: PLAYER_LOGIN ya pasó, split-farming-module)
  if IsLoggedIn and IsLoggedIn() then f:GetScript("OnEvent")(f, "PLAYER_LOGIN") end
end

---------------------------------------------------------------------------
-- Aviso de zona de farmeo: al entrar en una zona con farmeos conocidos (los de la
-- comunidad o los tuyos), una línea en el chat con lo que rinde. Una vez por zona en
-- cada sesión de juego. Solo mira la zona al cambiar de zona: no escucha botín ni chat.
---------------------------------------------------------------------------
-- (remove-farm-zone-notice, Bruno 12-17) APAGADO de momento: «lo haremos más adelante». Para
-- retomarlo basta con poner FarmUI.ZONE_NOTICE = true. (simplify-addon-options, Bruno 18-12:
-- su opción «Avisar al entrar en una zona de farmeo» se quitó; si vuelve el aviso, sin opción)
FarmUI.ZONE_NOTICE = false
local noticed = {} -- [mapID] = true: zonas ya avisadas en esta sesión de juego
local NOTICE_FARMS = 3

-- El texto del aviso de la zona de ahora, o nil si no hay nada que decir
function FarmUI.ZoneNotice()
  local mapID, zone, instance = Farm.PlayerMap()
  if instance or mapID <= 0 then return nil end
  local farms = FarmData.ZoneFarms(mapID)
  if #farms == 0 then return nil end
  local parts, seen = {}, {}
  for _, farm in ipairs(farms) do
    if not seen[farm.activity] and #parts < NOTICE_FARMS then
      seen[farm.activity] = true
      parts[#parts + 1] = FarmUI.ActivityName(farm.activity) .. " " .. PerHourText(farm.perHour)
    end
  end
  return string.format(L["Zona de farmeo: %s."], Farm.ZoneName(mapID, zone)) .. " " .. table.concat(parts, ", ") .. ". "
    .. L["Lo que cae aquí está en la pestaña Farmeo. /cj farm abre el panel para grabar tu sesión."], mapID
end

function FarmUI.CheckZone()
  if not ES.db or not ES.FarmEnabled() then return end
  if ES.farmPage and ES.farmPage:IsVisible() then ES:RenderFarm() end -- (la tarjeta de la zona en la que estás)
  if not FarmUI.ZONE_NOTICE then return end
  local text, mapID = FarmUI.ZoneNotice()
  if not text or noticed[mapID] then return end
  noticed[mapID] = true
  ES:Print(text)
end
function FarmUI.ResetZoneNotices() noticed = {} end

-- (sus eventos se registran al entrar, solo con Farmeo encendido: ver arriba)
zoneFrame:SetScript("OnEvent", function() FarmUI.CheckZone() end)
