local _, addon = ...
local L = addon.L

-- Registro de compras y ventas de objetos de alquimia (materiales, fórmulas y productos del
-- catálogo), en la subasta y con comerciantes. Se guarda por personaje en ProfitAlchemyDB.log.
-- Las acciones se observan con hooksecurefunc, así que se registran igual desde este addon, desde
-- la interfaz de Blizzard o desde Auctionator.
local maxEntries = 1000
local mergeSeconds = 3
local durationLabels = { [1] = "2 h", [2] = "8 h", [3] = "24 h" }
local kindFilters = { { "all", "Todo" }, { "buy", "Compras" }, { "sell", "Ventas" }, { "post", "Publicado" } }
local periods = { { 86400, "Últimas 24 h" }, { 7 * 86400, "Últimos 7 días" }, { 30 * 86400, "Últimos 30 días" }, { 0, "Todo" } }
local window, refresh
local pendingCommodity, pendingPost
local pendingBids, mailCache, processedMail = {}, {}, {}

local function log()
    local db = addon.Preferences()
    db.log = db.log or {}
    return db.log
end

local function settings()
    local db = addon.Preferences()
    db.logView = db.logView or {}
    return db.logView
end

local function itemName(itemID)
    return itemID and C_Item.GetItemNameByID(itemID)
end

-- Objetos de alquimia: productos, materiales y fórmulas de las recetas del catálogo.
local alchemyItems, indexedCatalog = {}, nil
local function alchemyIndex()
    local recipes = addon.GetRecipes()
    if recipes and recipes ~= indexedCatalog then
        indexedCatalog = recipes
        alchemyItems = {}
        for _, recipe in ipairs(recipes) do
            if recipe.productID then alchemyItems[recipe.productID] = true end
            for _, reagent in ipairs(recipe.reagents or {}) do alchemyItems[reagent.itemID] = true end
            for _, itemID in ipairs(recipe.recipeItemIDs or {}) do alchemyItems[itemID] = true end
        end
    end
    return alchemyItems
end

local function isAlchemy(itemID)
    return itemID ~= nil and alchemyIndex()[itemID] == true
end

local function idFromName(name)
    if type(name) ~= "string" then return end
    for itemID in pairs(alchemyIndex()) do
        if itemName(itemID) == name then return itemID end
    end
end

