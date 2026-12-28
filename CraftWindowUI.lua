local _, ES = ...
local L = ES.L

-- Al abrir la ventana de una profesión sale al lado una ventana (como las del vendedor
-- y la AH) con lo que la pestaña Ganar dinero propone fabricar de ESA profesión: las
-- líneas del lote de hoy y las de venta segura al vendedor, con las mismas cantidades
-- y beneficios (Earn:Ideas, una sola fuente). Clic en una fila: fabrica las que tocan
-- (ES:CraftRecipe, como en la pestaña y en los pasos de la ruta). Sin nada que
-- fabricar, dice que nada entra en el lote, tus mínimos y lo que también da beneficio
-- (craft-window-never-vanishes). Se quita en las opciones (ES.db.noCraftWindow, Options.lua) o
-- con su ✕ hasta la próxima vez que abras la profesión.

local Craft = {}
ES.CraftWindow = Craft

local ROW_H, MAX_ROWS = 34, 10
local WIDTH = 300
-- Separación del borde derecho de la ventana de la profesión: por ahí asoman sus
-- pestañas laterales (una por profesión) y, pegada, la ventana las tapaba
local SIDE_TABS_GAP = 44
local COST_W = 74 -- (como mínimo: con un beneficio más ancho, el nombre acaba antes)
local GREEN, GREY = "|cff40ff40", "|cff999999"

local panel

local function ProfFrame()
  if ProfessionsFrame and ProfessionsFrame:IsShown() then return ProfessionsFrame end
  if TradeSkillFrame and TradeSkillFrame:IsShown() then return TradeSkillFrame end
  return nil
end

-- ¿Está abierta la ventana de una profesión? (sin ella no hay nada que repintar)
function Craft.ProfessionOpen() return ProfFrame() ~= nil end

-- Qué profesión está abierta (su clave en ES.Data) o nil. Primero lo que dice el
-- juego (C_TradeSkillUI); si no, cuál de nuestras profesiones tiene más recetas en la
-- ventana (vale con cualquier versión de la API)
function Craft.OpenProfession()
  local T = C_TradeSkillUI
  if T and T.GetBaseProfessionInfo then
    local ok, info = pcall(T.GetBaseProfessionInfo)
    local line = ok and type(info) == "table" and (info.professionID or info.skillLineID)
    if line then
      for _, p in ipairs(ES.PROFESSIONS) do
        if ES.Data[p.key] and ES.Data[p.key].skillLine == line then return p.key end
      end
    end
  end
  if T and T.GetAllRecipeIDs then
    local ok, ids = pcall(T.GetAllRecipeIDs)
    if ok and type(ids) == "table" then
      local best, bestN
      for _, p in ipairs(ES.PROFESSIONS) do
        local recipes = ES.Data[p.key] and ES.Data[p.key].recipes or {}
        local n = 0
        for _, id in ipairs(ids) do if recipes[id] then n = n + 1 end end
        if n > 0 and (not bestN or n > bestN) then best, bestN = p.key, n end
      end
      return best
    end
  end
  return nil
end

