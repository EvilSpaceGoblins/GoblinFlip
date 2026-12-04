-- The auction house tab: a slim control panel for scanning, not the whole app. It shows the scan
-- buttons and status, a few numbers and the latest results; everything else lives in GoblinFlip's
-- own window (UI.Open). All numbers come from App:GetView().

local _, GF = ...

GF.UI = GF.UI or {}
local Panel, W = {rows = {}, maxRows = 10}, GF.UI.Widgets
GF.UI.AHPanel = Panel
local Theme = GF.UI.Theme

local function money(copper) return W.FormatMoney(copper or 0) end

--- Short text for the scan state line.
function Panel.StateText(view, open)
    if not open then return Theme.Paint("muted", GF.L["Auction house closed. Open it to scan."]) end
    local s = view.scanState
    local S = GF.SCAN_STATE
    if s == S.REQUESTED or s == S.RECEIVING or s == S.NORMALIZING or s == S.RESOLVING_ITEMS then
        local text = GF.L["Scanning"]
        if view.scanMessage == "manual_scan_required" then text = GF.L["Click Get All in Auctionator"] end
        return Theme.Paint("accent", text .. (view.scanProgress and view.scanProgress > 0 and string.format(" %d%%", view.scanProgress * 100) or ""))
    elseif s == S.ERROR then
        return Theme.Paint("bad", GF.L["Scan failed"] .. (view.scanMessage and (": " .. tostring(view.scanMessage)) or ""))
    elseif s == S.COOLDOWN then
        return Theme.Paint("warn", GF.L["Scan cooling down"])
    end
    return Theme.Paint("good", GF.L["Ready to scan"])
end

--- Age text such as "5 min ago", or the "no scan" text.
function Panel.AgeText(lastScanAt, now)
    if not lastScanAt or lastScanAt <= 0 then return GF.L["No scan yet"] end
    local minutes = math.floor(math.max(0, now - lastScanAt) / 60)
    if minutes < 60 then return string.format(GF.L["%d min ago"], minutes) end
    return string.format(GF.L["%d h ago"], math.floor(minutes / 60))
end

