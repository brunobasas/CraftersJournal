-- Opciones: la ventana, y cada opción cambia lo que guarda y se aplica sin errores

-- (las pruebas cargan DevTools.lua: Farmeo, en desarrollo, está encendido y sale con las
-- demás pestañas y opciones. Farmeo apagado: al final de la categoría farm)

local PAGES = { "home", "shopping", "money", "inventory", "invest", "favor", "calc", "patterns", "Leatherworking" }

-- Las pruebas de pestañas, con la app instalada: «Mi oro» solo existe con ella (smart-earn-sales, Bruno 24-12)
local baseTest = test
local function test(name, fn, opts)
  if name:find("^[Pp]estañas") then
    local inner = fn
    fn = function(...)
      local saved = CraftersJournalCommunity
      CraftersJournalCommunity = saved or { v = 1, farms = {} }
      local ok, err = pcall(inner, ...)
      CraftersJournalCommunity = saved
      if not ok then error(err, 0) end
    end
  end
  return baseTest(name, fn, opts)
end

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
local DEFAULT_TABS = { "gold", "home", "shopping", "money", "farm", "inventory", "invest", "favor", "calc", "patterns" }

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
  expect_eq(ES.Tabs.StartKey(), ES.HasApp() and "gold" or "home", "inicio (sin la app, Mi oro no es la portada)")
  OpenMain()
  expect_eq(Joined(ShownTabs()), Joined(DEFAULT_TABS), "pestañas en la ventana")
  expect_eq(ES.db.lastPage, ES.Tabs.StartKey(), "página al abrir")
end)

test("pestañas: orden guardado, claves que ya no existen y pestañas nuevas", function()
  ES.db.tabOrder = { "shopping", "auctions", "home", "shopping", 7, "patterns", "calc" }
  -- (faltan gold, money, farm, inventory, invest y favor: como si fueran nuevas en esta versión)
  -- (money va tras shopping, que la precede en el de siempre, y así cada una)
  expect_eq(Joined(ES.Tabs.Order()), "gold,shopping,money,farm,inventory,invest,favor,home,patterns,calc",
    "las que faltan, tras la que las precede en el orden de siempre; Mi oro, la primera")
  expect_eq(ES.Tabs.StartKey(), "shopping", "se sigue abriendo en la que eligió, con la app")
  ES.db.tabOrder = { "calc", "shopping", "money", "inventory", "invest", "favor", "patterns" }
  -- (y un orden guardado antes de que existiera Farmeo la enseña tras Ganar dinero)
  expect_eq(Joined(ES.Tabs.Order()), "gold,home,calc,shopping,money,farm,inventory,invest,favor,patterns",
    "Mi oro, la primera; Farmeo, tras Ganar dinero")
  expect(not ES.Tabs.IsHidden("farm"), "Farmeo sale visible")
  ES.db.tabOrder = OrderWith("calc", "home")
  expect_eq(ES.Tabs.Order()[1], "calc", "la primera guardada sigue arriba")
  ES.db.tabOrder = "roto"
  expect_eq(Joined(ES.Tabs.Order()), Joined(DEFAULT_TABS), "orden guardado roto")
end)

test("pestañas: ocultas, la de inicio y nunca ninguna", function()
  ES.db.hiddenTabs = { home = true }
  expect_eq(ES.Tabs.StartKey(), ES.HasApp() and "gold" or "shopping", "inicio con Subir profesiones oculta")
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
  expect(not T.Move(10, 11), "bajar la última")
  expect_eq(ES.db.tabOrder, nil, "sin cambio no se guarda nada")
  expect(T.Move(2, 3), "bajar Subir profesiones")
  expect_eq(Joined(T.Order()), "gold,shopping,home,money,farm,inventory,invest,favor,calc,patterns", "tras bajarla")
  expect(T.Move(3, 2), "volver a subirla")
  expect_eq(ES.db.tabOrder, nil, "de vuelta al orden de siempre no se guarda nada")
  expect(T.Move(10, 1), "Colección arriba")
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
  expect_eq(Joined(ShownTabs()), "gold,home,shopping,money,farm,inventory,invest,calc,patterns", "tras ocultar Merchant's Favor")
  ES.Tabs.Move(6, 1)
  expect_eq(Joined(ShownTabs()), "inventory,gold,home,shopping,money,farm,invest,calc,patterns", "tras subir Inventario")
  ES.Tabs.Reset()
  expect_eq(Joined(ShownTabs()), Joined(DEFAULT_TABS), "tras restaurar")
end)

