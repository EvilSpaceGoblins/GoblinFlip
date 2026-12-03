-- Material strategy: a reagent purchase for a crafting recipe, not a flip.
-- A material has no profit of its own: the value is the recipe it enables.
-- The quote is validated by budget, funds and price, not by flip profitability.

local _, GF = ...

GF.Domain = GF.Domain or {}
local MaterialStrategy = {}
GF.Domain.MaterialStrategy = MaterialStrategy

--- @param listing table {itemId, quantity, buyoutTotal, ...}
--- @param context table {recipeId?, outputItemId?, expectedOutput?, expectedValue?}
--- @return table|nil result, string|nil reason
function MaterialStrategy.Evaluate(listing, context)
    if not GF.Util.IsInteger(listing.itemId) or listing.itemId <= 0 then
        return nil, "invalid_item"
    end
    if not GF.Util.IsInteger(listing.quantity) or listing.quantity <= 0 then
        return nil, "invalid_quantity"
    end
    if not GF.Util.IsCopper(listing.buyoutTotal) or listing.buyoutTotal <= 0 then
        return nil, "invalid_buyout"
    end
    return {
        strategy = GF.STRATEGY_MATERIAL,
        proceeds = nil,
        expectedProceeds = nil,
        profit = nil,
        roi = nil,
        confidence = "verified",
        estimated = false,
        skillVerified = false,
        provider = "GoblinFlip",
        recipeId = context and context.recipeId or nil,
        outputItemId = context and context.outputItemId or nil,
        expectedOutput = context and context.expectedOutput or nil,
        expectedValue = context and context.expectedValue or nil,
    }
end
