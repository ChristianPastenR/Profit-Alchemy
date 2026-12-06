local _, addon = ...
local L = addon.L

-- Botón clásico del minimapa. Clic izquierdo: registro. Clic derecho: menú con el catálogo, el
-- registro, el idioma (bandera, nombre y traductor) y ocultar el botón.
-- 155° queda libre: varios addons de Forever usan 200° (GearQuest, OpenMap, UndermineRealsTracker),
-- y un botón encima de otro hace que el clic llegue al de arriba.
local defaultAngle = 155
local radius = 5
local modern = AddonCompartmentFrame ~= nil

-- Cuadrantes redondeados según la forma del minimapa, como los botones clásicos de addon.
local roundQuadrants = {
    ROUND = { true, true, true, true },
    SQUARE = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local button = CreateFrame("Button", "ProfitAlchemyMinimapButton", Minimap)
button:SetSize(31, 31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(10)
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:RegisterForDrag("LeftButton")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
button:Hide()

local background = button:CreateTexture(nil, "BACKGROUND")
background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

local icon = button:CreateTexture(nil, "ARTWORK")
icon:SetTexture(addon.LogoTexture)

local border = button:CreateTexture(nil, "OVERLAY")
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetPoint("TOPLEFT")

if modern then
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER")
    border:SetSize(50, 50)
else
    background:SetSize(20, 20)
    background:SetPoint("TOPLEFT", 7, -5)
    icon:SetSize(19, 19)
    icon:SetPoint("TOPLEFT", 6, -5)
    border:SetSize(53, 53)
end

local function pressIcon(pressed)
    local inset = pressed and 0.04 or 0
    icon:SetTexCoord(inset, 1 - inset, inset, 1 - inset)
end
pressIcon(false)

local function settings()
    local db = addon.Preferences()
    db.minimap = db.minimap or {}
    return db.minimap
end

local function place()
    local angle = math.rad(settings().angle or defaultAngle)
    local x, y = math.cos(angle), math.sin(angle)
    local quadrant = 1
    if x < 0 then quadrant = quadrant + 1 end
    if y > 0 then quadrant = quadrant + 2 end
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local rounded = (roundQuadrants[shape] or roundQuadrants.ROUND)[quadrant]
    local width = Minimap:GetWidth() / 2 + radius
    local height = Minimap:GetHeight() / 2 + radius
    if rounded then
        x, y = x * width, y * height
    else
        local diagonalWidth = math.sqrt(2 * width ^ 2) - 10
        local diagonalHeight = math.sqrt(2 * height ^ 2) - 10
        x = math.max(-width, math.min(x * diagonalWidth, width))
        y = math.max(-height, math.min(y * diagonalHeight, height))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function follow()
    local centerX, centerY = Minimap:GetCenter()
    local cursorX, cursorY = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    settings().angle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
    place()
end

function addon.ToggleMinimapButton()
    local config = settings()
    config.hide = not config.hide
    button:SetShown(not config.hide)
    print(config.hide and L["Profit-Alchemy: botón del minimapa oculto. Escribe /alqui boton para mostrarlo."]
        or L["Profit-Alchemy: botón del minimapa visible."])
end

-- Texto de un idioma en el menú: bandera, nombre y traductor.
local function languageText(language)
    local text = ("|T%s:12:24|t  %s"):format(language.flag, language.name)
    if language.translator then text = text .. ("  |cff8a93a0· %s|r"):format(language.translator) end
    return text
end

local function buildMenu(_, root)
    root:CreateTitle("Profit-Alchemy")
    root:CreateButton(L["Catálogo de recetas"], function() addon.Toggle() end)
    root:CreateButton(L["Registro de compras y ventas"], function() if addon.ToggleLog then addon.ToggleLog() end end)
    root:CreateDivider()
    root:CreateTitle(L["Idioma"])
    for _, language in ipairs(addon.Languages()) do
        local option = root:CreateRadio(languageText(language), function(code) return addon.Language() == code end,
            function(code)
                addon.SetLanguage(code)
                print((L["Profit-Alchemy: idioma cambiado a %s."]):format(language.name))
            end, language.code)
        if option and option.SetTooltip and language.translator then
            option:SetTooltip(function(tooltip)
                tooltip:AddLine(language.name, 1, 0.82, 0)
                tooltip:AddLine((L["Traducción: %s"]):format(language.translator), 1, 1, 1)
            end)
        end
    end
    root:CreateDivider()
    root:CreateButton(L["Ocultar botón del minimapa"], function() addon.ToggleMinimapButton() end)
end

-- Menú del botón (también con /alqui idioma). Si el botón está oculto, el menú sale junto al cursor.
function addon.ShowMinimapMenu()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        addon.Toggle()
        return
    end
    MenuUtil.CreateContextMenu(button:IsVisible() and button or UIParent, buildMenu)
end

local function showTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Profit-Alchemy", 1, 0.82, 0)
    GameTooltip:AddLine(L["Clic: registro de compras y ventas."], 1, 1, 1, true)
    GameTooltip:AddLine(L["Clic derecho: catálogo, registro, idioma y opciones."], 1, 1, 1, true)
    GameTooltip:AddLine(L["Arrastrar: mover el botón."], 1, 1, 1)
    local current
    for _, language in ipairs(addon.Languages()) do
        if language.code == addon.Language() then current = language end
    end
    if current then GameTooltip:AddLine(languageText(current), 0.7, 0.75, 0.8) end
    GameTooltip:Show()
end

button:SetScript("OnClick", function(_, mouseButton)
    GameTooltip:Hide()
    if mouseButton == "RightButton" then
        addon.ShowMinimapMenu()
    elseif addon.ToggleLog then
        addon.ToggleLog()
    else
        addon.Toggle()
    end
end)
button:SetScript("OnEnter", showTooltip)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)
button:SetScript("OnMouseDown", function() pressIcon(true) end)
button:SetScript("OnMouseUp", function() pressIcon(false) end)
button:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self:LockHighlight()
    self:SetScript("OnUpdate", follow)
end)
button:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self:UnlockHighlight()
    pressIcon(false)
end)

-- Las variables guardadas y la forma del minimapa están listas al iniciar sesión.
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
    place()
    button:SetShown(not settings().hide)
end)
