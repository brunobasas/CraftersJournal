local _, ES = ...

---------------------------------------------------------------------------
-- Libro de ventas (openspec add-sales-ledger, fase 1; Services add-sales-ledger-web): por
-- personaje y día, cada venta, compra, subasta caducada o retirada y anuncio de la AH y
-- lo que vendes y compras al vendedor. Lo sube la app de Windows (A7) para «Mis ventas» y
-- para que Ganar dinero ordene sus ideas con tus ventas. Igual para todos: el addon no
-- mira si eres miembro. Nada de nombres de compradores ni vendedores.
--
--   CraftersJournalDB.sales = { v = 1, chars = { [ES:CharKey()] = { name, realmKey,
--     days = { ["AAAA-MM-DD"] = { { t, tipo, itemID, unidades, precio por unidad, comisión }, ... } } } } }
--
-- tipo: sale · buy · expire · cancel · post · vsale · vbuy (docs/SALES_FORMATS.md).
-- De dónde sale cada cosa (la técnica de los libros de ventas, sin copiar código de nadie):
--   AH: al cobrar el correo (TakeInboxMoney / AutoLootMailItem / TakeInboxItem: lo llaman
--       el juego y los addons de correo) se lee su factura (GetInboxInvoiceInfo) o, para
--       las caducadas y retiradas, el asunto y el objeto. La hora: la del correo (los de la
--       subasta duran 30 días: llegó hace 30 − días que le quedan).
--   anuncios: C_AuctionHouse.PostItem / PostCommodity.
--   vendedor: con su ventana abierta, lo que cambia en las bolsas junto con tu dinero.
-- Se apunta siempre, como GoldBook.lua (simplify-addon-options): sin ventana propia, lo que se
-- apaga es subirlo, con «Guardar mi historial de oro» de la app. ES.db.noSalesLedger = true (sin
-- opción en la ventana) lo para del todo.
---------------------------------------------------------------------------
local Sales = {}
ES.Sales = Sales

Sales.VERSION = 1
-- (gold-history-forever, Bruno 26-12: «que no se borre») Las líneas, una a una, duran esto; después se
-- suman por día y objeto en c.old (Archive.lua) y no se borran
Sales.KEEP_DAYS = 130       -- días con sus líneas (la app ya los subió)
Sales.MAX_DAY_LINES = 2000  -- líneas por día como mucho (como el servidor)
-- Tope del personaje (Bruno 24-12, rendimiento): con más líneas, a c.old los días más viejos ENTEROS,
-- nunca los de los últimos SAFE_DAYS. Un día se quita entero y nunca se recorta: la app sube día a
-- día lo que cambió (app/core/src/sales.rs, day_print), y un día recortado se subiría encima del
-- completo del servidor; uno que ya no está, no se toca allí
Sales.MAX_CHAR_LINES = 30000
Sales.MAX_ALL_LINES = 60000 -- y el de toda la cuenta (el límite del juego al cargar, ver Archive.lua)
Sales.SAFE_DAYS = 14
Sales.MAIL_DAYS = 30        -- lo que dura un correo de la subasta
Sales.PAIR_WAIT = 3         -- s que se espera al dinero tras cambiar las bolsas con el vendedor (o al revés)

function Sales.Enabled()
  return ES.db ~= nil and not ES.db.noSalesLedger
end

function Sales.Day(when)
  local fmt = date or (os and os.date)
  return fmt and fmt("%Y-%m-%d", when or time()) or nil
end

-- Lo guardado, con su forma
function Sales.Root()
  local db = ES.db
  if not db then return nil end
  local root = db.sales
  if type(root) ~= "table" or root.v ~= Sales.VERSION or type(root.chars) ~= "table" then
    root = { v = Sales.VERSION, chars = {} }
    db.sales = root
  end
  return root
end

local TYPES = { sale = true, buy = true, expire = true, cancel = true, post = true, vsale = true, vbuy = true }
Sales.TYPES = TYPES

-- Quita lo que no tiene la forma. Por viejo no se quita nada (gold-history-forever)
function Sales.Prune()
  local root = Sales.Root()
  if not root then return end
  for key, c in pairs(root.chars) do
    local old = type(c) == "table" and type(c.old) == "table" and next(c.old) and c.old
    if type(c) == "table" and not old then c.old = nil end
    if old and type(c.days) ~= "table" then c.days = {} end
    if type(key) ~= "string" or type(c) ~= "table" or type(c.days) ~= "table" then
      root.chars[key] = nil
    else
      for d, lines in pairs(c.days) do
        if not (type(d) == "string" and d:match("^%d%d%d%d%-%d%d%-%d%d$") and type(lines) == "table") then c.days[d] = nil end
      end
      if not next(c.days) and not old then root.chars[key] = nil end
    end
  end
end

