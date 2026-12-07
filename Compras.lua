local addonName, addon = ...
local L = addon.L

-- Panel de compras. Calcula qué materiales faltan para N fabricaciones, descontando lo que llevas
-- en las bolsas, y los compra del precio más bajo al siguiente hasta cubrir la cantidad.
-- WoW exige un clic por cada compra (StartCommoditiesPurchase y PlaceBid), así que el botón avanza
-- material por material. La confirmación del precio final se hace sola si no subió.
local current, search, pending, autoConfirmBlocked
local freshnessSeconds = 60
local quoteTimeout = 8
local purchaseTimeout = 15
local rowHeight = 28
local vendorColor = "|cffffa940"
local repaint, refresh

local function money(value)
    return addon.Money(value)
end

-- Formato corto para costes: omite el oro y la plata en cero.
local function shortMoney(amount)
    if not amount then return "—" end
    amount = math.ceil(amount)
    local gold, silver, copper = math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100
    local g = "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11|t"
    local s = "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11|t"
    local c = "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11|t"
    if gold > 0 then return ("%d%s %02d%s %02d%s"):format(gold, g, silver, s, copper, c) end
    if silver > 0 then return ("%d%s %02d%s"):format(silver, s, copper, c) end
    return ("%d%s"):format(copper, c)
end

local function itemName(itemID)
    return C_Item.GetItemNameByID(itemID) or (L["Objeto %d"]):format(itemID)
end

local function itemIcon(itemID)
    local _, _, _, _, icon = C_Item.GetItemInfoInstant(itemID)
    return icon or 134400
end

local function inventoryCount(itemID)
    if C_Item.GetItemCount then return C_Item.GetItemCount(itemID) or 0 end
    return 0
end

