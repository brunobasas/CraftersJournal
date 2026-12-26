local _, ES = ...

---------------------------------------------------------------------------
-- Precios de la comunidad (changes add-auction-scans y free-community-prices de
-- Services; community-prices-source aquí).
--
-- La app de Windows escribe en el addon de datos CraftersJournalData, a todo el que la
-- tiene enlazada, el último escaneo que subió cualquier jugador de cada Casa de Subastas
-- que juegas (docs/SCAN_FORMATS.md, «Precios de la comunidad»):
--
--   CraftersJournalPrices = { v = 1, region = "eu", generated = hora,
--     houses = { ["gm15-Horde"] = { time = hora del escaneo, total = subastas,
--       items = ";itemID:mínimo:unidades:subastas:mediana:media;...",
--       history = ";itemID=día:precio,día:precio;..." (opcional, 7 días),
--       ladder = ";itemID=p1,q1,p2,q2;..." (opcional, community-price-ladder) } } }
--
-- ES:CurrentScan() es el escaneo con el que trabaja el addon: el tuyo
-- (ES.db.scans[clave]) o el de la comunidad si es más nuevo. El de
-- la comunidad nunca se guarda en ES.db: no se mezcla con tu historial ni la app lo
-- vuelve a subir como tuyo. Lleva `community = true` y no trae vendedores (sellers,
-- topShare): mínimo, unidades, subastas, mediana, media y, si la app la escribe, la
-- escalera de precios (ladder; `ladders` = cuántos objetos la llevan).
---------------------------------------------------------------------------
local CP = {}
ES.CommunityPrices = CP

CP.VERSION = 1
-- Uno de la comunidad de más de 72 h no se usa: mejor tu escaneo viejo, que conoces, o
-- «sin escaneo» y el aviso de siempre
CP.MAX_AGE = 72 * 3600

local cache = {}  -- [clave] = escaneo o false (sin datos); se rehace si cambia la tabla
local cachedFrom
local daysCache, daysFrom = {}, nil -- [itemID] = su trozo del historial o false
ES.MemPart("precios de la comunidad", function() return cache end)

function CP.Clear() cache, cachedFrom, daysCache, daysFrom = {}, nil, {}, nil end

local function Source()
  local d = rawget(_G, "CraftersJournalPrices")
  if type(d) ~= "table" or d.v ~= CP.VERSION or type(d.houses) ~= "table" then return nil end
  return d
end

local function Num(s)
  local n = tonumber(s)
  return n and n > 0 and n or nil
end

