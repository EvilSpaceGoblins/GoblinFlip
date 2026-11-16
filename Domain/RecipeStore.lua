-- Per-character recipe cache: pure logic with no WoW calls. Recipes live under
-- charDB.characters[characterKey].recipes, keyed by recipe id. Invalid recipes
-- are counted and never stored.

local _, GF = ...

GF.Domain = GF.Domain or {}
local RS = {}
GF.Domain.RecipeStore = RS

local function isPositiveInteger(value)
    return type(value) == "number" and value > 0 and value % 1 == 0
end

--- A recipe is usable only with a known output and at least one reagent.
function RS.IsValid(recipe)
    if type(recipe) ~= "table" then return false end
    if not isPositiveInteger(recipe.outputItemId) then return false end
    if not isPositiveInteger(recipe.outputQty) then return false end
    if type(recipe.reagents) ~= "table" or #recipe.reagents == 0 then return false end
    for _, reagent in ipairs(recipe.reagents) do
        if not isPositiveInteger(reagent.itemId) or not isPositiveInteger(reagent.count) then
            return false
        end
    end
    return true
end

--- Merges valid recipes into the character's cache. Returns saved and skipped counts.
function RS.Save(charDB, characterKey, recipes, now)
    characterKey = characterKey or "unknown"
    charDB.characters = charDB.characters or {}
    local entry = charDB.characters[characterKey] or {}
    charDB.characters[characterKey] = entry
    entry.recipes = entry.recipes or {}
    local saved, skipped = 0, 0
    for recipeId, recipe in pairs(recipes or {}) do
        if RS.IsValid(recipe) then
            entry.recipes[recipeId] = {
                name = recipe.name,
                outputItemId = recipe.outputItemId,
                outputQty = recipe.outputQty,
                reagents = recipe.reagents,
            }
            saved = saved + 1
        else
            skipped = skipped + 1
        end
    end
    entry.updatedAt = now
    return saved, skipped
end

--- The stored recipes of one character, or an empty table.
function RS.Recipes(charDB, characterKey)
    local entry = charDB and charDB.characters and charDB.characters[characterKey or "unknown"]
    return entry and entry.recipes or {}
end
