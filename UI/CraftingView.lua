local _, GF = ...
local Crafting, W = {rowButtons = {}, shoppingButtons = {}, maxRows = 40, maxShopping = 12}, GF.UI.Widgets
GF.UI.CraftingView = Crafting

local function setShown(frame, shown)
    if shown then frame:Show() else frame:Hide() end
end

local function money(copper)
    if copper == nil then return GF.L["unknown"] end
    return GF.Util.FormatMoney(copper)
end

local function itemName(itemId)
    local ok, name = pcall(function() return select(1, GetItemInfo(itemId)) end)
    if ok and type(name) == "string" then return name end
    return "#" .. tostring(itemId)
end

local function statusText()
    local pro = GF.Professions or {status = "not_read"}
    if pro.status == "no_api" then
        return GF.L["This client does not expose the recipe API. Run /gf probe."]
    elseif pro.status == "read" then
        return string.format(GF.L["Recipes indexed: %d, skipped: %d."], pro.saved or 0, pro.skipped or 0)
    elseif pro.status == "read_failed" or pro.status == "error" then
        return GF.L["Reading the profession failed. Run /gf probe."]
    end
    return GF.L["Open a profession window once to index its recipes."]
end

local function rowText(row)
    local profit = row.profit and money(row.profit) or GF.L["incomplete"]
    local roi = row.roi and string.format("%.0f%%", row.roi) or "-"
    return string.format("%s   cost %s   AH %s   NPC %s   %s   profit %s   ROI %s",
        row.name, money(row.cost), money(row.ahValue), money(row.npcValue), row.route or "-", profit, roi)
end

--- Puts the item name into the auction house search box and starts the search.
--- Only starts a search: nothing is bought.
function Crafting.SearchInAH(name)
    local ah = _G.AuctionHouseFrame
    local bar = ah and ah.SearchBar
    local box = bar and bar.SearchBox
    if box and bar.StartSearch then
        box:SetText(name)
        if pcall(bar.StartSearch, bar) then return end
    end
    GF.Util.Print(GF.L["Open the auction house to search."])
end

function Crafting.RefreshShopping()
    local list = Crafting.selectedRecipeId and GF.App:GetCraftShopping(Crafting.selectedRecipeId) or {}
    setShown(Crafting.shoppingEmpty, #list == 0)
    if #list == 0 then
        Crafting.shoppingEmpty:SetText(Crafting.selectedRecipeId
            and GF.L["No purchasable reagents: all owned, or a price is missing."]
            or GF.L["Select a recipe to see its shopping list."])
    end
    for i, button in ipairs(Crafting.shoppingButtons) do
        local entry = list[i]
        if entry then
            button.searchName = itemName(entry.itemId)
            button:SetText(string.format("%s x%d   %s each   %s",
                button.searchName, entry.qty, money(entry.unit), money(entry.cost)))
            button:Show()
        else
            button:Hide()
        end
    end
end

function Crafting.Select(recipeId)
    Crafting.selectedRecipeId = recipeId
    Crafting.RefreshShopping()
end

function Crafting.Refresh()
    if not Crafting.frame then return end
    local rows = GF.App:GetCraftRows()
    Crafting.header:SetText(statusText())
    setShown(Crafting.empty, #rows == 0)
    for i, button in ipairs(Crafting.rowButtons) do
        local row = rows[i]
        if row then
            button.recipeId = row.recipeId
            button:SetText(rowText(row))
            button:Show()
        else
            button.recipeId = nil
            button:Hide()
        end
    end
    local stillThere = false
    for _, row in ipairs(rows) do
        if row.recipeId == Crafting.selectedRecipeId then stillThere = true end
    end
    if not stillThere then Crafting.selectedRecipeId = nil end
    Crafting.RefreshShopping()
end

function Crafting.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Crafting.frame = f
    Crafting.header = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Crafting.header:SetPoint("TOPLEFT", 5, -5)
    Crafting.header:SetPoint("TOPRIGHT", -5, -5)
    Crafting.header:SetJustifyH("LEFT")
    Crafting.empty = W.CreateFontString(f, GF.L["Open each profession once to index it."], "GameFontNormal")
    Crafting.empty:SetPoint("TOPLEFT", 5, -30)

    local scroll, content = W.CreateScrollFrame(f)
    scroll:SetPoint("TOPLEFT", 5, -30)
    scroll:SetPoint("TOPRIGHT", -25, -30)
    scroll:SetHeight(300)
    content:SetWidth(760)
    content:SetHeight(Crafting.maxRows * 24)
    for i = 1, Crafting.maxRows do
        local button = W.CreateButton(content, "", 760, 22)
        button:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
        button:SetScript("OnClick", function() Crafting.Select(button.recipeId) end)
        button:Hide()
        Crafting.rowButtons[i] = button
    end

    Crafting.shoppingLabel = W.CreateFontString(f, GF.L["Shopping list for the selected recipe"], "GameFontNormal")
    Crafting.shoppingLabel:SetPoint("TOPLEFT", 5, -345)
    Crafting.shoppingEmpty = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Crafting.shoppingEmpty:SetPoint("TOPLEFT", 5, -368)
    for i = 1, Crafting.maxShopping do
        local button = W.CreateButton(f, "", 760, 22)
        button:SetPoint("TOPLEFT", 5, -368 - (i - 1) * 24)
        button:SetScript("OnClick", function() Crafting.SearchInAH(button.searchName) end)
        button:Hide()
        Crafting.shoppingButtons[i] = button
    end

    Crafting.Refresh()
    return f
end
