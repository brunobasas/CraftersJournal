local _, ES = ...

---------------------------------------------------------------------------
-- Diario de oro (openspec add-gold-book): por personaje y día (fecha del PC), el oro
-- que tenía la última vez que se vio ese día y lo ganado (inc) y gastado (out) por
-- categoría. Lo sube la app de Windows (formato en docs/GOLD_FORMATS.md) para un
-- futuro libro de oro con gráficas. Sin ventana en el addon.
--
--   CraftersJournalDB.goldBook = { v = 1, chars = { [ES:CharKey()] = {
--     name, realmKey, class, level,
--     days = { ["AAAA-MM-DD"] = { gold = cobre, inc = { [cat] = cobre }, out = { [cat] = cobre } } },
--     moves = { ... }, old = { ["AAAA-MM-DD"] = texto con los movimientos viejos sumados } } } }
--
-- La categoría sale del contexto, como Accountant Classic: la acción reciente (cobrar
-- el correo, mandar un correo, reparar todo) o la ventana abierta (o cerrada hace un
-- momento). Si nada lo dice, "other": mejor «otro» que un motivo equivocado.
-- Del chat no se escucha nada (en mazmorras sus textos son «secretos», ver
-- Ledger.Readable) ni CHAT_MSG_*: el botín se sabe por LOOT_READY / LOOT_OPENED /
-- LOOT_SLOT_CLEARED recientes (LOOT_GRACE).
-- Se apunta siempre (simplify-addon-options, Bruno 18-12: su opción «Guardar el historial
-- de oro» se quitó; sin ventana en el addon, no había nada que ver al apagarla).
---------------------------------------------------------------------------
local GoldBook = {}
ES.GoldBook = GoldBook

GoldBook.VERSION = 1
GoldBook.ACTION_TTL = 5   -- s que vale una acción (cobrar, mandar, reparar) para el siguiente cambio
GoldBook.WINDOW_GRACE = 2 -- s que una ventana cerrada sigue contando (el dinero llega después)
GoldBook.SPLIT_POST = 10  -- s entre los depósitos de un anuncio que son varias subastas
GoldBook.LOOT_GRACE = 10  -- s que cuenta el botín tras abrirlo o recoger algo (sin LOOT_CLOSED)
-- (gold-history-forever, 26-12) Los días no se borran nunca, ni los personajes que no entran. Los
-- movimientos sueltos, uno a uno, duran esto; después se suman por día en c.old (Archive.lua)
GoldBook.MOVE_DAYS = 90   -- días de movimientos sueltos (el extracto, add-gold-statement)
GoldBook.MAX_MOVES = 5000 -- movimientos sueltos por personaje como mucho
GoldBook.MAX_ALL_MOVES = 20000 -- y de toda la cuenta (el límite del juego al cargar, ver Archive.lua)
GoldBook.MOVES_SLACK = 200 -- los que se pasan del tope antes de compactar (no uno a uno)
GoldBook.COMPACT_STEP = 200 -- movimientos por paso como mucho
GoldBook.CATEGORIES = { "ah", "mail", "vendor", "repair", "trainer", "taxi", "trade", "loot", "quest", "other" }
local VALID = {}
for _, c in ipairs(GoldBook.CATEGORIES) do VALID[c] = true end
GoldBook.VALID = VALID

-- Ventanas: [ventana] = true abierta, o el momento en que se cerró
local windows = {}
-- Acción reciente: { cat =, t = }
local action
local last -- último GetMoney visto (nil: sin referencia aún)
local pending -- el objeto del próximo movimiento (GoldBook.Note): { k, i, n, nm, t }
GoldBook.windows = windows -- (pruebas)

local function Now() return GetTime and GetTime() or time() end

function GoldBook.Enabled()
  return ES.db ~= nil
end

function GoldBook.Day(when)
  local fmt = date or (os and os.date)
  return fmt and fmt("%Y-%m-%d", when or time()) or nil
end

local function Money()
  local m = GetMoney and GetMoney()
  if type(m) == "number" and m >= 0 then return math.floor(m) end
end

-- Lo guardado, con su forma (y lo roto fuera)
function GoldBook.Root()
  local db = ES.db
  if not db then return nil end
  local root = db.goldBook
  if type(root) ~= "table" or root.v ~= GoldBook.VERSION or type(root.chars) ~= "table" then
    root = { v = GoldBook.VERSION, chars = {} }
    db.goldBook = root
  end
  return root
end

