local addonName, addon = ...
local L = addon.L
addon.LogoTexture = "Interface\\AddOns\\" .. addonName .. "\\Media\\logo"

local floor, min = math.floor, math.min
local prices, scannedAt, catalog, catalogError
local scanRun, pausedRun, liveScan, scanMessage, onlyProfitable, compact
local searchText = ""
local categoryOptions = {
    { "flask", "Frascos" },
    { "elixir", "Elixires" },
    { "potion", "Pociones" },
    { "transmutation", "Transmutaciones" },
    { "other", "Otros" },
}
local searchAccents = {
    ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u",
    ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "ñ",
}
local rows = {}
local vialPrices = { [3371] = 4, [3372] = 40, [8925] = 500, [18256] = 6000 }

local function preferences()
    ProfitAlchemyDB = ProfitAlchemyDB or {}
    ProfitAlchemyDB.vendorPrices = ProfitAlchemyDB.vendorPrices or {}
    return ProfitAlchemyDB
end
addon.Preferences = preferences

-- Categorías marcadas. La primera vez se marcan todas menos transmutaciones, como antes.
local function selectedCategories()
    local config = preferences()
    if type(config.categories) ~= "table" then
        config.categories = { flask = true, elixir = true, potion = true, other = true,
            transmutation = config.includeTransmutations and true or nil }
        config.includeTransmutations = nil
    end
    return config.categories
end

local function recipeCategory(recipe)
    return recipe.category or (recipe.isTransmutation and "transmutation" or "other")
end

local function commission()
    return preferences().neutral and 15 or 5
end
addon.Commission = commission

local function vendorPrice(itemID)
    return preferences().vendorPrices[itemID] or vialPrices[itemID]
end
addon.VendorPrice = vendorPrice

local function money(amount)
    if amount == nil then return "—" end
    local sign = amount < 0 and "-" or ""
    amount = math.abs(amount)
    local gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
    local silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t"
    local copper = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t"
    return ("%s%d%s %02d%s %02d%s"):format(sign,
        floor(amount / 10000), gold, floor(amount / 100) % 100, silver, amount % 100, copper)
end
addon.Money = money

local function normalizeSearch(value)
    return (value:gsub("[\194-\244][\128-\191]+", searchAccents):lower():match("^%s*(.-)%s*$"))
end

local function itemName(itemID)
    return C_Item.GetItemNameByID(itemID) or (L["Objeto %d"]):format(itemID)
end