-- Escalera de precios de la comunidad (community-price-ladder): houses[clave].ladder =
-- ";itemID=p1,q1,p2,q2;..." (precio por unidad y unidades a ese precio, de menor a mayor,
-- como ES.db.scans[clave].items[id].ladder). Se pone en items[id].ladder de los objetos
-- que ya están, solo si tiene un número par de valores y todos son mayores que 0. Devuelve
-- cuántos objetos la llevan
function CP.ReadLadders(s, items)
  local n = 0
  for id, list in s:gmatch("(%d+)=([%d,]+)") do
    local item = items[tonumber(id)]
    if item and not item.ladder then
      local ladder, ok = {}, true
      for v in list:gmatch("[^,]+") do
        local x = tonumber(v)
        if not x or x <= 0 then ok = false break end
        ladder[#ladder + 1] = x
      end
      if ok and #ladder >= 2 and #ladder % 2 == 0 then
        item.ladder = ladder
        n = n + 1
      end
    end
  end
  return n
end

-- El escaneo de la comunidad de una Casa de Subastas (con la forma de ES.db.scans[clave]),
-- o nil. Se lee la cadena una vez y se guarda
function CP.Scan(key)
  local d = Source()
  if d ~= cachedFrom then cache, cachedFrom = {}, d end
  if not d or type(key) ~= "string" then return nil end
  local hit = cache[key]
  if hit ~= nil then return hit or nil end
  local h = d.houses[key]
  local scan = false
  local t = type(h) == "table" and tonumber(h.time)
  if t and type(h.items) == "string" then
    local items, n = {}, 0
    for id, min, qty, listings, median, avg in h.items:gmatch("(%d+):(%d+):(%d+):(%d+):(%d+):(%d+)") do
      id, min = tonumber(id), Num(min)
      if id and min and not items[id] then
        items[id] = { minUnit = min, quantity = Num(qty) or 1, listings = Num(listings) or 1,
          median = Num(median), avgUnit = Num(avg) }
        n = n + 1
      end
    end
    if n > 0 then
      local ladders = type(h.ladder) == "string" and CP.ReadLadders(h.ladder, items) or 0
      scan = { time = t, total = tonumber(h.total) or 0, unique = n, items = items, community = true, ladders = ladders }
    end
  end
  cache[key] = scan
  return scan or nil
end

-- La cadena del historial de 7 días de la Casa de Subastas `key` y una marca que cambia con los
-- datos, o nil: el índice de mercado la lee entera de una vez (Market.lua, Build; buscar cada
-- objeto en ella con HistoryDays sería recorrerla miles de veces)
function CP.HistoryText(key)
  local d = Source()
  local h = d and type(key) == "string" and d.houses[key]
  if type(h) ~= "table" or type(h.history) ~= "string" then return nil end
  return h.history, tostring(h.time or 0) .. "/" .. #h.history
end

-- El historial de 7 días de la comunidad de un objeto (free-community-prices 3.4): la app
-- lo escribe solo para la Casa de Subastas que juegas, en houses[clave].history =
-- ";itemID=día:precio,día:precio;..." (días desde 1970, como Invest.Day; el precio, el
-- último mínimo de cada día). { { day, price, time } } del más antiguo al más reciente,
-- o nil. No se guarda en ES.db
function CP.HistoryDays(itemID, key)
  local d = Source()
  if not d or type(itemID) ~= "number" then return nil end
  key = key or ES:RealmKey()
  local h = type(key) == "string" and d.houses[key]
  local s = type(h) == "table" and type(h.history) == "string" and h.history
  if not s then return nil end
  -- (la cadena pasa de 600 KB: se busca sin patrón y cada objeto, una sola vez)
  if daysFrom ~= s then daysCache, daysFrom = {}, s end
  local list = daysCache[itemID]
  if list == nil then
    local head = ";" .. math.floor(itemID) .. "="
    local _, at = s:find(head, 1, true)
    list = at and s:match("^[%d:,]+", at + 1) or false
    daysCache[itemID] = list
  end
  if not list then return nil end
  local out, seen = {}, {}
  for day, price in list:gmatch("(%d+):(%d+)") do
    day, price = tonumber(day), tonumber(price)
    if day and price and price > 0 and not seen[day] then
      seen[day] = true
      out[#out + 1] = { day = day, price = price, time = day * 86400 + 43200 }
    end
  end
  table.sort(out, function(a, b) return a.day < b.day end)
  return #out > 0 and out or nil
end

-- Completa con la app los días con precio de un objeto (app-prices-everywhere), en `days` =
-- { { day, price, time, source } } del más antiguo al más reciente:
--   * los días que no están salen de su historial de 7 días;
--   * si manda el escaneo de la comunidad (ES:CurrentScan), su día lleva su precio.
-- dayOf(hora): el día en la cuenta de `days`. priceOf(entry): cómo se mide el precio.
-- keep(d): ese día ya lleva un precio más nuevo que el escaneo de la comunidad.
-- Los que pone llevan source = "community". La misma regla que lo habitual (Market.lua, Build)
function CP.Complete(days, itemID, dayOf, priceOf, keep)
  local byDay = {}
  for _, d in ipairs(days) do byDay[d.day] = d end
  local function Put(day, price, t, avail)
    local d = byDay[day]
    if not d then
      d = { day = day }
      byDay[day], days[#days + 1] = d, d
    end
    d.price, d.time, d.avail, d.source = price, t, avail, "community"
  end
  local today = dayOf(time())
  for _, a in ipairs(CP.HistoryDays(itemID) or {}) do
    local day = dayOf(a.time)
    if not byDay[day] and day <= today then Put(day, a.price, a.time) end
  end
  local scan = ES:CurrentScan()
  local entry = scan and scan.community and scan.items[itemID]
  local price = entry and priceOf(entry)
  if price and price > 0 then
    local day = dayOf(scan.time)
    if not (byDay[day] and keep and keep(byDay[day])) then Put(day, price, scan.time, entry.quantity) end
  end
  table.sort(days, function(a, b) return a.day < b.day end)
  return days
end

-- El escaneo con el que trabaja el addon para la Casa de Subastas `key` (la tuya, por
-- defecto): el más reciente entre el tuyo y el de la comunidad (con menos de MAX_AGE).
-- (Hasta el 25-12, el de la comunidad tenía que ser al menos 1 h más nuevo)
function ES:CurrentScan(key)
  key = key or self:RealmKey()
  local scans = self.db and type(self.db.scans) == "table" and self.db.scans
  local own = scans and scans[key] or nil
  local community = CP.Scan(key)
  if community and time() - community.time < CP.MAX_AGE
    and (not own or community.time > (tonumber(own.time) or 0)) then
    return community
  end
  return own
end

-- Precios viejos (voluntary-ah-scan): más viejos que el corte, el botón de la AH brilla y,
-- en «Si hace falta», escanea al pulsarlo; más nuevos, escanear es cosa tuya. El mismo
-- corte que el verde de AgeColor. Fijo: 6 h (simplify-addon-options, Bruno 18-12: su
-- deslizador «Precios viejos a partir de» se quitó). No decide de dónde salen
-- los precios (ES:CurrentScan), solo si hay que escanear
CP.STALE_MINUTES = 360 -- (Bruno 16-12: al anunciar se comprueba la AH en vivo; el escaneo solo elige recetas y rutas: 6 h)

function CP.StaleMinutes() return CP.STALE_MINUTES end

function CP.StaleSeconds() return CP.StaleMinutes() * 60 end

-- Una duración en minutos como texto: «45 min», «1 h», «1 h 30 min»
function CP.MinutesText(m)
  local L = ES.L
  if m < 60 then return string.format(L["%d min"], m) end
  if m % 60 == 0 then return string.format(L["%d h"], m / 60) end
  return string.format(L["%d h %d min"], math.floor(m / 60), m % 60)
end

-- El corte elegido, como texto («1 h»), para los avisos
function ES.ScanStaleText() return CP.MinutesText(CP.StaleMinutes()) end

-- El escaneo con el que trabaja el addon, su edad en segundos y si está viejo (sin
-- escaneo: nil, nil, true)
function ES:ScanFreshness(key)
  local scan = self:CurrentScan(key)
  local t = scan and tonumber(scan.time)
  if not t then return nil, nil, true end
  local age = time() - t
  return scan, age, age >= CP.StaleSeconds()
end

---------------------------------------------------------------------------
-- De dónde salen los precios y cuánto tienen, para la cabecera y las rutas. Los de la
-- comunidad, como «escaneo de otro jugador» (fresh-community-scan; antes «de la app»,
-- prices-from-app-label), sin membresía, pagos ni enlaces
---------------------------------------------------------------------------
-- Color por edad: verde si no está viejo (el corte de las opciones), amarillo < 24 h, gris más
function CP.AgeColor(age)
  if age < CP.StaleSeconds() then return "|cff40ff40" end
  if age < 24 * 3600 then return "|cffffd100" end
  return "|cff9d9d9d"
end

-- «Precios de hace 25 min · escaneo de otro jugador» o «Precios de hace 3 h · tu escaneo», con
-- color (fresh-community-scan: que se note que otro jugador escaneó hace poco; las mismas
-- palabras que la web y la app). Sin escaneo: nil
function CP.SourceText(scan)
  if type(scan) ~= "table" or not tonumber(scan.time) then return nil end
  local L = ES.L
  local who = scan.community and L["escaneo de otro jugador"] or L["tu escaneo"]
  return CP.AgeColor(time() - scan.time) .. string.format(L["Precios de %s"], ES.TimeAgo(scan.time)) .. ES.SEP .. who .. "|r"
end

-- Lo que dice el tooltip de un escaneo de otro jugador: fresco, que no hace falta escanear.
-- Devuelve el texto y si es fresco
function CP.CommunityTip(scan)
  local L = ES.L
  if time() - scan.time < CP.StaleSeconds() then
    return L["Lo subió otro jugador de tu Casa de Subastas: no hace falta que escanees."], true
  end
  return L["Lo subió otro jugador de tu Casa de Subastas."], false
end

-- El tooltip del origen de los precios (en el GameTooltip ya abierto)
function CP.AddSourceTooltip(scan)
  if type(scan) ~= "table" or not tonumber(scan.time) then return end
  local L = ES.L
  local n = tonumber(scan.unique) or 0
  if scan.community then
    local text, fresh = CP.CommunityTip(scan)
    if fresh then
      GameTooltip:AddLine(text, 0.5, 1, 0.5, true)
    else
      GameTooltip:AddLine(text, 0.8, 0.8, 0.8, true)
    end
  else
    GameTooltip:AddLine(L["Precios de tu escaneo"], 1, 0.82, 0)
    GameTooltip:AddLine(string.format(L["Tu último escaneo completo de la Casa de Subastas. %d objetos."], n), 0.8, 0.8, 0.8, true)
  end
end
