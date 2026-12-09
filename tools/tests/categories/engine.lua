-- Motor de rutas fuera del juego (tools/engine/): los archivos del addon que calculan
-- las rutas, cargados sin la API de WoW con el anfitrión de tools/engine/host.lua. Es lo
-- que corre la web (CraftersJournal-Services, con un Lua 5.1 para Node). Aquí se
-- comprueba que da exactamente la misma ruta que el addon: si el planificador empieza a
-- pedir algo nuevo al juego y el anfitrión no lo tiene, estas pruebas fallan.

local function Read(path)
  local f = io.open(ADDON_DIR .. "/" .. path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local Engine = assert(loadstring(Read("tools/engine/load.lua"), "=tools/engine/load.lua"))()

-- El contexto del motor con lo que ve el addon en la prueba: el escaneo, bando, nivel,
-- bolsas, recetas sabidas, profesiones y lo guardado
local function ContextFromGame()
  local skills = {}
  for line, s in pairs(SKILLS or {}) do skills[line] = { s[1], s[2] } end
  return {
    faction = FACTION, class = select(2, UnitClass("player")), realm = ES:RealmKey(), level = UnitLevel("player"), money = GetMoney(), now = NOW,
    scan = ES:CurrentScan(), bags = BAGS, known = KNOWN_SPELLS, skills = skills,
    quests = QUESTS_DONE, db = ES.db,
  }
end

-- Opciones de la ruta como las arma el addon (ES:PlanOptions), sin la pista de la ruta
-- anterior (es de esta sesión del juego, la web no la tiene) ni tablas del addon
local function EngineOptions(profKey)
  local o = {}
  for k, v in pairs(ES:PlanOptions(profKey, 1, 300)) do o[k] = v end
  o.hint = nil
  expect(o.foreignProducers == nil, "las recetas de otras profesiones aún no se pasan al motor")
  return o
end

-- Primera diferencia entre dos resúmenes (o nil si son iguales)
local function Diff(a, b, path)
  if type(a) ~= type(b) then return path .. ": " .. tostring(a) .. " / " .. tostring(b) end
  if type(a) ~= "table" then
    if a ~= b then return path .. ": addon " .. tostring(a) .. ", motor " .. tostring(b) end
    return nil
  end
  for k, v in pairs(a) do
    local d = Diff(v, b[k], path .. "." .. tostring(k))
    if d then return d end
  end
  for k, v in pairs(b) do
    if a[k] == nil then return path .. "." .. tostring(k) .. ": solo en el motor (" .. tostring(v) .. ")" end
  end
  return nil
end

test("Motor: sus archivos están en el .toc y en el mismo orden", function()
  local pos = {}
  for i, f in ipairs(TOC_FILES) do pos[(f:gsub("\\", "/"))] = i end
  local last = 0
  for _, f in ipairs(Engine.FILES) do
    expect(pos[f], "%s no está en CraftersJournal.toc", f)
    expect(pos[f] > last, "%s va antes en el .toc que el archivo anterior de la lista", f)
    last = pos[f]
  end
end)

test("Motor: carga sin la API de WoW y sin tocar las globales de quien lo carga", function()
  local before = {}
  for k in pairs(_G) do before[k] = true end
  local engine = Engine.New(Read)
  expect(engine.ES.Planner and engine.ES.Planner.Plan, "sin planificador")
  expect(engine.ES.Data.Tailoring and engine.ES.Data.Tailoring.recipes, "sin datos")
  expect(engine.ES ~= ES, "el motor usa el ES del addon")
  for k in pairs(_G) do expect(before[k], "global nueva: %s", tostring(k)) end
  expect(#engine.errors == 0, "errores: %s", engine.errors[1] or "")
end)

-- Las 8 profesiones, 1→300, con el escaneo de las pruebas: el motor suelto da la misma
-- ruta que el addon (pasos, fabricaciones, coste, compra y lo que se fabrica antes)
for _, prof in ipairs(Engine.PROFESSIONS) do
  test("Motor: " .. prof .. " 1-300 sale igual que en el addon", function()
    local addon = PlanRoute(prof, 1, 300)
    local engine = Engine.New(Read)
    engine.SetContext(ContextFromGame())
    local plan = engine.Plan(prof, 1, 300, EngineOptions(prof))
    local a, b = engine.Summary(addon), engine.Summary(plan)
    expect(#a.steps > 0, "la ruta del addon no tiene pasos")
    local d = Diff(a, b, prof)
    expect(not d, "distinta: %s", d or "")
    expect(#engine.errors == 0, "errores: %s", engine.errors[1] or "")
  end)
end

-- La ruta del motor con el contexto de ejemplo (Engine.SampleContext: el mismo escaneo,
-- sin nada guardado). La prueba del servidor compara la suya con esta instantánea
-- (tools/tests/snapshots/engine.json)
for _, prof in ipairs({ "Tailoring", "Blacksmithing" }) do
  test("Motor: ruta de ejemplo de " .. prof .. " para la web", function()
    local engine = Engine.New(Read)
    engine.SetContext(Engine.SampleContext(engine))
    local s = engine.Summary(engine.Plan(prof, 1, 300))
    expect(#s.steps > 0, "sin pasos")
    snapshot(prof .. " 1-300", s)
  end)
end

-- Exportar a la web (Export.lua) ------------------------------------------------

-- Lee el código como la web (server/src/engine/share.ts): la receta de cada nivel
local function DecodeExport(code)
  local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  local body = code:sub(#ES.RouteExport.PREFIX + 1)
  local bits, out = {}, {}
  for i = 1, #body do
    local v = B64:find(body:sub(i, i), 1, true) - 1
    for k = 5, 0, -1 do bits[#bits + 1] = math.floor(v / 2 ^ k) % 2 end
  end
  for i = 1, #bits - 7, 8 do
    local n = 0
    for k = 0, 7 do n = n * 2 + bits[i + k] end
    out[#out + 1] = string.char(n)
  end
  local text = table.concat(out)
  local f = {}
  for part in (text .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
  local choice, via = {}, {}
  for id, a, b in f[8]:gmatch("(%d+):(%d+)%-(%d+)") do
    for l = tonumber(a), tonumber(b) do choice[l] = tonumber(id) end
  end
  for id, w in f[9]:gmatch("(%d+):([cb])") do via[tonumber(id)] = w == "c" and "craft" or "buy" end
  return { prof = f[1], from = tonumber(f[2]), to = tonumber(f[3]), side = f[4], class = f[5], region = f[6], ah = f[7],
    choice = choice, via = via, at = tonumber(f[10]), nfields = #f, text = text }
end

test("Exportar: el código rehace la misma ruta con el motor de la web", function()
  local plan = PlanRoute("Tailoring", 1, 300)
  local code = ES.RouteExport.Encode("Tailoring", plan, { faction = "Horde", class = "MAGE", region = "eu", ah = "gm15-Horde" })
  expect(code and code:sub(1, 5) == "CJR1.", "sin código")
  expect(not code:find("[^%w%._-]"), "el código lleva caracteres raros: %s", code)
  local r = DecodeExport(code)
  expect_eq(r.prof, "Tailoring", "profesión")
  expect_eq(r.from, 1, "desde")
  expect_eq(r.to, 300, "hasta")
  expect_eq(r.side .. r.class .. r.region .. r.ah, "HMAGEeugm15-Horde", "personaje")
  expect_eq(r.nfields, 9, "sin hora, el código no la lleva (como los de antes)")
  for s = 1, 299 do expect_eq(r.choice[s], plan.choice[s], "receta del nivel " .. s) end
  -- La web la rehace con la receta de cada nivel fija: los mismos pasos
  local engine = Engine.New(Read)
  engine.SetContext(ContextFromGame())
  local again = engine.Plan("Tailoring", 1, 300, { forced = r.choice, via = r.via })
  local a, b = engine.Summary(plan), engine.Summary(again)
  expect_eq(#b.steps, #a.steps, "pasos")
  for i, st in ipairs(a.steps) do
    expect_eq(b.steps[i].id, st.id, "receta del paso " .. i)
    expect_eq(b.steps[i].to, st.to, "fin del paso " .. i)
  end
  note("%d caracteres: %s", #code, r.text:sub(1, 120))
end)

-- El código de la ruta de ejemplo: la prueba del servidor (test/engine.test.ts) lo lee y
-- comprueba que rehace la instantánea «Tailoring 1-300»
test("Exportar: código de la ruta de ejemplo para la web", function()
  local engine = Engine.New(Read)
  engine.SetContext(Engine.SampleContext(engine))
  local plan = engine.Plan("Tailoring", 1, 300)
  snapshot("código Tailoring 1-300", ES.RouteExport.Encode("Tailoring", plan,
    { faction = "Alliance", class = "", region = "", ah = "" }))
end)

test("Exportar: el código lleva la hora de exportación", function()
  local plan = PlanRoute("Tailoring", 1, 300)
  local code = ES.RouteExport.Encode("Tailoring", plan,
    { faction = "Alliance", class = "", region = "eu", ah = "", at = 1796745600.7 })
  local r = DecodeExport(code)
  expect_eq(r.nfields, 10, "campos")
  expect_eq(r.at, 1796745600, "hora (en segundos enteros)")
  expect_eq(ES.RouteExport.Who().at, time(), "la hora de tu personaje es la de ahora")
end)

test("Exportar a la web: el botón solo sale con una ruta calculada en la página", function()
  local f = OpenMain()
  OpenPage("home")
  local b = expect(f.exportButton, "sin botón Exportar")
  expect(not b:IsShown(), "el botón sale en Inicio, sin ruta")
  OpenPage("Tailoring")
  expect(b:IsShown(), "el botón no sale con la ruta de Sastrería calculada")
  OpenPage("home")
  expect(not b:IsShown(), "el botón sigue al volver a Inicio")
  -- Una página de profesión sin ruta (sin pasos) tampoco lo enseña
  OpenPage("Tailoring")
  local page = f.pages.Tailoring
  local plan = page.plan
  page.plan = nil
  ES:RenderPlan(page)
  expect(not b:IsShown(), "el botón sale sin ruta en la página")
  page.plan = plan
  ES:RenderPlan(page)
  expect(b:IsShown(), "el botón no vuelve con la ruta")
end)

test("Exportar a la web: la ventana da el enlace directo a la ruta; el botón se puede ocultar", function()
  OpenPage("Tailoring")
  local f = ES:GetMainFrame()
  local b = expect(f.exportButton, "sin botón Exportar")
  expect(b:IsVisible(), "el botón no se ve")
  b:GetScript("OnClick")(b)
  local d = expect(_G.CraftersJournalExportDialog, "sin ventana")
  expect(d:IsShown(), "la ventana no se abre")
  expect_eq(ES.RouteExport.URL, "https://crafterjournalforever.com/route", "la dirección es la de la web publicada")
  local link = d.link:GetText()
  local prefix = ES.RouteExport.URL .. "/CJR1."
  expect(link:sub(1, #prefix) == prefix, "el enlace no lleva a la ruta: %s", tostring(link))
  expect(not link:find("[^%w%.%-_:/]"), "el enlace lleva caracteres raros: %s", link)
  local r = DecodeExport(link:sub(#ES.RouteExport.URL + 2))
  expect_eq(r.prof, "Tailoring", "profesión")
  expect_eq(r.at, time(), "hora de exportación")
  expect(d.hint:GetText():find("7", 1, true), "no dice cuánto dura: %s", tostring(d.hint:GetText()))
  note("enlace de %d caracteres", #link)
  -- Ocultar desde la ventana
  d.hide:SetChecked(true)
  d.hide:GetScript("OnClick")(d.hide)
  expect(not b:IsShown(), "sigue el botón")
  expect(ES.db.noExportButton == true, "no se guarda")
  ES:SetExportButtonHidden(false)
  expect(b:IsShown(), "no vuelve")
  -- Si la página deja de tener ruta, la ventana se cierra
  OpenPage("home")
  expect(not d:IsShown(), "la ventana sigue abierta sin ruta")
  d:Hide()
end)

test("Exportar a la web: sin ruta abierta lo dice y no da enlace", function()
  OpenPage("home")
  ES:ShowExportDialog()
  local d = _G.CraftersJournalExportDialog
  expect(not d.link:IsShown(), "enseña un enlace sin ruta")
  expect(d.text:GetText():find(ES.L["Calcula la ruta de una profesión para exportarla."], 1, true), "sin aviso")
  d:Hide()
end)
