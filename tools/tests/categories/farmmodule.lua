-- Farmeo como módulo aparte (split-farming-module, Bruno 2026-12-22: en Reddit, «el addon lo
-- mete todo» y el farmeo se cargaba siempre). Farmeo es otro addon, CraftersJournal_Farming,
-- LoadOnDemand: el núcleo lo carga solo al usarlo (la pestaña, /cj farm, o al entrar con una
-- sesión en marcha o el panel abierto). Desmarcado en la lista de addons, no hay pestaña y el
-- resto funciona; lo guardado (CraftersJournalDB.farm, lo que sube la app) no se toca.
-- En esta categoría las pruebas empiezan con el módulo SIN cargar, como en el juego
-- (LAZY_FARM_CATEGORIES en tools/run_tests.py); { farm = "disabled" | "missing" }: desmarcado
-- o sin instalar (tests/wow.lua, ADDON_STATE).

local FARM = "CraftersJournal_Farming"

local function Loads() return ADDON_LOAD_COUNT[FARM] or 0 end

local function HasTab(key)
  for _, tab in ipairs(ES:GetMainFrame().tabs or {}) do
    if tab.key == key and tab:IsShown() then return true end
  end
  return false
end

-- Lo de antes que hubiera guardado un jugador que farmeaba: dos sesiones paradas
local function SavedFarm(db)
  db.farm = { v = 1, sessions = {
    { id = "aaaaaaaaaaaa", started = NOW - 7200, ended = NOW - 3600, char = "Bruno", segs = {} },
    { id = "bbbbbbbbbbbb", started = NOW - 3000, ended = NOW - 1200, char = "Bruno", segs = {} },
  }, totals = {} }
  return db
end

test("sin usar Farmeo no se carga: entrar, abrir la ventana y las demás pestañas", function()
  OpenMain()
  for _, key in ipairs({ "home", "shopping", "money", "inventory", "invest", "favor", "calc", "patterns" }) do
    ES:SelectPage(key)
    RunTimers()
  end
  expect_eq(Loads(), 0, "veces que se cargó el módulo")
  expect(ES.Farm == nil and ES.FarmUI == nil and ES.Data.FarmSpawns == nil, "Farmeo cargado sin usarlo")
  expect(not ES.FarmEnabled(), "Farmeo «encendido» sin cargar")
  -- La pestaña sí está (el módulo está instalado y activado): al pulsarla se carga
  expect(ES.FarmAvailable(), "el módulo no cuenta como disponible")
  expect(HasTab("farm"), "sin la pestaña Farmeo")
  -- (y nada de él en el chat de ayuda ni en los eventos: el núcleo no lo pide)
  FireEvent("ZONE_CHANGED_NEW_AREA")
  FireEvent("LOOT_READY")
  RunTimers()
  expect_eq(Loads(), 0, "veces que se cargó con eventos")
end, { state = "full" })

