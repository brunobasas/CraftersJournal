-- Datos reales de las pruebas de sentido común (sense) y de rendimiento (perf): tus
-- SavedVariables y los datos de la app (CraftersJournalData), anonimizados por
-- tools/make_real_fixture.py en tools/tests/real/ (solo en tu copia: no van a git).
-- openspec release-safety-net.
--
--   RealData("db")    -> { CraftersJournalDB = ... }   lo guardado (4 MB)
--   RealData("app")   -> { CraftersJournalCommunity, CraftersJournalPrices }  la app
--   BootReal(opts)    arranca el addon como en el juego con todo eso (ver abajo)
--
-- El personaje que juega es el alquimista de Bruno (en los datos, "Bruno" con el GUID del
-- juego simulado): sus recetas sabidas, sus lotes, sus rutas y su escaneo.

-- Las profesiones del personaje, con su nivel (lo guardado no lo trae: es lo que tiene)
REAL_SKILLS = { Alchemy = { 300, 300 }, Tailoring = { 300, 300 } }
REAL_CHAR = "Bruno-Player-1-00000001"
REAL_HOUSE = "gm14-Alliance"

function RealData(name)
  local text = REAL_TEXT and REAL_TEXT(name)
  if not text then
    error("faltan los datos reales (tools/tests/real/" .. name .. ".lua.gz): lanza python tools/make_real_fixture.py", 2)
  end
  local f = assert(loadstring(text, "=real/" .. name))
  local env = {}
  setfenv(f, env)
  f()
  return env
end

-- Arranca el addon con los datos reales, como al entrar en el juego:
--   opts.app = false     sin los datos de la app (solo tu escaneo)
--   opts.skills          otras profesiones ({ [prof] = { nivel, tope } })
--   opts.db              lo guardado ya leído (RealData("db").CraftersJournalDB)
--   opts.before(db)      cambia lo guardado antes de arrancar (ajustes de una prueba)
-- La hora: media hora después del último escaneo (el tuyo o el de la comunidad). Devuelve ES.db
function BootReal(opts)
  opts = opts or {}
  local db = opts.db or RealData("db").CraftersJournalDB
  local latest = 0
  for _, s in pairs(db.scans or {}) do latest = math.max(latest, s.time or 0) end
  if opts.app ~= false then
    local app = RealData("app")
    rawset(_G, "CraftersJournalCommunity", app.CraftersJournalCommunity)
    rawset(_G, "CraftersJournalPrices", app.CraftersJournalPrices)
    for _, h in pairs(app.CraftersJournalPrices and app.CraftersJournalPrices.houses or {}) do
      latest = math.max(latest, h.time or 0)
    end
  end
  NOW = latest + 1800
  GAME_MODE, FACTION = 14, "Alliance"
  local skills = opts.skills or REAL_SKILLS
  local known = db.known and db.known[REAL_CHAR] or {}
  for prof, s in pairs(skills) do
    SKILLS[ES.Data[prof].skillLine] = { s[1], s[2] }
    for _, id in pairs(known[prof] or {}) do KNOWN_SPELLS[id] = true end
  end
  if opts.before then opts.before(db) end
  Boot(db)
  return ES.db
end
