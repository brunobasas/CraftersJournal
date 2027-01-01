local _, ES = ...
local L = ES.L

-- Ganar dinero con tus profesiones, día a día: de las recetas que SABES, cuáles
-- dan beneficio con los precios del último escaneo y cuántas fabricar.
--
-- No se estiman ventas. "Cuántas" solo evita inundar el mercado:
--   alerta "bien":            hasta el AH_SHARE de las unidades a la venta (tope MAX_BATCH)
--   "ojo" / "pocos datos":    unas pocas para probar (TEST_BATCH)
--   "evitar":                 no se recomienda (se lista aparte con el motivo)
--   se vende al vendedor:     venta segura: tantas como dejen beneficio, mientras
--                             la siguiente aún compense y queden materiales en la AH
--                             (ver VendorCrafts); van aparte del lote
-- (El buzón no se lee: el addon no guarda nada de tu correo.)

local Earn = {}
ES.Earn = Earn

local MIN_PROFIT = 5         -- cobre por fabricación como mínimo
local MIN_MARGIN = 0.05      -- y al menos un 5% sobre el coste (Bruno 16-12: el 10% dejaba fuera lo de poco margen que se vende rápido)
local AH_SHARE = 0.3         -- no anunciar más del 30% de lo que ya hay a la venta
local MAX_BATCH = 10
local TEST_BATCH = 3
-- Vendedor: tope de la búsqueda (el vendedor compra sin límite; lo que para es la
-- escalera de los materiales)
local VENDOR_MAX = 1000
local BATCH_SIZE = 8         -- recetas en el lote de hoy
-- Con tope de inversión, el lote sigue mientras quede tope (openspec earn-more-money: con
-- 8 recetas baratas se quedaban 200g de 250g sin usar)
local BATCH_SIZE_BUDGET = 20
-- (La 0.80.0 hacía crecer cada línea con lo que se vende al día, hasta 40: con recetas de
-- cobres pedía 40 pociones por 20s. Vuelve a MAX_BATCH, openspec earn-gold-minimum)
Earn.MAX_BATCH = MAX_BATCH
local WATCH_WEIGHT = 0.5     -- "ojo" puntúa la mitad
local OLD_SCAN = 12 * 3600   -- más viejo que esto: avisar

Earn.OLD_SCAN = OLD_SCAN
-- Escaneo de más de esto (min): la fila del lote avisa de que al anunciar se comprueba el
-- precio en la AH (Discord: precios de hace 40 min al anunciar)
Earn.STALE_POST_MIN = 30

-- Beneficio mínimo de cada fabricación (ES.db.earnMinProfit, en la cabecera). Antes era de la receta
-- entera: 10 pociones a 5s cada una llegaban a 50s y el lote pedía 111 fabricaciones para ganar 15g
-- (Bruno 25-12: «nadie va a hacer esto»; openspec earn-worth-crafting). Al vendedor, de la línea entera
Earn.MIN_LINE_STEPS = { 0, 100, 500, 1000, 1500, 2500, 5000, 10000, 25000, 50000, 100000 } -- 0, 1s, 5s, 10s, 15s, 25s, 50s, 1g, 2g50s, 5g, 10g
Earn.DEFAULT_MIN_LINE = 1000
-- Y retorno mínimo de cada receta sobre lo que se invierte en ella, en % (ES.db.earnMinPct). Los dos a la
-- vez: solo con el %, el lote se llena de recetas de cobres (queja del 20-12)
Earn.MIN_RETURN_STEPS = { 0, 5, 10, 15, 20, 25, 30, 40, 50, 75, 100 }
Earn.DEFAULT_MIN_RETURN = 15
Earn.SMALL_CAP = 100000 -- (tope por debajo de 10g: suelo de 1s por fabricación)
Earn.SMALL_MIN_LINE = 100
Earn.POOR_GOLD = 1000000 -- (con menos de 100g encima, botones 1 · 5 · 10 · 25)
-- Ganar dinero con tus ventas (Services add-sales-ledger-web D5): la app escribe en CraftersJournalData
-- (CraftersJournalCommunity.earn, campo opcional de A3) una nota por objeto calculada con tus ventas reales de
-- 14 días: un peso para el orden (w, de 0,3 a 1,5), tu precio real de venta (p, 0 si no hay), un motivo (s) y lo que
-- se calcula que tienes anunciado (n). El addon es igual para todos: si la nota está, se usa; si no, nada cambia.
-- hot / cold (Services smart-earn-sales): sin dato tuyo, en tu subasta la comunidad lo vende casi todo / casi nada
local HINT_CODES = { sells = true, slow = true, stuck = true, loss = true, ok = true, hot = true, cold = true }
-- Solo se leen si la app enciende también la tarjeta «Con Ganar dinero» (cards.earn; openspec earn-member-card)
function Earn.SalesOn() return Earn.SALES_NOTES == true or ES.AppCard("earn") end -- (SALES_NOTES: solo en las pruebas)
Earn.COMMUNITY_NOTES = false -- (hot y cold, apagadas hasta que Bruno decida: 24-12; las de tus ventas, no)
Earn.HINT_MAX_DAYS = 3 -- (una nota de hace más de 3 días ya no dice nada de hoy)
function Earn.SalesHint(itemID)
  if not Earn.SalesOn() then return nil end
  local c = _G.CraftersJournalCommunity
  local earn = type(c) == "table" and c.earn
  if type(earn) ~= "table" or type(earn.items) ~= "table" or type(earn.day) ~= "string" then return nil end
  local fresh = false
  for k = -1, Earn.HINT_MAX_DAYS do -- (-1: el día del servidor, UTC, puede ir uno por delante del tuyo)
    if Earn.Day(time() - k * 86400) == earn.day then fresh = true break end
  end
  if not fresh then return nil end
  local h = earn.items[itemID]
  if type(h) ~= "table" then return nil end
  local w, p, n = tonumber(h.w), tonumber(h.p) or 0, tonumber(h.n) or 0
  if not w or w < 0.3 or w > 1.5 or not HINT_CODES[h.s] then return nil end
  if (h.s == "hot" or h.s == "cold") and not Earn.COMMUNITY_NOTES then return nil end
  local k, c = tonumber(h.k), tonumber(h.c) -- (opcionales: vendidas y cerradas en 14 días)
  if not (k and c and c > 0 and k >= 0 and k <= c) then k, c = nil, nil end
  return { w = w, p = math.max(0, math.floor(p)), s = h.s, n = math.max(0, math.floor(n)),
    k = k and math.floor(k), c = c and math.floor(c) }
end

-- ¿La parte de las ventas (tuyas o de tu subasta) ha cambiado esta receta? (smart-earn-sales: borde dorado
-- y estrella en su fila). Solo con nota de la app; sin ella, nunca
function Earn.IsSmart(idea)
  local h = type(idea) == "table" and idea.salesHint
  if not h then return false end
  return h.s ~= "ok" or h.w ~= 1 or idea.realPrice ~= nil
end

