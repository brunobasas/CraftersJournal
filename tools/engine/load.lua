-- Motor de rutas fuera del juego: carga los archivos del addon que calculan las rutas
-- (los mismos, sin copiar ni traducir) con el anfitrión de tools/engine/host.lua en vez
-- de la API de WoW. Lo usan la categoría de pruebas `engine` y el servidor de la web
-- (CraftersJournal-Services, server/src/engine), que corre este archivo con un Lua 5.1.
--
--   local Engine = dofile("tools/engine/load.lua")
--   local engine = Engine.New(read)     -- read(ruta) -> texto del archivo (rutas del .toc, con "/")
--   engine.SetContext(ctx)              -- precios, bolsas, recetas sabidas... (ver host.lua)
--   local plan = engine.Plan("Tailoring", 1, 300, { opciones })
--   local summary = engine.Summary(plan) -- tabla plana, para JSON y para comparar
--
-- Cada motor es un entorno Lua aparte (setfenv): sus globales (la "API de WoW" del
-- anfitrión) no tocan las del que lo carga.

local Engine = {}

-- Archivos del motor, en el orden del .toc (la prueba `engine` comprueba que están en él
-- y en este orden). Datos de profesiones y de PNJ, y la lógica que usa el planificador:
-- historial de precios y precio justo (History, Market), de dónde sale cada receta y quién enseña cada rango (Waypoints)
Engine.FILES = {
  "Data/Leatherworking.lua", "Data/Enchanting.lua", "Data/Tailoring.lua", "Data/Blacksmithing.lua",
  "Data/Alchemy.lua", "Data/Engineering.lua", "Data/Cooking.lua", "Data/FirstAid.lua", "Data/Mining.lua", "Data/Stations.lua",
  "Data/Sources.lua", "Data/MatVendors.lua", "Data/Crates.lua",
  "History.lua", "Market.lua", "Waypoints.lua", "Planner.lua",
}
Engine.HOST = "tools/engine/host.lua"

-- Las profesiones con ruta (las de ES.PROFESSIONS en Core.lua)
Engine.PROFESSIONS = { "Leatherworking", "Enchanting", "Tailoring", "Blacksmithing", "Alchemy", "Engineering", "Cooking", "FirstAid" }

-- Lo que hace falta de Lua en el entorno del motor (lo demás del addon es del juego)
local STD = { "assert", "error", "ipairs", "next", "pairs", "pcall", "print", "rawequal", "rawget", "rawset",
  "select", "setmetatable", "getmetatable", "tonumber", "tostring", "type", "unpack", "xpcall",
  "loadstring", "setfenv", "getfenv", "collectgarbage", "math", "string", "table", "coroutine", "os", "bit" }

function Engine.New(read)
  local env = {}
  for _, k in ipairs(STD) do env[k] = _G[k] end
  env._G = env
  local ES = {}
  local function run(path)
    local src = assert(read(path), "no se puede leer " .. path)
    src = src:gsub("^\239\187\191", "") -- (BOM)
    local fn = assert(loadstring(src, "@" .. path))
    setfenv(fn, env)
    return fn("CraftersJournal", ES)
  end
  local host = run(Engine.HOST)
  for _, f in ipairs(Engine.FILES) do run(f) end
  host.Ready()
  host.env = env
  host.run = run
  return host
end

-- Contexto de ejemplo: el escaneo de la AH de las pruebas del addon (Fixtures.Scan de
-- tools/tests/fixtures.lua, el mismo archivo), a la hora fija de las pruebas. Con él, la
-- ruta del motor del servidor se compara con la instantánea de la categoría `engine`
Engine.SAMPLE_NOW = 2000000 -- (NOW de tools/tests/wow.lua)
function Engine.SampleContext(engine)
  local env = engine.env
  env.NOW = Engine.SAMPLE_NOW
  env.ES = engine.ES
  env.ProfessionKeys = function() return Engine.PROFESSIONS end
  engine.run("tools/tests/fixtures.lua")
  local scan = env.Fixtures.Scan()
  env.Fixtures, env.ES, env.ProfessionKeys = nil, nil, nil
  return { faction = "Alliance", level = 60, now = Engine.SAMPLE_NOW, scan = scan }
end

return Engine
