-- UI Options: settings configuration panel.

local _, GF = ...

GF.UI = GF.UI or {}
GF.UI.Options = {}

local Options = GF.UI.Options
local Widgets = GF.UI.Widgets

Options.frame = nil
Options.tabs = {}
Options.currentTab = "general"

--- Create the options panel.
---@param parent Frame
---@return Frame
function Options.Create(parent)
    if Options.frame then return Options.frame end
    local Theme = GF.UI.Theme

    local frame = CreateFrame("Frame", "GoblinFlipOptions", parent)
    frame:SetAllPoints()
    Options.frame = frame

    -- left: categories
    local nav = Theme.Panel(CreateFrame("Frame", nil, frame))
    nav:SetPoint("TOPLEFT")
    nav:SetPoint("BOTTOMLEFT")
    nav:SetWidth(200)
    Options.title = Widgets.CreateFontString(nav, GF.L["Settings"], "GameFontNormalHuge")
    Options.title:SetPoint("TOPLEFT", 16, -16)
    Options.title:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])

    Options.tabButtons = {}
    local tabData = {
        { id = "general", text = GF.L["General"], desc = GF.L["Budget, limits and how the window behaves."] },
        { id = "scanning", text = GF.L["Scanning"], desc = GF.L["Where auction data comes from, prices and the market."] },
        { id = "alerts", text = GF.L["Alerts"], desc = GF.L["Sounds and thresholds for new opportunities."] },
        { id = "advanced", text = GF.L["Advanced"], desc = GF.L["Disenchanting, history and developer options."] },
    }
    Options.descriptions = {}
    for i, tab in ipairs(tabData) do
        local btn = Theme.NavButton(nav, tab.text, 200, 34)
        btn:SetPoint("TOPLEFT", 0, -56 - (i - 1) * 36)
        btn:SetScript("OnClick", function() Options.SelectTab(tab.id) end)
        Options.tabButtons[tab.id] = btn
        Options.descriptions[tab.id] = {title = tab.text, desc = tab.desc}
    end

    -- right: heading and the scrolling tab content
    local content = Theme.Panel(CreateFrame("Frame", nil, frame))
    content:SetPoint("TOPLEFT", 210, 0)
    content:SetPoint("BOTTOMRIGHT")
    Options.heading = Widgets.CreateFontString(content, "", "GameFontNormalLarge")
    Options.heading:SetPoint("TOPLEFT", 18, -14)
    Options.heading:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    Options.headingDesc = Widgets.CreateFontString(content, "", "GameFontHighlightSmall")
    Options.headingDesc:SetPoint("TOPLEFT", 18, -38)
    Options.headingDesc:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    local scroll, child = Widgets.CreateScrollFrame(content)
    scroll:SetPoint("TOPLEFT", 12, -62)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    child:SetWidth(790)
    child:SetHeight(1150)
    Options.contentFrame = child

    Options.CreateGeneralTab()
    Options.CreateScanningTab()
    Options.CreateAlertsTab()
    Options.CreateAdvancedTab()

    Options.SelectTab("general")
    return frame
end