-- Con un lote empezado (Earn.ActiveBatch), lo que falta de él en esa profesión: los
-- pasos de fabricar del asistente (ES:BatchLines: los intermedios y cada línea con su
-- «hechas»), los mismos que sigue el asistente. { { step = fila } }, o nil sin lote
function Craft:BatchList(profKey)
  local batch = ES.Earn and ES.Earn.ActiveBatch and ES.Earn.ActiveBatch()
  if not (batch and profKey and ES.BatchLines) then return nil end
  local list = {}
  local ok, lines = pcall(ES.BatchLines, ES)
  for _, line in ipairs(ok and lines or {}) do
    if line.stepRecipe and line.craftCount and not line.done and line.onClick then
      local _, key = ES:RecipeByID(line.stepRecipe)
      if key == profKey then list[#list + 1] = { step = line } end
    end
  end
  return list
end

-- Las líneas de Ganar dinero de esa profesión que hay que fabricar: { idea }. Con un
-- lote empezado, las suyas (Craft:BatchList)
function Craft:List(profKey)
  local list = {}
  if not (profKey and ES.Earn) then return list end
  local batchList = self:BatchList(profKey)
  if batchList then return batchList end
  local ok, res = pcall(ES.Earn.Ideas, ES.Earn)
  if not ok or not res then return list end
  for _, idea in ipairs(res.batch or {}) do
    if idea.profKey == profKey and (idea.crafts or 0) > 0 then list[#list + 1] = idea end
  end
  for _, idea in ipairs(res.vendor or {}) do
    if idea.profKey == profKey and (idea.crafts or 0) > 0 then list[#list + 1] = idea end
  end
  return list
end

-- Sin nada que fabricar de esa profesión (la 0.80.10 subió los mínimos y la ventana dejó de salir sin decir
-- por qué): lo que también da beneficio, { idea } o { small = idea }. Primero lo que llega a tus mínimos y no
-- entró en el lote; luego lo de «También dan beneficio». nil si no hay nada que decir: con un lote empezado
-- (ya no queda nada de él aquí), sin precios, sin recetas sabidas o con la profesión apagada
function Craft:Others(profKey)
  if not (profKey and ES.Earn) or ES.Earn.ActiveBatch() or not ES:CurrentScan() then return nil end
  local ok, res = pcall(ES.Earn.Ideas, ES.Earn)
  if not ok or not res or (res.knownBy and res.knownBy[profKey] or 0) == 0 then return nil end
  local list = {}
  for _, idea in ipairs(res.ideas or {}) do
    if idea.profKey == profKey and not idea.inBatch and not idea.sharedWith and (idea.crafts or 0) > 0 and ES.Earn.MeetsMin(idea) then
      list[#list + 1] = idea
    end
  end
  for _, idea in ipairs(res.small or {}) do
    if idea.profKey == profKey then list[#list + 1] = { small = idea } end
  end
  return list, res.minText
end

local function RowClick(self, button)
  if self.small then
    if button ~= "RightButton" then ES:ShowMainFrame("money") end -- (ahí están los mínimos y su +)
    return
  end
  if self.step then
    if button ~= "RightButton" then self.step.onClick(self) end
    return
  end
  local idea = self.idea
  if not idea then return end
  if button == "RightButton" then
    -- (como en la pestaña: las de venta al vendedor añaden sus materiales a la lista)
    if idea.shopping then
      local name = ES.UI.ItemLabel(idea.e.itemID, idea.e.recipe.name)
      local day = date and date("%d/%m") or ""
      ES:AddToShopping("money", string.format(L["Ganar dinero: %d× %s"], idea.crafts, name or idea.e.recipe.name), idea.shopping,
        { key = idea.e.id .. ":" .. day, minusBags = true })
    end
    return
  end
  ES:CraftRecipe(idea.e.id, idea.crafts)
end

local function RowEnter(self)
  if self.step then
    if self.step.tooltip then self.step.tooltip(self) end
    return
  end
  local idea = self.idea or self.small
  if not idea then return end
  if ES.UI.EarnTooltip then ES.UI.EarnTooltip(idea)(self) end
end

local function CreatePanel(parent)
  local f = CreateFrame("Frame", "CraftersJournalCraftPanel", parent or UIParent, "BackdropTemplate")
  f:SetWidth(WIDTH)
  f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  local G = ES.UI.BROWN.group
  f:SetBackdropColor(G[1], G[2], G[3], 0.99)
  f:SetBackdropBorderColor(0.52, 0.38, 0.17, 1)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:EnableMouse(true)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.title:SetText("Crafter's Journal")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function()
    Craft.closed = true -- (hasta la próxima vez que abras la profesión)
    f:Hide()
  end)
  ES:OptionsGear(f, close, "noCraftWindow") -- (menú para quitar esta ventana)
  f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.sub:SetWidth(WIDTH - 24)
  f.sub:SetJustifyH("LEFT")
  f.rows = {}
  for i = 1, MAX_ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(WIDTH - 16, ROW_H)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0.25, 0.1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.name:SetPoint("RIGHT", row, "RIGHT", -COST_W, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.cost:SetPoint("TOP", row.name, "TOP", 0, 0)
    row.cost:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.cost:SetJustifyH("RIGHT")
    row.qty = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.qty:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 1)
    row.qty:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.qty:SetJustifyH("LEFT")
    row.qty:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", RowClick)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = row
  end
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetJustifyH("LEFT")
  f:Hide()
  return f
end

-- Cuánto separarla: lo que asoman por la derecha las pestañas u otros marcos pegados a
-- la ventana de la profesión (medido; como mínimo SIDE_TABS_GAP)
function Craft.SideTabsGap(frame)
  local gap = SIDE_TABS_GAP
  local right = frame.GetRight and frame:GetRight()
  if not right or not frame.GetChildren then return gap end
  for _, child in ipairs({ frame:GetChildren() }) do
    if child ~= panel and child.IsShown and child:IsShown() and child.GetRight then
      local r = child:GetRight()
      if type(r) == "number" and r > right and r - right < 120 then gap = math.max(gap, math.ceil(r - right) + 6) end
    end
  end
  return gap
end

function Craft:Refresh()
  local frame = ProfFrame()
  local profKey = frame and Craft.OpenProfession()
  if not frame or not profKey or self.closed or not ES:CraftWindowOn() then
    if panel then panel:Hide() end
    return
  end
  local list = self:List(profKey)
  local others, minText
  if #list == 0 then
    others, minText = self:Others(profKey)
    if not others then
      if panel then panel:Hide() end
      return
    end
    list = others
  end
  panel = panel or CreatePanel(frame)
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", Craft.SideTabsGap(frame), -12)
  if panel.SetFrameStrata and frame.GetFrameStrata then panel:SetFrameStrata(frame:GetFrameStrata()) end
  if others then
    local text = string.format(L["Ganar dinero · %s: hoy nada entra en el lote."], ES:ProfLabel(profKey))
    if (minText or "") ~= "" then text = text .. " " .. string.format(L["Tus mínimos: %s."], minText) end
    panel.sub:SetText(text .. " " .. (#list > 0 and L["También dan beneficio:"] or L["Ninguna receta da beneficio con los precios de ahora."]))
  else
    local inBatch = list[1].step ~= nil
    panel.sub:SetText(string.format(inBatch and L["Ganar dinero · %s: lo que te queda del lote"]
      or L["Ganar dinero · %s: lo que da beneficio fabricar"], ES:ProfLabel(profKey)))
  end
  local function H(fs) return math.min(tonumber(fs:GetStringHeight()) or 12, 70) end
  local y = -(10 + H(panel.title) + 3 + H(panel.sub) + 8)
  local shown = math.min(#list, MAX_ROWS)
  local crafts, small = false, false -- (qué hace el clic en las filas que se ven)
  for i = 1, shown do
    local row, idea = panel.rows[i], list[i]
    row.small = not idea.e and idea.small or nil -- (las ideas también llevan `small`: su motivo)
    row.idea, row.step = not idea.step and not row.small and idea or nil, idea.step
    if row.small then small = true else crafts = true end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 8, y)
    y = y - ROW_H
    if row.small then
      -- (no entra en el lote: en gris y por unidad, como en la pestaña; el motivo, en el tooltip)
      local s = row.small
      local e, q = s.e, math.max(1, s.e.qty or 1)
      local name, texture = ES.UI.ItemLabel(e.itemID, e.recipe.name)
      row.icon:SetTexture(texture or 134400)
      -- (sin el color de su calidad: si no, el gris no se ve)
      name = (name or e.recipe.name):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      row.name:SetText(GREY .. name .. "|r")
      local where = s.sellWhere == "ah" and string.format(L["AH %s/u"], ES.Money(s.price or e.ahPrice or e.ahMin or 0))
        or string.format(L["vendedor %s/u"], ES.Money(e.vendor or 0))
      row.qty:SetText(string.format(L["coste %s/u · %s"], ES.Money(math.floor((e.cost or 0) / q)), where))
      row.cost:SetText(GREY .. "+" .. ES.Money(math.floor((s.smallProfit or e.profit or 0) / q)) .. "|r")
      ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W)
      row:Show()
    elseif idea.step then
      -- (el lote: la fila del asistente; el beneficio, el de su línea, solo en la final)
      local step = idea.step
      local item = step.item and ES.UI.ItemLabel(step.item, ES:DataItemName(step.item))
      row.icon:SetTexture(step.icon or 134400)
      row.name:SetText(string.format("%d× %s", step.craftCount, item or step.title))
      row.qty:SetText(step.sub or "")
      local profit = step.batchLine and tonumber(step.batchLine.profit)
      row.cost:SetText(profit and (GREEN .. "+" .. ES.Money(profit) .. "|r") or "")
      ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
      row:Show()
    else
    local e = idea.e
    local name, texture = ES.UI.ItemLabel(e.itemID, e.recipe.name)
    row.icon:SetTexture(texture or 134400)
    row.name:SetText(string.format("%d× %s", idea.crafts, name or e.recipe.name))
    -- El beneficio, el del lote entero (las que ya tienes y las que faltan): no baja al
    -- fabricar. Lo que llevas, como progreso: "tienes 3/15" (Earn.LotValue)
    local made = idea.made or 0
    if made > 0 then
      local q = math.max(1, e.qty or 1)
      row.qty:SetText(string.format(L["tienes %d/%d · AH · invierte %s"], made * q, (made + idea.crafts) * q, ES.Money(idea.invest or 0)))
    else
      row.qty:SetText(idea.sellWhere == "ah" and string.format(L["vender en la AH · invierte %s"], ES.Money(idea.invest or 0))
        or string.format(L["vender al vendedor · invierte %s"], ES.Money(idea.invest or 0)))
    end
    -- (fuera del lote porque solo da beneficio con los precios de hoy: lo dice, como la pestaña)
    if idea.shaky and not idea.inBatch then row.qty:SetText(row.qty:GetText() .. "|cffff9933" .. L[" · arriesgada"] .. "|r") end
    row.cost:SetText(GREEN .. "+" .. ES.Money(idea.lotProfit or idea.profit or 0) .. "|r")
    -- El beneficio, entero a la derecha; el nombre acaba antes de él y, si no cabe, se
    -- corta con «…» (entero en el tooltip). Con 74 px fijos, «+11g 71s 40c» se montaba
    -- encima de «Forceful Rugged Armor Kit» y tapaba el oro (captura del 11/12/2026)
    ES.UI.NameBeforeValue(row.name, row, row.cost, 4, COST_W) -- (el nombre, antes del valor: no se montan)
    row:Show()
    end
  end
  for k = shown + 1, MAX_ROWS do
    panel.rows[k].idea, panel.rows[k].step, panel.rows[k].small = nil, nil, nil
    panel.rows[k]:Hide()
  end
  panel.hint:ClearAllPoints()
  panel.hint:SetPoint("TOPLEFT", 12, y - 4)
  panel.hint:SetPoint("RIGHT", panel, "RIGHT", -12, 0)
  local hint = crafts and L["Clic: fabricar las de la fila (como mucho, las que dan tus materiales)."] or ""
  if small then
    hint = hint .. (crafts and "\n" or "") .. L["Clic en una gris: abre Ganar dinero, donde puedes bajar los mínimos."]
  end
  panel.hint:SetText(hint
    .. (#list > shown and ("\n" .. GREY .. string.format(L["(%d más en la pestaña Ganar dinero)"], #list - shown) .. "|r") or ""))
  y = y - 4 - math.max(14, math.min(tonumber(panel.hint:GetStringHeight()) or 0, 70))
  panel:SetHeight(-y + 10)
  panel:Show()
  ES:WindowTip("craft") -- (la primera vez: se puede quitar en /cj opciones)
end

do
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "BAG_UPDATE_DELAYED" }) do
    ES.SafeRegister(f, e)
  end
  local queued = false
  f:SetScript("OnEvent", function(_, event)
    if not ES.db then return end
    if event == "TRADE_SKILL_CLOSE" then
      Craft.closed = nil
      if panel then panel:Hide() end
      return
    end
    if event == "TRADE_SKILL_SHOW" then Craft.closed = nil end
    -- (los cambios de bolsas, solo con una profesión abierta: yendo por el mundo llegan
    -- a cada botín)
    if event == "BAG_UPDATE_DELAYED" and not ProfFrame() then return end
    -- (agrupado: al abrirla el juego aún está cargando sus recetas)
    if not queued then
      queued = true
      C_Timer.After(0.3, function()
        queued = false
        Craft:Refresh()
      end)
    end
  end)
end
