-- Overview page: wealth, income and what to do next, in one screen. All numbers come from
-- App:GetOverview(); this file only lays them out. Text is built by the pure Overview.Format.

local _, GF = ...

local Overview, W = {range = 30}, GF.UI.Widgets
GF.UI.Overview = Overview
local Theme, Charts = GF.UI.Theme, GF.UI.Charts

local function money(copper)
    if copper == nil then return GF.L["unknown"] end
    return GF.Util.FormatMoney(copper)
end

local function short(key) return key:match("[^/]+$") or key end

local function itemName(itemId)
    local ok, name = pcall(function() return select(1, GetItemInfo(itemId)) end)
    if ok and type(name) == "string" then return name end
    return "#" .. tostring(itemId)
end

local function signedMoney(copper)
    return Theme.Paint(copper >= 0 and "good" or "bad", (copper >= 0 and "+" or "") .. money(copper))
end

--- Text for every card from plain overview data; separate so tests need no client.
function Overview.Format(o)
    local t, s = {}, o.summary
    local last = o.series[#o.series]
    t.wealth = last and money(last.total) or GF.L["No history yet. It builds up as you log in."]
    local today = o.series[#o.series] and o.series[#o.series - 1] and (o.series[#o.series].total - o.series[#o.series - 1].total)
    t.today = today and (signedMoney(today) .. " " .. GF.L["today"]) or ""
    t.change = s.days > 0 and signedMoney(s.sum) or "-"
    t.average = s.days > 0 and (signedMoney(s.average) .. " / " .. GF.L["day"]) or "-"
    t.sell = money(o.sellValue)
    local lines = {}
    for i, r in ipairs(o.topSell) do
        lines[#lines + 1] = string.format("%s x%d   %s", itemName(r.itemId), r.qty, money(r.value))
        if i >= 6 then break end
    end
    t.topSell = #lines > 0 and table.concat(lines, "\n") or Theme.Paint("muted", GF.L["Nothing to sell yet. Open your bank and mailbox once."])
    if o.bestCraft then
        local c = o.bestCraft
        t.craft = string.format("%s%s   %s %s", c.crafter and ("[" .. short(c.crafter) .. "] ") or "", c.name,
            GF.L["profit"], money(c.profit))
    else
        t.craft = Theme.Paint("muted", GF.L["Open each profession once to index it."])
    end
    t.records = s.best and string.format("%s %s    %s %s    %s %d", GF.L["best day"], money(s.best.delta),
        GF.L["worst day"], money(s.worst.delta), GF.L["streak"], s.streak) or "-"
    t.health = o.lastScanAt and o.lastScanAt > 0 and string.format("%s %d min", GF.L["last scan"], math.floor((o.now - o.lastScanAt) / 60))
        or GF.L["No scan yet. Open the auction house and scan."]
    local CAT = {auction = GF.L["Auction house"], vendor = GF.L["Vendor"], repairs = GF.L["Repairs"], mail = GF.L["Mail"],
        quest = GF.L["Quests"], trade = GF.L["Trading"], loot = GF.L["Loot"], other = GF.L["Other"]}
    local fl = o.flow
    t.income = fl and fl.income > 0 and string.format("%s %s", GF.L["Income"], Theme.Paint("good", money(fl.income))) or ""
    t.spend = fl and fl.spend > 0 and string.format("%s %s", GF.L["Spending"], Theme.Paint("bad", money(fl.spend))) or ""
    t.topSource = fl and fl.topSource and string.format("%s %s  %s", GF.L["Top source"], CAT[fl.topSource.category] or fl.topSource.category,
        Theme.Paint("good", money(fl.topSource.amount))) or Theme.Paint("muted", GF.L["Gold flow is recorded from now on."])
    t.topSpend = fl and fl.topSpend and string.format("%s %s  %s", GF.L["Top spending"], CAT[fl.topSpend.category] or fl.topSpend.category,
        Theme.Paint("bad", money(fl.topSpend.amount))) or ""
    t.legend = last and string.format("%s %s (%d%%)    %s %s (%d%%)", GF.L["Gold"], money(last.gold),
        last.total > 0 and math.floor(last.gold * 100 / last.total) or 0, GF.L["Items"], money(last.items),
        last.total > 0 and math.floor(last.items * 100 / last.total) or 0) or ""
    return t
end

local RANGES = {7, 30, 90, 365}

function Overview.Refresh()
    if not Overview.frame then return end
    -- first open should already show data: take today's gold and a bag scan if none was taken in the last minute
    local now = GF.App:Now()
    if not Overview.lastCapture or now - Overview.lastCapture > 60 then
        Overview.lastCapture = now
        if GF.Inventory and GF.Inventory.Scan then pcall(GF.Inventory.Scan, "bags") end
        pcall(GF.App.RecordWealth, GF.App)
    end
    local o = GF.App:GetOverview(Overview.range)
    local t = Overview.Format(o)
    local last = o.series[#o.series]

    for _, chip in ipairs(Overview.chips) do Theme.SetActive(chip, chip.days == Overview.range) end

    Overview.wealthTile.value:SetText(t.wealth)
    Overview.wealthTile.sub:SetText(t.today)
    Overview.legend:SetText(t.legend)
    local trackW = Overview.track:GetWidth()
    local goldShare = (last and last.total > 0) and (last.gold / last.total) or 0
    Overview.barGold:SetWidth(math.max(1, trackW * goldShare))
    Overview.barItems:SetWidth(math.max(1, trackW * (1 - goldShare)))
    Overview.barItems:SetShown(last ~= nil and goldShare < 1)
    Overview.barGold:SetShown(last ~= nil and goldShare > 0)

    local totals, deltas = {}, {}
    for _, p in ipairs(o.series) do totals[#totals + 1] = p.total end
    for _, d in ipairs(GF.Domain.Wealth.Deltas(o.series)) do deltas[#deltas + 1] = d.delta end
    Charts.Draw(Overview.wealthChart, totals)
    Charts.Draw(Overview.incomeChart, deltas)
    Overview.incomeTile.value:SetText(t.change)
    Overview.incomeTile.sub:SetText(t.average)
    Overview.flowLine:SetText(t.income .. "   " .. t.spend)
    Overview.topSource:SetText(t.topSource)
    Overview.topSpend:SetText(t.topSpend)

    -- gold per character: name, proportional bar, amount
    local values = {}
    for i, c in ipairs(o.characters) do if i <= #Overview.charRows then values[i] = c.total end end
    local widths = Charts.HBars(values, 110)
    for i, row in ipairs(Overview.charRows) do
        local c = o.characters[i]
        if c then
            row.name:SetText(short(c.key))
            row.amount:SetText(money(c.total))
            row.bar:SetWidth(math.max(1, widths[i]))
            row.name:Show(); row.amount:Show(); row.bar:Show()
        else
            row.name:Hide(); row.amount:Hide(); row.bar:Hide()
        end
    end
    Overview.charEmpty:SetShown(#o.characters == 0)

    Charts.DrawHeatmap(Overview.heat, Charts.Heatmap(o.heat, o.heatEnd, 13), money)
    Overview.records:SetText(t.records)
    Overview.sellTile.body:SetText(t.topSell)
    Overview.sellTile.title:SetText(GF.L["Sell from my account"] .. "  " .. t.sell)
    Overview.craftCard.body:SetText(t.craft .. "     " .. Theme.Paint("muted", t.health))

    local status = GF.App:GetDataStatus()
    for i, item in ipairs(status.items) do
        local mark = item.ok and Theme.Paint("good", "●") or Theme.Paint("bad", "○")
        Overview.dots[i]:SetText(string.format("%s %s", mark, item.label))
    end
    Overview.hint:SetText(Theme.Paint("muted", status.hint))
    local pro = GF.Professions or {}
    Overview.indexButton:SetText(pro.auto == "running" and GF.L["Indexing..."] or GF.L["Index professions"])
    Overview.indexButton:SetEnabled(pro.auto ~= "running")
end

function Overview.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Overview.frame, Overview.chips, Overview.charRows = f, {}, {}

    -- wealth: big number, today's change, gold/items composition bar
    local wealth = Theme.Tile(f, 6, -4, 1048, 110, GF.L["Wealth"])
    Overview.wealthTile = wealth
    wealth.sub:ClearAllPoints()
    wealth.sub:SetPoint("LEFT", wealth.value, "RIGHT", 16, -2)
    Overview.track = CreateFrame("Frame", nil, wealth)
    Overview.track:SetPoint("TOPLEFT", 10, -66)
    Overview.track:SetSize(1028, 12)
    Theme.Fill(Overview.track, {0.12, 0.13, 0.16, 1})
    Overview.barGold = Overview.track:CreateTexture(nil, "ARTWORK")
    Overview.barGold:SetPoint("TOPLEFT")
    Overview.barGold:SetPoint("BOTTOMLEFT")
    Overview.barGold:SetColorTexture(0.90, 0.70, 0.31, 1)
    Overview.barItems = Overview.track:CreateTexture(nil, "ARTWORK")
    Overview.barItems:SetPoint("TOPRIGHT")
    Overview.barItems:SetPoint("BOTTOMRIGHT")
    Overview.barItems:SetColorTexture(0.30, 0.70, 0.40, 1)
    Overview.legend = W.CreateFontString(wealth, "", "GameFontHighlightSmall")
    Overview.legend:SetPoint("TOPLEFT", 10, -84)
    for i, days in ipairs(RANGES) do
        local chip = Theme.Chip(wealth, days .. "d", 48, 22)
        chip.days = days
        chip:SetPoint("TOPRIGHT", -10 - (#RANGES - i) * 52, -8)
        chip:SetScript("OnClick", function() Overview.range = days; Overview.Refresh() end)
        Overview.chips[i] = chip
    end

    local over = Theme.Card(f, 6, -122, 640, 176, GF.L["Wealth over time"])
    Overview.wealthChart = CreateFrame("Frame", nil, over)
    Overview.wealthChart:SetPoint("TOPLEFT", 10, -30)
    Overview.wealthChart:SetSize(620, 136)
    Overview.incomeTile = Theme.Tile(f, 654, -122, 400, 176, GF.L["Net income"])
    Overview.incomeChart = CreateFrame("Frame", nil, Overview.incomeTile)
    Overview.incomeChart:SetPoint("TOPLEFT", 10, -124)
    Overview.incomeChart:SetSize(380, 46)
    Overview.flowLine = W.CreateFontString(Overview.incomeTile, "", "GameFontHighlightSmall")
    Overview.flowLine:SetPoint("TOPLEFT", 10, -72)
    Overview.topSource = W.CreateFontString(Overview.incomeTile, "", "GameFontHighlightSmall")
    Overview.topSource:SetPoint("TOPLEFT", 10, -90)
    Overview.topSpend = W.CreateFontString(Overview.incomeTile, "", "GameFontHighlightSmall")
    Overview.topSpend:SetPoint("TOPLEFT", 10, -106)

    local chars = Theme.Card(f, 6, -306, 340, 190, GF.L["Gold per character"])
    for i = 1, 6 do
        local row = {}
        row.name = W.CreateFontString(chars, "", "GameFontHighlightSmall")
        row.name:SetPoint("TOPLEFT", 10, -32 - (i - 1) * 24)
        row.name:SetWidth(90)
        row.name:SetJustifyH("LEFT")
        row.bar = chars:CreateTexture(nil, "ARTWORK")
        row.bar:SetPoint("TOPLEFT", 104, -34 - (i - 1) * 24)
        row.bar:SetHeight(10)
        row.bar:SetColorTexture(0.90, 0.70, 0.31, 0.9)
        row.amount = W.CreateFontString(chars, "", "GameFontHighlightSmall")
        row.amount:SetPoint("TOPRIGHT", -10, -32 - (i - 1) * 24)
        Overview.charRows[i] = row
    end
    Overview.charEmpty = W.CreateFontString(chars, Theme.Paint("muted", GF.L["Log in on each character once."]), "GameFontHighlightSmall")
    Overview.charEmpty:SetPoint("TOPLEFT", 10, -34)

    local heat = Theme.Card(f, 354, -306, 340, 190, GF.L["Daily net income, 13 weeks"])
    Overview.heat = CreateFrame("Frame", nil, heat)
    Overview.heat:SetPoint("TOPLEFT", 10, -32)
    Overview.heat:SetSize(13 * 16, 7 * 16)
    Overview.records = W.CreateFontString(heat, "", "GameFontHighlightSmall")
    Overview.records:SetPoint("TOPLEFT", 10, -156)
    Overview.records:SetWidth(320)
    Overview.records:SetJustifyH("LEFT")

    Overview.sellTile = Theme.Card(f, 702, -306, 352, 190, GF.L["Sell from my account"])

    -- data strip: which sources have data, one line on what is missing, and the two fix buttons
    local strip = Theme.Card(f, 6, -504, 1048, 46, GF.L["Data"])
    Overview.strip = strip
    Overview.dots = {}
    for i = 1, 5 do
        local fs = W.CreateFontString(strip, "", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 10 + (i - 1) * 150, -22)
        Overview.dots[i] = fs
    end
    Overview.hint = W.CreateFontString(strip, "", "GameFontHighlightSmall")
    Overview.hint:SetPoint("TOPLEFT", 770, -8)
    Overview.hint:SetWidth(270)
    Overview.hint:SetJustifyH("LEFT")
    Overview.indexButton = W.CreateButton(f, GF.L["Index professions"], 150, 22)
    Overview.indexButton:SetPoint("TOPLEFT", 1054 - 330, -556)
    Overview.indexButton:SetScript("OnClick", function()
        local ok, reason = GF.App:IndexProfessions()
        if not ok then GF.Util.Print(GF.App:ReasonText(reason)) end
        Overview.Refresh()
    end)
    Overview.craftCard = Theme.Card(f, 6, -556, 700, 36, GF.L["Best craft now"])
    Overview.craftCard.title:ClearAllPoints()
    Overview.craftCard.title:SetPoint("TOPLEFT", 10, -4)
    Overview.craftCard.body:SetPoint("TOPLEFT", 10, -16)

    Overview.Refresh()
    return f
end