test("pestañas: con la primera del orden de siempre oculta no hay errores al abrir", function()
  ES.db.hiddenTabs = { home = true }
  OpenMain()
  expect_eq(ShownTabs()[1], "gold", "pestaña de arriba")
  no_error(ES.KeepTabsOnScreen, ES)
  expect_eq(ES.db.lastPage, ES.Tabs.StartKey(), "página al abrir")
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

-- (30-12) Con la app se abre en Mi oro: quien la ocultaba la seguía viendo hasta el /reload
test("pestañas: al ocultar la última vista, la ventana ya no se abre en ella, con y sin la app", function()
  local prices, community = CraftersJournalPrices, CraftersJournalCommunity
  for _, app in ipairs({ true, false }) do
    CraftersJournalPrices, CraftersJournalCommunity = nil, app and { v = 1, farms = {} } or nil
    ES.Tabs.Reset()
    ES:HideMainFrame()
    ES.sessionPage = nil
    OpenMain()
    expect_eq(ES.db.lastPage, app and "gold" or "home", "donde se abre")
    ES:SelectPage("gold")
    ES.Tabs.SetHidden("gold", true)
    expect_eq(ES.db.lastPage, "gold", "lo que estás viendo no se te quita")
    ES:HideMainFrame()
    OpenMain()
    expect_eq(ES.db.lastPage, "home", "oculta con la ventana abierta: a la siguiente, la de inicio")
    expect_eq(CheckedTab(), "home", "y su icono marcado")
    ES.Tabs.SetHidden("gold", false)
    -- Con la ventana cerrada, en la siguiente apertura
    ES:SelectPage("gold")
    ES:HideMainFrame()
    ES.Tabs.SetHidden("gold", true)
    OpenMain()
    expect_eq(ES.db.lastPage, "home", "al volver a abrirla")
    -- Ocultar otra no mueve de la página
    ES:SelectPage("money")
    ES.Tabs.SetHidden("favor", true)
    expect_eq(ES.db.lastPage, "money", "ocultar otra")
  end
  ES.Tabs.Reset()
  CraftersJournalPrices, CraftersJournalCommunity = prices, community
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

-- Farmeo es nuevo (farm-tab-new-badge): etiqueta «NUEVO» en su pestaña y un globo que
-- la señala, hasta abrir Farmeo una vez
local function FarmTab()
  for _, tab in ipairs(ES:GetMainFrame().tabs) do if tab.key == "farm" then return tab end end
end
local function BadgeShown() local b = FarmTab().newBadge return b ~= nil and b:IsShown() end
local function TipShown() local t = ES:GetMainFrame().farmTip return t ~= nil and t:IsShown() end

-- (gold-tab-first, Bruno 31-12) Mi oro, presentada igual, y un solo globo a la vez
test("Pestañas nuevas: Mi oro, con su etiqueta y su globo hasta abrirla, y luego el de Farmeo", function()
  -- (con la app y un orden guardado antes de que existiera: la primera, sin que el addon se abra en ella)
  local old = {}
  for _, k in ipairs(OrderWith("money", "invest")) do if k ~= "gold" then old[#old + 1] = k end end
  ES.db.tabOrder = old
  local f = OpenMain()
  expect_eq(ShownTabs()[1], "gold", "la de arriba")
  expect_eq(ES.db.lastPage, "money", "se abre en la que eligió")
  local gold
  for _, tab in ipairs(f.tabs) do if tab.key == "gold" then gold = tab end end
  expect(gold.newBadge and gold.newBadge:IsShown(), "sin la etiqueta NUEVO")
  expect(f.goldTip and f.goldTip:IsShown(), "sin el globo")
  expect_eq(f.goldTip.title:GetText(), ES.L["Mi oro"], "título del globo")
  expect(BadgeShown() and not TipShown(), "Farmeo: su etiqueta, sin otro globo a la vez")
  -- Oculta: nada que señalar, y le toca a Farmeo
  ES.Tabs.SetHidden("gold", true)
  expect(not f.goldTip:IsShown() and TipShown(), "se señala una pestaña oculta")
  ES.Tabs.SetHidden("gold", false)
  expect(f.goldTip:IsShown() and not TipShown(), "no vuelve al mostrarla")
  f.goldTip:GetScript("OnClick")(f.goldTip)
  RunTimers()
  expect_eq(ES.db.lastPage, "gold", "el globo abre Mi oro")
  expect(ES.db.goldTabSeen and not f.goldTip:IsShown() and not gold.newBadge:IsShown(), "sigue tras abrirla")
  expect(TipShown(), "ahora, el de Farmeo")
  -- Su X: fuera para siempre, con la etiqueta puesta
  ES.db.goldTabSeen = nil
  ES:SelectPage("money")
  f.goldTip.close:GetScript("OnClick")(f.goldTip.close)
  ES:HideMainFrame()
  OpenMain()
  expect(not f.goldTip:IsShown() and gold.newBadge:IsShown(), "la X quita solo el globo")
end)

test("Farmeo nuevo: etiqueta y aviso hasta abrir Farmeo; la X solo cierra el aviso", function()
  ES.db.goldTabSeen = true -- (Mi oro ya vista: el globo es el de Farmeo)
  local f = OpenMain()
  expect(BadgeShown(), "la pestaña Farmeo no lleva la etiqueta NUEVO")
  expect(TipShown(), "no sale el globo que señala Farmeo")
  expect_eq(FarmTab().newBadge.text:GetText(), ES.L["NUEVO"], "texto de la etiqueta")
  expect_eq(f.farmTip.title:GetText(), ES.L["Farmeo"], "título del globo")
  expect_eq(f.farmTip.badge.text:GetText(), ES.L["NUEVO"], "etiqueta del globo")
  -- La X: fuera el globo para siempre, la etiqueta sigue
  f.farmTip.close:GetScript("OnClick")(f.farmTip.close)
  RunTimers()
  expect(not TipShown(), "el globo sigue tras su X")
  expect(BadgeShown(), "la X quitó también la etiqueta")
  ES:HideMainFrame()
  OpenMain()
  expect(not TipShown(), "el globo vuelve al abrir otra vez")
  expect(BadgeShown(), "la etiqueta se fue sin abrir Farmeo")
  -- Otra página no cuenta; Farmeo sí, para siempre
  ES:SelectPage("money")
  expect(BadgeShown(), "la etiqueta se fue al abrir Ganar dinero")
  local tab = FarmTab()
  tab:GetScript("OnClick")(tab)
  RunTimers()
  expect_eq(ES.db.lastPage, "farm", "la pestaña abre Farmeo")
  expect(not BadgeShown(), "la etiqueta sigue tras abrir Farmeo")
  expect(ES.db.farmTabSeen, "no se guardó que ya se abrió Farmeo")
  ES:HideMainFrame()
  ES.sessionPage = nil
  OpenMain()
  expect(not BadgeShown() and not TipShown(), "vuelve a salir tras abrir Farmeo")
end)

test("Farmeo nuevo: el globo abre Farmeo; oculta en Opciones, nada", function()
  ES.db.goldTabSeen = true
  local f = OpenMain()
  expect(TipShown(), "no sale el globo")
  f.farmTip:GetScript("OnClick")(f.farmTip)
  RunTimers()
  expect_eq(ES.db.lastPage, "farm", "el globo abre Farmeo")
  expect(not TipShown() and not BadgeShown(), "siguen tras abrir Farmeo desde el globo")
  -- Con la pestaña oculta en las opciones no se señala nada (y al volver a mostrarla, sí)
  ES.db.farmTabSeen, ES.db.farmTipClosed = nil, nil
  ES:SelectPage("home")
  ES.Tabs.SetHidden("farm", true)
  RunTimers()
  expect(not TipShown() and not BadgeShown(), "se señala una pestaña oculta")
  ES.Tabs.SetHidden("farm", false)
  RunTimers()
  expect(BadgeShown() and TipShown(), "no vuelve a salir al mostrar la pestaña")
  -- Sin Farmeo (la copia del desarrollador con /cj farmeo off) no hay pestaña ni globo
  ES:HideMainFrame()
  ES.farmOn = false
  no_error(ES.RefreshNewTabs, ES)
end)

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
  ES.Tabs.Move(9, 1)
  ES.Tabs.SetHidden("calc", true)
  page = TabsPage()
  expect_eq(Joined(RowKeys(page)), "calc,gold,home,shopping,money,farm,inventory,invest,favor,patterns", "filas tras cambiar el orden")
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
  expect_eq(Joined(RowKeys(page)), "gold,home,money,shopping,farm,inventory,invest,favor,calc,patterns", "filas tras bajar Lista de compra")
  expect_eq(Joined(ShownTabs()), "gold,home,money,shopping,farm,inventory,invest,favor,calc,patterns", "pestañas tras bajarla")
  Click(Row(page, "gold").up)
  expect_eq(Joined(RowKeys(page)), "gold,home,money,shopping,farm,inventory,invest,favor,calc,patterns", "subir la primera no hace nada")
  Click(Row(page, "patterns").down)
  expect_eq(Row(page, "patterns").index, 10, "bajar la última no hace nada")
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
    -- Inventario (6.ª) por encima de Mi oro
    local row = Drag(page, "inventory", 200, 395, scale)
    expect(page.dropLine:IsShown(), "escala %s: no sale la línea de dónde caerá", scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,gold,home,shopping,money,farm,invest,favor,calc,patterns", "escala " .. scale .. ": filas")
    expect_eq(Joined(ShownTabs()), "inventory,gold,home,shopping,money,farm,invest,favor,calc,patterns", "escala " .. scale .. ": pestañas")
    -- Subir profesiones (ahora 3.ª) entre Merchant's Favor (8.ª) y la Calculadora (9.ª)
    row = Drag(page, "home", 200, 400 - 8 * 37 + 1, scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,gold,shopping,money,farm,invest,favor,home,calc,patterns", "escala " .. scale .. ": entre dos")
    -- Soltarla fuera de la lista (debajo, y a la derecha)
    row = Drag(page, "calc", 200, -60, scale) -- (bajo la última de las 10 filas)
    expect(not page.dropLine:IsShown(), "fuera de la lista sale la línea")
    Drop(page, row)
    row = Drag(page, "calc", 600, 395, scale)
    Drop(page, row)
    expect_eq(Joined(RowKeys(page)), "inventory,gold,shopping,money,farm,invest,favor,home,calc,patterns", "escala " .. scale .. ": soltada fuera")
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

-- Bruno (2026-12-12): «hide copper when there are golds», en todo el addon (ES.Money y
-- ES.MoneyInline). Por defecto, como siempre
test("ocultar el cobre cuando hay oro: activada por defecto, casilla en General y todo el dinero sin cobre desde 1 oro", function()
  local function Plainish(s) return (tostring(s):gsub("|T[^|]*Copper[^|]*|t", "c"):gsub("|T[^|]*Silver[^|]*|t", "s"):gsub("|T[^|]*Gold[^|]*|t", "g"):gsub("%s+", "")) end
  -- (Bruno: «me gusta tanto que la dejamos pulsada por defecto para todos»)
  ES.db.hideCopper = nil -- (como en el juego: las pruebas arrancan con el cobre, ver Boot)
  expect_eq(Plainish(ES.Money(123487)), "12g35s", "por defecto, sin cobre (redondeado a la plata)")
  expect_eq(Plainish(ES.Money(-123487)), "-12g35s", "negativo")
  expect_eq(Plainish(ES.MoneyInline(123487)), "12g35s", "dentro de un texto")
  expect(Plainish(ES.Money(9987)):find("87c", 1, true), "menos de 1 oro, el cobre sigue: %s", Plainish(ES.Money(9987)))
  ES:OpenOptions("general")
  RunTimers()
  local cb
  for _, c in ipairs(ES:OptionsWindow().checks) do if c.option.key == "hideCopper" then cb = c end end
  expect(cb and cb:GetChecked(), "falta la casilla en General, o no sale marcada")
  cb:SetChecked(false)
  cb:GetScript("OnClick")(cb)
  expect_eq(ES.db.hideCopper, false, "guardada desactivada")
  expect(Plainish(ES.Money(123487)):find("87c", 1, true), "desmarcada, vuelve el cobre: %s", Plainish(ES.Money(123487)))
  cb:SetChecked(true)
  cb:GetScript("OnClick")(cb)
  expect(ES.db.hideCopper == nil, "marcada otra vez, vuelve al de por defecto")
  expect_eq(Plainish(ES.Money(123487)), "12g35s", "marcada otra vez, sin cobre")
end)

-- Auditoría de las opciones (openspec audit-addon-options, Bruno 2026-12-12): los umbrales
-- de TSM ya no salen (lo guardado se borra al migrar, si no quedaría sin poder deshacerse)
test("auditoría: sin los deslizadores de TSM y sus umbrales guardados vuelven a los de por defecto", function()
  for _, o in ipairs(ES.OPTIONS) do
    expect(o.key ~= "tsmMinSold" and o.key ~= "tsmMinRate", "sigue la opción %s", o.key)
  end
  ES.db.tsmMinSold, ES.db.tsmMinRate = 5, 0
  ES:MigrateWindowOptions()
  expect(ES.db.tsmMinSold == nil and ES.db.tsmMinRate == nil, "la migración no borra los umbrales de TSM")
  expect_eq(ES.Market.TSMMinSold(), ES.Market.TSM_MIN_SOLD, "vendidos al día, el de por defecto")
  expect_eq(ES.Market.TSMMinRate(), ES.Market.TSM_MIN_RATE, "tasa, la de por defecto")
end)

-- (promote-app-in-addon) El aviso de la app bajo Escanear: sale sin la app, abre la ventana
-- con la dirección de la descarga para copiarla, se esconde con su casilla o la opción y
-- no sale si la app ya escribió sus datos (precios o farmeos de la comunidad)
test("aviso de la app bajo Escanear: sin la app sale, copia la descarga y se puede quitar", function()
  local savedPrices, savedCommunity = CraftersJournalPrices, CraftersJournalCommunity
  local ok, err = pcall(function()
    CraftersJournalPrices, CraftersJournalCommunity = nil, nil
    local f = OpenMain()
    local b = expect(f.appPromo, "no hay aviso de la app")
    ES:UpdateLastScan()
    expect(b:IsShown(), "sin la app, el aviso no sale")
    expect_eq(b.text:GetText(), ES.L["Deja de escanear: usa la app de Crafter's Journal"], "texto del aviso")
    -- Al pulsarlo: la dirección de la descarga, que no se puede editar
    b:GetScript("OnEnter")(b)
    b:GetScript("OnLeave")(b)
    b:GetScript("OnClick")(b)
    local d = CraftersJournalReportDialog
    d:GetScript("OnShow")(d)
    expect_eq(d.title:GetText(), ES.L["App de Crafter's Journal"], "título de la ventana")
    expect_eq(d.box:GetText(), "https://crafterjournalforever.com/download", "la dirección de la descarga")
    d.box:GetScript("OnTextChanged")(d.box, true)
    expect_eq(d.box:GetText(), ES.APP_URL, "la dirección se puede editar")
    expect(d.hide:IsShown(), "sin la casilla de no volver a mostrar")
    -- Informar sigue con el Discord y sin la casilla
    ES:ShowReportDialog()
    d:GetScript("OnShow")(d)
    expect_eq(d.box:GetText(), ES.DISCORD_URL, "Informar ya no enseña el Discord")
    expect(not d.hide:IsShown(), "Informar con la casilla del aviso de la app")
    -- La casilla lo esconde; la opción de General lo vuelve a enseñar
    ES:ShowReportDialog("app")
    d:GetScript("OnShow")(d)
    d.hide:SetChecked(true)
    d.hide:GetScript("OnClick")(d.hide)
    expect_eq(ES.db.noAppPromo, true, "la casilla no se guarda")
    expect(not b:IsShown(), "escondido y se sigue viendo")
    d:Hide()
    ES:OpenOptions("general")
    RunTimers()
    local cb = expect(CheckOf("noAppPromo"), "no está la opción en General")
    cb:SetChecked(true)
    cb:GetScript("OnClick")(cb)
    expect_eq(ES.db.noAppPromo, nil, "la opción no lo vuelve a enseñar")
    expect(b:IsShown(), "con la opción marcada no sale")
    -- Con la app (sus datos en CraftersJournalData), nunca
    CraftersJournalCommunity = { v = 1 }
    ES:UpdateLastScan()
    expect(not b:IsShown(), "con farmeos de la app sigue saliendo")
    CraftersJournalCommunity = nil
    CraftersJournalPrices = { v = 1, houses = {} }
    ES:UpdateLastScan()
    expect(not b:IsShown(), "con precios de la app sigue saliendo")
  end)
  CraftersJournalPrices, CraftersJournalCommunity = savedPrices, savedCommunity
  if not ok then error(err, 0) end
end)

-- (app-hint-first-install) La misma línea encima del botón de la AH, donde se va a escanear
test("aviso de la app encima del botón de la AH: sin la app sale y se va con la app o al ocultarlo", function()
  local savedPrices, savedCommunity = CraftersJournalPrices, CraftersJournalCommunity
  local ok, err = pcall(function()
    CraftersJournalPrices, CraftersJournalCommunity = nil, nil
    AuctionFrame:Show()
    FireEvent("AUCTION_HOUSE_SHOW")
    RunTimers()
    local b = expect(ES.appPromoAH, "no hay aviso de la app junto al botón de la AH")
    expect(b:GetParent() == CraftersJournalAHButton, "el aviso no va en el botón de la AH")
    ES:UpdateAppPromo()
    expect(b:IsShown(), "sin la app, el aviso de la AH no sale")
    expect_eq(b.text:GetText(), ES.L["Deja de escanear: usa la app de Crafter's Journal"], "texto del aviso")
    b:GetScript("OnClick")(b)
    local d = CraftersJournalReportDialog
    d:GetScript("OnShow")(d)
    expect_eq(d.box:GetText(), "https://crafterjournalforever.com/download", "la dirección de la descarga")
    d:Hide()
    ES:SetAppPromoHidden(true)
    expect(not b:IsShown(), "oculto y se sigue viendo")
    ES:SetAppPromoHidden(false)
    expect(b:IsShown(), "no vuelve al quitar el oculto")
    CraftersJournalPrices = { v = 1, houses = {} }
    ES:UpdateAppPromo()
    expect(not b:IsShown(), "con la app sigue saliendo")
  end)
  CraftersJournalPrices, CraftersJournalCommunity = savedPrices, savedCommunity
  if not ok then error(err, 0) end
end)

-- (add-coffee-link) La taza junto al Discord en /cj opciones: discreta (no abre nada sola),
-- su tooltip y, al pulsarla, la ventana de copiar con el enlace de Buy Me a Coffee, sin la
-- casilla del aviso de la app. Sus textos no hablan de membresía ni de pagos en ningún idioma
test("taza de café junto al Discord: abre la ventana con el enlace para copiarlo", function()
  local d = CraftersJournalReportDialog
  if d then d:Hide() end
  ES:OpenOptions("general")
  RunTimers()
  local w = ES:OptionsWindow()
  local b = expect(w.coffeeButton, "no hay taza en la ventana de opciones")
  expect(b:IsShown(), "la taza no se ve")
  expect(b.icon and ES.COFFEE_ICON:find("Media\\Options\\Coffee$"), "la taza sin su icono (Media/Options/Coffee.tga)")
  expect(not (d and d:IsShown()), "la ventana del enlace sale sola al abrir las opciones")
  b:GetScript("OnEnter")(b)
  b:GetScript("OnLeave")(b)
  b:GetScript("OnClick")(b)
  d = CraftersJournalReportDialog
  d:GetScript("OnShow")(d)
  expect_eq(d.title:GetText(), ES.L["Invítame a un café"], "título de la ventana")
  expect_eq(d.box:GetText(), "https://buymeacoffee.com/brunobasas", "el enlace")
  expect_eq(d.label:GetText(), ES.L["Enlace (Ctrl+C para copiar):"], "etiqueta del enlace")
  d.box:GetScript("OnTextChanged")(d.box, true)
  expect_eq(d.box:GetText(), ES.COFFEE_URL, "el enlace se puede editar")
  expect(not d.hide:IsShown(), "con la casilla del aviso de la app")
  -- El Discord sigue con lo suyo
  ES:ShowReportDialog("join")
  d:GetScript("OnShow")(d)
  expect_eq(d.box:GetText(), ES.DISCORD_URL, "Unirse al Discord ya no enseña el Discord")
  expect_eq(d.label:GetText(), ES.L["Discord (Ctrl+C para copiar):"], "etiqueta del Discord")
  d:Hide()
  local banned = { "membres", "member", "premium", "pago", "payment", "paid", "suscrip", "subscri", "abonn",
    "mitglied", "zahl",
    "\208\191\208\190\208\180\208\191\208\184\209\129", "\208\191\208\187\208\176\209\130" } -- (en ruso «suscrip» y «pag», con escapes: el test de glifos lee este archivo)
  for _, key in ipairs({ "Invítame a un café", "¿Te es útil el addon? Copia el enlace y ábrelo en tu navegador.",
      "Enlace (Ctrl+C para copiar):", "Clic: el enlace para copiarlo." }) do
    for lang, loc in pairs(ES.Locales) do
      local text = (lang == "es" and key or loc[key] or ""):lower()
      for _, word in ipairs(banned) do
        expect(not text:find(word, 1, true), "%s (%s) habla de «%s»", key, lang, word)
      end
    end
  end
end)

-- (simplify-addon-options, Bruno 2026-12-18: «haz todos») Menos opciones: fuera las que ya
-- no hacían nada o estaban repetidas; las tres confirmaciones de vender o comprar de golpe
-- son una (noBulkConfirm); lo guardado de las quitadas se borra y deja de contar
test("menos opciones: las quitadas no salen, lo guardado se borra y no cuenta", function()
  local gone = { "noFarmZoneNotice", "noGoldBook", "noPostConfirm", "noOldPricesConfirm", "auctionHours",
    "noSellAllConfirm", "noBuyAllConfirm", "noInventorySellConfirm", "batchCrafts", "scanStaleMinutes",
    "noTsmDemand", "noAddonPrices", "investPriceMode" }
  local keys = {}
  for _, o in ipairs(ES.OPTIONS) do
    keys[o.key] = o
    expect(o.kind ~= "slider", "sigue un deslizador: %s", o.key)
  end
  for _, k in ipairs(gone) do expect(not keys[k], "sigue la opción %s", k) end
  local bulk = expect(keys.noBulkConfirm, "no está «Confirmar antes de comprar o vender de golpe»")
  expect_eq(bulk.cat, "vendor", "la confirmación de golpe, en Vendedor")
  expect_eq(bulk.label, "Confirmar antes de comprar o vender de golpe", "nombre")
  -- Lo guardado de las quitadas se borra al cargar
  local saved = {}
  for _, k in ipairs(gone) do saved[k] = ES.db[k] end
  local savedBulk = ES.db.noBulkConfirm
  local ok, err = pcall(function()
    ES.db.noFarmZoneNotice, ES.db.noGoldBook, ES.db.noPostConfirm, ES.db.noOldPricesConfirm = true, true, true, true
    ES.db.batchCrafts, ES.db.scanStaleMinutes, ES.db.noTsmDemand, ES.db.noAddonPrices = 20, 30, true, true
    ES.db.noSellAllConfirm, ES.db.noBuyAllConfirm, ES.db.noInventorySellConfirm, ES.db.noBulkConfirm = true, true, true, nil
    ES:MigrateWindowOptions()
    for _, k in ipairs({ "noFarmZoneNotice", "noGoldBook", "noPostConfirm", "noOldPricesConfirm", "batchCrafts",
      "scanStaleMinutes", "noTsmDemand", "noAddonPrices", "noSellAllConfirm", "noBuyAllConfirm", "noInventorySellConfirm" }) do
      expect_eq(ES.db[k], nil, k .. " guardada no se borra")
    end
    expect_eq(ES.db.noBulkConfirm, true, "con las tres apagadas, la de golpe apagada")
    -- Con una sola apagada, se sigue preguntando
    ES.db.noBulkConfirm, ES.db.noSellAllConfirm = nil, true
    ES:MigrateWindowOptions()
    expect_eq(ES.db.noBulkConfirm, nil, "con una sola apagada, deja de preguntar en las tres")
    -- Y aunque quede algo guardado, ya no cuenta
    ES.db.batchCrafts, ES.db.scanStaleMinutes = 20, 30
    expect_eq(ES.Planner.BatchCrafts(), ES.Planner.BATCH_CRAFTS, "el tamaño de la tanda guardado cuenta")
    expect_eq(ES.CommunityPrices.StaleSeconds(), ES.CommunityPrices.STALE_MINUTES * 60, "el corte de precios viejos guardado cuenta")
    ES.db.noGoldBook = true
    expect(ES.GoldBook.Enabled(), "el historial de oro se apaga con lo guardado")
    local savedTSM = TSM_API
    TSM_API = { GetCustomPriceValue = function() return 100 end }
    ES.db.noTsmDemand, ES.db.noAddonPrices = true, true
    local tsmOn, price = ES.Market.TSMOn(), ES.Market:AddonPrice(2589)
    TSM_API = savedTSM
    expect(tsmOn, "la demanda de TSM se apaga con lo guardado")
    expect(price, "los precios de TSM se apagan con lo guardado")
  end)
  for _, k in ipairs(gone) do ES.db[k] = saved[k] end
  ES.db.noBulkConfirm = savedBulk
  if not ok then error(err, 0) end
end)

-- (stretch-main-window) Una ventana con medidas de verdad: escala de la interfaz 1, pantalla
-- de 768 de alto y su esquina de arriba a la izquierda en (100, 700)
local function RealSize(f, screenH)
  UIParent.GetHeight = function() return screenH or 768 end
  UIParent.GetWidth = function() return 1920 end
  UIParent.GetEffectiveScale = function() return 1 end
  f.GetWidth = function(self) return rawget(self, "_width") or 840 end
  f.GetHeight = function(self) return rawget(self, "_height") or 612 end
  f.GetEffectiveScale = function(self) return self:GetScale() end
  f.GetLeft = function(self) return 100 / self:GetScale() end
  f.GetTop = function(self) return 700 / self:GetScale() end
end
-- Arrastra el borde de abajo `down` píxeles de pantalla
local function Stretch(f, down, grip)
  local b, y = grip or f.stretch, 100
  GetCursorPosition = function() return 400, y end
  b:GetScript("OnMouseDown")(b, "LeftButton")
  y = y - down
  b:GetScript("OnUpdate")(b, 0.1)
  b:GetScript("OnMouseUp")(b)
  expect(not b:GetScript("OnUpdate"), "al soltar sigue arrastrando")
end

test("Ventana: el borde de abajo la hace más alta sin cambiar la escala, y se recuerda", function()
  local f = OpenMain()
  RealSize(f)
  local scale = f:GetScale()
  Stretch(f, 100)
  expect_eq(f:GetHeight(), 712, "alto tras arrastrar 100")
  expect_eq(f:GetScale(), scale, "la escala cambia")
  expect_eq(ES.db.frameHeight, 712, "alto guardado")
  expect_eq(f._points[1][1], "TOPLEFT", "no crece hacia abajo")
  -- Ni más que la pantalla ni menos que el alto normal (que no se guarda)
  Stretch(f, 5000)
  expect_eq(f:GetHeight(), 768, "más alta que la pantalla")
  Stretch(f, -5000)
  expect_eq(f:GetHeight(), 612, "menos que el alto normal")
  expect_eq(ES.db.frameHeight, nil, "el alto normal se guarda")
end)

test("Ventana: el alto respeta la escala, y si no cabe se ve al que quepa sin perder el elegido", function()
  local f = OpenMain()
  RealSize(f, 1200)
  f:SetScale(1.5)
  Stretch(f, 150)
  expect_eq(f:GetHeight(), 712, "150 píxeles de pantalla a escala 1,5 son 100")
  ES.db.frameHeight = 1000
  f:SetScale(1)
  f:Hide()
  UIParent.GetHeight = function() return 768 end
  f:Show()
  expect_eq(f:GetHeight(), 768, "no se ajusta a la pantalla al abrirse")
  expect_eq(ES.db.frameHeight, 1000, "se pierde el alto elegido")
  -- Al volver a caber, el elegido
  f:Hide()
  UIParent.GetHeight = function() return 1200 end
  f:Show()
  expect_eq(f:GetHeight(), 1000, "no vuelve al alto elegido")
end)

test("Ventana: doble clic en el borde de abajo vuelve al alto normal, también con el arrastre empezado", function()
  local f = OpenMain()
  RealSize(f)
  Stretch(f, 100)
  local b = f.stretch
  b:GetScript("OnMouseDown")(b, "LeftButton")
  b:GetScript("OnDoubleClick")(b)
  expect(not b:GetScript("OnUpdate"), "el doble clic deja el arrastre en marcha")
  b:GetScript("OnMouseUp")(b)
  expect_eq(f:GetHeight(), 612, "alto tras el doble clic")
  expect_eq(ES.db.frameHeight, nil, "alto guardado tras el doble clic")
  -- Cerrada a mitad de arrastrar: no sigue al volver a abrirla
  b:GetScript("OnMouseDown")(b, "LeftButton")
  f:Hide()
  expect(not b:GetScript("OnUpdate"), "cerrada, sigue arrastrando")
end)

test("Ventana: al hacerla más alta, una lista bajada hasta el final no deja un hueco debajo", function()
  OpenMain()
  local scroll = ES.UI.WheelScroll(ES:GetMainFrame())
  local content = CreateFrame("Frame", nil, scroll)
  local viewH = 400
  scroll.GetHeight = function() return viewH end
  content.GetHeight = function() return 1000 end
  scroll:SetScrollChild(content)
  scroll:SetVerticalScroll(600) -- (el final)
  viewH = 700
  scroll:GetScript("OnSizeChanged")(scroll, 700, viewH)
  expect_eq(scroll:GetVerticalScroll(), 300, "la lista se queda más abajo de su final")
end)

test("Ventana: si el juego le devuelve el tamaño de antes, al abrirla vuelve al alto elegido", function()
  local f = OpenMain()
  RealSize(f)
  Stretch(f, 100)
  f:Hide()
  f:SetHeight(612) -- (como el juego, que guarda sitio y tamaño de las ventanas movidas: layout-local.txt)
  f:Show()
  expect_eq(f:GetHeight(), 712, "alto al volver a abrirla")
end)

test("Ventana: la esquina la hace más alta con la misma letra; con Mayús, lo escala todo", function()
  local f = OpenMain()
  RealSize(f)
  Stretch(f, 100, f.resize)
  expect_eq(f:GetHeight(), 712, "alto tras tirar de la esquina")
  expect_eq(f:GetScale(), 1, "la esquina escala sin Mayús")
  expect_eq(ES.db.frameHeight, 712, "alto guardado")
  TOOLTIP = {}
  f.resize:GetScript("OnEnter")(f.resize)
  expect(table.concat(TOOLTIP, "\n"):find(ES.L["Mayús + arrastrar: ampliar o reducir todo"], 1, true), "el tooltip no dice cómo escalar")
  -- Con Mayús: escala, y el alto elegido no cambia
  local saved = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local r = f.resize
  GetCursorPosition = function() return 100 + 840 * 1.2, 700 - 712 end
  r:GetScript("OnMouseDown")(r, "LeftButton")
  r:GetScript("OnUpdate")(r, 0.1)
  UIParent.GetHeight = function() return 1200 end
  r:GetScript("OnMouseUp")(r)
  IsShiftKeyDown = saved
  expect_near(f:GetScale(), 1.2, 0.01, "escala con Mayús")
  expect_eq(ES.db.frameHeight, 712, "escalar cambia el alto elegido")
  -- Doble clic (con el arrastre ya empezado): todo normal
  r:GetScript("OnMouseDown")(r, "LeftButton")
  r:GetScript("OnDoubleClick")(r)
  expect(not r:GetScript("OnUpdate"), "el doble clic deja el arrastre en marcha")
  expect_eq(f:GetScale(), 1, "escala tras el doble clic")
  expect_eq(f:GetHeight(), 612, "alto tras el doble clic")
  expect_eq(ES.db.frameHeight, nil, "alto guardado tras el doble clic")
end)

-- Arrastra la esquina `right` píxeles a la derecha y la suelta
local function Widen(f, right)
  local b, x = f.resize, 900
  GetCursorPosition = function() return x, 100 end
  b:GetScript("OnMouseDown")(b, "LeftButton")
  x = x + right
  b:GetScript("OnUpdate")(b, 0.1)
  b:GetScript("OnMouseUp")(b)
end

test("Ventana: la esquina también la ensancha, se recuerda y no pasa de la pantalla", function()
  local f = OpenMain()
  RealSize(f)
  expect_eq(ES.UI.WideWidth(), ES.UI.LIST_WIDTH, "con el tamaño normal, el ancho de siempre")
  Widen(f, 300)
  expect_eq(f:GetWidth(), 1140, "ancho tras arrastrar 300")
  expect_eq(f:GetHeight(), 612, "cambia el alto")
  expect_eq(f:GetScale(), 1, "cambia la escala")
  expect_eq(ES.db.frameWidth, 1140, "ancho guardado")
  expect_eq(ES.UI.WideWidth(), ES.UI.LIST_WIDTH + 300, "las listas no se enteran")
  -- El borde de abajo no toca el ancho
  Stretch(f, 100)
  expect_eq(f:GetWidth(), 1140, "el borde de abajo cambia el ancho")
  expect_eq(ES.db.frameWidth, 1140, "el borde de abajo pierde el ancho elegido")
  -- Al volver a abrirla, el elegido
  f:Hide()
  f:SetWidth(840)
  f:Show()
  expect_eq(f:GetWidth(), 1140, "ancho al volver a abrirla")
  -- Con las pestañas de la derecha dentro de la pantalla, y nunca menos que el normal
  Widen(f, 5000)
  expect_eq(f:GetWidth(), 1920 - 55, "más ancha que la pantalla")
  Widen(f, -5000)
  expect_eq(f:GetWidth(), 840, "menos que el ancho normal")
  expect_eq(ES.db.frameWidth, nil, "el ancho normal se guarda")
  Widen(f, 300)
  f.resize:GetScript("OnDoubleClick")(f.resize)
  expect_eq(f:GetWidth(), 840, "ancho tras el doble clic")
end)

test("Ventana: al ensancharla, la página a la vista se recoloca una vez, al parar o al soltar", function()
  local f = OpenMain()
  RealSize(f)
  ES:SelectPage("inventory")
  local page, n = f.pages.inventory, 0
  page.Render = function() n = n + 1 end
  local b, x = f.resize, 900
  GetCursorPosition = function() return x, 100 end
  b:GetScript("OnMouseDown")(b, "LeftButton")
  for _ = 1, 5 do
    x = x + 40
    b:GetScript("OnUpdate")(b, 0.06)
  end
  expect_eq(n, 0, "repinta en cada paso del arrastre")
  for _ = 1, 5 do b:GetScript("OnUpdate")(b, 0.06) end
  expect_eq(n, 1, "con el ratón quieto")
  b:GetScript("OnMouseUp")(b)
  expect_eq(n, 1, "al soltar sin más cambios")
  Widen(f, 50)
  expect_eq(n, 2, "al soltar")
end)

test("Ventana: ensanchada, todas las páginas se pintan sin errores y caben más tarjetas por fila", function()
  local f = OpenMain()
  RealSize(f)
  Widen(f, 420)
  local wide = ES.UI.WideWidth()
  for key, page in pairs(f.pages) do
    ES:SelectPage(key)
    if page.fit then no_error(page.fit, page) end
  end
  for _, key in ipairs({ "money", "shopping", "inventory", "favor" }) do
    expect_eq(ES.UI.ListWidth(f.pages[key]), wide, "ancho de las filas de " .. key)
  end
  -- Subir profesiones: tres por fila
  local home = f.pages.home
  ES:SelectPage("home")
  home.scroll.GetWidth = function() return 1198 end
  ES.db.othersCollapsed = false
  home.learnedCount = 0
  home.fit(home)
  expect_eq(home.cards[3]._points[1][5], home.cards[1]._points[1][5], "la tercera, en la primera fila")
end)

test("Ventana: un globo señala la esquina una sola vez y explica las dos formas de agrandarla", function()
  local f = OpenMain()
  local tip = f.stretchTip
  expect(tip and tip:IsShown() and tip.arrow:IsShown(), "no sale al abrir la ventana")
  local text = tip.text:GetText()
  expect(text:find(ES.L["Arrastra esta esquina: caben más cosas, con la misma letra."], 1, true), "falta arrastrar: %s", text)
  expect(text:find(ES.L["Mayús + arrastrar: se amplía todo, también la letra."], 1, true), "falta Mayús: %s", text)
  -- Cada forma de quitarlo es para siempre
  local function Again()
    ES.db.stretchTipSeen = nil
    f:Hide()
    ES.db.stretchTipSeen = nil
    f:Show()
    expect(f.stretchTip:IsShown(), "no vuelve a salir sin haberlo visto")
  end
  local ways = {
    pulsarlo = function() tip:GetScript("OnClick")(tip) end,
    ["la X"] = function() tip.close:GetScript("OnClick")(tip.close) end,
    ["la esquina"] = function() f.resize:GetScript("OnMouseDown")(f.resize, "LeftButton") f.resize:GetScript("OnMouseUp")(f.resize) end,
    ["el borde"] = function() f.stretch:GetScript("OnMouseDown")(f.stretch, "LeftButton") f.stretch:GetScript("OnMouseUp")(f.stretch) end,
    ["cerrar la ventana"] = function() f:Hide() f:Show() end,
  }
  for name, way in pairs(ways) do
    Again()
    way()
    expect(not tip:IsShown(), "sigue tras %s", name)
    expect(ES.db.stretchTipSeen, "no se guarda tras %s", name)
    f:Hide()
    f:Show()
    expect(not tip:IsShown(), "vuelve a salir tras %s", name)
  end
end)

test("Ventana: el globo de la esquina va por fuera, a la derecha, y siempre cabe en la pantalla", function()
  local f = OpenMain()
  RealSize(f)
  local tip = f.stretchTip
  local h = 90
  tip.GetHeight = function() return h end
  local savedW = GetScreenWidth
  GetScreenWidth = function() return 1920 end
  -- (como al arrastrar la ventana: se recoloca solo)
  local function At(right, bottom)
    f.GetRight = function() return right end
    f.GetBottom = function() return bottom end
    tip:GetScript("OnUpdate")(tip, 0.3)
    return tip._points[1], tip.arrow._points[1]
  end
  local p, a = At(1000, 200)
  expect(p[1] == "TOPLEFT" and p[2] == f and p[3] == "BOTTOMRIGHT" and p[4] > 0, "no está fuera, a la derecha")
  expect(a[2] == f and a[3] == "BOTTOMRIGHT" and a[4] == p[4], "la punta no sale por la izquierda del globo")
  expect(a[5] < p[5] and a[5] > p[5] - h, "la punta no toca el globo")
  -- Pegada abajo: sube hasta caber, y la punta sigue en la esquina
  p, a = At(1000, 0)
  expect(p[5] - h >= 0, "se sale por abajo")
  expect(a[5] == 16, "la punta deja la esquina")
  -- Pegada a la derecha: debajo de la esquina; y si tampoco cabe, por dentro
  p = At(1865, 200)
  expect(p[1] == "TOPRIGHT" and p[3] == "BOTTOMRIGHT" and p[5] < 0, "a la derecha del todo, no está debajo")
  p = At(1865, 0)
  expect(p[1] == "BOTTOMRIGHT" and p[2] == f.resize, "en el rincón de la pantalla, no está por dentro")
  p = At(1000, 200)
  expect_eq(p[1], "TOPLEFT", "al volver a haber sitio, no vuelve a la derecha")
  GetScreenWidth = savedW
  -- /cj esquina (copia de desarrollo): otra vez, con la ventana abierta o cerrada
  ES:StretchTipSeen()
  ES.DevCommand("esquina")
  expect(tip:IsShown(), "/cj esquina no lo enseña con la ventana abierta")
  f:Hide()
  ES.DevCommand("esquina")
  expect(f:IsShown() and tip:IsShown(), "/cj esquina no lo enseña con la ventana cerrada")
end)

test("Ventana: el globo de la esquina espera a que se cierren las Novedades", function()
  local f = OpenMain()
  ES:ShowWhatsNew({ ES.WHATS_NEW[1] }, true)
  expect(not f.stretchTip:IsShown(), "sale con las Novedades delante")
  expect(not ES.db.stretchTipSeen, "se da por visto sin verse")
  ES.WhatsNewFrame():Hide()
  RunTimers(1)
  expect(f.stretchTip:IsShown(), "no sale al cerrar las Novedades")
end)

-- (whatsnew-0-80-10) Escape cierra seguidas las Novedades y la principal: el globo salía entre
-- una y otra, y al cerrarse la principal se daba por visto sin haberse visto
test("Ventana: cerrar todo con Escape con las Novedades delante no gasta el globo de la esquina", function()
  local f = OpenMain()
  ES:ShowWhatsNew({ ES.WHATS_NEW[1] }, true)
  ES.WhatsNewFrame():Hide()
  f:Hide()
  RunTimers(1)
  expect(not ES.db.stretchTipSeen, "se da por visto sin verse")
  f:Show()
  expect(f.stretchTip:IsShown(), "no sale al volver a abrir la ventana")
end)

-- Mayús + arrastrar la esquina hasta (x, y) de la pantalla
local function ShiftDrag(f, x, y)
  local saved = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local r = f.resize
  GetCursorPosition = function() return x, y end
  r:GetScript("OnMouseDown")(r, "LeftButton")
  r:GetScript("OnUpdate")(r, 0.1)
  r:GetScript("OnMouseUp")(r, "LeftButton")
  IsShiftKeyDown = saved
end

test("Ventana: al escalar no baja de lo legible ni pasa de la pantalla", function()
  local f = OpenMain()
  RealSize(f)
  ShiftDrag(f, 110, 690)
  expect_eq(f:GetScale(), 0.8, "arrastrando a diminuta")
  -- Pantalla de 1920x768: a lo alto caben 612 x 1,25
  ShiftDrag(f, 9000, -9000)
  expect_near(f:GetScale(), 768 / 612, 0.001, "arrastrando a enorme")
end)

-- (Bruno 25-12: al actualizar «solo verá el tooltip pero no le cambiamos el tamaño»)
for _, case in ipairs({ { 0.65, "pequeña" }, { 1.7, "más grande que la pantalla" }, { 1.1, "normal" } }) do
  test("Ventana: al actualizar, una " .. case[2] .. " de antes se queda como estaba", function()
    local saved = case[1]
    UIParent.GetWidth, UIParent.GetHeight = function() return 1920 end, function() return 768 end
    ES.db.frameScale, ES.db.optionsScale = saved, saved
    local f = OpenMain()
    local moved = 0
    local clear = f.ClearAllPoints
    f.ClearAllPoints = function(...) moved = moved + 1 return clear(...) end
    f:Hide()
    ES.db.stretchTipSeen = nil -- (la primera vez tras actualizar)
    f:Show()
    expect_eq(f:GetScale(), saved, "la principal cambia de escala")
    expect(f.stretchTip and f.stretchTip:IsShown(), "no sale el globo")
    f.stretchTip.close:GetScript("OnClick")(f.stretchTip.close)
    expect_eq(f:GetScale(), saved, "cambia de escala al cerrar el globo")
    expect_eq(moved, 0, "la ventana cambia de sitio")
    expect(ES.db.frameScale == saved and not ES.db.frameWidth and not ES.db.frameHeight, "cambia lo guardado")
    local w = ES:OptionsWindow()
    w:Show()
    expect_eq(w:GetScale(), saved, "la de las opciones cambia de escala")
    -- Al escalarla no pega un salto al límite: sigue desde donde estaba
    RealSize(f)
    ShiftDrag(f, 100 + 840 * saved, 700 - 612 * saved)
    expect_near(f:GetScale(), saved, 0.001, "salta al empezar a escalarla")
  end)
end

test("Ventana: clic derecho en la esquina y «Restablecer tamaño» en las opciones, al tamaño normal", function()
  local f = OpenMain()
  RealSize(f)
  local function Big()
    f:SetScale(1.2)
    ES.db.frameScale, ES.db.frameWidth, ES.db.frameHeight = 1.2, 1000, 640
    f.fitSize()
    expect(f:GetWidth() == 1000 and f:GetHeight() == 640, "la prueba no la agranda")
  end
  local function Normal(how)
    expect(f:GetScale() == 1 and f:GetWidth() == 840 and f:GetHeight() == 612, "%s: %sx%s a %s", how, f:GetWidth(), f:GetHeight(), f:GetScale())
    expect(ES.db.frameScale == 1 and not ES.db.frameWidth and not ES.db.frameHeight, "%s: queda guardado", how)
  end
  Big()
  f.resize:GetScript("OnMouseDown")(f.resize, "RightButton")
  f.resize:GetScript("OnMouseUp")(f.resize, "RightButton")
  Normal("clic derecho")
  Big()
  ES.db.optionsScale = 1.5
  local w = ES:OptionsWindow()
  ES:OpenOptions("general")
  local row
  for _, c in ipairs(w.checks) do if c.option.key == "resetSize" then row = c end end
  expect(row and row.button:IsShown(), "no está en las opciones")
  row.button:GetScript("OnClick")(row.button)
  Normal("el botón")
  expect(w:GetScale() == 1 and ES.db.optionsScale == 1, "la ventana de opciones no vuelve a su tamaño")
end)

-- (Bruno 27-12: «lo único que no me convence es mover la pestaña de inversiones») Quien viene de la 0.80.10
-- con sus pestañas ordenadas y alguna oculta las encuentra igual; Mi oro entra la primera (Bruno 31-12), sin que se abra en ella
test("pestañas: al actualizar desde la 0.80.10, el orden y las ocultas de cada uno siguen igual", function()
  local OLD = { "home", "shopping", "money", "farm", "inventory", "invest", "favor", "calc", "patterns" }
  local function WithoutGold()
    local out = {}
    for _, k in ipairs(ES.Tabs.Order()) do if k ~= "gold" then out[#out + 1] = k end end
    return Joined(out)
  end
  expect_eq(WithoutGold(), Joined(OLD), "sin orden propio, las de siempre en su sitio")
  local mine = { "invest", "calc", "home", "shopping", "money", "farm", "inventory", "favor", "patterns" }
  ES.db.tabOrder, ES.db.hiddenTabs = mine, { favor = true }
  expect_eq(WithoutGold(), Joined(mine), "el orden elegido")
  expect_eq(ES.Tabs.Order()[1], "gold", "Mi oro, la primera")
  expect_eq(ES.Tabs.StartKey(), "invest", "se abre en la elegida")
  expect(ES.Tabs.IsHidden("favor") and not ES.Tabs.IsHidden("invest"), "las ocultas")
  ES.db.hiddenTabs = { invest = true }
  expect(ES.Tabs.IsHidden("invest") and not ES.Tabs.IsHidden("gold"), "Inversiones oculta no esconde Mi oro")
end)

local function ReadFile(path)
  local f = assert(io.open(ADDON_DIR .. "/" .. path, "r"))
  local s = f:read("*a")
  f:close()
  return s
end
test("pestañas: el nombre y la explicación de cada una están traducidos", function()
  local text = ReadFile("UI.lua"):match("local TABS = ES%.Localize%(%b{}")
  local n = 0
  for _, field in ipairs({ "label", "desc" }) do
    for key in text:gmatch(field .. ' = "([^"]+)"') do
      n = n + 1
      if key ~= "Merchant's Favor" then
        expect(ReadFile("Locales/enUS.lua"):find('["' .. key .. '"]', 1, true), "sin traducir: %s", key)
      end
    end
  end
  expect(n >= 20, "solo %d textos", n)
end)

-- (openspec gold-tab-icon; Bruno 29-12: Mi oro y Ganar dinero se confundían, las dos con monedas)
test("pestañas: cada una con su icono, y Mi oro sin monedas, igual en las novedades", function()
  local seen = {}
  for _, t in ipairs(ES.TABS) do
    expect(t.icon and not seen[t.icon], "%s lleva el icono de %s", t.key, tostring(seen[t.icon]))
    seen[t.icon] = t.key
    if t.key == "gold" then
      expect(not t.icon:find("Coin"), "Mi oro, otra vez con monedas")
      local found
      for _, v in ipairs(ES.WHATS_NEW) do
        for _, item in ipairs(type(v) == "table" and (v.items or v) or {}) do
          if type(item) == "table" and (item.title == "Nueva pestaña: Mi oro" or item.title == ES.L["Nueva pestaña: Mi oro"]) then found = item.icon end
        end
      end
      expect_eq(found, t.icon, "el de las novedades")
    end
  end
end)
