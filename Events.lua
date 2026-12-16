-- Application orchestration: scan pipeline, market identity, purchase flow,
-- persistence and UI notifications. All WoW API use is wrapped defensively so a
-- missing API degrades to a diagnostic instead of a Lua error.

local _, GF = ...

GF.App = {
    initialized = false,
    uiInitialized = false,
    scanning = false,
    scanState = "IDLE",
    scanProgress = 0,
    scanMessage = nil,
    scanId = nil,
    scanMarketKey = nil,
    strategy = GF.STRATEGY_VENDOR,
    allVendor = {},
    allDisenchant = {},
    disenchantCounts = nil,
    visible = {},
    viewSnapshot = nil,
    selected = nil,
    selectedKey = nil,
    identity = nil,
    pendingPayload = nil,
    lastResult = nil,
    lastError = nil,
    lastScanAt = 0,
    tasks = {},
    timers = {},
    pendingConfirmation = nil,
    confirmationTimeout = 8,
}

local App = GF.App
local STATE = GF.SCAN_STATE
local TX = GF.TX_STATUS

local function nowOf()
    return type(time) == "function" and time() or 0
end

local function settings()
    if GF.Settings and GF.Settings.GetAll then
        return GF.Settings.GetAll()
    end
    return {}
end

local function settingValue(key, fallback)
    local value = settings()[key]
    if value == nil then
        return fallback
    end
    return value
end

local function notify(event, ...)
    if GF.UI and type(GF.UI.Notify) == "function" then
        pcall(GF.UI.Notify, event, ...)
    end
end

local function printMessage(text)
    GF.Util.Print(text)
end

