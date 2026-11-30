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

local function copyInto(dst, src)
    for k in pairs(dst) do dst[k] = nil end
    for k, v in pairs(src) do dst[k] = v end
end

local function mergeUsed(into, from)
    for itemId, qty in pairs(from) do into[itemId] = (into[itemId] or 0) + qty end
end

--- Cheapest complete way to obtain `count` of an item: use owned stock, buy it, or craft it.
--- `path` holds the recipe ids in progress and is the cycle guard. ctx.remaining is the
--- owned stock not yet spent in this evaluation, so one item is never counted twice;
--- it is restored when a branch loses. Result.used is the owned stock this took.
local function breakdown(itemId, count, ctx, path)
    local rem = ctx.remaining
    local owned = rem[itemId]
    if owned == nil then owned = priceOf(ctx.owned, itemId) or 0 end
    local took = math.min(owned, count)
    local need = count - took
    rem[itemId] = owned - took
    local used = took > 0 and {[itemId] = took} or {}
    if need == 0 then return {cost = 0, complete = true, buys = {}, used = used} end

    local base = {}
    copyInto(base, rem)
    local best, bestRem
    local unit = buyUnit(itemId, ctx)
    if unit then
        best = {cost = unit * need, complete = true, buys = {[itemId] = need}, used = used}
        bestRem = base
    end

    for _, recipeId in ipairs(ctx.index[itemId] or {}) do
        if not path[recipeId] then
            copyInto(rem, base)
            local recipe = ctx.recipes[recipeId]
            local crafts = math.ceil(need / recipe.outputQty)
            local inner = withRecipe(path, recipeId)
            local cost, complete, buys, usedHere = 0, true, {}, {}
            mergeUsed(usedHere, used)
            for _, reagent in ipairs(recipe.reagents) do
                local sub = breakdown(reagent.itemId, reagent.count * crafts, ctx, inner)
                if sub.complete then
                    cost = cost + sub.cost
                    mergeBuys(buys, sub.buys)
                    mergeUsed(usedHere, sub.used)
                else
                    complete = false
                end
            end
            if complete and (not best or cost < best.cost) then
                best = {cost = cost, complete = true, buys = buys, used = usedHere}
                bestRem = {}
                copyInto(bestRem, rem)
            end
        end
    end

    copyInto(rem, bestRem or base)
    return best or {cost = nil, complete = false, buys = {}, used = {}}
end

function CE.Breakdown(itemId, count, ctx, path)
    if ctx.remaining then return breakdown(itemId, count, ctx, path or {}) end
    ctx.remaining = {}
    local result = breakdown(itemId, count, ctx, path or {})
    ctx.remaining = nil
    return result
end

--- One craft of a recipe: its cost, what it sells for, and the profit on the better route.
function CE.EvaluateRecipe(recipeId, ctx)
    local recipe = ctx.recipes[recipeId]
    local row = {recipeId = recipeId, complete = false, buys = {}}
    if not recipe then return row end

    local path = withRecipe({}, recipeId)
    local cost, complete = 0, true
    row.used = {}
    ctx.remaining = {}
    for _, reagent in ipairs(recipe.reagents) do
        local sub = breakdown(reagent.itemId, reagent.count, ctx, path)
        if sub.complete then
            cost = cost + sub.cost
            mergeBuys(row.buys, sub.buys)
            mergeUsed(row.used, sub.used)
        else
            complete = false
        end
    end
    ctx.remaining = nil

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
    row.outputItemId = recipe.outputItemId
    if complete then
        row.cost = cost
        if row.value then
            row.profit = row.value - cost
            if cost > 0 then row.roi = row.profit * 100 / cost end
            -- Owned mats cost 0 above; selling them instead is the real alternative.
            local matValue = 0
            for itemId, qty in pairs(row.used) do
                local ah = priceOf(ctx.ahUnit, itemId)
                if ah then ah = GF.Domain.PriceSource.SellToAH(ah, ctx.ahCutPercent) end
                local npc = priceOf(ctx.npcSell, itemId)
                matValue = matValue + qty * math.max(ah or 0, npc or 0)
            end
            row.matValue = matValue
            row.profitAfterMats = row.profit - matValue
        end
    end
    return row
end

--- Filtered and sorted copy of rows. opts: sortKey, desc (default true), hideIncomplete,
--- crafter (exact key), minProfit, search (plain text in the name). Rows missing the sort value go last either way.
function CE.Arrange(rows, opts)
    opts = opts or {}
    local out = {}
    for _, row in ipairs(rows) do
        local keep = not (opts.hideIncomplete and not row.complete)
            and not (opts.crafter and row.crafter ~= opts.crafter)
            and not (opts.minProfit and (row.profit == nil or row.profit < opts.minProfit))
            and not (opts.search and opts.search ~= "" and not (row.name or ""):lower():find(opts.search:lower(), 1, true))
        if keep then out[#out + 1] = row end
    end
    local key, desc = opts.sortKey or "profit", opts.desc ~= false
    table.sort(out, function(a, b)
        local x, y = a[key], b[key]
        if (x == nil) ~= (y == nil) then return x ~= nil end
        if x ~= nil and x ~= y then
            if desc then return x > y end
            return x < y
        end
        return (a.name or "") < (b.name or "")
    end)
    return out
end
