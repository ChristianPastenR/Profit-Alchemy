local _, addon = ...
local L = addon.L

local trade = C_TradeSkillUI
local alchemySkillLine = 171
local catalogVersion = 3

-- Hechizos de las transmutaciones menores y mayores en Forever.
local transmutationSpellIDs = {
    [11479] = true, [11480] = true,
    [17187] = true,
    [17559] = true, [17560] = true, [17561] = true, [17562] = true,
    [17563] = true, [17564] = true, [17565] = true, [17566] = true,
    [25146] = true,
    [1317279] = true,
}

-- Fórmulas enseñadas por objetos y vínculo de ItemSparse (Forever 1.60.1.71309).
-- La ficha de la fórmula 288206 confirma que puede comerciarse aunque su fila no esté en ItemSparse.
local recipeItems = {
    [2333] = {3396},
    [2335] = {2555},
    [3172] = {3393},
    [3174] = {3394},
    [3175] = {3395},
    [3188] = {6211},
    [3230] = {2553},
    [3450] = {3830},
    [3451] = {3831},
    [3453] = {3832},
    [4942] = {4624},
    [6617] = {5640},
    [6618] = {5643},
    [6624] = {5642},
    [8240] = {6663},
    [11447] = {288206},
    [11453] = {9293},
    [11456] = {10644},
    [11458] = {9294},
    [11459] = {9303},
    [11464] = {9295},
    [11466] = {9296},
    [11468] = {9297},
    [11472] = {9298},
    [11476] = {9301},
    [11479] = {9304},
    [17187] = {12958},
    [17552] = {13476},
    [17553] = {13477},
    [17554] = {13478},
    [17555] = {13479},
    [17557] = {13481},
    [17563] = {13486},
    [17564] = {13487},
    [17565] = {13488},
    [17566] = {13489},
    [17570] = {13490},
    [17571] = {13491},
    [17572] = {13492},
    [17573] = {13493},
    [17574] = {13494},
    [17575] = {13495},
    [17576] = {13496},
    [17577] = {13497},
    [17578] = {13499},
    [17579] = {13500},
    [17634] = {13518},
    [17635] = {13519},
    [17636] = {13520},
    [17637] = {13521},
    [17638] = {13522},
    [21923] = {17709},
    [22732] = {18257},
    [26277] = {21547},
    [426607] = {210709},
    [1250776] = {250363},
    [1250779] = {250366},
    [1250781] = {250368},
    [1250783] = {250370},
    [1250788] = {250375},
    [1250793] = {250380},
    [1250795] = {250382},
    [1250798] = {250385},
    [1250802] = {250389},
    [1251729] = {250976},
    [1251730] = {250977},
    [1251733] = {250980},
    [1251735] = {250982},
    [1251736] = {250983},
    [1251739] = {250986},
    [1251741] = {250988},
    [1251742] = {250989},
    [1251745] = {250992},
    [1263005] = {273085},
    [1263078] = {273112},
    [1317279] = {284871},
}

local alchemyCategories = {
    [2424] = "other", [2436] = "other", [2448] = "other",
    [2449] = "potion", [2450] = "elixir", [2451] = "flask",
    [2452] = "transmutation", [2453] = "other", [2454] = "other",
    [2455] = "other", [2607] = "other", [2620] = "transmutation",
    [2621] = "potion", [2651] = "potion",
}

-- Diferencias entre la categoría de receta y la subclase del producto en el mismo cliente.
local cachedCategoryOverrides = {
    [2365] = "potion",
    [3453] = "potion",
    [7179] = "potion",
    [11447] = "potion",
    [11451] = "potion",
    [11460] = "potion",
    [11468] = "potion",
    [11478] = "potion",
    [12609] = "potion",
    [22808] = "potion",
    [439960] = "other",
    [1250775] = "potion",
    [1250776] = "potion",
}

local consumableCategories = {
    [1] = "potion",
    [2] = "elixir",
    [3] = "flask",
    [13] = "potion",
}

local refreshing = false
local professionOpen = false
local capturedThisOpen = false
local filtersBlockCapture = false

local function RecipeCategory(recipe, categoryID)
    if recipe.isTransmutation then
        return "transmutation"
    end
    local category = alchemyCategories[categoryID] or cachedCategoryOverrides[recipe.id]
    if category then
        return category
    end
    if recipe.productID and C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(recipe.productID)
        if classID == Enum.ItemClass.Consumable then
            return consumableCategories[subclassID] or "other"
        end
    end
    return "other"
end

