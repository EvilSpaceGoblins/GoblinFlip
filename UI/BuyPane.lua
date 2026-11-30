-- Detail pane of the Opportunities page: the selected offer's numbers and the buy flow
-- (live quote, review, confirm, cancel). Nothing is bought without the Confirm click.

local _, GF = ...
local Pane, W = {}, GF.UI.Widgets
GF.UI.BuyPane = Pane
local Theme = GF.UI.Theme

function Pane.Create(parent)
    local f = CreateFrame("Frame", "GoblinFlipBuyPane", parent)
    Pane.frame = f
    Pane.icon = f:CreateTexture(nil, "ARTWORK")
    Pane.icon:SetSize(44, 44)
    Pane.icon:SetPoint("TOPLEFT", 12, -12)
    Pane.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    Pane.title = W.CreateFontString(f, "", "GameFontNormalLarge")
    Pane.title:SetPoint("TOPLEFT", 66, -14)
    Pane.title:SetWidth(236)
    Pane.title:SetJustifyH("LEFT")
    Pane.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    Pane.subtitle = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Pane.subtitle:SetPoint("TOPLEFT", 66, -38)
    Pane.subtitle:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local numbers = Theme.Card(f, 8, -66, 296, 160, GF.L["Numbers"])
    Pane.rows = {}
    for i = 1, 6 do
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 21)
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPRIGHT", -10, -28 - (i - 1) * 21)
        value:SetJustifyH("RIGHT")
        Pane.rows[i] = {label = label, value = value}
    end

    Pane.text = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Pane.text:SetPoint("TOPLEFT", 12, -240)
    Pane.text:SetWidth(288)
    Pane.text:SetJustifyH("LEFT")
    Pane.text:SetJustifyV("TOP")

    local function button(text, col, row, fn)
        local b = W.CreateButton(f, GF.L[text], 144, 28)
        b:SetPoint("BOTTOMLEFT", 8 + col * 152, 10 + row * 34)
        b:SetScript("OnClick", fn)
        return b
    end
    Pane.refresh = button("Live quote", 0, 1, function() GF.UI.Action(GF.App.RequestPurchase, GF.App); Pane.Refresh() end)
    Pane.review = button("Review purchase", 1, 1, function() GF.UI.Action(GF.App.BeginConfirm, GF.App); Pane.Refresh() end)
    Pane.buy = button("Confirm purchase", 0, 0, function() GF.UI.Action(GF.App.SubmitPurchase, GF.App); Pane.Refresh() end)
    Pane.cancel = button("Cancel", 1, 0, function() GF.UI.Action(GF.App.CancelPurchase, GF.App); Pane.Refresh() end)
    return f
end

function Pane.Refresh()
    if not Pane.frame then return end
    local p = GF.App.purchase
    if not p then return end
    local state, quote = p:GetState(), p:GetQuote()
    local row = GF.App:GetSelected()
    local src = quote or row
    Pane.title:SetText(src and (src.itemName or ("#" .. tostring(src.itemId))) or GF.L["Select an opportunity"])
    Pane.subtitle:SetText(row and (row.strategy == GF.STRATEGY_DISENCHANT and GF.L["Disenchant"] or GF.L["Vendor"]) or "")
    local iconFn = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    local okIcon, icon = false, nil
    if src and src.itemId and type(iconFn) == "function" then okIcon, icon = pcall(iconFn, src.itemId) end
    if okIcon and icon then Pane.icon:SetTexture(icon); Pane.icon:Show() else Pane.icon:Hide() end

    local data = {}
    if src then
        local money = W.FormatMoney
        data = {
            {GF.L["Quantity"], tostring(src.quantity or 1)}, {GF.L["Cost"], money(src.buyoutTotal or 0)},
            {GF.L["Proceeds"], money(src.expectedProceeds or src.proceeds or 0)},
            {GF.L["Profit"], Theme.Paint((src.profit or 0) >= 0 and "good" or "bad", money(src.profit or 0))},
            {"ROI", W.FormatROI(src.roi)}, {quote and GF.L["Live quote"] or GF.L["Scan data"], quote and GF.L["live"] or GF.L["from scan"]},
        }
    end
    for i, r in ipairs(Pane.rows) do
        r.label:SetText(data[i] and data[i][1] or "")
        r.value:SetText(data[i] and data[i][2] or "")
    end

    local lines = {}
    if not row and not quote then lines[1] = GF.L["Select an opportunity to request a live quote."] end
    if quote then
        lines[#lines + 1] = string.format("%s %ds", GF.L["Quote expires in"], math.max(0, p:GetQuoteRemaining()))
        if quote.changed then lines[#lines + 1] = "Offer changed since scan. Review the live quantity and total before confirming." end
    end
    lines[#lines + 1] = state .. (p:GetLastReason() and (": " .. GF.App:ReasonText(p:GetLastReason())) or "")
    if state == "CONFIRM_REQUIRED" then lines[#lines + 1] = "Confirm purchase spends the live total shown above." end
    if state == "UNKNOWN" then lines[#lines + 1] = "Outcome uncertain. Verify in-game, then resolve this transaction in Ledger." end
    Pane.text:SetText(table.concat(lines, "\n"))

    local valid = p:ValidateQuote()
    Pane.refresh:SetEnabled(row ~= nil and not p:IsBusy() and GF.App:IsAuctionHouseOpen() and not GF.App.viewSnapshot)
    Pane.review:SetEnabled(state == "QUOTED" and valid == true)
    Pane.buy:SetEnabled(state == "CONFIRM_REQUIRED" and valid == true)
    Pane.cancel:SetEnabled(state ~= "SUBMITTED" and state ~= "UNKNOWN")
end
function Pane.SetOpportunity() Pane.Refresh() end
function Pane.Show() if Pane.frame then Pane.frame:Show() end end
function Pane.Hide() end
function Pane.GetFrame() return Pane.frame end