-- Lo que se ajusta de verdad: { recipes = cuántas de las que sabes cambian por tus ventas, list = { { id, up } } }, o nil
-- si la app no lo enciende
local tuned = {}
function Earn.SalesTuned()
  if not Earn.SalesOn() then return nil end
  local c = _G.CraftersJournalCommunity
  local earn, now, char = type(c) == "table" and c.earn, time(), ES:CharKey()
  if tuned.res and tuned.earn == earn and tuned.char == char and now - tuned.at < 60 then return tuned.res end
  local list = {}
  for id in pairs(type(earn) == "table" and type(earn.items) == "table" and earn.items or {}) do
    local h = Earn.SalesHint(id)
    if h and (h.s ~= "ok" or h.w ~= 1) then
      for _, r in ipairs(ES.Invest.Recipes(id)) do
        if Earn.ProfOn(r.key) and ES:IsRecipeKnown(r.spell) then
          list[#list + 1] = { id = id, up = h.w >= 1 and h.s ~= "loss" and h.s ~= "stuck" }
          break
        end
      end
    end
  end
  table.sort(list, function(a, b)
    if a.up ~= b.up then return a.up end
    return a.id < b.id
  end)
  local res = { recipes = #list, list = list }
  tuned = { res = res, earn = earn, char = char, at = now }
  return res
end
function Earn.TunedText()
  local t = Earn.SalesTuned()
  if not t then return nil end
  if t.recipes == 0 then return L["Se ajustará a tus ventas cuando vendas más de lo que fabricas."], false end
  return t.recipes > 1 and string.format(L["Tus ventas ajustan %d recetas"], t.recipes) or L["Tus ventas ajustan 1 receta"], true
end

-- Cuándo se te vende más (nota de la app, add-sales-ledger-web D17): día (0 = lunes … 6) y
-- hora de inicio de las 3 horas con más ventas, en hora de los reinos. nil sin nota fresca.
function Earn.SalesWhen()
  if not Earn.SalesOn() then return nil end
  local c = _G.CraftersJournalCommunity
  local earn = type(c) == "table" and c.earn
  if type(earn) ~= "table" or type(earn.when) ~= "table" or type(earn.day) ~= "string" then return nil end
  local fresh = false
  for k = -1, Earn.HINT_MAX_DAYS do
    if Earn.Day(time() - k * 86400) == earn.day then fresh = true break end
  end
  if not fresh then return nil end
  local d, h = tonumber(earn.when.d), tonumber(earn.when.h)
  if not d or not h or d ~= math.floor(d) or h ~= math.floor(h) or d < 0 or d > 6 or h < 0 or h > 23 then return nil end
  return d, h
end

function Earn.MinLineProfit()
  local v = ES.db and ES.db.earnMinProfit
  if type(v) == "number" and v >= 0 then return v end
  -- Con un tope pequeño, quien busca platas (Bruno 16-12): 1s por receta
  local cap = Earn.Budget and Earn.Budget()
  if cap and cap < Earn.SMALL_CAP then return Earn.SMALL_MIN_LINE end
  return Earn.DEFAULT_MIN_LINE
end

-- Siguiente (o anterior, dir = -1) escalón del mínimo
function Earn.StepMinLineProfit(dir)
  local steps, cur = Earn.MIN_LINE_STEPS, Earn.MinLineProfit()
  local i = 1
  for k, v in ipairs(steps) do if v <= cur then i = k end end
  i = ((i - 1 + (dir or 1)) % #steps) + 1
  ES.db.earnMinProfit = steps[i]
  Earn:Clear()
  return steps[i]
end

-- Escalón del mínimo (1..#MIN_LINE_STEPS) del valor guardado, y fijarlo por escalón
-- (el deslizador de la cabecera)
function Earn.MinLineStep()
  local steps, cur = Earn.MIN_LINE_STEPS, Earn.MinLineProfit()
  local i = 1
  for k, v in ipairs(steps) do if v <= cur then i = k end end
  return i
end
function Earn.SetMinLineStep(i)
  local steps = Earn.MIN_LINE_STEPS
  i = math.max(1, math.min(#steps, math.floor((i or 1) + 0.5)))
  if ES.db.earnMinProfit == steps[i] then return false end
  ES.db.earnMinProfit = steps[i]
  Earn:Clear()
  return true
end

-- El retorno mínimo, en %, y su escalón (el otro deslizador de la cabecera)
function Earn.MinReturn()
  local v = ES.db and ES.db.earnMinPct
  return type(v) == "number" and v >= 0 and v or Earn.DEFAULT_MIN_RETURN
end
function Earn.MinReturnStep()
  local i = 1
  for k, v in ipairs(Earn.MIN_RETURN_STEPS) do if v <= Earn.MinReturn() then i = k end end
  return i
end
function Earn.SetMinReturnStep(i)
  local steps = Earn.MIN_RETURN_STEPS
  i = math.max(1, math.min(#steps, math.floor((i or 1) + 0.5)))
  if ES.db.earnMinPct == steps[i] then return false end
  ES.db.earnMinPct = steps[i]
  Earn:Clear()
  return true
end

-- Lo que se pide a una línea del vendedor, en oro, y el margen por debajo del que una receta ni se
-- costea (fracción): un 5%, o menos si el retorno mínimo es menor
function Earn.MinLine()
  return Earn.MinLineProfit()
end
function Earn.Margin()
  return math.min(MIN_MARGIN, Earn.MinReturn() / 100)
end

-- ¿Llega a los dos mínimos lo que dejan `n` fabricaciones (`profit`) que cuestan `cost`?
function Earn.Enough(profit, cost, n)
  return profit >= Earn.MinLineProfit() * n and profit >= cost * Earn.MinReturn() / 100
end

-- Los mínimos como texto: "10s · 15%", solo uno o "" (sin mínimo)
function Earn.MinText()
  local v, r = Earn.MinLineProfit(), Earn.MinReturn()
  local pct = r > 0 and (r .. "%") or ""
  if v <= 0 then return pct end
  return ES.Money(v) .. (pct ~= "" and ES.SEP .. pct or "")
end

---------------------------------------------------------------------------
-- Tiempo: fabricar también cuesta. 577 Linen Bag al vendedor dejan ~5g, pero son
-- ~40 min de fabricar: farmeando se saca más (Discord). Las líneas de venta al
-- vendedor (las que pueden ser cientos de fabricaciones) se cortan a
-- VENDOR_TIME_BUDGET y no se proponen si dejan menos por hora que Earn.VendorMinGPH
-- (según tu nivel).
-- Es un criterio interno: no se enseña ni se ajusta (un deslizador y una cifra de
-- oro por hora complicaban la página más de lo que ayudaban)
---------------------------------------------------------------------------
Earn.VENDOR_TIME_BUDGET = 20 * 60 -- s de fabricar como mucho en una línea de vendedor

-- Segundos por fabricación de una receta (su lanzamiento en el juego + margen): la
-- misma cuenta que las rutas (Planner.CraftSeconds)
function Earn.CraftSeconds(recipeID) return ES.Planner.CraftSeconds(recipeID) end

-- Segundos de fabricar `crafts` de una idea con sus acciones (Planner.RecipeCost): sus
-- fabricaciones por su tiempo, y por cada intermedio que haces por el camino, SUS
-- fabricaciones (unidades entre las que da cada una, hacia arriba) por el tiempo de SU
-- receta (a.recipe es su id). Antes se sumaban las unidades con el tiempo de la receta
-- final: 20 Bolt que salen de 10 fabricaciones contaban como 20 de la receta final
local function IdeaSeconds(idea, crafts, actions)
  local secs = idea.craftSecs or Earn.CraftSeconds(idea.e.id)
  local recipes = idea.ctx and idea.ctx.data and idea.ctx.data.recipes or {}
  local total = (crafts or 0) * secs
  for _, a in ipairs(actions or {}) do
    if a.kind == "craft" and a.item ~= idea.itemID and (a.qty or 0) > 0 then
      local r = a.recipe and recipes[a.recipe]
      local per = math.max(1, r and r.out and r.out[2] or 1)
      local n = math.ceil(a.qty / per - 1e-6)
      total = total + n * (r and Earn.CraftSeconds(a.recipe) or secs)
    end
  end
  return total
end
Earn.IdeaSeconds = IdeaSeconds -- para pruebas

-- Tiempo de fabricar una idea (sus fabricaciones y las de lo intermedio que haces
-- por el camino) y el oro por hora que deja: idea.seconds, idea.gph (cobre/h)
function Earn.Timing(idea)
  idea.craftSecs = idea.craftSecs or Earn.CraftSeconds(idea.e.id)
  idea.seconds = IdeaSeconds(idea, idea.crafts or 0, idea.actions)
  idea.gph = idea.seconds > 0 and (idea.profit or 0) * 3600 / idea.seconds or nil
end

-- Venta al vendedor: lo mínimo que tiene que dejar por hora de fabricar (cobre/h),
-- según el nivel del personaje: lo que sacarías farmeando crece con el nivel. Con
-- 10g/h fijos, a nivel bajo no quedaba ninguna línea (revisión del 14/11). 20s/h por
-- nivel: nivel 10, 2g/h; nivel 37, ~7g/h (las 577 Linen Bag no salen); nivel 60, 12g/h
Earn.VENDOR_GPH_PER_LEVEL = 2000
function Earn.VendorMinGPH()
  if Earn.VENDOR_MIN_GPH then return Earn.VENDOR_MIN_GPH end -- (pruebas: fijo)
  local level = UnitLevel and UnitLevel("player") or 30
  if type(level) ~= "number" or level < 1 then level = 30 end
  return level * Earn.VENDOR_GPH_PER_LEVEL
end

-- ¿Compensa el tiempo? Solo se mira en la venta al vendedor (las de la AH son pocas
-- fabricaciones); las que no hay que fabricar, sí
function Earn.FastEnough(idea)
  if idea.sellWhere ~= "vendor" or not idea.gph then return true end
  return idea.gph >= Earn.VendorMinGPH()
end

-- Profesiones del personaje con datos
function Earn.MyProfessions()
  local list = {}
  for _, p in ipairs(ES.PROFESSIONS) do
    local data = ES.Data[p.key]
    if data and ES:GetProfessionSkill(data.skillLine) then list[#list + 1] = p.key end
  end
  return list
end

-- Profesiones apagadas en Ganar dinero con su icono de la cabecera (openspec
-- earn-more-money, Bruno 19-12): ES.db.earnProfOff[profKey] = true. Apagada, no da ideas,
-- recetas que aprender ni enfriamientos
function Earn.ProfOn(profKey)
  return not (ES.db and type(ES.db.earnProfOff) == "table" and ES.db.earnProfOff[profKey])
end
function Earn.SetProfOn(profKey, on)
  if type(ES.db.earnProfOff) ~= "table" then ES.db.earnProfOff = {} end
  ES.db.earnProfOff[profKey] = not on or nil
  if not next(ES.db.earnProfOff) then ES.db.earnProfOff = nil end
  Earn:Clear(true) -- (los precios de cada profesión no cambian)
end
function Earn.ActiveProfessions()
  local list = {}
  for _, key in ipairs(Earn.MyProfessions()) do
    if Earn.ProfOn(key) then list[#list + 1] = key end
  end
  return list
end
-- (para la clave de la caché)
local function ProfOffStamp()
  local off = {}
  for key in pairs(type(ES.db.earnProfOff) == "table" and ES.db.earnProfOff or {}) do off[#off + 1] = key end
  table.sort(off)
  return table.concat(off, ",")
end

-- Cuántas fabricar y por qué
local function Batch(idea, e)
  if idea.sellWhere == "vendor" then
    return VENDOR_MAX, L["Se vende al vendedor: venta segura, sin límite de ventas."]
  end
  local onSale = math.floor((e.quantity or 0) / math.max(1, e.qty))
  local share = onSale > 0 and math.max(1, math.floor(onSale * AH_SHARE)) or TEST_BATCH
  local n, why
  if idea.verdict == "good" then
    n = math.min(MAX_BATCH, share)
    why = onSale > 0 and string.format(L["Hasta el %d%% de lo que hay a la venta (%d)."], AH_SHARE * 100, onSale)
      or L["No hay ninguno a la venta: unos pocos para probar."]
  else
    n = math.min(TEST_BATCH, share)
    why = L["Alertas de mercado dudosas: unos pocos para probar."]
  end
  -- Con TSM: no más de lo que se vende en toda la región en unos días (tu reino vende
  -- como mucho eso; los vendidos son unidades y aquí se cuentan fabricaciones)
  local d = idea.signals and idea.signals.demand
  if d and d.known then
    local days = ES.Market.TSM_SELL_DAYS
    local cap = math.max(1, math.ceil(d.sold * days / math.max(1, e.qty)))
    if cap < n then
      n = cap
      why = string.format(L["TSM: en la región se venden ~%s al día: como mucho lo que se vende en %d días."],
        ES.Market.Dec(d.sold), days)
    end
  end
  return math.max(1, n), why
end
Earn.Batch = Batch -- (pruebas)

---------------------------------------------------------------------------
-- Tope de lo que inviertes en el lote (Bruno 16-12: «quiero decir: voy a invertir 50g»).
-- Se escribe en oro con un clic en «Invertir como mucho» (EarnUI); ES.db.earnInvestCap, en cobre; sin
-- él, sin tope. Con tope, el lote se llena primero con lo que más deja por cada oro que
-- inviertes y la última receta que no cabe entera se recorta (Earn.FitBudget)
---------------------------------------------------------------------------
function Earn.Budget()
  local v = ES.db and tonumber(ES.db.earnInvestCap)
  return v and v > 0 and v or nil
end
function Earn.SetBudget(copper)
  copper = tonumber(copper)
  ES.db.earnInvestCap = copper and copper >= 1 and math.floor(copper) or nil
  Earn:Clear(true) -- (solo las ideas)
end

---------------------------------------------------------------------------
-- Cantidad elegida por ti en una línea del lote (botones − y + de la fila): manda
-- sobre la recomendada hasta el siguiente escaneo (con precios nuevos vuelve a la
-- recomendada; si no, se quedaría una cantidad vieja para siempre).
--   ES.db.earnQty[itemID] = { n = fabricaciones que quieres tener, scan = escaneo }
---------------------------------------------------------------------------
Earn.MAX_CUSTOM = 200

local function ScanTime()
  local scan = ES:CurrentScan()
  return scan and scan.time or 0
end

function Earn.CustomQuantity(itemID)
  local o = type(ES.db.earnQty) == "table" and ES.db.earnQty[itemID]
  if o and o.scan == ScanTime() then return o.n end
  return nil
end

-- `idea`: una línea del lote; delta: +1, -1, +5... La cantidad es de fabricaciones a
-- hacer (lo que ya llevas hecho no cuenta); como mínimo 1. Si vuelve a la
-- recomendada, deja de estar elegida por ti
function Earn.StepQuantity(idea, delta)
  if type(ES.db.earnQty) ~= "table" then ES.db.earnQty = {} end
  local haveCrafts = math.floor((idea.have or 0) / math.max(1, idea.e.qty))
  -- (una de «evitar», aún sin costear: el primer + es una fabricación)
  local crafts = math.max(1, math.min(Earn.MAX_CUSTOM, (idea.crafts or 0) + delta))
  local wanted = crafts + haveCrafts
  local scanTime = ScanTime()
  -- (lo que se pasó de escaneos anteriores, fuera)
  for id, o in pairs(ES.db.earnQty) do if o.scan ~= scanTime then ES.db.earnQty[id] = nil end end
  if idea.forced then
    -- Una de «evitar» metida en el lote: no tiene cantidad recomendada a la que volver;
    -- el − por debajo de 1 la devuelve a su sección
    if (idea.crafts or 0) + delta < 1 then
      ES.db.earnQty[idea.e.itemID] = nil
    else
      ES.db.earnQty[idea.e.itemID] = { n = wanted, scan = scanTime }
    end
  elseif wanted == (idea.recommended or idea.wanted) and idea.custom then
    ES.db.earnQty[idea.e.itemID] = nil
  else
    ES.db.earnQty[idea.e.itemID] = { n = wanted, scan = scanTime }
  end
  Earn:Clear(true) -- (solo las ideas: los costes de las recetas no cambian)
end

-- ¿Cabe lo comprado en la AH (en `extra`, con clave itemID) en lo que hay a la venta,
-- contando lo que ya compran otras líneas (ctx.used)? Con ignoreSupply, lo que pasa
-- de ahí se pagaría a la mediana: para el vendedor no vale, esas subastas no existen
local function WithinSupply(ctx, extra)
  for key, q in pairs(extra or {}) do
    if type(key) == "number" and key > 0 then
      local supply = ctx.supply[key]
      if supply and (ctx.used[key] or 0) + q > supply + 1e-6 then return false end
    end
  end
  return true
end

-- Venta al vendedor: el vendedor compra todas, así que el límite lo pone la escalera
-- de los materiales. Se fabrica mientras la SIGUIENTE (no la media) deje al menos
-- MIN_PROFIT y MIN_MARGIN sobre lo que cuesta, y sus materiales sigan a la venta.
-- Cada fabricación cuesta igual o más que la anterior (se sube por la escalera), así
-- que se busca por bisección la última que compensa. Devuelve cuántas, por qué se
-- para ("margin", "supply" o "max") y el coste { cost, reagents, extra, actions }.
local function VendorCrafts(idea)
  local ctx, recipe, memo = idea.ctx, idea.e.recipe, {}
  local margin = Earn.Margin()
  local function At(n)
    if n == 0 then return { cost = 0 } end
    local r = memo[n]
    if not r then
      r = {}
      r.cost, r.reagents, r.extra, r.actions = ES.Planner.RecipeCost(ctx, recipe, n, {})
      memo[n] = r
    end
    return r
  end
  local function Fits(n)
    local cur, prev = At(n), At(n - 1)
    if not cur.cost or not prev.cost then return false, "supply" end
    if not WithinSupply(ctx, cur.extra) then return false, "supply" end
    local marginal = cur.cost - prev.cost
    if idea.sale - marginal < math.max(MIN_PROFIT, margin * marginal) then return false, "margin" end
    return true
  end
  local ok, why = Fits(1)
  if not ok then return 0, why, { cost = 0 } end
  -- Tope: lo que cabe en VENDOR_TIME_BUDGET de fabricar (577 Linen Bag eran ~40 min),
  -- con lo intermedio: los segundos por fabricación de la idea entera (lo mismo que
  -- mide Earn.Timing), medidos en el tope que saldría sin lo intermedio (en 1, el
  -- redondeo de un intermedio que da 2 contaría una fabricación entera)
  local budget = Earn.VENDOR_TIME_BUDGET
  local own = idea.craftSecs or Earn.CraftSeconds(idea.e.id)
  local max = math.min(VENDOR_MAX, math.max(1, math.floor(budget / own)))
  local ref = At(max).cost and max or 1
  local perCraft = IdeaSeconds(idea, ref, At(ref).actions) / ref
  if perCraft > own then
    max = math.min(max, math.max(1, math.floor(budget / perCraft)))
  end
  if Fits(max) then return max, max < VENDOR_MAX and "time" or "max", At(max) end
  local lo, hi = 1, max
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    if Fits(mid) then lo = mid else hi = mid end
  end
  local _, stop = Fits(hi)
  return lo, stop, At(lo)
end

-- Coste de una idea para las fabricaciones que quiere (idea.wanted), desde cero: lo que
-- ya llevas en las bolsas NO cuenta (Bruno 21-12: «es para fabricar de cero y vender»;
-- sus 12 pociones de maná son para la raid y salía «Ya tienes 12×, anúncialas»). El lote
-- empezado sigue su avance por su cuenta (Earn.StartBatch: have0). El coste de 1 es el de las subastas más baratas;
-- para N hay que subir por la escalera: si a N ya no compensa, se reduce a la mitad.
function Earn.CostIdea(idea)
  local e = idea.e
  idea.have = 0
  idea.craftSecs = idea.craftSecs or Earn.CraftSeconds(e.id)
  if idea.sellWhere == "vendor" then
    -- Lo que ya llevas también se lo vendes: no quita fabricaciones
    local n, limit, at = VendorCrafts(idea)
    idea.crafts, idea.limit, idea.why2, idea.fewer = n, limit, nil, nil
    idea.invest = at.cost or 0
    idea.profit = idea.sale * n - idea.invest
    idea.made, idea.lotProfit, idea.lotInvest = 0, idea.profit, idea.invest
    idea.reagents, idea.extra, idea.actions = at.reagents or {}, at.extra or {}, at.actions
    Earn.Timing(idea)
    return
  end
  local haveCrafts = math.floor(idea.have / math.max(1, e.qty))
  -- Lo que ya tienes anunciado en la AH (del libro de ventas; sin él, de la nota de la app): solo se dice,
  -- no quita fabricaciones. En la 0.80.10 las quitaba y quien vive de una receta se quedaba sin lote
  -- (Discord, Eri 27-12: «i cannot craft anymore bags»; openspec batch-ignores-listed)
  local listed = ES.Sales and ES.Sales.Listed and ES.Sales.Listed(e.itemID)
  if not listed then
    local hint = Earn.SalesHint(e.itemID)
    listed = hint and hint.n or 0
  end
  local n = math.max(0, idea.wanted - haveCrafts)
  idea.listed = listed > 0 and listed or nil
  idea.why2 = haveCrafts > 0 and not idea.cooldown and string.format(L["Ya tienes %d: se fabrican solo las que faltan."], idea.have)
    or (idea.listed and string.format(L["Ya tienes unas %d anunciadas."], idea.listed))
    or nil
  -- Las del lote que ya tienes (las de enfriamiento son de una en una: no hay lote)
  idea.made = idea.cooldown and 0 or haveCrafts
  if n == 0 then
    idea.crafts, idea.invest, idea.profit, idea.reagents, idea.extra = 0, 0, 0, {}, {}
    idea.seconds, idea.gph = 0, nil
    Earn.LotValue(idea)
    return
  end
  local cost, reagents, extra, actions = ES.Planner.RecipeCost(idea.ctx, e.recipe, n, {})
  local start, margin = n, Earn.Margin()
  -- Si una llega a tus mínimos y todas juntas no (los materiales suben), las que lleguen
  if not idea.custom and cost and not Earn.Enough(idea.sale * n - cost, cost, n) and Earn.Enough(idea.sale - e.cost, e.cost, 1) then
    local k = n
    while k > 1 do
      k = math.floor(k / 2)
      local c, r, x, a = ES.Planner.RecipeCost(idea.ctx, e.recipe, k, {})
      if c and Earn.Enough(idea.sale * k - c, c, k) then
        n, cost, reagents, extra, actions = k, c, r, x, a
        break
      end
    end
  end
  -- (cost es el de las n juntas: el margen se mide sobre él, el mínimo por fabricación).
  -- La cantidad elegida por ti no se reduce: se enseña lo que deja, aunque sea poco
  while not idea.custom and n > 1 and (not cost or idea.sale * n - cost < math.max(MIN_PROFIT * n, margin * cost)) do
    n = math.max(1, math.floor(n / 2))
    cost, reagents, extra, actions = ES.Planner.RecipeCost(idea.ctx, e.recipe, n, {})
  end
  idea.fewer = n < start
  idea.crafts = n
  idea.invest = cost or e.cost * n
  idea.profit = idea.sale * n - idea.invest
  Earn.LotValue(idea)
  Earn.Range(idea)
  idea.reagents, idea.extra = reagents or e.reagents, extra or {}
  -- Lo que de verdad se compra: también los materiales de lo que fabricas tú por el
  -- camino (Bolt of Mageweave -> su Mageweave Cloth), no solo los de la receta
  idea.actions = actions
  Earn.Timing(idea)
end

-- El lote entero de una línea de la AH: las que faltan por fabricar (crafts, profit,
-- invest) más las que ya tienes (made), a lo que cuesta una. Es lo que se enseña: al
-- fabricar, las que faltan bajan, pero el lote (y su beneficio) sigue igual. Antes
-- salía el beneficio de las que faltan y bajaba con cada fabricación, como si se
-- perdiera dinero (Discord)
function Earn.LotValue(idea)
  local made, cost = idea.made or 0, idea.e.cost or 0
  idea.lotProfit = (idea.profit or 0) + made * ((idea.sale or 0) - cost)
  idea.lotInvest = (idea.invest or 0) + made * cost
end

-- Rango del beneficio de una línea de la AH (D3): lotProfit es el prudente (precio de 24
-- h); lotProfitNow, al precio de ahora. «Margen
-- fino» (idea.thin): con el precio un 10% más bajo, la línea ya no deja nada: un pequeño
-- undercut se come el beneficio
function Earn.Range(idea)
  idea.lotProfitNow, idea.thin = nil, nil
  if not (idea.saleNow and idea.sale90) then return end
  local units = (idea.crafts or 0) + (idea.made or 0)
  if units <= 0 then return end
  idea.lotProfitNow = idea.lotProfit + (idea.saleNow - idea.sale) * units
  idea.thin = idea.lotProfit + (idea.sale90 - idea.sale) * units < 1 or nil
end

-- Lo que deja una línea del lote: el beneficio del lote entero (lo que fabricas más lo
-- que ya tienes); si ya las tienes todas (no hay que fabricar), lo que dejan las que llevas
function Earn.LineValue(idea)
  if idea.sellWhere == "vendor" then return idea.profit or 0 end
  if idea.crafts and idea.crafts > 0 then return idea.lotProfit or idea.profit or 0 end
  return (idea.e.profit or 0) * math.floor((idea.have or 0) / math.max(1, idea.e.qty))
end

-- ¿Llega una línea a los mínimos de la cabecera? En la AH, en oro por fabricación y en retorno; al
-- vendedor (venta segura, cientos de una vez), el oro de la línea entera
function Earn.MeetsMin(idea)
  local value = Earn.LineValue(idea)
  local n = (idea.crafts or 0) + (idea.made or 0)
  if idea.sellWhere == "vendor" or n <= 0 then return value >= Earn.MinLineProfit() end
  return Earn.Enough(value, idea.lotInvest or idea.invest or 0, n)
end
-- Lo mismo sin costear la línea: con lo que deja una fabricación
local function UnitMeetsMin(e, unit, sellWhere, crafts)
  if sellWhere == "vendor" then return unit * crafts >= Earn.MinLineProfit() end
  return Earn.Enough(unit, e.cost or 0, 1)
end

-- Todas las ideas, ordenadas por puntuación. Caché por escaneo, reputación,
-- ventas propias y día (las recetas conocidas cambian poco; se vacía en RefreshAllViews).
local cache
-- Lo caro (Planner:RecipeMarket: el coste de cada receta, ~10 ms por profesión) no
-- depende de tus bolsas: se guarda por profesión hasta otro escaneo, otra reputación,
-- otra AH o el historial nuevo. Cambiar las bolsas (cada fabricación) solo rehace las
-- ideas (~2 ms): antes se rehacía todo, ~20 ms por fabricación con la profesión abierta.
-- `keepMarket`: solo las ideas (bolsas, cantidades); sin él, todo (aprendes una receta,
-- escaneo nuevo...)
local marketMemo = {}
-- Horas de las subastas con las que se descuenta el depósito: 24 h. El lote se vende de
-- una sola forma (openspec realistic-earn-sale-price): anunciar al precio al que se suele
-- vender en un día y esperar, sin perseguir a la más barata (Discord: 17g proyectados que
-- se quedaron en menos de 5g a base de undercuts). Las mismas a las que anuncia el
-- asistente del lote (ES.Assistant.BatchHours). Turtle Scale Helm, 77s 80c en el vendedor:
-- 46s 68c de depósito por casco a 24 h. Desde el 21-12 no se resta (se devuelve al vender):
-- se enseña como lo que se arriesga (Earn.DEPOSIT_RISK)
Earn.WAIT_HOURS = 24
Earn.DEPOSIT_RISK = true -- (pruebas y tooltip: el depósito no se resta del beneficio)
function Earn.DepositHours()
  return Earn.WAIT_HOURS
end

-- Precio al que anunciar (por unidad) con el mínimo de ahora `currentMin`: el de 24 h
-- (Market:P24). Devuelve el precio, el de «ahora» (igual que la más barata, o el
-- realista si está inflado: Market.ListPrice) y el P24
function Earn.ListPriceFor(itemID, currentMin, fair)
  if not currentMin then return nil end
  fair = fair or ES.Market:FairPrice(itemID, currentMin)
  local now = ES.Market.ListPrice(fair) or math.max(1, math.floor(currentMin))
  local p24 = ES.Market:P24(itemID, currentMin)
  return p24 and math.min(p24.price, now) or now, now, p24
end

-- Lo que deja vender en la AH una receta de Planner:RecipeMarket (`e`) al precio de 24 h:
-- { list (precio al que anunciar), now (al precio de ahora), source ("tsm",
-- "history", "none"), cut (recortado al habitual), low / high / low90 (neto por unidad:
-- prudente, al precio de ahora y con el precio un 10% más bajo), sellWhere, profit (por
-- fabricación, con el prudente) }, o nil si no se vende en la AH. Si lo prudente no
-- llega a lo del vendedor, al vendedor
function Earn.Pricing(e)
  if e.sellWhere ~= "ah" or not e.ahMin then return nil end
  local list, now, p24 = Earn.ListPriceFor(e.itemID, e.ahMin, e.fair)
  -- (el depósito no se resta: se devuelve al vender; es un riesgo, no un coste)
  local cut = e.cut or 0.05
  local function Net(x) return x * (1 - cut) end
  local p = { list = list, now = now, source = p24 and p24.source or "none", cut = p24 and p24.cut or nil,
    usual = p24 and p24.usual, low = Net(list), high = Net(now), low90 = Net(list * 0.9) }
  p.sellWhere = p.low > (e.vendor or 0) and "ah" or "vendor"
  p.profit = math.max(p.low, e.vendor or 0) * (e.qty or 1) - (e.cost or 0)
  return p
end

-- ¿Aguanta? (openspec earn-hold-up-and-hierarchy, D1). Una receta de la AH entra en el
-- lote solo si también da beneficio con los precios habituales (la mediana de los
-- mínimos de cada uno de tus últimos días de escaneo, Market:ReferencePrice): el producto
-- vendido a la suya y cada material que se compra entero en la AH a la suya. Con la
-- mediana del producto, el precio de venta ya no podía pasar de lo habitual (P24); lo
-- que nadie miraba eran los materiales: uno muy por debajo de lo de siempre (una subasta
-- suelta, la Strider Meat a 21c de Discord) hacía rentable una receta por un precio de un
-- momento que puede no estar al ir a comprar. Sin mediana del producto (escaneo de un
-- solo día), como antes: true. Los materiales sin mediana, al precio de ahora
function Earn.HoldsUp(e)
  if not (e and e.itemID and e.cost) then return true end
  local M = ES.Market
  local ref = M:ReferencePrice(e.itemID)
  if not ref or ref <= 0 then return true end
  local cost = 0
  for _, rg in ipairs(e.reagents or {}) do
    local c = rg.cost or 0
    local kinds = rg.kinds or {}
    local onlyAH = kinds.ah and true or false
    for k in pairs(kinds) do if k ~= "ah" then onlyAH = false end end
    if onlyAH and (rg.qty or 0) > 0 then
      local r = M:ReferencePrice(rg.item)
      if r and r > 0 then c = r * rg.qty end
    end
    cost = cost + c
  end
  local sale = ref * (1 - (e.cut or 0.05)) * (e.qty or 1) -- (sin depósito: se devuelve al vender)
  return sale - cost >= math.max(MIN_PROFIT, cost * Earn.Margin())
end

-- Paga hasta (D2): el precio por unidad más alto de un material de la AH (`b`: per por
-- fabricación, unit) con el que la línea (`idea`, `crafts` fabricaciones) sigue llegando
-- al mínimo, con los demás materiales a su precio. Nunca por debajo del de ahora
function Earn.PayUpTo(idea, crafts, b)
  local per = tonumber(b and b.per) or 0
  if per <= 0 then return nil end
  crafts = math.max(1, crafts or idea.crafts or 1)
  local sale = idea.sale or 0
  local cost = (idea.invest or 0) / crafts
  local vendor = idea.sellWhere == "vendor"
  local need = math.max(MIN_PROFIT, Earn.MinLineProfit() / (vendor and math.max(1, crafts + (idea.made or 0)) or 1))
  local cMax = math.min(sale / (1 + (vendor and Earn.Margin() or math.max(Earn.Margin(), Earn.MinReturn() / 100))), sale - need)
  local unit = tonumber(b.unit) or 0
  return math.max(math.floor(unit + 0.5), math.floor(unit + (cMax - cost) / per))
end
ES.MemPart("Ganar dinero: ideas y costes por profesión", function() return { cache, marketMemo } end)
function Earn:Clear(keepMarket)
  cache = nil
  if not keepMarket then marketMemo = {} end
end

-- Estaciones de campamento que se fabrican o se compran (foco -> objeto que la pone):
-- Ganar dinero cuenta lo que cuesta una en el lote que la usa (openspec
-- earn-camp-stations, Bruno 15-12: «si gano 50s por frasco y la estación cuesta 1g, con
-- 2 frascos vendidos ya la he pagado»)
Earn.STATION_ITEMS = {
  [663] = 279990, -- Alchemy Laboratory
  [2248] = 279970, -- Fermenter
  [2249] = 279941, -- Tanning Rack
  [2250] = 279943, -- Spinning Wheel
  [2257] = 279982, -- Iron Oven
  [2259] = 279952, -- Molten Foundry (smelting only: Smelt Heavy Thorium)
  [2261] = 279955, -- Master Forge
  [2264] = 279945, -- Sewing Machine
  [2265] = 279959, -- Loom
  [2266] = 279987, -- Arcane Forge
  [2267] = 279989, -- Anarchist's Workbench
}
-- El objeto de la estación de campamento que pide la receta, o nil (sin estación, de sitio
-- fijo o sin objeto conocido)
function Earn.StationItem(r, id)
  local D = ES.Data
  local focus = D.StationRecipes and D.StationRecipes[id] or r and r.station
  local f = focus and D.StationFoci and D.StationFoci[focus]
  if not (f and f[1] == "camp") then return nil end
  return Earn.STATION_ITEMS[focus]
end

-- Lo que cuesta tener la estación para el lote: nada si ya llevas una; si no, lo más
-- barato entre comprarla en la AH y fabricarla (si sabes su receta) con los materiales
-- de la AH. nil si no se sabe
function Earn.StationCost(item)
  if not item then return nil end
  if ES:ItemCount(item) > 0 then return 0 end
  local scan = ES:CurrentScan()
  local items = scan and type(scan.items) == "table" and scan.items or {}
  local best = items[item] and items[item].minUnit or nil
  for _, prof in ipairs(ES.PROFESSIONS or {}) do
    local data = ES.Data[prof.key]
    for rid, r in pairs(data and data.recipes or {}) do
      if r.out and r.out[1] == item and ES:IsRecipeKnown(rid) then
        local c = 0
        for _, rg in ipairs(r.r or {}) do
          local x = items[rg[1]]
          local v = x and x.minUnit or ES.Data.VendorPrices and ES.Data.VendorPrices[rg[1]]
          if not v then c = nil break end
          c = c + v * rg[2]
        end
        if c and (not best or c < best) then best = c end
      end
    end
  end
  return best and math.floor(best + 0.5) or nil
end

-- Receta con estación que Ganar dinero sí propone: sabida y de objeto azul o épico, o
-- sabida y de una estación de campamento que se puede tener (se cuenta su coste)
-- Con enfriamiento, también en un sitio fijo, la sepas o no: Mooncloth pide un Moonwell, pero es un viaje cada
-- varios días y no un lote (openspec earn-mooncloth-moonwell). La fila lo dice (ES.UI.EarnPlaceTag)
local function KeepStation(r, id)
  if ES.Planner.Cooldown(r, id) then return true end
  if not ES:IsRecipeKnown(id) then return false end
  return (r.oq or 1) >= 3 or Earn.StationItem(r, id) ~= nil
end
Earn.KeepStation = KeepStation

-- En el lote, la primera línea que pide una estación de campamento paga una (las demás
-- del mismo lote la usan): se suma a lo que invierte y se resta de lo que deja.
-- `charged`: estaciones ya pagadas en este lote. Devuelve el objeto si la ha pagado
function Earn.ChargeStation(idea, charged)
  idea.stationItem, idea.stationCost = nil, nil
  local e = idea.e
  local item = e and e.recipe and Earn.StationItem(e.recipe, e.id)
  if not item or charged[item] or (idea.crafts or 0) <= 0 then return nil end
  local cost = Earn.StationCost(item)
  if not cost or cost <= 0 then return nil end
  idea.stationItem, idea.stationCost = item, cost
  idea.invest = (idea.invest or 0) + cost
  idea.profit = (idea.profit or 0) - cost
  idea.lotInvest = (idea.lotInvest or 0) + cost
  idea.lotProfit = (idea.lotProfit or 0) - cost
  return item
end

-- Nombre de la estación que pide la receta (el del objeto que la pone, traducido, si
-- se sabe; si no, el de Data/Stations.lua cuando es seguro), o nil
function Earn.StationName(r, id)
  local D = ES.Data or {}
  local focus = D.StationRecipes and D.StationRecipes[id] or r and r.station
  if not focus then return nil end
  local st = D.Stations and D.Stations[focus]
  -- (Forever es un cliente moderno sin GetItemInfo global: C_Item.GetItemInfo. Con la
  -- global a secas, error al pasar el ratón por una receta con estación, Bruno 21-12)
  local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = st and st.item and GetInfo and GetInfo(st.item)
  if name then return name end
  local f = D.StationFoci and D.StationFoci[focus]
  return f and f[2] and not f[2]:find("?", 1, true) and f[2] or nil
end

local function RecipeMarketFor(profKey, data, scan)
  -- Icono de misión de la profesión desactivado: tampoco se proponen las recetas de
  -- misión ni las de instructor que piden antes una misión que no has hecho (spec
  -- recipe-requirements); lo desbloqueado va en la clave
  local settings = ES.db.prof and ES.db.prof[profKey]
  local noQuests = settings and settings.useQuests == false or nil
  local hours = Earn.DepositHours()
  local key = table.concat({ scan and scan.time or 0, ES:RealmKey(), ES.repStamp or "", tostring(ES:IsNeutralAH()), hours,
    ES.Market:Index().stamp or "", ES.SpecStamp and ES:SpecStamp() or "", tostring(noQuests),
    ES.Planner.UnlockStamp(data) }, ":")
  local m = marketMemo[profKey]
  if m and m.key == key then
    m.ctx.used = {} -- (lo que compró el lote anterior no cuenta: se vuelve a repartir)
    return m.entries, m.ctx
  end
  local entries, ctx = ES.Planner:RecipeMarket(data, {
    hours = hours, neutral = ES:IsNeutralAH(), noQuests = noQuests,
    sourcedScrolls = ES.Waypoints.SOURCED_PROFESSIONS[profKey] or nil,
    -- Lo intermedio, solo con recetas que sabes: lo que no sepas hacer se compra hecho
    knownProducers = true,
    -- Ni las que piden una estación de campamento o de un sitio fijo (Fermenter, Moonwell...):
    -- como las rutas (openspec route-crafting-stations)
    noStations = true,
    -- …salvo las azules y épicas que ya sabes (Master Forge, Sewing Machine, Black Anvil):
    -- quien las sabe suele tener la estación a mano, y sin ellas Ganar dinero se quedó sin
    -- casi ninguna épica en 0.78.0 (seguidor: «ya no me ofrece recetas azules ni épicas»;
    -- openspec earn-known-station-recipes). El tooltip dice qué estación piden
    keepStation = KeepStation,
    -- El depósito, como riesgo y no como coste: se devuelve al vender (Bruno 21-12; Discord:
    -- Turtle Scale Gloves, ~21s de depósito por guante, fuera del lote). Earn.Pricing igual
    depositRisk = true,
  })
  -- (si faltaba algún precio de vendedor, se guarda igual y se tira cuando el juego
  -- mande objetos: abajo. Sin guardar, un objeto que no llegue nunca la dejaba sin caché)
  marketMemo[profKey] = { key = key, entries = entries, ctx = ctx, pending = ctx.pendingInfo }
  return entries, ctx
end
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "GET_ITEM_INFO_RECEIVED")
  f:SetScript("OnEvent", function()
    for profKey, m in pairs(marketMemo) do
      if m.pending then marketMemo[profKey] = nil cache = nil end
    end
  end)
end
-- Lo que llevas cambia cuántas hay que fabricar
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "BAG_UPDATE_DELAYED")
  f:SetScript("OnEvent", function() cache = nil end)
end

-- De lo que hay que comprar (Earn.Shopping), lo que ya tienes (bolsas, y lo comprado
-- que viene por correo: lo mismo que descuenta la Lista de compra) y lo que vale:
-- { value, items = { { itemID, n, value } } }. Solo informa de lo que pagarás de
-- verdad: el beneficio sigue contando tus materiales a precio de la AH (venderlos es
-- la alternativa; contarlos gratis hacía rentable gastar materiales caros en cosas
-- que valen menos). Se calcula al pintar: las bolsas cambian y las ideas van en caché
function Earn.FromBags(shopping)
  local res = { value = 0, items = {} }
  for _, n in ipairs(shopping or {}) do
    if n.source == "ah" or n.source == "vendor" then
      local have = (ES.HaveForShopping and ES:HaveForShopping(n.itemID)) or ES:ItemCount(n.itemID) or 0
      local use = math.min(have, math.ceil((n.quantity or 0) - 0.001))
      if use > 0 then
        local v = use * (n.unit or 0)
        res.value = res.value + v
        res.items[#res.items + 1] = { itemID = n.itemID, n = use, value = v }
      end
    end
  end
  table.sort(res.items, function(a, b) return a.value > b.value end)
  return res
end

-- Lo que hay que comprar (AH y vendedor) para unas ideas ya costeadas, juntando cada
-- material: { itemID, quantity, total, source, unit }, de más a menos caro.
-- list.conv: los intermedios que fabricas por el camino (Planner.Conversions), para que
-- la Lista de compra cuente lo que ya llevas de ellos como su material. Discord: 34 Bolt
-- of Runecloth en las bolsas y la lista del lote seguía pidiendo los 500 Runecloth de
-- los 100 Bolts de las Runecloth Reagent Bag (la de la ruta sí los contaba)
function Earn.Shopping(ideas)
  local need, list = {}, {}
  local crafted, craftedOf = {}, {}
  local function Need(itemID, source, qty, cost)
    local n = need[itemID]
    if not n then
      n = { itemID = itemID, quantity = 0, total = 0, source = source }
      need[itemID] = n
    end
    n.quantity = n.quantity + qty
    n.total = n.total + cost
  end
  for _, idea in ipairs(ideas) do
    -- (la estación de campamento que paga esta línea: Earn.ChargeStation)
    if idea.stationItem and (idea.stationCost or 0) > 0 then Need(idea.stationItem, "ah", 1, idea.stationCost) end
    if idea.actions then
      -- Las compras (AH y vendedor) de todas sus fabricaciones, también las de los
      -- materiales que fabricas tú (un Bolt of Mageweave se compra como Mageweave Cloth)
      local ctx = idea.ctx
      for _, a in ipairs(idea.actions) do
        if a.kind == "ah" or a.kind == "vendor" then
          Need(a.item, a.kind, a.qty, a.cost or 0)
        elseif a.kind == "craft" and a.item ~= idea.itemID and (a.qty or 0) > 0 and ctx then
          -- (las de otra profesión, Smelt Mithril para Herrería, están en ctx.foreign)
          local r = (ctx.data and ctx.data.recipes and ctx.data.recipes[a.recipe]) or (ctx.foreign and ctx.foreign[a.recipe])
          if r and r.r and r.out then
            local c = craftedOf[a.item]
            if not c then
              c = { itemID = a.item, recipe = r, quantity = 0 }
              craftedOf[a.item] = c
              crafted[#crafted + 1] = c
            end
            c.quantity = c.quantity + a.qty
          end
        end
      end
    else
      -- idea.reagents ya va para todas sus fabricaciones
      for _, rg in ipairs(idea.reagents or {}) do
        Need(rg.item, rg.kinds.ah and "ah" or rg.kinds.vendor and "vendor" or "craft", rg.qty, rg.cost)
      end
    end
  end
  for _, n in pairs(need) do
    n.unit = n.total / math.max(1, n.quantity)
    list[#list + 1] = n
  end
  table.sort(list, function(a, b) return a.total > b.total end)
  if #crafted > 0 then
    for _, c in ipairs(crafted) do c.quantity = math.ceil(c.quantity - 0.001) end
    list.conv = ES.Planner.Conversions({ crafted = crafted })
  end
  return list
end

---------------------------------------------------------------------------
-- El lote empezado (openspec start-money-batch): «Empezar lote» fija las líneas del
-- lote de hoy y ya no cambian con un escaneo nuevo ni con lo que llevas. Por personaje:
--   ES.charData.batch = { started, scanTime, assistantHidden, lines = { { recipeID,
--     profKey, itemID, qty (unidades por fabricación), crafts, done, sellWhere, price
--     (por unidad: el de anunciar o el del vendedor), have0 (lo que llevabas al
--     empezar), sale, invest, profit,
--     buy = { { itemID, per, source, unit } } (lo que compra cada fabricación),
--     made = { { itemID, recipeID, per } } (los intermedios de cada fabricación),
--     station = { itemID, unit } (la estación de campamento que pide, si el lote compra una) } },
--     stationHad = { [itemID] = true } (estaciones que ya has llevado: Earn.NoteStations) }
-- El avance (done) cuenta fabricaciones (Earn.BatchCrafted), no lo que llevas: anunciar
-- o vender lo fabricado no lo deshace. Lo que pide su Lista de compra: Shopping.BatchList
---------------------------------------------------------------------------
-- (lo guardado roto, como si no hubiera lote: cada línea con su receta, su producto y
-- sus fabricaciones)
local function ValidBatch(b)
  if type(b) ~= "table" or type(b.lines) ~= "table" or not b.lines[1] then return false end
  for _, line in ipairs(b.lines) do
    if type(line) ~= "table" or type(line.recipeID) ~= "number" or type(line.itemID) ~= "number"
        or type(line.crafts) ~= "number" then
      return false
    end
    if type(line.done) ~= "number" then line.done = 0 end
    if type(line.buy) ~= "table" then line.buy = {} end
    if type(line.made) ~= "table" then line.made = {} end
  end
  if type(b.started) ~= "number" then b.started = 0 end
  return true
end
function Earn.ActiveBatch()
  local b = type(ES.charData) == "table" and ES.charData.batch
  if ValidBatch(b) then return b end
  return nil
end

-- Precio por unidad al que anunciar lo de una línea del lote (openspec
-- batch-post-current-price): el del último escaneo, como la venta de la ruta (1 cobre por
-- debajo de la más barata, o el realista si está inflado). Un lote dura horas o días: con
-- el guardado al empezar se anunciaba al precio de entonces. Sin el objeto en el escaneo,
-- el de cuando empezaste. Devuelve el precio de ahora y el de cuando empezaste
-- (el precio de 24 h). Con la más barata ya comprobada en la AH (Earn.LiveLast), igualándola: lo
-- que enseña la fila es a lo que se publica. Devuelve el precio de ahora, el de cuando empezaste y,
-- si se comprobó, { live, dip, planned }
function Earn.BatchPostPrice(line)
  local start = tonumber(line.price) or 0
  local scan = ES:CurrentScan()
  local entry = scan and type(scan.items) == "table" and scan.items[line.itemID]
  local planned = entry and entry.minUnit and Earn.ListPriceFor(line.itemID, entry.minUnit) or start
  local live = Earn.LiveLast(line.itemID)
  if live ~= nil then
    local price, dip, alt = Earn.LiveDecision(planned, live)
    return dip and alt or price, start, { live = live, dip = dip, planned = planned }
  end
  return planned, start
end

---------------------------------------------------------------------------
-- Precios en vivo (D4): la más barata de otros, buscada en la AH (ES:LiveMinPrice). Con ella se
-- publica, siempre por AuctionSell.Post (openspec one-post-flow)
---------------------------------------------------------------------------
-- Un precio comprobado vale LIVE_FRESH s para anunciar con un clic. Con la AH abierta, cada
-- fila se comprueba sola una vez (Sell:AutoCheck) y otra vez al pasar el ratón por ella si
-- ya caducó (Sell.CheckNow): nunca se anuncia con un precio viejo (Bruno 16-12: «tiene que
-- detectar igualmente si hay un undercut»). Ya no se repasan solas cada LIVE_REFRESH s: eso
-- buscaba en la AH sin parar (un jugador, 19-12)
Earn.LIVE_FRESH = 30
Earn.LIVE_DIP = 0.95
-- itemID -> { min (o false: nadie más lo vende), at }. Guardada sin enseñar (`held`): lo que siguen
-- enseñando las filas, en `was` y `wasAt`, hasta Earn.ApplyLive
local liveCache = {}
function Earn.ClearLive() liveCache = {} end

-- El precio en vivo de hace menos de LIVE_FRESH s: la más barata de otros, false si no hay
-- ninguna de otros, nil si no se ha buscado (o no se pudo)
function Earn.LiveFresh(itemID)
  local c = liveCache[itemID]
  if c and time() - c.at <= Earn.LIVE_FRESH then return c.min end
  return nil
end
-- Segundos desde que se comprobó (nil: nunca o caducado)
function Earn.LiveAge(itemID)
  local c = liveCache[itemID]
  if c and time() - c.at <= Earn.LIVE_FRESH then return time() - c.at end
  return nil
end
-- La última más barata comprobada aunque tenga más de LIVE_FRESH s (hasta LIVE_KEEP), para
-- decidir AH o vendedor en el Inventario y la ventana de vender. Con LiveFresh, a los 30 s
-- se volvía al precio del escaneo: lo que la comprobación había pasado al vendedor salía
-- otra vez en la ventana un segundo y se iba (Bruno 18-12, Journeyman's Backpack). Para
-- anunciar sigue mandando LiveFresh (Sell.Post vuelve a mirar la AH)
Earn.LIVE_KEEP = 600
function Earn.LiveLast(itemID)
  local c = liveCache[itemID]
  if not c then return nil end
  local min, at = c.min, c.at
  if c.held then min, at = c.was, c.wasAt end
  if at and time() - at <= Earn.LIVE_KEEP then return min end
  return nil
end
-- `held`: sirve ya para publicar (LiveFresh), pero las filas no cambian hasta ApplyLive
function Earn.SetLive(itemID, min, held)
  if min == nil then
    if not held then liveCache[itemID] = nil end
    return
  end
  local new = { min = min, at = time() }
  if held then
    local c = liveCache[itemID]
    new.held = true
    if c and c.held then new.was, new.wasAt = c.was, c.wasAt elseif c then new.was, new.wasAt = c.min, c.at end
  end
  liveCache[itemID] = new
end
-- Las filas pasan a enseñar lo comprobado de `list` (itemID o { itemID }). ¿Cambia algo?
local function IDOf(v) return type(v) == "table" and v.itemID or v end
function Earn.ApplyLive(list)
  local changed = false
  for _, v in ipairs(list) do
    local id = IDOf(v)
    local c = liveCache[id]
    if c and c.held then
      if Earn.LiveLast(id) ~= c.min then changed = true end
      c.held, c.was, c.wasAt = nil, nil, nil
    end
  end
  return changed
end
function Earn.HasHeld(list)
  for _, v in ipairs(list) do
    local c = liveCache[IDOf(v)]
    if c and c.held then return true end
  end
  return false
end

-- A cuánto anunciar con lo que contabas (`planned`, por unidad) y la más barata de ahora
-- (`live`; false: nadie más). Devuelve precio, dip (ha bajado mucho: preguntar) y alt
-- (igualando, para la pregunta): se iguala a la más barata, nunca 1 cobre por debajo
-- (Discord 15-12: «anunciar a -1c por defecto hunde los precios de la AH»). Si hay hueco por
-- encima, sube hasta ella (más dinero); si está un poco por debajo (hasta LIVE_DIP),
-- igualarla (se vende igual); si está mucho más abajo, tu precio y se pregunta
function Earn.LiveDecision(planned, live)
  if not live then return planned, false end
  -- (1 cobre menos si lo pide el selector de la ventana de vender: AuctionSell.PriceMode)
  local cut = ES.db and ES.db.postPrice == "undercut" and 1 or 0
  local match = math.max(1, math.floor(live) - cut)
  local dip = live < planned * Earn.LIVE_DIP
  if match >= planned then return match, false, match end
  if not dip then return match, false, match end
  return planned, true, match
end

-- Clic de «Anunciar» de una línea del lote (`bl`) con `n` unidades. `done`: repintar. Lo decide y
-- lo publica AuctionSell.Post, como en los demás sitios
function Earn.PostBatchLine(bl, n, done)
  local hours = ES.Assistant and ES.Assistant.BatchHours and ES.Assistant.BatchHours() or Earn.DepositHours()
  return ES.AuctionSell.Post(bl.itemID, n, ES.Ledger.PostPrice((Earn.BatchPostPrice(bl))), hours, done, nil, "batch")
end

-- Las líneas que se fijan de unas ideas ya costeadas (el lote de hoy): las que aún
-- tienen fabricaciones. Lo que compra cada una se reparte por fabricación (sus acciones
-- entre sus fabricaciones): aquí solo hacen falta cantidades (D1)
function Earn.BatchLinesFrom(ideas)
  local lines = {}
  -- La estación de campamento la paga una línea (Earn.ChargeStation) y la usan todas las que
  -- la piden: cada una la apunta, por si la que la pagaba se queda sin fabricaciones. No va
  -- en `buy`, que es por fabricación: es una para todo el lote (Shopping.BatchList)
  local stationCost = {}
  for _, idea in ipairs(ideas or {}) do
    if idea.stationItem and (idea.stationCost or 0) > 0 then stationCost[idea.stationItem] = idea.stationCost end
  end
  for _, idea in ipairs(ideas or {}) do
    local e, crafts = idea.e, idea.crafts or 0
    if crafts > 0 and e and e.id and e.itemID then
      local line = { recipeID = e.id, profKey = idea.profKey, itemID = e.itemID, qty = math.max(1, e.qty or 1),
        crafts = crafts, done = 0, sellWhere = idea.sellWhere,
        price = idea.sellWhere == "ah" and idea.price or e.vendor or 0,
        have0 = ES:ItemCount(e.itemID) or 0, sale = idea.sale, invest = idea.invest, profit = idea.profit,
        buy = {}, made = {},
        -- (el aviso de la fila, como al empezarlo: EarnUI AlertTag)
        inflated = idea.sellWhere == "ah" and e.fair and e.fair.inflated and true or nil,
        cooldown = idea.cooldown and true or nil }
      local station = Earn.StationItem(e.recipe, e.id)
      if station and stationCost[station] then line.station = { itemID = station, unit = stationCost[station] } end
      local buyOf, madeOf = {}, {}
      local function Buy(itemID, source, qty, cost)
        local b = buyOf[itemID]
        if not b then
          b = { itemID = itemID, per = 0, source = source, cost = 0 }
          buyOf[itemID] = b
          line.buy[#line.buy + 1] = b
        end
        b.per = b.per + qty / crafts
        b.cost = b.cost + (cost or 0)
      end
      if idea.actions then
        for _, a in ipairs(idea.actions) do
          if (a.kind == "ah" or a.kind == "vendor") and (a.qty or 0) > 0 then
            Buy(a.item, a.kind, a.qty, a.cost)
          elseif a.kind == "craft" and a.item ~= e.itemID and (a.qty or 0) > 0 and a.recipe then
            local m = madeOf[a.item]
            if not m then
              m = { itemID = a.item, recipeID = a.recipe, per = 0 }
              madeOf[a.item] = m
              line.made[#line.made + 1] = m
            end
            m.per = m.per + a.qty / crafts
          end
        end
      else
        -- (sin acciones: los materiales de la receta, ya para todas sus fabricaciones)
        for _, rg in ipairs(idea.reagents or {}) do
          local source = rg.kinds and (rg.kinds.ah and "ah" or rg.kinds.vendor and "vendor")
          if source and (rg.qty or 0) > 0 then Buy(rg.item, source, rg.qty, rg.cost) end
        end
      end
      for _, b in ipairs(line.buy) do
        b.unit = b.cost / math.max(1e-9, b.per * crafts)
        b.cost = nil
        -- (lo de la AH, hasta dónde se puede pagar: Earn.PayUpTo)
        if b.source == "ah" then b.max = Earn.PayUpTo(idea, crafts, b) end
      end
      lines[#lines + 1] = line
    end
  end
  return lines
end

-- Ganar dinero, la Lista de compra y el asistente, después de un cambio del lote
function Earn.BatchChanged()
  if ES.RenderEarn then pcall(ES.RenderEarn, ES) end
  if ES.RenderShopping then pcall(ES.RenderShopping, ES) end
  if ES.Assistant and ES.Assistant.Refresh then pcall(ES.Assistant.Refresh) end
  if ES.CraftWindow and ES.CraftWindow.Refresh then pcall(ES.CraftWindow.Refresh, ES.CraftWindow) end
end

-- Empieza el lote de hoy (el que enseña Ganar dinero). nil sin líneas o con uno ya empezado
function Earn.StartBatch()
  if type(ES.charData) ~= "table" or Earn.ActiveBatch() then return nil end
  local res = Earn:Ideas()
  local lines = Earn.BatchLinesFrom(res.batch)
  if not lines[1] then return nil end
  local batch = { started = time(), scanTime = res.scanTime, lines = lines }
  ES.charData.batch = batch
  ES:Print(L["Lote empezado: su lista está en la Lista de compra y el asistente te guía."])
  if ES.FlashTab then pcall(ES.FlashTab, ES, "shopping", true) end
  Earn.BatchChanged()
  return batch
end

-- Deja el lote (o lo termina: `finished`). Su lista sale de la Lista de compra
-- Terminado, queda apuntado en ES.charData.lastBatch = { started, finished, day
-- ("%Y-%m-%d"), lines, invest, profit (lo previsto al empezar), assistantHidden }: Ganar
-- dinero dice que el de hoy ya está hecho y el asistente lo cierra con un último paso
function Earn.StopBatch(finished)
  if type(ES.charData) ~= "table" or not ES.charData.batch then return end
  local batch = ES.charData.batch
  if finished then
    local invest, profit = 0, 0
    for _, line in ipairs(batch.lines or {}) do
      invest, profit = invest + (tonumber(line.invest) or 0), profit + (tonumber(line.profit) or 0)
    end
    local now = time()
    local day = Earn.Day(now)
    ES.charData.lastBatch = { started = batch.started, finished = now, day = day,
      lines = #(batch.lines or {}), invest = invest, profit = profit }
    -- (y en el calendario de Ganar dinero: Earn.BatchDay)
    local history = type(ES.charData.batchHistory) == "table" and ES.charData.batchHistory or {}
    ES.charData.batchHistory = history
    local d = history[day] or { batches = 0, lines = 0, invest = 0, profit = 0 }
    history[day] = d
    d.batches, d.lines = d.batches + 1, d.lines + #(batch.lines or {})
    d.invest, d.profit = d.invest + invest, d.profit + profit
  end
  ES.charData.batch = nil
  ES:Print(finished and L["Lote terminado: todo fabricado y anunciado o vendido."] or L["Has dejado el lote."])
  Earn.BatchChanged()
end

-- Día "%Y-%m-%d" de un momento, con el reloj del ordenador (date() del juego; fuera del
-- juego, os.date)
function Earn.Day(when)
  local fmt = date or (os and os.date)
  return fmt and fmt("%Y-%m-%d", when or time()) or ""
end

-- El último lote terminado (Earn.StopBatch), o nil. today: solo si fue hoy
function Earn.LastBatch(today)
  local last = type(ES.charData) == "table" and ES.charData.lastBatch
  if type(last) ~= "table" or type(last.finished) ~= "number" then return nil end
  if today and last.day ~= Earn.Day(time()) then return nil end
  return last
end

-- Lo de un día del calendario ("%Y-%m-%d"): { batches, lines, invest, profit } de los
-- lotes que terminaste ese día (Earn.StopBatch), o nil
function Earn.BatchDay(day)
  local history = type(ES.charData) == "table" and ES.charData.batchHistory
  local d = type(history) == "table" and history[day]
  return type(d) == "table" and d or nil
end

-- La racha (openspec earn-streak): días seguidos con un lote terminado, con cualquier personaje. Hoy aún no cuenta en
-- contra, y un día sin nada rentable que proponer (streakOff) ni suma ni la rompe.
-- { days, today (¿hoy ya?), total (lotes), filled (0..5, los segmentos) }
Earn.STREAK = 5
function Earn.Streak()
  local done, total = {}, 0
  for _, c in pairs(type(ES.db.characters) == "table" and ES.db.characters or {}) do
    for day, d in pairs(type(c) == "table" and type(c.batchHistory) == "table" and c.batchHistory or {}) do
      local n = type(d) == "table" and tonumber(d.batches) or 0
      if n > 0 then done[day], total = true, total + n end
    end
  end
  local off = type(ES.db.streakOff) == "table" and ES.db.streakOff or {}
  local today = Earn.Day(time())
  local n, day = done[today] and 1 or 0, today
  while true do
    day = ES.GoldBook.AddDays(day, -1)
    if day and done[day] then n = n + 1 elseif not (day and off[day]) then break end
  end
  return { days = n, today = done[today] or false, total = total, filled = n > 0 and (n - 1) % Earn.STREAK + 1 or 0 }
end

-- Con precios de hoy, ¿había hoy algún lote que hacer? Si en algún momento lo hubo, el día cuenta
function Earn.StreakNote(res, any)
  local today = Earn.Day(time())
  if not res.scanTime or Earn.Day(res.scanTime) ~= today or #res.profs == 0 or res.known == 0 then return end
  local off = type(ES.db.streakOff) == "table" and ES.db.streakOff or {}
  if off[today] == nil or any then off[today] = not any end
  local old = ES.GoldBook.AddDays(today, -400)
  for d in pairs(off) do if type(d) ~= "string" or d < old then off[d] = nil end end
  ES.db.streakOff = off
end

-- Fabricaciones que quedan de una línea
function Earn.BatchLeft(line)
  return math.max(0, (line.crafts or 0) - (line.done or 0))
end

-- Estaciones de campamento que aún hay que tener para el lote: { { itemID, unit } }, una de
-- cada aunque la pidan varias líneas. Se gasta al ponerla: si ya la llevaste y no está en
-- las bolsas, o ya has fabricado algo con ella, está puesta y no se compra otra
function Earn.BatchStations(batch)
  local list, seen, used = {}, {}, {}
  for _, line in ipairs(batch.lines) do
    local st = line.station
    if type(st) == "table" and st.itemID and (line.done or 0) > 0 then used[st.itemID] = true end
  end
  local had = type(batch.stationHad) == "table" and batch.stationHad or {}
  for _, line in ipairs(batch.lines) do
    local st = line.station
    if type(st) == "table" and type(st.itemID) == "number" and not seen[st.itemID] and Earn.BatchLeft(line) > 0 then
      seen[st.itemID] = true
      local placed = (used[st.itemID] or had[st.itemID]) and (ES:ItemCount(st.itemID) or 0) == 0
      if not placed then list[#list + 1] = { itemID = st.itemID, unit = tonumber(st.unit) or 0 } end
    end
  end
  return list
end

-- Apunta las estaciones del lote que llevas en las bolsas (Earn.BatchStations)
function Earn.NoteStations()
  local batch = Earn.ActiveBatch()
  for _, line in ipairs(batch and batch.lines or {}) do
    local id = type(line.station) == "table" and line.station.itemID
    if id and (ES:ItemCount(id) or 0) > 0 then
      if type(batch.stationHad) ~= "table" then batch.stationHad = {} end
      batch.stationHad[id] = true
    end
  end
end

-- Compras de un material con el lote en marcha (link-batch-invest): las `n` de una compra de hora `t`
-- cuentan para el lote hasta lo que falta por fabricar (invest-auto-buys: con todo fabricado se las seguía
-- quedando). Devuelve las que sobran: solo esas pueden ser una inversión (Invest.AutoBuy).
-- batch.bought: las que tenías compradas para él tras la última compra; batch.spent: las gastadas hasta entonces. Lo comprado antes de empezarlo no es suyo (con margen: la hora sale de
-- los días que le quedan al correo)
Earn.RESERVE_SLACK = 600
function Earn.BatchReserve(itemID, n, t)
  local batch = Earn.ActiveBatch()
  if not batch or type(n) ~= "number" or (t and t < batch.started - Earn.RESERVE_SLACK) then return n end
  local need, spent, station = 0, 0, 0
  for _, line in ipairs(batch.lines) do
    for _, b in ipairs(line.buy) do
      if type(b) == "table" and b.itemID == itemID then
        need = need + (tonumber(b.per) or 0) * Earn.BatchLeft(line)
        spent = spent + (tonumber(b.per) or 0) * (tonumber(line.done) or 0)
      end
    end
    if type(line.station) == "table" and line.station.itemID == itemID and Earn.BatchLeft(line) > 0 then station = 1 end
  end
  need = math.ceil(need - 0.001) + station
  if type(batch.bought) ~= "table" then batch.bought = {} end
  if type(batch.spent) ~= "table" then batch.spent = {} end
  local had = math.max(0, (tonumber(batch.bought[itemID]) or 0) - math.max(0, spent - (tonumber(batch.spent[itemID]) or 0)))
  local take = math.max(0, math.min(n, math.ceil(need - had - 0.001)))
  if take > 0 then batch.bought[itemID], batch.spent[itemID] = had + take, spent end
  return n - take
end

-- Lo que cuestan los materiales de una unidad de una línea del lote: lo previsto al empezarlo, con lo
-- que pagaste de verdad por lo de la AH si lo sabe el libro de ventas (Sales.Paid). nil sin saberlo
function Earn.BatchUnitCost(line)
  local invest, crafts = tonumber(line.invest), tonumber(line.crafts) or 0
  if not invest or crafts <= 0 then return nil end
  local cost = invest / crafts
  for _, b in ipairs(line.buy or {}) do
    if type(b) == "table" and b.source == "ah" and tonumber(b.per) and tonumber(b.unit) then
      local paid = ES.Sales and ES.Sales.Paid and ES.Sales.Paid(b.itemID)
      if paid then cost = cost + (paid - b.unit) * b.per end
    end
  end
  return math.max(0, cost) / math.max(1, tonumber(line.qty) or 1)
end

-- El beneficio previsto de cada unidad de una línea del lote, al empezarlo. nil sin saberlo
function Earn.BatchUnitPlan(line)
  local profit, units = tonumber(line.profit), (tonumber(line.crafts) or 0) * math.max(1, tonumber(line.qty) or 1)
  return profit and units > 0 and profit / units or nil
end

-- Una fabricación con éxito de una receta (UNIT_SPELLCAST_SUCCEEDED del jugador,
-- ProfessionUI.lua): suma a su línea del lote, hasta sus fabricaciones. true si contó
function Earn.BatchCrafted(spellID)
  local batch = Earn.ActiveBatch()
  if not batch then return false end
  for _, line in ipairs(batch.lines) do
    if line.recipeID == spellID and (line.done or 0) < (line.crafts or 0) then
      line.done = (line.done or 0) + 1
      Earn.TallyMade(line.itemID, tonumber(line.qty) or 1, nil, Earn.BatchUnitCost(line), Earn.BatchUnitPlan(line), batch.started)
      -- (el producto llega a las bolsas después del hechizo: el fin, con BAG_UPDATE_DELAYED)
      Earn.BatchChanged()
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Lo que te ha dado Ganar dinero (openspec add-earn-tally; Bruno 24-12: «que lo sepa contar y
-- coleccionar»). Solo lo fabricado con un lote (Earn.BatchCrafted) y vendido de verdad (libro de
-- ventas): cada fabricación del lote suma sus unidades al bote del objeto; cada venta saca del bote
-- hasta lo que haya y apunta su parte de lo cobrado. Si te dice 5 y haces 20, cuentan 5. Por cuenta:
--   CraftersJournalDB.earnTally = { v = 1,
--     pool = { [itemID] = { { t, n, coste por unidad, p = previsto por unidad, d = depósitos perdidos, k = última
--       vez que volvió de la AH, r = subasta (ES:RealmKey), l = lote } } },
--     items = { [itemID] = { u, g, c, nc, last, nm, d, p, pg, np } }, months = { ["AAAA-MM"] = { u, g, c, it } },
--     lots = { [empezado] = { t, r, n, u, g, c, p, sp, x, w, d, it = { [itemID] = { n, u, ... } } } } }
-- Una sola definición de beneficio, la de Inversiones (openspec link-earn-gold): g - c. g: lo cobrado menos la
-- comisión; c: los materiales de esas unidades y los depósitos que perdieron antes de venderse (d, aparte para
-- decirlo). nc: unidades sin coste apuntado (lotes de antes). p: lo previsto de lo vendido, pg: lo ganado de esas
-- mismas, np: vendidas sin previsto apuntado
---------------------------------------------------------------------------
Earn.TALLY_POOL_DAYS = 30
Earn.TALLY_MAX_ITEMS = 5000 -- (más que recetas hay: que no se pierda ninguno, gold-history-forever)
local TALLY_SOLD = { sale = true, vsale = true }

local function Positive(x) return type(x) == "number" and x > 0 and x < 1e12 end

-- Lo guardado, con su forma; lo roto fuera
function Earn.Tally()
  local db = ES.db
  if type(db) ~= "table" then return nil end
  local t = db.earnTally
  if type(t) ~= "table" or t.v ~= 1 then
    t = { v = 1, pool = {}, items = {}, months = {} }
    db.earnTally = t
  end
  for _, k in ipairs({ "pool", "items", "months", "lots" }) do
    if type(t[k]) ~= "table" then t[k] = {} end
  end
  return t
end

local function Finite(x) return type(x) == "number" and x > -1e12 and x < 1e12 end
-- Tu subasta de ahora, o nil si aún no se sabe
local function Here()
  local key = ES.RealmKey and ES:RealmKey()
  if type(key) ~= "string" or key == "" or (ES.Keys and ES.Keys.IsPending and ES.Keys.IsPending(key)) then return nil end
  return key
end
-- ¿Puede ser de estas unidades algo que pasó a la hora `when`? De la misma subasta, y ya fabricadas
local function FromPool(e, when, here)
  return (not e.r or not here or e.r == here) and e[1] <= when + Earn.RESERVE_SLACK
end

-- Quita del bote lo de más de TALLY_POOL_DAYS y lo que no tiene la forma
function Earn.TallyPrune(now)
  local t = Earn.Tally()
  if not t then return end
  local cutoff = (now or time()) - Earn.TALLY_POOL_DAYS * 86400
  for id, list in pairs(t.pool) do
    local keep = {}
    if type(id) == "number" and type(list) == "table" then
      for _, e in ipairs(list) do
        if type(e) == "table" and type(e[1]) == "number" and Positive(e[2]) and math.max(e[1], tonumber(e.k) or 0) >= cutoff then
          if e[3] ~= 0 and not Positive(e[3]) then e[3] = nil end
          if not Finite(e.p) then e.p = nil end
          if not Positive(e.d) then e.d = nil end
          keep[#keep + 1] = e
        end
      end
    end
    t.pool[id] = keep[1] and keep or nil
  end
  for id, e in pairs(t.items) do
    if type(id) ~= "number" or type(e) ~= "table" or not Positive(e.u) or type(e.g) ~= "number" or e.g < 0 then t.items[id] = nil end
  end
  for m, e in pairs(t.months) do
    if type(m) ~= "string" or not m:match("^%d%d%d%d%-%d%d$") or type(e) ~= "table" or type(e.g) ~= "number" then t.months[m] = nil end
  end
end

-- El lote que empezó en `started`: el total y lo de un objeto, para apuntar en los dos (new: los crea). Se guardan
-- completos y no se borran: los lee la app
local LOT_KEYS = { "n", "u", "g", "c", "p", "sp", "x", "w", "d" }
local function LotForm(x)
  for _, k in ipairs(LOT_KEYS) do if not Finite(x[k]) then x[k] = 0 end end
  return x
end
local function Lot(t, started, itemID, new)
  if type(started) ~= "number" then return nil end
  local lot = t.lots[started]
  if type(lot) ~= "table" then
    if not new then return nil end
    lot = { t = started, r = Here() }
    t.lots[started] = lot
  end
  LotForm(lot)
  if type(lot.it) ~= "table" then lot.it = {} end
  if itemID and type(lot.it[itemID]) ~= "table" then lot.it[itemID] = {} end
  return lot, itemID and LotForm(lot.it[itemID])
end
local function AddLot(t, started, itemID, add, new)
  local lot, item = Lot(t, started, itemID, new)
  if not lot then return end
  for k, v in pairs(add) do lot[k], item[k] = lot[k] + v, item[k] + v end
end
-- Cómo va un lote (los campos, en openspec link-earn-gold), o nil
function Earn.LotResult(started)
  local t = Earn.Tally()
  return t and Lot(t, started) or nil
end

-- Los últimos `n` lotes con algo vendido o por vender, del más viejo al más nuevo (openspec earn-lot-chart): { { t, u,
-- gain, plan, left, leftPlan } }. gain: lo ganado con las `u` vendidas; plan: lo previsto de esas mismas; left y leftPlan:
-- las que siguen por vender (en el bote) y lo previsto de ellas. Así un lote a medio vender no parece malo
function Earn.LotHistory(n, now)
  local t = Earn.Tally()
  if not t then return {} end
  Earn.TallyPrune(now)
  local left, plan = {}, {}
  for _, list in pairs(t.pool) do
    for _, e in ipairs(list) do
      if e.l then left[e.l], plan[e.l] = (left[e.l] or 0) + e[2], (plan[e.l] or 0) + (e.p or 0) * e[2] end
    end
  end
  local ids, out = {}, {}
  for id, lot in pairs(t.lots) do
    if type(id) == "number" and type(lot) == "table" and (Positive(lot.u) or (left[id] or 0) >= 1) then ids[#ids + 1] = id end
  end
  table.sort(ids)
  for k = math.max(1, #ids - n + 1), #ids do
    local id = ids[k]
    local lot = Lot(t, id)
    out[#out + 1] = { t = id, u = lot.u, gain = lot.g - lot.c, plan = lot.sp, left = left[id] or 0, leftPlan = plan[id] or 0 }
  end
  return out
end

-- Una fabricación del lote: `n` unidades de `itemID` al bote (cost: los materiales de cada una, o nil; plan: el
-- beneficio previsto de cada una, o nil; lot: cuándo empezó el lote)
function Earn.TallyMade(itemID, n, when, cost, plan, lot)
  if type(itemID) ~= "number" or not Positive(n) then return end
  local t = Earn.Tally()
  if not t then return end
  local list = type(t.pool[itemID]) == "table" and t.pool[itemID] or {}
  t.pool[itemID] = list
  list[#list + 1] = { math.floor(when or time()), n, cost, p = plan, r = Here(), l = lot }
  AddLot(t, lot, itemID, { n = n, p = (plan or 0) * n }, true)
end

-- De `units` unidades de un objeto que pasan por la AH o el vendedor a la hora `when`, cuántas son de un lote
function Earn.TallyPeek(itemID, units, when)
  local t = ES.Sales and ES.Sales.Enabled() and Earn.Tally()
  local n, here = 0, Here()
  when = when or time()
  for _, e in ipairs(t and type(t.pool[itemID]) == "table" and t.pool[itemID] or {}) do
    if type(e) == "table" and type(e[1]) == "number" and Positive(e[2]) and FromPool(e, when, here) then n = n + e[2] end
  end
  return math.min(units or 0, n)
end

-- Caducadas o retiradas (Sales.Add): las del lote siguen por vender, con el depósito que se perdió. deposit: el de
-- cada unidad
function Earn.TallyBack(when, kind, itemID, units, deposit)
  local t = Earn.Tally()
  if not t or type(t.pool[itemID]) ~= "table" or not Positive(units) then return 0 end
  when = math.floor(tonumber(when) or time())
  Earn.TallyPrune(when)
  local left, here = units, Here()
  for _, e in ipairs(t.pool[itemID] or {}) do
    if left <= 0 then break end
    if FromPool(e, when, here) then
      local n = math.min(left, e[2])
      left = left - n
      e.k = math.max(tonumber(e.k) or 0, when)
      local lost = Positive(deposit) and deposit * n or 0
      if lost > 0 then e.d = (e.d or 0) + lost end
      AddLot(t, e.l, itemID, { [kind == "expire" and "x" or "w"] = n, d = lost })
    end
  end
  return units - left
end

-- Lo que apuntas en Inversiones con «Fabricar» se sigue allí: sale del lote, lo último primero (nada dos veces)
function Earn.TallyRelease(itemID, units)
  local t = Earn.Tally()
  local list = t and t.pool[itemID]
  if type(list) ~= "table" or not Positive(units) then return end
  for i = #list, 1, -1 do
    local e = list[i]
    if units <= 1e-6 then break end
    if type(e) == "table" and Positive(e[2]) then
      local n = math.min(units, e[2])
      AddLot(t, e.l, itemID, { n = -n, p = -(e.p or 0) * n })
      if e.d then e.d = e.d * (e[2] - n) / e[2] end
      e[2], units = e[2] - n, units - n
      if e[2] <= 1e-6 then table.remove(list, i) end
    end
  end
  if not list[1] then t.pool[itemID] = nil end
end

-- Que se note al recoger del correo ventas de un lote (openspec batch-sold-notice; Bruno 28-12: «no ha sucedido
-- nada»): una línea por recogida, SOLD_WAIT s después del último correo, con lo ganado y lo previsto
Earn.SOLD_WAIT = 3
local sold
function Earn.SoldNotice()
  local s = sold
  sold = nil
  if not s then return end
  local id = s.order[1]
  local what = string.format("%d× %s", math.floor(s.units[id] + 0.5), (ES.UI.ItemLabel(id, (ES:GetItemData(id)) or ("#" .. id))))
  if #s.order > 1 then what = what .. " " .. string.format(L["y %d más"], #s.order - 1) end
  local gain = ES.UI.Signed(-math.floor(s.profit + 0.5))
  local text = s.planned and string.format(L["Vendido de tu lote: %s. Beneficio: %s (previsto %s)."], what, gain, ES.UI.Signed(-math.floor(s.plan + 0.5)))
    or string.format(L["Vendido de tu lote: %s. Beneficio: %s."], what, gain)
  if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(text, 1, 0.82, 0) end
  ES:Print(text)
end
local function AddSold(itemID, units, profit, plan)
  if not (C_Timer and C_Timer.After) then return end
  local s = sold or { order = {}, units = {}, profit = 0, plan = 0, planned = true }
  sold = s
  if not s.units[itemID] then s.order[#s.order + 1], s.units[itemID] = itemID, 0 end
  s.units[itemID], s.profit = s.units[itemID] + units, s.profit + profit
  if plan then s.plan = s.plan + plan else s.planned = false end
  s.turn = (s.turn or 0) + 1
  local turn = s.turn
  C_Timer.After(Earn.SOLD_WAIT, function() if sold == s and s.turn == turn then Earn.SoldNotice() end end)
end

-- Una venta del libro de ventas (Sales.Add): saca del bote, del más viejo, y apunta lo que da.
-- Devuelve las unidades que contaron
function Earn.TallySold(when, kind, itemID, units, unit, fee)
  if not TALLY_SOLD[kind] or type(itemID) ~= "number" or not Positive(units) then return 0 end
  local t = Earn.Tally()
  local list = t and t.pool[itemID]
  if type(list) ~= "table" or not list[1] then return 0 end
  when = math.floor(tonumber(when) or time())
  Earn.TallyPrune(when)
  list = t.pool[itemID]
  local want, got, cost, unknown, lost, plan, planned = units, 0, 0, 0, 0, 0, 0
  local net = math.max(0, units * (tonumber(unit) or 0) - (tonumber(fee) or 0))
  local here, i = Here(), 1
  while list and list[i] and want > 1e-6 do
    local e = list[i]
    if not FromPool(e, when, here) then
      i = i + 1
    else
      local take = math.min(want, e[2])
      local dep = e.d and e.d * take / e[2] or 0
      if e.d then e.d = e.d - dep end
      e[2], want, got = e[2] - take, want - take, got + take
      cost, lost = cost + (e[3] or 0) * take + dep, lost + dep
      if not e[3] then unknown = unknown + take end
      if e.p then plan, planned = plan + e.p * take, planned + take end
      AddLot(t, e.l, itemID, { u = take, g = net * take / units, c = (e[3] or 0) * take + dep, sp = (e.p or 0) * take })
      if e[2] <= 1e-6 then table.remove(list, i) end
    end
  end
  if list and not list[1] then t.pool[itemID] = nil end
  if got <= 0 then return 0 end
  local gold = math.floor(net * got / units + 0.5)
  local item = type(t.items[itemID]) == "table" and t.items[itemID] or { u = 0, g = 0 }
  -- (lo guardado antes de apuntar los materiales: todas sin coste)
  if tonumber(item.c) == nil then item.c, item.nc = 0, item.u end
  t.items[itemID] = item
  cost = math.floor(cost + 0.5)
  item.u, item.g, item.last = item.u + got, item.g + gold, when
  -- (lo de antes de apuntar lo previsto: no se compara)
  if not Finite(item.np) then item.np, item.p, item.pg = item.u - got, 0, 0 end
  item.np = item.np + got - planned
  item.p, item.pg = (tonumber(item.p) or 0) + plan, (tonumber(item.pg) or 0) + (gold - cost) * planned / got
  item.d = (tonumber(item.d) or 0) + lost
  item.c, item.nc = item.c + cost, (tonumber(item.nc) or 0) + unknown
  -- (sin el coste apuntado no se sabe el beneficio: no se dice)
  if kind == "sale" and unknown == 0 then AddSold(itemID, got, gold - cost, planned >= got - 1e-6 and plan or nil) end
  local name = ES.GetItemData and ES:GetItemData(itemID)
  if type(name) == "string" and name ~= "" then item.nm = name:sub(1, 60) end
  local fmt = date or (os and os.date)
  local month = fmt and fmt("%Y-%m", when)
  if month then
    local m = type(t.months[month]) == "table" and t.months[month] or { u = 0, g = 0 }
    t.months[month] = m
    m.u, m.g, m.c = (tonumber(m.u) or 0) + got, m.g + gold, (tonumber(m.c) or 0) + cost
    -- (las recetas del mes, para el marcador de la web: unify-earn-marker)
    if type(m.it) ~= "table" then m.it = {} end
    m.it[itemID] = (tonumber(m.it[itemID]) or 0) + got
  end
  -- (como mucho TALLY_MAX_ITEMS objetos: fuera los que menos dieron)
  local ids = {}
  for id in pairs(t.items) do ids[#ids + 1] = id end
  if #ids > Earn.TALLY_MAX_ITEMS then
    table.sort(ids, function(a, b) return t.items[a].g > t.items[b].g end)
    for i = Earn.TALLY_MAX_ITEMS + 1, #ids do t.items[ids[i]] = nil end
  end
  return got
end

-- Para pintarlo: { total, units, month, monthUnits, noCost, plan, noPlan, left, leftPlan, items = { { itemID, u, g, last,
-- nm, got, cost, lost, plan, planReal, noPlan, left, leftPlan, leftLost } } de más a menos; lo que aún no ha vendido
-- ninguna, al final }, o nil sin nada vendido ni por vender. total, month y g: el beneficio (puede ser negativo);
-- noCost y noPlan: unidades sin el coste o sin lo previsto; left: por vender, y leftPlan lo que se espera de ellas
function Earn.TallySummary(now)
  local t = Earn.Tally()
  if not t then return nil end
  Earn.TallyPrune(now)
  local out = { total = 0, units = 0, month = 0, monthUnits = 0, noCost = 0, plan = 0, noPlan = 0, left = 0, leftPlan = 0, items = {} }
  local byID = {}
  for id, e in pairs(t.items) do
    local cost = tonumber(e.c)
    local net = e.g - (cost or 0)
    local x = { itemID = id, u = e.u, g = net, last = e.last, nm = e.nm, got = e.g, cost = (cost or 0) - (tonumber(e.d) or 0),
      lost = tonumber(e.d) or 0, plan = tonumber(e.p) or 0, planReal = tonumber(e.pg) or 0, noPlan = tonumber(e.np) or e.u,
      left = 0, leftPlan = 0, leftLost = 0 }
    out.items[#out.items + 1], byID[id] = x, x
    out.plan, out.noPlan = out.plan + x.plan, out.noPlan + x.noPlan
    out.total, out.units = out.total + net, out.units + e.u
    out.noCost = out.noCost + (cost and (tonumber(e.nc) or 0) or e.u)
  end
  for id, list in pairs(t.pool) do
    local x = byID[id]
    if not x then
      x = { itemID = id, u = 0, g = 0, got = 0, cost = 0, lost = 0, plan = 0, planReal = 0, noPlan = 0, left = 0, leftPlan = 0, leftLost = 0 }
      out.items[#out.items + 1] = x
    end
    for _, e in ipairs(list) do
      x.left, x.leftPlan, x.leftLost = x.left + e[2], x.leftPlan + (e.p or 0) * e[2] - (e.d or 0), x.leftLost + (e.d or 0)
    end
    out.left, out.leftPlan = out.left + x.left, out.leftPlan + x.leftPlan
  end
  if not out.items[1] then return nil end
  table.sort(out.items, function(a, b)
    if (a.u > 0) ~= (b.u > 0) then return a.u > 0 end
    if a.g ~= b.g then return a.g > b.g end
    return a.itemID < b.itemID
  end)
  local fmt = date or (os and os.date)
  local m = fmt and t.months[fmt("%Y-%m", now or time())]
  if type(m) == "table" then out.month, out.monthUnits = (m.g or 0) - (tonumber(m.c) or 0), m.u or 0 end
  return out
end

-- En la AH no hay bastante de `itemID` al precio que paga el lote (Earn.PayUpTo): faltan
-- `short` unidades que no se compran. Bajan las fabricaciones que quedan de las líneas
-- que lo usan (primero la que menos puede pagar) hasta cubrirlo, con su inversión y su
-- beneficio a escala; las que se quedan sin ninguna, fuera (sin ninguna línea, el lote se
-- deja). Devuelve cuántas fabricaciones bajó
function Earn.CapBatchBuy(itemID, short)
  local batch = Earn.ActiveBatch()
  if not batch or not itemID or not short or short <= 0 then return 0 end
  local users = {}
  for _, line in ipairs(batch.lines) do
    if Earn.BatchLeft(line) > 0 then
      for _, b in ipairs(line.buy) do
        if type(b) == "table" and b.itemID == itemID and (tonumber(b.per) or 0) > 0 then
          users[#users + 1] = { line = line, b = b }
          break
        end
      end
    end
  end
  table.sort(users, function(x, y) return (tonumber(x.b.max) or math.huge) < (tonumber(y.b.max) or math.huge) end)
  local cut = 0
  for _, u in ipairs(users) do
    if short <= 1e-6 then break end
    local line, per = u.line, tonumber(u.b.per)
    local n = math.min(Earn.BatchLeft(line), math.ceil(short / per - 1e-6))
    if n > 0 then
      local old = line.crafts
      line.crafts = old - n
      local f = line.crafts / old
      line.invest = (tonumber(line.invest) or 0) * f
      line.profit = (tonumber(line.profit) or 0) * f
      short, cut = short - n * per, cut + n
    end
  end
  if cut == 0 then return 0 end
  for i = #batch.lines, 1, -1 do
    local line = batch.lines[i]
    if line.crafts <= 0 and (line.done or 0) == 0 then table.remove(batch.lines, i) end
  end
  if not batch.lines[1] then Earn.StopBatch() else Earn.BatchChanged() end
  return cut
end

-- ¿Ha terminado el lote? Todas sus líneas fabricadas y, de cada producto, como mucho lo
-- que llevabas al empezar (lo demás está anunciado, vendido o en el banco)
function Earn.BatchFinished(batch)
  batch = batch or Earn.ActiveBatch()
  if not batch then return false end
  for _, line in ipairs(batch.lines) do
    if (line.done or 0) < (line.crafts or 0) then return false end
    if (ES:ItemCount(line.itemID) or 0) > (line.have0 or 0) then return false end
  end
  return true
end

-- Termina el lote si ya está (después de cada fabricación y al cambiar las bolsas)
function Earn.CheckBatchEnd()
  if Earn.BatchFinished() then Earn.StopBatch(true) return true end
  return false
end
do
  local f = CreateFrame("Frame")
  ES.SafeRegister(f, "BAG_UPDATE_DELAYED")
  f:SetScript("OnEvent", function()
    Earn.NoteStations()
    Earn.CheckBatchEnd()
  end)
end

-- Recetas que no sabes pero puedes conseguir (instructor, vendedor, pergamino en la
-- AH o en tus bolsas, misión, Merchant's Favor) y darían beneficio: para decidir qué
-- aprender. Las de origen desconocido o con reputación que no tienes, no.
local LEARNABLE = { trainer = true, vendor = true, scroll = true, ah = true, quest = true, owned = true, favor = true }
-- Al vendedor no hay tope de ventas (VendorCrafts): para decidir si una receta que no
-- sabes llega al mínimo se cuentan estas fabricaciones, sin costear la escalera
local LEARN_VENDOR_CRAFTS = 20
-- Subastas que tiene que haber de lo fabricado para creerse su precio. Con menos, no
-- se sabe si es el precio ni si hay mercado (CurseForge: Mooncloth Shoulders a 350g
-- por una sola subasta, como receta para aprender). Con datos de TSM vale lo que diga
-- TSM (demanda y venta media)
Earn.LEARN_MIN_LISTINGS = 3

-- Añade `e` (de Planner:RecipeMarket) a res.learnable si da beneficio: el mismo
-- margen que las que sabes y cada una llega a los mínimos de la cabecera (al vendedor,
-- LEARN_VENDOR_CRAFTS juntas). Lo que cuesta aprenderla no se resta:
-- se dice en cuántas fabricaciones se paga
-- `cooldown`: receta con enfriamiento (Mooncloth): una al día, así que se cuenta 1
-- fabricación y lo que cuesta aprenderla se recupera en días
function Earn.AddLearnable(res, e, profKey, rank, cooldown)
  if not (e.cost and e.profit and e.profit >= math.max(MIN_PROFIT, e.cost * Earn.Margin())) then return end
  if cooldown and e.sellWhere ~= "ah" then return end
  local idea = { e = e, profKey = profKey, itemID = e.itemID, sellWhere = e.sellWhere, learnable = true,
    need = e.learn or 1, rank = rank, cooldown = cooldown or nil }
  if idea.sellWhere == "ah" then
    local s = ES.Market:Signals(e.itemID)
    idea.verdict = s.verdict
    if idea.verdict == "avoid" then return end
    -- Aprenderla cuesta oro: con TSM, ni las que se venden poco en la región ni las que
    -- allí se venden muy por debajo del precio con el que contamos (Discord: Frost
    -- Tunic, 0,82 al día y 48s de media frente a 3g50)
    if s.demand.flag or ES.Market.TSMLowPrice(s, e.ahPrice or e.ahMin) then return end
    -- Sin TSM, con muy pocas subastas no hay mercado del que fiarse
    if not s.demand.known and (e.listings or 0) < Earn.LEARN_MIN_LISTINGS then return end
  end
  if not UnitMeetsMin(e, e.profit, idea.sellWhere, LEARN_VENDOR_CRAFTS) then return end
  idea.canLearn = rank >= idea.need
  idea.payback = (e.learnCost or 0) > 0 and math.ceil(e.learnCost / e.profit) or nil
  res.learnable[#res.learnable + 1] = idea
end

-- Recetas que quitaste de Ganar dinero con la ✕ de su fila (Discord: proponía recetas
-- con enfriamiento y de cocina que piden una estación cara). ES.db.earnHidden[receta]
function Earn.IsHidden(id)
  return ES.db.earnHidden ~= nil and ES.db.earnHidden[id] == true
end

function Earn.SetHidden(id, hidden)
  ES.db.earnHidden = ES.db.earnHidden or {}
  ES.db.earnHidden[id] = hidden and true or nil
  if not next(ES.db.earnHidden) then ES.db.earnHidden = nil end
  Earn:Clear(true) -- (se vuelve a hacer el lote sin ellas; los precios no cambian)
end

-- Las quitadas, con su nombre: { { id, name } }, por nombre
function Earn.HiddenList()
  local list = {}
  for id in pairs(ES.db.earnHidden or {}) do
    local name
    for _, p in ipairs(ES.PROFESSIONS or {}) do
      local r = ES.Data[p.key] and ES.Data[p.key].recipes and ES.Data[p.key].recipes[id]
      if r then name = r.name end
    end
    list[#list + 1] = { id = id, name = name or ("#" .. id) }
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

function Earn:Ideas()
  local scan = ES:CurrentScan()
  local minLine, margin = Earn.MinLine(), Earn.Margin()
  local stamp = table.concat({ scan and scan.time or 0, ES:RealmKey(), ES.repStamp or "", minLine, Earn.MinReturn(),
    ES.SpecStamp and ES:SpecStamp() or "", Earn.DepositHours(), ProfOffStamp() }, ":")
  -- (y si una con enfriamiento ya está lista desde entonces, otra vez)
  if cache and cache.stamp == stamp and not (cache.cdNext and time() >= cache.cdNext) then return cache end
  -- profs: las encendidas (las que cuentan); allProfs: todas las tuyas (los iconos de la cabecera)
  local res = { stamp = stamp, ideas = {}, avoided = {}, vendor = {}, learnable = {}, scanTime = scan and scan.time,
    profs = Earn.ActiveProfessions(), allProfs = Earn.MyProfessions(), known = 0, knownBy = {},
    minLine = minLine, minText = Earn.MinText(), hidden = 0, removed = 0, cdProfit = {},
    -- Por qué no sale cada receta que sabes (Earn.WhyText): { [itemID] = { code, valor } }.
    -- Solo se apunta: no se pinta nada (las filas de «Tus recetas» daban tirones)
    why = {},
    -- Las que sabes que dan beneficio y no salen en ningún otro sitio (openspec earn-show-all-profit)
    small = {} }
  local function Why(e, code, value)
    if e.itemID and not res.why[e.itemID] then res.why[e.itemID] = { code = code, value = value } end
  end
  -- Lo que deja cada fabricación de una línea ya costeada, y sobre cuánto (para decir por qué no llega)
  local function PerCraft(idea)
    if idea.sellWhere == "vendor" then return { line = Earn.LineValue(idea) } end
    local n = math.max(1, (idea.crafts or 0) + (idea.made or 0))
    return { unit = Earn.LineValue(idea) / n, cost = (idea.lotInvest or idea.invest or 0) / n }
  end
  -- `reason`: "min" (no llega a tus mínimos) o "slow" (al vendedor, no compensa el tiempo). Las de
  -- enfriamiento no: tienen su sección
  local function Small(idea, reason, value)
    local e, p = idea.e, idea.pricing
    if idea.cooldown or not (e.cost and e.profit) then return end
    local unit = p and p.profit or e.profit
    if (unit > 0 and unit or e.profit) < Earn.SMALL_MIN_LINE then return end -- (menos de 1s por fabricación: ruido)
    idea.small, idea.smallProfit = reason, unit > 0 and unit or e.profit
    idea.smallValue = value or { unit = idea.smallProfit, cost = e.cost }
    -- (solo gana al precio de ahora, por encima del habitual, o con los materiales de hoy)
    idea.nowOnly = unit <= 0 or nil
    if idea.nowOnly or (idea.sellWhere == "ah" and not Earn.HoldsUp(e)) then idea.shaky = true end
    idea.thin = unit < e.cost * MIN_MARGIN or nil
    res.small[#res.small + 1] = idea
  end
  local cdBest = {} -- [grupo de enfriamiento] = lo que más deja de las que ya sabes
  for _, profKey in ipairs(res.profs) do
    local data = ES.Data[profKey]
    local rank = ES:GetProfessionSkill(data.skillLine) or 0
    local entries, ctx = RecipeMarketFor(profKey, data, scan)
    for _, e in ipairs(entries) do
      -- Recetas con enfriamiento (transmutaciones, tela lunar): una al día, no un lote de
      -- 20. Si está lista (o no se sabe) y se vende en la AH, entra en el lote con 1
      -- fabricación; en marcha, solo en su sección (Enfriamientos)
      local cooldown = e.recipe and ES.Planner.Cooldown(e.recipe, e.id)
      local cdLeft = cooldown and Earn.CooldownLeft(e.id)
      -- Lo que enseña Enfriamientos: con el precio de 24 h, el mismo con el que se elige entre
      -- las que comparten enfriamiento (con el de ahora, la descartada enseñaba más: Bruno 22-12)
      if cooldown and e.profit then
        local p = e.cost and Earn.Pricing(e)
        res.cdProfit[e.id] = p and p.profit or e.profit
        local group = e.learnSource == "known" and ES.Planner.CooldownGroup(e.recipe, e.id)
        if group then cdBest[group] = math.max(cdBest[group] or 0, res.cdProfit[e.id]) end
      end
      local usable = not cooldown or (e.sellWhere == "ah" and not (cdLeft and cdLeft > 0))
      if cooldown and cdLeft and cdLeft > 0 then
        res.cdNext = math.min(res.cdNext or math.huge, time() + math.ceil(cdLeft))
      end
      if Earn.IsHidden(e.id) then
        res.removed = res.removed + 1
        Why(e, "removed")
      elseif LEARNABLE[e.learnSource] then
        Earn.AddLearnable(res, e, profKey, rank, cooldown)
      elseif e.learnSource == "known" then
        res.known = res.known + 1
        res.knownBy[profKey] = (res.knownBy[profKey] or 0) + 1
        -- En la AH, con el precio de 24 h (Earn.Pricing), no con el mínimo de ahora; si así no llega a lo del vendedor, al vendedor
        local pricing = e.cost and e.profit and Earn.Pricing(e)
        local unitProfit = pricing and pricing.profit or e.profit
        -- (la de poco margen que metiste tú con el + de su fila entra como cualquier otra)
        local picked = pricing and pricing.sellWhere == "ah" and not cooldown and unitProfit > 0 and Earn.CustomQuantity(e.itemID)
        if usable and e.cost and unitProfit and (picked or unitProfit >= math.max(MIN_PROFIT, e.cost * margin)) then
          local idea = { e = e, profKey = profKey, itemID = e.itemID, sellWhere = pricing and pricing.sellWhere or e.sellWhere,
            unitCost = e.cost, pricing = pricing,
            cooldown = cooldown or nil, cdUnknown = cooldown and cdLeft == nil or nil,
            cdGroup = cooldown and ES.Planner.CooldownGroup(e.recipe, e.id) or nil }
          if idea.sellWhere == "ah" then
            idea.signals = ES.Market:Signals(e.itemID)
            idea.verdict = idea.signals.verdict
            idea.price = pricing.list
            idea.priceSource, idea.priceCut = pricing.source, pricing.cut
            -- Por fabricación: prudente (sale, abajo), al precio de ahora y un 10% más bajo
            idea.saleNow, idea.sale90 = pricing.high * e.qty, pricing.low90 * e.qty
            -- Con TSM: lo que en la región se vende poco (ventas al día o tasa de venta por
            -- debajo de los mínimos) o muy por debajo del precio con el que contamos no entra
            -- en el lote: va con las de "evitar" (Discord: Shadoweave Boots a ~2 al día y
            -- 0,14 de tasa, en el lote de hoy)
            local s = idea.signals
            if s.demand.flag or ES.Market.TSMLowPrice(s, idea.price or e.ahPrice or e.ahMin) then idea.tsmAvoid = true end
            -- ¿Aguanta con los precios habituales? Si no, no entra en el lote (sale en Más
            -- opciones: con los de ahora sí da beneficio). Earn.HoldsUp
            idea.shaky = not Earn.HoldsUp(e) or nil
            -- Con tus ventas (nota de la app, add-gold-tab): lo que no se te vende o te hace perder dinero
            -- sale del lote (va con «evitar», con su + para meterlo igualmente); el resto sube o baja
            -- en el orden con su peso, abajo (Bruno 24-12: «que el lote mute según lo que vendes»)
            local hint = Earn.SalesHint(e.itemID)
            if hint then
              idea.salesHint = hint
              if hint.s == "stuck" or hint.s == "loss" then idea.salesAvoid = true end
              -- (earn-real-sell-price, Bruno 24-12: «que aprenda de tus ventas»): si de verdad lo vendes más
              -- barato que el precio con el que se cuenta, se cuenta con el tuyo (neto, de 14 días y con ventas
              -- suficientes: lo da el servidor solo así). Más caro no: manda el precio de hoy. Por debajo de
              -- lo que da el vendedor tampoco (ahí lo que dicen tus ventas es que no lo pongas en la AH)
              if hint.p > 0 and pricing and hint.p < pricing.low and hint.p > (e.vendor or 0) then
                idea.realPrice = hint.p
                pricing = setmetatable({ low = hint.p }, { __index = pricing })
                idea.pricing = pricing
              end
            end
          end
          -- Las de «evitar» que metiste tú en el lote con el + de su fila (Bruno 21-12, como en
          -- «Más opciones»): entran como cualquier otra, con tu cantidad, hasta el siguiente
          -- escaneo. La fila sigue diciendo el veredicto o el motivo de TSM
          local avoid = idea.verdict == "avoid" or idea.tsmAvoid or idea.salesAvoid
          if avoid and not cooldown and idea.sellWhere == "ah" and Earn.CustomQuantity(e.itemID) then
            idea.forced, avoid = true, false
          end
          if avoid then
            idea.ctx = ctx -- (para el + de su fila)
            Why(e, "avoid")
            -- (sin costear: con lo más que se fabricaría, ¿llegaría al mínimo?)
            if UnitMeetsMin(e, e.profit, "ah") then
              res.avoided[#res.avoided + 1] = idea
            else
              res.hidden = res.hidden + 1
              Small(idea, "min")
            end
          elseif cooldown then
            -- La de hoy: 1 fabricación aunque ya lleves alguna hecha (el enfriamiento se
            -- pierde si no se usa), sin botones de cantidad
            idea.ctx = ctx
            idea.wanted = 1 -- (desde cero: lo que llevas no cuenta, CostIdea)
            idea.why = L["receta con enfriamiento, una cada vez."]
            idea.sale = pricing.low * e.qty
          else
            idea.ctx = ctx
            idea.wanted, idea.why = Batch(idea, e)
            -- Se te vende poco (tus ventas de 14 días): la mitad, que no se quede en la AH
            if idea.salesHint and idea.salesHint.s == "slow" and (idea.wanted or 0) > 1 then
              idea.wanted, idea.slowCut = math.ceil(idea.wanted / 2), true
            end
            -- La que elegiste tú (botones de la fila), hasta el siguiente escaneo
            local custom = idea.sellWhere == "ah" and Earn.CustomQuantity(e.itemID)
            if custom then
              idea.recommended, idea.wanted, idea.custom = idea.wanted, custom, true
              if idea.forced then idea.recommended = nil end -- (las alertas dicen evitar: no hay recomendada)
            end
            idea.sale = (idea.sellWhere == "ah" and pricing.low or e.vendor) * e.qty -- por fabricación (prudente)
          end
          if idea.sellWhere == "vendor" then
            -- Se costea después del lote (con lo que el lote ya compra)
            res.vendor[#res.vendor + 1] = idea
          elseif not avoid then
            Earn.CostIdea(idea)
            if cooldown then res.cdProfit[e.id] = idea.profit end -- (ya costeada: la cifra que se compara)
            -- (la que elegiste tú se queda aunque baje del mínimo: si no, desaparecía al pulsar −)
            if idea.custom or Earn.MeetsMin(idea) then
              -- (margen fino: como «ojo», un pequeño undercut se lo come)
              idea.score = idea.profit * ((idea.verdict == "watch" or idea.verdict == "unknown" or idea.thin) and WATCH_WEIGHT or 1)
              -- Con tus ventas (nota de la app): sube lo que se te vende y baja lo que se te queda en la AH
              local hint = idea.sellWhere == "ah" and idea.salesHint
              if hint then idea.score = idea.score * hint.w end
              res.ideas[#res.ideas + 1] = idea
            else
              res.hidden = res.hidden + 1
              Why(e, "min", PerCraft(idea))
              Small(idea, "min", PerCraft(idea))
            end
          end
        elseif not usable then
          Why(e, "cooldown")
        elseif not (e.cost and unitProfit) then
          Why(e, "noprice")
        else
          Why(e, unitProfit > 0 and "min" or "loss", unitProfit > 0 and { unit = unitProfit, cost = e.cost } or unitProfit)
          if unitProfit > 0 or e.profit > 0 then
            local where = unitProfit > 0 and pricing and pricing.sellWhere or e.sellWhere
            local s = where == "ah" and ES.Market:Signals(e.itemID) or nil
            Small({ e = e, profKey = profKey, itemID = e.itemID, sellWhere = where, unitCost = e.cost, pricing = pricing, ctx = ctx,
              signals = s, verdict = s and s.verdict, price = pricing and (unitProfit > 0 and pricing.list or pricing.now) or nil }, "min")
          end
        end
      end
    end
  end
  -- (las de cantidad elegida por ti, delante: si no, al pulsar − podían salirse del lote)
  -- (y las de enfriamiento listas: son una al día y ocupan poco, que no las desplacen)
  table.sort(res.ideas, function(a, b)
    if (a.custom or false) ~= (b.custom or false) then return a.custom == true end
    if (a.cooldown or false) ~= (b.cooldown or false) then return a.cooldown == true end
    return a.score > b.score
  end)
  table.sort(res.avoided, function(a, b) return a.e.profit > b.e.profit end)
  -- Las que comparten enfriamiento con una que ya sabes y que deja lo mismo o más: aprenderla no da
  -- nada (Earth to Life, 61g de receta y +4g 56s, sabiendo Arcanite, que deja 11g)
  for i = #res.learnable, 1, -1 do
    local e = res.learnable[i].e
    local best = res.learnable[i].cooldown and cdBest[ES.Planner.CooldownGroup(e.recipe, e.id) or false]
    if best and best >= (res.cdProfit[e.id] or e.profit) then table.remove(res.learnable, i) end
  end
  -- Primero las que ya puedes aprender; luego, de más a menos beneficio por fabricación
  table.sort(res.learnable, function(a, b)
    if a.canLearn ~= b.canLearn then return a.canLearn end
    return a.e.profit > b.e.profit
  end)

  -- Las que comparten enfriamiento (Arcanite y Legionite: ver Planner.CooldownGroup):
  -- solo se puede fabricar una, así que se propone la que más deja; las otras no entran
  -- en el lote ni en "Más opciones" (sharedWith: la elegida)
  local bestOfGroup = {}
  for _, idea in ipairs(res.ideas) do
    local best = idea.cdGroup and bestOfGroup[idea.cdGroup]
    if idea.cdGroup and (not best or idea.profit > best.profit) then bestOfGroup[idea.cdGroup] = idea end
  end
  for _, idea in ipairs(res.ideas) do
    local best = idea.cdGroup and bestOfGroup[idea.cdGroup]
    idea.sharedWith = best ~= idea and best or nil
  end

  -- Lote de hoy: de mejor a peor, cada receta se vuelve a costear contando lo que
  -- ya compran las anteriores (si dos usan el mismo material, la segunda paga las
  -- subastas siguientes, más caras).
  res.batch, res.invest, res.profit = {}, 0, 0
  local ctxs = {}
  for _, idea in ipairs(res.ideas) do ctxs[idea.ctx] = true end
  for _, idea in ipairs(res.vendor) do ctxs[idea.ctx] = true end
  for ctx in pairs(ctxs) do ctx.used = {} end
  local charged = {}
  -- Con tope de inversión, primero lo que más deja por cada oro que inviertes (las de
  -- cantidad elegida por ti y las de enfriamiento, delante como siempre)
  local budget = Earn.Budget()
  local fill = res.ideas
  if budget then
    fill = {}
    for i, idea in ipairs(res.ideas) do fill[i] = idea end
    local function Ratio(i) return (i.score or 0) / math.max(1, i.invest or 0) end
    table.sort(fill, function(a, b)
      if (a.custom or false) ~= (b.custom or false) then return a.custom == true end
      if (a.cooldown or false) ~= (b.cooldown or false) then return a.cooldown == true end
      local ra, rb = Ratio(a), Ratio(b)
      if ra ~= rb then return ra > rb end
      return a.score > b.score
    end)
  end
  res.budget = budget
  local maxLines = budget and BATCH_SIZE_BUDGET or BATCH_SIZE
  if budget then fill = Earn.PickForBudget(fill, budget, maxLines) end
  local seen = {}
  for _, idea in ipairs(fill) do
    if #res.batch >= maxLines then res.full = true break end
    seen[idea] = true
    idea.budgetCut, idea.overBudget = nil, nil
    Earn.CostIdea(idea)
    local station = Earn.ChargeStation(idea, charged)
    if budget and (idea.invest or 0) > budget - res.invest then
      station = Earn.FitBudget(idea, budget - res.invest, charged)
    end
    -- (con los materiales que ya compran las anteriores puede quedarse por debajo del mínimo)
    -- (y las que no aguantan con los precios habituales, fuera: idea.shaky)
    if not idea.sharedWith and not idea.overBudget and (idea.custom or (not idea.shaky and (idea.crafts == 0 or idea.profit > 0) and Earn.MeetsMin(idea))) then
      res.batch[#res.batch + 1] = idea
      idea.inBatch = true
      if station then charged[station] = true end
      res.invest = res.invest + idea.invest
      -- (lo que inviertes es lo que te falta por pagar; el beneficio, el del lote entero)
      res.profit = res.profit + (idea.lotProfit or idea.profit)
      -- Lo que compra esta receta ya no está para las siguientes (en todas las profesiones)
      for key, q in pairs(idea.extra or {}) do
        if type(key) == "number" and key > 0 then
          for ctx in pairs(ctxs) do ctx.used[key] = (ctx.used[key] or 0) + q end
        end
      end
    end
  end
  -- Orden fijo en la pantalla hasta el siguiente escaneo: el de la primera vez que sale
  -- cada línea. Al pulsar − o + cambia su beneficio y su puesto, y la fila saltaba de
  -- sitio: había que ir persiguiéndola (Discord). Lo de arriba (quién paga las subastas
  -- más baratas) sigue por puntuación; esto solo ordena lo que se ve
  local scanTime = ScanTime()
  local order = Earn.batchOrder
  if not order or order.scan ~= scanTime then
    order = { scan = scanTime, rank = {}, n = 0 }
    Earn.batchOrder = order
  end
  for _, idea in ipairs(res.batch) do
    local id = idea.e.itemID
    if not order.rank[id] then order.n = order.n + 1 order.rank[id] = order.n end
  end
  table.sort(res.batch, function(a, b) return order.rank[a.e.itemID] < order.rank[b.e.itemID] end)
  -- (por qué no entró en el lote cada una de las que sí dan beneficio)
  for _, idea in ipairs(res.ideas) do
    if not idea.inBatch then
      if idea.sharedWith then Why(idea.e, "shared")
      elseif not seen[idea] then Why(idea.e, "full")
      elseif idea.overBudget then Why(idea.e, "budget")
      elseif idea.shaky then Why(idea.e, "shaky")
      else Why(idea.e, "min", PerCraft(idea)) end
      -- (con lo que ya compran las del lote puede bajar del mínimo: «Más opciones» no la enseña)
      if not idea.sharedWith and not Earn.MeetsMin(idea) then Small(idea, "min", PerCraft(idea)) end
    end
  end
  res.shopping = Earn.Shopping(res.batch)

  -- Venta al vendedor (venta segura): aparte del lote, cada línea por su cuenta con
  -- lo que el lote ya compra; si dos usan los mismos materiales, cada una se calcula
  -- como si fuera la única (se elige una)
  local vendor = res.vendor
  res.vendor = {}
  for _, idea in ipairs(vendor) do
    Earn.CostIdea(idea)
    if idea.crafts > 0 and Earn.MeetsMin(idea) and Earn.FastEnough(idea) then
      idea.shopping = Earn.Shopping({ idea })
      res.vendor[#res.vendor + 1] = idea
    elseif idea.crafts > 0 and Earn.MeetsMin(idea) then
      -- (no compensa el tiempo: no se cuenta en "por debajo del mínimo", que habla
      -- del beneficio mínimo de la cabecera)
      res.slow = (res.slow or 0) + 1
      Why(idea.e, "slow")
      Small(idea, "slow")
    else
      res.hidden = res.hidden + 1
      if idea.crafts > 0 then Why(idea.e, "min", PerCraft(idea)) else Why(idea.e, "loss", 0) end
      if idea.crafts > 0 then Small(idea, "min", PerCraft(idea)) end
    end
  end
  -- Primero las que más dejan; las arriesgadas, al final
  table.sort(res.small, function(a, b)
    if (a.shaky or false) ~= (b.shaky or false) then return not a.shaky end
    if a.smallProfit ~= b.smallProfit then return a.smallProfit > b.smallProfit end
    return a.e.id < b.e.id
  end)
  table.sort(res.vendor, function(a, b) return a.profit > b.profit end)
  cache = res
  return res
end

-- Por qué no llega a tus mínimos: `v` = { unit, cost } (por fabricación) o { line } (al vendedor)
function Earn.BelowMinText(v)
  if v.line then
    return string.format(L["No llega a tu mínimo: deja %s y pides %s."], ES.Money(math.max(0, math.floor(v.line))), ES.Money(Earn.MinLineProfit()))
  end
  local pct = v.cost and v.cost > 0 and v.unit / v.cost * 100 or 0
  return string.format(L["Deja %s (%s) por fabricación y pides %s (%s): no entra en el lote."], ES.Money(math.max(0, math.floor(v.unit))),
    math.floor(math.max(0, pct)) .. "%", ES.Money(Earn.MinLineProfit()), Earn.MinReturn() .. "%")
end

-- Qué hace Ganar dinero con lo que fabrica una receta que sabes (`itemID`), en una línea
-- corta: si está en el lote, al vendedor, en «evitar», o por qué no sale (res.why). Para
-- el tooltip del objeto con la profesión abierta (Bruno 21-12: «¿por qué no sale?», el
-- caso de Psykaos). Nil si no es de una receta que sabes. Usa la caché de Earn:Ideas
function Earn.WhyText(itemID)
  if not itemID then return nil end
  local ok, res = pcall(Earn.Ideas, Earn)
  if not ok or not res then return nil end
  for _, idea in ipairs(res.batch or {}) do
    if idea.itemID == itemID then
      return string.format(L["En el lote de hoy: %d× (%s)."], (idea.crafts or 0) + (idea.made or 0), ES.Money(idea.lotProfit or idea.profit or 0)), true
    end
  end
  for _, idea in ipairs(res.vendor or {}) do
    if idea.itemID == itemID then return string.format(L["Venta segura al vendedor: %d× (%s)."], idea.crafts or 0, ES.Money(idea.profit or 0)), true end
  end
  local w = res.why and res.why[itemID]
  if not w then
    -- (de una profesión que apagaste con su icono)
    for _, key in ipairs(res.allProfs or {}) do
      if not Earn.ProfOn(key) then
        for _, r in pairs(ES.Data[key] and ES.Data[key].recipes or {}) do
          if r.out and r.out[1] == itemID then return L["Has apagado esta profesión en Ganar dinero."] end
        end
      end
    end
    return nil
  end
  local c = w.code
  if c == "min" then
    return Earn.BelowMinText(w.value)
  elseif c == "loss" then
    return L["No da beneficio al precio habitual de 24 h."]
  elseif c == "noprice" then
    return L["Falta el precio de algún material o del objeto: escanea la AH."]
  elseif c == "avoid" then
    return L["Las alertas del mercado dicen evitar: con el + de su fila la metes en el lote."]
  elseif c == "shaky" then
    return L["No da beneficio con los precios de siempre: sale en «Más opciones»."]
  elseif c == "budget" then
    return L["No cabe en tu tope de inversión: sale en «Más opciones»."]
  elseif c == "full" then
    return L["El lote ya está lleno: sale en «Más opciones»."]
  elseif c == "shared" then
    return L["Comparte enfriamiento con otra que deja más."]
  elseif c == "cooldown" then
    return L["Está en enfriamiento."]
  elseif c == "slow" then
    return L["Al vendedor no compensa el tiempo de fabricar."]
  elseif c == "removed" then
    return L["La quitaste de Ganar dinero (se recupera al final de la pestaña)."]
  end
  return nil
end

-- Con tope, qué recetas ocupan las `maxLines` del lote (openspec earn-fill-by-gold). `fill` viene
-- de más a menos beneficio por oro invertido: eso reparte bien el tope cuando falta dinero, pero
-- con dinero de sobra las recetas de cobres (mucho %) llenaban las 20 líneas y dejaban fuera las
-- que más oro dan (Bruno 25-12: tope de 500g, 57g invertidos, los frascos fuera). Si no caben
-- todas y sobra tope, la que menos deja cede su sitio a la de fuera que más dejaría con lo que
-- queda (entera o las fabricaciones que quepan). Con lo ya costeado: no vuelve a costear nada.
-- Devuelve el mismo orden con las elegidas delante; las que entran recortadas, las últimas
function Earn.PickForBudget(fill, budget, maxLines)
  local sel, out, spent = {}, {}, 0
  for _, idea in ipairs(fill) do
    local pinned = idea.custom or idea.cooldown
    -- (las que no van a entrar no ocupan sitio)
    if not idea.sharedWith and (idea.custom or not idea.shaky) then
      local c = { idea = idea, pinned = pinned, invest = idea.invest or 0, value = idea.score or 0 }
      if #sel < maxLines then
        sel[#sel + 1] = c
        spent = spent + c.invest
      elseif not pinned then
        out[#out + 1] = c
      end
    end
  end
  if #out == 0 or spent >= budget then return fill end
  local changed = false
  while true do
    local worst
    for i, c in ipairs(sel) do
      if not c.pinned and (not worst or c.value < sel[worst].value) then worst = i end
    end
    if not worst then break end
    local room = budget - spent + sel[worst].invest
    local best, bestValue, bestInvest
    for i, c in ipairs(out) do
      local value, invest = c.value, c.invest
      if invest > room then
        local crafts = math.max(1, c.idea.crafts or 1)
        local part = math.floor(room / invest * crafts) / crafts
        value, invest = value * part, invest * part
      end
      if value > (bestValue or sel[worst].value) then best, bestValue, bestInvest = i, value, invest end
    end
    if not best then break end
    local c = table.remove(out, best)
    c.cut = bestInvest < c.invest or nil
    spent = spent - sel[worst].invest + bestInvest
    c.invest, c.value = bestInvest, bestValue
    sel[worst] = c
    changed = true
  end
  if not changed then return fill end
  local rank = {} -- 1: elegida, 2: elegida y recortada, 3: las demás
  for _, c in ipairs(sel) do rank[c.idea] = c.cut and 2 or 1 end
  local list = {}
  for k = 1, 3 do
    for _, idea in ipairs(fill) do
      if (rank[idea] or 3) == k then list[#list + 1] = idea end
    end
  end
  return list
end

-- La receta no cabe entera en lo que queda del tope (`left`): las más fabricaciones que
-- caben (idea.budgetCut). Si no cabe ni una, idea.overBudget: no entra en el lote y sale en
-- Más opciones. Devuelve la estación que paga (Earn.ChargeStation), como ella
function Earn.FitBudget(idea, left, charged)
  local haveCrafts = math.floor((idea.have or 0) / math.max(1, idea.e.qty))
  local wanted = idea.wanted or 0
  if idea.cooldown or idea.sellWhere == "vendor" or wanted - haveCrafts <= 1 then
    idea.overBudget = true
    return nil
  end
  local lo, hi, best = haveCrafts + 1, wanted - 1, nil
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    idea.wanted = mid
    Earn.CostIdea(idea)
    Earn.ChargeStation(idea, charged)
    if (idea.invest or 0) <= left then best, lo = mid, mid + 1 else hi = mid - 1 end
  end
  idea.wanted = best or wanted
  Earn.CostIdea(idea)
  local station = Earn.ChargeStation(idea, charged)
  if not best or (idea.invest or 0) > left then
    idea.overBudget = true
    return nil
  end
  idea.budgetCut = true
  return station
end

---------------------------------------------------------------------------
-- Enfriamientos (transmutaciones, tela lunar: Planner.Cooldown). ¿Está lista hoy?
-- Forever da el enfriamiento de una receta con C_TradeSkillUI.GetRecipeCooldown (lo
-- que usa TSM), pero solo es de fiar con su profesión abierta. Se lee al abrirla y al
-- fabricar, y se guarda por personaje:
--   ES.charData.cdReady[receta] = time() en que estará lista (pasada: lista)
-- Con la profesión cerrada se mira también el enfriamiento del hechizo (si el juego lo
-- da). Si nunca se ha visto, no se sabe: el lote la propone y lo dice (al pulsar la
-- fila se abre la profesión y se sabe).
---------------------------------------------------------------------------
local function CDStore()
  if type(ES.charData) ~= "table" then return nil end
  if type(ES.charData.cdReady) ~= "table" then ES.charData.cdReady = {} end
  return ES.charData.cdReady
end

-- GetTime cuenta desde que arrancó el ordenador, en milisegundos de 32 bits. Si el
-- enfriamiento empezó antes (reiniciaste el PC después de transmutar), el juego da su
-- inicio desbordado: 2^32 ms (unas 1193 h) más tarde de lo que es. Salía "Listo en
-- 1195 h" con 59 min de verdad (Arcanite Bar)
local GETTIME_WRAP = 2 ^ 32 / 1000
-- Ningún enfriamiento de profesión dura tanto: lo guardado más lejos es de antes de
-- arreglar el desbordamiento (y no se fía)
local MAX_COOLDOWN = 30 * 86400

-- Enfriamiento del hechizo de la receta: segundos que faltan, o nil si no da uno
local function SpellCooldownLeft(id)
  local start, duration
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and type(info) == "table" then start, duration = info.startTime, info.duration end
  elseif GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then start, duration = s, d end
  end
  -- (más de 2 s: el tiempo global de lanzamiento no cuenta)
  if type(start) == "number" and type(duration) == "number" and start > 0 and duration > 2 then
    local now = GetTime()
    if start - now > GETTIME_WRAP / 2 then start = start - GETTIME_WRAP end
    return math.max(0, start + duration - now)
  end
end

-- Segundos que faltan para poder fabricarla (0: lista) o nil si no se sabe
function Earn.CooldownLeft(id)
  local store = CDStore()
  local spell = SpellCooldownLeft(id)
  if spell and spell > 0 then
    if store then store[id] = time() + math.floor(spell) end
    return spell
  end
  local ready = store and store[id]
  if not ready then return nil end
  if ready - time() > MAX_COOLDOWN then store[id] = nil return nil end
  return math.max(0, ready - time())
end

-- Las recetas con enfriamiento de una profesión (son pocas y no cambian: una vez) y,
-- de ellas, las que sabes: { [id] = receta }. (Antes se miraban todas las recetas de la
-- profesión en cada TRADE_SKILL_LIST_UPDATE, que llega en cada fabricación)
local cdRecipes = {}
local function KnownCooldowns(profKey)
  local all = cdRecipes[profKey]
  if not all then
    all = {}
    local data = ES.Data[profKey]
    for id, r in pairs(data and data.recipes or {}) do
      if ES.Planner.Cooldown(r, id) then all[id] = r end
    end
    cdRecipes[profKey] = all
  end
  local list = {}
  for id, r in pairs(all) do
    if ES:IsRecipeKnown(id) then list[id] = r end
  end
  return list
end
function Earn.ResetCooldownRecipes() cdRecipes = {} end -- (pruebas: datos cambiados a mano)

-- Recetas de una profesión que sabes y están en enfriamiento ahora (se sabe que no
-- están listas): la ruta no las propone (Discord: pedía Mooncloth con ella en
-- enfriamiento). Las que no se sabe si están listas sí. Lista de ids en orden fijo
-- (para la clave de la ruta: ES:StableRouteKey)
function Earn.OnCooldown(profKey)
  local list = {}
  for id in pairs(KnownCooldowns(profKey)) do
    local left = Earn.CooldownLeft(id)
    if left and left > 0 then list[#list + 1] = id end
  end
  table.sort(list)
  return list
end

-- Con la profesión abierta: guarda el enfriamiento de sus recetas. true si cambió
-- si alguna está lista o no
function Earn.ReadCooldowns(profKey)
  local T = C_TradeSkillUI
  local store = CDStore()
  if not (profKey and store and T and T.GetRecipeCooldown) then return false end
  local now, changed = time(), false
  for id in pairs(KnownCooldowns(profKey)) do
    local ok, cd, _, charges, maxCharges = pcall(T.GetRecipeCooldown, id)
    if ok then
      if (maxCharges or 0) > 0 and (charges or 0) > 0 then cd = nil end -- (con cargas: lista)
      local ready = now + math.floor(cd or 0)
      local was = store[id]
      if was == nil or (was > now) ~= (ready > now) then changed = true end
      store[id] = ready
    end
  end
  return changed
end

do
  local f = CreateFrame("Frame")
  local pendingRead = false
  local function Read()
    local prof = ES.CraftWindow and ES.CraftWindow.OpenProfession and ES.CraftWindow.OpenProfession()
    if prof and Earn.ReadCooldowns(prof) then
      Earn:Clear(true)
      if ES.RenderEarn then pcall(ES.RenderEarn, ES) end
      if ES.CraftWindow and ES.CraftWindow.Refresh then pcall(ES.CraftWindow.Refresh, ES.CraftWindow) end
      -- (y la ruta: una receta en enfriamiento no se propone, ver Earn.OnCooldown)
      if ES.RefreshAfterCooldown then pcall(ES.RefreshAfterCooldown, ES, prof) end
    end
  end
  ES.SafeRegister(f, "TRADE_SKILL_SHOW")
  ES.SafeRegister(f, "TRADE_SKILL_LIST_UPDATE")
  -- (solo tus lanzamientos: con todas las unidades llegaba uno por cada hechizo de cualquiera a tu alrededor)
  if not (f.RegisterUnitEvent and pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")) then ES.SafeRegister(f, "UNIT_SPELLCAST_SUCCEEDED") end
  f:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
      -- Fabricaste una con enfriamiento: ya no está lista (el juego tarda un poco en dar
      -- el enfriamiento nuevo: se vuelve a leer después)
      if unit ~= "player" or not spellID then return end
      local store = CDStore()
      local r
      for _, p in ipairs(ES.PROFESSIONS or {}) do
        r = r or (ES.Data[p.key] and ES.Data[p.key].recipes and ES.Data[p.key].recipes[spellID])
      end
      if not (r and store and ES.Planner.Cooldown(r, spellID)) then return end
      store[spellID] = time() + 3600 -- (provisional, hasta leer el de verdad)
      -- (y las que comparten su enfriamiento, igual: ver Planner.CooldownGroup)
      local group = ES.Planner.CooldownGroup(r, spellID)
      if group then
        for _, p in ipairs(ES.PROFESSIONS or {}) do
          for id, other in pairs(KnownCooldowns(p.key)) do
            if id ~= spellID and ES.Planner.CooldownGroup(other, id) == group then store[id] = store[spellID] end
          end
        end
      end
      Earn:Clear(true)
      if ES.RenderEarn then pcall(ES.RenderEarn, ES) end
      if C_Timer then C_Timer.After(1, Read) end
      return
    end
    -- (TRADE_SKILL_LIST_UPDATE llega muchas veces seguidas: una lectura para todas)
    if not C_Timer then Read() return end
    if pendingRead then return end
    pendingRead = true
    C_Timer.After(0.3, function() pendingRead = false Read() end)
  end)
end

-- Recetas con enfriamiento que sabes: cuándo están listas y qué dejan
function Earn:Cooldowns()
  local list = {}
  local res = cache
  for _, profKey in ipairs(Earn.ActiveProfessions()) do
    for id, r in pairs(KnownCooldowns(profKey)) do
      local left = Earn.CooldownLeft(id)
      local inBatch, sharedWith = false, nil
      for _, idea in ipairs(res and res.batch or {}) do if idea.e.id == id then inBatch = true end end
      -- (lista, pero comparte enfriamiento con otra que deja más: Planner.CooldownGroup)
      for _, idea in ipairs(res and res.ideas or {}) do
        if idea.e.id == id and idea.sharedWith then sharedWith = idea.sharedWith.e.itemID end
      end
      list[#list + 1] = { recipe = r, id = id, profKey = profKey, ready = left == 0, unknown = left == nil,
        left = left or 0, profit = res and res.cdProfit and res.cdProfit[id], inBatch = inBatch,
        sharedWith = sharedWith }
    end
  end
  -- (listas primero; luego las que antes estarán)
  table.sort(list, function(a, b)
    if a.unknown ~= b.unknown then return not a.unknown end
    if a.left ~= b.left then return a.left < b.left end
    return (a.recipe.name or "") < (b.recipe.name or "")
  end)
  return list
end

-- Enfriamientos para mirarlos de un vistazo (Mi oro): los que comparten enfriamiento, en una sola fila, y con
-- `account` también los de tus otros personajes (lo último que se leyó de cada uno). { { id, recipe, ids, left
-- (segundos; 0: listo; nil: no se sabe), who, class (de otro personaje), key (de qué personaje y qué
-- enfriamiento: no cambia al aprender otra receta que lo comparte) } }, los listos primero
function Earn.CooldownBoard(account)
  local list, now = {}, time()
  local function Add(rows, id, r, left, guid)
    local group = ES.Planner.CooldownGroup(r, id) or id
    local x = rows[group]
    if not x then
      x = { id = id, recipe = r, ids = {}, left = left, key = tostring(guid) .. "|" .. tostring(group) }
      rows[group] = x
      list[#list + 1] = x
    end
    x.ids[#x.ids + 1] = id
    if left and left > (x.left or -1) then x.left = left end
    if id < x.id then x.id, x.recipe = id, r end -- (siempre la misma da nombre a la fila: Arcanite)
  end
  local mine, me = {}, UnitGUID and UnitGUID("player")
  for _, p in ipairs(ES.PROFESSIONS or {}) do
    for id, r in pairs(KnownCooldowns(p.key)) do Add(mine, id, r, Earn.CooldownLeft(id), me) end
  end
  if account then
    local who = {} -- [GUID] = lo apuntado del personaje (nombre y clase) en el diario de oro
    for key, c in pairs(ES.db.goldBook and ES.db.goldBook.chars or {}) do
      if type(key) == "string" and type(c) == "table" then who[key:match("^[^-]+%-(.+)$") or key] = c end
    end
    for guid, c in pairs(type(ES.db.characters) == "table" and ES.db.characters or {}) do
      local saved = c ~= ES.charData and type(c) == "table" and type(c.cdReady) == "table" and c.cdReady
      local info = saved and who[guid]
      if info and info.name then
        local rows, first = {}, #list + 1
        for id, ready in pairs(saved) do
          for _, p in ipairs(ES.PROFESSIONS or {}) do
            local r = ES.Data[p.key] and ES.Data[p.key].recipes and ES.Data[p.key].recipes[id]
            if r and type(ready) == "number" and ready - now <= MAX_COOLDOWN and ES.Planner.Cooldown(r, id) then
              Add(rows, id, r, math.max(0, ready - now), guid)
              break
            end
          end
        end
        for i = first, #list do list[i].who, list[i].class = info.name, info.class end
      end
    end
  end
  table.sort(list, function(a, b)
    if (a.left == nil) ~= (b.left == nil) then return a.left ~= nil end
    if a.left ~= b.left then return a.left < b.left end
    if (a.who or "") ~= (b.who or "") then return (a.who or "") < (b.who or "") end
    return a.id < b.id
  end)
  return list
end

-- Materiales de profesiones en tus bolsas que no usa ninguna receta que sabes:
-- candidatos a vender (precio de la AH y del vendedor)
local function BagItems()
  local items = {}
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local itemID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  if not numSlots or not itemID then return items end
  for _, bag in ipairs(ES.CarriedBags()) do
    for slot = 1, numSlots(bag) or 0 do
      local id = itemID(bag, slot)
      if id then items[id] = true end
    end
  end
  return items
end

-- Munición (flechas, balas): la gastan los cazadores aunque una receta la pida (Razor
-- Arrow en Explosive Arrow), así que no se propone venderla
-- (classID 6 = Projectile; INVTYPE_AMMO es su hueco de equipo)
local function IsAmmo(itemID)
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not instant then return false end
  local _, _, _, equipLoc, _, classID = instant(itemID)
  return equipLoc == "INVTYPE_AMMO" or classID == 6
end

-- Materiales que quitaste de "Materiales que llevas y no usas" con la ✕ de su fila
-- (Discord: le proponía vender cosas que guarda para otra cosa).
-- ES.db.earnHiddenItems[objeto]: aparte de earnHidden, que es de recetas
function Earn.IsItemHidden(itemID)
  return ES.db.earnHiddenItems ~= nil and ES.db.earnHiddenItems[itemID] == true
end

function Earn.SetItemHidden(itemID, hidden)
  ES.db.earnHiddenItems = ES.db.earnHiddenItems or {}
  ES.db.earnHiddenItems[itemID] = hidden and true or nil
  if not next(ES.db.earnHiddenItems) then ES.db.earnHiddenItems = nil end
end

-- Los quitados: { itemID, ... }, por número (el nombre lo pone quien los pinta)
function Earn.HiddenItemList()
  local list = {}
  for id in pairs(ES.db.earnHiddenItems or {}) do list[#list + 1] = id end
  table.sort(list)
  return list
end

function Earn:Leftovers()
  local used = {}
  for _, profKey in ipairs(Earn.MyProfessions()) do
    local data = ES.Data[profKey]
    ES.Planner.Annotate(data)
    for id, r in pairs(data.recipes) do
      if ES:IsRecipeKnown(id) then
        for _, rq in ipairs(r.r) do used[rq[1]] = true end
      end
    end
  end
  local scan = ES:CurrentScan()
  local list, hidden = {}, 0
  local minLine = Earn.MinLine()
  for id in pairs(BagItems()) do
    if not used[id] and ES.History:IsTracked(id) and not IsAmmo(id) and not Earn.IsItemHidden(id) then
      local count = ES:ItemCount(id)
      local ah = scan and scan.items[id]
      local vendor = ES:VendorSellPrice(id) or 0
      -- En la AH, al precio realista (si el mínimo está inflado, el de los últimos días)
      local fair = ah and ES.Market:FairPrice(id, ah.minUnit)
      local ahPrice = fair and ES.Market.ListPrice(fair)
      local best = math.max(vendor, ahPrice and ahPrice * 0.95 or 0) -- 5% de comisión
      if best > 0 and best * count >= minLine then
        list[#list + 1] = { itemID = id, count = count, ahPrice = ahPrice, fair = fair, vendor = vendor, value = best * count }
      elseif best > 0 then
        hidden = hidden + 1
      end
    end
  end
  table.sort(list, function(a, b) return a.value > b.value end)
  return list, hidden
end