local function record(entry)
    local entries = log()
    local now = time()
    -- Las compras o ventas seguidas del mismo objeto con un comerciante se juntan en una sola línea.
    local last = entries[#entries]
    if entry.place == "comerciante" and last and last.kind == entry.kind and last.place == entry.place
        and last.itemID == entry.itemID and now - last.time <= mergeSeconds then
        last.quantity = (last.quantity or 0) + (entry.quantity or 0)
        last.amount = (last.amount or 0) + (entry.amount or 0)
        last.time = now
    else
        entry.time = now
        entry.name = entry.name or itemName(entry.itemID) or "?"
        entries[#entries + 1] = entry
        while #entries > maxEntries do table.remove(entries, 1) end
    end
    if refresh then refresh() end
end

-- Captura de movimientos ----------------------------------------------------------------------------

-- Engancha solo si la función existe en este cliente, para no romper la carga.
local function hook(target, name, fn)
    if type(target) == "table" and type(target[name]) == "function" then
        hooksecurefunc(target, name, fn)
    elseif type(target) == "string" and type(_G[target]) == "function" then
        hooksecurefunc(target, name)
    end
end

if C_AuctionHouse then
    hook(C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, quantity)
        pendingCommodity = isAlchemy(itemID) and { itemID = itemID, quantity = quantity } or nil
    end)
    hook(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
        if pendingCommodity and pendingCommodity.itemID == itemID then
            pendingCommodity.quantity, pendingCommodity.confirmed = quantity, true
        end
    end)
    hook(C_AuctionHouse, "CancelCommoditiesPurchase", function()
        if pendingCommodity and not pendingCommodity.confirmed then pendingCommodity = nil end
    end)
    hook(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
        local info = C_AuctionHouse.GetAuctionInfoByID(auctionID)
        local itemID = info and info.itemKey and info.itemKey.itemID
        if isAlchemy(itemID) then
            pendingBids[auctionID] = { itemID = itemID, quantity = info.quantity or 1, amount = amount,
                buyout = info.buyoutAmount }
        end
    end)
    local function notePost(location, duration, quantity, unitPrice, commodity)
        local itemID = location and C_Item.GetItemID and C_Item.GetItemID(location)
        if not isAlchemy(itemID) then pendingPost = nil return end
        local deposit
        if commodity then
            deposit = C_AuctionHouse.CalculateCommodityDeposit(itemID, duration, quantity)
        elseif C_Item.DoesItemExist(location) then
            deposit = C_AuctionHouse.CalculateItemDeposit(location, duration, quantity)
        end
        pendingPost = { itemID = itemID, quantity = quantity, unitPrice = unitPrice, duration = duration, deposit = deposit }
    end
    hook(C_AuctionHouse, "PostCommodity", function(location, duration, quantity, unitPrice)
        notePost(location, duration, quantity, unitPrice, true)
    end)
    hook(C_AuctionHouse, "PostItem", function(location, duration, quantity, _, buyout)
        -- PostItem recibe el precio de compra directa del lote completo.
        local unitPrice = buyout and quantity and quantity > 0 and buyout / quantity or buyout
        notePost(location, duration, quantity, unitPrice, false)
    end)
end

hook("BuyMerchantItem", function(index, quantity)
    local link = GetMerchantItemLink(index)
    local itemID = link and tonumber(link:match("item:(%d+)"))
    if not isAlchemy(itemID) then return end
    local info = C_MerchantFrame.GetItemInfo(index)
    if not info or info.hasExtendedCost or info.currencyID or not info.price or info.price <= 0 then return end
    local stack = math.max(1, info.stackCount or 1)
    local units = quantity or stack
    local cost = math.ceil(info.price / stack * units)
    if cost > GetMoney() then return end
    record({ kind = "buy", place = "comerciante", itemID = itemID, quantity = units, amount = cost })
end)

local function noteVendorSale(bag, slot)
    if not (MerchantFrame and MerchantFrame:IsShown()) then return end
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info or info.hasNoValue or not isAlchemy(info.itemID) then return end
    local sellPrice = select(11, C_Item.GetItemInfo(info.itemID))
    if not sellPrice or sellPrice <= 0 then return end
    local count = info.stackCount or 1
    record({ kind = "sell", place = "comerciante", itemID = info.itemID, quantity = count, amount = sellPrice * count })
end
hook(C_Container, "UseContainerItem", noteVendorSale)

-- El aviso del chat («Se encontró un comprador para tu subasta de …») se convierte en un patrón.
local soldPattern
if type(ERR_AUCTION_SOLD_S) == "string" then
    local escaped = ERR_AUCTION_SOLD_S:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    soldPattern = "^" .. escaped:gsub("%%s", "(.+)") .. "$"
end

local function cacheMail()
    mailCache = {}
    for index = 1, GetInboxNumItems() do
        local invoiceType, invoiceItem, _, _, _, _, _, _, _, _, count = GetInboxInvoiceInfo(index)
        if invoiceType == "seller" then
            local _, _, _, _, money, _, daysLeft = GetInboxHeaderInfo(index)
            mailCache[index] = { itemName = invoiceItem, count = count, money = money or 0,
                key = ("%s|%d|%s"):format(tostring(invoiceItem), money or 0, tostring(daysLeft)) }
        end
    end
end

-- Al cobrar la venta en el correo se completa la línea de esa venta con lo recibido.
hook("TakeInboxMoney", function(index)
    local mail = mailCache[index]
    if not mail or processedMail[mail.key] then return end
    processedMail[mail.key] = true
    local itemID = idFromName(mail.itemName)
    if not isAlchemy(itemID) then return end
    for _, entry in ipairs(log()) do
        if entry.kind == "sell" and entry.place == "subasta" and entry.pending and entry.itemID == itemID then
            entry.pending, entry.amount, entry.quantity, entry.paidAt = nil, mail.money, mail.count or entry.quantity, time()
            if refresh then refresh() end
            return
        end
    end
    record({ kind = "sell", place = "subasta", itemID = itemID, name = mail.itemName, quantity = mail.count,
        amount = mail.money, note = L["cobrado en el correo"] })
end)

local events = CreateFrame("Frame")
addon.ListenEvents(events, "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
    "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_ERROR",
    "CHAT_MSG_SYSTEM", "MAIL_SHOW", "MAIL_INBOX_UPDATE")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "COMMODITY_PRICE_UPDATED" then
        local _, totalPrice = ...
        if pendingCommodity then pendingCommodity.total = totalPrice end
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
        local purchase = pendingCommodity
        pendingCommodity = nil
        if purchase then
            record({ kind = "buy", place = "subasta", itemID = purchase.itemID, quantity = purchase.quantity,
                amount = purchase.total })
        end
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        pendingCommodity = nil
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local auctionID = ...
        local bid = pendingBids[auctionID]
        pendingBids[auctionID] = nil
        if bid and (not bid.buyout or bid.amount >= bid.buyout) then
            record({ kind = "buy", place = "subasta", itemID = bid.itemID, quantity = bid.quantity, amount = bid.amount })
        end
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        local post = pendingPost
        pendingPost = nil
        if post then
            record({ kind = "post", place = "subasta", itemID = post.itemID, quantity = post.quantity,
                unitPrice = post.unitPrice, duration = post.duration, amount = post.deposit })
        end
    elseif event == "AUCTION_HOUSE_POST_ERROR" then
        pendingPost = nil
    elseif event == "CHAT_MSG_SYSTEM" then
        local message = ...
        if not soldPattern then return end
        local ok, soldName = pcall(string.match, message, soldPattern)
        if not ok or not soldName then return end
        soldName = soldName:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h%[?(.-)%]?|h", "%1")
        local itemID = idFromName(soldName)
        if isAlchemy(itemID) then
            record({ kind = "sell", place = "subasta", itemID = itemID, name = soldName, pending = true })
        end
    else
        cacheMail()
    end
end)

