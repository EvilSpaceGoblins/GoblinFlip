-- History page: saved scans on the left, a preview of the selected scan on the right. Opening one
-- shows it in Opportunities as read-only; it can never become a live purchase offer.

local _, GF = ...
local History, W = {rows = {}, maxPreview = 10}, GF.UI.Widgets
GF.UI.History = History
local Theme = GF.UI.Theme

local LIST_W, ROW_H = 430, 42

local function itemIcon(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(api) ~= "function" or not itemId then return nil end
    local ok, icon = pcall(api, itemId)
    return ok and icon or nil
end

local function entries()
    local data = {}
    for _, market in ipairs(GF.App.index:AllMarkets()) do
        for _, snapshot in ipairs(GF.App:GetHistory(market.key)) do
            data[#data + 1] = {market = market.key, snapshot = snapshot}
        end
    end
    return GF.Util.SortStable(data, function(a, b) return (a.snapshot.observedAt or 0) > (b.snapshot.observedAt or 0) end)
end

function History.Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    History.frame = f

    local list = Theme.Panel(CreateFrame("Frame", nil, f))
    list:SetPoint("TOPLEFT")
    list:SetSize(LIST_W, 590)
    History.empty = W.CreateFontString(list, GF.L["No saved scans yet. Every scan is kept here."], "GameFontNormal")
    History.empty:SetPoint("TOPLEFT", 14, -16)
    History.empty:SetWidth(LIST_W - 28)
    History.empty:SetJustifyH("LEFT")
    History.scroll, History.content = W.CreateScrollFrame(list)
    History.scroll:SetPoint("TOPLEFT", 4, -4)
    History.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    History.content:SetWidth(LIST_W - 34)
    History.scroll:SetScript("OnVerticalScroll", function(self, offset) self:SetVerticalScroll(offset); History.RefreshSnapshots() end)

    local pane = Theme.Panel(CreateFrame("Frame", nil, f))
    pane:SetPoint("TOPLEFT", LIST_W + 10, 0)
    pane:SetPoint("BOTTOMRIGHT")
    History.title = W.CreateFontString(pane, "", "GameFontNormalHuge")
    History.title:SetPoint("TOPLEFT", 16, -14)
    History.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    History.sub = W.CreateFontString(pane, "", "GameFontHighlightSmall")
    History.sub:SetPoint("TOPLEFT", 16, -44)
    History.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    History.note = W.CreateFontString(pane, GF.L["Historical scans are read-only. Select a snapshot to inspect it."], "GameFontHighlightSmall")
    History.note:SetPoint("TOPLEFT", 16, -64)
    History.note:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    local preview = Theme.Card(pane, 12, -90, 590, 410, GF.L["Best in this scan"])
    History.preview = {}
    for i = 1, History.maxPreview do
        local line = CreateFrame("Frame", nil, preview)
        line:SetSize(570, 34)
        line:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 37)
        line.icon = line:CreateTexture(nil, "ARTWORK")
        line.icon:SetSize(28, 28)
        line.icon:SetPoint("LEFT", 4, 0)
        line.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        line.name = W.CreateFontString(line, "", "GameFontHighlight")
        line.name:SetPoint("LEFT", 42, 0)
        line.name:SetWidth(300)
        line.name:SetJustifyH("LEFT")
        line.profit = W.CreateFontString(line, "", "GameFontNormal")
        line.profit:SetPoint("RIGHT", -8, 0)
        line.profit:SetJustifyH("RIGHT")
        line:Hide()
        History.preview[i] = line
    end
    History.open = W.CreateButton(pane, GF.L["Open as read-only"], 190, 28)
    History.open:SetPoint("BOTTOMLEFT", 12, 14)
    History.open:SetScript("OnClick", function()
        local e = History.selected
        if e then GF.App:ViewSnapshot(e.market, e.snapshot.id); GF.UI.SelectPage("trade") end
    end)
    local back = W.CreateButton(pane, GF.L["Return to current scan"], 210, 28)
    back:SetPoint("LEFT", History.open, "RIGHT", 8, 0)
    back:SetScript("OnClick", function() GF.App:ClearSnapshotView(); GF.UI.SelectPage("trade") end)
    return f
end

function History.RefreshSnapshots()
    if not History.frame then return end
    local data = entries()
    History.empty:SetShown(#data == 0)
    -- keep a valid selection: the newest scan
    local found = false
    for _, e in ipairs(data) do if History.selected and e.snapshot.id == History.selected.snapshot.id then found = true end end
    if not found then History.selected = data[1] end

    local offset = math.floor((History.scroll:GetVerticalScroll() or 0) / ROW_H)
    local count = math.max(1, math.ceil(History.scroll:GetHeight() / ROW_H) + 1)
    for i = 1, count do
        local row = History.rows[i]
        if not row then
            row = W.CreateButton(History.content, "", LIST_W - 34, ROW_H - 2)
            row.selectedTex = row:CreateTexture(nil, "BACKGROUND")
            row.selectedTex:SetAllPoints()
            row.selectedTex:SetColorTexture(Theme.c.accentDim[1], Theme.c.accentDim[2], Theme.c.accentDim[3], 0.3)
            row.title = W.CreateFontString(row, "", "GameFontHighlight")
            row.title:SetPoint("TOPLEFT", 12, -6)
            row.title:SetWidth(380)
            row.title:SetJustifyH("LEFT")
            row.sub = W.CreateFontString(row, "", "GameFontHighlightSmall")
            row.sub:SetPoint("TOPLEFT", 12, -22)
            row.sub:SetWidth(380)
            row.sub:SetJustifyH("LEFT")
            row.sub:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
            row:SetScript("OnClick", function(self) History.selected = self.entry; History.RefreshSnapshots() end)
            History.rows[i] = row
        end
        row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -(offset + i - 1) * ROW_H)
        local entry = data[offset + i]
        row:SetShown(entry ~= nil)
        if entry then
            row.entry = entry
            local s = entry.snapshot
            row.title:SetText(date("%Y-%m-%d %H:%M", math.floor(s.observedAt or 0)) .. (s.partial and ("  " .. Theme.Paint("warn", GF.L["partial"])) or ""))
            row.sub:SetText(string.format("%s   %s %d   %s %d", entry.market, GF.L["Vendor"], #(s.opportunities or {}), "DE", #(s.disenchant or {})))
            row.selectedTex:SetShown(History.selected ~= nil and History.selected.snapshot.id == s.id)
        end
    end
    for i = count + 1, #History.rows do History.rows[i]:Hide() end
    History.content:SetHeight(math.max(#data * ROW_H, History.scroll:GetHeight()))

    local sel = History.selected
    History.open:SetEnabled(sel ~= nil)
    if sel then
        local s = sel.snapshot
        History.title:SetText(date("%Y-%m-%d %H:%M", math.floor(s.observedAt or 0)))
        History.sub:SetText(string.format("%s   %s %d   DE %d", sel.market, GF.L["Vendor"], #(s.opportunities or {}), #(s.disenchant or {})))
        local list = {}
        for _, o in ipairs(s.opportunities or {}) do list[#list + 1] = o end
        table.sort(list, function(a, b) return (a.profit or 0) > (b.profit or 0) end)
        for i, line in ipairs(History.preview) do
            local o = list[i]
            if o then
                line.name:SetText(string.format("%s  x%s", o.itemName or ("#" .. tostring(o.itemId)), tostring(o.quantity or 1)))
                line.profit:SetText(Theme.Paint((o.profit or 0) >= 0 and "good" or "bad", W.FormatMoney(o.profit or 0)))
                local icon = itemIcon(o.itemId)
                if icon then line.icon:SetTexture(icon) end
                line.icon:SetShown(icon ~= nil)
                line:Show()
            else
                line:Hide()
            end
        end
    else
        History.title:SetText(GF.L["Select a scan"])
        History.sub:SetText("")
        for _, line in ipairs(History.preview) do line:Hide() end
    end
end
function History.RefreshMarkets() History.RefreshSnapshots() end
function History.GetFrame() return History.frame end
