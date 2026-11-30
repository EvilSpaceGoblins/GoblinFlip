local _, GF = ...
local Ledger, W = {rows = {}}, GF.UI.Widgets
GF.UI.LedgerView = Ledger
local function selected()
    local tx = Ledger.selectedId and GF.App.ledger:Get(Ledger.selectedId)
    if not tx then GF.Util.Print(GF.L["Select a transaction first."]) end
    return tx
end
local function prompt(title, initial, callback)
    if GF.Settings.readOnly then GF.Util.Print("Saved data is read-only."); return end
    StaticPopupDialogs.GOBLINFLIP_LEDGER_INPUT = {
        text = title, button1 = GF.L["Save"], button2 = GF.L["Cancel"], hasEditBox = true,
        timeout = 0, whileDead = true, hideOnEscape = true,
        OnShow = function(self) self.editBox:SetText(initial or ""); self.editBox:SetFocus() end,
        OnAccept = function(self) callback(self.editBox:GetText()) end,
    }
    StaticPopup_Show("GOBLINFLIP_LEDGER_INPUT")
end
local function confirm(title, callback)
    if GF.Settings.readOnly then GF.Util.Print("Saved data is read-only."); return end
    StaticPopupDialogs.GOBLINFLIP_LEDGER_CONFIRM = {
        text = title, button1 = GF.L["Confirm"], button2 = GF.L["Cancel"], timeout = 0,
        whileDead = true, hideOnEscape = true, OnAccept = callback,
    }
    StaticPopup_Show("GOBLINFLIP_LEDGER_CONFIRM")
end
local Theme = GF.UI.Theme
local LIST_W, ROW_H = 520, 42

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" or not itemId then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local STATUS_COLOR = {}

--- Colour name (Theme.Paint) for a transaction status: uncertain ones stand out.
function Ledger.StatusColor(status)
    local s = tostring(status or ""):upper()
    if s:find("UNKNOWN", 1, true) or s:find("UNCERTAIN", 1, true) or s:find("PENDING", 1, true) then return "warn" end
    if s:find("FAIL", 1, true) or s:find("CANCEL", 1, true) then return "bad" end
    if s:find("SOLD", 1, true) or s:find("DISPOSED", 1, true) or s:find("COMPLETE", 1, true) then return "good" end
    return "accent"
end

