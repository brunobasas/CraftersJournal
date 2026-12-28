local _, ES = ...
local L = ES.L

-- Pestaña "Lista de compra": las listas que has añadido (Shopping.lua), una sección
-- por cada una, con su progreso. Con la AH abierta, clic en un material (o "Comprar
-- siguiente") abre su compra de Blizzard con la cantidad puesta; confirmas tú.

local GREEN, GREY, ORANGE = "|cff40ff40", "|cff999999", "|cffff9933"

-- « + 2 sin precio» detrás de «te falta ~X» si hay materiales sin precio (no cuentan en X)
local function NoPriceText(t)
  local n = t and t.noPrice or 0
  return n > 0 and (ORANGE .. string.format(L[" + %d sin precio"], n) .. "|r") or ""
end

local selected -- el material cuya compra se abrió el último

-- (max: hasta cuánto pagar, solo lo del lote de Ganar dinero: Earn.PayUpTo)
local function Buy(itemID, left, unit, max)
  if not (itemID and ES:IsAuctionHouseOpen()) then return end
  selected = itemID
  ES:OpenAuctionBuy(itemID, left, unit, max)
  ES:RenderShopping()
end

function ES:ShoppingBuyNext()
  local itemID, left, unit, max = ES.Shopping.NextToBuy(ES.Shopping.Status(), selected)
  Buy(itemID, left, unit, max)
  return itemID
end

local KIND_ICON = {
  route = "Interface\\Icons\\Trade_BlackSmithing",
  money = "Interface\\Icons\\INV_Misc_Coin_02",
  calc = "Interface\\Icons\\INV_Misc_Note_02",
  favor = "Interface\\Icons\\INV_Misc_Coin_17", -- (pestaña Merchant's Favor)
  items = "Interface\\Icons\\INV_Misc_Bag_08",
}

---------------------------------------------------------------------------
-- Añadir un objeto cualquiera (openspec shopping-any-item): escribir su nombre, con la
-- cantidad delante si se quiere («5 bronze tube»), arrastrarlo a la casilla o, con la
-- casilla activa, Mayús+clic en su enlace
---------------------------------------------------------------------------
local linkHooked

local function CreateAdd(page, head)
  local box = CreateFrame("EditBox", nil, head, "InputBoxTemplate")
  page.add = box
  box:SetSize(256, 22)
  box:SetPoint("BOTTOMRIGHT", -14, 9)
  box:SetAutoFocus(false)
  local hint = ES.UI.Label(box, string.format(L["Añadir objeto, p. ej. 5 %s"], ES:DataItemName(4371) or ""), "GameFontDisableSmall")
  hint:SetPoint("LEFT", 4, 0)
  hint:SetPoint("RIGHT", -4, 0)
  hint:SetJustifyH("LEFT")
  hint:SetWordWrap(false)

  local list = CreateFrame("Frame", nil, page, "BackdropTemplate")
  page.addResults = list
  list:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 4, -2)
  list:SetWidth(300)
  list:SetFrameStrata("TOOLTIP")
  list:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  list:SetBackdropColor(0.045, 0.042, 0.037, 0.995)
  list:SetBackdropBorderColor(0.48, 0.40, 0.27, 1)
  list:Hide()
  list.rows = {}

  local function Pick(itemID, qty)
    box:SetText("")
    hint:Show()
    list:Hide()
    ES.Shopping.AddItem(itemID, qty)
    ES:RenderShopping()
  end

  local function Row(i)
    local row = list.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, list)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", 5, -5 - (i - 1) * 22)
    row:SetPoint("TOPRIGHT", -5, -5 - (i - 1) * 22)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 4, 0)
    row.text = ES.UI.Label(row, "", "GameFontHighlight")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self) if self.itemID then Pick(self.itemID, self.qty) end end)
    list.rows[i] = row
    return row
  end

  local function Refresh()
    local text = box:GetText() or ""
    hint:SetShown(text == "")
    local found, qty, loading = ES.Shopping.Search(text)
    list.found = found and #found or 0
    if not found then list:Hide() return end
    for i, itemID in ipairs(found) do
      local row = Row(i)
      local name, texture = ES.UI.ItemLabel(itemID, L["Objeto "] .. itemID)
      row.itemID, row.qty = itemID, qty
      row.icon:SetTexture(texture or 134400)
      row.text:SetText((qty > 1 and (qty .. "× ") or "") .. (name or ""))
      row:Show()
    end
    if #found == 0 then
      local row = Row(1)
      row.itemID = nil
      row.icon:SetTexture(nil)
      row.text:SetText(GREY .. (loading and L["Buscando nombres…"] or L["Sin resultados"]) .. "|r")
      row:Show()
    end
    local shown = math.max(1, #found)
    for i = shown + 1, #list.rows do list.rows[i]:Hide() end
    list:SetHeight(10 + shown * 22)
    list:Show()
  end
  page.addRefresh = Refresh

  local function Active() return box:HasFocus() == true and page:IsVisible() end
  box:SetScript("OnTextChanged", Refresh)
  box:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() list:Hide() end)
  box:SetScript("OnEnterPressed", function(self)
    local first = list.rows[1]
    if list:IsShown() and first and first.itemID then Pick(first.itemID, first.qty) else self:ClearFocus() end
  end)
  -- (los nombres se preparan al pulsar en la casilla, no con la primera letra)
  box:SetScript("OnEditFocusGained", function()
    ES.Shopping.LoadNames(Active, function()
      -- (con el ratón encima no se mueven: ibas a pulsar uno)
      if list:IsShown() and not (list.found > 0 and list:IsMouseOver()) then Refresh() end
    end)
  end)
  box:SetScript("OnEditFocusLost", function()
    C_Timer.After(0.2, function() if box:HasFocus() ~= true then list:Hide() end end)
  end)
  box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(L["Escribe su nombre, con la cantidad delante si quieres. También puedes arrastrarlo desde las bolsas o hacer Mayús+clic en su enlace."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  box:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Soltar un objeto en la casilla, o su enlace: con la cantidad que ya estuviera escrita
  function page.addLinked(itemID)
    if itemID then Pick(itemID, tonumber((box:GetText() or ""):match("^%s*(%d+)"))) end
  end
  local function Drop()
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" then return end
    ClearCursor()
    page.addLinked(itemID)
  end
  box:SetScript("OnReceiveDrag", Drop)
  box:SetScript("OnMouseDown", Drop)
  if not linkHooked and hooksecurefunc and HandleModifiedItemClick then
    linkHooked = true
    hooksecurefunc("HandleModifiedItemClick", function(link)
      local p = ES.shoppingPage
      if not (p and p:IsVisible() and p.add:HasFocus() == true and IsShiftKeyDown()) then return end
      p.addLinked(tonumber(type(link) == "string" and link:match("item:(%d+)")))
    end)
  end
end

function ES:CreateShoppingPage(page)
  local Label = ES.UI.Label
  local head = ES.UI.CardHead(page, 70) -- (fondo y colores de Subir profesiones)
  local icon = head:CreateTexture(nil, "ARTWORK")
  icon:SetSize(44, 44)
  icon:SetPoint("LEFT", 12, 0)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local name = Label(head, L["Lista de compra"], "GameFontNormalHuge")
  name:SetPoint("LEFT", icon, "RIGHT", 12, 0)
  name:SetTextColor(0.96, 0.79, 0.25)
  CreateAdd(page, head)

  page.nextButton = CreateFrame("Button", nil, head, "UIPanelButtonTemplate")
  page.nextButton:SetSize(170, 24)
  page.nextButton:SetPoint("TOPRIGHT", -12, -9)
  page.nextButton:SetText(L["Comprar siguiente"])
  page.nextButton:SetMotionScriptsWhileDisabled(true)
  page.nextButton:SetScript("OnClick", function() ES:ShoppingBuyNext() end)
  page.nextButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(L["Comprar siguiente"], 1, 1, 1)
    local itemID, left = ES.Shopping.NextToBuy(ES.Shopping.Status(), selected)
    if itemID then
      GameTooltip:AddLine(string.format("%d× %s", left, (ES.UI.ItemLabel(itemID, L["Objeto "] .. itemID))), 1, 0.82, 0)
    end
    GameTooltip:AddLine(L["Abre la compra de Blizzard con la cantidad puesta (solo las baratas). Confírmala con su botón Comprar ahora y vuelve a pulsar este para el siguiente."], 0.8, 0.8, 0.8, true)
    if not ES:IsAuctionHouseOpen() then GameTooltip:AddLine(L["Abre la Casa de Subastas para comprar."], 1, 0.6, 0.2, true) end
    GameTooltip:Show()
  end)
  page.nextButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Progreso de toda la lista
  local strip = CreateFrame("Frame", nil, page)
  strip:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 4, -6)
  strip:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -4, -6)
  strip:SetHeight(46)
  page.progressText = Label(strip, "", "GameFontHighlight")
  page.progressText:SetPoint("TOPLEFT", 6, -2)
  page.bar = CreateFrame("StatusBar", nil, strip)
  page.bar:SetPoint("TOPLEFT", 6, -22)
  page.bar:SetPoint("RIGHT", -6, 0)
  page.bar:SetHeight(10)
  page.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  page.bar:SetStatusBarColor(0.25, 0.8, 0.25)
  page.bar:SetMinMaxValues(0, 1)
  local barBg = page.bar:CreateTexture(nil, "BACKGROUND")
  barBg:SetAllPoints()
  barBg:SetColorTexture(0, 0, 0, 0.5)
  page.status = Label(page, "", "GameFontHighlightSmall")
  page.status:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 2, -2)
  page.status:SetPoint("RIGHT", strip, "RIGHT", 0, 0)
  page.status:SetJustifyH("LEFT")
  page.status:SetWordWrap(true) -- (hasta dos líneas: en ruso no cabe en una)
  if page.status.SetMaxLines then page.status:SetMaxLines(2) end

  local list = ES.UI.ListPanel(page, head, 78)
  local scroll = ES.UI.WheelScroll(list)
  scroll:SetPoint("TOPLEFT", 8, -8)
  scroll:SetPoint("BOTTOMRIGHT", -8, 8)
  page.content = CreateFrame("Frame", nil, scroll)
  page.content:SetSize(ES.UI.LIST_WIDTH, 1)
  page.wide = true -- (las filas, al ancho de la ventana: ES.UI.ListWidth)
  page.fit = function() ES:RenderShopping() end
  scroll:SetScrollChild(page.content)
  page.rows = {}
  page.empty = Label(page.content, "", "GameFontDisable")
  page.empty:SetPoint("TOP", 0, -30)
  page.empty:SetWidth(600)

  -- Repintar: nombres que llegan, compras (la contabilidad las apunta al cambiar el
  -- dinero), resultados de la AH (cuántas baratas hay) y abrir o cerrar la AH
  for _, e in ipairs({ "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY", "COMMODITY_SEARCH_RESULTS_UPDATED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
    ES.SafeRegister(page, e)
  end
  ES.SafeRegister(page, "BAG_UPDATE_DELAYED") -- (la lista del tramo cuenta lo que llevas)
  page:SetScript("OnEvent", function(self, event, itemID)
    -- (sin verse, nada: al abrirse se pinta entera, OnShow)
    if not self:IsVisible() then return end
    if event == "GET_ITEM_INFO_RECEIVED" and not ES.UI.WaitingForItem(self, itemID) then return end
    if self.refreshQueued then return end
    self.refreshQueued = true
    C_Timer.After(0.3, function()
      self.refreshQueued = false
      if self:IsVisible() then ES:RenderShopping() end
    end)
  end)
  page:SetScript("OnShow", function() ES:RenderShopping() end)
  -- El aviso de tramo nuevo se queda mientras miras la lista y se va al cerrarla
  page:SetScript("OnHide", function(self)
    for _, list in ipairs(self.freshPhases or {}) do ES.Shopping.SeePhase(list) end
    self.freshPhases = nil
    self.add:SetText("")
    self.add:ClearFocus()
    self.addResults:Hide()
    ES.Shopping.DropNameIndex()
  end)
  self.shoppingPage = page
end

-- Filas de la lista (las mismas en la pestaña y en el panel pequeño de la AH)
local function BuildLines(st, ahOpen)
  local Signed = ES.UI.Signed
  local lines, fresh = {}, {} -- (fresh: listas con tramo nuevo, Shopping.NewPhase)
  for _, s in ipairs(st.lists) do
    local list = s.list
    -- Quitar la lista entera: la ✕ de su fila de total (pestaña) y la de su título
    -- (panel pequeño de la AH, que no enseña los totales: allí no había forma de
    -- quitar una lista vieja, CurseForge). La de una ruta empezada solo se esconde
    local remove, removeTip
    if list.batch then
      -- El lote empezado: su lista se va al dejarlo (como «Dejar lote» de Ganar dinero)
      remove = function() ES.Earn.StopBatch() end
      removeTip = L["Dejar el lote: su lista sale de aquí y Ganar dinero vuelve a enseñar el lote de hoy."]
    elseif list.live then
      remove = function()
        ES.Shopping.SetRouteListHidden(list.key, true)
        ES:Print(string.format(L["%s: quitada de la Lista de compra. Tu ruta sigue empezada; vuelve a ponerla desde la vista Materiales de la ruta."], list.title))
        ES:RenderShopping()
        if ES.RefreshProfessionPages then ES:RefreshProfessionPages() end
      end
      removeTip = L["Quitar la lista de esta ruta. La ruta sigue empezada; se vuelve a poner desde su vista Materiales."]
    else
      remove = function() ES.Shopping.Remove(list) ES:RenderShopping() end
      removeTip = L["Quitar esta lista. No cambia nada de lo que has comprado."]
    end
    -- (las listas guardadas antes llevan "(1 → 225)": la flecha no está en la fuente de WoW)
    local title = list.kind == "items" and L["Objetos sueltos"] or list.title or "" -- (en el idioma de ahora)
    lines[#lines + 1] = { section = title:gsub(" \226\134\146 ", " - "), -- (U+2192, la flecha)
      onRemove = remove, removeTip = removeTip }
    if list.live and not list.batch then -- (el lote de Ganar dinero no tiene modo ni tramos)
      -- Tramo nuevo: la lista ha cambiado sola al subir de tramo; se dice aquí, arriba,
      -- hasta que la ves (Shopping.NewPhase)
      if ES.Shopping.NewPhase(list) then
        fresh[#fresh + 1] = list
        local ph = list.phase
        lines[#lines + 1] = { total = true, newPhase = true, icon = "Interface\\Icons\\INV_Misc_Note_05",
          title = GREEN .. string.format(ph.trip and L["Viaje nuevo %d-%d: materiales nuevos"] or L["Tramo nuevo %d-%d: materiales nuevos"],
            ph.from, ph.batchTo or ph.to) .. "|r",
          sub = L["Has subido de tramo y la lista ha cambiado sola: lo del tramo anterior ya no hace falta."] }
      end
      -- El modo de compra, también aquí (antes solo en la vista Materiales de la ruta, y
      -- costaba encontrarlo: "no hay botón para fijar la ruta, sigue añadiendo
      -- ingredientes"). Lo mismo que esa fila y que la pestaña del asistente
      local ACT = "|cff80c0ff"
      local title = list.whole and L["Compras: la ruta entera"]
        or list.phase and list.phase.trip and L["Compras: por viajes"] or L["Compras: por tramos"]
      local sub = ACT .. (list.whole and L["Pulsa para cambiar a solo este tramo"] or L["Pulsa para cambiar a la ruta entera"])
        .. "|r" .. ES.SEP .. L["igual en el asistente y en la vista Materiales"]
      lines[#lines + 1] = { total = true, modeLine = true, icon = "Interface\\Icons\\INV_Misc_Note_01", title = title, sub = sub,
        tooltip = ES.UI.BuyModeTooltip, onClick = function() ES:SetBuyMode(list.key, list.whole and true or false) end }
    end
    for _, e in ipairs(s.items) do
      local it = e.it
      local name, texture = ES.UI.ItemLabel(it.itemID, L["Objeto "] .. it.itemID)
      -- (lo que falta de la AH, al precio del último escaneo si es más nuevo que la lista:
      -- e.unit, Shopping.CurrentUnit; en naranja si lo barato de la lista ya no está)
      local unit = e.unit or it.unit or 0
      local where = it.source == "ah" and string.format(L["AH ~%s/u"], ES.Money(math.floor(unit + 0.5))) or string.format(L["vendedor %s/u"], ES.Money(it.unit or 0))
      if it.source == "ah" and e.stale then where = ORANGE .. where .. "|r" end
      -- (sin precio en la lista ni en el último escaneo: «AH · sin precio», no «AH ~0c/u»)
      if e.noPrice then where = ORANGE .. L["AH"] .. ES.SEP .. L["sin precio"] .. "|r" end
      local line = { icon = texture or 134400, item = it.itemID, current = it.itemID == selected and e.left > 0,
        source = it.source == "vendor" and "vendor" or "ah" }
      -- (la lista de una ruta empezada se calcula sola: no se quitan materiales a mano)
      if not list.live then
        line.onSkip = function() ES.Shopping.RemoveItem(list, it.itemID) ES:RenderShopping() end
        line.skipTitle, line.skipTip = L["Quitar de la lista"], L["Quita este material de la lista: ya no se compra."]
      end
      -- (objetos sueltos: su cantidad se cambia en la fila)
      if list.kind == "items" then
        line.onStep = function(delta) ES.Shopping.StepItem(it, delta) ES:RenderShopping() end
        line.stepTexts = { more = L["Comprar más"], less = L["Comprar menos"], tip = L["Con Mayús, de 5 en 5."] }
      end
      -- Tramo: lo que cuenta es lo que llevas; en las guardadas, lo comprado desde que la añadiste
      -- (todas las listas cuentan lo que llevas; las de ruta, también lo ya convertido:
      -- 108 Lesser Magic Essence valen como 36 Greater)
      -- (y lo comprado en la AH que sigue en el correo: cuenta, pero no está en las bolsas)
      local have = string.format(L["tienes %d de %d"], e.bought, it.need)
      local progress = have
        .. (e.converted and (" " .. string.format(L["(%d de lo ya convertido)"], e.converted)) or "")
        .. (e.mail and (" " .. string.format(L["(%d en el correo)"], e.mail)) or "")
      -- De dónde sale lo que tienes (bolsas, intermedios ya hechos, correo): en el
      -- tooltip. En la fila de lo que falta, detrás del precio, no cabía (panel de la AH:
      -- "you have 172 of 500 (170 fro..." cortado, Discord)
      local function HaveLines()
        if not (e.converted or e.mail) then return end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format(L["Tienes %d de %d:"], e.bought, it.need), 1, 0.82, 0)
        local bags = e.bought - (e.converted or 0) - (e.mail or 0)
        if bags > 0 then GameTooltip:AddLine(string.format(L["%d en las bolsas"], bags), 1, 1, 1, true) end
        for _, c in ipairs(e.convertedFrom or {}) do
          local cname = ES.UI.ItemLabel(c.itemID, L["Objeto "] .. c.itemID)
          GameTooltip:AddLine(string.format(L["%d de tus %d× %s"], c.units, c.n, cname or ""), 1, 1, 1, true)
        end
        if e.mail then GameTooltip:AddLine(string.format(L["%d en el correo (comprado en la AH)"], e.mail), 1, 1, 1, true) end
      end
      line.tooltip = function(row)
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. it.itemID)
        HaveLines()
        GameTooltip:Show()
      end
      if e.left == 0 then
        line.title = GREY .. (name or "") .. "|r"
        line.sub = GREEN .. progress .. "|r"
        line.value = "|TInterface\\RaidFrame\\ReadyCheck-Ready:16|t"
      else
        line.title = string.format("%d× %s", e.left, name or "")
        line.sub = where .. (e.bought > 0 and (ES.SEP .. have) or "")
        -- Abierta su compra: cuántas hay baratas ahora
        local t = it.source == "ah" and it.itemID == selected and ES.CommodityTiers and ES:CommodityTiers(it.itemID, it.unit)
        if t and t.next and t.cheap < e.left then
          line.sub = line.sub .. ES.SEP .. ORANGE .. string.format(L["solo %d baratas; luego %s/u"], t.cheap, ES.Money(t.next)) .. "|r"
        end
        line.stale, line.unit = e.stale, unit -- (pruebas)
        line.value = e.noPrice and (ORANGE .. "?|r") or Signed(e.left * unit)
        line.noPrice = e.noPrice -- (pruebas)
        if it.source == "ah" then
          line.onClick = function() Buy(it.itemID, e.left, it.unit, it.max) end
          line.payUpTo = it.max -- (pruebas)
          line.tooltip = function(row)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. it.itemID)
            HaveLines()
            -- (lote de Ganar dinero: por encima de esto la línea ya no llega al mínimo)
            if it.max then
              GameTooltip:AddLine(string.format(L["Paga hasta %s/u"], ES.Money(it.max)), 1, 0.82, 0)
            end
            -- (el precio de la fila es el del último escaneo, no el de cuando se hizo la lista)
            if e.repriced and it.unit and not e.stale and math.floor(unit + 0.5) ~= math.floor((it.unit or 0) + 0.5) then
              GameTooltip:AddLine(" ")
              GameTooltip:AddLine(string.format(L["Precio de tu último escaneo. Cuando se hizo la lista: %s/u."],
                ES.Money(math.floor((it.unit or 0) + 0.5))), 0.8, 0.8, 0.8, true)
            end
            if e.stale then
              GameTooltip:AddLine(" ")
              GameTooltip:AddLine(string.format(list.live and not list.batch
                and L["Precio de la ruta: %s/u. Con tu último escaneo, los %d que faltan salen a ~%s/u (%s más): lo barato ya no está."]
                or L["Precio de la lista: %s/u. Con tu último escaneo, los %d que faltan salen a ~%s/u (%s más): lo barato ya no está."],
                ES.Money(math.floor((it.unit or 0) + 0.5)), e.left, ES.Money(math.floor(e.stale + 0.5)),
                ES.Money(math.floor((e.stale - (it.unit or 0)) * e.left + 0.5))), 1, 0.6, 0.2, true)
              if list.live and not list.batch then
                GameTooltip:AddLine(L["Pulsa Actualizar precios en la ruta para rehacerla con los precios de ahora."], 1, 0.6, 0.2, true)
              end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ahOpen and L["Clic: abrir su compra en la AH con la cantidad puesta."] or L["Abre la Casa de Subastas para comprar."], 0.5, 0.8, 1, true)
            GameTooltip:Show()
          end
        end
      end
      lines[#lines + 1] = line
    end
    if list.batch then
      -- El lote empezado: lo que falta para las fabricaciones que quedan
      lines[#lines + 1] = { total = true, icon = KIND_ICON.money,
        title = string.format(L["%d de %d listos"], s.done, s.total),
        sub = s.done == s.total and (GREEN .. L["Tienes lo que queda del lote."] .. "|r")
          or L["Lo que falta para las fabricaciones que quedan del lote, con lo que llevas."],
        value = s.cost > 0 and Signed(s.cost) or "",
        onSkip = remove, skipTitle = L["Dejar lote"], skipTip = removeTip }
    elseif list.live then
      -- Ruta empezada: se va sola al acabar la ruta (el modo, en su fila de arriba). Su
      -- ✕ la quita sin dejar la ruta (si no, no había forma de quitarla); vuelve desde
      -- la vista Materiales de la ruta. El panel pequeño de la AH no enseña los totales
      local sub
      if list.whole then
        sub = s.done == s.total and (GREEN .. L["Tienes todo lo que queda de ruta."] .. "|r")
          or L["Todo lo que queda de ruta, de una vez."]
      elseif list.phase and list.phase.trip then
        -- Por viajes (Planner.Phase): hasta dónde y por qué
        sub = s.done == s.total and (GREEN .. L["Tienes lo de este viaje. Al acabarlo sale el siguiente."] .. "|r")
          or string.format(L["Por viajes, hasta %d: %s está lejos de la AH y así no hay que volver a la ciudad a mitad. Al acabarlo sale el siguiente."],
            list.phase.batchTo or list.phase.to, ES.TripTrainerName and ES.TripTrainerName(list.phase) or "?")
      else
        sub = s.done == s.total and (GREEN .. L["Tienes lo de este tramo. Al acabarlo sale el siguiente."] .. "|r")
          or L["Solo este tramo, con un margen por si los puntos tardan en subir. Al acabarlo sale el siguiente."]
      end
      lines[#lines + 1] = { total = true, icon = KIND_ICON.route,
        title = string.format(L["%d de %d listos"], s.done, s.total), sub = sub,
        value = s.cost > 0 and Signed(s.cost) or "",
        onSkip = remove, skipTitle = L["Quitar de la lista"], skipTip = removeTip }
    elseif list.kind == "items" and s.total == 1 then
      -- (un solo objeto suelto: su fila ya lo dice todo)
    else
    lines[#lines + 1] = { total = true, icon = KIND_ICON[list.kind],
      title = string.format(L["%d de %d listos"], s.done, s.total),
      sub = s.done == s.total and (GREEN .. L["Ya lo tienes todo: quítala con la |TInterface/Buttons/UI-GroupLoot-Pass-Up:0|t."] .. "|r")
        or L["Cuenta lo que llevas en las bolsas."],
      -- (la ✕ de la fila del total quita la lista entera)
      value = s.cost > 0 and Signed(s.cost) or "",
      onSkip = remove, skipTitle = L["Quitar de la lista"], skipTip = removeTip }
    end
  end
  return lines, fresh
end

local RenderMini -- (panel pequeño junto a la AH, abajo)

function ES:RenderShopping()
  local st = ES.Shopping.Status()
  local ahOpen = ES:IsAuctionHouseOpen()
  local lines, fresh = BuildLines(st, ahOpen)
  RenderMini(st, lines, ahOpen)
  local page = self.shoppingPage
  if not page or not page:IsVisible() then return end
  page.freshPhases = fresh -- (vistas: al cerrar la página dejan de ser nuevas, OnHide)

  page.progressText:SetText(st.total > 0 and (string.format(L["%d de %d materiales comprados · te falta ~%s"], st.done, st.total, ES.Money(st.cost))
    .. NoPriceText(st)) or "")
  page.bar:SetShown(st.total > 0)
  page.progress = st.total > 0 and st.done / st.total or 0
  page.bar:SetValue(page.progress)
  local nextID = ES.Shopping.NextToBuy(st, selected)
  page.nextButton:SetEnabled(ahOpen and nextID ~= nil)
  page.status:SetText(ahOpen and (GREY .. L["Clic en un material de la AH: abre su compra con la cantidad puesta (solo las baratas). Confirmas tú con Comprar ahora.|r"])
    or (ORANGE .. L["Abre la Casa de Subastas para comprar desde aquí.|r"]))
  page.empty:SetText(#lines == 0 and L["La lista está vacía. Añade materiales con el botón \"Añadir a la lista de compra\" de una ruta (vista Materiales), de Ganar dinero o de la calculadora."] or "")
  page.lines = lines -- (pruebas)
  ES.UI.RenderLines(page, lines)
end

-- Añadir y avisar (lo usan los botones de cada fuente): chat, el sonido de las
-- monedas y la pestaña Lista de compra brilla, como cuando la lista cambia sola
function ES:AddToShopping(kind, title, items, opts)
  local list = ES.Shopping.Add(kind, title, items, opts)
  if list then
    ES:Print(string.format(L["Añadido a la lista de compra: %s (%d materiales)."], title, #list.items))
    ES:FlashTab("shopping", true)
  else
    ES:Print(L["No hay nada que comprar: ya tienes todos los materiales."])
  end
  ES:RenderShopping()
  return list
end

---------------------------------------------------------------------------
-- Panel pequeño junto a la AH: la misma lista, para comprar sin la ventana grande
---------------------------------------------------------------------------
local MINI_W, MINI_H, MINI_ROW, MINI_SECTION = 324, 440, 38, 20
local mini

-- Junto a la AH la lista para comprar con un clic: sin totales ni ✕ por material (eso,
-- en la pestaña Lista de compra, "Ver completa"), pero con la ✕ de cada lista en su
-- título. Las filas, de lado a lado del panel
local MINI_ROW_W = MINI_W - 20

local function MiniRow(parent)
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(MINI_ROW_W, MINI_ROW)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  local hl = row:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 0.82, 0.25, 0.10)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 4, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
  row.value:SetJustifyH("RIGHT")
  row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 5, 0)
  row.title:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
  row.title:SetJustifyH("LEFT")
  row.title:SetWordWrap(false)
  row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 5, -2)
  row.sub:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  row.sub:SetJustifyH("LEFT")
  row.sub:SetWordWrap(false)
  row.sub:SetTextColor(0.75, 0.72, 0.65)
  -- ✕ en el título de cada lista: quitarla desde aquí (line.onRemove, BuildLines)
  row.remove = CreateFrame("Button", nil, row)
  row.remove:SetSize(14, 14)
  row.remove:SetPoint("RIGHT", -4, 0)
  row.remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
  row.remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
  row.remove:SetPushedTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Down")
  row.remove:SetScript("OnClick", function() if row.line and row.line.onRemove then row.line.onRemove() end end)
  row.remove:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["Quitar de la lista"])
    if row.line and row.line.removeTip then GameTooltip:AddLine(row.line.removeTip, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
  end)
  row.remove:SetScript("OnLeave", function() GameTooltip:Hide() end)
  row.remove:Hide()
  row.section = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.section:SetPoint("LEFT", 2, 0)
  row.section:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
  row.section:SetJustifyH("LEFT")
  row.section:SetWordWrap(false)
  row:SetScript("OnClick", function(self) if self.line and self.line.onClick then self.line.onClick() end end)
  row:SetScript("OnEnter", function(self) if self.line and self.line.tooltip then self.line.tooltip(self) end end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return row
end

local MINI_TOP, MINI_BOTTOM = 76, 42 -- alto de la cabecera (título, subtítulo, barra) y de los botones

local function CreateMini(ahFrame)
  -- El mismo aspecto que las ventanas de vender junto al vendedor y la AH
  -- (VendorUI.lua, AuctionSellUI.lua): fondo, borde, "Crafter's Journal" y subtítulo
  local p = CreateFrame("Frame", "CraftersJournalShoppingMini", ahFrame, "BackdropTemplate")
  p:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  local G = ES.UI.BROWN.group
  p:SetBackdropColor(G[1], G[2], G[3], 0.99)
  p:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  p:SetSize(MINI_W, MINI_H)
  p:SetPoint("TOPLEFT", ahFrame, "TOPRIGHT", 2, -12)
  p:SetFrameStrata(ahFrame:GetFrameStrata())
  if p.SetClampedToScreen then p:SetClampedToScreen(true) end
  p:EnableMouse(true)

  local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText("Crafter's Journal")
  local sub = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
  sub:SetText(L["Lista de compra:"])
  local close = CreateFrame("Button", nil, p, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function()
    -- (cerrada hasta la próxima vez que abras la AH; antes se quedaba cerrada siempre)
    ES.shopMiniClosed = true
    p:Hide()
  end)
  ES:OptionsGear(p, close, "noAuctionWindows") -- (menú para quitar esta ventana)

  p.progressText = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  p.progressText:SetPoint("TOPLEFT", 12, -44)
  p.progressText:SetPoint("RIGHT", -12, 0)
  p.progressText:SetJustifyH("LEFT")
  p.bar = CreateFrame("StatusBar", nil, p)
  p.bar:SetPoint("TOPLEFT", 12, -60)
  p.bar:SetPoint("RIGHT", -12, 0)
  p.bar:SetHeight(6)
  p.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  p.bar:SetStatusBarColor(0.25, 0.8, 0.25)
  p.bar:SetMinMaxValues(0, 1)
  local barBg = p.bar:CreateTexture(nil, "BACKGROUND")
  barBg:SetAllPoints()
  barBg:SetColorTexture(0, 0, 0, 0.5)

  local scroll = ES.UI.WheelScroll(p)
  scroll:SetPoint("TOPLEFT", 10, -MINI_TOP)
  scroll:SetPoint("BOTTOMRIGHT", -10, MINI_BOTTOM)
  p.content = CreateFrame("Frame", nil, scroll)
  p.content:SetSize(MINI_ROW_W, 1)
  scroll:SetScrollChild(p.content)
  p.rows = {}
  p.empty = p.content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  p.empty:SetPoint("TOP", 0, -20)
  p.empty:SetWidth(MINI_W - 60)

  -- Para quitar listas o ver el resto: la pestaña Lista de compra
  local full = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  full:SetSize(MINI_W - 20, 24)
  full:SetPoint("BOTTOM", 0, 10)
  full:SetText(L["Ver completa"])
  full:SetScript("OnClick", function() ES:OpenShoppingAtAuction(ahFrame) end)

  -- Repintar: compras (la contabilidad las apunta al cambiar el dinero), resultados
  -- de la AH (cuántas baratas hay) y nombres que llegan
  for _, e in ipairs({ "PLAYER_MONEY", "COMMODITY_SEARCH_RESULTS_UPDATED", "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED" }) do
    ES.SafeRegister(p, e)
  end
  p:SetScript("OnEvent", function(self)
    if not self:IsShown() or self.refreshQueued then return end
    self.refreshQueued = true
    C_Timer.After(0.3, function()
      self.refreshQueued = false
      ES:RenderShopping()
    end)
  end)
  p:SetScript("OnShow", function() ES:RenderShopping() end)
  return p
end

RenderMini = function(st, lines, ahOpen)
  if not mini then return end
  -- Con la AH abierta y algo por comprar, sale (p. ej. si añades materiales con la AH
  -- abierta), salvo que lo cerraras o la ventana grande esté a su lado
  local main = CraftersJournalMainFrame
  if not mini:IsShown() and ahOpen and not ES.shopMiniClosed and not (main and main:IsShown())
    and ES:AuctionWindowsOn() and ES.Shopping.HasPending(st) then
    ES:PlaceShoppingMini()
    mini:Show()
  end
  if not mini:IsShown() then return end
  -- Junto a la AH, solo lo que se compra en la AH (lo del vendedor sale en la ventana
  -- del vendedor, VendorUI.lua): la barra y el "N de M" cuentan solo eso
  local ah = st.bySource and st.bySource.ah or st
  mini.progressText:SetText(ah.total > 0 and (string.format(L["%d de %d materiales comprados · te falta ~%s"], ah.done, ah.total, ES.Money(ah.cost))
    .. NoPriceText(ah)) or "")
  mini.bar:SetShown(ah.total > 0)
  mini.progress = ah.total > 0 and ah.done / ah.total or 0
  mini.bar:SetValue(mini.progress)
  -- Sin las filas de total de cada lista ("0 de 3 listos", con su ✕: eso, en la
  -- pestaña), sin las de vendedor y sin el título de una lista que se queda vacía
  local shown, section, vendorOnly = {}, nil, false
  for _, line in ipairs(lines) do
    if line.section then
      section = line
    elseif line.source == "vendor" and not line.total then
      vendorOnly = true -- (lo hay, pero se compra al vendedor)
    elseif not line.total then
      if section then shown[#shown + 1] = section section = nil end
      shown[#shown + 1] = line
    end
  end
  lines = shown
  -- Sin nada de la AH: si lo que queda es de vendedor, no está vacía (antes lo decía)
  mini.empty:SetText(#lines > 0 and ""
    or vendorOnly and L["Nada que comprar en la AH. Lo de tu lista que vende un vendedor sale en su ventana al abrirlo."]
    or L["La lista está vacía. Añade materiales con \"Añadir a la lista de compra\" en Ganar dinero, la calculadora o la vista Materiales de una ruta."])
  local y = 0
  for i, line in ipairs(lines) do
    local row = mini.rows[i] or MiniRow(mini.content)
    mini.rows[i] = row
    row.line = line
    local isSection = line.section ~= nil
    local h = isSection and MINI_SECTION or MINI_ROW
    row:SetHeight(h)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -y)
    row.section:SetText(isSection and ("|cffffd100" .. line.section .. "|r") or "")
    row.remove:SetShown(isSection and line.onRemove ~= nil)
    row.icon:SetShown(not isSection and line.icon ~= nil)
    if line.icon then row.icon:SetTexture(line.icon) end
    row.title:SetText(not isSection and line.title or "")
    row.sub:SetText(not isSection and line.sub or "")
    row.value:SetText(not isSection and line.value or "")
    -- (los mismos tonos que las filas de la ruta: total, actual y normal)
    local R = ES.UI.BROWN.row
    if line.total then row.bg:SetColorTexture(0.20, 0.14, 0.06, 0.95)
    elseif line.current then row.bg:SetColorTexture(0.30, 0.23, 0.08, 0.96)
    elseif isSection then row.bg:SetColorTexture(0, 0, 0, 0)
    else row.bg:SetColorTexture(R[1], R[2], R[3], R[4]) end
    y = y + h + 2
    row:Show()
  end
  for i = #lines + 1, #mini.rows do mini.rows[i]:Hide() end
  mini.content:SetHeight(math.max(1, y))
  -- Tan alto como su contenido (como las ventanas de vender), hasta MINI_H con scroll y
  -- sin bajar de la AH, donde van las pestañas (Sell.MaxHeight, AuctionSellUI.lua)
  mini:SetHeight(math.min(MINI_H, ES.AuctionSell.MaxHeight(AuctionHouseFrame or AuctionFrame), MINI_TOP + math.max(y, 30) + MINI_BOTTOM))
  -- Sin nada pendiente, fuera (salvo que lo abrieras tú con el botón de la AH)
  if not ES.shopMiniForced and not ES.Shopping.HasPending(st) then mini:Hide() end
end

-- ¿Queda algo por comprar en la lista de compra? (en la AH: lo que sale en su panel)
function ES.Shopping.HasPending(st)
  st = st or ES.Shopping.Status()
  local ah = st.bySource and st.bySource.ah or st
  return (ah.total or 0) > (ah.done or 0)
end

-- Dónde va el panel de la lista de compra junto a la AH: a la derecha de la ventana de
-- vender en la AH si se ve (AuctionSellUI.lua); si no, pegado a la AH
function ES:PlaceShoppingMini()
  if not mini then return end
  local ah = AuctionHouseFrame or AuctionFrame
  local sell = CraftersJournalAuctionSellPanel
  mini:ClearAllPoints()
  if sell and sell:IsShown() then
    mini:SetPoint("TOPLEFT", sell, "TOPRIGHT", 4, 0)
  elseif ah then
    mini:SetPoint("TOPLEFT", ah, "TOPRIGHT", 2, -12)
  end
end

-- Al abrir la AH: si tenías la ventana grande abierta, se queda (al lado de la AH) y no
-- sale el panel pequeño (dos listas a la vez sobran); antes se cerraba siempre y
-- perdías lo que estabas mirando. Si estaba cerrada, el panel pequeño (salvo que lo
-- cerraras)
function ES:SetupShoppingMini(ahFrame)
  if not mini then mini = CreateMini(ahFrame) end
  -- Cada vez que abres la AH sale si hay algo que comprar (la X lo cierra solo hasta
  -- la próxima: antes se quedaba cerrado para siempre y no volvía a salir)
  ES.shopMiniClosed, ES.shopMiniForced = nil, nil
  ES.db.shopMiniHidden = nil -- (lo de versiones anteriores)
  local main = CraftersJournalMainFrame
  if main and main:IsShown() then
    main:ClearAllPoints()
    main:SetPoint("TOPLEFT", ahFrame, "TOPRIGHT", 4, 0) -- (se queda dentro de la pantalla: SetClampedToScreen)
    ES:KeepTabsOnScreen() -- (con sus pestañas: si no, no hay forma de salir de la página)
    mini:Hide()
    ES:MiniOnMainHide() -- (y al cerrarla, con la AH abierta, sale el panel pequeño)
    return
  end
  ES:PlaceShoppingMini()
  -- (desactivada en las opciones, no sale sola: el botón de la AH la abre a mano)
  mini:SetShown(ES:AuctionWindowsOn() and ES.Shopping.HasPending())
  if mini:IsShown() then ES:WindowTip("shopping") end -- (la primera vez: se puede quitar en /cj opciones)
  ES:RenderShopping()
end

-- El botón sobre la AH: enseñar u ocultar el panel pequeño (a mano: sale aunque no
-- quede nada por comprar)
function ES:ToggleShoppingMini(ahFrame)
  if not mini then return self:SetupShoppingMini(ahFrame) end
  local show = not mini:IsShown()
  ES.shopMiniClosed = not show or nil
  ES.shopMiniForced = show or nil
  ES:PlaceShoppingMini()
  mini:SetShown(show)
  if show then ES:RenderShopping() end
end

-- "Ver completa": la pestaña grande al lado de la AH, en lugar del panel pequeño
-- (que vuelve al cerrar la ventana grande, con la AH aún abierta)
function ES:ShowFullShopping()
  if mini and mini:IsShown() then
    mini:Hide()
    self:MiniOnMainHide()
  end
end

-- Al cerrar la ventana grande con la AH abierta, vuelve el panel pequeño
function ES:MiniOnMainHide()
  local main = self:GetMainFrame()
  if not main.cjMiniHook then
    main.cjMiniHook = true
    main:HookScript("OnHide", function()
      if ES:IsAuctionHouseOpen() and mini and not ES.shopMiniClosed and ES:AuctionWindowsOn() and ES.Shopping.HasPending() then
        ES:PlaceShoppingMini()
        mini:Show()
        ES:RenderShopping()
      end
    end)
  end
end

ES.ShoppingMini = function() return mini end -- para pruebas
