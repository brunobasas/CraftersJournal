local _, ES = ...
local L = ES.L
-- Estrella de lo que ha cambiado con las ventas, en el tooltip (smart-earn-sales; la de la fila, ES.UI.EARN_STAR)
local STAR_TIP = "|TInterface\\COMMON\\ReputationStar:14:14:0:0:32:32:0:16:0:16|t "
-- Icono del botón del calendario de lotes (tools/gen_calendar_icon.py)
ES.CALENDAR_ICON = "Interface\\AddOns\\CraftersJournal\\Media\\Earn\\Calendar"

-- Página "Ganar dinero": qué fabricar hoy con las recetas que sabes (Earn.lua),
-- el lote recomendado, lo que se vende al vendedor (aparte) y lo descartado
-- por las alertas de mercado.

local GREEN, GREY, ORANGE = "|cff40ff40", "|cff999999", "|cffff9933"
local MORE_IDEAS = 40 -- por sección, además del lote (Bruno 25-12: «todo lo que dé profit»)
local MAX_AVOIDED = 40
local MAX_LEARNABLE = 10
local STREAK_RIGHT = 266 -- (lo que hay a su derecha: calendario, asistente y botón)
local STREAK_W, STREAK_MIN = 200, 110 -- (la barra de la racha)
-- Franja de cifras bajo la cabecera, la línea de estado y la lista
-- La franja, en dos pisos (Bruno 16-12: «no cabe todo»): a la izquierda las dos cifras y
-- debajo la línea de estado; a la derecha, uno encima de otro, «Invertir como mucho» y
-- los dos mínimos, cada uno con su rótulo encima
local STRIP_GAP, STRIP_H, STATUS_GAP, LIST_GAP = 6, 84, 6, 8
-- Distancia de la cabecera a la lista (la línea de estado va dentro de la franja)
local function ListGap()
  return STRIP_GAP + STRIP_H + LIST_GAP
end
-- De dónde se aprende (los mismos textos que la ruta, ProfessionUI.lua)
local LEARN_LABEL = ES.Localize({ trainer = "instructor", vendor = "receta del vendedor", scroll = "pergamino AH", favor = "Merchant's Favor",
  quest = "misión", ah = "pergamino en la AH", owned = "pergamino en tus bolsas" })

local function ItemLabel(itemID, fallback)
  return ES.UI.ItemLabel(itemID, fallback)
end

-- Cuándo, con el reloj y la zona horaria del ordenador del jugador (date() del juego) y
-- su ajuste de 12 o 24 horas (reloj del juego): "hoy 18:40", "mañana 9:15 PM",
-- "viernes 14:30" (nombres del día del propio cliente) o "21/11 14:30" a más de 6 días.
-- nil si no hay date() (fuera del juego)
function ES.LocalTimeLabel(when, now)
  if not date then return nil end
  local t = date("*t", when)
  local use24 = true
  if GetCVarBool then
    local ok, v = pcall(GetCVarBool, "timeMgrUseMilitaryTime")
    if ok and v == false then use24 = false end
  end
  local clock = use24 and string.format("%02d:%02d", t.hour, t.min)
    or string.format("%d:%02d %s", (t.hour + 11) % 12 + 1, t.min, t.hour < 12 and "AM" or "PM")
  local day = date("%Y-%m-%d", when)
  if day == date("%Y-%m-%d", now) then return string.format(L["hoy %s"], clock) end
  if day == date("%Y-%m-%d", now + 86400) then return string.format(L["mañana %s"], clock) end
  if when - now < 6 * 86400 then
    local names = CALENDAR_WEEKDAY_NAMES
    return ((names and names[t.wday]) or date("%A", when)) .. " " .. clock
  end
  return date("%d/%m", when) .. " " .. clock
end

-- Rentabilidad de una línea: lo que deja sobre lo que inviertes, «12%» (nil sin inversión)
function ES.UI.EarnReturn(idea)
  if not idea or (idea.invest or 0) <= 0 or not idea.profit then return nil end
  return string.format("%d%%", math.floor(idea.profit / idea.invest * 100 + 0.5))
end

-- El sitio fijo donde se hace una receta con enfriamiento (Mooncloth, la única): dónde, para la fila
local MOONWELL = 883
local function PlaceTag(id)
  local list = ES.Data and ES.Data.StationRecipes
  return list and list[id] == MOONWELL and L[" · en un Moonwell"] or ""
end
ES.UI.EarnPlaceTag = PlaceTag

