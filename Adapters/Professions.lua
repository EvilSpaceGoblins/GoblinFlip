-- Reads the recipes of the profession window that is open and stores them per
-- character. Every WoW call is guarded: a missing API reports "no_api", and a
-- schematic that does not match the expected shape is counted as skipped.
-- The schematic shape is unverified until the in-game probe confirms it.

local _, GF = ...

GF.Professions = {status = "not_read", saved = 0, skipped = 0}
local Pro = GF.Professions

local function hasApi()
    local ui = _G.C_TradeSkillUI
    return type(ui) == "table"
        and type(ui.GetAllRecipeIDs) == "function"
        and type(ui.GetRecipeSchematic) == "function"
end

--- Candidate shape: outputItemID, quantityMin, reagentSlotSchematics[i].quantityRequired,
--- reagentSlotSchematics[i].reagents[1].itemID. Returns nil when the output is missing.
local function buildRecipe(schematic)
    if type(schematic) ~= "table" or not schematic.outputItemID then return nil end
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        if first and first.itemID then
            reagents[#reagents + 1] = {itemId = first.itemID, count = slot.quantityRequired}
        end
    end
    return {
        outputItemId = schematic.outputItemID,
        outputQty = schematic.quantityMin or 1,
        reagents = reagents,
    }
end

--- Reads the open profession and stores it. Returns saved, skipped, status.
function Pro.Read()
    if not hasApi() then
        Pro.status = "no_api"
        return 0, 0, Pro.status
    end
    local okIds, ids = pcall(_G.C_TradeSkillUI.GetAllRecipeIDs)
    if not okIds or type(ids) ~= "table" then
        Pro.status = "read_failed"
        return 0, 0, Pro.status
    end
    local recipes = {}
    for _, recipeId in ipairs(ids) do
        local ok, schematic = pcall(_G.C_TradeSkillUI.GetRecipeSchematic, recipeId, false)
        recipes[recipeId] = (ok and buildRecipe(schematic)) or {}
    end
    _G.GoblinFlipCharDB = _G.GoblinFlipCharDB or {}
    GF.CharDB = _G.GoblinFlipCharDB
    local saved, skipped = GF.Domain.RecipeStore.Save(GF.CharDB,
        GF.Settings.GetCharacterKey(), recipes, _G.time and _G.time() or 0)
    Pro.saved, Pro.skipped, Pro.status = saved, skipped, "read"
    return saved, skipped, Pro.status
end

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for _, event in ipairs({"TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function()
        local ok = pcall(Pro.Read)
        if not ok then Pro.status = "error" end
    end)
end
