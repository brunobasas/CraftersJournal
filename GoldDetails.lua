local _, ES = ...
local L = ES.L

---------------------------------------------------------------------------
-- Los detalles de las tarjetas de Mi oro (openspec gold-details, Bruno 27-12: «que cada tarjeta sea
-- clicable… que al pulsar te salga un top 5, un top 10 en otra vista… y poder volver hacia atrás»).
-- Todos con la misma plantilla (GoldUI.lua): Volver arriba a la izquierda, el título, la cifra
-- principal en la primera fila y una lista ordenada. Cada uno:
--   { title = clave o función(page), range = ¿manda el periodo de arriba?, lines = function(today, days, page) }
-- Las cifras cuadran con su tarjeta; lo que no cabe se suma en «y N más» y lo que no dice de qué es, en
-- su fila. Ganado, Gastado, Movimientos y Con Ganar dinero ya tenían el suyo
---------------------------------------------------------------------------
local K = ES.GoldKit
local Gain, Side, Coins, DayLabel, PeriodMoves = K.Gain, K.Side, K.Coins, K.DayLabel, K.PeriodMoves
local GREY, ICON, CATS, CAT_ICONS = K.GREY, K.ICON, K.CATS, K.CAT_ICONS
local TOP, MOST = 10, 150 -- (filas de un top; y las de una tabla: cada una es un marco del juego)
local COL = 124 -- (cabe «Durchschnittspreis»)

local Details = {}
ES.GoldDetails = Details

local function Grey(text) return GREY .. text .. "|r" end
local function Head(title, cols, value)
  for i, c in ipairs(cols) do cols[i] = Grey(c) end
  return { head = true, title = Grey(title), cols = cols, value = Grey(value), colW = COL }
