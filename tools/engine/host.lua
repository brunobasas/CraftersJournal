-- Anfitrión del motor de rutas fuera del juego (ver tools/engine/load.lua).
-- En el juego, el planificador pregunta al addon (Core.lua, History.lua, Keys.lua...)
-- por tus bolsas, tus recetas, los precios del escaneo, tu bando, tu reputación y tus
-- ajustes; esas funciones leen la API de WoW. Aquí son las mismas funciones (mismos
-- nombres y mismas respuestas), pero leen de un contexto: una tabla de datos simple que
-- se puede mandar como JSON.
--
-- Contexto (todo opcional):
--   faction   = "Alliance" | "Horde"          (por defecto "Alliance")
--   class     = "ROGUE"... (la de UnitClass; sin ella, fuera las recetas de clase)
--   level     = nivel del personaje           (60)
--   money     = cobre                         (0)
--   scan      = { time = t, items = { [itemID] = { minUnit =, listings =, quantity =, median = } } }
--               el escaneo de la AH (el formato de ES.db.scans)
--   bags      = { [itemID] = unidades }       lo que llevas (ES:ItemCount)
--   known     = { [spellID] = true }          recetas y especializaciones que sabes
--   skills    = { [skillLine] = { nivel, tope } }  profesiones que tienes
--   standing  = { [facción] = nivel }         reputación (4 neutral ... 8 exaltado)
--   quests    = { [questID] = true }          misiones hechas
--   sell      = { [itemID] = cobre }          precio de vendedor que da el juego (si no, Data.SellPrices)
--   cast      = { [spellID] = ms }            tiempo de lanzamiento de cada receta (si no, 3 s)
--   realm     = clave de la AH (la de ES.db.history/track; por defecto "web-<bando>")
--   now       = hora (segundos; por defecto la del sistema)
--   db        = { ... }                       lo guardado que mira el planificador (trainerFees,
--               trainerMissing, unlockSeen, batchCrafts, track, history...); por defecto vacío
--
-- Si el planificador empieza a usar otra función del addon que lea el juego, hay que
-- añadirla aquí: la prueba `engine` lo detecta (la ruta deja de salir igual o falla).

local _, ES = ...
local host = {}
local ctx = {}