--- Create General tab content.
function Options.CreateGeneralTab()
    local frame = CreateFrame("Frame", nil, Options.contentFrame)
    frame:SetAllPoints()
    frame:Hide()
    Options.tabs.general = frame

    local y = -10

    -- Session Budget
    local label = Widgets.CreateFontString(frame, GF.L["Session Budget (gold)"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.budgetBox = Widgets.CreateEditBox(frame, 150, 24, 10, true)
    Options.budgetBox:SetPoint("TOPLEFT", 0, y)
    Options.budgetBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("sessionBudget", val * 10000) end
        self:SetText(tostring((GF.Settings.Get("sessionBudget") or 0) / 10000))
    end)
    y = y - 34

    -- Max Buyout per Purchase
    label = Widgets.CreateFontString(frame, GF.L["Max Buyout per Purchase"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.maxBuyoutBox = Widgets.CreateEditBox(frame, 150, 24, 10, true)
    Options.maxBuyoutBox:SetPoint("TOPLEFT", 0, y)
    Options.maxBuyoutBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("maxBuyout", val * 10000) end
        self:SetText(tostring((GF.Settings.Get("maxBuyout") or 0) / 10000))
    end)
    y = y - 34

    -- Quote Freshness
    label = Widgets.CreateFontString(frame, GF.L["Quote Freshness (seconds)"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.quoteFreshnessBox = Widgets.CreateEditBox(frame, 60, 24, 3, true)
    Options.quoteFreshnessBox:SetPoint("TOPLEFT", 0, y)
    Options.quoteFreshnessBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 1 and val <= 60 then GF.UI.SetSetting("quoteFreshness", val) end
        self:SetText(tostring(GF.Settings.Get("quoteFreshness") or 10))
    end)
    y = y - 34

    label = Widgets.CreateFontString(frame, GF.L["AH cut (%)"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.ahCutBox = Widgets.CreateEditBox(frame, 60, 24, 3, true)
    Options.ahCutBox:SetPoint("TOPLEFT", 0, y)
    Options.ahCutBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 and val <= 100 then GF.UI.SetSetting("ahCutPercent", val) end
        self:SetText(tostring(GF.Settings.Get("ahCutPercent") or 5))
    end)
    y = y - 34

    label = Widgets.CreateFontString(frame, GF.L["Price sources (first found wins)"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18
    Options.priceSourceRows = {}
    for index = 1, 3 do
        local rowY = y - (index - 1) * 26
        local row = {}
        row.label = Widgets.CreateFontString(frame, "", "GameFontHighlightSmall")
        row.label:SetPoint("TOPLEFT", 0, rowY - 4)
        row.up = Widgets.CreateButton(frame, GF.L["Up"], 60, 22)
        row.up:SetPoint("TOPLEFT", 170, rowY)
        row.down = Widgets.CreateButton(frame, GF.L["Down"], 60, 22)
        row.down:SetPoint("TOPLEFT", 240, rowY)
        Options.priceSourceRows[index] = row
    end
    y = y - 3 * 26 - 8

    -- Allow Commodity Purchase
    Options.commodityCheck = Widgets.CreateCheckButton(frame, GF.L["Commodity purchases (unavailable)"], GF.L["Unavailable: commodity purchase confirmation is not implemented."])
    Options.commodityCheck:SetPoint("TOPLEFT", 0, y)
    Options.commodityCheck:Disable()
    Options.commodityCheck:SetChecked(GF.Settings.Get("allowCommodityPurchase") == true)
    Options.commodityCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("allowCommodityPurchase", self:GetChecked())
    end)
    y = y - 30

    -- Standalone Mode
    Options.standaloneCheck = Widgets.CreateCheckButton(frame, GF.L["Open the GoblinFlip window when the auction house opens"], GF.L["Window preference only. Select the scan provider separately."])
    Options.standaloneCheck:SetPoint("TOPLEFT", 0, y)
    Options.standaloneCheck:SetChecked(GF.Settings.Get("standaloneMode") == true)
    Options.standaloneCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("standaloneMode", self:GetChecked())
        if GF.App and GF.App.CheckDependencies then GF.App:CheckDependencies() end
    end)
    y = y - 30

    Options.autoIndexCheck = Widgets.CreateCheckButton(frame, GF.L["Read professions automatically after login"],
        GF.L["Opens each profession window briefly to save its recipes. Off: recipes are saved when you open a profession yourself."])
    Options.autoIndexCheck:SetPoint("TOPLEFT", 0, y)
    Options.autoIndexCheck:SetChecked(GF.Settings.Get("autoIndexProfessions") ~= false)
    Options.autoIndexCheck:SetScript("OnClick", function(self) GF.UI.SetSetting("autoIndexProfessions", self:GetChecked() and true or false) end)
    y = y - 30

    Options.priceAutoCheck = Widgets.CreateCheckButton(frame, GF.L["Prefer installed price addons that return prices"],
        GF.L["Auctionator or TSM are used first, but only if they return prices for your items. Our own scan is always the fallback. Moving a source below turns this off."])
    Options.priceAutoCheck:SetPoint("TOPLEFT", 0, y)
    Options.priceAutoCheck:SetChecked(GF.Settings.Get("priceAuto") ~= false)
    Options.priceAutoCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("priceAuto", self:GetChecked() and true or false)
        if GF.App then GF.App.priceProbe = nil end
    end)
    y = y - 30

    Options.autoScanCheck = Widgets.CreateCheckButton(frame, GF.L["Scan automatically when the auction house opens"],
        GF.L["Native provider only. Scans when the auction house opens and every 15 minutes while it stays open. Off: nothing scans until you press Scan."])
    Options.autoScanCheck:SetPoint("TOPLEFT", 0, y)
    Options.autoScanCheck:SetChecked(GF.Settings.Get("autoScanOnOpen") == true)
    Options.autoScanCheck:SetScript("OnClick", function(self) GF.UI.SetSetting("autoScanOnOpen", self:GetChecked() and true or false) end)
    y = y - 30

    Options.marketTipCheck = Widgets.CreateCheckButton(frame, GF.L["Show market value in item tooltips"],
        GF.L["Market value, cheapest price, usual price and 7-day change from your stored scans."])
    Options.marketTipCheck:SetPoint("TOPLEFT", 0, y)
    Options.marketTipCheck:SetChecked(GF.Settings.Get("showMarketTooltip") ~= false)
    Options.marketTipCheck:SetScript("OnClick", function(self) GF.UI.SetSetting("showMarketTooltip", self:GetChecked() and true or false) end)
    y = y - 38

    label = Widgets.CreateFontString(frame, GF.L["Flips: minimum margin %"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18
    Options.flipMarginBox = Widgets.CreateEditBox(frame, 80, 24, 5, true)
    Options.flipMarginBox:SetPoint("TOPLEFT", 0, y)
    Options.flipMarginBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("flipMinMargin", val) end
        self:SetText(tostring(GF.Settings.Get("flipMinMargin") or 10))
    end)
    y = y - 38

    label = Widgets.CreateFontString(frame, GF.L["Rare finds: percent below the usual price"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18
    Options.rareBox = Widgets.CreateEditBox(frame, 80, 24, 3, true)
    Options.rareBox:SetPoint("TOPLEFT", 0, y)
    Options.rareBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 1 and val <= 95 then GF.UI.SetSetting("rareBelowPercent", val) end
        self:SetText(tostring(GF.Settings.Get("rareBelowPercent") or 30))
    end)
    y = y - 38

    -- Tooltip Integration
    Options.tooltipCheck = Widgets.CreateCheckButton(frame, GF.L["Show Flip Tooltip"], GF.L["Show GoblinFlip info on item tooltips (vendor price, DE estimate)"])
    Options.tooltipCheck:SetPoint("TOPLEFT", 0, y)
    Options.tooltipCheck:SetChecked(GF.Settings.Get("showFlipTooltip") == true)
    Options.tooltipCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("showFlipTooltip", self:GetChecked())
        if GF.UI and GF.UI.Tooltip then GF.UI.Tooltip.SetEnabled(self:GetChecked()) end
    end)
    y = y - 30

    -- Context Menu
    Options.contextMenuCheck = Widgets.CreateCheckButton(frame, GF.L["Show Flip Context Menu"], GF.L["Right-click opportunities for context menu"])
    Options.contextMenuCheck:SetPoint("TOPLEFT", 0, y)
    Options.contextMenuCheck:SetChecked(GF.Settings.Get("showFlipContextMenu") == true)
    Options.contextMenuCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("showFlipContextMenu", self:GetChecked())
    end)
    y = y - 30

    -- Debug Logging
    Options.debugCheck = Widgets.CreateCheckButton(frame, GF.L["Debug Logging"], GF.L["Enable debug output to chat"])
    Options.debugCheck:SetPoint("TOPLEFT", 0, y)
    Options.debugCheck:SetChecked(GF.Settings.Get("debug") == true)
    Options.debugCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("debug", self:GetChecked())
    end)
    y = y - 30

    -- Reset Budget Button
    Options.resetBudgetBtn = Widgets.CreateButton(frame, GF.L["Reset Session Budget"], 200, 24)
    Options.resetBudgetBtn:SetPoint("TOPLEFT", 0, y)
    Options.resetBudgetBtn:SetScript("OnClick", function()
        if GF.App and GF.App.ResetSessionBudget then GF.App:ResetSessionBudget() end
    end)
    y = y - 34

    -- Reset All Data Button
    Options.resetAllBtn = Widgets.CreateButton(frame, GF.L["Reset All Data"], 200, 24)
    Options.resetAllBtn:SetPoint("TOPLEFT", 0, y)
    Options.resetAllBtn:SetScript("OnClick", function()
        StaticPopup_Show("GOBLINFLIP_RESET_ALL")
    end)
    y = y - 34
end

--- Create Scanning tab content.
function Options.CreateScanningTab()
    local frame = CreateFrame("Frame", nil, Options.contentFrame)
    frame:SetAllPoints()
    frame:Hide()
    Options.tabs.scanning = frame

    local y = -10

    -- Scan Provider
    local label = Widgets.CreateFontString(frame, GF.L["Scan Provider"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    local providerItems = {
        { value = "auctionator", text = GF.L["Auctionator (Fast)"] },
        { value = "native", text = GF.L["Native Replicate (Standalone)"] },
    }
    Options.providerDropdown = Widgets.CreateDropdown(frame, 250, providerItems, function(value)
        GF.UI.SetSetting("scanProvider", value)
    end)
    Options.providerDropdown:SetPoint("TOPLEFT", -5, y)
    y = y - 40

    -- Experimental Native Scan
    Options.nativeScanCheck = Widgets.CreateCheckButton(frame, GF.L["Use native scan provider"], GF.L["Allow native replicate scan without Auctionator"])
    Options.nativeScanCheck:SetPoint("TOPLEFT", 0, y)
    Options.nativeScanCheck:SetChecked(GF.Settings.Get("scanProvider") == "native")
    Options.nativeScanCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("scanProvider", self:GetChecked() and "native" or "auctionator")
    end)
    y = y - 30

    -- Market House Override
    label = Widgets.CreateFontString(frame, GF.L["Market House Override"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    local marketItems = {
        { value = "auto", text = GF.L["Automatic"] },
        { value = "horde", text = GF.L["Horde"] },
        { value = "alliance", text = GF.L["Alliance"] },
        { value = "neutral", text = GF.L["Neutral (Blackwater)"] },
    }
    Options.marketDropdown = Widgets.CreateDropdown(frame, 250, marketItems, function(value)
        GF.UI.SetSetting("marketHouseOverride", value)
        if GF.App and GF.App.DetectMarket then GF.App:DetectMarket(true) end
    end)
    Options.marketDropdown:SetPoint("TOPLEFT", -5, y)
    y = y - 40

    -- Disenchant Settings
    local separator = Widgets.CreateSeparator(frame)
    separator:SetPoint("TOPLEFT", 0, y)
    separator:SetPoint("TOPRIGHT", 0, y)
    y = y - 10

    label = Widgets.CreateFontString(frame, GF.L["Disenchant Settings"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.deEnabledCheck = Widgets.CreateCheckButton(frame, GF.L["Enable Disenchant Estimates"], GF.L["Show disenchant flip opportunities"])
    Options.deEnabledCheck:SetPoint("TOPLEFT", 0, y)
    Options.deEnabledCheck:SetChecked(GF.Settings.Get("disenchantEnabled") ~= false)
    Options.deEnabledCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("disenchantEnabled", self:GetChecked())
    end)
    y = y - 30

    Options.deRequireSkillCheck = Widgets.CreateCheckButton(frame, GF.L["Require Enchanting Skill"], GF.L["Only show DE flips if you have Enchanting profession"])
    Options.deRequireSkillCheck:SetPoint("TOPLEFT", 0, y)
    Options.deRequireSkillCheck:SetChecked(GF.Settings.Get("requireDisenchantSkill") == true)
    Options.deRequireSkillCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("requireDisenchantSkill", self:GetChecked())
    end)
    y = y - 30

    Options.assumeSkillCheck = Widgets.CreateCheckButton(frame, GF.L["Assume I Can Disenchant"], GF.L["Override skill check - show all DE flips"])
    Options.assumeSkillCheck:SetPoint("TOPLEFT", 0, y)
    Options.assumeSkillCheck:SetChecked(GF.Settings.Get("assumeDisenchantSkill") == true)
    Options.assumeSkillCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("assumeDisenchantSkill", self:GetChecked())
        if GF.DisenchantBuddy and GF.DisenchantBuddy.DetectSkill then GF.DisenchantBuddy.DetectSkill(true) end
    end)
    y = y - 30

    -- History Settings
    local separator = Widgets.CreateSeparator(frame)
    separator:SetPoint("TOPLEFT", 0, y)
    separator:SetPoint("TOPRIGHT", 0, y)
    y = y - 10

    label = Widgets.CreateFontString(frame, GF.L["History Retention"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.historyDaysBox = Widgets.CreateEditBox(frame, 60, 24, 3, true)
    Options.historyDaysBox:SetPoint("TOPLEFT", 0, y)
    Options.historyDaysBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 1 and val <= 90 then GF.UI.SetSetting("historyDays", val) end
        self:SetText(tostring(GF.Settings.Get("historyDays") or 7))
    end)
    Widgets.CreateFontString(frame, GF.L["Days"], "GameFontNormalSmall"):SetPoint("LEFT", Options.historyDaysBox, "RIGHT", 5, 0)

    Options.historySnapshotsBox = Widgets.CreateEditBox(frame, 60, 24, 3, true)
    Options.historySnapshotsBox:SetPoint("LEFT", Options.historyDaysBox, "RIGHT", 80, 0)
    Options.historySnapshotsBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 1 and val <= 100 then GF.UI.SetSetting("historySnapshots", val) end
        self:SetText(tostring(GF.Settings.Get("historySnapshots") or 10))
    end)
    Widgets.CreateFontString(frame, GF.L["Snapshots/Market"], "GameFontNormalSmall"):SetPoint("LEFT", Options.historySnapshotsBox, "RIGHT", 5, 0)
end

--- Create Alerts tab content.
function Options.CreateAlertsTab()
    local frame = CreateFrame("Frame", nil, Options.contentFrame)
    frame:SetAllPoints()
    frame:Hide()
    Options.tabs.alerts = frame

    local y = -10

    -- Sound Alerts
    local label = Widgets.CreateFontString(frame, GF.L["Sound Alerts"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.soundCheck = Widgets.CreateCheckButton(frame, GF.L["Enable Sound Alerts"], GF.L["Play sound when new opportunities found"])
    Options.soundCheck:SetPoint("TOPLEFT", 0, y)
    Options.soundCheck:SetChecked(GF.Settings.Get("soundAlerts") == true)
    Options.soundCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("soundAlerts", self:GetChecked())
    end)
    y = y - 30

    -- Sound File
    label = Widgets.CreateFontString(frame, GF.L["Sound File"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.soundFileBox = Widgets.CreateEditBox(frame, 300, 24, 100)
    Options.soundFileBox:SetPoint("TOPLEFT", 0, y)
    Options.soundFileBox:SetText(GF.Settings.Get("soundFile") or "Sound\\Interface\\AuctionWindowOpen.wav")
    Options.soundFileBox:SetScript("OnEnterPressed", function(self)
        GF.UI.SetSetting("soundFile", self:GetText())
    end)
    y = y - 34

    -- Test Sound Button
    Options.testSoundBtn = Widgets.CreateButton(frame, GF.L["Test Sound"], 120, 24)
    Options.testSoundBtn:SetPoint("TOPLEFT", 0, y)
    Options.testSoundBtn:SetScript("OnClick", function()
        local sound = GF.Settings.Get("soundFile") or "Sound\\Interface\\AuctionWindowOpen.wav"
        if PlaySoundFile then PlaySoundFile(sound, "Master") elseif PlaySound then PlaySound("AuctionWindowOpen") end
    end)
    y = y - 34

    -- Alert Thresholds
    local separator = Widgets.CreateSeparator(frame)
    separator:SetPoint("TOPLEFT", 0, y)
    separator:SetPoint("TOPRIGHT", 0, y)
    y = y - 10

    label = Widgets.CreateFontString(frame, GF.L["Alert Thresholds"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    Options.minProfitAlertBox = Widgets.CreateEditBox(frame, 150, 24, 10, true)
    Options.minProfitAlertBox:SetPoint("TOPLEFT", 0, y)
    Options.minProfitAlertBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("alertMinProfit", val * 10000) end
        self:SetText(tostring((GF.Settings.Get("alertMinProfit") or 0) / 10000))
    end)
    Widgets.CreateFontString(frame, GF.L["Min Profit (gold)"], "GameFontNormalSmall"):SetPoint("LEFT", Options.minProfitAlertBox, "RIGHT", 10, 0)

    Options.minROIAlertBox = Widgets.CreateEditBox(frame, 60, 24, 5, true)
    Options.minROIAlertBox:SetPoint("TOPLEFT", Options.minProfitAlertBox, "BOTTOMLEFT", 0, -8)
    Options.minROIAlertBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("alertMinRoi", val) end
        self:SetText(tostring(GF.Settings.Get("alertMinRoi") or 0))
    end)
    Widgets.CreateFontString(frame, GF.L["Min ROI %"], "GameFontNormalSmall"):SetPoint("LEFT", Options.minROIAlertBox, "RIGHT", 5, 0)
end

--- Create Advanced tab content.
function Options.CreateAdvancedTab()
    local frame = CreateFrame("Frame", nil, Options.contentFrame)
    frame:SetAllPoints()
    frame:Hide()
    Options.tabs.advanced = frame

    local y = -10

    -- Grouped View
    Options.groupedCheck = Widgets.CreateCheckButton(frame, GF.L["Grouped View"], GF.L["Group similar items together"])
    Options.groupedCheck:SetPoint("TOPLEFT", 0, y)
    Options.groupedCheck:SetChecked(GF.Settings.Get("groupedView") == true)
    Options.groupedCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("groupedView", self:GetChecked())
    end)
    y = y - 30

    -- Default Sort
    local label = Widgets.CreateFontString(frame, GF.L["Default Sort"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    local sortItems = {
        { value = "profit", text = GF.L["Profit"] },
        { value = "roi", text = GF.L["ROI"] },
        { value = "buyout", text = GF.L["Buyout"] },
        { value = "quantity", text = GF.L["Quantity"] },
    }
    Options.sortDropdown = Widgets.CreateDropdown(frame, 150, sortItems, function(value)
        GF.UI.SetSetting("defaultSort", value)
    end)
    Options.sortDropdown:SetPoint("TOPLEFT", -5, y)
    y = y - 40

    -- Sort Direction
    label = Widgets.CreateFontString(frame, GF.L["Sort Direction"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    local dirItems = {
        { value = "desc", text = GF.L["Descending"] },
        { value = "asc", text = GF.L["Ascending"] },
    }
    Options.dirDropdown = Widgets.CreateDropdown(frame, 150, dirItems, function(value)
        GF.UI.SetSetting("defaultSortDirection", value)
    end)
    Options.dirDropdown:SetPoint("TOPLEFT", -5, y)
    y = y - 40

    -- Show Owned
    Options.ownedCheck = Widgets.CreateCheckButton(frame, GF.L["Show Owned Listings"], GF.L["Include items you have listed on AH"])
    Options.ownedCheck:SetPoint("TOPLEFT", 0, y)
    Options.ownedCheck:SetChecked(GF.Settings.Get("showOwned") == true)
    Options.ownedCheck:SetScript("OnClick", function(self)
        GF.UI.SetSetting("showOwned", self:GetChecked())
    end)
    y = y - 30

    -- Quality Filter
    label = Widgets.CreateFontString(frame, GF.L["Quality Filter"], "GameFontNormal")
    label:SetPoint("TOPLEFT", 0, y)
    y = y - 18

    local qualityItems = {
        { value = 0, text = Widgets.ColorQuality(GF.L["Poor"], 0) .. " + " },
        { value = 1, text = Widgets.ColorQuality(GF.L["Common"], 1) .. " + " },
        { value = 2, text = Widgets.ColorQuality(GF.L["Uncommon"], 2) .. " + " },
        { value = 3, text = Widgets.ColorQuality(GF.L["Rare"], 3) .. " + " },
        { value = 4, text = Widgets.ColorQuality(GF.L["Epic"], 4) },
    }
    Options.qualityDropdown = Widgets.CreateDropdown(frame, 250, qualityItems, function(value)
        local filter = {}
        for quality = value, 7 do filter[quality] = true end
        GF.UI.SetSetting("qualityFilter", filter)
    end)
    Options.qualityDropdown:SetPoint("TOPLEFT", -5, y)
    y = y - 40

    -- Min/Max Quantity
    Options.minQtyBox = Widgets.CreateEditBox(frame, 80, 24, 6, true)
    Options.minQtyBox:SetPoint("TOPLEFT", 0, y)
    Options.minQtyBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("minQuantity", val) end
        self:SetText(tostring(GF.Settings.Get("minQuantity") or 0))
    end)
    Widgets.CreateFontString(frame, GF.L["Min Qty"], "GameFontNormalSmall"):SetPoint("LEFT", Options.minQtyBox, "RIGHT", 10, 0)

    Options.maxQtyBox = Widgets.CreateEditBox(frame, 80, 24, 6, true)
    Options.maxQtyBox:SetPoint("LEFT", Options.minQtyBox, "RIGHT", 80, 0)
    Options.maxQtyBox:SetScript("OnEnterPressed", function(self)
        local val = tonumber(self:GetText())
        if val and val >= 0 then GF.UI.SetSetting("maxQuantity", val) end
        self:SetText(tostring(GF.Settings.Get("maxQuantity") or 0))
    end)
    Widgets.CreateFontString(frame, GF.L["Max Qty"], "GameFontNormalSmall"):SetPoint("LEFT", Options.maxQtyBox, "RIGHT", 10, 0)

    y = y - 40

    -- Diagnostics Button
    local separator = Widgets.CreateSeparator(frame)
    separator:SetPoint("TOPLEFT", 0, y)
    separator:SetPoint("TOPRIGHT", 0, y)
    y = y - 10

    Options.diagBtn = Widgets.CreateButton(frame, GF.L["Print Diagnostics"], 200, 24)
    Options.diagBtn:SetPoint("TOPLEFT", 0, y)
    Options.diagBtn:SetScript("OnClick", function()
        if GF.App and GF.App.PrintDiagnostics then GF.App:PrintDiagnostics() end
    end)
end

--- Select a tab.
---@param tabId string
function Options.SelectTab(tabId)
    if not Options.tabs[tabId] then return end

    for id, btn in pairs(Options.tabButtons) do GF.UI.Theme.SetActive(btn, id == tabId) end
    for id, frame in pairs(Options.tabs) do
        if id == tabId then frame:Show() else frame:Hide() end
    end
    local info = Options.descriptions and Options.descriptions[tabId]
    if info then
        Options.heading:SetText(info.title)
        Options.headingDesc:SetText(info.desc)
    end

    Options.currentTab = tabId
    Options.Refresh()
end

local function movePriceSource(name, delta)
    local order = GF.Domain.PriceSource.MoveSource(GF.App:GetPriceOrder(), name, delta)
    GF.UI.SetSetting("priceAuto", false)
    GF.UI.SetSetting("priceSources", order)
    Options.RefreshPriceSources()
end

function Options.RefreshPriceSources()
    local order = GF.App:GetPriceOrder()
    for index, row in ipairs(Options.priceSourceRows or {}) do
        local name = order[index]
        if name then
            row.label:SetText(index .. ". " .. name)
            row.up:SetScript("OnClick", function() movePriceSource(name, -1) end)
            row.down:SetScript("OnClick", function() movePriceSource(name, 1) end)
            row.label:Show(); row.up:Show(); row.down:Show()
        else
            row.label:Hide(); row.up:Hide(); row.down:Hide()
        end
    end
end

--- Refresh all widget values from settings.
function Options.Refresh()
    if not Options.frame then return end

    local w = Options
    if w.budgetBox then w.budgetBox:SetText(tostring((GF.Settings.Get("sessionBudget") or 0) / 10000)) end
    if w.maxBuyoutBox then w.maxBuyoutBox:SetText(tostring((GF.Settings.Get("maxBuyout") or 0) / 10000)) end
    if w.quoteFreshnessBox then w.quoteFreshnessBox:SetText(tostring(GF.Settings.Get("quoteFreshness") or 10)) end
    if w.ahCutBox then w.ahCutBox:SetText(tostring(GF.Settings.Get("ahCutPercent") or 5)) end
    Options.RefreshPriceSources()
    if w.commodityCheck then w.commodityCheck:SetChecked(GF.Settings.Get("allowCommodityPurchase") == true) end
    if w.standaloneCheck then w.standaloneCheck:SetChecked(GF.Settings.Get("standaloneMode") == true) end
    if w.autoIndexCheck then w.autoIndexCheck:SetChecked(GF.Settings.Get("autoIndexProfessions") ~= false) end
    if w.autoScanCheck then w.autoScanCheck:SetChecked(GF.Settings.Get("autoScanOnOpen") == true) end
    if w.marketTipCheck then w.marketTipCheck:SetChecked(GF.Settings.Get("showMarketTooltip") ~= false) end
    if w.flipMarginBox then w.flipMarginBox:SetText(tostring(GF.Settings.Get("flipMinMargin") or 10)) end
    if w.rareBox then w.rareBox:SetText(tostring(GF.Settings.Get("rareBelowPercent") or 30)) end
    if w.priceAutoCheck then w.priceAutoCheck:SetChecked(GF.Settings.Get("priceAuto") ~= false) end
    if w.tooltipCheck then w.tooltipCheck:SetChecked(GF.Settings.Get("showFlipTooltip") == true) end
    if w.contextMenuCheck then w.contextMenuCheck:SetChecked(GF.Settings.Get("showFlipContextMenu") == true) end
    if w.debugCheck then w.debugCheck:SetChecked(GF.Settings.Get("debug") == true) end

    if w.providerDropdown then UIDropDownMenu_SetSelectedValue(w.providerDropdown, GF.Settings.Get("scanProvider") or "auctionator") end
    if w.nativeScanCheck then w.nativeScanCheck:SetChecked(GF.Settings.Get("scanProvider") == "native") end
    if w.marketDropdown then UIDropDownMenu_SetSelectedValue(w.marketDropdown, GF.Settings.Get("marketHouseOverride") or "auto") end
    if w.deEnabledCheck then w.deEnabledCheck:SetChecked(GF.Settings.Get("disenchantEnabled") ~= false) end
    if w.deRequireSkillCheck then w.deRequireSkillCheck:SetChecked(GF.Settings.Get("requireDisenchantSkill") == true) end
    if w.assumeSkillCheck then w.assumeSkillCheck:SetChecked(GF.Settings.Get("assumeDisenchantSkill") == true) end
    if w.historyDaysBox then w.historyDaysBox:SetText(tostring(GF.Settings.Get("historyDays") or 7)) end
    if w.historySnapshotsBox then w.historySnapshotsBox:SetText(tostring(GF.Settings.Get("historySnapshots") or 10)) end

    if w.soundCheck then w.soundCheck:SetChecked(GF.Settings.Get("soundAlerts") == true) end
    if w.soundFileBox then w.soundFileBox:SetText(GF.Settings.Get("soundFile") or "Sound\\Interface\\AuctionWindowOpen.wav") end
    if w.minProfitAlertBox then w.minProfitAlertBox:SetText(tostring((GF.Settings.Get("alertMinProfit") or 0) / 10000)) end
    if w.minROIAlertBox then w.minROIAlertBox:SetText(tostring(GF.Settings.Get("alertMinRoi") or 0)) end

    if w.groupedCheck then w.groupedCheck:SetChecked(GF.Settings.Get("groupedView") == true) end
    if w.sortDropdown then UIDropDownMenu_SetSelectedValue(w.sortDropdown, GF.Settings.Get("defaultSort") or "profit") end
    if w.dirDropdown then UIDropDownMenu_SetSelectedValue(w.dirDropdown, GF.Settings.Get("defaultSortDirection") or "desc") end
    if w.ownedCheck then w.ownedCheck:SetChecked(GF.Settings.Get("showOwned") == true) end
    if w.qualityDropdown then UIDropDownMenu_SetSelectedValue(w.qualityDropdown, next(GF.Settings.Get("qualityFilter") or {}) or 0) end
    if w.minQtyBox then w.minQtyBox:SetText(tostring(GF.Settings.Get("minQuantity") or 0)) end
    if w.maxQtyBox then w.maxQtyBox:SetText(tostring(GF.Settings.Get("maxQuantity") or 0)) end
end

--- Get frame.
---@return Frame|nil
function Options.GetFrame()
    return Options.frame
end

return Options