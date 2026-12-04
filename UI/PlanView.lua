-- Build & Sell plan: what the character can craft right now, the missing materials
-- (with an AH buy button), and the build-and-sell totals. All numbers come from
-- App:GetBuildPlan(); nothing here is a guess.

local _, GF = ...
local Plan, W = {}, GF.UI.Widgets
GF.UI.PlanView = Plan
local Theme = GF.UI.Theme

local LIST_W, ROW_H = 560, 56
local MAX_ROWS = 16
local MAX_SHOPPING = 12
local COPIES_CYCLE = {1, 2, 3, 5, 10}

local function money(copper)
    if copper == nil then return GF.L["unknown"] end
    return GF.Util.FormatMoney(copper)
end

local function signed(copper)
    if copper == nil then return Theme.Paint("muted", GF.L["unknown"]) end
    return Theme.Paint(copper >= 0 and "good" or "bad", money(copper))
end

local function short(key)
    return key and (key:match("[^/]+$") or key) or "-"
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

local function showItemTooltip(button)
    if not button.itemId or not _G.GameTooltip then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetItemByID, GameTooltip, button.itemId)
    if not ok then GameTooltip:SetText(itemName(button.itemId)) end
    GameTooltip:Show()
end

local function hideTooltip() if _G.GameTooltip then GameTooltip:Hide() end end

