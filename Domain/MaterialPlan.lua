-- Build-plan aggregation: given the recipes you know and how many copies of each
-- you want, compute the cheapest way to get the materials (owned first, then buy,
-- then craft), the total cost, the expected proceeds and the missing reagents.
-- Pure logic: prices and owned stock arrive through a context table.

local _, GF = ...

GF.Domain = GF.Domain or {}
local MP = {}
GF.Domain.MaterialPlan = MP

local function withRecipe(path, recipeId)
    local copy = {}
    for id in pairs(path) do copy[id] = true end
    copy[recipeId] = true
    return copy
end

local function mergeQty(into, from)
    for itemId, qty in pairs(from) do
        into[itemId] = (into[itemId] or 0) + qty
    end
end

local function mergeUsed(into, from)
    for itemId, qty in pairs(from) do
        into[itemId] = (into[itemId] or 0) + qty
    end
end

--- One recipe's build plan. `copies` is at least 1. `ctx` is the craft context
--- (recipes, index, ahUnit, npcSell, owned, ahCutPercent, ...).
--- @return table row
function MP.RecipePlan(recipeId, copies, ctx)
    local recipe = ctx.recipes and ctx.recipes[recipeId]
    copies = math.max(1, math.floor(copies or 1))
    local row = {
        recipeId = recipeId,
        copies = copies,
        name = recipe and recipe.name or ("#" .. tostring(recipeId)),
        outputItemId = recipe and recipe.outputItemId or nil,
        outputQty = recipe and recipe.outputQty or 0,
        complete = true,
        cost = 0,
        buys = {},
        used = {},
        ahValue = nil,
        npcValue = nil,
        route = nil,
        value = nil,
        profit = nil,
        roi = nil,
        matValue = 0,
        profitAfterMats = nil,
    }
    if not recipe then
        row.complete = false
        row.reason = "unknown_recipe"
        return row
    end

    local path = withRecipe({}, recipeId)
    local previous = ctx.remaining
    if not previous then ctx.remaining = {} end
    for _, reagent in ipairs(recipe.reagents) do
        local sub = GF.Domain.CraftEngine.Breakdown(reagent.itemId, reagent.count * copies, ctx, path)
        if sub.complete then
            row.cost = row.cost + (sub.cost or 0)
            mergeQty(row.buys, sub.buys)
            mergeUsed(row.used, sub.used)
        else
            row.complete = false
        end
    end
    ctx.remaining = previous

    local outputQty = (recipe.outputQty or 0) * copies
    local ah = ctx.ahUnit and ctx.ahUnit(recipe.outputItemId)
    local npc = ctx.npcSell and ctx.npcSell(recipe.outputItemId)
    if ah then
        row.ahValue = outputQty * GF.Domain.PriceSource.SellToAH(ah, ctx.ahCutPercent or 0)
    end
    if npc then
        row.npcValue = outputQty * npc
    end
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

    if row.complete then
        if row.value then
            row.profit = row.value - row.cost
            if row.cost > 0 then row.roi = row.profit * 100 / row.cost end
        end
        local matValue = 0
        for itemId, qty in pairs(row.used) do
            local ahUnit = ctx.ahUnit and ctx.ahUnit(itemId)
            if ahUnit then ahUnit = GF.Domain.PriceSource.SellToAH(ahUnit, ctx.ahCutPercent or 0) end
            local npcUnit = ctx.npcSell and ctx.npcSell(itemId)
            matValue = matValue + qty * math.max(ahUnit or 0, npcUnit or 0)
        end
        row.matValue = matValue
        if row.profit then
            row.profitAfterMats = row.profit - matValue
        end
    end
    return row
end

--- Aggregate a build plan across recipes. `copiesByRecipe` maps recipeId -> copies.
--- A shared `remaining` budget is threaded through every recipe so owned stock is
--- never counted twice. Returns totals plus per-recipe rows.
--- @return table plan {rows, totalCost, totalProceeds, totalProfit, totalMatValue,
---   totalProfitAfterMats, buys = {itemId -> {qty, unit, cost}}, used = {itemId -> qty},
---   complete, recipes}
function MP.BuildPlan(recipeIds, copiesByRecipe, ctx)
    ctx = ctx or {}
    ctx.remaining = {}
    local rows = {}
    local totalCost = 0
    local totalProceeds = 0
    local totalMatValue = 0
    local totalProfit = nil
    local buys = {}
    local used = {}
    local complete = true
    local recipes = 0

    for _, recipeId in ipairs(recipeIds or {}) do
        local copies = (copiesByRecipe or {})[recipeId] or 1
        local row = MP.RecipePlan(recipeId, copies, ctx)
        recipes = recipes + 1
        if not row.complete then complete = false end
        totalCost = totalCost + row.cost
        if row.value then
            totalProceeds = totalProceeds + row.value
            if totalProfit == nil then totalProfit = 0 end
            totalProfit = totalProfit + (row.value - row.cost)
        end
        totalMatValue = totalMatValue + (row.matValue or 0)
        mergeQty(buys, row.buys)
        mergeUsed(used, row.used)
        rows[#rows + 1] = row
    end

    local shopping = {}
    for itemId, qty in pairs(buys) do
        local ah = ctx.ahUnit and ctx.ahUnit(itemId)
        local npc = ctx.npcBuy and ctx.npcBuy(itemId)
        local unit = nil
        if ah and npc then unit = math.min(ah, npc)
        elseif ah then unit = ah
        elseif npc then unit = npc
        end
        shopping[#shopping + 1] = {
            itemId = itemId,
            qty = qty,
            unit = unit,
            cost = unit and (unit * qty) or nil,
        }
    end
    table.sort(shopping, function(a, b) return (a.cost or 0) > (b.cost or 0) end)

    local totalProfitAfterMats = totalProfit ~= nil and (totalProfit - totalMatValue) or nil

    return {
        rows = rows,
        recipes = recipes,
        complete = complete,
        totalCost = totalCost,
        totalProceeds = totalProceeds,
        totalProfit = totalProfit,
        totalMatValue = totalMatValue,
        totalProfitAfterMats = totalProfitAfterMats,
        buys = buys,
        used = used,
        shopping = shopping,
    }
end
