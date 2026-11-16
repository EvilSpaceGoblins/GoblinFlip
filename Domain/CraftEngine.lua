-- Crafting engine: pure logic with no WoW calls and no GF.Settings access.
-- Prices, owned counts and recipes arrive through a context table. Every cost
-- and value is whole copper, or nil when a price is unknown. nil is never zero.

local _, GF = ...

GF.Domain = GF.Domain or {}
local CE = {}
GF.Domain.CraftEngine = CE

local function priceOf(fn, itemId)
    return fn and fn(itemId) or nil
end

local function withRecipe(path, recipeId)
    local copy = {}
    for id in pairs(path) do copy[id] = true end
    copy[recipeId] = true
    return copy
end

local function mergeBuys(into, from)
    for itemId, qty in pairs(from) do
        into[itemId] = (into[itemId] or 0) + qty
    end
end

--- Output item id -> list of recipe ids that make it.
function CE.BuildIndex(recipes)
    local index = {}
    for recipeId, recipe in pairs(recipes or {}) do
        local out = recipe.outputItemId
        index[out] = index[out] or {}
        table.insert(index[out], recipeId)
    end
    return index
end

--- Cheapest known unit price to buy an item from the AH or a merchant.
local function buyUnit(itemId, ctx)
    local ah = priceOf(ctx.ahUnit, itemId)
    local npc = priceOf(ctx.npcBuy, itemId)
    if ah and npc then return math.min(ah, npc) end
    return ah or npc
end

--- Cheapest complete way to obtain `count` of an item: buy it, or craft it.
--- `path` holds the recipe ids in progress and is the cycle guard.
function CE.Breakdown(itemId, count, ctx, path)
    path = path or {}
    local owned = priceOf(ctx.owned, itemId) or 0
    local need = math.max(0, count - owned)
    if need == 0 then return {cost = 0, complete = true, buys = {}} end

    local best
    local unit = buyUnit(itemId, ctx)
    if unit then
        best = {cost = unit * need, complete = true, buys = {[itemId] = need}}
    end

    for _, recipeId in ipairs(ctx.index[itemId] or {}) do
        if not path[recipeId] then
            local recipe = ctx.recipes[recipeId]
            local crafts = math.ceil(need / recipe.outputQty)
            local inner = withRecipe(path, recipeId)
            local cost, complete, buys = 0, true, {}
            for _, reagent in ipairs(recipe.reagents) do
                local sub = CE.Breakdown(reagent.itemId, reagent.count * crafts, ctx, inner)
                if sub.complete then
                    cost = cost + sub.cost
                    mergeBuys(buys, sub.buys)
                else
                    complete = false
                end
            end
            if complete and (not best or cost < best.cost) then
                best = {cost = cost, complete = true, buys = buys}
            end
        end
    end

    return best or {cost = nil, complete = false, buys = {}}
end

--- One craft of a recipe: its cost, what it sells for, and the profit on the better route.
function CE.EvaluateRecipe(recipeId, ctx)
    local recipe = ctx.recipes[recipeId]
    local row = {recipeId = recipeId, complete = false, buys = {}}
    if not recipe then return row end

    local path = withRecipe({}, recipeId)
    local cost, complete = 0, true
    for _, reagent in ipairs(recipe.reagents) do
        local sub = CE.Breakdown(reagent.itemId, reagent.count, ctx, path)
        if sub.complete then
            cost = cost + sub.cost
            mergeBuys(row.buys, sub.buys)
        else
            complete = false
        end
    end

    local ahUnit = priceOf(ctx.ahUnit, recipe.outputItemId)
    local npcUnit = priceOf(ctx.npcSell, recipe.outputItemId)
    if ahUnit then
        row.ahValue = recipe.outputQty * GF.Domain.PriceSource.SellToAH(ahUnit, ctx.ahCutPercent)
    end
    if npcUnit then row.npcValue = recipe.outputQty * npcUnit end
    if row.ahValue and row.npcValue then
        row.route = row.ahValue >= row.npcValue and "AH" or "NPC"
    elseif row.ahValue then
        row.route = "AH"
    elseif row.npcValue then
        row.route = "NPC"
    end
    if row.route then
        row.value = row.route == "AH" and row.ahValue or row.npcValue
    end

    row.complete = complete
    if complete then
        row.cost = cost
        if row.value then
            row.profit = row.value - cost
            if cost > 0 then row.roi = row.profit * 100 / cost end
        end
    end
    return row
end