-- Una vez (root.lootFix): el dinero de los bichos que el botín automático rápido dejó en «Otros»
-- antes de escuchar LOOT_READY (Bruno 24-12). Solo lo que entró, sin objeto ni persona, de menos de
-- LOOT_FIX_MAX y con botín de verdad a LOOT_FIX_NEAR segundos o menos: pasa a Botín, en su día también
GoldBook.LOOT_FIX_NEAR, GoldBook.LOOT_FIX_MAX = 120, 10000
function GoldBook.FixFastLoot()
  local root = GoldBook.Root()
  if not root or root.lootFix then return 0 end
  root.lootFix = 1
  local fixed = 0
  for _, c in pairs(root.chars) do
    local moves = type(c) == "table" and type(c.moves) == "table" and type(c.days) == "table" and c.moves
    if moves then
      local loots = {}
      for _, m in ipairs(moves) do
        if type(m) == "table" and m.c == "loot" and type(m.t) == "number" then loots[#loots + 1] = m.t end
      end
      for _, m in ipairs(moves) do
        if type(m) == "table" and m.c == "other" and type(m.d) == "number" and m.d > 0 and m.d < GoldBook.LOOT_FIX_MAX
          and not m.i and not m.k and not m.p and type(m.t) == "number" then
          local near = false
          for _, t in ipairs(loots) do
            if math.abs(t - m.t) <= GoldBook.LOOT_FIX_NEAR then near = true break end
          end
          local day = c.days[GoldBook.Day(m.t)]
          local inc = type(day) == "table" and type(day.inc) == "table" and day.inc
          if near and inc and (inc.other or 0) >= m.d then
            inc.other = inc.other - m.d
            if inc.other == 0 then inc.other = nil end
            inc.loot = (inc.loot or 0) + m.d
            m.c = "loot"
            fixed = fixed + 1
          end
        end
      end
    end
  end
  return fixed
end

local function ItemName(itemID)
  local name = ES.GetItemData and select(1, ES:GetItemData(itemID))
  return type(name) == "string" and name:sub(1, 60) or nil
end

-- (gold-log-truth, Bruno 25-12: cuatro objetos vendidos a la vez salían como uno) Cambia los
-- movimientos moves[from..to] por uno por objeto: list = { { itemID, unidades, precio } }. Suman lo
-- mismo al cobre (el redondeo, en el último) y el oro después de cada uno encadena
local function SplitItems(moves, from, to, kind, list)
  local first, total = moves[from], 0
  for k = from, to do total = total + moves[k].d end
  local t, gold, cat, left = moves[to].t, first.g - first.d, first.c, total
  for _ = from, to do table.remove(moves, from) end
  for k, x in ipairs(list) do
    local d = k == #list and left or math.floor(x[2] * x[3] + 0.5)
    left, gold = left - d, gold + d
    table.insert(moves, from + k - 1, { t = t, d = d, c = cat, g = gold, k = kind, i = x[1], n = x[2], nm = ItemName(x[1]) })
  end
end
local function ItemsTotal(list)
  local s = 0
  for _, x in ipairs(list) do s = s + x[2] * x[3] end
  return s
end

-- Un movimiento a su categoría de verdad, también en los totales de su día (el neto no cambia)
local function Recategorize(c, m, cat)
  local day = type(c.days) == "table" and c.days[GoldBook.Day(m.t)]
  local side = m.d > 0 and "inc" or "out"
  local by, v = type(day) == "table" and day[side], math.abs(m.d)
  if type(by) ~= "table" or (by[m.c] or 0) < v then return false end
  by[m.c] = by[m.c] - v
  if by[m.c] == 0 then by[m.c] = nil end
  by[cat] = (by[cat] or 0) + v
  m.c = cat
  return true
end

-- Una vez (root.logFix, gold-log-truth): lo que la 0.80.9 guardó mal, con el libro de ventas (Sales) y
-- las sesiones de farmeo delante. Solo lo que casa exacto; el neto de cada día no cambia:
--   · la venta al vendedor que salió como «Correo» (el buzón se quedó abierto), a Vendedor con su objeto;
--   · varios objetos vendidos a la vez con el nombre de uno, uno por objeto;
--   · las compras de la subasta, con su objeto;
--   · el dinero sin remitente que entró como «Correo» farmeando, a Botín (un correo siempre lo lleva)
function GoldBook.FixLog()
  local root = GoldBook.Root()
  if not root or root.logFix then return 0 end
  root.logFix = 1
  local fixed = 0
  local sales = ES.Sales and ES.Sales.Root and ES.Sales.Root()
  local farm = ES.db.farm
  for key, c in pairs(root.chars) do
    local moves = type(c) == "table" and type(c.moves) == "table" and type(c.days) == "table" and c.moves
    if moves then
      local sold, buys = {}, {} -- sold[segundo] = ventas al vendedor
      local book = sales and sales.chars[key]
      for _, lines in pairs(type(book) == "table" and type(book.days) == "table" and book.days or {}) do
        for _, l in ipairs(type(lines) == "table" and lines or {}) do
          if type(l) == "table" and type(l[1]) == "number" and type(l[3]) == "number" and type(l[4]) == "number" and type(l[5]) == "number" then
            if l[2] == "vsale" then
              sold[l[1]] = sold[l[1]] or {}
              table.insert(sold[l[1]], { l[3], l[4], l[5] })
            elseif l[2] == "buy" then buys[#buys + 1] = l end
          end
        end
      end
      -- Los objetos seguidos de ese segundo (o uno al lado) que suman lo cobrado
      local function Run(m)
        for _, s in ipairs({ 0, 1, -1 }) do
          local list = sold[m.t + s] or {}
          for _, x in ipairs(list) do if math.abs(x[2] * x[3] - m.d) < 1 then return { x } end end
          for a = 1, #list do
            local run, sum = {}, 0
            for b = a, #list do
              run[#run + 1], sum = list[b], sum + list[b][2] * list[b][3]
              if math.abs(sum - m.d) < #run then return run end
              if sum > m.d then break end
            end
          end
        end
      end
      for k = #moves, 1, -1 do
        local m = moves[k]
        if type(m) == "table" and type(m.t) == "number" and type(m.d) == "number" and type(m.g) == "number" and m.d > 0 then
          if m.c == "vendor" and (not m.k or m.k == "vsale") then
            local run = Run(m)
            if run and (#run > 1 or not m.i) then SplitItems(moves, k, k, "vsale", run) fixed = fixed + 1 end
          elseif m.c == "mail" and not m.p and not m.k then
            local run = Run(m)
            if run and Recategorize(c, m, "vendor") then
              SplitItems(moves, k, k, "vsale", run)
              fixed = fixed + 1
            elseif m.d < GoldBook.LOOT_FIX_MAX then
              for _, s in ipairs(type(farm) == "table" and type(farm.sessions) == "table" and farm.sessions or {}) do
                if type(s) == "table" and s.char == key and type(s.started) == "number" and type(s.ended) == "number"
                  and m.t >= s.started and m.t <= s.ended then
                  if Recategorize(c, m, "loot") then fixed = fixed + 1 end
                  break
                end
              end
            end
          end
        end
      end
      table.sort(buys, function(a, b) return a[1] > b[1] end)
      for _, l in ipairs(buys) do
        if GoldBook.NoteBuy(l[3], l[4], l[4] * l[5], l[1], c) then fixed = fixed + 1 end
      end
    end
  end
  return fixed
end

-- Quita lo que no tiene la forma. Por viejo no se quita nada (gold-history-forever)
function GoldBook.Prune()
  local root = GoldBook.Root()
  if not root then return end
  for key, c in pairs(root.chars) do
    local old = type(c) == "table" and type(c.old) == "table" and next(c.old) and c.old
    if type(c) == "table" and not old then c.old = nil end
    if old and type(c.days) ~= "table" then c.days = {} end
    if type(key) ~= "string" or type(c) ~= "table" or type(c.days) ~= "table" then
      root.chars[key] = nil
    else
      for d, day in pairs(c.days) do
        if type(d) == "string" and d:match("^%d%d%d%d%-%d%d%-%d%d$") and type(day) == "table" then
          for _, side in ipairs({ "inc", "out" }) do
            if day[side] ~= nil and type(day[side]) ~= "table" then day[side] = nil end
            for cat, v in pairs(day[side] or {}) do
              if not VALID[cat] or type(v) ~= "number" or v < 0 then day[side][cat] = nil end
            end
          end
          if day.gold ~= nil and (type(day.gold) ~= "number" or day.gold < 0) then day.gold = nil end
          if day.play ~= nil and (type(day.play) ~= "number" or day.play < 0) then day.play = nil end
        else
          c.days[d] = nil
        end
      end
      if c.moves ~= nil then
        if type(c.moves) ~= "table" then c.moves = nil else
          local keep = {}
          for _, m in ipairs(c.moves) do
            if type(m) == "table" and type(m.t) == "number" and type(m.d) == "number" and m.d ~= 0
              and VALID[m.c] and type(m.g) == "number" and m.g >= 0 then keep[#keep + 1] = m end
          end
          c.moves = #keep > 0 and keep or nil
        end
      end
      if not next(c.days) and not c.moves and not old then root.chars[key] = nil end
    end
  end
end

-- Los movimientos viejos, sumados por día (c.old, Archive.lua). Claves de una fila: categoría, tipo,
-- objeto, zona, persona y signo; sumas: cobre, unidades y veces. Un paso: hasta COMPACT_STEP movimientos
-- de un personaje y un día, de más de MOVE_DAYS o que pasan de los topes. Lo que sale de c.moves entra
-- en c.old en el mismo paso: nunca falta ni está dos veces. true si hizo algo
GoldBook.OLD_KEYS, GoldBook.OLD_SUMS = 6, 3
function GoldBook.CompactStep(now)
  local root = GoldBook.Root()
  if not root then return false end
  local since, total = now - GoldBook.MOVE_DAYS * 86400, 0
  local pick, count, oldest
  for _, c in pairs(root.chars) do
    local moves = type(c) == "table" and type(c.moves) == "table" and c.moves
    local first = moves and moves[1]
    if type(first) == "table" and type(first.t) == "number" then
      total = total + #moves
      if not pick and (first.t < since or #moves > GoldBook.MAX_MOVES) then pick, count = c, #moves - GoldBook.MAX_MOVES end
      if not oldest or first.t < oldest.moves[1].t then oldest = c end
    end
  end
  if not pick and total > GoldBook.MAX_ALL_MOVES then pick, count = oldest, total - GoldBook.MAX_ALL_MOVES end
  if not pick then return false end
  local moves, day, adds, n = pick.moves, GoldBook.Day(pick.moves[1].t), {}, 0
  while n < GoldBook.COMPACT_STEP and n < #moves do
    local m = moves[n + 1]
    if type(m) == "table" and type(m.t) == "number" then
      if (m.t >= since and n >= count) or GoldBook.Day(m.t) ~= day then break end
      if type(m.d) == "number" and VALID[m.c] then
        adds[#adds + 1] = { ES.Archive.Key(m.c, m.k, m.i, m.z, m.p, m.d > 0 and "+" or "-"), math.abs(m.d), m.n, tonumber(m.x) or 1 }
      end
    end
    n = n + 1
  end
  local old = type(pick.old) == "table" and pick.old or {}
  local text = ES.Archive.Merge(old[day], GoldBook.OLD_KEYS, GoldBook.OLD_SUMS, adds)
  local size = #moves
  if text ~= "" then old[day], pick.old = text, old end
  for i = 1, size do moves[i] = moves[i + n] end
  return true
end

-- Los movimientos sumados de `from` a `to` (AAAA-MM-DD, incluidos) de los personajes que se miran:
-- fn({ day, key, name, c, k, i, z, p, d (con signo), n, x })
function GoldBook.EachOld(from, to, fn)
  local root = GoldBook.Root()
  for key, c in pairs(GoldBook.Scoped(root and root.chars)) do
    for d, text in pairs(type(c) == "table" and type(c.old) == "table" and c.old or {}) do
      if d >= from and d <= to then
        ES.Archive.Each(text, GoldBook.OLD_KEYS, function(f)
          fn({ day = d, key = key, name = c.name, c = f[1], k = f[2], i = tonumber(f[3]), z = f[4], p = f[5],
            d = f[6] == "-" and -f[7] or f[7], n = f[8], x = f[9] })
        end)
      end
    end
  end
end

-- El personaje de ahora (y su ficha al día), o nil si el juego aún no da el GUID
local function Char()
  local key = ES.CharKey and ES:CharKey()
  local root = key and GoldBook.Root()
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
  local _, class = UnitClass and UnitClass("player")
  if type(class) == "string" and class ~= "" then c.class = class end
  local level = UnitLevel and UnitLevel("player")
  if type(level) == "number" and level > 0 then c.level = level end
  return c
end

local function Today(c)
  local d = GoldBook.Day()
  if not d then return nil end
  local day = c.days[d]
  if type(day) ~= "table" then
    day = {}
    c.days[d] = day
    if GoldBook.prunedFor ~= d then GoldBook.prunedFor = d GoldBook.Prune() ES.Archive.Start(ES.Archive.START_DELAY) end
  end
  return day
end

-- ¿Ventana abierta, o cerrada hace un momento? Con `now`, solo abierta de verdad
local function Open(w, now)
  local s = windows[w]
  if s == true then return true end
  if now then return false end
  local grace = w == "loot" and GoldBook.LOOT_GRACE or GoldBook.WINDOW_GRACE
  return type(s) == "number" and Now() - s <= grace
end

-- La categoría de un cambio de dinero (delta > 0 entra, < 0 sale)
-- Reparar, el instructor y los vuelos solo cuestan: dinero que entra con ellos abiertos (o
-- justo tras reparar) es de otra cosa (Bruno vio «ganado en reparaciones» en Mi oro, 23-12)
local OUT_ONLY = { repair = true, trainer = true, taxi = true }
GoldBook.OUT_ONLY = OUT_ONLY

local WINDOW_ORDER = { "trade", "ah", "taxi", "trainer", "mail", "merchant", "quest", "loot" }
function GoldBook.Category(delta)
  local fits = function(cat) return not (delta > 0 and OUT_ONLY[cat]) end
  if action and Now() - action.t <= GoldBook.ACTION_TTL and fits(action.cat) then return action.cat end
  local function As(w)
    if w == "merchant" then return (delta < 0 and InRepairMode and InRepairMode()) and "repair" or "vendor" end
    return w
  end
  -- Primero las ventanas abiertas ahora, en su orden
  for _, w in ipairs(WINDOW_ORDER) do
    if Open(w, true) and fits(As(w)) then return As(w) end
  end
  -- Si no, la cerrada (o el botín, la misión) más reciente: el botín de justo después de cerrar el comercio
  -- es botín, no comercio (auditoría al azar, 24-12)
  local best, bestT
  for _, w in ipairs(WINDOW_ORDER) do
    local s = windows[w]
    if type(s) == "number" and Open(w) and fits(As(w)) and (not bestT or s > bestT) then best, bestT = w, s end
  end
  return best and As(best) or "other"
end

-- Apunta el dinero de ahora (al entrar: sin delta)
function GoldBook.Record(baseline)
  if not GoldBook.Enabled() then last = nil return end
  local m = Money()
  if not m then return end
  local c = Char()
  if not c then return end
  local day = Today(c)
  if not day then return end
  if not baseline and last then
    local delta = m - last
    if delta ~= 0 then
      local cat = GoldBook.Category(delta)
      local mail = (cat == "mail" or cat == "ah") and GoldBook.MatchMail(delta) or nil
      if mail then cat = mail.cat end
      local sales = GoldBook.TakeMailSales(delta)
      if sales then cat = "ah" end
      local side = delta > 0 and "inc" or "out"
      day[side] = type(day[side]) == "table" and day[side] or {}
      day[side][cat] = (day[side][cat] or 0) + math.abs(delta)
      local person = (mail and mail.p) or (action and action.cat == cat and action.p) or (cat == "trade" and GoldBook.tradeWith) or nil
      GoldBook.AddMove(c, delta, cat, m, person, sales)
      -- (la acción solo vale para el primer cambio que es suyo: lo que entra justo tras reparar no la gasta)
      if action and action.cat == cat then action = nil end
    end
  end
  day.gold = m
  last = m
end

-- Un movimiento suelto para el extracto (add-gold-statement), con el objeto que dijo GoldBook.Note
local IN_KINDS = { sale = true, vsale = true }
local OUT_KINDS = { post = true, vbuy = true }
-- (y de la categoría que le toca: un depósito justo tras reparar no es la reparación)
local KIND_CATS = { sale = { ah = true, mail = true }, post = { ah = true }, vsale = { vendor = true }, vbuy = { vendor = true } }
local function Fits(note, delta, cat)
  return ((delta > 0 and IN_KINDS[note.k]) or (delta < 0 and OUT_KINDS[note.k])) and KIND_CATS[note.k][cat] == true
end
local function Stamp(m, note) m.k, m.i, m.n, m.nm = note.k, note.i, note.n, note.nm end

-- Dónde y con quién (Bruno 24-12, Ganado/Gastado agrupados): la zona del botín y de las misiones
-- (z) y la persona del correo y del comercio (p). El botín y las misiones seguidos de la misma zona
-- y día se suman en un solo movimiento con sus veces (x): un contador, no una fila por bicho
local ZONED = { loot = true, quest = true }
GoldBook.ZONED = ZONED
local function Zone()
  local z = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText())
  if type(z) == "string" and z ~= "" then return z:sub(1, 60) end
end
GoldBook.Zone = Zone

-- sales: las ventas del correo que trae (GoldBook.TakeMailSales)
function GoldBook.AddMove(c, delta, cat, gold, person, sales)
  if type(c.moves) ~= "table" then c.moves = {} end
  local now = time()
  local zone = ZONED[cat] and Zone() or nil
  local prev = c.moves[#c.moves]
  if zone and type(prev) == "table" and prev.c == cat and prev.z == zone and not prev.i and not prev.k
    and type(prev.d) == "number" and (prev.d > 0) == (delta > 0) and type(prev.t) == "number"
    and GoldBook.Day(prev.t) == GoldBook.Day(now) then
    prev.d, prev.g, prev.t, prev.x = prev.d + delta, gold, now, (tonumber(prev.x) or 1) + 1
    return prev
  end
  local m = { t = now, d = delta, c = cat, g = gold, z = zone }
  -- (gold-details, 27-12: poner 3 objetos a la vez son 3 subastas y 3 depósitos iguales, uno detrás de otro)
  local s = GoldBook.splitPost
  if s and s.left > 0 and cat == "ah" and delta == s.m.d and Now() - s.t <= GoldBook.SPLIT_POST then
    s.m.n, s.left, s.t = 1, s.left - 1, Now()
    Stamp(m, { k = "post", i = s.m.i, n = 1, nm = s.m.nm })
    c.moves[#c.moves + 1] = m
    return m
  end
  if type(person) == "string" and person ~= "" then m.p = person:sub(1, 40) end
  if sales then
    if pending and pending.k == "sale" then pending = nil end
    c.moves[#c.moves + 1] = m
    SplitItems(c.moves, #c.moves, #c.moves, "sale", sales)
    if #c.moves > GoldBook.MAX_MOVES + GoldBook.MOVES_SLACK then ES.Archive.Start() end
    return c.moves[#c.moves]
  end
  if pending and not pending.list and Now() - pending.t <= GoldBook.ACTION_TTL and Fits(pending, delta, cat) then
    Stamp(m, pending)
    if m.k == "post" and (m.n or 0) > 1 then GoldBook.splitPost = { m = m, left = m.n - 1, t = Now() } end
    pending = nil
  end
  c.moves[#c.moves + 1] = m
  if pending and pending.list and not m.i and Now() - pending.t <= GoldBook.ACTION_TTL and Fits(pending, delta, cat)
    and math.abs(ItemsTotal(pending.list) - delta) <= #pending.list then
    SplitItems(c.moves, #c.moves, #c.moves, pending.k, pending.list)
    pending = nil
  end
  if #c.moves > GoldBook.MAX_MOVES + GoldBook.MOVES_SLACK then ES.Archive.Start() end
  return c.moves[#c.moves]
end

local function MyChar()
  local key = ES.CharKey and ES:CharKey()
  local root = key and GoldBook.Root()
  local c = root and root.chars[key]
  return type(c) == "table" and type(c.moves) == "table" and c or nil
end

-- Una venta de la AH que se está cobrando del correo (Sales.OnTake): cuánto trae su correo, con el depósito. Al
-- recogerlo todo de golpe el juego junta el dinero de varios (Bruno 28-12: tres túnicas en dos cobros, y una
-- quedó sin nombre)
function GoldBook.MailSale(itemID, units, money)
  local q = GoldBook.mailSales or {}
  GoldBook.mailSales = q
  q[#q + 1] = { i = itemID, n = units, money = money, t = Now() }
  while #q > 60 do table.remove(q, 1) end
end
-- Las ventas del correo que suman `delta`, una o varias seguidas (y las quita): { { itemID, unidades, precio } }, un
-- objeto por fila, o nil
function GoldBook.TakeMailSales(delta)
  local q = GoldBook.mailSales
  if not q or delta <= 0 then return nil end
  for k = #q, 1, -1 do if Now() - q[k].t > 30 then table.remove(q, k) end end
  local from, to
  for size = 1, #q do
    for k = 1, #q - size + 1 do
      local sum = 0
      for j = k, k + size - 1 do sum = sum + q[j].money end
      if sum == delta then from, to = k, k + size - 1 break end
    end
    if from then break end
  end
  if not from then return nil end
  local list, by = {}, {}
  for _ = from, to do
    local x = table.remove(q, from)
    local e = by[x.i]
    if not e then
      e = { x.i, 0, 0 }
      by[x.i], list[#list + 1] = e, e
    end
    e[2], e[3] = e[2] + x.n, e[3] + x.money
  end
  for _, e in ipairs(list) do e[3] = e[3] / e[2] end
  return list
end

-- Varios objetos vendidos al vendedor en un mismo aviso (Sales): list = { { itemID, unidades, precio } }.
-- Los últimos movimientos sin objeto que suman lo cobrado, o el siguiente si el dinero no ha llegado
function GoldBook.NoteMany(kind, list)
  if kind ~= "vsale" then return end
  local c = MyChar()
  local moves, want, got = c and c.moves or {}, ItemsTotal(list), 0
  for k = #moves, math.max(1, #moves - 19), -1 do
    local m = moves[k]
    if m.i or m.c ~= "vendor" or m.d <= 0 or time() - m.t > 3 then break end
    got = got + m.d
    if math.abs(got - want) <= #list then SplitItems(moves, k, #moves, kind, list) return end
    if got > want then break end
  end
  pending = { k = kind, list = list, t = Now() }
end

-- Lo comprado en la subasta, al recogerlo del correo: el pago de ese importe exacto dice su objeto
-- (el más reciente de antes de que llegara el correo, t)
function GoldBook.NoteBuy(itemID, units, total, t, c)
  c = c or MyChar()
  local moves = c and c.moves or {}
  for k = #moves, 1, -1 do
    local m = moves[k]
    if type(m) == "table" and m.c == "ah" and m.d == -total and not m.i and not m.k and m.t <= t + 120 then
      Stamp(m, { k = "buy", i = itemID, n = units, nm = ItemName(itemID) })
      return true
    end
  end
  return false
end

-- Sales.Add dice qué objeto va con el dinero: al último movimiento si es de hace un momento y sin
-- objeto (el vendedor avisa a veces después del dinero); si no, al siguiente (el correo y el
-- depósito avisan antes)
-- unit (vendedor): el precio de una unidad. Una compra o venta que junta varios cobros seguidos
-- (Bruno 24-12, galletas: dos compras de 10 en un segundo) reparte sus unidades entre esos
-- movimientos por lo que costó cada uno
function GoldBook.Note(kind, itemID, units, unit)
  if not (IN_KINDS[kind] or OUT_KINDS[kind]) or type(itemID) ~= "number" then return end
  local note = { k = kind, i = itemID, n = units, nm = ItemName(itemID), t = Now() }
  local key = ES.CharKey and ES:CharKey()
  local root = key and GoldBook.Root()
  local c = root and root.chars[key]
  local moves = c and type(c.moves) == "table" and c.moves
  local mv = moves and moves[#moves]
  -- (hacia atrás solo lo del vendedor: el depósito y el correo avisan antes del dinero, y un anuncio justo
  -- tras una compra en la subasta marcaba la compra como depósito; auditoría al azar, 24-12)
  local back = kind == "vbuy" or kind == "vsale"
  -- (gold-log-truth: el importe exacto de una venta al vendedor que cayó en otra ventana es del vendedor)
  if back and mv and mv.c ~= "vendor" and not mv.i and not mv.k and not mv.p and not mv.x and time() - mv.t <= 2
    and type(units) == "number" and unit and mv.d == (kind == "vsale" and 1 or -1) * math.floor(units * unit + 0.5) then
    Recategorize(c, mv, "vendor")
    mv.z = nil
  end
  if back and mv and not mv.i and time() - mv.t <= 2 and Fits(note, mv.d, mv.c) then
    if unit and unit > 0 and type(units) == "number" then
      -- los movimientos sin objeto de hace un momento, del más nuevo hacia atrás, hasta sumar las unidades
      local picked, left = {}, units
      for k = #moves, math.max(1, #moves - 9), -1 do
        local m = moves[k]
        if left <= 0 or type(m) ~= "table" or m.i or time() - (m.t or 0) > 3 or not Fits(note, m.d, m.c) then break end
        local n = math.floor(math.abs(m.d) / unit + 0.5)
        if n < 1 or math.abs(n * unit - math.abs(m.d)) > 1 then break end
        picked[#picked + 1] = { m, n }
        left = left - n
      end
      if left == 0 and #picked > 1 then
        for _, x in ipairs(picked) do
          Stamp(x[1], note)
          x[1].n = x[2]
        end
        return
      end
    end
    Stamp(mv, note)
    return
  end
  pending = note
end

-- El depósito que pagaste por unidad en el último anuncio tuyo de un objeto antes de `when` (una subasta dura 48 h
-- como mucho), o nil. Para lo caducado de un lote (Earn.TallyBack)
function GoldBook.DepositOf(itemID, when)
  local root = GoldBook.Root()
  local c = root and root.chars[ES.CharKey and ES:CharKey() or ""]
  local moves = type(c) == "table" and type(c.moves) == "table" and c.moves or {}
  for k = #moves, 1, -1 do
    local m = moves[k]
    if type(m) == "table" and type(m.t) == "number" and m.t <= when + 600 then
      if m.t < when - 3 * 86400 then return nil end
      if m.k == "post" and m.i == itemID and type(m.d) == "number" and m.d < 0 and type(m.n) == "number" and m.n > 0 then
        -- (de antes de splitPost: los demás depósitos del anuncio, sueltos detrás)
        local times = 1
        for j = k + 1, math.min(#moves, k + m.n - 1) do
          local x = moves[j]
          if type(x) ~= "table" or x.d ~= m.d or x.c ~= "ah" or x.i or x.t - m.t > GoldBook.SPLIT_POST * m.n then break end
          times = times + 1
        end
        return -m.d * times / m.n
      end
    end
  end
end

-- Una acción con su categoría (el siguiente cambio de dinero es de ella)
function GoldBook.Action(cat, person)
  if VALID[cat] then action = { cat = cat, t = Now(), p = type(person) == "string" and person or nil } end
end

-- Se cobra el correo i: con factura de la AH (venta, compra ganada, puja devuelta) es
-- "ah"; si no, "mail" (con quién lo manda). La factura se lee antes de que el servidor borre el correo
function GoldBook.OnTakeMail(index)
  if not GoldBook.Enabled() then return end
  local cat, sender = "mail", nil
  if GetInboxInvoiceInfo and type(index) == "number" then
    local ok, invoiceType = pcall(GetInboxInvoiceInfo, index)
    if ok and type(invoiceType) == "string" and invoiceType ~= "" then cat = "ah" end
  end
  local money
  if GetInboxHeaderInfo and type(index) == "number" then
    local ok, _, _, from, _, amount = pcall(GetInboxHeaderInfo, index)
    if ok and cat == "mail" and type(from) == "string" then sender = from end
    if ok then money = tonumber(amount) end
  end
  GoldBook.Action(cat, sender)
  -- (abrir todo el buzón de golpe: el dinero de un correo llega cuando ya se pidió el siguiente;
  -- cada uno espera en la cola con lo que trae y el dinero que llega se casa con el suyo)
  if money and money > 0 then
    local q = GoldBook.mailQueue or {}
    GoldBook.mailQueue = q
    q[#q + 1] = { money = money, cat = cat, p = sender, t = Now() }
    while #q > 20 do table.remove(q, 1) end
  end
end

-- El correo de la cola que trae exactamente `delta` (y lo quita), o nil
function GoldBook.MatchMail(delta)
  local q = GoldBook.mailQueue
  if not q or delta <= 0 then return nil end
  for k, x in ipairs(q) do
    if Now() - x.t > 30 then
      -- (viejo: fuera, y se mira el siguiente)
    elseif x.money == delta then
      table.remove(q, k)
      return x
    end
  end
  for k = #q, 1, -1 do if Now() - q[k].t > 30 then table.remove(q, k) end end
  return nil
end

-- Los ganchos (una vez: hooksecurefunc no se quita; con la opción apagada no hacen nada)
function GoldBook.Install()
  if GoldBook.hooked or not hooksecurefunc then return end
  GoldBook.hooked = true
  if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(i) GoldBook.OnTakeMail(i) end) end
  if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(i) GoldBook.OnTakeMail(i) end) end
  if SendMail then hooksecurefunc("SendMail", function(to) GoldBook.Action("mail", to) end) end
  if RepairAllItems then hooksecurefunc("RepairAllItems", function() GoldBook.Action("repair") end) end
end

---------------------------------------------------------------------------
-- Resumen para la pestaña Mi oro (add-gold-tab). Las mismas cuentas que Mi oro de la web
-- (server/src/gold/report.ts, buildGoldReport), para que las cifras cuadren al cobre:
--   · el oro de un día es la suma del último conocido de cada personaje (arrastra los días
--     que no juega); un personaje cuenta desde su primer día;
--   · un personaje renombrado es el mismo (la clave es «nombre-GUID»: manda el GUID);
--   · el correo entre tus personajes sale neto cada día (lo que manda uno lo cobra otro).
---------------------------------------------------------------------------

-- Días desde el 1-1-1970 de "AAAA-MM-DD" (calendario civil, sin depender de time()/date())
local function DayNumber(d)
  local y, m, dd = d:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  y, m, dd = tonumber(y), tonumber(m), tonumber(dd)
  if not y then return nil end
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = math.floor((153 * mp + 2) / 5) + dd - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

local function DayString(n)
  n = n + 719468
  local era = math.floor(n / 146097)
  local doe = n - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  if m <= 2 then y = y + 1 end
  return string.format("%04d-%02d-%02d", y, m, d)
end

-- "AAAA-MM-DD" ± n días
function GoldBook.AddDays(day, n)
  local k = DayNumber(day)
  return k and DayString(k + n) or nil
end

-- Día de la semana de "AAAA-MM-DD" como wday de date("*t"): 1 = domingo
function GoldBook.WeekDay(day)
  local k = DayNumber(day)
  return k and (k + 4) % 7 + 1 or nil
end

local function Sum(m)
  local s = 0
  for _, v in pairs(m or {}) do s = s + v end
  return s
end

-- Toda la cuenta o solo este personaje (Bruno 24-12: «que se pueda cambiar con un solo clic»; se
-- recuerda en ES.db.goldScope = "char"). Los personajes que cuentan de una tabla de personajes
-- (la de GoldBook o la de Sales): todos, o solo los de tu GUID (un renombrado es el mismo)
function GoldBook.Scope()
  return (ES.db and ES.db.goldScope == "char") and "char" or "account"
end
function GoldBook.SetScope(scope)
  if ES.db then ES.db.goldScope = scope == "char" and "char" or nil end
end
function GoldBook.Scoped(chars)
  if type(chars) ~= "table" then return {} end
  if GoldBook.Scope() ~= "char" then return chars end
  local key = ES.CharKey and ES:CharKey()
  local me = key and (key:match("^[^-]+%-(.+)$") or key)
  local out = {}
  for k, c in pairs(chars) do
    if type(k) == "string" and me and (k:match("^[^-]+%-(.+)$") or k) == me then out[k] = c end
  end
  return out
end

-- Una pintada de Mi oro pide el mismo informe muchas veces: dentro de Memo(fn), cada uno se calcula una
local memo
function GoldBook.Memo(fn)
  if memo then return fn() end
  memo = {}
  local ok, err = pcall(fn)
  memo = nil
  if not ok then error(err, 0) end
end

-- El informe de `from` a `to` (los dos incluidos):
--   { start, finish, change, added, days = { { day, total, inc, out, incBy = {cat=}, outBy = {cat=} } } }
-- start: el oro al final del día anterior a `from` (personajes que ya existían)
-- added: el oro que ya tenían los que se apuntan por primera vez en esos días (como `added` en la web): no
-- es un cambio, y sin restarlo todo tu oro salía como ganado con menos historial que el periodo
local function BuildReport(from, to)
  local root = GoldBook.Root()
  local nFrom, nTo = DayNumber(from), DayNumber(to)
  if not (root and nFrom and nTo) or nFrom > nTo then return nil end
  -- Las filas de cada personaje (por GUID), con su día y la clave para ordenar los renombres
  local byChar, lastOfKey = {}, {}
  for key, c in pairs(GoldBook.Scoped(root.chars)) do
    if type(c) == "table" and type(c.days) == "table" then
      local id = type(key) == "string" and key:match("^[^-]+%-(.+)$") or key
      local list = byChar[id] or {}
      byChar[id] = list
      for d, day in pairs(c.days) do
        if type(day) == "table" and type(day.gold) == "number" and d <= to then
          list[#list + 1] = { day = d, gold = day.gold, inc = day.inc or {}, out = day.out or {}, key = key }
          if (lastOfKey[key] or "") < d then lastOfKey[key] = d end
        end
      end
    end
  end
  local days, index = {}, {}
  for k = nFrom, nTo do
    local line = { day = DayString(k), total = 0, inc = 0, out = 0, incBy = {}, outBy = {} }
    days[#days + 1], index[line.day] = line, line
  end
  local start, added = 0, 0
  for _, list in pairs(byChar) do
    -- (el mismo día con dos nombres: antes la del nombre que se dejó, como la web)
    table.sort(list, function(a, b)
      if a.day ~= b.day then return a.day < b.day end
      return (lastOfKey[a.key] or "") < (lastOfKey[b.key] or "")
    end)
    local before
    for _, r in ipairs(list) do
      if r.day < from then
        before = r.gold
      else
        local line = index[r.day]
        for cat, v in pairs(r.inc) do line.incBy[cat] = (line.incBy[cat] or 0) + v end
        for cat, v in pairs(r.out) do line.outBy[cat] = (line.outBy[cat] or 0) + v end
      end
    end
    if before then
      start = start + before
    elseif list[1] then
      local had = list[1].gold - Sum(list[1].inc) + Sum(list[1].out)
      added = added + had
      index[list[1].day].added = (index[list[1].day].added or 0) + had
    end
    local i, bal = 1, before
    for _, line in ipairs(days) do
      while list[i] and list[i].day <= line.day do bal = list[i].gold i = i + 1 end
      if bal then line.total = line.total + bal end
    end
  end
  for _, line in ipairs(days) do
    local m = math.min(line.incBy.mail or 0, line.outBy.mail or 0)
    if m > 0 then
      line.incBy.mail = line.incBy.mail - m
      line.outBy.mail = line.outBy.mail - m
      if line.incBy.mail == 0 then line.incBy.mail = nil end
      if line.outBy.mail == 0 then line.outBy.mail = nil end
    end
    line.inc, line.out = Sum(line.incBy), Sum(line.outBy)
  end
  local finish = days[#days].total
  return { from = from, to = to, start = start, finish = finish, change = finish - start - added, added = added, days = days }
end
function GoldBook.Report(from, to)
  if not memo then return BuildReport(from, to) end
  local key = tostring(from) .. "|" .. tostring(to)
  if memo[key] == nil then memo[key] = BuildReport(from, to) or false end
  return memo[key] or nil
end

-- Lo de la pestaña: el oro ahora, lo de hoy, lo de 7 días y los 7 días (el último, hoy)
function GoldBook.Summary(today)
  today = today or GoldBook.Day()
  local week = today and GoldBook.Report(GoldBook.AddDays(today, -6), today)
  if not week then return nil end
  local prev = week.start
  for _, line in ipairs(week.days) do
    line.change = line.total - prev - (line.added or 0)
    prev = line.total
  end
  local any = false
  for _, line in ipairs(week.days) do if line.total ~= 0 or line.inc ~= 0 or line.out ~= 0 then any = true end end
  return { now = week.finish, today = week.days[#week.days].change, week = week.change, days = week.days, any = any or week.start ~= 0 }
end

GoldBook.DayNumber = DayNumber

---------------------------------------------------------------------------
-- Extracto (add-gold-statement, Bruno 24-12: «como una cuenta corriente… tenemos que auditar
-- si funciona bien»): los últimos `n` movimientos de todos tus personajes, del más nuevo al
-- más viejo: { t, key, name, d, c, k, i, n, nm, g, balance, gap }.
--   · balance: el oro de la cuenta tras el movimiento (el último oro de cada personaje, sumado);
--   · si el oro de un personaje no casa con el de su movimiento anterior (otro PC, sin el
--     addon...), antes va una fila gap = true con la diferencia: el saldo siempre cuadra;
--   · un personaje renombrado es el mismo (manda el GUID), como en Report.
-- El último saldo es el oro de ahora de Summary (el último oro de cada personaje)
---------------------------------------------------------------------------
function GoldBook.Statement(n)
  local root = GoldBook.Root()
  if not root then return {} end
  local byId = {}
  for key, c in pairs(GoldBook.Scoped(root.chars)) do
    if type(key) == "string" and type(c) == "table" then
      local id = key:match("^[^-]+%-(.+)$") or key
      local p = byId[id] or { moves = {} }
      byId[id] = p
      for d, day in pairs(type(c.days) == "table" and c.days or {}) do
        if type(day) == "table" and type(day.gold) == "number" and (not p.lastDay or d > p.lastDay) then
          p.lastDay, p.endGold, p.name = d, day.gold, c.name
        end
      end
      for i, m in ipairs(type(c.moves) == "table" and c.moves or {}) do
        if type(m) == "table" and type(m.t) == "number" and type(m.d) == "number" and type(m.g) == "number" then
          p.moves[#p.moves + 1] = { m = m, key = key, name = c.name, seq = i }
        end
      end
      p.name = p.name or c.name
    end
  end
  -- (rendimiento, Bruno 24-12: los movimientos ya se guardan en orden; solo se ordena si no lo
  -- están, y los personajes se mezclan sin volver a ordenar todo)
  local function Before(a, b)
    if a.m.t ~= b.m.t then return a.m.t < b.m.t end
    if a.id ~= b.id then return a.id < b.id end
    return a.seq < b.seq
  end
  local known, total, lists = {}, 0, {}
  for id, p in pairs(byId) do
    for _, x in ipairs(p.moves) do x.id = id end
    local sorted = true
    for k = 2, #p.moves do if Before(p.moves[k], p.moves[k - 1]) then sorted = false break end end
    if not sorted then table.sort(p.moves, Before) end
    local first = p.moves[1]
    known[id] = first and (first.m.g - first.m.d) or p.endGold or 0
    total = total + known[id]
    if #p.moves > 0 then lists[#lists + 1] = { list = p.moves, at = 1 } end
  end
  local all = {}
  while #lists > 0 do
    local best = 1
    for k = 2, #lists do
      if Before(lists[k].list[lists[k].at], lists[best].list[lists[best].at]) then best = k end
    end
    local l = lists[best]
    all[#all + 1] = l.list[l.at]
    l.at = l.at + 1
    if l.at > #l.list then table.remove(lists, best) end
  end
  local out = {}
  local function Push(row) out[#out + 1] = row end
  for _, x in ipairs(all) do
    local m = x.m
    local before = m.g - m.d
    if before ~= known[x.id] then
      total = total + before - known[x.id]
      Push({ t = m.t, key = x.key, name = x.name, d = before - known[x.id], c = "other", g = before, balance = total, gap = true })
      known[x.id] = before
    end
    total = total + m.d
    known[x.id] = m.g
    Push({ t = m.t, key = x.key, name = x.name, d = m.d, c = m.c, k = m.k, i = m.i, n = m.n, nm = m.nm, z = m.z, p = m.p, x = m.x, g = m.g, balance = total })
  end
  local ordered = #out
  -- (lo que cambió después del último movimiento sin apuntarse: al entrar desde otro PC)
  for id, p in pairs(byId) do
    local last = p.moves[#p.moves]
    if last and p.endGold and p.endGold ~= known[id] then
      total = total + p.endGold - known[id]
      Push({ t = last.m.t + 1, key = last.key, name = p.name, d = p.endGold - known[id], c = "other", g = p.endGold, balance = total, gap = true })
      known[id] = p.endGold
    end
  end
  -- (con la misma hora, el orden de llegada al revés: el saldo de arriba es el último)
  for i, r in ipairs(out) do r.seq = i end
  if ordered == #out then
    -- (ya van de más viejo a más nuevo: basta darles la vuelta)
    for i = 1, math.floor(#out / 2) do out[i], out[#out + 1 - i] = out[#out + 1 - i], out[i] end
  else
    table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.seq > b.seq end)
  end
  local n0 = n or #out
  local res = {}
  for i = 1, math.min(n0, #out) do res[i] = out[i] end
  return res
end

-- El oro de ahora, al cobre (Bruno 24-12: «tiene que coincidir exactamente con el de la bolsa»):
-- { mine = GetMoney() del personaje conectado, account = el último oro guardado de cada personaje
-- (por GUID: un renombrado es el mismo) con el del conectado en vivo, chars = cuántos personajes,
-- list = { { name, class, gold, me } } de más a menos }
function GoldBook.Live()
  local mine = GetMoney and GetMoney() or 0
  local root = GoldBook.Root()
  local key = ES.CharKey and ES:CharKey()
  local meId = key and (key:match("^[^-]+%-(.+)$") or key)
  local last = {}
  for k, c in pairs(GoldBook.Scoped(root and root.chars)) do
    if type(k) == "string" and type(c) == "table" then
      local id = k:match("^[^-]+%-(.+)$") or k
      for d, day in pairs(type(c.days) == "table" and c.days or {}) do
        if type(day) == "table" and type(day.gold) == "number" and (not last[id] or d > last[id].d) then
          last[id] = { d = d, gold = day.gold, name = c.name, class = c.class }
        end
      end
    end
  end
  if meId then
    local me = last[meId] or {}
    last[meId] = { d = "~", gold = mine, name = (UnitName and UnitName("player")) or me.name,
      class = (UnitClass and select(2, UnitClass("player"))) or me.class, me = true }
  end
  local account, list = 0, {}
  for _, v in pairs(last) do
    account = account + v.gold
    list[#list + 1] = { name = v.name or "?", class = v.class, gold = v.gold, me = v.me == true }
  end
  table.sort(list, function(a, b) if a.gold ~= b.gold then return a.gold > b.gold end return a.name < b.name end)
  return { mine = mine, account = account, chars = #list, list = list }
end

-- Las cifras de las tarjetas de Mi oro: lo ganado y gastado de `days` días por categoría y los
-- movimientos (sin las filas sin apuntar). { inc, out, incBy, outBy, change, moves }
function GoldBook.Totals(today, days)
  today = today or GoldBook.Day()
  local r = today and GoldBook.Report(GoldBook.AddDays(today, -(days - 1)), today)
  if not r then return nil end
  local t = { inc = 0, out = 0, incBy = {}, outBy = {}, change = r.change, moves = 0, span = 1 }
  for i, d in ipairs(r.days) do
    -- (span: los días desde el primero con algo apuntado; con menos historial que el periodo, menos)
    if t.span == 1 and (d.total > 0 or d.inc + d.out > 0) then t.span = #r.days - i + 1 end
    t.inc, t.out = t.inc + d.inc, t.out + d.out
    for cat, v in pairs(d.incBy) do t.incBy[cat] = (t.incBy[cat] or 0) + v end
    for cat, v in pairs(d.outBy) do t.outBy[cat] = (t.outBy[cat] or 0) + v end
  end
  -- El oro que te mandas entre tus personajes no es ni ganado ni gastado: lo enviado y lo cobrado
  -- por correo se compensa en todo el periodo (aunque llegue otro día)
  local m = math.min(t.incBy.mail or 0, t.outBy.mail or 0)
  if m > 0 then
    t.incBy.mail, t.outBy.mail = t.incBy.mail - m, t.outBy.mail - m
    if t.incBy.mail == 0 then t.incBy.mail = nil end
    if t.outBy.mail == 0 then t.outBy.mail = nil end
    t.inc, t.out = t.inc - m, t.out - m
  end
  local since = r.days[1] and r.days[1].day
  local root = GoldBook.Root()
  -- (el día de cada cuarto de hora, una vez: date() por movimiento era lo más lento de Mi oro; los
  -- husos horarios van de 15 en 15 minutos)
  local dayOfHour = {}
  for _, c in pairs(GoldBook.Scoped(root and root.chars)) do
    for _, m in ipairs(type(c) == "table" and type(c.moves) == "table" and c.moves or {}) do
      if type(m) == "table" and type(m.t) == "number" and since then
        local h = math.floor(m.t / 900)
        local d = dayOfHour[h]
        if not d then d = GoldBook.Day(m.t) or "" dayOfHour[h] = d end
        if d >= since then t.moves = t.moves + 1 end
      end
    end
  end
  return t
end

---------------------------------------------------------------------------
-- Tiempo jugado (Mi oro: oro por hora jugada). days[d].play = segundos jugados ese día con ese
-- personaje: se suma cada minuto y al salir; un salto de más de 3 minutos (el PC dormido, una
-- pantalla de carga larga) no cuenta
---------------------------------------------------------------------------
GoldBook.PLAY_TICK = 60
local playAt
function GoldBook.TickPlay(now)
  now = now or time()
  if not GoldBook.Enabled() then playAt = nil return end
  if playAt then
    local s = now - playAt
    if s > 0 and s <= GoldBook.PLAY_TICK * 3 then
      local c = Char()
      local day = c and Today(c)
      if day then day.play = (tonumber(day.play) or 0) + s end
    end
  end
  playAt = now
end

-- Segundos jugados en la cuenta desde `from` hasta `to` (AAAA-MM-DD, incluidos)
function GoldBook.PlaySeconds(from, to)
  local root = GoldBook.Root()
  local total = 0
  for _, c in pairs(GoldBook.Scoped(root and root.chars)) do
    for d, day in pairs(type(c) == "table" and type(c.days) == "table" and c.days or {}) do
      if type(day) == "table" and type(day.play) == "number" and d >= from and d <= to then total = total + day.play end
    end
  end
  return total
end
-- Para pruebas: olvida lo de la sesión
function GoldBook.Reset()
  for k in pairs(windows) do windows[k] = nil end
  action, last, pending, playAt = nil, nil, nil, nil
  GoldBook.tradeWith, GoldBook.mailQueue, GoldBook.mailSales = nil, nil, nil
  GoldBook.prunedFor = nil
end

local OPEN = {
  MERCHANT_SHOW = "merchant", TRAINER_SHOW = "trainer", TAXIMAP_OPENED = "taxi", TRADE_SHOW = "trade",
  MAIL_SHOW = "mail", AUCTION_HOUSE_SHOW = "ah", QUEST_COMPLETE = "quest",
}
local CLOSE = {
  MERCHANT_CLOSED = "merchant", TRAINER_CLOSED = "trainer", TAXIMAP_CLOSED = "taxi", TRADE_CLOSED = "trade",
  MAIL_CLOSED = "mail", AUCTION_HOUSE_CLOSED = "ah", QUEST_FINISHED = "quest",
  -- (sin ventana que se cierre: cuentan como recién cerradas)
  LOOT_OPENED = "loot", LOOT_SLOT_CLEARED = "loot", QUEST_TURNED_IN = "quest",
  -- (el botín automático rápido coge el dinero en LOOT_READY, antes de LOOT_OPENED: el dinero de los
  -- bichos salía en «Otros», 196 de 336 movimientos en los datos de Bruno del 24-12)
  LOOT_READY = "loot",
}
GoldBook.OPEN, GoldBook.CLOSE = OPEN, CLOSE

-- (gold-log-truth, Bruno 25-12) El juego no siempre avisa de que una ventana se cerró: con el buzón
-- «abierto», el dinero de los bichos de Zul'Farrak y una venta salían como Correo. Abrir otra, despojar a
-- una criatura o una pantalla de carga las cierra, sin la gracia de recién cerrada. El comercio con otro
-- jugador sí está abierto a la vez que otras
local function CloseStale(except)
  for w, s in pairs(windows) do
    if s == true and w ~= except and (w ~= "trade" or except == nil) then windows[w] = false end
  end
end
-- ¿El botín es de un objeto de las bolsas (una almeja, una caja)? Se abre sin alejarse de la ventana
local function BagLoot()
  if not GetLootSourceInfo then return false end
  local ok, guid = pcall(GetLootSourceInfo, 1)
  if not ok or type(guid) ~= "string" or (ES.Ledger and ES.Ledger.Readable and not ES.Ledger.Readable(guid)) then return false end
  return guid:sub(1, 5) == "Item-"
end

do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "PLAYER_ENTERING_WORLD")
  ES.SafeRegister(f, "PLAYER_MONEY")
  ES.SafeRegister(f, "PLAYER_LOGOUT")
  for e in pairs(OPEN) do ES.SafeRegister(f, e) end
  for e in pairs(CLOSE) do ES.SafeRegister(f, e) end
  -- (el tiempo jugado, cada minuto: con OnUpdate y no con un temporizador, que no cuente como uno más)
  local acc = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc >= GoldBook.PLAY_TICK then acc = 0 if ES.db then GoldBook.TickPlay() end end
  end)
  f:SetScript("OnEvent", function(_, event)
    if not ES.db then return end
    if event == "PLAYER_MONEY" then
      GoldBook.Record(false)
    elseif event == "PLAYER_ENTERING_WORLD" then
      GoldBook.Install()
      if GoldBook.prunedFor == nil then GoldBook.prunedFor = GoldBook.Day() GoldBook.Prune() GoldBook.FixFastLoot() GoldBook.FixLog() end
      CloseStale()
      GoldBook.Record(true)
      GoldBook.TickPlay()
    elseif event == "PLAYER_LOGOUT" then
      GoldBook.TickPlay()
    elseif OPEN[event] then
      if event ~= "TRADE_SHOW" then CloseStale(OPEN[event]) end
      windows[OPEN[event]] = true
      if event == "TRADE_SHOW" then GoldBook.tradeWith = UnitName and UnitName("NPC") or nil end
    elseif CLOSE[event] then
      if (event == "LOOT_READY" or event == "LOOT_OPENED") and not BagLoot() then CloseStale("loot") end
      -- (QUEST_FINISHED también llega al cerrar sin entregar: da igual, solo es la gracia)
      windows[CLOSE[event]] = Now()
    end
  end)
end

GoldBook.Install()
