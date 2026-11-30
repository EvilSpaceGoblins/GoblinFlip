local _, GF = ...
local Crafting, W = {rowButtons = {}, shoppingButtons = {}, maxRows = 40, maxShopping = 10, sortKey = "profit", desc = true},
    GF.UI.Widgets
GF.UI.CraftingView = Crafting

local ROW_W, ROW_H = 1000, 22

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

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local function short(key) return key and (key:match("[^/]+$") or key) or "-" end

local function signed(copper)
    if copper == nil then return GF.L["incomplete"] end
    local text = money(copper)
    return (copper >= 0 and "|cff55ee55" or "|cffee5555") .. text .. "|r"
end

local function where(byChar)
    local parts = {}
    for key, c in pairs(byChar) do
        parts[#parts + 1] = string.format("%s %d", short(key), (c.bags or 0) + (c.bank or 0) + (c.mail or 0))
    end
    table.sort(parts)
    return table.concat(parts, ", ")
end

-- Column specs per mode: title, width, sort key (nil = not sortable), text(row).
local MODES = {
    recipes = {
        {GF.L["Recipe"], 250, "name", function(r) return r.name end},
        {GF.L["Crafter"], 90, "crafter", function(r) return short(r.crafter) end},
        {GF.L["Cost"], 100, "cost", function(r) return money(r.cost) end},
        {GF.L["AH"], 100, "ahValue", function(r) return money(r.ahValue) end},
        {GF.L["NPC"], 100, "npcValue", function(r) return money(r.npcValue) end},
        {GF.L["Profit"], 110, "profit", function(r) return signed(r.profit) end},
        {GF.L["ROI"], 60, "roi", function(r) return r.roi and string.format("%.0f%%", r.roi) or "-" end},
        {GF.L["vs mats"], 110, "profitAfterMats", function(r) return r.profitAfterMats and signed(r.profitAfterMats) or "-" end},
    },
    sell = {
        {GF.L["Item"], 250, "name", function(r) return itemName(r.itemId) end},
        {GF.L["Qty"], 60, "qty", function(r) return tostring(r.qty) end},
        {GF.L["Each"], 100, "unit", function(r) return money(r.unit) end},
        {GF.L["Route"], 60, "route", function(r) return r.route end},
        {GF.L["Total"], 110, "value", function(r) return money(r.value) end},
        {GF.L["Where"], 380, nil, function(r) return where(r.byChar) end},
    },
}

function Crafting.Statustext()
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

local SOURCE_LABEL = {bags = "bags", bank = "bank", mail = "mail"}

function Crafting.RefreshShopping()
    local buy, have, crafter = {}, {}, nil
    if Crafting.mode ~= "sell" and Crafting.selectedRecipeId then
        buy, have, crafter = GF.App:GetCraftShopping(Crafting.selectedRecipeId)
    end
    local lines = {}
    for _, e in ipairs(have) do
        local action = e.charKey == crafter and ("use from " .. SOURCE_LABEL[e.source])
            or ("send from " .. short(e.charKey) .. " (" .. SOURCE_LABEL[e.source] .. ")")
        lines[#lines + 1] = {text = string.format("%s x%d   %s", itemName(e.itemId), e.qty, action), name = itemName(e.itemId)}
    end
    for _, e in ipairs(buy) do
        lines[#lines + 1] = {text = string.format("BUY %s x%d   %s each   %s",
            itemName(e.itemId), e.qty, money(e.unit), money(e.cost)), name = itemName(e.itemId)}
    end
    setShown(Crafting.shoppingEmpty, #lines == 0)
    if #lines == 0 then
        Crafting.shoppingEmpty:SetText(Crafting.selectedRecipeId and Crafting.mode ~= "sell"
            and GF.L["No purchasable reagents: all owned, or a price is missing."]
            or GF.L["Select a recipe to see its shopping list."])
    end
    for i, button in ipairs(Crafting.shoppingButtons) do
        local line = lines[i]
        if line then
            button.searchName = line.name
            button:SetText(line.text)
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

local function sellRows()
    local rows = GF.App:GetSellList()
    for _, r in ipairs(rows) do r.name = itemName(r.itemId) end
    return rows
end

--- Rows for the current mode after filters and sorting.
function Crafting.Rows()
    if Crafting.mode == "sell" then
        local valid = {name = true, qty = true, unit = true, route = true, value = true}
        return GF.Domain.CraftEngine.Arrange(sellRows(),
            {sortKey = valid[Crafting.sortKey] and Crafting.sortKey or "value", desc = Crafting.desc})
    end
    return GF.Domain.CraftEngine.Arrange(GF.App:GetCraftRows(), {
        sortKey = Crafting.sortKey, desc = Crafting.desc,
        hideIncomplete = Crafting.hideIncomplete, crafter = Crafting.crafter,
    })
end

local function applyColumns()
    local spec = MODES[Crafting.mode]
    local x = 26
    for i, header in ipairs(Crafting.headers) do
        local col = spec[i]
        if col then
            header:SetPoint("TOPLEFT", Crafting.frame, "TOPLEFT", 5 + x, -58)
            header:SetWidth(col[2])
            local arrow = (col[3] and Crafting.sortKey == col[3]) and (Crafting.desc and " v" or " ^") or ""
            header:SetText(col[1] .. arrow)
            header.sortKey = col[3]
            header:Show()
            x = x + col[2] + 4
        else
            header:Hide()
        end
    end
end

function Crafting.Refresh()
    if not Crafting.frame then return end
    local sell = Crafting.mode == "sell"
    local spec = MODES[Crafting.mode]
    local rows = Crafting.Rows()
    Crafting.header:SetText(Crafting.Statustext())
    Crafting.toggle:SetText(sell and GF.L["Show recipes"] or GF.L["Show what I can sell"])
    Crafting.crafterButton:SetText(Crafting.crafter and short(Crafting.crafter) or GF.L["All characters"])
    setShown(Crafting.crafterButton, not sell)
    setShown(Crafting.incompleteBox, not sell)
    setShown(Crafting.empty, #rows == 0)
    applyColumns()
    for i, button in ipairs(Crafting.rowButtons) do
        local row = rows[i]
        if row then
            button.recipeId = row.recipeId
            button.itemId = sell and row.itemId or row.outputItemId
            button.searchName = sell and row.name or nil
            local icon = button.itemId and itemIcon(button.itemId)
            if icon then button.icon:SetTexture(icon) end
            setShown(button.icon, icon ~= nil)
            local x = 26
            for c, cell in ipairs(button.cells) do
                local col = spec[c]
                if col then
                    cell:SetPoint("LEFT", x, 0)
                    cell:SetWidth(col[2])
                    cell:SetText(col[4](row))
                    cell:Show()
                    x = x + col[2] + 4
                else
                    cell:Hide()
                end
            end
            button:Show()
        else
            button.recipeId, button.itemId = nil, nil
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

--- Next character filter: all -> each indexed character -> all.
function Crafting.CycleCrafter()
    local keys = {}
    for key, entry in pairs(GF.CharDB and GF.CharDB.characters or {}) do
        if entry.recipes and next(entry.recipes) then keys[#keys + 1] = key end
    end
    table.sort(keys)
    local nextKey
    if not Crafting.crafter then nextKey = keys[1]
    else
        for i, key in ipairs(keys) do
            if key == Crafting.crafter then nextKey = keys[i + 1] end
        end
    end
    Crafting.crafter = nextKey
    Crafting.Refresh()
end

function Crafting.SetSort(key)
    if not key then return end
    if Crafting.sortKey == key then Crafting.desc = not Crafting.desc
    else Crafting.sortKey, Crafting.desc = key, key ~= "name" and key ~= "crafter" and key ~= "route" end
    Crafting.Refresh()
end

local function showItemTooltip(button)
    if not button.itemId or not _G.GameTooltip then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, button.itemId) then GameTooltip:SetText(itemName(button.itemId)) end
    GameTooltip:Show()
end

function Crafting.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Crafting.frame = f
    Crafting.mode = "recipes"
    Crafting.header = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Crafting.header:SetPoint("TOPLEFT", 5, -5)
    Crafting.header:SetPoint("TOPRIGHT", -185, -5)
    Crafting.header:SetJustifyH("LEFT")
    Crafting.toggle = W.CreateButton(f, GF.L["Show what I can sell"], 170, 22)
    Crafting.toggle:SetPoint("TOPRIGHT", -5, -4)
    Crafting.toggle:SetScript("OnClick", function()
        Crafting.mode = Crafting.mode == "sell" and "recipes" or "sell"
        Crafting.sortKey, Crafting.desc = Crafting.mode == "sell" and "value" or "profit", true
        Crafting.Refresh()
    end)

    Crafting.crafterButton = W.CreateButton(f, GF.L["All characters"], 150, 22)
    Crafting.crafterButton:SetPoint("TOPLEFT", 5, -30)
    Crafting.crafterButton:SetScript("OnClick", Crafting.CycleCrafter)
    Crafting.incompleteBox = W.CreateCheckButton(f, GF.L["Hide incomplete"])
    Crafting.incompleteBox:SetPoint("LEFT", Crafting.crafterButton, "RIGHT", 12, 0)
    Crafting.incompleteBox:SetScript("OnClick", function(self)
        Crafting.hideIncomplete = self:GetChecked() and true or false
        Crafting.Refresh()
    end)

    Crafting.empty = W.CreateFontString(f, GF.L["Open each profession once to index it."], "GameFontNormal")
    Crafting.empty:SetPoint("TOPLEFT", 5, -84)

    Crafting.headers = {}
    for i = 1, 8 do
        local h = W.CreateButton(f, "", 60, 20)
        h:SetScript("OnClick", function(self) Crafting.SetSort(self.sortKey) end)
        Crafting.headers[i] = h
    end

    local scroll, content = W.CreateScrollFrame(f)
    scroll:SetPoint("TOPLEFT", 5, -80)
    scroll:SetPoint("TOPRIGHT", -25, -80)
    scroll:SetHeight(230)
    content:SetWidth(ROW_W)
    content:SetHeight(Crafting.maxRows * (ROW_H + 2))
    for i = 1, Crafting.maxRows do
        local button = W.CreateButton(content, "", ROW_W, ROW_H)
        button:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 4, 0)
        button.cells = {}
        for c = 1, 8 do
            local cell = W.CreateFontString(button, "", "GameFontHighlightSmall")
            cell:SetJustifyH("LEFT")
            button.cells[c] = cell
        end
        button:SetScript("OnClick", function()
            if Crafting.mode == "sell" then Crafting.SearchInAH(button.searchName) else Crafting.Select(button.recipeId) end
        end)
        button:SetScript("OnEnter", showItemTooltip)
        button:SetScript("OnLeave", function() if _G.GameTooltip then GameTooltip:Hide() end end)
        button:Hide()
        Crafting.rowButtons[i] = button
    end

    Crafting.shoppingLabel = W.CreateFontString(f, GF.L["Shopping list for the selected recipe"], "GameFontNormal")
    Crafting.shoppingLabel:SetPoint("TOPLEFT", 5, -320)
    Crafting.shoppingEmpty = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Crafting.shoppingEmpty:SetPoint("TOPLEFT", 5, -343)
    for i = 1, Crafting.maxShopping do
        local button = W.CreateButton(f, "", 760, 22)
        button:SetPoint("TOPLEFT", 5, -343 - (i - 1) * 24)
        button:SetScript("OnClick", function() Crafting.SearchInAH(button.searchName) end)
        button:Hide()
        Crafting.shoppingButtons[i] = button
    end

    Crafting.Refresh()
    return f
end
