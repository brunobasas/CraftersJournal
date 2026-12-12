-- Opciones: la ventana, y cada opción cambia lo que guarda y se aplica sin errores

-- (las pruebas cargan DevTools.lua: Farmeo, en desarrollo, está encendido y sale con las
-- demás pestañas y opciones. Farmeo apagado: al final de la categoría farm)

local PAGES = { "home", "shopping", "money", "inventory", "invest", "favor", "calc", "patterns", "Leatherworking" }

test("la ventana de opciones se abre en cada categoría", function()
  for _, cat in ipairs(ES.OPTION_CATEGORIES) do
    ES:OpenOptions(cat.key)
    RunTimers()
  end
  local w = ES:OptionsWindow()
  expect(w and w:IsShown(), "la ventana no se ve")
end, { state = "full" })

test("cada opción de casilla: cambia lo guardado y se aplica", function()
  BAGS[2589], BAGS[2318] = 40, 12
  OpenPage("inventory")
  local n = 0
  for _, opt in ipairs(ES.OPTIONS) do
    if opt.kind ~= "slider" and opt.kind ~= "segmented" and opt.kind ~= "hide" then -- (las de ocultar: invest)
      for _, on in ipairs({ false, true }) do
        if opt.set then opt.set(on) else ES:SetOption(opt.key, on) end
        RunTimers()
        if opt.get then
          expect_eq(opt.get(), on, opt.key .. " tras cambiarla")
        else
          expect_eq(ES.db[opt.key], (not on) or nil, opt.key .. " guardada")
        end
      end
      n = n + 1
    end
  end
  note("%d opciones de casilla", n)
  for _, page in ipairs(PAGES) do ES:SelectPage(page) RunTimers() end
end, { state = "full" })

test("cada deslizador: cada escalón se guarda y se aplica", function()
  local n = 0
  for _, opt in ipairs(ES.OPTIONS) do
    if opt.kind == "slider" then
      for _, v in ipairs(opt.steps) do
        ES.db[opt.key] = v
        if opt.apply then opt.apply(v) else ES:ApplyOptions(opt.key) end
        RunTimers()
        no_error(opt.text, v)
      end
      n = n + 1
    end
  end
  expect(n > 0, "no hay deslizadores")
  OpenPage("money")
end, { state = "full" })

test("cada selector de segmentos: cada opción se guarda (la de por defecto, nada)", function()
  local n = 0
  ES:OpenOptions()
  RunTimers()
  for _, cb in ipairs(ES:OptionsWindow().checks) do
    local o = cb.option
    if o.kind == "segmented" then
      for _, c in ipairs(o.choices) do
        for _, b in ipairs(cb.select.buttons) do if b.value == c.value then b:GetScript("OnClick")(b) end end
        RunTimers()
        expect_eq(ES.db[o.key], c.value ~= o.default and c.value or nil, o.key .. " = " .. tostring(c.value))
        expect_eq(cb.select.value, c.value, o.key .. ": marcada")
      end
      n = n + 1
    end
  end
  expect(n > 0, "no hay selectores de segmentos")
end, { state = "full" })

-- Bug: la Duración de las subastas (cuatro botones de 110) se salía de la ventana y el
-- botón de 24 h quedaba cortado
test("cada selector de segmentos cabe en el ancho de la ventana", function()
  local n = 0
  ES:OpenOptions()
  RunTimers()
  for _, cb in ipairs(ES:OptionsWindow().checks) do
    if cb.option.kind == "segmented" then
      expect(cb.select.width <= cb.textW, "%s: los botones miden %d y caben %d",
        cb.option.key, cb.select.width, cb.textW)
      n = n + 1
    end
  end
  expect(n > 0, "no hay selectores de segmentos")
end)

test("Inversiones: sin opción de cartera por personaje (es de la cuenta)", function()
  expect_eq(ES:OptionCategory("investPerChar"), nil, "sigue la opción")
  expect_eq(ES:OptionCategory("investPriceMode"), "invest", "el precio al apuntar, en Inversiones")
end)

test("botón del minimapa: esconder y volver a enseñar", function()
  SlashCmdList.CRAFTERSJOURNAL("minimap")
  expect(ES.db.minimap.hide, "/cj minimap no lo esconde")
  SlashCmdList.CRAFTERSJOURNAL("minimap")
  expect(not ES.db.minimap.hide, "/cj minimap no lo enseña")
end)

---------------------------------------------------------------------------
-- Pestañas: orden, ocultas e inicio (ES.Tabs, UI.lua; categoría Pestañas)
---------------------------------------------------------------------------
local DEFAULT_TABS = { "home", "shopping", "money", "farm", "inventory", "invest", "favor", "calc", "patterns" }

