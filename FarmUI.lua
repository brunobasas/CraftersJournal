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
  "Farmeos de la comunidad",
  "Farmeos de la comunidad: disponibles con la app de Crafter's Journal compartiendo tus farmeos.",
  "Actualiza Crafter's Journal para ver los farmeos de la comunidad.",
  "Activa compartir en la app para recibir los farmeos de la semana.",
  "%d farmeos más con la membresía.",
  "Datos de hace %d días.",
  "Aún no hay farmeos de la comunidad.",
  "de la semana",
  "%d jugadores · %s · niveles %d-%d",
  "%d jugadores · %s",
  "%.1f/h",
  "Lo que saca la comunidad por hora:",
  "Dinero suelto",
  "Zona de farmeo: %s.",
  "Lo que cae aquí está en la pestaña Farmeo. /cj farm abre el panel para grabar tu sesión.",
  "Esta zona: %s",
  "comunidad",
  "tus farmeos",
  "Avisar al entrar en una zona de farmeo",
  "Al entrar en una zona con farmeos conocidos (los de la comunidad o los tuyos), lo dice en el chat con lo que rinde por hora. Una vez por zona en cada sesión de juego.",
}

local function Hours(h)
  return string.format(L["%d h"], math.floor((h or 0) + 0.5))
end

