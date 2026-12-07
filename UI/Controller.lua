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
    for id, button in pairs(UI.nav or {}) do UI.Theme.SetActive(button, id == name) end
    local views = {market = UI.MarketView, crafting = UI.CraftingView, overview = UI.Overview, farm = UI.FarmView, characters = UI.CharactersView}
    if views[name] and UI.pages[name] and not (UI.buildErrors and UI.buildErrors[name]) then
        local ok, err = pcall(views[name].Refresh)
        if not ok then GF.Util.Print("UI: " .. name .. " refresh failed: " .. tostring(err)) end
    end
    UI.Notify("navigation")
end
--- GoblinFlip's own window is the app; the auction house tab is only a scan panel (UI/AHPanel).
function UI.Open(name)
    GF.App:Initialize()
    UI.Standalone.Show()
    UI.SelectPage(name or UI.page or "dashboard")
end
--- Minimap click: open or close the window.
function UI.Toggle()
    if UI.Standalone.IsVisible() then UI.Standalone.Hide(); return end
    UI.Open(UI.page)
end
-- Design size of the whole window: banner header, a row of tabs, pages 1060 px wide, a footer.
-- The root is scaled down to fit smaller parents such as the AH tab.
UI.DESIGN_W, UI.DESIGN_H = 1100, 760
UI.BANNER_H, UI.TABS_H, UI.FOOTER_H = 84, 36, 24

local TABS = {
    {"overview", "Overview", "Interface\\Icons\\INV_Misc_Coin_02"},
    {"dashboard", "Dashboard", "Interface\\Icons\\INV_Misc_Gem_01"},
    {"trade", "Opportunities", "Interface\\Icons\\INV_Misc_Note_01"},
    {"market", "Market", "Interface\\Icons\\INV_Misc_Coin_01"},
    {"crafting", "Crafting", "Interface\\Icons\\INV_Misc_Gear_01"},
    {"plan", "Build & Sell", "Interface\\Icons\\INV_Misc_Gem_01"},
    {"farm", "Farm", "Interface\\Icons\\INV_Pick_02"},
    {"characters", "Characters", "Interface\\Icons\\INV_Misc_Bag_08"},
    {"ledger", "Ledger", "Interface\\Icons\\INV_Misc_Book_09"},
    {"history", "History", "Interface\\Icons\\INV_Scroll_03"},
    {"options", "Settings", "Interface\\Icons\\INV_Misc_Wrench_01"},
    {"health", "Health / setup", "Interface\\Icons\\INV_Misc_QuestionMark"},
}

