local _, ES = ...
local L = ES.L

---------------------------------------------------------------------------
-- Pestaña Mi oro (openspec add-gold-tab y add-gold-statement): el oro de todos tus personajes de
-- esta cuenta, como el panel de un banco. Arriba de la lista, un panel:
--   · cuatro tarjetas: ganado y gastado de la semana (y del mes), lo neto del mes y los movimientos;
--   · la gráfica de tu oro (7, 30, 90 días o un año), con la curva dorada de Inversiones;
--   · en qué gastaste más y lo que más te dio (semana o mes), en barras, y tu mejor inversión.
-- Debajo, el extracto: cada movimiento con su hora, el personaje y el saldo de la cuenta tras él,
-- como una cuenta corriente (Bruno 24-12: «tenemos que auditar si funciona bien»).
-- Igual para todos, con la app de Windows o sin ella (Bruno 27-12): sin ella, una tarjeta más dice para qué sirve.
---------------------------------------------------------------------------
local GREY = "|cff9d9d9d"
local ICON = "Interface\\Icons\\INV_Misc_Coin_01"
local HERO_H, CHART_H, GAP = 112, 184, 14
local HERO_CHARS = 4 -- personajes en el desglose de arriba

local CATS = ES.Localize({
  ah = "Casa de Subastas", mail = "Correo", vendor = "Vendedor", repair = "Reparaciones", trainer = "Instructor",
  taxi = "Vuelos", trade = "Comercio", loot = "Botín", quest = "Misiones", other = "Otros",
})
local CAT_ICONS = {
  ah = "Interface\\Icons\\INV_Misc_Coin_02", mail = "Interface\\Icons\\INV_Letter_15",
  vendor = "Interface\\Icons\\INV_Misc_Bag_10", repair = "Interface\\Icons\\Trade_BlackSmithing",
  trainer = "Interface\\Icons\\INV_Misc_Book_09", taxi = "Interface\\Icons\\INV_Misc_Map_01",
  trade = "Interface\\Icons\\INV_Misc_Coin_03", loot = "Interface\\Icons\\INV_Misc_Bag_07",
  quest = "Interface\\Icons\\INV_Misc_Note_01", other = ICON,
}
ES.GoldCats = CATS -- (pruebas)

-- Lo que sube en verde con «+», lo que baja en rojo con «-» (ES.UI.Signed es de costes)
local function Gain(copper) return ES.UI.Signed(-copper) end

-- «Hoy», «Ayer» o «lunes 22/12»
local function DayLabel(day, today)
  if day == today then return L["Hoy"] end
  if day == ES.GoldBook.AddDays(today, -1) then return L["Ayer"] end
  local names = CALENDAR_WEEKDAY_NAMES
  local wd = ES.GoldBook.WeekDay(day)
  local _, m, d = day:match("^(%d+)%-(%d+)%-(%d+)$")
  local short = string.format("%s/%s", d, m)
  local name = names and wd and names[wd]
  return name and (name .. " " .. short) or short
end
ES.GoldDayLabel = DayLabel -- (pruebas)

local function Clock(t)
  local fmt = date or (os and os.date)
  return fmt and fmt("%H:%M", t) or ""
end

-- Qué fue un movimiento del extracto, en palabras: «Venta en la AH: 20× Linen Cloth»
local KIND_TEXT = { sale = "Venta en la AH", post = "Depósito en la AH", vsale = "Vendido al vendedor", vbuy = "Comprado al vendedor" }
function ES.GoldMoveTitle(r)
  if r.gap then return L["Sin apuntar (otro PC, sin el addon...)"] end
  local what = CATS[r.c] or r.c
  if r.k and KIND_TEXT[r.k] then
    what = L[KIND_TEXT[r.k]]
    if r.i then
      local item = ES.UI.ItemLabel(r.i, r.nm or ("#" .. r.i))
      what = what .. ": " .. ((r.n and r.n > 1) and (r.n .. "× ") or "") .. item
    end
  elseif r.c == "ah" then
    what = r.d > 0 and L["Cobrado de la AH"] or L["Compra o depósito en la AH"]
  end
  return what
end

---------------------------------------------------------------------------
-- Las cifras del panel (sin pintar: también para las pruebas)
---------------------------------------------------------------------------
-- Categorías de un lado, de más a menos: { { cat, v } }
local function Ranked(by)
  local list = {}
  for cat, v in pairs(by or {}) do if v > 0 then list[#list + 1] = { cat = cat, v = v } end end
  table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.cat < b.cat end)
  return list
end

-- period: los días (7, 30, 90; "week" y "month" valen 7 y 30). Todo el panel va con el mismo periodo
function ES:GoldDashboard(today, period)
  today = today or ES.GoldBook.Day()
  local days = tonumber(period) or (period == "month" and 30 or 7)
  local week, month = ES.GoldBook.Totals(today, 7), ES.GoldBook.Totals(today, 30)
  if not (week and month) then return nil end
  local p = days == 7 and week or days == 30 and month or ES.GoldBook.Totals(today, days)
  return { days = days, period = p, week = week, month = month, spent = Ranked(p.outBy), earned = Ranked(p.incBy) }
end

