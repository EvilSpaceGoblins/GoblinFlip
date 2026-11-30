-- Reads the recipes of the profession window that is open and stores them per character, and
-- can open each of your professions by itself to do so. Two API styles are supported:
--   modern: C_TradeSkillUI.GetAllRecipeIDs / GetRecipeSchematic / GetRecipeInfo
--   legacy: GetNumTradeSkills / GetTradeSkillInfo / GetTradeSkillNumReagents ...
-- Every WoW call is guarded: a missing API reports "no_api", and a recipe that does not match
-- the expected shape is counted as skipped. Only recipes the character has learned are stored.

local _, GF = ...

GF.Professions = {status = "not_read", saved = 0, skipped = 0, auto = "idle", autoCount = 0}
local Pro = GF.Professions

local function modernApi()
    local ui = _G.C_TradeSkillUI
    return type(ui) == "table" and type(ui.GetAllRecipeIDs) == "function" and type(ui.GetRecipeSchematic) == "function"
end

local function legacyApi()
    return type(_G.GetNumTradeSkills) == "function" and type(_G.GetTradeSkillInfo) == "function"
        and type(_G.GetTradeSkillNumReagents) == "function"
end

local function itemIdOf(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local BASIC_REAGENT = 1   -- Enum.CraftingReagentType.Basic; optional and finishing slots are skipped

--- Candidate shape: outputItemID, quantityMin, reagentSlotSchematics[i].quantityRequired,
--- reagentSlotSchematics[i].reagents[1].itemID. Returns nil when the output is missing.
local function buildRecipe(schematic)
    if type(schematic) ~= "table" or not schematic.outputItemID then return nil end
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        local basic = slot.reagentType == nil or slot.reagentType == BASIC_REAGENT
        if basic and first and first.itemID then
            reagents[#reagents + 1] = {itemId = first.itemID, count = slot.quantityRequired}
        end
    end
    return {
        outputItemId = schematic.outputItemID,
        outputQty = schematic.quantityMin or 1,
        reagents = reagents,
    }
end

local function readModern()
    local ui = _G.C_TradeSkillUI
    local okIds, ids = pcall(ui.GetAllRecipeIDs)
    if not okIds or type(ids) ~= "table" then return nil end
    local recipes = {}
    for _, recipeId in ipairs(ids) do
        local name, learned = nil, true
        if type(ui.GetRecipeInfo) == "function" then
            local okInfo, info = pcall(ui.GetRecipeInfo, recipeId)
            if okInfo and type(info) == "table" then
                name = info.name
                if info.learned == false then learned = false end
            end
        end
        if learned then
            local ok, schematic = pcall(ui.GetRecipeSchematic, recipeId, false)
            local recipe = ok and buildRecipe(schematic) or {}
            recipe.name = name
            recipes[recipeId] = recipe
        end
    end
    return recipes
end

local function readLegacy()
    local okN, count = pcall(_G.GetNumTradeSkills)
    if not okN or type(count) ~= "number" then return nil end
    local recipes = {}
    for i = 1, count do
        local okI, name, kind = pcall(_G.GetTradeSkillInfo, i)
        if okI and type(name) == "string" and kind ~= "header" then
            local okL, link = pcall(_G.GetTradeSkillItemLink or function() end, i)
            local outputId = okL and itemIdOf(link)
            if outputId then
                local qty = 1
                if type(_G.GetTradeSkillNumMade) == "function" then
                    local okQ, minMade = pcall(_G.GetTradeSkillNumMade, i)
                    if okQ and type(minMade) == "number" and minMade > 0 then qty = minMade end
                end
                local reagents = {}
                local okR, nr = pcall(_G.GetTradeSkillNumReagents, i)
                for j = 1, (okR and type(nr) == "number") and nr or 0 do
                    local okJ, _, _, need = pcall(_G.GetTradeSkillReagentInfo or function() end, i, j)
                    local okK, rlink = pcall(_G.GetTradeSkillReagentItemLink or function() end, i, j)
                    local rid = okK and itemIdOf(rlink)
                    if okJ and rid and type(need) == "number" then reagents[#reagents + 1] = {itemId = rid, count = need} end
                end
                -- a stable key: the spell id from the recipe link, else the output item id
                local key
                if type(_G.GetTradeSkillRecipeLink) == "function" then
                    local okS, rl = pcall(_G.GetTradeSkillRecipeLink, i)
                    key = okS and type(rl) == "string" and tonumber(rl:match("enchant:(%d+)") or rl:match("spell:(%d+)")) or nil
                end
                recipes[key or (1000000000 + outputId)] = {name = name, outputItemId = outputId, outputQty = qty, reagents = reagents}
            end
        end
    end
    return recipes
end

--- Reads the open profession and stores it. Returns saved, skipped, status.
function Pro.Read()
    local recipes
    if modernApi() then
        recipes = readModern()
    elseif legacyApi() then
        recipes = readLegacy()
    else
        Pro.status = "no_api"
        return 0, 0, Pro.status
    end
    if not recipes then
        Pro.status = "read_failed"
        return 0, 0, Pro.status
    end
    if not GF.CharDB then return 0, 0, "not_ready" end
    local key, now = GF.Settings.GetCharacterKey(), _G.time and _G.time() or 0
    local saved, skipped = GF.Domain.RecipeStore.Save(GF.CharDB, key, recipes, now)
    GF.CharDB.characters[key].indexedAt = now
    Pro.saved, Pro.skipped, Pro.status = saved, skipped, "read"
    return saved, skipped, Pro.status
end

-- ---------------------------------------------------------------------------------------------
-- Automatic indexing: open each profession, let the client load it, read it, close it again.

local function later(delay, fn)
    if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(delay, fn)
    elseif GF.App and GF.App.After then GF.App:After(delay, fn)
    else fn() end
end

--- Skill line ids of the character's professions, from GetProfessions / GetProfessionInfo.
function Pro.SkillLines()
    local lines = {}
    if type(_G.GetProfessions) ~= "function" or type(_G.GetProfessionInfo) ~= "function" then return lines end
    local ok, a, b, c, d, e, f = pcall(_G.GetProfessions)
    if not ok then return lines end
    for _, index in ipairs({a, b, c, d, e, f}) do
        local okInfo, _, _, _, _, _, _, skillLine = pcall(_G.GetProfessionInfo, index)
        if okInfo and type(skillLine) == "number" then lines[#lines + 1] = skillLine end
    end
    return lines
end

local function canOpen()
    local ui = _G.C_TradeSkillUI
    return type(ui) == "table" and type(ui.OpenTradeSkill) == "function"
end

local function inCombat() return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() end

--- Opens each profession in turn, reads it and closes it. Returns false, reason when it cannot start.
function Pro.IndexAll()
    if Pro.auto == "running" then return false, "running" end
    if not canOpen() then Pro.auto = "unsupported"; return false, "unsupported" end
    if inCombat() then return false, "combat" end
    local lines = Pro.SkillLines()
    if #lines == 0 then Pro.auto = "no_professions"; return false, "no_professions" end
    Pro.auto, Pro.autoCount = "running", 0
    local function step(i)
        if i > #lines or inCombat() then
            Pro.auto = "done"
            return
        end
        pcall(_G.C_TradeSkillUI.OpenTradeSkill, lines[i])
        later(1.5, function()
            if pcall(Pro.Read) and Pro.status == "read" then Pro.autoCount = Pro.autoCount + 1 end
            local ui = _G.C_TradeSkillUI
            if type(ui.CloseTradeSkill) == "function" then pcall(ui.CloseTradeSkill) end
            step(i + 1)
        end)
    end
    step(1)
    return true
end

local frame = _G.CreateFrame and _G.CreateFrame("Frame")
if frame then
    for _, event in ipairs({"TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "PLAYER_LOGIN"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_LOGIN" then
            -- give the client time to finish loading, then index once per half day per character
            later(10, function()
                local db = GF.Settings and GF.Settings.db
                if not (db and db.settings and db.settings.autoIndexProfessions ~= false and GF.CharDB) then return end
                local entry = GF.CharDB.characters and GF.CharDB.characters[GF.Settings.GetCharacterKey()]
                local fresh = entry and entry.indexedAt and entry.recipes and next(entry.recipes)
                    and (_G.time and _G.time() or 0) - entry.indexedAt < 12 * 3600
                if not fresh then pcall(Pro.IndexAll) end
            end)
            return
        end
        if Pro.auto == "running" and event ~= "TRADE_SKILL_SHOW" then return end   -- IndexAll reads explicitly
        local ok = pcall(Pro.Read)
        if not ok then Pro.status = "error" end
    end)
end