--- Places the tab row. With icons each tab needs its label plus 32 px, without icons plus 12 px;
--- spare width is shared out evenly. If even that is too wide the labels use the small font.
function UI.LayoutTabs(tabs, labelWidth, textTotal, top)
    local gap, avail = 2, UI.DESIGN_W - 40
    local room = avail - (#tabs - 1) * gap
    local pad, icons = 32, true
    if textTotal + #tabs * pad > room then pad, icons = 12, false end
    if textTotal + #tabs * pad > room then
        textTotal = 0
        for i, b in ipairs(tabs) do
            b.label:SetFontObject("GameFontHighlightSmall")
            labelWidth[i] = math.ceil(b.label:GetStringWidth())
            textTotal = textTotal + labelWidth[i]
        end
    end
    local extra = math.max(0, math.floor((room - textTotal - #tabs * pad) / #tabs))
    local x = 20
    for i, b in ipairs(tabs) do
        local width = labelWidth[i] + pad + extra
        b:SetWidth(width)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -top)
        b.icon:SetShown(icons)
        b.label:ClearAllPoints()
        if icons then
            b.icon:SetPoint("LEFT", 6 + math.floor(extra / 2), 0)
            b.label:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
        else
            b.label:SetPoint("CENTER")
        end
        x = x + width + gap
    end
end

function UI.Build(parent)
    local Theme = UI.Theme
    local root = CreateFrame("Frame", nil, parent)
    UI.root, UI.pages, UI.nav = root, {}, {}
    root:SetAllPoints()

    -- banner: sunset, logo, name, tagline, scan controls, current gold
    local banner = Theme.Banner(root, UI.DESIGN_W, UI.BANNER_H)
    banner:SetPoint("TOPLEFT")
    local logo = banner:CreateTexture(nil, "ARTWORK")
    logo:SetSize(52, 52)
    logo:SetPoint("TOPLEFT", 20, -16)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    logo:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local ring = CreateFrame("Frame", nil, banner)
    ring:SetPoint("TOPLEFT", logo, "TOPLEFT", -2, 2)
    ring:SetPoint("BOTTOMRIGHT", logo, "BOTTOMRIGHT", 2, -2)
    Theme.Border(ring, Theme.c.accent)
    local title = W.CreateFontString(banner, "GoblinFlip", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 86, -16)
    title:SetTextColor(Theme.c.text[1], Theme.c.text[2], Theme.c.text[3])
    local tagline = W.CreateFontString(banner, GF.L["Flip. Craft. Farm. Every copper counts."], "GameFontNormalSmall")
    tagline:SetPoint("TOPLEFT", 86, -46)
    tagline:SetTextColor(Theme.c.accent[1], Theme.c.accent[2], Theme.c.accent[3])
    UI.headerMoney = W.CreateFontString(banner, "", "GameFontNormalLarge")
    UI.headerMoney:SetPoint("TOPRIGHT", -52, -50)
    UI.scanButton = W.CreateButton(banner, GF.L["Scan"], 90, 26)
    UI.scanButton:SetPoint("TOPRIGHT", -330, -14)
    UI.scanButton:SetScript("OnClick", function() UI.Action(GF.App.RequestScan, GF.App) end)
    UI.latestData = W.CreateButton(banner, GF.L["Latest data"], 110, 26)
    UI.latestData:SetPoint("LEFT", UI.scanButton, "RIGHT", 6, 0)
    UI.latestData:SetScript("OnClick", function() GF.App:ClearSnapshotView(); UI.SelectPage("trade") end)
    UI.cancelScan = W.CreateButton(banner, GF.L["Cancel scan"], 118, 26)
    UI.cancelScan:SetPoint("LEFT", UI.latestData, "RIGHT", 6, 0)
    UI.cancelScan:SetScript("OnClick", function() GF.App:CancelScan() end)

    -- tab row with a rule underneath
    local tabsTop = UI.BANNER_H + 6
    local tabs, labelWidth = {}, {}
    local textTotal = 0
    for i, entry in ipairs(TABS) do
        local id = entry[1]
        local b = Theme.TabButton(root, GF.L[entry[2]], entry[3], 80, UI.TABS_H)
        b:SetScript("OnClick", function() UI.SelectPage(id) end)
        UI.nav[id], tabs[i] = b, b
        labelWidth[i] = math.ceil(math.max(b.label:GetStringWidth() or 0, #GF.L[entry[2]] * 5))
        textTotal = textTotal + labelWidth[i]
        local page = CreateFrame("Frame", nil, root)
        page:SetPoint("TOPLEFT", 20, -(tabsTop + UI.TABS_H + 10))
        page:SetPoint("BOTTOMRIGHT", -20, UI.FOOTER_H + 4)
        page:Hide()
        UI.pages[id] = page
    end
    UI.LayoutTabs(tabs, labelWidth, textTotal, tabsTop)
    local rule = root:CreateTexture(nil, "BORDER")
    rule:SetColorTexture(Theme.c.border[1], Theme.c.border[2], Theme.c.border[3], 1)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 20, -(tabsTop + UI.TABS_H + 4))
    rule:SetPoint("TOPRIGHT", -20, -(tabsTop + UI.TABS_H + 4))

    -- footer: auction house state, scan status, version
    UI.ahState = W.CreateFontString(root, "", "GameFontHighlightSmall")
    UI.ahState:SetPoint("BOTTOMLEFT", 22, 8)
    UI.status = W.CreateFontString(root, "", "GameFontHighlightSmall")
    UI.status:SetPoint("BOTTOMLEFT", 200, 8)
    UI.status:SetPoint("BOTTOMRIGHT", -150, 8)
    UI.status:SetJustifyH("LEFT")
    UI.status:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    local version = W.CreateFontString(root, GF.L["Version"] .. " " .. tostring(GF.version), "GameFontHighlightSmall")
    version:SetPoint("BOTTOMRIGHT", -22, 8)
    version:SetTextColor(Theme.c.muted[1], Theme.c.muted[2], Theme.c.muted[3])
    -- Each page is built on its own: if one throws, it shows the error instead of taking every page
    -- after it down (an error here used to leave the whole window blank).
    UI.buildErrors = {}
    local function guard(id, build)
        local ok, err = pcall(build)
        if ok then return end
        UI.buildErrors[id] = tostring(err)
        GF.Util.Print("UI: page '" .. id .. "' failed to build: " .. tostring(err))
        local msg = W.CreateFontString(UI.pages[id], Theme.Paint("bad", GF.L["This page could not be built."]) .. "\n" .. tostring(err), "GameFontHighlight")
        msg:SetPoint("TOPLEFT", 16, -16)
        msg:SetWidth(900)
        msg:SetJustifyH("LEFT")
    end

    guard("trade", function()
        local trade = UI.pages.trade
        local scroll, filters = W.CreateScrollFrame(trade, 300)
        scroll:SetPoint("TOPLEFT")
        scroll:SetPoint("BOTTOMLEFT")
        filters:SetHeight(800)
        Theme.Panel(scroll)
        local f = UI.Filters.Create(filters)
        f:SetPoint("TOPLEFT")
        f:SetHeight(800)
        local results = UI.ResultsTable.Create(trade)
        results:ClearAllPoints()
        results:SetPoint("TOPLEFT", 330, 0)
        results:SetPoint("BOTTOMLEFT", 330, 0)
        results:SetWidth(410)
        Theme.Panel(results)
        local buy = UI.BuyPane.Create(trade)
        buy:SetPoint("TOPLEFT", 750, 0)
        buy:SetPoint("BOTTOMRIGHT")
        Theme.Panel(buy)
        UI.ResultsTable.SetOnSelect(function(row)
            GF.App:Select(row)
            UI.Action(GF.App.RequestPurchase, GF.App, row)
            UI.BuyPane.Refresh()
        end)
    end)
    -- Every page content frame needs anchors, or WoW gives it no size and draws nothing.
    for _, pair in ipairs({{"ledger", UI.LedgerView}, {"history", UI.History}, {"crafting", UI.CraftingView},
        {"plan", UI.PlanView}, {"market", UI.MarketView}, {"overview", UI.Overview}, {"dashboard", UI.Dashboard}, {"farm", UI.FarmView}, {"characters", UI.CharactersView}}) do
        guard(pair[1], function() pair[2].Create(UI.pages[pair[1]]):SetAllPoints() end)
    end
    guard("options", function()
        UI.Options.Create(UI.pages.options)
    end)
    guard("health", function()
        local healthPanel = CreateFrame("Frame", nil, UI.pages.health)
        healthPanel:SetAllPoints()
        Theme.Panel(healthPanel)
        UI.healthText = W.CreateFontString(healthPanel, "", "GameFontHighlight")
        UI.healthText:SetPoint("TOPLEFT", 18, -16)
        UI.healthText:SetPoint("TOPRIGHT", -18, -16)
        UI.healthText:SetJustifyH("LEFT")
        UI.healthText:SetJustifyV("TOP")
        local recheck = W.CreateButton(healthPanel, GF.L["Recheck"], 140, 28)
        recheck:SetPoint("BOTTOMLEFT", 18, 16)
        recheck:SetScript("OnClick", function() GF.App:CheckDependencies() end)
        local setup = W.CreateButton(healthPanel, GF.L["Run setup"], 140, 28)
        setup:SetPoint("LEFT", recheck, "RIGHT", 12, 0)
        setup:SetScript("OnClick", function() UI.Onboarding.Show() end)
    end)
    root:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + elapsed
        if self.elapsed >= 0.25 then self.elapsed = 0; UI.BuyPane.Refresh() end
    end)
    UI.SelectPage("dashboard")
end
function UI.Mount(parent)
    if not UI.root then UI.Build(parent) end
    UI.root:SetParent(parent)
    UI.root:ClearAllPoints()
    local pw, ph = parent:GetWidth(), parent:GetHeight()
    if not pw or pw < 1 then pw = UI.DESIGN_W end
    if not ph or ph < 1 then ph = UI.DESIGN_H end
    local scale = math.min(1, pw / UI.DESIGN_W, ph / UI.DESIGN_H)
    UI.root:SetScale(scale)
    UI.root:SetSize(pw / scale, ph / scale)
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
    if UI.ahState then
        UI.ahState:SetText(open and UI.Theme.Paint("good", GF.L["Auction house open"]) or UI.Theme.Paint("muted", GF.L["Auction house closed"]))
    end
    if UI.scanButton then
        UI.scanButton:SetEnabled(open and not running)
        UI.cancelScan:SetEnabled(running == true)
    end
    if UI.MainTab and UI.MainTab.RefreshButton then UI.MainTab.RefreshButton(open, running) end
end
function UI.Notify(event)
    -- the AH-frame button must follow AH and scan state even while our window is hidden
    if event == "ah_state" or event == "scan_state" then pcall(UI.RefreshScanControls) end
    if UI.AHPanel and UI.AHPanel.frame and UI.AHPanel.frame:IsVisible() then pcall(UI.AHPanel.Refresh) end
    if UI.refreshing or not UI.root or not UI.root:IsVisible() then return end
    -- Overview, Crafting and Health do real work on every refresh. Scan progress arrives many
    -- times a second, so for those pages it is throttled to once every 3 seconds.
    if event == "scan_state" and (UI.page == "overview" or UI.page == "crafting" or UI.page == "plan" or UI.page == "health") then
        local now = _G.GetTime and _G.GetTime() or 0
        if now - (UI.lastHeavyRefresh or -10) < 3 then return end
        UI.lastHeavyRefresh = now
    end
    UI.refreshing = true
    local ok, err = pcall(function()
        local view = GF.App:GetView()
        UI.RefreshScanControls()
        if UI.headerMoney then UI.headerMoney:SetText(W.FormatMoney(view.money)) end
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
        if UI.page == "dashboard" and UI.Dashboard then UI.Dashboard.Refresh() end
        if UI.page == "plan" and UI.PlanView then UI.PlanView.Refresh() end
        if UI.page == "market" and UI.MarketView then UI.MarketView.Refresh() end
        if UI.page == "history" then UI.History.RefreshSnapshots() end
        if UI.page == "health" then
            local lines = {"GoblinFlip " .. GF.version .. " — feature health", ""}
            for _, item in ipairs(GF.App.health or GF.Compat.GetHealth()) do
                lines[#lines + 1] = item.name .. ": " .. item.state .. "\n" .. item.action .. "\n"
            end
            lines[#lines + 1] = GF.L["Price data"]
            for _, line in ipairs(GF.App:GetPriceHealthLines()) do lines[#lines + 1] = line end
            lines[#lines + 1] = ""
            lines[#lines + 1] = GF.L["Companion addons"]
            local companions = GF.CompanionAddons and GF.CompanionAddons.GetHealthLines() or {}
            for _, line in ipairs(companions) do lines[#lines + 1] = line end
            if UI.healthText then UI.healthText:SetText(table.concat(lines, "\n")) end
        end
        if event == "reset" then UI.Filters.Refresh(); UI.Options.Refresh() end
    end)
    UI.refreshing = false
    if not ok then GF.Util.Print("UI: " .. tostring(err)) end
end
function UI.Initialize() GF.App:CheckDependencies() end