function Ledger.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Ledger.frame = f
    Ledger.tiles = {}
    local defs = {{"transactions", GF.L["Transactions"]}, {"spend", GF.L["Confirmed cost"]}, {"proceeds", GF.L["Proceeds"]},
        {"profit", GF.L["Realized profit"]}, {"uncertain", GF.L["Uncertain"]}}
    for i, d in ipairs(defs) do
        local tile = Theme.Tile(f, (i - 1) * 213, 0, 205, 58, d[2])
        tile.value:SetFontObject("GameFontNormalLarge")
        tile.value:ClearAllPoints()
        tile.value:SetPoint("TOPLEFT", 10, -26)
        Ledger.tiles[d[1]] = tile
    end
    Ledger.summary = W.CreateFontString(f, "", "GameFontHighlightSmall")   -- observations line, filled by Refresh
    Ledger.summary:SetPoint("TOPRIGHT", -4, -66)
    Ledger.summary:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    -- left: transaction list
    local list = Theme.Panel(CreateFrame("Frame", nil, f))
    list:SetPoint("TOPLEFT", 0, -84)
    list:SetSize(LIST_W, 500)
    Ledger.scroll, Ledger.content = W.CreateScrollFrame(list)
    Ledger.scroll:SetPoint("TOPLEFT", 4, -4)
    Ledger.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    Ledger.content:SetWidth(LIST_W - 34)
    Ledger.scroll:SetScript("OnVerticalScroll", function(self, offset) self:SetVerticalScroll(offset); Ledger.Refresh() end)
    Ledger.empty = W.CreateFontString(list, GF.L["No transactions yet. Purchases you confirm are recorded here."], "GameFontNormal")
    Ledger.empty:SetPoint("TOPLEFT", 14, -16)
    Ledger.empty:SetWidth(LIST_W - 30)
    Ledger.empty:SetJustifyH("LEFT")

    -- right: detail and actions
    local pane = Theme.Panel(CreateFrame("Frame", nil, f))
    pane:SetPoint("TOPLEFT", LIST_W + 10, -84)
    pane:SetPoint("BOTTOMRIGHT")
    local d = {numbers = {}}
    Ledger.detail = d
    d.icon = pane:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(44, 44)
    d.icon:SetPoint("TOPLEFT", 14, -14)
    d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    d.title = W.CreateFontString(pane, "", "GameFontNormalLarge")
    d.title:SetPoint("TOPLEFT", 68, -16)
    d.title:SetWidth(440)
    d.title:SetJustifyH("LEFT")
    d.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    d.sub = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", 68, -42)
    local numbers = Theme.Card(pane, 12, -72, 506, 180, GF.L["Numbers"])
    for i = 1, 6 do
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12, -28 - (i - 1) * 24)
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPRIGHT", -12, -28 - (i - 1) * 24)
        value:SetJustifyH("RIGHT")
        d.numbers[i] = {label = label, value = value}
    end
    local hint = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -262)
    hint:SetWidth(490)
    hint:SetJustifyH("LEFT")
    hint:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    d.hint = hint

    local actions = {
        {"Received", function()
            local tx = selected(); if not tx then return end
            prompt("Quantity actually received for " .. (tx.itemName or tostring(tx.itemId)), tostring(tx.purchasedQuantity - tx.receivedQuantity), function(text)
                local quantity = tonumber(text)
                if not GF.Util.IsInteger(quantity) or quantity <= 0 then GF.Util.Print("Enter a positive whole quantity."); return end
                GF.UI.Action(GF.App.MarkReceived, GF.App, tx.id, quantity); Ledger.Refresh()
            end)
        end},
        {"Add proceeds", function()
            local tx = selected(); if not tx then return end
            prompt("Actual total proceeds | quantity (example: 1g 20s|2)", "", function(text)
                local amount, qty = text:match("^(.-)|(%d+)$")
                local copper, reason = GF.Util.ParseMoney(amount)
                if not copper then GF.Util.Print(reason); return end
                GF.UI.Action(GF.App.AddProceeds, GF.App, tx.id, copper, tonumber(qty)); Ledger.Refresh()
            end)
        end},
        {"Verify bought", function()
            local tx = selected(); if not tx then return end
            confirm("I verified this purchase in-game: " .. (tx.itemName or tostring(tx.itemId)) .. ". Charge " .. W.FormatMoney(tx.purchasedCost) .. " to budget?", function()
                GF.UI.Action(GF.App.ResolveTransaction, GF.App, tx.id, true); Ledger.Refresh()
            end)
        end},
        {"Verify failed", function()
            local tx = selected(); if not tx then return end
            confirm("I verified this purchase failed and no gold was spent. Release its pending status?", function()
                GF.UI.Action(GF.App.ResolveTransaction, GF.App, tx.id, false); Ledger.Refresh()
            end)
        end},
        {"Reverse disposal", function()
            local tx = selected(); if not tx then return end
            confirm("Reverse the last recorded disposal after verifying a full buyback/refund?", function()
                local result, reason = GF.App.ledger:ReverseLastDisposal(tx.id)
                if not result then GF.Util.Print(reason) end
                GF.App:Save(); Ledger.Refresh()
            end)
        end},
        {"Manual entry", function() Ledger.ShowManualEntryDialog() end},
    }
    Ledger.actionButtons = {}
    for i, action in ipairs(actions) do
        local b = W.CreateButton(pane, GF.L[action[1]], 160, 28)
        b:SetPoint("BOTTOMLEFT", 12 + ((i - 1) % 3) * 168, 14 + (1 - math.floor((i - 1) / 3)) * 34)
        b:SetScript("OnClick", action[2])
        Ledger.actionButtons[i] = b
    end
    return f