local function purchaseCost(lots, required, unitVendorPrice)
    local individual, stacks = {}, {}
    for _, lot in ipairs(lots or {}) do
        local group = lot.stackPrice and lot.quantity > 1 and stacks or individual
        group[#group + 1] = lot
    end
    if unitVendorPrice then
        individual[#individual + 1] = { quantity = required, unitPrice = unitVendorPrice }
    end
    table.sort(individual, function(a, b)
        return a.unitPrice < b.unitPrice
    end)

    local cost = { [0] = 0 }
    local filled = 0
    for _, lot in ipairs(individual) do
        local count = min(required - filled, lot.quantity)
        for _ = 1, count do
            cost[filled + 1] = cost[filled] + lot.unitPrice
            filled = filled + 1
        end
        if filled == required then break end
    end

    for _, lot in ipairs(stacks) do
        for owned = required - 1, 0, -1 do
            if cost[owned] then
                local quantity = min(owned + lot.quantity, required)
                local total = cost[owned] + lot.stackPrice
                if not cost[quantity] or total < cost[quantity] then
                    cost[quantity] = total
                end
            end
        end
    end

    return cost[required] and math.ceil(cost[required])
end
addon.PurchaseCost = purchaseCost

local function evaluate(recipe, market, checked)
    local row = { recipe = recipe, reason = recipe.unavailable, materials = {} }
    if not market then return row end

    local vendorPrices = preferences().vendorPrices
    for _, itemID in ipairs(recipe.recipeItemIDs or {}) do
        local price = purchaseCost(market[itemID], 1, vendorPrices[itemID])
        if price and (not row.formula or price < row.formula) then
            row.formula = price
            row.formulaItemID = itemID
        end
    end
    if row.reason then return row end

    local total = 0
    local materialsComplete = true
    for index, material in ipairs(recipe.reagents) do
        local offers = market[material.itemID]
        local cost
        if not offers and checked and not checked[material.itemID] then
            row.pending = true
        else
            cost = purchaseCost(offers, material.quantity, vendorPrice(material.itemID))
            if not cost then
                local reason = offers and L["Sin stock suficiente de %s."] or L["Sin consulta confirmada de %s."]
                row.reason = row.reason or reason:format(itemName(material.itemID))
            end
        end
        -- Conviene el comerciante si su precio no supera la oferta más barata de la subasta.
        local unitVendor = vendorPrice(material.itemID)
        local cheapestOffer = offers and offers[1] and offers[1].unitPrice
        row.materials[index] = { itemID = material.itemID, quantity = material.quantity, cost = cost,
            atVendor = unitVendor ~= nil and (not cheapestOffer or unitVendor <= cheapestOffer) }
        if cost then
            total = total + cost
        else
            materialsComplete = false
        end
    end
    if materialsComplete then row.cost = total end

    local offers = market[recipe.productID]
    if not offers and checked and not checked[recipe.productID] then
        row.pending = true
        return row
    end
    local cheapest
    for _, lot in ipairs(offers or {}) do
        cheapest = cheapest and min(cheapest, lot.unitPrice) or lot.unitPrice
    end
    if cheapest then
        row.productPrice = floor(cheapest)
        local gross = row.productPrice * recipe.minOutput
        row.net = gross - floor(gross * commission() / 100)
        if row.cost then row.profit = row.net - row.cost end
    else
        row.reason = row.reason or (offers and L["Producto sin oferta de compra directa."]
            or L["Consulta del producto sin confirmar."])
    end
    return row
end

-- Criterios del desplegable «Ordenar». Valor mayor = más arriba; las recetas sin ese dato van al final.
local sortOptions = {
    { "profit", "Mayor ganancia" },
    { "margin", "Más rentables (%)" },
    { "cheap", "Más baratos de hacer" },
    { "sale", "Se venden más caro" },
}

local function margin(row)
    if row.profit and row.cost and row.cost > 0 then return row.profit / row.cost end
end

local sortValues = {
    profit = function(row) return row.profit end,
    margin = margin,
    cheap = function(row) return row.cost and -row.cost end,
    sale = function(row) return row.net end,
}

local function sortMode()
    local mode = preferences().sortMode
    return sortValues[mode] and mode or "profit"
end

local function sortValue(row, value)
    return value(row) or -math.huge
end

local function less(a, b, value)
    local left, right = sortValue(a, value), sortValue(b, value)
    if left ~= right then return left > right end
    if a.recipe.name ~= b.recipe.name then return a.recipe.name < b.recipe.name end
    return a.recipe.id < b.recipe.id
end

-- Recetas de las categorías marcadas, en el orden elegido. Lo mismo define qué se escanea primero.
local function orderedRows()
    local ordered = {}
    local categories = selectedCategories()
    for _, recipe in ipairs(catalog or {}) do
        if categories[recipeCategory(recipe)] then
            ordered[#ordered + 1] = evaluate(recipe, prices, nil)
        end
    end
    local value = sortValues[sortMode()]
    table.sort(ordered, function(a, b) return less(a, b, value) end)
    return ordered
end

local function learnStatus(recipe)
    if recipe.learned == nil then return L["Estado desconocido"] end
    return recipe.learned and ("|cff6edb70" .. L["Aprendida"] .. "|r") or ("|cffff6a70" .. L["Sin aprender"] .. "|r")
end

-- Texto «Uso:» del producto tal como lo muestra su tooltip, o la descripción de su hechizo.
local effectRequested = {}
local function productEffects(itemID)
    local trigger = ITEM_SPELL_TRIGGER_ONUSE
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local data = C_TooltipInfo.GetItemByID(itemID)
        local effects = {}
        for _, line in ipairs(data and data.lines or {}) do
            local text = line.leftText
            if type(text) == "string" and trigger and text:sub(1, #trigger) == trigger then
                effects[#effects + 1] = text
            end
        end
        if #effects > 0 then return effects end
    end
    if C_Item.GetItemSpell and C_Spell and C_Spell.GetSpellDescription then
        local _, spellID = C_Item.GetItemSpell(itemID)
        local description = spellID and C_Spell.GetSpellDescription(spellID)
        if description and description ~= "" then
            return { (trigger and trigger .. " " or "") .. description }
        end
    end
end

-- La vista se coloca dentro de la pestaña de la subasta o de la ventana flotante (Pestana.lua).
local view = CreateFrame("Frame", "ProfitAlchemyView", UIParent)
addon.View = view
view:Hide()

local function label(parent, template, x, y, value)
    local result = parent:CreateFontString(nil, "OVERLAY", template)
    result:SetPoint("TOPLEFT", x, y)
    result:SetJustifyH("LEFT")
    result:SetText(value)
    return result
end

local function button(caption, x, width)
    local control = CreateFrame("Button", nil, view, "UIPanelButtonTemplate")
    control:SetSize(width, 24)
    control:SetPoint("TOPLEFT", x, 0)
    control:SetText(caption)
    return control
end

local scanButton = button(L["Escanear subasta"], 0, 120)
local feeButton = button("", 124, 92)
local filterButton = button(L["Solo con ganancia"], 220, 120)
local categoryFilter = CreateFrame("DropdownButton", nil, view, "WowStyle1DropdownTemplate")
categoryFilter:SetSize(140, 24)
categoryFilter:SetPoint("TOPLEFT", 344, 0)
categoryFilter:SetDefaultText(L["Ninguna categoría"])

local sortFilter = CreateFrame("DropdownButton", nil, view, "WowStyle1DropdownTemplate")
sortFilter:SetSize(150, 24)
sortFilter:SetPoint("TOPLEFT", 488, 0)
sortFilter:SetDefaultText(L["Ordenar"])

local searchBox = CreateFrame("EditBox", nil, view, "SearchBoxTemplate")
searchBox:SetSize(124, 22)
searchBox:SetPoint("TOPRIGHT", -2, -1)
searchBox:SetAutoFocus(false)

local statusText = view:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
statusText:SetHeight(26)
statusText:SetJustifyH("LEFT")
statusText:SetJustifyV("TOP")
statusText:SetWordWrap(true)

-- Columnas: x y ancho. En modo compacto (Compras abierto) solo quedan receta y ganancia.
local layouts = {
    full = { width = 740, name = { 8, 260 }, formula = { 276, 110 }, cost = { 392, 110 },
        sale = { 508, 110 }, profit = { 624, 110 } },
    compact = { width = 296, name = { 8, 172 }, profit = { 184, 110 } },
}
local headerTitles = { name = "Receta", formula = "Precio receta", cost = "Materiales",
    sale = "Venta neta", profit = "Ganancia" }
local headers = {}
for key in pairs(headerTitles) do
    headers[key] = label(view, "GameFontNormalSmall", 0, -60, "")
end

local scroll = CreateFrame("ScrollFrame", nil, view, "UIPanelScrollFrameTemplate")
local list = CreateFrame("Frame", nil, scroll)
list:SetSize(layouts.full.width, 1)
scroll:SetScrollChild(list)
local emptyText = label(list, "GameFontDisable", 8, -8, L["No hay recetas que coincidan."])
emptyText:Hide()

local function currentLayout()
    return compact and layouts.compact or layouts.full
end

local function placeColumns(widget)
    local layout = currentLayout()
    widget:SetWidth(layout.width)
    for key in pairs(headerTitles) do
        local column, text = layout[key], widget[key]
        text:SetShown(column ~= nil)
        if column then
            text:ClearAllPoints()
            text:SetPoint("TOPLEFT", column[1], key == "name" and -3 or -10)
            text:SetWidth(column[2])
        end
    end
    widget.state:SetWidth(layout.name[2])
    widget.formulaButton:SetShown(layout.formula ~= nil and widget.hasFormula == true)
    if layout.formula then
        widget.formulaButton:ClearAllPoints()
        widget.formulaButton:SetPoint("TOPLEFT", layout.formula[1] - 4, 0)
    end
    widget.materialsButton:ClearAllPoints()
    widget.materialsButton:SetShown(layout.cost ~= nil and widget.hasReagents == true)
    if layout.cost then widget.materialsButton:SetPoint("TOPLEFT", layout.cost[1] - 4, 0) end
end

local function placeView()
    local layout = currentLayout()
    for key, header in pairs(headers) do
        local column = layout[key]
        header:SetShown(column ~= nil)
        header:SetText(L[headerTitles[key]])
        if column then
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", column[1], -60)
        end
    end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", 0, -76)
    statusText:ClearAllPoints()
    statusText:SetPoint("TOPLEFT", 2, -30)
    local shopping = addon.ShoppingPanel
    if compact and shopping then
        scroll:SetPoint("BOTTOMRIGHT", shopping, "BOTTOMLEFT", -30, 0)
        statusText:SetPoint("TOPRIGHT", shopping, "TOPLEFT", -8, 0)
    else
        scroll:SetPoint("BOTTOMRIGHT", -24, 0)
        statusText:SetPoint("TOPRIGHT", -2, -30)
    end
    list:SetWidth(layout.width)
    for _, widget in ipairs(rows) do placeColumns(widget) end
end

local function findAtAuction(recipe, itemID)
    if not recipe or not addon.FindAtAuction then return end
    local success, reason = addon.FindAtAuction(recipe, itemID)
    if not success and reason then statusText:SetText(reason) end
end

local function showTooltip(widget)
    local row = widget.data
    local recipe = row.recipe
    GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
    GameTooltip:AddLine(recipe.name, 1, 0.82, 0)
    GameTooltip:AddLine(learnStatus(recipe), 0.75, 0.8, 0.85)
    if recipe.productID then
        local effects = productEffects(recipe.productID)
        if effects then
            for _, effect in ipairs(effects) do GameTooltip:AddLine(effect, 0.12, 1, 0.12, true) end
        elseif not effectRequested[recipe.productID] and Item and Item.CreateFromItemID then
            -- Si el objeto aún no está en caché se pide una vez y se redibuja el tooltip al llegar.
            effectRequested[recipe.productID] = true
            Item:CreateFromItemID(recipe.productID):ContinueOnItemLoad(function()
                if GameTooltip:IsOwned(widget) and widget.data and widget.data.recipe == recipe then
                    showTooltip(widget)
                end
            end)
        end
    end
    if recipe.productID and recipe.minOutput then
        local quantity = tostring(recipe.minOutput)
        if recipe.maxOutput and recipe.maxOutput > recipe.minOutput then
            quantity = quantity .. "–" .. recipe.maxOutput
        end
        GameTooltip:AddLine((L["Producto: %s × %s"]):format(itemName(recipe.productID), quantity), 1, 1, 1)
        if row.productPrice then
            GameTooltip:AddDoubleLine(L["Precio de venta unitario"], money(row.productPrice), 1, 1, 1, 1, 1, 1)
        end
    end
    for index, material in ipairs(recipe.reagents or {}) do
        local info = row.materials[index]
        local cost = info and info.cost
        local text = (L["%s × %d"]):format(itemName(material.itemID), material.quantity)
        if info and info.atVendor then
            GameTooltip:AddDoubleLine(text .. L[" (comerciante)"], cost and money(cost) or "—", 1, 0.66, 0.25, 1, 0.66, 0.25)
        else
            GameTooltip:AddDoubleLine(text, cost and money(cost) or "—", 1, 1, 1, 0.85, 0.88, 0.92)
        end
    end
    if recipe.recipeItemIDs and #recipe.recipeItemIDs > 0 then
        local source = row.formulaItemID and itemName(row.formulaItemID) or L["Fórmula"]
        GameTooltip:AddDoubleLine(source, row.formula and money(row.formula) or L["Sin precio confirmado"],
            1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddLine(L["Sin fórmula comercial identificada."], 0.7, 0.75, 0.8)
    end
    if row.net then
        GameTooltip:AddDoubleLine("Venta neta", money(row.net), 1, 1, 1, 1, 1, 1)
    end
    if margin(row) then
        GameTooltip:AddDoubleLine(L["Rentabilidad sobre los materiales"], (L["%d %%"]):format(math.floor(margin(row) * 100 + 0.5)),
            1, 1, 1, 1, 1, 1)
    end
    if row.reason then GameTooltip:AddLine(L[row.reason], 1, 0.65, 0.32, true) end
    GameTooltip:AddLine(L["Clic: calcular y comprar sus materiales."], 0.6, 0.65, 0.7)
    GameTooltip:Show()
end

local function getRow(index)
    if rows[index] then return rows[index] end
    local widget = CreateFrame("Button", nil, list)
    widget:SetHeight(32)
    widget:SetPoint("TOPLEFT", 0, -(index - 1) * 32)
    widget:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
    widget.name = label(widget, "GameFontHighlight", 8, -3, "")
    widget.name:SetWordWrap(false)
    widget.state = label(widget, "GameFontDisableSmall", 8, -17, "")
    widget.state:SetWordWrap(false)
    for _, key in ipairs({ "formula", "cost", "sale", "profit" }) do
        widget[key] = label(widget, "GameFontHighlightSmall", 0, -10, "")
        widget[key]:SetWordWrap(false)
    end
    widget:SetScript("OnClick", function()
        local recipe = widget.data.recipe
        findAtAuction(recipe, recipe.productID)
    end)

    widget.formulaButton = CreateFrame("Button", nil, widget)
    widget.formulaButton:SetSize(102, 32)
    widget.formulaButton:SetScript("OnClick", function()
        local row = widget.data
        findAtAuction(row.recipe, row.formulaItemID or row.recipe.recipeItemIDs[1])
    end)

    widget.materialsButton = CreateFrame("Button", nil, widget)
    widget.materialsButton:SetSize(102, 32)
    widget.materialsButton:SetScript("OnClick", function()
        local recipe = widget.data.recipe
        findAtAuction(recipe, recipe.reagents[1] and recipe.reagents[1].itemID)
    end)
    for _, cell in ipairs({ widget.formulaButton, widget.materialsButton }) do
        cell:SetHighlightTexture("Interface/QuestFrame/UI-QuestTitleHighlight")
        cell:SetScript("OnEnter", function() showTooltip(widget) end)
        cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    widget:SetScript("OnEnter", showTooltip)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[index] = widget
    placeColumns(widget)
    return widget
end

local function categoriesSummary()
    local names, count = {}, 0
    local categories = selectedCategories()
    for _, option in ipairs(categoryOptions) do
        if categories[option[1]] then
            count = count + 1
            names[#names + 1] = L[option[2]]
        end
    end
    if count == 0 then return L["Ninguna categoría"] end
    if count == #categoryOptions then return L["Todas las categorías"] end
    if count <= 2 then return table.concat(names, ", ") end
    return (L["%d categorías"]):format(count)
end

local function updateStatus()
    scanButton:SetText(scanRun and L["Detener escaneo"] or (pausedRun and L["Reanudar escaneo"] or L["Escanear subasta"]))
    feeButton:SetText(commission() == 15 and L["Neutral · 15%"] or L["Facción · 5%"])
    filterButton:SetText(onlyProfitable and L["Ver todas"] or L["Solo con ganancia"])
    local instruction = catalogError or L["Abre Alquimia de tu personaje para cargar las recetas."]
    if catalog and #catalog > 0 then
        local timestamp = scannedAt and (L[" · Precios de las %s"]):format(scannedAt) or ""
        instruction = (L["%d recetas%s. Abre la subasta y pulsa «Escanear subasta»."]):format(#catalog, timestamp)
    end
    statusText:SetText(scanMessage or instruction)
end

local function renderRow(index, row)
    local widget = getRow(index)
    if widget.data == row and widget:IsShown() then return end
    widget.data = row
    widget.hasFormula = row.recipe.recipeItemIDs and #row.recipe.recipeItemIDs > 0 or false
    widget.name:SetText(row.recipe.name)
    local state = learnStatus(row.recipe)
    local ratio = margin(row)
    if row.pending then
        state = state .. L[" · Esperando precios"]
    elseif ratio then
        state = state .. (ratio >= 0 and (L[" · gana %d %%"]) or (L[" · pierde %d %%"])):format(math.floor(math.abs(ratio) * 100 + 0.5))
    elseif row.reason then
        state = state .. L[" · Sin cálculo completo"]
    end
    widget.state:SetText(state)
    widget.formula:SetText(money(row.formula))
    widget.cost:SetText(money(row.cost))
    widget.sale:SetText(money(row.net))
    widget.profit:SetText(money(row.profit))
    widget.formulaButton:SetShown(currentLayout().formula ~= nil and widget.hasFormula)
    widget.hasReagents = row.recipe.reagents and #row.recipe.reagents > 0 or false
    widget.materialsButton:SetShown(currentLayout().cost ~= nil and widget.hasReagents)

    if row.profit and row.profit ~= 0 then
        local gain = row.profit > 0
        widget.profit:SetTextColor(gain and 0.43 or 1, gain and 0.86 or 0.41, 0.44)
    else
        widget.profit:SetTextColor(0.8, 0.8, 0.8)
    end
    widget:Show()
    if GameTooltip:IsOwned(widget) then showTooltip(widget) end
end

local function matchesView(row)
    return (searchText == "" or normalizeSearch(row.recipe.name):find(searchText, 1, true))
        and (not onlyProfitable or (row.profit and row.profit > 0))
end

local function render(refreshPrices)
    local count, learned, total = 0, 0, 0
    if liveScan then
        local order = {}
        for index, recipe in ipairs(liveScan.recipes) do
            order[index] = index
            if refreshPrices or not liveScan.rows[index] then
                liveScan.rows[index] = evaluate(recipe, liveScan.prices, liveScan.checked)
            end
        end
        local value = sortValues[sortMode()]
        table.sort(order, function(a, b)
            local left = sortValue(liveScan.rows[a], value)
            local right = sortValue(liveScan.rows[b], value)
            if left == right then return a < b end
            return left > right
        end)
        for _, recipeIndex in ipairs(order) do
            local row = liveScan.rows[recipeIndex]
            if matchesView(row) then
                count = count + 1
                renderRow(count, row)
            end
        end
    else
        local ordered = orderedRows()
        total = #ordered
        for _, row in ipairs(ordered) do
            if row.recipe.learned then learned = learned + 1 end
            if matchesView(row) then
                count = count + 1
                renderRow(count, row)
            end
        end
    end
    for index = count + 1, #rows do rows[index]:Hide() end
    list:SetHeight(math.max(1, 32 * count))
    emptyText:SetShown(count == 0 and catalog ~= nil)
    if catalog and count == 0 and not next(selectedCategories()) then
        emptyText:SetText(L["Marca al menos una categoría."])
    else
        emptyText:SetText(L["No hay recetas que coincidan."])
    end
    updateStatus()
    if not scanMessage and total > 0 then
        local stamp = scannedAt and (L[" · Escaneo %s"]):format(scannedAt) or L[" · Abre la subasta para escanear"]
        local visible = count ~= total and (L["%d de %d"]):format(count, total) or tostring(total)
        statusText:SetText((L["%s recetas de %s · %d aprendidas%s"]):format(
            visible, categoriesSummary():lower(), learned, stamp))
    end
end

function addon.SetCompact(value)
    value = value and true or false
    if compact == value then return end
    compact = value
    placeView()
    render()
end

local function reloadCatalog()
    catalog, catalogError = addon.GetRecipes()
end

addon.OnRecipesChanged = function()
    reloadCatalog()
    if view:IsVisible() and not liveScan then
        scanMessage = nil
        render()
    end
end

local function stopScan(reason)
    scanRun = nil
    liveScan = nil
    scanMessage = reason
    render()
end

local function scanRound(run)
    if scanRun ~= run then return end
    if not addon.IsAuctionOpen() then
        stopScan(L["Abre la casa de subastas antes de iniciar el escaneo."])
        return
    end
    reloadCatalog()
    if not catalog or #catalog == 0 then
        stopScan(catalogError or L["Abre Alquimia de tu personaje antes de escanear."])
        return
    end

    local itemIDs, itemRows = {}, {}
    local session = { recipes = {}, prices = run.prices, checked = {}, rows = {} }
    local function addItem(id, index)
        local indices = itemRows[id]
        if not indices then
            indices = {}
            itemRows[id] = indices
            itemIDs[#itemIDs + 1] = id
        end
        if indices[#indices] ~= index then indices[#indices + 1] = index end
    end
    for index, row in ipairs(orderedRows()) do
        local recipe = row.recipe
        session.recipes[index] = recipe
        if not recipe.unavailable then
            addItem(recipe.productID, index)
            for _, material in ipairs(recipe.reagents) do addItem(material.itemID, index) end
        end
        for _, itemID in ipairs(recipe.recipeItemIDs or {}) do addItem(itemID, index) end
    end
    if #itemIDs == 0 then
        stopScan(next(selectedCategories()) and L["No hay recetas de esas categorías con producto y materiales para escanear."]
            or L["Marca al menos una categoría para escanear."])
        return
    end

    run.round = run.round + 1
    run.restarting = nil
    liveScan = session
    render()
    local categories = categoriesSummary():lower()
    local started, errorMessage = addon.ScanPrices(itemIDs, function(done, total, itemID, offers)
        if itemID then
            if offers then session.prices[itemID] = offers end
            session.checked[itemID] = true
            for _, index in ipairs(itemRows[itemID]) do
                session.rows[index] = evaluate(session.recipes[index], session.prices, session.checked)
            end
        end
        local nextItem = itemIDs[done + 1]
        local nextRecipe = nextItem and session.recipes[itemRows[nextItem][1]]
        scanMessage = (L["Vuelta %d (%s) · %d de %d objetos…"]):format(run.round, categories, done, total)
        if nextRecipe then scanMessage = scanMessage .. " · " .. nextRecipe.name end
        if itemID and view:IsVisible() then
            render()
        else
            updateStatus()
        end
    end, function(result, reason)
        if result and next(result) then
            prices, scannedAt = run.prices, date("%H:%M")
        end
        if scanRun ~= run or not addon.IsAuctionOpen() then
            stopScan(reason)
            return
        end
        scanMessage = run.restarting and L["Categorías cambiadas. Reiniciando la vuelta…"]
            or reason or L["Precios actualizados. Iniciando otra vuelta…"]
        updateStatus()
        C_Timer.After(0.05, function() scanRound(run) end)
    end)
    if not started then
        stopScan(errorMessage or L["El juego rechazó el inicio del escaneo."])
    end
end

scanButton:SetScript("OnClick", function()
    if scanRun then
        scanRun = nil
        addon.CancelScan()
        if liveScan then stopScan(L["Escaneo detenido."]) end
        return
    end

    if addon.IsShoppingBusy and addon.IsShoppingBusy() then
        scanMessage = L["Espera a que termine la búsqueda o la compra en curso."]
        updateStatus()
        return
    end
    local run = pausedRun or { round = 0, prices = {} }
    pausedRun = nil
    scanRun = run
    scanRound(run)
    if liveScan and run.round == 1 then scroll:SetVerticalScroll(0) end
end)

function addon.PauseForPurchase()
    if not scanRun then return end
    local offset = scroll:GetVerticalScroll()
    pausedRun, scanRun = scanRun, nil
    addon.CancelScan()
    stopScan(L["Escaneo en pausa mientras revisas la compra."])
    scroll:SetVerticalScroll(offset)
end

local function categoriesChanged()
    if categoryFilter.GenerateMenu then categoryFilter:GenerateMenu() end
    if scanRun then
        -- La vuelta en curso se corta y la siguiente usa solo las categorías marcadas.
        scanRun.restarting = true
        addon.CancelScan()
    end
    scanMessage = scanRun and scanMessage or nil
    render()
    scroll:SetVerticalScroll(0)
end

categoryFilter:SetupMenu(function(_, root)
    root:CreateButton(L["Marcar todas"], function()
        local categories = selectedCategories()
        for _, option in ipairs(categoryOptions) do categories[option[1]] = true end
        categoriesChanged()
        return MenuResponse and MenuResponse.Refresh
    end)
    root:CreateButton(L["Desmarcar todas"], function()
        local categories = selectedCategories()
        for key in pairs(categories) do categories[key] = nil end
        categoriesChanged()
        return MenuResponse and MenuResponse.Refresh
    end)
    for _, option in ipairs(categoryOptions) do
        root:CreateCheckbox(L[option[2]], function(key)
            return selectedCategories()[key] == true
        end, function(key)
            local categories = selectedCategories()
            categories[key] = not categories[key] or nil
            categoriesChanged()
        end, option[1])
    end
end)
if categoryFilter.SetSelectionText then
    categoryFilter:SetSelectionText(function() return categoriesSummary() end)
end

sortFilter:SetupMenu(function(_, root)
    for _, option in ipairs(sortOptions) do
        root:CreateRadio(L[option[2]], function(key) return sortMode() == key end, function(key)
            preferences().sortMode = key
            render()
            scroll:SetVerticalScroll(0)
        end, option[1])
    end
end)

searchBox:HookScript("OnTextChanged", function(input)
    searchText = normalizeSearch(input:GetText() or "")
    render()
    scroll:SetVerticalScroll(0)
end)

feeButton:SetScript("OnClick", function()
    local config = preferences()
    config.neutral = not config.neutral
    render(true)
    if addon.RefreshShopping then addon.RefreshShopping() end
end)
filterButton:SetScript("OnClick", function()
    onlyProfitable = not onlyProfitable
    render()
    scroll:SetVerticalScroll(0)
end)
view:SetScript("OnShow", function()
    reloadCatalog()
    placeView()
    render(true)
    if categoryFilter.GenerateMenu then categoryFilter:GenerateMenu() end
    if sortFilter.GenerateMenu then sortFilter:GenerateMenu() end
end)

local auctionEvents = CreateFrame("Frame")
auctionEvents:RegisterEvent("AUCTION_HOUSE_CLOSED")
auctionEvents:RegisterEvent("AUCTION_HOUSE_DISABLED")
auctionEvents:SetScript("OnEvent", function()
    if pausedRun then
        pausedRun = nil
        stopScan(L["Cerraste la casa de subastas."])
    end
end)

local merchant = CreateFrame("Frame")
merchant:RegisterEvent("MERCHANT_SHOW")
merchant:RegisterEvent("MERCHANT_UPDATE")
merchant:SetScript("OnEvent", function()
    local vendorPrices = preferences().vendorPrices
    for index = 1, GetMerchantNumItems() do
        local info = C_MerchantFrame.GetItemInfo(index)
        local link = GetMerchantItemLink(index)
        local itemID = link and tonumber(link:match("item:(%d+)"))
        if itemID and info and info.numAvailable == -1 and info.isPurchasable
            and not info.hasExtendedCost and not info.currencyID and info.price > 0 and info.stackCount > 0 then
            vendorPrices[itemID] = info.price / info.stackCount
        end
    end
    if view:IsVisible() and (prices or liveScan) then render(true) end
end)

-- Al cambiar de idioma se rehacen los textos fijos y la lista.
addon.OnLanguageChanged(function()
    categoryFilter:SetDefaultText(L["Ninguna categoría"])
    sortFilter:SetDefaultText(L["Ordenar"])
    placeView()
    if categoryFilter.GenerateMenu then categoryFilter:GenerateMenu() end
    if sortFilter.GenerateMenu then sortFilter:GenerateMenu() end
    if view:IsVisible() then
        scanMessage = scanRun and scanMessage or nil
        render(true)
    end
end)

SLASH_PROFITALCHEMY1 = "/alqui"
SLASH_PROFITALCHEMY2 = "/profitalchemy"
SlashCmdList.PROFITALCHEMY = function(message)
    local command = strtrim(message or ""):lower()
    if command == "boton" or command == "botón" then
        if addon.ToggleMinimapButton then addon.ToggleMinimapButton() end
        return
    end
    if command == "registro" or command == "log" then
        if addon.ToggleLog then addon.ToggleLog() end
        return
    end
    if command == "idioma" or command == "language" or command == "lang" then
        if addon.ShowMinimapMenu then addon.ShowMinimapMenu() end
        return
    end
    if command == "__unused__" then
        if addon.ToggleLog then addon.ToggleLog() end
        return
    end
    if addon.Toggle then addon.Toggle() end
end
