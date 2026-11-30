-- Opportunities list: two-line rows (icon, name, details, profit and ROI), sort chips on top.
-- Same public API as before (Create, Refresh, SortBy, SelectRow, GetSelected, SetOnSelect ...).

local _, GF = ...

GF.UI = GF.UI or {}
GF.UI.ResultsTable = {}

local ResultsTable = GF.UI.ResultsTable
local Widgets = GF.UI.Widgets
local Theme = GF.UI.Theme

local ROW_H = 44
ResultsTable.ROW_H = ROW_H

ResultsTable.frame = nil
ResultsTable.scrollFrame = nil
ResultsTable.content = nil
ResultsTable.rows = {}
ResultsTable.data = {}
ResultsTable.sortColumn = "profit"
ResultsTable.sortDescending = true
ResultsTable.selectedRow = nil
ResultsTable.onSelect = nil
ResultsTable.onBuy = nil

local SORTS = {{"profit", "Profit"}, {"roi", "ROI"}, {"buyoutTotal", "Cost"}}

local function strategyText(strategy)
    if strategy == GF.STRATEGY_VENDOR then return GF.L["Vendor"] end
    if strategy == GF.STRATEGY_DISENCHANT then return GF.L["Disenchant"] end
    return tostring(strategy or "")
end

local function GetOrCreateRow(index)
    if ResultsTable.rows[index] then return ResultsTable.rows[index] end
    local row = CreateFrame("Button", nil, ResultsTable.content)
    row:SetHeight(ROW_H - 2)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(Theme.c.panelRaised[1], Theme.c.panelRaised[2], Theme.c.panelRaised[3], index % 2 == 0 and 0.35 or 0.15)
    row.highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(Theme.c.hover[1], Theme.c.hover[2], Theme.c.hover[3], Theme.c.hover[4])
    row.selectedTex = row:CreateTexture(nil, "BACKGROUND")
    row.selectedTex:SetAllPoints()
    row.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], 0.3)
    row.selectedTex:Hide()
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetSize(3, ROW_H - 10)
    row.accent:SetPoint("LEFT", 2, 0)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(32, 32)
    row.icon:SetPoint("LEFT", 12, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local name = Widgets.CreateFontString(row, "", "GameFontHighlight")
    name:SetPoint("TOPLEFT", 54, -6)
    name:SetWidth(230)
    name:SetJustifyH("LEFT")
    local sub = Widgets.CreateFontString(row, "", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", 54, -23)
    sub:SetWidth(230)
    sub:SetJustifyH("LEFT")
    sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    local profit = Widgets.CreateFontString(row, "", "GameFontNormal")
    profit:SetPoint("TOPRIGHT", -10, -6)
    profit:SetJustifyH("RIGHT")
    local roi = Widgets.CreateFontString(row, "", "GameFontHighlightSmall")
    roi:SetPoint("TOPRIGHT", -10, -23)
    roi:SetJustifyH("RIGHT")
    roi:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    row.cells = {name, sub, profit, roi}

    row:SetScript("OnClick", function(self, button)
        if button == "LeftButton" then
            ResultsTable.SelectRow(self.dataIndex)
        elseif button == "RightButton" and GF.App.ShowFlipContextMenu then
            GF.App:Select(ResultsTable.data[self.dataIndex])
            GF.App:ShowFlipContextMenu()
        end
    end)
    ResultsTable.rows[index] = row
    return row
end

function ResultsTable.Create(parent)
    if ResultsTable.frame then return ResultsTable.frame end
    local frame = CreateFrame("Frame", "GoblinFlipResultsTable", parent)
    frame:SetSize(430, 520)
    ResultsTable.frame = frame
    ResultsTable.chips = {}

    for i, s in ipairs(SORTS) do
        local chip = Theme.Chip(frame, GF.L[s[2]], 80, 24)
        chip.key = s[1]
        chip:SetPoint("TOPLEFT", 8 + (i - 1) * 84, -6)
        chip:SetScript("OnClick", function() ResultsTable.SortBy(s[1]) end)
        ResultsTable.chips[i] = chip
    end
    ResultsTable.count = Widgets.CreateFontString(frame, "", "GameFontHighlightSmall")
    ResultsTable.count:SetPoint("TOPRIGHT", -12, -12)
    ResultsTable.count:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])

    local scroll, content = Widgets.CreateScrollFrame(frame, 400, 470)
    scroll:SetPoint("TOPLEFT", 4, -36)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    content:SetWidth(396)
    ResultsTable.scrollFrame = scroll
    ResultsTable.content = content
    scroll:SetScript("OnVerticalScroll", function(self, offset)
        self:SetVerticalScroll(offset)
        ResultsTable.Refresh()
    end)

    ResultsTable.empty = Widgets.CreateFontString(frame, "", "GameFontNormal")
    ResultsTable.empty:SetPoint("TOP", 0, -80)
    ResultsTable.empty:SetWidth(380)
    ResultsTable.Refresh()
    return frame