-- Las líneas de un día, a su suma (c.old, Archive.lua). Claves de una fila: tipo y objeto; sumas: unidades,
-- cobre (unidades × precio), comisión y líneas
Sales.OLD_KEYS, Sales.OLD_SUMS = 2, 4
local function AddOld(c, day, lines)
  local adds = {}
  for _, l in ipairs(lines) do
    if type(l) == "table" and TYPES[l[2]] and type(l[3]) == "number" then
      local units = tonumber(l[4]) or 0
      adds[#adds + 1] = { ES.Archive.Key(l[2], l[3]), units, units * (tonumber(l[5]) or 0), l[6], 1 }
    end
  end
  local old = type(c.old) == "table" and c.old or {}
  local text = ES.Archive.Merge(old[day], Sales.OLD_KEYS, Sales.OLD_SUMS, adds)
  if text ~= "" then old[day], c.old = text, old end
end

-- Un paso: el día más viejo de un personaje, entero, si tiene más de KEEP_DAYS o se pasa de los topes
-- (nunca los últimos SAFE_DAYS por los topes). true si hizo algo
function Sales.CompactStep(now)
  local root = Sales.Root()
  if not root then return false end
  local cutoff, safe = Sales.Day(now - Sales.KEEP_DAYS * 86400), Sales.Day(now - Sales.SAFE_DAYS * 86400)
  if not cutoff then return false end
  local all, pick, day, oldest, oldestDay = 0, nil, nil, nil, nil
  for _, c in pairs(root.chars) do
    local total, first = 0, nil
    for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      if type(d) == "string" and type(lines) == "table" then
        total = total + #lines
        if not first or d < first then first = d end
      end
    end
    all = all + total
    if first and (first < cutoff or (total > Sales.MAX_CHAR_LINES and first < safe)) then pick, day = c, first end
    if first and (not oldestDay or first < oldestDay) then oldest, oldestDay = c, first end
  end
  if not pick and all > Sales.MAX_ALL_LINES and oldestDay < safe then pick, day = oldest, oldestDay end
  if not pick then return false end
  AddOld(pick, day, pick.days[day])
  pick.days[day] = nil
  if type(pick.low) == "table" then
    pick.low[day] = nil
    if not next(pick.low) then pick.low = nil end
  end
  return true
end

-- Lo sumado desde el día `from` de los personajes que se miran: fn({ day, kind, itemID, units, copper, fee, lines })
function Sales.EachOld(from, fn)
  local root = Sales.Root()
  local chars = root and root.chars
  if ES.GoldBook and ES.GoldBook.Scoped then chars = ES.GoldBook.Scoped(chars) end
  for _, c in pairs(chars or {}) do
    for d, text in pairs(type(c) == "table" and type(c.old) == "table" and c.old or {}) do
      if d >= from then
        ES.Archive.Each(text, Sales.OLD_KEYS, function(f)
          fn({ day = d, kind = f[1], itemID = tonumber(f[2]), units = f[3], copper = f[4], fee = f[5], lines = f[6] })
        end)
      end
    end
  end
end

local function Char()
  local key = ES.CharKey and ES:CharKey()
  local root = key and Sales.Root()
  if not root then return nil end
  local c = root.chars[key]
  if type(c) ~= "table" then
    c = { days = {} }
    root.chars[key] = c
  end
  if type(c.days) ~= "table" then c.days = {} end
  c.name = UnitName and UnitName("player") or c.name
  local realm = ES.RealmKey and ES:RealmKey()
  if type(realm) == "string" and realm ~= "" and not (ES.Keys and ES.Keys.IsPending and ES.Keys.IsPending(realm)) then
    c.realmKey = realm
  end
  return c
end

-- Apunta una línea. t: segundos Unix; precio por unidad y comisión en cobre. Devuelve la línea o nil.
-- noted: el diario de oro ya sabe de qué objeto es (GoldBook.NoteMany)
function Sales.Add(t, kind, itemID, units, unit, fee, noted)
  -- (el objeto del movimiento del extracto de Mi oro, add-gold-statement: aunque no se guarden las ventas)
  if ES.GoldBook and ES.GoldBook.Note and not noted then ES.GoldBook.Note(kind, itemID, tonumber(units), (kind == "vbuy" or kind == "vsale") and tonumber(unit) or nil) end
  if not Sales.Enabled() or not TYPES[kind] then return nil end
  units, unit, fee = tonumber(units), tonumber(unit) or 0, tonumber(fee) or 0
  if type(itemID) ~= "number" or itemID <= 0 or not units or units <= 0 or units > 100000 then return nil end
  local now = time()
  t = math.min(math.floor(tonumber(t) or now), now)
  local c = Char()
  local day = c and Sales.Day(t)
  if not day then return nil end
  local lines = c.days[day]
  local line = { t, kind, itemID, math.floor(units), math.max(0, math.floor(unit + 0.5)),
    kind == "sale" and math.max(0, math.floor(fee + 0.5)) or 0 }
  -- (un día ya sumado, o con sus líneas al tope: a la suma. Empezar otra vez el día haría que la app lo
  -- subiera a medias encima del completo del servidor)
  if type(lines) == "table" and #lines >= Sales.MAX_DAY_LINES or type(lines) ~= "table" and type(c.old) == "table" and c.old[day] then
    AddOld(c, day, { line })
  else
    if type(lines) ~= "table" then
      lines = {}
      c.days[day] = lines
    end
    lines[#lines + 1] = line
  end
  -- (lo que te ha dado Ganar dinero, add-earn-tally: si salió de un lote)
  if ES.Earn and ES.Earn.TallySold then ES.Earn.TallySold(t, kind, itemID, line[4], line[5], line[6]) end
  if (kind == "expire" or kind == "cancel") and ES.Earn and ES.Earn.TallyBack then
    ES.Earn.TallyBack(t, kind, itemID, line[4], ES.GoldBook and ES.GoldBook.DepositOf and ES.GoldBook.DepositOf(itemID, t))
  end
  -- (Bruno 24-12: «que el automatismo de Inversiones funcione con el registro nuevo»): lo comprado
  -- al vendedor de un objeto en el que ya inviertes entra solo, como lo comprado en la subasta
  -- (que llega por el correo: Sales.OnTake)
  if kind == "vbuy" and ES.Invest and ES.Invest.AutoBuy then ES.Invest.AutoBuy(itemID, line[4], line[5], t) end
  return line
end

-- Las últimas `n` ventas de la AH de todos los personajes (pestaña Mi oro, add-gold-tab), de
-- la más nueva a la más vieja: { t, itemID, units, unit, fee, net, name }. Neto como la web
-- (server/src/sales/report.ts): unidades × precio por unidad − comisión. `since`: desde esa hora
function Sales.Recent(n, since)
  local root = Sales.Root()
  local out = {}
  for _, c in pairs(root and root.chars or {}) do
    if type(c) == "table" and type(c.days) == "table" then
      for _, lines in pairs(c.days) do
        if type(lines) == "table" then
          for _, l in ipairs(lines) do
            if type(l) == "table" and l[2] == "sale" and type(l[1]) == "number" and (not since or l[1] >= since) then
              local units, unit, fee = tonumber(l[4]) or 0, tonumber(l[5]) or 0, tonumber(l[6]) or 0
              out[#out + 1] = { t = l[1], itemID = l[3], units = units, unit = unit, fee = fee,
                net = units * unit - fee, name = c.name }
            end
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return (a.itemID or 0) < (b.itemID or 0) end)
  if n then for i = #out, n + 1, -1 do out[i] = nil end end
  return out
end

-- Lo que tienes anunciado ahora de un objeto, calculado con el libro (earn-real-sell-price, mejora 3:
-- «sin fabricar de más»). Todos tus personajes (la subasta es la misma). Una caducada se lleva los
-- anuncios más viejos de antes de ella (de las últimas 2·LISTED_HOURS horas: la de un anuncio de
-- ayer, cobrada hoy, se lleva el de ayer, no el de hoy); una venta o una retirada, los más viejos que
-- aún podían estar en la subasta (de LISTED_HOURS + 1 h antes: una caducada sin cobrar no se lleva
-- las ventas de hoy) y, si no hay, los demás. Quedan anunciados los que siguen sin salir y son de
-- las últimas LISTED_HOURS (una subasta dura 24 h como mucho). nil si el libro no apunta (sin él,
-- la nota de la app)
-- ¿El personaje `key` ("nombre-GUID", con su registro c) usa tu misma subasta? Con el reino y bando
-- que apunta su registro (c.realmKey, como ES:RealmKey), ese; si no, el servidor de su GUID (un alter
-- de otro reino no cuenta). Sin datos para saberlo, sí
function Sales.SameServer(key, c)
  local here = ES.RealmKey and ES:RealmKey()
  if type(c) == "table" and type(c.realmKey) == "string" and type(here) == "string" and here ~= ""
    and not (ES.Keys and ES.Keys.IsPending and ES.Keys.IsPending(here)) then
    return c.realmKey == here
  end
  local mine = ES.CharKey and ES:CharKey()
  local a = type(key) == "string" and key:match("%-Player%-(%d+)%-")
  local b = type(mine) == "string" and mine:match("%-Player%-(%d+)%-")
  return not (a and b) or a == b
end

Sales.LISTED_HOURS = 24
-- Los anuncios, ventas, caducadas y retiradas de las últimas 2·LISTED_HOURS horas por objeto, ordenados (el
-- anuncio antes a la misma hora: se puede vender en el mismo segundo). Se guarda hasta que cambian las líneas de
-- esos días (rendimiento: Ganar dinero lo pide por cada receta en cada repintado)
local recentIndex, recentKey
local function RecentEvents(now)
  local root = Sales.Root()
  local from = now - 2 * Sales.LISTED_HOURS * 3600
  local fromDay = Sales.Day(from - 86400) or "" -- (solo los días que cuentan, con uno de margen por la hora)
  local parts = { fromDay, tostring(ES.RealmKey and ES:RealmKey()), math.floor(from / 600) }
  local chars = {}
  for key, c in pairs(root and root.chars or {}) do
    if Sales.SameServer(key, c) and type(c) == "table" and type(c.days) == "table" then
      chars[#chars + 1] = c
      for d, lines in pairs(c.days) do
        if type(d) == "string" and d >= fromDay and type(lines) == "table" then parts[#parts + 1] = d .. "=" .. #lines end
      end
    end
  end
  table.sort(parts, function(x, y) return tostring(x) < tostring(y) end)
  local key = table.concat(parts, ";")
  if key == recentKey then return recentIndex end
  local idx = {}
  for _, c in ipairs(chars) do
    for d, lines in pairs(c.days) do
      if type(d) == "string" and d >= fromDay and type(lines) == "table" then
        for _, l in ipairs(lines) do
          local k = type(l) == "table" and l[2]
          if (k == "post" or k == "sale" or k == "expire" or k == "cancel") and type(l[3]) == "number"
            and type(l[1]) == "number" and l[1] >= from then
            local n = tonumber(l[4]) or 0
            if n > 0 then
              local list = idx[l[3]] or {}
              idx[l[3]] = list
              list[#list + 1] = { t = l[1], post = k == "post", expire = k == "expire", n = n }
            end
          end
        end
      end
    end
  end
  for _, list in pairs(idx) do
    table.sort(list, function(x, y) if x.t ~= y.t then return x.t < y.t end return x.post and not y.post end)
  end
  recentIndex, recentKey = idx, key
  return idx
end

function Sales.Listed(itemID, now)
  if not Sales.Enabled() or type(itemID) ~= "number" then return nil end
  now = now or time()
  local from = now - 2 * Sales.LISTED_HOURS * 3600
  local events = RecentEvents(now)[itemID] or {}
  local open = {}
  for _, ev in ipairs(events) do
    if ev.t < from then
      -- (fuera de la ventana: el índice es de hace unos minutos)
    elseif ev.post then
      open[#open + 1] = { t = ev.t, n = ev.n }
    else
      local left = ev.n
      local alive = ev.t - (Sales.LISTED_HOURS + 1) * 3600
      for pass = ev.expire and 2 or 1, 2 do
        for _, p in ipairs(open) do
          if left <= 0 then break end
          if pass == 2 or p.t >= alive then
            local take = math.min(left, p.n)
            p.n, left = p.n - take, left - take
          end
        end
      end
    end
  end
  local listed, since = 0, now - Sales.LISTED_HOURS * 3600
  for _, p in ipairs(open) do if p.t >= since then listed = listed + p.n end end
  return listed
end

-- Lo que pagaste de media por unidad de un objeto en tus compras de la AH de los últimos
-- PAID_DAYS días (todos tus personajes), redondeado; nil sin compras. (Inversiones: el coste
-- real de un material de fuera al apuntar una fabricación, Invest.ProposedPrice)
Sales.PAID_DAYS = 14
function Sales.Paid(itemID, now)
  if not Sales.Enabled() or type(itemID) ~= "number" then return nil end
  local from = (now or time()) - Sales.PAID_DAYS * 86400
  local fromDay = Sales.Day(from - 86400) or ""
  local units, paid = 0, 0
  for key, c in pairs(Sales.Root() and Sales.Root().chars or {}) do
    if not Sales.SameServer(key, c) then c = nil end
    for d, lines in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      if type(d) ~= "string" or d < fromDay then lines = nil end
      for _, l in ipairs(type(lines) == "table" and lines or {}) do
        if type(l) == "table" and l[2] == "buy" and l[3] == itemID and type(l[1]) == "number" and l[1] >= from then
          local n, unit = tonumber(l[4]) or 0, tonumber(l[5]) or 0
          if n > 0 and unit > 0 then units, paid = units + n, paid + n * unit end
        end
      end
    end
  end
  if units == 0 then return nil end
  return math.floor(paid / units + 0.5)
end

---------------------------------------------------------------------------
-- Correo de la subasta
---------------------------------------------------------------------------
local function Escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
-- ¿El asunto es el de la plantilla `fmt` («Subasta caducada: %s»)? El objeto, o nil
local function Subject(fmt, subject)
  if type(fmt) ~= "string" or type(subject) ~= "string" then return nil end
  local a, b = fmt:find("%s", 1, true)
  if not a then return nil end
  return subject:match("^" .. Escape(fmt:sub(1, a - 1)) .. "(.+)" .. Escape(fmt:sub(b + 1)) .. "$")
end
Sales.Subject = Subject

-- Cuándo llegó el correo: los de la subasta duran MAIL_DAYS
local function MailTime(daysLeft)
  local left = tonumber(daysLeft)
  local now = time()
  if not left or left <= 0 or left > Sales.MAIL_DAYS then return now end
  return math.floor(now - (Sales.MAIL_DAYS - left) * 86400)
end
Sales.MailTime = MailTime

-- El objeto adjunto del correo (id y unidades, sumando sus montones), o nil
local function Attachment(index)
  if not GetInboxItem then return nil end
  local id, units = nil, 0
  for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
    local name, itemID, _, count = GetInboxItem(index, a)
    if type(itemID) ~= "number" and name and GetInboxItemLink then
      local link = GetInboxItemLink(index, a)
      itemID = link and tonumber(link:match("item:(%d+)"))
    end
    if type(itemID) == "number" and (not id or id == itemID) then id, units = itemID, units + (tonumber(count) or 1) end
  end
  if id then return id, units end
end

-- Un correo de la subasta, para contarlo una vez (InvestMail.Once): su clave, sus unidades, los días que le
-- quedan y cuándo llegó. nil si no es de los que se apuntan
local function MailKey(index)
  local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
  local invoiceType, itemName, bid, count
  if GetInboxInvoiceInfo then
    local _, b, n
    invoiceType, itemName, _, b, _, _, _, _, _, _, n = GetInboxInvoiceInfo(index)
    bid, count = tonumber(b) or 0, tonumber(n)
  end
  count = count and count > 0 and count or nil
  local units
  if invoiceType == "seller" then
    if (tonumber(money) or 0) <= 0 then return nil end
    units = count or 1
  else
    local _, n = Attachment(index)
    if not n then return nil end
    units = n
    if invoiceType == "buyer" and not count then count = n end
  end
  return table.concat({ tostring(subject), tostring(money), tostring(itemName), tostring(bid), tostring(count), tostring(invoiceType) }, "|"),
    units, daysLeft, MailTime(daysLeft)
end
local once

-- Se cobró (dinero u objeto) el correo `index`: lo que dice, al libro
function Sales.OnTake(index)
  if not Sales.Enabled() or type(index) ~= "number" or not GetInboxHeaderInfo then return end
  local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
  money = tonumber(money) or 0
  local invoiceType, itemName, bid, cut, count
  if GetInboxInvoiceInfo then
    local _, _, _, b, _, _, consignment, _, _, _, n
    invoiceType, itemName, _, b, _, _, consignment, _, _, _, n = GetInboxInvoiceInfo(index)
    bid, cut, count = tonumber(b) or 0, math.max(0, tonumber(consignment) or 0), tonumber(n)
  end
  once = once or (ES.InvestMail and ES.InvestMail.Once or function() return function(_, n) return n end end)(MailKey)
  local t = MailTime(daysLeft)
  local line
  if invoiceType == "seller" and money > 0 and type(itemName) == "string" and bid > 0 then
    local itemID = ES.Ledger.ItemIDByName(itemName)
    local n = count and count > 0 and count or (itemID and ES.InvestMail and ES.InvestMail.FromHints(itemID, bid))
    if itemID and n and once(index, count and count > 0 and count or 1) > 0 then
      line = Sales.Add(t, "sale", itemID, n, bid / n, cut)
      if ES.GoldBook and ES.GoldBook.MailSale then ES.GoldBook.MailSale(itemID, n, money) end
    end
  elseif invoiceType == "buyer" then
    local itemID, n = Attachment(index)
    n = count and count > 0 and count or n
    if itemID and bid > 0 and once(index, n) > 0 then line = Sales.Add(t, "buy", itemID, n, bid / n) end
    if line and ES.GoldBook and ES.GoldBook.NoteBuy then ES.GoldBook.NoteBuy(itemID, line[4], bid, t) end
    -- Si ya inviertes en ese objeto, a Inversiones sin escribir nada (Invest.AutoBuy)
    if line and ES.Invest and ES.Invest.AutoBuy then ES.Invest.AutoBuy(itemID, line[4], line[5], t) end
  elseif not invoiceType or invoiceType == "" then
    local expired = Subject(AUCTION_EXPIRED_MAIL_SUBJECT, subject)
    local removed = not expired and Subject(AUCTION_REMOVED_MAIL_SUBJECT, subject)
    if expired or removed then
      local itemID, n = Attachment(index)
      n = itemID and once(index, n) or 0
      if n > 0 then Sales.Add(t, expired and "expire" or "cancel", itemID, n, 0) end
    end
  end
end

-- Una vez (root.doubles): las ventas y compras que se apuntaron dos veces antes de InvestMail.Once (0.80.9 y
-- 0.80.10). Solo líneas iguales y del mismo segundo, y solo si el diario de oro demuestra que sobran (repaso
-- del 28-12: nunca una de verdad):
--   · venta: en esos minutos entró menos oro del que suman las ventas apuntadas, y hay cobros de ese importe,
--     pero menos que líneas. Dos iguales cobradas de una vez cuadran con lo que entró y se quedan. Y desde
--     entonces hasta hoy también falta oro: las que se vendieron a la vez y se cobraron más tarde se quedan;
--   · compra: hay pagos de ese importe exacto, pero menos que compras de ese objeto apuntadas.
-- Lo que no se puede demostrar no se toca. Lo quitado no se borra: queda aparte, en c.doubled
local NEAR = 120 -- s: el cobro y su línea van casi a la vez
-- El primero de `list` (por hora) desde `t`
local function From(list, t, T)
  local a, b = 1, #list + 1
  while a < b do
    local m = math.floor((a + b) / 2)
    if T(list[m]) < t then a = m + 1 else b = m end
  end
  return a
end
local function LineT(l) return l[1] end
local function MoveT(m) return m.t end
function Sales.FixDoubles()
  local root = Sales.Root()
  if not root or root.doubles then return 0 end
  root.doubles = 1
  local book = ES.GoldBook and ES.GoldBook.Root()
  local fixed = 0
  for key, c in pairs(root.chars) do
    local gold = book and book.chars[key]
    local moves = type(gold) == "table" and type(gold.moves) == "table" and gold.moves
    if moves and moves[1] and type(c.days) == "table" then
      -- (en índices: quien vende mucho tiene miles de líneas iguales, y esto va al entrar al juego)
      local sales, buys, pays, first = {}, {}, {}, moves[1].t -- (antes de `first`, los movimientos ya están sumados)
      for _, lines in pairs(c.days) do
        for _, l in ipairs(type(lines) == "table" and lines or {}) do
          if l[2] == "sale" then sales[#sales + 1] = l
          elseif l[2] == "buy" then
            local k = l[3] .. "|" .. l[4] * l[5]
            buys[k] = buys[k] or {}
            table.insert(buys[k], l[1])
          end
        end
      end
      table.sort(sales, function(a, b) return a[1] < b[1] end)
      for _, list in pairs(buys) do table.sort(list) end
      for _, m in ipairs(moves) do
        if m.c == "ah" and m.d < 0 then
          pays[-m.d] = pays[-m.d] or {}
          table.insert(pays[-m.d], m.t)
        end
      end
      local gone, taken = {}, 0
      local function Same(t) return t end
      -- Lo que entró y lo vendido, desde cada uno hasta hoy
      local cameTo, soldTo = { [#moves + 1] = 0 }, { [#sales + 1] = 0 }
      for k = #moves, 1, -1 do
        local m = moves[k]
        cameTo[k] = cameTo[k + 1] + ((m.d > 0 and (m.c == "ah" or m.c == "mail" or m.c == "other")) and m.d or 0)
      end
      for k = #sales, 1, -1 do soldTo[k] = soldTo[k + 1] + sales[k][4] * sales[k][5] - sales[k][6] end
      local function SaleTwice(l)
        local net, gross = l[4] * l[5] - l[6], l[4] * l[5]
        local came, paid, sold, same = 0, 0, 0, 0
        for k = From(moves, l[1] - NEAR, MoveT), #moves do
          local m = moves[k]
          if m.t > l[1] + NEAR then break end
          if m.d > 0 then
            came = came + m.d
            -- (con la venta vuelve su depósito)
            if (m.c == "ah" or m.c == "mail") and m.d >= net - 1 and m.d <= net + gross * 0.5 then paid = paid + 1 end
          end
        end
        for k = From(sales, l[1] - NEAR / 2, LineT), #sales do
          local x = sales[k]
          if x[1] > l[1] + NEAR / 2 then break end
          if not gone[x] then
            sold = sold + x[4] * x[5] - x[6]
            if x[3] == l[3] and x[4] == l[4] and x[5] == l[5] and x[6] == l[6] then
              same = same + 1
              -- (otra igual de segundos antes: no se sabe cuál sobra)
              if x[1] ~= l[1] and math.abs(x[1] - l[1]) <= 5 then return false end
            end
          end
        end
        if not (paid >= 1 and paid < same and came < sold - 1) then return false end
        local all = soldTo[From(sales, l[1] - NEAR / 2, LineT)] - taken
        if cameTo[From(moves, l[1] - NEAR, MoveT)] >= all - 1 then return false end
        taken = taken + net
        return true
      end
      local function BuyTwice(l)
        local total, paid = l[4] * l[5], 0
        if total <= 0 then return false end
        for n = 1, 10 do -- (varias iguales pagadas de una vez)
          local list = pays[n * total]
          if list then paid = paid + n * (From(list, l[1] + NEAR, Same) - 1) end
        end
        local list = buys[l[3] .. "|" .. total]
        local same = From(list, l[1] + 1, Same) - 1
        if paid < 1 or paid >= same then return false end
        table.remove(list, same)
        return true
      end
      for _, lines in pairs(c.days) do
        local seen = {}
        for i = type(lines) == "table" and #lines or 0, 1, -1 do
          local l = lines[i]
          local k = (l[2] == "sale" or l[2] == "buy") and l[1] - NEAR >= first and table.concat(l, "|")
          if k and seen[k] == nil then
            seen[k] = true
          elseif k and seen[k] and not (l[2] == "sale" and SaleTwice or BuyTwice)(l) then
            seen[k] = false -- (las demás iguales, tampoco)
          elseif k and seen[k] then
            gone[l] = true
            table.remove(lines, i)
            c.doubled = type(c.doubled) == "table" and c.doubled or {}
            c.doubled[#c.doubled + 1] = l
            fixed = fixed + 1
          end
        end
      end
    end
  end
  return fixed
end

---------------------------------------------------------------------------
-- Anuncios
---------------------------------------------------------------------------
local function OnPost(location, quantity, unit)
  if not (Sales.Enabled() and location and C_Item and C_Item.GetItemID) then return end
  local ok, itemID = pcall(C_Item.GetItemID, location)
  if not (ok and itemID) then return end
  local line = Sales.Add(time(), "post", itemID, quantity, unit or 0)
  if line then Sales.NoteLow(line[1], itemID) end
end
Sales.OnPost = OnPost

-- El más barato de los demás al anunciar (gold-details, para la app): c.low[día] = { { t,
-- objeto, precio por unidad (0: nadie más), de cuándo es ese precio } }. Aparte de las líneas, que la app lee
-- con 6 campos justos. Sin precio conocido, nada
function Sales.NoteLow(t, itemID)
  local live = ES.Earn and ES.Earn.LiveFresh and ES.Earn.LiveFresh(itemID)
  local low, at = live == false and 0 or live, t
  if not low then
    local scan = ES.CurrentScan and ES:CurrentScan()
    local e = scan and type(scan.items) == "table" and scan.items[itemID]
    low, at = e and e.minUnit, scan and scan.time
  end
  local c, day = Char(), Sales.Day(t)
  if type(low) ~= "number" or type(at) ~= "number" or not (c and day and type(c.days[day]) == "table") then return end
  c.low = type(c.low) == "table" and c.low or {}
  c.low[day] = c.low[day] or {}
  table.insert(c.low[day], { t, itemID, math.floor(low + 0.5), math.floor(at) })
end

---------------------------------------------------------------------------
-- Vendedor: con su ventana abierta, lo que cambia en las bolsas a la vez que tu dinero
---------------------------------------------------------------------------
local merchantOpen, snapshot, lastMoney = false, nil, nil
local seenBags, seenMoney -- lo del último aviso, mientras se espera a su pareja (waitSince)
local function SameBags(a, b)
  for id, n in pairs(a) do if b[id] ~= n then return false end end
  for id in pairs(b) do if a[id] == nil then return false end end
  return true
end

local function Bags()
  local counts = {}
  local num = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local info = C_Container and C_Container.GetContainerItemInfo
  for _, bag in ipairs(ES.CarriedBags()) do
    for slot = 1, num and num(bag) or 0 do
      local id, n
      if info then
        local i = info(bag, slot)
        if i then id, n = i.itemID, i.stackCount end
      elseif GetContainerItemInfo then
        local _, c, _, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
        id, n = itemID, c
      end
      if id then counts[id] = (counts[id] or 0) + (n or 1) end
    end
  end
  return counts
end
Sales.Bags = Bags

local function Money() return GetMoney and GetMoney() or 0 end

function Sales.MerchantShow()
  merchantOpen, Sales.waitSince, seenBags = true, nil, nil
  snapshot, lastMoney = Sales.Bags(), Money()
end

function Sales.MerchantClosed()
  if merchantOpen then Sales.MerchantBags() end
  merchantOpen, snapshot, lastMoney = false, nil, nil
end

local function SellPrice(itemID)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local price = select(11, get(itemID))
  return tonumber(price)
end

-- Lo que cuesta una unidad de un objeto en el vendedor abierto (o nil)
local function MerchantUnitPrice(itemID)
  if not (GetMerchantNumItems and GetMerchantItemInfo) then return nil end
  for i = 1, GetMerchantNumItems() or 0 do
    local id = GetMerchantItemID and GetMerchantItemID(i)
    if not id and GetMerchantItemLink then id = tonumber((GetMerchantItemLink(i) or ""):match("item:(%d+)")) end
    if id == itemID then
      local _, _, price, quantity = GetMerchantItemInfo(i)
      price, quantity = tonumber(price), tonumber(quantity) or 1
      if price and price > 0 and quantity > 0 then return price / quantity end
    end
  end
end
Sales.MerchantUnitPrice = MerchantUnitPrice

-- Las bolsas cambiaron con el vendedor abierto
function Sales.MerchantBags()
  if not merchantOpen or not snapshot or not Sales.Enabled() then return end
  local now, money = Sales.Bags(), Money()
  -- (gold-log-truth, Bruno 25-12: una venta de 2g 61s sin apuntar) Las bolsas cambiaron sin dinero (ponerse
  -- o quitarse algo) y no hubo más avisos: pasada la espera, aquello ya no es pareja de lo de ahora
  -- (si las bolsas siguen como en aquel aviso, es su dinero, que llega tarde)
  if Sales.waitSince and seenBags and (GetTime and GetTime() or time()) - Sales.waitSince >= Sales.PAIR_WAIT
    and not SameBags(seenBags, now) then
    snapshot, lastMoney, Sales.waitSince = seenBags, seenMoney, nil
  end
  seenBags, seenMoney = now, money
  local delta = money - (lastMoney or money)
  local up, down = {}, {}
  for id, n in pairs(now) do
    local d = n - (snapshot[id] or 0)
    if d > 0 then up[#up + 1] = { id, d } end
  end
  for id, n in pairs(snapshot) do
    local d = n - (now[id] or 0)
    if d > 0 then down[#down + 1] = { id, d } end
  end
  if delta < 0 and #up == 1 and #down == 0 then
    -- (Bruno 24-12: dos compras seguidas de 1g 8s salieron como 15 y 5 unidades: las bolsas ya
    -- tenían parte de la segunda al llegar el dinero de la primera. Con el precio del vendedor, las
    -- unidades salen del dinero y lo que sobra en las bolsas espera al siguiente cobro)
    local id, got = up[1][1], up[1][2]
    local units, unit = got, MerchantUnitPrice(id)
    if unit then
      local n = math.floor(-delta / unit + 0.5)
      if n >= 1 and n < got and math.abs(n * unit + delta) <= 1 then units = n end
    end
    Sales.Add(time(), "vbuy", id, units, -delta / units)
    if units < got then
      Sales.waitSince = nil
      snapshot, lastMoney = now, money
      snapshot[id] = now[id] - (got - units)
      return
    end
  elseif delta > 0 and #down >= 1 and #up == 0 then
    -- Vendido: si es uno, el dinero entre las unidades; si son varios, a su precio de venta
    -- (y solo si cuadra con lo cobrado)
    if #down == 1 then
      -- (ventas seguidas: las bolsas pueden ir por delante del dinero, como en las compras; con su
      -- precio de venta, las unidades salen del dinero y lo demás espera a su cobro)
      local id, gone = down[1][1], down[1][2]
      local units, p = gone, SellPrice(id)
      if p and p > 0 then
        local n = math.floor(delta / p + 0.5)
        if n >= 1 and n < gone and math.abs(n * p - delta) <= 1 then units = n end
      end
      Sales.Add(time(), "vsale", id, units, delta / units)
      if units < gone then
        Sales.waitSince = nil
        snapshot, lastMoney = now, money
        snapshot[id] = (now[id] or 0) + (gone - units)
        return
      end
    else
      local sum, ok = 0, true
      for _, x in ipairs(down) do
        local p = SellPrice(x[1])
        if not p or p <= 0 then ok = false break end
        x[3] = p
        sum = sum + p * x[2]
      end
      if ok and math.abs(sum - delta) <= #down then
        if ES.GoldBook and ES.GoldBook.NoteMany then ES.GoldBook.NoteMany("vsale", down) end
        for _, x in ipairs(down) do Sales.Add(time(), "vsale", x[1], x[2], x[3], nil, true) end
      end
    end
  end
  -- Cambian las bolsas pero aún no el dinero (o al revés): el otro aviso llega enseguida
  -- (BAG_UPDATE_DELAYED y PLAYER_MONEY no van en un orden fijo); se espera un poco
  local changed = #up > 0 or #down > 0
  if (changed and delta == 0) or (not changed and delta ~= 0) then
    local t = GetTime and GetTime() or time()
    Sales.waitSince = Sales.waitSince or t
    if t - Sales.waitSince < Sales.PAIR_WAIT then return end
  end
  Sales.waitSince = nil
  -- (sin dinero, comprar con fichas, recompra o mezclas: no se apunta)
  snapshot, lastMoney = now, money
end

---------------------------------------------------------------------------
-- Ganchos (una vez: con la opción apagada no hacen nada)
---------------------------------------------------------------------------
function Sales.Install()
  if Sales.hooked or not hooksecurefunc then return end
  Sales.hooked = true
  if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(index) Sales.OnTake(index) end) end
  if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(index) Sales.OnTake(index) end) end
  if TakeInboxItem then hooksecurefunc("TakeInboxItem", function(index) Sales.OnTake(index) end) end
  local AH = C_AuctionHouse
  if AH and AH.PostItem then
    hooksecurefunc(AH, "PostItem", function(location, _, quantity, bid, buyout)
      -- (el precio que recibe PostItem es el de cada objeto, no el del total: GitHub #27)
      OnPost(location, tonumber(quantity) or 1, tonumber(buyout) or tonumber(bid) or 0)
    end)
  end
  if AH and AH.PostCommodity then
    hooksecurefunc(AH, "PostCommodity", function(location, _, quantity, unitPrice) OnPost(location, quantity, unitPrice) end)
  end
  if CreateFrame then
    local f = CreateFrame("Frame")
    f:RegisterEvent("MERCHANT_SHOW")
    f:RegisterEvent("MERCHANT_CLOSED")
    f:RegisterEvent("BAG_UPDATE_DELAYED")
    f:RegisterEvent("PLAYER_MONEY")
    -- (la poda, al entrar: al cargar el archivo aún no hay ES.db y no podaba nunca; revisión de la
    -- versión que solo recoge datos, 24-12)
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(_, event)
      if event == "PLAYER_ENTERING_WORLD" then
        if not Sales.prunedOnce and ES.db then Sales.prunedOnce = true Sales.Prune() Sales.FixDoubles() end
      elseif event == "MERCHANT_SHOW" then Sales.MerchantShow()
      elseif event == "MERCHANT_CLOSED" then Sales.MerchantClosed()
      else Sales.MerchantBags() end
    end)
    Sales.frame = f
  end
end

Sales.Install()