local function MakeRecipe(recipeID, info, transmutationCategories)
    local categoryID = info and info.categoryID
    local recipe = {
        id = recipeID,
        name = info and info.name or C_Spell.GetSpellName(recipeID) or (L["Receta "] .. recipeID),
        isTransmutation = transmutationSpellIDs[recipeID] == true
            or alchemyCategories[categoryID] == "transmutation" or transmutationCategories[categoryID] == true,
        recipeItemIDs = recipeItems[recipeID],
        reagents = {},
    }
    recipe.category = RecipeCategory(recipe, categoryID)
    if not info then
        recipe.unavailable = "Datos de receta sin cargar"
        return recipe
    end

    recipe.learned = info.learned
    local schematic = trade.GetRecipeSchematic(recipeID, false)
    if not schematic then
        recipe.unavailable = "Materiales sin datos"
        return recipe
    end

    recipe.productID = schematic.outputItemID
    if not recipe.productID then
        local output = trade.GetRecipeOutputItemData(recipeID)
        recipe.productID = output and output.itemID
    end
    if not alchemyCategories[categoryID] then
        recipe.category = RecipeCategory(recipe, categoryID)
    end
    recipe.minOutput = schematic.quantityMin
    recipe.maxOutput = schematic.quantityMax
    if not recipe.productID or recipe.productID <= 0 or not recipe.minOutput or recipe.minOutput <= 0 then
        recipe.unavailable = "Sin producto subastable identificado"
    elseif info.qualityItemIDs and #info.qualityItemIDs > 1 then
        recipe.unavailable = "Producto con varias calidades"
    elseif info.isSalvageRecipe then
        recipe.unavailable = "Depende del objeto que se desguace"
    end

    local quantities = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local quantity = slot.quantityRequired
        if quantity > 0 and (slot.required or slot.reagentType == Enum.CraftingReagentType.Basic) then
            local itemID = slot.reagents[1] and slot.reagents[1].itemID
            if not itemID or itemID <= 0 then
                recipe.unavailable = recipe.unavailable or "Requiere un material no valorable"
            elseif #slot.reagents > 1 then
                recipe.unavailable = recipe.unavailable or "Requiere elegir entre varios materiales"
            else
                quantities[itemID] = (quantities[itemID] or 0) + quantity
            end
        end
    end
    for itemID, quantity in pairs(quantities) do
        recipe.reagents[#recipe.reagents + 1] = {itemID = itemID, quantity = quantity}
    end
    table.sort(recipe.reagents, function(a, b) return a.itemID < b.itemID end)

    return recipe
end

local function SavedRecipes()
    local saved = ProfitAlchemyRecipes
    if type(saved) ~= "table" or saved.locale ~= GetLocale()
        or type(saved.recipes) ~= "table" or #saved.recipes == 0 then
        return nil
    end
    if saved.version == 1 or saved.version == 2 then
        for _, recipe in ipairs(saved.recipes) do
            if saved.version == 1 then
                recipe.isTransmutation = transmutationSpellIDs[recipe.id] == true
            end
            recipe.category = RecipeCategory(recipe)
            recipe.recipeItemIDs = recipeItems[recipe.id]
        end
        saved.version = catalogVersion
    end
    if saved.version == catalogVersion then
        return saved.recipes
    end
end

local function SameRecipes(previous, current)
    if not previous or #previous ~= #current then
        return false
    end
    for i, recipe in ipairs(current) do
        local old = previous[i]
        if old.id ~= recipe.id or old.name ~= recipe.name or old.learned ~= recipe.learned
            or old.productID ~= recipe.productID or old.minOutput ~= recipe.minOutput
            or old.maxOutput ~= recipe.maxOutput or old.unavailable ~= recipe.unavailable
            or old.isTransmutation ~= recipe.isTransmutation or old.category ~= recipe.category
            or #old.reagents ~= #recipe.reagents then
            return false
        end
        for j, reagent in ipairs(recipe.reagents) do
            local oldReagent = old.reagents[j]
            if oldReagent.itemID ~= reagent.itemID or oldReagent.quantity ~= reagent.quantity then
                return false
            end
        end
    end
    return true
end

local function SaveRecipes(recipes)
    ProfitAlchemyRecipes = {version = catalogVersion, locale = GetLocale(), recipes = recipes}
    if addon.OnRecipesChanged then
        addon.OnRecipesChanged()
    end
end

local function ReadRecipeIDs()
    if trade.GetAllRecipeIDs then
        local ids = trade.GetAllRecipeIDs()
        if ids and next(ids) then
            return ids
        end
    end

    if not Professions or not Professions.AreAllSourcesUnfiltered or not trade.GetFilteredRecipeIDs then
        return nil
    end
    local search = trade.GetRecipeItemNameFilter()
    local minLevel, maxLevel
    if trade.GetRecipeItemLevelFilter then
        minLevel, maxLevel = trade.GetRecipeItemLevelFilter()
    end
    filtersBlockCapture = (search and search ~= "") or (minLevel and minLevel > 0)
        or (maxLevel and maxLevel > 0) or trade.GetOnlyShowMakeableRecipes()
        or trade.GetOnlyShowSkillUpRecipes() or trade.GetOnlyShowFirstCraftRecipes()
        or trade.AreAnyInventorySlotsFiltered() or trade.AnyRecipeCategoriesFiltered()
        or not Professions.AreAllSourcesUnfiltered()
    if filtersBlockCapture then
        return nil
    end

    local showLearned = trade.GetShowLearned()
    local showUnlearned = trade.GetShowUnlearned()
    if not showLearned then
        trade.SetShowLearned(true)
    end
    if not showUnlearned then
        trade.SetShowUnlearned(true)
    end
    local read, ids = pcall(trade.GetFilteredRecipeIDs)
    if not showUnlearned then
        trade.SetShowUnlearned(false)
    end
    if not showLearned then
        trade.SetShowLearned(false)
    end
    return read and ids or nil
end

local function RefreshRecipes()
    if not professionOpen or trade.IsDataSourceChanging() or trade.IsTradeSkillLinked()
        or trade.IsTradeSkillGuild() or trade.IsNPCCrafting()
        or (trade.IsTradeSkillReady and not trade.IsTradeSkillReady()) then
        return
    end
    local profession = trade.GetBaseProfessionInfo()
    if not profession or (profession.professionID ~= alchemySkillLine
        and profession.profession ~= Enum.Profession.Alchemy) then
        return
    end

    local ids = ReadRecipeIDs()
    if not ids then
        return
    end
    local transmutationCategories = {}
    for recipeID in pairs(transmutationSpellIDs) do
        local info = trade.GetRecipeInfo(recipeID)
        if info and info.categoryID and info.categoryID > 0 then
            transmutationCategories[info.categoryID] = true
        end
    end

    local recipes, seen = {}, {}
    local hasRecipeInfo = false
    for _, recipeID in pairs(ids) do
        if not seen[recipeID] then
            seen[recipeID] = true
            local skillLineID, _, parentSkillLineID
            if trade.GetTradeSkillLineForRecipe then
                skillLineID, _, parentSkillLineID = trade.GetTradeSkillLineForRecipe(recipeID)
            end
            local baseSkillLine = parentSkillLineID and parentSkillLineID > 0 and parentSkillLineID or skillLineID
            if not baseSkillLine or baseSkillLine <= 0 or baseSkillLine == alchemySkillLine
                or baseSkillLine == profession.professionID then
                local info = trade.GetRecipeInfo(recipeID)
                if not info or not info.isDummyRecipe then
                    recipes[#recipes + 1] = MakeRecipe(recipeID, info, transmutationCategories)
                    hasRecipeInfo = hasRecipeInfo or info ~= nil
                end
            end
        end
    end
    if not hasRecipeInfo then
        return
    end
    table.sort(recipes, function(a, b) return a.id < b.id end)
    capturedThisOpen = true
    if SameRecipes(SavedRecipes(), recipes) then
        return
    end

    SaveRecipes(recipes)
end

local function MarkLearned(recipeID, baseRecipeID)
    local previous = SavedRecipes()
    if not previous then
        return
    end
    for index, recipe in ipairs(previous) do
        if not recipe.learned and (recipe.id == recipeID or recipe.id == baseRecipeID) then
            local updated, learned = {}, {}
            for i, entry in ipairs(previous) do
                updated[i] = entry
            end
            for key, value in pairs(recipe) do
                learned[key] = value
            end
            learned.learned = true
            updated[index] = learned
            SaveRecipes(updated)
            return
        end
    end
end

function addon.GetRecipes()
    local recipes = SavedRecipes()
    if recipes then
        return recipes
    end
    if professionOpen and filtersBlockCapture then
        return nil, L["Limpia la búsqueda y los filtros de Alquimia para cargar el catálogo."]
    end
    return nil, L["Abre tu profesión de Alquimia una vez para cargar el catálogo."]
end

local events = CreateFrame("Frame")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_CLOSE")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("NEW_RECIPE_LEARNED")
events:SetScript("OnEvent", function(_, event, recipeID, recipeLevel, baseRecipeID)
    if event == "TRADE_SKILL_CLOSE" then
        professionOpen = false
        return
    elseif event == "TRADE_SKILL_SHOW" then
        professionOpen = true
        capturedThisOpen = false
        filtersBlockCapture = false
    elseif event == "NEW_RECIPE_LEARNED" then
        MarkLearned(recipeID, baseRecipeID)
        capturedThisOpen = false
    end
    if professionOpen and not capturedThisOpen and not refreshing then
        refreshing = true
        C_Timer.After(0.1, function()
            -- Un error no debe dejar `refreshing` activo y bloquear las capturas siguientes.
            local ok, problem = pcall(RefreshRecipes)
            refreshing = false
            if not ok then geterrorhandler()(problem) end
        end)
    end
end)