end

function ResultsTable.SortBy(key)
    if ResultsTable.sortColumn == key then
        ResultsTable.sortDescending = not ResultsTable.sortDescending
    else
        ResultsTable.sortColumn = key
        ResultsTable.sortDescending = true
    end
    ResultsTable.Refresh()
end

function ResultsTable.Refresh()
    if not ResultsTable.scrollFrame then return end
    local view = GF.App and GF.App.GetView and GF.App:GetView() or {}
    local rows = {}
    for i, row in ipairs(view.rows or {}) do rows[i] = row end

    if ResultsTable.empty then
        local text = ""
        if #rows == 0 then
            if not GF.App:IsAuctionHouseOpen() then
                text = GF.L["No opportunities yet. Open the auction house and press Scan."]
            elseif (view.lastScanAt or 0) > 0 then
                text = GF.L["The last scan found nothing that meets your filters."]
            else
                text = GF.L["No scan yet. Press Scan."]
            end
        end
        ResultsTable.empty:SetText(text)
    end
    ResultsTable.count:SetText(#rows > 0 and string.format(GF.L["%d results"], #rows) or "")
    for _, chip in ipairs(ResultsTable.chips or {}) do Theme.SetActive(chip, chip.key == ResultsTable.sortColumn) end

    ResultsTable.data = GF.Util.SortStable(rows, function(a, b)
        local av, bv = a[ResultsTable.sortColumn], b[ResultsTable.sortColumn]
        if av == nil and bv == nil then return false end
        if av == nil then return ResultsTable.sortDescending end
        if bv == nil then return not ResultsTable.sortDescending end
        if ResultsTable.sortDescending then return av > bv end
        return av < bv
    end)

    local offset = math.floor((ResultsTable.scrollFrame:GetVerticalScroll() or 0) / ROW_H)
    local maxRows = math.max(1, math.floor(ResultsTable.scrollFrame:GetHeight() / ROW_H) + 2)
    local iconFn = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    local selected = GF.App:GetSelected()
    for i = 1, maxRows do
        local row = GetOrCreateRow(i)
        local dataIndex = offset + i
        local data = ResultsTable.data[dataIndex]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(dataIndex - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -(dataIndex - 1) * ROW_H)
        if data then
            row.dataIndex = dataIndex
            local okIcon, icon = false, nil
            if data.itemId and type(iconFn) == "function" then okIcon, icon = pcall(iconFn, data.itemId) end
            if okIcon and icon then row.icon:SetTexture(icon); row.icon:Show() else row.icon:Hide() end
            row.cells[1]:SetText(data.itemName or ("#" .. tostring(data.itemId)))
            row.cells[2]:SetText(string.format("x%s   %s   %s", tostring(data.quantity or 1), Widgets.FormatMoney(data.buyoutTotal or 0),
                strategyText(data.strategy)))
            row.cells[3]:SetText(Theme.Paint((data.profit or 0) >= 0 and "good" or "bad", Widgets.FormatMoney(data.profit or 0)))
            row.cells[4]:SetText(Widgets.FormatROI(data.roi))
            if data.strategy == GF.STRATEGY_DISENCHANT then row.accent:SetColorTexture(0.62, 0.45, 0.85, 1)
            else row.accent:SetColorTexture(0.96, 0.76, 0.32, 1) end
            row:Show()
            if selected == data then row.selectedTex:Show() else row.selectedTex:Hide() end
        else
            row:Hide()
        end
    end
    for i = maxRows + 1, #ResultsTable.rows do ResultsTable.rows[i]:Hide() end
    ResultsTable.content:SetHeight(math.max(#ResultsTable.data * ROW_H, ResultsTable.scrollFrame:GetHeight()))
end

function ResultsTable.SelectRow(index)
    if index and index > #ResultsTable.data then return end
    ResultsTable.selectedRow = index
    local data = index and ResultsTable.data[index] or nil
    if ResultsTable.onSelect then ResultsTable.onSelect(data) end
    ResultsTable.Refresh()
end

function ResultsTable.GetSelected()
    if ResultsTable.selectedRow and ResultsTable.data[ResultsTable.selectedRow] then
        return ResultsTable.data[ResultsTable.selectedRow]
    end
    return nil
end

function ResultsTable.SetOnSelect(callback) ResultsTable.onSelect = callback end
function ResultsTable.SetOnBuy(callback) ResultsTable.onBuy = callback end
function ResultsTable.GetFrame() return ResultsTable.frame end

return ResultsTable