local function CommunityTooltip(f)
  return function(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(f.mapID) .. ES.SEP .. FarmUI.ActivityName(f.activity))
    GameTooltip:AddLine(L["Lo que saca la comunidad por hora:"], 1, 0.82, 0)
    for _, it in ipairs(f.items) do
      GameTooltip:AddDoubleLine((ItemLabel(it.itemID)), string.format(L["%.1f/h"], it.perHour), 1, 1, 1, 1, 1, 1)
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
  local lines = { { section = L["Farmeos de la comunidad"] } }
  local function Note(text, color)
    lines[#lines + 1] = { icon = ICON, title = (color or GREY) .. text .. "|r", sub = "", value = "", note = true }
  end
  if data.state == "none" then
    Note(L["Farmeos de la comunidad: disponibles con la app de Crafter's Journal compartiendo tus farmeos."])
    return lines, data
  elseif data.state == "update" then
    Note(L["Actualiza Crafter's Journal para ver los farmeos de la comunidad."], ORANGE)
    return lines, data
  elseif data.state == "sharing" then
    Note(L["Activa compartir en la app para recibir los farmeos de la semana."], ORANGE)
    return lines, data
  end
  if data.stale then Note(string.format(L["Datos de hace %d días."], data.ageDays), ORANGE) end
  if #data.farms == 0 then Note(L["Aún no hay farmeos de la comunidad."]) end
  local farms = {}
  for i, f in ipairs(data.farms) do farms[i] = { f = f, perHour = FarmData.PerHour(f) } end
  table.sort(farms, function(a, b)
    if a.perHour ~= b.perHour then return a.perHour > b.perHour end
    if a.f.mapID ~= b.f.mapID then return a.f.mapID < b.f.mapID end
    return a.f.activity < b.f.activity
  end)
  for _, e in ipairs(farms) do
    local f = e.f
    local sub
    if f.minLevel and f.maxLevel then
      sub = string.format(L["%d jugadores · %s · niveles %d-%d"], f.players, Hours(f.hours), f.minLevel, f.maxLevel)
    else
      sub = string.format(L["%d jugadores · %s"], f.players, Hours(f.hours))
    end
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
-- spot de farmeo (zona y actividad) con el mapa de la zona, el oro por hora, la
-- saturación (en «Mis farmeos», tus sesiones, tu tiempo y lo que sacaste) y una hilera
-- con lo que cae. Clic en una tarjeta: su vista de detalle (ver «Vista de detalle»).
--   [Spots de farmeo (n)][Mis farmeos (n)]  [Todas][iconos de actividad] [Orden]
--   ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐
--   │ mapa     │ │          │ │          │ │          │  CARD_W × CARD_H, 4 por fila
--   │ zona     │ │          │ │          │ │          │
--   │ 12g /h   │ ...
--   │ saturac. │
--   │ ▢▢▢▢▢▢   │
--   └──────────┘
local CARD_W, CARD_H, CARD_GAP, ART_H = 180, 206, 14, 92
local BAR_H = 26        -- la barra de filtros
local CARD_ITEMS = 6    -- objetos de la hilera de cada tarjeta
local ITEM_SIZE = 24
local TOOLTIP_ITEMS = 8 -- objetos en el tooltip de la tarjeta

-- Saturación: nombre y color de cada nivel (FarmData.SaturationLevel)
local SATURATION = ES.Localize({ [0] = "Sin datos", [1] = "Libre", [2] = "Tranquila", [3] = "Concurrida", [4] = "Saturada" })
local SATURATION_COLOR = {
  [1] = { 0.25, 0.85, 0.35 }, [2] = { 0.95, 0.85, 0.25 }, [3] = { 1, 0.55, 0.15 }, [4] = { 0.95, 0.25, 0.2 },
}
FarmUI.SATURATION = SATURATION

-- Lo elegido en la pestaña (hasta /reload): la vista ("spots" | "mine"), el filtro por
-- actividad, el orden y el spot cuyo detalle se ve (su clave, o nil: las tarjetas)
local view = { mode = "spots", activity = nil, sort = "gold", detail = nil }
FarmUI.view = view

local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end

function FarmUI.SaturationText(level)
  local c = SATURATION_COLOR[level]
  return (c and Hex(c) or GREY) .. (SATURATION[level] or SATURATION[0]) .. "|r"
end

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
  for i, file in ipairs(files) do
    local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
    local tx0, ty0 = c * TW, r * TH
    local x0, x1 = tx0, math.min(tx0 + TW, LW)
    local y1, y2 = math.max(ty0, y0), math.min(ty0 + TH, LH, y0 + visH)
    if x1 > x0 and y2 > y1 then
      tiles[#tiles + 1] = { file = file, x = x0 * scale, y = (y1 - y0) * scale, w = (x1 - x0) * scale, h = (y2 - y1) * scale,
        left = (x0 - tx0) / TW, right = (x1 - tx0) / TW, top = (y1 - ty0) / TH, bottom = (y2 - ty0) / TH }
    end
  end
  return #tiles > 0 and tiles or nil
end

-- Los spots de las tarjetas de una vista ("spots": los de la comunidad; "mine": los
-- tuyos, por oro por hora), con el filtro de la pestaña. Sin vista, la de la pestaña
function FarmUI.Spots(mode)
  mode = mode or view.mode
  if mode == "mine" then return FarmData.Spots({ source = "own", activity = view.activity }) end
  return FarmData.Spots({ source = "community", activity = view.activity, sort = view.sort })
end

local function SpotTooltip(spot)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone) .. ES.SEP .. FarmUI.ActivityName(spot.activity))
    local f, row = spot.community, spot.own
    if f then
      GameTooltip:AddDoubleLine(L["comunidad"], PerHourText(spot.perHour), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(string.format(L["%d jugadores · %s"], f.players, Hours(f.hours)), 0.8, 0.8, 0.8)
    end
    if row then
      GameTooltip:AddDoubleLine(L["tus farmeos"], PerHourText(row.perHour), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(Span(row.time) .. ES.SEP .. ES.Money(math.floor(row.value + 0.5)), 0.8, 0.8, 0.8)
    end
    if f then
      GameTooltip:AddLine(" ")
      GameTooltip:AddDoubleLine(L["Saturación"], FarmUI.SaturationText(spot.saturation), 1, 0.82, 0, 1, 1, 1)
      if spot.crowd then
        GameTooltip:AddLine(string.format(L["De media, coincides aquí con %.1f jugadores de la app a la vez."], spot.crowd), 0.6, 0.6, 0.6, true)
      else
        GameTooltip:AddLine(L["Sin datos de la comunidad: no se sabe cuánta gente farmea aquí."], 0.6, 0.6, 0.6, true)
      end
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
  -- Banda oscura abajo del mapa con el icono de la actividad y la zona
  card.band = card.art:CreateTexture(nil, "ARTWORK")
  card.band:SetPoint("BOTTOMLEFT")
  card.band:SetPoint("BOTTOMRIGHT")
  card.band:SetHeight(24)
  card.band:SetColorTexture(0, 0, 0, 0.62)
  card.actIcon = card.art:CreateTexture(nil, "OVERLAY")
  card.actIcon:SetSize(18, 18)
  card.actIcon:SetPoint("BOTTOMLEFT", 4, 3)
  card.actIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  card.zone = Label(card.art, "", "GameFontHighlight")
  card.zone:SetPoint("LEFT", card.actIcon, "RIGHT", 5, 0)
  card.zone:SetPoint("RIGHT", card.art, "RIGHT", -4, 0)
  card.zone:SetJustifyH("LEFT")
  card.zone:SetWordWrap(false)
  -- Etiquetas sobre el mapa: «Estás aquí» a la izquierda y «de la semana» a la derecha
  card.hereTag = Label(card.art, "", "GameFontNormalSmall")
  card.hereTag:SetPoint("TOPLEFT", 5, -5)
  card.weekTag = Label(card.art, "", "GameFontNormalSmall")
  card.weekTag:SetPoint("TOPRIGHT", -5, -5)
  -- Oro por hora, grande, y de dónde sale
  card.gold = Label(card, "", "GameFontNormalLarge")
  card.gold:SetPoint("TOPLEFT", card.art, "BOTTOMLEFT", 4, -8)
  card.gold:SetPoint("RIGHT", -8, 0)
  card.gold:SetJustifyH("LEFT")
  card.source = Label(card, "", "GameFontDisableSmall")
  card.source:SetPoint("TOPLEFT", card.gold, "BOTTOMLEFT", 0, -4)
  card.source:SetPoint("RIGHT", -8, 0)
  card.source:SetJustifyH("LEFT")
  card.source:SetWordWrap(false)
  -- Saturación: medidor de 4 segmentos y su nombre
  card.satLabel = Label(card, "", "GameFontDisableSmall")
  card.satLabel:SetPoint("TOPLEFT", card.source, "BOTTOMLEFT", 0, -8)
  card.meter = {}
  for i = 1, 4 do
    local seg = card:CreateTexture(nil, "ARTWORK")
    seg:SetSize(14, 6)
    if i == 1 then seg:SetPoint("LEFT", card.satLabel, "RIGHT", 6, 0) else seg:SetPoint("LEFT", card.meter[i - 1], "RIGHT", 2, 0) end
    card.meter[i] = seg
  end
  card.satText = Label(card, "", "GameFontHighlightSmall") -- (su sitio, en StyleCard)
  -- La hilera de objetos
  card.items = {}
  for i = 1, CARD_ITEMS do
    local b = CreateFrame("Button", nil, card)
    b:SetSize(ITEM_SIZE + 2, ITEM_SIZE + 2)
    b:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8 + (i - 1) * (ITEM_SIZE + 2 + 3), 9)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetScript("OnEnter", function(self) ItemTip(self) CardBorder(card, true) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() CardBorder(card, false) end)
    card.items[i] = b
  end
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
  card.actIcon:SetTexture(ACTIVITY_ICON[spot.activity] or ICON)
  card.zone:SetText(Farm.ZoneName(spot.mapID, spot.own and spot.own.zone) .. GREY .. ES.SEP .. FarmUI.ActivityName(spot.activity) .. "|r")
  card.hereTag:SetText(spot.here and (GREEN .. L["Estás aquí"] .. "|r") or "")
  card.weekTag:SetText(spot.weekly and (GOLD .. L["de la semana"] .. "|r") or "")
  card.gold:SetText(PerHourText(spot.perHour))
  local f, row = spot.community, spot.own
  card.satText:ClearAllPoints()
  if f then
    card.source:SetText(string.format(L["%d jugadores · %s"], f.players, Hours(f.hours)))
    -- Saturación: el medidor y su nombre
    card.satLabel:SetText(L["Saturación"])
    local c = SATURATION_COLOR[spot.saturation]
    for i, seg in ipairs(card.meter) do
      if c and i <= spot.saturation then seg:SetColorTexture(c[1], c[2], c[3], 1) else seg:SetColorTexture(1, 1, 1, 0.12) end
      seg:Show()
    end
    card.satText:SetPoint("LEFT", card.meter[4], "RIGHT", 6, 0)
    card.satText:SetText(FarmUI.SaturationText(spot.saturation))
  else
    -- Lo tuyo: sesiones y tiempo, y en lugar de la saturación lo que sacaste
    card.source:SetText(string.format(L["%d sesiones · %s"], row and row.sessions or 0, Span(row and row.time or 0)))
    card.satLabel:SetText(L["Valor del botín"])
    for _, seg in ipairs(card.meter) do seg:Hide() end
    card.satText:SetPoint("LEFT", card.satLabel, "RIGHT", 6, 0)
    card.satText:SetText(ES.Money(math.floor((row and row.value or 0) + 0.5)))
  end
  local pending = {}
  for i, b in ipairs(card.items) do
    local it = spot.items[i]
    if it then
      b.itemID, b.perHour, b.value = it.itemID, it.perHour, it.value
      b.icon:SetTexture(ItemIcon(it.itemID))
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

-- La barra de arriba de las tarjetas: las dos vistas, filtro por actividad y orden
local function CreateDash(page)
  local Label = ES.UI.Label
  local dash = CreateFrame("Frame", nil, page.content)
  dash:SetPoint("TOPLEFT", 0, 0)
  dash:SetSize(ES.UI.LIST_WIDTH, BAR_H)
  dash.spots = ModeButton(dash, "spots")
  dash.spots:SetPoint("TOPLEFT", 0, 0)
  dash.mine = ModeButton(dash, "mine")
  dash.mine:SetPoint("LEFT", dash.spots, "RIGHT", 4, 0)
  dash.sort = CreateFrame("Button", nil, dash, "UIPanelButtonTemplate")
  dash.sort:SetSize(130, 22)
  dash.sort:SetPoint("TOPRIGHT", 0, 0)
  dash.sort:SetScript("OnClick", function()
    view.sort = view.sort == "quiet" and "gold" or "quiet"
    ES:RenderFarm()
  end)
  dash.filters = {}
  local acts = { false }
  for _, a in ipairs(Farm.ACTIVITIES) do acts[#acts + 1] = a end
  for i = #acts, 1, -1 do
    local b = FilterButton(dash, acts[i] or nil, function(self)
      view.activity = self.activity
      ES:RenderFarm()
    end)
    local right = dash.filters[#dash.filters]
    if right then b:SetPoint("RIGHT", right, "LEFT", -3, 0) else b:SetPoint("RIGHT", dash.sort, "LEFT", -10, 0) end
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
  -- (los tuyos van siempre por oro por hora: no tienen saturación)
  dash.sort:SetText(view.sort == "quiet" and L["Menos saturados"] or L["Más oro por hora"])
  dash.sort:SetShown(not mine)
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
      text = L["Aún no hay spots de farmeo: llegan con los farmeos de la comunidad. Los tuyos están en Mis farmeos."]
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
--   [Volver]  Tanaris · Minería   Estás aquí · de la semana · comunidad y tus farmeos
--   ┌────────────────────────────┐   Oro por hora (comunidad) ........ 12g/h
--   │ el mapa de la zona, con un │   Tu oro por hora ................. 10g/h
--   │ anillo por cada sitio donde│   Botín por hora / Dinero suelto...
--   │ salen sus bichos o nodos   │   Saturación, jugadores, sesiones, horas
--   │ (un color por bicho) y tu  │   Tus sesiones, tu tiempo, niveles,
--   │ punto si estás en la zona  │   despojos por hora
--   └────────────────────────────┘
--   Lo que cae: objeto · por hora · % por despojo · valor por hora · % del valor
--   Dónde salen: bicho o nodo · niveles · lo que suelta de aquí
--   Sesiones en Tanaris · Minería (las tuyas; clic derecho: borrarla)
---------------------------------------------------------------------------
local MAP_W, MAP_H = 470, 313
local DETAIL_ROW = 22
local MAX_RINGS = 160     -- anillos en el mapa, como mucho
local MOB_ITEMS = 8       -- iconos de lo que suelta cada bicho en su fila
local MAX_PATHS = 5       -- recorridos de tus sesiones en el mapa, como mucho
local MAX_LINES = 1500    -- trozos de línea de los recorridos, como mucho
local MEDIA = "Interface\\AddOns\\CraftersJournal\\Media\\"
local RING, DOT = MEDIA .. "Farm\\Ring", MEDIA .. "Assistant\\Dot"
-- Un color por bicho o nodo (anillos y su marca en la lista)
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
--     figures = { perHour, ownPerHour, lootPerHour, moneyPerHour, saturation, crowd,
--       players, sessions, hours, ownSessions, ownTime, minLevel, maxLevel, lootsPerHour },
--     items = { { itemID, perHour, value, share (0-1), dropPct (0-100 o nil) } } (por valor),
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
  local moneyPerHour = (f and f.moneyPerHour) or (row and row.money * 3600 / math.max(row.time, 1)) or 0
  local communityRate = {}
  for _, it in ipairs(f and f.items or {}) do communityRate[it.itemID] = it.perHour end
  local lootValue = 0
  for _, it in ipairs(spot.items) do lootValue = lootValue + it.value end
  local total = lootValue + moneyPerHour
  d.items = {}
  for _, it in ipairs(spot.items) do
    local pct
    if f and f.lootsPerHour and communityRate[it.itemID] then pct = FarmData.DropPct(communityRate[it.itemID], f.lootsPerHour) end
    if not pct and own.loots > 0 then pct = FarmData.DropPct(own.items[it.itemID], own.loots) end
    d.items[#d.items + 1] = { itemID = it.itemID, perHour = it.perHour, value = it.value,
      share = total > 0 and it.value / total or 0, dropPct = pct }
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
  local rings = 0
  for _, m in ipairs(d.mobs) do rings = rings + #m.circles end
  if not d.spawnKind then
    d.listNote = L["La pesca y los cofres no tienen sitios fijos en el mapa."]
    d.mapNote = d.listNote
  elseif d.spawnKind == "npc" and not killed and not communityMobs and not row then
    d.listNote = L["La comunidad aún no dice qué bichos se matan aquí."]
    d.mapNote = d.listNote
  elseif d.spawnKind == "npc" and not killed and not communityMobs then
    d.listNote = L["Graba una sesión nueva para ver aquí los bichos que matas."]
    d.mapNote = d.listNote
  elseif #d.mobs == 0 then
    d.listNote = L["Sin datos de dónde sale lo que cae aquí."]
    d.mapNote = d.listNote
  elseif rings == 0 then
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
    lootPerHour = lootValue, moneyPerHour = moneyPerHour,
    saturation = f and spot.saturation or nil, crowd = spot.crowd,
    players = f and f.players or nil, sessions = f and f.sessions or nil, hours = f and f.hours or nil,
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
  view.detail = key
  ES:RenderFarm()
end

function FarmUI.CloseDetail()
  if not view.detail then return false end
  view.detail = nil
  ES:RenderFarm()
  return true
end

local function MobTooltip(mob)
  return function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    GameTooltip:AddLine(mob.name, mob.color[1], mob.color[2], mob.color[3])
    if mob.minLevel > 0 then
      GameTooltip:AddLine(string.format(L["Nivel %d-%d"], mob.minLevel, math.max(mob.minLevel, mob.maxLevel)), 0.8, 0.8, 0.8)
    end
    if mob.kills then GameTooltip:AddLine(string.format(L["%d despojos"], mob.kills), 1, 1, 1) end
    if mob.perHour then
      GameTooltip:AddLine(L["Despojos por hora"] .. ": " .. string.format(L["%.1f/h"], mob.perHour), 1, 1, 1)
    end
    if #mob.circles == 0 then GameTooltip:AddLine(L["Sin datos de dónde sale en esta zona."], 0.6, 0.6, 0.6, true) end
    if #mob.items > 0 then
      GameTooltip:AddLine(L["Suelta de lo que cae aquí:"], 1, 0.82, 0)
      for _, itemID in ipairs(mob.items) do GameTooltip:AddLine((ItemLabel(itemID)), 1, 1, 1) end
    end
    GameTooltip:Show()
  end
end

local function TipScripts(f)
  f:SetScript("OnEnter", function(self) if self.tooltip then self.tooltip(self) end end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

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
  d.tiles, d.rings, d.lines = {}, {}, {}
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
  -- Un anillo por cada sitio de cada bicho o nodo (los más poblados primero)
  local n = 0
  for _, mob in ipairs(model.mobs) do
    for _, c in ipairs(mob.circles) do
      if n >= MAX_RINGS then break end
      n = n + 1
      local ring = d.rings[n]
      if not ring then
        ring = CreateFrame("Button", nil, d.art)
        ring.tex = ring:CreateTexture(nil, "ARTWORK")
        ring.tex:SetAllPoints()
        ring.tex:SetTexture(RING)
        TipScripts(ring)
        d.rings[n] = ring
      end
      local px, py, scale = FarmUI.MapPoint(model.mapID, MAP_W, MAP_H, c.x, c.y)
      local size = math.max(10, 2 * c.r * scale)
      ring:ClearAllPoints()
      ring:SetSize(size, size)
      ring.size, ring.px, ring.py = size, px, py
      ring:SetPoint("CENTER", d.art, "TOPLEFT", px, -py)
      ring.tex:SetVertexColor(mob.color[1], mob.color[2], mob.color[3], 0.95)
      ring.mob, ring.tooltip = mob, MobTooltip(mob)
      ring:Show()
    end
  end
  for i = n + 1, #d.rings do
    d.rings[i].mob, d.rings[i].tooltip = nil, nil
    d.rings[i]:Hide()
  end
  d.ringsShown = n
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
  -- Sin anillos: por qué
  d.mapNote:SetText(model.mapNote and (GREY .. model.mapNote .. "|r") or "")
end

local function PaintFigures(d, model)
  local fg = model.figures
  local i = 0
  local function Add(label, value) i = i + 1 Figure(d, i, label, value) end
  if fg.perHour then Add(L["Oro por hora (comunidad)"], PerHourText(fg.perHour)) end
  if fg.ownPerHour or model.source ~= "community" then Add(L["Tu oro por hora"], PerHourText(fg.ownPerHour)) end
  Add(L["Botín por hora"], PerHourText(fg.lootPerHour))
  Add(L["Dinero suelto"], PerHourText(fg.moneyPerHour))
  if fg.saturation then Add(L["Saturación"], FarmUI.SaturationText(fg.saturation)) end
  if fg.crowd then Add(L["Jugadores a la vez"], string.format("%.1f", fg.crowd)) end
  if fg.players then Add(L["Jugadores"], tostring(fg.players)) end
  if fg.sessions then Add(L["Sesiones"], tostring(fg.sessions)) end
  if fg.hours then Add(L["Horas"], Hours(fg.hours)) end
  if fg.ownSessions then Add(L["Tus sesiones"], tostring(fg.ownSessions)) end
  if fg.ownTime then Add(L["Tu tiempo"], Span(fg.ownTime)) end
  if fg.minLevel and fg.maxLevel then Add(L["Niveles"], string.format("%d-%d", fg.minLevel, fg.maxLevel)) end
  Add(L["Despojos por hora"], fg.lootsPerHour and string.format("%.0f", fg.lootsPerHour) or (GREY .. "—|r"))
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
  PlaceCols(head, LOOT_COLS)
  head.icon:Hide()
  local names = { L["Objeto"], L["Por hora"], L["Por despojo"], L["Valor por hora"], L["Parte del valor"] }
  for c, fs in ipairs(head.cols) do fs:SetText(GOLD .. names[c] .. "|r") end
  head.tooltip = function(frame)
    GameTooltip:SetOwner(frame, "ANCHOR_TOP")
    GameTooltip:AddLine(L["Por despojo"])
    GameTooltip:AddLine(L["Aproximado: unidades que salen por cada despojo, de sesiones de verdad (las de la comunidad o las tuyas). Una pila de varias cuenta varias veces, hasta 100 %."], 1, 1, 1, true)
    GameTooltip:Show()
  end
  head:Show()
  y = y + DETAIL_ROW
  local pending = {}
  for i, it in ipairs(model.items) do
    local row = DetailRow(d, d.lootRows, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -y)
    PlaceCols(row, LOOT_COLS)
    row.icon:SetTexture(ItemIcon(it.itemID))
    row.icon:Show()
    local name, _, missing = ES.UI.ItemLabel(it.itemID, "#" .. it.itemID)
    if missing then pending[#pending + 1] = it.itemID end
    row.cols[1]:SetText(name)
    row.cols[2]:SetText(string.format(L["%.1f/h"], it.perHour))
    row.cols[3]:SetText(it.dropPct and string.format("%.0f %%", it.dropPct) or (GREY .. "—|r"))
    row.cols[4]:SetText(PerHourText(it.value))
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
    row.icon:SetTexture(RING)
    row.icon:SetTexCoord(0, 1, 0, 1)
    -- (sin sitios en el mapa, la marca apagada)
    row.icon:SetVertexColor(mob.color[1], mob.color[2], mob.color[3], #mob.circles > 0 and 1 or 0.3)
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
    row.mob, row.tooltip = mob, MobTooltip(mob)
    row:Show()
    y = y + DETAIL_ROW
  end
  for i = #model.mobs + 1, #d.mobRows do
    d.mobRows[i].mob = nil
    d.mobRows[i]:Hide()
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
  tags[#tags + 1] = GREY .. (model.source == "both" and L["comunidad y tus farmeos"]
    or model.source == "community" and L["comunidad"] or L["tus farmeos"]) .. "|r"
  d.tags:SetText(table.concat(tags, GREY .. ES.SEP .. "|r"))
  PaintDetailMap(d, model)
  local figH = PaintFigures(d, model)
  local y = math.max(BAR_H + 8 + MAP_H + 8, figH) + 14
  local pending
  y, pending = PaintLoot(d, model, y)
  y = PaintMobs(d, model, y + 12)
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

-- Las cifras de arriba de la pestaña, según la vista:
--   Spots de farmeo: cuántos spots se ven, el mejor oro por hora y el de la zona en la
--     que estás (el mejor de sus spots)
--   Mis farmeos: en cuántas zonas, tu tiempo farmeado y tu mejor oro por hora
local STAT_KEYS = { "first", "second", "third" }
local STAT_LABELS = {
  spots = { "Spots", "Mejor spot", "Esta zona" },
  mine = { "Zonas", "Tiempo farmeado", "Mejor oro por hora" },
}

function FarmUI.Stats(spots, mode)
  local best, here
  for _, s in ipairs(spots) do
    if s.perHour and (not best or s.perHour > best) then best = s.perHour end
    if s.here and s.perHour and (not here or s.perHour > here) then here = s.perHour end
  end
  if mode == "mine" then
    local zones, n, time = {}, 0, 0
    for _, s in ipairs(spots) do
      if not zones[s.mapID] then zones[s.mapID], n = true, n + 1 end
      -- (cada actividad de un tramo cuenta el tramo entero, como en Farm.Zones)
      time = time + (s.own and s.own.time or 0)
    end
    return { tostring(n), Span(time), PerHourText(best) }
  end
  return { tostring(#spots), PerHourText(best), PerHourText(here) }
end

local function UpdateStats(page, spots)
  local labels, values = STAT_LABELS[view.mode] or STAT_LABELS.spots, FarmUI.Stats(spots, view.mode)
  for i, key in ipairs(STAT_KEYS) do
    if page.statLabels and page.statLabels[key] then page.statLabels[key]:SetText(L[labels[i]]) end
    page.stats[key]:SetText(values[i])
  end
end

function ES:CreateFarmPage(page)
  ES.UI.ListPage(page, L["Farmeo"], ICON, {
    { key = "first", label = "" }, { key = "second", label = "" }, { key = "third", label = "" },
  })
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
  UpdateStats(page, spots)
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
    p.status:SetText(last and string.format(L["Última: %s, %s/h"], ES.Money(math.floor(last.value + 0.5)),
      last.perHour and ES.Money(math.floor(last.perHour + 0.5)) or "-") or L["Sin sesión"])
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