function Panel.Refresh()
    if not Panel.frame then return end
    local app = GF.App
    local view = app:GetView()
    local open = app:IsAuctionHouseOpen()
    local running = app.scanning or app.scanState == GF.SCAN_STATE.REQUESTED
    Panel.state:SetText(Panel.StateText(view, open))
    Panel.scan:SetEnabled(open and not running)
    Panel.cancel:SetEnabled(running == true)
    Panel.money:SetText(money(view.money))

    local m = view.metrics
    Panel.tiles.count.value:SetText(tostring(m.count))
    Panel.tiles.best.value:SetText(m.bestProfit > 0 and money(m.bestProfit) or "-")
    Panel.tiles.roi.value:SetText(m.count > 0 and string.format("%.0f%%", m.roi) or "-")
    Panel.tiles.age.value:SetText(Panel.AgeText(app.lastScanAt, app:Now()))
    local budget = view.budget or 0
    Panel.tiles.budget.value:SetText(budget > 0 and money(math.max(0, budget - (view.sessionSpent or 0))) or GF.L["unlimited"])

    local rows = {}
    for _, r in ipairs(view.rows or {}) do rows[#rows + 1] = r end
    table.sort(rows, function(a, b) return (a.profit or 0) > (b.profit or 0) end)
    Panel.empty:SetShown(#rows == 0)
    Panel.empty:SetText(#rows == 0 and ((app.lastScanAt or 0) > 0 and GF.L["The last scan found nothing that meets your filters."]
        or GF.L["No scan yet. Press Scan."]) or "")
    -- the AH tab is only about 443 px high: show as many rows as fit above the bottom buttons
    local parent = Panel.frame:GetParent()
    local height = parent and parent:GetHeight()
    if not height or height < 300 then height = 443 end
    local fit = math.max(1, math.min(Panel.maxRows, math.floor((height - 194 - 52 - 34) / 26)))
    Panel.list:SetHeight(34 + fit * 26)
    local iconFn = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    for i, row in ipairs(Panel.rows) do
        local r = i <= fit and rows[i] or nil
        if r then
            row.data = r
            row.name:SetText(r.itemName or ("#" .. tostring(r.itemId)))
            row.qty:SetText("x" .. tostring(r.quantity or 1))
            row.buyout:SetText(money(r.buyoutTotal))
            row.profit:SetText(Theme.Paint("good", "+" .. money(r.profit)))
            row.roi:SetText(W.FormatROI(r.roi))
            row.kind:SetText(r.strategy == GF.STRATEGY_VENDOR and GF.L["Vendor"] or GF.L["Disenchant"])
            local okIcon, icon = false, nil
            if r.itemId and type(iconFn) == "function" then okIcon, icon = pcall(iconFn, r.itemId) end
            if okIcon and icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
            row:Show()
        else
            row.data = nil
            row:Hide()
        end
    end
end

function Panel.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    Panel.frame = f
    f:SetAllPoints()
    Theme.Fill(f, Theme.c.bg)

    local banner = Theme.Banner(f, 1000, 64)
    banner:ClearAllPoints()
    banner:SetPoint("TOPLEFT")
    banner:SetPoint("TOPRIGHT")
    banner:SetHeight(64)
    pcall(banner.SetClipsChildren, banner, true)
    local logo = banner:CreateTexture(nil, "ARTWORK")
    logo:SetSize(40, 40)
    logo:SetPoint("TOPLEFT", 14, -12)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    logo:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local title = W.CreateFontString(banner, "GoblinFlip", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 64, -10)
    local sub = W.CreateFontString(banner, GF.L["Scan the auction house, find flips"], "GameFontNormalSmall")
    sub:SetPoint("TOPLEFT", 64, -38)
    sub:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    Panel.money = W.CreateFontString(banner, "", "GameFontNormalLarge")
    Panel.money:SetPoint("TOPRIGHT", -16, -22)

    -- scan controls and state
    Panel.scan = W.CreateButton(f, GF.L["Scan"], 170, 32)
    Panel.scan:SetPoint("TOPLEFT", 14, -80)
    Panel.scan:SetScript("OnClick", function() GF.UI.Action(GF.App.RequestScan, GF.App) end)
    Panel.latest = W.CreateButton(f, GF.L["Latest data"], 140, 32)
    Panel.latest:SetPoint("LEFT", Panel.scan, "RIGHT", 8, 0)
    Panel.latest:SetScript("OnClick", function() GF.App:ClearSnapshotView(); Panel.Refresh() end)
    Panel.cancel = W.CreateButton(f, GF.L["Cancel scan"], 120, 32)
    Panel.cancel:SetPoint("LEFT", Panel.latest, "RIGHT", 8, 0)
    Panel.cancel:SetScript("OnClick", function() GF.App:CancelScan() end)
    Panel.state = W.CreateFontString(f, "", "GameFontHighlight")
    Panel.state:SetPoint("LEFT", Panel.cancel, "RIGHT", 16, 0)

    -- numbers
    Panel.tiles = {}
    local defs = {{"count", GF.L["Opportunities"]}, {"best", GF.L["Best profit"]}, {"roi", GF.L["Average ROI"]},
        {"age", GF.L["Latest scan"]}, {"budget", GF.L["Budget left"]}}
    for i, d in ipairs(defs) do
        local tile = Theme.Tile(f, 14 + (i - 1) * 156, -124, 148, 58, d[2])
        tile.value:SetFontObject("GameFontNormalLarge")
        tile.value:ClearAllPoints()
        tile.value:SetPoint("TOPLEFT", 10, -26)
        Panel.tiles[d[1]] = tile
    end

    -- latest results
    local list = Theme.Card(f, 14, -194, 760, 34 + Panel.maxRows * 26, GF.L["Latest results"])
    Panel.list = list
    Panel.empty = W.CreateFontString(list, "", "GameFontNormal")
    Panel.empty:SetPoint("TOPLEFT", 14, -40)
    for i = 1, Panel.maxRows do
        local row = CreateFrame("Button", nil, list)
        row:SetSize(740, 24)
        row:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 26)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        row.hl:SetColorTexture(Theme.c.hover[1], Theme.c.hover[2], Theme.c.hover[3], Theme.c.hover[4])
        row.hl:Hide()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local function cell(x, w, justify)
            local fs = W.CreateFontString(row, "", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", x, 0)
            fs:SetWidth(w)
            fs:SetJustifyH(justify or "LEFT")
            return fs
        end
        row.name = cell(30, 270)
        row.qty = cell(304, 50, "RIGHT")
        row.buyout = cell(360, 110, "RIGHT")
        row.profit = cell(476, 110, "RIGHT")
        row.roi = cell(592, 60, "RIGHT")
        row.kind = cell(662, 70, "CENTER")
        row:SetScript("OnEnter", function(self) self.hl:Show() end)
        row:SetScript("OnLeave", function(self) self.hl:Hide() end)
        row:SetScript("OnClick", function(self)
            if self.data then GF.App:Select(self.data) end
            GF.UI.Open("trade")
        end)
        row:Hide()
        Panel.rows[i] = row
    end

    -- the rest lives in the window
    local open = W.CreateButton(f, GF.L["Open GoblinFlip window"], 220, 30)
    open:SetPoint("BOTTOMLEFT", 14, 14)
    open:SetScript("OnClick", function() GF.UI.Open("dashboard") end)
    local craft = W.CreateButton(f, GF.L["Crafting"], 120, 30)
    craft:SetPoint("LEFT", open, "RIGHT", 8, 0)
    craft:SetScript("OnClick", function() GF.UI.Open("crafting") end)
    local settings = W.CreateButton(f, GF.L["Settings"], 120, 30)
    settings:SetPoint("LEFT", craft, "RIGHT", 8, 0)
    settings:SetScript("OnClick", function() GF.UI.Open("options") end)

    f:SetScript("OnShow", Panel.Refresh)
    Panel.Refresh()
    return f
end
