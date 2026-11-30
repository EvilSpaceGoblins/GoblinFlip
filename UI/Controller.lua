local _, GF = ...
local UI, W = GF.UI, GF.UI.Widgets
function UI.Action(fn, ...)
    local ok, reason = fn(...)
    if ok == false then GF.Util.Print(GF.App:ReasonText(reason) or tostring(reason)) end
    return ok, reason
end
function UI.SetSetting(key, value)
    local ok, reason = GF.App:SetSetting(key, value)
    if not ok then GF.Util.Print(reason) end
    return ok, reason
end
function UI.SelectPage(name)
    if not UI.pages then return end
    UI.page = name
    for id, page in pairs(UI.pages) do page:SetShown(id == name) end
    if name == "crafting" and UI.CraftingView then UI.CraftingView.Refresh() end
    if name == "overview" and UI.Overview then UI.Overview.Refresh() end
    if name == "farm" and UI.FarmView then UI.FarmView.Refresh() end
    if name == "characters" and UI.CharactersView then UI.CharactersView.Refresh() end
    UI.Notify("navigation")
end
--- One window at a time: the auction house tab while the AH is open (unless the player chose
--- the separate window), the standalone window otherwise. Both share one UI, so showing both
--- would just move it back and forth.
function UI.UseAHTab()
    return GF.App:IsAuctionHouseOpen() and GF.Settings.Get("standaloneMode") ~= true
        and UI.MainTab ~= nil and UI.MainTab.Create() ~= nil
end
function UI.Open(name)
    GF.App:Initialize()
    if UI.UseAHTab() then
        UI.Standalone.Hide()
        UI.MainTab.Show()
    else
        UI.Standalone.Show()
    end
    UI.SelectPage(name or "overview")
end
--- Minimap click: close the separate window if it is up, otherwise open the right window.
function UI.Toggle()
    if UI.Standalone.IsVisible() then UI.Standalone.Hide(); return end
    UI.Open(UI.page)
end
function UI.Build(parent)
    local root = CreateFrame("Frame", nil, parent)
    UI.root, UI.pages = root, {}
    root:SetAllPoints()
    local tabs = {{"overview", "Overview"}, {"trade", "Opportunities"}, {"crafting", "Crafting"}, {"farm", "Farm"}, {"characters", "Characters"}, {"ledger", "Ledger"}, {"history", "History"}, {"options", "Settings"}, {"health", "Health / setup"}}
    for i, tab in ipairs(tabs) do
        local id = tab[1]
        local b = W.CreateButton(root, GF.L[tab[2]], 84, 24)
        b:SetPoint("TOPLEFT", (i - 1) * 87, 0)
        b:SetScript("OnClick", function() UI.SelectPage(id) end)
        local page = CreateFrame("Frame", nil, root)
        page:SetPoint("TOPLEFT", 0, -62)
        page:SetPoint("BOTTOMRIGHT")
        page:Hide()
        UI.pages[id] = page
    end
    UI.status = W.CreateFontString(root, "", "GameFontHighlightSmall")
    UI.status:SetPoint("TOPLEFT", 5, -30)
    UI.status:SetPoint("TOPRIGHT", -335, -30)
    UI.status:SetJustifyH("LEFT")
    -- Scan controls live on the status row, right-aligned, so they stay inside the window.
    UI.cancelScan = W.CreateButton(root, GF.L["Cancel scan"], 95, 24)
    UI.cancelScan:SetPoint("TOPRIGHT", -5, -26)
    UI.cancelScan:SetScript("OnClick", function() GF.App:CancelScan() end)
    UI.latestData = W.CreateButton(root, GF.L["Latest data"], 110, 24)
    UI.latestData:SetPoint("RIGHT", UI.cancelScan, "LEFT", -5, 0)
    UI.latestData:SetScript("OnClick", function() GF.App:ClearSnapshotView(); UI.SelectPage("trade") end)
    UI.scanButton = W.CreateButton(root, GF.L["Scan"], 110, 24)
    UI.scanButton:SetPoint("RIGHT", UI.latestData, "LEFT", -5, 0)
    UI.scanButton:SetScript("OnClick", function() UI.Action(GF.App.RequestScan, GF.App) end)
    local trade = UI.pages.trade
    local scroll, filters = W.CreateScrollFrame(trade, 300)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMLEFT")
    filters:SetHeight(800)
    local f = UI.Filters.Create(filters)
    f:SetPoint("TOPLEFT")
    f:SetHeight(800)
    local results = UI.ResultsTable.Create(trade)
    results:SetPoint("TOPLEFT", 325, 0)
    results:SetPoint("BOTTOMRIGHT", -20, 170)
    local buy = UI.BuyPane.Create(trade)
    buy:SetPoint("TOPLEFT", results, "BOTTOMLEFT", 0, -5)
    buy:SetPoint("BOTTOMRIGHT")
    UI.ResultsTable.SetOnSelect(function(row)
        GF.App:Select(row)
        UI.Action(GF.App.RequestPurchase, GF.App, row)
        UI.BuyPane.Refresh()
    end)
    for _, pair in ipairs({{"ledger", UI.LedgerView}, {"history", UI.History}}) do
        local frame = pair[2].Create(UI.pages[pair[1]])
        frame:SetAllPoints()
    end
    -- Every page content frame needs anchors, or WoW gives it no size and draws nothing.
    for _, pair in ipairs({{"crafting", UI.CraftingView}, {"overview", UI.Overview}, {"farm", UI.FarmView},
        {"characters", UI.CharactersView}}) do
        pair[2].Create(UI.pages[pair[1]]):SetAllPoints()
    end
    local optionsScroll, optionsContent = W.CreateScrollFrame(UI.pages.options)
    optionsScroll:SetPoint("TOPLEFT")
    optionsScroll:SetPoint("BOTTOMRIGHT", -25, 0)
    optionsContent:SetWidth(720)
    optionsContent:SetHeight(900)
    UI.Options.Create(optionsContent):SetAllPoints()
    UI.healthText = W.CreateFontString(UI.pages.health, "", "GameFontHighlight")
    UI.healthText:SetPoint("TOPLEFT", 15, -15)
    UI.healthText:SetPoint("TOPRIGHT", -15, -15)
    UI.healthText:SetJustifyH("LEFT")
    local recheck = W.CreateButton(UI.pages.health, GF.L["Recheck"], 140, 28)
    recheck:SetPoint("BOTTOMLEFT", 15, 15)
    recheck:SetScript("OnClick", function() GF.App:CheckDependencies() end)
    local setup = W.CreateButton(UI.pages.health, GF.L["Run setup"], 140, 28)
    setup:SetPoint("LEFT", recheck, "RIGHT", 12, 0)
    setup:SetScript("OnClick", function() UI.Onboarding.Show() end)
    root:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + elapsed
        if self.elapsed >= 0.25 then self.elapsed = 0; UI.BuyPane.Refresh() end
    end)
    UI.SelectPage("overview")
