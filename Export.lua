local _, ES = ...
local L = ES.L

-- Exportar la ruta a la web (como «Export to website» de Dungeon Journal): el addon no
-- puede conectarse a internet, así que enseña la dirección de la ruta con el código dentro
-- (Export.URL .. "/" .. código), como texto para copiar y pegar en el navegador, no como
-- enlace. La web rehace esa ruta con el mismo motor (tools/engine) y la enseña a cualquiera
-- unos días (Export.DAYS desde que se exportó). El botón solo sale con una ruta calculada.
--
-- Código v1: "CJR1." .. base64url("prof|desde|hasta|A/H|CLASE|región|clave AH|recetas|materiales|hora")
--   recetas:    "receta:nivelDesde-nivelHasta" por tramos (plan.choice: la receta de cada nivel)
--   materiales: "objeto:c" (fabricar) o "objeto:b" (comprar) (plan.ctx.via)
--   hora:       cuándo se exportó (time(), segundos); la web cuenta desde ahí los días del
--               enlace. Opcional: los códigos sin ella se pegan en /route como antes
-- Lo lee CraftersJournal-Services (server/src/engine/share.ts, decodeRoute)

local Export = {}
ES.RouteExport = Export

Export.PREFIX = "CJR1."
-- La página /route de la web (sin miembros, abierta a todos): el enlace de cada ruta es
-- Export.URL .. "/" .. código. Para probar con el servidor local (Arrancar-servidor.bat):
-- http://localhost:8787/route
Export.URL = "https://crafterjournalforever.com/route"
-- Lo que dura el enlace en la web (server/src/engine/share.ts, SHARE_TTL_SECONDS)
Export.DAYS = 7

-- El enlace directo a la ruta del código
function Export.Link(code)
  return code and (Export.URL .. "/" .. code) or nil
end