test("la pestaña Farmeo lo carga una vez y se ve su página; graba en lo del núcleo", function()
  OpenPage("farm")
  expect_eq(Loads(), 1, "veces que se cargó el módulo")
  expect(ES.FarmEnabled() and ES.FarmUI, "Farmeo no quedó listo")
  local main = ES:GetMainFrame()
  expect(main.pages.farm and main.pages.farm:IsVisible(), "no se ve la página de Farmeo")
  expect_eq(ES.db.lastPage, "farm", "la página recordada")
  -- Otra pestaña y vuelta: no se carga otra vez
  OpenPage("money")
  OpenPage("farm")
  expect_eq(Loads(), 1, "veces que se cargó al volver")
  expect(main.pages.farm:IsVisible(), "no se ve la página de Farmeo al volver")
  -- Graba como siempre, en CraftersJournalDB.farm (la app lo lee ahí: formato A1)
  SetPlayerMap(1446)
  expect(ES.Farm.Start(), "no empieza una sesión")
  expect(type(CraftersJournalDB.farm) == "table" and CraftersJournalDB.farm.current, "la sesión no está en CraftersJournalDB.farm")
  ES.Farm.Stop()
  expect_eq(#CraftersJournalDB.farm.sessions, 0, "una sesión sin botín no se guarda")
end)

test("/cj farm lo carga y abre el panel", function()
  SlashCmdList.CRAFTERSJOURNAL("farm")
  RunTimers()
  expect_eq(Loads(), 1, "veces que se cargó el módulo")
  expect(ES.FarmEnabled(), "Farmeo no quedó listo")
  expect(ES.db.farmPanel and ES.db.farmPanel.shown, "el panel no se abrió")
end)

-- La ventana se abre en la primera pestaña (Opciones > Pestañas): si es Farmeo, se carga al abrirla
test("con Farmeo como primera pestaña, se carga al abrir la ventana", function()
  -- (el orden entero, con Farmeo delante: Opciones > Pestañas)
  local order = { "farm" }
  for _, key in ipairs(ES.Tabs.Order()) do if key ~= "farm" then order[#order + 1] = key end end
  ES.db.tabOrder = order
  expect_eq(ES.Tabs.StartKey(), "farm", "la primera pestaña")
  expect_eq(Loads(), 0, "se cargó al entrar sin sesión")
  OpenMain()
  expect_eq(Loads(), 1, "no se cargó al abrir la ventana en Farmeo")
  expect(ES:GetMainFrame().pages.farm:IsVisible(), "no se ve la página de Farmeo")
  expect_eq(ES.db.lastPage, "farm", "la página abierta")
end)

test("con una sesión en marcha se carga al entrar y sigue grabando", function()
  local db = SavedFarm(Fixtures.State("scan"))
  db.farm.current = { id = "cccccccccccc", started = NOW - 600, char = "?", segs = {}, running = true, left = NOW - 60 }
  Boot(db)
  expect_eq(Loads(), 1, "no se cargó al entrar con la sesión a medias")
  expect_eq(ES.Farm.State(), "running", "la sesión no sigue en marcha")
  expect_eq(#ES.db.farm.sessions, 2, "sesiones guardadas")
end, { boot = false })

test("con el panel abierto se carga al entrar y el panel sigue a la vista", function()
  local db = Fixtures.State("scan")
  db.farmPanel = { shown = true }
  Boot(db)
  expect_eq(Loads(), 1, "no se cargó al entrar con el panel abierto")
  expect(ES.db.farmPanel.shown, "el panel se cerró")
end, { boot = false })

-- Los nombres de las criaturas (Data/NpcNames_*.lua) llegan con el módulo: si el idioma ya se
-- había convertido en tabla (Core.lua, ES.NamesFor), se rehace al cargarlo
test("los nombres de criaturas en español llegan al cargarlo aunque el idioma ya estuviera convertido", function()
  local before = ES.NamesFor("es")
  expect(not (before and before.npcs and before.npcs[38]), "nombres de criaturas sin el módulo")
  OpenPage("farm")
  local after = ES.NamesFor("es")
  expect_eq(after and after.npcs and after.npcs[38], "Matón Defias", "nombre de la criatura 38 tras cargarlo")
end)

-- (farm-module-language, Bruno 31-12) Las actividades salían en español en todos los idiomas: el módulo registra sus
-- textos al cargarse, ya traducido lo demás. Al abrir la pestaña y al cargarse solo al entrar
-- (un arranque por prueba: el segundo encontraría el módulo ya cargado)
for _, lang in ipairs({ "en", "de", "fr", "ru" }) do
  for _, how in ipairs({ "al abrir la pestaña", "al entrar" }) do
    test("Farmeo recién cargado sale en tu idioma (" .. lang .. "): " .. how, function()
      Boot({ lang = lang, farmPanel = how == "al entrar" and { shown = true } or nil })
      expect_eq(Loads(), how == "al entrar" and 1 or 0, "veces que se cargó al entrar")
      OpenPage("farm")
      for act, text in pairs({ mobs = "Bichos", skinning = "Desuello", pickpocket = "Robar", mining = "Minería",
        herbalism = "Herboristería", fishing = "Pesca", chests = "Cofres" }) do
        expect_eq(ES.FarmUI.ActivityName(act), ES.Locales[lang][text], act)
      end
      LOCALIZED_CLASS_NAMES_MALE = nil -- (los nombres de clase de reserva)
      expect_eq(ES.FarmUI.ClassName("WARRIOR"), ES.Locales[lang]["Guerrero"], "clase")
    end, { boot = false })
  end
end

local function WithoutModule()
  OpenMain()
  expect(not HasTab("farm"), "sale la pestaña Farmeo")
  expect(not ES.FarmAvailable(), "Farmeo cuenta como disponible")
  -- Ni la pestaña (aunque fuera tu última página) ni /cj farm: el resto, como siempre
  no_error(function()
    ES:SelectPage("farm")
    RunTimers()
    SlashCmdList.CRAFTERSJOURNAL("farm")
    SlashCmdList.CRAFTERSJOURNAL("")
    for _, key in ipairs({ "home", "shopping", "money", "inventory", "invest", "favor", "calc", "patterns", "Leatherworking" }) do
      ES:SelectPage(key)
      RunTimers()
    end
    FireEvent("LOOT_READY")
    FireEvent("PLAYER_LOGOUT")
  end)
  expect(ES.db.lastPage ~= "farm", "se quedó en una página de Farmeo que no hay")
  expect(ES.Farm == nil, "Farmeo cargado")
  -- Lo guardado de Farmeo sigue ahí (al volver a activarlo está todo; la app lo ve igual)
  expect_eq(#ES.db.farm.sessions, 2, "sesiones guardadas")
  expect_eq(ES.db.farm.sessions[1].id, "aaaaaaaaaaaa", "la primera sesión")
end

test("desmarcado en la lista de addons: sin pestaña ni /cj farm, el resto funciona y lo guardado sigue", function()
  local db = SavedFarm(Fixtures.State("full"))
  db.farmPanel = { shown = true } -- (ni con el panel abierto la vez anterior)
  Boot(db)
  WithoutModule()
  expect_eq(Loads(), 0, "veces que se cargó el módulo")
end, { boot = false, farm = "disabled" })

test("sin instalar (un zip sin la carpeta): igual que desmarcado", function()
  local db = SavedFarm(Fixtures.State("full"))
  db.farm.current = { id = "cccccccccccc", started = NOW - 600, char = "?", segs = {}, running = true }
  Boot(db)
  WithoutModule()
  expect(ES.db.farm.current, "la sesión a medias se borró")
end, { boot = false, farm = "missing" })

-- Lo que se ahorra quien no farmea: el módulo es lo más pesado que no hace falta para subir
-- profesiones (Data/FarmSpawns.lua solo, ~1,5 MB)
test("lo que se ahorra sin Farmeo: memoria del módulo al cargarlo", function()
  collectgarbage("collect")
  collectgarbage("collect")
  local core = collectgarbage("count")
  OpenPage("farm")
  collectgarbage("collect")
  collectgarbage("collect")
  local farm = collectgarbage("count") - core
  expect(farm > 1500, "el módulo de Farmeo ocupa %d KB: ¿se ha cargado algo antes?", math.floor(farm))
  note("Farmeo ocupa %d KB al cargarlo; el resto del addon, con sus pruebas, %d KB", math.floor(farm), math.floor(core))
end)
