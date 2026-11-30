-- Crafting page: a recipe list on the left, the selected recipe's numbers and reagents on the
-- right. Modes: all recipes, profitable only, or everything you own that is worth selling.
-- All numbers come from App:GetCraftRows / GetCraftShopping / GetSellList.

local _, GF = ...
local Crafting, W = {rowButtons = {}, shoppingButtons = {}, maxRows = 40, maxShopping = 10,
    sortKey = "profit", desc = true, mode = "recipes"}, GF.UI.Widgets
GF.UI.CraftingView = Crafting
local Theme = GF.UI.Theme

local LIST_W, ROW_H = 570, 42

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
    if copper == nil then return Theme.Paint("muted", GF.L["incomplete"]) end
    return Theme.Paint(copper >= 0 and "good" or "bad", money(copper))
end

local function where(byChar)
    local parts = {}
    for key, c in pairs(byChar) do
        parts[#parts + 1] = string.format("%s %d", short(key), (c.bags or 0) + (c.bank or 0) + (c.mail or 0))
    end
    table.sort(parts)
    return table.concat(parts, ", ")
end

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

--- Reagent lines for the selected recipe: owned stock first, then what to buy.
local function reagentLines(buy, have, crafter)
    local lines = {}
    for _, e in ipairs(have) do
        local own = e.charKey == crafter
        lines[#lines + 1] = {itemId = e.itemId, left = string.format("%s x%d", itemName(e.itemId), e.qty),
            right = own and Theme.Paint("good", GF.L["use from"] .. " " .. SOURCE_LABEL[e.source])
                or Theme.Paint("warn", GF.L["send from"] .. " " .. short(e.charKey) .. " (" .. SOURCE_LABEL[e.source] .. ")")}
    end
    for _, e in ipairs(buy) do
        lines[#lines + 1] = {itemId = e.itemId, left = string.format("%s x%d", itemName(e.itemId), e.qty),
            right = Theme.Paint("accent", GF.L["BUY"]) .. "  " .. money(e.unit) .. "  =  " .. money(e.cost)}
    end
    return lines
end

function Crafting.RefreshDetail()
    local d = Crafting.detail
    local recipeId = Crafting.selectedRecipeId
    local row
    if Crafting.mode ~= "sell" and recipeId then
        for _, r in ipairs(Crafting.lastRows or {}) do if r.recipeId == recipeId then row = r end end
    end
    local sellRow = Crafting.mode == "sell" and Crafting.selectedItemId and Crafting.sellById and Crafting.sellById[Crafting.selectedItemId]

    local lines, numbers = {}, {}
    if row then
        d.title:SetText(row.name)
        d.subtitle:SetText((row.crafter and ("[" .. short(row.crafter) .. "] ") or "") .. (row.route and (GF.L["sells via"] .. " " .. row.route) or ""))
        local icon = row.outputItemId and itemIcon(row.outputItemId)
        if icon then d.icon:SetTexture(icon) end
        setShown(d.icon, icon ~= nil)
        numbers = {
            {GF.L["Cost"], money(row.cost)}, {GF.L["AH value"], money(row.ahValue)}, {GF.L["NPC value"], money(row.npcValue)},
            {GF.L["Profit"], signed(row.profit)}, {"ROI", row.roi and string.format("%.0f%%", row.roi) or "-"},
            {GF.L["vs selling mats"], row.profitAfterMats and signed(row.profitAfterMats) or "-"},
        }
        lines = reagentLines(GF.App:GetCraftShopping(recipeId))
        d.reagentsTitle:SetText(GF.L["Reagents"])
    elseif sellRow then
        d.title:SetText(itemName(sellRow.itemId))
        d.subtitle:SetText(string.format("x%d  %s %s", sellRow.qty, GF.L["sells via"], sellRow.route))
        local icon = itemIcon(sellRow.itemId)
        if icon then d.icon:SetTexture(icon) end
        setShown(d.icon, icon ~= nil)
        numbers = {{GF.L["Each"], money(sellRow.unit)}, {GF.L["Total"], money(sellRow.value)}, {GF.L["Route"], sellRow.route}}
        for key, c in pairs(sellRow.byChar) do
            lines[#lines + 1] = {itemId = sellRow.itemId, left = short(key),
                right = string.format("%s %d   %s %d   %s %d", GF.L["bags"], c.bags or 0, GF.L["bank"], c.bank or 0, GF.L["mail"], c.mail or 0)}
        end
        table.sort(lines, function(a, b) return a.left < b.left end)
        d.reagentsTitle:SetText(GF.L["Where it is"])
    else
        d.title:SetText(Crafting.mode == "sell" and GF.L["Select an item"] or GF.L["Select a recipe"])
        d.subtitle:SetText(GF.L["Shopping list for the selected recipe"])
        setShown(d.icon, false)
        d.reagentsTitle:SetText(GF.L["Reagents"])
    end
    for i, pair in ipairs(d.numberRows) do
        local n = numbers[i]
        pair.label:SetText(n and n[1] or "")
        pair.value:SetText(n and n[2] or "")
    end
    setShown(d.emptyNote, #lines == 0)
    d.emptyNote:SetText((row or sellRow) and GF.L["No purchasable reagents: all owned, or a price is missing."]
        or GF.L["Select a recipe to see its shopping list."])
    for i, button in ipairs(Crafting.shoppingButtons) do
        local line = lines[i]
        if line then
            button.searchName = itemName(line.itemId)
            button.itemId = line.itemId
            button.left:SetText(line.left)
            button.right:SetText(line.right)
            local icon = itemIcon(line.itemId)
            if icon then button.icon:SetTexture(icon) end
            setShown(button.icon, icon ~= nil)
            button:SetText("")
            button:Show()
        else
            button:Hide()
        end
    end
end

function Crafting.RefreshShopping() Crafting.RefreshDetail() end

function Crafting.Select(recipeId)
    Crafting.selectedRecipeId = recipeId
    Crafting.RefreshDetail()
    Crafting.UpdateSelectionMarks()
end

--- Rows for the current mode after filters and sorting.
function Crafting.Rows()
    local CE = GF.Domain.CraftEngine
    if Crafting.mode == "sell" then
        local rows = GF.App:GetSellList()
        Crafting.sellById = {}
        for _, r in ipairs(rows) do r.name = itemName(r.itemId); Crafting.sellById[r.itemId] = r end
        local valid = {name = true, qty = true, unit = true, route = true, value = true}
        return CE.Arrange(rows, {sortKey = valid[Crafting.sortKey] and Crafting.sortKey or "value", desc = Crafting.desc,
            search = Crafting.search})
    end
    return CE.Arrange(GF.App:GetCraftRows(), {
        sortKey = Crafting.sortKey, desc = Crafting.desc, search = Crafting.search,
        hideIncomplete = Crafting.hideIncomplete or Crafting.mode == "profitable",
        minProfit = Crafting.mode == "profitable" and 1 or nil,
        crafter = Crafting.crafter,
    })
end

function Crafting.UpdateSelectionMarks()
    for _, button in ipairs(Crafting.rowButtons) do
        local selected = (Crafting.mode == "sell") and button.itemId == Crafting.selectedItemId
            or (Crafting.mode ~= "sell" and button.recipeId ~= nil and button.recipeId == Crafting.selectedRecipeId)
        setShown(button.selectedTex, selected)
    end
end

function Crafting.Refresh()
    if not Crafting.frame then return end
    local sell = Crafting.mode == "sell"
    local rows = Crafting.Rows()
    Crafting.lastRows = rows
    Crafting.header:SetText(Crafting.Statustext())
    for _, chip in ipairs(Crafting.chips) do Theme.SetActive(chip, chip.mode == Crafting.mode) end
    Crafting.crafterButton:SetText(Crafting.crafter and short(Crafting.crafter) or GF.L["All characters"])
    Crafting.sortButton:SetText(GF.L["Sort"] .. ": " .. Crafting.SortLabel())
    setShown(Crafting.crafterButton, not sell)
    setShown(Crafting.incompleteBox, not sell)
    setShown(Crafting.empty, #rows == 0)
    Crafting.empty:SetText(sell and GF.L["Nothing to sell yet. Open your bank and mailbox once."]
        or GF.L["Open each profession once to index it."])
    for i, button in ipairs(Crafting.rowButtons) do
        local row = rows[i]
        if row then
            button.recipeId = row.recipeId
            button.itemId = sell and row.itemId or row.outputItemId
            button.searchName = sell and row.name or nil
            local icon = button.itemId and itemIcon(button.itemId)
            if icon then button.icon:SetTexture(icon) end
            setShown(button.icon, icon ~= nil)
            if sell then
                button.cells[1]:SetText(row.name)
                button.cells[2]:SetText(string.format("x%d   %s %s   %s", row.qty, money(row.unit), GF.L["each"], row.route))
                button.cells[3]:SetText(money(row.value))
                button.accent:SetColorTexture(0.96, 0.76, 0.32, 1)
            else
                button.cells[1]:SetText(row.name)
                button.cells[2]:SetText(string.format("%s%s   %s %s", row.crafter and ("[" .. short(row.crafter) .. "] ") or "",
                    GF.L["cost"], money(row.cost), row.route and ("   " .. row.route) or ""))
                button.cells[3]:SetText(signed(row.profit))
                local good = row.profit and row.profit >= 0
                if row.profit == nil then button.accent:SetColorTexture(0.4, 0.35, 0.3, 1)
                elseif good then button.accent:SetColorTexture(0.3, 0.8, 0.35, 1)
                else button.accent:SetColorTexture(0.85, 0.3, 0.25, 1) end
            end
            button:Show()
        else
            button.recipeId, button.itemId = nil, nil
            button:Hide()
        end
    end
    if sell then
        local found = false
        for _, row in ipairs(rows) do if row.itemId == Crafting.selectedItemId then found = true end end
        if not found then Crafting.selectedItemId = nil end
    else
        local found = false
        for _, row in ipairs(rows) do if row.recipeId == Crafting.selectedRecipeId then found = true end end
        if not found then Crafting.selectedRecipeId = nil end
    end
    Crafting.UpdateSelectionMarks()
    Crafting.RefreshDetail()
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

local SORTS = {{"profit", "Profit"}, {"roi", "ROI"}, {"cost", "Cost"}, {"name", "Name"}}
local SELL_SORTS = {{"value", "Total"}, {"unit", "Each"}, {"qty", "Qty"}, {"name", "Name"}}

function Crafting.SortLabel()
    for _, s in ipairs(Crafting.mode == "sell" and SELL_SORTS or SORTS) do
        if s[1] == Crafting.sortKey then return GF.L[s[2]] .. (Crafting.desc and " v" or " ^") end
    end
    return "-"
end

--- Next sort: cycles the key; choosing the same key again flips the direction.
function Crafting.CycleSort()
    local list = Crafting.mode == "sell" and SELL_SORTS or SORTS
    local index = 0
    for i, s in ipairs(list) do if s[1] == Crafting.sortKey then index = i end end
    local nextSort = list[(index % #list) + 1]
    Crafting.sortKey, Crafting.desc = nextSort[1], nextSort[1] ~= "name"
    Crafting.Refresh()
end

function Crafting.SetSort(key)
    if not key then return end
    if Crafting.sortKey == key then Crafting.desc = not Crafting.desc
    else Crafting.sortKey, Crafting.desc = key, key ~= "name" and key ~= "crafter" and key ~= "route" end
    Crafting.Refresh()
end

function Crafting.SetMode(mode)
    Crafting.mode = mode
    Crafting.sortKey, Crafting.desc = mode == "sell" and "value" or "profit", true
    Crafting.Refresh()
end

local function showItemTooltip(button)
    if not button.itemId or not _G.GameTooltip then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetItemByID, GameTooltip, button.itemId) then GameTooltip:SetText(itemName(button.itemId)) end
    GameTooltip:Show()
end

local function hideTooltip() if _G.GameTooltip then GameTooltip:Hide() end end

function Crafting.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Crafting.frame = f
    Crafting.chips = {}

    -- top row: mode chips on the left, status text, filters
    local modes = {{"recipes", GF.L["All recipes"]}, {"profitable", GF.L["Profitable"]}, {"sell", GF.L["What I can sell"]}}
    for i, m in ipairs(modes) do
        local chip = Theme.Chip(f, m[2], 150, 28)
        chip.mode = m[1]
        chip:SetPoint("TOPLEFT", (i - 1) * 156, 0)
        chip:SetScript("OnClick", function() Crafting.SetMode(m[1]) end)
        Crafting.chips[i] = chip
    end
    Crafting.header = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Crafting.header:SetPoint("TOPLEFT", 480, -8)
    Crafting.header:SetPoint("TOPRIGHT", -5, -8)
    Crafting.header:SetJustifyH("RIGHT")
    Crafting.header:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    Crafting.search = nil
    Crafting.searchBox = W.CreateEditBox(f, 230, 22, 40)
    Crafting.searchBox:SetPoint("TOPLEFT", 8, -40)
    Crafting.searchBox:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        Crafting.search = (text ~= "" and text) or nil
        Crafting.Refresh()
    end)
    Crafting.crafterButton = W.CreateButton(f, GF.L["All characters"], 130, 22)
    Crafting.crafterButton:SetPoint("LEFT", Crafting.searchBox, "RIGHT", 8, 0)
    Crafting.crafterButton:SetScript("OnClick", Crafting.CycleCrafter)
    Crafting.sortButton = W.CreateButton(f, "", 130, 22)
    Crafting.sortButton:SetPoint("LEFT", Crafting.crafterButton, "RIGHT", 6, 0)
    Crafting.sortButton:SetScript("OnClick", Crafting.CycleSort)
    Crafting.incompleteBox = W.CreateCheckButton(f, GF.L["Hide incomplete"])
    Crafting.incompleteBox:SetPoint("LEFT", Crafting.sortButton, "RIGHT", 6, 0)
    Crafting.incompleteBox:SetScript("OnClick", function(self)
        Crafting.hideIncomplete = self:GetChecked() and true or false
        Crafting.Refresh()
    end)

    -- left: recipe list
    local listBox = CreateFrame("Frame", nil, f)
    listBox:SetPoint("TOPLEFT", 0, -72)
    listBox:SetSize(LIST_W, 520)
    Theme.Fill(listBox, Theme.c.panel)
    Theme.Border(listBox, Theme.c.borderSoft)
    Crafting.empty = W.CreateFontString(listBox, "", "GameFontNormal")
    Crafting.empty:SetPoint("TOPLEFT", 14, -16)
    Crafting.empty:SetWidth(LIST_W - 28)
    Crafting.empty:SetJustifyH("LEFT")
    local scroll, content = W.CreateScrollFrame(listBox)
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content:SetWidth(LIST_W - 34)
    content:SetHeight(Crafting.maxRows * (ROW_H + 2))
    for i = 1, Crafting.maxRows do
        local button = W.CreateButton(content, "", LIST_W - 34, ROW_H)
        button:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
        button.accent = button:CreateTexture(nil, "ARTWORK")
        button.accent:SetSize(3, ROW_H - 8)
        button.accent:SetPoint("LEFT", 2, 0)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(30, 30)
        button.icon:SetPoint("LEFT", 12, 0)
        button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button.selectedTex = button:CreateTexture(nil, "BACKGROUND")
        button.selectedTex:SetAllPoints()
        button.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], Theme.c.accentDim[4])
        button.selectedTex:Hide()
        local name = W.CreateFontString(button, "", "GameFontHighlight")
        name:SetPoint("TOPLEFT", 52, -6)
        name:SetWidth(330)
        name:SetJustifyH("LEFT")
        local sub = W.CreateFontString(button, "", "GameFontHighlightSmall")
        sub:SetPoint("TOPLEFT", 52, -24)
        sub:SetWidth(330)
        sub:SetJustifyH("LEFT")
        sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local profit = W.CreateFontString(button, "", "GameFontNormal")
        profit:SetPoint("RIGHT", -12, 0)
        profit:SetJustifyH("RIGHT")
        button.cells = {name, sub, profit}
        button:SetScript("OnClick", function()
            if Crafting.mode == "sell" then
                Crafting.selectedItemId = button.itemId
                Crafting.UpdateSelectionMarks()
                Crafting.RefreshDetail()
            else Crafting.Select(button.recipeId) end
        end)
        button:SetScript("OnEnter", showItemTooltip)
        button:SetScript("OnLeave", hideTooltip)
        button:Hide()
        Crafting.rowButtons[i] = button
    end

    -- right: detail pane
    local d = {numberRows = {}}
    Crafting.detail = d
    local pane = CreateFrame("Frame", nil, f)
    pane:SetPoint("TOPLEFT", LIST_W + 12, -72)
    pane:SetSize(1060 - LIST_W - 12, 520)
    Theme.Fill(pane, Theme.c.panel)
    Theme.Border(pane, Theme.c.borderSoft)
    d.icon = pane:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(48, 48)
    d.icon:SetPoint("TOPLEFT", 14, -14)
    d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    d.title = W.CreateFontString(pane, "", "GameFontNormalHuge")
    d.title:SetPoint("TOPLEFT", 74, -16)
    d.title:SetWidth(390)
    d.title:SetJustifyH("LEFT")
    d.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    d.subtitle = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    d.subtitle:SetPoint("TOPLEFT", 74, -44)
    d.subtitle:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local numbers = Theme.Card(pane, 12, -80, 466, 176, GF.L["Numbers"])
    for i = 1, 6 do
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 23)
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPRIGHT", -12, -30 - (i - 1) * 23)
        value:SetJustifyH("RIGHT")
        d.numberRows[i] = {label = label, value = value}
    end
    local reagents = Theme.Card(pane, 12, -266, 466, 242, "")
    d.reagentsTitle = reagents.title
    d.emptyNote = W.CreateFontString(reagents, "", "GameFontHighlightSmall")
    d.emptyNote:SetPoint("TOPLEFT", 12, -34)
    d.emptyNote:SetWidth(440)
    d.emptyNote:SetJustifyH("LEFT")
    for i = 1, Crafting.maxShopping do
        local button = W.CreateButton(reagents, "", 450, 20)
        button:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 21)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(16, 16)
        button.icon:SetPoint("LEFT", 6, 0)
        button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button.left = W.CreateFontString(button, "", "GameFontHighlightSmall")
        button.left:SetPoint("LEFT", 28, 0)
        button.left:SetWidth(170)
        button.left:SetJustifyH("LEFT")
        button.right = W.CreateFontString(button, "", "GameFontHighlightSmall")
        button.right:SetPoint("RIGHT", -8, 0)
        button.right:SetJustifyH("RIGHT")
        button:SetScript("OnClick", function() Crafting.SearchInAH(button.searchName) end)
        button:SetScript("OnEnter", showItemTooltip)
        button:SetScript("OnLeave", hideTooltip)
        button:Hide()
        Crafting.shoppingButtons[i] = button
    end

    Crafting.Refresh()
    return f
end