-- Los puntos de la gráfica: { day (número), price (cobre), time }, del más viejo a hoy, desde el
-- primer día con datos; {} con menos de 2 días
function ES:GoldChartPoints(today, n)
  today = today or ES.GoldBook.Day()
  n = n or 30
  local step = n > 100 and 4 or 1 -- (un año: un punto cada 4 días, contando desde hoy; se ve igual y pinta la cuarta parte)
  local r = ES.GoldBook.Report(ES.GoldBook.AddDays(today, -(n - 1)), today)
  local out, started = {}, false
  local days = r and r.days or {}
  local now, peak = time(), 0
  for i, d in ipairs(days) do if d.total > (days[peak] and days[peak].total or 0) then peak = i end end
  for i, d in ipairs(days) do
    local first = not started and d.total ~= 0
    started = started or d.total ~= 0
    -- (el primero y el máximo, siempre: tu máximo de oro sale en Tu ritmo)
    if started and (first or i == peak or (#days - i) % step == 0) then
      out[#out + 1] = { day = ES.GoldBook.DayNumber(d.day), price = d.total, total = d.total, dayText = d.day,
        time = now - (#days - i) * 86400 }
    end
  end
  if #out < 2 then return {} end
  out.gap = step > 1 and step or nil
  return out
end

-- Las filas de la pestaña (sin pintar: también para las pruebas). view: "summary" (nada: solo el
-- panel), "earn" (lo de Ganar dinero), "earned" o "spent" (la tabla del origen elegido; devuelve
-- también los orígenes), "statement" (el extracto por días) o nil (Ganar dinero y el extracto)
function ES:GoldLines(today, view, days)
  today = today or ES.GoldBook.Day()
  days = days or 7
  local sum = ES.GoldBook.Summary(today)
  local page = self.goldPage
  if view == "earned" or view == "spent" then
    local lines, origins = ES:GoldDetailLines(today, view, days, page and page.goldCat, page and page.goldItem)
    return lines, sum, origins
  end
  local detail = ES.GoldDetails[view]
  if detail then return detail.lines(today, days, page), sum end
  local lines = {}
  if view == nil then ES.UI.EarnResultLines(lines) end
  if view == nil or view == "statement" then
    for _, l in ipairs(ES:GoldExtractLines(today, days, page and page.goldOpen, page and page.goldOpenChild)) do lines[#lines + 1] = l end
  end
  return lines, sum
end

-- El día de un movimiento. date() por movimiento era lo más lento de Mi oro: una vez por cuarto de hora
-- (los husos horarios van de 15 en 15 minutos)
local dayOf = {}
local function DayOf(r)
  if r.day then return r.day end
  local q = math.floor(r.t / 900)
  local d = dayOf[q]
  if not d then d = ES.GoldBook.Day(r.t) or "" dayOf[q] = d end
  return d
end

-- Lo viejo sumado por día (GoldBook.EachOld), como movimientos: con su día (r.day) y sin hora. Leer un año
-- cuesta: se guarda hasta que cambie algo o se cierre la página (ES.GoldForgetOld)
local oldCache = {}
function ES.GoldForgetOld() oldCache = {} end
local function OldMoves(from, today)
  local sig = table.concat({ tostring(ES.GoldBook.Root()), ES.Archive.rev, ES.GoldBook.Scope(), tostring(ES:CharKey()), from, today }, "|")
  if oldCache.sig == sig then return oldCache.rows end
  local h, m, s = (date or os.date)("%H:%M:%S", time()):match("(%d+):(%d+):(%d+)")
  local noon, n0 = time() - (h * 3600 + m * 60 + s) + 43200, ES.GoldBook.DayNumber(today)
  local rows = {}
  ES.GoldBook.EachOld(from, today, function(o)
    o.t = noon - (n0 - ES.GoldBook.DayNumber(o.day)) * 86400
    if not o.n or o.n <= 0 then o.n = math.max(1, o.x) end
    rows[#rows + 1] = o
  end)
  oldCache = { sig = sig, rows = rows }
  return rows
end

-- Los movimientos de `days` días: los sueltos y lo viejo sumado por día. only: { [día] = true }, solo esos
local function PeriodMoves(today, days, only)
  local from = ES.GoldBook.AddDays(today, -(days - 1))
  local out, keys = {}, {}
  dayOf = {}
  local root = ES.GoldBook.Root()
  local chars = ES.GoldBook.Scoped(root and root.chars)
  for key, c in pairs(chars) do
    if type(key) == "string" and type(c) == "table" and type(c.moves) == "table" then keys[#keys + 1] = key end
  end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local moves = chars[key].moves
    for i = #moves, 1, -1 do
      local r = moves[i]
      if type(r) == "table" and type(r.t) == "number" and type(r.d) == "number" then
        local d = DayOf(r)
        if d >= from and (not only or only[d]) then out[#out + 1] = r end
      end
    end
  end
  if only then
    for d in pairs(only) do
      if d >= from then
        ES.GoldBook.EachOld(d, d, function(o)
          if not o.n or o.n <= 0 then o.n = math.max(1, o.x) end
          out[#out + 1] = o
        end)
      end
    end
  else
    for _, o in ipairs(OldMoves(from, today)) do out[#out + 1] = o end
  end
  return out
end
ES.GoldPeriodMoves = PeriodMoves -- (pruebas)

-- Lo que más oro te ha dado (Bruno 24-12: «tiene que salir… con que hemos ganado más oro, pero a
-- nivel de transacción»): por objeto, lo cobrado menos lo pagado y los depósitos en esos días
-- (ES:GoldItems, GoldDetails.lua). Lo que queda en pérdida no sale. Los `n` con más oro neto:
-- { { itemID, net, sold, bought, nm, cat } }
function ES:GoldTopItems(today, days, n)
  local out = {}
  for _, x in ipairs(ES:GoldItems(today or ES.GoldBook.Day(), days)) do
    if x.v > 0 then x.net = x.v out[#out + 1] = x end
  end
  table.sort(out, function(a, b) if a.net ~= b.net then return a.net > b.net end return a.itemID < b.itemID end)
  for i = #out, (n or 3) + 1, -1 do out[i] = nil end
  return out
end

---------------------------------------------------------------------------
-- Ganado, Gastado y Extracto (Bruno 24-12, propuesta aprobada «Addon: Ganado, Gastado y Extracto»):
-- a la izquierda los orígenes de más a menos (cifra, % y barra); a la derecha el detalle del
-- elegido, agrupado como lo agrupan Accountant, TSM y los registros de botín:
--   · Subasta y vendedor: una fila por objeto (unidades, precio medio, total); lo gris del vendedor
--     en una sola fila y los depósitos de la AH juntos al final. Clic en un objeto: sus ventas una
--     a una (las únicas filas de movimiento suelto de Ganado y Gastado);
--   · Botín y misiones: una fila por zona; correo y comercio: una por persona;
--   · Reparaciones, vuelos, instructor y otros: una por día.
-- Todo cuadra al cobre: lo que no tiene detalle (días de antes de apuntar cada movimiento, el correo
-- entre tus personajes) sale en su fila, nunca se esconde. Sin zona, objeto o persona (movimientos
-- viejos), por día: no se inventa nada. En las tablas, hasta la plata; en las tarjetas, oro redondo
---------------------------------------------------------------------------
local BY_ITEM = { ah = true, vendor = true }
local BY_ZONE = { loot = true, quest = true }
local BY_PERSON = { mail = true, trade = true }
local ZONE_ICON = "Interface\\Icons\\INV_Misc_Map02"
local GROUP_ORDER = { item = 1, grey = 1, zone = 1, person = 1, day = 2, deposits = 3, oldday = 4, rest = 5 }

-- Hasta la plata (las tablas) y en oro redondo (las tarjetas de orígenes)
local function Coins(v)
  v = math.abs(v)
  return ES.Money(v >= 100 and (v - v % 100) or v)
end
local function RoundGold(v)
  v = math.abs(v)
  return ES.Money(v >= 10000 and math.floor(v / 10000 + 0.5) * 10000 or (v >= 100 and (v - v % 100) or v))
end
-- Con su signo y color: ganado en verde con «+», gastado en rojo con «-»
local function Side(v, earned)
  local c = math.abs(v)
  c = c >= 100 and (c - c % 100) or c
  return ES.UI.Signed(earned and -c or c)
end
ES.GoldCoins, ES.GoldRoundGold = Coins, RoundGold -- (pruebas)

-- Los orígenes de un lado en `days` días: { total, earned, list = { { cat, v, pct } } } (sin los de cero)
function ES:GoldOrigins(today, days, side)
  today = today or ES.GoldBook.Day()
  local t = ES.GoldBook.Totals(today, days)
  if not t then return nil end
  local earned = side ~= "spent"
  local total = earned and t.inc or t.out
  local list = Ranked(earned and t.incBy or t.outBy)
  for _, x in ipairs(list) do x.pct = total > 0 and x.v / total or 0 end
  return { total = total, earned = earned, list = list }
end

-- Agrupa los movimientos de una categoría y un lado según su regla. catTotal (lo de Totals): lo que
-- no sale de los movimientos va en una fila «rest» para que cuadre al cobre. Cada grupo:
-- { kind = item|grey|zone|person|day|deposits|rest, item, label, day, count, units, total (cobre, sin signo) }
-- dayTotals (opcional, { [día] = cobre } de los totales del día): lo que no tiene movimientos sale por
-- día con su total («13/12 · Sin desglose»), no en una sola fila (Bruno 24-12: «¿no teníamos datos de antes?»)
function ES.GoldGroups(moves, cat, earned, catTotal, dayTotals)
  local by, list, sum = {}, {}, 0
  local function Add(key, kind, r, n)
    local g = by[key]
    if not g then
      g = { kind = kind, count = 0, units = 0, total = 0, moves = {} }
      by[key] = g
      list[#list + 1] = g
    end
    g.count = g.count + (n or 1)
    g.units = g.units + (r.n or 1)
    g.total = g.total + math.abs(r.d)
    g.moves[#g.moves + 1] = r
    if not g.t or r.t > g.t then g.t, g.last = r.t, r end
    if not g.t0 or r.t < g.t0 then g.t0, g.first = r.t, r end
    return g
  end
  for _, r in ipairs(moves) do
    if r.c == cat and ((earned and r.d > 0) or (not earned and r.d < 0)) then
      sum = sum + math.abs(r.d)
      local x = tonumber(r.x) or 1
      if BY_ITEM[cat] and r.k == "post" then
        Add("post", "deposits", r)
      elseif BY_ITEM[cat] and r.i then
        local _, quality = ES:GetItemData(r.i)
        if cat == "vendor" and quality == 0 then
          Add("grey", "grey", r)
        else
          local g = Add("i" .. r.i, "item", r, x)
          g.item, g.nm = r.i, g.nm or r.nm
        end
      elseif BY_ZONE[cat] and r.z then
        Add("z" .. r.z, "zone", r, x).label = r.z
      elseif BY_PERSON[cat] and r.p then
        Add("p" .. r.p, "person", r, x).label = r.p
      else
        local d = DayOf(r)
        Add("d" .. tostring(d), "day", r, x).day = d
      end
    end
  end
  table.sort(list, function(a, b)
    local ra, rb = GROUP_ORDER[a.kind], GROUP_ORDER[b.kind]
    if ra ~= rb then return ra < rb end
    if a.kind == "day" then return (a.day or "") > (b.day or "") end
    if a.total ~= b.total then return a.total > b.total end
    return tostring(a.item or a.label or "") < tostring(b.item or b.label or "")
  end)
  local rest = catTotal and (catTotal - sum) or 0
  if dayTotals and rest ~= 0 then
    local byDay = {}
    for _, r in ipairs(moves) do
      if r.c == cat and ((earned and r.d > 0) or (not earned and r.d < 0)) then
        local d = DayOf(r)
        byDay[d] = (byDay[d] or 0) + math.abs(r.d)
      end
    end
    local olds = {}
    for d, v in pairs(dayTotals) do
      local diff = v - (byDay[d] or 0)
      if diff > 0 then olds[#olds + 1] = { kind = "oldday", day = d, total = diff, count = 0, units = 0, moves = {} } end
    end
    table.sort(olds, function(a, b) return a.day > b.day end)
    for _, g in ipairs(olds) do
      if (rest > 0 and g.total <= rest) then list[#list + 1] = g rest = rest - g.total end
    end
  end
  if rest ~= 0 then list[#list + 1] = { kind = "rest", total = rest, count = 0, units = 0, moves = {}, mail = cat == "mail" } end
  return list, sum
end

-- Lo que dice la columna de veces de cada categoría
local COUNT_HEAD = { loot = "Bichos", quest = "Veces", mail = "Envíos", trade = "Veces" }
local function HeadLine(cat)
  if BY_ITEM[cat] then
    return { head = true, title = GREY .. L["Objeto"] .. "|r", cols = { GREY .. L["Unidades"] .. "|r", GREY .. L["Precio medio"] .. "|r" },
      value = GREY .. L["Total"] .. "|r" }
  end
  local first = BY_ZONE[cat] and L["Zona"] or BY_PERSON[cat] and L["Persona"] or L["Día"]
  return { head = true, title = GREY .. first .. "|r", cols = { GREY .. L[COUNT_HEAD[cat] or "Veces"] .. "|r" }, value = GREY .. L["Total"] .. "|r" }
end

-- La fila de lo que no tiene detalle: corta, para que quepa en todos los idiomas, y la explicación en
-- el tooltip (Bruno 24-12: «se corta, no se entiende qué dice ni se puede solucionar»)
local function RestTitle(g)
  if g.mail and g.total < 0 then return L["Entre tus personajes"] end
  return L["Sin desglose"]
end
local function RestTip(own)
  return function(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if own then
      GameTooltip:AddLine(L["Entre tus personajes"], 1, 0.82, 0)
      GameTooltip:AddLine(L["Oro que se mandaron tus personajes por correo: no es ni ganado ni gastado, solo cambia de sitio."], 0.8, 0.8, 0.8, true)
    else
      GameTooltip:AddLine(L["Sin desglose"], 1, 0.82, 0)
      GameTooltip:AddLine(L["De estos días solo se guardó el total, sin cada movimiento: son de antes de que el addon empezara a apuntarlos. No hay que hacer nada: lo nuevo sale con su detalle."], 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end
end
ES.GoldRestTitle = RestTitle -- (pruebas)

-- Cuándo pasó (openspec gold-item-dates; Bruno 29-12): el día y la hora, o los del último si fueron varios días.
-- De lo viejo, sumado por día, no se sabe la hora: solo el día
local function WhenText(g, today)
  local r = g.last
  if not r then return nil end
  local day = DayOf(r)
  if day == "" then return nil end
  local text = DayLabel(day, today) .. (r.day and "" or " " .. Clock(r.t))
  return DayOf(g.first) ~= day and string.format(L["Última vez: %s"], text) or text
end

-- Una fila de un grupo en la tabla de un origen
local function GroupLine(g, cat, earned, today)
  local cols1 = BY_ITEM[cat]
  local when = g.kind ~= "day" and WhenText(g, today) or nil
  when = when and GREY .. when .. "|r"
  local value = (g.kind == "rest" and g.total < 0) and Side(g.total, not earned) or Side(g.total, earned)
  if g.kind == "item" then
    local name, _, texture = ES:GetItemData(g.item)
    local itemID = g.item
    return {
      icon = texture or CAT_ICONS[cat] or ICON, title = ES.UI.ItemLabel(itemID, name or g.nm or ("#" .. itemID)), sub = when,
      cols = { tostring(g.units), Coins(g.total / math.max(1, g.units)) }, value = value, item = itemID, group = g,
      onClick = function()
        local page = ES.goldPage
        if page then ES.GoldGo(page.goldView, { cat = page.goldCat, item = itemID }) end
      end,
    }
  end
  local title, icon, sub = nil, CAT_ICONS[cat] or ICON, when
  if g.kind == "grey" then title = L["Objetos grises"]
  elseif g.kind == "deposits" then title, icon = GREY .. L["Depósitos"] .. "|r", CAT_ICONS.ah
  elseif g.kind == "zone" then title, icon = g.label, ZONE_ICON
  elseif g.kind == "person" then title = g.label
  elseif g.kind == "day" then title = DayLabel(g.day, today)
  elseif g.kind == "oldday" then
    title, icon, sub = DayLabel(g.day, today), ICON, GREY .. L["Sin desglose"] .. "|r"
  else title, icon = GREY .. RestTitle(g) .. "|r", ICON end
  local tooltip = (g.kind == "rest" or g.kind == "oldday") and RestTip(g.kind == "rest" and g.mail and g.total < 0) or nil
  local cols
  if cols1 then
    -- (en las tablas de objetos, las filas sin objeto dicen sus veces abajo)
    if g.kind == "grey" then cols = { tostring(g.units), "" }
    else
      cols = { "", "" }
      if g.count > 0 then sub = GREY .. string.format(L["%d veces"], g.count) .. "|r" .. (when and ES.SEP .. when or "") end
      if g.kind == "oldday" then sub = GREY .. L["Sin desglose"] .. "|r" end
    end
  else
    cols = { (g.kind == "rest" or g.kind == "oldday") and "" or tostring(g.count) }
  end
  return { icon = icon, title = title, sub = sub, cols = cols, value = value, group = g, tooltip = tooltip }
end

-- Una tabla no pasa de MAX_ROWS filas (cada una es un marco del juego: con un año, miles). Lo demás, en una
-- última que lo suma: la tabla sigue cuadrando
local MAX_ROWS = 150
ES.GOLD_MAX_ROWS = MAX_ROWS -- (pruebas)
local function MoreLine(n, total, earned, cols)
  if total < 0 then earned = not earned end
  return { icon = ICON, title = GREY .. string.format(L["y %d más"], n) .. "|r", cols = cols, value = Side(total, earned),
    more = n, total = total }
end

-- Las ventas (o compras) de un objeto, una a una: fecha y hora, unidades, precio y total. Lo viejo está
-- sumado por día: sin hora
local function ItemLines(moves, cat, earned, itemID, today)
  local name, _, texture = ES:GetItemData(itemID)
  local lines = {
    { icon = texture or ICON, title = ES.UI.ItemLabel(itemID, name or ("#" .. itemID)), item = itemID, value = "" },
    { head = true, title = GREY .. (earned and L["Venta"] or L["Compra"]) .. "|r", cols = { GREY .. L["Unidades"] .. "|r", GREY .. L["Precio"] .. "|r" },
      value = GREY .. L["Total"] .. "|r" },
  }
  local list = {}
  for _, r in ipairs(moves) do
    if r.i == itemID and r.c == cat and r.k ~= "post" and ((earned and r.d > 0) or (not earned and r.d < 0)) then
      list[#list + 1] = { r = r, at = #list }
    end
  end
  table.sort(list, function(a, b) if a.r.t ~= b.r.t then return a.r.t > b.r.t end return a.at < b.at end)
  local units, total = 0, 0
  for i, x in ipairs(list) do
    local r = x.r
    local n = math.max(1, r.n or 1)
    if i <= MAX_ROWS then
      local _, m, d = DayOf(r):match("^(%d+)%-(%d+)%-(%d+)$")
      lines[#lines + 1] = { title = string.format("%s/%s  ", d, m) .. (r.day and "" or GREY .. Clock(r.t) .. "|r"),
        cols = { tostring(n), Coins(math.abs(r.d) / n) }, value = Side(r.d, earned), move = r }
    else
      units, total = units + n, total + math.abs(r.d)
    end
  end
  if #list > MAX_ROWS then lines[#lines + 1] = MoreLine(#list - MAX_ROWS, total, earned, { tostring(units), "" }) end
  return lines
end

-- Lo más reciente arriba (Bruno 29-12: «tendría que estar ordenado por fecha»), por el último movimiento de cada
-- fila. En el mismo día, lo que no tiene hora (lo viejo) detrás; lo que no se sabe de qué día es, al final
local function ByDate(groups)
  for i, g in ipairs(groups) do
    local r = g.last
    g.at, g.onDay, g.clock = i, g.kind == "rest" and "" or g.day or r and DayOf(r) or "", r and not r.day and r.t or 0
  end
  table.sort(groups, function(a, b)
    if a.onDay ~= b.onDay then return a.onDay > b.onDay end
    if a.clock ~= b.clock then return a.clock > b.clock end
    return a.at < b.at
  end)
end

-- La tabla de lo ganado (side = "earned") o lo gastado ("spent") en `days` días, del origen `cat`
-- (sin él, el primero); con itemID, las ventas de ese objeto. Devuelve las líneas y los orígenes
function ES:GoldDetailLines(today, side, days, cat, itemID)
  today = today or ES.GoldBook.Day()
  local origins = self:GoldOrigins(today, days, side)
  if not origins then return {}, nil end
  local earned = origins.earned
  local pick
  for _, x in ipairs(origins.list) do if x.cat == cat then pick = x end end
  pick = pick or origins.list[1]
  origins.cat = pick and pick.cat
  if not pick then return { { title = GREY .. L["Nada en estos días."] .. "|r" } }, origins end
  local moves = PeriodMoves(today, days)
  if itemID then return ItemLines(moves, pick.cat, earned, itemID, today), origins end
  local lines = { HeadLine(pick.cat) }
  -- «Otros» sin explicar no dice nada (Bruno 24-12): qué es, en la primera fila
  if pick.cat == "other" then
    lines[#lines + 1] = { icon = ICON, title = L["Qué es «Otros»"], sub = GREY .. L["Dinero que llegó sin una ventana abierta que diga de dónde."] .. "|r",
      tooltip = function(row)
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Qué es «Otros»"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Dinero que entró o salió sin ninguna ventana abierta (vendedor, subasta, correo, botín, misión…) que diga de dónde viene. Hasta el 24-12, el dinero de los bichos recogido con el botín automático rápido caía aquí; ya se apunta como Botín."], 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
      end, info = true }
  end
  local dayTotals = {}
  local report = ES.GoldBook.Report(ES.GoldBook.AddDays(today, -(days - 1)), today)
  for _, d in ipairs(report and report.days or {}) do
    local v = (earned and d.incBy or d.outBy)[pick.cat]
    if v and v > 0 then dayTotals[d.day] = v end
  end
  local groups = ES.GoldGroups(moves, pick.cat, earned, pick.v, dayTotals)
  ByDate(groups)
  local rest = 0
  for i, g in ipairs(groups) do
    if i <= MAX_ROWS then lines[#lines + 1] = GroupLine(g, pick.cat, earned, today) else rest = rest + g.total end
  end
  if #groups > MAX_ROWS then lines[#lines + 1] = MoreLine(#groups - MAX_ROWS, rest, earned, BY_ITEM[pick.cat] and { "", "" } or { "" }) end
  return lines, origins
end

-- Movimientos de oro (Bruno 24-12: «como una cuenta corriente»): una fila por día con lo que entró,
-- salió, el neto y el saldo al cerrar; hoy abierto y los demás cerrados (open[day] lo cambia). Dentro
-- de un día, una fila por origen y lado, de más a menos, todas a la vista; su flecha abre todo lo de
-- dentro (openChild[day .. "|" .. key]). Lo que no tiene movimientos, en «Sin desglose».
-- (Bruno 25-12: vendió 17 cosas de Zul'Farrak y solo veía 2: antes salían 4 orígenes por lado, con cada
-- objeto como uno, y el resto en una fila que no se abría. Nada se esconde)
local function ExtractChildren(moves, day)
  local by, list = {}, {}
  for _, r in ipairs(moves) do
    local earned = r.d > 0
    local key = (earned and "+" or "-") .. r.c
    local c = by[key]
    if not c then
      c = { key = key, cat = r.c, earned = earned, total = 0, count = 0, units = 0, moves = {} }
      by[key] = c
      list[#list + 1] = c
    end
    c.total = c.total + math.abs(r.d)
    c.count = c.count + (tonumber(r.x) or 1)
    c.units = c.units + (r.n or 1)
    c.moves[#c.moves + 1] = r
  end
  -- Lo de Report que no sale de los movimientos (de antes de apuntarlos, el correo entre tus personajes)
  for _, side in ipairs({ { "incBy", true }, { "outBy", false } }) do
    local sums = {}
    for _, c in ipairs(list) do if c.earned == side[2] then sums[c.cat] = (sums[c.cat] or 0) + c.total end end
    local diff = 0
    for cat, v in pairs(day[side[1]] or {}) do diff = diff + v - (sums[cat] or 0) end
    for cat, v in pairs(sums) do if not (day[side[1]] or {})[cat] then diff = diff - v end end
    if diff ~= 0 then
      list[#list + 1] = { key = (side[2] and "+" or "-") .. "rest", rest = true, earned = side[2], total = diff, count = 0, units = 0, moves = {} }
    end
  end
  table.sort(list, function(a, b)
    if (a.rest == true) ~= (b.rest == true) then return not a.rest end
    if a.total ~= b.total then return a.total > b.total end
    return a.key < b.key
  end)
  return list
end
ES.GoldExtractChildren = ExtractChildren -- (pruebas)

local function ChildTitle(c)
  if c.rest then return GREY .. (c.total < 0 and L["Entre tus personajes"] or L["Sin desglose"]) .. "|r", nil end
  local what = CATS[c.cat] or c.cat
  if c.cat == "loot" then return what, string.format(L["%d bichos"], c.count) end
  if c.cat == "vendor" then return what, string.format(L["%d objetos"], c.units) end
  return what, string.format(L["%d veces"], c.count)
end

-- Todo lo de dentro de un origen de un día, de más a menos: { kind = item|deposits|zone|person|none,
-- item, label, units, count, total }. Suman el origen al cobre: lo que no dice qué es va en «Sin
-- identificar», al final. El dinero suelto nunca moneda a moneda (Bruno 24-12: «226 líneas que no aportan»)
local function ChildGroups(c)
  local by, list = {}, {}
  for _, r in ipairs(c.moves) do
    local kind, id = "none", nil
    if BY_ITEM[c.cat] then
      if r.k == "post" then kind = "deposits" elseif r.i then kind, id = "item", r.i end
    elseif BY_ZONE[c.cat] and r.z then kind, id = "zone", r.z
    elseif BY_PERSON[c.cat] and r.p then kind, id = "person", r.p end
    local key = kind .. tostring(id)
    local g = by[key]
    if not g then
      g = { kind = kind, item = kind == "item" and id or nil, label = kind ~= "item" and id or nil, units = 0, count = 0, total = 0 }
      by[key] = g
      list[#list + 1] = g
    end
    g.nm = g.nm or r.nm
    g.units, g.count, g.total = g.units + (r.n or 1), g.count + (tonumber(r.x) or 1), g.total + math.abs(r.d)
  end
  table.sort(list, function(a, b)
    if (a.kind == "none") ~= (b.kind == "none") then return b.kind == "none" end
    if a.total ~= b.total then return a.total > b.total end
    return tostring(a.item or a.label) < tostring(b.item or b.label)
  end)
  return list
end
ES.GoldExtractGroups = ChildGroups -- (pruebas)

-- ¿Tiene algo que abrir? Un objeto o los depósitos, siempre; una sola zona o persona, no dice nada nuevo
local function Expandable(c)
  if c.rest then return false end
  local groups = ChildGroups(c)
  local first = groups[1]
  return first ~= nil and (first.kind == "item" or first.kind == "deposits" or #groups > 1)
end
ES.GoldExtractExpandable = Expandable -- (pruebas)

local function GroupTitle(c, g)
  if g.kind == "item" then
    return ES.UI.ItemLabel(g.item, select(1, ES:GetItemData(g.item)) or g.nm or ("#" .. g.item))
      .. (g.units > 1 and ("  " .. GREY .. string.format(L["%d uds."], g.units) .. "|r") or "")
  end
  local label = g.kind == "deposits" and L["Depósitos"] or g.kind == "none" and L["Sin identificar"] or g.label
  return label .. "  " .. GREY .. string.format(c.cat == "loot" and L["%d bichos"] or L["%d veces"], g.count) .. "|r"
end

-- «diciembre 2026» (sin los nombres del juego, «12/2026»)
local MONTHS = { "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER" }
local function MonthLabel(month)
  local y, m = month:match("^(%d+)%-(%d+)$")
  local name = _G["FULLDATE_MONTH_" .. MONTHS[tonumber(m)]]
  return type(name) == "string" and (name .. " " .. y) or (m .. "/" .. y)
end

-- En más de 100 días, una fila por mes que se abre en sus días (open["AAAA-MM"]; el de hoy, abierto)
function ES:GoldExtractLines(today, days, open, openChild)
  today = today or ES.GoldBook.Day()
  open, openChild = open or {}, openChild or {}
  local r = ES.GoldBook.Report(ES.GoldBook.AddDays(today, -(days - 1)), today)
  if not r then return {} end
  local byMonth, thisMonth = days > 100, today:sub(1, 7)
  local function Open(key, now)
    if open[key] == nil then return key == now end
    return open[key]
  end
  local function Toggle(key, isOpen)
    return function()
      local page = ES.goldPage
      if not page then return end
      page.goldOpen = page.goldOpen or {}
      page.goldOpen[key] = not isOpen
      ES:RenderGold()
    end
  end
  local months, wanted = {}, {} -- (solo se leen los movimientos de los días abiertos)
  for _, d in ipairs(r.days) do
    local key = d.day:sub(1, 7)
    local m = months[key] or { inc = 0, out = 0, total = 0, key = key }
    months[key] = m
    m.inc, m.out, m.total = m.inc + d.inc, m.out + d.out, d.total
    if Open(d.day, today) and (not byMonth or Open(key, thisMonth)) then wanted[d.day] = true end
  end
  local byDay = {}
  for _, m in ipairs(PeriodMoves(today, days, wanted)) do
    local d = DayOf(m)
    byDay[d] = byDay[d] or {}
    table.insert(byDay[d], m)
  end
  local base = byMonth and 14 or 0
  local lines = { { head = true, title = GREY .. L["Día"] .. "|r",
    cols = { GREY .. L["Entró"] .. "|r", GREY .. L["Salió"] .. "|r", GREY .. L["Neto"] .. "|r" }, value = GREY .. L["Saldo"] .. "|r", colW = 104 } }
  local shownMonth
  for i = #r.days, 1, -1 do
    local d = r.days[i]
    local month = months[d.day:sub(1, 7)]
    local monthOpen = not byMonth or Open(month.key, thisMonth)
    if byMonth and shownMonth ~= month and (month.inc + month.out > 0 or month.key == thisMonth) then
      shownMonth = month
      lines[#lines + 1] = {
        arrow = monthOpen and "open" or "closed", title = MonthLabel(month.key),
        cols = { month.inc > 0 and Side(month.inc, true) or "", month.out > 0 and Side(month.out, false) or "", Gain(month.inc - month.out) },
        value = ES.Money(month.total - month.total % 100), colW = 104, extractMonth = month.key, open = monthOpen,
        onClick = Toggle(month.key, monthOpen),
      }
    end
    if monthOpen and (d.inc + d.out > 0 or d.day == today) then
      local isOpen = Open(d.day, today)
      local day = d.day
      lines[#lines + 1] = {
        indent = byMonth and base or nil, arrow = isOpen and "open" or "closed", title = DayLabel(d.day, today),
        cols = { d.inc > 0 and Side(d.inc, true) or "", d.out > 0 and Side(d.out, false) or "", Gain(d.inc - d.out) },
        value = ES.Money(d.total - d.total % 100), colW = 104, extractDay = day, open = isOpen,
        onClick = Toggle(day, isOpen),
      }
      if isOpen then
        for _, c in ipairs(ExtractChildren(byDay[d.day] or {}, d)) do
          local key = day .. "|" .. c.key
          local title, sub = ChildTitle(c)
          local detail = Expandable(c)
          local childOpen = detail and openChild[key] == true
          local icon = not c.rest and CAT_ICONS[c.cat] or ICON
          local amount = c.rest and math.abs(c.total) or c.total
          local earned = c.earned
          if c.rest and c.total < 0 then earned = not earned end
          lines[#lines + 1] = {
            indent = 14 + base, arrow = detail and (childOpen and "open" or "closed") or nil, icon = icon,
            title = title .. (sub and ("  " .. GREY .. sub .. "|r") or ""),
            cols = { earned and Side(amount, true) or "", (not earned) and Side(amount, false) or "", "" }, value = "", colW = 104,
            child = c, open = childOpen, tooltip = c.rest and RestTip(c.total < 0) or nil,
            onClick = detail and function()
              local page = ES.goldPage
              if not page then return end
              page.goldOpenChild = page.goldOpenChild or {}
              page.goldOpenChild[key] = not childOpen
              ES:RenderGold()
            end or nil,
          }
          if childOpen then
            for _, g in ipairs(ChildGroups(c)) do
              lines[#lines + 1] = { indent = 74 + base, dim = true, title = GroupTitle(c, g), item = g.item,
                cols = { c.earned and Coins(g.total) or "", (not c.earned) and Coins(g.total) or "", "" }, value = "", colW = 104,
                group = g, height = 26 }
            end
          end
        end
      end
    end
  end
  return lines
end

---------------------------------------------------------------------------
-- El panel
---------------------------------------------------------------------------
local function Card(parent)
  local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  ES.UI.RowStyle(c)
  c.stripe = c:CreateTexture(nil, "ARTWORK")
  c.stripe:SetPoint("TOPLEFT", 3, -3)
  c.stripe:SetPoint("BOTTOMLEFT", 3, 3)
  c.stripe:SetWidth(3)
  c.stripe:SetColorTexture(0.8, 0.62, 0.26, 0.6)
  return c
end

local function Title(card, text)
  local t = ES.UI.Label(card, text, "GameFontNormal")
  t:SetPoint("TOPLEFT", 16, -12)
  return t
end

-- Ganado o gastado: el título, la cifra del periodo y en qué, en barras (c:SetBars(total, list, signo))
local BARS = 4
local function BarsCard(parent, title)
  local c = Card(parent)
  c.title = Title(c, title)
  c.total = ES.UI.Label(c, "", "GameFontHighlightLarge")
  c.total:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
  c.bars = {}
  for i = 1, BARS do
    local b = {}
    local y = -64 - (i - 1) * 26
    b.label = ES.UI.Label(c, "", "GameFontHighlightSmall")
    b.label:SetPoint("TOPLEFT", 16, y)
    b.value = ES.UI.Label(c, "", "GameFontHighlightSmall")
    b.value:SetPoint("TOPRIGHT", -16, y)
    b.track = c:CreateTexture(nil, "BORDER")
    b.track:SetPoint("TOPLEFT", 16, y - 14)
    b.track:SetPoint("TOPRIGHT", -16, y - 14)
    b.track:SetHeight(4)
    b.track:SetColorTexture(1, 1, 1, 0.05)
    b.fill = c:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT", b.track, "TOPLEFT", 0, 0)
    b.fill:SetHeight(4)
    c.bars[i] = b
  end
  c.empty = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.empty:SetPoint("TOPLEFT", 16, -66)
  function c:SetBars(total, list, sign, color)
    self.total:SetText(Gain(sign * total))
    local top = list[1] and list[1].v or 0
    local width = (tonumber(self:GetWidth()) or 300) - 32
    for i, b in ipairs(self.bars) do
      local x = list[i]
      local shown = x ~= nil
      b.label:SetShown(shown) b.value:SetShown(shown) b.track:SetShown(shown) b.fill:SetShown(shown)
      if x then
        b.label:SetText(CATS[x.cat] or x.cat)
        b.value:SetText(Gain(sign * x.v))
        b.fill:SetColorTexture(color[1], color[2], color[3], 0.85)
        b.fill:SetWidth(math.max(2, width * x.v / math.max(1, top)))
      end
    end
    self.empty:SetText(#list == 0 and L["Nada en estos días."] or "")
    self.stripe:SetColorTexture(color[1], color[2], color[3], 0.9)
    self.list = list
  end
  return c
end

-- «Toda la cuenta · Este personaje» encima de la cifra, como dos enlaces: el elegido en dorado (Bruno
-- 25-12: el selector de la barra ocupaba demasiado). Se recuerda (ES.db.goldScope) y cambia toda la vista
local function ScopeLinks(parent)
  local links = {}
  local function Paint(b, hover)
    if b.on or hover then b.text:SetTextColor(1, 0.82, 0) else b.text:SetTextColor(0.5, 0.5, 0.5) end
  end
  for i, x in ipairs({ { "account", L["Toda la cuenta"] }, { "char", L["Este personaje"] } }) do
    local b = CreateFrame("Button", nil, parent)
    b.text = ES.UI.Label(b, x[2], "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 0, 0)
    b:SetSize((tonumber(b.text:GetStringWidth()) or 80) + 2, 16)
    if i == 2 then
      links.sep = ES.UI.Label(parent, ES.SEP, "GameFontDisableSmall")
      links.sep:SetPoint("LEFT", links.account, "RIGHT", 0, 0)
      b:SetPoint("LEFT", links.sep, "RIGHT", 0, 0)
    end
    b:SetScript("OnClick", function() ES.GoldBook.SetScope(x[1]) ES:RenderGold() end)
    b:SetScript("OnEnter", function(self) Paint(self, true) end)
    b:SetScript("OnLeave", function(self) Paint(self) end)
    links[x[1]] = b
  end
  function links:Update()
    local scope = ES.GoldBook.Scope()
    for _, key in ipairs({ "account", "char" }) do
      self[key].on = key == scope
      Paint(self[key])
    end
  end
  return links
end

-- Arriba: el oro de toda la cuenta en grande, cuánto cambió en el periodo y cada personaje con su parte
local function HeroCard(parent)
  local c = Card(parent)
  c.stripe:SetColorTexture(1, 0.78, 0.2, 0.9)
  c.glow = c:CreateTexture(nil, "BACKGROUND", nil, 1)
  c.glow:SetPoint("TOPLEFT", 3, -3)
  c.glow:SetPoint("BOTTOMLEFT", 3, 3)
  c.glow:SetWidth(320)
  c.glow:SetColorTexture(1, 0.78, 0.2, 1)
  if c.glow.SetGradient and CreateColor then
    pcall(c.glow.SetGradient, c.glow, "HORIZONTAL", CreateColor(1, 0.78, 0.2, 0.12), CreateColor(1, 0.78, 0.2, 0))
  else
    c.glow:SetAlpha(0.06)
  end
  c.coin = c:CreateTexture(nil, "ARTWORK")
  c.coin:SetSize(40, 40)
  c.coin:SetPoint("TOPLEFT", 18, -20)
  c.coin:SetTexture("Interface\\Icons\\INV_Misc_Coin_17")
  c.coin:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  c.scope = ScopeLinks(c)
  c.scope.account:SetPoint("TOPLEFT", c.coin, "TOPRIGHT", 14, 4)
  c.value = ES.UI.Label(c, "", "GameFontHighlightHuge")
  c.value:SetPoint("TOPLEFT", c.scope.account, "BOTTOMLEFT", 0, -4)
  c.change = ES.UI.Label(c, "", "GameFontHighlightSmall")
  c.change:SetPoint("TOPLEFT", c.value, "BOTTOMLEFT", 0, -7)
  c.rows = {}
  for i = 1, HERO_CHARS do
    local r = {}
    r.name = ES.UI.Label(c, "", "GameFontHighlightSmall")
    r.gold = ES.UI.Label(c, "", "GameFontHighlightSmall")
    r.track = c:CreateTexture(nil, "BORDER")
    r.track:SetHeight(3)
    r.track:SetColorTexture(1, 1, 1, 0.05)
    r.fill = c:CreateTexture(nil, "ARTWORK")
    r.fill:SetHeight(3)
    r.fill:SetPoint("TOPLEFT", r.track, "TOPLEFT")
    c.rows[i] = r
  end
  c.more = ES.UI.Label(c, "", "GameFontDisableSmall")
  -- Coloca el desglose a la derecha (en `x`, `w` de ancho)
  function c:Place(x, w)
    self.colX, self.colW = x, w
    for i, r in ipairs(self.rows) do
      local y = -16 - (i - 1) * 21
      r.name:ClearAllPoints() r.name:SetPoint("TOPLEFT", x, y)
      r.gold:ClearAllPoints() r.gold:SetPoint("TOPRIGHT", -18, y)
      r.track:ClearAllPoints() r.track:SetPoint("TOPLEFT", x, y - 14) r.track:SetPoint("TOPRIGHT", -18, y - 14)
    end
    self.more:ClearAllPoints()
    self.more:SetPoint("BOTTOMRIGHT", -18, 6)
  end
  function c:SetLive(live, change, days)
    self.scope:Update()
    self.value:SetText(ES.Money(live.account))
    self.change:SetText(change and (days > 1 and string.format(L["%s en %d días"], Gain(change), days) or Gain(change) .. "  " .. L["Hoy"]) or "")
    local top = live.list[1] and live.list[1].gold or 0
    for i, r in ipairs(self.rows) do
      local x = live.list[i]
      local shown = x ~= nil and live.chars > 1
      r.name:SetShown(shown) r.gold:SetShown(shown) r.track:SetShown(shown) r.fill:SetShown(shown)
      if shown then
        local cc = x.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[x.class]
        r.name:SetText((x.me and "|TInterface\\COMMON\\Indicator-Green:12|t " or "") .. x.name)
        if cc then r.name:SetTextColor(cc.r, cc.g, cc.b) else r.name:SetTextColor(1, 1, 1) end
        r.gold:SetText(ES.Money(x.gold))
        local width = math.max(10, (self.colW or 200) - 18)
        r.fill:SetWidth(math.max(1, width * x.gold / math.max(1, top)))
        if cc then r.fill:SetColorTexture(cc.r, cc.g, cc.b, 0.7) else r.fill:SetColorTexture(1, 0.78, 0.2, 0.7) end
      end
    end
    local rest = live.chars - HERO_CHARS
    self.more:SetText(rest > 0 and (GREY .. string.format(L["y %d más"], rest) .. "|r") or "")
    self.live = live
  end
  return c
end

local GREEN, RED = { 0.3, 0.85, 0.35 }, { 0.95, 0.35, 0.3 }

---------------------------------------------------------------------------
-- Las cifras de los bloques nuevos (sin pintar: también para las pruebas). Todo con `days`: el
-- periodo de arriba cambia todos los bloques
---------------------------------------------------------------------------
-- Tu ritmo, tus mejores días y el tiempo jugado en `days` días:
-- { best = { day, net }, worst = { day, net }, peak = { day, total }, activeDays, positiveDays,
--   change, inc, out, playSecs }
function ES:GoldStats(today, days)
  today = today or ES.GoldBook.Day()
  local from = ES.GoldBook.AddDays(today, -(days - 1))
  local r = ES.GoldBook.Report(from, today)
  if not r then return nil end
  local t = ES.GoldBook.Totals(today, days)
  local s = { activeDays = 0, positiveDays = 0, change = r.change, span = t and t.span or days, inc = t and t.inc or 0, out = t and t.out or 0,
    playSecs = ES.GoldBook.PlaySeconds(from, today) }
  for _, d in ipairs(r.days) do
    if d.inc + d.out > 0 then
      local net = d.inc - d.out
      s.activeDays = s.activeDays + 1
      if net > 0 then s.positiveDays = s.positiveDays + 1 end
      if not s.best or net > s.best.net then s.best = { day = d.day, net = net } end
      if not s.worst or net < s.worst.net then s.worst = { day = d.day, net = net } end
    end
    if d.total > 0 and (not s.peak or d.total > s.peak.total) then s.peak = { day = d.day, total = d.total } end
  end
  return s
end

---------------------------------------------------------------------------
-- Los bloques de la portada: cada uno se crea y se pinta por su cuenta (Bruno 24-12: «programa
-- cada módulo aparte y los ponemos todos… quiero ver cuáles son útiles»). ctx = { dash, days,
-- today, since, live } y, calculados la primera vez que un widget los pide, day, stats, tally y cooldowns.
-- Cuáles se ven y en qué orden: GoldWidgets.lua
---------------------------------------------------------------------------
-- Un bloque de cifras: título, la cifra grande y hasta 3 filas etiqueta / valor
local INFO_ROWS = 3
local function InfoCard(parent, title)
  local c = Card(parent)
  c.title = Title(c, title)
  c.value = ES.UI.Label(c, "", "GameFontHighlightLarge")
  c.value:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -6)
  c.rows = {}
  for i = 1, INFO_ROWS do
    local y = -72 - (i - 1) * 34 -- (repartidas hasta abajo)
    local r = {}
    r.label = ES.UI.Label(c, "", "GameFontDisableSmall")
    r.label:SetPoint("TOPLEFT", 16, y)
    r.value = ES.UI.Label(c, "", "GameFontHighlightSmall")
    r.value:SetPoint("TOPRIGHT", -16, y)
    -- (la etiqueta acaba antes de su valor: «Tu peor día» se montaba sobre la cifra, Bruno 24-12)
    r.label:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
    r.label:SetJustifyH("LEFT")
    r.label:SetWordWrap(false)
    r.line = c:CreateTexture(nil, "BORDER")
    r.line:SetPoint("TOPLEFT", 16, y + 11)
    r.line:SetPoint("TOPRIGHT", -16, y + 11)
    r.line:SetHeight(1)
    r.line:SetColorTexture(1, 1, 1, 0.05)
    c.rows[i] = r
  end
  c.empty = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.empty:SetPoint("TOPLEFT", 16, -70)
  c.empty:SetPoint("RIGHT", -16, 0)
  c.empty:SetJustifyH("LEFT")
  -- rows = { { etiqueta, valor } }; con empty, solo ese texto
  function c:Set(value, rows, empty)
    self.value:SetText(empty and "" or (value or ""))
    for i, r in ipairs(self.rows) do
      local x = not empty and rows and rows[i]
      r.label:SetShown(x and true or false) r.value:SetShown(x and true or false) r.line:SetShown(x and true or false)
      if x then r.label:SetText(x[1]) r.value:SetText(x[2]) end
    end
    self.empty:SetText(empty and (GREY .. empty .. "|r") or "")
    self.shown = rows
  end
  return c
end

-- Con una nota pequeña a la derecha de la cifra grande (c.sub)
local function WithSub(c)
  c.sub = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.sub:SetPoint("LEFT", c.value, "RIGHT", 8, 0)
  c.sub:SetPoint("RIGHT", -16, 0)
  c.sub:SetJustifyH("LEFT")
  c.sub:SetWordWrap(false)
  return c
end

-- Lo que más oro te ha dado: tres filas que abren los movimientos de cada objeto
local function TopCard(parent, page, title)
  local c = Card(parent)
  c.title = Title(c, title)
  -- (Bruno 24-12: «¿esto es hoy? ¿para qué sirve?»): el periodo arriba a la derecha y, en cada fila,
  -- de dónde sale la cifra
  c.period = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.period:SetPoint("TOPRIGHT", -30, -15) -- (sitio para la flecha del detalle)
  c.rows = {}
  for i = 1, 3 do
    local r = CreateFrame("Button", nil, c)
    r:SetHeight(32)
    r:SetPoint("TOPLEFT", 8, -40 - (i - 1) * 40)
    r:SetPoint("TOPRIGHT", -8, -40 - (i - 1) * 40)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0.3, 0.08)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(28, 28)
    r.icon:SetPoint("LEFT", 8, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.name = ES.UI.Label(r, "", "GameFontHighlightSmall")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
    r.name:SetPoint("RIGHT", -72, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = ES.UI.Label(r, "", "GameFontDisableSmall")
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
    r.sub:SetPoint("RIGHT", -72, 0)
    r.sub:SetJustifyH("LEFT")
    r.sub:SetWordWrap(false)
    r.value = ES.UI.Label(r, "", "GameFontHighlightSmall")
    r.value:SetPoint("RIGHT", -8, 0)
    r:SetScript("OnClick", function(self) if self.itemID and not page.goldEdit then GameTooltip:Hide() ES.GoldGo("item", { item = self.itemID }) end end)
    r:SetScript("OnEnter", function(self)
      if not self.itemID then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(self.itemID)
      GameTooltip:AddLine(" ")
      if self.info then GameTooltip:AddLine(self.info, 0.8, 0.8, 0.8) end
      GameTooltip:AddLine(L["Clic: ver sus movimientos"], 0.5, 0.8, 1)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c.rows[i] = r
  end
  c.empty = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.empty:SetPoint("TOPLEFT", 16, -42)
  c.empty:SetPoint("RIGHT", -16, 0)
  c.empty:SetJustifyH("LEFT")
  -- top = { { itemID, value, info, nm } }; empty: el texto sin ninguno
  function c:SetItems(top, empty)
    for i, r in ipairs(self.rows) do
      local b = top[i]
      r.itemID = b and b.itemID or nil
      r:SetShown(b ~= nil)
      if b then
        local name, _, texture = ES:GetItemData(b.itemID)
        r.icon:SetTexture(texture or ICON)
        r.name:SetText((ES.UI.ItemLabel(b.itemID, name or b.nm or ("#" .. b.itemID))))
        r.value:SetText(Gain(b.value))
        r.info = b.info
        r.sub:SetText(b.sub or "")
        -- (sin nada debajo, el nombre va a la altura del icono: captura de Bruno, 28-12)
        r.name:ClearAllPoints()
        if b.sub and b.sub ~= "" then r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1) else r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0) end
        r.name:SetPoint("RIGHT", -72, 0)
      end
    end
    self.empty:SetText(#top == 0 and (GREY .. empty .. "|r") or "")
    self.items = top
  end
  return c
end

-- Lo que falta para un enfriamiento: «25 min», «3 h 20 min» o «2 d 5 h» (nunca «0 min»)
local function TimeLeft(secs)
  local m = math.max(1, math.ceil(secs / 60))
  if m < 60 then return string.format(L["%d min"], m) end
  if m < 1440 then return string.format(L["%d h %d min"], math.floor(m / 60), m % 60) end
  local h = math.floor(m / 60)
  return string.format(L["%d d %d h"], math.floor(h / 24), h % 24)
end
ES.GoldTimeLeft = TimeLeft -- (pruebas)

-- Enfriamientos (Bruno 26-12): el icono, el nombre y una bolita: verde, listo; roja, con lo que falta
local CD_ROWS, CD_EVERY = 5, 10 -- (el tiempo se repinta cada CD_EVERY segundos)
local DOT = "Interface\\COMMON\\Indicator-"
-- El icono y el nombre de un enfriamiento (el de otro personaje, con el suyo delante, del color de su clase)
local function CooldownLook(x)
  local _, _, texture = ES:GetItemData(x.recipe.out and x.recipe.out[1] or 0)
  local cc = x.who and x.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[x.class]
  local who = x.who and (cc and string.format("|cff%02x%02x%02x%s|r", cc.r * 255, cc.g * 255, cc.b * 255, x.who) or (GREY .. x.who .. "|r"))
  return texture or 134400, (who and (who .. "  ") or "") .. (x.recipe.name or "")
end
local function CooldownCard(parent, title)
  local c = Card(parent)
  c.title = Title(c, title)
  c.more = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.more:SetPoint("TOPRIGHT", -30, -15)
  c.rows = {}
  for i = 1, CD_ROWS do
    local r = CreateFrame("Button", nil, c)
    r:SetHeight(24)
    r:SetPoint("TOPLEFT", 8, -38 - (i - 1) * 25)
    r:SetPoint("TOPRIGHT", -8, -38 - (i - 1) * 25)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 0.82, 0.3, 0.08)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(20, 20)
    r.icon:SetPoint("LEFT", 8, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.dot = r:CreateTexture(nil, "ARTWORK")
    r.dot:SetSize(16, 16)
    r.dot:SetPoint("RIGHT", -6, 0)
    r.state = ES.UI.Label(r, "", "GameFontHighlightSmall")
    r.state:SetPoint("RIGHT", r.dot, "LEFT", -3, 0)
    r.name = ES.UI.Label(r, "", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
    r.name:SetPoint("RIGHT", r.state, "LEFT", -8, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
      -- (la de otro personaje no se puede abrir desde aquí: como pulsar la tarjeta)
      if self.cd and not self.cd.who then ES:OpenRecipe(self.cd.id) elseif c.onClick then c.onClick() end
    end)
    r:SetScript("OnEnter", function(self)
      local x = self.cd
      if not x then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      for _, id in ipairs(x.ids) do GameTooltip:AddLine(self.nameOf(id) or "", 1, 0.82, 0) end -- (las que lo comparten)
      if x.who then GameTooltip:AddLine(x.who, 0.8, 0.8, 0.8) end
      if x.left == nil then
        GameTooltip:AddLine(L["Abre la profesión para saber si está listo"], 0.8, 0.8, 0.8, true)
      elseif x.left > 0 then
        local at = ES.LocalTimeLabel(time() + x.left, time())
        if at then GameTooltip:AddLine(string.format(L["Listo %s (en %d h)"], at, math.ceil(x.left / 3600)), 0.8, 0.8, 0.8, true) end
      end
      if not x.who then GameTooltip:AddLine(L["Clic: abrir la receta en tu profesión."], 0.5, 0.8, 1) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.nameOf = function(id)
      for _, p in ipairs(ES.PROFESSIONS or {}) do
        local x = ES.Data[p.key] and ES.Data[p.key].recipes and ES.Data[p.key].recipes[id]
        if x then return x.name end
      end
    end
    c.rows[i] = r
  end
  c.empty = ES.UI.Label(c, "", "GameFontDisableSmall")
  c.empty:SetPoint("TOPLEFT", 16, -42)
  c.empty:SetPoint("RIGHT", -16, 0)
  c.empty:SetJustifyH("LEFT")
  function c:SetCooldowns(list)
    for i, r in ipairs(self.rows) do
      local x = list[i]
      r.cd = x
      r:SetShown(x ~= nil)
      if x then
        local icon, name = CooldownLook(x)
        r.icon:SetTexture(icon)
        r.name:SetText(name)
        r.color = x.left == nil and "Gray" or x.left > 0 and "Red" or "Green"
        r.dot:SetTexture(DOT .. r.color)
        r.state:SetText(x.left == nil and (GREY .. "?|r") or x.left > 0 and TimeLeft(x.left) or L["Listo"])
      end
    end
    local rest = #list - CD_ROWS
    self.more:SetText(rest > 0 and string.format(L["y %d más"], rest) or "")
    self.empty:SetText(#list == 0 and (GREY .. ((list.hidden or 0) > 0 and L["Los has ocultado todos. Con Editar y la rueda vuelven."]
      or L["Aquí verás cuándo están listas tus transmutaciones y tu Mooncloth. Abre Alquimia o Sastrería una vez con cada personaje."]) .. "|r") or "")
    self.list = list
  end
  local wait = 0
  c:SetScript("OnUpdate", function(self, elapsed)
    wait = wait + (tonumber(elapsed) or 0)
    if wait < CD_EVERY then return end
    wait = 0
    self:SetCooldowns(ES.GoldCooldowns())
  end)
  return c
end
-- Los que se ven en la tarjeta: todos menos los ocultos en sus ajustes (ES.db.goldCooldownsHidden[key] =
-- true; uno nuevo sale solo). all: también los ocultos. .hidden: cuántos faltan
local function HiddenCooldowns()
  local h = ES.db and ES.db.goldCooldownsHidden
  return type(h) == "table" and h or {}
end
function ES.GoldCooldowns(all)
  local list = ES.Earn and ES.Earn.CooldownBoard and ES.Earn.CooldownBoard(ES.GoldBook.Scope() == "account") or {}
  if all then return list end
  local hidden, out = HiddenCooldowns(), { hidden = 0 }
  for _, x in ipairs(list) do
    if hidden[x.key] then out.hidden = out.hidden + 1 else out[#out + 1] = x end
  end
  return out
end
-- Sus ajustes: una fila por enfriamiento. El icono y el nombre, como en la tarjeta
local CD_SETTINGS = {
  text = "Elige cuáles salen en la tarjeta. Los que aprendas salen solos.",
  list = function()
    local hidden, out = HiddenCooldowns(), {}
    for _, x in ipairs(ES.GoldCooldowns(true)) do
      local icon, name = CooldownLook(x)
      out[#out + 1] = { key = x.key, icon = icon, name = name, hidden = hidden[x.key] == true }
    end
    table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.key < b.key end)
    return out
  end,
  set = function(key, hide)
    local hidden = HiddenCooldowns()
    hidden[key] = hide and true or nil
    ES.db.goldCooldownsHidden = next(hidden) and hidden or nil
  end,
  reset = function() ES.db.goldCooldownsHidden = nil end,
  isDefault = function() return next(HiddenCooldowns()) == nil end,
}

-- Qué ganas con la app y el botón que da su enlace. La X la oculta, como en Editar
local function AppCard(parent, page, title)
  local c = Card(parent)
  c.title = Title(c, title)
  c.text = ES.UI.Label(c, L["Mira tu oro también fuera del juego y usa los precios de la subasta que suben otros jugadores, sin escanear tú. Es gratis."], "GameFontHighlightSmall")
  c.text:SetPoint("TOPLEFT", 16, -40)
  c.text:SetPoint("RIGHT", -16, 0)
  c.text:SetJustifyH("LEFT")
  c.button = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
  c.button:SetPoint("BOTTOMLEFT", 16, 16)
  c.button:SetText(L["Cómo conseguir la app"])
  c.button:SetSize(math.max(150, (tonumber(c.button:GetTextWidth()) or 0) + 30), 24)
  c.button:SetScript("OnClick", function() ES:ShowReportDialog("app") end)
  c.close = CreateFrame("Button", nil, c, "UIPanelCloseButton")
  c.close:SetSize(24, 24)
  c.close:SetPoint("TOPRIGHT", -6, -6)
  c.close:SetScript("OnClick", function()
    if page.goldEdit then return end
    ES.GoldWidgets.Hide("app")
    ES:RenderGold()
  end)
  return c
end

ES.GOLD_HOUR_MIN = 5 * 3600 -- horas jugadas para enseñar el oro por hora

-- Lo que usan los detalles de las tarjetas (GoldDetails.lua, que se carga después)
ES.GoldKit = { TopCard = TopCard, Gain = Gain, Side = Side, Coins = Coins, DayLabel = DayLabel, Clock = Clock, DayOf = DayOf, PeriodMoves = PeriodMoves,
  CooldownLook = CooldownLook, TimeLeft = TimeLeft, GREY = GREY, ICON = ICON, CATS = CATS, CAT_ICONS = CAT_ICONS }

-- Los widgets (openspec gold-widgets). name y desc: claves de sus textos. visible(ctx): si tiene datos
-- que enseñar (por defecto, siempre). create(d, page, título) lo crea la primera vez que se ve. settings: lo
-- que se puede elegir de él (la rueda, al editar): { text, list() = { { key, icon, name, hidden } }, set(key,
-- ocultar), reset(), isDefault() }; solo si hay algo que de verdad sirva elegir. available(): si existe (por
-- defecto, sí): sin ello no sale ni al editar. detail(page): lo que abre pulsarla (GoldDetails.lua), y
-- opens(ctx): si ahora tiene algo que abrir (por defecto, sí)
local function Go(view, day) return function() ES.GoldGo(view, day and { day = ES.GoldBook.Day() }) end end
ES.GOLD_BLOCKS = {
  -- Hoy (Bruno 25-12): siempre de hoy, da igual el periodo de arriba
  { key = "today", name = "Hoy", desc = "Lo que has ganado y gastado hoy, y de dónde ha venido más.",
    detail = Go("day", true), opens = function(ctx) return ctx.day and ctx.day.inc + ctx.day.out > 0 end,
    create = function(d, _, name)
      local c = InfoCard(d, name)
      -- (la racha de lotes, arriba a la derecha; clic: a Ganar dinero)
      c.streak = ES.UI.StreakBar(c, true)
      c.streak:SetPoint("TOPRIGHT", -32, -13)
      c.streak:Place(170)
      c.streak:SetScript("OnClick", function() GameTooltip:Hide() ES:ShowMainFrame("money") end)
      return c
    end,
    render = function(c, ctx)
      local t = ctx.day
      c.streak:Render()
      c.streak:SetShown(c.streak.streak.total > 0 or #ES.Earn.MyProfessions() > 0)
      if not t or t.inc + t.out == 0 then return c:Set(nil, nil, L["Nada todavía hoy. Lo que ganes y gastes sale aquí solo."]) end
      local best = Ranked(t.incBy)[1]
      c:Set(Gain(t.inc - t.out), {
        { L["Ganado"], Gain(t.inc) },
        { L["Gastado"], Gain(-t.out) },
        best and { string.format(L["Sobre todo: %s"], CATS[best.cat] or best.cat), Gain(best.v) } or nil,
      })
    end },
  { key = "earned", name = "Ganado", desc = "En qué lo ganas, de más a menos.", detail = Go("earned"),
    create = function(d, _, name) return BarsCard(d, name) end,
    visible = function(ctx) return ctx.dash.period.inc > 0 end, -- (sin datos no sale: nada de tarjetas vacías)
    render = function(c, ctx) c:SetBars(ctx.dash.period.inc, ctx.dash.earned, 1, GREEN) end },
  { key = "spent", name = "Gastado", desc = "En qué lo gastas, de más a menos.", detail = Go("spent"),
    create = function(d, _, name) return BarsCard(d, name) end,
    visible = function(ctx) return ctx.dash.period.out > 0 end,
    render = function(c, ctx) c:SetBars(ctx.dash.period.out, ctx.dash.spent, -1, RED) end },
  { key = "top", name = "Lo que más oro te ha dado", desc = "Los tres objetos que más oro te han dejado.", detail = Go("top"),
    visible = function(ctx) return #ctx.top > 0 end,
    create = function(d, page, name) return TopCard(d, page, name) end,
    render = function(c, ctx)
      local top = {}
      c.period:SetText(ctx.days == 365 and L["1 año"] or L[ctx.days .. " días"]) -- (las claves de 7/30/90 días)
      for i, b in ipairs(ctx.top) do
        local info = string.format(L["Vendidas %d · compradas %d"], b.sold, b.bought)
        top[i] = { itemID = b.itemID, nm = b.nm, cat = b.cat, value = b.net, info = info,
          sub = (CATS[b.cat] or "") .. " · " .. string.format(L["%d uds."], b.sold) }
      end
      c:SetItems(top, L["Aún ningún objeto te ha dejado oro en estos días: sale de lo que vendes y compras."])
    end },
  -- Tus ventas (openspec gold-sales-card): solo existe si la app la enciende. gilded: con el reborde dorado y la
  -- estrella; auto: sale sola la primera vez, aunque ya tengas tu orden
  { key = "sales", name = "Tus ventas", desc = "Cuánto tarda en venderse lo que pones, qué te deja y qué vuelve.",
    gilded = true, auto = 5, available = function() return ES.AppCard("sales") end, detail = Go("sales"),
    create = function(d, _, name)
      local c = InfoCard(d, name)
      return WithSub(c)
    end,
    render = function(c, ctx)
      local s = ES.SalesCard.Stats(ctx.today, ctx.days)
      c.stats = s
      if not s then -- (un historial muy grande tarda un momento)
        c.sub:SetText("")
        c.empty:SetPoint("TOPLEFT", 16, -42)
        return c:Set(nil, nil, L["Calculando…"])
      end
      if #s.items == 0 and s.week == 0 and (s.before or 0) == 0 then
        c.sub:SetText("")
        c.empty:SetPoint("TOPLEFT", 16, -42)
        return c:Set(nil, nil, L["Aquí verás cuánto tarda en venderse cada cosa, qué te deja y qué vuelve sin venderse. Pon algo en la subasta y recoge el correo: se apunta solo."])
      end
      c.sub:SetText(s.before and string.format(L["en 7 días, antes %s"], ES.Money(s.before)) or L["en 7 días"])
      local best, name = s.best, nil
      if best then name = ES.UI.ItemLabel(best.itemID, (ES:GetItemData(best.itemID)) or ("#" .. best.itemID)) end
      c:Set(Gain(s.week), {
        { L["Tarda en venderse"], ES.SalesCard.Wait(s.wait) or "—" },
        { L["Volvió sin venderse"], string.format(L["%d de %d"], s.lost, s.sales + s.lost) },
        best and { L["Más beneficio"] .. "  " .. name, Gain(best.profit) } or { L["Más beneficio"], "—" },
      })
    end },
  -- Con Ganar dinero: lo ganado de verdad con tus lotes, lo previsto y lo que queda por vender. Clic: receta a receta
  { key = "earn", name = "Con Ganar dinero", desc = "Lo que te ha dado lo fabricado con un lote de Ganar dinero.",
    -- (openspec earn-member-card) Solo si la app la enciende. Sin nada aún también sale, con el botón para el primer lote
    gilded = true, auto = 6, available = function() return ES.AppCard("earn") end,
    detail = function() GameTooltip:Hide() if ES.Earn.TallySummary() then ES.GoldGo("earn") else ES:ShowMainFrame("money") end end,
    create = function(d, _, name)
      local c = WithSub(InfoCard(d, name))
      c.start = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
      c.start:SetPoint("BOTTOMLEFT", 16, 16)
      c.start:SetScript("OnClick", function() ES:ShowMainFrame("money") end)
      c.start:Hide()
      c:SetScript("OnEnter", function(self)
        if not self.tally then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        ES.UI.EarnResultTip(self.tally)
        -- (qué recetas ajustan tus ventas: + sube, - baja o sale del lote)
        local tuned = ES.Earn.SalesTuned()
        if tuned and tuned.recipes > 0 then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine((ES.Earn.TunedText()), 1, 0.82, 0.25)
          for i = 1, math.min(8, #tuned.list) do
            local x = tuned.list[i]
            GameTooltip:AddLine((x.up and "+ " or "- ") .. ES.UI.ItemLabel(x.id, "#" .. x.id), x.up and 0.6 or 1, x.up and 1 or 0.6, x.up and 0.6 or 0.2)
          end
        end
        GameTooltip:Show()
      end)
      c:SetScript("OnLeave", function() GameTooltip:Hide() end)
      return c
    end,
    render = function(c, ctx)
      local t = ctx.tally or nil
      c.tally = t
      c.start:SetShown(t == nil)
      -- A cuántas ventas tuyas se ajusta Ganar dinero, o qué falta para que lo haga
      local tuned, on = ES.Earn.TunedText()
      c.sub:SetText(t and on and ("|cffffd13f" .. tuned .. "|r") or "")
      if not t then
        local tally = ES.Earn.Tally()
        c.start:SetText(ES.Earn.ActiveBatch() and L["Seguir con el lote"]
          or tally and next(tally.lots) and L["Ganar dinero"] or L["Haz tu primer lote"])
        c.start:SetSize(math.max(150, (tonumber(c.start:GetTextWidth()) or 0) + 30), 24)
        c:Set(nil, nil, L["Ganar dinero te dice qué fabricar y vender. Aquí verás cuánto te deja de verdad."]
          .. (tuned and ("|r\n\n" .. (on and "|cffffd13f" or GREY) .. tuned) or ""))
        c.empty:SetPoint("TOPLEFT", 16, -40)
        return
      end
      local units, planned = math.floor(t.units + 1e-6), math.floor(t.units - t.noPlan + 1e-6)
      if units < 1 then
        return c:Set(GREY .. L["Aún sin vender"] .. "|r", {
          { L["Por vender"], tostring(math.floor(t.left + 1e-6)) },
          { L["Previsto"], t.leftPlan ~= 0 and Gain(t.leftPlan) or "—" },
        })
      end
      c:Set(Gain(t.total), {
        { L["Este mes"], Gain(t.month) },
        -- (con ventas de lotes de antes de apuntarlo, de cuántas es: no se compara lo que no se sabe)
        { planned < units and planned > 0 and string.format(L["Previsto (%d de %d vendidas)"], planned, units) or L["Previsto"],
          planned > 0 and Gain(t.plan) or "—" },
        { L["Por vender"], t.left >= 1 and string.format("%d" .. ES.SEP .. "%s", math.floor(t.left + 1e-6), Gain(t.leftPlan)) or "0" },
      })
    end },
  { key = "cooldowns", name = "Enfriamientos", desc = "Qué enfriamientos tienes listos y cuánto falta para los demás.",
    -- (sin ninguno también sale, y dice qué abrir; ocultos todos a mano, no)
    visible = function(ctx) return #ctx.cooldowns > 0 or (ctx.cooldowns.hidden or 0) == 0 end,
    gilded = true, auto = 4, available = function() return ES.AppCard("cooldowns") end, -- (gold-craft-today)
    settings = CD_SETTINGS, detail = Go("cooldowns"),
    create = function(d, _, name) return CooldownCard(d, name) end,
    render = function(c, ctx) c:SetCooldowns(ctx.cooldowns) end },
  -- Tu ritmo: el oro al día, el mejor día, por hora y el oro que tendrás en 30 días: el de ahora más 30 días así (openspec gold-fewer-cards, Bruno
  -- 29-12: junta Oro por hora jugada y Tus récords, que salían de los mismos días). Con poco rato jugado la cifra
  -- por hora engaña («+304g por hora» con 1,1 h): sale con GOLD_HOUR_MIN segundos
  { key = "pace", name = "Tu ritmo", desc = "Tu oro al día y por hora, y tu mejor día.", detail = Go("pace"),
    visible = function(ctx) return ctx.stats and ctx.stats.activeDays > 0 and ctx.stats.span > 1 end, -- (con un día no hay ritmo)
    create = function(d, _, name) return InfoCard(d, name) end,
    render = function(c, ctx)
      local s = ctx.stats
      if not s or s.activeDays == 0 then return c:Set(nil, nil, L["Nada en estos días."]) end
      local perDay = s.change / s.span -- (los días que hay: con dos semanas de historial, un año daba casi cero)
      c:Set(string.format(L["%s al día"], Gain(perDay)), {
        { L["Tu mejor día"] .. GREY .. "  " .. DayLabel(s.best.day, ctx.today) .. "|r", Gain(s.best.net) },
        s.playSecs >= ES.GOLD_HOUR_MIN and { L["Neto por hora"], Gain(s.change * 3600 / s.playSecs) }
          or { L["Días en positivo"], string.format(L["%d de %d"], s.positiveDays, s.activeDays) },
        { L["Tendrás en 30 días"], ES.Money(math.max(0, ctx.live.account + perDay * 30)) },
      })
    end },
  -- La app de Windows (Bruno 27-12), solo para quien no la tiene ni ha quitado su aviso: con la app no existe
  { key = "app", name = "App de Crafter's Journal", desc = "Para qué sirve la app de Windows y dónde descargarla.",
    available = function() return ES:AppPromoOn() end,
    detail = function() ES:ShowReportDialog("app") end, noArrow = true, -- (ahí va su X)
    create = function(d, page, name) return AppCard(d, page, name) end,
    render = function() end },
}

local function CreateDashboard(page)
  local d = CreateFrame("Frame", nil, page.content)
  d:SetPoint("TOPLEFT", 0, 0)
  d.hero = HeroCard(d)
  -- La gráfica, a todo el ancho
  d.chartCard = Card(d)
  d.chart = ES.UI.LineChart(d.chartCard)
  d.chart:SetPoint("TOPLEFT", 8, -10)
  d.chart:SetPoint("BOTTOMRIGHT", -8, 8)
  page.dash = d
  ES.GoldWidgets.Create(page)
end

-- Coloca el panel de la portada en `width`; devuelve lo que ocupa. Al editar los widgets, igual (gold-edit-in-place)
local function LayoutDashboard(page, width, ctx)
  local d = page.dash
  d.width = width
  d.hero:ClearAllPoints()
  d.hero:SetPoint("TOPLEFT", 0, 0)
  d.hero:SetSize(width, HERO_H)
  d.hero:Place(math.floor(width * 0.58), math.floor(width * 0.42))
  local y = HERO_H + GAP
  d.chartCard:ClearAllPoints()
  d.chartCard:SetPoint("TOPLEFT", 0, -y)
  d.chartCard:SetSize(width, CHART_H)
  y = ES.GoldWidgets.Layout(page, width, y + CHART_H + GAP, ctx)
  d:SetSize(width, y)
  return y + GAP
end

local function RenderDashboard(page, ctx)
  local d = page.dash
  d.hero:SetLive(ctx.live, ctx.dash.period and ctx.dash.period.change, ctx.dash.period and ctx.dash.period.span or ctx.days)
  local pts = ES:GoldChartPoints(ctx.today, ctx.days)
  d.chart.gap = pts.gap
  d.chart:SetDays(pts)
  d.chart:SetMessage(#pts == 0 and L["La gráfica sale con dos días de oro apuntados."] or "")
  ES.GoldWidgets.Render(page, ctx)
end

-- Lo que solo usan algunos widgets: se calcula la primera vez que uno lo pide, y si ninguno lo pide, nada
local LAZY = {
  cooldowns = function() return ES.GoldCooldowns() end,
  day = function(ctx) return ES.GoldBook.Totals(ctx.today, 1) end,
  top = function(ctx) return ES:GoldTopItems(ctx.today, ctx.days, 3) end,
  stats = function(ctx) return ES:GoldStats(ctx.today, ctx.days) end,
  tally = function() return ES.Earn and ES.Earn.TallySummary and ES.Earn.TallySummary() end,
}
local CTX = { __index = function(ctx, key)
  if not LAZY[key] then return nil end
  local v = LAZY[key](ctx) or false
  rawset(ctx, key, v)
  return v
end }

---------------------------------------------------------------------------
-- Ganado, Gastado y Extracto: las pestañas de arriba de la lista y la columna de orígenes
---------------------------------------------------------------------------
local ORIGIN_W, ORIGIN_TOP, BAR_H = 232, 58, 26
local TAB_VIEWS = { earned = true, spent = true, statement = true } -- (las que van con las pestañas)

---------------------------------------------------------------------------
-- Ir y volver (openspec gold-details, Bruno 27-12): Volver, arriba a la izquierda, da un paso atrás y deja la
-- vista como estaba: su origen, su objeto y la lista a la misma altura. El periodo no: manda en toda la pantalla
---------------------------------------------------------------------------
-- Abre una vista de Mi oro: to = { cat, item, day }. from = una pestaña del addon: Volver lleva a ella
function ES.GoldGo(view, to, from)
  local page = ES.goldPage
  if not page then return end
  if from then
    page.goldStack = { { from = from } }
  else
    local sc = page.listScroll
    page.goldStack = page.goldView ~= "summary" and page.goldStack or {}
    table.insert(page.goldStack, { view = page.goldView, cat = page.goldCat, item = page.goldItem, day = page.goldDay,
      scroll = tonumber(sc:GetVerticalScroll()) or 0 })
  end
  page.goldView, page.goldCat, page.goldItem, page.goldDay = view, to and to.cat, to and to.item, to and to.day
  ES:RenderGold()
end

function ES.GoldBack()
  local page = ES.goldPage
  if not page then return end
  local was = table.remove(page.goldStack or {}) or { view = "summary" }
  page.goldView, page.goldCat, page.goldItem, page.goldDay = was.view or "summary", was.cat, was.item, was.day
  if was.from then return ES:ShowMainFrame(was.from) end
  ES:RenderGold()
  if was.scroll and was.scroll > 0 then
    local sc = page.listScroll
    if sc.UpdateScrollChildRect then sc:UpdateScrollChildRect() end
    local range = math.max(0, (tonumber(page.content:GetHeight()) or 0) - (tonumber(sc:GetHeight()) or 0))
    sc:SetVerticalScroll(math.min(was.scroll, range))
  end
end

local function OriginButton(parent, page)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  ES.UI.RowStyle(b)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(24, 24)
  b.icon:SetPoint("TOPLEFT", 10, -8)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.name = ES.UI.Label(b, "", "GameFontHighlight")
  b.name:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", -96, 0)
  b.name:SetJustifyH("LEFT")
  b.name:SetWordWrap(false)
  b.pct = ES.UI.Label(b, "", "GameFontDisableSmall")
  b.pct:SetPoint("RIGHT", b, "TOPRIGHT", -10, -20)
  b.amount = ES.UI.Label(b, "", "GameFontHighlightSmall")
  b.amount:SetPoint("RIGHT", b.pct, "LEFT", -8, 0)
  b.track = b:CreateTexture(nil, "BORDER")
  b.track:SetPoint("BOTTOMLEFT", 10, 7)
  b.track:SetPoint("BOTTOMRIGHT", -10, 7)
  b.track:SetHeight(4)
  b.track:SetColorTexture(1, 1, 1, 0.06)
  b.fill = b:CreateTexture(nil, "ARTWORK")
  b.fill:SetPoint("TOPLEFT", b.track, "TOPLEFT")
  b.fill:SetHeight(4)
  b:SetScript("OnClick", function(self)
    if self.cat then page.goldCat, page.goldItem = self.cat, nil ES:RenderGold() end
  end)
  b:SetScript("OnEnter", function(self)
    if self.cat ~= "other" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Qué es «Otros»"], 1, 0.82, 0)
    GameTooltip:AddLine(L["Dinero que entró o salió sin ninguna ventana abierta (vendedor, subasta, correo, botín, misión…) que diga de dónde viene. Hasta el 24-12, el dinero de los bichos recogido con el botín automático rápido caía aquí; ya se apunta como Botín."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

local function CreateDetail(page)
  local list = page.listScroll:GetParent()
  page.listPanel = list
  page.tabs = ES.UI.Segmented(page.bar, {
    { value = "earned", text = "Ganado" }, { value = "spent", text = "Gastado" }, { value = "statement", text = "Movimientos de oro", width = 130 },
  }, function(v) page.goldView, page.goldCat, page.goldItem = v, nil, nil ES:RenderGold() end, 88, 22)
  page.back = CreateFrame("Button", nil, page.bar, "UIPanelButtonTemplate")
  page.back:SetSize(90, 22) -- (como el de Farmeo)
  page.back:SetPoint("LEFT", 0, 0)
  page.back:SetText(L["Volver"])
  page.back:SetScript("OnClick", ES.GoldBack)
  page.back:Hide()
  page.tabs:SetPoint("LEFT", page.back, "RIGHT", 10, 0)
  page.tabs:Hide()
  page.viewTitle = ES.UI.Label(page.bar, "", "GameFontNormalLarge")
  page.viewTitle:SetPoint("LEFT", page.back, "RIGHT", 12, 0)
  page.viewTitle:SetPoint("RIGHT", page.range, "LEFT", -10, 0)
  page.viewTitle:SetJustifyH("LEFT")
  page.viewTitle:SetWordWrap(false)
  -- (lo que falta para un enfriamiento cambia solo)
  page.liveTick = CreateFrame("Frame", nil, page)
  page.liveTick:Hide()
  local wait = 0
  page.liveTick:SetScript("OnUpdate", function(_, elapsed)
    wait = wait + (tonumber(elapsed) or 0)
    if wait < CD_EVERY then return end
    wait = 0
    ES:RenderGold()
  end)
  local o = CreateFrame("Frame", nil, list)
  o:SetPoint("TOPLEFT", 8, -8)
  o:SetPoint("BOTTOMLEFT", 8, 8)
  o:SetWidth(ORIGIN_W)
  o.label = ES.UI.Label(o, L["Total"], "GameFontDisableSmall")
  o.label:SetPoint("TOPLEFT", 6, -2)
  o.total = ES.UI.Label(o, "", "GameFontHighlightHuge")
  o.total:SetPoint("TOPLEFT", o.label, "BOTTOMLEFT", 0, -4)
  o.buttons = {}
  o:Hide()
  page.origins = o
end

-- Coloca la lista y la fila de arriba de cada vista; en Ganado y Gastado, la lista a la derecha de los orígenes
local function LayoutDetail(page)
  local view = page.goldView
  local detail = view ~= "summary"
  local tabs, def = TAB_VIEWS[view] == true, ES.GoldDetails[view]
  local withOrigins = view == "earned" or view == "spent"
  page.back:SetShown(detail)
  page.tabs:SetShown(tabs)
  if tabs then page.tabs:SetValue(view) end
  page.viewTitle:SetShown(def ~= nil)
  if def then page.viewTitle:SetText(type(def.title) == "function" and def.title(page) or L[def.title]) end
  page.liveTick:SetShown(def and def.live or false)
  page.origins:SetShown(withOrigins)
  local sc = page.listScroll
  local left = withOrigins and (8 + ORIGIN_W + 12) or 8
  sc:ClearAllPoints()
  sc:SetPoint("TOPLEFT", left, -8)
  sc:SetPoint("BOTTOMRIGHT", -8, 8)
  if detail then
    local lw = tonumber(page.listPanel:GetWidth()) or 0
    if lw < 200 then lw = ES.UI.LIST_WIDTH + 16 end
    page.width = math.floor(lw - left - 8 - 8)
  else
    page.width = nil
  end
end

local RenderOrigins
function RenderOrigins(page, origins)
  local o = page.origins
  local earned = origins.earned
  -- (se reparten el alto: al estirar la ventana, otra vez)
  if not o.shownOrigins then
    o:SetScript("OnSizeChanged", function() if o:IsVisible() then RenderOrigins(page, o.shownOrigins) end end)
  end
  o.shownOrigins = origins
  o.total:SetText(Gain(earned and origins.total or -origins.total))
  local list = origins.list
  local avail = (tonumber(o:GetHeight()) or 420) - ORIGIN_TOP
  if avail < 100 then avail = 420 end
  local h = math.max(34, math.min(52, math.floor(avail / math.max(1, #list)) - 4))
  local color = earned and GREEN or RED
  for i = 1, math.max(#list, #o.buttons) do
    local b = o.buttons[i]
    local x = list[i]
    if not b and x then b = OriginButton(o, page) o.buttons[i] = b end
    if b then
      b:SetShown(x ~= nil)
      b.cat = x and x.cat or nil
      if x then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -(ORIGIN_TOP + (i - 1) * (h + 4)))
        b:SetSize(ORIGIN_W, h)
        b.icon:SetTexture(CAT_ICONS[x.cat] or ICON)
        b.name:SetText(CATS[x.cat] or x.cat)
        b.amount:SetText(RoundGold(x.v))
        b.pct:SetText(string.format("%d %%", math.floor(x.pct * 100 + 0.5)))
        b.fill:SetColorTexture(color[1], color[2], color[3], 0.85)
        b.fill:SetWidth(math.max(2, (ORIGIN_W - 20) * x.pct))
        local on = x.cat == origins.cat
        b.selected = on
        if on then
          b:SetBackdropColor(0.22, 0.16, 0.07, 0.96)
          b:SetBackdropBorderColor(1, 0.82, 0.25, 1)
        else
          ES.UI.RowStyle(b)
        end
      end
    end
  end
end

function ES:CreateGoldPage(page)
  ES.UI.ListPage(page, L["Mi oro"], ICON, {})
  page.status:Hide()
  -- Sin cabecera (Bruno 24-12: «queremos tener más espacio, que sea un dashboard limpio»): una fila
  -- arriba con las pestañas de detalle a la izquierda y la cuenta, el periodo y el botón a la derecha;
  -- la lista ocupa el resto
  local head = page.action:GetParent()
  head:Hide()
  local pad = ES.UI.PAD or 14
  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT", pad, -pad + 2)
  bar:SetPoint("TOPRIGHT", -pad, -pad + 2)
  bar:SetHeight(BAR_H)
  page.bar = bar
  -- (el botón de la cabecera se queda con ella; este es el de la fila)
  page.action = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  page.action:SetPoint("RIGHT", 0, 0)
  page.action:SetSize(140, 22) -- (cabe «Movimientos de oro»)
  local list = page.listScroll:GetParent()
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  list:SetPoint("BOTTOMRIGHT", -pad, pad)
  -- Un solo periodo para toda la pantalla (Bruno 24-12: los selectores tapaban los títulos)
  page.goldRange = page.goldRange or 7
  page.range = ES.UI.Segmented(bar, {
    { value = 7, text = "7 días" }, { value = 30, text = "30 días" }, { value = 90, text = "90 días" }, { value = 365, text = "1 año" },
  }, function(v) page.goldRange = v ES:RenderGold() end, 52, 22)
  page.range:SetPoint("RIGHT", page.action, "LEFT", -8, 0)
  -- El extracto, detrás de un botón (Bruno 24-12: «no a primera vista, pero pulsando algún botón»)
  page.goldView = page.goldView or "summary"
  page.action:SetScript("OnClick", function()
    ES.GoldGo("statement")
  end)
  page.action:Show()
  CreateDashboard(page)
  CreateDetail(page)
  page.Render = function() ES:RenderGold() end
  page:HookScript("OnHide", function()
    ES.GoldForgetOld()
    -- (el camino de vuelta a otra pestaña vale mientras no te vas)
    if page.goldStack and page.goldStack[1] and page.goldStack[1].from then page.goldStack = nil end
  end)
  page:SetScript("OnShow", page.Render)
  -- Cambia tu dinero (cobrar, vender, comprar): se repinta si se ve, tras apuntarlo GoldBook
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "PLAYER_MONEY")
  f:SetScript("OnEvent", function()
    -- (vender 20 grises son 20 avisos: una sola pintada tras el último, no 20)
    if page:IsVisible() and not page.renderPending then
      if C_Timer and C_Timer.After then
        page.renderPending = true
        C_Timer.After(0.3, function() page.renderPending = nil ES:RenderGold() end)
      else
        ES:RenderGold()
      end
    end
  end)
  self.goldPage = page
end

local Paint
function ES:RenderGold() ES.GoldBook.Memo(function() Paint(self) end) end
function Paint(self)
  local page = self.goldPage
  -- (a mitad de arrastrar un widget no se toca nada: se pinta al soltarlo)
  if not page or not page:IsVisible() or page.goldDrag then return end
  ES.goldRenderToken = (ES.goldRenderToken or 0) + 1 -- (cuántas pintadas: para las pruebas)
  if page.goldView == "earn" and not LAZY.tally() or page.goldView == "item" and not page.goldItem then page.goldView = "summary" end
  if page.goldView == "summary" then page.goldStack = nil end
  local lines, sum, origins = self:GoldLines(nil, page.goldView, page.goldRange)
  local dash = self:GoldDashboard(nil, page.goldRange)
  local any = sum and sum.any
  local summary = page.goldView == "summary"
  local detail = not summary and any
  page.action:SetText(L["Movimientos de oro"])
  page.range:SetValue(page.goldRange)
  LayoutDetail(page)
  if origins then
    page.goldCat = origins.cat
    RenderOrigins(page, origins)
  end
  if any and dash and not detail then
    page.dash:Show()
    local w = ES.UI.ListWidth(page)
    local today = ES.GoldBook.Day()
    local ctx = setmetatable({ dash = dash, days = dash.days, today = today, since = time() - dash.days * 86400,
      live = ES.GoldBook.Live() }, CTX)
    page.ctx = ctx
    page.topPad = LayoutDashboard(page, w, ctx)
    RenderDashboard(page, ctx)
  else
    page.dash:Hide()
    page.topPad = page.goldView == "earn" and any and ES.UI.EarnLotChart(page, ES.UI.ListWidth(page)) or 0
  end
  if page.lotChart and page.goldView ~= "earn" then page.lotChart:Hide() end
  page.action:SetShown(any and summary or false)
  -- (el periodo, en todas las vistas en las que cambia algo)
  local def = ES.GoldDetails[page.goldView]
  local range = not def or def.range
  if type(range) == "function" then range = range(page) end
  page.range:SetShown(any and range or false)
  page.range:ClearAllPoints()
  if summary then page.range:SetPoint("RIGHT", page.action, "LEFT", -8, 0) else page.range:SetPoint("RIGHT", 0, 0) end
  ES.GoldWidgets.UpdateBar(page, any and page.goldView == "summary" or false)
  page.empty:SetText(not any and L["Aún no hay nada apuntado: juega un poco y vuelve."] or "")
  ES.UI.RenderLines(page, lines)
  -- Cambiar de vista, de origen o de objeto vuelve la lista arriba (Bruno 24-12)
  local key = tostring(page.goldView) .. "|" .. tostring(page.goldCat) .. "|" .. tostring(page.goldItem) .. "|" .. tostring(page.goldDay)
  if page.goldShownKey ~= key then
    page.goldShownKey = key
    ES.UI.ResetScrolls(page)
  end
end