-- Ventana ------------------------------------------------------------------------------------------

local function money(amount)
    amount = math.floor(math.abs(amount) + 0.5)
    local gold, silver, copper = math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100
    local g = "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11|t"
    local s = "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11|t"
    local c = "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11|t"
    if gold > 0 then return ("%d%s %02d%s %02d%s"):format(gold, g, silver, s, copper, c) end
    if silver > 0 then return ("%d%s %02d%s"):format(silver, s, copper, c) end
    return ("%d%s"):format(copper, c)
end

local kindColors = { buy = "|cffff7a7a", sell = "|cff6edb70", post = "|cff80bfff" }
local kindNames = { buy = "Compra", sell = "Venta", post = "Publicado" }
local function kindLabel(kind)
    return kindNames[kind] and (kindColors[kind] .. L[kindNames[kind]] .. "|r") or tostring(kind)
end

window = CreateFrame("Frame", "ProfitAlchemyLog", UIParent, "BackdropTemplate")
window:SetSize(620, 440)
window:SetPoint("CENTER")
window:SetFrameStrata("HIGH")
window:SetClampedToScreen(true)
window:SetMovable(true)
window:EnableMouse(true)
window:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
window:SetBackdropColor(0.035, 0.044, 0.06, 0.97)
window:SetBackdropBorderColor(0.38, 0.45, 0.53, 1)
window:Hide()
tinsert(UISpecialFrames, window:GetName())

local function label(parent, template, x, y, width, justify)
    local font = parent:CreateFontString(nil, "OVERLAY", template)
    font:SetPoint("TOPLEFT", x, y)
    font:SetWidth(width)
    font:SetJustifyH(justify or "LEFT")
    font:SetWordWrap(false)
    return font
end

local function button(parent, text, width, height)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetSize(width, height or 22)
    control:SetText(text)
    return control
end

local titleBar = CreateFrame("Frame", nil, window)
titleBar:SetPoint("TOPLEFT")
titleBar:SetPoint("TOPRIGHT", -130, 0)
titleBar:SetHeight(30)
titleBar:EnableMouse(true)
titleBar:RegisterForDrag("LeftButton")
titleBar:SetScript("OnDragStart", function() window:StartMoving() end)
titleBar:SetScript("OnDragStop", function() window:StopMovingOrSizing() end)
local logo = titleBar:CreateTexture(nil, "ARTWORK")
logo:SetSize(22, 22)
logo:SetPoint("TOPLEFT", 8, -5)
logo:SetTexture(addon.LogoTexture)
addon.Localize(label(titleBar, "GameFontNormalLarge", 36, -9, 380), "Registro de Alquimia")
local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)
local catalogButton = addon.Localize(button(window, "", 92, 20), "Catálogo")
catalogButton:SetPoint("TOPRIGHT", -34, -7)
catalogButton:SetScript("OnClick", function() if addon.Toggle then addon.Toggle() end end)

