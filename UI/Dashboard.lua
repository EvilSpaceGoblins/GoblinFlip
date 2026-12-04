-- Dashboard: wealth, bought vs sold, margin and the transaction details, all from
-- the ledger and the overview data. This is the proper replacement for the old
-- (dead) dashboard: it is wired into the tab set and rendered by tests.

local _, GF = ...
local Dash, W = {}, GF.UI.Widgets
GF.UI.Dashboard = Dash
local Theme = GF.UI.Theme

local function money(copper)
    if copper == nil then return GF.L["unknown"] end
    return GF.Util.FormatMoney(copper)
end

local function signedMoney(copper)
    return Theme.Paint(copper >= 0 and "good" or "bad", (copper >= 0 and "+" or "") .. money(copper))
end

local function short(key) return key and (key:match("[^/]+$") or key) or "-" end

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" or not itemId then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local STATUS_COLOR = {
    submitted = "warn", uncertain = "warn", failed = "bad", cancelled = "bad",
    disposed = "good", partially_disposed = "good", received = "good", partially_received = "accent",
    confirmed = "accent", awaiting_mail = "accent",
}

local function statusColor(status)
    return STATUS_COLOR[status] or "accent"
end

--- Text for every card from plain dashboard data; separate so tests need no client.
function Dash.Format(o)
    local m, o_data = o.metrics, o
    local t = {}
    t.wealth = o_data.wealth or GF.L["No history yet."]
    t.today = o_data.today and signedMoney(o_data.today) or ""
    t.bought = money(m.confirmedSpend)
    t.boughtSub = string.format("%d %s", m.transactions, GF.L["transactions"])
    t.sold = money(m.realizedProceeds)
    t.soldSub = string.format("%d %s", m.disposedTransactions, GF.L["disposed"])
    t.margin = signedMoney(m.realizedProfit)
    if m.realizedCost > 0 then
        t.marginSub = string.format("%.0f%% ROI  ·  %s %s", m.realizedRoi or 0,
            money(m.realizedCost), GF.L["realized cost"])
    else
        t.marginSub = "-"
    end
    t.pending = m.pendingSpend > 0 and money(m.pendingSpend) or "-"
    t.uncertain = m.uncertainSpend > 0 and Theme.Paint("warn", money(m.uncertainSpend)) or "-"
    t.inventory = money(m.inventoryCost)
    t.resale = money(m.estimatedResale)
    t.awaiting = m.awaitingReceipt > 0 and tostring(m.awaitingReceipt) or "-"
    t.mail = m.pendingMail > 0 and tostring(m.pendingMail) or "-"
    t.income = o_data.flow and o_data.flow.income > 0 and signedMoney(o_data.flow.income) or "-"
    t.spend = o_data.flow and o_data.flow.spend > 0 and signedMoney(-o_data.flow.spend) or "-"
    if o_data.flow then
        t.net = (o_data.flow.net or 0) >= 0 and signedMoney(o_data.flow.net or 0)
            or Theme.Paint("bad", signedMoney(o_data.flow.net or 0))
    else
        t.net = "-"
    end
    if o_data.flow and o_data.flow.topSource then
        t.topSource = short(o_data.flow.topSource.category) .. " " .. signedMoney(o_data.flow.topSource.amount)
    else
        t.topSource = "-"
    end
    if o_data.flow and o_data.flow.topSpend then
        t.topSpend = short(o_data.flow.topSpend.category) .. " " .. signedMoney(-o_data.flow.topSpend.amount)
    else
        t.topSpend = "-"
    end
    return t
end

