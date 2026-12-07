local _, ES = ...

---------------------------------------------------------------------------
-- Precios de la comunidad (miembros, change add-auction-scans de Services).
--
-- La app de Windows escribe en el addon de datos CraftersJournalData, para los
-- miembros, el último escaneo que subió cualquier jugador de cada Casa de Subastas
-- de tu región (docs/SCAN_FORMATS.md, «Precios de la comunidad»):
--
--   CraftersJournalPrices = { v = 1, region = "eu", generated = hora,
--     houses = { ["gm15-Horde"] = { time = hora del escaneo, total = subastas,
--       items = ";itemID:mínimo:unidades:subastas:mediana:media;..." } } }
--
-- ES:CurrentScan() es el escaneo con el que trabaja el addon: el tuyo
-- (ES.db.scans[clave]) o el de la comunidad si es al menos MIN_LEAD más nuevo. El de
-- la comunidad nunca se guarda en ES.db: no se mezcla con tu historial ni la app lo
-- vuelve a subir como tuyo. Lleva `community = true` y no trae vendedores ni escalera
-- de precios (ladder, sellers, topShare): solo mínimo, unidades, subastas, mediana y media.
---------------------------------------------------------------------------
local CP = {}
ES.CommunityPrices = CP

CP.VERSION = 1
-- La de la comunidad manda si es al menos 1 h más nueva que la tuya: con un escaneo
-- tuyo reciente, el tuyo (trae más datos: la escalera de precios y los vendedores)
CP.MIN_LEAD = 3600

local cache = {}  -- [clave] = escaneo o false (sin datos); se rehace si cambia la tabla
local cachedFrom
ES.MemPart("precios de la comunidad", function() return cache end)

function CP.Clear() cache, cachedFrom = {}, nil end

local function Source()
  local d = rawget(_G, "CraftersJournalPrices")
  if type(d) ~= "table" or d.v ~= CP.VERSION or type(d.houses) ~= "table" then return nil end
  return d
end

local function Num(s)
  local n = tonumber(s)
  return n and n > 0 and n or nil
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
      scan = { time = t, total = tonumber(h.total) or 0, unique = n, items = items, community = true }
    end
  end
  cache[key] = scan
  return scan or nil
end

-- El escaneo con el que trabaja el addon para la Casa de Subastas `key` (la tuya, por
-- defecto): el tuyo o, si es al menos MIN_LEAD más nuevo, el de la comunidad
function ES:CurrentScan(key)
  key = key or self:RealmKey()
  local scans = self.db and type(self.db.scans) == "table" and self.db.scans
  local own = scans and scans[key] or nil
  local community = CP.Scan(key)
  if community and (not own or community.time - (tonumber(own.time) or 0) >= CP.MIN_LEAD) then
    return community
  end
  return own
end