end
function Ledger.Refresh()
    if not Ledger.frame then return end
    local m = GF.App:GetLedgerMetrics()
    Ledger.tiles.transactions.value:SetText(tostring(m.transactions))
    Ledger.tiles.spend.value:SetText(W.FormatMoney(m.confirmedSpend))
    Ledger.tiles.proceeds.value:SetText(W.FormatMoney(m.realizedProceeds))
    Ledger.tiles.profit.value:SetText(Theme.Paint(m.realizedProfit >= 0 and "good" or "bad", W.FormatMoney(m.realizedProfit)))
    Ledger.tiles.uncertain.value:SetText(m.uncertainSpend > 0 and Theme.Paint("warn", W.FormatMoney(m.uncertainSpend)) or "-")
    Ledger.summary:SetText(string.format(GF.L["Mail / merchant observations: %d / %d"], #GF.Mailbox.observations, #GF.Merchant.observations))

    local data = GF.App:GetLedgerTransactions({})
    data = GF.Util.SortStable(data, function(a, b) return (a.createdAt or 0) > (b.createdAt or 0) end)
    Ledger.empty:SetShown(#data == 0)
    if not Ledger.selectedId and data[1] then Ledger.selectedId = data[1].id end
    local offset = math.floor((Ledger.scroll:GetVerticalScroll() or 0) / ROW_H)
    local count = math.max(1, math.ceil(Ledger.scroll:GetHeight() / ROW_H) + 1)
    for i = 1, count do
        local row = Ledger.rows[i]
        if not row then
            row = W.CreateButton(Ledger.content, "", LIST_W - 34, ROW_H - 2)
            row.selectedTex = row:CreateTexture(nil, "BACKGROUND")
            row.selectedTex:SetAllPoints()
            row.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], 0.3)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(28, 28)
            row.icon:SetPoint("LEFT", 10, 0)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            row.name = W.CreateFontString(row, "", "GameFontHighlight")
            row.name:SetPoint("TOPLEFT", 46, -5)
            row.name:SetWidth(250)
            row.name:SetJustifyH("LEFT")
            row.sub = W.CreateFontString(row, "", "GameFontHighlightSmall")
            row.sub:SetPoint("TOPLEFT", 46, -21)
            row.sub:SetWidth(250)
            row.sub:SetJustifyH("LEFT")
            row.cost = W.CreateFontString(row, "", "GameFontNormal")
            row.cost:SetPoint("TOPRIGHT", -10, -5)
            row.cost:SetJustifyH("RIGHT")
            row.profit = W.CreateFontString(row, "", "GameFontHighlightSmall")
            row.profit:SetPoint("TOPRIGHT", -10, -21)
            row.profit:SetJustifyH("RIGHT")
            row:SetScript("OnClick", function(self) Ledger.selectedId = self.tx.id; Ledger.Refresh() end)
            Ledger.rows[i] = row
        end
        row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -(offset + i - 1) * ROW_H)
        local tx = data[offset + i]
        row:SetShown(tx ~= nil)
        if tx then
            row.tx = tx
            row.name:SetText(tx.itemName or ("#" .. tostring(tx.itemId)))
            row.sub:SetText(string.format("%s   %s   %d/%d", Theme.Paint(Ledger.StatusColor(tx.status), tostring(tx.status)),
                date("%m-%d %H:%M", math.floor(tx.createdAt or 0)), tx.receivedQuantity, tx.purchasedQuantity))
            row.cost:SetText(W.FormatMoney(tx.purchasedCost))
            local profit = tx.realizedProceeds - tx.allocatedCost
            row.profit:SetText(Theme.Paint(profit >= 0 and "good" or "bad", W.FormatMoney(profit)))
            local icon = itemIcon(tx.itemId)
            if icon then row.icon:SetTexture(icon) end
            row.icon:SetShown(icon ~= nil)
            row.selectedTex:SetShown(tx.id == Ledger.selectedId)
        end
    end
    for i = count + 1, #Ledger.rows do Ledger.rows[i]:Hide() end
    Ledger.content:SetHeight(math.max(#data * ROW_H, Ledger.scroll:GetHeight()))

    local tx = Ledger.selectedId and GF.App.ledger:Get(Ledger.selectedId)
    local d = Ledger.detail
    if tx then
        d.title:SetText(tx.itemName or ("#" .. tostring(tx.itemId)))
        d.sub:SetText(string.format("%s   %s   %s", Theme.Paint(Ledger.StatusColor(tx.status), tostring(tx.status)),
            date("%Y-%m-%d %H:%M", math.floor(tx.createdAt or 0)), tx.manual and GF.L["manual entry"] or tostring(tx.strategy or "")))
        local profit = tx.realizedProceeds - tx.allocatedCost
        local rows = {{GF.L["Bought"], string.format("%d", tx.purchasedQuantity)}, {GF.L["Received"], string.format("%d", tx.receivedQuantity)},
            {GF.L["Cost"], W.FormatMoney(tx.purchasedCost)}, {GF.L["Proceeds"], W.FormatMoney(tx.realizedProceeds)},
            {GF.L["Cost of sold items"], W.FormatMoney(tx.allocatedCost)},
            {GF.L["Realized profit"], Theme.Paint(profit >= 0 and "good" or "bad", W.FormatMoney(profit))}}
        for i, pair in ipairs(d.numbers) do pair.label:SetText(rows[i][1]); pair.value:SetText(rows[i][2]) end
        local icon = itemIcon(tx.itemId)
        if icon then d.icon:SetTexture(icon) end
        d.icon:SetShown(icon ~= nil)
        d.hint:SetText(GF.L["Verify uncertain purchases in the game, then mark them bought or failed."])
    else
        d.title:SetText(GF.L["Select a transaction"])
        d.sub:SetText("")
        for _, pair in ipairs(d.numbers) do pair.label:SetText(""); pair.value:SetText("") end
        d.icon:Hide()
        d.hint:SetText("")
    end
    for _, b in ipairs(Ledger.actionButtons) do b:SetEnabled(tx ~= nil or b == Ledger.actionButtons[#Ledger.actionButtons]) end
end
function Ledger.ShowManualEntryDialog()
    prompt("strategy|itemID|quantity|cost (example: vendor|123|2|1g)", "", function(text)
        local strategy, item, qty, amount = text:match("^(%a+)|(%d+)|(%d+)|(.+)$")
        local copper, reason = GF.Util.ParseMoney(amount)
        if not copper then GF.Util.Print(reason); return end
        local tx, err = GF.App.ledger:Create({strategy = strategy, itemId = tonumber(item), purchasedQuantity = tonumber(qty),
            purchasedCost = copper, marketKey = GF.App:GetMarketKey(), characterKey = GF.Settings.GetCharacterKey(),
            status = GF.TX_STATUS.RECEIVED, receivedQuantity = tonumber(qty), manual = true, source = "manual"})
        if not tx then GF.Util.Print(err); return end
        GF.App:Save(); Ledger.Refresh()
    end)
end
function Ledger.GetFrame() return Ledger.frame end