local function Joined(list) return table.concat(list, ",") end
-- Un orden completo (como el que se guarda): estas primero y luego las demás
local function OrderWith(...)
  local out, seen = {}, {}
  for _, k in ipairs({ ... }) do out[#out + 1] = k seen[k] = true end
  for _, k in ipairs(DEFAULT_TABS) do if not seen[k] then out[#out + 1] = k end end
  return out
end
-- Las pestañas que se ven en la ventana principal, de arriba abajo
local function ShownTabs()
  local out = {}
  for _, tab in ipairs(ES:GetMainFrame().visibleTabs or {}) do
    expect(tab:IsShown(), "la pestaña %s está en la lista de visibles pero escondida", tab.key)
    out[#out + 1] = tab.key
  end
  for _, tab in ipairs(ES:GetMainFrame().tabs) do
    local listed = false
    for _, k in ipairs(out) do if k == tab.key then listed = true end end
    if not listed then expect(not tab:IsShown(), "la pestaña oculta %s se ve", tab.key) end
  end
  return out
end
-- La pestaña que sale marcada (de las que se ven)
local function CheckedTab()
  for _, tab in ipairs(ES:GetMainFrame().tabs) do
    if tab:IsShown() and tab.selected[1]:IsShown() then return tab.key end
  end
end

test("pestañas: sin nada guardado, el orden de siempre y todas visibles", function()
  expect_eq(Joined(ES.Tabs.Order()), Joined(DEFAULT_TABS), "orden")
  expect_eq(Joined(ES.Tabs.Visible()), Joined(DEFAULT_TABS), "visibles")
  expect_eq(ES.Tabs.StartKey(), "home", "inicio")
  OpenMain()
  expect_eq(Joined(ShownTabs()), Joined(DEFAULT_TABS), "pestañas en la ventana")
  expect_eq(ES.db.lastPage, "home", "página al abrir")
end)

test("pestañas: orden guardado, claves que ya no existen y pestañas nuevas", function()
  ES.db.tabOrder = { "shopping", "auctions", "home", "shopping", 7, "patterns", "calc" }
  -- (faltan money, farm, inventory, invest y favor: como si fueran nuevas en esta versión)
  -- (money va tras shopping, que la precede en el de siempre, y así cada una)
  expect_eq(Joined(ES.Tabs.Order()), "shopping,money,farm,inventory,invest,favor,home,patterns,calc",
    "las que faltan, tras la que las precede en el orden de siempre")
  -- Falta la primera del de siempre: no la precede ninguna y va arriba
  ES.db.tabOrder = { "calc", "shopping", "money", "inventory", "invest", "favor", "patterns" }
  -- (y un orden guardado antes de que existiera Farmeo la enseña tras Ganar dinero)
  expect_eq(Joined(ES.Tabs.Order()), "home,calc,shopping,money,farm,inventory,invest,favor,patterns",
    "nueva sin ninguna antes; Farmeo, tras Ganar dinero")
  expect(not ES.Tabs.IsHidden("farm"), "Farmeo sale visible")
  ES.db.tabOrder = OrderWith("calc", "home")
  expect_eq(ES.Tabs.Order()[1], "calc", "la primera guardada sigue arriba")
  ES.db.tabOrder = "roto"
  expect_eq(Joined(ES.Tabs.Order()), Joined(DEFAULT_TABS), "orden guardado roto")
end)

test("pestañas: ocultas, la de inicio y nunca ninguna", function()
  ES.db.hiddenTabs = { home = true }
  expect_eq(ES.Tabs.StartKey(), "shopping", "inicio con Subir profesiones oculta")
  expect(ES.Tabs.IsHidden("home"), "Subir profesiones no sale oculta")
  ES.db.tabOrder = OrderWith("calc", "shopping")
  ES.db.hiddenTabs = { calc = true }
  expect_eq(ES.Tabs.StartKey(), "shopping", "la de arriba oculta: la siguiente visible")
  -- Lo guardado las oculta todas (a mano o roto): se ve la primera
  ES.db.hiddenTabs = {}
  for _, k in ipairs(DEFAULT_TABS) do ES.db.hiddenTabs[k] = true end
  expect_eq(Joined(ES.Tabs.Visible()), "calc", "todas ocultas")
  expect(not ES.Tabs.IsHidden("calc"), "la que se ve no puede contar como oculta")
end)

test("pestañas: mover, ocultar, no ocultar la última y restaurar", function()
  local T = ES.Tabs
  expect(not T.Move(1, 1), "mismo puesto")
  expect(not T.Move(1, 0), "subir la primera")
  expect(not T.Move(9, 10), "bajar la última")
  expect_eq(ES.db.tabOrder, nil, "sin cambio no se guarda nada")
  expect(T.Move(2, 3), "bajar Lista de compra")
  expect_eq(Joined(T.Order()), "home,money,shopping,farm,inventory,invest,favor,calc,patterns", "tras bajarla")
  expect(T.Move(3, 2), "volver a subirla")
  expect_eq(ES.db.tabOrder, nil, "de vuelta al orden de siempre no se guarda nada")
  expect(T.Move(9, 1), "Colección arriba")
  expect_eq(T.StartKey(), "patterns", "la de arriba es la de inicio")
  -- Ocultar todas menos una
  for i, k in ipairs(DEFAULT_TABS) do
    if k ~= "inventory" then expect(T.SetHidden(k, true), "no se oculta %s", k) end
  end
  local ok, why = T.SetHidden("inventory", true)
  expect(not ok and why == "last", "deja ocultar la última")
  expect_eq(Joined(T.Visible()), "inventory", "solo queda Inventario")
  expect(T.SetHidden("calc", false), "volver a mostrar")
  expect_eq(Joined(T.Visible()), "inventory,calc", "visibles tras mostrar la Calculadora")
  T.Reset()
  expect_eq(ES.db.tabOrder, nil, "orden tras restaurar")
  expect_eq(ES.db.hiddenTabs, nil, "ocultas tras restaurar")
  expect_eq(Joined(T.Visible()), Joined(DEFAULT_TABS), "visibles tras restaurar")
  expect(not T.SetHidden("auctions", true), "oculta una pestaña que no existe")
end)

test("pestañas: dónde cae una fila al soltarla", function()
  local T = ES.Tabs
  local mids = { 300, 260, 220, 180 } -- (de arriba abajo: la pantalla cuenta hacia arriba)
  expect_eq(T.DropIndex(330, mids), 1, "encima de todo")
  expect_eq(T.DropIndex(280, mids), 2, "entre la 1 y la 2")
  expect_eq(T.DropIndex(221, mids), 3, "justo encima del centro de la 3")
  expect_eq(T.DropIndex(100, mids), 5, "debajo de todo")
  expect_eq(T.GapToIndex(1, 3), 2, "la 1 soltada entre la 2 y la 3")
  expect_eq(T.GapToIndex(4, 1), 1, "la 4 soltada arriba del todo")
  expect_eq(T.GapToIndex(2, 5), 4, "la 2 soltada debajo de todo")
  expect_eq(T.GapToIndex(2, 2), 2, "soltada en su propio sitio")
  expect_eq(T.GapToIndex(2, 3), 2, "soltada justo debajo de sí misma")
end)

test("pestañas: con la ventana abierta, ocultar y reordenar se ve al momento", function()
  OpenMain()
  ES.Tabs.SetHidden("favor", true)
  expect_eq(Joined(ShownTabs()), "home,shopping,money,farm,inventory,invest,calc,patterns", "tras ocultar Merchant's Favor")
  ES.Tabs.Move(5, 1)
  expect_eq(Joined(ShownTabs()), "inventory,home,shopping,money,farm,invest,calc,patterns", "tras subir Inventario")
  ES.Tabs.Reset()
  expect_eq(Joined(ShownTabs()), Joined(DEFAULT_TABS), "tras restaurar")
end)

test("pestañas: con la primera del orden de siempre oculta no hay errores al abrir", function()
  ES.db.hiddenTabs = { home = true }
  OpenMain()
  expect_eq(ShownTabs()[1], "shopping", "pestaña de arriba")
  no_error(ES.KeepTabsOnScreen, ES)
  expect_eq(ES.db.lastPage, "shopping", "página al abrir")
end)

test("pestañas: el addon se abre en la de arriba; quien pide una página manda", function()
  ES.db.tabOrder = OrderWith("money", "home")
  OpenMain()
  expect_eq(ES.db.lastPage, "money", "primera apertura de la sesión")
  expect_eq(CheckedTab(), "money", "pestaña marcada")
  ES:HideMainFrame()
  ES.sessionPage = nil
  ES.db.tabOrder = OrderWith("calc", "shopping")
  ES.db.hiddenTabs = { calc = true }
  OpenMain()
  expect_eq(ES.db.lastPage, "shopping", "con la de arriba oculta")
  -- Una página guardada que ya no existe lleva a la de inicio
  ES:SelectPage("auctions")
  expect_eq(ES.db.lastPage, "shopping", "página que no existe")
  -- Quien pide una página la abre
  ES:HideMainFrame()
  ES.sessionPage = nil
  ES:ShowMainFrame("Leatherworking")
  RunTimers()
  expect_eq(ES.db.lastPage, "Leatherworking", "profesión pedida (asistente de ruta)")
end)

test("pestañas: una oculta pierde solo su icono", function()
  ES.Tabs.SetHidden("shopping", true)
  ES:OpenShoppingAtAuction(AuctionFrame)
  RunTimers()
  expect_eq(ES.db.lastPage, "shopping", "el botón de la AH abre la Lista de compra")
  expect_eq(CheckedTab(), nil, "ninguna pestaña marcada")
  no_error(ES.FlashTab, ES, "shopping", true)
  RunTimers()
  -- Ocultar la pestaña de la página que se está viendo
  OpenPage("favor")
  ES.Tabs.SetHidden("favor", true)
  RunTimers()
  expect_eq(ES.db.lastPage, "favor", "la página sigue")
  expect(ES:GetMainFrame().pages.favor:IsShown(), "la página de Merchant's Favor se escondió")
  expect_eq(CheckedTab(), nil, "ninguna pestaña marcada tras ocultarla")
end, { state = "full" })

-- La categoría Pestañas de las opciones -------------------------------------------
local function TabsPage()
  ES:OpenOptions("tabs")
  RunTimers()
  return ES:OptionsWindow().pages.tabs
end
-- Claves de las filas que se ven, de arriba abajo
local function RowKeys(page)
  local out = {}
  for _, row in ipairs(page.rows) do if row:IsShown() then out[#out + 1] = row.key end end
  return out
end
local function Row(page, key)
  for _, row in ipairs(page.rows) do if row:IsShown() and row.key == key then return row end end
  error("no hay fila de " .. key)
end
local function Click(b) b:GetScript("OnClick")(b) RunTimers() end

test("Pestañas en opciones: una fila por pestaña, en su orden, solo con icono y nombre", function()
  OpenMain()
  local page = TabsPage()
  expect_eq(Joined(RowKeys(page)), Joined(DEFAULT_TABS), "filas")
  local row = Row(page, "shopping")
  expect_eq(row.name:GetText(), ES.L["Lista de compra"], "nombre de la fila")
  expect(row.desc == nil and row.start == nil, "la fila tiene descripción o «Inicio»")
  expect(page.header:IsShown(), "el botón Ocultar no se ve")
  expect(page.header.reset == nil, "sigue el botón Restaurar")
  ES.Tabs.Move(8, 1)
  ES.Tabs.SetHidden("calc", true)
  page = TabsPage()
  expect_eq(Joined(RowKeys(page)), "calc,home,shopping,money,farm,inventory,invest,favor,patterns", "filas tras cambiar el orden")
  expect(Row(page, "calc").hiddenText:IsShown(), "la oculta no dice OCULTA")
  -- El botón solo con esta categoría
  ES:OpenOptions("general")
  RunTimers()
  expect(not page.header:IsShown(), "el botón de Pestañas sale en General")
end)

test("Pestañas en opciones: las flechas suben y bajan una fila", function()
  OpenMain()
  local page = TabsPage()
  Click(Row(page, "shopping").down)
  expect_eq(Joined(RowKeys(page)), "home,money,shopping,farm,inventory,invest,favor,calc,patterns", "filas tras bajar Lista de compra")
  expect_eq(Joined(ShownTabs()), "home,money,shopping,farm,inventory,invest,favor,calc,patterns", "pestañas tras bajarla")
  Click(Row(page, "home").up)
  expect_eq(Joined(RowKeys(page)), "home,money,shopping,farm,inventory,invest,favor,calc,patterns", "subir la primera no hace nada")
  Click(Row(page, "patterns").down)
  expect_eq(Row(page, "patterns").index, 9, "bajar la última no hace nada")
end)

test("Pestañas en opciones: modo ocultar, Hecho y avisos", function()
  OpenMain()
  local page = TabsPage()
  -- Fuera del modo de ocultar, el clic no oculta
  Click(Row(page, "calc"))
  expect(not ES.Tabs.IsHidden("calc"), "un clic fuera del modo de ocultar la oculta")
  Click(page.header.hide)
  expect(page.hideMode, "Ocultar no pone el modo de ocultar")
  expect(page.header.hide:GetText():find(ES.L["Hecho"], 1, true), "el botón no pasa a Hecho")
  Click(Row(page, "calc"))
  expect(ES.Tabs.IsHidden("calc"), "el clic no oculta la Calculadora")
  expect(Row(page, "calc").hiddenText:IsShown(), "la fila no dice OCULTA")
  Click(Row(page, "calc"))
  expect(not ES.Tabs.IsHidden("calc"), "el segundo clic no la vuelve a mostrar")
  -- En el modo de ocultar, las flechas no mueven
  Click(Row(page, "shopping").down)
  expect_eq(ES.db.tabOrder, nil, "las flechas mueven en el modo de ocultar")
  -- Aviso al ocultar la Lista de compra
  Click(Row(page, "shopping"))
  expect(ES.Tabs.IsHidden("shopping"), "no se oculta la Lista de compra")
  expect(page.status:GetText():find("^Lista de compra oculta:"), "sin aviso al ocultar la Lista de compra")
  -- Todas menos una; la última no se oculta y lo dice
  for _, k in ipairs(DEFAULT_TABS) do
    if k ~= "shopping" and k ~= "favor" then Click(Row(page, k)) end
  end
  expect_eq(Joined(ES.Tabs.Visible()), "favor", "solo queda Merchant's Favor")
  Click(Row(page, "favor"))
  expect_eq(Joined(ES.Tabs.Visible()), "favor", "se ocultó la última")
  expect_eq(page.status:GetText(), ES.L["Tiene que quedar al menos una pestaña visible."], "aviso de la última")
  -- Hecho: vuelta al modo normal, las ocultas siguen
  Click(page.header.hide)
  expect(not page.hideMode, "Hecho no vuelve al modo normal")
  expect_eq(page.header.hide:GetText(), ES.L["Ocultar"], "el botón no vuelve a Ocultar")
  expect(Row(page, "calc").hiddenText:IsShown(), "tras Hecho las ocultas no dicen OCULTA")
  expect_eq(Joined(ShownTabs()), "favor", "pestañas tras Hecho")
  -- Al cambiar de categoría se va el aviso y el modo de ocultar
  Click(page.header.hide)
  Click(Row(page, "calc"))
  Click(Row(page, "calc"))
  page:Notice("algo")
  ES:OpenOptions("general")
  RunTimers()
  expect(not page.hideMode, "el modo de ocultar sigue tras cambiar de categoría")
  expect_eq(page.status:GetText(), "", "el aviso sigue tras cambiar de categoría")
end)

-- Arrastrar con un ratón falso: la lista mide 424 de ancho y su borde de arriba está a
-- 400 (en sus coordenadas); `scale` es la escala de la ventana de opciones
local function FakeGeometry(page, scale)
  page.GetTop = function() return 400 end
  page.GetLeft = function() return 0 end
  page.GetRight = function() return 424 end
  page.GetEffectiveScale = function() return scale end
end
local function Mouse(x, y, scale)
  GetCursorPosition = function() return x * scale, y * scale end
end
local function Drag(page, key, x, y, scale)
  local row = Row(page, key)
  Mouse(200, 400 - (row.index - 1) * 37 - 17, scale) -- (sobre su propia fila)
  row:GetScript("OnDragStart")(row)
  expect(page.ghost:IsShown(), "al arrastrar no sale la fila fantasma")
  Mouse(x, y, scale)
  page:UpdateDrag()
  return row
end
local function Drop(page, row)
  row:GetScript("OnDragStop")(row)
  RunTimers()
  expect(not page.ghost:IsShown(), "la fila fantasma se queda al soltar")
  expect(not page.dropLine:IsShown(), "la línea dorada se queda al soltar")
end

test("Pestañas en opciones: arrastrar una fila la cambia de sitio; fuera, nada", function()
  for _, scale in ipairs({ 1, 1.5, 0.7 }) do
    ES.Tabs.Reset()
    OpenMain()
    local page = TabsPage()
    FakeGeometry(page, scale)
    -- Inventario (5.ª) por encima de Subir profesiones
    local row = Drag(page, "inventory", 200, 395, scale)
    expect(page.dropLine:IsShown(), "escala %s: no sale la línea de dónde caerá", scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,home,shopping,money,farm,invest,favor,calc,patterns", "escala " .. scale .. ": filas")
    expect_eq(Joined(ShownTabs()), "inventory,home,shopping,money,farm,invest,favor,calc,patterns", "escala " .. scale .. ": pestañas")
    -- Subir profesiones (ahora 2.ª) entre Merchant's Favor (7.ª) y la Calculadora (8.ª)
    row = Drag(page, "home", 200, 400 - 7 * 37 + 1, scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,shopping,money,farm,invest,favor,home,calc,patterns", "escala " .. scale .. ": entre dos")
    -- Soltarla fuera de la lista (debajo, y a la derecha)
    row = Drag(page, "calc", 200, 20, scale)
    expect(not page.dropLine:IsShown(), "fuera de la lista sale la línea")
    Drop(page, row)
    row = Drag(page, "calc", 600, 395, scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,shopping,money,farm,invest,favor,home,calc,patterns", "escala " .. scale .. ": soltada fuera")
  end
end)

test("Pestañas en opciones: no se arrastra en el modo de ocultar; cerrar a mitad no deja nada", function()
  OpenMain()
  local page = TabsPage()
  FakeGeometry(page, 1)
  Click(page.header.hide)
  local row = Row(page, "money")
  row:GetScript("OnDragStart")(row)
  expect(not page.ghost:IsShown() and not page.dragRow, "se arrastra en el modo de ocultar")
  Click(page.header.hide)
  -- Cerrar la ventana a mitad del arrastre
  row = Drag(page, "money", 200, 395, 1)
  ES:OptionsWindow():Hide()
  expect(not page.ghost:IsShown() and not page.dragRow, "al cerrar sigue el arrastre")
  expect_eq(ES.db.tabOrder, nil, "cerrar a mitad cambia el orden")
  row:GetScript("OnDragStop")(row) -- (el juego aún avisa de que se soltó: no pasa nada)
  expect_eq(ES.db.tabOrder, nil, "soltar tras cerrar cambia el orden")
  -- Cambiar de categoría a mitad
  page = TabsPage()
  row = Drag(page, "money", 200, 395, 1)
  ES:OpenOptions("general")
  RunTimers()
  expect(not page.ghost:IsShown() and not page.dragRow, "al cambiar de categoría sigue el arrastre")
  expect_eq(ES.db.tabOrder, nil, "cambiar de categoría a mitad cambia el orden")
end)

test("Pestañas en opciones: en el idioma elegido", function()
  OpenMain()
  TabsPage()
  ES:SetLanguage("en")
  RunTimers()
  local page = TabsPage()
  expect_eq(Row(page, "shopping").name:GetText(), ES.Locales.en["Lista de compra"], "nombre en inglés")
  expect_eq(page.header.hide:GetText(), ES.Locales.en["Ocultar"], "Ocultar en inglés")
  expect_eq(ES:OptionsWindow().heading:GetText(), ES.Locales.en["Pestañas"], "título en inglés")
end)

-- La casilla de una opción en la ventana de opciones
local function CheckOf(key)
  local w = ES:OptionsWindow()
  for _, cb in ipairs(w.checks) do if cb.option.key == key then return cb end end
end

test("Esconder el botón Escanear: solo en el modo Auctionator, y dice dónde activar el escaneo completo de Auctionator", function()
  ES:OpenOptions("auction")
  RunTimers()
  local cb = expect(CheckOf("noScanButtons"), "no está la opción")
  expect_eq(cb.label:GetText(), ES.L["Esconder el botón Escanear"], "nombre de la opción")
  expect(not cb:GetChecked(), "sin tocarla, sale marcada (escondido)")
  expect(cb._enabled == false, "sin Auctionator (modo Crafter's Journal) se puede tocar")
  InstallAuctionator()
  AUCTIONATOR_L_CONFIG_ALTERNATE_SCAN = nil -- (sin su texto traducido: el nombre en inglés)
  ES:OpenOptions("auction")
  RunTimers()
  expect(cb._enabled ~= false, "en modo Auctionator, en gris")
  local desc = cb.desc:GetText()
  expect(desc:find("Auctionator > Advanced > «Use alternate slower scan mode by default»", 1, true),
    "no dice dónde activar el escaneo completo de Auctionator: %s", desc)
  -- Marcarla la esconde (y lo guarda); desmarcarla la vuelve a enseñar
  cb:SetChecked(true)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.noScanButtons, true, "marcada no se guarda escondido")
  cb:SetChecked(false)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.noScanButtons, nil, "desmarcada sigue escondido")
  ES:SetOption("noAuctionator", false)
  ES:OpenOptions("auction")
  RunTimers()
  expect(cb._enabled == false, "con Auctionator y modo Crafter's Journal se puede tocar")
end)

-- Modo seguro para mando (Casa de Subastas): desmarcado por defecto; marcarlo lo guarda
-- y la AH pasa a solo escribir el nombre (ES:GamepadSafe, ver la categoría auction)
test("Modo seguro para mando: en la Casa de Subastas, desmarcado por defecto", function()
  ES:OpenOptions("auction")
  RunTimers()
  local cb = expect(CheckOf("gamepadSafe"), "no está la opción")
  expect_eq(cb.label:GetText(), ES.L["Modo seguro para mando"], "nombre de la opción")
  expect(not cb:GetChecked(), "sin tocarla sale marcada")
  expect_eq(ES:GamepadSafe(), false, "sin tocarla, modo seguro puesto")
  cb:SetChecked(true)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.gamepadSafe, true, "marcada no se guarda")
  expect_eq(ES:GamepadSafe(), true, "marcada, sin modo seguro")
  cb:SetChecked(false)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.gamepadSafe, nil, "desmarcada sigue guardada")
end)

-- (open-ah-without-scan) Bruno, 2026-12-10: elegir si el botón de la AH escanea siempre,
-- si hace falta (por defecto) o nunca (escanear solo a mano)
test("Escanear al abrir el addon desde la AH: selector en la Casa de Subastas, «Si hace falta» por defecto", function()
  ES:OpenOptions("auction")
  RunTimers()
  local row
  for _, cb in ipairs(ES:OptionsWindow().checks) do if cb.option.key == "ahButtonScan" then row = cb end end
  row = expect(row, "la opción no está en la ventana")
  expect_eq(row.label:GetText(), ES.L["Escanear al abrir el addon desde la AH"], "nombre")
  expect_eq(row.select.value, "stale", "por defecto")
  for _, b in ipairs(row.select.buttons) do
    if b.value == "never" then b:GetScript("OnClick")(b) end
  end
  expect_eq(ES.db.ahButtonScan, "never", "no se guarda Nunca")
  expect_eq(ES:AHButtonScanMode(), "never", "el modo no cambia")
end)

-- (choose-scan-stale-minutes) Bruno, 2026-12-11: a partir de cuántos minutos los precios
-- están viejos (el botón de la AH escanea en «Si hace falta»); 60 por defecto
test("Precios viejos a partir de: deslizador en la Casa de Subastas, 60 min por defecto, en gris con «Siempre»", function()
  ES:OpenOptions("auction")
  RunTimers()
  local row
  for _, cb in ipairs(ES:OptionsWindow().checks) do if cb.option.key == "scanStaleMinutes" then row = cb end end
  row = expect(row, "la opción no está en la ventana")
  expect(row.isSlider, "no es un deslizador")
  expect_eq(row.label:GetText(), ES.L["Precios viejos a partir de"], "nombre")
  expect_eq(row.value:GetText(), string.format(ES.L["%d h"], 1), "valor por defecto")
  -- 90 min (5.º escalón): se guarda; 60 de nuevo: no se guarda nada
  local steps = ES.CommunityPrices.STALE_STEPS
  local i90
  for i, v in ipairs(steps) do if v == 90 then i90 = i end end
  row.Set(i90)
  expect_eq(ES.db.scanStaleMinutes, 90, "no se guarda 90")
  expect_eq(ES.CommunityPrices.StaleSeconds(), 90 * 60, "el corte no cambia")
  expect_eq(row.value:GetText(), string.format(ES.L["%d h %d min"], 1, 30), "texto de 90 min")
  for i, v in ipairs(steps) do if v == 60 then row.Set(i) end end
  expect_eq(ES.db.scanStaleMinutes, nil, "60 se guarda")
  -- Con «Siempre» no cuenta: en gris
  ES.db.ahButtonScan = "always"
  no_error(row.Refresh)
  expect(not row.option.enabled(), "con Siempre no sale en gris")
  ES.db.ahButtonScan = nil
end)

-- Modo de escaneo (General): sus dos casillas, Auctionator y Crafter's Journal
local function ScanMode()
  ES:OpenOptions("general")
  RunTimers()
  local row = expect(CheckOf("noAuctionator"), "no está el «Modo de escaneo»")
  expect_eq(row.option.cat, "general", "categoría")
  expect_eq(row.label:GetText(), ES.L["Modo de escaneo"], "título")
  expect(row:IsShown() and row:IsVisible(), "no se ve en General")
  local atr, cj = row.choices[1], row.choices[2]
  expect_eq(atr.label:GetText(), "Auctionator", "primera casilla")
  expect_eq(cj.label:GetText(), "Crafter's Journal", "segunda casilla")
  expect_eq(#row.choices, 2, "casillas")
  return atr, cj
end

test("Modo de escaneo: sin Auctionator, marcada Crafter's Journal y Auctionator en gris", function()
  local atr, cj = ScanMode()
  expect(cj:GetChecked() and not atr:GetChecked(), "no está marcada solo Crafter's Journal")
  expect(atr._enabled == false, "sin Auctionator, su casilla se puede pulsar")
  expect(cj._enabled ~= false, "Crafter's Journal en gris")
  expect_eq(atr.desc:GetText(), ES.L["No está instalado: Crafter's Journal escanea solo."], "Auctionator no dice que no está")
  -- (aunque llegue el clic, no cambia nada)
  atr:SetChecked(true)
  atr:GetScript("OnClick")(atr)
  expect(not atr:GetChecked() and cj:GetChecked(), "el clic en Auctionator gris la marca")
  expect(not ES.Scanner.UsesAuctionator(), "sin Auctionator, se usa Auctionator")
end)

test("Modo de escaneo: con Auctionator, marcada Auctionator; solo una y cambia el modo al momento", function()
  InstallAuctionator()
  local atr, cj = ScanMode()
  expect(atr._enabled ~= false and cj._enabled ~= false, "con Auctionator, alguna en gris")
  expect(atr:GetChecked() and not cj:GetChecked(), "por defecto no está marcada solo Auctionator")
  expect(ES.Scanner.UsesAuctionator(), "por defecto no se usa Auctionator")
  cj:SetChecked(true)
  cj:GetScript("OnClick")(cj)
  expect_eq(ES.db.noAuctionator, true, "Crafter's Journal no se guarda")
  expect(not ES.Scanner.UsesAuctionator(), "con Crafter's Journal se sigue usando Auctionator")
  expect(cj:GetChecked() and not atr:GetChecked(), "marcar Crafter's Journal no desmarca Auctionator")
  -- (pulsar la marcada no la quita: siempre hay una)
  cj:SetChecked(false)
  cj:GetScript("OnClick")(cj)
  expect(cj:GetChecked() and not atr:GetChecked(), "pulsar la marcada la desmarca")
  expect_eq(ES.db.noAuctionator, true, "pulsar la marcada cambia el modo")
  atr:SetChecked(true)
  atr:GetScript("OnClick")(atr)
  expect_eq(ES.db.noAuctionator, nil, "Auctionator otra vez no se guarda")
  expect(ES.Scanner.UsesAuctionator(), "Auctionator otra vez, no se usa Auctionator")
  expect(atr:GetChecked() and not cj:GetChecked(), "marcar Auctionator no desmarca Crafter's Journal")
end)

test("ya no está la opción de leer los escaneos de otros addons (se leen siempre)", function()
  for _, o in ipairs(ES.OPTIONS) do
    expect(o.key ~= "noForeignScans", "sigue la opción «Leer los escaneos de otros addons»")
  end
end)

test("comandos /cj sin errores", function()
  for _, cmd in ipairs({ "", "opciones", "errores", "minimap", "minimap", "ayuda", "algo raro" }) do
    no_error(SlashCmdList.CRAFTERSJOURNAL, cmd)
    RunTimers()
  end
end, { state = "full" })

-- /cj mem (DevTools.lua, solo en la copia de desarrollo): las cachés que cuelgan de
-- variables locales (ES.MemPart) se ven, y no van a parar a "el resto"
test("/cj mem: mide las cachés de variables locales", function()
  UpdateAddOnMemoryUsage = function() end
  GetAddOnMemoryUsage = function() return collectgarbage("count") end
  OpenPage("money")
  local names, parts = {}, {}
  for _, part in ipairs(ES.MemParts) do
    local ok, v = pcall(part.get)
    expect(ok, "%s: %s", part.name, tostring(v))
    names[#names + 1] = part.name
    parts[part.name] = v
  end
  local all = table.concat(names, " | ")
  for _, want in ipairs({ "índice de mercado", "Ganar dinero: ideas y costes por profesión", "dónde conseguir cada receta" }) do
    expect(all:find(want, 1, true), "/cj mem no mide «%s» (hay: %s)", want, all)
  end
  local earn = parts["Ganar dinero: ideas y costes por profesión"]
  expect(earn and (earn[1] or next(earn[2])), "con Ganar dinero abierto, su caché sale vacía")
  for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
  SlashCmdList.CRAFTERSJOURNAL("mem")
  local out = table.concat(PRINTS, "\n")
  expect(out:find("Memoria:", 1, true) and out:find("el resto", 1, true), "/cj mem no informa:\n%s", out)
end, { state = "full" })

-- /cj cpu (DevTools.lua): cronometra lo que corre con la ventana cerrada
test("/cj cpu: cronometra el asistente al cambiar las bolsas", function()
  StartRoute("Tailoring", 1, 75)
  ES:HideMainFrame()
  RunTimers()
  SlashCmdList.CRAFTERSJOURNAL("cpu")
  BAGS[2589] = (BAGS[2589] or 0) + 3
  FireEvent("BAG_UPDATE_DELAYED")
  RunTimers()
  for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
  SlashCmdList.CRAFTERSJOURNAL("cpu")
  local out = table.concat(PRINTS, "\n")
  local n = out:match("(%d+)×%s+máx%s+[%d.]+ ms%s+asistente: releer la ruta")
  expect(n and tonumber(n) >= 1, "/cj cpu no cuenta el asistente:\n%s", out)
  -- /cj cpu reset vuelve a cero
  SlashCmdList.CRAFTERSJOURNAL("cpu reset")
  for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
  SlashCmdList.CRAFTERSJOURNAL("cpu")
  expect(not table.concat(PRINTS, "\n"):find("asistente: releer la ruta", 1, true), "tras reset sigue contando lo de antes")
end, { state = "scan" })

-- /cj sonda (DevTools.lua, temporal: add-farming-tab, tarea 1.1): apunta los hechizos
-- del jugador y el chat de botín solo mientras está encendida
test("/cj sonda: apunta solo encendida", function()
  SlashCmdList.CRAFTERSJOURNAL("sonda borrar")
  SlashCmdList.CRAFTERSJOURNAL("sonda")
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-0-0-0-2575-0000000000", 2575)
  FireEvent("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-3-0-0-0-2575-0000000001", 2575)
  FireEvent("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2770::::::::::|h[Copper Ore]|h|r.")
  FireEvent("LOOT_READY", true)
  SlashCmdList.CRAFTERSJOURNAL("sonda")
  FireEvent("CHAT_MSG_LOOT", "You receive loot: otra cosa.")
  local seen = {}
  for _, ev in ipairs(ES.db.devProbe.events) do seen[#seen + 1] = ev.e end
  expect_eq(table.concat(seen, ","), "PROBE_ON,UNIT_SPELLCAST_SUCCEEDED,CHAT_MSG_LOOT,LOOT_READY", "eventos apuntados")
  expect_eq(ES.db.devProbe.events[2].spell, 2575, "id del hechizo")
  SlashCmdList.CRAFTERSJOURNAL("sonda borrar")
  expect_eq(#ES.db.devProbe.events, 0, "borrar")
end)

-- /cj sonda correo (DevTools.lua, temporal: invest-mail-sales, tarea 1.1): cabecera y
-- factura de cada correo y lo que se lee al cobrar, solo mientras está encendida
test("/cj sonda correo: apunta el buzón y lo cobrado, solo encendida", function()
  GetInboxNumItems = function() return 1, 1 end
  GetInboxHeaderInfo = function(i)
    return nil, nil, "Auction House", "Auction successful: Gromsblood", 1140000, 0, 30, 0, false, false, true, false, false
  end
  GetInboxInvoiceInfo = function(i) return "seller", "Gromsblood", nil, 120000, 120000, 0, 6000, 0, 0, 0, 20, false end
  TakeInboxMoney = function() end
  hooksecurefunc = function(t, name, fn)
    if type(t) == "string" then t, name, fn = _G, t, name end
    local orig = t[name]
    t[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
  end
  SlashCmdList.CRAFTERSJOURNAL("sonda correo borrar")
  SlashCmdList.CRAFTERSJOURNAL("sonda correo")
  FireEvent("MAIL_SHOW")
  FireEvent("MAIL_INBOX_UPDATE") -- (el mismo correo: no se repite)
  TakeInboxMoney(1)
  SlashCmdList.CRAFTERSJOURNAL("sonda correo")
  TakeInboxMoney(1)
  FireEvent("MAIL_INBOX_UPDATE")
  local events = ES.db.devMailProbe.events
  local seen = {}
  for _, ev in ipairs(events) do seen[#seen + 1] = ev.e end
  expect_eq(table.concat(seen, ","), "PROBE_ON,MAIL_SHOW,MAIL_INBOX_UPDATE,TakeInboxMoney", "eventos apuntados")
  expect_eq(#events[2].mails, 1, "correos al abrir el buzón")
  expect_eq(#events[3].mails, 0, "correos repetidos al cambiar el buzón")
  local inv = events[4].after.invoice
  expect_eq(inv.count, 20, "unidades de la factura")
  expect_eq(inv.returns, 12, "valores que devuelve la factura")
  expect_eq(events[4].after.header.subject, "Auction successful: Gromsblood", "asunto")
  expect(table.concat(PRINTS, "\n"):find("Sonda correo: TakeInboxMoney", 1, true), "no lo dice en el chat")
  SlashCmdList.CRAFTERSJOURNAL("sonda correo borrar")
  expect_eq(#ES.db.devMailProbe.events, 0, "borrar")
end)

-- Profesiones: «Parar de fabricar al llegar al tope o al final de la ruta» (ES.db.noCraftStop,
-- ES:CheckCraftStop). Activada por defecto; desactivada, la fabricación en serie sigue
test("parar de fabricar al llegar al tope: se quita en las opciones", function()
  local opt
  for _, o in ipairs(ES.OPTIONS) do if o.key == "noCraftStop" then opt = o end end
  expect(opt and opt.cat == "professions", "falta la opción en la categoría Profesiones")
  local line = ES.Data.Alchemy.skillLine
  local stopped = 0
  C_TradeSkillUI = C_TradeSkillUI or {}
  C_TradeSkillUI.GetRecipeRepeatCount = function() return 5 end
  C_TradeSkillUI.StopRecipeRepeat = function() stopped = stopped + 1 end
  local function ReachCap()
    SKILLS[line] = { 148, 150 }
    ES:CheckCraftStop()
    SKILLS[line] = { 150, 150 }
    ES:CheckCraftStop()
  end
  -- Por defecto: para al llegar al tope
  expect(ES.db.noCraftStop == nil, "debería venir activada")
  ReachCap()
  expect_eq(stopped, 1, "activada: para al llegar al tope")
  -- Desmarcada en la ventana de opciones: no para ni avisa
  ES:OpenOptions("professions")
  RunTimers()
  local cb
  for _, c in ipairs(ES:OptionsWindow().checks) do if c.option.key == "noCraftStop" then cb = c end end
  expect(cb and cb:GetChecked(), "la casilla debería salir marcada")
  cb:SetChecked(false)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.noCraftStop, true, "guardada desactivada")
  for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
  ReachCap()
  expect_eq(stopped, 1, "desactivada: no debería parar")
  expect(not table.concat(PRINTS, "\n"):find("parado", 1, true), "desactivada: no debería avisar")
  -- Otra vez marcada: vuelve a parar
  cb:SetChecked(true)
  cb:GetScript("OnClick")(cb)
  ReachCap()
  expect_eq(stopped, 2, "activada otra vez: para")
end)
