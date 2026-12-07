-- Market page: deals found by comparing the latest scan with the stored price history (Flips,
-- Rare finds), your watchlist, and a profile of the selected item with its price chart and alerts.
-- Nothing here buys: "Search in AH" only fills the auction house search box.

local _, GF = ...

local View, W = {maxRows = 60, mode = "flips"}, GF.UI.Widgets
GF.UI.MarketView = View
local Theme, Charts = GF.UI.Theme, GF.UI.Charts

local LIST_W, ROW_H = 430, 42

local function money(copper) return GF.Util.FormatMoney(copper or 0) end

local function itemName(itemId)
    local name = GF.Util.ItemName(itemId)
    if name then return name end
    return "#" .. tostring(itemId)
end

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local function percent(value)
    if value == nil then return "-" end
    return Theme.Paint(value >= 0 and "good" or "bad", string.format("%s%.0f%%", value >= 0 and "+" or "", value))
end

--- List rows for a mode: {itemId, title, sub, right, sub2}. Pure, so tests need no client.
--- deals are the entries of App:GetDeals(); watch is a list of item ids with their info.
function View.Rows(mode, flips, rares, watch)
    local rows = {}
    local list = mode == "rare" and rares or flips
    if mode == "watch" then
        for _, w in ipairs(watch) do
            rows[#rows + 1] = {itemId = w.itemId, title = itemName(w.itemId),
                sub = w.info and string.format("%s %s", GF.L["market"], money(w.info.market)) or GF.L["no history yet"],
                right = w.info and w.info.cheapest and money(w.info.cheapest) or "-", sub2 = w.info and percent(w.info.change7) or ""}
        end
        return rows
    end
    for _, d in ipairs(list) do
        rows[#rows + 1] = {itemId = d.itemId, title = itemName(d.itemId),
            sub = string.format("%s %s x%d", GF.L["buy"], money(d.buy), d.qty),
            right = Theme.Paint("good", "+" .. money(d.profit)), sub2 = string.format("%.0f%%", d.margin)}
    end
    return rows
end

--- Numbers of the item profile: {label, value} pairs.
function View.Numbers(info, cut)
    if not info then return {} end
    local resale = info.market and math.floor(info.market * (100 - cut) / 100)
    local profit = resale and info.cheapest and (resale - info.cheapest)
    return {
        {GF.L["Cheapest at last scan"], info.cheapest and (money(info.cheapest) .. (info.cheapestQty and (" x" .. info.cheapestQty) or "")) or "-"},
        {GF.L["Market value (14 days)"], money(info.market)},
        {GF.L["Usual price (30 days)"], money(info.usual)},
        {GF.L["7-day change"], percent(info.change7)},
        {GF.L["Sells for after the cut"], resale and money(resale) or "-"},
        {GF.L["Profit per item"], profit and Theme.Paint(profit >= 0 and "good" or "bad", money(profit)) or "-"},
        {GF.L["Days of data"], tostring(info.days)},
        {GF.L["Last seen"], info.fresh and GF.L["in the last scan"] or GF.L["older"]},
    }
end

function View.Select(itemId)
    View.selected = itemId
    View.Refresh()
end

