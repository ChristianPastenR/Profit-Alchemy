local _, addon = ...
local L = addon.L

local auction = C_AuctionHouse
local frame = CreateFrame("Frame")
local open
local scan
local nextRequestAt = 0
local requestInterval = 0.61 -- El cliente permite hasta 100 consultas por minuto.
local responseTimeout = 6
local keyTimeout = 5
local itemTimeout = 20
-- Tras la respuesta del servidor se espera un instante por el evento de resultados.
-- En Forever un objeto sin ofertas puede responder sin ningún evento de resultados.
local answerGrace = 0.35
local emptyAnswersNeeded = 2

local function finish(reason)
    local finished = scan
    scan = nil
    frame:SetScript("OnUpdate", nil)
    finished.onDone(finished.prices, reason)
end

local function completeItem(offers)
    local current = scan
    local itemID = current.itemID
    current.prices[itemID] = offers
    if not offers then
        current.missing = current.missing + 1
    end

    current.done = current.done + 1
    current.itemID = nil
    current.itemKey = nil
    current.phase = "next"
    current.pollAt = 0
    current.onProgress(current.done, #current.ids, itemID, offers)
    if scan == current and current.done == #current.ids then
        local reason = current.missing > 0
            and (L["Sin respuesta confirmada para %d artículos."]):format(current.missing)
        finish(reason or nil)
    end
end

local function collectOffers(itemID, itemKey, commodity, count)
    local offers = {}
    for index = 1, count do
        if commodity then
            local row = auction.GetCommoditySearchResultInfo(itemID, index)
            if not row then
                return
            end
            local quantity = row.quantity - (row.numOwnerItems or 0)
            if not row.containsAccountItem and quantity > 0 and row.unitPrice > 0 then
                offers[#offers + 1] = { quantity = quantity, unitPrice = row.unitPrice }
            end
        else
            local row = auction.GetItemSearchResultInfo(itemKey, index)
            if not row then
                return
            end
            if not row.containsOwnerItem and not row.containsAccountItem
                and row.quantity > 0 and row.buyoutAmount and row.buyoutAmount > 0 then
                local auctionID = row.auctionID
                offers[#offers + 1] = {
                    quantity = row.quantity,
                    unitPrice = row.buyoutAmount / row.quantity,
                    stackPrice = row.buyoutAmount,
                    auctionID = auctionID and auctionID > 0 and auctionID or nil,
                }
            end
        end
    end
    table.sort(offers, function(left, right)
        return left.unitPrice < right.unitPrice
    end)
    return offers
end

local function readResults(commodity)
    local current = scan
    if not auction.HasSearchResults(current.itemKey) then
        return
    end
    local full, count
    if commodity then
        full = auction.HasFullCommoditySearchResults(current.itemID)
        count = auction.GetNumCommoditySearchResults(current.itemID)
    else
        full = auction.HasFullItemSearchResults(current.itemKey)
        count = auction.GetNumItemSearchResults(current.itemKey)
    end

    if full then
        completeItem(collectOffers(current.itemID, current.itemKey, commodity, count))
    elseif count > 0 and (current.phase == "initial" or current.phase == "page") then
        current.phase = "more"
        current.commodity = commodity
        current.pollAt = 0
    end
end

-- El servidor respondió a la consulta inicial sin un evento de resultados para este objeto.
local function settleAnswer(current)
    current.answeredAt = nil
    readResults(current.commodity)
    if scan ~= current or current.phase ~= "initial" then
        return
    end
    current.emptyAnswers = current.emptyAnswers + 1
    if current.emptyAnswers >= emptyAnswersNeeded then
        completeItem({})
    else
        current.phase = "new"
        current.pollAt = 0
    end
end

local function keysMatch(left, right)
    return type(left) == "table" and left.itemID == right.itemID and left.itemLevel == right.itemLevel
        and left.itemSuffix == right.itemSuffix and left.battlePetSpeciesID == right.battlePetSpeciesID
end

local function beginItem(current, now)
    current.itemID = current.ids[current.done + 1]
    current.itemKey = auction.MakeItemKey(current.itemID)
    current.itemDeadline = now + itemTimeout
    current.keyDeadline = now + keyTimeout
    current.phase = "new"
    current.attempts = 0
    current.emptyAnswers = 0
    current.answeredAt = nil
    current.commodity = nil
end

local function pump()
    local current = scan
    local now = GetTime()
    if now < current.pollAt then
        return
    end

    if not current.itemKey then
        beginItem(current, now)
    elseif now >= current.itemDeadline then
        completeItem(nil)
        return
    end

    if current.phase == "initial" or current.phase == "page" then
        if current.phase == "initial" and current.answeredAt then
            if now >= current.answeredAt + answerGrace then
                settleAnswer(current)
            else
                current.pollAt = current.answeredAt + answerGrace
            end
            return
        end
        if now < current.deadline then
            current.pollAt = math.min(current.deadline, current.itemDeadline)
            return
        end
        if current.attempts >= 2 then
            completeItem(nil)
            return
        end
        current.phase = "new"
    end

    if now < nextRequestAt then
        current.pollAt = math.min(nextRequestAt, current.itemDeadline)
        return
    end
    if not auction.IsThrottledMessageSystemReady() then
        current.pollAt = math.min(now + 0.04, current.itemDeadline)
        return
    end

    local initial = current.phase == "new"
    local keyInfo = initial and auction.GetItemKeyInfo(current.itemKey)
    if initial and not keyInfo then
        if now >= current.keyDeadline then
            completeItem(nil)
        else
            current.pollAt = math.min(now + 0.1, current.itemDeadline)
        end
        return
    end

    current.deadline = now + responseTimeout
    current.pollAt = math.min(current.deadline, current.itemDeadline)
    nextRequestAt = now + requestInterval
    if initial then
        current.phase = "initial"
        current.attempts = current.attempts + 1
        current.matchedCommodity = false
        current.answeredAt = nil
        current.commodity = keyInfo.isCommodity and true or false
        auction.SendSearchQuery(current.itemKey, {}, true)
    else
        current.phase = "page"
        local full
        if current.commodity then
            full = auction.RequestMoreCommoditySearchResults(current.itemID)
        else
            full = auction.RequestMoreItemSearchResults(current.itemKey)
        end
        if full and scan == current and current.phase == "page" then
            readResults(current.commodity)
        end
    end
end

frame:SetScript("OnEvent", function(_, event, item)
    if event == "AUCTION_HOUSE_SHOW" then
        open = true
        return
    end
    if event == "AUCTION_HOUSE_CLOSED" or event == "AUCTION_HOUSE_DISABLED" then
        open = false
        if scan then
            finish(L["Escaneo interrumpido al cerrar la casa de subastas."])
        end
        return
    end

    if not scan or (scan.phase ~= "initial" and scan.phase ~= "page") then
        return
    end

    if event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" then
        if scan.phase == "initial" and not scan.answeredAt then
            scan.answeredAt = GetTime()
            scan.pollAt = math.min(scan.pollAt, scan.answeredAt + answerGrace)
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        -- La consulta se descartó en la cola del cliente: se repite sin contarla como intento.
        if scan.phase == "initial" then
            scan.attempts = scan.attempts - 1
            scan.phase = "new"
        else
            scan.phase = "more"
        end
        scan.answeredAt = nil
        scan.pollAt = 0
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED" then
        if item == scan.itemID then
            scan.matchedCommodity = true
            readResults(true)
        end
    elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
        if scan.matchedCommodity then
            readResults(true)
        end
    elseif keysMatch(item, scan.itemKey) then
        readResults(false)
    end
end)

-- Un evento que este cliente no conozca no debe impedir que se registren los demás.
local function listen(target, ...)
    for index = 1, select("#", ...) do
        pcall(target.RegisterEvent, target, (select(index, ...)))
    end
end
addon.ListenEvents = listen

if auction then
    listen(frame, "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_DISABLED",
        "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_RECEIVED",
        "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
        "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
end

function addon.IsAuctionOpen()
    if open == nil then
        return AuctionHouseFrame and AuctionHouseFrame:IsShown() or false
    end
    return open
end

function addon.ScanPrices(itemIDs, onProgress, onDone)
    if not auction or not auction.SendSearchQuery then
        return nil, L["La API de subastas no está disponible."]
    end
    if scan then
        return nil, L["Ya hay un escaneo en curso."]
    end
    if not addon.IsAuctionOpen() then
        return nil, L["Abre la casa de subastas para escanear."]
    end
    if #itemIDs == 0 then
        return nil, L["No hay artículos para escanear."]
    end

    scan = {
        ids = itemIDs,
        prices = {},
        done = 0,
        missing = 0,
        pollAt = 0,
        onProgress = onProgress,
        onDone = onDone,
    }
    frame:SetScript("OnUpdate", pump)
    onProgress(0, #itemIDs)
    return true
end

function addon.CancelScan()
    if scan then
        finish(L["Escaneo cancelado."])
    end
end
