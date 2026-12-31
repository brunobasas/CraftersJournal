local _, ES = ...

---------------------------------------------------------------------------
-- «Tus ventas» (openspec gold-sales-card, Bruno 29-12): lo que ninguna otra tarjeta de Mi oro dice, con el
-- libro de ventas que ya se guarda (Sales.lua): cuánto tarda en venderse cada cosa, su beneficio si se sabe lo que
-- costó, lo que vuelve sin venderse, y tus 7 días frente a los 7 de antes. Sin pintar nada: la tarjeta está en
-- GoldUI.lua y su lista en GoldDetails.lua
---------------------------------------------------------------------------
local Card = {}
ES.SalesCard = Card

-- Las tarjetas de Mi oro que enciende la app: CraftersJournalCommunity.cards = { [clave] = hora en que caduca }
-- (docs/FARM_FORMATS.md). Sin ella, caducada o demasiado lejos, no existe
local AHEAD = 35 * 86400
function ES.AppCard(key)
  local c = rawget(_G, "CraftersJournalCommunity")
  local cards = type(c) == "table" and c.cards
  local till, now = type(cards) == "table" and tonumber(cards[key]), time()
  return till and till > now and till <= now + AHEAD or false
end

local BACK_DAYS = 30           -- días de antes del periodo que se miran para saber lo que costó y cuándo se anunció
local MAX_WAIT = 24 * 3600     -- lo que dura una subasta como mucho (Sales.LISTED_HOURS)
local SAME = 120               -- s entre la hora del correo y el cobro para no fiarse de ella
local USED = { post = true, sale = true, expire = true, cancel = true, buy = true, vbuy = true }
local BACK = { expire = true, cancel = true }

-- Saca `n` unidades de `list` ({ t, n, ... }), de la más vieja, de las que valgan: fn(entrada, unidades). Lo que faltó
local function Take(list, n, ok, fn)
  for _, e in ipairs(list) do
    if n <= 0 then break end
    if e.n > 0 and ok(e) then
      local k = math.min(n, e.n)
      e.n, n = e.n - k, n - k
      fn(e, k)
    end
  end
  return n
end

-- Cuándo cobraste cada cosa, del diario de oro. Muchas ventas llevan la hora del cobro y no la de la venta
-- (docs/SALES_FORMATS.md): solo es la suya si la cobraste más tarde, y a esa hora no cobraste nada
local function Collected(c)
  local near, last = {}, {}
  for _, m in ipairs(type(c) == "table" and type(c.moves) == "table" and c.moves or {}) do
    if type(m) == "table" and m.k == "sale" and type(m.t) == "number" and m.i then
      local b = math.floor(m.t / SAME)
      near[b - 1], near[b], near[b + 1] = true, true, true
      last[m.i] = math.max(last[m.i] or 0, m.t)
    end
  end
  return function(id, t) return not near[math.floor(t / SAME)] and (last[id] or 0) > t + SAME end
end