-- Materiales de la receta y todos los objetos que hay que consultar (materiales, fórmula y producto).
local function buildItems(recipe)
    local materials, ids, seen = {}, {}, {}
    for _, reagent in ipairs(recipe.reagents or {}) do
        if reagent.itemID and not seen[reagent.itemID] then
            seen[reagent.itemID] = true
            materials[#materials + 1] = { id = reagent.itemID, quantity = reagent.quantity }
            ids[#ids + 1] = reagent.itemID
        end
    end
    for _, itemID in ipairs(recipe.recipeItemIDs or {}) do
        if not seen[itemID] then seen[itemID] = true; ids[#ids + 1] = itemID end
    end
    if recipe.productID and not seen[recipe.productID] then ids[#ids + 1] = recipe.productID end
    return materials, ids
end

local function isCommodity(offers)
    return offers ~= nil and offers[1] ~= nil and offers[1].stackPrice == nil
end

-- Lotes indivisibles: el conjunto más barato que cubre la cantidad (o todos si no alcanza).
local function cheapestLots(lots, wanted)
    local best = { [0] = { cost = 0 } }
    for index, lot in ipairs(lots) do
        for owned = wanted - 1, 0, -1 do
            local base = best[owned]
            if base then
                local quantity = math.min(wanted, owned + lot.quantity)
                local cost = base.cost + lot.stackPrice
                if not best[quantity] or cost < best[quantity].cost then
                    best[quantity] = { cost = cost, lot = index, previous = base }
                end
            end
        end
    end
    if not best[wanted] then return lots end
    local chosen, node = {}, best[wanted]
    while node and node.lot do
        table.insert(chosen, 1, lots[node.lot])
        node = node.previous
    end
    return chosen
end

-- Qué hace falta de un material: necesarias, en bolsas, compradas en esta sesión, y cómo cubrir el resto.
local function planFor(material)
    local plan = { material = material, need = material.quantity * current.crafts, have = inventoryCount(material.id),
        bought = current.bought[material.id] or 0, buyQuantity = 0, buyCost = 0, vendorQuantity = 0, vendorCost = 0,
        short = 0 }
    plan.missing = math.max(0, plan.need - plan.have - plan.bought)
    local offers = current.prices[material.id]
    plan.waiting = not offers and not current.checked[material.id]
    if plan.missing == 0 then return plan end
    local vendor = addon.VendorPrice(material.id)
    if isCommodity(offers) then
        -- Se compran en la subasta las unidades más baratas que en el comerciante: primero el precio
        -- más bajo y, si no alcanza, los siguientes. Lo que falte se compra en el comerciante.
        for _, offer in ipairs(offers) do
            if plan.buyQuantity >= plan.missing or (vendor and offer.unitPrice >= vendor) then break end
            local take = math.min(offer.quantity, plan.missing - plan.buyQuantity)
            plan.buyQuantity = plan.buyQuantity + take
            plan.buyCost = plan.buyCost + take * offer.unitPrice
        end
        plan.buyCost = math.ceil(plan.buyCost)
    elseif offers and offers[1] then
        local usable = {}
        for _, offer in ipairs(offers) do
            if offer.auctionID and offer.stackPrice and not (vendor and offer.unitPrice >= vendor) then
                usable[#usable + 1] = offer
            end
        end
        plan.lots = cheapestLots(usable, plan.missing)
        for _, lot in ipairs(plan.lots) do
            plan.buyQuantity = plan.buyQuantity + lot.quantity
            plan.buyCost = plan.buyCost + lot.stackPrice
        end
    end
    local rest = plan.missing - math.min(plan.buyQuantity, plan.missing)
    if rest > 0 and vendor then
        plan.vendorQuantity, plan.vendorCost = rest, math.ceil(rest * vendor)
    else
        plan.short = rest
    end
    return plan
end

-- Totales para la cantidad de fabricaciones elegida.
local function summary()
    local recipe = current.recipe
    local result = { crafts = current.crafts, units = current.crafts * (recipe.minOutput or 1), fullCost = 0,
        spend = 0, vendorSpend = 0, plans = {} }
    for _, material in ipairs(current.materials) do
        local plan = planFor(material)
        result.plans[#result.plans + 1] = plan
        result.waiting = result.waiting or plan.waiting
        local full = addon.PurchaseCost(current.prices[material.id], plan.need, addon.VendorPrice(material.id))
        if full then result.fullCost = result.fullCost + full else result.unpriced = true end
        result.spend = result.spend + plan.buyCost
        result.vendorSpend = result.vendorSpend + plan.vendorCost
        if plan.missing > 0 then result.missing = true end
        if plan.short > 0 then result.short = true end
    end
    if result.waiting or result.unpriced then result.fullCost = nil end
    local cheapest
    for _, offer in ipairs(recipe.productID and current.prices[recipe.productID] or {}) do
        cheapest = cheapest and math.min(cheapest, offer.unitPrice) or offer.unitPrice
    end
    if cheapest then
        local gross = math.floor(cheapest) * result.units
        result.net = gross - math.floor(gross * addon.Commission() / 100)
        if result.fullCost then result.profit = result.net - result.fullCost end
    end
    return result
end

local function formulaPrice(recipe)
    local best
    for _, itemID in ipairs(recipe.recipeItemIDs or {}) do
        local price = addon.PurchaseCost(current.prices[itemID], 1, addon.VendorPrice(itemID))
        if price and (not best or price < best) then best = price end
    end
    return best
end

function addon.IsShoppingBusy()
    return search ~= nil or pending ~= nil or (current ~= nil and current.run ~= nil)
end

local function setMessage(text)
    if current then current.message = text end
    repaint()
end

local function cancelSearch()
    if search then
        search = nil
        addon.CancelScan()
    end
end

local function refreshWhenIdle(session)
    C_Timer.After(0.5, function()
        if current == session and not pending and not session.run then refresh() end
    end)
end

-- Compra en curso ------------------------------------------------------------------------------------

local function stepLabel(step)
    return (L["%d × %s"]):format(step.quantity, itemName(step.itemID))
end

local function finishRun()
    local session = current
    local run = session.run
    session.run = nil
    local message = run.boughtUnits > 0
        and (L["Listo: compraste %d materiales por %s. Llegan por correo."]):format(run.boughtUnits, money(run.spent))
        or L["No se compró nada."]
    if #run.failures > 0 then message = message .. L[" Sin comprar: "] .. table.concat(run.failures, "; ") .. "." end
    -- Recordatorio de lo que conviene comprar en la tienda.
    local atVendor = {}
    for _, plan in ipairs(summary().plans) do
        if plan.vendorQuantity > 0 then
            atVendor[#atVendor + 1] = (L["%d × %s"]):format(plan.vendorQuantity, itemName(plan.material.id))
        end
    end
    if #atVendor > 0 then
        message = message .. " " .. vendorColor .. L["Al comerciante: "] .. table.concat(atVendor, ", ") .. ".|r"
    end
    session.message, session.notice = message, message
    refreshWhenIdle(session)
    repaint()
end

local function stepDone(success, note)
    local step = pending
    pending = nil
    local run = current and current.run
    if not run or not step then return repaint() end
    if success then
        current.bought[step.itemID] = (current.bought[step.itemID] or 0) + step.quantity
        run.spent = run.spent + (step.total or step.estimate)
        run.boughtUnits = run.boughtUnits + step.quantity
        step.result = "done"
    else
        step.result = "failed"
        run.failures[#run.failures + 1] = itemName(step.itemID) .. (note and (" (" .. note .. ")") or "")
    end
    run.index = run.index + 1
    if run.index > #run.steps then return finishRun() end
    local nextStep = run.steps[run.index]
    setMessage((success and (L["Comprado %s. "]):format(stepLabel(step)) or (L["No se compró %s: %s. "]):format(
        itemName(step.itemID), note or L["error desconocido"])) .. (L["Pulsa «Continuar» para %s."]):format(stepLabel(nextStep)))
end

local function cancelRun(message)
    local step = pending
    pending = nil
    if step and step.kind == "commodity" and step.state ~= "buying" then C_AuctionHouse.CancelCommoditiesPurchase() end
    if current then
        local session = current
        session.run = nil
        session.message = message
        if message then refreshWhenIdle(session) end
    end
    repaint()
end

-- La compra quedó enviada: si no llega respuesta, se da por fallida y se sigue con el siguiente material.
local function watchBuying(step)
    step.state = "buying"
    C_Timer.After(purchaseTimeout, function()
        if pending == step and step.state == "buying" then stepDone(false, L["sin confirmación; revisa el correo"]) end
    end)
end

local function confirmStep()
    local step = pending
    if not step or step.state ~= "confirm" then return end
    if step.total > GetMoney() then return setMessage(L["No tienes oro suficiente."]) end
    watchBuying(step)
    C_AuctionHouse.ConfirmCommoditiesPurchase(step.itemID, step.quantity)
    setMessage((L["Comprando %s…"]):format(stepLabel(step)))
end

-- Se llama desde el clic del botón: WoW exige un clic para iniciar cada compra.
local function startStep()
    local run = current.run
    local step = run.steps[run.index]
    if not step then return finishRun() end
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        return setMessage(L["La subasta está ocupada. Pulsa «Continuar» en un momento."])
    end
    if step.estimate > GetMoney() then
        return setMessage((L["No tienes oro suficiente para %s (%s)."]):format(stepLabel(step), money(step.estimate)))
    end
    pending = step
    if step.kind == "commodity" then
        step.state = "quote"
        C_AuctionHouse.StartCommoditiesPurchase(step.itemID, step.quantity)
        setMessage((L["Consultando el precio final de %s…"]):format(stepLabel(step)))
        C_Timer.After(quoteTimeout, function()
            if pending == step and step.state == "quote" then stepDone(false, L["el servidor no respondió"]) end
        end)
    else
        local live = C_AuctionHouse.GetAuctionInfoByID(step.auctionID)
        if live and live.buyoutAmount ~= step.total then return stepDone(false, L["el lote cambió"]) end
        watchBuying(step)
        C_AuctionHouse.PlaceBid(step.auctionID, step.total)
        setMessage((L["Comprando lote de %s…"]):format(stepLabel(step)))
    end
end

local function buildSteps(result)
    local steps = {}
    for _, plan in ipairs(result.plans) do
        if plan.buyQuantity > 0 then
            if plan.lots then
                for _, lot in ipairs(plan.lots) do
                    steps[#steps + 1] = { kind = "lot", itemID = plan.material.id, auctionID = lot.auctionID,
                        quantity = lot.quantity, total = lot.stackPrice, estimate = lot.stackPrice }
                end
            else
                steps[#steps + 1] = { kind = "commodity", itemID = plan.material.id, quantity = plan.buyQuantity,
                    estimate = plan.buyCost }
            end
        end
    end
    return steps
end

local function buyClicked()
    if not current or pending then return end
    if current.run then return startStep() end
    if not addon.IsAuctionOpen() or not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
        return setMessage(L["Abre la casa de subastas para comprar."])
    end
    if search then return setMessage(L["Espera a que terminen de llegar los precios."]) end
    for _, material in ipairs(current.materials) do
        local checkedAt = current.checked[material.id]
        if checkedAt and GetTime() - checkedAt > freshnessSeconds then
            current.buyHint = true
            return refresh()
        end
    end
    local result = summary()
    if result.waiting then return setMessage(L["Espera a que terminen de llegar los precios."]) end
    local steps = buildSteps(result)
    if #steps == 0 then
        return setMessage(result.missing and L["No hay nada que comprar en la subasta para lo que falta."]
            or L["Ya tienes todos los materiales."])
    end
    if result.spend > GetMoney() then
        return setMessage((L["No tienes oro suficiente: necesitas %s."]):format(money(result.spend)))
    end
    if addon.PauseForPurchase then addon.PauseForPurchase() end
    current.run = { steps = steps, index = 1, spent = 0, boughtUnits = 0, failures = {} }
    startStep()
end

-- Interfaz ------------------------------------------------------------------------------------------

local panel = CreateFrame("Frame", "ProfitAlchemyShopping", addon.View, "BackdropTemplate")
addon.ShoppingPanel = panel
panel:SetWidth(440)
panel:SetPoint("TOPRIGHT", addon.View, "TOPRIGHT", 0, -30)
panel:SetPoint("BOTTOMRIGHT", addon.View, "BOTTOMRIGHT", 0, 0)
panel:EnableMouse(true)
panel:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
panel:SetBackdropColor(0.035, 0.044, 0.06, 0.98)
panel:SetBackdropBorderColor(0.38, 0.45, 0.53, 1)
panel:Hide()

local function label(parent, template, x, y, width, justify)
    local font = parent:CreateFontString(nil, "OVERLAY", template)
    font:SetPoint("TOPLEFT", x, y)
    font:SetJustifyH(justify or "LEFT")
    font:SetWidth(width)
    font:SetWordWrap(false)
    return font
end

local function button(parent, title, x, y, width, height)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetSize(width, height or 22)
    control:SetPoint("TOPLEFT", x, y)
    control:SetText(title)
    return control
end

local function separator(y)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.25, 0.3, 0.36, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 8, y)
    line:SetPoint("TOPRIGHT", -8, y)
end

local function setEnabled(control, enabled)
    if enabled then control:Enable() else control:Disable() end
end

local function colorMoney(amount)
    if not amount then return "—" end
    if amount > 0 then return "|cff6edb70" .. money(amount) .. "|r" end
    if amount < 0 then return "|cffff6a70" .. money(amount) .. "|r" end
    return money(amount)
end

-- Cabecera.
local header = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
header:SetColorTexture(0.07, 0.09, 0.13, 1)
header:SetPoint("TOPLEFT", 1, -1)
header:SetPoint("TOPRIGHT", -1, -1)
header:SetHeight(42)
panel.icon = panel:CreateTexture(nil, "ARTWORK")
panel.icon:SetSize(32, 32)
panel.icon:SetPoint("TOPLEFT", 8, -6)
panel.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
panel.recipe = label(panel, "GameFontNormalLarge", 48, -8, 292)
panel.recipeInfo = label(panel, "GameFontDisableSmall", 48, -27, 292)
panel.close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
panel.close:SetSize(24, 24)
panel.close:SetPoint("TOPRIGHT", -2, -3)
panel.close:SetScript("OnClick", function() addon.CloseShopping() end)
panel.refresh = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
panel.refresh:SetSize(78, 20)
panel.refresh:SetPoint("TOPRIGHT", -28, -11)
addon.Localize(panel.refresh, "Actualizar")
panel.refresh:SetScript("OnClick", function() refresh() end)
separator(-44)

-- Fabricaciones.
addon.Localize(label(panel, "GameFontNormal", 10, -55, 90), "Fabricaciones")
panel.minus = button(panel, "-", 100, -50, 22, 22)
panel.crafts = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
panel.crafts:SetSize(42, 22)
panel.crafts:SetPoint("TOPLEFT", 130, -50)
panel.crafts:SetAutoFocus(false)
panel.crafts:SetNumeric(true)
panel.crafts:SetMaxLetters(4)
panel.crafts:SetJustifyH("CENTER")
panel.plus = button(panel, "+", 176, -50, 22, 22)
panel.units = label(panel, "GameFontHighlightSmall", 206, -56, 224)
separator(-78)

-- Materiales: lo que necesitas, lo que tienes y lo que se compra.
addon.Localize(label(panel, "GameFontNormalSmall", 10, -84, 200), "Materiales")
addon.Localize(label(panel, "GameFontNormalSmall", 260, -84, 154, "RIGHT"), "A comprar")
panel.itemScroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
panel.itemScroll:SetPoint("TOPLEFT", 10, -98)
panel.itemScroll:SetSize(404, rowHeight * 6)
panel.itemBody = CreateFrame("Frame", nil, panel.itemScroll)
panel.itemBody:SetSize(404, 1)
panel.itemScroll:SetScrollChild(panel.itemBody)
panel.items = {}
separator(-272)

-- Resumen.
panel.costLabel = label(panel, "GameFontHighlightSmall", 10, -279, 260)
panel.costValue = label(panel, "GameFontHighlightSmall", 270, -279, 160, "RIGHT")
panel.spendLabel = label(panel, "GameFontNormal", 10, -295, 260)
panel.spendValue = label(panel, "GameFontHighlight", 270, -295, 160, "RIGHT")
panel.saleLabel = label(panel, "GameFontHighlightSmall", 10, -313, 260)
panel.saleValue = label(panel, "GameFontHighlightSmall", 270, -313, 160, "RIGHT")
panel.profitLabel = label(panel, "GameFontNormal", 10, -330, 160)
addon.Localize(panel.profitLabel, "Ganancia")
panel.profitValue = label(panel, "GameFontHighlightLarge", 170, -328, 260, "RIGHT")
panel.perCraft = label(panel, "GameFontDisableSmall", 10, -346, 420, "RIGHT")

panel.buy = button(panel, "", 10, -362, 420, 26)

-- Confirmación cuando el precio final subió (o si WoW pidió confirmar con un clic).
panel.confirm = CreateFrame("Frame", nil, panel, "BackdropTemplate")
panel.confirm:SetPoint("TOPLEFT", 10, -276)
panel.confirm:SetSize(420, 82)
panel.confirm:SetBackdrop({ bgFile = "Interface/Buttons/WHITE8X8", edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
panel.confirm:SetBackdropColor(0.08, 0.1, 0.14, 1)
panel.confirm:SetBackdropBorderColor(0.82, 0.66, 0.22, 1)
panel.confirm:SetFrameLevel(panel:GetFrameLevel() + 10)
panel.confirm.title = label(panel.confirm, "GameFontNormal", 10, -7, 400)
panel.confirm.text = label(panel.confirm, "GameFontHighlightSmall", 10, -24, 400)
panel.confirm.text:SetWordWrap(true)
panel.confirm.text:SetHeight(28)
panel.confirm.text:SetJustifyV("TOP")
panel.confirm.accept = button(panel.confirm, L["Confirmar"], 10, -54, 150, 22)
panel.confirm.skip = button(panel.confirm, L["Saltar"], 166, -54, 100, 22)
panel.confirm.cancel = button(panel.confirm, L["Cancelar todo"], 272, -54, 138, 22)
addon.Localize(panel.confirm.accept, "Confirmar")
addon.Localize(panel.confirm.skip, "Saltar")
addon.Localize(panel.confirm.cancel, "Cancelar todo")
panel.confirm:Hide()

panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
panel.status:SetPoint("BOTTOMLEFT", 10, 4)
panel.status:SetWidth(420)
panel.status:SetHeight(26)
panel.status:SetJustifyH("LEFT")
panel.status:SetJustifyV("BOTTOM")
panel.status:SetWordWrap(true)
panel.status:SetTextColor(0.75, 0.8, 0.85)

local function showMaterialTooltip(row)
    local plan = row.plan
    if not plan or not current then return end
    local itemID = plan.material.id
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetItemByID(itemID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(L["Necesitas"], tostring(plan.need), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["En tus bolsas"], tostring(plan.have), 1, 0.82, 0, 1, 1, 1)
    if plan.bought > 0 then GameTooltip:AddDoubleLine(L["Comprado (en el correo)"], tostring(plan.bought), 1, 0.82, 0, 1, 1, 1) end
    local offers = current.prices[itemID]
    if offers then
        local stock = 0
        for _, offer in ipairs(offers) do stock = stock + offer.quantity end
        GameTooltip:AddDoubleLine(L["En la subasta"], tostring(stock), 1, 0.82, 0, 1, 1, 1)
    end
    local vendor = addon.VendorPrice(itemID)
    if vendor then GameTooltip:AddDoubleLine(L["Comerciante"], money(math.ceil(vendor)) .. L[" c/u"], 1, 0.82, 0, 1, 1, 1) end
    local cheapest = offers and offers[1] and offers[1].unitPrice
    if cheapest then GameTooltip:AddDoubleLine(L["Subasta desde"], money(math.ceil(cheapest)) .. L[" c/u"], 1, 0.82, 0, 1, 1, 1) end
    if vendor then
        if plan.buyQuantity > 0 and plan.vendorQuantity > 0 then
            GameTooltip:AddLine((L["Compra %d en la subasta y %d en el comerciante."]):format(plan.buyQuantity,
                plan.vendorQuantity), 1, 0.66, 0.25, true)
        elseif not cheapest or vendor <= cheapest then
            GameTooltip:AddLine(L["Conviene comprarlo al comerciante."], 1, 0.66, 0.25)
        else
            GameTooltip:AddLine(L["En la subasta está más barato que en el comerciante."], 0.43, 0.86, 0.44)
        end
    end
    GameTooltip:Show()
end

local function materialRow(index)
    local row = panel.items[index]
    if row then return row end
    row = CreateFrame("Frame", nil, panel.itemBody)
    row:SetSize(404, rowHeight)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * rowHeight)
    row:EnableMouse(true)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.03 or 0)
    -- Fondo naranja: este material (o parte de él) conviene comprarlo al comerciante.
    row.vendorTint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.vendorTint:SetAllPoints()
    row.vendorTint:SetColorTexture(1, 0.6, 0.15, 0.16)
    row.vendorTint:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("TOPLEFT", 2, -3)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = label(row, "GameFontHighlightSmall", 30, -3, 236)
    row.detail = label(row, "GameFontDisableSmall", 30, -15, 220)
    row.cost = label(row, "GameFontHighlightSmall", 270, -3, 132, "RIGHT")
    row.state = label(row, "GameFontDisableSmall", 252, -15, 150, "RIGHT")
    row:SetScript("OnEnter", showMaterialTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.items[index] = row
    return row
end

-- Estado de un material dentro de la compra en curso.
local function runState(itemID)
    local run = current.run
    if not run then return end
    local state
    for index, step in ipairs(run.steps) do
        if step.itemID == itemID then
            if step.result == "failed" then return ("|cffff6a70" .. L["no se compró"] .. "|r") end
            if step == pending then return ("|cffffd100" .. L["comprando…"] .. "|r") end
            if step.result ~= "done" then state = index == run.index and ("|cffffd100" .. L["siguiente"] .. "|r") or L["en cola"] end
        end
    end
    return state
end

local function confirmContent(step)
    local lines = { (L["%s por %s (estimado %s)"]):format(stepLabel(step), money(step.total), money(step.estimate)) }
    if step.total > GetMoney() then lines[#lines + 1] = ("|cffff6a70" .. L["No tienes oro suficiente."] .. "|r") end
    local title = step.total > step.estimate and L["|cffff6a70El precio subió.|r Confirma la compra"] or L["Confirma la compra"]
    local remaining = C_AuctionHouse.GetQuoteDurationRemaining and C_AuctionHouse.GetQuoteDurationRemaining()
    if remaining and remaining > 0 then title = title .. (L[" · %d s"]):format(remaining) end
    return title, table.concat(lines, "\n")
end

repaint = function()
    local session = current
    panel.status:SetText(session and session.message or "")
    setEnabled(panel.refresh, session ~= nil and not addon.IsShoppingBusy())
    if not session then return end

    local recipe = session.recipe
    local result = summary()
    local running = session.run ~= nil

    panel.icon:SetTexture(recipe.productID and itemIcon(recipe.productID) or 134400)
    panel.recipe:SetText(recipe.name)
    local yield = tostring(recipe.minOutput or 1)
    if recipe.maxOutput and recipe.minOutput and recipe.maxOutput > recipe.minOutput then
        yield = yield .. "–" .. recipe.maxOutput
    end
    local info = recipe.learned == nil and L["Estado desconocido"]
        or (recipe.learned and ("|cff6edb70" .. L["Aprendida"] .. "|r") or ("|cffff6a70" .. L["Sin aprender"] .. "|r"))
    info = info .. (L["  ·  rinde %s"]):format(yield)
    local formula = not recipe.learned and formulaPrice(recipe)
    if formula then info = info .. L["  ·  fórmula "] .. shortMoney(formula) end
    panel.recipeInfo:SetText(info)

    if not panel.crafts:HasFocus() then panel.crafts:SetText(tostring(session.crafts)) end
    setEnabled(panel.minus, session.crafts > 1 and not running)
    setEnabled(panel.plus, not running)
    if panel.crafts.SetEnabled then panel.crafts:SetEnabled(not running) end
    panel.units:SetText((L["= %d unidades"]):format(result.units))

    panel.itemBody:SetHeight(math.max(1, #result.plans * rowHeight))
    for index, plan in ipairs(result.plans) do
        local row = materialRow(index)
        row.plan = plan
        local itemID = plan.material.id
        local vendor = addon.VendorPrice(itemID)
        -- Naranja completo solo si todo lo que falta conviene comprarlo al comerciante.
        local atVendor = plan.vendorQuantity > 0 and plan.buyQuantity == 0
        row.icon:SetTexture(itemIcon(itemID))
        row.name:SetText(atVendor and (vendorColor .. itemName(itemID) .. "|r") or itemName(itemID))
        row.vendorTint:SetShown(atVendor)
        local detail = (L["Necesitas %d · tienes %d"]):format(plan.need, plan.have)
        if plan.bought > 0 then detail = detail .. (L[" · comprado %d"]):format(plan.bought) end
        if plan.missing > 0 and not plan.waiting then detail = detail .. (L[" · faltan %d"]):format(plan.missing) end
        row.detail:SetText(detail)
        local state = runState(itemID)
        if plan.missing == 0 then
            row.cost:SetText("")
            row.state:SetText(state or ("|cff6edb70" .. L["completo"] .. "|r"))
        elseif plan.waiting then
            row.cost:SetText("|cff8899aa…|r")
            row.state:SetText(L["buscando"])
        else
            local source
            if plan.vendorQuantity > 0 and plan.buyQuantity > 0 then
                source = (L["%d subasta · %s%d comerciante|r"]):format(plan.buyQuantity, vendorColor, plan.vendorQuantity)
            elseif atVendor then
                source = vendorColor .. (L["comerciante · %s c/u|r"]):format(shortMoney(vendor))
            elseif plan.buyQuantity > 0 and vendor then
                source = ("|cff6edb70" .. L["subasta (más barato)"] .. "|r")
            elseif plan.buyQuantity > 0 then
                source = L["subasta"]
            end
            if plan.short > 0 then
                source = (source and source .. " · " or "") .. (("|cffff6a70" .. L["faltan %d"] .. "|r")):format(plan.short)
            end
            row.cost:SetText(plan.buyQuantity > 0 and shortMoney(plan.buyCost)
                or (atVendor and vendorColor .. shortMoney(plan.vendorCost) .. "|r" or ("|cffff6a70" .. L["sin stock"] .. "|r")))
            row.state:SetText(state or source or "")
        end
        row:Show()
    end
    for index = #result.plans + 1, #panel.items do panel.items[index]:Hide() end

    panel.costLabel:SetText((L["Coste de materiales (%d %s)"]):format(result.crafts,
        result.crafts == 1 and L["fabricación"] or L["fabricaciones"]))
    panel.costValue:SetText(result.waiting and ("|cff8899aa" .. L["buscando…"] .. "|r")
        or (result.fullCost and money(result.fullCost) or ("|cffff6a70" .. L["sin precio completo"] .. "|r")))
    panel.spendLabel:SetText(result.vendorSpend > 0
        and (L["A gastar en subasta %s(+ %s comerciante)|r"]):format(vendorColor, shortMoney(result.vendorSpend))
        or L["A gastar en la subasta"])
    panel.spendValue:SetText(money(result.spend))
    panel.saleLabel:SetText((L["Venta neta de %d u. (comisión %d %%)"]):format(result.units, addon.Commission()))
    panel.saleValue:SetText(result.net and money(result.net) or ("|cff8899aa" .. L["sin precio del producto"] .. "|r"))
    panel.profitValue:SetText(colorMoney(result.profit))
    panel.perCraft:SetText(result.profit and result.crafts > 1
        and (L["%s por fabricación"]):format(money(math.floor(result.profit / result.crafts))) or "")

    local step = pending
    local confirming = step ~= nil and step.state == "confirm"
    panel.confirm:SetShown(confirming)
    if confirming then
        local title, text = confirmContent(step)
        panel.confirm.title:SetText(title)
        panel.confirm.text:SetText(text)
        setEnabled(panel.confirm.accept, step.total <= GetMoney())
    end

    local run = session.run
    if step then
        panel.buy:SetText(confirming and L["Esperando tu confirmación"] or (L["Comprando %s…"]):format(stepLabel(step)))
        panel.buy:Disable()
    elseif run then
        local nextStep = run.steps[run.index]
        panel.buy:SetText((L["Continuar (%d/%d): %s · %s"]):format(run.index, #run.steps, stepLabel(nextStep),
            shortMoney(nextStep.estimate)))
        panel.buy:Enable()
    elseif search or result.waiting then
        panel.buy:SetText(L["Buscando precios…"])
        panel.buy:Disable()
    elseif not result.missing then
        panel.buy:SetText(L["Ya tienes todos los materiales"])
        panel.buy:Disable()
    elseif result.spend == 0 then
        panel.buy:SetText(result.vendorSpend > 0 and (vendorColor .. L["Lo que falta, cómpralo al comerciante|r"])
            or L["No hay stock en la subasta"])
        panel.buy:Disable()
    else
        panel.buy:SetText((L["Comprar materiales · %s"]):format(shortMoney(result.spend)))
        panel.buy:Enable()
    end
end

panel.buy:SetScript("OnClick", buyClicked)
panel.confirm.accept:SetScript("OnClick", confirmStep)
panel.confirm.skip:SetScript("OnClick", function()
    if pending and pending.kind == "commodity" then C_AuctionHouse.CancelCommoditiesPurchase() end
    stepDone(false, L["saltado"])
end)
panel.confirm.cancel:SetScript("OnClick", function() cancelRun(L["Compra cancelada."]) end)

local function setCrafts(value)
    if not current or current.run then return end
    value = math.max(1, math.min(9999, math.floor(value)))
    current.crafts = value
    addon.Preferences().crafts = value
    panel.crafts:SetText(tostring(value))
    repaint()
end
panel.minus:SetScript("OnClick", function()
    if current then setCrafts(current.crafts - (IsShiftKeyDown() and 10 or 1)) end
end)
panel.plus:SetScript("OnClick", function()
    if current then setCrafts(current.crafts + (IsShiftKeyDown() and 10 or 1)) end
end)
panel.crafts:HookScript("OnTextChanged", function(self)
    local value = tonumber(self:GetText())
    if current and not current.run and value and value >= 1 and value ~= current.crafts then
        current.crafts = value
        addon.Preferences().crafts = value
        repaint()
    end
end)
panel.crafts:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
panel.crafts:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
panel.crafts:SetScript("OnEditFocusLost", function(self)
    self:SetText(tostring(current and current.crafts or 1))
end)

local sinceTick = 0
panel.confirm:SetScript("OnUpdate", function(_, elapsed)
    sinceTick = sinceTick + elapsed
    if sinceTick < 0.5 then return end
    sinceTick = 0
    local step = pending
    if step and step.state == "confirm" then
        local remaining = C_AuctionHouse.GetQuoteDurationRemaining and C_AuctionHouse.GetQuoteDurationRemaining()
        if remaining == 0 then
            stepDone(false, L["la cotización venció"])
        else
            local title, text = confirmContent(step)
            panel.confirm.title:SetText(title)
            panel.confirm.text:SetText(text)
        end
    end
end)

panel:SetScript("OnShow", function() addon.SetCompact(true) end)
panel:SetScript("OnHide", function(self)
    if pending or (current and current.run) then cancelRun(nil) end
    cancelSearch()
    -- Si se ocultó la vista o la subasta, el panel sigue marcado como visible y se conserva.
    if not self:IsShown() then
        current = nil
        addon.SetCompact(false)
    end
end)

refresh = function()
    local session = current
    if not session or pending or session.run then return end
    cancelSearch()
    -- Compras y el escaneo general comparten la cola de consultas.
    if addon.PauseForPurchase then addon.PauseForPurchase() end
    local ids = session.ids
    session.prices, session.checked = {}, {}
    session.message = #ids > 0 and L["Buscando en la casa de subastas…"] or L["Esta receta no tiene objetos consultables."]
    if #ids == 0 then repaint(); return end

    local request = {}
    search = request
    local started, reason = addon.ScanPrices(ids, function(done, total, itemID, offers)
        if search ~= request then return end
        if itemID then
            session.prices[itemID] = offers
            session.checked[itemID] = GetTime()
        end
        session.message = (session.notice and session.notice .. " " or "")
            .. (L["Buscando %d de %d objetos…"]):format(done, total)
        repaint()
    end, function(_, errorText)
        if search ~= request then return end
        search = nil
        session.message = errorText or session.notice or (session.buyHint
            and L["Precios actualizados. Vuelve a pulsar «Comprar materiales»."] or L["Precios de subasta actualizados."])
        session.buyHint, session.notice = nil, nil
        repaint()
    end)
    if not started then
        search = nil
        session.message = reason or L["No se recibió respuesta de la subasta."]
        repaint()
    end
end

function addon.ShowShopping(recipe)
    if not recipe then return false end
    if pending or (current and current.run) then
        return false, L["Termina o cancela la compra en curso antes de elegir otra receta."]
    end
    if current and current.recipe.id == recipe.id then
        panel:Show()
        if not search and not next(current.checked) then refresh() end
        return true
    end
    cancelSearch()
    local materials, ids = buildItems(recipe)
    local saved = tonumber(addon.Preferences().crafts)
    current = { recipe = recipe, materials = materials, ids = ids, bought = {},
        crafts = saved and saved >= 1 and saved or 1, prices = {}, checked = {} }
    panel:Show()
    panel.itemScroll:SetVerticalScroll(0)
    refresh()
    return true
end

function addon.CloseShopping()
    if pending or (current and current.run) then cancelRun(nil) end
    cancelSearch()
    current = nil
    panel:Hide()
    addon.SetCompact(false)
end

function addon.RefreshShopping()
    if current then repaint() end
end
addon.OnLanguageChanged(addon.RefreshShopping)

local events = CreateFrame("Frame")
addon.ListenEvents(events, "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
    "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR", "AUCTION_HOUSE_CLOSED", "PLAYER_MONEY",
    "BAG_UPDATE_DELAYED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "AUCTION_HOUSE_CLOSED" then
        pending = nil
        if current then current.run = nil end
        return
    end
    if event == "PLAYER_MONEY" or event == "BAG_UPDATE_DELAYED" then
        if current then repaint() end
        return
    end
    local step = pending
    if not step then return end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local blockedAddon, blockedFunction = ...
        -- Si este cliente exige un clic también para confirmar, se pide confirmación manual.
        if blockedAddon == addonName and tostring(blockedFunction):find("ConfirmCommoditiesPurchase", 1, true)
            and step.kind == "commodity" and step.state == "buying" then
            autoConfirmBlocked = true
            step.state = "confirm"
            setMessage(L["WoW pide confirmar cada compra con un clic."])
        end
        return
    end
    if step.kind == "commodity" then
        if event == "COMMODITY_PRICE_UPDATED" and step.state == "quote" then
            local unitPrice, totalPrice = ...
            step.unitPrice, step.total = unitPrice, totalPrice
            if totalPrice <= step.estimate and totalPrice <= GetMoney() and not autoConfirmBlocked then
                watchBuying(step)
                C_AuctionHouse.ConfirmCommoditiesPurchase(step.itemID, step.quantity)
                setMessage((L["Comprando %s por %s…"]):format(stepLabel(step), money(totalPrice)))
            else
                step.state = "confirm"
                setMessage(totalPrice > step.estimate and L["El precio final es mayor que el estimado."]
                    or L["Confirma la compra."])
            end
        elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
            stepDone(false, L["el precio ya no está disponible"])
        elseif event == "COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND" then
            stepDone(false, L["solo quedan ofertas tuyas"])
        elseif event == "COMMODITY_PURCHASE_SUCCEEDED" and step.state == "buying" then
            stepDone(true)
        elseif event == "COMMODITY_PURCHASE_FAILED" then
            stepDone(false, L["la compra falló"])
        end
    elseif step.state == "buying" then
        if event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and ... == step.auctionID then
            stepDone(true)
        elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
            stepDone(false, L["la subasta rechazó el lote"])
        end
    end
end)
