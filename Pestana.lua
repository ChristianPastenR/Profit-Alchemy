local _, addon = ...
local L = addon.L

-- La vista vive dentro de la ventana de la subasta, en su propia pestaña, como las de Auctionator.
-- Si Auctionator cargó LibAHTab se usa esa librería para que las pestañas convivan.
-- Sin la subasta abierta, la misma vista se muestra en una ventana flotante.
local tabID = "ProfitAlchemy"
local title = "Profit-Alchemy"
local content, tabButton, tabLibrary

local function attach(host, left, top, right, bottom)
    local view = addon.View
    if view:GetParent() ~= host then view:SetParent(host) end
    view:ClearAllPoints()
    view:SetPoint("TOPLEFT", host, "TOPLEFT", left, top)
    view:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", right, bottom)
    view:SetFrameStrata(host:GetFrameStrata())
    view:SetFrameLevel(host:GetFrameLevel() + 2)
    view:Hide()
    view:Show()
end

local floating = CreateFrame("Frame", "ProfitAlchemyFrame", UIParent, "BackdropTemplate")
floating:SetSize(800, 520)
floating:SetPoint("CENTER")
floating:SetFrameStrata("HIGH")
floating:SetClampedToScreen(true)
floating:SetMovable(true)
floating:EnableMouse(true)
floating:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
floating:SetBackdropColor(0.035, 0.044, 0.06, 0.97)
floating:SetBackdropBorderColor(0.38, 0.45, 0.53, 1)
floating:Hide()
tinsert(UISpecialFrames, floating:GetName())

local titleBar = CreateFrame("Frame", nil, floating)
titleBar:SetPoint("TOPLEFT")
titleBar:SetPoint("TOPRIGHT", -32, 0)
titleBar:SetHeight(30)
titleBar:EnableMouse(true)
titleBar:RegisterForDrag("LeftButton")
titleBar:SetScript("OnDragStart", function() floating:StartMoving() end)
titleBar:SetScript("OnDragStop", function() floating:StopMovingOrSizing() end)
local logo = titleBar:CreateTexture(nil, "ARTWORK")
logo:SetSize(22, 22)
logo:SetPoint("TOPLEFT", 8, -5)
logo:SetTexture(addon.LogoTexture)
local titleText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
titleText:SetPoint("TOPLEFT", 36, -9)
titleText:SetText(title)
local close = CreateFrame("Button", nil, floating, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

floating:SetScript("OnShow", function(self) attach(self, 14, -36, -12, 10) end)
floating:SetScript("OnHide", function()
    if addon.View:GetParent() == floating and addon.CloseShopping then addon.CloseShopping() end
end)

local function auctionShown()
    return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

-- Selección propia, usada solo si LibAHTab no está cargada.
local function selectOwnTab()
    local auction = AuctionHouseFrame
    auction:SetDisplayMode({})
    auction.displayMode = nil
    for _, nativeTab in ipairs(auction.Tabs or {}) do PanelTemplates_DeselectTab(nativeTab) end
    PanelTemplates_SelectTab(tabButton)
    content:Show()
end

local function setupTab()
    if content then return true end
    local auction = AuctionHouseFrame
    if not auction then return false end

    content = CreateFrame("Frame", "ProfitAlchemyAuctionContent", auction)
    content:SetPoint("TOP", 0, -40)
    content:SetPoint("LEFT")
    content:SetPoint("BOTTOMRIGHT", -4, 27)
    content:Hide()
    content:SetScript("OnShow", function(self)
        floating:Hide()
        attach(self, 16, -6, -10, 4)
    end)
    content:SetScript("OnHide", function()
        if addon.CloseShopping then addon.CloseShopping() end
    end)

    local library = LibStub and LibStub:GetLibrary("LibAHTab-1-0", true)
    if library and pcall(library.CreateTab, library, tabID, content, L["Alquimia"], title) then
        tabLibrary = library
        tabButton = library:GetButton(tabID)
        return true
    end

    tabButton = CreateFrame("Button", "ProfitAlchemyAuctionTab", auction, "AuctionHouseFrameDisplayModeTabTemplate")
    tabButton:SetText(L["Alquimia"])
    PanelTemplates_TabResize(tabButton, 20, nil, 70)
    local nativeTabs = auction.Tabs or {}
    if nativeTabs[#nativeTabs] then
        tabButton:SetPoint("TOPLEFT", nativeTabs[#nativeTabs], "TOPRIGHT", 3, 0)
    else
        tabButton:SetPoint("TOPLEFT", auction, "BOTTOMLEFT", 20, 2)
    end
    PanelTemplates_DeselectTab(tabButton)
    tabButton:SetScript("OnClick", selectOwnTab)
    hooksecurefunc(auction, "SetDisplayMode", function(_, mode)
        if type(mode) == "table" and #mode > 0 then
            content:Hide()
            PanelTemplates_DeselectTab(tabButton)
        end
    end)
    return true
end

function addon.IsAuctionTabOpen()
    return content ~= nil and content:IsVisible()
end

function addon.OpenAuctionTab()
    if not auctionShown() or not setupTab() then return false end
    if not content:IsShown() then
        if tabLibrary then tabLibrary:SetSelected(tabID) else selectOwnTab() end
    end
    return true
end

-- Botón del minimapa y /alqui: con la subasta abierta van a la pestaña; sin ella abren o cierran la ventana flotante.
function addon.Toggle()
    if auctionShown() then
        addon.OpenAuctionTab()
    else
        floating:SetShown(not floating:IsShown())
    end
end

function addon.FindAtAuction(recipe, itemID)
    if not addon.OpenAuctionTab() then
        return false, L["Abre la casa de subastas para ver ofertas y comprar."]
    end
    if not addon.ShowShopping then
        return false, L["No se cargó el panel de compras. Reinicia el juego."]
    end
    if addon.PauseForPurchase then addon.PauseForPurchase() end
    return addon.ShowShopping(recipe, itemID)
end

addon.OnLanguageChanged(function()
    if not tabButton then return end
    tabButton:SetText(L["Alquimia"])
    PanelTemplates_TabResize(tabButton, 20, nil, 70)
end)

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function()
    -- La ventana de la subasta se carga al abrirla por primera vez; se espera un fotograma.
    C_Timer.After(0, function()
        if auctionShown() then setupTab() end
    end)
end)
