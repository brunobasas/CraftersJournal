local _, ES = ...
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
}
function FarmUI.ActivityName(act) return ACTIVITY[act] or act end

local function ItemLabel(itemID) return ES.UI.ItemLabel(itemID, "#" .. itemID) end
local function ItemIcon(itemID)
  local _, _, texture = ES:GetItemData(itemID)
  return texture or (GetItemIcon and GetItemIcon(itemID)) or ICON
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

---------------------------------------------------------------------------
-- Lo que se ve de la sesión en curso (lo comparten la pestaña y el panel)
---------------------------------------------------------------------------
-- { state, seconds, value, perHour, money, items = { { itemID, count, value, source } } }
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
    perHour = Farm.PerHour(value, seconds) }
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
  "%d farmeos más con la membresía.",
  "Datos de hace %d días.",
  "Aún no hay spots de farmeo publicados.",
  "de la semana",
  "%.1f/h",
  "Lo que cae por hora:",
  "raro",
  "Dinero suelto",
  "Zona de farmeo: %s.",
  "Lo que cae aquí está en la pestaña Farmeo. /cj farm abre el panel para grabar tu sesión.",
  "Esta zona: %s",
  "Avisar al entrar en una zona de farmeo",
  "Al entrar en una zona con farmeos conocidos (los publicados o los tuyos), lo dice en el chat con lo que rinde por hora. Una vez por zona en cada sesión de juego.",
}

-- Los niveles de un farmeo de la comunidad («Niveles 44-60»), o "" sin ellos. Ni
-- jugadores, ni sesiones, ni horas, ni nombres: no se enseña cuánta gente forma el dato
-- (hide-farm-community-stats)
local function LevelsText(f)
  if not (f.minLevel and f.maxLevel) then return "" end
  if f.minLevel == f.maxLevel then return string.format(L["Nivel %d"], f.minLevel) end
  return L["Niveles"] .. " " .. string.format("%d-%d", f.minLevel, f.maxLevel)
end

-- El medidor de 3 segmentos (farm-popularity-meter): texturas blancas teñidas en línea, ámbar
-- mientras es orientativo y verde cuando es popular; los vacíos, en gris
local METER_TEX = "|TInterface\\Buttons\\WHITE8X8:9:6:0:0:8:8:0:8:0:8:%d:%d:%d|t"
local METER_ON_ROUGH = string.format(METER_TEX, 232, 201, 138)
local METER_ON_POPULAR = string.format(METER_TEX, 140, 217, 140)
local METER_OFF = string.format(METER_TEX, 70, 70, 70)
FarmUI.METER_ON_ROUGH, FarmUI.METER_ON_POPULAR, FarmUI.METER_OFF = METER_ON_ROUGH, METER_ON_POPULAR, METER_OFF

local function Meter(p)
  local on = p.popular and METER_ON_POPULAR or METER_ON_ROUGH
  local out = {}
  for i = 1, FarmData.POPULAR_SESSIONS do out[i] = i <= p.filled and on or METER_OFF end
  return table.concat(out, " ")
end

-- «Orientativo» o «Popular» con su color y su medidor (farm-popularity-meter)
local function PopularityText(f)
  local p = FarmData.Popularity(f)
  local label = p.popular and ("|cff8cd98c" .. L["Popular"] .. "|r") or ("|cffe8c98a" .. L["Orientativo"] .. "|r")
  return Meter(p) .. " " .. label
end
FarmUI.PopularityText = PopularityText

-- Lo que falta para «Popular», o qué quiere decir si ya lo es
local function PopularityHelp(f)
  local p = FarmData.Popularity(f)
  if p.popular then return string.format(L["Popular: %d muestras de este sitio."], f.sessions or 0) end
  local s, m = p.missingSessions, p.missingMinutes
  if s > 0 and m > 0 then
    return s == 1 and string.format(L["Falta 1 muestra y %d min para Popular"], m)
      or string.format(L["Faltan %d muestras y %d min para Popular"], s, m)
  end
  if s > 0 then return s == 1 and L["Falta 1 muestra para Popular"] or string.format(L["Faltan %d muestras para Popular"], s) end
  return string.format(L["Faltan %d min para Popular"], m)
end
FarmUI.PopularityHelp = PopularityHelp