end
function UI.Mount(parent)
    if not UI.root then UI.Build(parent) end
    UI.root:SetParent(parent)
    UI.root:ClearAllPoints()
    local scale = math.min(1, parent:GetWidth() / 1060)
    UI.root:SetScale(scale)
    UI.root:SetSize(parent:GetWidth() / scale, parent:GetHeight() / scale)
    UI.root:SetPoint("TOPLEFT")
    UI.root:Show()
    UI.Notify("mount")
end
--- Scan needs the auction house; cancel needs a running scan. Also updates the button on the
--- auction house frame itself (see MainTab).
function UI.RefreshScanControls()
    local app = GF.App
    local open = app:IsAuctionHouseOpen()
    local running = app.scanning or app.scanState == GF.SCAN_STATE.REQUESTED
    if UI.scanButton then
        UI.scanButton:SetEnabled(open and not running)
        UI.cancelScan:SetEnabled(running == true)
    end
    if UI.MainTab and UI.MainTab.RefreshButton then UI.MainTab.RefreshButton(open, running) end
end
function UI.Notify(event)
    -- the AH-frame button must follow AH and scan state even while our window is hidden
    if event == "ah_state" or event == "scan_state" then pcall(UI.RefreshScanControls) end
    if UI.refreshing or not UI.root or not UI.root:IsVisible() then return end
    UI.refreshing = true
    local ok, err = pcall(function()
        local view = GF.App:GetView()
        UI.RefreshScanControls()
        UI.status:SetText(string.format("%s | %s | %d results | ROI %s | Budget %s / %s",
            view.identity and view.identity.houseLabel or "?", (view.viewSnapshot and "READ-ONLY HISTORY | " or "") .. view.scanState .. (view.scanMessage and (": " .. view.scanMessage) or ""),
            #view.rows, GF.Util.FormatPercent(view.metrics.roi), W.FormatMoney(view.sessionSpent),
            view.budget == 0 and "unlimited" or W.FormatMoney(view.budget)))
        if UI.page == "trade" then UI.ResultsTable.Refresh(); UI.BuyPane.Refresh() end
        if UI.page == "ledger" then UI.LedgerView.Refresh() end
        if UI.page == "overview" and UI.Overview then UI.Overview.Refresh() end
        if UI.page == "characters" and UI.CharactersView then UI.CharactersView.Refresh() end
        if UI.page == "farm" and UI.FarmView then UI.FarmView.Refresh() end
        if UI.page == "crafting" and UI.CraftingView then UI.CraftingView.Refresh() end
        if UI.page == "history" then UI.History.RefreshSnapshots() end
        if UI.page == "health" then
            local lines = {"GoblinFlip " .. GF.version .. " — feature health", ""}
            for _, item in ipairs(GF.App.health or GF.Compat.GetHealth()) do
                lines[#lines + 1] = item.name .. ": " .. item.state .. "\n" .. item.action .. "\n"
            end
            lines[#lines + 1] = GF.L["Price data"]
            for _, line in ipairs(GF.App:GetPriceHealthLines()) do lines[#lines + 1] = line end
            UI.healthText:SetText(table.concat(lines, "\n"))
        end
        if event == "reset" then UI.Filters.Refresh(); UI.Options.Refresh() end
    end)
    UI.refreshing = false
    if not ok then GF.Util.Print("UI: " .. tostring(err)) end
end
function UI.Initialize() GF.App:CheckDependencies() end