window.kindButtons = {}
local x = 14
for _, option in ipairs(kindFilters) do
    local control = addon.Localize(button(window, "", option[1] == "all" and 64 or 86), option[2])
    control:SetPoint("TOPLEFT", x, -36)
    control.value = option[1]
    control:SetScript("OnClick", function(self)
        settings().kind = self.value
        refresh()
    end)
    window.kindButtons[#window.kindButtons + 1] = control
    x = x + control:GetWidth() + 4
end

local periodFilter = CreateFrame("DropdownButton", nil, window, "WowStyle1DropdownTemplate")
periodFilter:SetSize(150, 24)
periodFilter:SetPoint("TOPRIGHT", -14, -35)
periodFilter:SetDefaultText(L["Últimos 7 días"])
local function period()
    local value = settings().period
    for _, option in ipairs(periods) do if option[1] == value then return value end end
    return 7 * 86400
end
periodFilter:SetupMenu(function(_, root)
    for _, option in ipairs(periods) do
        root:CreateRadio(L[option[2]], function(value) return period() == value end, function(value)
            settings().period = value
            refresh()
        end, option[1])
    end
end)

window.totals = label(window, "GameFontHighlight", 14, -68, 592)
addon.Localize(label(window, "GameFontNormalSmall", 18, -90, 80), "Fecha")
addon.Localize(label(window, "GameFontNormalSmall", 104, -90, 120), "Movimiento")
addon.Localize(label(window, "GameFontNormalSmall", 234, -90, 230), "Objeto")
addon.Localize(label(window, "GameFontNormalSmall", 470, -90, 112, "RIGHT"), "Importe")

local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 10, -104)
scroll:SetPoint("BOTTOMRIGHT", -30, 40)
local list = CreateFrame("Frame", nil, scroll)
list:SetSize(580, 1)
scroll:SetScrollChild(list)
local empty = label(list, "GameFontDisable", 8, -10, 560)
empty:SetWordWrap(true)
empty:SetHeight(40)
addon.Localize(empty, "Aún no hay movimientos en este periodo. Las compras, publicaciones y ventas de objetos de alquimia, en la subasta o con comerciantes, aparecerán aquí.")

window.count = label(window, "GameFontDisableSmall", 14, -416, 300)
local clear = addon.Localize(button(window, "", 140), "Borrar registro")
clear:SetPoint("BOTTOMRIGHT", -14, 10)

local rows = {}

local function amountText(entry)
    if entry.kind == "sell" then
        if entry.pending then return ("|cff8899aa" .. L["en el correo"] .. "|r") end
        return entry.amount and ("|cff6edb70+%s|r"):format(money(entry.amount)) or "—"
    end
    if entry.kind == "post" then
        return entry.amount and ("|cffb0b8c0-%s|r"):format(money(entry.amount)) or "—"
    end
    return entry.amount and ("|cffff7a7a-%s|r"):format(money(entry.amount)) or "—"
end