local function CommunityTooltip(f)
  return function(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(f.mapID) .. ES.SEP .. FarmUI.ActivityName(f.activity))
    GameTooltip:AddLine(L["Lo que cae por hora:"], 1, 0.82, 0)
    for _, it in ipairs(f.items) do
      local rare = FarmData.IsRare(f, it.perHour) and (GREY .. ES.SEP .. L["raro"] .. "|r") or ""
      GameTooltip:AddDoubleLine((ItemLabel(it.itemID)) .. rare, string.format(L["%.1f/h"], it.perHour), 1, 1, 1, 1, 1, 1)
    end
    if (f.moneyPerHour or 0) > 0 then
      GameTooltip:AddDoubleLine(L["Dinero suelto"], PerHourText(f.moneyPerHour), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
  end
end

-- Las líneas de la parte de la comunidad (para ES.UI.RenderLines)
function FarmUI.CommunityLines()
  local data = FarmData.Read()
  local lines = { { section = L["Spots de farmeo"] } }
  local function Note(text, color)
    lines[#lines + 1] = { icon = ICON, title = (color or GREY) .. text .. "|r", sub = "", value = "", note = true }
  end
  if data.state == "none" then
    Note(L["Spots de farmeo: disponibles con la app de Crafter's Journal."])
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
  if data.more > 0 then Note(string.format(L["%d farmeos más con la membresía."], data.more)) end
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
--   │ Nivel 60       │
--   │ ▢▢▢▢▢▢ +3      │   (la cantidad por hora sobre cada icono)
--   └────────────────┘
local CARD_W, CARD_H, CARD_GAP, ART_H = 244, 236, 14, 108
local BAR_H = 26        -- la barra de filtros
local CARD_ITEMS = 6    -- objetos de la hilera de cada tarjeta (y luego «+N» si hay más)
local ITEM_SIZE = 30    -- con su borde de calidad
local CARD_PAD = 8      -- margen de la hilera de objetos a los bordes de la tarjeta
local CARD_ACTS = 4     -- iconos de actividad como mucho, arriba a la izquierda del mapa
local ACT_SIZE = 24
-- La hilera de objetos (y el hueco del «+N») cabe entera dentro de la tarjeta, repartida a lo ancho
local ITEM_GAP = (CARD_W - 2 * CARD_PAD - (CARD_ITEMS + 1) * ITEM_SIZE) / CARD_ITEMS
FarmUI.CARD_W, FarmUI.CARD_H = CARD_W, CARD_H

-- Dónde empieza (x desde la izquierda de la tarjeta) el objeto i de la hilera (CARD_ITEMS + 1: el «+N»)
function FarmUI.CardItemX(i) return CARD_PAD + (i - 1) * (ITEM_SIZE + ITEM_GAP) end
FarmUI.CARD_ITEMS, FarmUI.CARD_ITEM_SIZE, FarmUI.CARD_ACTS = CARD_ITEMS, ITEM_SIZE, CARD_ACTS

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
  return table.concat(names, " + ")
end
local TOOLTIP_ITEMS = 8 -- objetos en el tooltip de la tarjeta

-- Lo elegido en la pestaña (hasta /reload): la vista ("spots" | "mine"), el filtro por
-- actividad y el spot cuyo detalle se ve (su clave, o nil: las tarjetas)
local view = { mode = "spots", activity = nil, detail = nil }
FarmUI.view = view

-- Los trozos del mapa de una zona para pintarlo en w × h (a lo ancho, recortando
-- arriba y abajo por igual): { { file, x, y, w, h, left, right, top, bottom } } o nil si
-- el juego no da el mapa (C_Map.GetMapArtLayers / GetMapArtLayerTextures)
function FarmUI.MapTiles(mapID, w, h)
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
function FarmUI.Spots(mode)
  mode = mode or view.mode
  if mode == "mine" then return FarmData.Spots({ source = "own", activity = view.activity }) end
  return FarmData.Spots({ source = "community", activity = view.activity })
end

local function SpotTooltip(spot)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone) .. ES.SEP .. FarmUI.ActivitiesName(spot))
    local f, row = spot.community, spot.own
    if f then
      GameTooltip:AddDoubleLine(L["Oro por hora"], PerHourText(spot.perHour), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(PopularityHelp(f), 0.8, 0.8, 0.8, true)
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
    if money > 0 then GameTooltip:AddDoubleLine(L["Dinero suelto"], PerHourText(money), 1, 1, 1, 1, 1, 1) end
    GameTooltip:AddLine(L["Con los precios de tu último escaneo (lo que deja la AH o el vendedor, el mayor)."], 0.6, 0.6, 0.6, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Clic: ver el detalle."], 0.5, 0.8, 1, true)
    GameTooltip:Show()
  end
end

local function ItemTip(self)
  if not self.itemID then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:AddLine((ItemLabel(self.itemID))) end
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(string.format(L["%.1f/h"], self.perHour or 0), PerHourText(self.value), 1, 0.82, 0, 1, 1, 1)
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
  -- «de la semana»: pastilla dorada con degradado, borde oscuro y estrella (Bruno: «más bonito»)
  card.weekTag = Label(card.art, "", "GameFontNormalSmall")
  card.weekTag:SetPoint("TOPRIGHT", -11, -10)
  if card.weekTag.SetShadowOffset then card.weekTag:SetShadowOffset(0, 0) end
  card.weekEdge = card.art:CreateTexture(nil, "ARTWORK", nil, 1)
  card.weekEdge:SetColorTexture(0.22, 0.14, 0.04, 0.95)
  card.weekEdge:SetPoint("TOPLEFT", card.weekTag, "TOPLEFT", -21, 5)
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
  -- La estrella, sobre un círculo oscuro: amarilla sobre el dorado no se veía (Bruno)
  card.weekStarBg = card.art:CreateTexture(nil, "OVERLAY", nil, 0)
  card.weekStarBg:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
  card.weekStarBg:SetVertexColor(0.16, 0.09, 0.02, 1)
  card.weekStarBg:SetSize(15, 15)
  card.weekStarBg:SetPoint("RIGHT", card.weekTag, "LEFT", -3, 0)
  card.weekStar = card.art:CreateTexture(nil, "OVERLAY", nil, 1)
  card.weekStar:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_1")
  card.weekStar:SetSize(11, 11)
  card.weekStar:SetPoint("CENTER", card.weekStarBg, "CENTER", 0, 0)
  card.hereTag = Label(card.art, "", "GameFontNormalSmall")
  card.hereTag:SetPoint("TOPRIGHT", -6, -8)
  -- Oro por hora, grande, y debajo lo de los raros aparte (al lado no cabía: se cortaba)
  card.gold = Label(card, "", "GameFontNormalLarge")
  card.gold:SetPoint("TOPLEFT", card.art, "BOTTOMLEFT", 4, -9)
  card.gold:SetPoint("RIGHT", -8, 0)
  card.gold:SetJustifyH("LEFT")
  card.rare = Label(card, "", "GameFontDisableSmall")
  card.rare:SetPoint("TOPLEFT", card.gold, "BOTTOMLEFT", 0, -4)
  card.rare:SetPoint("RIGHT", -8, 0)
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
  card.more = Label(card, "", "GameFontHighlight")
  card.more:SetPoint("BOTTOMLEFT", FarmUI.CardItemX(CARD_ITEMS + 1) + 2, CARD_PAD + 2 + ITEM_SIZE / 2 - 6)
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

-- El mapa de la zona en la tarjeta; sin mapa, el icono de la actividad en grande y oscuro
local function PaintArt(card, spot)
  local tiles = FarmUI.MapTiles(spot.mapID, CARD_W - 8, ART_H)
  for _, t in ipairs(card.tiles) do t:Hide() end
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

local function StyleCard(card, spot)
  card.spot = spot
  card.tooltip = SpotTooltip(spot)
  PaintArt(card, spot)
  -- Los iconos: la actividad del spot y las que se hacen a la vez (farm-cards-like-web)
  local acts = { spot.activity }
  for _, x in ipairs(spot.also or {}) do acts[#acts + 1] = x end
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
  card.zone:SetFontObject(GameFontNormalLarge)
  card.zone:SetText(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone))
  if (tonumber(card.zone:GetStringWidth()) or 0) > CARD_W - 8 - 13 then
    card.zone:SetFontObject(GameFontNormal)
    if (tonumber(card.zone:GetStringWidth()) or 0) > CARD_W - 8 - 13 then card.zone:SetFontObject(GameFontNormalSmall) end
  end
  card.act:SetText(FarmUI.ActivitiesName(spot))
  card.weekTag:SetText(spot.weekly and ("|cff2a1805" .. L["de la semana"] .. "|r") or "")
  for _, part in ipairs({ card.weekEdge, card.weekBg, card.weekShine, card.weekStarBg, card.weekStar }) do
    if spot.weekly then part:Show() else part:Hide() end
  end
  card.hereTag:ClearAllPoints()
  card.hereTag:SetPoint("TOPRIGHT", -6, spot.weekly and -32 or -8)
  card.hereTag:SetText(spot.here and (GREEN .. L["Estás aquí"] .. "|r") or "")
  card.gold:SetText(PerHourText(spot.perHour))
  -- Lo que cayó pocas veces va aparte, no en el oro por hora (polish-farm-tab)
  card.rare:SetText(spot.rarePerHour and string.format(L["+ %s en raros"], ES.Money(math.floor(spot.rarePerHour + 0.5))) or "")
  local f, row = spot.community, spot.own
  if f then
    -- Los niveles y si el dato es orientativo o popular, con su medidor (farm-popularity-meter)
    local levels = LevelsText(f)
    card.source:SetText((levels ~= "" and (levels .. GREY .. ES.SEP .. "|r") or "") .. PopularityText(f))
    card.valueLabel:SetText("")
    card.valueText:SetText("")
  else
    -- Lo tuyo: sesiones y tiempo, y lo que sacaste
    card.source:SetText(string.format(L["%d sesiones · %s"], row and row.sessions or 0, Span(row and row.time or 0)))
    card.valueLabel:SetText(L["Valor del botín"])
    card.valueText:SetText(ES.Money(math.floor((row and row.value or 0) + 0.5)))
  end
  local pending = {}
  for i, b in ipairs(card.items) do
    local it = spot.items[i]
    if it then
      b.itemID, b.perHour, b.value = it.itemID, it.perHour, it.value
      b.icon:SetTexture(ItemIcon(it.itemID))
      b.count:SetText(FarmUI.CountText(it.perHour))
      local _, quality = ES:GetItemData(it.itemID)
      if quality == nil then pending[#pending + 1] = it.itemID end
      local qc = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
      if qc then b.border:SetColorTexture(qc.r, qc.g, qc.b, 0.9) else b.border:SetColorTexture(0.4, 0.4, 0.4, 0.9) end
      b:Show()
    else
      b.itemID = nil
      b:Hide()
    end
  end
  card.noItems:SetText(#spot.items == 0 and L["Solo dinero suelto"] or "")
  card.more:SetText(#spot.items > CARD_ITEMS and ("+" .. (#spot.items - CARD_ITEMS)) or "")
  CardBorder(card, false)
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
local MODE_W = 160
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
  for i = #acts, 1, -1 do
    local b = FilterButton(dash, acts[i] or nil, function(self)
      view.activity = self.activity
      ES:RenderFarm()
    end)
    local right = dash.filters[#dash.filters]
    if right then b:SetPoint("RIGHT", right, "LEFT", -3, 0) else b:SetPoint("TOPRIGHT", dash, "TOPRIGHT", 0, 0) end
    dash.filters[#dash.filters + 1] = b
  end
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

-- Pinta las tarjetas de la vista y devuelve su alto y los objetos que faltan por cargar.
-- counts: cuántas tarjetas tiene cada vista (con el filtro), para sus botones
local function RenderDash(page, spots, counts)
  local dash = page.dash or CreateDash(page)
  local width = ES.UI.LIST_WIDTH
  local mine = view.mode == "mine"
  dash.spots.text:SetText(string.format(L["Spots de farmeo (%d)"], counts.spots))
  dash.mine.text:SetText(string.format(L["Mis farmeos (%d)"], counts.mine))
  for _, b in ipairs({ dash.spots, dash.mine }) do
    local on = b.mode == view.mode
    b:SetBackdropBorderColor(on and 1 or 0.52, on and 0.82 or 0.38, on and 0.25 or 0.17, 1)
    if on then b.text:SetTextColor(1, 1, 1) else b.text:SetTextColor(0.6, 0.6, 0.6) end
  end
  for _, b in ipairs(dash.filters) do
    local on = b.activity == view.activity
    b:SetBackdropBorderColor(on and 1 or 0.52, on and 0.82 or 0.38, on and 0.25 or 0.17, 1)
    b.icon:SetDesaturated(not on)
  end
  local cols = math.max(1, math.floor((width + CARD_GAP) / (CARD_W + CARD_GAP)))
  local gapX = cols > 1 and (width - cols * CARD_W) / (cols - 1) or 0
  local pending = {}
  for i, spot in ipairs(spots) do
    local card = dash.cards[i] or CreateCard(dash)
    dash.cards[i] = card
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", c * (CARD_W + gapX), -(BAR_H + 8 + r * (CARD_H + CARD_GAP)))
    -- (clic: su vista de detalle)
    card.onClick = function(self) FarmUI.OpenDetail(self.spot.key) end
    for _, id in ipairs(StyleCard(card, spot)) do pending[#pending + 1] = id end
    card:Show()
  end
  for i = #spots + 1, #dash.cards do
    dash.cards[i].spot, dash.cards[i].tooltip, dash.cards[i].onClick = nil, nil, nil
    dash.cards[i]:Hide()
  end
  local height
  if #spots == 0 then
    local text
    if view.activity then
      text = L["Ningún spot de esta actividad todavía."]
    elseif mine then
      text = L["Aún no has guardado ningún farmeo. Abre el Panel y graba una sesión: cada zona que farmees sale aquí como una tarjeta, con lo que rinde y lo que cae."]
    else
      text = L["Aún no hay spots de farmeo publicados. Los tuyos están en Mis farmeos."]
    end
    dash.empty.text:SetText(text)
    dash.empty:Show()
    height = BAR_H + 8 + 64
  else
    dash.empty:Hide()
    local rows = math.ceil(#spots / cols)
    height = BAR_H + 8 + rows * CARD_H + (rows - 1) * CARD_GAP
  end
  dash:SetHeight(height)
  return height, pending
end

-- Lo de una sesión que cae en un spot: el tiempo y el valor de sus tramos en esa zona
-- con esa actividad, o nil si no farmeó allí
local function SessionPart(s, mapID, activity)
  local time, money, items, found = 0, 0, {}, false
  for _, seg in ipairs(s.segs or {}) do
    local a = seg.mapID == mapID and type(seg.acts) == "table" and seg.acts[activity]
    if type(a) == "table" then
      found = true
      time = time + (seg.time or 0)
      money = money + (a.money or 0)
      for itemID, n in pairs(a.items or {}) do items[itemID] = (items[itemID] or 0) + n end
    end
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
--   │ sitio exacto donde         │
--   │ salen sus bichos o nodos   │
--   │ (un color por bicho) y tu  │   Tus sesiones, tu tiempo, niveles,
--   │ punto si estás en la zona  │   despojos por hora
--   └────────────────────────────┘
--   Lo que cae: objeto · por hora · % por despojo · valor por hora · % del valor
--   Dónde salen: bicho o nodo · niveles · lo que suelta de aquí
--   Sesiones en Tanaris · Minería (las tuyas; clic derecho: borrarla)
---------------------------------------------------------------------------
local MAP_W, MAP_H = 470, 313
local DETAIL_ROW = 22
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

-- Lo que enseña la vista de detalle de un spot (su clave "mapID:actividad" o el spot de
-- FarmData.Spots), o nil si ya no está:
--   { key, mapID, activity, zone, here, weekly, source ("community" | "own" | "both"),
--     figures = { perHour, ownPerHour, lootPerHour, moneyPerHour, rarePerHour,
--       ownSessions, ownTime, minLevel, maxLevel, lootsPerHour },
--     items = { { itemID, perHour, value, share (0-1), dropPct (0-100 o nil), rare } }
--       (por valor; los raros, fuera de lootPerHour y al final),
--     mobs = FarmData.SpotMobs (con color; las criaturas, solo las que despojaste aquí),
--     spawnKind ("npc" | "obj" | nil), mapNote / listNote (por qué no hay anillos o filas),
--     sessions = { { session, time, value } },
--     paths = { { points = { x1, y1, ... }, recent } } (tu recorrido, Farm.Path) }
-- El % por despojo es aproximado: unidades por despojo × 100 (hasta 100), de sesiones de
-- verdad: `lootsPerHour` del archivo (comunidad) o los despojos que apuntan tus sesiones
function FarmUI.Detail(spotOrKey)
  local spot = type(spotOrKey) == "table" and spotOrKey or FarmData.Spot(spotOrKey)
  if not spot then return nil end
  local f, row = spot.community, spot.own
  local own = Farm.SpotLoots(spot.mapID, spot.activity)
  local d = { spot = spot, key = spot.key, mapID = spot.mapID, activity = spot.activity,
    zone = Farm.ZoneName(spot.mapID, row and row.zone), here = spot.here, weekly = spot.weekly,
    source = (f and row) and "both" or (f and "community" or "own") }
  -- Lo de la comunidad: orientativo (false) o popular (true) (farm-popularity-meter); lo tuyo solo, nil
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
  if not d.spawnKind then
    d.listNote = L["La pesca y los cofres no tienen sitios fijos en el mapa."]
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
  local lo, hi
  for i, m in ipairs(d.mobs) do
    m.color = MOB_COLORS[(i - 1) % #MOB_COLORS + 1]
    if m.minLevel > 0 then lo = math.min(lo or m.minLevel, m.minLevel) end
    if m.maxLevel > 0 then hi = math.max(hi or m.maxLevel, m.maxLevel) end
  end
  local ownLootsPerHour = own.time >= Farm.MIN_RATE_TIME and own.loots * 3600 / own.time or nil
  d.figures = {
    perHour = f and spot.perHour or nil, ownPerHour = row and row.perHour or nil,
    lootPerHour = lootValue, moneyPerHour = moneyPerHour, rarePerHour = rareValue > 0 and rareValue or nil,
    ownSessions = row and row.sessions or nil, ownTime = row and row.time or nil,
    minLevel = (f and f.minLevel) or lo, maxLevel = (f and f.maxLevel) or hi,
    lootsPerHour = (f and f.lootsPerHour) or ownLootsPerHour,
  }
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

function FarmUI.OpenDetail(key)
  -- (otro spot: sus muestras empiezan por oro por hora y en la página 1)
  if key ~= view.detail then view.sampleOrder, view.samplePage = "gold", 1 end
  view.detail = key
  ES:RenderFarm()
end

-- Las muestras del detalle (farm-samples-in-addon): ordenar ("gold" | "date", vuelve a la
-- página 1) y cambiar de página
function FarmUI.SampleOrder(order)
  view.sampleOrder, view.samplePage = order == "date" and "date" or "gold", 1
  ES:RenderFarm()
end

function FarmUI.SamplePage(page)
  view.samplePage = math.max(1, math.floor(tonumber(page) or 1))
  ES:RenderFarm()
end

-- Las muestras de un farmeo de la comunidad para el detalle, con el orden y la página que
-- tocan (FarmData.SampleRows), o nil si no trae
function FarmUI.Samples(spot)
  local f = spot and spot.community
  if not (f and f.samples and #f.samples > 0) then return nil end
  local s = FarmData.SampleRows(f, view.sampleOrder, view.samplePage)
  view.samplePage = s.page
  return s
end

function FarmUI.CloseDetail()
  if not view.detail then return false end
  view.detail = nil
  ES:RenderFarm()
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
    if #mob.points == 0 then GameTooltip:AddLine(L["Sin datos de dónde sale en esta zona."], 0.6, 0.6, 0.6, true) end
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
  d.actIcon = d:CreateTexture(nil, "ARTWORK")
  d.actIcon:SetSize(22, 22)
  d.actIcon:SetPoint("LEFT", d.back, "RIGHT", 12, 0)
  d.actIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  d.title = Label(d, "", "GameFontNormalLarge")
  d.title:SetPoint("LEFT", d.actIcon, "RIGHT", 6, 0)
  d.tags = Label(d, "", "GameFontHighlightSmall")
  d.tags:SetPoint("LEFT", d.title, "RIGHT", 12, 0)
  d.tags:SetPoint("RIGHT", d, "TOPRIGHT", 0, -11)
  d.tags:SetJustifyH("LEFT")
  d.tags:SetWordWrap(false)
  -- El mapa
  d.map = CreateFrame("Frame", nil, d, "BackdropTemplate")
  d.map:SetPoint("TOPLEFT", 0, -(BAR_H + 8))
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
  d.mapNote = Label(d.art, "", "GameFontDisableSmall")
  d.mapNote:SetPoint("BOTTOMLEFT", 8, 8)
  d.mapNote:SetPoint("BOTTOMRIGHT", -8, 8)
  d.mapNote:SetJustifyH("LEFT")
  -- Las cifras, a la derecha del mapa
  d.figLabels, d.figValues = {}, {}
  d.figX = MAP_W + 8 + 14
  -- Lo de debajo: secciones de filas (lo que cae, dónde salen) y tus sesiones
  d.lootRows, d.mobRows = {}, {}
  d.lootTitle = Label(d, "", "GameFontNormal")
  d.lootHead = {}
  d.mobTitle = Label(d, "", "GameFontNormal")
  d.mobNote = Label(d, "", "GameFontDisableSmall")
  d.mobNote:SetJustifyH("LEFT")
  -- Las muestras (farm-samples-in-addon): título, orden, rango, tabla y páginas
  d.sampleRows, d.sampleHead = {}, {}
  d.sampleTitle = Label(d, "", "GameFontNormal")
  d.sampleRange = Label(d, "", "GameFontHighlightSmall")
  d.sampleRange:SetJustifyH("LEFT")
  local function SmallButton(text, w, onClick)
    local b = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
    b:SetSize(w, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  d.sortGold = SmallButton(L["Por oro por hora"], 130, function() FarmUI.SampleOrder("gold") end)
  d.sortDate = SmallButton(L["Por fecha"], 90, function() FarmUI.SampleOrder("date") end)
  d.sortDate:SetPoint("LEFT", d.sortGold, "RIGHT", 6, 0)
  d.prevPage = SmallButton("<", 28, function() FarmUI.SamplePage((view.samplePage or 1) - 1) end)
  d.nextPage = SmallButton(">", 28, function() FarmUI.SamplePage((view.samplePage or 1) + 1) end)
  d.pageText = Label(d, "", "GameFontHighlightSmall")
  d.pageText:SetPoint("LEFT", d.prevPage, "RIGHT", 8, 0)
  d.nextPage:SetPoint("LEFT", d.pageText, "RIGHT", 8, 0)
  d.listHost = CreateFrame("Frame", nil, d)
  d.listHost:SetSize(W, 1)
  d.listView = { content = d.listHost, rows = {} }
  page.detail = d
  return d
end

-- Una cifra de la columna de la derecha (fila i): etiqueta y valor
local function Figure(d, i, label, value)
  local Label = ES.UI.Label
  local l, v = d.figLabels[i], d.figValues[i]
  if not l then
    l = Label(d, "", "GameFontNormalSmall")
    l:SetPoint("TOPLEFT", d.figX, -(BAR_H + 12 + (i - 1) * 21))
    l:SetJustifyH("LEFT")
    v = Label(d, "", "GameFontHighlight")
    v:SetPoint("TOPRIGHT", d, "TOPRIGHT", -4, -(BAR_H + 10 + (i - 1) * 21))
    v:SetJustifyH("RIGHT")
    d.figLabels[i], d.figValues[i] = l, v
  end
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
  -- Sin pines: por qué
  d.mapNote:SetText(model.mapNote and (GREY .. model.mapNote .. "|r") or "")
end

local function PaintFigures(d, model)
  local fg = model.figures
  local i = 0
  local function Add(label, value) i = i + 1 Figure(d, i, label, value) end
  if fg.perHour then Add(L["Oro por hora"], PerHourText(fg.perHour)) end
  if fg.ownPerHour or model.source ~= "community" then Add(L["Tu oro por hora"], PerHourText(fg.ownPerHour)) end
  Add(L["Botín por hora"], PerHourText(fg.lootPerHour))
  Add(L["Dinero suelto"], PerHourText(fg.moneyPerHour))
  if fg.rarePerHour then Add(L["Raros (aparte)"], "~" .. PerHourText(fg.rarePerHour)) end
  if fg.ownSessions then Add(L["Tus sesiones"], tostring(fg.ownSessions)) end
  if fg.ownTime then Add(L["Tu tiempo"], Span(fg.ownTime)) end
  if fg.minLevel and fg.maxLevel then
    if fg.minLevel == fg.maxLevel then Add(L["Nivel"], tostring(fg.minLevel))
    else Add(L["Niveles"], string.format("%d-%d", fg.minLevel, fg.maxLevel)) end
  end
  Add(L["Despojos por hora"], (fg.lootsPerHour or 0) > 0 and string.format("%.0f", fg.lootsPerHour) or (GREY .. "—|r"))
  for k = i + 1, #d.figLabels do
    d.figLabels[k]:Hide()
    d.figValues[k]:Hide()
  end
  return BAR_H + 12 + i * 21
end

-- Una fila de las tablas de debajo del mapa: icono y textos en columnas
local function DetailRow(d, list, i)
  local row = list[i]
  if row then return row end
  local Label = ES.UI.Label
  row = CreateFrame("Button", nil, d)
  row:SetSize(ES.UI.LIST_WIDTH, DETAIL_ROW)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18)
  row.icon:SetPoint("LEFT", 4, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.cols = {}
  for c = 1, 5 do
    local fs = Label(row, "", c == 1 and "GameFontHighlightSmall" or "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    row.cols[c] = fs
  end
  row.icons = {}
  TipScripts(row)
  list[i] = row
  return row
end

-- Columnas de la tabla de lo que cae: { derecha, ancho } (la 1, el nombre, desde el icono)
local LOOT_COLS = { { 330, 300 }, { 430, 90 }, { 540, 100 }, { 660, 110 }, { 758, 90 } }
-- Sin datos de despojo, sin la columna «Por despojo» (farm-loot-table-honest)
local LOOT_COLS_NODROP = { [1] = { 330, 300 }, [2] = { 430, 90 }, [4] = { 560, 110 }, [5] = { 670, 90 } }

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

local function PaintLoot(d, model, y)
  d.lootTitle:ClearAllPoints()
  d.lootTitle:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  d.lootTitle:SetText(L["Lo que cae"])
  y = y + 20
  -- La cabecera es una fila más, sin icono
  local head = DetailRow(d, d.lootHead, 1)
  head:ClearAllPoints()
  head:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  -- «Por despojo» solo si algún objeto lo sabe (farm-loot-table-honest)
  local hasDrop = false
  for _, it in ipairs(model.items) do if it.dropPct then hasDrop = true end end
  local cols = hasDrop and LOOT_COLS or LOOT_COLS_NODROP
  d.lootHasDrop = hasDrop
  PlaceCols(head, cols)
  head.icon:Hide()
  local names = { L["Objeto"], L["Por hora"], L["Por despojo"], L["Valor por hora"], L["Parte del valor"] }
  for c, fs in ipairs(head.cols) do fs:SetText(GOLD .. names[c] .. "|r") end
  head.tooltip = function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_TOP")
    if hasDrop then
      GameTooltip:AddLine(L["Por despojo"])
      GameTooltip:AddLine(L["Aproximado: unidades que salen por cada despojo, de los farmeos publicados o de tus sesiones. Una pila de varias cuenta varias veces, hasta 100 %."], 1, 1, 1, true)
      GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine(L["Raros: objetos que salieron menos de 5 veces en todo el farmeo. Van aparte y no cuentan en el oro por hora, porque pueden haber caído por suerte."] .. " " .. L["Sus cifras son orientativas."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end
  head:Show()
  y = y + DETAIL_ROW
  local pending = {}
  for i, it in ipairs(model.items) do
    local row = DetailRow(d, d.lootRows, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
    PlaceCols(row, cols)
    row.icon:SetTexture(ItemIcon(it.itemID))
    row.icon:Show()
    local name, _, missing = ES.UI.ItemLabel(it.itemID, "#" .. it.itemID)
    if missing then pending[#pending + 1] = it.itemID end
    -- Los raros, orientativos: con pocas sesiones son casi suerte (farm-loot-table-honest). «~» y no
    -- «≈»: la fuente del juego quizá no lo tenga
    local approx = it.rare and "~" or ""
    row.cols[1]:SetText(it.rare and (name .. GREY .. ES.SEP .. L["raro · orientativo"] .. "|r") or name)
    row.cols[2]:SetText(approx .. string.format(L["%.1f/h"], it.perHour))
    row.cols[3]:SetText(it.dropPct and string.format("%.0f %%", it.dropPct) or (GREY .. "—|r"))
    row.cols[4]:SetText(approx .. PerHourText(it.value))
    row.cols[5]:SetText(string.format("%.0f %%", it.share * 100))
    row.itemID, row.perHour, row.value = it.itemID, it.perHour, it.value
    row.tooltip = ItemTip
    row:Show()
    y = y + DETAIL_ROW
  end
  for i = #model.items + 1, #d.lootRows do d.lootRows[i]:Hide() end
  if #model.items == 0 then
    head:Hide()
    d.lootTitle:SetText(L["Lo que cae"] .. GREY .. "  " .. L["Solo dinero suelto"] .. "|r")
    y = y - DETAIL_ROW
  end
  return y, pending
end

-- Columnas de la lista de bichos: nombre (tras la marca de color), niveles y tus despojos;
-- luego iconos
local MOB_COLS = { { 330, 300 }, { 420, 80 }, { 515, 90 } }

local function PaintMobs(d, model, y)
  d.mobTitle:ClearAllPoints()
  d.mobTitle:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  d.mobTitle:SetText(string.format(model.spawnKind == "obj" and L["Vetas y hierbas (%d)"]
    or model.spawnKind == "npc" and L["Bichos que despojas (%d)"] or L["Dónde salen (%d)"], #model.mobs))
  y = y + 20
  d.mobNote:ClearAllPoints()
  if #model.mobs == 0 then
    d.mobNote:SetPoint("TOPLEFT", d, "TOPLEFT", 4, -y)
    d.mobNote:SetPoint("RIGHT", d, "RIGHT", -4, 0)
    d.mobNote:SetText(model.listNote or L["Sin datos de dónde sale lo que cae aquí."])
    d.mobNote:Show()
    y = y + 18
  else
    d.mobNote:Hide()
  end
  for i, mob in ipairs(model.mobs) do
    local row = DetailRow(d, d.mobRows, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
    PlaceCols(row, MOB_COLS)
    row.icon:SetTexture(DOT)
    row.icon:SetTexCoord(0, 1, 0, 1)
    -- (sin sitios en el mapa, la marca apagada)
    row.icon:SetVertexColor(mob.color[1], mob.color[2], mob.color[3], #mob.points > 0 and 1 or 0.3)
    row.icon:Show()
    row.cols[1]:SetText(mob.name)
    row.cols[2]:SetText(mob.minLevel > 0 and string.format("%d-%d", mob.minLevel, math.max(mob.minLevel, mob.maxLevel)) or "")
    row.cols[3]:SetText(mob.kills and string.format(L["%d despojos"], mob.kills)
      or mob.perHour and string.format(L["%.1f/h"], mob.perHour) or "")
    for k = 1, MOB_ITEMS do
      local ic = row.icons[k]
      if not ic then
        ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(16, 16)
        ic:SetPoint("LEFT", row, "LEFT", 530 + (k - 1) * 19, 0)
        ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.icons[k] = ic
      end
      local itemID = mob.items[k]
      if itemID then ic:SetTexture(ItemIcon(itemID)) ic:Show() else ic:Hide() end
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
    y = y + DETAIL_ROW
  end
  for i = #model.mobs + 1, #d.mobRows do
    d.mobRows[i].mob = nil
    d.mobRows[i]:Hide()
  end
  return y
end

-- Columnas de la tabla de muestras: día, nivel, duración y oro por hora; luego los iconos
-- de lo que más cayó
local SAMPLE_COLS = { { 230, 200 }, { 300, 60 }, { 400, 90 }, { 530, 120 } }
local SAMPLE_ITEMS = 8
FarmUI.SAMPLE_ITEMS_X = 550

-- Una muestra en texto: el día (UTC, sin hora)
function FarmUI.SampleDay(day)
  return date and date("!%d/%m/%Y", day) or tostring(day)
end

local function SampleTooltip(r)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(FarmUI.SampleDay(r.day))
    GameTooltip:AddLine(string.format(L["Nivel %d"], r.level) .. ES.SEP .. Span(r.seconds), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(L["Oro por hora"] .. ": " .. PerHourText(r.perHour), 1, 1, 1)
    if r.outlier then GameTooltip:AddLine(L["Fuera de lo normal: no cuenta en el rango."], 0.6, 0.6, 0.6, true) end
    for _, it in ipairs(r.items) do
      GameTooltip:AddDoubleLine((ItemLabel(it.itemID)), string.format(L["%.1f/h"], it.perHour), 1, 1, 1, 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
  end
end

-- La sección «Muestras (N)» del detalle de un spot de la comunidad; sin muestras, nada
local function PaintSamples(d, model, y)
  local s = model.samples
  local parts = { d.sampleTitle, d.sampleRange, d.sortGold, d.sortDate, d.prevPage, d.nextPage, d.pageText }
  if not s then
    for _, p in ipairs(parts) do p:Hide() end
    if d.sampleHead[1] then d.sampleHead[1]:Hide() end
    for _, row in ipairs(d.sampleRows) do row:Hide() end
    return y
  end
  y = y + 12
  d.sampleTitle:ClearAllPoints()
  d.sampleTitle:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  d.sampleTitle:SetText(string.format(L["Muestras (%d)"], s.total))
  d.sampleTitle:Show()
  -- Orden: el que está puesto, apagado
  d.sortGold:ClearAllPoints()
  d.sortGold:SetPoint("TOPRIGHT", d, "TOPRIGHT", -(90 + 6), -(y - 2))
  d.sortGold:SetEnabled(s.order ~= "gold")
  d.sortDate:SetEnabled(s.order ~= "date")
  d.sortGold:Show()
  d.sortDate:Show()
  y = y + 22
  d.sampleRange:ClearAllPoints()
  d.sampleRange:SetPoint("TOPLEFT", d, "TOPLEFT", 4, -y)
  d.sampleRange:SetPoint("RIGHT", d, "RIGHT", -4, 0)
  d.sampleRange:SetText(s.range and string.format(L["Lo normal: de %s a %s por hora"],
    PerHourText(s.range.min), PerHourText(s.range.max)) or (GREY .. L["Con más muestras saldrá lo normal de este spot."] .. "|r"))
  d.sampleRange:Show()
  y = y + 18
  local head = DetailRow(d, d.sampleHead, 1)
  head:ClearAllPoints()
  head:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
  PlaceCols(head, SAMPLE_COLS)
  head.icon:Hide()
  local names = { L["Día"], L["Nivel"], L["Duración"], L["Oro por hora"], "" }
  for c, fs in ipairs(head.cols) do fs:SetText(GOLD .. names[c] .. "|r") end
  head.lootText = head.lootText or ES.UI.Label(head, "", "GameFontHighlightSmall")
  head.lootText:ClearAllPoints()
  head.lootText:SetPoint("LEFT", head, "LEFT", FarmUI.SAMPLE_ITEMS_X, 0)
  head.lootText:SetText(GOLD .. L["Lo que más cayó"] .. "|r")
  head:Show()
  y = y + DETAIL_ROW
  for i, r in ipairs(s.rows) do
    local row = DetailRow(d, d.sampleRows, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
    PlaceCols(row, SAMPLE_COLS)
    row.icon:Hide()
    row.cols[1]:SetText(FarmUI.SampleDay(r.day) .. (r.outlier and (GREY .. ES.SEP .. L["fuera de lo normal"] .. "|r") or ""))
    row.cols[2]:SetText(tostring(r.level))
    row.cols[3]:SetText(Span(r.seconds))
    row.cols[4]:SetText((r.outlier and GREY or "") .. PerHourText(r.perHour) .. (r.outlier and "|r" or ""))
    for k = 1, SAMPLE_ITEMS do
      local ic = row.icons[k]
      if not ic then
        ic = row:CreateTexture(nil, "ARTWORK")
        ic:SetSize(16, 16)
        ic:SetPoint("LEFT", row, "LEFT", FarmUI.SAMPLE_ITEMS_X + (k - 1) * 19, 0)
        ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.icons[k] = ic
      end
      local it = r.items[k]
      if it then ic:SetTexture(ItemIcon(it.itemID)) ic:Show() else ic:Hide() end
    end
    row.sample = r
    row.tooltip = SampleTooltip(r)
    row:Show()
    y = y + DETAIL_ROW
  end
  for i = #s.rows + 1, #d.sampleRows do
    d.sampleRows[i].sample = nil
    d.sampleRows[i]:Hide()
  end
  -- Páginas, de 10 en 10: solo si hay más de una
  if s.pages > 1 then
    y = y + 6
    d.prevPage:ClearAllPoints()
    d.prevPage:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
    d.pageText:SetText(string.format(L["Página %d de %d"], s.page, s.pages))
    d.prevPage:SetEnabled(s.page > 1)
    d.nextPage:SetEnabled(s.page < s.pages)
    d.prevPage:Show()
    d.nextPage:Show()
    d.pageText:Show()
    y = y + 22
  else
    d.prevPage:Hide()
    d.nextPage:Hide()
    d.pageText:Hide()
  end
  return y
end

-- Pinta la vista de detalle y devuelve su alto y los objetos que faltan por cargar
local function RenderDetail(page, model)
  local d = page.detail or CreateDetail(page)
  d.model = model
  d.actIcon:SetTexture(ACTIVITY_ICON[model.activity] or ICON)
  d.title:SetText(model.zone .. GREY .. ES.SEP .. FarmUI.ActivityName(model.activity) .. "|r")
  local tags = {}
  if model.here then tags[#tags + 1] = GREEN .. L["Estás aquí"] .. "|r" end
  if model.weekly then tags[#tags + 1] = GOLD .. L["de la semana"] .. "|r" end
  if model.popular ~= nil then tags[#tags + 1] = PopularityText(model.spot.community) end
  d.tags:SetText(table.concat(tags, GREY .. ES.SEP .. "|r"))
  PaintDetailMap(d, model)
  local figH = PaintFigures(d, model)
  local y = math.max(BAR_H + 8 + MAP_H + 8, figH) + 14
  local pending
  y, pending = PaintLoot(d, model, y)
  y = PaintMobs(d, model, y + 12)
  model.samples = FarmUI.Samples(model.spot)
  y = PaintSamples(d, model, y)
  -- Tus sesiones allí
  local lines = {}
  if model.spot.own then lines = FarmUI.SessionLines(model.spot) end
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
  page.subtitle:SetText(L["Los spots de farmeo: dónde farmear, cuánto rinde y lo que cae. Para grabar tu sesión, abre el Panel."])
  -- El único botón: abre (o cierra) el panel de sesión, el que graba
  page.panel = page.action
  page.panel:SetWidth(100)
  page.panel:SetText(L["Panel"])
  page.panel:SetScript("OnClick", function() FarmUI.TogglePanel() end)
  page.panel:Show()
  page.Render = function() ES:RenderFarm() end
  -- (pulsar la pestaña con la vista de detalle abierta: vuelve a las tarjetas)
  page.onReselect = function() FarmUI.CloseDetail() end
  page:SetScript("OnShow", page.Render)
  self.farmPage = page
end

function ES:RenderFarm()
  local page = self.farmPage
  if not page or not page:IsVisible() then return end
  local mine = view.mode == "mine"
  local spots = FarmUI.Spots()
  local counts = { spots = #FarmUI.Spots("spots"), mine = #FarmUI.Spots("mine") }
  -- La línea de estado: los avisos de la comunidad (en Spots de farmeo) o los precios
  local notice = not mine and FarmUI.CommunityNotice()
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
  local model = view.detail and FarmUI.Detail(view.detail)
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
  page.content:SetWidth(ES.UI.LIST_WIDTH)
  page.content:SetHeight(math.max(1, height))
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
--     zona, a la derecha del retrato
--     estado (el color de la letra) .................. cronómetro
--     Objetos            Objetos / hora
--     Total farmeado     Oro por hora
--     Dinero despojado .................................... dinero
--     lista del botín en el Inset: icono + nombre | xN | valor (v = vendedor)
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
local function StartStop()
  if Farm.Current() then
    local saved = Farm.Stop()
    if not saved then ES:Print(L["Sesión de farmeo sin botín: no se guarda."]) end
  else
    Farm.Start()
  end
end

local function PauseResume()
  if Farm.State() == "running" then Farm.Pause() else Farm.Resume() end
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

-- Dinero en corto para una línea estrecha: desde 1 oro, solo el oro; si no, hasta la plata
function FarmUI.ShortMoney(copper)
  copper = math.max(0, math.floor((tonumber(copper) or 0) + 0.5))
  if copper >= 10000 then return ES.Money(math.floor(copper / 10000 + 0.5) * 10000) end
  if copper >= 100 then return ES.Money(math.floor(copper / 100 + 0.5) * 100) end
  return ES.Money(copper)
end

local function CreatePanel()
  local p = Window(L["Sesión de farmeo"])
  p:SetSize(WIDTH, 300)
  p:Hide()
  p.CloseButton:SetScript("OnClick", function() FarmUI.HidePanel() end)

  p.zone = Text(p, "GameFontDisableSmall", "LEFT")
  p.zone:SetPoint("TOPLEFT", PORTRAIT_W, -TOP)
  p.zone:SetPoint("RIGHT", -PAD, 0)

  local statusY = -(TOP + LINE_H + 4)
  p.clock = Text(p, "GameFontHighlightLarge", "RIGHT")
  p.clock:SetPoint("TOPRIGHT", -PAD, statusY)
  p.status = Text(p, "GameFontGreenSmall", "LEFT")
  p.status:SetPoint("LEFT", PORTRAIT_W, 0)
  p.status:SetPoint("RIGHT", p.clock, "LEFT", -6, 0)
  p.status:SetPoint("BOTTOM", p.clock, "BOTTOM", 0, 1)

  -- Las cuatro fichas: Objetos, Objetos / hora, Total farmeado, Oro por hora
  local tilesY = statusY - 16 - SECTION_GAP - 2
  local tileW = (WIDTH - 2 * PAD - TILE_GAP) / 2
  p.tiles = { count = Stat(p, L["Objetos"]), countPerHour = Stat(p, L["Objetos / hora"]),
    value = Stat(p, L["Total farmeado"]), perHour = Stat(p, L["Oro por hora"]) }
  for i, key in ipairs({ "count", "countPerHour", "value", "perHour" }) do
    local tile, col, row = p.tiles[key], (i - 1) % 2, math.floor((i - 1) / 2)
    tile:SetWidth(tileW)
    tile:SetPoint("TOPLEFT", PAD + col * (tileW + TILE_GAP), tilesY - row * (TILE_H + TILE_GAP))
  end
  local moneyY = tilesY - 2 * TILE_H - TILE_GAP - SECTION_GAP
  local moneyLabel = Text(p, "GameFontNormalSmall", "LEFT")
  moneyLabel:SetPoint("TOPLEFT", PAD, moneyY)
  moneyLabel:SetText(L["Dinero despojado"])
  p.money = Text(p, "GameFontHighlightSmall", "RIGHT")
  p.money:SetPoint("RIGHT", -PAD, 0)
  p.money:SetPoint("TOP", moneyLabel, "TOP", 0, 0)

  -- La lista del botín, en el Inset con el fondo de la AH (si el cliente lo tiene)
  p.insetTop = moneyY - LINE_H - SECTION_GAP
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

  local function Button(text, onClick)
    local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    b:SetHeight(BUTTON_H)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  p.start = Button(L["Empezar"], StartStop)
  p.pause = Button(L["Pausa"], PauseResume)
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
  local bw = math.floor((WIDTH - 2 * PAD - 3 * gap) / 4)
  p.start:SetWidth(bw)
  p.pause:SetWidth(bw)
  p.reset:SetWidth(bw)
  p.zones:SetWidth(WIDTH - 2 * PAD - 3 * (bw + gap))
  p.start:SetPoint("BOTTOMLEFT", PAD, PAD)
  p.pause:SetPoint("LEFT", p.start, "RIGHT", gap, 0)
  p.reset:SetPoint("LEFT", p.pause, "RIGHT", gap, 0)
  p.zones:SetPoint("LEFT", p.reset, "RIGHT", gap, 0)
  p.Inset:SetPoint("BOTTOM", p.start, "TOP", 0, SECTION_GAP)

  -- Flecha junto a la ✕: plegar en la barra de una línea
  p.collapse = ArrowButton(p, "Down", L["Plegar"], function() FarmUI.SetCollapsed(true) end)
  p.collapse:SetPoint("RIGHT", p.CloseButton, "LEFT", 4, 0)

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

  -- Zona y estado; sin sesión, cómo empezar y la última
  if sum.state then
    p.zone:SetText(Location())
    p.status:SetText(sum.state == "running" and L["En marcha"] or L["En pausa"])
    p.clock:SetText(Clock(sum.seconds))
  else
    p.zone:SetText(L["Pulsa Empezar para farmear."])
    local last = FarmUI.LastSession()
    -- (en corto: con plata y cobre no cabía junto al reloj; captura de Bruno)
    p.status:SetText(last and string.format(L["Última: %s, %s/h"], FarmUI.ShortMoney(last.value),
      last.perHour and FarmUI.ShortMoney(last.perHour) or "-") or L["Sin sesión"])
    p.clock:SetText(Clock(last and last.seconds or 0))
  end
  TrySetFont(p.status, STATE_FONT[sum.state or "none"])

  local t = p.tiles
  local count = 0
  for _, it in ipairs(sum.items) do count = count + it.count end
  local countPerHour = sum.state and Farm.PerHour(count, sum.seconds)
  t.count.value:SetText(tostring(count))
  t.countPerHour.value:SetText(countPerHour and tostring(math.floor(countPerHour + 0.5)) or "")
  t.value.value:SetText(ES.Money(math.floor(sum.value + 0.5)))
  t.perHour.value:SetText(sum.perHour and ES.Money(math.floor(sum.perHour + 0.5)) or "")
  local note = sum.state and L["tras 1 min"] or "-"
  t.countPerHour.note:SetText(countPerHour and "" or note)
  t.perHour.note:SetText(sum.perHour and "" or note)
  p.money:SetText(ES.Money(sum.money))

  p.start:SetText(sum.state and L["Parar"] or L["Empezar"])
  p.pause:SetText(sum.state == "paused" and L["Reanudar"] or L["Pausa"])
  p.pause:SetEnabled(sum.state ~= nil)
  p.reset:SetEnabled(sum.state ~= nil)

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
  if db.collapsed then
    panel:Hide()
    mini:Show()
  else
    mini:Hide()
    PlacePanel()
    panel:Show()
  end
  FarmUI.RenderPanel()
end

function FarmUI.HidePanel()
  if panel then panel:Hide() end
  if mini then mini:Hide() end
  if ES.db then PanelDB().shown = nil end
end

function FarmUI.TogglePanel()
  if FarmUI.PanelShown() then FarmUI.HidePanel() else FarmUI.ShowPanel() end
end

-- Plegar (true) o desplegar (false). La esquina de arriba a la derecha se queda donde
-- estaba, así la flecha no se mueve. Se recuerda al volver a entrar
function FarmUI.SetCollapsed(on)
  if not panel then return end
  local db = PanelDB()
  db.collapsed = on or nil
  if on then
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
end

---------------------------------------------------------------------------
-- Aviso de zona de farmeo: al entrar en una zona con farmeos conocidos (los de la
-- comunidad o los tuyos), una línea en el chat con lo que rinde. Una vez por zona en
-- cada sesión de juego; se apaga en las opciones (ES.db.noFarmZoneNotice). Solo mira
-- la zona al cambiar de zona: no escucha botín ni chat.
---------------------------------------------------------------------------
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
  if ES.db.noFarmZoneNotice then return end
  local text, mapID = FarmUI.ZoneNotice()
  if not text or noticed[mapID] then return end
  noticed[mapID] = true
  ES:Print(text)
end
function FarmUI.ResetZoneNotices() noticed = {} end

-- (sus eventos se registran al entrar, solo con Farmeo encendido: ver arriba)
zoneFrame:SetScript("OnEvent", function() FarmUI.CheckZone() end)
