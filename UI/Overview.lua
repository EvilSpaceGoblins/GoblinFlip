-- Overview page: what to do now, in one screen. All numbers come from App:GetOverview().

local _, GF = ...

local Overview, W = {range = 30}, GF.UI.Widgets
GF.UI.Overview = Overview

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

local function card(parent, x, y, w, h, title)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f:SetPoint("TOPLEFT", x, y)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.08, 0.08, 0.10, 0.75)
    f.title = W.CreateFontString(f, title, "GameFontNormalSmall")
    f.title:SetPoint("TOPLEFT", 8, -6)
    f.body = W.CreateFontString(f, "", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", 8, -24)
    f.body:SetPoint("BOTTOMRIGHT", -8, 6)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    return f
end

--- Text for each card from plain overview data; separate so tests need no client.
function Overview.Format(o)
    local t, s = {}, o.summary
    local last = o.series[#o.series]
    t.wealth = last and money(last.total) or GF.L["No history yet. It builds up as you log in."]
    t.change = s.days > 0 and money(s.sum) or "-"
    t.average = s.days > 0 and (money(s.average) .. " / " .. GF.L["day"]) or "-"
    t.sell = money(o.sellValue)
    local lines = {}
    for i, c in ipairs(o.characters) do
        if i > 8 then break end
        lines[#lines + 1] = string.format("%s   %s", short(c.key), money(c.total))
    end
    t.characters = #lines > 0 and table.concat(lines, "\n") or "-"
    if o.bestCraft then
        local c = o.bestCraft
        t.craft = string.format("%s%s\n%s %s", c.crafter and ("[" .. short(c.crafter) .. "] ") or "", c.name,
            GF.L["profit"], money(c.profit))
    else
        t.craft = GF.L["Open each profession once to index it."]
    end
    local sell = {}
    for _, r in ipairs(o.topSell) do
        sell[#sell + 1] = string.format("%s x%d   %s", itemName(r.itemId), r.qty, money(r.value))
    end
    t.topSell = #sell > 0 and table.concat(sell, "\n") or "-"
    t.records = s.best and string.format("%s %s   %s %s   %s %d", GF.L["best day"], money(s.best.delta),
        GF.L["worst day"], money(s.worst.delta), GF.L["streak"], s.streak) or "-"
    t.health = o.lastScanAt and string.format("%s %d min", GF.L["last scan"], math.floor((o.now - o.lastScanAt) / 60))
        or GF.L["No scan yet. Open the auction house and scan."]
    return t
end

function Overview.Refresh()
    if not Overview.frame then return end
    local o = GF.App:GetOverview(Overview.range)
    local t = Overview.Format(o)
    Overview.cards.wealth.body:SetText(t.wealth)
    Overview.cards.change.body:SetText(t.change)
    Overview.cards.average.body:SetText(t.average)
    Overview.cards.sell.body:SetText(t.sell)
    Overview.cards.characters.body:SetText(t.characters)
    Overview.cards.craft.body:SetText(t.craft)
    Overview.cards.topSell.body:SetText(t.topSell)
    Overview.cards.records.body:SetText(t.records)
    Overview.health:SetText(t.health)
    local totals, deltas = {}, {}
    for _, p in ipairs(o.series) do totals[#totals + 1] = p.total end
    for _, d in ipairs(GF.Domain.Wealth.Deltas(o.series)) do deltas[#deltas + 1] = d.delta end
    GF.UI.Charts.Draw(Overview.wealthChart, totals)
    GF.UI.Charts.Draw(Overview.incomeChart, deltas)
end

function Overview.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Overview.frame, Overview.cards = f, {}
    local c = Overview.cards
    c.wealth = card(f, 5, -5, 255, 62, GF.L["Wealth"])
    c.change = card(f, 270, -5, 255, 62, GF.L["Change in range"])
    c.average = card(f, 535, -5, 255, 62, GF.L["Average per day"])
    c.sell = card(f, 800, -5, 255, 62, GF.L["Sellable on the account"])

    for i, days in ipairs({7, 30, 90, 365}) do
        local b = W.CreateButton(f, tostring(days) .. "d", 50, 20)
        b:SetPoint("TOPLEFT", 5 + (i - 1) * 54, -75)
        b:SetScript("OnClick", function() Overview.range = days; Overview.Refresh() end)
    end

    local wealth = card(f, 5, -100, 520, 170, GF.L["Wealth over time"])
    Overview.wealthChart = CreateFrame("Frame", nil, wealth)
    Overview.wealthChart:SetPoint("TOPLEFT", 8, -24)
    Overview.wealthChart:SetSize(504, 138)
    local income = card(f, 535, -100, 520, 170, GF.L["Net income per day"])
    Overview.incomeChart = CreateFrame("Frame", nil, income)
    Overview.incomeChart:SetPoint("TOPLEFT", 8, -24)
    Overview.incomeChart:SetSize(504, 138)

    c.characters = card(f, 5, -280, 345, 190, GF.L["Gold per character"])
    c.craft = card(f, 360, -280, 345, 190, GF.L["Best craft now"])
    c.topSell = card(f, 715, -280, 340, 190, GF.L["Sell from my account"])
    c.records = card(f, 5, -480, 700, 50, GF.L["Records"])
    Overview.health = W.CreateFontString(f, "", "GameFontHighlightSmall")
    Overview.health:SetPoint("TOPLEFT", 715, -490)

    Overview.Refresh()
    return f
end