--- Run a function later without relying on C_Timer (which may be absent).
function App:After(delay, fn)
    if type(fn) ~= "function" then
        return
    end
    local at = nowOf() + math.max(0, tonumber(delay) or 0)
    self.timers[#self.timers + 1] = {at = at, fn = fn}
end

function App:RunTimers(now)
    if #self.timers == 0 then
        return
    end
    local due = {}
    local keep = {}
    for index = 1, #self.timers do
        local entry = self.timers[index]
        if entry.at <= now then
            due[#due + 1] = entry.fn
        else
            keep[#keep + 1] = entry
        end
    end
    self.timers = keep
    for index = 1, #due do
        local ok, err = pcall(due[index])
        if not ok then GF.Util.Print("Scheduled action: " .. tostring(err)); self:OnScanError("scheduled_action_failed") end
    end
end

function App:SetScanState(state, progress, message)
    self.scanState = state
    if progress ~= nil then
        self.scanProgress = progress
    end
    if message ~= nil then
        self.scanMessage = message
    end
    notify("scan_state", state, self.scanProgress, self.scanMessage)
end

function App:EnsureDatabase()
    local saved = _G.GoblinFlipDB
    if type(saved) ~= "table" then
        saved = {}
        _G.GoblinFlipDB = saved
    end
    return saved
end

function App:DetectMarket(force)
    local identity = GF.Domain.Market.GetCurrent(nil, {
        override = settingValue("marketHouseOverride", "auto"),
        isForever = GF.Compat.IsForever and GF.Compat.IsForever(),
    })
    local previous = self.identity
    self.identity = identity
    if previous and previous.key ~= identity.key and self.purchase then
        local ok = self.purchase:OnMarketChanged(identity.key)
        if ok == false then
            notify("purchase", self.purchase:GetState())
        end
    end
    if force or not previous or previous.key ~= identity.key then
        notify("market", identity)
    end
    return identity
end

function App:GetMarketKey()
    return self.identity and self.identity.key or nil
end

function App:BuildPurchaseManager()
    local environment = {
        now = nowOf,
        getMoney = function()
            return GF.Compat.GetMoney()
        end,
        getSessionBudget = function()
            return tonumber(settingValue("sessionBudget", 0)) or 0
        end,
        getSessionSpent = function()
            return GF.Settings.GetSessionSpent()
        end,
        getMarketKey = function()
            return App:GetMarketKey()
        end,
        validateQuote = function(quote)
            if not App:IsAuctionHouseOpen() or GF.Settings.readOnly or App.recoveryBlocked then return false, "trading_unavailable" end
            local filters = GF.Settings.GetFilters()
            if quote.strategy ~= GF.STRATEGY_MATERIAL then
                if (quote.profit or 0) < filters.minProfit or (quote.roi or 0) < filters.minRoi then return false, "profit_filters" end
            end
            if quote.strategy == GF.STRATEGY_DISENCHANT and not settingValue("disenchantEnabled", true) then return false, "disenchant_disabled" end
            return true
        end,
        query = function(listing, generation)
            return GF.LiveMarket:RequestOffers(listing, generation, function(queryGeneration, offers, info)
                App.purchase:OnQueryResults(queryGeneration, offers, info)
            end)
        end,
        cancelQuery = function(generation)
            GF.LiveMarket:Cancel(generation)
        end,
        submit = function(quote)
            return App:SubmitQuote(quote)
        end,
        newTransactionId = function()
            return GF.Util.NewId("tx")
        end,
        onSubmitted = function(quote)
            App:OnSubmitted(quote)
        end,
        onConfirmed = function(transaction)
            App:OnConfirmed(transaction)
        end,
        onFailed = function(reason)
            App:OnPurchaseFailed(reason)
        end,
        onState = function(state, quote, info)
            notify("purchase", state, quote, info)
        end,
    }
    self.purchase = GF.Domain.PurchaseManager.New(environment, {
        quoteFreshness = tonumber(settingValue("quoteFreshness", 10)) or 10,
        allowCommodity = settingValue("allowCommodityPurchase", false) == true,
        maxPerPurchase = tonumber(settingValue("maxBuyout", 0)) or 0,
    })
end

--- Character data (recipes, later inventory) is account-wide so every alt is visible.
--- One-time copy of the old per-character file; existing account entries win.
function App:MigrateCharacters(saved)
    GF.CharDB = saved
    saved.characters = type(saved.characters) == "table" and saved.characters or {}
    local old = type(_G.GoblinFlipCharDB) == "table" and _G.GoblinFlipCharDB.characters
    if type(old) == "table" then
        for key, entry in pairs(old) do
            if saved.characters[key] == nil then saved.characters[key] = entry end
        end
        _G.GoblinFlipCharDB.characters = nil
    end
end

function App:Initialize()
    if self.initialized then
        return
    end
    local saved = self:EnsureDatabase()
    saved = GF.Settings.Initialize(saved)
    self:MigrateCharacters(saved)
    GF.Compat.Probe()
    GF.Debug.enabled = settingValue("debug", false) == true

    self.index = GF.Domain.OpportunityIndex.New({
        maxSnapshotsPerMarket = tonumber(settingValue("historySnapshots", 10)) or 10,
        retentionSeconds = (tonumber(settingValue("historyDays", 7)) or 7) * 86400,
    })
    self.index:LoadSerialized(saved.history and saved.history.snapshots)

    self.ledger = GF.Domain.Ledger.New({maxTransactions = 5000})
    self.ledger:Load(saved.ledger and saved.ledger.transactions)

    self.notifications = GF.Domain.Notifications.New({
        now = nowOf,
        playSound = function(count, best)
            App:PlayAlert(count, best)
        end,
    }, {rateLimit = 30, maxSignatures = 500})
    self.notifications:Load(saved.alerts)

    self:DetectMarket(true)

    GF.ItemInfo.Initialize()
    GF.LiveMarket.Initialize()
    GF.LiveMarket:SetBidListener(function()
        App:CheckPendingConfirmation()
    end)
    GF.AuctionatorAdapter:Initialize()
    GF.NativeScan:Initialize()
    GF.DisenchantBuddy.Initialize()
    GF.Mailbox.Initialize()
    GF.Merchant.Initialize()
    GF.Mailbox.SetListener(function(observation) App.lastMailObservation = observation; notify("observations") end)
    GF.Merchant.SetListener(function(observation) App.lastMerchantObservation = observation; notify("observations") end)

    -- Dependency check
    App:CheckDependencies()

    -- Tooltip and context menu integration (optional, settings-controlled)
    GF.UI.Tooltip.SetEnabled(settingValue("showFlipTooltip", false) == true)
    GF.UI.Tooltip.SetMarketEnabled(settingValue("showMarketTooltip", true) == true)

    -- Minimap icon
    if GF.UI and GF.UI.MinimapIcon then
        GF.UI.MinimapIcon.Initialize()
    end

    if GF.UI and GF.UI.SettingsCategory then pcall(GF.UI.SettingsCategory.Register) end

    -- Slash commands
    if GF.SlashCommands then
        GF.SlashCommands.Initialize()
    end

    self:BuildPurchaseManager()
    self:RegisterEvents()
    self:RegisterTicker()

    saved.lastMarket = self.identity and self.identity.key or nil
    self:RecoverPendingPurchases()
    self.initialized = true
    notify("initialized")
end

function App:RegisterTicker()
    if self.ticker then
        return
    end
    local ticker = CreateFrame("Frame")
    self.ticker = ticker
    ticker.elapsed = 0
    ticker.confirmElapsed = 0
    ticker:SetScript("OnUpdate", function(frame, elapsed)
        frame.elapsed = frame.elapsed + elapsed
        frame.confirmElapsed = frame.confirmElapsed + elapsed
        local now = nowOf()
        App:RunTimers(now)
        if frame.confirmElapsed >= 0.5 then
            frame.confirmElapsed = 0
            App:CheckPendingConfirmation()
            if App.purchase then
                local state = App.purchase:GetState()
                local ticked = App.purchase:Tick(now)
                if ticked and state ~= App.purchase:GetState() then
                    notify("purchase", App.purchase:GetState(), App.purchase:GetQuote())
                end
            end
        end
    end)
end

function App:RegisterEvents()
    if self.eventFrame then
        return
    end
    local frame = CreateFrame("Frame")
    self.eventFrame = frame
    local events = {
        "ADDON_LOADED",
        "PLAYER_LOGIN",
        "PLAYER_LOGOUT",
        "PLAYER_ENTERING_WORLD",
        "ZONE_CHANGED",
        "ZONE_CHANGED_NEW_AREA",
        "ZONE_CHANGED_INDOORS",
        "AUCTION_HOUSE_SHOW",
        "AUCTION_HOUSE_CLOSED",
        "AUCTION_HOUSE_NEW_BID_RECEIVED",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
        "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    }
    for index = 1, #events do
        pcall(frame.RegisterEvent, frame, events[index])
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        local ok, err = pcall(App.HandleEvent, App, event, ...)
        if not ok then GF.Util.Print("Error during " .. event .. ": " .. tostring(err)) end
    end)
end

function App:HandleEvent(event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name == GF.name then
            self:Initialize()
        elseif self.initialized and (name == "Auctionator" or name == "DisenchantBuddy" or name == "Blizzard_AuctionHouseUI") then
            self:CheckDependencies()
        end
    elseif event == "PLAYER_LOGIN" then
        self:Initialize()
        if not self.uiInitialized then
            self.uiInitialized = true
            if GF.UI and GF.UI.Initialize then
                pcall(GF.UI.Initialize)
            end
        end
        self:ReportReadiness()
        if GF.UI.Onboarding and not GF.Settings.readOnly then GF.UI.Onboarding.MaybeShow() end
    elseif event == "PLAYER_LOGOUT" then
        self:Save()
    elseif event == "AUCTION_HOUSE_SHOW" then
        self.ahOpen = true
        notify("ah_state")
        self:CheckDependencies()
        self:DetectMarket(true)
        -- Legacy event fallback
        self:OnAuctionHouseOpened()
        -- Re-check dependencies after AH opens (Auctionator may have loaded late)
        App:After(1, function() App:CheckDependencies() end)
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        -- Modern interaction system (Forever/Retail)
        local interactionType = ...
        if Enum and Enum.PlayerInteractionType and interactionType == Enum.PlayerInteractionType.Auctioneer then
            self.ahOpen = true
            notify("ah_state")
            self:CheckDependencies()
            self:DetectMarket(true)
            self:OnAuctionHouseOpened()
            App:After(1, function() App:CheckDependencies() end)
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        self.ahOpen = false
        self:CancelScan("ah_closed")
        if self.purchase then
            self.purchase:OnAhClosed()
        end
        notify("ah_state")
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        local interactionType = ...
        if Enum and Enum.PlayerInteractionType and interactionType == Enum.PlayerInteractionType.Auctioneer then
            self.ahOpen = false
            self:CancelScan("ah_closed")
            if self.purchase then
                self.purchase:OnAhClosed()
            end
        end
    elseif event == "AUCTION_HOUSE_NEW_BID_RECEIVED" then
        self:CheckPendingConfirmation()
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:DetectMarket()
    else
        self:DetectMarket()
    end
end

--- True while the auction house is open. The frame itself is the truth when it exists, so a
--- missed open or close event cannot leave the addon stuck on "open the auction house".
function App:Now() return nowOf() end

--- When the AH opens: make sure the scan tab exists, and open GoblinFlip's window next to it if the
--- player asked for that ("Open separate window at auction house").
function App:OnAuctionHouseOpened()
    if not (GF.UI and GF.UI.AttachToAuctionHouse) then return end
    GF.UI.AttachToAuctionHouse()
    if settingValue("standaloneMode", false) then GF.UI.Open(GF.UI.page) end
    if settingValue("autoScanOnOpen", false) == true then self:ScheduleAutoScan(3) end
end

--- True while the auction house is open (see the notes inside on why a hidden frame is not proof).
function App:IsAuctionHouseOpen()
    -- A shown AH frame is proof of "open". "Hidden" is not proof of "closed": the frame can still
    -- be about to show when the open event arrives, so closing is left to the close events and
    -- the OnHide hook set up in MainTab.
    local frame = _G.AuctionHouseFrame or _G.AuctionFrame
    if frame and frame.IsShown then
        local ok, shown = pcall(frame.IsShown, frame)
        if ok and shown == true then self.ahOpen = true end
    end
    return self.ahOpen == true
end

function App:ReportReadiness()
    if GF.Settings.readOnly then printMessage("Saved data is newer or invalid; trading and saving are disabled.") end
end

function App:Save()
    if GF.Settings.readOnly then return end
    local saved = GF.Settings.db or self:EnsureDatabase()
    if self.index then
        saved.history = saved.history or {}
        saved.history.snapshots = self.index:Serialize(tonumber(settingValue("historySnapshots", 10)) or 10)
    end
    if self.ledger then
        saved.ledger = saved.ledger or {}
        saved.ledger.transactions = self.ledger:Export()
    end
    if self.notifications then
        saved.alerts = self.notifications:Serialize()
    end
    saved.lastMarket = self.identity and self.identity.key or nil
end

--- Scan trigger used by the UI and slash commands.
function App:RequestScan()
    self:Initialize()
    if GF.Settings.readOnly then return false, "read_only" end
    if not self:IsAuctionHouseOpen() then return false, "ah_closed" end
    if self.scanning or self.scanState == STATE.REQUESTED then return false, "scan_pending" end
    self:CheckDependencies()
    self:DetectMarket()
    local allowed, marketReason = self:CanPublishScans()
    if not allowed then return false, marketReason end
    self.requestedMarketKey = self:GetMarketKey()
    local currentSettings = settings()
    local provider = settingValue("scanProvider", "auctionator")

    -- In standalone mode, always use native scan
    -- Window mode and scan provider are independent.

    if provider == "native" then
        -- Allow native scan in standalone mode without experimental flag
        local allowNative = provider == "native"
        if not allowNative then
            return false, "native_scan_disabled"
        end
        local ok, reason = GF.NativeScan:RequestScan()
        if not ok then
            self.lastError = reason
            return false, reason
        end
        self:SetScanState(STATE.REQUESTED, 0, nil)
        return true
    end

    local ok = GF.Compat.CanScan()
    if not ok then
        self:SetScanState(STATE.ERROR, 0, "scan_unavailable")
        return false, "scan_unavailable"
    end
    local requested, reason = GF.AuctionatorAdapter:RequestScan()
    if not requested then
        if reason == "manual_scan_required" then
            self:SetScanState(STATE.REQUESTED, 0, "manual_scan_required")
            printMessage(GF.L["Open Auctionator's Buy tab and click Get All."])
        else
            self:SetScanState(STATE.ERROR, 0, reason)
            printMessage(GF.L["Scanning is not available yet."])
        end
        return false, reason
    end
    self:SetScanState(STATE.REQUESTED, 0, nil)
    return true
end

function App:OnScanError(reason)
    self.scanning = false
    self.lastError = reason
    self:SetScanState(STATE.ERROR, 0, reason)
    notify("scan", nil)
end

function App:CanPublishScans()
    local identity = self.identity
    if not identity then
        return false, "market_unknown"
    end
    if not identity.verified then
        return false, "market_unknown"
    end
    if identity.readOnly then
        return false, "market_read_only"
    end
    return true
end

--- Entry point for scan providers (Auctionator adapter and native adapter).
function App:OnScanPayload(payload, source, observedAt)
    self:Initialize()
    if GF.Settings.readOnly then return false, "read_only" end
    if type(payload) ~= "table" then
        self:OnScanError("empty_payload")
        return false
    end
    if self.scanning then
        self.pendingPayload = {payload = payload, source = source, observedAt = observedAt}
        GF.Debug:Log("Scan queued while another scan is in progress")
        return false, "busy"
    end

    local canPublish, reason = self:CanPublishScans()
    if not canPublish then
        self.lastError = reason
        self:SetScanState(STATE.ERROR, 0, reason)
        printMessage(GF.L["Market unknown - select a house override in Settings."])
        return false, reason
    end

    self:DetectMarket()
    canPublish, reason = self:CanPublishScans()
    if not canPublish then
        self.lastError = reason
        self:SetScanState(STATE.ERROR, 0, reason)
        return false, reason
    end

    local observed = tonumber(observedAt) or nowOf()
    local scanId = GF.Util.NewId("scan")
    self.scanning = true
    self.scanId = scanId
    self.scanGeneration = (self.scanGeneration or 0) + 1
    self.scanMarketKey = self.identity.key
    self.scanStartedAt = observed
    self.lastError = nil
    self.lastResult = nil
    self:SetScanState(STATE.NORMALIZING, 0, nil)
    notify("scan", nil)

    local batch = GF.Domain.ScanNormalizer.NewBatch(payload, {
        scanId = scanId,
        marketKey = self.identity.key,
        market = self.identity,
        observedAt = observed,
        source = source or "unknown",
        makeItemKey = function(listing)
            return GF.ItemInfo.GetItemKey(listing)
        end,
    })
    self.batch = batch

    local function step()
        if not App.scanning or App.scanId ~= scanId then
            return
        end
        local done = batch:Step(400)
        App:SetScanState(STATE.NORMALIZING, batch:GetProgress(), nil)
        if done then
            App:FinishNormalize(batch)
        else
            App:After(0, step)
        end
    end
    self:After(0, step)
    return true
end

function App:CancelScan(reason)
    if not self.scanning and self.scanState ~= STATE.REQUESTED and not GF.NativeScan.requestedAt then
        return false
    end
    GF.NativeScan:Cancel()
    self.scanning = false
    self.scanGeneration = (self.scanGeneration or 0) + 1
    self.batch = nil
    self.pendingPayload = nil
    self:SetScanState(STATE.CANCELLED, self.scanProgress, reason or "cancelled")
    notify("scan", nil)
    return true
end

function App:FinishNormalize(batch)
    local scanId = self.scanId
    local listings = batch:GetListings()
    if #listings == 0 then
        self.lastResult = {resolved = 0, unknown = 0, disenchantCounts = {evaluated = 0, profitable = 0}, duration = 0}
        self:CompleteScan(batch:GetResult(), {}, {})
        return
    end
    local snapshot = GF.Domain.PriceSource.BuildSnapshot(listings, batch.context.marketKey, batch.context.observedAt)
    if snapshot then GF.Settings.db.priceSnapshot = snapshot end
    self.pendingHistory = {marketKey = batch.context.marketKey, observedAt = batch.context.observedAt,
        prices = GF.Domain.PriceHistory.ScanPrices(listings)}
    self:SetScanState(STATE.RESOLVING_ITEMS, 1, nil)
    local generation = self.scanGeneration
    GF.ItemInfo:ResolveScan(listings, function()
        if not App.scanning or App.scanId ~= scanId or App.scanGeneration ~= generation then
            return
        end
        App:EvaluateScan(batch, listings)
    end)
end

function App:BuildDisenchantData(itemId, itemLevel, quality, force)
    local currentSettings = settings()

    -- Use standalone internal data if enabled or if DisenchantBuddy unavailable
    local useStandalone = not GF.DisenchantBuddy.IsAvailable()

    if useStandalone and GF.Domain.DisenchantData then
        -- Get material prices from live AH if available, otherwise use defaults
        local materialPrices = GF.Domain.DisenchantData.defaultPrices
        local estimate = GF.Domain.DisenchantData.GetEstimate(itemId, itemLevel or 0, quality or 0, materialPrices)
        if estimate then
            estimate.skillVerified = GF.DisenchantBuddy.GetSkillStatus(force).verified
            estimate.stale = true
            estimate.illustrative = true
        end
        return estimate
    end

    -- Fall back to DisenchantBuddy
    if not GF.DisenchantBuddy.IsAvailable() then
        return nil, "disenchantbuddy_unavailable"
    end
    return GF.DisenchantBuddy.GetEstimate(itemId, {force = force == true})
end

function App:EvaluateScan(batch, listings)
    local scanId = self.scanId
    local startedAt = self.scanStartedAt
    local currentSettings = settings()

    local resolved, unknown = GF.ItemInfo:ApplyToListings(listings)

    local vendor, vendorCounts = GF.Domain.ProfitEngine.BuildAll(
        listings, GF.STRATEGY_VENDOR, {})

    local disenchant = {}
    local disenchantCounts = {
        evaluated = 0,
        profitable = 0,
        notProfitable = 0,
        unavailable = 0,
        skillUnverified = 0,
    }
    local useStandalone = currentSettings.standaloneMode == true
        or not GF.DisenchantBuddy.IsAvailable()
    if currentSettings.disenchantEnabled ~= false and (GF.DisenchantBuddy.IsAvailable() or useStandalone) then
        for index = 1, #listings do
            local listing = listings[index]
            local data = nil
            if listing.itemId then
                data = self:BuildDisenchantData(listing.itemId, listing.itemLevel, listing.itemQuality)
            end
            if not data then
                disenchantCounts.unavailable = disenchantCounts.unavailable + 1
            else
                disenchantCounts.evaluated = disenchantCounts.evaluated + 1
                local opportunity, reason = GF.Domain.ProfitEngine.Evaluate(
                    listing, GF.STRATEGY_DISENCHANT, {
                        disenchant = data,
                        requireSkill = currentSettings.requireDisenchantSkill == true,
                        index = index,
                    })
                if opportunity then
                    disenchant[#disenchant + 1] = opportunity
                    disenchantCounts.profitable = disenchantCounts.profitable + 1
                elseif reason == "not_profitable" then
                    disenchantCounts.notProfitable = disenchantCounts.notProfitable + 1
                elseif reason == "skill_unverified" then
                    disenchantCounts.skillUnverified = disenchantCounts.skillUnverified + 1
                else
                    disenchantCounts.unavailable = disenchantCounts.unavailable + 1
                end
            end
        end
    end

    vendor = GF.Domain.ProfitEngine.Sort(vendor, "profit", "desc")
    disenchant = GF.Domain.ProfitEngine.Sort(disenchant, "profit", "desc")

    self.lastResult = {
        scanId = scanId,
        resolved = resolved,
        unknown = unknown,
        listings = #listings,
        vendorCounts = vendorCounts,
        disenchantCounts = disenchantCounts,
        duration = math.max(0, nowOf() - (startedAt or nowOf())),
    }
    self:CompleteScan(batch:GetResult(), vendor, disenchant)
end

local function trimList(list, maximum)
    if #list <= maximum then
        return list
    end
    local trimmed = {}
    for index = 1, maximum do
        trimmed[index] = list[index]
    end
    return trimmed
end

function App:CompleteScan(normalized, vendor, disenchant)
    local scanId = self.scanId
    if not self.scanning or not scanId then
        return
    end
    if self.scanMarketKey and self.identity and self.scanMarketKey ~= self.identity.key then
        self:OnScanError("market_changed")
        return
    end

    self.scanning = false
    self.allVendor = vendor or {}
    self.allDisenchant = disenchant or {}
    self.disenchantCounts = self.lastResult and self.lastResult.disenchantCounts or nil
    self.lastScanAt = nowOf()
    self.lastResult.scanId = scanId
    self.lastResult.listings = normalized and normalized.total or 0
    self.lastResult.rejected = normalized and normalized.rejected or {}
    self.lastResult.resolved = self.lastResult.resolved or 0
    self.lastResult.unknown = self.lastResult.unknown or 0

    local snapshot = {
        id = scanId,
        marketKey = self.identity.key,
        market = {
            house = self.identity.house,
            label = self.identity.houseLabel,
            region = self.identity.region,
            realm = self.identity.realm,
        },
        observedAt = normalized and normalized.observedAt or nowOf(),
        source = normalized and normalized.source or "unknown",
        partial = normalized and normalized.complete == false or false,
        counts = {
            total = normalized and normalized.total or 0,
            accepted = normalized and normalized.accepted or 0,
            rejected = normalized and normalized.rejected or {},
            resolved = self.lastResult.resolved,
            unknown = self.lastResult.unknown,
        },
        opportunities = trimList(self.allVendor, 500),
        disenchant = trimList(self.allDisenchant, 500),
        disenchantCounts = self.disenchantCounts,
        scanState = STATE.READY,
        duration = self.lastResult.duration,
    }
    local published, reason = self.index:Publish(snapshot)
    if not published then
        self.lastError = reason
        self:SetScanState(STATE.ERROR, 1, reason)
        return
    end

    local pending = self.pendingHistory
    self.pendingHistory = nil
    if pending and pending.marketKey == snapshot.marketKey then
        self:RecordHistory(pending.marketKey, pending.prices, pending.observedAt or nowOf())
    end
    self:RebuildVisible()
    self:TryAlerts(snapshot)
    self:SetScanState(STATE.READY, 1, nil)
    notify("scan", self.lastResult)
    self:Save()

    local vendorCount = #self.allVendor
    local disenchantCount = #self.allDisenchant
    if vendorCount == 0 and disenchantCount == 0 then
        printMessage(GF.L["No opportunities detected in this scan."])
    else
        printMessage(string.format("Scan complete: %d vendor flips, %d disenchant estimates.",
            vendorCount, disenchantCount))
    end

    if self.pendingPayload then
        local pending = self.pendingPayload
        self.pendingPayload = nil
        self:After(0.5, function()
            App:OnScanPayload(pending.payload, pending.source, pending.observedAt)
        end)
    end
end

function App:TryAlerts(snapshot)
    if not self.notifications then
        return
    end
    local currentSettings = settings()
    local result, reason = self.notifications:OnScanCompleted(
        snapshot.marketKey, snapshot.opportunities, currentSettings, snapshot.id)
    if reason == "baseline" then
        return
    end
    if result and result.soundPlayed and result.best then
        printMessage(string.format("%s: %s (%s)",
            GF.L["New opportunity"],
            tostring(result.best.itemName or "?"),
            GF.Util.FormatMoney(result.best.profit or 0)))
    end
end

function App:PlayAlert(count, best)
    local sound = settingValue("soundFile", "Sound\\Interface\\AuctionWindowOpen.wav")
    if type(_G.PlaySoundFile) == "function" then
        pcall(_G.PlaySoundFile, sound, "Master")
    elseif type(_G.PlaySound) == "function" then
        pcall(_G.PlaySound, "AuctionWindowOpen")
    end
    if best then
        printMessage(string.format("%d %s: %s", count, GF.L["new opportunities"],
            tostring(best.itemName or "?")))
    end
end

function App:GetFilters()
    local filters = GF.Settings.GetFilters()
    filters.search = settingValue("search", "")
    filters.strategy = self.strategy
    return filters
end

function App:RebuildVisible()
    local filters = self:GetFilters()
    local source = self.strategy == GF.STRATEGY_DISENCHANT
        and self.allDisenchant or self.allVendor
    local filtered = GF.Domain.ProfitEngine.Filter(source, filters)
    local rows = filtered
    if settingValue("groupedView", false) == true then
        rows = GF.Domain.ProfitEngine.Group(filtered)
    end
    local sortField = settingValue("defaultSort", "profit")
    local sortDirection = settingValue("defaultSortDirection", "desc")
    self.visible = GF.Domain.ProfitEngine.Sort(rows, sortField, sortDirection)
    self:ValidateSelection()
end

function App:ValidateSelection()
    if not self.selected then
        return
    end
    local key = self.selected.key
    if not key or self.viewSnapshot then
        return
    end
    for index = 1, #self.visible do
        if self.visible[index].key == key then
            return
        end
    end
    self.selected = nil
    self.selectedKey = nil
    if self.purchase then self.purchase:Cancel("selection_changed") end
end

function App:SetStrategy(strategy)
    if strategy ~= GF.STRATEGY_VENDOR and strategy ~= GF.STRATEGY_DISENCHANT then
        return false
    end
    self.strategy = strategy
    self.selected = nil
    self.selectedKey = nil
    self:RebuildVisible()
    notify("filters")
    return true
end

function App:GetStrategy() return self.strategy end

function App:SetSearch(text)
    local value = type(text) == "string" and text or ""
    GF.Settings.Set("search", value)
    self:RebuildVisible()
    notify("filters")
    return true
end

function App:SetSort(field, direction)
    local ok = GF.Settings.Set("defaultSort", field)
    if not ok then
        return false, "invalid_sort"
    end
    if direction then
        GF.Settings.Set("defaultSortDirection", direction)
    end
    self:RebuildVisible()
    notify("filters")
    return true
end

function App:SetSetting(key, value)
    local ok, reason = GF.Settings.Set(key, value)
    if not ok then
        return false, reason
    end
    if key == "debug" then
        GF.Debug.enabled = value == true
    elseif key == "groupedView" or key == "defaultSort" or key == "defaultSortDirection"
        or key == "minProfit" or key == "minRoi" or key == "maxBuyout"
        or key == "minQuantity" or key == "maxQuantity" or key == "showOwned"
        or key == "qualityFilter" or key == "search" then
        self:RebuildVisible()
    elseif key == "historySnapshots" then
        self.index.maxSnapshotsPerMarket = value
    elseif key == "historyDays" then
        self.index.retentionSeconds = value * 86400
        self.index:Prune(nowOf())
    elseif key == "marketHouseOverride" then
        self:DetectMarket(true)
    elseif key == "assumeDisenchantSkill" then
        GF.DisenchantBuddy.DetectSkill(true)
        GF.DisenchantBuddy.ClearCache()
    elseif key == "quoteFreshness" and self.purchase then
        self.purchase.options.quoteFreshness = value
    elseif key == "scanProvider" then
        self:CheckDependencies()
    elseif key == "showFlipTooltip" then
        GF.UI.Tooltip.SetEnabled(value)
    elseif key == "showMarketTooltip" then
        GF.UI.Tooltip.SetMarketEnabled(value)
    end
    notify("settings", key)
    self:Save()
    return true
end

--- Price order in effect: the saved order plus installed optional sources at the end.
--- Does each optional price addon deliver what we need? "Installed" is not enough: the addon must
--- answer for items we actually use. It is asked about up to 25 items from your recipes and
--- inventory (a few common materials when there are none) and counts as usable only if it returns a
--- real price for at least one. Result per source: {installed, sampled, priced, usable}. Cached 5 min.
function App:ProbePriceSources(force)
    local now = nowOf()
    if not force and self.priceProbe and now - self.priceProbeAt < 300 then return self.priceProbe end
    local PA = GF.PriceAddons
    local ids, seen = {}, {}
    local function add(id) if id and not seen[id] and #ids < 25 then seen[id] = true; ids[#ids + 1] = id end end
    for _, entry in pairs(GF.CharDB and GF.CharDB.characters or {}) do
        for _, recipe in pairs(entry.recipes or {}) do
            add(recipe.outputItemId)
            for _, reagent in ipairs(recipe.reagents or {}) do add(reagent.itemId) end
        end
        for _, snap in pairs(entry.inventory or {}) do for id in pairs(snap.counts or {}) do add(id) end end
    end
    for _, id in ipairs({2589, 2592, 2770, 2447, 765, 785, 2772}) do add(id) end   -- common materials
    local installed = PA and PA.Installed() or {}
    local providers = self:PriceProviders()
    local result = {}
    for _, name in ipairs(GF.Domain.PriceSource.OPTIONAL) do
        local r = {installed = installed[name] == true, sampled = 0, priced = 0}
        if r.installed and providers[name] then
            for _, id in ipairs(ids) do
                r.sampled = r.sampled + 1
                local ok, copper = pcall(providers[name], id, now)
                if ok and type(copper) == "number" and copper > 0 then r.priced = r.priced + 1 end
            end
        end
        r.usable = r.installed and r.priced > 0
        result[name] = r
    end
    self.priceProbe, self.priceProbeAt = result, now
    return result
end

--- Price order in effect. Usable optional addons come first (they know the market better than a
--- single scan); our own scan is the fallback for every item they cannot price, and the only source
--- when no usable addon is installed. Moving a source in Settings switches off the automatic order.
function App:GetPriceOrder()
    local probe = self:ProbePriceSources()
    local usable = {}
    for name, r in pairs(probe) do usable[name] = r.usable end
    return GF.Domain.PriceSource.EffectiveOrder(settingValue("priceSources", {"scan"}), usable,
        settingValue("priceAuto", true) == true)
end

function App:PriceProviders()
    local PA = GF.PriceAddons
    return {
        scan = function(id, now)
            local snap = GF.Settings.db and GF.Settings.db.priceSnapshot
            local key = self.identity and self.identity.key
            local copper, age = GF.Domain.PriceSource.GetScanPrice(snap, key, id, now)
            if copper then return copper, age end
            local info = key and self:GetMarketInfo(id)
            if info and info.price then return info.price, math.max(0, now - (info.at or 0)) end
        end,
        auctionator = PA and PA.Auctionator,
        tsm = PA and PA.TSM,
    }
end

-- ---------------------------------------------------------------------------------------------
-- Price history, deals, alerts (see Domain/PriceHistory.lua)

function App:HistoryStore(marketKey, create)
    local db = GF.Settings.db
    if type(db.priceHistory) ~= "table" then
        if not create then return nil end
        db.priceHistory = {}
    end
    local store = db.priceHistory[marketKey]
    if not store and create then
        store = {items = {}}
        db.priceHistory[marketKey] = store
    end
    return store
end

--- The AH cut for the market in use: the neutral house takes 15%, the faction houses the setting.
function App:AhCut()
    if self.identity and self.identity.house == GF.Domain.Market.HOUSE_NEUTRAL then return 15 end
    return settingValue("ahCutPercent", 5)
end

--- Alerts are {[itemId] = {below = copper, above = copper, active = {below, above}}}. One message per
--- crossing, not per scan: an alert re-arms when the price leaves the limit again.
function App:PriceAlerts()
    local db = GF.Settings.db
    if type(db.priceAlerts) ~= "table" then db.priceAlerts = {} end
    return db.priceAlerts
end

function App:SetPriceAlert(itemId, below, above)
    if type(itemId) ~= "number" then return false, "invalid_item" end
    local alerts = self:PriceAlerts()
    if not below and not above then alerts[itemId] = nil
    else alerts[itemId] = {below = below, above = above, active = {}} end
    self:Save()
    notify("alerts")
    return true
end

function App:RecordHistory(marketKey, prices, observedAt)
    local PH = GF.Domain.PriceHistory
    local store = self:HistoryStore(marketKey, true)
    PH.Record(store, prices, observedAt)
    self.dealsCache = nil
    local fired = {}
    for _, f in ipairs(PH.CheckAlerts(store, self:PriceAlerts())) do fired[f.itemId .. f.kind] = f end
    for itemId, alert in pairs(self:PriceAlerts()) do
        alert.active = alert.active or {}
        for _, kind in ipairs({"below", "above"}) do
            local f = fired[itemId .. kind]
            if f and not alert.active[kind] then
                alert.active[kind] = true
                local name = GF.Util.ItemName(itemId) or ("#" .. itemId)
                printMessage(string.format(GF.L["Price alert: %s is %s %s (now %s)"], name,
                    kind == "below" and GF.L["below"] or GF.L["above"], GF.Util.FormatMoney(f.limit), GF.Util.FormatMoney(f.price)))
                if settingValue("soundAlerts", false) and type(_G.PlaySound) == "function" then pcall(_G.PlaySound, 8959) end
            elseif not f then
                alert.active[kind] = nil
            end
        end
    end
end

--- What the history knows about one item in the current market, or nil.
--- {price (newest day), market (14 d), usual (30 d), change7 (%), days, cheapest, cheapestQty, at}
function App:GetMarketInfo(itemId)
    local key = self.identity and self.identity.key
    local store = key and self:HistoryStore(key)
    local entry = store and store.items[itemId]
    local stats = entry and GF.Domain.PriceHistory.Stats(entry, GF.Domain.PriceHistory.DayOf(nowOf()))
    if not stats then return nil end
    stats.cheapest, stats.cheapestQty, stats.at = entry.m, entry.mq, entry.at
    stats.fresh = entry.at == store.scanAt
    return stats
end

--- Flip and rare-find deals among the items of the latest scan, cached per scan.
function App:GetDeals()
    local key = self.identity and self.identity.key
    local store = key and self:HistoryStore(key)
    if not store then return {}, {} end
    local today = GF.Domain.PriceHistory.DayOf(nowOf())
    local c = self.dealsCache
    if c and c.key == key and c.scanAt == store.scanAt and c.today == today then return c.flips, c.rares end
    local flips, rares = GF.Domain.PriceHistory.Deals(store, today, {
        cut = self:AhCut(), minProfit = math.max(1, settingValue("minProfit", 100)),
        minMargin = settingValue("flipMinMargin", 10), minDays = 3,
        rarePct = settingValue("rareBelowPercent", 30), rareDays = 4,
    })
    self.dealsCache = {key = key, scanAt = store.scanAt, today = today, flips = flips, rares = rares}
    return flips, rares
end

function App:IsWatched(itemId)
    local w = GF.Settings.db.watchlist
    return type(w) == "table" and w[itemId] == true
end

function App:SetWatched(itemId, on)
    local db = GF.Settings.db
    if type(db.watchlist) ~= "table" then db.watchlist = {} end
    db.watchlist[itemId] = on and true or nil
    self:Save()
    notify("alerts")
end

--- Scan automatically when the AH opens and every 15 minutes while it stays open. Off by default:
--- it only runs with the native provider (Auctionator needs its own Get All click).
function App:ScheduleAutoScan(delay)
    if self.autoScanPending then return end
    self.autoScanPending = true
    self:After(delay, function()
        self.autoScanPending = false
        if not self:IsAuctionHouseOpen() or settingValue("autoScanOnOpen", false) ~= true then return end
        if settingValue("scanProvider", "auctionator") == "native" and not self.scanning
            and nowOf() - (self.lastScanAt or 0) >= 900 then
            pcall(self.RequestScan, self)
        end
        self:ScheduleAutoScan(900)
    end)
end

function App:GetItemPrice(itemId)
    return GF.Domain.PriceSource.GetPrice(itemId, self:GetPriceOrder(), self:PriceProviders(), nowOf())
end

--- Readings of every source in order, for the price checker.
function App:GetPriceReadings(itemId)
    local readings, providers, now = {}, self:PriceProviders(), nowOf()
    for _, name in ipairs(self:GetPriceOrder()) do
        local fn = providers[name]
        local copper, age = nil, nil
        if fn then copper, age = fn(itemId, now) end
        readings[#readings + 1] = {source = name, copper = copper, age = age}
    end
    return readings
end

function App:CheckPrice(itemId)
    local vendor = self:GetVendorSell(itemId)
    local readings = self:GetPriceReadings(itemId)
    local result = GF.Domain.PriceCheck.Evaluate(readings, vendor)
    local lo, hi
    for _, r in ipairs(readings) do
        if r.copper then lo = math.min(lo or r.copper, r.copper); hi = math.max(hi or r.copper, r.copper) end
    end
    return result, readings, vendor, (lo and hi / lo) or 0
end

--- Checks every item the crafting and inventory data touches. Returns the summary.
function App:AuditPrices()
    local ctx = self:GetCraftContext()
    local ids = {}
    for _, recipe in pairs(ctx.recipes) do
        ids[recipe.outputItemId] = true
        for _, reagent in ipairs(recipe.reagents) do ids[reagent.itemId] = true end
    end
    for itemId in pairs(ctx.totals) do ids[itemId] = true end
    local entries = {}
    for itemId in pairs(ids) do
        local result, _, _, spread = self:CheckPrice(itemId)
        entries[#entries + 1] = {itemId = itemId, result = result, spread = spread}
    end
    return GF.Domain.PriceCheck.Summarize(entries, 5)
end

--- Lines for the Health page: which sources are active and what the price audit found.
function App:GetPriceHealthLines()
    local installed = GF.PriceAddons and GF.PriceAddons.Installed() or {}
    local snap = GF.Settings.db and GF.Settings.db.priceSnapshot
    local scan = snap and snap.items and next(snap.items) and
        string.format("%s: %d items, %d min old", GF.L["Own scan"], self:CountSnapshot(snap),
            math.floor(math.max(0, nowOf() - (snap.observedAt or 0)) / 60))
        or (GF.L["Own scan"] .. ": " .. GF.L["no data yet"])
    local s = self:AuditPrices()
    return {
        scan,
        (function()
            local probe, parts = self:ProbePriceSources(), {}
            for _, name in ipairs({"auctionator", "tsm"}) do
                local r, label = probe[name], name == "tsm" and "TSM" or "Auctionator"
                if not r.installed then parts[#parts + 1] = label .. ": " .. GF.L["not installed"]
                elseif r.usable then parts[#parts + 1] = string.format("%s: %s (%d/%d)", label, GF.L["used first"], r.priced, r.sampled)
                else parts[#parts + 1] = string.format("%s: %s", label, GF.L["installed, but returns no prices; not used"]) end
            end
            return table.concat(parts, "   ")
        end)(),
        string.format(GF.L["Price audit: %d items, %d priced, %d without price, %d stale, %d disagree, %d below vendor"],
            s.total, s.priced, s.none, s.stale, s.disagree, s.belowVendor),
    }
end

function App:CountSnapshot(snap)
    local n = 0
    for _ in pairs(snap.items) do n = n + 1 end
    return n
end

--- Vendor sell price from the client, or nil. A zero or missing price is never returned.
function App:GetVendorSell(itemId)
    local api = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
    if type(api) ~= "function" then return nil end
    local ok, sell = pcall(function() return select(11, api(itemId)) end)
    if ok and type(sell) == "number" and sell > 0 then return sell end
    return nil
end

function App:GetOwnedCount(itemId)
    if type(_G.GetItemCount) ~= "function" then return 0 end
    local ok, count = pcall(_G.GetItemCount, itemId, true)
    return (ok and type(count) == "number") and count or 0
end

function App:GetCraftContext()
    local db = GF.CharDB or {}
    local recipes, knownBy = {}, {}
    local keys = {}
    for key in pairs(db.characters or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        for recipeId, recipe in pairs(GF.Domain.RecipeStore.Recipes(db, key)) do
            recipes[recipeId] = recipes[recipeId] or recipe
            knownBy[recipeId] = knownBy[recipeId] or {}
            table.insert(knownBy[recipeId], key)
        end
    end
    local totals = GF.Domain.Inventory.Totals(db)
    local hasSnapshot = next(totals) ~= nil
    local merchant = (GF.Settings.db and GF.Settings.db.merchantPrices) or {}
    local PS = GF.Domain.PriceSource
    return {
        recipes = recipes,
        knownBy = knownBy,
        totals = totals,
        index = GF.Domain.CraftEngine.BuildIndex(recipes),
        ahUnit = function(itemId) return (self:GetItemPrice(itemId)) end,
        npcBuy = function(itemId) return (PS.MerchantPrice(merchant, itemId)) end,
        npcSell = function(itemId) return self:GetVendorSell(itemId) end,
        -- Account-wide stock once any inventory has been scanned, else this character only.
        owned = function(itemId)
            local t = totals[itemId]
            if t then return t.total end
            return hasSnapshot and 0 or self:GetOwnedCount(itemId)
        end,
        ahCutPercent = settingValue("ahCutPercent", 5),
    }
end

--- The known character already holding most of the recipe's reagents; ties go to this
--- character, then key order. ponytail: intermediate recipes may belong to another alt.
function App:PickCrafter(recipeId, ctx)
    local recipe, me = ctx.recipes[recipeId], GF.Settings.GetCharacterKey()
    local best, bestScore
    for _, key in ipairs(ctx.knownBy[recipeId] or {}) do
        local score = 0
        for _, reagent in ipairs(recipe.reagents) do
            local t = ctx.totals[reagent.itemId]
            local c = t and t.byChar[key]
            local have = c and ((c.bags or 0) + (c.bank or 0) + (c.mail or 0)) or 0
            score = score + math.min(have, reagent.count)
        end
        if key == me then score = score + 0.5 end
        if not bestScore or score > bestScore then best, bestScore = key, score end
    end
    return best
end

--- Crafting rows over every character's recipes, most profitable first. Incomplete rows come last.
function App:GetCraftRows()
    local ctx = self:GetCraftContext()
    local rows = {}
    for recipeId, recipe in pairs(ctx.recipes) do
        local row = GF.Domain.CraftEngine.EvaluateRecipe(recipeId, ctx)
        row.name = recipe.name or ("#" .. tostring(recipeId))
        row.crafter = self:PickCrafter(recipeId, ctx)
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.name < b.name
    end)
    return rows
end

--- Shopping list for one recipe. Returns buy, have, crafter.
--- buy: items to purchase, most expensive first (unit is the cheapest known price).
--- have: owned stock to use, {itemId, charKey, source, qty}; charKey ~= crafter means send it over.
function App:GetCraftShopping(recipeId)
    local ctx = self:GetCraftContext()
    local row = GF.Domain.CraftEngine.EvaluateRecipe(recipeId, ctx)
    local crafter = ctx.recipes[recipeId] and self:PickCrafter(recipeId, ctx)
    local merchant = (GF.Settings.db and GF.Settings.db.merchantPrices) or {}
    local buy, have = {}, {}
    for itemId, qty in pairs(row.buys or {}) do
        local ah = self:GetItemPrice(itemId)
        local npc = GF.Domain.PriceSource.MerchantPrice(merchant, itemId)
        local unit = (ah and npc and math.min(ah, npc)) or ah or npc
        buy[#buy + 1] = {itemId = itemId, qty = qty, unit = unit, cost = unit and unit * qty or nil}
    end
    table.sort(buy, function(a, b) return (a.cost or 0) > (b.cost or 0) end)
    for itemId, qty in pairs(row.used or {}) do
        for _, part in ipairs(GF.Domain.Inventory.Allocate(ctx.totals, itemId, qty, crafter)) do
            part.itemId = itemId
            have[#have + 1] = part
        end
    end
    table.sort(have, function(a, b)
        if a.itemId ~= b.itemId then return a.itemId < b.itemId end
        return a.charKey < b.charKey
    end)
    return buy, have, crafter
end

--- Build & sell plan: every known recipe, how many copies, and the missing materials.
--- Pure aggregation over the same context as the crafting rows.
function App:GetBuildPlan(copies)
    copies = copies or 1
    local ctx = self:GetCraftContext()
    local recipeIds = {}
    for recipeId, recipe in pairs(ctx.recipes) do
        recipeIds[#recipeIds + 1] = recipeId
    end
    table.sort(recipeIds, function(a, b)
        local ra, rb = ctx.recipes[a], ctx.recipes[b]
        return (ra and ra.name or "") < (rb and rb.name or "")
    end)
    local copiesByRecipe = {}
    for _, id in ipairs(recipeIds) do copiesByRecipe[id] = copies end
    local plan = GF.Domain.MaterialPlan.BuildPlan(recipeIds, copiesByRecipe, ctx)
    for _, row in ipairs(plan.rows) do
        row.crafter = self:PickCrafter(row.recipeId, ctx)
    end
    plan.copies = copies
    return plan
end

--- Remaining session budget in copper (math.huge when unlimited).
function App:GetRemainingBudget()
    local budget = tonumber(settingValue("sessionBudget", 0)) or 0
    local spent = GF.Settings.GetSessionSpent() or 0
    if budget == 0 then return math.huge end
    return math.max(0, budget - spent - (self.purchase and self.purchase:GetReserved() or 0))
end

--- Request a live quote for one missing material (an AH reagent purchase).
function App:RequestMaterialPurchase(listing)
    self:Initialize()
    if GF.Settings.readOnly then return false, "read_only" end
    if not self:IsAuctionHouseOpen() then return false, "ah_closed" end
    if self.recoveryBlocked then return false, "Resolve pending transactions in Ledger first." end
    if not GF.Compat.IsAhSupported() then return false, "ah_unsupported" end
    local identity = self.identity
    if not identity or not identity.verified then return false, "market_unknown" end
    if identity.readOnly then return false, "market_read_only" end
    listing = listing or {}
    if not GF.Util.IsInteger(listing.itemId) or listing.itemId <= 0 then return false, "invalid_item" end
    if not GF.Util.IsInteger(listing.quantity) or listing.quantity <= 0 then return false, "invalid_quantity" end
    if not GF.Util.IsCopper(listing.buyoutTotal) or listing.buyoutTotal <= 0 then return false, "invalid_buyout" end
    local name = listing.itemName
    if not name then
        local ok, n = true, GF.Util.ItemName(listing.itemId)
        if ok and type(n) == "string" then name = n end
    end
    listing.itemName = name or ("#" .. tostring(listing.itemId))
    listing.marketKey = identity.key
    listing.strategy = GF.STRATEGY_MATERIAL
    listing.itemKey = listing.itemKey or (GF.ItemInfo and GF.ItemInfo.GetItemKey(listing))
    local ok, reason = self.purchase:RequestQuote(listing, {
        strategy = GF.STRATEGY_MATERIAL,
        marketKey = identity.key,
        filters = {},
        evaluationContext = {
            recipeId = listing.recipeId,
            outputItemId = listing.outputItemId,
            expectedOutput = listing.expectedOutput,
            expectedValue = listing.expectedValue,
        },
    })
    if ok then self.selected = listing end
    return ok, reason
end

--- Open a recipe in the profession window, pre-selected. Falls back to opening the
--- profession window when the pre-select call is unavailable or fails.
function App:GetRecipeSkillLine(recipeId)
    local ui = _G.C_TradeSkillUI
    if ui and type(ui.GetTradeSkillLineForRecipe) == "function" then
        local ok, tradeSkillID = pcall(ui.GetTradeSkillLineForRecipe, recipeId)
        if ok and type(tradeSkillID) == "number" then return tradeSkillID end
    end
    if ui and type(ui.GetProfessionInfoByRecipeID) == "function" then
        local ok, info = pcall(ui.GetProfessionInfoByRecipeID, recipeId)
        if ok and type(info) == "table" and type(info.professionID) == "number" then return info.professionID end
    end
    return nil
end

function App:OpenRecipe(recipeId)
    if not GF.Util.IsInteger(recipeId) or recipeId <= 0 then return false, "no_recipe" end
    local ui = _G.C_TradeSkillUI
    if not ui then return false, "unsupported" end
    if type(ui.OpenRecipe) == "function" then
        local ok = pcall(ui.OpenRecipe, recipeId)
        if ok then return true end
    end
    local skillLine = self:GetRecipeSkillLine(recipeId)
    if skillLine and type(ui.OpenTradeSkill) == "function" then
        pcall(ui.OpenTradeSkill, skillLine)
        return true
    end
    if type(ui.OpenTradeSkill) == "function" then
        pcall(ui.OpenTradeSkill, nil)
        return true
    end
    return false, "unsupported"
end

--- Put the item name in the auction house search box and start the search.
--- Only starts a search: nothing is bought or listed.
function App:SearchInAH(name)
    local ah = _G.AuctionHouseFrame
    local bar = ah and ah.SearchBar
    local box = bar and bar.SearchBox
    if box and bar.StartSearch then
        box:SetText(name)
        if pcall(bar.StartSearch, bar) then return true end
    end
    GF.Util.Print(GF.L["Open the auction house to search."])
    return false
end

--- Everything owned on the account worth selling, best value first.
function App:GetSellList()
    local ctx = self:GetCraftContext()
    return GF.Domain.Inventory.SellList(ctx.totals, ctx)
end

--- Records this character's gold and item value for today. Item value is the best sell
--- route (AH after the cut, or vendor) over everything it holds; unpriced items count 0.
function App:RecordWealth()
    if not GF.CharDB then return false end
    local key, now = GF.Settings.GetCharacterKey(), nowOf()
    local entry = GF.CharDB.characters and GF.CharDB.characters[key]
    local cut, PS, items = settingValue("ahCutPercent", 5), GF.Domain.PriceSource, 0
    for _, snap in pairs(entry and entry.inventory or {}) do
        for itemId, n in pairs(snap.counts or {}) do
            local ah = self:GetItemPrice(itemId)
            if ah then ah = PS.SellToAH(ah, cut) end
            items = items + n * math.max(ah or 0, self:GetVendorSell(itemId) or 0)
        end
    end
    return GF.Domain.Wealth.Record(GF.CharDB, key, {gold = GF.Compat.GetMoney(), items = items}, now)
end

--- Plain data for the Overview page.
function App:GetOverview(days)
    days = days or 30
    local db, now = GF.CharDB or {}, nowOf()
    local series = GF.Domain.Wealth.Series(db, days, now)
    local totals = GF.Domain.Inventory.Totals(db)
    local rows = GF.Domain.Inventory.SellList(totals, self:GetCraftContext())
    local sellValue = 0
    for _, r in ipairs(rows) do sellValue = sellValue + r.value end
    local crafts = self:GetCraftRows()
    return {
        series = series,
        summary = GF.Domain.Wealth.Summary(series),
        characters = GF.Domain.Wealth.PerCharacter(db),
        topSell = {rows[1], rows[2], rows[3], rows[4], rows[5]},
        sellValue = sellValue,
        bestCraft = crafts[1] and crafts[1].profit and crafts[1] or nil,
        lastScanAt = self.lastScanAt,
        now = now,
        heat = (function()
            local map = {}
            for _, d in ipairs(GF.Domain.Wealth.Deltas(GF.Domain.Wealth.Series(db, 91, now))) do map[d.day] = d.delta end
            return map
        end)(),
        heatEnd = GF.Domain.Wealth.DayOf(now),
        flow = GF.Domain.Flow.Summary(db, GF.Domain.Wealth.DayOf(now) - days + 1, GF.Domain.Wealth.DayOf(now)),
    }
end

--- Farm state lives in the account DB: db.farm = {current = session, sessions = {...}}.
function App:FarmDB()
    local db = GF.Settings.db
    db.farm = type(db.farm) == "table" and db.farm or {}
    db.farm.sessions = type(db.farm.sessions) == "table" and db.farm.sessions or {}
    return db.farm
end

--- Craft use of one unit of a looted item: the best finished-product value per unit over
--- every known recipe that uses it, with the other reagents priced as usual.
function App:FarmContext()
    local ctx = self:GetCraftContext()
    local usedIn = {}
    for recipeId, recipe in pairs(ctx.recipes) do
        for _, reagent in ipairs(recipe.reagents) do
            usedIn[reagent.itemId] = usedIn[reagent.itemId] or {}
            table.insert(usedIn[reagent.itemId], {recipeId = recipeId, count = reagent.count, name = recipe.name})
        end
    end
    ctx.craftUnit = function(itemId)
        local bestUnit, bestId, bestName
        for _, use in ipairs(usedIn[itemId] or {}) do
            local derived = setmetatable({owned = function(id) return id == itemId and use.count or 0 end}, {__index = ctx})
            local row = GF.Domain.CraftEngine.EvaluateRecipe(use.recipeId, derived)
            if row.complete and row.profit and row.profit > 0 then
                local unit = math.floor((row.profit) / use.count)
                if unit > 0 and (not bestUnit or unit > bestUnit) then
                    bestUnit, bestId, bestName = unit, use.recipeId, use.name or ("#" .. use.recipeId)
                end
            end
        end
        return bestUnit, bestId, bestName
    end
    return ctx
end

function App:FarmStart(name)
    local farm = self:FarmDB()
    if farm.current then return false, "farm_running" end
    if not (GF.Inventory and GF.Inventory.BagCounts) then return false, "farm_unavailable" end
    farm.current = GF.Domain.Farm.Start(name, nowOf(), GF.Inventory.BagCounts(), GF.Compat.GetMoney())
    self.farmValue, self.farmDirty = nil, true
    self:Save()
    notify("farm")
    return true
end

--- Live numbers of the running session, or nil. Re-values only after bags or money changed
--- and at most every 2 seconds, so the HUD can call this every second.
function App:GetFarmStatus(force)
    local s = self:FarmDB().current
    if not s then return nil end
    local now = nowOf()
    if force or not self.farmValue or (self.farmDirty and now - (self.farmComputedAt or 0) >= 2) then
        GF.Domain.Farm.Update(s, GF.Inventory.BagCounts(), GF.Compat.GetMoney())
        self.farmValue = GF.Domain.Farm.Value(s, self:FarmContext())
        self.farmDirty, self.farmComputedAt = false, now
    end
    local F, v = GF.Domain.Farm, self.farmValue
    local seconds = F.Elapsed(s, now)
    return {session = s, value = v, seconds = seconds, perHour = F.PerHour(v.total, seconds),
        goldPerHour = F.PerHour(v.gold, seconds), bestPerHour = F.PerHour(v.bestTotal, seconds)}
end

function App:FarmStop()
    local farm = self:FarmDB()
    local status = farm.current and self:GetFarmStatus(true)
    if not status then return false, "farm_not_running" end
    GF.Domain.Farm.Stop(farm, farm.current, status.value, nowOf())
    farm.current, self.farmValue = nil, nil
    self:Save()
    notify("farm")
    return true, farm.sessions[1]
end

--- Ranked farms and the latest sessions, for the Farm page.
function App:GetFarmHistory()
    local farm = self:FarmDB()
    local recent = {}
    for i = 1, math.min(40, #farm.sessions) do recent[i] = farm.sessions[i] end
    return {ranking = GF.Domain.Farm.Rank(farm.sessions), recent = recent}
end

function App:GetCharacters()
    return GF.Domain.Characters.Summary(GF.CharDB), GF.Settings.GetCharacterKey()
end

--- Forgets another character's data. The current character cannot be forgotten.
function App:ForgetCharacter(key)
    if key == GF.Settings.GetCharacterKey() then return false, "own_character" end
    local ok = GF.Domain.Characters.Forget(GF.CharDB, key)
    if ok then self:Save(); notify("characters") end
    return ok
end

function App:ExportLink() return GF.Domain.Characters.Export(GF.CharDB) end

function App:ImportLink(text)
    local result, reason = GF.Domain.Characters.Import(GF.CharDB, text)
    if not result then return false, "link_" .. tostring(reason) end
    self:Save()
    notify("characters")
    return true, result
end

--- Which data sources have data, for the Overview strip and /gf status. Each item is
--- {id, label, ok, detail}; hint explains the first missing one and what fixes it.
function App:GetDataStatus()
    local db, key, now = GF.CharDB or {}, GF.Settings.GetCharacterKey(), nowOf()
    local entry = db.characters and db.characters[key] or {}
    local function age(at)
        if not at or at <= 0 then return nil end
        local s = math.max(0, now - at)
        if s < 3600 then return math.floor(s / 60) .. "m" end
        if s < 86400 then return math.floor(s / 3600) .. "h" end
        return math.floor(s / 86400) .. "d"
    end
    local items = {}
    local points = #(entry.wealth or {})
    items[#items + 1] = {id = "wealth", label = GF.L["Gold history"], ok = points > 0,
        detail = points > 0 and string.format(GF.L["%d days recorded"], points) or GF.L["none yet"]}
    local inv = entry.inventory or {}
    local bagsAge = inv.bags and age(inv.bags.at)
    items[#items + 1] = {id = "inventory", label = GF.L["Inventory"], ok = inv.bags ~= nil,
        detail = inv.bags and string.format("%s %s, %s %s, %s %s", GF.L["bags"], bagsAge or "-", GF.L["bank"],
            (inv.bank and age(inv.bank.at)) or GF.L["not seen"], GF.L["mail"], (inv.mail and age(inv.mail.at)) or GF.L["not seen"])
            or GF.L["not scanned"]}
    local recipes, chars = 0, 0
    for _ in pairs(entry.recipes or {}) do recipes = recipes + 1 end
    for _, e in pairs(db.characters or {}) do if e.recipes and next(e.recipes) then chars = chars + 1 end end
    items[#items + 1] = {id = "recipes", label = GF.L["Recipes"], ok = recipes > 0,
        detail = recipes > 0 and string.format(GF.L["%d on this character, %d characters"], recipes, chars) or GF.L["none saved"]}
    local snap = GF.Settings.db and GF.Settings.db.priceSnapshot
    local priced = snap and snap.items and next(snap.items) ~= nil
    items[#items + 1] = {id = "prices", label = GF.L["Prices"], ok = priced == true,
        detail = priced and string.format(GF.L["%d items, %s old"], self:CountSnapshot(snap), age(snap.observedAt) or "?")
            or GF.L["no scan yet"]}
    local open = self:IsAuctionHouseOpen()
    items[#items + 1] = {id = "ah", label = GF.L["Auction house"], ok = open,
        detail = open and GF.L["open"] or GF.L["closed"]}

    local hint = ""
    local pro = GF.Professions or {}
    for _, item in ipairs(items) do
        if not item.ok and item.id ~= "ah" then
            if item.id == "wealth" then hint = GF.L["Gold history starts with your next login or the first time you open this page."]
            elseif item.id == "inventory" then hint = GF.L["Bags are read automatically. Open your bank and mailbox once to include them."]
            elseif item.id == "recipes" then
                hint = pro.status == "no_api" and GF.L["This client does not expose the recipe API. Run /gf probe."]
                    or GF.L["Press Index professions, or open each profession window once."]
            elseif item.id == "prices" then hint = GF.L["Open the auction house and press Scan to get prices."] end
            break
        end
    end
    return {items = items, hint = hint}
end

--- Starts automatic profession indexing. Returns false, reason when it cannot.
function App:IndexProfessions()
    if not (GF.Professions and GF.Professions.IndexAll) then return false, "unavailable" end
    local ok, reason = GF.Professions.IndexAll()
    notify("index")
    return ok, reason
end

function App:GetView()
    local rows = self:GetRows()
    local metrics = GF.Domain.ProfitEngine.Metrics(rows, {
        money = GF.Compat.GetMoney(),
    })
    return {
        identity = self.identity,
        strategy = self.strategy,
        rows = rows,
        metrics = metrics,
        filters = self:GetFilters(),
        scanning = self.scanning,
        scanState = self.scanState,
        scanProgress = self.scanProgress,
        scanMessage = self.scanMessage,
        selected = self.selected,
        selectedKey = self.selectedKey,
        lastResult = self.lastResult,
        lastScanAt = self.lastScanAt,
        viewSnapshot = self.viewSnapshot,
        sessionSpent = GF.Settings.GetSessionSpent(),
        budget = tonumber(settingValue("sessionBudget", 0)) or 0,
        money = GF.Compat.GetMoney(),
        purchase = self.purchase,
    }
end

function App:GetRows()
    if self.viewSnapshot then
        local rows
        if self.strategy == GF.STRATEGY_DISENCHANT then
            rows = self.viewSnapshot.disenchant or {}
        else
            rows = self.viewSnapshot.opportunities or {}
        end
        local filters = self:GetFilters()
        local filtered = GF.Domain.ProfitEngine.Filter(rows, filters)
        return GF.Domain.ProfitEngine.Sort(filtered, "profit", "desc")
    end
    return self.visible
end

function App:Select(row)
    if type(row) ~= "table" then
        self.selected = nil
        self.selectedKey = nil
        notify("selection")
        return
    end
    self.selected = row
    self.selectedKey = row.key
    notify("selection", row)
end

function App:GetSelected()
    return self.selected
end

function App:GetDisenchantStatus()
    local currentSettings = settings()
    local useStandalone = currentSettings.standaloneMode == true
        or not GF.DisenchantBuddy.IsAvailable()
    local data = {
        available = GF.DisenchantBuddy.IsAvailable() or useStandalone,
        provider = useStandalone and "Internal (illustrative prices; buying disabled)" or "DisenchantBuddy",
        standaloneMode = useStandalone,
        skill = GF.DisenchantBuddy.GetSkillStatus(false),
        counts = self.disenchantCounts,
    }
    return data
end

--- Live quote request for an opportunity. No purchase happens here.
function App:RequestPurchase(row)
    self:Initialize()
    if GF.Settings.readOnly then return false, "read_only" end
    if not self:IsAuctionHouseOpen() then return false, "ah_closed" end
    if self.recoveryBlocked then return false, "Resolve pending transactions in Ledger first." end
    GF.Compat.Probe()
    row = row or self.selected
    if type(row) ~= "table" then
        return false, "no_selection"
    end
    if self.viewSnapshot then
        return false, "snapshot_read_only"
    end
    if not GF.Compat.IsAhSupported() then
        return false, "ah_unsupported"
    end
    local identity = self.identity
    if not identity or not identity.verified then
        return false, "market_unknown"
    end
    if identity.readOnly then
        return false, "market_read_only"
    end
    if row.marketKey and row.marketKey ~= identity.key then
        return false, "wrong_market"
    end
    if row.isGroup == true then
        return false, "not_executable"
    end

    local data, reason
    if row.strategy == GF.STRATEGY_DISENCHANT then
        data, reason = self:BuildDisenchantData(row.itemId, row.itemLevel, row.itemQuality, true)
        if not data then
            return false, reason or "disenchant_unavailable"
        end
        if data.illustrative or data.stale then return false, "Disenchant prices are illustrative or stale." end
    end

    self.selected = row
    self.selectedKey = row.key
    self.purchase.options.allowCommodity = settingValue("allowCommodityPurchase", false) == true
    self.purchase.options.maxPerPurchase = tonumber(settingValue("maxBuyout", 0)) or 0
    self.purchase.options.quoteFreshness = tonumber(settingValue("quoteFreshness", 10)) or 10

    return self.purchase:RequestQuote(row, {
        strategy = row.strategy,
        marketKey = identity.key,
        filters = self:GetFilters(),
        disenchant = data,
        requireSkill = settingValue("requireDisenchantSkill", true) == true,
        quoteFreshness = tonumber(settingValue("quoteFreshness", 10)) or 10,
        evaluationContext = {
            disenchant = data,
            requireSkill = settingValue("requireDisenchantSkill", true) == true,
        },
    })
end

function App:BeginConfirm()
    if not self.purchase then
        return false, "not_ready"
    end
    return self.purchase:BeginConfirm()
end

function App:SubmitPurchase()
    if not self.purchase then
        return false, "not_ready"
    end
    if not self:IsAuctionHouseOpen() or GF.Settings.readOnly or self.recoveryBlocked then return false, "trading_unavailable" end
    self.purchase.options.maxPerPurchase = settingValue("maxBuyout", 0)
    local ok, reason = self.purchase:Submit()
    notify("purchase", self.purchase:GetState(), self.purchase:GetQuote())
    return ok, reason
end

function App:CancelPurchase()
    if not self.purchase then
        return false
    end
    local ok, reason = self.purchase:Cancel("user_cancelled")
    notify("purchase", self.purchase:GetState())
    return ok, reason
end

function App:SubmitQuote(quote)
    if not quote then
        return false, "missing_quote"
    end
    if quote.isCommodity then
        return false, "commodity_disabled"
    end
    return GF.LiveMarket:PlaceBid(quote.auctionId, quote.buyoutTotal)
end

function App:OnSubmitted(quote)
    if not quote or not quote.localTransactionId then
        return
    end
    local transaction, reason = self.ledger:Create({
        id = quote.localTransactionId,
        strategy = quote.strategy,
        marketKey = quote.marketKey,
        characterKey = GF.Settings.GetCharacterKey(),
        auctionId = quote.auctionId,
        itemId = quote.itemId,
        itemKey = quote.variantKey,
        variantKey = quote.variantKey,
        itemName = quote.itemName,
        itemLink = quote.itemLink,
        purchasedQuantity = quote.quantity,
        purchasedCost = quote.buyoutTotal,
        expectedProceeds = quote.expectedProceeds,
        status = TX.SUBMITTED,
        source = "auction-house",
    }, quote.submittedAt)
    if not transaction then
        GF.Debug:Log("Ledger create failed", tostring(reason))
    end

    self.pendingConfirmation = {
        transactionId = quote.localTransactionId,
        cost = quote.buyoutTotal,
        moneyBefore = GF.Compat.GetMoney(),
        deadline = nowOf() + (self.confirmationTimeout or 8),
        quote = quote,
    }
    printMessage(GF.L["Purchase submitted."])
    notify("purchase", self.purchase and self.purchase:GetState(), quote)
    self:Save()
end

function App:ChargeBudget(transactionId, amount)
    local transaction = transactionId and self.ledger:Get(transactionId)
    if transaction and transaction.budgetCounted then
        return false
    end
    GF.Settings.AddSessionSpent(amount)
    if transaction then
        transaction.budgetCounted = true
    end
    return true
end

function App:OnConfirmed(transaction)
    if not transaction or not transaction.id then
        return
    end
    local record = self.ledger:Get(transaction.id)
    if record then
        if record.status == TX.SUBMITTED then
            self.ledger:Confirm(record.id)
        elseif record.status == TX.UNCERTAIN then
            self.ledger:Transition(record.id, TX.CONFIRMED)
        end
        if record.status == TX.CONFIRMED then
            self.ledger:MarkAwaitingMail(record.id)
        end
        self:ChargeBudget(record.id, record.purchasedCost)
    end
    self.pendingConfirmation = nil
    printMessage(GF.L["Purchase confirmed."])
    notify("ledger")
    notify("purchase", self.purchase and self.purchase:GetState(), transaction)
    self:Save()
end

function App:OnPurchaseFailed(reason)
    local pending = self.pendingConfirmation
    if pending and pending.transactionId then
        local record = self.ledger:Get(pending.transactionId)
        if record and record.status == TX.SUBMITTED then
            self.ledger:Fail(record.id, reason or "purchase_failed")
        end
    end
    self.pendingConfirmation = nil
    printMessage(GF.L["Purchase failed."] .. " " .. self:ReasonText(reason))
    notify("ledger")
    notify("purchase", self.purchase and self.purchase:GetState())
    self:Save()
end

function App:MarkTransactionUncertain(transactionId, reason)
    local record = transactionId and self.ledger:Get(transactionId)
    if not record then
        return false, "not_found"
    end
    if record.status == TX.SUBMITTED then
        self.ledger:MarkUncertain(record.id, reason)
        return true
    end
    return false, "invalid_state"
end

function App:CheckPendingConfirmation()
    local pending = self.pendingConfirmation
    if not pending then
        return
    end
    if not self.purchase or self.purchase:GetState() ~= GF.Domain.PurchaseManager.STATE.SUBMITTED then
        self.pendingConfirmation = nil
        return
    end
    -- A money change alone cannot identify which auction was purchased.
    if nowOf() >= pending.deadline then
        self.pendingConfirmation = nil
        self.purchase:OnSubmitEvent("unknown", {reason = "confirmation_timeout"})
        self:MarkTransactionUncertain(pending.transactionId, "confirmation_timeout")
        self.recoveryBlocked = true
        printMessage(GF.L["Purchase outcome is uncertain."])
        notify("ledger")
        self:Save()
    end
end

function App:ReasonText(reason)
    local map = {
        ah_closed = GF.L["Open the auction house first."],
        scan_pending = GF.L["A scan is pending. Complete or cancel it before starting another."],
        profit_filters = GF.L["The live offer does not meet your profit or ROI limits."],
        read_only = GF.L["Saved data is newer or invalid. Trading is disabled."],
        expired = GF.L["Quote expired."],
        insufficient_funds = GF.L["Not enough gold."],
        budget = GF.L["Session budget exceeded."],
        per_purchase_limit = GF.L["Per-purchase limit exceeded."],
        commodity_disabled = GF.L["Commodity direct purchase is disabled in this build."],
        own_auction = GF.L["Own listing."],
        not_profitable = GF.L["Not profitable at the live price."],
        market_changed = GF.L["Other market history is read-only."],
        unavailable = GF.L["No live offers matched this item."],
        confirmation_timeout = GF.L["Purchase outcome is uncertain."],
        own_character = GF.L["The current character cannot be forgotten."],
        link_checksum = GF.L["The link text is damaged or incomplete."],
        link_empty = GF.L["Paste the link text first."],
        link_version = GF.L["This link text is from an unknown version."],
        unsupported = GF.L["This client cannot open professions by itself. Open each profession window once."],
        combat = GF.L["Not while in combat."],
        running = GF.L["Indexing is already running."],
        no_professions = GF.L["No professions found on this character."],
        farm_running = GF.L["A farm session is already running."],
        farm_not_running = GF.L["No farm session is running."],
        farm_unavailable = GF.L["Bag reading is not available on this client."],
    }
    return map[reason] or tostring(reason or "?")
end

function App:GetHistory(marketKey)
    return self.index:History(marketKey or self:GetMarketKey())
end

function App:ViewSnapshot(marketKey, snapshotId)
    local snapshot = self.index:GetSnapshot(marketKey, snapshotId)
    if not snapshot then
        return false, "not_found"
    end
    self.viewSnapshot = snapshot
    self.selected = nil
    notify("history")
    return true
end

function App:ClearSnapshotView()
    self.viewSnapshot = nil
    notify("history")
    return true
end

function App:GetLedgerTransactions(filter)
    return self.ledger:List(filter)
end

function App:GetLedgerMetrics()
    return self.ledger:Metrics()
end

function App:MarkReceived(transactionId, quantity)
    if GF.Settings.readOnly then return false, "read_only" end
    local record = self.ledger:Get(transactionId)
    if not record then
        return false, "not_found"
    end
    local amount = quantity or (record.purchasedQuantity - record.receivedQuantity)
    local delta, reason = self.ledger:MarkReceived(transactionId, amount)
    if not delta or delta <= 0 then
        return false, reason
    end
    notify("ledger")
    self:Save()
    return true, nil, delta
end

function App:AddProceeds(transactionId, amount, quantity)
    if GF.Settings.readOnly then return false, "read_only" end
    local record = self.ledger:Get(transactionId)
    if not record then
        return false, "not_found"
    end
    local count = quantity or (record.receivedQuantity - record.disposedQuantity)
    local disposal, reason = self.ledger:AddProceeds(transactionId, amount, count)
    if not disposal then
        return false, reason
    end
    notify("ledger")
    self:Save()
    return true
end

function App:MarkUncertain(transactionId, reason)
    local ok = self:MarkTransactionUncertain(transactionId, reason or "manual")
    if ok then
        notify("ledger")
        self:Save()
    end
    return ok
end

function App:MarkFailed(transactionId, reason)
    local record = self.ledger:Get(transactionId)
    if not record then
        return false, "not_found"
    end
    local result, failure = self.ledger:Fail(transactionId, reason or "manual")
    if not result then
        return false, failure
    end
    notify("ledger")
    self:Save()
    return true
end

function App:ResetSessionBudget()
    if self.recoveryBlocked or (self.purchase and self.purchase:IsBusy()) then
        return false, "Resolve pending purchases before resetting the budget."
    end
    GF.Settings.ResetSessionBudget()
    notify("budget")
    notify("settings", "sessionBudget")
    self:Save()
end

function App:ResetFilters()
    GF.Settings.ResetFilters()
    self:RebuildVisible()
    notify("filters")
    self:Save()
end

function App:ResetAllData()
    if GF.Settings.readOnly or self.recoveryBlocked or (self.purchase and self.purchase:IsBusy()) then
        return false, "Resolve pending purchases before resetting data."
    end
    GF.Settings.ResetAll()
    if self.index then
        self.index:Reset()
    end
    if self.ledger then
        self.ledger:Reset()
    end
    if self.notifications then
        self.notifications:Load(nil)
    end
    self.allVendor = {}
    self.allDisenchant = {}
    self.visible = {}
    self.selected = nil
    self.viewSnapshot = nil
    self:DetectMarket(true)
    self:RebuildVisible()
    notify("reset")
    notify("filters")
    notify("ledger")
    self:Save()
    return true
end

function App:GetDiagnostics()
    local report = GF.Compat.GetReport()
    local lines = GF.Compat.GetReportLines()
    lines[#lines + 1] = string.format("Scan state: %s, registered=%s, last error=%s",
        tostring(self.scanState), tostring(report.auctionator.registered), tostring(self.lastError))
    lines[#lines + 1] = string.format("Native scan: %s / collecting=%s",
        tostring(report.canScanNative), tostring(GF.NativeScan.collecting))
    lines[#lines + 1] = string.format("Disenchant skill: %s (%s)",
        tostring(GF.DisenchantBuddy.skill.verified), tostring(GF.DisenchantBuddy.skill.evidence))
    lines[#lines + 1] = string.format("Mailbox observations: %d, merchant observations: %d",
        #GF.Mailbox.observations, #GF.Merchant.observations)
    lines[#lines + 1] = string.format("Ledger transactions: %d, history markets: %d",
        #self.ledger.transactions, GF.Util.TableCount(self.index.latest))
    return lines
end

function App:PrintDiagnostics()
    local lines = self:GetDiagnostics()
    for index = 1, #lines do
        printMessage(lines[index])
    end
end

function App:GetStatusLine()
    local identity = self.identity
    local parts = {}
    parts[#parts + 1] = identity and (identity.houseLabel or "?") or "?"
    parts[#parts + 1] = self.scanState
    parts[#parts + 1] = string.format("%d/%d", #self.allVendor, #self.allDisenchant)
    return table.concat(parts, " | ")
end

--- Dependency check
function App:CheckDependencies()
    GF.AuctionatorAdapter:Register()
    local report = GF.Compat.Probe()
    self.health = GF.Compat.GetHealth(report)
    notify("health")
    return report.canScanAuctionator or report.canScanNative
end

function App:RecoverPendingPurchases()
    self.recoveryBlocked = false
    for _, tx in ipairs(self.ledger.transactions) do
        if tx.status == TX.SUBMITTED then self.ledger:MarkUncertain(tx.id, "reload_during_submission") end
        if tx.status == TX.UNCERTAIN then self.recoveryBlocked = true end
    end
end

function App:ResolveTransaction(id, confirmed)
    if GF.Settings.readOnly then return false, "read_only" end
    local tx = self.ledger:Get(id)
    if not tx or tx.status ~= TX.UNCERTAIN then return false, "not_uncertain" end
    if self.purchase and self.purchase:GetPending() and self.purchase:GetPending().localTransactionId == id then
        self.purchase:ResolveUncertain(confirmed)
        if not confirmed then self.ledger:Fail(id, "manually_verified_failed") end
    elseif confirmed then
        self.ledger:Transition(id, TX.CONFIRMED)
        self.ledger:MarkAwaitingMail(id)
        self:ChargeBudget(id, tx.purchasedCost)
    else
        self.ledger:Fail(id, "manually_verified_failed")
    end
    self:RecoverPendingPurchases()
    self:Save()
    notify("ledger")
    return true
end




--- Tooltip and context menu integration
-- Toggles whether GoblinFlip shows info lines on item tooltips.
function App:ToggleFlipTooltip()
    local current = settingValue("showFlipTooltip", false)
    local newValue = not current
    self:SetSetting("showFlipTooltip", newValue)
    notify("tooltip_toggle", newValue)
    return newValue
end

--- Show a context menu for the currently hovered item or selected opportunity.
function App:ShowFlipContextMenu()
    if not self.selected then
        printMessage(GF.L["No opportunity selected."])
        return
    end
    if not settingValue("showFlipContextMenu", true) then
        printMessage(GF.L["Context menu disabled in settings."])
        return
    end

    local menu = {
        {
            text = GF.L["Open Auction House scan for this item"],
            notCheckable = true,
            func = function()
                App:RequestPurchase(self.selected)
            end,
        },
        {
            text = GF.L["Toggle tooltip"],
            notCheckable = true,
            func = function()
                App:ToggleFlipTooltip()
            end,
        },
        {
            text = GF.L["Copy item link"],
            notCheckable = true,
            func = function()
                if self.selected.itemLink then
                    local link = self.selected.itemLink
                    -- Use copying function if available
                    local copyFunc = (CopyChatEdit and CopyChatEdit.GetEditedItem) or nil
                    if copyFunc then
                        copyFunc(CopyChatEdit, link)
                    else
                        printMessage(" |cffffd200" .. link .. "|r")
                    end
                else
                    printMessage(GF.L["No item link available."])
                end
            end,
        },
        {
            text = CLOSE,
            notCheckable = true,
            func = function() end,
        },
    }

    -- Try to use UIDropDownMenu, fallback to simple print
    if ToggleDropDownMenu then
        -- Attempt to show dropdown at cursor position
        local dropdown = self.contextDropdown or CreateFrame("Frame", "GoblinFlipContextMenu", UIParent, "UIDropDownMenuTemplate")
        self.contextDropdown = dropdown
        UIDropDownMenu_Initialize(dropdown, function(self2)
            for index = 1, #menu do
                local info = UIDropDownMenu_CreateInfo()
                info.text = menu[index].text
                info.notCheckable = menu[index].notCheckable
                info.func = menu[index].func
                UIDropDownMenu_AddButton(info)
            end
        end)
        ToggleDropDownMenu(1, nil, dropdown, "cursor", 0, 0)
    else
        printMessage(" |cffFFD700GoblinFlip context menu:|r")
        for index = 1, #menu do
            printMenu = menu[index].text
        end
        -- Simpler approach: just print the options
        printMessage(string.format("1: %s", menu[1].text))
        printMessage(string.format("2: %s", menu[2].text))
        printMessage(string.format("3: %s", menu[3].text))
    end
end

--- Add GoblinFlip info line to an item tooltip.
-- Called from GameTooltip hooks when an item is being shown.
function App:HookTooltips()
    GF.UI.Tooltip.SetEnabled(settingValue("showFlipTooltip", false))
end

--- Enable/disable the tooltip context menu toggle via settings.
function App:ToggleContextMenu()
    local current = settingValue("showFlipContextMenu", true)
    GF.Settings.Set("showFlipContextMenu", not current)
    notify("context_menu_toggle", not current)
    return not current
end