local function watchItems()
    local list = {}
    for id in pairs(GF.Settings.db.watchlist or {}) do list[#list + 1] = id end
    table.sort(list)
    local out = {}
    for _, id in ipairs(list) do out[#out + 1] = {itemId = id, info = GF.App:GetMarketInfo(id)} end
    return out
end

function View.Lookup(text)
    local id = tonumber(text) or tonumber(tostring(text):match("item:(%d+)"))
    if not id then GF.Util.Print(GF.L["Enter an item id or paste an item link."]); return end
    if not GF.App:GetMarketInfo(id) then GF.Util.Print(GF.L["No price history for this item yet."]) end
    View.selected = id
    View.Refresh()
end

function View.Refresh()
    if not View.frame then return end
    local flips, rares = GF.App:GetDeals()
    local rows = View.Rows(View.mode, flips, rares, View.mode == "watch" and watchItems() or {})
    for _, chip in ipairs(View.chips) do Theme.SetActive(chip, chip.mode == View.mode) end
    View.empty:SetShown(#rows == 0)
    local hasHistory = GF.App:HistoryStore(GF.App.identity and GF.App.identity.key or "")
    View.empty:SetText(View.mode == "watch" and GF.L["Nothing on your watchlist. Select an item and press Watch."]
        or (hasHistory and GF.L["No deals in the latest scan. They appear once a few days of prices are stored."]
        or GF.L["No price history yet. Scan the auction house; every scan adds to it."]))
    for i, b in ipairs(View.rowButtons) do
        local r = rows[i]
        if r then
            b.itemId = r.itemId
            b.cells[1]:SetText(r.title)
            b.cells[2]:SetText(r.sub)
            b.cells[3]:SetText(r.right)
            b.cells[4]:SetText(r.sub2)
            local icon = itemIcon(r.itemId)
            if icon then b.icon:SetTexture(icon) end
            b.icon:SetShown(icon ~= nil)
            b.selectedTex:SetShown(r.itemId == View.selected)
            b:Show()
        else
            b.itemId = nil
            b:Hide()
        end
    end

    local d = View.detail
    local id = View.selected
    local info = id and GF.App:GetMarketInfo(id)
    d.title:SetText(id and itemName(id) or GF.L["Select an item"])
    d.sub:SetText(id and (info and string.format("%s %d", GF.L["Item"], id) or GF.L["No price history for this item yet."]) or "")
    local icon = id and itemIcon(id)
    if icon then d.icon:SetTexture(icon) end
    d.icon:SetShown(icon ~= nil)
    local numbers = View.Numbers(info, GF.App:AhCut())
    for i, pair in ipairs(d.numbers) do
        local n = numbers[i]
        pair.label:SetText(n and n[1] or "")
        pair.value:SetText(n and n[2] or "")
    end
    -- one bar per stored day, scaled from a little below the lowest price so changes are visible
    local values = {}
    if info then
        local lo, hi = math.huge, 0
        for _, p in ipairs(info.points) do lo, hi = math.min(lo, p.price), math.max(hi, p.price) end
        local floor = math.max(0, lo - math.max(1, (hi - lo)) * 0.35)
        for _, p in ipairs(info.points) do values[#values + 1] = p.price - floor end
        d.range:SetText(string.format("%s %s   %s %s", GF.L["low"], money(lo), GF.L["high"], money(hi)))
    else
        d.range:SetText("")
    end
    Charts.Draw(d.chart, values)
    d.chartEmpty:SetShown(#values == 0)

    local alert = id and GF.App:PriceAlerts()[id]
    d.alertText:SetText(alert and string.format("%s%s%s", alert.below and (GF.L["below"] .. " " .. money(alert.below)) or "",
        (alert.below and alert.above) and "   " or "", alert.above and (GF.L["above"] .. " " .. money(alert.above)) or "") or GF.L["No alert set"])
    d.watch:SetText(id and GF.App:IsWatched(id) and GF.L["Unwatch"] or GF.L["Watch"])
    for _, b in ipairs({d.watch, d.search, d.below, d.above, d.clear}) do b:SetEnabled(id ~= nil) end
end

function View.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    View.frame = f
    View.chips = {}

    local modes = {{"flips", GF.L["Flips"]}, {"rare", GF.L["Rare finds"]}, {"watch", GF.L["Watchlist"]}}
    for i, m in ipairs(modes) do
        local chip = Theme.Chip(f, m[2], 130, 26)
        chip.mode = m[1]
        chip:SetPoint("TOPLEFT", (i - 1) * 136, 0)
        chip:SetScript("OnClick", function() View.mode = m[1]; View.Refresh() end)
        View.chips[i] = chip
    end
    local lookup = W.CreateButton(f, GF.L["Look up"], 100, 24)
    lookup:SetPoint("TOPRIGHT", 0, -1)
    View.lookupBox = W.CreateEditBox(f, 200, 22, 60)
    View.lookupBox:SetPoint("RIGHT", lookup, "LEFT", -14, 0)
    View.lookupBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); View.Lookup(self:GetText()) end)
    lookup:SetScript("OnClick", function() View.Lookup(View.lookupBox:GetText()) end)
    local lookupLabel = W.CreateFontString(f, GF.L["Item id or link"], "GameFontHighlightSmall")
    lookupLabel:SetPoint("RIGHT", View.lookupBox, "LEFT", -12, 0)
    lookupLabel:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local list = Theme.Panel(CreateFrame("Frame", nil, f))
    list:SetPoint("TOPLEFT", 0, -36)
    list:SetSize(LIST_W, 550)
    View.empty = W.CreateFontString(list, "", "GameFontNormal")
    View.empty:SetPoint("TOPLEFT", 14, -16)
    View.empty:SetWidth(LIST_W - 40)
    View.empty:SetJustifyH("LEFT")
    local scroll, content = W.CreateScrollFrame(list)
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content:SetWidth(LIST_W - 34)
    content:SetHeight(View.maxRows * ROW_H)
    View.rowButtons = {}
    for i = 1, View.maxRows do
        local b = W.CreateRow(content, LIST_W - 34, ROW_H - 2)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        b.selectedTex = b:CreateTexture(nil, "BACKGROUND")
        b.selectedTex:SetAllPoints()
        b.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], 0.3)
        b.selectedTex:Hide()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(30, 30)
        b.icon:SetPoint("LEFT", 8, 0)
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local name = W.CreateFontString(b, "", "GameFontHighlight")
        name:SetPoint("TOPLEFT", 46, -5)
        name:SetWidth(215)
        name:SetWordWrap(false)
        name:SetJustifyH("LEFT")
        local sub = W.CreateFontString(b, "", "GameFontHighlightSmall")
        sub:SetPoint("TOPLEFT", 46, -22)
        sub:SetWidth(215)
        sub:SetWordWrap(false)
        sub:SetJustifyH("LEFT")
        sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local right = W.CreateFontString(b, "", "GameFontNormal")
        right:SetPoint("TOPRIGHT", -8, -5)
        right:SetWidth(120)
        right:SetWordWrap(false)
        right:SetJustifyH("RIGHT")
        local sub2 = W.CreateFontString(b, "", "GameFontHighlightSmall")
        sub2:SetPoint("TOPRIGHT", -8, -22)
        sub2:SetWidth(120)
        sub2:SetWordWrap(false)
        sub2:SetJustifyH("RIGHT")
        sub2:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        b.cells = {name, sub, right, sub2}
        b:SetScript("OnClick", function(self) View.Select(self.itemId) end)
        b:Hide()
        View.rowButtons[i] = b
    end

    local pane = Theme.Panel(CreateFrame("Frame", nil, f))
    pane:SetPoint("TOPLEFT", LIST_W + 10, -36)
    pane:SetPoint("BOTTOMRIGHT")
    local d = {numbers = {}}
    View.detail = d
    d.icon = pane:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(44, 44)
    d.icon:SetPoint("TOPLEFT", 14, -14)
    d.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    d.title = W.CreateFontString(pane, "", "GameFontNormalLarge")
    d.title:SetPoint("TOPLEFT", 68, -16)
    d.title:SetWidth(520)
    d.title:SetWordWrap(false)
    d.title:SetJustifyH("LEFT")
    d.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    d.sub = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", 68, -42)
    d.sub:SetWidth(520)
    d.sub:SetWordWrap(false)
    d.sub:SetJustifyH("LEFT")
    d.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local numbers = Theme.Card(pane, 12, -70, 596, 116, GF.L["Numbers"])
    for i = 1, 8 do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local label = W.CreateFontString(numbers, "", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 12 + col * 292, -28 - row * 21)
        label:SetWidth(150)
        label:SetWordWrap(false)
        label:SetJustifyH("LEFT")
        label:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
        local value = W.CreateFontString(numbers, "", "GameFontHighlight")
        value:SetPoint("TOPLEFT", 12 + col * 292 + 150, -28 - row * 21)
        value:SetWidth(120)
        value:SetWordWrap(false)
        value:SetJustifyH("RIGHT")
        d.numbers[i] = {label = label, value = value}
    end

    local chartCard = Theme.Card(pane, 12, -196, 596, 190, GF.L["Price per day, 30 days"])
    d.chart = CreateFrame("Frame", nil, chartCard)
    d.chart:SetPoint("TOPLEFT", 10, -30)
    d.chart:SetSize(576, 124)
    d.range = W.CreateFontString(chartCard, "", "GameFontHighlightSmall")
    d.range:SetPoint("BOTTOMLEFT", 10, 8)
    d.range:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    d.chartEmpty = W.CreateFontString(chartCard, Theme.Paint("muted", GF.L["No price history for this item yet."]), "GameFontHighlightSmall")
    d.chartEmpty:SetPoint("TOPLEFT", 10, -36)

    d.search = W.CreateButton(pane, GF.L["Search in AH"], 140, 26)
    d.search:SetPoint("TOPLEFT", 12, -398)
    d.search:SetScript("OnClick", function() if View.selected then GF.App:SearchInAH(itemName(View.selected)) end end)
    d.watch = W.CreateButton(pane, GF.L["Watch"], 110, 26)
    d.watch:SetPoint("LEFT", d.search, "RIGHT", 8, 0)
    d.watch:SetScript("OnClick", function()
        if View.selected then GF.App:SetWatched(View.selected, not GF.App:IsWatched(View.selected)) end
        View.Refresh()
    end)

    local alertCard = Theme.Card(pane, 12, -436, 596, 100, GF.L["Price alert"])
    d.alertText = W.CreateFontString(alertCard, "", "GameFontHighlightSmall")
    d.alertText:SetPoint("TOPLEFT", 10, -28)
    d.alertText:SetWidth(570)
    d.alertText:SetWordWrap(false)
    d.alertText:SetJustifyH("LEFT")
    d.alertBox = W.CreateEditBox(alertCard, 120, 22, 20)
    d.alertBox:SetPoint("TOPLEFT", 16, -54)
    local function setAlert(kind)
        local copper, reason = GF.Util.ParseMoney(d.alertBox:GetText())
        if not copper or not View.selected then if reason then GF.Util.Print(reason) end; return end
        local current = GF.App:PriceAlerts()[View.selected] or {}
        GF.App:SetPriceAlert(View.selected, kind == "below" and copper or current.below, kind == "above" and copper or current.above)
        View.Refresh()
    end
    d.below = W.CreateButton(alertCard, GF.L["Alert below"], 130, 24)
    d.below:SetPoint("LEFT", d.alertBox, "RIGHT", 14, 0)
    d.below:SetScript("OnClick", function() setAlert("below") end)
    d.above = W.CreateButton(alertCard, GF.L["Alert above"], 130, 24)
    d.above:SetPoint("LEFT", d.below, "RIGHT", 6, 0)
    d.above:SetScript("OnClick", function() setAlert("above") end)
    d.clear = W.CreateButton(alertCard, GF.L["Clear alert"], 120, 24)
    d.clear:SetPoint("LEFT", d.above, "RIGHT", 6, 0)
    d.clear:SetScript("OnClick", function()
        if View.selected then GF.App:SetPriceAlert(View.selected, nil, nil) end
        View.Refresh()
    end)

    View.Refresh()
    return f
end