-- Textos: la clave tal cual (el motor no pinta nada; los textos de las filas los pone
-- la interfaz con Locales/)
ES.L = setmetatable({}, { __index = function(_, k) return k end })
function ES.Localize(t) return t end -- (Locale.lua: traduce tablas de textos al cambiar de idioma)
ES.MemParts = {}
function ES.MemPart() end
function ES.Yield() end -- (en el juego, el cálculo se reparte en fotogramas: Jobs.lua)
host.errors = {}
function ES:RecordError(kind, msg) host.errors[#host.errors + 1] = tostring(kind) .. ": " .. tostring(msg) end

-- Marcos: algunos archivos del motor se apuntan a eventos del juego al cargar (Market.lua:
-- preparar el índice al entrar). Aquí no llega ningún evento: un marco que no hace nada
local function Noop() end
local frame = setmetatable({}, { __index = function() return Noop end })
function CreateFrame() return frame end
function ES.SafeRegister() end

-- La "API de WoW" que lee el motor directamente (Planner.lua, Waypoints.lua)
function time() return ctx.now or os.time() end
function UnitFactionGroup() return ctx.faction or "Alliance" end
function UnitLevel() return ctx.level or 60 end
function GetMoney() return ctx.money or 0 end
C_QuestLog = { IsQuestFlaggedCompleted = function(id) return (ctx.quests or {})[id] == true end }
C_Spell = { GetSpellInfo = function(id)
  local ms = ctx.cast and ctx.cast[id]
  return ms and { castTime = ms } or nil
end }
-- Profesiones que tienes (Planner: ES:GetProfessionSkill)
function GetNumSkillLines() return 0 end
function GetProfessions() return end
function GetProfessionInfo() return nil end
function ES:GetProfessionSkill(skillLine)
  local s = ctx.skills and ctx.skills[skillLine]
  if s then return s[1], s[2] end
  return nil
end

-- Personaje y AH (Keys.lua)
function ES:RealmKey() return ctx.realm or ("web-" .. (ctx.faction or "Alliance")) end
ES.Keys = { IsPending = function() return false end }
function ES:CharKey() return "web" end

-- Bolsas y recetas (Core.lua)
function ES:ItemCount(itemID) return (ctx.bags or {})[itemID] or 0 end
function ES:IsRecipeKnown(spellID)
  if not spellID or spellID <= 0 then return false end
  return (ctx.known or {})[spellID] == true
end
local SPEC_SPELLS = { -- (Core.lua)
  Armorsmith = 9788, Weaponsmith = 9787,
  Swordsmith = 17039, Hammersmith = 17040, Axesmith = 17041,
  Gnomish = 20219, Goblin = 20222,
  Dragonscale = 10656, Elemental = 10658, Tribal = 10660,
}
function ES:HasSpecialization(spec) return self:IsRecipeKnown(SPEC_SPELLS[spec]) end
function ES:Standing(factionID) return (ctx.standing or {})[factionID] or 4, nil end
function ES:RepMet(rep) return not rep or (self:Standing(rep[1])) >= rep[2] end

-- Precios (History.lua, CommunityPrices.lua). History.lua es del motor (el historial
-- de precios con el que Market.lua calcula el precio justo), pero su precio de vendedor
-- lee el juego: el del anfitrión se pone después de cargarlo (host.Ready)
local function VendorSellPrice(_, itemID)
  local live = ctx.sell and ctx.sell[itemID]
  if live then return live end
  return ES.Data.SellPrices[itemID]
end
local function SellPriceIsLive(_, itemID) return ctx.sell ~= nil and ctx.sell[itemID] ~= nil end
function ES:CurrentScan() return ctx.scan end

-- Sin ruta empezada ni Lista de compra (eso es del juego: ProfessionUI.lua, Shopping.lua)
function ES:RouteLock() return nil end

-- Recetas del otro bando o de otra clase (Thistle Tea, solo pícaro): fuera, como hace el
-- addon al entrar (Core.lua, ES:DropOtherFactionRecipes). Aquí sin borrarlas para
-- siempre: el mismo motor sirve a personajes distintos. Sin clase en el contexto se
-- quitan todas las de clase
local PROFESSIONS = { "Leatherworking", "Enchanting", "Tailoring", "Blacksmithing", "Alchemy", "Engineering", "Cooking", "FirstAid" }
local allRecipes
local function FilterRecipes()
  if not allRecipes then
    allRecipes = {}
    for _, key in ipairs(PROFESSIONS) do
      local copy = {}
      for id, r in pairs(ES.Data[key] and ES.Data[key].recipes or {}) do copy[id] = r end
      allRecipes[key] = copy
    end
  end
  local mine = ctx.faction or "Alliance"
  for key, all in pairs(allRecipes) do
    local recipes = ES.Data[key].recipes
    for id in pairs(recipes) do recipes[id] = nil end
    for id, r in pairs(all) do
      if not ((r.faction and r.faction ~= mine) or (r.class and r.class ~= ctx.class)) then recipes[id] = r end
    end
  end
end

function host.SetContext(c)
  ctx = c or {}
  if ES.Data then FilterRecipes() end
  ES.db = ctx.db or {}
  ES.repStamp = nil
  -- (lo que el motor guarda entre cálculos depende del contexto: se vacía)
  if ES.Waypoints and ES.Waypoints.ResetCache then ES.Waypoints.ResetCache() end
  if ES.Planner and ES.Planner.ClearCraftSeconds then ES.Planner.ClearCraftSeconds() end
  if ES.Market and ES.Market.ClearTSM then ES.Market.ClearTSM() end
end

function host.Ready()
  ES.VendorSellPrice, ES.SellPriceIsLive = VendorSellPrice, SellPriceIsLive
  host.ES = ES
  host.SetContext(ctx)
end

-- La ruta de `profKey` de `from` a `to`. `opts`: las de ES:PlanOptions (ProfessionUI.lua);
-- sin ellas, las de por defecto del addon (sin ajustes ni bolsas)
function host.Plan(profKey, from, to, opts)
  local o = {}
  for k, v in pairs(opts or {}) do o[k] = v end
  o.from, o.to = from, to
  if o.hours == nil then o.hours = 24 end
  if o.ignoreSupply == nil then o.ignoreSupply = true end
  if o.includeScrolls == nil then o.includeScrolls = false end
  if o.reuseCrafted == nil then o.reuseCrafted = true end
  if o.sourcedScrolls == nil then o.sourcedScrolls = ES.Waypoints.SOURCED_PROFESSIONS[profKey] or nil end
  if o.tools == nil then
    local tools = {}
    for _, tool in pairs(ES.Data.Tools or {}) do
      local n = ES:ItemCount(tool.item)
      if n > 0 then tools[tool.item] = n end
    end
    o.tools = tools
  end
  return ES.Planner:Plan(ES.Data[profKey], o)
end

-- Resumen plano de una ruta (para JSON y para comparar el motor con el addon):
--   reached, net (coste neto), reagentCost, resale (lo que recuperas vendiendo), fees, toolsCost
--   steps    = { { id, name, from, to, crafts, fee, learn = de dónde se aprende, output, total } }
--   ranks    = { { cap, fee, skill } }                  rangos que hay que entrenar
--   shopping = { { itemID, name, quantity, source = "ah" | "vendor", unit, total } }
--   crafted  = { { itemID, name, quantity, recipe, from, owned } }   lo que se fabrica por el camino
--              (quantity: las que hay que fabricar; owned: las que salen de tus bolsas; total: lo
--              que piden los pasos, como la fila del addon; have: lo que llevas)
-- (cobre redondeado; los nombres, en inglés: los datos)
function host.Summary(plan)
  local function round(x) return type(x) == "number" and math.floor(x + 0.5) or x end
  local names = ES.Data.ItemNames or {}
  local out = { reached = plan.reached, net = round(plan.net), reagentCost = round(plan.reagentCost),
    resale = round(plan.resale), fees = round(plan.fees), toolsCost = round(plan.toolsCost),
    steps = {}, ranks = {}, shopping = {}, crafted = {} }
  for _, st in ipairs(plan.steps or {}) do
    local r = st.recipe
    out.steps[#out.steps + 1] = { id = st.id, name = r and (r.nameEN or r.name), from = st.from, to = st.to,
      crafts = st.crafts, fee = round(st.fee), learn = st.learnSource, total = round(st.total),
      output = r and r.out and r.out[1] or nil }
  end
  for _, rk in ipairs(plan.ranks or {}) do
    out.ranks[#out.ranks + 1] = { cap = rk.cap, fee = round(rk.fee), skill = rk.skill }
  end
  for _, it in ipairs(plan.shopping or {}) do
    out.shopping[#out.shopping + 1] = { itemID = it.itemID, name = names[it.itemID], quantity = it.quantity,
      source = it.source, unit = round(it.unit), total = round(it.total) }
  end
  local crafted = {}
  for _, c in ipairs(plan.crafted or {}) do
    crafted[#crafted + 1] = { itemID = c.itemID, name = names[c.itemID], quantity = c.quantity,
      recipe = c.recipe and c.recipe.id, from = c.from, owned = c.owned,
      -- Como la fila «Fabrica 477× Bolt of Runecloth» del addon: lo que piden los pasos (en
      -- fabricaciones enteras, «502 en total») y lo que llevas («tienes 25»)
      total = ES.Planner.CraftedStepsTotal and ES.Planner.CraftedStepsTotal(plan, c.itemID) or nil,
      have = ES:ItemCount(c.itemID) }
  end
  -- (plan.crafted sale en el orden de una tabla: aquí, por nivel y objeto)
  table.sort(crafted, function(x, y)
    if (x.from or 0) ~= (y.from or 0) then return (x.from or 0) < (y.from or 0) end
    return x.itemID < y.itemID
  end)
  out.crafted = crafted
  return out
end

return host
