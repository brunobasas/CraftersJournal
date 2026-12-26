local _, ES = ...

---------------------------------------------------------------------------
-- El historial viejo, por día (openspec gold-history-forever; Bruno 26-12: «que no se borre»). El detalle
-- del oro (GoldBook) y de las ventas (Sales) se guarda un tiempo; al caducar no se tira: se suma en un
-- texto por día, chars[..].old["AAAA-MM-DD"] = "fila;fila;...", cada fila "clave,clave,...,suma,suma,...".
-- Un texto y no tablas: ocupa mucho menos en memoria y, sobre todo, el juego no carga un archivo guardado
-- con más de 262.143 valores distintos (empezaría de cero y lo pisaría): un día entero cuenta como uno.
-- Se compacta por pasos pequeños un rato después de entrar, nunca en combate, ni al entrar ni al salir.
---------------------------------------------------------------------------
local Archive = {}
ES.Archive = Archive

Archive.START_DELAY = 20 -- s desde que entras
Archive.STEP_EVERY = 0.25 -- s entre un paso y otro
Archive.COMBAT_WAIT = 5   -- s hasta volver a mirar si sigues en combate
Archive.rev = 0           -- cambia con cada texto escrito (para quien guarde cuentas hechas)

-- Las claves de una fila en texto (nil: vacía). Lo que separa filas y campos va como %XX
function Archive.Key(...)
  local out = {}
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    out[i] = v == nil and "" or (tostring(v):gsub("[%%,;\"\\%c]", function(ch) return string.format("%%%02X", ch:byte()) end))
  end
  return table.concat(out, ",")
end
local function Plain(s)
  if s == "" then return nil end
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- Suma `adds` = { { clave de Archive.Key, suma, ... } } al texto de un día; devuelve el nuevo
function Archive.Merge(text, nKey, nSum, adds)
  local by, order = {}, {}
  local function At(key)
    local s = by[key]
    if not s then
      s = {}
      for i = 1, nSum do s[i] = 0 end
      by[key], order[#order + 1] = s, key
    end
    return s
  end
  for row in (type(text) == "string" and text or ""):gmatch("[^;]+") do
    local at = 0
    for _ = 1, nKey do at = at and row:find(",", at + 1, true) end
    if at then
      local s, i = At(row:sub(1, at - 1)), 0
      for v in row:sub(at + 1):gmatch("[^,]+") do
        i = i + 1
        if i <= nSum then s[i] = s[i] + (tonumber(v) or 0) end
      end
    end
  end
  for _, a in ipairs(adds) do
    local s = At(a[1])
    for i = 1, nSum do s[i] = s[i] + (tonumber(a[i + 1]) or 0) end
  end
  for n, key in ipairs(order) do
    local s = by[key]
    for i = 1, nSum do s[i] = string.format("%.0f", s[i]) end
    order[n] = key .. "," .. table.concat(s, ",")
  end
  Archive.rev = Archive.rev + 1
  return table.concat(order, ";")
end

-- Llama a fn(fila) por cada fila: las claves (texto, nil la vacía) en 1..nKey y las sumas detrás
function Archive.Each(text, nKey, fn)
  if type(text) ~= "string" then return end
  for row in text:gmatch("[^;]+") do
    local f, i = {}, 0
    for v in (row .. ","):gmatch("([^,]*),") do
      i = i + 1
      if i <= nKey then f[i] = Plain(v) else f[i] = tonumber(v) or 0 end
    end
    if i > nKey then fn(f) end
  end
end

-- Un paso: true si ha hecho algo (puede quedar más)
function Archive.Step(now)
  now = now or time()
  if not ES.db then return false end
  return (ES.GoldBook and ES.GoldBook.CompactStep(now)) or (ES.Sales and ES.Sales.CompactStep(now)) or false
end

local frame = CreateFrame("Frame")
frame:Hide() -- (escondido no gasta nada: solo se enseña mientras hay algo que compactar)
local wait = 0
function Archive.Start(delay)
  wait = delay or Archive.STEP_EVERY
  frame:Show()
end
function Archive.Tick(elapsed)
  wait = wait - (elapsed or 0)
  if wait > 0 then return end
  if InCombatLockdown and InCombatLockdown() then wait = Archive.COMBAT_WAIT return end
  wait = Archive.STEP_EVERY
  if not Archive.Step() then frame:Hide() end
end
Archive.frame = frame
frame:SetScript("OnUpdate", function(_, elapsed) Archive.Tick(elapsed) end)
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:SetScript("OnEvent", function() Archive.Start(Archive.START_DELAY) end)