end
local function Figure(title, sub, value) return { total = true, figure = true, title = title, sub = sub and Grey(sub) or nil, value = value } end
local function Nothing(lines) lines[#lines + 1] = { title = Grey(L["Nada en estos días."]) } return lines end

-- Un objeto en una fila; el clic abre todos sus movimientos
local function ItemRow(x, sub, cols, value)
  local name, _, texture = ES:GetItemData(x.itemID)
  return { icon = texture or ICON, title = ES.UI.ItemLabel(x.itemID, name or x.nm or ("#" .. x.itemID)), sub = sub and Grey(sub) or nil,
    cols = cols, colW = COL, value = value, item = x.itemID,
    onClick = function()
      local page = ES.goldPage
      ES.GoldGo("item", { item = x.itemID, day = page and page.goldView == "day" and page.goldDay or nil }) -- (desde un día, los de ese día)
    end }
end
-- Un día en una fila; el clic abre lo de ese día
local function DayRow(day, today, cols, value)
  return { title = DayLabel(day, today), cols = cols, colW = COL, value = value, day = day,
    onClick = function() ES.GoldGo("day", { day = day }) end }
end

-- «Lo que más te ha dado» y «Lo que más te ha costado»: hasta TOP filas de cada lado y el resto, sumado.
-- list = { { v = con signo, ... } } sin orden; Row(x) hace la fila
local function TwoSides(lines, list, Row, cols)
  local up, down = {}, {}
  for _, x in ipairs(list) do
    if x.v > 0 then up[#up + 1] = x elseif x.v < 0 then down[#down + 1] = x end
  end
  local function Put(side, title)
    if #side == 0 then return end
    table.sort(side, function(a, b)
      if a.v ~= b.v then return math.abs(a.v) > math.abs(b.v) end
      return tostring(a.itemID or a.key) < tostring(b.itemID or b.key)
    end)
    lines[#lines + 1] = { section = title }
    if cols then lines[#lines + 1] = Head(L["Objeto"], { cols[1], cols[2] }, cols[3]) end
    local rest = 0
    for i, x in ipairs(side) do
      if i <= TOP then lines[#lines + 1] = Row(x) else rest = rest + x.v end
    end
    if #side > TOP then
      lines[#lines + 1] = { icon = ICON, title = Grey(string.format(L["y %d más"], #side - TOP)), value = Gain(rest), more = #side - TOP, rest = rest }
    end
  end
  Put(up, L["Lo que más oro te ha dado"])
  Put(down, L["Lo que más te ha costado"])
end

---------------------------------------------------------------------------
-- Las cifras (sin pintar: también para las pruebas)
---------------------------------------------------------------------------
-- Las líneas del libro de ventas de los tipos `kinds` desde el día `from`: fn(tipo, objeto, unidades, cobre, hora
-- o nil, día)
local function EachSale(from, kinds, fn)
  local root = ES.Sales and ES.Sales.Root()
  for _, c in pairs(ES.GoldBook.Scoped(root and root.chars)) do
    for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      if d >= from then
        for _, l in ipairs(type(lines) == "table" and lines or {}) do
          if type(l) == "table" and kinds[l[2]] then fn(l[2], l[3], tonumber(l[4]) or 0, (tonumber(l[4]) or 0) * (tonumber(l[5]) or 0), l[1], d) end
        end
      end
    end
  end
  if ES.Sales then
    ES.Sales.EachOld(from, function(o) if kinds[o.kind] then fn(o.kind, o.itemID, o.units, o.copper, nil, o.day) end end)
  end
end

-- Por objeto, en `days` días: { itemID, nm, v = lo que te deja (cobrado − pagado − depósitos), sold, got, bought,
-- paid, back (caducadas o retiradas), cat }. cat = "ah": solo la subasta. Las compras de la subasta salen del libro
-- de ventas (el diario solo sabe el objeto de algunas, y contaban dos veces)
function ES:GoldItems(today, days)
  local by, list = {}, {}
  local function Get(id, nm)
    local x = by[id]
    if not x then
      x = { itemID = id, v = 0, sold = 0, got = 0, bought = 0, paid = 0 }
      by[id] = x
      list[#list + 1] = x
    end
    x.nm = x.nm or nm
    return x
  end
  for _, r in ipairs(PeriodMoves(today, days)) do
    if r.i and r.k ~= "buy" then
      local x = Get(r.i, r.nm)
      x.v = x.v + r.d
      if r.d > 0 then x.sold, x.got, x.cat = x.sold + (r.n or 1), x.got + r.d, x.cat or r.c
      elseif r.k ~= "post" then x.bought, x.paid = x.bought + (r.n or 1), x.paid - r.d end
    end
  end
  EachSale(ES.GoldBook.AddDays(today, -(days - 1)), { buy = true }, function(_, id, units, copper)
    if type(id) ~= "number" then return end
    local x = Get(id)
    x.v, x.bought, x.paid = x.v - copper, x.bought + units, x.paid + copper
  end)
  return list
end

---------------------------------------------------------------------------
-- Un día (la tarjeta Hoy, o un día de Tu ritmo): de cualquier origen, lo de más a menos
---------------------------------------------------------------------------
Details.day = { title = function(page) return page.goldDay and DayLabel(page.goldDay, ES.GoldBook.Day()) or L["Hoy"] end,
  lines = function(today, _, page)
    local day = page and page.goldDay or today
    local t = ES.GoldBook.Totals(day, 1)
    local lines = {}
    if not t or t.inc + t.out == 0 then return Nothing(lines) end
    lines[1] = Figure(L["Neto"], string.format(L["Ganado %s · gastado %s"], Coins(t.inc), Coins(t.out)), Gain(t.inc - t.out))
    local moves = PeriodMoves(day, 1, { [day] = true })
    local list = {}
    for _, earned in ipairs({ true, false }) do
      for cat, v in pairs(earned and t.incBy or t.outBy) do
        for _, g in ipairs((ES.GoldGroups(moves, cat, earned, v))) do
          list[#list + 1] = { v = earned and g.total or -g.total, g = g, cat = cat, itemID = g.item, nm = g.nm, key = cat .. g.kind .. tostring(g.label) }
        end
      end
    end
    TwoSides(lines, list, function(x)
      local g, where = x.g, CATS[x.cat]
      if x.itemID then return ItemRow(x, where .. ES.SEP .. string.format(L["%d uds."], g.units), nil, Gain(x.v)) end
      local what = g.kind == "grey" and L["Objetos grises"] or g.kind == "deposits" and L["Depósitos"] or g.label
      local sub = what and where or g.kind == "rest" and L["Sin desglose"] or g.count > 1 and string.format(L["%d veces"], g.count) or nil
      return { icon = CAT_ICONS[x.cat] or ICON, title = what or where, sub = sub and Grey(sub) or nil, value = Gain(x.v), group = g }
    end)
    return lines
  end }

---------------------------------------------------------------------------
-- Lo que más oro te ha dado: los objetos, de cualquier origen
---------------------------------------------------------------------------
Details.top = { title = "Lo que más oro te ha dado", range = true,
  lines = function(today, days)
    local list = ES:GoldItems(today, days)
    local net, lines = 0, {}
    for _, x in ipairs(list) do net = net + x.v end
    if #list == 0 then return Nothing(lines) end
    lines[1] = Figure(L["Tus objetos, en total"], L["Lo cobrado menos lo pagado y los depósitos."], Gain(net))
    TwoSides(lines, list, function(x)
      local gave = x.v > 0
      local units = gave and x.sold or x.bought
      local avg = units > 0 and Coins((gave and x.got or x.paid) / units) or ""
      return ItemRow(x, (x.cat and (CATS[x.cat] .. ES.SEP) or "") .. string.format(L["Vendidas %d · compradas %d"], x.sold, x.bought),
        { units > 0 and tostring(units) or "", avg }, Gain(x.v))
    end, { L["Unidades"], L["Precio medio"], L["Neto"] })
    return lines
  end }

---------------------------------------------------------------------------
-- Tu ritmo: tu mejor día, el peor y tu máximo de oro, y día a día, lo jugado y lo que te dejó cada hora. (Lo que entró, lo que salió
-- y el saldo de cada día están en Movimientos de oro)
---------------------------------------------------------------------------
local HOUR_LEAST = 600 -- s jugados para decir una cifra por hora
Details.pace = { title = "Tu ritmo", range = true,
  lines = function(today, days)
    local from = ES.GoldBook.AddDays(today, -(days - 1))
    local r, s = ES.GoldBook.Report(from, today), ES:GoldStats(today, days)
    local lines = {}
    if not r or not s or s.activeDays == 0 then return Nothing(lines) end
    local play, root = {}, ES.GoldBook.Root()
    for _, c in pairs(ES.GoldBook.Scoped(root and root.chars)) do
      for d, x in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
        if d >= from and type(x) == "table" and type(x.play) == "number" then play[d] = (play[d] or 0) + x.play end
      end
    end
    local function Cols(secs, net)
      return { secs > 0 and string.format("%.1f h", secs / 3600) or "", secs >= HOUR_LEAST and Gain(net * 3600 / secs) or "" }
    end
    lines[1] = Figure(string.format(L["%s al día"], Gain(s.change / s.span)), string.format(L["%d de %d días en positivo"], s.positiveDays, s.activeDays), Gain(s.change))
    local function Mark(title, day, value)
      local row = DayRow(day, today, nil, value)
      row.title, row.sub = title, Grey(row.title)
      lines[#lines + 1] = row
    end
    Mark(L["Tu mejor día"], s.best.day, Gain(s.best.net))
    if s.worst.day ~= s.best.day then Mark(L["Tu peor día"], s.worst.day, Gain(s.worst.net)) end
    if s.peak then lines[#lines + 1] = { title = L["Tu máximo de oro"], sub = Grey(DayLabel(s.peak.day, today)), value = Coins(s.peak.total) } end
    lines[#lines + 1] = Head(L["Día"], { L["Jugado"], L["Neto por hora"] }, L["Neto"])
    local shown, more = 0, 0
    for i = #r.days, 1, -1 do
      local d = r.days[i]
      if d.inc + d.out > 0 then
        if shown < MOST then
          shown = shown + 1
          lines[#lines + 1] = DayRow(d.day, today, Cols(play[d.day] or 0, d.inc - d.out), Gain(d.inc - d.out))
        else
          more = more + 1
        end
      end
    end
    if more > 0 then lines[#lines + 1] = { title = Grey(string.format(L["y %d más"], more)) } end
    return lines
  end }

---------------------------------------------------------------------------
-- Enfriamientos: todos, también los que ocultaste en la tarjeta. El tuyo abre su receta
---------------------------------------------------------------------------
Details.cooldowns = { title = "Enfriamientos", live = true,
  lines = function()
    local list, lines, ready = ES.GoldCooldowns(true), {}, 0
    if #list == 0 then return { { title = Grey(L["Aquí verás cuándo están listas tus transmutaciones y tu Mooncloth. Abre Alquimia o Sastrería una vez con cada personaje."]) } } end
    for _, x in ipairs(list) do if x.left and x.left <= 0 then ready = ready + 1 end end
    lines[1] = Figure(string.format(L["%d de %d listos"], ready, #list), nil, "")
    for _, x in ipairs(list) do
      local icon, name = K.CooldownLook(x)
      local at = x.left and x.left > 0 and ES.LocalTimeLabel(time() + x.left, time())
      local sub = at and string.format(L["Listo %s (en %d h)"], at, math.ceil(x.left / 3600))
        or x.left == nil and L["Abre la profesión para saber si está listo"] or nil
      lines[#lines + 1] = { icon = icon, title = name, sub = sub and Grey(sub) or nil, cd = x,
        value = x.left == nil and Grey("?") or x.left > 0 and ("|cffff6666" .. K.TimeLeft(x.left) .. "|r") or ("|cff40ff40" .. L["Listo"] .. "|r"),
        onClick = not x.who and function() ES:OpenRecipe(x.id) end or nil }
    end
    return lines
  end }

---------------------------------------------------------------------------
-- Un objeto: todo lo suyo, uno a uno (o de un solo día, si vienes de él)
---------------------------------------------------------------------------
local KIND = { sale = "Venta en la AH", post = "Depósito en la AH", vsale = "Vendido al vendedor", vbuy = "Comprado al vendedor",
  buy = "Compra en la AH", expire = "Volvió sin venderse", cancel = "La retiraste" }
Details.item = { title = function(page) return ES.UI.ItemLabel(page.goldItem, (ES:GetItemData(page.goldItem)) or ("#" .. tostring(page.goldItem))) end,
  range = function(page) return not page.goldDay end,
  lines = function(today, days, page)
    local id, only = page and page.goldItem, page and page.goldDay
    local from = only or ES.GoldBook.AddDays(today, -(days - 1))
    local list, net, sold, bought = {}, 0, 0, 0
    local function Add(kind, units, v, t, day)
      list[#list + 1] = { kind = kind, n = units, v = v, t = t or 0, day = day, at = #list }
      net = net + v
      if kind == "sale" or kind == "vsale" then sold = sold + units elseif kind == "buy" or kind == "vbuy" then bought = bought + units end
    end
    for _, r in ipairs(PeriodMoves(only or today, only and 1 or days, only and { [only] = true } or nil)) do
      if r.i == id and r.k ~= "buy" then Add(r.k or (r.d > 0 and "sale" or "buy"), math.max(1, r.n or 1), r.d, not r.day and r.t or nil, K.DayOf(r)) end
    end
    EachSale(from, { buy = true, expire = true, cancel = true }, function(kind, itemID, units, copper, t, day)
      if itemID == id and (not only or day == only) then Add(kind, units, -copper, t, day) end
    end)
    local lines = {}
    if #list == 0 then return Nothing(lines) end
    table.sort(list, function(a, b)
      if a.day ~= b.day then return a.day > b.day end
      if a.t ~= b.t then return a.t > b.t end
      return a.at < b.at
    end)
    local name, _, texture = ES:GetItemData(id)
    lines[1] = Figure(ES.UI.ItemLabel(id, name or ("#" .. id)), string.format(L["Vendidas %d · compradas %d"], sold, bought), Gain(net))
    lines[1].icon, lines[1].item = texture or ICON, id
    lines[2] = Head(L["Movimiento"], { L["Unidades"], L["Precio"] }, L["Total"])
    local rest = 0
    for i, x in ipairs(list) do
      if i <= MOST then
        local _, m, d = x.day:match("^(%d+)%-(%d+)%-(%d+)$")
        lines[#lines + 1] = { title = string.format("%s/%s  ", d, m) .. (x.t > 0 and Grey(K.Clock(x.t)) .. "  " or "") .. L[KIND[x.kind] or "Sin identificar"],
          cols = { tostring(x.n), x.v ~= 0 and x.kind ~= "post" and Coins(x.v / x.n) or "" }, colW = COL, value = x.v ~= 0 and Gain(x.v) or "", move = x }
      else
        rest = rest + x.v
      end
    end
    if #list > MOST then lines[#lines + 1] = { title = Grey(string.format(L["y %d más"], #list - MOST)), value = Gain(rest) } end
    return lines
  end }

-- Tus ventas: objeto a objeto, de más a menos cobrado; lo que solo ha vuelto, al final. Un objeto abre sus movimientos
Details.sales = { title = "Tus ventas", range = true,
  lines = function(today, days)
    local s, lines = ES.SalesCard.Stats(today, days), {}
    if not s then return { { title = Grey(L["Calculando…"]) } } end
    if #s.items == 0 then return Nothing(lines) end
    lines[1] = Figure(L["Tarda en venderse"], L["La mitad de tus ventas tarda eso o menos. Con «<», sabemos que tardó menos: el juego solo dio la hora del cobro."],
      ES.SalesCard.Wait(s.wait) or "—")
    lines[2] = Head(L["Objeto"], { L["Vendidas"], L["Tarda"] }, L["Cobrado"])
    for i, x in ipairs(s.items) do
      if i > MOST then
        lines[#lines + 1] = { title = Grey(string.format(L["y %d más"], #s.items - MOST)) }
        break
      end
      local sub = {}
      if x.profit then sub[1] = L["Beneficio"] .. " " .. Gain(x.profit) end
      if x.lost > 0 then sub[#sub + 1] = string.format(L["%d volvieron sin vender"], x.lost) end
      lines[#lines + 1] = ItemRow(x, #sub > 0 and table.concat(sub, ES.SEP) or nil,
        { string.format(L["%d de %d"], x.sales, x.sales + x.lost), ES.SalesCard.Wait(x.wait) or "—" }, x.sold > 0 and Gain(x.net) or "—")
    end
    return lines
  end }

-- Con Ganar dinero (receta a receta): las líneas las hace EarnUI.lua
Details.earn = { title = "Con Ganar dinero", lines = function() local lines = {} ES.UI.EarnResultLines(lines) return lines end }