function Plan.Refresh()
    if not Plan.frame then return end
    local plan = GF.App and GF.App:GetBuildPlan(Plan.copies or 1)
    if not plan then
        Plan.summaryText:SetText(GF.L["Open a profession window once to index recipes."])
        return
    end
    Plan.plan = plan
    Plan.summaryText:SetText(Plan.SummaryText(plan))

    -- per-recipe rows
    for i, button in ipairs(Plan.rowButtons) do
        local row = plan.rows[i]
        if row then
            button.copies = row.copies
            button.itemId = row.outputItemId
            local icon = row.outputItemId and itemIcon(row.outputItemId)
            if icon then button.icon:SetTexture(icon); button.icon:Show() else button.icon:Hide() end
            button.recipeId = row.recipeId
            button.searchName = row.name
            button.cells[1]:SetText(row.name)
            local who = row.crafter and ("[" .. short(row.crafter) .. "] ") or ""
            button.cells[2]:SetText(string.format("%s  %s %s", who, GF.L["x"], row.copies))
            button.cells[3]:SetText(money(row.cost))
            button.cells[4]:SetText(row.route and (row.route .. " " .. money(row.value)) or "-")
            button.accent:SetColorTexture(row.complete and (row.profit and row.profit >= 0 and 0.3 or 0.85) or 0.4,
                row.complete and (row.profit and row.profit >= 0 and 0.8 or 0.3) or 0.35,
                row.complete and (row.profit and row.profit >= 0 and 0.35 or 0.25) or 0.3, 1)
            button:Show()
        else
            button.recipeId, button.itemId = nil, nil
            button:Hide()
        end
    end
    Plan.emptyList:SetText(#plan.rows == 0 and GF.L["Open a profession window once to index recipes."] or "")
    Plan.emptyList:Show()

    -- aggregate shopping list
    for i, button in ipairs(Plan.shoppingButtons) do
        local line = plan.shopping[i]
        if line then
            button.itemId = line.itemId
            button.qty = line.qty
            local icon = itemIcon(line.itemId)
            if icon then button.icon:SetTexture(icon); button.icon:Show() else button.icon:Hide() end
            button.left:SetText(string.format("%s x%d", itemName(line.itemId), line.qty))
            button.right:SetText(line.unit and (money(line.unit) .. "  =  " .. money(line.cost)) or GF.L["no price"])
            button.buy:SetEnabled(line.unit ~= nil and not Plan.PurchaseBusy())
            button:Show()
        else
            button.itemId, button.qty = nil, nil
            button:Hide()
        end
    end
    Plan.shoppingEmpty:SetText(#plan.shopping == 0 and GF.L["All materials owned."] or "")

    Plan.RefreshPurchaseState()
end

function Plan.SummaryText(plan)
    local budget = GF.App and GF.App:GetRemainingBudget() or nil
    local budgetText = budget == nil and "-" or (budget == math.huge and GF.L["unlimited"] or money(budget))
    return string.format("%s %s   %s %s   %s %s   %s %s   %s %s",
        GF.L["Cost"], money(plan.totalCost),
        GF.L["Proceeds"], money(plan.totalProceeds),
        GF.L["Profit"], signed(plan.totalProfit),
        GF.L["After mats"], signed(plan.totalProfitAfterMats),
        GF.L["Budget"], budgetText)
end

function Plan.PurchaseBusy()
    local p = GF.App and GF.App.purchase
    if not p then return false end
    return p:IsBusy()
end

function Plan.RefreshPurchaseState()
    if not Plan.frame then return end
    local p = GF.App and GF.App.purchase
    local state = p and p:GetState() or "IDLE"
    local quote = p and p:GetQuote()
    local lines = {}
    if state == "QUERYING" then lines[1] = GF.L["Quote pending..."]
    elseif quote then
        lines[1] = string.format("%s: %s  %s %d @ %s", GF.L["Quote"], quote.itemName or ("#" .. tostring(quote.itemId)),
            GF.L["Qty"], quote.quantity, money(quote.buyoutTotal))
        if quote.changed then lines[#lines + 1] = GF.L["Offer changed since scan."] end
        lines[#lines + 1] = string.format("%s %ds", GF.L["Quote expires in"], math.max(0, p:GetQuoteRemaining()))
    elseif state == "CONFIRM_REQUIRED" then lines[1] = GF.L["Review and confirm the purchase below."]
    elseif state == "SUBMITTED" or state == "UNKNOWN" then
        lines[1] = GF.L["Outcome uncertain. Verify in-game, then resolve in Ledger."]
    elseif state == "FAILED" then lines[1] = GF.L["Purchase failed."] .. " " .. (p:GetLastReason() or "")
    else lines[1] = GF.L["Buy missing materials in the AH. Nothing is bought until you click Confirm."] end
    Plan.purchaseText:SetText(table.concat(lines, "\n"))
    local valid = p and p:ValidateQuote()
    Plan.confirmButton:SetEnabled(state == "CONFIRM_REQUIRED" and valid == true)
    Plan.cancelButton:SetEnabled(state ~= "IDLE" and state ~= "SUBMITTED" and state ~= "UNKNOWN")
    Plan.reviewButton:SetEnabled(state == "QUOTED" and valid == true)
    Plan.confirmButton:SetText(GF.L["Confirm purchase"])
    Plan.reviewButton:SetText(GF.L["Review purchase"])
    Plan.copiesButton:SetText(string.format("%s x%d", GF.L["Copies"], Plan.copies or 1))
end

--- Open the recipe in the profession window, pre-selected (or the profession window).
function Plan.Build(recipeId)
    if not recipeId then return end
    local charKey = GF.Settings.GetCharacterKey()
    local entry = GF.CharDB and GF.CharDB.characters and GF.CharDB.characters[charKey]
    local known = entry and entry.recipes and entry.recipes[recipeId]
    if not known then
        local crafter = nil
        if Plan.plan then
            for _, row in ipairs(Plan.plan.rows) do
                if row.recipeId == recipeId then crafter = row.crafter break end
            end
        end
        local who = crafter and short(crafter) or ""
        GF.Util.Print(string.format(GF.L["Recipe not learned by this character. Build it on %s."], who))
        return
    end
    local ok, reason = GF.App:OpenRecipe(recipeId)
    if ok == false then GF.Util.Print(GF.App:ReasonText(reason)) end
end

--- Open the auction house with the output item pre-selected in the search box.
function Plan.Sell(itemId, name)
    if not itemId then return end
    GF.App:SearchInAH(name or itemName(itemId))
end

--- Cycle the copies-per-recipe control.
function Plan.CycleCopies()
    local idx = 1
    for i, v in ipairs(COPIES_CYCLE) do if v == (Plan.copies or 1) then idx = i end end
    Plan.copies = COPIES_CYCLE[(idx % #COPIES_CYCLE) + 1]
    Plan.Refresh()
end

--- Request a live quote for one missing material.
function Plan.Buy(itemId, qty)
    if not Plan.frame then return end
    local plan = Plan.plan
    if not plan then return end
    local unit = nil
    for _, line in ipairs(plan.shopping) do
        if line.itemId == itemId then unit = line.unit break end
    end
    if unit == nil then
        GF.Util.Print(GF.L["No AH price for this material."])
        return
    end
    local ok, reason = GF.App:RequestMaterialPurchase({
        itemId = itemId,
        quantity = qty or 1,
        buyoutTotal = unit * (qty or 1),
        buyoutUnit = unit,
        itemName = itemName(itemId),
    })
    if ok == false then
        GF.Util.Print(GF.App:ReasonText(reason))
    end
    Plan.RefreshPurchaseState()
end

function Plan.Review()
    local ok, reason = GF.App:BeginConfirm()
    if ok == false then GF.Util.Print(GF.App:ReasonText(reason)) end
    Plan.RefreshPurchaseState()
end

function Plan.Confirm()
    local ok, reason = GF.App:SubmitPurchase()
    if ok == false then GF.Util.Print(GF.App:ReasonText(reason)) end
    Plan.RefreshPurchaseState()
end

function Plan.Cancel()
    GF.App:CancelPurchase()
    Plan.RefreshPurchaseState()
end

function Plan.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Plan.frame = f
    Plan.rowButtons = {}
    Plan.shoppingButtons = {}

    -- summary strip
    local summary = CreateFrame("Frame", nil, f)
    summary:SetPoint("TOPLEFT")
    summary:SetPoint("TOPRIGHT")
    summary:SetHeight(58)
    Theme.Fill(summary, Theme.c.panelRaised)
    Theme.Border(summary, Theme.c.borderSoft)
    Plan.title = W.CreateFontString(summary, GF.L["Build & Sell"], "GameFontNormalLarge")
    Plan.title:SetPoint("TOPLEFT", 12, -8)
    Plan.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    Plan.copiesButton = W.CreateButton(summary, "", 96, 24)
    Plan.copiesButton:SetPoint("TOPRIGHT", -12, -12)
    Plan.copiesButton:SetScript("OnClick", Plan.CycleCopies)
    Plan.summaryText = W.CreateFontString(summary, "", "GameFontHighlightSmall")
    Plan.summaryText:SetPoint("TOPLEFT", 12, -34)
    Plan.summaryText:SetPoint("RIGHT", -120, 0)
    Plan.summaryText:SetJustifyH("LEFT")

    -- left: per-recipe plan
    local listBox = CreateFrame("Frame", nil, f)
    listBox:SetPoint("TOPLEFT", 0, -66)
    listBox:SetSize(LIST_W, 500)
    Theme.Fill(listBox, Theme.c.panel)
    Theme.Border(listBox, Theme.c.borderSoft)
    Plan.emptyList = W.CreateFontString(listBox, "", "GameFontNormal")
    Plan.emptyList:SetPoint("TOPLEFT", 12, -12)
    Plan.emptyList:SetWidth(LIST_W - 24)
    Plan.emptyList:SetJustifyH("LEFT")
    local scroll, content = W.CreateScrollFrame(listBox)
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content:SetWidth(LIST_W - 32)
    content:SetHeight(MAX_ROWS * (ROW_H + 2))
    for i = 1, MAX_ROWS do
        local button = W.CreateRow(content, LIST_W - 36, ROW_H)
        button:SetPoint("TOPLEFT", 2, -(i - 1) * (ROW_H + 2))
        button.accent = button:CreateTexture(nil, "ARTWORK")
        button.accent:SetSize(3, ROW_H - 10)
        button.accent:SetPoint("LEFT", 2, 0)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(28, 28)
        button.icon:SetPoint("LEFT", 10, 0)
        button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button.cells = {}
        for j = 1, 4 do
            local cell = W.CreateFontString(button, "", j == 1 and "GameFontHighlight" or "GameFontHighlightSmall")
            if j == 1 then cell:SetPoint("TOPLEFT", 46, -10); cell:SetWidth(240); cell:SetWordWrap(false); cell:SetJustifyH("LEFT")
            elseif j == 2 then cell:SetPoint("TOPLEFT", 46, -32); cell:SetWidth(240); cell:SetWordWrap(false); cell:SetJustifyH("LEFT")
            elseif j == 3 then cell:SetPoint("TOPRIGHT", -104, -10); cell:SetWidth(130); cell:SetWordWrap(false); cell:SetJustifyH("RIGHT")
            else cell:SetPoint("TOPRIGHT", -104, -32); cell:SetWidth(130); cell:SetWordWrap(false); cell:SetJustifyH("RIGHT") end
            button.cells[j] = cell
        end
        button.buildButton = W.CreateButton(button, GF.L["Build"], 88, 18)
        button.buildButton:SetPoint("TOPRIGHT", -8, -7)
        button.buildButton:SetScript("OnClick", function() Plan.Build(button.recipeId) end)
        button.buildButton:SetScript("OnEnter", function() showItemTooltip(button) end)
        button.buildButton:SetScript("OnLeave", hideTooltip)
        button.ahButton = W.CreateButton(button, GF.L["AH"], 88, 18)
        button.ahButton:SetPoint("TOPRIGHT", -8, -31)
        button.ahButton:SetScript("OnClick", function() Plan.Sell(button.itemId, button.searchName) end)
        button.ahButton:SetScript("OnEnter", function() showItemTooltip(button) end)
        button.ahButton:SetScript("OnLeave", hideTooltip)
        button:SetScript("OnClick", function() Plan.Build(button.recipeId) end)
        button:SetScript("OnEnter", showItemTooltip)
        button:SetScript("OnLeave", hideTooltip)
        button:Hide()
        Plan.rowButtons[i] = button
    end

    -- right: shopping list + purchase state
    local pane = CreateFrame("Frame", nil, f)
    pane:SetPoint("TOPLEFT", LIST_W + 8, -66)
    pane:SetSize(1060 - LIST_W - 12, 520)
    Theme.Fill(pane, Theme.c.panel)
    Theme.Border(pane, Theme.c.borderSoft)
    Plan.shoppingTitle = W.CreateFontString(pane, GF.L["Missing materials"], "GameFontHighlightSmall")
    Plan.shoppingTitle:SetPoint("TOPLEFT", 10, -8)
    Plan.shoppingTitle:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    Plan.shoppingEmpty = W.CreateFontString(pane, "", "GameFontNormal")
    Plan.shoppingEmpty:SetPoint("TOPLEFT", 10, -30)
    Plan.shoppingEmpty:SetWidth(400)
    Plan.shoppingEmpty:SetJustifyH("LEFT")
    Plan.shoppingEmpty:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local shoppingScroll, shoppingContent = W.CreateScrollFrame(pane, nil, nil)
    shoppingScroll:SetPoint("TOPLEFT", 6, -28)
    shoppingScroll:SetPoint("TOPRIGHT", -26, -28)
    shoppingScroll:SetHeight(316)
    shoppingContent:SetWidth(1060 - LIST_W - 12 - 32)
    shoppingContent:SetHeight(MAX_SHOPPING * 34)
    for i = 1, MAX_SHOPPING do
        local button = CreateFrame("Frame", nil, shoppingContent)
        button:SetHeight(30)
        button:SetPoint("TOPLEFT", 2, -(i - 1) * 34)
        button:SetPoint("TOPRIGHT", -2, -(i - 1) * 34)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(18, 18)
        button.icon:SetPoint("LEFT", 4, 0)
        button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        button.left = W.CreateFontString(button, "", "GameFontHighlightSmall")
        button.left:SetPoint("LEFT", 28, 0)
        button.left:SetWidth(180)
        button.left:SetWordWrap(false)
        button.left:SetJustifyH("LEFT")
        button.right = W.CreateFontString(button, "", "GameFontHighlightSmall")
        button.right:SetPoint("RIGHT", -64, 0)
        button.right:SetJustifyH("RIGHT")
        button.buy = W.CreateButton(button, GF.L["Buy"], 56, 20)
        button.buy:SetPoint("RIGHT", -2, 0)
        button.buy:SetScript("OnClick", function() Plan.Buy(button.itemId, button.qty) end)
        button.buy:SetScript("OnEnter", showItemTooltip)
        button.buy:SetScript("OnLeave", hideTooltip)
        button:Hide()
        Plan.shoppingButtons[i] = button
    end

    -- purchase state card at the bottom of the right pane
    local stateCard = Theme.Card(pane, 8, -352, 1060 - LIST_W - 12 - 16, 160, GF.L["AH purchase"])
    Plan.purchaseText = W.CreateFontString(stateCard, "", "GameFontHighlightSmall")
    Plan.purchaseText:SetPoint("TOPLEFT", 12, -32)
    Plan.purchaseText:SetPoint("RIGHT", -12, 0)
    Plan.purchaseText:SetJustifyH("LEFT")
    Plan.purchaseText:SetJustifyV("TOP")
    Plan.reviewButton = W.CreateButton(stateCard, GF.L["Review purchase"], 130, 24)
    Plan.reviewButton:SetPoint("BOTTOMLEFT", 12, 12)
    Plan.reviewButton:SetScript("OnClick", Plan.Review)
    Plan.confirmButton = W.CreateButton(stateCard, GF.L["Confirm purchase"], 130, 24)
    Plan.confirmButton:SetPoint("LEFT", Plan.reviewButton, "RIGHT", 10, 0)
    Plan.confirmButton:SetScript("OnClick", Plan.Confirm)
    Plan.cancelButton = W.CreateButton(stateCard, GF.L["Cancel"], 80, 24)
    Plan.cancelButton:SetPoint("LEFT", Plan.confirmButton, "RIGHT", 10, 0)
    Plan.cancelButton:SetScript("OnClick", Plan.Cancel)

    Plan.Refresh()
    return f
end