-- Región del juego (GetCurrentRegion: 1 US, 2 KR, 3 EU, 4 TW, 5 CN), como la guarda la web
local REGIONS = { "us", "kr", "eu", "tw", "cn" }

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
-- base64url sin relleno
function Export.Base64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local chars = 2 + (b and 1 or 0) + (c and 1 or 0)
    for k = 1, chars do
      local v = math.floor(n / 2 ^ (18 - 6 * (k - 1))) % 64
      out[#out + 1] = B64:sub(v + 1, v + 1)
    end
  end
  return table.concat(out)
end

-- El código de la ruta `plan` de `profKey`. `who`: { faction, class, region, ah, at } (por
-- defecto, los de tu personaje y la hora de ahora; sin `at`, el código no lleva la hora).
-- nil si la ruta no tiene pasos
function Export.Encode(profKey, plan, who)
  if not (plan and plan.choice and plan.ctx and plan.ctx.opts) then return nil end
  local opts = plan.ctx.opts
  local from, to = opts.from, math.min(opts.to, plan.reached or opts.to)
  local runs, start, cur = {}, nil, nil
  for s = from, to - 1 do
    local id = plan.choice[s]
    if id ~= cur or not id then
      if cur then runs[#runs + 1] = cur .. ":" .. start .. "-" .. (s - 1) end
      start, cur = s, id
    end
  end
  if cur then runs[#runs + 1] = cur .. ":" .. start .. "-" .. (to - 1) end
  if not runs[1] then return nil end
  local via = {}
  for itemID, way in pairs(plan.ctx.via or {}) do
    via[#via + 1] = itemID .. ":" .. (way == "craft" and "c" or "b")
  end
  table.sort(via)
  who = who or Export.Who()
  local fields = { profKey, from, to, who.faction == "Horde" and "H" or "A", who.class or "", who.region or "",
    who.ah or "", table.concat(runs, ","), table.concat(via, ",") }
  if who.at then fields[#fields + 1] = math.floor(who.at) end
  return Export.PREFIX .. Export.Base64(table.concat(fields, "|"))
end

-- Tu personaje para el código: bando, clase (recetas solo de una clase), región y la clave de
-- tu Casa de Subastas (Keys.lua): la web usa el último escaneo de esa AH
function Export.Who()
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  local class = UnitClass and select(2, UnitClass("player")) or ""
  local region = GetCurrentRegion and REGIONS[GetCurrentRegion() or 0] or ""
  local ah = ES:RealmKey() or ""
  if not ah:match("^gm%d+%-%a+$") then ah = "" end -- (provisional o de antes del parche)
  return { faction = faction, class = class, region = region, ah = ah, at = time and time() or nil }
end

-- La ruta que se exporta: la que enseña la página de profesión abierta en la ventana (la
-- calculada o la empezada), si tiene pasos. Devuelve la clave de la profesión y el plan, o
-- nil (y entonces no hay botón Exportar)
function Export.CurrentRoute()
  local key = ES.db and ES.db.lastPage
  local f = ES.exportFrame -- (la ventana principal, sin crearla si no está)
  local page = f and f.pages and key and f.pages[key]
  if key and ES.Data[key] and ES.Data[key].recipes and page and page.plan and page.plan.steps
    and #page.plan.steps > 0 and not page.planFailed then
    return key, page.plan
  end
  return nil
end

---------------------------------------------------------------------------
-- La ventana: el código seleccionado para copiar, la dirección y "ocultar el botón"
---------------------------------------------------------------------------
local dialog
local function CopyBox(parent, width, getText)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width, 22)
  box:SetAutoFocus(false)
  -- Solo para copiar: si se escribe algo, vuelve el texto
  box:SetScript("OnTextChanged", function(self, user)
    if user then self:SetText(getText()) self:HighlightText() end
  end)
  box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  box:SetScript("OnEscapePressed", function() parent:Hide() end)
  box:SetScript("OnEnterPressed", function() parent:Hide() end)
  return box
end

local function Dialog()
  if dialog then return dialog end
  local d = CreateFrame("Frame", "CraftersJournalExportDialog", UIParent, "BackdropTemplate")
  dialog = d
  d:SetSize(520, 210)
  d:SetPoint("CENTER", 0, 120)
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:EnableMouse(true)
  d:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  tinsert(UISpecialFrames, "CraftersJournalExportDialog") -- Escape lo cierra
  d:Hide()

  d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  d.title:SetPoint("TOP", 0, -22)
  d.text = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  d.text:SetPoint("TOPLEFT", 26, -50)
  d.text:SetPoint("TOPRIGHT", -26, -50)
  d.text:SetJustifyH("LEFT")

  -- El enlace directo a la ruta (la dirección de la web con el código dentro)
  d.link = CopyBox(d, 460, function() return d.linkText or "" end)
  d.link:SetPoint("TOPLEFT", d.text, "BOTTOMLEFT", 6, -10)

  d.hint = d:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  d.hint:SetPoint("TOPLEFT", d.link, "BOTTOMLEFT", -6, -12)
  d.hint:SetPoint("RIGHT", -26, 0)
  d.hint:SetJustifyH("LEFT")

  d.hide = CreateFrame("CheckButton", nil, d, "UICheckButtonTemplate")
  d.hide:SetSize(24, 24)
  d.hide:SetPoint("BOTTOMLEFT", 22, 18)
  d.hideLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.hideLabel:SetPoint("LEFT", d.hide, "RIGHT", 2, 0)
  d.hide:SetScript("OnClick", function(self) ES:SetExportButtonHidden(self:GetChecked() and true or false) end)

  local ok = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  ok:SetSize(110, 24)
  ok:SetPoint("BOTTOMRIGHT", -22, 18)
  ok:SetText(OKAY or "Ok")
  ok:SetScript("OnClick", function() d:Hide() end)

  d:SetScript("OnShow", function()
    -- (textos al mostrarse: el idioma puede haber cambiado)
    d.title:SetText(L["Exportar a la web"])
    d.hideLabel:SetText(L["Ocultar el botón Exportar de la ventana"])
    d.hide:SetChecked(ES.db.noExportButton == true)
    local profKey, plan = Export.CurrentRoute()
    local link = profKey and Export.Link(Export.Encode(profKey, plan))
    d.linkText, d.plan = link, link and plan or nil
    if link then
      local opts = plan.ctx.opts
      local name = profKey
      for _, p in ipairs(ES.PROFESSIONS) do if p.key == profKey then name = p.name or p.label end end
      d.text:SetText(string.format(L["Tu ruta de %s (%d-%d). Copia este enlace y ábrelo en tu navegador para verla fuera del juego:"],
        name, opts.from, math.min(opts.to, plan.reached or opts.to)))
      d.hint:SetText(string.format(L["Ctrl+A y luego Ctrl+C para copiar. El enlace caduca en %d días; si exportas otra vez, sale uno nuevo."],
        Export.DAYS))
      d.link:SetText(link)
      d.link:Show()
      d.link:SetFocus()
      d.link:HighlightText()
    else
      d.text:SetText(L["Calcula la ruta de una profesión para exportarla."])
      d.hint:SetText("")
      d.link:SetText("")
      d.link:Hide()
    end
  end)
  return d
end

function ES:ShowExportDialog()
  local d = Dialog()
  if d:IsShown() then d:GetScript("OnShow")() else d:Show() end
end

-- Botón «Exportar» en la cabecera, a la derecha de Informar (HeaderUI.lua). Solo se ve con
-- una ruta que exportar (Export.CurrentRoute: se repasa al pintar la ruta y al cambiar de
-- página) y se esconde con la opción (ES.db.noExportButton: en la ventana de exportar o en
-- /cj opciones, General)
function ES:CreateExportButton(f)
  ES.exportFrame = f
  local b = CreateFrame("Button", nil, f, "BackdropTemplate")
  f.exportButton = b
  b:SetSize(106, 24)
  b:SetPoint("LEFT", f.reportButton, "RIGHT", 6, 0)
  b:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
  })
  b:SetBackdropColor(0.12, 0.115, 0.105, 0.98)
  b:SetBackdropBorderColor(0.48, 0.40, 0.27, 1)
  b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  b.icon = b:CreateTexture(nil, "OVERLAY")
  b.icon:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("LEFT", 4, 0)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.text:SetPoint("LEFT", b.icon, "RIGHT", 2, 0)
  b.text:SetPoint("RIGHT", -6, 0)
  b.text:SetTextColor(1, 0.82, 0.27)
  b:SetScript("OnClick", function() ES:ShowExportDialog() end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["Exportar a la web"])
    GameTooltip:AddLine(L["Un enlace a tu ruta para verla en la web, fuera del juego."], 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ES:UpdateExportButton()
end

function ES:UpdateExportButton()
  local f = self.exportFrame
  local b = f and f.exportButton
  if not b then return end
  b.text:SetText(L["Exportar"])
  b:SetShown(not self.db.noExportButton and Export.CurrentRoute() ~= nil)
  -- La ventana abierta sigue a la ruta: sin ruta se cierra; con otra, otro enlace
  if dialog and dialog:IsShown() then
    local _, plan = Export.CurrentRoute()
    if not plan then dialog:Hide() elseif plan ~= dialog.plan then dialog:GetScript("OnShow")() end
  end
end

function ES:SetExportButtonHidden(hidden)
  self.db.noExportButton = hidden or nil
  self:UpdateExportButton()
end