local function IdeaTooltip(idea)
  return function(row)
    local e = idea.e
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine((ItemLabel(e.itemID, e.recipe.name)))
    GameTooltip:AddLine(ES:ProfLabel(idea.profKey) .. ES.SEP .. e.recipe.name, 0.8, 0.8, 0.8)
    -- Azul o épica sabida que pide estación (Earn.KeepStation): qué estación
    if PlaceTag(e.id) ~= "" then
      GameTooltip:AddLine(L["Se fabrica junto a un Moonwell."], 1, 0.6, 0.2, true)
    elseif ES.Planner.NeedsStation(e.recipe, e.id) then
      local station = ES.Earn.StationName(e.recipe, e.id)
      GameTooltip:AddLine(station and string.format(L["Pide la estación %s."], station) or L["Pide una estación de fabricación."], 1, 0.6, 0.2, true)
      -- (de campamento: lo que cuesta una ya va en el lote, Earn.ChargeStation)
      if (idea.stationCost or 0) > 0 then
        GameTooltip:AddLine(string.format(L["Una cuesta %s: ya se cuenta en lo que inviertes."], ES.Money(idea.stationCost)), 0.8, 0.8, 0.8, true)
      end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(e.qty > 1 and string.format(L["Materiales (1 fabricación = %s uds):"], ES.Num(e.qty)) or L["Materiales (1 fabricación):"], 1, 0.82, 0)
    for _, rg in ipairs(e.reagents or {}) do
      GameTooltip:AddDoubleLine(string.format("%dx %s", rg.qty, (ItemLabel(rg.item, L["Objeto "] .. rg.item))), ES.Money(rg.cost), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    local W = { 0.8, 0.8, 0.8, 1, 1, 1 }
    -- Lo que se cobra es por unidad; si una fabricación da varias, también lo de todas
    -- (que cuadre con el coste y el beneficio por fabricación)
    local function Sale(unit)
      if (e.qty or 1) <= 1 then return ES.Money(unit) end
      return ES.Money(unit) .. GREY .. " ×" .. e.qty .. " = |r" .. ES.Money(unit * e.qty)
    end
    GameTooltip:AddDoubleLine(L["Coste por fabricación"], ES.Money(e.cost), unpack(W))
    if idea.sellWhere == "ah" then
      -- Lo mínimo (Bruno): a cuánto se anuncia (el precio de 24 h), cuántas hay y lo que queda
      GameTooltip:AddDoubleLine(L["Se vende en 24 h a"], ES.Money(idea.price or e.ahPrice or e.ahMin), unpack(W))
      GameTooltip:AddDoubleLine(L["A la venta ahora"], string.format(L["%d subastas, %d uds"], e.listings, e.quantity), unpack(W))
      GameTooltip:AddDoubleLine(string.format(L["Te queda (-%d%% de comisión)"], e.cut * 100),
        Sale(idea.pricing and idea.pricing.low or e.ahNet), unpack(W))
      -- El depósito no se resta (se devuelve al vender): lo que arriesgas si no se vende
      if (e.deposit or 0) > 0 then
        GameTooltip:AddDoubleLine(L["Depósito (se devuelve al vender)"], ES.Money(e.deposit * (e.qty or 1)), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
      end
    else
      GameTooltip:AddDoubleLine(L["Vendedor te paga"], Sale(e.vendor), unpack(W))
    end
    local unitProfit = idea.pricing and (idea.sellWhere == "ah" and idea.pricing.profit or e.vendor * (e.qty or 1) - e.cost) or e.profit
    GameTooltip:AddDoubleLine(L["Beneficio por fabricación"], GREEN .. "+" .. ES.Money(unitProfit) .. "|r", unpack(W))
    if idea.crafts then
      GameTooltip:AddLine(" ")
      if idea.forced then
        GameTooltip:AddLine(string.format(L["Fabrica %d: la metiste tú en el lote aunque las alertas dicen evitar. Con el - por debajo de 1 vuelve a su sección."],
          idea.crafts), 1, 0.6, 0.2, true)
      elseif idea.custom then
        GameTooltip:AddLine(string.format(L["Fabrica %d: la cantidad la elegiste tú (recomendadas: %d). Vuelve a la recomendada con el siguiente escaneo."],
          idea.crafts, idea.recommended or idea.crafts), 1, 0.82, 0, true)
        if idea.recommended and idea.wanted > idea.recommended then
          GameTooltip:AddLine(L["Más de lo recomendado: si no se venden, tienes el oro parado y puedes perder depósitos al caducar."], 1, 0.6, 0.2, true)
        end
      else
        GameTooltip:AddLine(string.format(L["Fabrica %d: %s"], idea.crafts, idea.why or ""), 1, 0.82, 0, true)
      end
      if idea.why2 then GameTooltip:AddLine(idea.why2, 0.6, 1, 0.6, true) end
      if idea.cdUnknown then
        GameTooltip:AddLine(L["No se sabe aún si su enfriamiento está listo: al abrir la profesión se comprueba (si no lo está, sale del lote)."], 1, 0.6, 0.2, true)
      end
      -- Lo intermedio que fabricas tú (de lo que compras): hay que hacerlo antes. Si
      -- no, la lista de compra pedía Heavy Stone sin decir que es para hacer el Heavy
      -- Blasting Powder que pide la receta (CurseForge)
      local first = {}
      for _, a in ipairs(idea.actions or {}) do
        if a.kind == "craft" and a.item ~= e.itemID and (a.qty or 0) > 0 then
          -- (de otra profesión, como fundir con Minería: se dice cuál)
          first[#first + 1] = string.format("%d× %s", math.ceil(a.qty - 0.001), (ItemLabel(a.item, "#" .. a.item)))
            .. (a.prof and (" (" .. ES:ProfLabel(a.prof) .. ")") or "")
        end
      end
      if #first > 0 and idea.crafts > 0 then
        GameTooltip:AddLine(string.format(L["Antes, fabrica tú: %s (la lista de compra pide sus materiales)."], table.concat(first, ", ")),
          1, 0.82, 0, true)
      end
      if idea.crafts > 0 then
        GameTooltip:AddDoubleLine(L["Inviertes"], ES.Money(idea.invest), unpack(W))
        -- De eso, lo que ya llevas: no lo pagas, pero cuenta a precio de la AH
        local bags = ES.Earn.FromBags(ES.Earn.Shopping({ idea }))
        if bags.value > 0 then
          GameTooltip:AddDoubleLine(L["  ya lo tienes"], ES.Money(bags.value), 0.6, 1, 0.6, 0.6, 1, 0.6)
        end
        GameTooltip:AddDoubleLine((idea.made or 0) > 0 and L["Beneficio de las que fabricas"] or L["Beneficio si se venden todas"],
          GREEN .. "+" .. ES.Money(idea.profit) .. "|r", unpack(W))
        -- Lo que deja sobre lo que inviertes (CurseForge: «un 10% de rentabilidad»), sin opción
        if (idea.invest or 0) > 0 then
          GameTooltip:AddDoubleLine(L["Rentabilidad"], ES.UI.EarnReturn(idea), unpack(W))
        end
        -- Con las que ya tienes: el lote entero (la cifra de la fila)
        if (idea.made or 0) > 0 and idea.lotProfit then
          GameTooltip:AddDoubleLine(string.format(L["  más las %d que ya tienes"], idea.made * math.max(1, e.qty or 1)),
            GREEN .. "+" .. ES.Money(idea.lotProfit - idea.profit) .. "|r", 0.6, 1, 0.6, 0.6, 1, 0.6)
          GameTooltip:AddDoubleLine(L["Beneficio del lote entero"], GREEN .. "+" .. ES.Money(idea.lotProfit) .. "|r", unpack(W))
        end
      end
      if idea.shaky and not idea.inBatch and not idea.small then
        GameTooltip:AddLine(L["Arriesgada: hoy da beneficio, pero con los precios de los últimos días no. Por eso no entra en el lote."], 1, 0.6, 0.2, true)
      end
      if idea.thin and not idea.small then
        GameTooltip:AddLine(L["Margen fino: un pequeño undercut se come el beneficio."], 1, 0.6, 0.2, true)
      end
    end
    -- Las de «También dan beneficio»: por qué no entran en el lote
    if idea.small and not idea.inBatch then
      GameTooltip:AddLine(" ")
      local why = idea.shaky and L["Arriesgada: hoy da beneficio, pero con los precios de los últimos días no. Por eso no entra en el lote."]
        or idea.small == "slow" and L["Al vendedor no compensa el tiempo de fabricar."]
        or ES.Earn.BelowMinText(idea.smallValue)
      GameTooltip:AddLine(why, 1, 0.6, 0.2, true)
    end
    -- Lo que dicen tus ventas (nota de la app, Earn.SalesHint): también en las que salen del lote por ellas
    do
      local hint = idea.salesHint
      if hint then
        if not idea.crafts then GameTooltip:AddLine(" ") end
        -- Qué ha hecho la parte de las ventas con esta receta, y de dónde sale (tus ventas o tu subasta)
        if ES.Earn.IsSmart(idea) then
          local community = hint.s == "hot" or hint.s == "cold"
          GameTooltip:AddLine(STAR_TIP .. (community and L["Con las ventas de tu subasta"] or L["Con tus ventas"]), 1, 0.82, 0.25)
          if hint.c then
            GameTooltip:AddLine(string.format(community and L["14 días, en tu subasta: se vendieron %d de %d anunciadas."]
              or L["14 días: vendiste %d de %d anunciadas."], hint.k, hint.c), 0.9, 0.9, 0.9, true)
          end
          if not idea.salesAvoid and (idea.lotProfit or idea.profit or 0) > 0 and (idea.crafts or 0) > 0 then
            GameTooltip:AddDoubleLine(L["Esperas ganar"], GREEN .. "+" .. ES.Money(idea.lotProfit or idea.profit) .. "|r", 1, 0.82, 0, 1, 1, 1)
          end
        end
        if hint.p > 0 then GameTooltip:AddDoubleLine(L["Tu precio real de venta (14 días)"], ES.Money(hint.p), 1, 0.82, 0, 1, 1, 1) end
        if idea.realPrice then
          GameTooltip:AddLine(string.format(L["Cuenta con tu precio: en la subasta hoy sale a %s, pero tú lo vendes más barato."],
            ES.Money(idea.price or e.ahPrice or e.ahMin or 0)), 0.6, 1, 0.6, true)
        end
        if hint.n > 0 and not idea.listed then GameTooltip:AddLine(string.format(L["Ya tienes unas %d anunciadas."], hint.n), 1, 0.6, 0.2, true) end
        if hint.s == "loss" then
          GameTooltip:AddLine(L["Con lo que pagaste por sus materiales, venderla te ha dejado menos de lo que costaba."], 1, 0.6, 0.2, true)
        end
        if idea.salesAvoid and not idea.forced then
          GameTooltip:AddLine(L["Fuera del lote por tus ventas de 14 días."], 1, 0.6, 0.2, true)
        elseif idea.slowCut then
          GameTooltip:AddLine(L["Se fabrica la mitad: se te vende poco."], 1, 0.6, 0.2, true)
        end
        if hint.s == "hot" or hint.s == "cold" then
          GameTooltip:AddLine(hint.s == "hot" and L["En tu subasta, entre los jugadores de Crafter's Journal, se vende casi todo lo que se anuncia (14 días)."]
            or L["En tu subasta, entre los jugadores de Crafter's Journal, casi nada de lo que se anuncia se vende (14 días)."], 0.6, 1, 0.6, true)
        elseif hint.w ~= 1 and not idea.salesAvoid then
          GameTooltip:AddLine(hint.w > 1 and L["Sube en la lista: se te vende bien."] or L["Baja en la lista: se te queda en la subasta."], 0.6, 1, 0.6, true)
        end
        local wd, wh = ES.Earn.SalesWhen()
        if wd then
          local days = {}
          for name in string.gmatch(L["lunes,martes,miércoles,jueves,viernes,sábados,domingos"], "[^,]+") do days[#days + 1] = name end
          GameTooltip:AddLine(string.format(L["Lo tuyo se vende más los %s, de %d:00 a %d:00 (hora del reino): anúncialo un poco antes."],
            days[wd + 1] or "?", wh, (wh + 3) % 24), 0.6, 1, 0.6, true)
        end
      end
    end
    if idea.learnable then
      GameTooltip:AddLine(" ")
      GameTooltip:AddDoubleLine(string.format(L["Aprender (%s)"], LEARN_LABEL[e.learnSource] or "?"),
        (e.learnCost or 0) > 0 and ES.Money(e.learnCost) or (GREY .. "?|r"), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddLine(idea.canLearn and string.format(L["Pide %s %d: ya puedes aprenderla."], ES:ProfLabel(idea.profKey), idea.need)
        or string.format(L["Pide %s %d (tienes %d)."], ES:ProfLabel(idea.profKey), idea.need, idea.rank),
        idea.canLearn and 0.4 or 1, idea.canLearn and 1 or 0.6, idea.canLearn and 0.4 or 0.2, true)
      if idea.payback then
        GameTooltip:AddLine(string.format(idea.cooldown and L["Tiene enfriamiento (una cada vez): lo que cuesta aprenderla se recupera en %d fabricaciones."]
          or L["Lo que cuesta aprenderla se recupera en %d fabricaciones."], idea.payback), 0.8, 0.8, 0.8, true)
      end -- (sin eso, el enfriamiento lo dice el reloj de la fila: AlertTag)
    end
    -- Del mercado, solo el veredicto (las señales, en la pestaña de la AH)
    if idea.sellWhere == "ah" and idea.verdict then
      GameTooltip:AddDoubleLine(L["Mercado"], ES.Market.LABELS[idea.verdict], 1, 0.82, 0, 1, 1, 1)
      -- Evitada solo por TSM: por qué, que el veredicto puede ser «bien» (Discord 21-12)
      local _, long = ES.UI.EarnTSMReason(idea)
      if long then GameTooltip:AddLine(long, 1, 0.6, 0.2, true) end
      -- (en «las alertas dicen evitar»: el + de la fila la mete en el lote igualmente)
      if (idea.verdict == "avoid" or idea.tsmAvoid or idea.salesAvoid) and not idea.forced and not idea.cooldown and idea.ctx then
        GameTooltip:AddLine(L["Con el + de la fila la metes en el lote igualmente."], 0.5, 0.8, 1, true)
      end
    end
    if not idea.learnable and not idea.small and (idea.crafts or 0) > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(string.format(L["Clic: fabricar %d."], idea.crafts), 0.5, 0.8, 1, true)
    end
    if idea.shopping then
      GameTooltip:AddLine(L["Clic derecho: añadir sus materiales a la lista de compra."], 0.5, 0.8, 1, true)
    end
    GameTooltip:Show()
  end
end
ES.EarnIdeaTooltip = IdeaTooltip -- (pruebas)

ES.UI.EarnTooltip = IdeaTooltip -- (también la ventana junto a la profesión, CraftWindowUI.lua)

-- ✕ de una fila: quitar la receta de Ganar dinero (se recupera con la fila del final)
local function HideRecipe(line, id)
  line.onSkip = function()
    ES.Earn.SetHidden(id, true)
    ES:RenderEarn()
    if ES.CraftWindow and ES.CraftWindow.Refresh then ES.CraftWindow:Refresh() end
  end
  line.skipTitle = L["Quitar de Ganar dinero"]
  line.skipTip = L["No volver a proponer esta receta aquí: por ejemplo, si pide una estación que no tienes. Se recupera con la fila de recetas quitadas, al final de la lista."]
  return line
end

-- Lo de una fabricación entre las unidades que da (Shadow Oil da 2): para las cifras
-- "/u", junto al precio de la AH, que es de una. Antes salía el coste de una
-- fabricación como "/u" y parecía vender con pérdida (CurseForge: aceites de Alquimia)
local function PerUnit(e, copper)
  return math.floor(copper / math.max(1, e.qty or 1) + 0.5)
end

-- "5× Shadow Oil (10 uds)": las fabricaciones y, si cada una da varias, las unidades
local function CraftsTitle(e, crafts, name)
  local title = string.format("%d× %s", crafts, name)
  if (e.qty or 1) > 1 then title = title .. GREY .. string.format(L[" (%d uds)"], crafts * e.qty) .. "|r" end
  return title
end

-- Aviso pegado al objeto (openspec earn-hold-up-and-hierarchy, D5): como mucho uno, tras
-- el nombre. «inflado» en gris si el precio de ahora en la AH está muy por encima del
-- habitual (Market:FairPrice) o un reloj si la receta tiene enfriamiento; inflado manda
local CLOCK = "|TInterface\\Icons\\INV_Misc_PocketWatch_01:12:12:0:0:64:64:5:59:5:59|t"
local function AlertTag(inflated, cooldown)
  if inflated then return " " .. GREY .. L["inflado"] .. "|r" end
  if cooldown then return " " .. CLOCK end
  return ""
end
ES.UI.EarnAlertTag = AlertTag -- (pruebas)
local function IdeaAlert(idea)
  local fair = idea.e and idea.e.fair
  return AlertTag(idea.sellWhere == "ah" and fair and fair.inflated, idea.cooldown)
end

-- Por qué TSM deja una receta fuera del lote (idea.tsmAvoid, Earn:Ideas): texto corto
-- para la fila y largo para el tooltip, o nil. Las señales pueden decir «bien» y la
-- receta salir en «las alertas dicen evitar» sin decir por qué (Discord 21-12)
local function TSMReason(idea)
  if not idea.tsmAvoid then return nil end
  local s = idea.signals
  local d = s and s.demand
  if d and d.flag then
    return L["TSM: poca demanda"], string.format(L["Demanda (TSM, región): ~%s vendidos al día, tasa de venta %s"],
      ES.Market.Dec(d.sold or 0), ES.Market.Dec(d.rate or 0))
  end
  local price = idea.price or idea.e.ahPrice or idea.e.ahMin
  if d and d.avg and price then
    return L["TSM: se vende más barato"], string.format(L["TSM: en la región se vende de media a %s, bastante menos que los %s con los que se cuenta aquí."],
      ES.Money(d.avg), ES.Money(price))
  end
  return L["TSM: se vende más barato"]
end
ES.UI.EarnTSMReason = TSMReason

-- Lo que dicen tus ventas (nota de la app, Earn.SalesHint): una marca corta en la fila
local function HintTag(hint)
  if not hint then return "" end
  if hint.s == "sells" then return GREEN .. L[" · se te vende"] .. "|r" end
  if hint.s == "slow" then return ORANGE .. L[" · se te vende poco"] .. "|r" end
  if hint.s == "stuck" then return ORANGE .. L[" · no se te vende"] .. "|r" end
  if hint.s == "loss" then return ORANGE .. L[" · pierdes dinero"] .. "|r" end
  if hint.s == "hot" then return GREEN .. L[" · se vende en tu subasta"] .. "|r" end
  if hint.s == "cold" then return ORANGE .. L[" · no se vende en tu subasta"] .. "|r" end
  return ""
end
ES.UI.EarnHintTag = HintTag

local function IdeaLineBase(idea, dim)
  local e = idea.e
  local name, texture = ItemLabel(e.itemID, e.recipe.name)
  -- (en la AH, al precio con el que se cuenta: el de 24 h; evitada por TSM, el motivo)
  local tsmShort = TSMReason(idea)
  -- (con tu precio real de venta, earn-real-sell-price: lo dice en dorado en vez del de la AH)
  local priceLabel = idea.realPrice and ("|cffffd100" .. string.format(L["tu precio %s/u"], ES.Money(idea.realPrice)) .. "|r")
    or string.format(L["AH %s/u"], ES.Money(idea.price or e.ahPrice or e.ahMin))
  -- La fila nunca se corta (Bruno 24-12): si no cabe, el dibujo de la fila (ProfessionUI, subAlt) prueba
  -- versiones más cortas: sin las marcas (están en el tooltip y en la estrella), sin el veredicto y sin la profesión
  local function Where(level)
    if idea.sellWhere ~= "ah" then return string.format(L["vendedor %s/u"], ES.Money(e.vendor)) end
    local w = priceLabel
    if level < 2 then
      w = w .. ES.SEP .. (tsmShort and (ORANGE .. tsmShort .. "|r") or ES.Market.LABELS[idea.verdict])
    end
    if level < 1 then
      -- (fuera del lote porque no aguanta: dice eso y no el margen; Bruno 25-12 no veía por qué no entraba)
      local risky = idea.shaky and not idea.inBatch
      w = w .. (risky and (ORANGE .. L[" · arriesgada"] .. "|r") or idea.thin and (ORANGE .. L[" · margen fino"] .. "|r") or "")
        .. ES.UI.EarnHintTag(idea.salesHint)
        .. (idea.listed and (GREY .. string.format(L[" · %d anunciadas"], idea.listed) .. "|r") or "")
    end
    return w
  end
  local function Base(level)
    if level >= 3 then return string.format(L["coste %s/u · %s"], ES.Money(PerUnit(e, e.cost)), Where(level)) end
    return string.format(L["%s · coste %s/u · %s"], ES:ProfLabel(idea.profKey), ES.Money(PerUnit(e, e.cost)), Where(level))
  end
  local function Alts(extra) return { Base(1) .. extra, Base(2) .. extra, Base(3) .. extra } end
  local sub = Base(0)
  local extra = ""
  if dim then
    -- «Las alertas dicen evitar»: el + la mete en el lote con una fabricación, como en «Más
    -- opciones» (Bruno 21-12: «¿cómo las vuelvo a poner donde elijo cantidades?»)
    local onStep
    if not idea.cooldown and not idea.nowOnly and idea.sellWhere == "ah" and idea.ctx then
      onStep = function(delta)
        if delta <= 0 then return end
        ES.Earn.StepQuantity(idea, delta)
        if ES.RenderEarn then ES:RenderEarn() end
      end
    end
    return { icon = texture or 134400, title = GREY .. (name or e.recipe.name) .. "|r" .. IdeaAlert(idea), sub = sub, subAlt = Alts(""),
      value = GREY .. "+" .. ES.Money(PerUnit(e, idea.smallProfit or e.profit)) .. "/u|r", item = e.itemID, tooltip = IdeaTooltip(idea), onStep = onStep }
  end
  -- Clic: abre la receta en la ventana de la profesión y fabrica las que tocan, como
  -- los pasos de la ruta (ES:CraftRecipe: con la ventana cerrada, el primer clic la
  -- abre y el segundo fabrica; como mucho, las que dan los materiales que llevas)
  local onClick, onRightClick
  if not idea.learnable and (idea.crafts or 0) > 0 then
    onClick = function() ES:CraftRecipe(e.id, idea.crafts) end
  end
  if idea.shopping then
    -- Venta al vendedor: cada línea, su propia lista de compra (una por receta y día).
    -- Clic derecho: el clic es fabricar
    onRightClick = function()
      local day = date and date("%d/%m") or ""
      ES:AddToShopping("money", string.format(L["Ganar dinero: %d× %s"], idea.crafts, name or e.recipe.name), idea.shopping,
        { key = e.id .. ":" .. day, minusBags = true })
    end
  end
  -- Lote de la AH: botones − y + para elegir tú cuántas (Earn.StepQuantity). Por
  -- encima de lo recomendado, se dice en naranja
  local onStep
  if idea.cooldown then
    extra = extra .. PlaceTag(e.id)
    -- (lista: lo dice el reloj del nombre, AlertTag; sin saber aún, se avisa)
    if idea.cdUnknown then extra = extra .. ORANGE .. L[" · enfriamiento: ¿listo?"] .. "|r" end
  elseif idea.inBatch and idea.sellWhere == "ah" then
    onStep = function(delta)
      ES.Earn.StepQuantity(idea, delta)
      if ES.RenderEarn then ES:RenderEarn() end
    end
    if idea.custom and idea.recommended and idea.wanted > idea.recommended then
      extra = extra .. ORANGE .. string.format(L[" · más de lo recomendado (%d)"], idea.recommended) .. "|r"
    end
  end
  -- «Más opciones con beneficio»: el + la mete en el lote con una fabricación más (se
  -- queda como elegida por ti hasta el siguiente escaneo). Sin botón nuevo (Bruno 15-12);
  -- el −, nada: aún no está en el lote
  if not onStep and not idea.cooldown and not idea.inBatch and idea.sellWhere == "ah" and idea.ctx then
    onStep = function(delta)
      if delta <= 0 then return end
      ES.Earn.StepQuantity(idea, delta)
      if ES.RenderEarn then ES:RenderEarn() end
    end
  end
  -- El beneficio, el del lote entero (no baja al fabricar); lo que ya tienes, como progreso
  if (idea.made or 0) > 0 then
    local q = math.max(1, e.qty or 1)
    extra = extra .. GREEN .. string.format(L[" · tienes %d/%d"], idea.made * q, (idea.made + idea.crafts) * q) .. "|r"
  end
  -- La rentabilidad, en la propia fila junto al beneficio («+34s · 12%»; Bruno 21-12: en el
  -- tooltip quedaba escondida). Sin opción: el mínimo sigue siendo el de oro por receta
  local value = ES.UI.Signed(-(idea.lotProfit or idea.profit))
  local pct = ES.UI.EarnReturn(idea)
  if pct then value = value .. "|cff999999" .. ES.SEP .. pct .. "|r" end
  return { icon = texture or 134400, title = CraftsTitle(e, idea.crafts, name or e.recipe.name) .. IdeaAlert(idea), sub = sub .. extra, subAlt = Alts(extra),
    value = value, item = e.itemID, tooltip = IdeaTooltip(idea), onClick = onClick,
    onRightClick = onRightClick, onStep = onStep }
end

-- La estrella dorada de las recetas que han cambiado con las ventas (smart-earn-sales)
local STAR = "|TInterface\\COMMON\\ReputationStar:12:12:0:0:32:32:0:16:0:16|t "
ES.UI.EARN_STAR = STAR

-- Cada idea, con su ✕ para quitarla de Ganar dinero. Las que ha cambiado la parte de las ventas (nota de la
-- app): borde dorado y estrella delante del nombre (Bruno 24-12: «que se note cuándo actúa»)
local function IdeaLine(idea, dim)
  local line = HideRecipe(IdeaLineBase(idea, dim), idea.e.id)
  if ES.Earn.IsSmart(idea) then
    line.smart = true
    line.title = STAR .. line.title
  end
  return line
end
ES.UI.EarnIdeaLine = IdeaLine -- (pruebas)

-- Una línea del lote empezado (Earn.ActiveBatch): sus fabricaciones con el avance
-- («3/15 hechas»), dónde se vende y lo que deja, a los precios de cuando lo empezaste.
-- Clic: fabricar las que quedan, como las filas del lote de hoy
local function BatchLine(line)
  local fallback = ES:DataItemName(line.itemID) or (L["Objeto "] .. line.itemID)
  local name, texture = ItemLabel(line.itemID, fallback)
  name = name or fallback
  local left = ES.Earn.BatchLeft(line)
  local finished = left == 0
  local qty = math.max(1, tonumber(line.qty) or 1)
  local price = tonumber(line.price) or 0
  local where = line.sellWhere == "vendor" and string.format(L["vendedor %s/u"], ES.Money(price))
    or string.format(L["AH %s/u"], ES.Money(price))
  local progress = string.format("%d/%d", line.done, line.crafts)
  local sub = (finished and GREEN or ORANGE) .. string.format(L["%s hechas"], progress) .. "|r" .. ES.SEP
    .. (line.profKey and ES.Data[line.profKey] and (ES:ProfLabel(line.profKey) .. ES.SEP) or "") .. where .. PlaceTag(line.recipeID)
  local title = string.format("%d× %s", line.crafts, name)
  if qty > 1 then title = title .. GREY .. string.format(L[" (%d uds)"], line.crafts * qty) .. "|r" end
  return {
    icon = texture or 134400, title = (finished and (GREY .. title .. "|r") or title) .. AlertTag(line.inflated, line.cooldown), sub = sub,
    value = ES.UI.Signed(-(tonumber(line.profit) or 0)), item = line.itemID,
    batchLine = line, progress = progress, -- (pruebas)
    onClick = left > 0 and function() ES:CraftRecipe(line.recipeID, left) end or nil,
    tooltip = function(row)
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:AddLine(name)
      GameTooltip:AddLine(string.format(L["%s hechas"], progress), 1, 0.82, 0)
      GameTooltip:AddLine(L["Cuenta cada fabricación de esta receta desde que empezaste el lote. Anunciar o vender lo fabricado no la deshace."], 0.8, 0.8, 0.8, true)
      if line.buy[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(qty > 1 and string.format(L["Materiales (1 fabricación = %s uds):"], ES.Num(qty)) or L["Materiales (1 fabricación):"], 1, 0.82, 0)
        for _, b in ipairs(line.buy) do
          if type(b) == "table" and b.itemID then
            local per = tonumber(b.per) or 0
            GameTooltip:AddDoubleLine(string.format("%s× %s", ES.Num(math.floor(per * 100 + 0.5) / 100),
              (ItemLabel(b.itemID, L["Objeto "] .. b.itemID))), ES.Money(math.floor((tonumber(b.unit) or 0) * per + 0.5)), 1, 1, 1, 1, 1, 1)
          end
        end
      end
      if left > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Clic: "] .. string.format(L["fabricar las %d que quedan"], left) .. ".", 0.5, 0.8, 1, true)
      end
      GameTooltip:Show()
    end,
  }
end

-- La barra de la racha (Earn.Streak): una sola barra con marco y cinco tramos; encima, los días y el total de lotes.
-- small: más baja, con los días a su izquierda
function ES.UI.StreakBar(parent, small)
  local b = CreateFrame("Button", nil, parent)
  b.days = ES.UI.Label(b, "", small and "GameFontHighlightSmall" or "GameFontNormal")
  b.days:SetJustifyH("LEFT")
  b.days:SetWordWrap(false)
  b.total = ES.UI.Label(b, "", "GameFontHighlightSmall")
  b.total:SetTextColor(0.75, 0.7, 0.62)
  b.total:SetWordWrap(false)
  b.frame = b:CreateTexture(nil, "BACKGROUND")
  b.frame:SetColorTexture(0.62, 0.47, 0.2, 1)
  b.segs = {}
  for i = 1, ES.Earn.STREAK do
    local s = { back = b:CreateTexture(nil, "BORDER"), fill = b:CreateTexture(nil, "ARTWORK") }
    s.fill:SetAllPoints(s.back)
    s.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    s.fill:SetVertexColor(1, 0.76, 0.15)
    b.segs[i] = s
  end
  -- (el marco asoma un punto alrededor y entre los tramos)
  function b:Place(width)
    local n = #self.segs
    local barW, barH = small and 85 or width, small and 10 or 14
    local segW = (barW - 1 - n) / n
    self:SetSize(width, small and 14 or 34)
    self.frame:ClearAllPoints()
    self.frame:SetSize(barW, barH)
    self.frame:SetPoint(small and "RIGHT" or "BOTTOMRIGHT")
    for i, s in ipairs(self.segs) do
      s.back:ClearAllPoints()
      s.back:SetSize(segW, barH - 2)
      s.back:SetPoint("TOPLEFT", self.frame, "TOPLEFT", 1 + (i - 1) * (segW + 1), -1)
    end
    self.days:ClearAllPoints()
    if small then
      self.days:SetPoint("RIGHT", self.frame, "LEFT", -7, 0)
      self.total:Hide()
    else
      self.days:SetPoint("BOTTOMLEFT", self.frame, "TOPLEFT", 1, 5)
      self.total:SetPoint("BOTTOMRIGHT", self.frame, "TOPRIGHT", -1, 5)
      self.days:SetPoint("RIGHT", self.total, "LEFT", -6, 0)
    end
  end
  function b:Render()
    local s = ES.Earn.Streak()
    self.streak = s
    self.days:SetText(string.format(L["Racha: %d"], s.days))
    self.days:SetTextColor(s.days > 0 and 1 or 0.6, s.days > 0 and 0.82 or 0.6, s.days > 0 and 0.25 or 0.6)
    self.total:SetText(string.format(L["Total: %d"], s.total))
    for i, seg in ipairs(self.segs) do
      -- (el de hoy, si falta, más claro)
      local next_ = not s.today and i == s.filled % #self.segs + 1
      seg.back:SetColorTexture(next_ and 0.36 or 0.1, next_ and 0.27 or 0.075, next_ and 0.1 or 0.05, 1)
      seg.fill:SetShown(i <= s.filled)
    end
  end
  b:SetScript("OnEnter", function(self)
    local s = self.streak
    if not s then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(string.format(L["Racha: %d"], s.days), 1, 0.82, 0)
    GameTooltip:AddLine(string.format(L["Total: %d"], s.total), 1, 1, 1)
    GameTooltip:AddLine(L["Termina un lote cada día, con cualquier personaje. Un día sin nada rentable que fabricar no la rompe."], 0.8, 0.8, 0.8, true)
    if s.today then GameTooltip:AddLine(L["Hoy: lote terminado"], 0.25, 1, 0.25)
    elseif s.days > 0 then GameTooltip:AddLine(L["Te falta el lote de hoy."], 1, 0.6, 0.2) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

function ES:CreateEarnPage(page)
  local Label = ES.UI.Label
  local head = ES.UI.CardHead(page, 70) -- (fondo y colores de Subir profesiones)
  local icon = head:CreateTexture(nil, "ARTWORK")
  icon:SetSize(44, 44)
  icon:SetPoint("LEFT", 12, 0)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local name = Label(head, L["Ganar dinero"], "GameFontNormalHuge")
  name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, 4)
  name:SetTextColor(0.96, 0.79, 0.25)
  page.subtitle = Label(head, "", "GameFontHighlightSmall")
  page.subtitle:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
  page.subtitle:SetPoint("RIGHT", -400, 0) -- (lo de la derecha: calendario, asistente y lote)
  page.subtitle:SetJustifyH("LEFT")
  page.subtitle:SetWordWrap(false)
  -- Iconos de tus profesiones (openspec earn-more-money, Bruno 19-12): bajo el título, como
  -- filtros; clic enciende o apaga la profesión en Ganar dinero (en gris, apagada). Se
  -- crean al pintar (RenderProfIcons); el subtítulo va a su derecha
  page.profIcons = {}
  page.titleLabel = name

  -- (el mínimo de beneficio va en sus deslizadores, debajo
  -- del tope; en las cifras grandes solo «Inviertes», Bruno 16-12)

  -- Empezar el lote de hoy (como «Empezar ruta») o dejar el empezado (openspec
  -- start-money-batch). Empezado, su lista está en la Lista de compra (viva: lo que falta
  -- para las fabricaciones que quedan) y el asistente lo sigue
  local addButton = CreateFrame("Button", nil, head, "UIPanelButtonTemplate")
  addButton:SetSize(170, 24)
  addButton:SetPoint("RIGHT", -12, 0)
  addButton:SetText(L["Empezar lote"])
  addButton:SetScript("OnClick", function()
    if ES.Earn.ActiveBatch() then ES.Earn.StopBatch() else ES.Earn.StartBatch() end
  end)
  addButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    if ES.Earn.ActiveBatch() then
      GameTooltip:AddLine(L["Dejar lote"], 1, 0.82, 0)
      GameTooltip:AddLine(L["Deja el lote empezado: su lista sale de la Lista de compra y aquí vuelve el lote de hoy. Lo que ya fabricaste se queda en tus bolsas."], 1, 1, 1, true)
    else
      GameTooltip:AddLine(L["Empezar lote"], 1, 0.82, 0)
      GameTooltip:AddLine(L["Fija el lote de hoy: sus líneas y precios ya no cambian con un escaneo nuevo. Su lista de compra pide en cada momento lo que falta para las fabricaciones que quedan, y el asistente te guía: comprar, fabricar y anunciar o vender."], 1, 1, 1, true)
      GameTooltip:AddLine(L["Cada fabricación de una receta del lote cuenta para su línea, también si la fabricas para otra cosa."], 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  addButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  page.addButton = addButton

  -- Asistente (Assistant.lua): junto a Dejar lote, solo con el lote empezado (ver
  -- RenderEarn). Abre o cierra el banner con el lote, también después de cerrarlo con su X
  local assistButton = CreateFrame("Button", nil, head, "UIPanelButtonTemplate")
  assistButton:SetSize(28, 24)
  assistButton:SetPoint("RIGHT", addButton, "LEFT", -6, 0)
  assistButton.icon = assistButton:CreateTexture(nil, "ARTWORK")
  assistButton.icon:SetPoint("TOPLEFT", 5, -4)
  assistButton.icon:SetPoint("BOTTOMRIGHT", -5, 4)
  assistButton.icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
  assistButton.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  assistButton:SetScript("OnClick", function()
    if ES.Assistant then ES.Assistant.ToggleFor(ES.Assistant.BATCH) end
  end)
  assistButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Asistente del lote"])
    GameTooltip:AddLine(L["Sigue el lote paso a paso en un banner pequeño, sin la ventana del addon: qué comprar, qué fabricar y qué anunciar o vender. Clic otra vez para cerrarlo."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  assistButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  assistButton:Hide()
  page.assistButton = assistButton

  -- Calendario de los lotes terminados (Earn.BatchDay): otro apartado de Ganar dinero, en
  -- lugar de la lista. Clic otra vez para volver
  local calButton = CreateFrame("Button", nil, head)
  calButton:SetSize(26, 26)
  calButton:SetPoint("RIGHT", addButton, "LEFT", -40, 0)
  -- (un icono de hoja de calendario, Media/Earn/Calendar.tga: franja roja con anillas y
  -- la hoja crema, con el día de hoy grande y oscuro en la parte blanca; con el lote de
  -- hoy terminado, un ✓ verde en la esquina)
  calButton.icon = calButton:CreateTexture(nil, "ARTWORK")
  calButton.icon:SetAllPoints()
  calButton.icon:SetTexture(ES.CALENDAR_ICON)
  calButton.glow = calButton:CreateTexture(nil, "HIGHLIGHT")
  calButton.glow:SetAllPoints()
  calButton.glow:SetTexture(ES.CALENDAR_ICON)
  calButton.glow:SetBlendMode("ADD")
  calButton.glow:SetAlpha(0.3)
  calButton.day = calButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  calButton.day:SetPoint("CENTER", calButton, "CENTER", 0, -4)
  calButton.day:SetTextColor(0.12, 0.08, 0.05)
  calButton.day:SetShadowOffset(0, 0)
  calButton:SetScript("OnMouseDown", function(self) self.icon:SetPoint("TOPLEFT", 1, -1); self.icon:SetPoint("BOTTOMRIGHT", 1, -1) end)
  calButton:SetScript("OnMouseUp", function(self) self.icon:SetAllPoints() end)
  calButton.done = calButton:CreateTexture(nil, "OVERLAY", nil, 7)
  calButton.done:SetSize(14, 14)
  calButton.done:SetPoint("BOTTOMRIGHT", calButton, "BOTTOMRIGHT", 5, -4)
  calButton.done:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  calButton.done:Hide()
  calButton:SetScript("OnClick", function()
    page.showCalendar = not page.showCalendar or nil
    ES:RenderEarn()
  end)
  calButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Calendario de lotes"])
    if ES.Earn.LastBatch(true) then GameTooltip:AddLine(L["Hoy: lote terminado"], 0.25, 1, 0.25) end
    GameTooltip:AddLine(L["Los días en que terminaste un lote, con su beneficio previsto. Clic otra vez para volver."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  calButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  page.calButton = calButton
  page.streak = ES.UI.StreakBar(head)
  page.streak:SetPoint("RIGHT", calButton, "LEFT", -18, 0)

  local strip = CreateFrame("Frame", nil, page)
  page.strip = strip
  strip:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 4, -STRIP_GAP)
  strip:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -4, -STRIP_GAP)
  strip:SetHeight(STRIP_H)
  page.stats = {}
  -- Las dos cifras (Bruno 15-12: «no se ve claro cuánto inviertes» y «mucho texto»): lo
  -- que inviertes en grande y blanco y, a su derecha, el beneficio en grande y verde (en
  -- ese orden, Bruno 15-12). Nada más: lo que ya llevas, lo que pagas, lo que vuelve y las
  -- fabricaciones, con el ratón
  page.investLabel = Label(strip, L["Inviertes"], "GameFontDisableSmall")
  page.investLabel:SetPoint("TOPLEFT", 6, -2)
  page.investLabel:SetJustifyH("LEFT")
  page.investLabel:SetWordWrap(false)
  page.stats.invest = Label(strip, "", "GameFontNormalHuge")
  page.stats.invest:SetPoint("TOPLEFT", page.investLabel, "BOTTOMLEFT", 0, -4)
  page.stats.invest:SetTextColor(1, 1, 1)
  page.stats.invest:SetJustifyH("LEFT")
  page.stats.invest:SetWordWrap(false)
  page.stats.profit = Label(strip, "", "GameFontNormalHuge")
  page.stats.profit:SetPoint("BOTTOMLEFT", page.stats.invest, "BOTTOMRIGHT", 36, 0)
  page.stats.profit:SetWordWrap(false)
  local profitLabel = Label(strip, L["Beneficio si se vende todo"], "GameFontDisableSmall")
  profitLabel:SetPoint("BOTTOMLEFT", page.stats.profit, "TOPLEFT", 0, 4)
  profitLabel:SetJustifyH("LEFT")
  profitLabel:SetWordWrap(false)
  page.profitLabel = profitLabel
  -- (el desglose, con el ratón sobre la cifra)
  page.investHover = CreateFrame("Frame", nil, strip)
  page.investHover:SetPoint("TOPLEFT", page.stats.invest, "TOPLEFT", 0, 0)
  page.investHover:SetPoint("BOTTOMRIGHT", page.stats.invest, "BOTTOMRIGHT", 0, 0)
  page.investHover:EnableMouse(true)
  page.investHover:SetScript("OnEnter", function(self)
    local info = page.investInfo
    if not info then return end
    local W = { 1, 1, 1, 1, 1, 1 }
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddDoubleLine(L["Inviertes"], ES.Money(info.invest), 1, 0.82, 0, 1, 1, 1)
    local bags = info.bags
    if bags and bags.value > 0 then
      GameTooltip:AddDoubleLine(L["En tus bolsas"], ES.Money(bags.value), unpack(W))
      GameTooltip:AddDoubleLine(L["Pagas"], ES.Money(math.max(0, info.invest - bags.value)), unpack(W))
    end
    GameTooltip:AddDoubleLine(L["Vuelve al venderlo todo"], ES.Money(math.max(0, info.back)), unpack(W))
    GameTooltip:AddDoubleLine(L["Fabricaciones"], tostring(info.crafts), unpack(W))
    if bags and bags.value > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(L["Ya tienes parte de los materiales"], 1, 0.82, 0)
      for i, it in ipairs(bags.items) do
        if i > 10 then break end
        GameTooltip:AddDoubleLine(string.format("%d× %s", it.n, (ItemLabel(it.itemID, "#" .. it.itemID))), ES.Money(it.value), 1, 1, 1, 1, 1, 1)
      end
      GameTooltip:AddLine(L["No los pagas, pero el beneficio los cuenta a lo que valen en la AH: venderlos es la otra opción. Contarlos gratis haría parecer rentable gastar materiales caros en cosas que valen menos."], 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  page.investHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Tope de lo que inviertes (Bruno 16-12: «la caja tiene que ser intuitiva y bonita»):
  -- a la derecha de la franja, «Invertir como mucho» y debajo la caja en oro (con su
  -- moneda) y unos valores de un clic (50 · 100 · 250 · 500 · Sin tope). Escribir y
  -- Intro, o salir de la caja, lo guarda; Esc deja el que había (Earn.SetBudget)
  local cap = CreateFrame("Frame", nil, strip)
  cap:SetSize(362, 38)
  cap:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -8, -2)
  cap.title = Label(cap, L["Invertir como mucho"], "GameFontDisableSmall")
  cap.title:SetPoint("TOPLEFT", 0, 0)
  local box = CreateFrame("EditBox", nil, cap, "InputBoxTemplate")
  box:SetSize(72, 22)
  box:SetPoint("TOPLEFT", cap.title, "BOTTOMLEFT", 6, -4)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(6)
  -- (centrada y con aire: Bruno 16-12, los dígitos y el cursor iban pegados al borde)
  box:SetJustifyH("CENTER")
  box:SetTextInsets(6, 6, 0, 0)
  box.coin = cap:CreateTexture(nil, "ARTWORK")
  box.coin:SetSize(13, 13)
  box.coin:SetPoint("LEFT", box, "RIGHT", 6, 0)
  box.coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  box.empty = Label(box, L["sin tope"], "GameFontDisableSmall")
  box.empty:SetPoint("CENTER", box, "CENTER", -3, 0)
  local G = 10000
  -- Los de un clic, según el oro que llevas (Bruno 16-12: «¿la gente que quiere hacer
  -- silvers no puede?»): con menos de 100g, 1 · 5 · 10 · 25; si no, 50 · 100 · 250 · 500
  local function Quick(list)
    local t = {}
    for _, g in ipairs(list) do t[#t + 1] = { value = g * G, text = tostring(g) } end
    t[#t + 1] = { value = "none", text = "Sin tope", width = 76 }
    return t
  end
  local function Apply(copper)
    if copper == ES.Earn.Budget() then box.Sync() return end
    ES.Earn.SetBudget(copper)
    ES:RenderEarn()
  end
  local function OnQuick(v)
    box:ClearFocus()
    Apply(v ~= "none" and v or nil)
  end
  cap.quickRich = ES.UI.Segmented(cap, Quick({ 50, 100, 250, 500 }), OnQuick, 44, 20)
  cap.quickPoor = ES.UI.Segmented(cap, Quick({ 1, 5, 10, 25 }), OnQuick, 44, 20)
  cap.quickRich:SetPoint("LEFT", box.coin, "RIGHT", 10, 0)
  cap.quickPoor:SetPoint("LEFT", box.coin, "RIGHT", 10, 0)
  cap.quick = cap.quickRich
  local function BudgetText()
    local b = ES.Earn.Budget()
    return b and tostring(math.floor(b / G)) or ""
  end
  function box.Sync()
    local b = ES.Earn.Budget()
    local poor = (GetMoney and GetMoney() or 0) < ES.Earn.POOR_GOLD
    cap.quick = poor and cap.quickPoor or cap.quickRich
    cap.quickPoor:SetShown(poor)
    cap.quickRich:SetShown(not poor)
    cap.quick:SetValue(b or "none") -- (un valor escrito a mano: ninguno marcado)
    if box:HasFocus() then return end
    box:SetText(BudgetText())
    box.empty:SetShown(box:GetText() == "")
  end
  box:SetScript("OnEditFocusGained", function(self) self.empty:Hide() self:HighlightText() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self)
    self:SetText(BudgetText())
    self:ClearFocus()
  end)
  box:SetScript("OnEditFocusLost", function(self)
    local g = tonumber(self:GetText())
    Apply(g and g > 0 and g * G or nil)
    box.Sync()
  end)
  local function CapTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(L["Invertir como mucho"], 1, 0.82, 0)
    GameTooltip:AddLine(L["El lote se llena primero con lo que más deja por cada oro que inviertes. Vacía: sin tope."], 1, 1, 1, true)
    GameTooltip:Show()
  end
  box:SetScript("OnEnter", CapTip)
  box:SetScript("OnLeave", function() GameTooltip:Hide() end)
  box.cap = cap
  page.budgetBox, page.budgetCap = box, cap
  -- Los dos mínimos (openspec earn-worth-crafting), uno al lado del otro debajo del tope y con su mismo
  -- aspecto: rótulo pequeño arriba y debajo el deslizador con el valor a su derecha
  local Earn = ES.Earn
  local function MinSlider(title, tip, width, steps, Text, Step, SetStep)
    local minBox = CreateFrame("Frame", nil, strip)
    minBox:SetSize(width + 72, 34)
    minBox.title = Label(minBox, title, "GameFontDisableSmall")
    minBox.title:SetPoint("TOPLEFT", 0, 0)
    local slider = CreateFrame("Slider", nil, minBox, "BackdropTemplate")
    slider:SetSize(width, 16)
    slider:SetPoint("TOPLEFT", minBox.title, "BOTTOMLEFT", 2, -5)
    slider:SetOrientation("HORIZONTAL")
    slider:SetBackdrop({
      bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
      edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", edgeSize = 8,
      insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:SetMinMaxValues(1, #steps)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider:EnableMouseWheel(true)
    minBox.value = Label(minBox, "", "GameFontHighlight")
    minBox.value:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    local function ValueText(i)
      local v = steps[i] or 0
      return v > 0 and Text(v) or L["Sin mínimo"]
    end
    -- (se recalcula al soltar o tras un momento quieto, no en cada paso del arrastre)
    local pending, wanted
    local function Apply()
      pending = nil
      if SetStep(wanted) then ES:RenderEarn() end
    end
    slider:SetScript("OnValueChanged", function(self, v)
      if minBox.syncing then return end
      wanted = math.max(1, math.min(#steps, math.floor(v + 0.5)))
      minBox.value:SetText(ValueText(wanted))
      if not pending then
        pending = true
        C_Timer.After(0.25, Apply)
      end
    end)
    slider:SetScript("OnMouseWheel", function(self, delta)
      self:SetValue(math.max(1, math.min(#steps, (pending and wanted or Step()) + (delta > 0 and 1 or -1))))
    end)
    slider:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
      GameTooltip:AddLine(title, 1, 0.82, 0)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:AddLine(L["Arrastra o usa la rueda del ratón."], 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    slider:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function minBox.Sync()
      local i = Step()
      minBox.value:SetText(ValueText(i))
      minBox.syncing = true
      slider:SetValue(i)
      minBox.syncing = nil
    end
    minBox.slider = slider
    return minBox
  end
  page.minBox = MinSlider(L["Beneficio mínimo por fabricación"], L["No entran en el lote las recetas que dejen menos de esto en cada fabricación."], 126,
    Earn.MIN_LINE_STEPS, ES.Money, Earn.MinLineStep, Earn.SetMinLineStep)
  page.minBox:SetPoint("TOPLEFT", cap, "BOTTOMLEFT", 0, -8)
  page.returnBox = MinSlider(L["Retorno mínimo"], L["Lo que tiene que dejar cada receta sobre lo que inviertes en ella: con un 15%, 15s por cada oro."], 84,
    Earn.MIN_RETURN_STEPS, function(v) return v .. "%" end, Earn.MinReturnStep, Earn.SetMinReturnStep)
  page.returnBox:SetPoint("TOPLEFT", cap, "BOTTOMLEFT", 206, -8)
  page.minSlider, page.returnSlider = page.minBox.slider, page.returnBox.slider

  -- (en pequeño y gris: lo que manda es la cifra grande; los avisos siguen en naranja)
  -- (debajo de las cifras, sin pisar los ajustes de la derecha)
  page.status = Label(strip, "", "GameFontDisableSmall")
  page.status:SetPoint("TOPLEFT", page.stats.invest, "BOTTOMLEFT", 0, -STATUS_GAP)
  page.status:SetPoint("RIGHT", cap, "LEFT", -16, 0)
  page.status:SetJustifyH("LEFT")
  page.status:SetJustifyV("TOP")
  page.status:SetWordWrap(true) -- (larga, con el mínimo: en dos líneas, no cortada)
  if page.status.SetMaxLines then page.status:SetMaxLines(2) end

  local list = ES.UI.ListPanel(page, head, ListGap())
  page.head, page.list = head, list
  local scroll = ES.UI.WheelScroll(list)
  scroll:SetPoint("TOPLEFT", 8, -8)
  scroll:SetPoint("BOTTOMRIGHT", -8, 8)
  page.content = CreateFrame("Frame", nil, scroll)
  page.content:SetSize(ES.UI.LIST_WIDTH, 1)
  page.wide = true -- (las filas, al ancho de la ventana: ES.UI.ListWidth)
  page.fit = function() ES:RenderEarn() end
  scroll:SetScrollChild(page.content)
  page.rows = {}
  page.empty = Label(page.content, "", "GameFontDisable")
  page.empty:SetPoint("TOP", 0, -30)
  page.empty:SetWidth(600)

  ES.SafeRegister(page, "GET_ITEM_INFO_RECEIVED")
  -- Lo que llevas cambia el lote (Earn:Ideas se vacía con cada cambio de bolsas): la
  -- página abierta se repinta, como la ventana junto a la profesión. Antes se quedaba
  -- con el lote de antes y las dos ventanas enseñaban lotes distintos (captura del
  -- 11/12/2026: otras 8 recetas y otras cifras en cada una)
  ES.SafeRegister(page, "BAG_UPDATE_DELAYED")
  page:SetScript("OnEvent", function(self, event, itemID)
    -- (sin verse, nada: al abrirse se pinta entera, OnShow; y solo con los que faltaban)
    local wanted = event == "BAG_UPDATE_DELAYED" or ES.UI.WaitingForItem(self, itemID)
    if wanted and not self.refreshQueued and self:IsVisible() then
      self.refreshQueued = true
      C_Timer.After(0.5, function()
        self.refreshQueued = false
        if self:IsVisible() then ES:RenderEarn() end
      end)
    end
  end)
  -- (al abrir la ventana aquí llegan dos OnShow seguidos, el de elegir la página y el de la ventana: se pinta una vez)
  local painted
  page:SetScript("OnShow", function()
    if painted then return end
    painted = true
    ES.db.lastProf = "money" -- la lista de compra de la AH empieza por el lote
    ES:RenderEarn()
  end)
  page:SetScript("OnHide", function() painted = nil end)
  self.earnPage = page
end

-- Secciones plegables: clic en el encabezado (+ / −) la pliega o despliega. Se
-- recuerda (ES.db.earnCollapsed[key]); plegada, dice cuántas filas tiene.
-- Añade el encabezado a `lines` y devuelve si hay que pintar sus filas
local PLUS = "|TInterface\\Buttons\\UI-PlusButton-Up:14:14:0:0|t "
local MINUS = "|TInterface\\Buttons\\UI-MinusButton-Up:14:14:0:0|t "
function ES.UI.EarnCollapsed(key)
  return ES.db.earnCollapsed and ES.db.earnCollapsed[key] or false
end
local function Section(lines, key, title, n)
  local collapsed = ES.UI.EarnCollapsed(key)
  lines[#lines + 1] = {
    section = (collapsed and PLUS or MINUS) .. title .. (collapsed and (GREY .. " (" .. n .. ")|r") or ""),
    onClick = function()
      ES.db.earnCollapsed = ES.db.earnCollapsed or {}
      ES.db.earnCollapsed[key] = not collapsed or nil
      ES:RenderEarn()
    end,
    tooltip = function(row)
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:AddLine(title, 1, 0.82, 0)
      GameTooltip:AddLine(collapsed and L["Clic: desplegar"] or L["Clic: plegar"], 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end,
  }
  return not collapsed
end

---------------------------------------------------------------------------
-- Cómo te ha ido (openspec link-earn-gold): lo ganado de verdad con tus lotes frente a lo previsto, y lo que queda por
-- vender, receta a receta (Earn.TallySummary). Se ve en Mi oro, al pulsar la tarjeta «Con Ganar dinero»: Ganar dinero dice
-- qué fabricar, y lo que te queda por vender no se propone aquí
---------------------------------------------------------------------------
local MAX_RESULTS = 30
local function Units(x) return math.floor(x + 1e-6) end
-- El tooltip de lo que se cuenta, también en la tarjeta de Mi oro
function ES.UI.EarnResultTip(t)
  GameTooltip:AddLine(L["Con Ganar dinero"], 1, 0.82, 0)
  GameTooltip:AddLine(L["Lo que fabricas con un lote y vendes: lo cobrado, menos la comisión de la AH, los depósitos perdidos y los materiales. Las del lote cuentan primero: si hizo 5 y vendes 20, cuentan 5."], 0.8, 0.8, 0.8, true)
  if t and t.noCost >= 1 then GameTooltip:AddLine(string.format(L["%d de las vendidas son de lotes sin el coste de los materiales apuntado: ahí no se resta nada."], Units(t.noCost)), 0.6, 0.6, 0.6, true) end
end

function ES.UI.EarnResultLines(lines)
  local t = ES.Earn.TallySummary()
  if not t then return end
  local Signed = ES.UI.Signed
  lines[#lines + 1] = { section = L["Con Ganar dinero"] }
  local sub = {}
  if t.units > 0 then sub[1] = string.format(L["este mes %s"], ES.Money(t.month)) end
  if t.left >= 1 then sub[#sub + 1] = string.format(L["quedan %d por vender"], Units(t.left)) end
  lines[#lines + 1] = { icon = "Interface\\Icons\\INV_Misc_Coin_17", results = t,
    title = t.units > 0 and string.format(t.total < 0 and L["Te ha costado %s"] or L["Te ha dado %s"], ES.Money(math.abs(t.total))) or L["Aún sin vender"],
    sub = GREY .. table.concat(sub, ES.SEP) .. "|r", value = t.units > 0 and Signed(-t.total) or "",
    onClick = function() GameTooltip:Hide() ES:ShowMainFrame("money") end,
    tooltip = function(row)
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      ES.UI.EarnResultTip(t)
      GameTooltip:AddLine(L["Clic: ir a Ganar dinero"], 0.5, 0.8, 1)
      GameTooltip:Show()
    end }
  for i = 1, math.min(MAX_RESULTS, #t.items) do
    local x = t.items[i]
    local name, texture = ItemLabel(x.itemID, x.nm or ES:DataItemName(x.itemID) or (L["Objeto "] .. x.itemID))
    local s = {}
    if x.u > 0 then s[1] = string.format(L["%d vendidas"], Units(x.u)) end
    if x.u > 0 and x.noPlan < 1 then s[#s + 1] = string.format(L["previsto %s"], Signed(-x.plan) .. GREY) end
    if x.left >= 1 then s[#s + 1] = string.format(L["quedan %d por vender"], Units(x.left)) end
    lines[#lines + 1] = { icon = texture or 134400, title = name, item = x.itemID, result = x,
      sub = GREY .. table.concat(s, ES.SEP) .. "|r", value = x.u > 0 and Signed(-x.g) or "",
      tooltip = function(row)
        local W = { 1, 0.82, 0, 1, 1, 1 }
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(name)
        if x.u > 0 then
          GameTooltip:AddDoubleLine(L["Cobrado, ya sin la comisión"], ES.Money(x.got), unpack(W))
          GameTooltip:AddDoubleLine(L["Materiales"], "-" .. ES.Money(x.cost), unpack(W))
          if x.lost >= 1 then GameTooltip:AddDoubleLine(L["Depósitos perdidos"], "-" .. ES.Money(x.lost), unpack(W)) end
          GameTooltip:AddDoubleLine(L["Beneficio"], Signed(-x.g), unpack(W))
          if x.noPlan < 1 then GameTooltip:AddDoubleLine(L["Previsto"], Signed(-x.plan), unpack(W)) end
        end
        if x.left >= 1 then
          GameTooltip:AddDoubleLine(string.format(L["quedan %d por vender"], Units(x.left)), Signed(-x.leftPlan), unpack(W))
          if x.leftLost >= 1 then GameTooltip:AddLine(string.format(L["Ya restados %s de depósitos de lo que caducó o retiraste."], ES.Money(x.leftLost)), 0.8, 0.8, 0.8, true) end
        end
        GameTooltip:Show()
      end }
  end
  if #t.items > MAX_RESULTS then
    lines[#lines + 1] = { icon = 134400, title = GREY .. string.format(L["y %d más"], #t.items - MAX_RESULTS) .. "|r", sub = "" }
  end
end

---------------------------------------------------------------------------
-- Tus lotes, uno al lado de otro (openspec earn-lot-chart; Bruno 28-12: «¿cómo veo que ha mejorado?»): dos barras por
-- lote, lo previsto y lo ganado. Lo previsto de lo que queda por vender, encima y en claro
---------------------------------------------------------------------------
local CHART_H, CHART_TOP, CHART_BOTTOM = 210, 58, 46 -- (el título y la leyenda; la fecha y lo que queda)
local GROUP_W, GROUP_MAX, MAX_LOTS, COL_W = 95, 150, 12, 26
local PLAN, WON, LOST = { 0.62, 0.56, 0.46 }, { 0.25, 0.85, 0.25 }, { 0.95, 0.32, 0.25 }

local function LotTip(self)
  local x = self.lot
  if not x then return end
  local W = { 1, 0.82, 0, 1, 1, 1 }
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(self.dayText)
  if x.u > 0 then
    GameTooltip:AddDoubleLine(string.format(L["%d vendidas"], Units(x.u)), "", unpack(W))
    GameTooltip:AddDoubleLine(L["Previsto"], ES.UI.Signed(-x.plan), unpack(W))
    GameTooltip:AddDoubleLine(L["Beneficio"], ES.UI.Signed(-x.gain), unpack(W))
  end
  if x.left >= 1 then GameTooltip:AddDoubleLine(string.format(L["quedan %d por vender"], Units(x.left)), ES.UI.Signed(-x.leftPlan), unpack(W)) end
  GameTooltip:Show()
end

local function CreateLotChart(page)
  local Label = ES.UI.Label
  local c = CreateFrame("Frame", nil, page.content, "BackdropTemplate")
  c:SetPoint("TOPLEFT", 0, 0)
  c:SetHeight(CHART_H)
  ES.UI.RowStyle(c)
  c.title = Label(c, L["Tus lotes, del más viejo al más nuevo"], "GameFontNormal")
  c.title:SetPoint("TOPLEFT", 16, -14)
  -- La leyenda, a la derecha
  local function Key(color, text, before)
    local label = Label(c, text, "GameFontHighlightSmall")
    if before then label:SetPoint("RIGHT", before, "LEFT", -14, 0) else label:SetPoint("TOPRIGHT", -16, -16) end
    local dot = c:CreateTexture(nil, "ARTWORK")
    dot:SetSize(10, 10)
    dot:SetPoint("RIGHT", label, "LEFT", -5, 0)
    dot:SetColorTexture(color[1], color[2], color[3], 0.9)
    return dot
  end
  Key(PLAN, L["Previsto"], Key(WON, L["Ganado"]))
  c.zero = c:CreateTexture(nil, "ARTWORK")
  c.zero:SetHeight(1)
  c.zero:SetColorTexture(0.6, 0.5, 0.35, 0.6)
  c.groups = {}
  return c
end

local function LotGroup(c, i)
  local g = c.groups[i]
  if g then return g end
  local Label = ES.UI.Label
  g = CreateFrame("Frame", nil, c)
  g:EnableMouse(true)
  g.hl = g:CreateTexture(nil, "HIGHLIGHT")
  g.hl:SetAllPoints()
  g.hl:SetColorTexture(1, 0.82, 0.3, 0.06)
  g.plan, g.wait, g.won = g:CreateTexture(nil, "ARTWORK"), g:CreateTexture(nil, "ARTWORK"), g:CreateTexture(nil, "ARTWORK")
  g.plan:SetColorTexture(PLAN[1], PLAN[2], PLAN[3], 0.9)
  g.wait:SetColorTexture(PLAN[1], PLAN[2], PLAN[3], 0.28)
  local function Text(font)
    local fs = Label(g, "", font)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    return fs
  end
  g.value, g.day, g.left = Text("GameFontHighlightSmall"), Text("GameFontHighlightSmall"), Text("GameFontDisableSmall")
  g.day:SetPoint("BOTTOM", 0, 24)
  g.left:SetPoint("BOTTOM", 0, 10)
  g:SetScript("OnEnter", LotTip)
  g:SetScript("OnLeave", function() GameTooltip:Hide() end)
  c.groups[i] = g
  return g
end

-- Pinta el gráfico encima de la lista, en `width`. Devuelve lo que ocupa (0 sin ningún lote: no sale)
function ES.UI.EarnLotChart(page, width)
  local room = math.max(1, math.min(MAX_LOTS, math.floor((width - 32) / GROUP_W)))
  local lots = ES.Earn.LotHistory(room)
  if #lots == 0 then
    if page.lotChart then page.lotChart:Hide() end
    return 0
  end
  page.lotChart = page.lotChart or CreateLotChart(page)
  local c = page.lotChart
  c:SetWidth(width)
  c:Show()
  c.lots = lots
  -- La escala: de la mayor pérdida (o 0) a lo más alto
  local top, low = 1, 0
  for _, x in ipairs(lots) do
    top = math.max(top, x.gain, math.max(0, x.plan) + math.max(0, x.leftPlan))
    low = math.min(low, x.gain, x.plan)
  end
  local scale = (CHART_H - CHART_TOP - CHART_BOTTOM) / (top - low)
  local zero = CHART_BOTTOM - low * scale -- (desde abajo)
  c.zero:ClearAllPoints()
  c.zero:SetPoint("BOTTOMLEFT", 16, zero)
  c.zero:SetPoint("BOTTOMRIGHT", -16, zero)
  local w = math.min(GROUP_MAX, (width - 32) / #lots)
  local function Bar(tex, x, from, to)
    local a, b = math.min(from, to), math.max(from, to)
    tex:SetShown(b - a > 0)
    tex:ClearAllPoints()
    tex:SetPoint("BOTTOMLEFT", x, zero + a * scale)
    tex:SetSize(COL_W, math.max(1, (b - a) * scale))
  end
  local fmt = date or (os and os.date)
  for i, x in ipairs(lots) do
    local g = LotGroup(c, i)
    g:ClearAllPoints()
    g:SetPoint("BOTTOMLEFT", 16 + (i - 1) * w, 0)
    g:SetSize(w, CHART_H - CHART_TOP + 18)
    g.lot, g.dayText = x, fmt and fmt("%d/%m", x.t) or ""
    local mid = w / 2
    Bar(g.plan, mid - COL_W - 2, 0, x.plan)
    Bar(g.wait, mid - COL_W - 2, math.max(0, x.plan), math.max(0, x.plan) + math.max(0, x.leftPlan))
    Bar(g.won, mid + 2, 0, x.gain)
    local color = x.gain < 0 and LOST or WON
    g.won:SetColorTexture(color[1], color[2], color[3], 0.9)
    for _, fs in ipairs({ g.value, g.day, g.left }) do fs:SetWidth(w - 4) end
    -- (la cifra, encima de la barra más alta del lote)
    local high = math.max(0, x.gain, math.max(0, x.plan) + math.max(0, x.leftPlan))
    g.value:ClearAllPoints()
    g.value:SetPoint("BOTTOM", 0, zero + high * scale + 3)
    g.value:SetText(x.u > 0 and ES.UI.Signed(-x.gain) or "")
    g.day:SetText(g.dayText)
    g.left:SetText(x.left >= 1 and string.format(L["quedan %d por vender"], Units(x.left)) or "")
    g:Show()
  end
  for i = #lots + 1, #c.groups do c.groups[i].lot = nil c.groups[i]:Hide() end
  return CHART_H + 8
end

---------------------------------------------------------------------------
-- Calendario de lotes (botón de la cabecera): un mes, lunes primero, con los días en que
-- terminaste un lote marcados y su beneficio previsto (Earn.BatchDay); arriba, el mes
-- con sus flechas y lo del mes entero
---------------------------------------------------------------------------
-- (con L[...] escrito entero: la prueba de traducciones busca así las que se usan)
local function Months()
  return { L["Enero"], L["Febrero"], L["Marzo"], L["Abril"], L["Mayo"], L["Junio"], L["Julio"], L["Agosto"],
    L["Septiembre"], L["Octubre"], L["Noviembre"], L["Diciembre"] }
end
local function Weekdays() return { L["Lun"], L["Mar"], L["Mié"], L["Jue"], L["Vie"], L["Sáb"], L["Dom"] } end
local CAL_ROWS, CAL_HEAD = 6, 30

local function CreateCalendar(page)
  local Label = ES.UI.Label
  local cal = CreateFrame("Frame", nil, page)
  cal:SetPoint("TOPLEFT", page.head, "BOTTOMLEFT", 0, -STRIP_GAP)
  cal:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
  local function Arrow(dir)
    local b = CreateFrame("Button", nil, cal, "UIPanelButtonTemplate")
    b:SetSize(28, 22)
    b:SetText(dir < 0 and "<" or ">")
    b:SetScript("OnClick", function()
      local m = (page.calMonth or 0) + dir
      page.calMonth = m ~= 0 and m or nil
      ES:RenderEarn()
    end)
    return b
  end
  cal.prev, cal.next = Arrow(-1), Arrow(1)
  -- (Bruno 27-12: de un detalle se vuelve arriba a la izquierda, como en Mi oro)
  cal.back = CreateFrame("Button", nil, cal, "UIPanelButtonTemplate")
  cal.back:SetSize(90, 22)
  cal.back:SetPoint("TOPLEFT", 8, -2)
  cal.back:SetText(L["Volver"])
  cal.back:SetScript("OnClick", function() page.showCalendar = nil ES:RenderEarn() end)
  cal.prev:SetPoint("LEFT", cal.back, "RIGHT", 12, 0)
  cal.title = Label(cal, "", "GameFontNormalLarge")
  cal.title:SetPoint("LEFT", cal.prev, "RIGHT", 10, 0)
  cal.next:SetPoint("LEFT", cal.title, "RIGHT", 10, 0)
  cal.total = Label(cal, "", "GameFontHighlight")
  cal.total:SetPoint("RIGHT", cal, "TOPRIGHT", -10, -13)
  cal.total:SetJustifyH("RIGHT")
  cal.week = {}
  local weekdays = Weekdays()
  for i = 1, 7 do
    cal.week[i] = Label(cal, weekdays[i], "GameFontDisableSmall")
    cal.week[i]:SetJustifyH("CENTER")
  end
  cal.cells = {}
  for i = 1, 7 * CAL_ROWS do
    local cell = CreateFrame("Button", nil, cal)
    cell.bg = cell:CreateTexture(nil, "BACKGROUND")
    cell.bg:SetAllPoints()
    cell.day = Label(cell, "", "GameFontHighlightSmall")
    cell.day:SetPoint("TOPLEFT", 5, -4)
    cell.gold = Label(cell, "", "GameFontHighlightSmall")
    cell.gold:SetPoint("BOTTOMRIGHT", -4, 5)
    cell.gold:SetJustifyH("RIGHT")
    cell.mark = cell:CreateTexture(nil, "ARTWORK")
    cell.mark:SetSize(14, 14)
    cell.mark:SetPoint("TOPRIGHT", -4, -4)
    cell.mark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    cell:SetScript("OnEnter", function(self)
      if not self.info then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(self.label)
      GameTooltip:AddLine(string.format(L["Lotes terminados: %d (%d recetas)"], self.info.batches or 0, self.info.lines or 0), 1, 1, 1)
      GameTooltip:AddLine(string.format(L["Beneficio previsto: %s"], ES.Money(math.max(0, self.info.profit or 0))), 0.4, 1, 0.4)
      GameTooltip:AddLine(string.format(L["Invertido en materiales: %s"], ES.Money(math.max(0, self.info.invest or 0))), 0.8, 0.8, 0.8)
      GameTooltip:Show()
    end)
    cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cal.cells[i] = cell
  end
  -- (las casillas se reparten el alto: al estirar la ventana, otra vez)
  cal:SetScript("OnSizeChanged", function() if cal:IsVisible() then ES:RenderEarnCalendar(page) end end)
  return cal
end

-- El mes que se ve: el de ahora más page.calMonth (las flechas)
function ES:RenderEarnCalendar(page)
  page.calendar = page.calendar or CreateCalendar(page)
  local cal = page.calendar
  -- (las cuentas, a mano: sin time() con tabla)
  local fmt = date or (os and os.date)
  local now = fmt("*t", time())
  local index = now.year * 12 + (now.month - 1) + (page.calMonth or 0)
  local t = { year = math.floor(index / 12), month = index % 12 + 1 }
  local leap = (t.year % 4 == 0 and t.year % 100 ~= 0) or t.year % 400 == 0
  local days = ({ 31, leap and 29 or 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[t.month]
  local months = Months()
  cal.title:SetText(string.format("%s %d", months[t.month], t.year))
  -- Día de la semana del 1 (Zeller; 0 = sábado) y cuántas casillas van antes (lunes primero)
  local y, m = t.year, t.month
  if m < 3 then y, m = y - 1, m + 12 end
  local h = (1 + math.floor(13 * (m + 1) / 5) + y % 100 + math.floor((y % 100) / 4) + math.floor(math.floor(y / 100) / 4) + 5 * math.floor(y / 100)) % 7
  local offset = (h + 5) % 7
  local W = math.max(7 * 40, (tonumber(cal:GetWidth()) or 0) - 16)
  local H = math.max(CAL_ROWS * 30, (tonumber(cal:GetHeight()) or 0) - CAL_HEAD - 22)
  local cw, ch = math.floor(W / 7), math.floor(H / CAL_ROWS)
  for i = 1, 7 do
    cal.week[i]:ClearAllPoints()
    cal.week[i]:SetPoint("TOP", cal, "TOPLEFT", 8 + (i - 0.5) * cw, -CAL_HEAD)
  end
  local today = ES.Earn.Day(time())
  local month = { batches = 0, profit = 0, days = 0 }
  for i, cell in ipairs(cal.cells) do
    local d = i - offset
    cell:ClearAllPoints()
    cell:SetSize(cw - 2, ch - 2)
    cell:SetPoint("TOPLEFT", cal, "TOPLEFT", 8 + ((i - 1) % 7) * cw, -(CAL_HEAD + 16) - math.floor((i - 1) / 7) * ch)
    if d >= 1 and d <= days then
      local key = string.format("%04d-%02d-%02d", t.year, t.month, d)
      local info = ES.Earn.BatchDay(key)
      cell.key, cell.info, cell.done = key, info, info and true or nil
      cell.label = string.format("%d %s %d", d, months[t.month], t.year)
      cell.day:SetText(tostring(d))
      if info then
        cell.bg:SetColorTexture(0.16, 0.32, 0.12, 0.85)
        cell.gold:SetText("|cff40ff40+" .. ES.Money(math.max(0, info.profit or 0)) .. "|r")
        cell.mark:Show()
        month.batches, month.profit, month.days = month.batches + (info.batches or 0), month.profit + (info.profit or 0), month.days + 1
      else
        cell.bg:SetColorTexture(0.12, 0.1, 0.07, key == today and 0.95 or 0.6)
        cell.gold:SetText("")
        cell.mark:Hide()
      end
      if key == today then cell.day:SetTextColor(1, 0.82, 0) else cell.day:SetTextColor(1, 1, 1) end
      cell:Show()
    else
      cell.key, cell.info, cell.done = nil, nil, nil
      cell:Hide()
    end
  end
  cal.month = month -- (para pruebas)
  cal.total:SetText(month.days > 0
    and string.format(L["%d días con lote · beneficio previsto %s"], month.days, "|cff40ff40+" .. ES.Money(math.max(0, month.profit)) .. "|r")
    or ("|cff999999" .. L["Ningún lote terminado este mes"] .. "|r"))
  cal:Show()
end

---------------------------------------------------------------------------
-- Barra por fila (openspec earn-hold-up-and-hierarchy, D4): en cada fila del lote, una
-- barra fina abajo cuya longitud es la parte del beneficio del lote que aporta. Sin
-- texto. Se dibuja aquí, tras RenderLines (StyleRow es de todas las listas)
---------------------------------------------------------------------------
local BAR_LEFT, BAR_RIGHT, BAR_H = 46, 170, 2 -- (desde el texto hasta antes de la cifra)

-- Aire en las filas con barra (captura de Bruno del 13/12/2026: la barra pegada a la
-- segunda línea y la fila siguiente enseguida). Solo estas filas: StyleRow y el alto de
-- las demás listas no cambian. 6 px más altas (icono centrado), la línea de abajo sube
-- 3 px y la barra queda a 4 px de ella, 1 px por encima del margen del recuadro
local BAR_ROW_EXTRA, BAR_SUB_LIFT, BAR_GAP, ROW_INSET, ICON_H = 6, 3, 4, 2, 30
local BAR_ROW_H = ES.UI.ROW_HEIGHT + BAR_ROW_EXTRA

-- Medidas de una fila con barra, en px desde arriba (las usa ShareBars y las pruebas)
local function BarRowLayout()
  local iconTop = (BAR_ROW_H - ICON_H) / 2
  local subBottom = iconTop + ICON_H + 2 - BAR_SUB_LIFT -- (StyleRow: 2 px bajo el icono)
  local barTop = subBottom + BAR_GAP
  return { height = BAR_ROW_H, iconTop = iconTop, subBottom = subBottom, barTop = barTop,
    barBottom = barTop + BAR_H, barLeft = BAR_LEFT, inset = ROW_INSET }
end
ES.UI.BarRowLayout = BarRowLayout

-- Una fila del lote: más alta, para que quepa la barra con aire
local function BarRow(l)
  l.height = BAR_ROW_H
  return l
end

-- Parte (0-1) de `value` en `total`; nil si no hay barra (pierde, o el lote no gana)
local function Share(value, total)
  if not (total and total > 0.5 and value and value > 0) then return nil end
  return math.min(1, value / total)
end

local function ShareBars(page, lines)
  local lay = BarRowLayout()
  for i, row in ipairs(page.rows or {}) do
    local line = lines[i]
    -- La línea de abajo, un poco más arriba en las filas altas del lote (StyleRow la
    -- vuelve a poner en su sitio al repintar la fila con otra línea)
    if line and line.height == BAR_ROW_H and line.icon then
      row.sub:SetPoint("BOTTOMLEFT", row.iconSlot, "BOTTOMRIGHT", 10, BAR_SUB_LIFT - 2)
    end
    local share = line and line.share
    if share then
      if not row.shareBar then
        row.shareBar = row:CreateTexture(nil, "ARTWORK")
        row.shareBar:SetHeight(BAR_H)
        row.shareBar:SetColorTexture(0.25, 0.85, 0.25, 0.7)
      end
      local width = math.max(1, ((tonumber(row:GetWidth()) or ES.UI.LIST_WIDTH) - BAR_LEFT - BAR_RIGHT) * share)
      row.shareBar:ClearAllPoints()
      -- (alineada con el texto; su borde de abajo, a esa distancia del de la fila)
      row.shareBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", BAR_LEFT, lay.height - lay.barBottom)
      row.shareBar:SetWidth(width)
      row.shareBar:Show()
      row.share, row.barLayout = share, lay -- (pruebas)
    elseif row.shareBar then
      row.shareBar:Hide()
      row.share, row.barLayout = nil, nil
    end
  end
end

---------------------------------------------------------------------------
-- El lote empezado en el orden en que se hace (openspec earn-hold-up-and-hierarchy, D6):
-- Comprar → Fabricar → Anunciar, con encabezados de una palabra (solo los que tienen
-- filas). Lo mismo que sigue el asistente (ES:BatchLines), sin repetir la Lista de compra
---------------------------------------------------------------------------
local function StepHead(lines, text)
  lines[#lines + 1] = { section = GREY .. text .. "|r", batchStep = text }
end

local function AddBatchSteps(lines, batch, profit)
  local function Line(bl)
    local l = BatchLine(bl)
    l.share = Share(tonumber(bl.profit) or 0, profit)
    return BarRow(l)
  end
  -- 1. Comprar: si falta algo, la Lista de compra (con lo que falta por pagar)
  local buy = ES.UI.BatchBuy and ES.UI.BatchBuy()
  if buy and #buy.ah + #buy.vendor > 0 then
    StepHead(lines, L["Comprar"])
    lines[#lines + 1] = { icon = "Interface\\Icons\\INV_Misc_Bag_10", title = L["Lista de compra"],
      value = GREY .. ES.Money(buy.left) .. "|r", batchBuy = true,
      onClick = function() ES:ShowMainFrame("shopping") end }
  end
  -- 2. Fabricar: los intermedios antes de su producto y las líneas que quedan
  local craft = {}
  for _, l in ipairs(ES:BatchLines() or {}) do
    if l.batchMade then
      local name = ItemLabel(l.item, ES:DataItemName(l.item) or (L["Objeto "] .. l.item))
      craft[#craft + 1] = BarRow({ icon = l.icon, item = l.item, title = string.format("%d× %s", l.craftCount, name or ""),
        sub = l.sub, onClick = l.onClick, tooltip = l.tooltip, batchMade = true })
    elseif l.batchLine and ES.Earn.BatchLeft(l.batchLine) > 0 then
      craft[#craft + 1] = Line(l.batchLine)
    end
  end
  if #craft > 0 then
    StepHead(lines, L["Fabricar"])
    for _, l in ipairs(craft) do lines[#lines + 1] = l end
  end
  -- 3. Anunciar (o Vender, si todo va al vendedor): lo ya fabricado
  local made, ah = {}, false
  for _, bl in ipairs(batch.lines) do
    if ES.Earn.BatchLeft(bl) == 0 then
      made[#made + 1] = Line(bl)
      if bl.sellWhere ~= "vendor" then ah = true end
    end
  end
  if #made > 0 then
    StepHead(lines, ah and L["Anunciar"] or L["Vender"])
    for _, l in ipairs(made) do lines[#lines + 1] = l end
  end
end

---------------------------------------------------------------------------
-- Iconos de las profesiones en la cabecera (openspec earn-more-money): uno por profesión
-- de fabricación que tienes, en color si cuenta y en gris si la apagaste (Earn.SetProfOn).
-- El subtítulo, a su derecha, dice cuántas recetas sabes de las encendidas
---------------------------------------------------------------------------
local PROF_ICON, PROF_GAP = 18, 4
local function ProfInfo(key)
  for _, p in ipairs(ES.PROFESSIONS or {}) do if p.key == key then return p end end
end

local function RenderProfIcons(page, res)
  local icons = page.profIcons
  local all = res.allProfs or res.profs or {}
  for i, key in ipairs(all) do
    local b = icons[i]
    if not b then
      b = CreateFrame("Button", nil, page.head)
      b:SetSize(PROF_ICON, PROF_ICON)
      b.icon = b:CreateTexture(nil, "ARTWORK")
      b.icon:SetAllPoints()
      b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      b.glow = b:CreateTexture(nil, "HIGHLIGHT")
      b.glow:SetAllPoints()
      b.glow:SetColorTexture(1, 1, 1, 0.2)
      b:SetScript("OnClick", function(self)
        ES.Earn.SetProfOn(self.key, not ES.Earn.ProfOn(self.key))
        ES:RenderEarn()
        if self:GetScript("OnEnter") then self:GetScript("OnEnter")(self) end
      end)
      b:SetScript("OnEnter", function(self)
        local on = ES.Earn.ProfOn(self.key)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(ES:ProfLabel(self.key), 1, 0.82, 0)
        if on then
          GameTooltip:AddLine(string.format(L["%d recetas que sabes"], self.known or 0), 1, 1, 1)
          GameTooltip:AddLine(L["Clic: no usarla en Ganar dinero."], 0.5, 0.8, 1)
        else
          GameTooltip:AddLine(L["Apagada: Ganar dinero no la tiene en cuenta."], 0.6, 0.6, 0.6, true)
          GameTooltip:AddLine(L["Clic: volver a usarla."], 0.5, 0.8, 1)
        end
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      icons[i] = b
    end
    local on = ES.Earn.ProfOn(key)
    local p = ProfInfo(key)
    b.key, b.on, b.known = key, on, res.knownBy and res.knownBy[key] or 0
    b.icon:SetTexture(p and p.icon or 134400)
    b.icon:SetDesaturated(not on)
    b.icon:SetAlpha(on and 1 or 0.45)
    b:ClearAllPoints()
    if i == 1 then b:SetPoint("TOPLEFT", page.titleLabel, "BOTTOMLEFT", 0, -3)
    else b:SetPoint("LEFT", icons[i - 1], "RIGHT", PROF_GAP, 0) end
    b:Show()
  end
  for i = #all + 1, #icons do icons[i]:Hide() end
  page.subtitle:ClearAllPoints()
  if #all > 0 then
    page.subtitle:SetPoint("LEFT", icons[#all], "RIGHT", 8, 0)
  else
    page.subtitle:SetPoint("TOPLEFT", page.titleLabel, "BOTTOMLEFT", 0, -3)
  end
  page.subtitle:SetPoint("RIGHT", page.head, "RIGHT", -(page.subRight or 400), 0)
  if #all == 0 then
    page.subtitle:SetText(L["Este personaje no tiene profesiones de fabricación."])
  elseif #res.profs == 0 then
    page.subtitle:SetText(ORANGE .. L["Todas apagadas: clic en un icono."] .. "|r")
  else
    -- (con la app que lo enciende, a cuántas ventas tuyas se ajusta; las recetas de cada profesión están en su icono)
    local tuned, on = ES.Earn.TunedText()
    page.subtitle:SetText(on and (ES.UI.EARN_STAR .. "|cffffd13f" .. tuned .. "|r") or string.format(L["%d recetas que sabes"], res.known))
  end
end
ES.UI.EarnProfIcons = RenderProfIcons -- (pruebas)

function ES:RenderEarn()
  local page = self.earnPage
  if not page or not page:IsVisible() then return end
  -- El calendario de lotes, en lugar de la lista (botón de la cabecera)
  local showCal = page.showCalendar and true or false
  page.strip:SetShown(not showCal)
  page.status:SetShown(not showCal)
  page.list:SetShown(not showCal)
  if page.calendar and not showCal then page.calendar:Hide() end
  -- El botón del calendario: el día de hoy y, con el lote de hoy terminado, su ✓
  local today = (date or os.date)("*t", time())
  page.calButton.day:SetText(tostring(today and today.day or ""))
  page.calButton.done:SetShown(ES.Earn.LastBatch(true) ~= nil)
  -- La racha, entre el título y el calendario: con la ventana estrecha, más corta; si no cabe, fuera
  local free = (tonumber(page.head:GetWidth()) or 0) - STREAK_RIGHT - 68 - (tonumber(page.titleLabel:GetStringWidth()) or 0) - 14
  local room = (tonumber(page.head:GetWidth()) or 0) <= 0 and STREAK_W or math.min(STREAK_W, free)
  page.streak:SetShown(room >= STREAK_MIN)
  if room >= STREAK_MIN then page.streak:Place(room) end
  page.subRight = STREAK_RIGHT + (room >= STREAK_MIN and room or 0) + 14
  local res = ES.Earn:Ideas()
  local Signed = ES.UI.Signed

  -- Con un lote empezado, las cifras son las suyas (a los precios de cuando lo empezaste)
  local batch = ES.Earn.ActiveBatch()
  -- Lo que inviertes, en grande junto al beneficio; el desglose, con el ratón
  -- (page.investInfo: vuelve = lo que te queda al venderlo todo, tras comisión y depósito)
  if batch then
    local invest, profit, crafts = 0, 0, 0
    for _, line in ipairs(batch.lines) do
      invest, profit = invest + (tonumber(line.invest) or 0), profit + (tonumber(line.profit) or 0)
      crafts = crafts + (tonumber(line.crafts) or 0)
    end
    page.stats.invest:SetText(ES.Money(invest))
    page.investInfo = { invest = invest, back = invest + profit, crafts = crafts }
    page.stats.profit:SetText(Signed(-profit))
    page.addButton:SetText(L["Dejar lote"])
    page.addButton:SetEnabled(true)
    page.assistButton:SetShown(ES.Assistant ~= nil)
  else
    -- (lo que vuelve también cuenta lo que ya tienes hecho de cada línea: idea.made)
    local crafts, back = 0, 0
    for _, idea in ipairs(res.batch) do
      crafts = crafts + (idea.crafts or 0)
      back = back + (idea.sale or 0) * ((idea.crafts or 0) + (idea.made or 0))
    end
    local any = #res.batch > 0
    -- (sin lote, una raya: con la cifra vacía el beneficio y su rótulo se montaban encima)
    page.stats.invest:SetText(any and ES.Money(res.invest) or (GREY .. "—|r"))
    page.investLabel:Show()
    -- (las bolsas, al pintar, no en la caché de ideas: cambian sin que cambien los precios)
    page.investInfo = any and { invest = res.invest, back = back, crafts = crafts,
      bags = ES.Earn.FromBags(res.shopping) } or nil
    page.stats.profit:SetText(any and Signed(-res.profit) or (GREY .. "—|r"))
    -- (sin ninguna línea que fabricar no hay lote que empezar)
    local canStart = false
    for _, idea in ipairs(res.batch) do if (idea.crafts or 0) > 0 then canStart = true break end end
    page.addButton:SetText(L["Empezar lote"])
    page.addButton:SetEnabled(canStart)
    ES.Earn.StreakNote(res, canStart)
    page.assistButton:Hide()
  end
  page.streak:Render()
  if batch then page.investLabel:Show() end
  -- (el tope, solo antes de empezar: el lote empezado ya está fijado)
  page.budgetCap:SetShown(not batch)
  page.budgetBox.Sync()
  for _, b in ipairs({ page.minBox, page.returnBox }) do
    b:SetShown(not batch)
    b.Sync()
  end
  -- (el beneficio, a la derecha de lo que inviertes y de su rótulo, si es más ancho)
  local gap = math.max(36, (tonumber(page.investLabel:GetStringWidth()) or 0) - (tonumber(page.stats.invest:GetStringWidth()) or 0) + 24)
  page.stats.profit:ClearAllPoints()
  page.stats.profit:SetPoint("BOTTOMLEFT", page.stats.invest, "BOTTOMRIGHT", gap, 0)
  if showCal then
    self:RenderEarnCalendar(page)
    return
  end
  local left, leftHidden = ES.Earn:Leftovers()
  local hidden = res.hidden + leftHidden

  RenderProfIcons(page, res)

  local status
  if not res.scanTime then
    status = ORANGE .. L["Sin escaneo de la AH: escanea para ver qué da beneficio.|r"]
  elseif time() - res.scanTime > ES.Earn.OLD_SCAN then
    status = ORANGE .. string.format(L["Precios de hace %d h: escanea antes de fabricar.|r"], math.floor((time() - res.scanTime) / 3600))
  else
    status = GREY .. string.format(L["Precios de hace %d min|r"], math.floor((time() - res.scanTime) / 60))
  end
  -- Lote vacío: por qué (Bruno 16-12 vio «—» sin saber que era su mínimo de un 30%)
  if not batch and res.scanTime and #res.batch == 0 then
    local over = false
    for _, idea in ipairs(res.ideas) do if idea.overBudget then over = true break end end
    if over then
      status = status .. ORANGE .. "  " .. string.format(L["Con %s no da para ninguna receta: sube lo que inviertes."], ES.Money(ES.Earn.Budget() or 0)) .. "|r"
    elseif hidden > 0 then
      status = status .. ORANGE .. "  " .. string.format(L["Ninguna receta deja tu beneficio mínimo (%s): bájalo arriba."], ES.Earn.MinText()) .. "|r"
    end
  end
  -- (las que se quedan fuera por el mínimo, en la ayuda del mínimo: aquí, solo la edad)
  page.hiddenCount = (res.minText ~= "" and hidden > 0) and hidden or 0
  page.status:SetText(status)
  page.list:SetPoint("TOPLEFT", page.head, "BOTTOMLEFT", 0, -ListGap())

  local lines = {}
  if batch then
    -- El lote empezado, en lugar del de hoy (que sigue calculándose, pero no lo cambia)
    if Section(lines, "batch", L["Lote empezado"], #batch.lines) then
      local profit = 0
      for _, line in ipairs(batch.lines) do profit = profit + (tonumber(line.profit) or 0) end
      AddBatchSteps(lines, batch, profit)
      lines[#lines + 1] = { total = true, title = L["Total del lote"],
        sub = L["Lo que falta está en la Lista de compra y el asistente te guía. Termina al fabricarlo todo y anunciarlo o venderlo."],
        value = Signed(-profit) }
    end
  elseif ES.Earn.LastBatch(true) and Section(lines, "done", L["Lote de hoy terminado"], 1) then
    -- Hoy ya terminaste uno (Earn.StopBatch): se dice, con lo que esperabas ganar
    local last = ES.Earn.LastBatch(true)
    lines[#lines + 1] = { total = true, title = L["Beneficio si se vende todo"],
      sub = string.format(L["Terminado a las %s: %d recetas fabricadas y anunciadas o vendidas."], (date or os.date)("%H:%M", last.finished), last.lines or 0),
      value = Signed(-(last.profit or 0)) }
    -- (y lo que llevas cobrado de él, al lado de lo que esperabas)
    local lot = ES.Earn.LotResult(last.started)
    if lot and lot.n > 0 then
      local link = ES.AppCard("earn") and not ES.Tabs.IsHidden("gold")
      lines[#lines + 1] = { total = true, title = string.format(L["Vendidas %d de %d"], Units(lot.u), Units(lot.n)), lot = lot,
        sub = link and (GREY .. L["Clic: cómo te ha ido, en Mi oro"] .. "|r") or nil,
        onClick = link and function()
          ES:ShowMainFrame("gold")
          ES.GoldGo("earn", nil, "money") -- (Volver trae aquí)
        end or nil,
        value = lot.u > 0 and Signed(-(lot.g - lot.c)) or (GREY .. "—|r") }
    end
  end
  if not batch and #res.batch > 0 and Section(lines, "batch", L["Lote de hoy"], #res.batch) then
    for _, idea in ipairs(res.batch) do
      local l = IdeaLine(idea)
      l.share = Share(idea.lotProfit or idea.profit or 0, res.profit) -- (lo mismo que suma res.profit)
      lines[#lines + 1] = BarRow(l)
    end
    lines[#lines + 1] = { total = true, title = L["Total del lote"],
      sub = L["Para comprarlo y que el asistente te guíe: Empezar lote (arriba)."],
      value = Signed(-res.profit) }
  end
  -- Venta al vendedor: segura, sin límite de ventas, aparte del lote
  local nVendor = math.min(#res.vendor, MORE_IDEAS)
  if nVendor > 0 and Section(lines, "vendor", L["Venta segura al vendedor"], nVendor) then
    for i = 1, nVendor do lines[#lines + 1] = IdeaLine(res.vendor[i]) end
  end
  -- Las que no entraron en el lote (no siempre las siguientes: una puede quedarse fuera
  -- porque las anteriores ya compran sus materiales, y entonces quizá ya no llegue al mínimo)
  -- (La 0.80.0 las cambió por «Tus recetas», todas las sabidas con su motivo: cientos de
  -- filas en cada repintado y nadie las pidió. Vuelve la de antes, openspec earn-gold-minimum)
  local more = {}
  for _, idea in ipairs(res.ideas) do
    -- (sin las que comparten enfriamiento con otra que deja más: solo se puede hacer una)
    if not idea.inBatch and not idea.sharedWith and #more < MORE_IDEAS and ES.Earn.MeetsMin(idea) then more[#more + 1] = idea end
  end
  if #more > 0 and Section(lines, "more", L["Más opciones con beneficio"], #more) then
    for _, idea in ipairs(more) do lines[#lines + 1] = IdeaLine(idea) end
  end
  -- Las demás que dan beneficio, aunque sea poco o arriesgado: antes no salían en ningún sitio
  -- (Bruno 25-12, openspec earn-show-all-profit)
  -- (entre esta y «Más opciones», unas 40 filas: más son tirones, prueba stalls)
  local nSmall = math.min(#res.small, math.max(10, MORE_IDEAS - #more))
  if nSmall > 0 and Section(lines, "small", L["También dan beneficio (poco o arriesgado)"], nSmall) then
    for i = 1, nSmall do lines[#lines + 1] = IdeaLine(res.small[i], true) end
  end
  -- Recetas que no sabes y darían beneficio: qué merece la pena aprender
  local nLearn = math.min(#res.learnable, MAX_LEARNABLE)
  if nLearn > 0 and Section(lines, "learnable", L["Recetas que podrías aprender"], nLearn) then
    for i = 1, nLearn do
      local idea = res.learnable[i]
      local e = idea.e
      local name, texture = ItemLabel(e.itemID, e.recipe.name)
      local learn = (LEARN_LABEL[e.learnSource] or "?") .. ((e.learnCost or 0) > 0 and (" " .. ES.Money(e.learnCost)) or "")
      local req = idea.canLearn and (GREEN .. L["ya puedes"] .. "|r")
        or (ORANGE .. string.format(L["pide %d"], idea.need) .. "|r")
      req = req .. PlaceTag(e.id) -- (aquí, que lo del final es lo que se corta)
      -- (en la AH, cuántos hay a la venta y la alerta, como en el lote: se ve si hay mercado)
      local where = idea.sellWhere == "ah"
        and string.format(L["AH %s/u (%d a la venta) · %s"], ES.Money(e.ahPrice or e.ahMin), e.quantity or 0,
          ES.Market.LABELS[idea.verdict] or "")
        or string.format(L["vendedor %s/u"], ES.Money(e.vendor))
      lines[#lines + 1] = HideRecipe({ icon = texture or 134400, title = (name or e.recipe.name) .. IdeaAlert(idea),
        sub = string.format("%s" .. ES.SEP .. "%s" .. ES.SEP .. "%s" .. ES.SEP .. "%s", ES:ProfLabel(idea.profKey), learn, req, where),
        value = GREEN .. "+" .. ES.Money(PerUnit(e, e.profit)) .. "/u|r", item = e.itemID, tooltip = IdeaTooltip(idea) }, e.id)
    end
  end
  -- Enfriamientos (transmutaciones...) que sabes
  local cds = ES.Earn:Cooldowns()
  if #cds > 0 and Section(lines, "cooldowns", L["Enfriamientos"], #cds) then
    for _, c in ipairs(cds) do
      local name, texture = ItemLabel(c.recipe.out and c.recipe.out[1] or 0, c.recipe.name)
      local sub
      if c.sharedWith then
        -- (lista o sin saber, pero comparte enfriamiento con otra que deja más: se propone esa)
        local other = ItemLabel(c.sharedWith, L["Objeto "] .. c.sharedWith)
        sub = GREY .. string.format(L["Comparte enfriamiento con %s, que deja más"], other or "") .. "|r"
      elseif c.unknown then
        sub = GREY .. L["Abre la profesión para saber si está listo"] .. "|r"
      elseif not c.ready then
        -- Con la hora exacta en tu reloj: "Listo viernes 14:30 (en 95 h)"
        local now = time()
        local at = ES.LocalTimeLabel(now + c.left, now)
        sub = at and string.format(L["Listo %s (en %d h)"], at, math.ceil(c.left / 3600))
          or string.format(L["Listo en %d h"], math.ceil(c.left / 3600))
      elseif c.inBatch then
        sub = GREEN .. L["Listo: está en el lote de hoy"] .. "|r"
      else
        sub = GREEN .. L["Listo: fabrícalo hoy"] .. "|r"
      end
      if c.ready and not c.sharedWith then sub = sub .. PlaceTag(c.id) end
      local id = c.id
      lines[#lines + 1] = { icon = texture or 134400, title = name or c.recipe.name, sub = sub,
        value = c.profit and (c.profit > 0 and Signed(-c.profit) or (GREY .. L["sin beneficio ahora|r"])) or "",
        item = c.recipe.out and c.recipe.out[1],
        -- Clic: abrir la receta y fabricar una (con la profesión abierta se sabe si está lista)
        onClick = (c.ready or c.unknown) and function() ES:CraftRecipe(id, 1) end or nil }
    end
  end
  local nAvoided = math.min(#res.avoided, MAX_AVOIDED)
  if nAvoided > 0 and Section(lines, "avoided", L["Con beneficio pero las alertas dicen evitar"], nAvoided) then
    for i = 1, nAvoided do lines[#lines + 1] = IdeaLine(res.avoided[i], true) end
  end
  -- Materiales que llevas y no usa ninguna receta que sabes: para vender
  local nLeft = math.min(#left, 10)
  if nLeft > 0 and Section(lines, "leftovers", L["Materiales que llevas y no usas (para vender)"], nLeft) then
    for i = 1, nLeft do
      local it = left[i]
      local name, texture = ItemLabel(it.itemID, L["Objeto "] .. it.itemID)
      local where = it.ahPrice and it.ahPrice * 0.95 > it.vendor
        and (string.format(L["AH %s/u"], ES.Money(it.ahPrice)) .. (it.fair and it.fair.inflated and (ORANGE .. L[" · ahora inflado"] .. "|r") or ""))
        or string.format(L["vendedor %s/u"], ES.Money(it.vendor))
      lines[#lines + 1] = { icon = texture or 134400, title = it.count .. "× " .. (name or ""), sub = where,
        value = ES.UI.Signed(-it.value), item = it.itemID,
        onClick = ES.ahOpen and function() ES:SearchAuction(it.itemID) end or nil,
        -- ✕: no volver a proponer venderlo (lo guardas para otra cosa)
        onSkip = function() ES.Earn.SetItemHidden(it.itemID, true) ES:RenderEarn() end,
        skipTitle = L["Quitar de Ganar dinero"],
        skipTip = L["No volver a proponer vender este material aquí: por ejemplo, si lo guardas para otra cosa. Se recupera con la fila de materiales quitados, al final de la lista."] }
    end
  end
  -- Recetas quitadas con la ✕: clic para volver a tenerlas todas en cuenta
  local removed = ES.Earn.HiddenList()
  if #removed > 0 then
    lines[#lines + 1] = {
      icon = "Interface\\Buttons\\UI-RefreshButton", iconSize = 16,
      title = string.format(L["Recetas quitadas de Ganar dinero: %d"], #removed),
      sub = L["Clic para volver a tenerlas en cuenta"],
      onClick = function()
        for _, r in ipairs(removed) do ES.Earn.SetHidden(r.id, false) end
        ES:RenderEarn()
        if ES.CraftWindow and ES.CraftWindow.Refresh then ES.CraftWindow:Refresh() end
      end,
      tooltip = function(row)
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Quitadas de Ganar dinero"])
        for _, r in ipairs(removed) do GameTooltip:AddLine(r.name, 0.8, 0.8, 0.8) end
        GameTooltip:AddLine(L["Clic para volver a tenerlas en cuenta"], 0.5, 0.8, 1)
        GameTooltip:Show()
      end,
    }
  end
  -- Materiales quitados con la ✕: clic para volver a proponer venderlos
  local removedItems = ES.Earn.HiddenItemList()
  if #removedItems > 0 then
    lines[#lines + 1] = {
      icon = "Interface\\Buttons\\UI-RefreshButton", iconSize = 16,
      title = string.format(L["Materiales quitados de Ganar dinero: %d"], #removedItems),
      sub = L["Clic para volver a tenerlos en cuenta"],
      onClick = function()
        for _, id in ipairs(removedItems) do ES.Earn.SetItemHidden(id, false) end
        ES:RenderEarn()
      end,
      tooltip = function(row)
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Quitados de Ganar dinero"])
        for _, id in ipairs(removedItems) do
          GameTooltip:AddLine(ItemLabel(id, L["Objeto "] .. id) or "", 0.8, 0.8, 0.8)
        end
        GameTooltip:AddLine(L["Clic para volver a tenerlos en cuenta"], 0.5, 0.8, 1)
        GameTooltip:Show()
      end,
    }
  end
  page.empty:SetText(#lines == 0 and (#(res.allProfs or res.profs) == 0 and L["Aprende una profesión de fabricación para ver ideas."]
    or #res.profs == 0 and L["Todas apagadas: clic en un icono."]
    or not res.scanTime and L["Escanea la AH para ver qué da beneficio."]
    or L["Ninguna receta que sabes da beneficio con los precios actuales."]) or "")
  ES.UI.RenderLines(page, lines)
  ShareBars(page, lines)
end

-- La ventana junto a la profesión enseña el mismo lote (Earn:Ideas, una sola fuente):
-- lo que cambia aquí (− / +, quitar una receta, el mínimo, empezar o dejar el lote)
-- la repinta también, para que las dos digan siempre lo mismo
do
  local render = ES.RenderEarn
  function ES:RenderEarn(...)
    render(self, ...)
    -- (solo con una profesión abierta: sin ella no sale y no hay nada que repintar)
    local cw = self.CraftWindow
    if cw and cw.Refresh and cw.ProfessionOpen and cw.ProfessionOpen() then cw:Refresh() end
  end
end

---------------------------------------------------------------------------
-- Con la profesión abierta, el tooltip de lo que fabrica una receta que sabes (o el de la
-- receta) dice en una línea qué hace Ganar dinero con ella: en el lote, o por qué no sale
-- (Earn.WhyText). Bruno 21-12: «Tus recetas» se quitó por los tirones y un jugador no sabía
-- por qué Turtle Scale Gloves no salía. Una receta cada vez, solo al pasar el ratón
---------------------------------------------------------------------------
function ES.UI.EarnWhyTooltip(tooltip, id, isRecipe)
  if tooltip ~= GameTooltip or not id or not ES.db then return end
  if not (ES.CraftWindow and ES.CraftWindow.ProfessionOpen()) then return end
  local itemID = id
  if isRecipe then
    local r = ES.RecipeByID and ES:RecipeByID(id)
    itemID = r and r.out and r.out[1]
  end
  local text, good = ES.Earn.WhyText(itemID)
  if not text then return false end
  if good then
    tooltip:AddLine(L["Ganar dinero: "] .. text, 0.4, 1, 0.4, true)
  else
    tooltip:AddLine(L["Ganar dinero: "] .. text, 1, 0.82, 0, true)
  end
  return true
end

do
  local T = Enum and Enum.TooltipDataType
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and T then
    if T.Item then
      TooltipDataProcessor.AddTooltipPostCall(T.Item, function(tt, data) ES.UI.EarnWhyTooltip(tt, data and data.id) end)
    end
    for _, kind in ipairs({ "Spell", "Recipe", "RecipeRankInfo" }) do
      if T[kind] then
        TooltipDataProcessor.AddTooltipPostCall(T[kind], function(tt, data) ES.UI.EarnWhyTooltip(tt, data and data.id, true) end)
      end
    end
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      ES.UI.EarnWhyTooltip(tt, link and tonumber(tostring(link):match("item:(%d+)")))
    end)
  end
end