-- La mediana: { secs, sure }. Con alguna hora que sea un tope («como mucho»), la mediana también lo es
local function Median(waits)
  if #waits == 0 then return nil end
  table.sort(waits, function(a, b) return a.secs < b.secs end)
  local sure = true
  for _, w in ipairs(waits) do sure = sure and w.sure end
  return { secs = waits[math.ceil(#waits / 2)].secs, sure = sure }
end

local function Build(today, days)
  local first = ES.GoldBook.AddDays(today, -(days - 1))
  local from = ES.GoldBook.AddDays(first, -BACK_DAYS)
  local root, book = ES.Sales.Root(), ES.GoldBook.Root()
  local by = {}
  local function Item(id)
    local x = by[id]
    if not x then
      x = { itemID = id, sold = 0, back = 0, sales = 0, lost = 0, net = 0, cost = 0, need = 0, needAll = 0, waits = {}, lines = {} }
      by[id] = x
    end
    return x
  end
  for key, c in pairs(ES.GoldBook.Scoped(root and root.chars)) do
    local sure
    for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      if d >= from then
        for _, l in ipairs(type(lines) == "table" and lines or {}) do
          ES.Yield()
          if type(l) == "table" and USED[l[2]] and type(l[3]) == "number" and type(l[1]) == "number" and (tonumber(l[4]) or 0) > 0 then
            local e = { t = l[1], kind = l[2], n = l[4], unit = tonumber(l[5]) or 0, fee = tonumber(l[6]) or 0, char = key, now = d >= first }
            if e.kind == "sale" then
              sure = sure or Collected(book and book.chars and book.chars[key])
              e.sure = sure(l[3], e.t)
            end
            local list = Item(l[3]).lines
            list[#list + 1] = e
          end
        end
      end
    end
  end
  ES.Sales.EachOld(first, function(o)
    if type(o.itemID) ~= "number" then return end
    if o.kind == "sale" then
      local x = Item(o.itemID)
      x.sold, x.sales, x.net, x.old = x.sold + o.units, x.sales + o.lines, x.net + o.copper - o.fee, true -- (sin sus líneas no se sabe el coste)
    elseif BACK[o.kind] then
      local x = Item(o.itemID)
      x.back, x.lost = x.back + o.units, x.lost + o.lines
    end
  end)
  -- (lo que fabricaste y apuntaste en Inversiones, con lo que costó)
  local invest = ES.Invest and ES.Invest.Book and ES.Invest.Book() or {}
  local tally = ES.Earn and ES.Earn.Tally and ES.Earn.Tally()

  local out, all = { items = {}, sold = 0, back = 0, sales = 0, lost = 0 }, {}
  for id, x in pairs(by) do
    local moves = type(invest[id]) == "table" and invest[id].moves
    for _, m in ipairs(type(moves) == "table" and moves or {}) do
      if m.kind == "craft" and type(m.t) == "number" and (tonumber(m.n) or 0) > 0 and tonumber(m.unit) then
        x.lines[#x.lines + 1] = { t = m.t, kind = "craft", n = m.n, unit = m.unit }
      end
    end
    -- (a la misma hora, el anuncio antes que su venta)
    table.sort(x.lines, function(a, b)
      if a.t ~= b.t then return a.t < b.t end
      return a.kind == "post" and b.kind ~= "post"
    end)
    local posts, paid = {}, {}
    for _, e in ipairs(x.lines) do
      ES.Yield()
      if e.kind == "post" then
        posts[#posts + 1] = e
      elseif BACK[e.kind] then
        if e.now then x.back, x.lost = x.back + e.n, x.lost + 1 end
        Take(posts, e.n, function(p) return p.char == e.char end, function() end)
      elseif e.kind == "sale" then
        -- Del anuncio más viejo que pudo ser: así el tiempo nunca se queda corto
        local units, posted = e.n, nil
        local left = Take(posts, e.n, function(p) return p.char == e.char and (not e.sure or e.t - p.t <= MAX_WAIT + 3600) end,
          function(p) posted = math.min(posted or p.t, p.t) end)
        if posted and left == 0 and e.now then
          local secs = math.max(60, e.t - posted)
          local w = { secs = math.min(MAX_WAIT, secs), sure = e.sure and secs <= MAX_WAIT }
          x.waits[#x.waits + 1], all[#all + 1] = w, w
        end
        -- Lo que costó: lo comprado o fabricado antes de anunciarlo
        local before = posted or e.t
        local need = Take(paid, units, function(b) return b.t <= before end, function(b, k) if e.now then x.cost = x.cost + b.unit * k end end)
        x.needAll = x.needAll + need
        if e.now then
          x.sales = x.sales + 1
          x.sold, x.net, x.need = x.sold + units, x.net + units * e.unit - e.fee, x.need + need
        end
      else
        paid[#paid + 1] = e
      end
    end
    -- Lo demás, si todo salió de lotes de Ganar dinero con su coste
    local t = tally and type(tally.items) == "table" and tally.items[id]
    if x.need > 0 and type(t) == "table" and (tonumber(t.u) or 0) >= x.needAll and tonumber(t.c) and (tonumber(t.nc) or 0) == 0 then
      x.cost, x.need = x.cost + t.c / t.u * x.need, 0
    end
    if x.sold > 0 and x.need == 0 and not x.old then x.profit = math.floor(x.net - x.cost + 0.5) end
    x.wait = Median(x.waits)
    x.lines, x.waits = nil, nil
    if x.sold + x.back > 0 then
      out.items[#out.items + 1] = x
      out.sold, out.back = out.sold + x.sold, out.back + x.back
      out.sales, out.lost = out.sales + x.sales, out.lost + x.lost
      if x.profit and x.profit > 0 and (not out.best or x.profit > out.best.profit or x.profit == out.best.profit and id < out.best.itemID) then out.best = x end
    end
  end
  out.wait = Median(all)
  table.sort(out.items, function(a, b)
    if a.net ~= b.net then return a.net > b.net end
    if a.back ~= b.back then return a.back > b.back end
    return a.itemID < b.itemID
  end)
  -- Tus 7 días y los 7 de antes: lo cobrado en la subasta según el diario de oro, como Ganado
  local now, two = ES.GoldBook.Totals(today, 7), ES.GoldBook.Totals(today, 14)
  out.week = now and now.incBy.ah or 0
  out.before = two and two.span == 14 and (two.incBy.ah or 0) - out.week or nil -- (sin historial de esos días, no se compara)
  return out
end

-- { items = { { itemID, sold, back, net, profit (si se sabe lo que costó todo), wait = { secs, sure } } } de más a menos cobrado,
--   sold, back, best, wait, week, before }. sold y back son unidades; sales y lost, subastas (lo que se enseña:
-- una venta o una vuelta, una). Se guarda mientras no cambie el libro (un minuto como mucho). Un libro grande
-- se calcula repartido entre fotogramas: mientras, lo último que se sabía de lo mismo, o nil
Card.SMALL = 1500 -- líneas en los días que cuentan
local memo, memoKey, memoOf
function Card.Stats(today, days)
  local n, near, root = 0, 0, ES.Sales.Root()
  local from = ES.GoldBook.AddDays(today, -(days - 1 + BACK_DAYS))
  for _, c in pairs(root and root.chars or {}) do
    for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      local k = type(lines) == "table" and #lines or 0
      n = n + k
      if d >= from then near = near + k end
    end
  end
  local of = table.concat({ today, days, ES.GoldBook.Scope(), tostring(ES:CharKey()) }, "|")
  local key = table.concat({ of, n, math.floor(time() / 60) }, "|")
  if key == memoKey then return memo end
  if near <= Card.SMALL then
    memo, memoKey, memoOf = Build(today, days), key, of
    return memo
  end
  ES.Jobs.Run("sales", "sales:" .. key, function() return Build(today, days) end, function(res)
    if not res then return end
    memo, memoKey, memoOf = res, key, of
    local page = ES.goldPage
    if page and page:IsVisible() then ES:RenderGold() end
  end, Card)
  return memoOf == of and memo or nil
end
function Card.Clear() memo, memoKey, memoOf = nil, nil, nil end

-- «15 h», o «< 22 h» si solo se sabe que tardó menos
function Card.Wait(w)
  local L = ES.L
  if not w then return nil end
  local m = w.sure and math.max(1, math.floor(w.secs / 60 + 0.5)) or math.ceil(w.secs / 60)
  local h = w.sure and math.floor(w.secs / 3600 + 0.5) or math.ceil(w.secs / 3600)
  return (w.sure and "" or "< ") .. (m < 60 and string.format(L["%d min"], m) or string.format(L["%d h"], h))
end