function Dash.Refresh()
    if not Dash.frame then return end
    local overview = GF.App:GetOverview(30)
    local metrics = GF.App:GetLedgerMetrics()
    local series = overview.series or {}
    local last = series[#series]
    local today = series[#series] and series[#series - 1] and (series[#series].total - series[#series - 1].total) or nil
    local data = {
        wealth = last and money(last.total) or nil,
        today = today,
        metrics = metrics,
        flow = overview.flow,
        lastScanAt = overview.lastScanAt,
        now = overview.now,
    }
    local t = Dash.Format(data)
    Dash.wealthTile.value:SetText(t.wealth)
    Dash.wealthTile.sub:SetText(t.today)
    Dash.boughtTile.value:SetText(t.bought)
    Dash.boughtTile.sub:SetText(t.boughtSub)
    Dash.soldTile.value:SetText(t.sold)
    Dash.soldTile.sub:SetText(t.soldSub)
    Dash.marginTile.value:SetText(t.margin)
    Dash.marginTile.sub:SetText(t.marginSub)

    -- bought vs sold vs margin bars
    local maxVal = math.max(metrics.confirmedSpend or 0, metrics.realizedProceeds or 0,
        math.abs(metrics.realizedProfit or 0), 1)
    local widths = {
        math.max(1, 232 * (metrics.confirmedSpend or 0) / maxVal),
        math.max(1, 232 * (metrics.realizedProceeds or 0) / maxVal),
        math.max(1, 232 * math.abs(metrics.realizedProfit or 0) / maxVal),
    }
    for i, bar in ipairs(Dash.marginTile.bars or {}) do
        bar:SetWidth(widths[i])
        bar:SetShown(widths[i] > 0)
    end
    if Dash.marginTile.legend then
        Dash.marginTile.legend:SetText(string.format("%s %s · %s %s · %s %s",
            GF.L["Bought"], money(metrics.confirmedSpend or 0),
            GF.L["Sold"], money(metrics.realizedProceeds or 0),
            GF.L["Margin"], signedMoney(metrics.realizedProfit or 0)))
    end

    -- ledger card
    Dash.ledgerText:SetText(table.concat({
        string.format(GF.L["Pending spend: %s"], t.pending),
        string.format(GF.L["Uncertain: %s"], t.uncertain),
        string.format(GF.L["In inventory: %s"], t.inventory),
        string.format(GF.L["Estimated resale: %s"], t.resale),
        string.format(GF.L["Awaiting receipt: %s · Mail pending: %s"], t.awaiting, t.mail),
    }, "\n"))

    -- flow card
    Dash.flowText:SetText(table.concat({
        string.format(GF.L["Income: %s"], t.income),
        string.format(GF.L["Spending: %s"], t.spend),
        string.format(GF.L["Net: %s"], t.net),
        string.format(GF.L["Top source: %s"], t.topSource),
        string.format(GF.L["Top spend: %s"], t.topSpend),
    }, "\n"))

    -- top deals: highest realized profit transactions
    local txs = GF.App:GetLedgerTransactions({})
    local deals = {}
    for _, tx in ipairs(txs) do
        local profit = (tx.realizedProceeds or 0) - (tx.allocatedCost or 0)
        if profit > 0 then deals[#deals + 1] = {tx = tx, profit = profit} end
    end
    table.sort(deals, function(a, b) return a.profit > b.profit end)
    for i = 1, #Dash.dealRows do
        local row = Dash.dealRows[i]
        local d = deals[i]
        if d then
            row.name:SetText(d.tx.itemName or ("#" .. tostring(d.tx.itemId)))
            row.detail:SetText(string.format("%s → %s", money(d.tx.allocatedCost or 0),
                money(d.tx.realizedProceeds or 0)))
            row.profit:SetText(signedMoney(d.profit))
            local icon = itemIcon(d.tx.itemId)
            if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
            row.name:Show(); row.detail:Show(); row.profit:Show()
        else
            row.name:Hide(); row.detail:Hide(); row.profit:Hide(); row.icon:Hide()
        end
    end
    Dash.dealsEmpty:SetShown(#deals == 0)

    -- recent purchases
    local recent = {}
    for _, tx in ipairs(txs) do recent[#recent + 1] = tx end
    table.sort(recent, function(a, b) return (a.createdAt or 0) > (b.createdAt or 0) end)
    for i = 1, #Dash.recentRows do
        local row = Dash.recentRows[i]
        local tx = recent[i]
        if tx then
            row.name:SetText(tx.itemName or ("#" .. tostring(tx.itemId)))
            row.cost:SetText(money(tx.purchasedCost))
            row.status:SetText(Theme.Paint(statusColor(tx.status), tx.status))
            local icon = itemIcon(tx.itemId)
            if icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
            row.name:Show(); row.cost:Show(); row.status:Show()
        else
            row.name:Hide(); row.cost:Hide(); row.status:Hide(); row.icon:Hide()
        end
    end
    Dash.recentEmpty:SetShown(#recent == 0)

    -- footer
    local age = overview.lastScanAt and overview.lastScanAt > 0
        and string.format("%s %d min", GF.L["last scan"], math.floor((overview.now - overview.lastScanAt) / 60))
        or GF.L["No scan yet."]
    Dash.footer:SetText(string.format("%s   ·   %s", age, GF.L["data from the ledger and wealth history"]))
end

function Dash.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Dash.frame = f

    -- title strip
    local title = W.CreateFontString(f, GF.L["Dashboard"], "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 2, -4)
    title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    Dash.dateText = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Dash.dateText:SetPoint("TOPRIGHT", -6, -8)
    Dash.dateText:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    -- tiles row
    local tileDefs = {
        {key = "wealth", title = GF.L["Wealth"]},
        {key = "bought", title = GF.L["Bought"]},
        {key = "sold", title = GF.L["Sold"]},
        {key = "margin", title = GF.L["Margin"]},
    }
    for i, d in ipairs(tileDefs) do
        local tile = Theme.Tile(f, (i - 1) * 262, -34, 252, 128, d.title)
        tile.value:SetFontObject("GameFontNormalLarge")
        tile.value:ClearAllPoints()
        tile.value:SetPoint("TOPLEFT", 10, -28)
        tile.sub:ClearAllPoints()
        tile.sub:SetPoint("TOPLEFT", 10, -50)
        tile.sub:SetWordWrap(false)
        tile.sub:SetWidth(232)
        tile.sub:SetJustifyH("LEFT")
        Dash[d.key .. "Tile"] = tile
    end

    -- Margin tile: bought vs sold vs margin, as a three-bar comparison.
    local marginTile = Dash.marginTile
    local barColors = {
        {0.96, 0.76, 0.32, 1},   -- bought (gold)
        {0.30, 0.80, 0.35, 1},   -- sold (green)
        {0.55, 0.70, 0.90, 1},   -- margin (blue)
    }
    marginTile.bars = {}
    for i = 1, 3 do
        local bar = marginTile:CreateTexture(nil, "ARTWORK")
        bar:SetSize(1, 6)
        bar:SetPoint("TOPLEFT", 10, -70 - (i - 1) * 9)
        bar:SetColorTexture(barColors[i][1], barColors[i][2], barColors[i][3], barColors[i][4])
        marginTile.bars[i] = bar
    end
    local legend = W.CreateFontString(marginTile, "", "GameFontHighlightSmall")
    legend:SetPoint("TOPLEFT", 10, -100)
    legend:SetWidth(232)
    legend:SetJustifyH("LEFT")
    legend:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    marginTile.legend = legend

    -- ledger card + flow card
    local ledger = Theme.Card(f, 0, -170, 512, 160, GF.L["Ledger"])
    Dash.ledgerText = W.CreateFontString(ledger, "", "GameFontHighlightSmall")
    Dash.ledgerText:SetPoint("TOPLEFT", 10, -32)
    Dash.ledgerText:SetWidth(492)
    Dash.ledgerText:SetJustifyH("LEFT")
    Dash.ledgerText:SetJustifyV("TOP")
    local flow = Theme.Card(f, 526, -170, 512, 160, GF.L["Gold flow"])
    Dash.flowText = W.CreateFontString(flow, "", "GameFontHighlightSmall")
    Dash.flowText:SetPoint("TOPLEFT", 10, -32)
    Dash.flowText:SetWidth(492)
    Dash.flowText:SetJustifyH("LEFT")
    Dash.flowText:SetJustifyV("TOP")

    -- top deals + recent purchases
    local deals = Theme.Card(f, 0, -342, 512, 210, GF.L["Best deals"])
    Dash.dealRows = {}
    for i = 1, 5 do
        local row = {}
        row.icon = deals:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 34)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.name = W.CreateFontString(deals, "", "GameFontHighlightSmall")
        row.name:SetPoint("TOPLEFT", 38, -30 - (i - 1) * 34)
        row.name:SetWidth(240)
        row.name:SetJustifyH("LEFT")
        row.detail = W.CreateFontString(deals, "", "GameFontHighlightSmall")
        row.detail:SetPoint("TOPLEFT", 38, -48 - (i - 1) * 34)
        row.detail:SetWidth(240)
        row.detail:SetJustifyH("LEFT")
        row.detail:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        row.profit = W.CreateFontString(deals, "", "GameFontHighlightSmall")
        row.profit:SetPoint("TOPRIGHT", -12, -34 - (i - 1) * 34)
        row.profit:SetWidth(90)
        row.profit:SetJustifyH("RIGHT")
        Dash.dealRows[i] = row
    end
    Dash.dealsEmpty = W.CreateFontString(deals, Theme.Paint("muted", GF.L["No realized profits yet."]),
        "GameFontHighlightSmall")
    Dash.dealsEmpty:SetPoint("TOPLEFT", 12, -34)

    local recent = Theme.Card(f, 526, -342, 512, 210, GF.L["Recent purchases"])
    Dash.recentRows = {}
    for i = 1, 5 do
        local row = {}
        row.icon = recent:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 34)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.name = W.CreateFontString(recent, "", "GameFontHighlightSmall")
        row.name:SetPoint("TOPLEFT", 38, -30 - (i - 1) * 34)
        row.name:SetWidth(240)
        row.name:SetJustifyH("LEFT")
        row.cost = W.CreateFontString(recent, "", "GameFontHighlightSmall")
        row.cost:SetPoint("TOPLEFT", 38, -48 - (i - 1) * 34)
        row.cost:SetWidth(240)
        row.cost:SetJustifyH("LEFT")
        row.cost:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        row.status = W.CreateFontString(recent, "", "GameFontHighlightSmall")
        row.status:SetPoint("TOPRIGHT", -12, -34 - (i - 1) * 34)
        row.status:SetWidth(90)
        row.status:SetJustifyH("RIGHT")
        Dash.recentRows[i] = row
    end
    Dash.recentEmpty = W.CreateFontString(recent, Theme.Paint("muted", GF.L["No purchases yet."]),
        "GameFontHighlightSmall")
    Dash.recentEmpty:SetPoint("TOPLEFT", 12, -34)

    -- footer
    Dash.footer = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Dash.footer:SetPoint("BOTTOMLEFT", 2, 2)
    Dash.footer:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    Dash.dateText:SetText(date("%Y-%m-%d"))
    Dash.Refresh()
    return f
end