local function showTooltip(row)
    local entry = row.entry
    if not entry then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(entry.name or "?", 1, 0.82, 0)
    GameTooltip:AddDoubleLine(L["Fecha"], date("%d/%m/%Y %H:%M:%S", entry.time), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Dónde"], entry.place == "comerciante" and L["Comerciante"] or L["Subasta"], 1, 1, 1, 1, 1, 1)
    if entry.quantity then GameTooltip:AddDoubleLine(L["Cantidad"], tostring(entry.quantity), 1, 1, 1, 1, 1, 1) end
    if entry.kind == "post" then
        if entry.unitPrice then GameTooltip:AddDoubleLine(L["Precio por unidad"], money(entry.unitPrice), 1, 1, 1, 1, 1, 1) end
        if entry.duration then GameTooltip:AddDoubleLine(L["Duración"], durationLabels[entry.duration] or "?", 1, 1, 1, 1, 1, 1) end
        GameTooltip:AddDoubleLine(L["Depósito"], entry.amount and money(entry.amount) or "—", 1, 1, 1, 1, 1, 1)
    elseif entry.amount and entry.quantity and entry.quantity > 0 then
        GameTooltip:AddDoubleLine(L["Por unidad"], money(entry.amount / entry.quantity), 1, 1, 1, 1, 1, 1)
    end
    if entry.pending then
        GameTooltip:AddLine(L["Vendida. El importe se anota al cobrarla en el correo."], 0.7, 0.75, 0.8, true)
    elseif entry.paidAt then
        GameTooltip:AddLine(L["Cobrada el "] .. date("%d/%m %H:%M", entry.paidAt) .. ".", 0.7, 0.75, 0.8)
    end
    if entry.note then GameTooltip:AddLine(entry.note, 0.7, 0.75, 0.8, true) end
    GameTooltip:Show()
end

local function row(index)
    local widget = rows[index]
    if widget then return widget end
    widget = CreateFrame("Frame", nil, list)
    widget:SetSize(580, 20)
    widget:SetPoint("TOPLEFT", 0, -(index - 1) * 20)
    widget:EnableMouse(true)
    widget.stripe = widget:CreateTexture(nil, "BACKGROUND")
    widget.stripe:SetAllPoints()
    widget.stripe:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.03 or 0)
    widget.date = label(widget, "GameFontHighlightSmall", 8, -4, 86)
    widget.kind = label(widget, "GameFontHighlightSmall", 94, -4, 126)
    widget.icon = widget:CreateTexture(nil, "ARTWORK")
    widget.icon:SetSize(16, 16)
    widget.icon:SetPoint("TOPLEFT", 224, -2)
    widget.name = label(widget, "GameFontHighlightSmall", 244, -4, 216)
    widget.amount = label(widget, "GameFontHighlightSmall", 460, -4, 112, "RIGHT")
    widget:SetScript("OnEnter", showTooltip)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[index] = widget
    return widget
end

refresh = function()
    if not window:IsShown() then return end
    local kind = settings().kind or "all"
    local span = period()
    local since = span > 0 and time() - span or 0
    for _, control in ipairs(window.kindButtons) do
        if control.value == kind then control:LockHighlight() else control:UnlockHighlight() end
    end
    if periodFilter.GenerateMenu then periodFilter:GenerateMenu() end

    local spent, earned, shown = 0, 0, 0
    local entries = log()
    for index = #entries, 1, -1 do
        local entry = entries[index]
        if entry.time >= since then
            if entry.kind == "sell" then earned = earned + (entry.amount or 0)
            else spent = spent + (entry.amount or 0) end
            if kind == "all" or entry.kind == kind then
                shown = shown + 1
                local widget = row(shown)
                widget.entry = entry
                widget.date:SetText(date("%d/%m %H:%M", entry.time))
                widget.kind:SetText(kindLabel(entry.kind) .. " · " .. (entry.place == "comerciante"
                    and L["comerciante"] or L["subasta"]))
                local _, _, _, _, icon = C_Item.GetItemInfoInstant(entry.itemID or 0)
                widget.icon:SetTexture(icon or 134400)
                widget.name:SetText(entry.quantity and (L["%s × %d"]):format(entry.name or "?", entry.quantity) or (entry.name or "?"))
                widget.amount:SetText(amountText(entry))
                widget:Show()
            end
        end
    end
    for index = shown + 1, #rows do rows[index]:Hide() end
    list:SetHeight(math.max(1, shown * 20))
    empty:SetShown(shown == 0)
    local balance = earned - spent
    window.totals:SetText((L["Gastado |cffff7a7a%s|r   ·   Ingresado |cff6edb70%s|r   ·   Balance %s%s%s|r"]):format(
        money(spent), money(earned), balance >= 0 and "|cff6edb70+" or "|cffff7a7a-", money(balance), ""))
    window.count:SetText((L["%d movimientos"]):format(shown))
end

local confirmUntil = 0
clear:SetScript("OnClick", function(self)
    if GetTime() > confirmUntil then
        confirmUntil = GetTime() + 4
        self:SetText(L["¿Seguro? Pulsa otra vez"])
        C_Timer.After(4, function() self:SetText(L["Borrar registro"]) end)
        return
    end
    confirmUntil = 0
    wipe(log())
    self:SetText(L["Borrar registro"])
    refresh()
end)
addon.OnLanguageChanged(function()
    periodFilter:SetDefaultText(L["Últimos 7 días"])
    refresh()
end)

window:SetScript("OnShow", function()
    scroll:SetVerticalScroll(0)
    refresh()
end)

function addon.ToggleLog()
    window:SetShown(not window:IsShown())
end
